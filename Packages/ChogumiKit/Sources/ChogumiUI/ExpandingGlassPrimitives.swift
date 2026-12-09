import Foundation
import SwiftUI

// MARK: - 封面墙多列视差布局引擎

/// 封面墙单格在浅色日光与深色中性炭黑下的克制占位色阶（与 `ChogumiColors` 协调，严禁深蓝偏色与高饱和粉色）。
public struct CoverWallTileTone: Equatable, Hashable, Sendable {
    public let light: Color.Resolved
    public let dark: Color.Resolved

    public init(light: Color.Resolved, dark: Color.Resolved) {
        self.light = light
        self.dark = dark
    }

    public var color: Color {
        ChogumiColors.dynamic(light: light, dark: dark)
    }
}

/// 纯确定性 N 列视差封面墙布局与滚动包装引擎（可跨平台独立单测，零网络/视图依赖）。
public struct CoverWallLayoutEngine: Equatable, Hashable, Sendable {
    public let columnCount: Int
    public let columnSpacing: CGFloat
    public let tileSpacing: CGFloat
    public let tileAspectRatio: CGFloat
    public let tiltDegrees: Double
    public let columnSpeeds: [CGFloat]
    public let columnInitialPhases: [CGFloat]

    public static let defaultSpeeds: [CGFloat] = [14, -10, 18, -12, 16, -14]
    public static let defaultInitialPhases: [CGFloat] = [-24, -112, -56, -148, -84, -40]
    public static let assemblyBaseDelay: Double = 0.15
    public static let assemblyMaxDistanceDelay: Double = 0.70
    public static let assemblyReferenceRadius: CGFloat = 700
    public static let assemblyOpacityDuration: Double = 0.70
    public static let assemblyScaleDuration: Double = 1.20
    public static let assemblyTileInitialScale: CGFloat = 0.60
    public static let assemblyScrimDelay: Double = 0.40
    public static let assemblyScrimDuration: Double = 1.00

    private static let placeholderTones: [CoverWallTileTone] = [
        CoverWallTileTone(
            light: resolved(red: 236, green: 234, blue: 229),
            dark: resolved(red: 20, green: 20, blue: 22)
        ),
        CoverWallTileTone(
            light: resolved(red: 230, green: 233, blue: 238),
            dark: resolved(red: 24, green: 24, blue: 26)
        ),
        CoverWallTileTone(
            light: resolved(red: 224, green: 231, blue: 241),
            dark: resolved(red: 28, green: 28, blue: 31)
        ),
        CoverWallTileTone(
            light: resolved(red: 229, green: 236, blue: 232),
            dark: resolved(red: 22, green: 22, blue: 24)
        ),
        CoverWallTileTone(
            light: resolved(red: 240, green: 236, blue: 229),
            dark: resolved(red: 30, green: 30, blue: 33)
        ),
        CoverWallTileTone(
            light: resolved(red: 226, green: 229, blue: 235),
            dark: resolved(red: 18, green: 18, blue: 20)
        ),
    ]

    public init(
        columnCount: Int = 3,
        columnSpacing: CGFloat = 12,
        tileSpacing: CGFloat = 12,
        tileAspectRatio: CGFloat = 1.42,
        tiltDegrees: Double = -8,
        columnSpeeds: [CGFloat] = defaultSpeeds,
        columnInitialPhases: [CGFloat] = defaultInitialPhases
    ) {
        self.columnCount = max(1, columnCount)
        self.columnSpacing = columnSpacing.isFinite ? max(0, columnSpacing) : 12
        self.tileSpacing = tileSpacing.isFinite ? max(0, tileSpacing) : 12
        self.tileAspectRatio = (tileAspectRatio.isFinite && tileAspectRatio > 0) ? tileAspectRatio : 1.42
        self.tiltDegrees = tiltDegrees.isFinite ? tiltDegrees : 0
        self.columnSpeeds = columnSpeeds.isEmpty ? Self.defaultSpeeds : columnSpeeds
        self.columnInitialPhases = columnInitialPhases.isEmpty ? Self.defaultInitialPhases : columnInitialPhases
    }

    /// 计算给定容器宽度下单张封面的尺寸。
    public func tileSize(forContainerWidth width: CGFloat, horizontalPadding: CGFloat = 0) -> CGSize {
        guard width.isFinite, width > 0 else { return .zero }
        let safePadding = horizontalPadding.isFinite ? max(0, horizontalPadding) : 0
        let totalSpacing = columnSpacing * CGFloat(max(0, columnCount - 1)) + safePadding * 2
        let tileWidth = max(1, (width - totalSpacing) / CGFloat(columnCount))
        let tileHeight = max(1, tileWidth * tileAspectRatio)
        return CGSize(width: tileWidth, height: tileHeight)
    }

    /// 单行步进高度（卡片高 + 垂直间距）。
    public func tileStep(tileHeight: CGFloat) -> CGFloat {
        guard tileHeight.isFinite, tileHeight > 0 else { return tileSpacing }
        return tileHeight + tileSpacing
    }

    /// 单列完整周期长度。
    public func columnLoopLength(itemsPerColumn: Int, tileHeight: CGFloat) -> CGFloat {
        let count = max(1, itemsPerColumn)
        let step = tileStep(tileHeight: tileHeight)
        guard step > 0 else { return 0 }
        return CGFloat(count) * step
    }

    /// 确定性周期归位：将任意漂移偏移量精确折叠进 `(-loopLength, 0]` 区间，保证多周期首尾无缝衔接。
    public static func wrappedOffset(rawOffset: CGFloat, loopLength: CGFloat) -> CGFloat {
        guard rawOffset.isFinite, loopLength.isFinite, loopLength > 0 else { return 0 }
        var remainder = rawOffset.truncatingRemainder(dividingBy: loopLength)
        if remainder > 0 {
            remainder -= loopLength
        }
        if remainder == 0 || remainder <= -loopLength {
            return 0
        }
        return remainder
    }

    /// 指定列在 `columnSpeeds` 中的稳定滚动速度（pt/s）。
    public func speed(forColumn columnIndex: Int) -> CGFloat {
        let index = Self.positiveModulo(columnIndex, count: columnSpeeds.count)
        let candidate = columnSpeeds[index]
        return candidate.isFinite ? candidate : 0
    }

    /// 指定列在静止与起始帧的错落初相（pt）。
    public func initialPhase(forColumn columnIndex: Int) -> CGFloat {
        let index = Self.positiveModulo(columnIndex, count: columnInitialPhases.count)
        let candidate = columnInitialPhases[index]
        return candidate.isFinite ? candidate : 0
    }

    /// 计算指定列在给定时间刻的无缝垂直偏移；开启减弱动态效果时冻结持续漂移仅保留错落初相。
    public func columnOffset(
        columnIndex: Int,
        elapsedSeconds: TimeInterval,
        loopLength: CGFloat,
        reducedMotion: Bool
    ) -> CGFloat {
        let phase = initialPhase(forColumn: columnIndex)
        let drift: CGFloat
        if reducedMotion || !elapsedSeconds.isFinite {
            drift = 0
        } else {
            drift = speed(forColumn: columnIndex) * CGFloat(elapsedSeconds)
        }
        return Self.wrappedOffset(rawOffset: phase + drift, loopLength: loopLength)
    }

    /// 需要堆叠的无缝重复周期数（至少 2 个周期以覆盖视口上下溢出）。
    public func cycleCount(forContainerHeight containerHeight: CGFloat, loopLength: CGFloat) -> Int {
        guard containerHeight.isFinite, containerHeight > 0, loopLength.isFinite, loopLength > 0 else {
            return 2
        }
        return max(2, Int(ceil(containerHeight / loopLength)) + 1)
    }

    /// 确定性跨列分布索引，避免相邻列与相邻行出现连续重复封面。
    public func itemIndex(row: Int, columnIndex: Int, itemCount: Int) -> Int? {
        guard itemCount > 0 else { return nil }
        let safeRow = Self.positiveModulo(row, count: itemCount)
        let safeCol = Self.positiveModulo(columnIndex, count: columnCount)
        return Self.positiveModulo(safeRow * columnCount + safeCol, count: itemCount)
    }

    /// 返回与 `ChogumiColors` 日/夜基调一致的占位色阶。
    public static func placeholderTone(at index: Int) -> CoverWallTileTone {
        let safeIndex = positiveModulo(index, count: placeholderTones.count)
        return placeholderTones[safeIndex]
    }

    /// 按行列坐标返回对应的动态日/夜占位色彩。
    public func placeholderColor(column: Int, row: Int) -> Color {
        let toneIndex = Self.positiveModulo(column * 3 + row, count: Self.placeholderTones.count)
        return Self.placeholderTone(at: toneIndex).color
    }

    /// 计算在倾角覆盖下铺满视口所需的过扫容器尺寸（与 `LoginCoverWallView` 共用唯一公式）。
    public func overscanSize(for containerSize: CGSize) -> CGSize {
        guard containerSize.width.isFinite, containerSize.height.isFinite,
              containerSize.width > 0, containerSize.height > 0 else {
            return .zero
        }
        let absRadians = abs(tiltDegrees) * .pi / 180.0
        let width = containerSize.width * cos(absRadians) + containerSize.height * sin(absRadians) + 48
        let height = containerSize.height * cos(absRadians) + containerSize.width * sin(absRadians) + 96
        return CGSize(width: width, height: height)
    }

    /// 计算倾斜封面墙内指定列、行格心在屏幕坐标系中的真实位置（供落墙中心向外聚拢错峰与单测使用）。
    public func tileScreenCenter(
        columnIndex: Int,
        row: Int,
        itemsPerColumn: Int,
        containerSize: CGSize,
        elapsedSeconds: TimeInterval = 0,
        reducedMotion: Bool = false
    ) -> CGPoint {
        let overscan = overscanSize(for: containerSize)
        guard overscan.width > 0, overscan.height > 0 else { return .zero }
        let size = tileSize(forContainerWidth: overscan.width)
        let step = tileStep(tileHeight: size.height)
        let loopLength = columnLoopLength(itemsPerColumn: itemsPerColumn, tileHeight: size.height)
        let colOffsetY = columnOffset(
            columnIndex: columnIndex,
            elapsedSeconds: elapsedSeconds,
            loopLength: loopLength,
            reducedMotion: reducedMotion
        )
        let localX = CGFloat(columnIndex) * (size.width + columnSpacing) + size.width * 0.5 - overscan.width * 0.5
        let localY = CGFloat(row) * step + colOffsetY + size.height * 0.5 - overscan.height * 0.5
        let theta = tiltDegrees * .pi / 180.0
        let cosT = cos(theta)
        let sinT = sin(theta)
        let screenOffsetX = localX * cosT - localY * sinT
        let screenOffsetY = localX * sinT + localY * cosT
        return CGPoint(
            x: containerSize.width * 0.5 + screenOffsetX,
            y: containerSize.height * 0.5 + screenOffsetY
        )
    }

    /// 计算封面墙落墙聚拢时单格的错峰起播延时：屏幕中心格最小（0.15s），远处不超过 0.85s；减弱动态归零。
    public func assemblyDelay(
        columnIndex: Int,
        row: Int,
        itemsPerColumn: Int,
        containerSize: CGSize,
        elapsedSeconds: TimeInterval = 0,
        reducedMotion: Bool = false
    ) -> Double {
        guard !reducedMotion,
              containerSize.width.isFinite, containerSize.height.isFinite,
              containerSize.width > 0, containerSize.height > 0 else {
            return 0
        }
        let center = tileScreenCenter(
            columnIndex: columnIndex,
            row: row,
            itemsPerColumn: itemsPerColumn,
            containerSize: containerSize,
            elapsedSeconds: elapsedSeconds,
            reducedMotion: false
        )
        let dx = center.x - containerSize.width * 0.5
        let dy = center.y - containerSize.height * 0.5
        let distance = hypot(dx, dy)
        let fraction = min(max(Double(distance / Self.assemblyReferenceRadius), 0), 1)
        return Self.assemblyBaseDelay + fraction * Self.assemblyMaxDistanceDelay
    }

    /// 计算落墙聚拢时刻单格的透明度与缩放值（采用与 `ChogumiMotion.enter` 一致的快起长收曲线）。
    public static func assemblyTileState(
        delay: Double,
        elapsed: TimeInterval,
        reducedMotion: Bool
    ) -> (opacity: Double, scale: CGFloat) {
        let safeElapsed = elapsed.isFinite ? max(0, elapsed) : 0
        if reducedMotion {
            let progress = min(max(safeElapsed / ChogumiMotion.reducedCrossFadeDuration, 0), 1)
            return (opacity: progress, scale: 1.0)
        }
        let safeDelay = delay.isFinite ? max(0, delay) : 0
        let localTime = max(0, safeElapsed - safeDelay)
        let opacityT = min(max(localTime / assemblyOpacityDuration, 0), 1)
        let scaleT = min(max(localTime / assemblyScaleDuration, 0), 1)
        let opacity = ProductIntroMotion.enterEase(opacityT)
        let easedScale = ProductIntroMotion.enterEase(scaleT)
        let scale = assemblyTileInitialScale + (1.0 - assemblyTileInitialScale) * CGFloat(easedScale)
        return (opacity: opacity, scale: scale)
    }

    /// 计算落墙阶段 `WallScrim` 的淡入透明度（0.40s 起在 1.0s 内淡入）。
    public static func assemblyScrimOpacity(
        elapsed: TimeInterval,
        reducedMotion: Bool
    ) -> Double {
        let safeElapsed = elapsed.isFinite ? max(0, elapsed) : 0
        if reducedMotion {
            return min(max(safeElapsed / ChogumiMotion.reducedCrossFadeDuration, 0), 1)
        }
        let localTime = max(0, safeElapsed - assemblyScrimDelay)
        let t = min(max(localTime / assemblyScrimDuration, 0), 1)
        return ProductIntroMotion.enterEase(t)
    }

    private static func positiveModulo(_ value: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        let mod = value % count
        return mod >= 0 ? mod : mod + count
    }

    private static func resolved(red: Float, green: Float, blue: Float) -> Color.Resolved {
        Color.Resolved(
            colorSpace: .sRGB,
            red: red / 255.0,
            green: green / 255.0,
            blue: blue / 255.0,
            opacity: 1.0
        )
    }
}

/// 封面墙单遍单调锚点时钟与持续漂移门控策略（零 `TimelineView` 内 `@State` 写回，可跨平台确定性单测）。
public enum CoverWallMotionPolicy {
    /// 判定背景封面墙是否应暂停漂移：仅在开启「减弱动态效果」、场景非前台激活或显式外部暂停时冻结；
    /// 展开登录面板、弹出次级菜单、输入框聚焦与登录提交在途期间必须持续平滑漂移。
    public static func shouldPauseDrift(
        reducedMotion: Bool,
        isSceneActive: Bool = true,
        isExternallyPaused: Bool = false,
        isPanelExpanded: Bool = false,
        isSecondaryMenuExpanded: Bool = false,
        isSubmitting: Bool = false,
        hasFocusedInput: Bool = false
    ) -> Bool {
        _ = (isPanelExpanded, isSecondaryMenuExpanded, isSubmitting, hasFocusedInput)
        return reducedMotion || !isSceneActive || isExternallyPaused
    }

    public static let fallbackViewportHeight: CGFloat = 1024

    /// 计算全屏登录覆层在过渡进度 `progress`（`0...1`）下的纵向位移：
    /// 优先采用忽略安全区实测得到的完整物理视口高度，确保起止帧连同顶部安全区与倾角海报墙完整移出屏幕底缘。
    public static func coverSlideOffsetY(
        progress: CGFloat,
        viewportHeight: CGFloat,
        fallbackHeight: CGFloat = fallbackViewportHeight
    ) -> CGFloat {
        let clamped = progress.isFinite ? min(max(progress, 0), 1) : 1
        let measured = (viewportHeight.isFinite && viewportHeight > 0) ? viewportHeight : 0
        let safeFallback = (fallbackHeight.isFinite && fallbackHeight > 0) ? fallbackHeight : fallbackViewportHeight
        let resolvedHeight = measured > 0 ? measured : safeFallback
        return (1.0 - clamped) * resolvedHeight
    }

    /// 解析全屏登录覆层所需的系统容器安全区内缩（排除软键盘安全区），供忽略 `.container` 安全区的全幅舞台精确还原顶栏与底栏静息边距。
    public static func resolvedContainerSafeAreaInsets(
        fullViewportRect: CGRect,
        safeStageRect: CGRect
    ) -> EdgeInsets {
        guard fullViewportRect.width.isFinite,
              fullViewportRect.height.isFinite,
              fullViewportRect.width > 0,
              fullViewportRect.height > 0,
              safeStageRect.width.isFinite,
              safeStageRect.height.isFinite,
              safeStageRect.width > 0,
              safeStageRect.height > 0 else {
            return EdgeInsets()
        }
        return EdgeInsets(
            top: max(0, safeStageRect.minY - fullViewportRect.minY),
            leading: max(0, safeStageRect.minX - fullViewportRect.minX),
            bottom: max(0, fullViewportRect.maxY - safeStageRect.maxY),
            trailing: max(0, fullViewportRect.maxX - safeStageRect.maxX)
        )
    }

    /// 解析全幅登录前景舞台的底部内边距：静息时精确贴齐系统底部安全区，软键盘升起时无缝切换至键盘重叠高度。
    public static func resolvedBottomStageInset(
        containerBottomSafeArea: CGFloat,
        effectiveKeyboardOverlap: CGFloat
    ) -> CGFloat {
        let safeBottom = containerBottomSafeArea.isFinite ? max(0, containerBottomSafeArea) : 0
        let safeOverlap = effectiveKeyboardOverlap.isFinite ? max(0, effectiveKeyboardOverlap) : 0
        return max(safeBottom, safeOverlap)
    }

    /// 由 `UIKeyboardFrameEndUserInfoKey`（已换算至窗口/视口坐标系）计算停靠软键盘对视口底缘的遮挡高度：
    /// - 脱离 SwiftUI `.keyboard` 安全区布局探针，彻底规避第三方输入法 XPC 握手期间 `onGeometryChange -> @State -> layoutSubviews` 的同步重排死锁；
    /// - 外接实体键盘、收起态或远离视口底缘的悬浮键盘统一返回 `0`。
    public static func keyboardBottomOverlap(
        endFrameInViewport: CGRect,
        viewportBounds: CGRect
    ) -> CGFloat {
        guard endFrameInViewport.width.isFinite,
              endFrameInViewport.height.isFinite,
              endFrameInViewport.width > 0,
              endFrameInViewport.height > 0,
              viewportBounds.width.isFinite,
              viewportBounds.height.isFinite,
              viewportBounds.width > 0,
              viewportBounds.height > 0 else {
            return 0
        }
        let intersection = viewportBounds.intersection(endFrameInViewport)
        guard !intersection.isNull, !intersection.isEmpty, intersection.height > 0 else {
            return 0
        }
        guard endFrameInViewport.maxY >= viewportBounds.maxY - 2 else {
            return 0
        }
        return max(0, viewportBounds.maxY - intersection.minY)
    }

    /// 解析原墙登录页整屏呈现与收起过渡：
    /// - 常规模式以不透明整屏纵向滑动驱动海报墙、画布与底部玻璃操作簇同速刚体进退，杜绝半透明叠印与伪影；
    /// - 开启减弱动态效果时回落为克制交叉淡变。
    @MainActor
    public static func loginPresentationTransition(
        reducedMotion: Bool,
        viewportHeight: CGFloat
    ) -> AnyTransition {
        if reducedMotion {
            return .opacity
        }
        return .modifier(
            active: FullScreenCoverSlideModifier(progress: 0, viewportHeight: viewportHeight),
            identity: FullScreenCoverSlideModifier(progress: 1, viewportHeight: viewportHeight)
        )
    }
}

/// 驱动全屏登录覆层整体刚体进退的可动画修饰器：确保海报墙、渐变遮罩、顶栏与底部液态玻璃操作簇共享同一纵向位移。
public struct FullScreenCoverSlideModifier: ViewModifier, Animatable {
    public var progress: CGFloat
    public var viewportHeight: CGFloat

    nonisolated public var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    nonisolated public init(progress: CGFloat, viewportHeight: CGFloat) {
        self.progress = progress
        self.viewportHeight = viewportHeight
    }

    public func body(content: Content) -> some View {
        content
            .geometryGroup()
            .offset(
                y: CoverWallMotionPolicy.coverSlideOffsetY(
                    progress: progress,
                    viewportHeight: viewportHeight
                )
            )
    }
}

/// 登录表单软键盘重叠高度更新时的过渡方式。
public enum LoginKeyboardOverlapTransition: Equatable, Sendable {
    /// 无动画直接同步（用于交互式下滑收起或逐帧连续跟手位移，保持零滞后跟手）。
    case immediate
    /// 以入场减速曲线平滑抬升（用于从静止点击输入框单步唤起软键盘，与系统键盘升起同频对齐）。
    case smoothPresent
    /// 以强减速曲线平滑微移（用于键盘已展开静息后切换输入法或工具栏高度的台阶变化）。
    case smoothStep
    /// 以离场曲线平滑收起（用于显式收起键盘且底距单帧归零时）。
    case smoothDismiss
}

/// 登录页软键盘底部重叠高度稳定器（纯值类型状态机，可确定性单测）：
/// - 从零单步唤起软键盘时返回 `.smoothPresent`，杜绝无动画单帧瞬移；
/// - 吸收在普通输入框与安全密码框之间切换焦点时，系统先卸载再挂载 AutoFill / 候选词附件栏引发的瞬态塌陷抖动；
/// - 连续多帧单调下滑（`scrollDismissesKeyboard(.interactively)`）时立即解除暂挂并 1:1 跟手释放；
/// - 在键盘已展开静息后切至更高输入法（如带工具栏的第三方输入法）时返回 `.smoothStep`，消除单帧硬跳；
/// - 切至更矮键盘且满 `transientDropHoldDuration`（120ms）未回弹时，经 `settlePendingDrop` 一次性平滑落位；
/// - 显式收起键盘或跌幅越过附件栏阈值时零延迟立即释放。
public struct LoginKeyboardOverlapState: Equatable, Sendable {
    public static let activeKeyboardThreshold: CGFloat = 120
    public static let maxTransientAccessoryDrop: CGFloat = 80
    public static let settledBeforeStepInterval: TimeInterval = 0.08
    public static let smoothStepContinuationWindow: TimeInterval = 0.32
    public static let transientDropHoldDuration: TimeInterval = 0.12
    public static let responderHandoffHoldDuration: TimeInterval = 0.28

    public private(set) var effectiveOverlap: CGFloat = 0
    public private(set) var rawOverlap: CGFloat = 0
    public private(set) var pendingSettledOverlap: CGFloat? = nil
    public private(set) var pendingSettleGeneration: UInt64 = 0
    public private(set) var isExplicitlyDismissing: Bool = false
    private var isInteractiveDragging: Bool = false
    private var lastRawUpdateTime: TimeInterval? = nil
    private var lastSmoothStepTime: TimeInterval? = nil
    private var responderHandoffUntil: TimeInterval? = nil

    public init() {}

    public mutating func markExplicitDismiss() {
        isExplicitlyDismissing = true
        isInteractiveDragging = false
        responderHandoffUntil = nil
        if pendingSettledOverlap != nil {
            pendingSettledOverlap = nil
            pendingSettleGeneration &+= 1
            if rawOverlap < effectiveOverlap {
                effectiveOverlap = rawOverlap
            }
        }
    }

    public mutating func noteFieldFocused() {
        isExplicitlyDismissing = false
        isInteractiveDragging = false
    }

    /// 场景即将失活（切换应用、拉下通知/控制中心）时同步清空重叠高度并作废挂起防抖计时器，
    /// 配合外层主动注销 First Responder，杜绝后台切回时第三方输入法扩展与系统安全键盘争抢 `UIKeyboardTaskQueue` 死锁。
    public mutating func resetForSceneDeactivation() {
        effectiveOverlap = 0
        rawOverlap = 0
        pendingSettledOverlap = nil
        pendingSettleGeneration &+= 1
        isExplicitlyDismissing = false
        isInteractiveDragging = false
        lastRawUpdateTime = nil
        lastSmoothStepTime = nil
        responderHandoffUntil = nil
    }

    /// 密码明密文双框原地切换焦点时开启短暂保护窗口，防止第一响应者交接瞬态触发整卡下坠与回弹。
    public mutating func beginResponderHandoff(now: TimeInterval) {
        let safeNow = now.isFinite ? now : 0
        isExplicitlyDismissing = false
        isInteractiveDragging = false
        responderHandoffUntil = safeNow + Self.responderHandoffHoldDuration
    }

    public mutating func ingestRawOverlap(
        _ candidateRaw: CGFloat,
        now: TimeInterval
    ) -> LoginKeyboardOverlapTransition {
        let clamped = candidateRaw.isFinite ? max(0, candidateRaw) : 0
        let safeNow = now.isFinite ? now : 0
        let previousRaw = rawOverlap
        let previousEffective = effectiveOverlap
        let dt = lastRawUpdateTime.map { max(0, safeNow - $0) } ?? .infinity
        if abs(clamped - previousRaw) > 0.01 || lastRawUpdateTime == nil {
            lastRawUpdateTime = safeNow
        }
        rawOverlap = clamped

        let wasExplicitDismiss = isExplicitlyDismissing
        let isWithinResponderHandoff = responderHandoffUntil.map { safeNow <= $0 } ?? false
        if clamped <= 0.5 && !isWithinResponderHandoff {
            isExplicitlyDismissing = false
            isInteractiveDragging = false
        }

        if clamped >= previousEffective - 0.01 {
            if pendingSettledOverlap != nil {
                pendingSettledOverlap = nil
                pendingSettleGeneration &+= 1
            }
            if clamped >= Self.activeKeyboardThreshold {
                responderHandoffUntil = nil
            }
            if clamped > previousRaw + 0.5 {
                isExplicitlyDismissing = false
                isInteractiveDragging = false
            }
            effectiveOverlap = clamped
            let deltaUp = clamped - previousEffective
            let rawStepUp = clamped - previousRaw
            if previousEffective < Self.activeKeyboardThreshold,
               clamped >= Self.activeKeyboardThreshold,
               rawStepUp >= Self.activeKeyboardThreshold * 0.5 {
                return .smoothPresent
            }
            let isContinuingSmoothStep = lastSmoothStepTime.map {
                max(0, safeNow - $0) < Self.smoothStepContinuationWindow
            } ?? false
            if previousEffective >= Self.activeKeyboardThreshold,
               deltaUp >= 2,
               deltaUp <= 120,
               (dt >= Self.settledBeforeStepInterval || isContinuingSmoothStep) {
                lastSmoothStepTime = safeNow
                return .smoothStep
            }
            return .immediate
        }

        if clamped > previousRaw + 0.5 {
            isInteractiveDragging = false
        } else if !isWithinResponderHandoff,
                  previousRaw < previousEffective - 0.5,
                  clamped < previousRaw - 0.5 {
            isInteractiveDragging = true
        }

        let drop = previousEffective - clamped
        if !wasExplicitDismiss,
           !isInteractiveDragging,
           (isWithinResponderHandoff || (clamped >= Self.activeKeyboardThreshold && drop <= Self.maxTransientAccessoryDrop)) {
            pendingSettledOverlap = clamped
            pendingSettleGeneration &+= 1
            return .immediate
        }

        if pendingSettledOverlap != nil {
            pendingSettledOverlap = nil
            pendingSettleGeneration &+= 1
        }
        lastSmoothStepTime = nil
        effectiveOverlap = clamped
        if previousEffective >= Self.activeKeyboardThreshold,
           clamped <= 1.0,
           !isInteractiveDragging,
           (wasExplicitDismiss || (previousRaw - clamped) >= Self.activeKeyboardThreshold * 0.5 || dt >= Self.settledBeforeStepInterval) {
            return .smoothDismiss
        }
        return .immediate
    }

    public mutating func settlePendingDrop(generation: UInt64) -> Bool {
        guard generation == pendingSettleGeneration,
              let target = pendingSettledOverlap else {
            return false
        }
        pendingSettledOverlap = nil
        guard target < effectiveOverlap - 0.01 else {
            return false
        }
        effectiveOverlap = target
        return true
    }
}

/// 封面墙累积时间锚点状态机：初始化即在非暂停态绑定起始锚点（首帧零跳变），暂停与恢复间无损保留累计相位。
public struct CoverWallClock: Equatable, Sendable {
    public private(set) var accumulatedElapsed: TimeInterval
    public private(set) var runAnchorDate: Date?

    public init(
        accumulatedElapsed: TimeInterval = 0,
        initiallyPaused: Bool = false,
        now: Date = Date()
    ) {
        self.accumulatedElapsed = accumulatedElapsed.isFinite ? max(0, accumulatedElapsed) : 0
        self.runAnchorDate = initiallyPaused ? nil : now
    }

    public func elapsedSeconds(at date: Date, isPaused: Bool) -> TimeInterval {
        guard !isPaused, let runAnchorDate else {
            return accumulatedElapsed
        }
        let delta = date.timeIntervalSince(runAnchorDate)
        guard delta.isFinite, delta > 0 else {
            return accumulatedElapsed
        }
        return accumulatedElapsed + delta
    }

    public mutating func setPaused(_ isPaused: Bool, now: Date) {
        if isPaused {
            if let runAnchorDate {
                let delta = now.timeIntervalSince(runAnchorDate)
                if delta.isFinite, delta > 0 {
                    accumulatedElapsed += delta
                }
                self.runAnchorDate = nil
            }
        } else if runAnchorDate == nil {
            runAnchorDate = now
        }
    }
}

/// 保持单一无条件 `ScrollView` 视图树身份的自适应高度布局：
/// - 内容固有高度不超过父容器可用高度时，精确贴合内容固有高度（零多余留白）；
/// - 软键盘升起、展示内联报错横幅或开启无障碍超大字号导致可用高度收紧时，平滑钳制在可用上限内转为内部滚动，
///   既不顶撞顶部操作栏，也绝不因切换条件分支销毁 `UITextField` 焦点。
public struct IntrinsicHeightScrollLayout: Layout {
    public init() {}

    public func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        guard let first = subviews.first else { return .zero }
        let idealSize = first.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        let resolvedWidth: CGFloat = if let proposedWidth = proposal.width, proposedWidth.isFinite {
            max(0, proposedWidth)
        } else {
            max(0, idealSize.width)
        }
        let idealHeight = idealSize.height.isFinite ? max(0, idealSize.height) : 0
        let resolvedHeight: CGFloat = if let proposedHeight = proposal.height, proposedHeight.isFinite {
            min(idealHeight, max(0, proposedHeight))
        } else {
            idealHeight
        }
        return CGSize(width: resolvedWidth, height: resolvedHeight)
    }

    public func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        guard let first = subviews.first else { return }
        first.place(
            at: bounds.origin,
            anchor: .topLeading,
            proposal: ProposedViewSize(width: bounds.width, height: bounds.height)
        )
    }
}

// MARK: - 连续展开液态玻璃底部操作簇

/// 底部次级玻璃菜单项定义。
public struct ExpandingGlassMenuItem: Identifiable, Sendable {
    public enum ItemRole: Sendable, Equatable {
        case standard
        case destructive

        internal var buttonRole: ButtonRole? {
            switch self {
            case .standard: nil
            case .destructive: .destructive
            }
        }
    }

    public let id: String
    public let title: String
    public let systemImage: String?
    public let role: ItemRole
    public let isSelected: Bool
    public let action: @MainActor @Sendable () -> Void

    public init(
        id: String,
        title: String,
        systemImage: String? = nil,
        role: ItemRole = .standard,
        isSelected: Bool = false,
        action: @escaping @MainActor @Sendable () -> Void
    ) {
        self.id = id
        self.title = title
        self.systemImage = systemImage
        self.role = role
        self.isSelected = isSelected
        self.action = action
    }
}

/// `ExpandingGlassActionCluster` 的同心连续圆角、弹窗锚点与倒序错峰延时纯计算（可独立单测）。
public enum ExpandingGlassClusterLayout {
    public static let collapsedControlHeight: CGFloat = 48
    public static let collapsedCornerRadius: CGFloat = ChogumiRadius.xxl
    public static let expandedCornerRadius: CGFloat = 32
    public static let defaultPanelPadding: CGFloat = ChogumiRadius.lg
    public static let defaultItemSpacing: CGFloat = ChogumiRadius.md
    public static let defaultGlassMergeSpacing: CGFloat = ChogumiSpacing.xs
    public static let secondaryMenuCornerRadius: CGFloat = ChogumiRadius.xxl
    public static let secondaryMenuPadding: CGFloat = ChogumiRadius.sm
    public static let secondaryAnchor: UnitPoint = .bottomLeading
    public static let secondaryCollapsedScale: CGFloat = 0.96
    public static let secondaryStaggerStep: Double = 0.03
    public static let secondaryStaggerCap: Double = 0.24
    public static let isSecondaryMenuSurfaceInteractive = false

    /// 主玻璃表面仅在折叠为单按钮时启用 `.interactive(true)`；展开为多控件表单面板时必须关闭容器级按压形变，杜绝点击输入框时整卡弹跳。
    public static func isPrimarySurfaceInteractive(isExpanded: Bool) -> Bool {
        !isExpanded
    }

    /// 计算 `GlassEffectContainer(spacing:)` 液态融合距离阈值：严格小于相邻控件静息间距，防止按压左侧取消钮时与右侧表单面板发生 SDF 黏连抖动。
    public static func resolvedGlassMergeSpacing(
        itemSpacing: CGFloat = defaultItemSpacing,
        preferredMergeSpacing: CGFloat = defaultGlassMergeSpacing
    ) -> CGFloat {
        guard itemSpacing.isFinite, itemSpacing > ChogumiSpacing.xxs else { return 0 }
        let safePreferred = preferredMergeSpacing.isFinite ? max(0, preferredMergeSpacing) : 0
        return min(safePreferred, max(0, itemSpacing - ChogumiSpacing.xxs))
    }

    /// 主玻璃容器按展开状态解析外层连续圆角半径（4pt 网格：`24 -> 32`）。
    public static func primaryCornerRadius(
        isExpanded: Bool,
        collapsed: CGFloat = collapsedCornerRadius,
        expanded: CGFloat = expandedCornerRadius
    ) -> CGFloat {
        isExpanded ? expanded : collapsed
    }

    /// 依据外层圆角与内边距计算严格同心内圆角：`max(4, outer - padding)`。
    public static func primaryInnerCornerRadius(
        isExpanded: Bool,
        padding: CGFloat = defaultPanelPadding,
        collapsed: CGFloat = collapsedCornerRadius,
        expanded: CGFloat = expandedCornerRadius
    ) -> CGFloat {
        let outer = primaryCornerRadius(isExpanded: isExpanded, collapsed: collapsed, expanded: expanded)
        return ChogumiRadius.concentric(outer: outer, padding: padding)
    }

    /// 向上生长菜单的倒序揭示步数：最靠近底部触发器的最后一项最先亮出（索引 0）。
    public static func reverseStaggerIndex(itemIndex: Int, totalCount: Int) -> Int {
        guard totalCount > 0 else { return 0 }
        let clamped = min(max(itemIndex, 0), totalCount - 1)
        return totalCount - 1 - clamped
    }

    /// 向上生长菜单的倒序错峰延时；开启减弱动态效果时严格归零。
    public static func reverseStaggerDelay(
        itemIndex: Int,
        totalCount: Int,
        reducedMotion: Bool
    ) -> Double {
        let reverseIndex = reverseStaggerIndex(itemIndex: itemIndex, totalCount: totalCount)
        return ChogumiMotion.staggerDelay(
            index: reverseIndex,
            reducedMotion: reducedMotion,
            step: secondaryStaggerStep,
            maxDelay: secondaryStaggerCap
        )
    }

    /// 次级菜单从底部起点展开/收起时的缩放系数；开启减弱动态效果时禁用缩放。
    public static func secondaryScale(isExpanded: Bool, reducedMotion: Bool) -> CGFloat {
        guard !reducedMotion else { return 1.0 }
        return isExpanded ? 1.0 : secondaryCollapsedScale
    }
}

/// 底部连续展开液态玻璃动作簇（遵循连续过渡、同心圆角、Popover 起点与角色化动效）：
/// - 全簇共用单个 `GlassEffectContainer`，避免分离渲染通道；
/// - 主按钮保持同一 `.glassEffect(..., in: ChogumiCornerShape)` 视图并动画框架尺寸与连续圆角，绝不缩放拉伸文字排版；
/// - 次级菜单在底部操作行上方占据独立空间，由左侧圆钮原位展开和收起；主面板展开时左侧切换为取消胶囊；
/// - 开启 `accessibilityReduceMotion` 时零错峰延时与零缩放，回落为利落淡变。
public struct ExpandingGlassActionCluster<PrimaryTrigger: View, PrimaryPanel: View>: View {
    @Binding private var isPrimaryExpanded: Bool
    private let externalSecondaryExpanded: Binding<Bool>?
    private let secondaryItems: [ExpandingGlassMenuItem]
    private let secondaryTriggerLabel: String
    private let secondaryTriggerSystemImage: String
    private let cancelTitle: String
    private let primaryTint: Color?
    private let glassSpacing: CGFloat
    private let panelPadding: CGFloat
    private let collapsedCornerRadius: CGFloat
    private let expandedCornerRadius: CGFloat
    private let onPrimaryCollapse: (@MainActor () -> Void)?
    private let primaryTrigger: () -> PrimaryTrigger
    private let primaryPanel: (_ innerCornerRadius: CGFloat) -> PrimaryPanel

    @State private var internalSecondaryExpanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        isPrimaryExpanded: Binding<Bool>,
        isSecondaryExpanded: Binding<Bool>? = nil,
        secondaryItems: [ExpandingGlassMenuItem] = [],
        secondaryTriggerLabel: String = "更多选项",
        secondaryTriggerSystemImage: String = "ellipsis",
        cancelTitle: String = "取消",
        primaryTint: Color? = nil,
        glassSpacing: CGFloat = ChogumiRadius.md,
        panelPadding: CGFloat = ExpandingGlassClusterLayout.defaultPanelPadding,
        collapsedCornerRadius: CGFloat = ExpandingGlassClusterLayout.collapsedCornerRadius,
        expandedCornerRadius: CGFloat = ExpandingGlassClusterLayout.expandedCornerRadius,
        onPrimaryCollapse: (@MainActor () -> Void)? = nil,
        @ViewBuilder primaryTrigger: @escaping () -> PrimaryTrigger,
        @ViewBuilder primaryPanel: @escaping (_ innerCornerRadius: CGFloat) -> PrimaryPanel
    ) {
        self._isPrimaryExpanded = isPrimaryExpanded
        self.externalSecondaryExpanded = isSecondaryExpanded
        self.secondaryItems = secondaryItems
        self.secondaryTriggerLabel = secondaryTriggerLabel
        self.secondaryTriggerSystemImage = secondaryTriggerSystemImage
        self.cancelTitle = cancelTitle
        self.primaryTint = primaryTint
        self.glassSpacing = glassSpacing
        self.panelPadding = panelPadding
        self.collapsedCornerRadius = collapsedCornerRadius
        self.expandedCornerRadius = expandedCornerRadius
        self.onPrimaryCollapse = onPrimaryCollapse
        self.primaryTrigger = primaryTrigger
        self.primaryPanel = primaryPanel
    }

    private var isSecondaryExpanded: Bool {
        externalSecondaryExpanded?.wrappedValue ?? internalSecondaryExpanded
    }

    private func setSecondaryExpanded(_ value: Bool) {
        if let externalSecondaryExpanded {
            externalSecondaryExpanded.wrappedValue = value
        } else {
            internalSecondaryExpanded = value
        }
    }

    private var currentPrimaryCornerRadius: CGFloat {
        ExpandingGlassClusterLayout.primaryCornerRadius(
            isExpanded: isPrimaryExpanded,
            collapsed: collapsedCornerRadius,
            expanded: expandedCornerRadius
        )
    }

    private var currentInnerCornerRadius: CGFloat {
        ExpandingGlassClusterLayout.primaryInnerCornerRadius(
            isExpanded: isPrimaryExpanded,
            padding: panelPadding,
            collapsed: collapsedCornerRadius,
            expanded: expandedCornerRadius
        )
    }

    private var primaryMorphAnimation: Animation? {
        ChogumiMotion.resolved(
            isPrimaryExpanded ? ChogumiMotion.enter : ChogumiMotion.exit,
            reducedMotion: reduceMotion
        )
    }

    private var secondaryMorphAnimation: Animation? {
        ChogumiMotion.resolved(
            isSecondaryExpanded ? ChogumiMotion.enter : ChogumiMotion.exit,
            reducedMotion: reduceMotion
        )
    }

    private var resolvedMergeSpacing: CGFloat {
        ExpandingGlassClusterLayout.resolvedGlassMergeSpacing(itemSpacing: glassSpacing)
    }

    public var body: some View {
        GlassEffectContainer(spacing: resolvedMergeSpacing) {
            VStack(alignment: .leading, spacing: glassSpacing) {
                if !isPrimaryExpanded && isSecondaryExpanded && !secondaryItems.isEmpty {
                    SecondaryExpandedMenuView(
                        items: secondaryItems,
                        reduceMotion: reduceMotion,
                        onSelect: selectSecondaryItem
                    )
                    .transition(popoverOriginTransition)
                }

                HStack(alignment: .bottom, spacing: glassSpacing) {
                    if isPrimaryExpanded {
                        ExpandingGlassCancelButton(
                            title: cancelTitle,
                            action: collapsePrimary
                        )
                        .transition(popoverOriginTransition)
                    } else if !secondaryItems.isEmpty {
                        SecondaryTriggerSlotView(
                            isExpanded: isSecondaryExpanded,
                            label: secondaryTriggerLabel,
                            systemImage: secondaryTriggerSystemImage,
                            action: isSecondaryExpanded ? collapseSecondaryMenu : openSecondaryMenu
                        )
                        .transition(popoverOriginTransition)
                    }

                    PrimaryGlassSurfaceView(
                        isExpanded: isPrimaryExpanded,
                        cornerRadius: currentPrimaryCornerRadius,
                        innerCornerRadius: currentInnerCornerRadius,
                        panelPadding: panelPadding,
                        primaryTint: primaryTint,
                        reduceMotion: reduceMotion,
                        onExpand: expandPrimary,
                        primaryTrigger: primaryTrigger,
                        primaryPanel: primaryPanel
                    )
                }
            }
        }
        .animation(primaryMorphAnimation, value: isPrimaryExpanded)
        .animation(secondaryMorphAnimation, value: isSecondaryExpanded)
        .onChange(of: isPrimaryExpanded) { _, expanded in
            if expanded && isSecondaryExpanded {
                setSecondaryExpanded(false)
            }
        }
    }

    private func expandPrimary() {
        let enterAnim = ChogumiMotion.resolved(ChogumiMotion.enter, reducedMotion: reduceMotion)
        withAnimation(enterAnim) {
            setSecondaryExpanded(false)
            isPrimaryExpanded = true
        }
    }

    private func collapsePrimary() {
        let exitAnim = ChogumiMotion.resolved(ChogumiMotion.exit, reducedMotion: reduceMotion)
        withAnimation(exitAnim) {
            isPrimaryExpanded = false
            setSecondaryExpanded(false)
        }
        onPrimaryCollapse?()
    }

    private func openSecondaryMenu() {
        let enterAnim = ChogumiMotion.resolved(ChogumiMotion.enter, reducedMotion: reduceMotion)
        withAnimation(enterAnim) {
            setSecondaryExpanded(true)
        }
    }

    private func collapseSecondaryMenu() {
        let exitAnim = ChogumiMotion.resolved(ChogumiMotion.exit, reducedMotion: reduceMotion)
        withAnimation(exitAnim) {
            setSecondaryExpanded(false)
        }
    }

    private func selectSecondaryItem(_ item: ExpandingGlassMenuItem) {
        collapseSecondaryMenu()
        item.action()
    }

    private var popoverOriginTransition: AnyTransition {
        if reduceMotion {
            return .opacity
        }
        return .scale(
            scale: ExpandingGlassClusterLayout.secondaryScale(isExpanded: false, reducedMotion: false),
            anchor: ExpandingGlassClusterLayout.secondaryAnchor
        ).combined(with: .opacity)
    }
}

private struct SecondaryTriggerSlotView: View {
    let isExpanded: Bool
    let label: String
    let systemImage: String
    let action: @MainActor () -> Void

    var body: some View {
        Button(action: action) {
            SwiftUI.Label {
                Text(verbatim: isExpanded ? "收起" : label)
            } icon: {
                Image(systemName: isExpanded ? "xmark" : systemImage)
            }
            .labelStyle(.iconOnly)
            .font(ChogumiTypography.bodyReading.weight(.medium))
            .foregroundStyle(ChogumiColors.inkPrimary)
            .frame(
                width: ExpandingGlassClusterLayout.collapsedControlHeight,
                height: ExpandingGlassClusterLayout.collapsedControlHeight
            )
            .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
    }
}

private struct ExpandingGlassCancelButton: View {
    let title: String
    let action: @MainActor () -> Void

    var body: some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(ChogumiTypography.actionSecondary)
                .foregroundStyle(ChogumiColors.inkPrimary)
                .padding(.horizontal, ChogumiControlMetrics.secondaryButtonHorizontalPadding)
                .frame(height: ExpandingGlassClusterLayout.collapsedControlHeight)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
    }
}

private struct SecondaryExpandedMenuView: View {
    let items: [ExpandingGlassMenuItem]
    let reduceMotion: Bool
    let onSelect: @MainActor (ExpandingGlassMenuItem) -> Void

    var body: some View {
        let menuShape = ChogumiCornerShape(radius: ExpandingGlassClusterLayout.secondaryMenuCornerRadius)
        let rowRadius = ChogumiRadius.concentric(
            outer: ExpandingGlassClusterLayout.secondaryMenuCornerRadius,
            padding: ExpandingGlassClusterLayout.secondaryMenuPadding
        )
        let rowShape = ChogumiCornerShape(radius: rowRadius)

        VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                SecondaryGlassMenuRow(
                    item: item,
                    rowShape: rowShape,
                    staggerDelay: ExpandingGlassClusterLayout.reverseStaggerDelay(
                        itemIndex: index,
                        totalCount: items.count,
                        reducedMotion: reduceMotion
                    ),
                    reduceMotion: reduceMotion
                ) {
                    onSelect(item)
                }
            }
        }
        .padding(ExpandingGlassClusterLayout.secondaryMenuPadding)
        .frame(
            minWidth: ChogumiControlMetrics.expandingMenuMinWidth,
            maxWidth: ChogumiControlMetrics.expandingMenuMaxWidth,
            alignment: .leading
        )
        .glassEffect(
            .regular.interactive(ExpandingGlassClusterLayout.isSecondaryMenuSurfaceInteractive),
            in: menuShape
        )
    }
}

private struct PrimaryGlassSurfaceView<PrimaryTrigger: View, PrimaryPanel: View>: View {
    let isExpanded: Bool
    let cornerRadius: CGFloat
    let innerCornerRadius: CGFloat
    let panelPadding: CGFloat
    let primaryTint: Color?
    let reduceMotion: Bool
    let onExpand: @MainActor () -> Void
    let primaryTrigger: () -> PrimaryTrigger
    let primaryPanel: (_ innerCornerRadius: CGFloat) -> PrimaryPanel

    private var primaryPanelTransition: AnyTransition {
        let insertionAnim: Animation = reduceMotion
            ? ChogumiMotion.reducedCrossFade
            : ChogumiMotion.enter.delay(0.16)
        let removalAnim: Animation = reduceMotion
            ? ChogumiMotion.reducedCrossFade
            : .easeIn(duration: 0.10)
        return .asymmetric(
            insertion: .opacity.animation(insertionAnim),
            removal: .opacity.animation(removalAnim)
        )
    }

    private var primaryTriggerTransition: AnyTransition {
        let insertionAnim: Animation = reduceMotion
            ? ChogumiMotion.reducedCrossFade
            : ChogumiMotion.enter.delay(0.08)
        let removalAnim: Animation = reduceMotion
            ? ChogumiMotion.reducedCrossFade
            : .easeIn(duration: 0.12)
        return .asymmetric(
            insertion: .opacity.animation(insertionAnim),
            removal: .opacity.animation(removalAnim)
        )
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let isInteractive = ExpandingGlassClusterLayout.isPrimarySurfaceInteractive(isExpanded: isExpanded)
        let glassVariant: Glass = if let primaryTint {
            .regular.tint(primaryTint).interactive(isInteractive)
        } else {
            .regular.interactive(isInteractive)
        }

        Group {
            if isExpanded {
                primaryPanel(innerCornerRadius)
                    .padding(panelPadding)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background {
                        Color.clear
                            .contentShape(shape)
                            .onTapGesture {}
                    }
                    .transition(primaryPanelTransition)
            } else {
                Button(action: onExpand) {
                    primaryTrigger()
                        .font(ChogumiTypography.actionPrimary)
                        .padding(.horizontal, ChogumiSpacing.md)
                        .frame(
                            maxWidth: .infinity,
                            minHeight: ExpandingGlassClusterLayout.collapsedControlHeight
                        )
                        .contentShape(shape)
                }
                .buttonStyle(.plain)
                .transition(primaryTriggerTransition)
            }
        }
        .glassEffect(glassVariant, in: shape)
    }
}

private struct SecondaryGlassMenuRow: View {
    let item: ExpandingGlassMenuItem
    let rowShape: ChogumiCornerShape
    let staggerDelay: Double
    let reduceMotion: Bool
    let onTap: @MainActor () -> Void

    @State private var isRevealed = false

    private var foregroundColor: Color {
        switch item.role {
        case .destructive:
            ChogumiColors.danger
        case .standard:
            item.isSelected ? ChogumiColors.accent : ChogumiColors.inkPrimary
        }
    }

    var body: some View {
        Button(role: item.role.buttonRole, action: onTap) {
            HStack(spacing: ChogumiSpacing.xs) {
                if let systemImage = item.systemImage {
                    Image(systemName: systemImage)
                        .font(ChogumiTypography.actionSecondary)
                        .frame(width: ChogumiControlMetrics.expandingMenuIconWidth)
                        .accessibilityHidden(true)
                }

                Text(verbatim: item.title)
                    .font(ChogumiTypography.actionSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if item.isSelected {
                    Image(systemName: "checkmark")
                        .font(ChogumiTypography.meta.weight(.semibold))
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(foregroundColor)
            .padding(.horizontal, ChogumiSpacing.sm)
            .padding(.vertical, ChogumiSpacing.sm)
            .background(
                item.isSelected ? ChogumiColors.accentSoft : Color.clear,
                in: rowShape
            )
            .contentShape(rowShape)
        }
        .buttonStyle(.plain)
        .opacity(reduceMotion || isRevealed ? 1 : 0)
        .offset(y: (reduceMotion || isRevealed) ? 0 : ChogumiControlMetrics.expandingMenuRevealOffset)
        .onAppear {
            guard !reduceMotion else {
                isRevealed = true
                return
            }
            let anim = ChogumiMotion.tapPlace.delay(staggerDelay)
            withAnimation(anim) {
                isRevealed = true
            }
        }
    }
}

// MARK: - 渐进散焦背景修饰器

/// `ProgressiveDefocusModifier` 的散焦半径、同步缩放与轻度压暗纯数值计算（可独立单测）。
public struct ProgressiveDefocusMetrics: Equatable, Sendable {
    public let blurRadius: CGFloat
    public let scale: CGFloat
    public let dimOpacity: Double

    public init(blurRadius: CGFloat, scale: CGFloat, dimOpacity: Double) {
        self.blurRadius = blurRadius
        self.scale = scale
        self.dimOpacity = dimOpacity
    }

    public static func resolve(
        progress: Double,
        maxBlurRadius: CGFloat = 12,
        targetScale: CGFloat = 0.96,
        maxDimOpacity: Double = 0.16,
        reducedMotion: Bool
    ) -> ProgressiveDefocusMetrics {
        let clamped = progress.isFinite ? min(max(progress, 0), 1) : 0
        let safeBlur = maxBlurRadius.isFinite ? max(0, maxBlurRadius) : 0
        let safeDim = maxDimOpacity.isFinite ? min(max(maxDimOpacity, 0), 1) : 0
        let safeTargetScale = (targetScale.isFinite && targetScale > 0) ? targetScale : 1.0

        let blur = safeBlur * CGFloat(clamped)
        let dim = safeDim * clamped
        let scale: CGFloat = reducedMotion
            ? 1.0
            : 1.0 + (safeTargetScale - 1.0) * CGFloat(clamped)

        return ProgressiveDefocusMetrics(blurRadius: blur, scale: scale, dimOpacity: dim)
    }
}

/// 渐进散焦修饰器：在浮层或登录卡片展开时将底层画布同步虚化并轻幅退后；减弱动态效果下禁用缩放保留淡变虚化。
public struct ProgressiveDefocusModifier: ViewModifier {
    private let progress: Double
    private let maxBlurRadius: CGFloat
    private let targetScale: CGFloat
    private let maxDimOpacity: Double
    private let animatesChanges: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        isDefocused: Bool,
        maxBlurRadius: CGFloat = 12,
        targetScale: CGFloat = 0.96,
        maxDimOpacity: Double = 0.16,
        animatesChanges: Bool = true
    ) {
        self.progress = isDefocused ? 1 : 0
        self.maxBlurRadius = maxBlurRadius
        self.targetScale = targetScale
        self.maxDimOpacity = maxDimOpacity
        self.animatesChanges = animatesChanges
    }

    public init(
        progress: Double,
        maxBlurRadius: CGFloat = 12,
        targetScale: CGFloat = 0.96,
        maxDimOpacity: Double = 0.16,
        animatesChanges: Bool = true
    ) {
        self.progress = progress
        self.maxBlurRadius = maxBlurRadius
        self.targetScale = targetScale
        self.maxDimOpacity = maxDimOpacity
        self.animatesChanges = animatesChanges
    }

    public func body(content: Content) -> some View {
        let metrics = ProgressiveDefocusMetrics.resolve(
            progress: progress,
            maxBlurRadius: maxBlurRadius,
            targetScale: targetScale,
            maxDimOpacity: maxDimOpacity,
            reducedMotion: reduceMotion
        )
        let animation: Animation? = animatesChanges
            ? ChogumiMotion.resolved(
                progress > 0 ? ChogumiMotion.enter : ChogumiMotion.exit,
                reducedMotion: reduceMotion
            )
            : nil

        content
            .blur(radius: metrics.blurRadius, opaque: true)
            .scaleEffect(metrics.scale)
            .overlay {
                ChogumiColors.canvas
                    .opacity(metrics.dimOpacity)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }
            .animation(animation, value: progress)
    }
}

public extension View {
    /// 当浮层展开时以协调一致的散焦半径与轻度退后缩放烘托前景面板。
    func progressiveDefocus(
        _ isDefocused: Bool,
        maxBlurRadius: CGFloat = 12,
        targetScale: CGFloat = 0.96,
        maxDimOpacity: Double = 0.16,
        animatesChanges: Bool = true
    ) -> some View {
        modifier(
            ProgressiveDefocusModifier(
                isDefocused: isDefocused,
                maxBlurRadius: maxBlurRadius,
                targetScale: targetScale,
                maxDimOpacity: maxDimOpacity,
                animatesChanges: animatesChanges
            )
        )
    }

    /// 连续进度版的渐进散焦修饰器（`progress` 取值 `0...1`）。
    func progressiveDefocus(
        progress: Double,
        maxBlurRadius: CGFloat = 12,
        targetScale: CGFloat = 0.96,
        maxDimOpacity: Double = 0.16,
        animatesChanges: Bool = true
    ) -> some View {
        modifier(
            ProgressiveDefocusModifier(
                progress: progress,
                maxBlurRadius: maxBlurRadius,
                targetScale: targetScale,
                maxDimOpacity: maxDimOpacity,
                animatesChanges: animatesChanges
            )
        )
    }
}
