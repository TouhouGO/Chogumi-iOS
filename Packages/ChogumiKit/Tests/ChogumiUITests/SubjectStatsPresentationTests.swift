import ChogumiModel
import ChogumiUI
import CoreGraphics
import XCTest

final class SubjectStatsPresentationTests: XCTestCase {

    // MARK: - Hero Presentation

    func testHeroDeriveScoreRankVotesAndSignedPersonalDelta() {
        let subject = SubjectBo(
            id: 400_602,
            type: .anime,
            name: "葬送のフリーレン",
            nameCn: "葬送的芙莉莲",
            date: "2023-09-29",
            ratingScore: 8.75,
            ratingRank: 6,
            ratingTotal: 28_410
        )

        let higher = SubjectStatsHeroPresentation.derive(subject: subject, myRate: 9)
        XCTAssertEqual(higher.displayTitle, "葬送的芙莉莲")
        XCTAssertEqual(higher.subtitleParts, ["动画", "2023-09-29"])
        XCTAssertEqual(higher.scoreText, "8.75")
        XCTAssertEqual(higher.rankText, "全站 #6")
        XCTAssertEqual(higher.votesText, "28,410 人评分")
        XCTAssertEqual(higher.myRate, 9)
        XCTAssertEqual(higher.personalDeltaText, "+0.25")
        XCTAssertTrue(higher.isDeltaNonNegative)

        let lower = SubjectStatsHeroPresentation.derive(subject: subject, myRate: 7)
        XCTAssertEqual(lower.myRate, 7)
        XCTAssertEqual(lower.personalDeltaText, "-1.75")
        XCTAssertFalse(lower.isDeltaNonNegative)

        let unratedPersonal = SubjectStatsHeroPresentation.derive(subject: subject, myRate: 0)
        XCTAssertNil(unratedPersonal.myRate)
        XCTAssertNil(unratedPersonal.personalDeltaText)

        let unratedSubject = SubjectBo(id: 1, type: .book, name: "Untagged", nameCn: "")
        let emptyHero = SubjectStatsHeroPresentation.derive(subject: unratedSubject, myRate: 8)
        XCTAssertEqual(emptyHero.scoreText, "—")
        XCTAssertNil(emptyHero.rankText)
        XCTAssertNil(emptyHero.votesText)
        XCTAssertEqual(emptyHero.myRate, 8)
        XCTAssertNil(emptyHero.personalDeltaText)

        // IEEE -0.00 normalization: 8 - 8.004 rounds to -0.0, must format "+0.00" (never "-0.00").
        let nearZeroSubject = SubjectBo(id: 2, type: .anime, name: "NearZero", nameCn: "", ratingScore: 8.004)
        let nearZeroHero = SubjectStatsHeroPresentation.derive(subject: nearZeroSubject, myRate: 8)
        XCTAssertEqual(nearZeroHero.personalDeltaText, "+0.00")
        XCTAssertTrue(nearZeroHero.isDeltaNonNegative)
    }

    // MARK: - Module Policy & Default Controversy Injection

    func testResolvingDefaultControversyInsertsOnceAndPreservesHiddenState() {
        let base = defaultStatsLayout()
        XCTAssertFalse(base.contains(where: { $0.data == .controversy }))

        let resolved = SubjectStatsModulePolicy.resolvingDefaultControversy(in: base)
        XCTAssertEqual(resolved.count, base.count + 1)
        XCTAssertEqual(resolved[0].data, .rating)
        XCTAssertEqual(resolved[1].data, .controversy)
        XCTAssertEqual(resolved[1].drawing, .controversySpectrum)
        XCTAssertFalse(resolved[1].hidden)

        // Idempotent when already present, and preserves explicit user hiding.
        let hidden = resolved.withoutStatsModule(id: resolved[1].id)
        let resolvedAgain = SubjectStatsModulePolicy.resolvingDefaultControversy(in: hidden)
        XCTAssertEqual(resolvedAgain.count, hidden.count)
        XCTAssertTrue(resolvedAgain.first(where: { $0.data == .controversy })?.hidden == true)

        // Appends cleanly when layout has no `.rating` entry.
        let withoutRating = [StatsModule(id: "default:COLLECTION", data: .collection, drawing: .collectionFlow)]
        let appended = SubjectStatsModulePolicy.resolvingDefaultControversy(in: withoutRating)
        XCTAssertEqual(appended.map(\.data), [.collection, .controversy])
    }

    func testDependencyStateAndVisibleModulesIsolatePartial502Failures() {
        let layout = SubjectStatsModulePolicy.resolvingDefaultControversy(in: defaultStatsLayout())
        let failure502 = Failure.http(status: 502)

        XCTAssertEqual(
            SubjectStatsModulePolicy.dependencyState(
                for: .statusRating,
                ratingSplit: .failed(failure502),
                episodes: .ready([], fromCache: false),
                series: .ready(SubjectSeries(before: [], after: []), fromCache: false),
                recs: .ready([], fromCache: false)
            ),
            .failed(failure502)
        )
        XCTAssertEqual(
            SubjectStatsModulePolicy.dependencyState(
                for: .rating,
                ratingSplit: .failed(failure502),
                episodes: .failed(failure502),
                series: .failed(failure502),
                recs: .failed(failure502)
            ),
            .ready
        )

        // Only rating & collection have data; ratingSplit failed (must remain visible for inline retry);
        // episodes & recs & series are ready with empty data (must auto-collapse).
        let visible = SubjectStatsModulePolicy.visibleModules(
            layout: layout,
            available: [.rating, .controversy, .collection],
            ratingSplit: .failed(failure502),
            episodes: .ready([], fromCache: false),
            series: .ready(SubjectSeries(before: [], after: []), fromCache: false),
            recs: .ready([], fromCache: false)
        )
        let visibleData = Set(visible.map(\.data))
        XCTAssertTrue(visibleData.contains(.rating))
        XCTAssertTrue(visibleData.contains(.controversy))
        XCTAssertTrue(visibleData.contains(.statusRating))
        XCTAssertTrue(visibleData.contains(.collection))
        XCTAssertFalse(visibleData.contains(.lifeline))
        XCTAssertFalse(visibleData.contains(.episodeDiscussion))
        XCTAssertFalse(visibleData.contains(.series))
        XCTAssertFalse(visibleData.contains(.recommendations))
    }

    // MARK: - Default Insights (Zero Middle Dots, Zero Instructional Prose)

    func testDefaultInsightsCoverAll12DimensionsCleanly() {
        let subject = SubjectBo(
            id: 400_602,
            type: .anime,
            name: "Frieren",
            nameCn: "葬送的芙莉莲",
            date: "2023-09-29",
            ratingScore: 8.75,
            ratingRank: 6,
            ratingTotal: 28_410,
            ratingCounts: [160, 120, 180, 310, 620, 1480, 3620, 7950, 8240, 5730],
            collectionTotal: 54_200,
            eps: 28,
            collectionWish: 12_840,
            collectionCollect: 32_150,
            collectionDoing: 5_420,
            collectionOnHold: 2_310,
            collectionDropped: 1_480,
            tags: [TagBo(name: "奇幻", count: 4820), TagBo(name: "治愈", count: 4310)]
        )
        let split = SubjectRatingSplit(
            byCollection: [
                .done: [10, 10, 10, 10, 20, 40, 100, 300, 400, 300],
                .dropped: [100, 80, 70, 50, 40, 30, 10, 5, 2, 1],
            ],
            byAirPhase: [
                .before: [5, 5, 5, 5, 10, 20, 40, 80, 60, 40],
                .airing: [10, 10, 10, 10, 20, 50, 120, 300, 350, 250],
                .after: [10, 10, 10, 10, 20, 40, 110, 280, 320, 240],
            ],
            byTotalCollects: [
                1: [5, 5, 5, 5, 10, 20, 40, 90, 110, 120],
                500: [5, 5, 5, 5, 10, 25, 60, 140, 130, 80],
            ],
            byRegdate: [
                30: [5, 5, 5, 5, 10, 20, 50, 100, 120, 130],
                1825: [5, 5, 5, 5, 10, 30, 70, 160, 150, 90],
            ]
        )
        let episodes = (1...12).map { idx in
            EpisodeBo(
                id: idx,
                subjectId: subject.id,
                type: EpisodeType.normal,
                sort: Double(idx),
                airdate: "2023-10-\(String(format: "%02d", idx))",
                comment: idx * 80
            )
        }
        let series = SubjectSeries(
            before: [],
            after: [
                SubjectRelationBo(
                    id: 515_759,
                    type: .anime,
                    name: "S2",
                    nameCn: "第二季",
                    images: nil,
                    relationId: 3,
                    order: 1,
                    nsfw: false,
                    score: 8.8
                )
            ]
        )
        let recs = [SubjectBo(id: 10_440, type: .anime, name: "Mushishi", nameCn: "虫师", ratingScore: 8.71)]

        let stats = subjectStatsOf(
            input: SubjectStatsInput(
                subject: subject,
                split: split,
                myRate: 9,
                episodes: episodes,
                watchStates: [:],
                series: series,
                recentCollectTimesMillis: []
            ),
            today: BangumiSite.CalendarDay(year: 2026, month: 11, day: 30),
            nowMillis: 1_796_000_000_000
        )

        let middleDots = CharacterSet(charactersIn: "·•・⋅∙‧･")
        for data in StatsData.allCases {
            let insight = SubjectStatsReadout.defaultInsight(
                for: data,
                subject: subject,
                stats: stats,
                series: series,
                recs: recs
            )
            XCTAssertNotNil(insight, "Missing default insight for \(data)")
            if let insight {
                XCTAssertNil(insight.rangeOfCharacter(from: middleDots), "Middle dot leaked in \(data): \(insight)")
                XCTAssertFalse(insight.contains("点按"), "Instructional prose leaked in \(data): \(insight)")
            }
        }
    }

    // MARK: - Waffle 100-Dot Largest Remainder

    func testWaffleAllocationAlwaysSumsTo100AndOrdersHighToLow() {
        let skewed = SubjectStatsWaffleLayout.allocate(counts: [1, 1, 1, 1, 1, 1, 1, 1, 1, 991])
        XCTAssertNotNil(skewed)
        XCTAssertEqual(skewed?.perScoreDots.reduce(0, +), 100)
        XCTAssertEqual(skewed?.expandedScores.count, 100)
        XCTAssertEqual(skewed?.expandedScores.first, 10)

        let equal = SubjectStatsWaffleLayout.allocate(counts: Array(repeating: 33, count: 10))
        XCTAssertEqual(equal?.perScoreDots, Array(repeating: 10, count: 10))
        XCTAssertEqual(equal?.expandedScores.first, 10)
        XCTAssertEqual(equal?.expandedScores.last, 1)

        let fractional = SubjectStatsWaffleLayout.allocate(counts: [3, 7, 11, 13, 17, 19, 23, 29, 31, 37])
        XCTAssertEqual(fractional?.perScoreDots.reduce(0, +), 100)
        XCTAssertEqual(fractional?.expandedScores.count, 100)

        XCTAssertNil(SubjectStatsWaffleLayout.allocate(counts: Array(repeating: 0, count: 10)))
        XCTAssertNil(SubjectStatsWaffleLayout.allocate(counts: [1, 2, 3]))
    }

    // MARK: - Score Ruler Collision Avoidance

    func testScoreRulerPlaceBelowLabelsSplitsCloseNeighborsIntoTwoRowsWithoutOverlap() {
        let placed = SubjectStatsScoreRulerLayout.placeBelowLabels(
            centers: [100, 106, 112, 260],
            widths: [60, 60, 60, 60],
            canvasWidth: 320,
            gap: 8,
            maxRows: 2
        )
        XCTAssertNotNil(placed[0])
        XCTAssertNotNil(placed[1])
        XCTAssertNotEqual(placed[0]?.row, placed[1]?.row)

        // Every placed pair on the same row must respect the gap and stay within [0, canvasWidth].
        for i in placed.indices {
            guard let a = placed[i] else { continue }
            XCTAssertGreaterThanOrEqual(a.minX, 0)
            XCTAssertLessThanOrEqual(a.minX + 60, 320 + 1e-6)
            for j in (i + 1)..<placed.count {
                guard let b = placed[j], a.row == b.row else { continue }
                let left = min(a.minX, b.minX)
                let right = max(a.minX, b.minX)
                XCTAssertGreaterThanOrEqual(right - (left + 60), 8 - 1e-6)
            }
        }

        // Right-edge cluster must rebalance leftward instead of dropping labels when space exists on the left.
        let rightCluster = SubjectStatsScoreRulerLayout.placeBelowLabels(
            centers: [250, 252, 254, 256],
            widths: [70, 70, 70, 70],
            canvasWidth: 300,
            gap: 8,
            maxRows: 2
        )
        XCTAssertEqual(rightCluster.compactMap { $0 }.count, 4)
        for i in rightCluster.indices {
            guard let a = rightCluster[i] else { continue }
            XCTAssertGreaterThanOrEqual(a.minX, 0)
            XCTAssertLessThanOrEqual(a.minX + 70, 300 + 1e-6)
            for j in (i + 1)..<rightCluster.count {
                guard let b = rightCluster[j], a.row == b.row else { continue }
                let left = min(a.minX, b.minX)
                let right = max(a.minX, b.minX)
                XCTAssertGreaterThanOrEqual(right - (left + 70), 8 - 1e-6)
            }
        }

        // Oversized label wider than canvas is safely omitted.
        let wide = SubjectStatsScoreRulerLayout.placeBelowLabels(
            centers: [50],
            widths: [400],
            canvasWidth: 300
        )
        XCTAssertNil(wide[0])

        // Coinciding means get disjoint below-label rects so both earlier and later groups stay individually selectable.
        let coincidingCenters: [CGFloat] = [200, 200]
        let coincidingWidths: [CGFloat] = [64, 64]
        let coincidingPlaced = SubjectStatsScoreRulerLayout.placeBelowLabels(
            centers: coincidingCenters,
            widths: coincidingWidths,
            canvasWidth: 320,
            gap: 8,
            maxRows: 2
        )
        XCTAssertNotNil(coincidingPlaced[0])
        XCTAssertNotNil(coincidingPlaced[1])
        if let p0 = coincidingPlaced[0], let p1 = coincidingPlaced[1] {
            let rect0 = p0.drawnRect(width: coincidingWidths[0], axisY: 44, belowGap: 14, rowHeight: 18)
            let rect1 = p1.drawnRect(width: coincidingWidths[1], axisY: 44, belowGap: 14, rowHeight: 18)
            XCTAssertFalse(rect0.intersects(rect1))

            let marks: [ChartMark<String>] = [
                ChartMark(
                    id: "dot:0",
                    drawnRect: CGRect(x: 192, y: 36, width: 16, height: 16),
                    hitRect: CGRect(x: 184, y: 32, width: 32, height: 24),
                    accessibilityLabel: "看过均分 8.00",
                    groupKey: "g:0"
                ),
                ChartMark(
                    id: "dot:1",
                    drawnRect: CGRect(x: 192, y: 36, width: 16, height: 16),
                    hitRect: CGRect(x: 184, y: 32, width: 32, height: 24),
                    accessibilityLabel: "在看均分 8.00",
                    groupKey: "g:1"
                ),
                ChartMark(
                    id: "label:0",
                    drawnRect: rect0,
                    hitRect: rect0,
                    accessibilityLabel: "看过均分 8.00",
                    groupKey: "g:0"
                ),
                ChartMark(
                    id: "label:1",
                    drawnRect: rect1,
                    hitRect: rect1,
                    accessibilityLabel: "在看均分 8.00",
                    groupKey: "g:1"
                ),
            ]
            XCTAssertEqual(
                TapChartGeometry.markAt(point: CGPoint(x: rect0.midX, y: rect0.midY), marks: marks)?.groupKey,
                "g:0"
            )
            XCTAssertEqual(
                TapChartGeometry.markAt(point: CGPoint(x: rect1.midX, y: rect1.midY), marks: marks)?.groupKey,
                "g:1"
            )
            // Grouped VoiceOver marks collapse dot + label pairs into exactly 2 distinct nodes.
            XCTAssertEqual(TapChartGeometry.accessibilityMarks(in: marks).count, 2)
        }
    }

    // MARK: - Flow, Episode Grid, Ridge, Series Slope & Grid Scale

    func testFlowEpisodeGridRidgeSeriesSlopeAndGridScale() {
        let lanes = SubjectStatsFlowLayout.lanes(shares: [0.6, 0.2, 0.05])
        XCTAssertEqual(lanes.count, 3)
        XCTAssertGreaterThan(lanes[1].top, lanes[0].top + lanes[0].height)
        XCTAssertGreaterThanOrEqual(lanes[2].nodeHeight, 7)

        // Balanced column count avoids straggler tails: 23 eps with max 10 -> 3 rows -> 8 columns (8+8+7).
        XCTAssertEqual(SubjectStatsEpisodeGridLayout.balancedColumnCount(itemCount: 23, maxColumns: 10), 8)
        XCTAssertEqual(SubjectStatsEpisodeGridLayout.balancedColumnCount(itemCount: 23, maxColumns: 12), 12)
        XCTAssertEqual(SubjectStatsEpisodeGridLayout.balancedColumnCount(itemCount: 12, maxColumns: 10), 6)
        XCTAssertEqual(SubjectStatsEpisodeGridLayout.heatLevel(comments: 0, peak: 100), 0)
        XCTAssertEqual(SubjectStatsEpisodeGridLayout.heatLevel(comments: 100, peak: 100), 4)

        let counts = [10, 10, 20, 40, 80, 160, 320, 640, 480, 240]
        let controversy = ratingControversyOf(counts)
        XCTAssertNotNil(controversy)
        if let controversy {
            let ridge = SubjectStatsRidgeLayout.build(counts: counts, controversy: controversy)
            XCTAssertEqual(ridge?.actual.count, 10)
            XCTAssertEqual(ridge?.reference.count, 91)
            XCTAssertGreaterThan(ridge?.peak ?? 0, 0)
        }

        // Series slope skips unrated (score == 0) and enforces minScoreSpan == 1.0.
        let entries = [
            SubjectStatsSeriesSlope.Entry(id: 1, type: .anime, title: "S1", coverURL: nil, score: 8.0, isCurrent: false),
            SubjectStatsSeriesSlope.Entry(id: 2, type: .anime, title: "OVA", coverURL: nil, score: 0, isCurrent: false),
            SubjectStatsSeriesSlope.Entry(id: 3, type: .anime, title: "S2", coverURL: nil, score: 8.2, isCurrent: true),
        ]
        let ys = SubjectStatsSeriesSlope.normalizedYPositions(entries: entries, topY: 10, bottomY: 60)
        XCTAssertNotNil(ys[0])
        XCTAssertNil(ys[1])
        XCTAssertNotNil(ys[2])
        if let y0 = ys[0], let y2 = ys[2] {
            // 0.2 score difference on a minScoreSpan of 1.0 occupies exactly 20% of height = 10pt.
            XCTAssertEqual(y0 - y2, 10.0, accuracy: 0.01)
        }

        // All-unrated series yields all-nil positions so the canvas is cleanly omitted.
        let unratedEntries = [
            SubjectStatsSeriesSlope.Entry(id: 10, type: .anime, title: "TBA 1", coverURL: nil, score: 0, isCurrent: true),
            SubjectStatsSeriesSlope.Entry(id: 11, type: .anime, title: "TBA 2", coverURL: nil, score: 0, isCurrent: false),
        ]
        XCTAssertTrue(SubjectStatsSeriesSlope.normalizedYPositions(entries: unratedEntries, topY: 10, bottomY: 60).allSatisfy { $0 == nil })

        let ticks = SubjectStatsGridScale.countTicks(peak: 8240)
        XCTAssertEqual(ticks.map(\.label), ["8.2k", "4.1k", "0"])

        // Value bounds clamp score scale within 1...10 and count scale >= 0.
        let scoreBounds = SubjectStatsGridScale.valueBounds(values: [9.9, 9.95], reference: 9.8, isScoreScale: true)
        XCTAssertLessThanOrEqual(scoreBounds.high, 10.0)
        XCTAssertGreaterThan(scoreBounds.high, scoreBounds.low)
        let countBounds = SubjectStatsGridScale.valueBounds(values: [0, 0], reference: nil, isScoreScale: false)
        XCTAssertEqual(countBounds.low, 0.0)
        XCTAssertGreaterThan(countBounds.high, 0.0)
    }

    func testSingleBucketInsightsAndZeroScoreReferenceFallback() {
        let zeroScored = SubjectBo(
            id: 77,
            type: .anime,
            name: "Unranked",
            nameCn: "未出分作品",
            ratingScore: 0,
            ratingCounts: [0, 0, 0, 0, 0, 0, 0, 10, 10, 0]
        )
        // Falls back to meanScoreOf(ratingCounts) = 8.5 instead of 0.
        XCTAssertEqual(SubjectStatsReadout.referenceScore(subject: zeroScored, groupMeans: [7.0, 8.0]), 8.5, accuracy: 0.001)

        // When both ratingScore and counts are empty, falls back to group average.
        let emptyCounts = SubjectBo(id: 78, type: .anime, name: "Empty", nameCn: "")
        XCTAssertEqual(SubjectStatsReadout.referenceScore(subject: emptyCounts, groupMeans: [7.0, 9.0]), 8.0, accuracy: 0.001)

        // Single-bucket totalCollects and regdate must not duplicate the same bucket label twice.
        let singleSplit = SubjectRatingSplit(
            byCollection: [:],
            byAirPhase: [:],
            byTotalCollects: [10: [0, 0, 0, 0, 0, 0, 0, 20, 20, 0]],
            byRegdate: [365: [0, 0, 0, 0, 0, 0, 0, 20, 20, 0]]
        )
        let singleStats = subjectStatsOf(
            input: SubjectStatsInput(subject: zeroScored, split: singleSplit, myRate: 0, episodes: [], watchStates: [:], series: nil),
            today: BangumiSite.CalendarDay(year: 2026, month: 11, day: 30),
            nowMillis: 0
        )
        let collectInsight = SubjectStatsReadout.defaultInsight(for: .totalCollects, subject: zeroScored, stats: singleStats, series: nil, recs: [])
        XCTAssertEqual(collectInsight, "10- 组 8.50")
        let regInsight = SubjectStatsReadout.defaultInsight(for: .regdate, subject: zeroScored, stats: singleStats, series: nil, recs: [])
        XCTAssertEqual(regInsight, "1 年 8.50")
    }

    func testRingLayoutSamplesHitWideArcTailSkipZeroAndCollapseAccessibilityByGroup() {
        let size = CGSize(width: 122, height: 122)
        let samples = SubjectStatsRingLayout.layout(
            shares: [0.75, 0.0, 0.15, 0.10],
            in: size,
            lineWidth: 15
        )
        XCTAssertFalse(samples.isEmpty)
        // Zero-share branch 1 produces zero samples.
        XCTAssertFalse(samples.contains { $0.branchIndex == 1 })
        XCTAssertEqual(samples.filter(\.isFirstInBranch).map(\.branchIndex), [0, 2, 3])

        let marks: [ChartMark<Int>] = samples.map { sample in
            ChartMark(
                id: sample.id,
                drawnRect: sample.drawnRect,
                hitRect: sample.hitRect,
                accessibilityLabel: "分支 \(sample.branchIndex)",
                groupKey: "branch:\(sample.branchIndex)"
            )
        }

        // Tapping near the far tail of the 270-degree branch 0 arc (8:30 o'clock = 165 deg) must still hit branch 0.
        let center = CGPoint(x: 61, y: 61)
        let radius: CGFloat = 61 - 7.5
        let tailAngle = 165.0 * Double.pi / 180.0
        let tailPoint = CGPoint(x: center.x + CGFloat(cos(tailAngle)) * radius, y: center.y + CGFloat(sin(tailAngle)) * radius)
        let tailHit = TapChartGeometry.markAt(point: tailPoint, marks: marks, slop: 4)
        XCTAssertEqual(tailHit.map { SubjectStatsRingLayout.branchIndex(fromSampleID: $0.id) }, 0)

        // Tapping the 15% branch 2 arc (~10 o'clock = 205 deg) hits branch 2.
        let branch2Angle = 205.0 * Double.pi / 180.0
        let branch2Point = CGPoint(x: center.x + CGFloat(cos(branch2Angle)) * radius, y: center.y + CGFloat(sin(branch2Angle)) * radius)
        let branch2Hit = TapChartGeometry.markAt(point: branch2Point, marks: marks, slop: 4)
        XCTAssertEqual(branch2Hit.map { SubjectStatsRingLayout.branchIndex(fromSampleID: $0.id) }, 2)

        // Tapping the hollow center hole misses all ring marks.
        XCTAssertNil(TapChartGeometry.markAt(point: center, marks: marks, slop: 4))

        // Grouped VoiceOver marks collapse all samples into exactly 3 non-zero branches.
        let a11yMarks = TapChartGeometry.accessibilityMarks(in: marks)
        XCTAssertEqual(a11yMarks.count, 3)

        // Degenerate inputs safely return empty.
        XCTAssertTrue(SubjectStatsRingLayout.layout(shares: [0, 0], in: size, lineWidth: 15).isEmpty)
        XCTAssertTrue(SubjectStatsRingLayout.layout(shares: [1.0], in: .zero, lineWidth: 15).isEmpty)
    }
}
