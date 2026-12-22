@testable import ChogumiData
import ChogumiModel
import ChogumiNetwork
import Synchronization
import XCTest

private final class DataStubTransport: HTTPTransport {
    struct Entry: Sendable {
        let statusCode: Int
        let headers: [String: String]
        let body: Data
    }

    private actor State {
        var queue: [Entry] = []
        var requests: [URLRequest] = []

        func enqueue(_ entry: Entry) { queue.append(entry) }
        func next(for request: URLRequest) -> Entry {
            requests.append(request)
            guard !queue.isEmpty else {
                return Entry(statusCode: 500, headers: [:], body: Data())
            }
            return queue.removeFirst()
        }
        func allRequests() -> [URLRequest] { requests }
    }

    private let state = State()

    func enqueue(statusCode: Int, headers: [String: String] = [:], body: String = "") async {
        await state.enqueue(Entry(statusCode: statusCode, headers: headers, body: Data(body.utf8)))
    }

    func requests() async -> [URLRequest] {
        await state.allRequests()
    }

    func perform(_ request: URLRequest, followRedirects: Bool) async throws -> (Data, HTTPURLResponse) {
        let entry = await state.next(for: request)
        let response = HTTPURLResponse(
            url: request.url ?? BangumiSite.apiV0BaseURL,
            statusCode: entry.statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: entry.headers
        )!
        return (entry.body, response)
    }
}

private struct FixedClock: AppClock {
    let millis: Int64
    func nowMillis() -> Int64 { millis }
}

private final class MutableClock: AppClock {
    private let millis: Mutex<Int64>
    init(_ initial: Int64) { self.millis = Mutex(initial) }
    func nowMillis() -> Int64 { millis.withLock { $0 } }
    func advance(by delta: Int64) { millis.withLock { $0 += delta } }
}

private struct PlainTestCipher: CookieCipher {
    func seal(_ plainText: String) -> String? { "enc:\(plainText)" }
    func open(_ cipherText: String) -> String? {
        cipherText.hasPrefix("enc:") ? String(cipherText.dropFirst(4)) : nil
    }
}

private func assertOutcomeSuccess(
    _ outcome: Outcome<Void>,
    file: StaticString = #filePath,
    line: UInt = #line
) {
    if case .failed(let failure) = outcome {
        XCTFail("Expected success, got failure: \(failure)", file: file, line: line)
    }
}

private func assertOutcomeFailed(
    _ outcome: Outcome<Void>,
    expected: Failure,
    file: StaticString = #filePath,
    line: UInt = #line
) {
    switch outcome {
    case .success:
        XCTFail("Expected failure \(expected), got success", file: file, line: line)
    case .failed(let actual):
        XCTAssertEqual(actual, expected, file: file, line: line)
    }
}

final class AuthCollectionProgressAndCalendarTests: XCTestCase {
    func testAuthRepositoryCleansHalfWrittenTokenAndHandlesOAuthAndPasswordLogin() async throws {
        // 1. 启动时若存在「有令牌无账号信息」的中断残片，应自动清回未登录。
        let incompleteBackend = InMemoryTokenStorageBackend(
            initial: StoredTokenSnapshot(generation: 1, accessToken: "half_tok", userId: nil, username: nil)
        )
        let tokenStore = TokenStore(backend: incompleteBackend)
        let transport = DataStubTransport()
        let config = AuthConfig(clientId: "cid", clientSecret: "csec", redirectURI: "chogumi://oauth/callback")
        let apiClient = APIClient(transport: transport, userAgent: "Chogumi/test")
        let webSessions = WebSessionRepository(
            tokenStore: tokenStore,
            cipher: PlainTestCipher(),
            api: WebSessionAPI(transport: transport)
        )
        let authRepo = AuthRepository(
            authAPI: AuthAPI(client: apiClient, config: config),
            userAPI: UserAPI(client: apiClient),
            webLoginAPI: WebLoginAPI(transport: transport, config: config),
            webSessions: webSessions,
            tokenStore: tokenStore
        )

        try await authRepo.ensureInitialized()
        let initialState = await authRepo.currentSessionState
        XCTAssertEqual(initialState, .unauthenticated)
        XCTAssertNil(incompleteBackend.currentSnapshot()?.accessToken)

        // 2. OAuth state 校验：错 state 拒绝，对 state 消费一次并登录。
        let authURL = try await authRepo.buildAuthorizeURL()
        let expectedState = URLComponents(url: authURL, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == "state" }?.value ?? ""
        XCTAssertFalse(expectedState.isEmpty)

        let wrongOk = try await authRepo.handleOAuthCallback(code: "c1", state: "bad-state")
        XCTAssertFalse(wrongOk)
        let wrongErr = await authRepo.lastLoginError
        XCTAssertEqual(wrongErr, .rejected(.loginCallbackMismatch))

        await transport.enqueue(
            statusCode: 200,
            body: #"{"access_token":"at_1","expires_in":604800,"refresh_token":"rt_1","user_id":"42"}"#
        )
        await transport.enqueue(
            statusCode: 200,
            body: #"{"id":42,"username":"alice","nickname":"Alice"}"#
        )
        let ok = try await authRepo.handleOAuthCallback(code: "c1", state: expectedState)
        XCTAssertTrue(ok)
        let signedInState = await authRepo.currentSessionState
        XCTAssertEqual(signedInState, .authenticated(SignedInAccount(userId: 42, username: "alice")))

        // 3. 登出清凭据，但保留已隔离缓存（由业务表保证）。
        try await authRepo.logout()
        let loggedOutState = await authRepo.currentSessionState
        XCTAssertEqual(loggedOutState, .unauthenticated)
    }

    func testReauthenticationOnlyReplacesSessionAfterCandidateIsVerified() async throws {
        let existing = StoredTokenSnapshot(
            generation: 4, accessToken: "previous", refreshToken: "refresh-previous",
            userId: 7, username: "previous-user", sealedWebCookie: "enc:previous-session"
        )
        let backend = InMemoryTokenStorageBackend(initial: existing)
        let tokenStore = TokenStore(backend: backend)
        let transport = DataStubTransport()
        let config = AuthConfig(clientId: "test", clientSecret: "test", redirectURI: "chogumi://oauth/callback")
        let client = APIClient(transport: transport, userAgent: "Chogumi/test")
        let repository = AuthRepository(
            authAPI: AuthAPI(client: client, config: config),
            userAPI: UserAPI(client: client),
            webLoginAPI: WebLoginAPI(transport: transport, config: config),
            webSessions: WebSessionRepository(
                tokenStore: tokenStore, cipher: PlainTestCipher(), api: WebSessionAPI(transport: transport)
            ),
            tokenStore: tokenStore
        )
        try await repository.ensureInitialized()

        await transport.enqueue(statusCode: 401)
        let tokenAccepted = try await repository.loginWithToken("unverified")
        XCTAssertFalse(tokenAccepted)
        XCTAssertEqual(backend.currentSnapshot(), existing, "失败重认证必须完整保留原会话")

        let cancelledURL = try await repository.buildAuthorizeURL()
        let cancelledState = try XCTUnwrap(AuthAPI.oauthState(from: cancelledURL))
        await repository.abandonLogin()
        let late = try await repository.handleOAuthCallbackResult(code: "cancelled", state: cancelledState)
        XCTAssertEqual(late, .ignored)
        XCTAssertEqual(backend.currentSnapshot(), existing)
        let attemptsBeforeSuccess = await transport.requests().count
        XCTAssertEqual(attemptsBeforeSuccess, 1)

        let validURL = try await repository.buildAuthorizeURL()
        let state = try XCTUnwrap(AuthAPI.oauthState(from: validURL))
        await transport.enqueue(
            statusCode: 200,
            body: #"{"access_token":"next","expires_in":604800,"refresh_token":"refresh-next","user_id":"42"}"#
        )
        await transport.enqueue(statusCode: 200, body: #"{"id":42,"username":"next-user","nickname":"Next"}"#)
        let authenticated = try await repository.handleOAuthCallbackResult(code: "next-code", state: state)
        XCTAssertEqual(authenticated, .authenticated, "已登录用户发起的浏览器授权应被消费")
        let latest = try XCTUnwrap(backend.currentSnapshot())
        XCTAssertEqual(latest.generation, existing.generation + 1)
        XCTAssertEqual(latest.userId, 42)
        XCTAssertEqual(latest.accessToken, "next")
        XCTAssertEqual(latest.refreshToken, "refresh-next")
        XCTAssertNil(latest.sealedWebCookie)
        let replay = try await repository.handleOAuthCallbackResult(code: "next-code", state: state)
        XCTAssertEqual(replay, .ignored)
        let paths = await transport.requests().compactMap { $0.url?.path }
        XCTAssertEqual(paths, ["/v0/me", "/oauth/access_token", "/v0/me"])

        let snapshots = await repository.sessionSnapshots()
        var iterator = snapshots.makeAsyncIterator()
        let first = await iterator.next()?.valueOrNil
        await transport.enqueue(statusCode: 200, body: #"{"id":42,"username":"next-user","nickname":"Next"}"#)
        let renewed = try await repository.loginWithTokenResult("renewed")
        XCTAssertEqual(renewed, .authenticated)
        let second = await iterator.next()?.valueOrNil
        XCTAssertEqual(first?.userId, 42)
        XCTAssertEqual(second?.sessionState, first?.sessionState)
        XCTAssertEqual(second?.generation, latest.generation + 1, "同一账号续期必须通知按世代刷新的小组件")

    }

    func testRefreshGrantRevocationUpdatesAuthSessionObservers() async throws {
        let backend = InMemoryTokenStorageBackend(initial: StoredTokenSnapshot(
            generation: 1, accessToken: "expired", refreshToken: "revoked", userId: 7, username: "previous-user"
        ))
        let store = TokenStore(backend: backend)
        let transport = DataStubTransport()
        let config = AuthConfig(clientId: "test", clientSecret: "test", redirectURI: "chogumi://oauth/callback")
        let client = APIClient(transport: transport, userAgent: "Chogumi/test")
        let authAPI = AuthAPI(client: client, config: config)
        let repository = AuthRepository(
            authAPI: authAPI,
            userAPI: UserAPI(client: client),
            webLoginAPI: WebLoginAPI(transport: transport, config: config),
            webSessions: WebSessionRepository(
                tokenStore: store, cipher: PlainTestCipher(), api: WebSessionAPI(transport: transport)
            ),
            tokenStore: store
        )
        try await repository.ensureInitialized()
        let before = await repository.currentSessionState
        XCTAssertEqual(before, .authenticated(SignedInAccount(userId: 7, username: "previous-user")))

        let signedOut = expectation(description: "刷新令牌被撤回后，应用会话应回到未登录")
        let states = await repository.sessionStates()
        let observer = Task {
            for await state in states where state == .unauthenticated {
                signedOut.fulfill()
                return
            }
        }
        defer { observer.cancel() }

        await transport.enqueue(statusCode: 400, body: #"{"code":"INVALID_REFRESH_TOKEN"}"#)
        let refresher = DefaultTokenRefresher(authAPI: authAPI, tokenStore: store)
        let refreshed = try await refresher.refresh(rejectedAccessToken: "expired")
        XCTAssertFalse(refreshed)
        let stored = try await store.session()
        XCTAssertFalse(stored.isAuthenticated)

        await fulfillment(of: [signedOut], timeout: 2)
    }

    func testCollectionEditorReadRejectsThePreviousAccountBeforeRequestingData() async throws {
        let tokenStore = TokenStore(backend: InMemoryTokenStorageBackend(initial: StoredTokenSnapshot(
            generation: 1, accessToken: "previous", userId: 7, username: "previous-user"
        )))
        let previous = try await tokenStore.requireSession()
        try await tokenStore.clear(expected: previous)
        let guest = try await tokenStore.session()
        _ = try await tokenStore.installAuthenticatedSession(
            replacing: guest, accessToken: "current", refreshToken: nil,
            userId: 9, username: "current-user", sealedWebCookie: nil
        )
        let transport = DataStubTransport()
        let client = APIClient(transport: transport, userAgent: "Chogumi/test")
        let store = CollectionStore(
            collectionAPI: CollectionAPI(client: client),
            subjectAPI: SubjectAPI(client: client),
            database: try CacheDatabase(location: .inMemory),
            tokenStore: tokenStore,
            clock: FixedClock(millis: 1_700_000_000_000),
            holds: LocalProgressHolds(),
            webSessions: WebSessionRepository(
                tokenStore: tokenStore, cipher: PlainTestCipher(), api: WebSessionAPI(transport: transport)
            )
        )
        var loads: [Load<UserCollectionBo?>] = []
        for await load in store.getCollection(subjectId: 100, expectedSession: previous) {
            loads.append(load)
        }
        XCTAssertEqual(loads, [.failed(.sessionChanged)])
        let requests = await transport.requests()
        XCTAssertTrue(requests.isEmpty)
    }

    func testCollectionStoreStripsNonBookProgressSkipsEmptyPatchAndRespects404FallbackAndHolds() async throws {
        let backend = InMemoryTokenStorageBackend(
            initial: StoredTokenSnapshot(generation: 1, accessToken: "tok", userId: 7, username: "u7", sealedWebCookie: "enc:chii_auth=ok")
        )
        let tokenStore = TokenStore(backend: backend)
        let session = try await tokenStore.requireSession()
        let db = try CacheDatabase(location: .inMemory)
        let transport = DataStubTransport()
        let apiClient = APIClient(transport: transport, userAgent: "Chogumi/test")
        let collectionAPI = CollectionAPI(client: apiClient)
        let webSessions = WebSessionRepository(
            tokenStore: tokenStore,
            cipher: PlainTestCipher(),
            api: WebSessionAPI(transport: transport)
        )
        let holds = LocalProgressHolds()
        let store = CollectionStore(
            collectionAPI: collectionAPI,
            subjectAPI: SubjectAPI(client: apiClient),
            database: db,
            tokenStore: tokenStore,
            clock: FixedClock(millis: 1_700_000_000_000),
            holds: holds,
            webSessions: webSessions
        )

        // 写入一部动画条目 + 已有完整收藏。
        let anime = SubjectBo(id: 100, type: .anime, name: "Anime", nameCn: "动画")
        _ = try await db.mergeSubjects([SubjectSnapshot(value: anime.toRecord(updatedAtMillis: 1), fields: [.type, .name, .nameCn], detail: false)])
        try await db.upsertUserCollection(
            UserCollectionRecord(accountId: 7, subjectId: 100, subjectType: SubjectType.anime.rawValue, type: CollectionType.doing.rawValue, epStatus: 2, detailsLoaded: true)
        )

        // 1. 非书籍仅传 epStatus：剥离后无字段，直接跳过空 PATCH（0 网络请求）。
        let emptyOutcome = try await store.updateCollection(subjectId: 100, modify: CollectionModify(epStatus: 5), expectedSession: session)
        assertOutcomeSuccess(emptyOutcome)
        let reqsAfterEmpty = await transport.requests()
        XCTAssertTrue(reqsAfterEmpty.isEmpty)

        // 2. 非书籍同时改评分和 epStatus：请求体严禁出现 ep_status / vol_status。
        await transport.enqueue(statusCode: 204)
        let rateOutcome = try await store.updateCollection(subjectId: 100, modify: CollectionModify(rate: 9, epStatus: 5, volStatus: 1), expectedSession: session)
        assertOutcomeSuccess(rateOutcome)
        let reqsAfterRate = await transport.requests()
        let rateBody = String(data: reqsAfterRate[0].httpBody ?? Data(), encoding: .utf8) ?? ""
        XCTAssertTrue(rateBody.contains(#""rate":9"#))
        XCTAssertFalse(rateBody.contains("ep_status"))
        XCTAssertFalse(rateBody.contains("vol_status"))

        // 3. 书籍条目保留 ep_status / vol_status；未收藏时仅在提供 type 时回退 POST。
        let book = SubjectBo(id: 200, type: .book, name: "Book", nameCn: "漫画")
        _ = try await db.mergeSubjects([SubjectSnapshot(value: book.toRecord(updatedAtMillis: 1), fields: [.type, .name, .nameCn], detail: false)])

        // 3a. type == nil 且 PATCH 404 → 不回退 POST，直接返回 HTTP 404。
        await transport.enqueue(statusCode: 404)
        let noTypeOutcome = try await store.updateCollection(subjectId: 200, modify: CollectionModify(volStatus: 3), expectedSession: session)
        assertOutcomeFailed(noTypeOutcome, expected: .http(status: 404))

        // 3b. type != nil 且 PATCH 404 → 回退 POST 创建并带 vol_status，随后回读单条详情落库。
        await transport.enqueue(statusCode: 404)
        await transport.enqueue(statusCode: 204)
        await transport.enqueue(
            statusCode: 200,
            body: #"{"subject_id":200,"subject_type":1,"type":3,"rate":0,"ep_status":0,"vol_status":3,"comment":"","tags":[],"private":false,"updated_at":"2026-10-01T00:00:00Z"}"#
        )
        let createBookOutcome = try await store.updateCollection(
            subjectId: 200,
            modify: CollectionModify(type: .doing, volStatus: 3),
            expectedSession: session
        )
        assertOutcomeSuccess(createBookOutcome)
        let allReqs = await transport.requests()
        let postReq = allReqs.first { $0.httpMethod == "POST" && $0.url?.path == "/v0/users/-/collections/200" }
        XCTAssertNotNil(postReq)
        let postBody = String(data: postReq?.httpBody ?? Data(), encoding: .utf8) ?? ""
        XCTAssertTrue(postBody.contains(#""vol_status":3"#))

        // 4. LocalProgressHolds 保护：beginRead 后本地写过的条目不被旧快照覆盖。
        let readStart = await holds.beginRead()
        await holds.markWritten(subjectId: 100)
        try await store.applySnapshot(
            session: session,
            subjectType: .anime,
            type: .doing,
            dtos: [V0UserCollectionDTO(subjectId: 100, subjectType: 2, rate: 1, type: 3, epStatus: 0)],
            start: readStart
        )
        let kept = try await db.userCollection(accountId: 7, subjectId: 100)
        XCTAssertEqual(kept?.rate, 9) // 保留本地新写入的评分 9，不被旧快照 1 覆盖

        // 5. mergeP1Interests 不覆盖 detailsLoaded == true 的完整收藏行。
        try await store.mergeP1Interests(
            subjects: [
                P1SlimSubjectDTO(
                    id: 100,
                    name: "Anime",
                    type: 2,
                    interest: P1SubjectInterestDTO(type: 1, rate: 2, comment: "summary")
                )
            ],
            session: session
        )
        let stillDetailed = try await db.userCollection(accountId: 7, subjectId: 100)
        XCTAssertEqual(stillDetailed?.rate, 9)
        XCTAssertTrue(stillDetailed?.detailsLoaded == true)

        // 6. 网页移除收藏：只有回读 404 才删本地缓存。
        await transport.enqueue(statusCode: 200, body: #"var CHOBITS_UID = 7; <input name="formhash" value="gh777">"#)
        await transport.enqueue(statusCode: 302, headers: ["Location": "/subject/100"])
        await transport.enqueue(statusCode: 404)
        let removed = try await store.removeCollection(subjectId: 100, expectedSession: session)
        assertOutcomeSuccess(removed)
        let afterRemove = try await db.userCollection(accountId: 7, subjectId: 100)
        XCTAssertNil(afterRemove)
    }

    func testProgressOrchestratorBatchesSparseDiffAndPreservesSpecialEpisode() async throws {
        let backend = InMemoryTokenStorageBackend(
            initial: StoredTokenSnapshot(generation: 1, accessToken: "tok", userId: 7, username: "u7")
        )
        let tokenStore = TokenStore(backend: backend)
        let session = try await tokenStore.requireSession()
        let db = try CacheDatabase(location: .inMemory)
        let transport = DataStubTransport()
        let apiClient = APIClient(transport: transport, userAgent: "Chogumi/test")
        let subjectAPI = SubjectAPI(client: apiClient)
        let collectionAPI = CollectionAPI(client: apiClient)
        let holds = LocalProgressHolds()

        let episodesRepo = SubjectEpisodesRepository(
            subjectAPI: subjectAPI,
            database: db,
            tokenStore: tokenStore,
            clock: FixedClock(millis: 1_000)
        )
        let watchStateStore = WatchStateStore(
            collectionAPI: collectionAPI,
            database: db,
            tokenStore: tokenStore,
            clock: FixedClock(millis: 2_000),
            holds: holds
        )
        let orchestrator = ProgressOrchestrator(
            episodesRepository: episodesRepo,
            watchStateStore: watchStateStore
        )

        // 预置收藏与特别篇已看记录。
        try await db.upsertUserCollection(
            UserCollectionRecord(accountId: 7, subjectId: 50, subjectType: 2, type: 3, epStatus: 4, detailsLoaded: true)
        )
        try await db.replaceEpisodeWatchStates(
            accountId: 7,
            subjectId: 50,
            records: [
                EpisodeWatchStateRecord(accountId: 7, subjectId: 50, episodeId: 999, status: EpisodeStatus.done.rawValue, updatedAtMillis: 100),
            ]
        )

        // 1. `/v0/episodes` 返回 6 集正片 + 1 集 SP。
        await transport.enqueue(
            statusCode: 200,
            body: """
            {"total":7,"limit":100,"offset":0,"data":[
              {"id":1,"subject_id":50,"type":0,"sort":1},
              {"id":2,"subject_id":50,"type":0,"sort":2},
              {"id":3,"subject_id":50,"type":0,"sort":3},
              {"id":4,"subject_id":50,"type":0,"sort":4},
              {"id":5,"subject_id":50,"type":0,"sort":5},
              {"id":6,"subject_id":50,"type":0,"sort":6},
              {"id":999,"subject_id":50,"type":1,"sort":1}
            ]}
            """
        )
        // 2. 服务端当前逐集状态：1/3/5 已看，6 想看，999(SP) 已看。
        await transport.enqueue(
            statusCode: 200,
            body: """
            {"total":7,"limit":100,"offset":0,"data":[
              {"episode":{"id":1,"subject_id":50,"type":0,"sort":1},"type":2,"updated_at":10},
              {"episode":{"id":2,"subject_id":50,"type":0,"sort":2},"type":0,"updated_at":0},
              {"episode":{"id":3,"subject_id":50,"type":0,"sort":3},"type":2,"updated_at":10},
              {"episode":{"id":4,"subject_id":50,"type":0,"sort":4},"type":0,"updated_at":0},
              {"episode":{"id":5,"subject_id":50,"type":0,"sort":5},"type":2,"updated_at":10},
              {"episode":{"id":6,"subject_id":50,"type":0,"sort":6},"type":1,"updated_at":10},
              {"episode":{"id":999,"subject_id":50,"type":1,"sort":1},"type":2,"updated_at":10}
            ]}
            """
        )
        // 3. 预期仅发两次批量 PATCH：先 DONE [2, 4]，再 NONE [5]（不动 6 的 WISH，不动 999 的 SP）。
        await transport.enqueue(statusCode: 204)
        await transport.enqueue(statusCode: 204)

        let outcome = try await orchestrator.markWatchedUpTo(
            subjectId: 50,
            target: .episode(id: 4, sort: 4),
            localPublish: .immediate,
            session: session
        )
        assertOutcomeSuccess(outcome)

        let requests = await transport.requests()
        let patchRequests = requests.filter { $0.httpMethod == "PATCH" }
        XCTAssertEqual(patchRequests.count, 2)
        let firstPatch = String(data: patchRequests[0].httpBody ?? Data(), encoding: .utf8) ?? ""
        let secondPatch = String(data: patchRequests[1].httpBody ?? Data(), encoding: .utf8) ?? ""
        XCTAssertTrue(firstPatch.contains(#""episode_id":[2,4]"#) && firstPatch.contains(#""type":2"#))
        XCTAssertTrue(secondPatch.contains(#""episode_id":[5]"#) && secondPatch.contains(#""type":0"#))

        // 本地写穿不得删除 SP(999)，且同步更新收藏 ep_status = 4(正片) + 1(SP) = 5。
        let localStates = try await watchStateStore.cachedWatchStates(subjectId: 50, expectedSession: session)
        XCTAssertEqual(localStates[999], .done)
        XCTAssertEqual(localStates[4], .done)
        XCTAssertEqual(localStates[5], EpisodeStatus.none)
        let updatedCollection = try await db.userCollection(accountId: 7, subjectId: 50)
        XCTAssertEqual(updatedCollection?.epStatus, 5)

        // 目标集不存在于正片列表时返回 .badResponse 且不发写请求。
        await transport.enqueue(
            statusCode: 200,
            body: #"{"total":1,"limit":100,"offset":0,"data":[{"episode":{"id":1,"subject_id":50,"type":0,"sort":1},"type":2,"updated_at":10}]}"#
        )
        let missingTarget = try await orchestrator.markWatchedUpTo(
            subjectId: 50,
            target: .episode(id: 12345, sort: 99),
            session: session
        )
        assertOutcomeFailed(missingTarget, expected: .badResponse)
    }

    func testCalendarNsfwFilteringAndAiringTimeDeduplicationAnd304Backoff() async throws {
        let tokenStore = TokenStore(backend: InMemoryTokenStorageBackend())
        let db = try CacheDatabase(location: .inMemory)
        let transport = DataStubTransport()
        let apiClient = APIClient(transport: transport, userAgent: "Chogumi/test")
        let nextAPI = NextAPI(client: apiClient)
        let collectionAPI = CollectionAPI(client: apiClient)
        let webSessions = WebSessionRepository(
            tokenStore: tokenStore,
            cipher: PlainTestCipher(),
            api: WebSessionAPI(transport: transport)
        )
        let collectionStore = CollectionStore(
            collectionAPI: collectionAPI,
            subjectAPI: SubjectAPI(client: apiClient),
            database: db,
            tokenStore: tokenStore,
            clock: FixedClock(millis: 10_000),
            webSessions: webSessions
        )

        // 1. CalendarRepository: 缓存全量，输出边界按 NSFW 开关动态过滤；非法星期键报 badResponse。
        await transport.enqueue(
            statusCode: 200,
            body: """
            {"1":[
              {"subject":{"id":10,"name":"Safe","nameCN":"安全番","type":2,"nsfw":false},"watchers":100},
              {"subject":{"id":11,"name":"Adult","nameCN":"成人番","type":2,"nsfw":true},"watchers":50}
            ]}
            """
        )
        let hideNsfwRepo = CalendarRepository(
            nextAPI: nextAPI,
            database: db,
            nsfwControl: StaticNsfwFilter(showNsfw: false),
            tokenStore: tokenStore,
            collectionStore: collectionStore,
            clock: FixedClock(millis: 10_000)
        )
        let hiddenOutcome = try await settled(hideNsfwRepo.getCalendar())
        guard case .success(let hiddenCalendar) = hiddenOutcome else {
            return XCTFail("Expected calendar success")
        }
        XCTAssertEqual(hiddenCalendar[1]?.map(\.subject.id), [10])

        // 切换为允许 NSFW 后直接命中缓存即可看到条目 11（证明缓存存的是全量）。
        let showNsfwRepo = CalendarRepository(
            nextAPI: nextAPI,
            database: db,
            nsfwControl: StaticNsfwFilter(showNsfw: true),
            tokenStore: tokenStore,
            collectionStore: collectionStore,
            clock: FixedClock(millis: 10_500)
        )
        let shownOutcome = try await settled(showNsfwRepo.getCalendar())
        guard case .success(let shownCalendar) = shownOutcome else {
            return XCTFail("Expected cached calendar success")
        }
        XCTAssertEqual(shownCalendar[1]?.map(\.subject.id), [10, 11])

        // 非法星期键 "9" 必须报 .badResponse。
        await transport.enqueue(
            statusCode: 200,
            body: #"{"9":[{"subject":{"id":12,"name":"Bad","type":2},"watchers":1}]}"#
        )
        let badWeekOutcome = try await settled(showNsfwRepo.getCalendar(refresh: true))
        XCTAssertEqual(badWeekOutcome, .failed(.badResponse))

        // 2. AiringTimeRepository: 重复 subjectId 取 begin 更晚者；304 保留数据；失败进 15 分钟退避。
        let bangumiDataAPI = BangumiDataAPI(client: apiClient)
        let clock = MutableClock(100_000_000)
        let airingRepo = AiringTimeRepository(
            api: bangumiDataAPI,
            database: db,
            clock: clock
        )

        await transport.enqueue(
            statusCode: 200,
            headers: ["ETag": #"W/"v1""#],
            body: """
            {"items":[
              {"begin":"2026-04-01T15:00:00.000Z","broadcast":"R/2026-04-01T15:00:00.000Z/P7D","sites":[{"site":"bangumi","id":"555"}]},
              {"begin":"2026-10-01T16:30:00.000Z","broadcast":"R/2026-10-01T16:30:00.000Z/P7D","sites":[{"site":"bangumi","id":"555"}]}
            ]}
            """
        )
        let firstRefresh = try await airingRepo.refreshIfStale()
        assertOutcomeSuccess(firstRefresh)
        let starts = try await airingRepo.cachedBroadcastStarts()
        XCTAssertEqual(
            starts,
            .success([555: weeklyBroadcastStart(of: "R/2026-10-01T16:30:00.000Z/P7D")!])
        )

        // 推进 7 小时后触发 304，数据保留。
        clock.advance(by: 7 * 60 * 60 * 1000)
        await transport.enqueue(statusCode: 304)
        let notModifiedRefresh = try await airingRepo.refreshIfStale()
        assertOutcomeSuccess(notModifiedRefresh)

        // 再推进 7 小时后模拟 500 失败：进入 15 分钟退避且旧数据不丢。
        clock.advance(by: 7 * 60 * 60 * 1000)
        await transport.enqueue(statusCode: 500)
        let failedRefresh = try await airingRepo.refreshIfStale()
        assertOutcomeFailed(failedRefresh, expected: .http(status: 500))

        let reqCountBeforeBackoff = await transport.requests().count
        clock.advance(by: 5 * 60 * 1000) // 仍在 15 分钟退避期内
        let skipped = try await airingRepo.refreshIfStale()
        assertOutcomeSuccess(skipped)
        let reqCountDuringBackoff = await transport.requests().count
        XCTAssertEqual(reqCountDuringBackoff, reqCountBeforeBackoff)
    }

    func testZeroEpisodeSubjectIsCachedAsConfirmedEmpty() async throws {
        let tokenStore = TokenStore(backend: InMemoryTokenStorageBackend())
        let db = try CacheDatabase(location: .inMemory)
        let transport = DataStubTransport()
        let apiClient = APIClient(transport: transport, userAgent: "Chogumi/test")
        let repo = SubjectEpisodesRepository(
            subjectAPI: SubjectAPI(client: apiClient),
            database: db,
            tokenStore: tokenStore,
            clock: FixedClock(millis: 50_000)
        )

        await transport.enqueue(statusCode: 200, body: #"{"total":0,"limit":100,"offset":0,"data":[]}"#)
        let first = try await settled(repo.getEpisodes(subjectId: 303))
        XCTAssertEqual(first, .success([]))

        // 第二次在 TTL 内直接命中 confirmed-empty 缓存，不发第二次网络请求。
        let second = try await settled(repo.getEpisodes(subjectId: 303))
        XCTAssertEqual(second, .success([]))
        let count = await transport.requests().count
        XCTAssertEqual(count, 1)
    }

    func testGetUserCollectionsPageMergesPublicSubjectsWithoutTouchingOwnCollections() async throws {
        let backend = InMemoryTokenStorageBackend(
            initial: StoredTokenSnapshot(generation: 1, accessToken: "tok", userId: 7, username: "self_user")
        )
        let tokenStore = TokenStore(backend: backend)
        let db = try CacheDatabase(location: .inMemory)
        let transport = DataStubTransport()
        let apiClient = APIClient(transport: transport, userAgent: "Chogumi/test")
        let store = CollectionStore(
            collectionAPI: CollectionAPI(client: apiClient),
            subjectAPI: SubjectAPI(client: apiClient),
            database: db,
            tokenStore: tokenStore,
            clock: FixedClock(millis: 90_000),
            webSessions: WebSessionRepository(
                tokenStore: tokenStore,
                cipher: PlainTestCipher(),
                api: WebSessionAPI(transport: transport)
            )
        )

        // 服务端给出更小的实际页跨度，且响应中包含重复的作品 ID。
        await transport.enqueue(
            statusCode: 200,
            body: """
            {
              "total": 5,
              "limit": 2,
              "offset": 0,
              "data": [
                {
                  "subject_id": 888,
                  "subject_type": 2,
                  "rate": 8,
                  "type": 2,
                  "comment": "good",
                  "tags": ["SF"],
                  "ep_status": 12,
                  "vol_status": 0,
                  "updated_at": "2026-10-01T00:00:00Z",
                  "private": false,
                  "subject": {
                    "id": 888,
                    "type": 2,
                    "name": "Other Anime",
                    "name_cn": "他人收藏动画",
                    "eps": 12,
                    "score": 8.4
                  }
                },
                {"subject_id": 888, "subject_type": 2, "type": 2, "rate": 4,
                 "subject": {"id": 888, "type": 2, "name": "Same work"}}
              ]
            }
            """
        )

        let outcome = try await store.getUserCollectionsPage(
            username: "other_user",
            subjectType: .anime,
            type: .done,
            offset: 0,
            limit: 50
        )
        guard case .success(let page) = outcome else {
            return XCTFail("Expected success, got \(outcome)")
        }
        XCTAssertEqual(page.total, 5)
        XCTAssertEqual(page.nextOffset, 2)
        XCTAssertEqual(page.items.map(\.subjectId), [888])
        XCTAssertEqual(page.items.first?.rate, 8)
        XCTAssertEqual(page.items.first?.subject?.nameCn, "他人收藏动画")

        // 绝不能污染当前账号（accountId = 7）的本地 user_collections 表。
        let ownRecord = try await db.userCollection(accountId: 7, subjectId: 888)
        XCTAssertNil(ownRecord)
        // 顺带合并到公共 subjects 缓存表，供后续详情/卡片复用。
        let cachedSubject = try await db.subject(id: 888)
        XCTAssertEqual(cachedSubject?.nameCn, "他人收藏动画")

        // 本地缓存分区读（cachedUserCollections）反映本地写穿结果且不发起网络请求。
        let requestCountBefore = await transport.requests().count
        try await db.upsertUserCollection(
            UserCollectionRecord(
                accountId: 7,
                subjectId: 888,
                subjectType: SubjectType.anime.rawValue,
                type: CollectionType.done.rawValue,
                rate: 9,
                detailsLoaded: true
            )
        )
        let localDone = try await store.cachedUserCollections(subjectType: .anime, type: .done)
        XCTAssertEqual(localDone.map(\.subjectId), [888])
        XCTAssertEqual(localDone.first?.rate, 9)
        XCTAssertEqual(localDone.first?.subject?.nameCn, "他人收藏动画")
        let requestCountAfter = await transport.requests().count
        XCTAssertEqual(requestCountAfter, requestCountBefore)
    }

    func testMalformedCollectionPagesPreserveBothPartitions() async throws {
        let backend = InMemoryTokenStorageBackend(
            initial: StoredTokenSnapshot(generation: 1, accessToken: "tok", userId: 7, username: "self_user")
        )
        let tokenStore = TokenStore(backend: backend)
        let db = try CacheDatabase(location: .inMemory)
        let transport = DataStubTransport()
        let clock = MutableClock(1_000_000)
        let apiClient = APIClient(transport: transport, userAgent: "Chogumi/test")
        let store = CollectionStore(
            collectionAPI: CollectionAPI(client: apiClient),
            subjectAPI: SubjectAPI(client: apiClient),
            database: db,
            tokenStore: tokenStore,
            clock: clock,
            webSessions: WebSessionRepository(
                tokenStore: tokenStore,
                cipher: PlainTestCipher(),
                api: WebSessionAPI(transport: transport)
            )
        )

        let watch = WatchStateStore(collectionAPI: CollectionAPI(client: apiClient), database: db, tokenStore: tokenStore)
        let domain = try XCTUnwrap(SubjectType.contentDomains.first)
        try await db.upsertUserCollection(UserCollectionRecord(accountId: 7, subjectId: 42, subjectType: domain.rawValue, type: 3))
        try await db.replaceEpisodeWatchStates(accountId: 7, subjectId: 42, records: [
            EpisodeWatchStateRecord(accountId: 7, subjectId: 42, episodeId: 101, status: 2, updatedAtMillis: 100)
        ])
        for body in ["{}", #"{"total":0}"#, #"{"data":[]}"#, #"{"total":1,"data":null}"#, #"{"total":-1,"data":[]}"#] {
            await transport.enqueue(statusCode: 200, body: body)
            let states = try await watch.refreshEpisodeWatchStates(subjectId: 42)
            XCTAssertEqual(states, .failed(.badResponse))
            await transport.enqueue(statusCode: 200, body: body)
            let synced = try await store.syncAllUserCollections(force: true)
            assertOutcomeFailed(synced, expected: .badResponse)
        }
        // 过滤造成首屏为空，第二页损坏时也不能提交前半份快照。
        await transport.enqueue(statusCode: 200, body: #"{"total":51,"data":[]}"#)
        await transport.enqueue(statusCode: 200, body: #"{"total":51}"#)
        let partial = try await store.syncAllUserCollections(force: true)
        assertOutcomeFailed(partial, expected: .badResponse)
        let complete = await store.hasCompletedFullSync()
        XCTAssertFalse(complete)
        let collection = try await db.userCollection(accountId: 7, subjectId: 42)
        let rows = try await db.episodeWatchStates(accountId: 7, subjectId: 42)
        XCTAssertEqual(collection?.type, 3)
        XCTAssertEqual(rows.map(\.episodeId), [101])

        await transport.enqueue(statusCode: 200, body: #"{"total":3,"data":[]}"#)
        let page = try await CollectionAPI(client: apiClient).getUserCollections(username: "u", subjectType: 2)
        XCTAssertEqual(page.total, 3)
        XCTAssertTrue(page.data.isEmpty)
    }

    func testSyncAllUserCollectionsMarksCompletenessRespectsTTLAndLeavesIncompleteOnFailure() async throws {
        let backend = InMemoryTokenStorageBackend(
            initial: StoredTokenSnapshot(generation: 1, accessToken: "tok", userId: 7, username: "self_user")
        )
        let tokenStore = TokenStore(backend: backend)
        let db = try CacheDatabase(location: .inMemory)
        let transport = DataStubTransport()
        let clock = MutableClock(1_000_000)
        let apiClient = APIClient(transport: transport, userAgent: "Chogumi/test")
        let store = CollectionStore(
            collectionAPI: CollectionAPI(client: apiClient),
            subjectAPI: SubjectAPI(client: apiClient),
            database: db,
            tokenStore: tokenStore,
            clock: clock,
            webSessions: WebSessionRepository(
                tokenStore: tokenStore,
                cipher: PlainTestCipher(),
                api: WebSessionAPI(transport: transport)
            )
        )

        let beforeSync = await store.hasCompletedFullSync()
        XCTAssertFalse(beforeSync)

        // 首次全量同步时若第 2 类失败，绝不标为已完成完整同步。
        await transport.enqueue(statusCode: 200, body: #"{"total":0,"limit":50,"offset":0,"data":[]}"#)
        await transport.enqueue(statusCode: 500, body: "")
        let partialOutcome = try await store.syncAllUserCollections(force: false)
        assertOutcomeFailed(partialOutcome, expected: .http(status: 500))
        let afterPartialFailure = await store.hasCompletedFullSync()
        XCTAssertFalse(afterPartialFailure)

        // 5 类内容全部成功后标记完整同步完成，并落库到 user_collections。
        await transport.enqueue(
            statusCode: 200,
            body: #"{"total":1,"limit":50,"offset":0,"data":[{"subject_id":901,"subject_type":2,"rate":9,"type":2,"comment":"","tags":[],"ep_status":12,"vol_status":0,"updated_at":"2026-10-01T00:00:00Z","private":false}]}"#
        )
        for _ in 0..<4 {
            await transport.enqueue(statusCode: 200, body: #"{"total":0,"limit":50,"offset":0,"data":[]}"#)
        }
        let fullOutcome = try await store.syncAllUserCollections(force: false)
        assertOutcomeSuccess(fullOutcome)
        let afterFullSync = await store.hasCompletedFullSync()
        XCTAssertTrue(afterFullSync)
        let syncedRows = try await store.cachedUserCollections(subjectType: .anime, type: .done)
        XCTAssertEqual(syncedRows.map(\.subjectId), [901])

        // 30 分钟新鲜期内非强制调用直接命中，不发额外网络请求。
        let reqCountAfterFull = await transport.requests().count
        let cachedOutcome = try await store.syncAllUserCollections(force: false)
        assertOutcomeSuccess(cachedOutcome)
        let reqCountAfterFreshHit = await transport.requests().count
        XCTAssertEqual(reqCountAfterFreshHit, reqCountAfterFull)

        // 强制刷新会重新拉取 5 类内容。
        for _ in 0..<5 {
            await transport.enqueue(statusCode: 200, body: #"{"total":0,"limit":50,"offset":0,"data":[]}"#)
        }
        let forcedOutcome = try await store.syncAllUserCollections(force: true)
        assertOutcomeSuccess(forcedOutcome)
        let reqCountAfterForce = await transport.requests().count
        XCTAssertEqual(reqCountAfterForce, reqCountAfterFreshHit + 5)
    }

    func testEmptySyncedOrFetchedCollectionPartitionEmitsImmediateCachedEmptyWithoutPendingOrNetwork() async throws {
        let backend = InMemoryTokenStorageBackend(
            initial: StoredTokenSnapshot(generation: 1, accessToken: "tok", userId: 7, username: "self_user")
        )
        let tokenStore = TokenStore(backend: backend)
        let db = try CacheDatabase(location: .inMemory)
        let transport = DataStubTransport()
        let clock = MutableClock(1_000_000)
        let apiClient = APIClient(transport: transport, userAgent: "Chogumi/test")
        let store = CollectionStore(
            collectionAPI: CollectionAPI(client: apiClient),
            subjectAPI: SubjectAPI(client: apiClient),
            database: db,
            tokenStore: tokenStore,
            clock: clock,
            webSessions: WebSessionRepository(
                tokenStore: tokenStore,
                cipher: PlainTestCipher(),
                api: WebSessionAPI(transport: transport)
            )
        )

        // 1. 冷缓存下首次读取空的「抛弃」分区：发射 .pending 并请求一次网络落定为 confirmed-empty。
        await transport.enqueue(statusCode: 200, body: #"{"total":0,"limit":50,"offset":0,"data":[]}"#)
        var coldDroppedEvents: [Load<[UserCollectionBo]>] = []
        for await event in store.getUserCollections(subjectType: .book, type: .dropped, refresh: false) {
            coldDroppedEvents.append(event)
        }
        XCTAssertEqual(coldDroppedEvents, [.pending, .ready([], fromCache: false)])
        let reqsAfterColdPartition = await transport.requests().count
        XCTAssertEqual(reqsAfterColdPartition, 1)

        // 1b. 新鲜期内再次读取该空的「抛弃」分区：直接产出 .ready([], fromCache: true)，零 .pending、零网络请求。
        var warmDroppedEvents: [Load<[UserCollectionBo]>] = []
        for await event in store.getUserCollections(subjectType: .book, type: .dropped, refresh: false) {
            warmDroppedEvents.append(event)
        }
        XCTAssertEqual(warmDroppedEvents, [.ready([], fromCache: true)])
        let reqsAfterWarmPartition = await transport.requests().count
        XCTAssertEqual(reqsAfterWarmPartition, reqsAfterColdPartition)

        // 2. 完成全量同步（动画仅「看过」有 1 部，「搁置」与「抛弃」均为空）：
        //    切换到空的「搁置」与「抛弃」分区时必须立即命中空缓存，不发 .pending 也不请求网络。
        await transport.enqueue(
            statusCode: 200,
            body: #"{"total":1,"limit":50,"offset":0,"data":[{"subject_id":901,"subject_type":2,"rate":9,"type":2,"comment":"","tags":[],"ep_status":12,"vol_status":0,"updated_at":"2026-10-01T00:00:00Z","private":false}]}"#
        )
        for _ in 0..<4 {
            await transport.enqueue(statusCode: 200, body: #"{"total":0,"limit":50,"offset":0,"data":[]}"#)
        }
        let syncOutcome = try await store.syncAllUserCollections(force: false)
        assertOutcomeSuccess(syncOutcome)
        let reqsAfterFullSync = await transport.requests().count

        var onHoldEvents: [Load<[UserCollectionBo]>] = []
        for await event in store.getUserCollections(subjectType: .anime, type: .onHold, refresh: false) {
            onHoldEvents.append(event)
        }
        XCTAssertEqual(onHoldEvents, [.ready([], fromCache: true)])

        var droppedEvents: [Load<[UserCollectionBo]>] = []
        for await event in store.getUserCollections(subjectType: .anime, type: .dropped, refresh: false) {
            droppedEvents.append(event)
        }
        XCTAssertEqual(droppedEvents, [.ready([], fromCache: true)])

        let reqsAfterEmptySyncedTabs = await transport.requests().count
        XCTAssertEqual(reqsAfterEmptySyncedTabs, reqsAfterFullSync)
    }

    func testHasSyncedUserCollectionsRejectsOpportunisticRowsAndAcceptsFetchedOrFullSyncedPartitions() async throws {
        let guestStore = CollectionStore(
            collectionAPI: CollectionAPI(client: APIClient(transport: DataStubTransport(), userAgent: "Chogumi/test")),
            subjectAPI: SubjectAPI(client: APIClient(transport: DataStubTransport(), userAgent: "Chogumi/test")),
            database: try CacheDatabase(location: .inMemory),
            tokenStore: TokenStore(backend: InMemoryTokenStorageBackend()),
            clock: FixedClock(millis: 1_000),
            webSessions: WebSessionRepository(
                tokenStore: TokenStore(backend: InMemoryTokenStorageBackend()),
                cipher: PlainTestCipher(),
                api: WebSessionAPI(transport: DataStubTransport())
            )
        )
        let guestSynced = await guestStore.hasSyncedUserCollections(subjectType: .anime, type: .done)
        XCTAssertFalse(guestSynced)

        let backend = InMemoryTokenStorageBackend(
            initial: StoredTokenSnapshot(generation: 1, accessToken: "tok", userId: 7, username: "self_user")
        )
        let tokenStore = TokenStore(backend: backend)
        let session = try await tokenStore.requireSession()
        let db = try CacheDatabase(location: .inMemory)
        let transport = DataStubTransport()
        let apiClient = APIClient(transport: transport, userAgent: "Chogumi/test")
        let store = CollectionStore(
            collectionAPI: CollectionAPI(client: apiClient),
            subjectAPI: SubjectAPI(client: apiClient),
            database: db,
            tokenStore: tokenStore,
            clock: MutableClock(1_000_000),
            webSessions: WebSessionRepository(
                tokenStore: tokenStore,
                cipher: PlainTestCipher(),
                api: WebSessionAPI(transport: transport)
            )
        )

        // 1. 顺带落库的单条/p1 摘要收藏（未拉取分区快照也未完成全量同步）不得误判为已同步分区。
        try await store.mergeP1Interests(
            subjects: [
                P1SlimSubjectDTO(
                    id: 101,
                    name: "Opportunistic Doing",
                    type: SubjectType.anime.rawValue,
                    interest: P1SubjectInterestDTO(type: CollectionType.doing.rawValue, rate: 8)
                ),
            ],
            session: session
        )
        await transport.enqueue(
            statusCode: 200,
            body: #"{"subject_id":102,"subject_type":2,"rate":9,"type":2,"comment":"","tags":[],"ep_status":12,"vol_status":0,"updated_at":"2026-10-01T00:00:00Z","private":false}"#
        )
        _ = try await settled(store.getCollection(subjectId: 102))

        let opportunisticAnime = try await store.cachedUserCollections(subjectType: .anime, type: nil)
        XCTAssertEqual(Set(opportunisticAnime.map(\.subjectId)), [101, 102])
        let animeDoneSynced = await store.hasSyncedUserCollections(subjectType: .anime, type: .done)
        let animeDoingSynced = await store.hasSyncedUserCollections(subjectType: .anime, type: .doing)
        let animeDomainSynced = await store.hasSyncedUserCollections(subjectType: .anime, type: nil)
        XCTAssertFalse(animeDoneSynced)
        XCTAssertFalse(animeDoingSynced)
        XCTAssertFalse(animeDomainSynced)

        // 2. 单独拉取某一状态分区后，仅该状态分区返回 true，同域其余未拉取状态与整域仍为 false。
        await transport.enqueue(
            statusCode: 200,
            body: #"{"total":1,"limit":50,"offset":0,"data":[{"subject_id":201,"subject_type":1,"rate":8,"type":3,"comment":"","tags":[],"ep_status":3,"vol_status":1,"updated_at":"2026-10-01T00:00:00Z","private":false}]}"#
        )
        for await _ in store.getUserCollections(subjectType: .book, type: .doing, refresh: false) {}
        let bookDoingSynced = await store.hasSyncedUserCollections(subjectType: .book, type: .doing)
        let bookDoneSynced = await store.hasSyncedUserCollections(subjectType: .book, type: .done)
        let bookDomainSynced = await store.hasSyncedUserCollections(subjectType: .book, type: nil)
        XCTAssertTrue(bookDoingSynced)
        XCTAssertFalse(bookDoneSynced)
        XCTAssertFalse(bookDomainSynced)

        // 3. 拉取整域（type == nil）后，该域及其下全部状态分区均返回 true。
        await transport.enqueue(statusCode: 200, body: #"{"total":0,"limit":50,"offset":0,"data":[]}"#)
        for await _ in store.getUserCollections(subjectType: .music, type: nil, refresh: false) {}
        let musicDomainSynced = await store.hasSyncedUserCollections(subjectType: .music, type: nil)
        let musicWishSynced = await store.hasSyncedUserCollections(subjectType: .music, type: .wish)
        let animeStillUnsynced = await store.hasSyncedUserCollections(subjectType: .anime, type: .done)
        XCTAssertTrue(musicDomainSynced)
        XCTAssertTrue(musicWishSynced)
        XCTAssertFalse(animeStillUnsynced)

        // 4. 完成五类内容全量同步后，全部内容域及各状态分区均返回 true，未知类型仍为 false。
        for _ in 0..<5 {
            await transport.enqueue(statusCode: 200, body: #"{"total":0,"limit":50,"offset":0,"data":[]}"#)
        }
        let syncOutcome = try await store.syncAllUserCollections(force: false)
        assertOutcomeSuccess(syncOutcome)
        for domain in SubjectType.contentDomains {
            let domainSynced = await store.hasSyncedUserCollections(subjectType: domain, type: nil)
            XCTAssertTrue(domainSynced)
            for status in CollectionType.choices {
                let statusSynced = await store.hasSyncedUserCollections(subjectType: domain, type: status)
                XCTAssertTrue(statusSynced)
            }
        }
        let unknownSynced = await store.hasSyncedUserCollections(subjectType: .unknown, type: .done)
        XCTAssertFalse(unknownSynced)
    }
}
