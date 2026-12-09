import ChogumiModel
import ChogumiNetwork
import Foundation
import Synchronization

/// 某账号的绝交名单读写来源（供 `UserRepository` 判定与写后落盘）。
public protocol BlockedUsersSource: Sendable {
    func of(session: AccountSession) async throws -> BlockedUsers
    func record(session: AccountSession, ids: [Int]) async throws
    func changes(session: AccountSession) async throws -> AsyncStream<BlockedUsers>
}

/// 当前账号的绝交名单实时流（供楼层页面、时间线与帖子列表动态过滤）。
public protocol BlockedUsersFeed: Sendable {
    func current() -> AsyncStream<BlockedUsers>
}

public struct NoopBlockedUsersSource: BlockedUsersSource {
    public init() {}

    public func of(session: AccountSession) async throws -> BlockedUsers { .none }
    public func record(session: AccountSession, ids: [Int]) async throws {}
    public func changes(session: AccountSession) async throws -> AsyncStream<BlockedUsers> {
        AsyncStream { $0.finish() }
    }
}

public struct NoopBlockedUsersFeed: BlockedUsersFeed {
    public init() {}

    public func current() -> AsyncStream<BlockedUsers> {
        AsyncStream { continuation in
            continuation.yield(.none)
            continuation.finish()
        }
    }
}

/// 绝交（屏蔽）名单仓库：以 `GET /p1/blocklist` 为真源并按账号本地缓存；
///
/// - 有缓存直接返回，超过 1 小时后台重读；
/// - 无缓存当场拉取，失败退避 1 分钟避免持续拖慢内容加载；
/// - `current()` 首拍最多等待 `firstWaitMillis`（默认 3 秒），超时先发射 `.none` 而后台继续拉取，拉回后再补发；
/// - `WriteFence` 确保写前旧读绝不覆盖绝交 / 取消绝交后的新名单；
/// - `blockedUsers()` 并发（上限 6）将数字 UID 经公开主页跳转解析为用户名再查 p1 资料。
public final class BlocklistRepository: BlockedUsersSource, BlockedUsersFeed, Sendable {
    public static let staleMillis: Int64 = 60 * 60 * 1000
    public static let defaultFirstWaitMillis: Int64 = 3_000
    public static let retryBackoffMillis: Int64 = 60 * 1000
    public static let profileLookupConcurrency = 6

    private actor FailureBackoff {
        private var failedAt: [Int: Int64] = [:]

        func isCoolingDown(userId: Int, nowMillis: Int64, backoffMillis: Int64) -> Bool {
            guard let failed = failedAt[userId] else { return false }
            return nowMillis - failed < backoffMillis
        }

        func recordFailure(userId: Int, atMillis: Int64) {
            failedAt[userId] = atMillis
        }

        func clear(userId: Int) {
            failedAt.removeValue(forKey: userId)
        }
    }

    private let store: ObservableSocialListStore
    private let userAPI: UserAPI
    private let tokenStore: TokenStore
    private let webSessions: WebSessionRepository
    private let clock: any AppClock
    private let firstWaitMillis: Int64
    private let backoff = FailureBackoff()
    private let fence = WriteFence<[Int]>()

    public init(
        backend: any SocialListStorageBackend = InMemorySocialListBackend(),
        userAPI: UserAPI,
        tokenStore: TokenStore,
        webSessions: WebSessionRepository,
        clock: any AppClock = SystemClock(),
        firstWaitMillis: Int64 = BlocklistRepository.defaultFirstWaitMillis
    ) {
        self.store = ObservableSocialListStore(backend: backend)
        self.userAPI = userAPI
        self.tokenStore = tokenStore
        self.webSessions = webSessions
        self.clock = clock
        self.firstWaitMillis = firstWaitMillis
    }

    public func of(session: AccountSession) async throws -> BlockedUsers {
        guard session.isAuthenticated, let userId = session.userId else {
            return .none
        }
        guard let cached = try await store.entry(for: userId) else {
            return try await readWithoutCache(session: session, userId: userId)
        }
        if clock.nowMillis() - cached.fetchedAtMillis > Self.staleMillis {
            Task {
                _ = try? await outcomeOf {
                    _ = try await self.refresh(session: session)
                }
            }
        }
        return BlockedUsers(ids: Set(cached.ids))
    }

    public func record(session: AccountSession, ids: [Int]) async throws {
        guard let userId = session.userId else { return }
        try await fence.write(for: session) {
            try await self.tokenStore.commitForSession(session) {
                try await self.store.save(
                    userId: userId,
                    entry: StoredSocialListEntry(ids: ids, fetchedAtMillis: self.clock.nowMillis())
                )
            }
        }
    }

    public func changes(session: AccountSession) async throws -> AsyncStream<BlockedUsers> {
        guard session.isAuthenticated, let userId = session.userId else {
            return AsyncStream { $0.finish() }
        }
        let raw = try await store.observe(userId: userId)
        return AsyncStream { continuation in
            let task = Task {
                var last: BlockedUsers?
                for await entry in raw {
                    if Task.isCancelled { break }
                    let next = BlockedUsers(ids: Set(entry.ids))
                    if last != next {
                        last = next
                        continuation.yield(next)
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    public func current() -> AsyncStream<BlockedUsers> {
        AsyncStream { continuation in
            let task = Task {
                let sessionStream = await self.tokenStore.sessionsWhenAvailable {
                    continuation.yield(.none)
                }
                var innerTask: Task<Void, Never>?
                let emitter = SessionGatedEmitter(continuation: continuation)

                for await session in sessionStream {
                    if Task.isCancelled { break }
                    innerTask?.cancel()
                    let sessionToken = emitter.nextSessionToken()
                    innerTask = Task {
                        let initial = await self.firstOf(session: session)
                        if Task.isCancelled { return }
                        emitter.emit(initial, token: sessionToken)
                        guard let updates = try? await self.changes(session: session) else { return }
                        for await next in updates {
                            if Task.isCancelled { break }
                            emitter.emit(next, token: sessionToken)
                        }
                    }
                }
                innerTask?.cancel()
                continuation.finish()
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    /// 设置页「屏蔽的用户」：重读绝交名单并按上限 6 并发解析各 UID 对应的用户名与 p1 资料。
    public func blockedUsers(
        expectedSession: AccountSession? = nil
    ) async throws(CancellationError) -> Outcome<[UserBo]> {
        try await tokenStore.authenticatedOutcome(expectedSession: expectedSession) { session, token in
            try await outcomeOf {
                let ids = try await self.refreshOrderedIds(session: session)
                guard !ids.isEmpty else { return [] }

                var indexedResults: [(index: Int, user: UserBo)] = []
                indexedResults.reserveCapacity(ids.count)

                try await withThrowingTaskGroup(of: (Int, UserBo).self) { group in
                    var nextIndex = 0
                    let initialBatch = min(Self.profileLookupConcurrency, ids.count)
                    while nextIndex < initialBatch {
                        let idx = nextIndex
                        let uid = ids[idx]
                        nextIndex += 1
                        group.addTask {
                            let resolved = await self.resolveBlockedUser(id: uid, token: token)
                            return (idx, resolved)
                        }
                    }
                    while let pair = try await group.next() {
                        indexedResults.append(pair)
                        if nextIndex < ids.count {
                            let idx = nextIndex
                            let uid = ids[idx]
                            nextIndex += 1
                            group.addTask {
                                let resolved = await self.resolveBlockedUser(id: uid, token: token)
                                return (idx, resolved)
                            }
                        }
                    }
                }
                return indexedResults.sorted { $0.index < $1.index }.map(\.user)
            }
        }
    }

    // MARK: - Private

    private func readWithoutCache(session: AccountSession, userId: Int) async throws -> BlockedUsers {
        let now = clock.nowMillis()
        if await backoff.isCoolingDown(userId: userId, nowMillis: now, backoffMillis: Self.retryBackoffMillis) {
            return .none
        }
        let outcome = try await outcomeOf {
            try await self.refresh(session: session)
        }
        switch outcome {
        case .success(let blocked):
            await backoff.clear(userId: userId)
            return blocked
        case .failed:
            await backoff.recordFailure(userId: userId, atMillis: now)
            return .none
        }
    }

    /// 限时等待首份名单：超时立即返回 `.none` 而不阻塞于后台网络任务，后台读取继续运行并在落盘后经 `changes` 补发。
    private func firstOf(session: AccountSession) async -> BlockedUsers {
        guard session.isAuthenticated else { return .none }
        let backgroundRead = Task<BlockedUsers, Never> {
            (try? await outcomeOf { try await self.of(session: session) }.valueOrNil) ?? .none
        }
        if firstWaitMillis <= 0 {
            return .none
        }

        struct RaceState: Sendable {
            var resolved = false
            var value: BlockedUsers = .none
            var continuation: CheckedContinuation<BlockedUsers, Never>?
        }

        let state = Mutex(RaceState())
        let finish: @Sendable (BlockedUsers) -> Void = { result in
            let continuation = state.withLock { current -> CheckedContinuation<BlockedUsers, Never>? in
                guard !current.resolved else { return nil }
                current.resolved = true
                current.value = result
                let cont = current.continuation
                current.continuation = nil
                return cont
            }
            continuation?.resume(returning: result)
        }

        let waitMillis = firstWaitMillis
        let sleeper = Task {
            try? await Task.sleep(for: .milliseconds(waitMillis))
            finish(.none)
        }
        let waiter = Task {
            let value = await backgroundRead.value
            sleeper.cancel()
            finish(value)
        }

        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let resolvedValue = state.withLock { current -> BlockedUsers? in
                    if current.resolved {
                        return current.value
                    }
                    current.continuation = continuation
                    return nil
                }
                if let resolvedValue {
                    continuation.resume(returning: resolvedValue)
                }
            }
        } onCancel: {
            sleeper.cancel()
            waiter.cancel()
            finish(.none)
        }
    }

    private func refresh(session: AccountSession) async throws -> BlockedUsers {
        let ids = try await refreshOrderedIds(session: session)
        return BlockedUsers(ids: Set(ids))
    }

    private func refreshOrderedIds(session: AccountSession) async throws -> [Int] {
        guard let userId = session.userId else {
            throw Failure.notLoggedIn
        }
        return try await fence.read(
            for: session,
            fetch: {
                try await self.tokenStore.withSessionToken(knownSession: session) { _, token in
                    guard let token else { throw Failure.notLoggedIn }
                    return try await self.userAPI.getBlocklist(accessToken: token).blocklist
                }
            },
            publish: { ids in
                try await self.tokenStore.commitForSession(session) {
                    try await self.store.save(
                        userId: userId,
                        entry: StoredSocialListEntry(ids: ids, fetchedAtMillis: self.clock.nowMillis())
                    )
                }
            }
        )
    }

    private func resolveBlockedUser(id: Int, token: String) async -> UserBo {
        let username = (try? await outcomeOf {
            try await self.webSessions.usernameOfId(id)
        }.valueOrNil) ?? nil
        guard let username, !username.isEmpty else {
            return UserBo(id: id, username: "", nickname: "")
        }
        let profile = (try? await outcomeOf {
            try await self.userAPI.getP1User(username: username, accessToken: token).toFullBo()
        }.valueOrNil) ?? nil
        return profile ?? UserBo(id: id, username: username, nickname: "")
    }
}
