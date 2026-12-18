import ChogumiModel
@testable import ChogumiUI
import CoreGraphics
import SwiftUI
#if os(iOS)
import UIKit
#endif
import XCTest

final class ExplorePresentationTests: XCTestCase {
    func testCarouselChoicesAndDomainIsolation() {
        XCTAssertEqual(ExploreCarouselStyle.allCases.map(\.title), ["影院", "扉页", "流幕"])
        XCTAssertEqual(ExploreCarouselStyle.stored("unknown"), .cinema)
        XCTAssertEqual(ExploreCarouselStyle.stored("folio"), .folio)
        XCTAssertEqual(Set(ExplorePresentation.subjectTypes.map(ExploreCarouselStyle.storageKey)).count, 5)
    }

    func testCarouselRulerClampsAndFolioLimitsMotion() {
        XCTAssertEqual(ExploreCarouselStyle.index(at: -0.2, count: 8), 0)
        XCTAssertEqual(ExploreCarouselStyle.index(at: 0.51, count: 8), 4)
        XCTAssertEqual(ExploreCarouselStyle.index(at: 1.1, count: 8), 7)
        XCTAssertEqual(ExploreCarouselStyle.index(at: 0.7, count: 1), 0)
        XCTAssertEqual(ExploreCarouselStyle.tilt(radians: 0), 0)
        XCTAssertEqual(ExploreCarouselStyle.tilt(radians: 1), 4)
        XCTAssertEqual(ExploreCarouselStyle.tilt(radians: -1), -4)
    }

    private let forbiddenMiddleDots: [Character] = [
        "\u{00B7}", "\u{2022}", "\u{30FB}", "\u{22C5}", "\u{2219}", "\u{2027}", "\u{FF65}",
    ]

    private func makeSubjects(count: Int) -> [SubjectBo] {
        (1...count).map { idx in
            SubjectBo(
                id: 1000 + idx,
                type: .anime,
                name: "Subject \(idx)",
                nameCn: "作品 \(idx)",
                date: "2024-04-01",
                ratingScore: 8.5,
                ratingRank: idx * 10,
                eps: 12,
                metaTags: ["奇幻", "治愈", "漫画改"]
            )
        }
    }

    func testGlobalSearchIdleFormStaysInactiveWhileExplicitBrowseCriteriaActivatesDomain() {
        let idleForm = SearchForm()
        XCTAssertFalse(idleForm.isActive)
        XCTAssertEqual(idleForm.scope, .subjects(nil))

        for domain in ExplorePresentation.subjectTypes {
            let scopedIdleForm = SearchForm(scope: .subjects(domain))
            XCTAssertFalse(scopedIdleForm.isActive)

            let browseCriteria = SearchCriteria(subjectType: domain, sort: .trends)
            XCTAssertEqual(browseCriteria.subjectType, domain)
            XCTAssertEqual(browseCriteria.effectiveSort, .trends)
            XCTAssertTrue(browseCriteria.isActive)
            XCTAssertTrue(browseCriteria.isCategoryBrowse)
            if case .invalid(let errors) = normalizeSearchCriteria(browseCriteria) {
                XCTFail("Expected valid browse search criteria for \(domain), got \(errors)")
            }
        }
    }

    func testRowWorksHoldsPendingUntilRowSettlesAndDeduplicatesWithFallback() {
        let s1 = SubjectBo(id: 1, type: .anime, name: "A", nameCn: "甲")
        let s2 = SubjectBo(id: 2, type: .anime, name: "B", nameCn: "乙")
        let s3 = SubjectBo(id: 3, type: .anime, name: "C", nameCn: "丙")
        let s4 = SubjectBo(id: 4, type: .anime, name: "D", nameCn: "丁")

        // 任一块仍在加载中时，整行保持 `.pending` 防止先画卡片二次跳图
        let pendingRow = ExplorePresentation.rowWorks(
            loads: [.ready([s1, s2], fromCache: true), .pending],
            take: 1
        )
        XCTAssertEqual(pendingRow, [.pending, .pending])

        // 全部就绪时按顺序去重；后一块完全重合时安全退回自身前 `take` 部不留空
        let settled = ExplorePresentation.rowWorks(
            loads: [
                .ready([s1, s2, s3], fromCache: false),
                .ready([s1, s2, s4], fromCache: false),
                .ready([s1, s2], fromCache: true),
            ],
            take: 2
        )
        XCTAssertEqual(settled[0].valueOrNil?.map(\.id), [1, 2])
        XCTAssertEqual(settled[1].valueOrNil?.map(\.id), [4])
        XCTAssertEqual(settled[2].valueOrNil?.map(\.id), [1, 2])
    }

    func testRankingCardPagesSlicesIntoBoundedTopRangesWithZeroMiddleDots() {
        XCTAssertTrue(ExplorePresentation.rankingCardPages(from: []).isEmpty)

        let single = ExplorePresentation.rankingCardPages(from: makeSubjects(count: 1))
        XCTAssertEqual(single.count, 1)
        XCTAssertEqual(single[0].rangeLabel, "TOP 1")
        XCTAssertEqual(single[0].items.map(\.rank), [1])

        let seven = ExplorePresentation.rankingCardPages(from: makeSubjects(count: 7))
        XCTAssertEqual(seven.map(\.rangeLabel), ["TOP 1–3", "TOP 4–6", "TOP 7"])
        XCTAssertEqual(seven[0].items.map(\.rank), [1, 2, 3])
        XCTAssertEqual(seven[1].items.map(\.rank), [4, 5, 6])
        XCTAssertEqual(seven[2].items.map(\.rank), [7])

        let capped = ExplorePresentation.rankingCardPages(from: makeSubjects(count: 14), pageSize: 3, maxItems: 9)
        XCTAssertEqual(capped.count, 3)
        XCTAssertEqual(capped.map(\.rangeLabel), ["TOP 1–3", "TOP 4–6", "TOP 7–9"])
        for page in capped {
            for dot in forbiddenMiddleDots {
                XCTAssertFalse(page.rangeLabel.contains(dot))
            }
        }
    }

    func testPosterWallColumnsPairsSubjectsCleanlyIncludingOddCounts() {
        XCTAssertTrue(ExplorePresentation.posterWallColumns(from: []).isEmpty)

        let oddCols = ExplorePresentation.posterWallColumns(from: makeSubjects(count: 5))
        XCTAssertEqual(oddCols.count, 3)
        XCTAssertEqual(oddCols[0].top.id, 1001)
        XCTAssertEqual(oddCols[0].bottom?.id, 1002)
        XCTAssertEqual(oddCols[2].top.id, 1005)
        XCTAssertNil(oddCols[2].bottom)

        let cappedCols = ExplorePresentation.posterWallColumns(from: makeSubjects(count: 20), maxItems: 16)
        XCTAssertEqual(cappedCols.count, 8)
        XCTAssertNotNil(cappedCols.last?.bottom)
    }

    func testLaureateGroupsSlicesUpToThreeTrios() {
        XCTAssertTrue(ExplorePresentation.laureateGroups(from: []).isEmpty)

        let partial = ExplorePresentation.laureateGroups(from: makeSubjects(count: 4))
        XCTAssertEqual(partial.count, 2)
        XCTAssertEqual(partial[0].items.map(\.rank), [1, 2, 3])
        XCTAssertEqual(partial[1].items.map(\.rank), [4])

        let capped = ExplorePresentation.laureateGroups(from: makeSubjects(count: 15), groupSize: 3, maxGroups: 3)
        XCTAssertEqual(capped.count, 3)
        XCTAssertEqual(capped.flatMap(\.items).count, 9)
        XCTAssertEqual(capped.map(\.pageIndex), [0, 1, 2])
    }

    func testCollageRowsFillsAllRowsAndCyclesGracefullyWhenCountIsSmall() {
        XCTAssertTrue(ExplorePresentation.collageRows(from: []).isEmpty)

        let fullRows = ExplorePresentation.collageRows(from: makeSubjects(count: 20), rowCount: 3, itemsPerRow: 6)
        XCTAssertEqual(fullRows.count, 3)
        XCTAssertTrue(fullRows.allSatisfy { $0.count == 6 })
        let fullIds = Set(fullRows.flatMap { $0.map(\.subject.id) })
        XCTAssertEqual(fullIds.count, 18)

        // 作品较少时循环补齐且单元格 ID 全局唯一、相邻行错位排布不死板对齐
        for sampleCount in [2, 4, 6] {
            let smallRows = ExplorePresentation.collageRows(from: makeSubjects(count: sampleCount), rowCount: 3, itemsPerRow: 6)
            XCTAssertEqual(smallRows.count, 3)
            XCTAssertTrue(smallRows.allSatisfy { $0.count == 6 })
            let uniqueCellIds = Set(smallRows.flatMap { $0.map(\.id) })
            XCTAssertEqual(uniqueCellIds.count, 18)
            XCTAssertNotEqual(smallRows[0][0].subject.id, smallRows[1][0].subject.id)
            XCTAssertNotEqual(smallRows[1][0].subject.id, smallRows[2][0].subject.id)
        }
    }

    func testHeroMetaPartsCombinesDateEpsAndCapsUniqueTags() {
        let subject = SubjectBo(
            id: 400602,
            type: .anime,
            name: "Frieren",
            nameCn: "葬送的芙莉莲",
            date: "2023-09-29",
            eps: 28,
            metaTags: [" 奇幻 ", "2023", "", "治愈", "奇幻", "漫画改"]
        )
        XCTAssertEqual(
            ExplorePresentation.heroMetaParts(subject, maxTags: 2),
            ["2023", "28 话", "奇幻", "治愈"]
        )
    }

    func testShouldShowShelfKeepsEnabledFailedShelvesVisibleWhileHidingConfirmedEmpty() {
        let sample = SubjectBo(id: 42, type: .anime, name: "Sample", nameCn: "样本")
        XCTAssertTrue(ExplorePresentation.shouldShowShelf(.pending))
        XCTAssertTrue(ExplorePresentation.shouldShowShelf(.ready([sample], fromCache: false)))
        XCTAssertFalse(ExplorePresentation.shouldShowShelf(.ready([], fromCache: false)))
        XCTAssertTrue(ExplorePresentation.shouldShowShelf(.failed(.offline)))
        XCTAssertTrue(ExplorePresentation.shouldShowShelf(.failed(.http(status: 502))))
    }

    func testArrangeRowsExcludesTrendingAndFormatsFixedAndCustomDetails() {
        let today = BangumiSite.CalendarDay(year: 2026, month: 4, day: 18)
        let layout = defaultShelfLayout(for: .anime)
        let shelves = exploreShelvesFor(type: .anime, today: today, layout: layout)
        let rows = ExplorePresentation.arrangeRows(
            type: .anime,
            today: today,
            layout: layout,
            shelves: shelves
        )

        XCTAssertFalse(rows.contains { $0.id == trendingShelfID })
        XCTAssertEqual(rows.count, shelves.count - 1)

        // 固定模块（今日放送）不附排序字段；预设作品模块（奇幻）附样式与排序；方块模块附「方块」+画法
        let todayRow = try? XCTUnwrap(rows.first { $0.id == fixedWorkShelfEntry(.todayOnAir).id })
        XCTAssertEqual(todayRow?.detailParts, [WorkShelfStyle.posterRow.displayTitle])

        let fantasyRow = try? XCTUnwrap(rows.first { $0.title == "奇幻" })
        XCTAssertEqual(fantasyRow?.detailParts.count, 2)

        let decadeRow = try? XCTUnwrap(rows.first { $0.id == tileSetShelfEntry(.decade).id })
        XCTAssertEqual(decadeRow?.detailParts, ["方块", TileDrawing.eraStrip.displayTitle])
    }

    func testMetaPartsAndDisplayCopyContainZeroMiddleDotsAndNoShelfJargon() {
        let saturday = BangumiSite.CalendarDay(year: 2026, month: 4, day: 18)
        let airParts = ExplorePresentation.todayOnAirMetaParts(today: saturday, count: 12)
        XCTAssertEqual(airParts, ["周六", "12 部"])

        let anime = SubjectBo(
            id: 1,
            type: .anime,
            name: "F",
            nameCn: "芙莉莲",
            date: "2023-09-29",
            eps: 28,
            metaTags: ["奇幻", "治愈"]
        )
        XCTAssertEqual(ExplorePresentation.subjectMetaParts(anime), ["2023", "28 话"])

        let book = SubjectBo(id: 2, type: .book, name: "B", nameCn: "迷宫饭", date: "2015-01-15", volumes: 14)
        XCTAssertEqual(ExplorePresentation.subjectMetaParts(book), ["2015", "14 卷"])

        let allStrings = airParts
            + ExplorePresentation.subjectMetaParts(anime)
            + ExplorePresentation.heroMetaParts(anime)
            + ExplorePresentation.subjectMetaParts(book)
            + WorkShelfStyle.allCases.map(\.displayTitle)
            + WorkShelfStyle.allCases.map(\.displaySummary)
            + TileDrawing.allCases.map(\.displayTitle)
            + TileDrawing.allCases.map(\.displaySummary)
            + [
                ExploreTitle.dailyCalendar.displayTitle,
                ExploreTitle.filters.displayTitle,
                ExploreTitle.ranking.displayTitle,
                ExploreTitle.trending.displayTitle,
                ExploreTitle.todayOnAir.displayTitle,
                ExploreTitle.themeBrowse.displayTitle,
                ExploreTitle.decadeBrowse.displayTitle,
                ExploreTitle.platformBrowse.displayTitle,
            ]

        for text in allStrings {
            XCTAssertFalse(text.contains("货架"), "Found forbidden shelf jargon in: \(text)")
            for dot in forbiddenMiddleDots {
                XCTAssertFalse(text.contains(dot), "Found forbidden middle dot in: \(text)")
            }
        }
    }

    func testCinemaPairFollowsEitherDragDirection() {
        for active in [0, 1] {
            for drag: CGFloat in [-1, -0.5, 0.5, 1] {
                let center = ExplorePresentation.cinemaSlideDelta(
                    from: active, to: active, count: 2, dragDelta: drag
                )
                let neighbor = ExplorePresentation.cinemaSlideDelta(
                    from: active, to: 1 - active, count: 2, dragDelta: drag
                )
                XCTAssertEqual(center, drag)
                XCTAssertEqual(neighbor, drag + (drag < 0 ? 1 : -1))
                let leading = ExplorePresentation.cinemaPairLeadingIndex(active: active, dragDelta: drag, resting: 0)
                let outgoing = ExplorePresentation.cinemaSlideDelta(
                    from: 1 - active, to: active, count: 2, dragDelta: 0, pairLeadingIndex: leading
                )
                XCTAssertEqual(outgoing, drag < 0 ? -1 : 1)
                let cancelled = ExplorePresentation.cinemaSlideDelta(
                    from: active, to: 1 - active, count: 2, dragDelta: 0, pairLeadingIndex: leading
                )
                XCTAssertEqual(cancelled, -outgoing)
            }
        }
        XCTAssertEqual(ExplorePresentation.cinemaSlideDelta(from: 0, to: 7, count: 8, dragDelta: 0.5), -0.5)
        XCTAssertEqual(ExplorePresentation.cinemaSlideDelta(from: 7, to: 0, count: 8, dragDelta: -0.5), 0.5)
    }

    func testCinemaHeroHeightAndPlanASlideGeometryAreBoundedAndWellOrdered() {
        XCTAssertEqual(ExplorePresentation.cinemaHeroHeight(forScreenWidth: 375), 520)
        XCTAssertEqual(ExplorePresentation.cinemaHeroHeight(forScreenWidth: 393), 520)
        XCTAssertEqual(ExplorePresentation.cinemaHeroHeight(forScreenWidth: 402), 530.64, accuracy: 0.01)
        XCTAssertEqual(ExplorePresentation.cinemaHeroHeight(forScreenWidth: 430), 556)
        XCTAssertEqual(ExplorePresentation.cinemaHeroHeight(forScreenWidth: .nan), 520, accuracy: 0.01)

        let centerSlide = ExplorePresentation.cinemaSlideGeometry(delta: 0)
        let rightSlide = ExplorePresentation.cinemaSlideGeometry(delta: 1)
        let leftSlide = ExplorePresentation.cinemaSlideGeometry(delta: -1)
        let farSlide = ExplorePresentation.cinemaSlideGeometry(delta: 2)

        XCTAssertEqual(centerSlide.scale, 1.0, accuracy: 0.001)
        XCTAssertEqual(centerSlide.opacity, 1.0, accuracy: 0.001)
        XCTAssertEqual(centerSlide.rotationDegrees, 0.0, accuracy: 0.001)

        // 方案 A 影院浮雕画廊两侧标准景深几何：offset ±168 / scale 0.82 / rotation ∓14° / opacity 0.62
        XCTAssertEqual(rightSlide.offsetX, 168, accuracy: 0.001)
        XCTAssertEqual(rightSlide.scale, 0.82, accuracy: 0.001)
        XCTAssertEqual(rightSlide.rotationDegrees, -14.0, accuracy: 0.001)
        XCTAssertEqual(rightSlide.opacity, 0.62, accuracy: 0.001)
        XCTAssertEqual(leftSlide.rotationDegrees, 14.0, accuracy: 0.001)

        XCTAssertGreaterThan(centerSlide.zIndex, rightSlide.zIndex)
        XCTAssertEqual(farSlide.opacity, 0.0, accuracy: 0.001)
    }

    func testAllGamePlatformLogoShapesProduceValidCenteredPaths() {
        let canvas = CGRect(x: 0, y: 0, width: 56, height: 34)
        for platform in GamePlatform.allCases {
            let shape = ExplorePlatformLogoShape(platform: platform)
            let path = shape.path(in: canvas)
            XCTAssertFalse(path.isEmpty, "Empty SVG path for platform \(platform)")
            let bounds = path.boundingRect
            XCTAssertGreaterThan(bounds.width, 0)
            XCTAssertGreaterThan(bounds.height, 0)
            XCTAssertLessThanOrEqual(bounds.width, canvas.width + 0.5)
            XCTAssertLessThanOrEqual(bounds.height, canvas.height + 0.5)
        }
    }

    func testExploreLogoTrimmerCropsLargeWhiteMarginsAndPreservesColoredBackgrounds() throws {
        func makeSolidWithCenterBox(
            width: Int,
            height: Int,
            bg: (UInt8, UInt8, UInt8, UInt8),
            boxRect: CGRect,
            box: (UInt8, UInt8, UInt8, UInt8)
        ) -> CGImage? {
            var pixels = [UInt8](repeating: 0, count: width * height * 4)
            for y in 0..<height {
                for x in 0..<width {
                    let inside = Int(boxRect.minX)..<Int(boxRect.maxX) ~= x
                        && Int(boxRect.minY)..<Int(boxRect.maxY) ~= y
                    let c = inside ? box : bg
                    let idx = (y * width + x) * 4
                    pixels[idx] = c.0
                    pixels[idx + 1] = c.1
                    pixels[idx + 2] = c.2
                    pixels[idx + 3] = c.3
                }
            }
            guard let ctx = CGContext(
                data: &pixels,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else {
                return nil
            }
            return ctx.makeImage()
        }

        // 1. 白底大片留白（200×200 内仅中央 60×30 深蓝标志）-> 自动裁切去白边
        let whitePadded = try XCTUnwrap(
            makeSolidWithCenterBox(
                width: 200,
                height: 200,
                bg: (255, 255, 255, 255),
                boxRect: CGRect(x: 70, y: 85, width: 60, height: 30),
                box: (20, 60, 160, 255)
            )
        )
        let trimmed = ExploreLogoTrimmer.trimWhiteMarginIfNeeded(whitePadded)
        XCTAssertLessThan(trimmed.width, 80)
        XCTAssertLessThan(trimmed.height, 50)
        XCTAssertGreaterThanOrEqual(trimmed.width, 60)
        XCTAssertGreaterThanOrEqual(trimmed.height, 30)

        // 2. 红底满铺标志（如 KONAMI）四角非白 -> 原样保留不裁切
        let coloredBg = try XCTUnwrap(
            makeSolidWithCenterBox(
                width: 160,
                height: 100,
                bg: (200, 16, 32, 255),
                boxRect: CGRect(x: 40, y: 30, width: 80, height: 40),
                box: (255, 255, 255, 255)
            )
        )
        let untrimmed = ExploreLogoTrimmer.trimWhiteMarginIfNeeded(coloredBg)
        XCTAssertEqual(untrimmed.width, 160)
        XCTAssertEqual(untrimmed.height, 100)
    }

    func testExploreFetchLifetimeTrackerKeepsPageRoundAndParallelRetriesIndependent() {
        var tracker = ExploreFetchLifetimeTracker()
        let pageRound = tracker.beginPageRound(type: .anime, cancelRetries: false)
        XCTAssertTrue(tracker.isScopeActive(pageRound, selectedType: .anime))

        // 1. 单独重试失败模块 A 与 B 时，绝不作废仍在加载中的整页轮次（如模块 C），且 A、B 两个并行重试互不覆盖
        let retryRanking = tracker.beginShelfRetry(type: .anime, shelfId: "fixed:RANKING")
        let retryRomance = tracker.beginShelfRetry(type: .anime, shelfId: "preset:恋爱")
        XCTAssertTrue(tracker.isScopeActive(pageRound, selectedType: .anime))
        XCTAssertTrue(tracker.isScopeActive(retryRanking, selectedType: .anime))
        XCTAssertTrue(tracker.isScopeActive(retryRomance, selectedType: .anime))
        XCTAssertTrue(tracker.hasActiveShelfRetry(type: .anime, shelfId: "fixed:RANKING"))
        XCTAssertTrue(tracker.hasActiveShelfRetry(type: .anime, shelfId: "preset:恋爱"))

        // 2. 同一模块再次点击重试仅替换自身前序令牌，不影响兄弟重试与整页轮次
        let retryRankingSecond = tracker.beginShelfRetry(type: .anime, shelfId: "fixed:RANKING")
        XCTAssertFalse(tracker.isScopeActive(retryRanking, selectedType: .anime))
        XCTAssertTrue(tracker.isScopeActive(retryRankingSecond, selectedType: .anime))
        XCTAssertTrue(tracker.isScopeActive(retryRomance, selectedType: .anime))
        XCTAssertTrue(tracker.isScopeActive(pageRound, selectedType: .anime))

        // 3. 失败播报去重：整页轮次合并只播报一次，每个独立单模块重试各自最多播报一次
        XCTAssertTrue(tracker.consumeFailureReportPermit(for: pageRound, selectedType: .anime))
        XCTAssertFalse(tracker.consumeFailureReportPermit(for: pageRound, selectedType: .anime))
        XCTAssertTrue(tracker.consumeFailureReportPermit(for: retryRankingSecond, selectedType: .anime))
        XCTAssertFalse(tracker.consumeFailureReportPermit(for: retryRankingSecond, selectedType: .anime))
        XCTAssertTrue(tracker.consumeFailureReportPermit(for: retryRomance, selectedType: .anime))

        // 4. 单个模块完成后仅清理自身；旧令牌调用 finish 不会误删新令牌
        tracker.finishShelfRetry(retryRanking)
        XCTAssertTrue(tracker.isScopeActive(retryRankingSecond, selectedType: .anime))
        tracker.finishShelfRetry(retryRankingSecond)
        XCTAssertFalse(tracker.hasActiveShelfRetry(type: .anime, shelfId: "fixed:RANKING"))
        XCTAssertTrue(tracker.hasActiveShelfRetry(type: .anime, shelfId: "preset:恋爱"))

        // 5. 全量下拉刷新（cancelRetries: true）会同时推进整页轮次并清空同类型在途单模块重试
        let refreshedRound = tracker.beginPageRound(type: .anime, cancelRetries: true)
        XCTAssertFalse(tracker.isScopeActive(pageRound, selectedType: .anime))
        XCTAssertFalse(tracker.isScopeActive(retryRomance, selectedType: .anime))
        XCTAssertTrue(tracker.isScopeActive(refreshedRound, selectedType: .anime))

        // 6. 切走作品类型立即失效原类型的整页轮次与单模块重试
        let retryFantasy = tracker.beginShelfRetry(type: .anime, shelfId: "preset:奇幻")
        tracker.invalidatePageRound(for: .anime)
        tracker.cancelShelfRetries(for: .anime)
        XCTAssertFalse(tracker.isScopeActive(refreshedRound, selectedType: .anime))
        XCTAssertFalse(tracker.isScopeActive(retryFantasy, selectedType: .anime))
    }

    @MainActor
    func testExploreHeroCaptionMaintainsConstantPixelHeightAcrossTitleAndStateVariations() throws {
        func renderHeight<V: View>(_ view: V, dynamicTypeSize: DynamicTypeSize = .large) throws -> Int {
            let renderer = ImageRenderer(
                content: view
                    .environment(\.dynamicTypeSize, dynamicTypeSize)
                    .frame(width: 440)
            )
            renderer.scale = 2.0
            let cgImage = try XCTUnwrap(renderer.cgImage)
            return cgImage.height
        }

        for typeSize in [DynamicTypeSize.large, DynamicTypeSize.accessibility4] {
            let shortWithRating = try renderHeight(
                ExploreHeroCaptionView(
                    rankIndex: 6,
                    totalCount: 8,
                    title: "某暗部的少女共栖",
                    year: nil,
                    ratingScore: 7.0
                ),
                dynamicTypeSize: typeSize
            )
            let longWithoutRating = try renderHeight(
                ExploreHeroCaptionView(
                    rankIndex: 7,
                    totalCount: 8,
                    title: "乱世千金倪亚利斯顿转生为弑神武斗派的华丽无双录\n第二季",
                    year: nil,
                    ratingScore: nil
                ),
                dynamicTypeSize: typeSize
            )
            let latinSingleItem = try renderHeight(
                ExploreHeroCaptionView(
                    rankIndex: 0,
                    totalCount: 1,
                    title: "GIRLS BAND CRY",
                    year: 2024,
                    ratingScore: 8.4
                ),
                dynamicTypeSize: typeSize
            )
            let skeletonState = try renderHeight(
                ExploreHeroCaptionView(
                    rankIndex: 0,
                    totalCount: 0,
                    title: "",
                    year: nil,
                    ratingScore: nil,
                    isSkeleton: true
                ),
                dynamicTypeSize: typeSize
            )

            XCTAssertEqual(shortWithRating, longWithoutRating, "Mismatch at \(typeSize)")
            XCTAssertEqual(shortWithRating, latinSingleItem, "Mismatch at \(typeSize)")
            XCTAssertEqual(shortWithRating, skeletonState, "Mismatch at \(typeSize)")
        }

        // 无障碍大字号下槽位随字体自然生长，绝不硬钳制导致文字重叠或纵向裁切
        let baseHeroHeight = try renderHeight(
            ExploreHeroCaptionView(rankIndex: 0, totalCount: 8, title: "某暗部的少女共栖", year: nil, ratingScore: 7.0),
            dynamicTypeSize: .large
        )
        let axHeroHeight = try renderHeight(
            ExploreHeroCaptionView(rankIndex: 0, totalCount: 8, title: "某暗部的少女共栖", year: nil, ratingScore: 7.0),
            dynamicTypeSize: .accessibility4
        )
        #if os(iOS)
        XCTAssertGreaterThan(axHeroHeight, baseHeroHeight)
        #else
        XCTAssertGreaterThanOrEqual(axHeroHeight, baseHeroHeight)
        #endif
    }

    func testContextualSearchDispatchHonorsExploreSearchAllPreferenceAndSiblingTabs() {
        // 1. exploreSearchAll == false（默认，对齐安卓）：进入当前选中分类的激活搜索（默认 `.collects` 标注数排序，`isActive == true`）
        for domain in ExplorePresentation.subjectTypes {
            let criteria = ExplorePresentation.contextualSearchCriteria(
                selectedType: domain,
                searchAll: false
            )
            XCTAssertEqual(
                criteria,
                SearchCriteria(subjectType: domain, sort: .collects),
                "Expected active category SearchCriteria for \(domain) when exploreSearchAll == false"
            )
            XCTAssertEqual(criteria?.isActive, true)
            XCTAssertEqual(
                ExplorePresentation.resolveContextualSearch(
                    tab: .explore,
                    exploreSelectedType: domain,
                    exploreSearchAll: false
                ),
                .globalOverlay(initialCriteria: SearchCriteria(subjectType: domain, sort: .collects))
            )
        }

        // `.unknown` 防御性回退 `.anime`
        XCTAssertEqual(
            ExplorePresentation.contextualSearchCriteria(selectedType: .unknown, searchAll: false),
            SearchCriteria(subjectType: .anime, sort: .collects)
        )

        // 2. exploreSearchAll == true：进入「全部」空闲搜索舞台（`initialCriteria == nil`，展示搜索历史并跨分类搜索）
        for domain in ExplorePresentation.subjectTypes {
            XCTAssertNil(
                ExplorePresentation.contextualSearchCriteria(selectedType: domain, searchAll: true)
            )
            XCTAssertEqual(
                ExplorePresentation.resolveContextualSearch(
                    tab: .explore,
                    exploreSelectedType: domain,
                    exploreSearchAll: true
                ),
                .globalOverlay(initialCriteria: nil)
            )
        }

        // 3. 兄弟标签互不串扰：进度走原地行内搜索，今日与圈子恒走「全部」空闲搜索
        XCTAssertEqual(
            ExplorePresentation.resolveContextualSearch(
                tab: .progress,
                exploreSelectedType: .book,
                exploreSearchAll: false
            ),
            .progressInline
        )
        XCTAssertEqual(
            ExplorePresentation.resolveContextualSearch(
                tab: .today,
                exploreSelectedType: .book,
                exploreSearchAll: false
            ),
            .globalOverlay(initialCriteria: nil)
        )
        XCTAssertEqual(
            ExplorePresentation.resolveContextualSearch(
                tab: .circle,
                exploreSelectedType: .book,
                exploreSearchAll: false
            ),
            .globalOverlay(initialCriteria: nil)
        )
    }

    func testHorizontalCarouselSwipeMathClampsDragWithinVisibilityBoundsAndHonorsReduceMotion() {
        let stepOffset: CGFloat = 168
        let expectedMaxOffset = stepOffset * ChogumiHorizontalCarouselSwipeMath.maxDragStepMultiple

        // 最大允许拖拽步幅严格小于渐隐归零阈值（1.75）与卸载阈值（1.85），保证当前卡绝不会在拖拽途中消失
        XCTAssertLessThan(
            ChogumiHorizontalCarouselSwipeMath.maxDragStepMultiple,
            ChogumiHorizontalCarouselSwipeMath.visibilityDeltaLimit
        )
        XCTAssertLessThan(ChogumiHorizontalCarouselSwipeMath.maxDragStepMultiple, 1.75)

        // 阈值内保持严格 1:1 跟手
        for raw in [-168 as CGFloat, -80, 0, 45, 168] {
            XCTAssertEqual(
                ChogumiHorizontalCarouselSwipeMath.clampedDragOffsetX(
                    raw,
                    stepOffset: stepOffset,
                    itemCount: 8,
                    reduceMotion: false
                ),
                raw,
                accuracy: 0.001
            )
        }

        // 超大拖拽距离被严格钳制，active 卡片始终留在可见区间内且不透明度为正
        for extreme in [-10_000 as CGFloat, -500, -250, 250, 500, 10_000] {
            let clamped = ChogumiHorizontalCarouselSwipeMath.clampedDragOffsetX(
                extreme,
                stepOffset: stepOffset,
                itemCount: 2,
                reduceMotion: false
            )
            XCTAssertEqual(abs(clamped), expectedMaxOffset, accuracy: 0.001)
            XCTAssertEqual(clamped < 0, extreme < 0)
            let effectiveDelta = clamped / stepOffset
            XCTAssertLessThanOrEqual(
                abs(effectiveDelta),
                ChogumiHorizontalCarouselSwipeMath.visibilityDeltaLimit
            )
            let geometry = ExplorePresentation.cinemaSlideGeometry(
                delta: effectiveDelta,
                stepOffset: stepOffset
            )
            XCTAssertGreaterThan(geometry.opacity, 0.0)
        }

        // 开启「减弱动态效果」、单项/空列表或非有限数值时恒归零
        XCTAssertEqual(
            ChogumiHorizontalCarouselSwipeMath.clampedDragOffsetX(
                -120,
                stepOffset: stepOffset,
                itemCount: 8,
                reduceMotion: true
            ),
            0
        )
        XCTAssertEqual(
            ChogumiHorizontalCarouselSwipeMath.clampedDragOffsetX(
                -120,
                stepOffset: stepOffset,
                itemCount: 1,
                reduceMotion: false
            ),
            0
        )
        XCTAssertEqual(
            ChogumiHorizontalCarouselSwipeMath.clampedDragOffsetX(
                .nan,
                stepOffset: stepOffset,
                itemCount: 8,
                reduceMotion: false
            ),
            0
        )
        XCTAssertEqual(
            ChogumiHorizontalCarouselSwipeMath.clampedDragOffsetX(
                .infinity,
                stepOffset: stepOffset,
                itemCount: 8,
                reduceMotion: false
            ),
            0
        )
        XCTAssertEqual(
            ChogumiHorizontalCarouselSwipeMath.clampedDragOffsetX(
                -120,
                stepOffset: 0,
                itemCount: 8,
                reduceMotion: false
            ),
            0
        )
    }

    func testHorizontalCarouselSwipeMathResolvesStepDeltaCancellationAndCyclicWrap() {
        let commitDistance: CGFloat = 48
        let commitVelocity: CGFloat = 300

        // 1. 位移阈值切卡（左滑前进 +1，右滑后退 -1，未达阈值回弹 0）
        XCTAssertEqual(
            ChogumiHorizontalCarouselSwipeMath.resolveStepDelta(
                translationX: -48,
                velocityX: 0,
                commitDistance: commitDistance,
                commitVelocity: commitVelocity,
                itemCount: 8,
                isCancelled: false
            ),
            1
        )
        XCTAssertEqual(
            ChogumiHorizontalCarouselSwipeMath.resolveStepDelta(
                translationX: 48,
                velocityX: 0,
                commitDistance: commitDistance,
                commitVelocity: commitVelocity,
                itemCount: 8,
                isCancelled: false
            ),
            -1
        )
        XCTAssertEqual(
            ChogumiHorizontalCarouselSwipeMath.resolveStepDelta(
                translationX: -47,
                velocityX: -299,
                commitDistance: commitDistance,
                commitVelocity: commitVelocity,
                itemCount: 8,
                isCancelled: false
            ),
            0
        )

        // 2. 瞬时速度轻拂切卡与反向甩回取消保护
        XCTAssertEqual(
            ChogumiHorizontalCarouselSwipeMath.resolveStepDelta(
                translationX: -10,
                velocityX: -320,
                commitDistance: commitDistance,
                commitVelocity: commitVelocity,
                itemCount: 8,
                isCancelled: false
            ),
            1
        )
        XCTAssertEqual(
            ChogumiHorizontalCarouselSwipeMath.resolveStepDelta(
                translationX: 10,
                velocityX: 320,
                commitDistance: commitDistance,
                commitVelocity: commitVelocity,
                itemCount: 8,
                isCancelled: false
            ),
            -1
        )
        XCTAssertEqual(
            ChogumiHorizontalCarouselSwipeMath.resolveStepDelta(
                translationX: 30,
                velocityX: -450,
                commitDistance: commitDistance,
                commitVelocity: commitVelocity,
                itemCount: 8,
                isCancelled: false
            ),
            0
        )
        XCTAssertEqual(
            ChogumiHorizontalCarouselSwipeMath.resolveStepDelta(
                translationX: -30,
                velocityX: 450,
                commitDistance: commitDistance,
                commitVelocity: commitVelocity,
                itemCount: 8,
                isCancelled: false
            ),
            0
        )

        // 3. 手势取消（.cancelled / .failed）恒返回 0，不误切卡并配合调用方将 dragOffsetX 回弹归零
        XCTAssertEqual(
            ChogumiHorizontalCarouselSwipeMath.resolveStepDelta(
                translationX: -160,
                velocityX: -800,
                commitDistance: commitDistance,
                commitVelocity: commitVelocity,
                itemCount: 8,
                isCancelled: true
            ),
            0
        )
        XCTAssertEqual(
            ChogumiHorizontalCarouselSwipeMath.resolveStepDelta(
                translationX: 160,
                velocityX: 800,
                commitDistance: commitDistance,
                commitVelocity: commitVelocity,
                itemCount: 8,
                isCancelled: true
            ),
            0
        )

        // 4. 单项、空列表或非有限输入恒返回 0
        XCTAssertEqual(
            ChogumiHorizontalCarouselSwipeMath.resolveStepDelta(
                translationX: -100,
                velocityX: -500,
                commitDistance: commitDistance,
                commitVelocity: commitVelocity,
                itemCount: 1,
                isCancelled: false
            ),
            0
        )
        XCTAssertEqual(
            ChogumiHorizontalCarouselSwipeMath.resolveStepDelta(
                translationX: .nan,
                velocityX: -500,
                commitDistance: commitDistance,
                commitVelocity: commitVelocity,
                itemCount: 8,
                isCancelled: false
            ),
            0
        )

        // 5. 循环索引回绕
        XCTAssertEqual(ChogumiHorizontalCarouselSwipeMath.steppedIndex(from: 0, by: -1, count: 8), 7)
        XCTAssertEqual(ChogumiHorizontalCarouselSwipeMath.steppedIndex(from: 7, by: 1, count: 8), 0)
        XCTAssertEqual(ChogumiHorizontalCarouselSwipeMath.steppedIndex(from: 3, by: 0, count: 8), 3)
        XCTAssertEqual(ChogumiHorizontalCarouselSwipeMath.steppedIndex(from: 0, by: 1, count: 2), 1)
        XCTAssertEqual(ChogumiHorizontalCarouselSwipeMath.steppedIndex(from: 1, by: 1, count: 2), 0)
        XCTAssertEqual(ChogumiHorizontalCarouselSwipeMath.steppedIndex(from: 0, by: -1, count: 1), 0)
        XCTAssertEqual(ChogumiHorizontalCarouselSwipeMath.steppedIndex(from: 0, by: 1, count: 0), 0)
    }

    func testHorizontalPanPolicyEnforcesEdgeExclusionAxisLockDominanceAndVerticalScrollFailure() {
        // 1. 左边缘 <= 28pt 保留给个人侧栏滑出，内容区 > 28pt 正常接收
        for edgeX in [0 as CGFloat, 12, ChogumiControlMetrics.screenEdgeSwipeWidth] {
            XCTAssertFalse(
                ChogumiHorizontalPanPolicy.shouldReceiveTouch(isEnabled: true, locationX: edgeX),
                "Left-edge x=\(edgeX) must yield to sidebar swipe"
            )
        }
        for contentX in [ChogumiControlMetrics.screenEdgeSwipeWidth + 0.5, 64, 196, 390] {
            XCTAssertTrue(
                ChogumiHorizontalPanPolicy.shouldReceiveTouch(isEnabled: true, locationX: contentX),
                "Content x=\(contentX) must be received"
            )
        }
        XCTAssertFalse(ChogumiHorizontalPanPolicy.shouldReceiveTouch(isEnabled: false, locationX: 200))
        XCTAssertFalse(ChogumiHorizontalPanPolicy.shouldReceiveTouch(isEnabled: true, locationX: .nan))

        // 2. 横向主轴占优（dx > dy * 1.25 且 dx > 0）；纵向拖动与下拉刷新当帧放行
        XCTAssertTrue(
            ChogumiHorizontalPanPolicy.shouldBegin(
                isEnabled: true,
                velocity: CGPoint(x: -240, y: 0),
                translation: CGPoint(x: -12, y: 0)
            )
        )
        XCTAssertTrue(
            ChogumiHorizontalPanPolicy.shouldBegin(
                isEnabled: true,
                velocity: CGPoint(x: 126, y: 100),
                translation: CGPoint(x: 10, y: 8)
            )
        )
        // 恰好 1.25 边界严格不启认
        XCTAssertFalse(
            ChogumiHorizontalPanPolicy.shouldBegin(
                isEnabled: true,
                velocity: CGPoint(x: 125, y: 100),
                translation: CGPoint(x: 10, y: 8)
            )
        )
        // 纵向滚动 / 下拉刷新（.refreshable）立即放行
        XCTAssertFalse(
            ChogumiHorizontalPanPolicy.shouldBegin(
                isEnabled: true,
                velocity: CGPoint(x: 0, y: 260),
                translation: CGPoint(x: 2, y: 18)
            )
        )
        XCTAssertFalse(
            ChogumiHorizontalPanPolicy.shouldBegin(
                isEnabled: true,
                velocity: CGPoint(x: 100, y: 90),
                translation: CGPoint(x: 10, y: 9)
            )
        )
        // 零位移 / 零速度（dx == 0）严禁启认
        XCTAssertFalse(
            ChogumiHorizontalPanPolicy.shouldBegin(
                isEnabled: true,
                velocity: .zero,
                translation: .zero
            )
        )
        // 低速拖移回退到 translation 分量判定
        XCTAssertTrue(
            ChogumiHorizontalPanPolicy.shouldBegin(
                isEnabled: true,
                velocity: CGPoint(x: 0.5, y: 0.2),
                translation: CGPoint(x: -14, y: 4)
            )
        )
        XCTAssertFalse(
            ChogumiHorizontalPanPolicy.shouldBegin(
                isEnabled: true,
                velocity: CGPoint(x: 0.5, y: 0.2),
                translation: CGPoint(x: 4, y: 14)
            )
        )
        XCTAssertFalse(
            ChogumiHorizontalPanPolicy.shouldBegin(
                isEnabled: false,
                velocity: CGPoint(x: 300, y: 0),
                translation: CGPoint(x: 20, y: 0)
            )
        )
        XCTAssertFalse(
            ChogumiHorizontalPanPolicy.shouldBegin(
                isEnabled: true,
                velocity: CGPoint(x: CGFloat.nan, y: 0),
                translation: CGPoint(x: 20, y: 0)
            )
        )

        // 3. 纵向 ScrollView 需等待本水平手势失败；横向滚动容器与禁用态不等待
        XCTAssertTrue(
            ChogumiHorizontalPanPolicy.shouldRequireFailureOfVerticalScroll(
                isEnabled: true,
                contentWidth: 393,
                boundsWidth: 393
            )
        )
        XCTAssertFalse(
            ChogumiHorizontalPanPolicy.shouldRequireFailureOfVerticalScroll(
                isEnabled: true,
                contentWidth: 960,
                boundsWidth: 393
            )
        )
        XCTAssertFalse(
            ChogumiHorizontalPanPolicy.shouldRequireFailureOfVerticalScroll(
                isEnabled: false,
                contentWidth: 393,
                boundsWidth: 393
            )
        )
        XCTAssertFalse(
            ChogumiHorizontalPanPolicy.shouldRequireFailureOfVerticalScroll(
                isEnabled: true,
                contentWidth: .nan,
                boundsWidth: 393
            )
        )
    }

    #if os(iOS)
    @MainActor
    func testAxisLockedHorizontalPanCoordinatorIntegratesWithUIKitRecognizers() {
        let coordinator = ChogumiAxisLockedHorizontalPanGesture.Coordinator(isEnabled: true)
        let hostView = UIView(frame: CGRect(x: 0, y: 0, width: 393, height: 292))
        let pan = StubHorizontalPanGestureRecognizer(target: nil, action: nil)
        hostView.addGestureRecognizer(pan)

        pan.stubVelocity = CGPoint(x: -220, y: 20)
        pan.stubTranslation = CGPoint(x: -16, y: 2)
        XCTAssertTrue(coordinator.gestureRecognizerShouldBegin(pan))

        pan.stubVelocity = CGPoint(x: 10, y: 240)
        pan.stubTranslation = CGPoint(x: 2, y: 18)
        XCTAssertFalse(coordinator.gestureRecognizerShouldBegin(pan))

        pan.stubVelocity = .zero
        pan.stubTranslation = .zero
        XCTAssertFalse(coordinator.gestureRecognizerShouldBegin(pan))

        let verticalScroll = UIScrollView(frame: CGRect(x: 0, y: 0, width: 393, height: 800))
        verticalScroll.contentSize = CGSize(width: 393, height: 2400)
        XCTAssertTrue(
            coordinator.gestureRecognizer(
                pan,
                shouldBeRequiredToFailBy: verticalScroll.panGestureRecognizer
            )
        )

        let horizontalScroll = UIScrollView(frame: CGRect(x: 0, y: 0, width: 393, height: 200))
        horizontalScroll.contentSize = CGSize(width: 1200, height: 200)
        XCTAssertFalse(
            coordinator.gestureRecognizer(
                pan,
                shouldBeRequiredToFailBy: horizontalScroll.panGestureRecognizer
            )
        )

        let nonScrollPan = UIPanGestureRecognizer(target: nil, action: nil)
        let tap = UITapGestureRecognizer(target: nil, action: nil)
        XCTAssertFalse(coordinator.gestureRecognizer(pan, shouldBeRequiredToFailBy: nonScrollPan))
        XCTAssertFalse(coordinator.gestureRecognizer(pan, shouldBeRequiredToFailBy: tap))

        coordinator.isEnabled = false
        pan.stubVelocity = CGPoint(x: -300, y: 0)
        XCTAssertFalse(coordinator.gestureRecognizerShouldBegin(pan))
        XCTAssertFalse(
            coordinator.gestureRecognizer(
                pan,
                shouldBeRequiredToFailBy: verticalScroll.panGestureRecognizer
            )
        )
    }
    #endif
}

#if os(iOS)
@MainActor
private final class StubHorizontalPanGestureRecognizer: UIPanGestureRecognizer {
    var stubVelocity: CGPoint = .zero
    var stubTranslation: CGPoint = .zero

    override func velocity(in view: UIView?) -> CGPoint {
        stubVelocity
    }

    override func translation(in view: UIView?) -> CGPoint {
        stubTranslation
    }
}
#endif
