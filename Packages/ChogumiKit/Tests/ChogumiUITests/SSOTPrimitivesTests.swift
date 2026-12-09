import ChogumiModel
import ChogumiUI
import CoreGraphics
import SwiftUI
import XCTest

final class SSOTPrimitivesTests: XCTestCase {

    // MARK: - 1. ChogumiFlowLayout

    @MainActor
    func testChogumiFlowLayoutWrapsRowsCentersVerticallyAndClampsOversizedItems() throws {
        let wrappedView = ChogumiFlowLayout(horizontalSpacing: 8, verticalSpacing: 10) {
            Color.red.frame(width: 60, height: 20)
            Color.green.frame(width: 60, height: 30)
            Color.blue.frame(width: 60, height: 24)
            Color.orange.frame(width: 240, height: 18)
        }
        .frame(width: 140)

        let renderer = ImageRenderer(content: wrappedView)
        renderer.scale = 1.0
        let image = try XCTUnwrap(renderer.cgImage)

        // Row 1: 60 + 8 + 60 = 128 <= 140, height = max(20, 30) = 30
        // Row 2: 60 <= 140, height = 24
        // Row 3: 240 clamped to 140, height = 18
        // Total height = 30 + 10 + 24 + 10 + 18 = 92
        XCTAssertEqual(image.width, 140)
        XCTAssertEqual(image.height, 92)

        // Single-row unconstrained width equals natural sum of items + gaps
        let singleRowView = ChogumiFlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
            Color.red.frame(width: 30, height: 20)
            Color.blue.frame(width: 40, height: 20)
        }
        let singleRenderer = ImageRenderer(content: singleRowView)
        singleRenderer.scale = 1.0
        let singleImage = try XCTUnwrap(singleRenderer.cgImage)
        XCTAssertEqual(singleImage.width, 76)
        XCTAssertEqual(singleImage.height, 20)
    }

    // MARK: - 2. ChogumiPortraitCrestPalette

    func testPortraitCrestPaletteDeterminismDarkBlackAfterglowAndParity() {
        XCTAssertEqual(ChogumiPortraitCrestPalette.tonePairs.count, 6)

        let negativeSeedPair = ChogumiPortraitCrestPalette.tonePair(seed: -42)
        let positiveSeedPair = ChogumiPortraitCrestPalette.tonePair(seed: 42)
        XCTAssertEqual(negativeSeedPair, positiveSeedPair)

        for seed in [0, 1, 2, 3, 4, 5, 109_876, -999] {
            let pair = ChogumiPortraitCrestPalette.tonePair(seed: seed)
            XCTAssertEqual(ChogumiPortraitCrestPalette.primaryColor(seed: seed), pair.primary.color)

            let ambient = ChogumiPortraitCrestPalette.ambientPalette(seed: seed)
            XCTAssertEqual(ambient.darkAfterglow, AmbientRGB(r: 0, g: 0, b: 0))
            XCTAssertEqual(ambient, MonoCircularCrestView.ambientPalette(seed: seed))
        }

        // Distinct consecutive seeds cycle through all 6 pairs
        let firstSix = (0..<6).map { ChogumiPortraitCrestPalette.tonePair(seed: $0) }
        XCTAssertEqual(Set(firstSix).count, 6)
        XCTAssertEqual(ChogumiPortraitCrestPalette.tonePair(seed: 6), firstSix[0])
    }

    // MARK: - 3. ChogumiEpisodeKeycapColors

    func testEpisodeKeycapColorsMatchVisualPaletteAcrossAllFourStatesAndSchemes() {
        let mappings: [(ChogumiEpisodeKeycapColors.State, LuminousEpisodeVisualState)] = [
            (.watched, .watched),
            (.next, .nextUnwatched),
            (.aired, .airedUnwatched),
            (.unaired, .unaired),
        ]

        for colorScheme in [ColorScheme.light, ColorScheme.dark] {
            for (tokenState, visualState) in mappings {
                let tokens = ChogumiEpisodeKeycapColors.colors(for: tokenState, colorScheme: colorScheme)
                let palette = EpisodeTileVisualPalette.resolve(for: visualState, colorScheme: colorScheme)

                XCTAssertEqual(tokens.topFill, palette.topFill)
                XCTAssertEqual(tokens.bottomFill, palette.bottomFill)
                XCTAssertEqual(tokens.topBevel, palette.topBevel)
                XCTAssertEqual(tokens.bottomShade, palette.bottomShade)
                XCTAssertEqual(tokens.border, palette.border)
                XCTAssertEqual(tokens.codeColor, palette.codeColor)
                XCTAssertEqual(tokens.titleColor, palette.titleColor)
                XCTAssertEqual(tokens.metaColor, palette.metaColor)
                XCTAssertEqual(tokens.shadowColor, palette.shadowColor)
            }
        }
    }

    // MARK: - 4. PendingCommitDrainBar

    @MainActor
    func testPendingCommitDrainBarRendersWithinFixedCapsuleWithoutHorizontalExpansion() throws {
        let commitAt = CommitClock.nowNanos() + CommitClock.epCommitDelayNanos

        for reduceMotion in [false, true] {
            let pill = Text(verbatim: "+ EP 12")
                .font(ChogumiTypography.actionCompact)
                .frame(width: 90, height: 28)
                .overlay(alignment: .bottom) {
                    PendingCommitDrainBar(
                        commitAtNanos: commitAt,
                        tint: ChogumiColors.accent,
                        height: 2,
                        activeOpacity: 0.80,
                        reduceMotion: reduceMotion
                    )
                }
                .clipShape(.capsule)

            let renderer = ImageRenderer(content: pill)
            renderer.scale = 1.0
            renderer.proposedSize = ProposedViewSize(width: 360, height: 64)
            let image = try XCTUnwrap(renderer.cgImage)
            XCTAssertEqual(image.width, 90)
            XCTAssertEqual(image.height, 28)
        }
    }

    // MARK: - 5. ChogumiHorizontalProportionBar

    @MainActor
    func testHorizontalProportionBarMathAndRendering() throws {
        XCTAssertEqual(
            ChogumiHorizontalProportionBar.resolvedFillWidth(trackWidth: 200, fraction: 0.5),
            100,
            accuracy: 0.001
        )
        XCTAssertEqual(
            ChogumiHorizontalProportionBar.resolvedFillWidth(trackWidth: 200, fraction: 0, minFillWidth: 0),
            0,
            accuracy: 0.001
        )
        XCTAssertEqual(
            ChogumiHorizontalProportionBar.resolvedFillWidth(trackWidth: 200, fraction: 0, minFillWidth: 6),
            6,
            accuracy: 0.001
        )
        XCTAssertEqual(
            ChogumiHorizontalProportionBar.resolvedFillWidth(trackWidth: 200, fraction: 1.5, minFillWidth: 10),
            200,
            accuracy: 0.001
        )
        XCTAssertEqual(
            ChogumiHorizontalProportionBar.resolvedFillWidth(trackWidth: 200, fraction: -0.25, minFillWidth: 10),
            10,
            accuracy: 0.001
        )
        XCTAssertEqual(
            ChogumiHorizontalProportionBar.resolvedFillWidth(trackWidth: 200, fraction: .nan, minFillWidth: 0),
            0,
            accuracy: 0.001
        )
        XCTAssertEqual(
            ChogumiHorizontalProportionBar.resolvedFillWidth(trackWidth: 4, fraction: 0.5, minFillWidth: 10),
            4,
            accuracy: 0.001
        )

        let bar = ChogumiHorizontalProportionBar(
            fraction: 0.65,
            trackHeight: 10,
            minFillWidth: 10,
            containerHeight: 16
        )
        .frame(width: 180)

        let renderer = ImageRenderer(content: bar)
        renderer.scale = 1.0
        let image = try XCTUnwrap(renderer.cgImage)
        XCTAssertEqual(image.width, 180)
        XCTAssertEqual(image.height, 16)
    }

    // MARK: - 6. ChogumiControversyGaugeBar

    @MainActor
    func testControversyGaugeBarKnobPositionClampingAndRendering() throws {
        XCTAssertEqual(
            ChogumiControversyGaugeBar.resolvedKnobOriginX(trackWidth: 200, position: 0, knobDiameter: 16),
            0,
            accuracy: 0.001
        )
        XCTAssertEqual(
            ChogumiControversyGaugeBar.resolvedKnobOriginX(trackWidth: 200, position: 0.5, knobDiameter: 16),
            92,
            accuracy: 0.001
        )
        XCTAssertEqual(
            ChogumiControversyGaugeBar.resolvedKnobOriginX(trackWidth: 200, position: 1.0, knobDiameter: 16),
            184,
            accuracy: 0.001
        )
        XCTAssertEqual(
            ChogumiControversyGaugeBar.resolvedKnobOriginX(trackWidth: 200, position: -0.5, knobDiameter: 16),
            0,
            accuracy: 0.001
        )
        XCTAssertEqual(
            ChogumiControversyGaugeBar.resolvedKnobOriginX(trackWidth: 200, position: 1.8, knobDiameter: 16),
            184,
            accuracy: 0.001
        )
        XCTAssertEqual(
            ChogumiControversyGaugeBar.resolvedKnobOriginX(trackWidth: 200, position: .nan, knobDiameter: 16),
            0,
            accuracy: 0.001
        )
        XCTAssertEqual(
            ChogumiControversyGaugeBar.resolvedKnobOriginX(trackWidth: 10, position: 1.0, knobDiameter: 16),
            0,
            accuracy: 0.001
        )

        let gauge = ChogumiControversyGaugeBar(position: 0.42)
            .frame(width: 220)

        let renderer = ImageRenderer(content: gauge)
        renderer.scale = 1.0
        let image = try XCTUnwrap(renderer.cgImage)
        XCTAssertEqual(image.width, 220)
        XCTAssertEqual(image.height, 18)
    }

    // MARK: - 7. CollapsibleTextBlock

    @MainActor
    func testCollapsibleTextBlockTruncationLogicAndRendering() throws {
        XCTAssertFalse(CollapsibleTextBlock.isTruncatable(isExpanded: false, collapsedHeight: 0, fullHeight: 0))
        XCTAssertFalse(CollapsibleTextBlock.isTruncatable(isExpanded: false, collapsedHeight: .nan, fullHeight: 80))
        XCTAssertFalse(CollapsibleTextBlock.isTruncatable(isExpanded: false, collapsedHeight: 60, fullHeight: 61.5))
        XCTAssertTrue(CollapsibleTextBlock.isTruncatable(isExpanded: false, collapsedHeight: 60, fullHeight: 63))
        XCTAssertTrue(CollapsibleTextBlock.isTruncatable(isExpanded: true, collapsedHeight: 0, fullHeight: 0))

        let block = CollapsibleTextBlock(
            text: "这是一段用于测试可折叠文本块渲染几何的示例简介内容。",
            collapsedLineLimit: 3
        )
        .frame(width: 240)

        let renderer = ImageRenderer(content: block)
        renderer.scale = 1.0
        let image = try XCTUnwrap(renderer.cgImage)
        XCTAssertEqual(image.width, 240)
        XCTAssertGreaterThan(image.height, 0)
    }
}
