import ChogumiModel
import XCTest

final class SubjectDetailAndHomeModelsTests: XCTestCase {
    func testRelationKindCrossTypeFallbackAndDeterministicGrouping() {
        // 音乐条目的关联中，游戏条目带 3001 描述的是音乐一侧（当前条目是该游戏的原声集），归入 adaptation。
        XCTAssertEqual(relationKindOf(relationId: 3001, relatedType: .game), .adaptation)
        // 游戏条目的关联中，音乐条目带 3001 描述的是对面音乐，归入 ost。
        XCTAssertEqual(relationKindOf(relationId: 3001, relatedType: .music), .ost)
        XCTAssertEqual(relationKindOf(relationId: 1003, relatedType: .book), .offprint)
        XCTAssertEqual(relationKindOf(relationId: 99999, relatedType: .anime), .other)

        let relations: [SubjectRelationBo] = [
            SubjectRelationBo(id: 30, type: .music, name: "OST", nameCn: "", relationId: 3001, order: 1, score: 8.1),
            SubjectRelationBo(id: 10, type: .book, name: "Manga", nameCn: "", relationId: 1, order: 2, score: 8.5),
            SubjectRelationBo(id: 11, type: .anime, name: "Anime", nameCn: "", relationId: 1, order: 1, score: 8.0),
            SubjectRelationBo(id: 21, type: .anime, name: "Sequel 2", nameCn: "", relationId: 3, order: 2, score: 7.9),
            SubjectRelationBo(id: 20, type: .anime, name: "Sequel 1", nameCn: "", relationId: 3, order: 1, score: 8.2),
            SubjectRelationBo(id: 12, type: .book, name: "Novel", nameCn: "", relationId: 1, order: 1, score: 8.6),
        ]

        let groups = groupSubjectRelations(relations)
        XCTAssertEqual(groups.count, 4)
        // 改编组按 SubjectType 声明顺序（book 在 anime 前），组内按 order 升序
        XCTAssertEqual(groups[0].kind, .adaptation)
        XCTAssertEqual(groups[0].adaptationType, .book)
        XCTAssertEqual(groups[0].items.map(\.id), [12, 10])
        XCTAssertEqual(groups[1].kind, .adaptation)
        XCTAssertEqual(groups[1].adaptationType, .anime)
        XCTAssertEqual(groups[1].items.map(\.id), [11])
        XCTAssertEqual(groups[2].kind, .sequel)
        XCTAssertNil(groups[2].adaptationType)
        XCTAssertEqual(groups[2].items.map(\.id), [20, 21])
        XCTAssertEqual(groups[3].kind, .ost)
        XCTAssertEqual(groups[3].items.map(\.id), [30])
    }

    func testCatchAllOtherRelationIdsStayOtherAndTieOrderSortsByScoreDescending() {
        // 各类型兜底「其他」ID（99 / 1099 / 3099 / 4099）跨类型关联时必须归入 .other，严禁泄漏进 .adaptation（MAIN）。
        XCTAssertEqual(relationKindOf(relationId: 99, relatedType: .game), .other)
        XCTAssertEqual(relationKindOf(relationId: 99, relatedType: .book), .other)
        XCTAssertEqual(relationKindOf(relationId: 99, relatedType: .music), .other)
        XCTAssertEqual(relationKindOf(relationId: 1099, relatedType: .anime), .other)
        XCTAssertEqual(relationKindOf(relationId: 3099, relatedType: .game), .other)
        XCTAssertEqual(relationKindOf(relationId: 4099, relatedType: .anime), .other)
        // 既有跨类型语义（如音乐条目关联游戏带 3001）仍归入 .adaptation。
        XCTAssertEqual(relationKindOf(relationId: 3001, relatedType: .game), .adaptation)

        // 同 order（均为 0）按评分降序排列，再按原始顺序决胜；显式 order 升序优先级高于评分。
        let relations: [SubjectRelationBo] = [
            SubjectRelationBo(id: 1, type: .book, name: "Tie-in Novel A", nameCn: "", relationId: 1, order: 0, score: 0.0),
            SubjectRelationBo(id: 2, type: .book, name: "Original Manga", nameCn: "", relationId: 1, order: 0, score: 8.04),
            SubjectRelationBo(id: 3, type: .book, name: "Tie-in Novel B", nameCn: "", relationId: 1, order: 0, score: 0.0),
            SubjectRelationBo(id: 4, type: .book, name: "Ordered Later High Score", nameCn: "", relationId: 1, order: 2, score: 9.2),
            SubjectRelationBo(id: 5, type: .book, name: "Ordered Earlier Low Score", nameCn: "", relationId: 1, order: 1, score: 6.5),
        ]
        let bookGroup = groupSubjectRelations(relations).first { $0.kind == .adaptation && $0.adaptationType == .book }
        XCTAssertEqual(bookGroup?.items.map(\.id), [2, 1, 3, 5, 4])
    }

    func testRatingControversyCollectPaceAndSubjectStatsCalculator() {
        // 不足 100 票返回 nil
        XCTAssertNil(ratingControversyOf([0, 0, 0, 0, 0, 0, 0, 99, 0, 0]))

        // 全 8 分 -> sigma = 0 -> unanimous
        let unanimous = ratingControversyOf([0, 0, 0, 0, 0, 0, 0, 100, 0, 0])
        XCTAssertEqual(unanimous?.tier, .unanimous)
        XCTAssertEqual(unanimous?.camps, [0, 0, 100])
        XCTAssertEqual(unanimous?.insideLow, 8)
        XCTAssertEqual(unanimous?.insideHigh, 8)

        // 50 个 1 分 + 50 个 10 分 -> sigma = 4.5 -> polarized
        let polarized = ratingControversyOf([50, 0, 0, 0, 0, 0, 0, 0, 0, 50])
        XCTAssertEqual(polarized?.tier, .polarized)
        XCTAssertEqual(polarized?.camps, [50, 0, 50])
        XCTAssertEqual(polarized?.gaugePosition ?? 0, 1.0, accuracy: 0.0001)

        // 收藏速度：2 人跨 1 天 -> 每天 2 人；2 人跨 10 天 -> 每周 1 人；少于 2 人 -> nil
        let dayMs: Int64 = 24 * 60 * 60 * 1000
        let now: Int64 = 100 * dayMs
        XCTAssertNil(collectPaceOf(timesMillis: [now - dayMs], nowMillis: now))
        XCTAssertEqual(collectPaceOf(timesMillis: [now - dayMs, now - 1000], nowMillis: now), CollectPace(count: 2, unit: .day))
        XCTAssertEqual(collectPaceOf(timesMillis: [now - 10 * dayMs, now - 1000], nowMillis: now), CollectPace(count: 1, unit: .week))
        XCTAssertEqual(collectPaceOf(timesMillis: [now - 50 * dayMs, now - 1000], nowMillis: now), CollectPace(count: 1, unit: .month))
        XCTAssertNil(collectPaceOf(timesMillis: [now - 1000 * dayMs, now - 1000], nowMillis: now))

        // subjectStatsOf：过滤 metaTags / name / nameCn，人数不足 20 的人群不出现
        let subject = SubjectBo(
            id: 42,
            type: .anime,
            name: "Frieren",
            nameCn: "芙莉莲",
            ratingScore: 9.0,
            ratingTotal: 100,
            ratingCounts: [0, 0, 0, 0, 0, 0, 0, 20, 40, 40],
            collectionWish: 10,
            collectionCollect: 50,
            collectionDoing: 30,
            collectionOnHold: 10,
            collectionDropped: 10,
            metaTags: ["奇幻"],
            tags: [
                TagBo(name: "奇幻", count: 500),
                TagBo(name: "芙莉莲", count: 400),
                TagBo(name: "治愈", count: 300),
            ]
        )
        let split = SubjectRatingSplit(
            byCollection: [
                .done: [0, 0, 0, 0, 0, 0, 0, 10, 10, 10], // 30 票 >= 20 -> 保留
                .dropped: [10, 0, 0, 0, 0, 0, 0, 0, 0, 0], // 10 票 < 20 -> 剔除
            ],
            byAirPhase: [
                .airing: [0, 0, 0, 0, 0, 0, 0, 0, 20, 0],
            ]
        )
        let today = BangumiSite.CalendarDay(year: 2026, month: 5, day: 1, isoWeekday: 5)
        let episodes = [
            EpisodeBo(id: 1, subjectId: 42, type: 0, sort: 1, airdate: "2026-04-01", comment: 12),
            EpisodeBo(id: 2, subjectId: 42, type: 0, sort: 2, airdate: "2026-04-08", comment: 18),
        ]
        let stats = subjectStatsOf(
            input: SubjectStatsInput(
                subject: subject,
                split: split,
                myRate: 9,
                episodes: episodes,
                watchStates: [1: .done],
                recentCollectTimesMillis: [now - dayMs, now - 1000]
            ),
            today: today,
            nowMillis: now
        )
        XCTAssertEqual(stats.score?.mine, 9)
        XCTAssertEqual(stats.score?.byCollection.map(\.group), [.done])
        XCTAssertEqual(stats.episodeHeat?.cells.count, 2)
        XCTAssertEqual(stats.episodeHeat?.cells.first?.watched, true)
        XCTAssertEqual(stats.lifeline?.ended, true)
        XCTAssertEqual(stats.lifeline?.pace, CollectPace(count: 2, unit: .day))
        XCTAssertEqual(stats.flow?.started, 100)
        XCTAssertEqual(stats.flow?.wish, 10)
        XCTAssertEqual(stats.tags.map(\.name), ["治愈"])
    }

    func testSubjectStatsExcludesUnknownAirdateEpisodesFromHeatAndEndedState() {
        let subject = SubjectBo(
            id: 43,
            type: .anime,
            name: "Ongoing",
            nameCn: "连载中",
            ratingScore: 8.5,
            ratingTotal: 200
        )
        let today = BangumiSite.CalendarDay(year: 2026, month: 5, day: 1, isoWeekday: 5)
        let episodes = [
            EpisodeBo(id: 1, subjectId: 43, type: 0, sort: 1, airdate: "2026-04-01", comment: 10),
            EpisodeBo(id: 2, subjectId: 43, type: 0, sort: 2, airdate: "2026-04-08", comment: 15),
            EpisodeBo(id: 3, subjectId: 43, type: 0, sort: 3, airdate: "", comment: 5),
            EpisodeBo(id: 4, subjectId: 43, type: 0, sort: 4, airdate: "TBD", comment: 7),
        ]
        let stats = subjectStatsOf(
            input: SubjectStatsInput(subject: subject, episodes: episodes),
            today: today,
            nowMillis: 1_700_000_000_000
        )
        XCTAssertEqual(stats.episodeHeat?.cells.map(\.episodeId), [1, 2])
        XCTAssertEqual(stats.lifeline?.ended, false)
    }

    func testLineupReactionsFloorActionsAndCacheInvalidationDecode() throws {
        let characters = [
            RelatedCharacterBo(
                id: 1, name: "Hero", summary: "", type: 1, role: .main,
                actors: [RelatedPersonBo(id: 100, name: "VA1", type: 1)]
            ),
            RelatedCharacterBo(
                id: 2, name: "Guest", summary: "", type: 1, role: .guest,
                actors: [RelatedPersonBo(id: 101, name: "VA2", type: 1)]
            ),
        ]
        let persons = [
            RelatedPersonBo(id: 200, name: "Madhouse", type: 2, relation: "动画制作"),
            RelatedPersonBo(id: 201, name: "Director", type: 1, relation: "导演"),
        ]
        let lineup = subjectLineupOf(type: .anime, characters: characters, persons: persons)
        XCTAssertEqual(lineup?.voiceActors.map(\.id), [100])
        XCTAssertEqual(lineup?.studios.map(\.id), [200])
        XCTAssertNil(subjectLineupOf(type: .book, characters: characters, persons: persons))

        // 贴贴替换与取消
        let initial = [
            CommentReactionBo(value: 0, others: [ReactionUserBo(id: 2, username: "b", nickname: "B")], selected: true),
            CommentReactionBo(value: 79, others: [], selected: false),
        ]
        let replaced = initial.withMyReaction(140)
        XCTAssertEqual(replaced.first { $0.value == 0 }?.selected, false)
        XCTAssertEqual(replaced.first { $0.value == 0 }?.count, 1)
        XCTAssertEqual(replaced.first { $0.value == 140 }?.selected, true)
        let cleared = [CommentReactionBo(value: 140, others: [], selected: true)].withMyReaction(nil)
        XCTAssertTrue(cleared.isEmpty)

        // 楼层菜单权限
        let ownItem = CommentItemBo(
            id: 1, mainId: 10, relatedId: 0, creatorId: 7,
            creatorNickname: "Me", creatorUsername: "me", creatorAvatar: nil,
            content: "hi", createdAtMillis: 1000, state: .normal, isOwn: true
        )
        XCTAssertEqual(
            ownFloorActionsOf(surface: .topic(type: .subject, topicId: 10), item: ownItem, repliesBelow: 0, isPost: true),
            OwnFloorActions(edit: true, delete: false)
        )
        XCTAssertEqual(
            ownFloorActionsOf(surface: .topic(type: .subject, topicId: 10), item: ownItem, repliesBelow: 2, isPost: false),
            OwnFloorActions(edit: false, delete: true)
        )
        XCTAssertEqual(
            ownFloorActionsOf(surface: .episode(episodeId: 1), item: ownItem, repliesBelow: 0, isPost: false),
            .none
        )

        // 缺 role 键或 score 键必须解码失败以失效旧缓存行
        let missingRoleJSON = Data(#"{"id":1,"name":"A","summary":"","type":1}"#.utf8)
        XCTAssertThrowsError(try JSONDecoder().decode(RelatedCharacterBo.self, from: missingRoleJSON))
        let missingScoreJSON = Data(#"{"id":1,"type":2,"name":"A","nameCn":"","relationId":1,"order":0,"nsfw":false}"#.utf8)
        XCTAssertThrowsError(try JSONDecoder().decode(SubjectRelationBo.self, from: missingScoreJSON))
    }

    func testAggregateFriendsActivitiesApplies7DayWindowAndDedupesFriends() {
        let dayMs: Int64 = 24 * 60 * 60 * 1000
        let now: Int64 = 100 * dayMs
        let s1 = SubjectBo(id: 1, type: .anime, name: "S1", nameCn: "作品1")
        let s2 = SubjectBo(id: 2, type: .anime, name: "S2", nameCn: "作品2")

        let activities = [
            // 超出 7 天窗口 -> 丢弃
            FriendActivityBo(userId: 9, username: "old", nickname: "Old", avatarURL: nil, subject: s1, collectionType: .done, updatedAtMillis: now - 8 * dayMs),
            // 同一好友对 s1 操作两次 -> 去重留最新（updatedAt = now - 1000）
            FriendActivityBo(userId: 1, username: "u1", nickname: "U1", avatarURL: nil, subject: s1, collectionType: .wish, updatedAtMillis: now - 2 * dayMs),
            FriendActivityBo(userId: 1, username: "u1", nickname: "U1", avatarURL: nil, subject: s1, collectionType: .doing, updatedAtMillis: now - 1000),
            // 另一好友对 s1
            FriendActivityBo(userId: 2, username: "u2", nickname: "U2", avatarURL: nil, subject: s1, collectionType: .done, updatedAtMillis: now - dayMs),
            // 略超 nowMillis（服务端时钟偏快）-> 保留且排第一
            FriendActivityBo(userId: 3, username: "u3", nickname: "U3", avatarURL: nil, subject: s2, collectionType: .done, updatedAtMillis: now + 30_000),
        ]

        let groups = aggregateFriendsActivities(activities, nowMillis: now)
        XCTAssertEqual(groups.map(\.subject.id), [2, 1])
        XCTAssertEqual(groups[0].latestCollectionType, .done)
        XCTAssertEqual(groups[1].latestCollectionType, .doing)
        XCTAssertEqual(groups[1].friends.map(\.userId), [1, 2])
    }
}
