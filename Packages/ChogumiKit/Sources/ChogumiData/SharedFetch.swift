import Foundation
import Synchronization

/// 相同键的并发请求合并：在途时后到的调用方共享同一次网络往返；
/// 发起方被取消时，等待中的调用方不会跟着失败，而是自动重新发起新一轮请求。
public actor SharedFetch<Key: Hashable & Sendable, Value: Sendable> {
    private struct InFlightEntry {
        let entryID: UUID
        let leaderWaiterID: UUID
        let leaderTask: Task<Void, Never>
        var waiters: [UUID: WaiterToken<Value>]
    }

    private var entries: [Key: InFlightEntry] = [:]

    public init() {}

    func activeWaiterCount(for key: Key) -> Int {
        entries[key]?.waiters.count ?? 0
    }

    public func fetch(
        for key: Key,
        operation: @escaping @Sendable () async throws -> Value
    ) async throws -> Value {
        while true {
            try Task.checkCancellation()
            let waiterID = UUID()
            let token = WaiterToken<Value>()

            do {
                return try await withTaskCancellationHandler {
                    try await withCheckedThrowingContinuation { continuation in
                        if token.register(continuation) {
                            Task {
                                self.attach(
                                    key: key,
                                    waiterID: waiterID,
                                    token: token,
                                    operation: operation
                                )
                            }
                        } else {
                            continuation.resume(throwing: CancellationError())
                        }
                    }
                } onCancel: {
                    if let continuation = token.cancel() {
                        continuation.resume(throwing: CancellationError())
                    }
                    Task {
                        await self.handleWaiterCancelled(key: key, waiterID: waiterID)
                    }
                }
            } catch is CancellationError {
                // 若当前调用方自身未取消，说明仅发起方取消了原在途任务，自己重新发起一轮。
                try Task.checkCancellation()
            }
        }
    }

    private func attach(
        key: Key,
        waiterID: UUID,
        token: WaiterToken<Value>,
        operation: @escaping @Sendable () async throws -> Value
    ) {
        guard token.isActive else { return }

        if var existing = entries[key] {
            existing.waiters[waiterID] = token
            entries[key] = existing
            return
        }

        let entryID = UUID()
        let leaderTask = Task {
            let result: Result<Value, any Error>
            do {
                result = .success(try await operation())
            } catch {
                result = .failure(error)
            }
            self.finish(key: key, entryID: entryID, result: result)
        }

        entries[key] = InFlightEntry(
            entryID: entryID,
            leaderWaiterID: waiterID,
            leaderTask: leaderTask,
            waiters: [waiterID: token]
        )
    }

    private func finish(key: Key, entryID: UUID, result: Result<Value, any Error>) {
        guard let entry = entries[key], entry.entryID == entryID else {
            return
        }
        entries.removeValue(forKey: key)
        for token in entry.waiters.values {
            token.resolve()?.resume(with: result)
        }
    }

    private func handleWaiterCancelled(key: Key, waiterID: UUID) {
        guard var entry = entries[key], entry.waiters.removeValue(forKey: waiterID) != nil else {
            return
        }

        if entry.leaderWaiterID == waiterID {
            entries.removeValue(forKey: key)
            entry.leaderTask.cancel()
            for token in entry.waiters.values {
                token.resolve()?.resume(throwing: CancellationError())
            }
        } else {
            entries[key] = entry
        }
    }
}

private final class WaiterToken<Value: Sendable>: Sendable {
    private enum State {
        case pending
        case registered(CheckedContinuation<Value, any Error>)
        case finished
    }

    private let state = Mutex<State>(.pending)

    var isActive: Bool {
        state.withLock {
            switch $0 {
            case .pending, .registered: true
            case .finished: false
            }
        }
    }

    func register(_ continuation: CheckedContinuation<Value, any Error>) -> Bool {
        state.withLock { current in
            guard case .pending = current else { return false }
            current = .registered(continuation)
            return true
        }
    }

    func cancel() -> CheckedContinuation<Value, any Error>? {
        state.withLock { current in
            switch current {
            case .pending:
                current = .finished
                return nil
            case .registered(let continuation):
                current = .finished
                return continuation
            case .finished:
                return nil
            }
        }
    }

    func resolve() -> CheckedContinuation<Value, any Error>? {
        state.withLock { current in
            switch current {
            case .registered(let continuation):
                current = .finished
                return continuation
            case .pending, .finished:
                current = .finished
                return nil
            }
        }
    }
}
