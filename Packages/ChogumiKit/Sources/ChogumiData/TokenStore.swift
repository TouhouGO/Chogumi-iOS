import ChogumiModel
import Foundation
import Synchronization

/// 持久化的令牌与会话快照；与偏好设置物理隔离并排除云备份。
public struct StoredTokenSnapshot: Codable, Sendable, Equatable {
    public var generation: Int64
    public var accessToken: String?
    public var refreshToken: String?
    public var userId: Int?
    public var username: String?
    public var oauthState: String?
    public var oauthSessionGeneration: Int64?
    public var sealedWebCookie: String?

    public init(
        generation: Int64 = 0,
        accessToken: String? = nil,
        refreshToken: String? = nil,
        userId: Int? = nil,
        username: String? = nil,
        oauthState: String? = nil,
        oauthSessionGeneration: Int64? = nil,
        sealedWebCookie: String? = nil
    ) {
        self.generation = generation
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.userId = userId
        self.username = username
        self.oauthState = oauthState
        self.oauthSessionGeneration = oauthSessionGeneration
        self.sealedWebCookie = sealedWebCookie
    }

    public func toSession() -> AccountSession {
        AccountSession(
            generation: generation,
            userId: userId,
            username: username,
            hasToken: !(accessToken?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        )
    }
}

/// 令牌库持久化后端接口。
public protocol TokenStorageBackend: Sendable {
    func load() throws -> StoredTokenSnapshot?
    func save(_ snapshot: StoredTokenSnapshot) throws
}

/// 基于本地独立 JSON 文件的持久化后端，自动对目录与文件设置排除系统备份。
public struct FileTokenStorageBackend: TokenStorageBackend {
    private let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public static func defaultFileURL() throws -> URL {
        let baseDir = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let dir = baseDir.appending(path: "ChogumiAuth", directoryHint: .isDirectory)
        return dir.appending(path: "chogumi_tokens.json")
    }

    public func load() throws -> StoredTokenSnapshot? {
        guard FileManager.default.fileExists(atPath: fileURL.path(percentEncoded: false)) else {
            return nil
        }
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch {
            throw Failure.storage
        }
        do {
            return try JSONDecoder().decode(StoredTokenSnapshot.self, from: data)
        } catch {
            // 文件损坏按未登录重置，不影响偏好设置。
            return nil
        }
    }

    public func save(_ snapshot: StoredTokenSnapshot) throws {
        do {
            let parent = fileURL.deletingLastPathComponent()
            if !FileManager.default.fileExists(atPath: parent.path(percentEncoded: false)) {
                try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
            }
            if try parent.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup != true {
                var dirValues = URLResourceValues()
                dirValues.isExcludedFromBackup = true
                var mutableParent = parent
                try mutableParent.setResourceValues(dirValues)
            }
            let data = try JSONEncoder().encode(snapshot)
            try data.write(to: fileURL, options: [.atomic])
        } catch {
            throw Failure.storage
        }
    }
}

/// 内存令牌存储后端，供测试注入确定性读写状态与存储失败故障。
public final class InMemoryTokenStorageBackend: TokenStorageBackend {
    private struct State: Sendable {
        var snapshot: StoredTokenSnapshot?
        var loadError: (any Error)?
        var saveError: (any Error)?
    }

    private let state: Mutex<State>

    public init(initial: StoredTokenSnapshot? = nil) {
        self.state = Mutex(State(snapshot: initial, loadError: nil, saveError: nil))
    }

    public func setLoadError(_ error: (any Error)?) {
        state.withLock { $0.loadError = error }
    }

    public func setSaveError(_ error: (any Error)?) {
        state.withLock { $0.saveError = error }
    }

    public func currentSnapshot() -> StoredTokenSnapshot? {
        state.withLock { $0.snapshot }
    }

    public func load() throws -> StoredTokenSnapshot? {
        try state.withLock { state in
            if let error = state.loadError { throw error }
            return state.snapshot
        }
    }

    public func save(_ snapshot: StoredTokenSnapshot) throws {
        try state.withLock { state in
            if let error = state.saveError { throw error }
            state.snapshot = snapshot
        }
    }
}

/// 一次性 OAuth `state` 核对结果：区分匹配、有待处理但不匹配、以及当前无待处理授权。
public enum OAuthStateMatch: Sendable, Equatable {
    case matched
    case mismatch
    case noPending
}

/// 令牌持久化与账户会话边界：同一账号与凭据的检查、写盘和观察共用隔离状态，防止并发换号串号。
public actor TokenStore {
    private let backend: any TokenStorageBackend
    private let sessionCommitLock = AsyncSerialLock()
    private var cachedSnapshot: StoredTokenSnapshot?
    private var lastPublishedSession: AccountSession?
    private var sessionContinuations: [UUID: AsyncStream<AccountSession>.Continuation] = [:]

    public init(backend: any TokenStorageBackend) {
        self.backend = backend
    }

    public func session() throws -> AccountSession {
        try ensureSnapshot().toSession()
    }

    public func requireSession() throws -> AccountSession {
        let current = try session()
        guard current.isAuthenticated else {
            throw Failure.notLoggedIn
        }
        return current
    }

    public func sessions() throws -> AsyncStream<AccountSession> {
        makeSessionStream(initial: try session())
    }

    /// 首次读盘暂不可用时保留订阅，下一次成功重读或写入后继续发布会话。
    public func sessionsWhenAvailable(
        onInitialReadFailure: (@Sendable () -> Void)? = nil
    ) -> AsyncStream<AccountSession> {
        let initial = try? session()
        let stream = makeSessionStream(initial: initial)
        if initial == nil {
            onInitialReadFailure?()
        }
        return stream
    }

    private func makeSessionStream(initial: AccountSession?) -> AsyncStream<AccountSession> {
        let id = UUID()
        let (stream, continuation) = AsyncStream<AccountSession>.makeStream()
        sessionContinuations[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeSessionContinuation(id) }
        }
        if let initial {
            continuation.yield(initial)
        }
        return stream
    }

    public func viewerIds() throws -> AsyncStream<Int> {
        let sessionStream = try sessions()
        let (stream, continuation) = AsyncStream<Int>.makeStream()
        let relay = Task {
            var lastViewerId: Int?
            for await current in sessionStream {
                let viewerId = current.viewerId
                if lastViewerId != viewerId {
                    lastViewerId = viewerId
                    continuation.yield(viewerId)
                }
            }
            continuation.finish()
        }
        continuation.onTermination = { _ in
            relay.cancel()
        }
        return stream
    }

    public func isCurrent(_ expected: AccountSession) throws -> Bool {
        try session() == expected
    }

    public func requireCurrent(_ expected: AccountSession) throws {
        guard try isCurrent(expected) else {
            throw SessionChangedError()
        }
    }

    /// 本地提交与身份替换共用一把锁。调用方在锁外完成网络请求，锁内只发布已经取得的结果。
    public func commitForSession<T: Sendable>(
        _ expected: AccountSession,
        _ block: @Sendable () async throws -> T
    ) async throws -> T {
        try await sessionCommitLock.withLock {
            try await self.requireCurrent(expected)
            return try await block()
        }
    }

    private func changeSession(
        replacing expected: AccountSession? = nil,
        _ update: @Sendable (inout StoredTokenSnapshot) -> Void
    ) async throws -> AccountSession {
        try await sessionCommitLock.withLock {
            try await self.updateIdentity(replacing: expected, update)
        }
    }

    private func updateIdentity(
        replacing expected: AccountSession?, _ update: @Sendable (inout StoredTokenSnapshot) -> Void
    ) throws -> AccountSession {
        try Task.checkCancellation()
        var snapshot = try ensureSnapshot()
        if let expected, snapshot.toSession() != expected { throw SessionChangedError() }
        update(&snapshot)
        return try commitSnapshot(snapshot)
    }

    /// 在与 `expected` 同一快照下读取访问令牌，防止调度的间隙跨账号读取。
    public func token(for expected: AccountSession) throws -> String? {
        let snapshot = try ensureSnapshot()
        guard snapshot.toSession() == expected else {
            throw SessionChangedError()
        }
        let token = snapshot.accessToken?.trimmingCharacters(in: .whitespacesAndNewlines)
        if expected.isAuthenticated && (token?.isEmpty ?? true) {
            throw Failure.storage
        }
        return token
    }

    public func requireToken(for expected: AccountSession) throws -> String {
        guard let token = try token(for: expected), !token.isEmpty else {
            throw Failure.notLoggedIn
        }
        return token
    }

    public func webCookie(for expected: AccountSession) throws -> String? {
        let snapshot = try ensureSnapshot()
        guard snapshot.toSession() == expected else {
            throw SessionChangedError()
        }
        return snapshot.sealedWebCookie
    }

    public func hasWebSession(for expected: AccountSession) throws -> Bool {
        try webCookie(for: expected) != nil
    }

    @discardableResult
    public func beginSession(accessToken: String, refreshToken: String? = nil) async throws -> AccountSession {
        try await changeSession { snapshot in
            snapshot.generation += 1
            snapshot.accessToken = accessToken
            snapshot.refreshToken = refreshToken
            snapshot.userId = nil
            snapshot.username = nil
            snapshot.sealedWebCookie = nil
        }
    }

    @discardableResult
    public func completeSession(_ expected: AccountSession, userId: Int, username: String) async throws -> AccountSession {
        try await changeSession(replacing: expected) { snapshot in
            snapshot.userId = userId
            snapshot.username = username
        }
    }

    /// 发布已验证的新身份、凭据和网页会话。旧会话在这次写入成功前仍然可用。
    func installAuthenticatedSession(
        replacing expected: AccountSession,
        accessToken: String,
        refreshToken: String?,
        userId: Int,
        username: String,
        sealedWebCookie: String?
    ) async throws -> AccountSession {
        try await changeSession(replacing: expected) { snapshot in
            snapshot.generation += 1
            snapshot.accessToken = accessToken
            snapshot.refreshToken = refreshToken
            snapshot.userId = userId
            snapshot.username = username
            snapshot.sealedWebCookie = sealedWebCookie
            snapshot.oauthState = nil
            snapshot.oauthSessionGeneration = nil
        }
    }

    public func refreshGrant() throws -> (session: AccountSession, accessToken: String?, refreshToken: String)? {
        let snapshot = try ensureSnapshot()
        guard let refreshToken = snapshot.refreshToken, !refreshToken.isEmpty else {
            return nil
        }
        return (snapshot.toSession(), snapshot.accessToken, refreshToken)
    }

    public func refreshSession(_ expected: AccountSession, accessToken: String, refreshToken: String) throws -> Bool {
        guard try isCurrent(expected) else { return false }
        var snapshot = try ensureSnapshot()
        snapshot.accessToken = accessToken
        if !refreshToken.isEmpty {
            snapshot.refreshToken = refreshToken
        }
        try persistSnapshot(snapshot)
        return true
    }

    public func saveWebSession(_ expected: AccountSession, sealedCookie: String) throws {
        try requireCurrent(expected)
        var snapshot = try ensureSnapshot()
        snapshot.sealedWebCookie = sealedCookie
        try persistSnapshot(snapshot)
    }

    public func clearWebSession(_ expected: AccountSession) throws {
        guard try isCurrent(expected) else { return }
        var snapshot = try ensureSnapshot()
        snapshot.sealedWebCookie = nil
        try persistSnapshot(snapshot)
    }

    public func saveOAuthState(_ state: String) throws {
        var snapshot = try ensureSnapshot()
        snapshot.oauthState = state
        snapshot.oauthSessionGeneration = snapshot.generation
        try persistSnapshot(snapshot)
    }

    public func clearOAuthState(expected: String? = nil) throws {
        var snapshot = try ensureSnapshot()
        if let expected, snapshot.oauthState != expected {
            return
        }
        guard snapshot.oauthState != nil else { return }
        snapshot.oauthState = nil
        snapshot.oauthSessionGeneration = nil
        try persistSnapshot(snapshot)
    }

    /// 在同一笔写入里核对并消费 `state`：不匹配时保留真 `state`，无待处理授权时返回 `.noPending`。
    public func consumeOAuthState(_ state: String, session: AccountSession? = nil) throws -> OAuthStateMatch {
        var snapshot = try ensureSnapshot()
        if let session {
            guard snapshot.toSession() == session else { return .noPending }
            if let generation = snapshot.oauthSessionGeneration {
                guard generation == session.generation else { return .noPending }
            } else if session.isAuthenticated {
                return .noPending
            }
        }
        guard let expected = snapshot.oauthState, !expected.isEmpty else {
            return .noPending
        }
        guard !state.isEmpty, expected == state else {
            return .mismatch
        }
        snapshot.oauthState = nil
        snapshot.oauthSessionGeneration = nil
        try persistSnapshot(snapshot)
        return .matched
    }

    public func clear(expected: AccountSession? = nil, clearOAuthState: Bool = true) async throws {
        do {
            _ = try await changeSession(replacing: expected) { snapshot in
                snapshot.generation += 1
                snapshot.accessToken = nil
                snapshot.refreshToken = nil
                snapshot.userId = nil
                snapshot.username = nil
                if clearOAuthState {
                    snapshot.oauthState = nil
                    snapshot.oauthSessionGeneration = nil
                }
                snapshot.sealedWebCookie = nil
            }
        } catch is SessionChangedError {
            return
        }
    }

    /// 会话安全模板：捕获发起时刻的会话与令牌，离开隔离域执行网络请求，结束后核对账号未切换。
    public func withSessionToken<T: Sendable>(
        knownSession: AccountSession? = nil,
        _ operation: @Sendable (AccountSession, String?) async throws -> T
    ) async throws -> T {
        let session = try knownSession ?? session()
        let token = session.hasToken ? try token(for: session) : nil

        let value: T
        do {
            value = try await operation(session, token)
        } catch let cancel as CancellationError {
            throw cancel
        } catch let urlError as URLError where urlError.code == .cancelled && Task.isCancelled {
            throw CancellationError()
        } catch {
            try requireCurrent(session)
            throw error
        }
        try requireCurrent(session)
        return value
    }

    /// 必须登录的写操作模板：固定操作起点的已登录会话，并把结果收口为 `Outcome`。
    public func authenticatedOutcome<T: Sendable>(
        expectedSession: AccountSession? = nil,
        _ operation: @Sendable (AccountSession, String) async throws -> Outcome<T>
    ) async throws(CancellationError) -> Outcome<T> {
        let pinnedSession: AccountSession
        do {
            if let expectedSession {
                guard expectedSession.isAuthenticated else {
                    return .failed(.notLoggedIn)
                }
                try requireCurrent(expectedSession)
                pinnedSession = expectedSession
            } else {
                pinnedSession = try requireSession()
            }
        } catch {
            return .failed(try classifyFailure(error))
        }
        do {
            return try await withSessionToken(knownSession: pinnedSession) { current, token in
                guard let token else { throw Failure.notLoggedIn }
                return try await operation(current, token)
            }
        } catch {
            return .failed(try classifyFailure(error))
        }
    }

    /// 排队串行的已登录写操作模板：在入队前先固定操作起点账号，进锁后再核对会话未切换。
    func queuedAuthenticatedOutcome<T: Sendable>(
        lock: AsyncSerialLock,
        expectedSession: AccountSession? = nil,
        _ operation: @escaping @Sendable (AccountSession, String) async throws -> Outcome<T>
    ) async throws(CancellationError) -> Outcome<T> {
        do {
            let pinnedSession = try expectedSession ?? requireSession()
            return try await lock.withLock {
                try await self.authenticatedOutcome(expectedSession: pinnedSession, operation)
            }
        } catch {
            return .failed(try classifyFailure(error))
        }
    }

    private func ensureSnapshot() throws -> StoredTokenSnapshot {
        if let cachedSnapshot {
            return cachedSnapshot
        }
        let loaded: StoredTokenSnapshot
        do {
            loaded = try backend.load() ?? StoredTokenSnapshot()
        } catch let failure as Failure {
            throw failure
        } catch {
            throw Failure.storage
        }
        cachedSnapshot = loaded
        publishSession(loaded.toSession())
        return loaded
    }

    private func persistSnapshot(_ snapshot: StoredTokenSnapshot) throws {
        do {
            try backend.save(snapshot)
        } catch let failure as Failure {
            throw failure
        } catch {
            throw Failure.storage
        }
        cachedSnapshot = snapshot
    }

    private func commitSnapshot(_ snapshot: StoredTokenSnapshot) throws -> AccountSession {
        try persistSnapshot(snapshot)
        let nextSession = snapshot.toSession()
        publishSession(nextSession)
        return nextSession
    }

    private func publishSession(_ nextSession: AccountSession) {
        if lastPublishedSession != nextSession {
            lastPublishedSession = nextSession
            for continuation in sessionContinuations.values {
                continuation.yield(nextSession)
            }
        }
    }

    private func removeSessionContinuation(_ id: UUID) {
        sessionContinuations.removeValue(forKey: id)
    }
}
