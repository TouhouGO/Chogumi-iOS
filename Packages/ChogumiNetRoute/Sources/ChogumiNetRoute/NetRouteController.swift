import ChogumiModel
import ChogumiNetwork
import Foundation
import Network
import Observation
import Synchronization

/// 网络路由状态机与运行时协调器（`@Observable @MainActor` 单一真源）。
///
/// 统一协调设备级配置持久化、钥匙串凭据、直连 ECH 引擎生命周期、原生 `ProxyConfiguration` 切换、
/// 代理试连代际防抖、四站点并发连通性检查以及面向 `WebSessionBridge` 的代理同步回调。
@Observable
@MainActor
public final class NetRouteController {
    // MARK: - 公开可观察状态

    public let capabilities: NetworkRouteCapabilities
    public private(set) var mode: RouteMode = .system
    public private(set) var directState: DirectRuntimeState = .idle
    public private(set) var proxyStatus: ProxyStatus = .fillIn
    public private(set) var confirmedProxy: ProxyConfig?
    public private(set) var draft: ProxyDraft = ProxyDraft()
    public private(set) var isDirectConfirmAlertPresented: Bool = false
    public private(set) var localAuthStatus: AuthCheckResult?
    public private(set) var diagnosticState: DiagnosticState = .idle
    public private(set) var lastStorageFailure: Failure?
    public private(set) var activeProxyConfiguration: ProxyConfiguration?

    /// 当生效中的应用内代理配置发生变化时回调（供 `WKWebsiteDataStore.proxyConfigurations` 同步）。
    @ObservationIgnored
    public var onProxyConfigurationChanged: (@MainActor (ProxyConfiguration?) -> Void)?

    // MARK: - 依赖与内部状态

    @ObservationIgnored private let configStore: any NetRouteConfigStore
    @ObservationIgnored private let credentialStore: any ProxyCredentialStore
    @ObservationIgnored private let directEngine: any DirectECHEngine
    @ObservationIgnored private let prober: any NetRouteProbing
    @ObservationIgnored private let routingTransport: RoutingHTTPTransport
    @ObservationIgnored private let wallClock: any AppClock
    @ObservationIgnored private var authReader: any DiagnosticAuthReading

    @ObservationIgnored private var hasBootstrapped: Bool = false
    @ObservationIgnored private var confirmedCredentials: ProxyCredentials?
    @ObservationIgnored private var activeProxyIdentity: ActiveProxyIdentity?
    @ObservationIgnored private let cachedECHConfig = ECHConfigCacheBox()

    @ObservationIgnored private var userSwitchGeneration: UInt64 = 0
    @ObservationIgnored private var probeGeneration: UInt64 = 0
    @ObservationIgnored private var checkGeneration: UInt64 = 0
    @ObservationIgnored private var localAuthGeneration: UInt64 = 0
    @ObservationIgnored private var probeTask: Task<Void, Never>?
    @ObservationIgnored private var checkTask: Task<Void, Never>?
    @ObservationIgnored private var localAuthTask: Task<Void, Never>?

    private final class ECHConfigCacheBox: Sendable {
        private let value = Mutex<String?>(nil)

        func get() -> String? {
            value.withLock { $0 }
        }

        func set(_ next: String?) {
            value.withLock { $0 = next }
        }
    }

    private struct ActiveProxyIdentity: Equatable {
        let config: ProxyConfig
        let credentials: ProxyCredentials?
    }

    // MARK: - 初始化

    public init(
        capabilities: NetworkRouteCapabilities = .buildDefault,
        configStore: any NetRouteConfigStore = NetRouteController.makeDefaultConfigStore(),
        credentialStore: any ProxyCredentialStore = KeychainProxyCredentialStore(),
        directEngine: any DirectECHEngine = makeDefaultDirectECHEngine(),
        prober: any NetRouteProbing = DefaultNetRouteProber(),
        transport: RoutingHTTPTransport = RoutingHTTPTransport(),
        authReader: any DiagnosticAuthReading = GuestDiagnosticAuthReader(),
        wallClock: any AppClock = SystemClock(),
        autoBootstrap: Bool = true
    ) {
        self.capabilities = capabilities
        self.configStore = configStore
        self.credentialStore = credentialStore
        self.directEngine = directEngine
        self.prober = prober
        self.routingTransport = transport
        self.authReader = authReader
        self.wallClock = wallClock

        if autoBootstrap {
            bootstrap()
        }
    }

    isolated deinit {
        probeTask?.cancel()
        checkTask?.cancel()
        localAuthTask?.cancel()
    }

    public static func makeDefaultConfigStore() -> any NetRouteConfigStore {
        if let fileURL = try? FileNetRouteConfigStore.defaultFileURL() {
            return FileNetRouteConfigStore(fileURL: fileURL)
        }
        return InMemoryNetRouteConfigStore()
    }

    // MARK: - 派生属性与传输入口

    public var transportFactory: any NetworkTransportFactory {
        routingTransport
    }

    public var transport: any HTTPTransport {
        routingTransport
    }

    public var fileDownloadTransport: any HTTPFileDownloadTransport {
        routingTransport
    }

    /// 当前活跃传输是否已真实经由已确认的应用内代理转发（代理开关开启且代理配置已激活）。
    public var isProxyRouteActive: Bool {
        mode == .proxy && confirmedProxy != nil && activeProxyConfiguration != nil
    }

    public var snapshot: NetRouteSnapshot {
        NetRouteSnapshot(
            mode: mode,
            directState: directState,
            proxyStatus: proxyStatus,
            confirmedProxy: confirmedProxy,
            isProxyRouteActive: isProxyRouteActive,
            draft: draft,
            capabilities: capabilities
        )
    }

    public var effectiveRouteMode: RouteMode {
        snapshot.effectiveRouteMode
    }

    public var routeSummaryTitle: String {
        snapshot.routeSummaryTitle
    }

    public var isProxyConnecting: Bool {
        proxyStatus == .connecting
    }

    public var isCheckingConnectivity: Bool {
        if case .running = diagnosticState {
            return true
        }
        return false
    }

    public var hasCompletedDiagnosticRound: Bool {
        if case .completed = diagnosticState {
            return true
        }
        return false
    }

    /// 是否允许点击「连接 / 应用」按钮：不在试连中、草稿校验通过，且与当前已生效代理存在差异（或上次试连失败/缺权限允许重试）。
    public var canConnectOrApplyProxy: Bool {
        guard capabilities.allowsProxy, mode == .proxy else { return false }
        guard proxyStatus != .connecting else { return false }
        guard draft.validatedConfig().isValid else { return false }
        if confirmedProxy == nil {
            return true
        }
        switch proxyStatus {
        case .unreachable, .noLocalNetwork:
            return true
        case .connected:
            return false
        case .changed, .fillIn:
            return true
        case .connecting:
            return false
        }
    }

    /// 存在已生效代理且表单草稿被改写时允许一键恢复原生效配置。
    public var canRevertProxyDraft: Bool {
        guard mode == .proxy, confirmedProxy != nil else { return false }
        return !draftMatchesConfirmed()
    }

    /// 是否适合在登录页连不上时提示用户「可以试试直连」。
    public var showsDirectHintOnUnreachable: Bool {
        capabilities.allowsDirectECH && mode == .system
    }

    /// 判断一次请求失败是否大概率源于网络不可达、超时或传输中断（供登录页决定是否提示尝试直连）。
    public func isLikelyConnectivityFailure(_ error: any Error) -> Bool {
        if error is CancellationError {
            return false
        }
        if let failure = error as? Failure {
            return failure == .offline || failure == .timeout || failure == .interrupted
        }
        if let urlError = error as? URLError {
            if urlError.code == .cancelled {
                return false
            }
            let mapped = FailureMapper.networkFailure(for: urlError)
            return mapped == .offline || mapped == .timeout || mapped == .interrupted
        }
        if let echError = error as? DirectECHError {
            switch echError {
            case .echFailed, .engineStopped, .failedToStart:
                return true
            case .invalidArgument, .hostNotAllowed:
                return false
            }
        }
        return false
    }

    // MARK: - 启动恢复与关闭

    /// 读取设备级持久化配置与钥匙串凭据并恢复激活线路（幂等，重复调用安全忽略）。
    public func bootstrap() {
        guard !hasBootstrapped else { return }
        hasBootstrapped = true

        let persisted: NetRoutePersistedConfig
        do {
            persisted = try configStore.load()
        } catch {
            persisted = NetRoutePersistedConfig()
            lastStorageFailure = .storage
        }

        cachedECHConfig.set(persisted.cachedECHConfigBase64)

        let loadedCredentials = (try? credentialStore.loadCredentials()).flatMap { $0.isNonEmpty ? $0 : nil }

        if let savedProxy = persisted.confirmedProxy, savedProxy.isValid {
            confirmedProxy = savedProxy
            confirmedCredentials = savedProxy.authEnabled ? loadedCredentials : nil
        } else {
            confirmedProxy = nil
            confirmedCredentials = nil
        }

        if let draftNonSecret = persisted.draftNonSecret {
            draft = ProxyDraft(nonSecret: draftNonSecret, credentials: loadedCredentials)
        } else if let confirmedProxy {
            draft = ProxyDraft(config: confirmedProxy, credentials: confirmedCredentials)
        } else {
            draft = ProxyDraft()
        }

        switch persisted.mode {
        case .direct:
            if capabilities.allowsDirectECH {
                mode = .direct
                startDirectEngineAndActivate()
            } else {
                activateSystemRoute(persist: false)
            }

        case .proxy:
            if capabilities.allowsProxy {
                mode = .proxy
                if let confirmed = confirmedProxy,
                   canActivateProxy(confirmed, credentials: confirmedCredentials),
                   activateProxyTransport(confirmed, credentials: confirmedCredentials) {
                    proxyStatus = draftMatchesConfirmed() ? .connected : .changed
                } else {
                    proxyStatus = .fillIn
                    routingTransport.applyStrategy(.system)
                    publishActiveProxyConfiguration(nil, identity: nil)
                }
            } else {
                activateSystemRoute(persist: false)
            }

        case .system:
            activateSystemRoute(persist: false)
        }

        refreshLocalAuthStatus()
    }

    /// 显式停机清理后台任务、直连核心与网络路径监听。
    public func shutdown() {
        probeTask?.cancel()
        probeTask = nil
        checkTask?.cancel()
        checkTask = nil
        localAuthTask?.cancel()
        localAuthTask = nil
        directEngine.stop()
        routingTransport.stopMonitoring()
    }

    /// 注入只读登录态读取器并刷新本机登录态快照（供宿主容器在 `TokenStore` 与 `WebSessionRepository` 初始化后绑定）。
    public func setDiagnosticAuthReader(_ reader: any DiagnosticAuthReading) {
        authReader = reader
        refreshLocalAuthStatus()
    }

    /// 当账号登录、登出或换号时清空上一轮绑定旧会话的诊断结论并重读本机登录态。
    public func handleAccountSessionChanged() {
        resetConnectivityCheck()
    }

    /// 只读刷新本机登录态与网页会话就绪快照（不发任何网络请求）。
    @discardableResult
    public func refreshLocalAuthStatus() -> Task<Void, Never> {
        localAuthTask?.cancel()
        localAuthGeneration &+= 1
        let capturedAuthGen = localAuthGeneration
        let activeReader = authReader

        let task = Task { [weak self] in
            let snapshot = await activeReader.readLocalSnapshot()
            let mapped = Self.localAuthResult(from: snapshot)
            guard let self,
                  self.localAuthGeneration == capturedAuthGen,
                  !Task.isCancelled else {
                return
            }
            self.localAuthStatus = mapped
        }
        localAuthTask = task
        return task
    }

    // MARK: - 直连（ECH）状态机

    /// 用户将直连开关从关拨到开：弹出实验性功能确认弹窗（仅在 OFF -> ON 时弹）。
    public func requestEnableDirect() {
        guard capabilities.allowsDirectECH, mode != .direct else { return }
        isDirectConfirmAlertPresented = true
    }

    /// 取消直连确认弹窗。
    public func cancelEnableDirect() {
        isDirectConfirmAlertPresented = false
    }

    /// 确认打开直连：关闭代理、取消在途探测与测速、启动 Go ECH 核心并持久化模式。
    public func confirmEnableDirect() {
        guard capabilities.allowsDirectECH else {
            isDirectConfirmAlertPresented = false
            return
        }
        isDirectConfirmAlertPresented = false

        userSwitchGeneration &+= 1
        cancelInFlightProxyProbe()
        resetConnectivityCheck()

        clearActiveProxyConfigurationIfNeeded()
        mode = .direct
        proxyStatus = confirmedProxy != nil ? .connected : .fillIn

        startDirectEngineAndActivate()
        persistCurrentConfig()
    }

    /// 关闭直连：直接切回系统网络并停止 Go ECH 核心（无需确认弹窗）。
    public func disableDirect() {
        isDirectConfirmAlertPresented = false
        guard mode == .direct else { return }

        userSwitchGeneration &+= 1
        cancelInFlightProxyProbe()
        resetConnectivityCheck()

        directEngine.stop()
        directState = .idle
        mode = .system
        routingTransport.applyStrategy(.system)
        persistCurrentConfig()
    }

    /// 仅当直连处于 `.failed` 时重新启动 Go ECH 核心。
    public func retryDirect() {
        guard capabilities.allowsDirectECH, mode == .direct else { return }
        guard case .failed = directState else { return }

        resetConnectivityCheck()
        directEngine.stop()
        startDirectEngineAndActivate()
    }

    // MARK: - 代理开关与草稿编辑

    /// 切换代理总开关：
    /// - 打开时自动关闭直连（停止 Go 核心），若已有有效已确认代理则直接激活；否则进入 `.fillIn` 并维持系统网络直至点「连接」。
    /// - 关闭时切回系统网络，保留已保存的配置与草稿便于再次开启。
    public func setProxyToggle(_ enabled: Bool) {
        if enabled {
            guard capabilities.allowsProxy else { return }
            guard mode != .proxy else { return }

            isDirectConfirmAlertPresented = false
            userSwitchGeneration &+= 1
            cancelInFlightProxyProbe()
            resetConnectivityCheck()

            if mode == .direct || directState != .idle {
                directEngine.stop()
                directState = .idle
            }

            mode = .proxy

            if let confirmed = confirmedProxy,
               canActivateProxy(confirmed, credentials: confirmedCredentials) {
                draft = ProxyDraft(config: confirmed, credentials: confirmedCredentials)
                if activateProxyTransport(confirmed, credentials: confirmedCredentials) {
                    proxyStatus = .connected
                } else {
                    proxyStatus = .fillIn
                    routingTransport.applyStrategy(.system)
                    publishActiveProxyConfiguration(nil, identity: nil)
                }
            } else {
                proxyStatus = .fillIn
                routingTransport.applyStrategy(.system)
                publishActiveProxyConfiguration(nil, identity: nil)
            }

            persistCurrentConfig()
        } else {
            guard mode == .proxy else { return }

            userSwitchGeneration &+= 1
            cancelInFlightProxyProbe()
            resetConnectivityCheck()

            if let confirmed = confirmedProxy {
                draft = ProxyDraft(config: confirmed, credentials: confirmedCredentials)
            }

            mode = .system
            proxyStatus = confirmedProxy != nil ? .connected : .fillIn
            routingTransport.applyStrategy(.system)
            publishActiveProxyConfiguration(nil, identity: nil)
            persistCurrentConfig()
        }
    }

    public func updateProxyKind(_ kind: ProxyKind) {
        mutateDraft { $0.kind = kind }
    }

    public func updateProxyHost(_ host: String) {
        mutateDraft { $0.host = host }
    }

    public func updateProxyPortText(_ portText: String) {
        let sanitized = ProxyDraft.sanitizePortText(portText)
        mutateDraft { $0.portText = sanitized }
    }

    public func setProxyAuthEnabled(_ enabled: Bool) {
        mutateDraft { $0.authEnabled = enabled }
    }

    public func updateProxyUsername(_ username: String) {
        mutateDraft { $0.username = username }
    }

    public func updateProxyPassword(_ password: String) {
        mutateDraft { $0.password = password }
    }

    /// 失焦或提交时清洗地址框中的协议头、路径、查询串、空白与 IPv6 方括号。
    public func commitHostSanitization() {
        let sanitized = ProxyDraft.sanitizeHost(draft.host)
        guard sanitized != draft.host else { return }
        mutateDraft { $0.host = sanitized }
    }

    /// 校验当前代理草稿并经候选代理试连 `bgm.tv`；仅在试连成功且代际未过期时才持久化并切换生效路由。
    @discardableResult
    public func connectOrApplyProxy() -> Task<Void, Never> {
        guard capabilities.allowsProxy, mode == .proxy else {
            return Task {}
        }

        let sanitizedHost = ProxyDraft.sanitizeHost(draft.host)
        let sanitizedPort = ProxyDraft.sanitizePortText(draft.portText)
        if sanitizedHost != draft.host || sanitizedPort != draft.portText {
            draft.host = sanitizedHost
            draft.portText = sanitizedPort
            persistCurrentConfig()
        }

        switch draft.validatedConfig() {
        case .invalid(let validationError):
            cancelInFlightProxyProbe()
            proxyStatus = .unreachable(Self.validationFailureMessage(for: validationError))
            return Task {}

        case .valid(let candidateConfig, let candidateCredentials):
            probeTask?.cancel()
            probeGeneration &+= 1
            let capturedProbeGen = probeGeneration
            let capturedSwitchGen = userSwitchGeneration
            proxyStatus = .connecting

            let prober = self.prober
            let task = Task { [weak self] in
                let result = await prober.probeProxy(candidateConfig, credentials: candidateCredentials)
                guard let self else { return }
                self.finishProxyProbe(
                    result: result,
                    candidateConfig: candidateConfig,
                    candidateCredentials: candidateCredentials,
                    probeGeneration: capturedProbeGen,
                    switchGeneration: capturedSwitchGen
                )
            }
            probeTask = task
            return task
        }
    }

    /// 放弃未应用的草稿改动，恢复为当前已确认代理配置与钥匙串凭据。
    public func revertProxyDraft() {
        guard let confirmed = confirmedProxy else { return }
        cancelInFlightProxyProbe()

        if confirmed.authEnabled, confirmedCredentials == nil {
            confirmedCredentials = (try? credentialStore.loadCredentials()).flatMap { $0.isNonEmpty ? $0 : nil }
        }
        draft = ProxyDraft(config: confirmed, credentials: confirmedCredentials)
        proxyStatus = .connected
        persistCurrentConfig()
    }

    // MARK: - 连接诊断与只读登录态核对

    /// 取消上一轮诊断并对四个 bgm.tv 站点与登录态并发执行探测，逐格实时回填并在整轮落定后产出纯函数诊断结论。
    @discardableResult
    public func runConnectivityCheck() -> Task<Void, Never> {
        checkTask?.cancel()
        checkGeneration &+= 1
        let roundId = checkGeneration
        let capturedSwitchGen = userSwitchGeneration

        let initialSites = Dictionary(
            uniqueKeysWithValues: HostProbeTarget.allCases.map { ($0, DiagnosticSiteState.pending) }
        )
        diagnosticState = .running(roundId: roundId, sites: initialSites, auth: nil)

        let prober = self.prober
        let activeTransport = self.routingTransport
        let activeAuthReader = self.authReader
        let apiResultGate = SingleShotContinuationBox<SiteProbeResult?>()

        let task = Task { [weak self] in
            enum ChildEvent: Sendable {
                case site(HostProbeTarget, SiteProbeResult)
                case auth(AuthCheckResult?)
            }

            var finalSites: [HostProbeTarget: SiteProbeResult] = [:]
            var resolvedAuth: AuthCheckResult?

            await withTaskCancellationHandler {
                await withTaskGroup(of: ChildEvent.self) { group in
                    for target in HostProbeTarget.allCases {
                        group.addTask {
                            let result = await prober.probeSite(target, transport: activeTransport)
                            if target == .api {
                                apiResultGate.finish(result)
                            }
                            return .site(target, result)
                        }
                    }

                    group.addTask {
                        let apiResult = await withCheckedContinuation { continuation in
                            _ = apiResultGate.register(continuation)
                        }
                        guard let apiResult, !Task.isCancelled else {
                            return .auth(nil)
                        }
                        let authResult = await prober.checkAuth(
                            apiResult: apiResult,
                            transport: activeTransport,
                            authReader: activeAuthReader
                        )
                        return .auth(authResult)
                    }

                    for await event in group {
                        switch event {
                        case .site(let target, let result):
                            finalSites[target] = result
                            await MainActor.run { [weak self] in
                                guard let self,
                                      self.checkGeneration == roundId,
                                      self.userSwitchGeneration == capturedSwitchGen,
                                      !Task.isCancelled,
                                      case .running(let activeRound, var runningSites, let runningAuth) = self.diagnosticState,
                                      activeRound == roundId else {
                                    return
                                }
                                runningSites[target] = .done(result)
                                self.diagnosticState = .running(
                                    roundId: roundId,
                                    sites: runningSites,
                                    auth: runningAuth
                                )
                            }

                        case .auth(let maybeAuth):
                            guard let authResult = maybeAuth else { continue }
                            resolvedAuth = authResult
                            await MainActor.run { [weak self] in
                                guard let self,
                                      self.checkGeneration == roundId,
                                      self.userSwitchGeneration == capturedSwitchGen,
                                      !Task.isCancelled,
                                      case .running(let activeRound, let runningSites, _) = self.diagnosticState,
                                      activeRound == roundId else {
                                    return
                                }
                                self.diagnosticState = .running(
                                    roundId: roundId,
                                    sites: runningSites,
                                    auth: authResult
                                )
                            }
                        }
                    }
                }
            } onCancel: {
                apiResultGate.finish(nil)
            }

            guard let finalAuth = resolvedAuth, !Task.isCancelled else {
                return
            }

            await MainActor.run { [weak self] in
                guard let self,
                      self.checkGeneration == roundId,
                      self.userSwitchGeneration == capturedSwitchGen,
                      !Task.isCancelled,
                      case .running(let activeRound, _, _) = self.diagnosticState,
                      activeRound == roundId else {
                    return
                }
                let checkedAtMillis = self.wallClock.nowMillis()
                let diagnosis = diagnoseNetwork(
                    results: finalSites,
                    route: self.effectiveRouteMode,
                    directSupported: self.capabilities.allowsDirectECH,
                    auth: finalAuth
                )
                self.localAuthStatus = Self.localSnapshot(from: finalAuth)
                self.diagnosticState = .completed(
                    DiagnosticCompletedRound(
                        roundId: roundId,
                        sites: finalSites,
                        auth: finalAuth,
                        diagnosis: diagnosis,
                        checkedAtMillis: checkedAtMillis
                    )
                )
            }
        }
        checkTask = task
        return task
    }

    // MARK: - 私有辅助实现

    private func activateSystemRoute(persist: Bool) {
        mode = .system
        directState = .idle
        proxyStatus = confirmedProxy != nil ? .connected : .fillIn
        routingTransport.applyStrategy(.system)
        publishActiveProxyConfiguration(nil, identity: nil)
        if persist {
            persistCurrentConfig()
        }
    }

    private func startDirectEngineAndActivate() {
        directState = .starting
        let initialECH = cachedECHConfig.get()
        let store = self.configStore
        let cacheBox = self.cachedECHConfig

        do {
            try directEngine.start(initialECHBase64: initialECH) { refreshedBase64 in
                let trimmed = refreshedBase64.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return }
                cacheBox.set(trimmed)
                try? store.updateCachedECHConfig(trimmed)
            }
            directState = .active
            routingTransport.applyStrategy(.direct(engine: directEngine))
        } catch {
            let reason = Self.directStartFailureMessage(for: error)
            directState = .failed(reason)
            routingTransport.applyStrategy(.directUnavailable(reason: reason))
        }
    }

    private func mutateDraft(_ edit: (inout ProxyDraft) -> Void) {
        var next = draft
        edit(&next)
        guard next != draft else { return }
        draft = next

        cancelInFlightProxyProbe()

        if confirmedProxy != nil {
            proxyStatus = draftMatchesConfirmed() ? .connected : .changed
        } else {
            proxyStatus = .fillIn
        }

        persistCurrentConfig()
    }

    private func finishProxyProbe(
        result: ProxyProbeResult,
        candidateConfig: ProxyConfig,
        candidateCredentials: ProxyCredentials?,
        probeGeneration: UInt64,
        switchGeneration: UInt64
    ) {
        guard self.probeGeneration == probeGeneration,
              self.userSwitchGeneration == switchGeneration,
              self.mode == .proxy,
              !Task.isCancelled else {
            return
        }
        probeTask = nil

        switch result {
        case .reachable:
            guard let proxyConfiguration = ProxyConfigurationBuilder.makeConfiguration(
                for: candidateConfig,
                credentials: candidateCredentials
            ) else {
                proxyStatus = .unreachable("代理地址或端口无效")
                return
            }

            let previousConfirmed = confirmedProxy
            let previousCredentials = confirmedCredentials
            let previousKeychainCredentials: ProxyCredentials?
            if previousConfirmed?.authEnabled == true {
                if let previousCredentials, previousCredentials.isNonEmpty {
                    previousKeychainCredentials = previousCredentials
                } else {
                    previousKeychainCredentials = (try? credentialStore.loadCredentials())
                        .flatMap { $0.isNonEmpty ? $0 : nil }
                }
            } else {
                previousKeychainCredentials = nil
            }

            if candidateConfig.authEnabled {
                guard let credentials = candidateCredentials, credentials.isNonEmpty else {
                    proxyStatus = .unreachable("请填写完整的代理用户名和密码")
                    return
                }
                do {
                    try credentialStore.saveCredentials(credentials)
                } catch {
                    lastStorageFailure = .storage
                    proxyStatus = .unreachable("无法将代理凭据写入系统钥匙串")
                    return
                }
            } else {
                try? credentialStore.deleteCredentials()
            }

            confirmedProxy = candidateConfig
            confirmedCredentials = candidateConfig.authEnabled ? candidateCredentials : nil

            let persistedOK = persistCurrentConfig()
            guard persistedOK else {
                confirmedProxy = previousConfirmed
                confirmedCredentials = previousCredentials
                if let previousKeychainCredentials {
                    try? credentialStore.saveCredentials(previousKeychainCredentials)
                } else if candidateConfig.authEnabled {
                    try? credentialStore.deleteCredentials()
                }
                proxyStatus = .unreachable("无法保存代理配置，请重试")
                return
            }

            routingTransport.applyStrategy(.proxy(config: candidateConfig, configuration: proxyConfiguration))
            publishActiveProxyConfiguration(
                proxyConfiguration,
                identity: ActiveProxyIdentity(config: candidateConfig, credentials: confirmedCredentials)
            )
            proxyStatus = .connected
            resetConnectivityCheck()

        case .noLocalNetwork:
            proxyStatus = .noLocalNetwork

        case .unreachable(let message):
            proxyStatus = .unreachable(message)
        }
    }

    private func canActivateProxy(_ config: ProxyConfig, credentials: ProxyCredentials?) -> Bool {
        guard config.isValid else { return false }
        if config.authEnabled {
            return credentials?.isNonEmpty == true
        }
        return true
    }

    @discardableResult
    private func activateProxyTransport(_ config: ProxyConfig, credentials: ProxyCredentials?) -> Bool {
        guard let proxyConfiguration = ProxyConfigurationBuilder.makeConfiguration(
            for: config,
            credentials: credentials
        ) else {
            return false
        }
        routingTransport.applyStrategy(.proxy(config: config, configuration: proxyConfiguration))
        publishActiveProxyConfiguration(
            proxyConfiguration,
            identity: ActiveProxyIdentity(config: config, credentials: config.authEnabled ? credentials : nil)
        )
        return true
    }

    private func clearActiveProxyConfigurationIfNeeded() {
        publishActiveProxyConfiguration(nil, identity: nil)
    }

    private func publishActiveProxyConfiguration(
        _ configuration: ProxyConfiguration?,
        identity: ActiveProxyIdentity?
    ) {
        let changed = activeProxyIdentity != identity
        activeProxyIdentity = identity
        activeProxyConfiguration = configuration
        if changed {
            onProxyConfigurationChanged?(configuration)
        }
    }

    private func draftMatchesConfirmed() -> Bool {
        guard let confirmed = confirmedProxy else { return false }
        let sanitizedHost = ProxyDraft.sanitizeHost(draft.host)
        let parsedPort = Int(draft.portText.trimmingCharacters(in: .whitespacesAndNewlines))
        guard draft.kind == confirmed.kind,
              sanitizedHost == confirmed.host,
              parsedPort == confirmed.port,
              draft.authEnabled == confirmed.authEnabled else {
            return false
        }
        if confirmed.authEnabled {
            let expectedUser = confirmedCredentials?.trimmedUsername ?? ""
            let expectedPass = confirmedCredentials?.password ?? ""
            return draft.username.trimmingCharacters(in: .whitespacesAndNewlines) == expectedUser
                && draft.password == expectedPass
        }
        return true
    }

    private func cancelInFlightProxyProbe() {
        probeGeneration &+= 1
        probeTask?.cancel()
        probeTask = nil
    }

    private func resetConnectivityCheck() {
        checkGeneration &+= 1
        checkTask?.cancel()
        checkTask = nil
        diagnosticState = .idle
        refreshLocalAuthStatus()
    }

    private static func localAuthResult(from snapshot: DiagnosticLocalSessionSnapshot) -> AuthCheckResult {
        switch snapshot {
        case .guest:
            .guest
        case .storageError:
            .storageError
        case .loggedIn(_, _, let webSession):
            .loggedIn(token: .localPresent, webSession: webSession)
        }
    }

    private static func localSnapshot(from result: AuthCheckResult) -> AuthCheckResult {
        switch result {
        case .guest:
            .guest
        case .storageError:
            .storageError
        case .loggedIn(_, let webSession):
            .loggedIn(token: .localPresent, webSession: webSession)
        }
    }

    @discardableResult
    private func persistCurrentConfig() -> Bool {
        let snapshot = NetRoutePersistedConfig(
            mode: mode,
            confirmedProxy: confirmedProxy,
            draftNonSecret: draft.nonSecretSnapshot,
            cachedECHConfigBase64: cachedECHConfig.get()
        )
        do {
            try configStore.save(snapshot)
            lastStorageFailure = nil
            return true
        } catch {
            lastStorageFailure = .storage
            return false
        }
    }

    private static func validationFailureMessage(for error: ProxyDraftValidationError) -> String {
        switch error {
        case .emptyHost:
            "请填写代理地址"
        case .invalidHost:
            "代理地址格式无效"
        case .emptyPort:
            "请填写代理端口"
        case .invalidPort:
            "端口须在 1 到 65535 之间"
        case .missingCredentials:
            "已开启身份验证，请填写用户名和密码"
        }
    }

    private static func directStartFailureMessage(for error: any Error) -> String {
        if let echError = error as? DirectECHError {
            switch echError {
            case .failedToStart(let message),
                 .echFailed(let message),
                 .invalidArgument(let message),
                 .hostNotAllowed(let message):
                return message
            case .engineStopped:
                return "直连核心未运行"
            }
        }
        return "直连核心启动失败，请重试"
    }
}
