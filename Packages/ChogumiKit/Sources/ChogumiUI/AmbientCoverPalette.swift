import ChogumiModel
import CoreGraphics
import Foundation
import Observation
import SwiftUI
import Synchronization

/// 沉浸式封面氛围线性 RGB 色值（纯值类型，跨 iOS 与 macOS 无平台色彩桥接依赖）。
public struct AmbientRGB: Sendable, Equatable, Hashable {
    public let r: Double
    public let g: Double
    public let b: Double

    public init(r: Double, g: Double, b: Double) {
        self.r = min(max(r, 0), 1)
        self.g = min(max(g, 0), 1)
        self.b = min(max(b, 0), 1)
    }

    public var color: Color {
        Color(red: r, green: g, blue: b)
    }

    /// WCAG 2.1 sRGB 相对亮度（`[0, 1]`）。
    public var relativeLuminance: Double {
        func linearize(_ channel: Double) -> Double {
            channel <= 0.04045
                ? (channel / 12.92)
                : pow((channel + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linearize(r) + 0.7152 * linearize(g) + 0.0722 * linearize(b)
    }

    /// WCAG 2.1 对比度比值（`[1, 21]`）。
    public func contrastRatio(with other: AmbientRGB) -> Double {
        let l1 = max(relativeLuminance, other.relativeLuminance)
        let l2 = min(relativeLuminance, other.relativeLuminance)
        return (l1 + 0.05) / (l2 + 0.05)
    }

    public static func lerp(_ a: AmbientRGB, _ b: AmbientRGB, t: Double) -> AmbientRGB {
        let clamped = min(max(t, 0), 1)
        return AmbientRGB(
            r: a.r + (b.r - a.r) * clamped,
            g: a.g + (b.g - a.g) * clamped,
            b: a.b + (b.b - a.b) * clamped
        )
    }

    /// 纯数学 HSB → RGB 换算（范围均归一化到 `[0, 1]`）。
    public static func fromHSB(h: Double, s: Double, b: Double) -> AmbientRGB {
        let normalizedHue = ((h.truncatingRemainder(dividingBy: 1.0)) + 1.0).truncatingRemainder(dividingBy: 1.0)
        let sat = min(max(s, 0), 1)
        let val = min(max(b, 0), 1)

        let c = val * sat
        let sector = normalizedHue * 6.0
        let x = c * (1.0 - abs(sector.truncatingRemainder(dividingBy: 2.0) - 1.0))
        let m = val - c

        let (r1, g1, b1): (Double, Double, Double) = switch Int(floor(sector)) % 6 {
        case 0: (c, x, 0)
        case 1: (x, c, 0)
        case 2: (0, c, x)
        case 3: (0, x, c)
        case 4: (x, 0, c)
        default: (c, 0, x)
        }
        return AmbientRGB(r: r1 + m, g: g1 + m, b: b1 + m)
    }

    /// 纯数学 RGB → HSB 换算（输出范围 `[0, 1]`）。
    public static func toHSB(r: Double, g: Double, b: Double) -> (h: Double, s: Double, b: Double) {
        let maxC = max(r, max(g, b))
        let minC = min(r, min(g, b))
        let delta = maxC - minC

        let brightness = maxC
        let saturation = maxC > 0 ? (delta / maxC) : 0

        let hue: Double
        if delta <= 0 {
            hue = 0
        } else if maxC == r {
            let segment = ((g - b) / delta).truncatingRemainder(dividingBy: 6.0)
            let normalized = segment < 0 ? segment + 6.0 : segment
            hue = normalized / 6.0
        } else if maxC == g {
            hue = (((b - r) / delta) + 2.0) / 6.0
        } else {
            hue = (((r - g) / delta) + 4.0) / 6.0
        }
        return (hue, saturation, brightness)
    }
}

/// 作品详情页封面底缘左 / 中 / 右三区水平融合色（线性 RGB），用于底缘 82%–100% 及标题/胶囊过渡带 1:1 咬合封面局部色彩。
public struct SubjectBottomBridgeRGB: Sendable, Equatable, Hashable {
    public let leading: AmbientRGB
    public let center: AmbientRGB
    public let trailing: AmbientRGB

    public init(leading: AmbientRGB, center: AmbientRGB, trailing: AmbientRGB) {
        self.leading = leading
        self.center = center
        self.trailing = trailing
    }
}

/// 封面/图标沉浸式氛围调色板：纯 `CoreGraphics` 下边缘加权采样，
/// 供作品详情页（严格底缘 18% 三区取色与整页沉浸）、探索影院头图与小组详情页顶浴统一复用。
public struct CoverAmbientPalette: Sendable, Equatable, Hashable {
    /// 封面可见裁切底缘 18%（`y in [0.82, 1.00]`，越近底边权重越高）采样结果与左 / 中 / 右三区局部均值。
    public struct BottomEdgeProfile: Sendable, Equatable, Hashable {
        public let edgeAverage: AmbientRGB
        public let dominantCluster: AmbientRGB
        public let leftZone: AmbientRGB
        public let centerZone: AmbientRGB
        public let rightZone: AmbientRGB
        public let chromaticStrength: Double
        public let edgeLuminance: Double

        /// 底缘自身是否属极暗影调（如黑红/深夜海报，`L < 0.16`）；方案 C 下极暗底缘在浅色模式不漂白成粉，延续真实暗底沉浸。
        public var isDarkEdge: Bool {
            edgeLuminance < 0.16
        }

        public init(
            edgeAverage: AmbientRGB,
            dominantCluster: AmbientRGB,
            leftZone: AmbientRGB,
            centerZone: AmbientRGB,
            rightZone: AmbientRGB,
            chromaticStrength: Double,
            edgeLuminance: Double? = nil
        ) {
            self.edgeAverage = edgeAverage
            self.dominantCluster = dominantCluster
            self.leftZone = leftZone
            self.centerZone = centerZone
            self.rightZone = rightZone
            self.chromaticStrength = min(max(chromaticStrength, 0), 1)
            self.edgeLuminance = edgeLuminance ?? edgeAverage.relativeLuminance
        }

        public static func lerp(
            _ a: BottomEdgeProfile,
            _ b: BottomEdgeProfile,
            t: Double
        ) -> BottomEdgeProfile {
            let u = min(max(t, 0), 1)
            let avg = AmbientRGB.lerp(a.edgeAverage, b.edgeAverage, t: u)
            return BottomEdgeProfile(
                edgeAverage: avg,
                dominantCluster: AmbientRGB.lerp(a.dominantCluster, b.dominantCluster, t: u),
                leftZone: AmbientRGB.lerp(a.leftZone, b.leftZone, t: u),
                centerZone: AmbientRGB.lerp(a.centerZone, b.centerZone, t: u),
                rightZone: AmbientRGB.lerp(a.rightZone, b.rightZone, t: u),
                chromaticStrength: a.chromaticStrength + (b.chromaticStrength - a.chromaticStrength) * u,
                edgeLuminance: a.edgeLuminance + (b.edgeLuminance - a.edgeLuminance) * u
            )
        }
    }

    public let darkCrest: AmbientRGB
    public let darkSeam: AmbientRGB
    public let darkAfterglow: AmbientRGB
    public let lightCrest: AmbientRGB
    public let lightSeam: AmbientRGB
    public let lightAfterglow: AmbientRGB
    public let bottomEdge: BottomEdgeProfile?

    /// 无图或提取失败时的中性炭黑兜底色阶（深色顺滑收拢至纯黑 `#000000` 画布）。
    public static let fallback = CoverAmbientPalette(
        darkCrest: AmbientRGB(r: 0.18, g: 0.18, b: 0.19),
        darkSeam: AmbientRGB(r: 0.09, g: 0.09, b: 0.10),
        darkAfterglow: AmbientRGB(r: 0.0, g: 0.0, b: 0.0),
        lightCrest: AmbientRGB(r: 0.84, g: 0.85, b: 0.88),
        lightSeam: AmbientRGB(r: 0.89, g: 0.90, b: 0.93),
        lightAfterglow: AmbientRGB(r: 0.95, g: 0.96, b: 0.975),
        bottomEdge: nil
    )

    public init(
        darkCrest: AmbientRGB,
        darkSeam: AmbientRGB,
        darkAfterglow: AmbientRGB,
        lightCrest: AmbientRGB,
        lightSeam: AmbientRGB,
        lightAfterglow: AmbientRGB,
        bottomEdge: BottomEdgeProfile? = nil
    ) {
        self.darkCrest = darkCrest
        self.darkSeam = darkSeam
        self.darkAfterglow = darkAfterglow
        self.lightCrest = lightCrest
        self.lightSeam = lightSeam
        self.lightAfterglow = lightAfterglow
        self.bottomEdge = bottomEdge
    }

    public func crestColor(for scheme: ColorScheme) -> Color {
        (scheme == .dark ? darkCrest : lightCrest).color
    }

    public func seamColor(for scheme: ColorScheme) -> Color {
        (scheme == .dark ? darkSeam : lightSeam).color
    }

    public func afterglowColor(for scheme: ColorScheme) -> Color {
        (scheme == .dark ? darkAfterglow : lightAfterglow).color
    }

    public func midGlowRGB(for scheme: ColorScheme) -> AmbientRGB {
        let seam = scheme == .dark ? darkSeam : lightSeam
        let afterglow = scheme == .dark ? darkAfterglow : lightAfterglow
        return AmbientRGB.lerp(seam, afterglow, t: 0.48)
    }

    /// 解析头图封面强调色源色相、彩度与连续彩度强度（`0` 为中性灰阶兜底，`1` 为有彩封面），
    /// 同时兼容 `extract(from:)`、手动构造与 `interpolate(from:to:t:)` 过渡态且绝不为黑白/灰封面捏造色相。
    private var resolvedHeroAccentSource: (hue: Double, saturation: Double, chromaticStrength: Double) {
        func ramp(_ value: Double, edge0: Double, edge1: Double) -> Double {
            let t = min(max((value - edge0) / max(edge1 - edge0, 1e-6), 0), 1)
            return t * t * t * (t * (t * 6.0 - 15.0) + 10.0)
        }

        let seamHSB = AmbientRGB.toHSB(r: darkSeam.r, g: darkSeam.g, b: darkSeam.b)
        let seamChroma = max(darkSeam.r, max(darkSeam.g, darkSeam.b))
            - min(darkSeam.r, min(darkSeam.g, darkSeam.b))
        let crestHSB = AmbientRGB.toHSB(r: darkCrest.r, g: darkCrest.g, b: darkCrest.b)
        let crestChroma = max(darkCrest.r, max(darkCrest.g, darkCrest.b))
            - min(darkCrest.r, min(darkCrest.g, darkCrest.b))

        let seamStrength = ramp(seamHSB.s, edge0: 0.07, edge1: 0.22) * ramp(seamChroma, edge0: 0.015, edge1: 0.032)
        let crestStrength = ramp(crestHSB.s, edge0: 0.07, edge1: 0.22) * ramp(crestChroma, edge0: 0.015, edge1: 0.032)

        if seamStrength >= crestStrength && seamStrength > 0 {
            return (seamHSB.h, seamHSB.s, seamStrength)
        }
        if crestStrength > 0 {
            return (crestHSB.h, crestHSB.s, crestStrength)
        }

        let lightSeamHSB = AmbientRGB.toHSB(r: lightSeam.r, g: lightSeam.g, b: lightSeam.b)
        let lightSeamChroma = max(lightSeam.r, max(lightSeam.g, lightSeam.b))
            - min(lightSeam.r, min(lightSeam.g, lightSeam.b))
        let lightStrength = ramp(lightSeamHSB.s, edge0: 0.06, edge1: 0.14) * ramp(lightSeamChroma, edge0: 0.05, edge1: 0.10)
        if lightStrength > 0 {
            return (lightSeamHSB.h, max(lightSeamHSB.s * 1.5, 0.24), lightStrength)
        }
        return (seamHSB.h, 0, 0)
    }

    private static func perceivedHueLuminance(_ hue: Double) -> Double {
        AmbientRGB.fromHSB(h: hue, s: 1.0, b: 1.0).relativeLuminance
    }

    /// 沉浸式头图封面强调色底衬（线性 RGB）：
    /// - 浅色模式呈明朗通透的封面浅彩粉调（明度约 `0.90–0.93`、彩度约 `0.20–0.30`），杜绝死白与浊灰；
    /// - 深色模式呈深邃天鹅绒感封面暗彩调（明度约 `0.16–0.20`、彩度约 `0.44–0.56`），杜绝死黑与发灰蓝黑；
    /// - 无彩/黑白封面维持纯净中性灰阶，绝不捏造假色相。
    public func heroAccentBackingRGB(for scheme: ColorScheme) -> AmbientRGB {
        let source = resolvedHeroAccentSource
        let hueLum = Self.perceivedHueLuminance(source.hue)

        if scheme == .dark {
            let neutral = AmbientRGB(r: 0.145, g: 0.145, b: 0.150)
            guard source.chromaticStrength > 0 else { return neutral }
            let targetS = min(max(source.saturation * 1.24, 0.44), 0.56)
            let targetB = 0.200 - 0.045 * hueLum
            let chromatic = AmbientRGB.fromHSB(h: source.hue, s: targetS, b: targetB)
            return AmbientRGB.lerp(neutral, chromatic, t: source.chromaticStrength)
        } else {
            let neutral = AmbientRGB(r: 0.915, g: 0.913, b: 0.906)
            guard source.chromaticStrength > 0 else { return neutral }
            let targetS = min(max(source.saturation * 0.64, 0.21), 0.30) - 0.015 * (1.0 - hueLum)
            let targetB = 0.928 - 0.028 * hueLum
            let chromatic = AmbientRGB.fromHSB(h: source.hue, s: targetS, b: targetB)
            return AmbientRGB.lerp(neutral, chromatic, t: source.chromaticStrength)
        }
    }

    /// 沉浸式头图封面强调色底衬（SwiftUI `Color`）。
    public func heroAccentBacking(for scheme: ColorScheme) -> Color {
        heroAccentBackingRGB(for: scheme).color
    }

    /// 沉浸式头图羽化浸染强调色（线性 RGB）：供封面溶底幕布、标题与简介上缘承接，
    /// 浅色保持高明度轻盈浅彩（`b ~ 0.91–0.94`、`s ~ 0.19–0.28`），深色保持低明度饱满丝绒彩（`b ~ 0.14–0.19`、`s ~ 0.42–0.56`），
    /// 在全色相上均满足 `inkPrimary` / `inkSecondary` WCAG 可读性对比度。
    public func heroAccentWashRGB(for scheme: ColorScheme) -> AmbientRGB {
        let source = resolvedHeroAccentSource
        let hueLum = Self.perceivedHueLuminance(source.hue)

        if scheme == .dark {
            let neutral = AmbientRGB(r: 0.135, g: 0.135, b: 0.140)
            guard source.chromaticStrength > 0 else { return neutral }
            let targetS = min(max(source.saturation * 1.20, 0.44), 0.56)
            let targetB = 0.200 - 0.042 * hueLum
            let chromatic = AmbientRGB.fromHSB(h: source.hue, s: targetS, b: targetB)
            return AmbientRGB.lerp(neutral, chromatic, t: source.chromaticStrength)
        } else {
            let neutral = AmbientRGB(r: 0.930, g: 0.928, b: 0.922)
            guard source.chromaticStrength > 0 else { return neutral }
            let targetS = min(max(source.saturation * 0.60, 0.20), 0.28) - 0.015 * (1.0 - hueLum)
            let targetB = 0.936 - 0.026 * hueLum
            let chromatic = AmbientRGB.fromHSB(h: source.hue, s: targetS, b: targetB)
            return AmbientRGB.lerp(neutral, chromatic, t: source.chromaticStrength)
        }
    }

    /// 沉浸式头图羽化浸染强调色（SwiftUI `Color`）。
    public func heroAccentWash(for scheme: ColorScheme) -> Color {
        heroAccentWashRGB(for: scheme).color
    }

    /// 头图下方长尾淡退浸染色（线性 RGB）：平滑衔接封面强调色与页面纯黑/暖白主画布。
    public func heroBackdropTintRGB(for scheme: ColorScheme) -> AmbientRGB {
        let source = resolvedHeroAccentSource
        let hueLum = Self.perceivedHueLuminance(source.hue)

        if scheme == .dark {
            let neutral = AmbientRGB(r: 0.080, g: 0.080, b: 0.084)
            guard source.chromaticStrength > 0 else { return neutral }
            let targetS = min(max(source.saturation * 1.10, 0.38), 0.50)
            let targetB = 0.128 - 0.025 * hueLum
            let chromatic = AmbientRGB.fromHSB(h: source.hue, s: targetS, b: targetB)
            return AmbientRGB.lerp(neutral, chromatic, t: source.chromaticStrength)
        } else {
            let neutral = AmbientRGB(r: 0.952, g: 0.950, b: 0.944)
            guard source.chromaticStrength > 0 else { return neutral }
            let targetS = min(max(source.saturation * 0.38, 0.11), 0.19)
            let targetB = 0.955 - 0.012 * hueLum
            let chromatic = AmbientRGB.fromHSB(h: source.hue, s: targetS, b: targetB)
            return AmbientRGB.lerp(neutral, chromatic, t: source.chromaticStrength)
        }
    }

    /// 头图下方长尾淡退浸染色（SwiftUI `Color`）。
    public func heroBackdropTint(for scheme: ColorScheme) -> Color {
        heroBackdropTintRGB(for: scheme).color
    }

    // MARK: - 作品详情页方案 C：底缘 18% 三区色彩无缝溶出与整页统一底缘沉浸画布

    /// 作品详情页竖屏默认头图宽高比（与 `HeroLayoutMetrics.subjectCoverAspectRatio = 1.34` 严格一致）。
    public nonisolated static let defaultHeroAspectRatio: Double = 1.0 / 1.34

    /// 将容器可视宽高比钳制到安全正值区间，非法值回落默认竖屏头图比例。
    public nonisolated static func normalizedVisibleAspectRatio(_ aspectRatio: Double?) -> Double {
        guard let aspectRatio, aspectRatio.isFinite, aspectRatio > 0.1 else {
            return defaultHeroAspectRatio
        }
        return min(max(aspectRatio, 0.25), 4.0)
    }

    /// 判断给定可视宽高比是否落入默认竖屏桶（用于决定是否复用/回填 `subjectId` 首帧二级索引）。
    public nonisolated static func isDefaultHeroAspectRatio(_ aspectRatio: Double?) -> Bool {
        guard let aspectRatio, aspectRatio.isFinite, aspectRatio > 0.1 else {
            return true
        }
        return abs(normalizedVisibleAspectRatio(aspectRatio) - defaultHeroAspectRatio) <= 0.04
    }

    /// 生成按头图可视宽高比分桶的缓存键：
    /// 竖屏默认比例直接沿用裸规范键（保证列表跳详情首帧零白闪命中预热缓存），
    /// 横屏或非默认裁切比例附加 `#ar<百倍整数>` 后缀彻底隔离缓存。
    public nonisolated static func aspectScopedCacheKey(
        canonicalKey: String?,
        visibleAspectRatio: Double?
    ) -> String? {
        guard let canonicalKey, !canonicalKey.isEmpty else { return nil }
        if isDefaultHeroAspectRatio(visibleAspectRatio) {
            return canonicalKey
        }
        let normalized = normalizedVisibleAspectRatio(visibleAspectRatio)
        let bucket = Int((normalized * 100.0).rounded())
        return "\(canonicalKey)#ar\(bucket)"
    }

    private var resolvedBottomEdgeProfile: BottomEdgeProfile {
        if let bottomEdge {
            return bottomEdge
        }
        let source = resolvedHeroAccentSource
        guard source.chromaticStrength > 0 else {
            let neutral = AmbientRGB(r: 0.88, g: 0.88, b: 0.88)
            return BottomEdgeProfile(
                edgeAverage: neutral,
                dominantCluster: neutral,
                leftZone: neutral,
                centerZone: neutral,
                rightZone: neutral,
                chromaticStrength: 0,
                edgeLuminance: 0.50
            )
        }
        let approx = AmbientRGB.fromHSB(h: source.hue, s: min(max(source.saturation * 0.72, 0.16), 0.45), b: 0.72)
        return BottomEdgeProfile(
            edgeAverage: approx,
            dominantCluster: approx,
            leftZone: approx,
            centerZone: approx,
            rightZone: approx,
            chromaticStrength: source.chromaticStrength,
            edgeLuminance: 0.40
        )
    }

    /// 作品详情页方案 C 有效明暗极性：
    /// - 系统深色模式下恒为 `.dark`；
    /// - 系统浅色模式下，亮/中亮底缘封面保持 `.light`（清透封面彩底 + 深墨字），
    ///   极暗底缘封面（`L < 0.16`，如黑红/暗夜海报）不强行漂白成粉，延续真实暗底极性 `.dark`（深邃暗彩底 + 浅白字）。
    public func subjectEffectiveColorScheme(for systemScheme: ColorScheme) -> ColorScheme {
        if systemScheme == .dark {
            return .dark
        }
        return resolvedBottomEdgeProfile.isDarkEdge ? .dark : .light
    }

    /// 作品详情整页统一底缘沉浸画布色（线性 RGB）：
    /// 全页（从顶边出血经简介、章节、角色、关联作品至底部吐槽与安全区）统一铺设该色，彻底消除滚动跳回白底/纯黑的断层，
    /// 全 360° 色相均严格满足 `inkPrimary >= 7.0:1`（AAA）与 `inkSecondary >= 4.5:1`（AA），无彩封面保持纯净中性灰。
    public func subjectPageBackgroundRGB(for systemScheme: ColorScheme) -> AmbientRGB {
        let profile = resolvedBottomEdgeProfile
        let effectiveDark = subjectEffectiveColorScheme(for: systemScheme) == .dark
        let neutralLight = AmbientRGB(r: 0.946, g: 0.945, b: 0.941)
        let neutralDark = AmbientRGB(r: 0.082, g: 0.082, b: 0.086)

        guard profile.chromaticStrength > 0.001 else {
            return effectiveDark ? neutralDark : neutralLight
        }

        let fused = AmbientRGB.lerp(profile.edgeAverage, profile.dominantCluster, t: 0.45)
        let fusedHSB = AmbientRGB.toHSB(r: fused.r, g: fused.g, b: fused.b)
        let avgHSB = AmbientRGB.toHSB(r: profile.edgeAverage.r, g: profile.edgeAverage.g, b: profile.edgeAverage.b)
        let hue = fusedHSB.h
        let hueLum = Self.perceivedHueLuminance(hue)

        let chromatic: AmbientRGB
        if effectiveDark {
            if profile.isDarkEdge {
                let targetS = min(max(fusedHSB.s * 0.88, 0.42), 0.68)
                let targetB = min(max(avgHSB.b * 0.78, 0.115), 0.175) - 0.035 * hueLum
                chromatic = AmbientRGB.fromHSB(h: hue, s: targetS, b: targetB)
            } else {
                let targetS = min(max(fusedHSB.s * 1.15, 0.34), 0.50) + 0.04 * (1.0 - hueLum)
                let targetB = 0.156 - 0.036 * hueLum
                chromatic = AmbientRGB.fromHSB(h: hue, s: targetS, b: targetB)
            }
        } else {
            let sCap = 0.125 + 0.095 * hueLum
            let targetS = min(max(fusedHSB.s * 0.78, 0.110 + 0.055 * hueLum), sCap)
            let targetB = 0.972 - 0.036 * hueLum
            chromatic = AmbientRGB.fromHSB(h: hue, s: targetS, b: targetB)
        }
        return AmbientRGB.lerp(effectiveDark ? neutralDark : neutralLight, chromatic, t: profile.chromaticStrength)
    }

    /// 作品详情整页统一底缘沉浸画布色（SwiftUI `Color`）。
    public func subjectPageBackgroundColor(for systemScheme: ColorScheme) -> Color {
        subjectPageBackgroundRGB(for: systemScheme).color
    }

    /// 按有效明暗极性对局部底缘桥接色做 WCAG 可读性亮度限幅（向已校验的 `pageRGB` 平滑收束），
    /// 确保深色模式亮角标不击穿白字、浅色模式暗区不击穿墨字。
    private static func clampBridgeLuminance(
        _ candidate: AmbientRGB,
        toward pageRGB: AmbientRGB,
        effectiveDark: Bool
    ) -> AmbientRGB {
        if effectiveDark {
            let maxLum = max(0.024, pageRGB.relativeLuminance)
            if candidate.relativeLuminance <= maxLum {
                return candidate
            }
            var lo = 0.0
            var hi = 1.0
            for _ in 0..<12 {
                let mid = (lo + hi) * 0.5
                if AmbientRGB.lerp(candidate, pageRGB, t: mid).relativeLuminance <= maxLum {
                    hi = mid
                } else {
                    lo = mid
                }
            }
            return AmbientRGB.lerp(candidate, pageRGB, t: hi)
        } else {
            let minLum = min(0.690, pageRGB.relativeLuminance)
            if candidate.relativeLuminance >= minLum {
                return candidate
            }
            var lo = 0.0
            var hi = 1.0
            for _ in 0..<12 {
                let mid = (lo + hi) * 0.5
                if AmbientRGB.lerp(candidate, pageRGB, t: mid).relativeLuminance >= minLum {
                    hi = mid
                } else {
                    lo = mid
                }
            }
            return AmbientRGB.lerp(candidate, pageRGB, t: hi)
        }
    }

    /// 作品详情底缘左 / 中 / 右三区水平融合过渡色（线性 RGB）：
    /// 在封面底缘 `82%–100%` 至标题、评分/资料胶囊及简介上半段之间 1:1 咬合底边各处局部色彩，再丝滑并入整页 `subjectPageBackgroundRGB`。
    public func subjectBottomBridgeRGB(for systemScheme: ColorScheme) -> SubjectBottomBridgeRGB {
        let profile = resolvedBottomEdgeProfile
        let pageRGB = subjectPageBackgroundRGB(for: systemScheme)
        let effectiveDark = subjectEffectiveColorScheme(for: systemScheme) == .dark

        func tuneZone(_ zone: AmbientRGB) -> AmbientRGB {
            let raw: AmbientRGB
            if profile.chromaticStrength <= 0.001 {
                let gray = 0.2126 * zone.r + 0.7152 * zone.g + 0.0722 * zone.b
                if effectiveDark {
                    let darkGray = min(max(gray * 0.24, 0.07), 0.14)
                    raw = AmbientRGB.lerp(AmbientRGB(r: darkGray, g: darkGray, b: darkGray), pageRGB, t: 0.45)
                } else {
                    let lightGray = min(max(gray, 0.87), 0.96)
                    raw = AmbientRGB.lerp(AmbientRGB(r: lightGray, g: lightGray, b: lightGray), pageRGB, t: 0.45)
                }
            } else if effectiveDark {
                if profile.isDarkEdge {
                    let blended = AmbientRGB.lerp(zone, pageRGB, t: 0.24)
                    raw = AmbientRGB.lerp(pageRGB, blended, t: profile.chromaticStrength)
                } else {
                    let hsb = AmbientRGB.toHSB(r: zone.r, g: zone.g, b: zone.b)
                    let zoneHueLum = Self.perceivedHueLuminance(hsb.h)
                    let darkened = AmbientRGB.fromHSB(
                        h: hsb.h,
                        s: min(max(hsb.s * 1.05, 0.14), 0.54),
                        b: min(max(hsb.b * 0.30, 0.13), 0.215 - 0.045 * zoneHueLum)
                    )
                    let blended = AmbientRGB.lerp(darkened, pageRGB, t: 0.28)
                    raw = AmbientRGB.lerp(pageRGB, blended, t: profile.chromaticStrength)
                }
            } else {
                let hsb = AmbientRGB.toHSB(r: zone.r, g: zone.g, b: zone.b)
                let zoneHueLum = Self.perceivedHueLuminance(hsb.h)
                let sCap = 0.155 + 0.115 * zoneHueLum
                let lifted = AmbientRGB.fromHSB(
                    h: hsb.h,
                    s: min(max(hsb.s * 0.82, 0.04), sCap),
                    b: min(max(hsb.b, 0.930 - 0.020 * zoneHueLum), 0.968)
                )
                let blended = AmbientRGB.lerp(lifted, pageRGB, t: 0.24)
                raw = AmbientRGB.lerp(pageRGB, blended, t: profile.chromaticStrength)
            }
            return Self.clampBridgeLuminance(raw, toward: pageRGB, effectiveDark: effectiveDark)
        }

        return SubjectBottomBridgeRGB(
            leading: tuneZone(profile.leftZone),
            center: tuneZone(profile.centerZone),
            trailing: tuneZone(profile.rightZone)
        )
    }

    /// 作品详情底缘左 / 中 / 右三区水平融合过渡色（SwiftUI `Color` 三元组）。
    public func subjectBottomBridgeColors(for systemScheme: ColorScheme) -> (leading: Color, center: Color, trailing: Color) {
        let rgb = subjectBottomBridgeRGB(for: systemScheme)
        return (rgb.leading.color, rgb.center.color, rgb.trailing.color)
    }

    /// 个人主页上半屏沉浸式主环境光（由同一头像采样主色推导，适度抬升彩度使方案 B 液态玻璃磁贴清晰承接背景氛围）。
    public func profileGlowPrimary(for scheme: ColorScheme) -> Color {
        let base = scheme == .dark ? darkCrest : lightCrest
        let (h, s, b) = AmbientRGB.toHSB(r: base.r, g: base.g, b: base.b)
        if scheme == .dark {
            let boostedS = s > 0.05 ? min(max(s * 1.24, 0.28), 0.62) : s
            let boostedB = min(max(b * 1.26, 0.28), 0.42)
            return AmbientRGB.fromHSB(h: h, s: boostedS, b: boostedB).color
        } else {
            let boostedS = s > 0.05 ? min(max(s * 1.48, 0.20), 0.42) : s * 1.15
            let boostedB = min(max(b * 0.96, 0.84), 0.90)
            return AmbientRGB.fromHSB(h: h, s: boostedS, b: boostedB).color
        }
    }

    /// 个人主页中段过渡环境光（包裹液态玻璃捷径磁贴并柔和隐入下方生涯背板边缘）。
    public func profileGlowSecondary(for scheme: ColorScheme) -> Color {
        let base = scheme == .dark ? darkSeam : lightSeam
        let (h, s, b) = AmbientRGB.toHSB(r: base.r, g: base.g, b: base.b)
        if scheme == .dark {
            let boostedS = s > 0.05 ? min(max(s * 1.18, 0.22), 0.52) : s
            let boostedB = min(max(b * 1.32, 0.16), 0.28)
            return AmbientRGB.fromHSB(h: h, s: boostedS, b: boostedB).color
        } else {
            let boostedS = s > 0.05 ? min(max(s * 1.38, 0.15), 0.34) : s
            let boostedB = min(max(b * 0.97, 0.88), 0.93)
            return AmbientRGB.fromHSB(h: h, s: boostedS, b: boostedB).color
        }
    }

    public static func interpolate(
        from a: CoverAmbientPalette,
        to b: CoverAmbientPalette,
        t: Double
    ) -> CoverAmbientPalette {
        let interpolatedBottomEdge: BottomEdgeProfile? = if a.bottomEdge != nil || b.bottomEdge != nil {
            BottomEdgeProfile.lerp(a.resolvedBottomEdgeProfile, b.resolvedBottomEdgeProfile, t: t)
        } else {
            nil
        }
        return CoverAmbientPalette(
            darkCrest: AmbientRGB.lerp(a.darkCrest, b.darkCrest, t: t),
            darkSeam: AmbientRGB.lerp(a.darkSeam, b.darkSeam, t: t),
            darkAfterglow: AmbientRGB.lerp(a.darkAfterglow, b.darkAfterglow, t: t),
            lightCrest: AmbientRGB.lerp(a.lightCrest, b.lightCrest, t: t),
            lightSeam: AmbientRGB.lerp(a.lightSeam, b.lightSeam, t: t),
            lightAfterglow: AmbientRGB.lerp(a.lightAfterglow, b.lightAfterglow, t: t),
            bottomEdge: interpolatedBottomEdge
        )
    }

    /// 从任意 `CGImage` 采样主色与下边缘接缝带（`36×54` 网格，下缘 `y in 34..<54` 加权），
    /// 并按头图实际可视宽高比 `visibleAspectRatio` 同步采样底缘 18% 三区色彩。
    public static func extract(
        from cgImage: CGImage,
        visibleAspectRatio: Double = CoverAmbientPalette.defaultHeroAspectRatio
    ) -> CoverAmbientPalette {
        let width = 36
        let height = 54
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return .fallback
        }

        context.interpolationQuality = .low
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        let binCount = 18
        var binWeight = [Double](repeating: 0, count: binCount)
        var binRed = [Double](repeating: 0, count: binCount)
        var binGreen = [Double](repeating: 0, count: binCount)
        var binBlue = [Double](repeating: 0, count: binCount)

        var seamBinWeight = [Double](repeating: 0, count: binCount)
        var seamBinRed = [Double](repeating: 0, count: binCount)
        var seamBinGreen = [Double](repeating: 0, count: binCount)
        var seamBinBlue = [Double](repeating: 0, count: binCount)

        var avgRed = 0.0
        var avgGreen = 0.0
        var avgBlue = 0.0
        var avgWeight = 0.0

        var seamBrightnessSum = 0.0
        var seamPixelCount = 0
        var seamAvgRed = 0.0
        var seamAvgGreen = 0.0
        var seamAvgBlue = 0.0

        for y in 6..<54 {
            let isSeamBand = y >= 34
            let rowWeight = isSeamBand ? 2.1 : 0.95
            for x in 2..<34 {
                let offset = (y * width + x) * 4
                let alpha = Double(pixels[offset + 3]) / 255.0
                let unpremultiply = alpha > 0.01 ? (1.0 / alpha) : 1.0
                let r = min(1.0, (Double(pixels[offset]) / 255.0) * unpremultiply)
                let g = min(1.0, (Double(pixels[offset + 1]) / 255.0) * unpremultiply)
                let b = min(1.0, (Double(pixels[offset + 2]) / 255.0) * unpremultiply)

                avgRed += r * rowWeight
                avgGreen += g * rowWeight
                avgBlue += b * rowWeight
                avgWeight += rowWeight

                let (h, sat, val) = AmbientRGB.toHSB(r: r, g: g, b: b)

                if isSeamBand {
                    seamBrightnessSum += val
                    seamAvgRed += r
                    seamAvgGreen += g
                    seamAvgBlue += b
                    seamPixelCount += 1
                }

                guard sat >= 0.14, val >= 0.10, val <= 0.995 else { continue }

                let valBell = pow(sin(min(max(val, 0.08), 0.95) * .pi), 0.50)
                let weight = rowWeight * pow(sat, 1.65) * valBell
                let bin = min(binCount - 1, max(0, Int(h * Double(binCount)) % binCount))
                binWeight[bin] += weight
                binRed[bin] += r * weight
                binGreen[bin] += g * weight
                binBlue[bin] += b * weight

                if isSeamBand {
                    let seamWeight = pow(sat, 1.50) * valBell
                    seamBinWeight[bin] += seamWeight
                    seamBinRed[bin] += r * seamWeight
                    seamBinGreen[bin] += g * seamWeight
                    seamBinBlue[bin] += b * seamWeight
                }
            }
        }

        guard avgWeight > 0 else { return .fallback }

        func dominantColor(
            weights: [Double],
            reds: [Double],
            greens: [Double],
            blues: [Double],
            fallbackR: Double,
            fallbackG: Double,
            fallbackB: Double
        ) -> (Double, Double, Double) {
            var bestBin = 0
            var bestSmoothedWeight = -1.0
            for i in 0..<binCount {
                let prev = (i - 1 + binCount) % binCount
                let next = (i + 1) % binCount
                let smoothed = weights[prev] * 0.20 + weights[i] + weights[next] * 0.20
                if smoothed > bestSmoothedWeight {
                    bestSmoothedWeight = smoothed
                    bestBin = i
                }
            }
            let prev = (bestBin - 1 + binCount) % binCount
            let next = (bestBin + 1) % binCount
            let winningWeight = weights[prev] * 0.20 + weights[bestBin] + weights[next] * 0.20
            if winningWeight > 0.25 {
                return (
                    (reds[prev] * 0.20 + reds[bestBin] + reds[next] * 0.20) / winningWeight,
                    (greens[prev] * 0.20 + greens[bestBin] + greens[next] * 0.20) / winningWeight,
                    (blues[prev] * 0.20 + blues[bestBin] + blues[next] * 0.20) / winningWeight
                )
            }
            return (fallbackR, fallbackG, fallbackB)
        }

        let (finalRed, finalGreen, finalBlue) = dominantColor(
            weights: binWeight,
            reds: binRed,
            greens: binGreen,
            blues: binBlue,
            fallbackR: avgRed / avgWeight,
            fallbackG: avgGreen / avgWeight,
            fallbackB: avgBlue / avgWeight
        )
        let (hue, sat, val) = AmbientRGB.toHSB(r: finalRed, g: finalGreen, b: finalBlue)

        let seamVal = seamPixelCount > 0 ? seamBrightnessSum / Double(seamPixelCount) : val
        let seamFallbackDiv = Double(max(seamPixelCount, 1))
        let (seamRed, seamGreen, seamBlue) = dominantColor(
            weights: seamBinWeight,
            reds: seamBinRed,
            greens: seamBinGreen,
            blues: seamBinBlue,
            fallbackR: seamAvgRed / seamFallbackDiv,
            fallbackG: seamAvgGreen / seamFallbackDiv,
            fallbackB: seamAvgBlue / seamFallbackDiv
        )
        let (sH, seamSat, _) = AmbientRGB.toHSB(r: seamRed, g: seamGreen, b: seamBlue)
        let seamHue = seamSat > 0.12 ? sH : hue

        let bottomEdge = extractBottomEdgeProfile(from: cgImage, visibleAspectRatio: visibleAspectRatio)

        if sat > 0.10 {
            let effectiveSeamSat = max(sat, seamSat)
            let brightLowerRatio = seamVal > 0.65 ? min((seamVal - 0.65) / 0.30, 1.0) : 0.0

            let darkCrestS = min(max(sat * 0.62, 0.24), 0.50)
            let darkCrestB = seamVal > 0.65
                ? (0.31 + 0.05 * brightLowerRatio)
                : min(max(val * 0.46, 0.24), 0.31)

            let darkSeamS = seamVal > 0.65
                ? min(max(effectiveSeamSat * 0.54, 0.24), 0.44)
                : min(max(effectiveSeamSat * 0.58, 0.24), 0.46)
            let darkSeamB = seamVal > 0.65
                ? (0.165 + 0.035 * brightLowerRatio)
                : min(max(val * 0.26, 0.14), 0.17)

            let darkAfterglowS = min(max(effectiveSeamSat * 0.44, 0.20), 0.36)
            let lightCrestS = min(max(sat * 0.36, 0.14), 0.28)
            let lightSeamS = min(max(effectiveSeamSat * 0.30, 0.12), 0.24)
            let lightAfterglowS = min(max(effectiveSeamSat * 0.18, 0.06), 0.14)

            return CoverAmbientPalette(
                darkCrest: .fromHSB(h: hue, s: darkCrestS, b: darkCrestB),
                darkSeam: .fromHSB(h: seamHue, s: darkSeamS, b: darkSeamB),
                darkAfterglow: .fromHSB(h: seamHue, s: darkAfterglowS, b: 0.085),
                lightCrest: .fromHSB(h: hue, s: lightCrestS, b: 0.91),
                lightSeam: .fromHSB(h: seamHue, s: lightSeamS, b: 0.94),
                lightAfterglow: .fromHSB(h: seamHue, s: lightAfterglowS, b: 0.96),
                bottomEdge: bottomEdge
            )
        } else {
            let darkCrestB = seamVal > 0.65 ? 0.30 : 0.24
            let darkSeamB = seamVal > 0.65 ? 0.16 : 0.12
            return CoverAmbientPalette(
                darkCrest: .fromHSB(h: hue, s: sat * 0.40, b: darkCrestB),
                darkSeam: .fromHSB(h: seamHue, s: sat * 0.36, b: darkSeamB),
                darkAfterglow: .fromHSB(h: seamHue, s: sat * 0.28, b: 0.06),
                lightCrest: .fromHSB(h: hue, s: sat * 0.25, b: 0.91),
                lightSeam: .fromHSB(h: seamHue, s: sat * 0.18, b: 0.94),
                lightAfterglow: .fromHSB(h: seamHue, s: sat * 0.10, b: 0.96),
                bottomEdge: bottomEdge
            )
        }
    }

    /// 严格沿封面当前可视 `scaledToFill` 顶对齐裁切（由 `visibleAspectRatio` 决定）的底缘 18%
    /// （`y in [0.82, 1.00]`，越近底边权重越高）采样，并同步提取左 / 中 / 右三区底缘均值与 24 桶面积优先主色簇。
    private static func extractBottomEdgeProfile(
        from cgImage: CGImage,
        visibleAspectRatio: Double
    ) -> BottomEdgeProfile? {
        let iw = Double(cgImage.width)
        let ih = Double(cgImage.height)
        guard iw > 0, ih > 0 else { return nil }

        // 与作品详情页当前方向头图容器（width / heroHeight）的顶对齐 scaledToFill 可见裁切严格一致
        let heroAspect = normalizedVisibleAspectRatio(visibleAspectRatio)
        let imgAspect = iw / ih
        let cropRect: CGRect
        if imgAspect > heroAspect {
            let cropW = max(1.0, floor(ih * heroAspect))
            let x0 = floor((iw - cropW) * 0.5)
            cropRect = CGRect(x: x0, y: 0, width: cropW, height: ih)
        } else {
            let cropH = max(1.0, min(ih, floor(iw / heroAspect)))
            cropRect = CGRect(x: 0, y: 0, width: iw, height: cropH)
        }
        let visibleImage = cgImage.cropping(to: cropRect) ?? cgImage

        let width = 72
        let height = 96
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        context.interpolationQuality = .low
        context.draw(visibleImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        // 严格只采样可见底缘 18%（rows 78..<96，y in [0.8125, 1.00]），越靠近 y = 1.00 权重越高
        let yStart = Int(Double(height) * 0.82)
        let ySpan = Double(max(height - 1 - yStart, 1))

        func unpremultipliedRGBA(x: Int, y: Int) -> (r: Double, g: Double, b: Double, a: Double) {
            let offset = (y * width + x) * 4
            let alpha = Double(pixels[offset + 3]) / 255.0
            guard alpha > 0.01 else { return (0, 0, 0, 0) }
            let scale = 1.0 / alpha
            return (
                min(1.0, (Double(pixels[offset]) / 255.0) * scale),
                min(1.0, (Double(pixels[offset + 1]) / 255.0) * scale),
                min(1.0, (Double(pixels[offset + 2]) / 255.0) * scale),
                alpha
            )
        }

        func sampleZone(xRange: Range<Int>) -> AmbientRGB {
            var sr = 0.0
            var sg = 0.0
            var sb = 0.0
            var sw = 0.0
            for y in yStart..<height {
                let u = Double(y - yStart) / ySpan
                let wy = 0.30 + 1.70 * pow(u, 1.4)
                for x in xRange {
                    let px = unpremultipliedRGBA(x: x, y: y)
                    guard px.a > 0.01 else { continue }
                    let w = wy * px.a
                    sr += px.r * w
                    sg += px.g * w
                    sb += px.b * w
                    sw += w
                }
            }
            guard sw > 0 else { return AmbientRGB(r: 0.5, g: 0.5, b: 0.5) }
            return AmbientRGB(r: sr / sw, g: sg / sw, b: sb / sw)
        }

        let third = width / 3
        let edgeAverage = sampleZone(xRange: 0..<width)
        let leftZone = sampleZone(xRange: 0..<third)
        let centerZone = sampleZone(xRange: third..<(third * 2))
        let rightZone = sampleZone(xRange: (third * 2)..<width)

        let binCount = 24
        var binW = [Double](repeating: 0, count: binCount)
        var binR = [Double](repeating: 0, count: binCount)
        var binG = [Double](repeating: 0, count: binCount)
        var binB = [Double](repeating: 0, count: binCount)
        var totalWeight = 0.0
        var chromaWeight = 0.0

        for y in yStart..<height {
            let u = Double(y - yStart) / ySpan
            let wy = 0.30 + 1.70 * pow(u, 1.4)
            for x in 0..<width {
                let px = unpremultipliedRGBA(x: x, y: y)
                guard px.a > 0.01 else { continue }
                let w = wy * px.a
                let (h, s, v) = AmbientRGB.toHSB(r: px.r, g: px.g, b: px.b)
                totalWeight += w
                if s >= 0.07, v >= 0.05 {
                    chromaWeight += w
                    let wt = w * (0.60 + 0.40 * min(s / 0.45, 1.0))
                    let bin = min(binCount - 1, max(0, Int(h * Double(binCount)) % binCount))
                    binW[bin] += wt
                    binR[bin] += px.r * wt
                    binG[bin] += px.g * wt
                    binB[bin] += px.b * wt
                }
            }
        }

        var bestBin = 0
        var bestScore = -1.0
        for i in 0..<binCount {
            let p = (i - 1 + binCount) % binCount
            let n = (i + 1) % binCount
            let score = binW[p] * 0.35 + binW[i] + binW[n] * 0.35
            if score > bestScore {
                bestScore = score
                bestBin = i
            }
        }

        let dominantCluster: AmbientRGB
        if bestScore > 0.01 {
            let p = (bestBin - 1 + binCount) % binCount
            let n = (bestBin + 1) % binCount
            dominantCluster = AmbientRGB(
                r: (binR[p] * 0.35 + binR[bestBin] + binR[n] * 0.35) / bestScore,
                g: (binG[p] * 0.35 + binG[bestBin] + binG[n] * 0.35) / bestScore,
                b: (binB[p] * 0.35 + binB[bestBin] + binB[n] * 0.35) / bestScore
            )
        } else {
            dominantCluster = edgeAverage
        }

        func smootherstep(_ x: Double) -> Double {
            let t = min(max(x, 0), 1)
            return t * t * t * (t * (t * 6.0 - 15.0) + 10.0)
        }

        let fused = AmbientRGB.lerp(edgeAverage, dominantCluster, t: 0.45)
        let avgHSB = AmbientRGB.toHSB(r: edgeAverage.r, g: edgeAverage.g, b: edgeAverage.b)
        let fusedHSB = AmbientRGB.toHSB(r: fused.r, g: fused.g, b: fused.b)
        let chromaFraction = totalWeight > 0 ? (chromaWeight / totalWeight) : 0
        let chromaticStrength = smootherstep((chromaFraction - 0.10) / 0.18)
            * smootherstep((max(avgHSB.s, fusedHSB.s) - 0.06) / 0.10)

        return BottomEdgeProfile(
            edgeAverage: edgeAverage,
            dominantCluster: dominantCluster,
            leftZone: leftZone,
            centerZone: centerZone,
            rightZone: rightZone,
            chromaticStrength: chromaticStrength,
            edgeLuminance: edgeAverage.relativeLuminance
        )
    }

    /// 结合有界 LRU 缓存提取封面/图标调色板：按 `visibleAspectRatio` 分桶缓存，命中直接返回，避免横竖屏互相覆盖或重复采样。
    public static func extract(
        from cgImage: CGImage,
        cacheKey: String?,
        visibleAspectRatio: Double? = nil,
        cache: CoverAmbientPaletteCache = .shared
    ) -> CoverAmbientPalette {
        let scopedKey = aspectScopedCacheKey(canonicalKey: cacheKey, visibleAspectRatio: visibleAspectRatio)
        if let scopedKey, !scopedKey.isEmpty, let hit = cache.palette(forKey: scopedKey) {
            return hit
        }
        let palette = extract(from: cgImage, visibleAspectRatio: normalizedVisibleAspectRatio(visibleAspectRatio))
        if let scopedKey, !scopedKey.isEmpty {
            cache.store(palette, forKey: scopedKey)
        }
        return palette
    }

    /// 在并发执行器上异步提取封面/图标调色板，不阻塞 `@MainActor`。
    @concurrent
    public static func extractAsync(
        from cgImage: CGImage,
        cacheKey: String?,
        visibleAspectRatio: Double? = nil,
        cache: CoverAmbientPaletteCache = .shared
    ) async -> CoverAmbientPalette {
        extract(from: cgImage, cacheKey: cacheKey, visibleAspectRatio: visibleAspectRatio, cache: cache)
    }
}

/// 封面与小组图标共享的有界 `Mutex` LRU 氛围调色板缓存：
/// 同时维护规范资源键主索引与 `subjectId` 二级索引，支持进页首帧零白闪同步解析。
public final class CoverAmbientPaletteCache: Sendable {
    public static let shared = CoverAmbientPaletteCache(capacity: 128)

    private struct LRUStorage<Key: Hashable & Sendable, Value: Sendable>: Sendable {
        struct Node: Sendable {
            var value: Value
            var prev: Key?
            var next: Key?
        }

        let capacity: Int
        var nodes: [Key: Node] = [:]
        var head: Key?
        var tail: Key?

        mutating func get(_ key: Key) -> Value? {
            guard let node = nodes[key] else { return nil }
            moveToTail(key)
            return node.value
        }

        mutating func set(_ value: Value, for key: Key) {
            guard capacity > 0 else { return }
            if var existing = nodes[key] {
                existing.value = value
                nodes[key] = existing
                moveToTail(key)
                return
            }
            let node = Node(value: value, prev: tail, next: nil)
            if let currentTail = tail {
                nodes[currentTail]?.next = key
            } else {
                head = key
            }
            tail = key
            nodes[key] = node

            while nodes.count > capacity, let oldest = head {
                remove(oldest)
            }
        }

        mutating func clear() {
            nodes.removeAll()
            head = nil
            tail = nil
        }

        private mutating func moveToTail(_ key: Key) {
            guard key != tail, let node = nodes[key] else { return }
            if let prev = node.prev {
                nodes[prev]?.next = node.next
            } else {
                head = node.next
            }
            if let next = node.next {
                nodes[next]?.prev = node.prev
            }
            nodes[key]?.prev = tail
            nodes[key]?.next = nil
            if let currentTail = tail {
                nodes[currentTail]?.next = key
            } else {
                head = key
            }
            tail = key
        }

        private mutating func remove(_ key: Key) {
            guard let node = nodes.removeValue(forKey: key) else { return }
            if let prev = node.prev {
                nodes[prev]?.next = node.next
            } else {
                head = node.next
            }
            if let next = node.next {
                nodes[next]?.prev = node.prev
            } else {
                tail = node.prev
            }
        }
    }

    private struct SubjectEntry: Sendable {
        let palette: CoverAmbientPalette
        let canonicalKey: String?
    }

    private struct State: Sendable {
        var byKey: LRUStorage<String, CoverAmbientPalette>
        var bySubjectId: LRUStorage<Int, SubjectEntry>

        init(capacity: Int) {
            self.byKey = LRUStorage(capacity: capacity)
            self.bySubjectId = LRUStorage(capacity: capacity)
        }
    }

    private let state: Mutex<State>

    public init(capacity: Int = 128) {
        self.state = Mutex(State(capacity: max(0, capacity)))
    }

    public func palette(forKey key: String) -> CoverAmbientPalette? {
        guard !key.isEmpty else { return nil }
        return state.withLock { $0.byKey.get(key) }
    }

    public func palette(forSubjectId subjectId: Int) -> CoverAmbientPalette? {
        state.withLock { $0.bySubjectId.get(subjectId)?.palette }
    }

    public func store(_ palette: CoverAmbientPalette, forKey key: String?, subjectId: Int? = nil) {
        let normalizedKey = key.flatMap { $0.isEmpty ? nil : $0 }
        state.withLock { state in
            if let normalizedKey {
                state.byKey.set(palette, for: normalizedKey)
            }
            if let subjectId {
                state.bySubjectId.set(
                    SubjectEntry(palette: palette, canonicalKey: normalizedKey),
                    for: subjectId
                )
            }
        }
    }

    /// 进页首帧零白闪同步解析：依次查按 `visibleAspectRatio` 分桶的规范资源键、校验过资源键一致性的 `subjectId` 二级索引（仅默认竖屏比例），
    /// 若未命中则从已解码内存位图同步按实际可视比例采样（约 0.2ms）并回填对应缓存槽。
    public func resolveImmediate(
        canonicalKey: String?,
        candidateURLs: [URL] = [],
        subjectId: Int? = nil,
        visibleAspectRatio: Double? = nil,
        imageCache: DecodedImageMemoryCache = .shared
    ) -> CoverAmbientPalette? {
        let scopedKey = CoverAmbientPalette.aspectScopedCacheKey(
            canonicalKey: canonicalKey,
            visibleAspectRatio: visibleAspectRatio
        )
        let usesDefaultAspect = CoverAmbientPalette.isDefaultHeroAspectRatio(visibleAspectRatio)
        if let hit = state.withLock({ state -> CoverAmbientPalette? in
            if let scopedKey, let byKey = state.byKey.get(scopedKey) {
                if usesDefaultAspect, let subjectId {
                    state.bySubjectId.set(
                        SubjectEntry(palette: byKey, canonicalKey: scopedKey),
                        for: subjectId
                    )
                }
                return byKey
            }
            if usesDefaultAspect, let subjectId, let bySubject = state.bySubjectId.get(subjectId) {
                let keyMatches = scopedKey == nil
                    || bySubject.canonicalKey == nil
                    || bySubject.canonicalKey == scopedKey
                if keyMatches {
                    if let scopedKey, bySubject.canonicalKey == nil {
                        state.byKey.set(bySubject.palette, for: scopedKey)
                        state.bySubjectId.set(
                            SubjectEntry(palette: bySubject.palette, canonicalKey: scopedKey),
                            for: subjectId
                        )
                    }
                    return bySubject.palette
                }
            }
            return nil
        }) {
            return hit
        }

        guard let cgImage = imageCache.firstCachedCGImage(matchingAnyOf: candidateURLs) else {
            return nil
        }
        let palette = CoverAmbientPalette.extract(
            from: cgImage,
            visibleAspectRatio: CoverAmbientPalette.normalizedVisibleAspectRatio(visibleAspectRatio)
        )
        store(palette, forKey: scopedKey, subjectId: usesDefaultAspect ? subjectId : nil)
        return palette
    }

    /// 结合 `MediaURLResolving` 同步解析原始封面的氛围调色板：
    /// 统一拼装原图、画质档位与缩略图候选列表，依次查缓存键、`subjectId` 索引与内存已解码位图。
    public func resolveImmediate(
        rawURL: String?,
        resolver: any MediaURLResolving,
        subjectId: Int? = nil,
        coverQuality: CoverQuality = .default,
        visibleAspectRatio: Double? = nil,
        imageCache: DecodedImageMemoryCache = .shared
    ) -> CoverAmbientPalette? {
        let canonicalKey = resolver.canonicalCoverKey(for: rawURL)
        var candidateURLs = resolver.thumbnailURLs(for: rawURL)
        if let heroURL = resolver.coverURL(raw: rawURL, quality: .original),
           !candidateURLs.contains(heroURL) {
            candidateURLs.insert(heroURL, at: 0)
        }
        if let qualityURL = resolver.coverURL(raw: rawURL, quality: coverQuality),
           !candidateURLs.contains(qualityURL) {
            candidateURLs.append(qualityURL)
        }
        return resolveImmediate(
            canonicalKey: canonicalKey,
            candidateURLs: candidateURLs,
            subjectId: subjectId,
            visibleAspectRatio: visibleAspectRatio,
            imageCache: imageCache
        )
    }

    public func removeAll() {
        state.withLock { state in
            state.byKey.clear()
            state.bySubjectId.clear()
        }
    }

    public var count: Int {
        state.withLock { $0.byKey.nodes.count }
    }
}

/// 隔离 120Hz 滚动偏移的轻量状态容器：仅由包裹 `ChogumiAmbientTopWashView` 的叶子视图读取 `scrollOffsetY`，
/// 防止滚动刷新顶浴时触发整页 `body` 重建。
@Observable
@MainActor
public final class ChogumiAmbientWashScrollModel {
    public var scrollOffsetY: CGFloat = 0

    public init(scrollOffsetY: CGFloat = 0) {
        self.scrollOffsetY = scrollOffsetY.isFinite ? scrollOffsetY : 0
    }

    public func update(scrollOffsetY next: CGFloat, maxTrackedOffset: CGFloat) {
        let limit = maxTrackedOffset.isFinite ? max(maxTrackedOffset, 0) : 0
        let clamped = next.isFinite ? min(next, limit) : 0
        let hitsBoundary = (clamped == 0 && scrollOffsetY != 0) || (clamped == limit && scrollOffsetY != limit)
        if hitsBoundary || abs(clamped - scrollOffsetY) > 0.5 {
            scrollOffsetY = clamped
        }
    }
}

/// 视口贴顶（`y = 0`）氛围溶底背景：覆盖状态栏、导航栏与页头区域，下拉贴顶延展、上滑平滑淡退回画布，
/// 彻底消除 `ScrollView` 内挂渐变导致的导航栏白块与横切线。
public struct ChogumiAmbientTopWashView: View {
    public let palette: CoverAmbientPalette
    public let scrollOffsetY: CGFloat
    public let baseHeight: CGFloat
    public let fadeDistance: CGFloat

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        palette: CoverAmbientPalette,
        scrollOffsetY: CGFloat,
        baseHeight: CGFloat = 340,
        fadeDistance: CGFloat = 220
    ) {
        self.palette = palette
        self.scrollOffsetY = scrollOffsetY
        self.baseHeight = baseHeight
        self.fadeDistance = fadeDistance
    }

    public var body: some View {
        let clampedOffset = scrollOffsetY.isFinite ? scrollOffsetY : 0
        let pullDown = max(0, -clampedOffset)
        let scrollUp = max(0, clampedOffset)
        let effectiveHeight = max(baseHeight, 120) + pullDown
        let fadeRatio = min(max(scrollUp / max(fadeDistance, 1), 0), 1)
        let washOpacity = 1.0 - Double(fadeRatio)

        let crest = palette.crestColor(for: colorScheme)
        let seam = palette.seamColor(for: colorScheme)
        let afterglow = palette.afterglowColor(for: colorScheme)

        ZStack(alignment: .top) {
            ChogumiColors.canvas

            LinearGradient(
                stops: [
                    .init(color: crest.opacity(colorScheme == .dark ? 0.92 : 0.86), location: 0.0),
                    .init(color: seam.opacity(colorScheme == .dark ? 0.68 : 0.62), location: 0.48),
                    .init(color: afterglow.opacity(colorScheme == .dark ? 0.28 : 0.26), location: 0.80),
                    .init(color: ChogumiColors.canvas.opacity(0), location: 1.0),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: effectiveHeight)
            .offset(y: -scrollUp * 0.45)
            .opacity(washOpacity)
            .animation(
                reduceMotion ? nil : .easeOut(duration: 0.28),
                value: palette
            )
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

/// 个人主页半屏以上沉浸式头像衍生环境背板（物理 `y = 0` 全幅浸透）：
/// 覆盖状态栏、透明顶栏、居中头像区与方案 B 液态玻璃磁贴行，并柔和延展至下半屏同心生涯背板顶端后消散回归画布底色，
/// 使液态玻璃磁贴自然折射并承接头像环境色调，避免在白底/纯黑底上孤立突兀。
public struct ChogumiProfileAmbientBackdrop: View {
    public let palette: CoverAmbientPalette
    public let coverageRatio: CGFloat

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        palette: CoverAmbientPalette,
        coverageRatio: CGFloat = 0.68
    ) {
        self.palette = palette
        self.coverageRatio = min(max(coverageRatio, 0.50), 0.85)
    }

    public var body: some View {
        let isDark = colorScheme == .dark
        let primary = palette.profileGlowPrimary(for: colorScheme)
        let secondary = palette.profileGlowSecondary(for: colorScheme)
        let afterglow = palette.afterglowColor(for: colorScheme)

        GeometryReader { proxy in
            let height = max(proxy.size.height, 400)
            let washHeight = height * coverageRatio

            ZStack(alignment: .top) {
                ChogumiColors.canvas

                LinearGradient(
                    stops: [
                        .init(color: primary.opacity(isDark ? 0.96 : 0.94), location: 0.00),
                        .init(color: primary.opacity(isDark ? 0.84 : 0.82), location: 0.34),
                        .init(color: secondary.opacity(isDark ? 0.72 : 0.70), location: 0.62),
                        .init(color: afterglow.opacity(isDark ? 0.34 : 0.36), location: 0.84),
                        .init(color: ChogumiColors.canvas.opacity(0), location: 1.00),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: washHeight)

                RadialGradient(
                    stops: [
                        .init(color: primary.opacity(isDark ? 0.64 : 0.56), location: 0.00),
                        .init(color: secondary.opacity(isDark ? 0.38 : 0.34), location: 0.54),
                        .init(color: ChogumiColors.canvas.opacity(0), location: 1.00),
                    ],
                    center: UnitPoint(x: 0.5, y: 0.24),
                    startRadius: 12,
                    endRadius: max(proxy.size.width * 0.92, washHeight * 0.74)
                )
                .frame(height: washHeight)
            }
            .animation(
                reduceMotion ? nil : .easeOut(duration: 0.32),
                value: palette
            )
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
