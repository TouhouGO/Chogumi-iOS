import ChogumiModel
@testable import ChogumiUI
import XCTest

final class TodaySectionTests: XCTestCase {
    private let today = BangumiSite.CalendarDay(year: 2026, month: 11, day: 25, isoWeekday: 3)

    private func makeSubject(
        id: Int,
        type: SubjectType = .anime,
        name: String,
        eps: Int? = 12,
        volumes: Int? = nil
    ) -> SubjectBo {
        SubjectBo(
            id: id,
            type: type,
            name: name,
            nameCn: name,
            eps: eps,
            volumes: volumes
        )
    }

    private func makeCollection(
        subject: SubjectBo,
        type: CollectionType = .doing,
        epStatus: Int = 0,
        volStatus: Int = 0,
        updatedAtMillis: Int64 = 1_764_000_000_000
    ) -> UserCollectionBo {
        UserCollectionBo(
            subjectId: subject.id,
            subjectType: subject.type,
            type: type,
            epStatus: epStatus,
            volStatus: volStatus,
            updatedAtMillis: updatedAtMillis,
            subject: subject
        )
    }

    private func makeEpisode(
        id: Int,
        subjectId: Int,
        sort: Double,
        airdate: String
    ) -> EpisodeBo {
        EpisodeBo(
            id: id,
            subjectId: subjectId,
            type: EpisodeType.normal,
            name: "EP \(Int(sort))",
            nameCn: "",
            sort: sort,
            ep: sort,
            airdate: airdate
        )
    }

    // MARK: - 待看阶段机与原位打卡防跳位

    func testToWatchProvisionalAllowsNetworkReorderThenFrozenKeepsCardsInPlaceOnTap() {
        let dayMillis = today.startOfDayMillis
        let showA = makeSubject(id: 101, name: "芙莉莲 第二季")
        let showB = makeSubject(id: 102, name: "迷宫饭 第二季")
        let showC = makeSubject(id: 103, name: "败犬女主")

        let epsA = [
            makeEpisode(id: 1011, subjectId: 101, sort: 1, airdate: "2026-11-18"),
            makeEpisode(id: 1012, subjectId: 101, sort: 2, airdate: "2026-11-24"),
        ]
        let epsB = [
            makeEpisode(id: 1021, subjectId: 102, sort: 1, airdate: "2026-11-18"),
            makeEpisode(id: 1022, subjectId: 102, sort: 2, airdate: "2026-11-23"),
            makeEpisode(id: 1023, subjectId: 102, sort: 3, airdate: "2026-11-25"),
        ]
        let epsC = [
            makeEpisode(id: 1031, subjectId: 103, sort: 1, airdate: "2026-11-20"),
            makeEpisode(id: 1032, subjectId: 103, sort: 2, airdate: "2026-11-21"),
        ]

        let items = [
            HomeProgressItemBo(subject: showA, eps: epsA, updatedAtMillis: dayMillis - 86_400_000 * 3),
            HomeProgressItemBo(subject: showB, eps: epsB, updatedAtMillis: dayMillis - 86_400_000 * 4),
            HomeProgressItemBo(subject: showC, eps: epsC, updatedAtMillis: dayMillis - 86_400_000 * 5),
        ]
        let collections = [
            makeCollection(subject: showA, epStatus: 1),
            makeCollection(subject: showB, epStatus: 1),
            makeCollection(subject: showC, epStatus: 1),
        ]
        var watchStates: [Int: [Int: EpisodeStatus]] = [
            101: [1011: .done],
            102: [1021: .done],
            103: [1031: .done],
        ]

        var tracker = TodayOrderTracker()
        let gen = tracker.beginLoad()
        XCTAssertEqual(tracker.phase, .waiting)
        XCTAssertNil(tracker.activeFrozenOrder)

        // 1. 缓存先到（provisional）：showB 今日刚播第 3 集排最前，但不冻结顺序
        XCTAssertTrue(tracker.receiveProgress(generation: gen, fromCache: true))
        XCTAssertEqual(tracker.phase, .provisional)
        XCTAssertNil(tracker.activeFrozenOrder)

        let cacheCandidates = prepareTodaySectionCandidates(
            items: items,
            collections: collections,
            watchStates: watchStates,
            today: today,
            latestWatchedAt: [101: dayMillis - 10_000]
        )
        let cacheSections = resolveTodaySections(
            candidates: cacheCandidates,
            continueFilter: nil,
            previousToWatchOrder: tracker.activeFrozenOrder,
            toWatchLimit: 2
        )
        tracker.recordResolvedOrder(cacheSections.toWatchOrder)
        XCTAssertEqual(cacheSections.toWatch.map(\.id), [102, 101])
        XCTAssertNil(tracker.frozenOrder)

        // 2. 网络结果到达（frozen）：服务端发现 103 刚刚在另一端看过，103 升至首位并冻结全量顺序 [103, 102, 101]
        XCTAssertTrue(tracker.receiveProgress(generation: gen, fromCache: false))
        XCTAssertEqual(tracker.phase, .frozen)

        let networkCandidates = prepareTodaySectionCandidates(
            items: items,
            collections: collections,
            watchStates: watchStates,
            today: today,
            latestWatchedAt: [103: dayMillis + 50_000]
        )
        let networkSections = resolveTodaySections(
            candidates: networkCandidates,
            continueFilter: nil,
            previousToWatchOrder: tracker.activeFrozenOrder,
            toWatchLimit: 2
        )
        tracker.recordResolvedOrder(networkSections.toWatchOrder)
        XCTAssertEqual(networkSections.toWatch.map(\.id), [103, 102])
        XCTAssertEqual(tracker.frozenOrder, [103, 102, 101])
        // 超出 toWatchLimit(2) 且无未来连载的 101（最后一集 11-24 已播完）自动回落至「继续」
        XCTAssertEqual(networkSections.continueItems.map(\.id), [101])

        // 3. 用户点击第 2 张卡（102）的「+ 第 2 集」：102 仍剩第 3 集未看，最新观看时刻超越 103，
        //    但因顺序已冻结，102 严守原位（下标 1）原位递增为「+ 第 3 集」，不跳到首位！
        watchStates[102] = [1021: .done, 1022: .done]
        let afterFirstTapCandidates = prepareTodaySectionCandidates(
            items: items,
            collections: collections,
            watchStates: watchStates,
            today: today,
            latestWatchedAt: [103: dayMillis + 50_000, 102: dayMillis + 90_000]
        )
        let afterFirstTapSections = resolveTodaySections(
            candidates: afterFirstTapCandidates,
            continueFilter: nil,
            previousToWatchOrder: tracker.activeFrozenOrder,
            toWatchLimit: 2
        )
        tracker.recordResolvedOrder(afterFirstTapSections.toWatchOrder)
        XCTAssertEqual(afterFirstTapSections.toWatch.map(\.id), [103, 102])
        XCTAssertEqual(afterFirstTapSections.toWatch[1].airedUnwatchedCount, 1)
        if case .next(_, let pos) = afterFirstTapSections.toWatch[1].card.epButtonState {
            XCTAssertEqual(pos, 3)
        } else {
            XCTFail("Expected .next position 3")
        }

        // 4. 用户再点一次把 102 追平（airedUnwatchedCount == 0）：102 离开待看，全量冻结序里的第 3 名 101 顺位补入
        watchStates[102] = [1021: .done, 1022: .done, 1023: .done]
        let afterCatchUpCandidates = prepareTodaySectionCandidates(
            items: items,
            collections: collections,
            watchStates: watchStates,
            today: today,
            latestWatchedAt: [103: dayMillis + 50_000, 102: dayMillis + 120_000]
        )
        let afterCatchUpSections = resolveTodaySections(
            candidates: afterCatchUpCandidates,
            continueFilter: nil,
            previousToWatchOrder: tracker.activeFrozenOrder,
            toWatchLimit: 2
        )
        tracker.recordResolvedOrder(afterCatchUpSections.toWatchOrder)
        XCTAssertEqual(afterCatchUpSections.toWatch.map(\.id), [103, 101])
        XCTAssertEqual(tracker.frozenOrder, [103, 101])
    }

    // MARK: - 追更时间表按天分组、时刻排序与角标文案

    func testScheduleDayGroupingBroadcastTimeOrderingAndBadgeFormatting() {
        // 2026-11-25 周三 23:00 北京时间（UTC+8） -> R/2026-11-18T15:00:00Z/P7D
        let wed2300Start = weeklyBroadcastStart(of: "R/2026-11-18T15:00:00Z/P7D")!
        // 2026-11-25 周三深夜 24:26（即周四 00:26 北京时间，UTC+4 仍归属周三放送日） -> R/2026-11-18T16:26:00Z/P7D
        let wed2426Start = weeklyBroadcastStart(of: "R/2026-11-18T16:26:00Z/P7D")!
        // 2026-11-27 周五 22:00 北京时间 -> R/2026-11-20T14:00:00Z/P7D
        let fri2200Start = weeklyBroadcastStart(of: "R/2026-11-20T14:00:00Z/P7D")!

        let lateNightAnime = makeSubject(id: 201, name: "胆大党 第二季", eps: 12)
        let primeTimeAnime = makeSubject(id: 202, name: "芙莉莲 第二季", eps: 28)
        let untimedTodayAnime = makeSubject(id: 203, name: "神秘新作", eps: 12)
        let longRunningFriday = makeSubject(id: 204, name: "超长连载作品", eps: 1500)

        let items = [
            HomeProgressItemBo(
                subject: lateNightAnime,
                eps: [makeEpisode(id: 2011, subjectId: 201, sort: 9, airdate: "2026-11-25")],
                updatedAtMillis: 1_000
            ),
            HomeProgressItemBo(
                subject: primeTimeAnime,
                eps: [
                    makeEpisode(id: 2021, subjectId: 202, sort: 13, airdate: "2026-11-18"),
                    makeEpisode(id: 2022, subjectId: 202, sort: 14, airdate: "2026-11-25"),
                ],
                updatedAtMillis: 2_000
            ),
            HomeProgressItemBo(
                subject: untimedTodayAnime,
                eps: [makeEpisode(id: 2031, subjectId: 203, sort: 1, airdate: "2026-11-25")],
                updatedAtMillis: 3_000
            ),
            HomeProgressItemBo(
                subject: longRunningFriday,
                eps: [makeEpisode(id: 2041, subjectId: 204, sort: 1126, airdate: "2026-11-27")],
                updatedAtMillis: 4_000
            ),
        ]
        let collections = [
            makeCollection(subject: lateNightAnime),
            makeCollection(subject: primeTimeAnime),
            makeCollection(subject: untimedTodayAnime),
            makeCollection(subject: longRunningFriday),
        ]
        // 201 已看今日第 9 集（scheduleOnly）；202 欠第 13 与第 14 共 2 集未看
        let watchStates: [Int: [Int: EpisodeStatus]] = [
            201: [2011: .done],
            203: [2031: .done],
        ]

        let candidates = prepareTodaySectionCandidates(
            items: items,
            collections: collections,
            watchStates: watchStates,
            today: today,
            broadcastStarts: [
                201: wed2426Start,
                202: wed2300Start,
                204: fri2200Start,
            ]
        )

        XCTAssertEqual(candidates.scheduleGroups.count, 2)

        // 第一列：今天（23:00 -> 24:26 -> 无时刻排末尾）
        let todayGroup = candidates.scheduleGroups[0]
        XCTAssertTrue(todayGroup.isToday)
        XCTAssertEqual(todayGroup.dayWord, "今天")
        XCTAssertEqual(todayGroup.dateText, "11 月 25 日 周三")
        XCTAssertEqual(todayGroup.items.map(\.id), [202, 201, 203])

        XCTAssertEqual(todayGroup.items[0].timeBadgeText, "23:00")
        XCTAssertEqual(todayGroup.items[0].unwatchedBadgeText, "2")
        XCTAssertEqual(todayGroup.items[0].episodeBadgeText, "第 14 集")

        XCTAssertEqual(todayGroup.items[1].timeBadgeText, "24:26")
        XCTAssertNil(todayGroup.items[1].unwatchedBadgeText)
        XCTAssertEqual(todayGroup.items[1].episodeBadgeText, "第 9 集")

        XCTAssertNil(todayGroup.items[2].timeBadgeText)

        // 第二列：2 天后（超千集编号不含千分位逗号）
        let fridayGroup = candidates.scheduleGroups[1]
        XCTAssertFalse(fridayGroup.isToday)
        XCTAssertEqual(fridayGroup.daysUntil, 2)
        XCTAssertEqual(fridayGroup.dayWord, "2 天后")
        XCTAssertEqual(fridayGroup.dateText, "11 月 27 日 周五")
        XCTAssertEqual(fridayGroup.items.count, 1)
        XCTAssertEqual(fridayGroup.items[0].timeBadgeText, "22:00")
        XCTAssertEqual(fridayGroup.items[0].episodeBadgeText, "第 1126 集")
        XCTAssertEqual(fridayGroup.items[0].compactEpisodeBadgeText, "1126")
    }

    // MARK: - 继续区块去重、分类渐进披露、5 条上限与全覆盖收合

    func testContinueExcludesDisplayedAboveSupportsFilterFallbackCapAndCollapse() {
        let dayMillis = today.startOfDayMillis
        // 顶部待看作品（今天刚播未看）
        let topAnime = makeSubject(id: 300, type: .anime, name: "顶部待看动画", eps: 12)
        let topEps = [makeEpisode(id: 3001, subjectId: 300, sort: 1, airdate: "2026-11-25")]

        // 4 部老番（超过 10 天冷却期离开待看，且已完结不在时间表 -> 进入继续）
        let oldAnimes = (1...4).map { idx in
            makeSubject(id: 300 + idx, type: .anime, name: "补番动画 \(idx)", eps: 12)
        }
        // 2 本在读漫画（书籍归入继续）
        let books = (1...2).map { idx in
            makeSubject(id: 310 + idx, type: .book, name: "在读漫画 \(idx)", eps: 50, volumes: 8)
        }
        // 1 款在玩游戏（无进度类型归入「也在进行」，绝不混入「继续」）
        let game = makeSubject(id: 399, type: .game, name: "王国之泪", eps: nil)

        var homeItems: [HomeProgressItemBo] = [
            HomeProgressItemBo(subject: topAnime, eps: topEps, updatedAtMillis: dayMillis)
        ]
        var collections: [UserCollectionBo] = [
            makeCollection(subject: topAnime, updatedAtMillis: dayMillis),
            makeCollection(subject: game, updatedAtMillis: dayMillis),
        ]

        for (idx, anime) in oldAnimes.enumerated() {
            let eps = [makeEpisode(id: 3100 + idx, subjectId: anime.id, sort: 1, airdate: "2024-04-01")]
            let updatedAt = Int64(10_000 + idx * 1_000)
            homeItems.append(HomeProgressItemBo(subject: anime, eps: eps, updatedAtMillis: updatedAt))
            collections.append(makeCollection(subject: anime, updatedAtMillis: updatedAt))
        }
        for (idx, book) in books.enumerated() {
            let updatedAt = Int64(20_000 + idx * 1_000)
            homeItems.append(HomeProgressItemBo(subject: book, eps: [], updatedAtMillis: updatedAt))
            collections.append(makeCollection(subject: book, epStatus: 12, volStatus: 2, updatedAtMillis: updatedAt))
        }

        let candidates = prepareTodaySectionCandidates(
            items: homeItems,
            collections: collections,
            watchStates: [:],
            today: today
        )

        // 全部筛选：顶部 300 被扣除，剩余 6 部按 updatedAtMillis 倒序截断至 5 条，出现 [.anime, .book] 两个分类芯片
        let allSections = resolveTodaySections(candidates: candidates, continueFilter: nil)
        XCTAssertEqual(allSections.toWatch.map(\.id), [300])
        XCTAssertEqual(allSections.continueChips, [.anime, .book])
        XCTAssertNil(allSections.continueFilter)
        XCTAssertEqual(allSections.continueItems.map(\.id), [312, 311, 304, 303, 302])
        XCTAssertFalse(allSections.continueCollapsed)
        XCTAssertEqual(allSections.doingItems.map(\.subjectId), [399])

        // 按书籍筛选：只展示 2 本书
        let bookFiltered = resolveTodaySections(candidates: candidates, continueFilter: .book)
        XCTAssertEqual(bookFiltered.continueFilter, .book)
        XCTAssertEqual(bookFiltered.continueItems.map(\.id), [312, 311])

        // 选择不存在于候选中的三次元分类：自动退回 nil（全部）
        let invalidFiltered = resolveTodaySections(candidates: candidates, continueFilter: .real)
        XCTAssertNil(invalidFiltered.continueFilter)
        XCTAssertEqual(invalidFiltered.continueItems.count, 5)

        // 当候选全被顶部覆盖时：continueCollapsed == true，收合为单行入口
        let onlyTopCandidates = prepareTodaySectionCandidates(
            items: [HomeProgressItemBo(subject: topAnime, eps: topEps, updatedAtMillis: dayMillis)],
            collections: [makeCollection(subject: topAnime, updatedAtMillis: dayMillis)],
            watchStates: [:],
            today: today
        )
        let collapsedSections = resolveTodaySections(candidates: onlyTopCandidates, continueFilter: nil)
        XCTAssertTrue(collapsedSections.continueItems.isEmpty)
        XCTAssertTrue(collapsedSections.continueChips.isEmpty)
        XCTAssertTrue(collapsedSections.continueCollapsed)
        XCTAssertFalse(collapsedSections.isEmpty)
    }

    // MARK: - 单分类不披露冗余筛选与好友在看文案

    func testSingleContinueDomainHidesChipsAndFriendPresentationUsesSubjectVerb() {
        let bookSubject = makeSubject(id: 501, type: .book, name: "迷宫饭 漫画", eps: 97, volumes: 14)
        let candidates = prepareTodaySectionCandidates(
            items: [HomeProgressItemBo(subject: bookSubject, eps: [], updatedAtMillis: 5_000)],
            collections: [makeCollection(subject: bookSubject, epStatus: 10, volStatus: 2, updatedAtMillis: 5_000)],
            watchStates: [:],
            today: today
        )
        let sections = resolveTodaySections(candidates: candidates, continueFilter: nil)
        XCTAssertEqual(sections.continueItems.map(\.id), [501])
        XCTAssertTrue(sections.continueChips.isEmpty)

        let friendGroup = FriendSubjectGroupBo(
            subject: bookSubject,
            latestCollectionType: .doing,
            latestUpdatedAtMillis: 9_000,
            friends: [
                FriendUserBo(userId: 1, username: "alice", nickname: "爱丽丝", avatarURL: nil),
                FriendUserBo(userId: 2, username: "bob", nickname: "鲍勃", avatarURL: nil),
                FriendUserBo(userId: 3, username: "carol", nickname: "卡萝", avatarURL: nil),
                FriendUserBo(userId: 4, username: "dave", nickname: "戴夫", avatarURL: nil),
            ]
        )
        let presentation = TodayFriendCardPresentation(group: friendGroup)
        XCTAssertEqual(presentation.title, "迷宫饭 漫画")
        XCTAssertEqual(presentation.subtitle, "4 位好友在读")
        XCTAssertEqual(presentation.avatars.count, 3)
        XCTAssertEqual(presentation.avatars.map(\.id), ["1", "2", "3"])
    }

    // MARK: - 本地新标「在看 / 在读」条目即时纳入今日候选（不等手动刷新 /p1/home）

    func testPrepareCandidatesIncludesNewlyStartedSubjectsAbsentFromHomeSnapshot() {
        let dayMillis = today.startOfDayMillis
        let existingAnime = makeSubject(id: 700, type: .anime, name: "既有在看动画", eps: 12)
        let existingEps = [makeEpisode(id: 7001, subjectId: 700, sort: 1, airdate: "2026-11-24")]

        // 新标在读的书籍（不在 /p1/home 的 items 快照内）
        let newlyStartedBook = makeSubject(id: 701, type: .book, name: "新标在读漫画", eps: 80, volumes: 10)
        // 新标在看的连载动画（不在 /p1/home 的 items 快照内，但本地已有章节缓存）
        let newlyStartedAnime = makeSubject(id: 702, type: .anime, name: "新标在看新番", eps: 12)
        let newlyStartedAnimeEps = [
            makeEpisode(id: 7021, subjectId: 702, sort: 1, airdate: "2026-11-25"),
            makeEpisode(id: 7022, subjectId: 702, sort: 2, airdate: "2026-12-02"),
        ]
        // 新标在看的动画但本地尚未拉到章节（仍应先出现在「继续」中而非消失）
        let unhydratedNewAnime = makeSubject(id: 703, type: .anime, name: "刚长按在看的动画", eps: 24)

        let candidates = prepareTodaySectionCandidates(
            items: [
                HomeProgressItemBo(subject: existingAnime, eps: existingEps, updatedAtMillis: dayMillis - 5_000),
            ],
            collections: [
                makeCollection(subject: existingAnime, epStatus: 0, updatedAtMillis: dayMillis - 5_000),
                makeCollection(subject: newlyStartedBook, epStatus: 3, volStatus: 1, updatedAtMillis: dayMillis + 2_000),
                makeCollection(subject: newlyStartedAnime, epStatus: 0, updatedAtMillis: dayMillis + 3_000),
                makeCollection(subject: unhydratedNewAnime, epStatus: 0, updatedAtMillis: dayMillis + 4_000),
            ],
            watchStates: [:],
            today: today,
            cachedEpisodesBySubject: [702: newlyStartedAnimeEps]
        )

        let sections = resolveTodaySections(candidates: candidates, continueFilter: nil)
        XCTAssertEqual(sections.toWatch.map(\.id), [702, 700])
        XCTAssertEqual(sections.scheduleGroups.flatMap(\.items).map(\.id), [702])
        XCTAssertEqual(sections.continueItems.map(\.id), [703, 701])
    }

    func testExistingHomeSubjectMergesRefreshedCachedEpisodesAndBoundsIncompleteBackfill() {
        let dayMillis = today.startOfDayMillis
        let ongoingAnime = makeSubject(id: 801, type: .anime, name: "连载更新番", eps: 12)
        // /p1/home 旧快照仅含第 1 集且已看过（若不合并最新本地章节会被误判为已完结 `.finished`）
        let staleHomeEps = [
            makeEpisode(id: 8011, subjectId: 801, sort: 1, airdate: "2026-11-18"),
        ]
        // 进度页/搜索页刷新后落库的最新章节列表新增了今天播出的第 2 集与下周的第 3 集
        let refreshedCachedEps = [
            makeEpisode(id: 8011, subjectId: 801, sort: 1, airdate: "2026-11-18"),
            makeEpisode(id: 8012, subjectId: 801, sort: 2, airdate: "2026-11-25"),
            makeEpisode(id: 8013, subjectId: 801, sort: 3, airdate: "2026-12-02"),
        ]

        let candidates = prepareTodaySectionCandidates(
            items: [
                HomeProgressItemBo(subject: ongoingAnime, eps: staleHomeEps, updatedAtMillis: dayMillis - 1_000),
            ],
            collections: [
                makeCollection(subject: ongoingAnime, epStatus: 1, updatedAtMillis: dayMillis - 1_000),
            ],
            watchStates: [801: [8011: .done]],
            today: today,
            cachedEpisodesBySubject: [801: refreshedCachedEps]
        )
        let sections = resolveTodaySections(candidates: candidates, continueFilter: nil)

        XCTAssertEqual(sections.toWatch.map(\.id), [801])
        XCTAssertEqual(
            sections.toWatch.first?.card.epButtonState,
            .next(episode: refreshedCachedEps[1], position: 2)
        )
        XCTAssertEqual(sections.scheduleGroups.flatMap(\.items).map(\.id), [801])

        // 计划 12 集但服务端仅录入 3 集的条目在成功回填一次后记入 completed，重算时不得再次入队触发死循环
        let pending = pendingBackfillSubjectIds(
            requested: [801, 802, 803, 804],
            completed: [801],
            failed: [802],
            inFlight: [803]
        )
        XCTAssertEqual(pending, [804])
    }
}
