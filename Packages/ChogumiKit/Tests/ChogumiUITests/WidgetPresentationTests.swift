import ChogumiModel
import ChogumiUI
import Foundation
import Testing

struct WidgetPresentationTests {
    private static let forbiddenMiddleDots: [Character] = ["\u{00B7}", "\u{2022}", "\u{30FB}", "\u{22C5}", "\u{2219}", "\u{2027}", "\u{FF65}"]

    /// 核心契约测试：同一份本地输入分别喂给「今日」页 `prepareTodaySectionCandidates` 与 `WidgetSnapshotBuilder.build`，
    /// 断言「待看」顺序 100% 一致，杜绝主 App 与小组件各写一套排序口径。
    @Test
    func widgetToWatchOrderMatchesTodayScreenExactly() {
        let today = BangumiSite.CalendarDay(year: 2026, month: 11, day: 25)
        let nowMillis = today.startOfDayMillis + 20 * 3_600_000

        let showA = SubjectBo(id: 101, type: .anime, name: "芙莉莲", nameCn: "葬送的芙莉莲", eps: 12)
        let showB = SubjectBo(id: 102, type: .anime, name: "迷宫饭", nameCn: "迷宫饭", eps: 24)
        let showC = SubjectBo(id: 103, type: .anime, name: "孤独摇滚", nameCn: "孤独摇滚！", eps: 12)
        let showD = SubjectBo(id: 104, type: .real, name: "三次元剧集", nameCn: "三次元剧集", eps: 10)
        let caughtUpShow = SubjectBo(id: 105, type: .anime, name: "已追平番", nameCn: "已追平番", eps: 12)

        let epsA = [
            makeEpisode(id: 1011, subjectId: 101, sort: 1, airdate: "2026-11-18"),
            makeEpisode(id: 1012, subjectId: 101, sort: 2, airdate: "2026-11-24"),
        ]
        let epsB = [
            makeEpisode(id: 1021, subjectId: 102, sort: 1, airdate: "2026-11-10"),
            makeEpisode(id: 1022, subjectId: 102, sort: 2, airdate: "2026-11-17"),
            makeEpisode(id: 1023, subjectId: 102, sort: 3, airdate: "2026-11-25"),
        ]
        let epsC = [
            makeEpisode(id: 1031, subjectId: 103, sort: 1, airdate: "2026-11-15"),
            makeEpisode(id: 1032, subjectId: 103, sort: 2, airdate: "2026-11-22"),
        ]
        let epsD = [
            makeEpisode(id: 1041, subjectId: 104, sort: 1, airdate: "2026-11-20"),
            makeEpisode(id: 1042, subjectId: 104, sort: 2, airdate: "2026-11-25"),
        ]
        let epsCaughtUp = [
            makeEpisode(id: 1051, subjectId: 105, sort: 1, airdate: "2026-11-20"),
            makeEpisode(id: 1052, subjectId: 105, sort: 2, airdate: "2026-11-30"),
        ]

        let homeItems: [HomeProgressItemBo] = [
            HomeProgressItemBo(subject: showA, eps: epsA, updatedAtMillis: nowMillis - 7_200_000),
            HomeProgressItemBo(subject: showB, eps: epsB, updatedAtMillis: nowMillis - 3_600_000),
            HomeProgressItemBo(subject: showC, eps: epsC, updatedAtMillis: nowMillis - 86_400_000),
            HomeProgressItemBo(subject: caughtUpShow, eps: epsCaughtUp, updatedAtMillis: nowMillis - 1_800_000),
        ]
        // showD exists only in collections + cachedEpisodesBySubject (simulates newly marked .doing not yet in /p1/home).
        let collections: [UserCollectionBo] = [
            UserCollectionBo(subjectId: 101, subjectType: .anime, type: .doing, epStatus: 1, updatedAtMillis: nowMillis - 7_200_000, subject: showA),
            UserCollectionBo(subjectId: 102, subjectType: .anime, type: .doing, epStatus: 1, updatedAtMillis: nowMillis - 3_600_000, subject: showB),
            UserCollectionBo(subjectId: 103, subjectType: .anime, type: .doing, epStatus: 0, updatedAtMillis: nowMillis - 86_400_000, subject: showC),
            UserCollectionBo(subjectId: 104, subjectType: .real, type: .doing, epStatus: 1, updatedAtMillis: nowMillis - 600_000, subject: showD),
            UserCollectionBo(subjectId: 105, subjectType: .anime, type: .doing, epStatus: 1, updatedAtMillis: nowMillis - 1_800_000, subject: caughtUpShow),
        ]
        let cachedEpisodesBySubject: [Int: [EpisodeBo]] = [
            104: epsD,
        ]
        let watchStates: [Int: [Int: EpisodeStatus]] = [
            101: [1011: .done],
            102: [1021: .done],
            104: [1041: .done],
            105: [1051: .done],
        ]
        let latestWatchedAt: [Int: Int64] = [
            101: nowMillis - 900_000,
            102: nowMillis - 5_000_000,
        ]

        let todayCandidates = prepareTodaySectionCandidates(
            items: homeItems,
            collections: collections,
            watchStates: watchStates,
            today: today,
            latestWatchedAt: latestWatchedAt,
            broadcastStarts: [:],
            cachedEpisodesBySubject: cachedEpisodesBySubject
        )
        let todayToWatchIds = todayCandidates.toWatch.map(\.card.subject.id)

        let formatters = WidgetSnapshotBuilder.Formatters(
            subjectURL: { "chogumi://open/\(String($0))" },
            titleOf: { $0.displayName },
            episodeLabel: { ChogumiTextFormatting.episodeProgressLabel($0) },
            weekdayLabel: { EpisodeDisplayText.weekdayLabel($0) },
            watchersLabel: { CalendarPresentation.formatCompactWatchers($0) }
        )
        let snapshot = WidgetSnapshotBuilder.build(
            input: WidgetSnapshotBuilder.Input(
                nowMillis: nowMillis,
                account: .signedIn(userId: 1, generation: 1),
                allowNsfw: false,
                accent: .defaultCobalt,
                homeURL: WidgetShared.openAppURLString,
                calendarURL: WidgetShared.openAppURLString,
                homeItems: homeItems,
                collections: collections,
                cachedEpisodesBySubject: cachedEpisodesBySubject,
                watchStates: watchStates,
                latestWatchedAt: latestWatchedAt,
                watchedTodayCount: 2,
                calendar: [:],
                broadcastStarts: [:],
                coverFilesBySubject: [:],
                pendingEpisodes: [],
                failures: []
            ),
            formatters: formatters
        )
        let widgetToWatchIds = snapshot.activeToWatchFrame(atMillis: nowMillis)?.items.map(\.subjectId) ?? []

        #expect(todayToWatchIds.count == 4)
        #expect(widgetToWatchIds == todayToWatchIds)
    }

    @Test
    func largeSliceCapsWholeRowsAndHidesEmptyGroups() {
        let items: [WidgetToWatchItem] = [
            makeToWatchItem(id: 1, group: .airedToday),
            makeToWatchItem(id: 2, group: .airedToday),
            makeToWatchItem(id: 3, group: .backlog),
            makeToWatchItem(id: 4, group: .backlog),
            makeToWatchItem(id: 5, group: .backlog),
            makeToWatchItem(id: 6, group: .backlog),
        ]
        let slice = WidgetToWatchLargeSlice.make(from: items)
        #expect(slice.airedToday.map(\.subjectId) == [1, 2])
        #expect(slice.backlog.map(\.subjectId) == [3, 4, 5])
        #expect(slice.airedToday.count + slice.backlog.count == WidgetLayoutMetrics.toWatchLargeMaxRows)

        let backlogOnly = WidgetToWatchLargeSlice.make(from: items.filter { $0.group == .backlog })
        #expect(backlogOnly.airedToday.isEmpty)
        #expect(backlogOnly.backlog.map(\.subjectId) == [3, 4, 5, 6])
    }

    @Test
    func copyAndThemeAccentBridgeHaveZeroMiddleDotsAndCoverAllPresets() {
        let nowMillis: Int64 = 1_764_590_400_000
        let preview = WidgetAiringPreview(
            subjectId: 1,
            title: "葬送的芙莉莲",
            airAtMillis: nowMillis + 3_600_000,
            timeLabel: "23:00",
            episodeLabel: "第 12 集",
            isNsfw: false,
            routeURL: WidgetShared.openAppURLString
        )
        let airedItem = makeToWatchItem(id: 1, group: .airedToday, airedAtMillis: nowMillis - 1_800_000)
        let backlogItem = makeToWatchItem(id: 2, group: .backlog, backlogCount: 3)

        let strings = [
            WidgetCopy.toWatchDisplayName,
            WidgetCopy.toWatchDescription,
            WidgetCopy.toWatchLabel,
            WidgetCopy.airedTodayHeader,
            WidgetCopy.backlogHeader,
            WidgetCopy.signedOutPrompt,
            WidgetCopy.unreadablePrompt,
            WidgetCopy.emptyTitle,
            WidgetCopy.emptySubtitle,
            WidgetCopy.caughtUpTitle,
            WidgetCopy.authExpiredSubtitle,
            WidgetCopy.failureSubtitle(episodeLabel: "第 12 集", kind: .network),
            WidgetCopy.failureSubtitle(episodeLabel: "第 12 集", kind: .authExpired),
            WidgetCopy.caughtUpNextSubtitle(preview),
            WidgetCopy.largeRowSubtitle(item: airedItem, nowMillis: nowMillis, timeZone: TimeZone(secondsFromGMT: 8 * 3600) ?? .gmt),
            WidgetCopy.largeRowSubtitle(item: backlogItem, nowMillis: nowMillis, timeZone: TimeZone(secondsFromGMT: 8 * 3600) ?? .gmt),
            WidgetCopy.accessoryRectangularHeader(remainingSubjectCount: 4),
            WidgetCopy.markWatchedAccessibilityLabel(title: "芙莉莲", episodeLabel: "第 12 集"),
            WidgetCopy.retryAccessibilityLabel(title: "芙莉莲", episodeLabel: "第 12 集"),
        ]

        for text in strings {
            #expect(!text.isEmpty)
            for dot in Self.forbiddenMiddleDots {
                #expect(!text.contains(dot))
            }
        }

        #expect(WidgetCopy.failureSubtitle(episodeLabel: "第 12 集", kind: .network) == "第 12 集没同步上，点圈重试")
        #expect(WidgetCopy.failureSubtitle(episodeLabel: "第 12 集", kind: .authExpired) == "登录已过期，打开 Chogumi")
        #expect(WidgetCopy.caughtUpNextSubtitle(preview) == "下一话 23:00 葬送的芙莉莲 第 12 集")
        #expect(WidgetCopy.accessoryRectangularHeader(remainingSubjectCount: 3) == "待看 3 部")

        for preset in ThemePreset.allCases {
            let palette = ChogumiThemePalette.preset(preset)
            let pair = WidgetLayoutMetrics.accentPair(from: palette)
            #expect(pair.light.opacity > 0.9)
            #expect(pair.dark.opacity > 0.9)
            #expect(pair.onLight.opacity > 0.9)
            #expect(pair.onDark.opacity > 0.9)
        }
    }

    @Test
    func checkControlHitTargetPaddingCentersCircleAndPreservesLayoutBudget() {
        // W1 check hit target expands vertically to row height and absorbs trailing HStack gap without shifting Link start.
        #expect(WidgetLayoutMetrics.checkHitWidth == WidgetLayoutMetrics.rowSeparatorLeadingInset)
        #expect(WidgetLayoutMetrics.checkHitWidth > WidgetLayoutMetrics.checkCircleSide)
        #expect(WidgetLayoutMetrics.checkHitHeight(compact: true) == WidgetLayoutMetrics.rowMinHeightCompact)
        #expect(WidgetLayoutMetrics.checkHitHeight(compact: false) == WidgetLayoutMetrics.rowMinHeightRegular)
        #expect(WidgetLayoutMetrics.checkHitHeight(compact: true) > WidgetLayoutMetrics.checkCircleSide)
        #expect(WidgetLayoutMetrics.checkHitHeight(compact: false) > WidgetLayoutMetrics.checkCircleSide)

        // Padding insets vertically center the visual circle inside the row hit box (avoiding top-aligned archived bounds).
        let compactVertical = WidgetLayoutMetrics.checkVerticalPadding(compact: true)
        let regularVertical = WidgetLayoutMetrics.checkVerticalPadding(compact: false)
        let trailing = WidgetLayoutMetrics.checkTrailingPadding
        #expect(compactVertical == 7)
        #expect(regularVertical == 10)
        #expect(trailing == 8)
        #expect(WidgetLayoutMetrics.checkCircleSide + 2 * compactVertical == WidgetLayoutMetrics.checkHitHeight(compact: true))
        #expect(WidgetLayoutMetrics.checkCircleSide + 2 * regularVertical == WidgetLayoutMetrics.checkHitHeight(compact: false))
        #expect(WidgetLayoutMetrics.checkCircleSide + trailing == WidgetLayoutMetrics.checkHitWidth)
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

    private func makeToWatchItem(
        id: Int,
        group: WidgetToWatchGroup,
        airedAtMillis: Int64? = nil,
        backlogCount: Int = 1
    ) -> WidgetToWatchItem {
        WidgetToWatchItem(
            subjectId: id,
            title: "作品 \(id)",
            episodeId: id * 10,
            episodeLabel: "第 1 集",
            group: group,
            airedAtMillis: airedAtMillis,
            backlogCount: backlogCount,
            watchedCount: 0,
            totalCount: 12,
            coverFile: nil,
            isNsfw: false,
            routeURL: WidgetShared.openAppURLString
        )
    }
}
