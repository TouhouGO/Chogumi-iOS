import ChogumiData
import ChogumiModel
import ChogumiUI
import Foundation
import Observation

/// 「每日放送」页面状态模型（`@Observable @MainActor`）：
/// - 订阅 `CalendarRepository.getCalendar(refresh:)` 获取整周放送表（缓存优先 + 后台刷新）；
/// - 联动 `AiringTimeRepository`（`cachedBroadcastStarts()` + `refreshIfStale()`）补齐每周首播时刻；
/// - 监听本地 `.doing` 收藏、章节缓存、逐集观看状态与 `CollectionMarkCoordinator.observeMarks()`，
///   统一经 `CalendarPresentation.buildWeek`（`followedWorks` + `calendarWeek`）派生置顶「我在追」与「全天时刻轴」；
/// - 首次进入锁定 `04:00` 放送日口径下的「今天」星期，后续手动切换跨刷新与切日保持不变。
@Observable
@MainActor
final class CalendarViewModel {
    private enum ActiveSessionMode: Equatable {
        case guest
        case user(Int)
    }

    private nonisolated struct LocalDoingSnapshot: Sendable, Equatable {
        var collections: [UserCollectionBo] = []
        var airingEpisodes: [Int: [EpisodeBo]] = [:]
        var fullEpisodes: [Int: [EpisodeBo]] = [:]
        var watchStates: [Int: [Int: EpisodeStatus]] = [:]
        var hasLoadedOnce = false
    }

    private(set) var weekLoad: Load<[Int: CalendarDaySections]> = .pending
    private(set) var progressCounts: [Int: ProgressCount] = [:]
    private(set) var episodesBySubject: [Int: [EpisodeBo]] = [:]
    private(set) var watchStatesBySubject: [Int: [Int: EpisodeStatus]] = [:]
    private(set) var followedSubjectIds: Set<Int> = []
    private(set) var collectionMarks = CollectionMarks()
    private(set) var isRefreshing = false
    private(set) var weekdaySelection = CalendarWeekdaySelection()
    var displayMode: CalendarDisplayMode = .dayGrid
    var onlyFollowing = false
    var editTarget: CollectionEditTarget?

    let markOrigin = MarkOrigin()

    @ObservationIgnored private let container: AppContainer
    #if DEBUG
    @ObservationIgnored let isPreviewMode: Bool
    #endif

    @ObservationIgnored private var hasStartedInitialLoad = false
    @ObservationIgnored private var activeSessionMode: ActiveSessionMode?
    @ObservationIgnored private var rawCalendarLoad: Load<[Int: [CalendarItemBo]]> = .pending
    @ObservationIgnored private var broadcastStarts: [Int: Int64] = [:]
    @ObservationIgnored private var localSnapshot = LocalDoingSnapshot()
    @ObservationIgnored private var lastComputedNowMillis: Int64 = 0

    @ObservationIgnored private var loadGeneration: UInt64 = 0
    @ObservationIgnored private var snapshotGeneration: UInt64 = 0

    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var snapshotTask: Task<Void, Never>?

    init(container: AppContainer) {
        self.container = container
        #if DEBUG
        self.isPreviewMode = false
        #endif
    }

    #if DEBUG
    /// 仅供 `#Preview` 使用的确定性静态夹具构造器，不触发任何网络或数据库任务。
    init(
        container: AppContainer,
        previewWeekLoad: Load<[Int: CalendarDaySections]>,
        previewSelectedWeekday: Int? = nil,
        previewProgressCounts: [Int: ProgressCount] = [:],
        previewEpisodesBySubject: [Int: [EpisodeBo]] = [:],
        previewWatchStatesBySubject: [Int: [Int: EpisodeStatus]] = [:],
        previewCollectionMarks: CollectionMarks = CollectionMarks(),
        previewFollowedSubjectIds: Set<Int> = []
    ) {
        self.container = container
        self.isPreviewMode = true
        self.weekLoad = previewWeekLoad
        self.weekdaySelection = CalendarWeekdaySelection(initialWeekday: previewSelectedWeekday)
        self.progressCounts = previewProgressCounts
        self.episodesBySubject = previewEpisodesBySubject
        self.watchStatesBySubject = previewWatchStatesBySubject
        self.collectionMarks = previewCollectionMarks
        self.followedSubjectIds = previewFollowedSubjectIds
    }
    #endif

    isolated deinit {
        loadTask?.cancel()
        snapshotTask?.cancel()
    }

    // MARK: - 星期选择与整页状态投影

    func effectiveSelectedWeekday(nowMillis: Int64) -> Int {
        weekdaySelection.effectiveWeekday(atMillis: nowMillis)
    }

    func selectWeekday(_ weekday: Int) {
        guard (1...7).contains(weekday) else { return }
        weekdaySelection.select(weekday)
    }

    func toggleDisplayMode() {
        displayMode = displayMode == .dayGrid ? .weekBoard : .dayGrid
    }

    func diveIntoWeekdayFromBoard(_ weekday: Int) {
        selectWeekday(weekday)
        displayMode = .dayGrid
    }

    func toggleOnlyFollowing() {
        onlyFollowing.toggle()
    }

    func clearOnlyFollowing() {
        onlyFollowing = false
    }

    /// 推导指定星期的单日展示投影（供 `ChogumiWheelPagerStage` 渲染当前与相邻离屏星期槽位）。
    func dayPresentation(
        for weekday: Int,
        nowMillis: Int64,
        showPublicRatings: Bool
    ) -> CalendarDayPresentation {
        let clamped = CalendarWeekdaySelection.clampedWeekday(weekday)
        let week = weekLoad.valueOrNil ?? [:]
        return CalendarPresentation.makeDayPresentation(
            weekday: clamped,
            sections: week[clamped] ?? .empty,
            nowMillis: nowMillis,
            progressCounts: progressCounts,
            episodesBySubject: episodesBySubject,
            watchStatesBySubject: watchStatesBySubject,
            collectionMarks: collectionMarks,
            followedSubjectIds: followedSubjectIds,
            showPublicRatings: showPublicRatings
        )
    }

    /// 推导七日多列横向排期表的全部 7 天列数据。
    func weekBoardColumns(
        nowMillis: Int64,
        showPublicRatings: Bool
    ) -> [CalendarWeekColumnPresentation] {
        let week = weekLoad.valueOrNil ?? [:]
        let selected = effectiveSelectedWeekday(nowMillis: nowMillis)
        return CalendarPresentation.makeWeekBoard(
            week: week,
            selectedWeekday: selected,
            nowMillis: nowMillis,
            progressCounts: progressCounts,
            episodesBySubject: episodesBySubject,
            watchStatesBySubject: watchStatesBySubject,
            collectionMarks: collectionMarks,
            followedSubjectIds: followedSubjectIds,
            showPublicRatings: showPublicRatings,
            onlyFollowing: onlyFollowing
        )
    }

    func resolvePageState(
        sessionState: SessionState,
        nowMillis: Int64,
        showPublicRatings: Bool,
        hasGlobalSearchAction: Bool
    ) -> PageState<CalendarDayPresentation> {
        let selected = effectiveSelectedWeekday(nowMillis: nowMillis)
        return CalendarPresentation.resolveCalendarPageState(
            sessionState: sessionState,
            weekLoad: weekLoad,
            selectedWeekday: selected,
            nowMillis: nowMillis,
            progressCounts: progressCounts,
            episodesBySubject: episodesBySubject,
            watchStatesBySubject: watchStatesBySubject,
            collectionMarks: collectionMarks,
            followedSubjectIds: followedSubjectIds,
            showPublicRatings: showPublicRatings,
            isRefreshing: isRefreshing,
            hasGlobalSearchAction: hasGlobalSearchAction
        )
    }

    func resolvedCollectionType(
        for subjectId: Int,
        fallback: CollectionType? = nil
    ) -> CollectionType? {
        CalendarPresentation.resolvedCollectionType(
            for: subjectId,
            marks: collectionMarks,
            fallback: fallback
        )
    }

    func hasPendingMark(for subjectId: Int) -> Bool {
        collectionMarks.pending(for: subjectId) != nil
    }

    func openCollectionSheet(for subject: SubjectBo) {
        editTarget = CollectionEditTarget(id: subject.id, fallbackSubject: subject)
    }

    // MARK: - 生命周期与流观察

    func observeWhileVisible(nowMillisProvider: @escaping @MainActor () -> Int64) async {
        #if DEBUG
        if isPreviewMode { return }
        #endif

        let initialNow = nowMillisProvider()
        lastComputedNowMillis = initialNow
        weekdaySelection.resolveInitialIfNeeded(atMillis: initialNow)

        if hasStartedInitialLoad, case .user(let userId) = activeSessionMode {
            reloadLocalSnapshot(for: userId, nowMillis: initialNow)
        }

        let collectionChanges = container.collectionStore.observeLocalChanges()
        let watchChanges = container.watchStateStore.observeLocalChanges()
        let marksStream = container.collectionMarkCoordinator.observeMarks()
        let epActiveStream = container.epTapCoordinator.observeActive()
        let airingRepo = container.airingTimeRepository

        let observerTasks: [Task<Void, Never>] = [
            Task { [weak self] in
                await self?.hydrateAndRefreshAiringTimes(
                    using: airingRepo,
                    nowMillisProvider: nowMillisProvider
                )
            },
            Task { [weak self] in
                for await _ in collectionChanges {
                    guard !Task.isCancelled, let self else { break }
                    if case .user(let userId) = self.activeSessionMode {
                        self.reloadLocalSnapshot(for: userId, nowMillis: nowMillisProvider())
                    }
                }
            },
            Task { [weak self] in
                for await _ in watchChanges {
                    guard !Task.isCancelled, let self else { break }
                    if case .user(let userId) = self.activeSessionMode {
                        self.reloadLocalSnapshot(for: userId, nowMillis: nowMillisProvider())
                    }
                }
            },
            Task { [weak self] in
                for await marks in marksStream {
                    guard !Task.isCancelled, let self else { break }
                    if self.collectionMarks != marks {
                        self.collectionMarks = marks
                        self.recomputeDerivedWeek(nowMillis: nowMillisProvider())
                    }
                }
            },
            Task { [weak self] in
                for await _ in epActiveStream {
                    guard !Task.isCancelled, let self else { break }
                    if case .user(let userId) = self.activeSessionMode {
                        self.reloadLocalSnapshot(for: userId, nowMillis: nowMillisProvider())
                    }
                }
            },
        ]

        defer {
            for task in observerTasks {
                task.cancel()
            }
        }

        let (lifetimeStream, lifetimeContinuation) = AsyncStream<Never>.makeStream()
        await withTaskCancellationHandler {
            for await _ in lifetimeStream {}
        } onCancel: {
            lifetimeContinuation.finish()
        }
    }

    func syncSessionState(_ sessionState: SessionState, nowMillis: Int64) {
        #if DEBUG
        if isPreviewMode { return }
        #endif

        lastComputedNowMillis = nowMillis
        weekdaySelection.resolveInitialIfNeeded(atMillis: nowMillis)

        switch sessionState {
        case .initializing, .initializationError:
            guard hasStartedInitialLoad || activeSessionMode != nil || weekLoad != .pending else {
                return
            }
            resetForSessionTransition(to: nil)

        case .unauthenticated:
            guard activeSessionMode != .guest || !hasStartedInitialLoad else { return }
            onlyFollowing = false
            resetForSessionTransition(to: .guest)
            localSnapshot = LocalDoingSnapshot(hasLoadedOnce: true)
            hasStartedInitialLoad = true
            startCalendarLoad(refresh: false, nowMillis: nowMillis)

        case .authenticated(let account):
            let nextMode = ActiveSessionMode.user(account.userId)
            guard activeSessionMode != nextMode || !hasStartedInitialLoad else { return }
            resetForSessionTransition(to: nextMode)
            localSnapshot = LocalDoingSnapshot(hasLoadedOnce: false)
            hasStartedInitialLoad = true
            reloadLocalSnapshot(for: account.userId, nowMillis: nowMillis)
            startCalendarLoad(refresh: false, nowMillis: nowMillis)
        }
    }

    func handleAiringDateChanged(nowMillis: Int64) {
        #if DEBUG
        if isPreviewMode { return }
        #endif
        lastComputedNowMillis = nowMillis
        recomputeDerivedWeek(nowMillis: nowMillis)
    }

    func reloadAfterCollectionSheet(nowMillis: Int64) {
        #if DEBUG
        if isPreviewMode { return }
        #endif
        lastComputedNowMillis = nowMillis
        if case .user(let userId) = activeSessionMode {
            reloadLocalSnapshot(for: userId, nowMillis: nowMillis)
        } else {
            recomputeDerivedWeek(nowMillis: nowMillis)
        }
    }

    // MARK: - 刷新与重试

    func refresh(nowMillis: Int64) async {
        #if DEBUG
        if isPreviewMode { return }
        #endif
        guard activeSessionMode != nil else { return }
        lastComputedNowMillis = nowMillis
        isRefreshing = true
        defer { isRefreshing = false }

        if case .user(let userId) = activeSessionMode {
            reloadLocalSnapshot(for: userId, nowMillis: nowMillis)
        }

        let airingRepo = container.airingTimeRepository
        let airingTask = Task { [weak self] in
            do {
                _ = try await airingRepo.refreshIfStale()
                guard !Task.isCancelled else { return }
                if case .success(let starts) = try await airingRepo.cachedBroadcastStarts(),
                   let self,
                   self.broadcastStarts != starts {
                    self.broadcastStarts = starts
                    self.recomputeDerivedWeek(nowMillis: self.lastComputedNowMillis)
                }
            } catch {
                return
            }
        }
        defer { airingTask.cancel() }

        let task = startCalendarLoad(refresh: true, nowMillis: nowMillis)
        await withTaskCancellationHandler {
            await task?.value
            await airingTask.value
        } onCancel: {
            task?.cancel()
            airingTask.cancel()
        }
    }

    func triggerReload(refresh: Bool, nowMillis: Int64) {
        #if DEBUG
        if isPreviewMode { return }
        #endif
        guard activeSessionMode != nil else { return }
        lastComputedNowMillis = nowMillis
        if case .user(let userId) = activeSessionMode, !localSnapshot.hasLoadedOnce {
            reloadLocalSnapshot(for: userId, nowMillis: nowMillis)
        }
        startCalendarLoad(refresh: refresh, nowMillis: nowMillis)
    }

    // MARK: - 内部加载与派生计算

    private func resetForSessionTransition(to mode: ActiveSessionMode?) {
        loadTask?.cancel()
        loadTask = nil
        snapshotTask?.cancel()
        snapshotTask = nil

        loadGeneration &+= 1
        snapshotGeneration &+= 1

        activeSessionMode = mode
        hasStartedInitialLoad = false
        rawCalendarLoad = .pending
        weekLoad = .pending
        progressCounts = [:]
        episodesBySubject = [:]
        watchStatesBySubject = [:]
        followedSubjectIds = []
        collectionMarks = CollectionMarks()
        isRefreshing = false
        editTarget = nil
    }

    @discardableResult
    private func startCalendarLoad(refresh: Bool, nowMillis: Int64) -> Task<Void, Never>? {
        guard let expectedMode = activeSessionMode else { return nil }
        loadTask?.cancel()
        loadGeneration &+= 1
        let generation = loadGeneration

        let advancedRaw = rawCalendarLoad.advance(to: .pending)
        if rawCalendarLoad != advancedRaw {
            rawCalendarLoad = advancedRaw
        }
        if weekLoad.valueOrNil == nil {
            weekLoad = .pending
        }

        let calendarRepository = container.calendarRepository
        let task = Task { [weak self] in
            guard let self else { return }
            let stream = calendarRepository.getCalendar(refresh: refresh)
            for await next in stream {
                guard !Task.isCancelled,
                      self.activeSessionMode == expectedMode,
                      self.loadGeneration == generation else {
                    return
                }

                switch next {
                case .pending:
                    break

                case .ready(let days, let fromCache):
                    self.rawCalendarLoad = .ready(days, fromCache: fromCache)
                    // 网络拍落库时已自动合并 p1 摘要收藏，若已登录则同步补读一次本地收藏快照。
                    if !fromCache, case .user(let userId) = expectedMode {
                        self.reloadLocalSnapshot(for: userId, nowMillis: self.lastComputedNowMillis)
                    }
                    self.recomputeDerivedWeek(nowMillis: self.lastComputedNowMillis)

                case .failed:
                    if let hidden = self.rawCalendarLoad.hiddenFailure(of: next) {
                        self.postRefreshFailure(hidden)
                    }
                    self.rawCalendarLoad = self.rawCalendarLoad.advance(to: next)
                    self.recomputeDerivedWeek(nowMillis: self.lastComputedNowMillis)
                }
            }
            if self.loadGeneration == generation {
                self.recomputeDerivedWeek(nowMillis: self.container.appTime.nowMillis)
            }
        }
        loadTask = task
        return task
    }

    private func reloadLocalSnapshot(for accountId: Int, nowMillis: Int64) {
        snapshotTask?.cancel()
        snapshotGeneration &+= 1
        let generation = snapshotGeneration
        let database = container.cacheDatabase
        let tokenStore = container.tokenStore
        let nsfwControl = container.nsfwPreferenceRepository
        let homeRepository = container.homeRepository
        let subjectRepository = container.subjectRepository

        snapshotTask = Task { [weak self] in
            do {
                let loaded = try await Self.readLocalDoingSnapshot(
                    database: database,
                    tokenStore: tokenStore,
                    nsfwControl: nsfwControl,
                    homeRepository: homeRepository,
                    subjectRepository: subjectRepository,
                    accountId: accountId
                )
                guard !Task.isCancelled,
                      let self,
                      self.activeSessionMode == .user(accountId),
                      self.snapshotGeneration == generation else {
                    return
                }
                self.localSnapshot = loaded
                self.recomputeDerivedWeek(nowMillis: self.lastComputedNowMillis > 0 ? self.lastComputedNowMillis : nowMillis)
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled,
                      let self,
                      self.activeSessionMode == .user(accountId),
                      self.snapshotGeneration == generation else {
                    return
                }
                let failure = (error as? Failure) ?? .storage
                if !self.localSnapshot.hasLoadedOnce {
                    self.localSnapshot.hasLoadedOnce = true
                    self.recomputeDerivedWeek(nowMillis: self.lastComputedNowMillis > 0 ? self.lastComputedNowMillis : nowMillis)
                }
                self.container.failureNotices.post(failure: failure) { [weak self] in
                    guard let self else { return }
                    self.reloadLocalSnapshot(for: accountId, nowMillis: self.lastComputedNowMillis)
                }
            }
        }
    }

    private func hydrateAndRefreshAiringTimes(
        using repository: AiringTimeRepository,
        nowMillisProvider: @escaping @MainActor () -> Int64
    ) async {
        do {
            if case .success(let cached) = try await repository.cachedBroadcastStarts(),
               !Task.isCancelled,
               cached != broadcastStarts {
                broadcastStarts = cached
                recomputeDerivedWeek(nowMillis: nowMillisProvider())
            }
            _ = try await repository.refreshIfStale()
            guard !Task.isCancelled else { return }
            if case .success(let refreshed) = try await repository.cachedBroadcastStarts(),
               !Task.isCancelled,
               refreshed != broadcastStarts {
                broadcastStarts = refreshed
                recomputeDerivedWeek(nowMillis: nowMillisProvider())
            }
        } catch {
            return
        }
    }

    private func recomputeDerivedWeek(nowMillis: Int64) {
        let resolvedNow = nowMillis > 0 ? nowMillis : container.appTime.nowMillis
        lastComputedNowMillis = resolvedNow

        switch rawCalendarLoad {
        case .pending:
            if weekLoad.valueOrNil == nil {
                weekLoad = .pending
            }

        case .failed(let failure):
            if weekLoad.valueOrNil == nil {
                weekLoad = .failed(failure)
            }

        case .ready(let rawDays, let fromCache):
            if case .user = activeSessionMode, !localSnapshot.hasLoadedOnce {
                // 等待首拍本地收藏快照到位后再一并呈现，避免首帧「我在追」空白闪烁后弹入。
                return
            }

            let built = CalendarPresentation.buildWeek(
                rawCalendar: rawDays,
                localCollections: localSnapshot.collections,
                airingEpisodesBySubject: localSnapshot.airingEpisodes,
                fullEpisodesBySubject: localSnapshot.fullEpisodes,
                watchStatesBySubject: localSnapshot.watchStates,
                broadcastStarts: broadcastStarts,
                collectionMarks: collectionMarks,
                nowMillis: resolvedNow
            )

            var mergedEpisodes = CalendarPresentation.nonEmptyEpisodesMap(localSnapshot.airingEpisodes)
            for (subjectId, fullEps) in localSnapshot.fullEpisodes where !fullEps.isEmpty {
                mergedEpisodes[subjectId] = fullEps
            }

            let effectiveCollections = CalendarPresentation.effectiveCollections(
                localCollections: localSnapshot.collections,
                calendar: rawDays,
                collectionMarks: collectionMarks
            )
            let doingIds = Set(effectiveCollections.filter { $0.type == .doing }.map(\.subjectId))

            if progressCounts != built.progressCounts {
                progressCounts = built.progressCounts
            }
            if episodesBySubject != mergedEpisodes {
                episodesBySubject = mergedEpisodes
            }
            if watchStatesBySubject != localSnapshot.watchStates {
                watchStatesBySubject = localSnapshot.watchStates
            }
            if followedSubjectIds != doingIds {
                followedSubjectIds = doingIds
            }

            let nextWeekLoad: Load<[Int: CalendarDaySections]> = .ready(built.week, fromCache: fromCache)
            if weekLoad != nextWeekLoad {
                weekLoad = nextWeekLoad
            }
        }
    }

    private func postRefreshFailure(_ failure: Failure) {
        guard failure != .sessionChanged else { return }
        container.failureNotices.post(failure: failure) { [weak self] in
            guard let self else { return }
            self.triggerReload(refresh: true, nowMillis: self.lastComputedNowMillis)
        }
    }

    private nonisolated static func readLocalDoingSnapshot(
        database: CacheDatabase,
        tokenStore: TokenStore,
        nsfwControl: any NsfwControlling,
        homeRepository: HomeRepository,
        subjectRepository: SubjectRepository,
        accountId: Int
    ) async throws -> LocalDoingSnapshot {
        let session = try await tokenStore.session()
        guard session.isAuthenticated, session.userId == accountId else {
            return LocalDoingSnapshot(hasLoadedOnce: true)
        }
        let allowNsfw = await nsfwControl.showNsfw(for: session)

        var doingRecords: [UserCollectionRecord] = []
        var seenSubjectIds = Set<Int>()
        let partitionTypes = SubjectType.contentDomains.map(\.rawValue) + [SubjectType.unknown.rawValue]
        for rawDomain in partitionTypes {
            let partition = try await database.userCollections(
                accountId: accountId,
                subjectType: rawDomain,
                type: CollectionType.doing.rawValue
            )
            for record in partition where seenSubjectIds.insert(record.subjectId).inserted {
                doingRecords.append(record)
            }
        }
        let allDoingSubjectIds = doingRecords.map(\.subjectId)

        var subjectById: [Int: SubjectBo] = [:]
        if !allDoingSubjectIds.isEmpty {
            let subjectRows = try await database.subjects(ids: allDoingSubjectIds)
            subjectById.reserveCapacity(subjectRows.count)
            for row in subjectRows {
                subjectById[row.id] = row.toBo()
            }
        }

        let visibleRecords = allowNsfw
            ? doingRecords
            : doingRecords.filter { subjectById[$0.subjectId]?.nsfw != true }
        let doingSubjectIds = visibleRecords.map(\.subjectId)

        let collections = visibleRecords.map { record in
            record.toBo(subject: subjectById[record.subjectId])
        }

        let airingEpisodes = (try? await homeRepository.cachedEpisodes()) ?? [:]
        let fullEpisodes = (try? await subjectRepository.cachedEpisodes(subjectIds: Set(doingSubjectIds))) ?? [:]

        var rawWatchStates: [Int: [Int: EpisodeStatus]] = [:]
        if !doingSubjectIds.isEmpty {
            let stateRows = try await database.episodeWatchStates(
                accountId: accountId,
                subjectIds: doingSubjectIds
            )
            for row in stateRows {
                let status = EpisodeStatus.from(row.status) ?? .none
                rawWatchStates[row.subjectId, default: [:]][row.episodeId] = status
            }
        }

        var watchStates: [Int: [Int: EpisodeStatus]] = [:]
        for record in visibleRecords {
            let id = record.subjectId
            let hasChapters = !(fullEpisodes[id]?.isEmpty ?? true) || !(airingEpisodes[id]?.isEmpty ?? true)
            let subjectStates = rawWatchStates[id] ?? [:]
            let watchedRows = EpisodeTracking.watchedRecordCount(subjectStates.values)
            if watchHistoryCurrent(
                hasChapters: hasChapters,
                watchedRows: watchedRows,
                epStatus: record.epStatus
            ) {
                watchStates[id] = subjectStates
            }
        }

        return LocalDoingSnapshot(
            collections: collections,
            airingEpisodes: airingEpisodes,
            fullEpisodes: fullEpisodes,
            watchStates: watchStates,
            hasLoadedOnce: true
        )
    }
}
