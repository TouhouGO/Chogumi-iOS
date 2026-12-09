import ChogumiModel
import ChogumiNetwork
@testable import ChogumiNetRoute
import Foundation
import Network
import Synchronization
import XCTest

private final class StubSingleHopExecutor: SingleHopHTTPExecutor {
    typealias Handler = @Sendable (URLRequest, TimeInterval?) async throws -> (Data, HTTPURLResponse)

    private struct State {
        var requests: [URLRequest] = []
        var invalidatedCount: Int = 0
        var rejectAfterInvalidation: Bool
        var handler: Handler
    }

    private let state: Mutex<State>

    init(rejectAfterInvalidation: Bool = false, handler: @escaping Handler) {
        self.state = Mutex(State(rejectAfterInvalidation: rejectAfterInvalidation, handler: handler))
    }

    var recordedRequests: [URLRequest] {
        state.withLock { $0.requests }
    }

    var invalidatedCount: Int {
        state.withLock { $0.invalidatedCount }
    }

    func executeSingleHop(_ request: URLRequest, timeoutSeconds: TimeInterval?) async throws -> (Data, HTTPURLResponse) {
        let (handler, alreadyInvalidated) = state.withLock { current -> (Handler, Bool) in
            let invalidated = current.rejectAfterInvalidation && current.invalidatedCount > 0
            if !invalidated {
                current.requests.append(request)
            }
            return (current.handler, invalidated)
        }
        if alreadyInvalidated {
            throw URLError(.cancelled, userInfo: [
                NSLocalizedDescriptionKey: "URLSession already invalidated",
            ])
        }
        return try await handler(request, timeoutSeconds)
    }

    func finishTasksAndInvalidate() {
        state.withLock { $0.invalidatedCount += 1 }
    }
}

private final class StubDirectECHEngine: DirectECHEngine {
    typealias RoundTripHandler = @Sendable (URLRequest, TimeInterval) async throws -> (Data, HTTPURLResponse)

    struct State {
        var startCount = 0
        var stopCount = 0
        var resetNetworkCount = 0
        var requests: [URLRequest] = []
        var lastTimeout: TimeInterval?
        var handler: RoundTripHandler
    }

    let state: Mutex<State>

    init(handler: @escaping RoundTripHandler) {
        self.state = Mutex(State(handler: handler))
    }

    func start(initialECHBase64: String?, onECHConfig: @escaping @Sendable (String) -> Void) throws {
        state.withLock { $0.startCount += 1 }
    }

    func roundTrip(_ request: URLRequest, timeoutSeconds: TimeInterval) async throws -> (Data, HTTPURLResponse) {
        let handler = state.withLock { current -> RoundTripHandler in
            current.requests.append(request)
            current.lastTimeout = timeoutSeconds
            return current.handler
        }
        return try await handler(request, timeoutSeconds)
    }

    func resetNetwork() {
        state.withLock { $0.resetNetworkCount += 1 }
    }

    func stop() {
        state.withLock { $0.stopCount += 1 }
    }
}

private final class ManualPathObserver: NetworkPathObserving {
    private let callback = Mutex<(@Sendable () -> Void)?>(nil)
    private let cancelled = Mutex<Bool>(false)

    var isCancelled: Bool {
        cancelled.withLock { $0 }
    }

    func start(onPathChange: @escaping @Sendable () -> Void) {
        callback.withLock { $0 = onPathChange }
    }

    func cancel() {
        cancelled.withLock { $0 = true }
        callback.withLock { $0 = nil }
    }

    func triggerPathChange() {
        let handler = callback.withLock { $0 }
        handler?()
    }
}

private final class AsyncGate: Sendable {
    private struct State {
        var arrived: CheckedContinuation<Void, Never>?
        var release: CheckedContinuation<Void, Never>?
        var didArrive = false
        var didRelease = false
    }

    private let state = Mutex<State>(State())

    func enterAndWait() async {
        let arrivedToResume = state.withLock { current -> CheckedContinuation<Void, Never>? in
            current.didArrive = true
            let cont = current.arrived
            current.arrived = nil
            return cont
        }
        arrivedToResume?.resume()

        await withCheckedContinuation { continuation in
            let alreadyReleased = state.withLock { current -> Bool in
                if current.didRelease { return true }
                current.release = continuation
                return false
            }
            if alreadyReleased {
                continuation.resume()
            }
        }
    }

    func waitUntilEntered() async {
        await withCheckedContinuation { continuation in
            let alreadyEntered = state.withLock { current -> Bool in
                if current.didArrive { return true }
                current.arrived = continuation
                return false
            }
            if alreadyEntered {
                continuation.resume()
            }
        }
    }

    func release() {
        let continuation = state.withLock { current -> CheckedContinuation<Void, Never>? in
            current.didRelease = true
            let cont = current.release
            current.release = nil
            return cont
        }
        continuation?.resume()
    }
}

private final class TimeoutRecordingURLProtocol: URLProtocol {
    typealias Recorder = @Sendable (URLRequest) -> (HTTPURLResponse, Data)

    private static let recorders = Mutex<[String: Recorder]>([:])

    static func register(id: String, recorder: @escaping Recorder) {
        recorders.withLock { $0[id] = recorder }
    }

    static func unregister(id: String) {
        _ = recorders.withLock { $0.removeValue(forKey: id) }
    }

    override class func canInit(with request: URLRequest) -> Bool {
        request.value(forHTTPHeaderField: "X-NetRoute-Timeout-Test-ID") != nil
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let id = request.value(forHTTPHeaderField: "X-NetRoute-Timeout-Test-ID"),
              let recorder = Self.recorders.withLock({ $0[id] }) else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        let (response, data) = recorder(request)
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

final class DirectECHCodecAndRoutingTransportTests: XCTestCase {
    private static func makeHTTPResponse(
        url: URL,
        statusCode: Int,
        headers: [String: String] = [:]
    ) -> HTTPURLResponse {
        HTTPURLResponse(
            url: url,
            statusCode: statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: headers
        )!
    }

    func testDirectECHBridgeCodecEncodesHeadersAndPreservesMultiSetCookieHeaders() throws {
        XCTAssertEqual(try DirectECHBridgeCodec.encodeRequestHeaders(nil), "[]")

        let encoded = try DirectECHBridgeCodec.encodeRequestHeaders([
            "User-Agent": "Chogumi",
            "Accept": "application/json",
        ])
        XCTAssertEqual(encoded, #"[["Accept","application\/json"],["User-Agent","Chogumi"]]"#)

        let responseHeadersJSON = #"""
        [
          ["Set-Cookie", "chii_sid=abc123; Expires=Wed, 21 Oct 2026 07:28:00 GMT; Path=/; Domain=.bgm.tv"],
          ["Set-Cookie", "chii_auth=xyz789; Path=/; Domain=.bgm.tv; Secure; HttpOnly"],
          ["Vary", "Accept-Encoding"],
          ["Vary", "Origin"],
          ["Location", "https://bgm.tv/first"],
          ["Location", "https://bgm.tv/second"]
        ]
        """#

        let url = URL(string: "https://bgm.tv/login")!
        let httpResponse = try DirectECHBridgeCodec.buildHTTPURLResponse(
            url: url,
            statusCode: 302,
            headersJSON: responseHeadersJSON
        )

        XCTAssertEqual(httpResponse.value(forHTTPHeaderField: "Location"), "https://bgm.tv/first")
        XCTAssertEqual(httpResponse.value(forHTTPHeaderField: "Vary"), "Accept-Encoding, Origin")

        // 验证多条含逗号日期的 Set-Cookie 能被 Foundation HTTPCookie 完整解析（对齐 WebLoginAPI）。
        var fields: [String: String] = [:]
        for (k, v) in httpResponse.allHeaderFields {
            if let key = k as? String, let val = v as? String {
                fields[key] = val
            }
        }
        let cookies = HTTPCookie.cookies(withResponseHeaderFields: fields, for: url)
        let byName = Dictionary(uniqueKeysWithValues: cookies.map { ($0.name, $0.value) })
        XCTAssertEqual(byName["chii_sid"], "abc123")
        XCTAssertEqual(byName["chii_auth"], "xyz789")
    }

    func testDirectECHBridgeCodecMapsAllErrorCodesToExpectedFailureSemantics() throws {
        let url = URL(string: "https://api.bgm.tv/v0/me")!

        let invalidArg = DirectECHBridgeCodec.mapError(code: DirectECHBridgeCodec.invalidArgCode, message: "bad", url: url)
        XCTAssertEqual(invalidArg as? DirectECHError, .invalidArgument("bad"))

        let hostNotAllowed = DirectECHBridgeCodec.mapError(code: DirectECHBridgeCodec.hostNotAllowedCode, message: "denied", url: url)
        XCTAssertEqual(hostNotAllowed as? DirectECHError, .hostNotAllowed("denied"))

        let cancelled = DirectECHBridgeCodec.mapError(code: DirectECHBridgeCodec.cancelledCode, message: nil, url: url)
        XCTAssertTrue(cancelled is CancellationError)

        let timeout = DirectECHBridgeCodec.mapError(code: DirectECHBridgeCodec.timeoutCode, message: "timeout", url: url)
        XCTAssertEqual((timeout as? URLError)?.code, .timedOut)
        XCTAssertEqual(try FailureMapper.toFailure(timeout), .timeout)

        let echFailed = DirectECHBridgeCodec.mapError(code: DirectECHBridgeCodec.echFailedCode, message: "ech", url: url)
        XCTAssertEqual((echFailed as? URLError)?.code, .secureConnectionFailed)
        XCTAssertEqual(try FailureMapper.toFailure(echFailed), .interrupted)

        let networkErr = DirectECHBridgeCodec.mapError(code: DirectECHBridgeCodec.networkErrorCode, message: "reset", url: url)
        XCTAssertEqual((networkErr as? URLError)?.code, .networkConnectionLost)
        XCTAssertEqual(try FailureMapper.toFailure(networkErr), .interrupted)

        let stopped = DirectECHBridgeCodec.mapError(code: DirectECHBridgeCodec.stoppedCode, message: "stopped", url: url)
        XCTAssertEqual((stopped as? URLError)?.code, .cannotConnectToHost)
        XCTAssertEqual(try FailureMapper.toFailure(stopped), .offline)
    }

    func testDirectECHEligibilityRestrictsToHTTPSBgmHosts() {
        XCTAssertTrue(RoutingHTTPTransport.isDirectECHEligible(URL(string: "https://bgm.tv/")!))
        XCTAssertTrue(RoutingHTTPTransport.isDirectECHEligible(URL(string: "https://api.bgm.tv/v0/subjects/1")!))
        XCTAssertTrue(RoutingHTTPTransport.isDirectECHEligible(URL(string: "https://lain.bgm.tv/pic/cover/l/a.jpg")!))
        XCTAssertTrue(RoutingHTTPTransport.isDirectECHEligible(URL(string: "https://NEXT.BGM.TV/p1/home")!))

        XCTAssertFalse(RoutingHTTPTransport.isDirectECHEligible(URL(string: "http://bgm.tv/")!))
        XCTAssertFalse(RoutingHTTPTransport.isDirectECHEligible(URL(string: "https://evilbgm.tv/")!))
        XCTAssertFalse(RoutingHTTPTransport.isDirectECHEligible(URL(string: "https://raw.githubusercontent.com/a/b")!))
    }

    func testPerRequestRouteCaptureIsolatesInFlightRequestAndInvalidatesOldProxySession() async throws {
        let gate = AsyncGate()
        let systemExecutor = StubSingleHopExecutor { request, _ in
            (Data("system".utf8), Self.makeHTTPResponse(url: request.url!, statusCode: 200))
        }
        let proxyExecutor = StubSingleHopExecutor { request, _ in
            await gate.enterAndWait()
            return (Data("proxy".utf8), Self.makeHTTPResponse(url: request.url!, statusCode: 200))
        }

        let transport = RoutingHTTPTransport(
            pathObserver: nil,
            executorFactory: { proxyConfig, _, _ in
                proxyConfig == nil ? systemExecutor : proxyExecutor
            }
        )

        let proxy = ProxyConfig(kind: .socks5, host: "127.0.0.1", port: 1080)
        let proxyConfig = try XCTUnwrap(ProxyConfigurationBuilder.makeConfiguration(for: proxy))
        transport.applyStrategy(.proxy(config: proxy, configuration: proxyConfig))

        let inFlightTask = Task {
            try await transport.perform(URLRequest(url: URL(string: "https://bgm.tv/in-flight")!), followRedirects: false)
        }

        await gate.waitUntilEntered()

        // 路由在请求在途时切换回系统网络：旧代理会话延后至在途请求收尾后再 finishTasksAndInvalidate，新请求立即走系统网络。
        transport.applyStrategy(.system)
        XCTAssertEqual(proxyExecutor.invalidatedCount, 0)

        // 新请求立即走系统网络。
        let (newData, _) = try await transport.perform(
            URLRequest(url: URL(string: "https://bgm.tv/after-switch")!),
            followRedirects: false
        )
        XCTAssertEqual(String(data: newData, encoding: .utf8), "system")

        gate.release()
        let (oldData, _) = try await inFlightTask.value
        XCTAssertEqual(String(data: oldData, encoding: .utf8), "proxy")
        XCTAssertEqual(proxyExecutor.invalidatedCount, 1)
    }

    func testRetiredProxySessionStaysUsableUntilInFlightRedirectChainFinishes() async throws {
        let hop1Gate = AsyncGate()
        let errorGate = AsyncGate()

        let systemExecutor = StubSingleHopExecutor { request, _ in
            (Data("system".utf8), Self.makeHTTPResponse(url: request.url!, statusCode: 200))
        }

        let redirectProxyExecutor = StubSingleHopExecutor(rejectAfterInvalidation: true) { request, _ in
            guard let url = request.url else { throw Failure.badResponse }
            switch url.absoluteString {
            case "https://bgm.tv/redirect-hop1":
                await hop1Gate.enterAndWait()
                return (
                    Data(),
                    Self.makeHTTPResponse(
                        url: url,
                        statusCode: 302,
                        headers: ["Location": "https://bgm.tv/redirect-hop2"]
                    )
                )
            case "https://bgm.tv/redirect-hop2":
                return (Data("proxy-hop2".utf8), Self.makeHTTPResponse(url: url, statusCode: 200))
            default:
                throw Failure.badResponse
            }
        }

        let idleProxyExecutor = StubSingleHopExecutor(rejectAfterInvalidation: true) { request, _ in
            (Data("idle-proxy".utf8), Self.makeHTTPResponse(url: request.url!, statusCode: 200))
        }

        let failingProxyExecutor = StubSingleHopExecutor(rejectAfterInvalidation: true) { _, _ in
            await errorGate.enterAndWait()
            throw URLError(.timedOut)
        }

        let proxyQueue = Mutex<[StubSingleHopExecutor]>([
            redirectProxyExecutor,
            idleProxyExecutor,
            failingProxyExecutor,
        ])
        let transport = RoutingHTTPTransport(
            pathObserver: nil,
            executorFactory: { proxyConfig, _, _ in
                if proxyConfig == nil {
                    return systemExecutor
                }
                return proxyQueue.withLock { $0.removeFirst() }
            }
        )

        let proxy = ProxyConfig(kind: .socks5, host: "127.0.0.1", port: 1080)
        let proxyConfig = try XCTUnwrap(ProxyConfigurationBuilder.makeConfiguration(for: proxy))
        transport.applyStrategy(.proxy(config: proxy, configuration: proxyConfig))

        let inFlightRedirectTask = Task {
            try await transport.perform(
                URLRequest(url: URL(string: "https://bgm.tv/redirect-hop1")!),
                followRedirects: true
            )
        }

        await hop1Gate.waitUntilEntered()

        // 在第 1 跳未返回前切回系统网络：旧代理会话不得立即失效，避免阻断后续 302 跳转。
        transport.applyStrategy(.system)
        XCTAssertEqual(redirectProxyExecutor.invalidatedCount, 0)

        let (systemData, _) = try await transport.perform(
            URLRequest(url: URL(string: "https://bgm.tv/new-system-request")!),
            followRedirects: false
        )
        XCTAssertEqual(String(data: systemData, encoding: .utf8), "system")

        hop1Gate.release()
        let (finalData, finalResponse) = try await inFlightRedirectTask.value
        XCTAssertEqual(finalResponse.statusCode, 200)
        XCTAssertEqual(String(data: finalData, encoding: .utf8), "proxy-hop2")
        XCTAssertEqual(
            redirectProxyExecutor.recordedRequests.map { $0.url?.absoluteString },
            ["https://bgm.tv/redirect-hop1", "https://bgm.tv/redirect-hop2"]
        )
        XCTAssertEqual(redirectProxyExecutor.invalidatedCount, 1)

        // 无在途请求的代理会话被替换时立即失效回收。
        transport.applyStrategy(.proxy(config: proxy, configuration: proxyConfig))
        XCTAssertEqual(idleProxyExecutor.invalidatedCount, 0)
        transport.applyStrategy(.system)
        XCTAssertEqual(idleProxyExecutor.invalidatedCount, 1)

        // 在途代理请求异常结束时同样准确释放租约并回收已退场会话。
        transport.applyStrategy(.proxy(config: proxy, configuration: proxyConfig))
        let failingTask = Task {
            try await transport.perform(
                URLRequest(url: URL(string: "https://bgm.tv/failing-hop")!),
                followRedirects: true
            )
        }
        await errorGate.waitUntilEntered()
        transport.applyStrategy(.system)
        XCTAssertEqual(failingProxyExecutor.invalidatedCount, 0)
        errorGate.release()
        do {
            _ = try await failingTask.value
            XCTFail("Expected URLError.timedOut")
        } catch let error as URLError {
            XCTAssertEqual(error.code, .timedOut)
        }
        XCTAssertEqual(failingProxyExecutor.invalidatedCount, 1)
    }

    func testHopByHopRedirectHandlesMethodRewriteCrossOriginCredentialStripAndExternalToBgmDirectCapture() async throws {
        let systemExecutor = StubSingleHopExecutor { request, _ in
            guard let url = request.url else { throw Failure.badResponse }
            if url.host == "external.example.com" {
                return (
                    Data(),
                    Self.makeHTTPResponse(
                        url: url,
                        statusCode: 302,
                        headers: ["Location": "https://lain.bgm.tv/pic/cover/l/test.jpg"]
                    )
                )
            }
            return (Data("system".utf8), Self.makeHTTPResponse(url: url, statusCode: 200))
        }

        let directEngine = StubDirectECHEngine { request, _ in
            guard let url = request.url else { throw Failure.badResponse }
            switch url.absoluteString {
            case "https://api.bgm.tv/post-302":
                return (
                    Data(),
                    Self.makeHTTPResponse(
                        url: url,
                        statusCode: 302,
                        headers: ["Location": "/same-origin-target"]
                    )
                )
            case "https://api.bgm.tv/same-origin-target":
                return (
                    Data(),
                    Self.makeHTTPResponse(
                        url: url,
                        statusCode: 303,
                        headers: ["Location": "https://lain.bgm.tv/cross-origin-final"]
                    )
                )
            case "https://api.bgm.tv/post-307":
                return (
                    Data(),
                    Self.makeHTTPResponse(
                        url: url,
                        statusCode: 307,
                        headers: ["Location": "https://api.bgm.tv/post-307-target"]
                    )
                )
            default:
                return (Data("direct-ok".utf8), Self.makeHTTPResponse(url: url, statusCode: 200))
            }
        }

        let transport = RoutingHTTPTransport(
            pathObserver: nil,
            executorFactory: { _, _, _ in systemExecutor }
        )
        transport.applyStrategy(.direct(engine: directEngine))

        // 1. 外部站 -> lain.bgm.tv 跳转：第 1 跳走系统，第 2 跳自动捕获走直连 ECH，且跨源剥离 Authorization 与 Cookie。
        var extReq = URLRequest(url: URL(string: "https://external.example.com/img")!)
        extReq.setValue("Bearer secret-token", forHTTPHeaderField: "Authorization")
        extReq.setValue("chii_auth=secret", forHTTPHeaderField: "Cookie")
        let (extData, extResp) = try await transport.perform(extReq, followRedirects: true)
        XCTAssertEqual(extResp.statusCode, 200)
        XCTAssertEqual(String(data: extData, encoding: .utf8), "direct-ok")
        XCTAssertEqual(systemExecutor.recordedRequests.count, 1)
        let capturedBgmHop = try XCTUnwrap(directEngine.state.withLock { $0.requests.last })
        XCTAssertEqual(capturedBgmHop.url?.absoluteString, "https://lain.bgm.tv/pic/cover/l/test.jpg")
        XCTAssertNil(capturedBgmHop.value(forHTTPHeaderField: "Authorization"))
        XCTAssertNil(capturedBgmHop.value(forHTTPHeaderField: "Cookie"))

        // 2. POST 302 相对路径同源转 GET（保留凭据、清 Body），再 303 跨子域跳 lain.bgm.tv（剥离凭据）。
        directEngine.state.withLock { $0.requests.removeAll() }
        var postReq = URLRequest(url: URL(string: "https://api.bgm.tv/post-302")!)
        postReq.httpMethod = "POST"
        postReq.httpBody = Data("payload".utf8)
        postReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
        postReq.setValue("Bearer api-token", forHTTPHeaderField: "Authorization")
        postReq.setValue("sid=1", forHTTPHeaderField: "Cookie")
        let (_, chainResp) = try await transport.perform(postReq, followRedirects: true)
        XCTAssertEqual(chainResp.statusCode, 200)

        let hops = directEngine.state.withLock { $0.requests }
        XCTAssertEqual(hops.count, 3)
        XCTAssertEqual(hops[1].url?.absoluteString, "https://api.bgm.tv/same-origin-target")
        XCTAssertEqual(hops[1].httpMethod, "GET")
        XCTAssertNil(hops[1].httpBody)
        XCTAssertNil(hops[1].value(forHTTPHeaderField: "Content-Type"))
        XCTAssertEqual(hops[1].value(forHTTPHeaderField: "Authorization"), "Bearer api-token")
        XCTAssertEqual(hops[1].value(forHTTPHeaderField: "Cookie"), "sid=1")

        XCTAssertEqual(hops[2].url?.absoluteString, "https://lain.bgm.tv/cross-origin-final")
        XCTAssertNil(hops[2].value(forHTTPHeaderField: "Authorization"))
        XCTAssertNil(hops[2].value(forHTTPHeaderField: "Cookie"))

        // 3. 307 保留 POST 方法与请求体。
        directEngine.state.withLock { $0.requests.removeAll() }
        var post307 = URLRequest(url: URL(string: "https://api.bgm.tv/post-307")!)
        post307.httpMethod = "POST"
        post307.httpBody = Data("keep-me".utf8)
        _ = try await transport.perform(post307, followRedirects: true)
        let hops307 = directEngine.state.withLock { $0.requests }
        XCTAssertEqual(hops307.count, 2)
        XCTAssertEqual(hops307[1].httpMethod, "POST")
        XCTAssertEqual(hops307[1].httpBody, Data("keep-me".utf8))

        // 4. followRedirects == false 返回原始 302。
        let (_, noFollowResp) = try await transport.perform(postReq, followRedirects: false)
        XCTAssertEqual(noFollowResp.statusCode, 302)
        XCTAssertEqual(noFollowResp.value(forHTTPHeaderField: "Location"), "/same-origin-target")
    }

    func testRedirectLoopExceedingTenHopsThrowsTooManyRedirects() async {
        let loopExecutor = StubSingleHopExecutor { request, _ in
            (
                Data(),
                Self.makeHTTPResponse(
                    url: request.url!,
                    statusCode: 302,
                    headers: ["Location": "https://bgm.tv/loop"]
                )
            )
        }
        let transport = RoutingHTTPTransport(
            pathObserver: nil,
            executorFactory: { _, _, _ in loopExecutor }
        )

        do {
            _ = try await transport.perform(URLRequest(url: URL(string: "https://bgm.tv/loop")!), followRedirects: true)
            XCTFail("Expected httpTooManyRedirects")
        } catch let error as URLError {
            XCTAssertEqual(error.code, .httpTooManyRedirects)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testNetworkPathChangeResetsDirectEngineOnlyWhenDirectActive() {
        let pathObserver = ManualPathObserver()
        let directEngine = StubDirectECHEngine { request, _ in
            (Data(), Self.makeHTTPResponse(url: request.url!, statusCode: 200))
        }
        let systemExecutor = StubSingleHopExecutor { request, _ in
            (Data(), Self.makeHTTPResponse(url: request.url!, statusCode: 200))
        }

        let transport = RoutingHTTPTransport(
            pathObserver: pathObserver,
            executorFactory: { _, _, _ in systemExecutor }
        )

        pathObserver.triggerPathChange()
        XCTAssertEqual(directEngine.state.withLock { $0.resetNetworkCount }, 0)

        transport.applyStrategy(.direct(engine: directEngine))
        pathObserver.triggerPathChange()
        XCTAssertEqual(directEngine.state.withLock { $0.resetNetworkCount }, 1)

        transport.applyStrategy(.system)
        pathObserver.triggerPathChange()
        XCTAssertEqual(directEngine.state.withLock { $0.resetNetworkCount }, 1)

        transport.stopMonitoring()
        XCTAssertTrue(pathObserver.isCancelled)
    }

    func testFailClosedDirectUnavailableAndCustomFactoryTimeout() async throws {
        let systemExecutor = StubSingleHopExecutor { request, _ in
            (Data("external-ok".utf8), Self.makeHTTPResponse(url: request.url!, statusCode: 200))
        }
        let directEngine = StubDirectECHEngine { request, _ in
            (Data("direct".utf8), Self.makeHTTPResponse(url: request.url!, statusCode: 200))
        }

        let transport = RoutingHTTPTransport(
            pathObserver: nil,
            executorFactory: { _, _, _ in systemExecutor }
        )

        transport.applyStrategy(.directUnavailable(reason: "core crashed"))
        do {
            _ = try await transport.perform(URLRequest(url: URL(string: "https://bgm.tv/")!), followRedirects: false)
            XCTFail("Expected fail-closed rejection for bgm.tv")
        } catch let error as URLError {
            XCTAssertEqual(error.code, .cannotConnectToHost)
        }
        XCTAssertEqual(systemExecutor.recordedRequests.count, 0)

        // 非 bgm.tv 外部站不受直连失败阻塞。
        let (extData, _) = try await transport.perform(
            URLRequest(url: URL(string: "https://raw.githubusercontent.com/bangumi-data/test")!),
            followRedirects: false
        )
        XCTAssertEqual(String(data: extData, encoding: .utf8), "external-ok")

        // NetworkTransportFactory 产出带自定义超时的传输通道，仍共享实时策略切换。
        transport.applyStrategy(.direct(engine: directEngine))
        let customTransport = transport.makeTransport(
            configuration: NetworkTransportConfiguration(requestTimeout: 42, resourceTimeout: 60)
        )
        _ = try await customTransport.perform(URLRequest(url: URL(string: "https://api.bgm.tv/v0/me")!), followRedirects: false)
        XCTAssertEqual(directEngine.state.withLock { $0.lastTimeout }, 42)
    }

    func testConfiguredTransportPreservesExplicitRequestTimeoutsAcrossRoutes() async throws {
        let recordedSystemTimeouts = Mutex<[(requestTimeout: TimeInterval, explicitTimeout: TimeInterval?, overrideTimeout: TimeInterval?)]>([])
        let recordedProxyTimeouts = Mutex<[(requestTimeout: TimeInterval, explicitTimeout: TimeInterval?, overrideTimeout: TimeInterval?)]>([])
        let recordedDirectTimeouts = Mutex<[TimeInterval]>([])
        let recordedProbeConfigs = Mutex<[NetworkTransportConfiguration]>([])

        let systemExecutor = StubSingleHopExecutor { request, timeoutSeconds in
            recordedSystemTimeouts.withLock {
                $0.append((request.timeoutInterval, request.explicitTimeoutInterval, timeoutSeconds))
            }
            if request.url?.path == "/redirect-60" {
                return (
                    Data(),
                    Self.makeHTTPResponse(
                        url: request.url!,
                        statusCode: 302,
                        headers: ["Location": "https://api.bgm.tv/redirect-60-final"]
                    )
                )
            }
            return (Data(#"{"items":[]}"#.utf8), Self.makeHTTPResponse(url: request.url!, statusCode: 200))
        }
        let proxyExecutor = StubSingleHopExecutor { request, timeoutSeconds in
            recordedProxyTimeouts.withLock {
                $0.append((request.timeoutInterval, request.explicitTimeoutInterval, timeoutSeconds))
            }
            return (Data(#"{"items":[]}"#.utf8), Self.makeHTTPResponse(url: request.url!, statusCode: 200))
        }
        let directEngine = StubDirectECHEngine { request, timeoutSeconds in
            recordedDirectTimeouts.withLock { $0.append(timeoutSeconds) }
            if request.url?.path == "/redirect-60" {
                return (
                    Data(),
                    Self.makeHTTPResponse(
                        url: request.url!,
                        statusCode: 302,
                        headers: ["Location": "https://api.bgm.tv/redirect-60-final"]
                    )
                )
            }
            return (Data(#"{"ok":true}"#.utf8), Self.makeHTTPResponse(url: request.url!, statusCode: 200))
        }

        let routingTransport = RoutingHTTPTransport(
            pathObserver: nil,
            executorFactory: { proxyConfig, configuration, _ in
                if configuration.maxConnectionsPerHost == 1 {
                    recordedProbeConfigs.withLock { $0.append(configuration) }
                }
                return proxyConfig == nil ? systemExecutor : proxyExecutor
            }
        )
        let configuredTransport = routingTransport.makeTransport()
        let customTransport = routingTransport.makeTransport(
            configuration: NetworkTransportConfiguration(requestTimeout: 42, resourceTimeout: 60)
        )
        let apiClient = APIClient(transport: configuredTransport, userAgent: "Chogumi/test")
        let customAPIClient = APIClient(transport: customTransport, userAgent: "Chogumi/test")
        let bangumiDataAPI = BangumiDataAPI(client: apiClient)
        let customBangumiDataAPI = BangumiDataAPI(client: customAPIClient)

        // 1. .system 模式：BangumiDataAPI 显式 60s 不得被 15s 默认超时或自定义 42s 工厂超时覆盖。
        _ = try await bangumiDataAPI.getData()
        let systemExplicit = try XCTUnwrap(recordedSystemTimeouts.withLock { $0.last })
        XCTAssertEqual(systemExplicit.requestTimeout, NetworkConstants.bangumiDataTimeoutSeconds)
        XCTAssertEqual(systemExplicit.explicitTimeout, NetworkConstants.bangumiDataTimeoutSeconds)
        XCTAssertNil(systemExplicit.overrideTimeout)

        _ = try await customBangumiDataAPI.getData()
        let customSystemExplicit = try XCTUnwrap(recordedSystemTimeouts.withLock { $0.last })
        XCTAssertEqual(customSystemExplicit.requestTimeout, NetworkConstants.bangumiDataTimeoutSeconds)
        XCTAssertEqual(customSystemExplicit.explicitTimeout, NetworkConstants.bangumiDataTimeoutSeconds)
        XCTAssertNil(customSystemExplicit.overrideTimeout)

        // .system 模式下未显式设超时的普通请求：默认通道保持 nil（交由会话 15s），自定义 42s 通道应用 42s 覆写。
        _ = try await apiClient.sendData(APIRequest(url: URL(string: "https://api.bgm.tv/v0/me")!))
        let systemDefault = try XCTUnwrap(recordedSystemTimeouts.withLock { $0.last })
        XCTAssertNil(systemDefault.explicitTimeout)
        XCTAssertNil(systemDefault.overrideTimeout)

        _ = try await customAPIClient.sendData(APIRequest(url: URL(string: "https://api.bgm.tv/v0/me")!))
        let customSystemDefault = try XCTUnwrap(recordedSystemTimeouts.withLock { $0.last })
        XCTAssertNil(customSystemDefault.explicitTimeout)
        XCTAssertEqual(customSystemDefault.overrideTimeout, 42)

        // 2. .proxy 模式：显式 60s、显式非 60s（45s）与短超时探针（8s）均不被覆盖为 15s 或 42s。
        let proxy = ProxyConfig(kind: .socks5, host: "127.0.0.1", port: 1080)
        let proxyConfig = try XCTUnwrap(ProxyConfigurationBuilder.makeConfiguration(for: proxy))
        routingTransport.applyStrategy(.proxy(config: proxy, configuration: proxyConfig))
        _ = try await bangumiDataAPI.getData()
        let proxyExplicit = try XCTUnwrap(recordedProxyTimeouts.withLock { $0.last })
        XCTAssertEqual(proxyExplicit.requestTimeout, NetworkConstants.bangumiDataTimeoutSeconds)
        XCTAssertNil(proxyExplicit.overrideTimeout)

        var custom45Request = URLRequest(url: URL(string: "https://api.bgm.tv/v0/me")!)
        custom45Request.timeoutInterval = 45
        _ = try await customTransport.perform(custom45Request, followRedirects: false)
        let proxy45 = try XCTUnwrap(recordedProxyTimeouts.withLock { $0.last })
        XCTAssertEqual(proxy45.requestTimeout, 45)
        XCTAssertNil(proxy45.overrideTimeout)

        var shortProbeRequest = URLRequest(url: URL(string: "https://bgm.tv/")!)
        shortProbeRequest.timeoutInterval = DefaultNetRouteProber.defaultProbeTimeoutSeconds
        _ = try await configuredTransport.perform(shortProbeRequest, followRedirects: false)
        let proxyShort = try XCTUnwrap(recordedProxyTimeouts.withLock { $0.last })
        XCTAssertEqual(proxyShort.requestTimeout, DefaultNetRouteProber.defaultProbeTimeoutSeconds)
        XCTAssertNil(proxyShort.overrideTimeout)

        // 3. .direct 模式：显式 60s（含 302 跳转后继跳）、45s 与 8s 探针原样透传，普通请求回落通道默认值（15s / 42s）。
        routingTransport.applyStrategy(.direct(engine: directEngine))
        _ = try await apiClient.sendData(
            APIRequest(
                url: URL(string: "https://api.bgm.tv/redirect-60")!,
                timeoutInterval: NetworkConstants.bangumiDataTimeoutSeconds
            )
        )
        XCTAssertEqual(recordedDirectTimeouts.withLock { Array($0.suffix(2)) }, [60, 60])

        _ = try await customTransport.perform(custom45Request, followRedirects: false)
        XCTAssertEqual(recordedDirectTimeouts.withLock { $0.last }, 45)

        _ = try await configuredTransport.perform(shortProbeRequest, followRedirects: false)
        XCTAssertEqual(recordedDirectTimeouts.withLock { $0.last }, DefaultNetRouteProber.defaultProbeTimeoutSeconds)

        _ = try await apiClient.sendData(APIRequest(url: URL(string: "https://api.bgm.tv/v0/me")!))
        XCTAssertEqual(recordedDirectTimeouts.withLock { $0.last }, NetworkConstants.requestTimeoutSeconds)

        _ = try await customAPIClient.sendData(APIRequest(url: URL(string: "https://api.bgm.tv/v0/me")!))
        XCTAssertEqual(recordedDirectTimeouts.withLock { $0.last }, 42)

        // .direct 模式下非 bgm.tv 的 BangumiDataAPI 走系统回落执行器，同样保留 60s。
        _ = try await bangumiDataAPI.getData()
        let directFallbackExplicit = try XCTUnwrap(recordedSystemTimeouts.withLock { $0.last })
        XCTAssertEqual(directFallbackExplicit.requestTimeout, NetworkConstants.bangumiDataTimeoutSeconds)
        XCTAssertNil(directFallbackExplicit.overrideTimeout)

        // 4. 连通性探针（performUnpooledProbe）在系统与直连模式下均严格执行 8s 超时。
        let prober = DefaultNetRouteProber()
        _ = await prober.probeSite(.api, transport: routingTransport)
        XCTAssertEqual(recordedDirectTimeouts.withLock { $0.last }, DefaultNetRouteProber.defaultProbeTimeoutSeconds)

        routingTransport.applyStrategy(.system)
        _ = await prober.probeSite(.api, transport: routingTransport)
        let probeSystemRecord = try XCTUnwrap(recordedSystemTimeouts.withLock { $0.last })
        XCTAssertEqual(probeSystemRecord.overrideTimeout, DefaultNetRouteProber.defaultProbeTimeoutSeconds)
        XCTAssertEqual(recordedProbeConfigs.withLock { $0.last?.requestTimeout }, DefaultNetRouteProber.defaultProbeTimeoutSeconds)
    }

    func testURLSessionSingleHopExecutorPreservesExplicitTimeoutsEndToEnd() async throws {
        let testID = UUID().uuidString
        let observed = Mutex<[(timeout: TimeInterval, explicit: TimeInterval?)]>([])

        TimeoutRecordingURLProtocol.register(id: testID) { request in
            observed.withLock { $0.append((request.timeoutInterval, request.explicitTimeoutInterval)) }
            let response = Self.makeHTTPResponse(url: request.url!, statusCode: 200)
            return (response, Data(#"{"items":[]}"#.utf8))
        }
        defer { TimeoutRecordingURLProtocol.unregister(id: testID) }

        let protocolConfigurer = NetworkSessionCustomizer { config in
            config.protocolClasses = [TimeoutRecordingURLProtocol.self]
        }
        let routingTransport = RoutingHTTPTransport(
            sessionConfigurers: [protocolConfigurer],
            pathObserver: nil
        )
        let configuredTransport = routingTransport.makeTransport()
        let customTransport = routingTransport.makeTransport(
            configuration: NetworkTransportConfiguration(requestTimeout: 42, resourceTimeout: 60)
        )

        let apiClient = APIClient(transport: configuredTransport, userAgent: "Chogumi/test")
        let customAPIClient = APIClient(transport: customTransport, userAgent: "Chogumi/test")

        // 显式 60s 请求经真实 URLSessionSingleHopExecutor 发出时保留 60s。
        _ = try await apiClient.sendData(
            APIRequest(
                url: NetworkConstants.bangumiDataURL,
                headers: ["X-NetRoute-Timeout-Test-ID": testID],
                timeoutInterval: NetworkConstants.bangumiDataTimeoutSeconds
            )
        )
        // 显式 8s 短超时请求经真实 URLSessionSingleHopExecutor 发出时保留 8s。
        _ = try await apiClient.sendData(
            APIRequest(
                url: URL(string: "https://bgm.tv/")!,
                headers: ["X-NetRoute-Timeout-Test-ID": testID],
                timeoutInterval: DefaultNetRouteProber.defaultProbeTimeoutSeconds
            )
        )
        // 自定义 42s 工厂通道：未显式设超时的请求被覆写为 42s，而显式 60s 请求仍保留 60s。
        _ = try await customAPIClient.sendData(
            APIRequest(
                url: URL(string: "https://api.bgm.tv/v0/me")!,
                headers: ["X-NetRoute-Timeout-Test-ID": testID]
            )
        )
        _ = try await customAPIClient.sendData(
            APIRequest(
                url: NetworkConstants.bangumiDataURL,
                headers: ["X-NetRoute-Timeout-Test-ID": testID],
                timeoutInterval: NetworkConstants.bangumiDataTimeoutSeconds
            )
        )

        let snapshots = observed.withLock { $0 }
        XCTAssertEqual(snapshots.count, 4)
        XCTAssertEqual(snapshots[0].timeout, 60)
        XCTAssertEqual(snapshots[0].explicit, 60)
        XCTAssertEqual(snapshots[1].timeout, 8)
        XCTAssertEqual(snapshots[1].explicit, 8)
        XCTAssertEqual(snapshots[2].timeout, 42)
        XCTAssertEqual(snapshots[3].timeout, 60)
        XCTAssertEqual(snapshots[3].explicit, 60)
    }

    #if !CHOGUMI_DISABLE_DIRECT_ECH && !CHOGUMI_DISABLE_NETWORK_ROUTING
    func testGoDirectECHEngineSmokeLifecycleAndHostWhitelist() async throws {
        let engine = GoDirectECHEngine()
        try engine.start(initialECHBase64: nil, onECHConfig: { _ in })
        defer { engine.stop() }

        engine.resetNetwork()

        do {
            _ = try await engine.roundTrip(
                URLRequest(url: URL(string: "https://example.com/")!),
                timeoutSeconds: 2
            )
            XCTFail("Expected hostNotAllowed for non-bgm host")
        } catch let error as DirectECHError {
            if case .hostNotAllowed = error {
                // Expected
            } else {
                XCTFail("Expected hostNotAllowed, got \(error)")
            }
        }
    }
    #endif
}
