import ChogumiModel
import ChogumiUI
import Foundation
import SwiftUI
import XCTest

final class B32SubjectDetailPresentationTests: XCTestCase {
    private static let forbiddenMiddleDots: Set<Character> = ["·", "•", "・", "⋅", "∙", "‧", "･"]

    private static func makeSampleSubject(
        id: Int = 400_602,
        type: SubjectType = .anime,
        name: String = "葬送のフリーレン",
        nameCn: String = "葬送的芙莉莲",
        summary: String = "打倒魔王后的勇者一行人，精灵魔法使芙莉莲踏上理解人类旅途的奇幻物语。",
        date: String? = "2023-09-29",
        ratingScore: Double = 8.7,
        ratingRank: Int = 12,
        ratingTotal: Int = 28_450,
        eps: Int? = 28,
        volumes: Int? = nil,
        collectionWish: Int = 6_420,
        collectionCollect: Int = 31_200,
        collectionDoing: Int = 8_910,
        metaTags: [String] = ["TV", "奇幻", "漫画改"],
        tags: [TagBo] = [
            TagBo(name: "MADHOUSE", count: 9_800),
            TagBo(name: "奇幻", count: 8_200),
            TagBo(name: "葬送的芙莉莲", count: 1_200),
            TagBo(name: "公路片", count: 3_410),
        ],
        platform: String = "TV",
        infobox: [SubjectInfoboxBo] = [
            SubjectInfoboxBo(key: "中文名", values: ["葬送的芙莉莲"]),
            SubjectInfoboxBo(key: "别名", values: ["Frieren: Beyond Journey's End"]),
            SubjectInfoboxBo(key: "动画制作", values: ["MADHOUSE"]),
            SubjectInfoboxBo(key: "导演", values: ["斋藤圭一郎"]),
            SubjectInfoboxBo(key: "音乐制作", values: ["東宝ミュージック"]),
        ],
        hasFullDetail: Bool = true
    ) -> SubjectBo {
        SubjectBo(
            id: id,
            type: type,
            name: name,
            nameCn: nameCn,
            summary: summary,
            date: date,
            ratingScore: ratingScore,
            ratingRank: ratingRank,
            ratingTotal: ratingTotal,
            ratingCounts: [40, 25, 35, 80, 260, 1100, 4200, 9800, 8900, 4010],
            eps: eps,
            volumes: volumes,
            collectionWish: collectionWish,
            collectionCollect: collectionCollect,
            collectionDoing: collectionDoing,
            metaTags: metaTags,
            tags: tags,
            platform: platform,
            infobox: infobox,
            hasFullDetail: hasFullDetail
        )
    }

    // MARK: - 1. 简介信任门控与防跳高占位

    func testTrustedSummaryRequiresFullDetail() {
        let partial = Self.makeSampleSubject(
            summary: "搜索残缺快照中的半截简介",
            hasFullDetail: false
        )
        XCTAssertNil(trustedSummaryOf(nil))
        XCTAssertNil(trustedSummaryOf(partial))
        XCTAssertEqual(synopsisSlot(for: nil), .placeholder)
        XCTAssertEqual(synopsisSlot(for: partial), .placeholder)

        let fullWithText = Self.makeSampleSubject(summary: "  完整详情简介正文  ", hasFullDetail: true)
        XCTAssertEqual(trustedSummaryOf(fullWithText), "完整详情简介正文")
        XCTAssertEqual(synopsisSlot(for: fullWithText), .real("完整详情简介正文"))

        let fullBlank = Self.makeSampleSubject(summary: "   \n ", hasFullDetail: true)
        XCTAssertNil(trustedSummaryOf(fullBlank))
        XCTAssertEqual(synopsisSlot(for: fullBlank), .absent)
    }

    // MARK: - 2. 底部拇指坞状态投影与零书签语义

    func testThumbDockPresentationSemantics() {
        // 未收藏：显示「＋ 收藏管理」，绝不出现书签图标
        let uncollected = SubjectThumbDockPresentation(
            subjectType: .anime,
            collectionLoad: .ready(nil, fromCache: false)
        )
        XCTAssertFalse(uncollected.isCollected)
        XCTAssertNil(uncollected.collectionType)
        XCTAssertFalse(uncollected.showsLoadingSpinner)
        XCTAssertEqual(uncollected.leadingSymbolName, "plus")
        XCTAssertFalse(uncollected.leadingSymbolName.contains("bookmark"))
        XCTAssertEqual(uncollected.displayLabel, "＋ 收藏管理")
        XCTAssertNil(uncollected.ratingText)

        // 收藏五态逐一校验：左图标与状态机语义严格一致（绝不全部硬编码 checkmark）
        let expectedStates: [(CollectionType, String, String, Int)] = [
            (.wish, "star.fill", "想看", 0),
            (.doing, "play.fill", "在看", 9),
            (.done, "checkmark", "看过", 10),
            (.onHold, "pause.fill", "搁置", 7),
            (.dropped, "xmark", "抛弃", 4),
        ]
        for (state, expectedSymbol, expectedLabel, rate) in expectedStates {
            let collection = UserCollectionBo(
                subjectId: 400_602,
                subjectType: .anime,
                type: state,
                rate: rate
            )
            let dock = SubjectThumbDockPresentation(
                subjectType: .anime,
                collectionLoad: .ready(collection, fromCache: false)
            )
            XCTAssertTrue(dock.isCollected)
            XCTAssertEqual(dock.collectionType, state)
            XCTAssertEqual(dock.leadingSymbolName, expectedSymbol)
            XCTAssertEqual(dock.statusTitle, expectedLabel)
            XCTAssertEqual(dock.displayLabel, expectedLabel)
            XCTAssertEqual(dock.ratingText, rate > 0 ? "★ \(rate)" : nil)
        }

        // 书籍在读状态：动词自动切为「在读」，图标保持 .doing 的 play.fill
        let readingBook = UserCollectionBo(
            subjectId: 500_001,
            subjectType: .book,
            type: .doing,
            volStatus: 5
        )
        let bookDock = SubjectThumbDockPresentation(
            subjectType: .book,
            collectionLoad: .ready(readingBook, fromCache: true)
        )
        XCTAssertEqual(bookDock.collectionType, .doing)
        XCTAssertEqual(bookDock.leadingSymbolName, "play.fill")
        XCTAssertEqual(bookDock.displayLabel, "在读")

        // 加载中：保持内联转圈标志
        let loadingDock = SubjectThumbDockPresentation(
            subjectType: .anime,
            collectionLoad: .pending
        )
        XCTAssertTrue(loadingDock.showsLoadingSpinner)
    }

    @MainActor
    func testThumbDockRatingBadgeStaysSingleLineUnderConstrainedWidth() {
        let idealBadgeRenderer = ImageRenderer(
            content: SubjectThumbDockRatingBadge(text: "★ 9")
        )
        let constrainedBadgeRenderer = ImageRenderer(
            content: SubjectThumbDockRatingBadge(text: "★ 9")
        )
        constrainedBadgeRenderer.proposedSize = ProposedViewSize(width: 28, height: nil)

        let idealHeight = idealBadgeRenderer.cgImage?.height ?? 0
        let constrainedHeight = constrainedBadgeRenderer.cgImage?.height ?? 0
        let idealWidth = idealBadgeRenderer.cgImage?.width ?? 0
        let constrainedWidth = constrainedBadgeRenderer.cgImage?.width ?? 0

        XCTAssertGreaterThan(idealHeight, 0)
        XCTAssertEqual(constrainedHeight, idealHeight)
        XCTAssertEqual(constrainedWidth, idealWidth)
    }

    // MARK: - 3. 光感章节灯牌窗口化、锚点推导与零千分位逗号

    func testLuminousRailAnchoringWindowingAndZeroCommas() {
        let today = BangumiSite.CalendarDay(year: 2026, month: 11, day: 26)
        let longEpisodes = (1...1155).map { number in
            EpisodeBo(
                id: 10_000 + number,
                subjectId: 999,
                type: EpisodeType.normal,
                name: "Adventure \(number)",
                nameCn: "第\(number)话 航向新世界",
                sort: Double(number),
                airdate: number <= 1130 ? "2025-01-01" : "2027-01-01",
                comment: number == 1125 ? 1284 : 12
            )
        }
        var watchStates: [Int: EpisodeStatus] = [:]
        for number in 1...1124 {
            watchStates[10_000 + number] = .done
        }

        let rail = SubjectLuminousRailPresentation(
            episodes: longEpisodes,
            watchStates: watchStates,
            subjectDate: "1999-10-20",
            today: today
        )

        XCTAssertFalse(rail.isWindowed)
        XCTAssertEqual(rail.tiles.count, 1155)
        XCTAssertEqual(rail.currentWatchedEpisodeId, 10_000 + 1124)
        XCTAssertEqual(rail.nextUnwatchedEpisodeId, 10_000 + 1125)
        XCTAssertEqual(rail.anchorEpisodeId, 10_000 + 1125)
        XCTAssertEqual(rail.progressSubtitle, "已看 1124 / 1155 话")
        XCTAssertEqual(rail.trailingAllTitle, "全部 1155 话")
        XCTAssertFalse(rail.progressSubtitle.contains(","))
        XCTAssertFalse(rail.trailingAllTitle.contains(","))

        let nextTile = rail.tiles.first { $0.id == 10_000 + 1125 }
        XCTAssertEqual(nextTile?.epCodeText, "EP 1125")
        XCTAssertEqual(nextTile?.visualState, .nextUnwatched)
        XCTAssertEqual(nextTile?.commentCountText, "1284")
        XCTAssertEqual(nextTile?.epCodeText.contains(","), false)
        XCTAssertEqual(nextTile?.commentCountText?.contains(","), false)

        let ranges = EpisodeTracking.episodeRanges(longEpisodes)
        let eleventhRangeLabel = episodeRangeSegmentTitle(ranges[10])
        XCTAssertEqual(eleventhRangeLabel, "1001–1100")
        XCTAssertFalse(eleventhRangeLabel.contains(","))
    }

    // MARK: - 4. 关联作品 3:4 竖版海报左上角关系角标规则

    func testRelationBadgeNamingAndWeightGrouping() {
        let mangaSource = SubjectRelationBo(
            id: 101,
            type: .book,
            name: "原作漫画",
            nameCn: "原作漫画",
            relationId: 1,
            order: 0,
            score: 8.9
        )
        let unknownAdaptation = SubjectRelationBo(
            id: 102,
            type: .unknown,
            name: "未知改编",
            nameCn: "未知改编",
            relationId: 1,
            order: 1,
            score: 7.2
        )
        let sequelAnime = SubjectRelationBo(
            id: 103,
            type: .anime,
            name: "第二季",
            nameCn: "第二季",
            relationId: 3,
            order: 0,
            score: 8.6
        )
        let ostAlbum = SubjectRelationBo(
            id: 104,
            type: .music,
            name: "Original Soundtrack",
            nameCn: "原声带",
            relationId: 3001,
            order: 0,
            score: 8.4
        )

        let fullFeatures = appFeatures(
            mode: .full,
            showPublicRatings: true,
            showCoverScores: true,
            showFriendMarks: true
        )
        let sections = relationWeightSections(
            relations: [mangaSource, unknownAdaptation, sequelAnime, ostAlbum]
        )
        XCTAssertEqual(sections.map(\.weight), [SubjectRelationWeight.main, .musicAndMerch])

        let mainItems = sections[0].items
        XCTAssertEqual(mainItems.first(where: { $0.id == 101 })?.badgeText, "书籍")
        XCTAssertEqual(mainItems.first(where: { $0.id == 102 })?.badgeText, "改编")
        XCTAssertEqual(mainItems.first(where: { $0.id == 103 })?.badgeText, "续集")
        XCTAssertEqual(
            ChogumiCoverScoreBadge.resolvedBadge(
                score: mainItems.first(where: { $0.id == 101 })?.relation.score ?? 0,
                rank: 0,
                features: fullFeatures
            ),
            .score("8.9")
        )

        let musicItems = sections[1].items
        XCTAssertEqual(musicItems.first(where: { $0.id == 104 })?.badgeText, "原声集")
    }

    func testOverviewRelationCardsPrioritizeCoreStoryAheadOfTieInGamesAndCatchAllOther() {
        var relations: [SubjectRelationBo] = [
            SubjectRelationBo(id: 10, type: .book, name: "Tie-in Novel", nameCn: "联动轻小说", relationId: 1, order: 0, score: 0.0),
            SubjectRelationBo(id: 11, type: .book, name: "ONE PIECE", nameCn: "海贼王 原作漫画", relationId: 1, order: 0, score: 8.9),
            SubjectRelationBo(id: 990, type: .game, name: "Catch-all Game", nameCn: "其他关联游戏", relationId: 99, order: 0, score: 8.5),
        ]
        for idx in 1...8 {
            relations.append(
                SubjectRelationBo(
                    id: 500 + idx,
                    type: .game,
                    name: "Mobile Game \(idx)",
                    nameCn: "联动手游 \(idx)",
                    relationId: 1,
                    order: 0,
                    score: 6.0 + Double(idx) * 0.2
                )
            )
        }
        relations.append(contentsOf: [
            SubjectRelationBo(id: 20, type: .anime, name: "Elbaph Arc", nameCn: "航海王 埃鲁巴夫篇", relationId: 3, order: 0, score: 8.6),
            SubjectRelationBo(id: 30, type: .anime, name: "Side Story", nameCn: "剧场版番外", relationId: 6, order: 0, score: 8.1),
            SubjectRelationBo(id: 40, type: .music, name: "OST", nameCn: "原声集", relationId: 3001, order: 0, score: 8.3),
        ])

        let cards = overviewRelationCards(relations: relations, limit: 8)
        XCTAssertEqual(cards.count, 8)
        // 原作高分漫画排在无分轻小说前，直接续集「航海王 埃鲁巴夫篇」绝不被大量联动游戏挤出首屏横轨。
        XCTAssertEqual(cards[0].id, 11)
        XCTAssertEqual(cards[1].id, 10)
        XCTAssertEqual(cards[2].id, 20)
        XCTAssertFalse(cards.contains(where: { $0.id == 990 }))

        let weights = cards.map(\.weight.rawValue)
        XCTAssertEqual(weights, weights.sorted())

        let sections = relationWeightSections(relations: relations)
        let otherSection = sections.first { $0.weight == .other }
        XCTAssertTrue(otherSection?.items.contains(where: { $0.id == 990 }) == true)
    }

    func testHeroPillsShowCompactScoreAndInfoLabels() {
        let fullFeatures = appFeatures(
            mode: .full,
            showPublicRatings: true,
            showCoverScores: true,
            showFriendMarks: true
        )
        let withTags = SubjectHeroPresentation(subject: Self.makeSampleSubject(), features: fullFeatures)
        XCTAssertEqual(withTags.scorePill?.scoreText, "8.7 分")
        XCTAssertEqual(withTags.infoAndTagsPillTitle, "资料")

        let withoutTags = SubjectHeroPresentation(
            subject: Self.makeSampleSubject(metaTags: [], tags: []),
            features: fullFeatures
        )
        XCTAssertEqual(withoutTags.infoAndTagsPillTitle, "资料")
    }

    @MainActor
    func testHeroGlassPillsStaySingleLineUnderConstrainedWidth() {
        let pill = SubjectScorePillPresentation(
            scoreText: "8.7 分",
            showsPerspectiveAction: true,
            accessibilityLabel: "评分 8.7 分，打开数据透视"
        )
        let idealRenderer = ImageRenderer(
            content: SubjectHeroGlassPillsView(
                scorePill: pill,
                infoTitle: "资料",
                onOpenStats: {},
                onOpenInfoAndTags: {}
            )
        )
        let constrainedRenderer = ImageRenderer(
            content: SubjectHeroGlassPillsView(
                scorePill: pill,
                infoTitle: "资料",
                onOpenStats: {},
                onOpenInfoAndTags: {}
            )
        )
        constrainedRenderer.proposedSize = ProposedViewSize(width: 48, height: nil)

        let idealHeight = idealRenderer.cgImage?.height ?? 0
        let constrainedHeight = constrainedRenderer.cgImage?.height ?? 0
        let idealWidth = idealRenderer.cgImage?.width ?? 0
        let constrainedWidth = constrainedRenderer.cgImage?.width ?? 0

        XCTAssertGreaterThan(idealHeight, 0)
        XCTAssertEqual(constrainedHeight, idealHeight)
        XCTAssertEqual(constrainedWidth, idealWidth)
    }

    func testEpisodeTileVisualPaletteUnifiesAllWatchedStatesInLightAndDark() {
        for scheme in [ColorScheme.light, .dark] {
            let watchedTile = EpisodeTileVisualPalette.resolve(for: LuminousEpisodeVisualState.watched, colorScheme: scheme)
            let currentWatchedTile = EpisodeTileVisualPalette.resolve(for: LuminousEpisodeVisualState.currentWatched, colorScheme: scheme)
            let nextTile = EpisodeTileVisualPalette.resolve(for: LuminousEpisodeVisualState.nextUnwatched, colorScheme: scheme)
            let airedTile = EpisodeTileVisualPalette.resolve(for: LuminousEpisodeVisualState.airedUnwatched, colorScheme: scheme)
            let unairedTile = EpisodeTileVisualPalette.resolve(for: LuminousEpisodeVisualState.unaired, colorScheme: scheme)

            // 所有已看章节（watched 与 currentWatched）在光感横轨与 5 列网格均严格共用单一面板颜色与描边。
            XCTAssertEqual(watchedTile, currentWatchedTile)
            XCTAssertEqual(
                EpisodeTileVisualPalette.resolve(for: EpisodeCellKind.watched, colorScheme: scheme),
                EpisodeTileVisualPalette.resolve(for: EpisodeCellKind.current, colorScheme: scheme)
            )
            XCTAssertEqual(
                EpisodeTileVisualPalette.resolve(for: EpisodeCellKind.watched, colorScheme: scheme),
                watchedTile
            )
            XCTAssertEqual(
                EpisodeTileVisualPalette.resolve(for: EpisodeCellKind.aired, colorScheme: scheme),
                airedTile
            )
            XCTAssertEqual(
                EpisodeTileVisualPalette.resolve(for: EpisodeCellKind.wish, colorScheme: scheme),
                airedTile
            )
            XCTAssertEqual(
                EpisodeTileVisualPalette.resolve(for: EpisodeCellKind.next, colorScheme: scheme),
                nextTile
            )
            XCTAssertEqual(
                EpisodeTileVisualPalette.resolve(for: EpisodeCellKind.unaired, colorScheme: scheme),
                unairedTile
            )
            XCTAssertNotEqual(watchedTile.topFill, airedTile.topFill)
            XCTAssertNotEqual(watchedTile.topFill, nextTile.topFill)
            XCTAssertNotEqual(watchedTile.topFill, unairedTile.topFill)
            XCTAssertFalse(watchedTile.isRecessed)
            XCTAssertFalse(nextTile.isRecessed)
            XCTAssertFalse(airedTile.isRecessed)
            XCTAssertTrue(unairedTile.isRecessed)
            XCTAssertEqual(unairedTile.shadowRadius, 0)
            XCTAssertGreaterThan(nextTile.shadowRadius, airedTile.shadowRadius)
            XCTAssertNotEqual(watchedTile.topFill, watchedTile.bottomFill)
            XCTAssertNotEqual(nextTile.topFill, nextTile.bottomFill)
            XCTAssertNotEqual(airedTile.topFill, airedTile.bottomFill)
            XCTAssertEqual(unairedTile.topFill, unairedTile.bottomFill)
        }
    }

    @MainActor
    func testEpisodeKeycapSurfaceRendersAllStates() {
        for scheme in [ColorScheme.light, .dark] {
            for category in EpisodeVisualCategory.allCases {
                let renderer = ImageRenderer(
                    content: EpisodeKeycapSurface(category: category, cornerRadius: ChogumiRadius.lg)
                        .frame(
                            width: SubjectDetailMetrics.luminousTileWidth,
                            height: SubjectDetailMetrics.luminousTileHeight
                        )
                        .padding(ChogumiSpacing.sm)
                        .environment(\.colorScheme, scheme)
                )
                XCTAssertNotNil(renderer.cgImage)
            }
        }
    }

    func testTactileEpisodeMetricsMatchSpec() {
        XCTAssertEqual(SubjectDetailMetrics.luminousTileWidth, 152)
        XCTAssertEqual(SubjectDetailMetrics.luminousTileHeight, 88)
        XCTAssertEqual(SubjectDetailMetrics.episodeGridCellMinHeight, 56)
        XCTAssertEqual(SubjectDetailMetrics.episodeKeycapBevelWidth, ChogumiControlMetrics.strokeBorderWidth)
        XCTAssertEqual(SubjectDetailMetrics.episodeKeycapPressedScale, ChogumiControlMetrics.pressedButtonScale)
        XCTAssertEqual(SubjectDetailMetrics.episodeKeycapPressedOffsetY, 1)
        XCTAssertEqual(SubjectDetailMetrics.episodeRecessedBorderWidth, 0.5)
        XCTAssertEqual(SubjectDetailMetrics.heroContentBottomPadding, ChogumiSpacing.xs)
        XCTAssertEqual(SubjectDetailMetrics.episodeRailCascadeStep, 0.028, accuracy: 0.0001)
        XCTAssertEqual(SubjectDetailMetrics.episodeGridCascadeStep, 0.022, accuracy: 0.0001)
        XCTAssertLessThan(SubjectDetailMetrics.episodeSweepLeadingEdgeFraction, 0)
        XCTAssertGreaterThan(SubjectDetailMetrics.episodeSweepTrailingEdgeFraction, 0)
        XCTAssertGreaterThan(SubjectDetailMetrics.episodeSweepHeightMultiplier, 1)
        XCTAssertEqual(SubjectDetailMetrics.episodeUnairedShakeFactors.last, 0)
        XCTAssertEqual(SubjectDetailMetrics.thumbDockHeight, 46)
    }

    func testEpisodeVisualCategoryMapsLuminousAndGridStatesUniformly() {
        XCTAssertEqual(EpisodeVisualCategory(visualState: .watched), .watched)
        XCTAssertEqual(EpisodeVisualCategory(visualState: .currentWatched), .watched)
        XCTAssertEqual(EpisodeVisualCategory(visualState: .nextUnwatched), .next)
        XCTAssertEqual(EpisodeVisualCategory(visualState: .airedUnwatched), .aired)
        XCTAssertEqual(EpisodeVisualCategory(visualState: .unaired), .unaired)

        XCTAssertEqual(EpisodeVisualCategory(cellKind: .watched), .watched)
        XCTAssertEqual(EpisodeVisualCategory(cellKind: .current), .watched)
        XCTAssertEqual(EpisodeVisualCategory(cellKind: .next), .next)
        XCTAssertEqual(EpisodeVisualCategory(cellKind: .aired), .aired)
        XCTAssertEqual(EpisodeVisualCategory(cellKind: .wish), .aired)
        XCTAssertEqual(EpisodeVisualCategory(cellKind: .dropped), .unaired)
        XCTAssertEqual(EpisodeVisualCategory(cellKind: .unaired), .unaired)
    }

    func testEpisodeFeedbackTransitionResolvePulseCoversAllStateChanges() {
        // 标为已看：任意非已看态进入已看态触发翠绿确认脉冲
        XCTAssertEqual(EpisodeFeedbackTransition.resolvePulse(from: .aired, to: .watched), .markedWatched)
        XCTAssertEqual(EpisodeFeedbackTransition.resolvePulse(from: .next, to: .watched), .markedWatched)
        XCTAssertEqual(EpisodeFeedbackTransition.resolvePulse(from: .unaired, to: .watched), .markedWatched)

        // 晋升下一话：非已看态进入下一话触发钴蓝焦点到达脉冲
        XCTAssertEqual(EpisodeFeedbackTransition.resolvePulse(from: .aired, to: .next), .promotedToNext)
        XCTAssertEqual(EpisodeFeedbackTransition.resolvePulse(from: .unaired, to: .next), .promotedToNext)

        // 撤回已看：含直接从已看退回下一话（反向撤回走沉静回落而非庆祝脉冲）
        XCTAssertEqual(EpisodeFeedbackTransition.resolvePulse(from: .watched, to: .aired), .unwatched)
        XCTAssertEqual(EpisodeFeedbackTransition.resolvePulse(from: .watched, to: .next), .unwatched)
        XCTAssertEqual(EpisodeFeedbackTransition.resolvePulse(from: .watched, to: .unaired), .unwatched)

        // 其余降级或无变化不触发脉冲
        XCTAssertEqual(EpisodeFeedbackTransition.resolvePulse(from: .next, to: .aired), .none)
        XCTAssertEqual(EpisodeFeedbackTransition.resolvePulse(from: .next, to: .unaired), .none)
        XCTAssertEqual(EpisodeFeedbackTransition.resolvePulse(from: .aired, to: .unaired), .none)
        XCTAssertEqual(EpisodeFeedbackTransition.resolvePulse(from: .unaired, to: .aired), .none)

        for category in [EpisodeVisualCategory.watched, .next, .aired, .unaired] {
            XCTAssertEqual(EpisodeFeedbackTransition.resolvePulse(from: category, to: category), .none)
        }
    }

    @MainActor
    func testEpisodeKeycapStateFeedbackModifierRendersAllStates() {
        let feedbackKinds: [EpisodeFeedbackKind?] = [nil, .advance, .retract, .promotedToNext, .waveBump, .unairedShake]
        for scheme in [ColorScheme.light, .dark] {
            for (index, category) in EpisodeVisualCategory.allCases.enumerated() {
                let kind = feedbackKinds[index % feedbackKinds.count]
                let event = kind.map { EpisodeTileFeedbackEvent(generation: UInt64(index + 1), kind: $0) }
                let renderer = ImageRenderer(
                    content: EpisodeKeycapSurface(category: category, cornerRadius: ChogumiRadius.lg)
                        .frame(
                            width: SubjectDetailMetrics.luminousTileWidth,
                            height: SubjectDetailMetrics.luminousTileHeight
                        )
                        .episodeKeycapStateFeedback(
                            category: category,
                            cornerRadius: ChogumiRadius.lg,
                            feedbackEvent: event
                        )
                        .padding(ChogumiSpacing.sm)
                        .environment(\.colorScheme, scheme)
                )
                XCTAssertNotNil(renderer.cgImage)
            }
        }
    }

    func testEpisodeCascadePlanAdvanceRetractCompletionWaveAndReduceMotion() {
        let episodeIds = (1...12).map { 100 + $0 }

        // 1. 前进 +3：从前往后依次点亮翡翠，附带下一话晋升与平移延迟
        let advanceTap = EpisodeTap(
            target: .episode(id: 106, sort: 6),
            forward: true,
            changes: [104: .fill, 105: .fill, 106: .fill],
            completes: false
        )
        let advancePlan = EpisodeCascadePlan.build(
            tap: advanceTap,
            orderedEpisodeIds: episodeIds,
            nextEpisodeIdAfterTap: 107,
            stepInterval: SubjectDetailMetrics.episodeRailCascadeStep,
            includeCompletionWave: false,
            reducedMotion: false
        )
        XCTAssertTrue(advancePlan.isForward)
        XCTAssertEqual(advancePlan.steps.map(\.episodeId), [104, 105, 106])
        XCTAssertTrue(advancePlan.steps.allSatisfy { $0.kind == .advance })
        XCTAssertEqual(advancePlan.steps[0].delay, 0, accuracy: 0.0001)
        XCTAssertEqual(advancePlan.steps[1].delay, SubjectDetailMetrics.episodeRailCascadeStep, accuracy: 0.0001)
        XCTAssertEqual(advancePlan.steps[2].delay, SubjectDetailMetrics.episodeRailCascadeStep * 2, accuracy: 0.0001)
        XCTAssertNil(advancePlan.retractFocalMeltDelay)
        XCTAssertEqual(advancePlan.promotedEpisodeId, 107)
        XCTAssertTrue(advancePlan.completionWaveSteps.isEmpty)

        // 2. 后退 -3：严格从后往前（逆序倒带）泛起暖琥珀，且在平移归中后才融蓝
        let retractTap = EpisodeTap(
            target: .episode(id: 103, sort: 3),
            forward: false,
            changes: [104: .clear, 105: .clear, 106: .clear],
            completes: false
        )
        let retractPlan = EpisodeCascadePlan.build(
            tap: retractTap,
            orderedEpisodeIds: episodeIds,
            nextEpisodeIdAfterTap: 104,
            stepInterval: SubjectDetailMetrics.episodeGridCascadeStep,
            includeCompletionWave: true,
            reducedMotion: false
        )
        XCTAssertFalse(retractPlan.isForward)
        XCTAssertEqual(retractPlan.steps.map(\.episodeId), [106, 105, 104])
        XCTAssertTrue(retractPlan.steps.allSatisfy { $0.kind == .retract })
        XCTAssertLessThan(retractPlan.steps[0].delay, retractPlan.steps[1].delay)
        XCTAssertLessThan(retractPlan.steps[1].delay, retractPlan.steps[2].delay)
        XCTAssertNotNil(retractPlan.retractFocalMeltDelay)
        XCTAssertEqual(
            retractPlan.retractFocalMeltDelay ?? 0,
            retractPlan.panDelay + SubjectDetailMetrics.episodeRetractBlueMeltOffset,
            accuracy: 0.0001
        )
        XCTAssertNil(retractPlan.promotedEpisodeId)
        XCTAssertTrue(retractPlan.completionWaveSteps.isEmpty)

        // 3. 看完最后一话：触发从末格向前的反向庆祝波浪（TileWave）
        let completeTap = EpisodeTap(
            target: .episode(id: 112, sort: 12),
            forward: true,
            changes: [111: .fill, 112: .fill],
            completes: true
        )
        let completePlan = EpisodeCascadePlan.build(
            tap: completeTap,
            orderedEpisodeIds: episodeIds,
            nextEpisodeIdAfterTap: nil,
            stepInterval: SubjectDetailMetrics.episodeGridCascadeStep,
            includeCompletionWave: true,
            reducedMotion: false
        )
        XCTAssertEqual(completePlan.completionWaveSteps.first?.episodeId, 112)
        XCTAssertEqual(completePlan.completionWaveSteps.last?.episodeId, 101)
        XCTAssertTrue(completePlan.completionWaveSteps.allSatisfy { $0.kind == .waveBump })
        XCTAssertNotNil(completePlan.completionWaveStartDelay)

        // 4. 减弱动态效果：全部延迟归零，取消反向波浪与融蓝延后
        let reducedPlan = EpisodeCascadePlan.build(
            tap: completeTap,
            orderedEpisodeIds: episodeIds,
            nextEpisodeIdAfterTap: nil,
            stepInterval: SubjectDetailMetrics.episodeGridCascadeStep,
            includeCompletionWave: true,
            reducedMotion: true
        )
        XCTAssertTrue(reducedPlan.steps.allSatisfy { $0.delay == 0 })
        XCTAssertEqual(reducedPlan.panDelay, 0)
        XCTAssertNil(reducedPlan.retractFocalMeltDelay)
        XCTAssertTrue(reducedPlan.completionWaveSteps.isEmpty)
    }

    @MainActor
    func testEpisodeCascadeCoordinatorReducedMotionAndUnairedShake() {
        let coordinator = EpisodeCascadeCoordinator()

        coordinator.triggerUnairedShake(episodeId: 201)
        let firstShake = coordinator.event(for: 201)
        XCTAssertEqual(firstShake?.kind, .unairedShake)
        XCTAssertTrue(coordinator.visualOverrides.isEmpty)

        coordinator.triggerUnairedShake(episodeId: 201)
        let secondShake = coordinator.event(for: 201)
        XCTAssertEqual(secondShake?.kind, .unairedShake)
        XCTAssertGreaterThan(secondShake?.generation ?? 0, firstShake?.generation ?? 0)

        var pannedDirection: Bool?
        let tap = EpisodeTap(
            target: .episode(id: 102, sort: 2),
            forward: false,
            changes: [103: .clear, 104: .clear],
            completes: false
        )
        coordinator.start(
            tap: tap,
            previousCategories: [103: .watched, 104: .watched],
            orderedEpisodeIds: [101, 102, 103, 104],
            nextEpisodeIdAfterTap: 103,
            stepInterval: SubjectDetailMetrics.episodeRailCascadeStep,
            holdRetractFocalUntilMelt: true,
            reducedMotion: true
        ) { isForward in
            pannedDirection = isForward
        }

        XCTAssertEqual(pannedDirection, false)
        XCTAssertEqual(coordinator.event(for: 104)?.kind, .retract)
        XCTAssertEqual(coordinator.event(for: 103)?.kind, .retract)

        coordinator.reset()
        XCTAssertTrue(coordinator.feedbackEvents.isEmpty)
        XCTAssertTrue(coordinator.visualOverrides.isEmpty)
    }

    @MainActor
    func testPersonGridLayoutColumnsFeatureGatingAndRendering() {
        // 1. 「谁在看」状态机顺序：默认首位为「在看」，仅含五态（不含「全部/最近」）
        XCTAssertEqual(CollectionType.collectorFilterOrder, [.doing, .done, .wish, .onHold, .dropped])

        // 2. 自适应列数与头像直径
        XCTAssertEqual(ChogumiPersonGridLayout.columnCount(forAvailableWidth: 440, isAccessibilitySize: false), 4)
        XCTAssertEqual(ChogumiPersonGridLayout.columnCount(forAvailableWidth: 393, isAccessibilitySize: false), 4)
        XCTAssertEqual(ChogumiPersonGridLayout.columnCount(forAvailableWidth: 375, isAccessibilitySize: false), 3)
        XCTAssertEqual(ChogumiPersonGridLayout.columnCount(forAvailableWidth: 393, isAccessibilitySize: true), 3)
        XCTAssertEqual(ChogumiPersonGridLayout.columnCount(forAvailableWidth: 260, isAccessibilitySize: false), 2)

        XCTAssertEqual(ChogumiPersonGridLayout.avatarDiameter(forColumnCount: 4), 68)
        XCTAssertEqual(ChogumiPersonGridLayout.avatarDiameter(forColumnCount: 3), 76)
        XCTAssertEqual(ChogumiPersonGridLayout.avatarDiameter(forColumnCount: 2), 84)

        // 3. 紧凑计数文案（零千分位逗号）
        XCTAssertNil(ChogumiPersonGridLayout.compactCountText(0))
        XCTAssertEqual(ChogumiPersonGridLayout.compactCountText(683), "683")
        XCTAssertEqual(ChogumiPersonGridLayout.compactCountText(19_235), "1.9万")

        // 4. 评分挂头像与好友角标严格受 AppFeatures 门控
        let fullFeatures = appFeatures(
            mode: .full,
            showPublicRatings: true,
            showCoverScores: true,
            showFriendMarks: true
        )
        let focusFeatures = appFeatures(
            mode: .focus,
            showPublicRatings: false,
            showCoverScores: false,
            showFriendMarks: false
        )
        let fullItem = ChogumiPersonGridItemPresentation(
            displayName: "小寒",
            ratingScore: 9,
            isFriend: true,
            features: fullFeatures
        )
        XCTAssertEqual(fullItem.ratingBadgeText, "9")
        XCTAssertTrue(fullItem.showsFriendBadge)
        XCTAssertTrue(fullItem.accessibilityLabel.contains("好友"))
        XCTAssertTrue(fullItem.accessibilityLabel.contains("9"))

        let focusItem = ChogumiPersonGridItemPresentation(
            displayName: "小寒",
            ratingScore: 9,
            isFriend: true,
            features: focusFeatures
        )
        XCTAssertNil(focusItem.ratingBadgeText)
        XCTAssertFalse(focusItem.showsFriendBadge)

        let unratedItem = ChogumiPersonGridItemPresentation(
            displayName: "星野",
            ratingScore: 0,
            isFriend: false,
            features: fullFeatures
        )
        XCTAssertNil(unratedItem.ratingBadgeText)
        XCTAssertFalse(unratedItem.showsFriendBadge)

        // 5. ImageRenderer 浅深色离屏渲染校验
        for scheme in [ColorScheme.light, .dark] {
            let itemRenderer = ImageRenderer(
                content: ChogumiPersonGridItem(
                    avatarURL: nil,
                    displayName: "海风吹过的清晨",
                    seed: 42,
                    avatarSize: ChogumiPersonGridMetrics.avatarSizeRegular,
                    ratingScore: 9,
                    isFriend: true,
                    features: fullFeatures,
                    onTap: {}
                )
                .frame(width: 92)
                .padding(ChogumiSpacing.sm)
                .environment(\.colorScheme, scheme)
            )
            XCTAssertNotNil(itemRenderer.cgImage)

            let skeletonRenderer = ImageRenderer(
                content: ChogumiPersonGridItemSkeleton()
                    .frame(width: 92)
                    .padding(ChogumiSpacing.sm)
                    .environment(\.colorScheme, scheme)
            )
            XCTAssertNotNil(skeletonRenderer.cgImage)
        }
    }

    // MARK: - 5. 专注模式（publicRatings / community 关闭）严格门控

    func testFocusModeGatesRatingsAndStats() {
        let subject = Self.makeSampleSubject()
        let focusFeatures = appFeatures(
            mode: .focus,
            showPublicRatings: false,
            showCoverScores: false,
            showFriendMarks: false
        )
        let fullFeatures = appFeatures(
            mode: .full,
            showPublicRatings: true,
            showCoverScores: true,
            showFriendMarks: true
        )

        let focusHero = SubjectHeroPresentation(subject: subject, features: focusFeatures)
        let fullHero = SubjectHeroPresentation(subject: subject, features: fullFeatures)

        XCTAssertNil(focusHero.scorePill)
        XCTAssertEqual(fullHero.scorePill?.scoreText, "8.7 分")
        XCTAssertEqual(fullHero.scorePill?.showsPerspectiveAction, true)
        XCTAssertEqual(fullHero.infoAndTagsPillTitle, "资料")
        XCTAssertFalse(subjectStatsVisible(ratingTotal: subject.ratingTotal, features: focusFeatures))
        XCTAssertTrue(subjectStatsVisible(ratingTotal: subject.ratingTotal, features: fullFeatures))
        XCTAssertFalse(subjectStatsVisible(ratingTotal: 5, features: fullFeatures))

        let relation = SubjectRelationBo(
            id: 201,
            type: .anime,
            name: "Sequel",
            nameCn: "续篇",
            relationId: 3,
            score: 8.8
        )
        let cards = overviewRelationCards(relations: [relation])
        XCTAssertNil(
            ChogumiCoverScoreBadge.resolvedBadge(
                score: cards[0].relation.score,
                rank: 0,
                features: focusFeatures
            )
        )
        XCTAssertEqual(
            ChogumiCoverScoreBadge.resolvedBadge(
                score: cards[0].relation.score,
                rank: 0,
                features: fullFeatures
            ),
            .score("8.8")
        )

        // 关闭封面评分（coverScores == false）但保留公共评分（publicRatings == true）时，
        // 系列海报经 ChogumiCoverScoreBadge 隐藏封面评分，但保留数值 score 供统计透视折线图绘制
        let noCoverScoreFeatures = appFeatures(
            mode: .full,
            showPublicRatings: true,
            showCoverScores: false,
            showFriendMarks: true
        )
        let seriesItems = seriesCardItems(
            current: subject,
            series: SubjectSeries(before: [], after: [relation])
        )
        XCTAssertEqual(seriesItems.count, 2)
        XCTAssertNil(
            ChogumiCoverScoreBadge.resolvedBadge(
                score: seriesItems[0].score,
                rank: 0,
                features: noCoverScoreFeatures
            )
        )
        XCTAssertNil(
            ChogumiCoverScoreBadge.resolvedBadge(
                score: seriesItems[1].score,
                rank: 0,
                features: noCoverScoreFeatures
            )
        )
        XCTAssertEqual(seriesItems[0].score, 8.7, accuracy: 0.001)
        XCTAssertEqual(seriesItems[1].score, 8.8, accuracy: 0.001)
    }

    // MARK: - 6. 零中点字符、资料拆分、标签搜索路由与职位聚合

    func testZeroMiddleDotsAndInfoTagPartition() {
        let subject = Self.makeSampleSubject()
        let hero = SubjectHeroPresentation(
            subject: subject,
            features: appFeatures(
                mode: .full,
                showPublicRatings: true,
                showCoverScores: true,
                showFriendMarks: true
            )
        )
        let joinedMeta = MetaText.joined(hero.metaParts)
        XCTAssertFalse(joinedMeta.isEmpty)
        for dot in Self.forbiddenMiddleDots {
            XCTAssertFalse(joinedMeta.contains(dot))
        }

        let watching = WatchingRowPresentation(subject: subject)
        let joinedWatching = MetaText.joined(watching.metaParts)
        XCTAssertEqual(watching.metaParts, ["8910 在看", "31200 看过", "6420 想看"])
        for dot in Self.forbiddenMiddleDots {
            XCTAssertFalse(joinedWatching.contains(dot))
        }
        XCTAssertFalse(joinedWatching.contains(","))

        // 标签芯片：metaTags 置顶，同名标签去重，剔除作品同名标签
        let chips = subjectTagChips(for: subject)
        XCTAssertEqual(chips.map(\.name), ["TV", "奇幻", "漫画改", "MADHOUSE", "公路片"])
        XCTAssertTrue(chips[0].isMeta && chips[0].source == .publicTag)
        XCTAssertEqual(chips[1].count, 8_200)
        XCTAssertEqual(chips[3].source, .user)

        let criteria = tagSearchCriteria(type: subject.type, value: chips[1].name, source: chips[1].source)
        XCTAssertNotNil(criteria)
        XCTAssertEqual(criteria?.subjectType, .anime)
        XCTAssertEqual(criteria?.isActive, true)

        // 资料分区：剔除与 displayName 重复的单值「中文名」，保留未建卡的「音乐制作」至 otherStaffFacts
        let partition = subjectInfoPartition(
            subject: subject,
            displayedTitle: subject.displayName,
            linkedStaffPositions: ["动画制作", "导演"]
        )
        XCTAssertFalse(partition.workFacts.contains(where: { $0.key == "中文名" }))
        XCTAssertTrue(partition.workFacts.contains(where: { $0.key == "别名" }))
        XCTAssertEqual(partition.otherStaffFacts, [SubjectFactRow(key: "音乐制作", value: "東宝ミュージック")])

        // 制作人员职位排序：keyPositions（导演 -> 动画制作）优先于非关键职位
        let persons = [
            RelatedPersonBo(id: 1, name: "甲", type: 1, relation: "色彩设计"),
            RelatedPersonBo(id: 2, name: "MADHOUSE", type: 2, relation: "动画制作"),
            RelatedPersonBo(id: 3, name: "斋藤圭一郎", type: 1, relation: "导演"),
        ]
        let rows = staffPositionRows(persons: persons, type: .anime)
        XCTAssertEqual(rows.map(\.position), ["导演", "动画制作", "色彩设计"])
    }

    @MainActor
    func testSpecialToggleCascadeDirectionAndHeroBackdropMetrics() {
        XCTAssertEqual(SubjectDetailMetrics.heroBlurredBackdropWidthPx, 200)

        let coordinator = EpisodeCascadeCoordinator()
        coordinator.triggerSpecialToggle(episodeId: 901, isForward: true)
        let forwardEvent = coordinator.event(for: 901)
        XCTAssertEqual(forwardEvent?.kind, .advance)

        coordinator.triggerSpecialToggle(episodeId: 901, isForward: false)
        let reverseEvent = coordinator.event(for: 901)
        XCTAssertEqual(reverseEvent?.kind, .retract)
        XCTAssertGreaterThan(reverseEvent?.generation ?? 0, forwardEvent?.generation ?? 0)
    }
}
