import ChogumiModel
import Foundation
import Testing

struct SystemNotificationsModelsTests {
    @Test
    func notificationSettingsDefaultsAndTolerantDecoding() throws {
        let defaults = NotificationSettings()
        #expect(!defaults.community)
        #expect(defaults.interval == .minutes15)
        #expect(!defaults.airing)
        #expect(defaults.airingMode == .atAiring)
        #expect(defaults.dailyMinute == 9 * 60)

        #expect(NotificationSettings.dailyMinuteOf(nil) == 9 * 60)
        #expect(NotificationSettings.dailyMinuteOf(-1) == 9 * 60)
        #expect(NotificationSettings.dailyMinuteOf(1440) == 9 * 60)
        #expect(NotificationSettings.dailyMinuteOf(0) == 0)
        #expect(NotificationSettings.dailyMinuteOf(1439) == 1439)

        let rawJSON = """
        {"community":true,"interval":"UNKNOWN_VALUE","airing":true,"airingMode":"BAD","dailyMinute":2000}
        """
        let decoded = try JSONDecoder().decode(NotificationSettings.self, from: Data(rawJSON.utf8))
        #expect(decoded.community)
        #expect(decoded.interval == .minutes15)
        #expect(decoded.airing)
        #expect(decoded.airingMode == .atAiring)
        #expect(decoded.dailyMinute == 9 * 60)
    }

    @Test
    func noticeChannelMapsEveryNoticeKindDeterministically() {
        for kind in NoticeKind.allCases {
            let channel = noticeChannelOf(kind)
            #expect(channel != .message && channel != .airing)
        }
        #expect(noticeChannelOf(.groupPostReply) == .reply)
        #expect(noticeChannelOf(.timelineReply) == .reply)
        #expect(noticeChannelOf(.groupMention) == .mention)
        #expect(noticeChannelOf(.episodeMention) == .mention)
        #expect(noticeChannelOf(.requestFriend) == .friend)
        #expect(noticeChannelOf(.acceptFriend) == .friend)
        #expect(noticeChannelOf(.subjectPatchAccepted) == .other)
        #expect(noticeChannelOf(.unknown) == .other)
    }

    @Test
    func noticeRoundFirstEnableSuppressTruncatedAndDeferredRetry() {
        let n10 = sampleNotice(id: 10)
        let n12 = sampleNotice(id: 12)
        let n15 = sampleNotice(id: 15)

        // First run (baseline == nil): records max id without bursting existing unread notices.
        let first = noticeRoundOf(
            unread: [n10, n12],
            baseline: nil,
            shown: [],
            suppress: false,
            isComplete: true,
            deferred: []
        )
        #expect(first.post.isEmpty)
        #expect(first.cancel.isEmpty)
        #expect(first.baseline == 12)

        // Subsequent round with new id 15 + deferred id 10 + read shown id 8.
        let second = noticeRoundOf(
            unread: [n15, n10],
            baseline: 12,
            shown: [8, 12],
            suppress: false,
            isComplete: true,
            deferred: [10, 9]
        )
        #expect(second.post.map(\.id) == [10, 15])
        #expect(second.cancel == [8, 12])
        #expect(second.baseline == 15)
        #expect(second.deferred == [10])

        // Truncated page (isComplete == false): never cancels shown ids or drops deferred ids by absence.
        let truncated = noticeRoundOf(
            unread: [n15],
            baseline: 12,
            shown: [8, 12],
            suppress: false,
            isComplete: false,
            deferred: [10]
        )
        #expect(truncated.post.map(\.id) == [15])
        #expect(truncated.cancel.isEmpty)
        #expect(truncated.deferred == [10])

        // Foreground suppression advances baseline without posting and clears read shown notices.
        let foreground = noticeRoundOf(
            unread: [n15],
            baseline: 12,
            shown: [10],
            suppress: true,
            isComplete: true,
            deferred: [15]
        )
        #expect(foreground.post.isEmpty)
        #expect(foreground.cancel == [10])
        #expect(foreground.baseline == 15)
        #expect(foreground.deferred.isEmpty)
    }

    @Test
    func messageRoundHandlesZeroInitialForegroundAndIncrease() {
        #expect(messageRoundOf(count: 0, notified: 3, suppress: false) == .cancel)
        #expect(messageRoundOf(count: 2, notified: nil, suppress: false) == .keep)
        #expect(messageRoundOf(count: 5, notified: 2, suppress: true) == .keep)
        #expect(messageRoundOf(count: 2, notified: 2, suppress: false) == .keep)
        #expect(messageRoundOf(count: 1, notified: 2, suppress: false) == .keep)
        #expect(messageRoundOf(count: 4, notified: 2, suppress: false) == .post(count: 4))
    }

    @Test
    func airingRemindersMatchSameDayAndLateNightNextDay() {
        let today = BangumiSite.CalendarDay(year: 2026, month: 12, day: 1) // Tuesday
        let tomorrow = today.addingDays(1)
        let subjectA = SubjectBo(id: 101, type: .anime, name: "Show A", nameCn: "作品A")
        let subjectB = SubjectBo(id: 102, type: .anime, name: "Show B", nameCn: "作品B")
        let epA = EpisodeBo(id: 1001, subjectId: 101, type: 0, name: "", nameCn: "", sort: 8, airdate: today.isoDateString)
        let epB = EpisodeBo(id: 1002, subjectId: 102, type: 0, name: "", nameCn: "", sort: 3, airdate: tomorrow.isoDateString)

        let day = CalendarDaySections(
            following: [
                CalendarEntry(item: CalendarItemBo(subject: subjectA), airing: AiringMinute(minutes: 22 * 60)),
                CalendarEntry(item: CalendarItemBo(subject: subjectB), airing: AiringMinute(minutes: 25 * 60 + 30)),
            ],
            slots: [],
            unknown: []
        )
        let followed = [
            FollowedWork(subject: subjectA, episodes: [epA]),
            FollowedWork(subject: subjectB, episodes: [epB]),
        ]

        let reminders = airingRemindersOf(day: day, followed: followed, date: today)
        #expect(reminders.count == 2)
        #expect(reminders[0].episode?.id == 1001)
        #expect(reminders[1].episode?.id == 1002)

        // Non-late-night entry should NOT match tomorrow's airdate.
        let daytimeDay = CalendarDaySections(
            following: [
                CalendarEntry(item: CalendarItemBo(subject: subjectB), airing: AiringMinute(minutes: 20 * 60)),
            ],
            slots: [],
            unknown: []
        )
        let nonLateNight = airingRemindersOf(day: daytimeDay, followed: followed, date: today)
        #expect(nonLateNight[0].episode == nil)
    }

    @Test
    func airingScheduleHonorsGraceWindowAndPostedDedupe() {
        let date = BangumiSite.CalendarDay(year: 2026, month: 12, day: 1)
        let s1 = SubjectBo(id: 1, type: .anime, name: "Too Old", nameCn: "")
        let s2 = SubjectBo(id: 2, type: .anime, name: "Due Now", nameCn: "")
        let s3 = SubjectBo(id: 3, type: .anime, name: "Already Posted", nameCn: "")
        let s4 = SubjectBo(id: 4, type: .anime, name: "Upcoming", nameCn: "")

        let r1 = AiringReminder(subject: s1, episode: nil, airing: AiringMinute(minutes: 18 * 60))
        let r2 = AiringReminder(subject: s2, episode: nil, airing: AiringMinute(minutes: 19 * 60 + 30))
        let r3 = AiringReminder(subject: s3, episode: nil, airing: AiringMinute(minutes: 19 * 60 + 45))
        let r4 = AiringReminder(subject: s4, episode: nil, airing: AiringMinute(minutes: 21 * 60))

        let nowMillis = airingMillisOf(date: date, minute: AiringMinute(minutes: 20 * 60))
        let schedule = airingScheduleOf(
            reminders: [r4, r1, r3, r2],
            date: date,
            posted: [3],
            nowMillis: nowMillis
        )
        #expect(schedule.due.map(\.subject.id) == [2])
        #expect(schedule.nextMillis == airingMillisOf(date: date, minute: AiringMinute(minutes: 21 * 60)))
    }

    @Test
    func dailyMillisHandlesDstSpringForwardAndFallBack() {
        let ny = TimeZone(identifier: "America/New_York")!
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = ny

        // US DST spring forward: 2026-03-08 is a 23-hour day.
        let beforeSpring = cal.date(from: DateComponents(year: 2026, month: 3, day: 7, hour: 10, minute: 0))!
        let nextSpring = nextDailyMillisOf(
            nowMillis: Int64((beforeSpring.timeIntervalSince1970 * 1000).rounded()),
            minuteOfDay: 9 * 60,
            timeZone: ny
        )
        let nextSpringDate = Date(timeIntervalSince1970: TimeInterval(nextSpring) / 1000.0)
        let springComps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: nextSpringDate)
        #expect(springComps.year == 2026)
        #expect(springComps.month == 3)
        #expect(springComps.day == 8)
        #expect(springComps.hour == 9)
        #expect(springComps.minute == 0)

        // Elapsed hours between 2026-03-07 09:00 and 2026-03-08 09:00 must be 23h, not 24h.
        let prevSpring = lastDailyMillisOf(
            nowMillis: Int64((beforeSpring.timeIntervalSince1970 * 1000).rounded()),
            minuteOfDay: 9 * 60,
            timeZone: ny
        )
        #expect(nextSpring - prevSpring == 23 * 3600 * 1000)

        // US DST fall back: 2026-11-01 is a 25-hour day.
        let beforeFall = cal.date(from: DateComponents(year: 2026, month: 10, day: 31, hour: 10, minute: 0))!
        let prevFall = lastDailyMillisOf(
            nowMillis: Int64((beforeFall.timeIntervalSince1970 * 1000).rounded()),
            minuteOfDay: 9 * 60,
            timeZone: ny
        )
        let nextFall = nextDailyMillisOf(
            nowMillis: Int64((beforeFall.timeIntervalSince1970 * 1000).rounded()),
            minuteOfDay: 9 * 60,
            timeZone: ny
        )
        #expect(nextFall - prevFall == 25 * 3600 * 1000)
    }

    @Test
    func plannedAiringAndDigestFilterWatchedPostedAndEmptyDays() {
        let today = BangumiSite.CalendarDay(year: 2026, month: 12, day: 1) // Tuesday (2)
        let wed = today.addingDays(1) // Wednesday (3)
        let s1 = SubjectBo(id: 10, type: .anime, name: "Watched", nameCn: "已看")
        let s2 = SubjectBo(id: 20, type: .anime, name: "Ready", nameCn: "待看")
        let s3 = SubjectBo(id: 30, type: .anime, name: "Tomorrow", nameCn: "明晚")

        let ep1 = EpisodeBo(id: 101, subjectId: 10, type: 0, name: "", nameCn: "", sort: 1, airdate: today.isoDateString)
        let ep2 = EpisodeBo(id: 201, subjectId: 20, type: 0, name: "", nameCn: "", sort: 4, airdate: today.isoDateString)
        let ep3 = EpisodeBo(id: 301, subjectId: 30, type: 0, name: "", nameCn: "", sort: 2, airdate: wed.isoDateString)

        let week: [Int: CalendarDaySections] = [
            today.isoWeekday: CalendarDaySections(
                following: [
                    CalendarEntry(item: CalendarItemBo(subject: s1), airing: AiringMinute(minutes: 21 * 60)),
                    CalendarEntry(item: CalendarItemBo(subject: s2), airing: AiringMinute(minutes: 22 * 60)),
                ],
                slots: [],
                unknown: []
            ),
            wed.isoWeekday: CalendarDaySections(
                following: [
                    CalendarEntry(item: CalendarItemBo(subject: s3), airing: AiringMinute(minutes: 23 * 60)),
                ],
                slots: [],
                unknown: []
            ),
        ]
        let followed = [
            FollowedWork(subject: s1, episodes: [ep1]),
            FollowedWork(subject: s2, episodes: [ep2]),
            FollowedWork(subject: s3, episodes: [ep3]),
        ]

        let nowMillis = airingMillisOf(date: today, minute: AiringMinute(minutes: 8 * 60))
        let planned = plannedAiringNotifications(
            accountId: 99,
            week: week,
            followed: followed,
            today: today,
            nowMillis: nowMillis,
            postedToday: [],
            watchStatesBySubject: [10: [101: .done], 20: [:], 30: [:]],
            nextEpisodeIdBySubject: [20: 201, 30: 999]
        )
        #expect(planned.map(\.reminder.subject.id) == [20, 30])
        #expect(planned[0].canMarkWatched)
        #expect(!planned[1].canMarkWatched)

        let digests = plannedDailyDigestNotifications(
            accountId: 99,
            week: week,
            followed: followed,
            minuteOfDay: 9 * 60,
            nowMillis: nowMillis,
            timeZone: BangumiSite.bangumiTimeZone,
            postedTodayDate: today,
            postedToday: []
        )
        #expect(digests.map(\.date) == [today, wed])
        #expect(digests[0].reminders.count == 2)
        #expect(digests[1].reminders.count == 1)

        // When today's digest is already recorded as posted, skip today and keep Wednesday.
        let afterPosted = plannedDailyDigestNotifications(
            accountId: 99,
            week: week,
            followed: followed,
            minuteOfDay: 9 * 60,
            nowMillis: nowMillis,
            timeZone: BangumiSite.bangumiTimeZone,
            postedTodayDate: today,
            postedToday: [0]
        )
        #expect(afterPosted.map(\.date) == [wed])
    }

    @Test
    func reconcileAiringPostedIdsDetectsFiredDismissedSchedulesWithoutSuppressingFuturePending() {
        let today = BangumiSite.CalendarDay(year: 2026, month: 12, day: 1)
        let tomorrow = today.addingDays(1)
        let nowMillis = airingMillisOf(date: today, minute: AiringMinute(minutes: 21 * 60 + 20))
        let firedAt2100 = airingMillisOf(date: today, minute: AiringMinute(minutes: 21 * 60))
        let futureAt2300 = airingMillisOf(date: today, minute: AiringMinute(minutes: 23 * 60))
        let tomorrowAt2000 = airingMillisOf(date: tomorrow, minute: AiringMinute(minutes: 20 * 60))

        let scheduled: [ScheduledAiringEntry] = [
            // Fired at 21:00 and dismissed by user (neither in pending nor delivered) -> must be marked posted.
            ScheduledAiringEntry(accountId: 42, dateISO: today.isoDateString, subjectId: 100, fireAtMillis: firedAt2100),
            // Daily digest fired at 21:00 and dismissed -> subjectId 0 must be marked posted.
            ScheduledAiringEntry(accountId: 42, dateISO: today.isoDateString, subjectId: 0, fireAtMillis: firedAt2100),
            // Still scheduled in the future (23:00) and still pending -> must NOT enter effectivePosted or newlyFired.
            ScheduledAiringEntry(accountId: 42, dateISO: today.isoDateString, subjectId: 200, fireAtMillis: futureAt2300),
            // Different account or different date -> ignored.
            ScheduledAiringEntry(accountId: 99, dateISO: today.isoDateString, subjectId: 300, fireAtMillis: firedAt2100),
            ScheduledAiringEntry(accountId: 42, dateISO: tomorrow.isoDateString, subjectId: 400, fireAtMillis: tomorrowAt2000),
        ]

        let result = reconcileAiringPostedIds(
            accountId: 42,
            date: today,
            nowMillis: nowMillis,
            recordedPosted: [50],
            deliveredSubjectIds: [150],
            pendingSubjectIds: [200],
            scheduledEntries: scheduled
        )

        #expect(result.newlyFired == [0, 100, 150])
        #expect(result.effectivePosted == [0, 50, 100, 150])
        #expect(!result.effectivePosted.contains(200))
        #expect(!result.effectivePosted.contains(300))
        #expect(!result.effectivePosted.contains(400))
    }

    private func sampleNotice(id: Int) -> NoticeBo {
        NoticeBo(
            id: id,
            type: 2,
            sender: NoticeSenderBo(id: 7, username: "alice", nickname: "Alice"),
            title: "讨论帖",
            mainId: 42,
            relatedId: 100 + id,
            createdAtMillis: 1_700_000_000_000,
            unread: true
        )
    }

    @Test
    func diffAiringScheduledNotificationsSkipsUnchangedItemsAndUpdatesOnlyDeltas() {
        let triggerA = AiringScheduledTriggerKey(
            year: 2026,
            month: 12,
            day: 5,
            hour: 18,
            minute: 0,
            second: 0,
            timeZoneSecondsFromGMT: 8 * 3600
        )
        let triggerB = AiringScheduledTriggerKey(
            year: 2026,
            month: 12,
            day: 6,
            hour: 23,
            minute: 30,
            second: 0,
            timeZoneSecondsFromGMT: 8 * 3600
        )

        let existingA = AiringScheduledNotificationFingerprint(
            identifier: "chogumi.airing.42.2026-12-05.899",
            title: "名侦探柯南 更新了",
            body: "第 1185 集",
            categoryIdentifier: "chogumi.cat.airing",
            threadIdentifier: "chogumi.thread.airing",
            payloadKey: "airing|42|1|899|",
            trigger: triggerA,
            hasAttachment: true
        )
        let existingB = AiringScheduledNotificationFingerprint(
            identifier: "chogumi.airing.42.2026-12-06.400602",
            title: "葬送的芙莉莲 更新了",
            body: "第 12 集",
            categoryIdentifier: "chogumi.cat.airing.watched",
            threadIdentifier: "chogumi.thread.airing",
            payloadKey: "airing|42|1|400602|12001",
            trigger: triggerB,
            hasAttachment: false
        )
        let existing = [existingA.identifier: existingA, existingB.identifier: existingB]

        // 1. Completely identical schedule produces zero stale removals and zero adds.
        let desiredSame = [
            AiringScheduledNotificationFingerprint(
                identifier: existingA.identifier,
                title: existingA.title,
                body: existingA.body,
                categoryIdentifier: existingA.categoryIdentifier,
                threadIdentifier: existingA.threadIdentifier,
                payloadKey: existingA.payloadKey,
                trigger: existingA.trigger,
                hasAttachment: false
            ),
            AiringScheduledNotificationFingerprint(
                identifier: existingB.identifier,
                title: existingB.title,
                body: existingB.body,
                categoryIdentifier: existingB.categoryIdentifier,
                threadIdentifier: existingB.threadIdentifier,
                payloadKey: existingB.payloadKey,
                trigger: existingB.trigger,
                hasAttachment: false
            ),
        ]
        let noChange = diffAiringScheduledNotifications(existing: existing, desired: desiredSame)
        #expect(noChange.staleIdentifiers.isEmpty)
        #expect(noChange.identifiersToAdd.isEmpty)

        // 2. When requiresAttachment is requested for item B (missing attachment), only B is re-added.
        let missingAttachment = diffAiringScheduledNotifications(
            existing: existing,
            desired: desiredSame,
            requiresAttachmentByIdentifier: [existingA.identifier: true, existingB.identifier: true]
        )
        #expect(missingAttachment.staleIdentifiers.isEmpty)
        #expect(missingAttachment.identifiersToAdd == [existingB.identifier])

        // 3. When only B's category/payload changes (e.g., canMarkWatched flipped) and a stale C exists,
        // A stays untouched, C is removed, and only B is re-added.
        let staleC = AiringScheduledNotificationFingerprint(
            identifier: "chogumi.airing.42.2026-12-07.999",
            title: "旧番",
            body: "第 1 集",
            categoryIdentifier: "chogumi.cat.airing",
            threadIdentifier: "chogumi.thread.airing",
            payloadKey: "airing|42|1|999|",
            trigger: triggerB,
            hasAttachment: true
        )
        var existingWithStale = existing
        existingWithStale[staleC.identifier] = staleC
        let updatedB = AiringScheduledNotificationFingerprint(
            identifier: existingB.identifier,
            title: existingB.title,
            body: existingB.body,
            categoryIdentifier: "chogumi.cat.airing",
            threadIdentifier: existingB.threadIdentifier,
            payloadKey: "airing|42|1|400602|",
            trigger: existingB.trigger,
            hasAttachment: false
        )
        let deltaDiff = diffAiringScheduledNotifications(
            existing: existingWithStale,
            desired: [desiredSame[0], updatedB]
        )
        #expect(deltaDiff.staleIdentifiers == [staleC.identifier])
        #expect(deltaDiff.identifiersToAdd == [existingB.identifier])
    }

    @Test
    func airingWatchChangeAffectsFollowedFiltersUnrelatedSubjects() {
        let followed = [
            FollowedWork(
                subject: SubjectBo(id: 400602, type: .anime, name: "Frieren", nameCn: "葬送的芙莉莲"),
                episodes: []
            ),
        ]
        #expect(!airingWatchChangeAffectsFollowed(changedSubjectIds: [], followed: followed))
        #expect(!airingWatchChangeAffectsFollowed(changedSubjectIds: [899, 975], followed: followed))
        #expect(airingWatchChangeAffectsFollowed(changedSubjectIds: [899, 400602], followed: followed))
    }
}
