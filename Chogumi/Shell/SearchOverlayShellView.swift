import ChogumiModel
import ChogumiUI
import Observation
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

private enum SearchOverlayMetrics {
    /// 激活态检索结果页使用 100% 不透明画布，确保密集三列海报墙与文字具备完整对比度。
    static let activeBackdropOpacity: Double = 1.0
    /// 空闲态浅色外观半透明画布幕布，让底层散焦主界面柔和透光。
    static let idleLightBackdropOpacity: Double = 0.72
    /// 空闲态深色外观半透明画布幕布，让底层散焦主界面柔和透光。
    static let idleDarkBackdropOpacity: Double = 0.68
    /// 底部搜索坞液态玻璃融合距离阈值（8pt，严格小于 HStack 静息间距 12pt，留出 4pt 余量抵消亚像素舍入与按压微胀）：
    /// 展开与收起跨越 0...8pt 重叠区时产生顺滑液态融合，落定于 12pt 静息态后彻底分离为两枚独立玻璃体。
    static let dockGlassMergeSpacing: CGFloat = ChogumiSpacing.xs
    static let edgeSwipeStartLimit: CGFloat = ChogumiControlMetrics.screenEdgeSwipeWidth
    static let edgeSwipeAxisRatio: CGFloat = 1.15
    static let edgeSwipeDismissDistance: CGFloat = 80
    static let edgeSwipeDismissPredicted: CGFloat = 140
    static let edgeSwipeVelocityProjectionSeconds: CGFloat = 0.16
    static let edgeSwipeFadeDistance: Double = 280
    static let edgeSwipeMinOpacity: Double = 0.35
    static let inputPillMinHeight: CGFloat = ChogumiControlMetrics.searchCloseCircleSide
    static let clearButtonSide: CGFloat = ChogumiControlMetrics.secondaryButtonMinHeight
}

@Observable
@MainActor
final class SearchOverlayBackdropState {
    var isResultsActive: Bool

    init(isResultsActive: Bool = false) {
        self.isResultsActive = isResultsActive
    }
}

private struct ChogumiSearchSubmitCountKey: EnvironmentKey {
    static let defaultValue: Int = 0
}

private struct ChogumiSearchOverlayBackdropStateKey: EnvironmentKey {
    static let defaultValue: SearchOverlayBackdropState? = nil
}

extension EnvironmentValues {
    /// 顶层拇指搜索底栏输入框每次按下键盘「搜索」提交时递增的计数，供任意 `SearchContent` 直接监听。
    var chogumiSearchSubmitCount: Int {
        get { self[ChogumiSearchSubmitCountKey.self] }
        set { self[ChogumiSearchSubmitCountKey.self] = newValue }
    }

    /// 全站搜索浮层画布不透明度协同状态，供 `SearchScreen` 同步 `form.isActive` 驱动空闲态散焦透光与结果态实底切换。
    var chogumiSearchOverlayBackdropState: SearchOverlayBackdropState? {
        get { self[ChogumiSearchOverlayBackdropStateKey.self] }
        set { self[ChogumiSearchOverlayBackdropStateKey.self] = newValue }
    }
}

/// 顶层全站搜索浮层舞台：
/// - 以原位浮层挂载于主壳之上，保留左边缘向右滑动返回手势；
/// - 底部安全区停靠 `.safeAreaBar(edge: .bottom)` 共享 `ChogumiSearchThumbDock`（专职全站检索，不含范围切换胶囊）；
/// - 右侧独立 `48×48` 圆形液态玻璃关闭钮与原底栏 `UISearchTab` 同位对齐；
/// - 提供泛型 `content` 插槽、`onSubmit` 回调与 `chogumiSearchSubmitCount` 环境触发，供 `SearchScreen` 无侵入接入。
struct SearchOverlayShellView<SearchContent: View>: View {
    let context: SearchLaunchContext
    let onDismiss: @MainActor () -> Void
    let onSubmit: (@MainActor () -> Void)?
    let onSwipeDismissProgressChanged: (@MainActor (Double) -> Void)?
    private let content: (SearchLaunchContext, Binding<String>) -> SearchContent

    @State private var query: String
    @State private var searchSubmitCount = 0
    @State private var dockDismissTrigger: UInt64 = 0
    @State private var backdropState: SearchOverlayBackdropState
    @State private var committedDismissOffsetX: CGFloat?
    @State private var dragOffsetX: CGFloat = 0
    @FocusState private var isSearchFieldFocused: Bool
    @AccessibilityFocusState private var isSearchFieldAccessibilityFocused: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        context: SearchLaunchContext,
        onDismiss: @escaping @MainActor () -> Void,
        onSubmit: (@MainActor () -> Void)? = nil,
        onSwipeDismissProgressChanged: (@MainActor (Double) -> Void)? = nil,
        @ViewBuilder content: @escaping (SearchLaunchContext, Binding<String>) -> SearchContent
    ) {
        self.context = context
        self.onDismiss = onDismiss
        self.onSubmit = onSubmit
        self.onSwipeDismissProgressChanged = onSwipeDismissProgressChanged
        self.content = content
        self._query = State(initialValue: context.initialQuery)
        self._backdropState = State(
            initialValue: SearchOverlayBackdropState(
                isResultsActive: Self.initialResultsActive(for: context)
            )
        )
    }

    private static func initialResultsActive(for context: SearchLaunchContext) -> Bool {
        let trimmedQuery = context.initialQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if var seeded = context.initialCriteria {
            if seeded.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !trimmedQuery.isEmpty {
                seeded.query = trimmedQuery
            }
            if case .valid(let valid) = normalizeSearchCriteria(seeded) {
                return valid.isActive
            }
            return false
        }
        return !trimmedQuery.isEmpty
    }

    private var resolvedBackdropOpacity: Double {
        if backdropState.isResultsActive {
            return SearchOverlayMetrics.activeBackdropOpacity
        }
        return colorScheme == .dark
            ? SearchOverlayMetrics.idleDarkBackdropOpacity
            : SearchOverlayMetrics.idleLightBackdropOpacity
    }

    private var effectiveDragTranslationX: CGFloat {
        committedDismissOffsetX ?? dragOffsetX
    }

    private var activeOffsetX: CGFloat {
        reduceMotion ? 0 : effectiveDragTranslationX
    }

    private var swipeDismissProgress: Double {
        guard !reduceMotion else { return 0 }
        let offset = max(0, effectiveDragTranslationX)
        guard offset > 0 else { return 0 }
        return min(1.0, Double(offset) / SearchOverlayMetrics.edgeSwipeFadeDistance)
    }

    var body: some View {
        ZStack {
            ChogumiCanvasBackdrop()
                .opacity(resolvedBackdropOpacity)
                .animation(
                    ChogumiMotion.resolved(ChogumiMotion.indicator, reducedMotion: reduceMotion),
                    value: backdropState.isResultsActive
                )

            content(context, $query)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .environment(\.chogumiSearchSubmitCount, searchSubmitCount)
                .environment(\.chogumiSearchOverlayBackdropState, backdropState)
                .allowsHitTesting(effectiveDragTranslationX == 0)
        }
        .safeAreaBar(edge: .bottom) {
            ChogumiSearchThumbDock(
                query: $query,
                placeholder: "搜索作品、角色或标签",
                isSearchFieldFocused: $isSearchFieldFocused,
                isSearchFieldAccessibilityFocused: $isSearchFieldAccessibilityFocused,
                requestsInitialFocus: context.initialCriteria == nil,
                retractsBeforeDismiss: true,
                externalDismissTrigger: dockDismissTrigger,
                onSubmit: handleSubmit,
                onDismiss: dismissOverlay
            )
            .padding(.horizontal, ChogumiSpacing.md)
            .padding(.vertical, ChogumiSpacing.xs)
        }
        .offset(x: activeOffsetX)
        .opacity(dragDismissOpacity)
        .animation(
            activeOffsetX == 0 && committedDismissOffsetX == nil
                ? ChogumiMotion.resolved(ChogumiMotion.releaseSpring, reducedMotion: reduceMotion)
                : nil,
            value: activeOffsetX
        )
        #if canImport(UIKit)
        .gesture(
            SearchEdgeBackSwipeGesture(
                isEnabled: committedDismissOffsetX == nil,
                onChanged: handleEdgeSwipeChanged,
                onEnded: handleEdgeSwipeEnded
            )
        )
        #endif
        .accessibilityAction(.escape, requestDockDismiss)
        .onChange(of: swipeDismissProgress) { _, progress in
            onSwipeDismissProgressChanged?(progress)
        }
        .onDisappear {
            isSearchFieldFocused = false
            isSearchFieldAccessibilityFocused = false
        }
    }

    private var dragDismissOpacity: Double {
        guard !reduceMotion, activeOffsetX > 0 else { return 1 }
        return max(
            SearchOverlayMetrics.edgeSwipeMinOpacity,
            1.0 - Double(activeOffsetX) / SearchOverlayMetrics.edgeSwipeFadeDistance
        )
    }

    private func handleEdgeSwipeChanged(_ translationX: CGFloat) {
        guard committedDismissOffsetX == nil else { return }
        var transaction = Transaction()
        transaction.animation = nil
        withTransaction(transaction) {
            dragOffsetX = max(0, translationX)
        }
    }

    private func handleEdgeSwipeEnded(_ translationX: CGFloat, _ velocityX: CGFloat, _ cancelled: Bool) {
        guard committedDismissOffsetX == nil else { return }
        let clampedX = max(0, translationX)
        let predictedX = clampedX + max(0, velocityX) * SearchOverlayMetrics.edgeSwipeVelocityProjectionSeconds
        let shouldDismiss = !cancelled
            && (clampedX > SearchOverlayMetrics.edgeSwipeDismissDistance
                || predictedX > SearchOverlayMetrics.edgeSwipeDismissPredicted)

        if shouldDismiss {
            let heldOffset = max(clampedX, dragOffsetX)
            committedDismissOffsetX = heldOffset
            if !reduceMotion {
                onSwipeDismissProgressChanged?(
                    min(1.0, Double(max(0, heldOffset)) / SearchOverlayMetrics.edgeSwipeFadeDistance)
                )
            }
            requestDockDismiss()
        } else {
            withAnimation(ChogumiMotion.resolved(ChogumiMotion.releaseSpring, reducedMotion: reduceMotion)) {
                dragOffsetX = 0
            }
        }
    }

    private func handleSubmit() {
        searchSubmitCount &+= 1
        onSubmit?()
    }

    private func requestDockDismiss() {
        isSearchFieldFocused = false
        isSearchFieldAccessibilityFocused = false
        dockDismissTrigger &+= 1
    }

    private func dismissOverlay() {
        isSearchFieldFocused = false
        isSearchFieldAccessibilityFocused = false
        onDismiss()
    }
}

/// 底部液态玻璃拇指搜索坞（全站搜索浮层与进度页原地搜索共用，不含冗余范围切换胶囊）。
struct ChogumiSearchThumbDock: View {
    private enum PresentationPhase: Equatable {
        case idle
        case expanding(UInt64)
        case expanded(UInt64)
        case retracting(UInt64)

        var isRetracting: Bool {
            if case .retracting = self { return true }
            return false
        }
    }

    @Binding var query: String
    let placeholder: String
    let isSearchFieldFocused: FocusState<Bool>.Binding
    let isSearchFieldAccessibilityFocused: AccessibilityFocusState<Bool>.Binding
    let requestsInitialFocus: Bool
    let retractsBeforeDismiss: Bool
    let sessionToken: UInt64
    let externalDismissTrigger: UInt64
    let onSubmit: @MainActor () -> Void
    let onDismiss: @MainActor () -> Void

    @State private var isInputExpanded = false
    @State private var phase: PresentationPhase = .idle
    @State private var phaseToken: UInt64 = 0
    @State private var expandTask: Task<Void, Never>?
    @State private var hasInputPillAppeared = false
    @State private var hasConsumedInitialFocus = false
    @State private var pendingKeyboardFocus = false
    @State private var pendingAccessibilityFocus = false
    @Namespace private var dockGlassNamespace

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        query: Binding<String>,
        placeholder: String,
        isSearchFieldFocused: FocusState<Bool>.Binding,
        isSearchFieldAccessibilityFocused: AccessibilityFocusState<Bool>.Binding,
        requestsInitialFocus: Bool = false,
        retractsBeforeDismiss: Bool = false,
        sessionToken: UInt64 = 0,
        externalDismissTrigger: UInt64 = 0,
        onSubmit: @escaping @MainActor () -> Void,
        onDismiss: @escaping @MainActor () -> Void
    ) {
        self._query = query
        self.placeholder = placeholder
        self.isSearchFieldFocused = isSearchFieldFocused
        self.isSearchFieldAccessibilityFocused = isSearchFieldAccessibilityFocused
        self.requestsInitialFocus = requestsInitialFocus
        self.retractsBeforeDismiss = retractsBeforeDismiss
        self.sessionToken = sessionToken
        self.externalDismissTrigger = externalDismissTrigger
        self.onSubmit = onSubmit
        self.onDismiss = onDismiss
    }

    static func dockAnimation(
        isActive: Bool,
        retractsBeforeDismiss: Bool = false,
        reducedMotion: Bool
    ) -> Animation? {
        if reducedMotion {
            return ChogumiMotion.reducedCrossFade
        }
        if !isActive && retractsBeforeDismiss {
            return nil
        }
        return isActive ? ChogumiMotion.enter : ChogumiMotion.exit
    }

    private var isInputVisible: Bool {
        reduceMotion || isInputExpanded
    }

    var body: some View {
        GlassEffectContainer(spacing: SearchOverlayMetrics.dockGlassMergeSpacing) {
            HStack(spacing: ChogumiSpacing.sm) {
                if isInputVisible {
                    SearchInputGlassPill(
                        query: $query,
                        placeholder: placeholder,
                        isSearchFieldFocused: isSearchFieldFocused,
                        isSearchFieldAccessibilityFocused: isSearchFieldAccessibilityFocused,
                        onSubmit: onSubmit
                    )
                    .glassEffectID("searchInput", in: dockGlassNamespace)
                    .glassEffectTransition(reduceMotion ? .identity : .matchedGeometry)
                    .onAppear(perform: handleInputPillAppear)
                }

                SearchCloseCircleButton(onDismiss: handleDismiss)
                    .glassEffectID("searchClose", in: dockGlassNamespace)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .frame(height: ChogumiControlMetrics.searchCloseCircleSide)
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .frame(height: ChogumiControlMetrics.searchCloseCircleSide)
        .accessibilityAction(.escape, handleDismiss)
        .onAppear {
            beginExpandIfNeeded()
        }
        .onChange(of: sessionToken) { _, _ in
            hasConsumedInitialFocus = false
            beginExpandIfNeeded(forceReopenFromRetract: true)
        }
        .onChange(of: externalDismissTrigger) { _, newTrigger in
            guard newTrigger > 0 else { return }
            handleDismiss()
        }
        .onDisappear {
            expandTask?.cancel()
            expandTask = nil
            hasInputPillAppeared = false
            pendingKeyboardFocus = false
            pendingAccessibilityFocus = false
            let wasRetracting = phase.isRetracting
            phase = .idle
            if wasRetracting {
                onDismiss()
            }
        }
        .onChange(of: reduceMotion) { _, isReduced in
            if isReduced {
                expandTask?.cancel()
                expandTask = nil
                if phase.isRetracting {
                    phase = .idle
                    onDismiss()
                } else {
                    phaseToken &+= 1
                    phase = .expanded(phaseToken)
                    isInputExpanded = true
                }
            }
        }
        .onChange(of: isSearchFieldFocused.wrappedValue, initial: true) { _, wantsFocus in
            if wantsFocus && !hasInputPillAppeared {
                pendingKeyboardFocus = true
                isSearchFieldFocused.wrappedValue = false
            }
        }
        .onChange(of: isSearchFieldAccessibilityFocused.wrappedValue, initial: true) { _, wantsFocus in
            if wantsFocus && !hasInputPillAppeared {
                pendingAccessibilityFocus = true
                isSearchFieldAccessibilityFocused.wrappedValue = false
            }
        }
    }

    private func beginExpandIfNeeded(forceReopenFromRetract: Bool = false) {
        expandTask?.cancel()
        expandTask = nil
        if reduceMotion {
            phaseToken &+= 1
            phase = .expanded(phaseToken)
            isInputExpanded = true
            return
        }
        if isInputExpanded && !phase.isRetracting {
            if case .idle = phase {
                phaseToken &+= 1
                phase = .expanded(phaseToken)
            }
            return
        }
        phaseToken &+= 1
        let token = phaseToken
        phase = .expanding(token)
        if forceReopenFromRetract {
            withAnimation(ChogumiMotion.glassExpandSpring) {
                isInputExpanded = true
            }
            phase = .expanded(token)
            return
        }
        expandTask = Task { @MainActor in
            await Task.yield()
            guard !Task.isCancelled, phase == .expanding(token) else { return }
            withAnimation(ChogumiMotion.glassExpandSpring) {
                isInputExpanded = true
            }
            phase = .expanded(token)
        }
    }

    private func handleInputPillAppear() {
        hasInputPillAppeared = true
        let shouldApplyInitialFocus = requestsInitialFocus && !hasConsumedInitialFocus
        hasConsumedInitialFocus = true
        let shouldFocusKeyboard = shouldApplyInitialFocus || pendingKeyboardFocus
        let shouldFocusAccessibility = shouldApplyInitialFocus || pendingAccessibilityFocus
        pendingKeyboardFocus = false
        pendingAccessibilityFocus = false
        guard !phase.isRetracting else { return }
        if shouldFocusKeyboard {
            isSearchFieldFocused.wrappedValue = true
        }
        if shouldFocusAccessibility {
            isSearchFieldAccessibilityFocused.wrappedValue = true
        }
    }

    private func handleDismiss() {
        guard !phase.isRetracting else { return }
        expandTask?.cancel()
        expandTask = nil
        pendingKeyboardFocus = false
        pendingAccessibilityFocus = false
        isSearchFieldFocused.wrappedValue = false
        isSearchFieldAccessibilityFocused.wrappedValue = false

        if retractsBeforeDismiss {
            guard !reduceMotion, isInputExpanded else {
                phase = .idle
                onDismiss()
                return
            }
            phaseToken &+= 1
            let token = phaseToken
            phase = .retracting(token)
            withAnimation(ChogumiMotion.exit, completionCriteria: .logicallyComplete) {
                isInputExpanded = false
            } completion: {
                guard phase == .retracting(token) else { return }
                phase = .idle
                onDismiss()
            }
        } else {
            phase = .idle
            if !reduceMotion {
                withAnimation(ChogumiMotion.exit) {
                    isInputExpanded = false
                }
            }
            onDismiss()
        }
    }
}

private struct SearchInputGlassPill: View {
    @Binding var query: String
    let placeholder: String
    let isSearchFieldFocused: FocusState<Bool>.Binding
    let isSearchFieldAccessibilityFocused: AccessibilityFocusState<Bool>.Binding
    let onSubmit: @MainActor () -> Void

    var body: some View {
        let shape = ChogumiCornerShape(radius: ChogumiRadius.xxl)

        HStack(spacing: ChogumiSpacing.xs) {
            Image(systemName: "magnifyingglass")
                .font(ChogumiTypography.body)
                .foregroundStyle(ChogumiColors.inkSecondary)
                .accessibilityHidden(true)

            TextField(placeholder, text: $query)
                .font(ChogumiTypography.bodyReading)
                .foregroundStyle(ChogumiColors.inkPrimary)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .onSubmit(onSubmit)
                .focused(isSearchFieldFocused)
                .accessibilityFocused(isSearchFieldAccessibilityFocused)

            if !query.isEmpty {
                Button(action: clearQuery) {
                    SwiftUI.Label {
                        Text(verbatim: "清空搜索词")
                    } icon: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .labelStyle(.iconOnly)
                    .font(ChogumiTypography.body)
                    .foregroundStyle(ChogumiColors.inkTertiary)
                    .frame(
                        width: SearchOverlayMetrics.clearButtonSide,
                        height: SearchOverlayMetrics.clearButtonSide
                    )
                    .contentShape(.circle)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.leading, ChogumiSpacing.md)
        .padding(.trailing, ChogumiSpacing.sm)
        .frame(maxWidth: .infinity)
        .frame(height: SearchOverlayMetrics.inputPillMinHeight)
        .glassEffect(.regular.interactive(), in: shape)
    }

    private func clearQuery() {
        query = ""
    }
}

private struct SearchCloseCircleButton: View {
    let onDismiss: @MainActor () -> Void

    var body: some View {
        Button(action: onDismiss) {
            SwiftUI.Label {
                Text(verbatim: "关闭搜索")
            } icon: {
                Image(systemName: "xmark")
            }
            .labelStyle(.iconOnly)
            .font(ChogumiTypography.actionPrimary)
            .foregroundStyle(ChogumiColors.inkPrimary)
            .frame(
                width: ChogumiControlMetrics.searchCloseCircleSide,
                height: ChogumiControlMetrics.searchCloseCircleSide
            )
            .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
    }
}

#if canImport(UIKit)
/// 全站搜索浮层左边缘右滑返回手势桥接：
/// - 仅接收左边缘安全区（`x <= SearchOverlayMetrics.edgeSwipeStartLimit`）内起手且横向右移占优的拖曳；
/// - 识别成立即通过 `cancelsTouchesInView = true` 取消底层卡片点击与滚动，彻底杜绝边缘返回误触海报跳转；
/// - 非边缘轻点与垂直滚动零延迟放行，位移与速度统一在 `window` 坐标系读取，避免自身 `.offset` 反馈抖动。
private struct SearchEdgeBackSwipeGesture: UIGestureRecognizerRepresentable {
    let isEnabled: Bool
    let onChanged: @MainActor (CGFloat) -> Void
    let onEnded: @MainActor (CGFloat, CGFloat, Bool) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator(isEnabled: isEnabled)
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.maximumNumberOfTouches = 1
        recognizer.delaysTouchesBegan = false
        recognizer.cancelsTouchesInView = true
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        context.coordinator.isEnabled = isEnabled
        recognizer.isEnabled = isEnabled
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let coordinateView = recognizer.view?.window ?? recognizer.view
        let translationX = recognizer.translation(in: coordinateView).x
        let velocityX = recognizer.velocity(in: coordinateView).x

        switch recognizer.state {
        case .began, .changed:
            onChanged(translationX)
        case .ended:
            onEnded(translationX, velocityX, false)
        case .cancelled, .failed:
            onEnded(translationX, velocityX, true)
        default:
            break
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var isEnabled: Bool

        init(isEnabled: Bool) {
            self.isEnabled = isEnabled
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard isEnabled, let view = gestureRecognizer.view else { return false }
            let coordinateView = view.window ?? view
            return touch.location(in: coordinateView).x <= SearchOverlayMetrics.edgeSwipeStartLimit
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard isEnabled, let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let coordinateView = pan.view?.window ?? pan.view
            let velocity = pan.velocity(in: coordinateView)
            let translation = pan.translation(in: coordinateView)
            let hasVelocity = abs(velocity.x) > 1 || abs(velocity.y) > 1
            let signedX = hasVelocity ? velocity.x : translation.x
            let absY = hasVelocity ? abs(velocity.y) : abs(translation.y)
            return signedX > 0 && signedX > absY * SearchOverlayMetrics.edgeSwipeAxisRatio
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            otherGestureRecognizer is UIPanGestureRecognizer
        }
    }
}
#endif

#if DEBUG
#Preview("Search Overlay Shell") {
    let container = AppContainer()
    let router = AppRouter()
    SearchOverlayShellView(
        context: SearchLaunchContext(),
        onDismiss: {}
    ) { context, query in
        SearchScreen(
            context: context,
            query: query,
            container: container,
            router: router
        )
    }
    .chogumiShellEnvironment(container: container, router: router)
}
#endif
