import ChogumiModel
import ChogumiUI
import SwiftUI

private enum SearchScreenMotionMetrics {
    /// 空闲舞台与检索结果舞台切换时的轻微纵向位移（pt）。
    static let stageTransitionOffsetY: CGFloat = 6
}

/// 搜索舞台宿主模式：顶层全站搜索浮层（自带独立 `NavigationStack` 与底部玻璃搜索坞）或当前标签栈推入的分类筛选浏览页（直接接入当前标签 `NavigationStack`，保留原生返回按钮且不挂载底部搜索坞）。
enum SearchHostMode: Sendable, Equatable, Hashable {
    case globalOverlay
    case pushedBrowse
}

/// 全站搜索与结构化浏览控制台主舞台（与「进度」「探索」「圈子」严格共用同一原生 `NavigationStack` + `.toolbar` + 共享 `ChogumiWheelPagerStage` 框架）：
/// - 顶栏左：全局浮层态挂载原生圆形纯图标 `Menu`（切换全部作品、五类具体作品、角色、现实人物），推入浏览态留给系统原生返回按钮；
/// - 顶栏中：激活态作品检索挂载透明底 `WheelCapsulePicker`（左右各 1 枚圆钮严格保持 `midX == screenWidth / 2` 水平正中），与主体 `ChogumiWheelPagerStage` 1:1 跟手同步滑切排序；
/// - 顶栏右：仅保留唯一筛选圆钮 `ChogumiBadgedOrbButton`（固定模块操作收纳于筛选面板内；生效条件时以强调色实心圆底 + 无裁切数字角标体现筛选态，页面内不重复放置第二套筛选按钮或已选横幅）；
/// - 底部坞：全局浮层态承接 `SearchOverlayShellView` 的共享 `ChogumiSearchThumbDock`，推入浏览态不挂载底部搜索坞。
struct SearchScreen: View {
    let context: SearchLaunchContext
    let hostMode: SearchHostMode
    @Binding var query: String
    let container: AppContainer
    let router: AppRouter

    @State private var viewModel: SearchViewModel
    @State private var sortWheelController: ChogumiWheelSwipeController<SearchSort>
    @State private var editingCollectionTarget: CollectionEditTarget?
    @State private var filterSheetSourceID: ChogumiTransitionSourceID?
    @Namespace private var sheetTransitionNamespace

    @Environment(\.chogumiSearchSubmitCount) private var searchSubmitCount
    @Environment(\.chogumiSearchOverlayBackdropState) private var overlayBackdropState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var filterSourceID: ChogumiTransitionSourceID {
        .sheetTrigger(surface: "search", id: "filter")
    }

    init(
        context: SearchLaunchContext,
        hostMode: SearchHostMode = .globalOverlay,
        query: Binding<String>,
        container: AppContainer,
        router: AppRouter
    ) {
        self.context = context
        self.hostMode = hostMode
        self._query = query
        self.container = container
        self.router = router
        let initialModel = SearchViewModel(
            context: context,
            hostMode: hostMode,
            container: container
        )
        self._viewModel = State(initialValue: initialModel)
        self._sortWheelController = State(
            initialValue: ChogumiWheelSwipeController(initialSelection: initialModel.form.applied.effectiveSort)
        )
    }

    #if DEBUG
    fileprivate init(
        previewModel: SearchViewModel,
        context: SearchLaunchContext,
        hostMode: SearchHostMode = .globalOverlay,
        query: Binding<String>,
        container: AppContainer,
        router: AppRouter
    ) {
        self.context = context
        self.hostMode = hostMode
        self._query = query
        self.container = container
        self.router = router
        self._viewModel = State(initialValue: previewModel)
        self._sortWheelController = State(
            initialValue: ChogumiWheelSwipeController(initialSelection: previewModel.form.applied.effectiveSort)
        )
    }
    #endif

    private var availableSorts: [SearchSort] {
        viewModel.form.scope.isMono ? [] : viewModel.form.applied.orderedAvailableSorts
    }

    private var showsSortWheel: Bool {
        !viewModel.form.scope.isMono && viewModel.form.isActive && !availableSorts.isEmpty
    }

    private var activeFilterCount: Int {
        viewModel.form.applied.activeConditionCount
    }

    private var isSortSwipeEnabled: Bool {
        showsSortWheel
            && availableSorts.count > 1
            && !viewModel.isFilterSheetPresented
            && editingCollectionTarget == nil
    }

    private var resolvedBrowseTitle: String {
        let fallback = viewModel.form.applied.subjectType.concreteOrNil
            .map { "\($0.displayName)浏览" } ?? "浏览"
        return ChogumiNavigationTitlePolicy.resolve(
            viewModel.form.title ?? viewModel.form.applied.defaultPinnedShelfTitle,
            fallback: fallback
        )
    }

    private var resolvedNavigationTitle: String {
        switch hostMode {
        case .globalOverlay:
            "搜索"
        case .pushedBrowse:
            resolvedBrowseTitle
        }
    }

    var body: some View {
        Group {
            switch hostMode {
            case .globalOverlay:
                NavigationStack {
                    stageCore
                        .containerBackground(.clear, for: .navigation)
                }
            case .pushedBrowse:
                stageCore
            }
        }
        .collectionEditSheet(
            target: $editingCollectionTarget,
            container: container
        )
        .onAppear {
            if query != viewModel.form.draftQuery {
                query = viewModel.form.draftQuery
            }
            if hostMode == .globalOverlay {
                overlayBackdropState?.isResultsActive = viewModel.form.isActive
            }
            viewModel.start()
        }
        .onDisappear {
            viewModel.stop()
        }
        .onChange(of: query) { _, newValue in
            if newValue.isEmpty, !viewModel.form.applied.query.isEmpty {
                viewModel.onQueryCleared()
            } else if viewModel.form.draftQuery != newValue {
                viewModel.onQueryChanged(newValue)
            }
        }
        .onChange(of: viewModel.form.draftQuery) { _, newDraft in
            if query != newDraft {
                query = newDraft
            }
        }
        .onChange(of: searchSubmitCount) { oldCount, newCount in
            guard newCount != oldCount else { return }
            viewModel.onSearchSubmitted()
        }
        .onChange(of: container.sessionState) { _, newState in
            viewModel.handleSessionStateChanged(newState)
        }
        .onChange(of: container.contentVisibilityGeneration) { _, generation in
            editingCollectionTarget = nil
            viewModel.handleContentVisibilityChanged(generation)
        }
        .onChange(of: viewModel.form.applied.effectiveSort) { _, nextSort in
            sortWheelController.syncExternalSelection(nextSort)
        }
        .onChange(of: viewModel.searchGeneration) { _, _ in
            sortWheelController.cancelActiveGesture(syncingTo: viewModel.form.applied.effectiveSort)
        }
        .onChange(of: viewModel.form.isActive) { _, isActive in
            if hostMode == .globalOverlay {
                overlayBackdropState?.isResultsActive = isActive
            }
            if !isActive {
                sortWheelController.cancelActiveGesture(syncingTo: viewModel.form.applied.effectiveSort)
            }
        }
    }

    private var stageCore: some View {
        @Bindable var bindableModel = viewModel

        return stageBody
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                if hostMode == .pushedBrowse || viewModel.form.isActive {
                    ChogumiCanvasBackdrop()
                }
            }
            .navigationTitle(Text(verbatim: resolvedNavigationTitle))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if hostMode == .globalOverlay {
                    ToolbarItem(placement: .topBarLeading) {
                        SearchScopeToolbarMenu(
                            currentScope: viewModel.form.scope,
                            selection: $bindableModel.scopeSelection
                        )
                    }
                }

                ToolbarItem(placement: .principal) {
                    ZStack {
                        if showsSortWheel {
                            WheelCapsulePicker(
                                items: availableSorts,
                                selection: sortWheelController.wheelSelectionBinding { nextSort in
                                    viewModel.onSortChanged(nextSort)
                                },
                                externalStepProgress: sortWheelController.wheelSwipeProgress,
                                accessibilityTitle: "排序方式"
                            ) { sort in
                                sort.displayLabel(isTagBrowse: viewModel.form.applied.isTagBrowse)
                            }
                            .transition(.opacity)
                        } else if hostMode == .pushedBrowse {
                            Text(verbatim: resolvedBrowseTitle)
                                .font(ChogumiTypography.navigationTitle)
                                .foregroundStyle(ChogumiColors.inkPrimary)
                                .lineLimit(1)
                                .transition(.opacity)
                        } else {
                            Color.clear
                                .frame(width: 1, height: 1)
                                .accessibilityHidden(true)
                                .transition(.opacity)
                        }
                    }
                    .animation(
                        ChogumiMotion.resolved(ChogumiMotion.indicator, reducedMotion: reduceMotion),
                        value: showsSortWheel
                    )
                }
                .sharedBackgroundVisibility(.hidden)

                if !viewModel.form.scope.isMono {
                    ToolbarItem(placement: .topBarTrailing) {
                        ChogumiBadgedOrbButton(
                            systemImage: "slider.horizontal.3",
                            isActive: activeFilterCount > 0,
                            badgeText: activeFilterCount > 0 ? String(activeFilterCount) : nil,
                            accessibilityLabel: activeFilterCount > 0
                                ? "筛选，已生效 \(String(activeFilterCount)) 项条件"
                                : "打开筛选",
                            zoomSourceID: filterSourceID,
                            zoomNamespace: sheetTransitionNamespace,
                            action: openFiltersFromToolbar
                        )
                    }
                    .sharedBackgroundVisibility(.hidden)
                }
            }
            .sheet(
                isPresented: $bindableModel.isFilterSheetPresented,
                onDismiss: {
                    filterSheetSourceID = nil
                }
            ) {
                SearchFilterSheetView(
                    viewModel: viewModel,
                    currentYear: container.appTime.today.year
                )
                .chogumiShellEnvironment(container: container, router: router)
                .preferredColorScheme(container.preferredColorScheme)
                .chogumiAnchoredSheetTransition(
                    sourceID: filterSheetSourceID,
                    in: sheetTransitionNamespace
                )
            }
    }

    private func openFiltersFromToolbar() {
        filterSheetSourceID = filterSourceID
        viewModel.onFiltersOpened()
    }

    private var stageTransition: AnyTransition {
        reduceMotion
            ? .opacity
            : .opacity.combined(with: .offset(y: SearchScreenMotionMetrics.stageTransitionOffsetY))
    }

    private var stageBody: some View {
        ZStack {
            if viewModel.form.isActive {
                SearchGlobalResultsStageView(
                    viewModel: viewModel,
                    sortWheelController: sortWheelController,
                    isSortSwipeEnabled: isSortSwipeEnabled,
                    container: container,
                    router: router,
                    onEditSubjectCollection: { subject in
                        editingCollectionTarget = CollectionEditTarget(
                            id: subject.id,
                            fallbackSubject: subject
                        )
                    }
                )
                .transition(stageTransition)
            } else {
                SearchGlobalIdleStageView(
                    scope: viewModel.form.scope,
                    recentSearches: viewModel.recentSearches,
                    validationErrors: viewModel.validationErrors,
                    onSelectHistory: viewModel.onHistoryClicked,
                    onClearHistory: viewModel.clearHistory,
                    onSelectPreset: viewModel.onPresetSelected
                )
                .transition(stageTransition)
            }
        }
        .animation(
            ChogumiMotion.resolved(ChogumiMotion.indicator, reducedMotion: reduceMotion),
            value: viewModel.form.isActive
        )
    }
}

// MARK: - 顶栏语义图标控件（与进度页 1:1 统一原生圆形样式）

private struct SearchScopeToolbarMenu: View {
    let currentScope: SearchScope
    @Binding var selection: SearchScope

    var body: some View {
        Menu {
            Picker(selection: $selection) {
                ForEach(SearchPresentation.consoleScopeOptions, id: \.self) { scope in
                    SwiftUI.Label {
                        Text(verbatim: scope.consoleDisplayLabel)
                    } icon: {
                        Image(systemName: scope.symbolName)
                    }
                    .tag(scope)
                }
            } label: {
                Text(verbatim: "搜索类别")
            }
        } label: {
            SwiftUI.Label {
                Text(verbatim: "搜索类别：\(currentScope.consoleDisplayLabel)")
            } icon: {
                Image(systemName: currentScope.symbolName)
                    .imageScale(.small)
                    .contentTransition(.symbolEffect(.replace))
            }
            .labelStyle(.iconOnly)
        }
    }
}

// MARK: - Previews

#if DEBUG
#Preview("Search - Global Idle") {
    let container = AppContainer()
    let router = AppRouter(isAuthenticated: true)
    let launch = SearchLaunchContext()
    SearchOverlayShellView(context: launch, onDismiss: {}) { ctx, query in
        SearchScreen(
            previewModel: .makePreviewIdle(container: container),
            context: ctx,
            query: query,
            container: container,
            router: router
        )
    }
    .chogumiShellEnvironment(container: container, router: router)
}

#Preview("Search - Active Filtered Results") {
    let container = AppContainer()
    let router = AppRouter(isAuthenticated: true)
    let launch = SearchLaunchContext()
    SearchOverlayShellView(context: launch, onDismiss: {}) { ctx, query in
        SearchScreen(
            previewModel: .makePreviewActiveResults(container: container),
            context: ctx,
            query: query,
            container: container,
            router: router
        )
    }
    .chogumiShellEnvironment(container: container, router: router)
}

#Preview("Search - Pushed Tag Browse") {
    @Previewable @State var query = ""
    let container = AppContainer()
    let router = AppRouter(isAuthenticated: true)
    let launch = SearchLaunchContext()
    NavigationStack {
        Color.clear
            .navigationDestination(isPresented: .constant(true)) {
                SearchScreen(
                    previewModel: .makePreviewPushedTagBrowse(container: container),
                    context: launch,
                    hostMode: .pushedBrowse,
                    query: $query,
                    container: container,
                    router: router
                )
            }
    }
    .chogumiShellEnvironment(container: container, router: router)
}

#Preview("Search - Filter Sheet") {
    let container = AppContainer()
    SearchFilterSheetView(
        viewModel: SearchViewModel.makePreviewFilterSheet(container: container),
        currentYear: 2026
    )
}
#endif
