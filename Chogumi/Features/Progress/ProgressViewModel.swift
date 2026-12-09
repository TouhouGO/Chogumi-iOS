import ChogumiData
import ChogumiModel
import ChogumiUI
import Foundation
import Observation

/// 进度页内容区展示形态。
enum ProgressContentStage: Equatable, Sendable {
    case loading
    case content
    case empty
    case failed(Failure)
}

/// 「进度」根页面视图模型：
/// - 从本地数据库同步维护全部五种收藏状态的分组缓存与投影，支撑左右 1:1 实时跟手翻页零白屏预显；
/// - 优先对当前选中收藏状态执行缓存优先的后台网络同步，切换状态时保留其他状态已同步标记与本地缓存；
/// - 对在看的逐集作品（动画、三次元）结合 `WatchStateStore.watchHistoryLedger` 与有界并发 `refreshEpisodeHistory` 补全章节和逐集状态；
/// - 响应本地收藏写穿、`EpTapCoordinator` 待提交/活跃/错误流、`CollectionMarkCoordinator` 失败流及业务日跳变；
/// - 严格绑定当前登录账号会话，切换账号或登出时立即作废在途任务并清空上一账号状态。
@Observable
@MainActor
final class ProgressViewModel {
    private static let episodeHydrationConcurrency = 4

    let container: AppContainer
    let markOrigin = MarkOrigin()
    #if DEBUG
    private(set) var isPreviewFixture = false
    #endif

    private(set) var selectedSubjectType: SubjectType?
    private(set) var selectedCollectionType: CollectionType
    private(set) var order: ProgressOrder = ProgressOrder()
    private(set) var selectedTags: Set<String> = []
    var searchQuery: String = "" {
        didSet {
            guard oldValue != searchQuery, !suppressesSearchDidSetReproject else { return }
            reprojectAllStatuses(resetAnchors: true, resetScroll: true)
        }
    }
    var editTarget: CollectionEditTarget?

    private(set) var displayedItemsByStatus: [CollectionType: [UserCollectionBo]] = [:]
    private(set) var matchingItemsByStatus: [CollectionType: [UserCollectionBo]] = [:]
    private(set) var menuTagOptionsByStatus: [CollectionType: [ProgressFilterOption<String>]] = [:]

    private(set) var pendingVisuals: [Int: EpPendingVisual] = [:]
    private(set) var collectionMarks = CollectionMarks()
    private(set) var episodesBySubject: [Int: [EpisodeBo]] = [:]
    private(set) var watchStatesBySubject: [Int: [Int: EpisodeStatus]] = [:]
    private(set) var emptyWatchStateSubjects: Set<Int> = []
    private(set) var latestWatchedAtBySubject: [Int: Int64] = [:]
    private(set) var failedEpisodeSubjects: Set<Int> = []

    private(set) var loadingStatuses: Set<CollectionType> = [.doing]
    private(set) var syncErrorsByStatus: [CollectionType: [SubjectType: Failure]] = [:]
    private(set) var syncedDomainsByStatus: [CollectionType: Set<SubjectType>] = [:]
    /// 切换左上角作品类型范围时递增，驱动活跃槽原位淡变并自动分配归顶滚动槽位而不扰动淡出旧层。
    private(set) var subjectTypeEpoch: Int = 0
    /// 仅在同类型范围下修改排序、方向、标签、行内搜索或账号重置时递增，用于将当前滚动槽位归顶。
    private(set) var scrollResetEpoch: Int = 0

    @ObservationIgnored private var suppressesSearchDidSetReproject = false

    @ObservationIgnored private var activeAccount: SignedInAccount?
    @ObservationIgnored private var allCollectionsByStatus: [CollectionType: [UserCollectionBo]] = [:]
    @ObservationIgnored private var anchoredIdsByStatus: [CollectionType: [Int]] = [:]
    @ObservationIgnored private var hydratedEpisodeSubjects: Set<Int> = []
    @ObservationIgnored private var inFlightHydrationSubjects: Set<Int> = []
    @ObservationIgnored private var pendingForceHydrationSubjects: Set<Int> = []
    @ObservationIgnored private var loadGeneration: UInt64 = 0
    @ObservationIgnored private var hydrationGeneration: UInt64 = 0
    @ObservationIgnored private var localReloadIssuedSeq: UInt64 = 0
    @ObservationIgnored private var localReloadAppliedSeq: UInt64 = 0

    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var hydrationTasks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var observerTasks: [Task<Void, Never>] = []
    @ObservationIgnored private var initialScopeTracker = ProgressInitialScopeTracker()

    var hasOpenedOnce: Bool {
        initialScopeTracker.hasOpenedOnce
    }

    init(container: AppContainer) {
        self.container = container
        let preferredDefault = (container.preferences ?? AppPreferencesSnapshot()).progressDefaultType?.concreteOrNil
        self.selectedSubjectType = ProgressInitialScopeTracker.resolvedDefaultSubjectType(preferredDefault)
        self.selectedCollectionType = .doing
    }

    #if DEBUG
    /// 仅供 `#Preview` 使用的静态夹具初始化器，不发起后台网络请求，同时覆盖全部五态投影。
    init(
        previewContainer: AppContainer,
        items: [UserCollectionBo],
        selectedSubjectType: SubjectType? = nil,
        selectedCollectionType: CollectionType = .doing,
        order: ProgressOrder = ProgressOrder(),
        selectedTags: Set<String> = [],
        episodesBySubject: [Int: [EpisodeBo]] = [:],
        watchStatesBySubject: [Int: [Int: EpisodeStatus]] = [:],
        latestWatchedAtBySubject: [Int: Int64] = [:],
        pendingVisuals: [Int: EpPendingVisual] = [:]
    ) {
        self.container = previewContainer
        self.isPreviewFixture = true
        self.selectedSubjectType = selectedSubjectType?.concreteOrNil
        self.selectedCollectionType = selectedCollectionType
        self.order = order
        self.selectedTags = selectedTags
        self.allCollectionsByStatus = Self.groupCollectionsByStatus(items)
        self.episodesBySubject = episodesBySubject
        self.watchStatesBySubject = watchStatesBySubject
        self.latestWatchedAtBySubject = latestWatchedAtBySubject
        self.pendingVisuals = pendingVisuals
        self.loadingStatuses = []
        let allDomains = Set(ProgressSubjectScope.concreteLoadDomains)
        self.syncedDomainsByStatus = Dictionary(
            uniqueKeysWithValues: CollectionType.progressDisplayOrder.map { ($0, allDomains) }
        )
        reprojectAllStatuses(resetAnchors: true, resetScroll: false)
    }
    #endif

    isolated deinit {
        stopObserving()
        cancelAccountTasks()
    }

    // MARK: - 派生查询与双向绑定属性

    var publicRatingsEnabled: Bool {
        container.resolvedFeatures.publicRatings
    }

    var availableSorts: [ProgressSort] {
        progressSortsFor(type: selectedSubjectType, publicRatings: publicRatingsEnabled)
    }

    var effectiveOrder: ProgressOrder {
        order.on(type: selectedSubjectType, publicRatings: publicRatingsEnabled)
    }

    var targetDomains: [SubjectType] {
        if let concrete = selectedSubjectType?.concreteOrNil {
            return [concrete]
        }
        return ProgressSubjectScope.concreteLoadDomains
    }

    var menuTagOptions: [ProgressFilterOption<String>] {
        menuTagOptionsByStatus[selectedCollectionType] ?? []
    }

    func displayedItems(for status: CollectionType) -> [UserCollectionBo] {
        displayedItemsByStatus[status] ?? []
    }

    func matchingItems(for status: CollectionType) -> [UserCollectionBo] {
        matchingItemsByStatus[status] ?? []
    }

    func activeSyncFailure(for status: CollectionType) -> Failure? {
        guard let errorsByDomain = syncErrorsByStatus[status] else {
            return nil
        }
        for domain in targetDomains {
            if let failure = errorsByDomain[domain] {
                return failure
            }
        }
        return nil
    }

    func contentStage(for status: CollectionType) -> ProgressContentStage {
        if !displayedItems(for: status).isEmpty {
            return .content
        }
        if !matchingItems(for: status).isEmpty {
            return .empty
        }
        let synced = syncedDomainsByStatus[status] ?? []
        let allTargetSynced = targetDomains.allSatisfy { synced.contains($0) }
        if loadingStatuses.contains(status) && !allTargetSynced {
            return .loading
        }
        if let failure = activeSyncFailure(for: status) {
            return .failed(failure)
        }
        if !allTargetSynced {
            return .loading
        }
        return .empty
    }

    var subjectScopeSelection: ProgressSubjectScope {
        get { ProgressSubjectScope(subjectType: selectedSubjectType) }
        set { selectSubjectType(newValue.subjectType) }
    }

    var collectionTypeSelection: CollectionType {
        get { selectedCollectionType }
        set { selectCollectionType(newValue) }
    }

    var sortSelection: ProgressSort {
        get { effectiveOrder.sort }
        set { selectSort(newValue) }
    }

    var reversedSelection: Bool {
        get { effectiveOrder.reversed }
        set { selectDirection(reversed: newValue) }
    }

    func watchStates(for subjectId: Int) -> [Int: EpisodeStatus]? {
        if let states = watchStatesBySubject[subjectId] {
            return states
        }
        if emptyWatchStateSubjects.contains(subjectId) {
            return [:]
        }
        return nil
    }

    func resolvedCollectionType(for item: UserCollectionBo) -> CollectionType {
        if let pending = collectionMarks.pending(for: item.subjectId) {
            return pending.type
        }
        return collectionMarks.types[item.subjectId] ?? item.type
    }

    func cardPresentation(for item: UserCollectionBo) -> ProgressCardPresentation {
        ProgressPresentation.cardPresentation(
            for: item,
            episodes: episodesBySubject[item.subjectId],
            watchStates: watchStates(for: item.subjectId),
            loadFailed: failedEpisodeSubjects.contains(item.subjectId),
            pending: pendingVisuals[item.subjectId],
            today: container.appTime.today
        )
    }

    func gridCellPresentation(
        for item: UserCollectionBo,
        collectionType: CollectionType
    ) -> ProgressGridCellPresentation {
        ProgressPresentation.gridCellPresentation(
            for: item,
            selectedCollectionType: collectionType,
            episodes: episodesBySubject[item.subjectId],
            watchStates: watchStates(for: item.subjectId),
            loadFailed: failedEpisodeSubjects.contains(item.subjectId),
            pending: pendingVisuals[item.subjectId],
            today: container.appTime.today
        )
    }

    // MARK: - 生命周期与事件订阅

    func startObserving() {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        var didSyncInitialScopeOnFirstOpen = false
        let preferredDefault = (container.preferences ?? AppPreferencesSnapshot()).progressDefaultType?.concreteOrNil
        if case .applyPreferred(let updatedType) = initialScopeTracker.resolveFirstOpen(
            currentSelection: selectedSubjectType,
            preferredDefault: preferredDefault
        ) {
            selectedSubjectType = updatedType
            subjectTypeEpoch &+= 1
            reprojectAllStatuses(resetAnchors: true, resetScroll: false)
            didSyncInitialScopeOnFirstOpen = true
        }
        guard observerTasks.isEmpty else {
            if didSyncInitialScopeOnFirstOpen {
                startCollectionSync(status: selectedCollectionType, refresh: false, resetOrder: true)
            }
            return
        }

        let collectionStore = container.collectionStore
        let watchStateStore = container.watchStateStore
        let epTapCoordinator = container.epTapCoordinator
        let markCoordinator = container.collectionMarkCoordinator

        observerTasks.append(
            Task { [weak self] in
                for await _ in collectionStore.observeLocalChanges() {
                    guard !Task.isCancelled, let self else { break }
                    await self.reloadFromLocalDatabase()
                }
            }
        )

        observerTasks.append(
            Task { [weak self] in
                for await _ in watchStateStore.observeLocalChanges() {
                    guard !Task.isCancelled, let self else { break }
                    await self.reloadFromLocalDatabase()
                }
            }
        )

        observerTasks.append(
            Task { [weak self] in
                for await map in epTapCoordinator.observePending() {
                    guard !Task.isCancelled, let self else { break }
                    if self.pendingVisuals != map {
                        self.pendingVisuals = map
                    }
                    await self.reloadFromLocalDatabase()
                }
            }
        )

        observerTasks.append(
            Task { [weak self] in
                var hasSeenInitial = false
                for await _ in epTapCoordinator.observeActive() {
                    guard !Task.isCancelled, let self else { break }
                    if hasSeenInitial {
                        await self.reloadFromLocalDatabase()
                    }
                    hasSeenInitial = true
                }
            }
        )

        observerTasks.append(
            Task { [weak self] in
                for await marks in markCoordinator.observeMarks() {
                    guard !Task.isCancelled, let self else { break }
                    if self.collectionMarks != marks {
                        self.collectionMarks = marks
                    }
                }
            }
        )

        let previousActiveAccount = activeAccount
        handleSessionStateChanged(container.sessionState)
        if didSyncInitialScopeOnFirstOpen,
           case .authenticated(let account) = container.sessionState,
           previousActiveAccount == account {
            startCollectionSync(status: selectedCollectionType, refresh: false, resetOrder: true)
        }
    }

    func stopObserving() {
        for task in observerTasks {
            task.cancel()
        }
        observerTasks.removeAll()
    }

    func handleSessionStateChanged(_ state: SessionState) {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        switch state {
        case .authenticated(let account):
            if activeAccount != account {
                cancelAccountTasks()
                resetAccountData()
                activeAccount = account
                startCollectionSync(status: selectedCollectionType, refresh: false, resetOrder: true)
            } else if loadTask == nil && (syncedDomainsByStatus[selectedCollectionType] ?? []).isEmpty {
                startCollectionSync(status: selectedCollectionType, refresh: false, resetOrder: true)
            }

        case .initializing, .unauthenticated, .initializationError:
            if activeAccount != nil || !allCollectionsByStatus.isEmpty {
                cancelAccountTasks()
                resetAccountData()
                activeAccount = nil
            }
        }
    }

    func handleTodayChanged() {
        reprojectAllStatuses(resetAnchors: false, resetScroll: false)
    }

    func handlePublicRatingsChanged() {
        let shouldReorder = order.sort == .publicRating
        reprojectAllStatuses(resetAnchors: shouldReorder, resetScroll: shouldReorder)
    }

    // MARK: - 筛选、排序与外部预置条件

    func applyLaunchPreset(_ preset: ProgressLaunchPreset) {
        initialScopeTracker.markExplicitScopeApplied()
        let normalizedType = preset.subjectType?.concreteOrNil
        let normalizedStatus = CollectionType.choices.contains(preset.collectionType)
            ? preset.collectionType
            : .doing

        let subjectTypeChanged = selectedSubjectType != normalizedType
        let hadSearchQuery = !searchQuery.isEmpty
        let filterChanged = subjectTypeChanged || !selectedTags.isEmpty || hadSearchQuery
        selectedSubjectType = normalizedType
        selectedCollectionType = normalizedStatus
        selectedTags.removeAll()
        if subjectTypeChanged {
            subjectTypeEpoch &+= 1
        }
        if hadSearchQuery {
            suppressesSearchDidSetReproject = true
            searchQuery = ""
            suppressesSearchDidSetReproject = false
        }
        if filterChanged {
            reprojectAllStatuses(resetAnchors: true, resetScroll: !subjectTypeChanged)
        }
        #if DEBUG
        if isPreviewFixture {
            return
        }
        #endif
        startCollectionSync(status: normalizedStatus, refresh: false, resetOrder: filterChanged)
    }

    func selectSubjectType(_ type: SubjectType?) {
        initialScopeTracker.markExplicitScopeApplied()
        let normalized = type?.concreteOrNil
        guard selectedSubjectType != normalized else { return }
        selectedSubjectType = normalized
        subjectTypeEpoch &+= 1
        reprojectAllStatuses(resetAnchors: true, resetScroll: false)
        #if DEBUG
        if isPreviewFixture {
            return
        }
        #endif
        startCollectionSync(status: selectedCollectionType, refresh: false, resetOrder: true)
    }

    func selectCollectionType(_ collectionType: CollectionType) {
        guard CollectionType.choices.contains(collectionType),
              selectedCollectionType != collectionType else {
            return
        }
        selectedCollectionType = collectionType
        #if DEBUG
        if isPreviewFixture {
            return
        }
        #endif
        startCollectionSync(status: collectionType, refresh: false, resetOrder: false)
    }

    func selectSort(_ sort: ProgressSort) {
        guard effectiveOrder.sort != sort else { return }
        order = ProgressOrder(sort: sort, reversed: false)
        reprojectAllStatuses(resetAnchors: true, resetScroll: true)
    }

    func selectDirection(reversed: Bool) {
        let current = effectiveOrder
        guard current.reversed != reversed else { return }
        order = ProgressOrder(sort: current.sort, reversed: reversed)
        reprojectAllStatuses(resetAnchors: true, resetScroll: true)
    }

    func toggleTag(_ tag: String) {
        if selectedTags.contains(tag) {
            selectedTags.remove(tag)
        } else {
            selectedTags.insert(tag)
        }
        reprojectAllStatuses(resetAnchors: true, resetScroll: true)
    }

    func clearTagFilter() {
        guard !selectedTags.isEmpty else { return }
        selectedTags.removeAll()
        reprojectAllStatuses(resetAnchors: true, resetScroll: true)
    }

    func clearSearchQuery() {
        guard !searchQuery.isEmpty else { return }
        searchQuery = ""
    }

    func triggerRefresh(status: CollectionType? = nil) {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        let targetStatus = status ?? selectedCollectionType
        startCollectionSync(status: targetStatus, refresh: true, resetOrder: true)
    }

    func refresh(status: CollectionType? = nil) async {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        let targetStatus = status ?? selectedCollectionType
        let task = startCollectionSync(status: targetStatus, refresh: true, resetOrder: true)
        await withTaskCancellationHandler {
            await task?.value
        } onCancel: {
            task?.cancel()
        }
    }

    // MARK: - 条目交互动作（统一经 LoginGate 门控）

    func advanceProgress(for item: UserCollectionBo) {
        let resolvedType = ProgressPresentation.resolvedSubjectType(for: item)
        let episodes = episodesBySubject[item.subjectId] ?? []
        let today = container.appTime.today
        container.makeLoginGate().run {
            guard let session = container.accountSession else { return }
            container.epTapCoordinator.advance(
                origin: .progress,
                subject: ProgressSubject(
                    subjectId: item.subjectId,
                    subjectType: resolvedType,
                    episodes: episodes,
                    totalEps: item.subject?.eps ?? 0,
                    totalVols: item.subject?.volumes ?? 0,
                    hasCollection: true
                ),
                today: today,
                expectedSession: session
            )
        }
    }

    func markFinished(for item: UserCollectionBo) {
        updateCollectionState(for: item, targetType: .done)
    }

    func startDoing(for item: UserCollectionBo) {
        updateCollectionState(for: item, targetType: .doing)
    }

    func openEditSheet(for item: UserCollectionBo) {
        editTarget = CollectionEditTarget(id: item.subjectId, fallbackSubject: item.subject)
    }

    // MARK: - 内部数据同步与逐集补全

    private func updateCollectionState(for item: UserCollectionBo, targetType: CollectionType) {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        let subjectId = item.subjectId
        let resolvedType = ProgressPresentation.resolvedSubjectType(for: item).concreteOrNil
        let orchestrator = container.progressOrchestrator
        let store = container.collectionStore
        let notices = container.failureNotices

        container.makeLoginGate().run {
            guard let session = self.container.accountSession else { return }
            Task {
                do {
                    let result = try await orchestrator.withSubjectLock(subjectId: subjectId) {
                        try await store.updateCollection(
                            subjectId: subjectId,
                            modify: CollectionModify(type: targetType),
                            subjectType: resolvedType,
                            expectedSession: session
                        )
                    }
                    if case .failed(let failure) = result,
                       failure != .sessionChanged,
                       failure != .notLoggedIn {
                        notices.post(failure: failure)
                    }
                } catch is CancellationError {
                    return
                } catch {
                    if let failure = try? classifyFailure(error),
                       failure != .sessionChanged,
                       failure != .notLoggedIn {
                        notices.post(failure: failure)
                    }
                }
            }
        }
    }

    @discardableResult
    private func startCollectionSync(
        status: CollectionType,
        refresh: Bool,
        resetOrder: Bool
    ) -> Task<Void, Never>? {
        guard case .authenticated(let account) = container.sessionState else {
            return nil
        }

        loadTask?.cancel()
        loadGeneration &+= 1
        let generation = loadGeneration
        let domains = targetDomains

        if var errors = syncErrorsByStatus[status] {
            for domain in domains {
                errors.removeValue(forKey: domain)
            }
            syncErrorsByStatus[status] = errors.isEmpty ? nil : errors
        }
        loadingStatuses = [status]
        if resetOrder {
            // 对齐安卓 ProgressViewModel.refresh：立刻按现有缓存重排并锁定，
            // 避免慢网或无变更回包时重排滞后到下一次 +1 打卡才触发导致条目跳位。
            reprojectStatus(status, resetAnchor: true)
        }

        let collectionStore = container.collectionStore
        let task = Task { [weak self] in
            guard let self else { return }
            await self.reloadFromLocalDatabase()
            guard !Task.isCancelled,
                  self.loadGeneration == generation,
                  self.activeAccount == account else {
                return
            }

            if refresh {
                self.scheduleEpisodeHydration(for: status, forceRefresh: true)
            }

            let roundFailures = await withTaskGroup(of: (SubjectType, Failure?).self) { group in
                for domain in domains {
                    group.addTask { [weak self] in
                        var domainFailure: Failure?
                        let stream = collectionStore.getUserCollections(
                            subjectType: domain,
                            type: status,
                            refresh: refresh
                        )
                        for await result in stream {
                            guard !Task.isCancelled else { return (domain, nil) }
                            switch result {
                            case .pending:
                                break
                            case .ready(let items, let fromCache):
                                await self?.applyDomainCollections(
                                    domain: domain,
                                    status: status,
                                    items: items,
                                    fromCache: fromCache,
                                    forceHydration: refresh && !fromCache,
                                    generation: generation,
                                    account: account
                                )
                            case .failed(let failure):
                                domainFailure = failure
                                await self?.recordDomainFailure(
                                    domain: domain,
                                    status: status,
                                    failure: failure,
                                    generation: generation,
                                    account: account
                                )
                            }
                        }
                        return (domain, domainFailure)
                    }
                }

                var collected: [SubjectType: Failure] = [:]
                for await (domain, failure) in group {
                    if let failure, failure != .sessionChanged, failure != .notLoggedIn {
                        collected[domain] = failure
                    } else {
                        self.markDomainSettled(
                            domain: domain,
                            status: status,
                            generation: generation,
                            account: account
                        )
                    }
                }
                return collected
            }

            guard !Task.isCancelled,
                  self.loadGeneration == generation,
                  self.activeAccount == account else {
                return
            }

            await self.reloadFromLocalDatabase()
            guard !Task.isCancelled,
                  self.loadGeneration == generation,
                  self.activeAccount == account else {
                return
            }

            self.loadingStatuses.remove(status)
            self.reprojectStatus(status, resetAnchor: false)
            self.loadTask = nil

            let firstFailure = ProgressSubjectScope.concreteLoadDomains
                .compactMap { roundFailures[$0] }
                .first
            if let firstFailure, !self.matchingItems(for: status).isEmpty {
                self.container.failureNotices.post(failure: firstFailure) { [weak self] in
                    self?.triggerRefresh(status: status)
                }
            }
        }
        loadTask = task
        return task
    }

    private func applyDomainCollections(
        domain: SubjectType,
        status: CollectionType,
        items: [UserCollectionBo],
        fromCache: Bool,
        forceHydration: Bool,
        generation: UInt64,
        account: SignedInAccount
    ) async {
        guard loadGeneration == generation,
              activeAccount == account else {
            return
        }
        if !fromCache {
            if var errors = syncErrorsByStatus[status] {
                errors.removeValue(forKey: domain)
                syncErrorsByStatus[status] = errors.isEmpty ? nil : errors
            }
            syncedDomainsByStatus[status, default: []].insert(domain)
        }

        var merged = (allCollectionsByStatus[status] ?? []).filter {
            ProgressPresentation.resolvedSubjectType(for: $0) != domain
        }
        merged.append(contentsOf: items)
        allCollectionsByStatus[status] = merged

        var affectedStatuses: Set<CollectionType> = [status]
        let incomingIds = Set(items.map(\.subjectId))
        if !incomingIds.isEmpty {
            for otherStatus in CollectionType.progressDisplayOrder where otherStatus != status {
                if var otherItems = allCollectionsByStatus[otherStatus] {
                    let beforeCount = otherItems.count
                    otherItems.removeAll { incomingIds.contains($0.subjectId) }
                    if otherItems.count != beforeCount {
                        allCollectionsByStatus[otherStatus] = otherItems
                        affectedStatuses.insert(otherStatus)
                    }
                }
            }
        }

        invalidateInFlightLocalReloads()
        let metadataSequence = localReloadIssuedSeq
        await hydrateCachedMetadataFromDatabase(
            for: items,
            accountId: account.userId,
            expectedSequence: metadataSequence
        )
        guard loadGeneration == generation, activeAccount == account else { return }
        for affected in affectedStatuses {
            reprojectStatus(affected, resetAnchor: false)
        }
        scheduleEpisodeHydration(for: status, forceRefresh: forceHydration)
    }

    private func recordDomainFailure(
        domain: SubjectType,
        status: CollectionType,
        failure: Failure,
        generation: UInt64,
        account: SignedInAccount
    ) {
        guard loadGeneration == generation,
              activeAccount == account,
              failure != .sessionChanged,
              failure != .notLoggedIn else {
            return
        }
        syncErrorsByStatus[status, default: [:]][domain] = failure
    }

    private func markDomainSettled(
        domain: SubjectType,
        status: CollectionType,
        generation: UInt64,
        account: SignedInAccount
    ) {
        guard loadGeneration == generation, activeAccount == account else { return }
        syncedDomainsByStatus[status, default: []].insert(domain)
        if var errors = syncErrorsByStatus[status] {
            errors.removeValue(forKey: domain)
            syncErrorsByStatus[status] = errors.isEmpty ? nil : errors
        }
    }

    private func invalidateInFlightLocalReloads() {
        localReloadIssuedSeq &+= 1
        localReloadAppliedSeq = localReloadIssuedSeq
    }

    private func reloadFromLocalDatabase() async {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        guard case .authenticated(let account) = container.sessionState else {
            return
        }
        localReloadIssuedSeq &+= 1
        let reloadSeq = localReloadIssuedSeq
        let database = container.cacheDatabase
        let domains = targetDomains
        let domainSet = Set(domains)
        let accountId = account.userId

        do {
            let snapshot = try await Self.fetchLocalAllStatusesSnapshot(
                database: database,
                accountId: accountId,
                domains: domains
            )
            guard !Task.isCancelled,
                  reloadSeq > localReloadAppliedSeq,
                  activeAccount == account,
                  Set(targetDomains) == domainSet else {
                return
            }
            localReloadAppliedSeq = reloadSeq

            for status in CollectionType.progressDisplayOrder {
                var merged = (allCollectionsByStatus[status] ?? []).filter {
                    !domainSet.contains(ProgressPresentation.resolvedSubjectType(for: $0))
                }
                if let fresh = snapshot.collectionsByStatus[status] {
                    merged.append(contentsOf: fresh)
                }
                allCollectionsByStatus[status] = merged
            }

            for (subjectId, episodes) in snapshot.episodesBySubject {
                episodesBySubject[subjectId] = episodes
            }
            for subjectId in snapshot.confirmedZeroEpisodeSubjects where episodesBySubject[subjectId] == nil {
                episodesBySubject[subjectId] = []
            }
            for subjectId in snapshot.trackedSubjectIds {
                if let states = snapshot.watchStatesBySubject[subjectId] {
                    watchStatesBySubject[subjectId] = states
                    emptyWatchStateSubjects.remove(subjectId)
                } else {
                    watchStatesBySubject.removeValue(forKey: subjectId)
                }
                if let latest = snapshot.latestWatchedAtBySubject[subjectId] {
                    latestWatchedAtBySubject[subjectId] = latest
                } else {
                    latestWatchedAtBySubject.removeValue(forKey: subjectId)
                }
            }

            reprojectAllStatuses(resetAnchors: false, resetScroll: false)
            scheduleEpisodeHydration(for: selectedCollectionType, forceRefresh: false)
        } catch {
            // 本地缓存偶发读取异常时保持当前内存投影，交由网络同步流处理。
        }
    }

    private func hydrateCachedMetadataFromDatabase(
        for collections: [UserCollectionBo],
        accountId: Int,
        expectedSequence: UInt64
    ) async {
        let hasTracked = collections.contains {
            EpisodeTracking.tracksEpisodes(ProgressPresentation.resolvedSubjectType(for: $0))
        }
        guard hasTracked else { return }
        let database = container.cacheDatabase
        guard let metadata = try? await Self.fetchLocalEpisodeMetadata(
            database: database,
            accountId: accountId,
            collections: collections
        ) else {
            return
        }
        guard activeAccount?.userId == accountId,
              localReloadAppliedSeq <= expectedSequence else {
            return
        }
        for (subjectId, episodes) in metadata.episodesBySubject {
            episodesBySubject[subjectId] = episodes
        }
        for subjectId in metadata.confirmedZeroEpisodeSubjects where episodesBySubject[subjectId] == nil {
            episodesBySubject[subjectId] = []
        }
        for (subjectId, states) in metadata.watchStatesBySubject {
            watchStatesBySubject[subjectId] = states
        }
        for (subjectId, latest) in metadata.latestWatchedAtBySubject {
            latestWatchedAtBySubject[subjectId] = latest
        }
    }

    private func reprojectAllStatuses(resetAnchors: Bool, resetScroll: Bool) {
        if resetAnchors {
            anchoredIdsByStatus.removeAll()
        }
        if resetScroll {
            scrollResetEpoch &+= 1
        }
        for status in CollectionType.progressDisplayOrder {
            reprojectStatus(status, resetAnchor: false)
        }
    }

    private func reprojectStatus(_ status: CollectionType, resetAnchor: Bool) {
        if resetAnchor {
            anchoredIdsByStatus.removeValue(forKey: status)
        }
        let effectiveAnchor = anchoredIdsByStatus[status]
        let projection = ProgressPresentation.projectPartition(
            collections: allCollectionsByStatus[status] ?? [],
            selectedSubjectType: selectedSubjectType,
            selectedCollectionType: status,
            selectedTags: selectedTags,
            searchQuery: searchQuery,
            order: order,
            publicRatings: publicRatingsEnabled,
            today: container.appTime.today,
            latestWatchedAt: latestWatchedAtBySubject,
            episodesBySubject: episodesBySubject,
            anchoredIds: effectiveAnchor
        )
        if matchingItemsByStatus[status] != projection.matchingItems {
            matchingItemsByStatus[status] = projection.matchingItems
        }
        if menuTagOptionsByStatus[status] != projection.menuTagOptions {
            menuTagOptionsByStatus[status] = projection.menuTagOptions
        }
        if displayedItemsByStatus[status] != projection.displayedItems {
            displayedItemsByStatus[status] = projection.displayedItems
        }
        if !projection.displayedItems.isEmpty {
            anchoredIdsByStatus[status] = projection.displayedItems.map(\.subjectId)
        }
    }

    private func scheduleEpisodeHydration(for status: CollectionType, forceRefresh: Bool) {
        #if DEBUG
        if isPreviewFixture { return }
        #endif
        guard case .authenticated(let account) = container.sessionState else {
            return
        }

        let candidates = matchingItems(for: status).filter { item in
            let type = ProgressPresentation.resolvedSubjectType(for: item)
            return EpisodeTracking.loadsEpisodeStates(subjectType: type, collectionType: item.type)
        }
        guard !candidates.isEmpty else { return }

        if forceRefresh {
            for item in candidates where inFlightHydrationSubjects.contains(item.subjectId) {
                pendingForceHydrationSubjects.insert(item.subjectId)
            }
        }

        let queued = candidates.filter { item in
            let id = item.subjectId
            if inFlightHydrationSubjects.contains(id) {
                return false
            }
            if forceRefresh {
                return true
            }
            return !hydratedEpisodeSubjects.contains(id) && !failedEpisodeSubjects.contains(id)
        }
        guard !queued.isEmpty else { return }

        for item in queued {
            inFlightHydrationSubjects.insert(item.subjectId)
        }

        let taskId = UUID()
        let generation = hydrationGeneration
        let tokenStore = container.tokenStore
        let watchStateStore = container.watchStateStore
        let database = container.cacheDatabase
        let nowMillis = container.appTime.nowMillis

        hydrationTasks[taskId] = Task { [weak self] in
            defer {
                self?.hydrationTasks.removeValue(forKey: taskId)
            }
            guard let self else { return }
            let session: AccountSession
            do {
                session = try await tokenStore.requireSession()
            } catch {
                self.releaseInFlightHydration(for: queued.map(\.subjectId))
                return
            }
            guard !Task.isCancelled,
                  self.hydrationGeneration == generation,
                  self.activeAccount == account,
                  session.userId == account.userId else {
                self.releaseInFlightHydration(for: queued.map(\.subjectId))
                return
            }

            let candidateIds = queued.map(\.subjectId)
            let ledger = (try? await watchStateStore.watchHistoryLedger(
                subjectIds: candidateIds,
                session: session
            )) ?? WatchHistoryLedger(chaptered: [], current: [], withWatchedRecords: [])

            var needsRemote: [UserCollectionBo] = []
            for item in queued {
                let id = item.subjectId
                if !forceRefresh,
                   await self.canSatisfyFromLocalLedger(
                       item: item,
                       ledger: ledger,
                       database: database,
                       nowMillis: nowMillis
                   ) {
                    if self.watchStatesBySubject[id] == nil {
                        self.emptyWatchStateSubjects.insert(id)
                    }
                    self.hydratedEpisodeSubjects.insert(id)
                    self.failedEpisodeSubjects.remove(id)
                    self.inFlightHydrationSubjects.remove(id)
                } else {
                    needsRemote.append(item)
                }
            }
            self.reprojectStatus(status, resetAnchor: false)

            guard !needsRemote.isEmpty else { return }

            await withTaskGroup(of: Void.self) { group in
                var iterator = needsRemote.makeIterator()
                let initialCount = min(Self.episodeHydrationConcurrency, needsRemote.count)
                for _ in 0..<initialCount {
                    if let next = iterator.next() {
                        group.addTask { [weak self] in
                            await self?.hydrateSingleSubjectLoop(
                                item: next,
                                initialForceRefresh: forceRefresh,
                                session: session,
                                account: account,
                                generation: generation
                            )
                        }
                    }
                }
                while await group.next() != nil {
                    guard !Task.isCancelled else {
                        group.cancelAll()
                        break
                    }
                    if let next = iterator.next() {
                        group.addTask { [weak self] in
                            await self?.hydrateSingleSubjectLoop(
                                item: next,
                                initialForceRefresh: forceRefresh,
                                session: session,
                                account: account,
                                generation: generation
                            )
                        }
                    }
                }
            }
        }
    }

    private func canSatisfyFromLocalLedger(
        item: UserCollectionBo,
        ledger: WatchHistoryLedger,
        database: CacheDatabase,
        nowMillis: Int64
    ) async -> Bool {
        let id = item.subjectId
        guard ledger.current.contains(id),
              let cachedEps = episodesBySubject[id],
              !cachedEps.isEmpty else {
            return false
        }
        let fetchedAt = try? await database.episodesFetchedAt(subjectId: id)
        let isStale = CacheTTL.isCacheStale(
            cachedAtMillis: fetchedAt,
            ttlMillis: CacheTTL.episodesMillis,
            nowMillis: nowMillis
        )
        return ProgressPresentation.canReuseCachedEpisodeHistory(
            forceRefresh: false,
            isLedgerCurrent: true,
            cachedEpisodes: cachedEps,
            expectedMainEpisodes: item.subject?.eps ?? 0,
            isChapterCacheStale: isStale
        )
    }

    private func hydrateSingleSubjectLoop(
        item: UserCollectionBo,
        initialForceRefresh: Bool,
        session: AccountSession,
        account: SignedInAccount,
        generation: UInt64
    ) async {
        let subjectId = item.subjectId
        var force = initialForceRefresh
        let watchStateStore = container.watchStateStore

        while !Task.isCancelled {
            do {
                let outcome = try await watchStateStore.refreshEpisodeHistory(
                    subjectId: subjectId,
                    expectedSession: session
                )
                guard !Task.isCancelled,
                      hydrationGeneration == generation,
                      activeAccount == account else {
                    inFlightHydrationSubjects.remove(subjectId)
                    pendingForceHydrationSubjects.remove(subjectId)
                    return
                }

                switch outcome {
                case .success(let history):
                    let entries = (try? await watchStateStore.cachedWatchEntries(
                        subjectId: subjectId,
                        expectedSession: session
                    )) ?? [:]
                    guard !Task.isCancelled,
                          hydrationGeneration == generation,
                          activeAccount == account else {
                        inFlightHydrationSubjects.remove(subjectId)
                        pendingForceHydrationSubjects.remove(subjectId)
                        return
                    }
                    invalidateInFlightLocalReloads()
                    episodesBySubject[subjectId] = history.episodes
                    let states = entries.mapValues(\.status)
                    watchStatesBySubject[subjectId] = states
                    if states.isEmpty {
                        emptyWatchStateSubjects.insert(subjectId)
                    } else {
                        emptyWatchStateSubjects.remove(subjectId)
                    }
                    let latestDone = entries.values
                        .filter { $0.status == .done }
                        .map(\.updatedAtMillis)
                        .max() ?? 0
                    if latestDone > 0 {
                        latestWatchedAtBySubject[subjectId] = latestDone
                    }
                    failedEpisodeSubjects.remove(subjectId)
                    hydratedEpisodeSubjects.insert(subjectId)
                    reprojectAllStatuses(resetAnchors: false, resetScroll: false)

                case .failed(let failure):
                    if episodesBySubject[subjectId] == nil || watchStates(for: subjectId) == nil {
                        failedEpisodeSubjects.insert(subjectId)
                        reprojectAllStatuses(resetAnchors: false, resetScroll: false)
                    }
                    if force,
                       activeSyncFailure(for: item.type) == nil,
                       failure != .sessionChanged,
                       failure != .notLoggedIn {
                        container.failureNotices.post(failure: failure) { [weak self] in
                            self?.triggerRefresh(status: item.type)
                        }
                    }
                }
            } catch {
                inFlightHydrationSubjects.remove(subjectId)
                pendingForceHydrationSubjects.remove(subjectId)
                return
            }

            if pendingForceHydrationSubjects.remove(subjectId) != nil {
                force = true
            } else {
                inFlightHydrationSubjects.remove(subjectId)
                return
            }
        }

        inFlightHydrationSubjects.remove(subjectId)
        pendingForceHydrationSubjects.remove(subjectId)
    }

    private func releaseInFlightHydration(for subjectIds: [Int]) {
        for id in subjectIds {
            inFlightHydrationSubjects.remove(id)
            pendingForceHydrationSubjects.remove(id)
        }
    }

    private func cancelAccountTasks() {
        loadGeneration &+= 1
        hydrationGeneration &+= 1
        invalidateInFlightLocalReloads()
        loadTask?.cancel()
        loadTask = nil
        for task in hydrationTasks.values {
            task.cancel()
        }
        hydrationTasks.removeAll()
    }

    private func resetAccountData() {
        invalidateInFlightLocalReloads()
        allCollectionsByStatus.removeAll()
        displayedItemsByStatus.removeAll()
        matchingItemsByStatus.removeAll()
        menuTagOptionsByStatus.removeAll()
        pendingVisuals.removeAll()
        collectionMarks = CollectionMarks()
        episodesBySubject.removeAll()
        watchStatesBySubject.removeAll()
        emptyWatchStateSubjects.removeAll()
        latestWatchedAtBySubject.removeAll()
        failedEpisodeSubjects.removeAll()
        hydratedEpisodeSubjects.removeAll()
        inFlightHydrationSubjects.removeAll()
        pendingForceHydrationSubjects.removeAll()
        syncErrorsByStatus.removeAll()
        syncedDomainsByStatus.removeAll()
        anchoredIdsByStatus.removeAll()
        if !searchQuery.isEmpty {
            suppressesSearchDidSetReproject = true
            searchQuery = ""
            suppressesSearchDidSetReproject = false
        }
        editTarget = nil
        loadingStatuses = [selectedCollectionType]
        subjectTypeEpoch &+= 1
        scrollResetEpoch &+= 1
    }

    private nonisolated static func groupCollectionsByStatus(
        _ items: [UserCollectionBo]
    ) -> [CollectionType: [UserCollectionBo]] {
        var grouped: [CollectionType: [UserCollectionBo]] = [:]
        for status in CollectionType.progressDisplayOrder {
            grouped[status] = []
        }
        for item in items where CollectionType.choices.contains(item.type) {
            grouped[item.type, default: []].append(item)
        }
        return grouped
    }

    // MARK: - 并发安全的本地 SQLite 快照读取

    private struct LocalEpisodeMetadata: Sendable {
        let trackedSubjectIds: [Int]
        let episodesBySubject: [Int: [EpisodeBo]]
        let confirmedZeroEpisodeSubjects: Set<Int>
        let watchStatesBySubject: [Int: [Int: EpisodeStatus]]
        let latestWatchedAtBySubject: [Int: Int64]
    }

    private struct LocalAllStatusesSnapshot: Sendable {
        let collectionsByStatus: [CollectionType: [UserCollectionBo]]
        let trackedSubjectIds: [Int]
        let episodesBySubject: [Int: [EpisodeBo]]
        let confirmedZeroEpisodeSubjects: Set<Int>
        let watchStatesBySubject: [Int: [Int: EpisodeStatus]]
        let latestWatchedAtBySubject: [Int: Int64]
    }

    @concurrent
    private static func fetchLocalAllStatusesSnapshot(
        database: CacheDatabase,
        accountId: Int,
        domains: [SubjectType]
    ) async throws -> LocalAllStatusesSnapshot {
        var records: [UserCollectionRecord] = []
        for domain in domains {
            let domainRows = try await database.userCollections(
                accountId: accountId,
                subjectType: domain.rawValue,
                type: nil
            )
            records.append(contentsOf: domainRows)
        }
        guard !records.isEmpty else {
            return LocalAllStatusesSnapshot(
                collectionsByStatus: groupCollectionsByStatus([]),
                trackedSubjectIds: [],
                episodesBySubject: [:],
                confirmedZeroEpisodeSubjects: [],
                watchStatesBySubject: [:],
                latestWatchedAtBySubject: [:]
            )
        }
        let subjectIds = records.map(\.subjectId)
        let subjects = try await database.subjects(ids: subjectIds)
        let subjectMap = Dictionary(uniqueKeysWithValues: subjects.map { ($0.id, $0.toBo()) })
        let collections = records.map { $0.toBo(subject: subjectMap[$0.subjectId]) }

        let metadata = try await fetchLocalEpisodeMetadata(
            database: database,
            accountId: accountId,
            collections: collections
        )
        return LocalAllStatusesSnapshot(
            collectionsByStatus: groupCollectionsByStatus(collections),
            trackedSubjectIds: metadata.trackedSubjectIds,
            episodesBySubject: metadata.episodesBySubject,
            confirmedZeroEpisodeSubjects: metadata.confirmedZeroEpisodeSubjects,
            watchStatesBySubject: metadata.watchStatesBySubject,
            latestWatchedAtBySubject: metadata.latestWatchedAtBySubject
        )
    }

    @concurrent
    private static func fetchLocalEpisodeMetadata(
        database: CacheDatabase,
        accountId: Int,
        collections: [UserCollectionBo]
    ) async throws -> LocalEpisodeMetadata {
        var trackedSeen = Set<Int>()
        var trackedSubjectIds: [Int] = []
        var episodeStateSeen = Set<Int>()
        var episodeStateSubjectIds: [Int] = []

        for item in collections {
            let resolvedType = item.subjectType.concreteOrNil
                ?? item.subject?.type.concreteOrNil
                ?? .unknown
            guard EpisodeTracking.tracksEpisodes(resolvedType) else { continue }
            if trackedSeen.insert(item.subjectId).inserted {
                trackedSubjectIds.append(item.subjectId)
            }
            if EpisodeTracking.loadsEpisodeStates(subjectType: resolvedType, collectionType: item.type),
               episodeStateSeen.insert(item.subjectId).inserted {
                episodeStateSubjectIds.append(item.subjectId)
            }
        }

        guard !trackedSubjectIds.isEmpty else {
            return LocalEpisodeMetadata(
                trackedSubjectIds: [],
                episodesBySubject: [:],
                confirmedZeroEpisodeSubjects: [],
                watchStatesBySubject: [:],
                latestWatchedAtBySubject: [:]
            )
        }

        let episodes = try await database.episodes(subjectIds: trackedSubjectIds)
        let episodesBySubject = Dictionary(grouping: episodes, by: \.subjectId)

        var confirmedZeroEpisodeSubjects = Set<Int>()
        for id in episodeStateSubjectIds where episodesBySubject[id] == nil {
            if try await database.episodesFetchedAt(subjectId: id) != nil {
                confirmedZeroEpisodeSubjects.insert(id)
            }
        }

        let stateRows = try await database.episodeWatchStates(
            accountId: accountId,
            subjectIds: trackedSubjectIds
        )
        let groupedStates = Dictionary(grouping: stateRows, by: \.subjectId)
        var watchStatesBySubject: [Int: [Int: EpisodeStatus]] = [:]
        var latestWatchedAtBySubject: [Int: Int64] = [:]

        for (subjectId, rows) in groupedStates {
            var map: [Int: EpisodeStatus] = [:]
            map.reserveCapacity(rows.count)
            var maxDoneAt: Int64 = 0
            for row in rows {
                let status = EpisodeStatus.from(row.status) ?? .none
                map[row.episodeId] = status
                if status == .done && row.updatedAtMillis > maxDoneAt {
                    maxDoneAt = row.updatedAtMillis
                }
            }
            watchStatesBySubject[subjectId] = map
            if maxDoneAt > 0 {
                latestWatchedAtBySubject[subjectId] = maxDoneAt
            }
        }

        return LocalEpisodeMetadata(
            trackedSubjectIds: trackedSubjectIds,
            episodesBySubject: episodesBySubject,
            confirmedZeroEpisodeSubjects: confirmedZeroEpisodeSubjects,
            watchStatesBySubject: watchStatesBySubject,
            latestWatchedAtBySubject: latestWatchedAtBySubject
        )
    }
}
