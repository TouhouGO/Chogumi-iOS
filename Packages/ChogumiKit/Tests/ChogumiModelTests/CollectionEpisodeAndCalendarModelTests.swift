import ChogumiModel
import XCTest

final class CollectionEpisodeAndCalendarModelTests: XCTestCase {
    func testCollectionModifyChangedFromFiltersUnchangedAndZeroInitialProgress() {
        // 新建收藏：剔除为 0 的话/卷进度，防止服务端多发一条「读到 0 话 0 卷」动态。
        let create = CollectionModify(
            type: .doing,
            rate: 0,
            epStatus: 0,
            volStatus: 0,
            comment: "",
            isPrivate: false,
            tags: []
        ).changedFrom(nil)
        XCTAssertEqual(create.type, .doing)
        XCTAssertNil(create.epStatus)
        XCTAssertNil(create.volStatus)

        let createWithProgress = CollectionModify(type: .doing, epStatus: 3, volStatus: 0).changedFrom(nil)
        XCTAssertEqual(createWithProgress.epStatus, 3)
        XCTAssertNil(createWithProgress.volStatus)

        // 已有收藏：仅改状态时不回发未动的旧吐槽与旧评分。
        let existing = UserCollectionBo(
            subjectId: 100,
            subjectType: .anime,
            type: .doing,
            rate: 8,
            tags: ["科幻"],
            epStatus: 5,
            comment: "很好看",
            isPrivate: false
        )
        let statusOnly = CollectionModify(
            type: .done,
            rate: 8,
            epStatus: 5,
            comment: " 很好看 ",
            isPrivate: false,
            tags: ["科幻"]
        ).changedFrom(existing)
        XCTAssertEqual(statusOnly, CollectionModify(type: .done))
    }

    func testEpisodeTrackingSparseHistoryPreservesWishAndDroppedAndHandlesZeroSort() {
        let eps = [
            EpisodeBo(id: 10, subjectId: 1, type: EpisodeType.normal, sort: 0.0, airdate: "2026-10-01"),
            EpisodeBo(id: 11, subjectId: 1, type: EpisodeType.normal, sort: 1.0, airdate: "2026-10-08"),
            EpisodeBo(id: 12, subjectId: 1, type: EpisodeType.normal, sort: 2.0, airdate: "2026-10-15"),
            EpisodeBo(id: 13, subjectId: 1, type: EpisodeType.normal, sort: 3.0, airdate: "2026-10-22"),
            EpisodeBo(id: 14, subjectId: 1, type: EpisodeType.normal, sort: 12.5, airdate: "2026-11-30"),
            EpisodeBo(id: 99, subjectId: 1, type: EpisodeType.special, sort: 1.0, airdate: "2026-10-01"),
        ]
        let watchStates: [Int: EpisodeStatus] = [
            11: .done,
            12: .wish,
            13: .done,
            14: .dropped,
            99: .done,
        ]
        let today = BangumiSite.CalendarDay(year: 2026, month: 10, day: 22)

        XCTAssertEqual(EpisodeTracking.currentEpisode(episodes: eps, watchStates: watchStates)?.id, 13)
        XCTAssertEqual(EpisodeTracking.nextEpisode(episodes: eps, watchStates: watchStates)?.id, 14)
        XCTAssertEqual(formatEpisodeSort(12.0), "12")
        XCTAssertEqual(formatEpisodeSort(12.5), "12.5")
        XCTAssertEqual(EpisodeTracking.airState(of: eps[3], today: today), .aired)
        XCTAssertEqual(EpisodeTracking.airState(of: eps[4], today: today), .unaired)

        // 严格解析补零日期，拒绝非补零与非法日历日。
        XCTAssertNil(BangumiSite.CalendarDay.parseISODate("2026-7-4"))
        XCTAssertNil(BangumiSite.CalendarDay.parseISODate("2026-02-30"))
        XCTAssertNotNil(BangumiSite.CalendarDay.parseISODate("2026-07-04"))

        // 看到 sort == 0.0 与空进度严格区分，且保留目标之后的 wish / dropped。
        let afterZero = EpisodeTracking.statesAfterWatchedUpTo(
            episodes: eps,
            current: watchStates,
            target: .episode(id: 10, sort: 0.0)
        )
        XCTAssertEqual(afterZero?[10], .done)
        XCTAssertEqual(afterZero?[11], EpisodeStatus.none)
        XCTAssertEqual(afterZero?[12], .wish)
        XCTAssertEqual(afterZero?[13], EpisodeStatus.none)
        XCTAssertEqual(afterZero?[14], .dropped)
        XCTAssertNil(afterZero?[99]) // 非正片不参与正片状态推导

        let afterEmpty = EpisodeTracking.statesAfterWatchedUpTo(
            episodes: eps,
            current: watchStates,
            target: .empty
        )
        XCTAssertEqual(afterEmpty?[10], EpisodeStatus.none)
        XCTAssertEqual(afterEmpty?[12], .wish)
        XCTAssertEqual(afterEmpty?[14], .dropped)
    }

    func testEpisodeGridGlobalAnchorAcrossSegmentsAndTapRevert() {
        let eps = (1...120).map { idx in
            EpisodeBo(id: idx, subjectId: 1, type: EpisodeType.normal, sort: Double(idx), airdate: "2026-01-01")
        }
        var watchStates: [Int: EpisodeStatus] = [:]
        for idx in 1...110 {
            watchStates[idx] = .done
        }
        let today = BangumiSite.CalendarDay(year: 2026, month: 6, day: 1)

        // 切回 1-100 段时，第 100 集不得被误标为 CURRENT（全局进度在第 110 集）。
        let segment0 = EpisodeTracking.episodeGrid(
            episodes: eps,
            watchStates: watchStates,
            today: today,
            selectedRange: 0,
            columns: 10
        )
        XCTAssertEqual(segment0.ranges.count, 2)
        let ep100Cell = segment0.rows.flatMap(\.cells).first { $0.episode.id == 100 }
        XCTAssertEqual(ep100Cell?.kind, .watched)

        // 点击「看到这里」（110）退回 109；大跨度点击需确认。
        let revertTap = EpisodeTracking.tap(episodes: eps, watchStates: watchStates, episode: eps[109])
        XCTAssertEqual(revertTap.target, .episode(id: 109, sort: 109.0))
        XCTAssertFalse(revertTap.forward)
        XCTAssertFalse(revertTap.needsConfirm)

        let jumpBackTap = EpisodeTracking.tap(episodes: eps, watchStates: watchStates, episode: eps[49])
        XCTAssertTrue(jumpBackTap.needsConfirm)
        XCTAssertEqual(jumpBackTap.clearedCount, 60)

        // 72 集截断规则。
        XCTAssertTrue(EpisodeTracking.isEpisodeListComplete(subjectType: .anime, subjectEps: 12, episodes: Array(eps.prefix(12))))
        XCTAssertFalse(EpisodeTracking.isEpisodeListComplete(subjectType: .anime, subjectEps: 120, episodes: Array(eps.prefix(73))))
    }

    func testAiringDayUTC4AndCalendarWeekMergesUnlistedFollowedWork() {
        // 2026-10-12（周一）北京时间 03:30 = 2026-10-11（周日）UTC+4 23:30 → 归属周日 27:30。
        let lateNightMillis = weeklyBroadcastStart(of: "R/2026-10-12T03:30:00+08:00/P7D")!
        let now = airingNow(atMillis: lateNightMillis)
        XCTAssertEqual(now.weekday, 7)
        XCTAssertEqual(now.minute.label, "27:30")
        XCTAssertEqual(airingMinute(bgmWeekday: 7, broadcastStartMillis: lateNightMillis)?.label, "27:30")
        XCTAssertNil(airingMinute(bgmWeekday: 1, broadcastStartMillis: lateNightMillis))

        // 非 P7D 一律忽略。
        XCTAssertNil(weeklyBroadcastStart(of: "R/2026-10-12T22:00:00+08:00/P1D"))
        XCTAssertNil(weeklyBroadcastStart(of: ""))

        // 每日放送一整周合并未进放送表的在追作品（如国产动画），并剔除 7 天后才播的在追作品。
        let today = BangumiSite.CalendarDay(year: 2026, month: 10, day: 12) // 周一
        let listedSubject = SubjectBo(id: 1, type: .anime, name: "A", nameCn: "作品A")
        let unlistedSubject = SubjectBo(id: 2, type: .anime, name: "B", nameCn: "国创B")
        let farFutureSubject = SubjectBo(id: 3, type: .anime, name: "C", nameCn: "远期C")

        let week = calendarWeek(
            calendar: [1: [CalendarItemBo(subject: listedSubject, watchers: 500)]],
            followed: [
                FollowedWork(
                    subject: unlistedSubject,
                    episodes: [EpisodeBo(id: 201, subjectId: 2, sort: 1, airdate: "2026-10-14")] // 周三（+2 天）
                ),
                FollowedWork(
                    subject: farFutureSubject,
                    episodes: [EpisodeBo(id: 301, subjectId: 3, sort: 1, airdate: "2026-10-20")] // +8 天，不在本周
                ),
            ],
            today: today,
            broadcastStarts: [:]
        )

        XCTAssertEqual(week[1]?.unknown.map(\.subject.id), [1])
        XCTAssertEqual(week[3]?.following.map(\.subject.id), [2])
        XCTAssertEqual(week[3]?.unknown.map(\.subject.id), [2])
        XCTAssertTrue(week.values.flatMap(\.following).allSatisfy { $0.subject.id != 3 })
    }

    func testGaugeAiredCountAndUnwatchedCountCoverReleasedBlankCatalogTrailingOngoingAndFuture() {
        let today = BangumiSite.CalendarDay(year: 2026, month: 11, day: 26)

        // 1. 已完结三次元剧集（subjectDate <= today）且全部单集 airdate 为空：整季视为已播，同时保守的 airedUnwatchedCount 保持 0。
        let darkEpisodes = (1...10).map { idx in
            EpisodeBo(id: 100 + idx, subjectId: 234_191, type: EpisodeType.normal, sort: Double(idx), airdate: "")
        }
        var darkWatched: [Int: EpisodeStatus] = [:]
        for idx in 1...8 {
            darkWatched[100 + idx] = .done
        }
        XCTAssertEqual(
            EpisodeTracking.gaugeAiredCount(episodes: darkEpisodes, subjectDate: "2017-12-01", today: today),
            10
        )
        XCTAssertEqual(
            EpisodeTracking.gaugeAiredCount(episodes: darkEpisodes, subjectDate: "2017-12", today: today),
            10
        )
        XCTAssertEqual(
            EpisodeTracking.gaugeAiredUnwatchedCount(
                episodes: darkEpisodes,
                watchStates: darkWatched,
                subjectDate: "2017-12-01",
                today: today
            ),
            2
        )
        XCTAssertEqual(
            EpisodeTracking.airedUnwatchedCount(episodes: darkEpisodes, watchStates: darkWatched, today: today),
            0
        )
        XCTAssertEqual(
            EpisodeTracking.homeSection(
                subjectType: .real,
                episodes: darkEpisodes,
                watchStates: darkWatched,
                today: today
            ),
            .continue
        )

        // 2. 仅首集填了数年前首播日、后续集留空的归档条目：按每周一集推算已跨过收官日，整季视为已播。
        let ep1OnlyCatalog = (1...10).map { idx in
            EpisodeBo(
                id: 200 + idx,
                subjectId: 2,
                type: EpisodeType.normal,
                sort: Double(idx),
                airdate: idx == 1 ? "2019-04-01" : ""
            )
        }
        let catalogWatched: [Int: EpisodeStatus] = [201: .done, 202: .done, 203: .done]
        XCTAssertEqual(
            EpisodeTracking.gaugeAiredCount(episodes: ep1OnlyCatalog, subjectDate: nil, today: today),
            10
        )
        XCTAssertEqual(
            EpisodeTracking.gaugeAiredUnwatchedCount(
                episodes: ep1OnlyCatalog,
                watchStates: catalogWatched,
                subjectDate: nil,
                today: today
            ),
            7
        )

        // 3. 连载中周播番：前 4 集已播（含第 3 集漏填播出日的中间空洞），第 5..12 集留空但距今不足 8 周 -> 仅前 4 集视为已播。
        let ongoingWeekly = (1...12).map { idx in
            let date: String = switch idx {
            case 1: "2026-11-04"
            case 2: "2026-11-11"
            case 3: ""
            case 4: "2026-11-25"
            default: ""
            }
            return EpisodeBo(id: 300 + idx, subjectId: 3, type: EpisodeType.normal, sort: Double(idx), airdate: date)
        }
        let ongoingWatched: [Int: EpisodeStatus] = [301: .done, 302: .done]
        XCTAssertEqual(
            EpisodeTracking.gaugeAiredCount(episodes: ongoingWeekly, subjectDate: "2026-11-04", today: today),
            4
        )
        XCTAssertEqual(
            EpisodeTracking.gaugeAiredUnwatchedCount(
                episodes: ongoingWeekly,
                watchStates: ongoingWatched,
                subjectDate: "2026-11-04",
                today: today
            ),
            2
        )

        // 4. 未开播未来条目、当月缺具体日或完全无日期条目（单集全部留空）：保持 0 集已播。
        XCTAssertEqual(
            EpisodeTracking.gaugeAiredCount(episodes: darkEpisodes, subjectDate: "2027-04-01", today: today),
            0
        )
        XCTAssertEqual(
            EpisodeTracking.gaugeAiredCount(episodes: darkEpisodes, subjectDate: "2026-11", today: today),
            0
        )
        XCTAssertEqual(
            EpisodeTracking.gaugeAiredCount(episodes: darkEpisodes, subjectDate: nil, today: today),
            0
        )
        XCTAssertEqual(
            EpisodeTracking.gaugeAiredUnwatchedCount(
                episodes: darkEpisodes,
                watchStates: [:],
                subjectDate: "2027-04-01",
                today: today
            ),
            0
        )
    }
}
