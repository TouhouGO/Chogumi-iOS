import ChogumiUI
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// 双层侧滑容器的 SwiftUI 桥接视图：底层固定放置个人面板，前景主卡跟手右移并呈现连续圆角与双层阴影。
struct NativeSidebarContainer<SidebarContent: View, MainContent: View>: UIViewControllerRepresentable {
    @Binding var isOpen: Bool
    let isSwipeEnabled: Bool
    let preferredColorScheme: ColorScheme?
    private let onSettleCancelledPushDrag: (@MainActor () -> Void)?
    private let sidebarContent: () -> SidebarContent
    private let mainContent: () -> MainContent

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        isOpen: Binding<Bool>,
        isSwipeEnabled: Bool,
        preferredColorScheme: ColorScheme?,
        onSettleCancelledPushDrag: (@MainActor () -> Void)? = nil,
        @ViewBuilder sidebar: @escaping () -> SidebarContent,
        @ViewBuilder main: @escaping () -> MainContent
    ) {
        self._isOpen = isOpen
        self.isSwipeEnabled = isSwipeEnabled
        self.preferredColorScheme = preferredColorScheme
        self.onSettleCancelledPushDrag = onSettleCancelledPushDrag
        self.sidebarContent = sidebar
        self.mainContent = main
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(isOpen: $isOpen)
    }

    func makeUIViewController(context: Context) -> SidebarContainerViewController {
        let sidebarHost = UIHostingController(rootView: sidebarContent())
        sidebarHost.view.backgroundColor = .clear

        let mainHost = UIHostingController(rootView: mainContent())
        mainHost.view.backgroundColor = .clear

        let controller = SidebarContainerViewController(
            sidebarViewController: sidebarHost,
            mainViewController: mainHost
        )
        let coordinator = context.coordinator
        controller.onOpenStateChanged = { [weak coordinator] open in
            coordinator?.handleOpenChangeFromController(open)
        }
        controller.onSettleCancelledPushDrag = onSettleCancelledPushDrag
        coordinator.sidebarHost = sidebarHost
        coordinator.mainHost = mainHost
        return controller
    }

    func updateUIViewController(_ uiViewController: SidebarContainerViewController, context: Context) {
        context.coordinator.isOpenBinding = $isOpen
        context.coordinator.sidebarHost?.rootView = sidebarContent()
        context.coordinator.mainHost?.rootView = mainContent()
        uiViewController.onSettleCancelledPushDrag = onSettleCancelledPushDrag

        let desiredStyle = Self.uiUserInterfaceStyle(for: preferredColorScheme)
        let styleChanged = uiViewController.overrideUserInterfaceStyle != desiredStyle
        if styleChanged {
            uiViewController.overrideUserInterfaceStyle = desiredStyle
        }
        uiViewController.isSwipeEnabled = isSwipeEnabled
        uiViewController.prefersReducedMotion = reduceMotion
        let animated = context.coordinator.hasMounted
        context.coordinator.hasMounted = true
        uiViewController.setOpen(isOpen, animated: animated)
        if styleChanged {
            uiViewController.refreshTraitAppearance()
        }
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
    final class Coordinator {
        var isOpenBinding: Binding<Bool>
        var sidebarHost: UIHostingController<SidebarContent>?
        var mainHost: UIHostingController<MainContent>?
        var hasMounted = false

        init(isOpen: Binding<Bool>) {
            self.isOpenBinding = isOpen
        }

        func handleOpenChangeFromController(_ open: Bool) {
            guard isOpenBinding.wrappedValue != open else { return }
            isOpenBinding.wrappedValue = open
        }
    }
}

/// UIKit 双层空间侧滑控制器：
/// - 支持 1:1 可随时打断的弹簧拖动手势（`UIViewPropertyAnimator` 继承松手瞬时速度）；
/// - 底层随进度产生 `44pt` 视差与透明度爬坡；前景主卡连续圆角 morph 至 `52pt` 并叠加环境阴影、接触阴影与 1px 缘边；
/// - 内置横向滚动容器（`contentOffset.x > 2`）与子页/搜索展开手势互斥防误触。
@MainActor
final class SidebarContainerViewController: UIViewController, UIGestureRecognizerDelegate {
    private static let maxCardCornerRadius: CGFloat = 52
    private static let underlayerParallaxDistance: CGFloat = 44
    private static let horizontalScrollGuardThreshold: CGFloat = 2

    private let sidebarViewController: UIViewController
    private let mainViewController: UIViewController

    private let sidebarContainerView = UIView()
    private let mainShadowContainer = UIView()
    private let mainAmbientShadowView = UIView()
    private let mainContactShadowView = UIView()
    private let mainClipContainer = NavigationDismissHitShieldView()
    private let cardSurfaceScrimView = UIView()
    private let rimBorderView = UIView()

    private lazy var panGesture = UIPanGestureRecognizer(target: self, action: #selector(handlePanGesture(_:)))
    private lazy var tapToCloseGesture = UITapGestureRecognizer(target: self, action: #selector(handleMainCardTap))

    private var activeAnimator: UIViewPropertyAnimator?
    private var animationStartProgress: CGFloat = 0
    private var animationTargetProgress: CGFloat = 0
    private var dragStartProgress: CGFloat = 0
    private var currentProgress: CGFloat = 0
    private var isOpen = false
    private var lastAnnouncedOpenState = false
    private weak var lastFocusedElementBeforeOpen: AnyObject?

    var isSwipeEnabled = true
    var prefersReducedMotion = false
    var onOpenStateChanged: (@MainActor (Bool) -> Void)?
    var onSettleCancelledPushDrag: (@MainActor () -> Void)? {
        didSet {
            mainClipContainer.onSettleCancelledPushDrag = onSettleCancelledPushDrag
        }
    }

    init(sidebarViewController: UIViewController, mainViewController: UIViewController) {
        self.sidebarViewController = sidebarViewController
        self.mainViewController = mainViewController
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        view.backgroundColor = ChogumiColors.uiCanvas

        sidebarContainerView.backgroundColor = .clear
        sidebarContainerView.translatesAutoresizingMaskIntoConstraints = true
        view.addSubview(sidebarContainerView)

        addChild(sidebarViewController)
        sidebarViewController.view.translatesAutoresizingMaskIntoConstraints = true
        sidebarContainerView.addSubview(sidebarViewController.view)
        sidebarViewController.didMove(toParent: self)

        mainShadowContainer.backgroundColor = .clear
        mainShadowContainer.layer.masksToBounds = false
        view.addSubview(mainShadowContainer)

        mainAmbientShadowView.backgroundColor = .clear
        mainAmbientShadowView.isUserInteractionEnabled = false
        mainAmbientShadowView.layer.masksToBounds = false
        mainAmbientShadowView.layer.shadowColor = UIColor.black.cgColor
        mainAmbientShadowView.layer.shadowRadius = 28
        mainAmbientShadowView.layer.shadowOffset = CGSize(width: -8, height: 12)
        mainAmbientShadowView.alpha = 0
        mainShadowContainer.addSubview(mainAmbientShadowView)

        mainContactShadowView.backgroundColor = .clear
        mainContactShadowView.isUserInteractionEnabled = false
        mainContactShadowView.layer.masksToBounds = false
        mainContactShadowView.layer.shadowColor = UIColor.black.cgColor
        mainContactShadowView.layer.shadowRadius = 8
        mainContactShadowView.layer.shadowOffset = CGSize(width: -2, height: 3)
        mainContactShadowView.alpha = 0
        mainShadowContainer.addSubview(mainContactShadowView)

        mainClipContainer.backgroundColor = ChogumiColors.uiCanvas
        mainClipContainer.clipsToBounds = true
        mainClipContainer.layer.cornerCurve = .continuous
        mainClipContainer.mainViewController = mainViewController
        mainClipContainer.onSettleCancelledPushDrag = onSettleCancelledPushDrag
        mainShadowContainer.addSubview(mainClipContainer)

        addChild(mainViewController)
        mainViewController.view.translatesAutoresizingMaskIntoConstraints = true
        mainClipContainer.addSubview(mainViewController.view)
        mainViewController.didMove(toParent: self)

        cardSurfaceScrimView.isUserInteractionEnabled = false
        cardSurfaceScrimView.backgroundColor = .black
        cardSurfaceScrimView.alpha = 0
        mainClipContainer.addSubview(cardSurfaceScrimView)

        rimBorderView.isUserInteractionEnabled = false
        rimBorderView.backgroundColor = .clear
        rimBorderView.layer.cornerCurve = .continuous
        rimBorderView.alpha = 0
        mainClipContainer.addSubview(rimBorderView)

        panGesture.delegate = self
        panGesture.maximumNumberOfTouches = 1
        view.addGestureRecognizer(panGesture)

        tapToCloseGesture.delegate = self
        tapToCloseGesture.cancelsTouchesInView = true
        mainClipContainer.addGestureRecognizer(tapToCloseGesture)

        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitDisplayScale.self]) { (controller: SidebarContainerViewController, _) in
            controller.refreshTraitAppearance()
        }

        applyAccessibilityVisibility(sidebarVisible: false)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()

        let bounds = view.bounds
        let sidebarWidth = resolvedSidebarWidth(for: bounds.width)

        sidebarContainerView.bounds = CGRect(x: 0, y: 0, width: sidebarWidth, height: bounds.height)
        sidebarContainerView.center = CGPoint(x: sidebarWidth * 0.5, y: bounds.midY)
        sidebarViewController.view.frame = sidebarContainerView.bounds

        mainShadowContainer.bounds = bounds
        mainShadowContainer.center = CGPoint(x: bounds.midX, y: bounds.midY)
        let cardBounds = mainShadowContainer.bounds
        mainAmbientShadowView.frame = cardBounds
        mainContactShadowView.frame = cardBounds
        mainClipContainer.frame = cardBounds
        mainViewController.view.frame = mainClipContainer.bounds
        cardSurfaceScrimView.frame = mainClipContainer.bounds
        rimBorderView.frame = mainClipContainer.bounds

        let shadowPath = UIBezierPath(roundedRect: cardBounds, cornerRadius: Self.maxCardCornerRadius).cgPath
        mainAmbientShadowView.layer.shadowPath = shadowPath
        mainContactShadowView.layer.shadowPath = shadowPath

        updateAppearanceForCurrentTraits()
        applyVisualProgress(currentProgress)
    }

    func refreshTraitAppearance() {
        updateAppearanceForCurrentTraits()
        guard activeAnimator == nil else { return }
        applyVisualProgress(currentProgress)
    }

    private func updateAppearanceForCurrentTraits() {
        let isDark = traitCollection.userInterfaceStyle == .dark
        mainAmbientShadowView.layer.shadowOpacity = isDark ? 0.48 : 0.16
        mainContactShadowView.layer.shadowOpacity = isDark ? 0.55 : 0.20

        let pixelScale = max(traitCollection.displayScale, 1)
        rimBorderView.layer.borderWidth = 1.0 / pixelScale
        rimBorderView.layer.borderColor = ChogumiColors.uiSidebarDivider
            .resolvedColor(with: traitCollection)
            .cgColor
    }

    func setOpen(_ open: Bool, animated: Bool) {
        let target: CGFloat = open ? 1 : 0
        if open == isOpen && (activeAnimator == nil || abs(animationTargetProgress - target) < 0.001) {
            return
        }
        let wasOpen = isOpen
        if open && !wasOpen {
            captureAccessibilityTriggerBeforeOpening()
        }
        isOpen = open
        if !animated {
            stopActiveAnimatorIfNeeded(captureProgress: false)
            applyVisualProgress(target)
            announceAccessibilityStateIfNeeded(open: open)
            return
        }
        animateToProgress(target, velocityX: 0)
    }

    override func accessibilityPerformEscape() -> Bool {
        guard isOpen else { return false }
        setOpen(false, animated: true)
        onOpenStateChanged?(false)
        return true
    }

    @objc private func handleMainCardTap() {
        guard isOpen else { return }
        setOpen(false, animated: true)
        onOpenStateChanged?(false)
    }

    @objc private func handlePanGesture(_ gesture: UIPanGestureRecognizer) {
        let width = resolvedSidebarWidth(for: view.bounds.width)
        guard width > 0 else { return }

        switch gesture.state {
        case .began:
            if !isOpen {
                captureAccessibilityTriggerBeforeOpening()
            }
            stopActiveAnimatorIfNeeded(captureProgress: true)
            dragStartProgress = currentProgress

        case .changed:
            let translationX = gesture.translation(in: view).x
            let nextProgress = min(max(dragStartProgress + translationX / width, 0), 1)
            applyVisualProgress(nextProgress)

        case .ended, .cancelled, .failed:
            let velocityX = gesture.velocity(in: view).x
            let targetOpen: Bool
            if gesture.state == .cancelled || gesture.state == .failed {
                targetOpen = isOpen
            } else if abs(velocityX) > 360 {
                targetOpen = velocityX > 0
            } else {
                targetOpen = currentProgress > 0.42
            }

            isOpen = targetOpen
            let targetProgress: CGFloat = targetOpen ? 1 : 0
            animateToProgress(targetProgress, velocityX: velocityX)
            onOpenStateChanged?(targetOpen)

        default:
            break
        }
    }

    private func stopActiveAnimatorIfNeeded(captureProgress: Bool) {
        guard let animator = activeAnimator else { return }
        if captureProgress {
            let width = resolvedSidebarWidth(for: view.bounds.width)
            let capturedProgress: CGFloat
            if width > 0, let presentationTransform = mainShadowContainer.layer.presentation()?.affineTransform() {
                capturedProgress = min(max(presentationTransform.tx / width, 0), 1)
            } else {
                let fraction = min(max(animator.fractionComplete, 0), 1)
                capturedProgress = animationStartProgress + (animationTargetProgress - animationStartProgress) * fraction
            }
            animator.stopAnimation(true)
            applyVisualProgress(capturedProgress)
        } else {
            animator.stopAnimation(true)
        }
        activeAnimator = nil
    }

    private func animateToProgress(_ target: CGFloat, velocityX: CGFloat) {
        stopActiveAnimatorIfNeeded(captureProgress: true)

        let start = currentProgress
        let sidebarWidth = resolvedSidebarWidth(for: view.bounds.width)
        let remainingPoints = abs(target - start) * max(sidebarWidth, 1)

        if abs(target - start) < 0.001 {
            applyVisualProgress(target)
            announceAccessibilityStateIfNeeded(open: target > 0.5)
            return
        }

        animationStartProgress = start
        animationTargetProgress = target

        let reduceMotion = prefersReducedMotion || UIAccessibility.isReduceMotionEnabled
        let animator: UIViewPropertyAnimator
        if reduceMotion {
            // 减弱动态效果：立即就位最终几何（零位移动画、零圆角形变动画），仅以短时长淡变过渡透明度。
            UIView.performWithoutAnimation {
                self.currentProgress = target
                self.applyGeometry(for: target, reduceMotion: true)
                self.mainShadowContainer.alpha = 0.88
                if target > 0.5 {
                    if start < 0.01 {
                        self.sidebarContainerView.alpha = 0
                        self.mainAmbientShadowView.alpha = 0
                        self.mainContactShadowView.alpha = 0
                        self.cardSurfaceScrimView.alpha = 0
                        self.rimBorderView.alpha = 0
                    }
                } else {
                    self.mainAmbientShadowView.alpha = 0
                    self.mainContactShadowView.alpha = 0
                    self.cardSurfaceScrimView.alpha = 0
                    self.rimBorderView.alpha = 0
                }
            }
            animator = UIViewPropertyAnimator(
                duration: ChogumiMotion.reducedCrossFadeDuration,
                curve: .easeOut
            ) { [weak self] in
                self?.applyOpacity(for: target, reduceMotion: true)
            }
        } else {
            let signedVelocity = target > start ? velocityX : -velocityX
            let normalizedVelocity = remainingPoints > 1 ? min(max(signedVelocity / remainingPoints, -6), 6) : 0
            let timing = UISpringTimingParameters(
                dampingRatio: 0.86,
                initialVelocity: CGVector(dx: normalizedVelocity, dy: 0)
            )
            animator = UIViewPropertyAnimator(duration: 0.44, timingParameters: timing)
            animator.addAnimations { [weak self] in
                self?.applyVisualProgress(target)
            }
        }

        animator.addCompletion { [weak self] position in
            guard let self else { return }
            if position == .end {
                self.applyVisualProgress(target)
                self.announceAccessibilityStateIfNeeded(open: target > 0.5)
            }
            if self.activeAnimator === animator {
                self.activeAnimator = nil
            }
        }

        activeAnimator = animator
        animator.startAnimation()
    }

    private func applyVisualProgress(_ progress: CGFloat) {
        let clamped = min(max(progress, 0), 1)
        currentProgress = clamped
        let reduceMotion = prefersReducedMotion || UIAccessibility.isReduceMotionEnabled
        applyGeometry(for: clamped, reduceMotion: reduceMotion)
        applyOpacity(for: clamped, reduceMotion: reduceMotion)
    }

    private func applyGeometry(for clamped: CGFloat, reduceMotion: Bool) {
        let sidebarWidth = resolvedSidebarWidth(for: view.bounds.width)
        let sidebarVisible = clamped > 0.25

        // 底层视差位移与交互门控。
        let parallaxX = reduceMotion ? 0 : (clamped - 1.0) * Self.underlayerParallaxDistance
        sidebarContainerView.transform = CGAffineTransform(translationX: parallaxX, y: 0)
        sidebarContainerView.isUserInteractionEnabled = sidebarVisible

        // 前景主卡右推与连续圆角半径。
        let mainOffsetX = clamped * sidebarWidth
        mainShadowContainer.transform = CGAffineTransform(translationX: mainOffsetX, y: 0)

        let cornerRadius = clamped * Self.maxCardCornerRadius
        mainClipContainer.layer.cornerRadius = cornerRadius
        rimBorderView.layer.cornerRadius = cornerRadius
        mainViewController.view.isUserInteractionEnabled = clamped < 0.05

        applyAccessibilityVisibility(sidebarVisible: sidebarVisible)
    }

    private func applyAccessibilityVisibility(sidebarVisible: Bool) {
        sidebarContainerView.accessibilityElementsHidden = !sidebarVisible
        sidebarContainerView.accessibilityViewIsModal = sidebarVisible
        mainShadowContainer.accessibilityElementsHidden = sidebarVisible
    }

    private func captureAccessibilityTriggerBeforeOpening() {
        guard UIAccessibility.isVoiceOverRunning else { return }
        if let focused = UIAccessibility.focusedElement(using: .notificationVoiceOver) as AnyObject? {
            lastFocusedElementBeforeOpen = focused
        }
    }

    private func announceAccessibilityStateIfNeeded(open: Bool) {
        applyAccessibilityVisibility(sidebarVisible: open)
        guard open != lastAnnouncedOpenState else { return }
        lastAnnouncedOpenState = open

        guard viewIfLoaded?.window != nil else { return }
        if open {
            UIAccessibility.post(notification: .screenChanged, argument: sidebarContainerView)
        } else {
            let restoreTarget: Any
            if let savedView = lastFocusedElementBeforeOpen as? UIView, savedView.window != nil {
                restoreTarget = savedView
            } else if let savedElement = lastFocusedElementBeforeOpen, !(savedElement is UIView) {
                restoreTarget = savedElement
            } else {
                restoreTarget = mainViewController.view as Any
            }
            lastFocusedElementBeforeOpen = nil
            UIAccessibility.post(notification: .screenChanged, argument: restoreTarget)
        }
    }

    private func applyOpacity(for clamped: CGFloat, reduceMotion: Bool) {
        let isDark = traitCollection.userInterfaceStyle == .dark

        sidebarContainerView.alpha = reduceMotion ? clamped : (0.55 + 0.45 * clamped)
        mainShadowContainer.alpha = 1

        // 双层独立阴影（环境阴影 + 接触阴影）以透明度随动画推进，避免离屏渲染或相互衰减。
        mainAmbientShadowView.alpha = clamped
        mainContactShadowView.alpha = clamped

        // 表面轻压暗遮罩 + 1px 结构描边透明度渐变。
        cardSurfaceScrimView.alpha = clamped * (isDark ? 0.22 : 0.08)
        rimBorderView.alpha = clamped
    }

    private func resolvedSidebarWidth(for containerWidth: CGFloat) -> CGFloat {
        guard containerWidth > 0 else { return 300 }
        return min(max(containerWidth * 0.80, 280), 340)
    }

    // MARK: - UIGestureRecognizerDelegate

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if gestureRecognizer === tapToCloseGesture {
            return isOpen
        }

        guard gestureRecognizer === panGesture else { return true }
        let locationX = touch.location(in: mainViewController.view).x
        return ChogumiEdgeSwipePolicy.shouldReceiveEdgeOpenTouch(
            isSwipeEnabled: isSwipeEnabled,
            containerWidth: view.bounds.width,
            isOpen: isOpen,
            currentProgress: currentProgress,
            locationX: locationX
        )
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === tapToCloseGesture {
            return isOpen
        }

        guard gestureRecognizer === panGesture else { return true }
        guard isSwipeEnabled, view.bounds.width > 0 else { return false }

        let velocity = panGesture.velocity(in: view)
        guard abs(velocity.x) > abs(velocity.y) * 1.15 else { return false }

        if !isOpen {
            guard velocity.x > 0 else { return false }
            let location = panGesture.location(in: mainViewController.view)
            if hasScrolledHorizontalAncestor(at: location, in: mainViewController.view) {
                return false
            }
        }

        return true
    }

    private func hasScrolledHorizontalAncestor(at point: CGPoint, in rootView: UIView) -> Bool {
        var cursor = rootView.hitTest(point, with: nil)
        while let current = cursor {
            if let scrollView = current as? UIScrollView,
               scrollView.isScrollEnabled,
               scrollView.contentSize.width > scrollView.bounds.width + 1,
               scrollView.contentOffset.x > Self.horizontalScrollGuardThreshold {
                return true
            }
            if current === rootView {
                break
            }
            cursor = current.superview
        }
        return false
    }
}

/// 被动式取消推入尾段（`tc=can`）触摸穿透与滚动收敛容器：
/// - 常规已提交退栈（`!tc.isCancelled`）完全交由系统原生管线处理，零介入；
/// - 在取消推入动画播放期间无触碰时完全静默，零 KVO、零松手即刻改栈，绝不打断快滑/慢滑 120Hz 缩放退场；
/// - 仅当 iOS 27 取消推入（`match.isCancelledPush`）尾段中 `super.hitTest` 落入尚未禁交互的 `dyingView` 时，
///   将触点直投下方可见的 `targetView`；若用户随即开始拖动滚动（位移达 `4pt`，早于 `UIScrollView` 平移阈值），
///   立即通知路由器收敛过期栈槽位以卸载窗口空间门户，根除卡片跟随屏幕滚动错位。
@MainActor
private final class NavigationDismissHitShieldView: UIView, UIGestureRecognizerDelegate {
    weak var mainViewController: UIViewController?
    var onSettleCancelledPushDrag: (@MainActor () -> Void)?

    private let dragSettleRecognizer = CancelledPushDragSettleRecognizer(target: nil, action: nil)

    override init(frame: CGRect) {
        super.init(frame: frame)
        dragSettleRecognizer.delegate = self
        dragSettleRecognizer.onDragThresholdExceeded = { [weak self] in
            self?.onSettleCancelledPushDrag?()
        }
        addGestureRecognizer(dragSettleRecognizer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let normalHit = super.hitTest(point, with: event)
        guard event?.type == .touches,
              isUserInteractionEnabled,
              !isHidden,
              alpha >= 0.01,
              self.point(inside: point, with: event),
              let normalHit,
              let mainViewController,
              mainViewController.viewIfLoaded?.isUserInteractionEnabled == true,
              let match = ChogumiNavigationTransitionInspector.activeDismissingTransition(
                  in: mainViewController
              ),
              match.isCancelledPush else {
            return normalHit
        }

        let nav = match.navigationController
        let targetView = match.targetView
        let dyingView = match.dyingView

        if normalHit.isDescendant(of: nav.navigationBar)
            || (match.tabBar.map { normalHit.isDescendant(of: $0) } ?? false) {
            return normalHit
        }

        if normalHit.isDescendant(of: targetView) {
            dragSettleRecognizer.armForCurrentTouch()
            return normalHit
        }

        guard !targetView.isHidden,
              targetView.alpha >= 0.01,
              !dyingView.isDescendant(of: targetView) else {
            return nil
        }

        let pointInTarget = convert(point, to: targetView)
        guard let reroutedHit = targetView.hitTest(pointInTarget, with: event) else {
            return nil
        }
        if reroutedHit.isDescendant(of: self) {
            dragSettleRecognizer.armForCurrentTouch()
        }
        return reroutedHit
    }
}

/// 零干扰取消推入拖动收敛识别器：仅在当前触摸经 `NavigationDismissHitShieldView` 穿透命中后激活，
/// 指尖位移超过 `4pt` 时立即触发一次过期栈槽位清理并转入 `.failed`，不延迟或阻断任何滚轮、按钮与滚动手势。
@MainActor
private final class CancelledPushDragSettleRecognizer: UIGestureRecognizer {
    private static let settleDragDistanceSquared: CGFloat = 16
    private static let maxArmFreshnessWindow: TimeInterval = 0.2

    var onDragThresholdExceeded: (@MainActor () -> Void)?

    private var isArmed = false
    private var armedUptime: TimeInterval = 0
    private var initialWindowPoint: CGPoint?

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    func armForCurrentTouch() {
        isArmed = true
        armedUptime = ProcessInfo.processInfo.systemUptime
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        let elapsed = ProcessInfo.processInfo.systemUptime - armedUptime
        guard isArmed,
              elapsed >= 0,
              elapsed < Self.maxArmFreshnessWindow,
              let touch = touches.first else {
            isArmed = false
            initialWindowPoint = nil
            state = .failed
            return
        }
        initialWindowPoint = touch.location(in: nil)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesMoved(touches, with: event)
        guard isArmed,
              let start = initialWindowPoint,
              let touch = touches.first else {
            isArmed = false
            initialWindowPoint = nil
            state = .failed
            return
        }
        let current = touch.location(in: nil)
        let dx = current.x - start.x
        let dy = current.y - start.y
        if dx * dx + dy * dy >= Self.settleDragDistanceSquared {
            isArmed = false
            initialWindowPoint = nil
            onDragThresholdExceeded?()
            state = .failed
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesEnded(touches, with: event)
        isArmed = false
        initialWindowPoint = nil
        state = .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesCancelled(touches, with: event)
        isArmed = false
        initialWindowPoint = nil
        state = .failed
    }

    override func reset() {
        super.reset()
        isArmed = false
        initialWindowPoint = nil
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool {
        false
    }

    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool {
        false
    }

    override func shouldRequireFailure(of otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        false
    }

    override func shouldBeRequiredToFail(by otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        false
    }
}
