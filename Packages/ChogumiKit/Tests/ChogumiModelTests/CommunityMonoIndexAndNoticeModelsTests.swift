import ChogumiModel
import XCTest

final class CommunityMonoIndexAndNoticeModelsTests: XCTestCase {
    // MARK: - 小组置顶、静音过滤与楼层阅读

    func testPinnedFirstGroupFiltersAndFloorReading() {
        let g1 = GroupSummaryBo(name: "a", title: "A")
        let g2 = GroupSummaryBo(name: "b", title: "B")
        let g3 = GroupSummaryBo(name: "c", title: "C")
        let ordered = pinnedFirst(joined: [g1, g2, g3], pinned: ["c", "gone", "c", "a"])
        XCTAssertEqual(ordered.map(\.name), ["c", "a", "b"])

        let t1 = CommunityTopicBo(key: "group:1", webURL: "https://bgm.tv/group/topic/1", title: "T1", source: .group(g1))
        let t2 = CommunityTopicBo(key: "group:2", webURL: "https://bgm.tv/group/topic/2", title: "T2", source: .group(g2))
        let t3 = CommunityTopicBo(key: "subject:3", webURL: "https://bgm.tv/subject/topic/3", title: "T3", source: .subject(TopicSubjectBo(id: 3, type: .anime, name: "S", nameCn: "", cover: nil)))
        XCTAssertEqual(withoutMutedGroups([t1, t2, t3], muted: ["b"]).map(\.key), ["group:1", "subject:3"])
        XCTAssertEqual(onlyJoinedGroups([t1, t2, t3], joined: ["a"]).map(\.key), ["group:1"])
        XCTAssertEqual(onlyJoinedGroups([t1, t2, t3], joined: nil).map(\.key), ["group:1", "group:2", "subject:3"])
        XCTAssertTrue(groupFeedNeedsReload(scope: .joined, previous: ["a"], joined: []))
        XCTAssertTrue(groupFeedNeedsReload(scope: .joined, previous: ["a"], joined: ["a", "b"]))
        XCTAssertFalse(groupFeedNeedsReload(scope: .joined, previous: ["a", "b"], joined: ["a"]))

        // 楼层排序（热度/最新）、只看楼主、绝交隐藏与首帧防闪现
        let opPost = CommentThreadBo(
            anchor: CommentItemBo(id: 1, mainId: 10, relatedId: 0, creatorId: 100, creatorNickname: "OP", creatorUsername: "op", creatorAvatar: nil, content: "主楼", createdAtMillis: 1, state: .normal),
            replies: [
                CommentItemBo(id: 11, mainId: 10, relatedId: 1, creatorId: 999, creatorNickname: "Blk", creatorUsername: "blk", creatorAvatar: nil, content: "被绝交楼中楼", createdAtMillis: 2, state: .normal),
            ]
        )
        let deletedFloor = CommentThreadBo(
            anchor: CommentItemBo(id: 2, mainId: 10, relatedId: 0, creatorId: 200, creatorNickname: "Del", creatorUsername: "del", creatorAvatar: nil, content: "", createdAtMillis: 3, state: .deleted),
            replies: []
        )
        let hotFloor = CommentThreadBo(
            anchor: CommentItemBo(
                id: 3, mainId: 10, relatedId: 0, creatorId: 201, creatorNickname: "Hot", creatorUsername: "hot", creatorAvatar: nil, content: "热楼", createdAtMillis: 4, state: .normal,
                reactions: [CommentReactionBo(value: 140, others: [ReactionUserBo(id: 1, username: "u1", nickname: "U1")], selected: true)]
            ),
            replies: [
                CommentItemBo(id: 31, mainId: 10, relatedId: 3, creatorId: 100, creatorNickname: "OP", creatorUsername: "op", creatorAvatar: nil, content: "楼主回复", createdAtMillis: 5, state: .normal),
            ]
        )
        let blockedFloor = CommentThreadBo(
            anchor: CommentItemBo(id: 4, mainId: 10, relatedId: 0, creatorId: 999, creatorNickname: "Blk", creatorUsername: "blk", creatorAvatar: nil, content: "屏蔽主楼", createdAtMillis: 6, state: .normal),
            replies: []
        )

        // blocked == nil 时 floors 应为空防止被绝交内容首帧闪现
        let pendingReading = FloorReading(threads: [opPost, deletedFloor, hotFloor, blockedFloor], opCreatorId: 100, blocked: nil)
        XCTAssertTrue(pendingReading.floors.isEmpty)

        // 热度排序：主楼置顶且去掉 999 楼中楼；热楼(2+2=4) 在前，已删楼(-1) 沉底，屏蔽楼 4 移除
        let hotReading = FloorReading(
            threads: [opPost, deletedFloor, hotFloor, blockedFloor],
            allQuoteTargets: [31: 1, 99: 4],
            opCreatorId: 100,
            sort: .hot,
            blocked: BlockedUsers(ids: [999])
        )
        XCTAssertEqual(hotReading.floors.map(\.number), [1, 3, 2])
        XCTAssertTrue(hotReading.post?.thread.replies.isEmpty == true)
        XCTAssertEqual(hotReading.quoteTargets, [31: 1])
        XCTAssertEqual(hotReading.floorIndexByPostMap[31], 1)

        // 只看楼主：保留主楼 + 楼中楼含楼主的 #3 楼，丢弃已删楼
        let opOnly = topicFloors(threads: [opPost, deletedFloor, hotFloor], sort: .latest, opOnly: true, opCreatorId: 100, blocked: .none)
        XCTAssertEqual(opOnly.map(\.number), [1, 3])
    }

    // MARK: - 角色/人物排序、声优、资料与筛选

    func testMonoWorkSortVoiceActorFactsAndFilterOptions() {
        let va1 = MonoPersonRefBo(id: 1, name: "花泽香菜")
        let va2 = MonoPersonRefBo(id: 2, name: "早见沙织")
        let works = [
            MonoWorkBo(id: 1, name: "A", subjectType: .anime, ratingScore: 9.8, ratingTotal: 10, date: SubjectYearMonth(year: 2024, month: 4), role: .guest, positions: ["导演"], actors: [va2]),
            MonoWorkBo(id: 2, name: "B", subjectType: .anime, ratingScore: 8.5, ratingTotal: 200, date: SubjectYearMonth(year: 2023, month: 10), role: .main, positions: ["导演", "演出"], actors: [va1]),
            MonoWorkBo(id: 3, name: "C", subjectType: .game, ratingScore: 8.5, ratingTotal: 500, date: nil, role: .supporting, positions: ["原画"], actors: [va1]),
        ]

        // 按评分：>= 50 票在前（同分比人数：C(500) > B(200)），不足 50 票沉底（A(10)）
        XCTAssertEqual(sortByRating(works).map(\.id), [3, 2, 1])
        // 关闭公共评分强制按时间（新在前、无日期沉底）
        XCTAssertEqual(sortMonoWorks(works, sort: .rating, publicRatings: false).map(\.id), [1, 2, 3])
        // 主力声优：花泽香菜出演 2 部 > 早见沙织出演 1 部
        XCTAssertEqual(characterVoiceActors(works).first?.id, 1)
        XCTAssertEqual(characterBillingRole(works), .main)

        // 筛选选项：按首次出现顺序（works 中为 guest, main, supporting）
        let charOptions = monoWorkFilterOptions(type: .character, works: works, filter: MonoWorkFilter())
        XCTAssertEqual(charOptions.types.map(\.value), [.anime, .game])
        XCTAssertEqual(charOptions.facets.map(\.value), [.role(.guest), .role(.main), .role(.supporting)])

        let personOptions = monoWorkFilterOptions(type: .person, works: works, filter: MonoWorkFilter())
        XCTAssertEqual(personOptions.facets.first?.value, .position("导演"))
        XCTAssertEqual(personOptions.facets.first?.count, 2)

        // 事实提取与去重简体中文名
        let infobox = [
            SubjectInfoboxBo(key: "简体中文名", values: ["测试角色"]),
            SubjectInfoboxBo(key: "性别", values: ["女"]),
            SubjectInfoboxBo(key: "生日", values: ["1月1日"]),
        ]
        XCTAssertEqual(monoFacts(type: .character, infobox: infobox).map(\.kind), [.gender, .birthday])
        XCTAssertEqual(monoInfoRows(infobox: infobox, title: "测试角色").map(\.key), ["性别", "生日"])
    }

    func testCharacterVoiceActorsAggregationDeduplicationPreferredSubjectAndRealExclusion() {
        // 0 VAs：空列表、无 actors 与纯三次元真人作品均返回空数组
        XCTAssertTrue(characterVoiceActors([]).isEmpty)
        let realOnly = [
            MonoWorkBo(
                id: 900,
                name: "Live Action",
                nameCn: "真人版",
                subjectType: .real,
                actors: [MonoPersonRefBo(id: 99, name: "真人演员")]
            ),
            MonoWorkBo(
                id: 901,
                name: "Manga",
                nameCn: "原作漫画",
                subjectType: .book,
                actors: []
            ),
        ]
        XCTAssertTrue(characterVoiceActors(realOnly).isEmpty)
        XCTAssertTrue(characterVoiceActors(realOnly, preferredSubjectId: 900).isEmpty)

        // 多作品聚合：按作品 ID 去重、保留 cast.summary、排除 .real、支持头像补全与来源作品置顶
        let works: [MonoWorkBo] = [
            MonoWorkBo(
                id: 1979,
                name: "Doraemon 1979",
                nameCn: "哆啦A梦 (1979)",
                subjectType: .anime,
                actors: [
                    MonoPersonRefBo(id: 4001, name: "小原乃梨子", avatarURL: nil),
                    MonoPersonRefBo(id: 4004, name: "丸山裕子", summary: "代理演出"),
                ]
            ),
            MonoWorkBo(
                id: 1980,
                name: "Dinosaur",
                nameCn: "剧场版大雄的恐龙",
                subjectType: .anime,
                actors: [
                    MonoPersonRefBo(id: 4001, name: "小原乃梨子", avatarURL: "https://lain.bgm.tv/pic/crt/m/4001.jpg"),
                ]
            ),
            // 同一 subject.id 重复出现且同一作品内重复列同一演员：去重计数仍为 1，但合并不同 summary
            MonoWorkBo(
                id: 1980,
                name: "Dinosaur",
                nameCn: "剧场版大雄的恐龙",
                subjectType: .anime,
                actors: [
                    MonoPersonRefBo(id: 4001, name: "小原乃梨子", summary: "剧场版"),
                ]
            ),
            MonoWorkBo(
                id: 1981,
                name: "Spaceblazer",
                nameCn: "大雄的宇宙开拓史",
                subjectType: .anime,
                actors: [MonoPersonRefBo(id: 4001, name: "小原乃梨子")]
            ),
            MonoWorkBo(
                id: 2006,
                name: "New Dinosaur",
                nameCn: "新大雄的恐龙",
                subjectType: .anime,
                actors: [MonoPersonRefBo(id: 4002, name: "大原惠美")]
            ),
            MonoWorkBo(
                id: 2005,
                name: "Doraemon 2005",
                nameCn: "哆啦A梦 (2005)",
                subjectType: .anime,
                actors: [
                    MonoPersonRefBo(id: 4002, name: "大原惠美", avatarURL: "https://lain.bgm.tv/pic/crt/m/4002.jpg"),
                    MonoPersonRefBo(id: 4005, name: "门胁舞以", summary: "幼年期"),
                ]
            ),
            MonoWorkBo(
                id: 1973,
                name: "Doraemon 1973",
                nameCn: "哆啦A梦 (1973)",
                subjectType: .anime,
                actors: [MonoPersonRefBo(id: 4003, name: "太田淑子")]
            ),
            MonoWorkBo(
                id: 2011,
                name: "Live CM",
                nameCn: "真人广告",
                subjectType: .real,
                actors: [MonoPersonRefBo(id: 4099, name: "妻夫木聪")]
            ),
        ]

        // 无 preferredSubjectId：按去重作品数降序，同票按首次出现顺序（4004 在 1979 先于 4005 在 2005 先于 4003 在 1973）
        let byFrequency = characterVoiceActors(works)
        XCTAssertEqual(byFrequency.map(\.id), [4001, 4002, 4004, 4005, 4003])
        XCTAssertEqual(byFrequency[0].workCount, 3)
        XCTAssertEqual(byFrequency[0].avatarURL, "https://lain.bgm.tv/pic/crt/m/4001.jpg")
        XCTAssertEqual(byFrequency[0].workTitles, ["哆啦A梦 (1979)", "剧场版大雄的恐龙", "大雄的宇宙开拓史"])
        XCTAssertEqual(byFrequency[0].summaries, ["剧场版"])
        XCTAssertEqual(byFrequency[1].workCount, 2)
        XCTAssertEqual(byFrequency[1].workTitles, ["新大雄的恐龙", "哆啦A梦 (2005)"])
        XCTAssertEqual(byFrequency[2].summaries, ["代理演出"])
        XCTAssertTrue(byFrequency.allSatisfy { !$0.matchesPreferredSubject })
        XCTAssertFalse(byFrequency.contains { $0.id == 4099 }, "三次元真人演员不得混入声优列表")

        // 指定 preferredSubjectId == 2005：来源作品的两位声优按作品内顺序置顶，且来源作品标题排到代表作首位
        let from2005 = characterVoiceActors(works, preferredSubjectId: 2005)
        XCTAssertEqual(from2005.map(\.id), [4002, 4005, 4001, 4004, 4003])
        XCTAssertTrue(from2005[0].matchesPreferredSubject)
        XCTAssertTrue(from2005[1].matchesPreferredSubject)
        XCTAssertFalse(from2005[2].matchesPreferredSubject)
        XCTAssertEqual(from2005[0].workTitles, ["哆啦A梦 (2005)", "新大雄的恐龙"])
        XCTAssertEqual(from2005[1].workTitles, ["哆啦A梦 (2005)"])

        // preferredSubjectId 指向不存在或无声优作品时自然回退频次排序
        let fromMissing = characterVoiceActors(works, preferredSubjectId: 999_999)
        XCTAssertEqual(fromMissing.map(\.id), [4001, 4002, 4004, 4005, 4003])
        XCTAssertTrue(fromMissing.allSatisfy { !$0.matchesPreferredSubject })
    }

    // MARK: - 目录最小编辑重排 DP 与通知类型

    func testIndexReorderMinimalEditsAndBoundaries() {
        let entries = [
            IndexEntryBo(id: 10, targetId: 1, name: "E1", comment: "c1", order: 1000),
            IndexEntryBo(id: 20, targetId: 2, name: "E2", comment: "c2", order: 2000),
            IndexEntryBo(id: 30, targetId: 3, name: "E3", comment: "c3", order: 3000),
            IndexEntryBo(id: 40, targetId: 4, name: "E4", comment: "c4", order: 4000),
        ]

        // 把最后一条 40 拖到最前：只需改 40 一条，其余 10/20/30 原值不动
        let moveLastToFirst = indexReorderOf(entries: entries, ids: [40, 10, 20, 30])
        XCTAssertEqual(moveLastToFirst?.changes.count, 1)
        XCTAssertEqual(moveLastToFirst?.changes.first?.relatedId, 40)
        XCTAssertEqual(moveLastToFirst?.changes.first?.previous, 4000)
        XCTAssertEqual(moveLastToFirst?.changes.first?.comment, "c4")
        XCTAssertLessThan(moveLastToFirst!.entries[0].order, moveLastToFirst!.entries[1].order)

        // 非法排列返回 nil
        XCTAssertNil(indexReorderOf(entries: entries, ids: [10, 20, 30]))
        XCTAssertNil(indexReorderOf(entries: entries, ids: [10, 10, 20, 30]))

        // 全部相同 order=0 且按倒序排列 id=[30, 20, 10]：需递增 order 严格保证顺序
        let zeroEntries = [
            IndexEntryBo(id: 10, targetId: 1, name: "A", order: 0),
            IndexEntryBo(id: 20, targetId: 2, name: "B", order: 0),
            IndexEntryBo(id: 30, targetId: 3, name: "C", order: 0),
        ]
        let reversedZero = indexReorderOf(entries: zeroEntries, ids: [30, 20, 10])
        XCTAssertNotNil(reversedZero)
        let sortedByServerKey = reversedZero!.entries.sorted { lhs, rhs in
            lhs.order != rhs.order ? lhs.order < rhs.order : lhs.id < rhs.id
        }
        XCTAssertEqual(sortedByServerKey.map(\.id), [30, 20, 10])
        XCTAssertTrue(reversedZero!.entries.allSatisfy { (0...16_777_215).contains($0.order) })

        // 同 order 下将大 id(40) 移入两个同 order 项 (10, 30) 之间：DP 不得同时保留 10 和 30，必须产出有效变更且服务端重排一致
        let sameOrderMoveBetween = [
            IndexEntryBo(id: 10, targetId: 1, name: "A", order: 0),
            IndexEntryBo(id: 30, targetId: 2, name: "B", order: 0),
            IndexEntryBo(id: 40, targetId: 3, name: "C", order: 0),
        ]
        let movedBetween = try! XCTUnwrap(indexReorderOf(entries: sameOrderMoveBetween, ids: [10, 40, 30]))
        XCTAssertEqual(movedBetween.changes.count, 1)
        XCTAssertEqual(
            movedBetween.entries.sorted { $0.order != $1.order ? $0.order < $1.order : $0.id < $1.id }.map(\.id),
            [10, 40, 30]
        )

        // 穷举全部 4! 排列，覆盖同值 order、混合 order、紧邻 order 与上限 16_777_215 边界
        func permutations(_ values: [Int]) -> [[Int]] {
            if values.count <= 1 { return [values] }
            var out: [[Int]] = []
            for i in values.indices {
                var rest = values
                let picked = rest.remove(at: i)
                for tail in permutations(rest) {
                    out.append([picked] + tail)
                }
            }
            return out
        }

        let orderScenarios: [[Int]] = [
            [0, 0, 0, 0],
            [0, 0, 5, 0],
            [0, 1, 1, 2],
            [16_777_214, 16_777_215, 16_777_215, 16_777_215],
        ]
        let ids4 = [10, 20, 30, 40]
        let allPerms = permutations(ids4)
        for scenario in orderScenarios {
            let base = zip(ids4, scenario).map { id, order in
                IndexEntryBo(id: id, targetId: id, name: "E\(id)", order: order)
            }
            for target in allPerms {
                let result = try! XCTUnwrap(indexReorderOf(entries: base, ids: target))
                let serverSorted = result.entries.sorted {
                    $0.order != $1.order ? $0.order < $1.order : $0.id < $1.id
                }
                XCTAssertEqual(serverSorted.map(\.id), target, "scenario=\(scenario) target=\(target)")
                XCTAssertTrue(result.entries.allSatisfy { (0...16_777_215).contains($0.order) })
            }
        }
    }

    func testNoticeKindsAndCalendarDate() {
        XCTAssertEqual(noticeKindOf(3), .subjectTopicReply)
        XCTAssertEqual(noticeKindOf(4), .subjectPostReply)
        XCTAssertEqual(noticeKindOf(7), .blogTopicReply)
        XCTAssertEqual(noticeKindOf(8), .blogPostReply)
        XCTAssertEqual(noticeKindOf(16), .unknown)
        XCTAssertEqual(noticeKindOf(14).place, .sender)
        XCTAssertEqual(noticeKindOf(22).place, .none)

        XCTAssertEqual(CalendarDate.parse("2026-3-8"), CalendarDate(year: 2026, month: 3, day: 8))
        XCTAssertNil(CalendarDate.parse("2026-2-30"))
        XCTAssertLessThan(CalendarDate(year: 2026, month: 3, day: 8)!, CalendarDate(year: 2026, month: 10, day: 1)!)
    }

    func testIndexDetailsOwnDirectoryForbidsCollectionToggleWhileOthersAllow() {
        XCTAssertFalse(IndexDetailsBo(id: 1, title: "自建未收藏", isCollected: false, isOwn: true).canToggleCollection)
        XCTAssertFalse(IndexDetailsBo(id: 1, title: "自建已误收藏", isCollected: true, isOwn: true).canToggleCollection)
        XCTAssertTrue(IndexDetailsBo(id: 2, title: "他人未收藏", isCollected: false, isOwn: false).canToggleCollection)
        XCTAssertTrue(IndexDetailsBo(id: 2, title: "他人已收藏", isCollected: true, isOwn: false).canToggleCollection)
    }

    func testFloorReadingCacheReusesQuoteTargetsAndTracksSubReplyArrival() {
        let opening = CommentThreadBo(
            anchor: CommentItemBo(
                id: 1001, mainId: 477_931, relatedId: 0,
                creatorId: 10, creatorNickname: "楼主", creatorUsername: "op", creatorAvatar: nil,
                content: "主楼正文发布公告", createdAtMillis: 1_000, state: .normal
            ),
            replies: []
        )
        let floor5Anchor = CommentItemBo(
            id: 5000, mainId: 477_931, relatedId: 0,
            creatorId: 20, creatorNickname: "班友A", creatorUsername: "usera", creatorAvatar: nil,
            content: "很好用，提两个体验建议", createdAtMillis: 2_000, state: .normal
        )
        let floor5Sub1 = CommentItemBo(
            id: 5001, mainId: 477_931, relatedId: 5000,
            creatorId: 10, creatorNickname: "楼主", creatorUsername: "op", creatorAvatar: nil,
            content: quoteOf(author: "班友A", content: floor5Anchor.content) + "收到，先记录一下",
            createdAtMillis: 3_000, state: .normal
        )
        let threadsInitial = [
            opening,
            CommentThreadBo(anchor: floor5Anchor, replies: [floor5Sub1]),
        ]

        var cache = FloorReadingCache(firstIsPost: true)
        XCTAssertTrue(
            cache.update(
                threads: threadsInitial,
                opCreatorId: 10,
                sort: .floor,
                opOnly: false,
                blocked: BlockedUsers.none
            )
        )
        XCTAssertEqual(cache.reading.quoteTargets[5001], 5000)
        XCTAssertEqual(cache.reading.floorIndexByPostMap[5001], 1)
        XCTAssertNil(cache.reading.floorIndexByPostMap[5005])

        // 相同输入二次调用直接命中缓存，不产生无效变更通知
        XCTAssertFalse(
            cache.update(
                threads: threadsInitial,
                opCreatorId: 10,
                sort: .floor,
                opOnly: false,
                blocked: BlockedUsers.none
            )
        )

        // 仅切换排序或仅贴贴变化时正确刷新 reading 且保留准确引用反查表
        XCTAssertTrue(
            cache.update(
                threads: threadsInitial,
                opCreatorId: 10,
                sort: .latest,
                opOnly: false,
                blocked: BlockedUsers.none
            )
        )
        XCTAssertEqual(cache.reading.quoteTargets[5001], 5000)

        let reactedAnchor = CommentItemBo(
            id: 5000, mainId: 477_931, relatedId: 0,
            creatorId: 20, creatorNickname: "班友A", creatorUsername: "usera", creatorAvatar: nil,
            content: "很好用，提两个体验建议", createdAtMillis: 2_000, state: .normal,
            reactions: [CommentReactionBo(value: 79, others: [], selected: true)]
        )
        let threadsReacted = [opening, CommentThreadBo(anchor: reactedAnchor, replies: [floor5Sub1])]
        XCTAssertEqual(quotablePostsOf(threadsInitial), quotablePostsOf(threadsReacted))
        XCTAssertTrue(
            cache.update(
                threads: threadsReacted,
                opCreatorId: 10,
                sort: .floor,
                opOnly: false,
                blocked: BlockedUsers.none
            )
        )
        XCTAssertEqual(cache.reading.quoteTargets[5001], 5000)

        // 主楼数量不变但新楼中楼到达时，floorIndexByPostMap 立刻命中新子回复 ID
        let floor5Sub5 = CommentItemBo(
            id: 5005, mainId: 477_931, relatedId: 5000,
            creatorId: 10, creatorNickname: "楼主", creatorUsername: "op", creatorAvatar: nil,
            content: quoteOf(author: "班友A", content: floor5Anchor.content) + "已修复",
            createdAtMillis: 4_000, state: .normal
        )
        let threadsWithNewSub = [
            opening,
            CommentThreadBo(anchor: reactedAnchor, replies: [floor5Sub1, floor5Sub5]),
        ]
        XCTAssertEqual(threadsWithNewSub.count, threadsInitial.count)
        XCTAssertTrue(
            cache.update(
                threads: threadsWithNewSub,
                opCreatorId: 10,
                sort: .floor,
                opOnly: false,
                blocked: BlockedUsers.none
            )
        )
        XCTAssertEqual(cache.reading.floorIndexByPostMap[5005], 1)
        XCTAssertEqual(cache.reading.quoteTargets[5005], 5000)
    }
}
