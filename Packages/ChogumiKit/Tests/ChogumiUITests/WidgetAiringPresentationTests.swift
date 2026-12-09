import ChogumiModel
import ChogumiUI
import Foundation
import Testing

struct WidgetAiringPresentationTests {
    private static let forbiddenMiddleDots: [Character] = [
        "\u{00B7}", "\u{2022}", "\u{30FB}", "\u{22C5}", "\u{2219}", "\u{2027}", "\u{FF65}",
    ]

    @Test
    func smallSelectionPrioritizesNextUnairedFollowedWithCountdownAndNeverProducesNegativeCountdown() {
        let sat = BangumiSite.CalendarDay(year: 2026, month: 12, day: 5)
        let t1930 = sat.startOfDayMillis + (19 * 60 + 30) * 60_000
        let t2101 = sat.startOfDayMillis + (21 * 60 + 1) * 60_000
        let t2300 = sat.startOfDayMillis + 23 * 3_600_000
        let t2330 = sat.startOfDayMillis + (23 * 60 + 30) * 60_000
        let t2345 = sat.startOfDayMillis + (23 * 60 + 45) * 60_000

        let days = [
            WidgetAiringDay(
                day: sat,
                weekdayLabel: "周六",
                dayNumber: sat.day,
                entries: [
                    makeEntry(id: 1, title: "迷宫饭", airAtMillis: t1930, timeLabel: "19:30", isFollowed: true, episodeLabel: "第 21 集"),
                    makeEntry(id: 2, title: "葬送的芙莉莲", airAtMillis: t2300, timeLabel: "23:00", isFollowed: true, episodeLabel: "第 12 集"),
                    makeEntry(id: 3, title: "药屋少女的呢喃", airAtMillis: t1930 - 3_600_000, timeLabel: "18:30", isFollowed: false, watchersLabel: "3.2K"),
                    makeEntry(id: 4, title: "咒术回战", airAtMillis: t2330, timeLabel: "23:30", isFollowed: false, watchersLabel: "2.8K"),
                ]
            ),
        ]

        // At 21:01: Small picks unaired followed 23:00 (with live countdown) + next entry 23:30 (neutral, no countdown).
        let at2101 = WidgetAiringPresentation.project(
            airingDays: days,
            isSignedIn: true,
            nowMillis: t2101,
            calendarURL: WidgetShared.openAppURLString
        )
        #expect(at2101.smallRows.map(\.entry.subjectId) == [2, 4])
        #expect(at2101.smallRows[0].isFollowed)
        #expect(!at2101.smallRows[0].isAired)
        #expect(at2101.smallRows[0].countdownRange != nil)
        if let range = at2101.smallRows[0].countdownRange {
            #expect(range.lowerBound < range.upperBound)
            #expect(range.upperBound == Date(timeIntervalSince1970: Double(t2300) / 1000.0))
        }
        #expect(!at2101.smallRows[1].isFollowed)
        #expect(at2101.smallRows[1].countdownRange == nil)
        #expect(at2101.smallRows[1].smallStaticSubtitle == "23:30")

        // Exactly at 23:00: entry 2 switches to aired (no countdown!) and only 23:30 remains upcoming.
        let at2300 = WidgetAiringPresentation.project(
            airingDays: days,
            isSignedIn: true,
            nowMillis: t2300,
            calendarURL: WidgetShared.openAppURLString
        )
        #expect(at2300.smallRows.map(\.entry.subjectId) == [4])
        #expect(at2300.smallRows[0].countdownRange == nil)
        #expect(at2300.mediumRows.first(where: { $0.entry.subjectId == 2 })?.isAired == true)
        #expect(at2300.mediumRows.first(where: { $0.entry.subjectId == 2 })?.countdownRange == nil)

        // At 23:45 (all aired): Small falls back to dimmed aired entries (followed first), zero negative countdowns.
        let at2345 = WidgetAiringPresentation.project(
            airingDays: days,
            isSignedIn: true,
            nowMillis: t2345,
            calendarURL: WidgetShared.openAppURLString
        )
        #expect(at2345.smallRows.map(\.entry.subjectId) == [1, 2])
        #expect(at2345.smallRows.allSatisfy { $0.isAired && $0.countdownRange == nil })
        #expect(at2345.smallRows[0].smallStaticSubtitle == "19:30")
        #expect(at2345.smallRows[1].smallStaticSubtitle == "23:00")
    }

    @Test
    func mediumAndLargeOrderFollowedFirstCapRowsDimAiredAndAdvanceCountdown() {
        let sat = BangumiSite.CalendarDay(year: 2026, month: 12, day: 5)
        let t2100 = sat.startOfDayMillis + 21 * 3_600_000
        let t2200 = sat.startOfDayMillis + 22 * 3_600_000
        let t2300 = sat.startOfDayMillis + 23 * 3_600_000
        let t2330 = sat.startOfDayMillis + (23 * 60 + 30) * 60_000

        let days = [
            WidgetAiringDay(
                day: sat,
                weekdayLabel: "周六",
                dayNumber: sat.day,
                entries: [
                    // Deliberately unsorted to verify defensive sorting.
                    makeEntry(id: 5, title: "未定热门", airAtMillis: sat.startOfDayMillis + 12 * 3_600_000, timeLabel: "", isFollowed: false, watchersLabel: "900"),
                    makeEntry(id: 4, title: "热门晚播", airAtMillis: t2330, timeLabel: "23:30", isFollowed: false, watchersLabel: "2.8K"),
                    makeEntry(id: 3, title: "热门早播", airAtMillis: t2100 - 3_600_000, timeLabel: "20:00", isFollowed: false, watchersLabel: "3.2K"),
                    makeEntry(id: 2, title: "在看第二部", airAtMillis: t2300, timeLabel: "23:00", isFollowed: true, episodeLabel: "第 12 集"),
                    makeEntry(id: 1, title: "在看第一部", airAtMillis: t2200, timeLabel: "22:00", isFollowed: true, episodeLabel: "第 8 集"),
                ]
            ),
        ]

        let beforeFirst = WidgetAiringPresentation.project(
            airingDays: days,
            isSignedIn: true,
            nowMillis: t2100,
            calendarURL: WidgetShared.openAppURLString
        )
        #expect(beforeFirst.weekdayLabel == "周六")
        #expect(beforeFirst.dayNumber == 5)
        #expect(beforeFirst.monthHeader == "12月")
        #expect(beforeFirst.weeklyFollowedSummary == "本周 2 部在看")
        #expect(beforeFirst.mediumSummary == "今天 5 部更新，在看 2 部")

        #expect(beforeFirst.mediumRows.map(\.entry.subjectId) == [1, 2, 3])
        #expect(beforeFirst.largeRows.map(\.entry.subjectId) == [1, 2, 3, 4])

        // Only nearest unaired followed (id 1 at 22:00) gets countdown; id 2 at 23:00 has nil countdown.
        #expect(beforeFirst.largeRows[0].countdownRange != nil)
        #expect(beforeFirst.largeRows[1].countdownRange == nil)
        #expect(beforeFirst.largeRows[2].isAired)
        #expect(beforeFirst.largeRows[2].regularPrefixSubtitle == "20:00 3.2K 在看")
        #expect(beforeFirst.largeRows[3].regularPrefixSubtitle == "23:30 2.8K 在看")

        // After 22:00: id 1 dims and loses countdown; id 2 becomes the new countdown target.
        let afterFirst = WidgetAiringPresentation.project(
            airingDays: days,
            isSignedIn: true,
            nowMillis: t2200,
            calendarURL: WidgetShared.openAppURLString
        )
        #expect(afterFirst.largeRows[0].isAired)
        #expect(afterFirst.largeRows[0].countdownRange == nil)
        #expect(!afterFirst.largeRows[1].isAired)
        #expect(afterFirst.largeRows[1].countdownRange != nil)
    }

    @Test
    func signedOutOmitsFollowedCountsStripsAndCountdownsWhileShowingPublicEntries() {
        let sat = BangumiSite.CalendarDay(year: 2026, month: 12, day: 5)
        let t2100 = sat.startOfDayMillis + 21 * 3_600_000
        let t2300 = sat.startOfDayMillis + 23 * 3_600_000
        let t2330 = sat.startOfDayMillis + (23 * 60 + 30) * 60_000

        let days = [
            WidgetAiringDay(
                day: sat,
                weekdayLabel: "周六",
                dayNumber: sat.day,
                entries: [
                    // Even if an entry carried isFollowed == true, signedOut must treat all entries as public.
                    makeEntry(id: 1, title: "公开热门甲", airAtMillis: t2300, timeLabel: "23:00", isFollowed: true, watchersLabel: "4.1K"),
                    makeEntry(id: 2, title: "公开热门乙", airAtMillis: t2330, timeLabel: "23:30", isFollowed: false, watchersLabel: "2.8K"),
                ]
            ),
        ]

        let projection = WidgetAiringPresentation.project(
            airingDays: days,
            isSignedIn: false,
            nowMillis: t2100,
            calendarURL: WidgetShared.openAppURLString
        )
        #expect(projection.mediumSummary == "今天 2 部更新")
        #expect(projection.weeklyFollowedSummary == nil)
        #expect(projection.followedTodayCount == 0)
        #expect(projection.smallRows.map(\.entry.subjectId) == [1, 2])
        #expect(projection.smallRows.allSatisfy { !$0.isFollowed && $0.countdownRange == nil })
        #expect(projection.mediumRows.allSatisfy { !$0.isFollowed && $0.countdownRange == nil })
        #expect(projection.mediumRows[0].regularPrefixSubtitle == "23:00 4.1K 在看")

        let satCell = projection.weekStrip.first { $0.weekday == 6 }
        #expect(satCell?.isToday == true)
        #expect(satCell?.dots == [.other])

        // Lock screen circular shows next airing time (no countdown when signed out).
        #expect(projection.circular == .time(label: "23:00", destinationURLString: WidgetShared.openAppURLString))
    }

    @Test
    func largeWeekStripAlignsMonThroughSunAcrossMonthBoundaryRolloverAndDotCaps() {
        // 2026-12-02 is Wednesday (isoWeekday == 3); Monday of that ISO week is Nov 30!
        let wed = BangumiSite.CalendarDay(year: 2026, month: 12, day: 2)
        let nowMillis = wed.startOfDayMillis + 20 * 3_600_000

        let airingDays: [WidgetAiringDay] = (0..<7).map { offset in
            let date = wed.addingDays(offset)
            let entries: [WidgetAiringEntry]
            switch date.isoWeekday {
            case 1: // Mon: 0 followed, 2 popular -> 1 neutral dot
                entries = [
                    makeEntry(id: 11, title: "一甲", airAtMillis: date.startOfDayMillis + 22 * 3_600_000, timeLabel: "22:00", isFollowed: false),
                    makeEntry(id: 12, title: "一乙", airAtMillis: date.startOfDayMillis + 23 * 3_600_000, timeLabel: "23:00", isFollowed: false),
                ]
            case 2: // Tue: 1 followed + 1 popular -> 1 accent dot
                entries = [
                    makeEntry(id: 21, title: "二甲", airAtMillis: date.startOfDayMillis + 22 * 3_600_000, timeLabel: "22:00", isFollowed: true),
                    makeEntry(id: 22, title: "二乙", airAtMillis: date.startOfDayMillis + 23 * 3_600_000, timeLabel: "23:00", isFollowed: false),
                ]
            case 3: // Wed: empty -> 0 dots
                entries = []
            case 4: // Thu: 5 followed -> capped at 3 accent dots
                entries = (1...5).map { idx in
                    makeEntry(id: 40 + idx, title: "四\(idx)", airAtMillis: date.startOfDayMillis + 22 * 3_600_000, timeLabel: "22:00", isFollowed: true)
                }
            default:
                entries = []
            }
            return WidgetAiringDay(
                day: date,
                weekdayLabel: EpisodeDisplayText.weekdayLabel(date.isoWeekday),
                dayNumber: date.day,
                entries: entries
            )
        }

        let projection = WidgetAiringPresentation.project(
            airingDays: airingDays,
            isSignedIn: true,
            nowMillis: nowMillis,
            calendarURL: WidgetShared.openAppURLString
        )

        #expect(projection.weekStrip.count == 7)
        #expect(projection.weekStrip.map(\.shortLabel) == ["一", "二", "三", "四", "五", "六", "日"])
        #expect(projection.weekStrip.map(\.dayNumber) == [30, 1, 2, 3, 4, 5, 6])
        #expect(projection.weekStrip.filter(\.isToday).map(\.weekday) == [3])
        #expect(projection.weekStrip[0].dots == [.other])
        #expect(projection.weekStrip[1].dots == [.followed])
        #expect(projection.weekStrip[2].dots.isEmpty)
        #expect(projection.weekStrip[3].dots == [.followed, .followed, .followed])
        #expect(projection.isTodayEmpty)
        #expect(projection.largeRows.isEmpty)

        // Roll forward to Thursday 04:00 Beijing time -> today shifts from Wed (2) to Thu (3).
        let thuFourAM = WidgetAiringTimelinePlanner.airingDayStartMillis(for: wed.addingDays(1))
        let rolled = WidgetAiringPresentation.project(
            airingDays: airingDays,
            isSignedIn: true,
            nowMillis: thuFourAM,
            calendarURL: WidgetShared.openAppURLString
        )
        #expect(rolled.weekdayLabel == "周四")
        #expect(rolled.dayNumber == 3)
        #expect(rolled.weekStrip.filter(\.isToday).map(\.weekday) == [4])
        #expect(rolled.largeRows.count == WidgetAiringLayoutMetrics.largeMaxRows)
    }

    @Test
    func lockScreenProjectionsCoverCircularRectangularInlineAndNsfw() {
        let sat = BangumiSite.CalendarDay(year: 2026, month: 12, day: 5)
        let sun = sat.addingDays(1)
        let t2100 = sat.startOfDayMillis + 21 * 3_600_000
        let t2300 = sat.startOfDayMillis + 23 * 3_600_000
        let sun0930 = sun.startOfDayMillis + (9 * 60 + 30) * 60_000

        let nsfwFollowed = WidgetAiringEntry(
            subjectId: 777,
            title: "限制级作品",
            airAtMillis: t2300,
            timeLabel: "23:00",
            isFollowed: true,
            episodeId: 7771,
            episodeLabel: "第 4 集",
            watchersLabel: "1.2K",
            isNsfw: true,
            routeURL: "chogumi://open/777"
        )
        let sunPopular = WidgetAiringEntry(
            subjectId: 888,
            title: "周日早间番",
            airAtMillis: sun0930,
            timeLabel: "9:30",
            isFollowed: false,
            episodeId: nil,
            episodeLabel: nil,
            watchersLabel: "2.5K",
            isNsfw: false,
            routeURL: "chogumi://open/888"
        )

        let days = [
            WidgetAiringDay(day: sat, weekdayLabel: "周六", dayNumber: sat.day, entries: [nsfwFollowed]),
            WidgetAiringDay(day: sun, weekdayLabel: "周日", dayNumber: sun.day, entries: [sunPopular]),
        ]

        // Before 23:00: circular gets countdown, rectangular/inline get today's featured NSFW entry.
        let active = WidgetAiringPresentation.project(
            airingDays: days,
            isSignedIn: true,
            nowMillis: t2100,
            calendarURL: WidgetShared.openAppURLString
        )
        if case .countdown(let range, let url) = active.circular {
            #expect(range.lowerBound < range.upperBound)
            #expect(url == "chogumi://open/777")
        } else {
            Issue.record("Expected circular countdown for upcoming followed entry")
        }
        #expect(active.featured?.entry.subjectId == 777)
        #expect(active.featured?.entry.isNsfw == true)
        #expect(active.featured?.detailLabel == "第 4 集")
        #expect(
            WidgetAiringCopy.accessoryInlineText(
                title: nsfwFollowed.title,
                timeLabel: nsfwFollowed.timeLabel,
                weekdayLabel: "周六",
                isToday: true
            ) == "23:00 限制级作品"
        )

        // After 23:00: falls forward to Sunday 09:30 (single-digit hour padded to 09:30, watchers fallback for detail).
        let afterSat = WidgetAiringPresentation.project(
            airingDays: days,
            isSignedIn: true,
            nowMillis: t2300 + 60_000,
            calendarURL: WidgetShared.openAppURLString
        )
        #expect(afterSat.circular == .time(label: "09:30", destinationURLString: "chogumi://open/888"))
        #expect(afterSat.featured?.entry.subjectId == 888)
        #expect(afterSat.featured?.isToday == false)
        #expect(afterSat.featured?.detailLabel == "2.5K 在看")
        #expect(
            WidgetAiringCopy.accessoryRectangularHeader(
                timeLabel: "9:30",
                weekdayLabel: "周日",
                isToday: false
            ) == "周日 09:30"
        )
        #expect(
            WidgetAiringCopy.accessoryInlineText(
                title: sunPopular.title,
                timeLabel: "9:30",
                weekdayLabel: "周日",
                isToday: false
            ) == "周日 09:30 周日早间番"
        )

        // Completely empty 7 days -> circular .empty, featured nil.
        let empty = WidgetAiringPresentation.project(
            airingDays: [],
            isSignedIn: true,
            nowMillis: t2100,
            calendarURL: WidgetShared.openAppURLString
        )
        #expect(empty.circular == .empty)
        #expect(empty.featured == nil)
    }

    @Test
    func copyFixturesAndNormalizationHaveZeroMiddleDotsAndMatchContract() {
        #expect(WidgetAiringCopy.normalizedWatchersLabel("2.8K") == "2.8K 在看")
        #expect(WidgetAiringCopy.normalizedWatchersLabel("2.8k 在看") == "2.8k 在看")
        #expect(WidgetAiringCopy.normalizedWatchersLabel("   ") == nil)
        #expect(WidgetAiringCopy.normalizedWatchersLabel(nil) == nil)
        #expect(WidgetAiringCopy.formattedTimeLabel("9:30") == "09:30")
        #expect(WidgetAiringCopy.formattedTimeLabel("23:00") == "23:00")
        #expect(WidgetAiringCopy.formattedTimeLabel("24:30") == "24:30")
        #expect(WidgetAiringCopy.formattedTimeLabel("") == "")

        let fixtures: [(WidgetSnapshot, Int64)] = [
            (
                WidgetAiringPlaceholderFixtures.snapshot(isSignedIn: true, emptyToday: false, allAired: false),
                WidgetAiringPlaceholderFixtures.defaultPreviewNowMillis
            ),
            (
                WidgetAiringPlaceholderFixtures.snapshot(isSignedIn: false, emptyToday: false, allAired: false),
                WidgetAiringPlaceholderFixtures.defaultPreviewNowMillis
            ),
            (
                WidgetAiringPlaceholderFixtures.snapshot(isSignedIn: true, emptyToday: true, allAired: false),
                WidgetAiringPlaceholderFixtures.defaultPreviewNowMillis
            ),
            (
                WidgetAiringPlaceholderFixtures.snapshot(isSignedIn: true, emptyToday: false, allAired: true),
                WidgetAiringPlaceholderFixtures.defaultAllAiredPreviewNowMillis
            ),
        ]

        var allStrings: [String] = [
            WidgetAiringCopy.displayName,
            WidgetAiringCopy.description,
            WidgetAiringCopy.todaySectionHeader,
            WidgetAiringCopy.emptyToday,
            WidgetAiringCopy.untimedHeaderFallback,
            WidgetAiringCopy.countdownJoiner,
            WidgetAiringCopy.countdownSuffix,
            WidgetAiringCopy.monthHeader(month: 12),
            WidgetAiringCopy.mediumSummary(totalCount: 14, followedCount: 2, isSignedIn: true),
            WidgetAiringCopy.mediumSummary(totalCount: 14, followedCount: 0, isSignedIn: false),
        ]
        if let weekly = WidgetAiringCopy.weeklyFollowedSummary(count: 9, isSignedIn: true) {
            allStrings.append(weekly)
        }

        for (snapshot, millis) in fixtures {
            let projection = WidgetAiringPresentation.project(
                airingDays: snapshot.airingDays,
                isSignedIn: snapshot.account.isSignedIn,
                nowMillis: millis,
                calendarURL: snapshot.calendarURL
            )
            #expect(projection.weekStrip.count == 7)
            allStrings.append(projection.weekdayLabel)
            allStrings.append(projection.monthHeader)
            allStrings.append(projection.mediumSummary)
            if let weekly = projection.weeklyFollowedSummary {
                allStrings.append(weekly)
            }
            for row in projection.smallRows + projection.mediumRows + projection.largeRows {
                allStrings.append(row.entry.title)
                allStrings.append(row.smallStaticSubtitle)
                allStrings.append(row.regularPrefixSubtitle)
            }
            if let featured = projection.featured {
                allStrings.append(featured.entry.title)
                if let detail = featured.detailLabel {
                    allStrings.append(detail)
                }
            }
        }

        for text in allStrings {
            for dot in Self.forbiddenMiddleDots {
                #expect(!text.contains(dot))
            }
        }

        // Verify normal fixture has live countdown and all-aired fixture has zero countdowns.
        let normalProjection = WidgetAiringPresentation.project(
            airingDays: fixtures[0].0.airingDays,
            isSignedIn: true,
            nowMillis: fixtures[0].1,
            calendarURL: fixtures[0].0.calendarURL
        )
        #expect(normalProjection.smallRows.first?.countdownRange != nil)

        let allAiredProjection = WidgetAiringPresentation.project(
            airingDays: fixtures[3].0.airingDays,
            isSignedIn: true,
            nowMillis: fixtures[3].1,
            calendarURL: fixtures[3].0.calendarURL
        )
        #expect(!allAiredProjection.smallRows.isEmpty)
        #expect(allAiredProjection.smallRows.allSatisfy { $0.isAired && $0.countdownRange == nil })
        #expect(allAiredProjection.mediumRows.allSatisfy { $0.isAired && $0.countdownRange == nil })
    }

    @Test
    func verticalLayoutBudgetsFitSixPointOneInchWidgetInnerHeightsUnderPingFangSCLineHeights() {
        // Conservative PingFang SC default Dynamic Type line heights (pt).
        let title1Line: CGFloat = 34
        let title2Line: CGFloat = 28
        let headlineLine: CGFloat = 22
        let subheadlineLine: CGFloat = 22
        let footnoteLine: CGFloat = 19
        let captionLine: CGFloat = 17
        let caption2Line: CGFloat = 16

        let smallInnerHeight61: CGFloat = 126 // 158pt - 32pt default content margins
        let smallInnerHeightProMax: CGFloat = 138 // 170pt - 32pt default content margins
        let mediumInnerHeight61: CGFloat = 126
        let largeInnerHeight61: CGFloat = 322 // 354pt - 32pt default content margins

        // Small: 2 compact strips with title2 header must fit 6.1" (126pt); title1 header fits Pro Max (138pt).
        let smallStripHeight = footnoteLine
            + WidgetAiringLayoutMetrics.stripTextSpacingCompact
            + caption2Line
            + 2 * WidgetAiringLayoutMetrics.smallStripVerticalPadding
        let smallTwoStrips = 2 * smallStripHeight + WidgetAiringLayoutMetrics.smallStripSpacing
        let smallTotal61 = caption2Line + title2Line + WidgetAiringLayoutMetrics.smallHeaderBottomSpacing + smallTwoStrips
        let smallTotalProMax = caption2Line + title1Line + WidgetAiringLayoutMetrics.smallHeaderBottomSpacing + smallTwoStrips
        #expect(smallTotal61 <= smallInnerHeight61)
        #expect(smallTotalProMax <= smallInnerHeightProMax)

        // Medium: worst-case 3 followed strips must fit 6.1" (126pt).
        let mediumFollowedStripHeight = footnoteLine
            + WidgetAiringLayoutMetrics.stripTextSpacingCompact
            + captionLine
            + 2 * WidgetAiringLayoutMetrics.mediumStripVerticalPaddingFollowed
        let mediumTotal61 = 3 * mediumFollowedStripHeight + 2 * WidgetAiringLayoutMetrics.mediumStripSpacing
        #expect(mediumTotal61 <= mediumInnerHeight61)

        // Large: header + 7-day week strip + divider + today header + 4 followed strips must fit 6.1" (322pt).
        let weekStripHeight = caption2Line
            + WidgetAiringLayoutMetrics.weekCellVerticalSpacing
            + WidgetAiringLayoutMetrics.weekDayCircleSide
            + WidgetAiringLayoutMetrics.weekCellVerticalSpacing
            + WidgetAiringLayoutMetrics.weekDotRowHeight
        let largeStripHeight = subheadlineLine
            + WidgetAiringLayoutMetrics.stripTextSpacingLarge
            + captionLine
            + 2 * WidgetAiringLayoutMetrics.largeStripVerticalPadding
        let largeTotal61 = headlineLine
            + WidgetAiringLayoutMetrics.largeSectionSpacing
            + weekStripHeight
            + WidgetAiringLayoutMetrics.largeSectionSpacing
            + 1
            + WidgetAiringLayoutMetrics.largeSectionSpacing
            + caption2Line
            + WidgetAiringLayoutMetrics.largeTodayHeaderSpacing
            + 4 * largeStripHeight
            + 3 * WidgetAiringLayoutMetrics.largeStripSpacing
        #expect(largeTotal61 <= largeInnerHeight61)
    }

    private func makeEntry(
        id: Int,
        title: String,
        airAtMillis: Int64,
        timeLabel: String,
        isFollowed: Bool,
        episodeLabel: String? = nil,
        watchersLabel: String? = "1.5K"
    ) -> WidgetAiringEntry {
        WidgetAiringEntry(
            subjectId: id,
            title: title,
            airAtMillis: airAtMillis,
            timeLabel: timeLabel,
            isFollowed: isFollowed,
            episodeId: isFollowed ? id * 10 : nil,
            episodeLabel: episodeLabel,
            watchersLabel: watchersLabel,
            isNsfw: false,
            routeURL: WidgetShared.openAppURLString
        )
    }
}
