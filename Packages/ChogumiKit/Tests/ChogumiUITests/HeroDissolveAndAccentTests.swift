import ChogumiModel
@testable import ChogumiUI
import CoreGraphics
import Foundation
import SwiftUI
import XCTest

final class HeroDissolveAndAccentTests: XCTestCase {
    // MARK: - 1. HeroDissolveCurve 纯数学 C2 连续性与平滑步进

    func testHeroDissolveCurveSmootherstepAndFeatheredEaseAreC2ContinuousAndMonotonic() {
        XCTAssertEqual(HeroDissolveCurve.smootherstep(-0.5), 0, accuracy: 1e-9)
        XCTAssertEqual(HeroDissolveCurve.smootherstep(0.0), 0, accuracy: 1e-9)
        XCTAssertEqual(HeroDissolveCurve.smootherstep(0.5), 0.5, accuracy: 1e-9)
        XCTAssertEqual(HeroDissolveCurve.smootherstep(1.0), 1, accuracy: 1e-9)
        XCTAssertEqual(HeroDissolveCurve.smootherstep(1.5), 1, accuracy: 1e-9)

        XCTAssertEqual(HeroDissolveCurve.featheredEase(-0.5), 0, accuracy: 1e-9)
        XCTAssertEqual(HeroDissolveCurve.featheredEase(0.0), 0, accuracy: 1e-9)
        XCTAssertEqual(HeroDissolveCurve.featheredEase(0.5), 0.5, accuracy: 1e-9)
        XCTAssertEqual(HeroDissolveCurve.featheredEase(1.0), 1, accuracy: 1e-9)
        XCTAssertEqual(HeroDissolveCurve.featheredEase(1.5), 1, accuracy: 1e-9)

        let samples = 200
        var prevS = 0.0
        var prevF = 0.0
        var maxFeatheredSlope = 0.0
        for i in 1...samples {
            let t = Double(i) / Double(samples)
            let s = HeroDissolveCurve.smootherstep(t)
            let f = HeroDissolveCurve.featheredEase(t)
            XCTAssertGreaterThanOrEqual(s, prevS)
            XCTAssertGreaterThanOrEqual(f, prevF)
            let slope = (f - prevF) * Double(samples)
            maxFeatheredSlope = max(maxFeatheredSlope, slope)
            prevS = s
            prevF = f
        }
        XCTAssertLessThanOrEqual(maxFeatheredSlope, 1.52)

        let h = 1e-3
        for curve in [HeroDissolveCurve.smootherstep, HeroDissolveCurve.featheredEase] {
            let d1Start = (curve(h) - curve(0)) / h
            let d1End = (curve(1) - curve(1 - h)) / h
            let d2Start = (curve(2 * h) - 2 * curve(h) + curve(0)) / (h * h)
            let d2End = (curve(1) - 2 * curve(1 - h) + curve(1 - 2 * h)) / (h * h)
            XCTAssertLessThan(abs(d1Start), 1e-3, "起点一阶导数应趋近 0")
            XCTAssertLessThan(abs(d1End), 1e-3, "终点一阶导数应趋近 0")
            XCTAssertLessThan(abs(d2Start), 0.25, "起点二阶导数应趋近 0")
            XCTAssertLessThan(abs(d2End), 0.25, "终点二阶导数应趋近 0")
        }
    }

    @MainActor
    func testHeroSharpArtworkDissolveMaskKeeps82PercentClearAndFeathersBottom18Percent() throws {
        XCTAssertGreaterThanOrEqual(HeroSharpArtworkDissolveMask.dissolveStartLocation, 0.82)
        XCTAssertEqual(HeroSharpArtworkDissolveMask.dissolveEndLocation, 1.0, accuracy: 1e-6)

        let sharpStops = HeroSharpArtworkDissolveMask.curveStops
        XCTAssertGreaterThanOrEqual(sharpStops.count, 16)
        XCTAssertEqual(sharpStops.first?.location ?? -1, 0.0, accuracy: 1e-6)
        XCTAssertEqual(sharpStops.first?.opacity ?? -1, 1.0, accuracy: 1e-6)
        XCTAssertEqual(sharpStops.last?.location ?? -1, 1.0, accuracy: 1e-6)
        XCTAssertEqual(sharpStops.last?.opacity ?? -1, 0.0, accuracy: 1e-6)

        var maxSharpDelta = 0.0
        for idx in 1..<sharpStops.count {
            XCTAssertGreaterThanOrEqual(sharpStops[idx].location, sharpStops[idx - 1].location)
            XCTAssertLessThanOrEqual(sharpStops[idx].opacity, sharpStops[idx - 1].opacity + 1e-9)
            maxSharpDelta = max(maxSharpDelta, sharpStops[idx - 1].opacity - sharpStops[idx].opacity)
        }
        XCTAssertLessThanOrEqual(maxSharpDelta, 0.12, "相邻停靠点不透明度差不得超过 0.12")

        // 像素级核验：0%..80% 全段 alpha == 1.0（绝不在中段起雾），82%..100% 平滑羽化至 0
        let renderer = ImageRenderer(
            content: HeroSharpArtworkDissolveMask()
                .frame(width: 16, height: 200)
        )
        renderer.scale = 1.0
        let maskCG = try XCTUnwrap(renderer.cgImage)

        for ratio in [0.10, 0.42, 0.65, 0.80] {
            let y = Int(round(ratio * 199.0))
            let alpha = try sampleAlpha(in: maskCG, y: y)
            XCTAssertGreaterThanOrEqual(
                alpha,
                0.99,
                "清晰封面在 yRatio=\(ratio) 处必须保持 100% 不透明无雾，实测 alpha=\(alpha)"
            )
        }

        let alphaAt91 = try sampleAlpha(in: maskCG, y: 181)
        let alphaAtBottom = try sampleAlpha(in: maskCG, y: 199)
        XCTAssertLessThan(alphaAt91, 0.70, "底缘中段应已进入 C2 平滑羽化")
        XCTAssertGreaterThan(alphaAt91, 0.20, "底缘中段不应过早断崖归零")
        XCTAssertLessThanOrEqual(alphaAtBottom, 0.02, "底缘终点应平滑归零")
    }

    // MARK: - 2. 严格底缘 18% 采样与左/中/右三区底缘取色

    func testBottomEdgeExtractionSamplesBottom18PercentAndIgnoresTopHighlight() throws {
        // 顶部 78% 为高饱和亮黄，底部 22% 为极暗黑红（模拟 HELLSING 类暗底封面）
        let darkBottomCover = try makeVerticalSplitCGImage(
            width: 72,
            height: 96,
            splitRow: 74,
            topRGB: (252, 224, 34),
            bottomRGB: (52, 14, 12)
        )
        let palette = CoverAmbientPalette.extract(from: darkBottomCover)
        let bottomEdge = try XCTUnwrap(palette.bottomEdge)

        XCTAssertTrue(bottomEdge.isDarkEdge, "极暗黑红底缘必须被识别为 isDarkEdge")
        XCTAssertLessThan(bottomEdge.edgeLuminance, 0.16)
        XCTAssertEqual(
            palette.subjectEffectiveColorScheme(for: .light),
            .dark,
            "方案 C 下极暗底缘封面在系统浅色模式中不得强行漂白成粉，应延续暗底极性"
        )
        XCTAssertEqual(palette.subjectEffectiveColorScheme(for: .dark), .dark)

        let pageInLight = palette.subjectPageBackgroundRGB(for: .light)
        let pageHSB = AmbientRGB.toHSB(r: pageInLight.r, g: pageInLight.g, b: pageInLight.b)
        XCTAssertLessThanOrEqual(pageHSB.b, 0.22, "暗底封面在浅色模式下应延续深邃绯黑暗底，实测 B=\(pageHSB.b)")
        XCTAssertGreaterThan(pageInLight.r, pageInLight.b, "暗红底缘应保留绯红色相而非顶部亮黄")
        XCTAssertGreaterThan(pageInLight.r, pageInLight.g, "暗红底缘不得被顶部亮黄拉偏至黄绿")
    }

    func testBottomEdgeExtractionCapturesLeftCenterRightHorizontalZones() throws {
        // 顶部 75% 为中性灰，底缘 25% 左蓝 / 中沙黄 / 右紫红（模拟复杂多色底边封面）
        let triZoneCover = try makeTriZoneBottomCGImage(
            width: 72,
            height: 96,
            splitRow: 72,
            topRGB: (245, 225, 40),
            leftRGB: (76, 124, 198),
            centerRGB: (226, 214, 162),
            rightRGB: (166, 114, 148)
        )
        let palette = CoverAmbientPalette.extract(from: triZoneCover)
        let bottomEdge = try XCTUnwrap(palette.bottomEdge)

        XCTAssertFalse(bottomEdge.isDarkEdge)
        XCTAssertEqual(palette.subjectEffectiveColorScheme(for: .light), .light)
        XCTAssertGreaterThan(bottomEdge.leftZone.b, bottomEdge.leftZone.r, "左区应准确反映左侧蓝色底缘")
        XCTAssertGreaterThan(bottomEdge.centerZone.r, bottomEdge.centerZone.b, "中区应准确反映中部暖沙底缘")
        XCTAssertGreaterThan(bottomEdge.rightZone.r, bottomEdge.rightZone.g, "右区应准确反映右侧柔紫红底缘")

        let bridgeLight = palette.subjectBottomBridgeRGB(for: .light)
        XCTAssertGreaterThan(bridgeLight.leading.b, bridgeLight.leading.r)
        XCTAssertGreaterThan(bridgeLight.center.r, bridgeLight.center.b)
        XCTAssertGreaterThan(bridgeLight.trailing.r, bridgeLight.trailing.g)
    }

    func testSubjectPageBackgroundLightDarkSeparationChromaAndWCAGContrastAcrossSixHues() throws {
        let lightInkPrimary = AmbientRGB(
            r: Double(ChogumiThemeColorRamp.defaultLight.inkPrimary.red),
            g: Double(ChogumiThemeColorRamp.defaultLight.inkPrimary.green),
            b: Double(ChogumiThemeColorRamp.defaultLight.inkPrimary.blue)
        )
        let lightInkSecondary = AmbientRGB(
            r: Double(ChogumiThemeColorRamp.defaultLight.inkSecondary.red),
            g: Double(ChogumiThemeColorRamp.defaultLight.inkSecondary.green),
            b: Double(ChogumiThemeColorRamp.defaultLight.inkSecondary.blue)
        )
        let darkInkPrimary = AmbientRGB(
            r: Double(ChogumiThemeColorRamp.defaultDark.inkPrimary.red),
            g: Double(ChogumiThemeColorRamp.defaultDark.inkPrimary.green),
            b: Double(ChogumiThemeColorRamp.defaultDark.inkPrimary.blue)
        )
        let darkInkSecondary = AmbientRGB(
            r: Double(ChogumiThemeColorRamp.defaultDark.inkSecondary.red),
            g: Double(ChogumiThemeColorRamp.defaultDark.inkSecondary.green),
            b: Double(ChogumiThemeColorRamp.defaultDark.inkSecondary.blue)
        )

        let plainLightCanvas = AmbientRGB(r: 247.0 / 255.0, g: 246.0 / 255.0, b: 243.0 / 255.0)
        let plainDarkCanvas = AmbientRGB(r: 0, g: 0, b: 0)

        let coverSamples: [(name: String, r: UInt8, g: UInt8, b: UInt8)] = [
            ("cyan", 120, 198, 224),
            ("cobalt", 96, 142, 232),
            ("sunnySand", 232, 212, 132),
            ("sakuraPink", 236, 148, 178),
            ("emerald", 96, 204, 144),
            ("violet", 172, 128, 234),
        ]

        for sample in coverSamples {
            let image = try makeSolidCGImage(width: 72, height: 96, r: sample.r, g: sample.g, b: sample.b)
            let palette = CoverAmbientPalette.extract(from: image)
            let sourceHSB = AmbientRGB.toHSB(
                r: Double(sample.r) / 255.0,
                g: Double(sample.g) / 255.0,
                b: Double(sample.b) / 255.0
            )

            XCTAssertEqual(palette.subjectEffectiveColorScheme(for: .light), .light, sample.name)
            XCTAssertEqual(palette.subjectEffectiveColorScheme(for: .dark), .dark, sample.name)

            let lightBg = palette.subjectPageBackgroundRGB(for: .light)
            let darkBg = palette.subjectPageBackgroundRGB(for: .dark)
            let lightHSB = AmbientRGB.toHSB(r: lightBg.r, g: lightBg.g, b: lightBg.b)
            let darkHSB = AmbientRGB.toHSB(r: darkBg.r, g: darkBg.g, b: darkBg.b)

            // 明显有彩（绝非普通暖白 #F7F6F3 或纯黑 #000000）
            XCTAssertGreaterThanOrEqual(lightHSB.s, 0.11, "\(sample.name) 浅色整页底必须呈现清晰封面取色")
            XCTAssertGreaterThan(colorDistance(lightBg, plainLightCanvas), 0.06, "\(sample.name) 不得退回纯白画布")
            XCTAssertGreaterThanOrEqual(darkHSB.s, 0.34, "\(sample.name) 深色整页底必须呈现深邃封面取色")
            XCTAssertGreaterThan(colorDistance(darkBg, plainDarkCanvas), 0.08, "\(sample.name) 不得退回死黑画布")

            // 浅深明度清晰分离且忠实保留色相
            XCTAssertGreaterThanOrEqual(lightHSB.b - darkHSB.b, 0.72, "\(sample.name) 浅深明度分离")
            XCTAssertLessThanOrEqual(circularHueDistance(lightHSB.h, sourceHSB.h), 0.06, "\(sample.name) 浅色色相偏移")
            XCTAssertLessThanOrEqual(circularHueDistance(darkHSB.h, sourceHSB.h), 0.06, "\(sample.name) 深色色相偏移")

            // WCAG AAA 主墨色 (>= 7.0:1) 与 WCAG AA 次墨色 (>= 4.5:1)
            XCTAssertGreaterThanOrEqual(lightBg.contrastRatio(with: lightInkPrimary), 7.0, "\(sample.name) light primary")
            XCTAssertGreaterThanOrEqual(lightBg.contrastRatio(with: lightInkSecondary), 4.5, "\(sample.name) light secondary")
            XCTAssertGreaterThanOrEqual(darkBg.contrastRatio(with: darkInkPrimary), 7.0, "\(sample.name) dark primary")
            XCTAssertGreaterThanOrEqual(darkBg.contrastRatio(with: darkInkSecondary), 4.5, "\(sample.name) dark secondary")
        }
    }

    func testCoverAmbientPaletteMonochromeAndFallbackStayStrictlyNeutral() throws {
        let monochromeCovers: [(String, UInt8, UInt8, UInt8)] = [
            ("midGray", 128, 128, 128),
            ("paperWhite", 236, 236, 236),
            ("warmMono", 180, 176, 172),
        ]

        var palettes: [(String, CoverAmbientPalette)] = [("fallback", .fallback)]
        for (name, r, g, b) in monochromeCovers {
            let image = try makeSolidCGImage(width: 72, height: 96, r: r, g: g, b: b)
            palettes.append((name, CoverAmbientPalette.extract(from: image)))
        }

        for (name, palette) in palettes {
            let lightPage = palette.subjectPageBackgroundRGB(for: .light)
            let darkPage = palette.subjectPageBackgroundRGB(for: .dark)
            let lightBridge = palette.subjectBottomBridgeRGB(for: .light)
            let darkBridge = palette.subjectBottomBridgeRGB(for: .dark)

            for rgb in [
                lightPage,
                darkPage,
                lightBridge.leading,
                lightBridge.center,
                lightBridge.trailing,
                darkBridge.leading,
                darkBridge.center,
                darkBridge.trailing,
            ] {
                let hsb = AmbientRGB.toHSB(r: rgb.r, g: rgb.g, b: rgb.b)
                XCTAssertLessThanOrEqual(
                    hsb.s,
                    0.05,
                    "\(name) 无彩/兜底封面不得捏造色相，实测 saturation=\(hsb.s)"
                )
            }
            let lightB = AmbientRGB.toHSB(r: lightPage.r, g: lightPage.g, b: lightPage.b).b
            let darkB = AmbientRGB.toHSB(r: darkPage.r, g: darkPage.g, b: darkPage.b).b
            XCTAssertGreaterThanOrEqual(lightB - darkB, 0.75, "\(name) 浅深中性明度分离")
        }
    }

    // MARK: - 3. 像素级渲染验收：0%-82% 无雾清晰 + 延展中段过渡至简介中部 + 整页统一封面取色

    @MainActor
    func testSubjectBottomEdgeImmersionPreservesClearArtworkAndFillsFullPageWithoutWhiteBlackJump() throws {
        // 模拟晴蓝海滨底缘封面（高明度青蓝）
        let coastalBlue = try makeSolidCGImage(width: 72, height: 96, r: 122, g: 174, b: 198)
        let palette = CoverAmbientPalette.extract(from: coastalBlue)
        let coverHeight: CGFloat = 520

        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let expectedBg = palette.subjectPageBackgroundRGB(for: scheme)
            let effectiveScheme = palette.subjectEffectiveColorScheme(for: scheme)

            let view = ImmersiveHeroScrollView(
                backdropState: nil,
                canvasColor: palette.subjectPageBackgroundColor(for: scheme),
                usesUniformFullPageCanvas: true,
                sectionSpacing: 0,
                heroHeightProvider: { _ in coverHeight }
            ) { backdropContext in
                HeroProgressiveBlurArtworkBackdrop(
                    backdropContext: backdropContext,
                    ambientPalette: palette,
                    systemColorScheme: scheme
                ) {
                    Color(red: 122.0 / 255.0, green: 174.0 / 255.0, blue: 198.0 / 255.0)
                }
            } hero: { _ in
                Color.clear
            } body: {
                Color.clear.frame(height: 1100)
            }
            .frame(width: 240, height: 1500)
            .environment(\.colorScheme, effectiveScheme)

            let renderer = ImageRenderer(content: view)
            renderer.scale = 1.0
            let cgImage = try XCTUnwrap(renderer.cgImage)

            // 1. 封面 0%..80%（y=160 与 y=380）保持 100% 原始清晰色，绝无中段浓雾
            for checkY in [160, 380] {
                let px = try samplePixel(in: cgImage, y: checkY)
                XCTAssertEqual(Int(px.r), 122, accuracy: 3, "[\(scheme)] y=\(checkY) 清晰封面不得被雾层遮挡")
                XCTAssertEqual(Int(px.g), 174, accuracy: 3, "[\(scheme)] y=\(checkY) 清晰封面不得被雾层遮挡")
                XCTAssertEqual(Int(px.b), 198, accuracy: 3, "[\(scheme)] y=\(checkY) 清晰封面不得被雾层遮挡")
            }

            // 2. 扫过底缘羽化 + 延展中段过渡区（标题/胶囊/简介上半 y = 440...780），逐像素零水平接缝
            var maxStep = 0
            var worstY = 0
            var prev = try samplePixel(in: cgImage, y: 440)
            for y in 441...780 {
                let curr = try samplePixel(in: cgImage, y: y)
                let step = max(
                    abs(Int(curr.r) - Int(prev.r)),
                    max(abs(Int(curr.g) - Int(prev.g)), abs(Int(curr.b) - Int(prev.b)))
                )
                if step > maxStep {
                    maxStep = step
                    worstY = y
                }
                prev = curr
            }
            XCTAssertLessThanOrEqual(
                maxStep,
                4,
                "[\(scheme)] 底缘羽化至简介中段过渡（y=\(worstY)）不得出现水平色阶接缝，相邻像素步进 \(maxStep)"
            )

            // 3. 简介中段以下（y = 780）与页面最底部（y = 1420）完全统一为封面取色，绝不跳回暖白或纯黑
            for sampleY in [780, 1420] {
                let px = try samplePixel(in: cgImage, y: sampleY)
                XCTAssertEqual(Int(px.r), Int(round(expectedBg.r * 255)), accuracy: 3, "[\(scheme)] y=\(sampleY) R")
                XCTAssertEqual(Int(px.g), Int(round(expectedBg.g * 255)), accuracy: 3, "[\(scheme)] y=\(sampleY) G")
                XCTAssertEqual(Int(px.b), Int(round(expectedBg.b * 255)), accuracy: 3, "[\(scheme)] y=\(sampleY) B")
                XCTAssertGreaterThan(px.b, px.r, "[\(scheme)] y=\(sampleY) 整页底色必须保持封面青蓝色相")
            }
        }
    }

    @MainActor
    func testHeroProgressiveBackdropPreservesTextContrastOnExtremeBrightAndDarkCovers() throws {
        let lightInkPrimary = AmbientRGB(
            r: Double(ChogumiThemeColorRamp.defaultLight.inkPrimary.red),
            g: Double(ChogumiThemeColorRamp.defaultLight.inkPrimary.green),
            b: Double(ChogumiThemeColorRamp.defaultLight.inkPrimary.blue)
        )
        let lightInkSecondary = AmbientRGB(
            r: Double(ChogumiThemeColorRamp.defaultLight.inkSecondary.red),
            g: Double(ChogumiThemeColorRamp.defaultLight.inkSecondary.green),
            b: Double(ChogumiThemeColorRamp.defaultLight.inkSecondary.blue)
        )
        let darkInkPrimary = AmbientRGB(
            r: Double(ChogumiThemeColorRamp.defaultDark.inkPrimary.red),
            g: Double(ChogumiThemeColorRamp.defaultDark.inkPrimary.green),
            b: Double(ChogumiThemeColorRamp.defaultDark.inkPrimary.blue)
        )
        let darkInkSecondary = AmbientRGB(
            r: Double(ChogumiThemeColorRamp.defaultDark.inkSecondary.red),
            g: Double(ChogumiThemeColorRamp.defaultDark.inkSecondary.green),
            b: Double(ChogumiThemeColorRamp.defaultDark.inkSecondary.blue)
        )

        let coverHeight: CGFloat = 520
        let foregroundSampleRows = [524, 544, 584, 624, 680, 740]

        // 场景 A：深色模式下纯白底与高亮柠檬黄封面，标题/元信息/胶囊/简介背后必须严守浅白字对比度
        let brightDarkCases: [(String, UInt8, UInt8, UInt8)] = [
            ("pureWhite", 255, 255, 255),
            ("brightYellow", 252, 244, 120),
        ]
        for (name, r, g, b) in brightDarkCases {
            let cover = try makeSolidCGImage(width: 72, height: 96, r: r, g: g, b: b)
            let palette = CoverAmbientPalette.extract(from: cover)
            let view = ImmersiveHeroScrollView(
                backdropState: nil,
                canvasColor: palette.subjectPageBackgroundColor(for: .dark),
                usesUniformFullPageCanvas: true,
                sectionSpacing: 0,
                heroHeightProvider: { _ in coverHeight }
            ) { backdropContext in
                HeroProgressiveBlurArtworkBackdrop(
                    backdropContext: backdropContext,
                    ambientPalette: palette,
                    systemColorScheme: .dark
                ) {
                    Color(red: Double(r) / 255.0, green: Double(g) / 255.0, blue: Double(b) / 255.0)
                }
            } hero: { _ in
                Color.clear
            } body: {
                Color.clear.frame(height: 600)
            }
            .frame(width: 240, height: 960)
            .environment(\.colorScheme, .dark)

            let renderer = ImageRenderer(content: view)
            renderer.scale = 1.0
            let cgImage = try XCTUnwrap(renderer.cgImage)

            for y in foregroundSampleRows {
                let px = try samplePixel(in: cgImage, y: y)
                let bg = AmbientRGB(r: Double(px.r) / 255.0, g: Double(px.g) / 255.0, b: Double(px.b) / 255.0)
                XCTAssertGreaterThanOrEqual(
                    bg.contrastRatio(with: darkInkPrimary),
                    7.0,
                    "[\(name) dark] y=\(y) 主墨色对比度不足，采样 RGB=(\(px.r),\(px.g),\(px.b))"
                )
                XCTAssertGreaterThanOrEqual(
                    bg.contrastRatio(with: darkInkSecondary),
                    4.5,
                    "[\(name) dark] y=\(y) 次墨色对比度不足，采样 RGB=(\(px.r),\(px.g),\(px.b))"
                )
            }
        }

        // 场景 B：浅色模式下贴近暗底阈值（L >= 0.16）的中暗封面与中区黑块三区封面，标题背后必须严守深墨字对比度
        let midDarkCover = try makeSolidCGImage(width: 72, height: 96, r: 118, g: 126, b: 138)
        let midDarkPalette = CoverAmbientPalette.extract(from: midDarkCover)
        XCTAssertEqual(midDarkPalette.subjectEffectiveColorScheme(for: .light), .light)

        let lightView = ImmersiveHeroScrollView(
            backdropState: nil,
            canvasColor: midDarkPalette.subjectPageBackgroundColor(for: .light),
            usesUniformFullPageCanvas: true,
            sectionSpacing: 0,
            heroHeightProvider: { _ in coverHeight }
        ) { backdropContext in
            HeroProgressiveBlurArtworkBackdrop(
                backdropContext: backdropContext,
                ambientPalette: midDarkPalette,
                systemColorScheme: .light
            ) {
                Color(red: 118.0 / 255.0, green: 126.0 / 255.0, blue: 138.0 / 255.0)
            }
        } hero: { _ in
            Color.clear
        } body: {
            Color.clear.frame(height: 600)
        }
        .frame(width: 240, height: 960)
        .environment(\.colorScheme, .light)

        let lightRenderer = ImageRenderer(content: lightView)
        lightRenderer.scale = 1.0
        let lightCG = try XCTUnwrap(lightRenderer.cgImage)

        for y in foregroundSampleRows {
            let px = try samplePixel(in: lightCG, y: y)
            let bg = AmbientRGB(r: Double(px.r) / 255.0, g: Double(px.g) / 255.0, b: Double(px.b) / 255.0)
            XCTAssertGreaterThanOrEqual(
                bg.contrastRatio(with: lightInkPrimary),
                7.0,
                "[midDark light] y=\(y) 主墨色对比度不足，采样 RGB=(\(px.r),\(px.g),\(px.b))"
            )
            XCTAssertGreaterThanOrEqual(
                bg.contrastRatio(with: lightInkSecondary),
                4.5,
                "[midDark light] y=\(y) 次墨色对比度不足，采样 RGB=(\(px.r),\(px.g),\(px.b))"
            )
        }

        // 场景 C：暗底封面在右侧带有极亮白色角标，三区桥接仍须保证右列浅白字可读
        let darkWithBrightCorner = try makeTriZoneBottomCGImage(
            width: 72,
            height: 96,
            splitRow: 72,
            topRGB: (24, 18, 22),
            leftRGB: (18, 12, 16),
            centerRGB: (22, 14, 18),
            rightRGB: (248, 248, 248)
        )
        let cornerPalette = CoverAmbientPalette.extract(from: darkWithBrightCorner)
        // 右区局部桥接色必须经过暗色可读性限幅，绝不把纯白角标直接透到白字下方
        let cornerBridge = cornerPalette.subjectBottomBridgeRGB(for: .dark)
        for zone in [cornerBridge.leading, cornerBridge.center, cornerBridge.trailing] {
            XCTAssertGreaterThanOrEqual(zone.contrastRatio(with: darkInkPrimary), 7.0)
            XCTAssertGreaterThanOrEqual(zone.contrastRatio(with: darkInkSecondary), 4.5)
        }
    }

    func testBottomEdgeExtractionAdaptsToLandscapeVisibleAspectRatioAndIsolatesCache() throws {
        // 300×400（0.75）竖版海报：上半（y < 200）为翠绿，下半（y >= 200）为绯红
        let splitPoster = try makeVerticalSplitCGImage(
            width: 300,
            height: 400,
            splitRow: 200,
            topRGB: (46, 204, 112),
            bottomRGB: (224, 58, 68)
        )

        let portraitAspect = CoverAmbientPalette.defaultHeroAspectRatio
        let landscapeAspect = 852.0 / 588.0 // iPhone 横屏宽 / 受限头图高（约 1.45）

        let portraitPalette = CoverAmbientPalette.extract(from: splitPoster, visibleAspectRatio: portraitAspect)
        let landscapePalette = CoverAmbientPalette.extract(from: splitPoster, visibleAspectRatio: landscapeAspect)

        let portraitEdge = try XCTUnwrap(portraitPalette.bottomEdge)
        let landscapeEdge = try XCTUnwrap(landscapePalette.bottomEdge)

        // 竖屏完整可见底缘落在下半绯红区
        XCTAssertGreaterThan(portraitEdge.edgeAverage.r, portraitEdge.edgeAverage.g)
        XCTAssertGreaterThan(portraitEdge.edgeAverage.r, portraitEdge.edgeAverage.b)
        let portraitBg = portraitPalette.subjectPageBackgroundRGB(for: .light)
        XCTAssertGreaterThan(portraitBg.r, portraitBg.g)

        // 横屏顶对齐 scaledToFill 仅展示上半部分（y in 0..<207），其真实可见底缘落在翠绿区
        XCTAssertGreaterThan(landscapeEdge.edgeAverage.g, landscapeEdge.edgeAverage.r)
        XCTAssertGreaterThan(landscapeEdge.edgeAverage.g, landscapeEdge.edgeAverage.b)
        let landscapeBg = landscapePalette.subjectPageBackgroundRGB(for: .light)
        XCTAssertGreaterThan(landscapeBg.g, landscapeBg.r)

        // 缓存键隔离验证：竖屏比例命中裸规范键保障列表跳详情零白闪，横屏独立分桶且绝不覆盖竖屏缓存或误命中 subjectId
        XCTAssertEqual(
            CoverAmbientPalette.aspectScopedCacheKey(canonicalKey: "cover/42", visibleAspectRatio: 440.0 / 588.0),
            "cover/42"
        )
        XCTAssertEqual(
            CoverAmbientPalette.aspectScopedCacheKey(canonicalKey: "cover/42", visibleAspectRatio: landscapeAspect),
            "cover/42#ar145"
        )

        let cache = CoverAmbientPaletteCache(capacity: 16)
        let cachedPortrait = CoverAmbientPalette.extract(
            from: splitPoster,
            cacheKey: "cover/42",
            visibleAspectRatio: portraitAspect,
            cache: cache
        )
        cache.store(cachedPortrait, forKey: "cover/42", subjectId: 42)

        // 横屏未预热前不得误复用竖屏 subjectId 二级索引
        XCTAssertNil(
            cache.resolveImmediate(
                canonicalKey: "cover/42",
                subjectId: 42,
                visibleAspectRatio: landscapeAspect
            )
        )

        let cachedLandscape = CoverAmbientPalette.extract(
            from: splitPoster,
            cacheKey: "cover/42",
            visibleAspectRatio: landscapeAspect,
            cache: cache
        )
        XCTAssertNotEqual(cachedPortrait, cachedLandscape)
        XCTAssertEqual(
            cache.resolveImmediate(canonicalKey: "cover/42", subjectId: 42, visibleAspectRatio: portraitAspect),
            cachedPortrait
        )
        XCTAssertEqual(
            cache.resolveImmediate(canonicalKey: "cover/42", subjectId: 42, visibleAspectRatio: landscapeAspect),
            cachedLandscape
        )
    }

    // MARK: - Helpers

    private func circularHueDistance(_ a: Double, _ b: Double) -> Double {
        let diff = abs(a - b).truncatingRemainder(dividingBy: 1.0)
        return min(diff, 1.0 - diff)
    }

    private func colorDistance(_ a: AmbientRGB, _ b: AmbientRGB) -> Double {
        let dr = a.r - b.r
        let dg = a.g - b.g
        let db = a.b - b.b
        return sqrt(dr * dr + dg * dg + db * db)
    }

    private func makeSolidCGImage(
        width: Int,
        height: Int,
        r: UInt8,
        g: UInt8,
        b: UInt8,
        a: UInt8 = 255
    ) throws -> CGImage {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        for index in stride(from: 0, to: bytes.count, by: 4) {
            bytes[index] = r
            bytes[index + 1] = g
            bytes[index + 2] = b
            bytes[index + 3] = a
        }
        return try makeCGImage(from: &bytes, width: width, height: height)
    }

    private func makeVerticalSplitCGImage(
        width: Int,
        height: Int,
        splitRow: Int,
        topRGB: (UInt8, UInt8, UInt8),
        bottomRGB: (UInt8, UInt8, UInt8)
    ) throws -> CGImage {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            let rgb = y < splitRow ? topRGB : bottomRGB
            for x in 0..<width {
                let offset = (y * width + x) * 4
                bytes[offset] = rgb.0
                bytes[offset + 1] = rgb.1
                bytes[offset + 2] = rgb.2
                bytes[offset + 3] = 255
            }
        }
        return try makeCGImage(from: &bytes, width: width, height: height)
    }

    private func makeTriZoneBottomCGImage(
        width: Int,
        height: Int,
        splitRow: Int,
        topRGB: (UInt8, UInt8, UInt8),
        leftRGB: (UInt8, UInt8, UInt8),
        centerRGB: (UInt8, UInt8, UInt8),
        rightRGB: (UInt8, UInt8, UInt8)
    ) throws -> CGImage {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let third = width / 3
        for y in 0..<height {
            for x in 0..<width {
                let rgb: (UInt8, UInt8, UInt8)
                if y < splitRow {
                    rgb = topRGB
                } else if x < third {
                    rgb = leftRGB
                } else if x < third * 2 {
                    rgb = centerRGB
                } else {
                    rgb = rightRGB
                }
                let offset = (y * width + x) * 4
                bytes[offset] = rgb.0
                bytes[offset + 1] = rgb.1
                bytes[offset + 2] = rgb.2
                bytes[offset + 3] = 255
            }
        }
        return try makeCGImage(from: &bytes, width: width, height: height)
    }

    private func makeCGImage(from bytes: inout [UInt8], width: Int, height: Int) throws -> CGImage {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let context = try XCTUnwrap(CGContext(
            data: &bytes,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        return try XCTUnwrap(context.makeImage())
    }

    private func samplePixel(in image: CGImage, y: Int) throws -> (r: UInt8, g: UInt8, b: UInt8) {
        let width = image.width
        let height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let context = try XCTUnwrap(CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let row = min(max(0, y), height - 1)
        let col = width / 2
        let offset = (row * width + col) * 4
        return (pixels[offset], pixels[offset + 1], pixels[offset + 2])
    }

    private func sampleAlpha(in image: CGImage, y: Int) throws -> Double {
        let width = image.width
        let height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let context = try XCTUnwrap(CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let row = min(max(0, y), height - 1)
        let col = width / 2
        let offset = (row * width + col) * 4
        return Double(pixels[offset + 3]) / 255.0
    }
}
