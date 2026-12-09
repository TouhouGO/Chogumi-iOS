import ChogumiModel
import ChogumiNetwork
import Foundation
import Network

/// 代理试连探测结果。
public enum ProxyProbeResult: Sendable, Equatable {
    case reachable
    case noLocalNetwork
    case unreachable(String)
}

/// 单调时钟抽象（用于连通性延迟测量，避免单测依赖真实挂钟或等待）。
public protocol ProbeClock: Sendable {
    func nowNanoseconds() -> UInt64
}

/// 基于 `ContinuousClock` 的生产单调时钟。
public struct ContinuousProbeClock: ProbeClock {
    private let startInstant = ContinuousClock.now

    public init() {}

    public func nowNanoseconds() -> UInt64 {
        let duration = startInstant.duration(to: ContinuousClock.now)
        let (seconds, attoseconds) = duration.components
        let secNanos = UInt64(max(0, seconds)) &* 1_000_000_000
        let subSecNanos = UInt64(max(0, attoseconds)) / 1_000_000_000
        return secNanos &+ subSecNanos
    }
}

/// 检测局域网代理是否因系统拒绝局域网权限而无法连通的诊断接口。
public protocol LocalNetworkDenialChecking: Sendable {
    func isLocalNetworkDenied(for config: ProxyConfig) async -> Bool
}

/// 由 `NSLock` 保护的单次恢复续体状态机。
///
/// 显式区分 `waiting`、`registered`、`completedBeforeRegister` 与 `resumed` 四个状态，
/// 无论 `finish(_:)` 先于还是后于 `register(_:)` 到达，或被多次并发调用，
/// 均确保清理动作至多执行一次且续体在锁外恰好恢复一次，避免早到取消挂起与双重恢复。
internal final class SingleShotContinuationBox<Value: Sendable>: @unchecked Sendable {
    private enum State {
        case waiting
        case registered(CheckedContinuation<Value, Never>)
        case completedBeforeRegister(Value)
        case resumed
    }

    private enum RegisterAction {
        case stored
        case resumeImmediately(Value, cleanup: (@Sendable () -> Void)?)
        case ignored
    }

    private enum FinishAction {
        case storedBeforeRegister(cleanup: (@Sendable () -> Void)?)
        case resume(CheckedContinuation<Value, Never>, Value, cleanup: (@Sendable () -> Void)?)
        case ignored
    }

    private let lock = NSLock()
    private var state: State = .waiting
    private var cleanupHandler: (@Sendable () -> Void)?

    internal init(onCleanup: (@Sendable () -> Void)? = nil) {
        self.cleanupHandler = onCleanup
    }

    /// 是否已收到完成结果（包含早于 `register(_:)` 到达的完成事件）。
    internal var isCompleted: Bool {
        lock.withLock {
            switch state {
            case .waiting, .registered:
                false
            case .completedBeforeRegister, .resumed:
                true
            }
        }
    }

    /// 注册待恢复续体。
    /// - Returns: 若首次注册且尚无完成结果返回 `true`（调用方可启动探测资源）；
    ///   若已完成则在锁外立即执行清理与恢复并返回 `false`（调用方应跳过启动）。
    @discardableResult
    internal func register(_ continuation: CheckedContinuation<Value, Never>) -> Bool {
        let action: RegisterAction = lock.withLock {
            switch state {
            case .waiting:
                state = .registered(continuation)
                return .stored

            case .completedBeforeRegister(let value):
                state = .resumed
                let cleanup = cleanupHandler
                cleanupHandler = nil
                return .resumeImmediately(value, cleanup: cleanup)

            case .registered, .resumed:
                return .ignored
            }
        }

        switch action {
        case .stored:
            return true
        case .resumeImmediately(let value, let cleanup):
            cleanup?()
            continuation.resume(returning: value)
            return false
        case .ignored:
            return false
        }
    }

    /// 以 `value` 完成本次等待；仅首次调用生效，后续调用为幂等空操作。
    /// - Returns: 若本次调用为首次完成的胜出者则返回 `true`，否则返回 `false`。
    @discardableResult
    internal func finish(_ value: Value) -> Bool {
        let action: FinishAction = lock.withLock {
            switch state {
            case .waiting:
                state = .completedBeforeRegister(value)
                let cleanup = cleanupHandler
                cleanupHandler = nil
                return .storedBeforeRegister(cleanup: cleanup)

            case .registered(let continuation):
                state = .resumed
                let cleanup = cleanupHandler
                cleanupHandler = nil
                return .resume(continuation, value, cleanup: cleanup)

            case .completedBeforeRegister, .resumed:
                return .ignored
            }
        }

        switch action {
        case .storedBeforeRegister(let cleanup):
            cleanup?()
            return true
        case .resume(let continuation, let resolvedValue, let cleanup):
            cleanup?()
            continuation.resume(returning: resolvedValue)
            return true
        case .ignored:
            return false
        }
    }
}

/// 基于 `Network.framework` (`NWConnection` / `NWPath.UnsatisfiedReason.localNetworkDenied`) 的局域网权限拒诊器。
public final class NWLocalNetworkDenialChecker: LocalNetworkDenialChecking {
    private final class ProbeResources: @unchecked Sendable {
        var connection: NWConnection?
        var timeoutWorkItem: DispatchWorkItem?
        var cleanedUp = false

        func cleanupOnQueue() {
            guard !cleanedUp else { return }
            cleanedUp = true
            timeoutWorkItem?.cancel()
            timeoutWorkItem = nil
            connection?.pathUpdateHandler = nil
            connection?.stateUpdateHandler = nil
            connection?.forceCancel()
            connection = nil
        }
    }

    private let checkTimeoutSeconds: TimeInterval

    public init(checkTimeoutSeconds: TimeInterval = 0.4) {
        self.checkTimeoutSeconds = checkTimeoutSeconds
    }

    public func isLocalNetworkDenied(for config: ProxyConfig) async -> Bool {
        guard LocalNetworkAddressClassifier.mayRequireLocalNetworkPermission(config.host) else {
            return false
        }
        let hostString = ProxyDraft.sanitizeHost(config.host)
        guard !hostString.isEmpty,
              (1...65535).contains(config.port),
              let port = NWEndpoint.Port(rawValue: UInt16(config.port)) else {
            return false
        }

        let endpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(hostString), port: port)
        let queue = DispatchQueue(label: "io.github.touhougo.chogumi.netroute.lancheck")
        let timeout = max(0, checkTimeoutSeconds)
        let resources = ProbeResources()
        let box = SingleShotContinuationBox<Bool>(onCleanup: {
            queue.async {
                resources.cleanupOnQueue()
            }
        })

        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard box.register(continuation) else {
                    return
                }
                queue.async {
                    guard !resources.cleanedUp, !box.isCompleted else {
                        resources.cleanupOnQueue()
                        return
                    }

                    let connection = NWConnection(to: endpoint, using: .tcp)
                    resources.connection = connection

                    let workItem = DispatchWorkItem {
                        guard !resources.cleanedUp, let currentConnection = resources.connection else {
                            box.finish(false)
                            return
                        }
                        let denied = currentConnection.currentPath?.status == .unsatisfied
                            && currentConnection.currentPath?.unsatisfiedReason == .localNetworkDenied
                        box.finish(denied)
                    }
                    resources.timeoutWorkItem = workItem
                    queue.asyncAfter(deadline: .now() + timeout, execute: workItem)

                    connection.pathUpdateHandler = { path in
                        if path.status == .unsatisfied && path.unsatisfiedReason == .localNetworkDenied {
                            box.finish(true)
                        }
                    }

                    connection.stateUpdateHandler = { state in
                        switch state {
                        case .ready:
                            box.finish(false)
                        case .waiting:
                            if resources.connection?.currentPath?.status == .unsatisfied,
                               resources.connection?.currentPath?.unsatisfiedReason == .localNetworkDenied {
                                box.finish(true)
                            }
                        case .failed:
                            let denied = resources.connection?.currentPath?.status == .unsatisfied
                                && resources.connection?.currentPath?.unsatisfiedReason == .localNetworkDenied
                            box.finish(denied)
                        case .cancelled:
                            box.finish(false)
                        case .setup, .preparing:
                            break
                        @unknown default:
                            break
                        }
                    }

                    connection.start(queue: queue)
                }
            }
        } onCancel: {
            box.finish(false)
        }
    }
}

/// 代理试连、四站点分层探测与只读登录态核对协议。
public protocol NetRouteProbing: Sendable {
    func probeProxy(_ config: ProxyConfig, credentials: ProxyCredentials?) async -> ProxyProbeResult
    func probeSite(_ target: HostProbeTarget, transport: any HTTPTransport) async -> SiteProbeResult
    func checkAuth(
        apiResult: SiteProbeResult,
        transport: any HTTPTransport,
        authReader: any DiagnosticAuthReading
    ) async -> AuthCheckResult
}

/// 候选代理单次探测执行闭包，便于单元测试确定性注入结果。
public typealias ProxyProbeExecutor = @Sendable (
    _ proxyConfiguration: ProxyConfiguration,
    _ request: URLRequest,
    _ timeoutSeconds: TimeInterval
) async throws -> (Data, HTTPURLResponse)

/// 默认生产探测器。
///
/// - `probeProxy`: 为候选代理创建一次性临时 `URLSession`（`allowFailover = false`、禁重定向、8 秒超时），
///   发出 `HEAD https://bgm.tv/`，收到任意 HTTP 响应即判定连通；结束后立即调用 `finishTasksAndInvalidate()`。
///   若局域网代理连接失败，进一步检查 `NWPath.UnsatisfiedReason.localNetworkDenied`。
/// - `probeSite`: 经当前激活线路（若为 `RoutingHTTPTransport` 则走无连接池复用的真实探测通道）发送经线上实测的只读端点，
///   携带应用 `User-Agent`、禁用跳转，按真实 HTTP 状态码与连接阶段返回 `SiteProbeResult`。
/// - `checkAuth`: 仅在已登录且 `api.bgm.tv` 探测返回 `.ok` 时，发一次裸 `GET https://api.bgm.tv/v0/me`
///   （不经业务 `APIClient`、401/403/5xx 绝不触发刷新或清理会话），并在返回后重读核对 `(session, accessToken)` 处理在途令牌轮换。
public final class DefaultNetRouteProber: NetRouteProbing {
    public static let defaultProbeTimeoutSeconds: TimeInterval = 8
    public static let authCheckURL = URL(string: "https://api.bgm.tv/v0/me")!
    public static let maxAuthProbeAttempts = 2

    private let probeTimeoutSeconds: TimeInterval
    private let userAgent: String
    private let clock: any ProbeClock
    private let localNetworkDenialChecker: any LocalNetworkDenialChecking
    private let proxyExecutor: ProxyProbeExecutor

    public init(
        probeTimeoutSeconds: TimeInterval = DefaultNetRouteProber.defaultProbeTimeoutSeconds,
        userAgent: String = NetworkConstants.apiUserAgent(appVersion: "0.1.0"),
        clock: any ProbeClock = ContinuousProbeClock(),
        localNetworkDenialChecker: any LocalNetworkDenialChecking = NWLocalNetworkDenialChecker(),
        proxyExecutor: @escaping ProxyProbeExecutor = DefaultNetRouteProber.defaultProxyExecutor
    ) {
        self.probeTimeoutSeconds = probeTimeoutSeconds
        let trimmedUA = userAgent.trimmingCharacters(in: .whitespacesAndNewlines)
        self.userAgent = trimmedUA.isEmpty ? NetworkConstants.apiUserAgent(appVersion: "0.1.0") : trimmedUA
        self.clock = clock
        self.localNetworkDenialChecker = localNetworkDenialChecker
        self.proxyExecutor = proxyExecutor
    }

    public static func defaultProxyExecutor(
        proxyConfiguration: ProxyConfiguration,
        request: URLRequest,
        timeoutSeconds: TimeInterval
    ) async throws -> (Data, HTTPURLResponse) {
        let sessionConfig = URLSessionConfiguration.ephemeral
        sessionConfig.urlCache = nil
        sessionConfig.requestCachePolicy = .reloadIgnoringLocalCacheData
        sessionConfig.httpShouldSetCookies = false
        sessionConfig.httpCookieAcceptPolicy = .never
        sessionConfig.httpMaximumConnectionsPerHost = 1
        sessionConfig.timeoutIntervalForRequest = timeoutSeconds
        sessionConfig.timeoutIntervalForResource = timeoutSeconds
        sessionConfig.proxyConfigurations = [proxyConfiguration]

        let delegate = NoRedirectSessionDelegate()
        let session = URLSession(configuration: sessionConfig, delegate: delegate, delegateQueue: nil)
        defer {
            session.finishTasksAndInvalidate()
        }

        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw Failure.badResponse
        }
        return (data, httpResponse)
    }

    public func probeProxy(_ config: ProxyConfig, credentials: ProxyCredentials?) async -> ProxyProbeResult {
        guard let proxyConfiguration = ProxyConfigurationBuilder.makeConfiguration(
            for: config,
            credentials: credentials
        ) else {
            return .unreachable("代理地址或端口无效")
        }

        var request = URLRequest(url: HostProbeTarget.main.probeURL)
        request.httpMethod = "HEAD"
        request.setExplicitTimeoutInterval(probeTimeoutSeconds)
        request.setValue(NetworkConstants.webUserAgent, forHTTPHeaderField: "User-Agent")

        do {
            _ = try await proxyExecutor(proxyConfiguration, request, probeTimeoutSeconds)
            return .reachable
        } catch {
            if Task.isCancelled || error is CancellationError {
                return .unreachable("已取消")
            }
            if LocalNetworkAddressClassifier.mayRequireLocalNetworkPermission(config.host) {
                if await localNetworkDenialChecker.isLocalNetworkDenied(for: config) {
                    return .noLocalNetwork
                }
                if Task.isCancelled {
                    return .unreachable("已取消")
                }
            }
            return .unreachable(Self.proxyFailureMessage(for: error))
        }
    }

    public func probeSite(_ target: HostProbeTarget, transport: any HTTPTransport) async -> SiteProbeResult {
        var request = URLRequest(url: target.probeURL)
        request.httpMethod = target.probeMethod
        request.setExplicitTimeoutInterval(probeTimeoutSeconds)
        if request.value(forHTTPHeaderField: "User-Agent") == nil {
            request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        }

        let startNanos = clock.nowNanoseconds()
        do {
            let (_, response) = try await performSingleProbeRequest(request, transport: transport)
            let latencyMs = elapsedMilliseconds(since: startNanos)
            return classifyProbeHttpStatus(statusCode: response.statusCode, latencyMs: latencyMs)
        } catch {
            return .networkFailed(classifyProbeFailure(error))
        }
    }

    public func checkAuth(
        apiResult: SiteProbeResult,
        transport: any HTTPTransport,
        authReader: any DiagnosticAuthReading
    ) async -> AuthCheckResult {
        var currentSession: AccountSession
        var currentToken: String
        let initialWebSession: WebSessionStatus

        switch await authReader.readLocalSnapshot() {
        case .guest:
            return .guest
        case .storageError:
            return .storageError
        case .loggedIn(let session, let accessToken, let webSession):
            currentSession = session
            currentToken = accessToken
            initialWebSession = webSession
        }

        guard case .ok = apiResult else {
            return .loggedIn(
                token: .skipped(apiResult: apiResult),
                webSession: initialWebSession
            )
        }

        // 请求返回后重读本机凭据快照同时核对 `(session, accessToken)`：
        // `TokenStore.refreshSession` 在同一 `AccountSession` 内轮换令牌，若仅校验 `session` 会把并发刷新前旧令牌的 401 误报为已失效；
        // 同一会话换了新令牌时只读复核一次（上限两次），换号或连续轮换则回落本机 `.localPresent`。
        for attempt in 0..<Self.maxAuthProbeAttempts {
            var request = URLRequest(url: Self.authCheckURL)
            request.httpMethod = "GET"
            request.setExplicitTimeoutInterval(probeTimeoutSeconds)
            request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
            request.setValue("Bearer \(currentToken)", forHTTPHeaderField: "Authorization")

            let startNanos = clock.nowNanoseconds()
            let tokenStatus: TokenCheckStatus
            do {
                let (_, response) = try await performSingleProbeRequest(request, transport: transport)
                let latencyMs = elapsedMilliseconds(since: startNanos)
                tokenStatus = classifyAuthHttpStatus(statusCode: response.statusCode, latencyMs: latencyMs)
            } catch {
                tokenStatus = .error(statusCode: nil, failureReason: classifyProbeFailure(error))
            }

            switch await authReader.readLocalSnapshot() {
            case .guest:
                return .guest
            case .storageError:
                return .storageError
            case .loggedIn(let latestSession, let latestToken, let latestWebSession):
                if latestSession == currentSession && latestToken == currentToken {
                    return .loggedIn(token: tokenStatus, webSession: latestWebSession)
                }
                if latestSession != currentSession || attempt + 1 >= Self.maxAuthProbeAttempts {
                    return .loggedIn(token: .localPresent, webSession: latestWebSession)
                }
                currentSession = latestSession
                currentToken = latestToken
            }
        }

        switch await authReader.readLocalSnapshot() {
        case .guest:
            return .guest
        case .storageError:
            return .storageError
        case .loggedIn(_, _, let webSession):
            return .loggedIn(token: .localPresent, webSession: webSession)
        }
    }

    private func performSingleProbeRequest(
        _ request: URLRequest,
        transport: any HTTPTransport
    ) async throws -> (Data, HTTPURLResponse) {
        if let routingTransport = transport as? RoutingHTTPTransport {
            return try await routingTransport.performUnpooledProbe(request, timeoutSeconds: probeTimeoutSeconds)
        }
        return try await transport.perform(request, followRedirects: false)
    }

    private func elapsedMilliseconds(since startNanos: UInt64) -> Int {
        let endNanos = clock.nowNanoseconds()
        let elapsedNanos = endNanos >= startNanos ? (endNanos - startNanos) : 0
        return Int(elapsedNanos / 1_000_000)
    }

    private static func proxyFailureMessage(for error: any Error) -> String {
        if let urlError = error as? URLError {
            switch urlError.code {
            case .timedOut:
                return "连接超时，检查地址、端口和代理软件"
            case .userAuthenticationRequired:
                return "代理身份验证失败，请核对用户名和密码"
            default:
                return "连不上，检查地址、端口和代理软件"
            }
        }
        return "连不上，检查地址、端口和代理软件"
    }
}
