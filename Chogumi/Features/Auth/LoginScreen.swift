import ChogumiModel
import ChogumiNetRoute
import ChogumiUI
import SwiftUI
import UIKit

/// 非 `@Observable` 的键盘测量运行时容器：隔离软键盘通知帧排队合并与防抖状态机内部记账，
/// 仅在实际展示重叠高度变化且退栈后再写回视图 `@State`，杜绝第三方输入法 XPC 握手期间同步重排死锁。
@MainActor
private final class LoginKeyboardRuntime {
    var overlapState = LoginKeyboardOverlapState()
    var settleTask: Task<Void, Never>?
    var latestQueuedRawOverlap: CGFloat?
    var isKeyboardFlushScheduled = false
    var isActive = true
}

private enum LoginScreenMetrics {
    static let wordmarkBaseSize: CGFloat = 44
    static let wordmarkMinScale: CGFloat = 0.75
    static let topBarReservedHeight: CGFloat = ChogumiControlMetrics.circularIconSide + ChogumiSpacing.xs * 2
    static let fieldMinHeight: CGFloat = ChogumiControlMetrics.primaryButtonMinHeight
    static let captchaRowMinHeight: CGFloat = ChogumiControlMetrics.searchCloseCircleSide
    static let captchaTileSize = CGSize(width: 108, height: 40)
    static let fieldBackgroundOpacity: Double = 0.72
    static let statusBannerBackgroundOpacity: Double = 0.88
}

/// 原墙登录页：
/// - 底层为缓慢斜向持续漂移的当季新番封面墙（忽略软键盘安全区，展开表单与提交期间不暂停、不糊成色块）；
/// - 顶部返回与网络入口独立隔离软键盘安全区，底部由 `ExpandingGlassActionCluster` 驱动主登录面板与「其他方式」向上菜单；
/// - 全部校验与认证报错内联展示于面板/动作区，不弹窗也不阻塞浏览器或游客退出。
struct LoginScreen: View {
    private enum FocusField: Hashable {
        case email
        case password
        case captcha
        case accessToken
    }

    private enum AccessibilityAnchor: Hashable {
        case panelHeading
        case primaryTrigger
    }

    private struct PanelNoticeAnimationKey: Equatable {
        let message: String?
        let showsDirectHint: Bool
    }

    let container: AppContainer
    let containerSafeAreaInsets: EdgeInsets
    let fullViewportRect: CGRect
    let startsWithProductIntro: Bool
    let onDismiss: @MainActor () -> Void

    @State private var coverWall: CoverWallDataSource
    @State private var model: AuthFlowModel
    @State private var introModel: ProductIntroModel
    @State private var isNetworkSettingsPresented = false
    @State private var networkSheetSourceID: ChogumiTransitionSourceID?
    @State private var routeModeBeforeNetworkSheet: RouteMode?
    @State private var keyboardRuntime = LoginKeyboardRuntime()
    @State private var focusGroup = ChogumiFormFocusGroup<FocusField>()
    @State private var effectiveKeyboardOverlap: CGFloat = 0
    @Namespace private var sheetTransitionNamespace

    private var globeNetworkSourceID: ChogumiTransitionSourceID {
        .sheetTrigger(surface: "login", id: "globe")
    }

    private var directHintNetworkSourceID: ChogumiTransitionSourceID {
        .sheetTrigger(surface: "login", id: "direct-hint")
    }

    @AccessibilityFocusState private var accessibilityFocus: AccessibilityAnchor?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @Environment(\.scenePhase) private var scenePhase
    @ScaledMetric(relativeTo: .largeTitle) private var wordmarkSize: CGFloat = LoginScreenMetrics.wordmarkBaseSize

    init(
        container: AppContainer,
        containerSafeAreaInsets: EdgeInsets = EdgeInsets(),
        fullViewportRect: CGRect = .zero,
        startsWithProductIntro: Bool = false,
        onDismiss: @escaping @MainActor () -> Void
    ) {
        self.container = container
        self.containerSafeAreaInsets = containerSafeAreaInsets
        self.fullViewportRect = fullViewportRect
        self.startsWithProductIntro = startsWithProductIntro
        self.onDismiss = onDismiss
        self._coverWall = State(initialValue: CoverWallDataSource(container: container))
        self._model = State(initialValue: AuthFlowModel(container: container))
        self._introModel = State(
            initialValue: ProductIntroModel(
                startsWithIntro: startsWithProductIntro,
                onMarkSeen: {
                    container.markProductIntroSeen()
                }
            )
        )
    }

    private var secondaryMenuItems: [ExpandingGlassMenuItem] {
        [
            ExpandingGlassMenuItem(
                id: "browser-oauth",
                title: "浏览器授权",
                systemImage: "safari"
            ) {
                dismissKeyboard()
                model.signInWithBrowserOAuth()
            },
            ExpandingGlassMenuItem(
                id: "access-token",
                title: "Access Token",
                systemImage: "key"
            ) {
                dismissKeyboard()
                model.switchToTokenMode()
            },
        ]
    }

    private var primaryExpandedBinding: Binding<Bool> {
        Binding(
            get: { introModel.isLogin && model.isPanelExpanded },
            set: { expanded in
                if expanded {
                    if introModel.isInIntro {
                        introModel.advanceNext()
                        return
                    }
                    guard introModel.isLogin else { return }
                    guard !(model.isSubmitting && !model.isPanelExpanded) else { return }
                    model.openPrimaryPanel()
                } else {
                    dismissKeyboard()
                    model.collapsePanel()
                }
            }
        )
    }

    private var coverWallPresentationMode: CoverWallPresentationMode {
        switch introModel.phase {
        case .intro:
            return .hidden
        case .landing:
            return .assembling(startedAt: introModel.landingStartedAt ?? Date())
        case .login:
            return .resting
        }
    }

    private var resolvedViewportSize: CGSize {
        if fullViewportRect.width > 0, fullViewportRect.height > 0 {
            return fullViewportRect.size
        }
        return ProductIntroPolicy.referenceCanvasSize
    }

    private var bottomActionClusterReservedHeight: CGFloat {
        CoverWallMotionPolicy.resolvedBottomStageInset(
            containerBottomSafeArea: containerSafeAreaInsets.bottom,
            effectiveKeyboardOverlap: 0
        ) + ChogumiSpacing.sm + ExpandingGlassClusterLayout.collapsedControlHeight
    }

    private var resolvedWordmarkCenterY: CGFloat {
        let topLimit = containerSafeAreaInsets.top + LoginScreenMetrics.topBarReservedHeight
        let bottomLimit = resolvedViewportSize.height - bottomActionClusterReservedHeight
        let headerMidY = (topLimit + bottomLimit) * 0.5
        // `wordmarkHeader` 内「Chogumi」位于顶部，「bgm.tv」与 4pt 间距在其下方，偏移约 11pt 使两处字标精确重合。
        return headerMidY - 11
    }

    private var showsLoginWordmark: Bool {
        !model.isPanelExpanded && introModel.landingWordmarkRevealed
    }

    private var activeSecondaryMenuItems: [ExpandingGlassMenuItem] {
        introModel.landingSecondaryRevealed ? secondaryMenuItems : []
    }

    private var backButtonSystemImage: String {
        if model.isPanelExpanded {
            return "chevron.down"
        }
        return "chevron.left"
    }

    private var backButtonAccessibilityLabel: String {
        if model.isMoreMenuExpanded {
            return "收起其他登录方式"
        }
        if model.isPanelExpanded {
            return "收起登录面板"
        }
        return "返回"
    }

    private var panelNoticeAnimationKey: PanelNoticeAnimationKey {
        PanelNoticeAnimationKey(
            message: panelNoticeText,
            showsDirectHint: shouldShowPanelDirectHint
        )
    }

    var body: some View {
        ZStack {
            LoginCoverWallView(
                coverRawURLs: coverWall.coverRawURLs,
                coverQuality: coverWall.coverQuality,
                presentationMode: coverWallPresentationMode
            )
            .contentShape(Rectangle())
            .onTapGesture(perform: handleBackdropTap)
            .ignoresSafeArea(.keyboard, edges: .bottom)
            .zIndex(0)

            if !introModel.isLogin {
                ProductIntroStage(
                    model: introModel,
                    coverRawURLs: coverWall.coverRawURLs,
                    coverQuality: coverWall.coverQuality,
                    wordmarkCenterY: resolvedWordmarkCenterY,
                    bottomReservedHeight: bottomActionClusterReservedHeight
                )
                .ignoresSafeArea(.keyboard, edges: .bottom)
                .zIndex(1)
            }

            VStack(spacing: 0) {
                Spacer(minLength: ChogumiSpacing.xs)

                if !model.isPanelExpanded {
                    wordmarkHeader
                        .opacity(showsLoginWordmark ? 1 : 0)
                        .offset(y: (showsLoginWordmark || reduceMotion) ? 0 : 10)
                        .animation(
                            ProductIntroMotion.enterAnimation(
                                duration: ProductIntroMotion.landingWordmarkDuration,
                                reducedMotion: reduceMotion
                            ),
                            value: showsLoginWordmark
                        )
                        .transition(.opacity)
                        .allowsHitTesting(false)
                        .accessibilityHidden(!showsLoginWordmark)
                    Spacer(minLength: ChogumiSpacing.md)
                }

                if !model.isPanelExpanded && introModel.isLogin {
                    collapsedStatusBanner
                }

                ExpandingGlassActionCluster(
                    isPrimaryExpanded: primaryExpandedBinding,
                    isSecondaryExpanded: $model.isMoreMenuExpanded,
                    secondaryItems: activeSecondaryMenuItems,
                    secondaryTriggerLabel: "其他方式",
                    secondaryTriggerSystemImage: "ellipsis",
                    cancelTitle: "取消",
                    onPrimaryCollapse: {
                        dismissKeyboard()
                        model.collapsePanel()
                    },
                    primaryTrigger: {
                        ZStack {
                            Text(verbatim: ProductIntroCopy.continueTitle)
                                .font(ChogumiTypography.actionPrimary)
                                .foregroundStyle(ChogumiColors.inkPrimary)
                                .opacity(introModel.landingLoginLabelRevealed ? 0 : 1)
                                .accessibilityHidden(introModel.landingLoginLabelRevealed)

                            HStack(spacing: ChogumiSpacing.xs) {
                                if model.isSubmitting && !model.isPanelExpanded {
                                    ProgressView()
                                        .controlSize(.small)
                                        .tint(ChogumiColors.inkPrimary)
                                } else {
                                    Image(systemName: "person.crop.circle")
                                        .font(ChogumiTypography.actionPrimary)
                                        .foregroundStyle(ChogumiColors.inkPrimary)
                                        .accessibilityHidden(true)
                                }
                                Text(verbatim: model.isSubmitting && !model.isPanelExpanded ? "正在授权" : "登录 bgm.tv 账号")
                                    .font(ChogumiTypography.actionPrimary)
                                    .foregroundStyle(ChogumiColors.inkPrimary)
                            }
                            .opacity(introModel.landingLoginLabelRevealed ? 1 : 0)
                            .accessibilityHidden(!introModel.landingLoginLabelRevealed)
                        }
                        .frame(maxWidth: .infinity)
                        .animation(
                            ChogumiMotion.resolved(ChogumiMotion.enter, reducedMotion: reduceMotion),
                            value: introModel.landingLoginLabelRevealed
                        )
                        .accessibilityFocused($accessibilityFocus, equals: .primaryTrigger)
                    },
                    primaryPanel: { innerRadius in
                        expandedPanel(innerRadius: innerRadius)
                    }
                )
                .disabled(introModel.isLanding)
                .opacity(introModel.isChromeRevealed ? 1 : 0)
                .animation(
                    ChogumiMotion.resolved(ChogumiMotion.enter, reducedMotion: reduceMotion),
                    value: introModel.isChromeRevealed
                )
                .animation(
                    ChogumiMotion.resolved(ChogumiMotion.enter, reducedMotion: reduceMotion),
                    value: introModel.landingSecondaryRevealed
                )
                .padding(.horizontal, ChogumiSpacing.md)
                .padding(.bottom, ChogumiSpacing.sm)
            }
            .padding(.top, containerSafeAreaInsets.top + LoginScreenMetrics.topBarReservedHeight)
            .padding(.leading, containerSafeAreaInsets.leading)
            .padding(.trailing, containerSafeAreaInsets.trailing)
            .padding(
                .bottom,
                CoverWallMotionPolicy.resolvedBottomStageInset(
                    containerBottomSafeArea: containerSafeAreaInsets.bottom,
                    effectiveKeyboardOverlap: effectiveKeyboardOverlap
                )
            )
            .ignoresSafeArea(.keyboard, edges: .bottom)
            .animation(
                ChogumiMotion.resolved(
                    model.isPanelExpanded ? ChogumiMotion.enter : ChogumiMotion.exit,
                    reducedMotion: reduceMotion
                ),
                value: model.isPanelExpanded
            )
            .animation(
                ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion),
                value: panelNoticeAnimationKey
            )
            .zIndex(2)

            VStack(spacing: 0) {
                topBar
                Spacer(minLength: 0)
            }
            .padding(.top, containerSafeAreaInsets.top)
            .padding(.leading, containerSafeAreaInsets.leading)
            .padding(.trailing, containerSafeAreaInsets.trailing)
            .ignoresSafeArea(.keyboard, edges: .bottom)
            .zIndex(3)
        }
        .onAppear {
            keyboardRuntime.isActive = true
            syncWallTileSizeForIntro()
            introModel.startIfNeeded(
                reducedMotion: reduceMotion,
                voiceOverRunning: voiceOverEnabled,
                isSceneActive: scenePhase == .active
            )
        }
        .task {
            coverWall.start()
            model.startObservingLoginErrors()
        }
        .onDisappear {
            keyboardRuntime.isActive = false
            keyboardRuntime.latestQueuedRawOverlap = nil
            keyboardRuntime.settleTask?.cancel()
            keyboardRuntime.settleTask = nil
            dismissKeyboard()
            introModel.stopAll()
            coverWall.stop()
            model.cancelAll()
            model.abandonIfUnauthenticated()
        }
        .onChange(of: fullViewportRect.size) { _, _ in
            syncWallTileSizeForIntro()
        }
        .onChange(of: reduceMotion) { _, newValue in
            introModel.updateEnvironment(
                reducedMotion: newValue,
                voiceOverRunning: voiceOverEnabled,
                isSceneActive: scenePhase == .active
            )
        }
        .onChange(of: voiceOverEnabled) { _, newValue in
            introModel.updateEnvironment(
                reducedMotion: reduceMotion,
                voiceOverRunning: newValue,
                isSceneActive: scenePhase == .active
            )
        }
        .onChange(of: introModel.phase) { previous, current in
            if previous == .landing, current == .login {
                accessibilityFocus = .primaryTrigger
            }
        }
        .onChange(of: container.isAuthenticated) { _, authenticated in
            if authenticated {
                introModel.handleAuthenticated()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { notification in
            enqueueKeyboardOverlap(from: notification)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            enqueueRawKeyboardOverlap(0)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIScene.willDeactivateNotification)) { _ in
            handleSceneWillDeactivate()
        }
        .onChange(of: scenePhase) { _, phase in
            introModel.updateEnvironment(
                reducedMotion: reduceMotion,
                voiceOverRunning: voiceOverEnabled,
                isSceneActive: phase == .active
            )
            if phase != .active {
                handleSceneWillDeactivate()
            }
        }
        .onChange(of: model.isPanelExpanded) { _, expanded in
            if expanded {
                if model.panelMode == .password {
                    model.loadCaptchaIfNeeded()
                }
                accessibilityFocus = .panelHeading
            } else {
                dismissKeyboard()
                accessibilityFocus = .primaryTrigger
            }
        }
        .onChange(of: model.panelMode) { _, mode in
            if model.isPanelExpanded && mode == .password {
                model.loadCaptchaIfNeeded()
            }
        }
        .sheet(isPresented: $isNetworkSettingsPresented, onDismiss: handleNetworkSettingsDismissed) {
            NavigationStack {
                SettingsNetworkView(container: container, presentsCloseButton: true)
            }
            .preferredColorScheme(container.preferredColorScheme)
            .tint(ChogumiColors.accent)
            .environment(\.chogumiThemePalette, container.themePalette)
            .chogumiAnchoredSheetTransition(
                sourceID: networkSheetSourceID,
                in: sheetTransitionNamespace
            )
        }
    }

    private func handleBackdropTap() {
        guard introModel.isLogin else { return }
        if focusGroup.hasActiveResponder || effectiveKeyboardOverlap > 0.5 {
            dismissKeyboard()
        } else if model.isMoreMenuExpanded {
            let exitAnim = ChogumiMotion.resolved(ChogumiMotion.exit, reducedMotion: reduceMotion)
            withAnimation(exitAnim) {
                model.isMoreMenuExpanded = false
            }
        }
    }

    private func syncWallTileSizeForIntro() {
        let engine = CoverWallLayoutEngine(
            columnCount: 3,
            columnSpacing: ChogumiSpacing.sm,
            tileSpacing: ChogumiSpacing.sm,
            tileAspectRatio: 1.42,
            tiltDegrees: -8
        )
        let overscan = engine.overscanSize(for: resolvedViewportSize)
        introModel.updateWallTileSize(engine.tileSize(forContainerWidth: overscan.width))
    }

    private var topBar: some View {
        let showsNetworkEntry = container.netRouteController.capabilities.showsLoginNetworkEntry
        let topRightWidth: CGFloat = introModel.landingSkipNarrowed
            ? ChogumiControlMetrics.circularIconSide
            : 68
        let topRightOpacity: Double = if introModel.landingSkipNarrowed {
            showsNetworkEntry ? 1 : 0
        } else {
            introModel.isChromeRevealed ? 1 : 0
        }
        let topRightInteractive = introModel.isInIntro || (introModel.isLogin && showsNetworkEntry)

        return HStack {
            Button(action: handleBackTap) {
                SwiftUI.Label {
                    Text(verbatim: backButtonAccessibilityLabel)
                } icon: {
                    Image(systemName: backButtonSystemImage)
                }
                .labelStyle(.iconOnly)
                .font(ChogumiTypography.actionPrimary)
                .foregroundStyle(ChogumiColors.inkPrimary)
                .frame(
                    width: ChogumiControlMetrics.circularIconSide,
                    height: ChogumiControlMetrics.circularIconSide
                )
                .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .scaleEffect((introModel.landingBackRevealed || reduceMotion) ? 1.0 : 0.80)
            .opacity(introModel.landingBackRevealed ? 1 : 0)
            .allowsHitTesting(introModel.isLogin)
            .accessibilityHidden(!introModel.isLogin)
            .animation(
                ChogumiMotion.resolved(ChogumiMotion.enter, reducedMotion: reduceMotion),
                value: introModel.landingBackRevealed
            )

            Spacer(minLength: 0)

            Button(action: handleTopRightTap) {
                ZStack {
                    Text(verbatim: ProductIntroCopy.skipTitle)
                        .font(ChogumiTypography.actionSecondary)
                        .foregroundStyle(ChogumiColors.inkPrimary)
                        .opacity(introModel.landingSkipNarrowed ? 0 : 1)
                        .accessibilityHidden(introModel.landingSkipNarrowed)

                    SwiftUI.Label {
                        Text(verbatim: "网络设置")
                    } icon: {
                        Image(systemName: "globe")
                    }
                    .labelStyle(.iconOnly)
                    .font(ChogumiTypography.actionPrimary)
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .opacity(introModel.landingGlobeRevealed ? 1 : 0)
                    .accessibilityHidden(!introModel.landingGlobeRevealed)
                }
                .frame(
                    width: topRightWidth,
                    height: ChogumiControlMetrics.circularIconSide
                )
                .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .capsule)
            .opacity(topRightOpacity)
            .allowsHitTesting(topRightInteractive)
            .accessibilityHidden(!topRightInteractive)
            .chogumiZoomSource(
                id: globeNetworkSourceID,
                in: sheetTransitionNamespace,
                cornerRadius: ChogumiControlMetrics.circularIconSide / 2
            )
            .animation(
                ChogumiMotion.resolved(ChogumiMotion.enter, reducedMotion: reduceMotion),
                value: introModel.landingSkipNarrowed
            )
            .animation(
                ChogumiMotion.resolved(ChogumiMotion.enter, reducedMotion: reduceMotion),
                value: introModel.landingGlobeRevealed
            )
            .animation(
                ChogumiMotion.resolved(ChogumiMotion.enter, reducedMotion: reduceMotion),
                value: introModel.isChromeRevealed
            )
        }
        .padding(.horizontal, ChogumiSpacing.md)
        .padding(.top, ChogumiSpacing.xs)
    }

    private func handleTopRightTap() {
        if introModel.isInIntro {
            introModel.skipToLanding()
            return
        }
        guard introModel.isLogin,
              container.netRouteController.capabilities.showsLoginNetworkEntry else {
            return
        }
        openNetworkSettings(source: globeNetworkSourceID)
    }

    private func openNetworkSettings(source: ChogumiTransitionSourceID) {
        dismissKeyboard()
        networkSheetSourceID = source
        routeModeBeforeNetworkSheet = container.netRouteController.mode
        isNetworkSettingsPresented = true
    }

    private func handleNetworkSettingsDismissed() {
        networkSheetSourceID = nil
        if !focusGroup.hasActiveResponder, effectiveKeyboardOverlap != 0 {
            keyboardRuntime.latestQueuedRawOverlap = nil
            keyboardRuntime.overlapState.resetForSceneDeactivation()
            effectiveKeyboardOverlap = 0
        }
        let previousMode = routeModeBeforeNetworkSheet
        routeModeBeforeNetworkSheet = nil
        if let previousMode,
           previousMode != container.netRouteController.mode,
           model.isPanelExpanded,
           model.panelMode == .password,
           model.captchaState.failureOrNil != nil {
            model.refreshCaptcha()
        }
    }

    private func handleBackTap() {
        guard introModel.isLogin else { return }
        let anim = ChogumiMotion.resolved(ChogumiMotion.exit, reducedMotion: reduceMotion)
        dismissKeyboard()
        withAnimation(anim) {
            model.handleBackAction(onDismiss: onDismiss)
        }
    }

    private var wordmarkHeader: some View {
        VStack(spacing: ChogumiSpacing.xxs) {
            Text(verbatim: "Chogumi")
                .font(.system(size: wordmarkSize, weight: .semibold, design: .default))
                .foregroundStyle(ChogumiColors.inkPrimary)
                .lineLimit(1)
                .minimumScaleFactor(LoginScreenMetrics.wordmarkMinScale)

            Text(verbatim: "bgm.tv")
                .font(ChogumiTypography.meta)
                .foregroundStyle(ChogumiColors.inkSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, ChogumiSpacing.lg)
    }

    private var collapsedNoticeText: String? {
        if let failure = model.authFailure {
            return failure.userMessage
        }
        return model.validationIssue?.displayMessage
    }

    private var panelNoticeText: String? {
        if let failure = model.authFailure {
            return failure.userMessage
        }
        if let issue = model.validationIssue {
            return issue.displayMessage
        }
        if model.panelMode == .password, let captchaFailure = model.captchaState.failureOrNil {
            return captchaFailure.userMessage
        }
        return nil
    }

    private var shouldShowCollapsedDirectHint: Bool {
        guard container.netRouteController.showsDirectHintOnUnreachable else { return false }
        if let failure = model.authFailure,
           container.netRouteController.isLikelyConnectivityFailure(failure) {
            return true
        }
        if let rawError = model.lastRawError,
           container.netRouteController.isLikelyConnectivityFailure(rawError) {
            return true
        }
        return false
    }

    private var shouldShowPanelDirectHint: Bool {
        guard container.netRouteController.showsDirectHintOnUnreachable else { return false }
        if let failure = model.authFailure,
           container.netRouteController.isLikelyConnectivityFailure(failure) {
            return true
        }
        if model.panelMode == .password,
           let captchaFailure = model.captchaState.failureOrNil,
           container.netRouteController.isLikelyConnectivityFailure(captchaFailure) {
            return true
        }
        if let rawError = model.lastRawError,
           container.netRouteController.isLikelyConnectivityFailure(rawError) {
            return true
        }
        return false
    }

    @ViewBuilder
    private var collapsedStatusBanner: some View {
        let message = collapsedNoticeText
        let showHint = shouldShowCollapsedDirectHint
        if (message != nil && !(message ?? "").isEmpty) || showHint {
            let bannerShape = ChogumiCornerShape(radius: ChogumiRadius.md)
            VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                if let errorMessage = message, !errorMessage.isEmpty {
                    HStack(spacing: ChogumiSpacing.xs) {
                        Image(systemName: "exclamationmark.circle.fill")
                            .font(ChogumiTypography.body.weight(.semibold))
                            .foregroundStyle(ChogumiColors.danger)
                            .accessibilityHidden(true)

                        Text(verbatim: errorMessage)
                            .font(ChogumiTypography.meta)
                            .foregroundStyle(ChogumiColors.inkPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                if showHint {
                    directConnectivityHintButton
                }
            }
            .padding(.horizontal, ChogumiSpacing.sm)
            .padding(.vertical, ChogumiSpacing.xs)
            .background {
                bannerShape
                    .fill(ChogumiColors.elevated.opacity(LoginScreenMetrics.statusBannerBackgroundOpacity))
                    .strokeBorder(
                        ChogumiColors.strokeSubtle,
                        lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                    )
            }
            .padding(.horizontal, ChogumiSpacing.md)
            .padding(.bottom, ChogumiSpacing.sm)
        }
    }

    private func expandedPanel(innerRadius: CGFloat) -> some View {
        IntrinsicHeightScrollLayout {
            ScrollView(.vertical) {
                expandedPanelContent(innerRadius: innerRadius)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.never)
            .ignoresSafeArea(.keyboard)
        }
    }

    @ViewBuilder
    private func expandedPanelContent(innerRadius: CGFloat) -> some View {
        switch model.panelMode {
        case .password:
            passwordPanel(innerRadius: innerRadius)
        case .token:
            tokenPanel(innerRadius: innerRadius)
        }
    }

    private func loginInputWell<Content: View>(
        radius: CGFloat,
        minHeight: CGFloat = LoginScreenMetrics.fieldMinHeight,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let fieldShape = ChogumiCornerShape(radius: radius)

        return content()
            .frame(minHeight: minHeight)
            .background {
                fieldShape
                    .fill(ChogumiColors.elevated.opacity(LoginScreenMetrics.fieldBackgroundOpacity))
                    .strokeBorder(
                        ChogumiColors.strokeSubtle,
                        lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                    )
            }
    }

    private func passwordPanel(innerRadius: CGFloat) -> some View {
        let captchaRadius = ChogumiRadius.concentric(outer: innerRadius, padding: ChogumiSpacing.xxs)

        return VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
            Text(verbatim: "登录 bgm.tv 账号")
                .font(ChogumiTypography.sectionTitle)
                .foregroundStyle(ChogumiColors.inkPrimary)
                .accessibilityFocused($accessibilityFocus, equals: .panelHeading)

            loginInputWell(radius: innerRadius) {
                ChogumiFormTextField(
                    text: $model.email,
                    prompt: "邮箱地址",
                    fieldID: .email,
                    focusGroup: focusGroup,
                    configuration: .resolve(.email),
                    keyboardType: .emailAddress,
                    textContentType: .emailAddress,
                    returnKeyType: .next,
                    leadingInset: ChogumiSpacing.sm,
                    trailingInset: ChogumiSpacing.sm,
                    minHeight: LoginScreenMetrics.fieldMinHeight,
                    onEditingBegan: noteCredentialFieldEditingBegan,
                    onReturn: {
                        focusGroup.focus(.password)
                    }
                )
            }

            loginInputWell(radius: innerRadius) {
                HStack(spacing: ChogumiSpacing.xs) {
                    ChogumiFormTextField(
                        text: $model.password,
                        prompt: "密码",
                        fieldID: .password,
                        focusGroup: focusGroup,
                        configuration: .resolve(.password(isRevealed: model.isPasswordRevealed)),
                        keyboardType: .default,
                        textContentType: .password,
                        returnKeyType: .next,
                        leadingInset: ChogumiSpacing.sm,
                        trailingInset: 0,
                        minHeight: LoginScreenMetrics.fieldMinHeight,
                        onEditingBegan: noteCredentialFieldEditingBegan,
                        onReturn: {
                            focusGroup.focus(.captcha)
                        }
                    )

                    Button(action: togglePasswordVisibility) {
                        Image(systemName: model.isPasswordRevealed ? "eye.slash" : "eye")
                            .font(ChogumiTypography.actionSecondary)
                            .foregroundStyle(ChogumiColors.inkSecondary)
                            .frame(
                                width: ChogumiControlMetrics.circularIconSide,
                                height: ChogumiControlMetrics.circularIconSide
                            )
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(
                        Text(verbatim: model.isPasswordRevealed ? "隐藏密码" : "显示密码")
                    )
                }
                .padding(.trailing, ChogumiSpacing.xxs)
            }

            loginInputWell(
                radius: innerRadius,
                minHeight: LoginScreenMetrics.captchaRowMinHeight
            ) {
                HStack(spacing: ChogumiSpacing.xs) {
                    ChogumiFormTextField(
                        text: $model.captcha,
                        prompt: "验证码",
                        fieldID: .captcha,
                        focusGroup: focusGroup,
                        configuration: .resolve(.captcha),
                        keyboardType: .default,
                        textContentType: nil,
                        returnKeyType: .go,
                        leadingInset: ChogumiSpacing.sm,
                        trailingInset: 0,
                        minHeight: LoginScreenMetrics.captchaRowMinHeight,
                        onEditingBegan: noteCredentialFieldEditingBegan,
                        onReturn: {
                            dismissKeyboard()
                            model.submitPasswordLogin()
                        }
                    )

                    captchaTile(cornerRadius: captchaRadius)
                        .padding(ChogumiSpacing.xxs)
                }
            }

            inlineErrorNotice

            submitCapsule(title: "登录", loadingTitle: "登录中", systemImage: "person.crop.circle") {
                dismissKeyboard()
                model.submitPasswordLogin()
            }
        }
    }

    private func noteCredentialFieldEditingBegan() {
        keyboardRuntime.overlapState.noteFieldFocused()
    }

    private func togglePasswordVisibility() {
        if focusGroup.activeField == .password {
            keyboardRuntime.overlapState.beginResponderHandoff(now: ProcessInfo.processInfo.systemUptime)
        }
        model.isPasswordRevealed.toggle()
    }

    private func tokenPanel(innerRadius: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
            Text(verbatim: "使用 Access Token 登录")
                .font(ChogumiTypography.sectionTitle)
                .foregroundStyle(ChogumiColors.inkPrimary)
                .accessibilityFocused($accessibilityFocus, equals: .panelHeading)

            if !model.isOAuthConfigured {
                Text(verbatim: "当前构建未配置 OAuth 应用凭据，仅支持 Access Token 登录。")
                    .font(ChogumiTypography.meta)
                    .foregroundStyle(ChogumiColors.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            loginInputWell(radius: innerRadius) {
                ChogumiFormTextField(
                    text: $model.accessToken,
                    prompt: "粘贴 bgm.tv Access Token",
                    fieldID: .accessToken,
                    focusGroup: focusGroup,
                    configuration: .resolve(.accessToken),
                    keyboardType: .default,
                    textContentType: nil,
                    returnKeyType: .go,
                    leadingInset: ChogumiSpacing.sm,
                    trailingInset: ChogumiSpacing.sm,
                    minHeight: LoginScreenMetrics.fieldMinHeight,
                    onEditingBegan: noteCredentialFieldEditingBegan,
                    onReturn: {
                        dismissKeyboard()
                        model.submitAccessToken()
                    }
                )
            }

            inlineErrorNotice

            submitCapsule(title: "验证并登录", loadingTitle: "验证中", systemImage: "key") {
                dismissKeyboard()
                model.submitAccessToken()
            }
        }
    }

    private func captchaTile(cornerRadius: CGFloat) -> some View {
        let shape = ChogumiCornerShape(radius: cornerRadius)

        return Button {
            model.refreshCaptcha()
        } label: {
            Group {
                switch model.captchaState {
                case .pending:
                    ProgressView()
                        .controlSize(.small)
                        .tint(ChogumiColors.inkSecondary)

                case .ready(let payload, _):
                    DecodedRawDataImage(data: payload.imageData) { image in
                        image
                            .resizable()
                            .scaledToFit()
                    } placeholder: {
                        ProgressView()
                            .controlSize(.small)
                            .tint(ChogumiColors.inkSecondary)
                    }

                case .failed:
                    SwiftUI.Label {
                        Text(verbatim: "重试")
                    } icon: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .font(ChogumiTypography.actionCompact)
                    .foregroundStyle(ChogumiColors.inkSecondary)
                }
            }
            .frame(
                width: LoginScreenMetrics.captchaTileSize.width,
                height: LoginScreenMetrics.captchaTileSize.height
            )
            .background(
                model.captchaState.valueOrNil != nil ? ChogumiColors.captchaPaperBacking : ChogumiColors.surface,
                in: shape
            )
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(
                    ChogumiColors.strokeSubtle,
                    lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                )
            }
        }
        .buttonStyle(.plain)
        .disabled(model.isCaptchaPending || model.isSubmitting)
        .accessibilityLabel(Text(verbatim: "刷新图片验证码"))
    }

    @ViewBuilder
    private var inlineErrorNotice: some View {
        let message = panelNoticeText
        let showHint = shouldShowPanelDirectHint
        if (message != nil && !(message ?? "").isEmpty) || showHint {
            VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                if let errorMessage = message, !errorMessage.isEmpty {
                    HStack(alignment: .top, spacing: ChogumiSpacing.xs) {
                        Image(systemName: "exclamationmark.circle.fill")
                            .font(ChogumiTypography.meta.weight(.semibold))
                            .foregroundStyle(ChogumiColors.danger)
                            .accessibilityHidden(true)

                        Text(verbatim: errorMessage)
                            .font(ChogumiTypography.meta)
                            .foregroundStyle(ChogumiColors.danger)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                if showHint {
                    directConnectivityHintButton
                }
            }
            .transition(.opacity)
        }
    }

    private var directConnectivityHintButton: some View {
        Button {
            openNetworkSettings(source: directHintNetworkSourceID)
        } label: {
            HStack(spacing: ChogumiSpacing.xs) {
                Image(systemName: "globe")
                    .font(ChogumiTypography.meta.weight(.semibold))
                    .foregroundStyle(ChogumiColors.accent)
                    .accessibilityHidden(true)

                Text(verbatim: "连不上 bgm.tv，可以试试直连")
                    .font(ChogumiTypography.meta)
                    .fontWeight(.medium)
                    .foregroundStyle(ChogumiColors.accent)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: "chevron.right")
                    .font(ChogumiTypography.badge.weight(.semibold))
                    .foregroundStyle(ChogumiColors.accent)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, ChogumiSpacing.sm)
            .padding(.vertical, ChogumiSpacing.xs)
            .background {
                ChogumiCornerShape(radius: ChogumiRadius.sm)
                    .fill(ChogumiColors.accentSoft)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .chogumiZoomSource(
            id: directHintNetworkSourceID,
            in: sheetTransitionNamespace,
            cornerRadius: ChogumiRadius.sm
        )
    }

    private func submitCapsule(
        title: String,
        loadingTitle: String,
        systemImage: String,
        action: @escaping @MainActor () -> Void
    ) -> some View {
        ChogumiPrimaryButton(variant: .solidInk, expands: true, action: action) {
            HStack(spacing: ChogumiSpacing.xs) {
                if model.isSubmitting {
                    ProgressView()
                        .controlSize(.small)
                        .tint(ChogumiColors.canvas)
                } else {
                    Image(systemName: systemImage)
                        .accessibilityHidden(true)
                }
                Text(verbatim: model.isSubmitting ? loadingTitle : title)
            }
        }
        .disabled(model.isSubmitting)
    }

    private func dismissKeyboard() {
        keyboardRuntime.latestQueuedRawOverlap = nil
        keyboardRuntime.overlapState.markExplicitDismiss()
        if abs(keyboardRuntime.overlapState.effectiveOverlap - effectiveKeyboardOverlap) > 0.5 {
            effectiveKeyboardOverlap = keyboardRuntime.overlapState.effectiveOverlap
        }
        focusGroup.resignAll()
    }

    private func handleSceneWillDeactivate() {
        keyboardRuntime.latestQueuedRawOverlap = nil
        keyboardRuntime.settleTask?.cancel()
        keyboardRuntime.settleTask = nil
        let hadActiveKeyboardOrFocus =
            focusGroup.hasActiveResponder
            || effectiveKeyboardOverlap > 0.5
            || keyboardRuntime.overlapState.effectiveOverlap > 0.5
        keyboardRuntime.overlapState.resetForSceneDeactivation()
        if effectiveKeyboardOverlap != 0 {
            var transaction = Transaction()
            transaction.animation = nil
            withTransaction(transaction) {
                effectiveKeyboardOverlap = 0
            }
        }
        if hadActiveKeyboardOrFocus {
            focusGroup.resignAll()
        }
    }

    private func enqueueKeyboardOverlap(from notification: Notification) {
        guard model.isPanelExpanded || focusGroup.hasActiveResponder else {
            return
        }
        if isNetworkSettingsPresented, !focusGroup.hasActiveResponder {
            return
        }
        guard let endFrameInScreen = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else {
            return
        }
        let rawOverlap: CGFloat
        if let window = focusGroup.activeWindow ?? Self.resolveForegroundKeyWindow(),
           let windowScene = window.windowScene {
            let endFrameInWindow = window.convert(endFrameInScreen, from: windowScene.screen.coordinateSpace)
            rawOverlap = CoverWallMotionPolicy.keyboardBottomOverlap(
                endFrameInViewport: endFrameInWindow,
                viewportBounds: window.bounds
            )
        } else {
            rawOverlap = CoverWallMotionPolicy.keyboardBottomOverlap(
                endFrameInViewport: endFrameInScreen,
                viewportBounds: fullViewportRect
            )
        }
        enqueueRawKeyboardOverlap(rawOverlap)
    }

    private func enqueueRawKeyboardOverlap(_ rawOverlap: CGFloat) {
        keyboardRuntime.latestQueuedRawOverlap = rawOverlap
        guard !keyboardRuntime.isKeyboardFlushScheduled else { return }
        keyboardRuntime.isKeyboardFlushScheduled = true
        let runtime = keyboardRuntime
        DispatchQueue.main.async {
            runtime.isKeyboardFlushScheduled = false
            guard runtime.isActive, let pendingRaw = runtime.latestQueuedRawOverlap else { return }
            runtime.latestQueuedRawOverlap = nil
            self.ingestCommittedKeyboardOverlap(pendingRaw)
        }
    }

    private func ingestCommittedKeyboardOverlap(_ rawOverlap: CGFloat) {
        let now = ProcessInfo.processInfo.systemUptime
        var nextState = keyboardRuntime.overlapState
        let transition = nextState.ingestRawOverlap(rawOverlap, now: now)
        applyKeyboardOverlapState(nextState, transition: transition)
    }

    private static func resolveForegroundKeyWindow() -> UIWindow? {
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene,
                  windowScene.activationState == .foregroundActive else {
                continue
            }
            if let keyWindow = windowScene.windows.first(where: \.isKeyWindow) {
                return keyWindow
            }
            if let firstWindow = windowScene.windows.first {
                return firstWindow
            }
        }
        return nil
    }

    private func applyKeyboardOverlapState(
        _ nextState: LoginKeyboardOverlapState,
        transition: LoginKeyboardOverlapTransition
    ) {
        let previousGeneration = keyboardRuntime.overlapState.pendingSettleGeneration
        keyboardRuntime.overlapState = nextState

        if abs(nextState.effectiveOverlap - effectiveKeyboardOverlap) > 0.5
            || (nextState.effectiveOverlap == 0 && effectiveKeyboardOverlap != 0) {
            switch transition {
            case .immediate:
                var transaction = Transaction()
                transaction.animation = nil
                withTransaction(transaction) {
                    effectiveKeyboardOverlap = nextState.effectiveOverlap
                }
            case .smoothPresent:
                withAnimation(ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion)) {
                    effectiveKeyboardOverlap = nextState.effectiveOverlap
                }
            case .smoothStep:
                withAnimation(ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion)) {
                    effectiveKeyboardOverlap = nextState.effectiveOverlap
                }
            case .smoothDismiss:
                withAnimation(ChogumiMotion.resolved(ChogumiMotion.exit, reducedMotion: reduceMotion)) {
                    effectiveKeyboardOverlap = nextState.effectiveOverlap
                }
            }
        }

        if nextState.pendingSettledOverlap != nil {
            if nextState.pendingSettleGeneration != previousGeneration || keyboardRuntime.settleTask == nil {
                scheduleKeyboardDropSettle(generation: nextState.pendingSettleGeneration)
            }
        } else {
            keyboardRuntime.settleTask?.cancel()
            keyboardRuntime.settleTask = nil
        }
    }

    private func scheduleKeyboardDropSettle(generation: UInt64) {
        keyboardRuntime.settleTask?.cancel()
        let holdMillis = Int((LoginKeyboardOverlapState.transientDropHoldDuration * 1_000).rounded())
        keyboardRuntime.settleTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(holdMillis))
            guard !Task.isCancelled else { return }
            guard keyboardRuntime.overlapState.settlePendingDrop(generation: generation) else { return }
            let settledOverlap = keyboardRuntime.overlapState.effectiveOverlap
            withAnimation(ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion)) {
                effectiveKeyboardOverlap = settledOverlap
            }
        }
    }
}
