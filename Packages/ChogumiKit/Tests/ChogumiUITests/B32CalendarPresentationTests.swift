import ChogumiModel
import SwiftUI
@testable import ChogumiUI
import XCTest

final class B32CalendarPresentationTests: XCTestCase {
    private static let forbiddenMiddleDots: [Character] = ["·", "•", "・", "⋅", "∙", "‧", "･"]

    /// 构造指定北京时间（UTC+8）年月日时分对应的 epoch 毫秒。
    private func makeBeijingMillis(
        year: Int,
        month: Int,
        day: Int,
        hour: Int,
        minute: Int
    ) -> Int64 {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = BangumiSite.bangumiTimeZone
        let date = calendar.date(
            from: DateComponents(
                year: year,
                month: month,
                day: day,
                hour: hour,
                minute: minute,
                second: 0
            )
        )!
        return Int64((date.timeIntervalSince1970 * 1000.0).rounded())
    }

    private func makeSubject(
        id: Int,
        type: SubjectType = .anime,
        name: String,
        ratingScore: Double = 8.4,
        eps: Int? = 12
    ) -> SubjectBo {
        SubjectBo(
            id: id,
            type: type,
            name: name,
            nameCn: name,
            ratingScore: ratingScore,
            eps: eps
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

    private func assertNoMiddleDotsOrCommas(
        in text: String,
        allowChineseFullWidthComma: Bool = false,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        for dot in Self.forbiddenMiddleDots {
            XCTAssertFalse(
                text.contains(dot),
                "字符串包含禁用中点分隔符 '\(dot)'：\(text)",
                file: file,
                line: line
            )
        }
        XCTAssertFalse(
            text.contains(","),
            "字符串包含半角千分位逗号 ','：\(text)",
            file: file,
            line: line
        )
        if !allowChineseFullWidthComma {
            XCTAssertFalse(
                text.contains("，"),
                "单行元信息片段不应含中文逗号：\(text)",
                file: file,
                line: line
            )
        }
    }

    // MARK: - 1. 04:00 放送日切日默认星期与手动选择保持

    func testBroadcastRolloverAtFourAMDefaultsAndPreservesManualWeekdaySelection() {
        // 2026-11-24 为自然日周二：
        // 北京时间 03:59 仍属周一放送日（27:59），04:00 才切换至周二放送日（04:00）。
        let beforeRollover = makeBeijingMillis(year: 2026, month: 11, day: 24, hour: 3, minute: 59)
        let afterRollover = makeBeijingMillis(year: 2026, month: 11, day: 24, hour: 4, minute: 0)

        var selectionBefore = CalendarWeekdaySelection()
        XCTAssertEqual(selectionBefore.resolveInitialIfNeeded(atMillis: beforeRollover), 1)
        XCTAssertEqual(airingNow(atMillis: beforeRollover).minute, AiringMinute(minutes: 27 * 60 + 59))

        let stripBefore = CalendarPresentation.makeDayStrip(
            nowMillis: beforeRollover,
            selectedWeekday: selectionBefore.effectiveWeekday(atMillis: beforeRollover)
        )
        XCTAssertEqual(stripBefore.count, 7)
        XCTAssertEqual(stripBefore.map(\.weekdayLabel), ["周一", "周二", "周三", "周四", "周五", "周六", "周日"])
        XCTAssertEqual(stripBefore[0].dateText, "11/23")
        XCTAssertTrue(stripBefore[0].isToday)
        XCTAssertTrue(stripBefore[0].isSelected)
        XCTAssertFalse(stripBefore[1].isToday)

        // 跨过 04:00 后重新刷新时，今日圆点移至周二，但已锁定的初始选择或用户手动选择不自动跳页。
        XCTAssertEqual(selectionBefore.resolveInitialIfNeeded(atMillis: afterRollover), 1)
        selectionBefore.select(5)
        XCTAssertEqual(selectionBefore.resolveInitialIfNeeded(atMillis: afterRollover), 5)
        selectionBefore.select(0) // 非法星期忽略
        selectionBefore.select(8)
        XCTAssertEqual(selectionBefore.selectedWeekday, 5)

        var selectionAtFourAM = CalendarWeekdaySelection()
        XCTAssertEqual(selectionAtFourAM.resolveInitialIfNeeded(atMillis: afterRollover), 2)
        let stripAfter = CalendarPresentation.makeDayStrip(
            nowMillis: afterRollover,
            selectedWeekday: selectionAtFourAM.effectiveWeekday(atMillis: afterRollover)
        )
        XCTAssertEqual(stripAfter[1].dateText, "11/24")
        XCTAssertTrue(stripAfter[1].isToday)
        XCTAssertTrue(stripAfter[1].isSelected)
    }

    // MARK: - 2. 置顶「我在追」提取、长按待提交叠加与语义胶囊推导

    func testFollowingSectionExtractionAndSemanticPillsAcrossBroadcastTimes() {
        // 2026-11-26（周四）北京时间 22:15
        let nowMillis = makeBeijingMillis(year: 2026, month: 11, day: 26, hour: 22, minute: 15)

        let kurumi = makeSubject(id: 301, name: "FX 战士久留美", ratingScore: 7.9, eps: 12)
        let ranma = makeSubject(id: 302, name: "乱马 1/2 新作篇", ratingScore: 7.8, eps: 12)
        let frieren = makeSubject(id: 303, name: "葬送的芙莉莲 第二季", ratingScore: 8.8, eps: 28)

        // 2026-11-19 为周四：UTC 12:30 = 北京 20:30；UTC 14:00 = 北京 22:00；UTC 15:26 = 北京 23:26
        let broadcasts: [Int: Int64] = [
            301: weeklyBroadcastStart(of: "R/2026-11-19T12:30:00Z/P7D")!,
            302: weeklyBroadcastStart(of: "R/2026-11-19T14:00:00Z/P7D")!,
            303: weeklyBroadcastStart(of: "R/2026-11-19T15:26:00Z/P7D")!,
        ]

        let rawCalendar: [Int: [CalendarItemBo]] = [
            4: [
                CalendarItemBo(subject: kurumi, watchers: 1420),
                CalendarItemBo(subject: ranma, watchers: 980),
                CalendarItemBo(subject: frieren, watchers: 12890),
            ],
        ]

        // 芙莉莲第 9 集 airdate 即为今天 2026-11-26，但当前时刻 22:15 < 23:26，必须显示「今晚待播」而非误判「已播待看」
        let frierenEps = [
            makeEpisode(id: 3031, subjectId: 303, sort: 8, airdate: "2026-11-19"),
            makeEpisode(id: 3032, subjectId: 303, sort: 9, airdate: "2026-11-26"),
        ]
        let kurumiEps = [
            makeEpisode(id: 3011, subjectId: 301, sort: 8, airdate: "2026-11-19"),
            makeEpisode(id: 3012, subjectId: 301, sort: 9, airdate: "2026-11-26"),
        ]

        let localCollections = [
            UserCollectionBo(subjectId: 301, subjectType: .anime, type: .doing, epStatus: 1, subject: kurumi),
            UserCollectionBo(subjectId: 303, subjectType: .anime, type: .doing, epStatus: 1, subject: frieren),
        ]
        let watchStates: [Int: [Int: EpisodeStatus]] = [
            301: [3011: .done],
            303: [3031: .done],
        ]

        // 同时验证无本地章节缓存（空数组）不会阻断按放送表星期回落
        let built = CalendarPresentation.buildWeek(
            rawCalendar: rawCalendar,
            localCollections: localCollections,
            airingEpisodesBySubject: [301: kurumiEps, 302: [], 303: frierenEps],
            fullEpisodesBySubject: [:],
            watchStatesBySubject: watchStates,
            broadcastStarts: broadcasts,
            collectionMarks: CollectionMarks(),
            nowMillis: nowMillis
        )

        let thursdaySections = built.week[4] ?? .empty
        XCTAssertEqual(thursdaySections.following.map(\.subject.id), [301, 303])

        let presentation = CalendarPresentation.makeDayPresentation(
            weekday: 4,
            sections: thursdaySections,
            nowMillis: nowMillis,
            progressCounts: built.progressCounts,
            episodesBySubject: [301: kurumiEps, 303: frierenEps],
            watchStatesBySubject: watchStates,
            showPublicRatings: true
        )

        XCTAssertEqual(presentation.following.count, 2)
        XCTAssertEqual(presentation.following[0].subject.id, 301)
        XCTAssertEqual(presentation.following[0].timeText, "20:30")
        XCTAssertEqual(presentation.following[0].pill, .airedToWatch)
        XCTAssertEqual(presentation.following[0].pill.displayLabel, "已播待看")

        XCTAssertEqual(presentation.following[1].subject.id, 303)
        XCTAssertEqual(presentation.following[1].timeText, "23:26")
        XCTAssertEqual(presentation.following[1].pill, .airingTonight)
        XCTAssertEqual(presentation.following[1].pill.displayLabel, "今晚待播")

        // 长按将 302 标为「在看」（待提交窗口中）并将 301 改标「搁置」时，置顶列表立即同步
        let pendingMarks = CollectionMarks(
            types: [301: .onHold, 303: .doing],
            pending: PendingMark(subjectId: 302, type: .doing, commitAtNanos: 99_999)
        )
        let updated = CalendarPresentation.buildWeek(
            rawCalendar: rawCalendar,
            localCollections: localCollections,
            airingEpisodesBySubject: [303: frierenEps],
            fullEpisodesBySubject: [:],
            watchStatesBySubject: watchStates,
            broadcastStarts: broadcasts,
            collectionMarks: pendingMarks,
            nowMillis: nowMillis
        )
        XCTAssertEqual(updated.week[4]?.following.map(\.subject.id), [302, 303])
    }

    // MARK: - 3. 实时「现在 HH:mm」指针线在今日时刻轴中的精确插槽位置

    func testNowLinePlacementInTodayAndOmissionOnOtherWeekdays() {
        let showEarly = makeSubject(id: 401, name: "早间番剧")
        let showMid = makeSubject(id: 402, name: "晚间番剧")
        let showLate = makeSubject(id: 403, name: "深夜番剧")
        let showUnknown = makeSubject(id: 404, name: "时刻待定番剧")

        let sections = CalendarDaySections(
            following: [],
            slots: [
                AiringSlot(minute: AiringMinute(minutes: 9 * 60 + 30), entries: [
                    CalendarEntry(item: CalendarItemBo(subject: showEarly, watchers: 500), airing: AiringMinute(minutes: 9 * 60 + 30)),
                ]),
                AiringSlot(minute: AiringMinute(minutes: 22 * 60), entries: [
                    CalendarEntry(item: CalendarItemBo(subject: showMid, watchers: 800), airing: AiringMinute(minutes: 22 * 60)),
                ]),
                AiringSlot(minute: AiringMinute(minutes: 25 * 60 + 30), entries: [
                    CalendarEntry(item: CalendarItemBo(subject: showLate, watchers: 1200), airing: AiringMinute(minutes: 25 * 60 + 30)),
                ]),
            ],
            unknown: [
                CalendarEntry(item: CalendarItemBo(subject: showUnknown, watchers: 300), airing: nil),
            ]
        )

        // 场景 A：周四 22:15（位于 22:00 之后、25:30 之前）
        let midNightMillis = makeBeijingMillis(year: 2026, month: 11, day: 26, hour: 22, minute: 15)
        let todayMid = CalendarPresentation.makeDayPresentation(
            weekday: 4,
            sections: sections,
            nowMillis: midNightMillis
        )
        let midIDs = todayMid.timelineNodes.map(\.id)
        XCTAssertEqual(
            midIDs,
            [
                "calendar_entry_401",
                "calendar_entry_402",
                "calendar_now_indicator",
                "calendar_entry_403",
                "calendar_unknown_header",
                "calendar_entry_404",
            ]
        )
        if case .nowIndicator(let timeText, let label) = todayMid.timelineNodes[2] {
            XCTAssertEqual(timeText, "22:15")
            XCTAssertEqual(label, "现在 22:15")
        } else {
            XCTFail("下标 2 应为现在指示线")
        }
        if case .entry(let nextCard) = todayMid.timelineNodes[3] {
            XCTAssertEqual(nextCard.timeTone, .nextUpcoming)
            XCTAssertEqual(nextCard.timeText, "25:30")
        } else {
            XCTFail("下标 3 应为下一待播条目")
        }
        if case .entry(let unknownCard) = todayMid.timelineNodes[5] {
            XCTAssertEqual(unknownCard.timeText, "--:--")
            XCTAssertEqual(unknownCard.timeTone, .unknown)
        } else {
            XCTFail("下标 5 应为未知时刻条目")
        }

        // 场景 B：凌晨 02:30（即周四放送日的 26:30，全部定时番剧已播完，指示线落在最后一个定时槽后、未知时刻前）
        let afterAllTimedMillis = makeBeijingMillis(year: 2026, month: 11, day: 27, hour: 2, minute: 30)
        let todayLate = CalendarPresentation.makeDayPresentation(
            weekday: 4,
            sections: sections,
            nowMillis: afterAllTimedMillis
        )
        XCTAssertEqual(
            todayLate.timelineNodes.map(\.id),
            [
                "calendar_entry_401",
                "calendar_entry_402",
                "calendar_entry_403",
                "calendar_now_indicator",
                "calendar_unknown_header",
                "calendar_entry_404",
            ]
        )
        if case .nowIndicator(_, let label) = todayLate.timelineNodes[3] {
            XCTAssertEqual(label, "现在 26:30")
        } else {
            XCTFail("全部定时槽已播完时指示线应位于未知时刻组之前")
        }

        // 场景 C：查看非今日星期（周五）时不插入「现在」指示线
        let otherDay = CalendarPresentation.makeDayPresentation(
            weekday: 5,
            sections: sections,
            nowMillis: midNightMillis
        )
        XCTAssertFalse(
            otherDay.timelineNodes.contains { node in
                if case .nowIndicator = node { return true }
                return false
            }
        )
    }

    // MARK: - 4. publicRatings 开关门控、千集零逗号与全局零中点断言

    func testPublicRatingsGatingAndZeroMiddleDotZeroCommaFormatting() {
        let nowMillis = makeBeijingMillis(year: 2026, month: 11, day: 29, hour: 9, minute: 0)
        let onePiece = makeSubject(id: 975, name: "航海王", ratingScore: 8.3, eps: 1500)
        let unrated = makeSubject(id: 976, name: "未开分新作", ratingScore: 0.0, eps: 12)

        let onePieceEps = [
            makeEpisode(id: 9751, subjectId: 975, sort: 1126, airdate: "2026-11-22"),
            makeEpisode(id: 9752, subjectId: 975, sort: 1127, airdate: "2026-11-29"),
        ]

        let sections = CalendarDaySections(
            following: [
                CalendarEntry(
                    item: CalendarItemBo(subject: onePiece, watchers: 19650),
                    airing: AiringMinute(minutes: 9 * 60 + 30)
                ),
            ],
            slots: [
                AiringSlot(
                    minute: AiringMinute(minutes: 9 * 60 + 30),
                    entries: [
                        CalendarEntry(
                            item: CalendarItemBo(subject: onePiece, watchers: 19650),
                            airing: AiringMinute(minutes: 9 * 60 + 30)
                        ),
                        CalendarEntry(
                            item: CalendarItemBo(subject: unrated, watchers: 420),
                            airing: AiringMinute(minutes: 9 * 60 + 30)
                        ),
                    ]
                ),
            ],
            unknown: []
        )

        let progressCounts: [Int: ProgressCount] = [
            975: .known(unit: nil, current: 1126, total: 1500),
        ]

        let ratingsShown = CalendarPresentation.makeDayPresentation(
            weekday: 7,
            sections: sections,
            nowMillis: nowMillis,
            progressCounts: progressCounts,
            episodesBySubject: [975: onePieceEps],
            collectionMarks: CollectionMarks(types: [975: .doing]),
            followedSubjectIds: [975],
            showPublicRatings: true
        )

        let entryCardsShown = ratingsShown.timelineNodes.compactMap { node -> CalendarTimelineCardPresentation? in
            if case .entry(let card) = node { return card }
            return nil
        }
        XCTAssertEqual(entryCardsShown.count, 2)
        XCTAssertEqual(entryCardsShown[0].ratingText, "★ 8.3")
        XCTAssertEqual(entryCardsShown[0].collectionBadgeText, "在追")
        XCTAssertTrue(entryCardsShown[0].showsTimeLabel)
        XCTAssertTrue(entryCardsShown[0].primaryMetaParts.contains("第 1127 集"))
        XCTAssertTrue(entryCardsShown[0].primaryMetaParts.contains("1.9W 人在看"))

        // 同槽位第二张卡不重复渲染左侧时刻文字，且 0 分作品不渲染 ★ 0.0
        XCTAssertFalse(entryCardsShown[1].showsTimeLabel)
        XCTAssertTrue(entryCardsShown[1].isContinuationInSlot)
        XCTAssertNil(entryCardsShown[1].ratingText)

        // 关闭 publicRatings 时彻底隐藏所有公共评分
        let ratingsHidden = CalendarPresentation.makeDayPresentation(
            weekday: 7,
            sections: sections,
            nowMillis: nowMillis,
            progressCounts: progressCounts,
            episodesBySubject: [975: onePieceEps],
            collectionMarks: CollectionMarks(types: [975: .doing]),
            followedSubjectIds: [975],
            showPublicRatings: false
        )
        XCTAssertNil(ratingsHidden.following.first?.ratingText)
        for node in ratingsHidden.timelineNodes {
            if case .entry(let card) = node {
                XCTAssertNil(card.ratingText)
            }
        }

        // 全量检查七天条、置顶在追、时间线卡片与无障碍文案零中点分隔符、零千分位逗号
        let strip = CalendarPresentation.makeDayStrip(nowMillis: nowMillis, selectedWeekday: 7)
        for day in strip {
            assertNoMiddleDotsOrCommas(in: day.weekdayLabel)
            assertNoMiddleDotsOrCommas(in: day.dateText)
            assertNoMiddleDotsOrCommas(in: day.accessibilityLabel, allowChineseFullWidthComma: true)
        }
        for item in ratingsShown.following {
            for part in item.metaParts {
                assertNoMiddleDotsOrCommas(in: part)
            }
            assertNoMiddleDotsOrCommas(in: MetaText.joined(item.metaParts))
            assertNoMiddleDotsOrCommas(in: item.accessibilitySummary, allowChineseFullWidthComma: true)
        }
        for card in entryCardsShown {
            var metaParts = card.primaryMetaParts
            if let rating = card.ratingText {
                metaParts.append(rating)
            }
            if let badge = card.collectionBadgeText {
                metaParts.append(badge)
            }
            for part in metaParts {
                assertNoMiddleDotsOrCommas(in: part)
            }
            assertNoMiddleDotsOrCommas(in: MetaText.joined(metaParts))
            assertNoMiddleDotsOrCommas(in: card.accessibilitySummary, allowChineseFullWidthComma: true)
        }
    }

    // MARK: - 5. 整页 PageState 状态机映射

    func testResolveCalendarPageStateCoversAllStates() {
        let nowMillis = makeBeijingMillis(year: 2026, month: 11, day: 26, hour: 20, minute: 0)

        let initState = CalendarPresentation.resolveCalendarPageState(
            sessionState: .initializing,
            weekLoad: .pending,
            selectedWeekday: 4,
            nowMillis: nowMillis
        )
        XCTAssertEqual(initState, .initializing)

        let sessionErrState = CalendarPresentation.resolveCalendarPageState(
            sessionState: .initializationError,
            weekLoad: .pending,
            selectedWeekday: 4,
            nowMillis: nowMillis
        )
        XCTAssertEqual(sessionErrState, .failed(.storage))

        let offlineState = CalendarPresentation.resolveCalendarPageState(
            sessionState: .unauthenticated,
            weekLoad: .failed(.offline),
            selectedWeekday: 4,
            nowMillis: nowMillis
        )
        XCTAssertEqual(offlineState, .offline)

        let outageState = CalendarPresentation.resolveCalendarPageState(
            sessionState: .unauthenticated,
            weekLoad: .failed(.http(status: 503)),
            selectedWeekday: 4,
            nowMillis: nowMillis
        )
        XCTAssertEqual(outageState, .serverUnavailable(.http5xx(status: 503)))

        let emptyWeekState = CalendarPresentation.resolveCalendarPageState(
            sessionState: .unauthenticated,
            weekLoad: .ready([:], fromCache: false),
            selectedWeekday: 4,
            nowMillis: nowMillis
        )
        if case .empty(let copy) = emptyWeekState {
            XCTAssertEqual(copy?.title, "暂无放送时间表")
        } else {
            XCTFail("全周无数据应进入整页空态")
        }

        let sample = makeSubject(id: 501, name: "周五独播番剧")
        let nonEmptyWeek: [Int: CalendarDaySections] = [
            5: CalendarDaySections(
                following: [],
                slots: [],
                unknown: [CalendarEntry(item: CalendarItemBo(subject: sample, watchers: 100), airing: nil)]
            ),
        ]
        let emptyDayState = CalendarPresentation.resolveCalendarPageState(
            sessionState: .unauthenticated,
            weekLoad: .ready(nonEmptyWeek, fromCache: false),
            selectedWeekday: 2,
            nowMillis: nowMillis
        )
        if case .empty(let copy) = emptyDayState {
            XCTAssertEqual(copy?.title, "周二暂无放送安排")
            XCTAssertEqual(copy?.primaryActionTitle, "回到今天")
        } else {
            XCTFail("单日无数据应进入单日空态并提供回到今天动作")
        }
    }

    func testUnresolvedWatchHistoryFallsBackToCollectionEpStatusInsteadOfZero() {
        let nowMillis = makeBeijingMillis(year: 2026, month: 11, day: 26, hour: 22, minute: 15)
        let frieren = makeSubject(id: 303, name: "葬送的芙莉莲 第二季", ratingScore: 8.8, eps: 28)
        let broadcasts: [Int: Int64] = [
            303: weeklyBroadcastStart(of: "R/2026-11-19T15:26:00Z/P7D")!,
        ]
        let rawCalendar: [Int: [CalendarItemBo]] = [
            4: [CalendarItemBo(subject: frieren, watchers: 12_890)],
        ]
        let frierenEps: [EpisodeBo] = (1...8).map { idx in
            makeEpisode(id: 3030 + idx, subjectId: 303, sort: Double(idx), airdate: "2026-11-19")
        } + [
            makeEpisode(id: 3039, subjectId: 303, sort: 9, airdate: "2026-11-26"),
        ]
        let localCollections = [
            UserCollectionBo(subjectId: 303, subjectType: .anime, type: .doing, epStatus: 8, subject: frieren),
        ]

        // 切号后章节列表已缓存但当前账号逐集观看状态尚未落库（watchStatesBySubject 无键），须回退至 epStatus = 8
        let built = CalendarPresentation.buildWeek(
            rawCalendar: rawCalendar,
            localCollections: localCollections,
            airingEpisodesBySubject: [303: frierenEps],
            fullEpisodesBySubject: [:],
            watchStatesBySubject: [:],
            broadcastStarts: broadcasts,
            collectionMarks: CollectionMarks(),
            nowMillis: nowMillis
        )
        XCTAssertEqual(built.progressCounts[303], .known(unit: nil, current: 8, total: 28))

        let presentation = CalendarPresentation.makeDayPresentation(
            weekday: 4,
            sections: built.week[4] ?? .empty,
            nowMillis: nowMillis,
            progressCounts: built.progressCounts,
            episodesBySubject: [303: frierenEps],
            watchStatesBySubject: [:]
        )
        XCTAssertEqual(presentation.following.first?.pill, .airingTonight)
    }

    // MARK: - 6. 高密度单日海报墙分区、七日多列表投影与七日克制色谱验证

    func testGridPartitionFollowingFilterAndWeekBoardProjection() {
        let nowMillis = makeBeijingMillis(year: 2026, month: 11, day: 26, hour: 21, minute: 40)
        let airedShow = makeSubject(id: 601, name: "已播番剧", ratingScore: 8.3)
        let nextShow = makeSubject(id: 602, name: "下一档在追", ratingScore: 9.1)
        let lateShow = makeSubject(id: 603, name: "深夜未收藏", ratingScore: 7.4)
        let unknownShow = makeSubject(id: 604, name: "时刻待定", ratingScore: 7.9)
        let friShow = makeSubject(id: 605, name: "周五新作", ratingScore: 8.1)

        let thursday = CalendarDaySections(
            following: [
                CalendarEntry(item: CalendarItemBo(subject: nextShow, watchers: 48_200), airing: AiringMinute(minutes: 22 * 60)),
            ],
            slots: [
                AiringSlot(minute: AiringMinute(minutes: 19 * 60 + 30), entries: [
                    CalendarEntry(item: CalendarItemBo(subject: airedShow, watchers: 9_840), airing: AiringMinute(minutes: 19 * 60 + 30)),
                ]),
                AiringSlot(minute: AiringMinute(minutes: 22 * 60), entries: [
                    CalendarEntry(item: CalendarItemBo(subject: nextShow, watchers: 48_200), airing: AiringMinute(minutes: 22 * 60)),
                ]),
                AiringSlot(minute: AiringMinute(minutes: 24 * 60), entries: [
                    CalendarEntry(item: CalendarItemBo(subject: lateShow, watchers: 4_120), airing: AiringMinute(minutes: 24 * 60)),
                ]),
            ],
            unknown: [
                CalendarEntry(item: CalendarItemBo(subject: unknownShow, watchers: 5_320), airing: nil),
            ]
        )
        let friday = CalendarDaySections(
            following: [],
            slots: [
                AiringSlot(minute: AiringMinute(minutes: 22 * 60), entries: [
                    CalendarEntry(item: CalendarItemBo(subject: friShow, watchers: 10_210), airing: AiringMinute(minutes: 22 * 60)),
                ]),
            ],
            unknown: []
        )

        let marks = CollectionMarks(types: [602: .doing])
        let day = CalendarPresentation.makeDayPresentation(
            weekday: 4,
            sections: thursday,
            nowMillis: nowMillis,
            collectionMarks: marks,
            followedSubjectIds: [602]
        )

        let fullPartition = CalendarPresentation.partitionDayForGrid(day, onlyFollowing: false)
        XCTAssertEqual(fullPartition.aired.map(\.id), [601])
        XCTAssertEqual(fullPartition.nowIndicator?.label, "现在 21:40")
        XCTAssertEqual(fullPartition.upcoming.map(\.id), [602, 603])
        XCTAssertEqual(fullPartition.upcoming.first?.timeTone, .nextUpcoming)
        XCTAssertEqual(fullPartition.upcoming.first?.watchers, 48_200)
        XCTAssertEqual(fullPartition.unknown.map(\.id), [604])
        XCTAssertEqual(fullPartition.totalVisibleCount, 4)

        let followingPartition = CalendarPresentation.partitionDayForGrid(day, onlyFollowing: true)
        XCTAssertTrue(followingPartition.aired.isEmpty)
        XCTAssertEqual(followingPartition.nowIndicator?.label, "现在 21:40")
        XCTAssertEqual(followingPartition.upcoming.map(\.id), [602])
        XCTAssertTrue(followingPartition.unknown.isEmpty)
        XCTAssertEqual(followingPartition.totalVisibleCount, 1)

        // 七日多列表完整输出 7 天并支持「只看我在追」过滤
        let board = CalendarPresentation.makeWeekBoard(
            week: [4: thursday, 5: friday],
            selectedWeekday: 4,
            nowMillis: nowMillis,
            collectionMarks: marks,
            followedSubjectIds: [602],
            onlyFollowing: false
        )
        XCTAssertEqual(board.count, 7)
        XCTAssertEqual(board.map(\.englishCode), ["MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN"])
        XCTAssertEqual(board.map(\.fullLabel), ["星期一", "星期二", "星期三", "星期四", "星期五", "星期六", "星期日"])
        XCTAssertTrue(board[3].isToday)
        XCTAssertTrue(board[3].isSelected)
        XCTAssertEqual(board[3].entries.map(\.id), [601, 602, 603, 604])
        XCTAssertEqual(board[4].entries.map(\.id), [605])

        let boardFollowing = CalendarPresentation.makeWeekBoard(
            week: [4: thursday, 5: friday],
            selectedWeekday: 4,
            nowMillis: nowMillis,
            collectionMarks: marks,
            followedSubjectIds: [602],
            onlyFollowing: true
        )
        XCTAssertEqual(boardFollowing[3].entries.map(\.id), [602])
        XCTAssertTrue(boardFollowing[4].entries.isEmpty)

        // 检查紧凑格式化与七日标签零中点零逗号
        for col in board {
            assertNoMiddleDotsOrCommas(in: col.fullLabel)
            assertNoMiddleDotsOrCommas(in: col.englishCode)
            assertNoMiddleDotsOrCommas(in: col.dateText)
            assertNoMiddleDotsOrCommas(in: col.countText)
        }
        XCTAssertEqual(CalendarPresentation.formatCompactWatchers(48_200), "4.8W")
        XCTAssertEqual(CalendarPresentation.formatCompactWatchers(420), "420")
        XCTAssertNil(CalendarPresentation.formatCompactWatchers(0))
        XCTAssertEqual(CalendarPresentation.compactFollowingProgressText("看过 9/24"), "9/24")
        XCTAssertEqual(CalendarPresentation.compactFollowingProgressText("第 9 集"), "第 9 集")
        XCTAssertNil(CalendarPresentation.compactFollowingProgressText("   "))
        XCTAssertEqual(CalendarDisplayMode.dayGrid.toggleTargetSymbolName, "square.grid.3x3")
        XCTAssertEqual(CalendarDisplayMode.weekBoard.toggleTargetSymbolName, "square.grid.2x2")
    }

    @MainActor
    func testCalendarSevenWeekdayPaletteDistinctAndScrimPosterTileRenders() throws {
        // 七日克制色谱在浅色与深色模式下均彼此两两不同
        for scheme in [ColorScheme.light, .dark] {
            var env = EnvironmentValues()
            env.colorScheme = scheme
            let accents = (1...7).map { ChogumiCalendarColors.accent(for: $0).resolve(in: env) }
            let inks = (1...7).map { ChogumiCalendarColors.ink(for: $0).resolve(in: env) }
            XCTAssertEqual(Set(accents).count, 7)
            XCTAssertEqual(Set(inks).count, 7)
        }

        // 解耦的 ChogumiScrimPosterTile 在开/关公共评分门控下均可稳定渲染
        let allOn = AppFeatures(community: true, publicRatings: true, coverScores: true, friendMarks: true)
        let ratingsOff = AppFeatures(community: true, publicRatings: false, coverScores: false, friendMarks: false)

        for features in [allOn, ratingsOff] {
            let renderer = ImageRenderer(
                content: ChogumiScrimPosterTile(
                    rawCoverURL: nil,
                    topLeadingText: "22:00",
                    topLeadingDotColor: ChogumiCalendarColors.accent(for: 4),
                    topLeadingBorderColor: ChogumiCalendarColors.accent(for: 4),
                    collectionType: .doing,
                    subjectType: .anime,
                    title: "葬送的芙莉莲 第二季",
                    subtitle: "4.8W",
                    ratingScore: 9.1,
                    features: features,
                    highlightBorderColor: ChogumiCalendarColors.accent(for: 4).opacity(0.58)
                )
                .frame(width: 112)
            )
            renderer.scale = 1.0
            let image = try XCTUnwrap(renderer.cgImage)
            XCTAssertEqual(image.width, 112)
            XCTAssertGreaterThan(image.height, 120)
        }
    }

    @MainActor
    func testWheelPagerScrollStorePersistsAcrossSlotUnmountAndModeSwitch() {
        let store = ChogumiWheelPagerScrollStore<Int>()

        // 1. 首次访问周一（1）默认停靠顶缘
        XCTAssertNil(store.savedOffsetY(for: 1))
        XCTAssertEqual(store.initialScrollPosition(for: 1).edge, .top)

        // 2. 周一挂载、滚动与卸载全过程零 @Observable 失效（杜绝多槽 ScrollToScrollStateRequest 互踩死循环）
        nonisolated(unsafe) var observedInvalidations = 0
        withObservationTracking {
            _ = store.initialScrollPosition(for: 1)
            _ = store.resetAllGeneration
            _ = store.scrollToTopRequest
        } onChange: {
            observedInvalidations += 1
        }

        let monToken1 = store.registerActiveSlot(for: 1)
        store.recordScrolledOffset(360, for: 1, token: monToken1)
        XCTAssertEqual(store.savedOffsetY(for: 1), 360)

        // 3. 切至周三（超出 -1/0/+1 三槽窗口）或切换至七日多列表，周一槽位卸载后重挂初态直接恢复 360pt
        store.unregisterActiveSlot(monToken1, for: 1)
        XCTAssertEqual(store.initialScrollPosition(for: 1).y, 360)
        XCTAssertNil(store.initialScrollPosition(for: 1).edge)
        // 已注销槽位的迟到回调不得覆写已固化偏移
        store.recordScrolledOffset(0, for: 1, token: monToken1)
        XCTAssertEqual(store.savedOffsetY(for: 1), 360)
        XCTAssertEqual(observedInvalidations, 0, "滚动记录与槽位挂载/卸载不得触发 @Observable 视图失效")

        // 4. 周三自身滚动至 180pt 后卸载，互不干扰周一已保存位置
        let wedToken1 = store.registerActiveSlot(for: 3)
        store.recordScrolledOffset(180, for: 3, token: wedToken1)
        store.unregisterActiveSlot(wedToken1, for: 3)
        XCTAssertEqual(store.initialScrollPosition(for: 1).y, 360)
        XCTAssertEqual(store.initialScrollPosition(for: 3).y, 180)
        XCTAssertEqual(observedInvalidations, 0)

        // 5. 返回周一并重新挂载：立即保留 360pt；且旧世代延迟回调无法污染新槽
        let monToken2 = store.registerActiveSlot(for: 1)
        XCTAssertEqual(store.initialScrollPosition(for: 1).y, 360)
        store.recordScrolledOffset(12, for: 1, token: monToken1)
        store.unregisterActiveSlot(monToken1, for: 1)
        XCTAssertEqual(store.savedOffsetY(for: 1), 360)

        // 6. 下拉刷新负偏移与顶缘 <= 1pt 抖动归一化至顶缘，卸载后重挂恢复 ScrollPosition(edge: .top)
        store.recordScrolledOffset(-72, for: 1, token: monToken2)
        XCTAssertNil(store.savedOffsetY(for: 1))
        store.recordScrolledOffset(0.8, for: 1, token: monToken2)
        XCTAssertNil(store.savedOffsetY(for: 1))
        store.unregisterActiveSlot(monToken2, for: 1)
        XCTAssertEqual(store.initialScrollPosition(for: 1).edge, .top)

        // 7. 单槽回顶与全量复位清除历史偏移并通过单向信号通知已挂载槽位复位至 .top
        let thuToken = store.registerActiveSlot(for: 4)
        store.recordScrolledOffset(420, for: 4, token: thuToken)
        store.scrollToTop(for: 4, animated: true)
        XCTAssertNil(store.savedOffsetY(for: 4))
        XCTAssertEqual(store.initialScrollPosition(for: 4).edge, .top)
        XCTAssertEqual(store.scrollToTopRequest?.item, 4)
        XCTAssertEqual(store.scrollToTopRequest?.animated, true)
        XCTAssertEqual(observedInvalidations, 1)

        // 8. 按条件回收历史 epoch 偏移记忆不触发 @Observable 失效，也不影响当前活跃 epoch
        let epoch1Token = store.registerActiveSlot(for: 10)
        store.recordScrolledOffset(220, for: 10, token: epoch1Token)
        store.unregisterActiveSlot(epoch1Token, for: 10)
        let epoch2Token = store.registerActiveSlot(for: 20)
        store.recordScrolledOffset(150, for: 20, token: epoch2Token)
        store.pruneSavedOffsets { $0 < 20 }
        XCTAssertNil(store.savedOffsetY(for: 10))
        XCTAssertEqual(store.savedOffsetY(for: 20), 150)
        XCTAssertEqual(observedInvalidations, 1)

        let prevResetGen = store.resetAllGeneration
        store.resetAll()
        XCTAssertEqual(store.resetAllGeneration, prevResetGen + 1)
        XCTAssertNil(store.savedOffsetY(for: 3))
        XCTAssertEqual(store.initialScrollPosition(for: 3).edge, .top)
        XCTAssertEqual(ChogumiWheelPagerScrollStore<Int>.normalizedOffsetY(.nan), 0)
        XCTAssertEqual(ChogumiWheelPagerScrollStore<Int>.normalizedOffsetY(.infinity), 0)
    }
}
