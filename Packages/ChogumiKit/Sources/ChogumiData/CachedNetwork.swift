import ChogumiModel
import Foundation
import Synchronization

/// 缓存优先 + 按需静默网络刷新的拉取流（Stale-While-Revalidate）。
///
/// 采用按需拉取序列：订阅方拿到缓存那一拍后若立即停止（如 `settled()`），
/// 即使缓存已过期也绝不会多发一次网络请求。
public func cachedNetworkStream<Value: Sendable, Cached: Sendable>(
    refresh: Bool = false,
    ttlMillis: Int64 = CacheTTL.infiniteMillis,
    clock: any AppClock = SystemClock(),
    readCache: @escaping @Sendable () async throws -> Cached?,
    mapCache: @escaping @Sendable (Cached) async throws -> Value,
    cachedAtMillis: @escaping @Sendable (Cached) -> Int64?,
    fetchNetwork: @escaping @Sendable () async throws -> Value,
    writeCache: @escaping @Sendable (Value) async throws -> Void
) -> AsyncStream<Load<Value>> {
    let phase = Mutex<CachedStreamPhase<Cached>>(.initial)

    return AsyncStream {
        try? Task.checkCancellation()
        guard !Task.isCancelled else { return nil }

        let currentPhase = phase.withLock { $0 }
        switch currentPhase {
        case .initial:
            if !refresh,
               let cacheOutcome = try? await outcomeOf({ try await readCache() }),
               let cached = cacheOutcome.valueOrNil,
               let cachedValue = cached {
                do {
                    let mapped = try await mapCache(cachedValue)
                    phase.withLock { $0 = .emittedCache(cachedValue) }
                    return .ready(mapped, fromCache: true)
                } catch is CancellationError {
                    phase.withLock { $0 = .finished }
                    return nil
                } catch {
                    // 缓存映射损坏时降级走网络刷新。
                }
            }
            phase.withLock { $0 = .needsNetwork }
            return .pending

        case .emittedCache(let cached):
            phase.withLock { $0 = .finished }
            if !CacheTTL.isCacheStale(
                cachedAtMillis: cachedAtMillis(cached),
                ttlMillis: ttlMillis,
                nowMillis: clock.nowMillis()
            ) {
                return nil
            }
            return try? await fetchAndCacheOutcome(
                fetchNetwork: fetchNetwork,
                writeCache: writeCache
            ).toLoad()

        case .needsNetwork:
            phase.withLock { $0 = .finished }
            return try? await fetchAndCacheOutcome(
                fetchNetwork: fetchNetwork,
                writeCache: writeCache
            ).toLoad()

        case .finished:
            return nil
        }
    }
}

/// 等待加载流落定第一拍有效结果（含缓存命中），仅取单个答案的调用方走这里。
public func settled<Value: Sendable>(
    _ stream: AsyncStream<Load<Value>>
) async throws(CancellationError) -> Outcome<Value> {
    for await load in stream {
        if Task.isCancelled {
            throw CancellationError()
        }
        switch load {
        case .ready(let value, _):
            return .success(value)
        case .failed(let failure):
            return .failed(failure)
        case .pending:
            continue
        }
    }
    return .failed(.unknown)
}

private enum CachedStreamPhase<Cached: Sendable>: Sendable {
    case initial
    case emittedCache(Cached)
    case needsNetwork
    case finished
}

private func fetchAndCacheOutcome<Value: Sendable>(
    fetchNetwork: @escaping @Sendable () async throws -> Value,
    writeCache: @escaping @Sendable (Value) async throws -> Void
) async throws(CancellationError) -> Outcome<Value> {
    try await outcomeOf {
        let value = try await fetchNetwork()
        try await writeCache(value)
        return value
    }
}
