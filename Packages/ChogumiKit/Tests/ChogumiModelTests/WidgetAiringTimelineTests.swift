import ChogumiModel
import Foundation
import Testing

struct WidgetAiringTimelineTests {
    @Test
    func planIncludesNowFutureAiringBoundariesAndFourAMRollovers() {
        // 2026-12-05 (Saturday, isoWeekday == 6), 21:00 Beijing time.
        let sat = BangumiSite.CalendarDay(year: 2026, month: 12, day: 5)
        let sun = sat.addingDays(1)
        let mon = sat.addingDays(2)

        let nowMillis = sat.startOfDayMillis + 21 * 3_600_000
        let pastMillis = sat.startOfDayMillis + 19 * 3_600_000
        let sat2300 = sat.startOfDayMillis + 23 * 3_600_000
        let sat2430 = sat.startOfDayMillis + 24 * 3_600_000 + 30 * 60_000 // 00:30 Sunday Beijing, still Sat airing day
        let sunFourAM = WidgetAiringTimelinePlanner.airingDayStartMillis(for: sun)
        let sun2200 = sun.startOfDayMillis + 22 * 3_600_000
        let monFourAM = WidgetAiringTimelinePlanner.airingDayStartMillis(for: mon)

        let untimedFallbackMillis = sat.startOfDayMillis + 22 * 3_600_000 // Synthetic future millis on untimed entry must be ignored.

        let days: [WidgetAiringDay] = [
            WidgetAiringDay(
                day: sat,
                weekdayLabel: "周六",
                dayNumber: sat.day,
                entries: [
                    makeEntry(id: 1, airAtMillis: pastMillis, timeLabel: "19:00", isFollowed: true),
                    makeEntry(id: 2, airAtMillis: sat2300, timeLabel: "23:00", isFollowed: true),
                    makeEntry(id: 3, airAtMillis: sat2300, timeLabel: "23:00", isFollowed: false), // Duplicate timestamp deduplicated.
                    makeEntry(id: 4, airAtMillis: untimedFallbackMillis, timeLabel: "", isFollowed: false), // Untimed ignored.
                    makeEntry(id: 5, airAtMillis: sat2430, timeLabel: "24:30", isFollowed: true),
                ]
            ),
            WidgetAiringDay(
                day: sun,
                weekdayLabel: "周日",
                dayNumber: sun.day,
                entries: [
                    makeEntry(id: 6, airAtMillis: sun2200, timeLabel: "22:00", isFollowed: true),
                ]
            ),
        ]

        let plan = WidgetAiringTimelinePlanner.plan(airingDays: days, nowMillis: nowMillis)
        #expect(plan.entryTimestampsMillis == [
            nowMillis,
            sat2300,
            sat2430,
            sunFourAM,
            sun2200,
            monFourAM,
        ])
        #expect(plan.reloadAtMillis == monFourAM)
    }

    @Test
    func planFallsBackToSixHourReloadWhenNoFutureTimestampsExist() {
        let nowMillis: Int64 = 1_764_590_400_000

        let emptyPlan = WidgetAiringTimelinePlanner.plan(airingDays: [], nowMillis: nowMillis)
        #expect(emptyPlan.entryTimestampsMillis == [nowMillis])
        #expect(emptyPlan.reloadAtMillis == nowMillis + WidgetAiringTimelinePlanner.defaultReloadIntervalMillis)

        // Stale snapshot whose days and post-last-day rollover are all strictly in the past.
        let oldDay = BangumiSite.CalendarDay(year: 2025, month: 1, day: 1)
        let staleDays = [
            WidgetAiringDay(
                day: oldDay,
                weekdayLabel: "周三",
                dayNumber: oldDay.day,
                entries: [
                    makeEntry(id: 10, airAtMillis: oldDay.startOfDayMillis + 23 * 3_600_000, timeLabel: "23:00", isFollowed: true),
                ]
            ),
        ]
        let stalePlan = WidgetAiringTimelinePlanner.plan(airingDays: staleDays, nowMillis: nowMillis)
        #expect(stalePlan.entryTimestampsMillis == [nowMillis])
        #expect(stalePlan.reloadAtMillis == nowMillis + WidgetAiringTimelinePlanner.defaultReloadIntervalMillis)
    }

    @Test
    func planRespectsMaxEntriesCapAndReloadsAtCappedLastEntry() {
        let sat = BangumiSite.CalendarDay(year: 2026, month: 12, day: 5)
        let nowMillis = sat.startOfDayMillis + 10 * 3_600_000

        let entries: [WidgetAiringEntry] = (1...10).map { offset in
            makeEntry(
                id: offset,
                airAtMillis: nowMillis + Int64(offset) * 1_800_000,
                timeLabel: "\(String(10 + offset)):00",
                isFollowed: false
            )
        }
        let days = [WidgetAiringDay(day: sat, weekdayLabel: "周六", dayNumber: sat.day, entries: entries)]

        let plan = WidgetAiringTimelinePlanner.plan(airingDays: days, nowMillis: nowMillis, maxEntries: 4)
        #expect(plan.entryTimestampsMillis.count == 4)
        #expect(plan.entryTimestampsMillis.first == nowMillis)
        #expect(plan.reloadAtMillis == plan.entryTimestampsMillis.last)
        #expect(plan.reloadAtMillis == nowMillis + 3 * 1_800_000)
    }

    @Test
    func activeAiringDayAndIsAiredHonorBeijingFourAMRolloverAndUntimedEntries() {
        let sat = BangumiSite.CalendarDay(year: 2026, month: 12, day: 5)
        let sun = sat.addingDays(1)
        let sun0359 = sun.startOfDayMillis + (3 * 60 + 59) * 60_000
        let sun0400 = WidgetAiringTimelinePlanner.airingDayStartMillis(for: sun)
        let sat2300 = sat.startOfDayMillis + 23 * 3_600_000

        let timedEntry = makeEntry(id: 1, airAtMillis: sat2300, timeLabel: "23:00", isFollowed: true)
        let untimedEntry = makeEntry(id: 2, airAtMillis: sat2300, timeLabel: "", isFollowed: false)

        let satDay = WidgetAiringDay(day: sat, weekdayLabel: "周六", dayNumber: sat.day, entries: [timedEntry, untimedEntry])
        let sunDay = WidgetAiringDay(day: sun, weekdayLabel: "周日", dayNumber: sun.day, entries: [])

        #expect(WidgetAiringTimelinePlanner.activeAiringDay(in: [satDay, sunDay], atMillis: sun0359) == satDay)
        #expect(WidgetAiringTimelinePlanner.activeAiringDay(in: [satDay, sunDay], atMillis: sun0400) == sunDay)

        #expect(timedEntry.hasKnownTime)
        #expect(!timedEntry.isAired(atMillis: sat2300 - 1))
        #expect(timedEntry.isAired(atMillis: sat2300))
        #expect(timedEntry.isAired(atMillis: sat2300 + 60_000))

        #expect(!untimedEntry.hasKnownTime)
        #expect(!untimedEntry.isAired(atMillis: sat2300 + 60_000))
    }

    @Test
    func snapshotReloadDiffIsolatesAiringKindFromUnrelatedToWatchUpdates() {
        let sat = BangumiSite.CalendarDay(year: 2026, month: 12, day: 5)
        let nowMillis = sat.startOfDayMillis + 20 * 3_600_000
        let air2300 = sat.startOfDayMillis + 23 * 3_600_000

        let base = WidgetSnapshot(
            generatedAtMillis: nowMillis,
            account: .signedIn(userId: 1, generation: 1),
            accent: .defaultCobalt,
            homeURL: WidgetShared.openAppURLString,
            calendarURL: WidgetShared.openAppURLString,
            toWatchFrames: [
                WidgetToWatchFrame(
                    validFromMillis: nowMillis,
                    items: [],
                    remainingEpisodes: 0,
                    watchedTodayCount: 0,
                    hasAnyDoingSubjects: true
                ),
            ],
            airingDays: [
                WidgetAiringDay(
                    day: sat,
                    weekdayLabel: "周六",
                    dayNumber: sat.day,
                    entries: [makeEntry(id: 100, airAtMillis: air2300, timeLabel: "23:00", isFollowed: true)]
                ),
            ],
            continueCandidates: [],
            pendingEpisodes: [],
            failures: []
        )

        // Marking a to-watch episode pending must not trigger an unnecessary airing widget reload.
        let pendingOnly = base.markingPending(subjectId: 999, episodeId: 1234)
        #expect(pendingOnly.hasSameAiringContent(as: base))
        #expect(!pendingOnly.changedReloadKinds(comparedTo: base).contains(WidgetShared.airingKind))

        // Changing airingDays must trigger WidgetShared.airingKind reload.
        var airingUpdated = base
        airingUpdated.airingDays = [
            WidgetAiringDay(
                day: sat,
                weekdayLabel: "周六",
                dayNumber: sat.day,
                entries: [makeEntry(id: 100, airAtMillis: air2300 + 1_800_000, timeLabel: "23:30", isFollowed: true)]
            ),
        ]
        #expect(!airingUpdated.hasSameAiringContent(as: base))
        #expect(airingUpdated.changedReloadKinds(comparedTo: base) == [WidgetShared.airingKind])
    }

    private func makeEntry(
        id: Int,
        airAtMillis: Int64,
        timeLabel: String,
        isFollowed: Bool
    ) -> WidgetAiringEntry {
        WidgetAiringEntry(
            subjectId: id,
            title: "作品 \(String(id))",
            airAtMillis: airAtMillis,
            timeLabel: timeLabel,
            isFollowed: isFollowed,
            episodeId: isFollowed ? id * 10 : nil,
            episodeLabel: isFollowed ? "第 1 集" : nil,
            watchersLabel: "1.2K 在看",
            isNsfw: false,
            routeURL: WidgetShared.openAppURLString
        )
    }
}
