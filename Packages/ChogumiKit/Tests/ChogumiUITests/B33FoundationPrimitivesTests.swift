import ChogumiModel
import ChogumiUI
import CoreGraphics
import Foundation
import SwiftUI
import XCTest

final class B33FoundationPrimitivesTests: XCTestCase {
    // MARK: - 1. 主题色板环境注入与全量语义色收口

    func testThemePaletteEnvironmentInjectionDrivesAllChogumiColorsDynamically() {
        var defaultLightEnv = EnvironmentValues()
        defaultLightEnv.colorScheme = .light

        var defaultDarkEnv = EnvironmentValues()
        defaultDarkEnv.colorScheme = .dark

        XCTAssertEqual(defaultLightEnv.chogumiThemePalette, .default)

        // 核对深色纯黑主画布与中性炭黑表面层级
        let darkCanvas = ChogumiColors.canvas.resolve(in: defaultDarkEnv)
        XCTAssertEqual(darkCanvas.red, 0, accuracy: 0.0001)
        XCTAssertEqual(darkCanvas.green, 0, accuracy: 0.0001)
        XCTAssertEqual(darkCanvas.blue, 0, accuracy: 0.0001)

        let darkElevated = ChogumiColors.elevated.resolve(in: defaultDarkEnv)
        let darkSurface = ChogumiColors.surface.resolve(in: defaultDarkEnv)
        let darkRaised = ChogumiColors.surfaceRaised.resolve(in: defaultDarkEnv)
        XCTAssertEqual(darkElevated, ChogumiThemeColorRamp.defaultDark.elevated)
        XCTAssertEqual(darkSurface, ChogumiThemeColorRamp.defaultDark.surface)
        XCTAssertEqual(darkRaised, ChogumiThemeColorRamp.defaultDark.surfaceRaised)
        for surface in [
            darkElevated,
            darkSurface,
            darkRaised,
            ChogumiColors.posterFallbackSurface.resolve(in: defaultDarkEnv),
            ChogumiColors.bbCodeMaskFill.resolve(in: defaultDarkEnv),
        ] {
            XCTAssertLessThanOrEqual(abs(surface.blue - surface.red), 0.025)
        }

        // 核对新增复用色均绑定到默认色板
        XCTAssertEqual(
            ChogumiColors.strokeStrong.resolve(in: defaultLightEnv),
            ChogumiThemeColorRamp.defaultLight.strokeStrong
        )
        XCTAssertEqual(
            ChogumiColors.positiveSoft.resolve(in: defaultDarkEnv),
            ChogumiThemeColorRamp.defaultDark.positiveSoft
        )
        XCTAssertEqual(
            ChogumiColors.warningSoft.resolve(in: defaultLightEnv),
            ChogumiThemeColorRamp.defaultLight.warningSoft
        )
        XCTAssertEqual(
            ChogumiColors.dangerSoft.resolve(in: defaultDarkEnv),
            ChogumiThemeColorRamp.defaultDark.dangerSoft
        )
        XCTAssertEqual(
            ChogumiColors.infoSoft.resolve(in: defaultLightEnv),
            ChogumiThemeColorRamp.defaultLight.infoSoft
        )
        XCTAssertEqual(
            ChogumiColors.ratingStar.resolve(in: defaultDarkEnv),
            ChogumiThemeColorRamp.defaultDark.ratingStar
        )
        XCTAssertEqual(
            ChogumiColors.gaugeBacklogTop.resolve(in: defaultLightEnv),
            ChogumiThemeColorRamp.defaultLight.gaugeBacklogTop
        )
        XCTAssertEqual(
            ChogumiColors.gaugeBacklogBottom.resolve(in: defaultDarkEnv),
            ChogumiThemeColorRamp.defaultDark.gaugeBacklogBottom
        )
        XCTAssertEqual(
            ChogumiColors.captchaPaperBacking.resolve(in: defaultLightEnv),
            ChogumiColors.captchaPaperBacking.resolve(in: defaultDarkEnv)
        )
        XCTAssertGreaterThan(ChogumiColors.captchaPaperBacking.resolve(in: defaultDarkEnv).red, 0.94)

        // 注入自定义强调色主题后，所有依赖 ChogumiColors 的令牌实时响应
        let customLightAccent = ChogumiThemeColorRamp.srgb(red: 24, green: 120, blue: 92)
        let customDarkAccent = ChogumiThemeColorRamp.srgb(red: 118, green: 224, blue: 184)
        let customPalette = ChogumiThemePalette.withAccent(
            light: customLightAccent,
            dark: customDarkAccent
        )

        var customLightEnv = defaultLightEnv
        customLightEnv.chogumiThemePalette = customPalette
        var customDarkEnv = defaultDarkEnv
        customDarkEnv.chogumiThemePalette = customPalette

        XCTAssertEqual(ChogumiColors.accent.resolve(in: customLightEnv), customLightAccent)
        XCTAssertEqual(ChogumiColors.accent.resolve(in: customDarkEnv), customDarkAccent)
        XCTAssertEqual(ChogumiColors.accentSoft.resolve(in: customLightEnv).opacity, 0.12, accuracy: 0.001)
        XCTAssertEqual(ChogumiColors.accentSoft.resolve(in: customDarkEnv).opacity, 0.16, accuracy: 0.001)
        XCTAssertEqual(ChogumiColors.coverBadgeHighlightSurface.resolve(in: customLightEnv).red, customLightAccent.red, accuracy: 0.001)
        XCTAssertEqual(ChogumiColors.coverBadgeHighlightSurface.resolve(in: customDarkEnv).green, customDarkAccent.green, accuracy: 0.001)

        // 深色强对比前景自动切为深墨色，深色底浅色高饱和强调色自动切为纯白前景
        XCTAssertGreaterThan(ChogumiColors.onAccent.resolve(in: customLightEnv).red, 0.95)
        XCTAssertLessThan(ChogumiColors.onAccent.resolve(in: customDarkEnv).red, 0.10)

        // 深色主画布在自定义强调色主题下保持纯黑 #000000
        XCTAssertEqual(ChogumiColors.canvas.resolve(in: customDarkEnv), darkCanvas)

        // 完整自定义 Ramp 替换复用色实时生效
        var bespokeDark = ChogumiThemeColorRamp.defaultDark
        bespokeDark.bbCodeMaskFill = ChogumiThemeColorRamp.srgb(red: 66, green: 66, blue: 70)
        bespokeDark.posterFallbackSurface = ChogumiThemeColorRamp.srgb(red: 36, green: 36, blue: 38)
        var bespokeEnv = defaultDarkEnv
        bespokeEnv.chogumiThemePalette = ChogumiThemePalette(light: .defaultLight, dark: bespokeDark)
        XCTAssertEqual(ChogumiColors.bbCodeMaskFill.resolve(in: bespokeEnv), bespokeDark.bbCodeMaskFill)
        XCTAssertEqual(ChogumiColors.posterFallbackSurface.resolve(in: bespokeEnv), bespokeDark.posterFallbackSurface)
    }

    @MainActor
    func testMigratedComponentsRenderWithCustomThemePalette() throws {
        let customPalette = ChogumiThemePalette.withAccent(
            light: ChogumiThemeColorRamp.srgb(red: 150, green: 72, blue: 42),
            dark: ChogumiThemeColorRamp.srgb(red: 224, green: 136, blue: 96)
        )

        let gaugeRenderer = ImageRenderer(
            content: EpisodeProgressGauge(watched: 6, aired: 10, total: 12)
                .frame(width: 220)
                .environment(\.chogumiThemePalette, customPalette)
        )
        gaugeRenderer.scale = 1.0
        XCTAssertNotNil(gaugeRenderer.cgImage)

        let posterRenderer = ImageRenderer(
            content: SubjectPoster(rawURL: nil, cornerRadius: ChogumiRadius.md)
                .frame(width: 100, height: 133)
                .environment(\.chogumiThemePalette, customPalette)
                .environment(\.colorScheme, .dark)
        )
        posterRenderer.scale = 1.0
        XCTAssertNotNil(posterRenderer.cgImage)

        let bbCodeRenderer = ImageRenderer(
            content: BBCodeView(source: "前文 [mask]剧透片段[/mask] 后文", contentKey: "b33-mask-test")
                .frame(width: 240)
                .environment(\.chogumiThemePalette, customPalette)
        )
        bbCodeRenderer.scale = 1.0
        XCTAssertNotNil(bbCodeRenderer.cgImage)
    }

    // MARK: - 2. 贴贴计数独立字阶常数

    func testReactionCountTypographyIsIndependentFromNumericBadge() {
        let expected: Font = .system(.footnote, design: .default, weight: .semibold).monospacedDigit()
        XCTAssertEqual(ChogumiTypography.reactionCount, expected)
        XCTAssertNotEqual(ChogumiTypography.reactionCount, ChogumiTypography.numericBadge)
        XCTAssertNotEqual(ChogumiTypography.reactionCount, ChogumiTypography.meta)
    }

    // MARK: - 3. 统一封面角标系统（光学暗玻璃微囊 + 22pt 语义圆标 + 强门控评分）

    func testCoverBadgeMetricsAndConcentricRadiusMath() {
        XCTAssertEqual(ChogumiCoverBadgeMetrics.inset, 6)
        XCTAssertEqual(ChogumiCoverBadgeMetrics.spacing, 4)
        XCTAssertEqual(ChogumiCoverBadgeMetrics.orbSize, 22)
        XCTAssertEqual(ChogumiCoverBadgeMetrics.orbIconSize, 11)
        XCTAssertEqual(ChogumiCoverBadgeMetrics.pillHorizontalPadding, 6.5)
        XCTAssertEqual(ChogumiCoverBadgeMetrics.pillVerticalPadding, 3.5)
        XCTAssertEqual(ChogumiCoverBadgeMetrics.unwatchedMinSide, 20)

        XCTAssertEqual(ChogumiCoverBadgeMetrics.concentricRadius(forPosterCornerRadius: ChogumiRadius.lg), 10)
        XCTAssertEqual(ChogumiCoverBadgeMetrics.concentricRadius(forPosterCornerRadius: ChogumiRadius.md), 6)
        XCTAssertEqual(ChogumiCoverBadgeMetrics.concentricRadius(forPosterCornerRadius: ChogumiRadius.sm), 4)
        XCTAssertEqual(ChogumiCoverBadgeMetrics.concentricRadius(forPosterCornerRadius: 2), 4)
    }

    func testCoverScoreBadgeGatesAllFourAppFeaturesCombinations() {
        let allOn = AppFeatures(community: true, publicRatings: true, coverScores: true, friendMarks: true)
        let ratingsOnly = AppFeatures(community: true, publicRatings: true, coverScores: false, friendMarks: true)
        let coverFlagOnly = AppFeatures(community: true, publicRatings: false, coverScores: true, friendMarks: true)
        let allOff = AppFeatures(community: false, publicRatings: false, coverScores: false, friendMarks: false)

        // 仅 publicRatings && coverScores 同时开启时才生成评分或排名
        XCTAssertEqual(
            ChogumiCoverScoreBadge.resolvedBadge(score: 8.74, rank: 12, features: allOn),
            .score("8.7")
        )
        XCTAssertEqual(
            ChogumiCoverScoreBadge.resolvedBadge(score: 0, rank: 1234, features: allOn),
            .rank("#1234")
        )
        XCTAssertNil(ChogumiCoverScoreBadge.resolvedBadge(score: 0, rank: 0, features: allOn))
        XCTAssertNil(ChogumiCoverScoreBadge.resolvedBadge(score: .nan, rank: 0, features: allOn))
        XCTAssertEqual(
            ChogumiCoverScoreBadge.resolvedBadge(score: .nan, rank: 42, features: allOn),
            .rank("#42")
        )

        // 其余三种组合全部严格返回 nil
        for gated in [ratingsOnly, coverFlagOnly, allOff] {
            XCTAssertNil(ChogumiCoverScoreBadge.resolvedBadge(score: 9.1, rank: 5, features: gated))
            XCTAssertNil(ChogumiCoverScoreBadge.resolvedBadge(score: 0, rank: 15, features: gated))
        }
    }

    func testCoverCollectionOrbFiveStateMappingAndDistinctColors() {
        let expectedSymbols: [(CollectionType, String)] = [
            (.doing, "play.fill"),
            (.done, "checkmark"),
            (.wish, "star.fill"),
            (.onHold, "pause.fill"),
            (.dropped, "xmark"),
        ]

        XCTAssertNil(ChogumiCollectionStatusSymbol.symbolName(for: .unknown))
        XCTAssertNil(ChogumiCoverCollectionOrb.symbolName(for: .unknown))
        XCTAssertEqual(ChogumiCollectionStatusSymbol.opticalOffsetX(for: .doing), ChogumiCollectionStatusSymbol.playOpticalOffsetX)
        XCTAssertEqual(ChogumiCollectionStatusSymbol.opticalOffsetX(for: .done), 0)

        for (state, symbol) in expectedSymbols {
            XCTAssertEqual(ChogumiCollectionStatusSymbol.symbolName(for: state), symbol)
            XCTAssertEqual(ChogumiCoverCollectionOrb.symbolName(for: state), symbol)
        }

        // 五态实底色在浅色与深色模式下彼此两两不同，且圆标与解耦原语指向同一语义色真源
        for scheme in [ColorScheme.light, .dark] {
            var env = EnvironmentValues()
            env.colorScheme = scheme
            let resolvedColors = expectedSymbols.map {
                let symbolColor = ChogumiCollectionStatusSymbol.semanticColor(for: $0.0).resolve(in: env)
                let orbColor = ChogumiCoverCollectionOrb.fillColor(for: $0.0).resolve(in: env)
                XCTAssertEqual(symbolColor, orbColor)
                return symbolColor
            }
            XCTAssertEqual(Set(resolvedColors).count, 5)
        }
    }

    @MainActor
    func testDecoupledCollectionStatusIconRendersAllFiveStates() throws {
        for collectionType in CollectionType.choices {
            let renderer = ImageRenderer(
                content: ChogumiCollectionStatusIcon(
                    collectionType: collectionType,
                    font: ChogumiTypography.actionPrimary
                )
                .padding(4)
            )
            renderer.scale = 1.0
            let image = try XCTUnwrap(renderer.cgImage)
            XCTAssertGreaterThan(image.width, 8)
            XCTAssertGreaterThan(image.height, 8)
        }
    }

    @MainActor
    func testCoverCollectionOrbRenders22ptAndDistinguishesPendingHalo() throws {
        for collectionType in CollectionType.choices {
            let idleRenderer = ImageRenderer(
                content: ChogumiCoverCollectionOrb(
                    collectionType: collectionType,
                    subjectType: .anime,
                    isPending: false
                )
                .padding(6)
            )
            idleRenderer.scale = 1.0

            let pendingRenderer = ImageRenderer(
                content: ChogumiCoverCollectionOrb(
                    collectionType: collectionType,
                    subjectType: .anime,
                    isPending: true
                )
                .padding(6)
            )
            pendingRenderer.scale = 1.0

            let idleImage = try XCTUnwrap(idleRenderer.cgImage)
            let pendingImage = try XCTUnwrap(pendingRenderer.cgImage)

            // 22pt 圆标 + 两侧各 6pt padding = 34×34pt，待提交光环不改变占位布局尺寸
            XCTAssertEqual(idleImage.width, 34)
            XCTAssertEqual(idleImage.height, 34)
            XCTAssertEqual(pendingImage.width, 34)
            XCTAssertEqual(pendingImage.height, 34)

            // 待提交强调光环产生清晰可见的像素差异（含 .doing 蓝色自身）
            let idleData = idleImage.dataProvider?.data as Data?
            let pendingData = pendingImage.dataProvider?.data as Data?
            XCTAssertNotNil(idleData)
            XCTAssertNotEqual(idleData, pendingData)
        }
    }

    @MainActor
    func testCoverBadgeOverlayTopRowPriorityAndTightBudgetMode() throws {
        let allOn = AppFeatures(community: true, publicRatings: true, coverScores: true, friendMarks: true)

        // 默认弹性模式：112pt 窄海报上「相同世界观」长标签与 22pt 收藏圆标并排渲染不溢出
        let standardOverlay = ChogumiCoverBadgeOverlay(posterCornerRadius: ChogumiRadius.md) {
            ChogumiCoverTagBadge(text: "相同世界观", highlighted: false)
        } topTrailing: {
            ChogumiCoverCollectionOrb(collectionType: .doing, subjectType: .anime, isPending: false)
        } bottomLeading: {
            ChogumiCoverTagBadge(text: "本作", highlighted: true)
        } bottomTrailing: {
            ChogumiCoverScoreBadge(score: 8.9, rank: 7, features: allOn)
        }
        .frame(width: 112, height: 149)

        let standardRenderer = ImageRenderer(content: standardOverlay)
        standardRenderer.scale = 1.0
        let standardImage = try XCTUnwrap(standardRenderer.cgImage)
        XCTAssertEqual(standardImage.width, 112)
        XCTAssertEqual(standardImage.height, 149)

        // 追更时间表顶行预算模式：宽幅显示双标、极窄幅自动收起左上时刻保留右上未看数
        let wideSchedule = ChogumiCoverBadgeOverlay(
            posterCornerRadius: ChogumiRadius.md,
            topRowOverflow: .hideLeadingWhenTight
        ) {
            ChogumiCoverTagBadge(text: "23:30")
        } topTrailing: {
            ChogumiCoverUnwatchedBadge(text: "3")
        } bottomLeading: {
            ChogumiCoverTagBadge(text: "第 14 集")
        }
        .frame(width: 140, height: 186)

        let tightSchedule = ChogumiCoverBadgeOverlay(
            posterCornerRadius: ChogumiRadius.md,
            topRowOverflow: .hideLeadingWhenTight
        ) {
            ChogumiCoverTagBadge(text: "23:30")
        } topTrailing: {
            ChogumiCoverUnwatchedBadge(text: "3")
        }
        .frame(width: 48, height: 64)

        let tightTrailingOnly = ChogumiCoverBadgeOverlay(
            posterCornerRadius: ChogumiRadius.md,
            topRowOverflow: .hideLeadingWhenTight
        ) {
            EmptyView()
        } topTrailing: {
            ChogumiCoverUnwatchedBadge(text: "3")
        }
        .frame(width: 48, height: 64)

        let wideRenderer = ImageRenderer(content: wideSchedule)
        wideRenderer.scale = 1.0
        XCTAssertNotNil(wideRenderer.cgImage)

        let tightRenderer = ImageRenderer(content: tightSchedule)
        tightRenderer.scale = 1.0
        let tightOnlyRenderer = ImageRenderer(content: tightTrailingOnly)
        tightOnlyRenderer.scale = 1.0

        let tightImage = try XCTUnwrap(tightRenderer.cgImage)
        let tightOnlyImage = try XCTUnwrap(tightOnlyRenderer.cgImage)
        XCTAssertEqual(
            tightImage.dataProvider?.data as Data?,
            tightOnlyImage.dataProvider?.data as Data?,
            "Tight width in hideLeadingWhenTight mode must drop leading time badge and keep trailing unwatched badge"
        )

        // 通用 20pt 计数徽章（可供工具栏筛选圆钮复用）
        let countRenderer = ImageRenderer(
            content: ChogumiCountBadge(
                text: "4",
                borderColor: ChogumiColors.canvas,
                borderWidth: 1.5
            )
        )
        countRenderer.scale = 1.0
        let countImage = try XCTUnwrap(countRenderer.cgImage)
        XCTAssertGreaterThanOrEqual(countImage.width, 20)
        XCTAssertGreaterThanOrEqual(countImage.height, 20)
    }

    // MARK: - 4. 精简后的作品详情底部拇指坞单胶囊

    @MainActor
    func testStreamlinedBottomThumbDockRendersSingleCollectionCapsuleWithoutWrapping() throws {
        let doing = UserCollectionBo(
            subjectId: 400_602,
            subjectType: .anime,
            type: .doing,
            rate: 9
        )
        let collectedPresentation = SubjectThumbDockPresentation(
            subjectType: .anime,
            collectionLoad: .ready(doing, fromCache: false)
        )
        XCTAssertTrue(collectedPresentation.isCollected)
        XCTAssertEqual(collectedPresentation.collectionType, .doing)
        XCTAssertEqual(collectedPresentation.leadingSymbolName, "play.fill")
        XCTAssertEqual(collectedPresentation.displayLabel, "在看")
        XCTAssertEqual(collectedPresentation.ratingText, "★ 9")

        let uncollectedPresentation = SubjectThumbDockPresentation(
            subjectType: .anime,
            collectionLoad: .ready(nil, fromCache: false)
        )
        XCTAssertFalse(uncollectedPresentation.isCollected)
        XCTAssertEqual(uncollectedPresentation.displayLabel, "＋ 收藏管理")
        XCTAssertNil(uncollectedPresentation.ratingText)

        let wideRenderer = ImageRenderer(
            content: SubjectBottomThumbDockView(
                presentation: collectedPresentation,
                onTapCollection: {}
            )
            .frame(width: 390)
        )
        wideRenderer.scale = 1.0

        let compactRenderer = ImageRenderer(
            content: SubjectBottomThumbDockView(
                presentation: collectedPresentation,
                onTapCollection: {}
            )
            .frame(width: 190)
        )
        compactRenderer.scale = 1.0

        let wideImage = try XCTUnwrap(wideRenderer.cgImage)
        let compactImage = try XCTUnwrap(compactRenderer.cgImage)
        XCTAssertGreaterThan(wideImage.height, 0)
        XCTAssertEqual(wideImage.height, compactImage.height)

        let uncollectedRenderer = ImageRenderer(
            content: SubjectBottomThumbDockView(
                presentation: uncollectedPresentation,
                onTapCollection: {}
            )
            .frame(width: 390)
        )
        uncollectedRenderer.scale = 1.0
        XCTAssertNotNil(uncollectedRenderer.cgImage)
    }

    // MARK: - 5. 页面过渡动画管理层收束策略矩阵

    func testTransitionPolicyResolutionMatrix() {
        for kind in ChogumiPageTransitionKind.allCases {
            let standard = ChogumiTransitionPolicy.resolve(
                kind: kind,
                reducedMotion: false
            )
            XCTAssertEqual(standard.kind, kind)
            XCTAssertEqual(standard.behavior, .systemDefault)
            XCTAssertEqual(standard.duration, 0, accuracy: 0.0001)
            XCTAssertNil(standard.resolvedAnimation)

            let reduced = ChogumiTransitionPolicy.resolve(
                kind: kind,
                reducedMotion: true
            )
            XCTAssertEqual(reduced.kind, kind)
            switch kind {
            case .push, .pop, .anchoredSheet, .fullScreenCard:
                XCTAssertEqual(reduced.behavior, .systemDefault)
                XCTAssertEqual(reduced.duration, 0, accuracy: 0.0001)
                XCTAssertNil(reduced.resolvedAnimation)
            case .sheet, .mediaViewer:
                XCTAssertEqual(reduced.behavior, .reducedCrossFade)
                XCTAssertEqual(reduced.duration, ChogumiMotion.reducedCrossFadeDuration, accuracy: 0.0001)
                XCTAssertEqual(reduced.resolvedAnimation, ChogumiMotion.reducedCrossFade)
            case .topLevel:
                XCTAssertEqual(reduced.behavior, .instant)
                XCTAssertEqual(reduced.duration, 0, accuracy: 0.0001)
                XCTAssertNil(reduced.resolvedAnimation)
            }

            let expectedInteractivePop = (kind == .push || kind == .pop)
            let expectedPreservesOpacity = (kind != .topLevel)
            XCTAssertEqual(standard.allowsInteractivePop, expectedInteractivePop)
            XCTAssertEqual(reduced.allowsInteractivePop, expectedInteractivePop)
            XCTAssertEqual(standard.preservesSourceOpacity, expectedPreservesOpacity)
            XCTAssertEqual(reduced.preservesSourceOpacity, expectedPreservesOpacity)
        }
    }

    func testTabularRelativeTimeTextFallsBackDirectlyToZeroPaddedDate() {
        let shanghai = BangumiSite.bangumiTimeZone
        let now = epochMillis(year: 2026, month: 11, day: 27, hour: 12, minute: 0, timeZone: shanghai)

        XCTAssertEqual(
            ChogumiTextFormatting.tabularRelativeTimeText(millis: now - 30_000, nowMillis: now, timeZone: shanghai),
            "刚刚"
        )
        XCTAssertEqual(
            ChogumiTextFormatting.tabularRelativeTimeText(millis: now - 3 * 3_600_000, nowMillis: now, timeZone: shanghai),
            "3 小时前"
        )
        XCTAssertEqual(
            ChogumiTextFormatting.tabularRelativeTimeText(millis: now - 86_400_000, nowMillis: now, timeZone: shanghai),
            "昨天"
        )
        XCTAssertEqual(
            ChogumiTextFormatting.tabularRelativeTimeText(millis: now - 3 * 86_400_000, nowMillis: now, timeZone: shanghai),
            "3 天前"
        )
        let tenDaysAgo = epochMillis(year: 2026, month: 11, day: 17, hour: 9, minute: 0, timeZone: shanghai)
        XCTAssertEqual(
            ChogumiTextFormatting.tabularRelativeTimeText(millis: tenDaysAgo, nowMillis: now, timeZone: shanghai),
            "11-17"
        )
        let lastYear = epochMillis(year: 2025, month: 4, day: 2, hour: 9, minute: 0, timeZone: shanghai)
        XCTAssertEqual(
            ChogumiTextFormatting.tabularRelativeTimeText(millis: lastYear, nowMillis: now, timeZone: shanghai),
            "2025-04-02"
        )
        XCTAssertEqual(
            ChogumiTextFormatting.tabularRelativeTimeText(millis: 0, nowMillis: now, timeZone: shanghai),
            ""
        )
    }

    // MARK: - 6. 等宽补零日期与同列定宽对齐原语

    func testFormatTabularPastDateZeroPaddingAndYearBoundaries() throws {
        let shanghai = BangumiSite.bangumiTimeZone
        let now = epochMillis(year: 2026, month: 11, day: 27, hour: 12, minute: 0, timeZone: shanghai)

        // 同一年补零 MM-dd
        let oct01 = epochMillis(year: 2026, month: 10, day: 1, hour: 9, minute: 0, timeZone: shanghai)
        let apr20 = epochMillis(year: 2026, month: 4, day: 20, hour: 18, minute: 30, timeZone: shanghai)
        let nov14 = epochMillis(year: 2026, month: 11, day: 14, hour: 8, minute: 15, timeZone: shanghai)
        let jan05 = epochMillis(year: 2026, month: 1, day: 5, hour: 0, minute: 1, timeZone: shanghai)

        XCTAssertEqual(ChogumiTextFormatting.formatTabularPastDate(millis: oct01, nowMillis: now, timeZone: shanghai), "10-01")
        XCTAssertEqual(ChogumiTextFormatting.formatTabularPastDate(millis: apr20, nowMillis: now, timeZone: shanghai), "04-20")
        XCTAssertEqual(ChogumiTextFormatting.formatTabularPastDate(millis: nov14, nowMillis: now, timeZone: shanghai), "11-14")
        XCTAssertEqual(ChogumiTextFormatting.formatTabularPastDate(millis: jan05, nowMillis: now, timeZone: shanghai), "01-05")

        // 跨年补零 yyyy-MM-dd
        let crossYear = epochMillis(year: 2025, month: 4, day: 2, hour: 10, minute: 0, timeZone: shanghai)
        XCTAssertEqual(
            ChogumiTextFormatting.formatTabularPastDate(millis: crossYear, nowMillis: now, timeZone: shanghai),
            "2025-04-02"
        )

        // 跨年零点时区边界校验（UTC+8 已是 2026-01-01，UTC 仍是 2025-12-31）
        let utc = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let jan1Shanghai = epochMillis(year: 2026, month: 1, day: 1, hour: 1, minute: 0, timeZone: shanghai)
        let dec31Shanghai = epochMillis(year: 2025, month: 12, day: 31, hour: 23, minute: 30, timeZone: shanghai)
        XCTAssertEqual(
            ChogumiTextFormatting.formatTabularPastDate(millis: dec31Shanghai, nowMillis: jan1Shanghai, timeZone: shanghai),
            "2025-12-31"
        )
        XCTAssertEqual(
            ChogumiTextFormatting.formatTabularPastDate(millis: dec31Shanghai, nowMillis: jan1Shanghai, timeZone: utc),
            "12-31"
        )

        // 无效时间戳返回空串
        XCTAssertEqual(ChogumiTextFormatting.formatTabularPastDate(millis: 0, nowMillis: now, timeZone: shanghai), "")
        XCTAssertEqual(ChogumiTextFormatting.formatTabularPastDate(millis: -1_000, nowMillis: now, timeZone: shanghai), "")
    }

    @MainActor
    func testTabularMetaRowMetricsAndSingleLineAlignmentAcrossRows() throws {
        XCTAssertEqual(ChogumiTabularColumnMetrics.columnSpacing, ChogumiSpacing.sm)
        XCTAssertEqual(ChogumiTabularColumnMetrics.defaultCountColumnMinWidth, 72)
        XCTAssertEqual(ChogumiTabularColumnMetrics.defaultTrailingColumnMinWidth, 80)

        let shortRow = ChogumiTabularMetaRow(
            leadingText: "小明",
            countText: "共 12 项",
            trailingText: "11-14"
        )
        .frame(width: 340)

        let longRow = ChogumiTabularMetaRow(
            leadingText: "一个特别特别特别特别特别特别特别长的目录创建者昵称",
            countText: "共 1111 项",
            trailingText: "2025-04-02"
        )
        .frame(width: 340)

        let twoColumnRow = ChogumiTabularMetaRow(
            leadingText: "长评作者",
            trailingText: "10-01"
        )
        .frame(width: 340)

        let emptyCountPlaceholderRow = ChogumiTabularMetaRow(
            leadingText: "空计数目录",
            countText: "",
            trailingText: "04-20"
        )
        .frame(width: 340)

        let shortImage = try XCTUnwrap(renderImage(shortRow))
        let longImage = try XCTUnwrap(renderImage(longRow))
        let twoColumnImage = try XCTUnwrap(renderImage(twoColumnRow))
        let emptyCountImage = try XCTUnwrap(renderImage(emptyCountPlaceholderRow))

        XCTAssertEqual(shortImage.width, 340)
        XCTAssertEqual(longImage.width, 340)
        XCTAssertEqual(twoColumnImage.width, 340)
        XCTAssertEqual(emptyCountImage.width, 340)

        // 超长左列与 4 位数计数/跨年日期绝不触发换行，行高严格一致
        XCTAssertGreaterThan(shortImage.height, 0)
        XCTAssertEqual(shortImage.height, longImage.height)
        XCTAssertEqual(shortImage.height, twoColumnImage.height)
        XCTAssertEqual(shortImage.height, emptyCountImage.height)

        // 像素级校验：右侧日期列（11-14 vs 2025-04-02）与中间计数列（共 12 项 vs 共 1111 项）右边缘严丝合缝对齐
        let shortTrailingRightX = try XCTUnwrap(rightmostOpaqueX(in: shortImage, xRange: 250..<340))
        let longTrailingRightX = try XCTUnwrap(rightmostOpaqueX(in: longImage, xRange: 250..<340))
        XCTAssertLessThanOrEqual(abs(shortTrailingRightX - longTrailingRightX), 1)

        let shortCountRightX = try XCTUnwrap(rightmostOpaqueX(in: shortImage, xRange: 170..<250))
        let longCountRightX = try XCTUnwrap(rightmostOpaqueX(in: longImage, xRange: 170..<250))
        XCTAssertLessThanOrEqual(abs(shortCountRightX - longCountRightX), 1)
    }

    @MainActor
    func testTabularMetaRowFallsBackToStackedLayoutAtAccessibilitySizesWithoutOverflow() throws {
        let narrowWidth: CGFloat = 220
        let singleLineBaseline = try XCTUnwrap(
            renderImage(
                ChogumiTabularMetaRow(
                    leadingText: "作者昵称",
                    countText: "共 1111 项",
                    trailingText: "2025-04-02"
                )
                .frame(width: 340)
            )
        )

        // 1. 窄宽容器下三列总最小宽超限时自动堆叠，总宽不溢出且高度大于单行
        let narrowView = ChogumiTabularMetaRow(
            leadingText: "北方藏书馆整理员",
            countText: "共 1111 项",
            trailingText: "2025-04-02"
        )
        .frame(width: narrowWidth)
        .fixedSize(horizontal: false, vertical: true)

        let narrowImage = try XCTUnwrap(renderImage(narrowView))
        XCTAssertEqual(narrowImage.width, Int(narrowWidth))
        XCTAssertGreaterThan(narrowImage.height, singleLineBaseline.height)

        // 2. 无障碍超大字号（accessibility4）下在标准 iPhone 卡片宽度内（320pt）不溢出容器且堆叠可读
        let accessibilityCardWidth: CGFloat = 320
        let accessibilityView = ChogumiTabularMetaRow(
            leadingText: "北方藏书馆整理员",
            countText: "共 1111 项",
            trailingText: "2025-04-02"
        )
        .environment(\.dynamicTypeSize, .accessibility4)
        .frame(width: accessibilityCardWidth)
        .fixedSize(horizontal: false, vertical: true)

        let accessibilityImage = try XCTUnwrap(renderImage(accessibilityView))
        XCTAssertLessThanOrEqual(accessibilityImage.width, Int(accessibilityCardWidth))
        XCTAssertGreaterThan(accessibilityImage.height, singleLineBaseline.height * 2)
    }

    @MainActor
    func testEditorialCornerRowAlignsZeroReplyAndMultiDigitCountsToRightRailAndStacksAtAccessibilitySizes() throws {
        let cardWidth: CGFloat = 340
        let cardPadding: CGFloat = ChogumiSpacing.md

        let zeroReplyTopic = ChogumiEditorialCornerRow(
            title: "bilibili",
            subtitle: "蝌蚪兽",
            trailingDate: "2017-11-06",
            hasTopTrailing: false
        ) {
            ChogumiReplyCountPill(count: 0)
        }
        .padding(cardPadding)
        .frame(width: cardWidth)

        let twoDigitTopic = ChogumiEditorialCornerRow(
            title: "奶一口完结之后评分可以涨到 xxx(不可能的不存在的 b38)",
            subtitle: "Rくん",
            trailingDate: "2017-10-12",
            hasTopTrailing: true
        ) {
            ChogumiReplyCountPill(count: 23)
        }
        .padding(cardPadding)
        .frame(width: cardWidth)

        let fourDigitTopic = ChogumiEditorialCornerRow(
            title: "第 6 话演出与分镜逐卡拉片讨论专楼",
            subtitle: "北方藏书馆整理员",
            trailingDate: "11-26",
            hasTopTrailing: true
        ) {
            ChogumiReplyCountPill(count: 1284)
        }
        .padding(cardPadding)
        .frame(width: cardWidth)

        let zeroImg = try XCTUnwrap(renderImage(zeroReplyTopic))
        let twoDigitImg = try XCTUnwrap(renderImage(twoDigitTopic))
        let fourDigitImg = try XCTUnwrap(renderImage(fourDigitTopic))

        // 0 回复行、2 位数回复行与 4 位数回复行底部日期全部紧贴同一右缘基准线（绝不向左漂移）
        let zeroDateRightX = try XCTUnwrap(
            rightmostOpaqueX(in: zeroImg, xRange: 200..<zeroImg.width, yRange: (zeroImg.height / 2)..<zeroImg.height)
        )
        let twoDigitDateRightX = try XCTUnwrap(
            rightmostOpaqueX(in: twoDigitImg, xRange: 200..<twoDigitImg.width, yRange: (twoDigitImg.height * 2 / 3)..<twoDigitImg.height)
        )
        let fourDigitDateRightX = try XCTUnwrap(
            rightmostOpaqueX(in: fourDigitImg, xRange: 200..<fourDigitImg.width, yRange: (fourDigitImg.height * 2 / 3)..<fourDigitImg.height)
        )
        let expectedRightRail = Int(cardWidth - cardPadding)
        XCTAssertGreaterThanOrEqual(zeroDateRightX, expectedRightRail - 4)
        XCTAssertLessThanOrEqual(abs(zeroDateRightX - twoDigitDateRightX), 1)
        XCTAssertLessThanOrEqual(abs(zeroDateRightX - fourDigitDateRightX), 1)

        // 右上回复微囊右缘与右下日期右缘落于同一垂直基准线
        let twoDigitPillRightX = try XCTUnwrap(
            rightmostOpaqueX(in: twoDigitImg, xRange: 200..<twoDigitImg.width, yRange: 0..<(twoDigitImg.height / 2))
        )
        let fourDigitPillRightX = try XCTUnwrap(
            rightmostOpaqueX(in: fourDigitImg, xRange: 200..<fourDigitImg.width, yRange: 0..<(fourDigitImg.height / 2))
        )
        XCTAssertLessThanOrEqual(abs(twoDigitPillRightX - twoDigitDateRightX), 1)
        XCTAssertLessThanOrEqual(abs(fourDigitPillRightX - fourDigitDateRightX), 1)

        // 关联目录：右上「共 N 项」与右下日期严丝合缝右对齐
        let shortIndex = ChogumiEditorialCornerRow(
            title: "胃疼大戏",
            subtitle: "雏名真白",
            trailingDate: "08-13",
            hasTopTrailing: true
        ) {
            Text(verbatim: "共 4 项")
                .font(ChogumiTypography.meta.monospacedDigit())
                .foregroundStyle(ChogumiColors.inkSecondary)
                .lineLimit(1)
        }
        .padding(cardPadding)
        .frame(width: cardWidth)

        let longIndex = ChogumiEditorialCornerRow(
            title: "历年必看动画全年代编年史总目录",
            subtitle: "编年史漫游指南",
            trailingDate: "2024-11-06",
            hasTopTrailing: true
        ) {
            Text(verbatim: "共 1280 项")
                .font(ChogumiTypography.meta.monospacedDigit())
                .foregroundStyle(ChogumiColors.inkSecondary)
                .lineLimit(1)
        }
        .padding(cardPadding)
        .frame(width: cardWidth)

        let shortIdxImg = try XCTUnwrap(renderImage(shortIndex))
        let longIdxImg = try XCTUnwrap(renderImage(longIndex))
        let shortCountRightX = try XCTUnwrap(
            rightmostOpaqueX(in: shortIdxImg, xRange: 200..<shortIdxImg.width, yRange: 0..<(shortIdxImg.height / 2))
        )
        let shortDateRightX = try XCTUnwrap(
            rightmostOpaqueX(in: shortIdxImg, xRange: 200..<shortIdxImg.width, yRange: (shortIdxImg.height / 2)..<shortIdxImg.height)
        )
        let longCountRightX = try XCTUnwrap(
            rightmostOpaqueX(in: longIdxImg, xRange: 200..<longIdxImg.width, yRange: 0..<(longIdxImg.height / 2))
        )
        let longDateRightX = try XCTUnwrap(
            rightmostOpaqueX(in: longIdxImg, xRange: 200..<longIdxImg.width, yRange: (longIdxImg.height / 2)..<longIdxImg.height)
        )
        XCTAssertLessThanOrEqual(abs(shortCountRightX - shortDateRightX), 1)
        XCTAssertLessThanOrEqual(abs(longCountRightX - longDateRightX), 1)
        XCTAssertLessThanOrEqual(abs(shortCountRightX - longCountRightX), 1)

        // 无障碍超大字号下自动堆叠不溢出容器
        let axWidth: CGFloat = 320
        let axRow = ChogumiEditorialCornerRow(
            title: "历年必看动画全年代编年史总目录",
            subtitle: "编年史漫游指南",
            trailingDate: "2024-11-06",
            hasTopTrailing: true
        ) {
            ChogumiReplyCountPill(count: 1284)
        }
        .padding(cardPadding)
        .environment(\.dynamicTypeSize, .accessibility4)
        .frame(width: axWidth)
        .fixedSize(horizontal: false, vertical: true)

        let axImg = try XCTUnwrap(renderImage(axRow))
        XCTAssertLessThanOrEqual(axImg.width, Int(axWidth))
        XCTAssertGreaterThan(axImg.height, fourDigitImg.height)
    }

    // MARK: - Helpers

    private func rightmostOpaqueX(
        in image: CGImage,
        xRange: Range<Int>,
        yRange: Range<Int>? = nil
    ) -> Int? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: &bytes,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

        let clampedLower = max(0, xRange.lowerBound)
        let clampedUpper = min(width, xRange.upperBound)
        let clampedYLower = max(0, yRange?.lowerBound ?? 0)
        let clampedYUpper = min(height, yRange?.upperBound ?? height)
        guard clampedLower < clampedUpper, clampedYLower < clampedYUpper else { return nil }

        for x in stride(from: clampedUpper - 1, through: clampedLower, by: -1) {
            for y in clampedYLower..<clampedYUpper {
                let alpha = bytes[(y * width + x) * 4 + 3]
                if alpha > 24 {
                    return x
                }
            }
        }
        return nil
    }

    @MainActor
    private func renderImage<V: View>(_ view: V) -> CGImage? {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1.0
        return renderer.cgImage
    }

    private func epochMillis(
        year: Int,
        month: Int,
        day: Int,
        hour: Int,
        minute: Int,
        second: Int = 0,
        timeZone: TimeZone
    ) -> Int64 {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let date = calendar.date(
            from: DateComponents(
                year: year,
                month: month,
                day: day,
                hour: hour,
                minute: minute,
                second: second
            )
        )!
        return Int64((date.timeIntervalSince1970 * 1000.0).rounded())
    }
}
