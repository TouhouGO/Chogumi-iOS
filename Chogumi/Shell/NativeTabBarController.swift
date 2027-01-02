import ChogumiUI
import SwiftUI
import UIKit

/// 原生 UIKit `UITabBarController` 桥接：
/// - 由 `AppTab.descriptors` 与 `router.availableTabs(communityEnabled:)` 数据驱动生成底栏标签；
/// - 按 `AppTabDetachedAction` 在底栏右侧原生挂载单一常驻分离浮钮（`探索`/`进度` 呈现搜索，`圈子` 原地切换为 `square.and.pencil` 撰写，iOS 27+ 结构变更经 `performBatchUpdates` 原子合批）；
/// - 推入子页或打开搜索时调用 `setTabBarHidden(_:animated:)` 平滑收起底栏；
/// - 同步 `overrideUserInterfaceStyle`（跟随系统严格设为 `.unspecified`）。
struct NativeTabBarControllerRepresentable: UIViewControllerRepresentable {
    let container: AppContainer
    let router: AppRouter
    let registry: AppDestinationRegistry
    let selectedTab: AppTab
    let communityEnabled: Bool
    let detachedAction: AppTabDetachedAction
    let shouldHideTabBar: Bool
    var isProgressInlineSearchActive: Bool = false
    let preferredColorScheme: ColorScheme?
    let themePalette: ChogumiThemePalette

    func makeCoordinator() -> Coordinator {
        Coordinator(container: container, router: router, registry: registry)
    }

    func makeUIViewController(context: Context) -> UITabBarController {
        let controller = UITabBarController()
        controller.delegate = context.coordinator
        controller.tabBarMinimizeBehavior = .onScrollDown
        controller.overrideUserInterfaceStyle = Self.uiUserInterfaceStyle(for: preferredColorScheme)
        let accentTint = ChogumiColors.uiAccent(in: themePalette)
        controller.view.tintColor = accentTint
        controller.tabBar.tintColor = accentTint
        context.coordinator.syncTabs(
            on: controller,
            windowWidth: context.environment.horizontalSizeClass,
            selectedTab: selectedTab,
            communityEnabled: communityEnabled,
            detachedAction: detachedAction,
            shouldHideTabBar: shouldHideTabBar,
            isProgressInlineSearchActive: isProgressInlineSearchActive,
            animated: false
        )
        return controller
    }

    func updateUIViewController(_ uiViewController: UITabBarController, context: Context) {
        let coordinator = context.coordinator
        coordinator.container = container
        coordinator.router = router
        coordinator.registry = registry

        uiViewController.overrideUserInterfaceStyle = Self.uiUserInterfaceStyle(
            for: preferredColorScheme
        )
        let accentTint = ChogumiColors.uiAccent(in: themePalette)
        uiViewController.view.tintColor = accentTint
        uiViewController.tabBar.tintColor = accentTint
        coordinator.syncTabs(
            on: uiViewController,
            windowWidth: context.environment.horizontalSizeClass,
            selectedTab: selectedTab,
            communityEnabled: communityEnabled,
            detachedAction: detachedAction,
            shouldHideTabBar: shouldHideTabBar,
            isProgressInlineSearchActive: isProgressInlineSearchActive,
            animated: true
        )
    }

    private static func uiUserInterfaceStyle(for scheme: ColorScheme?) -> UIUserInterfaceStyle {
        switch scheme {
        case nil: .unspecified
        case .light: .light
        case .dark: .dark
        @unknown default: .unspecified
        }
    }

    @MainActor
    final class Coordinator: NSObject, UITabBarControllerDelegate {
        private struct RootDependencyKey: Equatable {
            let containerId: ObjectIdentifier
            let routerId: ObjectIdentifier
            let customRegistryId: UUID?
        }

        var container: AppContainer
        var router: AppRouter
        var registry: AppDestinationRegistry

        private static let detachedActionTabIdentifier = "chogumi.tab.detachedAction"

        private var tabControllers: [AppTab: UIHostingController<TabStackHostView>] = [:]
        private var tabRootDependencyKeys: [AppTab: RootDependencyKey] = [:]
        private var uiTabs: [AppTab: UITab] = [:]
        private let rootTabBarInsetModel = RootTabBarInsetModel()
        private lazy var detachedActionTab: UITab = {
            if #available(iOS 27.0, *) {
                return UITab(
                    title: "搜索",
                    image: UIImage(systemName: "magnifyingglass"),
                    identifier: Self.detachedActionTabIdentifier
                ) { _ in
                    UIViewController()
                }
            } else {
                let tab = UISearchTab { _ in
                    UIViewController()
                }
                tab.title = "搜索"
                tab.image = UIImage(systemName: "magnifyingglass")
                tab.automaticallyActivatesSearch = true
                return tab
            }
        }()

        private var lastTabIds: [AppTab] = []
        private var lastSelectedTab: AppTab?
        private var lastHasDetachedTab: Bool?
        private var lastDetachedAction: AppTabDetachedAction?
        private var lastTabBarHidden: Bool?
        private var lastProgressInlineSearchActive = false
        private var tabBarHiddenGeneration: UInt64 = 0
        private var pendingTabBarHiddenTask: Task<Void, Never>?
        private var isSyncingFromSwiftUI = false
        private weak var boundDismissingProviderRouter: AppRouter?

        init(container: AppContainer, router: AppRouter, registry: AppDestinationRegistry) {
            self.container = container
            self.router = router
            self.registry = registry
            super.init()
            bindDismissingTargetDepthProviderIfNeeded()
        }

        isolated deinit {
            pendingTabBarHiddenTask?.cancel()
        }

        private func bindDismissingTargetDepthProviderIfNeeded() {
            guard boundDismissingProviderRouter !== router else { return }
            boundDismissingProviderRouter?.activeDismissingTargetDepthProvider = nil
            boundDismissingProviderRouter = router
            router.activeDismissingTargetDepthProvider = { [weak self] tab in
                guard let self,
                      let host = self.tabControllers[tab] else {
                    return nil
                }
                return ChogumiNavigationTransitionInspector
                    .activeDismissingTransition(in: host)?
                    .targetStackIndex
            }
        }

        private var currentRootDependencyKey: RootDependencyKey {
            RootDependencyKey(
                containerId: ObjectIdentifier(container),
                routerId: ObjectIdentifier(router),
                customRegistryId: registry.customIdentity
            )
        }

        func syncTabs(
            on controller: UITabBarController,
            windowWidth: UserInterfaceSizeClass?,
            selectedTab: AppTab,
            communityEnabled: Bool,
            detachedAction: AppTabDetachedAction,
            shouldHideTabBar: Bool,
            isProgressInlineSearchActive: Bool,
            animated: Bool
        ) {
            bindDismissingTargetDepthProviderIfNeeded()
            isSyncingFromSwiftUI = true
            defer { isSyncingFromSwiftUI = false }

            let widths = ChogumiTabWidthOverrides(
                isPad: controller.traitCollection.userInterfaceIdiom == .pad,
                windowWidth: windowWidth
            )
            if widths.tabBar != nil {
                controller.traitOverrides.horizontalSizeClass = UIUserInterfaceSizeClass(widths.tabBar)
            }

            let descriptors = router.availableTabs(communityEnabled: communityEnabled)
            let desiredTabIds = descriptors.map(\.id)
            let dependencyKey = currentRootDependencyKey

            // 仅在依赖对象或自定义注册表身份真正变化时才刷新 `host.rootView`，
            // 避免推入二级页切换 `shouldHideTabBar` 时在导航转场中途强行重建全部 `NavigationStack` 宿主。
            for tabId in desiredTabIds {
                if let host = tabControllers[tabId],
                   tabRootDependencyKeys[tabId] != dependencyKey {
                    host.rootView = TabStackHostView(
                        tab: tabId,
                        container: container,
                        router: router,
                        registry: registry,
                        tabBarInsetModel: rootTabBarInsetModel
                    )
                    tabRootDependencyKeys[tabId] = dependencyKey
                }
            }

            let needsDetachedTab = detachedAction != .none
            switch ChogumiDetachedTabSyncPolicy.resolveUpdate(
                previousTabIds: lastTabIds,
                desiredTabIds: desiredTabIds,
                previousHasDetachedTab: lastHasDetachedTab,
                desiredHasDetachedTab: needsDetachedTab,
                previousAction: lastDetachedAction,
                desiredAction: detachedAction,
                animated: animated
            ) {
            case .noChange:
                break

            case .updateDetachedAppearanceInPlace:
                if #available(iOS 27.0, *) {
                    controller.performBatchUpdates {
                        applyDetachedActionAppearance(detachedAction)
                    }
                } else {
                    applyDetachedActionAppearance(detachedAction)
                }
                lastDetachedAction = detachedAction

            case .rebuildTabs(let shouldAnimate):
                if needsDetachedTab {
                    applyDetachedActionAppearance(detachedAction)
                }
                var builtTabs = descriptors.map { descriptor in
                    tabInstance(for: descriptor)
                }
                if needsDetachedTab {
                    builtTabs.append(detachedActionTab)
                }
                if #available(iOS 27.0, *) {
                    let prominentId = needsDetachedTab ? detachedActionTab.identifier : nil
                    controller.performBatchUpdates {
                        controller.setTabs(builtTabs, animated: shouldAnimate)
                        controller.setProminentTabIdentifier(prominentId, animated: shouldAnimate)
                    }
                } else {
                    controller.setTabs(builtTabs, animated: shouldAnimate)
                }
                lastTabIds = desiredTabIds
                lastHasDetachedTab = needsDetachedTab
                lastDetachedAction = detachedAction
            }

            // 建好新标签后同步全部宿主，避免分屏后切回旧标签仍使用上一次的宽度。
            if widths.content != nil {
                for host in tabControllers.values {
                    host.traitOverrides.horizontalSizeClass = UIUserInterfaceSizeClass(widths.content)
                }
            }

            if lastSelectedTab != selectedTab || controller.selectedTab?.identifier != selectedTab.rawValue,
               let targetTab = controller.tab(forIdentifier: selectedTab.rawValue) {
                if controller.selectedTab !== targetTab {
                    controller.selectedTab = targetTab
                }
                lastSelectedTab = selectedTab
            }

            let isInlineSearchHandoff = (lastProgressInlineSearchActive != isProgressInlineSearchActive)
                && !router.hasPushedSubpage
            lastProgressInlineSearchActive = isProgressInlineSearchActive
            sampleRestingTabBarSafeAreaIfVisible(on: controller)

            if lastTabBarHidden != shouldHideTabBar {
                let shouldAnimate = lastTabBarHidden != nil && animated && !isInlineSearchHandoff
                lastTabBarHidden = shouldHideTabBar
                tabBarHiddenGeneration &+= 1
                let generation = tabBarHiddenGeneration
                pendingTabBarHiddenTask?.cancel()
                pendingTabBarHiddenTask = nil

                if shouldAnimate {
                    // 严禁在 SwiftUI `updateUIViewController` 同一渲染周期内同步调用 `setTabBarHidden(_:animated: true)`：
                    // 1) 压栈隐藏底栏（`shouldHideTabBar == true`）时，同帧动画块会把新压入的 `UIHostingController` 从 `.zero` 卷入高度动画；
                    // 2) 退栈恢复底栏（`shouldHideTabBar == false`）时，若 `UINavigationController` 的 `.zoom` 缩放归位转场仍在运行，
                    //    并发执行 `setTabBarHidden(false, animated: true)` 会触发布局与安全区动画并打断 `_UIZoomTransition` 门户对 `UIScrollView`
                    //    源卡片的 `CAMatchMoveAnimation` 追踪，导致用户返回后立刻上下滑动列表时封面悬停脱槽错位。
                    // 因此统一延后至下一 MainActor 轮次；且当恢复显示底栏时若导航转场尚未结束，严格等待 `transitionCoordinator` 收尾后再恢复底栏。
                    pendingTabBarHiddenTask = Task { @MainActor [weak self, weak controller] in
                        guard !Task.isCancelled,
                              let self,
                              let controller,
                              self.tabBarHiddenGeneration == generation,
                              self.lastTabBarHidden == shouldHideTabBar else {
                            return
                        }
                        self.pendingTabBarHiddenTask = nil
                        if shouldHideTabBar {
                            self.sampleRestingTabBarSafeAreaIfVisible(on: controller)
                            if controller.isTabBarHidden != true {
                                controller.setTabBarHidden(true, animated: true)
                            }
                            self.rootTabBarInsetModel.setTabBarHidden(true)
                        } else {
                            self.applyTabBarRevealAfterNavigationTransitionIfNeeded(
                                on: controller,
                                generation: generation,
                                animated: true
                            )
                        }
                    }
                } else if !shouldHideTabBar,
                          ChogumiNavigationTransitionInspector.activeTransitionCoordinator(in: controller) != nil {
                    applyTabBarRevealAfterNavigationTransitionIfNeeded(
                        on: controller,
                        generation: generation,
                        animated: false
                    )
                } else if controller.isTabBarHidden != shouldHideTabBar {
                    if shouldHideTabBar {
                        sampleRestingTabBarSafeAreaIfVisible(on: controller)
                    }
                    controller.setTabBarHidden(shouldHideTabBar, animated: false)
                    rootTabBarInsetModel.setTabBarHidden(shouldHideTabBar)
                } else {
                    rootTabBarInsetModel.setTabBarHidden(controller.isTabBarHidden)
                }
            }
        }

        private func sampleRestingTabBarSafeAreaIfVisible(on controller: UITabBarController) {
            let windowSafeBottom = controller.viewIfLoaded?.window?.safeAreaInsets.bottom ?? 0
            rootTabBarInsetModel.updateDeviceBottomSafeArea(windowSafeBottom)
            guard !controller.isTabBarHidden,
                  !router.hasPushedSubpage,
                  let selectedView = controller.selectedViewController?.viewIfLoaded else {
                return
            }
            let tabReplacesInPlace = (router.selectedTab == .progress && router.isProgressSearchActive)
                || (router.selectedTab == .explore && router.isExploreArranging)
            rootTabBarInsetModel.recordObservedSafeArea(
                observedBottomSafeArea: selectedView.safeAreaInsets.bottom,
                deviceBottomSafeArea: windowSafeBottom,
                viewportHeight: controller.view.bounds.height,
                dynamicTypeSize: DynamicTypeSize(controller.traitCollection.preferredContentSizeCategory) ?? .large,
                hasPushedSubpage: false,
                tabReplacesTabBarInPlace: tabReplacesInPlace
            )
        }

        private func applyTabBarRevealAfterNavigationTransitionIfNeeded(
            on controller: UITabBarController?,
            generation: UInt64,
            animated: Bool
        ) {
            guard let controller,
                  tabBarHiddenGeneration == generation,
                  lastTabBarHidden == false else {
                return
            }
            if let tc = ChogumiNavigationTransitionInspector.activeTransitionCoordinator(in: controller) {
                let scheduled = tc.animate(alongsideTransition: nil) { [weak self, weak controller] _ in
                    MainActor.assumeIsolated {
                        self?.applyTabBarRevealAfterNavigationTransitionIfNeeded(
                            on: controller,
                            generation: generation,
                            animated: animated
                        )
                    }
                }
                if scheduled {
                    return
                }
            }
            if controller.isTabBarHidden {
                controller.setTabBarHidden(false, animated: animated)
            }
            rootTabBarInsetModel.setTabBarHidden(false)
            sampleRestingTabBarSafeAreaIfVisible(on: controller)
        }

        private func tabInstance(for descriptor: AppTabDescriptor) -> UITab {
            let tabId = descriptor.id
            if let existing = uiTabs[tabId] {
                existing.title = descriptor.title
                return existing
            }
            let host = hostingController(for: tabId)
            let tab = UITab(
                title: descriptor.title,
                image: UIImage(systemName: descriptor.systemImage),
                identifier: tabId.rawValue
            ) { _ in
                host
            }
            if #available(iOS 26.1, *) {
                tab.selectedImage = UIImage(systemName: "\(descriptor.systemImage).fill")
                    ?? UIImage(systemName: descriptor.systemImage)
            }
            uiTabs[tabId] = tab
            return tab
        }

        private func hostingController(for tab: AppTab) -> UIHostingController<TabStackHostView> {
            if let existing = tabControllers[tab] {
                return existing
            }
            let host = UIHostingController(
                rootView: TabStackHostView(
                    tab: tab,
                    container: container,
                    router: router,
                    registry: registry,
                    tabBarInsetModel: rootTabBarInsetModel
                )
            )
            host.view.backgroundColor = ChogumiColors.uiCanvas
            tabControllers[tab] = host
            tabRootDependencyKeys[tab] = currentRootDependencyKey
            return host
        }

        private func applyDetachedActionAppearance(_ action: AppTabDetachedAction) {
            switch action {
            case .search:
                detachedActionTab.title = "搜索"
                detachedActionTab.image = UIImage(systemName: "magnifyingglass")
            case .circleCompose:
                detachedActionTab.title = "撰写"
                detachedActionTab.image = UIImage(systemName: "square.and.pencil")
            case .none:
                break
            }
        }

        // MARK: - UITabBarControllerDelegate

        func tabBarController(_ tabBarController: UITabBarController, shouldSelectTab tab: UITab) -> Bool {
            if tab.identifier == Self.detachedActionTabIdentifier
                || tab is UISearchTab
                || (lastHasDetachedTab == true && tab === detachedActionTab) {
                let activeAction = lastDetachedAction
                    ?? router.detachedAction(communityEnabled: container.isCommunityEnabled)
                switch activeAction {
                case .circleCompose:
                    router.requestCircleCompose()
                case .search:
                    if router.selectedTab == .progress && !router.hasPushedSubpage {
                        pendingTabBarHiddenTask?.cancel()
                        pendingTabBarHiddenTask = nil
                        tabBarHiddenGeneration &+= 1
                        lastTabBarHidden = true
                        lastProgressInlineSearchActive = true
                        if !tabBarController.isTabBarHidden {
                            tabBarController.setTabBarHidden(true, animated: false)
                        }
                        rootTabBarInsetModel.setTabBarHidden(true)
                    }
                    router.openContextualSearch()
                case .none:
                    break
                }
                return false
            }
            return true
        }

        func tabBarController(
            _ tabBarController: UITabBarController,
            didSelectTab selectedTab: UITab,
            previousTab: UITab?
        ) {
            guard !isSyncingFromSwiftUI else { return }
            guard let appTab = AppTab(rawValue: selectedTab.identifier) else { return }
            if previousTab?.identifier == selectedTab.identifier {
                if !router.path(for: appTab).isEmpty || router.activeCareerStoryContext != nil {
                    router.popToRoot(tab: appTab)
                } else {
                    router.requestRootTabRetap(for: appTab)
                }
            } else {
                router.selectTab(appTab)
            }
        }
    }
}

/// 共享 `UITabBarController` 显隐与静息底部安全区状态模型：
/// 跨四个顶层标签同步记录底栏可见态的底部安全区基线，使推入/退栈二级页期间根视图零跳变。
@Observable
@MainActor
private final class RootTabBarInsetModel {
    private(set) var baseline = ChogumiRootTabBarSafeAreaBaseline()
    private(set) var deviceBottomSafeArea: CGFloat = 0
    private(set) var isTabBarHidden = false

    func setTabBarHidden(_ hidden: Bool) {
        guard isTabBarHidden != hidden else { return }
        var transaction = Transaction()
        transaction.animation = nil
        withTransaction(transaction) {
            isTabBarHidden = hidden
        }
    }

    func updateDeviceBottomSafeArea(_ value: CGFloat) {
        let clamped = value.isFinite ? max(0, value) : 0
        if abs(clamped - deviceBottomSafeArea) > 0.5 {
            var transaction = Transaction()
            transaction.animation = nil
            withTransaction(transaction) {
                deviceBottomSafeArea = clamped
            }
        }
    }

    func recordObservedSafeArea(
        observedBottomSafeArea: CGFloat,
        deviceBottomSafeArea: CGFloat? = nil,
        viewportHeight: CGFloat,
        dynamicTypeSize: DynamicTypeSize,
        hasPushedSubpage: Bool,
        tabReplacesTabBarInPlace: Bool
    ) {
        let resolvedDeviceBottom = deviceBottomSafeArea ?? self.deviceBottomSafeArea
        if let deviceBottomSafeArea {
            updateDeviceBottomSafeArea(deviceBottomSafeArea)
        }
        let next = ChogumiRootTabBarSafeAreaPolicy.updatedBaseline(
            current: baseline,
            observedBottomSafeArea: observedBottomSafeArea,
            deviceBottomSafeArea: resolvedDeviceBottom,
            viewportHeight: viewportHeight,
            dynamicTypeSize: dynamicTypeSize,
            isTabBarHidden: isTabBarHidden,
            hasPushedSubpage: hasPushedSubpage,
            tabReplacesTabBarInPlace: tabReplacesTabBarInPlace
        )
        if next != baseline {
            var transaction = Transaction()
            transaction.animation = nil
            withTransaction(transaction) {
                baseline = next
            }
        }
    }
}

private nonisolated struct RootTabSafeAreaProbeSnapshot: Equatable {
    let bottomSafeArea: CGFloat
    let viewportHeight: CGFloat
}

/// 仅包裹顶层标签 `registry.rootView` 的底部安全区稳定修饰器：
/// - 外层 `.onGeometryChange` 读取 `UIHostingController` 传入的真实安全区（不受内层 `.safeAreaPadding` 污染）；
/// - 当推入二级页隐藏 `UITabBar` 或退栈收尾期尚未恢复 `UITabBar` 时，经 `ChogumiRootTabBarSafeAreaPolicy` 精确补足差值，
///   使根页 `PageStateScrollStage` 居中提示与滚动底距全程纹丝不动，同时不向推入二级页施加任何多余留白。
private struct RootTabBarSafeAreaStabilizer: ViewModifier {
    let tab: AppTab
    let router: AppRouter
    let insetModel: RootTabBarInsetModel

    @State private var observedBottomSafeArea: CGFloat?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var hasPushedSubpage: Bool {
        !router.path(for: tab).isEmpty
    }

    private var tabReplacesTabBarInPlace: Bool {
        switch tab {
        case .progress:
            router.isProgressSearchActive
        case .explore:
            router.isExploreArranging
        case .today, .circle:
            false
        }
    }

    private var effectiveObservedBottomSafeArea: CGFloat {
        if let observedBottomSafeArea {
            return observedBottomSafeArea
        }
        return insetModel.isTabBarHidden
            ? insetModel.deviceBottomSafeArea
            : insetModel.baseline.restingBottomSafeArea
    }

    private var bottomCompensation: CGFloat {
        ChogumiRootTabBarSafeAreaPolicy.compensation(
            restingBottomSafeArea: insetModel.baseline.restingBottomSafeArea,
            observedBottomSafeArea: effectiveObservedBottomSafeArea,
            isTabBarHidden: insetModel.isTabBarHidden,
            hasPushedSubpage: hasPushedSubpage,
            tabReplacesTabBarInPlace: tabReplacesTabBarInPlace
        )
    }

    func body(content: Content) -> some View {
        content
            .safeAreaPadding(.bottom, bottomCompensation)
            .onGeometryChange(for: RootTabSafeAreaProbeSnapshot.self) { proxy in
                RootTabSafeAreaProbeSnapshot(
                    bottomSafeArea: proxy.safeAreaInsets.bottom,
                    viewportHeight: proxy.size.height + proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom
                )
            } action: { snapshot in
                var transaction = Transaction()
                transaction.animation = nil
                withTransaction(transaction) {
                    observedBottomSafeArea = snapshot.bottomSafeArea
                }
                insetModel.recordObservedSafeArea(
                    observedBottomSafeArea: snapshot.bottomSafeArea,
                    viewportHeight: snapshot.viewportHeight,
                    dynamicTypeSize: dynamicTypeSize,
                    hasPushedSubpage: hasPushedSubpage,
                    tabReplacesTabBarInPlace: tabReplacesTabBarInPlace
                )
            }
    }
}

/// 每个顶层标签各自独立的 `NavigationStack`，绑定到 `AppRouter` 对应的分标签返回栈与专属卡片缩放命名空间。
private struct TabStackHostView: View {
    let tab: AppTab
    let container: AppContainer
    let router: AppRouter
    let registry: AppDestinationRegistry
    let tabBarInsetModel: RootTabBarInsetModel

    @Namespace private var tabZoomNamespace

    var body: some View {
        NavigationStack(path: router.pathBinding(for: tab)) {
            registry.rootView(for: tab, container: container, router: router)
                .modifier(
                    RootTabBarSafeAreaStabilizer(
                        tab: tab,
                        router: router,
                        insetModel: tabBarInsetModel
                    )
                )
                .navigationDestination(for: AppRouteDestination.self) { destination in
                    registry.destinationView(
                        for: destination,
                        on: tab,
                        container: container,
                        router: router
                    )
                }
        }
        .environment(\.chogumiTabZoomNamespace, tabZoomNamespace)
        .onAppear {
            router.registerTabZoomNamespace(tabZoomNamespace, for: tab)
        }
        .onChange(of: router.selectedTab) { _, newTab in
            if newTab == tab {
                router.registerTabZoomNamespace(tabZoomNamespace, for: tab)
            }
        }
        .chogumiShellEnvironment(container: container, router: router)
    }
}
