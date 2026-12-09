import ChogumiModel
import Foundation

/// 按账号分区的读写围栏：服务端写操作落定后推进该账号写代数，
/// 写之前发出的读取结果既不落本地缓存，也不交给写之后才发起的调用方。
///
/// 代际检查与 `publish` 共用不可重入串行锁，防止异步 `publish` 挂起期间并发写入插队导致旧读覆盖新写。
public final class WriteFence<Value: Sendable>: Sendable {
    private struct ReadKey: Hashable, Sendable {
        let session: AccountSession
        let generation: Int64
    }

    private actor Generations {
        var map: [Int: Int64] = [:]

        func current(for accountId: Int) -> Int64 {
            map[accountId] ?? 0
        }

        func increment(for accountId: Int) {
            map[accountId] = (map[accountId] ?? 0) + 1
        }
    }

    private let generations = Generations()
    private let publishLock = AsyncSerialLock()
    private let sharedReads = SharedFetch<ReadKey, Value>()

    public init() {}

    /// 写操作已在服务端完成：在串行发布锁内推进 `session` 所属账号的写代数并发布新结果。
    public func write(
        for session: AccountSession,
        publish: @escaping @Sendable () async throws -> Void = {}
    ) async throws {
        guard let accountId = session.userId else {
            throw Failure.notLoggedIn
        }
        try await publishLock.withLock {
            await self.generations.increment(for: accountId)
            try await publish()
        }
    }

    /// 读取当前写代数并共享请求；网络拉取在锁外并行执行，代际核对与结果发布在串行锁内原子完成。
    public func read(
        for session: AccountSession,
        fetch: @escaping @Sendable () async throws -> Value,
        publish: @escaping @Sendable (Value) async throws -> Void
    ) async throws -> Value {
        guard let accountId = session.userId else {
            throw Failure.notLoggedIn
        }

        while true {
            try Task.checkCancellation()
            let generation = await generations.current(for: accountId)
            let key = ReadKey(session: session, generation: generation)
            let value = try await sharedReads.fetch(for: key) {
                try await fetch()
            }

            let published: Bool = try await publishLock.withLock {
                let currentGeneration = await self.generations.current(for: accountId)
                guard currentGeneration == generation else {
                    return false
                }
                try await publish(value)
                return true
            }
            if published {
                return value
            }
        }
    }
}
