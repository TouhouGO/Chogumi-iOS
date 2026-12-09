import ChogumiData
import ChogumiModel
import ChogumiUI
import Foundation
import Observation

@Observable
@MainActor
final class SubjectStatsViewModel {
    let subjectId: Int
    let container: AppContainer
    let markOrigin = MarkOrigin()
    let coverHint: SubjectCoverHint?

    private(set) var subjectLoad: Load<SubjectBo> = .pending
    private(set) var ratingSplitLoad: Load<SubjectRatingSplit> = .pending
    private(set) var episodesLoad: Load<[EpisodeBo]> = .pending
    private(set) var relationsLoad: Load<[SubjectRelationBo]> = .pending
    private(set) var seriesLoad: Load<SubjectSeries> = .pending
    private(set) var recsLoad: Load<[SubjectBo]> = .pending
    private(set) var recentCollectsLoad: Load<[Int64]> = .pending

    private(set) var layoutLoad: Load<[StatsModule]> = .pending
    private(set) var myRate = 0
    private(set) var watchStates: [Int: EpisodeStatus] = [:]
    private(set) var collectionMarks = CollectionMarks()
    private(set) var ambientPalette: CoverAmbientPalette = .fallback
    private(set) var hasResolvedAmbientPalette = false
    private(set) var hasPlayedPrimaryEntrance = false

    var isArranging = false {
        didSet {
            if isArranging != oldValue {
                activeReadouts.removeAll()
            }
        }
    }
    private(set) var lastHiddenModule: StatsModule?
    private(set) var activeReadouts: [String: String] = [:]

    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var sessionGeneration = 0
    @ObservationIgnored private var lastSeriesInputKey: SeriesInputKey?
    @ObservationIgnored private var layoutEditTail: Task<Void, Never>?
    @ObservationIgnored private var subjectTask: Task<Void, Never>?
    @ObservationIgnored private var ratingSplitTask: Task<Void, Never>?
    @ObservationIgnored private var episodesTask: Task<Void, Never>?
    @ObservationIgnored private var relationsTask: Task<Void, Never>?
    @ObservationIgnored private var recsTask: Task<Void, Never>?
    @ObservationIgnored private var recentCollectsTask: Task<Void, Never>?
    @ObservationIgnored private var personalCollectionTask: Task<Void, Never>?
    @ObservationIgnored private var personalWatchStatesTask: Task<Void, Never>?
    @ObservationIgnored private var observerTasks: [Task<Void, Never>] = []
    @ObservationIgnored private var seriesTask: Task<Void, Never>?
    @ObservationIgnored private var undoDismissTask: Task<Void, Never>?
    #if DEBUG
    @ObservationIgnored private var previewFeaturesOverride: AppFeatures?
    #endif

    private struct SeriesInputKey: Equatable {
        let type: SubjectType
        let relations: [SubjectRelationBo]
    }

    init(subjectId: Int, container: AppContainer) {
        self.subjectId = subjectId
        self.container = container
        let hint = SubjectCoverHintCache.shared.hint(for: subjectId)
        self.coverHint = hint
        if let cachedPalette = CoverAmbientPaletteCache.shared.palette(forSubjectId: subjectId) {
            self.ambientPalette = cachedPalette
            self.hasResolvedAmbientPalette = true
        } else if let rawURL = hint?.coverURL,
                  let immediate = CoverAmbientPaletteCache.shared.resolveImmediate(
                      rawURL: rawURL,
                      resolver: container.mediaURLResolver,
                      subjectId: subjectId,
                      coverQuality: container.preferences?.coverQuality ?? .default
                  ) {
            self.ambientPalette = immediate
            self.hasResolvedAmbientPalette = true
        }
    }

    isolated deinit {
        layoutEditTail?.cancel()
        subjectTask?.cancel()
        ratingSplitTask?.cancel()
        episodesTask?.cancel()
        relationsTask?.cancel()
        recsTask?.cancel()
        recentCollectsTask?.cancel()
        personalCollectionTask?.cancel()
        personalWatchStatesTask?.cancel()
        for task in observerTasks {
            task.cancel()
        }
        seriesTask?.cancel()
        undoDismissTask?.cancel()
    }

    var subject: SubjectBo? {
        subjectLoad.valueOrNil
    }

    /// 偏好尚未落定时为 `nil`（防止冷启动首帧误闪「评分透视已隐藏」）；落定后返回真实功能开关。
    var resolvedEffectiveFeatures: AppFeatures? {
        #if DEBUG
        if let previewFeaturesOverride {
            return previewFeaturesOverride
        }
        #endif
        return container.features
    }

    var resolvedLayoutModules: [StatsModule] {
        guard let stored = layoutLoad.valueOrNil else { return [] }
        return SubjectStatsModulePolicy.resolvingDefaultControversy(in: stored)
    }

    var computedStats: SubjectStats? {
        guard let subject else { return nil }
        let input = SubjectStatsInput(
            subject: subject,
            split: ratingSplitLoad.valueOrNil,
            myRate: myRate,
            episodes: episodesLoad.valueOrNil ?? [],
            watchStates: watchStates,
            series: seriesLoad.valueOrNil,
            recentCollectTimesMillis: recentCollectsLoad.valueOrNil ?? []
        )
        return subjectStatsOf(
            input: input,
            today: container.appTime.today,
            nowMillis: container.appTime.nowMillis
        )
    }

    var availableData: Set<StatsData> {
        guard let stats = computedStats else { return [] }
        let hasSeries = !(seriesLoad.valueOrNil?.isEmpty ?? true)
        let hasRecs = !(recsLoad.valueOrNil?.isEmpty ?? true)
        return availableStatsData(
            stats: stats,
            hasSeries: hasSeries,
            hasRecommendations: hasRecs
        )
    }

    var visibleModules: [StatsModule] {
        guard layoutLoad.valueOrNil != nil else { return [] }
        return SubjectStatsModulePolicy.visibleModules(
            layout: resolvedLayoutModules,
            available: availableData,
            ratingSplit: ratingSplitLoad,
            episodes: episodesLoad,
            series: seriesLoad,
            recs: recsLoad
        )
    }

    var arrangeableModules: [StatsModule] {
        resolvedLayoutModules.filter { !$0.hidden }
    }

    func dependencyState(for data: StatsData) -> StatsModuleLoadState {
        SubjectStatsModulePolicy.dependencyState(
            for: data,
            ratingSplit: ratingSplitLoad,
            episodes: episodesLoad,
            series: seriesLoad,
            recs: recsLoad
        )
    }

    func startIfNeeded() {
        guard !hasStarted else { return }
        hasStarted = true
        startObservers()
        triggerReload(refresh: false)
    }

    func handleSessionChange() {
        guard hasStarted else { return }
        sessionGeneration += 1
        activeReadouts.removeAll()
        myRate = 0
        watchStates = [:]
        startPersonalDataLoad()
        // 账号切换后可能伴随 NSFW 偏好变化，重刷受 NSFW 过滤的关联与推荐子流。
        relationsTask?.cancel()
        recsTask?.cancel()
        seriesTask?.cancel()
        lastSeriesInputKey = nil
        _ = launchRelationsStream(refresh: false)
        _ = launchRecsStream(refresh: false)
    }

    func updateAmbientPalette(_ palette: CoverAmbientPalette) {
        hasResolvedAmbientPalette = true
        if ambientPalette != palette {
            ambientPalette = palette
        }
    }

    func markPrimaryEntrancePlayed() {
        if !hasPlayedPrimaryEntrance {
            hasPlayedPrimaryEntrance = true
        }
    }

    func updateReadout(for moduleId: String, text: String?) {
        if let text, !text.isEmpty {
            if activeReadouts[moduleId] != text {
                activeReadouts[moduleId] = text
            }
        } else if activeReadouts[moduleId] != nil {
            activeReadouts.removeValue(forKey: moduleId)
        }
    }

    func triggerReload(refresh: Bool) {
        Task { [weak self] in
            await self?.reloadAll(refresh: refresh)
        }
    }

    func reloadAll(refresh: Bool) async {
        subjectTask?.cancel()
        ratingSplitTask?.cancel()
        episodesTask?.cancel()
        relationsTask?.cancel()
        recsTask?.cancel()
        recentCollectsTask?.cancel()
        seriesTask?.cancel()
        activeReadouts.removeAll()
        lastSeriesInputKey = nil

        if !refresh {
            seriesLoad = .pending
        }

        let sTask = launchSubjectStream(refresh: refresh)
        let rTask = launchRatingSplitStream(refresh: refresh)
        let eTask = launchEpisodesStream(refresh: refresh)
        let relTask = launchRelationsStream(refresh: refresh)
        let recTask = launchRecsStream(refresh: refresh)
        let colTimeTask = launchRecentCollectsStream(refresh: refresh)
        let (colTask, watchTask) = startPersonalDataLoad()

        await sTask.value
        await rTask.value
        await eTask.value
        await relTask.value
        await recTask.value
        await colTimeTask.value
        await colTask?.value
        await watchTask?.value
        await seriesTask?.value
    }

    func retryRatingSplit() {
        ratingSplitTask?.cancel()
        _ = launchRatingSplitStream(refresh: true)
    }

    func retryEpisodes() {
        episodesTask?.cancel()
        _ = launchEpisodesStream(refresh: true)
    }

    func retryRecs() {
        recsTask?.cancel()
        _ = launchRecsStream(refresh: true)
    }

    func retryRecentCollectTimes() {
        recentCollectsTask?.cancel()
        _ = launchRecentCollectsStream(refresh: true)
    }

    // MARK: - 模块化布局编辑（FIFO 串行队列、原地切画法、原生排序、隐藏/撤销、添加与改名）

    @discardableResult
    private func enqueueLayoutEdit(
        _ operation: @escaping @MainActor (StatsLayoutRepository) async throws -> Void
    ) async -> Bool {
        let previous = layoutEditTail
        let repo = container.statsLayoutRepository
        let task = Task<Bool, Never> { @MainActor [weak self] in
            if let previous {
                await previous.value
            }
            guard !Task.isCancelled else { return false }
            do {
                try await operation(repo)
                return true
            } catch {
                self?.container.failureNotices.post(failure: (error as? Failure) ?? .storage)
                return false
            }
        }
        layoutEditTail = Task { _ = await task.value }
        return await task.value
    }

    func setDrawing(moduleId: String, drawing: StatsDrawing) {
        activeReadouts.removeValue(forKey: moduleId)
        Task { @MainActor [weak self] in
            _ = await self?.enqueueLayoutEdit { repo in
                _ = try await repo.edit { current in
                    SubjectStatsModulePolicy.resolvingDefaultControversy(in: current)
                        .withStatsDrawing(id: moduleId, drawing: drawing)
                }
            }
        }
    }

    func saveModuleEdit(moduleId: String, name: String, drawing: StatsDrawing) async -> Bool {
        activeReadouts.removeValue(forKey: moduleId)
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return await enqueueLayoutEdit { repo in
            _ = try await repo.edit { current in
                let base = SubjectStatsModulePolicy.resolvingDefaultControversy(in: current)
                return base.map { module in
                    guard module.id == moduleId else { return module }
                    let validDrawing = module.data.drawings.contains(drawing) ? drawing : module.drawing
                    return StatsModule(
                        id: module.id,
                        data: module.data,
                        drawing: validDrawing,
                        name: trimmed,
                        hidden: module.hidden
                    )
                }
            }
        }
    }

    @discardableResult
    func hideModule(_ module: StatsModule) async -> Bool {
        activeReadouts.removeValue(forKey: module.id)
        let succeeded = await enqueueLayoutEdit { repo in
            _ = try await repo.edit { current in
                SubjectStatsModulePolicy.resolvingDefaultControversy(in: current)
                    .withoutStatsModule(id: module.id)
            }
        }
        if succeeded {
            lastHiddenModule = module
            scheduleUndoAutoDismiss()
        }
        return succeeded
    }

    func hideModuleFireAndForget(_ module: StatsModule) {
        Task { @MainActor [weak self] in
            _ = await self?.hideModule(module)
        }
    }

    func undoLastHide() {
        guard let module = lastHiddenModule else { return }
        undoDismissTask?.cancel()
        lastHiddenModule = nil
        Task { @MainActor [weak self] in
            let succeeded = await self?.enqueueLayoutEdit { repo in
                _ = try await repo.edit { current in
                    SubjectStatsModulePolicy.resolvingDefaultControversy(in: current)
                        .restoringStatsModule(id: module.id)
                }
            }
            if succeeded == false, let self, self.lastHiddenModule == nil {
                self.lastHiddenModule = module
                self.scheduleUndoAutoDismiss()
            }
        }
    }

    func addOrShowModule(data: StatsData) {
        Task { @MainActor [weak self] in
            var updatedModules: [StatsModule] = []
            let succeeded = await self?.enqueueLayoutEdit { repo in
                updatedModules = try await repo.edit { current in
                    let base = SubjectStatsModulePolicy.resolvingDefaultControversy(in: current)
                    if let hiddenExisting = base.first(where: { $0.data == data && $0.hidden }) {
                        return base.restoringStatsModule(id: hiddenExisting.id)
                    }
                    if data.drawings.count <= 1, base.contains(where: { $0.data == data && !$0.hidden }) {
                        return base
                    }
                    let created = base.newStatsModule(data: data)
                    return base + [created]
                }
            }
            if succeeded == true,
               let hiddenId = self?.lastHiddenModule?.id,
               updatedModules.contains(where: { $0.id == hiddenId && !$0.hidden })
            {
                self?.dismissUndo()
            }
        }
    }

    func moveVisibleModules(fromOffsets: IndexSet, toOffset: Int) {
        Task { @MainActor [weak self] in
            _ = await self?.enqueueLayoutEdit { repo in
                _ = try await repo.edit { current in
                    let base = SubjectStatsModulePolicy.resolvingDefaultControversy(in: current)
                    var visibleIds = base.filter { !$0.hidden }.map(\.id)
                    visibleIds.move(fromOffsets: fromOffsets, toOffset: toOffset)
                    return base.reorderedStats(ids: visibleIds)
                }
            }
        }
    }

    func dismissUndo() {
        undoDismissTask?.cancel()
        lastHiddenModule = nil
    }

    func resetDefaultLayout() {
        undoDismissTask?.cancel()
        lastHiddenModule = nil
        activeReadouts.removeAll()
        Task { @MainActor [weak self] in
            _ = await self?.enqueueLayoutEdit { repo in
                _ = try await repo.edit { _ in
                    SubjectStatsModulePolicy.resolvingDefaultControversy(in: defaultStatsLayout())
                }
            }
        }
    }

    // MARK: - 私有流订阅

    @discardableResult
    private func launchSubjectStream(refresh: Bool) -> Task<Void, Never> {
        let repo = container.subjectRepository
        let id = subjectId
        let task = Task { [weak self] in
            for await next in repo.getSubject(id: id, refresh: refresh) {
                guard !Task.isCancelled, let self else { break }
                self.advanceAndReport(&self.subjectLoad, to: next)
                if let loaded = next.valueOrNil {
                    self.seedAmbientPaletteIfCached(for: loaded)
                    self.recomputeSeriesIfPossible()
                }
            }
        }
        subjectTask = task
        return task
    }

    @discardableResult
    private func launchRatingSplitStream(refresh: Bool) -> Task<Void, Never> {
        let repo = container.subjectRepository
        let id = subjectId
        let task = Task { [weak self] in
            for await next in repo.getRatingSplit(subjectId: id, refresh: refresh) {
                guard !Task.isCancelled, let self else { break }
                self.advanceAndReport(&self.ratingSplitLoad, to: next)
            }
        }
        ratingSplitTask = task
        return task
    }

    @discardableResult
    private func launchEpisodesStream(refresh: Bool) -> Task<Void, Never> {
        let repo = container.subjectRepository
        let id = subjectId
        let task = Task { [weak self] in
            for await next in repo.getEpisodes(subjectId: id, refresh: refresh) {
                guard !Task.isCancelled, let self else { break }
                self.advanceAndReport(&self.episodesLoad, to: next)
            }
        }
        episodesTask = task
        return task
    }

    @discardableResult
    private func launchRelationsStream(refresh: Bool) -> Task<Void, Never> {
        let repo = container.subjectRepository
        let id = subjectId
        let task = Task { [weak self] in
            for await next in repo.getRelations(subjectId: id, refresh: refresh) {
                guard !Task.isCancelled, let self else { break }
                self.advanceAndReport(&self.relationsLoad, to: next)
                switch next {
                case .ready:
                    self.recomputeSeriesIfPossible()
                case .failed(let failure):
                    if self.seriesLoad.valueOrNil == nil {
                        self.seriesLoad = .failed(failure)
                    }
                case .pending:
                    break
                }
            }
        }
        relationsTask = task
        return task
    }

    @discardableResult
    private func launchRecsStream(refresh: Bool) -> Task<Void, Never> {
        let repo = container.subjectRepository
        let id = subjectId
        let task = Task { [weak self] in
            for await next in repo.getRecs(subjectId: id, refresh: refresh) {
                guard !Task.isCancelled, let self else { break }
                self.advanceAndReport(&self.recsLoad, to: next)
            }
        }
        recsTask = task
        return task
    }

    @discardableResult
    private func launchRecentCollectsStream(refresh: Bool) -> Task<Void, Never> {
        let repo = container.subjectRepository
        let id = subjectId
        let task = Task { [weak self] in
            for await next in repo.getRecentCollectTimes(subjectId: id, refresh: refresh) {
                guard !Task.isCancelled, let self else { break }
                self.advanceAndReport(&self.recentCollectsLoad, to: next)
            }
        }
        recentCollectsTask = task
        return task
    }

    private func advanceAndReport<T>(_ current: inout Load<T>, to next: Load<T>) {
        if let hiddenFailure = current.hiddenFailure(of: next),
           hiddenFailure != .sessionChanged,
           hiddenFailure != .notLoggedIn
        {
            container.failureNotices.post(failure: hiddenFailure)
        }
        current = current.advance(to: next)
    }

    private func seedAmbientPaletteIfCached(for subject: SubjectBo) {
        SubjectCoverHintCache.shared.record(
            subjectId: subject.id,
            coverURL: subject.coverURL,
            displayName: subject.displayName
        )
        guard !hasResolvedAmbientPalette else { return }
        if let cached = CoverAmbientPaletteCache.shared.resolveImmediate(
            rawURL: subject.coverURL,
            resolver: container.mediaURLResolver,
            subjectId: subject.id,
            coverQuality: container.preferences?.coverQuality ?? .default
        ) {
            if ambientPalette != cached {
                ambientPalette = cached
            }
            hasResolvedAmbientPalette = true
        }
    }

    @discardableResult
    private func startPersonalDataLoad() -> (Task<Void, Never>?, Task<Void, Never>?) {
        personalCollectionTask?.cancel()
        personalWatchStatesTask?.cancel()
        guard container.isAuthenticated else {
            myRate = 0
            watchStates = [:]
            return (nil, nil)
        }

        let store = container.collectionStore
        let watchStore = container.watchStateStore
        let tokenStore = container.tokenStore
        let id = subjectId

        let generation = sessionGeneration

        let colTask = Task { [weak self] in
            for await next in store.getCollection(subjectId: id) {
                guard !Task.isCancelled, let self, self.sessionGeneration == generation else { break }
                switch next {
                case .ready(let collection, _):
                    self.myRate = collection?.rate ?? 0
                case .failed(.notLoggedIn):
                    self.myRate = 0
                case .pending, .failed:
                    break
                }
            }
        }

        let watchTask = Task { [weak self] in
            guard let session = try? await tokenStore.requireSession() else {
                guard !Task.isCancelled, let self, self.sessionGeneration == generation else { return }
                if !self.container.isAuthenticated {
                    self.watchStates = [:]
                }
                return
            }
            if let cached = try? await watchStore.cachedWatchStates(subjectId: id, expectedSession: session),
               !cached.isEmpty
            {
                guard !Task.isCancelled, let self, self.sessionGeneration == generation else { return }
                self.watchStates = cached
            }
            if let outcome = try? await watchStore.refreshEpisodeWatchStates(subjectId: id, expectedSession: session),
               !Task.isCancelled
            {
                switch outcome {
                case .success(let refreshed):
                    let latest = (try? await watchStore.cachedWatchStates(subjectId: id, expectedSession: session)) ?? refreshed
                    guard !Task.isCancelled, let self, self.sessionGeneration == generation, self.container.isAuthenticated else {
                        return
                    }
                    self.watchStates = latest
                case .failed(.http(status: 404, _)), .failed(.notLoggedIn):
                    guard !Task.isCancelled, let self, self.sessionGeneration == generation else { return }
                    self.watchStates = [:]
                case .failed:
                    break
                }
            }
        }

        personalCollectionTask = colTask
        personalWatchStatesTask = watchTask
        return (colTask, watchTask)
    }

    private func reloadUserLocalState() async {
        let generation = sessionGeneration
        guard container.isAuthenticated else {
            myRate = 0
            watchStates = [:]
            return
        }
        guard let session = try? await container.tokenStore.requireSession(),
              generation == sessionGeneration,
              container.isAuthenticated else {
            return
        }
        do {
            let collection = try await container.collectionStore.cachedCollection(
                subjectId: subjectId,
                expectedSession: session
            )
            if generation == sessionGeneration, container.isAuthenticated {
                myRate = collection?.rate ?? 0
            }
        } catch {
            // 本地缓存读取失败时保留既有评分状态
        }
        if let states = try? await container.watchStateStore.cachedWatchStates(
            subjectId: subjectId,
            expectedSession: session
        ), generation == sessionGeneration, container.isAuthenticated {
            watchStates = states
        }
    }

    private func startObservers() {
        for task in observerTasks {
            task.cancel()
        }
        observerTasks.removeAll()

        let statsLayoutRepo = container.statsLayoutRepository
        let markCoordinator = container.collectionMarkCoordinator
        let epTap = container.epTapCoordinator
        let collectionStore = container.collectionStore
        let watchStateStore = container.watchStateStore

        observerTasks.append(Task { [weak self] in
            let stream = statsLayoutRepo.observe()
            for await modules in stream {
                guard !Task.isCancelled, let self else { break }
                self.layoutLoad = .ready(modules, fromCache: true)
            }
        })

        observerTasks.append(Task { [weak self] in
            let stream = markCoordinator.observeMarks()
            for await marks in stream {
                guard !Task.isCancelled, let self else { break }
                self.collectionMarks = marks
            }
        })

        observerTasks.append(Task { [weak self] in
            let stream = epTap.observeActive()
            for await _ in stream {
                guard !Task.isCancelled, let self else { break }
                await self.reloadUserLocalState()
            }
        })

        observerTasks.append(Task { [weak self] in
            let stream = collectionStore.observeLocalChanges()
            for await _ in stream {
                guard !Task.isCancelled, let self else { break }
                await self.reloadUserLocalState()
            }
        })

        observerTasks.append(Task { [weak self] in
            let stream = watchStateStore.observeLocalChanges()
            for await changedIds in stream {
                guard !Task.isCancelled, let self else { break }
                if changedIds.contains(self.subjectId) {
                    await self.reloadUserLocalState()
                }
            }
        })
    }

    private func recomputeSeriesIfPossible() {
        guard let subject else { return }
        guard subject.type.concreteOrNil != nil else {
            seriesTask?.cancel()
            seriesLoad = .ready(SubjectSeries(before: [], after: []), fromCache: false)
            return
        }
        guard let relations = relationsLoad.valueOrNil else { return }
        if relations.isEmpty {
            seriesTask?.cancel()
            lastSeriesInputKey = SeriesInputKey(type: subject.type, relations: [])
            seriesLoad = .ready(SubjectSeries(before: [], after: []), fromCache: false)
            return
        }
        let nextKey = SeriesInputKey(type: subject.type, relations: relations)
        guard nextKey != lastSeriesInputKey else { return }
        lastSeriesInputKey = nextKey
        seriesTask?.cancel()
        let repo = container.subjectRepository
        let id = subject.id
        let type = subject.type
        seriesTask = Task { [weak self] in
            let resolved = await repo.getSeries(subjectId: id, type: type, relations: relations)
            guard !Task.isCancelled, let self, self.lastSeriesInputKey == nextKey else { return }
            self.seriesLoad = .ready(resolved, fromCache: false)
        }
    }

    private func scheduleUndoAutoDismiss() {
        undoDismissTask?.cancel()
        undoDismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: SubjectStatsMetrics.undoDismissNanoseconds)
            guard !Task.isCancelled, let self else { return }
            self.lastHiddenModule = nil
        }
    }
}

#if DEBUG
extension SubjectStatsViewModel {
    enum PreviewStyle {
        case consensual
        case polarizedWithPartialFailure
    }

    static func makePreview(
        container: AppContainer,
        style: PreviewStyle,
        arranging: Bool = false
    ) -> SubjectStatsViewModel {
        let vm = SubjectStatsViewModel(subjectId: 400_602, container: container)
        vm.hasStarted = true
        vm.isArranging = arranging
        vm.markPrimaryEntrancePlayed()
        vm.previewFeaturesOverride = AppFeatures(
            community: true,
            publicRatings: true,
            coverScores: true,
            friendMarks: true
        )

        let counts: [Int]
        let score: Double
        let rank: Int
        let votes: Int
        let myRate: Int
        let titleCn: String
        let titleJp: String

        switch style {
        case .consensual:
            counts = [160, 120, 180, 310, 620, 1480, 3620, 7950, 8240, 5730]
            score = 8.75
            rank = 6
            votes = 28_410
            myRate = 9
            titleCn = "葬送的芙莉莲"
            titleJp = "葬送のフリーレン"
        case .polarizedWithPartialFailure:
            counts = [2480, 920, 540, 410, 480, 620, 740, 1180, 1690, 3420]
            score = 6.92
            rank = 1842
            votes = 12_480
            myRate = 5
            titleCn = "两极分化争议作品示例"
            titleJp = "Polarized Sample Work"
        }

        let subject = SubjectBo(
            id: 400_602,
            type: .anime,
            name: titleJp,
            nameCn: titleCn,
            date: "2023-09-29",
            ratingScore: score,
            ratingRank: rank,
            ratingTotal: votes,
            ratingCounts: counts,
            collectionTotal: 54_200,
            eps: 28,
            totalEpisodes: 28,
            collectionWish: 12_840,
            collectionCollect: 32_150,
            collectionDoing: 5_420,
            collectionOnHold: 2_310,
            collectionDropped: 1_480,
            tags: [
                TagBo(name: "奇幻", count: 4820),
                TagBo(name: "治愈", count: 4310),
                TagBo(name: "公路片", count: 3890),
                TagBo(name: "MADHOUSE", count: 3240),
                TagBo(name: "漫画改", count: 2980),
                TagBo(name: "日常", count: 2410),
                TagBo(name: "冒险", count: 2150),
                TagBo(name: "时间", count: 1620),
            ],
            platform: "TV"
        )

        vm.subjectLoad = .ready(subject, fromCache: true)
        vm.myRate = myRate
        vm.layoutLoad = .ready(
            SubjectStatsModulePolicy.resolvingDefaultControversy(in: defaultStatsLayout()),
            fromCache: true
        )

        let split = SubjectRatingSplit(
            byCollection: [
                .done: [40, 50, 90, 160, 340, 820, 2100, 5400, 6200, 4600],
                .doing: [20, 20, 30, 60, 120, 310, 740, 1420, 1180, 760],
                .onHold: [30, 30, 50, 70, 120, 240, 420, 520, 310, 140],
                .dropped: [180, 160, 210, 240, 290, 220, 120, 60, 25, 15],
            ],
            byAirPhase: [
                .before: [12, 10, 15, 25, 40, 90, 240, 480, 410, 320],
                .airing: [60, 50, 80, 140, 280, 680, 1780, 4210, 4680, 3210],
                .after: [50, 40, 60, 110, 240, 580, 1510, 3460, 3620, 2410],
            ],
            byTotalCollects: [
                1: [30, 20, 30, 50, 90, 210, 480, 980, 1240, 1420],
                50: [25, 20, 35, 65, 140, 320, 840, 1840, 2050, 1520],
                200: [20, 25, 40, 75, 160, 410, 1020, 2340, 2280, 1340],
                500: [15, 20, 30, 60, 140, 380, 960, 2120, 1840, 890],
                1000: [10, 15, 25, 50, 110, 310, 740, 1540, 1180, 490],
            ],
            byRegdate: [
                30: [15, 15, 20, 35, 75, 170, 380, 810, 980, 1050],
                365: [20, 20, 35, 65, 140, 340, 860, 1940, 2080, 1480],
                1095: [25, 20, 40, 80, 170, 430, 1080, 2460, 2340, 1380],
                1825: [30, 25, 45, 90, 190, 470, 1210, 2720, 2490, 1290],
            ]
        )

        let episodeComments = [
            640, 420, 480, 510, 390, 540, 610, 720, 890, 1480,
            620, 580, 530, 670, 610, 590, 640, 780, 820, 910,
            1040, 760, 880, 960, 1180, 1320, 1140, 1620,
        ]
        let episodes: [EpisodeBo] = episodeComments.enumerated().map { idx, comments in
            EpisodeBo(
                id: 1_200_000 + idx,
                subjectId: subject.id,
                type: EpisodeType.normal,
                name: "Episode \(idx + 1)",
                nameCn: "第 \(idx + 1) 话",
                sort: Double(idx + 1),
                ep: Double(idx + 1),
                airdate: idx < 13 ? "2023-10-\(String(format: "%02d", min(28, idx + 1)))" : "2024-02-\(String(format: "%02d", min(28, idx - 12)))",
                comment: comments
            )
        }
        vm.episodesLoad = .ready(episodes, fromCache: true)

        let series = SubjectSeries(
            before: [],
            after: [
                SubjectRelationBo(
                    id: 515_759,
                    type: .anime,
                    name: "葬送のフリーレン 第2期",
                    nameCn: "葬送的芙莉莲 第二季",
                    images: nil,
                    relationId: 3,
                    order: 1,
                    nsfw: false,
                    score: 8.82
                ),
            ]
        )
        vm.seriesLoad = .ready(series, fromCache: true)
        vm.recsLoad = .ready(
            [
                SubjectBo(id: 10_440, type: .anime, name: "蟲師", nameCn: "虫师", ratingScore: 8.71),
                SubjectBo(id: 211_567, type: .anime, name: "ヴァイオレット・エヴァーガーデン", nameCn: "紫罗兰永恒花园", ratingScore: 7.72),
                SubjectBo(id: 425_998, type: .anime, name: "ダンジョン飯", nameCn: "迷宫饭", ratingScore: 8.18),
            ],
            fromCache: true
        )

        switch style {
        case .consensual:
            vm.ratingSplitLoad = .ready(split, fromCache: true)
            let now = container.appTime.nowMillis
            vm.recentCollectsLoad = .ready(
                (0..<48).map { now - Int64($0) * 18 * 60 * 1000 },
                fromCache: true
            )
        case .polarizedWithPartialFailure:
            vm.ratingSplitLoad = .failed(.http(status: 502))
            vm.recentCollectsLoad = .failed(.http(status: 502))
        }

        return vm
    }
}
#endif
