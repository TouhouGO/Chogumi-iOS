import ChogumiModel
import ChogumiUI
import Photos
import QuartzCore
import SwiftUI
import UIKit
import VisionKit

// MARK: - 全局唯一全屏图片查看器弹出宿主

/// 全应用唯一的全屏图片查看器弹出协调器：
/// - 从当前活跃窗口的最顶层非关闭中 `UIViewController` 弹出 `.overFullScreen` 查看器，
///   确保根标签页、二级推入页以及任意 `.sheet` / `.fullScreenCover` 面板内点图均可无缝打开；
/// - 内置弱引用防重入，避免连续快速点击叠弹多个查看器。
@MainActor
final class ChogumiImageViewerPresenter {
    private let imageProvider: any ImageDataProviding
    private let onOpenExternalURL: @MainActor (URL) -> Void
    private weak var activeViewer: ChogumiImageViewerViewController?
    private weak var previousVoiceOverFocus: AnyObject?

    init(
        imageProvider: any ImageDataProviding,
        onOpenExternalURL: @escaping @MainActor (URL) -> Void
    ) {
        self.imageProvider = imageProvider
        self.onOpenExternalURL = onOpenExternalURL
    }

    func makeHandler() -> ImageViewerHandler {
        ImageViewerHandler { [weak self] request in
            self?.present(request)
        }
    }

    func present(_ request: ImageViewerRequest) {
        if let activeViewer,
           activeViewer.presentingViewController != nil
            || activeViewer.isBeingPresented
            || activeViewer.isBeingDismissed {
            return
        }
        guard let hostController = Self.resolveTopMostPresenter() else {
            return
        }

        previousVoiceOverFocus = UIAccessibility.isVoiceOverRunning
            ? (UIAccessibility.focusedElement(using: .notificationVoiceOver) as AnyObject?)
            : nil

        let viewer = ChogumiImageViewerViewController(
            request: request,
            imageProvider: imageProvider,
            previousVoiceOverFocus: previousVoiceOverFocus,
            onOpenExternalURL: onOpenExternalURL
        )
        viewer.modalPresentationStyle = .overFullScreen
        viewer.modalPresentationCapturesStatusBarAppearance = true
        activeViewer = viewer

        hostController.present(
            viewer,
            animated: true
        )
    }

    private static func resolveTopMostPresenter() -> UIViewController? {
        let windowScenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
        let activeScene = windowScenes.first(where: { $0.activationState == .foregroundActive })
            ?? windowScenes.first(where: { $0.activationState == .foregroundInactive })
            ?? windowScenes.first
        let keyWindow = activeScene?.windows.first(where: \.isKeyWindow)
            ?? activeScene?.windows.first(where: { !$0.isHidden })
        guard var current = keyWindow?.rootViewController else {
            return nil
        }
        while let presented = current.presentedViewController, !presented.isBeingDismissed {
            current = presented
        }
        return current
    }
}

// MARK: - 原生全屏图片查看器主控制器

/// 全屏图片查看器容器：
/// - 底层 `UIPageViewController` 承接多图横向 24pt 间距翻页；
/// - 每页内嵌原生 `UIScrollView` 双指/双击缩放与 `VisionKit` `ImageAnalysisInteraction`（实况文本与主体抠图）；
/// - 外层垂直拖拽手势实现未放大态上下跟手关闭与黑底/顶栏同步渐隐；
/// - 顶栏与错误横幅以轻量 SwiftUI iOS 26 液态玻璃浮钮挂载，空隙完全透传手势。
@MainActor
final class ChogumiImageViewerViewController: UIViewController {
    fileprivate struct DismissTransitionContext {
        let startFrameInWindow: CGRect?
        let releaseVelocity: CGPoint
        let dragTranslation: CGPoint
        let wasDragged: Bool
        let initialBackdropAlpha: CGFloat
    }

    private nonisolated static let shareDirectoryName = "shared_images"
    private nonisolated static let shareKeepSeconds: TimeInterval = 24 * 60 * 60
    private static let savedFeedbackDuration: Duration = .seconds(1.6)

    private let request: ImageViewerRequest
    fileprivate let sourceHideOwnerToken = UUID()
    private let imageProvider: any ImageDataProviding
    private weak var previousVoiceOverFocus: AnyObject?
    private let onOpenExternalURL: @MainActor (URL) -> Void
    private let chromeState: ImageViewerChromeState
    private let failureNotices = FailureNoticeCenter()
    private let imageAnalyzer: ImageAnalyzer?
    private let transitionController = ChogumiImageViewerTransitionController()

    private let backdropView = UIView()
    private let stageContainerView = UIView()
    private let pageViewController: UIPageViewController
    private let topChromeContainer = ImageViewerPassthroughView()
    private let bottomNoticeContainer = ImageViewerPassthroughView()

    private var pageCache: [Int: ImageViewerPageViewController] = [:]
    private var currentIndex: Int
    private var isDismissingByDrag = false
    private var pendingDismissContext: DismissTransitionContext?

    private var closeHost: UIHostingController<ImageViewerCloseOrbButton>?
    private var counterHost: UIHostingController<ImageViewerCounterPill>?
    private var actionsHost: UIHostingController<ImageViewerTrailingActionsCluster>?
    private var noticeHost: UIHostingController<ImageViewerNoticeBannerOverlay>?

    private var saveTask: Task<Void, Never>?
    private var shareTask: Task<Void, Never>?
    private var savedFeedbackTask: Task<Void, Never>?
    private var activeOriginalFailureNoticeID: UUID?

    init(
        request: ImageViewerRequest,
        imageProvider: any ImageDataProviding,
        previousVoiceOverFocus: AnyObject? = nil,
        onOpenExternalURL: @escaping @MainActor (URL) -> Void
    ) {
        self.request = request
        self.imageProvider = imageProvider
        self.previousVoiceOverFocus = previousVoiceOverFocus
        self.onOpenExternalURL = onOpenExternalURL
        self.currentIndex = request.startIndex
        self.chromeState = ImageViewerChromeState(
            currentIndex: request.startIndex,
            totalCount: request.items.count
        )
        self.imageAnalyzer = ImageAnalyzer.isSupported ? ImageAnalyzer() : nil
        self.pageViewController = UIPageViewController(
            transitionStyle: .scroll,
            navigationOrientation: .horizontal,
            options: [.interPageSpacing: ImageViewerPhysics.interPageSpacing]
        )
        super.init(nibName: nil, bundle: nil)
        self.transitioningDelegate = transitionController
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    isolated deinit {
        saveTask?.cancel()
        shareTask?.cancel()
        savedFeedbackTask?.cancel()
        ImageViewerSourceRegistry.shared.clearHiddenSource(ownerToken: sourceHideOwnerToken)
    }

    override var preferredStatusBarStyle: UIStatusBarStyle {
        .lightContent
    }

    override var prefersStatusBarHidden: Bool {
        !chromeState.isChromeVisible
    }

    override var preferredStatusBarUpdateAnimation: UIStatusBarAnimation {
        .fade
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        view.accessibilityViewIsModal = true
        overrideUserInterfaceStyle = .dark

        configureBackdropAndStage()
        configurePageViewController()
        configureFloatingChrome()
        configureVerticalDismissGesture()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        ImageViewerSourceRegistry.shared.clearHiddenSource(ownerToken: sourceHideOwnerToken)
    }

    override func accessibilityPerformEscape() -> Bool {
        guard !isBeingPresented, !isBeingDismissed, !isDismissingByDrag else {
            return false
        }
        dismissFromButton()
        return true
    }

    // MARK: - 英雄转场桥接查询与兜底状态同步

    fileprivate var currentItem: ImageViewerItem? {
        guard request.items.indices.contains(currentIndex) else { return nil }
        return request.items[currentIndex]
    }

    fileprivate var transitionBackdropView: UIView {
        backdropView
    }

    fileprivate var transitionStageContainerView: UIView {
        stageContainerView
    }

    fileprivate var transitionTopChromeContainer: UIView {
        topChromeContainer
    }

    fileprivate var transitionBottomNoticeContainer: UIView {
        bottomNoticeContainer
    }

    fileprivate var isTopChromeVisible: Bool {
        chromeState.isChromeVisible
    }

    fileprivate var closeButtonAccessibilityElement: UIView? {
        closeHost?.view
    }

    fileprivate func clearOwnedHiddenSource() {
        ImageViewerSourceRegistry.shared.clearHiddenSource(ownerToken: sourceHideOwnerToken)
    }

    fileprivate func restoreVoiceOverFocusAfterDismissal() {
        let saved = previousVoiceOverFocus
        previousVoiceOverFocus = nil
        guard UIAccessibility.isVoiceOverRunning else { return }
        let target: Any?
        if let savedView = saved as? UIView {
            target = savedView.window != nil ? savedView : nil
        } else if let element = saved as? UIAccessibilityElement,
                  let containerView = element.accessibilityContainer as? UIView,
                  containerView.window == nil {
            target = nil
        } else {
            target = saved
        }
        UIAccessibility.post(notification: .screenChanged, argument: target)
    }

    fileprivate func consumePendingDismissContext() -> DismissTransitionContext? {
        defer { pendingDismissContext = nil }
        return pendingDismissContext
    }

    fileprivate func resetDragDismissStateAfterCancellation() {
        isDismissingByDrag = false
        stageContainerView.isHidden = false
        stageContainerView.alpha = 1
        stageContainerView.transform = .identity
        backdropView.alpha = 1
        topChromeContainer.alpha = chromeState.isChromeVisible ? 1 : 0
        bottomNoticeContainer.alpha = 1
        activePageController?.setChromeVisible(chromeState.isChromeVisible, animated: false)
    }

    fileprivate func resolveSynchronousImageForCurrentPage() -> UIImage? {
        guard request.items.indices.contains(currentIndex) else { return nil }
        if let activeImage = activePageController?.currentDisplayedImage
            ?? pageCache[currentIndex]?.currentDisplayedImage {
            return activeImage
        }

        let item = request.items[currentIndex]
        let candidates = [item.originalURL] + item.placeholderCandidates

        if let decodedCG = DecodedImageMemoryCache.shared.firstCachedCGImage(matchingAnyOf: candidates) {
            return UIImage(cgImage: decodedCG)
        }
        if let rawOriginal = imageProvider.cachedMemoryData(for: item.originalURL),
           !rawOriginal.isEmpty,
           let image = UIImage(data: rawOriginal) {
            return image
        }
        if !item.placeholderCandidates.isEmpty,
           let rawPlaceholder = imageProvider.firstCachedMemoryData(in: item.placeholderCandidates),
           !rawPlaceholder.isEmpty,
           let image = UIImage(data: rawPlaceholder) {
            return image
        }
        return nil
    }

    fileprivate func seedCurrentPagePlaceholderIfNeeded(_ image: UIImage) {
        (activePageController ?? pageCache[currentIndex])?.seedImmediatePlaceholderIfNeeded(image)
    }

    fileprivate func currentDisplayedImageAndFrame(in targetView: UIView) -> (UIImage, CGRect)? {
        activePageController?.currentDisplayedImageAndFrame(in: targetView)
    }

    fileprivate static func displayPixelSize(of image: UIImage) -> CGSize {
        if image.size.width.isFinite, image.size.height.isFinite,
           image.size.width > 0, image.size.height > 0 {
            let scale = (image.scale.isFinite && image.scale > 0) ? image.scale : 1.0
            return CGSize(width: image.size.width * scale, height: image.size.height * scale)
        }
        if let cgImage = image.cgImage, cgImage.width > 0, cgImage.height > 0 {
            return CGSize(width: cgImage.width, height: cgImage.height)
        }
        return .zero
    }

    // MARK: - 视图层级装配

    private func configureBackdropAndStage() {
        backdropView.backgroundColor = .black
        backdropView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(backdropView)

        stageContainerView.backgroundColor = .clear
        stageContainerView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stageContainerView)

        NSLayoutConstraint.activate([
            backdropView.topAnchor.constraint(equalTo: view.topAnchor),
            backdropView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            backdropView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            backdropView.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            stageContainerView.topAnchor.constraint(equalTo: view.topAnchor),
            stageContainerView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            stageContainerView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            stageContainerView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
    }

    private func configurePageViewController() {
        pageViewController.dataSource = self
        pageViewController.delegate = self
        pageViewController.view.backgroundColor = .clear

        addChild(pageViewController)
        pageViewController.view.translatesAutoresizingMaskIntoConstraints = false
        stageContainerView.addSubview(pageViewController.view)
        NSLayoutConstraint.activate([
            pageViewController.view.topAnchor.constraint(equalTo: stageContainerView.topAnchor),
            pageViewController.view.bottomAnchor.constraint(equalTo: stageContainerView.bottomAnchor),
            pageViewController.view.leadingAnchor.constraint(equalTo: stageContainerView.leadingAnchor),
            pageViewController.view.trailingAnchor.constraint(equalTo: stageContainerView.trailingAnchor),
        ])
        pageViewController.didMove(toParent: self)

        let initialPage = pageController(at: currentIndex)
        pageViewController.setViewControllers([initialPage], direction: .forward, animated: false)
        syncCurrentPageExportAvailability()
    }

    private func configureFloatingChrome() {
        topChromeContainer.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(topChromeContainer)

        NSLayoutConstraint.activate([
            topChromeContainer.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: ChogumiSpacing.xs),
            topChromeContainer.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: ChogumiSpacing.md),
            topChromeContainer.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -ChogumiSpacing.md),
            topChromeContainer.heightAnchor.constraint(greaterThanOrEqualToConstant: ChogumiControlMetrics.circularIconSide),
        ])

        let close = UIHostingController(
            rootView: ImageViewerCloseOrbButton(onClose: { [weak self] in
                self?.dismissFromButton()
            })
        )
        attachEmbeddedHost(close, into: topChromeContainer)
        NSLayoutConstraint.activate([
            close.view.leadingAnchor.constraint(equalTo: topChromeContainer.leadingAnchor),
            close.view.centerYAnchor.constraint(equalTo: topChromeContainer.centerYAnchor),
            close.view.topAnchor.constraint(greaterThanOrEqualTo: topChromeContainer.topAnchor),
            close.view.bottomAnchor.constraint(lessThanOrEqualTo: topChromeContainer.bottomAnchor),
        ])
        closeHost = close

        if request.items.count > 1 {
            let counter = UIHostingController(
                rootView: ImageViewerCounterPill(state: chromeState)
            )
            attachEmbeddedHost(counter, into: topChromeContainer)
            NSLayoutConstraint.activate([
                counter.view.centerXAnchor.constraint(equalTo: topChromeContainer.centerXAnchor),
                counter.view.centerYAnchor.constraint(equalTo: topChromeContainer.centerYAnchor),
            ])
            counterHost = counter
        }

        let actions = UIHostingController(
            rootView: ImageViewerTrailingActionsCluster(
                state: chromeState,
                onSave: { [weak self] in
                    self?.saveCurrentImage()
                },
                onShare: { [weak self] in
                    self?.shareCurrentImage()
                }
            )
        )
        attachEmbeddedHost(actions, into: topChromeContainer)
        NSLayoutConstraint.activate([
            actions.view.trailingAnchor.constraint(equalTo: topChromeContainer.trailingAnchor),
            actions.view.centerYAnchor.constraint(equalTo: topChromeContainer.centerYAnchor),
            actions.view.topAnchor.constraint(greaterThanOrEqualTo: topChromeContainer.topAnchor),
            actions.view.bottomAnchor.constraint(lessThanOrEqualTo: topChromeContainer.bottomAnchor),
        ])
        actionsHost = actions

        bottomNoticeContainer.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bottomNoticeContainer)
        NSLayoutConstraint.activate([
            bottomNoticeContainer.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            bottomNoticeContainer.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            bottomNoticeContainer.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
        ])

        let notice = UIHostingController(
            rootView: ImageViewerNoticeBannerOverlay(center: failureNotices)
        )
        attachEmbeddedHost(notice, into: bottomNoticeContainer)
        NSLayoutConstraint.activate([
            notice.view.topAnchor.constraint(equalTo: bottomNoticeContainer.topAnchor),
            notice.view.bottomAnchor.constraint(equalTo: bottomNoticeContainer.bottomAnchor),
            notice.view.leadingAnchor.constraint(equalTo: bottomNoticeContainer.leadingAnchor),
            notice.view.trailingAnchor.constraint(equalTo: bottomNoticeContainer.trailingAnchor),
        ])
        noticeHost = notice
    }

    private func attachEmbeddedHost<Content: View>(
        _ host: UIHostingController<Content>,
        into container: UIView
    ) {
        host.view.backgroundColor = .clear
        host.view.translatesAutoresizingMaskIntoConstraints = false
        host.sizingOptions = .intrinsicContentSize
        addChild(host)
        container.addSubview(host.view)
        host.didMove(toParent: self)
    }

    private func configureVerticalDismissGesture() {
        let pan = UIPanGestureRecognizer(target: self, action: #selector(handleVerticalDismissPan(_:)))
        pan.maximumNumberOfTouches = 1
        pan.delegate = self
        view.addGestureRecognizer(pan)
    }

    // MARK: - 页面管理与显隐联动

    private var activePageController: ImageViewerPageViewController? {
        pageViewController.viewControllers?.first as? ImageViewerPageViewController
    }

    private func pageController(at index: Int) -> ImageViewerPageViewController {
        if let cached = pageCache[index] {
            cached.setChromeVisible(chromeState.isChromeVisible, animated: false)
            return cached
        }
        let item = request.items[index]
        let controller = ImageViewerPageViewController(
            index: index,
            item: item,
            imageProvider: imageProvider,
            imageAnalyzer: imageAnalyzer,
            onToggleChrome: { [weak self] in
                self?.toggleChromeVisibility()
            },
            onExportAvailabilityChanged: { [weak self] pageIndex, canExport in
                guard let self, pageIndex == self.currentIndex else { return }
                self.chromeState.canExportCurrentImage = canExport
            },
            onOriginalLoadFailed: { [weak self] pageIndex, failure, retry in
                self?.handleOriginalLoadFailed(pageIndex: pageIndex, failure: failure, retry: retry)
            },
            onOriginalLoadCleared: { [weak self] pageIndex in
                self?.handleOriginalLoadCleared(pageIndex: pageIndex)
            },
            onOpenExternalURL: { [weak self] url in
                self?.openExternalURL(url)
            }
        )
        controller.setChromeVisible(chromeState.isChromeVisible, animated: false)
        pageCache[index] = controller
        pruneDistantPages(around: currentIndex)
        return controller
    }

    private func pruneDistantPages(around anchorIndex: Int) {
        let keepRange = (anchorIndex - 2)...(anchorIndex + 2)
        for index in Array(pageCache.keys) where !keepRange.contains(index) {
            pageCache.removeValue(forKey: index)
        }
    }

    private func syncCurrentPageExportAvailability() {
        if let active = activePageController {
            chromeState.canExportCurrentImage = active.canExportImage
        } else {
            chromeState.canExportCurrentImage = false
        }
    }

    private func handleOriginalLoadFailed(
        pageIndex: Int,
        failure: Failure,
        retry: @escaping @MainActor () -> Void
    ) {
        guard pageIndex == currentIndex else { return }
        if let existingID = activeOriginalFailureNoticeID {
            failureNotices.dismiss(id: existingID)
        }
        activeOriginalFailureNoticeID = failureNotices.post(
            failure: failure,
            message: "原图加载失败，当前显示缩略图",
            retry: retry
        )
    }

    private func handleOriginalLoadCleared(pageIndex: Int) {
        guard pageIndex == currentIndex, let existingID = activeOriginalFailureNoticeID else { return }
        failureNotices.dismiss(id: existingID)
        activeOriginalFailureNoticeID = nil
    }

    private func syncCurrentPageOriginalFailureNotice() {
        if let existingID = activeOriginalFailureNoticeID {
            failureNotices.dismiss(id: existingID)
            activeOriginalFailureNoticeID = nil
        }
        guard let active = activePageController,
              let pendingFailure = active.pendingOriginalFailure else {
            return
        }
        handleOriginalLoadFailed(
            pageIndex: active.index,
            failure: pendingFailure,
            retry: { [weak active] in
                active?.retryOriginalLoad()
            }
        )
    }

    private func toggleChromeVisibility() {
        guard !isBeingPresented, !isBeingDismissed, !isDismissingByDrag else { return }
        let nextVisible = !chromeState.isChromeVisible
        chromeState.isChromeVisible = nextVisible
        let animated = !UIAccessibility.isReduceMotionEnabled
        activePageController?.setChromeVisible(nextVisible, animated: animated)

        let applyAlpha = {
            self.topChromeContainer.alpha = nextVisible ? 1 : 0
            self.setNeedsStatusBarAppearanceUpdate()
        }
        if animated {
            UIView.animate(
                withDuration: ChogumiHeroOverlayTransitionMetrics.chromeToggleDuration,
                delay: 0,
                options: [.curveEaseInOut, .allowUserInteraction]
            ) {
                applyAlpha()
            }
        } else {
            applyAlpha()
        }
        topChromeContainer.isUserInteractionEnabled = nextVisible
    }

    private func dismissFromButton() {
        guard !isBeingPresented, !isBeingDismissed, !isDismissingByDrag else { return }
        let startFrameInWindow = activePageController?
            .currentDisplayedImageAndFrame(in: view.window ?? view)?
            .1
        pendingDismissContext = DismissTransitionContext(
            startFrameInWindow: startFrameInWindow,
            releaseVelocity: .zero,
            dragTranslation: .zero,
            wasDragged: false,
            initialBackdropAlpha: backdropView.alpha
        )
        dismiss(animated: true)
    }

    private func openExternalURL(_ url: URL) {
        guard !isBeingPresented, !isBeingDismissed, !isDismissingByDrag else { return }
        let handler = onOpenExternalURL
        pendingDismissContext = nil
        dismiss(animated: true) { [weak self] in
            self?.clearOwnedHiddenSource()
            handler(url)
        }
    }

    // MARK: - 垂直拖拽关闭手势

    @objc
    private func handleVerticalDismissPan(_ gesture: UIPanGestureRecognizer) {
        guard !isBeingPresented, !isBeingDismissed, !isDismissingByDrag else { return }
        let translation = gesture.translation(in: view)
        let velocity = gesture.velocity(in: view)
        let reduceMotion = UIAccessibility.isReduceMotionEnabled

        switch gesture.state {
        case .began:
            activePageController?.setChromeVisible(false, animated: false)

        case .changed:
            let opacity = CGFloat(ImageViewerPhysics.backdropOpacity(forDraggedY: translation.y))
            let scale = ImageViewerPhysics.dragScale(forDraggedY: translation.y, reduceMotion: reduceMotion)
            backdropView.alpha = opacity
            topChromeContainer.alpha = chromeState.isChromeVisible ? opacity : 0
            if reduceMotion {
                stageContainerView.alpha = opacity
            } else {
                stageContainerView.transform = CGAffineTransform(
                    translationX: translation.x,
                    y: translation.y
                ).scaledBy(x: scale, y: scale)
            }

        case .ended, .cancelled, .failed:
            let shouldDismiss = gesture.state == .ended
                && ImageViewerPhysics.shouldDismiss(draggedY: translation.y, velocityY: velocity.y)
            if shouldDismiss {
                isDismissingByDrag = true
                let startFrameInWindow = activePageController?
                    .currentDisplayedImageAndFrame(in: view.window ?? view)?
                    .1
                pendingDismissContext = DismissTransitionContext(
                    startFrameInWindow: startFrameInWindow,
                    releaseVelocity: velocity,
                    dragTranslation: translation,
                    wasDragged: true,
                    initialBackdropAlpha: backdropView.alpha
                )
                dismiss(animated: true)
            } else {
                let restore = {
                    self.backdropView.alpha = 1
                    self.topChromeContainer.alpha = self.chromeState.isChromeVisible ? 1 : 0
                    self.stageContainerView.alpha = 1
                    self.stageContainerView.transform = .identity
                }
                if reduceMotion {
                    UIView.animate(
                        withDuration: ChogumiHeroOverlayTransitionMetrics.reducedMotionFadeDuration,
                        animations: restore
                    ) { [weak self] finished in
                        guard finished, let self, !self.isDismissingByDrag else { return }
                        self.activePageController?.setChromeVisible(self.chromeState.isChromeVisible, animated: false)
                    }
                } else {
                    UIView.animate(
                        withDuration: ChogumiHeroOverlayTransitionMetrics.dragCancelRestoreDuration,
                        delay: 0,
                        usingSpringWithDamping: ChogumiHeroOverlayTransitionMetrics.dragCancelRestoreDampingRatio,
                        initialSpringVelocity: 0,
                        options: [.allowUserInteraction],
                        animations: restore
                    ) { [weak self] finished in
                        guard finished, let self, !self.isDismissingByDrag else { return }
                        self.activePageController?.setChromeVisible(self.chromeState.isChromeVisible, animated: true)
                    }
                }
            }

        default:
            break
        }
    }

    // MARK: - 原图无损保存与分享

    private struct ExportPayload: Sendable {
        let data: Data
        let format: ImageExportFormat
        let fileName: String
    }

    private func resolveExportPayload(for pageIndex: Int) async -> ExportPayload? {
        guard request.items.indices.contains(pageIndex) else { return nil }
        let item = request.items[pageIndex]
        let rawData: Data?
        if let loaded = pageCache[pageIndex]?.rawOriginalData, !loaded.isEmpty {
            rawData = loaded
        } else if let cached = imageProvider.cachedMemoryData(for: item.originalURL), !cached.isEmpty {
            rawData = cached
        } else {
            rawData = try? await imageProvider.loadImageData(from: item.originalURL)
        }
        guard let data = rawData, !data.isEmpty,
              let format = ImageExportFormat.detect(from: data) else {
            return nil
        }
        let fileName = ImageExportFormat.exportFileName(for: item.originalURL, format: format)
        return ExportPayload(data: data, format: format, fileName: fileName)
    }

    private func saveCurrentImage() {
        guard !chromeState.isSaving else { return }
        let targetIndex = currentIndex
        chromeState.isSaving = true
        saveTask?.cancel()
        saveTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                self.chromeState.isSaving = false
            }

            let status = await Self.ensurePhotoLibraryAddPermission()
            guard !Task.isCancelled else { return }
            guard status == .authorized || status == .limited else {
                self.failureNotices.post(failure: .storage, message: "没有相册写入权限，请在系统设置中开启")
                return
            }

            guard let payload = await self.resolveExportPayload(for: targetIndex) else {
                guard !Task.isCancelled else { return }
                self.failureNotices.post(failure: .storage, message: "原图尚未就绪或格式不受支持，保存失败")
                return
            }
            guard !Task.isCancelled else { return }

            do {
                try await Self.saveRawPayloadToPhotoLibrary(payload)
                guard !Task.isCancelled else { return }
                let generator = UINotificationFeedbackGenerator()
                generator.notificationOccurred(.success)
                self.triggerSavedFeedback(for: targetIndex)
            } catch {
                guard !Task.isCancelled else { return }
                self.failureNotices.post(failure: .storage, message: "保存图片失败，请稍后重试")
            }
        }
    }

    private func triggerSavedFeedback(for pageIndex: Int) {
        chromeState.savedFeedbackPageIndex = pageIndex
        savedFeedbackTask?.cancel()
        savedFeedbackTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: Self.savedFeedbackDuration)
            guard !Task.isCancelled, let self else { return }
            if self.chromeState.savedFeedbackPageIndex == pageIndex {
                self.chromeState.savedFeedbackPageIndex = nil
            }
        }
    }

    private static func ensurePhotoLibraryAddPermission() async -> PHAuthorizationStatus {
        let current = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        if current != .notDetermined {
            return current
        }
        return await PHPhotoLibrary.requestAuthorization(for: .addOnly)
    }

    private nonisolated static func saveRawPayloadToPhotoLibrary(_ payload: ExportPayload) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            let creationRequest = PHAssetCreationRequest.forAsset()
            let options = PHAssetResourceCreationOptions()
            options.originalFilename = payload.fileName
            options.uniformTypeIdentifier = payload.format.uniformTypeIdentifier
            creationRequest.addResource(with: .photo, data: payload.data, options: options)
        }
    }

    private func shareCurrentImage() {
        guard !chromeState.isPreparingShare else { return }
        let targetIndex = currentIndex
        chromeState.isPreparingShare = true
        shareTask?.cancel()
        shareTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                self.chromeState.isPreparingShare = false
            }

            guard let payload = await self.resolveExportPayload(for: targetIndex) else {
                guard !Task.isCancelled else { return }
                self.failureNotices.post(failure: .storage, message: "原图尚未就绪或格式不受支持，无法分享")
                return
            }
            guard !Task.isCancelled else { return }

            let fileURL = await Task.detached(priority: .userInitiated) {
                Self.writeTemporaryShareFile(payload: payload)
            }.value
            guard !Task.isCancelled else { return }
            guard let fileURL else {
                self.failureNotices.post(failure: .storage, message: "生成分享图片失败，请稍后重试")
                return
            }

            let activity = UIActivityViewController(
                activityItems: [fileURL],
                applicationActivities: nil
            )
            if let popover = activity.popoverPresentationController {
                popover.sourceView = self.actionsHost?.view ?? self.topChromeContainer
                popover.sourceRect = (self.actionsHost?.view ?? self.topChromeContainer).bounds
            }
            self.present(activity, animated: true)
        }
    }

    private nonisolated static func writeTemporaryShareFile(payload: ExportPayload) -> URL? {
        let fm = FileManager.default
        guard let cacheRoot = fm.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            return nil
        }
        let shareRoot = cacheRoot.appendingPathComponent(shareDirectoryName, isDirectory: true)
        do {
            try fm.createDirectory(at: shareRoot, withIntermediateDirectories: true)
            let cutoff = Date().addingTimeInterval(-shareKeepSeconds)
            if let existing = try? fm.contentsOfDirectory(
                at: shareRoot,
                includingPropertiesForKeys: [.contentModificationDateKey],
                options: [.skipsHiddenFiles]
            ) {
                for entry in existing {
                    let modDate = (try? entry.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
                        ?? .distantPast
                    if modDate < cutoff {
                        try? fm.removeItem(at: entry)
                    }
                }
            }
            let folder = shareRoot.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            let fileURL = folder.appendingPathComponent(payload.fileName, isDirectory: false)
            try payload.data.write(to: fileURL, options: [.atomic])
            return fileURL
        } catch {
            return nil
        }
    }
}

// MARK: - UIPageViewControllerDataSource & Delegate

extension ChogumiImageViewerViewController: UIPageViewControllerDataSource, UIPageViewControllerDelegate {
    func pageViewController(
        _ pageViewController: UIPageViewController,
        viewControllerBefore viewController: UIViewController
    ) -> UIViewController? {
        guard let page = viewController as? ImageViewerPageViewController,
              page.index > 0 else {
            return nil
        }
        return pageController(at: page.index - 1)
    }

    func pageViewController(
        _ pageViewController: UIPageViewController,
        viewControllerAfter viewController: UIViewController
    ) -> UIViewController? {
        guard let page = viewController as? ImageViewerPageViewController,
              page.index + 1 < request.items.count else {
            return nil
        }
        return pageController(at: page.index + 1)
    }

    func pageViewController(
        _ pageViewController: UIPageViewController,
        didFinishAnimating finished: Bool,
        previousViewControllers: [UIViewController],
        transitionCompleted completed: Bool
    ) {
        guard completed, let active = activePageController else { return }
        if currentIndex != active.index {
            for previous in previousViewControllers {
                (previous as? ImageViewerPageViewController)?.resetZoom(animated: false)
            }
            currentIndex = active.index
            chromeState.currentIndex = active.index
            chromeState.savedFeedbackPageIndex = nil
            active.setChromeVisible(chromeState.isChromeVisible, animated: false)
            pruneDistantPages(around: currentIndex)
            syncCurrentPageOriginalFailureNotice()
        }
        syncCurrentPageExportAvailability()
    }
}

// MARK: - UIGestureRecognizerDelegate

extension ChogumiImageViewerViewController: UIGestureRecognizerDelegate {
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard !isBeingPresented, !isBeingDismissed, !isDismissingByDrag else {
            return false
        }
        guard let pan = gestureRecognizer as? UIPanGestureRecognizer else {
            return true
        }
        guard pan.numberOfTouches == 1,
              let activePage = activePageController,
              !activePage.isZoomed,
              !activePage.hasActiveTextSelection else {
            return false
        }
        let velocity = pan.velocity(in: view)
        return abs(velocity.y) > abs(velocity.x) * 1.15
    }
}

// MARK: - 单页原生缩放与 VisionKit 实况文本舞台

@MainActor
private final class ImageViewerPageViewController: UIViewController {
    private static let maxViewerPixelSize = 4096
    private static let animatedLayerKey = "chogumi.imageViewer.animatedFrames"

    let index: Int
    private let item: ImageViewerItem
    private let imageProvider: any ImageDataProviding
    private let imageAnalyzer: ImageAnalyzer?
    private let onToggleChrome: @MainActor () -> Void
    private let onExportAvailabilityChanged: @MainActor (Int, Bool) -> Void
    private let onOriginalLoadFailed: @MainActor (Int, Failure, @escaping @MainActor () -> Void) -> Void
    private let onOriginalLoadCleared: @MainActor (Int) -> Void
    private let onOpenExternalURL: @MainActor (URL) -> Void

    private let scrollView = UIScrollView()
    private let imageView = UIImageView()
    private let spinner = UIActivityIndicatorView(style: .medium)

    private var imageAnalysisInteraction: ImageAnalysisInteraction?
    private var errorHost: UIHostingController<ImageViewerErrorOverlayView>?

    private var loadTask: Task<Void, Never>?
    private var placeholderDecodeTask: Task<Void, Never>?
    private var originalDecodeTask: Task<Void, Never>?
    private var analysisTask: Task<Void, Never>?
    private var loadGeneration: UInt64 = 0

    private var lastLaidOutBoundsSize: CGSize = .zero
    private var displayedPixelSize: CGSize = .zero
    private var animatedFrames: [DecodedImageFrame]?
    private var isChromeVisible = true
    private var hasOriginalImage = false
    private(set) var rawOriginalData: Data?
    private(set) var pendingOriginalFailure: Failure?

    var isZoomed: Bool {
        scrollView.zoomScale > scrollView.minimumZoomScale + ImageViewerPhysics.zoomedScaleEpsilon
    }

    var canExportImage: Bool {
        guard let rawOriginalData else { return false }
        return ImageExportFormat.detect(from: rawOriginalData) != nil
    }

    var hasActiveTextSelection: Bool {
        imageAnalysisInteraction?.hasActiveTextSelection ?? false
    }

    var currentDisplayedImage: UIImage? {
        imageView.image
    }

    func seedImmediatePlaceholderIfNeeded(_ image: UIImage) {
        guard imageView.image == nil, !hasOriginalImage else { return }
        let pixelSize = ChogumiImageViewerViewController.displayPixelSize(of: image)
        guard pixelSize.width > 0, pixelSize.height > 0 else { return }
        displayedPixelSize = pixelSize
        imageView.image = image
        spinner.stopAnimating()
        clearErrorOverlay()
        updateFittedImageGeometry(resetZoomScale: true)
    }

    func currentDisplayedImageAndFrame(in targetView: UIView) -> (UIImage, CGRect)? {
        guard let image = imageView.image,
              imageView.bounds.width > 0,
              imageView.bounds.height > 0 else {
            return nil
        }
        let imagePixelSize = ChogumiImageViewerViewController.displayPixelSize(of: image)
        let localImageRect = ImageViewerPhysics.aspectFitRect(
            imagePixelSize: imagePixelSize,
            in: imageView.bounds.size
        )
        let converted = imageView.convert(localImageRect, to: targetView)
        guard !converted.isNull, !converted.isInfinite,
              converted.origin.x.isFinite, converted.origin.y.isFinite,
              converted.width.isFinite, converted.height.isFinite,
              converted.width > 0, converted.height > 0 else {
            return nil
        }
        return (image, converted)
    }

    init(
        index: Int,
        item: ImageViewerItem,
        imageProvider: any ImageDataProviding,
        imageAnalyzer: ImageAnalyzer?,
        onToggleChrome: @escaping @MainActor () -> Void,
        onExportAvailabilityChanged: @escaping @MainActor (Int, Bool) -> Void,
        onOriginalLoadFailed: @escaping @MainActor (Int, Failure, @escaping @MainActor () -> Void) -> Void,
        onOriginalLoadCleared: @escaping @MainActor (Int) -> Void,
        onOpenExternalURL: @escaping @MainActor (URL) -> Void
    ) {
        self.index = index
        self.item = item
        self.imageProvider = imageProvider
        self.imageAnalyzer = imageAnalyzer
        self.onToggleChrome = onToggleChrome
        self.onExportAvailabilityChanged = onExportAvailabilityChanged
        self.onOriginalLoadFailed = onOriginalLoadFailed
        self.onOriginalLoadCleared = onOriginalLoadCleared
        self.onOpenExternalURL = onOpenExternalURL
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    isolated deinit {
        loadTask?.cancel()
        placeholderDecodeTask?.cancel()
        originalDecodeTask?.cancel()
        analysisTask?.cancel()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear

        configureScrollAndImageView()
        configureVisionKitIfSupported()
        configureTapGestures()
        loadInitialImage()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let currentBounds = scrollView.bounds.size
        guard currentBounds.width > 0, currentBounds.height > 0 else { return }
        if currentBounds != lastLaidOutBoundsSize {
            lastLaidOutBoundsSize = currentBounds
            updateFittedImageGeometry(resetZoomScale: true)
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        startAnimatedPlaybackIfNeeded()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        stopAnimatedPlayback()
    }

    func resetZoom(animated: Bool) {
        if isZoomed {
            scrollView.setZoomScale(scrollView.minimumZoomScale, animated: animated)
        }
    }

    func setChromeVisible(_ visible: Bool, animated: Bool) {
        isChromeVisible = visible
        imageAnalysisInteraction?.setSupplementaryInterfaceHidden(!visible, animated: animated)
    }

    // MARK: - 视图与手势配置

    private func configureScrollAndImageView() {
        scrollView.delegate = self
        scrollView.minimumZoomScale = 1.0
        scrollView.maximumZoomScale = ImageViewerPhysics.maxZoomScale
        scrollView.bouncesZoom = true
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.decelerationRate = .fast
        scrollView.backgroundColor = .clear
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)

        imageView.contentMode = .scaleAspectFit
        imageView.isUserInteractionEnabled = true
        imageView.backgroundColor = .clear
        scrollView.addSubview(imageView)

        spinner.color = .white
        spinner.hidesWhenStopped = true
        spinner.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(spinner)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
    }

    private func configureVisionKitIfSupported() {
        guard ImageAnalyzer.isSupported else { return }
        let interaction = ImageAnalysisInteraction()
        interaction.preferredInteractionTypes = [.textSelection, .dataDetectors, .imageSubject, .visualLookUp]
        interaction.supplementaryInterfaceContentInsets = UIEdgeInsets(top: 72, left: 16, bottom: 20, right: 16)
        interaction.isSupplementaryInterfaceHidden = !isChromeVisible
        imageView.addInteraction(interaction)
        imageAnalysisInteraction = interaction
    }

    private func configureTapGestures() {
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        doubleTap.cancelsTouchesInView = false
        scrollView.addGestureRecognizer(doubleTap)

        let singleTap = UITapGestureRecognizer(target: self, action: #selector(handleSingleTap(_:)))
        singleTap.numberOfTapsRequired = 1
        singleTap.cancelsTouchesInView = false
        singleTap.require(toFail: doubleTap)
        singleTap.delegate = self
        scrollView.addGestureRecognizer(singleTap)
    }

    @objc
    private func handleSingleTap(_ gesture: UITapGestureRecognizer) {
        if let interaction = imageAnalysisInteraction {
            let pointInImage = gesture.location(in: imageView)
            if interaction.hasActiveTextSelection {
                interaction.resetTextSelection()
                return
            }
            if interaction.selectableItemsHighlighted
                || interaction.hasInteractiveItem(at: pointInImage)
                || interaction.hasSupplementaryInterface(at: pointInImage) {
                return
            }
        }
        onToggleChrome()
    }

    @objc
    private func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
        guard imageView.image != nil else { return }
        let animated = !UIAccessibility.isReduceMotionEnabled
        if isZoomed {
            scrollView.setZoomScale(scrollView.minimumZoomScale, animated: animated)
            return
        }
        let tapPoint = gesture.location(in: imageView)
        let targetRect = ImageViewerPhysics.doubleTapTargetRect(
            at: tapPoint,
            contentSize: imageView.bounds.size,
            boundsSize: scrollView.bounds.size,
            targetScale: ImageViewerPhysics.doubleTapZoomScale
        )
        scrollView.zoom(to: targetRect, animated: animated)
    }

    // MARK: - 两阶段无闪加载（缓存缩略图第 0 帧垫图 -> 原图无感升级）

    func retryOriginalLoad() {
        loadInitialImage()
    }

    private func loadInitialImage() {
        loadGeneration &+= 1
        let generation = loadGeneration
        loadTask?.cancel()
        placeholderDecodeTask?.cancel()
        originalDecodeTask?.cancel()
        analysisTask?.cancel()
        pendingOriginalFailure = nil
        onOriginalLoadCleared(index)
        clearErrorOverlay()

        // 1. 同步命中原图内存缓存：直接无闪烁首帧渲染。
        if let memoryOriginal = imageProvider.cachedMemoryData(for: item.originalURL), !memoryOriginal.isEmpty {
            applyRawData(memoryOriginal, isOriginal: true, generation: generation)
            return
        }

        // 2. 同步命中缩略图内存缓存（或重试时保留已有缩略图）：第 0 帧立刻垫图，后台拉取原图无感升级。
        var hasPlaceholder = imageView.image != nil
        if !hasPlaceholder,
           !item.placeholderCandidates.isEmpty,
           let memoryPlaceholder = imageProvider.firstCachedMemoryData(in: item.placeholderCandidates),
           !memoryPlaceholder.isEmpty {
            hasPlaceholder = true
            applyRawData(memoryPlaceholder, isOriginal: false, generation: generation)
        } else if !hasPlaceholder {
            spinner.startAnimating()
        }

        // 3. 异步查磁盘垫图并拉取原图。
        loadTask = Task { @MainActor [weak self] in
            guard let self else { return }
            if !hasPlaceholder, !self.item.placeholderCandidates.isEmpty {
                if let diskPlaceholder = await self.imageProvider.firstCachedData(in: self.item.placeholderCandidates),
                   !diskPlaceholder.isEmpty,
                   !Task.isCancelled,
                   self.loadGeneration == generation,
                   !self.hasOriginalImage {
                    self.applyRawData(diskPlaceholder, isOriginal: false, generation: generation)
                }
            }

            do {
                let data = try await self.imageProvider.loadImageData(from: self.item.originalURL)
                guard !Task.isCancelled, self.loadGeneration == generation else { return }
                self.applyRawData(data, isOriginal: true, generation: generation)
            } catch {
                guard !Task.isCancelled, self.loadGeneration == generation else { return }
                self.spinner.stopAnimating()
                let failure = (error as? Failure) ?? .badResponse
                self.handleOriginalFailure(failure)
            }
        }
    }

    private func handleOriginalFailure(_ failure: Failure) {
        rawOriginalData = nil
        hasOriginalImage = false
        onExportAvailabilityChanged(index, false)
        if imageView.image == nil {
            pendingOriginalFailure = nil
            showErrorOverlay()
        } else {
            pendingOriginalFailure = failure
            onOriginalLoadFailed(index, failure) { [weak self] in
                self?.retryOriginalLoad()
            }
        }
    }

    private func applyRawData(_ data: Data, isOriginal: Bool, generation: UInt64) {
        let task = Task { @MainActor [weak self] in
            let decoded = await DecodedImage.decodeAsync(
                data: data,
                maxPixelSize: Self.maxViewerPixelSize
            )
            guard !Task.isCancelled, let self, self.loadGeneration == generation else { return }
            if !isOriginal && self.hasOriginalImage {
                return
            }
            guard let decoded else {
                if isOriginal {
                    self.spinner.stopAnimating()
                    self.handleOriginalFailure(.badResponse)
                }
                return
            }

            if isOriginal {
                self.rawOriginalData = data
                self.hasOriginalImage = true
                self.pendingOriginalFailure = nil
                self.onOriginalLoadCleared(self.index)
                self.onExportAvailabilityChanged(self.index, self.canExportImage)
            }
            self.spinner.stopAnimating()
            self.clearErrorOverlay()
            self.renderDecodedImage(decoded, triggerAnalysis: isOriginal, generation: generation)
        }
        if isOriginal {
            originalDecodeTask?.cancel()
            originalDecodeTask = task
        } else {
            placeholderDecodeTask?.cancel()
            placeholderDecodeTask = task
        }
    }

    private func renderDecodedImage(
        _ decoded: DecodedImage,
        triggerAnalysis: Bool,
        generation: UInt64
    ) {
        stopAnimatedPlayback()

        switch decoded {
        case .staticImage(let cgImage, _), .vectorImage(let cgImage, _):
            animatedFrames = nil
            let uiImage = UIImage(cgImage: cgImage)
            let nextPixelSize = CGSize(width: cgImage.width, height: cgImage.height)
            let shouldResetZoom = displayedPixelSize == .zero
            displayedPixelSize = nextPixelSize
            imageView.image = uiImage
            updateFittedImageGeometry(resetZoomScale: shouldResetZoom)
            if triggerAnalysis {
                analyzeImageForLiveText(uiImage, generation: generation)
            }

        case .animated(let frames, _):
            guard let first = frames.first else { return }
            animatedFrames = frames
            imageAnalysisInteraction?.analysis = nil
            let firstImage = UIImage(cgImage: first.cgImage)
            let nextPixelSize = CGSize(width: first.cgImage.width, height: first.cgImage.height)
            let shouldResetZoom = displayedPixelSize == .zero
            displayedPixelSize = nextPixelSize
            imageView.image = firstImage
            updateFittedImageGeometry(resetZoomScale: shouldResetZoom)
            startAnimatedPlaybackIfNeeded()
        }
    }

    private func startAnimatedPlaybackIfNeeded() {
        guard let frames = animatedFrames, frames.count > 1 else { return }
        guard imageView.layer.animation(forKey: Self.animatedLayerKey) == nil else { return }

        let totalDuration = frames.reduce(0.0) { $0 + $1.duration }
        guard totalDuration > 0 else { return }

        var keyTimes: [NSNumber] = []
        keyTimes.reserveCapacity(frames.count + 1)
        var elapsed = 0.0
        for frame in frames {
            keyTimes.append(NSNumber(value: elapsed / totalDuration))
            elapsed += frame.duration
        }
        keyTimes.append(1.0)

        var values: [CGImage] = frames.map(\.cgImage)
        if let first = frames.first?.cgImage {
            values.append(first)
        }

        let animation = CAKeyframeAnimation(keyPath: "contents")
        animation.values = values
        animation.keyTimes = keyTimes
        animation.duration = totalDuration
        animation.calculationMode = .discrete
        animation.repeatCount = .infinity
        animation.isRemovedOnCompletion = false
        imageView.layer.add(animation, forKey: Self.animatedLayerKey)
    }

    private func stopAnimatedPlayback() {
        imageView.layer.removeAnimation(forKey: Self.animatedLayerKey)
    }

    private func analyzeImageForLiveText(_ image: UIImage, generation: UInt64) {
        guard let analyzer = imageAnalyzer, let interaction = imageAnalysisInteraction else {
            return
        }
        analysisTask?.cancel()
        interaction.analysis = nil
        analysisTask = Task { @MainActor [weak self] in
            let config = ImageAnalyzer.Configuration([.text, .machineReadableCode, .visualLookUp])
            guard let analysis = try? await analyzer.analyze(image, configuration: config),
                  !Task.isCancelled,
                  let self,
                  self.loadGeneration == generation else {
                return
            }
            interaction.analysis = analysis
            interaction.setContentsRectNeedsUpdate()
        }
    }

    // MARK: - 几何贴合与居中

    private func updateFittedImageGeometry(resetZoomScale: Bool) {
        let boundsSize = scrollView.bounds.size
        guard boundsSize.width > 0, boundsSize.height > 0 else { return }

        let previousScale = scrollView.zoomScale
        if resetZoomScale {
            scrollView.zoomScale = 1.0
        }
        let fitted = ImageViewerPhysics.aspectFitRect(
            imagePixelSize: displayedPixelSize,
            in: boundsSize
        )
        if !resetZoomScale && previousScale > 1.0 + ImageViewerPhysics.zoomedScaleEpsilon {
            scrollView.zoomScale = 1.0
            imageView.frame = CGRect(origin: .zero, size: fitted.size)
            scrollView.contentSize = fitted.size
            scrollView.zoomScale = min(previousScale, scrollView.maximumZoomScale)
        } else {
            imageView.frame = CGRect(origin: .zero, size: fitted.size)
            scrollView.contentSize = fitted.size
        }
        centerImageViewInScrollView()
        imageAnalysisInteraction?.setContentsRectNeedsUpdate()
    }

    private func centerImageViewInScrollView() {
        let boundsSize = scrollView.bounds.size
        let contentFrame = imageView.frame
        let horizontalInset = max(0, (boundsSize.width - contentFrame.width) * 0.5)
        let verticalInset = max(0, (boundsSize.height - contentFrame.height) * 0.5)
        scrollView.contentInset = UIEdgeInsets(
            top: verticalInset,
            left: horizontalInset,
            bottom: verticalInset,
            right: horizontalInset
        )
    }

    // MARK: - 加载失败兜底视图

    private func showErrorOverlay() {
        guard errorHost == nil else { return }
        let browserURL = item.fallbackRawURL.flatMap(URL.init(string:)) ?? item.originalURL
        let overlay = UIHostingController(
            rootView: ImageViewerErrorOverlayView(
                onRetry: { [weak self] in
                    self?.loadInitialImage()
                },
                onOpenInBrowser: { [weak self] in
                    self?.onOpenExternalURL(browserURL)
                }
            )
        )
        overlay.view.backgroundColor = .clear
        overlay.view.translatesAutoresizingMaskIntoConstraints = false
        addChild(overlay)
        view.addSubview(overlay.view)
        NSLayoutConstraint.activate([
            overlay.view.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            overlay.view.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            overlay.view.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: ChogumiSpacing.xl),
            overlay.view.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -ChogumiSpacing.xl),
        ])
        overlay.didMove(toParent: self)
        errorHost = overlay
    }

    private func clearErrorOverlay() {
        guard let host = errorHost else { return }
        host.willMove(toParent: nil)
        host.view.removeFromSuperview()
        host.removeFromParent()
        errorHost = nil
    }
}

extension ImageViewerPageViewController: UIScrollViewDelegate {
    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        imageView.image != nil ? imageView : nil
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        centerImageViewInScrollView()
    }
}

extension ImageViewerPageViewController: UIGestureRecognizerDelegate {
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if let errorView = errorHost?.view, touch.view?.isDescendant(of: errorView) == true {
            return false
        }
        return true
    }
}

// MARK: - 自定义英雄浮层缩放与拖拽归位转场协调器

/// 全局图片查看器自定义转场代理：
/// - 保留 `.overFullScreen` 呈现层级，规避系统原生缩放强制 `.fullScreen` 对底层 SwiftUI 视图模型生命周期、
///   圆形裁切遮罩以及双向垂直拖拽关闭手势的破坏；
/// - 统一查询 `ChogumiTransitionPolicy.resolve(kind: .mediaViewer, ...)` 与 `ImageViewerSourceRegistry.shared`，
///   驱动可打断 `UIViewPropertyAnimator` 英雄缩放、多图滑动后精准回落对应缩略图、屏外/无源平滑降级及减弱动态 150ms 淡变。
@MainActor
private final class ChogumiImageViewerTransitionController: NSObject, UIViewControllerTransitioningDelegate {
    func animationController(
        forPresented presented: UIViewController,
        presenting: UIViewController,
        source: UIViewController
    ) -> (any UIViewControllerAnimatedTransitioning)? {
        ChogumiImageViewerTransitionAnimator(isPresenting: true)
    }

    func animationController(
        forDismissed dismissed: UIViewController
    ) -> (any UIViewControllerAnimatedTransitioning)? {
        ChogumiImageViewerTransitionAnimator(isPresenting: false)
    }
}

@MainActor
private final class ChogumiImageViewerTransitionAnimator: NSObject, UIViewControllerAnimatedTransitioning {
    private let isPresenting: Bool
    private var activeAnimator: UIViewPropertyAnimator?
    private var companionGeometryAnimator: UIViewPropertyAnimator?
    private var companionChromeAnimator: UIViewPropertyAnimator?
    private var companionChromeDelay: TimeInterval = 0

    init(isPresenting: Bool) {
        self.isPresenting = isPresenting
        super.init()
    }

    func transitionDuration(
        using transitionContext: (any UIViewControllerContextTransitioning)?
    ) -> TimeInterval {
        if UIAccessibility.isReduceMotionEnabled {
            return ChogumiHeroOverlayTransitionMetrics.reducedMotionFadeDuration
        }
        return isPresenting
            ? ChogumiHeroOverlayTransitionMetrics.openDuration
            : ChogumiHeroOverlayTransitionMetrics.closeDuration
    }

    func animateTransition(using transitionContext: any UIViewControllerContextTransitioning) {
        let animator = resolveAnimator(using: transitionContext)
        animator.startAnimation()
        companionGeometryAnimator?.startAnimation()
        if let chromeAnimator = companionChromeAnimator {
            if companionChromeDelay > 0 {
                chromeAnimator.startAnimation(afterDelay: companionChromeDelay)
            } else {
                chromeAnimator.startAnimation()
            }
        }
    }

    func interruptibleAnimator(
        using transitionContext: any UIViewControllerContextTransitioning
    ) -> any UIViewImplicitlyAnimating {
        resolveAnimator(using: transitionContext)
    }

    private func resolveAnimator(
        using transitionContext: any UIViewControllerContextTransitioning
    ) -> UIViewPropertyAnimator {
        if let activeAnimator {
            return activeAnimator
        }
        let animator = isPresenting
            ? makePresentAnimator(using: transitionContext)
            : makeDismissAnimator(using: transitionContext)
        activeAnimator = animator
        return animator
    }

    // MARK: - 展开转场（源图英雄浮层飞入 / 减弱动态与无源淡入回落）

    private func makePresentAnimator(
        using transitionContext: any UIViewControllerContextTransitioning
    ) -> UIViewPropertyAnimator {
        guard let viewer = transitionContext.viewController(forKey: .to) as? ChogumiImageViewerViewController else {
            let fallback = UIViewPropertyAnimator(
                duration: ChogumiHeroOverlayTransitionMetrics.reducedMotionFadeDuration,
                curve: .easeOut
            ) {}
            fallback.isUserInteractionEnabled = false
            fallback.addCompletion { [weak self] _ in
                self?.clearAnimators()
                transitionContext.completeTransition(!transitionContext.transitionWasCancelled)
            }
            return fallback
        }

        let containerView = transitionContext.containerView
        let finalFrame = transitionContext.finalFrame(for: viewer)
        viewer.view.frame = finalFrame.isEmpty ? containerView.bounds : finalFrame
        containerView.addSubview(viewer.view)
        viewer.view.layoutIfNeeded()

        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        let currentItem = viewer.currentItem
        let sourceSnapshot = currentItem?.sourceID.flatMap {
            ImageViewerSourceRegistry.shared.resolveSnapshot(for: $0, in: viewer.view)
        }
        let syncImage = viewer.resolveSynchronousImageForCurrentPage()
        let canUseHero = sourceSnapshot != nil && syncImage != nil
        let spec = ChogumiTransitionPolicy.resolve(
            kind: .mediaViewer,
            hasSource: canUseHero,
            reducedMotion: reduceMotion
        )

        if spec.behavior == .heroOverlayZoom,
           let snapshot = sourceSnapshot,
           let heroImage = syncImage,
           let sourceID = currentItem?.sourceID {
            viewer.seedCurrentPagePlaceholderIfNeeded(heroImage)

            let imagePixelSize = ChogumiImageViewerViewController.displayPixelSize(of: heroImage)
            let destinationRect = ImageViewerPhysics.aspectFitRect(
                imagePixelSize: imagePixelSize,
                in: viewer.view.bounds.size
            )
            let startContainerRect = snapshot.geometry.frameInContainer
            let startCornerRadius = ImageViewerPhysics.effectiveCornerRadius(for: snapshot.geometry)
            let startImageFrame = ImageViewerPhysics.sourceImageFrame(
                imagePixelSize: imagePixelSize,
                in: startContainerRect.size,
                contentMode: snapshot.geometry.contentMode
            )
            let endImageFrame = CGRect(origin: .zero, size: destinationRect.size)

            let flyingContainer = UIView(frame: startContainerRect)
            flyingContainer.clipsToBounds = true
            flyingContainer.backgroundColor = .clear
            flyingContainer.layer.cornerCurve = .continuous
            flyingContainer.layer.cornerRadius = startCornerRadius
            flyingContainer.isUserInteractionEnabled = false

            let flyingImageView = UIImageView(frame: startImageFrame)
            flyingImageView.image = heroImage
            flyingImageView.contentMode = .scaleToFill
            flyingImageView.isUserInteractionEnabled = false
            flyingContainer.addSubview(flyingImageView)
            viewer.view.insertSubview(flyingContainer, aboveSubview: viewer.transitionStageContainerView)

            viewer.transitionBackdropView.alpha = 0
            viewer.transitionTopChromeContainer.alpha = 0
            viewer.transitionBottomNoticeContainer.alpha = 0
            viewer.transitionStageContainerView.isHidden = true

            let ownerToken = viewer.sourceHideOwnerToken
            let hidesSource = snapshot.geometry.hidesSourceDuringFlight
            if hidesSource {
                ImageViewerSourceRegistry.shared.setHiddenSource(sourceID, ownerToken: ownerToken)
            }

            let timing = UISpringTimingParameters(
                dampingRatio: ChogumiHeroOverlayTransitionMetrics.openDampingRatio,
                initialVelocity: .zero
            )
            let animator = UIViewPropertyAnimator(
                duration: ChogumiHeroOverlayTransitionMetrics.openDuration,
                timingParameters: timing
            )
            animator.isUserInteractionEnabled = false
            animator.addAnimations {
                flyingContainer.frame = destinationRect
                flyingContainer.layer.cornerRadius = 0
                flyingImageView.frame = endImageFrame
                viewer.transitionBackdropView.alpha = 1
            }

            let chromeDelay = ChogumiHeroOverlayTransitionMetrics.openDuration
                * ChogumiHeroOverlayTransitionMetrics.openChromeFadeStartFraction
            let chromeDuration = max(
                0.01,
                ChogumiHeroOverlayTransitionMetrics.openDuration - chromeDelay
            )
            let chromeAnimator = UIViewPropertyAnimator(duration: chromeDuration, curve: .easeOut) {
                viewer.transitionTopChromeContainer.alpha = viewer.isTopChromeVisible ? 1 : 0
                viewer.transitionBottomNoticeContainer.alpha = 1
            }
            chromeAnimator.isUserInteractionEnabled = false
            companionChromeAnimator = chromeAnimator
            companionChromeDelay = chromeDelay

            animator.addCompletion { [weak self, weak viewer] _ in
                if chromeAnimator.state != .inactive {
                    chromeAnimator.stopAnimation(true)
                }
                flyingContainer.removeFromSuperview()
                let cancelled = transitionContext.transitionWasCancelled
                if let viewer {
                    viewer.seedCurrentPagePlaceholderIfNeeded(heroImage)
                    viewer.transitionStageContainerView.isHidden = false
                    viewer.transitionBackdropView.alpha = 1
                    viewer.transitionTopChromeContainer.alpha = viewer.isTopChromeVisible ? 1 : 0
                    viewer.transitionBottomNoticeContainer.alpha = 1
                    if cancelled {
                        viewer.view.removeFromSuperview()
                    }
                }
                if hidesSource {
                    ImageViewerSourceRegistry.shared.clearHiddenSource(ownerToken: ownerToken)
                }
                self?.clearAnimators()
                transitionContext.completeTransition(!cancelled)
                if !cancelled, UIAccessibility.isVoiceOverRunning, let viewer {
                    UIAccessibility.post(
                        notification: .screenChanged,
                        argument: viewer.closeButtonAccessibilityElement ?? viewer.view
                    )
                }
            }
            return animator
        }

        // 减弱动态效果或无可见源图/未命中同步缓存：克制交叉淡入。
        let fadeDuration = spec.behavior == .reducedCrossFade
            ? ChogumiHeroOverlayTransitionMetrics.reducedMotionFadeDuration
            : ChogumiHeroOverlayTransitionMetrics.fallbackFadeDuration
        viewer.view.alpha = 0
        let animator = UIViewPropertyAnimator(duration: fadeDuration, curve: .easeOut) {
            viewer.view.alpha = 1
        }
        animator.isUserInteractionEnabled = false
        animator.addCompletion { [weak self, weak viewer] _ in
            let cancelled = transitionContext.transitionWasCancelled
            if cancelled {
                viewer?.view.removeFromSuperview()
            } else {
                viewer?.view.alpha = 1
            }
            self?.clearAnimators()
            transitionContext.completeTransition(!cancelled)
            if !cancelled, UIAccessibility.isVoiceOverRunning, let viewer {
                UIAccessibility.post(
                    notification: .screenChanged,
                    argument: viewer.closeButtonAccessibilityElement ?? viewer.view
                )
            }
        }
        return animator
    }

    // MARK: - 关闭转场（多图实时锚点归位 / 拖拽屏外沿向退场 / 减弱动态淡出）

    private func makeDismissAnimator(
        using transitionContext: any UIViewControllerContextTransitioning
    ) -> UIViewPropertyAnimator {
        guard let viewer = transitionContext.viewController(forKey: .from) as? ChogumiImageViewerViewController else {
            let fallback = UIViewPropertyAnimator(
                duration: ChogumiHeroOverlayTransitionMetrics.reducedMotionFadeDuration,
                curve: .easeOut
            ) {}
            fallback.isUserInteractionEnabled = false
            fallback.addCompletion { [weak self] _ in
                self?.clearAnimators()
                transitionContext.completeTransition(!transitionContext.transitionWasCancelled)
            }
            return fallback
        }

        let context = viewer.consumePendingDismissContext()
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        let currentItem = viewer.currentItem
        let sourceSnapshot = currentItem?.sourceID.flatMap {
            ImageViewerSourceRegistry.shared.resolveSnapshot(for: $0, in: viewer.view)
        }

        let displayedImageAndFrame: (UIImage, CGRect)? = {
            if let live = viewer.currentDisplayedImageAndFrame(in: viewer.view) {
                return live
            }
            if let frameInWindow = context?.startFrameInWindow,
               let fallbackImage = viewer.resolveSynchronousImageForCurrentPage() {
                let converted = viewer.view.convert(frameInWindow, from: nil)
                if !converted.isNull, !converted.isInfinite,
                   converted.width > 0, converted.height > 0 {
                    return (fallbackImage, converted)
                }
            }
            return nil
        }()

        let canUseHero = sourceSnapshot != nil && displayedImageAndFrame != nil
        let spec = ChogumiTransitionPolicy.resolve(
            kind: .mediaViewer,
            hasSource: canUseHero,
            reducedMotion: reduceMotion
        )
        let ownerToken = viewer.sourceHideOwnerToken

        if spec.behavior == .heroOverlayZoom,
           let snapshot = sourceSnapshot,
           let (heroImage, startFrame) = displayedImageAndFrame,
           let sourceID = currentItem?.sourceID {
            let imagePixelSize = ChogumiImageViewerViewController.displayPixelSize(of: heroImage)
            let targetRect = snapshot.geometry.frameInContainer
            let targetCornerRadius = ImageViewerPhysics.effectiveCornerRadius(for: snapshot.geometry)
            let targetImageFrame = ImageViewerPhysics.sourceImageFrame(
                imagePixelSize: imagePixelSize,
                in: targetRect.size,
                contentMode: snapshot.geometry.contentMode
            )

            let displacement = CGVector(
                dx: targetRect.midX - startFrame.midX,
                dy: targetRect.midY - startFrame.midY
            )
            let releaseVelocity = (context?.wasDragged == true) ? (context?.releaseVelocity ?? .zero) : .zero
            let initialVelocity = ChogumiHeroOverlayTransitionMetrics.initialSpringVelocity(
                gestureVelocity: releaseVelocity,
                distance: displacement
            )

            let flyingContainer = UIView()
            flyingContainer.bounds = CGRect(origin: .zero, size: startFrame.size)
            flyingContainer.center = CGPoint(x: startFrame.midX, y: startFrame.midY)
            flyingContainer.clipsToBounds = true
            flyingContainer.backgroundColor = .clear
            flyingContainer.layer.cornerCurve = .continuous
            flyingContainer.layer.cornerRadius = 0
            flyingContainer.isUserInteractionEnabled = false

            let flyingImageView = UIImageView(frame: CGRect(origin: .zero, size: startFrame.size))
            flyingImageView.image = heroImage
            flyingImageView.contentMode = .scaleToFill
            flyingImageView.isUserInteractionEnabled = false
            flyingContainer.addSubview(flyingImageView)
            viewer.view.insertSubview(flyingContainer, aboveSubview: viewer.transitionStageContainerView)

            viewer.transitionStageContainerView.isHidden = true
            if let initialBackdropAlpha = context?.initialBackdropAlpha {
                viewer.transitionBackdropView.alpha = initialBackdropAlpha
            }

            if snapshot.geometry.hidesSourceDuringFlight {
                ImageViewerSourceRegistry.shared.setHiddenSource(sourceID, ownerToken: ownerToken)
            }

            let centerTiming = UISpringTimingParameters(
                dampingRatio: ChogumiHeroOverlayTransitionMetrics.closeDampingRatio,
                initialVelocity: initialVelocity
            )
            let animator = UIViewPropertyAnimator(
                duration: ChogumiHeroOverlayTransitionMetrics.closeDuration,
                timingParameters: centerTiming
            )
            animator.isUserInteractionEnabled = false
            animator.addAnimations {
                flyingContainer.center = CGPoint(x: targetRect.midX, y: targetRect.midY)
            }

            let geometryTiming = UISpringTimingParameters(
                dampingRatio: ChogumiHeroOverlayTransitionMetrics.closeDampingRatio,
                initialVelocity: .zero
            )
            let geometryAnimator = UIViewPropertyAnimator(
                duration: ChogumiHeroOverlayTransitionMetrics.closeDuration,
                timingParameters: geometryTiming
            )
            geometryAnimator.isUserInteractionEnabled = false
            geometryAnimator.addAnimations {
                flyingContainer.bounds = CGRect(origin: .zero, size: targetRect.size)
                flyingContainer.layer.cornerRadius = targetCornerRadius
                flyingImageView.frame = targetImageFrame
                viewer.transitionBackdropView.alpha = 0
            }
            companionGeometryAnimator = geometryAnimator

            let chromeDuration = max(
                0.01,
                ChogumiHeroOverlayTransitionMetrics.closeDuration
                    * ChogumiHeroOverlayTransitionMetrics.closeChromeFadeEndFraction
            )
            let chromeAnimator = UIViewPropertyAnimator(duration: chromeDuration, curve: .easeOut) {
                viewer.transitionTopChromeContainer.alpha = 0
                viewer.transitionBottomNoticeContainer.alpha = 0
            }
            chromeAnimator.isUserInteractionEnabled = false
            companionChromeAnimator = chromeAnimator
            companionChromeDelay = 0

            animator.addCompletion { [weak self, weak viewer] _ in
                if geometryAnimator.state != .inactive {
                    geometryAnimator.stopAnimation(true)
                }
                if chromeAnimator.state != .inactive {
                    chromeAnimator.stopAnimation(true)
                }
                flyingContainer.removeFromSuperview()
                ImageViewerSourceRegistry.shared.clearHiddenSource(ownerToken: ownerToken)
                let cancelled = transitionContext.transitionWasCancelled
                if cancelled {
                    viewer?.resetDragDismissStateAfterCancellation()
                } else {
                    viewer?.transitionBackdropView.alpha = 0
                }
                self?.clearAnimators()
                transitionContext.completeTransition(!cancelled)
                if !cancelled {
                    viewer?.restoreVoiceOverFocusAfterDismissal()
                }
            }
            return animator
        }

        // 回落关闭路径：减弱动态 150ms 淡出；拖拽且锚点离屏时延续拖动方向平滑淡出；其余场景利落淡出。
        let animator: UIViewPropertyAnimator
        if spec.behavior == .reducedCrossFade {
            animator = UIViewPropertyAnimator(
                duration: ChogumiHeroOverlayTransitionMetrics.reducedMotionFadeDuration,
                curve: .easeOut
            ) {
                viewer.transitionBackdropView.alpha = 0
                viewer.transitionTopChromeContainer.alpha = 0
                viewer.transitionBottomNoticeContainer.alpha = 0
                viewer.transitionStageContainerView.alpha = 0
            }
        } else if let context, context.wasDragged {
            let exitDirection: CGFloat = context.dragTranslation.y >= 0 ? 1 : -1
            let exitOffsetY = exitDirection * max(
                viewer.view.bounds.height * ChogumiHeroOverlayTransitionMetrics.dragExitFallbackVerticalHeightRatio,
                abs(context.dragTranslation.y) + ImageViewerPhysics.dismissDistance
            )
            let exitOffsetX = context.dragTranslation.x
                * ChogumiHeroOverlayTransitionMetrics.dragExitFallbackHorizontalMultiplier
            animator = UIViewPropertyAnimator(
                duration: ChogumiHeroOverlayTransitionMetrics.dragExitFallbackDuration,
                curve: .easeOut
            ) {
                viewer.transitionBackdropView.alpha = 0
                viewer.transitionTopChromeContainer.alpha = 0
                viewer.transitionBottomNoticeContainer.alpha = 0
                viewer.transitionStageContainerView.alpha = 0
                viewer.transitionStageContainerView.transform = CGAffineTransform(
                    translationX: exitOffsetX,
                    y: exitOffsetY
                ).scaledBy(
                    x: ImageViewerPhysics.dragScaleFloor,
                    y: ImageViewerPhysics.dragScaleFloor
                )
            }
        } else {
            animator = UIViewPropertyAnimator(
                duration: ChogumiHeroOverlayTransitionMetrics.fallbackFadeDuration,
                curve: .easeOut
            ) {
                viewer.transitionBackdropView.alpha = 0
                viewer.transitionTopChromeContainer.alpha = 0
                viewer.transitionBottomNoticeContainer.alpha = 0
                viewer.transitionStageContainerView.alpha = 0
            }
        }

        animator.isUserInteractionEnabled = false
        animator.addCompletion { [weak self, weak viewer] _ in
            let cancelled = transitionContext.transitionWasCancelled
            if cancelled {
                viewer?.resetDragDismissStateAfterCancellation()
            } else {
                ImageViewerSourceRegistry.shared.clearHiddenSource(ownerToken: ownerToken)
            }
            self?.clearAnimators()
            transitionContext.completeTransition(!cancelled)
            if !cancelled {
                viewer?.restoreVoiceOverFocusAfterDismissal()
            }
        }
        return animator
    }

    private func clearAnimators() {
        companionGeometryAnimator = nil
        companionChromeAnimator = nil
        companionChromeDelay = 0
        activeAnimator = nil
    }
}

// MARK: - 空白透传容器

private final class ImageViewerPassthroughView: UIView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }
}

// MARK: - iOS 26 液态玻璃悬浮控件（深色影院语义）

private struct ImageViewerCloseOrbButton: View {
    let onClose: @MainActor () -> Void

    var body: some View {
        Button(action: onClose) {
            Image(systemName: "xmark")
                .font(ChogumiTypography.actionPrimary)
                .foregroundStyle(.white)
                .padding(ChogumiSpacing.xs)
                .frame(
                    minWidth: ChogumiControlMetrics.circularIconSide,
                    minHeight: ChogumiControlMetrics.circularIconSide
                )
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(Text(verbatim: "关闭图片查看器"))
        .environment(\.colorScheme, .dark)
    }
}

private struct ImageViewerCounterPill: View {
    let state: ImageViewerChromeState

    var body: some View {
        if let text = state.pageCounterText {
            Text(verbatim: text)
                .font(ChogumiTypography.numericBadge)
                .foregroundStyle(.white)
                .padding(.horizontal, ChogumiSpacing.md)
                .frame(minHeight: ChogumiControlMetrics.secondaryButtonMinHeight)
                .glassEffect(.regular, in: .capsule)
                .accessibilityLabel(Text(verbatim: "第 \(state.currentIndex + 1) 张，共 \(state.totalCount) 张"))
                .environment(\.colorScheme, .dark)
        }
    }
}

private struct ImageViewerTrailingActionsCluster: View {
    let state: ImageViewerChromeState
    let onSave: @MainActor () -> Void
    let onShare: @MainActor () -> Void

    var body: some View {
        GlassEffectContainer(spacing: ChogumiSpacing.xs) {
            HStack(spacing: ChogumiSpacing.xs) {
                Button(action: onSave) {
                    Group {
                        if state.isSaving {
                            ProgressView()
                                .controlSize(.small)
                                .tint(.white)
                        } else {
                            Image(systemName: state.showsSavedCheckmark ? "checkmark" : "square.and.arrow.down")
                                .font(ChogumiTypography.actionPrimary)
                                .foregroundStyle(state.showsSavedCheckmark ? ChogumiColors.positive : .white)
                                .contentTransition(.symbolEffect(.replace))
                        }
                    }
                    .padding(ChogumiSpacing.xs)
                    .frame(
                        minWidth: ChogumiControlMetrics.circularIconSide,
                        minHeight: ChogumiControlMetrics.circularIconSide
                    )
                    .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .disabled(state.isSaving || !state.canExportCurrentImage)
                .opacity(state.canExportCurrentImage ? 1 : ChogumiControlMetrics.disabledButtonOpacity)
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel(Text(verbatim: state.showsSavedCheckmark ? "已保存到相册" : "保存到相册"))

                Button(action: onShare) {
                    Group {
                        if state.isPreparingShare {
                            ProgressView()
                                .controlSize(.small)
                                .tint(.white)
                        } else {
                            Image(systemName: "square.and.arrow.up")
                                .font(ChogumiTypography.actionPrimary)
                                .foregroundStyle(.white)
                        }
                    }
                    .padding(ChogumiSpacing.xs)
                    .frame(
                        minWidth: ChogumiControlMetrics.circularIconSide,
                        minHeight: ChogumiControlMetrics.circularIconSide
                    )
                    .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .disabled(state.isPreparingShare || !state.canExportCurrentImage)
                .opacity(state.canExportCurrentImage ? 1 : ChogumiControlMetrics.disabledButtonOpacity)
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel(Text(verbatim: "分享原图"))
            }
        }
        .environment(\.colorScheme, .dark)
    }
}

private struct ImageViewerNoticeBannerOverlay: View {
    let center: FailureNoticeCenter

    var body: some View {
        Color.clear
            .frame(height: center.current == nil ? 0 : 96)
            .allowsHitTesting(false)
            .failureNoticeHost(center)
            .environment(\.colorScheme, .dark)
    }
}

private struct ImageViewerErrorOverlayView: View {
    let onRetry: @MainActor () -> Void
    let onOpenInBrowser: @MainActor () -> Void

    var body: some View {
        VStack(spacing: ChogumiSpacing.md) {
            Image(systemName: "photo.badge.exclamationmark")
                .font(ChogumiTypography.heroTitle)
                .foregroundStyle(.white.opacity(0.75))
                .accessibilityHidden(true)

            Text(verbatim: "图片加载失败")
                .font(ChogumiTypography.sectionTitle)
                .foregroundStyle(.white)

            HStack(spacing: ChogumiSpacing.sm) {
                ChogumiSecondaryButton("重试", systemImage: "arrow.clockwise", variant: .glass, action: onRetry)
                ChogumiSecondaryButton("浏览器打开", systemImage: "safari", variant: .glass, action: onOpenInBrowser)
            }
        }
        .padding(ChogumiSpacing.lg)
        .environment(\.colorScheme, .dark)
    }
}
