import ChogumiModel
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

// MARK: - 色彩体系

/// 单个外观（浅色或深色）的完整语义色彩阶：集中收口画布、表面层级、墨色、描边、强调色、
/// 语义状态色、收藏五态色与组件复用色，供默认主题与未来自定义主题统一驱动全应用。
public struct ChogumiThemeColorRamp: Sendable, Equatable, Hashable {
    // MARK: 表面层级
    public var canvas: Color.Resolved
    public var elevated: Color.Resolved
    public var surface: Color.Resolved
    public var surfaceRaised: Color.Resolved

    // MARK: 墨色与描边
    public var inkPrimary: Color.Resolved
    public var inkSecondary: Color.Resolved
    public var inkTertiary: Color.Resolved
    public var strokeSubtle: Color.Resolved
    public var strokeStrong: Color.Resolved

    // MARK: 强调色
    public var accent: Color.Resolved
    public var accentSoft: Color.Resolved
    public var onAccent: Color.Resolved

    // MARK: 语义状态色
    public var positive: Color.Resolved
    public var positiveSoft: Color.Resolved
    public var warning: Color.Resolved
    public var warningSoft: Color.Resolved
    public var danger: Color.Resolved
    public var dangerSoft: Color.Resolved
    public var info: Color.Resolved
    public var infoSoft: Color.Resolved

    // MARK: 评分与收藏五态语义色
    public var ratingStar: Color.Resolved
    public var collectionDoing: Color.Resolved
    public var collectionDone: Color.Resolved
    public var collectionWish: Color.Resolved
    public var collectionOnHold: Color.Resolved
    public var collectionDropped: Color.Resolved

    // MARK: 封面角标、进度条与组件复用色
    public var coverBadgeSurface: Color.Resolved
    public var coverBadgeBorder: Color.Resolved
    public var coverBadgeForeground: Color.Resolved
    public var coverBadgeHighlightSurface: Color.Resolved
    public var gaugeBacklogTop: Color.Resolved
    public var gaugeBacklogBottom: Color.Resolved
    public var bbCodeMaskFill: Color.Resolved
    public var posterFallbackSurface: Color.Resolved
    public var captchaPaperBacking: Color.Resolved
    public var wireframeHatch: Color.Resolved
    public var skeletonFill: Color.Resolved

    public init(
        canvas: Color.Resolved,
        elevated: Color.Resolved,
        surface: Color.Resolved,
        surfaceRaised: Color.Resolved,
        inkPrimary: Color.Resolved,
        inkSecondary: Color.Resolved,
        inkTertiary: Color.Resolved,
        strokeSubtle: Color.Resolved,
        strokeStrong: Color.Resolved,
        accent: Color.Resolved,
        accentSoft: Color.Resolved,
        onAccent: Color.Resolved,
        positive: Color.Resolved,
        positiveSoft: Color.Resolved,
        warning: Color.Resolved,
        warningSoft: Color.Resolved,
        danger: Color.Resolved,
        dangerSoft: Color.Resolved,
        info: Color.Resolved,
        infoSoft: Color.Resolved,
        ratingStar: Color.Resolved,
        collectionDoing: Color.Resolved,
        collectionDone: Color.Resolved,
        collectionWish: Color.Resolved,
        collectionOnHold: Color.Resolved,
        collectionDropped: Color.Resolved,
        coverBadgeSurface: Color.Resolved,
        coverBadgeBorder: Color.Resolved,
        coverBadgeForeground: Color.Resolved,
        coverBadgeHighlightSurface: Color.Resolved,
        gaugeBacklogTop: Color.Resolved,
        gaugeBacklogBottom: Color.Resolved,
        bbCodeMaskFill: Color.Resolved,
        posterFallbackSurface: Color.Resolved,
        captchaPaperBacking: Color.Resolved,
        wireframeHatch: Color.Resolved,
        skeletonFill: Color.Resolved
    ) {
        self.canvas = canvas
        self.elevated = elevated
        self.surface = surface
        self.surfaceRaised = surfaceRaised
        self.inkPrimary = inkPrimary
        self.inkSecondary = inkSecondary
        self.inkTertiary = inkTertiary
        self.strokeSubtle = strokeSubtle
        self.strokeStrong = strokeStrong
        self.accent = accent
        self.accentSoft = accentSoft
        self.onAccent = onAccent
        self.positive = positive
        self.positiveSoft = positiveSoft
        self.warning = warning
        self.warningSoft = warningSoft
        self.danger = danger
        self.dangerSoft = dangerSoft
        self.info = info
        self.infoSoft = infoSoft
        self.ratingStar = ratingStar
        self.collectionDoing = collectionDoing
        self.collectionDone = collectionDone
        self.collectionWish = collectionWish
        self.collectionOnHold = collectionOnHold
        self.collectionDropped = collectionDropped
        self.coverBadgeSurface = coverBadgeSurface
        self.coverBadgeBorder = coverBadgeBorder
        self.coverBadgeForeground = coverBadgeForeground
        self.coverBadgeHighlightSurface = coverBadgeHighlightSurface
        self.gaugeBacklogTop = gaugeBacklogTop
        self.gaugeBacklogBottom = gaugeBacklogBottom
        self.bbCodeMaskFill = bbCodeMaskFill
        self.posterFallbackSurface = posterFallbackSurface
        self.captchaPaperBacking = captchaPaperBacking
        self.wireframeHatch = wireframeHatch
        self.skeletonFill = skeletonFill
    }

    /// 构造标准 sRGB `Color.Resolved`（通道值 `0...255`）。
    public static func srgb(
        red: Float,
        green: Float,
        blue: Float,
        opacity: Float = 1.0
    ) -> Color.Resolved {
        Color.Resolved(
            colorSpace: .sRGB,
            red: red / 255.0,
            green: green / 255.0,
            blue: blue / 255.0,
            opacity: opacity
        )
    }

    /// 默认浅色外观色阶：温润日光中性画布配沉静钴蓝强调色。
    public static let defaultLight = ChogumiThemeColorRamp(
        canvas: srgb(red: 247, green: 246, blue: 243),
        elevated: srgb(red: 255, green: 255, blue: 255),
        surface: srgb(red: 239, green: 237, blue: 232),
        surfaceRaised: srgb(red: 229, green: 226, blue: 219),
        inkPrimary: srgb(red: 22, green: 25, blue: 31),
        inkSecondary: srgb(red: 85, green: 93, blue: 107),
        inkTertiary: srgb(red: 128, green: 136, blue: 150),
        strokeSubtle: srgb(red: 22, green: 25, blue: 31, opacity: 0.10),
        strokeStrong: srgb(red: 22, green: 25, blue: 31, opacity: 0.18),
        accent: srgb(red: 47, green: 93, blue: 168),
        accentSoft: srgb(red: 47, green: 93, blue: 168, opacity: 0.12),
        onAccent: srgb(red: 255, green: 255, blue: 255),
        positive: srgb(red: 38, green: 122, blue: 87),
        positiveSoft: srgb(red: 38, green: 122, blue: 87, opacity: 0.12),
        warning: srgb(red: 181, green: 107, blue: 23),
        warningSoft: srgb(red: 181, green: 107, blue: 23, opacity: 0.14),
        danger: srgb(red: 193, green: 59, blue: 59),
        dangerSoft: srgb(red: 193, green: 59, blue: 59, opacity: 0.12),
        info: srgb(red: 46, green: 111, blue: 142),
        infoSoft: srgb(red: 46, green: 111, blue: 142, opacity: 0.12),
        ratingStar: srgb(red: 228, green: 158, blue: 22),
        collectionDoing: srgb(red: 47, green: 93, blue: 168),
        collectionDone: srgb(red: 38, green: 122, blue: 87),
        collectionWish: srgb(red: 186, green: 114, blue: 24),
        collectionOnHold: srgb(red: 104, green: 108, blue: 120),
        collectionDropped: srgb(red: 184, green: 62, blue: 62),
        coverBadgeSurface: srgb(red: 18, green: 18, blue: 22, opacity: 0.72),
        coverBadgeBorder: srgb(red: 255, green: 255, blue: 255, opacity: 0.22),
        coverBadgeForeground: srgb(red: 255, green: 255, blue: 255),
        coverBadgeHighlightSurface: srgb(red: 47, green: 93, blue: 168, opacity: 0.90),
        gaugeBacklogTop: Color.Resolved(colorSpace: .sRGB, red: 1.0, green: 0.72, blue: 0.18, opacity: 1.0),
        gaugeBacklogBottom: Color.Resolved(colorSpace: .sRGB, red: 1.0, green: 0.624, blue: 0.039, opacity: 1.0),
        bbCodeMaskFill: Color.Resolved(colorSpace: .sRGB, red: 0.33, green: 0.33, blue: 0.33, opacity: 1.0),
        posterFallbackSurface: srgb(red: 22, green: 25, blue: 31, opacity: 0.08),
        captchaPaperBacking: srgb(red: 247, green: 246, blue: 243),
        wireframeHatch: srgb(red: 22, green: 25, blue: 31, opacity: 0.06),
        skeletonFill: srgb(red: 22, green: 25, blue: 31, opacity: 0.08)
    )

    /// 默认深色外观色阶：纯黑 `#000000` 主画布配中性炭黑表面（`#141416`/`#1C1C1E`/`#2A2A2E`），杜绝冷蓝灰偏色。
    public static let defaultDark = ChogumiThemeColorRamp(
        canvas: srgb(red: 0, green: 0, blue: 0),
        elevated: srgb(red: 20, green: 20, blue: 22),
        surface: srgb(red: 28, green: 28, blue: 30),
        surfaceRaised: srgb(red: 42, green: 42, blue: 46),
        inkPrimary: srgb(red: 245, green: 245, blue: 247),
        inkSecondary: srgb(red: 152, green: 152, blue: 157),
        inkTertiary: srgb(red: 99, green: 99, blue: 102),
        strokeSubtle: srgb(red: 255, green: 255, blue: 255, opacity: 0.10),
        strokeStrong: srgb(red: 255, green: 255, blue: 255, opacity: 0.18),
        accent: srgb(red: 110, green: 158, blue: 235),
        accentSoft: srgb(red: 110, green: 158, blue: 235, opacity: 0.16),
        onAccent: srgb(red: 12, green: 12, blue: 14),
        positive: srgb(red: 90, green: 199, blue: 151),
        positiveSoft: srgb(red: 90, green: 199, blue: 151, opacity: 0.16),
        warning: srgb(red: 232, green: 168, blue: 75),
        warningSoft: srgb(red: 232, green: 168, blue: 75, opacity: 0.18),
        danger: srgb(red: 238, green: 109, blue: 109),
        dangerSoft: srgb(red: 238, green: 109, blue: 109, opacity: 0.16),
        info: srgb(red: 103, green: 180, blue: 214),
        infoSoft: srgb(red: 103, green: 180, blue: 214, opacity: 0.16),
        ratingStar: srgb(red: 248, green: 194, blue: 66),
        collectionDoing: srgb(red: 64, green: 120, blue: 208),
        collectionDone: srgb(red: 46, green: 148, blue: 106),
        collectionWish: srgb(red: 206, green: 132, blue: 34),
        collectionOnHold: srgb(red: 122, green: 126, blue: 138),
        collectionDropped: srgb(red: 204, green: 76, blue: 76),
        coverBadgeSurface: srgb(red: 16, green: 16, blue: 20, opacity: 0.76),
        coverBadgeBorder: srgb(red: 255, green: 255, blue: 255, opacity: 0.20),
        coverBadgeForeground: srgb(red: 255, green: 255, blue: 255),
        coverBadgeHighlightSurface: srgb(red: 64, green: 120, blue: 208, opacity: 0.92),
        gaugeBacklogTop: Color.Resolved(colorSpace: .sRGB, red: 1.0, green: 0.72, blue: 0.18, opacity: 1.0),
        gaugeBacklogBottom: Color.Resolved(colorSpace: .sRGB, red: 1.0, green: 0.624, blue: 0.039, opacity: 1.0),
        bbCodeMaskFill: Color.Resolved(colorSpace: .sRGB, red: 0.38, green: 0.38, blue: 0.40, opacity: 1.0),
        posterFallbackSurface: Color.Resolved(colorSpace: .sRGB, red: 0.12, green: 0.12, blue: 0.13, opacity: 1.0),
        captchaPaperBacking: srgb(red: 247, green: 246, blue: 243),
        wireframeHatch: srgb(red: 255, green: 255, blue: 255, opacity: 0.07),
        skeletonFill: srgb(red: 255, green: 255, blue: 255, opacity: 0.09)
    )
}

/// 成对浅色/深色主题色板：注入 `@Environment(\.chogumiThemePalette)` 后，
/// 全应用所有 `ChogumiColors.*` 令牌自动实时切换，无需修改业务视图代码。
public struct ChogumiThemePalette: Sendable, Equatable, Hashable {
    public var light: ChogumiThemeColorRamp
    public var dark: ChogumiThemeColorRamp

    public init(light: ChogumiThemeColorRamp, dark: ChogumiThemeColorRamp) {
        self.light = light
        self.dark = dark
    }

    /// 默认主题色板。
    public static let `default` = ChogumiThemePalette(
        light: .defaultLight,
        dark: .defaultDark
    )

    /// 按当前外观返回对应色阶。
    public func ramp(for colorScheme: ColorScheme) -> ChogumiThemeColorRamp {
        colorScheme == .dark ? dark : light
    }

    /// 10 套手工精选主题色板：浅色恒保暖中性纸面 `#F7F6F3`，深色恒保纯黑画布 `#000000` 与中性炭黑表面，
    /// 全部强调色与前景色在浅深两态下均满足 WCAG >= 4.5:1 对比度。
    public static func preset(_ preset: ThemePreset) -> ChogumiThemePalette {
        switch preset {
        case .cobalt:
            return .default
        case .mono:
            return withAccent(
                light: ChogumiThemeColorRamp.srgb(red: 22, green: 25, blue: 31),
                dark: ChogumiThemeColorRamp.srgb(red: 245, green: 245, blue: 247),
                onLightAccent: ChogumiThemeColorRamp.srgb(red: 255, green: 255, blue: 255),
                onDarkAccent: ChogumiThemeColorRamp.srgb(red: 18, green: 18, blue: 20)
            )
        case .ink:
            return withAccent(
                light: ChogumiThemeColorRamp.srgb(red: 40, green: 51, blue: 69),
                dark: ChogumiThemeColorRamp.srgb(red: 180, green: 190, blue: 206),
                onLightAccent: ChogumiThemeColorRamp.srgb(red: 251, green: 252, blue: 254),
                onDarkAccent: ChogumiThemeColorRamp.srgb(red: 24, green: 29, blue: 38)
            )
        case .cinnabar:
            return withAccent(
                light: ChogumiThemeColorRamp.srgb(red: 171, green: 51, blue: 31),
                dark: ChogumiThemeColorRamp.srgb(red: 255, green: 154, blue: 135),
                onLightAccent: ChogumiThemeColorRamp.srgb(red: 253, green: 249, blue: 244),
                onDarkAccent: ChogumiThemeColorRamp.srgb(red: 58, green: 9, blue: 2)
            )
        case .fuchsia:
            return withAccent(
                light: ChogumiThemeColorRamp.srgb(red: 161, green: 47, blue: 105),
                dark: ChogumiThemeColorRamp.srgb(red: 250, green: 157, blue: 196),
                onLightAccent: ChogumiThemeColorRamp.srgb(red: 254, green: 248, blue: 252),
                onDarkAccent: ChogumiThemeColorRamp.srgb(red: 61, green: 5, blue: 34)
            )
        case .violet:
            return withAccent(
                light: ChogumiThemeColorRamp.srgb(red: 93, green: 60, blue: 164),
                dark: ChogumiThemeColorRamp.srgb(red: 193, green: 176, blue: 254),
                onLightAccent: ChogumiThemeColorRamp.srgb(red: 251, green: 249, blue: 255),
                onDarkAccent: ChogumiThemeColorRamp.srgb(red: 35, green: 17, blue: 69)
            )
        case .indigo:
            return withAccent(
                light: ChogumiThemeColorRamp.srgb(red: 56, green: 91, blue: 189),
                dark: ChogumiThemeColorRamp.srgb(red: 160, green: 188, blue: 255),
                onLightAccent: ChogumiThemeColorRamp.srgb(red: 248, green: 250, blue: 254),
                onDarkAccent: ChogumiThemeColorRamp.srgb(red: 12, green: 28, blue: 79)
            )
        case .peacock:
            return withAccent(
                light: ChogumiThemeColorRamp.srgb(red: 6, green: 93, blue: 107),
                dark: ChogumiThemeColorRamp.srgb(red: 141, green: 201, blue: 214),
                onLightAccent: ChogumiThemeColorRamp.srgb(red: 244, green: 252, blue: 253),
                onDarkAccent: ChogumiThemeColorRamp.srgb(red: 2, green: 39, blue: 46)
            )
        case .pine:
            return withAccent(
                light: ChogumiThemeColorRamp.srgb(red: 14, green: 79, blue: 55),
                dark: ChogumiThemeColorRamp.srgb(red: 157, green: 202, blue: 179),
                onLightAccent: ChogumiThemeColorRamp.srgb(red: 253, green: 250, blue: 244),
                onDarkAccent: ChogumiThemeColorRamp.srgb(red: 8, green: 40, blue: 27)
            )
        case .mocha:
            return withAccent(
                light: ChogumiThemeColorRamp.srgb(red: 91, green: 62, blue: 49),
                dark: ChogumiThemeColorRamp.srgb(red: 210, green: 183, blue: 172),
                onLightAccent: ChogumiThemeColorRamp.srgb(red: 254, green: 249, blue: 244),
                onDarkAccent: ChogumiThemeColorRamp.srgb(red: 42, green: 27, blue: 21)
            )
        }
    }

    /// 计算两色 WCAG 2.1 对比度比值（供单测锁定全部主题配色 >= 4.5:1 可读性）。
    public static func contrastRatio(
        foreground: Color.Resolved,
        background: Color.Resolved
    ) -> Double {
        let l1 = relativeLuminance(of: foreground)
        let l2 = relativeLuminance(of: background)
        let lighter = max(l1, l2)
        let darker = min(l1, l2)
        return (lighter + 0.05) / (darker + 0.05)
    }

    /// 基于默认色板派生自定义强调色主题：自动推导浅深 `accentSoft`、高对比 `onAccent` 与封面高亮角标底色。
    public static func withAccent(
        light lightAccent: Color.Resolved,
        dark darkAccent: Color.Resolved,
        onLightAccent: Color.Resolved? = nil,
        onDarkAccent: Color.Resolved? = nil
    ) -> ChogumiThemePalette {
        var lightRamp = ChogumiThemeColorRamp.defaultLight
        lightRamp.accent = lightAccent
        lightRamp.accentSoft = withOpacity(lightAccent, opacity: 0.12)
        lightRamp.onAccent = onLightAccent ?? contrastForeground(for: lightAccent)
        lightRamp.coverBadgeHighlightSurface = withOpacity(lightAccent, opacity: 0.90)

        var darkRamp = ChogumiThemeColorRamp.defaultDark
        darkRamp.accent = darkAccent
        darkRamp.accentSoft = withOpacity(darkAccent, opacity: 0.16)
        darkRamp.onAccent = onDarkAccent ?? contrastForeground(for: darkAccent)
        darkRamp.coverBadgeHighlightSurface = withOpacity(darkAccent, opacity: 0.92)

        return ChogumiThemePalette(light: lightRamp, dark: darkRamp)
    }

    private static func withOpacity(_ color: Color.Resolved, opacity: Float) -> Color.Resolved {
        Color.Resolved(
            colorSpace: .sRGB,
            red: color.red,
            green: color.green,
            blue: color.blue,
            opacity: opacity
        )
    }

    private static func contrastForeground(for background: Color.Resolved) -> Color.Resolved {
        let luminance = relativeLuminance(of: background)
        if luminance > 0.22 {
            return ChogumiThemeColorRamp.srgb(red: 12, green: 12, blue: 14)
        }
        return ChogumiThemeColorRamp.srgb(red: 255, green: 255, blue: 255)
    }

    private static func relativeLuminance(of color: Color.Resolved) -> Double {
        func linearize(_ channel: Float) -> Double {
            let c = Double(min(max(channel, 0), 1))
            return c <= 0.03928 ? (c / 12.92) : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linearize(color.red)
            + 0.7152 * linearize(color.green)
            + 0.0722 * linearize(color.blue)
    }
}

public extension EnvironmentValues {
    /// 当前生效的主题色板；全应用 `ChogumiColors.*` 在解析期实时读取此色板与 `colorScheme`。
    @Entry var chogumiThemePalette: ChogumiThemePalette = .default
}

private enum ChogumiThemeColorRole: Hashable, Sendable {
    case canvas
    case elevated
    case surface
    case surfaceRaised
    case inkPrimary
    case inkSecondary
    case inkTertiary
    case strokeSubtle
    case strokeStrong
    case accent
    case accentSoft
    case onAccent
    case positive
    case positiveSoft
    case warning
    case warningSoft
    case danger
    case dangerSoft
    case info
    case infoSoft
    case ratingStar
    case collectionDoing
    case collectionDone
    case collectionWish
    case collectionOnHold
    case collectionDropped
    case coverBadgeSurface
    case coverBadgeBorder
    case coverBadgeForeground
    case coverBadgeHighlightSurface
    case gaugeBacklogTop
    case gaugeBacklogBottom
    case bbCodeMaskFill
    case posterFallbackSurface
    case captchaPaperBacking
    case wireframeHatch
    case skeletonFill

    func resolve(in ramp: ChogumiThemeColorRamp) -> Color.Resolved {
        switch self {
        case .canvas: ramp.canvas
        case .elevated: ramp.elevated
        case .surface: ramp.surface
        case .surfaceRaised: ramp.surfaceRaised
        case .inkPrimary: ramp.inkPrimary
        case .inkSecondary: ramp.inkSecondary
        case .inkTertiary: ramp.inkTertiary
        case .strokeSubtle: ramp.strokeSubtle
        case .strokeStrong: ramp.strokeStrong
        case .accent: ramp.accent
        case .accentSoft: ramp.accentSoft
        case .onAccent: ramp.onAccent
        case .positive: ramp.positive
        case .positiveSoft: ramp.positiveSoft
        case .warning: ramp.warning
        case .warningSoft: ramp.warningSoft
        case .danger: ramp.danger
        case .dangerSoft: ramp.dangerSoft
        case .info: ramp.info
        case .infoSoft: ramp.infoSoft
        case .ratingStar: ramp.ratingStar
        case .collectionDoing: ramp.collectionDoing
        case .collectionDone: ramp.collectionDone
        case .collectionWish: ramp.collectionWish
        case .collectionOnHold: ramp.collectionOnHold
        case .collectionDropped: ramp.collectionDropped
        case .coverBadgeSurface: ramp.coverBadgeSurface
        case .coverBadgeBorder: ramp.coverBadgeBorder
        case .coverBadgeForeground: ramp.coverBadgeForeground
        case .coverBadgeHighlightSurface: ramp.coverBadgeHighlightSurface
        case .gaugeBacklogTop: ramp.gaugeBacklogTop
        case .gaugeBacklogBottom: ramp.gaugeBacklogBottom
        case .bbCodeMaskFill: ramp.bbCodeMaskFill
        case .posterFallbackSurface: ramp.posterFallbackSurface
        case .captchaPaperBacking: ramp.captchaPaperBacking
        case .wireframeHatch: ramp.wireframeHatch
        case .skeletonFill: ramp.skeletonFill
        }
    }
}

private struct AdaptiveColorProvider: ShapeStyle, Hashable, Sendable {
    enum Source: Hashable, Sendable {
        case palette(ChogumiThemeColorRole)
        case fixed(light: Color.Resolved, dark: Color.Resolved)
    }

    let source: Source

    func resolve(in environment: EnvironmentValues) -> Color.Resolved {
        switch source {
        case .palette(let role):
            let ramp = environment.chogumiThemePalette.ramp(for: environment.colorScheme)
            return role.resolve(in: ramp)
        case .fixed(let light, let dark):
            return environment.colorScheme == .dark ? dark : light
        }
    }
}

/// Chogumi iOS 的语义色彩表：全部语义令牌经 `@Environment(\.chogumiThemePalette)` 与 `colorScheme` 动态解析。
/// 默认浅色采用克制的暖中性日光面，深色采用纯黑 `#000000` 画布配中性炭黑抬升表面（严禁深色夜蓝灰偏色）。
public enum ChogumiColors {
    private static func themed(_ role: ChogumiThemeColorRole) -> Color {
        Color(AdaptiveColorProvider(source: .palette(role)))
    }

    /// 按当前外观自动解析浅色与深色 sRGB 颜色（适用于非主题色阶的独立双色值）。
    public static func dynamic(light: Color.Resolved, dark: Color.Resolved) -> Color {
        Color(AdaptiveColorProvider(source: .fixed(light: light, dark: dark)))
    }

    #if canImport(UIKit)
    private static func uiColor(from resolved: Color.Resolved) -> UIColor {
        UIColor(
            red: CGFloat(resolved.red),
            green: CGFloat(resolved.green),
            blue: CGFloat(resolved.blue),
            alpha: CGFloat(resolved.opacity)
        )
    }

    /// 供 UIKit 宿主容器直接挂载的动态画布底色（浅色 `#F7F6F3`，深色纯黑 `#000000`，随特征集合实时切换）。
    public static var uiCanvas: UIColor {
        UIColor { traits in
            let ramp = ChogumiThemePalette.default.ramp(
                for: traits.userInterfaceStyle == .dark ? .dark : .light
            )
            return uiColor(from: ramp.canvas)
        }
    }

    /// 供 UIKit 侧滑宿主容器边缘线使用的动态分隔描边色（随浅深外观实时切换）。
    public static var uiSidebarDivider: UIColor {
        UIColor { traits in
            if traits.userInterfaceStyle == .dark {
                return UIColor(white: 1.0, alpha: 0.12)
            }
            return uiColor(from: ChogumiThemePalette.default.light.strokeSubtle)
        }
    }

    /// 供 UIKit 原生底栏等宿主视图实时同步主题强调色的动态 `UIColor`。
    public static func uiAccent(in palette: ChogumiThemePalette) -> UIColor {
        UIColor { traits in
            let ramp = palette.ramp(
                for: traits.userInterfaceStyle == .dark ? .dark : .light
            )
            return uiColor(from: ramp.accent)
        }
    }
    #endif

    // MARK: 表面层级

    /// 页面主画布底色：浅色暖中性 `#F7F6F3`，深色纯黑 `#000000`。
    public static let canvas = themed(.canvas)

    /// 抬升容器底色（卡片、表单分组、悬浮条）：深色中性炭黑 `#141416`。
    public static let elevated = themed(.elevated)

    /// 常规次级表面（内嵌区域、骨架底层、空态画框）：深色中性炭黑 `#1C1C1E`。
    public static let surface = themed(.surface)

    /// 高一层级表面（选中底、按压态或次级控件底）：深色中性深灰 `#2A2A2E`。
    public static let surfaceRaised = themed(.surfaceRaised)

    // MARK: 墨色与描边

    /// 一级文字与主要图标。
    public static let inkPrimary = themed(.inkPrimary)

    /// 次级文字、副标题与元信息。
    public static let inkSecondary = themed(.inkSecondary)

    /// 三级弱提示、占位与弱标签。
    public static let inkTertiary = themed(.inkTertiary)

    /// 细分隔线与 1px 高光结构描边。
    public static let strokeSubtle = themed(.strokeSubtle)

    /// 强分隔线、强调描边与选中态轮廓。
    public static let strokeStrong = themed(.strokeStrong)

    // MARK: 强调与语义状态

    /// 克制的强调色，用于关键交互与当前焦点。
    public static let accent = themed(.accent)

    /// 柔和强调底色，用于轻度高亮区域。
    public static let accentSoft = themed(.accentSoft)

    /// 强调色表面上的高对比前景。
    public static let onAccent = themed(.onAccent)

    /// 正向状态（已看、完成、确认）。
    public static let positive = themed(.positive)

    /// 柔和正向底色。
    public static let positiveSoft = themed(.positiveSoft)

    /// 提醒与待定状态（搁置、即将播出、需留意）。
    public static let warning = themed(.warning)

    /// 柔和提醒底色。
    public static let warningSoft = themed(.warningSoft)

    /// 失败、告警与破坏性操作。
    public static let danger = themed(.danger)

    /// 柔和告警底色。
    public static let dangerSoft = themed(.dangerSoft)

    /// 信息提示与连载活跃态。
    public static let info = themed(.info)

    /// 柔和信息底色。
    public static let infoSoft = themed(.infoSoft)

    // MARK: 评分与收藏五态语义色

    /// 公共评分与我的评分使用的暖金星标色。
    public static let ratingStar = themed(.ratingStar)

    /// 「在看 / 在读 / 在听 / 在玩」收藏语义实底色。
    public static let collectionDoing = themed(.collectionDoing)

    /// 「看过 / 读过 / 听过 / 玩过」收藏语义实底色。
    public static let collectionDone = themed(.collectionDone)

    /// 「想看 / 想读 / 想听 / 想玩」收藏语义实底色。
    public static let collectionWish = themed(.collectionWish)

    /// 「搁置」收藏语义实底色。
    public static let collectionOnHold = themed(.collectionOnHold)

    /// 「抛弃」收藏语义实底色。
    public static let collectionDropped = themed(.collectionDropped)

    /// 收藏五态统一语义实底色映射。
    public static func collectionColor(for type: CollectionType) -> Color {
        switch type {
        case .doing: collectionDoing
        case .done: collectionDone
        case .wish: collectionWish
        case .onHold: collectionOnHold
        case .dropped: collectionDropped
        case .unknown: inkTertiary
        }
    }

    /// 暗底海报叠字卡片（每日放送海报墙、探索页焦点卡等）统一护读暗幕基色。
    public static let coverScrimBacking = dynamic(
        light: ChogumiThemeColorRamp.srgb(red: 16, green: 18, blue: 22),
        dark: ChogumiThemeColorRamp.srgb(red: 12, green: 12, blue: 14)
    )

    // MARK: 封面角标、进度条与组件复用色

    /// 封面光学暗玻璃角标护读底色。
    public static let coverBadgeSurface = themed(.coverBadgeSurface)

    /// 封面角标 `0.5pt` 细亮高光描边色。
    public static let coverBadgeBorder = themed(.coverBadgeBorder)

    /// 封面角标高对比前景文字与图标色。
    public static let coverBadgeForeground = themed(.coverBadgeForeground)

    /// 封面高亮角标（如「本作」）的强调护读底色。
    public static let coverBadgeHighlightSurface = themed(.coverBadgeHighlightSurface)

    /// 章节进度尺已播未看琥珀高光顶部色。
    public static let gaugeBacklogTop = themed(.gaugeBacklogTop)

    /// 章节进度尺已播未看琥珀高光底部与发光色。
    public static let gaugeBacklogBottom = themed(.gaugeBacklogBottom)

    /// BBCode `[mask]` 剧透隐藏态遮罩块填充色。
    public static let bbCodeMaskFill = themed(.bbCodeMaskFill)

    /// 作品海报加载中与缺省态的中性兜底色。
    public static let posterFallbackSurface = themed(.posterFallbackSurface)

    /// 账号密码登录图片验证码的恒定纸白衬底色（深色下保持可读对比）。
    public static let captchaPaperBacking = themed(.captchaPaperBacking)

    // MARK: 占位与线框辅助

    /// 空态微缩线框的 45° 斜线纹路色。
    public static let wireframeHatch = themed(.wireframeHatch)

    /// 骨架占位块的柔和填充色。
    public static let skeletonFill = themed(.skeletonFill)
}

/// 深色模式纯黑画布顶部灵动岛中性环境微光参数（在屏幕上半部 1/3–1/2 顺滑过渡至纯黑 `#000000`）。
public enum ChogumiDarkAmbientHalo {
    public nonisolated static let washEndLocation: Double = 0.50
    public nonisolated static let islandCenter = UnitPoint(x: 0.5, y: 0.02)
    public nonisolated static let islandEndRadiusFraction: CGFloat = 0.44
    public nonisolated static let washTopOpacity: Double = 0.072
    public nonisolated static let islandPeakOpacity: Double = 0.108
}

/// 深色模式顶部灵动岛中性环境微光叠层（在屏幕上半部 1/3–1/2 顺滑过渡至 `.clear`）。
public struct ChogumiDarkAmbientHaloOverlay: View {
    public init() {}

    public var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(
                stops: [
                    .init(color: .white.opacity(ChogumiDarkAmbientHalo.washTopOpacity), location: 0.00),
                    .init(color: .white.opacity(0.056), location: 0.16),
                    .init(color: .white.opacity(0.034), location: 0.30),
                    .init(color: .white.opacity(0.013), location: 0.42),
                    .init(color: .clear, location: ChogumiDarkAmbientHalo.washEndLocation),
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            EllipticalGradient(
                stops: [
                    .init(color: .white.opacity(ChogumiDarkAmbientHalo.islandPeakOpacity), location: 0.00),
                    .init(color: .white.opacity(0.064), location: 0.28),
                    .init(color: .white.opacity(0.020), location: 0.62),
                    .init(color: .clear, location: 1.00),
                ],
                center: ChogumiDarkAmbientHalo.islandCenter,
                startRadiusFraction: 0.0,
                endRadiusFraction: ChogumiDarkAmbientHalo.islandEndRadiusFraction
            )
        }
    }
}

/// 全应用统一的页面底层画布：浅色保持暖中性日光画布，深色采用纯黑 `#000000` 底并叠加顶部灵动岛中性环境微光。
public struct ChogumiCanvasBackdrop: View {
    @Environment(\.colorScheme) private var colorScheme

    public init() {}

    public var body: some View {
        ZStack(alignment: .top) {
            ChogumiColors.canvas

            if colorScheme == .dark {
                ChogumiDarkAmbientHaloOverlay()
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

public extension View {
    /// 为整页视图挂载统一底色画布（浅色 `#F7F6F3`，深色纯黑 `#000000` + 顶部灵动岛中性环境微光）。
    func chogumiCanvasBackground() -> some View {
        background {
            ChogumiCanvasBackdrop()
        }
    }
}

// MARK: - 字阶体系

/// 语义化动态字阶（全部基于系统 Dynamic Type `.default` 字体族，随系统字号缩放，严禁使用 `.rounded`）。
public enum ChogumiTypography {
    /// 舞台主标题（全幅头图主角名、页面大标题）。
    public static let heroTitle: Font = .system(.title, design: .default, weight: .bold)
    /// 导航栏居中标题与顶栏跳转胶囊文字（对齐 iOS 原生 `.inline` 导航栏 `.headline` 字阶，全应用顶栏文字唯一常数）。
    public static let navigationTitle: Font = .system(.headline, design: .default, weight: .semibold)
    /// 页面与状态/面板主标题。
    public static let pageTitle: Font = .system(.title2, design: .default, weight: .semibold)
    /// 区块标题（详细资料、章节、参与作品、失败提示标题等）。
    public static let sectionTitle: Font = .system(.title3, design: .default, weight: .semibold)
    /// 列表项与卡片主标题。
    public static let cardTitle: Font = .system(.headline, design: .default, weight: .semibold)
    /// 长篇阅读正文与输入框。
    public static let bodyReading: Font = .system(.body, design: .default, weight: .regular)
    /// 常规正文、简介与状态说明文案。
    public static let body: Font = .system(.subheadline, design: .default, weight: .regular)
    /// 元信息（日期、集数、类型、辅助说明）。
    public static let meta: Font = .system(.footnote, design: .default, weight: .regular)
    /// 组件内短标签与轻徽标。
    public static let badge: Font = .system(.caption, design: .default, weight: .medium)
    /// 等宽数字徽标与动态变化中的计数，避免数字跳宽。
    public static let numericBadge: Font = .system(.caption, design: .default, weight: .semibold).monospacedDigit()
    /// 评论、吐槽、单集与角色页贴贴气泡上的独立计数字阶，与 `numericBadge` 分离管理。
    public static let reactionCount: Font = .system(.footnote, design: .default, weight: .semibold).monospacedDigit()
    /// 关键进度或统计数字，采用等宽数字排齐。
    public static let numericStat: Font = .system(.title3, design: .default, weight: .semibold).monospacedDigit()

    // MARK: 按钮与控件字阶

    /// 主操作按钮文案（`>= 44pt` 胶囊主 CTA）。
    public static let actionPrimary: Font = .system(.callout, design: .default, weight: .semibold)
    /// 次级操作按钮与菜单行文案（`36pt` 视觉胶囊，`>= 44pt` 命中热区）。
    public static let actionSecondary: Font = .system(.subheadline, design: .default, weight: .medium)
    /// 紧凑进度胶囊与横幅内操作文案（如 `+1`、横幅重试）。
    public static let actionCompact: Font = .system(.caption, design: .default, weight: .semibold).monospacedDigit()

    // MARK: 桌面与锁屏小组件字阶（全部沿用 `.default` 系统动态字阶，严禁 `.rounded`）

    /// 小组件大号主计数（如「待看」中尺寸剩余集数）。
    public static let widgetCount: Font = .system(.largeTitle, design: .default, weight: .bold).monospacedDigit()
    /// 小组件紧凑主计数（如「待看」小/大尺寸剩余集数）。
    public static let widgetCompactCount: Font = .system(.title2, design: .default, weight: .bold).monospacedDigit()
    /// 锁屏圆形小组件中心数字。
    public static let widgetAccessoryCount: Font = .system(.title3, design: .default, weight: .bold).monospacedDigit()
    /// 「放送」小组件大号日期数字。
    public static let widgetDayNumber: Font = .system(.largeTitle, design: .default, weight: .semibold).monospacedDigit()
    /// 小组件主标签（「待看」「放送」）。
    public static let widgetLabel: Font = .system(.footnote, design: .default, weight: .semibold)
    /// 小组件行主标题。
    public static let widgetRowTitle: Font = .system(.subheadline, design: .default, weight: .semibold)
    /// 小组件行副标题与集数说明。
    public static let widgetRowSubtitle: Font = .system(.caption, design: .default, weight: .regular)
    /// 小组件分组眉标（「今天更新」「可以补」）。
    public static let widgetSectionHeader: Font = .system(.caption2, design: .default, weight: .semibold)
}

// MARK: - 间距体系（4pt 网格）

/// 全应用统一的 4pt 网格间距与内边距尺度，避免各组件手写魔数。
public enum ChogumiSpacing {
    public static let xxs: CGFloat = 4
    public static let xs: CGFloat = 8
    public static let sm: CGFloat = 12
    public static let md: CGFloat = 16
    public static let lg: CGFloat = 20
    public static let xl: CGFloat = 24
    public static let xxl: CGFloat = 32
    public static let xxxl: CGFloat = 40
}

// MARK: - 控件与状态几何尺度

/// 全应用统一的按钮尺寸、状态视觉徽标与文案宽度规范，消除各页面手写尺寸漂移。
public enum ChogumiControlMetrics {
    public static let primaryButtonMinHeight: CGFloat = 44
    public static let primaryButtonMinWidth: CGFloat = 148
    public static let primaryButtonHorizontalPadding: CGFloat = ChogumiSpacing.xl
    public static let primaryButtonVerticalPadding: CGFloat = ChogumiSpacing.xs
    public static let secondaryButtonMinHeight: CGFloat = 36
    public static let secondaryButtonHitHeight: CGFloat = 44
    public static let secondaryButtonHorizontalPadding: CGFloat = ChogumiSpacing.md
    public static let secondaryButtonVerticalPadding: CGFloat = ChogumiSpacing.xs
    public static let stateVisualCircleSize: CGFloat = 64
    public static let stateCopyMaxWidth: CGFloat = 280
    public static let circularIconSide: CGFloat = 44
    public static let searchCloseCircleSide: CGFloat = 48
    public static let wireframeSize = CGSize(width: 160, height: 120)
    public static let wireframeThumbnailSide: CGFloat = ChogumiSpacing.xl
    public static let strokeHairlineWidth: CGFloat = 0.75
    public static let strokeBorderWidth: CGFloat = 1
    public static let noticeDefaultBottomInset: CGFloat = ChogumiSpacing.sm
    public static let noticeBannerMinRetryHeight: CGFloat = ChogumiSpacing.xxl
    public static let noticeBannerDismissSide: CGFloat = ChogumiSpacing.xxl
    public static let noticeBannerTintOpacity: Double = 0.12
    public static let pressedButtonScale: CGFloat = 0.97
    public static let pressedButtonOpacity: Double = 0.88
    public static let reducedMotionPressedButtonOpacity: Double = 0.78
    public static let disabledButtonOpacity: Double = 0.45
    public static let skeletonHeadingWidth: CGFloat = 120
    public static let skeletonHeadingHeight: CGFloat = ChogumiSpacing.lg
    public static let skeletonBodyHeight: CGFloat = ChogumiSpacing.md
    public static let skeletonTrailingLineWidth: CGFloat = 200
    public static let expandingMenuMinWidth: CGFloat = 196
    public static let expandingMenuMaxWidth: CGFloat = 260
    public static let expandingMenuIconWidth: CGFloat = ChogumiSpacing.lg
    public static let expandingMenuRevealOffset: CGFloat = ChogumiSpacing.xs

    // MARK: 今日 / 进度 / 搜索共享几何尺度

    public static let todayCompactPillSize = CGSize(width: 74, height: 26)
    public static let progressListPillSize = CGSize(width: 90, height: 28)
    public static let gridPlusOnePillSize = CGSize(width: 42, height: 24)
    public static let toWatchActionPillHeight: CGFloat = 28
    public static let toWatchPosterWidth: CGFloat = 138
    public static let toWatchPosterHeight: CGFloat = 184
    public static let schedulePosterWidth: CGFloat = 100
    public static let schedulePosterHeight: CGFloat = 133
    public static let scheduleDotSize: CGFloat = 10
    public static let scheduleAxisHeight: CGFloat = 2
    public static let scheduleAxisRowHeight: CGFloat = 18
    public static let friendStackedAvatarSize: CGFloat = 24
    public static let friendStackedAvatarStrokeWidth: CGFloat = 2
    public static let friendCardPosterWidth: CGFloat = 114
    public static let friendCardPosterHeight: CGFloat = 158
    public static let continueRowPosterSize = CGSize(width: 48, height: 68)
    public static let alsoDoingRowPosterSize = CGSize(width: 38, height: 52)
    public static let progressListPosterSize = CGSize(width: 72, height: 102)
    public static let wheelCapsuleHeight: CGFloat = 36
    /// 全应用统一的屏幕左边缘右滑触发区宽度（个人面板拉开与搜索浮层右滑返回共用）。
    public static let screenEdgeSwipeWidth: CGFloat = 28
    public static let collectionSheetPosterSize = CGSize(width: 48, height: 66)
    public static let collectionStateSegmentMinHeight: CGFloat = 48
    public static let ratingTrackHeight: CGFloat = 44
    public static let ratingBarActiveHeight: CGFloat = 22
    public static let ratingBarInactiveHeight: CGFloat = 11
}

/// 屏幕左边缘系统/侧栏手势与页面主体横向手势的空间分区策略，避免壳层侧滑抢占中部手势。
public enum ChogumiEdgeSwipePolicy {
    /// 侧栏已展开或处于开合动画途中时保持可随时接管；完全关闭静止时仅接收左边缘 `edgeWidth` 内的触点。
    public nonisolated static func shouldReceiveEdgeOpenTouch(
        isSwipeEnabled: Bool,
        containerWidth: CGFloat,
        isOpen: Bool,
        currentProgress: CGFloat,
        locationX: CGFloat,
        edgeWidth: CGFloat = ChogumiControlMetrics.screenEdgeSwipeWidth
    ) -> Bool {
        guard isSwipeEnabled, containerWidth > 0, locationX.isFinite else { return false }
        if isOpen || currentProgress > 0.02 {
            return true
        }
        return locationX <= edgeWidth
    }

    /// 页面主体横向手势仅接收左边缘触发区之外（`> edgeWidth`）的触点，与左边缘拉开侧栏严格互补。
    public nonisolated static func shouldReceiveContentHorizontalTouch(
        isEnabled: Bool,
        locationX: CGFloat,
        edgeWidth: CGFloat = ChogumiControlMetrics.screenEdgeSwipeWidth
    ) -> Bool {
        guard isEnabled, locationX.isFinite else { return false }
        return locationX > edgeWidth
    }
}

// MARK: - 圆角体系

/// 基于 4pt 网格的连续曲率圆角尺度与同心圆角推导。
public enum ChogumiRadius {
    public static let xs: CGFloat = 4
    public static let sm: CGFloat = 8
    public static let md: CGFloat = 12
    public static let lg: CGFloat = 16
    public static let xl: CGFloat = 20
    public static let xxl: CGFloat = 24

    /// 按同心圆角规则推导内层圆角：`max(4, outer - padding)`。
    public static func concentric(outer: CGFloat, padding: CGFloat) -> CGFloat {
        guard outer.isFinite, padding.isFinite else { return xs }
        return max(xs, outer - padding)
    }
}

/// 连续曲率（squircle）圆角矩形，支持 `strokeBorder` 内缩并保持同心减径。
public struct ChogumiCornerShape: InsettableShape, Sendable, Equatable {
    public let radius: CGFloat
    private let insetAmount: CGFloat

    public init(radius: CGFloat) {
        self.radius = radius.isFinite ? max(0, radius) : 0
        self.insetAmount = 0
    }

    private init(radius: CGFloat, insetAmount: CGFloat) {
        self.radius = radius
        self.insetAmount = insetAmount
    }

    public func path(in rect: CGRect) -> Path {
        let insetRect = rect.insetBy(dx: insetAmount, dy: insetAmount)
        let effectiveRadius = max(0, radius - insetAmount)
        return RoundedRectangle(cornerRadius: effectiveRadius, style: .continuous).path(in: insetRect)
    }

    public func inset(by amount: CGFloat) -> ChogumiCornerShape {
        ChogumiCornerShape(radius: radius, insetAmount: insetAmount + amount)
    }
}

// MARK: - 动效体系

/// 按动效角色区分的曲线与减弱动态回落策略，不以单一全局缓动覆盖所有交互。
public enum ChogumiMotion {
    /// 页面或面板入场：快起长收（cubic-bezier(0.32, 0.72, 0, 1)）。
    public static let enter: Animation = .timingCurve(0.32, 0.72, 0.0, 1.0, duration: 0.42)
    /// 轻点落位小元素：强减速（cubic-bezier(0.22, 1, 0.36, 1)）。
    public static let tapPlace: Animation = .timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.32)
    /// 微雕键帽实体按压顺滑微缩与物理下沉（120ms 强收敛）。
    public static let keycapPress: Animation = .easeOut(duration: 0.12)
    /// 元素离场：加速收起。
    public static let exit: Animation = .easeIn(duration: 0.22)
    /// 指示条与原位切换：平滑对称。
    public static let indicator: Animation = .easeInOut(duration: 0.40)
    /// 分段指示条与滑块切签阻尼弹簧（中途连点保留瞬时速度）。
    public static let indicatorSpring: Animation = .spring(response: 0.28, dampingFraction: 0.86)
    /// 底部液态玻璃搜索胶囊自右向左无过冲伸展弹簧。
    public static let glassExpandSpring: Animation = .spring(duration: 0.36, bounce: 0.0)
    /// 勾选、徽标等小尺寸确认态（≤64pt）：轻微回弹。
    public static let badgePop: Animation = .spring(response: 0.32, dampingFraction: 0.68)
    /// 手势松手归位：阻尼弹簧。
    public static let releaseSpring: Animation = .spring(response: 0.38, dampingFraction: 0.82)
    /// 横向滚轮胶囊连续滑动与松手落位阻尼弹簧。
    public static let wheelSlide: Animation = .spring(response: 0.36, dampingFraction: 0.86)
    /// 进度条与连续旋转指示器：线性匀速。
    public static let linearProgress: Animation = .linear(duration: 0.25)
    /// 章节键帽四态底层平滑交叉渐变（120Hz GPU 透明度溶合）。
    public static let episodeSurfaceCrossfade: Animation = .timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.24)
    /// 页内全屏舞台与多分区内容原位交叉淡变（与 `episodeSurfaceCrossfade` 共享 0.24s 曲线）。
    public static let stageCrossfade: Animation = episodeSurfaceCrossfade
    /// 章节前进推进微弹确认：带轻度弹性回弹。
    public static let episodeAdvancePop: Animation = .spring(response: 0.31, dampingFraction: 0.62)
    /// 章节后退回退复位：临界阻尼平滑落位，零庆祝回弹。
    public static let episodeRetractSettle: Animation = .timingCurve(0.20, 0.92, 0.30, 1.0, duration: 0.27)
    /// 章节横轨前进左移跟随。
    public static let episodeRailPanForward: Animation = .timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.37)
    /// 章节横轨后退右移回中（更克制平稳的倒带节奏）。
    public static let episodeRailPanBackward: Animation = .timingCurve(0.25, 0.94, 0.30, 1.0, duration: 0.40)
    /// 章节看完反向波浪庆祝微跃。
    public static let episodeWaveBump: Animation = .spring(response: 0.36, dampingFraction: 0.66)

    /// 减弱动态模式下的克制淡变时长（150ms）。
    public static let reducedCrossFadeDuration: Double = 0.15

    /// 减弱动态模式下的标准淡变回落。
    public static let reducedCrossFade: Animation = .easeOut(duration: reducedCrossFadeDuration)

    /// 列表与卡片错峰入场延迟；减弱动态开启或索引非正时直接归零。
    public static func staggerDelay(
        index: Int,
        reducedMotion: Bool,
        step: Double = 0.03,
        maxDelay: Double = 0.30
    ) -> Double {
        guard !reducedMotion, index > 0, step.isFinite, maxDelay.isFinite else {
            return 0
        }
        let safeStep = max(0, step)
        let safeCap = max(0, maxDelay)
        return min(Double(index) * safeStep, safeCap)
    }

    /// 结合系统「减弱动态效果」解析最终动画：开启时返回 0.15s 轻淡变或 `nil` 即时切换。
    public static func resolved(
        _ animation: Animation?,
        reducedMotion: Bool,
        allowCrossFade: Bool = true
    ) -> Animation? {
        guard let animation else { return nil }
        guard reducedMotion else { return animation }
        return allowCrossFade ? reducedCrossFade : nil
    }
}

// MARK: - 章节键帽四态色彩令牌

/// 单个章节微雕键帽视觉态的完整色彩组（顶底填充、顶底斜边、外描边、文字与阴影色）。
public struct ChogumiEpisodeKeycapColorSet: Sendable, Equatable {
    public let topFill: Color
    public let bottomFill: Color
    public let topBevel: Color
    public let bottomShade: Color
    public let border: Color
    public let codeColor: Color
    public let titleColor: Color
    public let metaColor: Color
    public let shadowColor: Color

    public init(
        topFill: Color,
        bottomFill: Color,
        topBevel: Color,
        bottomShade: Color,
        border: Color,
        codeColor: Color,
        titleColor: Color,
        metaColor: Color,
        shadowColor: Color
    ) {
        self.topFill = topFill
        self.bottomFill = bottomFill
        self.topBevel = topBevel
        self.bottomShade = bottomShade
        self.border = border
        self.codeColor = codeColor
        self.titleColor = titleColor
        self.metaColor = metaColor
        self.shadowColor = shadowColor
    }
}

/// 章节键帽四态浅深双色 sRGB 色彩令牌单一真源（已看、下一话、已播未看、未播）。
public enum ChogumiEpisodeKeycapColors {
    public enum State: Sendable, Equatable, Hashable, CaseIterable {
        case watched
        case next
        case aired
        case unaired
    }

    private static func srgb(_ r: Double, _ g: Double, _ b: Double, opacity: Double = 1.0) -> Color {
        Color(.sRGB, red: r / 255.0, green: g / 255.0, blue: b / 255.0, opacity: opacity)
    }

    public static let watchedLight = ChogumiEpisodeKeycapColorSet(
        topFill: srgb(234, 243, 238),
        bottomFill: srgb(222, 236, 229),
        topBevel: Color.white.opacity(0.92),
        bottomShade: Color.black.opacity(0.04),
        border: srgb(38, 122, 87, opacity: 0.18),
        codeColor: srgb(29, 107, 74),
        titleColor: srgb(31, 45, 39),
        metaColor: srgb(75, 112, 96),
        shadowColor: Color.black.opacity(0.04)
    )

    public static let watchedDark = ChogumiEpisodeKeycapColorSet(
        topFill: srgb(23, 34, 28),
        bottomFill: srgb(17, 26, 22),
        topBevel: Color.white.opacity(0.10),
        bottomShade: Color.black.opacity(0.45),
        border: srgb(90, 199, 151, opacity: 0.24),
        codeColor: srgb(108, 212, 167),
        titleColor: srgb(230, 240, 235),
        metaColor: srgb(124, 163, 146),
        shadowColor: Color.black.opacity(0.24)
    )

    public static let nextLight = ChogumiEpisodeKeycapColorSet(
        topFill: srgb(54, 102, 181),
        bottomFill: srgb(39, 81, 153),
        topBevel: Color.white.opacity(0.30),
        bottomShade: Color.black.opacity(0.20),
        border: srgb(29, 61, 118, opacity: 0.35),
        codeColor: Color.white,
        titleColor: Color.white,
        metaColor: Color.white.opacity(0.78),
        shadowColor: srgb(47, 93, 168, opacity: 0.26)
    )

    public static let nextDark = ChogumiEpisodeKeycapColorSet(
        topFill: srgb(65, 118, 204),
        bottomFill: srgb(47, 93, 168),
        topBevel: Color.white.opacity(0.28),
        bottomShade: Color.black.opacity(0.35),
        border: srgb(138, 180, 248, opacity: 0.32),
        codeColor: Color.white,
        titleColor: Color.white,
        metaColor: Color.white.opacity(0.80),
        shadowColor: srgb(77, 132, 222, opacity: 0.28)
    )

    public static let airedLight = ChogumiEpisodeKeycapColorSet(
        topFill: srgb(255, 255, 255),
        bottomFill: srgb(245, 244, 240),
        topBevel: Color.white,
        bottomShade: Color.black.opacity(0.04),
        border: srgb(22, 25, 31, opacity: 0.09),
        codeColor: srgb(22, 25, 31),
        titleColor: srgb(22, 25, 31),
        metaColor: srgb(128, 136, 150),
        shadowColor: Color.black.opacity(0.06)
    )

    public static let airedDark = ChogumiEpisodeKeycapColorSet(
        topFill: srgb(34, 34, 38),
        bottomFill: srgb(24, 24, 27),
        topBevel: Color.white.opacity(0.13),
        bottomShade: Color.black.opacity(0.48),
        border: Color.white.opacity(0.10),
        codeColor: srgb(245, 245, 247),
        titleColor: srgb(229, 229, 234),
        metaColor: srgb(142, 142, 147),
        shadowColor: Color.black.opacity(0.32)
    )

    public static let unairedLight = ChogumiEpisodeKeycapColorSet(
        topFill: srgb(239, 237, 232, opacity: 0.68),
        bottomFill: srgb(239, 237, 232, opacity: 0.68),
        topBevel: Color.clear,
        bottomShade: Color.clear,
        border: srgb(22, 25, 31, opacity: 0.07),
        codeColor: srgb(152, 160, 172),
        titleColor: srgb(152, 160, 172),
        metaColor: srgb(152, 160, 172),
        shadowColor: Color.clear
    )

    public static let unairedDark = ChogumiEpisodeKeycapColorSet(
        topFill: srgb(16, 16, 18),
        bottomFill: srgb(16, 16, 18),
        topBevel: Color.clear,
        bottomShade: Color.clear,
        border: Color.white.opacity(0.06),
        codeColor: srgb(90, 90, 96),
        titleColor: srgb(90, 90, 96),
        metaColor: srgb(90, 90, 96),
        shadowColor: Color.clear
    )

    public static func colors(for state: State, colorScheme: ColorScheme) -> ChogumiEpisodeKeycapColorSet {
        let isDark = colorScheme == .dark
        switch state {
        case .watched:
            return isDark ? watchedDark : watchedLight
        case .next:
            return isDark ? nextDark : nextLight
        case .aired:
            return isDark ? airedDark : airedLight
        case .unaired:
            return isDark ? unairedDark : unairedLight
        }
    }
}

/// 章节推进（翡翠充能）与回退（暖琥珀退潮）专属过渡色令牌组，横轨与 5 列网格唯一真源。
public struct ChogumiEpisodeWashColorSet: Sendable, Equatable {
    public let startFill: Color
    public let endFill: Color
    public let border: Color
    public let glow: Color
    public let sweep: Color

    public init(
        startFill: Color,
        endFill: Color,
        border: Color,
        glow: Color,
        sweep: Color
    ) {
        self.startFill = startFill
        self.endFill = endFill
        self.border = border
        self.glow = glow
        self.sweep = sweep
    }
}

/// 章节双色过渡层（前进翡翠 vs 后退暖琥珀）浅深 sRGB 色彩单一真源。
public enum ChogumiEpisodeFeedbackColors {
    public enum Direction: Sendable, Equatable, Hashable {
        case advance
        case retract
    }

    private static func srgb(_ r: Double, _ g: Double, _ b: Double, opacity: Double = 1.0) -> Color {
        Color(.sRGB, red: r / 255.0, green: g / 255.0, blue: b / 255.0, opacity: opacity)
    }

    public static let advanceLight = ChogumiEpisodeWashColorSet(
        startFill: srgb(24, 168, 108, opacity: 0.44),
        endFill: srgb(52, 199, 138, opacity: 0.28),
        border: srgb(22, 152, 96, opacity: 0.72),
        glow: srgb(24, 168, 108, opacity: 0.28),
        sweep: Color.white.opacity(0.42)
    )

    public static let advanceDark = ChogumiEpisodeWashColorSet(
        startFill: srgb(64, 214, 148, opacity: 0.42),
        endFill: srgb(45, 184, 122, opacity: 0.24),
        border: srgb(102, 230, 174, opacity: 0.78),
        glow: srgb(72, 218, 152, opacity: 0.32),
        sweep: Color.white.opacity(0.36)
    )

    public static let retractLight = ChogumiEpisodeWashColorSet(
        startFill: srgb(224, 146, 30, opacity: 0.34),
        endFill: srgb(240, 176, 72, opacity: 0.18),
        border: srgb(204, 128, 18, opacity: 0.64),
        glow: srgb(217, 137, 22, opacity: 0.22),
        sweep: srgb(245, 184, 65, opacity: 0.36)
    )

    public static let retractDark = ChogumiEpisodeWashColorSet(
        startFill: srgb(245, 180, 62, opacity: 0.38),
        endFill: srgb(226, 146, 36, opacity: 0.20),
        border: srgb(252, 198, 92, opacity: 0.72),
        glow: srgb(245, 180, 62, opacity: 0.28),
        sweep: srgb(245, 184, 65, opacity: 0.36)
    )

    public static func wash(for direction: Direction, colorScheme: ColorScheme) -> ChogumiEpisodeWashColorSet {
        let isDark = colorScheme == .dark
        switch direction {
        case .advance:
            return isDark ? advanceDark : advanceLight
        case .retract:
            return isDark ? retractDark : retractLight
        }
    }
}

// MARK: - 肖像与头像回退双色调色板（全应用单一真源）

/// 角色纹章与无图圆形头像回退共用的确定性 6 组双色调色板。
public enum ChogumiPortraitCrestPalette {
    public struct TonePair: Sendable, Equatable, Hashable {
        public let primary: AmbientRGB
        public let secondary: AmbientRGB

        public init(primary: AmbientRGB, secondary: AmbientRGB) {
            self.primary = primary
            self.secondary = secondary
        }
    }

    public nonisolated static let tonePairs: [TonePair] = [
        TonePair(
            primary: AmbientRGB(r: 0.30, g: 0.45, b: 0.62),
            secondary: AmbientRGB(r: 0.56, g: 0.72, b: 0.86)
        ),
        TonePair(
            primary: AmbientRGB(r: 0.22, g: 0.48, b: 0.46),
            secondary: AmbientRGB(r: 0.48, g: 0.72, b: 0.68)
        ),
        TonePair(
            primary: AmbientRGB(r: 0.58, g: 0.40, b: 0.25),
            secondary: AmbientRGB(r: 0.80, g: 0.62, b: 0.44)
        ),
        TonePair(
            primary: AmbientRGB(r: 0.32, g: 0.42, b: 0.30),
            secondary: AmbientRGB(r: 0.58, g: 0.68, b: 0.54)
        ),
        TonePair(
            primary: AmbientRGB(r: 0.44, g: 0.34, b: 0.52),
            secondary: AmbientRGB(r: 0.68, g: 0.56, b: 0.76)
        ),
        TonePair(
            primary: AmbientRGB(r: 0.48, g: 0.34, b: 0.32),
            secondary: AmbientRGB(r: 0.74, g: 0.56, b: 0.52)
        ),
    ]

    /// 按确定性种子选取主副双色调，跨启动稳定不抖动。
    public nonisolated static func tonePair(seed: Int) -> TonePair {
        tonePairs[CharacterPortraitCrest.toneIndex(seed: seed, count: tonePairs.count)]
    }

    /// 供紧凑圆形头像占位使用的主色调。
    public nonisolated static func primaryColor(seed: Int) -> Color {
        tonePair(seed: seed).primary.color
    }

    /// 为无立绘角色/人物生成与纹章同色系的柔和顶部氛围调色板（深色末端归零至纯黑 `#000000`）。
    public nonisolated static func ambientPalette(seed: Int) -> CoverAmbientPalette {
        let pair = tonePair(seed: seed)
        return CoverAmbientPalette(
            darkCrest: AmbientRGB.lerp(pair.primary, AmbientRGB(r: 0.14, g: 0.14, b: 0.15), t: 0.32),
            darkSeam: AmbientRGB.lerp(pair.primary, AmbientRGB(r: 0.05, g: 0.05, b: 0.06), t: 0.68),
            darkAfterglow: AmbientRGB(r: 0, g: 0, b: 0),
            lightCrest: AmbientRGB.lerp(pair.secondary, AmbientRGB(r: 0.94, g: 0.94, b: 0.92), t: 0.55),
            lightSeam: AmbientRGB.lerp(pair.secondary, AmbientRGB(r: 0.96, g: 0.96, b: 0.94), t: 0.78),
            lightAfterglow: AmbientRGB(r: 247.0 / 255.0, g: 246.0 / 255.0, b: 243.0 / 255.0)
        )
    }
}

// MARK: - 全应用唯一自适应流式折行布局

/// 标签、贴贴芯片与制作人员胶囊共用的水平自动折行布局：行内垂直居中对齐，并将过宽单项钳制在容器最大宽度内。
public struct ChogumiFlowLayout: Layout {
    public let horizontalSpacing: CGFloat
    public let verticalSpacing: CGFloat

    public init(
        horizontalSpacing: CGFloat = ChogumiSpacing.xs,
        verticalSpacing: CGFloat = ChogumiSpacing.xs
    ) {
        self.horizontalSpacing = horizontalSpacing
        self.verticalSpacing = verticalSpacing
    }

    private struct PlacedRow {
        var indices: [Int] = []
        var sizes: [CGSize] = []
        var height: CGFloat = 0
    }

    public func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        let maxWidth = resolvedMaxWidth(from: proposal.width)
        let rows = buildRows(subviews: subviews, maxWidth: maxWidth)
        let totalHeight = rows.enumerated().reduce(CGFloat.zero) { partial, entry in
            partial + entry.element.height + (entry.offset > 0 ? verticalSpacing : 0)
        }
        let widest = rows.map { row in
            row.sizes.enumerated().reduce(CGFloat.zero) { acc, pair in
                acc + pair.element.width + (pair.offset > 0 ? horizontalSpacing : 0)
            }
        }.max() ?? 0
        let finalWidth: CGFloat = if let proposedWidth = proposal.width, proposedWidth.isFinite {
            max(0, proposedWidth)
        } else {
            widest
        }
        return CGSize(width: finalWidth, height: totalHeight)
    }

    public func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        let maxWidth = bounds.width > 0 ? bounds.width : resolvedMaxWidth(from: proposal.width)
        let rows = buildRows(subviews: subviews, maxWidth: maxWidth)
        var cursorY = bounds.minY

        for (rowOffset, row) in rows.enumerated() {
            if rowOffset > 0 {
                cursorY += verticalSpacing
            }
            var cursorX = bounds.minX
            for (idxInRow, subviewIndex) in row.indices.enumerated() {
                let itemSize = row.sizes[idxInRow]
                let itemY = cursorY + (row.height - itemSize.height) * 0.5
                subviews[subviewIndex].place(
                    at: CGPoint(x: cursorX, y: itemY),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(itemSize)
                )
                cursorX += itemSize.width + horizontalSpacing
            }
            cursorY += row.height
        }
    }

    private func resolvedMaxWidth(from width: CGFloat?) -> CGFloat {
        guard let width, width.isFinite, width > 0 else { return .infinity }
        return width
    }

    private func buildRows(subviews: Subviews, maxWidth: CGFloat) -> [PlacedRow] {
        var rows: [PlacedRow] = []
        var current = PlacedRow()
        var currentWidth: CGFloat = 0
        let itemProposal = ProposedViewSize(width: maxWidth.isFinite ? maxWidth : nil, height: nil)

        for (index, subview) in subviews.enumerated() {
            let raw = subview.sizeThatFits(itemProposal)
            let clampedWidth = maxWidth.isFinite ? min(raw.width, maxWidth) : raw.width
            let size = CGSize(width: clampedWidth, height: raw.height)
            let candidateWidth = current.indices.isEmpty ? size.width : currentWidth + horizontalSpacing + size.width

            if !current.indices.isEmpty, maxWidth.isFinite, candidateWidth > maxWidth {
                rows.append(current)
                current = PlacedRow(indices: [index], sizes: [size], height: size.height)
                currentWidth = size.width
            } else {
                current.indices.append(index)
                current.sizes.append(size)
                current.height = max(current.height, size.height)
                currentWidth = candidateWidth
            }
        }
        if !current.indices.isEmpty {
            rows.append(current)
        }
        return rows
    }
}

// MARK: - 原生 SwiftUI 比例横条与争议度标尺（零 Canvas、零 GeometryReader）

/// 原生胶囊比例条：经确定性 `Layout` 在单帧内完成轨道与填充几何计算，适配 `HStack` 弹性宽度。
public struct ChogumiHorizontalProportionBar: View {
    public let fraction: Double
    public let trackColor: Color
    public let fillColor: Color
    public let trackHeight: CGFloat
    public let minFillWidth: CGFloat
    public let containerHeight: CGFloat

    public init(
        fraction: Double,
        trackColor: Color = ChogumiColors.surface,
        fillColor: Color = ChogumiColors.accent.opacity(0.80),
        trackHeight: CGFloat = 10,
        minFillWidth: CGFloat = 0,
        containerHeight: CGFloat = 16
    ) {
        self.fraction = fraction
        self.trackColor = trackColor
        self.fillColor = fillColor
        self.trackHeight = max(1, trackHeight)
        self.minFillWidth = max(0, minFillWidth)
        self.containerHeight = max(max(1, trackHeight), containerHeight)
    }

    public nonisolated static func resolvedFillWidth(
        trackWidth: CGFloat,
        fraction: Double,
        minFillWidth: CGFloat = 0
    ) -> CGFloat {
        guard trackWidth.isFinite, trackWidth > 0 else { return 0 }
        let clamped = fraction.isFinite ? min(max(fraction, 0), 1) : 0
        let safeMin = minFillWidth.isFinite ? max(0, minFillWidth) : 0
        if clamped <= 0, safeMin <= 0 {
            return 0
        }
        return min(trackWidth, max(safeMin, trackWidth * CGFloat(clamped)))
    }

    public var body: some View {
        ProportionBarLayout(
            fraction: fraction,
            trackHeight: trackHeight,
            minFillWidth: minFillWidth,
            containerHeight: containerHeight
        ) {
            Capsule()
                .fill(trackColor)

            Capsule()
                .fill(fillColor)
        }
    }

    private struct ProportionBarLayout: Layout {
        let fraction: Double
        let trackHeight: CGFloat
        let minFillWidth: CGFloat
        let containerHeight: CGFloat

        func sizeThatFits(
            proposal: ProposedViewSize,
            subviews: Subviews,
            cache: inout ()
        ) -> CGSize {
            let width: CGFloat = if let proposedWidth = proposal.width, proposedWidth.isFinite {
                max(0, proposedWidth)
            } else {
                120
            }
            return CGSize(width: width, height: containerHeight)
        }

        func placeSubviews(
            in bounds: CGRect,
            proposal: ProposedViewSize,
            subviews: Subviews,
            cache: inout ()
        ) {
            let trackY = bounds.midY - trackHeight * 0.5
            if subviews.indices.contains(0) {
                subviews[0].place(
                    at: CGPoint(x: bounds.minX, y: trackY),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(width: bounds.width, height: trackHeight)
                )
            }
            if subviews.indices.contains(1) {
                let fillWidth = ChogumiHorizontalProportionBar.resolvedFillWidth(
                    trackWidth: bounds.width,
                    fraction: fraction,
                    minFillWidth: minFillWidth
                )
                subviews[1].place(
                    at: CGPoint(x: bounds.minX, y: trackY),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(width: fillWidth, height: trackHeight)
                )
            }
        }
    }
}

/// 原生评分争议度连续刻度指针条：使用原生渐变 `Capsule` 轨道与双环 `Circle` 指针，零 `Canvas`、零 `GeometryReader`。
public struct ChogumiControversyGaugeBar: View {
    public let position: Double
    public let trackHeight: CGFloat
    public let knobDiameter: CGFloat
    public let knobBorderWidth: CGFloat
    public let containerHeight: CGFloat
    public let trackColors: [Color]
    public let knobFillColor: Color
    public let knobBorderColor: Color

    public init(
        position: Double,
        trackHeight: CGFloat = 10,
        knobDiameter: CGFloat = 16,
        knobBorderWidth: CGFloat = 2.5,
        containerHeight: CGFloat = 18,
        trackColors: [Color] = [
            ChogumiColors.positive.opacity(0.65),
            ChogumiColors.warning.opacity(0.75),
            ChogumiColors.danger.opacity(0.80),
        ],
        knobFillColor: Color = ChogumiColors.inkPrimary,
        knobBorderColor: Color = ChogumiColors.elevated
    ) {
        self.position = position
        self.trackHeight = max(1, trackHeight)
        self.knobDiameter = max(2, knobDiameter)
        self.knobBorderWidth = max(0, knobBorderWidth)
        self.containerHeight = max(max(trackHeight, knobDiameter), containerHeight)
        self.trackColors = trackColors
        self.knobFillColor = knobFillColor
        self.knobBorderColor = knobBorderColor
    }

    public nonisolated static func resolvedKnobOriginX(
        trackWidth: CGFloat,
        position: Double,
        knobDiameter: CGFloat
    ) -> CGFloat {
        guard trackWidth.isFinite, trackWidth > 0 else { return 0 }
        let safeDiameter = knobDiameter.isFinite ? max(0, knobDiameter) : 0
        let clampedPosition = position.isFinite ? min(max(position, 0), 1) : 0
        let center = trackWidth * CGFloat(clampedPosition)
        return min(max(0, center - safeDiameter * 0.5), max(0, trackWidth - safeDiameter))
    }

    public var body: some View {
        GaugeBarLayout(
            position: position,
            trackHeight: trackHeight,
            knobDiameter: knobDiameter,
            containerHeight: containerHeight
        ) {
            Capsule()
                .fill(
                    LinearGradient(
                        colors: trackColors,
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )

            Circle()
                .fill(knobFillColor)
                .overlay {
                    Circle()
                        .strokeBorder(knobBorderColor, lineWidth: knobBorderWidth)
                }
        }
    }

    private struct GaugeBarLayout: Layout {
        let position: Double
        let trackHeight: CGFloat
        let knobDiameter: CGFloat
        let containerHeight: CGFloat

        func sizeThatFits(
            proposal: ProposedViewSize,
            subviews: Subviews,
            cache: inout ()
        ) -> CGSize {
            let width: CGFloat = if let proposedWidth = proposal.width, proposedWidth.isFinite {
                max(0, proposedWidth)
            } else {
                180
            }
            return CGSize(width: width, height: containerHeight)
        }

        func placeSubviews(
            in bounds: CGRect,
            proposal: ProposedViewSize,
            subviews: Subviews,
            cache: inout ()
        ) {
            if subviews.indices.contains(0) {
                let trackY = bounds.midY - trackHeight * 0.5
                subviews[0].place(
                    at: CGPoint(x: bounds.minX, y: trackY),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(width: bounds.width, height: trackHeight)
                )
            }
            if subviews.indices.contains(1) {
                let knobX = ChogumiControversyGaugeBar.resolvedKnobOriginX(
                    trackWidth: bounds.width,
                    position: position,
                    knobDiameter: knobDiameter
                )
                let knobY = bounds.midY - knobDiameter * 0.5
                subviews[1].place(
                    at: CGPoint(x: bounds.minX + knobX, y: knobY),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(width: knobDiameter, height: knobDiameter)
                )
            }
        }
    }
}

// MARK: - 全应用唯一可折叠文本块

/// 按实际排版高度测量（`.onGeometryChange`）决定是否展示「展开 / 收起」的文本折叠原语，
/// 杜绝固定字数阈值误判并遵循 `ChogumiMotion.tapPlace` 与系统减弱动态设置。
public struct CollapsibleTextBlock: View {
    private static let truncationTolerance: CGFloat = 2

    public let text: String
    public let collapsedLineLimit: Int
    public let font: Font
    public let foregroundColor: Color
    public let lineSpacing: CGFloat
    public let expandLabel: String
    public let collapseLabel: String
    public let buttonAlignment: HorizontalAlignment
    public let rendersBBCode: Bool
    private let onResolveURLRoute: (@MainActor @Sendable (URL) -> InAppRoute?)?
    private let onOpenExternalURL: (@MainActor @Sendable (URL) -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isExpanded = false
    @State private var collapsedHeight: CGFloat = 0
    @State private var fullHeight: CGFloat = 0

    public init(
        text: String,
        collapsedLineLimit: Int = 3,
        font: Font = ChogumiTypography.body,
        foregroundColor: Color = ChogumiColors.inkSecondary,
        lineSpacing: CGFloat = ChogumiReadingMetrics.lineSpacing(for: .standard, role: .compact),
        expandLabel: String = "展开",
        collapseLabel: String = "收起",
        buttonAlignment: HorizontalAlignment = .trailing,
        rendersBBCode: Bool = false,
        onResolveURLRoute: (@MainActor @Sendable (URL) -> InAppRoute?)? = nil,
        onOpenExternalURL: (@MainActor @Sendable (URL) -> Void)? = nil
    ) {
        self.text = text
        self.collapsedLineLimit = max(1, collapsedLineLimit)
        self.font = font
        self.foregroundColor = foregroundColor
        self.lineSpacing = max(0, lineSpacing)
        self.expandLabel = expandLabel
        self.collapseLabel = collapseLabel
        self.buttonAlignment = buttonAlignment
        self.rendersBBCode = rendersBBCode
        self.onResolveURLRoute = onResolveURLRoute
        self.onOpenExternalURL = onOpenExternalURL
    }

    public nonisolated static func isTruncatable(
        isExpanded: Bool,
        collapsedHeight: CGFloat,
        fullHeight: CGFloat,
        tolerance: CGFloat = 2
    ) -> Bool {
        if isExpanded {
            return true
        }
        guard collapsedHeight.isFinite, fullHeight.isFinite,
              collapsedHeight > 0, fullHeight > 0 else {
            return false
        }
        let safeTolerance = tolerance.isFinite ? max(0, tolerance) : 0
        return fullHeight > collapsedHeight + safeTolerance
    }

    private var showsToggleButton: Bool {
        Self.isTruncatable(
            isExpanded: isExpanded,
            collapsedHeight: collapsedHeight,
            fullHeight: fullHeight,
            tolerance: Self.truncationTolerance
        )
    }

    public var body: some View {
        Group {
            if rendersBBCode {
                CollapsibleBBCodeView(
                    source: text,
                    textSize: .small,
                    readingRole: .compact,
                    foregroundColor: foregroundColor,
                    collapsePolicy: BBCodeCollapsePolicy(
                        maxLines: collapsedLineLimit,
                        maxImages: 1
                    ),
                    isExpanded: isExpanded,
                    onResolveURLRoute: onResolveURLRoute,
                    onOpenExternalURL: onOpenExternalURL
                ) { summary in
                    if isExpanded || summary.isTruncated {
                        toggleButton
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                    Text(verbatim: text)
                        .font(font)
                        .foregroundStyle(foregroundColor)
                        .lineSpacing(lineSpacing)
                        .lineLimit(isExpanded ? nil : collapsedLineLimit)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .onGeometryChange(for: CGFloat.self) { proxy in
                            proxy.size.height
                        } action: { _, height in
                            if !isExpanded, height > 0 {
                                collapsedHeight = height
                            }
                        }
                        .background {
                            if !isExpanded {
                                Text(verbatim: text)
                                    .font(font)
                                    .lineSpacing(lineSpacing)
                                    .lineLimit(nil)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .hidden()
                                    .accessibilityHidden(true)
                                    .onGeometryChange(for: CGFloat.self) { proxy in
                                        proxy.size.height
                                    } action: { _, height in
                                        if height > 0 {
                                            fullHeight = height
                                        }
                                    }
                            }
                        }

                    if showsToggleButton {
                        toggleButton
                    }
                }
            }
        }
        .onChange(of: text) { _, _ in
            isExpanded = false
            collapsedHeight = 0
            fullHeight = 0
        }
    }

    private var toggleButton: some View {
        HStack(spacing: 0) {
            if buttonAlignment == .trailing {
                Spacer(minLength: 0)
            }
            Button {
                let anim = ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion)
                withAnimation(anim) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: ChogumiSpacing.xxs) {
                    Text(verbatim: isExpanded ? collapseLabel : expandLabel)
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .imageScale(.small)
                        .accessibilityHidden(true)
                }
                .font(ChogumiTypography.badge)
                .foregroundStyle(ChogumiColors.accent)
                .padding(.horizontal, buttonAlignment == .trailing ? ChogumiSpacing.xs : 0)
                .padding(.vertical, ChogumiSpacing.xxs)
                .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            if buttonAlignment == .leading {
                Spacer(minLength: 0)
            }
        }
    }
}

// MARK: - 探索页专用色板与平台官方品牌色（集中收口，业务层零硬编码 RGB）

/// 探索页平台官方标志品牌色与方块模块柔和点缀色（浅深外观自适应，严禁散落硬编码 RGB）。
public enum ChogumiExploreColors {
    private static func adaptive(
        light: (Double, Double, Double, Double),
        dark: (Double, Double, Double, Double)
    ) -> Color {
        Color(
            AdaptiveColorProvider(
                source: .fixed(
                    light: Color.Resolved(
                        colorSpace: .sRGB,
                        red: Float(light.0 / 255.0),
                        green: Float(light.1 / 255.0),
                        blue: Float(light.2 / 255.0),
                        opacity: Float(light.3)
                    ),
                    dark: Color.Resolved(
                        colorSpace: .sRGB,
                        red: Float(dark.0 / 255.0),
                        green: Float(dark.1 / 255.0),
                        blue: Float(dark.2 / 255.0),
                        opacity: Float(dark.3)
                    )
                )
            )
        )
    }

    /// 平台官方标志品牌色（Simple Icons 品牌色；深色纯黑画布下对低明度蓝/绿适度提亮保对比度）。
    public static func platformBrandColor(for platform: GamePlatform) -> Color {
        switch platform {
        case .switch:
            adaptive(light: (230, 0, 18, 1), dark: (255, 59, 68, 1))
        case .ps5:
            adaptive(light: (0, 55, 145, 1), dark: (92, 152, 255, 1))
        case .pc:
            adaptive(light: (0, 120, 212, 1), dark: (74, 168, 255, 1))
        case .xboxSeries:
            adaptive(light: (16, 124, 16, 1), dark: (52, 199, 89, 1))
        case .android:
            adaptive(light: (45, 186, 110, 1), dark: (61, 220, 132, 1))
        }
    }

    /// 探索页媒体库策展卡片六组浅彩/纯黑炭调渐变起点色（0 冰蓝 / 1 淡绯 / 2 薄荷 / 3 暖琥珀 / 4 淡紫 / 5 雾灰）。
    public static func mediaCardTintStart(at index: Int) -> Color {
        let slot = ((index % 6) + 6) % 6
        switch slot {
        case 0:
            return adaptive(light: (238, 244, 250, 1), dark: (22, 26, 32, 1))
        case 1:
            return adaptive(light: (250, 240, 242, 1), dark: (30, 22, 24, 1))
        case 2:
            return adaptive(light: (237, 247, 242, 1), dark: (20, 28, 25, 1))
        case 3:
            return adaptive(light: (250, 244, 235, 1), dark: (29, 26, 21, 1))
        case 4:
            return adaptive(light: (243, 240, 250, 1), dark: (26, 23, 32, 1))
        default:
            return adaptive(light: (242, 242, 244, 1), dark: (25, 25, 28, 1))
        }
    }

    /// 探索页媒体库策展卡片六组浅彩/纯黑炭调渐变终点色。
    public static func mediaCardTintEnd(at index: Int) -> Color {
        let slot = ((index % 6) + 6) % 6
        switch slot {
        case 0:
            return adaptive(light: (247, 249, 252, 1), dark: (19, 19, 22, 1))
        case 1:
            return adaptive(light: (252, 247, 248, 1), dark: (20, 19, 21, 1))
        case 2:
            return adaptive(light: (247, 251, 249, 1), dark: (19, 20, 21, 1))
        case 3:
            return adaptive(light: (253, 251, 247, 1), dark: (20, 20, 22, 1))
        case 4:
            return adaptive(light: (250, 249, 253, 1), dark: (20, 19, 22, 1))
        default:
            return adaptive(light: (249, 249, 250, 1), dark: (20, 20, 22, 1))
        }
    }

    /// 探索页媒体库策展卡片标准 155° 浅彩渐变填充。
    public static func mediaCardTintGradient(at index: Int) -> LinearGradient {
        LinearGradient(
            colors: [mediaCardTintStart(at: index), mediaCardTintEnd(at: index)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    /// 榜单策展卡默认雾灰渐变槽位索引。
    public nonisolated static let rankingCardTintSlot: Int = 5

    /// 暗底主视觉卡片（大海报焦点、策展大卡顶图、纯封面入口卡）统一护读暗幕基色（转发自 `ChogumiColors.coverScrimBacking` 唯一真源）。
    public static let darkShowcaseBacking = ChogumiColors.coverScrimBacking

    /// 策展大卡底部无缝衔接海报抽屉底面色（浅色暖纸微透，深色纯黑中性炭面）。
    public static let curatedDrawerSurface = adaptive(
        light: (244, 242, 238, 0.94),
        dark: (22, 22, 26, 0.96)
    )

    /// 榜单策展卡海报左上角浮雕位次数字投影色。
    public static let embossedRankShadow = adaptive(
        light: (0, 0, 0, 0.58),
        dark: (0, 0, 0, 0.72)
    )

    /// 制作公司标志承托白底板（标志原图多绘制于白底上，浅深双色均以白底承托以消除灰黑底反差补丁）。
    public static let logoPlateBackground = adaptive(
        light: (255, 255, 255, 1),
        dark: (255, 255, 255, 1)
    )
}

// MARK: - 每日放送七日克制色谱（集中收口，业务层零硬编码 RGB）

/// 每日放送七日克制色谱令牌（`1 = 周一 ... 7 = 周日`）：
/// 保留 Bangumi 经典七日彩虹基因（日红 / 一橙 / 二琥珀 / 三柠绿 / 四翠绿 / 五天蓝 / 六钴蓝），
/// 分别针对浅色暖白 `#F7F6F3` 与深色纯黑 `#000000` 校准线条色（`accent`）、高对比文字色（`ink`）与轻点缀底色（`softFill`）。
public enum ChogumiCalendarColors {
    private static func adaptive(
        light: (Float, Float, Float, Float),
        dark: (Float, Float, Float, Float)
    ) -> Color {
        ChogumiColors.dynamic(
            light: ChogumiThemeColorRamp.srgb(red: light.0, green: light.1, blue: light.2, opacity: light.3),
            dark: ChogumiThemeColorRamp.srgb(red: dark.0, green: dark.1, blue: dark.2, opacity: dark.3)
        )
    }

    private static func clampedWeekday(_ weekday: Int) -> Int {
        min(max(weekday, 1), 7)
    }

    /// 星期色条、竖线与指针圆点使用的主点缀色。
    public static func accent(for weekday: Int) -> Color {
        switch clampedWeekday(weekday) {
        case 1: adaptive(light: (240, 106, 26, 1), dark: (255, 132, 56, 1))
        case 2: adaptive(light: (230, 149, 10, 1), dark: (255, 176, 36, 1))
        case 3: adaptive(light: (139, 194, 20, 1), dark: (170, 227, 38, 1))
        case 4: adaptive(light: (59, 168, 50, 1), dark: (78, 209, 69, 1))
        case 5: adaptive(light: (16, 142, 212, 1), dark: (51, 176, 245, 1))
        case 6: adaptive(light: (28, 94, 194, 1), dark: (82, 148, 245, 1))
        default: adaptive(light: (230, 52, 42, 1), dark: (255, 86, 77, 1))
        }
    }

    /// 浅色暖白与深色纯黑画布下均满足清晰可读的星期点缀文字色。
    public static func ink(for weekday: Int) -> Color {
        switch clampedWeekday(weekday) {
        case 1: adaptive(light: (201, 78, 8, 1), dark: (255, 132, 56, 1))
        case 2: adaptive(light: (181, 112, 0, 1), dark: (255, 176, 36, 1))
        case 3: adaptive(light: (93, 135, 0, 1), dark: (170, 227, 38, 1))
        case 4: adaptive(light: (36, 125, 30, 1), dark: (78, 209, 69, 1))
        case 5: adaptive(light: (9, 107, 166, 1), dark: (51, 176, 245, 1))
        case 6: adaptive(light: (19, 75, 163, 1), dark: (82, 148, 245, 1))
        default: adaptive(light: (194, 34, 25, 1), dark: (255, 86, 77, 1))
        }
    }

    /// 轻度柔和点缀底色（用于「今日」「现在 HH:mm」「今晚待播」微胶囊）。
    public static func softFill(for weekday: Int) -> Color {
        switch clampedWeekday(weekday) {
        case 1: adaptive(light: (240, 106, 26, 0.13), dark: (255, 132, 56, 0.19))
        case 2: adaptive(light: (230, 149, 10, 0.13), dark: (255, 176, 36, 0.19))
        case 3: adaptive(light: (139, 194, 20, 0.14), dark: (170, 227, 38, 0.19))
        case 4: adaptive(light: (59, 168, 50, 0.13), dark: (78, 209, 69, 0.19))
        case 5: adaptive(light: (16, 142, 212, 0.13), dark: (51, 176, 245, 0.19))
        case 6: adaptive(light: (28, 94, 194, 0.13), dark: (82, 148, 245, 0.19))
        default: adaptive(light: (230, 52, 42, 0.13), dark: (255, 86, 77, 0.19))
        }
    }
}

// MARK: - 评分透视统计专用色谱（集中收口，业务层零硬编码 RGB）

/// 评分透视统计图表与五档争议度色谱（暖白浅色 `#F7F6F3` 与纯黑暗色 `#000000` 均经可读对比度校准）。
public enum ChogumiStatsColors {
    private static func adaptive(
        light: (Float, Float, Float, Float),
        dark: (Float, Float, Float, Float)
    ) -> Color {
        ChogumiColors.dynamic(
            light: ChogumiThemeColorRamp.srgb(red: light.0, green: light.1, blue: light.2, opacity: light.3),
            dark: ChogumiThemeColorRamp.srgb(red: dark.0, green: dark.1, blue: dark.2, opacity: dark.3)
        )
    }

    /// 极细水平参照网格线。
    public static let gridLine = adaptive(
        light: (22, 22, 24, 0.08),
        dark: (255, 255, 255, 0.10)
    )

    /// 评分分布低分区柱体中性弱填充。
    public static let mutedBar = adaptive(
        light: (218, 215, 207, 1),
        dark: (54, 54, 62, 1)
    )

    /// 评分分布中分区柱体过渡中性填充。
    public static let midBar = adaptive(
        light: (192, 189, 178, 1),
        dark: (78, 78, 88, 1)
    )

    /// 生命线「放送中」高亮舱室背景。
    public static let lifelineAiringChamber = adaptive(
        light: (234, 232, 224, 1),
        dark: (34, 34, 40, 1)
    )

    /// 生命线「放送前 / 完结后」沉静舱室背景。
    public static let lifelineQuietChamber = adaptive(
        light: (242, 241, 236, 1),
        dark: (24, 24, 28, 1)
    )

    /// 争议度中立分档（`someDisagreement` / 第 3 档）过渡靛青色。
    public static let controversyMidTier = adaptive(
        light: (99, 102, 241, 1),
        dark: (129, 140, 248, 1)
    )

    /// 争议度低评阵营 / 负向差值绯红色。
    public static let controversyPolarized = adaptive(
        light: (217, 72, 95, 1),
        dark: (251, 113, 133, 1)
    )

    /// 五档争议度对应主题与语义色。
    public static func tierColor(for tier: ControversyTier) -> Color {
        switch tier {
        case .unanimous: ChogumiColors.positive
        case .concentrated: ChogumiColors.accent
        case .someDisagreement: controversyMidTier
        case .mixed: ChogumiColors.warning
        case .polarized: controversyPolarized
        }
    }

    /// 放送三阶段曲线对应色（放送前琥珀 / 放送中主题强调 / 完结后正向翠绿）。
    public static func airPhaseColor(for phase: AirPhase) -> Color {
        switch phase {
        case .before: ChogumiColors.warning
        case .airing: ChogumiColors.accent
        case .after: ChogumiColors.positive
        }
    }
}
