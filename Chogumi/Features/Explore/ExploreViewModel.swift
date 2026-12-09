import ChogumiData
import ChogumiModel
import ChogumiUI
import Foundation
import Observation

// MARK: - 单类内容与布局快照

/// 单个条目类型在探索页上的已拉取数据快照（与安卓端 `TypeContent` 语义一致）。
struct ExploreTypeContent: Equatable {
    var shelves: [String: Load<[SubjectBo]>] = [:]
    var todayOnAir: Load<[SubjectBo]> = .pending
    var tileWorks: [String: Load<[SubjectBo]>] = [:]
    var logos: [Int: Load<String?>] = [:]
}

/// 单个条目类型的模块布局与展开后的可见模块列表。
struct ExploreTypeLayout: Equatable {
    var entries: [ShelfEntry]
    var shelves: [ExploreShelf]
    var shelfLayout: [ShelfEntry]

    init(type: SubjectType, today: BangumiSite.CalendarDay, layout: [ShelfEntry]) {
        self.entries = layout
        self.shelves = exploreShelvesFor(type: type, today: today, layout: layout)
        self.shelfLayout = layout
    }
}

/// 探索页单一状态与调度模型（复刻安卓端 `ExploreViewModel` 全部已验证状态机与并发控制）：
/// - 按 `SubjectType` 隔离布局订阅、作品首屏 SWR、今日放送、方块代表作懒加载与公司人物图标；
/// - 切走作品类型时立即取消未落定拉取，仅 `settledShelves` 标为已落定，回切仅补未落定模块；
/// - 单轮失败统一归并向 `container.failureNotices` 播报一次，杜绝多条模块同时炸出失败横幅；
/// - 实时追踪「近期热门」焦点索引与封面氛围色板，驱动顶部全幅 `ImmersiveHeroBackdrop` 实时溶底切换。
@Observable
@MainActor
final class ExploreViewModel {
    let container: AppContainer
    let markOrigin = MarkOrigin()

    #if DEBUG
    @ObservationIgnored let isPreviewMode: Bool
    #endif

    // MARK: - 可观察界面态

    private(set) var selectedType: SubjectType
    private(set) var today: BangumiSite.CalendarDay
    private(set) var contentByType: [SubjectType: ExploreTypeContent] = [:]
    private(set) var layoutLoadByType: [SubjectType: Load<ExploreTypeLayout>] = [:]
    private(set) var contentResetGeneration: UInt64 = 0
    private(set) var heroIndexByType: [SubjectType: Int] = [:]
    private(set) var palettesBySubjectId: [Int: CoverAmbientPalette] = [:]
    private(set) var collectionMarks = CollectionMarks()
    private(set) var isRefreshing = false

    // MARK: - 内部任务与落定跟踪

    @ObservationIgnored private var isStarted = false
    @ObservationIgnored private var settledShelves: [SubjectType: Set<String>] = [:]
    @ObservationIgnored private var shownTilesByType: [SubjectType: Set<String>] = [:]
    @ObservationIgnored private var fetchLifetimes = ExploreFetchLifetimeTracker()
    @ObservationIgnored private var activeTypeFetchTask: Task<Void, Never>?
    @ObservationIgnored private var shelfRetryTasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var layoutObserverTasks: [SubjectType: Task<Void, Never>] = [:]
    @ObservationIgnored private var marksObserverTask: Task<Void, Never>?
    @ObservationIgnored private var tileLoadTasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var tileLoadTokens: [String: UUID] = [:]
    @ObservationIgnored private var logoLoadTasks: [Int: Task<Void, Never>] = [:]
    @ObservationIgnored private var logoLoadTokens: [Int: UUID] = [:]

    // MARK: - 纯初始化（零网络 / 零数据库 / 零副作用；布局保持 `.pending` 直至仓库返回权威配置）

    init(
        container: AppContainer,
        initialType: SubjectType = .anime
    ) {
        let resolvedType = initialType.concreteOrNil ?? .anime
        let currentDay = container.appTime.today
        self.container = container
        self.selectedType = resolvedType
        self.today = currentDay
        #if DEBUG
        self.isPreviewMode = false
        #endif
        for domain in ExplorePresentation.subjectTypes {
            self.contentByType[domain] = ExploreTypeContent()
            self.layoutLoadByType[domain] = .pending
            self.heroIndexByType[domain] = 0
        }
    }

    #if DEBUG
    private init(
        previewContainer: AppContainer,
        selectedType: SubjectType,
        today: BangumiSite.CalendarDay,
        contentByType: [SubjectType: ExploreTypeContent],
        layoutLoadByType: [SubjectType: Load<ExploreTypeLayout>],
        collectionMarks: CollectionMarks = CollectionMarks()
    ) {
        self.container = previewContainer
        self.selectedType = selectedType
        self.today = today
        self.contentByType = contentByType
        self.layoutLoadByType = layoutLoadByType
        self.collectionMarks = collectionMarks
        self.isPreviewMode = true
        for domain in ExplorePresentation.subjectTypes {
            self.heroIndexByType[domain] = 0
        }
    }
    #endif

    isolated deinit {
        cancelAllTasks()
    }

    // MARK: - 生命周期

    func start() {
        #if DEBUG
        if isPreviewMode { return }
        #endif
        guard !isStarted else { return }
        isStarted = true

        let markCoordinator = container.collectionMarkCoordinator
        marksObserverTask = Task { [weak self] in
            let stream = markCoordinator.observeMarks()
            for await marks in stream {
                guard !Task.isCancelled else { break }
                self?.collectionMarks = marks
            }
        }

        let layoutRepo = container.exploreLayoutRepository
        for domain in ExplorePresentation.subjectTypes {
            layoutObserverTasks[domain] = Task { [weak self] in
                let stream = await layoutRepo.layouts(for: domain)
                for await layout in stream {
                    guard !Task.isCancelled else { break }
                    self?.applyLayout(layout, for: domain)
                }
            }
        }
    }

    func stop() {
        guard isStarted else { return }
        isStarted = false
        cancelAllTasks()
    }

    // MARK: - 对外投影与只读查询

    func entries(for type: SubjectType) -> [ExploreEntry] {
        exploreEntriesFor(type: type, today: today)
    }

    func layoutLoad(for type: SubjectType) -> Load<ExploreTypeLayout> {
        layoutLoadByType[type] ?? .pending
    }

    func isLayoutLoaded(for type: SubjectType) -> Bool {
        layoutLoad(for: type).valueOrNil != nil
    }

    func shelves(for type: SubjectType) -> [ExploreShelf] {
        layoutLoad(for: type).valueOrNil?.shelves ?? []
    }

    func shelfLayout(for type: SubjectType) -> [ShelfEntry] {
        layoutLoad(for: type).valueOrNil?.shelfLayout ?? []
    }

    func content(for type: SubjectType) -> ExploreTypeContent {
        contentByType[type] ?? ExploreTypeContent()
    }

    func trendingLoad(for type: SubjectType) -> Load<[SubjectBo]> {
        content(for: type).shelves[trendingShelfID] ?? .pending
    }

    func workLoad(for shelf: ExploreShelf, type: SubjectType) -> Load<[SubjectBo]> {
        guard case .works(let id, _, let contentKind, _) = shelf else {
            return .pending
        }
        let bucket = content(for: type)
        switch contentKind {
        case .todayOnAir:
            return bucket.todayOnAir
        case .search:
            return bucket.shelves[id] ?? .pending
        }
    }

    func heroIndex(for type: SubjectType) -> Int {
        heroIndexByType[type] ?? 0
    }

    func setHeroIndex(_ index: Int, for type: SubjectType) {
        let clamped = max(0, index)
        if heroIndexByType[type] != clamped {
            heroIndexByType[type] = clamped
        }
    }

    func recordResolvedPalette(_ palette: CoverAmbientPalette, for subjectId: Int) {
        if palettesBySubjectId[subjectId] != palette {
            palettesBySubjectId[subjectId] = palette
        }
    }

    func resolvedPalette(for subject: SubjectBo) -> CoverAmbientPalette {
        if let local = palettesBySubjectId[subject.id] {
            return local
        }
        let canonical = container.mediaURLResolver.canonicalCoverKey(for: subject.coverURL)
        if let cached = CoverAmbientPaletteCache.shared.resolveImmediate(
            canonicalKey: canonical,
            subjectId: subject.id
        ) {
            return cached
        }
        return .fallback
    }

    /// 供 `ImmersiveHeroScrollView` 使用的实时全幅氛围背板色态。
    func heroBackdropState(for type: SubjectType) -> HeroBackdropTransitionState {
        guard case .ready(let items, _) = trendingLoad(for: type), !items.isEmpty else {
            return .single(.fallback)
        }
        let limited = Array(items.prefix(ExploreMetrics.heroMaxItems))
        let safeIndex = min(max(0, heroIndex(for: type)), limited.count - 1)
        return .single(resolvedPalette(for: limited[safeIndex]))
    }

    func currentCollectionMark(for subjectId: Int) -> CollectionType? {
        collectionMarks.pending(for: subjectId)?.type ?? collectionMarks.types[subjectId]
    }

    func hasPendingCollectionMark(for subjectId: Int) -> Bool {
        collectionMarks.pending(for: subjectId) != nil
    }

    // MARK: - 交互响应

    func selectType(_ type: SubjectType) {
        guard let concrete = type.concreteOrNil, concrete != selectedType else { return }
        let previousType = selectedType
        selectedType = concrete
        #if DEBUG
        if isPreviewMode { return }
        #endif
        activeTypeFetchTask?.cancel()
        activeTypeFetchTask = nil
        fetchLifetimes.invalidatePageRound(for: previousType)
        cancelShelfRetryTasks(for: previousType)
        if isLayoutLoaded(for: concrete) {
            loadCurrentType(refresh: false)
        }
    }

    func handleTodayChanged(_ newDay: BangumiSite.CalendarDay) {
        guard newDay != today else { return }
        today = newDay
        for domain in ExplorePresentation.subjectTypes {
            guard let existing = layoutLoad(for: domain).valueOrNil else { continue }
            layoutLoadByType[domain] = .ready(
                ExploreTypeLayout(type: domain, today: newDay, layout: existing.shelfLayout),
                fromCache: true
            )
        }
        #if DEBUG
        if isPreviewMode { return }
        #endif
        let todayShelfId = fixedWorkShelfEntry(.todayOnAir).id
        let catchUpShelfId = fixedWorkShelfEntry(.catchUpSeason).id
        settledShelves[.anime]?.remove(todayShelfId)
        settledShelves[.anime]?.remove(catchUpShelfId)
        cancelShelfRetryTask(type: .anime, shelfId: todayShelfId)
        cancelShelfRetryTask(type: .anime, shelfId: catchUpShelfId)
        if selectedType == .anime && isLayoutLoaded(for: .anime) {
            loadCurrentType(refresh: false)
        }
    }

    func handleSessionOrNsfwChanged() {
        #if DEBUG
        if isPreviewMode { return }
        #endif
        activeTypeFetchTask?.cancel()
        activeTypeFetchTask = nil
        fetchLifetimes.resetAll()
        cancelAllShelfRetryTasks()
        settledShelves.removeAll()
        shownTilesByType.removeAll()
        cancelTileAndLogoTasks()
        for domain in ExplorePresentation.subjectTypes {
            contentByType[domain] = ExploreTypeContent()
        }
        contentResetGeneration &+= 1
        if isLayoutLoaded(for: selectedType) {
            loadCurrentType(refresh: false)
        }
    }

    func refreshCurrentType() async {
        #if DEBUG
        if isPreviewMode { return }
        #endif
        let type = selectedType
        settledShelves[type] = []
        isRefreshing = true
        defer { isRefreshing = false }

        if !isLayoutLoaded(for: type),
           let loaded = try? await container.exploreLayoutRepository.layout(for: type) {
            applyLayout(loaded, for: type, triggerFetch: false)
        }
        guard isLayoutLoaded(for: type) else { return }

        let task = startTypeFetch(for: type, refresh: true)
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    /// 懒加载首次滚入视口（或年代药丸选中）的方块数据与公司图标。
    func onTilesShown(type: SubjectType, shelfId: String, tiles: [ExploreTile], drawing: TileDrawing) {
        #if DEBUG
        if isPreviewMode { return }
        #endif
        for tile in tiles {
            let key = tileWorkKey(shelfId: shelfId, tileKey: tile.label.key)
            shownTilesByType[type, default: []].insert(key)
            switch drawing.needs {
            case .works:
                ensureTileWorksLoaded(type: type, key: key, criteria: tile.criteria, refresh: false)
            case .logo:
                if case .company(let personId) = tile.logo {
                    ensurePersonLogoLoaded(type: type, personId: personId)
                }
            }
        }
    }

    func tileWorkKey(shelfId: String, tileKey: String) -> String {
        "\(shelfId)::\(tileKey)"
    }

    func tileWorksLoad(for type: SubjectType, shelfId: String, tileKey: String) -> Load<[SubjectBo]> {
        content(for: type).tileWorks[tileWorkKey(shelfId: shelfId, tileKey: tileKey)] ?? .pending
    }

    func personLogoLoad(for type: SubjectType, personId: Int) -> Load<String?> {
        content(for: type).logos[personId] ?? .pending
    }

    // MARK: - 单模块内联重试（独立追踪生命周期，绝不作废其他仍在加载中的模块）

    func retryTrending(for type: SubjectType) {
        #if DEBUG
        if isPreviewMode { return }
        #endif
        guard type == selectedType else { return }
        settledShelves[type]?.remove(trendingShelfID)
        if var bucket = contentByType[type] {
            bucket.shelves[trendingShelfID] = .pending
            contentByType[type] = bucket
        }
        let criteria = SearchCriteria(subjectType: type, sort: .trends)
        let key = ExploreFetchLifetimeTracker.shelfKey(type: type, shelfId: trendingShelfID)
        shelfRetryTasks[key]?.cancel()
        let scope = fetchLifetimes.beginShelfRetry(type: type, shelfId: trendingShelfID)
        shelfRetryTasks[key] = Task { [weak self] in
            defer { self?.finishShelfRetryTask(scope) }
            guard let self else { return }
            await self.fetchSearchShelf(
                scope: scope,
                type: type,
                shelfId: trendingShelfID,
                criteria: criteria,
                refresh: true,
                retryAction: { [weak self] in
                    self?.retryTrending(for: type)
                }
            )
        }
    }

    func retryShelf(_ shelf: ExploreShelf, for type: SubjectType) {
        #if DEBUG
        if isPreviewMode { return }
        #endif
        guard type == selectedType,
              case .works(let id, _, let contentKind, _) = shelf else {
            return
        }
        settledShelves[type]?.remove(id)
        if var bucket = contentByType[type] {
            switch contentKind {
            case .todayOnAir:
                bucket.todayOnAir = .pending
            case .search:
                bucket.shelves[id] = .pending
            }
            contentByType[type] = bucket
        }
        let key = ExploreFetchLifetimeTracker.shelfKey(type: type, shelfId: id)
        shelfRetryTasks[key]?.cancel()
        let scope = fetchLifetimes.beginShelfRetry(type: type, shelfId: id)
        shelfRetryTasks[key] = Task { [weak self] in
            defer { self?.finishShelfRetryTask(scope) }
            guard let self else { return }
            let retryClosure: @MainActor () -> Void = { [weak self] in
                self?.retryShelf(shelf, for: type)
            }
            switch contentKind {
            case .todayOnAir:
                await self.fetchTodayOnAir(
                    scope: scope,
                    type: type,
                    shelfId: id,
                    refresh: true,
                    retryAction: retryClosure
                )
            case .search(let criteria):
                await self.fetchSearchShelf(
                    scope: scope,
                    type: type,
                    shelfId: id,
                    criteria: criteria,
                    refresh: true,
                    retryAction: retryClosure
                )
            }
        }
    }

    func retryTileWorks(type: SubjectType, shelfId: String, tile: ExploreTile) {
        #if DEBUG
        if isPreviewMode { return }
        #endif
        let key = tileWorkKey(shelfId: shelfId, tileKey: tile.label.key)
        if var bucket = contentByType[type] {
            bucket.tileWorks[key] = .pending
            contentByType[type] = bucket
        }
        ensureTileWorksLoaded(type: type, key: key, criteria: tile.criteria, refresh: true)
    }

    // MARK: - 布局变更与并行拉取状态机

    private func applyLayout(
        _ layout: [ShelfEntry],
        for type: SubjectType,
        triggerFetch: Bool = true
    ) {
        let previousShelves = layoutLoad(for: type).valueOrNil?.shelves ?? []
        let updated = ExploreTypeLayout(type: type, today: today, layout: layout)
        layoutLoadByType[type] = .ready(updated, fromCache: true)

        let previousById = Dictionary(uniqueKeysWithValues: previousShelves.map { ($0.id, $0) })
        let currentIds = Set(updated.shelves.map(\.id))

        if var bucket = contentByType[type] {
            for key in Array(bucket.shelves.keys) where key != trendingShelfID && !currentIds.contains(key) {
                bucket.shelves.removeValue(forKey: key)
                cancelShelfRetryTask(type: type, shelfId: key)
            }
            for shelf in updated.shelves {
                if case .works(let id, _, let newContent, _) = shelf,
                   case .works(_, _, let oldContent, _) = previousById[id],
                   newContent != oldContent {
                    bucket.shelves.removeValue(forKey: id)
                    settledShelves[type]?.remove(id)
                    cancelShelfRetryTask(type: type, shelfId: id)
                }
            }
            contentByType[type] = bucket
        }
        for prev in previousShelves where prev.id != trendingShelfID && !currentIds.contains(prev.id) {
            cancelShelfRetryTask(type: type, shelfId: prev.id)
        }

        if let settled = settledShelves[type] {
            settledShelves[type] = settled.intersection(currentIds)
        }

        if triggerFetch && type == selectedType {
            loadCurrentType(refresh: false)
        }
    }

    private func loadCurrentType(refresh: Bool) {
        guard isLayoutLoaded(for: selectedType) else { return }
        _ = startTypeFetch(for: selectedType, refresh: refresh)
    }

    @discardableResult
    private func startTypeFetch(for type: SubjectType, refresh: Bool) -> Task<Void, Never> {
        activeTypeFetchTask?.cancel()
        guard isLayoutLoaded(for: type) else {
            let emptyTask = Task<Void, Never> {}
            activeTypeFetchTask = emptyTask
            return emptyTask
        }
        if refresh {
            cancelShelfRetryTasks(for: type)
        }
        let scope = fetchLifetimes.beginPageRound(type: type, cancelRetries: refresh)

        let shelvesSnapshot = shelves(for: type)
        let settled = refresh ? Set<String>() : (settledShelves[type] ?? [])
        let shownTiles = shownTilesByType[type] ?? []
        let currentContent = content(for: type)

        let task = Task<Void, Never> { [weak self] in
            guard let self else { return }
            let fullRefreshRetry: @MainActor () -> Void = { [weak self] in
                Task {
                    await self?.refreshCurrentType()
                }
            }
            await withTaskGroup(of: Void.self) { group in
                for shelf in shelvesSnapshot {
                    switch shelf {
                    case .trending(let id, _, let criteria):
                        let isRetrying = self.fetchLifetimes.hasActiveShelfRetry(type: type, shelfId: id)
                        guard refresh || (!settled.contains(id) && !isRetrying) else { continue }
                        group.addTask { [weak self] in
                            await self?.fetchSearchShelf(
                                scope: scope,
                                type: type,
                                shelfId: id,
                                criteria: criteria,
                                refresh: refresh,
                                retryAction: fullRefreshRetry
                            )
                        }

                    case .works(let id, _, let contentKind, _):
                        let isRetrying = self.fetchLifetimes.hasActiveShelfRetry(type: type, shelfId: id)
                        guard refresh || (!settled.contains(id) && !isRetrying) else { continue }
                        switch contentKind {
                        case .todayOnAir:
                            group.addTask { [weak self] in
                                await self?.fetchTodayOnAir(
                                    scope: scope,
                                    type: type,
                                    shelfId: id,
                                    refresh: refresh,
                                    retryAction: fullRefreshRetry
                                )
                            }
                        case .search(let criteria):
                            group.addTask { [weak self] in
                                await self?.fetchSearchShelf(
                                    scope: scope,
                                    type: type,
                                    shelfId: id,
                                    criteria: criteria,
                                    refresh: refresh,
                                    retryAction: fullRefreshRetry
                                )
                            }
                        }

                    case .tiles(let id, _, let tiles, let drawing):
                        switch drawing.needs {
                        case .works:
                            for tile in tiles {
                                let key = self.tileWorkKey(shelfId: id, tileKey: tile.label.key)
                                guard shownTiles.contains(key) else { continue }
                                let needsLoad = refresh || currentContent.tileWorks[key]?.valueOrNil == nil
                                guard needsLoad else { continue }
                                group.addTask { [weak self] in
                                    await self?.fetchTileWorks(
                                        scope: scope,
                                        type: type,
                                        tileKey: key,
                                        criteria: tile.criteria,
                                        refresh: refresh
                                    )
                                }
                            }
                        case .logo:
                            for tile in tiles {
                                let key = self.tileWorkKey(shelfId: id, tileKey: tile.label.key)
                                guard shownTiles.contains(key),
                                      case .company(let personId) = tile.logo else { continue }
                                let needsLoad = refresh || currentContent.logos[personId]?.valueOrNil == nil
                                guard needsLoad else { continue }
                                self.ensurePersonLogoLoaded(type: type, personId: personId, refresh: refresh)
                            }
                        }
                    }
                }
            }
        }
        activeTypeFetchTask = task
        return task
    }

    private func fetchSearchShelf(
        scope: ExploreFetchLifetimeTracker.Scope,
        type: SubjectType,
        shelfId: String,
        criteria: SearchCriteria,
        refresh: Bool,
        retryAction: @escaping @MainActor () -> Void
    ) async {
        let searchRepo = container.searchRepository
        let stream = searchRepo.firstPage(criteria: criteria, refresh: refresh)

        for await load in stream {
            guard !Task.isCancelled, isScopeActive(scope) else { return }
            applyShelfLoad(load, shelfId: shelfId, type: type, scope: scope, retryAction: retryAction)
        }
        if !Task.isCancelled && isScopeActive(scope) {
            settledShelves[type, default: []].insert(shelfId)
        }
    }

    private func fetchTodayOnAir(
        scope: ExploreFetchLifetimeTracker.Scope,
        type: SubjectType,
        shelfId: String,
        refresh: Bool,
        retryAction: @escaping @MainActor () -> Void
    ) async {
        let calendarRepo = container.calendarRepository
        let weekday = today.isoWeekday
        let stream = calendarRepo.getCalendar(refresh: refresh)

        for await load in stream {
            guard !Task.isCancelled, isScopeActive(scope) else { return }
            let mapped: Load<[SubjectBo]> = load.map { calendarMap in
                (calendarMap[weekday] ?? []).map(\.subject)
            }
            var bucket = contentByType[type] ?? ExploreTypeContent()
            if let hidden = bucket.todayOnAir.hiddenFailure(of: mapped) {
                reportScopeFailure(hidden, scope: scope, retryAction: retryAction)
            }
            bucket.todayOnAir = bucket.todayOnAir.advance(to: mapped)
            contentByType[type] = bucket
        }

        if !Task.isCancelled && isScopeActive(scope) {
            settledShelves[type, default: []].insert(shelfId)
        }
    }

    private func applyShelfLoad(
        _ load: Load<[SubjectBo]>,
        shelfId: String,
        type: SubjectType,
        scope: ExploreFetchLifetimeTracker.Scope,
        retryAction: @escaping @MainActor () -> Void
    ) {
        var bucket = contentByType[type] ?? ExploreTypeContent()
        let previous = bucket.shelves[shelfId] ?? .pending
        if let hidden = previous.hiddenFailure(of: load) {
            reportScopeFailure(hidden, scope: scope, retryAction: retryAction)
        }
        bucket.shelves[shelfId] = previous.advance(to: load)
        contentByType[type] = bucket
    }

    private func ensureTileWorksLoaded(
        type: SubjectType,
        key: String,
        criteria: SearchCriteria,
        refresh: Bool
    ) {
        let existing = content(for: type).tileWorks[key]
        if !refresh, let existing, existing.valueOrNil != nil {
            return
        }
        let taskKey = "\(type.rawValue)::\(key)"
        if !refresh, tileLoadTasks[taskKey] != nil {
            return
        }
        tileLoadTasks[taskKey]?.cancel()
        let token = UUID()
        tileLoadTokens[taskKey] = token
        tileLoadTasks[taskKey] = Task { [weak self] in
            defer {
                if let self, self.tileLoadTokens[taskKey] == token {
                    self.tileLoadTokens.removeValue(forKey: taskKey)
                    self.tileLoadTasks.removeValue(forKey: taskKey)
                }
            }
            guard let self else { return }
            await self.fetchTileWorks(
                scope: nil,
                type: type,
                tileKey: key,
                criteria: criteria,
                refresh: refresh
            )
        }
    }

    private func fetchTileWorks(
        scope: ExploreFetchLifetimeTracker.Scope?,
        type: SubjectType,
        tileKey: String,
        criteria: SearchCriteria,
        refresh: Bool
    ) async {
        let searchRepo = container.searchRepository
        let stream = searchRepo.firstPage(criteria: criteria, refresh: refresh)
        for await load in stream {
            guard !Task.isCancelled else { return }
            if let scope, !isScopeActive(scope) { return }
            var bucket = contentByType[type] ?? ExploreTypeContent()
            let previous = bucket.tileWorks[tileKey] ?? .pending
            bucket.tileWorks[tileKey] = previous.advance(to: load)
            contentByType[type] = bucket
        }
    }

    private func ensurePersonLogoLoaded(type: SubjectType, personId: Int, refresh: Bool = false) {
        if !refresh, case .ready = content(for: type).logos[personId] {
            return
        }
        if !refresh, logoLoadTasks[personId] != nil {
            return
        }
        logoLoadTasks[personId]?.cancel()
        let token = UUID()
        logoLoadTokens[personId] = token
        let monoRepo = container.monoRepository
        logoLoadTasks[personId] = Task { [weak self] in
            defer {
                if let self, self.logoLoadTokens[personId] == token {
                    self.logoLoadTokens.removeValue(forKey: personId)
                    self.logoLoadTasks.removeValue(forKey: personId)
                }
            }
            guard let outcome = try? await monoRepo.getPersonImage(id: personId, refresh: refresh),
                  !Task.isCancelled,
                  let self else {
                return
            }
            var bucket = self.contentByType[type] ?? ExploreTypeContent()
            bucket.logos[personId] = outcome.toLoad()
            self.contentByType[type] = bucket
        }
    }

    private func isScopeActive(_ scope: ExploreFetchLifetimeTracker.Scope) -> Bool {
        fetchLifetimes.isScopeActive(scope, selectedType: selectedType)
    }

    private func reportScopeFailure(
        _ failure: Failure,
        scope: ExploreFetchLifetimeTracker.Scope,
        retryAction: @escaping @MainActor () -> Void
    ) {
        guard failure != .sessionChanged, failure != .notLoggedIn else { return }
        guard fetchLifetimes.consumeFailureReportPermit(for: scope, selectedType: selectedType) else {
            return
        }
        container.failureNotices.post(failure: failure, retry: retryAction)
    }

    private func finishShelfRetryTask(_ scope: ExploreFetchLifetimeTracker.Scope) {
        guard case .singleShelfRetry(let key, _, _) = scope else { return }
        if fetchLifetimes.finishShelfRetry(scope) {
            shelfRetryTasks.removeValue(forKey: key)
        }
    }

    private func cancelShelfRetryTask(type: SubjectType, shelfId: String) {
        let key = ExploreFetchLifetimeTracker.shelfKey(type: type, shelfId: shelfId)
        shelfRetryTasks.removeValue(forKey: key)?.cancel()
        fetchLifetimes.cancelShelfRetry(type: type, shelfId: shelfId)
    }

    private func cancelShelfRetryTasks(for type: SubjectType) {
        let prefix = "\(type.rawValue)::"
        for (key, task) in shelfRetryTasks where key.hasPrefix(prefix) {
            task.cancel()
            shelfRetryTasks.removeValue(forKey: key)
        }
        fetchLifetimes.cancelShelfRetries(for: type)
    }

    private func cancelAllShelfRetryTasks() {
        for task in shelfRetryTasks.values {
            task.cancel()
        }
        shelfRetryTasks.removeAll()
    }

    private func cancelTileAndLogoTasks() {
        for task in tileLoadTasks.values {
            task.cancel()
        }
        tileLoadTasks.removeAll()
        tileLoadTokens.removeAll()
        for task in logoLoadTasks.values {
            task.cancel()
        }
        logoLoadTasks.removeAll()
        logoLoadTokens.removeAll()
    }

    private func cancelAllTasks() {
        activeTypeFetchTask?.cancel()
        activeTypeFetchTask = nil
        fetchLifetimes.resetAll()
        cancelAllShelfRetryTasks()
        marksObserverTask?.cancel()
        marksObserverTask = nil
        for task in layoutObserverTasks.values {
            task.cancel()
        }
        layoutObserverTasks.removeAll()
        cancelTileAndLogoTasks()
    }

    // MARK: - 预览夹具工厂

    #if DEBUG
    static func makePreview(
        container: AppContainer,
        selectedType: SubjectType = .anime
    ) -> ExploreViewModel {
        let previewDay = BangumiSite.CalendarDay(year: 2026, month: 4, day: 18)
        let samples: [SubjectBo] = [
            SubjectBo(id: 400602, type: .anime, name: "Sousou no Frieren", nameCn: "葬送的芙莉莲", date: "2023-09-29", ratingScore: 8.8, ratingRank: 22, eps: 28, metaTags: ["奇幻", "治愈", "漫画改"]),
            SubjectBo(id: 424883, type: .anime, name: "Dungeon Meshi", nameCn: "迷宫饭", date: "2024-01-04", ratingScore: 8.3, ratingRank: 98, eps: 24, metaTags: ["奇幻", "美食", "冒险"]),
            SubjectBo(id: 464376, type: .anime, name: "Makeine", nameCn: "败犬女主太多了！", date: "2024-07-13", ratingScore: 8.1, ratingRank: 186, eps: 12, metaTags: ["校园", "恋爱", "轻小说改"]),
            SubjectBo(id: 425998, type: .anime, name: "Girls Band Cry", nameCn: "GIRLS BAND CRY", date: "2024-04-05", ratingScore: 8.0, ratingRank: 228, eps: 13, metaTags: ["原创", "乐队", "青春"]),
            SubjectBo(id: 27364, type: .anime, name: "Hyouka", nameCn: "冰菓", date: "2012-04-22", ratingScore: 8.2, ratingRank: 152, eps: 22, metaTags: ["校园", "推理", "京阿尼"]),
            SubjectBo(id: 1424, type: .anime, name: "K-ON!", nameCn: "轻音少女", date: "2009-04-02", ratingScore: 8.3, ratingRank: 101, eps: 13, metaTags: ["校园", "日常", "音乐"]),
            SubjectBo(id: 9912, type: .anime, name: "Nichijou", nameCn: "日常", date: "2011-04-03", ratingScore: 8.5, ratingRank: 49, eps: 26, metaTags: ["日常", "搞笑", "京阿尼"]),
            SubjectBo(id: 51, type: .anime, name: "CLANNAD", nameCn: "CLANNAD", date: "2007-10-04", ratingScore: 8.4, ratingRank: 74, eps: 23, metaTags: ["校园", "恋爱", "催泪"]),
            SubjectBo(id: 876, type: .anime, name: "Toradora!", nameCn: "龙与虎", date: "2008-10-01", ratingScore: 8.0, ratingRank: 254, eps: 25, metaTags: ["校园", "恋爱", "喜剧"]),
        ]

        var contentMap: [SubjectType: ExploreTypeContent] = [:]
        var layoutMap: [SubjectType: Load<ExploreTypeLayout>] = [:]
        for domain in ExplorePresentation.subjectTypes {
            let layout = defaultShelfLayout(for: domain)
            let resolved = ExploreTypeLayout(type: domain, today: previewDay, layout: layout)
            layoutMap[domain] = .ready(resolved, fromCache: true)

            var content = ExploreTypeContent()
            content.todayOnAir = .ready(Array(samples.prefix(6)), fromCache: true)
            for shelf in resolved.shelves {
                switch shelf {
                case .trending(let id, _, _):
                    content.shelves[id] = .ready(samples, fromCache: true)
                case .works(let id, _, .search, _):
                    content.shelves[id] = .ready(samples, fromCache: true)
                case .works(_, _, .todayOnAir, _):
                    break
                case .tiles(let id, _, let tiles, _):
                    for (idx, tile) in tiles.enumerated() {
                        let rotated = Array(samples.dropFirst(idx % samples.count) + samples.prefix(idx % samples.count))
                        content.tileWorks["\(id)::\(tile.label.key)"] = .ready(rotated, fromCache: true)
                    }
                }
            }
            contentMap[domain] = content
        }

        let marks = CollectionMarks(
            types: [
                400602: .done,
                424883: .doing,
                464376: .wish,
            ]
        )

        return ExploreViewModel(
            previewContainer: container,
            selectedType: selectedType,
            today: previewDay,
            contentByType: contentMap,
            layoutLoadByType: layoutMap,
            collectionMarks: marks
        )
    }
    #endif
}
