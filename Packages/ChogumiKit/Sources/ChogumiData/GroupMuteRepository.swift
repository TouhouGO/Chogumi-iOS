import ChogumiModel
import Foundation

/// 本机屏蔽小组名单仓库（按账号分库，不同步服务端）。
public final class GroupMuteRepository: Sendable {
    private actor ChangeHub {
        private var version = 0
        private var continuations: [UUID: AsyncStream<Int>.Continuation] = [:]

        func bump() {
            version += 1
            for continuation in continuations.values {
                continuation.yield(version)
            }
        }

        func stream() -> AsyncStream<Int> {
            let id = UUID()
            let (stream, continuation) = AsyncStream<Int>.makeStream()
            continuations[id] = continuation
            continuation.yield(version)
            continuation.onTermination = { [weak self] _ in
                Task { await self?.remove(id) }
            }
            return stream
        }

        private func remove(_ id: UUID) {
            continuations.removeValue(forKey: id)
        }
    }

    private let database: CacheDatabase
    private let tokenStore: TokenStore
    private let clock: any AppClock
    private let changes = ChangeHub()

    public init(
        database: CacheDatabase,
        tokenStore: TokenStore,
        clock: any AppClock = SystemClock()
    ) {
        self.database = database
        self.tokenStore = tokenStore
        self.clock = clock
    }

    /// 观察当前账号屏蔽的全部小组（最近屏蔽在前），随换号与静音/取消静音实时推送。
    public func observeAll() -> AsyncStream<Load<[GroupSummaryBo]>> {
        AsyncStream { continuation in
            let task = Task {
                let emitter = SessionGatedEmitter(continuation: continuation)
                let sessions = await self.tokenStore.sessionsWhenAvailable {
                    continuation.yield(.failed(.storage))
                }
                var innerTask: Task<Void, Never>?
                for await session in sessions {
                    if Task.isCancelled { break }
                    innerTask?.cancel()
                    let token = emitter.nextSessionToken()
                    let accountId = session.viewerId
                    let updates = await self.changes.stream()
                    innerTask = Task {
                        for await _ in updates {
                            if Task.isCancelled { break }
                            do {
                                let groups = try await self.database.mutedGroups(accountId: accountId)
                                emitter.emit(.ready(groups, fromCache: true), token: token)
                            } catch is CancellationError {
                                break
                            } catch {
                                let failure = (try? classifyStorageFailure(error)) ?? .storage
                                emitter.emit(.failed(failure), token: token)
                            }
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

    /// 读取当前账号屏蔽的小组列表快照。
    public func list() async throws(CancellationError) -> Outcome<[GroupSummaryBo]> {
        try await storageOutcomeOf {
            let accountId = try await self.tokenStore.session().viewerId
            return try await self.database.mutedGroups(accountId: accountId)
        }
    }

    /// 屏蔽一个小组，界面可传入操作发起时的会话。
    public func mute(
        _ group: GroupSummaryBo,
        nowMillis: Int64? = nil,
        expectedSession: AccountSession? = nil
    ) async throws(CancellationError) -> Outcome<Void> {
        let timestamp = nowMillis ?? clock.nowMillis()
        let result = try await storageOutcomeOf {
            let session = if let expectedSession { expectedSession } else { try await self.tokenStore.session() }
            try await self.tokenStore.commitForSession(session) {
                try await self.database.upsertMutedGroup(accountId: session.viewerId, group: group, mutedAtMillis: timestamp)
            }
        }
        if case .success = result {
            await changes.bump()
        }
        return result
    }

    /// 取消屏蔽指定小组（支持绑定 `expectedSession` 防止换号后跨账号误解禁）。
    public func unmute(
        name: String,
        expectedSession: AccountSession? = nil
    ) async throws(CancellationError) -> Outcome<Void> {
        let result = try await storageOutcomeOf {
            let session = if let expectedSession { expectedSession } else { try await self.tokenStore.session() }
            try await self.tokenStore.commitForSession(session) {
                try await self.database.deleteMutedGroup(accountId: session.viewerId, name: name)
            }
        }
        if case .success = result {
            await changes.bump()
        }
        return result
    }
}
