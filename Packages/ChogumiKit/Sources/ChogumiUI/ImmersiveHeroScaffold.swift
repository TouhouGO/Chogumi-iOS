import Foundation
import Observation
import SwiftUI

/// 全幅沉浸式头部物理视口命名坐标系：必须挂载于 `ScrollView` 外层，避免受 `adjustedContentInset.top` 偏移污染。
public enum HeroViewportSpace {
    public nonisolated static let name = "chogumi.heroViewport"
}

/// 根纵向滚动容器的滚动偏移与顶部安全内边距快照，供 `onScrollGeometryChange` 原子读取。
public nonisolated struct HeroScrollMetrics: Equatable, Sendable {
    public var offsetY: CGFloat
    public var topInset: CGFloat

    public init(offsetY: CGFloat, topInset: CGFloat) {
        self.offsetY = offsetY
        self.topInset = topInset
    }
}

/// 物理贴顶头图与氛围背板的实时几何布局：
/// 下拉期间顶边恒锁死在 `y = 0` 并同步向下延展，上滑期间以基础高度 1:1 跟随内容离开视口。
public nonisolated struct HeroPinnedArtworkLayout: Equatable, Sendable {
    public let effectiveHeight: CGFloat
    public let offsetY: CGFloat
    public let pullDown: CGFloat

    public init(effectiveHeight: CGFloat, offsetY: CGFloat, pullDown: CGFloat) {
        self.effectiveHeight = effectiveHeight
        self.offsetY = offsetY
        self.pullDown = pullDown
    }
}

/// 全幅沉浸式头部几何与动效纯数学函数集合（可跨平台独立单测）。
public enum HeroLayoutMetrics {
    public nonisolated static let defaultRestingTopInset: CGFloat = 116
    public nonisolated static let minimumHeroHeight: CGFloat = 580
    public nonisolated static let maximumHeroHeight: CGFloat = 668
    public nonisolated static let heroHeightAspectRatio: CGFloat = 1.50
    public nonisolated static let subjectCoverAspectRatio: CGFloat = 1.34
    public nonisolated static let subjectMinimumCoverHeight: CGFloat = 480
    public nonisolated static let subjectMaximumCoverHeight: CGFloat = 588
    public nonisolated static let subjectMiddleTransitionTailHeight: CGFloat = 216
    public nonisolated static let subjectLocalBleedBlurRadius: CGFloat = 40
    public nonisolated static let minimumSlotHeight: CGFloat = 320
    public nonisolated static let provisionalTopInsetThreshold: CGFloat = 90
    public nonisolated static let defaultTopBleed: CGFloat = 800
    public nonisolated static let defaultBackdropTailHeight: CGFloat = 560
    public nonisolated static let progressiveBlurTailHeight: CGFloat = 216
    public nonisolated static let progressiveBlurRadius: CGFloat = 40
    public nonisolated static let progressiveBlurOverscanScale: CGFloat = 1.16
    public nonisolated static let progressiveBlurSaturation: Double = 1.14
    public nonisolated static let scrollSinkStartRatio: CGFloat = 0.10
    public nonisolated static let scrollSinkEndRatio: CGFloat = 0.65
    public nonisolated static let scrollCanvasSinkMaxOpacity: Double = 0.96
    public nonisolated static let trackedScrollUpOverflow: CGFloat = 120
    public nonisolated static let scrollOffsetUpdateThreshold: CGFloat = 0.25

    /// 按屏幕宽计算全幅头部物理总高度：`min(max(width * 1.50, 580), 668)`。
    public nonisolated static func heroHeight(forScreenWidth width: CGFloat) -> CGFloat {
        min(max(width * heroHeightAspectRatio, minimumHeroHeight), maximumHeroHeight)
    }

    /// 作品详情页全幅竖版海报高度：`min(max(width * 1.34, 480), 588)`，最大化展示完整封面并令标题、胶囊与简介上缘稳落首屏。
    public nonisolated static func subjectCoverHeight(forScreenWidth width: CGFloat) -> CGFloat {
        min(max(width * subjectCoverAspectRatio, subjectMinimumCoverHeight), subjectMaximumCoverHeight)
    }

    /// 扣除顶部安全内边距后的布局占位高度：`max(heroHeight - restingTopInset, 320)`。
    public nonisolated static func slotHeight(heroHeight: CGFloat, restingTopInset: CGFloat) -> CGFloat {
        max(heroHeight - restingTopInset, minimumSlotHeight)
    }

    /// 静止顶栏基线更新规则：
    /// - 仅在首帧非刷新态建立基线，或在更小值 / 未刷新且当前基线仍低于 `90pt`（状态栏临时值）时修正；
    /// - 绝不吸收系统下拉刷新控件展开时新增的 `+60pt` 额外内边距。
    public nonisolated static func resolvedRestingTopInset(
        current: CGFloat?,
        observedTopInset: CGFloat,
        isRefreshing: Bool
    ) -> CGFloat? {
        guard observedTopInset > 0 else { return current }
        if let current {
            if observedTopInset < current || (current < provisionalTopInsetThreshold && !isRefreshing) {
                return observedTopInset
            }
            return current
        }
        return isRefreshing ? nil : observedTopInset
    }

    /// 当前刷新态相对于静止基线的额外顶边内边距增量：`max(0, observedTopInset - restingTopInset)`。
    public nonisolated static func refreshExtraInset(
        observedTopInset: CGFloat,
        restingTopInset: CGFloat
    ) -> CGFloat {
        max(0, observedTopInset - restingTopInset)
    }

    /// 计算物理贴顶海报与氛围背板的实时高度与垂直位移：
    /// - 静止与任意下拉 / `.refreshable` 悬停（`scrolledY <= 0`）：顶边恒锁死在 `y = 0`（`offsetY == 0`），
    ///   `effectiveHeight = heroHeight + pullDown` 无上限延展，令海报底边与下移标题、简介严格 1:1 对齐；
    /// - 上滑浏览正文与评论（`scrolledY > 0`）：保持基础高度并以 `offsetY = -scrolledY` 1:1 跟随上移。
    public nonisolated static func pinnedArtworkLayout(
        heroHeight: CGFloat,
        scrolledY: CGFloat
    ) -> HeroPinnedArtworkLayout {
        let baseHeight = heroHeight.isFinite ? max(heroHeight, 1) : 1
        guard scrolledY.isFinite else {
            return HeroPinnedArtworkLayout(effectiveHeight: baseHeight, offsetY: 0, pullDown: 0)
        }
        let pullDown = max(0, -scrolledY)
        let scrollUp = max(0, scrolledY)
        return HeroPinnedArtworkLayout(
            effectiveHeight: baseHeight + pullDown,
            offsetY: -scrollUp,
            pullDown: pullDown
        )
    }

    /// 需要保留点击、上下文菜单和缩放源的滚动层封面，用与详情背板相同的贴顶高度。
    /// 以底边为锚点等比放大，顶边抵消下拉位移，正常上滚时保持原尺寸。
    public nonisolated static func pinnedArtworkScale(context: HeroLayoutContext, viewportMinY: CGFloat) -> CGFloat {
        // 滚动层的头图有 -restingTopInset 偏移。还原物理顶边时只加静止基线，不能叠加刷新控件高度。
        let top = viewportMinY + context.restingTopInset
        let height = context.heroHeight
        guard height.isFinite, height > 0, top.isFinite, top > 0 else { return 1 }
        return pinnedArtworkLayout(heroHeight: height, scrolledY: -top).effectiveHeight / height
    }

    /// 计算上滑越过头图时画布柔光沉降进度（`0...1`）：静止与下拉期间恒为 `0`，
    /// 当 `scrolledY` 自 `heroHeight * 0.10` 推至 `heroHeight * 0.65` 时平滑递增至 `1`，引导画面落定于纯黑/暖白阅读画布。
    public nonisolated static func scrollSinkProgress(
        scrolledY: CGFloat,
        heroHeight: CGFloat
    ) -> CGFloat {
        guard scrolledY.isFinite, heroHeight.isFinite, heroHeight > 0, scrolledY > 0 else {
            return 0
        }
        let startY = heroHeight * scrollSinkStartRatio
        let endY = heroHeight * scrollSinkEndRatio
        let span = max(endY - startY, 1)
        return min(max((scrolledY - startY) / span, 0), 1)
    }

    /// 从横向滚动框的 `midX` 反算纯横滑偏移，免受外层底边居中下拉缩放影响。
    public nonisolated static func curtainHorizontalOffset(
        horizontalMidX: CGFloat,
        width: CGFloat
    ) -> CGFloat {
        let w = max(width, 1)
        return horizontalMidX - w * 0.5
    }

    /// 横向幕布揭示与纵向滚动上滑视差参数。
    public nonisolated static func curtainBackdropParameters(
        horizontalMidX: CGFloat,
        width: CGFloat,
        heroHeight: CGFloat,
        viewportMinY: CGFloat,
        extraTopInset: CGFloat = 0
    ) -> (scale: CGFloat, offsetX: CGFloat, offsetY: CGFloat) {
        let w = max(width, 1)
        let minX = curtainHorizontalOffset(horizontalMidX: horizontalMidX, width: w)
        let phase = min(max(minX / w, -1.0), 1.0)
        let curtainScale = 1.0 + (phase > 0 ? phase * 0.10 : abs(phase) * 0.03)

        let vMinY = viewportMinY + extraTopInset
        let scrollUp = max(0, -vMinY)
        let h = max(heroHeight, 1)
        let upwardParallaxY = min(scrollUp, h * 1.15) * 0.25

        return (scale: curtainScale, offsetX: -minX * 0.88, offsetY: upwardParallaxY)
    }

    /// 前景文案与主按钮的横向幕布退场与纵向滚动分层视差参数。
    public nonisolated static func curtainForegroundParameters(
        horizontalMinX: CGFloat,
        width: CGFloat,
        heroHeight: CGFloat,
        viewportMaxY: CGFloat,
        extraTopInset: CGFloat = 0
    ) -> (opacity: Double, scale: CGFloat, offsetX: CGFloat, offsetY: CGFloat) {
        let w = max(width, 1)
        let phase = min(max(horizontalMinX / w, -1.0), 1.0)
        let absPhase = min(abs(phase), 1.0)

        let vMaxY = viewportMaxY + extraTopInset
        let scrollUp = max(0, heroHeight - vMaxY)
        let pullDown = max(0, vMaxY - heroHeight)
        let verticalOffset = -min(pullDown * 0.14, 22) - min(scrollUp * 0.08, 18)
        let verticalFade = max(0.0, 1.0 - scrollUp / 280.0)

        return (
            opacity: max(0.0, 1.0 - Double(absPhase) * 1.85) * Double(verticalFade),
            scale: 1.0 - absPhase * 0.06,
            offsetX: -horizontalMinX * 0.30,
            offsetY: absPhase * 10 + verticalOffset
        )
    }
}

/// 顶栏基线与刷新态补偿状态机，集中维护 `restingTopInset` 与 `refreshExtraInset`。
public struct HeroInsetState: Equatable, Sendable {
    public var restingTopInset: CGFloat?
    public var refreshExtraInset: CGFloat

    public init(restingTopInset: CGFloat? = nil, refreshExtraInset: CGFloat = 0) {
        self.restingTopInset = restingTopInset
        self.refreshExtraInset = refreshExtraInset
    }

    /// 当前生效的静止顶栏基线（首次测量前使用 `116pt` 兜底）。
    public var effectiveRestingTopInset: CGFloat {
        restingTopInset ?? HeroLayoutMetrics.defaultRestingTopInset
    }

    /// 吸收一次滚动几何采样：严格屏蔽刷新控件 `+60pt` 噪声并同步刷新增量。
    public mutating func update(metrics: HeroScrollMetrics, isRefreshing: Bool) {
        guard metrics.topInset > 0 else { return }
        if let updated = HeroLayoutMetrics.resolvedRestingTopInset(
            current: restingTopInset,
            observedTopInset: metrics.topInset,
            isRefreshing: isRefreshing
        ) {
            restingTopInset = updated
        }
        let baseInset = effectiveRestingTopInset
        let extra = HeroLayoutMetrics.refreshExtraInset(
            observedTopInset: metrics.topInset,
            restingTopInset: baseInset
        )
        if extra == 0 {
            if refreshExtraInset != 0 {
                refreshExtraInset = 0
            }
        } else if abs(extra - refreshExtraInset) > 0.5 {
            refreshExtraInset = extra
        }
    }
}

/// 传递给 `ImmersiveHeroScrollView` 头部插槽的实时布局上下文。
public struct HeroLayoutContext: Equatable, Sendable {
    public let screenWidth: CGFloat
    public let heroHeight: CGFloat
    public let restingTopInset: CGFloat
    public let slotHeight: CGFloat
    public let refreshExtraInset: CGFloat

    public init(
        screenWidth: CGFloat,
        heroHeight: CGFloat,
        restingTopInset: CGFloat,
        slotHeight: CGFloat,
        refreshExtraInset: CGFloat
    ) {
        self.screenWidth = screenWidth
        self.heroHeight = heroHeight
        self.restingTopInset = restingTopInset
        self.slotHeight = slotHeight
        self.refreshExtraInset = refreshExtraInset
    }
}

/// 传递给 `ImmersiveHeroScrollView` 物理贴顶背景插槽的实时布局上下文。
public nonisolated struct HeroBackdropContext: Equatable, Sendable {
    public let screenWidth: CGFloat
    public let heroHeight: CGFloat
    public let effectiveHeight: CGFloat
    public let pullDown: CGFloat
    public let offsetY: CGFloat
    public let scrollSinkProgress: CGFloat

    /// 头图容器当前方向的基础可视宽高比（不含下拉弹性拉伸），供封面底缘取色严格对齐当前 `scaledToFill` 裁切窗口。
    public var visibleAspectRatio: Double {
        Double(max(1, screenWidth) / max(1, heroHeight))
    }

    public init(
        screenWidth: CGFloat,
        heroHeight: CGFloat,
        effectiveHeight: CGFloat,
        pullDown: CGFloat,
        offsetY: CGFloat,
        scrollSinkProgress: CGFloat = 0
    ) {
        self.screenWidth = screenWidth
        self.heroHeight = heroHeight
        self.effectiveHeight = effectiveHeight
        self.pullDown = pullDown
        self.offsetY = offsetY
        self.scrollSinkProgress = scrollSinkProgress
    }
}

/// 横向分页裁切形状：严切左右与底边以维持幕布揭示分界线，向上保留 `topBleed` 出血余量支持下拉弹性放大贴死顶边。
public nonisolated struct HorizontalPageClipShape: Shape {
    public var topBleed: CGFloat

    public init(topBleed: CGFloat = HeroLayoutMetrics.defaultTopBleed) {
        self.topBleed = topBleed
    }

    public func path(in rect: CGRect) -> Path {
        Path(CGRect(
            x: rect.minX,
            y: rect.minY - topBleed,
            width: rect.width,
            height: rect.height + topBleed
        ))
    }
}

/// 全幅沉浸头图 C2 连续羽化与背景浸染曲线生成器（纯数学函数，跨平台独立单测）：
/// - `smootherstep` 为 Ken Perlin 五次多项式 $6t^5 - 15t^4 + 10t^3$，端点一阶与二阶导数均为 0，消除马赫带折线；
/// - `featheredEase` 在保持完全 $C^2$ 零曲率端点的前提下，将中段峰值斜率由 `1.875` 柔化至 `1.50`，
///   让封面羽化与背板浸染全程匀净舒展、无中段陡降与底缘水平接缝。
public enum HeroDissolveCurve {
    public nonisolated struct CurveStop: Sendable, Equatable {
        public let location: Double
        public let opacity: Double

        public init(location: Double, opacity: Double) {
            self.location = min(max(location, 0), 1)
            self.opacity = min(max(opacity, 0), 1)
        }
    }

    public nonisolated struct ColoredCurveStop: Sendable, Equatable {
        public let location: Double
        public let rgb: AmbientRGB
        public let opacity: Double

        public init(location: Double, rgb: AmbientRGB, opacity: Double) {
            self.location = min(max(location, 0), 1)
            self.rgb = rgb
            self.opacity = min(max(opacity, 0), 1)
        }
    }

    /// Ken Perlin 五次 C2 连续平滑阶跃函数：$6t^5 - 15t^4 + 10t^3$。
    public nonisolated static func smootherstep(_ t: Double) -> Double {
        let x = min(max(t, 0), 1)
        return x * x * x * (x * (x * 6.0 - 15.0) + 10.0)
    }

    /// 低中段斜率 C2 连续光学羽化曲线：$S(t) - 12 t^3(1-t)^3(2t-1)$，
    /// 保持 $f(0)=0, f(1)=1, f'(0)=f'(1)=f''(0)=f''(1)=0$ 且中段最大斜率严格收敛至 `1.50`。
    public nonisolated static func featheredEase(_ t: Double) -> Double {
        let x = min(max(t, 0), 1)
        let s = smootherstep(x)
        let oneMinus = 1.0 - x
        let x3 = x * x * x
        let o3 = oneMinus * oneMinus * oneMinus
        return min(max(s - 12.0 * x3 * o3 * (2.0 * x - 1.0), 0), 1)
    }

    /// 生成从 `peakOpacity` 平滑羽化至 `0` 的多段 C2 停靠点序列。
    public nonisolated static func fadeOutStops(
        from start: Double,
        to end: Double,
        peakOpacity: Double = 1.0,
        steps: Int = 16,
        tailExponent: Double = 1.0
    ) -> [CurveStop] {
        let s = min(max(start, 0), 1)
        let e = min(max(end, s), 1)
        let peak = min(max(peakOpacity, 0), 1)
        let exp = max(tailExponent, 1.0)
        let count = max(steps, 2)

        var stops: [CurveStop] = []
        if s > 0.0001 {
            stops.append(CurveStop(location: 0.0, opacity: peak))
        }
        let span = e - s
        for i in 0..<count {
            let u = Double(i) / Double(count - 1)
            let loc = s + span * u
            let remaining = max(0.0, 1.0 - featheredEase(u))
            let opacity = (i == count - 1) ? 0.0 : peak * pow(remaining, exp)
            stops.append(CurveStop(location: loc, opacity: opacity))
        }
        if e < 0.9999 {
            stops.append(CurveStop(location: 1.0, opacity: 0.0))
        }
        return stops
    }

    /// 生成两端归零、中段平滑承接的钟形 C2 停靠点序列（适用于渐进模糊延续层与封面强调色浸染幕布）。
    public nonisolated static func bellStops(
        fadeInStart: Double,
        plateauStart: Double,
        plateauEnd: Double,
        fadeOutEnd: Double,
        peakOpacity: Double = 1.0,
        fadeInSteps: Int = 10,
        fadeOutSteps: Int = 14,
        tailExponent: Double = 1.25
    ) -> [CurveStop] {
        let a = min(max(fadeInStart, 0), 1)
        let b = min(max(plateauStart, a), 1)
        let c = min(max(plateauEnd, b), 1)
        let d = min(max(fadeOutEnd, c), 1)
        let peak = min(max(peakOpacity, 0), 1)
        let exp = max(tailExponent, 1.0)
        let inCount = max(fadeInSteps, 2)
        let outCount = max(fadeOutSteps, 2)

        var stops: [CurveStop] = []
        if a > 0.0001 {
            stops.append(CurveStop(location: 0.0, opacity: 0.0))
        }
        for i in 0..<inCount {
            let u = Double(i) / Double(inCount - 1)
            let loc = a + (b - a) * u
            let opacity = peak * featheredEase(u)
            stops.append(CurveStop(location: loc, opacity: opacity))
        }
        if c > b + 0.0001 {
            stops.append(CurveStop(location: c, opacity: peak))
        }
        for i in 1..<outCount {
            let u = Double(i) / Double(outCount - 1)
            let loc = c + (d - c) * u
            let remaining = max(0.0, 1.0 - featheredEase(u))
            let opacity = (i == outCount - 1) ? 0.0 : peak * pow(remaining, exp)
            stops.append(CurveStop(location: loc, opacity: opacity))
        }
        if d < 0.9999 {
            stops.append(CurveStop(location: 1.0, opacity: 0.0))
        }
        return stops
    }

    /// 生成全幅背板纵向浸染与长尾归零停靠点：
    /// 上半区承接封面强调色 `backing -> wash`，标题与简介区保持饱满可读的强调色浸染，
    /// 下方经 16 阶 C2 曲线平滑衰减至 `sharedTint` 并于底框之前彻底归零入画布，消除水平接缝。
    public nonisolated static func backdropColumnStops(
        backing: AmbientRGB,
        wash: AmbientRGB,
        sharedWash: AmbientRGB,
        sharedTint: AmbientRGB,
        seamLocation: Double,
        tailSteps: Int = 16
    ) -> [ColoredCurveStop] {
        let seam = min(max(seamLocation, 0.10), 0.90)
        let tailSpan = max(0.0, 1.0 - seam)
        let midWash = AmbientRGB.lerp(wash, sharedWash, t: 0.45)
        let tailStart = seam * 0.90
        let tailEnd = min(0.95, seam + tailSpan * 0.78)
        let count = max(tailSteps, 6)

        var stops: [ColoredCurveStop] = [
            ColoredCurveStop(location: 0.00, rgb: backing, opacity: 1.0),
            ColoredCurveStop(location: seam * 0.42, rgb: backing, opacity: 1.0),
            ColoredCurveStop(location: seam * 0.72, rgb: wash, opacity: 1.0),
            ColoredCurveStop(location: tailStart, rgb: midWash, opacity: 0.98),
        ]

        for step in 1...count {
            let u = Double(step) / Double(count)
            let eased = featheredEase(u)
            let loc = tailStart + (tailEnd - tailStart) * u
            let colorT = min(1.0, eased * 1.15)
            let rgb = AmbientRGB.lerp(midWash, sharedTint, t: colorT)
            let remaining = max(0.0, 1.0 - eased)
            let opacity = (step == count) ? 0.0 : 0.98 * pow(remaining, 1.35)
            stops.append(ColoredCurveStop(location: loc, rgb: rgb, opacity: opacity))
        }

        if tailEnd < 0.9999 {
            stops.append(ColoredCurveStop(location: 1.00, rgb: sharedTint, opacity: 0.0))
        }
        return stops
    }

    public static func gradientStops(color: Color, stops: [CurveStop]) -> [Gradient.Stop] {
        stops.map { stop in
            Gradient.Stop(
                color: color.opacity(stop.opacity <= 0.0001 ? 0 : stop.opacity),
                location: stop.location
            )
        }
    }

    public static func gradientStops(from stops: [ColoredCurveStop]) -> [Gradient.Stop] {
        stops.map { stop in
            Gradient.Stop(
                color: stop.rgb.color.opacity(stop.opacity <= 0.0001 ? 0 : stop.opacity),
                location: stop.location
            )
        }
    }
}

/// 封面清晰原图底缘羽化遮罩：`0.00...0.82` 保持 100% 锐利零遮挡，仅最底缘 `0.82...1.00` 经 16 阶 C2 光学曲线平滑羽化入底缘三区过渡带。
public struct HeroSharpArtworkDissolveMask: View {
    public nonisolated static let dissolveStartLocation: Double = 0.82
    public nonisolated static let dissolveEndLocation: Double = 1.00
    public nonisolated static let dissolveStepCount: Int = 16

    public nonisolated static var curveStops: [HeroDissolveCurve.CurveStop] {
        HeroDissolveCurve.fadeOutStops(
            from: dissolveStartLocation,
            to: dissolveEndLocation,
            peakOpacity: 1.0,
            steps: dissolveStepCount,
            tailExponent: 1.0
        )
    }

    public init() {}

    public var body: some View {
        LinearGradient(
            stops: HeroDissolveCurve.gradientStops(color: .black, stops: Self.curveStops),
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

/// 底缘局部原色柔化延展遮罩：挂载于已校准三区色桥之下，仅以克制柔和的局部纹理承接封面底缘，
/// 并随 C2 曲线先于色桥归零入整页沉浸画布，绝不击穿标题/元信息/简介的 WCAG 可读性对比度。
public struct HeroBlurredContinuationMask: View {
    public nonisolated static var curveStops: [HeroDissolveCurve.CurveStop] {
        HeroDissolveCurve.bellStops(
            fadeInStart: 0.00,
            plateauStart: 0.16,
            plateauEnd: 0.42,
            fadeOutEnd: 0.88,
            peakOpacity: 0.52,
            fadeInSteps: 8,
            fadeOutSteps: 14,
            tailExponent: 1.25
        )
    }

    public init() {}

    public var body: some View {
        LinearGradient(
            stops: HeroDissolveCurve.gradientStops(color: .black, stops: Self.curveStops),
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

/// 底缘左 / 中 / 右三区水平色桥纵向 C2 溶出遮罩：自封面底缘 82% 起承接各水平分区的局部底缘色，
/// 置于柔化延续层之上覆盖标题、评分与资料胶囊及简介上半段，于简介中部彻底归零无缝交棒整页 `subjectPageBackgroundColor`。
public struct HeroBottomBridgeMask: View {
    public nonisolated static var curveStops: [HeroDissolveCurve.CurveStop] {
        HeroDissolveCurve.bellStops(
            fadeInStart: 0.00,
            plateauStart: 0.16,
            plateauEnd: 0.56,
            fadeOutEnd: 0.98,
            peakOpacity: 0.94,
            fadeInSteps: 8,
            fadeOutSteps: 14,
            tailExponent: 1.30
        )
    }

    public init() {}

    public var body: some View {
        LinearGradient(
            stops: HeroDissolveCurve.gradientStops(color: .black, stops: Self.curveStops),
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

/// 方案 C 底缘三区色彩无缝溶出沉浸头图背板：
/// - 顶层清晰原图 `0.00...0.82` 100% 锐利零遮挡，严禁在中段叠加任何雾幕，仅底缘 `0.82...1.00` 经 16 阶 C2 曲线平滑羽化；
/// - 最底层为经 `pageBackground` 亮度校准衰减的 `40pt` 底缘柔化延续纹理，中层叠放已做 WCAG 亮度限幅的左 / 中 / 右三区水平色桥，
///   向下延展约 `216pt` 覆盖标题、评分/资料胶囊与简介上半段并在简介中部平滑 C2 归零入整页 `subjectPageBackgroundColor`，
///   确保极端纯白/高亮封面在深色模式下、以及中暗封面在浅色模式下均严守文本对比度。
public struct HeroProgressiveBlurArtworkBackdrop<SharpArtwork: View, BlurredArtwork: View>: View {
    public let backdropContext: HeroBackdropContext
    public let ambientPalette: CoverAmbientPalette
    public let tailHeight: CGFloat
    public let systemColorScheme: ColorScheme?
    private let sharpArtwork: SharpArtwork
    private let blurredArtwork: BlurredArtwork

    @Environment(\.colorScheme) private var environmentColorScheme

    public init(
        backdropContext: HeroBackdropContext,
        ambientPalette: CoverAmbientPalette,
        tailHeight: CGFloat = HeroLayoutMetrics.subjectMiddleTransitionTailHeight,
        systemColorScheme: ColorScheme? = nil,
        @ViewBuilder sharpArtwork: () -> SharpArtwork,
        @ViewBuilder blurredArtwork: () -> BlurredArtwork
    ) {
        self.backdropContext = backdropContext
        self.ambientPalette = ambientPalette
        self.tailHeight = tailHeight
        self.systemColorScheme = systemColorScheme
        self.sharpArtwork = sharpArtwork()
        self.blurredArtwork = blurredArtwork()
    }

    public var body: some View {
        let width = max(1, backdropContext.screenWidth)
        let effectiveHeight = max(1, backdropContext.effectiveHeight)
        let resolvedTail = max(0, tailHeight)
        let totalHeight = effectiveHeight + resolvedTail
        let resolvedScheme = systemColorScheme ?? environmentColorScheme
        let effectiveDark = ambientPalette.subjectEffectiveColorScheme(for: resolvedScheme) == .dark
        let pageBackground = ambientPalette.subjectPageBackgroundColor(for: resolvedScheme)
        let bridge = ambientPalette.subjectBottomBridgeColors(for: resolvedScheme)
        let blurredAttenuationOpacity = effectiveDark ? 0.84 : 0.74

        let bridgeStartY = effectiveHeight * 0.78
        let bridgeHeight = max(1, totalHeight - bridgeStartY)
        let bleedStartY = effectiveHeight * 0.76
        let bleedHeight = max(1, effectiveHeight - bleedStartY + resolvedTail * 0.94)

        ZStack(alignment: .top) {
            blurredArtwork
                .frame(width: width, height: bleedHeight, alignment: .bottom)
                .background(pageBackground)
                .scaleEffect(HeroLayoutMetrics.progressiveBlurOverscanScale, anchor: .top)
                .saturation(HeroLayoutMetrics.progressiveBlurSaturation)
                .blur(radius: HeroLayoutMetrics.subjectLocalBleedBlurRadius, opaque: true)
                .overlay(pageBackground.opacity(blurredAttenuationOpacity))
                .frame(width: width, height: bleedHeight)
                .clipped()
                .mask {
                    HeroBlurredContinuationMask()
                }
                .offset(y: bleedStartY)

            LinearGradient(
                colors: [bridge.leading, bridge.center, bridge.trailing],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(width: width, height: bridgeHeight)
            .mask {
                HeroBottomBridgeMask()
            }
            .offset(y: bridgeStartY)

            sharpArtwork
                .frame(width: width, height: effectiveHeight)
                .clipped()
                .mask {
                    HeroSharpArtworkDissolveMask()
                }
        }
        .frame(width: width, height: totalHeight, alignment: .top)
        .allowsHitTesting(false)
    }
}

public extension HeroProgressiveBlurArtworkBackdrop where BlurredArtwork == SharpArtwork {
    init(
        backdropContext: HeroBackdropContext,
        ambientPalette: CoverAmbientPalette,
        tailHeight: CGFloat = HeroLayoutMetrics.subjectMiddleTransitionTailHeight,
        systemColorScheme: ColorScheme? = nil,
        @ViewBuilder artwork: () -> SharpArtwork
    ) {
        let built = artwork()
        self.init(
            backdropContext: backdropContext,
            ambientPalette: ambientPalette,
            tailHeight: tailHeight,
            systemColorScheme: systemColorScheme,
            sharpArtwork: { built },
            blurredArtwork: { built }
        )
    }
}

/// 横滑幕布切换时的双色氛围过渡状态：静止态左右同色，中间态携带退场页、进场页与混合过渡调色板。
public struct HeroBackdropTransitionState: Sendable, Equatable {
    public let leadingPalette: CoverAmbientPalette
    public let trailingPalette: CoverAmbientPalette
    public let blendedPalette: CoverAmbientPalette
    public let fraction: Double

    public init(
        leadingPalette: CoverAmbientPalette,
        trailingPalette: CoverAmbientPalette,
        fraction: Double
    ) {
        let clamped = min(max(fraction, 0), 1)
        self.leadingPalette = leadingPalette
        self.trailingPalette = trailingPalette
        self.fraction = clamped
        self.blendedPalette = CoverAmbientPalette.interpolate(
            from: leadingPalette,
            to: trailingPalette,
            t: clamped
        )
    }

    public static func single(_ palette: CoverAmbientPalette) -> HeroBackdropTransitionState {
        HeroBackdropTransitionState(leadingPalette: palette, trailingPalette: palette, fraction: 0)
    }

    /// 根据横向分页连续进度解析当前左右调色板与接缝比例。
    public static func resolved(
        palettes: [CoverAmbientPalette],
        progress: CGFloat
    ) -> HeroBackdropTransitionState {
        guard !palettes.isEmpty else {
            return .single(.fallback)
        }
        let maxIndex = Double(palettes.count - 1)
        let clamped = min(max(Double(progress), 0), maxIndex)
        let lower = Int(floor(clamped))
        let upper = min(lower + 1, palettes.count - 1)
        let fraction = lower == upper ? 0.0 : (clamped - Double(lower))
        return HeroBackdropTransitionState(
            leadingPalette: palettes[lower],
            trailingPalette: palettes[upper],
            fraction: fraction
        )
    }
}

/// 双色接缝感知的沉浸式氛围底层画布：横滑时沿 `seamX = 1 - fraction` 左右融合两页调色板并统一收拢至页面画布色。
public struct ImmersiveHeroBackdrop: View {
    public let state: HeroBackdropTransitionState
    public let heroHeight: CGFloat
    public let topOffset: CGFloat
    public let tailHeight: CGFloat
    public let topBleed: CGFloat
    public let canvasColor: Color?

    @Environment(\.colorScheme) private var colorScheme

    public init(
        state: HeroBackdropTransitionState,
        heroHeight: CGFloat,
        topOffset: CGFloat = 0,
        tailHeight: CGFloat = HeroLayoutMetrics.defaultBackdropTailHeight,
        topBleed: CGFloat = HeroLayoutMetrics.defaultTopBleed,
        canvasColor: Color? = nil
    ) {
        self.state = state
        self.heroHeight = heroHeight
        self.topOffset = topOffset
        self.tailHeight = tailHeight
        self.topBleed = topBleed
        self.canvasColor = canvasColor
    }

    public var body: some View {
        let totalHeight = heroHeight + tailHeight
        let seamLoc = heroHeight / max(totalHeight, 1)
        let bleedHeight = topBleed + 2
        let isSplit = state.fraction > 0.001
            && state.fraction < 0.999
            && state.leadingPalette != state.trailingPalette

        ZStack(alignment: .top) {
            horizontalSplitComposite(isSplit: isSplit) { sidePalette in
                verticalColumnGradient(
                    sidePalette: sidePalette,
                    sharedPalette: state.blendedPalette,
                    seamLoc: seamLoc
                )
            }
        }
        .overlay(alignment: .top) {
            horizontalSplitComposite(isSplit: isSplit) { sidePalette in
                sidePalette.heroAccentBacking(for: colorScheme)
            }
            .frame(maxWidth: .infinity)
            .frame(height: bleedHeight)
            .offset(y: -topBleed)
            .visualEffect { content, proxy in
                let pullDown = max(0, proxy.frame(in: .global).minY)
                let scaleY = (bleedHeight + pullDown) / max(bleedHeight, 1)
                return content.scaleEffect(x: 1, y: scaleY, anchor: .bottom)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: totalHeight)
        .offset(y: topOffset)
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func horizontalSplitComposite<Content: View>(
        isSplit: Bool,
        @ViewBuilder layer: (CoverAmbientPalette) -> Content
    ) -> some View {
        if isSplit {
            let maskStops = Self.horizontalSeamStops(fraction: state.fraction)

            layer(state.leadingPalette)
                .overlay {
                    layer(state.trailingPalette)
                        .mask {
                            LinearGradient(
                                stops: maskStops,
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        }
                }
        } else {
            layer(state.blendedPalette)
        }
    }

    private func verticalColumnGradient(
        sidePalette: CoverAmbientPalette,
        sharedPalette: CoverAmbientPalette,
        seamLoc: CGFloat
    ) -> some View {
        let stops = HeroDissolveCurve.backdropColumnStops(
            backing: sidePalette.heroAccentBackingRGB(for: colorScheme),
            wash: sidePalette.heroAccentWashRGB(for: colorScheme),
            sharedWash: sharedPalette.heroAccentWashRGB(for: colorScheme),
            sharedTint: sharedPalette.heroBackdropTintRGB(for: colorScheme),
            seamLocation: Double(seamLoc)
        )

        return ZStack {
            if let canvasColor {
                canvasColor
            }

            LinearGradient(
                stops: HeroDissolveCurve.gradientStops(from: stops),
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }

    private static func horizontalSeamStops(fraction: Double) -> [Gradient.Stop] {
        let seamX = 1.0 - fraction
        let halfBand = max(0.002, 0.28 * pow(sin(.pi * fraction), 0.62))
        let startX = max(0.0, seamX - halfBand)
        let endX = min(1.0, seamX + halfBand)

        func rightWeight(at x: Double) -> Double {
            let rawT = min(max((x - (seamX - halfBand)) / (2.0 * halfBand), 0.0), 1.0)
            return HeroDissolveCurve.smootherstep(rawT)
        }

        var stops: [Gradient.Stop] = []
        if startX > 0.001 {
            stops.append(.init(color: .black.opacity(rightWeight(at: 0.0)), location: 0.0))
        }
        let sampleCount = 12
        for step in 0...sampleCount {
            let loc = startX + (endX - startX) * (Double(step) / Double(sampleCount))
            stops.append(.init(color: .black.opacity(rightWeight(at: loc)), location: loc))
        }
        if endX < 0.999 {
            stops.append(.init(color: .black.opacity(rightWeight(at: 1.0)), location: 1.0))
        }
        return stops
    }
}

/// 轮播翻页幕布接缝层：在中上部提供克制景深与 0.5pt 展开光边，进入底部溶底区前平滑羽化归零。
public struct HeroCurtainSeamOverlay: View {
    public let slideIndex: Int
    public let scrollProgress: CGFloat

    @Environment(\.colorScheme) private var colorScheme

    public init(slideIndex: Int, scrollProgress: CGFloat) {
        self.slideIndex = slideIndex
        self.scrollProgress = scrollProgress
    }

    public var body: some View {
        let relative = CGFloat(slideIndex) - scrollProgress
        let isDark = colorScheme == .dark

        ZStack(alignment: .leading) {
            if relative < -0.005 && relative > -1.0 {
                Color.black.opacity(min(abs(relative), 1.0) * (isDark ? 0.08 : 0.035))
            } else if relative > 0.005 && relative < 1.0 {
                let arc = sin(min(relative, 1.0) * .pi)
                LinearGradient(
                    colors: [
                        Color.black.opacity(arc * (isDark ? 0.16 : 0.07)),
                        .clear
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(width: 28)

                Color.white.opacity(arc * (isDark ? 0.16 : 0.26))
                    .frame(width: 0.5)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .mask {
            LinearGradient(
                stops: [
                    .init(color: .black, location: 0.00),
                    .init(color: .black, location: 0.40),
                    .init(color: .black.opacity(0.56), location: 0.52),
                    .init(color: .black.opacity(0.16), location: 0.61),
                    .init(color: .clear, location: 0.68),
                    .init(color: .clear, location: 1.00)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .allowsHitTesting(false)
    }
}

public extension View {
    /// 轮播底图横向幕布与上滑视差原生 SwiftUI 视效（120Hz 渲染管线直读滚动几何）。
    func heroCurtainBackdropEffect(heroHeight: CGFloat, extraTopInset: CGFloat = 0) -> some View {
        visualEffect { content, proxy in
            let hFrame = proxy.frame(in: .scrollView(axis: .horizontal))
            let vMinY = proxy.frame(in: .named(HeroViewportSpace.name)).minY
            let params = HeroLayoutMetrics.curtainBackdropParameters(
                horizontalMidX: hFrame.midX,
                width: proxy.size.width,
                heroHeight: heroHeight,
                viewportMinY: vMinY,
                extraTopInset: extraTopInset
            )
            return content
                .scaleEffect(params.scale, anchor: .top)
                .offset(x: params.offsetX, y: params.offsetY)
        }
    }

    /// 轮播前景文案与按钮原生 SwiftUI 视效：横向幕布退场位错叠加纵向分层视差。
    func heroCurtainForegroundEffect(heroHeight: CGFloat, extraTopInset: CGFloat = 0) -> some View {
        visualEffect { content, proxy in
            let minX = proxy.frame(in: .scrollView(axis: .horizontal)).minX
            let vMaxY = proxy.frame(in: .named(HeroViewportSpace.name)).maxY
            let params = HeroLayoutMetrics.curtainForegroundParameters(
                horizontalMinX: minX,
                width: proxy.size.width,
                heroHeight: heroHeight,
                viewportMaxY: vMaxY,
                extraTopInset: extraTopInset
            )
            return content
                .opacity(params.opacity)
                .scaleEffect(params.scale)
                .offset(x: params.offsetX, y: params.offsetY)
        }
    }

    /// 轮播分页指示点纵向渐隐视效：上滑靠近状态栏时平滑淡出。
    func heroPaginationDotsScrollFade() -> some View {
        visualEffect { content, proxy in
            let minY = proxy.frame(in: .scrollView(axis: .vertical)).minY
            let fade = min(max((minY - 12.0) / 72.0, 0.0), 1.0)
            return content.opacity(fade)
        }
    }
}

@Observable
@MainActor
private final class HeroScrollOffsetModel {
    var scrolledY: CGFloat = 0
}

private struct HeroPinnedBackdropHost<HeroBackdrop: View>: View {
    let scrollOffset: HeroScrollOffsetModel
    let screenWidth: CGFloat
    let heroHeight: CGFloat
    let backdropState: HeroBackdropTransitionState?
    let canvasColor: Color
    let heroBackdrop: (HeroBackdropContext) -> HeroBackdrop

    var body: some View {
        let scrolledY = scrollOffset.scrolledY
        let layout = HeroLayoutMetrics.pinnedArtworkLayout(
            heroHeight: heroHeight,
            scrolledY: scrolledY
        )
        let sinkProgress = HeroLayoutMetrics.scrollSinkProgress(
            scrolledY: scrolledY,
            heroHeight: heroHeight
        )
        let backdropContext = HeroBackdropContext(
            screenWidth: screenWidth,
            heroHeight: heroHeight,
            effectiveHeight: layout.effectiveHeight,
            pullDown: layout.pullDown,
            offsetY: layout.offsetY,
            scrollSinkProgress: sinkProgress
        )

        Color.clear
            .overlay(alignment: .top) {
                ZStack(alignment: .top) {
                    if let backdropState {
                        ImmersiveHeroBackdrop(
                            state: backdropState,
                            heroHeight: layout.effectiveHeight,
                            topOffset: 0,
                            canvasColor: nil
                        )
                        .offset(y: layout.offsetY)
                    }

                    heroBackdrop(backdropContext)
                        .frame(width: screenWidth, height: layout.effectiveHeight, alignment: .top)
                        .offset(y: layout.offsetY)
                }
            }
            .overlay {
                canvasColor
                    .opacity(HeroDissolveCurve.smootherstep(Double(sinkProgress)) * HeroLayoutMetrics.scrollCanvasSinkMaxOpacity)
            }
            .clipped()
            .ignoresSafeArea(edges: [.top, .bottom])
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// 复用全幅沉浸式滚动容器：
/// - 外层挂载 `HeroViewportSpace.name` 物理视口坐标系，避免安全内边距漂移；
/// - 内置 `HeroInsetState` 原子追踪静止顶栏基线与刷新态 `+60pt` 补偿；
/// - 通过隔离的 `HeroScrollOffsetModel` 仅驱动 `ScrollView` 外层贴顶的 `HeroPinnedBackdropHost`，
///   保证 120Hz 滚动与大跨度下拉期间顶边恒锁死在 `y = 0` 且不触发正文 `bodyContent` 重建；
/// - iOS 26 原生启用 `.scrollEdgeEffectStyle(.soft, for: .top)` 并关闭底边模糊遮罩（`.scrollEdgeEffectHidden(true, for: .bottom)`），按需接入 `.refreshable`、`ImmersiveHeroBackdrop` 与全页氛围余晖底色。
public struct ImmersiveHeroScrollView<HeroBackdrop: View, Hero: View, BodyContent: View, ScrollPositionModifier: ViewModifier>: View {
    private let backdropState: HeroBackdropTransitionState?
    private let canvasColor: Color?
    private let usesUniformFullPageCanvas: Bool
    private let sectionSpacing: CGFloat
    private let heroHeightProvider: ((CGFloat) -> CGFloat)?
    private let onRefresh: (@Sendable () async -> Void)?
    private let scrollPosition: ScrollPositionModifier
    private let heroBackdrop: (HeroBackdropContext) -> HeroBackdrop
    private let hero: (HeroLayoutContext) -> Hero
    private let bodyContent: () -> BodyContent

    @Environment(\.colorScheme) private var colorScheme
    @State private var screenWidth: CGFloat = 393
    @State private var insetState = HeroInsetState()
    @State private var scrollOffset = HeroScrollOffsetModel()
    @State private var isRefreshing = false

    public init(
        backdropState: HeroBackdropTransitionState? = nil,
        canvasColor: Color? = nil,
        usesUniformFullPageCanvas: Bool = false,
        sectionSpacing: CGFloat = ChogumiSpacing.lg,
        heroHeightProvider: ((CGFloat) -> CGFloat)? = nil,
        onRefresh: (@Sendable () async -> Void)? = nil,
        scrollPosition: ScrollPositionModifier = EmptyModifier(),
        @ViewBuilder heroBackdrop: @escaping (HeroBackdropContext) -> HeroBackdrop,
        @ViewBuilder hero: @escaping (HeroLayoutContext) -> Hero,
        @ViewBuilder body: @escaping () -> BodyContent
    ) {
        self.backdropState = backdropState
        self.canvasColor = canvasColor
        self.usesUniformFullPageCanvas = usesUniformFullPageCanvas
        self.sectionSpacing = sectionSpacing
        self.heroHeightProvider = heroHeightProvider
        self.onRefresh = onRefresh
        self.scrollPosition = scrollPosition
        self.heroBackdrop = heroBackdrop
        self.hero = hero
        self.bodyContent = body
    }

    public var body: some View {
        let heroHeight = heroHeightProvider?(screenWidth)
            ?? HeroLayoutMetrics.heroHeight(forScreenWidth: screenWidth)
        let topInset = insetState.effectiveRestingTopInset
        let slotHeight = HeroLayoutMetrics.slotHeight(heroHeight: heroHeight, restingTopInset: topInset)
        let context = HeroLayoutContext(
            screenWidth: screenWidth,
            heroHeight: heroHeight,
            restingTopInset: topInset,
            slotHeight: slotHeight,
            refreshExtraInset: insetState.refreshExtraInset
        )
        let resolvedCanvas = canvasColor ?? HeroPlatformColors.defaultCanvas

        ZStack(alignment: .top) {
            HeroPinnedBackdropHost(
                scrollOffset: scrollOffset,
                screenWidth: screenWidth,
                heroHeight: heroHeight,
                backdropState: backdropState,
                canvasColor: resolvedCanvas,
                heroBackdrop: heroBackdrop
            )

            scrollContainer(context: context)
        }
        .background {
            ambientBaseCanvas(resolvedCanvas: resolvedCanvas)
        }
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { _, width in
            if width > 0 {
                screenWidth = width
            }
        }
        .coordinateSpace(name: HeroViewportSpace.name)
    }

    @ViewBuilder
    private func ambientBaseCanvas(resolvedCanvas: Color) -> some View {
        ZStack(alignment: .top) {
            resolvedCanvas

            if !usesUniformFullPageCanvas {
                if colorScheme == .dark {
                    ChogumiDarkAmbientHaloOverlay()
                } else if let backdropState {
                    let tint = backdropState.blendedPalette.heroBackdropTint(for: colorScheme)
                    let stops = HeroDissolveCurve.fadeOutStops(
                        from: 0.00,
                        to: 0.46,
                        peakOpacity: 0.22,
                        steps: 12,
                        tailExponent: 1.25
                    )
                    LinearGradient(
                        stops: HeroDissolveCurve.gradientStops(color: tint, stops: stops),
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func scrollContainer(context: HeroLayoutContext) -> some View {
        let baseScroll = ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: sectionSpacing) {
                Color.clear
                    .frame(height: context.slotHeight, alignment: .top)
                    .overlay(alignment: .top) {
                        hero(context)
                            .frame(height: context.heroHeight)
                            .offset(y: -context.restingTopInset)
                    }

                bodyContent()
            }
        }
        .scrollIndicators(.hidden)
        .onScrollGeometryChange(for: HeroScrollMetrics.self) { geo in
            HeroScrollMetrics(offsetY: geo.contentOffset.y, topInset: geo.contentInsets.top)
        } action: { _, metrics in
            insetState.update(metrics: metrics, isRefreshing: isRefreshing)
            let restingTopInset = insetState.restingTopInset
                ?? (metrics.topInset > 0 ? HeroLayoutMetrics.defaultRestingTopInset : 0)
            let rawScrolledY = metrics.offsetY + restingTopInset
            let maxTrackedScrollUp = context.heroHeight
                + HeroLayoutMetrics.defaultBackdropTailHeight
                + HeroLayoutMetrics.trackedScrollUpOverflow
            let clamped = rawScrolledY.isFinite ? min(rawScrolledY, maxTrackedScrollUp) : 0
            if clamped == 0 {
                if scrollOffset.scrolledY != 0 {
                    scrollOffset.scrolledY = 0
                }
            } else if abs(clamped - scrollOffset.scrolledY) > HeroLayoutMetrics.scrollOffsetUpdateThreshold {
                scrollOffset.scrolledY = clamped
            }
        }

        let positionedScroll = baseScroll.modifier(scrollPosition)
        #if os(iOS)
        let styledScroll = positionedScroll
            .scrollEdgeEffectStyle(.soft, for: .top)
            .scrollEdgeEffectHidden(true, for: .bottom)
        #else
        let styledScroll = positionedScroll
        #endif

        if let onRefresh {
            styledScroll.refreshable {
                isRefreshing = true
                defer { isRefreshing = false }
                await onRefresh()
            }
        } else {
            styledScroll
        }
    }
}

public extension ImmersiveHeroScrollView where HeroBackdrop == EmptyView {
    init(
        backdropState: HeroBackdropTransitionState? = nil,
        canvasColor: Color? = nil,
        usesUniformFullPageCanvas: Bool = false,
        sectionSpacing: CGFloat = ChogumiSpacing.lg,
        heroHeightProvider: ((CGFloat) -> CGFloat)? = nil,
        onRefresh: (@Sendable () async -> Void)? = nil,
        scrollPosition: ScrollPositionModifier = EmptyModifier(),
        @ViewBuilder hero: @escaping (HeroLayoutContext) -> Hero,
        @ViewBuilder body: @escaping () -> BodyContent
    ) {
        self.init(
            backdropState: backdropState,
            canvasColor: canvasColor,
            usesUniformFullPageCanvas: usesUniformFullPageCanvas,
            sectionSpacing: sectionSpacing,
            heroHeightProvider: heroHeightProvider,
            onRefresh: onRefresh,
            scrollPosition: scrollPosition,
            heroBackdrop: { _ in EmptyView() },
            hero: hero,
            body: body
        )
    }
}

private enum HeroPlatformColors {
    static var defaultCanvas: Color {
        ChogumiColors.canvas
    }
}
