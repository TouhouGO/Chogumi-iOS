import ChogumiData
import ChogumiModel
import ChogumiUI
import Observation
import SwiftUI

// MARK: - 二级纵深页 ① 全量章节与进度管理（正片 100 集分段 5 列网格 + SP/OP/ED 特典 / 书籍单行本网格 / 音乐分碟曲目）

@Observable
@MainActor
fileprivate final class SubjectEpisodesScreenModel: MainEpisodeTapHandling {
    let subjectId: Int
    let container: AppContainer
    let markOrigin = MarkOrigin()

    private(set) var subjectLoad: Load<SubjectBo> = .pending
    private(set) var collectionLoad: Load<UserCollectionBo?> = .pending
    private(set) var episodesLoad: Load<[EpisodeBo]> = .pending
    private(set) var relationsLoad: Load<[SubjectRelationBo]> = .pending
    private(set) var watchStates: [Int: EpisodeStatus] = [:]
    private(set) var watchStatesLoad: Load<[Int: EpisodeStatus]> = .pending
    private(set) var collectionMarks = CollectionMarks()

    private(set) var selectedRangeIndex: Int?
    var mainEpisodeTap = MainEpisodeTapState()
    private(set) var lastCommittedSpecialTap: CommittedSpecialTapEvent?

    nonisolated struct CommittedSpecialTapEvent: Equatable, Sendable {
        let id: UInt64
        let episodeId: Int
        let isForward: Bool
    }

    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var committedSpecialTapSeq: UInt64 = 0
    @ObservationIgnored private var hasLockedInitialRange = false
    @ObservationIgnored private var hasUserSelectedRange = false
    @ObservationIgnored private var loadTasks: [Task<Void, Never>] = []
    @ObservationIgnored private var collectionTask: Task<Void, Never>?
    @ObservationIgnored private var watchStatesTask: Task<Void, Never>?
    @ObservationIgnored private var observerTasks: [Task<Void, Never>] = []
    #if DEBUG
    @ObservationIgnored private var isPreviewMode = false
    @ObservationIgnored private var previewShowsDiscussionOverride: Bool?
    #endif

    init(subjectId: Int, container: AppContainer) {
        self.subjectId = subjectId
        self.container = container
    }

    #if DEBUG
    init(
        previewSubject: SubjectBo,
        previewEpisodes: [EpisodeBo],
        previewWatchStates: [Int: EpisodeStatus],
        previewSelectedRangeIndex: Int = 0,
        previewShowsDiscussion: Bool = true,
        container: AppContainer
    ) {
        self.subjectId = previewSubject.id
        self.container = container
        self.subjectLoad = .ready(previewSubject, fromCache: false)
        self.collectionLoad = .ready(nil, fromCache: false)
        self.episodesLoad = .ready(previewEpisodes, fromCache: false)
        self.relationsLoad = .ready([], fromCache: false)
        self.watchStates = previewWatchStates
        self.watchStatesLoad = .ready(previewWatchStates, fromCache: false)
        self.selectedRangeIndex = previewSelectedRangeIndex
        self.hasStarted = true
        self.hasLockedInitialRange = true
        self.isPreviewMode = true
        self.previewShowsDiscussionOverride = previewShowsDiscussion
    }
    #endif

    isolated deinit {
        for task in loadTasks {
            task.cancel()
        }
        collectionTask?.cancel()
        watchStatesTask?.cancel()
        for task in observerTasks {
            task.cancel()
        }
    }

    var subject: SubjectBo? {
        subjectLoad.valueOrNil
    }

    var collection: UserCollectionBo? {
        collectionLoad.valueOrNil ?? nil
    }

    var showsDiscussion: Bool {
        #if DEBUG
        if let previewShowsDiscussionOverride {
            return previewShowsDiscussionOverride
        }
        #endif
        return container.resolvedFeatures.community
    }

    var watchStatesLoaded: Bool {
        if case .ready = watchStatesLoad { true } else { false }
    }

    var watchStatesFailure: Failure? {
        if case .failed(let failure) = watchStatesLoad,
           failure != .notLoggedIn,
           failure != .sessionChanged {
            return failure
        }
        return nil
    }

    func startIfNeeded() {
        #if DEBUG
        if isPreviewMode { return }
        #endif
        guard !hasStarted else { return }
        hasStarted = true
        startObservers()
        triggerReload(refresh: false)
    }

    func handleSessionChange() {
        #if DEBUG
        if isPreviewMode { return }
        #endif
        guard hasStarted else { return }
        mainEpisodeTap = MainEpisodeTapState()
        lastCommittedSpecialTap = nil
        collectionLoad = container.isAuthenticated ? .pending : .ready(nil, fromCache: true)
        watchStates = [:]
        watchStatesLoad = container.isAuthenticated ? .pending : .ready([:], fromCache: true)
        hasLockedInitialRange = false
        hasUserSelectedRange = false
        selectedRangeIndex = nil
        triggerReload(refresh: false)
    }

    func selectRange(_ index: Int) {
        hasUserSelectedRange = true
        hasLockedInitialRange = true
        selectedRangeIndex = index
    }

    func triggerReload(refresh: Bool) {
        #if DEBUG
        if isPreviewMode { return }
        #endif
        Task { [weak self] in
            await self?.reloadAll(refresh: refresh)
        }
    }

    func reloadAll(refresh: Bool) async {
        #if DEBUG
        if isPreviewMode { return }
        #endif
        for task in loadTasks {
            task.cancel()
        }
        loadTasks.removeAll()

        let repo = container.subjectRepository
        let id = subjectId

        let subjectTask = Task { [weak self] in
            for await next in repo.getSubject(id: id, refresh: refresh) {
                guard !Task.isCancelled, let self else { break }
                if let failure = self.subjectLoad.hiddenFailure(of: next),
                   failure != .sessionChanged,
                   failure != .notLoggedIn {
                    self.container.failureNotices.post(failure: failure)
                }
                self.subjectLoad = self.subjectLoad.advance(to: next)
            }
        }

        let colTask = startCollectionLoad()

        let episodesTask = Task { [weak self] in
            for await next in repo.getEpisodes(subjectId: id, refresh: refresh) {
                guard !Task.isCancelled, let self else { break }
                if let failure = self.episodesLoad.hiddenFailure(of: next),
                   failure != .sessionChanged,
                   failure != .notLoggedIn {
                    self.container.failureNotices.post(failure: failure)
                }
                self.episodesLoad = self.episodesLoad.advance(to: next)
                self.initializeRangeIfNeeded()
            }
        }

        let relationsTask = Task { [weak self] in
            for await next in repo.getRelations(subjectId: id, refresh: refresh) {
                guard !Task.isCancelled, let self else { break }
                if let failure = self.relationsLoad.hiddenFailure(of: next),
                   failure != .sessionChanged,
                   failure != .notLoggedIn {
                    self.container.failureNotices.post(failure: failure)
                }
                self.relationsLoad = self.relationsLoad.advance(to: next)
            }
        }

        let watchTask = startWatchStatesLoad()

        loadTasks = [subjectTask, episodesTask, relationsTask]
        await subjectTask.value
        await colTask?.value
        await episodesTask.value
        await relationsTask.value
        await watchTask?.value
    }

    func retryWatchStates() {
        startWatchStatesLoad()
    }

    @discardableResult
    private func startCollectionLoad() -> Task<Void, Never>? {
        collectionTask?.cancel()
        if !container.isAuthenticated {
            collectionLoad = .ready(nil, fromCache: true)
            return nil
        }
        if case .failed = collectionLoad {
            collectionLoad = .pending
        }
        let store = container.collectionStore
        let id = subjectId
        let task = Task { [weak self] in
            for await next in store.getCollection(subjectId: id) {
                guard !Task.isCancelled, let self else { break }
                if case .failed(.notLoggedIn) = next {
                    self.collectionLoad = .ready(nil, fromCache: true)
                } else {
                    if let failure = self.collectionLoad.hiddenFailure(of: next),
                       failure != .sessionChanged,
                       failure != .notLoggedIn {
                        self.container.failureNotices.post(failure: failure)
                    }
                    self.collectionLoad = self.collectionLoad.advance(to: next)
                    if case .ready(nil, let fromCache) = next, !fromCache {
                        if case .ready = self.watchStatesLoad {
                            // 保留既有就绪状态
                        } else {
                            self.watchStates = [:]
                            self.watchStatesLoad = .ready([:], fromCache: false)
                            self.initializeRangeIfNeeded(serverConfirmed: true)
                        }
                    }
                }
            }
        }
        collectionTask = task
        return task
    }

    @discardableResult
    private func startWatchStatesLoad() -> Task<Void, Never>? {
        watchStatesTask?.cancel()
        guard container.isAuthenticated else {
            watchStates = [:]
            watchStatesLoad = .ready([:], fromCache: true)
            initializeRangeIfNeeded(serverConfirmed: true)
            return nil
        }
        if case .ready = watchStatesLoad {
            // 刷新期间保留已确认基线
        } else {
            watchStatesLoad = .pending
        }
        let task = Task { [weak self] in
            guard let self else { return }
            await self.refreshWatchStates()
        }
        watchStatesTask = task
        return task
    }

    private func initializeRangeIfNeeded(serverConfirmed: Bool = false) {
        guard !hasUserSelectedRange,
              !hasLockedInitialRange,
              watchStatesLoaded,
              let episodes = episodesLoad.valueOrNil else {
            return
        }
        let mains = EpisodeTracking.mainEpisodes(episodes)
        let ranges = EpisodeTracking.episodeRanges(mains)
        selectedRangeIndex = EpisodeTracking.defaultRangeIndex(ranges: ranges, watchStates: watchStates)
        if !container.isAuthenticated || serverConfirmed || !watchStates.isEmpty {
            hasLockedInitialRange = true
        }
    }

    private func refreshWatchStates() async {
        let session: AccountSession
        do {
            session = try await container.tokenStore.requireSession()
        } catch is CancellationError {
            return
        } catch {
            if !container.isAuthenticated {
                watchStates = [:]
                watchStatesLoad = .ready([:], fromCache: true)
                initializeRangeIfNeeded(serverConfirmed: true)
            } else if case .ready = watchStatesLoad {
                // 保留既有就绪状态
            } else if let failure = try? classifyFailure(error) {
                watchStatesLoad = .failed(failure)
            }
            return
        }

        if let ledger = try? await container.watchStateStore.watchHistoryLedger(
            subjectIds: [subjectId],
            session: session
        ),
           ledger.current.contains(subjectId),
           let localStates = try? await container.watchStateStore.cachedWatchStates(
               subjectId: subjectId,
               expectedSession: session
           ) {
            watchStates = localStates
            watchStatesLoad = .ready(localStates, fromCache: true)
            initializeRangeIfNeeded()
        }

        do {
            let outcome = try await container.watchStateStore.refreshEpisodeWatchStates(
                subjectId: subjectId,
                expectedSession: session
            )
            guard !Task.isCancelled else { return }
            switch outcome {
            case .success(let refreshed):
                let latest = (try? await container.watchStateStore.cachedWatchStates(
                    subjectId: subjectId,
                    expectedSession: session
                )) ?? refreshed
                guard !Task.isCancelled else { return }
                watchStates = latest
                watchStatesLoad = .ready(latest, fromCache: false)
                initializeRangeIfNeeded(serverConfirmed: true)
            case .failed(.http(status: 404, _)):
                let latest = (try? await container.watchStateStore.cachedWatchStates(
                    subjectId: subjectId,
                    expectedSession: session
                )) ?? [:]
                guard !Task.isCancelled else { return }
                watchStates = latest
                watchStatesLoad = .ready(latest, fromCache: false)
                initializeRangeIfNeeded(serverConfirmed: true)
            case .failed(.notLoggedIn):
                watchStates = [:]
                watchStatesLoad = .ready([:], fromCache: true)
                initializeRangeIfNeeded(serverConfirmed: true)
            case .failed(let failure):
                if case .ready(nil, let fromCache) = collectionLoad, !fromCache {
                    watchStates = [:]
                    watchStatesLoad = .ready([:], fromCache: false)
                    initializeRangeIfNeeded(serverConfirmed: true)
                } else if case .ready(let existing, _) = watchStatesLoad {
                    watchStatesLoad = .ready(existing, fromCache: true)
                } else {
                    watchStatesLoad = .failed(failure)
                }
            }
        } catch {
            return
        }
    }

    private func startObservers() {
        for task in observerTasks {
            task.cancel()
        }
        observerTasks.removeAll()

        let epTap = container.epTapCoordinator
        let collectionStore = container.collectionStore
        let watchStateStore = container.watchStateStore
        let markCoordinator = container.collectionMarkCoordinator

        observerTasks.append(Task { [weak self] in
            let stream = watchStateStore.observeLocalChanges()
            for await changedIds in stream {
                guard !Task.isCancelled, let self else { break }
                if changedIds.contains(self.subjectId) {
                    await self.syncLocalWatchStatesIfReady()
                }
            }
        })

        observerTasks.append(Task { [weak self] in
            let stream = epTap.observePending()
            for await _ in stream {
                guard !Task.isCancelled, let self else { break }
                await self.syncLocalWatchStatesIfReady()
            }
        })

        observerTasks.append(Task { [weak self] in
            let stream = epTap.observeActive()
            for await _ in stream {
                guard !Task.isCancelled, let self else { break }
                await self.syncLocalWatchStatesIfReady()
            }
        })

        observerTasks.append(Task { [weak self] in
            let stream = collectionStore.observeLocalChanges()
            for await _ in stream {
                guard !Task.isCancelled, let self else { break }
                guard self.container.isAuthenticated else {
                    self.collectionLoad = .ready(nil, fromCache: true)
                    self.watchStates = [:]
                    self.watchStatesLoad = .ready([:], fromCache: true)
                    continue
                }
                do {
                    if let localCol = try await collectionStore.cachedCollection(subjectId: self.subjectId) {
                        self.collectionLoad = .ready(localCol, fromCache: true)
                    } else if case .ready(.some, _) = self.collectionLoad {
                        self.collectionLoad = .ready(nil, fromCache: true)
                    }
                } catch {
                    // 读取失败时保留现有状态
                }
                await self.syncLocalWatchStatesIfReady()
            }
        })

        observerTasks.append(Task { [weak self] in
            let stream = markCoordinator.observeMarks()
            for await marks in stream {
                guard !Task.isCancelled, let self else { break }
                self.collectionMarks = marks
            }
        })
    }

    private func syncLocalWatchStatesIfReady() async {
        guard let localStates = try? await container.watchStateStore.cachedWatchStates(subjectId: subjectId) else {
            return
        }
        if case .ready(_, let fromCache) = watchStatesLoad {
            watchStates = localStates
            watchStatesLoad = .ready(localStates, fromCache: fromCache)
        } else if let session = try? await container.tokenStore.requireSession(),
                  let ledger = try? await container.watchStateStore.watchHistoryLedger(
                      subjectIds: [subjectId],
                      session: session
                  ),
                  ledger.current.contains(subjectId) {
            watchStates = localStates
            watchStatesLoad = .ready(localStates, fromCache: true)
            initializeRangeIfNeeded()
        }
    }

    func handleSpecialEpisodeToggle(_ episode: EpisodeBo) {
        container.makeLoginGate().run { [weak self] in
            guard let self, let session = self.container.accountSession, let progressSubject = self.makeProgressSubject() else { return }
            let want = EpisodeTracking.specialToggleTarget(current: self.watchStates[episode.id])
            self.committedSpecialTapSeq &+= 1
            self.lastCommittedSpecialTap = CommittedSpecialTapEvent(
                id: self.committedSpecialTapSeq,
                episodeId: episode.id,
                isForward: want == .done
            )
            self.container.epTapCoordinator.toggleSpecial(
                origin: .details,
                subject: progressSubject,
                episode: episode,
                expectedSession: session
            )
        }
    }

    func makeProgressSubject() -> ProgressSubject? {
        EpisodeMutationReadiness.makeProgressSubject(
            subject: subject,
            collectionLoad: collectionLoad,
            episodesLoad: episodesLoad,
            watchStatesLoad: watchStatesLoad,
            container: container,
            onRetryCollection: { [weak self] in self?.startCollectionLoad() },
            onRetryWatchStates: { [weak self] in self?.startWatchStatesLoad() }
        )
    }
}

struct SubjectEpisodesScreen: View {
    let subjectId: Int
    let container: AppContainer
    let navigation: SubjectNavigationActions

    @State private var model: SubjectEpisodesScreenModel
    @State private var collectionEditTarget: CollectionEditTarget?
    @State private var cascadeCoordinator = EpisodeCascadeCoordinator()
    @Namespace private var sheetTransitionNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var bookProgressSourceID: ChogumiTransitionSourceID {
        .sheetTrigger(surface: "subjectEpisodes", id: "bookProgress")
    }

    init(
        subjectId: Int,
        container: AppContainer,
        navigation: SubjectNavigationActions = .noop
    ) {
        self.subjectId = subjectId
        self.container = container
        self.navigation = navigation
        self._model = State(initialValue: SubjectEpisodesScreenModel(subjectId: subjectId, container: container))
    }

    #if DEBUG
    fileprivate init(previewModel: SubjectEpisodesScreenModel) {
        self.subjectId = previewModel.subjectId
        self.container = previewModel.container
        self.navigation = .noop
        self._model = State(initialValue: previewModel)
    }
    #endif

    var body: some View {
        ZStack {
            switch model.subjectLoad {
            case .pending where model.subject == nil:
                PageStateScrollStage(
                    canvasColor: ChogumiColors.canvas,
                    onRefresh: { await model.reloadAll(refresh: true) }
                ) {
                    ProgressView()
                }

            case .failed(let failure) where model.subject == nil:
                PageStateScrollStage(
                    canvasColor: ChogumiColors.canvas,
                    onRefresh: { await model.reloadAll(refresh: true) }
                ) {
                    PageStatusView(
                        state: resolvePageFailure(from: failure) as PageState<Never>,
                        onPrimaryAction: { model.triggerReload(refresh: true) }
                    )
                }

            case .ready(let subject, _):
                contentForSubject(subject)

            default:
                EmptyView()
            }
        }
        .navigationTitle(Text(verbatim: screenTitle))
        .navigationBarTitleDisplayMode(.inline)
        .collectionEditSheet(
            target: $collectionEditTarget,
            container: container,
            transitionNamespace: sheetTransitionNamespace
        )
        .alert(
            model.mainEpisodeTap.pending?.title ?? "",
            isPresented: Binding(
                get: { model.mainEpisodeTap.pending != nil },
                set: { if !$0 { model.mainEpisodeTap.pending = nil } }
            ),
            presenting: model.mainEpisodeTap.pending
        ) { _ in
            Button("确认更新") {
                model.confirmPendingEpisodeJump()
            }
            Button("取消", role: .cancel) {
                model.mainEpisodeTap.pending = nil
            }
        } message: { pending in
            Text(verbatim: pending.message)
        }
        .onChange(of: container.sessionState) { _, _ in
            cascadeCoordinator.reset()
            model.handleSessionChange()
        }
        .onChange(of: model.mainEpisodeTap.committed?.id) { _, _ in
            guard let event = model.mainEpisodeTap.committed else { return }
            handleCommittedEpisodeTap(event)
        }
        .onChange(of: model.lastCommittedSpecialTap?.id) { _, _ in
            guard let event = model.lastCommittedSpecialTap else { return }
            cascadeCoordinator.triggerSpecialToggle(
                episodeId: event.episodeId,
                isForward: event.isForward
            )
        }
        .onDisappear {
            cascadeCoordinator.reset()
        }
        .task(id: subjectId) {
            model.startIfNeeded()
        }
    }

    private func handleCommittedEpisodeTap(_ event: CommittedEpisodeTapEvent) {
        let today = container.appTime.today
        let selectedRange = model.selectedRangeIndex ?? 0
        let prevGrid = EpisodeTracking.episodeGrid(
            episodes: event.mainEpisodes,
            watchStates: event.previousWatchStates,
            today: today,
            selectedRange: selectedRange,
            columns: SubjectDetailMetrics.episodeGridColumns
        )
        let visibleCells = prevGrid.rows.flatMap(\.cells)
        let previousCategories = Dictionary(
            uniqueKeysWithValues: visibleCells.map { ($0.episode.id, EpisodeVisualCategory(cellKind: $0.kind)) }
        )
        let visibleIds = visibleCells.isEmpty
            ? event.mainEpisodes.map(\.id)
            : visibleCells.map(\.episode.id)
        let postStates = EpisodeTracking.statesAfterWatchedUpTo(
            episodes: event.mainEpisodes,
            current: event.previousWatchStates,
            target: event.tap.target
        ) ?? model.watchStates
        let postNext = EpisodeTracking.nextEpisode(episodes: event.mainEpisodes, watchStates: postStates)

        cascadeCoordinator.start(
            tap: event.tap,
            previousCategories: previousCategories,
            orderedEpisodeIds: visibleIds,
            nextEpisodeIdAfterTap: postNext?.id,
            stepInterval: SubjectDetailMetrics.episodeGridCascadeStep,
            includeCompletionWave: true,
            holdRetractFocalUntilMelt: true,
            reducedMotion: reduceMotion
        )
    }

    private var screenTitle: String {
        switch subjectTypeSpec(model.subject?.type).secondTab {
        case .volumes:
            "单行本与卷数"
        case .tracks:
            "全部曲目"
        default:
            "全部章节"
        }
    }

    @ViewBuilder
    private func contentForSubject(_ subject: SubjectBo) -> some View {
        switch subjectTypeSpec(subject.type).secondTab {
        case .volumes:
            bookVolumesGrid(subject: subject)
        case .tracks:
            musicDiscsTracklist(subject: subject)
        default:
            episodeFullGrid(subject: subject)
        }
    }

    // MARK: 1. 动画 / 三次元 100 集分段 5 列网格 + 特典分组

    @ViewBuilder
    private func episodeFullGrid(subject: SubjectBo) -> some View {
        switch model.episodesLoad {
        case .pending:
            PageStateScrollStage(
                canvasColor: ChogumiColors.canvas,
                onRefresh: { await model.reloadAll(refresh: true) }
            ) {
                ProgressView()
            }

        case .failed(let failure):
            PageStateScrollStage(
                canvasColor: ChogumiColors.canvas,
                onRefresh: { await model.reloadAll(refresh: true) }
            ) {
                PageStatusView(
                    state: resolvePageFailure(from: failure) as PageState<Never>,
                    onPrimaryAction: { model.triggerReload(refresh: true) }
                )
            }

        case .ready(let episodes, _):
            let today = container.appTime.today
            let showsDiscussion = model.showsDiscussion
            let summary = EpisodeTracking.episodeSummary(
                episodes: episodes,
                watchStates: model.watchStates,
                today: today
            )
            let grid = EpisodeTracking.episodeGrid(
                episodes: episodes,
                watchStates: model.watchStates,
                today: today,
                selectedRange: model.selectedRangeIndex ?? 0,
                columns: SubjectDetailMetrics.episodeGridColumns
            )
            let specialGroups = EpisodeTracking.specialGroups(episodes)

            if grid.rows.isEmpty && specialGroups.isEmpty {
                PageStateScrollStage(
                    canvasColor: ChogumiColors.canvas,
                    onRefresh: { await model.reloadAll(refresh: true) }
                ) {
                    EmptyWireframeView(
                        style: .grid,
                        title: "暂无章节数据",
                        message: "该条目尚未收录章节列表。"
                    )
                }
            } else {
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: ChogumiSpacing.lg) {
                        episodeProgressHeader(
                            summary: summary,
                            episodes: episodes
                        )

                        if let watchFailure = model.watchStatesFailure {
                            SectionFailureView(failure: watchFailure) {
                                model.retryWatchStates()
                            }
                        }

                        if grid.ranges.count > 1 {
                            EpisodeRangeSlidingTrack(
                                ranges: grid.ranges,
                                selectedRange: grid.selectedRange,
                                onSelect: { idx in
                                    cascadeCoordinator.reset()
                                    model.selectRange(idx)
                                }
                            )
                        }

                        if !grid.rows.isEmpty {
                            VStack(spacing: ChogumiSpacing.xs) {
                                ForEach(Array(grid.rows.enumerated()), id: \.offset) { _, row in
                                    HStack(spacing: ChogumiSpacing.xs) {
                                        ForEach(0..<SubjectDetailMetrics.episodeGridColumns, id: \.self) { col in
                                            if row.cells.indices.contains(col) {
                                                let cell = row.cells[col]
                                                let baseCategory = EpisodeVisualCategory(cellKind: cell.kind)
                                                let effectiveCategory = cascadeCoordinator.effectiveCategory(
                                                    for: cell.episode.id,
                                                    fallback: baseCategory
                                                )
                                                EpisodeGridCellButton(
                                                    cell: cell,
                                                    effectiveCategory: effectiveCategory,
                                                    feedbackEvent: cascadeCoordinator.event(for: cell.episode.id),
                                                    showsDiscussion: showsDiscussion,
                                                    onShortTap: {
                                                        model.handleMainEpisodeTap(cell.episode)
                                                    },
                                                    onUnairedTap: {
                                                        cascadeCoordinator.triggerUnairedShake(episodeId: cell.episode.id)
                                                    },
                                                    onOpenDiscussion: {
                                                        guard showsDiscussion else { return }
                                                        navigation.onOpenEpisode(cell.episode.id, nil)
                                                    }
                                                )
                                                .id(cell.episode.id)
                                            } else {
                                                Color.clear
                                                    .frame(maxWidth: .infinity)
                                                    .frame(minHeight: SubjectDetailMetrics.episodeGridCellMinHeight)
                                            }
                                        }
                                    }
                                }
                            }
                            .padding(.horizontal, ChogumiSpacing.md)
                        }

                        ForEach(specialGroups, id: \.type) { group in
                            specialGroupSection(
                                type: group.type,
                                episodes: group.episodes,
                                today: today,
                                showsDiscussion: showsDiscussion
                            )
                        }
                    }
                    .padding(.top, ChogumiSpacing.sm)
                    .padding(.bottom, ChogumiSpacing.xxl)
                }
                .scrollEdgeEffectStyle(.soft, for: .top)
                .chogumiCanvasBackground()
                .refreshable {
                    await model.reloadAll(refresh: true)
                }
            }
        }
    }

    private func episodeProgressHeader(
        summary: EpisodeSummary,
        episodes: [EpisodeBo]
    ) -> some View {
        let mains = EpisodeTracking.mainEpisodes(episodes)
        let watchedCount = mains.count { model.watchStates[$0.id] == .done }

        var parts: [String] = ["已看 \(String(watchedCount)) / \(String(summary.total)) 话"]
        switch summary.airing {
        case .ongoing(let aired):
            parts.append("已播 \(String(aired)) 话")
        case .finished:
            parts.append("已完结")
        case .unknown:
            break
        }

        return HStack(spacing: ChogumiSpacing.xs) {
            MetaText(
                parts,
                font: ChogumiTypography.body.monospacedDigit(),
                color: ChogumiColors.inkSecondary,
                lineLimit: 1
            )
            .contentTransition(.numericText())
            .animation(
                ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion),
                value: watchedCount
            )

            Spacer(minLength: 0)
        }
        .padding(.horizontal, ChogumiSpacing.md)
    }

    private func specialGroupSection(
        type: Int,
        episodes: [EpisodeBo],
        today: BangumiSite.CalendarDay,
        showsDiscussion: Bool
    ) -> some View {
        let title = EpisodeDisplayText.typeLabel(type) ?? "其他章节"
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: ChogumiSpacing.xs),
            count: SubjectDetailMetrics.episodeGridColumns
        )

        return VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
            SubjectRailSectionHeader(title: title, trailingDetail: "\(String(episodes.count)) 话")

            LazyVGrid(columns: columns, spacing: ChogumiSpacing.xs) {
                ForEach(episodes) { ep in
                    let cell = EpisodeTracking.specialCell(
                        episode: ep,
                        watchStates: model.watchStates,
                        today: today
                    )
                    EpisodeGridCellButton(
                        cell: cell,
                        effectiveCategory: EpisodeVisualCategory(cellKind: cell.kind),
                        feedbackEvent: cascadeCoordinator.event(for: ep.id),
                        showsDiscussion: showsDiscussion,
                        onShortTap: {
                            model.handleSpecialEpisodeToggle(ep)
                        },
                        onUnairedTap: {
                            cascadeCoordinator.triggerUnairedShake(episodeId: ep.id)
                        },
                        onOpenDiscussion: {
                            guard showsDiscussion else { return }
                            navigation.onOpenEpisode(ep.id, nil)
                        }
                    )
                }
            }
            .padding(.horizontal, ChogumiSpacing.md)
        }
    }

    // MARK: 2. 书籍单行本 3 列 3:4 竖版海报网格

    @ViewBuilder
    private func bookVolumesGrid(subject: SubjectBo) -> some View {
        switch model.relationsLoad {
        case .pending:
            PageStateScrollStage(
                canvasColor: ChogumiColors.canvas,
                onRefresh: { await model.reloadAll(refresh: true) }
            ) {
                ProgressView()
            }

        case .failed(let failure):
            PageStateScrollStage(
                canvasColor: ChogumiColors.canvas,
                onRefresh: { await model.reloadAll(refresh: true) }
            ) {
                PageStatusView(
                    state: resolvePageFailure(from: failure) as PageState<Never>,
                    onPrimaryAction: { model.triggerReload(refresh: true) }
                )
            }

        case .ready(let relations, _):
            let volumes = subjectVolumes(relations)
            let features = container.resolvedFeatures
            let columns = Array(
                repeating: GridItem(.flexible(), spacing: ChogumiSpacing.sm, alignment: .top),
                count: SubjectDetailMetrics.posterGridColumns
            )

            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: ChogumiSpacing.lg) {
                    HStack {
                        let epStatus = model.collection?.epStatus ?? 0
                        let volStatus = model.collection?.volStatus ?? 0
                        MetaText(
                            [
                                "已读 \(String(volStatus)) 卷",
                                epStatus > 0 ? "已读 \(String(epStatus)) 话" : "",
                            ],
                            font: ChogumiTypography.body.monospacedDigit(),
                            color: ChogumiColors.inkPrimary,
                            lineLimit: 1
                        )

                        Spacer(minLength: ChogumiSpacing.xs)

                        ChogumiSecondaryButton("调整卷话进度", systemImage: "slider.horizontal.3", variant: .glass) {
                            container.makeLoginGate().run {
                                collectionEditTarget = CollectionEditTarget(
                                    id: subject.id,
                                    fallbackSubject: subject,
                                    transitionSourceID: bookProgressSourceID
                                )
                            }
                        }
                        .chogumiZoomSource(
                            id: bookProgressSourceID,
                            in: sheetTransitionNamespace,
                            cornerRadius: ChogumiControlMetrics.secondaryButtonMinHeight / 2
                        )
                    }
                    .padding(.horizontal, ChogumiSpacing.md)

                    if volumes.isEmpty {
                        EmptyWireframeView(
                            style: .grid,
                            title: "暂无单行本条目",
                            message: "尚未关联独立单行本分卷，可直接上方调整卷话计数。"
                        )
                        .padding(.horizontal, ChogumiSpacing.md)
                    } else {
                        LazyVGrid(columns: columns, spacing: ChogumiSpacing.md) {
                            ForEach(Array(volumes.enumerated()), id: \.element.id) { idx, volume in
                                SubjectPosterBadgeCard(
                                    subjectId: volume.id,
                                    subjectType: volume.type,
                                    title: volume.displayName,
                                    rawCoverURL: volume.images?.posterURL,
                                    badgeText: "Vol.\(String(idx + 1))",
                                    ratingScore: volume.score,
                                    cardWidth: nil,
                                    features: features,
                                    marks: model.collectionMarks,
                                    origin: model.markOrigin,
                                    container: container,
                                    onTap: {
                                        SubjectCoverHintCache.shared.record(
                                            subjectId: volume.id,
                                            coverURL: volume.images?.posterURL,
                                            displayName: volume.displayName
                                        )
                                        navigation.openSubject(id: volume.id)
                                    },
                                    onEditCollection: {
                                        collectionEditTarget = CollectionEditTarget(id: volume.id)
                                    }
                                )
                            }
                        }
                        .padding(.horizontal, ChogumiSpacing.md)
                    }
                }
                .padding(.top, ChogumiSpacing.sm)
                .padding(.bottom, ChogumiSpacing.xxl)
            }
            .scrollEdgeEffectStyle(.soft, for: .top)
            .chogumiCanvasBackground()
            .refreshable {
                await model.reloadAll(refresh: true)
            }
        }
    }

    // MARK: 3. 音乐分碟曲目单

    @ViewBuilder
    private func musicDiscsTracklist(subject: SubjectBo) -> some View {
        switch model.episodesLoad {
        case .pending:
            PageStateScrollStage(
                canvasColor: ChogumiColors.canvas,
                onRefresh: { await model.reloadAll(refresh: true) }
            ) {
                ProgressView()
            }

        case .failed(let failure):
            PageStateScrollStage(
                canvasColor: ChogumiColors.canvas,
                onRefresh: { await model.reloadAll(refresh: true) }
            ) {
                PageStatusView(
                    state: resolvePageFailure(from: failure) as PageState<Never>,
                    onPrimaryAction: { model.triggerReload(refresh: true) }
                )
            }

        case .ready(let episodes, _):
            let discs = trackDiscs(episodes)
            if discs.isEmpty {
                PageStateScrollStage(
                    canvasColor: ChogumiColors.canvas,
                    onRefresh: { await model.reloadAll(refresh: true) }
                ) {
                    EmptyWireframeView(
                        style: .list,
                        title: "暂无曲目列表",
                        message: "该音乐条目尚未录入曲目信息。"
                    )
                }
            } else {
                let showsDiscussion = container.resolvedFeatures.community
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: ChogumiSpacing.xl) {
                        ForEach(discs) { disc in
                            let shape = ChogumiCornerShape(radius: ChogumiRadius.lg)

                            VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
                                SubjectRailSectionHeader(
                                    title: disc.title,
                                    trailingDetail: "\(String(disc.tracks.count)) 首"
                                )

                                VStack(spacing: 0) {
                                    ForEach(Array(disc.tracks.enumerated()), id: \.element.id) { idx, track in
                                        if idx > 0 {
                                            Divider()
                                                                                .overlay(ChogumiColors.strokeSubtle)
                                                                                .padding(.leading, ChogumiSpacing.xxl)
                                        }

                                        let trackRow = HStack(spacing: ChogumiSpacing.sm) {
                                            Text(verbatim: ChogumiTextFormatting.episodeBadgeText(track.sort))
                                                .font(ChogumiTypography.numericBadge)
                                                .foregroundStyle(ChogumiColors.inkTertiary)
                                                .frame(width: 28, alignment: .trailing)

                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(verbatim: track.displayName)
                                                    .font(ChogumiTypography.body)
                                                    .foregroundStyle(ChogumiColors.inkPrimary)
                                                    .frame(maxWidth: .infinity, alignment: .leading)

                                                if !track.name.isEmpty, track.name != track.displayName {
                                                    Text(verbatim: track.name)
                                                        .font(ChogumiTypography.meta)
                                                        .foregroundStyle(ChogumiColors.inkSecondary)
                                                        .lineLimit(1)
                                                }
                                            }

                                            if !track.duration.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                                Text(verbatim: track.duration)
                                                    .font(ChogumiTypography.numericBadge)
                                                    .foregroundStyle(ChogumiColors.inkSecondary)
                                            }

                                            if showsDiscussion, track.comment > 0 {
                                                Text(verbatim: "+\(String(track.comment))")
                                                    .font(ChogumiTypography.numericBadge)
                                                    .foregroundStyle(ChogumiColors.accent)
                                            }
                                        }
                                        .padding(.horizontal, ChogumiSpacing.md)
                                        .padding(.vertical, ChogumiSpacing.sm)
                                        .contentShape(.rect)

                                        if showsDiscussion {
                                            Button {
                                                navigation.onOpenEpisode(track.id, nil)
                                            } label: {
                                                trackRow
                                            }
                                            .buttonStyle(.plain)
                                        } else {
                                            trackRow
                                        }
                                    }
                                }
                                .background(shape.fill(ChogumiColors.elevated))
                                .overlay {
                                    shape.strokeBorder(
                                        ChogumiColors.strokeSubtle,
                                        lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                                    )
                                }
                                .padding(.horizontal, ChogumiSpacing.md)
                            }
                        }
                    }
                    .padding(.top, ChogumiSpacing.sm)
                    .padding(.bottom, ChogumiSpacing.xxl)
                }
                .scrollEdgeEffectStyle(.soft, for: .top)
                .chogumiCanvasBackground()
                .refreshable {
                    await model.reloadAll(refresh: true)
                }
            }
        }
    }
}

// MARK: - 百集分段连续滑动轨道

private struct EpisodeRangeSlidingTrack: View {
    let ranges: [[EpisodeBo]]
    let selectedRange: Int
    let onSelect: @MainActor (Int) -> Void

    @Namespace private var rangeNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: SubjectDetailMetrics.episodeRangeSegmentSpacing) {
                    ForEach(Array(ranges.enumerated()), id: \.offset) { idx, range in
                        let isSelected = selectedRange == idx
                        let title = episodeRangeSegmentTitle(range)

                        Button {
                            withAnimation(
                                ChogumiMotion.resolved(ChogumiMotion.wheelSlide, reducedMotion: reduceMotion)
                            ) {
                                onSelect(idx)
                            }
                        } label: {
                            Text(verbatim: title)
                                .font(
                                    isSelected
                                        ? ChogumiTypography.numericBadge
                                        : ChogumiTypography.badge.monospacedDigit()
                                )
                                .foregroundStyle(isSelected ? ChogumiColors.inkPrimary : ChogumiColors.inkSecondary)
                                .lineLimit(1)
                                .padding(.horizontal, ChogumiSpacing.sm)
                                .frame(
                                    minWidth: SubjectDetailMetrics.episodeRangeSegmentMinWidth,
                                    minHeight: SubjectDetailMetrics.episodeRangeSegmentHeight
                                )
                                .background {
                                    if isSelected {
                                        activeIndicatorCapsule
                                            .matchedGeometryEffect(
                                                id: reduceMotion ? "activeEpisodeRange-\(idx)" : "activeEpisodeRange",
                                                in: rangeNamespace
                                            )
                                    }
                                }
                                .contentShape(.capsule)
                        }
                        .buttonStyle(.plain)
                        .id(idx)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding(SubjectDetailMetrics.episodeRangeTrackPadding)
                .background {
                    Capsule()
                        .fill(ChogumiColors.surface)
                        .overlay {
                            Capsule()
                                .strokeBorder(
                                    ChogumiColors.strokeSubtle,
                                    lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                                )
                        }
                }
                .padding(.horizontal, ChogumiSpacing.md)
                .padding(.vertical, ChogumiSpacing.xxs)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            .onAppear {
                proxy.scrollTo(selectedRange, anchor: .center)
            }
            .onChange(of: selectedRange) { _, next in
                if reduceMotion {
                    proxy.scrollTo(next, anchor: .center)
                } else {
                    withAnimation(ChogumiMotion.wheelSlide) {
                        proxy.scrollTo(next, anchor: .center)
                    }
                }
            }
        }
    }

    private var activeIndicatorCapsule: some View {
        Capsule()
            .fill(ChogumiColors.elevated)
            .overlay {
                Capsule()
                    .strokeBorder(
                        ChogumiColors.strokeSubtle,
                        lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                    )
            }
            .shadow(
                color: Color.black.opacity(colorScheme == .dark ? 0.36 : 0.08),
                radius: SubjectDetailMetrics.episodeRangeIndicatorShadowRadius,
                x: 0,
                y: SubjectDetailMetrics.episodeRangeIndicatorShadowY
            )
    }
}

// MARK: - 5 列章节网格实体微雕键帽按钮

private struct EpisodeGridCellButton: View {
    let cell: EpisodeCell
    let effectiveCategory: EpisodeVisualCategory
    let feedbackEvent: EpisodeTileFeedbackEvent?
    let showsDiscussion: Bool
    let onShortTap: @MainActor () -> Void
    let onUnairedTap: @MainActor () -> Void
    let onOpenDiscussion: @MainActor () -> Void

    @State private var lastLongPressNanos: UInt64 = 0
    @State private var tapHapticCount = 0
    @State private var unairedHapticCount = 0
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = ChogumiCornerShape(radius: ChogumiRadius.md)
        let palette = EpisodeTileVisualPalette.resolve(for: effectiveCategory, colorScheme: colorScheme)
        let numberText = ChogumiTextFormatting.episodeBadgeText(cell.episode.sort)
        let textCrossfade = ChogumiMotion.resolved(
            ChogumiMotion.episodeSurfaceCrossfade,
            reducedMotion: reduceMotion
        )

        let cellButton = Button {
            if ChogumiScrollSafeLongPressPolicy.shouldSuppressTapAfterLongPress(
                lastLongPressNanos: lastLongPressNanos,
                nowNanos: CommitClock.nowNanos()
            ) {
                return
            }
            if cell.isMarkable {
                tapHapticCount += 1
                onShortTap()
            } else {
                unairedHapticCount += 1
                onUnairedTap()
            }
        } label: {
            VStack(spacing: SubjectDetailMetrics.episodeGridCellContentSpacing) {
                Text(verbatim: numberText)
                    .font(ChogumiTypography.actionPrimary.monospacedDigit())
                    .foregroundStyle(palette.codeColor)
                    .lineLimit(1)

                if showsDiscussion, cell.episode.comment > 0 {
                    Text(verbatim: "+\(String(cell.episode.comment))")
                        .font(ChogumiTypography.badge.monospacedDigit())
                        .foregroundStyle(palette.metaColor)
                        .lineLimit(1)
                } else if cell.airsToday {
                    Text(verbatim: "今日")
                        .font(ChogumiTypography.badge)
                        .foregroundStyle(palette.metaColor)
                        .lineLimit(1)
                }
            }
            .animation(textCrossfade, value: effectiveCategory)
            .frame(maxWidth: .infinity)
            .frame(minHeight: SubjectDetailMetrics.episodeGridCellMinHeight)
            .background {
                EpisodeKeycapSurface(category: effectiveCategory, cornerRadius: ChogumiRadius.md)
            }
            .contentShape(shape)
        }
        .buttonStyle(ChogumiTactileKeyButtonStyle(isInteractiveKey: cell.isMarkable))
        .sensoryFeedback(.selection, trigger: tapHapticCount)
        .sensoryFeedback(.warning, trigger: unairedHapticCount)
        .accessibilityLabel(Text(verbatim: "第 \(numberText) 话"))
        .accessibilityValue(Text(verbatim: accessibilityStateLabel))
        .episodeKeycapStateFeedback(
            category: effectiveCategory,
            cornerRadius: ChogumiRadius.md,
            feedbackEvent: feedbackEvent
        )

        if showsDiscussion {
            cellButton
                .chogumiScrollSafeLongPress(
                    onBegan: { _ in
                        lastLongPressNanos = CommitClock.nowNanos()
                        onOpenDiscussion()
                    },
                    onEnded: {
                        lastLongPressNanos = CommitClock.nowNanos()
                    }
                )
                .accessibilityAction(named: Text(verbatim: "查看单集讨论")) {
                    onOpenDiscussion()
                }
        } else {
            cellButton
        }
    }

    private var accessibilityStateLabel: String {
        switch cell.kind {
        case .current, .watched:
            "已看"
        case .next:
            "下一话"
        case .aired, .wish:
            "已播未看"
        case .dropped:
            "已抛弃"
        case .unaired:
            "未播"
        }
    }
}

#if DEBUG
#Preview("All Episodes - Tactile Grid (Light & Dark)") {
    let container = AppContainer()
    let sampleSubject = SubjectBo(
        id: 975,
        type: .anime,
        name: "ONE PIECE",
        nameCn: "海贼王",
        date: "1999-10-20",
        eps: 1155,
        hasFullDetail: true
    )
    let todayText = {
        let day = container.appTime.today
        return String(format: "%04d-%02d-%02d", day.year, day.month, day.day)
    }()
    let episodes = (1...500).map { idx in
        let airdate: String = if idx < 420 {
            "2010-01-01"
        } else if idx == 420 {
            todayText
        } else {
            "2099-01-01"
        }
        return EpisodeBo(
            id: 50_000 + idx,
            subjectId: sampleSubject.id,
            type: EpisodeType.normal,
            name: "Episode \(idx)",
            nameCn: "第 \(idx) 话",
            sort: Double(idx),
            airdate: airdate,
            comment: idx <= 420 ? (idx == 413 ? 258 : 40 + (idx % 90)) : 0
        )
    }
    let watchStates = Dictionary(
        uniqueKeysWithValues: (1...412).map { (50_000 + $0, EpisodeStatus.done) }
    )

    let lightModel = SubjectEpisodesScreenModel(
        previewSubject: sampleSubject,
        previewEpisodes: episodes,
        previewWatchStates: watchStates,
        previewSelectedRangeIndex: 4,
        previewShowsDiscussion: true,
        container: container
    )
    let darkModel = SubjectEpisodesScreenModel(
        previewSubject: sampleSubject,
        previewEpisodes: episodes,
        previewWatchStates: watchStates,
        previewSelectedRangeIndex: 4,
        previewShowsDiscussion: true,
        container: container
    )

    return VStack(spacing: 0) {
        NavigationStack {
            SubjectEpisodesScreen(previewModel: lightModel)
        }
        .environment(\.colorScheme, .light)

        Divider()

        NavigationStack {
            SubjectEpisodesScreen(previewModel: darkModel)
        }
        .environment(\.colorScheme, .dark)
    }
}
#endif
