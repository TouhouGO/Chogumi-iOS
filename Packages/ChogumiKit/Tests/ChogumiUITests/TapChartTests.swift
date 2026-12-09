@testable import ChogumiUI
import CoreGraphics
import SwiftUI
import XCTest

final class TapChartTests: XCTestCase {

    // MARK: - CountBarLayout

    func testCountBarLayout100DenseBarsIn300ptHasPositiveWidthsAndAccurateHits() {
        let plotRect = CGRect(x: 0, y: 0, width: 300, height: 100)
        let values = (1...100).map(Double.init)

        let bars = CountBarLayout.layout(
            count: 100,
            values: values,
            in: plotRect,
            preferredSpacing: 6,
            minBarWidth: 2
        )

        XCTAssertEqual(bars.count, 100)
        for (offset, bar) in bars.enumerated() {
            XCTAssertEqual(bar.index, offset)
            XCTAssertGreaterThan(bar.drawnRect.width, 0, "Bar #\(offset) must have strictly positive width")
            XCTAssertGreaterThan(bar.drawnRect.height, 0, "Bar #\(offset) must have strictly positive height")
            XCTAssertGreaterThanOrEqual(bar.drawnRect.minX, plotRect.minX - 1e-6)
            XCTAssertLessThanOrEqual(bar.drawnRect.maxX, plotRect.maxX + 1e-6)
            XCTAssertGreaterThanOrEqual(bar.drawnRect.minY, plotRect.minY - 1e-6)
            XCTAssertEqual(bar.drawnRect.maxY, plotRect.maxY, accuracy: 1e-6)
            XCTAssertEqual(bar.hitRect.minY, plotRect.minY, accuracy: 1e-6)
            XCTAssertEqual(bar.hitRect.maxY, plotRect.maxY, accuracy: 1e-6)
        }

        // Adjacent column hitRects meet seamlessly at midpoints with zero overlap.
        XCTAssertEqual(bars[0].hitRect.minX, plotRect.minX, accuracy: 1e-6)
        XCTAssertEqual(bars[99].hitRect.maxX, plotRect.maxX, accuracy: 1e-6)
        for i in 0..<(bars.count - 1) {
            XCTAssertEqual(bars[i].hitRect.maxX, bars[i + 1].hitRect.minX, accuracy: 1e-6)
            XCTAssertLessThanOrEqual(bars[i].drawnRect.maxX, bars[i + 1].drawnRect.minX + 1e-6)
        }

        let marks = bars.map { bar in
            ChartMark(
                id: bar.index,
                drawnRect: bar.drawnRect,
                hitRect: bar.hitRect,
                accessibilityLabel: "第 \(bar.index + 1) 集"
            )
        }

        // Tapping bar #0 hits #0 (both on the drawn bar and in the column whitespace above it).
        let bar0Center = CGPoint(x: bars[0].drawnRect.midX, y: bars[0].drawnRect.midY)
        let bar0ColumnTop = CGPoint(x: bars[0].drawnRect.midX, y: 4)
        XCTAssertEqual(TapChartGeometry.markAt(point: bar0Center, marks: marks)?.id, 0)
        XCTAssertEqual(TapChartGeometry.markAt(point: bar0ColumnTop, marks: marks)?.id, 0)

        // Tapping bar #99 hits #99 (including on its drawn center and right canvas boundary).
        let bar99Center = CGPoint(x: bars[99].drawnRect.midX, y: bars[99].drawnRect.midY)
        let bar99RightEdge = CGPoint(x: plotRect.maxX, y: 10)
        XCTAssertEqual(TapChartGeometry.markAt(point: bar99Center, marks: marks)?.id, 99)
        XCTAssertEqual(TapChartGeometry.markAt(point: bar99RightEdge, marks: marks)?.id, 99)

        // Every single bar hits itself at its drawn center.
        for bar in bars {
            let point = CGPoint(x: bar.drawnRect.midX, y: bar.drawnRect.midY)
            XCTAssertEqual(TapChartGeometry.markAt(point: point, marks: marks)?.id, bar.index)
        }
    }

    func testCountBarLayoutUltraDenseAndZeroBarsStayDrawable() {
        let plotRect = CGRect(x: 10, y: 5, width: 300, height: 80)
        let values = Array(repeating: 0.0, count: 400)
        let bars = CountBarLayout.layout(
            count: 400,
            values: values,
            in: plotRect,
            preferredSpacing: 6,
            minBarWidth: 2
        )

        XCTAssertEqual(bars.count, 400)
        for bar in bars {
            XCTAssertGreaterThan(bar.drawnRect.width, 0)
            XCTAssertGreaterThan(bar.drawnRect.height, 0)
            XCTAssertGreaterThanOrEqual(bar.drawnRect.minX, plotRect.minX - 1e-6)
            XCTAssertLessThanOrEqual(bar.drawnRect.maxX, plotRect.maxX + 1e-6)
        }

        XCTAssertTrue(CountBarLayout.layout(count: 0, values: [], in: plotRect).isEmpty)
        XCTAssertTrue(CountBarLayout.layout(count: 5, values: [1, 2], in: .zero).isEmpty)
    }

    func testCountBarAxisLabelIndicesThinsByWidthBudget() {
        // Sparse: all 10 labels fit in 300pt when each needs 28pt.
        let sparse = CountBarLayout.axisLabelIndices(count: 10, plotWidth: 300, minLabelWidth: 28)
        XCTAssertEqual(sparse, Array(0..<10))

        // Dense: 100 bars in 300pt with 30pt label width must thin to <= 10 non-overlapping labels, keeping 0 and 99.
        let dense = CountBarLayout.axisLabelIndices(count: 100, plotWidth: 300, minLabelWidth: 30)
        XCTAssertEqual(dense.first, 0)
        XCTAssertEqual(dense.last, 99)
        XCTAssertLessThanOrEqual(dense.count, 10)
        XCTAssertEqual(dense, dense.sorted())
        XCTAssertEqual(Set(dense).count, dense.count)

        func clampedSpan(for index: Int) -> (left: Double, right: Double) {
            let center = (Double(index) + 0.5) * 300.0 / 100.0
            let left = min(max(0, center - 15.0), 270.0)
            return (left, left + 30.0)
        }
        for i in 0..<(dense.count - 1) {
            let current = clampedSpan(for: dense[i])
            let next = clampedSpan(for: dense[i + 1])
            XCTAssertLessThanOrEqual(current.right, next.left + 1e-9)
        }

        // Ultra-narrow: only index 0 fits.
        XCTAssertEqual(CountBarLayout.axisLabelIndices(count: 10, plotWidth: 20, minLabelWidth: 30), [0])
        XCTAssertTrue(CountBarLayout.axisLabelIndices(count: 0, plotWidth: 300, minLabelWidth: 30).isEmpty)
    }

    // MARK: - ProportionalStripLayout

    func testProportionalStripLayoutExtremeWeightsAndZeroWeightSegment() {
        let stripRect = CGRect(x: 0, y: 0, width: 300, height: 20)
        let weights: [Double] = [9_999, 0, 1, 1, 1]

        let segments = ProportionalStripLayout.layout(weights: weights, in: stripRect, gap: 2)

        // Zero-weight index 1 produces no segment and no hit mark.
        XCTAssertEqual(segments.map(\.index), [0, 2, 3, 4])
        XCTAssertEqual(segments.last?.drawnRect.maxX ?? 0, stripRect.maxX, accuracy: 1e-6)

        for segment in segments {
            XCTAssertEqual(segment.drawnRect, segment.hitRect)
            XCTAssertGreaterThanOrEqual(segment.drawnRect.width, 4 - 1e-6)
            XCTAssertEqual(segment.drawnRect.height, 20, accuracy: 1e-6)
        }
        for i in 0..<(segments.count - 1) {
            XCTAssertLessThanOrEqual(segments[i].drawnRect.maxX, segments[i + 1].drawnRect.minX + 1e-6)
        }

        let marks = segments.map { segment in
            ChartMark(
                id: segment.index,
                drawnRect: segment.drawnRect,
                accessibilityLabel: "段 \(segment.index)"
            )
        }
        XCTAssertFalse(marks.contains { $0.id == 1 })

        for segment in segments {
            let center = CGPoint(x: segment.drawnRect.midX, y: segment.drawnRect.midY)
            XCTAssertEqual(TapChartGeometry.markAt(point: center, marks: marks)?.id, segment.index)
        }
    }

    func testProportionalStripLayoutCompressedAndDegenerateInputs() {
        let narrow = CGRect(x: 0, y: 0, width: 14, height: 20)
        let compressed = ProportionalStripLayout.layout(
            weights: [9_999, 1, 1, 1, 1],
            in: narrow,
            gap: 2,
            minSegmentWidth: 4
        )
        XCTAssertEqual(compressed.count, 5)
        XCTAssertEqual(compressed.last?.drawnRect.maxX ?? 0, 14, accuracy: 1e-6)
        for segment in compressed {
            XCTAssertGreaterThan(segment.drawnRect.width, 0)
        }

        // Single positive segment ignores surrounding zeros/negatives and fills the full rect.
        let single = ProportionalStripLayout.layout(weights: [0, 7, -3, 0], in: narrow, gap: 2)
        XCTAssertEqual(single.count, 1)
        XCTAssertEqual(single[0].index, 1)
        XCTAssertEqual(single[0].drawnRect, narrow)

        // Raw proportions when minSegmentWidth is 0 still respect gap budget and exact share proportions.
        let rawStrip = CGRect(x: 0, y: 0, width: 300, height: 20)
        let rawSegments = ProportionalStripLayout.layout(
            weights: [4, 3, 2, 1],
            in: rawStrip,
            gap: 0,
            minSegmentWidth: 0
        )
        XCTAssertEqual(rawSegments.map { Double($0.drawnRect.width) }, [120, 90, 60, 30])

        XCTAssertTrue(ProportionalStripLayout.layout(weights: [0, 0, -1], in: narrow, gap: 2).isEmpty)
        XCTAssertTrue(ProportionalStripLayout.layout(weights: [1, 2], in: .zero, gap: 2).isEmpty)
    }

    // MARK: - LinePointLayout

    func testLinePointLayout24DensePointsIn300ptSplitsAtMidlines() {
        let plotRect = CGRect(x: 0, y: 0, width: 300, height: 136)
        let count = 24
        let points: [CGPoint] = (0..<count).map { index in
            let x = 16.0 + Double(index) * (300.0 - 32.0) / Double(count - 1)
            let y = 24.0 + Double(index % 5) * 18.0
            return CGPoint(x: x, y: y)
        }

        let placed = LinePointLayout.layout(points: points, in: plotRect)
        XCTAssertEqual(placed.count, count)
        XCTAssertEqual(placed[0].hitRect.minX, 0, accuracy: 1e-6)
        XCTAssertEqual(placed[count - 1].hitRect.maxX, 300, accuracy: 1e-6)

        for i in 0..<(count - 1) {
            let expectedMidline = (points[i].x + points[i + 1].x) / 2
            XCTAssertEqual(placed[i].hitRect.maxX, expectedMidline, accuracy: 1e-6)
            XCTAssertEqual(placed[i + 1].hitRect.minX, expectedMidline, accuracy: 1e-6)
        }

        let marks = placed.map { point in
            ChartMark(
                id: point.index,
                drawnRect: point.drawnRect,
                hitRect: point.hitRect,
                accessibilityLabel: "第 \(point.index + 1) 集"
            )
        }

        // Tapping point #0 hits #0 (NOT #1), both on the dot and in column whitespace.
        XCTAssertEqual(TapChartGeometry.markAt(point: points[0], marks: marks)?.id, 0)
        XCTAssertEqual(TapChartGeometry.markAt(point: CGPoint(x: points[0].x, y: 120), marks: marks)?.id, 0)
        XCTAssertEqual(TapChartGeometry.markAt(point: points[11], marks: marks)?.id, 11)
        XCTAssertEqual(TapChartGeometry.markAt(point: points[23], marks: marks)?.id, 23)

        // Just left vs just right of midline between #0 and #1 hits #0 vs #1.
        let midline01 = (points[0].x + points[1].x) / 2
        XCTAssertEqual(TapChartGeometry.markAt(point: CGPoint(x: midline01 - 0.5, y: 100), marks: marks)?.id, 0)
        XCTAssertEqual(TapChartGeometry.markAt(point: CGPoint(x: midline01 + 0.5, y: 100), marks: marks)?.id, 1)
    }

    func testLinePointLayoutCoincidentXDisambiguatesByDrawnCenter() {
        let plotRect = CGRect(x: 0, y: 0, width: 200, height: 100)
        let points = [CGPoint(x: 40, y: 20), CGPoint(x: 40, y: 80), CGPoint(x: 160, y: 50)]
        let placed = LinePointLayout.layout(points: points, in: plotRect)
        let marks = placed.map {
            ChartMark(id: $0.index, drawnRect: $0.drawnRect, hitRect: $0.hitRect, accessibilityLabel: "\($0.index)")
        }

        XCTAssertEqual(TapChartGeometry.markAt(point: CGPoint(x: 40, y: 10), marks: marks)?.id, 0)
        XCTAssertEqual(TapChartGeometry.markAt(point: CGPoint(x: 40, y: 90), marks: marks)?.id, 1)
        XCTAssertEqual(TapChartGeometry.markAt(point: CGPoint(x: 199, y: 50), marks: marks)?.id, 2)
    }

    // MARK: - TapChartGeometry.markAt

    func testMarkAtTieBreakPicksNearestDrawnCenterNotDeclarationOrder() {
        // Three short narrow bars whose expanded hitRects intentionally overlap.
        let bars: [ChartMark<Int>] = [2.0, 5.0, 8.0].enumerated().map { index, centerX in
            ChartMark(
                id: index,
                drawnRect: CGRect(x: centerX - 1, y: 40, width: 2, height: 10),
                hitRect: CGRect(x: centerX - 4, y: 0, width: 8, height: 50),
                accessibilityLabel: "\(index)"
            )
        }

        // Direct hit inside drawnRect picks that bar, never later-declared bars whose hitRect overlaps.
        XCTAssertEqual(TapChartGeometry.markAt(point: CGPoint(x: 2, y: 45), marks: bars)?.id, 0)
        XCTAssertEqual(TapChartGeometry.markAt(point: CGPoint(x: 5, y: 45), marks: bars)?.id, 1)

        // Expanded hitRect overlap above the bars picks nearest drawnRect center.
        XCTAssertEqual(TapChartGeometry.markAt(point: CGPoint(x: 2, y: 10), marks: bars)?.id, 0)
        XCTAssertEqual(TapChartGeometry.markAt(point: CGPoint(x: 5.4, y: 10), marks: bars)?.id, 1)
        XCTAssertEqual(TapChartGeometry.markAt(point: CGPoint(x: 11, y: 10), marks: bars)?.id, 2)

        // Overlapping drawnRects (dense dots) pick nearest drawnRect center.
        let denseDots: [ChartMark<Int>] = [10.0, 13.0, 16.0].enumerated().map { index, centerX in
            ChartMark(
                id: index,
                drawnRect: CGRect(x: centerX - 5, y: 0, width: 10, height: 10),
                accessibilityLabel: "\(index)"
            )
        }
        XCTAssertEqual(TapChartGeometry.markAt(point: CGPoint(x: 10, y: 5), marks: denseDots)?.id, 0)
        XCTAssertEqual(TapChartGeometry.markAt(point: CGPoint(x: 13.4, y: 5), marks: denseDots)?.id, 1)
        XCTAssertEqual(TapChartGeometry.markAt(point: CGPoint(x: 20, y: 5), marks: denseDots)?.id, 2)
    }

    func testMarkAtDirectDrawnHitBeatsCloserExpandedHitRect() {
        let wideMark = ChartMark(
            id: "wide",
            drawnRect: CGRect(x: 0, y: 0, width: 20, height: 20),
            accessibilityLabel: "wide"
        )
        let neighborMark = ChartMark(
            id: "neighbor",
            drawnRect: CGRect(x: 21, y: 0, width: 4, height: 20),
            hitRect: CGRect(x: 15, y: 0, width: 15, height: 20),
            accessibilityLabel: "neighbor"
        )

        // Point (19, 10) is directly inside wideMark.drawnRect even though neighborMark's center is closer.
        XCTAssertEqual(
            TapChartGeometry.markAt(point: CGPoint(x: 19, y: 10), marks: [wideMark, neighborMark])?.id,
            "wide"
        )
    }

    func testMarkAtIgnoresZeroSizeAndInvalidRects() {
        let zeroWidth = ChartMark(
            id: "zeroW",
            drawnRect: CGRect(x: 10, y: 10, width: 0, height: 20),
            hitRect: CGRect(x: 0, y: 0, width: 100, height: 100),
            accessibilityLabel: "zeroW"
        )
        let zeroHeight = ChartMark(
            id: "zeroH",
            drawnRect: CGRect(x: 10, y: 10, width: 20, height: 0),
            hitRect: CGRect(x: 0, y: 0, width: 100, height: 100),
            accessibilityLabel: "zeroH"
        )
        let negativeWidth = ChartMark(
            id: "negW",
            drawnRect: CGRect(x: 10, y: 10, width: -5, height: 20),
            hitRect: CGRect(x: 0, y: 0, width: 100, height: 100),
            accessibilityLabel: "negW"
        )
        let nanRect = ChartMark(
            id: "nan",
            drawnRect: CGRect(x: CGFloat.nan, y: 0, width: 10, height: 10),
            hitRect: CGRect(x: 0, y: 0, width: 100, height: 100),
            accessibilityLabel: "nan"
        )
        let valid = ChartMark(
            id: "valid",
            drawnRect: CGRect(x: 40, y: 10, width: 10, height: 20),
            accessibilityLabel: "valid"
        )

        let marks = [zeroWidth, zeroHeight, negativeWidth, nanRect, valid]
        XCTAssertEqual(TapChartGeometry.validMarks(in: marks).map(\.id), ["valid"])
        XCTAssertNil(TapChartGeometry.markAt(point: CGPoint(x: 10, y: 15), marks: marks, slop: 0))
        XCTAssertNil(TapChartGeometry.markAt(point: CGPoint(x: 10, y: 15), marks: marks, slop: 8))
        XCTAssertEqual(TapChartGeometry.markAt(point: CGPoint(x: 45, y: 15), marks: marks)?.id, "valid")
        XCTAssertNil(TapChartGeometry.markAt(point: CGPoint(x: CGFloat.nan, y: 15), marks: marks))
    }

    func testMarkAtSlopFallbackAndCalloutPlacement() {
        let left = ChartMark(id: 0, drawnRect: CGRect(x: 0, y: 0, width: 10, height: 10), accessibilityLabel: "左")
        let right = ChartMark(id: 1, drawnRect: CGRect(x: 12, y: 0, width: 10, height: 10), accessibilityLabel: "右")
        let marks = [left, right]

        XCTAssertNil(TapChartGeometry.markAt(point: CGPoint(x: 11, y: 5), marks: marks, slop: 0))
        XCTAssertEqual(TapChartGeometry.markAt(point: CGPoint(x: 10.5, y: 5), marks: marks, slop: 8)?.id, 0)
        XCTAssertEqual(TapChartGeometry.markAt(point: CGPoint(x: 11.5, y: 5), marks: marks, slop: 8)?.id, 1)
        XCTAssertNil(TapChartGeometry.markAt(point: CGPoint(x: 40, y: 5), marks: marks, slop: 8))

        let bounds = CGRect(x: 0, y: 0, width: 300, height: 100)
        let calloutSize = CGSize(width: 80, height: 24)

        // Left-edge mark near bottom: stays above and clamps horizontally inside bounds.
        let bottomLeftMark = ChartMark(id: 0, drawnRect: CGRect(x: 0, y: 60, width: 4, height: 40), accessibilityLabel: "0")
        let bottomLeftPlacement = TapChartGeometry.calloutPlacement(
            for: bottomLeftMark,
            in: bounds,
            calloutSize: calloutSize
        )
        XCTAssertTrue(bottomLeftPlacement.showsAbove)
        XCTAssertEqual(bottomLeftPlacement.center.x, 44, accuracy: 1e-6)
        XCTAssertEqual(bottomLeftPlacement.center.y, 42, accuracy: 1e-6)

        // Top-edge mark with room below: flips below the drawnRect.
        let topRightMark = ChartMark(id: 1, drawnRect: CGRect(x: 296, y: 0, width: 4, height: 20), accessibilityLabel: "1")
        let topRightPlacement = TapChartGeometry.calloutPlacement(
            for: topRightMark,
            in: bounds,
            calloutSize: calloutSize
        )
        XCTAssertFalse(topRightPlacement.showsAbove)
        XCTAssertEqual(topRightPlacement.center.x, 256, accuracy: 1e-6)
        XCTAssertEqual(topRightPlacement.center.y, 38, accuracy: 1e-6)
    }

    func testScrubAxisLatchesInitialDirectionAcrossDiagonalDrift() {
        let verticalStart = TapChartGeometry.resolvedScrubAxis(
            current: .undecided,
            translation: CGSize(width: 3, height: 16)
        )
        XCTAssertEqual(verticalStart, .vertical)
        // Once latched vertical, drifting horizontally must stay locked out for the gesture.
        XCTAssertEqual(
            TapChartGeometry.resolvedScrubAxis(
                current: verticalStart,
                translation: CGSize(width: 48, height: 16)
            ),
            .vertical
        )

        let horizontalStart = TapChartGeometry.resolvedScrubAxis(
            current: .undecided,
            translation: CGSize(width: 16, height: 3)
        )
        XCTAssertEqual(horizontalStart, .horizontal)
        // Once latched horizontal, vertical drift keeps scrubbing cleanly.
        XCTAssertEqual(
            TapChartGeometry.resolvedScrubAxis(
                current: horizontalStart,
                translation: CGSize(width: 16, height: 48)
            ),
            .horizontal
        )
    }

    @MainActor
    func testTapChartViewInitializersConstructCleanly() {
        let defaultView = TapChartView<Int, TapChartCallout>(accessibilityLabel: "测试柱图") { size in
            let bars = CountBarLayout.layout(
                count: 3,
                values: [1, 3, 2],
                in: CGRect(origin: .zero, size: size)
            )
            let marks = bars.map {
                ChartMark(id: $0.index, drawnRect: $0.drawnRect, hitRect: $0.hitRect, accessibilityLabel: "\($0.index)")
            }
            return TapChartLayout(marks: marks) { context, mark, isSelected in
                context.fill(Path(mark.drawnRect), with: .color(isSelected ? .accentColor : .secondary))
            }
        }
        XCTAssertNotNil(defaultView.body)

        let customView = TapChartView(accessibilityLabel: "自定义气泡柱图") { size in
            let segments = ProportionalStripLayout.layout(
                weights: [3, 1],
                in: CGRect(origin: .zero, size: size),
                gap: 2
            )
            let marks = segments.map {
                ChartMark(id: $0.index, drawnRect: $0.drawnRect, accessibilityLabel: "段 \($0.index)")
            }
            return TapChartLayout(marks: marks) { context, mark, _ in
                context.fill(Path(mark.drawnRect), with: .color(.accentColor))
            }
        } callout: { mark in
            Text(verbatim: mark.accessibilityLabel)
        }
        XCTAssertNotNil(customView.body)

        let unobscuredView = TapChartView<Int, EmptyView>(
            accessibilityLabel: "顶栏无遮挡实时读数柱图",
            onSelectionChanged: { _ in }
        ) { size in
            let bars = CountBarLayout.layout(
                count: 2,
                values: [2, 5],
                in: CGRect(origin: .zero, size: size)
            )
            let marks = bars.map {
                ChartMark(id: $0.index, drawnRect: $0.drawnRect, hitRect: $0.hitRect, accessibilityLabel: "\($0.index)")
            }
            return TapChartLayout(marks: marks) { context, mark, _ in
                context.fill(Path(mark.drawnRect), with: .color(.accentColor))
            }
        }
        XCTAssertNotNil(unobscuredView.body)
    }

    func testGroupedChartMarksDeduplicateAccessibilityWithUnionBounds() {
        let m1 = ChartMark(id: 0, drawnRect: CGRect(x: 0, y: 0, width: 10, height: 10), accessibilityLabel: "10 分", groupKey: "score:10")
        let m2 = ChartMark(id: 1, drawnRect: CGRect(x: 14, y: 0, width: 10, height: 10), accessibilityLabel: "10 分", groupKey: "score:10")
        let m3 = ChartMark(id: 2, drawnRect: CGRect(x: 28, y: 0, width: 10, height: 10), accessibilityLabel: "9 分", groupKey: "score:9")
        let ungrouped = ChartMark(id: 3, drawnRect: CGRect(x: 0, y: 20, width: 10, height: 10), accessibilityLabel: "独立")

        let a11y = TapChartGeometry.accessibilityMarks(in: [m1, m2, m3, ungrouped])
        XCTAssertEqual(a11y.count, 3)
        XCTAssertEqual(a11y[0].groupKey, "score:10")
        XCTAssertEqual(a11y[0].drawnRect, CGRect(x: 0, y: 0, width: 24, height: 10))
        XCTAssertEqual(a11y[1].groupKey, "score:9")
        XCTAssertEqual(a11y[2].id, 3)
    }
}
