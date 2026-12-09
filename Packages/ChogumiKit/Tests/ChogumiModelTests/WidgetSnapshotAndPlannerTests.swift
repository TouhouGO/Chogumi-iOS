import ChogumiModel
import Foundation
import Testing

struct WidgetSnapshotAndPlannerTests {
    private static let sampleFormatters = WidgetSnapshotBuilder.Formatters(
        subjectURL: { "https://example.invalid/subject/\(String($0))" },
        titleOf: { $0.displayName },
        episodeLabel: { sort in
            let rounded = Int(sort)
            return Double(rounded) == sort ? "第 \(String(rounded)) 集" : "第 \(String(sort)) 集"
        },
        weekdayLabel: { weekday in
            let names = ["", "周一", "周二", "周三", "周四", "周五", "周六", "周日"]
            return (1...7).contains(weekday) ? names[weekday] : ""
        },
        watchersLabel: { count in "\(String(count)) 在看" }
    )

    // MARK: - App Group 解析（含侧载重签降级优先级）

    @Test
    func appGroupResolverExtractsProvisioningProfileAndOrdersCandidatesDeterministically() {
        let embeddedPlist = """
        BINARY_CMS_PREFIX<?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>Entitlements</key>
            <dict>
                <key>com.apple.security.application-groups</key>
                <array>
                    <string>group.com.sideload.chogumi</string>
                    <string>invalid-no-prefix</string>
                </array>
            </dict>
        </dict>
        </plist>BINARY_CMS_SUFFIX
        """
        let extracted = WidgetAppGroupResolver.extractProvisioningAppGroups(from: Data(embeddedPlist.utf8))
        #expect(extracted == ["group.com.sideload.chogumi"])

        let candidates = WidgetAppGroupResolver.candidateGroupIdentifiers(
            provisioningProfileData: Data(embeddedPlist.utf8),
            explicitInfoPlistGroups: ["group.com.altstore.chogumi", "group.com.sideload.chogumi"],
            bundleIdentifier: "com.resigned.chogumi.widgets"
        )
        #expect(candidates == [
            "group.com.sideload.chogumi",
            "group.com.altstore.chogumi",
            "group.com.resigned.chogumi",
            WidgetShared.defaultAppGroupId,
        ])

        // Invalid or empty bundle identifiers still fall back cleanly to default App Group.
        let fallbackOnly = WidgetAppGroupResolver.candidateGroupIdentifiers(
            provisioningProfileData: nil,
            explicitInfoPlistGroups: ["", "group."],
            bundleIdentifier: nil
        )
        #expect(fallbackOnly == [WidgetShared.defaultAppGroupId])
    }

    // MARK: - 快照编解码、排序键稳定性与读盘判错

    @Test
    func snapshotCodecRoundTripsDeterministicallyAndRejectsUnknownSchemaVersion() throws {
        let dir = FileManager.default.temporaryDirectory
            .appending(path: "chogumi-widget-codec-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        #expect(WidgetSnapshotCodec.read(from: dir) == .missing)
        #expect(WidgetSnapshotCodec.read(from: nil) == .unreadable)

        let snapshot = sampleSnapshot(nowMillis: 1_764_590_400_000)
        let bytes1 = try WidgetSnapshotCodec.encode(snapshot)
        let bytes2 = try WidgetSnapshotCodec.encode(snapshot)
        #expect(bytes1 == bytes2)

        let wroteFirst = try WidgetSnapshotCodec.writeIfChanged(snapshot, to: dir)
        #expect(wroteFirst)
        let wroteSecond = try WidgetSnapshotCodec.writeIfChanged(snapshot, to: dir)
        #expect(!wroteSecond)

        guard case .loaded(let decoded) = WidgetSnapshotCodec.read(from: dir) else {
            Issue.record("Expected snapshot codec to load persisted file")
            return
        }
        #expect(decoded == snapshot)

        // Unknown schemaVersion must yield `.unreadable` instead of crashing or pretending signedOut.
        let futureVersionJSON = """
        {"schemaVersion":99,"generatedAtMillis":1,"account":{"kind":"signedOut"},"accent":{"light":{"red":0,"green":0,"blue":0,"opacity":1},"dark":{"red":0,"green":0,"blue":0,"opacity":1},"onLight":{"red":1,"green":1,"blue":1,"opacity":1},"onDark":{"red":1,"green":1,"blue":1,"opacity":1}},"homeURL":"chogumi://open","calendarURL":"chogumi://open","toWatchFrames":[],"airingDays":[],"continueCandidates":[],"pendingEpisodes":[],"failures":[]}
        """
        let snapshotURL = dir.appending(path: WidgetShared.snapshotFileName, directoryHint: .notDirectory)
        try Data(futureVersionJSON.utf8).write(to: snapshotURL)
        #expect(WidgetSnapshotCodec.read(from: dir) == .unreadable)

        // Corrupted JSON also yields `.unreadable`.
        try Data("{corrupted".utf8).write(to: snapshotURL)
        #expect(WidgetSnapshotCodec.read(from: dir) == .unreadable)
    }

    // MARK: - 04:00 放送日翻页、开播时刻新帧、帧数上限与次日已看归零

    @Test
    func builderGeneratesAiringAndMidnightFramesRespectingFourAMFlipAndFrameCap() {
        // 2026-12-01 21:00 Asia/Shanghai (Tuesday, isoWeekday == 2).
        let dayDec1 = BangumiSite.CalendarDay(year: 2026, month: 12, day: 1)
        let nowMillis = dayDec1.startOfDayMillis + 21 * 3_600_000
        let broadcastAt2300 = dayDec1.startOfDayMillis + 23 * 3_600_000

        let show = makeSubject(id: 101, name: "芙莉莲", eps: 12)
        let ep1 = makeEpisode(id: 1011, subjectId: 101, sort: 1, airdate: "2026-11-24")
        let ep2 = makeEpisode(id: 1012, subjectId: 101, sort: 2, airdate: "2026-12-01")
        let ep3 = makeEpisode(id: 1013, subjectId: 101, sort: 3, airdate: "2026-12-02")

        let input = WidgetSnapshotBuilder.Input(
            nowMillis: nowMillis,
            account: .signedIn(userId: 7, generation: 1),
            allowNsfw: false,
            accent: .defaultCobalt,
            homeURL: "chogumi://open",
            calendarURL: "chogumi://open",
            homeItems: [HomeProgressItemBo(subject: show, eps: [ep1, ep2, ep3], updatedAtMillis: nowMillis - 1000)],
            collections: [makeCollection(subject: show, epStatus: 1, updatedAtMillis: nowMillis - 1000)],
            cachedEpisodesBySubject: [:],
            watchStates: [101: [1011: .done]],
            latestWatchedAt: [101: nowMillis - 500],
            watchedTodayCount: 3,
            calendar: [
                2: [CalendarItemBo(subject: show, watchers: 1500)],
            ],
            broadcastStarts: [101: broadcastAt2300],
            coverFilesBySubject: [101: "101-thumb.jpg"],
            pendingEpisodes: [],
            failures: []
        )

        let snapshot = WidgetSnapshotBuilder.build(input: input, formatters: Self.sampleFormatters)
        let frameTimes = snapshot.toWatchFrames.map(\.validFromMillis)
        let nextMidnight = dayDec1.addingDays(1).startOfDayMillis
        let nextFourAM = nextMidnight + 4 * 3_600_000

        #expect(frameTimes.contains(nowMillis))
        #expect(frameTimes.contains(broadcastAt2300))
        #expect(frameTimes.contains(nextMidnight))
        #expect(frameTimes.contains(nextFourAM))

        // Before 23:00 (21:00): watchedTodayCount == 3, ep2 already aired by date, airedAtMillis nil until 23:00.
        let frameNow = snapshot.activeToWatchFrame(atMillis: nowMillis)
        #expect(frameNow?.watchedTodayCount == 3)
        #expect(frameNow?.remainingEpisodes == 1)
        #expect(frameNow?.items.first?.group == .airedToday)
        #expect(frameNow?.items.first?.airedAtMillis == nil)

        // At 23:00: same business day (watchedTodayCount still 3), airedAtMillis now recorded.
        let frame2300 = snapshot.activeToWatchFrame(atMillis: broadcastAt2300)
        #expect(frame2300?.watchedTodayCount == 3)
        #expect(frame2300?.items.first?.airedAtMillis == broadcastAt2300)

        // At 00:00 Dec 2: business day advanced -> ep3 becomes aired (remaining == 2), watchedTodayCount resets to 0.
        let frameMidnight = snapshot.activeToWatchFrame(atMillis: nextMidnight)
        #expect(frameMidnight?.watchedTodayCount == 0)
        #expect(frameMidnight?.remainingEpisodes == 2)
        // Still Dec 1 airing day (00:00 < 04:00), so airingDate is Dec 1.
        #expect(airingDate(atMillis: nextMidnight) == dayDec1)

        // At 04:00 Dec 2: airing day flips to Dec 2.
        #expect(airingDate(atMillis: nextFourAM) == dayDec1.addingDays(1))

        // Frame cap: create 15 distinct future broadcast slots in 24h and verify <= 12 frames.
        var manyCalendar: [CalendarItemBo] = []
        var manyCollections: [UserCollectionBo] = []
        var manyCachedEps: [Int: [EpisodeBo]] = [:]
        var manyStarts: [Int: Int64] = [:]
        for idx in 1...15 {
            let sid = 500 + idx
            let subj = makeSubject(id: sid, name: "番剧 \(idx)", eps: 12)
            manyCalendar.append(CalendarItemBo(subject: subj, watchers: 100 + idx))
            manyCollections.append(makeCollection(subject: subj))
            manyCachedEps[sid] = [makeEpisode(id: sid * 10 + 1, subjectId: sid, sort: 1, airdate: "2026-12-01")]
            manyStarts[sid] = dayDec1.startOfDayMillis + Int64(21 * 60 + idx * 10) * 60_000
        }
        let cappedInput = WidgetSnapshotBuilder.Input(
            nowMillis: nowMillis,
            account: .signedIn(userId: 7, generation: 1),
            allowNsfw: false,
            accent: .defaultCobalt,
            homeURL: "chogumi://open",
            calendarURL: "chogumi://open",
            homeItems: [],
            collections: manyCollections,
            cachedEpisodesBySubject: manyCachedEps,
            watchStates: [:],
            latestWatchedAt: [:],
            watchedTodayCount: 0,
            calendar: [2: manyCalendar],
            broadcastStarts: manyStarts,
            coverFilesBySubject: [:],
            pendingEpisodes: [],
            failures: []
        )
        let cappedSnapshot = WidgetSnapshotBuilder.build(input: cappedInput, formatters: Self.sampleFormatters)
        #expect(cappedSnapshot.toWatchFrames.count <= WidgetSnapshotBuilder.maxToWatchFrames)
        #expect(cappedSnapshot.toWatchFrames.count == WidgetSnapshotBuilder.maxToWatchFrames)
    }

    // MARK: - NSFW 过滤与标记、已追平预告、未登录态与过时失败裁剪

    @Test
    func builderEnforcesNsfwVisibilityCaughtUpPreviewSignedOutAndFailurePruning() {
        let dayDec1 = BangumiSite.CalendarDay(year: 2026, month: 12, day: 1)
        let nowMillis = dayDec1.startOfDayMillis + 18 * 3_600_000
        let broadcastAt2300 = dayDec1.startOfDayMillis + 23 * 3_600_000

        let safeShow = makeSubject(id: 201, name: "普通作品", eps: 12, nsfw: false)
        let nsfwShow = makeSubject(id: 202, name: "限制级作品", eps: 12, nsfw: true)
        let safeEp1 = makeEpisode(id: 2011, subjectId: 201, sort: 1, airdate: "2026-11-24")
        let safeEp2 = makeEpisode(id: 2012, subjectId: 201, sort: 2, airdate: "2026-12-02")
        let nsfwEp1 = makeEpisode(id: 2021, subjectId: 202, sort: 1, airdate: "2026-11-24")

        // Case 1: allowNsfw == false -> NSFW completely hidden; safeShow is caught up -> caughtUpNext points to 23:00.
        let hiddenInput = WidgetSnapshotBuilder.Input(
            nowMillis: nowMillis,
            account: .signedIn(userId: 9, generation: 1),
            allowNsfw: false,
            accent: .defaultCobalt,
            homeURL: "chogumi://open",
            calendarURL: "chogumi://open",
            homeItems: [
                HomeProgressItemBo(subject: safeShow, eps: [safeEp1, safeEp2], updatedAtMillis: nowMillis - 100),
                HomeProgressItemBo(subject: nsfwShow, eps: [nsfwEp1], updatedAtMillis: nowMillis - 50),
            ],
            collections: [
                makeCollection(subject: safeShow, epStatus: 1),
                makeCollection(subject: nsfwShow, epStatus: 0),
            ],
            cachedEpisodesBySubject: [:],
            watchStates: [201: [2011: .done]],
            latestWatchedAt: [:],
            watchedTodayCount: 1,
            calendar: [
                2: [
                    CalendarItemBo(subject: safeShow, watchers: 800),
                    CalendarItemBo(subject: nsfwShow, watchers: 900),
                ],
            ],
            broadcastStarts: [201: broadcastAt2300, 202: broadcastAt2300 - 1_800_000],
            coverFilesBySubject: [:],
            pendingEpisodes: [],
            failures: []
        )
        let hiddenSnapshot = WidgetSnapshotBuilder.build(input: hiddenInput, formatters: Self.sampleFormatters)
        let hiddenFrame = hiddenSnapshot.activeToWatchFrame(atMillis: nowMillis)
        #expect(hiddenFrame?.items.isEmpty == true)
        #expect(hiddenFrame?.hasAnyDoingSubjects == true)
        #expect(hiddenFrame?.caughtUpNext?.subjectId == 201)
        #expect(hiddenFrame?.caughtUpNext?.isNsfw == false)
        #expect(hiddenSnapshot.airingDays.flatMap(\.entries).allSatisfy { !$0.isNsfw })

        // Case 2: allowNsfw == true -> NSFW item appears with isNsfw == true; stale failure pruned, active failure kept.
        let activeFailure = WidgetWriteFailure(subjectId: 202, episodeId: 2021, kind: .network, recordedAtMillis: nowMillis)
        let staleFailure = WidgetWriteFailure(subjectId: 202, episodeId: 9999, kind: .network, recordedAtMillis: nowMillis)
        let unrelatedFailure = WidgetWriteFailure(subjectId: 999, episodeId: 1, kind: .other, recordedAtMillis: nowMillis)

        let allowedInput = WidgetSnapshotBuilder.Input(
            nowMillis: nowMillis,
            account: .signedIn(userId: 9, generation: 1),
            allowNsfw: true,
            accent: .defaultCobalt,
            homeURL: "chogumi://open",
            calendarURL: "chogumi://open",
            homeItems: hiddenInput.homeItems,
            collections: hiddenInput.collections,
            cachedEpisodesBySubject: [:],
            watchStates: hiddenInput.watchStates,
            latestWatchedAt: [:],
            watchedTodayCount: 1,
            calendar: hiddenInput.calendar,
            broadcastStarts: hiddenInput.broadcastStarts,
            coverFilesBySubject: [:],
            pendingEpisodes: [
                WidgetPendingEpisode(subjectId: 202, episodeId: 2021),
                WidgetPendingEpisode(subjectId: 202, episodeId: 9999),
                WidgetPendingEpisode(subjectId: 999, episodeId: 1),
            ],
            failures: [activeFailure, staleFailure, unrelatedFailure]
        )
        let allowedSnapshot = WidgetSnapshotBuilder.build(input: allowedInput, formatters: Self.sampleFormatters)
        let allowedFrame = allowedSnapshot.activeToWatchFrame(atMillis: nowMillis)
        #expect(allowedFrame?.items.map(\.subjectId) == [202])
        #expect(allowedFrame?.items.first?.isNsfw == true)
        #expect(allowedSnapshot.failures == [activeFailure])
        #expect(allowedSnapshot.pendingEpisodes == [WidgetPendingEpisode(subjectId: 202, episodeId: 2021)])

        // Case 3: signedOut keeps public airingDays, clears personal toWatchFrames & continueCandidates.
        let signedOutInput = WidgetSnapshotBuilder.Input(
            nowMillis: nowMillis,
            account: .signedOut,
            allowNsfw: false,
            accent: .defaultCobalt,
            homeURL: "chogumi://open",
            calendarURL: "chogumi://open",
            homeItems: hiddenInput.homeItems,
            collections: hiddenInput.collections,
            cachedEpisodesBySubject: [:],
            watchStates: hiddenInput.watchStates,
            latestWatchedAt: [:],
            watchedTodayCount: 1,
            calendar: hiddenInput.calendar,
            broadcastStarts: hiddenInput.broadcastStarts,
            coverFilesBySubject: [:],
            pendingEpisodes: [WidgetPendingEpisode(subjectId: 202, episodeId: 2021)],
            failures: [activeFailure]
        )
        let signedOutSnapshot = WidgetSnapshotBuilder.build(input: signedOutInput, formatters: Self.sampleFormatters)
        #expect(!signedOutSnapshot.account.isSignedIn)
        #expect(signedOutSnapshot.toWatchFrames.isEmpty)
        #expect(signedOutSnapshot.continueCandidates.isEmpty)
        #expect(signedOutSnapshot.pendingEpisodes.isEmpty)
        #expect(signedOutSnapshot.failures.isEmpty)
        #expect(!signedOutSnapshot.airingDays.isEmpty)
        #expect(signedOutSnapshot.airingDays.flatMap(\.entries).allSatisfy { !$0.isFollowed && !$0.isNsfw })
    }

    // MARK: - 勾选意图纯决策器与语义差分刷新范围

    @Test
    func markWatchedPlannerGuardsAccountMismatchStaleTargetAndAuthFailure() {
        let signedOutSession = AccountSession(generation: 1, userId: nil, username: nil, hasToken: false)
        #expect(
            WidgetMarkWatchedPlanner.decide(
                requestedSubjectId: 10,
                requestedEpisodeId: 100,
                requestedUserId: 42,
                currentSession: signedOutSession
            ) == .rebuildOnly
        )

        let otherUserSession = AccountSession(generation: 2, userId: 99, username: "bob", hasToken: true)
        #expect(
            WidgetMarkWatchedPlanner.decide(
                requestedSubjectId: 10,
                requestedEpisodeId: 100,
                requestedUserId: 42,
                currentSession: otherUserSession
            ) == .rebuildOnly
        )

        let matchingSession = AccountSession(generation: 3, userId: 42, username: "alice", hasToken: true)
        #expect(
            WidgetMarkWatchedPlanner.decide(
                requestedSubjectId: 10,
                requestedEpisodeId: 100,
                requestedUserId: 42,
                currentSession: matchingSession
            ) == .advance(subjectId: 10, episodeId: 100, session: matchingSession)
        )

        // Settle: resolve == nil / not dispatched is never recorded as failure.
        #expect(
            WidgetMarkWatchedPlanner.settle(
                subjectId: 10,
                episodeId: 100,
                dispatched: false,
                capturedFailure: nil,
                nowMillis: 1234
            ) == .staleTargetIgnored
        )
        #expect(
            WidgetMarkWatchedPlanner.settle(
                subjectId: 10,
                episodeId: 100,
                dispatched: true,
                capturedFailure: nil,
                nowMillis: 1234
            ) == .succeeded
        )

        // Auth-expired mappings.
        let authFailures: [Failure] = [
            .notLoggedIn,
            .http(status: 401, oauth: .unauthorized),
            .http(status: 400, oauth: .invalidGrant),
            .rejected(.webLoginRequired),
        ]
        for authFailure in authFailures {
            let outcome = WidgetMarkWatchedPlanner.settle(
                subjectId: 10,
                episodeId: 100,
                dispatched: true,
                capturedFailure: authFailure,
                nowMillis: 5678
            )
            #expect(
                outcome == .failed(
                    WidgetWriteFailure(subjectId: 10, episodeId: 100, kind: .authExpired, recordedAtMillis: 5678)
                )
            )
        }

        let networkOutcome = WidgetMarkWatchedPlanner.settle(
            subjectId: 10,
            episodeId: 100,
            dispatched: true,
            capturedFailure: .offline,
            nowMillis: 5678
        )
        #expect(
            networkOutcome == .failed(
                WidgetWriteFailure(subjectId: 10, episodeId: 100, kind: .network, recordedAtMillis: 5678)
            )
        )

        // Semantic diff ignores generatedAtMillis and only reloads affected kinds.
        let snapA = sampleSnapshot(nowMillis: 1_000_000)
        let snapSameContentLater = WidgetSnapshot(
            generatedAtMillis: 2_000_000,
            account: snapA.account,
            accent: snapA.accent,
            homeURL: snapA.homeURL,
            calendarURL: snapA.calendarURL,
            toWatchFrames: snapA.toWatchFrames,
            airingDays: snapA.airingDays,
            continueCandidates: snapA.continueCandidates,
            pendingEpisodes: snapA.pendingEpisodes,
            failures: snapA.failures
        )
        #expect(snapSameContentLater.hasSameSemanticContent(as: snapA))
        #expect(snapSameContentLater.changedReloadKinds(comparedTo: snapA).isEmpty)

        let snapPending = snapA.markingPending(subjectId: 400602, episodeId: 120001)
        #expect(!snapPending.hasSameSemanticContent(as: snapA))
        #expect(snapPending.changedReloadKinds(comparedTo: snapA) == [WidgetShared.toWatchKind, WidgetShared.continueKind])
    }

    @Test
    func semanticEqualityIgnoresFirstFrameRebuildTimeWhilePreservingFutureBoundaries() {
        let dayDec1 = BangumiSite.CalendarDay(year: 2026, month: 12, day: 1)
        let t1 = dayDec1.startOfDayMillis + 20 * 3_600_000
        let t2 = t1 + 60_000
        let air2300 = dayDec1.startOfDayMillis + 23 * 3_600_000

        let show = makeSubject(id: 301, name: "测试番剧", eps: 12)
        let ep1 = makeEpisode(id: 3011, subjectId: 301, sort: 1, airdate: "2026-11-24")
        let ep2 = makeEpisode(id: 3012, subjectId: 301, sort: 2, airdate: "2026-12-01")

        func buildAt(_ now: Int64, broadcastStart: Int64) -> WidgetSnapshot {
            WidgetSnapshotBuilder.build(
                input: WidgetSnapshotBuilder.Input(
                    nowMillis: now,
                    account: .signedIn(userId: 7, generation: 1),
                    allowNsfw: false,
                    accent: .defaultCobalt,
                    homeURL: "chogumi://open",
                    calendarURL: "chogumi://open",
                    homeItems: [HomeProgressItemBo(subject: show, eps: [ep1, ep2], updatedAtMillis: t1 - 5000)],
                    collections: [makeCollection(subject: show, epStatus: 1, updatedAtMillis: t1 - 5000)],
                    cachedEpisodesBySubject: [:],
                    watchStates: [301: [3011: .done]],
                    latestWatchedAt: [:],
                    watchedTodayCount: 1,
                    calendar: [2: [CalendarItemBo(subject: show, watchers: 1000)]],
                    broadcastStarts: [301: broadcastStart],
                    coverFilesBySubject: [:],
                    pendingEpisodes: [],
                    failures: []
                ),
                formatters: Self.sampleFormatters
            )
        }

        let snap1 = buildAt(t1, broadcastStart: air2300)
        let snap2 = buildAt(t2, broadcastStart: air2300)
        #expect(snap1.toWatchFrames.first?.validFromMillis == t1)
        #expect(snap2.toWatchFrames.first?.validFromMillis == t2)
        #expect(snap2.hasSameSemanticContent(as: snap1))
        #expect(snap2.hasSameToWatchContent(as: snap1))
        #expect(snap2.hasSameContinueContent(as: snap1))
        #expect(snap2.changedReloadKinds(comparedTo: snap1).isEmpty)

        // Shifting a future broadcast boundary must be detected as a real timeline change.
        let snapShifted = buildAt(t2, broadcastStart: air2300 + 1_800_000)
        #expect(!snapShifted.hasSameSemanticContent(as: snap1))
        #expect(!snapShifted.hasSameToWatchContent(as: snap1))
        #expect(snapShifted.changedReloadKinds(comparedTo: snap1).contains(WidgetShared.toWatchKind))
    }

    @Test
    func nextBackgroundRefreshDelaySchedulesBeforeLastFrameAndClampsBounds() {
        let nowMillis: Int64 = 1_764_590_400_000
        let hourMillis: Int64 = 3_600_000

        // No future frames -> default 6h delay.
        let singleFrame = sampleSnapshot(nowMillis: nowMillis)
        #expect(singleFrame.nextBackgroundRefreshDelaySeconds(nowMillis: nowMillis) == 6 * 3600)

        // Last future frame 14h ahead -> schedules 2h before (12h).
        let frame14h = WidgetToWatchFrame(
            validFromMillis: nowMillis + 14 * hourMillis,
            items: [],
            remainingEpisodes: 0,
            watchedTodayCount: 0,
            hasAnyDoingSubjects: true,
            caughtUpNext: nil
        )
        let snap14h = WidgetSnapshot(
            generatedAtMillis: nowMillis,
            account: singleFrame.account,
            accent: singleFrame.accent,
            homeURL: singleFrame.homeURL,
            calendarURL: singleFrame.calendarURL,
            toWatchFrames: singleFrame.toWatchFrames + [frame14h],
            airingDays: [],
            continueCandidates: [],
            pendingEpisodes: [],
            failures: []
        )
        #expect(snap14h.nextBackgroundRefreshDelaySeconds(nowMillis: nowMillis) == 12 * 3600)

        // Last future frame only 2h ahead -> clamps to 1h minimum.
        let frame2h = WidgetToWatchFrame(
            validFromMillis: nowMillis + 2 * hourMillis,
            items: [],
            remainingEpisodes: 0,
            watchedTodayCount: 0,
            hasAnyDoingSubjects: true,
            caughtUpNext: nil
        )
        let snap2h = WidgetSnapshot(
            generatedAtMillis: nowMillis,
            account: singleFrame.account,
            accent: singleFrame.accent,
            homeURL: singleFrame.homeURL,
            calendarURL: singleFrame.calendarURL,
            toWatchFrames: singleFrame.toWatchFrames + [frame2h],
            airingDays: [],
            continueCandidates: [],
            pendingEpisodes: [],
            failures: []
        )
        #expect(snap2h.nextBackgroundRefreshDelaySeconds(nowMillis: nowMillis) == 3600)

        // Last future frame 24h ahead -> clamps to 18h maximum.
        let frame24h = WidgetToWatchFrame(
            validFromMillis: nowMillis + 24 * hourMillis,
            items: [],
            remainingEpisodes: 0,
            watchedTodayCount: 0,
            hasAnyDoingSubjects: true,
            caughtUpNext: nil
        )
        let snap24h = WidgetSnapshot(
            generatedAtMillis: nowMillis,
            account: singleFrame.account,
            accent: singleFrame.accent,
            homeURL: singleFrame.homeURL,
            calendarURL: singleFrame.calendarURL,
            toWatchFrames: singleFrame.toWatchFrames + [frame24h],
            airingDays: [],
            continueCandidates: [],
            pendingEpisodes: [],
            failures: []
        )
        #expect(snap24h.nextBackgroundRefreshDelaySeconds(nowMillis: nowMillis) == 18 * 3600)
    }

    @Test
    func pendingEpisodeIsPrunedOnceOptimisticWriteAdvancesToNextEpisode() {
        let dayDec1 = BangumiSite.CalendarDay(year: 2026, month: 12, day: 1)
        let nowMillis = dayDec1.startOfDayMillis + 20 * 3_600_000

        let show = makeSubject(id: 401, name: "多集待看作品", eps: 12)
        let ep1 = makeEpisode(id: 4011, subjectId: 401, sort: 1, airdate: "2026-11-24")
        let ep2 = makeEpisode(id: 4012, subjectId: 401, sort: 2, airdate: "2026-12-01")
        let pendingEp1 = WidgetPendingEpisode(subjectId: 401, episodeId: 4011)

        // Before optimistic DB write: ep1 is still unwatched (remaining == 2), pendingEp1 matches ep1 -> displayed == 1.
        let beforeWrite = WidgetSnapshotBuilder.build(
            input: WidgetSnapshotBuilder.Input(
                nowMillis: nowMillis,
                account: .signedIn(userId: 7, generation: 1),
                allowNsfw: false,
                accent: .defaultCobalt,
                homeURL: "chogumi://open",
                calendarURL: "chogumi://open",
                homeItems: [HomeProgressItemBo(subject: show, eps: [ep1, ep2], updatedAtMillis: nowMillis - 1000)],
                collections: [makeCollection(subject: show, epStatus: 0, updatedAtMillis: nowMillis - 1000)],
                watchStates: [:],
                pendingEpisodes: [pendingEp1]
            ),
            formatters: Self.sampleFormatters
        )
        let frameBefore = beforeWrite.activeToWatchFrame(atMillis: nowMillis)
        #expect(frameBefore?.items.first?.episodeId == 4011)
        #expect(frameBefore?.remainingEpisodes == 2)
        #expect(beforeWrite.pendingEpisodes == [pendingEp1])
        #expect(beforeWrite.isPending(subjectId: 401, episodeId: 4011))
        #expect(!beforeWrite.isPending(subjectId: 401, episodeId: 4012))
        #expect(frameBefore?.displayedRemainingEpisodes(pendingEpisodes: Set(beforeWrite.pendingEpisodes)) == 1)

        // After EpTapCoordinator.writeOptimistic marks ep1 as done while pendingEp1 is still in-flight:
        // frame advances to ep2 with remaining == 1, stale pendingEp1 is pruned, and displayedRemaining stays 1 (never 0).
        let afterOptimisticWrite = WidgetSnapshotBuilder.build(
            input: WidgetSnapshotBuilder.Input(
                nowMillis: nowMillis,
                account: .signedIn(userId: 7, generation: 1),
                allowNsfw: false,
                accent: .defaultCobalt,
                homeURL: "chogumi://open",
                calendarURL: "chogumi://open",
                homeItems: [HomeProgressItemBo(subject: show, eps: [ep1, ep2], updatedAtMillis: nowMillis - 1000)],
                collections: [makeCollection(subject: show, epStatus: 1, updatedAtMillis: nowMillis - 1000)],
                watchStates: [401: [4011: .done]],
                pendingEpisodes: [pendingEp1]
            ),
            formatters: Self.sampleFormatters
        )
        let frameAfter = afterOptimisticWrite.activeToWatchFrame(atMillis: nowMillis)
        #expect(frameAfter?.items.first?.episodeId == 4012)
        #expect(frameAfter?.remainingEpisodes == 1)
        #expect(afterOptimisticWrite.pendingEpisodes.isEmpty)
        #expect(!afterOptimisticWrite.isPending(subjectId: 401, episodeId: 4012))
        // Even if an older pendingEp1 set were passed directly to displayedRemainingEpisodes, ep2 must not be subtracted.
        #expect(frameAfter?.displayedRemainingEpisodes(pendingEpisodes: [pendingEp1]) == 1)
    }

    @Test
    func applyingCoverFilesMatchesFullTwoPassSnapshotBuild() {
        let day = BangumiSite.CalendarDay(year: 2026, month: 12, day: 1)
        let nowMillis = day.startOfDayMillis + 14 * 3_600_000
        let showA = makeSubject(id: 899, name: "名侦探柯南", eps: 1350)
        let showB = makeSubject(id: 400602, name: "葬送的芙莉莲", eps: 28)
        let epA1 = makeEpisode(id: 89901, subjectId: 899, sort: 1, airdate: "2026-11-24")
        let epB1 = makeEpisode(id: 4006021, subjectId: 400602, sort: 1, airdate: "2026-12-01")

        let baseInput = WidgetSnapshotBuilder.Input(
            nowMillis: nowMillis,
            account: .signedIn(userId: 42, generation: 2),
            allowNsfw: false,
            accent: .defaultCobalt,
            homeURL: "chogumi://open",
            calendarURL: "chogumi://open",
            homeItems: [
                HomeProgressItemBo(subject: showA, eps: [epA1], updatedAtMillis: nowMillis - 2_000),
                HomeProgressItemBo(subject: showB, eps: [epB1], updatedAtMillis: nowMillis - 1_000),
            ],
            collections: [
                makeCollection(subject: showA, epStatus: 0, updatedAtMillis: nowMillis - 2_000),
                makeCollection(subject: showB, epStatus: 0, updatedAtMillis: nowMillis - 1_000),
            ],
            cachedEpisodesBySubject: [899: [epA1], 400602: [epB1]],
            watchStates: [:],
            coverFilesBySubject: [:],
            posterCoverFilesBySubject: [:]
        )

        let thumbs = [899: "899-aaaa-thumb.jpg", 400602: "400602-bbbb-thumb.jpg"]
        let posters = [899: "899-cccc-poster.jpg", 400602: "400602-dddd-poster.jpg"]

        let fullInput = WidgetSnapshotBuilder.Input(
            nowMillis: nowMillis,
            account: .signedIn(userId: 42, generation: 2),
            allowNsfw: false,
            accent: .defaultCobalt,
            homeURL: "chogumi://open",
            calendarURL: "chogumi://open",
            homeItems: baseInput.homeItems,
            collections: baseInput.collections,
            cachedEpisodesBySubject: baseInput.cachedEpisodesBySubject,
            watchStates: [:],
            coverFilesBySubject: thumbs,
            posterCoverFilesBySubject: posters
        )

        let singlePass = WidgetSnapshotBuilder.build(input: baseInput, formatters: Self.sampleFormatters)
            .applyingCoverFiles(thumbnails: thumbs, posters: posters)
        let twoPass = WidgetSnapshotBuilder.build(input: fullInput, formatters: Self.sampleFormatters)

        #expect(singlePass == twoPass)
        #expect(singlePass.toWatchFrames.first?.items.first(where: { $0.subjectId == 899 })?.coverFile == "899-aaaa-thumb.jpg")
        #expect(singlePass.continueCandidates.first(where: { $0.subjectId == 899 })?.coverFile == "899-cccc-poster.jpg")
        #expect(singlePass.referencedCoverFiles() == Set(thumbs.values).union(posters.values))
    }

    // MARK: - Fixtures

    private func makeSubject(
        id: Int,
        type: SubjectType = .anime,
        name: String,
        eps: Int? = 12,
        nsfw: Bool = false
    ) -> SubjectBo {
        SubjectBo(
            id: id,
            type: type,
            name: name,
            nameCn: name,
            nsfw: nsfw,
            eps: eps
        )
    }

    private func makeCollection(
        subject: SubjectBo,
        type: CollectionType = .doing,
        epStatus: Int = 0,
        updatedAtMillis: Int64 = 1_764_000_000_000
    ) -> UserCollectionBo {
        UserCollectionBo(
            subjectId: subject.id,
            subjectType: subject.type,
            type: type,
            epStatus: epStatus,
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

    private func sampleSnapshot(nowMillis: Int64) -> WidgetSnapshot {
        WidgetSnapshot(
            generatedAtMillis: nowMillis,
            account: .signedIn(userId: 1, generation: 1),
            accent: .defaultCobalt,
            homeURL: "chogumi://open",
            calendarURL: "chogumi://open",
            toWatchFrames: [
                WidgetToWatchFrame(
                    validFromMillis: nowMillis,
                    items: [
                        WidgetToWatchItem(
                            subjectId: 400602,
                            title: "葬送的芙莉莲",
                            episodeId: 120001,
                            episodeLabel: "第 12 集",
                            group: .airedToday,
                            airedAtMillis: nowMillis - 600_000,
                            backlogCount: 1,
                            watchedCount: 11,
                            totalCount: 28,
                            coverFile: "400602-thumb.jpg",
                            isNsfw: false,
                            routeURL: "chogumi://open"
                        ),
                    ],
                    remainingEpisodes: 1,
                    watchedTodayCount: 2,
                    hasAnyDoingSubjects: true,
                    caughtUpNext: nil
                ),
            ],
            airingDays: [],
            continueCandidates: [],
            pendingEpisodes: [],
            failures: []
        )
    }
}
