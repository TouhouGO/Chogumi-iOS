import ChogumiModel
import Foundation
import Observation
import SwiftUI

// MARK: - 区块加载态纯映射

/// 区块加载流 `Load<Value>` 的唯一界面态推导结果：`.pending` 严格落入 `.skeleton`，
/// 绝不借默认数据或空态占位掩盖尚未到位的首帧数据。
public enum SectionLoadState<Value: Sendable>: Sendable {
    case skeleton
    case content(Value, fromCache: Bool, isRefreshing: Bool)
    case empty(fromCache: Bool)
    case error(Failure)
}

extension SectionLoadState: Equatable where Value: Equatable {}

/// 将领域加载态 `Load<Value>` 映射为区块界面态。
public func sectionLoadState<Value: Sendable>(
    from load: Load<Value>,
    isRefreshing: Bool = false,
    isEmpty: (Value) -> Bool
) -> SectionLoadState<Value> {
    switch load {
    case .pending:
        return .skeleton
    case .ready(let value, let fromCache):
        if isEmpty(value) {
            return .empty(fromCache: fromCache)
        }
        return .content(value, fromCache: fromCache, isRefreshing: isRefreshing)
    case .failed(let failure):
        return .error(failure)
    }
}

/// 集合类型便捷重载：空集合映射为 `.empty`。
public func sectionLoadState<Value: Collection & Sendable>(
    from load: Load<Value>,
    isRefreshing: Bool = false
) -> SectionLoadState<Value> {
    sectionLoadState(from: load, isRefreshing: isRefreshing, isEmpty: \.isEmpty)
}

// MARK: - 区块加载容器视图

/// 消费 `Load<Value>` 的统一区块容器：按 `sectionLoadState` 渲染骨架、内容、空态或带重试的错误态。
public struct SectionLoadView<
    Value: Sendable,
    Content: View,
    Skeleton: View,
    Empty: View
>: View {
    private let load: Load<Value>
    private let isEmpty: (Value) -> Bool
    private let onRetry: (@MainActor () -> Void)?
    private let content: (Value) -> Content
    private let skeleton: () -> Skeleton
    private let empty: () -> Empty

    public init(
        load: Load<Value>,
        isEmpty: @escaping (Value) -> Bool,
        onRetry: (@MainActor () -> Void)? = nil,
        @ViewBuilder content: @escaping (Value) -> Content,
        @ViewBuilder skeleton: @escaping () -> Skeleton,
        @ViewBuilder empty: @escaping () -> Empty
    ) {
        self.load = load
        self.isEmpty = isEmpty
        self.onRetry = onRetry
        self.content = content
        self.skeleton = skeleton
        self.empty = empty
    }

    public var body: some View {
        switch sectionLoadState(from: load, isEmpty: isEmpty) {
        case .skeleton:
            skeleton()
        case .content(let value, _, _):
            content(value)
        case .empty:
            empty()
        case .error(let failure):
            SectionFailureView(failure: failure, onRetry: onRetry)
        }
    }
}

/// 统一区块失败提示与重试视图，失败文案单一来源为 `Failure.userMessage`。
public struct SectionFailureView: View {
    public enum Style: Sendable, Equatable, Hashable {
        case section
        case fullPage
    }

    private let failure: Failure
    private let style: Style
    private let onRetry: (@MainActor () -> Void)?

    public init(
        failure: Failure,
        style: Style = .section,
        onRetry: (@MainActor () -> Void)? = nil
    ) {
        self.failure = failure
        self.style = style
        self.onRetry = onRetry
    }

    public var body: some View {
        switch style {
        case .section:
            VStack(spacing: ChogumiSpacing.md) {
                Image(systemName: PageFailurePresentation.symbolName(for: failure))
                    .font(.system(.title2, design: .default, weight: .regular))
                    .foregroundStyle(PageFailurePresentation.tint(for: failure))
                    .accessibilityHidden(true)

                VStack(spacing: ChogumiSpacing.xs) {
                    Text(verbatim: PageFailurePresentation.semanticTitle(for: failure))
                        .font(ChogumiTypography.sectionTitle)
                        .foregroundStyle(ChogumiColors.inkPrimary)
                        .multilineTextAlignment(.center)

                    Text(verbatim: failure.userMessage)
                        .font(ChogumiTypography.body)
                        .foregroundStyle(ChogumiColors.inkSecondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: ChogumiControlMetrics.stateCopyMaxWidth)
                }

                if let onRetry {
                    ChogumiSecondaryButton("重试", systemImage: "arrow.clockwise", variant: .glass, action: onRetry)
                }
            }
            .padding(.vertical, ChogumiSpacing.xl)
            .padding(.horizontal, ChogumiSpacing.xl)
            .frame(maxWidth: .infinity)

        case .fullPage:
            PageStatusView(
                state: resolvePageFailure(from: failure) as PageState<Never>,
                onPrimaryAction: onRetry
            )
        }
    }
}

// MARK: - 空态微缩线框视图

/// 真实界面的 160×120 微缩线框预览搭配细密 45° 斜纹背景与单个强调动作按钮，替代通用插画。
public struct EmptyWireframeView: View {
    public enum WireframeStyle: Sendable, Equatable, Hashable {
        case list
        case grid
        case card
    }

    private let style: WireframeStyle
    private let title: String?
    private let message: String
    private let actionTitle: String?
    private let action: (@MainActor () -> Void)?

    public init(
        style: WireframeStyle = .list,
        title: String? = nil,
        message: String,
        actionTitle: String? = nil,
        action: (@MainActor () -> Void)? = nil
    ) {
        self.style = style
        self.title = title
        self.message = message
        self.actionTitle = actionTitle
        self.action = action
    }

    public var body: some View {
        PageStatusView(
            state: PageState<Never>.empty(
                PageStateCopy(
                    title: title ?? "",
                    message: message,
                    wireframeStyle: style,
                    primaryActionTitle: actionTitle
                )
            ),
            onPrimaryAction: action
        )
    }
}

/// 唯一共享的 `160×120` 微缩斜纹线框视觉块，供 `EmptyWireframeView` 与 `PageStatusView` 共用。
public struct EmptyWireframeArtwork: View {
    public let style: EmptyWireframeView.WireframeStyle

    public init(style: EmptyWireframeView.WireframeStyle = .list) {
        self.style = style
    }

    public var body: some View {
        let outerShape = ChogumiCornerShape(radius: ChogumiRadius.lg)
        let innerRadius = ChogumiRadius.concentric(outer: ChogumiRadius.lg, padding: ChogumiSpacing.sm)

        ZStack {
            ChogumiColors.surface

            DiagonalHatchView()

            EmptyWireframeSkeletonView(style: style, innerRadius: innerRadius)
                .padding(ChogumiSpacing.sm)
        }
        .frame(
            width: ChogumiControlMetrics.wireframeSize.width,
            height: ChogumiControlMetrics.wireframeSize.height
        )
        .clipShape(outerShape)
        .overlay {
            outerShape.strokeBorder(ChogumiColors.strokeSubtle, lineWidth: ChogumiControlMetrics.strokeBorderWidth)
        }
        .accessibilityHidden(true)
    }
}

private struct EmptyWireframeSkeletonView: View {
    private enum Metrics {
        static let listPrimaryBarWidth: CGFloat = 84
        static let listAlternateBarWidth: CGFloat = 68
        static let listSecondaryBarWidth: CGFloat = 48
        static let listPrimaryBarHeight: CGFloat = 6
        static let gridCaptionWidth: CGFloat = 28
        static let cardPreviewHeight: CGFloat = 52
        static let cardTitleWidth: CGFloat = 92
        static let cardTitleHeight: CGFloat = 6
        static let cardSubtitleWidth: CGFloat = 60
        static let itemCount = 3
        static let alternateRowIndex = 1
        static let backingOpacity: Double = 0.72
        static let cardTileOpacity: Double = 0.85
        static let secondaryBarOpacity: Double = 0.65
    }

    let style: EmptyWireframeView.WireframeStyle
    let innerRadius: CGFloat

    var body: some View {
        let innerShape = ChogumiCornerShape(radius: innerRadius)
        switch style {
        case .list:
            VStack(spacing: ChogumiSpacing.xs) {
                ForEach(0..<Metrics.itemCount, id: \.self) { index in
                    HStack(spacing: ChogumiSpacing.xs) {
                        innerShape
                            .fill(ChogumiColors.elevated)
                            .strokeBorder(
                                ChogumiColors.strokeSubtle,
                                lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                            )
                            .frame(
                                width: ChogumiControlMetrics.wireframeThumbnailSide,
                                height: ChogumiControlMetrics.wireframeThumbnailSide
                            )
                        VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                            Capsule()
                                .fill(ChogumiColors.skeletonFill)
                                .frame(
                                    width: index == Metrics.alternateRowIndex
                                        ? Metrics.listAlternateBarWidth
                                        : Metrics.listPrimaryBarWidth,
                                    height: Metrics.listPrimaryBarHeight
                                )
                            Capsule()
                                .fill(ChogumiColors.skeletonFill.opacity(Metrics.secondaryBarOpacity))
                                .frame(width: Metrics.listSecondaryBarWidth, height: ChogumiSpacing.xxs)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, ChogumiSpacing.xs)
                    .padding(.vertical, ChogumiSpacing.xxs)
                    .background(ChogumiColors.elevated.opacity(Metrics.backingOpacity), in: innerShape)
                }
            }
        case .grid:
            HStack(spacing: ChogumiSpacing.xs) {
                ForEach(0..<Metrics.itemCount, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                        innerShape
                            .fill(ChogumiColors.elevated.opacity(Metrics.cardTileOpacity))
                            .strokeBorder(
                                ChogumiColors.strokeSubtle,
                                lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                            )
                            .frame(height: ChogumiControlMetrics.stateVisualCircleSize)
                        Capsule()
                            .fill(ChogumiColors.skeletonFill)
                            .frame(width: Metrics.gridCaptionWidth, height: ChogumiSpacing.xxs)
                    }
                }
            }
        case .card:
            VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                innerShape
                    .fill(ChogumiColors.elevated.opacity(Metrics.cardTileOpacity))
                    .strokeBorder(
                        ChogumiColors.strokeSubtle,
                        lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                    )
                    .frame(height: Metrics.cardPreviewHeight)
                Capsule()
                    .fill(ChogumiColors.skeletonFill)
                    .frame(width: Metrics.cardTitleWidth, height: Metrics.cardTitleHeight)
                Capsule()
                    .fill(ChogumiColors.skeletonFill.opacity(Metrics.secondaryBarOpacity))
                    .frame(width: Metrics.cardSubtitleWidth, height: ChogumiSpacing.xxs)
            }
            .padding(ChogumiSpacing.xs)
            .background(ChogumiColors.elevated.opacity(Metrics.backingOpacity), in: innerShape)
        }
    }
}

private struct DiagonalHatchView: View {
    var body: some View {
        Canvas { context, size in
            let spacing = ChogumiSpacing.xs
            var path = Path()
            let total = size.width + size.height
            var offset: CGFloat = -size.height
            while offset <= total {
                path.move(to: CGPoint(x: offset, y: size.height))
                path.addLine(to: CGPoint(x: offset + size.height, y: 0))
                offset += spacing
            }
            context.stroke(
                path,
                with: .color(ChogumiColors.wireframeHatch),
                lineWidth: ChogumiControlMetrics.strokeBorderWidth
            )
        }
    }
}

// MARK: - 失败提示中心与液态玻璃横幅

/// 一条可重试的失败通知；只承载失败反馈，不用于成功提示。
public struct FailureNotice: Identifiable, Sendable {
    public let id: UUID
    public let failure: Failure
    public let message: String
    public let retryAction: (@MainActor () -> Void)?

    public init(
        id: UUID = UUID(),
        failure: Failure,
        message: String? = nil,
        retryAction: (@MainActor () -> Void)? = nil
    ) {
        self.id = id
        self.failure = failure
        self.message = message ?? failure.userMessage
        self.retryAction = retryAction
    }
}

/// 全应用单通道失败提示中心：同失败原因自动去重，不同失败按顺序排队并一次仅展示一条，
/// 每条当前展示提示（无论是否携带重试动作）默认在 3 秒后自动收起；经每条提示 ID 与单调递增世代令牌双重隔离，
/// 替换或重复触发时重置完整 3 秒窗口，手动关闭、点击重试或清空时立即取消挂起计时。
@Observable
@MainActor
public final class FailureNoticeCenter {
    /// 失败横幅默认自动消失时长（3 秒）。
    nonisolated public static let defaultAutoDismissDuration: Duration = .seconds(3)

    public private(set) var current: FailureNotice?
    public private(set) var queued: [FailureNotice] = []
    private var scopedBottomInsets: [UUID: CGFloat] = [:]
    @ObservationIgnored private let autoDismissDuration: Duration
    @ObservationIgnored private let sleep: @Sendable (Duration) async throws -> Void
    @ObservationIgnored private var activeTimerGeneration: UInt64 = 0
    @ObservationIgnored private var autoDismissTask: Task<Void, Never>?

    public nonisolated init(
        autoDismissDuration: Duration = FailureNoticeCenter.defaultAutoDismissDuration,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { duration in
            try await Task.sleep(for: duration)
        }
    ) {
        self.autoDismissDuration = autoDismissDuration
        self.sleep = sleep
    }

    isolated deinit {
        autoDismissTask?.cancel()
    }

    /// 跨 `UIHostingController` 边界注册的底部避让最大值；无活跃注册时回落至默认底边距。
    public var registeredBottomInset: CGFloat {
        scopedBottomInsets.values.max() ?? FailureNoticeBottomInsetPreferenceKey.defaultValue
    }

    /// 注册或更新某子视图树声明的底部避让内边距（供跨 `UIHostingController` 栈页同步给顶层宿主）。
    public func registerBottomInset(_ inset: CGFloat, id: UUID) {
        let resolved = inset.isFinite
            ? max(0, inset)
            : FailureNoticeBottomInsetPreferenceKey.defaultValue
        if scopedBottomInsets[id] != resolved {
            scopedBottomInsets[id] = resolved
        }
    }

    /// 注销离屏子视图树先前声明的底部避让内边距。
    public func unregisterBottomInset(id: UUID) {
        scopedBottomInsets.removeValue(forKey: id)
    }

    /// 投递一条失败提示；若当前或队列中已存在相同失败原因，则原地去重并在传入新 `retry` 时更新重试回调，
    /// 当前正在展示的同原因提示同步重置完整自动消失窗口。
    @discardableResult
    public func post(
        failure: Failure,
        message customMessage: String? = nil,
        retry: (@MainActor () -> Void)? = nil
    ) -> UUID {
        let message = customMessage ?? failure.userMessage
        if let active = current, active.failure == failure, active.message == message {
            if let retry {
                current = FailureNotice(
                    id: active.id,
                    failure: active.failure,
                    message: active.message,
                    retryAction: retry
                )
            }
            scheduleAutoDismiss(for: active.id)
            return active.id
        }
        if let index = queued.firstIndex(where: { $0.failure == failure && $0.message == message }) {
            let existing = queued[index]
            if let retry {
                queued[index] = FailureNotice(
                    id: existing.id,
                    failure: existing.failure,
                    message: existing.message,
                    retryAction: retry
                )
            }
            return existing.id
        }
        let notice = FailureNotice(failure: failure, message: message, retryAction: retry)
        if current == nil {
            current = notice
            scheduleAutoDismiss(for: notice.id)
        } else {
            queued.append(notice)
        }
        return notice.id
    }

    /// 关闭指定 `id` 的提示；若关闭的是当前展示条，则取消挂起计时并自动推进队列中的下一条（开启新完整计时窗口）。
    public func dismiss(id: UUID) {
        if current?.id == id {
            cancelAutoDismiss()
            if queued.isEmpty {
                current = nil
            } else {
                let next = queued.removeFirst()
                current = next
                scheduleAutoDismiss(for: next.id)
            }
        } else {
            queued.removeAll { $0.id == id }
        }
    }

    /// 清空当前与队列中的全部失败提示，并立即取消挂起计时。
    public func clearAll() {
        cancelAutoDismiss()
        current = nil
        queued.removeAll()
    }

    private func cancelAutoDismiss() {
        activeTimerGeneration &+= 1
        autoDismissTask?.cancel()
        autoDismissTask = nil
    }

    private func scheduleAutoDismiss(for noticeID: UUID) {
        cancelAutoDismiss()
        let generation = activeTimerGeneration
        let duration = max(.zero, autoDismissDuration)
        let sleepClosure = sleep
        autoDismissTask = Task { [weak self] in
            do {
                try await sleepClosure(duration)
            } catch {
                return
            }
            guard !Task.isCancelled,
                  let self,
                  self.activeTimerGeneration == generation,
                  self.current?.id == noticeID else {
                return
            }
            self.dismiss(id: noticeID)
        }
    }
}

/// 通知宿主底部避让内边距偏好键：供底部导航栏、拇指坞或浮层向上声明避让高度，防止失败横幅遮挡交互控件。
public struct FailureNoticeBottomInsetPreferenceKey: PreferenceKey {
    nonisolated public static let defaultValue: CGFloat = ChogumiControlMetrics.noticeDefaultBottomInset

    public nonisolated static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        guard next.isFinite else { return }
        value = max(value, max(0, next))
    }
}

/// 在安全区底部承载单条液态玻璃失败提示横幅的修饰器。
public struct FailureNoticeHost: ViewModifier {
    private let center: FailureNoticeCenter
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(center: FailureNoticeCenter) {
        self.center = center
    }

    public func body(content: Content) -> some View {
        let transitionAnimation = ChogumiMotion.resolved(
            center.current == nil ? ChogumiMotion.exit : ChogumiMotion.enter,
            reducedMotion: reduceMotion
        )
        let registeredInset = center.registeredBottomInset

        content
            .environment(\.chogumiFailureNotices, center)
            .overlayPreferenceValue(FailureNoticeBottomInsetPreferenceKey.self) { inset in
                let preferenceInset = inset.isFinite
                    ? max(0, inset)
                    : FailureNoticeBottomInsetPreferenceKey.defaultValue
                let resolvedInset = max(preferenceInset, registeredInset)

                ZStack(alignment: .bottom) {
                    Color.clear
                        .allowsHitTesting(false)

                    if let notice = center.current {
                        FailureNoticeBanner(
                            notice: notice,
                            onRetry: {
                                let action = notice.retryAction
                                center.dismiss(id: notice.id)
                                action?()
                            },
                            onDismiss: {
                                center.dismiss(id: notice.id)
                            }
                        )
                        .padding(.horizontal, ChogumiSpacing.md)
                        .padding(.bottom, resolvedInset)
                        .transition(
                            reduceMotion
                                ? .opacity
                                : .move(edge: .bottom).combined(with: .opacity)
                        )
                        .id(notice.id)
                    }
                }
                .animation(transitionAnimation, value: center.current?.id)
                .animation(
                    ChogumiMotion.resolved(ChogumiMotion.indicator, reducedMotion: reduceMotion),
                    value: resolvedInset
                )
            }
    }
}

private struct FailureNoticeBanner: View {
    let notice: FailureNotice
    let onRetry: @MainActor () -> Void
    let onDismiss: @MainActor () -> Void

    var body: some View {
        let shape = ChogumiCornerShape(radius: ChogumiRadius.lg)

        HStack(spacing: ChogumiSpacing.sm) {
            Image(systemName: "exclamationmark.circle.fill")
                .font(ChogumiTypography.body.weight(.semibold))
                .foregroundStyle(ChogumiColors.danger)
                .accessibilityHidden(true)

            Text(verbatim: notice.message)
                .font(ChogumiTypography.meta)
                .foregroundStyle(ChogumiColors.inkPrimary)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)

            if notice.retryAction != nil {
                Button(action: onRetry) {
                    SwiftUI.Label {
                        Text(verbatim: "重试")
                    } icon: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .labelStyle(.iconOnly)
                    .font(ChogumiTypography.actionCompact)
                    .foregroundStyle(ChogumiColors.accent)
                    .frame(
                        width: ChogumiControlMetrics.noticeBannerMinRetryHeight,
                        height: ChogumiControlMetrics.noticeBannerMinRetryHeight
                    )
                    .background(ChogumiColors.accentSoft, in: .circle)
                    .contentShape(.circle)
                }
                .buttonStyle(.plain)
            }

            Button(action: onDismiss) {
                SwiftUI.Label {
                    Text(verbatim: "关闭提示")
                } icon: {
                    Image(systemName: "xmark")
                }
                .labelStyle(.iconOnly)
                .font(ChogumiTypography.actionCompact)
                .foregroundStyle(ChogumiColors.inkSecondary)
                .frame(
                    width: ChogumiControlMetrics.noticeBannerDismissSide,
                    height: ChogumiControlMetrics.noticeBannerDismissSide
                )
                .contentShape(.circle)
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, ChogumiSpacing.md)
        .padding(.trailing, ChogumiSpacing.xs)
        .padding(.vertical, ChogumiSpacing.sm)
        .glassEffect(
            .regular.tint(ChogumiColors.danger.opacity(ChogumiControlMetrics.noticeBannerTintOpacity)),
            in: shape
        )
        .overlay {
            shape.strokeBorder(ChogumiColors.strokeSubtle, lineWidth: ChogumiControlMetrics.strokeHairlineWidth)
        }
        .accessibilityElement(children: .contain)
    }
}

private struct ChogumiFailureNoticesKey: EnvironmentKey {
    static let defaultValue: FailureNoticeCenter? = nil
}

public extension EnvironmentValues {
    /// 全应用共享的单通道失败提示中心；由应用壳层统一注入并挂载 `FailureNoticeHost`。
    var chogumiFailureNotices: FailureNoticeCenter? {
        get { self[ChogumiFailureNoticesKey.self] }
        set { self[ChogumiFailureNoticesKey.self] = newValue }
    }
}

private struct FailureNoticeBottomInsetModifier: ViewModifier {
    let inset: CGFloat
    @Environment(\.chogumiFailureNotices) private var notices
    @State private var registrationId = UUID()

    private var sanitizedInset: CGFloat {
        inset.isFinite ? max(0, inset) : FailureNoticeBottomInsetPreferenceKey.defaultValue
    }

    func body(content: Content) -> some View {
        content
            .preference(
                key: FailureNoticeBottomInsetPreferenceKey.self,
                value: sanitizedInset
            )
            .onAppear {
                notices?.registerBottomInset(sanitizedInset, id: registrationId)
            }
            .onChange(of: sanitizedInset) { _, newValue in
                notices?.registerBottomInset(newValue, id: registrationId)
            }
            .onDisappear {
                notices?.unregisterBottomInset(id: registrationId)
            }
    }
}

public extension View {
    /// 挂载统一失败提示宿主，仅用于呈现失败反馈。
    func failureNoticeHost(_ center: FailureNoticeCenter) -> some View {
        modifier(FailureNoticeHost(center: center))
    }

    /// 向上声明失败提示横幅应避让的底部内边距（如浮动底栏或底部搜索坞高度），同时跨越 `UIHostingController` 边界同步给顶层宿主。
    func chogumiNoticeBottomInset(_ inset: CGFloat) -> some View {
        modifier(FailureNoticeBottomInsetModifier(inset: inset))
    }
}
