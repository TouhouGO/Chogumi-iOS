import ChogumiModel
import ChogumiNetwork
import Foundation
import Synchronization

/// 会话级 NSFW 可见性判定：以服务端 `/p1/privacy` 计算的 `allowNsfw` 为准，未登录与未知状态严格按关闭处理。
public protocol NsfwControlling: Sendable {
    func showNsfw(for session: AccountSession) async -> Bool
}

public protocol NsfwPreferenceStorageBackend: Sendable {
    func loadAll() throws -> [String: NsfwPreference]
    func saveAll(_ map: [String: NsfwPreference]) throws
}

public struct FileNsfwPreferenceBackend: NsfwPreferenceStorageBackend {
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
        return baseDir
            .appending(path: "ChogumiAuth", directoryHint: .isDirectory)
            .appending(path: "chogumi_nsfw_preferences.json")
    }

    public func loadAll() throws -> [String: NsfwPreference] {
        guard FileManager.default.fileExists(atPath: fileURL.path(percentEncoded: false)) else {
            return [:]
        }
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch {
            throw Failure.storage
        }
        return (try? bangumiJSONDecoder().decode([String: NsfwPreference].self, from: data)) ?? [:]
    }

    public func saveAll(_ map: [String: NsfwPreference]) throws {
        do {
            let parent = fileURL.deletingLastPathComponent()
            if !FileManager.default.fileExists(atPath: parent.path(percentEncoded: false)) {
                try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
                var dirValues = URLResourceValues()
                dirValues.isExcludedFromBackup = true
                var mutableParent = parent
                try mutableParent.setResourceValues(dirValues)
            }
            let data = try bangumiJSONEncoder().encode(map)
            try data.write(to: fileURL, options: [.atomic])
            var fileValues = URLResourceValues()
            fileValues.isExcludedFromBackup = true
            var mutableURL = fileURL
            try mutableURL.setResourceValues(fileValues)
        } catch {
            throw Failure.storage
        }
    }
}

public final class InMemoryNsfwPreferenceBackend: NsfwPreferenceStorageBackend {
    private struct State: Sendable {
        var map: [String: NsfwPreference]
        var loadError: (any Error)?
        var saveError: (any Error)?
    }

    private let state: Mutex<State>

    public init(initial: [String: NsfwPreference] = [:]) {
        self.state = Mutex(State(map: initial, loadError: nil, saveError: nil))
    }

    public func setLoadError(_ error: (any Error)?) {
        state.withLock { $0.loadError = error }
    }

    public func setSaveError(_ error: (any Error)?) {
        state.withLock { $0.saveError = error }
    }

    public func loadAll() throws -> [String: NsfwPreference] {
        try state.withLock { state in
            if let error = state.loadError { throw error }
            return state.map
        }
    }

    public func saveAll(_ map: [String: NsfwPreference]) throws {
        try state.withLock { state in
            if let error = state.saveError { throw error }
            state.map = map
        }
    }
}

/// 服务端 NSFW 隐私偏好的按账号缓存仓库（真源是 `/p1/privacy`，写失败时走网页 `/settings` 表单并回读确认）。
///
/// - 经 `WriteFence` 保护：登录同步读取晚到时绝不覆盖用户手动切换的新值；
/// - 仅在服务端明确拒绝修改 NSFW 偏好（`.rejected(.nsfwSettingNotAllowed)`）时记录 `canSetNsfwSubject = false` 且保留旧值；
///   缺少令牌权限（`.tokenScopeMissing`）与未知 403 不改动账号可修改性；
/// - 5xx 或超时走幂等网页补偿（`onWebIfUnconfirmed`），回读确认 `showNsfwSubject == value` 后才算成功；
/// - 未登录、无缓存或存储故障时 `showNsfw` 恒返回 `false`（安全关闭）。
public final class NsfwPreferenceRepository: NsfwControlling, Sendable {
    private actor Storage {
        private let backend: any NsfwPreferenceStorageBackend
        private var cache: [String: NsfwPreference]?

        init(backend: any NsfwPreferenceStorageBackend) {
            self.backend = backend
        }

        func read(userId: Int) throws -> NsfwPreference? {
            try ensureLoaded()[String(userId)]
        }

        /// 写入新偏好并返回 `allowNsfw` 是否发生变化。
        func write(userId: Int, preference: NsfwPreference) throws -> Bool {
            var map = try ensureLoaded()
            let previous = map[String(userId)]
            map[String(userId)] = preference
            do {
                try backend.saveAll(map)
            } catch let failure as Failure {
                throw failure
            } catch {
                throw Failure.storage
            }
            cache = map
            return previous?.allowNsfw != preference.allowNsfw
        }

        func markCannotSet(userId: Int) throws {
            var map = try ensureLoaded()
            let existing = map[String(userId)]
            map[String(userId)] = NsfwPreference(
                allowNsfw: existing?.allowNsfw ?? false,
                showNsfwSubject: existing?.showNsfwSubject ?? false,
                canSetNsfwSubject: false
            )
            do {
                try backend.saveAll(map)
            } catch let failure as Failure {
                throw failure
            } catch {
                throw Failure.storage
            }
            cache = map
        }

        private func ensureLoaded() throws -> [String: NsfwPreference] {
            if let cache {
                return cache
            }
            let loaded: [String: NsfwPreference]
            do {
                loaded = try backend.loadAll()
            } catch let failure as Failure {
                throw failure
            } catch {
                throw Failure.storage
            }
            cache = loaded
            return loaded
        }
    }

    private let storage: Storage
    private let privacyAPI: PrivacyAPI
    private let tokenStore: TokenStore
    private let webSessions: WebSessionRepository
    private let fence = WriteFence<P1PrivacyDTO>()
    private let changeSubscribers = Mutex<[UUID: AsyncStream<Void>.Continuation]>([:])

    public init(
        backend: any NsfwPreferenceStorageBackend = InMemoryNsfwPreferenceBackend(),
        privacyAPI: PrivacyAPI,
        tokenStore: TokenStore,
        webSessions: WebSessionRepository
    ) {
        self.storage = Storage(backend: backend)
        self.privacyAPI = privacyAPI
        self.tokenStore = tokenStore
        self.webSessions = webSessions
    }

    public func showNsfw(for session: AccountSession) async -> Bool {
        (try? await cached(session: session)?.allowNsfw) ?? false
    }

    /// 监听已缓存的 `allowNsfw` 变化（供放送提醒在用户关闭 NSFW 后立刻清理锁屏与待发队列）。
    public func observeChanges() -> AsyncStream<Void> {
        AsyncStream { continuation in
            let id = UUID()
            self.changeSubscribers.withLock { $0[id] = continuation }
            continuation.onTermination = { [weak self] _ in
                self?.changeSubscribers.withLock { _ = $0.removeValue(forKey: id) }
            }
        }
    }

    private func notifyAllowanceChanged() {
        let continuations = changeSubscribers.withLock { Array($0.values) }
        for continuation in continuations {
            continuation.yield(())
        }
    }

    public func cached(session: AccountSession? = nil) async throws -> NsfwPreference? {
        let owner: AccountSession
        if let session {
            owner = session
        } else {
            owner = try await tokenStore.session()
        }
        guard owner.isAuthenticated, let userId = owner.userId else { return nil }
        try await tokenStore.requireCurrent(owner)
        let value = try await storage.read(userId: userId)
        try await tokenStore.requireCurrent(owner)
        return value
    }

    /// 从 `/p1/privacy` 刷新当前账号偏好；失败保留既有缓存不清空。
    public func refresh(session knownSession: AccountSession? = nil) async throws(CancellationError) -> Outcome<NsfwPreference> {
        try await execute(knownSession: knownSession) { session, token, persist in
            try await self.fence.read(
                for: session,
                fetch: {
                    try await self.privacyAPI.getPrivacy(accessToken: token)
                },
                publish: persist
            )
        }
    }

    /// 切换 `show_nsfw_subject`：403 标记不可改；5xx 或超时走网页 `/settings` 表单并回读确认。
    public func setShowNsfw(
        _ value: Bool,
        session knownSession: AccountSession? = nil
    ) async throws(CancellationError) -> Outcome<NsfwPreference> {
        try await execute(
            knownSession: knownSession,
            onForbidden: { currentSession, userId in
                try await self.fence.write(for: currentSession) {
                    try await self.tokenStore.commitForSession(currentSession) {
                        try await self.storage.markCannotSet(userId: userId)
                    }
                }
            }
        ) { session, token, persist in
            let written = try await outcomeOf {
                try await self.privacyAPI.patchShowNsfw(accessToken: token, value: value)
            }.onWebIfUnconfirmed(reason: .privacySettingUnavailable) {
                try await self.webSessions.setShowNsfw(knownSession: session, show: value)
                let readBack = try await self.tokenStore.withSessionToken(knownSession: session) { _, readToken in
                    try await self.privacyAPI.getPrivacy(accessToken: readToken)
                }
                guard readBack.preferences.showNsfwSubject == value else {
                    throw Failure.rejected(.privacySettingUnavailable)
                }
                return readBack
            }
            switch written {
            case .success(let dto):
                try await self.fence.write(for: session) {
                    try await persist(dto)
                }
                return dto
            case .failed(let failure):
                throw failure
            }
        }
    }

    private func execute(
        knownSession: AccountSession?,
        onForbidden: (@Sendable (AccountSession, Int) async throws -> Void)? = nil,
        operation: @escaping @Sendable (
            AccountSession,
            String?,
            @escaping @Sendable (P1PrivacyDTO) async throws -> Void
        ) async throws -> P1PrivacyDTO
    ) async throws(CancellationError) -> Outcome<NsfwPreference> {
        let sessionOutcome = try await outcomeOf {
            if let knownSession {
                return knownSession
            }
            return try await self.tokenStore.session()
        }
        guard case .success(let session) = sessionOutcome else {
            if case .failed(let failure) = sessionOutcome {
                return .failed(failure)
            }
            return .failed(.unknown)
        }
        guard session.isAuthenticated, let userId = session.userId else {
            return .failed(.notLoggedIn)
        }

        return try await outcomeOf {
            try await self.tokenStore.withSessionToken(knownSession: session) { currentSession, token in
                let persist: @Sendable (P1PrivacyDTO) async throws -> Void = { dto in
                    let pref = Self.toPreference(dto)
                    let changed = try await self.tokenStore.commitForSession(currentSession) {
                        try await self.storage.write(userId: userId, preference: pref)
                    }
                    if changed {
                        self.notifyAllowanceChanged()
                    }
                }
                let result = try await outcomeOf {
                    try await operation(currentSession, token, persist)
                }
                if case .failed(.rejected(.nsfwSettingNotAllowed)) = result, let onForbidden {
                    try await onForbidden(currentSession, userId)
                }
                switch result {
                case .success(let dto):
                    return Self.toPreference(dto)
                case .failed(let failure):
                    throw failure
                }
            }
        }
    }

    private static func toPreference(_ dto: P1PrivacyDTO) -> NsfwPreference {
        NsfwPreference(
            allowNsfw: dto.preferences.allowNsfw,
            showNsfwSubject: dto.preferences.showNsfwSubject,
            canSetNsfwSubject: dto.preferences.canSetNsfwSubject
        )
    }
}

/// NSFW 偏好的唯一会话刷新观察器：严格按 `session.isAuthenticated ? session.generation : nil` 去重，
/// 确保启动恢复、直接换号、同号重登都会触发刷新，且单次失败不会终止长期观察。
public final class NsfwPreferenceSynchronizer: Sendable {
    private let task: Mutex<Task<Void, Never>?> = Mutex(nil)

    public init(
        tokenStore: TokenStore,
        nsfwRepository: NsfwPreferenceRepository
    ) {
        let observer = Task {
            let stream = await tokenStore.sessionsWhenAvailable()
            var hasEmitted = false
            var lastGeneration: Int64?
            for await session in stream {
                if Task.isCancelled { break }
                let generation: Int64? = session.isAuthenticated ? session.generation : nil
                if hasEmitted && generation == lastGeneration {
                    continue
                }
                hasEmitted = true
                lastGeneration = generation
                if generation != nil {
                    _ = try? await nsfwRepository.refresh(session: session)
                }
            }
        }
        self.task.withLock { $0 = observer }
    }

    deinit {
        task.withLock { $0?.cancel() }
    }

    public func stop() {
        task.withLock {
            $0?.cancel()
            $0 = nil
        }
    }
}

public struct StaticNsfwFilter: NsfwControlling {
    private let evaluator: @Sendable (AccountSession) -> Bool

    public init(showNsfw: Bool = false) {
        self.evaluator = { _ in showNsfw }
    }

    public init(_ evaluator: @escaping @Sendable (AccountSession) -> Bool) {
        self.evaluator = evaluator
    }

    public func showNsfw(for session: AccountSession) async -> Bool {
        evaluator(session)
    }
}
