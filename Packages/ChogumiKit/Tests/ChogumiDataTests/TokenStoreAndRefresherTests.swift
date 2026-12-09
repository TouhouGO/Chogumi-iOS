@testable import ChogumiData
import ChogumiModel
import ChogumiNetwork
import CryptoKit
import Foundation
import Synchronization
import XCTest

private final class StubDataTransport: HTTPTransport {
    typealias Handler = @Sendable (URLRequest, Bool, Int) async throws -> (Data, HTTPURLResponse)

    private let calls = Mutex<[URLRequest]>([])
    private let handler: Handler

    init(handler: @escaping Handler) {
        self.handler = handler
    }

    var recordedRequests: [URLRequest] {
        calls.withLock { $0 }
    }

    func perform(_ request: URLRequest, followRedirects: Bool) async throws -> (Data, HTTPURLResponse) {
        let index = calls.withLock { list in
            let current = list.count
            list.append(request)
            return current
        }
        return try await handler(request, followRedirects, index)
    }

    static func response(url: URL, status: Int) -> HTTPURLResponse {
        HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!
    }
}

final class TokenStoreAndRefresherTests: XCTestCase {
    func testSessionGenerationIncrementsOnLoginAndLogoutButNotRefresh() async throws {
        let backend = InMemoryTokenStorageBackend()
        let store = TokenStore(backend: backend)

        let s0 = try await store.session()
        XCTAssertEqual(s0.generation, 0)
        XCTAssertFalse(s0.isAuthenticated)

        let pending = try await store.beginSession(accessToken: "acc-1", refreshToken: "ref-1")
        XCTAssertEqual(pending.generation, 1)
        XCTAssertFalse(pending.isAuthenticated)

        let completed = try await store.completeSession(pending, userId: 7, username: "albert")
        XCTAssertEqual(completed.generation, 1)
        XCTAssertTrue(completed.isAuthenticated)

        let refreshed = try await store.refreshSession(completed, accessToken: "acc-2", refreshToken: "ref-2")
        XCTAssertTrue(refreshed)
        let afterRefresh = try await store.session()
        XCTAssertEqual(afterRefresh.generation, 1)
        let refreshedToken = try await store.token(for: afterRefresh)
        XCTAssertEqual(refreshedToken, "acc-2")

        try await store.clear(expected: afterRefresh)
        let loggedOut = try await store.session()
        XCTAssertEqual(loggedOut.generation, 2)
        XCTAssertFalse(loggedOut.isAuthenticated)
    }

    func testPersistentSessionObserverReceivesRecoveryAndLaterAccountChanges() async throws {
        let backend = InMemoryTokenStorageBackend(initial: StoredTokenSnapshot(
            generation: 1, accessToken: "recovered", userId: 7, username: "recovered-user"
        ))
        backend.setLoadError(Failure.storage)
        let store = TokenStore(backend: backend)
        let stream = await store.sessionsWhenAvailable()
        var iterator = stream.makeAsyncIterator()
        do {
            _ = try await store.session()
            XCTFail("首次读取应显示实际存储失败")
        } catch {
            XCTAssertEqual(error as? Failure, .storage)
        }
        backend.setLoadError(nil)
        let recovered = try await store.session()
        let replacement = try await store.installAuthenticatedSession(
            replacing: recovered, accessToken: "replacement", refreshToken: nil,
            userId: 9, username: "replacement-user", sealedWebCookie: nil
        )
        let first = await iterator.next()
        let second = await iterator.next()
        XCTAssertEqual(first, recovered)
        XCTAssertEqual(second, replacement)
    }

    func testWithSessionTokenThrowsSessionChangedOnMidFlightAccountSwitch() async throws {
        let store = TokenStore(backend: InMemoryTokenStorageBackend())
        let pending = try await store.beginSession(accessToken: "tok-user1", refreshToken: "ref-1")
        _ = try await store.completeSession(pending, userId: 1, username: "user1")

        let proceed = Mutex<CheckedContinuation<Void, Never>?>(nil)

        let outcomeTask = Task {
            try await store.authenticatedOutcome { _, token in
                XCTAssertEqual(token, "tok-user1")
                await withCheckedContinuation { cont in
                    proceed.withLock { $0 = cont }
                }
                return Outcome<String>.success("should-not-publish")
            }
        }

        while proceed.withLock({ $0 == nil }) {
            await Task.yield()
        }

        // Switch account while network request is in flight
        let pending2 = try await store.beginSession(accessToken: "tok-user2", refreshToken: "ref-2")
        _ = try await store.completeSession(pending2, userId: 2, username: "user2")

        proceed.withLock {
            let cont = $0
            $0 = nil
            return cont
        }?.resume()
        let outcome = try await outcomeTask.value
        XCTAssertEqual(outcome, .failed(.sessionChanged))
    }

    func testOneTimeOAuthStateSurvivesSpoofedMismatchAndConsumesOnce() async throws {
        let store = TokenStore(backend: InMemoryTokenStorageBackend())
        let noPendingInitial = try await store.consumeOAuthState("any-state")
        XCTAssertEqual(noPendingInitial, .noPending)

        try await store.saveOAuthState("real-state")

        let spoofed = try await store.consumeOAuthState("forged-state")
        XCTAssertEqual(spoofed, .mismatch)

        let empty = try await store.consumeOAuthState("")
        XCTAssertEqual(empty, .mismatch)

        let real = try await store.consumeOAuthState("real-state")
        XCTAssertEqual(real, .matched)

        let replay = try await store.consumeOAuthState("real-state")
        XCTAssertEqual(replay, .noPending)
    }

    func testDefaultTokenRefresherDeduplicatesConcurrent401sAndPreservesSessionOn500() async throws {
        let store = TokenStore(backend: InMemoryTokenStorageBackend())
        let pending = try await store.beginSession(accessToken: "old-token", refreshToken: "ref-old")
        let authed = try await store.completeSession(pending, userId: 10, username: "alice")

        let releaseRequest = Mutex<CheckedContinuation<Void, Never>?>(nil)

        let transport = StubDataTransport { request, _, _ in
            await withCheckedContinuation { cont in
                releaseRequest.withLock { $0 = cont }
            }
            let json = """
                {"access_token":"new-token","expires_in":604800,"refresh_token":"ref-new","user_id":"10"}
                """
            return (Data(json.utf8), StubDataTransport.response(url: request.url!, status: 200))
        }
        let client = APIClient.tokenClient(transport: transport, appVersion: "1.0")
        let config = AuthConfig(clientId: "cid", clientSecret: "csec", redirectURI: "chogumi://oauth/callback")
        let refresher = DefaultTokenRefresher(authAPI: AuthAPI(client: client, config: config), tokenStore: store)

        async let firstRefresh = refresher.refresh(rejectedAccessToken: "old-token")
        while releaseRequest.withLock({ $0 == nil }) {
            await Task.yield()
        }
        async let secondRefresh = refresher.refresh(rejectedAccessToken: "old-token")
        releaseRequest.withLock {
            let cont = $0
            $0 = nil
            return cont
        }?.resume()

        let (r1, r2) = try await (firstRefresh, secondRefresh)
        XCTAssertTrue(r1)
        XCTAssertTrue(r2)
        XCTAssertEqual(transport.recordedRequests.count, 1)
        let authedToken = try await store.token(for: authed)
        XCTAssertEqual(authedToken, "new-token")

        // Server 500 preserves login
        let serverErrorTransport = StubDataTransport { request, _, _ in
            (Data(), StubDataTransport.response(url: request.url!, status: 500))
        }
        let refresher500 = DefaultTokenRefresher(
            authAPI: AuthAPI(client: APIClient.tokenClient(transport: serverErrorTransport, appVersion: "1.0"), config: config),
            tokenStore: store
        )
        let r500 = try await refresher500.refresh(rejectedAccessToken: "new-token")
        XCTAssertFalse(r500)
        let sessionAfter500 = try await store.session()
        XCTAssertTrue(sessionAfter500.isAuthenticated)

        // OAuth 400 invalid_grant / INVALID_REFRESH_TOKEN clears session
        for body in [
            #"{"error":"invalid_grant"}"#,
            #"{"code":"INVALID_REFRESH_TOKEN","error":"Bad Request"}"#,
        ] {
            let p = try await store.beginSession(accessToken: "new-token", refreshToken: "ref-new")
            _ = try await store.completeSession(p, userId: 10, username: "alice")
            let badGrantTransport = StubDataTransport { request, _, _ in
                (Data(body.utf8), StubDataTransport.response(url: request.url!, status: 400))
            }
            let refresher400 = DefaultTokenRefresher(
                authAPI: AuthAPI(client: APIClient.tokenClient(transport: badGrantTransport, appVersion: "1.0"), config: config),
                tokenStore: store
            )
            let r400 = try await refresher400.refresh(rejectedAccessToken: "new-token")
            XCTAssertFalse(r400)
            let sessionAfter400 = try await store.session()
            XCTAssertFalse(sessionAfter400.isAuthenticated, body)
        }
    }

    func testDefaultTokenRefresherPreservesSessionAndPropagatesNonInvalidGrant4xxAndHandlesAccountSwitch() async throws {
        let store = TokenStore(backend: InMemoryTokenStorageBackend())
        let pending = try await store.beginSession(accessToken: "at-1", refreshToken: "rt-1")
        let session = try await store.completeSession(pending, userId: 1, username: "fixture_user")
        try await store.saveWebSession(session, sealedCookie: "sealed-test-cookie")
        let config = AuthConfig(clientId: "cid", clientSecret: "csec", redirectURI: "chogumi://oauth/callback")

        let nonLogoutCases: [(status: Int, body: String, expected: Failure)] = [
            (400, #"{"code":"INVALID_CLIENT_SECRET","error":"Bad Request"}"#, .http(status: 400, oauth: .invalidClient)),
            (400, #"{"code":"REDIRECT_URI_MISMATCH","error":"Bad Request"}"#, .http(status: 400, oauth: .invalidRequest)),
            (400, "{}", .http(status: 400)),
            (401, "{}", .http(status: 401)),
            (429, "{}", .http(status: 429)),
        ]

        for (status, body, expected) in nonLogoutCases {
            let refreshTransport = StubDataTransport { request, _, _ in
                (Data(body.utf8), StubDataTransport.response(url: request.url!, status: status))
            }
            let refresher = DefaultTokenRefresher(
                authAPI: AuthAPI(client: APIClient.tokenClient(transport: refreshTransport, appVersion: "1.0"), config: config),
                tokenStore: store
            )
            let apiTransport = StubDataTransport { request, _, _ in
                (Data("{}".utf8), StubDataTransport.response(url: request.url!, status: 401))
            }
            let apiClient = APIClient.sharedAPI(transport: apiTransport, appVersion: "1.0", tokenRefresher: refresher)
            let userAPI = UserAPI(client: apiClient)

            let outcome = try await outcomeOf {
                try await userAPI.getMe(accessToken: try await store.token(for: session))
            }
            XCTAssertEqual(outcome, .failed(expected), "status=\(status) body=\(body)")
            let currentSession = try await store.session()
            XCTAssertEqual(currentSession, session, "非 invalid_grant 的 4xx 不得清空会话")
            let currentAccess = try await store.token(for: session)
            XCTAssertEqual(currentAccess, "at-1")
            let currentGrant = try await store.refreshGrant()
            XCTAssertEqual(currentGrant?.refreshToken, "rt-1")
            let currentCookie = try await store.webCookie(for: session)
            XCTAssertEqual(currentCookie, "sealed-test-cookie")
        }

        // 刷新期间切号：旧账号的配置错误不得报告给新账号，映射为 .sessionChanged
        let arrived = Mutex<CheckedContinuation<Void, Never>?>(nil)
        let release = Mutex<CheckedContinuation<Void, Never>?>(nil)
        let entered = Mutex(false)
        let switchTransport = StubDataTransport { request, _, _ in
            entered.withLock { $0 = true }
            arrived.withLock { cont in
                let c = cont
                cont = nil
                return c
            }?.resume()
            await withCheckedContinuation { cont in
                release.withLock { $0 = cont }
            }
            return (
                Data(#"{"code":"INVALID_CLIENT_SECRET","error":"Bad Request"}"#.utf8),
                StubDataTransport.response(url: request.url!, status: 400)
            )
        }
        let switchRefresher = DefaultTokenRefresher(
            authAPI: AuthAPI(client: APIClient.tokenClient(transport: switchTransport, appVersion: "1.0"), config: config),
            tokenStore: store
        )

        let refreshingTask = Task {
            try await outcomeOf {
                try await switchRefresher.refresh(rejectedAccessToken: "at-1")
            }
        }
        if !entered.withLock({ $0 }) {
            await withCheckedContinuation { cont in
                if entered.withLock({ $0 }) {
                    cont.resume()
                } else {
                    arrived.withLock { $0 = cont }
                }
            }
        }
        let otherPending = try await store.beginSession(accessToken: "other-at", refreshToken: "other-rt")
        let otherSession = try await store.completeSession(otherPending, userId: 2, username: "other")
        while release.withLock({ $0 == nil }) {
            await Task.yield()
        }
        release.withLock {
            let c = $0
            $0 = nil
            return c
        }?.resume()

        let switchOutcome = try await refreshingTask.value
        XCTAssertEqual(switchOutcome, .failed(.sessionChanged))
        let finalSession = try await store.session()
        XCTAssertEqual(finalSession, otherSession)
        let finalGrant = try await store.refreshGrant()
        XCTAssertEqual(finalGrant?.refreshToken, "other-rt")
    }

    func testInvalidatePendingOAuthStateSurvivesCancellationAndPreservesNewerAttempt() async throws {
        struct StubCookieCipher: CookieCipher {
            func seal(_ plainText: String) -> String? { plainText }
            func open(_ cipherText: String) -> String? { cipherText }
        }
        let store = TokenStore(backend: InMemoryTokenStorageBackend())
        let config = AuthConfig(clientId: "cid", clientSecret: "csec", redirectURI: "chogumi://oauth/callback")
        let transport = StubDataTransport { request, _, _ in
            (Data(), StubDataTransport.response(url: request.url!, status: 200))
        }
        let client = APIClient.tokenClient(transport: transport, appVersion: "1.0")
        let authRepo = AuthRepository(
            authAPI: AuthAPI(client: client, config: config),
            userAPI: UserAPI(client: client),
            webLoginAPI: WebLoginAPI(transport: transport, config: config),
            webSessions: WebSessionRepository(
                tokenStore: store,
                cipher: StubCookieCipher(),
                api: WebSessionAPI(transport: transport)
            ),
            tokenStore: store
        )

        let url1 = try await authRepo.buildAuthorizeURL()
        let state1 = try XCTUnwrap(
            URLComponents(url: url1, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "state" })?.value
        )

        // 在已取消任务内触发清理仍必须完成落盘作废，防止事后外部回调复用被取消轮次的 state。
        let canceledCleanup = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            await authRepo.invalidatePendingOAuthState(expectedState: state1)
        }
        await canceledCleanup.value

        let replayed = try await authRepo.handleOAuthCallback(code: "stale-code", state: state1)
        XCTAssertFalse(replayed)

        // 新一轮授权生成 state2 后，旧轮次迟到的 expectedState=state1 清理不得误清 state2。
        let url2 = try await authRepo.buildAuthorizeURL()
        let state2 = try XCTUnwrap(
            URLComponents(url: url2, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "state" })?.value
        )
        await authRepo.invalidatePendingOAuthState(expectedState: state1)
        let consumed2 = try await store.consumeOAuthState(state2)
        XCTAssertEqual(consumed2, .matched)
    }

    func testAuthRepositoryCallbackErrorVerificationStorageFailureAndRoundIsolation() async throws {
        struct StubCookieCipher: CookieCipher {
            func seal(_ plainText: String) -> String? { plainText }
            func open(_ cipherText: String) -> String? { cipherText }
        }
        let backend = InMemoryTokenStorageBackend()
        let store = TokenStore(backend: backend)
        let config = AuthConfig(clientId: "cid", clientSecret: "csec", redirectURI: "chogumi://oauth/callback")
        let tokenInFlightEntered = Mutex(false)
        let enteredCont = Mutex<CheckedContinuation<Void, Never>?>(nil)
        let releaseTokenLogin = Mutex<CheckedContinuation<Void, Never>?>(nil)

        let transport = StubDataTransport { request, _, _ in
            let url = request.url!
            if url.path == "/v0/me" {
                if request.value(forHTTPHeaderField: "Authorization") == "Bearer slow-tok" {
                    tokenInFlightEntered.withLock { $0 = true }
                    enteredCont.withLock { cont in
                        let c = cont
                        cont = nil
                        return c
                    }?.resume()
                    await withCheckedContinuation { cont in
                        releaseTokenLogin.withLock { $0 = cont }
                    }
                    return (Data("{}".utf8), StubDataTransport.response(url: url, status: 401))
                }
                return (
                    Data(#"{"id":42,"username":"fixture_user","nickname":"Fixture User"}"#.utf8),
                    StubDataTransport.response(url: url, status: 200)
                )
            }
            return (Data(), StubDataTransport.response(url: url, status: 404))
        }
        let client = APIClient.tokenClient(transport: transport, appVersion: "1.0")
        let authRepo = AuthRepository(
            authAPI: AuthAPI(client: client, config: config),
            userAPI: UserAPI(client: client),
            webLoginAPI: WebLoginAPI(transport: transport, config: config),
            webSessions: WebSessionRepository(
                tokenStore: store,
                cipher: StubCookieCipher(),
                api: WebSessionAPI(transport: transport)
            ),
            tokenStore: store
        )

        // 1. 无待处理授权时，迟到或伪造回调安静忽略，不产生错误提示
        let noPendingErr = try await authRepo.handleOAuthCallbackError(error: "access_denied", state: "forged")
        XCTAssertNil(noPendingErr)
        let errWhenNoPending = await authRepo.lastLoginError
        XCTAssertNil(errWhenNoPending)

        // 2. 有待处理授权时：伪造或缺少 state 报回调不匹配且不消费真 state；随后真 state 回调仍生效
        let authURL = try await authRepo.buildAuthorizeURL()
        let validState = try XCTUnwrap(AuthAPI.oauthState(from: authURL))

        _ = try await authRepo.handleOAuthCallbackError(error: "access_denied", state: "forged")
        let mismatchErr = await authRepo.lastLoginError
        XCTAssertEqual(mismatchErr, .rejected(.loginCallbackMismatch))

        _ = try await authRepo.handleOAuthCallbackError(error: "access_denied", state: "")
        let emptyStateErr = await authRepo.lastLoginError
        XCTAssertEqual(emptyStateErr, .rejected(.loginCallbackMismatch))

        let reported = try await authRepo.handleOAuthCallbackError(error: "access_denied", state: validState)
        XCTAssertEqual(reported, .http(status: 403, oauth: .accessDenied))
        let pending = await authRepo.pendingLoginError
        XCTAssertEqual(pending?.reason, .http(status: 403, oauth: .accessDenied))
        if let pending {
            let claimedFirst = await authRepo.claimLoginError(pending)
            let claimedSecond = await authRepo.claimLoginError(pending)
            XCTAssertTrue(claimedFirst)
            XCTAssertFalse(claimedSecond)
        }

        // 3. 已消费该轮 state 后，再来伪造回调安静忽略（不再重复报回调不匹配）
        _ = try await authRepo.handleOAuthCallbackError(error: "access_denied", state: "forged-after-consume")
        let errAfterConsume = await authRepo.lastLoginError
        XCTAssertNil(errAfterConsume)

        // 4. 核对 state 写盘失败时必须归为 .storage（而非网络中断）
        let urlForDiskErr = try await authRepo.buildAuthorizeURL()
        let stateForDiskErr = try XCTUnwrap(AuthAPI.oauthState(from: urlForDiskErr))
        struct DiskFullError: Error {}
        backend.setSaveError(DiskFullError())
        _ = try await authRepo.handleOAuthCallbackError(error: "access_denied", state: stateForDiskErr)
        let storageErr = await authRepo.lastLoginError
        XCTAssertEqual(storageErr, .storage)
        backend.setSaveError(nil)

        // 5. 上一轮令牌登录在途收尾期间新发起 buildAuthorizeURL，旧轮收尾不得清掉新 oauthState
        let slowLogin = Task {
            try await authRepo.loginWithToken("slow-tok")
        }
        if !tokenInFlightEntered.withLock({ $0 }) {
            await withCheckedContinuation { cont in
                if tokenInFlightEntered.withLock({ $0 }) {
                    cont.resume()
                } else {
                    enteredCont.withLock { $0 = cont }
                }
            }
        }
        let newerURL = try await authRepo.buildAuthorizeURL()
        let newerState = try XCTUnwrap(AuthAPI.oauthState(from: newerURL))
        while releaseTokenLogin.withLock({ $0 == nil }) {
            await Task.yield()
        }
        releaseTokenLogin.withLock {
            let c = $0
            $0 = nil
            return c
        }?.resume()
        let slowResult = try await slowLogin.value
        XCTAssertFalse(slowResult)
        let consumedNewer = try await store.consumeOAuthState(newerState)
        XCTAssertEqual(consumedNewer, .matched, "上一轮登录收尾不得清掉新发起的 oauthState")

        // 6. 已登录状态下，伪造 error 回调不破坏已登录会话且不写登录错误
        let loggedIn = try await authRepo.loginWithToken("active-token")
        XCTAssertTrue(loggedIn)
        let errWhileLoggedInResult = try await authRepo.handleOAuthCallbackError(error: "access_denied", state: "forged")
        let stillLoggedIn = await authRepo.isLoggedIn
        let errWhileLoggedIn = await authRepo.lastLoginError
        XCTAssertNil(errWhileLoggedInResult)
        XCTAssertTrue(stillLoggedIn)
        XCTAssertNil(errWhileLoggedIn)
    }

    func testAuthRepositoryDirectResultsPreserveExactFailureEvenWhenObserverClaimsQueueFirst() async throws {
        struct StubCookieCipher: CookieCipher {
            func seal(_ plainText: String) -> String? { plainText }
            func open(_ cipherText: String) -> String? { cipherText }
        }
        let backend = InMemoryTokenStorageBackend()
        let store = TokenStore(backend: backend)
        let config = AuthConfig(clientId: "cid", clientSecret: "csec", redirectURI: "chogumi://oauth/callback")
        let mode = Mutex<String>("exchange_invalid_grant")

        let transport = StubDataTransport { request, _, _ in
            let url = request.url!
            let current = mode.withLock { $0 }
            if url.path == "/oauth/access_token" {
                if current == "exchange_offline" {
                    throw URLError(.notConnectedToInternet)
                }
                return (
                    Data(#"{"statusCode":400,"code":"INVALID_AUTHORIZATION_CODE","error":"Bad Request"}"#.utf8),
                    StubDataTransport.response(url: url, status: 400)
                )
            }
            if url.path == "/v0/me" {
                return (Data("{}".utf8), StubDataTransport.response(url: url, status: 401))
            }
            return (Data(), StubDataTransport.response(url: url, status: 404))
        }

        let client = APIClient.tokenClient(transport: transport, appVersion: "1.0")
        let authRepo = AuthRepository(
            authAPI: AuthAPI(client: client, config: config),
            userAPI: UserAPI(client: client),
            webLoginAPI: WebLoginAPI(transport: transport, config: config),
            webSessions: WebSessionRepository(
                tokenStore: store,
                cipher: StubCookieCipher(),
                api: WebSessionAPI(transport: transport)
            ),
            tokenStore: store
        )

        // 模拟 LoginScreen 的常驻观察者：一收到 PendingLoginFailure 立刻 claim 消费队列。
        let claimedByObserver = Mutex<[PendingLoginFailure]>([])
        let observerReady = Mutex<CheckedContinuation<Void, Never>?>(nil)
        let observerStarted = Mutex(false)
        let observer = Task {
            let stream = await authRepo.loginErrors()
            observerStarted.withLock { $0 = true }
            observerReady.withLock { cont in
                let c = cont
                cont = nil
                return c
            }?.resume()
            for await pending in stream {
                guard let pending else { continue }
                if await authRepo.claimLoginError(pending) {
                    claimedByObserver.withLock { $0.append(pending) }
                }
            }
        }
        defer { observer.cancel() }

        if !observerStarted.withLock({ $0 }) {
            await withCheckedContinuation { cont in
                if observerStarted.withLock({ $0 }) {
                    cont.resume()
                } else {
                    observerReady.withLock { $0 = cont }
                }
            }
        }

        // 1. 浏览器回调换码返回 INVALID_AUTHORIZATION_CODE：即便观察者先一步清空队列，返回值仍为准确失败而非回调不匹配
        let url1 = try await authRepo.buildAuthorizeURL()
        let state1 = try XCTUnwrap(AuthAPI.oauthState(from: url1))
        let cb1 = try await authRepo.handleOAuthCallbackResult(code: "bad_code", state: state1)
        guard case .failed(let pending1) = cb1 else {
            return XCTFail("Expected .failed, got \(cb1)")
        }
        XCTAssertEqual(pending1.reason, .http(status: 400, oauth: .invalidGrant))
        _ = await authRepo.claimLoginError(pending1)

        // 2. 浏览器回调换码断网：返回值仍保留 .offline
        mode.withLock { $0 = "exchange_offline" }
        let url2 = try await authRepo.buildAuthorizeURL()
        let state2 = try XCTUnwrap(AuthAPI.oauthState(from: url2))
        let cb2 = try await authRepo.handleOAuthCallbackResult(code: "code_2", state: state2)
        guard case .failed(let pending2) = cb2 else {
            return XCTFail("Expected .failed(.offline), got \(cb2)")
        }
        XCTAssertEqual(pending2.reason, .offline)
        _ = await authRepo.claimLoginError(pending2)

        // 3. 回调错误核对 state 时磁盘写盘失败：handleOAuthCallbackErrorResult 直接返回 .storage
        let url3 = try await authRepo.buildAuthorizeURL()
        let state3 = try XCTUnwrap(AuthAPI.oauthState(from: url3))
        struct DiskError: Error {}
        backend.setSaveError(DiskError())
        let errPending3 = try await authRepo.handleOAuthCallbackErrorResult(error: "access_denied", state: state3)
        XCTAssertEqual(errPending3?.reason, .storage)
        backend.setSaveError(nil)

        // 4. Token 登录失败：loginWithTokenResult 直接返回 .http(401)
        let tokResult = try await authRepo.loginWithTokenResult("bad-tok")
        guard case .failed(let pending4) = tokResult else {
            return XCTFail("Expected .failed(.http(401)), got \(tokResult)")
        }
        XCTAssertEqual(pending4.reason, .http(status: 401))
        _ = await authRepo.claimLoginError(pending4)

        // 确认观察者或直接调用方都已消费完队列，不残留未领取错误
        let leftover = await authRepo.pendingLoginError
        XCTAssertNil(leftover)
    }

    func testPasswordSignInAndTokenRefreshHandleLiveNumericUserIdOmittedRefreshFieldsAndQueryActionForm() async throws {
        struct StubCookieCipher: CookieCipher {
            func seal(_ plainText: String) -> String? { "sealed:\(plainText)" }
            func open(_ cipherText: String) -> String? {
                cipherText.hasPrefix("sealed:") ? String(cipherText.dropFirst("sealed:".count)) : nil
            }
        }
        let backend = InMemoryTokenStorageBackend()
        let store = TokenStore(backend: backend)
        let config = AuthConfig(clientId: "bgm123", clientSecret: "sec456", redirectURI: "chogumi://oauth/callback")

        let transport = StubDataTransport { request, _, index in
            let url = request.url!
            switch index {
            case 0:
                // GET /login -> formhash + initial cookie
                let res = HTTPURLResponse(
                    url: url,
                    statusCode: 200,
                    httpVersion: "HTTP/1.1",
                    headerFields: ["Set-Cookie": "chii_sid=sid1; Path=/"]
                )!
                return (Data(#"<input type="hidden" name="formhash" value="fh_login">"#.utf8), res)
            case 1:
                // GET /signup/captcha -> GIF bytes
                return (Data([0x47, 0x49, 0x46, 0x38, 0x39, 0x61]), StubDataTransport.response(url: url, status: 200))
            case 2:
                // POST /FollowTheRabbit -> 302 + Domain=.bgm.tv chii_auth cookie
                let res = HTTPURLResponse(
                    url: url,
                    statusCode: 302,
                    httpVersion: "HTTP/1.1",
                    headerFields: [
                        "Location": "https://bgm.tv/",
                        "Set-Cookie": "chii_auth=auth_cookie_ok; Domain=.bgm.tv; Path=/; Secure",
                    ]
                )!
                return (Data(), res)
            case 3:
                // GET https://next.bgm.tv/oauth/authorize -> 200 confirmation form with query-only relative action & 2 submit buttons
                XCTAssertEqual(url.host, "next.bgm.tv")
                XCTAssertEqual(url.path, "/oauth/authorize")
                XCTAssertEqual(request.value(forHTTPHeaderField: "Cookie"), "chii_auth=auth_cookie_ok")
                let html = """
                <form method="post" action="?client_id=bgm123&amp;response_type=code">
                    <input type="hidden" name="formhash" value="fh_oauth">
                    <input type="submit" name="submit" value="授权">
                    <input type="submit" name="cancel" value="取消">
                </form>
                """
                return (Data(html.utf8), StubDataTransport.response(url: url, status: 200))
            case 4:
                // POST https://next.bgm.tv/oauth/authorize?client_id=bgm123&response_type=code -> 302 callback with code
                XCTAssertEqual(url.host, "next.bgm.tv")
                XCTAssertEqual(url.path, "/oauth/authorize")
                XCTAssertEqual(url.query, "client_id=bgm123&response_type=code")
                let bodyText = String(data: request.httpBody ?? Data(), encoding: .utf8) ?? ""
                XCTAssertTrue(bodyText.contains("formhash=fh_oauth"))
                XCTAssertFalse(bodyText.contains("cancel="))
                let res = HTTPURLResponse(
                    url: url,
                    statusCode: 302,
                    httpVersion: "HTTP/1.1",
                    headerFields: ["Location": "chogumi://oauth/callback?code=live_code_99"]
                )!
                return (Data(), res)
            case 5:
                // POST https://next.bgm.tv/oauth/access_token (authorization_code) -> numeric user_id!
                XCTAssertEqual(url.host, "next.bgm.tv")
                let json = #"{"access_token":"at_live","expires_in":1209600,"token_type":"Bearer","scope":null,"refresh_token":"rt_initial","user_id":854123}"#
                return (Data(json.utf8), StubDataTransport.response(url: url, status: 200))
            case 6:
                // GET /v0/me
                let json = #"{"id":854123,"username":854123,"nickname":"LiveUser"}"#
                return (Data(json.utf8), StubDataTransport.response(url: url, status: 200))
            case 7:
                // POST https://next.bgm.tv/oauth/access_token (refresh_token) -> omits user_id and omits refresh_token
                XCTAssertEqual(url.host, "next.bgm.tv")
                let json = #"{"access_token":"at_refreshed_1","expires_in":1209600,"token_type":"Bearer","scope":null}"#
                return (Data(json.utf8), StubDataTransport.response(url: url, status: 200))
            default:
                XCTFail("Unexpected request index \(index): \(url)")
                return (Data(), StubDataTransport.response(url: url, status: 500))
            }
        }

        let client = APIClient.tokenClient(transport: transport, appVersion: "1.0")
        let authAPI = AuthAPI(client: client, config: config)
        let authRepo = AuthRepository(
            authAPI: authAPI,
            userAPI: UserAPI(client: client),
            webLoginAPI: WebLoginAPI(transport: transport, config: config),
            webSessions: WebSessionRepository(
                tokenStore: store,
                cipher: StubCookieCipher(),
                api: WebSessionAPI(transport: transport)
            ),
            tokenStore: store
        )

        let captchaOutcome = try await authRepo.passwordCaptcha()
        guard case .success(let captcha) = captchaOutcome else {
            XCTFail("Expected captcha success, got \(captchaOutcome)")
            return
        }
        let signInOk = try await authRepo.loginWithPassword(
            attempt: captcha.attempt,
            email: "user@example.com",
            password: "secret",
            captcha: "abcd"
        )
        XCTAssertTrue(signInOk)
        let authedState = await authRepo.currentSessionState
        XCTAssertEqual(authedState, .authenticated(SignedInAccount(userId: 854_123, username: "854123")))

        // Refresh omits user_id and refresh_token -> new access_token saved AND initial refresh_token preserved!
        let refresher = DefaultTokenRefresher(authAPI: authAPI, tokenStore: store)
        let refreshedOk = try await refresher.refresh(rejectedAccessToken: "at_live")
        XCTAssertTrue(refreshedOk)
        let snap = backend.currentSnapshot()
        XCTAssertEqual(snap?.accessToken, "at_refreshed_1")
        XCTAssertEqual(snap?.refreshToken, "rt_initial")
    }
}
