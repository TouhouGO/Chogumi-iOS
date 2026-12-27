import ChogumiModel
import ChogumiUI
import SwiftUI

/// 探索页主舞台（原生 iOS 26 顶栏 + 5 分区共享 `ChogumiWheelPagerStage` + 全幅 `ImmersiveHeroScrollView`）：
/// - 顶栏左：浏览态挂载 `TodayLeadingAvatarButton`（侧栏入口），整理态切换为 `+` 添加模块按钮；
/// - 顶栏中：始终挂载透明底 `WheelCapsulePicker`（动画 / 书籍 / 游戏 / 音乐 / 三次元），与主体 1:1 跟手滑切联动；
/// - 顶栏右：浏览态挂载语义整理图标按钮，整理态切换为高对比 `✓` 完成按钮并自动隐藏底栏；
/// - 底栏搜索按钮在探索页激活时按 `exploreSearchAll` 偏好进入当前选中分类搜索（默认按标注数排序）或「全部」空闲搜索舞台。
struct ExploreScreen: View {
    let container: AppContainer
    let router: AppRouter

    private static let addModuleSourceID = ChogumiTransitionSourceID.sheetTrigger(
        surface: "explore",
        id: "addModule"
    )

    @State private var viewModel: ExploreViewModel
    @State private var arranger: ExploreArranger
    @State private var choosingStyle = false

    @State private var scrollStore = ChogumiWheelPagerScrollStore<SubjectType>()
    @State private var retapTracker = ChogumiRootTabRetapTracker()
    @State private var retapRefreshGeneration: UInt64 = 0
    @State private var retapRefreshFeedbackTick: UInt64 = 0
    @State private var lastVisibilityGeneration: UInt64?
    @State private var domainWheelController: ChogumiWheelSwipeController<SubjectType>
    @State private var editingCollectionTarget: CollectionEditTarget?
    @State private var addSheetSourceID: ChogumiTransitionSourceID?
    @Namespace private var sheetTransitionNamespace
    @ScaledMetric(relativeTo: .title2) private var scaledHeroCaptionHeight: CGFloat = ExploreMetrics.heroCaptionBaseHeight
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(container: AppContainer, router: AppRouter) {
        let initialType = router.exploreSelectedType.concreteOrNil ?? .anime
        self.container = container
        self.router = router
        self._viewModel = State(initialValue: ExploreViewModel(container: container, initialType: initialType))
        self._arranger = State(initialValue: ExploreArranger(container: container))
        self._domainWheelController = State(
            initialValue: ChogumiWheelSwipeController(initialSelection: initialType)
        )
    }

    #if DEBUG
    fileprivate init(
        previewModel: ExploreViewModel,
        arranging: Bool = false,
        container: AppContainer,
        router: AppRouter
    ) {
        self.container = container
        self.router = router
        self._viewModel = State(initialValue: previewModel)
        let previewArranger = ExploreArranger(container: container)
        if arranging {
            previewArranger.enter()
        }
        self._arranger = State(initialValue: previewArranger)
        self._domainWheelController = State(
            initialValue: ChogumiWheelSwipeController(initialSelection: previewModel.selectedType)
        )
    }
    #endif

    private var showsArrangeList: Bool { arranger.isActive && !choosingStyle }

    private var activeCover: String? {
        let type = viewModel.selectedType
        guard let items = viewModel.trendingLoad(for: type).valueOrNil?.prefix(ExploreMetrics.heroMaxItems),
              !items.isEmpty else { return nil }
        return items[min(max(0, viewModel.heroIndex(for: type)), items.count - 1)].coverURL
    }

    private var isDomainSwipeEnabled: Bool {
        !arranger.isActive
            && editingCollectionTarget == nil
            && arranger.editor == nil
            && !arranger.isAddSheetPresented
    }

    private var modeSwitchAnimation: Animation? {
        ChogumiMotion.resolved(ChogumiMotion.stageCrossfade, reducedMotion: reduceMotion)
    }

    var body: some View {
        @Bindable var bindableArranger = arranger

        ZStack {
            ChogumiWheelPagerStage(
                items: ExplorePresentation.subjectTypes,
                currentItem: viewModel.selectedType,
                controller: domainWheelController,
                wrapsAround: true,
                isSwipeEnabled: isDomainSwipeEnabled,
                drawsCanvasBackground: true,
                onCommitSelection: { nextType in
                    selectDomain(nextType)
                }
            ) { domainType in
                browsePage(for: domainType)
            }
            .allowsHitTesting(!showsArrangeList)
            .accessibilityHidden(showsArrangeList)

            if showsArrangeList {
                arrangePage(for: viewModel.selectedType)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .chogumiCanvasBackground()
                    .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
                    .zIndex(1)
            }
        }
        .animation(modeSwitchAnimation, value: showsArrangeList)
        .navigationTitle(Text(verbatim: "探索"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if showsArrangeList {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        addSheetSourceID = Self.addModuleSourceID
                        arranger.openAddSheet()
                    } label: {
                        SwiftUI.Label {
                            Text(verbatim: "添加模块")
                        } icon: {
                            Image(systemName: "plus")
                        }
                        .labelStyle(.iconOnly)
                    }
                }
                .chogumiSheetZoomSource(id: Self.addModuleSourceID, in: sheetTransitionNamespace)
            } else if !choosingStyle {
                ToolbarItem(placement: .topBarLeading) {
                    TodayLeadingAvatarButton(
                        rawAvatarURL: container.currentUserProfile.valueOrNil?.avatarURL,
                        hasUnread: container.isCommunityEnabled && container.unreadCount > 0,
                        action: { router.isSidebarOpen = true }
                    )
                }
                .sharedBackgroundVisibility(.hidden)
            }

            ToolbarItem(placement: .principal) {
                WheelCapsulePicker(
                    items: ExplorePresentation.subjectTypes,
                    selection: domainWheelController.wheelSelectionBinding { nextType in
                        selectDomain(nextType)
                    },
                    externalStepProgress: domainWheelController.wheelSwipeProgress,
                    accessibilityTitle: "探索作品分类",
                    onReselectCurrent: handleActiveDomainRetap
                ) { type in
                    type.displayName
                }
                .disabled(choosingStyle)
            }
            .sharedBackgroundVisibility(.hidden)

            if !choosingStyle {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        if arranger.isActive {
                            exitArrangeMode()
                        } else {
                            enterArrangeMode()
                        }
                    } label: {
                        SwiftUI.Label {
                            Text(verbatim: arranger.isActive ? "完成整理" : "整理模块")
                        } icon: {
                            Image(systemName: arranger.isActive ? "checkmark" : "square.grid.2x2")
                                .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                                .foregroundStyle(arranger.isActive ? ChogumiColors.accent : ChogumiColors.inkPrimary)
                        }
                        .labelStyle(.iconOnly)
                    }
                    .disabled(!arranger.isActive && !viewModel.isLayoutLoaded(for: viewModel.selectedType))
                }
            }
        }
        .sheet(isPresented: $choosingStyle) {
            ExploreCarouselPicker(
                type: viewModel.selectedType,
                cover: activeCover,
                quality: container.preferences?.coverQuality ?? .default,
                onReturn: { choosingStyle = false },
                onFinish: exitArrangeMode
            )
            .chogumiShellEnvironment(container: container, router: router)
            .preferredColorScheme(container.preferredColorScheme)
            .presentationDetents([.height(ExploreMetrics.stylePanelHeight)])
            .presentationBackgroundInteraction(.enabled)
            .presentationDragIndicator(.visible)
        }
        .sheet(
            isPresented: $bindableArranger.isAddSheetPresented,
            onDismiss: {
                addSheetSourceID = nil
            }
        ) {
            let activeType = viewModel.selectedType
            ExploreAddModuleSheet(
                type: activeType,
                today: viewModel.today,
                layout: viewModel.shelfLayout(for: activeType),
                onNewWorks: { arranger.newWorksModule(type: activeType) },
                onNewTiles: { arranger.newTilesModule(type: activeType) },
                onToggleChoice: { choice in
                    arranger.toggleChoice(type: activeType, choice: choice)
                },
                onResetDefault: {
                    arranger.resetDefaultLayout(type: activeType)
                }
            )
            .chogumiShellEnvironment(container: container, router: router)
            .preferredColorScheme(container.preferredColorScheme)
            .chogumiAnchoredSheetTransition(
                sourceID: addSheetSourceID,
                in: sheetTransitionNamespace
            )
        }
        .sheet(item: $bindableArranger.editor) { _ in
            let activeType = viewModel.selectedType
            ExploreModuleEditorSheet(
                arranger: arranger,
                currentLayout: viewModel.shelfLayout(for: activeType),
                currentYear: viewModel.today.year,
                container: container,
                router: router
            )
            .chogumiShellEnvironment(container: container, router: router)
            .preferredColorScheme(container.preferredColorScheme)
        }
        .collectionEditSheet(
            target: $editingCollectionTarget,
            container: container
        )
        .onAppear {
            router.exploreSelectedType = viewModel.selectedType
            viewModel.start()
        }
        .onDisappear {
            viewModel.stop()
        }
        .onChange(of: container.appTime.today) { _, newDay in
            viewModel.handleTodayChanged(newDay)
        }
        .onChange(of: container.contentVisibilityGeneration, initial: true) { _, generation in
            let previous = lastVisibilityGeneration
            lastVisibilityGeneration = generation
            guard let previous, previous != generation else { return }
            editingCollectionTarget = nil
            scrollStore.resetAll()
            viewModel.handleSessionOrNsfwChanged()
        }
        .onChange(of: arranger.isActive) { _, isActive in
            if !isActive { choosingStyle = false }
            if router.isExploreArranging != isActive {
                router.isExploreArranging = isActive
            }
        }
        .onChange(of: router.isExploreArranging) { _, externalArranging in
            if !externalArranging && arranger.isActive {
                withAnimation(modeSwitchAnimation) {
                    arranger.exit()
                }
            }
        }
        .onChange(of: router.rootTabRetapEvent) { _, event in
            guard event?.tab == .explore else { return }
            handleActiveDomainRetap()
        }
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.55), trigger: retapRefreshFeedbackTick)
    }

    // MARK: - 单类浏览舞台（全幅沉浸影院头图 + 单排控制台 + 全部模块）

    private func browsePage(for domainType: SubjectType) -> some View {
        let layoutLoaded = viewModel.isLayoutLoaded(for: domainType)
        let shelves = viewModel.shelves(for: domainType)
        let entries = viewModel.entries(for: domainType)
        let backdrop = viewModel.heroBackdropState(for: domainType)

        return ImmersiveHeroScrollView(
            backdropState: backdrop,
            canvasColor: ChogumiColors.canvas,
            sectionSpacing: ExploreMetrics.consoleTopOverlapSpacing,
            heroHeightProvider: { width in
                ExplorePresentation.cinemaHeroHeight(forScreenWidth: width)
                    + max(0, scaledHeroCaptionHeight - ExploreMetrics.heroCaptionBaseHeight)
            },
            onRefresh: {
                await viewModel.refreshCurrentType()
            },
            scrollPosition: ChogumiWheelPagerScrollModifier(store: scrollStore, item: domainType)
        ) { heroContext in
            ExploreCarouselPreference(type: domainType) { style in
                ExploreCinemaHeroView(
                    style: style.wrappedValue,
                    isPreviewing: choosingStyle,
                    motionEnabled: domainType == viewModel.selectedType && !showsArrangeList
                        && router.selectedTab == .explore && !router.hasPushedSubpage
                        && !router.isSidebarOpen && editingCollectionTarget == nil,
                    type: domainType,
                    heroContext: heroContext,
                    load: viewModel.trendingLoad(for: domainType),
                    currentIndex: viewModel.heroIndex(for: domainType),
                    container: container,
                    markOrigin: viewModel.markOrigin,
                    marks: viewModel.collectionMarks,
                    onSelectIndex: { idx in
                        viewModel.setHeroIndex(idx, for: domainType)
                    },
                    onPaletteResolved: { subjectId, palette in
                        viewModel.recordResolvedPalette(palette, for: subjectId)
                    },
                    onRetry: {
                        viewModel.retryTrending(for: domainType)
                    },
                    onOpenSubject: openSubject,
                    onEditCollection: editSubjectCollection
                )
                .animation(modeSwitchAnimation, value: style.wrappedValue)
            }
        } body: {
            VStack(alignment: .leading, spacing: ExploreMetrics.sectionSpacing) {
                ExploreConsoleStripView(entries: entries) { entry in
                    handleEntryTap(entry)
                }

                if layoutLoaded {
                    LazyVStack(alignment: .leading, spacing: ExploreMetrics.sectionSpacing) {
                        ForEach(shelves, id: \.id) { shelf in
                            shelfView(shelf: shelf, domainType: domainType)
                        }
                    }
                } else {
                    pendingLayoutSkeletonSection
                }
            }
            .padding(.bottom, ExploreMetrics.pageBottomInset)
            .allowsHitTesting(!choosingStyle)
            .accessibilityHidden(choosingStyle)
        }
    }

    private var pendingLayoutSkeletonSection: some View {
        VStack(alignment: .leading, spacing: ExploreMetrics.sectionSpacing) {
            ForEach(0..<2, id: \.self) { _ in
                VStack(alignment: .leading, spacing: ExploreMetrics.shelfHeaderBottomSpacing) {
                    Capsule()
                        .fill(ChogumiColors.skeletonFill)
                        .frame(width: ChogumiControlMetrics.skeletonHeadingWidth, height: ChogumiControlMetrics.skeletonHeadingHeight)
                        .padding(.horizontal, ChogumiSpacing.md)

                    ScrollView(.horizontal) {
                        HStack(spacing: ChogumiSpacing.sm) {
                            ForEach(0..<ExploreMetrics.posterRowSkeletonCount, id: \.self) { _ in
                                VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                                    ChogumiCornerShape(radius: ChogumiRadius.md)
                                        .fill(ChogumiColors.skeletonFill)
                                        .frame(
                                            width: ExploreMetrics.posterRowCardWidth,
                                            height: ExploreMetrics.posterRowCardWidth / ExploreMetrics.posterAspectRatio
                                        )
                                    Capsule()
                                        .fill(ChogumiColors.skeletonFill)
                                        .frame(width: 82, height: 12)
                                }
                            }
                        }
                        .padding(.horizontal, ChogumiSpacing.md)
                    }
                    .scrollIndicators(.hidden)
                    .scrollDisabled(true)
                }
            }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func shelfView(shelf: ExploreShelf, domainType: SubjectType) -> some View {
        switch shelf {
        case .trending:
            EmptyView()

        case .works(_, let title, let contentKind, let style):
            ExploreWorksShelfView(
                title: title,
                contentKind: contentKind,
                style: style,
                today: viewModel.today,
                load: viewModel.workLoad(for: shelf, type: domainType),
                container: container,
                markOrigin: viewModel.markOrigin,
                marks: viewModel.collectionMarks,
                onPaletteResolved: { subjectId, palette in
                    viewModel.recordResolvedPalette(palette, for: subjectId)
                },
                onOpenAll: {
                    handleOpenAllWorkShelf(title: title, contentKind: contentKind)
                },
                onRetryShelf: {
                    viewModel.retryShelf(shelf, for: domainType)
                },
                onEnterArrange: enterArrangeMode,
                onOpenSubject: openSubject,
                onEditCollection: editSubjectCollection
            )

        case .tiles(let id, let title, let tiles, let drawing):
            ExploreTilesShelfView(
                type: domainType,
                shelfId: id,
                title: title,
                tiles: tiles,
                drawing: drawing,
                resetGeneration: viewModel.contentResetGeneration,
                container: container,
                markOrigin: viewModel.markOrigin,
                marks: viewModel.collectionMarks,
                tileWorksLoad: { tileKey in
                    viewModel.tileWorksLoad(for: domainType, shelfId: id, tileKey: tileKey)
                },
                personLogoLoad: { personId in
                    viewModel.personLogoLoad(for: domainType, personId: personId)
                },
                onTilesShown: { shown in
                    viewModel.onTilesShown(type: domainType, shelfId: id, tiles: shown, drawing: drawing)
                },
                onRetryTile: { tile in
                    viewModel.retryTileWorks(type: domainType, shelfId: id, tile: tile)
                },
                onEnterArrange: enterArrangeMode,
                onOpenTile: { tile in
                    router.openBrowseSearch(
                        initialCriteria: tile.criteria,
                        initialTitle: tile.label.displayTitle
                    )
                },
                onOpenSubject: openSubject,
                onEditCollection: editSubjectCollection
            )
        }
    }

    // MARK: - 单类零按钮整理舞台

    @ViewBuilder
    private func arrangePage(for domainType: SubjectType) -> some View {
        if viewModel.isLayoutLoaded(for: domainType) {
            let layout = viewModel.shelfLayout(for: domainType)
            let rows = ExplorePresentation.arrangeRows(
                type: domainType,
                today: viewModel.today,
                layout: layout,
                shelves: viewModel.shelves(for: domainType)
            )
            ExploreArrangeListView(
                type: domainType,
                activeCover: activeCover,
                onChooseStyle: {
                    scrollStore.scrollToTop(for: domainType)
                    choosingStyle = true
                },
                rows: rows,
                content: viewModel.content(for: domainType),
                coverQuality: container.preferences?.coverQuality ?? .default,
                removedUndo: arranger.removedUndo,
                onMove: { offsets, destination in
                    arranger.move(
                        type: domainType,
                        visibleRows: rows,
                        fromOffsets: offsets,
                        toOffset: destination
                    )
                },
                onRemove: { row in
                    arranger.remove(
                        type: domainType,
                        id: row.id,
                        title: row.title,
                        currentLayout: layout
                    )
                },
                onTapRow: { row in
                    arranger.openEditor(type: domainType, entry: row.entry, today: viewModel.today)
                },
                onUndoRemove: {
                    arranger.undoLastRemove()
                },
                onDismissUndo: {
                    arranger.dismissUndoBanner()
                }
            )
        } else {
            PageStateScrollStage(canvasColor: ChogumiColors.canvas) {
                PageStatusView(state: PageState<Never>.initializing)
            }
        }
    }

    // MARK: - 交互路由转发

    private func selectDomain(_ type: SubjectType) {
        viewModel.selectType(type)
        router.exploreSelectedType = viewModel.selectedType
        domainWheelController.syncExternalSelection(viewModel.selectedType)
        retapTracker.resetTapHistory()
        retapTracker.finishRefreshing()
    }

    private func handleActiveDomainRetap() {
        guard !arranger.isActive,
              !router.isSidebarOpen,
              editingCollectionTarget == nil,
              arranger.editor == nil,
              !arranger.isAddSheetPresented else {
            return
        }
        let activeType = viewModel.selectedType
        let action = retapTracker.resolve(isScrolledDown: scrollStore.isScrolledDown(for: activeType))
        switch action {
        case .ignore:
            return
        case .scrollToTop:
            scrollStore.scrollToTop(for: activeType, animated: true)
        case .scrollToTopAndRefresh:
            scrollStore.scrollToTop(for: activeType, animated: true)
            triggerActiveDomainRefresh()
        case .refresh:
            triggerActiveDomainRefresh()
        }
    }

    private func triggerActiveDomainRefresh() {
        retapRefreshGeneration &+= 1
        let generation = retapRefreshGeneration
        retapRefreshFeedbackTick &+= 1
        Task {
            defer {
                if retapRefreshGeneration == generation {
                    retapTracker.finishRefreshing()
                }
            }
            await viewModel.refreshCurrentType()
        }
    }

    private func enterArrangeMode() {
        domainWheelController.cancelActiveGesture(syncingTo: viewModel.selectedType)
        withAnimation(modeSwitchAnimation) {
            arranger.enter()
            router.isExploreArranging = true
        }
    }

    private func exitArrangeMode() {
        withAnimation(modeSwitchAnimation) {
            choosingStyle = false
            arranger.exit()
            router.isExploreArranging = false
        }
    }

    private func handleEntryTap(_ entry: ExploreEntry) {
        switch entry {
        case .calendar:
            router.push(.calendar, on: .explore)
        case .openFilters(let criteria):
            router.openBrowseSearch(
                initialCriteria: criteria,
                openFiltersInitially: true
            )
        case .search(let title, let criteria):
            router.openBrowseSearch(
                initialCriteria: criteria,
                initialTitle: title.displayTitle
            )
        }
    }

    private func handleOpenAllWorkShelf(title: ExploreTitle, contentKind: WorkShelfContent) {
        switch contentKind {
        case .todayOnAir:
            router.push(.calendar, on: .explore)
        case .search(let criteria):
            router.openBrowseSearch(
                initialCriteria: criteria,
                initialTitle: title.displayTitle
            )
        }
    }

    private func openSubject(_ subjectId: Int) {
        router.openSubject(id: subjectId, fromRootOf: .explore)
    }

    private func editSubjectCollection(_ subject: SubjectBo) {
        editingCollectionTarget = CollectionEditTarget(
            id: subject.id,
            fallbackSubject: subject
        )
    }
}

// MARK: - Previews

#if DEBUG
#Preview("Explore - Browse Light") {
    let container = AppContainer()
    let router = AppRouter(initialTab: .explore, isAuthenticated: true)
    NavigationStack {
        ExploreScreen(
            previewModel: .makePreview(container: container, selectedType: .anime),
            arranging: false,
            container: container,
            router: router
        )
    }
    .chogumiShellEnvironment(container: container, router: router)
    .preferredColorScheme(.light)
}

#Preview("Explore - Browse Dark") {
    let container = AppContainer()
    let router = AppRouter(initialTab: .explore, isAuthenticated: true)
    NavigationStack {
        ExploreScreen(
            previewModel: .makePreview(container: container, selectedType: .anime),
            arranging: false,
            container: container,
            router: router
        )
    }
    .chogumiShellEnvironment(container: container, router: router)
    .preferredColorScheme(.dark)
}

#Preview("Explore - Arrange Mode") {
    let container = AppContainer()
    let router = AppRouter(initialTab: .explore, isAuthenticated: true)
    NavigationStack {
        ExploreScreen(
            previewModel: .makePreview(container: container, selectedType: .anime),
            arranging: true,
            container: container,
            router: router
        )
    }
    .chogumiShellEnvironment(container: container, router: router)
}
#endif
