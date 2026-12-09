import ChogumiModel
import SwiftUI

// MARK: - 整页状态机与纯推导

/// 服务端或会话不可达的细分类别，便于向用户解释具体中断原因。
public enum ServerOutageReason: Sendable, Equatable, Hashable {
    case http5xx(status: Int)
    case rateLimited
    case timeout
    case interrupted
    case webSessionRequired
}

/// 整页空态、未登录引导或占位页的文案与线框配置。
public struct PageStateCopy: Sendable, Equatable, Hashable {
    public let title: String
    public let message: String
    public let metadataParts: [String]
    public let wireframeStyle: EmptyWireframeView.WireframeStyle
    public let primaryActionTitle: String?
    public let secondaryActionTitle: String?

    public init(
        title: String,
        message: String,
        metadataParts: [String] = [],
        wireframeStyle: EmptyWireframeView.WireframeStyle = .list,
        primaryActionTitle: String? = nil,
        secondaryActionTitle: String? = nil
    ) {
        self.title = title
        self.message = message
        self.metadataParts = metadataParts
        self.wireframeStyle = wireframeStyle
        self.primaryActionTitle = primaryActionTitle
        self.secondaryActionTitle = secondaryActionTitle
    }
}

/// 全应用统一的整页状态机模型：严格区分初始化骨架、加载、已有内容、游客态、离线、服务端故障、其他错误、空态与占位态。
public enum PageState<Value: Sendable>: Sendable {
    case initializing
    case loading
    case content(Value, fromCache: Bool, isRefreshing: Bool)
    case unauthenticated(PageStateCopy?)
    case offline
    case serverUnavailable(ServerOutageReason)
    case failed(Failure)
    case empty(PageStateCopy?)
    case placeholder(PageStateCopy)
}

extension PageState: Equatable where Value: Equatable {}

/// 将领域失败 `Failure` 确定性映射为语义化的整页非内容状态。
public func resolvePageFailure<Value: Sendable>(from failure: Failure) -> PageState<Value> {
    if let outage = ServerOutageReason.from(failure) {
        return .serverUnavailable(outage)
    }
    switch failure {
    case .offline:
        return .offline
    case .notLoggedIn:
        return .unauthenticated(nil)
    default:
        return .failed(failure)
    }
}

/// 结合启动初始化状态、登录要求与 `Load<Value>` 推导整页界面状态；
/// 优先校验 `isInitializing` 以杜绝冷启动首帧闪烁游客引导或报错。
public func resolvePageState<Value: Sendable>(
    from load: Load<Value>,
    isInitializing: Bool = false,
    isAuthenticated: Bool = true,
    requiresAuth: Bool = false,
    isRefreshing: Bool = false,
    isEmpty: (Value) -> Bool
) -> PageState<Value> {
    if isInitializing {
        return .initializing
    }
    if requiresAuth && !isAuthenticated {
        return .unauthenticated(nil)
    }
    switch load {
    case .pending:
        return .loading
    case .ready(let value, let fromCache):
        if isEmpty(value) {
            return .empty(nil)
        }
        return .content(value, fromCache: fromCache, isRefreshing: isRefreshing)
    case .failed(let failure):
        return resolvePageFailure(from: failure)
    }
}

/// 集合类型便捷重载：空集合自动落入 `.empty(nil)`。
public func resolvePageState<Value: Collection & Sendable>(
    from load: Load<Value>,
    isInitializing: Bool = false,
    isAuthenticated: Bool = true,
    requiresAuth: Bool = false,
    isRefreshing: Bool = false
) -> PageState<Value> {
    resolvePageState(
        from: load,
        isInitializing: isInitializing,
        isAuthenticated: isAuthenticated,
        requiresAuth: requiresAuth,
        isRefreshing: isRefreshing,
        isEmpty: \.isEmpty
    )
}

// MARK: - 失败语义标题与图标真源

internal extension ServerOutageReason {
    static func from(_ failure: Failure) -> ServerOutageReason? {
        switch failure {
        case .timeout:
            .timeout
        case .interrupted:
            .interrupted
        case .http(let status, _) where (500...599).contains(status):
            .http5xx(status: status)
        case .http(429, _):
            .rateLimited
        case .rejected(.webLoginRequired):
            .webSessionRequired
        default:
            nil
        }
    }
}

internal enum PageFailurePresentation {
    static func semanticTitle(for failure: Failure) -> String {
        if let outage = ServerOutageReason.from(failure) {
            return semanticTitle(for: outage)
        }
        switch failure {
        case .offline:
            return "网络连接不可用"
        case .http(let status, _):
            switch status {
            case 401:
                return "登录状态已失效"
            case 403:
                return "无权访问"
            case 404:
                return "未找到内容"
            default:
                return "加载未能完成"
            }
        case .storage:
            return "本地数据读取失败"
        case .badResponse:
            return "数据解析异常"
        case .notLoggedIn:
            return "尚未登录"
        case .sessionChanged:
            return "账号状态已变更"
        case .timeout, .interrupted, .rejected, .unknown:
            return "加载未能完成"
        }
    }

    static func symbolName(for failure: Failure) -> String {
        if let outage = ServerOutageReason.from(failure) {
            return symbolName(for: outage)
        }
        switch failure {
        case .offline:
            return "wifi.slash"
        case .notLoggedIn:
            return "person.crop.circle"
        default:
            return "exclamationmark.triangle"
        }
    }

    static func tint(for failure: Failure) -> Color {
        if let outage = ServerOutageReason.from(failure) {
            return tint(for: outage)
        }
        switch failure {
        case .offline, .notLoggedIn:
            return ChogumiColors.inkSecondary
        default:
            return ChogumiColors.danger
        }
    }

    static func semanticTitle(for outage: ServerOutageReason) -> String {
        switch outage {
        case .http5xx:
            "服务端暂时不可用"
        case .rateLimited:
            "请求过于频繁"
        case .timeout:
            "请求超时"
        case .interrupted:
            "连接已中断"
        case .webSessionRequired:
            "需要网页会话"
        }
    }

    static func message(for outage: ServerOutageReason) -> String {
        switch outage {
        case .http5xx(let status):
            Failure.http(status: status).userMessage
        case .rateLimited:
            Failure.http(status: 429).userMessage
        case .timeout:
            Failure.timeout.userMessage
        case .interrupted:
            Failure.interrupted.userMessage
        case .webSessionRequired:
            Failure.rejected(.webLoginRequired).userMessage
        }
    }

    static func symbolName(for outage: ServerOutageReason) -> String {
        switch outage {
        case .http5xx:
            "exclamationmark.icloud"
        case .rateLimited, .timeout:
            "clock.badge.exclamationmark"
        case .interrupted:
            "wifi.exclamationmark"
        case .webSessionRequired:
            "person.badge.key"
        }
    }

    static func tint(for outage: ServerOutageReason) -> Color {
        switch outage {
        case .http5xx, .rateLimited, .timeout, .interrupted, .webSessionRequired:
            ChogumiColors.warning
        }
    }
}

// MARK: - 共享状态视觉原语

/// 统一 `64×64` 语义圆形状态徽标，所有整页异常与引导页共用同一尺度与描边。
public struct SemanticStatusBadge: View {
    public let systemImage: String
    public let tint: Color

    public init(
        systemImage: String,
        tint: Color = ChogumiColors.inkSecondary
    ) {
        self.systemImage = systemImage
        self.tint = tint
    }

    public var body: some View {
        Image(systemName: systemImage)
            .font(.system(.title2, design: .default, weight: .regular))
            .foregroundStyle(tint)
            .frame(
                width: ChogumiControlMetrics.stateVisualCircleSize,
                height: ChogumiControlMetrics.stateVisualCircleSize
            )
            .background {
                Circle()
                    .fill(ChogumiColors.surface)
                    .strokeBorder(ChogumiColors.strokeSubtle, lineWidth: ChogumiControlMetrics.strokeBorderWidth)
            }
            .accessibilityHidden(true)
    }
}

/// 整页状态垂直居中滚动舞台：
/// - 以安全视口高度为最小居中底高（经零宽 `.containerRelativeFrame(.vertical)` 舞台撑杆置于 `ZStack(alignment: .center)`），
///   当内容矮于视口时严格居中于顶栏与底栏之间；
/// - 当可用视口较矮或内容较高时（例如弹出键盘的搜索浮层、iPhone 横屏或无障碍大字号），
///   内容按自然固有高度自由撑开而不受视口高度上限挤压，保持完整纵向滚动、`.refreshable` 与 iOS 26 顶部柔边虚化。
public struct PageStateScrollStage<Content: View>: View {
    private let canvasColor: Color?
    private let onRefresh: (@Sendable () async -> Void)?
    private let content: () -> Content

    public init(
        canvasColor: Color? = nil,
        onRefresh: (@Sendable () async -> Void)? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.canvasColor = canvasColor
        self.onRefresh = onRefresh
        self.content = content
    }

    public var body: some View {
        ScrollView(.vertical) {
            PageStateStageContent(content: content)
        }
        .modifier(ScrollSoftTopEdgeModifier())
        .modifier(OptionalRefreshableModifier(onRefresh: onRefresh))
        .modifier(OptionalCanvasBackgroundModifier(canvasColor: canvasColor))
    }
}

private struct PageStateStageContent<Content: View>: View {
    let content: () -> Content

    var body: some View {
        ZStack(alignment: .center) {
            Color.clear
                .frame(width: 0)
                .containerRelativeFrame(.vertical)
                .allowsHitTesting(false)
                .accessibilityHidden(true)

            content()
                .frame(maxWidth: .infinity)
                .padding(.vertical, ChogumiSpacing.xl)
        }
    }
}

struct ScrollSoftTopEdgeModifier: ViewModifier {
    func body(content: Content) -> some View {
        #if os(iOS)
        content.scrollEdgeEffectStyle(.soft, for: .top)
        #else
        content
        #endif
    }
}

private struct OptionalRefreshableModifier: ViewModifier {
    let onRefresh: (@Sendable () async -> Void)?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let onRefresh {
            content.refreshable {
                await onRefresh()
            }
        } else {
            content
        }
    }
}

private struct OptionalCanvasBackgroundModifier: ViewModifier {
    let canvasColor: Color?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let canvasColor {
            if canvasColor == ChogumiColors.canvas {
                content.background {
                    ChogumiCanvasBackdrop()
                }
            } else {
                content.background(canvasColor.ignoresSafeArea())
            }
        } else {
            content
        }
    }
}

/// 统一整页非内容状态视图：覆盖初始化骨架、加载骨架、游客引导、离线、服务端故障、错误、空态与占位态，
/// 严格锁定 `pageTitle` + `body`（`maxWidth: 280`）+ 统一圆形徽标/线框预览 + 主/次按钮层级。
public struct PageStatusView: View {
    fileprivate enum VisualKind {
        case badge(systemImage: String, tint: Color)
        case wireframe(EmptyWireframeView.WireframeStyle)
    }

    private enum Mode {
        case skeleton
        case status(
            visual: VisualKind,
            title: String,
            message: String,
            metadataParts: [String],
            primaryTitle: String?,
            secondaryTitle: String?
        )
        case emptyContent
    }

    private let mode: Mode
    private let onPrimaryAction: (@MainActor () -> Void)?
    private let onSecondaryAction: (@MainActor () -> Void)?

    public init<Value: Sendable>(
        state: PageState<Value>,
        primaryActionTitle: String? = nil,
        secondaryActionTitle: String? = nil,
        onPrimaryAction: (@MainActor () -> Void)? = nil,
        onSecondaryAction: (@MainActor () -> Void)? = nil
    ) {
        self.onPrimaryAction = onPrimaryAction
        self.onSecondaryAction = onSecondaryAction

        switch state {
        case .initializing, .loading:
            self.mode = .skeleton

        case .content:
            self.mode = .emptyContent

        case .unauthenticated(let copy):
            self.mode = .status(
                visual: .badge(systemImage: "person.crop.circle", tint: ChogumiColors.inkSecondary),
                title: copy?.title ?? SignInPrompt.defaultTitle,
                message: copy?.message ?? SignInPrompt.defaultMessage,
                metadataParts: copy?.metadataParts ?? [],
                primaryTitle: primaryActionTitle ?? copy?.primaryActionTitle ?? SignInPrompt.defaultActionTitle,
                secondaryTitle: secondaryActionTitle ?? copy?.secondaryActionTitle
            )

        case .offline:
            self.mode = .status(
                visual: .badge(systemImage: "wifi.slash", tint: ChogumiColors.inkSecondary),
                title: PageFailurePresentation.semanticTitle(for: .offline),
                message: Failure.offline.userMessage,
                metadataParts: [],
                primaryTitle: primaryActionTitle ?? "重试",
                secondaryTitle: secondaryActionTitle
            )

        case .serverUnavailable(let reason):
            let defaultPrimary = reason == .webSessionRequired ? "前往登录" : "重试"
            self.mode = .status(
                visual: .badge(
                    systemImage: PageFailurePresentation.symbolName(for: reason),
                    tint: PageFailurePresentation.tint(for: reason)
                ),
                title: PageFailurePresentation.semanticTitle(for: reason),
                message: PageFailurePresentation.message(for: reason),
                metadataParts: [],
                primaryTitle: primaryActionTitle ?? defaultPrimary,
                secondaryTitle: secondaryActionTitle
            )

        case .failed(let failure):
            self.mode = .status(
                visual: .badge(
                    systemImage: PageFailurePresentation.symbolName(for: failure),
                    tint: PageFailurePresentation.tint(for: failure)
                ),
                title: PageFailurePresentation.semanticTitle(for: failure),
                message: failure.userMessage,
                metadataParts: [],
                primaryTitle: primaryActionTitle ?? "重试",
                secondaryTitle: secondaryActionTitle
            )

        case .empty(let copy):
            self.mode = .status(
                visual: .wireframe(copy?.wireframeStyle ?? .list),
                title: copy?.title ?? "暂无内容",
                message: copy?.message ?? "当前还没有可展示的内容。",
                metadataParts: copy?.metadataParts ?? [],
                primaryTitle: primaryActionTitle ?? copy?.primaryActionTitle,
                secondaryTitle: secondaryActionTitle ?? copy?.secondaryActionTitle
            )

        case .placeholder(let copy):
            self.mode = .status(
                visual: .wireframe(copy.wireframeStyle),
                title: copy.title,
                message: copy.message,
                metadataParts: copy.metadataParts,
                primaryTitle: primaryActionTitle ?? copy.primaryActionTitle,
                secondaryTitle: secondaryActionTitle ?? copy.secondaryActionTitle
            )
        }
    }

    public var body: some View {
        switch mode {
        case .skeleton:
            PageStateSkeletonView()

        case .emptyContent:
            EmptyView()

        case .status(let visual, let title, let message, let metadataParts, let primaryTitle, let secondaryTitle):
            PageStatusContentView(
                visual: visual,
                title: title,
                message: message,
                metadataParts: metadataParts,
                primaryTitle: primaryTitle,
                secondaryTitle: secondaryTitle,
                onPrimaryAction: onPrimaryAction,
                onSecondaryAction: onSecondaryAction
            )
        }
    }
}

private struct PageStatusContentView: View {
    let visual: PageStatusView.VisualKind
    let title: String
    let message: String
    let metadataParts: [String]
    let primaryTitle: String?
    let secondaryTitle: String?
    let onPrimaryAction: (@MainActor () -> Void)?
    let onSecondaryAction: (@MainActor () -> Void)?

    var body: some View {
        VStack(spacing: ChogumiSpacing.lg) {
            PageStatusVisualView(visual: visual)

            VStack(spacing: ChogumiSpacing.xs) {
                if !title.isEmpty {
                    Text(verbatim: title)
                        .font(ChogumiTypography.pageTitle)
                        .foregroundStyle(ChogumiColors.inkPrimary)
                        .multilineTextAlignment(.center)
                }

                if !message.isEmpty {
                    Text(verbatim: message)
                        .font(ChogumiTypography.body)
                        .foregroundStyle(ChogumiColors.inkSecondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: ChogumiControlMetrics.stateCopyMaxWidth)
                }

                if !metadataParts.isEmpty {
                    MetaText(metadataParts)
                        .padding(.top, ChogumiSpacing.xxs)
                }
            }

            PageStatusActionsView(
                primaryTitle: primaryTitle,
                secondaryTitle: secondaryTitle,
                onPrimaryAction: onPrimaryAction,
                onSecondaryAction: onSecondaryAction
            )
        }
        .padding(.vertical, ChogumiSpacing.xxl)
        .padding(.horizontal, ChogumiSpacing.xl)
        .frame(maxWidth: .infinity)
    }
}

private struct PageStatusVisualView: View {
    let visual: PageStatusView.VisualKind

    var body: some View {
        switch visual {
        case .badge(let systemImage, let tint):
            SemanticStatusBadge(systemImage: systemImage, tint: tint)
        case .wireframe(let style):
            EmptyWireframeArtwork(style: style)
        }
    }
}

private struct PageStatusActionsView: View {
    let primaryTitle: String?
    let secondaryTitle: String?
    let onPrimaryAction: (@MainActor () -> Void)?
    let onSecondaryAction: (@MainActor () -> Void)?

    private var hasPrimary: Bool {
        primaryTitle.map { !$0.isEmpty } == true && onPrimaryAction != nil
    }

    private var hasSecondary: Bool {
        secondaryTitle.map { !$0.isEmpty } == true && onSecondaryAction != nil
    }

    var body: some View {
        if hasPrimary || hasSecondary {
            VStack(spacing: ChogumiSpacing.xs) {
                if let primaryTitle, !primaryTitle.isEmpty, let onPrimaryAction {
                    ChogumiPrimaryButton(
                        primaryTitle,
                        systemImage: Self.semanticSymbol(for: primaryTitle),
                        variant: .glassProminent,
                        action: onPrimaryAction
                    )
                }
                if let secondaryTitle, !secondaryTitle.isEmpty, let onSecondaryAction {
                    ChogumiSecondaryButton(
                        secondaryTitle,
                        systemImage: Self.semanticSymbol(for: secondaryTitle),
                        variant: .glass,
                        action: onSecondaryAction
                    )
                }
            }
        }
    }

    private static func semanticSymbol(for title: String) -> String {
        if title.contains("设置") {
            return "gearshape"
        }
        if title.contains("重试") || title.contains("刷新") || title.contains("重新") {
            return "arrow.clockwise"
        }
        if title.contains("登录") {
            return "person.crop.circle"
        }
        if title.contains("搜索") || title.contains("找") {
            return "magnifyingglass"
        }
        if title.contains("浏览器") || title.contains("网页") {
            return "safari"
        }
        if title.contains("小组") {
            return "square.grid.2x2"
        }
        if title.contains("清除") || title.contains("重置") || title.contains("全部") {
            return "arrow.uturn.backward"
        }
        if title.contains("新建") || title.contains("添加") {
            return "plus"
        }
        return "arrow.right.circle"
    }
}

private struct PageStateSkeletonView: View {
    var body: some View {
        let shape = ChogumiCornerShape(radius: ChogumiRadius.lg)

        VStack(alignment: .leading, spacing: ChogumiSpacing.md) {
            Capsule()
                .fill(ChogumiColors.skeletonFill)
                .frame(
                    width: ChogumiControlMetrics.skeletonHeadingWidth,
                    height: ChogumiControlMetrics.skeletonHeadingHeight
                )

            VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                Capsule()
                    .fill(ChogumiColors.skeletonFill)
                    .frame(maxWidth: .infinity)
                    .frame(height: ChogumiControlMetrics.skeletonBodyHeight)

                Capsule()
                    .fill(ChogumiColors.skeletonFill)
                    .frame(
                        width: ChogumiControlMetrics.skeletonTrailingLineWidth,
                        height: ChogumiControlMetrics.skeletonBodyHeight
                    )
            }

            Capsule()
                .fill(ChogumiColors.skeletonFill)
                .frame(
                    width: ChogumiControlMetrics.primaryButtonMinWidth,
                    height: ChogumiControlMetrics.primaryButtonMinHeight
                )
        }
        .padding(ChogumiSpacing.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            shape
                .fill(ChogumiColors.elevated)
                .strokeBorder(ChogumiColors.strokeSubtle, lineWidth: ChogumiControlMetrics.strokeBorderWidth)
        }
        .padding(.horizontal, ChogumiSpacing.lg)
        .accessibilityHidden(true)
    }
}

#if DEBUG
#Preview("Page Status - Offline") {
    PageStateScrollStage(canvasColor: ChogumiColors.canvas) {
        PageStatusView(state: PageState<Never>.offline, onPrimaryAction: {})
    }
}

#Preview("Page Status - Guest") {
    PageStateScrollStage(canvasColor: ChogumiColors.canvas) {
        PageStatusView(state: PageState<Never>.unauthenticated(nil), onPrimaryAction: {})
    }
}
#endif
