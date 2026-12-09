import ChogumiModel
import ChogumiNetwork
import Foundation
import Network
import Synchronization

/// 禁止 `URLSession` 自动跟随 HTTP 跳转并记录连接是否已进入 TLS 握手的内部代理；所有跳转统一由 `RoutingHTTPTransport` 逐跳执行。
final class NoRedirectSessionDelegate: NSObject, URLSessionTaskDelegate, Sendable {
    private let reachedTLSFlag = Mutex<Bool>(false)

    var reachedTLS: Bool {
        reachedTLSFlag.withLock { $0 }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? {
        nil
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didFinishCollecting metrics: URLSessionTaskMetrics
    ) {
        if metrics.transactionMetrics.contains(where: { $0.secureConnectionStartDate != nil }) {
            reachedTLSFlag.withLock { $0 = true }
        }
    }
}

/// 设备网络路径变更监听抽象（生产由 `NWPathChangeObserver` 实现，测试可注入确定性触发器）。
public protocol NetworkPathObserving: Sendable {
    func start(onPathChange: @escaping @Sendable () -> Void)
    func cancel()
}

/// 基于 `NWPathMonitor` 的网络路径监听器；跳过启动首拍，仅在路径指纹真实变化时回调。
public final class NWPathChangeObserver: NetworkPathObserving, @unchecked Sendable {
    private struct PathFingerprint: Equatable {
        let status: NWPath.Status
        let interfaceNames: [String]
        let isExpensive: Bool
        let isConstrained: Bool

        init(_ path: NWPath) {
            self.status = path.status
            self.interfaceNames = path.availableInterfaces.map(\.name).sorted()
            self.isExpensive = path.isExpensive
            self.isConstrained = path.isConstrained
        }
    }

    private let queue = DispatchQueue(label: "io.github.touhougo.chogumi.netroute.pathmonitor")
    private let lock = Mutex<Void>(())
    private var monitor: NWPathMonitor?
    private var lastFingerprint: PathFingerprint?

    public init() {}

    deinit {
        cancel()
    }

    public func start(onPathChange: @escaping @Sendable () -> Void) {
        lock.withLock { _ in
            monitor?.cancel()
            lastFingerprint = nil
            let newMonitor = NWPathMonitor()
            newMonitor.pathUpdateHandler = { [weak self] path in
                guard let self else { return }
                let fingerprint = PathFingerprint(path)
                let changed: Bool = self.lock.withLock { _ in
                    defer { self.lastFingerprint = fingerprint }
                    guard let previous = self.lastFingerprint else {
                        return false
                    }
                    return previous != fingerprint
                }
                if changed {
                    onPathChange()
                }
            }
            monitor = newMonitor
            newMonitor.start(queue: queue)
        }
    }

    public func cancel() {
        lock.withLock { _ in
            monitor?.cancel()
            monitor = nil
            lastFingerprint = nil
        }
    }
}

/// 单跳底层 HTTP 执行器抽象（永不自行跟随重定向），便于在测试中替换真实 `URLSession`。
public protocol SingleHopHTTPExecutor: Sendable {
    /// 执行单跳请求。`timeoutSeconds` 为 `nil` 时不改写 `request.timeoutInterval`，
    /// 保留单请求显式超时与底层 `URLSessionConfiguration.timeoutIntervalForRequest` 的原生优先级。
    func executeSingleHop(_ request: URLRequest, timeoutSeconds: TimeInterval?) async throws -> (Data, HTTPURLResponse)

    /// 执行单跳流式文件下载（永不自行跟随重定向）。
    func streamSingleHop(
        _ request: URLRequest,
        options: HTTPFileDownloadOptions,
        onResponse: @escaping @Sendable (HTTPURLResponse, Int64?) -> Void,
        onChunk: @escaping @Sendable (Data) throws -> Void
    ) async throws -> HTTPStreamHopOutcome

    func finishTasksAndInvalidate()
}

public extension SingleHopHTTPExecutor {
    func streamSingleHop(
        _ request: URLRequest,
        options: HTTPFileDownloadOptions,
        onResponse: @escaping @Sendable (HTTPURLResponse, Int64?) -> Void,
        onChunk: @escaping @Sendable (Data) throws -> Void
    ) async throws -> HTTPStreamHopOutcome {
        let sanitized = HTTPStreamSingleHopRunner.sanitizedCredentialFreeRequest(
            from: request,
            stallTimeoutSeconds: options.stallTimeoutSeconds
        )
        let (data, response) = try await executeSingleHop(sanitized, timeoutSeconds: options.stallTimeoutSeconds)
        if HTTPStreamSingleHopRunner.isRedirectStatusCode(response.statusCode) {
            return .redirect(response)
        }
        guard (200...299).contains(response.statusCode) else {
            throw HTTPStatusError(statusCode: response.statusCode, body: data)
        }
        let totalBytes = HTTPStreamSingleHopRunner.expectedPositiveTotalBytes(from: response)
        onResponse(response, totalBytes)
        try HTTPStreamSingleHopRunner.deliverBufferedChunks(
            from: data,
            chunkSizeBytes: options.chunkSizeBytes,
            onChunk: onChunk
        )
        return .completed(response)
    }
}

/// 基于独立非重定向 `URLSession` 的单跳执行器。
public final class URLSessionSingleHopExecutor: SingleHopHTTPExecutor {
    private let session: URLSession
    private let delegate: NoRedirectSessionDelegate
    private let baseConfiguration: URLSessionConfiguration
    private let usesProxy: Bool

    public init(configuration: URLSessionConfiguration) {
        let delegate = NoRedirectSessionDelegate()
        let baseCopy = (configuration.copy() as? URLSessionConfiguration) ?? configuration
        self.delegate = delegate
        self.baseConfiguration = baseCopy
        self.usesProxy = !configuration.proxyConfigurations.isEmpty
        self.session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
    }

    public func executeSingleHop(_ request: URLRequest, timeoutSeconds: TimeInterval?) async throws -> (Data, HTTPURLResponse) {
        let effectiveRequest: URLRequest
        if let timeoutSeconds {
            var overridden = request
            overridden.timeoutInterval = timeoutSeconds
            effectiveRequest = overridden
        } else {
            effectiveRequest = request
        }
        do {
            let (data, response) = try await session.data(for: effectiveRequest)
            guard let httpResponse = response as? HTTPURLResponse else {
                throw Failure.badResponse
            }
            return (data, httpResponse)
        } catch let urlError as URLError where usesProxy {
            throw NetRouteDiagnosticUserInfo.tagging(
                urlError,
                usedProxy: true,
                reachedTLS: delegate.reachedTLS
            )
        }
    }

    public func streamSingleHop(
        _ request: URLRequest,
        options: HTTPFileDownloadOptions,
        onResponse: @escaping @Sendable (HTTPURLResponse, Int64?) -> Void,
        onChunk: @escaping @Sendable (Data) throws -> Void
    ) async throws -> HTTPStreamHopOutcome {
        try await HTTPStreamSingleHopRunner.runSingleHop(
            request: request,
            baseConfiguration: baseConfiguration,
            options: options,
            onResponse: onResponse,
            onChunk: onChunk
        )
    }

    public func finishTasksAndInvalidate() {
        session.finishTasksAndInvalidate()
    }
}

/// 工厂闭包类型：按可选代理配置与超时参数创建单跳执行器。
public typealias SingleHopExecutorFactory = @Sendable (
    _ proxyConfiguration: ProxyConfiguration?,
    _ configuration: NetworkTransportConfiguration,
    _ sessionConfigurers: [any NetworkSessionConfiguring]
) -> any SingleHopHTTPExecutor

/// 应用路由策略（由 `NetRouteController` 原子切换，影响后续新发出的请求）。
public enum ActiveRouteStrategy: Sendable {
    case system
    case proxy(config: ProxyConfig, configuration: ProxyConfiguration)
    case proxyUnavailable
    case direct(engine: any DirectECHEngine)
    case directUnavailable(reason: String)
}

/// 统一动态路由传输层，同时实现 `HTTPTransport` 与 `NetworkTransportFactory`。
///
/// 核心不变式：
/// 1. 每次进入 `perform(_:followRedirects:)` 时仅捕获一次不可变 `RouteDecision`，
///    线路热切换期间在途请求（含完整重定向链）继续在原路由上平稳收尾，
///    旧代理 `URLSession` 待全部在途逻辑请求结束后再执行 `finishTasksAndInvalidate()`。
/// 2. 所有底层会话与直连引擎均单跳执行，重定向由本层逐跳完成（最多 10 跳），
///    跨源跳转自动剥离 `Authorization` 与 `Cookie`，并在外部站跳入 `bgm.tv` 时继续沿用直连策略。
/// 3. 架构上在 `RouteDecision` 预留统一策略分派点，便于未来接入其他线路策略而无需改动业务调用方。
public final class RoutingHTTPTransport: HTTPTransport, HTTPFileDownloadTransport, NetworkTransportFactory {
    public static let maxRedirects = 10

    /// 代理单跳执行器的逻辑请求租约包装：在执行器退场后延后调用 `finishTasksAndInvalidate()`，
    /// 直至全部捕获它的在途逻辑请求（含完整重定向链）结束或取消。
    private final class RetireableExecutorBox: Sendable {
        private struct LifetimeState {
            var inFlightLogicalRequests: Int = 0
            var isRetired: Bool = false
            var didInvalidate: Bool = false
        }

        let executor: any SingleHopHTTPExecutor
        private let lifetime = Mutex<LifetimeState>(LifetimeState())

        init(executor: any SingleHopHTTPExecutor) {
            self.executor = executor
        }

        func acquireLease() {
            lifetime.withLock { current in
                current.inFlightLogicalRequests += 1
            }
        }

        func releaseLease() {
            let shouldInvalidate = lifetime.withLock { current -> Bool in
                if current.inFlightLogicalRequests > 0 {
                    current.inFlightLogicalRequests -= 1
                }
                if current.isRetired && current.inFlightLogicalRequests == 0 && !current.didInvalidate {
                    current.didInvalidate = true
                    return true
                }
                return false
            }
            if shouldInvalidate {
                executor.finishTasksAndInvalidate()
            }
        }

        func retire() {
            let shouldInvalidate = lifetime.withLock { current -> Bool in
                current.isRetired = true
                if current.inFlightLogicalRequests == 0 && !current.didInvalidate {
                    current.didInvalidate = true
                    return true
                }
                return false
            }
            if shouldInvalidate {
                executor.finishTasksAndInvalidate()
            }
        }
    }

    /// 单次请求入口捕获的不可变路由决策。
    private enum RouteDecision: Sendable {
        case system(executor: any SingleHopHTTPExecutor)
        case proxy(executorBox: RetireableExecutorBox, config: ProxyConfig)
        case proxyUnavailable
        case direct(engine: any DirectECHEngine, fallbackSystem: any SingleHopHTTPExecutor)
        case directUnavailable(reason: String, fallbackSystem: any SingleHopHTTPExecutor)
    }

    private struct State {
        var strategy: ActiveRouteStrategy = .system
        var systemExecutor: any SingleHopHTTPExecutor
        var proxyExecutor: RetireableExecutorBox?
    }

    private let baseConfiguration: NetworkTransportConfiguration
    private let sessionConfigurers: [any NetworkSessionConfiguring]
    private let executorFactory: SingleHopExecutorFactory
    private let pathObserver: (any NetworkPathObserving)?
    private let state: Mutex<State>

    public init(
        configuration: NetworkTransportConfiguration = NetworkTransportConfiguration(),
        sessionConfigurers: [any NetworkSessionConfiguring] = [],
        pathObserver: (any NetworkPathObserving)? = NWPathChangeObserver(),
        executorFactory: @escaping SingleHopExecutorFactory = RoutingHTTPTransport.defaultExecutorFactory
    ) {
        self.baseConfiguration = configuration
        self.sessionConfigurers = sessionConfigurers
        self.executorFactory = executorFactory
        self.pathObserver = pathObserver

        let initialSystem = executorFactory(nil, configuration, sessionConfigurers)
        self.state = Mutex(State(strategy: .system, systemExecutor: initialSystem, proxyExecutor: nil))

        pathObserver?.start { [weak self] in
            self?.handleNetworkPathChanged()
        }
    }

    deinit {
        pathObserver?.cancel()
        let (systemExec, proxyExec) = state.withLock { current in
            (current.systemExecutor, current.proxyExecutor)
        }
        systemExec.finishTasksAndInvalidate()
        proxyExec?.retire()
    }

    /// 判断请求是否属于直连 ECH 覆盖范围（仅限 `https://bgm.tv` 与 `https://*.bgm.tv`）。
    public static func isDirectECHEligible(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased(),
              !host.isEmpty else {
            return false
        }
        return host == "bgm.tv" || host.hasSuffix(".bgm.tv")
    }

    public static func defaultExecutorFactory(
        proxyConfiguration: ProxyConfiguration?,
        configuration: NetworkTransportConfiguration,
        sessionConfigurers: [any NetworkSessionConfiguring]
    ) -> any SingleHopHTTPExecutor {
        let sessionConfig = URLSessionHTTPTransport.makeSessionConfiguration(
            configuration: configuration,
            sessionConfigurers: sessionConfigurers
        )
        if let proxyConfiguration {
            sessionConfig.proxyConfigurations = [proxyConfiguration]
        } else {
            sessionConfig.proxyConfigurations = []
        }
        return URLSessionSingleHopExecutor(configuration: sessionConfig)
    }

    /// 原子切换当前生效的路由策略；被替换的旧代理 `URLSession` 在全部在途逻辑请求（含重定向链）收尾后执行 `finishTasksAndInvalidate()`。
    public func applyStrategy(_ nextStrategy: ActiveRouteStrategy) {
        let newProxyExecutor: RetireableExecutorBox?
        if case .proxy(_, let proxyConfiguration) = nextStrategy {
            let rawExecutor = executorFactory(proxyConfiguration, baseConfiguration, sessionConfigurers)
            newProxyExecutor = RetireableExecutorBox(executor: rawExecutor)
        } else {
            newProxyExecutor = nil
        }

        let retiredProxyExecutor: RetireableExecutorBox? = state.withLock { current in
            let oldProxy = current.proxyExecutor
            current.strategy = nextStrategy
            current.proxyExecutor = newProxyExecutor
            return oldProxy
        }

        retiredProxyExecutor?.retire()
    }

    /// 停止底层网络路径变化监听（可在控制器销毁时主动调用）。
    public func stopMonitoring() {
        pathObserver?.cancel()
    }

    /// 返回当前生效策略的只读快照（用于诊断与测试验证）。
    public var currentStrategyKind: RouteMode {
        state.withLock { current in
            switch current.strategy {
            case .system:
                return .system
            case .proxy, .proxyUnavailable:
                return .proxy
            case .direct, .directUnavailable:
                return .direct
            }
        }
    }

    // MARK: - NetworkTransportFactory

    public func makeTransport(configuration: NetworkTransportConfiguration) -> any HTTPTransport {
        ConfiguredRoutingHTTPTransport(parent: self, configuration: configuration)
    }

    // MARK: - HTTPTransport

    public func perform(_ request: URLRequest, followRedirects: Bool) async throws -> (Data, HTTPURLResponse) {
        try await perform(
            request,
            followRedirects: followRedirects,
            defaultRequestTimeout: baseConfiguration.requestTimeout
        )
    }

    internal func perform(
        _ request: URLRequest,
        followRedirects: Bool,
        defaultRequestTimeout: TimeInterval
    ) async throws -> (Data, HTTPURLResponse) {
        let decision = captureRouteDecision()
        defer {
            releaseRouteDecision(decision)
        }
        return try await executeWithRedirects(
            request: request,
            followRedirects: followRedirects,
            decision: decision,
            defaultRequestTimeout: defaultRequestTimeout
        )
    }

    // MARK: - HTTPFileDownloadTransport

    public func download(
        _ request: URLRequest,
        options: HTTPFileDownloadOptions = HTTPFileDownloadOptions(),
        onResponse: @escaping @Sendable (HTTPURLResponse, Int64?) -> Void,
        onChunk: @escaping @Sendable (Data) throws -> Void
    ) async throws -> HTTPURLResponse {
        let decision = captureRouteDecision()
        defer {
            releaseRouteDecision(decision)
        }

        var currentRequest = HTTPStreamSingleHopRunner.sanitizedCredentialFreeRequest(
            from: request,
            stallTimeoutSeconds: options.stallTimeoutSeconds
        )
        var redirectCount = 0

        while true {
            try Task.checkCancellation()
            let hopOutcome = try await executeStreamSingleHop(
                currentRequest,
                decision: decision,
                options: options,
                onResponse: onResponse,
                onChunk: onChunk
            )

            switch hopOutcome {
            case .completed(let finalResponse):
                return finalResponse

            case .redirect(let redirectResponse):
                guard let currentURL = currentRequest.url,
                      let location = redirectResponse.value(forHTTPHeaderField: "Location")?
                        .trimmingCharacters(in: .whitespacesAndNewlines),
                      !location.isEmpty,
                      let nextURL = URL(string: location, relativeTo: currentURL)?.absoluteURL,
                      let scheme = nextURL.scheme?.lowercased(),
                      scheme == "http" || scheme == "https" else {
                    throw HTTPStatusError(statusCode: redirectResponse.statusCode)
                }

                redirectCount += 1
                if redirectCount > options.maxRedirects {
                    throw URLError(.httpTooManyRedirects, userInfo: [
                        NSURLErrorFailingURLErrorKey: nextURL,
                    ])
                }

                currentRequest = HTTPStreamSingleHopRunner.makeRedirectRequest(
                    from: currentRequest,
                    currentURL: currentURL,
                    targetURL: nextURL,
                    statusCode: redirectResponse.statusCode,
                    stallTimeoutSeconds: options.stallTimeoutSeconds
                )
            }
        }
    }

    /// 为连通性检查构造一次性无复用传输通道：系统与代理模式新建临时会话测量真实握手，直连模式复用当前 ECH 引擎。
    public func performUnpooledProbe(
        _ request: URLRequest,
        timeoutSeconds: TimeInterval = 8
    ) async throws -> (Data, HTTPURLResponse) {
        let probeConfig = NetworkTransportConfiguration(
            requestTimeout: timeoutSeconds,
            resourceTimeout: timeoutSeconds,
            maxConnectionsPerHost: 1
        )
        let currentStrategy = state.withLock { $0.strategy }

        switch currentStrategy {
        case .system:
            let ephemeral = executorFactory(nil, probeConfig, sessionConfigurers)
            defer { ephemeral.finishTasksAndInvalidate() }
            return try await ephemeral.executeSingleHop(request, timeoutSeconds: timeoutSeconds)

        case .proxy(_, let proxyConfiguration):
            let ephemeral = executorFactory(proxyConfiguration, probeConfig, sessionConfigurers)
            defer { ephemeral.finishTasksAndInvalidate() }
            do {
                return try await ephemeral.executeSingleHop(request, timeoutSeconds: timeoutSeconds)
            } catch let urlError as URLError {
                let existing = NetRouteDiagnosticUserInfo.callFlags(from: urlError)
                throw NetRouteDiagnosticUserInfo.tagging(
                    urlError,
                    usedProxy: existing.usedProxy ?? true,
                    reachedTLS: existing.reachedTLS ?? false
                )
            }

        case .proxyUnavailable:
            throw NetRouteDiagnosticUserInfo.tagging(
                URLError(.cannotConnectToHost, userInfo: [
                    NSLocalizedDescriptionKey: "代理尚未连接"
                ]),
                reason: .proxyUnavailable
            )

        case .direct(let engine):
            guard let url = request.url else {
                throw DirectECHError.invalidArgument("请求缺少目标地址")
            }
            if Self.isDirectECHEligible(url) {
                return try await engine.roundTrip(request, timeoutSeconds: timeoutSeconds)
            }
            let ephemeral = executorFactory(nil, probeConfig, sessionConfigurers)
            defer { ephemeral.finishTasksAndInvalidate() }
            return try await ephemeral.executeSingleHop(request, timeoutSeconds: timeoutSeconds)

        case .directUnavailable(let reason):
            if let url = request.url, !Self.isDirectECHEligible(url) {
                let ephemeral = executorFactory(nil, probeConfig, sessionConfigurers)
                defer { ephemeral.finishTasksAndInvalidate() }
                return try await ephemeral.executeSingleHop(request, timeoutSeconds: timeoutSeconds)
            }
            throw NetRouteDiagnosticUserInfo.tagging(
                URLError(.cannotConnectToHost, userInfo: [
                    NSLocalizedDescriptionKey: reason
                ]),
                reason: .directUnavailable
            )
        }
    }

    // MARK: - Redirect & Hop Execution

    private func captureRouteDecision() -> RouteDecision {
        state.withLock { current in
            switch current.strategy {
            case .system:
                return .system(executor: current.systemExecutor)
            case .proxy(let config, _):
                if let proxyExecutor = current.proxyExecutor {
                    proxyExecutor.acquireLease()
                    return .proxy(executorBox: proxyExecutor, config: config)
                }
                return .proxyUnavailable
            case .proxyUnavailable:
                return .proxyUnavailable
            case .direct(let engine):
                return .direct(engine: engine, fallbackSystem: current.systemExecutor)
            case .directUnavailable(let reason):
                return .directUnavailable(reason: reason, fallbackSystem: current.systemExecutor)
            }
        }
    }

    private func releaseRouteDecision(_ decision: RouteDecision) {
        if case .proxy(let executorBox, _) = decision {
            executorBox.releaseLease()
        }
    }

    /// 根据单请求显式超时与传输通道默认超时解析单跳实际超时策略：
    /// - `urlSessionTimeoutOverride`: 仅当单请求未显式指定超时且当前传输通道默认超时不同于底层 `URLSession` 基线时才覆写；
    ///   其余场景返回 `nil`，保留 `URLRequest` 显式超时（含显式 60 秒）与 `URLSessionConfiguration` 默认超时的原生优先级。
    /// - `directTimeout`: 传给直连 ECH 引擎的具体超时秒数；优先采用单请求显式超时，否则采用当前传输通道默认超时。
    internal static func resolveHopTimeouts(
        for request: URLRequest,
        transportDefaultTimeout: TimeInterval,
        baseSessionTimeout: TimeInterval
    ) -> (urlSessionTimeoutOverride: TimeInterval?, directTimeout: TimeInterval) {
        if let explicitTimeout = request.explicitTimeoutInterval {
            return (urlSessionTimeoutOverride: nil, directTimeout: explicitTimeout)
        }
        let sessionOverride: TimeInterval? =
            transportDefaultTimeout == baseSessionTimeout ? nil : transportDefaultTimeout
        return (urlSessionTimeoutOverride: sessionOverride, directTimeout: transportDefaultTimeout)
    }

    private func executeWithRedirects(
        request: URLRequest,
        followRedirects: Bool,
        decision: RouteDecision,
        defaultRequestTimeout: TimeInterval
    ) async throws -> (Data, HTTPURLResponse) {
        var currentRequest = request
        var redirectCount = 0

        while true {
            try Task.checkCancellation()
            let (data, response) = try await executeSingleHop(
                currentRequest,
                decision: decision,
                defaultRequestTimeout: defaultRequestTimeout
            )

            guard followRedirects,
                  Self.isRedirectStatusCode(response.statusCode),
                  let currentURL = currentRequest.url,
                  let location = response.value(forHTTPHeaderField: "Location")?
                    .trimmingCharacters(in: .whitespacesAndNewlines),
                  !location.isEmpty,
                  let nextURL = URL(string: location, relativeTo: currentURL)?.absoluteURL,
                  let scheme = nextURL.scheme?.lowercased(),
                  scheme == "http" || scheme == "https" else {
                return (data, response)
            }

            redirectCount += 1
            if redirectCount > Self.maxRedirects {
                throw URLError(.httpTooManyRedirects, userInfo: [
                    NSURLErrorFailingURLErrorKey: nextURL,
                ])
            }

            currentRequest = Self.makeRedirectRequest(
                from: currentRequest,
                currentURL: currentURL,
                targetURL: nextURL,
                statusCode: response.statusCode
            )
        }
    }

    private func executeSingleHop(
        _ request: URLRequest,
        decision: RouteDecision,
        defaultRequestTimeout: TimeInterval
    ) async throws -> (Data, HTTPURLResponse) {
        let resolvedTimeouts = Self.resolveHopTimeouts(
            for: request,
            transportDefaultTimeout: defaultRequestTimeout,
            baseSessionTimeout: baseConfiguration.requestTimeout
        )

        switch decision {
        case .system(let executor):
            return try await executor.executeSingleHop(
                request,
                timeoutSeconds: resolvedTimeouts.urlSessionTimeoutOverride
            )

        case .proxy(let executorBox, _):
            return try await executorBox.executor.executeSingleHop(
                request,
                timeoutSeconds: resolvedTimeouts.urlSessionTimeoutOverride
            )

        case .proxyUnavailable:
            throw URLError(.cannotConnectToHost, userInfo: [
                NSLocalizedDescriptionKey: "代理尚未连接"
            ])

        case .direct(let engine, let fallbackSystem):
            guard let url = request.url else {
                throw DirectECHError.invalidArgument("请求缺少目标地址")
            }
            if Self.isDirectECHEligible(url) {
                return try await engine.roundTrip(request, timeoutSeconds: resolvedTimeouts.directTimeout)
            }
            return try await fallbackSystem.executeSingleHop(
                request,
                timeoutSeconds: resolvedTimeouts.urlSessionTimeoutOverride
            )

        case .directUnavailable(let reason, let fallbackSystem):
            if let url = request.url, !Self.isDirectECHEligible(url) {
                return try await fallbackSystem.executeSingleHop(
                    request,
                    timeoutSeconds: resolvedTimeouts.urlSessionTimeoutOverride
                )
            }
            throw URLError(.cannotConnectToHost, userInfo: [
                NSLocalizedDescriptionKey: reason
            ])
        }
    }

    private func handleNetworkPathChanged() {
        let engine: (any DirectECHEngine)? = state.withLock { current in
            if case .direct(let directEngine) = current.strategy {
                return directEngine
            }
            return nil
        }
        engine?.resetNetwork()
    }

    internal static func isRedirectStatusCode(_ statusCode: Int) -> Bool {
        switch statusCode {
        case 301, 302, 303, 307, 308:
            true
        default:
            false
        }
    }

    /// 根据 RFC 9110 构造下一跳重定向请求，跨源时剥离 `Authorization` 与 `Cookie`。
    internal static func makeRedirectRequest(
        from original: URLRequest,
        currentURL: URL,
        targetURL: URL,
        statusCode: Int
    ) -> URLRequest {
        var next = original
        next.url = targetURL

        let currentMethod = (original.httpMethod ?? "GET").uppercased()
        let shouldRewriteToGET: Bool
        switch statusCode {
        case 303:
            shouldRewriteToGET = currentMethod != "GET" && currentMethod != "HEAD"
        case 301, 302:
            shouldRewriteToGET = currentMethod == "POST"
        default:
            shouldRewriteToGET = false
        }

        if shouldRewriteToGET {
            next.httpMethod = "GET"
            next.httpBody = nil
            next.httpBodyStream = nil
            removeHeaderCaseInsensitive(named: "Content-Length", from: &next)
            removeHeaderCaseInsensitive(named: "Content-Type", from: &next)
            removeHeaderCaseInsensitive(named: "Transfer-Encoding", from: &next)
        }

        removeHeaderCaseInsensitive(named: "Host", from: &next)

        if !isSameOrigin(currentURL, targetURL) {
            removeHeaderCaseInsensitive(named: "Authorization", from: &next)
            removeHeaderCaseInsensitive(named: "Cookie", from: &next)
        }

        return next
    }

    internal static func isSameOrigin(_ lhs: URL, _ rhs: URL) -> Bool {
        guard let lhsScheme = lhs.scheme?.lowercased(),
              let rhsScheme = rhs.scheme?.lowercased(),
              let lhsHost = lhs.host?.lowercased(),
              let rhsHost = rhs.host?.lowercased() else {
            return false
        }
        let lhsPort = lhs.port ?? defaultPort(for: lhsScheme)
        let rhsPort = rhs.port ?? defaultPort(for: rhsScheme)
        return lhsScheme == rhsScheme && lhsHost == rhsHost && lhsPort == rhsPort
    }

    private static func defaultPort(for scheme: String) -> Int? {
        switch scheme {
        case "https": 443
        case "http": 80
        default: nil
        }
    }

        private static func removeHeaderCaseInsensitive(named targetName: String, from request: inout URLRequest) {
        guard let fields = request.allHTTPHeaderFields, !fields.isEmpty else { return }
        for key in fields.keys where key.caseInsensitiveCompare(targetName) == .orderedSame {
            request.setValue(nil, forHTTPHeaderField: key)
        }
    }

    private func executeStreamSingleHop(
        _ request: URLRequest,
        decision: RouteDecision,
        options: HTTPFileDownloadOptions,
        onResponse: @escaping @Sendable (HTTPURLResponse, Int64?) -> Void,
        onChunk: @escaping @Sendable (Data) throws -> Void
    ) async throws -> HTTPStreamHopOutcome {
        switch decision {
        case .system(let executor):
            return try await executor.streamSingleHop(
                request,
                options: options,
                onResponse: onResponse,
                onChunk: onChunk
            )

        case .proxy(let executorBox, _):
            return try await executorBox.executor.streamSingleHop(
                request,
                options: options,
                onResponse: onResponse,
                onChunk: onChunk
            )

        case .proxyUnavailable:
            throw URLError(.cannotConnectToHost, userInfo: [
                NSLocalizedDescriptionKey: "代理尚未连接",
            ])

        case .direct(let engine, let fallbackSystem):
            guard let url = request.url else {
                throw DirectECHError.invalidArgument("请求缺少目标地址")
            }
            if Self.isDirectECHEligible(url) {
                let (data, response) = try await engine.roundTrip(
                    request,
                    timeoutSeconds: options.stallTimeoutSeconds
                )
                if Self.isRedirectStatusCode(response.statusCode) {
                    return .redirect(response)
                }
                guard (200...299).contains(response.statusCode) else {
                    throw HTTPStatusError(statusCode: response.statusCode, body: data)
                }
                let total = HTTPStreamSingleHopRunner.expectedPositiveTotalBytes(from: response)
                onResponse(response, total)
                try HTTPStreamSingleHopRunner.deliverBufferedChunks(
                    from: data,
                    chunkSizeBytes: options.chunkSizeBytes,
                    onChunk: onChunk
                )
                return .completed(response)
            }
            return try await fallbackSystem.streamSingleHop(
                request,
                options: options,
                onResponse: onResponse,
                onChunk: onChunk
            )

        case .directUnavailable(let reason, let fallbackSystem):
            if let url = request.url, !Self.isDirectECHEligible(url) {
                return try await fallbackSystem.streamSingleHop(
                    request,
                    options: options,
                    onResponse: onResponse,
                    onChunk: onChunk
                )
            }
            throw URLError(.cannotConnectToHost, userInfo: [
                NSLocalizedDescriptionKey: reason,
            ])
        }
    }
}

/// 绑定自定义 `NetworkTransportConfiguration` 超时并共享父 `RoutingHTTPTransport` 实时路由的轻量传输适配器。
private final class ConfiguredRoutingHTTPTransport: HTTPTransport, HTTPFileDownloadTransport {
    private let parent: RoutingHTTPTransport
    private let configuration: NetworkTransportConfiguration

    init(parent: RoutingHTTPTransport, configuration: NetworkTransportConfiguration) {
        self.parent = parent
        self.configuration = configuration
    }

    func perform(_ request: URLRequest, followRedirects: Bool) async throws -> (Data, HTTPURLResponse) {
        try await parent.perform(
            request,
            followRedirects: followRedirects,
            defaultRequestTimeout: configuration.requestTimeout
        )
    }

    func download(
        _ request: URLRequest,
        options: HTTPFileDownloadOptions,
        onResponse: @escaping @Sendable (HTTPURLResponse, Int64?) -> Void,
        onChunk: @escaping @Sendable (Data) throws -> Void
    ) async throws -> HTTPURLResponse {
        try await parent.download(
            request,
            options: options,
            onResponse: onResponse,
            onChunk: onChunk
        )
    }
}
