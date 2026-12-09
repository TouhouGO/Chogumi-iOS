@testable import ChogumiData
import ChogumiModel
import ChogumiNetwork
import Foundation
import Synchronization
import Testing

struct WidgetSnapshotSourceAndRunnerTests {
    @Test
    func widgetSnapshotSourceLoadsSessionPinnedLocalDataAndWatchedTodayCount() async throws {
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
        let transport = UnusedWidgetTransport()
        let apiClient = APIClient.tokenClient(transport: transport, appVersion: "1.0")
        let holds = LocalProgressHolds()
        let webSessions = WebSessionRepository(
            tokenStore: tokenStore,
            cipher: WidgetTestCookieCipher(),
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
            nsfwControl: StaticNsfwFilter(showNsfw: false),
            tokenStore: tokenStore,
            collectionStore: collectionStore
        )
        let airingRepo = AiringTimeRepository(
            api: BangumiDataAPI(client: apiClient),
            database: db
        )
        let prefsRepo = PreferencesRepository(backend: InMemoryPreferencesStorageBackend())
        try await prefsRepo.setThemePreset(.fuchsia)

        let today = BangumiSite.CalendarDay(year: 2026, month: 12, day: 1)
        let nowMillis = today.startOfDayMillis + 15 * 3_600_000
        let ep1 = EpisodeBo(id: 1001, subjectId: 400602, type: EpisodeType.normal, name: "EP1", nameCn: "", sort: 1, ep: 1, airdate: "2026-11-24")
        let ep2 = EpisodeBo(id: 1002, subjectId: 400602, type: EpisodeType.normal, name: "EP2", nameCn: "", sort: 2, ep: 2, airdate: "2026-12-01")

        _ = try await db.mergeSubjects([
            SubjectSnapshot(
                value: SubjectRecord(
                    id: 400602,
                    type: SubjectType.anime.rawValue,
                    name: "Frieren",
                    nameCn: "葬送的芙莉莲",
                    nsfw: false,
                    imageLarge: "https://example.invalid/l.jpg",
                    imageCommon: "https://example.invalid/c.jpg",
                    eps: 28,
                    updatedAtMillis: nowMillis
                )
            ),
        ])
        try await db.upsertUserCollections([
            UserCollectionRecord(
                accountId: 42,
                subjectId: 400602,
                subjectType: SubjectType.anime.rawValue,
                type: CollectionType.doing.rawValue,
                rate: 0,
                tagsJson: "[]",
                epStatus: 1,
                volStatus: 0,
                comment: "",
                isPrivate: false,
                updatedAtMillis: nowMillis - 1000,
                detailsLoaded: true
            ),
        ])
        try await db.replaceEpisodes(subjectId: 400602, episodes: [ep1, ep2], fetchedAtMillis: nowMillis)
        try await db.replaceEpisodeWatchStates(
            accountId: 42,
            subjectId: 400602,
            records: [
                EpisodeWatchStateRecord(
                    accountId: 42,
                    subjectId: 400602,
                    episodeId: 1001,
                    status: EpisodeStatus.done.rawValue,
                    updatedAtMillis: nowMillis - 600_000
                ),
            ]
        )
        try await db.replaceCalendarItems([
            CalendarItemRecord(
                weekday: 2,
                position: 0,
                subjectId: 400602,
                name: "Frieren",
                nameCn: "葬送的芙莉莲",
                imageLarge: "https://example.invalid/l.jpg",
                watchers: 2000,
                updatedAtMillis: nowMillis,
                nsfw: false
            ),
        ])

        let source = WidgetSnapshotSource(
            database: db,
            homeRepository: homeRepo,
            collectionStore: collectionStore,
            calendarRepository: calendarRepo,
            airingTimeRepository: airingRepo,
            preferencesRepository: prefsRepo,
            nsfwControl: StaticNsfwFilter(showNsfw: false),
            tokenStore: tokenStore
        )

        let data = try await source.loadLocalData(nowMillis: nowMillis)
        #expect(data.session.userId == 42)
        #expect(data.themePreset == .fuchsia)
        #expect(data.collections.map(\.subjectId) == [400602])
        #expect(data.cachedEpisodesBySubject[400602]?.map(\.id) == [1001, 1002])
        #expect(data.watchStates[400602]?[1001] == .done)
        #expect(data.watchedTodayCount == 1)
        #expect(data.coverURLBySubject[400602] == "https://example.invalid/l.jpg")
        #expect(data.calendar[2]?.map(\.subject.id) == [400602])

        // Signed-out read returns public calendar without personal data.
        try await tokenStore.clear()
        let signedOutData = try await source.loadLocalData(nowMillis: nowMillis)
        #expect(!signedOutData.session.isAuthenticated)
        #expect(signedOutData.collections.isEmpty)
        #expect(signedOutData.watchStates.isEmpty)
        #expect(signedOutData.watchedTodayCount == nil)
        #expect(signedOutData.calendar[2]?.map(\.subject.id) == [400602])
    }

    @Test
    func widgetSnapshotSourceThrowsSessionChangedWhenAccountSwitchesMidRead() async throws {
        let db = try CacheDatabase(location: .inMemory)
        let tokenBackend = InMemoryTokenStorageBackend(
            initial: StoredTokenSnapshot(
                generation: 1,
                accessToken: "tok-a",
                refreshToken: "ref-a",
                userId: 10,
                username: "alice"
            )
        )
        let tokenStore = TokenStore(backend: tokenBackend)
        let transport = UnusedWidgetTransport()
        let apiClient = APIClient.tokenClient(transport: transport, appVersion: "1.0")
        let holds = LocalProgressHolds()
        let webSessions = WebSessionRepository(
            tokenStore: tokenStore,
            cipher: WidgetTestCookieCipher(),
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
            nsfwControl: StaticNsfwFilter(showNsfw: false),
            tokenStore: tokenStore,
            collectionStore: collectionStore
        )
        let airingRepo = AiringTimeRepository(
            api: BangumiDataAPI(client: apiClient),
            database: db
        )
        let prefsRepo = PreferencesRepository(backend: InMemoryPreferencesStorageBackend())
        let flippingNsfw = SessionFlippingNsfwControl(tokenStore: tokenStore)

        let source = WidgetSnapshotSource(
            database: db,
            homeRepository: homeRepo,
            collectionStore: collectionStore,
            calendarRepository: calendarRepo,
            airingTimeRepository: airingRepo,
            preferencesRepository: prefsRepo,
            nsfwControl: flippingNsfw,
            tokenStore: tokenStore
        )

        do {
            _ = try await source.loadLocalData(nowMillis: 1_764_590_400_000)
            Issue.record("Expected SessionChangedError when session switches mid-read")
        } catch is SessionChangedError {
            // Expected: single-pass read aborted because session changed mid-flight.
        }
    }

    @Test
    func resolveWatchedActionTargetFallsBackToSubjectEpisodesAndRunnerReportsExactOutcome() async throws {
        let db = try CacheDatabase(location: .inMemory)
        let tokenBackend = InMemoryTokenStorageBackend(
            initial: StoredTokenSnapshot(
                generation: 4,
                accessToken: "tok",
                refreshToken: "ref",
                userId: 42,
                username: "alice"
            )
        )
        let tokenStore = TokenStore(backend: tokenBackend)
        let transport = ControllableEpisodeTransport()
        let apiClient = APIClient.tokenClient(transport: transport, appVersion: "1.0")
        let holds = LocalProgressHolds()
        let webSessions = WebSessionRepository(
            tokenStore: tokenStore,
            cipher: WidgetTestCookieCipher(),
            api: WebSessionAPI(transport: transport)
        )

        let episodesRepo = SubjectEpisodesRepository(
            subjectAPI: SubjectAPI(client: apiClient),
            database: db,
            tokenStore: tokenStore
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
        let progressOrchestrator = ProgressOrchestrator(
            episodesRepository: episodesRepo,
            watchStateStore: watchStateStore
        )
        let epTapCoordinator = EpTapCoordinator(
            progressOrchestrator: progressOrchestrator,
            collectionStore: collectionStore,
            watchStateStore: watchStateStore,
            progressHolds: holds,
            tokenStore: tokenStore,
            awaitCommit: { _ in }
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
            nsfwControl: StaticNsfwFilter(showNsfw: false),
            tokenStore: tokenStore,
            collectionStore: collectionStore
        )
        let airingRepo = AiringTimeRepository(
            api: BangumiDataAPI(client: apiClient),
            database: db
        )

        let today = BangumiSite.CalendarDay(year: 2026, month: 12, day: 1)
        let nowMillis = today.startOfDayMillis + 12 * 3_600_000
        let ep1 = EpisodeBo(id: 7001, subjectId: 700, type: EpisodeType.normal, name: "EP1", nameCn: "", sort: 1, ep: 1, airdate: "2026-12-01")
        let ep2 = EpisodeBo(id: 7002, subjectId: 700, type: EpisodeType.normal, name: "EP2", nameCn: "", sort: 2, ep: 2, airdate: "2026-12-01")

        // Only populate collections + subjectEpisodesRepository (NOT homeRepository) to test the fallback path.
        _ = try await db.mergeSubjects([
            SubjectSnapshot(
                value: SubjectRecord(
                    id: 700,
                    type: SubjectType.anime.rawValue,
                    name: "NewShow",
                    nameCn: "新番",
                    nsfw: false,
                    eps: 12,
                    updatedAtMillis: nowMillis
                )
            ),
        ])
        try await db.upsertUserCollections([
            UserCollectionRecord(
                accountId: 42,
                subjectId: 700,
                subjectType: SubjectType.anime.rawValue,
                type: CollectionType.doing.rawValue,
                rate: 0,
                tagsJson: "[]",
                epStatus: 0,
                volStatus: 0,
                comment: "",
                isPrivate: false,
                updatedAtMillis: nowMillis,
                detailsLoaded: true
            ),
        ])
        try await db.replaceEpisodes(subjectId: 700, episodes: [ep1, ep2], fetchedAtMillis: nowMillis)

        let reminderSource = AiringReminderSource(
            calendarRepository: calendarRepo,
            airingTimeRepository: airingRepo,
            homeRepository: homeRepo,
            collectionStore: collectionStore,
            watchStateStore: watchStateStore,
            subjectEpisodesRepository: episodesRepo,
            nsfwControl: StaticNsfwFilter(showNsfw: false),
            tokenStore: tokenStore,
            clock: FixedWidgetClock(nowMillis: nowMillis)
        )
        let session = try await tokenStore.requireSession()

        // 1. Wrong expectedEpisodeId yields .notDispatched (stale target ignored).
        let staleOutcome = await WatchedActionRunner.runWithTimeout(
            origin: .widget,
            subjectId: 700,
            episodeId: 9999,
            expectedSession: session,
            todayOverride: today,
            coordinator: epTapCoordinator,
            source: reminderSource
        )
        #expect(staleOutcome == .notDispatched)

        // 2. Network failure returns exact .failed(.offline) atomically without racing the error stream.
        transport.setNextResult(.failure(URLError(.notConnectedToInternet)))
        let failedOutcome = await WatchedActionRunner.runWithTimeout(
            origin: .widget,
            subjectId: 700,
            episodeId: 7001,
            expectedSession: session,
            todayOverride: today,
            coordinator: epTapCoordinator,
            source: reminderSource
        )
        #expect(failedOutcome == .failed(.offline))

        // 3. Subsequent retry succeeds and writes ep1 == .done into watchStateStore.
        transport.setNextResult(.success(204))
        let succeededOutcome = await WatchedActionRunner.runWithTimeout(
            origin: .widget,
            subjectId: 700,
            episodeId: 7001,
            expectedSession: session,
            todayOverride: today,
            coordinator: epTapCoordinator,
            source: reminderSource
        )
        #expect(succeededOutcome == .succeeded)
        let statesAfter = try await db.episodeWatchStates(accountId: 42, subjectId: 700)
        #expect(statesAfter.first(where: { $0.episodeId == 7001 })?.status == EpisodeStatus.done.rawValue)
    }

    @Test
    func concurrentWatchedActionForSameEpisodeNeverDoubleAdvancesNextEpisode() async throws {
        let db = try CacheDatabase(location: .inMemory)
        let tokenBackend = InMemoryTokenStorageBackend(
            initial: StoredTokenSnapshot(
                generation: 4,
                accessToken: "tok",
                refreshToken: "ref",
                userId: 42,
                username: "alice"
            )
        )
        let tokenStore = TokenStore(backend: tokenBackend)
        let transport = ControllableEpisodeTransport()
        let apiClient = APIClient.tokenClient(transport: transport, appVersion: "1.0")
        let holds = LocalProgressHolds()
        let webSessions = WebSessionRepository(
            tokenStore: tokenStore,
            cipher: WidgetTestCookieCipher(),
            api: WebSessionAPI(transport: transport)
        )
        let episodesRepo = SubjectEpisodesRepository(
            subjectAPI: SubjectAPI(client: apiClient),
            database: db,
            tokenStore: tokenStore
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
        let progressOrchestrator = ProgressOrchestrator(
            episodesRepository: episodesRepo,
            watchStateStore: watchStateStore
        )
        let epTapCoordinator = EpTapCoordinator(
            progressOrchestrator: progressOrchestrator,
            collectionStore: collectionStore,
            watchStateStore: watchStateStore,
            progressHolds: holds,
            tokenStore: tokenStore,
            awaitCommit: { _ in }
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
            nsfwControl: StaticNsfwFilter(showNsfw: false),
            tokenStore: tokenStore,
            collectionStore: collectionStore
        )
        let airingRepo = AiringTimeRepository(
            api: BangumiDataAPI(client: apiClient),
            database: db
        )

        let today = BangumiSite.CalendarDay(year: 2026, month: 12, day: 1)
        let nowMillis = today.startOfDayMillis + 12 * 3_600_000
        let ep1 = EpisodeBo(id: 7001, subjectId: 700, type: EpisodeType.normal, name: "EP1", nameCn: "", sort: 1, ep: 1, airdate: "2026-12-01")
        let ep2 = EpisodeBo(id: 7002, subjectId: 700, type: EpisodeType.normal, name: "EP2", nameCn: "", sort: 2, ep: 2, airdate: "2026-12-01")

        _ = try await db.mergeSubjects([
            SubjectSnapshot(
                value: SubjectRecord(
                    id: 700,
                    type: SubjectType.anime.rawValue,
                    name: "OverlapShow",
                    nameCn: "并发番剧",
                    nsfw: false,
                    eps: 12,
                    updatedAtMillis: nowMillis
                )
            ),
        ])
        try await db.upsertUserCollections([
            UserCollectionRecord(
                accountId: 42,
                subjectId: 700,
                subjectType: SubjectType.anime.rawValue,
                type: CollectionType.doing.rawValue,
                rate: 0,
                tagsJson: "[]",
                epStatus: 0,
                volStatus: 0,
                comment: "",
                isPrivate: false,
                updatedAtMillis: nowMillis,
                detailsLoaded: true
            ),
        ])
        try await db.replaceEpisodes(subjectId: 700, episodes: [ep1, ep2], fetchedAtMillis: nowMillis)

        let reminderSource = AiringReminderSource(
            calendarRepository: calendarRepo,
            airingTimeRepository: airingRepo,
            homeRepository: homeRepo,
            collectionStore: collectionStore,
            watchStateStore: watchStateStore,
            subjectEpisodesRepository: episodesRepo,
            nsfwControl: StaticNsfwFilter(showNsfw: false),
            tokenStore: tokenStore,
            clock: FixedWidgetClock(nowMillis: nowMillis)
        )
        let session = try await tokenStore.requireSession()

        // Pre-resolve the exact same target twice before either advances (simulates simultaneous taps across two widgets).
        let target1 = try await reminderSource.resolveWatchedActionTarget(
            subjectId: 700,
            expectedEpisodeId: 7001,
            expectedSession: session,
            todayOverride: today
        )
        let target2 = try await reminderSource.resolveWatchedActionTarget(
            subjectId: 700,
            expectedEpisodeId: 7001,
            expectedSession: session,
            todayOverride: today
        )
        #expect(target1?.expectedEpisodeId == 7001)
        #expect(target2?.expectedEpisodeId == 7001)

        async let outcome1 = epTapCoordinator.advanceResolvedAndWaitOutcome(
            origin: .widget,
            expectedSession: session
        ) { target1 }
        async let outcome2 = epTapCoordinator.advanceResolvedAndWaitOutcome(
            origin: .widget,
            expectedSession: session
        ) { target2 }

        let (r1, r2) = try await (outcome1, outcome2)
        #expect(r1 == .succeeded)
        #expect(r2 == .succeeded)

        let statesAfter = try await db.episodeWatchStates(accountId: 42, subjectId: 700)
        let byEpisode = Dictionary(uniqueKeysWithValues: statesAfter.map { ($0.episodeId, $0.status) })
        #expect(byEpisode[7001] == EpisodeStatus.done.rawValue)
        #expect((byEpisode[7002] ?? EpisodeStatus.none.rawValue) == EpisodeStatus.none.rawValue)
    }

    @Test
    func widgetSnapshotAndActionResolutionShareEpisodeFreshnessPolicy() async throws {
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
        let transport = UnusedWidgetTransport()
        let apiClient = APIClient.tokenClient(transport: transport, appVersion: "1.0")
        let holds = LocalProgressHolds()
        let webSessions = WebSessionRepository(
            tokenStore: tokenStore,
            cipher: WidgetTestCookieCipher(),
            api: WebSessionAPI(transport: transport)
        )
        let episodesRepo = SubjectEpisodesRepository(
            subjectAPI: SubjectAPI(client: apiClient),
            database: db,
            tokenStore: tokenStore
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
            nsfwControl: StaticNsfwFilter(showNsfw: false),
            tokenStore: tokenStore,
            collectionStore: collectionStore
        )
        let airingRepo = AiringTimeRepository(
            api: BangumiDataAPI(client: apiClient),
            database: db
        )
        let prefsRepo = PreferencesRepository(backend: InMemoryPreferencesStorageBackend())

        let today = BangumiSite.CalendarDay(year: 2026, month: 12, day: 1)
        let nowMillis = today.startOfDayMillis + 12 * 3_600_000
        let staleHomeMillis = nowMillis - 3_600_000
        let fresherLocalMillis = nowMillis - 60_000
        let newerHomeMillis = nowMillis - 10_000

        // Case 1: Home snapshot has stale future airdate (2099-01-01), but detail refresh wrote fresher airdate (2026-12-01).
        let staleHomeEpsJSON = """
        [{"id":8001,"type":0,"name":"EP1","nameCn":"","sort":1,"airdate":"2099-01-01"}]
        """
        try await db.commitHomeSnapshot(
            accountId: 42,
            subjectSnapshots: [
                SubjectSnapshot(
                    value: SubjectRecord(
                        id: 800,
                        type: SubjectType.anime.rawValue,
                        name: "FreshnessShow",
                        nameCn: "新鲜度测试番",
                        nsfw: false,
                        eps: 12,
                        updatedAtMillis: staleHomeMillis
                    )
                ),
            ],
            collectionRows: [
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
                    updatedAtMillis: staleHomeMillis,
                    detailsLoaded: true
                ),
            ],
            watchStateRows: [],
            progressRows: [
                HomeProgressRecord(
                    accountId: 42,
                    subjectId: 800,
                    subjectType: SubjectType.anime.rawValue,
                    epsJson: staleHomeEpsJSON,
                    updatedAtMillis: staleHomeMillis
                ),
            ],
            protectedSubjectIds: [],
            syncedAtMillis: staleHomeMillis
        )
        let freshLocalEp1 = EpisodeBo(
            id: 8001,
            subjectId: 800,
            type: EpisodeType.normal,
            name: "EP1",
            nameCn: "",
            sort: 1,
            ep: 1,
            airdate: "2026-12-01"
        )
        try await db.replaceEpisodes(subjectId: 800, episodes: [freshLocalEp1], fetchedAtMillis: fresherLocalMillis)

        let snapshotSource = WidgetSnapshotSource(
            database: db,
            homeRepository: homeRepo,
            collectionStore: collectionStore,
            calendarRepository: calendarRepo,
            airingTimeRepository: airingRepo,
            preferencesRepository: prefsRepo,
            nsfwControl: StaticNsfwFilter(showNsfw: false),
            tokenStore: tokenStore
        )
        let reminderSource = AiringReminderSource(
            calendarRepository: calendarRepo,
            airingTimeRepository: airingRepo,
            homeRepository: homeRepo,
            collectionStore: collectionStore,
            watchStateStore: watchStateStore,
            subjectEpisodesRepository: episodesRepo,
            nsfwControl: StaticNsfwFilter(showNsfw: false),
            tokenStore: tokenStore,
            clock: FixedWidgetClock(nowMillis: nowMillis)
        )
        let session = try await tokenStore.requireSession()

        let localData1 = try await snapshotSource.loadLocalData(nowMillis: nowMillis)
        #expect(localData1.cachedEpisodesBySubject[800]?.first?.airdate == "2026-12-01")

        let target1 = try await reminderSource.resolveWatchedActionTarget(
            subjectId: 800,
            expectedEpisodeId: 8001,
            expectedSession: session,
            todayOverride: today
        )
        #expect(target1?.expectedEpisodeId == 8001)
        #expect(target1?.subject.episodes.first?.airdate == "2026-12-01")

        // Case 2: Home snapshot refreshes even later and corrects airdate from 2099-01-01 (local) to 2026-12-01 (home)
        // while keeping extra episodes cached locally outside the home window.
        let olderLocalEp1 = EpisodeBo(
            id: 8001,
            subjectId: 800,
            type: EpisodeType.normal,
            name: "EP1",
            nameCn: "",
            sort: 1,
            ep: 1,
            airdate: "2099-01-01"
        )
        let olderLocalEp2 = EpisodeBo(
            id: 8002,
            subjectId: 800,
            type: EpisodeType.normal,
            name: "EP2",
            nameCn: "",
            sort: 2,
            ep: 2,
            airdate: "2026-12-08"
        )
        try await db.replaceEpisodes(subjectId: 800, episodes: [olderLocalEp1, olderLocalEp2], fetchedAtMillis: fresherLocalMillis)
        let newerHomeEpsJSON = """
        [{"id":8001,"type":0,"name":"EP1","nameCn":"","sort":1,"airdate":"2026-12-01"}]
        """
        try await db.commitHomeSnapshot(
            accountId: 42,
            subjectSnapshots: [],
            collectionRows: [],
            watchStateRows: [],
            progressRows: [
                HomeProgressRecord(
                    accountId: 42,
                    subjectId: 800,
                    subjectType: SubjectType.anime.rawValue,
                    epsJson: newerHomeEpsJSON,
                    updatedAtMillis: newerHomeMillis
                ),
            ],
            protectedSubjectIds: [],
            syncedAtMillis: newerHomeMillis
        )

        let localData2 = try await snapshotSource.loadLocalData(nowMillis: nowMillis)
        #expect(localData2.cachedEpisodesBySubject[800]?.map { $0.id } == [8001, 8002])
        #expect(localData2.cachedEpisodesBySubject[800]?.first?.airdate == "2026-12-01")

        let target2 = try await reminderSource.resolveWatchedActionTarget(
            subjectId: 800,
            expectedEpisodeId: 8001,
            expectedSession: session,
            todayOverride: today
        )
        #expect(target2?.expectedEpisodeId == 8001)
        #expect(target2?.subject.episodes.map(\.id) == [8001, 8002])
        #expect(target2?.subject.episodes.first?.airdate == "2026-12-01")
    }

    @Test
    func coverThumbnailFileNameChangesWhenCoverURLChangesAndStaysDeterministic() {
        let nameA1 = WidgetCoverThumbnailKey.fileName(
            subjectId: 400602,
            sourceURL: "https://lain.bgm.tv/r/200/pic/cover/l/aa/bb/400602_old.jpg"
        )
        let nameA2 = WidgetCoverThumbnailKey.fileName(
            subjectId: 400602,
            sourceURL: "  https://lain.bgm.tv/r/200/pic/cover/l/aa/bb/400602_old.jpg \n"
        )
        let nameB = WidgetCoverThumbnailKey.fileName(
            subjectId: 400602,
            sourceURL: "https://lain.bgm.tv/r/200/pic/cover/l/aa/bb/400602_new.jpg"
        )

        #expect(nameA1 == nameA2)
        #expect(nameA1 != nameB)
        #expect(nameA1.hasPrefix("400602-"))
        #expect(nameA1.hasSuffix("-thumb.jpg"))
        #expect(nameB.hasPrefix("400602-"))
        #expect(nameB.hasSuffix("-thumb.jpg"))
    }

    @Test
    func accountOverlayStoreIsolatesPendingAndFailuresAcrossAccountSwitchesAndGenerations() {
        var store = WidgetAccountOverlayStore()
        let accountA = WidgetSnapshotAccount.signedIn(userId: 101, generation: 1)
        let accountARelogin = WidgetSnapshotAccount.signedIn(userId: 101, generation: 2)
        let accountB = WidgetSnapshotAccount.signedIn(userId: 202, generation: 3)
        let sharedEpisode = WidgetPendingEpisode(subjectId: 400602, episodeId: 120001)
        let failureA = WidgetWriteFailure(
            subjectId: 400602,
            episodeId: 120001,
            kind: .network,
            recordedAtMillis: 1_764_590_400_000
        )

        store.syncActiveAccount(accountA, persistedSnapshot: nil)
        store.beginPending(sharedEpisode, for: accountA)
        #expect(store.pendingEpisodes(for: accountA) == [sharedEpisode])
        #expect(store.pendingEpisodes(for: accountB).isEmpty)

        // Switching to account B while A's intent is still pending must not leak pending overlays to B.
        store.syncActiveAccount(accountB, persistedSnapshot: nil)
        #expect(store.pendingEpisodes(for: accountB).isEmpty)
        #expect(store.failures(for: accountB).isEmpty)

        // Even if A tries to record a late failure after switching to B, B remains clean and A's stale failure is dropped.
        store.endPending(sharedEpisode, for: accountA)
        store.recordFailure(failureA, for: accountA)
        #expect(store.failures(for: accountB).isEmpty)
        #expect(store.failures(for: accountA).isEmpty)

        // Switching to a fresh login generation for the same userId also isolates prior failures.
        let persistedA = WidgetSnapshot(
            generatedAtMillis: 1_764_590_400_000,
            account: accountA,
            accent: .defaultCobalt,
            homeURL: "chogumi://open",
            calendarURL: "chogumi://open",
            toWatchFrames: [],
            airingDays: [],
            continueCandidates: [],
            pendingEpisodes: [],
            failures: [failureA]
        )
        store.syncActiveAccount(accountARelogin, persistedSnapshot: persistedA)
        #expect(store.failures(for: accountARelogin).isEmpty)
    }

    @Test
    func loginPresentationStateSupportsReauthenticationAcrossColdAndWarmLaunches() {
        let expiredSession = AccountSession(generation: 1, userId: 42, username: "alice", hasToken: true)
        let refreshedSession = AccountSession(generation: 2, userId: 42, username: "alice", hasToken: true)
        let guestSession = AccountSession(generation: 1, userId: nil, username: nil, hasToken: false)
        let account = SignedInAccount(userId: 42, username: "alice")

        // 1. Warm launch while already authenticated: explicit chogumi://login stays open until generation advances.
        var warm = LoginPresentationState()
        warm.applyTokenSession(expiredSession)
        warm.applySessionState(.authenticated(account))
        warm.request(allowWhenAuthenticated: true)
        #expect(warm.isPresented)
        #expect(warm.allowsAuthenticatedPresentation)

        // Failed reauth attempt re-emitting the same generation must not dismiss login.
        warm.applySessionState(.authenticated(account))
        warm.applyTokenSession(expiredSession)
        #expect(warm.isPresented)

        // Successful reauth bumps session generation -> auto-dismisses cleanly.
        warm.applyTokenSession(refreshedSession)
        #expect(!warm.isPresented)
        #expect(!warm.allowsAuthenticatedPresentation)

        // 2. Cold launch via chogumi://login before initial token restore: initial expired session keeps login open.
        var cold = LoginPresentationState()
        cold.request(allowWhenAuthenticated: true)
        #expect(cold.isPresented)
        cold.applyTokenSession(expiredSession)
        cold.applySessionState(.authenticated(account))
        #expect(cold.isPresented)
        cold.applyTokenSession(refreshedSession)
        #expect(!cold.isPresented)

        // 3. Signed-out launch via chogumi://login auto-dismisses upon initial sign-in.
        var signedOut = LoginPresentationState()
        signedOut.request(allowWhenAuthenticated: true)
        signedOut.applyTokenSession(guestSession)
        #expect(signedOut.isPresented)
        signedOut.applyTokenSession(refreshedSession)
        #expect(!signedOut.isPresented)

        // 4. Standard guest login request auto-dismisses as soon as authenticated state arrives.
        var guest = LoginPresentationState()
        guest.applyTokenSession(guestSession)
        guest.request(allowWhenAuthenticated: false)
        #expect(guest.isPresented)
        #expect(!guest.allowsAuthenticatedPresentation)
        guest.applySessionState(.authenticated(account))
        #expect(!guest.isPresented)
    }

    @Test
    func widgetAndNotificationOriginsCommitImmediatelyWhileInAppOriginsKeepDebounceCoalescing() async throws {
        let db = try CacheDatabase(location: .inMemory)
        let tokenBackend = InMemoryTokenStorageBackend(
            initial: StoredTokenSnapshot(
                generation: 6,
                accessToken: "tok",
                refreshToken: "ref",
                userId: 42,
                username: "alice"
            )
        )
        let tokenStore = TokenStore(backend: tokenBackend)
        let transport = RecordingEpisodeTransport()
        let apiClient = APIClient.tokenClient(transport: transport, appVersion: "1.0")
        let holds = LocalProgressHolds()
        let webSessions = WebSessionRepository(
            tokenStore: tokenStore,
            cipher: WidgetTestCookieCipher(),
            api: WebSessionAPI(transport: transport)
        )
        let episodesRepo = SubjectEpisodesRepository(
            subjectAPI: SubjectAPI(client: apiClient),
            database: db,
            tokenStore: tokenStore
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
        let progressOrchestrator = ProgressOrchestrator(
            episodesRepository: episodesRepo,
            watchStateStore: watchStateStore
        )

        let today = BangumiSite.CalendarDay(year: 2026, month: 12, day: 2)
        let nowMillis = today.startOfDayMillis + 12 * 3_600_000
        let ep1 = EpisodeBo(id: 9001, subjectId: 900, type: EpisodeType.normal, name: "EP1", nameCn: "", sort: 1, ep: 1, airdate: "2026-12-01")
        let ep2 = EpisodeBo(id: 9002, subjectId: 900, type: EpisodeType.normal, name: "EP2", nameCn: "", sort: 2, ep: 2, airdate: "2026-12-01")
        let ep3 = EpisodeBo(id: 9003, subjectId: 900, type: EpisodeType.normal, name: "EP3", nameCn: "", sort: 3, ep: 3, airdate: "2026-12-01")
        let ep4 = EpisodeBo(id: 9004, subjectId: 900, type: EpisodeType.normal, name: "EP4", nameCn: "", sort: 4, ep: 4, airdate: "2026-12-01")
        let allEpisodes = [ep1, ep2, ep3, ep4]

        _ = try await db.mergeSubjects([
            SubjectSnapshot(
                value: SubjectRecord(
                    id: 900,
                    type: SubjectType.anime.rawValue,
                    name: "ImmediateCommitShow",
                    nameCn: "即时提交测试番",
                    nsfw: false,
                    eps: 12,
                    updatedAtMillis: nowMillis
                )
            ),
        ])
        try await db.upsertUserCollections([
            UserCollectionRecord(
                accountId: 42,
                subjectId: 900,
                subjectType: SubjectType.anime.rawValue,
                type: CollectionType.doing.rawValue,
                rate: 0,
                tagsJson: "[]",
                epStatus: 0,
                volStatus: 0,
                comment: "",
                isPrivate: false,
                updatedAtMillis: nowMillis,
                detailsLoaded: true
            ),
        ])
        try await db.replaceEpisodes(subjectId: 900, episodes: allEpisodes, fetchedAtMillis: nowMillis)

        // Part 1: .widget & .notification must NEVER invoke awaitCommit (even when awaitCommit blocks indefinitely)
        // and must keep zero pending countdown badge flash.
        let immediateDelayCalls = Mutex<[UInt64]>([])
        let neverReleasedGate = WidgetTestCommitGate()
        let immediateCoordinator = EpTapCoordinator(
            progressOrchestrator: progressOrchestrator,
            collectionStore: collectionStore,
            watchStateStore: watchStateStore,
            progressHolds: holds,
            tokenStore: tokenStore,
            clock: { 1_000_000 },
            awaitCommit: { commitAt in
                immediateDelayCalls.withLock { $0.append(commitAt) }
                try await neverReleasedGate.wait(for: commitAt)
            }
        )
        let session = try await tokenStore.requireSession()
        let subject = ProgressSubject(
            subjectId: 900,
            subjectType: .anime,
            episodes: allEpisodes,
            totalEps: 12,
            hasCollection: true
        )

        #expect(ProgressOrigin.widget.commitsImmediately)
        #expect(ProgressOrigin.notification.commitsImmediately)
        #expect(!ProgressOrigin.home.commitsImmediately)
        #expect(!ProgressOrigin.progress.commitsImmediately)
        #expect(!ProgressOrigin.details.commitsImmediately)

        let widgetOutcome = try await immediateCoordinator.advanceResolvedAndWaitOutcome(
            origin: .widget,
            expectedSession: session
        ) {
            AdvanceTarget(subject: subject, today: today, expectedEpisodeId: 9001)
        }
        #expect(widgetOutcome == .succeeded)
        #expect(immediateDelayCalls.withLock { $0 }.isEmpty)
        #expect(await immediateCoordinator.pendingSnapshot().isEmpty)
        #expect(transport.writeCallCount() == 1)

        let notificationOutcome = try await immediateCoordinator.advanceResolvedAndWaitOutcome(
            origin: .notification,
            expectedSession: session
        ) {
            AdvanceTarget(subject: subject, today: today, expectedEpisodeId: 9002)
        }
        #expect(notificationOutcome == .succeeded)
        #expect(immediateDelayCalls.withLock { $0 }.isEmpty)
        #expect(await immediateCoordinator.pendingSnapshot().isEmpty)
        #expect(transport.writeCallCount() == 2)

        let statesAfterImmediate = try await db.episodeWatchStates(accountId: 42, subjectId: 900)
        let statusMapAfterImmediate = Dictionary(uniqueKeysWithValues: statesAfterImmediate.map { ($0.episodeId, $0.status) })
        #expect(statusMapAfterImmediate[9001] == EpisodeStatus.done.rawValue)
        #expect(statusMapAfterImmediate[9002] == EpisodeStatus.done.rawValue)

        // Part 2: In-app origins (.home / .progress / .details) must still wait on awaitCommit(clock + epCommitDelayNanos)
        // and coalesce rapid taps into a single network request.
        let gate = WidgetTestCommitGate()
        let baseClock = Mutex<UInt64>(5_000_000)
        let debouncedCoordinator = EpTapCoordinator(
            progressOrchestrator: progressOrchestrator,
            collectionStore: collectionStore,
            watchStateStore: watchStateStore,
            progressHolds: holds,
            tokenStore: tokenStore,
            clock: {
                baseClock.withLock { current in
                    current += 10_000
                    return current
                }
            },
            awaitCommit: { commitAt in
                try await gate.wait(for: commitAt)
            }
        )
        let pendingStream = debouncedCoordinator.observePending()
        var pendingIter = pendingStream.makeAsyncIterator()
        let activeStream = debouncedCoordinator.observeActive()
        var activeIter = activeStream.makeAsyncIterator()

        let writesBeforeHome = transport.writeCallCount()
        debouncedCoordinator.advance(origin: .home, subject: subject, today: today, expectedSession: session)
        var firstPending: [Int: EpPendingVisual]?
        while let next = await pendingIter.next() {
            if next[900]?.count == 1 {
                firstPending = next
                break
            }
        }
        #expect(firstPending?[900]?.commitAtNanos == 5_010_000 + CommitClock.epCommitDelayNanos)
        #expect(transport.writeCallCount() == writesBeforeHome)

        debouncedCoordinator.advance(origin: .progress, subject: subject, today: today, expectedSession: session)
        var secondPending: [Int: EpPendingVisual]?
        while let next = await pendingIter.next() {
            if next[900]?.count == 2 {
                secondPending = next
                break
            }
        }
        let commitAtSecond = try #require(secondPending?[900]?.commitAtNanos)
        #expect(commitAtSecond == 5_020_000 + CommitClock.epCommitDelayNanos)
        #expect(transport.writeCallCount() == writesBeforeHome)

        await gate.release(for: commitAtSecond)
        var sawDebouncedActive = false
        while let active = await activeIter.next() {
            if active.contains(900) {
                sawDebouncedActive = true
            } else if sawDebouncedActive {
                break
            }
        }
        // Two rapid taps (ep3 + ep4) coalesced into a single PATCH request.
        #expect(transport.writeCallCount() == writesBeforeHome + 1)

        // Confirm .details also uses the debounce delay.
        let detailsDelayDeadlines = Mutex<[UInt64]>([])
        let detailsCoordinator = EpTapCoordinator(
            progressOrchestrator: progressOrchestrator,
            collectionStore: collectionStore,
            watchStateStore: watchStateStore,
            progressHolds: holds,
            tokenStore: tokenStore,
            clock: { 9_000_000 },
            awaitCommit: { commitAt in
                detailsDelayDeadlines.withLock { $0.append(commitAt) }
            }
        )
        let detailsActiveStream = detailsCoordinator.observeActive()
        var detailsActiveIter = detailsActiveStream.makeAsyncIterator()
        detailsCoordinator.watchUpTo(origin: .details, subject: subject, target: EpisodeProgressTarget.of(ep1), expectedSession: session)
        var sawActive = false
        while let active = await detailsActiveIter.next() {
            if active.contains(900) {
                sawActive = true
            } else if sawActive {
                break
            }
        }
        #expect(detailsDelayDeadlines.withLock { $0 } == [9_000_000 + CommitClock.epCommitDelayNanos])
    }

    @Test
    func immediateWidgetCommitRollsBackOnFailureAndFlushesPriorDebouncedWindow() async throws {
        let db = try CacheDatabase(location: .inMemory)
        let tokenBackend = InMemoryTokenStorageBackend(
            initial: StoredTokenSnapshot(
                generation: 7,
                accessToken: "tok",
                refreshToken: "ref",
                userId: 42,
                username: "alice"
            )
        )
        let tokenStore = TokenStore(backend: tokenBackend)
        let transport = ControllableEpisodeTransport()
        let apiClient = APIClient.tokenClient(transport: transport, appVersion: "1.0")
        let holds = LocalProgressHolds()
        let webSessions = WebSessionRepository(
            tokenStore: tokenStore,
            cipher: WidgetTestCookieCipher(),
            api: WebSessionAPI(transport: transport)
        )
        let episodesRepo = SubjectEpisodesRepository(
            subjectAPI: SubjectAPI(client: apiClient),
            database: db,
            tokenStore: tokenStore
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
        let progressOrchestrator = ProgressOrchestrator(
            episodesRepository: episodesRepo,
            watchStateStore: watchStateStore
        )
        let homeRepo = HomeRepository(
            nextAPI: NextAPI(client: apiClient),
            database: db,
            tokenStore: tokenStore,
            watchStateStore: watchStateStore,
            holds: holds
        )

        let today = BangumiSite.CalendarDay(year: 2026, month: 12, day: 2)
        let nowMillis = today.startOfDayMillis + 12 * 3_600_000
        let ep1 = EpisodeBo(id: 9101, subjectId: 910, type: EpisodeType.normal, name: "EP1", nameCn: "", sort: 1, ep: 1, airdate: "2026-12-01")
        let ep2 = EpisodeBo(id: 9102, subjectId: 910, type: EpisodeType.normal, name: "EP2", nameCn: "", sort: 2, ep: 2, airdate: "2026-12-01")
        let episodes = [ep1, ep2]

        _ = try await db.mergeSubjects([
            SubjectSnapshot(
                value: SubjectRecord(
                    id: 910,
                    type: SubjectType.anime.rawValue,
                    name: "RollbackShow",
                    nameCn: "回滚测试番",
                    nsfw: false,
                    eps: 12,
                    updatedAtMillis: nowMillis
                )
            ),
        ])
        try await db.upsertUserCollections([
            UserCollectionRecord(
                accountId: 42,
                subjectId: 910,
                subjectType: SubjectType.anime.rawValue,
                type: CollectionType.doing.rawValue,
                rate: 0,
                tagsJson: "[]",
                epStatus: 0,
                volStatus: 0,
                comment: "",
                isPrivate: false,
                updatedAtMillis: nowMillis,
                detailsLoaded: true
            ),
        ])
        try await db.replaceEpisodes(subjectId: 910, episodes: episodes, fetchedAtMillis: nowMillis)

        let gate = WidgetTestCommitGate()
        let coordinator = EpTapCoordinator(
            progressOrchestrator: progressOrchestrator,
            collectionStore: collectionStore,
            watchStateStore: watchStateStore,
            progressHolds: holds,
            tokenStore: tokenStore,
            clock: { 2_000_000 },
            awaitCommit: { commitAt in
                try await gate.wait(for: commitAt)
            }
        )
        let session = try await tokenStore.requireSession()
        let subject = ProgressSubject(
            subjectId: 910,
            subjectType: .anime,
            episodes: episodes,
            totalEps: 12,
            hasCollection: true
        )

        // 1. Offline failure under immediate widget commit rolls back ep1 and returns exact .failed(.offline) without touching the commit gate.
        transport.setNextResult(.failure(URLError(.notConnectedToInternet)))
        let failedOutcome = try await coordinator.advanceResolvedAndWaitOutcome(
            origin: .widget,
            expectedSession: session
        ) {
            AdvanceTarget(subject: subject, today: today, expectedEpisodeId: 9101)
        }
        #expect(failedOutcome == .failed(.offline))
        let rolledBack = try await db.episodeWatchStates(accountId: 42, subjectId: 910)
        #expect((rolledBack.first(where: { $0.episodeId == 9101 })?.status ?? EpisodeStatus.none.rawValue) == EpisodeStatus.none.rawValue)

        // 2. If a .home tap opened a debounced window (waiting on unreleased gate), a follow-up .widget tap on ep2
        // cancels the timer, clears pending badge, and commits both ep1 + ep2 immediately!
        transport.setNextResult(.success(204))
        let pendingStream = coordinator.observePending()
        var pendingIter = pendingStream.makeAsyncIterator()
        coordinator.advance(origin: .home, subject: subject, today: today, expectedSession: session)
        while let next = await pendingIter.next() {
            if next[910]?.count == 1 {
                break
            }
        }
        let flushedOutcome = try await coordinator.advanceResolvedAndWaitOutcome(
            origin: .widget,
            expectedSession: session
        ) {
            AdvanceTarget(subject: subject, today: today, expectedEpisodeId: 9102)
        }
        #expect(flushedOutcome == .succeeded)
        #expect(await coordinator.pendingSnapshot().isEmpty)
        let afterFlush = try await db.episodeWatchStates(accountId: 42, subjectId: 910)
        let statusAfterFlush = Dictionary(uniqueKeysWithValues: afterFlush.map { ($0.episodeId, $0.status) })
        #expect(statusAfterFlush[9101] == EpisodeStatus.done.rawValue)
        #expect(statusAfterFlush[9102] == EpisodeStatus.done.rawValue)

        // 3. Single-subject HomeRepository.cachedEpisodes(subjectId:) returns nil when absent from home_progress,
        // and matches cachedEpisodes(expectedSession:)[subjectId] once populated.
        let missingSingle = try await homeRepo.cachedEpisodes(subjectId: 910, expectedSession: session)
        #expect(missingSingle == nil)
        let epsJson = "[{\"id\":9101,\"type\":0,\"name\":\"EP1\",\"nameCn\":\"\",\"sort\":1,\"airdate\":\"2026-12-01\"}]"
        try await db.commitHomeSnapshot(
            accountId: 42,
            subjectSnapshots: [],
            collectionRows: [],
            watchStateRows: [],
            progressRows: [
                HomeProgressRecord(
                    accountId: 42,
                    subjectId: 910,
                    subjectType: SubjectType.anime.rawValue,
                    epsJson: epsJson,
                    updatedAtMillis: nowMillis - 5_000
                ),
            ],
            protectedSubjectIds: [],
            syncedAtMillis: nowMillis - 5_000
        )
        let singleMerged = try await homeRepo.cachedEpisodes(subjectId: 910, expectedSession: session)
        let allMerged = try await homeRepo.cachedEpisodes(expectedSession: session)
        #expect(singleMerged == allMerged[910])
        #expect(singleMerged?.map(\.id) == [9101, 9102])
    }
}

private actor WidgetTestCommitGate {
    private var waiters: [UInt64: [CheckedContinuation<Void, any Error>]] = [:]
    private var released: Set<UInt64> = []

    func wait(for deadline: UInt64) async throws {
        if released.contains(deadline) {
            return
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                if released.contains(deadline) {
                    continuation.resume()
                } else {
                    waiters[deadline, default: []].append(continuation)
                }
            }
        } onCancel: {
            Task { await self.cancelAll(for: deadline) }
        }
    }

    func release(for deadline: UInt64) {
        released.insert(deadline)
        let list = waiters.removeValue(forKey: deadline) ?? []
        for continuation in list {
            continuation.resume()
        }
    }

    private func cancelAll(for deadline: UInt64) {
        let list = waiters.removeValue(forKey: deadline) ?? []
        for continuation in list {
            continuation.resume(throwing: CancellationError())
        }
    }
}

private final class RecordingEpisodeTransport: HTTPTransport, Sendable {
    private let writeCalls = Mutex<Int>(0)

    func writeCallCount() -> Int {
        writeCalls.withLock { $0 }
    }

    func perform(_ request: URLRequest, followRedirects: Bool) async throws -> (Data, HTTPURLResponse) {
        let url = request.url ?? URL(filePath: "/")
        let method = request.httpMethod?.uppercased() ?? "GET"
        if method == "GET" {
            let payload = Data("{\"data\":[],\"total\":0,\"limit\":100,\"offset\":0}".utf8)
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (payload, response)
        }
        writeCalls.withLock { $0 += 1 }
        let response = HTTPURLResponse(url: url, statusCode: 204, httpVersion: nil, headerFields: nil)!
        return (Data(), response)
    }
}

private struct WidgetTestCookieCipher: CookieCipher {
    func seal(_ plaintext: String) -> String? { plaintext }
    func open(_ sealed: String) -> String? { sealed }
}

private struct FixedWidgetClock: AppClock {
    let nowMillisValue: Int64

    init(nowMillis: Int64) {
        self.nowMillisValue = nowMillis
    }

    func nowMillis() -> Int64 {
        nowMillisValue
    }
}

private final class UnusedWidgetTransport: HTTPTransport, Sendable {
    func perform(_ request: URLRequest, followRedirects: Bool) async throws -> (Data, HTTPURLResponse) {
        throw URLError(.cannotConnectToHost)
    }
}

private final class SessionFlippingNsfwControl: NsfwControlling, Sendable {
    private let tokenStore: TokenStore

    init(tokenStore: TokenStore) {
        self.tokenStore = tokenStore
    }

    func showNsfw(for session: AccountSession) async -> Bool {
        try? await tokenStore.clear()
        return false
    }
}

private final class ControllableEpisodeTransport: HTTPTransport, Sendable {
    enum StubResult: Sendable {
        case success(Int)
        case failure(URLError)
    }

    private let nextResult = Mutex<StubResult>(.success(204))

    func setNextResult(_ result: StubResult) {
        nextResult.withLock { $0 = result }
    }

    func perform(_ request: URLRequest, followRedirects: Bool) async throws -> (Data, HTTPURLResponse) {
        let current = nextResult.withLock { $0 }
        switch current {
        case .success(let status):
            let url = request.url ?? URL(filePath: "/")
            let method = request.httpMethod?.uppercased() ?? "GET"
            if method == "GET" {
                let payload = Data("{\"data\":[],\"total\":0,\"limit\":100,\"offset\":0}".utf8)
                let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (payload, response)
            }
            let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
            return (Data(), response)
        case .failure(let error):
            throw error
        }
    }
}
