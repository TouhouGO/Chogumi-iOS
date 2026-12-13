import ChogumiModel
@testable import ChogumiUI
import SwiftUI
import XCTest

final class ProgressPresentationTests: XCTestCase {
    private let fixedToday: BangumiSite.CalendarDay = {
        guard let parsed = BangumiSite.CalendarDay.parseISODate("2026-11-25") else {
            fatalError("Expected valid ISO date")
        }
        return parsed
    }()

    func testFiveStateVerbLabelsAcrossSubjectTypesAndAllScope() {
        XCTAssertEqual(CollectionType.progressDisplayOrder, [.wish, .doing, .done, .onHold, .dropped])

        let allLabels = CollectionType.progressDisplayOrder.map { $0.displayLabel(for: nil) }
        XCTAssertEqual(allLabels, ["想看", "在看", "看过", "搁置", "抛弃"])

        let animeLabels = CollectionType.progressDisplayOrder.map { $0.displayLabel(for: .anime) }
        XCTAssertEqual(animeLabels, ["想看", "在看", "看过", "搁置", "抛弃"])

        let realLabels = CollectionType.progressDisplayOrder.map { $0.displayLabel(for: .real) }
        XCTAssertEqual(realLabels, ["想看", "在看", "看过", "搁置", "抛弃"])

        let bookLabels = CollectionType.progressDisplayOrder.map { $0.displayLabel(for: .book) }
        XCTAssertEqual(bookLabels, ["想读", "在读", "读过", "搁置", "抛弃"])

        let musicLabels = CollectionType.progressDisplayOrder.map { $0.displayLabel(for: .music) }
        XCTAssertEqual(musicLabels, ["想听", "在听", "听过", "搁置", "抛弃"])

        let gameLabels = CollectionType.progressDisplayOrder.map { $0.displayLabel(for: .game) }
        XCTAssertEqual(gameLabels, ["想玩", "在玩", "玩过", "搁置", "抛弃"])

        XCTAssertEqual(ProgressPresentation.wishStartActionLabel(for: .anime), "开始在看")
        XCTAssertEqual(ProgressPresentation.wishStartActionLabel(for: .book), "开始在读")
        XCTAssertEqual(ProgressPresentation.wishStartActionLabel(for: .music), "开始在听")
        XCTAssertEqual(ProgressPresentation.wishStartActionLabel(for: .game), "开始在玩")
    }

    func testSubjectScopeAndViewModeMetadata() {
        let menuScopes = ProgressSubjectScope.menuOrder
        XCTAssertEqual(menuScopes.map(\.title), ["全部", "动画", "书籍", "音乐", "游戏", "三次元"])
        XCTAssertEqual(
            menuScopes.map(\.symbolName),
            ["square.grid.2x2", "play.tv", "book", "music.note", "gamecontroller", "film"]
        )
        XCTAssertNil(ProgressSubjectScope(subjectType: nil).subjectType)
        XCTAssertNil(ProgressSubjectScope(subjectType: .unknown).subjectType)
        XCTAssertEqual(ProgressSubjectScope(subjectType: .book), .specific(.book))

        XCTAssertEqual(ProgressViewMode.list.title, "列表")
        XCTAssertEqual(ProgressViewMode.list.symbolName, "list.bullet")
        XCTAssertEqual(ProgressViewMode.grid.title, "三列网格")
        XCTAssertEqual(ProgressViewMode.grid.symbolName, "square.grid.2x2")
    }

    func testLayoutMetricsMatchDesignSystemContract() {
        XCTAssertEqual(ProgressLayoutMetrics.listCardCornerRadius, 16)
        XCTAssertEqual(ProgressLayoutMetrics.listCardPadding, 12)
        XCTAssertEqual(ProgressLayoutMetrics.listPosterSize, CGSize(width: 72, height: 102))
        XCTAssertEqual(ProgressLayoutMetrics.listPosterCornerRadius, 8)
        XCTAssertEqual(ProgressLayoutMetrics.listActionSlotSize, CGSize(width: 90, height: 28))

        XCTAssertEqual(ProgressLayoutMetrics.gridColumnCount, 3)
        XCTAssertEqual(ProgressLayoutMetrics.gridHorizontalSpacing, ChogumiSpacing.sm)
        XCTAssertEqual(ProgressLayoutMetrics.gridVerticalSpacing, ChogumiSpacing.lg)
        XCTAssertEqual(ProgressLayoutMetrics.posterAspectRatio, 0.71, accuracy: 0.0001)
        XCTAssertEqual(ProgressLayoutMetrics.gridPosterCornerRadius, ChogumiRadius.md)
        XCTAssertEqual(ProgressLayoutMetrics.gridActionSlotSize, CGSize(width: 42, height: 24))
    }

    func testSortAndDirectionLabelsMatchAndroidSemantics() {
        XCTAssertEqual(ProgressSort.recent.displayLabel(for: nil), "最近操作")
        XCTAssertEqual(ProgressSort.latestAired.displayLabel(for: .anime), "最近更新")
        XCTAssertEqual(ProgressSort.date.displayLabel(for: nil), "日期")
        XCTAssertEqual(ProgressSort.date.displayLabel(for: .anime), "放送日期")
        XCTAssertEqual(ProgressSort.date.displayLabel(for: .real), "放送日期")
        XCTAssertEqual(ProgressSort.date.displayLabel(for: .book), "发售日期")
        XCTAssertEqual(ProgressSort.date.displayLabel(for: .game), "发售日期")
        XCTAssertEqual(ProgressSort.date.displayLabel(for: .music), "发售日期")
        XCTAssertEqual(ProgressSort.title.displayLabel(for: nil), "名称")
        XCTAssertEqual(ProgressSort.publicRating.displayLabel(for: nil), "公共评分")
        XCTAssertEqual(ProgressSort.myRating.displayLabel(for: nil), "个人评分")

        XCTAssertEqual(ProgressSort.recent.directionLabels.defaultOrder, "新到旧")
        XCTAssertEqual(ProgressSort.recent.directionLabels.reversedOrder, "旧到新")
        XCTAssertEqual(ProgressSort.myRating.directionLabels.defaultOrder, "高到低")
        XCTAssertEqual(ProgressSort.myRating.directionLabels.reversedOrder, "低到高")
        XCTAssertEqual(ProgressSort.title.directionLabels.defaultOrder, "A 到 Z")
        XCTAssertEqual(ProgressSort.title.directionLabels.reversedOrder, "Z 到 A")

        let bookSorts = progressSortsFor(type: .book, publicRatings: false)
        XCTAssertFalse(bookSorts.contains(.latestAired))
        XCTAssertFalse(bookSorts.contains(.publicRating))
        XCTAssertEqual(
            ProgressOrder(sort: .latestAired, reversed: true).on(type: .book, publicRatings: false),
            ProgressOrder(sort: .recent, reversed: false)
        )
    }

    func testCardPresentationDerivesEyebrowGaugeAndTrailingSlotsAcrossStates() {
        let animeSubject = SubjectBo(
            id: 100,
            type: .anime,
            name: "Frieren",
            nameCn: "葬送的芙莉莲",
            date: "2023-09-29",
            eps: 28,
            infobox: [SubjectInfoboxBo(key: "动画制作", values: ["MADHOUSE"])]
        )
        let episodes: [EpisodeBo] = (1...6).map { index in
            EpisodeBo(
                id: 1000 + index,
                subjectId: 100,
                type: EpisodeType.normal,
                name: "Ep \(index)",
                nameCn: "",
                sort: Double(index),
                ep: Double(index),
                airdate: index <= 4 ? "2026-11-20" : "2026-12-02"
            )
        }
        let watchStates: [Int: EpisodeStatus] = [
            1001: .done,
            1002: .done,
            1003: .none,
            1004: .none,
            1005: .none,
            1006: .none,
        ]
        let doingCollection = UserCollectionBo(
            subjectId: 100,
            subjectType: .anime,
            type: .doing,
            rate: 9,
            epStatus: 2,
            subject: animeSubject
        )
        let pending = EpPendingVisual(count: 1, commitAtNanos: 500)

        let doingCard = ProgressPresentation.cardPresentation(
            for: doingCollection,
            episodes: episodes,
            watchStates: watchStates,
            loadFailed: false,
            pending: pending,
            today: fixedToday
        )
        XCTAssertEqual(doingCard.title, "葬送的芙莉莲")
        XCTAssertEqual(doingCard.ratingBadgeText, "★ 9")
        XCTAssertEqual(doingCard.gauge, .episodes(watched: 2, aired: 4, total: 6))
        XCTAssertEqual(doingCard.progressLabel, "看过 2 / 6 集")
        XCTAssertEqual(
            doingCard.trailingSlot,
            .actionPill(.next(episode: episodes[2], position: 3))
        )
        XCTAssertEqual(doingCard.pending, pending)

        // Wish state shows compact start button
        let wishCollection = UserCollectionBo(
            subjectId: 101,
            subjectType: .book,
            type: .wish,
            rate: 0,
            subject: SubjectBo(id: 101, type: .book, name: "Dungeon Meshi", nameCn: "迷宫饭", date: "2015-01-15", eps: 97, volumes: 14)
        )
        let wishCard = ProgressPresentation.cardPresentation(
            for: wishCollection,
            episodes: nil,
            watchStates: nil,
            loadFailed: false,
            pending: nil,
            today: fixedToday
        )
        XCTAssertEqual(wishCard.trailingSlot, .wishStartButton(title: "开始在读"))
        XCTAssertNil(wishCard.ratingBadgeText)

        // Done game state shows non-interactive status badge and omits episode gauge
        let doneGame = UserCollectionBo(
            subjectId: 102,
            subjectType: .game,
            type: .done,
            rate: 10,
            tags: ["CRPG", "神作"],
            subject: SubjectBo(id: 102, type: .game, name: "Baldur's Gate 3", nameCn: "博德之门 3", date: "2023-08-03")
        )
        let doneGameCard = ProgressPresentation.cardPresentation(
            for: doneGame,
            episodes: nil,
            watchStates: nil,
            loadFailed: false,
            pending: nil,
            today: fixedToday
        )
        XCTAssertEqual(doneGameCard.gauge, .none)
        XCTAssertNil(doneGameCard.progressLabel)
        XCTAssertEqual(doneGameCard.trailingSlot, .statusBadge(title: "玩过"))
        XCTAssertEqual(doneGameCard.ratingBadgeText, "★ 10")
    }

    func testAllSixEpisodeGaugeTiersAndBookDualProgress() {
        let tierTotals = [1, 3, 12, 24, 50, 1500]
        let expectedTiers: [EpisodeGaugeTier] = [
            .single,
            .short,
            .season,
            .doubleSeason,
            .yearly,
            .longRunning,
        ]
        for (total, expectedTier) in zip(tierTotals, expectedTiers) {
            XCTAssertEqual(EpisodeGaugeTier.resolve(total: total), expectedTier)
            let item = UserCollectionBo(
                subjectId: total,
                subjectType: .anime,
                type: .onHold,
                epStatus: min(2, total),
                subject: SubjectBo(id: total, type: .anime, name: "Work \(total)", nameCn: "", eps: total)
            )
            let card = ProgressPresentation.cardPresentation(
                for: item,
                episodes: nil,
                watchStates: nil,
                loadFailed: false,
                pending: nil,
                today: fixedToday
            )
            XCTAssertEqual(card.gauge, .episodes(watched: min(2, total), aired: min(2, total), total: total))
        }

        // Book dual chapter + volume gauge without thousands commas
        let dualBook = ProgressBookGaugeModel(epStatus: 1024, volStatus: 12, totalEps: 1200, totalVols: 15)
        XCTAssertEqual(dualBook.tracks.count, 2)
        XCTAssertEqual(dualBook.tracks[0].labelText, "话 1024 / 1200")
        XCTAssertEqual(dualBook.tracks[1].labelText, "卷 12 / 15")
        XCTAssertEqual(dualBook.accessibilitySummary, "已读 1024 / 1200 话，已读 12 / 15 卷")
    }

    func testGridCellPresentationAndDoneNeverGroupsByYear() {
        let ratedDone = UserCollectionBo(
            subjectId: 201,
            subjectType: .anime,
            type: .done,
            rate: 8,
            epStatus: 12,
            updatedAtMillis: 2_000,
            subject: SubjectBo(id: 201, type: .anime, name: "A", nameCn: "作品甲", date: "2021-04-01", eps: 12)
        )
        let unratedDone = UserCollectionBo(
            subjectId: 202,
            subjectType: .anime,
            type: .done,
            rate: 0,
            epStatus: 24,
            updatedAtMillis: 3_000,
            subject: SubjectBo(id: 202, type: .anime, name: "B", nameCn: "作品乙", date: "2024-10-01", eps: 24)
        )

        // Partition projection returns a single flat item array across multiple years even when .done
        let projection = ProgressPresentation.projectPartition(
            collections: [ratedDone, unratedDone],
            selectedSubjectType: nil,
            selectedCollectionType: .done,
            selectedTags: [],
            order: ProgressOrder(sort: .recent, reversed: false),
            publicRatings: true,
            today: fixedToday,
            latestWatchedAt: [:],
            episodesBySubject: [:],
            anchoredIds: nil
        )
        XCTAssertEqual(projection.displayedItems.map(\.subjectId), [202, 201])

        let ratedCell = ProgressPresentation.gridCellPresentation(
            for: ratedDone,
            selectedCollectionType: .done,
            episodes: nil,
            watchStates: nil,
            loadFailed: false,
            pending: nil,
            today: fixedToday
        )
        XCTAssertNil(ratedCell.slimBar)
        XCTAssertFalse(ratedCell.showsCompactActionPill)
        XCTAssertEqual(ratedCell.bottomLeading, ProgressGridBottomText(text: "★ 8", tone: .warningRating))

        let unratedCell = ProgressPresentation.gridCellPresentation(
            for: unratedDone,
            selectedCollectionType: .done,
            episodes: nil,
            watchStates: nil,
            loadFailed: false,
            pending: nil,
            today: fixedToday
        )
        XCTAssertNil(unratedCell.slimBar)
        XCTAssertEqual(unratedCell.bottomLeading, ProgressGridBottomText(text: "2024", tone: .secondaryNumeric))

        // Doing cell renders off-poster slim bar + episodeCountText + compact +1 pill
        let ep1 = EpisodeBo(id: 1, subjectId: 203, type: EpisodeType.normal, sort: 1, airdate: "2026-11-01")
        let ep2 = EpisodeBo(id: 2, subjectId: 203, type: EpisodeType.normal, sort: 2, airdate: "2026-11-08")
        let ep3 = EpisodeBo(id: 3, subjectId: 203, type: EpisodeType.normal, sort: 3, airdate: "2026-12-10")
        let doingAnime = UserCollectionBo(
            subjectId: 203,
            subjectType: .anime,
            type: .doing,
            epStatus: 1,
            subject: SubjectBo(id: 203, type: .anime, name: "C", nameCn: "作品丙", eps: 3)
        )
        let doingCell = ProgressPresentation.gridCellPresentation(
            for: doingAnime,
            selectedCollectionType: .doing,
            episodes: [ep1, ep2, ep3],
            watchStates: [1: .done, 2: .none, 3: .none],
            loadFailed: false,
            pending: nil,
            today: fixedToday
        )
        XCTAssertNotNil(doingCell.slimBar)
        XCTAssertEqual(doingCell.slimBar?.watchedFraction ?? 0, 1.0 / 3.0, accuracy: 0.001)
        XCTAssertEqual(doingCell.slimBar?.airedFraction ?? 0, 2.0 / 3.0, accuracy: 0.001)
        XCTAssertEqual(doingCell.bottomLeading, ProgressGridBottomText(text: "1 / 3", tone: .secondaryNumeric))
        XCTAssertTrue(doingCell.showsCompactActionPill)
        XCTAssertEqual(doingCell.epButtonState, .next(episode: ep2, position: 2))

        // Waiting cell in 3-column grid hides compact pill when idle, shows clock pill while pending commit drains
        let waitingCellIdle = ProgressPresentation.gridCellPresentation(
            for: doingAnime,
            selectedCollectionType: .doing,
            episodes: [ep1, ep2, ep3],
            watchStates: [1: .done, 2: .done, 3: .none],
            loadFailed: false,
            pending: nil,
            today: fixedToday
        )
        XCTAssertFalse(waitingCellIdle.showsCompactActionPill)
        XCTAssertEqual(waitingCellIdle.bottomLeading, ProgressGridBottomText(text: "2 / 3", tone: .secondaryNumeric))

        let waitingCellPending = ProgressPresentation.gridCellPresentation(
            for: doingAnime,
            selectedCollectionType: .doing,
            episodes: [ep1, ep2, ep3],
            watchStates: [1: .done, 2: .done, 3: .none],
            loadFailed: false,
            pending: EpPendingVisual(count: 1, commitAtNanos: 500),
            today: fixedToday
        )
        XCTAssertTrue(waitingCellPending.showsCompactActionPill)
    }

    func testPartitionTagFilteringSortingAndStableOrder() {
        let item1 = UserCollectionBo(
            subjectId: 1,
            subjectType: .anime,
            type: .doing,
            rate: 7,
            tags: ["科幻", "原创"],
            updatedAtMillis: 1_000,
            subject: SubjectBo(id: 1, type: .anime, name: "Alpha", nameCn: "", ratingScore: 8.2)
        )
        let item2 = UserCollectionBo(
            subjectId: 2,
            subjectType: .anime,
            type: .doing,
            rate: 9,
            tags: ["科幻"],
            updatedAtMillis: 2_000,
            subject: SubjectBo(id: 2, type: .anime, name: "Beta", nameCn: "", ratingScore: 7.5)
        )
        let item3 = UserCollectionBo(
            subjectId: 3,
            subjectType: .book,
            type: .doing,
            rate: 8,
            tags: ["奇幻"],
            updatedAtMillis: 3_000,
            subject: SubjectBo(id: 3, type: .book, name: "Gamma", nameCn: "", ratingScore: 9.0)
        )

        // Recent sort respects latestWatchedAt > collectionUpdatedAt
        let recentProjection = ProgressPresentation.projectPartition(
            collections: [item1, item2, item3],
            selectedSubjectType: nil,
            selectedCollectionType: .doing,
            selectedTags: [],
            order: ProgressOrder(sort: .recent, reversed: false),
            publicRatings: true,
            today: fixedToday,
            latestWatchedAt: [1: 5_000],
            episodesBySubject: [:],
            anchoredIds: nil
        )
        XCTAssertEqual(recentProjection.displayedItems.map(\.subjectId), [1, 3, 2])
        XCTAssertEqual(recentProjection.menuTagOptions.map(\.key), ["科幻", "奇幻", "原创"])
        XCTAssertEqual(recentProjection.menuTagOptions.first?.count, 2)

        // Tag filter + pinned tag ordering in menu
        let taggedProjection = ProgressPresentation.projectPartition(
            collections: [item1, item2, item3],
            selectedSubjectType: nil,
            selectedCollectionType: .doing,
            selectedTags: ["原创"],
            order: ProgressOrder(sort: .recent, reversed: false),
            publicRatings: true,
            today: fixedToday,
            latestWatchedAt: [:],
            episodesBySubject: [:],
            anchoredIds: nil
        )
        XCTAssertEqual(taggedProjection.displayedItems.map(\.subjectId), [1])
        XCTAssertEqual(taggedProjection.menuTagOptions.first?.key, "原创")
        // Menu tag options remain derived from the unfiltered partition so other tags stay selectable
        XCTAssertEqual(taggedProjection.menuTagOptions.count, 3)

        // Multi-domain incremental arrival while anchoredIds == nil merges in exact sortProgress order,
        // and once frozen, subsequent +1 watch timestamp updates stay in place without row jumping
        let firstDomainArrived = ProgressPresentation.projectPartition(
            collections: [item1],
            selectedSubjectType: nil,
            selectedCollectionType: .doing,
            selectedTags: [],
            order: ProgressOrder(sort: .recent, reversed: false),
            publicRatings: true,
            today: fixedToday,
            latestWatchedAt: [:],
            episodesBySubject: [:],
            anchoredIds: nil
        )
        XCTAssertEqual(firstDomainArrived.displayedItems.map(\.subjectId), [1])

        let secondDomainMergedUnanchored = ProgressPresentation.projectPartition(
            collections: [item1, item3],
            selectedSubjectType: nil,
            selectedCollectionType: .doing,
            selectedTags: [],
            order: ProgressOrder(sort: .recent, reversed: false),
            publicRatings: true,
            today: fixedToday,
            latestWatchedAt: [:],
            episodesBySubject: [:],
            anchoredIds: nil
        )
        XCTAssertEqual(secondDomainMergedUnanchored.displayedItems.map(\.subjectId), [3, 1])

        // Stable order keeps in-place position when item1 updates without explicit reorder
        let anchoredProjection = ProgressPresentation.projectPartition(
            collections: [item1, item2, item3],
            selectedSubjectType: nil,
            selectedCollectionType: .doing,
            selectedTags: [],
            order: ProgressOrder(sort: .recent, reversed: false),
            publicRatings: true,
            today: fixedToday,
            latestWatchedAt: [1: 9_000],
            episodesBySubject: [:],
            anchoredIds: [3, 2, 1]
        )
        XCTAssertEqual(anchoredProjection.displayedItems.map(\.subjectId), [3, 2, 1])

        // Active tag absent from current partition stays visible at top of menuTagOptions with count 0
        let unmatchedTagProjection = ProgressPresentation.projectPartition(
            collections: [item3],
            selectedSubjectType: .book,
            selectedCollectionType: .doing,
            selectedTags: ["百合"],
            order: ProgressOrder(sort: .recent, reversed: false),
            publicRatings: true,
            today: fixedToday,
            latestWatchedAt: [:],
            episodesBySubject: [:],
            anchoredIds: nil
        )
        XCTAssertTrue(unmatchedTagProjection.displayedItems.isEmpty)
        XCTAssertEqual(unmatchedTagProjection.menuTagOptions.first?.key, "百合")
        XCTAssertEqual(unmatchedTagProjection.menuTagOptions.first?.count, 0)
    }

    func testPartitionInlineSearchQueryFiltersAcrossTitleOriginalNameTagsAndComment() {
        let frieren = UserCollectionBo(
            subjectId: 11,
            subjectType: .anime,
            type: .doing,
            tags: ["奇幻", "公路片"],
            comment: "慢热神作",
            updatedAtMillis: 2_000,
            subject: SubjectBo(id: 11, type: .anime, name: "Sousou no Frieren", nameCn: "葬送的芙莉莲")
        )
        let meshi = UserCollectionBo(
            subjectId: 12,
            subjectType: .book,
            type: .doing,
            tags: ["美食"],
            comment: "迷宫生态设定一流",
            updatedAtMillis: 3_000,
            subject: SubjectBo(id: 12, type: .book, name: "Dungeon Meshi", nameCn: "迷宫饭")
        )

        let byCn = ProgressPresentation.projectPartition(
            collections: [frieren, meshi],
            selectedSubjectType: nil,
            selectedCollectionType: .doing,
            selectedTags: [],
            searchQuery: "芙莉莲",
            order: ProgressOrder(sort: .recent, reversed: false),
            publicRatings: true,
            today: fixedToday,
            latestWatchedAt: [:],
            episodesBySubject: [:],
            anchoredIds: nil
        )
        XCTAssertEqual(byCn.displayedItems.map(\.subjectId), [11])
        // matchingItems 仍保留完整未过滤分区以便同步状态与章节水合判断
        XCTAssertEqual(byCn.matchingItems.count, 2)

        let byOriginalAndComment = ProgressPresentation.projectPartition(
            collections: [frieren, meshi],
            selectedSubjectType: nil,
            selectedCollectionType: .doing,
            selectedTags: [],
            searchQuery: "dungeon 生态",
            order: ProgressOrder(sort: .recent, reversed: false),
            publicRatings: true,
            today: fixedToday,
            latestWatchedAt: [:],
            episodesBySubject: [:],
            anchoredIds: nil
        )
        XCTAssertEqual(byOriginalAndComment.displayedItems.map(\.subjectId), [12])

        let noMatch = ProgressPresentation.projectPartition(
            collections: [frieren, meshi],
            selectedSubjectType: nil,
            selectedCollectionType: .doing,
            selectedTags: [],
            searchQuery: "不存在的作品",
            order: ProgressOrder(sort: .recent, reversed: false),
            publicRatings: true,
            today: fixedToday,
            latestWatchedAt: [:],
            episodesBySubject: [:],
            anchoredIds: nil
        )
        XCTAssertTrue(noMatch.displayedItems.isEmpty)
        XCTAssertEqual(noMatch.matchingItems.count, 2)
    }

    func testEmptyStateCopyBranchesOnInlineSearchAndActiveTagFilter() {
        let searchEmpty = ProgressPresentation.emptyStateCopy(
            subjectType: .anime,
            collectionType: .doing,
            viewMode: .list,
            activeTags: ["百合"],
            searchQuery: "  芙莉莲 "
        )
        XCTAssertEqual(searchEmpty.title, "未找到匹配的收藏")
        XCTAssertEqual(searchEmpty.primaryActionTitle, "清空搜索词")
        XCTAssertTrue(searchEmpty.message.contains("芙莉莲"))

        let filteredEmpty = ProgressPresentation.emptyStateCopy(
            subjectType: .anime,
            collectionType: .doing,
            viewMode: .list,
            activeTags: ["百合"]
        )
        XCTAssertEqual(filteredEmpty.primaryActionTitle, "清除标签筛选")
        XCTAssertEqual(filteredEmpty.metadataParts, ["百合"])
        XCTAssertEqual(filteredEmpty.wireframeStyle, .list)

        let bookEmpty = ProgressPresentation.emptyStateCopy(
            subjectType: .book,
            collectionType: .wish,
            viewMode: .grid,
            activeTags: []
        )
        XCTAssertEqual(bookEmpty.title, "暂无想读的书籍")
        XCTAssertEqual(bookEmpty.primaryActionTitle, "搜索作品")
        XCTAssertEqual(bookEmpty.wireframeStyle, .grid)
    }

    func testEpisodeLoadingAndFailedFallbacksKeepLayoutDeterministic() {
        let doingAnime = UserCollectionBo(
            subjectId: 301,
            subjectType: .anime,
            type: .doing,
            epStatus: 4,
            subject: SubjectBo(id: 301, type: .anime, name: "Show", nameCn: "连载动画", date: "2025", eps: 12)
        )

        // Loading before episodes & watchStates arrive
        let loadingCard = ProgressPresentation.cardPresentation(
            for: doingAnime,
            episodes: nil,
            watchStates: nil,
            loadFailed: false,
            pending: nil,
            today: fixedToday
        )
        XCTAssertEqual(loadingCard.gauge, .loading)
        XCTAssertNil(loadingCard.progressLabel)
        XCTAssertEqual(loadingCard.trailingSlot, .actionPill(.loading))

        let loadingGrid = ProgressPresentation.gridCellPresentation(
            for: doingAnime,
            selectedCollectionType: .doing,
            episodes: nil,
            watchStates: nil,
            loadFailed: false,
            pending: nil,
            today: fixedToday
        )
        XCTAssertEqual(loadingGrid.slimBar, ProgressSlimBarModel(watchedFraction: 0, airedFraction: 0, isLoading: true))
        XCTAssertTrue(loadingGrid.isCountLoading)
        XCTAssertEqual(loadingGrid.epButtonState, .loading)

        // Failed episode load falls back to collection record count and .empty button state
        let failedCard = ProgressPresentation.cardPresentation(
            for: doingAnime,
            episodes: nil,
            watchStates: nil,
            loadFailed: true,
            pending: nil,
            today: fixedToday
        )
        XCTAssertEqual(failedCard.gauge, .episodes(watched: 4, aired: 4, total: 12))
        XCTAssertEqual(failedCard.progressLabel, "看过 4 / 12 集")
        XCTAssertEqual(failedCard.trailingSlot, .actionPill(.empty))
    }

    func testReleasedDramaWithBlankEpisodeAirdatesDerivesAmberBacklogWhileKeepingOngoingConservative() {
        let darkSubject = SubjectBo(
            id: 234_191,
            type: .real,
            name: "Dark",
            nameCn: "闇 第一季",
            date: "2017-12-01",
            eps: 10
        )
        let blankEpisodes: [EpisodeBo] = (1...10).map { index in
            EpisodeBo(
                id: 23_400 + index,
                subjectId: 234_191,
                type: EpisodeType.normal,
                name: "Episode \(index)",
                nameCn: "",
                sort: Double(index),
                ep: Double(index),
                airdate: ""
            )
        }
        var watchStates: [Int: EpisodeStatus] = [:]
        for index in 1...8 {
            watchStates[23_400 + index] = .done
        }
        let collection = UserCollectionBo(
            subjectId: 234_191,
            subjectType: .real,
            type: .doing,
            epStatus: 8,
            subject: darkSubject
        )

        let card = ProgressPresentation.cardPresentation(
            for: collection,
            episodes: blankEpisodes,
            watchStates: watchStates,
            loadFailed: false,
            pending: nil,
            today: fixedToday
        )
        XCTAssertEqual(card.gauge, .episodes(watched: 8, aired: 10, total: 10))
        XCTAssertEqual(card.trailingSlot, .actionPill(.next(episode: blankEpisodes[8], position: 9)))

        let gridCell = ProgressPresentation.gridCellPresentation(
            for: collection,
            selectedCollectionType: .doing,
            episodes: blankEpisodes,
            watchStates: watchStates,
            loadFailed: false,
            pending: nil,
            today: fixedToday
        )
        XCTAssertEqual(gridCell.slimBar?.watchedFraction ?? 0, 0.8, accuracy: 0.001)
        XCTAssertEqual(gridCell.slimBar?.airedFraction ?? 0, 1.0, accuracy: 0.001)

        // 今日页：无单集播出日的旧剧集不得挤占顶部「待看」8 槽，但「继续」行内的进度尺须显示全部 10 集已播。
        let todayCandidates = prepareTodaySectionCandidates(
            items: [HomeProgressItemBo(subject: darkSubject, eps: blankEpisodes, updatedAtMillis: 1_000)],
            collections: [collection],
            watchStates: [234_191: watchStates],
            today: fixedToday
        )
        XCTAssertTrue(todayCandidates.toWatch.isEmpty)
        XCTAssertEqual(todayCandidates.continueItems.first?.card.watchedCount, 8)
        XCTAssertEqual(todayCandidates.continueItems.first?.card.airedCount, 10)
        XCTAssertEqual(todayCandidates.continueItems.first?.card.totalCount, 10)

        // 连载中周播新番：仅前 4 集录入播出日、第 5..12 集留空时，尾部空白集须保持未播灰色（aired == 4）。
        let ongoingSubject = SubjectBo(
            id: 400_001,
            type: .anime,
            name: "Weekly",
            nameCn: "周播新番",
            date: "2026-11-04",
            eps: 12
        )
        let ongoingEpisodes: [EpisodeBo] = (1...12).map { index in
            let airdate: String = switch index {
            case 1: "2026-11-04"
            case 2: "2026-11-11"
            case 3: "2026-11-18"
            case 4: "2026-11-25"
            default: ""
            }
            return EpisodeBo(
                id: 40_000 + index,
                subjectId: 400_001,
                type: EpisodeType.normal,
                sort: Double(index),
                ep: Double(index),
                airdate: airdate
            )
        }
        let ongoingWatchStates: [Int: EpisodeStatus] = [
            40_001: .done,
            40_002: .done,
            40_003: .done,
        ]
        let ongoingCollection = UserCollectionBo(
            subjectId: 400_001,
            subjectType: .anime,
            type: .doing,
            epStatus: 3,
            subject: ongoingSubject
        )
        let ongoingCard = ProgressPresentation.cardPresentation(
            for: ongoingCollection,
            episodes: ongoingEpisodes,
            watchStates: ongoingWatchStates,
            loadFailed: false,
            pending: nil,
            today: fixedToday
        )
        XCTAssertEqual(ongoingCard.gauge, .episodes(watched: 3, aired: 4, total: 12))
    }

    func testContinuityItemIdSequenceAcrossPlusOneCompletionSearchAndSortReflow() {
        let alpha = UserCollectionBo(
            subjectId: 101,
            subjectType: .anime,
            type: .doing,
            rate: 7,
            tags: ["科幻"],
            epStatus: 4,
            updatedAtMillis: 1_000,
            subject: SubjectBo(id: 101, type: .anime, name: "Alpha", nameCn: "作品甲", ratingScore: 8.1, eps: 12)
        )
        let beta = UserCollectionBo(
            subjectId: 102,
            subjectType: .anime,
            type: .doing,
            rate: 9,
            tags: ["奇幻"],
            epStatus: 11,
            updatedAtMillis: 2_000,
            subject: SubjectBo(id: 102, type: .anime, name: "Beta", nameCn: "作品乙", ratingScore: 8.9, eps: 12)
        )
        let gamma = UserCollectionBo(
            subjectId: 103,
            subjectType: .book,
            type: .doing,
            rate: 8,
            tags: ["奇幻"],
            epStatus: 5,
            updatedAtMillis: 3_000,
            subject: SubjectBo(id: 103, type: .book, name: "Gamma", nameCn: "作品丙", ratingScore: 8.5, eps: 20)
        )
        let collections = [alpha, beta, gamma]

        // 1. 初始按最近操作排序并锁定锚点：[103, 102, 101]
        let initial = ProgressPresentation.projectPartition(
            collections: collections,
            selectedSubjectType: nil,
            selectedCollectionType: .doing,
            selectedTags: [],
            order: ProgressOrder(sort: .recent, reversed: false),
            publicRatings: true,
            today: fixedToday,
            latestWatchedAt: [:],
            episodesBySubject: [:],
            anchoredIds: nil
        )
        let lockedAnchor = initial.displayedItems.map(\.subjectId)
        XCTAssertEqual(lockedAnchor, [103, 102, 101])

        // 2. 原位 +1 打卡推进作品甲观看时间：itemIds 保持完全不变，不触发多余重排动画
        let afterPlusOne = ProgressPresentation.projectPartition(
            collections: collections,
            selectedSubjectType: nil,
            selectedCollectionType: .doing,
            selectedTags: [],
            order: ProgressOrder(sort: .recent, reversed: false),
            publicRatings: true,
            today: fixedToday,
            latestWatchedAt: [101: 99_000],
            episodesBySubject: [:],
            anchoredIds: lockedAnchor
        )
        XCTAssertEqual(afterPlusOne.displayedItems.map(\.subjectId), [103, 102, 101])

        // 3. 作品乙标为看过移出当前在看分区：保留锚点下剩余邻项维持 [103, 101] 次序平滑收拢补位
        let betaFinished = UserCollectionBo(
            subjectId: 102,
            subjectType: .anime,
            type: .done,
            rate: 9,
            tags: ["奇幻"],
            epStatus: 12,
            updatedAtMillis: 100_000,
            subject: beta.subject
        )
        let afterCompletionRemoval = ProgressPresentation.projectPartition(
            collections: [alpha, betaFinished, gamma],
            selectedSubjectType: nil,
            selectedCollectionType: .doing,
            selectedTags: [],
            order: ProgressOrder(sort: .recent, reversed: false),
            publicRatings: true,
            today: fixedToday,
            latestWatchedAt: [101: 99_000],
            episodesBySubject: [:],
            anchoredIds: lockedAnchor
        )
        XCTAssertEqual(afterCompletionRemoval.displayedItems.map(\.subjectId), [103, 101])

        // 4. 显式切换个人评分排序（解除锚点）：重排为 [102, 103, 101] 驱动活跃槽 tapPlace 顺滑重排
        let resortedByMyRating = ProgressPresentation.projectPartition(
            collections: collections,
            selectedSubjectType: nil,
            selectedCollectionType: .doing,
            selectedTags: [],
            order: ProgressOrder(sort: .myRating, reversed: false),
            publicRatings: true,
            today: fixedToday,
            latestWatchedAt: [101: 99_000],
            episodesBySubject: [:],
            anchoredIds: nil
        )
        XCTAssertEqual(resortedByMyRating.displayedItems.map(\.subjectId), [102, 103, 101])

        // 5. 行内搜索实时过滤并清空恢复：收窄至匹配项再按最新排序恢复完整序列
        let inlineFiltered = ProgressPresentation.projectPartition(
            collections: collections,
            selectedSubjectType: nil,
            selectedCollectionType: .doing,
            selectedTags: [],
            searchQuery: "作品乙",
            order: ProgressOrder(sort: .recent, reversed: false),
            publicRatings: true,
            today: fixedToday,
            latestWatchedAt: [101: 99_000],
            episodesBySubject: [:],
            anchoredIds: nil
        )
        XCTAssertEqual(inlineFiltered.displayedItems.map(\.subjectId), [102])

        let inlineCleared = ProgressPresentation.projectPartition(
            collections: collections,
            selectedSubjectType: nil,
            selectedCollectionType: .doing,
            selectedTags: [],
            searchQuery: "",
            order: ProgressOrder(sort: .recent, reversed: false),
            publicRatings: true,
            today: fixedToday,
            latestWatchedAt: [101: 99_000],
            episodesBySubject: [:],
            anchoredIds: nil
        )
        XCTAssertEqual(inlineCleared.displayedItems.map(\.subjectId), [101, 103, 102])
    }

    func testInitialScopeTrackerSyncsSettingsChangeBeforeFirstOpenAndPreservesPresetOrVisitedScope() {
        // 1. 预创建 4 个标签（如启动停留在「今日」），用户在首次进入「进度」前去设置把默认分类从 `.anime` 改为 `.book` 或 `nil`（「全部作品」）
        var eagerTracker = ProgressInitialScopeTracker()
        XCTAssertFalse(eagerTracker.hasOpenedOnce)
        XCTAssertEqual(ProgressInitialScopeTracker.resolvedDefaultSubjectType(.anime), .anime)
        XCTAssertNil(ProgressInitialScopeTracker.resolvedDefaultSubjectType(nil))
        XCTAssertNil(ProgressInitialScopeTracker.resolvedDefaultSubjectType(.unknown))

        // 首次真正进入「进度」标签时，同步最新设置值 `.book` 并标记已打开
        XCTAssertEqual(
            eagerTracker.resolveFirstOpen(currentSelection: .anime, preferredDefault: .book),
            .applyPreferred(.book)
        )
        XCTAssertTrue(eagerTracker.hasOpenedOnce)

        // 已经访问过「进度」标签后，用户在设置里再改成 `nil` 或 `.game`，已打开页面保持不动（对齐安卓语义）
        XCTAssertEqual(
            eagerTracker.resolveFirstOpen(currentSelection: .book, preferredDefault: nil),
            .keepCurrent
        )
        XCTAssertEqual(
            eagerTracker.resolveFirstOpen(currentSelection: .book, preferredDefault: .game),
            .keepCurrent
        )

        // 2. 首次进入前用户在设置里显式改为「全部作品」（`nil`），首次进入必须同步为 `nil`
        var allWorksTracker = ProgressInitialScopeTracker()
        XCTAssertEqual(
            allWorksTracker.resolveFirstOpen(currentSelection: .anime, preferredDefault: nil),
            .applyPreferred(nil)
        )
        XCTAssertTrue(allWorksTracker.hasOpenedOnce)

        // 3. 首次进入前若外部显式路由（`applyLaunchPreset`）已指定分类（如从「今日」打开全部或指定类型），首次观察不得被默认偏好覆盖
        var presetTracker = ProgressInitialScopeTracker()
        presetTracker.markExplicitScopeApplied()
        XCTAssertTrue(presetTracker.hasOpenedOnce)
        XCTAssertEqual(
            presetTracker.resolveFirstOpen(currentSelection: nil, preferredDefault: .anime),
            .keepCurrent
        )
    }

    func testCardPresentationCommentExcerptGatedByShowListCommentsAndNormalizesNewlines() {
        let subject = SubjectBo(
            id: 400602,
            type: .anime,
            name: "Sousou no Frieren",
            nameCn: "葬送的芙莉莲",
            date: "2023-09-29",
            eps: 28
        )
        let commented = UserCollectionBo(
            subjectId: 400602,
            subjectType: .anime,
            type: .doing,
            rate: 9,
            epStatus: 18,
            comment: "  一级魔法使测验篇\n作画张力拉满  ",
            subject: subject
        )

        let shownCard = ProgressPresentation.cardPresentation(
            for: commented,
            episodes: nil,
            watchStates: nil,
            loadFailed: false,
            pending: nil,
            today: fixedToday,
            showListComments: true
        )
        XCTAssertEqual(shownCard.commentExcerpt, "一级魔法使测验篇 作画张力拉满")

        let hiddenCard = ProgressPresentation.cardPresentation(
            for: commented,
            episodes: nil,
            watchStates: nil,
            loadFailed: false,
            pending: nil,
            today: fixedToday,
            showListComments: false
        )
        XCTAssertNil(hiddenCard.commentExcerpt)
        XCTAssertEqual(shownCard.withListCommentsVisible(false), hiddenCard)
        XCTAssertEqual(shownCard.withListCommentsVisible(true), shownCard)

        let blankComment = UserCollectionBo(
            subjectId: 400602,
            subjectType: .anime,
            type: .doing,
            rate: 9,
            epStatus: 18,
            comment: "  \n  ",
            subject: subject
        )
        let blankCard = ProgressPresentation.cardPresentation(
            for: blankComment,
            episodes: nil,
            watchStates: nil,
            loadFailed: false,
            pending: nil,
            today: fixedToday,
            showListComments: true
        )
        XCTAssertNil(blankCard.commentExcerpt)
    }
}
