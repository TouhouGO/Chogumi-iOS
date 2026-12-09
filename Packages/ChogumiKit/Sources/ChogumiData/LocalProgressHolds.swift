import Foundation

/// 一次服务端读取发起时的写序号快照：落库时序号更新过的本地条目受保护不被旧响应覆盖。
public struct ReadStart: Sendable, Equatable {
    fileprivate let sequence: Int64

    fileprivate init(sequence: Int64) {
        self.sequence = sequence
    }
}

/// 异步 FIFO 串行互斥锁（不可重入）：
/// - `withLock` / `withCancellationLock` 支持排队期间响应取消，立即从队列摘除并抛出 `CancellationError`，
///   防止已取消的任务唤醒后继续执行网络请求或覆盖会话状态；
/// - `withUninterruptibleLock` 供纯内存短临界区（如 `LocalProgressHolds` 标记）使用，不抛出异常。
public actor AsyncSerialLock {
    private enum Waiter {
        case cancellable(id: UUID, continuation: CheckedContinuation<Void, any Error>)
        case uninterruptible(CheckedContinuation<Void, Never>)
    }

    private var isLocked = false
    private var waiters: [Waiter] = []
    private var pendingRegistration: Set<UUID> = []
    private var cancelledBeforeEnqueue: Set<UUID> = []

    public init() {}

    var queuedWaiterCount: Int { waiters.count }

    public func withUninterruptibleLock<T: Sendable>(
        _ operation: @Sendable () async -> T
    ) async -> T {
        await acquireUninterruptible()
        defer { release() }
        return await operation()
    }

    public func withLock<T: Sendable>(
        _ operation: @Sendable () async throws -> T
    ) async throws -> T {
        try await acquireCancellable()
        defer { release() }
        try Task.checkCancellation()
        return try await operation()
    }

    public func withCancellationLock<T: Sendable>(
        _ operation: @Sendable () async throws(CancellationError) -> T
    ) async throws(CancellationError) -> T {
        do {
            try await acquireCancellable()
        } catch let cancel as CancellationError {
            throw cancel
        } catch {
            throw CancellationError()
        }
        defer { release() }
        if Task.isCancelled {
            throw CancellationError()
        }
        return try await operation()
    }

    // MARK: - Private

    private func acquireUninterruptible() async {
        if !isLocked {
            isLocked = true
            return
        }
        await withCheckedContinuation { continuation in
            waiters.append(.uninterruptible(continuation))
        }
    }

    private func acquireCancellable() async throws {
        try Task.checkCancellation()
        if !isLocked {
            isLocked = true
            return
        }
        let waiterId = UUID()
        pendingRegistration.insert(waiterId)
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                pendingRegistration.remove(waiterId)
                if cancelledBeforeEnqueue.remove(waiterId) != nil || Task.isCancelled {
                    continuation.resume(throwing: CancellationError())
                    return
                }
                if !isLocked {
                    isLocked = true
                    continuation.resume()
                    return
                }
                waiters.append(.cancellable(id: waiterId, continuation: continuation))
            }
        } onCancel: {
            Task { await self.cancelWaiter(id: waiterId) }
        }
    }

    private func cancelWaiter(id: UUID) {
        if let index = waiters.firstIndex(where: { waiter in
            if case .cancellable(let waiterId, _) = waiter {
                return waiterId == id
            }
            return false
        }) {
            let removed = waiters.remove(at: index)
            if case .cancellable(_, let continuation) = removed {
                continuation.resume(throwing: CancellationError())
            }
        } else if pendingRegistration.contains(id) {
            cancelledBeforeEnqueue.insert(id)
        }
    }

    private func release() {
        while !waiters.isEmpty {
            let next = waiters.removeFirst()
            switch next {
            case .uninterruptible(let continuation):
                continuation.resume()
                return
            case .cancellable(_, let continuation):
                continuation.resume()
                return
            }
        }
        isLocked = false
    }
}

/// 本地写穿发布裁决：默认立即执行；乐观点击协调器可注入条件发布策略，在已被更新意图抢占时丢弃旧写穿。
public struct LocalPublish: Sendable {
    private let handler: @Sendable (@Sendable () async throws -> Void) async throws -> Void

    public init(_ handler: @escaping @Sendable (@Sendable () async throws -> Void) async throws -> Void) {
        self.handler = handler
    }

    public static let immediate = LocalPublish { block in
        try await block()
    }

    public func publish(_ block: @escaping @Sendable () async throws -> Void) async throws {
        try await handler(block)
    }
}

/// 本人收藏与进度的本地写，和服务端来源落库之间的唯一竞争保护规则。
///
/// 服务端来源的落库会跳过两类条目：
/// 1. 正在被本地乐观操作占用（`hold`）；
/// 2. 自本次读取 `beginRead()` 发起后本地发生过写入（`markWritten` / `hold` / `release`）。
public final class LocalProgressHolds: Sendable {
    private actor State {
        var held: Set<Int> = []
        var sequence: Int64 = 0
        var writtenAt: [Int: Int64] = [:]

        func hold(subjectId: Int) {
            held.insert(subjectId)
            sequence += 1
            writtenAt[subjectId] = sequence
        }

        func release(subjectId: Int) {
            held.remove(subjectId)
            sequence += 1
            writtenAt[subjectId] = sequence
        }

        func markWritten(subjectId: Int) {
            sequence += 1
            writtenAt[subjectId] = sequence
        }

        func isHeld(subjectId: Int) -> Bool {
            held.contains(subjectId)
        }

        func beginRead() -> ReadStart {
            ReadStart(sequence: sequence)
        }

        func protectedSubjects(since start: ReadStart) -> Set<Int> {
            var result = held
            for (subjectId, seq) in writtenAt where seq > start.sequence {
                result.insert(subjectId)
            }
            return result
        }
    }

    private let gate = AsyncSerialLock()
    private let state = State()

    public init() {}

    public func hold(subjectId: Int) async {
        await gate.withUninterruptibleLock {
            await self.state.hold(subjectId: subjectId)
        }
    }

    public func release(subjectId: Int) async {
        await gate.withUninterruptibleLock {
            await self.state.release(subjectId: subjectId)
        }
    }

    public func markWritten(subjectId: Int) async {
        await gate.withUninterruptibleLock {
            await self.state.markWritten(subjectId: subjectId)
        }
    }

    public func isHeld(subjectId: Int) async -> Bool {
        await state.isHeld(subjectId: subjectId)
    }

    public func beginRead() async -> ReadStart {
        await gate.withUninterruptibleLock {
            await self.state.beginRead()
        }
    }

    /// 在同一串行锁内计算受保护条目并执行落库闭包，防止判断与落库之间插入新的本地写入。
    public func applyRead<T: Sendable>(
        _ start: ReadStart,
        _ block: @escaping @Sendable (_ protected: Set<Int>) async throws -> T
    ) async throws -> T {
        try await gate.withLock {
            let protected = await self.state.protectedSubjects(since: start)
            return try await block(protected)
        }
    }
}
