@testable import ChogumiData
import ChogumiModel
import ChogumiNetwork
import Synchronization
import XCTest

private final class RegressionStubTransport: HTTPTransport {
    typealias Handler = @Sendable (URLRequest, Int) async throws -> (Data, HTTPURLResponse)

    private struct State: Sendable {
        var requests: [URLRequest] = []
    }

    private let state = Mutex(State())
    private let handler: Handler

    init(handler: @escaping Handler) {
        self.handler = handler
    }

    var requests: [URLRequest] {
        state.withLock { $0.requests }
    }

    func perform(_ request: URLRequest, followRedirects: Bool) async throws -> (Data, HTTPURLResponse) {
        let index = state.withLock { s -> Int in
            let i = s.requests.count
            s.requests.append(request)
            return i
        }
        return try await handler(request, index)
    }

    static func response(_ request: URLRequest, status: Int, headers: [String: String] = [:]) -> HTTPURLResponse {
        HTTPURLResponse(
            url: request.url ?? BangumiSite.apiV0BaseURL,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: headers
        )!
    }
}

private actor AsyncGateSignal {
    private var signalled = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func signal() {
        guard !signalled else { return }
        signalled = true
        let pending = waiters
        waiters.removeAll()
        pending.forEach { $0.resume() }
    }

    func wait() async {
        if signalled { return }
        await withCheckedContinuation { continuation in
            if signalled {
                continuation.resume()
            } else {
                waiters.append(continuation)
            }
        }
    }
}

private final class RegressionClock: AppClock {
    private let millis: Mutex<Int64>
    init(_ initial: Int64) { self.millis = Mutex(initial) }
    func nowMillis() -> Int64 { millis.withLock { $0 } }
    func advance(by delta: Int64) { millis.withLock { $0 += delta } }
}

private struct RegressionPlainCipher: CookieCipher {
    func seal(_ plainText: String) -> String? { "enc:\(plainText)" }
    func open(_ cipherText: String) -> String? {
        cipherText.hasPrefix("enc:") ? String(cipherText.dropFirst(4)) : nil
    }
}

final class ReviewFindingsRegressionTests: XCTestCase {
    func testDefaultTokenRefresherCoalescesConcurrentRefreshFailuresForSameToken() async throws {
        let backend = InMemoryTokenStorageBackend(
            initial: StoredTokenSnapshot(
                generation: 1,
                accessToken: "expired_tok",
                refreshToken: "rt_1",
                userId: 10,
                username: "u10"
            )
        )
        let tokenStore = TokenStore(backend: backend)
        let enteredRefresh = AsyncGateSignal()
        let releaseRefresh = AsyncGateSignal()
        let callCount = Mutex(0)

        let transport = RegressionStubTransport { request, _ in
            callCount.withLock { $0 += 1 }
            await enteredRefresh.signal()
            await releaseRefresh.wait()
            return (Data(), RegressionStubTransport.response(request, status: 500))
        }
        let client = APIClient.tokenClient(transport: transport, appVersion: "1.0")
        let config = AuthConfig(clientId: "cid", clientSecret: "csec", redirectURI: "chogumi://cb")
        let refresher = DefaultTokenRefresher(authAPI: AuthAPI(client: client, config: config), tokenStore: tokenStore)

        let t1 = Task { try await refresher.refresh(rejectedAccessToken: "expired_tok") }
        await enteredRefresh.wait()
        let t2 = Task { try await refresher.refresh(rejectedAccessToken: "expired_tok") }
        let t3 = Task { try await refresher.refresh(rejectedAccessToken: "expired_tok") }
        // 让等待者进入排队点
        await Task.yield()
        await Task.yield()
        await releaseRefresh.signal()

        let results = try await [t1.value, t2.value, t3.value]
        XCTAssertEqual(results, [false, false, false])
        XCTAssertEqual(callCount.withLock { $0 }, 1, "并发 401 对同一过期令牌失败时应共享单飞结果，仅发一次刷新请求")
    }

    func testTagCatalogRepositoryPersistsInitialFailureBackoff() async throws {
        let db = try CacheDatabase(location: .inMemory)
        let tokenStore = TokenStore(backend: InMemoryTokenStorageBackend())
        let clock = RegressionClock(1_000_000_000)
        let calls = Mutex(0)
        let transport = RegressionStubTransport { request, _ in
            calls.withLock { $0 += 1 }
            return (Data(), RegressionStubTransport.response(request, status: 500))
        }
        let nextAPI = NextAPI(client: APIClient(transport: transport, userAgent: "Chogumi/test"))
        let repo = TagCatalogRepository(
            nextAPI: nextAPI,
            database: db,
            nsfwFilter: StaticNsfwFilter(showNsfw: false),
            tokenStore: tokenStore,
            clock: clock
        )

        let first = try await repo.refreshIfNeeded(type: .anime)
        if case .success = first { XCTFail("Expected failure on initial 500") }
        let meta = try await db.tagCatalogMeta(type: SubjectType.anime.rawValue)
        XCTAssertEqual(meta?.refreshedAtMillis, 0, "空库首次拉取失败不应伪造已完成快照时间")
        XCTAssertEqual(meta?.retryAfterMillis, clock.nowMillis() + TagCatalogRepository.failureBackoffMillis, "空库首次拉取失败应写入 5 分钟退避截止时刻")

        // 1 分钟后再次调用应在退避期内跳过网络请求。
        clock.advance(by: 60 * 1000)
        let duringBackoff = try await repo.refreshIfNeeded(type: .anime)
        if case .failed(let f) = duringBackoff {
            XCTFail("Expected backoff skip, got failure \(f)")
        }
        XCTAssertEqual(calls.withLock { $0 }, 1, "5 分钟退避期内不应重复发起网络拉取")

        // 5 分钟退避期满后再次失败：空库仍应返回失败，并重新延后 5 分钟退避窗口。
        clock.advance(by: 4 * 60 * 1000)
        let retryAfterExpiry = try await repo.refreshIfNeeded(type: .anime)
        if case .success = retryAfterExpiry {
            XCTFail("空库在退避期满后重试再次失败时，仍应返回失败而非误当成已有快照成功")
        }
        XCTAssertEqual(calls.withLock { $0 }, 2, "退避期满后应重新尝试拉取一次")

        clock.advance(by: 60 * 1000)
        let duringRenewedBackoff = try await repo.refreshIfNeeded(type: .anime)
        if case .failed(let f) = duringRenewedBackoff {
            XCTFail("Expected renewed backoff skip, got failure \(f)")
        }
        XCTAssertEqual(calls.withLock { $0 }, 2, "重试失败后必须续期 5 分钟退避，不可在退避期内每次调用都打满分页")
    }

    func testWriteFenceSerializesStaleReadPublishAgainstConcurrentWrite() async throws {
        let fence = WriteFence<String>()
        let session = AccountSession(generation: 1, userId: 7, username: "u7", hasToken: true)
        let readEnteredPublish = AsyncGateSignal()
        let releaseReadPublish = AsyncGateSignal()
        let publishedLog = Mutex<[String]>([])

        let readTask = Task {
            try await fence.read(
                for: session,
                fetch: { "stale_before_write" },
                publish: { value in
                    await readEnteredPublish.signal()
                    await releaseReadPublish.wait()
                    publishedLog.withLock { $0.append("read:\(value)") }
                }
            )
        }

        await readEnteredPublish.wait()

        // 读已进入 publish 阶段但未完成时，并发写到达：写必须排队等待读发布完成再发布，不能被旧读后写覆盖。
        let writeTask = Task {
            try await fence.write(for: session) {
                publishedLog.withLock { $0.append("write:fresh") }
            }
        }
        await Task.yield()
        await Task.yield()
        await releaseReadPublish.signal()

        _ = try await readTask.value
        try await writeTask.value

        let log = publishedLog.withLock { $0 }
        XCTAssertEqual(log.last, "write:fresh", "最终发布结果必须是写操作的值，旧读不得在写之后覆盖发布")
    }

    func testCollectionStorePreservesBookProgressWithoutCachedSubjectMetadata() async throws {
        let backend = InMemoryTokenStorageBackend(
            initial: StoredTokenSnapshot(generation: 1, accessToken: "tok", userId: 7, username: "u7")
        )
        let tokenStore = TokenStore(backend: backend)
        let session = try await tokenStore.requireSession()
        let db = try CacheDatabase(location: .inMemory)

        // 本地 subjects 表与 user_collections 表均为空，未缓存书籍 901 的元数据。
        let transport = RegressionStubTransport { request, _ in
            if request.httpMethod == "GET", request.url?.path == "/v0/subjects/901" {
                let body = """
                {
                    "id": 901,
                    "type": 1,
                    "name": "Book 901",
                    "name_cn": "书籍 901",
                    "summary": "",
                    "nsfw": false,
                    "locked": false,
                    "platform": "漫画",
                    "images": {"large": "", "common": "", "medium": "", "small": "", "grid": ""},
                    "volumes": 10,
                    "eps": 50,
                    "total_episodes": 50,
                    "rating": {"rank": 0, "total": 0, "count": {}, "score": 0},
                    "collection": {"wish": 0, "collect": 0, "doing": 0, "on_hold": 0, "dropped": 0},
                    "meta_tags": [],
                    "tags": []
                }
                """
                return (Data(body.utf8), RegressionStubTransport.response(request, status: 200))
            }
            if request.httpMethod == "GET", request.url?.path == "/v0/users/u7/collections/901" {
                let body = #"{"subject_id":901,"subject_type":1,"type":3,"rate":0,"ep_status":0,"vol_status":4,"comment":"","tags":[],"private":false,"updated_at":"2026-10-01T00:00:00Z"}"#
                return (Data(body.utf8), RegressionStubTransport.response(request, status: 200))
            }
            if request.httpMethod == "PATCH", request.url?.path == "/v0/users/-/collections/901" {
                return (Data(), RegressionStubTransport.response(request, status: 204))
            }
            return (Data(), RegressionStubTransport.response(request, status: 500))
        }
        let apiClient = APIClient(transport: transport, userAgent: "Chogumi/test")
        let store = CollectionStore(
            collectionAPI: CollectionAPI(client: apiClient),
            subjectAPI: SubjectAPI(client: apiClient),
            database: db,
            tokenStore: tokenStore,
            clock: RegressionClock(1_000),
            webSessions: WebSessionRepository(
                tokenStore: tokenStore,
                cipher: RegressionPlainCipher(),
                api: WebSessionAPI(transport: transport)
            )
        )

        let outcome = try await store.updateCollection(
            subjectId: 901,
            modify: CollectionModify(volStatus: 4),
            expectedSession: session
        )
        if case .failed(let failure) = outcome {
            XCTFail("Expected book volStatus update to succeed, got \(failure)")
        }

        let patchRequest = transport.requests.first { $0.httpMethod == "PATCH" }
        XCTAssertNotNil(patchRequest, "书籍未缓存元数据时不应因误判非书籍而跳过 PATCH")
        let patchBody = String(data: patchRequest?.httpBody ?? Data(), encoding: .utf8) ?? ""
        XCTAssertTrue(patchBody.contains(#""vol_status":4"#), "PATCH 请求体必须保留书籍 vol_status")
    }

    func testCollectionStoreCreatesUncollectedBookWithProgressWithoutCachedMetadata() async throws {
        let backend = InMemoryTokenStorageBackend(
            initial: StoredTokenSnapshot(generation: 1, accessToken: "tok", userId: 7, username: "u7")
        )
        let tokenStore = TokenStore(backend: backend)
        let session = try await tokenStore.requireSession()
        let db = try CacheDatabase(location: .inMemory)
        let created = Mutex(false)

        let transport = RegressionStubTransport { request, _ in
            if request.httpMethod == "GET", request.url?.path == "/v0/subjects/902" {
                let body = """
                {
                    "id": 902,
                    "type": 1,
                    "name": "Book 902",
                    "name_cn": "书籍 902",
                    "summary": "",
                    "nsfw": false,
                    "locked": false,
                    "platform": "漫画",
                    "images": {"large": "", "common": "", "medium": "", "small": "", "grid": ""},
                    "volumes": 10,
                    "eps": 50,
                    "total_episodes": 50,
                    "rating": {"rank": 0, "total": 0, "count": {}, "score": 0},
                    "collection": {"wish": 0, "collect": 0, "doing": 0, "on_hold": 0, "dropped": 0},
                    "meta_tags": [],
                    "tags": []
                }
                """
                return (Data(body.utf8), RegressionStubTransport.response(request, status: 200))
            }
            if request.httpMethod == "PATCH", request.url?.path == "/v0/users/-/collections/902" {
                return (Data(), RegressionStubTransport.response(request, status: 404))
            }
            if request.httpMethod == "POST", request.url?.path == "/v0/users/-/collections/902" {
                created.withLock { $0 = true }
                return (Data(), RegressionStubTransport.response(request, status: 202))
            }
            if request.httpMethod == "GET", request.url?.path == "/v0/users/u7/collections/902" {
                if created.withLock({ $0 }) {
                    let body = #"{"subject_id":902,"subject_type":1,"type":3,"rate":0,"ep_status":3,"vol_status":1,"comment":"","tags":[],"private":false,"updated_at":"2026-10-01T00:00:00Z"}"#
                    return (Data(body.utf8), RegressionStubTransport.response(request, status: 200))
                }
                return (Data(), RegressionStubTransport.response(request, status: 404))
            }
            return (Data(), RegressionStubTransport.response(request, status: 500))
        }
        let apiClient = APIClient(transport: transport, userAgent: "Chogumi/test")
        let store = CollectionStore(
            collectionAPI: CollectionAPI(client: apiClient),
            subjectAPI: SubjectAPI(client: apiClient),
            database: db,
            tokenStore: tokenStore,
            clock: RegressionClock(1_000),
            webSessions: WebSessionRepository(
                tokenStore: tokenStore,
                cipher: RegressionPlainCipher(),
                api: WebSessionAPI(transport: transport)
            )
        )

        let outcome = try await store.updateCollection(
            subjectId: 902,
            modify: CollectionModify(type: .doing, epStatus: 3, volStatus: 1),
            expectedSession: session
        )
        if case .failed(let failure) = outcome {
            XCTFail("未收藏且未缓存的新书籍带进度创建收藏时不应因查收藏 404 失败，got \(failure)")
        }
        let postRequest = transport.requests.first { $0.httpMethod == "POST" }
        XCTAssertNotNil(postRequest, "PATCH 404 后应走 POST 创建收藏")
        let postBody = String(data: postRequest?.httpBody ?? Data(), encoding: .utf8) ?? ""
        XCTAssertTrue(postBody.contains(#""ep_status":3"#), "POST 请求体必须保留书籍 ep_status")
        XCTAssertTrue(postBody.contains(#""vol_status":1"#), "POST 请求体必须保留书籍 vol_status")
    }

    func testAuthRepositoryCancelsQueuedLoginBeforeIssuingNetworkRequest() async throws {
        let tokenStore = TokenStore(backend: InMemoryTokenStorageBackend())
        let firstEnteredMe = AsyncGateSignal()
        let releaseFirstMe = AsyncGateSignal()
        let seenTokens = Mutex<[String]>([])

        let transport = RegressionStubTransport { request, _ in
            let auth = request.value(forHTTPHeaderField: "Authorization") ?? ""
            seenTokens.withLock { $0.append(auth) }
            if auth == "Bearer tok_first" {
                await firstEnteredMe.signal()
                await releaseFirstMe.wait()
            }
            let body = #"{"id":1,"username":"u1","nickname":"U1"}"#
            return (Data(body.utf8), RegressionStubTransport.response(request, status: 200))
        }
        let apiClient = APIClient(transport: transport, userAgent: "Chogumi/test")
        let config = AuthConfig(clientId: "cid", clientSecret: "csec", redirectURI: "chogumi://cb")
        let authRepo = AuthRepository(
            authAPI: AuthAPI(client: apiClient, config: config),
            userAPI: UserAPI(client: apiClient),
            webLoginAPI: WebLoginAPI(transport: transport, config: config),
            webSessions: WebSessionRepository(
                tokenStore: tokenStore,
                cipher: RegressionPlainCipher(),
                api: WebSessionAPI(transport: transport)
            ),
            tokenStore: tokenStore
        )

        let firstTask = Task { try await authRepo.loginWithToken("tok_first") }
        await firstEnteredMe.wait()

        // 第二个登录在队列中等待，随后被取消：
        // 1) 在 releaseFirstMe 之前直接 await secondTask.value，必须立即以 CancellationError 退出（不阻塞等待前序登录）；
        // 2) 释放第一个登录后，会话必须保持 u1，且从未发出 tok_cancelled 请求。
        let secondTask = Task { try await authRepo.loginWithToken("tok_cancelled") }
        secondTask.cancel()

        do {
            _ = try await secondTask.value
            XCTFail("Expected cancelled queued login to throw CancellationError before first login finishes")
        } catch is CancellationError {
            // Expected: exited immediately without waiting for releaseFirstMe
        }

        await releaseFirstMe.signal()
        let firstOk = try await firstTask.value

        XCTAssertTrue(firstOk)
        let finalState = await authRepo.currentSessionState
        XCTAssertEqual(finalState, .authenticated(SignedInAccount(userId: 1, username: "u1")))
        let tokens = seenTokens.withLock { $0 }
        XCTAssertEqual(tokens, ["Bearer tok_first"], "排队中被取消的登录不应发出网络请求")
    }

    func testAsyncSerialLockCancelsQueuedWaiterImmediately() async throws {
        let lock = AsyncSerialLock()
        let enteredHolder = AsyncGateSignal()
        let releaseHolder = AsyncGateSignal()
        let queuedRan = Mutex(false)

        let holder = Task {
            try await lock.withLock {
                await enteredHolder.signal()
                await releaseHolder.wait()
            }
        }
        await enteredHolder.wait()

        let waiter = Task {
            try await lock.withCancellationLock { () async throws(CancellationError) in
                queuedRan.withLock { $0 = true }
            }
        }
        while await lock.queuedWaiterCount < 1 {
            await Task.yield()
        }

        waiter.cancel()
        do {
            try await waiter.value
            XCTFail("Expected queued waiter to cancel immediately before holder releases")
        } catch is CancellationError {
            // Expected
        }

        await releaseHolder.signal()
        try await holder.value
        XCTAssertFalse(queuedRan.withLock { $0 }, "已取消的排队等待者绝不应在锁释放后执行操作")
    }

    func testCacheDatabaseReopensLegacyV1TagCatalogMetaWithMissingRetryAfterColumn() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appending(path: "chogumi-legacy-v1-test-\(UUID().uuidString)", directoryHint: .isDirectory)
        let dbURL = dir.appending(path: "cache.sqlite")
        defer { try? FileManager.default.removeItem(at: dir) }

        // 先构造旧版 v1 数据库：tag_catalog_meta 没有 retry_after_ms 列。
        do {
            let setupDB = try CacheDatabase(location: .file(dbURL), targetSchemaVersion: 1)
            try await setupDB.executeStatement("""
                DROP TABLE tag_catalog_meta;
                CREATE TABLE tag_catalog_meta (
                    type INTEGER PRIMARY KEY,
                    refreshed_at_ms INTEGER NOT NULL
                );
                INSERT INTO tag_catalog_meta (type, refreshed_at_ms) VALUES (2, 123456);
                """)
        }

        // 再次以相同目标版本打开：必须兼容补齐缺失列并保留既有 refreshed_at_ms 行。
        let reopened = try CacheDatabase(location: .file(dbURL), targetSchemaVersion: 1)
        let meta = try await reopened.tagCatalogMeta(type: 2)
        XCTAssertEqual(meta, CacheDatabase.TagCatalogMetaRecord(refreshedAtMillis: 123_456, retryAfterMillis: 0))
    }
}
