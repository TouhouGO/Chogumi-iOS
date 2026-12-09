import ChogumiModel
import ChogumiUI
import SwiftUI

private enum ShellNoticeMetrics {
    /// 浮动原生底栏上方预留的失败横幅避让高度（覆盖底栏高度与至少 12pt 呼吸间距）。
    static let floatingTabBarBottomInset: CGFloat = 86
    /// 底部拇指搜索坞（48pt 控件与安全留白）上方预留的失败横幅避让高度。
    static let searchDockBottomInset: CGFloat = 76
}

private enum ShellOverlayMetrics {
    /// 全站搜索浮层展开时底层主壳最大散焦模糊半径（pt）。
    static let defocusMaxBlurRadius: CGFloat = 14
    /// 全站搜索浮层展开时底层主壳保持 1:1 零缩放，杜绝边缘内缩与关闭后回弹闪跳。
    static let defocusTargetScale: CGFloat = 1.0
    /// 全站搜索浮层展开时底层主壳画布压暗不透明度上限。
    static let defocusMaxDimOpacity: Double = 0.18
}

/// 主壳层总协调视图：装配双层侧滑容器、原生底栏控制器与顶层拇指搜索浮层，
/// 并保持 `AppRouter` 与 `AppContainer` 之间的单源响应同步。
struct MainShellView<SearchContent: View>: View {
    let container: AppContainer
    let router: AppRouter
    private let registry: AppDestinationRegistry
    private let searchContent: (SearchLaunchContext, Binding<String>) -> SearchContent

    @State private var searchSwipeDismissProgress: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        container: AppContainer,
        router: AppRouter,
        registry: AppDestinationRegistry = AppDestinationRegistry(),
        @ViewBuilder searchContent: @escaping (SearchLaunchContext, Binding<String>) -> SearchContent
    ) {
        self.container = container
        self.router = router
        self.registry = registry
        self.searchContent = searchContent
    }

    private var isProgressInlineSearchActive: Bool {
        router.isProgressSearchActive && router.selectedTab == .progress && !router.hasPushedSubpage
    }

    private var isExploreArrangingActive: Bool {
        router.isExploreArranging && router.selectedTab == .explore && !router.hasPushedSubpage
    }

    private var noticeBottomInset: CGFloat {
        if router.activeSearchContext != nil {
            return ShellNoticeMetrics.searchDockBottomInset
        }
        if router.hasPushedSubpage || isExploreArrangingActive {
            return ChogumiControlMetrics.noticeDefaultBottomInset
        }
        if isProgressInlineSearchActive {
            return ShellNoticeMetrics.searchDockBottomInset
        }
        return ShellNoticeMetrics.floatingTabBarBottomInset
    }

    private var effectiveSearchDefocusProgress: Double {
        guard router.activeSearchContext != nil else { return 0 }
        return max(0, min(1, 1 - searchSwipeDismissProgress))
    }

    private var isInteractivelySwipingSearchOverlay: Bool {
        router.activeSearchContext != nil && searchSwipeDismissProgress > 0
    }

    private var activeUpdateSheetStage: AppUpdateSheetStage? {
        guard !container.isLoginPresentationRequested,
              router.activeCareerStoryContext == nil else {
            return nil
        }
        return AppUpdateSheetStage.resolveStage(
            activeOffer: container.appUpdates.activeOffer,
            downloadState: container.appUpdates.downloadState
        )
    }

    private var appUpdateSheetBinding: Binding<Bool> {
        Binding(
            get: { activeUpdateSheetStage != nil },
            set: { isPresented in
                guard !isPresented,
                      !container.isLoginPresentationRequested,
                      router.activeCareerStoryContext == nil else {
                    return
                }
                switch container.appUpdates.downloadState {
                case .idle:
                    container.appUpdates.dismissOffer()
                case .downloading:
                    break
                case .ready, .failed:
                    container.appUpdates.closeDownload()
                }
            }
        )
    }

    var body: some View {
        @Bindable var bindableRouter = router

        ZStack {
            NativeSidebarContainer(
                isOpen: $bindableRouter.isSidebarOpen,
                isSwipeEnabled: !router.hasPushedSubpage
                    && router.activeSearchContext == nil
                    && !isProgressInlineSearchActive
                    && !isExploreArrangingActive,
                preferredColorScheme: container.preferredColorScheme,
                onSettleCancelledPushDrag: {
                    router.settleActiveDismissingPathIfNeeded()
                }
            ) {
                PersonalSidebarView(container: container, router: router)
                    .chogumiShellEnvironment(container: container, router: router)
            } main: {
                let communityEnabled = container.isCommunityEnabled
                NativeTabBarControllerRepresentable(
                    container: container,
                    router: router,
                    registry: registry,
                    selectedTab: router.selectedTab,
                    communityEnabled: communityEnabled,
                    detachedAction: router.detachedAction(communityEnabled: communityEnabled),
                    shouldHideTabBar: router.hasPushedSubpage
                        || isProgressInlineSearchActive
                        || isExploreArrangingActive,
                    isProgressInlineSearchActive: isProgressInlineSearchActive,
                    preferredColorScheme: container.preferredColorScheme,
                    themePalette: container.themePalette
                )
                .ignoresSafeArea()
            }
            .ignoresSafeArea()
            .progressiveDefocus(
                progress: effectiveSearchDefocusProgress,
                maxBlurRadius: reduceMotion ? 0 : ShellOverlayMetrics.defocusMaxBlurRadius,
                targetScale: ShellOverlayMetrics.defocusTargetScale,
                maxDimOpacity: ShellOverlayMetrics.defocusMaxDimOpacity,
                animatesChanges: !isInteractivelySwipingSearchOverlay
            )
            .ignoresSafeArea()
            .allowsHitTesting(router.activeSearchContext == nil)
            .accessibilityHidden(router.activeSearchContext != nil)

            if let searchContext = router.activeSearchContext {
                SearchOverlayShellView(
                    context: searchContext,
                    onDismiss: {
                        router.dismissSearch(matchingContextID: searchContext.id)
                    },
                    onSwipeDismissProgressChanged: { progress in
                        searchSwipeDismissProgress = progress
                    },
                    content: searchContent
                )
                .id(searchContext.id)
                .accessibilityAddTraits(.isModal)
                .transition(searchOverlayTransition)
                .zIndex(1)
            }
        }
        .background {
            ChogumiColors.canvas
                .ignoresSafeArea()
        }
        .chogumiNoticeBottomInset(noticeBottomInset)
        .animation(
            searchOverlayAnimation,
            value: router.activeSearchContext?.id
        )
        .chogumiShellEnvironment(container: container, router: router)
        .sheet(isPresented: appUpdateSheetBinding) {
            if let stage = activeUpdateSheetStage {
                AppUpdateSheet(
                    stage: stage,
                    installedVersion: container.appVersion,
                    appIcon: container.currentAppIcon,
                    onDownload: { release in
                        container.appUpdates.startDownload(release)
                    },
                    onStopPrompting: {
                        container.appUpdates.stopCheckingUpdates()
                    },
                    onIgnore: { release in
                        container.appUpdates.ignoreOffer(release)
                    },
                    onDismissOffer: {
                        container.appUpdates.dismissOffer()
                    },
                    onCloseDownload: {
                        container.appUpdates.closeDownload()
                    }
                )
                .presentationDetents([.fraction(UpdateSheetLayoutMetrics.sheetDetentFraction), .large])
                .presentationDragIndicator(stage.isInteractiveDismissDisabled ? .hidden : .visible)
                .presentationCornerRadius(ChogumiRadius.xl)
                .chogumiShellEnvironment(container: container, router: router)
                .preferredColorScheme(container.preferredColorScheme)
            }
        }
        .preferredColorScheme(container.preferredColorScheme)
        .onChange(of: container.preferences?.exploreSearchAll, initial: true) { _, exploreSearchAll in
            router.exploreSearchAll = exploreSearchAll ?? false
        }
        .onChange(of: container.isLoginPresentationRequested) { _, isRequested in
            if isRequested {
                router.dismissCareerStory()
            }
        }
        .onChange(of: router.activeSearchContext?.id) { _, _ in
            searchSwipeDismissProgress = 0
        }
        .onChange(of: router.isSidebarOpen) { wasOpen, isOpen in
            if !wasOpen && isOpen {
                container.refreshUnreadCountsIfEligible()
            }
        }
    }

    private var searchOverlayAnimation: Animation? {
        let spec = router.overlayTransitionSpec(reducedMotion: reduceMotion)
        switch spec.behavior {
        case .reducedCrossFade, .instant:
            return spec.resolvedAnimation
        case .systemDefault, .zoom, .heroOverlayZoom:
            return ChogumiMotion.resolved(
                router.activeSearchContext == nil ? ChogumiMotion.exit : ChogumiMotion.enter,
                reducedMotion: reduceMotion
            )
        }
    }

    private var searchOverlayTransition: AnyTransition {
        ChogumiTransitionPolicy.inPlaceFadeTransition
    }
}

extension View {
    /// 统一为跨 UIKit `UIHostingController` 桥接的子树注入 `ChogumiUI` 运行时依赖与路由环境。
    func chogumiShellEnvironment(container: AppContainer, router: AppRouter) -> some View {
        self
            .environment(container)
            .environment(\.chogumiImageProvider, container.imageDataProvider)
            .environment(\.chogumiMediaURLResolver, container.mediaURLResolver)
            .environment(\.chogumiAppTime, container.appTime)
            .environment(\.chogumiFailureNotices, container.failureNotices)
            .environment(\.chogumiLoginGate, container.makeLoginGate())
            .environment(\.chogumiBBCodeMaskStore, container.bbCodeMaskStore)
            .environment(\.chogumiBBCodeImageAspectCache, container.bbCodeImageAspectCache)
            .environment(\.chogumiRouter, router)
            .environment(\.chogumiRouteHandler, router.makeInAppRouteHandler())
            .environment(\.chogumiImageViewer, container.makeImageViewerHandler())
            .tint(ChogumiColors.accent)
            .environment(\.chogumiThemePalette, container.themePalette)
    }
}

extension MainShellView where SearchContent == SearchScreen {
    init(
        container: AppContainer,
        router: AppRouter,
        registry: AppDestinationRegistry = AppDestinationRegistry()
    ) {
        self.init(container: container, router: router, registry: registry) { context, query in
            SearchScreen(
                context: context,
                query: query,
                container: container,
                router: router
            )
        }
    }
}
