import ChogumiData
import ChogumiModel
import ChogumiNetwork
import Foundation
import Synchronization
import Testing

struct SystemNotificationsDataTests {
    @Test
    func preferencesRepositoryPersistsNotificationSettingsAndMigratesLegacyJSON() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appending(path: "chogumi-notif-prefs-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: dir) }
        let fileURL = dir.appending(path: "prefs.json", directoryHint: .notDirectory)

        // Legacy file without "notifications" key decodes cleanly to defaults.
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("{\"themeMode\":\"DARK\"}".utf8).write(to: fileURL)

        let repo1 = PreferencesRepository(backend: FilePreferencesStorageBackend(fileURL: fileURL))
        let initial = try await repo1.snapshot()
        #expect(initial.themeMode == .dark)
        #expect(initial.notifications == NotificationSettings())

        try await repo1.setCommunityNotifications(true)
        try await repo1.setCommunityCheckInterval(.hour1)
        try await repo1.setAiringNotifications(true)
        try await repo1.setAiringReminderMode(.daily)
        try await repo1.setAiringDailyMinute(8 * 60 + 30)

        let repo2 = PreferencesRepository(backend: FilePreferencesStorageBackend(fileURL: fileURL))
        let reloaded = try await repo2.snapshot()
        #expect(reloaded.notifications.community)
        #expect(reloaded.notifications.interval == .hour1)
        #expect(reloaded.notifications.airing)
        #expect(reloaded.notifications.airingMode == .daily)
        #expect(reloaded.notifications.dailyMinute == 8 * 60 + 30)

        // Out-of-range minute clamps back to 09:00 default.
        try await repo2.setAiringDailyMinute(9999)
        let clamped = try await repo2.snapshot()
        #expect(clamped.notifications.dailyMinute == NotificationSettings.defaultDailyMinute)
    }

    @Test
    func systemNoticeLedgerTracksPerAccountCommunityAndDailyAiringAndPersistsToFile() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appending(path: "chogumi-ledger-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: dir) }
        let fileURL = dir.appending(path: "ledger.json", directoryHint: .notDirectory)

        let ledger = SystemNoticeLedger(backend: FileSystemNoticeLedgerBackend(fileURL: fileURL))
        #expect(try await ledger.noticeBaseline(accountId: 1) == nil)
        #expect(try await ledger.notifiedMessages(accountId: 1) == nil)
        #expect(try await ledger.deferredNotices(accountId: 1).isEmpty)

        try await ledger.recordRound(accountId: 1, baseline: 100, messages: 3, deferred: [98, 99])
        #expect(try await ledger.noticeBaseline(accountId: 1) == 100)
        #expect(try await ledger.notifiedMessages(accountId: 1) == 3)
        #expect(try await ledger.deferredNotices(accountId: 1) == [98, 99])

        // messages == nil preserves previously recorded unread message count.
        try await ledger.recordRound(accountId: 1, baseline: 105, messages: nil, deferred: [99])
        #expect(try await ledger.noticeBaseline(accountId: 1) == 105)
        #expect(try await ledger.notifiedMessages(accountId: 1) == 3)
        #expect(try await ledger.deferredNotices(accountId: 1) == [99])

        let day1 = BangumiSite.CalendarDay(year: 2026, month: 12, day: 1)
        let day2 = day1.addingDays(1)
        try await ledger.markAiringPosted(accountId: 1, date: day1, subjectId: 42)
        try await ledger.markAiringPosted(accountId: 1, date: day1, subjectId: SystemNoticeLedger.digestSubjectId)
        let scheduledEntry = ScheduledAiringEntry(
            accountId: 1,
            dateISO: day1.isoDateString,
            subjectId: 42,
            fireAtMillis: 1_700_000_000_000
        )
        try await ledger.replaceAiringScheduled([scheduledEntry])
        #expect(try await ledger.airingPosted(accountId: 1, date: day1) == [42, 0])
        #expect(try await ledger.airingPosted(accountId: 1, date: day2).isEmpty)
        #expect(try await ledger.airingPosted(accountId: 2, date: day1).isEmpty)
        #expect(try await ledger.airingScheduledEntries() == [scheduledEntry])

        // Reload from disk verifies persistence and backup exclusion.
        let reloaded = SystemNoticeLedger(backend: FileSystemNoticeLedgerBackend(fileURL: fileURL))
        #expect(try await reloaded.noticeBaseline(accountId: 1) == 105)
        #expect(try await reloaded.airingPosted(accountId: 1, date: day1) == [42, 0])
        #expect(try await reloaded.airingScheduledEntries() == [scheduledEntry])
        let values = try fileURL.resourceValues(forKeys: [.isExcludedFromBackupKey])
        #expect(values.isExcludedFromBackup == true)

        // Marking a new day replaces old day's record; forgetCommunity / forgetAiring clear cleanly.
        try await reloaded.markAiringPosted(accountId: 1, date: day2, subjectId: 77)
        #expect(try await reloaded.airingPosted(accountId: 1, date: day1).isEmpty)
        #expect(try await reloaded.airingPosted(accountId: 1, date: day2) == [77])

        try await reloaded.forgetCommunity()
        #expect(try await reloaded.noticeBaseline(accountId: 1) == nil)
        try await reloaded.forgetAiring()
        #expect(try await reloaded.airingPosted(accountId: 1, date: day2).isEmpty)
        #expect(try await reloaded.airingScheduledEntries().isEmpty)
    }

    @Test
    func airingReminderSourceFiltersNsfwWorksWhenDisabledAndAllowsWhenEnabled() async throws {
        let db = try CacheDatabase(location: .inMemory)
        let tokenBackend = InMemoryTokenStorageBackend(
            initial: StoredTokenSnapshot(
                generation: 3,
                accessToken: "tok",
                refreshToken: "ref",
                userId: 42,
                username: "alice"
            )
        )
        let tokenStore = TokenStore(backend: tokenBackend)
        let transport = StubUnusedTransport()
        let apiClient = APIClient.tokenClient(transport: transport, appVersion: "1.0")
        let holds = LocalProgressHolds()
        let webSessions = WebSessionRepository(
            tokenStore: tokenStore,
            cipher: InMemoryCookieCipher(),
            api: WebSessionAPI(transport: transport)
        )
        let collectionStore = CollectionStore(
            collectionAPI: CollectionAPI(client: apiClient),
            subjectAPI: SubjectAPI(client: apiClient),
            database: db,
            tokenStore: tokenStore,
            holds: holds,
            webSessions: webSessions
        )
        let watchStateStore = WatchStateStore(
            collectionAPI: CollectionAPI(client: apiClient),
            database: db,
            tokenStore: tokenStore,
            holds: holds
        )
        let homeRepo = HomeRepository(
            nextAPI: NextAPI(client: apiClient),
            database: db,
            tokenStore: tokenStore,
            watchStateStore: watchStateStore,
            holds: holds
        )
        let airingTimeRepo = AiringTimeRepository(
            api: BangumiDataAPI(client: apiClient),
            database: db
        )

        let today = BangumiSite.CalendarDay(year: 2026, month: 12, day: 1)
        let fixedMillis = airingMillisOf(date: today, minute: AiringMinute(minutes: 10 * 60))
        let clock = FixedClock(fixedMillis)

        // Seed both a regular work (500) and an NSFW work (666) in cached .doing with today's episodes.
        _ = try await db.mergeSubjects([
            SubjectSnapshot(
                value: SubjectRecord(
                    id: 500,
                    type: SubjectType.anime.rawValue,
                    name: "Safe Anime",
                    nameCn: "正常番剧",
                    nsfw: false,
                    eps: 12,
                    updatedAtMillis: fixedMillis
                )
            ),
            SubjectSnapshot(
                value: SubjectRecord(
                    id: 666,
                    type: SubjectType.anime.rawValue,
                    name: "Hidden NSFW Anime",
                    nameCn: "隐藏番剧",
                    nsfw: true,
                    eps: 12,
                    updatedAtMillis: fixedMillis
                )
            ),
        ])
        let safeEpsJSON = "[{\"id\":5001,\"type\":0,\"name\":\"Ep 1\",\"nameCn\":\"\",\"sort\":1,\"airdate\":\"\(today.isoDateString)\"}]"
        let nsfwEpsJSON = "[{\"id\":6661,\"type\":0,\"name\":\"Ep 1\",\"nameCn\":\"\",\"sort\":1,\"airdate\":\"\(today.isoDateString)\"}]"
        try await db.commitHomeSnapshot(
            accountId: 42,
            subjectSnapshots: [],
            collectionRows: [
                UserCollectionRecord(
                    accountId: 42,
                    subjectId: 500,
                    subjectType: SubjectType.anime.rawValue,
                    type: CollectionType.doing.rawValue,
                    rate: 0,
                    tagsJson: "[]",
                    epStatus: 0,
                    volStatus: 0,
                    comment: "",
                    isPrivate: false,
                    updatedAtMillis: fixedMillis,
                    detailsLoaded: true
                ),
                UserCollectionRecord(
                    accountId: 42,
                    subjectId: 666,
                    subjectType: SubjectType.anime.rawValue,
                    type: CollectionType.doing.rawValue,
                    rate: 0,
                    tagsJson: "[]",
                    epStatus: 0,
                    volStatus: 0,
                    comment: "",
                    isPrivate: false,
                    updatedAtMillis: fixedMillis,
                    detailsLoaded: true
                ),
            ],
            watchStateRows: [],
            progressRows: [
                HomeProgressRecord(
                    accountId: 42,
                    subjectId: 500,
                    subjectType: SubjectType.anime.rawValue,
                    epsJson: safeEpsJSON,
                    updatedAtMillis: fixedMillis
                ),
                HomeProgressRecord(
                    accountId: 42,
                    subjectId: 666,
                    subjectType: SubjectType.anime.rawValue,
                    epsJson: nsfwEpsJSON,
                    updatedAtMillis: fixedMillis
                ),
            ],
            protectedSubjectIds: [],
            syncedAtMillis: fixedMillis
        )

        let calendarHidden = CalendarRepository(
            nextAPI: NextAPI(client: apiClient),
            database: db,
            nsfwControl: StaticNsfwFilter(showNsfw: false),
            tokenStore: tokenStore,
            collectionStore: collectionStore
        )
        let sourceHidden = AiringReminderSource(
            calendarRepository: calendarHidden,
            airingTimeRepository: airingTimeRepo,
            homeRepository: homeRepo,
            collectionStore: collectionStore,
            watchStateStore: watchStateStore,
            nsfwControl: StaticNsfwFilter(showNsfw: false),
            tokenStore: tokenStore,
            clock: clock
        )

        let hiddenSnapshot = try await sourceHidden.loadLocalSnapshot()
        #expect(hiddenSnapshot?.allowNsfw == false)
        #expect(hiddenSnapshot?.followed.map(\.subject.id) == [500])
        #expect(hiddenSnapshot?.week[today.isoWeekday]?.following.map(\.subject.id) == [500])
        #expect(hiddenSnapshot?.nextEpisodeIdBySubject[666] == nil)

        let session = try await tokenStore.requireSession()
        let hiddenWatchedTarget = try await sourceHidden.resolveWatchedActionTarget(
            subjectId: 666,
            expectedEpisodeId: 6661,
            expectedSession: session
        )
        #expect(hiddenWatchedTarget == nil)

        let calendarAllowed = CalendarRepository(
            nextAPI: NextAPI(client: apiClient),
            database: db,
            nsfwControl: StaticNsfwFilter(showNsfw: true),
            tokenStore: tokenStore,
            collectionStore: collectionStore
        )
        let sourceAllowed = AiringReminderSource(
            calendarRepository: calendarAllowed,
            airingTimeRepository: airingTimeRepo,
            homeRepository: homeRepo,
            collectionStore: collectionStore,
            watchStateStore: watchStateStore,
            nsfwControl: StaticNsfwFilter(showNsfw: true),
            tokenStore: tokenStore,
            clock: clock
        )

        let allowedSnapshot = try await sourceAllowed.loadLocalSnapshot()
        #expect(allowedSnapshot?.allowNsfw == true)
        #expect(Set(allowedSnapshot?.followed.map(\.subject.id) ?? []) == [500, 666])
        #expect(Set(allowedSnapshot?.week[today.isoWeekday]?.following.map(\.subject.id) ?? []) == [500, 666])

        let allowedWatchedTarget = try await sourceAllowed.resolveWatchedActionTarget(
            subjectId: 666,
            expectedEpisodeId: 6661,
            expectedSession: session
        )
        #expect(allowedWatchedTarget?.subject.subjectId == 666)
    }

    @Test
    func nsfwPreferenceRepositoryObserveChangesEmitsWhenAllowNsfwFlips() async throws {
        let tokenBackend = InMemoryTokenStorageBackend(
            initial: StoredTokenSnapshot(
                generation: 2,
                accessToken: "tok",
                refreshToken: "ref",
                userId: 42,
                username: "alice"
            )
        )
        let tokenStore = TokenStore(backend: tokenBackend)
        let transport = StubPrivacyTransport(initialShowNsfw: true)
        let apiClient = APIClient.tokenClient(transport: transport, appVersion: "1.0")
        let webSessions = WebSessionRepository(
            tokenStore: tokenStore,
            cipher: InMemoryCookieCipher(),
            api: WebSessionAPI(transport: transport)
        )
        let repo = NsfwPreferenceRepository(
            backend: InMemoryNsfwPreferenceBackend(
                initial: ["42": NsfwPreference(allowNsfw: true, showNsfwSubject: true, canSetNsfwSubject: true)]
            ),
            privacyAPI: PrivacyAPI(client: apiClient),
            tokenStore: tokenStore,
            webSessions: webSessions
        )

        let stream = repo.observeChanges()
        let changeTask = Task {
            for await _ in stream {
                return true
            }
            return false
        }

        let outcome = try await repo.setShowNsfw(false)
        guard case .success(let updated) = outcome else {
            Issue.record("Expected setShowNsfw(false) to succeed")
            changeTask.cancel()
            return
        }
        #expect(!updated.allowNsfw)
        let notified = await changeTask.value
        #expect(notified)
    }

    @Test
    func airingReminderSourceLoadsSessionPinnedLocalSnapshotAndGuardsWatchedAction() async throws {
        let db = try CacheDatabase(location: .inMemory)
        let tokenBackend = InMemoryTokenStorageBackend(
            initial: StoredTokenSnapshot(
                generation: 5,
                accessToken: "tok",
                refreshToken: "ref",
                userId: 42,
                username: "alice"
            )
        )
        let tokenStore = TokenStore(backend: tokenBackend)
        let transport = StubUnusedTransport()
        let apiClient = APIClient.tokenClient(transport: transport, appVersion: "1.0")
        let holds = LocalProgressHolds()
        let webSessions = WebSessionRepository(
            tokenStore: tokenStore,
            cipher: InMemoryCookieCipher(),
            api: WebSessionAPI(transport: transport)
        )
        let collectionStore = CollectionStore(
            collectionAPI: CollectionAPI(client: apiClient),
            subjectAPI: SubjectAPI(client: apiClient),
            database: db,
            tokenStore: tokenStore,
            holds: holds,
            webSessions: webSessions
        )
        let watchStateStore = WatchStateStore(
            collectionAPI: CollectionAPI(client: apiClient),
            database: db,
            tokenStore: tokenStore,
            holds: holds
        )
        let homeRepo = HomeRepository(
            nextAPI: NextAPI(client: apiClient),
            database: db,
            tokenStore: tokenStore,
            watchStateStore: watchStateStore,
            holds: holds
        )
        let calendarRepo = CalendarRepository(
            nextAPI: NextAPI(client: apiClient),
            database: db,
            tokenStore: tokenStore,
            collectionStore: collectionStore
        )
        let airingTimeRepo = AiringTimeRepository(
            api: BangumiDataAPI(client: apiClient),
            database: db
        )

        let today = BangumiSite.CalendarDay(year: 2026, month: 12, day: 1) // Tuesday (isoWeekday 2)
        let fixedMillis = airingMillisOf(date: today, minute: AiringMinute(minutes: 10 * 60))
        let clock = FixedClock(fixedMillis)

        // Seed local cache only (zero network requests).
        _ = try await db.mergeSubjects([
            SubjectSnapshot(
                value: SubjectRecord(
                    id: 500,
                    type: SubjectType.anime.rawValue,
                    name: "Test Anime",
                    nameCn: "测试番剧",
                    imageLarge: "https://lain.bgm.tv/pic/cover/l/test.jpg",
                    eps: 12,
                    updatedAtMillis: fixedMillis
                )
            ),
        ])
        try await db.replaceCalendarItems([
            CalendarItemRecord(
                weekday: today.isoWeekday,
                position: 0,
                subjectId: 500,
                name: "Test Anime",
                nameCn: "测试番剧",
                imageLarge: "https://lain.bgm.tv/pic/cover/l/test.jpg",
                watchers: 1200,
                updatedAtMillis: fixedMillis,
                nsfw: false
            ),
        ])
        let broadcastStart = airingMillisOf(date: today, minute: AiringMinute(minutes: 22 * 60 + 30))
        try await db.replaceAiringTimes(
            [500: broadcastStart],
            meta: AiringTimeMetaRecord(refreshedAtMillis: fixedMillis, attemptedAtMillis: fixedMillis, etag: nil)
        )
        let ep1 = EpisodeBo(id: 5001, subjectId: 500, type: 0, name: "Ep 1", nameCn: "", sort: 1, airdate: today.isoDateString)
        let ep2 = EpisodeBo(id: 5002, subjectId: 500, type: 0, name: "Ep 2", nameCn: "", sort: 2, airdate: today.addingDays(7).isoDateString)
        try await db.replaceEpisodes(subjectId: 500, episodes: [ep1, ep2], fetchedAtMillis: fixedMillis)
        let epsJSON = """
        [{"id":5001,"type":0,"name":"Ep 1","nameCn":"","sort":1,"airdate":"\(today.isoDateString)"},{"id":5002,"type":0,"name":"Ep 2","nameCn":"","sort":2,"airdate":"\(today.addingDays(7).isoDateString)"}]
        """
        try await db.commitHomeSnapshot(
            accountId: 42,
            subjectSnapshots: [],
            collectionRows: [
                UserCollectionRecord(
                    accountId: 42,
                    subjectId: 500,
                    subjectType: SubjectType.anime.rawValue,
                    type: CollectionType.doing.rawValue,
                    rate: 0,
                    tagsJson: "[]",
                    epStatus: 0,
                    volStatus: 0,
                    comment: "",
                    isPrivate: false,
                    updatedAtMillis: fixedMillis,
                    detailsLoaded: true
                ),
            ],
            watchStateRows: [],
            progressRows: [
                HomeProgressRecord(
                    accountId: 42,
                    subjectId: 500,
                    subjectType: SubjectType.anime.rawValue,
                    epsJson: epsJSON,
                    updatedAtMillis: fixedMillis
                ),
            ],
            protectedSubjectIds: [],
            syncedAtMillis: fixedMillis
        )

        let source = AiringReminderSource(
            calendarRepository: calendarRepo,
            airingTimeRepository: airingTimeRepo,
            homeRepository: homeRepo,
            collectionStore: collectionStore,
            watchStateStore: watchStateStore,
            tokenStore: tokenStore,
            clock: clock
        )

        let snapshot = try await source.loadLocalSnapshot()
        #expect(snapshot != nil)
        #expect(snapshot?.accountId == 42)
        #expect(snapshot?.session.generation == 5)
        #expect(snapshot?.week[today.isoWeekday]?.following.map(\.subject.id) == [500])
        #expect(snapshot?.nextEpisodeIdBySubject[500] == 5001)

        let session = try await tokenStore.requireSession()
        let matchingTarget = try await source.resolveWatchedActionTarget(
            subjectId: 500,
            expectedEpisodeId: 5001,
            expectedSession: session
        )
        #expect(matchingTarget?.subject.subjectId == 500)

        let mismatchedTarget = try await source.resolveWatchedActionTarget(
            subjectId: 500,
            expectedEpisodeId: 5002,
            expectedSession: session
        )
        #expect(mismatchedTarget == nil)

        // Switching/clearing session rejects stale expectedSession.
        try await tokenStore.clear()
        let guestSnapshot = try await source.loadLocalSnapshot()
        #expect(guestSnapshot == nil)
    }

    @Test
    func epTapCoordinatorAdvanceResolvedAndWaitAwaitsCommitAndRejectsStaleSession() async throws {
        let db = try CacheDatabase(location: .inMemory)
        let tokenBackend = InMemoryTokenStorageBackend(
            initial: StoredTokenSnapshot(
                generation: 9,
                accessToken: "tok",
                refreshToken: "ref",
                userId: 42,
                username: "alice"
            )
        )
        let tokenStore = TokenStore(backend: tokenBackend)
        let transport = RecordingPatchSuccessTransport()
        let apiClient = APIClient.tokenClient(transport: transport, appVersion: "1.0")
        let holds = LocalProgressHolds()
        let webSessions = WebSessionRepository(
            tokenStore: tokenStore,
            cipher: InMemoryCookieCipher(),
            api: WebSessionAPI(transport: transport)
        )
        let collectionAPI = CollectionAPI(client: apiClient)
        let subjectAPI = SubjectAPI(client: apiClient)
        let collectionStore = CollectionStore(
            collectionAPI: collectionAPI,
            subjectAPI: subjectAPI,
            database: db,
            tokenStore: tokenStore,
            holds: holds,
            webSessions: webSessions
        )
        let watchStateStore = WatchStateStore(
            collectionAPI: collectionAPI,
            database: db,
            tokenStore: tokenStore,
            holds: holds
        )
        let subjectEpisodesRepo = SubjectEpisodesRepository(
            subjectAPI: subjectAPI,
            database: db,
            tokenStore: tokenStore
        )
        let orchestrator = ProgressOrchestrator(
            episodesRepository: subjectEpisodesRepo,
            watchStateStore: watchStateStore
        )
        let coordinator = EpTapCoordinator(
            progressOrchestrator: orchestrator,
            collectionStore: collectionStore,
            watchStateStore: watchStateStore,
            progressHolds: holds,
            tokenStore: tokenStore,
            clock: { 0 },
            awaitCommit: { _ in }
        )

        let today = BangumiSite.CalendarDay(year: 2026, month: 12, day: 1)
        let ep1 = EpisodeBo(id: 8001, subjectId: 800, type: 0, name: "Ep 1", nameCn: "", sort: 1, airdate: today.isoDateString)
        try await db.replaceEpisodes(subjectId: 800, episodes: [ep1], fetchedAtMillis: 1_000)
        try await db.upsertUserCollection(
            UserCollectionRecord(
                accountId: 42,
                subjectId: 800,
                subjectType: SubjectType.anime.rawValue,
                type: CollectionType.doing.rawValue,
                rate: 0,
                tagsJson: "[]",
                epStatus: 0,
                volStatus: 0,
                comment: "",
                isPrivate: false,
                updatedAtMillis: 1_000,
                detailsLoaded: true
            )
        )

        let staleSession = AccountSession(generation: 1, userId: 42, username: "alice", hasToken: true)
        let staleResult = try await coordinator.advanceResolvedAndWait(
            origin: .notification,
            expectedSession: staleSession
        ) {
            AdvanceTarget(
                subject: ProgressSubject(subjectId: 800, subjectType: .anime, episodes: [ep1], totalEps: 1, hasCollection: true),
                today: today
            )
        }
        #expect(!staleResult)
        #expect(transport.patchCount == 0)

        let currentSession = try await tokenStore.requireSession()
        let ok = try await coordinator.advanceResolvedAndWait(
            origin: .notification,
            expectedSession: currentSession
        ) {
            AdvanceTarget(
                subject: ProgressSubject(subjectId: 800, subjectType: .anime, episodes: [ep1], totalEps: 1, hasCollection: true),
                today: today
            )
        }
        #expect(ok)
        #expect(transport.patchCount == 1)
        let active = await coordinator.activeSnapshot()
        #expect(!active.contains(800))
        let states = try await watchStateStore.cachedWatchStates(subjectId: 800, expectedSession: currentSession)
        #expect(states[8001] == .done)
    }
}

private struct FixedClock: AppClock {
    let fixed: Int64
    init(_ fixed: Int64) { self.fixed = fixed }
    func nowMillis() -> Int64 { fixed }
}

private struct StubUnusedTransport: HTTPTransport {
    func perform(_ request: URLRequest, followRedirects: Bool) async throws -> (Data, HTTPURLResponse) {
        throw Failure.offline
    }
}

private final class RecordingPatchSuccessTransport: HTTPTransport {
    private let count = Mutex<Int>(0)

    var patchCount: Int {
        count.withLock { $0 }
    }

    func perform(_ request: URLRequest, followRedirects: Bool) async throws -> (Data, HTTPURLResponse) {
        let url = request.url ?? URL(string: "https://api.bgm.tv")!
        let method = (request.httpMethod ?? "GET").uppercased()
        if method == "PATCH" || method == "PUT" {
            count.withLock { $0 += 1 }
            let response = HTTPURLResponse(url: url, statusCode: 204, httpVersion: "HTTP/1.1", headerFields: nil)!
            return (Data(), response)
        }
        let body: [String: Any] = [
            "total": 1,
            "limit": 100,
            "offset": 0,
            "data": [
                [
                    "episode": ["id": 8001, "subject_id": 800, "type": 0, "sort": 1, "airdate": "2026-12-01"],
                    "type": patchCount > 0 ? 2 : 0,
                    "updated_at": 1_700_000_000,
                ],
            ],
        ]
        let data = try JSONSerialization.data(withJSONObject: body)
        let response = HTTPURLResponse(
            url: url,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        return (data, response)
    }
}

private struct InMemoryCookieCipher: CookieCipher {
    func seal(_ plaintext: String) -> String? { plaintext }
    func open(_ sealed: String) -> String? { sealed }
}

private final class StubPrivacyTransport: HTTPTransport {
    private let showNsfw: Mutex<Bool>

    init(initialShowNsfw: Bool) {
        self.showNsfw = Mutex(initialShowNsfw)
    }

    func perform(_ request: URLRequest, followRedirects: Bool) async throws -> (Data, HTTPURLResponse) {
        let url = request.url ?? URL(string: "https://next.bgm.tv/p1/privacy")!
        if (request.httpMethod ?? "GET").uppercased() == "PATCH",
           let body = request.httpBody,
           let obj = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
           let next = obj["show_nsfw_subject"] as? Bool {
            showNsfw.withLock { $0 = next }
        }
        let current = showNsfw.withLock { $0 }
        let payload: [String: Any] = [
            "preferences": [
                "allow_nsfw": current,
                "show_nsfw_subject": current,
                "can_set_nsfw_subject": true,
            ],
        ]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let response = HTTPURLResponse(
            url: url,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        return (data, response)
    }
}
