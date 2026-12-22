@testable import ChogumiData
import ChogumiModel
import ChogumiNetwork
import Foundation
import Synchronization
import XCTest

final class PreferencesEvictionStatsAndCoordinatorsTests: XCTestCase {
    // MARK: - PreferencesRepository & StatsLayoutRepository

    func testPreferencesRepositoryPersistenceCommunityGateAndCorruptFallback() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appending(path: "ChogumiPrefsTest-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let fileURL = tempDir.appending(path: "prefs.json")

        let repo = PreferencesRepository(backend: FilePreferencesStorageBackend(fileURL: fileURL))
        let initialCommunity = await repo.isCommunityEnabled()
        XCTAssertTrue(initialCommunity)

        try await repo.setExperienceMode(.focus)
        try await repo.setToWatchLimit(12)
        try await repo.setCoverQuality(.large)
        let afterFocusCommunity = await repo.isCommunityEnabled()
        XCTAssertFalse(afterFocusCommunity)

        // 持久化重启可读回
        let reloaded = PreferencesRepository(backend: FilePreferencesStorageBackend(fileURL: fileURL))
        let snap = try await reloaded.snapshot()
        XCTAssertEqual(snap.experienceMode, .focus)
        XCTAssertEqual(snap.toWatchLimit, 12)
        XCTAssertEqual(snap.coverQuality, .large)
        XCTAssertFalse(snap.features.friendMarks)

        // 非法档位拒绝
        do {
            try await repo.setToWatchLimit(99)
            XCTFail("应拒绝非 ToWatchLimit.options 的值")
        } catch {
            XCTAssertEqual(error as? Failure, .badResponse)
        }

        // 未知枚举字段降级容错，不破坏其余已存字段
        let partialJSON = Data(#"{"themeMode":"FUTURE_MODE","toWatchLimit":16,"showPublicRatings":false}"#.utf8)
        try partialJSON.write(to: fileURL)
        let tolerant = PreferencesRepository(backend: FilePreferencesStorageBackend(fileURL: fileURL))
        let tolerantSnap = try await tolerant.snapshot()
        XCTAssertEqual(tolerantSnap.themeMode, .followSystem)
        XCTAssertEqual(tolerantSnap.toWatchLimit, 16)
        XCTAssertFalse(tolerantSnap.showPublicRatings)
        XCTAssertFalse(tolerantSnap.features.coverScores)
    }

    func testStatsLayoutRepositoryPersistsAndSkipsUnknownRows() async throws {
        let db = try CacheDatabase(location: .inMemory)
        let repo = StatsLayoutRepository(database: db)

        let defaults = try await repo.currentLayout()
        XCTAssertEqual(defaults.count, 7)

        _ = try await repo.edit { modules in
            modules.withoutStatsModule(id: "default:RATING")
                .withStatsModule(StatsModule(id: "", data: .controversy, drawing: .controversyDial, name: "争议"), isNew: true)
        }

        let updated = try await repo.currentLayout()
        XCTAssertTrue(updated.first(where: { $0.id == "default:RATING" })?.hidden == true)
        XCTAssertEqual(updated.last?.id, "module:1")

        // 注入未知行，读取时应静默跳过而不丢其余模块
        try await db.executeStatement(
            """
            INSERT INTO stats_modules (position, entry_json)
            VALUES (99, '{"id":"future:1","data":"FUTURE","drawing":"FUTURE","name":"","hidden":false}');
            """
        )
        let afterUnknown = try await repo.currentLayout()
        XCTAssertEqual(afterUnknown.count, updated.count)
    }

    func testStatsLayoutRepositorySerializesConcurrentEdits() async throws {
        let db = try CacheDatabase(location: .inMemory)
        let repo = StatsLayoutRepository(database: db)

        async let hideRating = repo.edit { modules in
            modules.withoutStatsModule(id: "default:RATING")
        }
        async let addControversy = repo.edit { modules in
            modules.withStatsModule(
                StatsModule(id: "", data: .controversy, drawing: .controversyDial, name: "争议"),
                isNew: true
            )
        }
        _ = try await (hideRating, addControversy)

        let combined = try await repo.currentLayout()
        XCTAssertTrue(combined.first(where: { $0.id == "default:RATING" })?.hidden == true)
        XCTAssertTrue(combined.contains(where: { $0.data == .controversy && $0.name == "争议" }))

        // 多路并发追加不应互相覆盖
        try await withThrowingTaskGroup(of: Void.self) { group in
            for idx in 1...6 {
                group.addTask {
                    _ = try await repo.edit { modules in
                        modules.withStatsModule(
                            StatsModule(id: "", data: .controversy, drawing: .controversyDial, name: "模块\(idx)"),
                            isNew: true
                        )
                    }
                }
            }
            try await group.waitForAll()
        }

        let finalLayout = try await repo.currentLayout()
        let customNames = Set(finalLayout.map(\.name))
        for idx in 1...6 {
            XCTAssertTrue(customNames.contains("模块\(idx)"), "缺少并发写入的模块\(idx)")
        }
    }

    // MARK: - LocalCacheJanitor

    func testLocalCacheJanitorUsesPersistentSyncAndWriteTimesAfterReopen() async throws {
        let day: Int64 = 86_400_000
        let now = 200 * day
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        let url = dir.appending(path: "cache.sqlite")
        defer { try? FileManager.default.removeItem(at: dir) }
        do {
            let db = try CacheDatabase(location: .file(url))
            for id in [10, 20] {
                try await db.executeStatement("INSERT INTO home_progress_meta VALUES (\(id), \(now - 120 * day));")
            }
            let old = UserCollectionRecord(accountId: 10, subjectId: 1, subjectType: 2, type: 2, updatedAtMillis: day)
            try await db.replaceUserCollectionPartition(
                accountId: 10, subjectType: 2, type: nil, records: [old], subjectSnapshots: [], syncedAtMillis: now
            )
            try await db.upsertWatchStatesAndSyncCount(
                accountId: 20, subjectId: 2, target: [3: .done], nowMillis: now, updatedAtMillisByEpisode: [3: day]
            )
        }
        let reopened = try CacheDatabase(location: .file(url))
        let tokens = TokenStore(backend: InMemoryTokenStorageBackend())
        for age in [0, 91] {
            let clock = FixedTestClock(nowMillis: now + Int64(age) * day)
            try await LocalCacheJanitor(database: reopened, tokenStore: tokens, clock: clock).evict()
            let collection = try await reopened.userCollection(accountId: 10, subjectId: 1)
            let rows = try await reopened.episodeWatchStates(accountId: 20, subjectId: 2)
            XCTAssertEqual(collection != nil, age == 0)
            XCTAssertEqual(!rows.isEmpty, age == 0)
        }
    }

    func testLocalCacheJanitorAbortsWhenAccountChangesDuringScan() async throws {
        struct SwitchAccount: SyncActivityProviding {
            let tokens: TokenStore
            func lastSyncedAtMillis(accountId: Int) async -> Int64? {
                if let pending = try? await tokens.beginSession(accessToken: "tok") {
                    _ = try? await tokens.completeSession(pending, userId: accountId, username: "new")
                }
                return nil
            }
        }
        let db = try CacheDatabase(location: .inMemory)
        let tokens = TokenStore(backend: InMemoryTokenStorageBackend())
        try await db.upsertUserCollection(UserCollectionRecord(accountId: 20, subjectId: 2, subjectType: 2, type: 1))
        try await db.executeStatement("INSERT INTO home_progress_meta VALUES (20, 1);")
        let janitor = LocalCacheJanitor(database: db, tokenStore: tokens, syncActivity: SwitchAccount(tokens: tokens))
        let result = try await janitor.runOnce()
        XCTAssertEqual(result.failureOrNil, .sessionChanged)
        let row = try await db.userCollection(accountId: 20, subjectId: 2)
        XCTAssertNotNil(row)
    }

    func testLocalCacheJanitorProtectsActiveAccountAndCollectedLineups() async throws {
        let day: Int64 = 86_400_000
        let now: Int64 = 200 * day
        let db = try CacheDatabase(location: .inMemory)
        let tokenStore = TokenStore(
            backend: InMemoryTokenStorageBackend(
                initial: StoredTokenSnapshot(generation: 1, accessToken: "tok", userId: 100, username: "active")
            )
        )

        // 插入 3 部作品：1(当前账号收藏), 2(闲置旧账号收藏), 3(孤立过期浏览)
        _ = try await db.mergeSubjects([
            makeSubjectSnapshot(id: 1, name: "S1", updatedAtMillis: now - 50 * day),
            makeSubjectSnapshot(id: 2, name: "S2", updatedAtMillis: now - 50 * day),
            makeSubjectSnapshot(id: 3, name: "S3", updatedAtMillis: now - 50 * day),
        ])
        // 账号 100（当前登录）收藏 1；账号 200（120 天未活跃）收藏 2
        try await db.upsertUserCollections([
            UserCollectionRecord(accountId: 100, subjectId: 1, subjectType: 2, type: 2, updatedAtMillis: now - 100 * day),
            UserCollectionRecord(accountId: 200, subjectId: 2, subjectType: 2, type: 2, updatedAtMillis: now - 120 * day),
        ])
        try await db.executeStatement("INSERT INTO home_progress_meta (account_id, updated_at_ms) VALUES (200, \(now - 120 * day));")

        try await db.upsertUserCollection(
            UserCollectionRecord(accountId: 300, subjectId: 4, subjectType: 2, type: 3, updatedAtMillis: now)
        )
        try await db.executeStatement("INSERT INTO home_progress_meta VALUES (300, \(now - 120 * day));")

        // 升级前只有旧服务端时间、没有本机活动依据时仍视为未知。
        try await db.upsertUserCollection(
            UserCollectionRecord(accountId: 400, subjectId: 5, subjectType: 2, type: 3, updatedAtMillis: day)
        )

        // 作品 1 的阵容子模块（viewerId = 100）虽然超过 30 天仍受收藏保护；RECS 超过 30 天应淘汰
        try await db.writeSubjectSection(subjectId: 1, section: .characters, viewerId: 100, json: "[]", nowMillis: now - 40 * day)
        try await db.writeSubjectSection(subjectId: 1, section: .recs, viewerId: 100, json: "[]", nowMillis: now - 40 * day)

        // 过期搜索首页与新鲜搜索首页
        try await db.upsertSearchFirstPage(
            StoredSearchFirstPage(cacheKey: "old-search", subjectIds: [3], total: 1, nextOffset: nil, updatedAtMillis: now - 10 * day)
        )
        try await db.upsertSearchFirstPage(
            StoredSearchFirstPage(cacheKey: "fresh-search", subjectIds: [1], total: 1, nextOffset: nil, updatedAtMillis: now - 1 * day)
        )

        let janitor = LocalCacheJanitor(
            database: db,
            tokenStore: tokenStore,
            clock: FixedTestClock(nowMillis: now)
        )
        let outcome = try await janitor.runOnce()
        XCTAssertTrue(outcome.isSuccess)

        // 1 保留（当前账号收藏），2 与 3 均应淘汰（账号 200 闲置 120 天被先清掉）
        let s1 = try await db.subject(id: 1)
        let s2 = try await db.subject(id: 2)
        let s3 = try await db.subject(id: 3)
        XCTAssertNotNil(s1)
        XCTAssertNil(s2)
        XCTAssertNil(s3)
        let oldAccountCols = try await db.userCollections(accountId: 200, subjectIds: [2])
        XCTAssertTrue(oldAccountCols.isEmpty)
        let recent = try await db.userCollection(accountId: 300, subjectId: 4)
        XCTAssertNotNil(recent)
        let unknown = try await db.userCollection(accountId: 400, subjectId: 5)
        XCTAssertNotNil(unknown)

        // 作品 1 收藏阵容 CHARACTERS 受保护，RECS 已淘汰
        let keptLineup = try await db.subjectSection(subjectId: 1, section: .characters, viewerId: 100)
        let evictedRecs = try await db.subjectSection(subjectId: 1, section: .recs, viewerId: 100)
        XCTAssertNotNil(keptLineup)
        XCTAssertNil(evictedRecs)

        // 搜索第一页仅保留新鲜项
        let oldSearch = try await db.readSearchFirstPage(forKey: "old-search")
        let freshSearch = try await db.readSearchFirstPage(forKey: "fresh-search")
        XCTAssertNil(oldSearch)
        XCTAssertNotNil(freshSearch)
    }

    // MARK: - LocalCareerStatistics & OtherUserCollectionsCache

    func testLocalCareerStatisticsAndOtherUserCollectionsCache() async throws {
        let db = try CacheDatabase(location: .inMemory)
        let tokenStore = TokenStore(
            backend: InMemoryTokenStorageBackend(
                initial: StoredTokenSnapshot(generation: 1, accessToken: "tok", userId: 10, username: "me")
            )
        )

        let transport = ScriptedTransport()
        transport.register(path: "/v0/users/alice/collections") { _ in
            let body = """
            {
              "total": 1,
              "limit": 50,
              "offset": 0,
              "data": [
                {
                  "subject_id": 501,
                  "subject_type": 2,
                  "type": 2,
                  "rate": 9,
                  "ep_status": 12,
                  "vol_status": 0,
                  "comment": "",
                  "private": false,
                  "tags": [],
                  "updated_at": "2026-05-01T12:00:00+08:00",
                  "subject": {
                    "id": 501,
                    "type": 2,
                    "name": "OtherAnime",
                    "name_cn": "他人番剧",
                    "short_summary": "",
                    "date": "2026-04-01",
                    "eps": 12,
                    "volumes": 0,
                    "collection_total": 3000,
                    "images": {"large": "https://lain.bgm.tv/pic/cover/l/501.jpg"},
                    "score": 8.5,
                    "rank": 120,
                    "tags": [{"name": "科幻", "count": 50}]
                  }
                }
              ]
            }
            """
            return (200, Data(body.utf8))
        }

        let apiClient = APIClient(transport: transport, userAgent: "ChogumiTest/1.0")
        let collectionAPI = CollectionAPI(client: apiClient)
        let subjectRepo = SubjectRepository(
            subjectAPI: SubjectAPI(client: apiClient),
            nextAPI: NextAPI(client: apiClient),
            webPageAPI: WebPageAPI(client: apiClient),
            database: db,
            nsfwFilter: StaticNsfwController(allowed: false),
            tokenStore: tokenStore
        )

        // 他人收藏缓存：冷读 coverPicks 必须带出完整封面摘要，完整统计同样带出封面拼图与评分对比
        let otherCache = OtherUserCollectionsCache(
            collectionAPI: collectionAPI,
            database: db,
            tokenStore: tokenStore
        )
        let coldPicksOutcome = try await otherCache.coverPicks(for: "alice", subjectType: .anime, currentYear: 2026)
        guard case .success(let coldPicks) = coldPicksOutcome else {
            return XCTFail("他人封面拼图冷读应成功")
        }
        XCTAssertEqual(coldPicks.map(\.id), [501])
        XCTAssertEqual(coldPicks.first?.coverURL, "https://lain.bgm.tv/pic/cover/l/501.jpg")

        let progressSeen = Mutex<[CollectionSyncProgress]>([])
        let statsOutcome = try await otherCache.statistics(for: "alice", subjectType: .anime, currentYear: 2026) { p in
            progressSeen.withLock { $0.append(p) }
        }
        guard case .success(let aliceStats) = statsOutcome else {
            return XCTFail("他人统计应成功")
        }
        XCTAssertEqual(aliceStats.totalCount, 1)
        XCTAssertEqual(aliceStats.episodeProgress, 12)
        XCTAssertTrue(aliceStats.watchTime.estimated)
        XCTAssertEqual(aliceStats.coverPicks.map(\.id), [501])
        XCTAssertEqual(aliceStats.genreCounts.map(\.label), ["科幻"])
        XCTAssertTrue(otherCache.hasCached(username: "alice", subjectType: .anime))
        XCTAssertFalse(progressSeen.withLock { $0.isEmpty })

        // 显式 refresh: true 必须穿透会话内存缓存重新请求网络。
        let requestsBeforeForceRefresh = transport.recordedRequests().count
        let refreshedStatsOutcome = try await otherCache.statistics(
            for: "alice",
            subjectType: .anime,
            currentYear: 2026,
            refresh: true
        )
        guard case .success(let refreshedStats) = refreshedStatsOutcome else {
            return XCTFail("强制刷新他人统计应成功")
        }
        XCTAssertEqual(refreshedStats.totalCount, 1)
        XCTAssertGreaterThan(transport.recordedRequests().count, requestsBeforeForceRefresh)
        let requestsBeforeCoverRefresh = transport.recordedRequests().count
        let refreshedCoversOutcome = try await otherCache.coverPicks(
            for: "alice",
            subjectType: .anime,
            currentYear: 2026,
            refresh: true
        )
        guard case .success(let refreshedCovers) = refreshedCoversOutcome else {
            return XCTFail("强制刷新他人封面拼图应成功")
        }
        XCTAssertEqual(refreshedCovers.map(\.id), [501])
        XCTAssertGreaterThan(transport.recordedRequests().count, requestsBeforeCoverRefresh)

        // 本地 user_collections 仍为空（绝不污染本人收藏表），但 subjects 表已合并条目 501
        let ownCollections = try await db.userCollections(accountId: 10, subjectIds: [501])
        XCTAssertTrue(ownCollections.isEmpty)
        let mergedSubject = try await db.subject(id: 501)
        XCTAssertEqual(mergedSubject?.nameCn, "他人番剧")

        // 本人生涯统计：按逐集表正片计数
        try await db.upsertUserCollections([
            UserCollectionRecord(accountId: 10, subjectId: 501, subjectType: 2, type: 2, rate: 10, epStatus: 99, updatedAtMillis: 1_777_000_000_000)
        ])
        try await db.replaceEpisodes(
            subjectId: 501,
            episodes: [
                EpisodeBo(id: 1001, subjectId: 501, type: 0, sort: 1, airdate: "2026-04-01"),
                EpisodeBo(id: 1002, subjectId: 501, type: 0, sort: 2, airdate: "2026-04-08"),
                EpisodeBo(id: 1003, subjectId: 501, type: 1, sort: 1, airdate: "2026-04-09"),
            ],
            fetchedAtMillis: 1_777_000_000_000
        )
        try await db.replaceEpisodeWatchStates(
            accountId: 10,
            subjectId: 501,
            records: [
                EpisodeWatchStateRecord(accountId: 10, subjectId: 501, episodeId: 1001, status: 2, updatedAtMillis: 1_777_000_000_000),
                EpisodeWatchStateRecord(accountId: 10, subjectId: 501, episodeId: 1003, status: 2, updatedAtMillis: 1_777_000_000_000),
            ]
        )

        let localStatsRepo = LocalCareerStatistics(database: db, tokenStore: tokenStore, subjectRepository: subjectRepo)
        guard case .success(let career) = try await localStatsRepo.compute(currentYear: 2026, displayTimeZone: BangumiSite.bangumiTimeZone) else {
            return XCTFail("本人生涯统计应成功")
        }
        // 仅正片 1001 计入，特别篇 1003 与收藏表里的 epStatus=99 不覆盖逐集口径
        XCTAssertEqual(career.overall.episodeProgress, 1)
        XCTAssertEqual(career.byType[.anime]?.totalCount, 1)
    }

    func testOtherUserCareerStatisticsFailsFastOnPartialError() async throws {
        let db = try CacheDatabase(location: .inMemory)
        let tokenStore = TokenStore(
            backend: InMemoryTokenStorageBackend(
                initial: StoredTokenSnapshot(generation: 1, accessToken: "tok", userId: 10, username: "me")
            )
        )
        let transport = ScriptedTransport()
        transport.register(path: "/v0/users/bob/collections") { request in
            let query = request.url?.query ?? ""
            if query.contains("subject_type=2") {
                let body = """
                {
                  "total": 1,
                  "limit": 50,
                  "offset": 0,
                  "data": [
                    {
                      "subject_id": 601,
                      "subject_type": 2,
                      "type": 2,
                      "rate": 8,
                      "ep_status": 12,
                      "vol_status": 0,
                      "comment": "",
                      "private": false,
                      "tags": [],
                      "updated_at": "2026-05-01T12:00:00+08:00",
                      "subject": {
                        "id": 601,
                        "type": 2,
                        "name": "BobAnime",
                        "name_cn": "博伯番剧",
                        "short_summary": "",
                        "date": "2026-04-01",
                        "eps": 12,
                        "volumes": 0,
                        "collection_total": 1000,
                        "images": {"large": "https://lain.bgm.tv/pic/cover/l/601.jpg"},
                        "score": 8.0,
                        "rank": 200,
                        "tags": []
                      }
                    }
                  ]
                }
                """
                return (200, Data(body.utf8))
            }
            return (500, Data())
        }
        let apiClient = APIClient(transport: transport, userAgent: "ChogumiTest/1.0")
        let otherCache = OtherUserCollectionsCache(
            collectionAPI: CollectionAPI(client: apiClient),
            database: db,
            tokenStore: tokenStore
        )

        let outcome = try await otherCache.careerStatistics(
            for: "bob",
            subjectTypes: [.anime, .book],
            currentYear: 2026
        )
        guard case .failed = outcome else {
            return XCTFail("多域拉取中任一类型失败时必须向上传递错误，不能静默返回残缺统计")
        }
    }

    // MARK: - CollectionMarkCoordinator

    func testCollectionMarkCoordinatorWindowUndoCrossSubjectAndFailure() async throws {
        let db = try CacheDatabase(location: .inMemory)
        let tokenStore = TokenStore(
            backend: InMemoryTokenStorageBackend(
                initial: StoredTokenSnapshot(generation: 1, accessToken: "tok", userId: 10, username: "me")
            )
        )
        _ = try await db.mergeSubjects([
            makeSubjectSnapshot(id: 101, name: "A", updatedAtMillis: 100),
            makeSubjectSnapshot(id: 102, name: "B", updatedAtMillis: 100),
        ])
        try await db.upsertUserCollections([
            UserCollectionRecord(accountId: 10, subjectId: 101, subjectType: 2, type: CollectionType.wish.rawValue, updatedAtMillis: 100, detailsLoaded: true),
            UserCollectionRecord(accountId: 10, subjectId: 102, subjectType: 2, type: CollectionType.wish.rawValue, updatedAtMillis: 100, detailsLoaded: true),
        ])

        let patchCount = Mutex<[Int: Int]>([:])
        let failSubject102 = Mutex<Bool>(false)
        let firstCommitStarted = expectation(description: "切到另一部作品时，上一部的标记立即提交")
        let transport = ScriptedTransport()
        transport.register(path: "/v0/users/-/collections/101") { _ in
            patchCount.withLock { $0[101, default: 0] += 1 }
            firstCommitStarted.fulfill()
            return (204, Data())
        }
        transport.register(path: "/v0/users/-/collections/102") { _ in
            patchCount.withLock { $0[102, default: 0] += 1 }
            if failSubject102.withLock({ $0 }) {
                return (500, Data())
            }
            return (204, Data())
        }

        let apiClient = APIClient(transport: transport, userAgent: "ChogumiTest/1.0")
        let holds = LocalProgressHolds()
        let collectionAPI = CollectionAPI(client: apiClient)
        let subjectAPI = SubjectAPI(client: apiClient)
        let webSessions = WebSessionRepository(
            tokenStore: tokenStore,
            cipher: PlainTestCipher(),
            api: WebSessionAPI(transport: transport)
        )
        let collectionStore = CollectionStore(
            collectionAPI: collectionAPI,
            subjectAPI: subjectAPI,
            database: db,
            tokenStore: tokenStore,
            holds: holds,
            webSessions: webSessions
        )
        let watchStore = WatchStateStore(collectionAPI: collectionAPI, database: db, tokenStore: tokenStore, holds: holds)
        let epRepo = SubjectEpisodesRepository(subjectAPI: subjectAPI, database: db, tokenStore: tokenStore)
        let orchestrator = ProgressOrchestrator(episodesRepository: epRepo, watchStateStore: watchStore)

        let clockStep = Mutex<UInt64>(0)
        let gate = KeyedCommitGate()
        let actionSession = try await tokenStore.requireSession()
        let coordinator = CollectionMarkCoordinator(
            collectionStore: collectionStore,
            tokenStore: tokenStore,
            progressOrchestrator: orchestrator,
            clock: {
                clockStep.withLock { value in
                    value += 10_000
                    return value
                }
            },
            awaitCommit: { commitAt in try await gate.wait(for: commitAt) }
        )

        let origin = MarkOrigin()
        let marksStream = coordinator.observeMarks()
        var marksIterator = marksStream.makeAsyncIterator()

        // 标记 101 为在看后立刻撤销 → 不发网络请求
        coordinator.mark(origin: origin, subjectId: 101, type: .doing, expectedSession: actionSession)
        _ = await waitUntilMarks(&marksIterator) { $0.pending(for: 101)?.type == .doing }
        coordinator.undo(subjectId: 101, expectedSession: actionSession)
        _ = await waitUntilMarks(&marksIterator) { $0.pending == nil }
        XCTAssertEqual(patchCount.withLock { $0[101] ?? 0 }, 0)

        // 标记 101 为在看，再直接去标 102 为看过 → 101 应被顶掉立刻提交
        coordinator.mark(origin: origin, subjectId: 101, type: .doing, expectedSession: actionSession)
        _ = await waitUntilMarks(&marksIterator) { $0.pending(for: 101)?.type == .doing }

        failSubject102.withLock { $0 = true }
        let failureStream = coordinator.observeFailures()
        var failureIterator = failureStream.makeAsyncIterator()

        coordinator.mark(origin: origin, subjectId: 102, type: .done, expectedSession: actionSession)
        let marksFor102 = await waitUntilMarks(&marksIterator) { $0.pending(for: 102)?.type == .done && $0.types[101] == .doing }
        let commitAt102 = try XCTUnwrap(marksFor102?.pending(for: 102)?.commitAtNanos)
        await fulfillment(of: [firstCommitStarted], timeout: 2)

        // 放行 102 的窗口 → 提交失败应撤回叠加并向原 origin 报告失败
        await gate.release(for: commitAt102)
        let failure = await failureIterator.next()
        XCTAssertEqual(failure?.origin, origin)
        XCTAssertEqual(failure?.subjectId, 102)
        _ = await waitUntilMarks(&marksIterator) { $0.pending == nil && $0.types[102] == .wish }
        XCTAssertEqual(patchCount.withLock { $0[101] ?? 0 }, 1)
        XCTAssertEqual(patchCount.withLock { $0[102] ?? 0 }, 1)
        _ = try await tokenStore.installAuthenticatedSession(replacing: actionSession, accessToken: "next",
            refreshToken: nil, userId: 12, username: "next", sealedWebCookie: nil)
        let rejected = expectation(description: "旧账号的长按标记不会打开新账号的撤销窗口")
        let observer = Task {
            for await event in failureStream {
                XCTAssertEqual(event.failure, .sessionChanged)
                rejected.fulfill()
                break
            }
        }
        defer { observer.cancel() }
        coordinator.mark(origin: origin, subjectId: 101, type: .done, expectedSession: actionSession)
        await fulfillment(of: [rejected], timeout: 3)
        let afterSwitch = await coordinator.currentMarks()
        XCTAssertNil(afterSwitch.pending)

    }

    // MARK: - EpTapCoordinator

    func testEpTapCoordinatorCoalescesTapsAndRollsBackOnFailure() async throws {
        let db = try CacheDatabase(location: .inMemory)
        let tokenStore = TokenStore(
            backend: InMemoryTokenStorageBackend(
                initial: StoredTokenSnapshot(generation: 1, accessToken: "tok", userId: 10, username: "me")
            )
        )
        let today = BangumiSite.CalendarDay(year: 2026, month: 5, day: 20)
        let episodes = [
            EpisodeBo(id: 11, subjectId: 200, type: 0, sort: 1, airdate: "2026-05-01"),
            EpisodeBo(id: 12, subjectId: 200, type: 0, sort: 2, airdate: "2026-05-08"),
            EpisodeBo(id: 13, subjectId: 200, type: 1, sort: 1, airdate: "2026-05-09"),
        ]
        _ = try await db.mergeSubjects([
            makeSubjectSnapshot(id: 200, name: "Show", updatedAtMillis: 100)
        ])
        try await db.upsertUserCollections([
            UserCollectionRecord(accountId: 10, subjectId: 200, subjectType: 2, type: CollectionType.doing.rawValue, updatedAtMillis: 100, detailsLoaded: true)
        ])
        try await db.replaceEpisodes(subjectId: 200, episodes: episodes, fetchedAtMillis: 100)

        let batchCalls = Mutex<Int>(0)
        let failPatch = Mutex<Bool>(false)
        let serverDone = Mutex<Set<Int>>([])
        let transport = ScriptedTransport()
        transport.register(path: "/v0/episodes") { _ in
            let json = """
            {"total":3,"limit":100,"offset":0,"data":[
              {"id":11,"subject_id":200,"type":0,"sort":1,"airdate":"2026-05-01"},
              {"id":12,"subject_id":200,"type":0,"sort":2,"airdate":"2026-05-08"},
              {"id":13,"subject_id":200,"type":1,"sort":1,"airdate":"2026-05-09"}
            ]}
            """
            return (200, Data(json.utf8))
        }
        transport.register(path: "/v0/users/-/collections/200/episodes") { req in
            if req.httpMethod == "PATCH" {
                batchCalls.withLock { $0 += 1 }
                if failPatch.withLock({ $0 }) {
                    return (500, Data())
                }
                if let body = req.httpBody,
                   let obj = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
                   let ids = obj["episode_id"] as? [Int],
                   let status = obj["type"] as? Int {
                    serverDone.withLock { done in
                        for id in ids {
                            if status == 2 { done.insert(id) } else { done.remove(id) }
                        }
                    }
                }
                return (204, Data())
            }
            let doneIds = serverDone.withLock { $0 }
            let rows = episodes.map { ep -> [String: Any] in
                [
                    "episode": ["id": ep.id, "subject_id": 200, "type": ep.type, "sort": ep.sort, "airdate": ep.airdate],
                    "type": doneIds.contains(ep.id) ? 2 : 0,
                    "updated_at": 1_700_000_000,
                ]
            }
            let data = try! JSONSerialization.data(withJSONObject: ["total": rows.count, "limit": 100, "offset": 0, "data": rows])
            return (200, data)
        }
        transport.register(path: "/v0/users/-/collections/-/episodes/13") { _ in
            serverDone.withLock { _ = $0.insert(13) }
            return (204, Data())
        }

        let apiClient = APIClient(transport: transport, userAgent: "ChogumiTest/1.0")
        let holds = LocalProgressHolds()
        let collectionAPI = CollectionAPI(client: apiClient)
        let subjectAPI = SubjectAPI(client: apiClient)
        let webSessions = WebSessionRepository(
            tokenStore: tokenStore,
            cipher: PlainTestCipher(),
            api: WebSessionAPI(transport: transport)
        )
        let collectionStore = CollectionStore(
            collectionAPI: collectionAPI,
            subjectAPI: subjectAPI,
            database: db,
            tokenStore: tokenStore,
            holds: holds,
            webSessions: webSessions
        )
        let watchStore = WatchStateStore(collectionAPI: collectionAPI, database: db, tokenStore: tokenStore, holds: holds)
        let epRepo = SubjectEpisodesRepository(subjectAPI: subjectAPI, database: db, tokenStore: tokenStore)
        let orchestrator = ProgressOrchestrator(episodesRepository: epRepo, watchStateStore: watchStore)

        let clockStep = Mutex<UInt64>(0)
        let gate = KeyedCommitGate()
        let actionSession = try await tokenStore.requireSession()
        let coordinator = EpTapCoordinator(
            progressOrchestrator: orchestrator,
            collectionStore: collectionStore,
            watchStateStore: watchStore,
            progressHolds: holds,
            tokenStore: tokenStore,
            clock: {
                clockStep.withLock { value in
                    value += 10_000
                    return value
                }
            },
            awaitCommit: { commitAt in try await gate.wait(for: commitAt) }
        )

        let pendingStream = coordinator.observePending()
        var pendingIter = pendingStream.makeAsyncIterator()
        let activeStream = coordinator.observeActive()
        var activeIter = activeStream.makeAsyncIterator()

        let subject = ProgressSubject(subjectId: 200, subjectType: .anime, episodes: episodes)

        // 连点两次 advance：立即乐观写第 1、2 集，合并后仅发 1 次批量 PATCH
        coordinator.advance(origin: .home, subject: subject, today: today, expectedSession: actionSession)
        _ = await waitUntilPending(&pendingIter) { $0[200]?.count == 1 }
        coordinator.advance(origin: .home, subject: subject, today: today, expectedSession: actionSession)
        let pending2 = await waitUntilPending(&pendingIter) { $0[200]?.count == 2 }
        let commitAtFirst = try XCTUnwrap(pending2?[200]?.commitAtNanos)

        let optimisticStates = try await watchStore.cachedWatchStates(subjectId: 200)
        XCTAssertEqual(optimisticStates[11], .done)
        XCTAssertEqual(optimisticStates[12], .done)
        XCTAssertEqual(batchCalls.withLock { $0 }, 0)

        await gate.release(for: commitAtFirst)
        _ = await waitUntilActive(&activeIter) { $0.contains(200) }
        _ = await waitUntilActive(&activeIter) { !$0.contains(200) }
        XCTAssertEqual(batchCalls.withLock { $0 }, 1)
        XCTAssertEqual(serverDone.withLock { $0 }, [11, 12])

        // 特别篇即刻切换并提交
        coordinator.toggleSpecial(origin: .details, subject: subject, episode: episodes[2], expectedSession: actionSession)
        _ = await waitUntilActive(&activeIter) { $0.contains(200) }
        _ = await waitUntilActive(&activeIter) { !$0.contains(200) }
        let afterSpecial = try await watchStore.cachedWatchStates(subjectId: 200)
        XCTAssertEqual(afterSpecial[13], .done)

        // 失败回滚：模拟清空正片时服务端 500，应校正回服务端现状 [11, 12] 并发出错误
        failPatch.withLock { $0 = true }
        let errorStream = coordinator.observeErrors()
        var errorIter = errorStream.makeAsyncIterator()

        coordinator.watchUpTo(origin: .progress, subject: subject, target: .empty, expectedSession: actionSession)
        let pendingClear = await waitUntilPending(&pendingIter) { $0[200]?.count == 1 }
        let commitAtClear = try XCTUnwrap(pendingClear?[200]?.commitAtNanos)
        await gate.release(for: commitAtClear)
        let writeError = await errorIter.next()
        XCTAssertEqual(writeError?.origin, ProgressOrigin.progress)
        XCTAssertEqual(writeError?.subjectId, 200)
        _ = await waitUntilActive(&activeIter) { $0.contains(200) }
        _ = await waitUntilActive(&activeIter) { !$0.contains(200) }

        let rolledBack = try await watchStore.cachedWatchStates(subjectId: 200)
        XCTAssertEqual(rolledBack[11], .done)
        XCTAssertEqual(rolledBack[12], .done)

        // 已过期的三种前台动作都必须在写入第二个账号之前结束。
        _ = try await tokenStore.installAuthenticatedSession(replacing: actionSession, accessToken: "next",
            refreshToken: nil, userId: 12, username: "next", sealedWebCookie: nil)
        let rejected = expectation(description: "三个旧会话动作均已消费")
        rejected.expectedFulfillmentCount = 3
        let observer = Task {
            for await error in errorStream {
                XCTAssertEqual(error.failure, .sessionChanged)
                rejected.fulfill()
            }
        }
        defer { observer.cancel() }
        coordinator.advance(origin: .home, subject: subject, today: today, expectedSession: actionSession)
        coordinator.watchUpTo(origin: .details, subject: subject, target: .empty, expectedSession: actionSession)
        coordinator.toggleSpecial(origin: .details, subject: subject, episode: episodes[2], expectedSession: actionSession)
        await fulfillment(of: [rejected], timeout: 3)
        let nextStates = try await db.episodeWatchStates(accountId: 12, subjectId: 200)
        XCTAssertTrue(nextStates.isEmpty)

    }

    func testEpTapCoordinatorAccumulatesUncollectedBookTaps() async throws {
        let db = try CacheDatabase(location: .inMemory)
        let tokenStore = TokenStore(
            backend: InMemoryTokenStorageBackend(
                initial: StoredTokenSnapshot(generation: 1, accessToken: "tok", userId: 10, username: "me")
            )
        )
        let today = BangumiSite.CalendarDay(year: 2026, month: 5, day: 20)
        _ = try await db.mergeSubjects([
            SubjectSnapshot(
                value: SubjectRecord(
                    id: 300,
                    type: SubjectType.book.rawValue,
                    name: "Book",
                    nameCn: "未收藏书籍",
                    eps: 2,
                    volumes: 5,
                    updatedAtMillis: 100,
                    touchedAtMillis: 100
                ),
                detail: true
            )
        ])

        let recordedEpStatuses = Mutex<[Int]>([])
        let recordedCreateCount = Mutex<Int>(0)
        let currentServerEpStatus = Mutex<Int>(0)
        let transport = ScriptedTransport()
        transport.register(path: "/v0/users/-/collections/300") { req in
            if let body = req.httpBody,
               let obj = try? JSONSerialization.jsonObject(with: body) as? [String: Any] {
                if obj["type"] != nil {
                    recordedCreateCount.withLock { $0 += 1 }
                }
                if let epStatus = obj["ep_status"] as? Int {
                    recordedEpStatuses.withLock { $0.append(epStatus) }
                    currentServerEpStatus.withLock { $0 = epStatus }
                }
            }
            return (204, Data())
        }
        transport.register(path: "/v0/users/me/collections/300") { _ in
            let epStatus = currentServerEpStatus.withLock { $0 }
            let json = """
            {
              "subject_id": 300,
              "subject_type": 1,
              "type": 3,
              "rate": 0,
              "ep_status": \(epStatus),
              "vol_status": 0,
              "comment": "",
              "private": false,
              "tags": [],
              "updated_at": "2026-05-20T12:00:00+08:00"
            }
            """
            return (200, Data(json.utf8))
        }

        let apiClient = APIClient(transport: transport, userAgent: "ChogumiTest/1.0")
        let holds = LocalProgressHolds()
        let collectionAPI = CollectionAPI(client: apiClient)
        let subjectAPI = SubjectAPI(client: apiClient)
        let webSessions = WebSessionRepository(
            tokenStore: tokenStore,
            cipher: PlainTestCipher(),
            api: WebSessionAPI(transport: transport)
        )
        let collectionStore = CollectionStore(
            collectionAPI: collectionAPI,
            subjectAPI: subjectAPI,
            database: db,
            tokenStore: tokenStore,
            holds: holds,
            webSessions: webSessions
        )
        let watchStore = WatchStateStore(collectionAPI: collectionAPI, database: db, tokenStore: tokenStore, holds: holds)
        let epRepo = SubjectEpisodesRepository(subjectAPI: subjectAPI, database: db, tokenStore: tokenStore)
        let orchestrator = ProgressOrchestrator(episodesRepository: epRepo, watchStateStore: watchStore)

        let clockStep = Mutex<UInt64>(0)
        let gate = KeyedCommitGate()
        let actionSession = try await tokenStore.requireSession()
        let coordinator = EpTapCoordinator(
            progressOrchestrator: orchestrator,
            collectionStore: collectionStore,
            watchStateStore: watchStore,
            progressHolds: holds,
            tokenStore: tokenStore,
            clock: {
                clockStep.withLock { value in
                    value += 10_000
                    return value
                }
            },
            awaitCommit: { commitAt in try await gate.wait(for: commitAt) }
        )

        let pendingStream = coordinator.observePending()
        var pendingIter = pendingStream.makeAsyncIterator()
        let activeStream = coordinator.observeActive()
        var activeIter = activeStream.makeAsyncIterator()

        let uncollectedBook = ProgressSubject(
            subjectId: 300,
            subjectType: .book,
            totalEps: 2,
            totalVols: 5,
            hasCollection: false
        )

        // 防抖窗口内连点 2 次（达到上限 totalEps = 2），第 3 次应被上限拦住且不冲掉窗口
        coordinator.advance(origin: .details, subject: uncollectedBook, today: today, expectedSession: actionSession)
        _ = await waitUntilPending(&pendingIter) { $0[300]?.count == 1 }
        coordinator.advance(origin: .details, subject: uncollectedBook, today: today, expectedSession: actionSession)
        let pending2 = await waitUntilPending(&pendingIter) { $0[300]?.count == 2 }
        let commitAt2 = try XCTUnwrap(pending2?[300]?.commitAtNanos)
        coordinator.advance(origin: .details, subject: uncollectedBook, today: today, expectedSession: actionSession)
        // 用另一条目的同队列点击作为 FIFO 栅栏，确认第 3 次点击已处理完毕
        let barrierBook = ProgressSubject(subjectId: 301, subjectType: .book, totalEps: 5, hasCollection: false)
        coordinator.advance(origin: .details, subject: barrierBook, today: today, expectedSession: actionSession)
        let afterBarrier = await waitUntilPending(&pendingIter) { $0[301]?.count == 1 }
        XCTAssertEqual(afterBarrier?[300]?.count, 2)

        await gate.release(for: commitAt2)
        if let actualCommitAt = afterBarrier?[300]?.commitAtNanos, actualCommitAt != commitAt2 {
            await gate.release(for: actualCommitAt)
        }
        _ = await waitUntilActive(&activeIter) { $0.contains(300) }
        _ = await waitUntilActive(&activeIter) { !$0.contains(300) }

        XCTAssertEqual(recordedCreateCount.withLock { $0 }, 1)
        XCTAssertEqual(recordedEpStatuses.withLock { $0 }, [2])
        let persisted = try await collectionStore.cachedCollection(subjectId: 300)
        XCTAssertEqual(persisted?.epStatus, 2)
    }

    func testEpTapCoordinatorRollbackRestoresCollectionCountAndRespectsNewerIntent() async throws {
        let db = try CacheDatabase(location: .inMemory)
        let tokenStore = TokenStore(
            backend: InMemoryTokenStorageBackend(
                initial: StoredTokenSnapshot(generation: 1, accessToken: "tok", userId: 10, username: "me")
            )
        )
        let today = BangumiSite.CalendarDay(year: 2026, month: 5, day: 20)
        let episodes = [
            EpisodeBo(id: 21, subjectId: 201, type: 0, sort: 1, airdate: "2026-05-01"),
            EpisodeBo(id: 22, subjectId: 201, type: 0, sort: 2, airdate: "2026-05-08"),
            EpisodeBo(id: 23, subjectId: 201, type: 0, sort: 3, airdate: "2026-05-15"),
        ]
        _ = try await db.mergeSubjects([
            makeSubjectSnapshot(id: 201, name: "RollbackShow", updatedAtMillis: 100)
        ])
        try await db.upsertUserCollections([
            UserCollectionRecord(
                accountId: 10,
                subjectId: 201,
                subjectType: 2,
                type: CollectionType.doing.rawValue,
                epStatus: 2,
                updatedAtMillis: 100,
                detailsLoaded: true
            )
        ])
        try await db.replaceEpisodes(subjectId: 201, episodes: episodes, fetchedAtMillis: 100)
        try await db.replaceEpisodeWatchStates(
            accountId: 10,
            subjectId: 201,
            records: [
                EpisodeWatchStateRecord(accountId: 10, subjectId: 201, episodeId: 21, status: 2, updatedAtMillis: 100),
                EpisodeWatchStateRecord(accountId: 10, subjectId: 201, episodeId: 22, status: 2, updatedAtMillis: 100),
            ]
        )

        let failPatch = Mutex<Bool>(true)
        let pauseNextRefreshGet = Mutex<Bool>(false)
        let refreshGetEntered = AsyncSignal()
        let refreshGetRelease = AsyncSignal()
        let getCallCount = Mutex<Int>(0)

        let transport = ScriptedTransport()
        transport.register(path: "/v0/users/-/collections/201/episodes") { req in
            if req.httpMethod == "PATCH" {
                if failPatch.withLock({ $0 }) {
                    return (500, Data())
                }
                return (204, Data())
            }
            let call = getCallCount.withLock { value -> Int in
                value += 1
                return value
            }
            // 仅在 rollback 的刷新 GET 上阻塞（call == 6 对应第三段测试的 rollback GET）
            let shouldPause = pauseNextRefreshGet.withLock { flag -> Bool in
                guard flag && call >= 6 else { return false }
                flag = false
                return true
            }
            if shouldPause {
                refreshGetEntered.signal()
                await refreshGetRelease.wait()
            }
            let rows: [[String: Any]] = [
                [
                    "episode": ["id": 21, "subject_id": 201, "type": 0, "sort": 1, "airdate": "2026-05-01"],
                    "type": 2,
                    "updated_at": 1_700_000_000,
                ],
                [
                    "episode": ["id": 22, "subject_id": 201, "type": 0, "sort": 2, "airdate": "2026-05-08"],
                    "type": 2,
                    "updated_at": 1_700_000_000,
                ],
                [
                    "episode": ["id": 23, "subject_id": 201, "type": 0, "sort": 3, "airdate": "2026-05-15"],
                    "type": 0,
                    "updated_at": 1_700_000_000,
                ],
            ]
            let data = try! JSONSerialization.data(withJSONObject: ["total": rows.count, "limit": 100, "offset": 0, "data": rows])
            return (200, data)
        }

        let apiClient = APIClient(transport: transport, userAgent: "ChogumiTest/1.0")
        let holds = LocalProgressHolds()
        let collectionAPI = CollectionAPI(client: apiClient)
        let subjectAPI = SubjectAPI(client: apiClient)
        let webSessions = WebSessionRepository(
            tokenStore: tokenStore,
            cipher: PlainTestCipher(),
            api: WebSessionAPI(transport: transport)
        )
        let collectionStore = CollectionStore(
            collectionAPI: collectionAPI,
            subjectAPI: subjectAPI,
            database: db,
            tokenStore: tokenStore,
            holds: holds,
            webSessions: webSessions
        )
        let watchStore = WatchStateStore(collectionAPI: collectionAPI, database: db, tokenStore: tokenStore, holds: holds)
        let epRepo = SubjectEpisodesRepository(subjectAPI: subjectAPI, database: db, tokenStore: tokenStore)
        let orchestrator = ProgressOrchestrator(episodesRepository: epRepo, watchStateStore: watchStore)

        let clockStep = Mutex<UInt64>(0)
        let gate = KeyedCommitGate()
        let actionSession = try await tokenStore.requireSession()
        let coordinator = EpTapCoordinator(
            progressOrchestrator: orchestrator,
            collectionStore: collectionStore,
            watchStateStore: watchStore,
            progressHolds: holds,
            tokenStore: tokenStore,
            clock: {
                clockStep.withLock { value in
                    value += 10_000
                    return value
                }
            },
            awaitCommit: { commitAt in try await gate.wait(for: commitAt) }
        )

        let pendingStream = coordinator.observePending()
        var pendingIter = pendingStream.makeAsyncIterator()
        let activeStream = coordinator.observeActive()
        var activeIter = activeStream.makeAsyncIterator()
        let errorStream = coordinator.observeErrors()
        var errorIter = errorStream.makeAsyncIterator()

        let subject = ProgressSubject(subjectId: 201, subjectType: .anime, episodes: episodes)

        // 1. 失败的 advance：乐观写将 ep_status 推到 3，回滚刷新成功后须恢复回 2
        coordinator.advance(origin: .home, subject: subject, today: today, expectedSession: actionSession)
        let p1 = await waitUntilPending(&pendingIter) { $0[201]?.count == 1 }
        let c1 = try XCTUnwrap(p1?[201]?.commitAtNanos)
        let optimisticAdv = try await collectionStore.cachedCollection(subjectId: 201)
        XCTAssertEqual(optimisticAdv?.epStatus, 3)

        await gate.release(for: c1)
        _ = await errorIter.next()
        _ = await waitUntilActive(&activeIter) { $0.contains(201) }
        _ = await waitUntilActive(&activeIter) { !$0.contains(201) }

        let afterAdvRollback = try await collectionStore.cachedCollection(subjectId: 201)
        XCTAssertEqual(afterAdvRollback?.epStatus, 2)
        let afterAdvStates = try await watchStore.cachedWatchStates(subjectId: 201)
        XCTAssertEqual(afterAdvStates[23], EpisodeStatus.none)

        // 2. 失败的清空：乐观写将 ep_status 降到 0，回滚刷新成功后须恢复回 2
        coordinator.watchUpTo(origin: .progress, subject: subject, target: .empty, expectedSession: actionSession)
        let p2 = await waitUntilPending(&pendingIter) {
            $0[201]?.count == 1 && $0[201]?.commitAtNanos != c1
        }
        let c2 = try XCTUnwrap(p2?[201]?.commitAtNanos)
        let optimisticClr = try await collectionStore.cachedCollection(subjectId: 201)
        XCTAssertEqual(optimisticClr?.epStatus, 0)

        await gate.release(for: c2)
        _ = await errorIter.next()
        _ = await waitUntilActive(&activeIter) { $0.contains(201) }
        _ = await waitUntilActive(&activeIter) { !$0.contains(201) }

        let afterClrRollback = try await collectionStore.cachedCollection(subjectId: 201)
        XCTAssertEqual(afterClrRollback?.epStatus, 2)

        // 3. 回滚刷新途中又来新点击：旧回滚不得覆盖新点击的逐集与收藏计数
        pauseNextRefreshGet.withLock { $0 = true }
        coordinator.watchUpTo(origin: .progress, subject: subject, target: .empty, expectedSession: actionSession)
        let p3 = await waitUntilPending(&pendingIter) {
            $0[201]?.count == 1 && $0[201]?.commitAtNanos != c2
        }
        let c3 = try XCTUnwrap(p3?[201]?.commitAtNanos)
        await gate.release(for: c3)
        await refreshGetEntered.wait()

        // 在回滚 GET 未返回时发出新意图：看到第 3 集（ep_status 应为 3）
        coordinator.watchUpTo(origin: .details, subject: subject, target: .of(episodes[2]), expectedSession: actionSession)
        let p4 = await waitUntilPending(&pendingIter) {
            $0[201]?.count == 1 && $0[201]?.commitAtNanos != c3
        }
        let c4 = try XCTUnwrap(p4?[201]?.commitAtNanos)

        // 放行旧回滚的 GET（返回 2 集），等待旧提交出错收尾
        refreshGetRelease.signal()
        _ = await errorIter.next()

        let preservedCol = try await collectionStore.cachedCollection(subjectId: 201)
        let preservedStates = try await watchStore.cachedWatchStates(subjectId: 201)
        XCTAssertEqual(preservedCol?.epStatus, 3)
        XCTAssertEqual(preservedStates[23], .done)

        // 放行新意图完成清理
        failPatch.withLock { $0 = false }
        await gate.release(for: c4)
        _ = await waitUntilActive(&activeIter) { !$0.contains(201) }
    }

    func testEpTapCoordinatorPreservesBothBookUnitsWithinWindowAndRollback() async throws {
        let db = try CacheDatabase(location: .inMemory)
        let tokenStore = TokenStore(
            backend: InMemoryTokenStorageBackend(
                initial: StoredTokenSnapshot(generation: 1, accessToken: "tok", userId: 10, username: "me")
            )
        )
        let today = BangumiSite.CalendarDay(year: 2026, month: 5, day: 20)
        _ = try await db.mergeSubjects([
            SubjectSnapshot(
                value: SubjectRecord(
                    id: 305,
                    type: SubjectType.book.rawValue,
                    name: "DualUnitBook",
                    nameCn: "双单位书籍",
                    eps: 10,
                    volumes: 5,
                    updatedAtMillis: 100,
                    touchedAtMillis: 100
                ),
                detail: true
            )
        ])
        try await db.upsertUserCollections([
            UserCollectionRecord(
                accountId: 10,
                subjectId: 305,
                subjectType: SubjectType.book.rawValue,
                type: CollectionType.doing.rawValue,
                epStatus: 1,
                volStatus: 2,
                updatedAtMillis: 100,
                detailsLoaded: true
            )
        ])

        let failPatch = Mutex<Bool>(false)
        let recordedPayloads = Mutex<[[String: Int]]>([])
        let transport = ScriptedTransport()
        transport.register(path: "/v0/users/-/collections/305") { req in
            if failPatch.withLock({ $0 }) {
                return (500, Data())
            }
            if let body = req.httpBody,
               let obj = try? JSONSerialization.jsonObject(with: body) as? [String: Any] {
                var parsed: [String: Int] = [:]
                if let ep = obj["ep_status"] as? Int { parsed["ep_status"] = ep }
                if let vol = obj["vol_status"] as? Int { parsed["vol_status"] = vol }
                recordedPayloads.withLock { $0.append(parsed) }
            }
            return (204, Data())
        }

        let apiClient = APIClient(transport: transport, userAgent: "ChogumiTest/1.0")
        let holds = LocalProgressHolds()
        let collectionAPI = CollectionAPI(client: apiClient)
        let subjectAPI = SubjectAPI(client: apiClient)
        let webSessions = WebSessionRepository(
            tokenStore: tokenStore,
            cipher: PlainTestCipher(),
            api: WebSessionAPI(transport: transport)
        )
        let collectionStore = CollectionStore(
            collectionAPI: collectionAPI,
            subjectAPI: subjectAPI,
            database: db,
            tokenStore: tokenStore,
            holds: holds,
            webSessions: webSessions
        )
        let watchStore = WatchStateStore(collectionAPI: collectionAPI, database: db, tokenStore: tokenStore, holds: holds)
        let epRepo = SubjectEpisodesRepository(subjectAPI: subjectAPI, database: db, tokenStore: tokenStore)
        let orchestrator = ProgressOrchestrator(episodesRepository: epRepo, watchStateStore: watchStore)

        let clockStep = Mutex<UInt64>(0)
        let gate = KeyedCommitGate()
        let actionSession = try await tokenStore.requireSession()
        let coordinator = EpTapCoordinator(
            progressOrchestrator: orchestrator,
            collectionStore: collectionStore,
            watchStateStore: watchStore,
            progressHolds: holds,
            tokenStore: tokenStore,
            clock: {
                clockStep.withLock { value in
                    value += 10_000
                    return value
                }
            },
            awaitCommit: { commitAt in try await gate.wait(for: commitAt) }
        )

        let pendingStream = coordinator.observePending()
        var pendingIter = pendingStream.makeAsyncIterator()
        let activeStream = coordinator.observeActive()
        var activeIter = activeStream.makeAsyncIterator()
        let errorStream = coordinator.observeErrors()
        var errorIter = errorStream.makeAsyncIterator()

        let volBook = ProgressSubject(
            subjectId: 305,
            subjectType: .book,
            totalEps: 10,
            totalVols: 5,
            hasCollection: true,
            bookUnitOverride: .vol
        )
        let epBook = ProgressSubject(
            subjectId: 305,
            subjectType: .book,
            totalEps: 10,
            totalVols: 5,
            hasCollection: true,
            bookUnitOverride: .ep
        )

        // 1. 同一防抖窗口先 +1 卷再 +1 话：提交必须同时携带 vol_status=3 与 ep_status=2
        coordinator.advance(origin: .details, subject: volBook, today: today, expectedSession: actionSession)
        _ = await waitUntilPending(&pendingIter) { $0[305]?.count == 1 }
        coordinator.advance(origin: .details, subject: epBook, today: today, expectedSession: actionSession)
        let p2 = await waitUntilPending(&pendingIter) { $0[305]?.count == 2 }
        let c2 = try XCTUnwrap(p2?[305]?.commitAtNanos)

        await gate.release(for: c2)
        _ = await waitUntilActive(&activeIter) { $0.contains(305) }
        _ = await waitUntilActive(&activeIter) { !$0.contains(305) }

        XCTAssertEqual(recordedPayloads.withLock { $0 }, [["ep_status": 2, "vol_status": 3]])
        let committed = try await collectionStore.cachedCollection(subjectId: 305)
        XCTAssertEqual(committed?.epStatus, 2)
        XCTAssertEqual(committed?.volStatus, 3)

        // 2. 同一防抖窗口先 +1 卷再 +1 话，提交返回 500：失败回滚必须同时恢复 vol_status=3 与 ep_status=2
        failPatch.withLock { $0 = true }
        coordinator.advance(origin: .details, subject: volBook, today: today, expectedSession: actionSession)
        _ = await waitUntilPending(&pendingIter) { $0[305]?.count == 1 && $0[305]?.commitAtNanos != c2 }
        coordinator.advance(origin: .details, subject: epBook, today: today, expectedSession: actionSession)
        let p4 = await waitUntilPending(&pendingIter) { $0[305]?.count == 2 && $0[305]?.commitAtNanos != c2 }
        let c4 = try XCTUnwrap(p4?[305]?.commitAtNanos)

        await gate.release(for: c4)
        _ = await errorIter.next()
        _ = await waitUntilActive(&activeIter) { $0.contains(305) }
        _ = await waitUntilActive(&activeIter) { !$0.contains(305) }

        let rolledBack = try await collectionStore.cachedCollection(subjectId: 305)
        XCTAssertEqual(rolledBack?.epStatus, 2)
        XCTAssertEqual(rolledBack?.volStatus, 3)
    }

    func testEpTapCoordinatorSerializesOlderCommitPublishWithNewerOptimisticTap() async throws {
        let db = try CacheDatabase(location: .inMemory)
        let tokenStore = TokenStore(
            backend: InMemoryTokenStorageBackend(
                initial: StoredTokenSnapshot(generation: 1, accessToken: "tok", userId: 10, username: "me")
            )
        )
        let today = BangumiSite.CalendarDay(year: 2026, month: 5, day: 20)
        _ = try await db.mergeSubjects([
            SubjectSnapshot(
                value: SubjectRecord(
                    id: 306,
                    type: SubjectType.book.rawValue,
                    name: "RaceBook",
                    nameCn: "并发竞态书籍",
                    eps: 100,
                    volumes: 0,
                    updatedAtMillis: 100,
                    touchedAtMillis: 100
                ),
                detail: true
            )
        ])
        try await db.upsertUserCollections([
            UserCollectionRecord(
                accountId: 10,
                subjectId: 306,
                subjectType: SubjectType.book.rawValue,
                type: CollectionType.doing.rawValue,
                epStatus: 0,
                volStatus: 0,
                updatedAtMillis: 100,
                detailsLoaded: true
            )
        ])

        let patchGate = Mutex<(entered: AsyncSignal, release: AsyncSignal)?>(nil)
        let transport = ScriptedTransport()
        transport.register(path: "/v0/users/-/collections/306") { _ in
            if let activeGate = patchGate.withLock({ value -> (entered: AsyncSignal, release: AsyncSignal)? in
                let current = value
                value = nil
                return current
            }) {
                activeGate.entered.signal()
                await activeGate.release.wait()
            }
            return (204, Data())
        }

        let apiClient = APIClient(transport: transport, userAgent: "ChogumiTest/1.0")
        let holds = LocalProgressHolds()
        let collectionAPI = CollectionAPI(client: apiClient)
        let subjectAPI = SubjectAPI(client: apiClient)
        let webSessions = WebSessionRepository(
            tokenStore: tokenStore,
            cipher: PlainTestCipher(),
            api: WebSessionAPI(transport: transport)
        )
        let collectionStore = CollectionStore(
            collectionAPI: collectionAPI,
            subjectAPI: subjectAPI,
            database: db,
            tokenStore: tokenStore,
            holds: holds,
            webSessions: webSessions
        )
        let watchStore = WatchStateStore(collectionAPI: collectionAPI, database: db, tokenStore: tokenStore, holds: holds)
        let epRepo = SubjectEpisodesRepository(subjectAPI: subjectAPI, database: db, tokenStore: tokenStore)
        let orchestrator = ProgressOrchestrator(episodesRepository: epRepo, watchStateStore: watchStore)

        let clockStep = Mutex<UInt64>(0)
        let gate = KeyedCommitGate()
        let actionSession = try await tokenStore.requireSession()
        let coordinator = EpTapCoordinator(
            progressOrchestrator: orchestrator,
            collectionStore: collectionStore,
            watchStateStore: watchStore,
            progressHolds: holds,
            tokenStore: tokenStore,
            clock: {
                clockStep.withLock { value in
                    value += 10_000
                    return value
                }
            },
            awaitCommit: { commitAt in try await gate.wait(for: commitAt) }
        )

        let pendingStream = coordinator.observePending()
        var pendingIter = pendingStream.makeAsyncIterator()
        let activeStream = coordinator.observeActive()
        var activeIter = activeStream.makeAsyncIterator()
        let localChanges = collectionStore.observeLocalChanges()
        var localChangeIter = localChanges.makeAsyncIterator()

        let book = ProgressSubject(subjectId: 306, subjectType: .book, totalEps: 100, hasCollection: true)
        var lastCommitAt: UInt64 = 0

        // 连续 30 轮在旧提交 PATCH 返回的同一时刻触发新一轮乐观点击，旧回调绝不得覆盖新点击的进度
        for round in 1...30 {
            let expectedAfterFirst = round * 2 - 1
            let expectedAfterSecond = round * 2

            let entered = AsyncSignal()
            let release = AsyncSignal()
            patchGate.withLock { $0 = (entered, release) }

            coordinator.advance(origin: .home, subject: book, today: today, expectedSession: actionSession)
            let p1 = await waitUntilPending(&pendingIter) {
                $0[306]?.count == 1 && $0[306]?.commitAtNanos != lastCommitAt
            }
            let c1 = try XCTUnwrap(p1?[306]?.commitAtNanos)
            lastCommitAt = c1

            await gate.release(for: c1)
            await entered.wait()

            // 在旧提交结束返回时并发触发新一次点击，检验条件发布与乐观写严格串行
            if round % 2 == 0 {
                release.signal()
                coordinator.advance(origin: .home, subject: book, today: today, expectedSession: actionSession)
            } else {
                coordinator.advance(origin: .home, subject: book, today: today, expectedSession: actionSession)
                await Task.yield()
                release.signal()
            }

            let p2 = await waitUntilPending(&pendingIter) {
                $0[306]?.count == 1 && $0[306]?.commitAtNanos != lastCommitAt
            }
            let c2 = try XCTUnwrap(p2?[306]?.commitAtNanos)
            lastCommitAt = c2
            // 等待旧提交的 CollectionStore.updateCollection 收尾
            _ = await localChangeIter.next()

            let afterRace = try await collectionStore.cachedCollection(subjectId: 306)
            XCTAssertEqual(
                afterRace?.epStatus,
                expectedAfterSecond,
                "第 \(round) 轮旧提交（\(expectedAfterFirst)）覆盖了新点击（\(expectedAfterSecond)）"
            )

            // 放行新点击提交并等本轮完全静默
            await gate.release(for: c2)
            _ = await localChangeIter.next()
            _ = await waitUntilActive(&activeIter) { !$0.contains(306) }
        }
    }

    func testEpTapCoordinatorAccumulatesUncollectedBookTapsAcrossInFlightCommit() async throws {
        let db = try CacheDatabase(location: .inMemory)
        let tokenStore = TokenStore(
            backend: InMemoryTokenStorageBackend(
                initial: StoredTokenSnapshot(generation: 1, accessToken: "tok", userId: 10, username: "me")
            )
        )
        let today = BangumiSite.CalendarDay(year: 2026, month: 5, day: 20)
        _ = try await db.mergeSubjects([
            SubjectSnapshot(
                value: SubjectRecord(
                    id: 307,
                    type: SubjectType.book.rawValue,
                    name: "InFlightBook",
                    nameCn: "在途未收藏书籍",
                    eps: 10,
                    volumes: 0,
                    updatedAtMillis: 100,
                    touchedAtMillis: 100
                ),
                detail: true
            )
        ])

        let ensureEntered = AsyncSignal()
        let ensureRelease = AsyncSignal()
        let pausedFirstCreate = Mutex<Bool>(false)
        let recordedEpStatuses = Mutex<[Int]>([])
        let currentServerEpStatus = Mutex<Int>(0)

        let transport = ScriptedTransport()
        transport.register(path: "/v0/users/-/collections/307") { req in
            if let body = req.httpBody,
               let obj = try? JSONSerialization.jsonObject(with: body) as? [String: Any] {
                if obj["type"] != nil {
                    let shouldPause = pausedFirstCreate.withLock { done -> Bool in
                        guard !done else { return false }
                        done = true
                        return true
                    }
                    if shouldPause {
                        ensureEntered.signal()
                        await ensureRelease.wait()
                    }
                }
                if let epStatus = obj["ep_status"] as? Int {
                    recordedEpStatuses.withLock { $0.append(epStatus) }
                    currentServerEpStatus.withLock { $0 = epStatus }
                }
            }
            return (204, Data())
        }
        transport.register(path: "/v0/users/me/collections/307") { _ in
            let epStatus = currentServerEpStatus.withLock { $0 }
            let json = """
            {
              "subject_id": 307,
              "subject_type": 1,
              "type": 3,
              "rate": 0,
              "ep_status": \(epStatus),
              "vol_status": 0,
              "comment": "",
              "private": false,
              "tags": [],
              "updated_at": "2026-05-20T12:00:00+08:00"
            }
            """
            return (200, Data(json.utf8))
        }

        let apiClient = APIClient(transport: transport, userAgent: "ChogumiTest/1.0")
        let holds = LocalProgressHolds()
        let collectionAPI = CollectionAPI(client: apiClient)
        let subjectAPI = SubjectAPI(client: apiClient)
        let webSessions = WebSessionRepository(
            tokenStore: tokenStore,
            cipher: PlainTestCipher(),
            api: WebSessionAPI(transport: transport)
        )
        let collectionStore = CollectionStore(
            collectionAPI: collectionAPI,
            subjectAPI: subjectAPI,
            database: db,
            tokenStore: tokenStore,
            holds: holds,
            webSessions: webSessions
        )
        let watchStore = WatchStateStore(collectionAPI: collectionAPI, database: db, tokenStore: tokenStore, holds: holds)
        let epRepo = SubjectEpisodesRepository(subjectAPI: subjectAPI, database: db, tokenStore: tokenStore)
        let orchestrator = ProgressOrchestrator(episodesRepository: epRepo, watchStateStore: watchStore)

        let clockStep = Mutex<UInt64>(0)
        let gate = KeyedCommitGate()
        let actionSession = try await tokenStore.requireSession()
        let coordinator = EpTapCoordinator(
            progressOrchestrator: orchestrator,
            collectionStore: collectionStore,
            watchStateStore: watchStore,
            progressHolds: holds,
            tokenStore: tokenStore,
            clock: {
                clockStep.withLock { value in
                    value += 10_000
                    return value
                }
            },
            awaitCommit: { commitAt in try await gate.wait(for: commitAt) }
        )

        let pendingStream = coordinator.observePending()
        var pendingIter = pendingStream.makeAsyncIterator()
        let activeStream = coordinator.observeActive()
        var activeIter = activeStream.makeAsyncIterator()

        let uncollectedBook = ProgressSubject(
            subjectId: 307,
            subjectType: .book,
            totalEps: 10,
            hasCollection: false
        )

        // 窗口 1 触发提交并停在 ensureCollected 创建收藏请求途中
        coordinator.advance(origin: .details, subject: uncollectedBook, today: today, expectedSession: actionSession)
        let p1 = await waitUntilPending(&pendingIter) { $0[307]?.count == 1 }
        let c1 = try XCTUnwrap(p1?[307]?.commitAtNanos)
        await gate.release(for: c1)
        await ensureEntered.wait()

        // 在创建收藏尚未返回时发起第 2 次点击：应承接在途目标 1 累进为 2
        coordinator.advance(origin: .details, subject: uncollectedBook, today: today, expectedSession: actionSession)
        let p2 = await waitUntilPending(&pendingIter) {
            $0[307]?.count == 1 && $0[307]?.commitAtNanos != c1
        }
        let c2 = try XCTUnwrap(p2?[307]?.commitAtNanos)

        ensureRelease.signal()
        await gate.release(for: c2)
        _ = await waitUntilActive(&activeIter) { $0.contains(307) }
        _ = await waitUntilActive(&activeIter) { !$0.contains(307) }

        XCTAssertEqual(recordedEpStatuses.withLock { $0.last }, 2)
        let persisted = try await collectionStore.cachedCollection(subjectId: 307)
        XCTAssertEqual(persisted?.epStatus, 2)
    }

    func testWatchStateStoreEmitsLocalChangesImmediatelyOnSpecialToggleAndRollback() async throws {
        let db = try CacheDatabase(location: .inMemory)
        let tokenStore = TokenStore(
            backend: InMemoryTokenStorageBackend(
                initial: StoredTokenSnapshot(generation: 1, accessToken: "tok", userId: 10, username: "me")
            )
        )
        let specials = [
            EpisodeBo(id: 901, subjectId: 209, type: EpisodeType.special, sort: 1, airdate: "2026-05-01"),
            EpisodeBo(id: 902, subjectId: 209, type: EpisodeType.special, sort: 2, airdate: "2026-05-02"),
            EpisodeBo(id: 903, subjectId: 209, type: EpisodeType.special, sort: 3, airdate: "2026-05-03"),
        ]
        _ = try await db.mergeSubjects([
            makeSubjectSnapshot(id: 209, name: "SpecialsShow", updatedAtMillis: 100)
        ])
        try await db.upsertUserCollections([
            UserCollectionRecord(
                accountId: 10,
                subjectId: 209,
                subjectType: SubjectType.anime.rawValue,
                type: CollectionType.doing.rawValue,
                epStatus: 0,
                updatedAtMillis: 100,
                detailsLoaded: true
            )
        ])
        try await db.replaceEpisodes(subjectId: 209, episodes: specials, fetchedAtMillis: 100)

        let ep1Entered = AsyncSignal()
        let ep1Release = AsyncSignal()
        let ep2Entered = AsyncSignal()
        let ep2Release = AsyncSignal()
        let transport = ScriptedTransport()
        transport.register(path: "/v0/users/-/collections/-/episodes/901") { _ in
            ep1Entered.signal()
            await ep1Release.wait()
            return (204, Data())
        }
        transport.register(path: "/v0/users/-/collections/-/episodes/902") { _ in
            ep2Entered.signal()
            await ep2Release.wait()
            return (500, Data())
        }
        transport.register(path: "/v0/users/-/collections/-/episodes/903") { _ in
            return (204, Data())
        }
        transport.register(path: "/v0/users/-/collections/209/episodes") { _ in
            let rows: [[String: Any]] = [
                [
                    "episode": ["id": 901, "subject_id": 209, "type": EpisodeType.special, "sort": 1, "airdate": "2026-05-01"],
                    "type": 2,
                    "updated_at": 1_700_000_001,
                ],
                [
                    "episode": ["id": 902, "subject_id": 209, "type": EpisodeType.special, "sort": 2, "airdate": "2026-05-02"],
                    "type": 0,
                    "updated_at": 0,
                ],
                [
                    "episode": ["id": 903, "subject_id": 209, "type": EpisodeType.special, "sort": 3, "airdate": "2026-05-03"],
                    "type": 0,
                    "updated_at": 0,
                ],
            ]
            let data = try! JSONSerialization.data(withJSONObject: ["total": rows.count, "limit": 100, "offset": 0, "data": rows])
            return (200, data)
        }

        let apiClient = APIClient(transport: transport, userAgent: "ChogumiTest/1.0")
        let holds = LocalProgressHolds()
        let collectionAPI = CollectionAPI(client: apiClient)
        let subjectAPI = SubjectAPI(client: apiClient)
        let webSessions = WebSessionRepository(
            tokenStore: tokenStore,
            cipher: PlainTestCipher(),
            api: WebSessionAPI(transport: transport)
        )
        let collectionStore = CollectionStore(
            collectionAPI: collectionAPI,
            subjectAPI: subjectAPI,
            database: db,
            tokenStore: tokenStore,
            holds: holds,
            webSessions: webSessions
        )
        let watchStore = WatchStateStore(collectionAPI: collectionAPI, database: db, tokenStore: tokenStore, holds: holds)
        let epRepo = SubjectEpisodesRepository(subjectAPI: subjectAPI, database: db, tokenStore: tokenStore)
        let orchestrator = ProgressOrchestrator(episodesRepository: epRepo, watchStateStore: watchStore)
        let actionSession = try await tokenStore.requireSession()
        let coordinator = EpTapCoordinator(
            progressOrchestrator: orchestrator,
            collectionStore: collectionStore,
            watchStateStore: watchStore,
            progressHolds: holds,
            tokenStore: tokenStore
        )

        let watchChanges = watchStore.observeLocalChanges()
        var watchIter = watchChanges.makeAsyncIterator()
        let activeStream = coordinator.observeActive()
        var activeIter = activeStream.makeAsyncIterator()
        let errorStream = coordinator.observeErrors()
        var errorIter = errorStream.makeAsyncIterator()

        let subject = ProgressSubject(subjectId: 209, subjectType: .anime, episodes: specials, hasCollection: true)

        // 第 1 次点击特别篇 901：网络 PUT 挂起期间，本地响应流即刻发出变更且库内已是 .done
        coordinator.toggleSpecial(origin: .details, subject: subject, episode: specials[0], expectedSession: actionSession)
        let changed1 = await watchIter.next()
        XCTAssertEqual(changed1, [209])
        let statesAfter1 = try await watchStore.cachedWatchStates(subjectId: 209)
        XCTAssertEqual(statesAfter1[901], .done)
        await ep1Entered.wait()

        // 第 1 次 PUT 仍在途时连点特别篇 902：即便 activeSubjects 已含 209，WatchStateStore 流仍即时推送第二次乐观写
        coordinator.toggleSpecial(origin: .details, subject: subject, episode: specials[1], expectedSession: actionSession)
        let changed2 = await watchIter.next()
        XCTAssertEqual(changed2, [209])
        let statesAfter2 = try await watchStore.cachedWatchStates(subjectId: 209)
        XCTAssertEqual(statesAfter2[901], .done)
        XCTAssertEqual(statesAfter2[902], .done)

        // 放行 901 并卡住 902，再点第 3 个特别篇 903：同样零等待即时更新本地与响应流
        ep1Release.signal()
        await ep2Entered.wait()
        coordinator.toggleSpecial(origin: .details, subject: subject, episode: specials[2], expectedSession: actionSession)
        let changed3 = await watchIter.next()
        XCTAssertEqual(changed3, [209])
        let statesAfter3 = try await watchStore.cachedWatchStates(subjectId: 209)
        XCTAssertEqual(statesAfter3[903], .done)

        // 放行 902（返回 500 触发单项回滚并广播错误），同时 903 正常提交成功
        ep2Release.signal()
        let rollbackChange = await watchIter.next()
        XCTAssertEqual(rollbackChange, [209])
        let writeError = await errorIter.next()
        XCTAssertEqual(writeError?.subjectId, 209)
        _ = await waitUntilActive(&activeIter) { !$0.contains(209) }

        let finalStates = try await watchStore.cachedWatchStates(subjectId: 209)
        XCTAssertEqual(finalStates[901], .done)
        XCTAssertEqual(finalStates[902], EpisodeStatus.none)
        XCTAssertEqual(finalStates[903], .done)
    }

    func testEpTapCoordinatorSpecialRollbackReadbackDoesNotBlockSubsequentSpecialSubmit() async throws {
        let db = try CacheDatabase(location: .inMemory)
        let tokenStore = TokenStore(
            backend: InMemoryTokenStorageBackend(
                initial: StoredTokenSnapshot(generation: 1, accessToken: "tok", userId: 10, username: "me")
            )
        )
        let specials = [
            EpisodeBo(id: 911, subjectId: 210, type: EpisodeType.special, sort: 1, airdate: "2026-05-01"),
            EpisodeBo(id: 912, subjectId: 210, type: EpisodeType.special, sort: 2, airdate: "2026-05-02"),
        ]
        _ = try await db.mergeSubjects([
            makeSubjectSnapshot(id: 210, name: "NonBlockingSpecials", updatedAtMillis: 100)
        ])
        try await db.upsertUserCollections([
            UserCollectionRecord(
                accountId: 10,
                subjectId: 210,
                subjectType: SubjectType.anime.rawValue,
                type: CollectionType.doing.rawValue,
                epStatus: 0,
                updatedAtMillis: 100,
                detailsLoaded: true
            )
        ])
        try await db.replaceEpisodes(subjectId: 210, episodes: specials, fetchedAtMillis: 100)

        let readbackEntered = AsyncSignal()
        let readbackRelease = AsyncSignal()
        let submittedWhileReadbackPaused = Mutex<Bool>(false)

        let transport = ScriptedTransport()
        transport.register(path: "/v0/users/-/collections/-/episodes/911") { _ in
            return (500, Data())
        }
        transport.register(path: "/v0/users/-/collections/210/episodes") { _ in
            readbackEntered.signal()
            await readbackRelease.wait()
            let rows: [[String: Any]] = [
                [
                    "episode": ["id": 911, "subject_id": 210, "type": EpisodeType.special, "sort": 1, "airdate": "2026-05-01"],
                    "type": 0,
                    "updated_at": 0,
                ],
                [
                    "episode": ["id": 912, "subject_id": 210, "type": EpisodeType.special, "sort": 2, "airdate": "2026-05-02"],
                    "type": 0,
                    "updated_at": 0,
                ],
            ]
            let data = try! JSONSerialization.data(withJSONObject: ["total": rows.count, "limit": 100, "offset": 0, "data": rows])
            return (200, data)
        }
        transport.register(path: "/v0/users/-/collections/-/episodes/912") { _ in
            // 912 能在 911 的回滚 GET 仍挂起时抢先执行，并由自身释放该回滚 GET（若串行等待则必然死锁）
            submittedWhileReadbackPaused.withLock { $0 = true }
            readbackRelease.signal()
            return (204, Data())
        }

        let apiClient = APIClient(transport: transport, userAgent: "ChogumiTest/1.0")
        let holds = LocalProgressHolds()
        let collectionAPI = CollectionAPI(client: apiClient)
        let subjectAPI = SubjectAPI(client: apiClient)
        let webSessions = WebSessionRepository(
            tokenStore: tokenStore,
            cipher: PlainTestCipher(),
            api: WebSessionAPI(transport: transport)
        )
        let collectionStore = CollectionStore(
            collectionAPI: collectionAPI,
            subjectAPI: subjectAPI,
            database: db,
            tokenStore: tokenStore,
            holds: holds,
            webSessions: webSessions
        )
        let watchStore = WatchStateStore(collectionAPI: collectionAPI, database: db, tokenStore: tokenStore, holds: holds)
        let epRepo = SubjectEpisodesRepository(subjectAPI: subjectAPI, database: db, tokenStore: tokenStore)
        let orchestrator = ProgressOrchestrator(episodesRepository: epRepo, watchStateStore: watchStore)
        let actionSession = try await tokenStore.requireSession()
        let coordinator = EpTapCoordinator(
            progressOrchestrator: orchestrator,
            collectionStore: collectionStore,
            watchStateStore: watchStore,
            progressHolds: holds,
            tokenStore: tokenStore
        )

        let activeStream = coordinator.observeActive()
        var activeIter = activeStream.makeAsyncIterator()
        let errorStream = coordinator.observeErrors()
        var errorIter = errorStream.makeAsyncIterator()

        let subject = ProgressSubject(subjectId: 210, subjectType: .anime, episodes: specials, hasCollection: true)

        coordinator.toggleSpecial(origin: .details, subject: subject, episode: specials[0], expectedSession: actionSession)
        await readbackEntered.wait()

        coordinator.toggleSpecial(origin: .details, subject: subject, episode: specials[1], expectedSession: actionSession)
        let err = await errorIter.next()
        XCTAssertEqual(err?.subjectId, 210)
        _ = await waitUntilActive(&activeIter) { !$0.contains(210) }

        XCTAssertTrue(submittedWhileReadbackPaused.withLock { $0 })
        let finalStates = try await watchStore.cachedWatchStates(subjectId: 210)
        XCTAssertEqual(finalStates[911], EpisodeStatus.none)
        XCTAssertEqual(finalStates[912], .done)
    }

    func testEpTapCoordinatorMainRollbackPreservesPendingSpecialToggle() async throws {
        let db = try CacheDatabase(location: .inMemory)
        let tokenStore = TokenStore(
            backend: InMemoryTokenStorageBackend(
                initial: StoredTokenSnapshot(generation: 1, accessToken: "tok", userId: 10, username: "me")
            )
        )
        let today = BangumiSite.CalendarDay(year: 2026, month: 5, day: 20)
        let episodes = [
            EpisodeBo(id: 31, subjectId: 203, type: 0, sort: 1, airdate: "2026-05-01"),
            EpisodeBo(id: 32, subjectId: 203, type: 0, sort: 2, airdate: "2026-05-08"),
            EpisodeBo(id: 33, subjectId: 203, type: 1, sort: 1, airdate: "2026-05-09"),
        ]
        _ = try await db.mergeSubjects([
            makeSubjectSnapshot(id: 203, name: "SpecialPreserveShow", updatedAtMillis: 100)
        ])
        try await db.upsertUserCollections([
            UserCollectionRecord(
                accountId: 10,
                subjectId: 203,
                subjectType: 2,
                type: CollectionType.doing.rawValue,
                epStatus: 1,
                updatedAtMillis: 100,
                detailsLoaded: true
            )
        ])
        try await db.replaceEpisodes(subjectId: 203, episodes: episodes, fetchedAtMillis: 100)
        try await db.replaceEpisodeWatchStates(
            accountId: 10,
            subjectId: 203,
            records: [
                EpisodeWatchStateRecord(accountId: 10, subjectId: 203, episodeId: 31, status: 2, updatedAtMillis: 100)
            ]
        )

        let patchEntered = AsyncSignal()
        let patchRelease = AsyncSignal()
        let specialPutEntered = AsyncSignal()
        let specialPutRelease = AsyncSignal()
        let specialDoneOnServer = Mutex<Bool>(false)

        let transport = ScriptedTransport()
        transport.register(path: "/v0/users/-/collections/203/episodes") { req in
            if req.httpMethod == "PATCH" {
                patchEntered.signal()
                await patchRelease.wait()
                return (500, Data())
            }
            let spDone = specialDoneOnServer.withLock { $0 }
            let rows: [[String: Any]] = [
                [
                    "episode": ["id": 31, "subject_id": 203, "type": 0, "sort": 1, "airdate": "2026-05-01"],
                    "type": 2,
                    "updated_at": 1_700_000_000,
                ],
                [
                    "episode": ["id": 32, "subject_id": 203, "type": 0, "sort": 2, "airdate": "2026-05-08"],
                    "type": 0,
                    "updated_at": 1_700_000_000,
                ],
                [
                    "episode": ["id": 33, "subject_id": 203, "type": 1, "sort": 1, "airdate": "2026-05-09"],
                    "type": spDone ? 2 : 0,
                    "updated_at": 1_700_000_000,
                ],
            ]
            let data = try! JSONSerialization.data(withJSONObject: ["total": rows.count, "limit": 100, "offset": 0, "data": rows])
            return (200, data)
        }
        transport.register(path: "/v0/users/-/collections/-/episodes/33") { _ in
            specialPutEntered.signal()
            await specialPutRelease.wait()
            specialDoneOnServer.withLock { $0 = true }
            return (204, Data())
        }

        let apiClient = APIClient(transport: transport, userAgent: "ChogumiTest/1.0")
        let holds = LocalProgressHolds()
        let collectionAPI = CollectionAPI(client: apiClient)
        let subjectAPI = SubjectAPI(client: apiClient)
        let webSessions = WebSessionRepository(
            tokenStore: tokenStore,
            cipher: PlainTestCipher(),
            api: WebSessionAPI(transport: transport)
        )
        let collectionStore = CollectionStore(
            collectionAPI: collectionAPI,
            subjectAPI: subjectAPI,
            database: db,
            tokenStore: tokenStore,
            holds: holds,
            webSessions: webSessions
        )
        let watchStore = WatchStateStore(collectionAPI: collectionAPI, database: db, tokenStore: tokenStore, holds: holds)
        let epRepo = SubjectEpisodesRepository(subjectAPI: subjectAPI, database: db, tokenStore: tokenStore)
        let orchestrator = ProgressOrchestrator(episodesRepository: epRepo, watchStateStore: watchStore)

        let clockStep = Mutex<UInt64>(0)
        let gate = KeyedCommitGate()
        let actionSession = try await tokenStore.requireSession()
        let coordinator = EpTapCoordinator(
            progressOrchestrator: orchestrator,
            collectionStore: collectionStore,
            watchStateStore: watchStore,
            progressHolds: holds,
            tokenStore: tokenStore,
            clock: {
                clockStep.withLock { value in
                    value += 10_000
                    return value
                }
            },
            awaitCommit: { commitAt in try await gate.wait(for: commitAt) }
        )

        let pendingStream = coordinator.observePending()
        var pendingIter = pendingStream.makeAsyncIterator()
        let activeStream = coordinator.observeActive()
        var activeIter = activeStream.makeAsyncIterator()
        let errorStream = coordinator.observeErrors()
        var errorIter = errorStream.makeAsyncIterator()

        let subject = ProgressSubject(subjectId: 203, subjectType: .anime, episodes: episodes)

        // 1. 发起正片推进并在 PATCH 处停住
        coordinator.advance(origin: .home, subject: subject, today: today, expectedSession: actionSession)
        let p1 = await waitUntilPending(&pendingIter) { $0[203]?.count == 1 }
        let c1 = try XCTUnwrap(p1?[203]?.commitAtNanos)
        await gate.release(for: c1)
        await patchEntered.wait()

        // 2. 在正片提交仍在途时切换特别篇 33（乐观写 33=.done，并排队等待 subjectLock）
        coordinator.toggleSpecial(origin: .details, subject: subject, episode: episodes[2], expectedSession: actionSession)
        // 用另一条目作 FIFO 栅栏确保 toggleSpecial 已完成乐观写并进入排队
        let barrier = ProgressSubject(subjectId: 204, subjectType: .book, totalEps: 5, hasCollection: false)
        coordinator.advance(origin: .details, subject: barrier, today: today, expectedSession: actionSession)
        _ = await waitUntilPending(&pendingIter) { $0[204]?.count == 1 }

        // 3. 放行正片 PATCH 返回 500：正片回滚不应抹掉尚未落地的特别篇 33
        patchRelease.signal()
        await specialPutEntered.wait()
        let err = await errorIter.next()
        XCTAssertEqual(err?.subjectId, 203)

        // 4. 放行特别篇 PUT 返回 204 并等待条目完全静默
        specialPutRelease.signal()
        _ = await waitUntilActive(&activeIter) { !$0.contains(203) }

        let finalStates = try await watchStore.cachedWatchStates(subjectId: 203)
        let finalCollection = try await collectionStore.cachedCollection(subjectId: 203)
        XCTAssertEqual(finalStates[31], .done)
        XCTAssertEqual(finalStates[32], EpisodeStatus.none)
        XCTAssertEqual(finalStates[33], .done)
        XCTAssertEqual(finalCollection?.epStatus, 2)
    }

    func testEpTapCoordinatorCarriesBothInFlightBookUnitsAcrossWindows() async throws {
        let db = try CacheDatabase(location: .inMemory)
        let tokenStore = TokenStore(
            backend: InMemoryTokenStorageBackend(
                initial: StoredTokenSnapshot(generation: 1, accessToken: "tok", userId: 10, username: "me")
            )
        )
        let today = BangumiSite.CalendarDay(year: 2026, month: 5, day: 20)
        _ = try await db.mergeSubjects([
            SubjectSnapshot(
                value: SubjectRecord(
                    id: 308,
                    type: 1,
                    name: "CrossUnitBook",
                    nameCn: "跨单位漫画",
                    updatedAtMillis: 100,
                    touchedAtMillis: 100
                ),
                detail: true
            ),
            SubjectSnapshot(
                value: SubjectRecord(
                    id: 309,
                    type: 1,
                    name: "CrossUnitRollbackBook",
                    nameCn: "跨单位双失败漫画",
                    updatedAtMillis: 100,
                    touchedAtMillis: 100
                ),
                detail: true
            ),
            SubjectSnapshot(
                value: SubjectRecord(
                    id: 310,
                    type: 1,
                    name: "CrossUnitConfirmedVolBook",
                    nameCn: "跨单位先成后败漫画",
                    updatedAtMillis: 100,
                    touchedAtMillis: 100
                ),
                detail: true
            ),
        ])
        try await db.upsertUserCollections([
            UserCollectionRecord(
                accountId: 10,
                subjectId: 308,
                subjectType: 1,
                type: CollectionType.doing.rawValue,
                epStatus: 1,
                volStatus: 2,
                updatedAtMillis: 100,
                detailsLoaded: true
            ),
            UserCollectionRecord(
                accountId: 10,
                subjectId: 309,
                subjectType: 1,
                type: CollectionType.doing.rawValue,
                epStatus: 1,
                volStatus: 2,
                updatedAtMillis: 100,
                detailsLoaded: true
            ),
            UserCollectionRecord(
                accountId: 10,
                subjectId: 310,
                subjectType: 1,
                type: CollectionType.doing.rawValue,
                epStatus: 1,
                volStatus: 2,
                updatedAtMillis: 100,
                detailsLoaded: true
            ),
        ])

        let volPatchEntered308 = AsyncSignal()
        let volPatchRelease308 = AsyncSignal()
        let patchBodies308 = Mutex<[[String: Int]]>([])
        let patchCount308 = Mutex<Int>(0)

        let volPatchEntered309 = AsyncSignal()
        let volPatchRelease309 = AsyncSignal()
        let patchCount309 = Mutex<Int>(0)

        let volPatchEntered310 = AsyncSignal()
        let volPatchRelease310 = AsyncSignal()
        let patchCount310 = Mutex<Int>(0)

        let transport = ScriptedTransport()
        transport.register(path: "/v0/users/-/collections/308") { req in
            let body = (req.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Int] }) ?? [:]
            let index = patchCount308.withLock { count -> Int in
                count += 1
                return count
            }
            patchBodies308.withLock { $0.append(body) }
            if index == 1 {
                volPatchEntered308.signal()
                await volPatchRelease308.wait()
                return (500, Data())
            }
            return (204, Data())
        }
        transport.register(path: "/v0/users/me/collections/308") { _ in
            // 模拟 500 回读失联，聚焦新窗口是否承接旧单位
            (503, Data())
        }
        transport.register(path: "/v0/users/-/collections/309") { _ in
            let index = patchCount309.withLock { count -> Int in
                count += 1
                return count
            }
            if index == 1 {
                volPatchEntered309.signal()
                await volPatchRelease309.wait()
            }
            return (500, Data())
        }
        transport.register(path: "/v0/users/me/collections/309") { _ in
            (503, Data())
        }
        transport.register(path: "/v0/users/-/collections/310") { _ in
            let index = patchCount310.withLock { count -> Int in
                count += 1
                return count
            }
            if index == 1 {
                volPatchEntered310.signal()
                await volPatchRelease310.wait()
                return (204, Data())
            }
            return (500, Data())
        }
        transport.register(path: "/v0/users/me/collections/310") { _ in
            (503, Data())
        }

        let apiClient = APIClient(transport: transport, userAgent: "ChogumiTest/1.0")
        let holds = LocalProgressHolds()
        let collectionAPI = CollectionAPI(client: apiClient)
        let subjectAPI = SubjectAPI(client: apiClient)
        let webSessions = WebSessionRepository(
            tokenStore: tokenStore,
            cipher: PlainTestCipher(),
            api: WebSessionAPI(transport: transport)
        )
        let collectionStore = CollectionStore(
            collectionAPI: collectionAPI,
            subjectAPI: subjectAPI,
            database: db,
            tokenStore: tokenStore,
            holds: holds,
            webSessions: webSessions
        )
        let watchStore = WatchStateStore(collectionAPI: collectionAPI, database: db, tokenStore: tokenStore, holds: holds)
        let epRepo = SubjectEpisodesRepository(subjectAPI: subjectAPI, database: db, tokenStore: tokenStore)
        let orchestrator = ProgressOrchestrator(episodesRepository: epRepo, watchStateStore: watchStore)

        let clockStep = Mutex<UInt64>(0)
        let gate = KeyedCommitGate()
        let actionSession = try await tokenStore.requireSession()
        let coordinator = EpTapCoordinator(
            progressOrchestrator: orchestrator,
            collectionStore: collectionStore,
            watchStateStore: watchStore,
            progressHolds: holds,
            tokenStore: tokenStore,
            clock: {
                clockStep.withLock { value in
                    value += 10_000
                    return value
                }
            },
            awaitCommit: { commitAt in try await gate.wait(for: commitAt) }
        )

        let pendingStream = coordinator.observePending()
        var pendingIter = pendingStream.makeAsyncIterator()
        let activeStream = coordinator.observeActive()
        var activeIter = activeStream.makeAsyncIterator()
        let errorStream = coordinator.observeErrors()
        var errorIter = errorStream.makeAsyncIterator()

        // 场景 A：308 卷数提交在途时开启话数新窗口；卷数请求 500 失败后，话数窗口必须同时携带 vol_status=3 与 ep_status=2
        let volSubject308 = ProgressSubject(subjectId: 308, subjectType: .book, totalEps: 10, totalVols: 10, bookUnitOverride: .vol)
        let epSubject308 = ProgressSubject(subjectId: 308, subjectType: .book, totalEps: 10, totalVols: 10, bookUnitOverride: .ep)

        coordinator.advance(origin: .details, subject: volSubject308, today: today, expectedSession: actionSession)
        let p1 = await waitUntilPending(&pendingIter) { $0[308]?.count == 1 }
        let c1 = try XCTUnwrap(p1?[308]?.commitAtNanos)
        await gate.release(for: c1)
        await volPatchEntered308.wait()

        coordinator.advance(origin: .details, subject: epSubject308, today: today, expectedSession: actionSession)
        let p2 = await waitUntilPending(&pendingIter) { $0[308]?.count == 1 && $0[308]?.commitAtNanos != c1 }
        let c2 = try XCTUnwrap(p2?[308]?.commitAtNanos)

        volPatchRelease308.signal()
        await gate.release(for: c2)
        let err308 = await errorIter.next()
        XCTAssertEqual(err308?.subjectId, 308)
        _ = await waitUntilActive(&activeIter) { $0.contains(308) }
        _ = await waitUntilActive(&activeIter) { !$0.contains(308) }

        XCTAssertEqual(patchBodies308.withLock { $0 }, [["vol_status": 3], ["ep_status": 2, "vol_status": 3]])
        let saved308 = try await collectionStore.cachedCollection(subjectId: 308)
        XCTAssertEqual(saved308?.epStatus, 2)
        XCTAssertEqual(saved308?.volStatus, 3)

        // 场景 B：309 卷数请求与后续话数请求均 500 且无法回读时，话数窗口回滚必须把话数和卷数一并退回基线 (1, 2)
        let volSubject309 = ProgressSubject(subjectId: 309, subjectType: .book, totalEps: 10, totalVols: 10, bookUnitOverride: .vol)
        let epSubject309 = ProgressSubject(subjectId: 309, subjectType: .book, totalEps: 10, totalVols: 10, bookUnitOverride: .ep)

        coordinator.advance(origin: .details, subject: volSubject309, today: today, expectedSession: actionSession)
        let p3 = await waitUntilPending(&pendingIter) { $0[309]?.count == 1 }
        let c3 = try XCTUnwrap(p3?[309]?.commitAtNanos)
        await gate.release(for: c3)
        await volPatchEntered309.wait()

        coordinator.advance(origin: .details, subject: epSubject309, today: today, expectedSession: actionSession)
        let p4 = await waitUntilPending(&pendingIter) { $0[309]?.count == 1 && $0[309]?.commitAtNanos != c3 }
        let c4 = try XCTUnwrap(p4?[309]?.commitAtNanos)

        volPatchRelease309.signal()
        await gate.release(for: c4)
        _ = await errorIter.next()
        _ = await errorIter.next()
        _ = await waitUntilActive(&activeIter) { $0.contains(309) }
        _ = await waitUntilActive(&activeIter) { !$0.contains(309) }

        let saved309 = try await collectionStore.cachedCollection(subjectId: 309)
        XCTAssertEqual(saved309?.epStatus, 1)
        XCTAssertEqual(saved309?.volStatus, 2)

        // 场景 C：310 卷数请求成功落盘服务端 (204) 后，承接其进度的后续话数请求 500 且回读失联，回滚须保留已确认的 vol=3 并回退 ep=1
        let volSubject310 = ProgressSubject(subjectId: 310, subjectType: .book, totalEps: 10, totalVols: 10, bookUnitOverride: .vol)
        let epSubject310 = ProgressSubject(subjectId: 310, subjectType: .book, totalEps: 10, totalVols: 10, bookUnitOverride: .ep)

        coordinator.advance(origin: .details, subject: volSubject310, today: today, expectedSession: actionSession)
        let p5 = await waitUntilPending(&pendingIter) { $0[310]?.count == 1 }
        let c5 = try XCTUnwrap(p5?[310]?.commitAtNanos)
        await gate.release(for: c5)
        await volPatchEntered310.wait()

        coordinator.advance(origin: .details, subject: epSubject310, today: today, expectedSession: actionSession)
        let p6 = await waitUntilPending(&pendingIter) { $0[310]?.count == 1 && $0[310]?.commitAtNanos != c5 }
        let c6 = try XCTUnwrap(p6?[310]?.commitAtNanos)

        volPatchRelease310.signal()
        await gate.release(for: c6)
        let err310 = await errorIter.next()
        XCTAssertEqual(err310?.subjectId, 310)
        _ = await waitUntilActive(&activeIter) { $0.contains(310) }
        _ = await waitUntilActive(&activeIter) { !$0.contains(310) }

        let saved310 = try await collectionStore.cachedCollection(subjectId: 310)
        XCTAssertEqual(saved310?.epStatus, 1)
        XCTAssertEqual(saved310?.volStatus, 3)
    }

    func testEpTapCoordinatorPreservesEpisodeBaselineAcrossInFlightWindows() async throws {
        let db = try CacheDatabase(location: .inMemory)
        let tokenStore = TokenStore(
            backend: InMemoryTokenStorageBackend(
                initial: StoredTokenSnapshot(generation: 1, accessToken: "tok", userId: 10, username: "me")
            )
        )
        let today = BangumiSite.CalendarDay(year: 2026, month: 5, day: 20)
        let episodes205 = [
            EpisodeBo(id: 41, subjectId: 205, type: 0, sort: 1, airdate: "2026-05-01"),
            EpisodeBo(id: 42, subjectId: 205, type: 0, sort: 2, airdate: "2026-05-08"),
            EpisodeBo(id: 43, subjectId: 205, type: 0, sort: 3, airdate: "2026-05-15"),
        ]
        let episodes206 = [
            EpisodeBo(id: 51, subjectId: 206, type: 0, sort: 1, airdate: "2026-05-01"),
            EpisodeBo(id: 52, subjectId: 206, type: 0, sort: 2, airdate: "2026-05-08"),
            EpisodeBo(id: 53, subjectId: 206, type: 0, sort: 3, airdate: "2026-05-15"),
        ]
        _ = try await db.mergeSubjects([
            makeSubjectSnapshot(id: 205, name: "BothFailShow", updatedAtMillis: 100),
            makeSubjectSnapshot(id: 206, name: "FirstSucceedsShow", updatedAtMillis: 100),
        ])
        try await db.upsertUserCollections([
            UserCollectionRecord(
                accountId: 10,
                subjectId: 205,
                subjectType: 2,
                type: CollectionType.doing.rawValue,
                epStatus: 1,
                updatedAtMillis: 100,
                detailsLoaded: true
            ),
            UserCollectionRecord(
                accountId: 10,
                subjectId: 206,
                subjectType: 2,
                type: CollectionType.doing.rawValue,
                epStatus: 1,
                updatedAtMillis: 100,
                detailsLoaded: true
            ),
        ])
        try await db.replaceEpisodes(subjectId: 205, episodes: episodes205, fetchedAtMillis: 100)
        try await db.replaceEpisodes(subjectId: 206, episodes: episodes206, fetchedAtMillis: 100)
        try await db.replaceEpisodeWatchStates(
            accountId: 10,
            subjectId: 205,
            records: [
                EpisodeWatchStateRecord(accountId: 10, subjectId: 205, episodeId: 41, status: 2, updatedAtMillis: 100)
            ]
        )
        try await db.replaceEpisodeWatchStates(
            accountId: 10,
            subjectId: 206,
            records: [
                EpisodeWatchStateRecord(accountId: 10, subjectId: 206, episodeId: 51, status: 2, updatedAtMillis: 100)
            ]
        )

        let patchEntered205 = AsyncSignal()
        let patchRelease205 = AsyncSignal()
        let patchCount205 = Mutex<Int>(0)
        let getCount205 = Mutex<Int>(0)

        let patchEntered206 = AsyncSignal()
        let patchRelease206 = AsyncSignal()
        let patchCount206 = Mutex<Int>(0)
        let getCount206 = Mutex<Int>(0)
        let ep52ConfirmedOnServer = Mutex<Bool>(false)

        let transport = ScriptedTransport()
        transport.register(path: "/v0/users/-/collections/205/episodes") { req in
            if req.httpMethod == "PATCH" {
                let idx = patchCount205.withLock { c -> Int in
                    c += 1
                    return c
                }
                if idx == 1 {
                    patchEntered205.signal()
                    await patchRelease205.wait()
                }
                return (500, Data())
            }
            let getIdx = getCount205.withLock { c -> Int in
                c += 1
                return c
            }
            // 第 1、2 次 GET 供两次提交前读取服务端基线，回滚期间 GET 返回 503 触发本地基线回滚
            if getIdx <= 2 {
                let rows: [[String: Any]] = [
                    [
                        "episode": ["id": 41, "subject_id": 205, "type": 0, "sort": 1, "airdate": "2026-05-01"],
                        "type": 2,
                        "updated_at": 1_700_000_000,
                    ],
                ]
                let data = try! JSONSerialization.data(withJSONObject: ["total": rows.count, "limit": 100, "offset": 0, "data": rows])
                return (200, data)
            }
            return (503, Data())
        }
        transport.register(path: "/v0/users/-/collections/206/episodes") { req in
            if req.httpMethod == "PATCH" {
                let idx = patchCount206.withLock { c -> Int in
                    c += 1
                    return c
                }
                if idx == 1 {
                    patchEntered206.signal()
                    await patchRelease206.wait()
                    ep52ConfirmedOnServer.withLock { $0 = true }
                    return (204, Data())
                }
                return (500, Data())
            }
            let getIdx = getCount206.withLock { c -> Int in
                c += 1
                return c
            }
            if getIdx <= 2 {
                let ep52Done = ep52ConfirmedOnServer.withLock { $0 }
                var rows: [[String: Any]] = [
                    [
                        "episode": ["id": 51, "subject_id": 206, "type": 0, "sort": 1, "airdate": "2026-05-01"],
                        "type": 2,
                        "updated_at": 1_700_000_000,
                    ],
                ]
                if ep52Done {
                    rows.append([
                        "episode": ["id": 52, "subject_id": 206, "type": 0, "sort": 2, "airdate": "2026-05-08"],
                        "type": 2,
                        "updated_at": 1_700_000_000,
                    ])
                }
                let data = try! JSONSerialization.data(withJSONObject: ["total": rows.count, "limit": 100, "offset": 0, "data": rows])
                return (200, data)
            }
            return (503, Data())
        }

        let apiClient = APIClient(transport: transport, userAgent: "ChogumiTest/1.0")
        let holds = LocalProgressHolds()
        let collectionAPI = CollectionAPI(client: apiClient)
        let subjectAPI = SubjectAPI(client: apiClient)
        let webSessions = WebSessionRepository(
            tokenStore: tokenStore,
            cipher: PlainTestCipher(),
            api: WebSessionAPI(transport: transport)
        )
        let collectionStore = CollectionStore(
            collectionAPI: collectionAPI,
            subjectAPI: subjectAPI,
            database: db,
            tokenStore: tokenStore,
            holds: holds,
            webSessions: webSessions
        )
        let watchStore = WatchStateStore(collectionAPI: collectionAPI, database: db, tokenStore: tokenStore, holds: holds)
        let epRepo = SubjectEpisodesRepository(subjectAPI: subjectAPI, database: db, tokenStore: tokenStore)
        let orchestrator = ProgressOrchestrator(episodesRepository: epRepo, watchStateStore: watchStore)

        let clockStep = Mutex<UInt64>(0)
        let gate = KeyedCommitGate()
        let actionSession = try await tokenStore.requireSession()
        let coordinator = EpTapCoordinator(
            progressOrchestrator: orchestrator,
            collectionStore: collectionStore,
            watchStateStore: watchStore,
            progressHolds: holds,
            tokenStore: tokenStore,
            clock: {
                clockStep.withLock { value in
                    value += 10_000
                    return value
                }
            },
            awaitCommit: { commitAt in try await gate.wait(for: commitAt) }
        )

        let pendingStream = coordinator.observePending()
        var pendingIter = pendingStream.makeAsyncIterator()
        let activeStream = coordinator.observeActive()
        var activeIter = activeStream.makeAsyncIterator()
        let errorStream = coordinator.observeErrors()
        var errorIter = errorStream.makeAsyncIterator()

        // 场景 A：205 连续两轮推进均失败且服务端回读不可用，须完整退回首轮前的原始基线 (仅 41 已看，epStatus=1)
        let subject205 = ProgressSubject(subjectId: 205, subjectType: .anime, episodes: episodes205)
        coordinator.advance(origin: .home, subject: subject205, today: today, expectedSession: actionSession)
        let p1 = await waitUntilPending(&pendingIter) { $0[205]?.count == 1 }
        let c1 = try XCTUnwrap(p1?[205]?.commitAtNanos)
        await gate.release(for: c1)
        await patchEntered205.wait()

        coordinator.advance(origin: .home, subject: subject205, today: today, expectedSession: actionSession)
        let p2 = await waitUntilPending(&pendingIter) { $0[205]?.count == 1 && $0[205]?.commitAtNanos != c1 }
        let c2 = try XCTUnwrap(p2?[205]?.commitAtNanos)

        patchRelease205.signal()
        await gate.release(for: c2)
        _ = await errorIter.next()
        _ = await errorIter.next()
        _ = await waitUntilActive(&activeIter) { $0.contains(205) }
        _ = await waitUntilActive(&activeIter) { !$0.contains(205) }

        let finalStates205 = try await watchStore.cachedWatchStates(subjectId: 205)
        let finalCollection205 = try await collectionStore.cachedCollection(subjectId: 205)
        XCTAssertEqual(finalStates205[41], .done)
        XCTAssertEqual(finalStates205[42], EpisodeStatus.none)
        XCTAssertEqual(finalStates205[43], EpisodeStatus.none)
        XCTAssertEqual(finalCollection205?.epStatus, 1)

        // 场景 B：206 第 1 轮推进成功确认 (52=.done) 后第 2 轮失败且回读不可用，回滚须保留已确认的 52、仅撤回 53 (epStatus=2)
        let subject206 = ProgressSubject(subjectId: 206, subjectType: .anime, episodes: episodes206)
        coordinator.advance(origin: .home, subject: subject206, today: today, expectedSession: actionSession)
        let p3 = await waitUntilPending(&pendingIter) { $0[206]?.count == 1 }
        let c3 = try XCTUnwrap(p3?[206]?.commitAtNanos)
        await gate.release(for: c3)
        await patchEntered206.wait()

        coordinator.advance(origin: .home, subject: subject206, today: today, expectedSession: actionSession)
        let p4 = await waitUntilPending(&pendingIter) { $0[206]?.count == 1 && $0[206]?.commitAtNanos != c3 }
        let c4 = try XCTUnwrap(p4?[206]?.commitAtNanos)

        patchRelease206.signal()
        await gate.release(for: c4)
        let err206 = await errorIter.next()
        XCTAssertEqual(err206?.subjectId, 206)
        _ = await waitUntilActive(&activeIter) { $0.contains(206) }
        _ = await waitUntilActive(&activeIter) { !$0.contains(206) }

        let finalStates206 = try await watchStore.cachedWatchStates(subjectId: 206)
        let finalCollection206 = try await collectionStore.cachedCollection(subjectId: 206)
        XCTAssertEqual(finalStates206[51], .done)
        XCTAssertEqual(finalStates206[52], .done)
        XCTAssertEqual(finalStates206[53], EpisodeStatus.none)
        XCTAssertEqual(finalCollection206?.epStatus, 2)
    }

    func testEpTapCoordinatorResyncsCollectionCountAfterUncollectedSpecialToggle() async throws {
        let db = try CacheDatabase(location: .inMemory)
        let tokenStore = TokenStore(
            backend: InMemoryTokenStorageBackend(
                initial: StoredTokenSnapshot(generation: 1, accessToken: "tok", userId: 10, username: "me")
            )
        )
        let episodes207 = [
            EpisodeBo(id: 61, subjectId: 207, type: 0, sort: 1, airdate: "2026-05-01"),
            EpisodeBo(id: 62, subjectId: 207, type: 1, sort: 1, airdate: "2026-05-02"),
        ]
        let episodes208 = [
            EpisodeBo(id: 71, subjectId: 208, type: 0, sort: 1, airdate: "2026-05-01"),
            EpisodeBo(id: 72, subjectId: 208, type: 1, sort: 1, airdate: "2026-05-02"),
        ]
        _ = try await db.mergeSubjects([
            makeSubjectSnapshot(id: 207, name: "UncollectedSpecialShow", updatedAtMillis: 100),
            makeSubjectSnapshot(id: 208, name: "UncollectedSpecialFlipShow", updatedAtMillis: 100),
        ])
        try await db.replaceEpisodes(subjectId: 207, episodes: episodes207, fetchedAtMillis: 100)
        try await db.replaceEpisodes(subjectId: 208, episodes: episodes208, fetchedAtMillis: 100)

        let created207 = Mutex<Bool>(false)
        let created208 = Mutex<Bool>(false)
        let ensureEntered208 = AsyncSignal()
        let ensureRelease208 = AsyncSignal()

        let transport = ScriptedTransport()
        transport.register(path: "/v0/users/-/collections/207") { req in
            if req.httpMethod == "PATCH" && !created207.withLock({ $0 }) {
                return (404, Data())
            }
            created207.withLock { $0 = true }
            return (204, Data())
        }
        transport.register(path: "/v0/users/me/collections/207") { _ in
            let json = """
            {
              "subject_id": 207,
              "subject_type": 2,
              "type": 3,
              "rate": 0,
              "ep_status": 0,
              "vol_status": 0,
              "comment": "",
              "private": false,
              "tags": [],
              "updated_at": "2026-05-20T12:00:00+08:00"
            }
            """
            return (200, Data(json.utf8))
        }
        transport.register(path: "/v0/users/-/collections/-/episodes/62") { _ in
            (204, Data())
        }

        transport.register(path: "/v0/users/-/collections/208") { req in
            if req.httpMethod == "PATCH" && !created208.withLock({ $0 }) {
                return (404, Data())
            }
            if req.httpMethod == "POST" {
                ensureEntered208.signal()
                await ensureRelease208.wait()
            }
            created208.withLock { $0 = true }
            return (204, Data())
        }
        transport.register(path: "/v0/users/me/collections/208") { _ in
            let json = """
            {
              "subject_id": 208,
              "subject_type": 2,
              "type": 3,
              "rate": 0,
              "ep_status": 0,
              "vol_status": 0,
              "comment": "",
              "private": false,
              "tags": [],
              "updated_at": "2026-05-20T12:00:00+08:00"
            }
            """
            return (200, Data(json.utf8))
        }
        transport.register(path: "/v0/users/-/collections/-/episodes/72") { _ in
            (204, Data())
        }

        let apiClient = APIClient(transport: transport, userAgent: "ChogumiTest/1.0")
        let holds = LocalProgressHolds()
        let collectionAPI = CollectionAPI(client: apiClient)
        let subjectAPI = SubjectAPI(client: apiClient)
        let webSessions = WebSessionRepository(
            tokenStore: tokenStore,
            cipher: PlainTestCipher(),
            api: WebSessionAPI(transport: transport)
        )
        let collectionStore = CollectionStore(
            collectionAPI: collectionAPI,
            subjectAPI: subjectAPI,
            database: db,
            tokenStore: tokenStore,
            holds: holds,
            webSessions: webSessions
        )
        let watchStore = WatchStateStore(collectionAPI: collectionAPI, database: db, tokenStore: tokenStore, holds: holds)
        let epRepo = SubjectEpisodesRepository(subjectAPI: subjectAPI, database: db, tokenStore: tokenStore)
        let orchestrator = ProgressOrchestrator(episodesRepository: epRepo, watchStateStore: watchStore)

        let actionSession = try await tokenStore.requireSession()
        let coordinator = EpTapCoordinator(
            progressOrchestrator: orchestrator,
            collectionStore: collectionStore,
            watchStateStore: watchStore,
            progressHolds: holds,
            tokenStore: tokenStore
        )

        let activeStream = coordinator.observeActive()
        var activeIter = activeStream.makeAsyncIterator()

        // 场景 A：未收藏条目切换特别篇 62 -> .done，创建收藏并提交成功后收藏 epStatus 须同步为 1
        let subject207 = ProgressSubject(subjectId: 207, subjectType: .anime, episodes: episodes207, hasCollection: false)
        coordinator.toggleSpecial(origin: .details, subject: subject207, episode: episodes207[1], expectedSession: actionSession)
        _ = await waitUntilActive(&activeIter) { $0.contains(207) }
        _ = await waitUntilActive(&activeIter) { !$0.contains(207) }

        let states207 = try await watchStore.cachedWatchStates(subjectId: 207)
        let collection207 = try await collectionStore.cachedCollection(subjectId: 207)
        XCTAssertEqual(states207[62], .done)
        XCTAssertEqual(collection207?.epStatus, 1)

        // 场景 B：未收藏条目建表在途时用户立刻再次切换 72 -> .none，建表重算不得覆盖更新的特别篇意图
        let pendingStream = coordinator.observePending()
        var pendingIter = pendingStream.makeAsyncIterator()
        let subject208 = ProgressSubject(subjectId: 208, subjectType: .anime, episodes: episodes208, hasCollection: false)
        coordinator.toggleSpecial(origin: .details, subject: subject208, episode: episodes208[1], expectedSession: actionSession)
        await ensureEntered208.wait()
        coordinator.toggleSpecial(origin: .details, subject: subject208, episode: episodes208[1], expectedSession: actionSession)
        // 用另一条目作 FIFO 栅栏确保第 2 次 toggleSpecial 已在建表放行前完成乐观写 (72 -> .none)
        let barrier209 = ProgressSubject(subjectId: 209, subjectType: .book, totalEps: 5, hasCollection: false)
        coordinator.advance(origin: .details, subject: barrier209, today: BangumiSite.CalendarDay(year: 2026, month: 5, day: 20), expectedSession: actionSession)
        _ = await waitUntilPending(&pendingIter) { $0[209]?.count == 1 }
        ensureRelease208.signal()
        _ = await waitUntilActive(&activeIter) { $0.contains(208) }
        _ = await waitUntilActive(&activeIter) { !$0.contains(208) }

        let states208 = try await watchStore.cachedWatchStates(subjectId: 208)
        let collection208 = try await collectionStore.cachedCollection(subjectId: 208)
        XCTAssertEqual(states208[72], EpisodeStatus.none)
        XCTAssertEqual(collection208?.epStatus, 0)
    }

    func testEpTapCoordinatorRestoresEpisodeTimestampsOnRollback() async throws {
        let db = try CacheDatabase(location: .inMemory)
        let tokenStore = TokenStore(
            backend: InMemoryTokenStorageBackend(
                initial: StoredTokenSnapshot(generation: 1, accessToken: "tok", userId: 10, username: "me")
            )
        )
        let historicalSeconds210: Int64 = 1_700_000_000
        let historicalMillis210: Int64 = historicalSeconds210 * 1000
        let historicalMillis211: Int64 = 1_690_000_000_000
        let historicalSpecialMillis211: Int64 = 1_680_000_000_000
        let nowMillis: Int64 = 1_780_000_000_000

        let episodes210 = [
            EpisodeBo(id: 81, subjectId: 210, type: 0, sort: 1, airdate: "2023-10-01"),
            EpisodeBo(id: 82, subjectId: 210, type: 0, sort: 2, airdate: "2023-10-08"),
        ]
        let episodes211 = [
            EpisodeBo(id: 91, subjectId: 211, type: 0, sort: 1, airdate: "2023-07-01"),
            EpisodeBo(id: 92, subjectId: 211, type: 1, sort: 1, airdate: "2023-07-08"),
        ]
        _ = try await db.mergeSubjects([
            makeSubjectSnapshot(id: 210, name: "ServerTimestampRollbackShow", updatedAtMillis: historicalMillis210),
            makeSubjectSnapshot(id: 211, name: "SnapshotTimestampRollbackShow", updatedAtMillis: historicalMillis211),
        ])
        try await db.upsertUserCollections([
            UserCollectionRecord(
                accountId: 10,
                subjectId: 210,
                subjectType: 2,
                type: CollectionType.doing.rawValue,
                epStatus: 2,
                updatedAtMillis: historicalMillis210,
                detailsLoaded: true
            ),
            UserCollectionRecord(
                accountId: 10,
                subjectId: 211,
                subjectType: 2,
                type: CollectionType.doing.rawValue,
                epStatus: 2,
                updatedAtMillis: historicalMillis211,
                detailsLoaded: true
            ),
        ])
        try await db.replaceEpisodes(subjectId: 210, episodes: episodes210, fetchedAtMillis: historicalMillis210)
        try await db.replaceEpisodes(subjectId: 211, episodes: episodes211, fetchedAtMillis: historicalMillis211)
        try await db.replaceEpisodeWatchStates(
            accountId: 10,
            subjectId: 210,
            records: [
                EpisodeWatchStateRecord(accountId: 10, subjectId: 210, episodeId: 81, status: 2, updatedAtMillis: historicalMillis210),
                EpisodeWatchStateRecord(accountId: 10, subjectId: 210, episodeId: 82, status: 2, updatedAtMillis: historicalMillis210),
            ]
        )
        try await db.replaceEpisodeWatchStates(
            accountId: 10,
            subjectId: 211,
            records: [
                EpisodeWatchStateRecord(accountId: 10, subjectId: 211, episodeId: 91, status: 2, updatedAtMillis: historicalMillis211),
                EpisodeWatchStateRecord(accountId: 10, subjectId: 211, episodeId: 92, status: 2, updatedAtMillis: historicalSpecialMillis211),
            ]
        )

        let getCount211 = Mutex<Int>(0)
        let transport = ScriptedTransport()
        transport.register(path: "/v0/users/-/collections/210/episodes") { req in
            if req.httpMethod == "PATCH" {
                return (500, Data())
            }
            let rows: [[String: Any]] = [
                [
                    "episode": ["id": 81, "subject_id": 210, "type": 0, "sort": 1, "airdate": "2023-10-01"],
                    "type": 2,
                    "updated_at": historicalSeconds210,
                ],
                [
                    "episode": ["id": 82, "subject_id": 210, "type": 0, "sort": 2, "airdate": "2023-10-08"],
                    "type": 2,
                    "updated_at": historicalSeconds210,
                ],
            ]
            let data = try! JSONSerialization.data(withJSONObject: ["total": rows.count, "limit": 100, "offset": 0, "data": rows])
            return (200, data)
        }
        transport.register(path: "/v0/users/-/collections/211/episodes") { req in
            if req.httpMethod == "PATCH" {
                return (500, Data())
            }
            let idx = getCount211.withLock { c -> Int in
                c += 1
                return c
            }
            if idx == 1 {
                let rows: [[String: Any]] = [
                    [
                        "episode": ["id": 91, "subject_id": 211, "type": 0, "sort": 1, "airdate": "2023-07-01"],
                        "type": 2,
                        "updated_at": historicalMillis211 / 1000,
                    ],
                    [
                        "episode": ["id": 92, "subject_id": 211, "type": 1, "sort": 1, "airdate": "2023-07-08"],
                        "type": 2,
                        "updated_at": historicalSpecialMillis211 / 1000,
                    ],
                ]
                let data = try! JSONSerialization.data(withJSONObject: ["total": rows.count, "limit": 100, "offset": 0, "data": rows])
                return (200, data)
            }
            // 回滚期服务端不可用，强制走本地基线快照回滚
            return (503, Data())
        }
        transport.register(path: "/v0/users/-/collections/-/episodes/92") { _ in
            (500, Data())
        }

        let fixedClock = FixedTestClock(nowMillis: nowMillis)
        let apiClient = APIClient(transport: transport, userAgent: "ChogumiTest/1.0")
        let holds = LocalProgressHolds()
        let collectionAPI = CollectionAPI(client: apiClient)
        let subjectAPI = SubjectAPI(client: apiClient)
        let webSessions = WebSessionRepository(
            tokenStore: tokenStore,
            cipher: PlainTestCipher(),
            api: WebSessionAPI(transport: transport)
        )
        let collectionStore = CollectionStore(
            collectionAPI: collectionAPI,
            subjectAPI: subjectAPI,
            database: db,
            tokenStore: tokenStore,
            clock: fixedClock,
            holds: holds,
            webSessions: webSessions
        )
        let watchStore = WatchStateStore(
            collectionAPI: collectionAPI,
            database: db,
            tokenStore: tokenStore,
            clock: fixedClock,
            holds: holds
        )
        let epRepo = SubjectEpisodesRepository(subjectAPI: subjectAPI, database: db, tokenStore: tokenStore, clock: fixedClock)
        let orchestrator = ProgressOrchestrator(episodesRepository: epRepo, watchStateStore: watchStore)

        let clockStep = Mutex<UInt64>(0)
        let gate = KeyedCommitGate()
        let actionSession = try await tokenStore.requireSession()
        let coordinator = EpTapCoordinator(
            progressOrchestrator: orchestrator,
            collectionStore: collectionStore,
            watchStateStore: watchStore,
            progressHolds: holds,
            tokenStore: tokenStore,
            clock: {
                clockStep.withLock { value in
                    value += 10_000
                    return value
                }
            },
            awaitCommit: { commitAt in try await gate.wait(for: commitAt) }
        )

        let pendingStream = coordinator.observePending()
        var pendingIter = pendingStream.makeAsyncIterator()
        let activeStream = coordinator.observeActive()
        var activeIter = activeStream.makeAsyncIterator()
        let errorStream = coordinator.observeErrors()
        var errorIter = errorStream.makeAsyncIterator()

        // 场景 A：210 清空失败后服务端拉取成功，须恢复原始历史观看时间戳而非当前时刻
        let subject210 = ProgressSubject(subjectId: 210, subjectType: .anime, episodes: episodes210)
        coordinator.watchUpTo(origin: .details, subject: subject210, target: .empty, expectedSession: actionSession)
        let p1 = await waitUntilPending(&pendingIter) { $0[210]?.count == 1 }
        let c1 = try XCTUnwrap(p1?[210]?.commitAtNanos)
        await gate.release(for: c1)
        let err210 = await errorIter.next()
        XCTAssertEqual(err210?.subjectId, 210)
        _ = await waitUntilActive(&activeIter) { $0.contains(210) }
        _ = await waitUntilActive(&activeIter) { !$0.contains(210) }

        let rows210 = Dictionary(
            uniqueKeysWithValues: try await db.episodeWatchStates(accountId: 10, subjectId: 210).map { ($0.episodeId, $0) }
        )
        XCTAssertEqual(rows210[81]?.status, EpisodeStatus.done.rawValue)
        XCTAssertEqual(rows210[81]?.updatedAtMillis, historicalMillis210)
        XCTAssertEqual(rows210[82]?.status, EpisodeStatus.done.rawValue)
        XCTAssertEqual(rows210[82]?.updatedAtMillis, historicalMillis210)

        // 场景 B：211 清空失败且服务端回读 503，走本地快照回滚也须恢复正片历史时间戳
        let subject211 = ProgressSubject(subjectId: 211, subjectType: .anime, episodes: episodes211)
        coordinator.watchUpTo(origin: .details, subject: subject211, target: .empty, expectedSession: actionSession)
        let p2 = await waitUntilPending(&pendingIter) { $0[211]?.count == 1 }
        let c2 = try XCTUnwrap(p2?[211]?.commitAtNanos)
        await gate.release(for: c2)
        let err211Main = await errorIter.next()
        XCTAssertEqual(err211Main?.subjectId, 211)
        _ = await waitUntilActive(&activeIter) { $0.contains(211) }
        _ = await waitUntilActive(&activeIter) { !$0.contains(211) }

        let rows211AfterMain = Dictionary(
            uniqueKeysWithValues: try await db.episodeWatchStates(accountId: 10, subjectId: 211).map { ($0.episodeId, $0) }
        )
        XCTAssertEqual(rows211AfterMain[91]?.status, EpisodeStatus.done.rawValue)
        XCTAssertEqual(rows211AfterMain[91]?.updatedAtMillis, historicalMillis211)

        // 场景 C：211 特别篇 92 清空失败且服务端回读 503，走本地快照回滚也须恢复特别篇历史时间戳
        coordinator.toggleSpecial(origin: .details, subject: subject211, episode: episodes211[1], expectedSession: actionSession)
        let err211Sp = await errorIter.next()
        XCTAssertEqual(err211Sp?.subjectId, 211)
        _ = await waitUntilActive(&activeIter) { $0.contains(211) }
        _ = await waitUntilActive(&activeIter) { !$0.contains(211) }

        let rows211AfterSpecial = Dictionary(
            uniqueKeysWithValues: try await db.episodeWatchStates(accountId: 10, subjectId: 211).map { ($0.episodeId, $0) }
        )
        XCTAssertEqual(rows211AfterSpecial[92]?.status, EpisodeStatus.done.rawValue)
        XCTAssertEqual(rows211AfterSpecial[92]?.updatedAtMillis, historicalSpecialMillis211)
    }

    func testEpTapCoordinatorWatchUpToSuppressesIncrementBadgeAndAdvanceRestartsAtOne() async throws {
        let db = try CacheDatabase(location: .inMemory)
        let tokenStore = TokenStore(
            backend: InMemoryTokenStorageBackend(
                initial: StoredTokenSnapshot(generation: 1, accessToken: "tok", userId: 10, username: "me")
            )
        )
        let today = BangumiSite.CalendarDay(year: 2026, month: 5, day: 20)
        let episodes = [
            EpisodeBo(id: 301, subjectId: 220, type: 0, sort: 1, airdate: "2026-05-01"),
            EpisodeBo(id: 302, subjectId: 220, type: 0, sort: 2, airdate: "2026-05-08"),
            EpisodeBo(id: 303, subjectId: 220, type: 0, sort: 3, airdate: "2026-05-15"),
        ]
        _ = try await db.mergeSubjects([
            makeSubjectSnapshot(id: 220, name: "BadgeShow", updatedAtMillis: 100)
        ])
        try await db.upsertUserCollections([
            UserCollectionRecord(
                accountId: 10,
                subjectId: 220,
                subjectType: 2,
                type: CollectionType.doing.rawValue,
                updatedAtMillis: 100,
                detailsLoaded: true
            )
        ])
        try await db.replaceEpisodes(subjectId: 220, episodes: episodes, fetchedAtMillis: 100)

        let transport = ScriptedTransport()
        transport.register(path: "/v0/users/-/collections/220/episodes") { _ in
            (204, Data())
        }
        let apiClient = APIClient(transport: transport, userAgent: "ChogumiTest/1.0")
        let holds = LocalProgressHolds()
        let collectionAPI = CollectionAPI(client: apiClient)
        let subjectAPI = SubjectAPI(client: apiClient)
        let webSessions = WebSessionRepository(
            tokenStore: tokenStore,
            cipher: PlainTestCipher(),
            api: WebSessionAPI(transport: transport)
        )
        let collectionStore = CollectionStore(
            collectionAPI: collectionAPI,
            subjectAPI: subjectAPI,
            database: db,
            tokenStore: tokenStore,
            holds: holds,
            webSessions: webSessions
        )
        let watchStore = WatchStateStore(collectionAPI: collectionAPI, database: db, tokenStore: tokenStore, holds: holds)
        let epRepo = SubjectEpisodesRepository(subjectAPI: subjectAPI, database: db, tokenStore: tokenStore)
        let orchestrator = ProgressOrchestrator(episodesRepository: epRepo, watchStateStore: watchStore)

        let clockStep = Mutex<UInt64>(0)
        let gate = KeyedCommitGate()
        let actionSession = try await tokenStore.requireSession()
        let coordinator = EpTapCoordinator(
            progressOrchestrator: orchestrator,
            collectionStore: collectionStore,
            watchStateStore: watchStore,
            progressHolds: holds,
            tokenStore: tokenStore,
            clock: {
                clockStep.withLock { value in
                    value += 10_000
                    return value
                }
            },
            awaitCommit: { commitAt in try await gate.wait(for: commitAt) }
        )

        let pendingStream = coordinator.observePending()
        var pendingIter = pendingStream.makeAsyncIterator()
        let activeStream = coordinator.observeActive()
        var activeIter = activeStream.makeAsyncIterator()

        let subject = ProgressSubject(subjectId: 220, subjectType: .anime, episodes: episodes)

        // 1. 直接点单集卡片向前跳（watchUpTo）：保持 count 累加但绝不触发底部 +1 增量角标
        coordinator.watchUpTo(origin: .details, subject: subject, target: EpisodeProgressTarget.of(episodes[0]), expectedSession: actionSession)
        let pendingForward = await waitUntilPending(&pendingIter) { $0[220]?.count == 1 }
        XCTAssertEqual(pendingForward?[220]?.showsIncrementBadge, false)

        // 2. 回退清空单集进度（watchUpTo .empty）：同样绝不弹出 +1 增量角标
        coordinator.watchUpTo(origin: .details, subject: subject, target: .empty, expectedSession: actionSession)
        let pendingBackward = await waitUntilPending(&pendingIter) { $0[220]?.count == 2 }
        XCTAssertEqual(pendingBackward?[220]?.showsIncrementBadge, false)
        let backwardCommitAt = try XCTUnwrap(pendingBackward?[220]?.commitAtNanos)

        // 3. 在同一窗口紧接点击快捷推进（advance）：重新从 +1 开始并展示增量角标
        coordinator.advance(origin: .details, subject: subject, today: today, expectedSession: actionSession)
        let pendingAdvance1 = await waitUntilPending(&pendingIter) {
            guard let entry = $0[220] else { return false }
            return entry.commitAtNanos != backwardCommitAt
        }
        XCTAssertEqual(pendingAdvance1?[220]?.count, 1)
        XCTAssertEqual(pendingAdvance1?[220]?.showsIncrementBadge, true)
        let advance1CommitAt = try XCTUnwrap(pendingAdvance1?[220]?.commitAtNanos)

        // 4. 连续第二次点击快捷推进：累加至 +2
        coordinator.advance(origin: .details, subject: subject, today: today, expectedSession: actionSession)
        let pendingAdvance2 = await waitUntilPending(&pendingIter) {
            guard let entry = $0[220] else { return false }
            return entry.commitAtNanos != advance1CommitAt
        }
        XCTAssertEqual(pendingAdvance2?[220]?.count, 2)
        XCTAssertEqual(pendingAdvance2?[220]?.showsIncrementBadge, true)
        let commitAt = try XCTUnwrap(pendingAdvance2?[220]?.commitAtNanos)

        await gate.release(for: commitAt)
        _ = await waitUntilActive(&activeIter) { $0.contains(220) }
        _ = await waitUntilActive(&activeIter) { !$0.contains(220) }
    }

    // MARK: - Test Support

    private func makeSubjectSnapshot(id: Int, name: String, updatedAtMillis: Int64) -> SubjectSnapshot {
        SubjectSnapshot(
            value: SubjectRecord(
                id: id,
                type: 2,
                name: name,
                nameCn: name,
                updatedAtMillis: updatedAtMillis,
                touchedAtMillis: updatedAtMillis
            ),
            detail: true
        )
    }

    private func waitUntilMarks(
        _ iterator: inout AsyncStream<CollectionMarks>.Iterator,
        predicate: (CollectionMarks) -> Bool
    ) async -> CollectionMarks? {
        while let value = await iterator.next() {
            if predicate(value) { return value }
        }
        return nil
    }

    private func waitUntilPending(
        _ iterator: inout AsyncStream<[Int: EpPendingVisual]>.Iterator,
        predicate: ([Int: EpPendingVisual]) -> Bool
    ) async -> [Int: EpPendingVisual]? {
        while let value = await iterator.next() {
            if predicate(value) { return value }
        }
        return nil
    }

    private func waitUntilActive(
        _ iterator: inout AsyncStream<Set<Int>>.Iterator,
        predicate: (Set<Int>) -> Bool
    ) async -> Set<Int>? {
        while let value = await iterator.next() {
            if predicate(value) { return value }
        }
        return nil
    }
}

private struct FixedTestClock: AppClock {
    let nowMillisValue: Int64
    init(nowMillis: Int64) { self.nowMillisValue = nowMillis }
    func nowMillis() -> Int64 { nowMillisValue }
}

private struct StaticNsfwController: NsfwControlling {
    let allowed: Bool
    func showNsfw(for session: AccountSession) async -> Bool { allowed }
}

private struct PlainTestCipher: CookieCipher {
    func seal(_ plaintext: String) -> String? { plaintext }
    func open(_ sealed: String) -> String? { sealed }
}

private final class KeyedCommitGate: Sendable {
    private struct State: Sendable {
        var waiters: [UInt64: CheckedContinuation<Void, any Error>] = [:]
        var released: Set<UInt64> = []
    }

    private let state = Mutex(State())

    func wait(for key: UInt64) async throws {
        try await withTaskCancellationHandler(operation: {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                if Task.isCancelled {
                    continuation.resume(throwing: CancellationError())
                    return
                }
                let alreadyReleased: Bool = state.withLock { state in
                    if state.released.remove(key) != nil {
                        return true
                    }
                    state.waiters[key] = continuation
                    return false
                }
                if alreadyReleased {
                    continuation.resume()
                }
            }
        }, onCancel: {
            let removed = state.withLock { $0.waiters.removeValue(forKey: key) }
            removed?.resume(throwing: CancellationError())
        })
    }

    func release(for key: UInt64) async {
        let waiter: CheckedContinuation<Void, any Error>? = state.withLock { state in
            if let existing = state.waiters.removeValue(forKey: key) {
                return existing
            }
            state.released.insert(key)
            return nil
        }
        waiter?.resume()
    }
}

private final class AsyncSignal: Sendable {
    private struct State: Sendable {
        var signaled = false
        var waiters: [CheckedContinuation<Void, Never>] = []
    }

    private let state = Mutex(State())

    func signal() {
        let waiters = state.withLock { state -> [CheckedContinuation<Void, Never>] in
            state.signaled = true
            let list = state.waiters
            state.waiters.removeAll()
            return list
        }
        for waiter in waiters {
            waiter.resume()
        }
    }

    func wait() async {
        await withCheckedContinuation { continuation in
            let alreadySignaled = state.withLock { state -> Bool in
                if state.signaled {
                    return true
                }
                state.waiters.append(continuation)
                return false
            }
            if alreadySignaled {
                continuation.resume()
            }
        }
    }
}

private final class ScriptedTransport: HTTPTransport {
    private let handlers = Mutex<[String: @Sendable (URLRequest) async -> (Int, Data)]>([:])
    private let requests = Mutex<[URLRequest]>([])

    func register(path: String, handler: @escaping @Sendable (URLRequest) async -> (Int, Data)) {
        handlers.withLock { $0[path] = handler }
    }

    func recordedRequests() -> [URLRequest] {
        requests.withLock { $0 }
    }

    func perform(_ request: URLRequest, followRedirects: Bool) async throws -> (Data, HTTPURLResponse) {
        requests.withLock { $0.append(request) }
        let url = request.url ?? URL(string: "https://api.bgm.tv")!
        let path = url.path
        let handler = handlers.withLock { $0[path] }
        let (status, data) = await handler?(request) ?? (404, Data())
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
        return (data, response)
    }
}

private extension Outcome {
    var isSuccess: Bool {
        if case .success = self { return true }
        return false
    }
}
