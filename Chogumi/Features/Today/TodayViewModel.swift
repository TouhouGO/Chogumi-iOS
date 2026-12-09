import ChogumiData
import ChogumiModel
import ChogumiNetwork
import ChogumiUI
import Foundation
import Observation

/// 「今日」根页面状态模型（`@Observable @MainActor`）：
/// - 编排 `/p1/home` 进度快照、游戏/音乐在看分区、本地逐集状态、放送时刻表与好友近 7 天动态；
/// - 严格执行 `waiting -> provisional -> frozen` 待看冻结状态机，点按 `+ 第 N 集` 原位递增不跳位；
/// - 账号切换、跨零点切日与偏好变更时按世代校验隔离并发异步流，绝不串号。
@Observable
@MainActor
final class TodayViewModel {
    private(set) var progressLoad: Load<TodaySections> = .pending
    private(set) var friendsLoad: Load<[FriendSubjectGroupBo]> = .pending
    private(set) var pendingVisuals: [Int: EpPendingVisual] = [:]
    private(set) var collectionMarks = CollectionMarks()
    var editTarget: CollectionEditTarget?

    let markOrigin = MarkOrigin()

    @ObservationIgnored private let container: AppContainer
    #if DEBUG
    @ObservationIgnored private let isPreviewMode: Bool
    @ObservationIgnored private var previewCandidates: TodaySectionCandidates?
    #endif

    @ObservationIgnored private var activeAccount: SignedInAccount?
    @ObservationIgnored private var shouldShowFriends = false
    @ObservationIgnored private var orderTracker = TodayOrderTracker()
    @ObservationIgnored private var latestHomeItems: [HomeProgressItemBo]?
    @ObservationIgnored private var latestHomeFromCache = true
    @ObservationIgnored private var requestedContinueFilter: SubjectType?
    @ObservationIgnored private var broadcastStarts: [Int: Int64] = [:]

    @ObservationIgnored private var recomputeSequence: UInt64 = 0
    @ObservationIgnored private var friendsGeneration: UInt64 = 0
    @ObservationIgnored private var accountSessionGeneration: UInt64 = 0

    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var friendsTask: Task<Void, Never>?
    @ObservationIgnored private var recomputeTask: Task<Void, Never>?
    @ObservationIgnored private var backfillTasks: [Int: Task<Void, Never>] = [:]
    @ObservationIgnored private var inFlightBackfillIds: Set<Int> = []
    @ObservationIgnored private var completedEpisodeBackfillIds: Set<Int> = []
    @ObservationIgnored private var completedSubjectBackfillIds: Set<Int> = []
    @ObservationIgnored private var failedBackfillIds: Set<Int> = []

    init(container: AppContainer) {
        self.container = container
        #if DEBUG
        self.isPreviewMode = false
        #endif
    }

    #if DEBUG
    /// 仅供 `#Preview` 使用的静态夹具构造器：不触发任何网络或数据库任务，仍支持筛选交互预览。
    init(
        container: AppContainer,
        previewProgressLoad: Load<TodaySections>,
        previewCandidates: TodaySectionCandidates? = nil,
        previewFriendsLoad: Load<[FriendSubjectGroupBo]> = .pending,
        previewPendingVisuals: [Int: EpPendingVisual] = [:]
    ) {
        self.container = container
        self.isPreviewMode = true
        self.progressLoad = previewProgressLoad
        self.previewCandidates = previewCandidates
        self.friendsLoad = previewFriendsLoad
        self.pendingVisuals = previewPendingVisuals
    }
    #endif

    isolated deinit {
        loadTask?.cancel()
        friendsTask?.cancel()
        recomputeTask?.cancel()
        for task in backfillTasks.values {
            task.cancel()
        }
    }

    // MARK: - 生命周期与响应式同步

    /// 视图处于前台可见期时运行流监听；离开时自动取消监听任务，从详情页返回时自动重读一次本地快照。
    func observeWhileVisible() async {
        #if DEBUG
        if isPreviewMode { return }
        #endif

        if latestHomeItems != nil, activeAccount != nil {
            recomputeFromLocalSnapshot()
        }

        let collectionChanges = container.collectionStore.observeLocalChanges()
        let watchChanges = container.watchStateStore.observeLocalChanges()
        let epPendingStream = container.epTapCoordinator.observePending()
        let epActiveStream = container.epTapCoordinator.observeActive()
        let marksStream = container.collectionMarkCoordinator.observeMarks()
        let airingRepo = container.airingTimeRepository

        let observerTasks: [Task<Void, Never>] = [
            Task { [weak self] in
                await self?.hydrateAndRefreshAiringTimes(using: airingRepo)
            },
            Task { [weak self] in
                for await _ in collectionChanges {
                    guard !Task.isCancelled else { break }
                    self?.recomputeFromLocalSnapshot()
                }
            },
            Task { [weak self] in
                for await _ in watchChanges {
                    guard !Task.isCancelled else { break }
                    self?.recomputeFromLocalSnapshot()
                }
            },
            Task { [weak self] in
                for await map in epPendingStream {
                    guard !Task.isCancelled, let self else { break }
                    if self.pendingVisuals != map {
                        self.pendingVisuals = map
                    }
                    self.recomputeFromLocalSnapshot()
                }
            },
            Task { [weak self] in
                for await _ in epActiveStream {
                    guard !Task.isCancelled else { break }
                    self?.recomputeFromLocalSnapshot()
                }
            },
            Task { [weak self] in
                for await marks in marksStream {
                    guard !Task.isCancelled, let self else { break }
                    if self.collectionMarks != marks {
                        self.collectionMarks = marks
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

    /// 同步登录会话：账号切换或退出时彻底清空旧账号状态并按需拉起新账号首载。
    func syncSessionState(_ sessionState: SessionState, showFriends: Bool) {
        #if DEBUG
        if isPreviewMode { return }
        #endif
        shouldShowFriends = showFriends

        switch sessionState {
        case .authenticated(let account):
            guard activeAccount?.userId != account.userId else { return }
            resetAccountScopedState(to: account)
            startLoad(refresh: false)
            if showFriends {
                startFriendsLoad(refresh: false)
            }

        case .initializing, .unauthenticated, .initializationError:
            guard activeAccount != nil || progressLoad != .pending || friendsLoad != .pending else { return }
            resetAccountScopedState(to: nil)
        }
    }

    /// 同步「好友在看」功能可见性：开启时补拉动态，关闭时立即取消在途请求并清空缓存态。
    func syncFriendsVisibility(_ showFriends: Bool) {
        #if DEBUG
        if isPreviewMode { return }
        #endif
        let wasShown = shouldShowFriends
        shouldShowFriends = showFriends

        if !showFriends {
            friendsGeneration &+= 1
            friendsTask?.cancel()
            friendsTask = nil
            if friendsLoad != .pending {
                friendsLoad = .pending
            }
        } else if !wasShown, activeAccount != nil, friendsLoad.valueOrNil == nil {
            startFriendsLoad(refresh: false)
        }
    }

    /// 业务日跨零点或「待看」条数上限偏好变更时重算展示区块。
    func recomputeFromLocalSnapshot() {
        #if DEBUG
        if isPreviewMode { return }
        #endif
        guard let account = activeAccount,
              latestHomeItems != nil,
              orderTracker.phase != .waiting else {
            return
        }
        recomputeTask?.cancel()
        let generation = orderTracker.generation
        recomputeTask = Task { [weak self] in
            await self?.recomputeNow(for: account, generation: generation)
        }
    }

    // MARK: - 用户交互动作

    /// 下拉刷新入口（供 `.refreshable` 等待网络首拍完成）。
    func refresh() async {
        #if DEBUG
        if isPreviewMode { return }
        #endif
        guard activeAccount != nil else { return }
        let task = startLoad(refresh: true)
        await withTaskCancellationHandler {
            await task?.value
        } onCancel: {
            task?.cancel()
        }
    }

    /// 同步触发一次重新加载（供错误页按钮与失败提示条重试回调调用）。
    func triggerReload(refresh: Bool) {
        #if DEBUG
        if isPreviewMode { return }
        #endif
        guard activeAccount != nil else { return }
        startLoad(refresh: refresh)
    }

    /// 单独重试「好友在看」区块。
    func retryFriends() {
        #if DEBUG
        if isPreviewMode { return }
        #endif
        guard activeAccount != nil, shouldShowFriends else { return }
        startFriendsLoad(refresh: true)
    }

    /// 切换「继续」区块的条目分类过滤（`nil` 代表全部）。
    func selectContinueFilter(_ filter: SubjectType?) {
        guard requestedContinueFilter != filter else { return }
        requestedContinueFilter = filter

        #if DEBUG
        if isPreviewMode, let previewCandidates {
            let resolved = resolveTodaySections(
                candidates: previewCandidates,
                continueFilter: filter,
                previousToWatchOrder: progressLoad.valueOrNil?.toWatchOrder,
                toWatchLimit: container.preferences?.toWatchLimit ?? ToWatchLimit.default
            )
            requestedContinueFilter = resolved.continueFilter
            progressLoad = .ready(resolved, fromCache: true)
            return
        }
        #endif

        recomputeFromLocalSnapshot()
    }

    /// 点击 `+ 第 N 集` / `+ 话 N`：经登录门控转发至全应用唯一 `EpTapCoordinator`（`origin: .home`）。
    func advanceProgress(for card: TodayProgressCard) {
        #if DEBUG
        if isPreviewMode { return }
        #endif
        container.makeLoginGate().run { [weak self] in
            guard let self else { return }
            let progressSubject = ProgressSubject(
                subjectId: card.subject.id,
                subjectType: card.subject.type,
                episodes: card.episodes,
                totalEps: card.bookTotalEps,
                totalVols: card.bookTotalVols,
                hasCollection: true
            )
            guard let session = self.container.accountSession else { return }
            self.container.epTapCoordinator.advance(
                origin: .home,
                subject: progressSubject,
                today: self.container.appTime.today,
                expectedSession: session
            )
        }
    }

    /// 点击完结后的「标为看过 / 读过」胶囊：绑定当前会话串行更新收藏状态为 `.done`。
    func markFinished(for card: TodayProgressCard) {
        #if DEBUG
        if isPreviewMode { return }
        #endif
        container.makeLoginGate().run { [weak self] in
            self?.performMarkFinished(for: card)
        }
    }

    /// 打开指定作品的半屏收藏编辑与 10 星评分面板。
    func openCollectionSheet(for subject: SubjectBo) {
        editTarget = CollectionEditTarget(id: subject.id, fallbackSubject: subject)
    }

    /// 打开指定收藏条目的半屏收藏编辑面板。
    func openCollectionSheet(for collection: UserCollectionBo) {
        editTarget = CollectionEditTarget(id: collection.subjectId, fallbackSubject: collection.subject)
    }

    /// 查询作品当前收藏状态（合并待提交长按标记与本地收藏缓存）。
    func resolvedCollectionType(
        for subjectId: Int,
        fallback: CollectionType? = .doing
    ) -> CollectionType? {
        if let pending = collectionMarks.pending(for: subjectId) {
            return pending.type
        }
        return collectionMarks.types[subjectId] ?? fallback
    }

    /// 使用网络层唯一规则归一好友头像 URL。
    nonisolated static func resolveAvatarURL(_ raw: String?) -> URL? {
        raw.flatMap(BgmWeb.normalizeMediaURL).flatMap(URL.init(string:))
    }

    // MARK: - 内部加载与状态归并

    private func resetAccountScopedState(to account: SignedInAccount?) {
        loadTask?.cancel()
        loadTask = nil
        friendsTask?.cancel()
        friendsTask = nil
        recomputeTask?.cancel()
        recomputeTask = nil
        for task in backfillTasks.values {
            task.cancel()
        }
        backfillTasks.removeAll()
        inFlightBackfillIds.removeAll()
        completedEpisodeBackfillIds.removeAll()
        completedSubjectBackfillIds.removeAll()
        failedBackfillIds.removeAll()

        friendsGeneration &+= 1
        recomputeSequence &+= 1
        accountSessionGeneration &+= 1

        activeAccount = account
        orderTracker = TodayOrderTracker()
        latestHomeItems = nil
        latestHomeFromCache = true
        requestedContinueFilter = nil
        pendingVisuals = [:]
        collectionMarks = CollectionMarks()
        progressLoad = .pending
        friendsLoad = .pending
        editTarget = nil
    }

    @discardableResult
    private func startLoad(refresh: Bool) -> Task<Void, Never>? {
        guard let account = activeAccount else { return nil }
        loadTask?.cancel()
        completedEpisodeBackfillIds.removeAll()
        completedSubjectBackfillIds.removeAll()
        failedBackfillIds.removeAll()

        let generation = orderTracker.beginLoad()
        let advanced = progressLoad.advance(to: .pending)
        if progressLoad != advanced {
            progressLoad = advanced
        }

        let homeRepository = container.homeRepository
        let collectionStore = container.collectionStore
        let airingRepository = container.airingTimeRepository
        let nonProgressDomains = SubjectType.contentDomains.filter { !EpisodeTracking.hasProgress($0) }

        let task = Task { [weak self] in
            guard let self else { return }

            if refresh, self.shouldShowFriends {
                self.startFriendsLoad(refresh: true)
            }

            let auxTask = Self.makeAuxiliaryHomeTask(
                collectionStore: collectionStore,
                airingRepository: airingRepository,
                domains: nonProgressDomains,
                refresh: refresh
            )
            defer {
                auxTask.cancel()
            }

            await withTaskCancellationHandler {
                let stream = homeRepository.getHomeProgress(refresh: refresh)
                for await result in stream {
                    guard !Task.isCancelled,
                          self.isCurrent(account: account, generation: generation) else {
                        auxTask.cancel()
                        return
                    }
                    switch result {
                    case .pending:
                        break
                    case .ready(let items, let fromCache):
                        self.orderTracker.receiveProgress(generation: generation, fromCache: fromCache)
                        self.latestHomeItems = items
                        self.latestHomeFromCache = fromCache
                        await self.recomputeNow(for: account, generation: generation)
                    case .failed(let failure):
                        if self.latestHomeItems == nil && self.progressLoad.valueOrNil == nil {
                            self.progressLoad = .failed(failure)
                        } else {
                            self.orderTracker.settle(generation: generation)
                            await self.recomputeNow(for: account, generation: generation)
                            self.postRefreshFailure(failure)
                        }
                    }
                }

                guard !Task.isCancelled,
                      self.isCurrent(account: account, generation: generation) else {
                    auxTask.cancel()
                    return
                }

                if self.progressLoad.failureOrNil == nil, self.orderTracker.phase < .frozen {
                    self.orderTracker.settle(generation: generation)
                    if self.latestHomeItems != nil {
                        await self.recomputeNow(for: account, generation: generation)
                    }
                }

                let auxResult = await auxTask.value
                guard !Task.isCancelled,
                      self.isCurrent(account: account, generation: generation) else {
                    return
                }

                if let updatedStarts = auxResult.broadcastStarts,
                   updatedStarts != self.broadcastStarts {
                    self.broadcastStarts = updatedStarts
                }
                if self.latestHomeItems != nil, self.orderTracker.phase != .waiting {
                    await self.recomputeNow(for: account, generation: generation)
                }

                if self.progressLoad.failureOrNil == nil, let nonProgressFailure = auxResult.failure {
                    self.postRefreshFailure(nonProgressFailure)
                }
            } onCancel: {
                auxTask.cancel()
            }
        }

        loadTask = task
        return task
    }

    private nonisolated struct AuxiliaryLoadOutcome: Sendable {
        let failure: Failure?
        let broadcastStarts: [Int: Int64]?
    }

    private nonisolated enum AuxiliaryStepResult: Sendable {
        case domainFailure(Failure?)
        case broadcastStarts([Int: Int64]?)
    }

    private nonisolated static func makeAuxiliaryHomeTask(
        collectionStore: CollectionStore,
        airingRepository: AiringTimeRepository,
        domains: [SubjectType],
        refresh: Bool
    ) -> Task<AuxiliaryLoadOutcome, Never> {
        Task.detached {
            await withTaskGroup(of: AuxiliaryStepResult.self) { group in
                for domain in domains {
                    group.addTask {
                        var domainFailure: Failure?
                        let stream = collectionStore.getUserCollections(
                            subjectType: domain,
                            type: .doing,
                            refresh: refresh
                        )
                        for await result in stream {
                            guard !Task.isCancelled else { return .domainFailure(nil) }
                            if case .failed(let failure) = result {
                                domainFailure = failure
                            }
                        }
                        return .domainFailure(domainFailure)
                    }
                }

                if refresh {
                    group.addTask {
                        do {
                            _ = try await airingRepository.refreshIfStale()
                            guard !Task.isCancelled else { return .broadcastStarts(nil) }
                            if case .success(let starts) = try await airingRepository.cachedBroadcastStarts() {
                                return .broadcastStarts(starts)
                            }
                        } catch {
                            return .broadcastStarts(nil)
                        }
                        return .broadcastStarts(nil)
                    }
                }

                var firstFailure: Failure?
                var latestStarts: [Int: Int64]?
                for await step in group {
                    switch step {
                    case .domainFailure(let failure):
                        if firstFailure == nil, let failure {
                            firstFailure = failure
                        }
                    case .broadcastStarts(let starts):
                        if let starts {
                            latestStarts = starts
                        }
                    }
                }
                return AuxiliaryLoadOutcome(failure: firstFailure, broadcastStarts: latestStarts)
            }
        }
    }

    private func recomputeNow(for account: SignedInAccount, generation: UInt64) async {
        guard isCurrent(account: account, generation: generation),
              orderTracker.phase != .waiting,
              let homeItems = latestHomeItems else {
            return
        }

        recomputeSequence &+= 1
        let sequence = recomputeSequence
        let database = container.cacheDatabase
        let progressIds = homeItems.map(\.subject.id)
        var homeEpsBySubject: [Int: [EpisodeBo]] = [:]
        homeEpsBySubject.reserveCapacity(homeItems.count)
        for item in homeItems where homeEpsBySubject[item.subject.id] == nil {
            homeEpsBySubject[item.subject.id] = item.eps
        }

        do {
            let localSnapshot = try await Self.readLocalSnapshot(
                database: database,
                accountId: account.userId,
                progressIds: progressIds,
                homeEpsBySubject: homeEpsBySubject,
                nowMillis: container.appTime.nowMillis
            )

            guard !Task.isCancelled,
                  isCurrent(account: account, generation: generation),
                  recomputeSequence == sequence,
                  orderTracker.phase != .waiting else {
                return
            }

            let today = container.appTime.today
            let toWatchLimit = container.preferences?.toWatchLimit ?? ToWatchLimit.default

            let candidates = prepareTodaySectionCandidates(
                items: homeItems,
                collections: localSnapshot.collections,
                watchStates: localSnapshot.watchStates,
                today: today,
                latestWatchedAt: localSnapshot.latestWatchedAt,
                broadcastStarts: broadcastStarts,
                cachedEpisodesBySubject: localSnapshot.cachedEpisodesBySubject
            )
            let sections = resolveTodaySections(
                candidates: candidates,
                continueFilter: requestedContinueFilter,
                previousToWatchOrder: orderTracker.activeFrozenOrder,
                toWatchLimit: toWatchLimit
            )

            orderTracker.recordResolvedOrder(sections.toWatchOrder)
            if requestedContinueFilter != nil, sections.continueFilter == nil {
                requestedContinueFilter = nil
            }

            let nextLoad: Load<TodaySections> = .ready(sections, fromCache: latestHomeFromCache)
            if progressLoad != nextLoad {
                progressLoad = nextLoad
            }

            scheduleMissingBackfill(
                episodeSubjectIds: localSnapshot.unhydratedTrackedIds,
                missingSubjectIds: localSnapshot.unhydratedSubjectIds,
                account: account
            )
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled,
                  isCurrent(account: account, generation: generation),
                  recomputeSequence == sequence else {
                return
            }
            let failure = (error as? Failure) ?? .storage
            if progressLoad.valueOrNil == nil {
                progressLoad = .failed(failure)
            } else {
                container.failureNotices.post(failure: failure) { [weak self] in
                    self?.recomputeFromLocalSnapshot()
                }
            }
        }
    }

    private nonisolated struct LocalProgressSnapshot: Sendable {
        let collections: [UserCollectionBo]
        let watchStates: [Int: [Int: EpisodeStatus]]
        let latestWatchedAt: [Int: Int64]
        let cachedEpisodesBySubject: [Int: [EpisodeBo]]
        let unhydratedTrackedIds: Set<Int>
        let unhydratedSubjectIds: Set<Int>
    }

    private nonisolated static func readLocalSnapshot(
        database: CacheDatabase,
        accountId: Int,
        progressIds: [Int],
        homeEpsBySubject: [Int: [EpisodeBo]],
        nowMillis: Int64
    ) async throws -> LocalProgressSnapshot {
        let progressRecords = try await database.userCollections(
            accountId: accountId,
            subjectIds: progressIds
        )
        var doingRecords: [UserCollectionRecord] = []
        let doingPartitionTypes = SubjectType.contentDomains.map(\.rawValue) + [SubjectType.unknown.rawValue]
        for rawDomain in doingPartitionTypes {
            let partition = try await database.userCollections(
                accountId: accountId,
                subjectType: rawDomain,
                type: CollectionType.doing.rawValue
            )
            doingRecords.append(contentsOf: partition)
        }

        var mergedRecords: [UserCollectionRecord] = []
        mergedRecords.reserveCapacity(progressRecords.count + doingRecords.count)
        var seenSubjectIds = Set<Int>()
        for record in progressRecords where seenSubjectIds.insert(record.subjectId).inserted {
            mergedRecords.append(record)
        }
        for record in doingRecords where seenSubjectIds.insert(record.subjectId).inserted {
            mergedRecords.append(record)
        }

        let subjectRows = try await database.subjects(ids: mergedRecords.map(\.subjectId))
        var subjectById: [Int: SubjectBo] = [:]
        subjectById.reserveCapacity(subjectRows.count)
        for row in subjectRows {
            subjectById[row.id] = row.toBo()
        }

        let collections = mergedRecords.map { record in
            record.toBo(subject: subjectById[record.subjectId])
        }

        let homeIdSet = Set(progressIds)
        var extraTrackedCollections: [UserCollectionBo] = []
        var unhydratedSubjectIds = Set<Int>()
        for collection in collections where collection.type == .doing && !homeIdSet.contains(collection.subjectId) {
            if collection.subject == nil {
                unhydratedSubjectIds.insert(collection.subjectId)
            }
            let resolvedType = collection.subjectType.concreteOrNil
                ?? collection.subject?.type.concreteOrNil
                ?? .unknown
            if EpisodeTracking.tracksEpisodes(resolvedType) {
                extraTrackedCollections.append(collection)
            }
        }
        let extraTrackedIds = extraTrackedCollections.map(\.subjectId)
        let allTrackedQueryIds = Array(homeIdSet.union(extraTrackedIds))

        let homeSnapshotMillis = (try? await database.homeProgressMeta(accountId: accountId)) ?? 0
        var rawEpisodesBySubject: [Int: [EpisodeBo]] = [:]
        if !allTrackedQueryIds.isEmpty {
            let episodeRows = try await database.episodes(subjectIds: allTrackedQueryIds)
            for ep in episodeRows {
                rawEpisodesBySubject[ep.subjectId, default: []].append(ep)
            }
        }

        var cachedEpisodesBySubject: [Int: [EpisodeBo]] = [:]
        for subjectId in progressIds {
            guard let localEps = rawEpisodesBySubject[subjectId], !localEps.isEmpty else { continue }
            let fetchedAt = (try? await database.episodesFetchedAt(subjectId: subjectId)) ?? 0
            if fetchedAt >= homeSnapshotMillis {
                cachedEpisodesBySubject[subjectId] = localEps
            } else {
                let homeEps = homeEpsBySubject[subjectId] ?? []
                let homeEpIds = Set(homeEps.map(\.id))
                let missingFromHome = localEps.filter { !homeEpIds.contains($0.id) }
                if !missingFromHome.isEmpty {
                    cachedEpisodesBySubject[subjectId] = (homeEps + missingFromHome).sorted { lhs, rhs in
                        if lhs.sort != rhs.sort { return lhs.sort < rhs.sort }
                        return lhs.id < rhs.id
                    }
                }
            }
        }
        for subjectId in extraTrackedIds {
            if let localEps = rawEpisodesBySubject[subjectId] {
                cachedEpisodesBySubject[subjectId] = localEps
            }
        }

        let watchRows = try await database.episodeWatchStates(
            accountId: accountId,
            subjectIds: allTrackedQueryIds
        )
        var watchStates: [Int: [Int: EpisodeStatus]] = [:]
        var latestWatchedAt: [Int: Int64] = [:]

        for row in watchRows {
            let status = EpisodeStatus.from(row.status) ?? .none
            watchStates[row.subjectId, default: [:]][row.episodeId] = status
            if status == .done, row.updatedAtMillis > (latestWatchedAt[row.subjectId] ?? 0) {
                latestWatchedAt[row.subjectId] = row.updatedAtMillis
            }
        }

        var unhydratedTrackedIds = Set<Int>()
        for collection in extraTrackedCollections {
            let subjectId = collection.subjectId
            let fetchedAt = try await database.episodesFetchedAt(subjectId: subjectId)
            if cachedEpisodesBySubject[subjectId] == nil, fetchedAt != nil {
                cachedEpisodesBySubject[subjectId] = []
            }
            let isStale = CacheTTL.isCacheStale(
                cachedAtMillis: fetchedAt,
                ttlMillis: CacheTTL.episodesMillis,
                nowMillis: nowMillis
            )
            let cachedEps = cachedEpisodesBySubject[subjectId]
            let expectedEps = collection.subject?.eps ?? 0
            let watchedRows = EpisodeTracking.watchedRecordCount((watchStates[subjectId] ?? [:]).values)
            let isConfirmedZeroFresh = cachedEps?.isEmpty == true
                && !isStale
                && expectedEps <= 0
                && collection.epStatus == 0
                && watchedRows == 0
            let isLedgerCurrent = watchHistoryCurrent(
                hasChapters: !(cachedEps ?? []).isEmpty,
                watchedRows: watchedRows,
                epStatus: collection.epStatus
            )
            let canReuse = isConfirmedZeroFresh || ProgressPresentation.canReuseCachedEpisodeHistory(
                forceRefresh: false,
                isLedgerCurrent: isLedgerCurrent,
                cachedEpisodes: cachedEps,
                expectedMainEpisodes: expectedEps,
                isChapterCacheStale: isStale
            )
            if !canReuse {
                unhydratedTrackedIds.insert(subjectId)
            }
        }

        return LocalProgressSnapshot(
            collections: collections,
            watchStates: watchStates,
            latestWatchedAt: latestWatchedAt,
            cachedEpisodesBySubject: cachedEpisodesBySubject,
            unhydratedTrackedIds: unhydratedTrackedIds,
            unhydratedSubjectIds: unhydratedSubjectIds
        )
    }

    private func scheduleMissingBackfill(
        episodeSubjectIds: Set<Int>,
        missingSubjectIds: Set<Int>,
        account: SignedInAccount
    ) {
        let pendingEpisodes = pendingBackfillSubjectIds(
            requested: episodeSubjectIds,
            completed: completedEpisodeBackfillIds,
            failed: failedBackfillIds,
            inFlight: inFlightBackfillIds
        )
        let pendingSubjects = pendingBackfillSubjectIds(
            requested: missingSubjectIds,
            completed: completedSubjectBackfillIds,
            failed: failedBackfillIds,
            inFlight: inFlightBackfillIds
        )
        let candidateIds = pendingEpisodes.union(pendingSubjects)
        guard !candidateIds.isEmpty else { return }

        let expectedAccountGen = accountSessionGeneration
        let tokenStore = container.tokenStore
        let watchStateStore = container.watchStateStore
        let subjectRepository = container.subjectRepository

        for subjectId in candidateIds {
            inFlightBackfillIds.insert(subjectId)
            let needsEpisodes = pendingEpisodes.contains(subjectId)
            let needsSubject = pendingSubjects.contains(subjectId)

            backfillTasks[subjectId] = Task { [weak self] in
                defer {
                    self?.backfillTasks.removeValue(forKey: subjectId)
                    self?.inFlightBackfillIds.remove(subjectId)
                }

                var hydratedSubject = false
                var hydratedEpisodes = false
                var failedSubject = false
                var failedEpisodes = false

                if needsSubject {
                    if let outcome = try? await settled(subjectRepository.getSubject(id: subjectId, refresh: false)) {
                        switch outcome {
                        case .success:
                            hydratedSubject = true
                        case .failed:
                            failedSubject = true
                        }
                    } else {
                        failedSubject = true
                    }
                }

                if needsEpisodes, !Task.isCancelled {
                    do {
                        let session = try await tokenStore.requireSession()
                        let outcome = try await watchStateStore.refreshEpisodeHistory(
                            subjectId: subjectId,
                            expectedSession: session
                        )
                        switch outcome {
                        case .success:
                            hydratedEpisodes = true
                        case .failed:
                            failedEpisodes = true
                        }
                    } catch is CancellationError {
                        return
                    } catch {
                        failedEpisodes = true
                    }
                }

                guard !Task.isCancelled,
                      let self,
                      self.activeAccount == account,
                      self.accountSessionGeneration == expectedAccountGen else {
                    return
                }

                if hydratedSubject {
                    self.completedSubjectBackfillIds.insert(subjectId)
                }
                if hydratedEpisodes {
                    self.completedEpisodeBackfillIds.insert(subjectId)
                }

                let didHydrate = hydratedSubject || hydratedEpisodes
                let didFail = (needsSubject && failedSubject) || (needsEpisodes && failedEpisodes)
                if didFail {
                    self.failedBackfillIds.insert(subjectId)
                } else {
                    self.failedBackfillIds.remove(subjectId)
                }

                if didHydrate {
                    self.recomputeFromLocalSnapshot()
                }
            }
        }
    }

    private func hydrateAndRefreshAiringTimes(using repository: AiringTimeRepository) async {
        do {
            if case .success(let cached) = try await repository.cachedBroadcastStarts(),
               cached != broadcastStarts {
                broadcastStarts = cached
                recomputeFromLocalSnapshot()
            }
            _ = try await repository.refreshIfStale()
            guard !Task.isCancelled else { return }
            if case .success(let refreshed) = try await repository.cachedBroadcastStarts(),
               refreshed != broadcastStarts {
                broadcastStarts = refreshed
                recomputeFromLocalSnapshot()
            }
        } catch {
            return
        }
    }

    private func startFriendsLoad(refresh: Bool) {
        guard let account = activeAccount, shouldShowFriends else { return }
        friendsTask?.cancel()
        friendsGeneration &+= 1
        let generation = friendsGeneration

        if !refresh || friendsLoad.valueOrNil == nil {
            let advanced = friendsLoad.advance(to: .pending)
            if friendsLoad != advanced {
                friendsLoad = advanced
            }
        }

        let homeRepository = container.homeRepository
        let domains = SubjectType.contentDomains

        friendsTask = Task { [weak self] in
            let outcomesByDomain: [SubjectType: Outcome<[FriendActivityBo]>]
            do {
                outcomesByDomain = try await Self.fetchFriendsAcrossDomains(
                    homeRepository: homeRepository,
                    domains: domains
                )
            } catch {
                return
            }

            guard !Task.isCancelled,
                  let self,
                  self.activeAccount == account,
                  self.friendsGeneration == generation,
                  self.shouldShowFriends else {
                return
            }

            var succeeded: [[FriendActivityBo]] = []
            var firstFailure: Failure?
            for domain in domains {
                guard let outcome = outcomesByDomain[domain] else { continue }
                switch outcome {
                case .success(let activities):
                    succeeded.append(activities)
                case .failed(let failure):
                    if firstFailure == nil {
                        firstFailure = failure
                    }
                }
            }

            let nextLoad: Load<[FriendSubjectGroupBo]>
            if !succeeded.isEmpty {
                let aggregated = aggregateFriendsActivities(
                    succeeded.flatMap { $0 },
                    nowMillis: self.container.appTime.nowMillis
                )
                nextLoad = .ready(aggregated, fromCache: false)
            } else {
                nextLoad = .failed(firstFailure ?? .unknown)
            }

            if let hidden = self.friendsLoad.hiddenFailure(of: nextLoad) {
                self.container.failureNotices.post(failure: hidden) { [weak self] in
                    self?.retryFriends()
                }
            }

            let updated = self.friendsLoad.advance(to: nextLoad)
            if self.friendsLoad != updated {
                self.friendsLoad = updated
            }
        }
    }

    private nonisolated static func fetchFriendsAcrossDomains(
        homeRepository: HomeRepository,
        domains: [SubjectType]
    ) async throws -> [SubjectType: Outcome<[FriendActivityBo]>] {
        try await withThrowingTaskGroup(of: (SubjectType, Outcome<[FriendActivityBo]>).self) { group in
            for domain in domains {
                group.addTask {
                    let outcome = try await homeRepository.getFriendsSubjectCollections(
                        subjectType: domain,
                        limit: 10
                    )
                    return (domain, outcome)
                }
            }
            var results: [SubjectType: Outcome<[FriendActivityBo]>] = [:]
            results.reserveCapacity(domains.count)
            for try await (domain, outcome) in group {
                results[domain] = outcome
            }
            return results
        }
    }

    private func performMarkFinished(for card: TodayProgressCard) {
        guard let account = activeAccount, let session = container.accountSession, account.userId == session.userId else { return }
        let expectedAccountGen = accountSessionGeneration
        let orchestrator = container.progressOrchestrator
        let collectionStore = container.collectionStore
        let subjectId = card.subject.id
        let subjectType = card.subject.type

        Task { [weak self] in
            let outcome: Outcome<Void>
            do {
                outcome = try await orchestrator.withSubjectLock(subjectId: subjectId) {
                    try await collectionStore.updateCollection(
                        subjectId: subjectId,
                        modify: CollectionModify(type: .done),
                        subjectType: subjectType,
                        expectedSession: session
                    )
                }
            } catch is CancellationError {
                return
            } catch {
                if let self,
                   self.activeAccount == account,
                   self.container.accountSession == session,
                   self.accountSessionGeneration == expectedAccountGen,
                   let failure = try? classifyFailure(error) {
                    self.container.failureNotices.post(failure: failure)
                }
                return
            }

            guard let self,
                  self.activeAccount == account,
                  self.container.accountSession == session,
                  self.accountSessionGeneration == expectedAccountGen else {
                return
            }
            if case .failed(let failure) = outcome {
                self.container.failureNotices.post(failure: failure) { [weak self] in
                    guard let self,
                          self.activeAccount == account,
                          self.container.accountSession == session,
                          self.accountSessionGeneration == expectedAccountGen else {
                        return
                    }
                    self.performMarkFinished(for: card)
                }
            }
        }
    }

    private func isCurrent(account: SignedInAccount, generation: UInt64) -> Bool {
        activeAccount == account && orderTracker.generation == generation
    }

    private func postRefreshFailure(_ failure: Failure) {
        container.failureNotices.post(failure: failure) { [weak self] in
            self?.triggerReload(refresh: true)
        }
    }
}
