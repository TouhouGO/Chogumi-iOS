import ChogumiModel
import ChogumiNetwork
@testable import ChogumiNetRoute
import Foundation
import Network
import Synchronization
import XCTest

private final class SequenceProbeClock: ProbeClock {
    private let values: Mutex<[UInt64]>

    init(nanoseconds: [UInt64]) {
        self.values = Mutex(nanoseconds)
    }

    func nowNanoseconds() -> UInt64 {
        values.withLock { list in
            guard !list.isEmpty else { return 0 }
            return list.count == 1 ? list[0] : list.removeFirst()
        }
    }
}

private final class StubLocalNetworkDenialChecker: LocalNetworkDenialChecking {
    private let denied: Bool

    init(denied: Bool) {
        self.denied = denied
    }

    func isLocalNetworkDenied(for config: ProxyConfig) async -> Bool {
        denied
    }
}

private final class StubHTTPTransport: HTTPTransport {
    typealias Handler = @Sendable (URLRequest, Bool) async throws -> (Data, HTTPURLResponse)

    private let handler: Handler

    init(handler: @escaping Handler) {
        self.handler = handler
    }

    func perform(_ request: URLRequest, followRedirects: Bool) async throws -> (Data, HTTPURLResponse) {
        try await handler(request, followRedirects)
    }
}

private final class FakeDirectECHEngine: DirectECHEngine {
    struct State {
        var startError: (any Error)?
        var startCalls = 0
        var stopCalls = 0
        var resetCalls = 0
        var lastInitialECH: String?
        var onECHConfig: (@Sendable (String) -> Void)?
    }

    let state = Mutex<State>(State())

    func start(
        initialECHBase64: String?,
        onECHConfig: @escaping @Sendable (String) -> Void
    ) throws {
        try state.withLock { current in
            current.startCalls += 1
            current.lastInitialECH = initialECHBase64
            current.onECHConfig = onECHConfig
            if let error = current.startError {
                throw error
            }
        }
    }

    func emitECHConfig(_ base64: String) {
        let cb = state.withLock { $0.onECHConfig }
        cb?(base64)
    }

    func roundTrip(_ request: URLRequest, timeoutSeconds: TimeInterval) async throws -> (Data, HTTPURLResponse) {
        (
            Data(),
            HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!
        )
    }

    func resetNetwork() {
        state.withLock { $0.resetCalls += 1 }
    }

    func stop() {
        state.withLock { $0.stopCalls += 1 }
    }
}

private final class ControlledProber: NetRouteProbing {
    private struct ProxyWaiter {
        let config: ProxyConfig
        let credentials: ProxyCredentials?
        let continuation: CheckedContinuation<ProxyProbeResult, Never>
    }

    private struct HostWaiter {
        let target: HostProbeTarget
        let continuation: CheckedContinuation<SiteProbeResult, Never>
    }

    private struct State {
        var immediateProxyResult: ProxyProbeResult?
        var proxyWaiters: [ProxyWaiter] = []
        var proxyEnteredWaiters: [CheckedContinuation<Void, Never>] = []
        var proxyProbeCalls: [(ProxyConfig, ProxyCredentials?)] = []

        var immediateHostOutcomes: [HostProbeTarget: SiteProbeResult]?
        var hostWaiters: [HostWaiter] = []
        var hostEnteredWaiters: [(expectedCount: Int, continuation: CheckedContinuation<Void, Never>)] = []
        var hostProbeCallCount = 0

        var immediateAuthResult: AuthCheckResult = .guest
        var authWaiters: [CheckedContinuation<AuthCheckResult, Never>] = []
        var authEnteredWaiters: [CheckedContinuation<Void, Never>] = []
        var suspendAuth = false
    }

    private let state = Mutex<State>(State())

    func setImmediateProxyResult(_ result: ProxyProbeResult?) {
        state.withLock { $0.immediateProxyResult = result }
    }

    func setImmediateHostOutcomes(_ outcomes: [HostProbeTarget: SiteProbeResult]?) {
        state.withLock { $0.immediateHostOutcomes = outcomes }
    }

    func setImmediateAuthResult(_ result: AuthCheckResult, suspend: Bool = false) {
        state.withLock {
            $0.immediateAuthResult = result
            $0.suspendAuth = suspend
        }
    }

    var proxyProbeCallCount: Int {
        state.withLock { $0.proxyProbeCalls.count }
    }

    func probeProxy(_ config: ProxyConfig, credentials: ProxyCredentials?) async -> ProxyProbeResult {
        if let immediate = state.withLock({ current -> ProxyProbeResult? in
            current.proxyProbeCalls.append((config, credentials))
            return current.immediateProxyResult
        }) {
            return immediate
        }

        return await withCheckedContinuation { continuation in
            let toNotify = state.withLock { current -> [CheckedContinuation<Void, Never>] in
                current.proxyWaiters.append(
                    ProxyWaiter(config: config, credentials: credentials, continuation: continuation)
                )
                let waiters = current.proxyEnteredWaiters
                current.proxyEnteredWaiters.removeAll()
                return waiters
            }
            for waiter in toNotify {
                waiter.resume()
            }
        }
    }

    func waitForSuspendedProxyProbe() async {
        await withCheckedContinuation { continuation in
            let alreadyWaiting = state.withLock { current -> Bool in
                if !current.proxyWaiters.isEmpty {
                    return true
                }
                current.proxyEnteredWaiters.append(continuation)
                return false
            }
            if alreadyWaiting {
                continuation.resume()
            }
        }
    }

    func resumeNextProxyProbe(with result: ProxyProbeResult) {
        let waiter = state.withLock { current -> ProxyWaiter? in
            guard !current.proxyWaiters.isEmpty else { return nil }
            return current.proxyWaiters.removeFirst()
        }
        waiter?.continuation.resume(returning: result)
    }

    func probeSite(_ target: HostProbeTarget, transport: any HTTPTransport) async -> SiteProbeResult {
        if let immediate = state.withLock({ current -> SiteProbeResult? in
            current.hostProbeCallCount += 1
            return current.immediateHostOutcomes?[target]
        }) {
            return immediate
        }

        return await withCheckedContinuation { continuation in
            let toNotify = state.withLock { current -> [CheckedContinuation<Void, Never>] in
                current.hostWaiters.append(HostWaiter(target: target, continuation: continuation))
                var ready: [CheckedContinuation<Void, Never>] = []
                current.hostEnteredWaiters.removeAll { entry in
                    if current.hostWaiters.count >= entry.expectedCount {
                        ready.append(entry.continuation)
                        return true
                    }
                    return false
                }
                return ready
            }
            for waiter in toNotify {
                waiter.resume()
            }
        }
    }

    func checkAuth(
        apiResult: SiteProbeResult,
        transport: any HTTPTransport,
        authReader: any DiagnosticAuthReading
    ) async -> AuthCheckResult {
        let immediate: AuthCheckResult? = state.withLock { current in
            current.suspendAuth ? nil : current.immediateAuthResult
        }
        if let immediate {
            return immediate
        }

        return await withCheckedContinuation { continuation in
            let toNotify = state.withLock { current -> [CheckedContinuation<Void, Never>] in
                current.authWaiters.append(continuation)
                let waiters = current.authEnteredWaiters
                current.authEnteredWaiters.removeAll()
                return waiters
            }
            for waiter in toNotify {
                waiter.resume()
            }
        }
    }

    func waitForSuspendedAuthCheck() async {
        await withCheckedContinuation { continuation in
            let alreadyWaiting = state.withLock { current -> Bool in
                if !current.authWaiters.isEmpty {
                    return true
                }
                current.authEnteredWaiters.append(continuation)
                return false
            }
            if alreadyWaiting {
                continuation.resume()
            }
        }
    }

    func resumeNextAuthCheck(with result: AuthCheckResult) {
        let waiter = state.withLock { current -> CheckedContinuation<AuthCheckResult, Never>? in
            guard !current.authWaiters.isEmpty else { return nil }
            return current.authWaiters.removeFirst()
        }
        waiter?.resume(returning: result)
    }

    func waitForSuspendedHostProbes(count: Int) async {
        await withCheckedContinuation { continuation in
            let alreadyReady = state.withLock { current -> Bool in
                if current.hostWaiters.count >= count {
                    return true
                }
                current.hostEnteredWaiters.append((count, continuation))
                return false
            }
            if alreadyReady {
                continuation.resume()
            }
        }
    }

    func resumeHostProbe(target: HostProbeTarget, with outcome: SiteProbeResult) {
        let waiter = state.withLock { current -> HostWaiter? in
            guard let index = current.hostWaiters.firstIndex(where: { $0.target == target }) else {
                return nil
            }
            return current.hostWaiters.remove(at: index)
        }
        waiter?.continuation.resume(returning: outcome)
    }

    func resumeAllHostProbes(with outcome: SiteProbeResult) {
        let waiters = state.withLock { current -> [HostWaiter] in
            let copy = current.hostWaiters
            current.hostWaiters.removeAll()
            return copy
        }
        for waiter in waiters {
            waiter.continuation.resume(returning: outcome)
        }
    }
}

private final class MutableDiagnosticAuthReader: DiagnosticAuthReading {
    private let snapshots: Mutex<[DiagnosticLocalSessionSnapshot]>

    init(_ sequence: [DiagnosticLocalSessionSnapshot]) {
        self.snapshots = Mutex(sequence)
    }

    func setSequence(_ sequence: [DiagnosticLocalSessionSnapshot]) {
        snapshots.withLock { $0 = sequence }
    }

    func readLocalSnapshot() async -> DiagnosticLocalSessionSnapshot {
        snapshots.withLock { list in
            guard !list.isEmpty else { return .guest }
            return list.count == 1 ? list[0] : list.removeFirst()
        }
    }
}

private struct FixedAppClock: AppClock {
    let millis: Int64
    func nowMillis() -> Int64 { millis }
}

private final class NoOpSingleHopExecutor: SingleHopHTTPExecutor {
    func executeSingleHop(_ request: URLRequest, timeoutSeconds: TimeInterval?) async throws -> (Data, HTTPURLResponse) {
        (
            Data(),
            HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!
        )
    }

    func finishTasksAndInvalidate() {}
}

private final class DeterministicGate: Sendable {
    private struct State {
        var entered = false
        var released = false
        var enteredWaiter: CheckedContinuation<Void, Never>?
        var releaseWaiter: CheckedContinuation<Void, Never>?
    }

    private let state = Mutex<State>(State())

    func enterAndWait() async {
        let waiter = state.withLock { current -> CheckedContinuation<Void, Never>? in
            current.entered = true
            let cont = current.enteredWaiter
            current.enteredWaiter = nil
            return cont
        }
        waiter?.resume()

        await withCheckedContinuation { continuation in
            let alreadyReleased = state.withLock { current -> Bool in
                if current.released { return true }
                current.releaseWaiter = continuation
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
                if current.entered { return true }
                current.enteredWaiter = continuation
                return false
            }
            if alreadyEntered {
                continuation.resume()
            }
        }
    }

    func release() {
        let waiter = state.withLock { current -> CheckedContinuation<Void, Never>? in
            current.released = true
            let cont = current.releaseWaiter
            current.releaseWaiter = nil
            return cont
        }
        waiter?.resume()
    }
}

final class ConnectivityProberAndControllerTests: XCTestCase {
    private func makeTestTransport() -> RoutingHTTPTransport {
        RoutingHTTPTransport(
            pathObserver: nil,
            executorFactory: { _, _, _ in NoOpSingleHopExecutor() }
        )
    }

    // MARK: - DefaultNetRouteProber Tests

    func testDefaultProberMeasuresDeterministicLatencyAndClassifiesLocalNetworkDenial() async {
        let clock = SequenceProbeClock(nanoseconds: [1_000_000_000, 1_047_000_000])
        let lanDeniedProber = DefaultNetRouteProber(
            clock: clock,
            localNetworkDenialChecker: StubLocalNetworkDenialChecker(denied: true),
            proxyExecutor: { _, _, _ in
                throw URLError(.cannotConnectToHost)
            }
        )

        let lanProxy = ProxyConfig(kind: .socks5, host: "192.168.1.10", port: 1080)
        let lanResult = await lanDeniedProber.probeProxy(lanProxy, credentials: nil)
        XCTAssertEqual(lanResult, .noLocalNetwork)

        // 回环地址失败不误报局域网权限缺失。
        let loopbackProxy = ProxyConfig(kind: .socks5, host: "127.0.0.1", port: 1080)
        let loopbackResult = await lanDeniedProber.probeProxy(loopbackProxy, credentials: nil)
        if case .unreachable = loopbackResult {
            // Expected
        } else {
            XCTFail("Expected .unreachable for loopback proxy, got \(loopbackResult)")
        }

        // 代理收到任意 HTTP 响应（如 403 / 302）均判定连通。
        let reachableProber = DefaultNetRouteProber(
            clock: clock,
            localNetworkDenialChecker: StubLocalNetworkDenialChecker(denied: false),
            proxyExecutor: { _, request, _ in
                XCTAssertEqual(request.httpMethod, "HEAD")
                XCTAssertEqual(request.url?.absoluteString, "https://bgm.tv/")
                return (
                    Data(),
                    HTTPURLResponse(url: request.url!, statusCode: 403, httpVersion: "HTTP/1.1", headerFields: nil)!
                )
            }
        )
        let reachableResult = await reachableProber.probeProxy(lanProxy, credentials: nil)
        XCTAssertEqual(reachableResult, .reachable)

        // 单站点探测携带自定义 User-Agent、使用真实端点方法与路径，并按状态码与连接阶段分类。
        let customUA = "Chogumi/0.1.0 (iOS; TestUA)"
        let uaProber = DefaultNetRouteProber(
            userAgent: customUA,
            clock: SequenceProbeClock(nanoseconds: [1_000_000_000, 1_047_000_000, 2_000_000_000, 2_083_000_000])
        )
        let hostTransport = StubHTTPTransport { request, followRedirects in
            XCTAssertFalse(followRedirects)
            XCTAssertEqual(request.value(forHTTPHeaderField: "User-Agent"), customUA)
            if request.url?.host == "api.bgm.tv" {
                XCTAssertEqual(request.httpMethod, "GET")
                XCTAssertEqual(request.url?.absoluteString, "https://api.bgm.tv/v0/episodes?subject_id=1&limit=1")
                return (
                    Data(),
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!
                )
            } else {
                XCTAssertEqual(request.httpMethod, "HEAD")
                XCTAssertEqual(request.url?.absoluteString, "https://lain.bgm.tv/pic/user/l/icon.jpg")
                return (
                    Data(),
                    HTTPURLResponse(url: request.url!, statusCode: 522, httpVersion: "HTTP/1.1", headerFields: nil)!
                )
            }
        }
        let apiOutcome = await uaProber.probeSite(.api, transport: hostTransport)
        XCTAssertEqual(apiOutcome, .ok(statusCode: 200, latencyMs: 47))
        let imgOutcome = await uaProber.probeSite(.image, transport: hostTransport)
        XCTAssertEqual(imgOutcome, .serverError(statusCode: 522, latencyMs: 83))
    }

    func testCheckAuthRevalidatesRotatedTokenWithinSameSessionAndCapsRetries() async {
        let session1 = AccountSession(generation: 1, userId: 1001, username: "alice", hasToken: true)
        let session2 = AccountSession(generation: 2, userId: 2002, username: "bob", hasToken: true)

        // 1. api.bgm.tv 未通过时直接跳过 /v0/me 网络请求。
        let skipReader = MutableDiagnosticAuthReader([
            .loggedIn(session: session1, accessToken: "tok-1", webSession: .ready),
        ])
        let zeroCallTransport = StubHTTPTransport { _, _ in
            XCTFail("/v0/me must not be called when apiResult is not .ok")
            throw URLError(.cannotConnectToHost)
        }
        let prober = DefaultNetRouteProber(
            userAgent: "Chogumi/0.1.0 (iOS; AuthProbe)",
            clock: SequenceProbeClock(nanoseconds: [0, 3_000_000, 0, 5_000_000, 0, 1_000_000, 0, 2_000_000, 0, 4_000_000])
        )
        let skipped = await prober.checkAuth(
            apiResult: .serverError(statusCode: 502, latencyMs: 120),
            transport: zeroCallTransport,
            authReader: skipReader
        )
        XCTAssertEqual(
            skipped,
            .loggedIn(token: .skipped(apiResult: .serverError(statusCode: 502, latencyMs: 120)), webSession: .ready)
        )

        // 2. 同会话在途刷新轮换令牌：首拍带旧令牌返回 401，返回后重读发现同会话已换为新令牌，丢弃旧 401 并用新令牌复核一次为 .valid。
        let rotatedReader = MutableDiagnosticAuthReader([
            .loggedIn(session: session1, accessToken: "stale-tok", webSession: .ready),
            .loggedIn(session: session1, accessToken: "rotated-tok", webSession: .ready),
            .loggedIn(session: session1, accessToken: "rotated-tok", webSession: .ready),
        ])
        let seenHeaders = Mutex<[String?]>([])
        let rotationTransport = StubHTTPTransport { request, followRedirects in
            XCTAssertFalse(followRedirects)
            XCTAssertEqual(request.url?.absoluteString, "https://api.bgm.tv/v0/me")
            let authHeader = request.value(forHTTPHeaderField: "Authorization")
            seenHeaders.withLock { $0.append(authHeader) }
            let code = (authHeader == "Bearer stale-tok") ? 401 : 200
            return (
                Data(),
                HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: "HTTP/1.1", headerFields: nil)!
            )
        }
        let revalidated = await prober.checkAuth(
            apiResult: .ok(statusCode: 200, latencyMs: 40),
            transport: rotationTransport,
            authReader: rotatedReader
        )
        XCTAssertEqual(
            revalidated,
            .loggedIn(token: .valid(statusCode: 200, latencyMs: 5), webSession: .ready),
            "同会话令牌刷新后应丢弃旧 401 并以新令牌复核为 .valid"
        )
        XCTAssertEqual(seenHeaders.withLock { $0 }, ["Bearer stale-tok", "Bearer rotated-tok"])

        // 3. 连续两次令牌轮换达上限（2 次）时，回落为 .localPresent 而绝不把在途旧 401 误报为已失效。
        let doubleRotatedReader = MutableDiagnosticAuthReader([
            .loggedIn(session: session1, accessToken: "tok-a", webSession: .ready),
            .loggedIn(session: session1, accessToken: "tok-b", webSession: .ready),
            .loggedIn(session: session1, accessToken: "tok-c", webSession: .ready),
        ])
        let always401Transport = StubHTTPTransport { request, _ in
            (
                Data(),
                HTTPURLResponse(url: request.url!, statusCode: 401, httpVersion: "HTTP/1.1", headerFields: nil)!
            )
        }
        let cappedFallback = await prober.checkAuth(
            apiResult: .ok(statusCode: 200, latencyMs: 40),
            transport: always401Transport,
            authReader: doubleRotatedReader
        )
        XCTAssertEqual(
            cappedFallback,
            .loggedIn(token: .localPresent, webSession: .ready)
        )

        // 4. 在途发生换号（session1 -> session2）时立即回落为 .localPresent，不对新账号补发额外探测。
        let switchedCalls = Mutex<Int>(0)
        let switchedReader = MutableDiagnosticAuthReader([
            .loggedIn(session: session1, accessToken: "tok-1", webSession: .ready),
            .loggedIn(session: session2, accessToken: "tok-2", webSession: .absent),
        ])
        let switchedTransport = StubHTTPTransport { request, _ in
            switchedCalls.withLock { $0 += 1 }
            return (
                Data(),
                HTTPURLResponse(url: request.url!, statusCode: 401, httpVersion: "HTTP/1.1", headerFields: nil)!
            )
        }
        let switchedResult = await prober.checkAuth(
            apiResult: .ok(statusCode: 200, latencyMs: 40),
            transport: switchedTransport,
            authReader: switchedReader
        )
        XCTAssertEqual(switchedResult, .loggedIn(token: .localPresent, webSession: .absent))
        XCTAssertEqual(switchedCalls.withLock { $0 }, 1)
    }

    // MARK: - NetRouteController Cold Start & Capabilities

    @MainActor
    func testBootstrapRestoresDirectECHPersistsRefreshedConfigAndRespectsCapabilityFlag() {
        let initialConfig = NetRoutePersistedConfig(
            mode: .direct,
            confirmedProxy: nil,
            draftNonSecret: nil,
            cachedECHConfigBase64: "INITIAL_ECH=="
        )
        let configStore = InMemoryNetRouteConfigStore(initial: initialConfig)
        let engine = FakeDirectECHEngine()
        let transport = makeTestTransport()

        let controller = NetRouteController(
            capabilities: NetworkRouteCapabilities(allowsDirectECH: true, allowsProxy: true, showsLoginNetworkEntry: true),
            configStore: configStore,
            credentialStore: InMemoryProxyCredentialStore(),
            directEngine: engine,
            prober: ControlledProber(),
            transport: transport
        )

        XCTAssertEqual(controller.mode, .direct)
        XCTAssertEqual(controller.directState, .active)
        XCTAssertEqual(controller.routeSummaryTitle, "直连")
        XCTAssertEqual(transport.currentStrategyKind, .direct)
        XCTAssertEqual(engine.state.withLock { $0.lastInitialECH }, "INITIAL_ECH==")

        engine.emitECHConfig("REFRESHED_ECH==")
        XCTAssertEqual(configStore.currentConfig.cachedECHConfigBase64, "REFRESHED_ECH==")
        XCTAssertEqual(configStore.currentConfig.mode, .direct)

        // 当构建能力禁用直连（例如 App Store 渠道）时，静默回落系统网络且不启动核心。
        let disabledEngine = FakeDirectECHEngine()
        let disabledTransport = makeTestTransport()
        let disabledController = NetRouteController(
            capabilities: NetworkRouteCapabilities(allowsDirectECH: false, allowsProxy: true, showsLoginNetworkEntry: true),
            configStore: InMemoryNetRouteConfigStore(initial: initialConfig),
            credentialStore: InMemoryProxyCredentialStore(),
            directEngine: disabledEngine,
            prober: ControlledProber(),
            transport: disabledTransport
        )
        XCTAssertEqual(disabledController.mode, .system)
        XCTAssertEqual(disabledController.directState, .idle)
        XCTAssertEqual(disabledEngine.state.withLock { $0.startCalls }, 0)
        XCTAssertEqual(disabledTransport.currentStrategyKind, .system)
    }

    @MainActor
    func testBootstrapRestoresConfirmedProxyImmediatelyAndNotifiesCallback() {
        let savedProxy = ProxyConfig(kind: .http, host: "127.0.0.1", port: 7890, authEnabled: true)
        let configStore = InMemoryNetRouteConfigStore(
            initial: NetRoutePersistedConfig(mode: .proxy, confirmedProxy: savedProxy)
        )
        let credentialStore = InMemoryProxyCredentialStore(
            initial: ProxyCredentials(username: "alice", password: "secret")
        )
        let transport = makeTestTransport()

        let controller = NetRouteController(
            capabilities: NetworkRouteCapabilities(allowsDirectECH: true, allowsProxy: true, showsLoginNetworkEntry: true),
            configStore: configStore,
            credentialStore: credentialStore,
            directEngine: FakeDirectECHEngine(),
            prober: ControlledProber(),
            transport: transport,
            autoBootstrap: false
        )

        var notifiedConfigurations: [ProxyConfiguration?] = []
        controller.onProxyConfigurationChanged = { notifiedConfigurations.append($0) }
        controller.bootstrap()

        XCTAssertEqual(controller.mode, .proxy)
        XCTAssertEqual(controller.proxyStatus, .connected)
        XCTAssertEqual(controller.confirmedProxy, savedProxy)
        XCTAssertEqual(controller.draft.username, "alice")
        XCTAssertEqual(controller.draft.password, "secret")
        XCTAssertEqual(controller.routeSummaryTitle, "HTTP 代理")
        XCTAssertNotNil(controller.activeProxyConfiguration)
        XCTAssertEqual(notifiedConfigurations.count, 1)
        XCTAssertNotNil(notifiedConfigurations[0])
        XCTAssertEqual(transport.currentStrategyKind, .proxy)
    }

    // MARK: - Direct ECH State Machine

    @MainActor
    func testDirectConfirmCancelDisableAndRetryFlow() {
        let engine = FakeDirectECHEngine()
        let configStore = InMemoryNetRouteConfigStore()
        let transport = makeTestTransport()
        let controller = NetRouteController(
            capabilities: NetworkRouteCapabilities(allowsDirectECH: true, allowsProxy: true, showsLoginNetworkEntry: true),
            configStore: configStore,
            credentialStore: InMemoryProxyCredentialStore(),
            directEngine: engine,
            prober: ControlledProber(),
            transport: transport
        )

        controller.requestEnableDirect()
        XCTAssertTrue(controller.isDirectConfirmAlertPresented)
        XCTAssertEqual(controller.mode, .system)

        controller.cancelEnableDirect()
        XCTAssertFalse(controller.isDirectConfirmAlertPresented)
        XCTAssertEqual(controller.mode, .system)

        // 启动失败时保持 fail-closed，随后重试成功。
        engine.state.withLock { $0.startError = DirectECHError.failedToStart("core init error") }
        controller.requestEnableDirect()
        controller.confirmEnableDirect()

        XCTAssertFalse(controller.isDirectConfirmAlertPresented)
        XCTAssertEqual(controller.mode, .direct)
        XCTAssertEqual(controller.directState, .failed("core init error"))

        engine.state.withLock { $0.startError = nil }
        controller.retryDirect()
        XCTAssertEqual(controller.directState, .active)
        XCTAssertEqual(transport.currentStrategyKind, .direct)

        // 关闭直连无需确认弹窗，立即停核心并切回系统网络。
        controller.disableDirect()
        XCTAssertEqual(controller.mode, .system)
        XCTAssertEqual(controller.directState, .idle)
        XCTAssertFalse(controller.isDirectConfirmAlertPresented)
        XCTAssertEqual(transport.currentStrategyKind, .system)
        XCTAssertGreaterThanOrEqual(engine.state.withLock { $0.stopCalls }, 1)
    }

    // MARK: - Proxy Flow, Draft Divergence, Keychain Cleanup & Stale Probe Guards

    @MainActor
    func testProxyConnectEditRevertAuthDeletionAndTogglePreservation() async {
        let configStore = InMemoryNetRouteConfigStore()
        let credentialStore = InMemoryProxyCredentialStore()
        let engine = FakeDirectECHEngine()
        let prober = ControlledProber()
        prober.setImmediateProxyResult(.reachable)
        let transport = makeTestTransport()

        let controller = NetRouteController(
            capabilities: NetworkRouteCapabilities(allowsDirectECH: true, allowsProxy: true, showsLoginNetworkEntry: true),
            configStore: configStore,
            credentialStore: credentialStore,
            directEngine: engine,
            prober: prober,
            transport: transport
        )

        var proxyNotifications: [Bool] = []
        controller.onProxyConfigurationChanged = { proxyNotifications.append($0 != nil) }

        // 先开直连，再开代理开关：应自动停直连，无已确认代理时进入 .fillIn 且保持系统网络。
        controller.confirmEnableDirect()
        XCTAssertEqual(controller.mode, .direct)
        controller.setProxyToggle(true)
        XCTAssertEqual(controller.mode, .proxy)
        XCTAssertEqual(controller.directState, .idle)
        XCTAssertEqual(controller.proxyStatus, .fillIn)
        XCTAssertEqual(transport.currentStrategyKind, .system)
        XCTAssertGreaterThanOrEqual(engine.state.withLock { $0.stopCalls }, 1)

        // 填表并开启认证 -> 试连成功 -> 落盘 + 写钥匙串 + 切换生效路由。
        controller.updateProxyKind(.socks5)
        controller.updateProxyHost("socks5://192.168.1.5:1080/test")
        controller.commitHostSanitization()
        XCTAssertEqual(controller.draft.host, "192.168.1.5")
        controller.updateProxyPortText("1080")
        controller.setProxyAuthEnabled(true)
        controller.updateProxyUsername("alice")
        controller.updateProxyPassword("pw1")

        await controller.connectOrApplyProxy().value

        XCTAssertEqual(controller.proxyStatus, .connected)
        XCTAssertEqual(
            controller.confirmedProxy,
            ProxyConfig(kind: .socks5, host: "192.168.1.5", port: 1080, authEnabled: true)
        )
        XCTAssertEqual(credentialStore.storedCredentials, ProxyCredentials(username: "alice", password: "pw1"))
        XCTAssertEqual(transport.currentStrategyKind, .proxy)
        XCTAssertEqual(proxyNotifications, [true])

        // 改动草稿后进入 .changed，但活跃流量仍走原已确认代理；改回原值自动恢复 .connected。
        controller.updateProxyPortText("2080")
        XCTAssertEqual(controller.proxyStatus, .changed)
        XCTAssertTrue(controller.canConnectOrApplyProxy)
        XCTAssertTrue(controller.canRevertProxyDraft)
        XCTAssertEqual(controller.confirmedProxy?.port, 1080)

        controller.updateProxyPortText("1080")
        XCTAssertEqual(controller.proxyStatus, .connected)
        XCTAssertFalse(controller.canConnectOrApplyProxy)

        // 改草稿后点试连但失败（noLocalNetwork / unreachable）：不切换生效代理；点恢复还原 .connected。
        controller.updateProxyPortText("2080")
        prober.setImmediateProxyResult(.noLocalNetwork)
        await controller.connectOrApplyProxy().value
        XCTAssertEqual(controller.proxyStatus, .noLocalNetwork)
        XCTAssertEqual(controller.confirmedProxy?.port, 1080)
        XCTAssertEqual(transport.currentStrategyKind, .proxy)

        controller.revertProxyDraft()
        XCTAssertEqual(controller.draft.portText, "1080")
        XCTAssertEqual(controller.proxyStatus, .connected)

        // 关闭认证并重新连接：必须删除钥匙串中的旧凭据。
        controller.setProxyAuthEnabled(false)
        prober.setImmediateProxyResult(.reachable)
        await controller.connectOrApplyProxy().value
        XCTAssertEqual(controller.proxyStatus, .connected)
        XCTAssertNil(credentialStore.storedCredentials)
        XCTAssertEqual(credentialStore.deleteCount, 1)

        // 关闭代理开关：切回系统网络但保留已保存代理；再打开时立即激活。
        controller.setProxyToggle(false)
        XCTAssertEqual(controller.mode, .system)
        XCTAssertEqual(transport.currentStrategyKind, .system)
        XCTAssertNil(controller.activeProxyConfiguration)
        XCTAssertNotNil(controller.confirmedProxy)

        controller.setProxyToggle(true)
        XCTAssertEqual(controller.mode, .proxy)
        XCTAssertEqual(controller.proxyStatus, .connected)
        XCTAssertEqual(transport.currentStrategyKind, .proxy)
        XCTAssertNotNil(controller.activeProxyConfiguration)
    }

    @MainActor
    func testStaleProxyProbeDiscardedWhenDraftEditedOrUserTogglesAway() async {
        let configStore = InMemoryNetRouteConfigStore()
        let credentialStore = InMemoryProxyCredentialStore()
        let prober = ControlledProber()
        let transport = makeTestTransport()

        let controller = NetRouteController(
            capabilities: NetworkRouteCapabilities(allowsDirectECH: true, allowsProxy: true, showsLoginNetworkEntry: true),
            configStore: configStore,
            credentialStore: credentialStore,
            directEngine: FakeDirectECHEngine(),
            prober: prober,
            transport: transport
        )

        controller.setProxyToggle(true)
        controller.updateProxyHost("127.0.0.1")
        controller.updateProxyPortText("1080")

        // 1. 试连途中编辑草稿 -> 旧试连返回 .reachable 必须被丢弃。
        let firstTask = controller.connectOrApplyProxy()
        XCTAssertEqual(controller.proxyStatus, .connecting)
        await prober.waitForSuspendedProxyProbe()

        controller.updateProxyPortText("7890")
        XCTAssertEqual(controller.proxyStatus, .fillIn)

        prober.resumeNextProxyProbe(with: .reachable)
        await firstTask.value

        XCTAssertNil(controller.confirmedProxy)
        XCTAssertEqual(controller.proxyStatus, .fillIn)
        XCTAssertEqual(transport.currentStrategyKind, .system)

        // 2. 试连途中关闭代理开关 -> 旧试连返回 .reachable 必须被丢弃。
        let secondTask = controller.connectOrApplyProxy()
        XCTAssertEqual(controller.proxyStatus, .connecting)
        await prober.waitForSuspendedProxyProbe()

        controller.setProxyToggle(false)
        XCTAssertEqual(controller.mode, .system)

        prober.resumeNextProxyProbe(with: .reachable)
        await secondTask.value

        XCTAssertEqual(controller.mode, .system)
        XCTAssertNil(controller.confirmedProxy)
        XCTAssertEqual(transport.currentStrategyKind, .system)
    }

    @MainActor
    func testKeychainSaveFailurePreventsActivatingProxyRoute() async {
        let credentialStore = InMemoryProxyCredentialStore()
        credentialStore.setErrors(saveError: ProxyCredentialStoreError.keychainStatus(errSecAuthFailed))
        let prober = ControlledProber()
        prober.setImmediateProxyResult(.reachable)
        let transport = makeTestTransport()

        let controller = NetRouteController(
            capabilities: NetworkRouteCapabilities(allowsDirectECH: true, allowsProxy: true, showsLoginNetworkEntry: true),
            configStore: InMemoryNetRouteConfigStore(),
            credentialStore: credentialStore,
            directEngine: FakeDirectECHEngine(),
            prober: prober,
            transport: transport
        )

        controller.setProxyToggle(true)
        controller.updateProxyHost("127.0.0.1")
        controller.updateProxyPortText("1080")
        controller.setProxyAuthEnabled(true)
        controller.updateProxyUsername("alice")
        controller.updateProxyPassword("pw")

        await controller.connectOrApplyProxy().value

        XCTAssertNil(controller.confirmedProxy)
        XCTAssertEqual(transport.currentStrategyKind, .system)
        XCTAssertEqual(controller.lastStorageFailure, .storage)
        if case .unreachable = controller.proxyStatus {
            // Expected
        } else {
            XCTFail("Expected .unreachable when Keychain fails, got \(controller.proxyStatus)")
        }
    }

    // MARK: - Concurrent Connectivity Check & Stale Generation Cancellation

    @MainActor
    func testConnectivityCheckUpdatesEachHostIndependentlyAndDiscardsStaleRounds() async throws {
        let session = AccountSession(generation: 1, userId: 42, username: "alice", hasToken: true)
        let authReader = MutableDiagnosticAuthReader([
            .loggedIn(session: session, accessToken: "tok-live", webSession: .ready),
        ])
        let prober = ControlledProber()
        prober.setImmediateAuthResult(
            .loggedIn(token: .valid(statusCode: 200, latencyMs: 36), webSession: .ready),
            suspend: true
        )
        let controller = NetRouteController(
            capabilities: NetworkRouteCapabilities(allowsDirectECH: true, allowsProxy: true, showsLoginNetworkEntry: true),
            configStore: InMemoryNetRouteConfigStore(),
            credentialStore: InMemoryProxyCredentialStore(),
            directEngine: FakeDirectECHEngine(),
            prober: prober,
            transport: makeTestTransport(),
            authReader: authReader,
            wallClock: FixedAppClock(millis: 1_796_617_845_000)
        )

        let round1 = controller.runConnectivityCheck()
        XCTAssertTrue(controller.isCheckingConnectivity)
        for target in HostProbeTarget.allCases {
            XCTAssertEqual(controller.diagnosticState.siteState(for: target), .pending)
        }

        await prober.waitForSuspendedHostProbes(count: 4)

        // 先只完成 .api，触发挂起中的 checkAuth，其余三个仍在测。
        prober.resumeHostProbe(target: .api, with: .ok(statusCode: 200, latencyMs: 32))
        await prober.waitForSuspendedAuthCheck()

        // 启动新一轮检查（取消第 1 轮并递增 checkGeneration）。
        let round2 = controller.runConnectivityCheck()
        await prober.waitForSuspendedHostProbes(count: 7) // 3 remaining from round1 + 4 from round2

        // 放行第 1 轮剩余 3 个与第 1 轮 auth（用过期值）—— 绝不能污染第 2 轮。
        prober.resumeHostProbe(target: .main, with: .networkFailed(.timeout))
        prober.resumeHostProbe(target: .next, with: .networkFailed(.timeout))
        prober.resumeHostProbe(target: .image, with: .networkFailed(.timeout))
        prober.resumeNextAuthCheck(with: .loggedIn(token: .expired(statusCode: 401, latencyMs: 10), webSession: .ready))
        await round1.value

        // 放行第 2 轮 .api，确认渐进式 auth 在其余站点完成前先落入 .running。
        prober.resumeHostProbe(target: .api, with: .ok(statusCode: 200, latencyMs: 22))
        await prober.waitForSuspendedAuthCheck()
        prober.resumeNextAuthCheck(with: .loggedIn(token: .valid(statusCode: 200, latencyMs: 38), webSession: .ready))

        // 放行第 2 轮其余 3 个站点（.next 返回 502 局部异常）。
        prober.resumeHostProbe(target: .main, with: .ok(statusCode: 200, latencyMs: 11))
        prober.resumeHostProbe(target: .next, with: .serverError(statusCode: 502, latencyMs: 33))
        prober.resumeHostProbe(target: .image, with: .ok(statusCode: 200, latencyMs: 44))
        await round2.value

        XCTAssertFalse(controller.isCheckingConnectivity)
        XCTAssertTrue(controller.hasCompletedDiagnosticRound)
        guard case .completed(let completed) = controller.diagnosticState else {
            return XCTFail("Expected .completed diagnosticState, got \(controller.diagnosticState)")
        }
        XCTAssertEqual(completed.checkedAtMillis, 1_796_617_845_000)
        XCTAssertEqual(completed.sites[.main], .ok(statusCode: 200, latencyMs: 11))
        XCTAssertEqual(completed.sites[.api], .ok(statusCode: 200, latencyMs: 22))
        XCTAssertEqual(completed.sites[.next], .serverError(statusCode: 502, latencyMs: 33))
        XCTAssertEqual(completed.sites[.image], .ok(statusCode: 200, latencyMs: 44))
        XCTAssertEqual(completed.auth, .loggedIn(token: .valid(statusCode: 200, latencyMs: 38), webSession: .ready))
        XCTAssertEqual(completed.diagnosis.verdict, .partialServerError)
        XCTAssertEqual(completed.diagnosis.affectedSites, [.next])
        XCTAssertEqual(completed.diagnosis.statusCodes, [502])

        // 切换线路后上一轮诊断结论立即清空回 .idle。
        controller.confirmEnableDirect()
        XCTAssertFalse(controller.hasCompletedDiagnosticRound)
        XCTAssertEqual(controller.diagnosticState, .idle)

        // 账号登出/换号时同样清空诊断结论并重读本机登录态为 .guest。
        authReader.setSequence([.guest])
        await controller.refreshLocalAuthStatus().value
        XCTAssertEqual(controller.localAuthStatus, .guest)
    }

    @MainActor
    func testIsLikelyConnectivityFailureClassification() {
        let controller = NetRouteController(
            capabilities: NetworkRouteCapabilities(allowsDirectECH: true, allowsProxy: true, showsLoginNetworkEntry: true),
            configStore: InMemoryNetRouteConfigStore(),
            credentialStore: InMemoryProxyCredentialStore(),
            directEngine: FakeDirectECHEngine(),
            prober: ControlledProber(),
            transport: makeTestTransport()
        )

        XCTAssertTrue(controller.isLikelyConnectivityFailure(Failure.offline))
        XCTAssertTrue(controller.isLikelyConnectivityFailure(Failure.timeout))
        XCTAssertTrue(controller.isLikelyConnectivityFailure(Failure.interrupted))
        XCTAssertTrue(controller.isLikelyConnectivityFailure(URLError(.timedOut)))
        XCTAssertTrue(controller.isLikelyConnectivityFailure(URLError(.cannotConnectToHost)))
        XCTAssertTrue(controller.isLikelyConnectivityFailure(URLError(.networkConnectionLost)))
        XCTAssertTrue(controller.isLikelyConnectivityFailure(DirectECHError.echFailed("handshake")))

        XCTAssertFalse(controller.isLikelyConnectivityFailure(CancellationError()))
        XCTAssertFalse(controller.isLikelyConnectivityFailure(URLError(.cancelled)))
        XCTAssertFalse(controller.isLikelyConnectivityFailure(Failure.http(status: 401)))
        XCTAssertFalse(controller.isLikelyConnectivityFailure(Failure.badResponse))
        XCTAssertFalse(controller.isLikelyConnectivityFailure(Failure.rejected(.loginCredentialsWrong)))
        XCTAssertFalse(controller.isLikelyConnectivityFailure(DirectECHError.hostNotAllowed("other")))
    }

    @MainActor
    func testRouteSummaryTitleTruthfulnessAcrossProxyLifecycle() async {
        let prober = ControlledProber()
        prober.setImmediateProxyResult(.reachable)
        let transport = makeTestTransport()
        let controller = NetRouteController(
            capabilities: NetworkRouteCapabilities(allowsDirectECH: true, allowsProxy: true, showsLoginNetworkEntry: true),
            configStore: InMemoryNetRouteConfigStore(),
            credentialStore: InMemoryProxyCredentialStore(),
            directEngine: FakeDirectECHEngine(),
            prober: prober,
            transport: transport
        )

        // 默认为系统网络。
        XCTAssertFalse(controller.isProxyRouteActive)
        XCTAssertFalse(controller.snapshot.isProxyRouteActive)
        XCTAssertEqual(controller.routeSummaryTitle, "系统网络")

        // 刚打开代理开关且无已确认代理时，活跃流量仍走系统网络，摘要不得误报为 SOCKS5 代理。
        controller.setProxyToggle(true)
        XCTAssertEqual(controller.mode, .proxy)
        XCTAssertEqual(transport.currentStrategyKind, .system)
        XCTAssertFalse(controller.isProxyRouteActive)
        XCTAssertEqual(controller.routeSummaryTitle, "系统网络")

        // 填写未生效草稿并切换为 HTTP 类型，未点连接前仍应真实显示系统网络。
        controller.updateProxyKind(.http)
        controller.updateProxyHost("127.0.0.1")
        controller.updateProxyPortText("7890")
        XCTAssertFalse(controller.isProxyRouteActive)
        XCTAssertEqual(controller.routeSummaryTitle, "系统网络")

        // 连接成功后切换为已确认代理类型（HTTP 代理）。
        await controller.connectOrApplyProxy().value
        XCTAssertEqual(controller.proxyStatus, .connected)
        XCTAssertEqual(transport.currentStrategyKind, .proxy)
        XCTAssertTrue(controller.isProxyRouteActive)
        XCTAssertTrue(controller.snapshot.isProxyRouteActive)
        XCTAssertEqual(controller.routeSummaryTitle, "HTTP 代理")

        // 编辑草稿改选 SOCKS5 但尚未应用时，活跃路由仍是原 HTTP 代理。
        controller.updateProxyKind(.socks5)
        XCTAssertEqual(controller.proxyStatus, .changed)
        XCTAssertTrue(controller.isProxyRouteActive)
        XCTAssertEqual(controller.routeSummaryTitle, "HTTP 代理")

        // 应用 SOCKS5 成功后，摘要随之切到 SOCKS5 代理。
        await controller.connectOrApplyProxy().value
        XCTAssertEqual(controller.proxyStatus, .connected)
        XCTAssertTrue(controller.isProxyRouteActive)
        XCTAssertEqual(controller.routeSummaryTitle, "SOCKS5 代理")

        // 关闭代理开关立即回落系统网络。
        controller.setProxyToggle(false)
        XCTAssertFalse(controller.isProxyRouteActive)
        XCTAssertEqual(controller.routeSummaryTitle, "系统网络")

        // 启动恢复：持久化了需认证的已确认代理但钥匙串缺失凭据时，传输回落系统网络，摘要亦须为系统网络。
        let authProxy = ProxyConfig(kind: .http, host: "127.0.0.1", port: 8080, authEnabled: true)
        let missingCredsController = NetRouteController(
            capabilities: NetworkRouteCapabilities(allowsDirectECH: true, allowsProxy: true, showsLoginNetworkEntry: true),
            configStore: InMemoryNetRouteConfigStore(
                initial: NetRoutePersistedConfig(mode: .proxy, confirmedProxy: authProxy)
            ),
            credentialStore: InMemoryProxyCredentialStore(),
            directEngine: FakeDirectECHEngine(),
            prober: ControlledProber(),
            transport: makeTestTransport()
        )
        XCTAssertEqual(missingCredsController.mode, .proxy)
        XCTAssertNil(missingCredsController.activeProxyConfiguration)
        XCTAssertFalse(missingCredsController.isProxyRouteActive)
        XCTAssertEqual(missingCredsController.routeSummaryTitle, "系统网络")
    }

    @MainActor
    func testUpdateProxyHostStripsEmbeddedCredentialsBeforePersistingConfigFile() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ChogumiNetRouteHostSanitize-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let fileURL = tempDir.appendingPathComponent("netroute_config.json")
        let fileStore = FileNetRouteConfigStore(fileURL: fileURL)

        let controller = NetRouteController(
            capabilities: NetworkRouteCapabilities(allowsDirectECH: true, allowsProxy: true, showsLoginNetworkEntry: true),
            configStore: fileStore,
            credentialStore: InMemoryProxyCredentialStore(),
            directEngine: FakeDirectECHEngine(),
            prober: ControlledProber(),
            transport: makeTestTransport()
        )

        let pastedURL = "socks5://secretUser:secretPass@proxy.example.com:1080/path?q=1"
        controller.setProxyToggle(true)
        controller.updateProxyHost(pastedURL)

        // 实时编辑态文本字段保留用户输入直至失焦或提交，但落盘快照必须立即清洗内嵌凭据。
        XCTAssertEqual(controller.draft.host, pastedURL)

        let rawJSON = try String(contentsOf: fileURL, encoding: .utf8)
        XCTAssertFalse(rawJSON.contains("secretUser"))
        XCTAssertFalse(rawJSON.contains("secretPass"))
        XCTAssertTrue(rawJSON.contains("proxy.example.com"))

        let persisted = try fileStore.load()
        XCTAssertEqual(persisted.draftNonSecret?.host, "proxy.example.com")

        // 失焦前进程终止并冷启动恢复时，草稿仅恢复清洗后的安全主机。
        let restarted = NetRouteController(
            capabilities: NetworkRouteCapabilities(allowsDirectECH: true, allowsProxy: true, showsLoginNetworkEntry: true),
            configStore: fileStore,
            credentialStore: InMemoryProxyCredentialStore(),
            directEngine: FakeDirectECHEngine(),
            prober: ControlledProber(),
            transport: makeTestTransport()
        )
        XCTAssertEqual(restarted.draft.host, "proxy.example.com")
    }

    @MainActor
    func testConfigPersistenceFailureRollsBackKeychainAndPreservesConfirmedProxyAcrossBootstrap() async {
        let configStore = InMemoryNetRouteConfigStore()
        let credentialStore = InMemoryProxyCredentialStore()
        let prober = ControlledProber()
        prober.setImmediateProxyResult(.reachable)
        let transport = makeTestTransport()

        let controller = NetRouteController(
            capabilities: NetworkRouteCapabilities(allowsDirectECH: true, allowsProxy: true, showsLoginNetworkEntry: true),
            configStore: configStore,
            credentialStore: credentialStore,
            directEngine: FakeDirectECHEngine(),
            prober: prober,
            transport: transport
        )

        let proxyA = ProxyConfig(kind: .socks5, host: "192.168.1.10", port: 1080, authEnabled: true)
        let credsA = ProxyCredentials(username: "userA", password: "passA")

        controller.setProxyToggle(true)
        controller.updateProxyKind(.socks5)
        controller.updateProxyHost("192.168.1.10")
        controller.updateProxyPortText("1080")
        controller.setProxyAuthEnabled(true)
        controller.updateProxyUsername("userA")
        controller.updateProxyPassword("passA")
        await controller.connectOrApplyProxy().value

        XCTAssertEqual(controller.confirmedProxy, proxyA)
        XCTAssertEqual(credentialStore.storedCredentials, credsA)
        XCTAssertTrue(controller.isProxyRouteActive)

        // 子场景 1：应用带新凭据的候选代理 B，配置落盘失败时内存与钥匙串均须回滚至代理 A 与 (userA, passA)。
        controller.updateProxyKind(.http)
        controller.updateProxyHost("192.168.1.20")
        controller.updateProxyPortText("7890")
        controller.setProxyAuthEnabled(true)
        controller.updateProxyUsername("userB")
        controller.updateProxyPassword("passB")

        configStore.setErrors(saveError: Failure.storage)
        await controller.connectOrApplyProxy().value

        XCTAssertEqual(controller.confirmedProxy, proxyA)
        XCTAssertEqual(credentialStore.storedCredentials, credsA)
        XCTAssertEqual(controller.lastStorageFailure, .storage)
        XCTAssertEqual(controller.routeSummaryTitle, "SOCKS5 代理")
        XCTAssertEqual(controller.proxyStatus, .unreachable("无法保存代理配置，请重试"))

        configStore.setErrors(saveError: nil)
        let restartedAfterAuthUpdate = NetRouteController(
            capabilities: NetworkRouteCapabilities(allowsDirectECH: true, allowsProxy: true, showsLoginNetworkEntry: true),
            configStore: configStore,
            credentialStore: credentialStore,
            directEngine: FakeDirectECHEngine(),
            prober: prober,
            transport: makeTestTransport(),
            autoBootstrap: false
        )
        restartedAfterAuthUpdate.bootstrap()
        XCTAssertEqual(restartedAfterAuthUpdate.mode, .proxy)
        XCTAssertEqual(restartedAfterAuthUpdate.confirmedProxy, proxyA)
        XCTAssertTrue(restartedAfterAuthUpdate.isProxyRouteActive)
        XCTAssertEqual(restartedAfterAuthUpdate.routeSummaryTitle, "SOCKS5 代理")
        XCTAssertEqual(credentialStore.storedCredentials, credsA)
        restartedAfterAuthUpdate.revertProxyDraft()
        XCTAssertEqual(restartedAfterAuthUpdate.draft.host, "192.168.1.10")
        XCTAssertEqual(restartedAfterAuthUpdate.draft.portText, "1080")
        XCTAssertEqual(restartedAfterAuthUpdate.draft.username, "userA")
        XCTAssertEqual(restartedAfterAuthUpdate.draft.password, "passA")
        XCTAssertEqual(restartedAfterAuthUpdate.proxyStatus, .connected)

        // 子场景 2：应用关闭身份验证的候选代理 B，配置落盘失败时被删的钥匙串条目亦须恢复为 (userA, passA)。
        restartedAfterAuthUpdate.updateProxyKind(.http)
        restartedAfterAuthUpdate.updateProxyHost("192.168.1.30")
        restartedAfterAuthUpdate.updateProxyPortText("8080")
        restartedAfterAuthUpdate.setProxyAuthEnabled(false)

        configStore.setErrors(saveError: Failure.storage)
        await restartedAfterAuthUpdate.connectOrApplyProxy().value

        XCTAssertEqual(restartedAfterAuthUpdate.confirmedProxy, proxyA)
        XCTAssertEqual(credentialStore.storedCredentials, credsA)
        XCTAssertEqual(restartedAfterAuthUpdate.lastStorageFailure, .storage)
        XCTAssertEqual(restartedAfterAuthUpdate.routeSummaryTitle, "SOCKS5 代理")

        configStore.setErrors(saveError: nil)
        let restartedAfterAuthDisable = NetRouteController(
            capabilities: NetworkRouteCapabilities(allowsDirectECH: true, allowsProxy: true, showsLoginNetworkEntry: true),
            configStore: configStore,
            credentialStore: credentialStore,
            directEngine: FakeDirectECHEngine(),
            prober: prober,
            transport: makeTestTransport(),
            autoBootstrap: false
        )
        restartedAfterAuthDisable.bootstrap()
        XCTAssertEqual(restartedAfterAuthDisable.mode, .proxy)
        XCTAssertEqual(restartedAfterAuthDisable.confirmedProxy, proxyA)
        XCTAssertTrue(restartedAfterAuthDisable.isProxyRouteActive)
        XCTAssertEqual(restartedAfterAuthDisable.routeSummaryTitle, "SOCKS5 代理")
        restartedAfterAuthDisable.revertProxyDraft()
        XCTAssertEqual(restartedAfterAuthDisable.draft.username, "userA")
        XCTAssertEqual(restartedAfterAuthDisable.draft.password, "passA")
        XCTAssertEqual(restartedAfterAuthDisable.proxyStatus, .connected)

        // 子场景 3：无历史已确认代理时首次启用认证代理失败落盘，须清除刚写入的新钥匙串条目。
        let freshConfigStore = InMemoryNetRouteConfigStore()
        let freshCredentialStore = InMemoryProxyCredentialStore()
        let freshController = NetRouteController(
            capabilities: NetworkRouteCapabilities(allowsDirectECH: true, allowsProxy: true, showsLoginNetworkEntry: true),
            configStore: freshConfigStore,
            credentialStore: freshCredentialStore,
            directEngine: FakeDirectECHEngine(),
            prober: prober,
            transport: makeTestTransport()
        )
        freshController.setProxyToggle(true)
        freshController.updateProxyHost("192.168.1.40")
        freshController.updateProxyPortText("1080")
        freshController.setProxyAuthEnabled(true)
        freshController.updateProxyUsername("userFresh")
        freshController.updateProxyPassword("passFresh")
        freshConfigStore.setErrors(saveError: Failure.storage)
        await freshController.connectOrApplyProxy().value

        XCTAssertNil(freshController.confirmedProxy)
        XCTAssertNil(freshCredentialStore.storedCredentials)
        XCTAssertEqual(freshController.lastStorageFailure, .storage)
    }

    // MARK: - SingleShotContinuationBox & Local Network Early Cancellation Regression

    func testSingleShotContinuationBoxHandlesFinishBeforeRegisterRegisterBeforeFinishAndDoubleFinish() async {
        // 1. finish(false) 先于 register(continuation) 到达，且重复调用 finish。
        let earlyCleanupCount = Mutex<Int>(0)
        let earlyBox = SingleShotContinuationBox<Bool>(onCleanup: {
            earlyCleanupCount.withLock { $0 += 1 }
        })
        XCTAssertFalse(earlyBox.isCompleted)
        XCTAssertTrue(earlyBox.finish(false))
        XCTAssertTrue(earlyBox.isCompleted)
        XCTAssertFalse(earlyBox.finish(true))
        XCTAssertEqual(earlyCleanupCount.withLock { $0 }, 1)

        let earlyResult = await withCheckedContinuation { continuation in
            let registered = earlyBox.register(continuation)
            XCTAssertFalse(registered)
        }
        XCTAssertFalse(earlyResult)
        XCTAssertFalse(earlyBox.finish(true))
        XCTAssertEqual(earlyCleanupCount.withLock { $0 }, 1)

        // 2. register(continuation) 先于 finish(true) 到达，且随后重复调用 finish。
        let normalCleanupCount = Mutex<Int>(0)
        let normalBox = SingleShotContinuationBox<Bool>(onCleanup: {
            normalCleanupCount.withLock { $0 += 1 }
        })
        let normalResult = await withCheckedContinuation { continuation in
            let registered = normalBox.register(continuation)
            XCTAssertTrue(registered)
            XCTAssertFalse(normalBox.isCompleted)
            XCTAssertTrue(normalBox.finish(true))
            XCTAssertTrue(normalBox.isCompleted)
            XCTAssertFalse(normalBox.finish(false))
        }
        XCTAssertTrue(normalResult)
        XCTAssertFalse(normalBox.finish(false))
        XCTAssertEqual(normalCleanupCount.withLock { $0 }, 1)

        // 3. 并发竞态压力测试：register 与多次 finish 在多任务间随机交错，确保零挂起、零双重恢复、清理恰好一次。
        for iteration in 0..<64 {
            let cleanupCount = Mutex<Int>(0)
            let raceBox = SingleShotContinuationBox<Int>(onCleanup: {
                cleanupCount.withLock { $0 += 1 }
            })
            let expectedValues: Set<Int> = [1, 2, 3]
            let resolvedValue = await withTaskGroup(of: Int?.self, returning: Int?.self) { group in
                if iteration.isMultiple(of: 2) {
                    group.addTask {
                        _ = raceBox.finish(1)
                        return nil
                    }
                    group.addTask {
                        await withCheckedContinuation { continuation in
                            raceBox.register(continuation)
                        }
                    }
                } else {
                    group.addTask {
                        await withCheckedContinuation { continuation in
                            raceBox.register(continuation)
                        }
                    }
                    group.addTask {
                        _ = raceBox.finish(2)
                        return nil
                    }
                }
                group.addTask {
                    _ = raceBox.finish(3)
                    return nil
                }

                var result: Int?
                for await value in group {
                    if let value {
                        result = value
                    }
                }
                return result
            }
            XCTAssertNotNil(resolvedValue)
            if let resolvedValue {
                XCTAssertTrue(expectedValues.contains(resolvedValue))
            }
            XCTAssertEqual(cleanupCount.withLock { $0 }, 1)
        }
    }

    func testLocalNetworkDenialCheckerAlreadyCancelledTaskReturnsImmediately() async {
        let checker = NWLocalNetworkDenialChecker(checkTimeoutSeconds: 60)
        let lanProxy = ProxyConfig(kind: .socks5, host: "192.168.1.10", port: 1080)

        for _ in 0..<8 {
            let gate = DeterministicGate()
            let task = Task<Bool, Never> {
                await gate.enterAndWait()
                XCTAssertTrue(Task.isCancelled)
                return await checker.isLocalNetworkDenied(for: lanProxy)
            }

            await gate.waitUntilEntered()
            task.cancel()
            gate.release()

            let denied = await task.value
            XCTAssertFalse(denied)
        }
    }

    func testProbeProxyCancelledJustBeforeLocalNetworkDiagnosisFinishesImmediately() async {
        final class GatedLocalNetworkChecker: LocalNetworkDenialChecking {
            let gate: DeterministicGate
            let inner: NWLocalNetworkDenialChecker

            init(gate: DeterministicGate, inner: NWLocalNetworkDenialChecker) {
                self.gate = gate
                self.inner = inner
            }

            func isLocalNetworkDenied(for config: ProxyConfig) async -> Bool {
                await gate.enterAndWait()
                return await inner.isLocalNetworkDenied(for: config)
            }
        }

        let gate = DeterministicGate()
        let prober = DefaultNetRouteProber(
            localNetworkDenialChecker: GatedLocalNetworkChecker(
                gate: gate,
                inner: NWLocalNetworkDenialChecker(checkTimeoutSeconds: 60)
            ),
            proxyExecutor: { _, _, _ in
                throw URLError(.cannotConnectToHost)
            }
        )
        let lanProxy = ProxyConfig(kind: .socks5, host: "192.168.1.10", port: 1080)

        let task = Task<ProxyProbeResult, Never> {
            await prober.probeProxy(lanProxy, credentials: nil)
        }

        await gate.waitUntilEntered()
        task.cancel()
        gate.release()

        let result = await task.value
        XCTAssertEqual(result, .unreachable("已取消"))
    }
}
