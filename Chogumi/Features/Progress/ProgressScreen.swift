import ChogumiData
import ChogumiModel
import ChogumiUI
import SwiftUI

/// 「进度」主标签根视图：
/// - 顶栏左：纯图标原生 `Menu`（切换全部与五类作品，带符号替换过渡）；
/// - 顶栏中：透明底悬浮 `WheelCapsulePicker`（五种收藏状态，动词随选中类型自适应，与共享 `ChogumiWheelPagerStage` 1:1 同步联动）；
/// - 顶栏右：纯图标原生 `Menu`（列表/三列网格持久化切换、可用排序档与正反方向、用户标签筛选与清除）；
/// - 底部搜索：点击底栏搜索钮后原地从底部弹出共享 `ChogumiSearchThumbDock`，实时筛选五个状态分区而不跳转独立页面。
struct ProgressScreen: View {
    let container: AppContainer
    let router: AppRouter

    @State private var viewModel: ProgressViewModel
    @State private var wheelController: ChogumiWheelSwipeController<CollectionType>
    @State private var scrollStore = ChogumiWheelPagerScrollStore<ProgressScrollSlotKey>()
    @State private var retapTracker = ChogumiRootTabRetapTracker()
    @State private var retapRefreshGeneration: UInt64 = 0
    @State private var retapRefreshFeedbackTick: UInt64 = 0
    @FocusState private var isProgressSearchFocused: Bool
    @AccessibilityFocusState private var isProgressSearchAccessibilityFocused: Bool
    #if DEBUG
    @State private var previewViewModeOverride: ProgressViewMode?
    #endif
    @AppStorage(ProgressViewMode.storageKey) private var persistedViewModeRaw: String = ProgressViewMode.list.rawValue
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(container: AppContainer, router: AppRouter) {
        self.container = container
        self.router = router
        let initialViewModel = ProgressViewModel(container: container)
        self._viewModel = State(initialValue: initialViewModel)
        self._wheelController = State(
            initialValue: ChogumiWheelSwipeController(initialSelection: initialViewModel.selectedCollectionType)
        )
        #if DEBUG
        self._previewViewModeOverride = State(initialValue: nil)
        #endif
    }

    #if DEBUG
    init(
        viewModel: ProgressViewModel,
        container: AppContainer,
        router: AppRouter,
        previewViewMode: ProgressViewMode? = nil
    ) {
        self.container = container
        self.router = router
        self._viewModel = State(initialValue: viewModel)
        self._wheelController = State(
            initialValue: ChogumiWheelSwipeController(initialSelection: viewModel.selectedCollectionType)
        )
        self._previewViewModeOverride = State(initialValue: previewViewMode)
    }
    #endif

    private var activeViewMode: ProgressViewMode {
        #if DEBUG
        if let previewViewModeOverride {
            return previewViewModeOverride
        }
        #endif
        return ProgressViewMode(rawValue: persistedViewModeRaw) ?? .list
    }

    private var isAuthenticatedStage: Bool {
        #if DEBUG
        if viewModel.isPreviewFixture {
            return true
        }
        #endif
        if case .authenticated = container.sessionState {
            return true
        }
        return false
    }

    private var isSwipeGestureEnabled: Bool {
        isAuthenticatedStage && viewModel.editTarget == nil && !router.isSidebarOpen
    }

    private var showListComments: Bool {
        (container.preferences ?? AppPreferencesSnapshot()).showListComments
    }

    private var showListCommentsBinding: Binding<Bool> {
        Binding(
            get: { showListComments },
            set: { nextValue in
                guard nextValue != showListComments else { return }
                container.selectShowListComments(nextValue)
            }
        )
    }

    var body: some View {
        @Bindable var bindableViewModel = viewModel

        ProgressScreenStageView(
            sessionState: container.sessionState,
            viewModel: viewModel,
            viewMode: activeViewMode,
            showListComments: showListComments,
            coverQuality: container.preferences?.coverQuality ?? .default,
            container: container,
            router: router,
            wheelController: wheelController,
            scrollStore: scrollStore,
            isSwipeEnabled: isSwipeGestureEnabled,
            onRequestLogin: requestLogin,
            onRetryInitialization: retrySessionInitialization,
            onEmptyPrimaryAction: handleEmptyPrimaryAction
        )
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if router.isProgressSearchActive {
                let activeSessionToken = router.progressSearchSessionToken
                ChogumiSearchThumbDock(
                    query: $bindableViewModel.searchQuery,
                    placeholder: "搜索标题、原名、标签或短评",
                    isSearchFieldFocused: $isProgressSearchFocused,
                    isSearchFieldAccessibilityFocused: $isProgressSearchAccessibilityFocused,
                    requestsInitialFocus: true,
                    retractsBeforeDismiss: true,
                    sessionToken: activeSessionToken,
                    onSubmit: {
                        isProgressSearchFocused = false
                    },
                    onDismiss: {
                        dismissProgressSearch(matchingSessionToken: activeSessionToken)
                    }
                )
                .padding(.horizontal, ChogumiSpacing.md)
                .padding(.vertical, ChogumiSpacing.xs)
                .transition(reduceMotion ? .opacity : .asymmetric(insertion: .opacity, removal: .identity))
            }
        }
        .animation(
            ChogumiSearchThumbDock.dockAnimation(
                isActive: router.isProgressSearchActive,
                retractsBeforeDismiss: true,
                reducedMotion: reduceMotion
            ),
            value: router.isProgressSearchActive
        )
        .navigationTitle(Text(verbatim: "进度"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                ProgressSubjectTypeMenu(
                    selectedSubjectType: viewModel.selectedSubjectType,
                    selection: $bindableViewModel.subjectScopeSelection
                )
            }

            ToolbarItem(placement: .principal) {
                WheelCapsulePicker(
                    items: CollectionType.progressDisplayOrder,
                    selection: wheelController.wheelSelectionBinding { nextStatus in
                        viewModel.collectionTypeSelection = nextStatus
                    },
                    externalStepProgress: wheelController.wheelSwipeProgress,
                    accessibilityTitle: "收藏状态",
                    onReselectCurrent: handleActiveStatusRetap
                ) { item in
                    item.displayLabel(for: viewModel.selectedSubjectType)
                }
            }
            .sharedBackgroundVisibility(.hidden)

            ToolbarItem(placement: .topBarTrailing) {
                #if DEBUG
                ProgressOptionsMenu(
                    viewModel: viewModel,
                    persistedViewModeRaw: $persistedViewModeRaw,
                    showListComments: showListCommentsBinding,
                    previewViewModeOverride: $previewViewModeOverride
                )
                #else
                ProgressOptionsMenu(
                    viewModel: viewModel,
                    persistedViewModeRaw: $persistedViewModeRaw,
                    showListComments: showListCommentsBinding
                )
                #endif
            }
        }
        .collectionEditSheet(target: $bindableViewModel.editTarget, container: container)
        .task {
            viewModel.startObserving()
        }
        .onChange(of: router.pendingProgressPreset, initial: true) { _, _ in
            if let preset = router.consumeProgressPreset() {
                wheelController.cancelActiveGesture(syncingTo: viewModel.selectedCollectionType)
                viewModel.applyLaunchPreset(preset)
                wheelController.syncExternalSelection(viewModel.selectedCollectionType)
            }
        }
        .onChange(of: container.sessionState, initial: true) { previousState, nextState in
            if previousState != nextState {
                scrollStore.resetAll()
            }
            if case .authenticated = nextState {
                // 保持会话切换后由状态流同步
            } else {
                wheelController.cancelActiveGesture(syncingTo: viewModel.selectedCollectionType)
                router.dismissProgressSearch()
            }
            viewModel.handleSessionStateChanged(nextState)
        }
        .onChange(of: viewModel.scrollResetEpoch) { _, _ in
            scrollStore.resetAll()
            retapTracker.resetTapHistory()
            retapTracker.finishRefreshing()
        }
        .onChange(of: viewModel.selectedCollectionType) { _, _ in
            retapTracker.resetTapHistory()
            retapTracker.finishRefreshing()
        }
        .onChange(of: router.rootTabRetapEvent) { _, event in
            guard event?.tab == .progress else { return }
            handleActiveStatusRetap()
        }
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.55), trigger: retapRefreshFeedbackTick)
        .onChange(of: router.isProgressSearchActive) { _, isActive in
            if !isActive {
                isProgressSearchFocused = false
                isProgressSearchAccessibilityFocused = false
                viewModel.clearSearchQuery()
            }
        }
        .onChange(of: router.hasPushedSubpage) { _, hasPushed in
            if hasPushed {
                isProgressSearchFocused = false
            }
        }
        .onChange(of: container.appTime.today) { _, _ in
            viewModel.handleTodayChanged()
        }
        .onChange(of: container.features?.publicRatings) { _, _ in
            viewModel.handlePublicRatingsChanged()
        }
    }

    private func requestLogin() {
        container.requestLogin()
    }

    private func retrySessionInitialization() {
        Task {
            await container.retrySessionInitialization()
        }
    }

    private func dismissProgressSearch(matchingSessionToken expectedToken: UInt64? = nil) {
        if let expectedToken, expectedToken != router.progressSearchSessionToken {
            return
        }
        isProgressSearchFocused = false
        isProgressSearchAccessibilityFocused = false
        viewModel.clearSearchQuery()
        router.dismissProgressSearch(matchingSessionToken: expectedToken)
    }

    private func handleEmptyPrimaryAction() {
        if !viewModel.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            viewModel.clearSearchQuery()
        } else if !viewModel.selectedTags.isEmpty {
            viewModel.clearTagFilter()
        } else {
            router.openSearch()
        }
    }

    private func handleActiveStatusRetap() {
        guard isAuthenticatedStage,
              !router.isSidebarOpen,
              viewModel.editTarget == nil else {
            return
        }
        let activeStatus = viewModel.selectedCollectionType
        let slotKey = ProgressScrollSlotKey(
            status: activeStatus,
            scopeEpoch: viewModel.subjectTypeEpoch
        )
        let action = retapTracker.resolve(isScrolledDown: scrollStore.isScrolledDown(for: slotKey))
        switch action {
        case .ignore:
            return
        case .scrollToTop:
            scrollStore.scrollToTop(for: slotKey, animated: true)
        case .scrollToTopAndRefresh:
            scrollStore.scrollToTop(for: slotKey, animated: true)
            triggerActiveStatusRefresh(status: activeStatus)
        case .refresh:
            triggerActiveStatusRefresh(status: activeStatus)
        }
    }

    private func triggerActiveStatusRefresh(status: CollectionType) {
        retapRefreshGeneration &+= 1
        let generation = retapRefreshGeneration
        retapRefreshFeedbackTick &+= 1
        Task {
            defer {
                if retapRefreshGeneration == generation {
                    retapTracker.finishRefreshing()
                }
            }
            await viewModel.refresh(status: status)
        }
    }
}

// MARK: - 顶栏左/右菜单子视图

private struct ProgressSubjectTypeMenu: View {
    let selectedSubjectType: SubjectType?
    @Binding var selection: ProgressSubjectScope

    var body: some View {
        Menu {
            Picker(selection: $selection) {
                ForEach(ProgressSubjectScope.menuOrder) { scope in
                    SwiftUI.Label {
                        Text(verbatim: scope.title)
                    } icon: {
                        Image(systemName: scope.symbolName)
                    }
                    .tag(scope)
                }
            } label: {
                Text(verbatim: "条目类型")
            }
        } label: {
            SwiftUI.Label {
                Text(verbatim: "条目类型：\(selectedSubjectType.displayNameOrAll)")
            } icon: {
                Image(systemName: selectedSubjectType.symbolNameOrAll)
                    .imageScale(.small)
                    .contentTransition(.symbolEffect(.replace))
            }
            .labelStyle(.iconOnly)
        }
    }
}

private struct ProgressOptionsMenu: View {
    @Bindable var viewModel: ProgressViewModel
    @Binding var persistedViewModeRaw: String
    @Binding var showListComments: Bool
    #if DEBUG
    @Binding var previewViewModeOverride: ProgressViewMode?
    #endif

    private var currentMode: ProgressViewMode {
        #if DEBUG
        if let previewViewModeOverride {
            return previewViewModeOverride
        }
        #endif
        return ProgressViewMode(rawValue: persistedViewModeRaw) ?? .list
    }

    var body: some View {
        let currentOrder = viewModel.effectiveOrder
        let directionPair = currentOrder.sort.directionLabels
        let hasTagSection = !viewModel.menuTagOptions.isEmpty || !viewModel.selectedTags.isEmpty

        Menu {
            Section {
                ForEach(ProgressViewMode.allCases) { mode in
                    Button {
                        selectViewMode(mode)
                    } label: {
                        SwiftUI.Label {
                            Text(verbatim: mode.title)
                        } icon: {
                            Image(systemName: currentMode == mode ? "checkmark" : mode.symbolName)
                        }
                    }
                }
            } header: {
                Text(verbatim: "视图模式")
            }

            Section {
                Toggle(isOn: $showListComments) {
                    SwiftUI.Label {
                        Text(verbatim: "列表显示短评")
                    } icon: {
                        Image(systemName: "text.quote")
                    }
                }
            } header: {
                Text(verbatim: "显示选项")
            }

            Section {
                Picker(selection: $viewModel.sortSelection) {
                    ForEach(viewModel.availableSorts, id: \.self) { sort in
                        Text(verbatim: sort.displayLabel(for: viewModel.selectedSubjectType))
                            .tag(sort)
                    }
                } label: {
                    Text(verbatim: "排序依据")
                }

                Picker(selection: $viewModel.reversedSelection) {
                    Text(verbatim: directionPair.defaultOrder)
                        .tag(false)
                    Text(verbatim: directionPair.reversedOrder)
                        .tag(true)
                } label: {
                    Text(verbatim: "排序方向")
                }
            } header: {
                Text(verbatim: "排序方式")
            }

            if hasTagSection {
                Section {
                    if !viewModel.selectedTags.isEmpty {
                        Button(role: .destructive, action: viewModel.clearTagFilter) {
                            SwiftUI.Label {
                                Text(verbatim: "清除标签筛选")
                            } icon: {
                                Image(systemName: "xmark.circle")
                            }
                        }
                    }

                    ForEach(viewModel.menuTagOptions, id: \.key) { option in
                        let isSelected = viewModel.selectedTags.contains(option.key)
                        Button {
                            viewModel.toggleTag(option.key)
                        } label: {
                            if isSelected {
                                SwiftUI.Label {
                                    Text(verbatim: "\(option.key) (\(String(option.count)))")
                                } icon: {
                                    Image(systemName: "checkmark")
                                }
                            } else {
                                SwiftUI.Label {
                                    Text(verbatim: "\(option.key) (\(String(option.count)))")
                                } icon: {
                                    Image(systemName: "tag")
                                }
                            }
                        }
                    }
                } header: {
                    Text(verbatim: "我的标签")
                }
            }
        } label: {
            SwiftUI.Label {
                if viewModel.selectedTags.isEmpty {
                    Text(verbatim: "视图、排序与标签筛选")
                } else {
                    Text(verbatim: "视图、排序与标签筛选，已选 \(String(viewModel.selectedTags.count)) 个标签")
                }
            } icon: {
                Image(systemName: "slider.horizontal.3")
            }
            .labelStyle(.iconOnly)
        }
    }

    private func selectViewMode(_ mode: ProgressViewMode) {
        guard mode != currentMode else { return }
        #if DEBUG
        if previewViewModeOverride != nil {
            previewViewModeOverride = mode
        } else {
            persistedViewModeRaw = mode.rawValue
        }
        #else
        persistedViewModeRaw = mode.rawValue
        #endif
    }
}

// MARK: - 主舞台分支视图与共享横向 1:1 翻页舞台

private nonisolated struct ProgressScrollSlotKey: Hashable, Sendable {
    let status: CollectionType
    let scopeEpoch: Int
}

private enum ProgressStageKind: Equatable {
    case loading
    case failed
    case empty
    case content

    init(_ stage: ProgressContentStage) {
        switch stage {
        case .loading:
            self = .loading
        case .failed:
            self = .failed
        case .empty:
            self = .empty
        case .content:
            self = .content
        }
    }
}

private struct ProgressScreenStageView: View {
    let sessionState: SessionState
    let viewModel: ProgressViewModel
    let viewMode: ProgressViewMode
    let showListComments: Bool
    let coverQuality: CoverQuality
    let container: AppContainer
    let router: AppRouter
    let wheelController: ChogumiWheelSwipeController<CollectionType>
    let scrollStore: ChogumiWheelPagerScrollStore<ProgressScrollSlotKey>
    let isSwipeEnabled: Bool
    let onRequestLogin: @MainActor () -> Void
    let onRetryInitialization: @MainActor () -> Void
    let onEmptyPrimaryAction: @MainActor () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        #if DEBUG
        if viewModel.isPreviewFixture {
            authenticatedPager
        } else {
            sessionRoutedBody
        }
        #else
        sessionRoutedBody
        #endif
    }

    @ViewBuilder
    private var sessionRoutedBody: some View {
        switch sessionState {
        case .initializing:
            ZStack(alignment: .top) {
                ProgressSkeletonScrollView(
                    viewMode: viewMode,
                    drawsCanvasBackground: false,
                    hidesBottomScrollEdgeEffect: router.isProgressSearchActive
                )
                .id(viewMode)
                .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
            }
            .animation(
                ChogumiMotion.resolved(ChogumiMotion.stageCrossfade, reducedMotion: reduceMotion),
                value: viewMode
            )
            .chogumiCanvasBackground()

        case .unauthenticated:
            PageStateScrollStage(canvasColor: ChogumiColors.canvas) {
                PageStatusView(
                    state: PageState<Never>.unauthenticated(
                        PageStateCopy(
                            title: "同步你的追番与收藏",
                            message: SignInPrompt.defaultMessage,
                            primaryActionTitle: SignInPrompt.defaultActionTitle
                        )
                    ),
                    onPrimaryAction: onRequestLogin
                )
            }
            .scrollEdgeEffectHidden(router.isProgressSearchActive, for: .bottom)

        case .initializationError:
            PageStateScrollStage(canvasColor: ChogumiColors.canvas) {
                PageStatusView(
                    state: resolvePageFailure(from: .storage) as PageState<Never>,
                    onPrimaryAction: onRetryInitialization
                )
            }
            .scrollEdgeEffectHidden(router.isProgressSearchActive, for: .bottom)

        case .authenticated:
            authenticatedPager
        }
    }

    private var authenticatedPager: some View {
        ChogumiWheelPagerStage(
            items: CollectionType.progressDisplayOrder,
            currentItem: viewModel.selectedCollectionType,
            controller: wheelController,
            wrapsAround: true,
            isSwipeEnabled: isSwipeEnabled,
            drawsCanvasBackground: true,
            onCommitSelection: { nextStatus in
                viewModel.collectionTypeSelection = nextStatus
            }
        ) { status in
            ProgressStatusPageView(
                status: status,
                isActiveSlot: status == viewModel.selectedCollectionType,
                viewModel: viewModel,
                viewMode: viewMode,
                showListComments: showListComments,
                scrollStore: scrollStore,
                coverQuality: coverQuality,
                container: container,
                router: router,
                onEmptyPrimaryAction: onEmptyPrimaryAction
            )
        }
    }
}

private struct ProgressStatusPageView: View {
    let status: CollectionType
    let isActiveSlot: Bool
    let viewModel: ProgressViewModel
    let viewMode: ProgressViewMode
    let showListComments: Bool
    let scrollStore: ChogumiWheelPagerScrollStore<ProgressScrollSlotKey>
    let coverQuality: CoverQuality
    let container: AppContainer
    let router: AppRouter
    let onEmptyPrimaryAction: @MainActor () -> Void

    @State private var displayedViewMode: ProgressViewMode
    @State private var offscreenModeSyncTask: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        status: CollectionType,
        isActiveSlot: Bool,
        viewModel: ProgressViewModel,
        viewMode: ProgressViewMode,
        showListComments: Bool,
        scrollStore: ChogumiWheelPagerScrollStore<ProgressScrollSlotKey>,
        coverQuality: CoverQuality,
        container: AppContainer,
        router: AppRouter,
        onEmptyPrimaryAction: @escaping @MainActor () -> Void
    ) {
        self.status = status
        self.isActiveSlot = isActiveSlot
        self.viewModel = viewModel
        self.viewMode = viewMode
        self.showListComments = showListComments
        self.scrollStore = scrollStore
        self.coverQuality = coverQuality
        self.container = container
        self.router = router
        self.onEmptyPrimaryAction = onEmptyPrimaryAction
        self._displayedViewMode = State(initialValue: viewMode)
    }

    private var activeStageCrossfadeAnimation: Animation? {
        guard isActiveSlot else { return nil }
        return ChogumiMotion.resolved(ChogumiMotion.stageCrossfade, reducedMotion: reduceMotion)
    }

    var body: some View {
        let stageEpoch = viewModel.subjectTypeEpoch
        let stage = viewModel.contentStage(for: status)
        let items = viewModel.displayedItems(for: status)
        let emptyCopy: PageStateCopy? = if case .empty = stage {
            ProgressPresentation.emptyStateCopy(
                subjectType: viewModel.selectedSubjectType,
                collectionType: status,
                viewMode: displayedViewMode,
                activeTags: viewModel.selectedTags,
                searchQuery: viewModel.searchQuery
            )
        } else {
            nil
        }

        ZStack {
            ProgressStatusScopedStageView(
                status: status,
                scopeEpoch: stageEpoch,
                stage: stage,
                items: items,
                emptyCopy: emptyCopy,
                isActiveSlot: isActiveSlot,
                viewModel: viewModel,
                displayedViewMode: displayedViewMode,
                showListComments: showListComments,
                scrollStore: scrollStore,
                coverQuality: coverQuality,
                container: container,
                router: router,
                onEmptyPrimaryAction: onEmptyPrimaryAction
            )
            .id(stageEpoch)
            .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
            .onDisappear {
                if stageEpoch < viewModel.subjectTypeEpoch {
                    scrollStore.pruneSavedOffsets { $0.scopeEpoch <= stageEpoch }
                }
            }
        }
        .animation(activeStageCrossfadeAnimation, value: stageEpoch)
        .onChange(of: viewMode) { _, nextMode in
            offscreenModeSyncTask?.cancel()
            offscreenModeSyncTask = nil
            guard displayedViewMode != nextMode else { return }
            if isActiveSlot {
                let anim = ChogumiMotion.resolved(ChogumiMotion.stageCrossfade, reducedMotion: reduceMotion)
                withAnimation(anim) {
                    displayedViewMode = nextMode
                }
            } else {
                offscreenModeSyncTask = Task { @MainActor in
                    await Task.yield()
                    guard !Task.isCancelled, displayedViewMode != nextMode else { return }
                    applyModeWithoutAnimation(nextMode)
                }
            }
        }
        .onChange(of: isActiveSlot) { _, nextActive in
            guard nextActive, displayedViewMode != viewMode else { return }
            offscreenModeSyncTask?.cancel()
            offscreenModeSyncTask = nil
            applyModeWithoutAnimation(viewMode)
        }
        .onDisappear {
            offscreenModeSyncTask?.cancel()
            offscreenModeSyncTask = nil
        }
    }

    private func applyModeWithoutAnimation(_ nextMode: ProgressViewMode) {
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            displayedViewMode = nextMode
        }
    }
}

private struct ProgressStatusScopedStageView: View {
    let status: CollectionType
    let scopeEpoch: Int
    let stage: ProgressContentStage
    let items: [UserCollectionBo]
    let emptyCopy: PageStateCopy?
    let isActiveSlot: Bool
    let viewModel: ProgressViewModel
    let displayedViewMode: ProgressViewMode
    let showListComments: Bool
    let scrollStore: ChogumiWheelPagerScrollStore<ProgressScrollSlotKey>
    let coverQuality: CoverQuality
    let container: AppContainer
    let router: AppRouter
    let onEmptyPrimaryAction: @MainActor () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var activeStageCrossfadeAnimation: Animation? {
        guard isActiveSlot else { return nil }
        return ChogumiMotion.resolved(ChogumiMotion.stageCrossfade, reducedMotion: reduceMotion)
    }

    var body: some View {
        let stageKind = ProgressStageKind(stage)

        ZStack {
            switch stage {
            case .loading:
                ZStack(alignment: .top) {
                    ProgressSkeletonScrollView(
                        viewMode: displayedViewMode,
                        drawsCanvasBackground: false,
                        hidesBottomScrollEdgeEffect: router.isProgressSearchActive
                    )
                    .id(displayedViewMode)
                    .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
                }
                .animation(activeStageCrossfadeAnimation, value: displayedViewMode)
                .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)

            case .failed(let failure):
                PageStateScrollStage(
                    canvasColor: nil,
                    onRefresh: { await viewModel.refresh(status: status) }
                ) {
                    PageStatusView(
                        state: resolvePageFailure(from: failure) as PageState<Never>,
                        onPrimaryAction: { viewModel.triggerRefresh(status: status) }
                    )
                }
                .scrollEdgeEffectHidden(router.isProgressSearchActive, for: .bottom)
                .scrollDismissesKeyboard(.interactively)
                .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)

            case .empty:
                PageStateScrollStage(
                    canvasColor: nil,
                    onRefresh: { await viewModel.refresh(status: status) }
                ) {
                    PageStatusView(
                        state: PageState<Never>.empty(emptyCopy),
                        onPrimaryAction: onEmptyPrimaryAction
                    )
                }
                .scrollEdgeEffectHidden(router.isProgressSearchActive, for: .bottom)
                .scrollDismissesKeyboard(.interactively)
                .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)

            case .content:
                ProgressStatusContentScrollView(
                    status: status,
                    scopeEpoch: scopeEpoch,
                    items: items,
                    isActiveSlot: isActiveSlot,
                    viewModel: viewModel,
                    viewMode: displayedViewMode,
                    showListComments: showListComments,
                    scrollStore: scrollStore,
                    coverQuality: coverQuality,
                    container: container,
                    router: router
                )
                .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
            }
        }
        .animation(activeStageCrossfadeAnimation, value: stageKind)
    }
}

private struct ProgressStatusContentScrollView: View {
    let status: CollectionType
    let scopeEpoch: Int
    let items: [UserCollectionBo]
    let isActiveSlot: Bool
    let viewModel: ProgressViewModel
    let viewMode: ProgressViewMode
    let showListComments: Bool
    let scrollStore: ChogumiWheelPagerScrollStore<ProgressScrollSlotKey>
    let coverQuality: CoverQuality
    let container: AppContainer
    let router: AppRouter

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var activeItemReflowAnimation: Animation? {
        guard isActiveSlot else { return nil }
        return ChogumiMotion.resolved(
            ChogumiMotion.tapPlace,
            reducedMotion: reduceMotion,
            allowCrossFade: false
        )
    }

    private var activeModeCrossfadeAnimation: Animation? {
        guard isActiveSlot else { return nil }
        return ChogumiMotion.resolved(ChogumiMotion.stageCrossfade, reducedMotion: reduceMotion)
    }

    var body: some View {
        let itemIds = items.map(\.subjectId)

        ZStack {
            switch viewMode {
            case .list:
                modeScrollStage {
                    LazyVStack(spacing: ProgressLayoutMetrics.listCardSpacing) {
                        ForEach(items) { item in
                            let cardPresentation = viewModel.cardPresentation(for: item)
                                .withListCommentsVisible(showListComments)
                            EditorialProgressCardView(
                                item: item,
                                presentation: cardPresentation,
                                currentCollectionType: viewModel.resolvedCollectionType(for: item),
                                coverQuality: coverQuality,
                                markOrigin: viewModel.markOrigin,
                                container: container,
                                router: router,
                                onOpenSubject: {
                                    SubjectCoverHintCache.shared.record(
                                        subjectId: item.subjectId,
                                        coverURL: item.subject?.coverURL,
                                        displayName: cardPresentation.title
                                    )
                                    router.openSubject(id: item.subjectId)
                                },
                                onAdvance: {
                                    viewModel.advanceProgress(for: item)
                                },
                                onMarkFinished: {
                                    viewModel.markFinished(for: item)
                                },
                                onStartDoing: {
                                    viewModel.startDoing(for: item)
                                },
                                onEditCollection: {
                                    viewModel.openEditSheet(for: item)
                                }
                            )
                            .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
                        }
                    }
                    .animation(activeItemReflowAnimation, value: itemIds)
                    .animation(activeItemReflowAnimation, value: showListComments)
                }
                .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)

            case .grid:
                modeScrollStage {
                    ProgressPosterGridView(
                        items: items,
                        coverQuality: coverQuality,
                        markOrigin: viewModel.markOrigin,
                        container: container,
                        router: router,
                        collectionTypeProvider: { item in
                            viewModel.resolvedCollectionType(for: item)
                        },
                        presentationProvider: { item in
                            viewModel.gridCellPresentation(for: item, collectionType: status)
                        },
                        onOpenSubject: { item in
                            router.openSubject(id: item.subjectId)
                        },
                        onAdvance: { item in
                            viewModel.advanceProgress(for: item)
                        },
                        onMarkFinished: { item in
                            viewModel.markFinished(for: item)
                        },
                        onEditCollection: { item in
                            viewModel.openEditSheet(for: item)
                        }
                    )
                    .animation(activeItemReflowAnimation, value: itemIds)
                }
                .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
            }
        }
        .animation(activeModeCrossfadeAnimation, value: viewMode)
    }

    private func modeScrollStage<Content: View>(
        @ViewBuilder content: () -> Content
    ) -> some View {
        ScrollView(.vertical) {
            content()
                .padding(.horizontal, ProgressLayoutMetrics.screenHorizontalPadding)
        }
        .contentMargins(.top, ProgressLayoutMetrics.screenTopPadding, for: .scrollContent)
        .contentMargins(.bottom, ProgressLayoutMetrics.screenBottomPadding, for: .scrollContent)
        .chogumiWheelPagerScrollPosition(
            store: scrollStore,
            item: ProgressScrollSlotKey(status: status, scopeEpoch: scopeEpoch)
        )
        .scrollEdgeEffectStyle(.soft, for: .top)
        .scrollEdgeEffectHidden(router.isProgressSearchActive, for: .bottom)
        .scrollDismissesKeyboard(.interactively)
        .refreshable {
            await viewModel.refresh(status: status)
        }
    }
}

// MARK: - 预览夹具与双模式 #Preview

#if DEBUG
@MainActor
private enum ProgressPreviewFixtures {
    static func makeDoingViewModel(container: AppContainer) -> ProgressViewModel {
        let items: [UserCollectionBo] = [
            UserCollectionBo(
                subjectId: 400602,
                subjectType: .anime,
                type: .doing,
                rate: 9,
                tags: ["奇幻", "公路片"],
                epStatus: 18,
                updatedAtMillis: 1_764_050_000_000,
                subject: SubjectBo(
                    id: 400602,
                    type: .anime,
                    name: "Sousou no Frieren",
                    nameCn: "葬送的芙莉莲",
                    date: "2023-09-29",
                    ratingScore: 8.6,
                    eps: 24
                )
            ),
            UserCollectionBo(
                subjectId: 326895,
                subjectType: .book,
                type: .doing,
                rate: 9,
                tags: ["奇幻", "美食"],
                epStatus: 56,
                volStatus: 8,
                updatedAtMillis: 1_764_040_000_000,
                subject: SubjectBo(
                    id: 326895,
                    type: .book,
                    name: "Dungeon Meshi",
                    nameCn: "迷宫饭",
                    date: "2015-01-15",
                    ratingScore: 8.7,
                    eps: 97,
                    volumes: 14
                )
            ),
            UserCollectionBo(
                subjectId: 975,
                subjectType: .anime,
                type: .doing,
                rate: 8,
                tags: ["热血", "长篇"],
                epStatus: 1124,
                updatedAtMillis: 1_764_030_000_000,
                subject: SubjectBo(
                    id: 975,
                    type: .anime,
                    name: "ONE PIECE",
                    nameCn: "海贼王",
                    date: "1999-10-20",
                    ratingScore: 8.3,
                    eps: 1500
                )
            ),
            UserCollectionBo(
                subjectId: 443428,
                subjectType: .anime,
                type: .doing,
                rate: 0,
                tags: ["音乐", "原创"],
                epStatus: 10,
                updatedAtMillis: 1_764_020_000_000,
                subject: SubjectBo(
                    id: 443428,
                    type: .anime,
                    name: "Girls Band Cry",
                    nameCn: "少女乐队的呐喊",
                    date: "2024-04-06",
                    ratingScore: 8.1,
                    eps: 12
                )
            ),
            UserCollectionBo(
                subjectId: 278901,
                subjectType: .anime,
                type: .doing,
                rate: 8,
                tags: ["科幻"],
                epStatus: 32,
                updatedAtMillis: 1_764_010_000_000,
                subject: SubjectBo(
                    id: 278901,
                    type: .anime,
                    name: "Mobile Suit Gundam",
                    nameCn: "机动战士高达",
                    date: "1979-04-07",
                    ratingScore: 8.5,
                    eps: 50
                )
            ),
            UserCollectionBo(
                subjectId: 160209,
                subjectType: .anime,
                type: .doing,
                rate: 9,
                tags: ["剧场版"],
                epStatus: 0,
                updatedAtMillis: 1_764_000_000_000,
                subject: SubjectBo(
                    id: 160209,
                    type: .anime,
                    name: "Look Back",
                    nameCn: "蓦然回首",
                    date: "2024-06-28",
                    ratingScore: 8.4,
                    eps: 1
                )
            ),
            UserCollectionBo(
                subjectId: 10440,
                subjectType: .anime,
                type: .doing,
                rate: 9,
                tags: ["OVA", "科幻"],
                epStatus: 2,
                updatedAtMillis: 1_763_990_000_000,
                subject: SubjectBo(
                    id: 10440,
                    type: .anime,
                    name: "Top wo Nerae!",
                    nameCn: "飞跃巅峰",
                    date: "1988-10-07",
                    ratingScore: 8.5,
                    eps: 3
                )
            ),
            UserCollectionBo(
                subjectId: 253,
                subjectType: .anime,
                type: .done,
                rate: 10,
                tags: ["科幻", "经典"],
                epStatus: 26,
                updatedAtMillis: 1_763_980_000_000,
                subject: SubjectBo(
                    id: 253,
                    type: .anime,
                    name: "Cowboy Bebop",
                    nameCn: "星际牛仔",
                    date: "1998-04-03",
                    ratingScore: 9.1,
                    eps: 26
                )
            ),
            UserCollectionBo(
                subjectId: 10380,
                subjectType: .anime,
                type: .done,
                rate: 9,
                tags: ["科幻", "悬疑"],
                epStatus: 24,
                updatedAtMillis: 1_763_970_000_000,
                subject: SubjectBo(
                    id: 10380,
                    type: .anime,
                    name: "Steins;Gate",
                    nameCn: "命运石之门",
                    date: "2011-04-05",
                    ratingScore: 8.8,
                    eps: 24
                )
            ),
            UserCollectionBo(
                subjectId: 33702,
                subjectType: .anime,
                type: .done,
                rate: 9,
                tags: ["日常", "青春"],
                epStatus: 22,
                updatedAtMillis: 1_763_960_000_000,
                subject: SubjectBo(
                    id: 33702,
                    type: .anime,
                    name: "Hyouka",
                    nameCn: "冰菓",
                    date: "2012-04-22",
                    ratingScore: 8.2,
                    eps: 22
                )
            ),
            UserCollectionBo(
                subjectId: 311,
                subjectType: .anime,
                type: .wish,
                rate: 0,
                tags: ["科幻", "经典"],
                epStatus: 0,
                updatedAtMillis: 1_763_950_000_000,
                subject: SubjectBo(
                    id: 311,
                    type: .anime,
                    name: "Mushishi",
                    nameCn: "虫师",
                    date: "2005-10-22",
                    ratingScore: 8.9,
                    eps: 26
                )
            ),
            UserCollectionBo(
                subjectId: 237,
                subjectType: .anime,
                type: .wish,
                rate: 0,
                tags: ["电影", "悬疑"],
                epStatus: 0,
                updatedAtMillis: 1_763_940_000_000,
                subject: SubjectBo(
                    id: 237,
                    type: .anime,
                    name: "Perfect Blue",
                    nameCn: "未麻的部屋",
                    date: "1998-02-28",
                    ratingScore: 8.7,
                    eps: 1
                )
            ),
            UserCollectionBo(
                subjectId: 1851,
                subjectType: .anime,
                type: .wish,
                rate: 0,
                tags: ["运动"],
                epStatus: 0,
                updatedAtMillis: 1_763_930_000_000,
                subject: SubjectBo(
                    id: 1851,
                    type: .anime,
                    name: "Ping Pong THE ANIMATION",
                    nameCn: "乒乓",
                    date: "2014-04-10",
                    ratingScore: 8.8,
                    eps: 11
                )
            ),
        ]

        let frierenEps = makeEpisodes(subjectId: 400602, total: 24, airedCount: 20)
        let onePieceEps = makeEpisodes(subjectId: 975, total: 1500, airedCount: 1126)
        let gbcEps = makeEpisodes(subjectId: 443428, total: 12, airedCount: 10, nextAirdate: "2029-12-28")
        let gundamEps = makeEpisodes(subjectId: 278901, total: 50, airedCount: 50)
        let lookBackEps = makeEpisodes(subjectId: 160209, total: 1, airedCount: 1)
        let gunbusterEps = makeEpisodes(subjectId: 10440, total: 3, airedCount: 3)

        return ProgressViewModel(
            previewContainer: container,
            items: items,
            selectedSubjectType: nil,
            selectedCollectionType: .doing,
            episodesBySubject: [
                400602: frierenEps,
                975: onePieceEps,
                443428: gbcEps,
                278901: gundamEps,
                160209: lookBackEps,
                10440: gunbusterEps,
            ],
            watchStatesBySubject: [
                400602: makeWatchStates(episodes: frierenEps, watchedCount: 18),
                975: makeWatchStates(episodes: onePieceEps, watchedCount: 1124),
                443428: makeWatchStates(episodes: gbcEps, watchedCount: 10),
                278901: makeWatchStates(episodes: gundamEps, watchedCount: 32),
                160209: makeWatchStates(episodes: lookBackEps, watchedCount: 0),
                10440: makeWatchStates(episodes: gunbusterEps, watchedCount: 2),
            ],
            pendingVisuals: [
                400602: EpPendingVisual(
                    count: 2,
                    commitAtNanos: CommitClock.nowNanos() + CommitClock.epCommitDelayNanos
                ),
            ]
        )
    }

    private static func makeEpisodes(
        subjectId: Int,
        total: Int,
        airedCount: Int,
        nextAirdate: String = "2029-12-28"
    ) -> [EpisodeBo] {
        (1...total).map { index in
            EpisodeBo(
                id: subjectId * 100 + index,
                subjectId: subjectId,
                type: EpisodeType.normal,
                name: "Episode \(index)",
                nameCn: "",
                sort: Double(index),
                ep: Double(index),
                airdate: index <= airedCount ? "2024-01-01" : nextAirdate
            )
        }
    }

    private static func makeWatchStates(episodes: [EpisodeBo], watchedCount: Int) -> [Int: EpisodeStatus] {
        var states: [Int: EpisodeStatus] = [:]
        for (idx, episode) in episodes.enumerated() {
            states[episode.id] = idx < watchedCount ? EpisodeStatus.done : EpisodeStatus.none
        }
        return states
    }
}

#Preview("Progress - List Mode") {
    let container = AppContainer()
    let router = AppRouter()
    let viewModel = ProgressPreviewFixtures.makeDoingViewModel(container: container)
    NavigationStack {
        ProgressScreen(
            viewModel: viewModel,
            container: container,
            router: router,
            previewViewMode: .list
        )
    }
    .chogumiShellEnvironment(container: container, router: router)
}

#Preview("Progress - 3-Column Grid Mode") {
    let container = AppContainer()
    let router = AppRouter()
    let viewModel = ProgressPreviewFixtures.makeDoingViewModel(container: container)
    NavigationStack {
        ProgressScreen(
            viewModel: viewModel,
            container: container,
            router: router,
            previewViewMode: .grid
        )
    }
    .chogumiShellEnvironment(container: container, router: router)
}
#endif
