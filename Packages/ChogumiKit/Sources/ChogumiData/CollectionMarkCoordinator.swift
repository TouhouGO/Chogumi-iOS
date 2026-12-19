import ChogumiModel
import Foundation

/// 海报长按标记的全应用唯一协调单元（探索、搜索、每日放送、详情关联、角色人物作品、资料收藏共用）。
///
/// 约束：
/// - 标记先进 4 秒可撤销窗口；同作品重标更新目标并重置计时，标回原状态即撤销；
/// - 全 App 同一时刻至多一笔待提交：去标另一部时，上一部立刻提交；
/// - 提交经 `ProgressOrchestrator.withSubjectLock` 与逐集写入串行，绑定发起时刻的 `AccountSession`；
/// - 提交途中在本地收藏映射上叠加新状态避免角标闪回，成功同步本地映射后再撤叠加，失败撤叠加并向发起页报一次错。
public final class CollectionMarkCoordinator: Sendable {
    private enum Action: Sendable {
        case mark(origin: MarkOrigin, subjectId: Int, type: CollectionType, expectedSession: AccountSession)
        case undo(subjectId: Int, expectedSession: AccountSession)
        case due(windowId: UUID)
        case reloadLocal(session: AccountSession?)
        case commitFinished(subjectId: Int, seq: Int64, origin: MarkOrigin, result: Outcome<Void>?)
    }

    private struct WindowState: Sendable {
        let id: UUID
        let origin: MarkOrigin
        let mark: PendingMark
        let session: AccountSession
    }

    private struct InFlight: Sendable, Equatable {
        let seq: Int64
        let type: CollectionType
        let session: AccountSession
    }

    private actor Processor {
        private let collectionStore: CollectionStore
        private let tokenStore: TokenStore
        private let progressOrchestrator: ProgressOrchestrator
        private let clock: @Sendable () -> UInt64
        private let awaitCommit: @Sendable (UInt64) async throws -> Void
        private let enqueue: @Sendable (Action) -> Void

        private var localSession: AccountSession?
        private var localTypes: [Int: CollectionType] = [:]
        private var window: WindowState?
        private var committing: [Int: InFlight] = [:]
        private var timerTask: Task<Void, Never>?
        private var commitTasks: [Int64: Task<Void, Never>] = [:]
        private var commitSeq: Int64 = 0

        private var marksSubscribers: [UUID: AsyncStream<CollectionMarks>.Continuation] = [:]
        private var failureSubscribers: [UUID: AsyncStream<CollectionMarkFailure>.Continuation] = [:]
        private var lastPublishedMarks: CollectionMarks = CollectionMarks()

        init(
            collectionStore: CollectionStore,
            tokenStore: TokenStore,
            progressOrchestrator: ProgressOrchestrator,
            clock: @escaping @Sendable () -> UInt64,
            awaitCommit: @escaping @Sendable (UInt64) async throws -> Void,
            enqueue: @escaping @Sendable (Action) -> Void
        ) {
            self.collectionStore = collectionStore
            self.tokenStore = tokenStore
            self.progressOrchestrator = progressOrchestrator
            self.clock = clock
            self.awaitCommit = awaitCommit
            self.enqueue = enqueue
        }

        func shutdown() {
            timerTask?.cancel()
            timerTask = nil
            for task in commitTasks.values {
                task.cancel()
            }
            commitTasks.removeAll()
        }

        func currentMarks() -> CollectionMarks {
            computeMarks()
        }

        func addMarksSubscriber(id: UUID, continuation: AsyncStream<CollectionMarks>.Continuation) {
            marksSubscribers[id] = continuation
            continuation.yield(computeMarks())
        }

        func removeMarksSubscriber(id: UUID) {
            marksSubscribers.removeValue(forKey: id)
        }

        func addFailureSubscriber(id: UUID, continuation: AsyncStream<CollectionMarkFailure>.Continuation) {
            failureSubscribers[id] = continuation
        }

        func removeFailureSubscriber(id: UUID) {
            failureSubscribers.removeValue(forKey: id)
        }

        func handle(_ action: Action) async {
            switch action {
            case .mark(let origin, let subjectId, let type, let session):
                await open(origin: origin, subjectId: subjectId, type: type, session: session)
            case .undo(let subjectId, let session):
                await handleUndo(subjectId: subjectId, session: session)
            case .due(let windowId):
                if let current = window, current.id == windowId {
                    startCommit(current)
                }
            case .reloadLocal(let explicitSession):
                await refreshLocalTypes(sessionHint: explicitSession)
            case .commitFinished(let subjectId, let seq, let origin, let result):
                commitTasks.removeValue(forKey: seq)
                if result?.failureOrNil == nil {
                    await refreshLocalTypes(sessionHint: nil)
                }
                if committing[subjectId]?.seq == seq {
                    committing.removeValue(forKey: subjectId)
                }
                publishMarksIfNeeded()
                if let failure = result?.failureOrNil {
                    // 仅向原发起页报告失败；若会话已切，原会话本就归入 sessionChanged。
                    emitFailure(CollectionMarkFailure(origin: origin, subjectId: subjectId, failure: failure))
                }
            }
        }

        private func refreshLocalTypes(sessionHint: AccountSession?) async {
            let session: AccountSession?
            if let sessionHint {
                session = sessionHint
            } else {
                session = try? await tokenStore.session()
            }
            guard let session else {
                localSession = nil
                localTypes = [:]
                publishMarksIfNeeded()
                return
            }
            if localSession != session {
                localSession = session
                if let existing = window, existing.session != session {
                    closeWindow()
                }
            }
            if session.isAuthenticated {
                localTypes = (try? await collectionStore.cachedCollectionTypes(expectedSession: session)) ?? [:]
            } else {
                localTypes = [:]
            }
            publishMarksIfNeeded()
        }

        private func open(origin: MarkOrigin, subjectId: Int, type: CollectionType, session: AccountSession) async {
            do {
                try await tokenStore.requireCurrent(session)
                guard session.isAuthenticated else { throw Failure.notLoggedIn }
            } catch {
                if let failure = try? classifyFailure(error) {
                    emitFailure(CollectionMarkFailure(origin: origin, subjectId: subjectId, failure: failure))
                }
                return
            }

            if localSession != session {
                await refreshLocalTypes(sessionHint: session)
            }

            if let previous = window {
                if previous.session != session {
                    closeWindow()
                } else if previous.mark.subjectId != subjectId {
                    startCommit(previous)
                }
            }

            let existingType: CollectionType?
            do {
                if let flight = committing[subjectId], flight.session == session {
                    existingType = flight.type
                } else {
                    existingType = try await collectionStore.cachedCollection(
                        subjectId: subjectId,
                        expectedSession: session
                    )?.type
                }
            } catch {
                if let failure = try? classifyFailure(error) {
                    emitFailure(CollectionMarkFailure(origin: origin, subjectId: subjectId, failure: failure))
                }
                return
            }

            // 标回窗口开始前的同状态等于撤销。
            if existingType == type {
                if window != nil {
                    closeWindow()
                    publishMarksIfNeeded()
                }
                return
            }

            let commitAt = clock() + CommitClock.collectionMarkWindowNanos
            let pending = PendingMark(subjectId: subjectId, type: type, commitAtNanos: commitAt)
            let nextWindow = WindowState(id: UUID(), origin: origin, mark: pending, session: session)

            let verified = (try? await tokenStore.isCurrent(session)) ?? false
            guard verified else {
                emitFailure(CollectionMarkFailure(origin: origin, subjectId: subjectId, failure: .sessionChanged))
                return
            }

            timerTask?.cancel()
            window = nextWindow
            publishMarksIfNeeded()

            let awaiter = awaitCommit
            let enqueueAction = enqueue
            let windowId = nextWindow.id
            timerTask = Task {
                do {
                    try await awaiter(commitAt)
                    if !Task.isCancelled {
                        enqueueAction(.due(windowId: windowId))
                    }
                } catch {
                    // 取消时静默退出
                }
            }
        }

        private func handleUndo(subjectId: Int, session: AccountSession) async {
            guard let current = window, current.session == session, current.mark.subjectId == subjectId else { return }
            let sameSession = (try? await tokenStore.isCurrent(current.session)) ?? false
            guard sameSession else { return }
            closeWindow()
            publishMarksIfNeeded()
        }

        private func closeWindow() {
            timerTask?.cancel()
            timerTask = nil
            window = nil
        }

        private func startCommit(_ pending: WindowState) {
            closeWindow()
            commitSeq += 1
            let seq = commitSeq
            let subjectId = pending.mark.subjectId
            let targetType = pending.mark.type
            committing[subjectId] = InFlight(seq: seq, type: targetType, session: pending.session)
            publishMarksIfNeeded()

            let orchestrator = progressOrchestrator
            let store = collectionStore
            let enqueueAction = enqueue
            let origin = pending.origin
            let session = pending.session
            commitTasks[seq] = Task {
                // nil 表示取消：静默撤下这一笔叠加，不能跳过序号清理。
                let result: Outcome<Void>?
                do {
                    result = try await orchestrator.withSubjectLock(subjectId: subjectId) {
                        do {
                            return try await store.updateCollection(
                                subjectId: subjectId,
                                modify: CollectionModify(type: targetType),
                                expectedSession: session
                            )
                        } catch is CancellationError {
                            if !Task.isCancelled {
                                try? await store.reconcileCollection(subjectId: subjectId, session: session)
                            }
                            return nil
                        }
                    }
                } catch {
                    result = (try? classifyFailure(error)).map { .failed($0) }
                }
                enqueueAction(.commitFinished(subjectId: subjectId, seq: seq, origin: origin, result: result))
            }
        }

        private func computeMarks() -> CollectionMarks {
            var merged = localTypes
            if let localSession {
                for (subjectId, flight) in committing where flight.session == localSession {
                    merged[subjectId] = flight.type
                }
            }
            let activePending = (window?.session == localSession) ? window?.mark : nil
            return CollectionMarks(types: merged, pending: activePending)
        }

        private func publishMarksIfNeeded() {
            let next = computeMarks()
            guard next != lastPublishedMarks else { return }
            lastPublishedMarks = next
            for continuation in marksSubscribers.values {
                continuation.yield(next)
            }
        }

        private func emitFailure(_ failure: CollectionMarkFailure) {
            for continuation in failureSubscribers.values {
                continuation.yield(failure)
            }
        }
    }

    private let processor: Processor
    private let actionContinuation: AsyncStream<Action>.Continuation
    private let loopTask: Task<Void, Never>
    private let sessionObserverTask: Task<Void, Never>
    private let collectionObserverTask: Task<Void, Never>

    public init(
        collectionStore: CollectionStore,
        tokenStore: TokenStore,
        progressOrchestrator: ProgressOrchestrator,
        clock: @escaping @Sendable () -> UInt64 = CommitClock.nowNanos,
        awaitCommit: @escaping @Sendable (UInt64) async throws -> Void = { commitAt in
            let now = CommitClock.nowNanos()
            if commitAt > now {
                try await Task.sleep(nanoseconds: commitAt - now)
            }
        }
    ) {
        let (stream, continuation) = AsyncStream<Action>.makeStream()
        self.actionContinuation = continuation
        let enqueue: @Sendable (Action) -> Void = { action in
            continuation.yield(action)
        }
        let processor = Processor(
            collectionStore: collectionStore,
            tokenStore: tokenStore,
            progressOrchestrator: progressOrchestrator,
            clock: clock,
            awaitCommit: awaitCommit,
            enqueue: enqueue
        )
        self.processor = processor
        self.loopTask = Task {
            for await action in stream {
                await processor.handle(action)
            }
        }
        self.sessionObserverTask = Task {
            let sessions = await tokenStore.sessionsWhenAvailable()
            for await session in sessions {
                continuation.yield(.reloadLocal(session: session))
            }
        }
        self.collectionObserverTask = Task {
            let changes = collectionStore.observeLocalChanges()
            for await _ in changes {
                continuation.yield(.reloadLocal(session: nil))
            }
        }
        continuation.yield(.reloadLocal(session: nil))
    }

    deinit {
        actionContinuation.finish()
        loopTask.cancel()
        sessionObserverTask.cancel()
        collectionObserverTask.cancel()
        let proc = processor
        Task { await proc.shutdown() }
    }

    public func mark(origin: MarkOrigin, subjectId: Int, type: CollectionType, expectedSession: AccountSession) {
        actionContinuation.yield(.mark(origin: origin, subjectId: subjectId, type: type, expectedSession: expectedSession))
    }

    public func undo(subjectId: Int, expectedSession: AccountSession) {
        actionContinuation.yield(.undo(subjectId: subjectId, expectedSession: expectedSession))
    }

    public func currentMarks() async -> CollectionMarks {
        await processor.currentMarks()
    }

    public func observeMarks() -> AsyncStream<CollectionMarks> {
        let proc = processor
        return AsyncStream { continuation in
            let id = UUID()
            let task = Task {
                await proc.addMarksSubscriber(id: id, continuation: continuation)
            }
            continuation.onTermination = { _ in
                task.cancel()
                Task { await proc.removeMarksSubscriber(id: id) }
            }
        }
    }

    public func observeFailures() -> AsyncStream<CollectionMarkFailure> {
        let proc = processor
        return AsyncStream { continuation in
            let id = UUID()
            let task = Task {
                await proc.addFailureSubscriber(id: id, continuation: continuation)
            }
            continuation.onTermination = { _ in
                task.cancel()
                Task { await proc.removeFailureSubscriber(id: id) }
            }
        }
    }
}
