import ChogumiModel
import ChogumiNetwork
import Foundation
import Synchronization

/// 不透明的账号密码登录上下文：把网页登录态留在数据层，上层仅原样传回 `AuthRepository`。
public final class LoginAttempt: Sendable {
    let web: WebLoginAttempt

    init(web: WebLoginAttempt) {
        self.web = web
    }
}

/// 账号密码登录的图片验证码（GIF）及所属登录上下文。
public struct PasswordCaptcha: Sendable {
    public let attempt: LoginAttempt
    public let imageData: Data

    public init(attempt: LoginAttempt, imageData: Data) {
        self.attempt = attempt
        self.imageData = imageData
    }
}

/// 等待交给登录页的一次失败；原因相同的两次失败也有不同身份。
public struct PendingLoginFailure: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let reason: Failure

    public init(id: UUID = UUID(), reason: Failure) {
        self.id = id
        self.reason = reason
    }
}

/// 单次账号密码或 Access Token 登录尝试的结果（与可被观察者消费的队列解耦）。
public enum LoginAttemptResult: Sendable, Equatable {
    case authenticated
    case failed(PendingLoginFailure)
    case superseded
}

/// 单次浏览器 OAuth 回调处理结果（独立于可被观察者消费的 `pendingLoginError` 队列）。
public enum OAuthCallbackResult: Sendable, Equatable {
    case authenticated
    case failed(PendingLoginFailure)
    case ignored
}

/// 本地会话状态唯一真源与登录/登出流程编排仓库。
///
/// - 启动初始化与游客态严格区分；发现上次登录中途被杀留下的「有令牌无账号」残片时主动清理；
/// - 账号密码登录、浏览器 OAuth 回调与手动 Access Token 登录共用串行登录锁，按尝试轮次与 `oauthStateLock` 隔离 `state` 消费与清理；
/// - 登出仅清本地凭据，不删按账号隔离的本地缓存。
public final class AuthRepository: Sendable {
    private enum CallbackPrecheck: Sendable {
        case ignore
        case mismatch
        case checkStore
    }

    private enum CallbackVerifyOutcome: Sendable {
        case matched(AccountSession)
        case failed(PendingLoginFailure)
        case ignored
    }

    private actor State {
        let restoredRoundID = UUID()
        var currentRoundID: UUID
        var pendingBrowserState: String?
        var snapshot: Load<AccountSession> = .pending
        var isLoginProcessing = false
        var pendingLoginError: PendingLoginFailure?
        var continuations: [UUID: AsyncStream<Load<AccountSession>>.Continuation] = [:]
        var loginErrorContinuations: [UUID: AsyncStream<PendingLoginFailure?>.Continuation] = [:]

        init() {
            self.currentRoundID = restoredRoundID
        }

        func setSnapshot(_ next: Load<AccountSession>) {
            guard snapshot != next else { return }
            snapshot = next
            for continuation in continuations.values {
                continuation.yield(next)
            }
        }

        func setLoginProcessing(_ processing: Bool) {
            isLoginProcessing = processing
        }

        func beginRound(browserState: String? = nil) -> UUID {
            let next = UUID()
            currentRoundID = next
            pendingBrowserState = browserState
            publishLoginError(nil)
            return next
        }

        func currentRound() -> UUID {
            currentRoundID
        }

        func hasPendingBrowserState() -> Bool {
            pendingBrowserState != nil
        }

        func clearPendingBrowserState(ifMatching expected: String) {
            if pendingBrowserState == expected {
                pendingBrowserState = nil
            }
        }

        func abandonRound() -> Bool {
            let hadPending = currentRoundID == restoredRoundID || pendingBrowserState != nil
            _ = beginRound(browserState: nil)
            return hadPending
        }

        func precheckCallbackState(
            owner: UUID,
            state: String,
            statePrefix: String
        ) -> CallbackPrecheck {
            guard owner == currentRoundID else {
                return .ignore
            }
            if owner == restoredRoundID {
                return .checkStore
            }
            guard let expected = pendingBrowserState else {
                return .ignore
            }
            if expected == state {
                return .checkStore
            }
            return state.hasPrefix(statePrefix) ? .ignore : .mismatch
        }

        func finishCallbackMatch(owner: UUID) -> Bool {
            guard owner == currentRoundID else {
                return false
            }
            pendingBrowserState = nil
            publishLoginError(nil)
            return true
        }

        @discardableResult
        func updateLoginError(owner: UUID, reason: Failure?) -> PendingLoginFailure? {
            guard owner == currentRoundID else {
                return nil
            }
            let next = reason.map { PendingLoginFailure(reason: $0) }
            publishLoginError(next)
            return next
        }

        func claimLoginError(_ pending: PendingLoginFailure) -> Bool {
            guard pendingLoginError == pending else {
                return false
            }
            publishLoginError(nil)
            return true
        }

        func makeStream() -> AsyncStream<Load<AccountSession>> {
            let id = UUID()
            let current = snapshot
            let (stream, continuation) = AsyncStream<Load<AccountSession>>.makeStream()
            continuations[id] = continuation
            continuation.onTermination = { [weak self] _ in
                Task { await self?.removeContinuation(id) }
            }
            continuation.yield(current)
            return stream
        }

        func makeLoginErrorStream() -> AsyncStream<PendingLoginFailure?> {
            let id = UUID()
            let current = pendingLoginError
            let (stream, continuation) = AsyncStream<PendingLoginFailure?>.makeStream()
            loginErrorContinuations[id] = continuation
            continuation.onTermination = { [weak self] _ in
                Task { await self?.removeLoginErrorContinuation(id) }
            }
            continuation.yield(current)
            return stream
        }

        private func publishLoginError(_ next: PendingLoginFailure?) {
            pendingLoginError = next
            for continuation in loginErrorContinuations.values {
                continuation.yield(next)
            }
        }

        private func removeContinuation(_ id: UUID) {
            continuations.removeValue(forKey: id)
        }

        private func removeLoginErrorContinuation(_ id: UUID) {
            loginErrorContinuations.removeValue(forKey: id)
        }
    }

    private let authAPI: AuthAPI
    private let userAPI: UserAPI
    private let webLoginAPI: WebLoginAPI
    private let webSessions: WebSessionRepository
    private let tokenStore: TokenStore

    private let state = State()
    private let statePrefix = "\(UUID().uuidString)."
    private let initLock = AsyncSerialLock()
    private let loginLock = AsyncSerialLock()
    private let oauthStateLock = AsyncSerialLock()
    private let sessionObserver = Mutex<Task<Void, Never>?>(nil)

    public init(
        authAPI: AuthAPI,
        userAPI: UserAPI,
        webLoginAPI: WebLoginAPI,
        webSessions: WebSessionRepository,
        tokenStore: TokenStore
    ) {
        self.authAPI = authAPI
        self.userAPI = userAPI
        self.webLoginAPI = webLoginAPI
        self.webSessions = webSessions
        self.tokenStore = tokenStore
    }

    deinit {
        sessionObserver.withLock { $0?.cancel() }
    }

    public var currentSessionState: SessionState {
        get async { await state.snapshot.sessionState }
    }

    public var isLoggedIn: Bool {
        get async {
            if case .authenticated = await state.snapshot.sessionState {
                return true
            }
            return false
        }
    }

    public var isLoginProcessing: Bool {
        get async { await state.isLoginProcessing }
    }

    public var pendingLoginError: PendingLoginFailure? {
        get async { await state.pendingLoginError }
    }

    public var lastLoginError: Failure? {
        get async { await state.pendingLoginError?.reason }
    }

    public func sessionSnapshots() async -> AsyncStream<Load<AccountSession>> {
        await state.makeStream()
    }

    public func sessionStates() async -> AsyncStream<SessionState> {
        let snapshots = await sessionSnapshots()
        let (stream, continuation) = AsyncStream<SessionState>.makeStream()
        let relay = Task {
            var previous: SessionState?
            for await snapshot in snapshots {
                let next = snapshot.sessionState
                if previous != next {
                    previous = next
                    continuation.yield(next)
                }
            }
            continuation.finish()
        }
        continuation.onTermination = { _ in relay.cancel() }
        return stream
    }

    public func loginErrors() async -> AsyncStream<PendingLoginFailure?> {
        await state.makeLoginErrorStream()
    }

    public func claimLoginError(_ pending: PendingLoginFailure) async -> Bool {
        await state.claimLoginError(pending)
    }

    /// 离开登录流程时使在途结果失去提示资格，并清理本次尚未回来的浏览器授权 `state`（不动随后新发起的授权）。
    public func abandonLogin() async {
        await invalidatePendingOAuthState()
    }

    /// 恢复本机会话：若存在「有令牌无账号信息」的中断残留则立即清理并落回 `.unauthenticated`。
    public func ensureInitialized() async throws(CancellationError) {
        try await initializeSession(retrying: false)
    }

    public func retryInitialization() async throws(CancellationError) {
        try await initializeSession(retrying: true)
    }

    private func initializeSession(retrying: Bool) async throws(CancellationError) {
        try await initLock.withCancellationLock { () async throws(CancellationError) in
            let current = await self.state.snapshot.sessionState
            guard current == .initializing || current == .initializationError else { return }
            if retrying { await self.state.setSnapshot(.pending) }

            let outcome = try await outcomeOf {
                let session = try await self.tokenStore.session()
                if session.hasToken && !session.isAuthenticated {
                    try await self.tokenStore.clear(expected: session)
                    await self.state.setSnapshot(.ready(try await self.tokenStore.session()))
                    return
                }
                try await self.tokenStore.commitForSession(session) {
                    await self.state.setSnapshot(.ready(session))
                }
            }
            if case .failed(let failure) = outcome, failure != .sessionChanged {
                await self.state.setSnapshot(.failed(.storage))
            } else {
                self.startSessionObservation()
            }
        }
    }

    /// 读取当前操作归属会话（游客亦返回明确会话）。
    public func currentSession() async throws(CancellationError) -> Outcome<AccountSession> {
        try await storageOutcomeOf {
            try await self.ensureInitialized()
            return try await self.tokenStore.session()
        }
    }

    /// 构造浏览器 OAuth 授权地址并持久化一次性 `state`。
    /// 同进程前缀只用来静默丢弃过期回调；授权始终取决于一次性核对完整的持久 `state`。
    public func buildAuthorizeURL() async throws -> URL {
        try await ensureInitialized()
        let oauthState = "\(statePrefix)\(UUID().uuidString)"
        try await oauthStateLock.withLock {
            try await self.tokenStore.saveOAuthState(oauthState)
            _ = await self.state.beginRound(browserState: oauthState)
        }
        return authAPI.authorizeURL(state: oauthState)
    }

    /// 作废挂起的浏览器 OAuth 一次性 `state`（支持按 `expectedState` 精准清理以免误删更新一轮授权尝试；在调用任务取消时仍完成落盘清理）。
    public func invalidatePendingOAuthState(expectedState: String? = nil) async {
        await Task.detached(priority: .userInitiated) {
            _ = try? await self.oauthStateLock.withLock {
                if let expectedState {
                    await self.state.clearPendingBrowserState(ifMatching: expectedState)
                    try await self.tokenStore.clearOAuthState(expected: expectedState)
                } else {
                    let hadPending = await self.state.abandonRound()
                    if hadPending, !(await self.state.hasPendingBrowserState()) {
                        try await self.tokenStore.clearOAuthState()
                    }
                }
            }
        }.value
    }

    /// 获取账号密码登录图片验证码；`attempt == nil` 时开启新一轮网页登录上下文。
    public func passwordCaptcha(attempt: LoginAttempt? = nil) async throws(CancellationError) -> Outcome<PasswordCaptcha> {
        try await outcomeOf {
            let current: LoginAttempt
            if let attempt {
                current = attempt
            } else {
                let web = try await self.webLoginAPI.start()
                current = LoginAttempt(web: web)
            }
            let image = try await self.webLoginAPI.captcha(attempt: current.web)
            return PasswordCaptcha(attempt: current, imageData: image)
        }
    }

    /// 账号密码登录：先登录网页拿到 Cookie，再以网页会话完成应用内 OAuth 授权并换取令牌，并返回本次尝试的强类型结果。
    public func loginWithPasswordResult(
        attempt: LoginAttempt,
        email: String,
        password: String,
        captcha: String
    ) async throws(CancellationError) -> LoginAttemptResult {
        try await performDirectLogin(withWeb: attempt.web) {
            try await self.webLoginAPI.signIn(
                attempt: attempt.web,
                email: email,
                password: password,
                captcha: captcha
            )
            let authorizeURL = self.authAPI.authorizeURL(state: UUID().uuidString)
            let code = try await self.webLoginAPI.authorize(attempt: attempt.web, authorizeURL: authorizeURL)
            let token = try await self.authAPI.exchangeCode(code)
            return (token.accessToken, token.refreshToken)
        }
    }

    /// 账号密码登录：先登录网页拿到 Cookie，再以网页会话完成应用内 OAuth 授权并换取令牌。
    @discardableResult
    public func loginWithPassword(
        attempt: LoginAttempt,
        email: String,
        password: String,
        captcha: String
    ) async throws(CancellationError) -> Bool {
        try await loginWithPasswordResult(
            attempt: attempt,
            email: email,
            password: password,
            captcha: captcha
        ) == .authenticated
    }

    /// 处理浏览器 OAuth 回调并返回本次尝试的独立结果（即使失败已被观察者提前领取，仍返回准确失败原因）。
    public func handleOAuthCallbackResult(
        code: String,
        state oauthState: String
    ) async throws(CancellationError) -> OAuthCallbackResult {
        let owner = await state.currentRound()
        return try await loginLock.withCancellationLock { () async throws(CancellationError) in
            switch try await self.verifyCallbackState(owner: owner, state: oauthState) {
            case .ignored:
                return .ignored
            case .failed(let pending):
                return .failed(pending)
            case .matched(let session):
                let result = try await self.performLogin(owner: owner, replacing: session, withWeb: nil) {
                    let token = try await self.authAPI.exchangeCode(code)
                    return (token.accessToken, token.refreshToken)
                }
                switch result {
                case .authenticated:
                    return .authenticated
                case .failed(let pending):
                    return .failed(pending)
                case .superseded:
                    return .ignored
                }
            }
        }
    }

    /// 处理浏览器 OAuth 回调：恢复会话并在登录锁与 `oauthStateLock` 内原子核对消费 `state` 后换取令牌。
    @discardableResult
    public func handleOAuthCallback(code: String, state oauthState: String) async throws(CancellationError) -> Bool {
        try await handleOAuthCallbackResult(code: code, state: oauthState) == .authenticated
    }

    /// 处理浏览器 OAuth 回调携带的错误参数，并返回本次生成的 `PendingLoginFailure`（忽略时返回 `nil`）。
    public func handleOAuthCallbackErrorResult(
        error: String?,
        state oauthState: String
    ) async throws(CancellationError) -> PendingLoginFailure? {
        let owner = await state.currentRound()
        return try await loginLock.withCancellationLock { () async throws(CancellationError) in
            switch try await self.verifyCallbackState(owner: owner, state: oauthState) {
            case .ignored:
                return nil
            case .failed(let pending):
                return pending
            case .matched:
                let failure = oauthCallbackFailure(error)
                return await self.state.updateLoginError(owner: owner, reason: failure)
            }
        }
    }

    /// 处理浏览器 OAuth 回调携带的错误参数：核对并消费 `state` 后按 `oauthCallbackFailure` 记为登录失败，
    /// 防止伪造或过期深链破坏真 `state` 或已登录会话。
    @discardableResult
    public func handleOAuthCallbackError(
        error: String?,
        state oauthState: String
    ) async throws(CancellationError) -> Failure? {
        try await handleOAuthCallbackErrorResult(error: error, state: oauthState)?.reason
    }

    /// 手动 Access Token 登录（仅凭令牌，不含网页 Cookie），并返回本次尝试的强类型结果。
    public func loginWithTokenResult(_ rawToken: String) async throws(CancellationError) -> LoginAttemptResult {
        let trimmed = rawToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .superseded }
        return try await performDirectLogin(withWeb: nil) { (trimmed, nil) }
    }

    /// 手动 Access Token 登录（仅凭令牌，不含网页 Cookie）。
    @discardableResult
    public func loginWithToken(_ rawToken: String) async throws(CancellationError) -> Bool {
        try await loginWithTokenResult(rawToken) == .authenticated
    }

    /// 登出：清空本地凭据与网页 Cookie，保留按账号隔离的缓存数据。
    public func logout() async throws {
        try await oauthStateLock.withLock {
            try await self.tokenStore.clear()
            await self.state.setSnapshot(.ready(try await self.tokenStore.session()))
            _ = await self.state.beginRound()
        }
    }

    // MARK: - Private

    private func startSessionObservation() {
        let tokenStore = self.tokenStore
        sessionObserver.withLock { observer in
            guard observer == nil else { return }
            observer = Task { [weak self] in
                let sessions = await tokenStore.sessionsWhenAvailable()
                for await session in sessions {
                    guard !Task.isCancelled, let self else { break }
                    try? await self.oauthStateLock.withLock {
                        try await tokenStore.commitForSession(session) {
                            await self.state.setSnapshot(.ready(session))
                        }
                    }
                }
            }
        }
    }

    private typealias LoginCredentials = (accessToken: String, refreshToken: String?)

    private func performDirectLogin(
        withWeb webAttempt: WebLoginAttempt?,
        credentials: @escaping @Sendable () async throws -> LoginCredentials
    ) async throws(CancellationError) -> LoginAttemptResult {
        let session = try await currentSession()
        return try await loginLock.withCancellationLock { () async throws(CancellationError) in
            let preparation = try await storageOutcomeOf {
                try await self.oauthStateLock.withLock {
                    if let expected = session.valueOrNil {
                        try await self.tokenStore.requireCurrent(expected)
                    }
                    try await self.tokenStore.clearOAuthState()
                    return await self.state.beginRound()
                }
            }
            switch (preparation, session) {
            case (.success(let owner), .success(let expected)):
                return try await self.performLogin(
                    owner: owner, replacing: expected, withWeb: webAttempt, credentials: credentials
                )
            case (.failed(.sessionChanged), _):
                return .superseded
            case (.failed(let failure), _):
                return .failed(PendingLoginFailure(reason: failure))
            case (.success(let owner), .failed(let failure)):
                let pending = await self.state.updateLoginError(owner: owner, reason: failure)
                return pending.map(LoginAttemptResult.failed) ?? .superseded
            }
        }
    }

    private func verifyCallbackState(
        owner: UUID,
        state oauthState: String
    ) async throws(CancellationError) -> CallbackVerifyOutcome {
        try await ensureInitialized()
        return try await oauthStateLock.withCancellationLock { () async throws(CancellationError) in
            switch await self.state.precheckCallbackState(
                owner: owner,
                state: oauthState,
                statePrefix: self.statePrefix
            ) {
            case .ignore:
                return .ignored
            case .mismatch:
                if let pending = await self.state.updateLoginError(
                    owner: owner,
                    reason: .rejected(.loginCallbackMismatch)
                ) {
                    return .failed(pending)
                }
                return .ignored
            case .checkStore:
                let stored = try await storageOutcomeOf {
                    let session = try await self.tokenStore.session()
                    let match = try await self.tokenStore.consumeOAuthState(oauthState, session: session)
                    return (session, match)
                }
                switch stored {
                case .success(let (session, match)):
                    switch match {
                    case .matched:
                        return await self.state.finishCallbackMatch(owner: owner) ? .matched(session) : .ignored
                    case .mismatch:
                        if let pending = await self.state.updateLoginError(
                            owner: owner,
                            reason: .rejected(.loginCallbackMismatch)
                        ) {
                            return .failed(pending)
                        }
                        return .ignored
                    case .noPending:
                        return .ignored
                    }
                case .failed(let failure):
                    if let pending = await self.state.updateLoginError(owner: owner, reason: failure) {
                        return .failed(pending)
                    }
                    return .ignored
                }
            }
        }
    }

    private func performLogin(
        owner: UUID,
        replacing expected: AccountSession,
        withWeb webAttempt: WebLoginAttempt?,
        credentials: @escaping @Sendable () async throws -> LoginCredentials
    ) async throws(CancellationError) -> LoginAttemptResult {
        await state.setLoginProcessing(true)
        let outcome: Outcome<Void>
        do {
            outcome = try await outcomeOf {
                try await self.tokenStore.requireCurrent(expected)
                let (rawToken, refreshToken) = try await credentials()
                try Task.checkCancellation()
                let accessToken = rawToken.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !accessToken.isEmpty else { throw Failure.badResponse }
                let me = try await self.userAPI.getMe(accessToken: accessToken)
                guard me.id > 0, !me.username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw Failure.badResponse
                }
                let sealedCookie: String?
                if let webAttempt {
                    guard let cookie = self.webSessions.sealedCookie(for: webAttempt.session) else {
                        throw Failure.storage
                    }
                    sealedCookie = cookie
                } else {
                    sealedCookie = nil
                }
                try await self.oauthStateLock.withLock {
                    guard await self.state.currentRound() == owner else { throw SessionChangedError() }
                    let session = try await self.tokenStore.installAuthenticatedSession(
                        replacing: expected,
                        accessToken: accessToken,
                        refreshToken: refreshToken,
                        userId: me.id,
                        username: me.username,
                        sealedWebCookie: sealedCookie
                    )
                    await self.state.setSnapshot(.ready(session))
                }
            }
        } catch {
            await state.setLoginProcessing(false)
            throw error
        }
        await state.setLoginProcessing(false)

        switch outcome {
        case .success:
            return .authenticated
        case .failed(.sessionChanged):
            return .superseded
        case .failed(let failure):
            let pending = await state.updateLoginError(owner: owner, reason: failure)
            return pending.map(LoginAttemptResult.failed) ?? .superseded
        }
    }
}
