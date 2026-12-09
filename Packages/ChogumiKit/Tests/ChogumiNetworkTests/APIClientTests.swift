import ChogumiModel
import ChogumiNetwork
import Synchronization
import XCTest

private final class SpyTokenRefresher: TokenRefresher {
    private let rejectedTokens = Mutex<[String?]>([])
    private let result: Bool
    private let errorToThrow: (any Error)?

    init(result: Bool = true, errorToThrow: (any Error)? = nil) {
        self.result = result
        self.errorToThrow = errorToThrow
    }

    var calls: [String?] {
        rejectedTokens.withLock { $0 }
    }

    func refresh(rejectedAccessToken: String?) async throws -> Bool {
        rejectedTokens.withLock { $0.append(rejectedAccessToken) }
        if let errorToThrow {
            throw errorToThrow
        }
        return result
    }
}

final class APIClientTests: XCTestCase {
    func testExplicitSessionTokenPinningAcrossConcurrentRequests() async throws {
        let gate = Mutex<[CheckedContinuation<Void, Never>]>([])
        let transport = StubHTTPTransport { request, _, _ in
            await withCheckedContinuation { continuation in
                let waitersToResume: [CheckedContinuation<Void, Never>]? = gate.withLock { list in
                    list.append(continuation)
                    if list.count == 3 {
                        let all = list
                        list.removeAll()
                        return all
                    }
                    return nil
                }
                waitersToResume?.forEach { $0.resume() }
            }
            return (Data("{}".utf8), StubHTTPTransport.response(url: request.url!, status: 200))
        }
        let client = APIClient(transport: transport, userAgent: "Chogumi/1.0")
        let url = URL(string: "https://api.bgm.tv/v0/me")!

        async let first: Data = client.sendData(APIRequest(url: url, accessToken: "token-A"))
        async let second: Data = client.sendData(APIRequest(url: url, accessToken: "token-B"))
        async let anon: Data = client.sendData(APIRequest(url: url, accessToken: nil))

        _ = try await (first, second, anon)

        let authHeaders = Set(transport.recordedRequests.map {
            $0.urlRequest.value(forHTTPHeaderField: "Authorization") ?? "NONE"
        })
        XCTAssertEqual(authHeaders, ["Bearer token-A", "Bearer token-B", "NONE"])
    }

    func testReadOnlyRetryOnTimeoutAndConnectionLostOnly() async throws {
        let sleeps = Mutex<[UInt64]>([])
        let transport = StubHTTPTransport { request, _, index in
            if index == 0 {
                throw URLError(.timedOut)
            }
            if index == 1 {
                throw URLError(.networkConnectionLost)
            }
            return (Data(#"{"ok":true}"#.utf8), StubHTTPTransport.response(url: request.url!, status: 200))
        }
        let client = APIClient(
            transport: transport,
            userAgent: "Chogumi/1.0",
            sleepMillis: { ms in sleeps.withLock { $0.append(ms) } },
            jitterMillis: { 25 }
        )

        struct OK: Decodable, Sendable { let ok: Bool }
        let searchURL = URL(string: "https://api.bgm.tv/v0/search/subjects")!
        let decoded: OK = try await client.send(APIRequest(method: "POST", url: searchURL))

        XCTAssertTrue(decoded.ok)
        XCTAssertEqual(transport.recordedRequests.count, 3)
        XCTAssertEqual(sleeps.withLock { $0 }, [525, 1025])
    }

    func testOfflineHttp500AndWritePostDoNotRetry() async {
        // Offline does not retry even on GET
        let offlineTransport = StubHTTPTransport { _, _, _ in throw URLError(.notConnectedToInternet) }
        let offlineClient = APIClient(
            transport: offlineTransport,
            userAgent: "Chogumi/1.0",
            sleepMillis: { _ in },
            jitterMillis: { 0 }
        )
        do {
            _ = try await offlineClient.sendData(APIRequest(url: URL(string: "https://api.bgm.tv/v0/me")!))
            XCTFail("Expected offline error")
        } catch {}
        XCTAssertEqual(offlineTransport.recordedRequests.count, 1)

        // HTTP 500 does not retry
        let serverTransport = StubHTTPTransport { request, _, _ in
            (Data(), StubHTTPTransport.response(url: request.url!, status: 500))
        }
        let serverClient = APIClient(
            transport: serverTransport,
            userAgent: "Chogumi/1.0",
            sleepMillis: { _ in },
            jitterMillis: { 0 }
        )
        do {
            _ = try await serverClient.sendData(APIRequest(url: URL(string: "https://api.bgm.tv/v0/me")!))
            XCTFail("Expected 500 error")
        } catch {}
        XCTAssertEqual(serverTransport.recordedRequests.count, 1)

        // Non-search POST does not retry on timeout
        let writeTransport = StubHTTPTransport { _, _, _ in throw URLError(.timedOut) }
        let writeClient = APIClient(
            transport: writeTransport,
            userAgent: "Chogumi/1.0",
            sleepMillis: { _ in },
            jitterMillis: { 0 }
        )
        do {
            _ = try await writeClient.sendData(
                APIRequest(method: "POST", url: URL(string: "https://api.bgm.tv/v0/users/-/collections/1")!)
            )
            XCTFail("Expected write timeout")
        } catch {}
        XCTAssertEqual(writeTransport.recordedRequests.count, 1)
    }

    func testV0UnauthorizedTriggersRefresherButNextApiDoesNot() async {
        let refresher = SpyTokenRefresher(result: true)
        let transport = StubHTTPTransport { request, _, _ in
            (Data(), StubHTTPTransport.response(url: request.url!, status: 401))
        }
        let client = APIClient(transport: transport, userAgent: "Chogumi/1.0", tokenRefresher: refresher)

        do {
            _ = try await client.sendData(
                APIRequest(url: URL(string: "https://next.bgm.tv/p1/home")!, accessToken: "tok-1")
            )
            XCTFail("Expected 401")
        } catch {}
        XCTAssertTrue(refresher.calls.isEmpty, "p1 401 must never trigger OAuth refresh")

        do {
            _ = try await client.sendData(
                APIRequest(url: URL(string: "https://api.bgm.tv/v0/me")!, accessToken: "tok-1")
            )
            XCTFail("Expected 401")
        } catch {}
        XCTAssertEqual(refresher.calls, ["tok-1"])
    }

    func testAPIClientPropagatesRefreshEndpointClientFailureWithoutRetrying() async {
        let refresher = SpyTokenRefresher(
            result: false,
            errorToThrow: Failure.http(status: 400, oauth: .invalidClient)
        )
        let transport = StubHTTPTransport { request, _, _ in
            (Data(), StubHTTPTransport.response(url: request.url!, status: 401))
        }
        let client = APIClient(
            transport: transport,
            userAgent: "Chogumi/1.0",
            tokenRefresher: refresher,
            sleepMillis: { _ in },
            jitterMillis: { 0 }
        )

        do {
            _ = try await client.sendData(
                APIRequest(url: URL(string: "https://api.bgm.tv/v0/me")!, accessToken: "tok-1")
            )
            XCTFail("Expected propagated refresh failure")
        } catch let failure as Failure {
            XCTAssertEqual(failure, .http(status: 400, oauth: .invalidClient))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
        XCTAssertEqual(transport.recordedRequests.count, 1)
        XCTAssertEqual(refresher.calls, ["tok-1"])
    }

    func testAPIClientMarksExplicitTimeoutsWithoutInjectingHeaders() async throws {
        let transport = StubHTTPTransport { request, _, _ in
            (Data(#"{"items":[]}"#.utf8), StubHTTPTransport.response(url: request.url!, status: 200))
        }
        let client = APIClient(transport: transport, userAgent: "Chogumi/1.0")
        let bangumiDataAPI = BangumiDataAPI(client: client)

        _ = try await client.sendData(APIRequest(url: URL(string: "https://api.bgm.tv/v0/me")!))
        _ = try await bangumiDataAPI.getData()
        _ = try await client.sendData(
            APIRequest(url: URL(string: "https://api.bgm.tv/v0/me")!, timeoutInterval: 8)
        )

        let recorded = transport.recordedRequests
        XCTAssertEqual(recorded.count, 3)

        // 默认请求不标记显式超时，由传输通道默认超时接管。
        XCTAssertEqual(recorded[0].urlRequest.timeoutInterval, URLRequest.defaultTimeoutInterval)
        XCTAssertNil(recorded[0].urlRequest.explicitTimeoutInterval)

        // BangumiDataAPI 显式指定 60 秒：保留数值与显式标记，且不向 HTTP 报文头注入额外字段。
        XCTAssertEqual(recorded[1].urlRequest.timeoutInterval, NetworkConstants.bangumiDataTimeoutSeconds)
        XCTAssertEqual(recorded[1].urlRequest.explicitTimeoutInterval, NetworkConstants.bangumiDataTimeoutSeconds)
        XCTAssertEqual(
            Set(recorded[1].urlRequest.allHTTPHeaderFields?.keys ?? Dictionary<String, String>().keys),
            ["User-Agent"]
        )

        // 短超时显式请求保留 8 秒。
        XCTAssertEqual(recorded[2].urlRequest.timeoutInterval, 8)
        XCTAssertEqual(recorded[2].urlRequest.explicitTimeoutInterval, 8)

        // 验证直接改写与非法值边界。
        var mutated = recorded[1].urlRequest
        mutated.timeoutInterval = 25
        XCTAssertEqual(mutated.explicitTimeoutInterval, 25)

        var resetToDefault = URLRequest(url: URL(string: "https://api.bgm.tv/v0/me")!)
        resetToDefault.setExplicitTimeoutInterval(45)
        resetToDefault.timeoutInterval = URLRequest.defaultTimeoutInterval
        XCTAssertNil(resetToDefault.explicitTimeoutInterval)

        var invalid = URLRequest(url: URL(string: "https://api.bgm.tv/v0/me")!)
        invalid.setExplicitTimeoutInterval(0)
        invalid.setExplicitTimeoutInterval(-3)
        invalid.setExplicitTimeoutInterval(.nan)
        invalid.setExplicitTimeoutInterval(.infinity)
        XCTAssertNil(invalid.explicitTimeoutInterval)
    }
}
