@testable import ChogumiData
import ChogumiModel
import ChogumiNetwork
import Foundation
import Synchronization
import XCTest

private final class Batch3AClock: AppClock {
    private let now: Mutex<Int64>

    init(_ initial: Int64) {
        self.now = Mutex(initial)
    }

    func nowMillis() -> Int64 {
        now.withLock { $0 }
    }

    func advance(by delta: Int64) {
        now.withLock { $0 += delta }
    }
}

private final class Batch3ADataStubTransport: HTTPTransport {
    private let handler: @Sendable (URLRequest, Bool) async throws -> (Data, HTTPURLResponse)

    init(_ handler: @escaping @Sendable (URLRequest, Bool) async throws -> (Data, HTTPURLResponse)) {
        self.handler = handler
    }

    func perform(_ request: URLRequest, followRedirects: Bool) async throws -> (Data, HTTPURLResponse) {
        try await handler(request, followRedirects)
    }

    static func response(
        _ request: URLRequest,
        status: Int = 200,
        headers: [String: String] = [:]
    ) -> HTTPURLResponse {
        HTTPURLResponse(
            url: request.url ?? URL(string: "https://bgm.tv")!,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: headers
        )!
    }
}

private struct Batch3APassthroughCipher: CookieCipher {
    func seal(_ plaintext: String) -> String? { "sealed:\(plaintext)" }
    func open(_ sealed: String) -> String? {
        sealed.hasPrefix("sealed:") ? String(sealed.dropFirst("sealed:".count)) : nil
    }
}

private final class ManualBlockedUsersFeed: BlockedUsersFeed {
    private let state = Mutex<(current: BlockedUsers?, continuations: [UUID: AsyncStream<BlockedUsers>.Continuation])>((nil, [:]))

    func send(_ value: BlockedUsers) {
        let targets = state.withLock { s -> [AsyncStream<BlockedUsers>.Continuation] in
            s.current = value
            return Array(s.continuations.values)
        }
        for continuation in targets {
            continuation.yield(value)
        }
    }

    func current() -> AsyncStream<BlockedUsers> {
        let id = UUID()
        let (stream, continuation) = AsyncStream<BlockedUsers>.makeStream()
        let existing = state.withLock { s -> BlockedUsers? in
            s.continuations[id] = continuation
            return s.current
        }
        if let existing {
            continuation.yield(existing)
        }
        continuation.onTermination = { [weak self] _ in
            self?.state.withLock { _ = $0.continuations.removeValue(forKey: id) }
        }
        return stream
    }
}

final class UserSocialNsfwAndTimelineRepositoriesTests: XCTestCase {
    private static let privacyAccountHTML = """
    <html><script>var CHOBITS_UID = 7;</script><input type="hidden" name="formhash" value="fh7"></html>
    """

    private static let settingsFormHTML = """
    <form method="post" action="/settings" enctype="multipart/form-data">
        <input type="hidden" name="formhash" value="fh7">
        <input type="text" name="nickname" value="OldNick">
        <input type="text" name="sign_input" value="OldSign">
        <textarea name="newbio">OldBio</textarea>
        <input type="checkbox" name="show_nsfw_subject" value="1">
        <input type="file" name="picfile">
        <input type="submit" name="submit" value="保存修改">
    </form>
    """

    // MARK: - AccountMe

    func testAccountMeSharesConcurrentFetchAndResolvesWebTimeZone() async throws {
        let meCalls = Mutex(0)
        let offsetToReturn = Mutex<Int?>(9)

        let transport = Batch3ADataStubTransport { request, _ in
            if request.url?.path == "/v0/me" {
                meCalls.withLock { $0 += 1 }
                try await Task.sleep(for: .milliseconds(20))
                let offsetField = offsetToReturn.withLock { $0 }.map { #","time_offset":\#($0)"# } ?? ""
                let body = #"{"id":7,"username":"u7","nickname":"U7"\#(offsetField)}"#
                return (Data(body.utf8), Batch3ADataStubTransport.response(request, status: 200))
            }
            return (Data(), Batch3ADataStubTransport.response(request, status: 404))
        }

        let tokenStore = TokenStore(
            backend: InMemoryTokenStorageBackend(
                initial: StoredTokenSnapshot(generation: 1, accessToken: "tok7", userId: 7, username: "u7")
            )
        )
        let session = try await tokenStore.session()
        let accountMe = AccountMe(
            userAPI: UserAPI(client: APIClient(transport: transport, userAgent: "Chogumi/test")),
            tokenStore: tokenStore
        )

        async let first = accountMe.get(session: session)
        async let second = accountMe.get(session: session)
        let (a, b) = try await (first, second)
        XCTAssertEqual(a.id, 7)
        XCTAssertEqual(b.id, 7)
        XCTAssertEqual(meCalls.withLock { $0 }, 1, "并发 /v0/me 应经 SharedFetch 合并为单次网络请求")

        let zone = try await accountMe.webTimeZone(session: session)
        XCTAssertEqual(zone.secondsFromGMT(), 9 * 3600)

        // 换号后若服务端偏移缺失或越界，回落 UTC+8
        offsetToReturn.withLock { $0 = 99 }
        let s2 = try await tokenStore.beginSession(accessToken: "tok8")
        let completed2 = try await tokenStore.completeSession(s2, userId: 8, username: "u8")
        let fallbackZone = try await accountMe.webTimeZone(session: completed2)
        XCTAssertEqual(fallbackZone.secondsFromGMT(), 8 * 3600)
    }

    // MARK: - NSFW Preference Repository & Synchronizer

    func testAccountSwitchWaitsForStartedPrivacyCacheWrite() async throws {
        final class PausedBackend: NsfwPreferenceStorageBackend, Sendable {
            let entered = XCTestExpectation(description: "实际偏好缓存提交已开始")
            let release = DispatchSemaphore(value: 0)
            let saved = Mutex<[String: NsfwPreference]>([:])
            func loadAll() throws -> [String: NsfwPreference] { [:] }
            func saveAll(_ map: [String: NsfwPreference]) throws {
                entered.fulfill()
                guard release.wait(timeout: .now() + 5) == .success else { throw Failure.storage }
                saved.withLock { $0 = map }
            }
        }
        let backend = PausedBackend()
        let store = TokenStore(backend: InMemoryTokenStorageBackend(initial: StoredTokenSnapshot(
            generation: 1, accessToken: "a", userId: 7, username: "a"
        )))
        let transport = Batch3ADataStubTransport { request, _ in
            let body = #"{"preferences":{"allowNsfw":true,"showNsfwSubject":true,"canSetNsfwSubject":true}}"#
            return (Data(body.utf8), Batch3ADataStubTransport.response(request, status: 200))
        }
        let repo = NsfwPreferenceRepository(
            backend: backend, privacyAPI: PrivacyAPI(client: APIClient(transport: transport, userAgent: "Test")),
            tokenStore: store, webSessions: WebSessionRepository(tokenStore: store, cipher: Batch3APassthroughCipher(), api: WebSessionAPI(transport: transport))
        )
        let first = try await store.requireSession()
        let read = Task { try await repo.refresh(session: first) }
        await fulfillment(of: [backend.entered], timeout: 3)
        let switching = expectation(description: "已发起身份替换")
        let installed = XCTestExpectation(description: "新身份已持久化")
        let switchAccount = Task {
            switching.fulfill()
            let account = try await store.installAuthenticatedSession(replacing: first, accessToken: "b", refreshToken: nil,
                userId: 8, username: "b", sealedWebCookie: nil)
            installed.fulfill()
            return account
        }
        await fulfillment(of: [switching], timeout: 2)
        let early = await XCTWaiter.fulfillment(of: [installed], timeout: 0.25)
        backend.release.signal()
        XCTAssertEqual(early, .timedOut, "不能在已开始的本地写中途发布另一个账号")
        let second = try await switchAccount.value
        _ = try await read.value
        XCTAssertEqual(Array(backend.saved.withLock { $0.keys.sorted() }), ["7"])
        let otherPreference = try await repo.cached(session: second)
        XCTAssertNil(otherPreference)
    }

    func testNsfwRepositoryHandles403CannotSet5xxAndTimeoutWebFallbackAndSynchronizer() async throws {
        let patchMode = Mutex<String>("403_unknown")
        let getMode = Mutex<String>("ok")
        let serverShowNsfw = Mutex(false)
        let privacyGetCalls = Mutex(0)
        let webSettingsPostCalls = Mutex(0)

        let transport = Batch3ADataStubTransport { request, _ in
            let path = request.url?.path ?? ""
            if path == "/p1/privacy" && request.httpMethod == "GET" {
                privacyGetCalls.withLock { $0 += 1 }
                if getMode.withLock({ $0 }) == "scope_missing" {
                    let body = #"{"code":"NOT_ALLOWED","error":"Forbidden","message":"you don't have permission to read:user","statusCode":403}"#
                    return (Data(body.utf8), Batch3ADataStubTransport.response(request, status: 403))
                }
                let on = serverShowNsfw.withLock { $0 }
                let body = #"{"preferences":{"allowNsfw":\#(on),"showNsfwSubject":\#(on),"canSetNsfwSubject":true}}"#
                return (Data(body.utf8), Batch3ADataStubTransport.response(request, status: 200))
            }
            if path == "/p1/privacy" && request.httpMethod == "PATCH" {
                let mode = patchMode.withLock { $0 }
                if mode == "403_unknown" {
                    return (Data("{}".utf8), Batch3ADataStubTransport.response(request, status: 403))
                }
                if mode == "403_scope" {
                    let body = #"{"code":"NOT_ALLOWED","error":"Forbidden","message":"you don't have permission to write:user","statusCode":403}"#
                    return (Data(body.utf8), Batch3ADataStubTransport.response(request, status: 403))
                }
                if mode == "403_nsfw_denied" {
                    let body = #"{"code":"NOT_ALLOWED","error":"Forbidden","message":"you don't have permission to set nsfw subject preference","statusCode":403}"#
                    return (Data(body.utf8), Batch3ADataStubTransport.response(request, status: 403))
                }
                if mode == "500" {
                    return (Data("{}".utf8), Batch3ADataStubTransport.response(request, status: 500))
                }
                if mode == "timeout" {
                    throw URLError(.timedOut)
                }
                return (Data("{}".utf8), Batch3ADataStubTransport.response(request, status: 500))
            }
            if path == "/settings/privacy" && request.httpMethod == "GET" {
                return (Data(Self.privacyAccountHTML.utf8), Batch3ADataStubTransport.response(request, status: 200))
            }
            if path == "/settings" && request.httpMethod == "GET" {
                return (Data(Self.settingsFormHTML.utf8), Batch3ADataStubTransport.response(request, status: 200))
            }
            if path == "/settings" && request.httpMethod == "POST" {
                webSettingsPostCalls.withLock { $0 += 1 }
                let raw = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
                if patchMode.withLock({ $0 }) != "web_mismatch" {
                    serverShowNsfw.withLock { $0 = raw.contains("name=\"show_nsfw_subject\"") }
                }
                return (Data("ok".utf8), Batch3ADataStubTransport.response(request, status: 302))
            }
            return (Data(), Batch3ADataStubTransport.response(request, status: 404))
        }

        let tokenStore = TokenStore(
            backend: InMemoryTokenStorageBackend(
                initial: StoredTokenSnapshot(
                    generation: 1,
                    accessToken: "tok7",
                    userId: 7,
                    username: "u7",
                    sealedWebCookie: "sealed:chii_auth=c7"
                )
            )
        )
        let webSessions = WebSessionRepository(
            tokenStore: tokenStore,
            cipher: Batch3APassthroughCipher(),
            api: WebSessionAPI(transport: transport)
        )
        let repo = NsfwPreferenceRepository(
            backend: InMemoryNsfwPreferenceBackend(),
            privacyAPI: PrivacyAPI(client: APIClient(transport: transport, userAgent: "Chogumi/test")),
            tokenStore: tokenStore,
            webSessions: webSessions
        )

        // 先刷新出可修改的基线缓存
        let initialRefresh = try await repo.refresh()
        XCTAssertEqual(initialRefresh, .success(NsfwPreference(allowNsfw: false, showNsfwSubject: false, canSetNsfwSubject: true)))

        // 1a. 未说明原因的 403：保留原有可修改性，不得锁死开关
        let unknown403 = try await repo.setShowNsfw(true)
        XCTAssertEqual(unknown403, .failed(.http(status: 403)))
        let cachedAfterUnknown403 = try await repo.cached()
        XCTAssertEqual(cachedAfterUnknown403?.canSetNsfwSubject, true)

        // 1b. 缺少令牌权限的 403：返回 .tokenScopeMissing 且保留 canSetNsfwSubject = true
        patchMode.withLock { $0 = "403_scope" }
        let scope403 = try await repo.setShowNsfw(true)
        XCTAssertEqual(scope403, .failed(.rejected(.tokenScopeMissing)))
        let cachedAfterScope403 = try await repo.cached()
        XCTAssertEqual(cachedAfterScope403?.canSetNsfwSubject, true)

        // 1c. 明确拒绝修改 NSFW 偏好的 403：映射为 .nsfwSettingNotAllowed 并在本地记住 canSetNsfwSubject = false
        patchMode.withLock { $0 = "403_nsfw_denied" }
        let forbiddenResult = try await repo.setShowNsfw(true)
        XCTAssertEqual(forbiddenResult, .failed(.rejected(.nsfwSettingNotAllowed)))
        let cachedAfter403 = try await repo.cached()
        XCTAssertEqual(cachedAfter403?.canSetNsfwSubject, false)

        // 2. 500：走网页 /settings 表单提交并回读 /p1/privacy 确认
        patchMode.withLock { $0 = "500" }
        let webResult = try await repo.setShowNsfw(true)
        XCTAssertEqual(webResult, .success(NsfwPreference(allowNsfw: true, showNsfwSubject: true, canSetNsfwSubject: true)))
        let showAfter = await repo.showNsfw(for: try await tokenStore.session())
        XCTAssertTrue(showAfter)

        // 2b. 网页提交后回读返回缺权限 403：保留 .tokenScopeMissing（不吞成 .privacySettingUnavailable）
        getMode.withLock { $0 = "scope_missing" }
        let readbackScopeMissing = try await repo.setShowNsfw(false)
        XCTAssertEqual(readbackScopeMissing, .failed(.rejected(.tokenScopeMissing)))
        getMode.withLock { $0 = "ok" }

        // 3. 超时：幂等覆盖写同样允许走网页补偿（onWebIfUnconfirmed）
        patchMode.withLock { $0 = "timeout" }
        let timeoutResult = try await repo.setShowNsfw(false)
        XCTAssertEqual(timeoutResult, .success(NsfwPreference(allowNsfw: false, showNsfwSubject: false, canSetNsfwSubject: true)))
        XCTAssertEqual(webSettingsPostCalls.withLock { $0 }, 3)

        // 4. 网页提交后回读仍是旧值：返回 .privacySettingUnavailable
        patchMode.withLock { $0 = "web_mismatch" }
        let mismatchResult = try await repo.setShowNsfw(true)
        XCTAssertEqual(mismatchResult, .failed(.rejected(.privacySettingUnavailable)))

        // 5. Synchronizer：按 generation 去重，启动恢复 + 直接换号 + 同号重登均触发刷新
        let callsBeforeSync = privacyGetCalls.withLock { $0 }
        let sync = NsfwPreferenceSynchronizer(tokenStore: tokenStore, nsfwRepository: repo)
        defer { sync.stop() }

        try await Task.sleep(for: .milliseconds(40))
        let afterStartup = privacyGetCalls.withLock { $0 }
        XCTAssertGreaterThan(afterStartup, callsBeforeSync, "启动恢复已登录会话应触发一次刷新")

        // 直接换号（7 -> 8）
        let s8 = try await tokenStore.beginSession(accessToken: "tok8")
        _ = try await tokenStore.completeSession(s8, userId: 8, username: "u8")
        try await Task.sleep(for: .milliseconds(40))
        let afterSwitch = privacyGetCalls.withLock { $0 }
        XCTAssertGreaterThan(afterSwitch, afterStartup, "直接换号（新 generation）应再次触发刷新")

        // 同号重登（8 -> 8，新 generation）
        let s8b = try await tokenStore.beginSession(accessToken: "tok8b")
        _ = try await tokenStore.completeSession(s8b, userId: 8, username: "u8")
        try await Task.sleep(for: .milliseconds(40))
        let afterRelogin = privacyGetCalls.withLock { $0 }
        XCTAssertGreaterThan(afterRelogin, afterSwitch, "同号重登（新 generation）同样应触发刷新")
    }

    // MARK: - BlocklistRepository & FriendsRepository

    func testBlocklistRepositoryTimeoutLateArrivalBackoffAndProfileResolution() async throws {
        let clock = Batch3AClock(10_000)
        let blocklistMode = Mutex<String>("slow")
        let blocklistCalls = Mutex(0)

        let transport = Batch3ADataStubTransport { request, _ in
            let path = request.url?.path ?? ""
            if path == "/p1/blocklist" {
                blocklistCalls.withLock { $0 += 1 }
                let mode = blocklistMode.withLock { $0 }
                if mode == "slow" {
                    try await Task.sleep(for: .milliseconds(80))
                    return (Data(#"{"blocklist":[201,202]}"#.utf8), Batch3ADataStubTransport.response(request, status: 200))
                }
                if mode == "fail" {
                    return (Data("{}".utf8), Batch3ADataStubTransport.response(request, status: 500))
                }
                return (Data(#"{"blocklist":[201,202]}"#.utf8), Batch3ADataStubTransport.response(request, status: 200))
            }
            if path == "/user/201" {
                return (Data(), Batch3ADataStubTransport.response(request, status: 302, headers: ["Location": "https://bgm.tv/user/alice"]))
            }
            if path == "/user/202" {
                return (Data(), Batch3ADataStubTransport.response(request, status: 404))
            }
            if path == "/p1/users/alice" {
                let body = #"{"id":201,"username":"alice","nickname":"Alice &amp; Co"}"#
                return (Data(body.utf8), Batch3ADataStubTransport.response(request, status: 200))
            }
            return (Data(), Batch3ADataStubTransport.response(request, status: 404))
        }

        let tokenStore = TokenStore(
            backend: InMemoryTokenStorageBackend(
                initial: StoredTokenSnapshot(generation: 1, accessToken: "tok7", userId: 7, username: "u7")
            )
        )
        let client = APIClient(transport: transport, userAgent: "Chogumi/test")
        let repo = BlocklistRepository(
            backend: InMemorySocialListBackend(),
            userAPI: UserAPI(client: client),
            tokenStore: tokenStore,
            webSessions: WebSessionRepository(
                tokenStore: tokenStore,
                cipher: Batch3APassthroughCipher(),
                api: WebSessionAPI(transport: transport)
            ),
            clock: clock,
            firstWaitMillis: 15
        )

        // 1. 首拍超时（15ms < 80ms）：先发 .none，后台拉取完成后补发 [201, 202]
        let received: [BlockedUsers] = await Task {
            var collected: [BlockedUsers] = []
            for await value in repo.current() {
                collected.append(value)
                if value.hides(201) { break }
            }
            return collected
        }.value
        XCTAssertEqual(received.first, BlockedUsers.none)
        XCTAssertEqual(received.last, BlockedUsers(ids: [201, 202]))

        // 2. blockedUsers()：保序并发解析（201 解析出 p1 完整昵称，202 查无此人降级为占位 UserBo）
        blocklistMode.withLock { $0 = "fast" }
        let usersOutcome = try await repo.blockedUsers()
        guard case .success(let users) = usersOutcome else {
            return XCTFail("Expected success, got \(usersOutcome)")
        }
        XCTAssertEqual(users.map(\.id), [201, 202])
        XCTAssertEqual(users[0].username, "alice")
        XCTAssertEqual(users[0].nickname, "Alice & Co")
        XCTAssertEqual(users[1].username, "")

        // 3. 无缓存失败退避 1 分钟
        let backoffRepo = BlocklistRepository(
            backend: InMemorySocialListBackend(),
            userAPI: UserAPI(client: client),
            tokenStore: tokenStore,
            webSessions: WebSessionRepository(
                tokenStore: tokenStore,
                cipher: Batch3APassthroughCipher(),
                api: WebSessionAPI(transport: transport)
            ),
            clock: clock,
            firstWaitMillis: 100
        )
        blocklistMode.withLock { $0 = "fail" }
        let callsBeforeFail = blocklistCalls.withLock { $0 }
        let session = try await tokenStore.session()
        _ = try await backoffRepo.of(session: session)
        _ = try await backoffRepo.of(session: session)
        XCTAssertEqual(blocklistCalls.withLock { $0 } - callsBeforeFail, 1, "1 分钟退避期内不应重复请求失败的 /p1/blocklist")
        clock.advance(by: BlocklistRepository.retryBackoffMillis + 1)
        _ = try await backoffRepo.of(session: session)
        XCTAssertEqual(blocklistCalls.withLock { $0 } - callsBeforeFail, 2, "退避期过后应允许重试")
    }

    // MARK: - UserRepository

    func testUserRepositoryProfileMergeIndexCreatorBackfillWebFallbacksAndProfileEdit() async throws {
        let db = try CacheDatabase(location: .inMemory)
        let clock = Batch3AClock(100_000)
        let friendIds = Mutex([42, 43])
        let blockIds = Mutex<[Int]>([])
        let currentNickname = Mutex("OldNick")
        let disconnectCalled = Mutex(false)
        let webBlockCalled = Mutex(false)
        let failP1User = Mutex(false)

        let transport = Batch3ADataStubTransport { request, _ in
            let path = request.url?.path ?? ""
            let method = request.httpMethod ?? "GET"

            if path == "/v0/me" {
                let body = #"{"id":7,"username":"u7","nickname":"V0Nick","sign":"V0Sign","avatar":{"large":"https://img/v0.jpg","medium":"","small":""}}"#
                return (Data(body.utf8), Batch3ADataStubTransport.response(request, status: 200))
            }
            if path == "/p1/users/u7" {
                if failP1User.withLock({ $0 }) {
                    return (Data("{}".utf8), Batch3ADataStubTransport.response(request, status: 500))
                }
                let nick = currentNickname.withLock { $0 }
                let body = """
                {
                    "id": 7, "username": "u7", "nickname": "\(nick)",
                    "avatar": {"large": "https://img/p1.jpg", "medium": "", "small": ""},
                    "sign": "P1Sign", "site": "https://me.example", "location": "Tokyo", "bio": "P1Bio",
                    "joinedAt": 1600000000,
                    "stats": {
                        "subject": {"2": {"2": 10, "3": 2}},
                        "mono": {"character": 5, "person": 3},
                        "blog": 4, "friend": 999, "group": 6,
                        "index": {"create": 999, "collect": 999}
                    }
                }
                """
                return (Data(body.utf8), Batch3ADataStubTransport.response(request, status: 200))
            }
            if path == "/p1/users/u7/indexes" {
                let body = #"{"data":[{"id":501,"title":"我的目录","total":8,"createdAt":1700000000,"private":false}],"total":1}"#
                return (Data(body.utf8), Batch3ADataStubTransport.response(request, status: 200))
            }
            if path == "/p1/users/u7/collections/indexes" {
                let body = #"{"data":[],"total":3}"#
                return (Data(body.utf8), Batch3ADataStubTransport.response(request, status: 200))
            }
            if path == "/p1/users/u7/friends" {
                let list = friendIds.withLock { $0 }.map { uid in
                    #"{"id":\#(uid),"username":"f\#(uid)","nickname":"Friend \#(uid)","avatar":{"large":"","medium":"","small":""}}"#
                }.joined(separator: ",")
                let body = #"{"data":[\#(list)],"total":\#(friendIds.withLock { $0.count })}"#
                return (Data(body.utf8), Batch3ADataStubTransport.response(request, status: 200))
            }
            if path == "/p1/users/target42" {
                let body = #"{"id":42,"username":"target42","nickname":"Target 42"}"#
                return (Data(body.utf8), Batch3ADataStubTransport.response(request, status: 200))
            }
            if path == "/p1/friends/target42" && method == "DELETE" {
                return (Data("{}".utf8), Batch3ADataStubTransport.response(request, status: 500))
            }
            if path == "/disconnect/42" {
                disconnectCalled.withLock { $0 = true }
                friendIds.withLock { $0.removeAll { $0 == 42 } }
                return (Data("ok".utf8), Batch3ADataStubTransport.response(request, status: 302))
            }
            if path == "/p1/blocklist/target42" && method == "PUT" {
                return (Data("{}".utf8), Batch3ADataStubTransport.response(request, status: 500))
            }
            if path == "/p1/blocklist" && method == "GET" {
                let list = blockIds.withLock { $0 }.map(String.init).joined(separator: ",")
                return (Data(#"{"blocklist":[\#(list)]}"#.utf8), Batch3ADataStubTransport.response(request, status: 200))
            }
            if path == "/settings/privacy" && method == "GET" {
                return (Data(Self.privacyAccountHTML.utf8), Batch3ADataStubTransport.response(request, status: 200))
            }
            if path == "/settings/privacy" && method == "POST" {
                webBlockCalled.withLock { $0 = true }
                blockIds.withLock { $0 = [42] }
                return (Data("ok".utf8), Batch3ADataStubTransport.response(request, status: 302))
            }
            if path == "/settings" && method == "GET" {
                return (Data(Self.settingsFormHTML.utf8), Batch3ADataStubTransport.response(request, status: 200))
            }
            if path == "/settings" && method == "POST" {
                let raw = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
                if raw.contains("name=\"nickname\"\r\n\r\nUpdatedNick") {
                    currentNickname.withLock { $0 = "UpdatedNick" }
                }
                return (Data("ok".utf8), Batch3ADataStubTransport.response(request, status: 302))
            }
            return (Data(), Batch3ADataStubTransport.response(request, status: 404))
        }

        let tokenStore = TokenStore(
            backend: InMemoryTokenStorageBackend(
                initial: StoredTokenSnapshot(
                    generation: 1,
                    accessToken: "tok7",
                    userId: 7,
                    username: "u7",
                    sealedWebCookie: "sealed:chii_auth=c7"
                )
            )
        )
        let client = APIClient(transport: transport, userAgent: "Chogumi/test")
        let userAPI = UserAPI(client: client)
        let webSessions = WebSessionRepository(
            tokenStore: tokenStore,
            cipher: Batch3APassthroughCipher(),
            api: WebSessionAPI(transport: transport)
        )
        let friendsRepo = FriendsRepository(
            backend: InMemorySocialListBackend(),
            userAPI: userAPI,
            tokenStore: tokenStore,
            clock: clock
        )
        let blockRepo = BlocklistRepository(
            backend: InMemorySocialListBackend(),
            userAPI: userAPI,
            tokenStore: tokenStore,
            webSessions: webSessions,
            clock: clock
        )
        let accountMe = AccountMe(userAPI: userAPI, tokenStore: tokenStore)
        let repo = UserRepository(
            userAPI: userAPI,
            tokenStore: tokenStore,
            database: db,
            clock: clock,
            webSessions: webSessions,
            friends: friendsRepo,
            blocked: blockRepo,
            accountMe: accountMe
        )

        // 1. getMe 合并 v0 + p1 + 真实目录数（1 / 3）与真实好友数（2），不采用 p1 999 滞后统计
        let meOutcome = try await settled(await repo.getMe(refresh: true))
        guard case .success(let me) = meOutcome else { return XCTFail("Expected success, got \(meOutcome)") }
        XCTAssertEqual(me.nickname, "OldNick")
        XCTAssertEqual(me.bio, "P1Bio")
        XCTAssertEqual(me.indexCreateCount, 1)
        XCTAssertEqual(me.indexCollectCount, 3)
        XCTAssertEqual(me.friendCount, 2)
        XCTAssertEqual(me.count(of: .anime, status: .done), 10)

        // 2. getUserIndexesPage 自动从本地 users 缓存回填缺失的 creator
        let indexesOutcome = try await repo.getUserIndexesPage(username: "u7")
        guard case .success(let indexesPage) = indexesOutcome else {
            return XCTFail("Expected indexes success, got \(indexesOutcome)")
        }
        XCTAssertEqual(indexesPage.items.first?.creator?.username, "u7")

        // 3. p1 增强失败时不阻断主页展示，回退 v0 基础资料
        failP1User.withLock { $0 = true }
        let fallbackMe = try await settled(await repo.getMe(refresh: true))
        guard case .success(let v0Only) = fallbackMe else { return XCTFail("Expected v0 fallback") }
        XCTAssertEqual(v0Only.nickname, "V0Nick")
        failP1User.withLock { $0 = false }

        // 4. removeFriend 5xx -> 网页 /disconnect/42 补偿 + 回读好友名单确认已移出
        let unfriendOutcome = try await repo.removeFriend(username: "target42")
        XCTAssertEqual(unfriendOutcome.valueOrNil != nil, true)
        XCTAssertTrue(disconnectCalled.withLock { $0 })

        // 5. addUserToBlocklist 5xx -> 网页绝交表单补偿 + 回读 /p1/blocklist 确认 + 写入本地绝交名单
        let blockOutcome = try await repo.addUserToBlocklist(username: "target42")
        XCTAssertEqual(blockOutcome.valueOrNil != nil, true)
        XCTAssertTrue(webBlockCalled.withLock { $0 })
        let blockedCheck = try await repo.isBlocked(userId: 42)
        XCTAssertEqual(blockedCheck, .success(true))

        // 6. editProfile -> 提交 /settings + 回读 p1 验证落地 + profileEditCount +1
        let canEdit = await repo.canEditProfile()
        XCTAssertTrue(canEdit)
        let editOutcome = try await repo.editProfile(.nickname("  UpdatedNick  "))
        guard case .success(let updatedUser) = editOutcome else {
            return XCTFail("Expected edit success, got \(editOutcome)")
        }
        XCTAssertEqual(updatedUser.nickname, "UpdatedNick")
        let editCount = await repo.profileEditCount()
        XCTAssertEqual(editCount, 1)

        // 7. editProfile 回读未变化 -> 返回 .privacySettingUnavailable 且不递增计数
        let unlanded = try await repo.editProfile(.nickname("IgnoredByServer"))
        XCTAssertEqual(unlanded, .failed(.rejected(.privacySettingUnavailable)))
        let editCountAfter = await repo.profileEditCount()
        XCTAssertEqual(editCountAfter, 1)
    }

    // MARK: - TimelineRepository & BlockedUsersFilter

    @MainActor
    func testTimelineRepositoryPaginationBlocklistFilterWebDeleteReactionsAndSessionSwitch() async throws {
        let timelinePages = Mutex<[Int64?: String]>([
            nil: """
            [
                {
                    "id": 100, "uid": 7, "cat": 5, "type": 0, "createdAt": 1700000100, "replies": 1, "batch": false,
                    "user": {"id": 7, "username": "u7", "nickname": "Me", "avatar": {"large": "", "medium": "", "small": ""}},
                    "memo": {"status": {"tsukkomi": "我的吐槽"}},
                    "reactions": [{"value": 140, "users": [{"id": 9, "username": "u9", "nickname": "U9"}]}]
                },
                {
                    "id": 99, "uid": 66, "cat": 3, "type": 0, "createdAt": 1700000090, "replies": 0, "batch": false,
                    "user": {"id": 66, "username": "u66", "nickname": "BlockedGuy", "avatar": {"large": "", "medium": "", "small": ""}},
                    "memo": {"subject": [{"subject": {"id": 10, "name": "Anime", "nameCN": "动画", "type": 2, "nsfw": false, "rating": {"score": 8.0, "total": 100}}, "comment": "好看", "rate": 8, "collectID": 555}]}
                }
            ]
            """,
            99: """
            [
                {
                    "id": 80, "uid": 88, "cat": 5, "type": 0, "createdAt": 1700000080, "replies": 0, "batch": false,
                    "user": {"id": 88, "username": "u88", "nickname": "Other", "avatar": {"large": "", "medium": "", "small": ""}},
                    "memo": {"status": {"tsukkomi": "第二页短页"}}
                }
            ]
            """,
            80: "[]",
        ])

        let collectReactionCalls = Mutex<[Int]>([])
        let statusReactionCalls = Mutex<[Int]>([])
        let webEraseCalled = Mutex(false)

        let transport = Batch3ADataStubTransport { request, _ in
            let path = request.url?.path ?? ""
            let method = request.httpMethod ?? "GET"

            if path == "/p1/timeline" && method == "GET" {
                let until = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?
                    .queryItems?.first(where: { $0.name == "until" })?.value.flatMap(Int64.init)
                let body = timelinePages.withLock { $0[until] ?? "[]" }
                return (Data(body.utf8), Batch3ADataStubTransport.response(request, status: 200))
            }
            if path == "/v0/users/66" {
                return (Data(#"{"id":66,"username":"u66","nickname":"BlockedGuy"}"#.utf8), Batch3ADataStubTransport.response(request, status: 200))
            }
            if path == "/p1/users/u66/timeline" {
                let body = """
                [{
                    "id": 98, "uid": 66, "cat": 5, "type": 0, "createdAt": 1700000090, "replies": 0, "batch": false,
                    "memo": {"status": {"tsukkomi": "个人主页动态"}}
                }]
                """
                return (Data(body.utf8), Batch3ADataStubTransport.response(request, status: 200))
            }
            if path == "/p1/timeline" && method == "POST" {
                return (Data("{}".utf8), Batch3ADataStubTransport.response(request, status: 403))
            }
            if path == "/p1/timeline/100/replies" && method == "POST" {
                return (Data(#"{"id":777}"#.utf8), Batch3ADataStubTransport.response(request, status: 200))
            }
            if path == "/p1/timeline/100/like" && method == "PUT" {
                statusReactionCalls.withLock { $0.append(100) }
                return (Data(), Batch3ADataStubTransport.response(request, status: 204))
            }
            if path == "/p1/subjects/-/collects/555/like" && method == "PUT" {
                collectReactionCalls.withLock { $0.append(555) }
                return (Data(), Batch3ADataStubTransport.response(request, status: 204))
            }
            if path == "/p1/timeline/100" && method == "DELETE" {
                return (Data("{}".utf8), Batch3ADataStubTransport.response(request, status: 500))
            }
            if path == "/settings/privacy" && method == "GET" {
                return (Data(Self.privacyAccountHTML.utf8), Batch3ADataStubTransport.response(request, status: 200))
            }
            if path == "/user/u7/timeline" && method == "GET" {
                let html = #"<a class="tml_del" href="/erase/tml/100?gh=abc">del</a>"#
                return (Data(html.utf8), Batch3ADataStubTransport.response(request, status: 200))
            }
            if path == "/erase/tml/100" && method == "POST" {
                webEraseCalled.withLock { $0 = true }
                return (Data(#"{"status":"ok"}"#.utf8), Batch3ADataStubTransport.response(request, status: 200))
            }
            return (Data(), Batch3ADataStubTransport.response(request, status: 404))
        }

        let tokenStore = TokenStore(
            backend: InMemoryTokenStorageBackend(
                initial: StoredTokenSnapshot(
                    generation: 1,
                    accessToken: "tok7",
                    userId: 7,
                    username: "u7",
                    sealedWebCookie: "sealed:chii_auth=c7"
                )
            )
        )
        let client = APIClient(transport: transport, userAgent: "Chogumi/test")
        let blockedFeed = ManualBlockedUsersFeed()
        blockedFeed.send(BlockedUsers(ids: [66]))

        let repo = TimelineRepository(
            timelineAPI: TimelineAPI(client: client),
            nextAPI: NextAPI(client: client),
            userAPI: UserAPI(client: client),
            tokenStore: tokenStore,
            webSessions: WebSessionRepository(
                tokenStore: tokenStore,
                cipher: Batch3APassthroughCipher(),
                api: WebSessionAPI(transport: transport)
            ),
            blockedUsers: blockedFeed
        )

        let allQuery = TimelineQuery(mode: .all)
        _ = await repo.refresh(allQuery)

        // 1. 全站时间线自动过滤绝交用户 66，且短页仍有 nextOffset
        let page0 = repo.currentState(for: allQuery)
        XCTAssertEqual(page0.items.map(\.id), [100])
        XCTAssertNotNil(page0.nextOffset)

        // 2. 续取短页直到空页终止
        await repo.loadMore(allQuery)
        XCTAssertEqual(repo.currentState(for: allQuery).items.map(\.id), [100, 80])
        XCTAssertNotNil(repo.currentState(for: allQuery).nextOffset)
        await repo.loadMore(allQuery)
        XCTAssertNil(repo.currentState(for: allQuery).nextOffset, "遇到空页才应停止分页")

        // 3. 动态取消绝交：已加载列表当场重新呈现被隐藏的 99 号动态，无需重拉网络
        blockedFeed.send(.none)
        try await Task.sleep(for: .milliseconds(25))
        XCTAssertEqual(repo.currentState(for: allQuery).items.map(\.id), [100, 99, 80])

        // 4. 个人时间线（.user）即使拉黑 66 也照常展示（主动查看对方主页不滤）
        blockedFeed.send(BlockedUsers(ids: [66]))
        try await Task.sleep(for: .milliseconds(25))
        let userQuery = TimelineQuery(mode: .user, username: "66")
        _ = await repo.refresh(userQuery)
        XCTAssertEqual(repo.currentState(for: userQuery).items.map(\.id), [98])
        XCTAssertEqual(repo.currentState(for: userQuery).items.first?.user?.username, "u66")

        // 5. 403 发表映射为 .postingNotAllowed；回复成功将列表对应条目回复数 +1
        let pubOutcome = try await repo.publish(text: "hello", turnstileToken: "cf")
        XCTAssertEqual(pubOutcome, .failed(.rejected(.postingNotAllowed)))

        let replyOutcome = try await repo.reply(id: 100, text: "顶", replyTo: 0, turnstileToken: "cf")
        XCTAssertEqual(replyOutcome, .success(777))
        XCTAssertEqual(repo.currentState(for: allQuery).items.first { $0.id == 100 }?.replies, 2)

        // 6. 贴贴按目标分流：100 走说说，99（取消拉黑后）走收藏短评 collectId=555
        blockedFeed.send(.none)
        try await Task.sleep(for: .milliseconds(25))
        _ = try await repo.react(id: 100, value: 140)
        _ = try await repo.react(id: 99, value: 140)
        XCTAssertEqual(statusReactionCalls.withLock { $0 }, [100])
        XCTAssertEqual(collectReactionCalls.withLock { $0 }, [555])

        // 7. 删除自己动态：API 500 -> 网页删除补偿并本地直接移除
        let deleteOutcome = try await repo.delete(id: 100)
        XCTAssertNotNil(deleteOutcome.valueOrNil)
        XCTAssertTrue(webEraseCalled.withLock { $0 })
        XCTAssertFalse(repo.currentState(for: allQuery).items.contains { $0.id == 100 })

        // 8. 换号清空旧会话内存 feed
        try await tokenStore.clear()
        try await Task.sleep(for: .milliseconds(30))
        XCTAssertTrue(repo.currentState(for: allQuery).items.isEmpty)
    }

    func testUserRepositoryResolvesDollarsUIDBeforeLoadingProfileAndChecksIdentity() async throws {
        let db = try CacheDatabase(location: .inMemory)
        let clock = Batch3AClock(200_000)
        let opened = Mutex<[String]>([])
        let transport = Batch3ADataStubTransport { request, followRedirects in
            let path = request.url?.path ?? ""
            opened.withLock { $0.append(path) }
            let body: String
            switch path {
            case "/user/7", "/user/8":
                XCTAssertFalse(followRedirects)
                XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
                return (Data(), Batch3ADataStubTransport.response(request, status: 302, headers: ["Location": "/user/u7"]))
            case "/user/11":
                return (Data(), Batch3ADataStubTransport.response(request))
            case "/v0/users/11", "/p1/users/11":
                body = #"{"id":11,"username":"11","nickname":"Eleven"}"#
            case "/v0/users/u7", "/p1/users/u7":
                body = #"{"id":7,"username":"u7","nickname":"Seven"}"#
            case "/p1/users/u7/indexes", "/p1/users/u7/collections/indexes", "/p1/users/u7/friends":
                body = #"{"data":[],"total":3}"#
            default:
                return (Data(), Batch3ADataStubTransport.response(request, status: 404))
            }
            return (Data(body.utf8), Batch3ADataStubTransport.response(request))
        }
        let tokenStore = TokenStore(
            backend: InMemoryTokenStorageBackend(
                initial: StoredTokenSnapshot(generation: 1, accessToken: "tok9", userId: 9, username: "u9")
            )
        )
        let client = APIClient(transport: transport, userAgent: "Chogumi/test")
        let userAPI = UserAPI(client: client)
        let webSessions = WebSessionRepository(
            tokenStore: tokenStore,
            cipher: Batch3APassthroughCipher(),
            api: WebSessionAPI(transport: transport)
        )
        let repo = UserRepository(
            userAPI: userAPI,
            tokenStore: tokenStore,
            database: db,
            clock: clock,
            webSessions: webSessions,
            friends: FriendsRepository(backend: InMemorySocialListBackend(), userAPI: userAPI, tokenStore: tokenStore, clock: clock),
            blocked: BlocklistRepository(backend: InMemorySocialListBackend(), userAPI: userAPI, tokenStore: tokenStore, webSessions: webSessions, clock: clock),
            accountMe: AccountMe(userAPI: userAPI, tokenStore: tokenStore)
        )

        let profile = try await settled(await repo.getUser(username: "7"))
        XCTAssertEqual(profile.valueOrNil?.username, "u7")
        XCTAssertEqual(profile.valueOrNil?.friendCount, 3)
        let paths = opened.withLock { $0 }
        XCTAssertTrue(paths.contains("/p1/users/u7"))
        XCTAssertTrue(paths.contains("/v0/users/u7"))
        let cached = try await settled(await repo.getUser(username: "7"))
        XCTAssertEqual(cached.valueOrNil?.username, "u7")
        XCTAssertEqual(opened.withLock { $0 }, paths)
        let numeric = try await settled(await repo.getUser(username: "11"))
        XCTAssertEqual(numeric.valueOrNil?.username, "11")
        let wrong = try await settled(await repo.getUser(username: "8"))
        XCTAssertEqual(wrong, .failed(.badResponse))
    }

    func testUserRepositoryWarmCachePreservesEnhancedFieldsAndNeverCachesIncompleteProfileAsFresh() async throws {
        let db = try CacheDatabase(location: .inMemory)
        let clock = Batch3AClock(200_000)
        let failP1User = Mutex(false)
        let p1Calls = Mutex(0)
        let v0Calls = Mutex(0)
        let privateIndexCount = Mutex(5)

        let transport = Batch3ADataStubTransport { request, _ in
            let path = request.url?.path ?? ""
            let isAuthed = request.value(forHTTPHeaderField: "Authorization") != nil

            if path == "/v0/me" || path == "/v0/users/u7" {
                v0Calls.withLock { $0 += 1 }
                let body = #"{"id":7,"username":"u7","nickname":"V0Nick","sign":"V0Sign","avatar":{"large":"https://img/v0.jpg","medium":"","small":""}}"#
                return (Data(body.utf8), Batch3ADataStubTransport.response(request, status: 200))
            }
            if path == "/p1/users/u7" {
                p1Calls.withLock { $0 += 1 }
                if failP1User.withLock({ $0 }) {
                    return (Data("{}".utf8), Batch3ADataStubTransport.response(request, status: 500))
                }
                let body = """
                {
                    "id": 7, "username": "u7", "nickname": "P1Nick",
                    "avatar": {"large": "https://img/p1.jpg", "medium": "", "small": ""},
                    "sign": "P1Sign", "site": "https://me.example", "location": "Tokyo", "bio": "P1Bio",
                    "joinedAt": 1600000000,
                    "stats": {
                        "subject": {"2": {"2": 10, "3": 2}},
                        "mono": {"character": 5, "person": 3},
                        "blog": 4, "friend": 999, "group": 6,
                        "index": {"create": 999, "collect": 999}
                    }
                }
                """
                return (Data(body.utf8), Batch3ADataStubTransport.response(request, status: 200))
            }
            if path == "/p1/users/u7/indexes" {
                let count = isAuthed ? privateIndexCount.withLock { $0 } : 2
                return (Data(#"{"data":[],"total":\#(count)}"#.utf8), Batch3ADataStubTransport.response(request, status: 200))
            }
            if path == "/p1/users/u7/collections/indexes" {
                return (Data(#"{"data":[],"total":3}"#.utf8), Batch3ADataStubTransport.response(request, status: 200))
            }
            if path == "/p1/users/u7/friends" {
                return (Data(#"{"data":[],"total":12}"#.utf8), Batch3ADataStubTransport.response(request, status: 200))
            }
            return (Data(), Batch3ADataStubTransport.response(request, status: 404))
        }

        let tokenStore = TokenStore(
            backend: InMemoryTokenStorageBackend(
                initial: StoredTokenSnapshot(generation: 1, accessToken: "tok7", userId: 7, username: "u7")
            )
        )
        let client = APIClient(transport: transport, userAgent: "Chogumi/test")
        let userAPI = UserAPI(client: client)
        let webSessions = WebSessionRepository(
            tokenStore: tokenStore,
            cipher: Batch3APassthroughCipher(),
            api: WebSessionAPI(transport: transport)
        )
        let repo = UserRepository(
            userAPI: userAPI,
            tokenStore: tokenStore,
            database: db,
            clock: clock,
            webSessions: webSessions,
            friends: FriendsRepository(backend: InMemorySocialListBackend(), userAPI: userAPI, tokenStore: tokenStore, clock: clock),
            blocked: BlocklistRepository(backend: InMemorySocialListBackend(), userAPI: userAPI, tokenStore: tokenStore, webSessions: webSessions, clock: clock),
            accountMe: AccountMe(userAPI: userAPI, tokenStore: tokenStore)
        )

        // 1. 首次冷读写入完整资料
        let coldOutcome = try await settled(await repo.getMe(refresh: false))
        guard case .success(let cold) = coldOutcome else { return XCTFail("Expected cold success, got \(coldOutcome)") }
        XCTAssertEqual(cold.bio, "P1Bio")
        XCTAssertEqual(cold.indexCreateCount, 5)
        XCTAssertEqual(cold.friendCount, 12)

        // 2. TTL 内（10 秒后）再次读取：命中新鲜缓存应完整保留 p1 资料与全部统计，且不额外请求网络
        clock.advance(by: 10_000)
        let p1BeforeWarm = p1Calls.withLock { $0 }
        let v0BeforeWarm = v0Calls.withLock { $0 }
        let warmOutcome = try await settled(await repo.getMe(refresh: false))
        guard case .success(let warm) = warmOutcome else { return XCTFail("Expected warm success, got \(warmOutcome)") }
        XCTAssertEqual(warm.site, "https://me.example")
        XCTAssertEqual(warm.location, "Tokyo")
        XCTAssertEqual(warm.bio, "P1Bio")
        XCTAssertEqual(warm.joinedAtMillis, 1_600_000_000_000)
        XCTAssertEqual(warm.count(of: .anime, status: .done), 10)
        XCTAssertEqual(warm.count(of: .anime, status: .doing), 2)
        XCTAssertEqual(warm.characterCount, 5)
        XCTAssertEqual(warm.personCount, 3)
        XCTAssertEqual(warm.blogCount, 4)
        XCTAssertEqual(warm.friendCount, 12)
        XCTAssertEqual(warm.groupCount, 6)
        XCTAssertEqual(warm.indexCreateCount, 5)
        XCTAssertEqual(warm.indexCollectCount, 3)
        XCTAssertEqual(p1Calls.withLock { $0 }, p1BeforeWarm, "完整新鲜缓存命中不应重复请求 p1")
        XCTAssertEqual(v0Calls.withLock { $0 }, v0BeforeWarm, "完整新鲜缓存命中不应重复请求 v0")

        // 3. p1 增强偶发失败时降级返回 v0，但绝不能把残缺缓存当作新鲜完整资料锁住 10 分钟
        failP1User.withLock { $0 = true }
        let degradedOutcome = try await settled(await repo.getMe(refresh: true))
        guard case .success(let degraded) = degradedOutcome else { return XCTFail("Expected degraded success") }
        XCTAssertEqual(degraded.nickname, "V0Nick")
        XCTAssertEqual(degraded.bio, "")

        failP1User.withLock { $0 = false }
        clock.advance(by: 1_000)
        let recoveredOutcome = try await settled(await repo.getMe(refresh: false))
        guard case .success(let recovered) = recoveredOutcome else { return XCTFail("Expected recovered success") }
        XCTAssertEqual(recovered.bio, "P1Bio", "残缺缓存不应短路后续完整资料读取")
        XCTAssertEqual(recovered.friendCount, 12)
        XCTAssertEqual(recovered.indexCreateCount, 5)

        // 4. 登出切到游客视角查看同一用户，不应复用登录态缓存里的私密目录数（5 -> 2）
        try await tokenStore.clear()
        let guestOutcome = try await settled(await repo.getUser(username: "u7", refresh: false))
        guard case .success(let guestView) = guestOutcome else { return XCTFail("Expected guest view success") }
        XCTAssertEqual(guestView.indexCreateCount, 2)
    }

    @MainActor
    func testTimelineRepositoryRecoversFromUserTimelineCursor500WithoutBlockingOlderPages() async throws {
        // 模拟 bangumi/server-private#1467：某几条含已删条目的动态一旦落入 SQL `id < until LIMIT limit` 窗口就恒回 500
        let allRows: [(id: Int64, poisoned: Bool)] = [
            (20_000_000, false),
            (19_546_194, false),
            (19_546_190, false),
            (19_540_000, true),  // 坏行（与上一条相隔 6,190 个全局 ID）
            (19_510_000, false),
            (19_509_000, false),
            (19_500_000, true),  // 末尾坏行（更早再无记录）
        ]
        let globalOutage = Mutex(false)
        let outageProbeCount = Mutex(0)

        let transport = Batch3ADataStubTransport { request, _ in
            let path = request.url?.path ?? ""
            if path == "/v0/users/itorr" {
                return (Data(#"{"id":77,"username":"itorr","nickname":"Itorr"}"#.utf8), Batch3ADataStubTransport.response(request, status: 200))
            }
            if path == "/p1/users/itorr/timeline" {
                if globalOutage.withLock({ $0 }) {
                    outageProbeCount.withLock { $0 += 1 }
                    return (Data(#"{"error":"Internal Server Error","statusCode":500}"#.utf8), Batch3ADataStubTransport.response(request, status: 500))
                }
                let items = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
                let limit = items.first(where: { $0.name == "limit" })?.value.flatMap(Int.init) ?? 20
                let until = items.first(where: { $0.name == "until" })?.value.flatMap(Int64.init)
                let slice: [(id: Int64, poisoned: Bool)]
                if let until {
                    slice = Array(allRows.filter { $0.id < until }.prefix(limit))
                } else {
                    // 首页假设只返回前 2 条（模拟一页 20 条在 19_546_194 截断）
                    slice = Array(allRows.prefix(min(limit, 2)))
                }
                if slice.contains(where: \.poisoned) {
                    return (Data(#"{"error":"Internal Server Error","statusCode":500}"#.utf8), Batch3ADataStubTransport.response(request, status: 500))
                }
                let jsonItems = slice.map { row in
                    """
                    {"id":\(row.id),"uid":77,"cat":5,"type":0,"createdAt":1700000000,"replies":0,"batch":false,"memo":{"status":{"tsukkomi":"row-\(row.id)"}}}
                    """
                }.joined(separator: ",")
                return (Data("[\(jsonItems)]".utf8), Batch3ADataStubTransport.response(request, status: 200))
            }
            return (Data(), Batch3ADataStubTransport.response(request, status: 404))
        }

        let tokenStore = TokenStore(backend: InMemoryTokenStorageBackend())
        let client = APIClient(transport: transport, userAgent: "Chogumi/test")
        let repo = TimelineRepository(
            timelineAPI: TimelineAPI(client: client),
            nextAPI: NextAPI(client: client),
            userAPI: UserAPI(client: client),
            tokenStore: tokenStore,
            webSessions: WebSessionRepository(
                tokenStore: tokenStore,
                cipher: Batch3APassthroughCipher(),
                api: WebSessionAPI(transport: transport)
            )
        )

        let query = TimelineQuery(mode: .user, username: "itorr")
        _ = await repo.refresh(query)
        XCTAssertEqual(repo.currentState(for: query).items.map(\.id), [20_000_000, 19_546_194])

        // 第 1 次 loadMore（cursor=19_546_194）：窗口内先有正常行 19_546_190 再遇坏行 19_540_000，应保住正常行不丢
        await repo.loadMore(query)
        let afterFirstMore = repo.currentState(for: query)
        XCTAssertNil(afterFirstMore.loadMoreError)
        XCTAssertEqual(afterFirstMore.items.map(\.id), [20_000_000, 19_546_194, 19_546_190])

        // 第 2 次 loadMore（cursor=19_546_190）：紧接着就是坏行 19_540_000，应跨过坏行继续取到更早的 19_510_000 与 19_509_000
        await repo.loadMore(query)
        let afterSecondMore = repo.currentState(for: query)
        XCTAssertNil(afterSecondMore.loadMoreError)
        XCTAssertEqual(afterSecondMore.items.map(\.id), [20_000_000, 19_546_194, 19_546_190, 19_510_000, 19_509_000])

        // 第 3 次 loadMore（cursor=19_509_000）：仅剩末尾坏行 19_500_000，跨过后无更早动态应平滑结束分页
        await repo.loadMore(query)
        let afterThirdMore = repo.currentState(for: query)
        XCTAssertNil(afterThirdMore.loadMoreError)
        XCTAssertNil(afterThirdMore.nextOffset)
        XCTAssertEqual(afterThirdMore.items.map(\.id), [20_000_000, 19_546_194, 19_546_190, 19_510_000, 19_509_000])

        // 全局 500 故障场景：重新拉首页成功后再触发全局 500，必须保留 500 失败而不是误判为到底，且探针次数受控
        let query2 = TimelineQuery(mode: .user, username: "itorr")
        _ = await repo.refresh(query2)
        globalOutage.withLock { $0 = true }
        await repo.loadMore(query2)
        let afterOutage = repo.currentState(for: query2)
        XCTAssertEqual(afterOutage.loadMoreError, .http(status: 500))
        XCTAssertNotNil(afterOutage.nextOffset, "全局 500 不得误判为已到底")
        XCTAssertLessThanOrEqual(outageProbeCount.withLock { $0 }, 3, "全局 500 探测应在确认端点不可用后立即收手")
    }

    func testBlocklistCurrentEmitsNoneBeforeInFlightRequestCompletesThenDeliversLateResult() async throws {
        final class Gate: Sendable {
            private let state = Mutex<(released: Bool, waiter: CheckedContinuation<Void, Never>?)>((false, nil))

            func wait() async {
                await withTaskCancellationHandler {
                    await withCheckedContinuation { continuation in
                        let shouldResume = state.withLock { s -> Bool in
                            if s.released || Task.isCancelled { return true }
                            s.waiter = continuation
                            return false
                        }
                        if shouldResume {
                            continuation.resume()
                        }
                    }
                } onCancel: {
                    let waiter = state.withLock { s -> CheckedContinuation<Void, Never>? in
                        let w = s.waiter
                        s.waiter = nil
                        return w
                    }
                    waiter?.resume()
                }
            }

            func release() {
                let waiter = state.withLock { s -> CheckedContinuation<Void, Never>? in
                    s.released = true
                    let w = s.waiter
                    s.waiter = nil
                    return w
                }
                waiter?.resume()
            }
        }

        let gate = Gate()
        let requestStarted = Gate()
        let requestFinished = Mutex(false)

        let transport = Batch3ADataStubTransport { request, _ in
            if request.url?.path == "/p1/blocklist" {
                requestStarted.release()
                await gate.wait()
                requestFinished.withLock { $0 = true }
                return (Data(#"{"blocklist":[301,302]}"#.utf8), Batch3ADataStubTransport.response(request, status: 200))
            }
            return (Data(), Batch3ADataStubTransport.response(request, status: 404))
        }

        let tokenStore = TokenStore(
            backend: InMemoryTokenStorageBackend(
                initial: StoredTokenSnapshot(generation: 1, accessToken: "tok7", userId: 7, username: "u7")
            )
        )
        let client = APIClient(transport: transport, userAgent: "Chogumi/test")
        let repo = BlocklistRepository(
            backend: InMemorySocialListBackend(),
            userAPI: UserAPI(client: client),
            tokenStore: tokenStore,
            webSessions: WebSessionRepository(
                tokenStore: tokenStore,
                cipher: Batch3APassthroughCipher(),
                api: WebSessionAPI(transport: transport)
            ),
            clock: Batch3AClock(10_000),
            firstWaitMillis: 15
        )

        let stream = repo.current()
        let firstEmission = Mutex<BlockedUsers?>(nil)
        let secondEmission = Mutex<BlockedUsers?>(nil)
        let firstArrived = Gate()
        let secondArrived = Gate()

        let consumer = Task {
            var count = 0
            for await value in stream {
                count += 1
                if count == 1 {
                    firstEmission.withLock { $0 = value }
                    firstArrived.release()
                } else if count == 2 {
                    secondEmission.withLock { $0 = value }
                    secondArrived.release()
                    break
                }
            }
        }
        defer {
            gate.release()
            consumer.cancel()
        }

        // 等 /p1/blocklist 真正发出并卡在 gate 上
        await requestStarted.wait()

        // 在 /p1/blocklist 仍未返回前，必须在 200ms 内先收到 .none
        let timedOut = await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                await firstArrived.wait()
                return false
            }
            group.addTask {
                try? await Task.sleep(for: .milliseconds(200))
                return true
            }
            let winner = await group.next() ?? true
            group.cancelAll()
            return winner
        }

        XCTAssertFalse(timedOut, "firstWaitMillis 超时后应立即发出 .none，不得阻塞等待后台 /p1/blocklist 返回")
        if timedOut { return }
        XCTAssertFalse(requestFinished.withLock { $0 }, "发出 .none 时后台 /p1/blocklist 仍应在途未结束")
        XCTAssertEqual(firstEmission.withLock { $0 }, BlockedUsers.none)

        // 放行仍在途的后台请求，随后应经 changes 补发真实绝交名单
        gate.release()
        await secondArrived.wait()
        XCTAssertEqual(secondEmission.withLock { $0 }, BlockedUsers(ids: [301, 302]))
    }

    func testProfileAndSocialWritesRejectCrossSessionSubmissionWithoutNetworkCall() async throws {
        let networkCalls = Mutex(0)
        let transport = Batch3ADataStubTransport { request, _ in
            networkCalls.withLock { $0 += 1 }
            return (Data(), Batch3ADataStubTransport.response(request, status: 500))
        }
        let db = try CacheDatabase(location: .inMemory)
        let clock = Batch3AClock(300_000)
        let tokenStore = TokenStore(
            backend: InMemoryTokenStorageBackend(
                initial: StoredTokenSnapshot(generation: 1, accessToken: "tok7", userId: 7, username: "u7")
            )
        )
        let oldSession = try await tokenStore.session()

        // 切换到另一个账号（模拟资料编辑弹窗打开期间发生换号）
        let pendingNew = try await tokenStore.beginSession(accessToken: "tok8")
        _ = try await tokenStore.completeSession(pendingNew, userId: 8, username: "u8")

        let client = APIClient(transport: transport, userAgent: "Chogumi/test")
        let userAPI = UserAPI(client: client)
        let webSessions = WebSessionRepository(
            tokenStore: tokenStore,
            cipher: Batch3APassthroughCipher(),
            api: WebSessionAPI(transport: transport)
        )
        let repo = UserRepository(
            userAPI: userAPI,
            tokenStore: tokenStore,
            database: db,
            clock: clock,
            webSessions: webSessions,
            friends: FriendsRepository(backend: InMemorySocialListBackend(), userAPI: userAPI, tokenStore: tokenStore, clock: clock),
            blocked: BlocklistRepository(backend: InMemorySocialListBackend(), userAPI: userAPI, tokenStore: tokenStore, webSessions: webSessions, clock: clock),
            accountMe: AccountMe(userAPI: userAPI, tokenStore: tokenStore)
        )

        let baselineOutcome = try await repo.getEditableProfile(expectedSession: oldSession)
        XCTAssertEqual(baselineOutcome, .failed(.sessionChanged))

        let editOutcome = try await repo.editProfile(.nickname("StaleNick"), expectedSession: oldSession)
        XCTAssertEqual(editOutcome, .failed(.sessionChanged))
        let followed = try await repo.addFriend(username: "target", expectedSession: oldSession)
        let unfollowed = try await repo.removeFriend(username: "target", expectedSession: oldSession)
        let blocked = try await repo.addUserToBlocklist(username: "target", expectedSession: oldSession)
        let unblocked = try await repo.removeUserFromBlocklist(username: "target", expectedSession: oldSession)
        for outcome in [followed, unfollowed, blocked, unblocked] {
            XCTAssertEqual(outcome.failureOrNil, .sessionChanged)
        }
        XCTAssertEqual(networkCalls.withLock { $0 }, 0, "旧会话请求必须在发出网络请求前拦截")
    }
}
