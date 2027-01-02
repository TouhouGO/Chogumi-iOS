import ChogumiModel
import Foundation
import Observation
import SwiftUI
import Synchronization
#if canImport(UIKit)
import UIKit
import UIKit.UIGestureRecognizerSubclass
#endif

// MARK: - 页面过渡动画统一管理层

/// 全应用页面级路由切换的语义类别：所有页面跳转、返回、弹层与全屏呈现先归类为语义角色，再交由 `ChogumiTransitionPolicy` 统一解析。
public enum ChogumiPageTransitionKind: Sendable, Equatable, Hashable, CaseIterable {
    /// 压栈进入次级页面（无卡片源锚点时走原生侧推；具备同栈离散卡片源锚点时连续展开）。
    case push
    /// 从导航栈返回上一层。
    case pop
    /// 顶层一级标签或根页面之间互切。
    case topLevel
    /// 常规模态半屏或表单弹层呈现与收起（无锚定触发源）。
    case sheet
    /// 锚定在触发控件或工具栏按钮上的模态弹层呈现（支持缩放连续展开）。
    case anchoredSheet
    /// 由实体卡片展开的全屏覆层（如「我的生涯」背板展开至故事播放器）。
    case fullScreenCard
    /// 全屏媒体图片查看器（由原图位置飞入与拖拽归位）。
    case mediaViewer

    /// 由同栈离散竖版海报卡或人物网格卡连续展开二级详情页（作品详情与角色/人物详情），共享导航压栈侧滑返回语义。
    public nonisolated static let cardExpand: Self = .push
}

/// 路由切换最终落定的执行策略：统一收束系统原生管线、连续容器缩放、媒体英雄飞入与减弱动态回落。
public enum ChogumiTransitionBehavior: Sendable, Equatable, Hashable, CaseIterable {
    /// 使用系统原生导航栈 / 弹层过渡管线（保留系统交互式侧滑返回、安全区联动与帧率调度）。
    case systemDefault
    /// SwiftUI 原生连续容器缩放过渡（`.navigationTransition(.zoom(sourceID:in:))`），仅在非减弱动态且具备源锚点时启用。
    case zoom
    /// 媒体查看器 UIKit 英雄浮层缩放飞入过渡，仅在非减弱动态且具备源锚点时启用。
    case heroOverlayZoom
    /// 系统开启「减弱动态效果」时的克制淡变（150ms，零大位移、零错峰延时）。
    case reducedCrossFade
    /// 无过渡即时切换。
    case instant
}

/// 单次页面过渡的确定性规范元数据：集中承载过渡行为、参考时长、交互返回支持与源页面不透明度约束，
/// 所有路由、弹层与媒体查看器统一经此规范解析而不各自硬编码转场分支。
public struct ChogumiTransitionSpec: Sendable, Equatable, Hashable {
    public let kind: ChogumiPageTransitionKind
    public let behavior: ChogumiTransitionBehavior
    public let duration: Double
    public let allowsInteractivePop: Bool
    public let preservesSourceOpacity: Bool

    public nonisolated init(
        kind: ChogumiPageTransitionKind,
        behavior: ChogumiTransitionBehavior,
        duration: Double,
        allowsInteractivePop: Bool,
        preservesSourceOpacity: Bool
    ) {
        self.kind = kind
        self.behavior = behavior
        self.duration = duration.isFinite ? max(0, duration) : 0
        self.allowsInteractivePop = allowsInteractivePop
        self.preservesSourceOpacity = preservesSourceOpacity
    }

    /// 供视图层显式动画事务使用的 `Animation?`：原生托管、缩放管线或瞬时切换返回 `nil`，减弱动态淡变返回 `ChogumiMotion.reducedCrossFade`。
    public var resolvedAnimation: Animation? {
        switch behavior {
        case .systemDefault, .zoom, .heroOverlayZoom, .instant:
            nil
        case .reducedCrossFade:
            ChogumiMotion.reducedCrossFade
        }
    }
}

/// 强类型复合过渡源标识：通过 `surface`、`section` 与 `itemID` 三元组物理隔离同屏重复条目
/// （如「今日」待看与追更时间表、「每日放送」我在追与海报墙），避免同一视觉 ID 碰撞。
public struct ChogumiTransitionSourceID: Hashable, Sendable {
    public let surface: String
    public let section: String
    public let itemID: String

    public nonisolated init(surface: String, section: String, itemID: String) {
        self.surface = surface
        self.section = section
        self.itemID = itemID
    }

    /// 构造弹层触发按钮或工具栏项的过渡源标识。
    public nonisolated static func sheetTrigger(surface: String, id: String) -> Self {
        Self(surface: surface, section: "sheetTrigger", itemID: id)
    }

    /// 构造评论楼层或动态贴贴芯片 / 贴贴投票项触发「贴贴」人员抽屉的过渡源标识。
    public nonisolated static func reactionUsersTrigger(
        target: ReactionUsersTarget,
        reactionValue: Int,
        sourceKind: ReactionUsersSourceKind = .chip
    ) -> Self {
        let targetPrefix: String = switch target {
        case .comment(let id):
            "comment:\(String(id))"
        case .timeline(let id):
            "timeline:\(String(id))"
        }
        return Self(
            surface: "reactionUsers",
            section: sourceKind.transitionSection,
            itemID: "\(targetPrefix)#r\(String(reactionValue))"
        )
    }

    /// 构造个人主页「我的生涯」背板卡片的过渡源标识。
    public nonisolated static func careerMonolith(userKey: String) -> Self {
        Self(surface: "profile", section: "careerMonolith", itemID: userKey)
    }

    /// 构造全局图片查看器源视图的过渡源标识（按表面、分区与条目键三元组隔离）。
    public nonisolated static func imageViewer(
        surface: String,
        section: String,
        itemID: String
    ) -> Self {
        Self(surface: surface, section: section, itemID: itemID)
    }

    /// 构造分标签导航压栈卡片连续缩放的过渡源标识（按表面、导航栈深度与实例令牌隔离同屏重复条目及递归压栈）。
    public nonisolated static func cardZoom(
        surface: String,
        stackDepth: Int = 0,
        target: ChogumiPushZoomTarget,
        instanceToken: UInt64? = nil
    ) -> Self {
        let itemKey = if let instanceToken {
            "\(target.sourceItemKey)#\(instanceToken)"
        } else {
            target.sourceItemKey
        }
        return Self(
            surface: surface,
            section: "cardZoom.d\(max(0, stackDepth))",
            itemID: itemKey
        )
    }
}

/// 分标签导航压栈卡片连续缩放的纯领域目标标识（零耦合 App 壳层路由枚举与导航闭包）。
public enum ChogumiPushZoomTarget: Hashable, Sendable {
    case subject(id: Int)
    case mono(type: MonoType, id: Int)
    /// 供需要跨角色/人物通用匹配的场景使用：匹配同 ID 的角色或人物详情推入，自动忽略用户主页等其他路由。
    case monoSeed(id: Int)

    public nonisolated var isValid: Bool {
        switch self {
        case .subject(let id), .mono(_, let id), .monoSeed(let id):
            id > 0
        }
    }

    /// 判断卡片记录的触达目标是否与即将推入的目标路由一致。
    public nonisolated func matches(_ destination: ChogumiPushZoomTarget) -> Bool {
        guard isValid, destination.isValid else { return false }
        switch (self, destination) {
        case (.subject(let lhs), .subject(let rhs)):
            return lhs == rhs
        case (.mono(let lhsType, let lhsID), .mono(let rhsType, let rhsID)):
            return lhsType == rhsType && lhsID == rhsID
        case (.monoSeed(let seed), .mono(_, let rhsID)),
             (.mono(_, let rhsID), .monoSeed(let seed)):
            return seed == rhsID
        case (.monoSeed(let lhs), .monoSeed(let rhs)):
            return lhs == rhs
        default:
            return false
        }
    }

    public nonisolated var sourceItemKey: String {
        switch self {
        case .subject(let id):
            "subject:\(id)"
        case .mono(let type, let id):
            "mono:\(type.rawValue):\(id)"
        case .monoSeed(let id):
            "monoSeed:\(id)"
        }
    }
}

public extension EnvironmentValues {
    /// 当前顶层标签 `NavigationStack` 专属的卡片连续缩放命名空间；全站搜索浮层、侧栏与模态面板保持 `nil` 以阻断跨栈错配。
    @Entry var chogumiTabZoomNamespace: Namespace.ID? = nil
    /// 当前视图在所属标签 `NavigationStack` 中所处的层级深度（根页为 `0`，每推入一层递增 `1`），隔离 `Subject -> Mono -> Subject` 递归压栈源标识。
    @Entry var chogumiZoomStackDepth: Int = 0
}

/// 全局图片查看器英雄浮层缩放过渡的参数真源：
/// 集中收束展开/归位弹簧时长、阻尼比、松手初速上限、顶栏错峰淡入淡出比例与源图可见重叠阈值，
/// 避免在 UIKit 控制器与 SwiftUI 修饰符内散落魔法数字。
public enum ChogumiHeroOverlayTransitionMetrics {
    /// 展开英雄缩放主弹簧时长（秒）。
    public nonisolated static let openDuration: TimeInterval = 0.42
    /// 展开英雄缩放主弹簧阻尼比。
    public nonisolated static let openDampingRatio: CGFloat = 0.88
    /// 归位英雄缩放主弹簧时长（秒）。
    public nonisolated static let closeDuration: TimeInterval = 0.36
    /// 归位英雄缩放主弹簧阻尼比。
    public nonisolated static let closeDampingRatio: CGFloat = 0.90
    /// 归位弹簧归一化初速幅值上限（单位距离/秒）。
    public nonisolated static let maxInitialVelocity: CGFloat = 12.0

    /// 展开期间顶栏浮钮开始淡入的进度阈值（`0...1`）。
    public nonisolated static let openChromeFadeStartFraction: Double = 0.45
    /// 关闭期间顶栏浮钮完全淡出的进度阈值（`0...1`）。
    public nonisolated static let closeChromeFadeEndFraction: Double = 0.30

    /// 源视图认定在当前视口内可见的最小交集面积占比（`0...1`）。
    public nonisolated static let minimumVisibleOverlapRatio: CGFloat = 0.15
    /// 源视图合法锚点的最小宽高尺寸（pt）。
    public nonisolated static let minimumAnchorDimension: CGFloat = 4.0

    /// 减弱动态模式下的克制淡变时长（复用 `ChogumiMotion.reducedCrossFadeDuration`）。
    public nonisolated static let reducedMotionFadeDuration: TimeInterval = ChogumiMotion.reducedCrossFadeDuration
    /// 无可见源图或首帧未命中缓存时的常规交叉淡变时长（秒）。
    public nonisolated static let fallbackFadeDuration: TimeInterval = 0.22
    /// 单击切换顶栏浮钮显隐的淡变时长（秒）。
    public nonisolated static let chromeToggleDuration: TimeInterval = 0.22
    /// 拖拽未达关闭阈值时的回弹复位弹簧时长（秒）。
    public nonisolated static let dragCancelRestoreDuration: TimeInterval = 0.34
    /// 拖拽未达关闭阈值时的回弹复位弹簧阻尼比。
    public nonisolated static let dragCancelRestoreDampingRatio: CGFloat = 0.86
    /// 拖拽触发关闭但目标源图已滚出屏幕时的沿向退场淡出时长（秒）。
    public nonisolated static let dragExitFallbackDuration: TimeInterval = 0.22
    /// 拖拽屏外退场时相对视口高度的最小纵向滑出比例。
    public nonisolated static let dragExitFallbackVerticalHeightRatio: CGFloat = 0.36
    /// 拖拽屏外退场时延续横向位移的惯性倍率。
    public nonisolated static let dragExitFallbackHorizontalMultiplier: CGFloat = 1.15

    /// 判定某轴向位移是否过小而不应作为初速分母的保护阈值（pt）。
    public nonisolated static let minimumVelocityDistance: CGFloat = 1.0

    /// 将手势松手速度（pt/s）与起终点位移（`target - start`，pt）归一化为 UIKit `UISpringTimingParameters` 所需的有限 `CGVector` 初速。
    /// 位移过小或输入非有限时该轴安全归零，结果按 `[-maxMagnitude, maxMagnitude]` 钳制。
    public nonisolated static func initialSpringVelocity(
        gestureVelocity: CGPoint,
        distance: CGVector,
        maxMagnitude: CGFloat = maxInitialVelocity
    ) -> CGVector {
        let cap = maxMagnitude.isFinite ? max(0, maxMagnitude) : 0
        guard cap > 0 else { return .zero }

        func normalizedAxis(velocity: CGFloat, delta: CGFloat) -> CGFloat {
            guard velocity.isFinite, delta.isFinite, abs(delta) >= minimumVelocityDistance else {
                return 0
            }
            let raw = velocity / delta
            guard raw.isFinite else { return 0 }
            return min(max(raw, -cap), cap)
        }

        return CGVector(
            dx: normalizedAxis(velocity: gestureVelocity.x, delta: distance.dx),
            dy: normalizedAxis(velocity: gestureVelocity.y, delta: distance.dy)
        )
    }
}

/// 全应用页面过渡策略唯一真源：统一收束所有路由切换的语义、连续容器缩放准入条件与无障碍减弱动态回落。
/// 开启 `accessibilityReduceMotion` 时绝不返回 `.zoom` 或 `.heroOverlayZoom`，
/// 导航推入与锚定弹层回落 `.systemDefault`（交由系统原生减弱动态处理），常规弹层与媒体查看器回落 150ms `.reducedCrossFade`，顶层切换回落 `.instant`。
public enum ChogumiTransitionPolicy {
    /// 按页面切换语义、是否具备源锚点及 `accessibilityReduceMotion` 解析确定性过渡规范。
    public nonisolated static func resolve(
        kind: ChogumiPageTransitionKind,
        hasSource: Bool = false,
        reducedMotion: Bool
    ) -> ChogumiTransitionSpec {
        let allowsInteractivePop: Bool = switch kind {
        case .push, .pop:
            true
        case .topLevel, .sheet, .anchoredSheet, .fullScreenCard, .mediaViewer:
            false
        }

        let preservesSourceOpacity: Bool = switch kind {
        case .topLevel:
            false
        case .push, .pop, .sheet, .anchoredSheet, .fullScreenCard, .mediaViewer:
            true
        }

        if reducedMotion {
            let behavior: ChogumiTransitionBehavior = switch kind {
            case .push, .pop, .anchoredSheet, .fullScreenCard:
                .systemDefault
            case .sheet, .mediaViewer:
                .reducedCrossFade
            case .topLevel:
                .instant
            }
            let duration: Double = behavior == .reducedCrossFade ? ChogumiMotion.reducedCrossFadeDuration : 0
            return ChogumiTransitionSpec(
                kind: kind,
                behavior: behavior,
                duration: duration,
                allowsInteractivePop: allowsInteractivePop,
                preservesSourceOpacity: preservesSourceOpacity
            )
        }

        let behavior: ChogumiTransitionBehavior = switch kind {
        case .push, .anchoredSheet, .fullScreenCard:
            hasSource ? .zoom : .systemDefault
        case .mediaViewer:
            hasSource ? .heroOverlayZoom : .systemDefault
        case .pop, .topLevel, .sheet:
            .systemDefault
        }

        return ChogumiTransitionSpec(
            kind: kind,
            behavior: behavior,
            duration: 0,
            allowsInteractivePop: allowsInteractivePop,
            preservesSourceOpacity: preservesSourceOpacity
        )
    }

    /// 单滚动容器内原位切换使用的纯淡入淡出过渡（避免对超长可滚内容套用顶部锚点缩放引起深滚动跳动）。
    public nonisolated static var inPlaceFadeTransition: AnyTransition {
        .opacity
    }

    /// 校验过渡源圆角半径：仅放行有限且严格大于 0 的数值，供 `RoundedRectangle` 裁切使用。
    public nonisolated static func normalizedSourceCornerRadius(_ cornerRadius: CGFloat?) -> CGFloat? {
        guard let cornerRadius, cornerRadius.isFinite, cornerRadius > 0 else {
            return nil
        }
        return cornerRadius
    }

    /// nil 表示全幅矩形源，无需额外裁切。声明了圆角的卡片仍须使用有效正半径。
    public nonisolated static func acceptsCardZoomSource(cornerRadius: CGFloat?) -> Bool {
        cornerRadius == nil || normalizedSourceCornerRadius(cornerRadius) != nil
    }
}

// MARK: - SwiftUI 触发锚定弹层与全屏卡片缩放修饰符

private struct ChogumiResolvedNavigationTransitionModifier: ViewModifier {
    let sourceID: ChogumiTransitionSourceID?
    let namespace: Namespace.ID?
    let kind: ChogumiPageTransitionKind

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @ViewBuilder
    func body(content: Content) -> some View {
        let spec = ChogumiTransitionPolicy.resolve(
            kind: kind,
            hasSource: sourceID != nil && namespace != nil,
            reducedMotion: reduceMotion
        )
        #if os(iOS)
        if #available(iOS 27.0, *) {
            let transition: AnyNavigationTransition = if spec.behavior == .zoom,
                let sourceID,
                let namespace {
                AnyNavigationTransition(.zoom(sourceID: sourceID, in: namespace))
            } else {
                AnyNavigationTransition(.automatic)
            }
            content.navigationTransition(transition)
        } else {
            if spec.behavior == .zoom, let sourceID, let namespace {
                content.navigationTransition(.zoom(sourceID: sourceID, in: namespace))
            } else {
                content.navigationTransition(.automatic)
            }
        }
        #else
        let _ = spec
        content.navigationTransition(.automatic)
        #endif
    }
}

public extension View {
    /// 为源视图绑定连续缩放过渡锚点；传入有效 `cornerRadius` 时严格以 `RoundedRectangle(..., style: .continuous)` 裁切（遵循 iOS 26 SDK 约束）。
    @ViewBuilder
    func chogumiZoomSource(
        id: ChogumiTransitionSourceID?,
        in namespace: Namespace.ID?,
        cornerRadius: CGFloat? = nil
    ) -> some View {
        if let id, let namespace {
            if let radius = ChogumiTransitionPolicy.normalizedSourceCornerRadius(cornerRadius) {
                self.matchedTransitionSource(id: id, in: namespace) { configuration in
                    configuration.clipShape(
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                    )
                }
            } else {
                self.matchedTransitionSource(id: id, in: namespace)
            }
        } else {
            self
        }
    }

    /// 为 `.sheet` 与 `.fullScreenCover` 弹层内容挂载唯一策略驱动的锚定缩放过渡（减弱动态下回落 `.automatic`，完整保留系统高度档位与手势关闭）。
    func chogumiAnchoredSheetTransition(
        sourceID: ChogumiTransitionSourceID?,
        in namespace: Namespace.ID?,
        kind: ChogumiPageTransitionKind = .anchoredSheet
    ) -> some View {
        modifier(
            ChogumiResolvedNavigationTransitionModifier(
                sourceID: sourceID,
                namespace: namespace,
                kind: kind
            )
        )
    }

    /// 为全幅封面、离散竖版海报卡或完整人物网格卡挂载同栈连续缩放源锚点：
    /// - 经零干扰 `TouchDownRecognizer` 在按下瞬间记录精确卡片实例，并提供 VoiceOver 确定性可见源兜底；
    /// - 全幅矩形显式传 nil，其余以连续圆角裁切匹配源；默认 `background: nil` 保留原本透明外观，仅对自带实底表面（如 `ChogumiColors.elevated`）的卡片显式传入底色；
    /// - 在搜索浮层、侧栏、模态弹层（`chogumiTabZoomNamespace == nil`）或开启减弱动态时自动降级为空操作。
    func chogumiCardZoomSource(
        target: ChogumiPushZoomTarget?,
        surface: String,
        cornerRadius: CGFloat?,
        background: Color? = nil
    ) -> some View {
        modifier(
            ChogumiCardZoomSourceModifier(
                target: target,
                surface: surface,
                cornerRadius: cornerRadius,
                background: background
            )
        )
    }

    /// 为「不透明海报 + 透明外置标题」卡片的外层 `Button` 挂载触达探针与源标识作用域：
    /// - 保持 `TouchDownRecognizer` 与 VoiceOver 几何锚点位于 `Button` 外侧（覆盖封面与标题整卡热区，零 `GestureMask.gesture` 遮蔽）；
    /// - 将同一实例级 `(sourceID, namespace)` 注入环境，供内层不透明 `SubjectPoster` 经 `chogumiCardZoomPosterAnchor(cornerRadius:)` 绑定视觉缩放源，
    ///   避免将卡片下方透明标题区卷入系统缩放容器而产生静止底色或返回落位闪白。
    func chogumiCardZoomTouchScope(
        target: ChogumiPushZoomTarget?,
        surface: String
    ) -> some View {
        modifier(
            ChogumiCardZoomTouchScopeModifier(
                target: target,
                surface: surface
            )
        )
    }

    /// 为位于 `chogumiCardZoomTouchScope(target:surface:)` 内部的不透明海报视图绑定原生 `matchedTransitionSource` 连续圆角视觉锚点。
    func chogumiCardZoomPosterAnchor(
        cornerRadius: CGFloat
    ) -> some View {
        modifier(
            ChogumiCardZoomPosterAnchorModifier(
                cornerRadius: cornerRadius
            )
        )
    }

    /// 为 `NavigationStack` 推入的二级详情页（`SubjectDetailScreen` 与 `MonoScreen`）挂载卡片连续缩放目标过渡：
    /// 仅当本次压栈命中同栈有效卡片 `sourceID` 且未开启减弱动态时启用 `.zoom`，否则走原生 120Hz `.automatic`。
    func chogumiPushZoomDestination(
        sourceID: ChogumiTransitionSourceID?,
        in namespace: Namespace.ID?
    ) -> some View {
        modifier(
            ChogumiResolvedNavigationTransitionModifier(
                sourceID: sourceID,
                namespace: namespace,
                kind: .cardExpand
            )
        )
    }
}

// MARK: - 分标签导航压栈卡片缩放瞬态注册表与零干扰触达探针

/// 主线程卡片缩放源瞬态注册表：
/// - 在不污染 `AppRouteDestination` 或 `*NavigationActions` 闭包签名的前提下，将最近按下的离散卡片与紧随其后的导航压栈一对一配对；
/// - 消费或失配即刻清空，超时自动失效，并在 VoiceOver 双击激活无 `touchesBegan` 时从当前可见挂载卡片确定性解析。
@MainActor
public final class ChogumiPushZoomRegistry {
    public static let shared = ChogumiPushZoomRegistry()

    /// 按下触点与路由动作之间的最大有效时间窗（秒），防止滚动轻触后间隔点击纯文本链接误命中旧卡片。
    public nonisolated static let defaultMaxTouchAge: TimeInterval = 1.5

    private nonisolated static let instanceCounter = Mutex<UInt64>(0)

    public nonisolated static func nextSourceInstanceToken() -> UInt64 {
        instanceCounter.withLock { count in
            count &+= 1
            return count
        }
    }

    private struct TouchDownEntry {
        let target: ChogumiPushZoomTarget
        let sourceID: ChogumiTransitionSourceID
        let stackDepth: Int
        let namespace: Namespace.ID?
        let timestamp: TimeInterval
    }

    private struct MountedCardEntry {
        let token: UUID
        var target: ChogumiPushZoomTarget
        var sourceID: ChogumiTransitionSourceID
        var stackDepth: Int
        var namespace: Namespace.ID?
        #if canImport(UIKit)
        weak var view: UIView?
        #endif
    }

    private var lastTouchDown: TouchDownEntry?
    private var mountedCards: [MountedCardEntry] = []

    public init() {}

    public func recordTouchDown(
        target: ChogumiPushZoomTarget,
        sourceID: ChogumiTransitionSourceID,
        stackDepth: Int = 0,
        in namespace: Namespace.ID? = nil,
        timestamp: TimeInterval = ProcessInfo.processInfo.systemUptime
    ) {
        guard target.isValid, timestamp.isFinite else { return }
        lastTouchDown = TouchDownEntry(
            target: target,
            sourceID: sourceID,
            stackDepth: max(0, stackDepth),
            namespace: namespace,
            timestamp: timestamp
        )
    }

    public func clearTouchDown(matching sourceID: ChogumiTransitionSourceID? = nil) {
        guard let sourceID else {
            lastTouchDown = nil
            return
        }
        if lastTouchDown?.sourceID == sourceID {
            lastTouchDown = nil
        }
    }

    public func registerMountedCard(
        token: UUID,
        target: ChogumiPushZoomTarget,
        sourceID: ChogumiTransitionSourceID,
        stackDepth: Int = 0,
        in namespace: Namespace.ID? = nil
    ) {
        guard target.isValid else { return }
        let normalizedDepth = max(0, stackDepth)
        if let index = mountedCards.firstIndex(where: { $0.token == token }) {
            mountedCards[index].target = target
            mountedCards[index].sourceID = sourceID
            mountedCards[index].stackDepth = normalizedDepth
            mountedCards[index].namespace = namespace
        } else {
            #if canImport(UIKit)
            mountedCards.append(
                MountedCardEntry(
                    token: token,
                    target: target,
                    sourceID: sourceID,
                    stackDepth: normalizedDepth,
                    namespace: namespace,
                    view: nil
                )
            )
            #else
            mountedCards.append(
                MountedCardEntry(
                    token: token,
                    target: target,
                    sourceID: sourceID,
                    stackDepth: normalizedDepth,
                    namespace: namespace
                )
            )
            #endif
        }
    }

    #if canImport(UIKit)
    func registerMountedCardView(
        token: UUID,
        target: ChogumiPushZoomTarget,
        sourceID: ChogumiTransitionSourceID,
        stackDepth: Int,
        in namespace: Namespace.ID,
        view: UIView
    ) {
        guard target.isValid else { return }
        mountedCards.removeAll { $0.view == nil && $0.token != token }
        let normalizedDepth = max(0, stackDepth)
        if let index = mountedCards.firstIndex(where: { $0.token == token }) {
            mountedCards[index].target = target
            mountedCards[index].sourceID = sourceID
            mountedCards[index].stackDepth = normalizedDepth
            mountedCards[index].namespace = namespace
            mountedCards[index].view = view
        } else {
            mountedCards.append(
                MountedCardEntry(
                    token: token,
                    target: target,
                    sourceID: sourceID,
                    stackDepth: normalizedDepth,
                    namespace: namespace,
                    view: view
                )
            )
        }
    }
    #endif

    public func unregisterMountedCard(token: UUID) {
        mountedCards.removeAll { entry in
            #if canImport(UIKit)
            return entry.token == token || (entry.view == nil && entry.namespace != nil)
            #else
            return entry.token == token
            #endif
        }
    }

    /// 消费与即将推入目标匹配的卡片 `sourceID`；无匹配、已过期或非卡片入口触发时返回 `nil`（走原生侧推）。
    public func consumeSource(
        for destination: ChogumiPushZoomTarget,
        stackDepth: Int,
        expectedNamespace: Namespace.ID? = nil,
        now: TimeInterval = ProcessInfo.processInfo.systemUptime,
        maxTouchAge: TimeInterval = defaultMaxTouchAge,
        voiceOverRunningOverride: Bool? = nil
    ) -> ChogumiTransitionSourceID? {
        let candidate = lastTouchDown
        lastTouchDown = nil

        let normalizedDepth = max(0, stackDepth)
        guard destination.isValid else { return nil }

        if let candidate,
           now.isFinite,
           maxTouchAge.isFinite,
           maxTouchAge > 0 {
            let age = now - candidate.timestamp
            let namespaceMatches = if let expectedNamespace {
                candidate.namespace == expectedNamespace
            } else {
                true
            }
            if age >= -0.05,
               age <= maxTouchAge,
               candidate.stackDepth == normalizedDepth,
               namespaceMatches,
               candidate.target.matches(destination) {
                return candidate.sourceID
            }
        }

        let isVoiceOverActive: Bool = if let voiceOverRunningOverride {
            voiceOverRunningOverride
        } else {
            #if canImport(UIKit)
            UIAccessibility.isVoiceOverRunning
            #else
            false
            #endif
        }

        guard isVoiceOverActive else { return nil }

        return resolveVoiceOverFallbackSource(
            for: destination,
            stackDepth: normalizedDepth,
            expectedNamespace: expectedNamespace
        )
    }

    private func resolveVoiceOverFallbackSource(
        for destination: ChogumiPushZoomTarget,
        stackDepth: Int,
        expectedNamespace: Namespace.ID?
    ) -> ChogumiTransitionSourceID? {
        let matchingEntries = mountedCards.filter { entry in
            guard entry.stackDepth == stackDepth,
                  entry.target.matches(destination) else {
                return false
            }
            if let expectedNamespace, entry.namespace != expectedNamespace {
                return false
            }
            #if canImport(UIKit)
            if let view = entry.view {
                return Self.isViewVisiblyAttached(view)
            }
            return true
            #else
            return true
            #endif
        }

        #if canImport(UIKit)
        if let focusedObject = UIAccessibility.focusedElement(using: .notificationVoiceOver) as? NSObject {
            let focusedFrame = focusedObject.accessibilityFrame
            if !focusedFrame.isNull, !focusedFrame.isEmpty {
                let hasLiveMountedViews = matchingEntries.contains { $0.view != nil }
                if let focusedMatch = matchingEntries.first(where: { entry in
                    guard let view = entry.view, let window = view.window else { return false }
                    let viewScreenFrame = window.convert(view.convert(view.bounds, to: window), to: nil)
                    return viewScreenFrame.intersects(focusedFrame)
                }) {
                    return focusedMatch.sourceID
                }
                if hasLiveMountedViews {
                    return nil
                }
            }
        }
        #endif

        return matchingEntries.count == 1 ? matchingEntries[0].sourceID : nil
    }

    #if canImport(UIKit)
    private static func isViewVisiblyAttached(_ view: UIView) -> Bool {
        guard let window = view.window, !view.isHidden, view.alpha > 0.01 else {
            return false
        }
        var visibleBounds = window.bounds
        var ancestor = view.superview
        while let current = ancestor {
            if current.isHidden || current.alpha <= 0.01 {
                return false
            }
            if current.clipsToBounds {
                let clipRect = current.convert(current.bounds, to: window)
                visibleBounds = visibleBounds.intersection(clipRect)
                if visibleBounds.isNull || visibleBounds.isEmpty {
                    return false
                }
            }
            if current === window {
                break
            }
            ancestor = current.superview
        }
        let frameInWindow = view.convert(view.bounds, to: window)
        let intersection = frameInWindow.intersection(visibleBounds)
        return !intersection.isNull && intersection.width >= 4 && intersection.height >= 4
    }
    #endif
}

#if canImport(UIKit)
/// 零干扰 UIKit 按下瞬时识别器：
/// - 在 `touchesBegan` 记录按下卡片，永不进入 `.began`/`.recognized`；
/// - 拖移超过阈值、移出取消或系统取消（滚动/长按菜单）时立即撤销对应候选项并进入 `.failed`，
///   确保 `UIScrollView`、`ChogumiWheelPagerStage`、`Button` 与 `contextMenu` 零延迟、零拦截，同时避免旧触点被非卡片入口误认领。
@MainActor
final class TouchDownRecognizer: UIGestureRecognizer {
    private static let cancelDragDistanceSquared: CGFloat = 100
    private static let touchExitTolerance: CGFloat = 24

    var onTouchDown: (@MainActor () -> Void)?
    var onTouchCancel: (@MainActor () -> Void)?

    private var initialWindowPoint: CGPoint?
    private var didRecordCurrentTouch = false

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        guard touches.count == 1,
              let touch = touches.first,
              let view,
              view.window != nil,
              !view.isHidden,
              view.alpha > 0.01 else {
            state = .failed
            return
        }
        initialWindowPoint = touch.location(in: nil)
        didRecordCurrentTouch = true
        onTouchDown?()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesMoved(touches, with: event)
        guard didRecordCurrentTouch,
              let start = initialWindowPoint,
              let touch = touches.first else {
            state = .failed
            return
        }
        let current = touch.location(in: nil)
        let dx = current.x - start.x
        let dy = current.y - start.y
        if dx * dx + dy * dy > Self.cancelDragDistanceSquared {
            cancelRecordedTouch()
            state = .failed
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesEnded(touches, with: event)
        if didRecordCurrentTouch,
           let view,
           let touch = touches.first,
           !view.bounds.insetBy(dx: -Self.touchExitTolerance, dy: -Self.touchExitTolerance).contains(touch.location(in: view)) {
            cancelRecordedTouch()
        }
        didRecordCurrentTouch = false
        initialWindowPoint = nil
        state = .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesCancelled(touches, with: event)
        cancelRecordedTouch()
        state = .failed
    }

    override func reset() {
        super.reset()
        didRecordCurrentTouch = false
        initialWindowPoint = nil
    }

    private func cancelRecordedTouch() {
        guard didRecordCurrentTouch else { return }
        didRecordCurrentTouch = false
        initialWindowPoint = nil
        onTouchCancel?()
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

private struct ChogumiCardTouchDownGesture: UIGestureRecognizerRepresentable {
    let onTouchDown: @MainActor () -> Void
    let onTouchCancel: @MainActor () -> Void

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator()
    }

    func makeUIGestureRecognizer(context: Context) -> TouchDownRecognizer {
        let recognizer = TouchDownRecognizer(target: nil, action: nil)
        recognizer.onTouchDown = onTouchDown
        recognizer.onTouchCancel = onTouchCancel
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: TouchDownRecognizer, context: Context) {
        recognizer.onTouchDown = onTouchDown
        recognizer.onTouchCancel = onTouchCancel
    }

    func handleUIGestureRecognizerAction(_ recognizer: TouchDownRecognizer, context: Context) {}
}

private final class PushZoomAnchorUIView: UIView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        nil
    }
}

private struct PushZoomCardAnchorRepresentable: UIViewRepresentable {
    let target: ChogumiPushZoomTarget
    let sourceID: ChogumiTransitionSourceID
    let stackDepth: Int
    let namespace: Namespace.ID

    struct Signature: Equatable {
        let target: ChogumiPushZoomTarget
        let sourceID: ChogumiTransitionSourceID
        let stackDepth: Int
        let namespace: Namespace.ID
    }

    final class Coordinator {
        let token = UUID()
        var lastSignature: Signature?
        weak var lastView: UIView?
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> PushZoomAnchorUIView {
        let view = PushZoomAnchorUIView()
        view.backgroundColor = .clear
        view.isOpaque = false
        view.isUserInteractionEnabled = false
        view.accessibilityElementsHidden = true
        syncRegistration(view: view, coordinator: context.coordinator)
        return view
    }

    func updateUIView(_ uiView: PushZoomAnchorUIView, context: Context) {
        syncRegistration(view: uiView, coordinator: context.coordinator)
    }

    static func dismantleUIView(_ uiView: PushZoomAnchorUIView, coordinator: Coordinator) {
        ChogumiPushZoomRegistry.shared.unregisterMountedCard(token: coordinator.token)
        coordinator.lastSignature = nil
        coordinator.lastView = nil
    }

    private func syncRegistration(view: PushZoomAnchorUIView, coordinator: Coordinator) {
        let sig = Signature(
            target: target,
            sourceID: sourceID,
            stackDepth: stackDepth,
            namespace: namespace
        )
        if coordinator.lastSignature == sig, coordinator.lastView === view {
            return
        }
        coordinator.lastSignature = sig
        coordinator.lastView = view
        ChogumiPushZoomRegistry.shared.registerMountedCardView(
            token: coordinator.token,
            target: target,
            sourceID: sourceID,
            stackDepth: stackDepth,
            in: namespace,
            view: view
        )
    }
}
#endif

private struct ChogumiCardZoomAnchorBinding: Equatable {
    let sourceID: ChogumiTransitionSourceID
    let namespace: Namespace.ID
}

private extension EnvironmentValues {
    @Entry var chogumiCardZoomAnchorBinding: ChogumiCardZoomAnchorBinding? = nil
}

private struct ChogumiCardZoomTouchScopeModifier: ViewModifier {
    let target: ChogumiPushZoomTarget?
    let surface: String

    @Environment(\.chogumiTabZoomNamespace) private var tabZoomNamespace
    @Environment(\.chogumiZoomStackDepth) private var stackDepth
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var instanceToken: UInt64 = ChogumiPushZoomRegistry.nextSourceInstanceToken()

    @ViewBuilder
    func body(content: Content) -> some View {
        let trimmedSurface = surface.trimmingCharacters(in: .whitespacesAndNewlines)
        if let target,
           target.isValid,
           !trimmedSurface.isEmpty,
           let namespace = tabZoomNamespace,
           !reduceMotion {
            let normalizedDepth = max(0, stackDepth)
            let sourceID = ChogumiTransitionSourceID.cardZoom(
                surface: trimmedSurface,
                stackDepth: normalizedDepth,
                target: target,
                instanceToken: instanceToken
            )
            let binding = ChogumiCardZoomAnchorBinding(
                sourceID: sourceID,
                namespace: namespace
            )
            #if canImport(UIKit)
            content
                .environment(\.chogumiCardZoomAnchorBinding, binding)
                .background {
                    PushZoomCardAnchorRepresentable(
                        target: target,
                        sourceID: sourceID,
                        stackDepth: normalizedDepth,
                        namespace: namespace
                    )
                }
                .gesture(
                    ChogumiCardTouchDownGesture(
                        onTouchDown: {
                            ChogumiPushZoomRegistry.shared.recordTouchDown(
                                target: target,
                                sourceID: sourceID,
                                stackDepth: normalizedDepth,
                                in: namespace
                            )
                        },
                        onTouchCancel: {
                            ChogumiPushZoomRegistry.shared.clearTouchDown(matching: sourceID)
                        }
                    )
                )
            #else
            content
                .environment(\.chogumiCardZoomAnchorBinding, binding)
            #endif
        } else {
            content
                .environment(\.chogumiCardZoomAnchorBinding, nil)
        }
    }
}

private struct ChogumiCardZoomPosterAnchorModifier: ViewModifier {
    let cornerRadius: CGFloat

    @Environment(\.chogumiCardZoomAnchorBinding) private var anchorBinding
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @ViewBuilder
    func body(content: Content) -> some View {
        if let anchorBinding,
           !reduceMotion,
           let radius = ChogumiTransitionPolicy.normalizedSourceCornerRadius(cornerRadius) {
            let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
            content.matchedTransitionSource(
                id: anchorBinding.sourceID,
                in: anchorBinding.namespace
            ) { configuration in
                configuration.clipShape(shape)
            }
        } else {
            content
        }
    }
}

private struct ChogumiCardZoomSourceModifier: ViewModifier {
    let target: ChogumiPushZoomTarget?
    let surface: String
    let cornerRadius: CGFloat?
    let background: Color?

    @Environment(\.chogumiTabZoomNamespace) private var tabZoomNamespace
    @Environment(\.chogumiZoomStackDepth) private var stackDepth
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var instanceToken: UInt64 = ChogumiPushZoomRegistry.nextSourceInstanceToken()

    @ViewBuilder
    func body(content: Content) -> some View {
        let trimmedSurface = surface.trimmingCharacters(in: .whitespacesAndNewlines)
        if let target,
           target.isValid,
           !trimmedSurface.isEmpty,
           let namespace = tabZoomNamespace,
           !reduceMotion,
           ChogumiTransitionPolicy.acceptsCardZoomSource(cornerRadius: cornerRadius) {
            let normalizedDepth = max(0, stackDepth)
            let sourceID = ChogumiTransitionSourceID.cardZoom(
                surface: trimmedSurface,
                stackDepth: normalizedDepth,
                target: target,
                instanceToken: instanceToken
            )
            let source = attachInteractionProbes(
                to: content,
                target: target,
                sourceID: sourceID,
                stackDepth: normalizedDepth,
                namespace: namespace
            )
            if let background, let cornerRadius {
                let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                source.matchedTransitionSource(id: sourceID, in: namespace) { configuration in
                    configuration.background(background).clipShape(shape)
                }
            } else if let background {
                source.matchedTransitionSource(id: sourceID, in: namespace) { configuration in
                    configuration.background(background)
                }
            } else {
                source.chogumiZoomSource(id: sourceID, in: namespace, cornerRadius: cornerRadius)
            }
        } else {
            content
        }
    }

    @ViewBuilder
    private func attachInteractionProbes<V: View>(
        to view: V,
        target: ChogumiPushZoomTarget,
        sourceID: ChogumiTransitionSourceID,
        stackDepth: Int,
        namespace: Namespace.ID
    ) -> some View {
        #if canImport(UIKit)
        view
            .background {
                PushZoomCardAnchorRepresentable(
                    target: target,
                    sourceID: sourceID,
                    stackDepth: stackDepth,
                    namespace: namespace
                )
            }
            .gesture(
                ChogumiCardTouchDownGesture(
                    onTouchDown: {
                        ChogumiPushZoomRegistry.shared.recordTouchDown(
                            target: target,
                            sourceID: sourceID,
                            stackDepth: stackDepth,
                            in: namespace
                        )
                    },
                    onTouchCancel: {
                        ChogumiPushZoomRegistry.shared.clearTouchDown(matching: sourceID)
                    }
                )
            )
        #else
        view
        #endif
    }
}

public extension ToolbarContent {
    /// 为原生 iOS 26 顶栏工具项绑定锚定弹层过渡源，确保 `.sheet` 从对应玻璃图标钮连续展开。
    nonisolated func chogumiSheetZoomSource(
        id: ChogumiTransitionSourceID,
        in namespace: Namespace.ID
    ) -> some ToolbarContent {
        #if os(iOS)
        matchedTransitionSource(id: id, in: namespace)
        #else
        self
        #endif
    }
}

// MARK: - 导航栏历史标题非空兜底与底栏分离浮钮同步策略

/// 导航栏标题解析真源：保证所有 `.navigationTitle` 在冷启动加载与空白字段下恒有非空兜底，
/// 避免 UIKit 返回按钮长按历史弹出空白项。
public enum ChogumiNavigationTitlePolicy {
    public nonisolated static func resolve(_ candidate: String?, fallback: String) -> String {
        if let trimmed = candidate?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty {
            return trimmed
        }
        return fallback
    }
}

/// iPad 只让标签栏使用紧凑样式，内容宿主恢复窗口宽度。其他设备由系统继承。
public struct ChogumiTabWidthOverrides: Sendable {
    public let tabBar: UserInterfaceSizeClass?
    public let content: UserInterfaceSizeClass?

    public init(isPad: Bool, windowWidth: UserInterfaceSizeClass?) {
        tabBar = isPad ? .compact : nil
        content = isPad ? windowWidth : nil
    }
}

/// 原生底栏分离浮钮同步动作：将「结构性增删（`setTabs` + `setProminentTabIdentifier` 批处理）」
/// 与「同槽位原地更新外观（零 `setTabs` 重建）」分离。
public enum ChogumiDetachedTabUpdateKind: Sendable, Equatable, Hashable {
    case noChange
    case updateDetachedAppearanceInPlace
    case rebuildTabs(animated: Bool)
}

public enum ChogumiDetachedTabSyncPolicy {
    public nonisolated static func resolveUpdate<TabID: Equatable, Action: Equatable>(
        previousTabIds: [TabID],
        desiredTabIds: [TabID],
        previousHasDetachedTab: Bool?,
        desiredHasDetachedTab: Bool,
        previousAction: Action?,
        desiredAction: Action,
        animated: Bool
    ) -> ChogumiDetachedTabUpdateKind {
        if previousTabIds != desiredTabIds || previousHasDetachedTab != desiredHasDetachedTab {
            return .rebuildTabs(animated: previousTabIds.isEmpty ? false : animated)
        }
        if previousAction != desiredAction {
            return desiredHasDetachedTab ? .updateDetachedAppearanceInPlace : .noChange
        }
        return .noChange
    }
}

// MARK: - 导航取消推入 / 退栈尾段触摸穿透与过期槽位裁切策略

/// 导航控制器当前非交互收起转场的目标落点：
/// - `fromViewController`: 取消推入（如 iOS 27.0.1 推入尾段手势触发的 `tc=can`），正在收起 `toVC`，实际回归可见的是 `fromVC`；
/// - `toViewController`: 已提交退栈（常规交互或点击返回收尾段），正在收起 `fromVC`，实际回归可见的是 `toVC`。
public enum ChogumiDismissingTransitionTarget: Sendable, Equatable, Hashable {
    case fromViewController(targetStackIndex: Int)
    case toViewController(targetStackIndex: Int)

    public nonisolated var targetStackIndex: Int {
        switch self {
        case .fromViewController(let index), .toViewController(let index):
            index
        }
    }

    public nonisolated var isCancelledPush: Bool {
        if case .fromViewController = self {
            return true
        }
        return false
    }
}

/// 分标签导航卡片缩放退栈与取消推入尾段的纯判定策略：
/// 集中收敛 UIKit 导航转场方向判定与 `AppRouter` 过期栈槽位裁切计算，零侵入原生 120Hz 退栈动画。
public enum ChogumiPushZoomPopPolicy {
    /// 判断非取消导航转场是否属于退栈（或替换移除旧栈顶）：
    /// `toIndex` 必须有效（`>= 0`），且 `fromIndex == nil`（UIKit 已移出旧栈顶）或 `fromIndex > toIndex`。
    public nonisolated static func isPopTransition(fromIndex: Int?, toIndex: Int?) -> Bool {
        guard let toIndex, toIndex >= 0 else { return false }
        guard let fromIndex else { return true }
        guard fromIndex >= 0 else { return false }
        return fromIndex > toIndex
    }

    /// 判定当前导航 `transitionCoordinator` 是否正处于「已松手、正在收起顶层页」的非交互尾段：
    /// - 交互拖动中、模态转场、正常推入与已取消退栈均返回 `nil`；
    /// - 取消推入（`isCancelled == true`，`fromIndex >= 0` 且 `toIndex == nil || toIndex > fromIndex`）返回 `.fromViewController(targetStackIndex: fromIndex)`；
    /// - 已提交退栈（`isCancelled == false` 且 `isPopTransition` 为真）返回 `.toViewController(targetStackIndex: toIndex)`。
    public nonisolated static func dismissingTransitionTarget(
        isInteractive: Bool,
        isCancelled: Bool,
        fromIndex: Int?,
        toIndex: Int?,
        isModalPresentation: Bool = false
    ) -> ChogumiDismissingTransitionTarget? {
        guard !isInteractive, !isModalPresentation else { return nil }
        if isCancelled {
            guard let fromIndex, fromIndex >= 0 else { return nil }
            if let toIndex, toIndex <= fromIndex {
                return nil
            }
            return .fromViewController(targetStackIndex: fromIndex)
        }
        guard isPopTransition(fromIndex: fromIndex, toIndex: toIndex),
              let toIndex else {
            return nil
        }
        return .toViewController(targetStackIndex: toIndex)
    }

    /// 若路由器仍保留尚未在转场完成回调中弹出的过期栈槽位，返回应保留的栈前缀长度（即新推入页面应占用的 `stackDepth`）；否则返回 `nil`。
    public nonisolated static func stalePathTrimCount(
        currentPathCount: Int,
        dismissingTargetStackIndex: Int?,
        fromTabRoot: Bool = false
    ) -> Int? {
        // 根页已接到用户点击时，UIKit 转场协调器可能已销毁，而路径绑定尚未回写。
        // 只有明确来自同一标签根页的打开动作能证明整个旧后缀已离场。
        let depth = fromTabRoot ? 0 : dismissingTargetStackIndex
        guard let depth, depth >= 0, depth < currentPathCount else { return nil }
        return depth
    }

    /// 解析自适应取色详情页（如 `SubjectDetailScreen`）顶栏 `navigationBar` 的配色覆盖方案：
    /// - 顶栏处于顶部透明出血区（`titleTuckProgress < accessibilityVisibilityThreshold`）或页面开始退场（`isDisappearing == true`）时返回 `nil`，
    ///   防止 iOS 27 取消推入（`tc=can`）尾段期间详情页仍作为 `topViewController` 将 `.dark` 顶栏配色滞留在探索/进度页的 `WheelCapsulePicker` 上导致波轮变暗；
    /// - 仅在已解析氛围色、未退场且正文滚入顶栏背景区（`titleTuckProgress >= 0.5`）时返回 `effectiveColorScheme`。
    public nonisolated static func resolvedDetailNavigationBarColorScheme(
        hasResolvedPalette: Bool,
        titleTuckProgress: Double,
        isDisappearing: Bool,
        effectiveColorScheme: ColorScheme
    ) -> ColorScheme? {
        guard hasResolvedPalette,
              !isDisappearing,
              titleTuckProgress.isFinite,
              titleTuckProgress >= ChogumiScrollTuckTitleMetrics.accessibilityVisibilityThreshold else {
            return nil
        }
        return effectiveColorScheme
    }
}

#if canImport(UIKit)
/// 描述当前激活标签页 `UINavigationController` 正在非交互收起的转场上下文（只读快照，零状态写入、零手势钩子）。
@MainActor
public struct ChogumiActiveDismissingNavigationTransition {
    public let navigationController: UINavigationController
    public let tabBar: UITabBar?
    public let dyingViewController: UIViewController
    public let dyingView: UIView
    public let targetViewController: UIViewController
    public let targetView: UIView
    public let targetStackIndex: Int
    public let isCancelledPush: Bool
}

/// 只读导航转场探针：沿当前选中标签子树定位 `UINavigationController`，仅在无模态覆层且命中
/// `ChogumiPushZoomPopPolicy.dismissingTransitionTarget` 时返回收起上下文，全程不改动任何控制器或手势状态。
@MainActor
public enum ChogumiNavigationTransitionInspector {
    /// 返回指定根视图控制器子树内当前激活 `UINavigationController` 正在执行的转场协调器（无转场时为 `nil`）；
    /// 供 `NativeTabBarController` 在退栈恢复底栏时等待缩放门户转场收尾，避免并发调用 `setTabBarHidden(false, animated: true)` 打断 `CAMatchMoveAnimation` 引发封面脱槽跟随滚动。
    public static func activeTransitionCoordinator(
        in rootViewController: UIViewController
    ) -> (any UIViewControllerTransitionCoordinator)? {
        findActiveNavigationController(from: rootViewController, tabBar: nil)?
            .navigationController
            .transitionCoordinator
    }

    public static func activeDismissingTransition(
        in rootViewController: UIViewController
    ) -> ChogumiActiveDismissingNavigationTransition? {
        guard let resolved = findActiveNavigationController(from: rootViewController, tabBar: nil) else {
            return nil
        }
        let nav = resolved.navigationController
        guard nav.presentedViewController == nil,
              nav.topViewController?.presentedViewController == nil,
              let tc = nav.transitionCoordinator,
              let fromVC = tc.viewController(forKey: .from),
              let toVC = tc.viewController(forKey: .to),
              fromVC !== toVC else {
            return nil
        }

        let stack = nav.viewControllers
        let fromIndex = stack.firstIndex(where: { $0 === fromVC })
        let toIndex = stack.firstIndex(where: { $0 === toVC })
        let isModal = tc.presentationStyle != .none
            || fromVC.presentingViewController != nil
            || toVC.presentingViewController != nil

        guard let target = ChogumiPushZoomPopPolicy.dismissingTransitionTarget(
            isInteractive: tc.isInteractive,
            isCancelled: tc.isCancelled,
            fromIndex: fromIndex,
            toIndex: toIndex,
            isModalPresentation: isModal
        ) else {
            return nil
        }

        let dyingVC: UIViewController
        let dyingView: UIView?
        let targetVC: UIViewController
        let targetView: UIView?

        switch target {
        case .fromViewController:
            dyingVC = toVC
            dyingView = toVC.viewIfLoaded ?? tc.view(forKey: .to)
            targetVC = fromVC
            targetView = fromVC.viewIfLoaded ?? tc.view(forKey: .from)
        case .toViewController:
            dyingVC = fromVC
            dyingView = fromVC.viewIfLoaded ?? tc.view(forKey: .from)
            targetVC = toVC
            targetView = toVC.viewIfLoaded ?? tc.view(forKey: .to)
        }

        guard let dyingView, let targetView, dyingView !== targetView else {
            return nil
        }

        return ChogumiActiveDismissingNavigationTransition(
            navigationController: nav,
            tabBar: resolved.tabBar,
            dyingViewController: dyingVC,
            dyingView: dyingView,
            targetViewController: targetVC,
            targetView: targetView,
            targetStackIndex: target.targetStackIndex,
            isCancelledPush: target.isCancelledPush
        )
    }

    private struct ResolvedNavigationHost {
        let navigationController: UINavigationController
        let tabBar: UITabBar?
    }

    private static func findActiveNavigationController(
        from controller: UIViewController,
        tabBar: UITabBar?
    ) -> ResolvedNavigationHost? {
        guard controller.presentedViewController == nil else {
            return nil
        }
        if let nav = controller as? UINavigationController {
            return ResolvedNavigationHost(navigationController: nav, tabBar: tabBar)
        }
        if let tabBarController = controller as? UITabBarController {
            guard let selected = tabBarController.selectedTab?.viewController
                ?? tabBarController.selectedViewController else {
                return nil
            }
            return findActiveNavigationController(
                from: selected,
                tabBar: tabBarController.tabBar
            )
        }
        for child in controller.children {
            if let found = findActiveNavigationController(from: child, tabBar: tabBar) {
                return found
            }
        }
        return nil
    }
}
#endif

// MARK: - 详情页 28pt 连续滚动顶栏标题收纳原语

/// 详情页顶栏 `.principal` 标题 28pt 连续滚动收纳参数与纯映射函数真源：
/// 统一约定将滚动偏移区间 `[threshold - bandHeight, threshold]` 线性映射到 `0...1`
/// （`scrollOffsetY <= threshold - bandHeight` 恒为 `0`，`scrollOffsetY >= threshold` 恒为 `1`；
/// 几何剩余距离 `remainingDistance = heroMaxY - threshold` 在 `[bandHeight, 0]` 内等价映射 `0...1`）。
public enum ChogumiScrollTuckTitleMetrics {
    public nonisolated static let bandHeight: CGFloat = 28
    public nonisolated static let verticalTravel: CGFloat = 8
    public nonisolated static let accessibilityVisibilityThreshold: Double = 0.5
    public nonisolated static let updateEpsilon: Double = 0.002

    /// 按距完全显现阈值的剩余距离计算连续收纳进度（`0...1`）：
    /// `remainingDistance >= bandHeight` 返回 `0`，`remainingDistance <= 0` 返回 `1`，区间内线性插值；
    /// `bandHeight <= 0` 或非有限时退化为 `0 / 1` 阶跃，`remainingDistance` 为 `NaN` 时安全返回 `0`。
    public nonisolated static func progressFromRemainingDistance(
        _ remainingDistance: CGFloat,
        bandHeight: CGFloat = bandHeight
    ) -> Double {
        if remainingDistance.isNaN || remainingDistance == .infinity {
            return 0
        }
        if remainingDistance == -.infinity {
            return 1
        }
        guard bandHeight.isFinite, bandHeight > 0 else {
            return remainingDistance <= 0 ? 1 : 0
        }
        if remainingDistance >= bandHeight {
            return 0
        }
        if remainingDistance <= 0 {
            return 1
        }
        let raw = Double((bandHeight - remainingDistance) / bandHeight)
        return raw.isFinite ? min(max(raw, 0), 1) : 0
    }

    /// 按纵向滚动偏移与目标揭示阈值计算连续收纳进度（`0...1`）：
    /// 在 `[threshold - bandHeight, threshold]` 区间线性过渡，匹配既有显现点且静息 `scrollOffsetY == 0` 恒为 `0`。
    public nonisolated static func progress(
        scrollOffsetY: CGFloat,
        threshold: CGFloat,
        bandHeight: CGFloat = bandHeight
    ) -> Double {
        guard !scrollOffsetY.isNaN, threshold.isFinite else {
            return 0
        }
        if scrollOffsetY == -.infinity {
            return 0
        }
        if scrollOffsetY == .infinity {
            return 1
        }
        return progressFromRemainingDistance(threshold - scrollOffsetY, bandHeight: bandHeight)
    }

    /// 按收纳进度与无障碍减弱动态开关解析顶栏标题纵向位移：减弱动态恒为 `0`，标准模式自 `+8pt` 平滑收至 `0`。
    public nonisolated static func resolvedOffsetY(
        for progress: Double,
        reducedMotion: Bool
    ) -> CGFloat {
        guard !reducedMotion else { return 0 }
        let clamped = progress.isFinite ? min(max(progress, 0), 1) : 0
        return CGFloat(1 - clamped) * verticalTravel
    }
}

/// 隔离 120Hz 滚动收纳进度的轻量状态容器：仅由 `.principal` 叶子修饰符读取 `progress`，
/// 避免滚动过程中触发外层详情页 `body` 重建，并按边界对齐与 `0.002` 量化阈值屏蔽无效抖动写入。
@Observable
@MainActor
public final class ChogumiScrollTuckModel {
    public var progress: Double = 0

    public init(progress: Double = 0) {
        self.progress = Self.sanitized(progress)
    }

    public func update(progress next: Double) {
        let clamped = Self.sanitized(next)
        let hitsBoundary = (clamped == 0 && progress != 0) || (clamped == 1 && progress != 1)
        if hitsBoundary || abs(clamped - progress) > ChogumiScrollTuckTitleMetrics.updateEpsilon {
            progress = clamped
        }
    }

    private static func sanitized(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(max(value, 0), 1)
    }
}

private struct ChogumiScrollTuckTitleModifier: ViewModifier {
    let model: ChogumiScrollTuckModel
    let forceVisible: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let effectiveProgress = forceVisible ? 1.0 : model.progress
        content
            .opacity(effectiveProgress)
            .offset(
                y: ChogumiScrollTuckTitleMetrics.resolvedOffsetY(
                    for: effectiveProgress,
                    reducedMotion: reduceMotion
                )
            )
            .accessibilityHidden(
                effectiveProgress < ChogumiScrollTuckTitleMetrics.accessibilityVisibilityThreshold
            )
    }
}

public extension View {
    /// 为顶栏 `.principal` 标题挂载 28pt 连续滚动收纳修饰符（仅叶子读取 `model.progress`，减弱动态自动归零纵向位移）。
    func chogumiScrollTuckTitle(
        model: ChogumiScrollTuckModel,
        forceVisible: Bool = false
    ) -> some View {
        modifier(ChogumiScrollTuckTitleModifier(model: model, forceVisible: forceVisible))
    }
}

// MARK: - 根标签页底栏显隐安全区稳定策略

/// 记录 `UITabBarController` 在底栏可见时的静息底部安全区基线（按视口高度与动态字号分桶更新）。
public struct ChogumiRootTabBarSafeAreaBaseline: Sendable, Equatable, Hashable {
    public var restingBottomSafeArea: CGFloat
    public var viewportHeight: CGFloat
    public var dynamicTypeSize: DynamicTypeSize

    public nonisolated init(
        restingBottomSafeArea: CGFloat = 0,
        viewportHeight: CGFloat = 0,
        dynamicTypeSize: DynamicTypeSize = .large
    ) {
        self.restingBottomSafeArea = restingBottomSafeArea.isFinite ? max(0, restingBottomSafeArea) : 0
        self.viewportHeight = viewportHeight.isFinite ? max(0, viewportHeight) : 0
        self.dynamicTypeSize = dynamicTypeSize
    }
}

/// 顶层四标签根页面在推入/弹出二级页引发 `UITabBar` 显隐切换时的底部安全区补偿策略：
/// - 仅在底栏可见且未推入二级页、未激活页内底栏替代态时采样静息基线（同时忽略 `tabBarMinimizeBehavior = .onScrollDown` 产生的局部收缩）；
/// - 当推入二级页隐藏底栏，或退栈转场期间 `applyTabBarRevealAfterNavigationTransitionIfNeeded` 仍在等待 `transitionCoordinator` 收尾而尚未恢复底栏时，
///   按 `max(0, restingBottomSafeArea - observedBottomSafeArea)` 精确补齐缺失的底栏安全区高度，
///   使今日、探索、进度与圈子全部根标签页的 `PageStateScrollStage` 垂直居中内容及滚动底边距保持 `0.0pt` 零位移；
/// - 一旦底栏恢复将 `observedBottomSafeArea` 抬回静息高度，或当前标签主动接管底栏（进度行内搜索、探索模块整理），补偿量同步归零；
/// - 仅挂载于 `TabStackHostView` 内的 `registry.rootView`，不影响任何推入二级页的原生底部安全区。
public enum ChogumiRootTabBarSafeAreaPolicy {
    /// `UITabBar` 相对设备物理底部安全区的最小有效高度增量阈值。
    public nonisolated static let minimumTabBarContribution: CGFloat = 20

    public nonisolated static func updatedBaseline(
        current: ChogumiRootTabBarSafeAreaBaseline,
        observedBottomSafeArea: CGFloat,
        deviceBottomSafeArea: CGFloat = 0,
        viewportHeight: CGFloat,
        dynamicTypeSize: DynamicTypeSize = .large,
        isTabBarHidden: Bool,
        hasPushedSubpage: Bool,
        tabReplacesTabBarInPlace: Bool
    ) -> ChogumiRootTabBarSafeAreaBaseline {
        guard !isTabBarHidden,
              !hasPushedSubpage,
              !tabReplacesTabBarInPlace,
              observedBottomSafeArea.isFinite,
              viewportHeight.isFinite,
              viewportHeight > 0 else {
            return current
        }
        let safeDeviceBottom = deviceBottomSafeArea.isFinite ? max(0, deviceBottomSafeArea) : 0
        guard observedBottomSafeArea >= safeDeviceBottom + minimumTabBarContribution else {
            return current
        }

        let contextChanged = current.restingBottomSafeArea <= 0
            || abs(viewportHeight - current.viewportHeight) > 1.0
            || dynamicTypeSize != current.dynamicTypeSize
        let nextResting = contextChanged
            ? observedBottomSafeArea
            : max(current.restingBottomSafeArea, observedBottomSafeArea)

        return ChogumiRootTabBarSafeAreaBaseline(
            restingBottomSafeArea: nextResting,
            viewportHeight: viewportHeight,
            dynamicTypeSize: dynamicTypeSize
        )
    }

    public nonisolated static func compensation(
        restingBottomSafeArea: CGFloat,
        observedBottomSafeArea: CGFloat,
        isTabBarHidden: Bool,
        hasPushedSubpage: Bool,
        tabReplacesTabBarInPlace: Bool
    ) -> CGFloat {
        guard !tabReplacesTabBarInPlace,
              (isTabBarHidden || hasPushedSubpage),
              restingBottomSafeArea.isFinite,
              restingBottomSafeArea > 0,
              observedBottomSafeArea.isFinite else {
            return 0
        }
        let clampedObserved = max(0, observedBottomSafeArea)
        let delta = restingBottomSafeArea - clampedObserved
        return delta > 0.5 ? delta : 0
    }
}
