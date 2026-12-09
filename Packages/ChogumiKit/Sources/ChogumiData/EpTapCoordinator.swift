import ChogumiModel
import Foundation
import Synchronization

/// 进度写入发起来源（失败提示仅在发起处出现一次）。
public enum ProgressOrigin: String, Sendable, Equatable, Hashable {
    case home
    case progress
    case details
    case widget
    case notification

    /// 仅应用内连点界面（首页、进度、详情）启用 1.5 秒合并防抖窗口；
    /// 小组件与系统通知单次勾选立即提交，避免后台执行期空等防抖延迟。
    public var commitsImmediately: Bool {
        switch self {
        case .widget, .notification:
            true
        case .home, .progress, .details:
            false
        }
    }
}

/// 发起进度写入所需的条目最小上下文（书籍 `episodes` 为空）。
public struct ProgressSubject: Sendable, Equatable {
    public let subjectId: Int
    public let subjectType: SubjectType
    public let episodes: [EpisodeBo]
    public let totalEps: Int
    public let totalVols: Int
    /// `false` 时提交前先以 `CollectionType.startedByProgress` 创建收藏（详情页未收藏条目）。
    public let hasCollection: Bool
    /// 书籍固定前进单位；`nil` 时按收藏状态自动判定。
    public let bookUnitOverride: BookUnit?

    public init(
        subjectId: Int,
        subjectType: SubjectType,
        episodes: [EpisodeBo] = [],
        totalEps: Int = 0,
        totalVols: Int = 0,
        hasCollection: Bool = true,
        bookUnitOverride: BookUnit? = nil
    ) {
        self.subjectId = subjectId
        self.subjectType = subjectType
        self.episodes = episodes
        self.totalEps = totalEps
        self.totalVols = totalVols
        self.hasCollection = hasCollection
        self.bookUnitOverride = bookUnitOverride
    }
}

/// 延迟解析后的「前进一步」目标（供小组件等仅带 `subjectId` 的入口使用）。
public struct AdvanceTarget: Sendable, Equatable {
    public let subject: ProgressSubject
    public let today: BangumiSite.CalendarDay
    /// 可选的期望下一集 ID：在协调器串行 actor 内再次核对，防止并发重复勾选误推进下一话。
    public let expectedEpisodeId: Int?

    public init(
        subject: ProgressSubject,
        today: BangumiSite.CalendarDay,
        expectedEpisodeId: Int? = nil
    ) {
        self.subject = subject
        self.today = today
        self.expectedEpisodeId = expectedEpisodeId
    }
}

/// 一次进度提交失败（本地已按服务端或快照回滚）。
public struct ProgressWriteError: Sendable, Equatable {
    public let origin: ProgressOrigin
    public let subjectId: Int
    public let failure: Failure

    public init(origin: ProgressOrigin, subjectId: Int, failure: Failure) {
        self.origin = origin
        self.subjectId = subjectId
        self.failure = failure
    }
}

/// 延迟解析并等待单条目提交落定后的收敛结果（供小组件与通知动作精确获知成功、过时跳过或失败类型）。
public enum ProgressAdvanceWaitOutcome: Sendable, Equatable {
    case notDispatched
    case succeeded
    case failed(Failure)
}

/// 乐观提交远端结案结果：
/// - `.succeeded`：远端提交已确认成功；
/// - `.superseded`：同条目已有更新的提交接管，当前意图不应覆写新态或记录失败；
/// - `.cancelled`：提交因协调器停机或取消中断且未执行回滚，不得将失败错误归因于未回滚的下一话；
/// - `.rollbackFailed(Failure)`：远端提交失败但本地回滚未能写回成功，本地仍处于乐观推进态，严禁把重试按钮误绑到下一未触碰章节；
/// - `.failed(Failure)`：远端提交失败且 `EpTapCoordinator` 已确认完成本地回滚。
public enum ProgressSettlementOutcome: Sendable, Equatable {
    case succeeded
    case superseded
    case cancelled
    case rollbackFailed(Failure)
    case failed(Failure)
}

/// 乐观推进即时返回结果：本地落库与远端入队完成后立刻返回，允许交互式小组件在几十毫秒内释放系统交互锁并由后台任务等待远端结案。
public enum ProgressOptimisticAdvanceResult: Sendable {
    case notDispatched
    case failedLocally(Failure)
    case dispatched(
        subjectId: Int,
        intent: Int64,
        waitForSettlement: @Sendable () async throws(CancellationError) -> ProgressSettlementOutcome
    )
}

/// 逐集 / 书籍进度点击的全应用唯一协调单元（首页、进度页、详情页共用）。
///
/// 约束：
/// - **乐观写入**：每次点击立刻写穿本地真源（逐集表或书籍收藏计数）并占用 `LocalProgressHolds`；
/// - **连点合并与即时提交**：应用内来源（`.home` / `.progress` / `.details`）在同一条目停手 `CommitClock.epCommitDelayNanos`（1.5 秒）后合并提交一次；小组件与通知来源（`origin.commitsImmediately`）跳过防抖延迟立即提交；
/// - **新旧意图隔离**：递增 `intentSeq` + `LocalPublish` 门控确保提交途中若用户再次点击，旧一轮结果既不写穿也不回滚新意图；
/// - **失败回滚**：先读服务端状态校正，取不到时退回窗口起点快照，并向发起处发出一次 `ProgressWriteError`；
/// - **特别篇切换**：`toggleSpecial` 不合并、即刻乐观写并串行提交这一集，失败后按服务端状态或确认值回滚。
public final class EpTapCoordinator: Sendable {
    fileprivate enum OptimisticDispatchOutcome: Sendable {
        case notDispatched
        case failedLocally(Failure)
        case dispatched(subjectId: Int, intent: Int64, promise: IntentSettlementPromise)
        case cancelled
    }

    private enum Action: Sendable {
        case advance(
            origin: ProgressOrigin,
            subject: ProgressSubject,
            today: BangumiSite.CalendarDay,
            expectedEpisodeId: Int?,
            preCapturedSession: Outcome<AccountSession>
        )
        case advanceOptimistic(
            origin: ProgressOrigin,
            subject: ProgressSubject,
            today: BangumiSite.CalendarDay,
            expectedEpisodeId: Int?,
            preCapturedSession: Outcome<AccountSession>,
            completion: OptimisticDispatchCompletion
        )
        case watchUpTo(origin: ProgressOrigin, subject: ProgressSubject, target: EpisodeProgressTarget, expectedSession: AccountSession)
        case toggleSpecial(origin: ProgressOrigin, subject: ProgressSubject, episode: EpisodeBo, expectedSession: AccountSession)
        case commitDue(subjectId: Int, expectedIntent: Int64)
        case sessionChanged(AccountSession)
        case awaitIdle(subjectId: Int, waiterId: UUID, continuation: CheckedContinuation<Failure?, Never>)
    }

    private struct BookWindowState: Sendable {
        var epTarget: Int?
        var epSnapshot: Int?
        var volTarget: Int?
        var volSnapshot: Int?
    }

    private struct InFlightBookState: Sendable {
        let session: AccountSession
        let intent: Int64
        let book: BookWindowState
    }

    private struct ConfirmedBookBaseline: Sendable {
        let session: AccountSession
        var ep: Int?
        var vol: Int?
    }

    private struct InFlightEpisodeBaseline: Sendable {
        let session: AccountSession
        let intent: Int64
        let snapshot: [Int: EpisodeWatchEntry]
    }

    private struct ConfirmedEpisodeBaseline: Sendable {
        let session: AccountSession
        let entries: [Int: EpisodeWatchEntry]
    }

    private enum WindowKind: Sendable {
        case episode(target: EpisodeProgressTarget, snapshot: [Int: EpisodeWatchEntry])
        case book(BookWindowState)
    }

    private struct WindowState: Sendable {
        let origin: ProgressOrigin
        let subject: ProgressSubject
        let count: Int
        let showsIncrementBadge: Bool
        let intent: Int64
        let session: AccountSession
        let kind: WindowKind
        let settlementPromise: IntentSettlementPromise?
    }

    private struct PendingEntry: Sendable, Equatable {
        let session: AccountSession
        let visual: EpPendingVisual
    }

    private struct SpecialKey: Hashable, Sendable {
        let session: AccountSession
        let episodeId: Int
    }

    private struct SpecialFlight: Sendable {
        var confirmed: EpisodeWatchEntry
        var intent: Int64
        var count: Int
    }

    private actor State {
        private let progressOrchestrator: ProgressOrchestrator
        private let collectionStore: CollectionStore
        private let watchStateStore: WatchStateStore
        private let progressHolds: LocalProgressHolds
        private let tokenStore: TokenStore
        private let clock: @Sendable () -> UInt64
        private let awaitCommit: @Sendable (UInt64) async throws -> Void
        private let enqueue: @Sendable (Action) -> Void
        private let localWriteGates = SubjectLocalWriteGates()

        private var currentSession: AccountSession = AccountSession()
        private var windows: [Int: WindowState] = [:]
        private var inFlightBooks: [Int: InFlightBookState] = [:]
        private var confirmedBooks: [Int: ConfirmedBookBaseline] = [:]
        private var inFlightEpisodeSnapshots: [Int: InFlightEpisodeBaseline] = [:]
        private var confirmedEpisodeStates: [Int: ConfirmedEpisodeBaseline] = [:]
        private var timers: [Int: Task<Void, Never>] = [:]
        private var commitTasks: [UUID: Task<Void, Never>] = [:]
        private var inFlightPromises: [UUID: IntentSettlementPromise] = [:]
        private var lastSpecialSubmitTask: [Int: Task<Outcome<Void>?, Never>] = [:]
        private var intentSeq: Int64 = 0
        private var latestIntent: [Int: Int64] = [:]
        private var inFlight: [Int: Int] = [:]
        private var specialFlights: [SpecialKey: SpecialFlight] = [:]

        private var pendingEntries: [Int: PendingEntry] = [:]
        private var activeSubjects: Set<Int> = []
        private var creatingBySubject: [Int: Set<AccountSession>] = [:]

        private var pendingSubscribers: [UUID: AsyncStream<[Int: EpPendingVisual]>.Continuation] = [:]
        private var activeSubscribers: [UUID: AsyncStream<Set<Int>>.Continuation] = [:]
        private var creatingSubscribers: [UUID: AsyncStream<Set<Int>>.Continuation] = [:]
        private var errorSubscribers: [UUID: AsyncStream<ProgressWriteError>.Continuation] = [:]
        private var idleWaiters: [Int: [UUID: CheckedContinuation<Failure?, Never>]] = [:]
        private var cancelledIdleWaiters: Set<UUID> = []
        private var waiterFailureBySubject: [Int: Failure] = [:]

        init(
            progressOrchestrator: ProgressOrchestrator,
            collectionStore: CollectionStore,
            watchStateStore: WatchStateStore,
            progressHolds: LocalProgressHolds,
            tokenStore: TokenStore,
            clock: @escaping @Sendable () -> UInt64,
            awaitCommit: @escaping @Sendable (UInt64) async throws -> Void,
            enqueue: @escaping @Sendable (Action) -> Void
        ) {
            self.progressOrchestrator = progressOrchestrator
            self.collectionStore = collectionStore
            self.watchStateStore = watchStateStore
            self.progressHolds = progressHolds
            self.tokenStore = tokenStore
            self.clock = clock
            self.awaitCommit = awaitCommit
            self.enqueue = enqueue
        }

        func shutdown() {
            for task in timers.values { task.cancel() }
            timers.removeAll()
            for window in windows.values {
                window.settlementPromise?.resolve(.superseded)
            }
            windows.removeAll()
            for promise in inFlightPromises.values {
                promise.resolve(.superseded)
            }
            inFlightPromises.removeAll()
            for task in commitTasks.values { task.cancel() }
            commitTasks.removeAll()
            for task in lastSpecialSubmitTask.values { task.cancel() }
            lastSpecialSubmitTask.removeAll()
            inFlightBooks.removeAll()
            confirmedBooks.removeAll()
            inFlightEpisodeSnapshots.removeAll()
            confirmedEpisodeStates.removeAll()
            for group in idleWaiters.values {
                for continuation in group.values {
                    continuation.resume(returning: nil)
                }
            }
            idleWaiters.removeAll()
            cancelledIdleWaiters.removeAll()
            waiterFailureBySubject.removeAll()
        }

        func cancelIdleWaiter(subjectId: Int, waiterId: UUID) {
            if let continuation = idleWaiters[subjectId]?.removeValue(forKey: waiterId) {
                if idleWaiters[subjectId]?.isEmpty == true {
                    idleWaiters.removeValue(forKey: subjectId)
                }
                continuation.resume(returning: nil)
            } else {
                cancelledIdleWaiters.insert(waiterId)
            }
        }

        func pendingSnapshot() -> [Int: EpPendingVisual] {
            filteredPending()
        }

        func activeSnapshot() -> Set<Int> {
            activeSubjects
        }

        func creatingSnapshot() -> Set<Int> {
            filteredCreating()
        }

        func addPendingSubscriber(id: UUID, continuation: AsyncStream<[Int: EpPendingVisual]>.Continuation) {
            pendingSubscribers[id] = continuation
            continuation.yield(filteredPending())
        }

        func removePendingSubscriber(id: UUID) {
            pendingSubscribers.removeValue(forKey: id)
        }

        func addActiveSubscriber(id: UUID, continuation: AsyncStream<Set<Int>>.Continuation) {
            activeSubscribers[id] = continuation
            continuation.yield(activeSubjects)
        }

        func removeActiveSubscriber(id: UUID) {
            activeSubscribers.removeValue(forKey: id)
        }

        func addCreatingSubscriber(id: UUID, continuation: AsyncStream<Set<Int>>.Continuation) {
            creatingSubscribers[id] = continuation
            continuation.yield(filteredCreating())
        }

        func removeCreatingSubscriber(id: UUID) {
            creatingSubscribers.removeValue(forKey: id)
        }

        func addErrorSubscriber(id: UUID, continuation: AsyncStream<ProgressWriteError>.Continuation) {
            errorSubscribers[id] = continuation
        }

        func removeErrorSubscriber(id: UUID) {
            errorSubscribers.removeValue(forKey: id)
        }

        func handle(_ action: Action) async {
            switch action {
            case .sessionChanged(let session):
                guard currentSession != session else { return }
                currentSession = session
                waiterFailureBySubject.removeAll()
                broadcastPending()
                broadcastCreating()
            case .awaitIdle(let subjectId, let waiterId, let continuation):
                if cancelledIdleWaiters.remove(waiterId) != nil {
                    continuation.resume(returning: nil)
                } else if !activeSubjects.contains(subjectId) {
                    continuation.resume(returning: waiterFailureBySubject.removeValue(forKey: subjectId))
                } else {
                    idleWaiters[subjectId, default: [:]][waiterId] = continuation
                }
            case .advance(let origin, let subject, let today, let expectedEpisodeId, let preCaptured):
                _ = await handleTap(
                    origin: origin,
                    subject: subject,
                    preCaptured: preCaptured,
                    createsSettlementPromise: false
                ) { session, entries, previous, intent, settlementPromise in
                    try await self.makeAdvanceWindow(
                        origin: origin,
                        subject: subject,
                        today: today,
                        expectedEpisodeId: expectedEpisodeId,
                        session: session,
                        entries: entries,
                        previous: previous,
                        intent: intent,
                        settlementPromise: settlementPromise
                    )
                }
            case .advanceOptimistic(let origin, let subject, let today, let expectedEpisodeId, let preCaptured, let completion):
                guard !completion.isCancelled else { return }
                let outcome = await handleTap(
                    origin: origin,
                    subject: subject,
                    preCaptured: preCaptured,
                    createsSettlementPromise: true
                ) { session, entries, previous, intent, settlementPromise in
                    try await self.makeAdvanceWindow(
                        origin: origin,
                        subject: subject,
                        today: today,
                        expectedEpisodeId: expectedEpisodeId,
                        session: session,
                        entries: entries,
                        previous: previous,
                        intent: intent,
                        settlementPromise: settlementPromise
                    )
                }
                completion.finish(outcome)
            case .watchUpTo(let origin, let subject, let target, let session):
                _ = await handleTap(
                    origin: origin,
                    subject: subject,
                    preCaptured: .success(session),
                    createsSettlementPromise: false
                ) { session, entries, previous, intent, settlementPromise in
                    let snapshot: [Int: EpisodeWatchEntry]
                    if case .episode(_, let previousSnapshot) = previous?.kind {
                        snapshot = previousSnapshot
                    } else if let inFlightSnapshot = await self.inFlightEpisodeSnapshot(
                        for: subject.subjectId,
                        session: session
                    ) {
                        snapshot = inFlightSnapshot
                    } else {
                        snapshot = entries
                    }
                    return WindowState(
                        origin: origin,
                        subject: subject,
                        count: (previous?.count ?? 0) + 1,
                        showsIncrementBadge: false,
                        intent: intent,
                        session: session,
                        kind: .episode(target: target, snapshot: snapshot),
                        settlementPromise: settlementPromise
                    )
                }
            case .toggleSpecial(let origin, let subject, let episode, let session):
                await handleSpecialToggle(origin: origin, subject: subject, episode: episode, session: session)
            case .commitDue(let subjectId, let expectedIntent):
                await commitWindow(subjectId: subjectId, expectedIntent: expectedIntent)
            }
        }

        private func makeAdvanceWindow(
            origin: ProgressOrigin,
            subject: ProgressSubject,
            today: BangumiSite.CalendarDay,
            expectedEpisodeId: Int?,
            session: AccountSession,
            entries: [Int: EpisodeWatchEntry],
            previous: WindowState?,
            intent: Int64,
            settlementPromise: IntentSettlementPromise?
        ) async throws -> WindowState? {
            let states = entries.mapValues(\.status)
            let collection = try await self.collectionStore.cachedCollection(
                subjectId: subject.subjectId,
                expectedSession: session
            )
            var epStatus = collection?.epStatus ?? 0
            var volStatus = collection?.volStatus ?? 0
            let inFlightBook = self.inFlightBook(for: subject.subjectId, session: session)
            // 承接仍在途提交（尤其是未收藏书籍建表途中）的书籍进度，再叠加当前窗口目标。
            if let inFlightBook {
                if let epTarget = inFlightBook.epTarget {
                    epStatus = epTarget
                }
                if let volTarget = inFlightBook.volTarget {
                    volStatus = volTarget
                }
            }
            if case .book(let prevBook) = previous?.kind {
                if let epTarget = prevBook.epTarget {
                    epStatus = epTarget
                }
                if let volTarget = prevBook.volTarget {
                    volStatus = volTarget
                }
            }
            let state = EpisodeTracking.epButtonState(
                subjectType: subject.subjectType,
                episodes: subject.episodes,
                watchStates: states,
                today: today,
                epStatus: epStatus,
                volStatus: volStatus,
                totalEps: subject.totalEps,
                totalVols: subject.totalVols,
                bookUnitOverride: subject.bookUnitOverride
            )
            switch state {
            case .next(let episode, _):
                if let expectedEpisodeId, episode.id != expectedEpisodeId {
                    return nil
                }
                let snapshot: [Int: EpisodeWatchEntry]
                if case .episode(_, let previousSnapshot) = previous?.kind {
                    snapshot = previousSnapshot
                } else if let inFlightSnapshot = self.inFlightEpisodeSnapshot(
                    for: subject.subjectId,
                    session: session
                ) {
                    snapshot = inFlightSnapshot
                } else {
                    snapshot = entries
                }
                let previousIncrementCount = (previous?.showsIncrementBadge == true) ? (previous?.count ?? 0) : 0
                return WindowState(
                    origin: origin,
                    subject: subject,
                    count: previousIncrementCount + 1,
                    showsIncrementBadge: true,
                    intent: intent,
                    session: session,
                    kind: .episode(target: EpisodeProgressTarget.of(episode), snapshot: snapshot),
                    settlementPromise: settlementPromise
                )
            case .bookNext(let current, let unit):
                var book: BookWindowState
                if case .book(let prevBook) = previous?.kind {
                    book = prevBook
                } else {
                    // 完整承接仍在途的书籍双单位目标与快照，避免旧提交失败被新意图屏蔽时遗漏另一单位的提交或回滚。
                    book = inFlightBook ?? BookWindowState()
                }
                switch unit {
                case .ep:
                    if book.epSnapshot == nil { book.epSnapshot = current }
                    book.epTarget = current + 1
                case .vol:
                    if book.volSnapshot == nil { book.volSnapshot = current }
                    book.volTarget = current + 1
                }
                let previousIncrementCount = (previous?.showsIncrementBadge == true) ? (previous?.count ?? 0) : 0
                return WindowState(
                    origin: origin,
                    subject: subject,
                    count: previousIncrementCount + 1,
                    showsIncrementBadge: true,
                    intent: intent,
                    session: session,
                    kind: .book(book),
                    settlementPromise: settlementPromise
                )
            case .waiting, .finished, .empty, .loading:
                return nil
            }
        }

        // MARK: - Window Open & Optimistic Write

        private func handleTap(
            origin: ProgressOrigin,
            subject: ProgressSubject,
            preCaptured: Outcome<AccountSession>,
            createsSettlementPromise: Bool,
            makeWindow: @escaping @Sendable (AccountSession, [Int: EpisodeWatchEntry], WindowState?, Int64, IntentSettlementPromise?) async throws -> WindowState?
        ) async -> OptimisticDispatchOutcome {
            let subjectId = subject.subjectId
            waiterFailureBySubject.removeValue(forKey: subjectId)
            do {
                return try await localWriteGates.withLock(subjectId: subjectId) {
                    try await self.performHandleTapUnlocked(
                        origin: origin,
                        subject: subject,
                        preCaptured: preCaptured,
                        createsSettlementPromise: createsSettlementPromise,
                        makeWindow: makeWindow
                    )
                }
            } catch is CancellationError {
                await settle(subjectId: subjectId)
                return .cancelled
            } catch {
                if let failure = try? classifyFailure(error) {
                    emitError(ProgressWriteError(origin: origin, subjectId: subjectId, failure: failure))
                    await settle(subjectId: subjectId)
                    return .failedLocally(failure)
                }
                await settle(subjectId: subjectId)
                return .notDispatched
            }
        }

        private func performHandleTapUnlocked(
            origin: ProgressOrigin,
            subject: ProgressSubject,
            preCaptured: Outcome<AccountSession>,
            createsSettlementPromise: Bool,
            makeWindow: @Sendable (AccountSession, [Int: EpisodeWatchEntry], WindowState?, Int64, IntentSettlementPromise?) async throws -> WindowState?
        ) async throws -> OptimisticDispatchOutcome {
            let subjectId = subject.subjectId
            let session: AccountSession
            switch preCaptured {
            case .success(let captured):
                try await tokenStore.requireCurrent(captured)
                guard captured.isAuthenticated else { throw Failure.notLoggedIn }
                session = captured
            case .failed(let failure):
                throw failure
            }
            currentSession = session
            let entries = try await watchStateStore.cachedWatchEntries(subjectId: subjectId, expectedSession: session)
            let previous = windows[subjectId]?.session == session ? windows[subjectId] : nil
            intentSeq += 1
            let intent = intentSeq
            let promise = createsSettlementPromise ? IntentSettlementPromise() : nil
            guard let window = try await makeWindow(session, entries, previous, intent, promise) else {
                await settle(subjectId: subjectId)
                return .notDispatched
            }
            await progressHolds.hold(subjectId: subjectId)
            let written = try await writeOptimistic(window: window, states: entries.mapValues(\.status))
            if case .failed(let failure) = written {
                await settle(subjectId: subjectId)
                emitError(ProgressWriteError(origin: origin, subjectId: subjectId, failure: failure))
                return .failedLocally(failure)
            }
            insertActive(subjectId)

            if let replacedWindow = windows[subjectId] {
                replacedWindow.settlementPromise?.resolve(.superseded)
            }
            windows[subjectId] = window
            latestIntent[subjectId] = window.intent
            timers.removeValue(forKey: subjectId)?.cancel()

            if origin.commitsImmediately {
                if pendingEntries.removeValue(forKey: subjectId) != nil {
                    broadcastPending()
                }
                enqueue(.commitDue(subjectId: subjectId, expectedIntent: window.intent))
            } else {
                let commitAt = clock() + CommitClock.epCommitDelayNanos
                pendingEntries[subjectId] = PendingEntry(
                    session: session,
                    visual: EpPendingVisual(
                        count: window.count,
                        commitAtNanos: commitAt,
                        showsIncrementBadge: window.showsIncrementBadge
                    )
                )
                broadcastPending()

                let awaiter = awaitCommit
                let enqueueAction = enqueue
                let expectedIntent = window.intent
                timers[subjectId] = Task {
                    do {
                        try await awaiter(commitAt)
                        if !Task.isCancelled {
                            enqueueAction(.commitDue(subjectId: subjectId, expectedIntent: expectedIntent))
                        }
                    } catch {
                        // 窗口被新点击替代取消
                    }
                }
            }

            if let promise {
                return .dispatched(subjectId: subjectId, intent: window.intent, promise: promise)
            }
            return .notDispatched
        }

        private func writeOptimistic(
            window: WindowState,
            states: [Int: EpisodeStatus]
        ) async throws(CancellationError) -> Outcome<Void> {
            switch window.kind {
            case .episode(let target, let snapshot):
                switch progressOrchestrator.targetForWatchedUpTo(
                    episodes: window.subject.episodes,
                    current: states,
                    target: target
                ) {
                case .success(let wanted):
                    var preservedTimestamps: [Int: Int64] = [:]
                    for (episodeId, status) in wanted {
                        if let baseline = snapshot[episodeId], baseline.status == status {
                            preservedTimestamps[episodeId] = baseline.updatedAtMillis
                        }
                    }
                    return try await watchStateStore.syncEpisodeWatchStates(
                        subjectId: window.subject.subjectId,
                        episodes: window.subject.episodes,
                        target: wanted,
                        session: window.session,
                        updatedAtMillisByEpisode: preservedTimestamps
                    )
                case .failed(let failure):
                    return .failed(failure)
                }
            case .book(let book):
                return try await watchStateStore.syncBookProgress(
                    subjectId: window.subject.subjectId,
                    session: window.session,
                    epStatus: book.epTarget,
                    volStatus: book.volTarget
                )
            }
        }

        // MARK: - Window Commit & Rollback

        private func commitWindow(subjectId: Int, expectedIntent: Int64) async {
            guard let window = windows[subjectId], window.intent == expectedIntent else { return }
            timers.removeValue(forKey: subjectId)
            windows.removeValue(forKey: subjectId)
            switch window.kind {
            case .episode(_, let snapshot):
                inFlightEpisodeSnapshots[subjectId] = InFlightEpisodeBaseline(
                    session: window.session,
                    intent: window.intent,
                    snapshot: snapshot
                )
            case .book(let book):
                inFlightBooks[subjectId] = InFlightBookState(
                    session: window.session,
                    intent: window.intent,
                    book: book
                )
            }
            pendingEntries.removeValue(forKey: subjectId)
            broadcastPending()
            beginSend(subject: window.subject, session: window.session)

            let taskId = UUID()
            if let promise = window.settlementPromise {
                inFlightPromises[taskId] = promise
            }
            let orchestrator = progressOrchestrator
            commitTasks[taskId] = Task {
                defer {
                    self.finishCommitTask(id: taskId)
                }
                let reconciledFlag = ReconciledFlag()
                let singleForwardPatchFlag = ReconciledFlag()
                let result: Outcome<Void>
                do {
                    result = try await orchestrator.withSubjectLock(subjectId: subjectId) {
                        let outcome = try await self.send(
                            window: window,
                            reconciledFlag: reconciledFlag,
                            singleForwardPatchFlag: singleForwardPatchFlag
                        )
                        if case .success = outcome {
                            switch window.kind {
                            case .episode(let target, let snapshot):
                                await self.recordConfirmedEpisode(
                                    subjectId: subjectId,
                                    session: window.session,
                                    episodes: window.subject.episodes,
                                    target: target,
                                    fallbackBaseline: snapshot,
                                    confirmedAtMillis: self.watchStateStore.currentTimeMillis()
                                )
                            case .book(let book):
                                await self.recordConfirmedBook(
                                    subjectId: subjectId,
                                    session: window.session,
                                    book: book
                                )
                            }
                        }
                        return outcome
                    }
                } catch is CancellationError {
                    await self.clearInFlightStateIfMatching(subjectId: subjectId, intent: window.intent)
                    await self.endSend(subjectId: subjectId)
                    window.settlementPromise?.resolve(.cancelled)
                    return
                } catch {
                    if let failure = try? classifyFailure(error) {
                        result = .failed(failure)
                    } else {
                        await self.clearInFlightStateIfMatching(subjectId: subjectId, intent: window.intent)
                        await self.endSend(subjectId: subjectId)
                        window.settlementPromise?.resolve(.cancelled)
                        return
                    }
                }

                switch result {
                case .success:
                    await self.clearInFlightStateIfMatching(subjectId: subjectId, intent: window.intent)
                    self.clearWaiterFailureIfLatest(subjectId: subjectId, intent: window.intent)
                    await self.endSend(subjectId: subjectId)
                    window.settlementPromise?.resolve(.succeeded)
                case .failed(let failure):
                    let rollbackStatus = await self.rollback(
                        window: window,
                        reconciled: reconciledFlag.value,
                        skipServerRefetch: singleForwardPatchFlag.value
                    )
                    await self.clearInFlightStateIfMatching(subjectId: subjectId, intent: window.intent)
                    self.emitError(
                        ProgressWriteError(origin: window.origin, subjectId: subjectId, failure: failure),
                        recordsWaiterFailure: rollbackStatus != .superseded
                    )
                    await self.endSend(subjectId: subjectId)
                    switch rollbackStatus {
                    case .rolledBack:
                        window.settlementPromise?.resolve(.failed(failure))
                    case .superseded:
                        window.settlementPromise?.resolve(.superseded)
                    case .restorationFailed:
                        if Task.isCancelled {
                            window.settlementPromise?.resolve(.cancelled)
                        } else {
                            window.settlementPromise?.resolve(.rollbackFailed(failure))
                        }
                    }
                }
            }
        }

        private func inFlightBook(for subjectId: Int, session: AccountSession) -> BookWindowState? {
            guard let entry = inFlightBooks[subjectId], entry.session == session else { return nil }
            return entry.book
        }

        private func inFlightEpisodeSnapshot(for subjectId: Int, session: AccountSession) -> [Int: EpisodeWatchEntry]? {
            guard let entry = inFlightEpisodeSnapshots[subjectId], entry.session == session else { return nil }
            return entry.snapshot
        }

        private func clearInFlightStateIfMatching(subjectId: Int, intent: Int64) async {
            _ = try? await localWriteGates.withLock(subjectId: subjectId) {
                await self.removeInFlightState(subjectId: subjectId, intent: intent)
            }
        }

        private func removeInFlightState(subjectId: Int, intent: Int64) {
            if inFlightBooks[subjectId]?.intent == intent {
                inFlightBooks.removeValue(forKey: subjectId)
            }
            if inFlightEpisodeSnapshots[subjectId]?.intent == intent {
                inFlightEpisodeSnapshots.removeValue(forKey: subjectId)
            }
        }

        private func recordConfirmedBook(subjectId: Int, session: AccountSession, book: BookWindowState) {
            var entry = confirmedBooks[subjectId]?.session == session
                ? confirmedBooks[subjectId]!
                : ConfirmedBookBaseline(session: session)
            if let epTarget = book.epTarget {
                entry.ep = epTarget
            }
            if let volTarget = book.volTarget {
                entry.vol = volTarget
            }
            confirmedBooks[subjectId] = entry
        }

        private func confirmedBook(for subjectId: Int, session: AccountSession) -> ConfirmedBookBaseline? {
            guard let entry = confirmedBooks[subjectId], entry.session == session else { return nil }
            return entry
        }

        private func recordConfirmedEpisode(
            subjectId: Int,
            session: AccountSession,
            episodes: [EpisodeBo],
            target: EpisodeProgressTarget,
            fallbackBaseline: [Int: EpisodeWatchEntry],
            confirmedAtMillis: Int64
        ) {
            let base = confirmedEpisodeStates[subjectId]?.session == session
                ? confirmedEpisodeStates[subjectId]!.entries
                : fallbackBaseline
            guard let updatedStatuses = EpisodeTracking.statesAfterWatchedUpTo(
                episodes: episodes,
                current: base.mapValues(\.status),
                target: target
            ) else { return }
            var next = base
            for (episodeId, status) in updatedStatuses {
                if let existing = base[episodeId], existing.status == status {
                    next[episodeId] = existing
                } else {
                    next[episodeId] = EpisodeWatchEntry(
                        status: status,
                        updatedAtMillis: status == .none ? 0 : confirmedAtMillis
                    )
                }
            }
            confirmedEpisodeStates[subjectId] = ConfirmedEpisodeBaseline(session: session, entries: next)
        }

        private func confirmedEpisodeState(for subjectId: Int, session: AccountSession) -> [Int: EpisodeWatchEntry]? {
            guard let entry = confirmedEpisodeStates[subjectId], entry.session == session else { return nil }
            return entry.entries
        }

        private func finishCommitTask(id: UUID) {
            commitTasks.removeValue(forKey: id)
            inFlightPromises.removeValue(forKey: id)
        }

        private func clearWaiterFailureIfLatest(subjectId: Int, intent: Int64) {
            if isLatest(subjectId: subjectId, intent: intent) {
                waiterFailureBySubject.removeValue(forKey: subjectId)
            }
        }

        private func send(
            window: WindowState,
            reconciledFlag: ReconciledFlag,
            singleForwardPatchFlag: ReconciledFlag
        ) async throws(CancellationError) -> Outcome<Void> {
            let subjectId = window.subject.subjectId
            let ensureGate: LocalPublish
            if case .episode = window.kind {
                let gates = localWriteGates
                let watchStore = watchStateStore
                let session = window.session
                let intent = window.intent
                ensureGate = LocalPublish { block in
                    try await gates.withLock(subjectId: subjectId) {
                        guard await self.isLatest(subjectId: subjectId, intent: intent) else { return }
                        try await block()
                        _ = try? await watchStore.resyncCollectionWatchedCount(
                            subjectId: subjectId,
                            session: session
                        )
                        if reconciledFlag.value {
                            await self.removeInFlightState(subjectId: subjectId, intent: intent)
                        }
                    }
                }
            } else {
                ensureGate = publishGate(
                    subjectId: subjectId,
                    intent: window.intent,
                    clearInFlightAfterPublish: { reconciledFlag.value }
                )
            }
            let created = try await ensureCollected(
                subject: window.subject,
                session: window.session,
                localPublish: ensureGate,
                onReconciled: { reconciledFlag.mark() }
            )
            if case .failed = created {
                return created
            }
            switch window.kind {
            case .episode(let target, let snapshot):
                let episodeGate = publishGate(
                    subjectId: subjectId,
                    intent: window.intent,
                    clearInFlightAfterPublish: { true }
                )
                if window.origin.commitsImmediately,
                   window.subject.hasCollection,
                   window.showsIncrementBadge {
                    let effectiveBaseline = confirmedEpisodeState(for: subjectId, session: window.session) ?? snapshot
                    if let forward = Self.forwardOnlyAddedEpisodes(
                        episodes: window.subject.episodes,
                        baseline: effectiveBaseline,
                        target: target
                    ) {
                        singleForwardPatchFlag.mark()
                        return try await progressOrchestrator.markForwardEpisodesWatched(
                            subjectId: subjectId,
                            episodes: window.subject.episodes,
                            episodeIds: forward.addedIds,
                            target: forward.wanted,
                            localPublish: episodeGate,
                            session: window.session
                        )
                    }
                }
                return try await progressOrchestrator.markWatchedUpTo(
                    subjectId: subjectId,
                    target: target,
                    localPublish: episodeGate,
                    session: window.session
                )
            case .book(let book):
                let bookGate = publishGate(
                    subjectId: subjectId,
                    intent: window.intent,
                    clearInFlightAfterPublish: { true }
                )
                let modify = CollectionModify(epStatus: book.epTarget, volStatus: book.volTarget)
                return try await collectionStore.updateCollection(
                    subjectId: subjectId,
                    modify: modify,
                    subjectType: window.subject.subjectType,
                    expectedSession: window.session,
                    localPublish: bookGate,
                    onReconciled: { reconciledFlag.mark() }
                )
            }
        }

        private nonisolated static func forwardOnlyAddedEpisodes(
            episodes: [EpisodeBo],
            baseline: [Int: EpisodeWatchEntry],
            target: EpisodeProgressTarget
        ) -> (addedIds: [Int], wanted: [Int: EpisodeStatus])? {
            let baselineStatuses = baseline.mapValues(\.status)
            guard let wanted = EpisodeTracking.statesAfterWatchedUpTo(
                episodes: episodes,
                current: baselineStatuses,
                target: target
            ) else {
                return nil
            }
            var addedIds: [Int] = []
            for ep in EpisodeTracking.mainEpisodes(episodes) {
                let currentStatus = baselineStatuses[ep.id] ?? .none
                let desiredStatus = wanted[ep.id] ?? .none
                if desiredStatus == currentStatus {
                    continue
                }
                guard desiredStatus == .done else {
                    return nil
                }
                addedIds.append(ep.id)
            }
            guard !addedIds.isEmpty else {
                return nil
            }
            return (addedIds: addedIds, wanted: wanted)
        }

        private func ensureCollected(
            subject: ProgressSubject,
            session: AccountSession,
            localPublish: LocalPublish,
            onReconciled: @escaping @Sendable () -> Void = {}
        ) async throws(CancellationError) -> Outcome<Void> {
            guard !subject.hasCollection else { return .success(()) }
            return try await collectionStore.updateCollection(
                subjectId: subject.subjectId,
                modify: CollectionModify(type: CollectionType.startedByProgress),
                subjectType: subject.subjectType,
                expectedSession: session,
                localPublish: localPublish,
                onReconciled: onReconciled
            )
        }

        private enum RollbackStatus {
            case rolledBack
            case superseded
            case restorationFailed
        }

        private func rollback(
            window: WindowState,
            reconciled: Bool,
            skipServerRefetch: Bool = false
        ) async -> RollbackStatus {
            let subjectId = window.subject.subjectId
            switch window.kind {
            case .episode(_, let snapshot):
                guard isLatest(subjectId: subjectId, intent: window.intent) else { return .superseded }
                let targetEntries: [Int: EpisodeWatchEntry]
                if skipServerRefetch {
                    targetEntries = confirmedEpisodeState(for: subjectId, session: window.session) ?? snapshot
                } else {
                    let serverEntries: Outcome<[Int: EpisodeWatchEntry]>
                    do {
                        serverEntries = try await watchStateStore.fetchServerEpisodeWatchEntries(
                            subjectId: subjectId,
                            expectedSession: window.session
                        )
                    } catch {
                        return .restorationFailed
                    }
                    if case .success(let map) = serverEntries {
                        targetEntries = map
                    } else {
                        targetEntries = confirmedEpisodeState(for: subjectId, session: window.session) ?? snapshot
                    }
                }
                // 仅按正片回写本地状态与原始观看时间戳并在同事务重算收藏已看数：绝不释放整条目的 hold，
                // 也不碰在途或刚落地的特别篇记录；仅在本地恢复真正返回 `.success` 后才确认回滚完成。
                let enteredGate = ReconciledFlag()
                let restored = ReconciledFlag()
                let rollbackGate = publishGate(
                    subjectId: subjectId,
                    intent: window.intent,
                    clearInFlightAfterPublish: { true }
                )
                do {
                    try await rollbackGate.publish {
                        enteredGate.mark()
                        let outcome = try await self.watchStateStore.restoreEpisodeWatchEntries(
                            subjectId: subjectId,
                            episodes: window.subject.episodes,
                            entries: targetEntries,
                            session: window.session
                        )
                        if case .success = outcome {
                            restored.mark()
                        }
                    }
                } catch {
                    return .restorationFailed
                }
                if !enteredGate.value {
                    return .superseded
                }
                return restored.value ? .rolledBack : .restorationFailed
            case .book(let book):
                guard isLatest(subjectId: subjectId, intent: window.intent) else { return .superseded }
                if !reconciled {
                    let confirmed = confirmedBook(for: subjectId, session: window.session)
                    let rollbackEp = book.epSnapshot.map { confirmed?.ep ?? $0 }
                    let rollbackVol = book.volSnapshot.map { confirmed?.vol ?? $0 }
                    let enteredGate = ReconciledFlag()
                    let restored = ReconciledFlag()
                    let rollbackGate = publishGate(
                        subjectId: subjectId,
                        intent: window.intent,
                        clearInFlightAfterPublish: { true }
                    )
                    do {
                        try await rollbackGate.publish {
                            enteredGate.mark()
                            let outcome = try await self.watchStateStore.syncBookProgress(
                                subjectId: subjectId,
                                session: window.session,
                                epStatus: rollbackEp,
                                volStatus: rollbackVol
                            )
                            if case .success = outcome {
                                restored.mark()
                            }
                        }
                    } catch {
                        return .restorationFailed
                    }
                    if !enteredGate.value {
                        return .superseded
                    }
                    return restored.value ? .rolledBack : .restorationFailed
                }
                return isLatest(subjectId: subjectId, intent: window.intent) ? .rolledBack : .superseded
            }
        }

        // MARK: - Special Episode Toggle

        private func handleSpecialToggle(
            origin: ProgressOrigin,
            subject: ProgressSubject,
            episode: EpisodeBo,
            session: AccountSession
        ) async {
            let subjectId = subject.subjectId
            do {
                try await localWriteGates.withLock(subjectId: subjectId) {
                    try await self.performHandleSpecialToggleUnlocked(
                        origin: origin,
                        subject: subject,
                        episode: episode,
                        session: session
                    )
                }
            } catch is CancellationError {
                await settle(subjectId: subjectId)
            } catch {
                if let failure = try? classifyFailure(error) {
                    emitError(ProgressWriteError(origin: origin, subjectId: subjectId, failure: failure))
                }
                await settle(subjectId: subjectId)
            }
        }

        private func performHandleSpecialToggleUnlocked(
            origin: ProgressOrigin,
            subject: ProgressSubject,
            episode: EpisodeBo,
            session: AccountSession
        ) async throws {
            let subjectId = subject.subjectId
            try await tokenStore.requireCurrent(session)
            guard session.isAuthenticated else { throw Failure.notLoggedIn }
            currentSession = session
            let entries = try await watchStateStore.cachedWatchEntries(subjectId: subjectId, expectedSession: session)
            let beforeEntry = entries[episode.id] ?? EpisodeWatchEntry(status: EpisodeStatus.none, updatedAtMillis: 0)
            let want = EpisodeTracking.specialToggleTarget(current: entries[episode.id]?.status)
            await progressHolds.hold(subjectId: subjectId)
            let written = try await watchStateStore.syncSingleEpisodeWatchState(
                subjectId: subjectId,
                episodeId: episode.id,
                status: want,
                session: session
            )
            if case .failed(let failure) = written {
                await settle(subjectId: subjectId)
                emitError(ProgressWriteError(origin: origin, subjectId: subjectId, failure: failure))
                return
            }
            insertActive(subjectId)

            intentSeq += 1
            let intent = intentSeq
            let key = SpecialKey(session: session, episodeId: episode.id)
            var flight = specialFlights[key] ?? SpecialFlight(
                confirmed: beforeEntry,
                intent: intent,
                count: 0
            )
            flight.intent = intent
            flight.count += 1
            specialFlights[key] = flight
            beginSend(subject: subject, session: session)

            let taskId = UUID()
            let previousSubmit = lastSpecialSubmitTask[subjectId]
            let orchestrator = progressOrchestrator
            let watchStore = watchStateStore
            let gates = localWriteGates
            let specialEnsureGate = LocalPublish { block in
                try await gates.withLock(subjectId: subjectId) {
                    try await block()
                    if !EpisodeTracking.tracksCounts(subject.subjectType) {
                        _ = try? await watchStore.resyncCollectionWatchedCount(
                            subjectId: subjectId,
                            session: session
                        )
                    }
                }
            }
            // 仅串行锁内网络提交以保持点击顺序；失败后的服务端只读回查与回滚落在锁外，绝不阻塞后续点击提交。
            let submitTask = Task<Outcome<Void>?, Never> {
                _ = await previousSubmit?.value
                guard !Task.isCancelled else { return nil }
                do {
                    return try await orchestrator.withSubjectLock(subjectId: subjectId) {
                        let created = try await self.ensureCollected(
                            subject: subject,
                            session: session,
                            localPublish: specialEnsureGate
                        )
                        if case .failed = created { return created }
                        let updated = try await watchStore.updateEpisodeStatus(
                            episodeId: episode.id,
                            status: want,
                            expectedSession: session
                        )
                        if case .success = updated {
                            await self.recordSpecialConfirmed(
                                key: key,
                                entry: EpisodeWatchEntry(
                                    status: want,
                                    updatedAtMillis: want == .none ? 0 : watchStore.currentTimeMillis()
                                )
                            )
                        }
                        return updated
                    }
                } catch is CancellationError {
                    return nil
                } catch {
                    if let failure = try? classifyFailure(error) {
                        return .failed(failure)
                    }
                    return nil
                }
            }
            lastSpecialSubmitTask[subjectId] = submitTask

            let specialTask = Task {
                defer {
                    self.finishCommitTask(id: taskId)
                }
                let maybeResult = await withTaskCancellationHandler {
                    await submitTask.value
                } onCancel: {
                    submitTask.cancel()
                }
                guard let result = maybeResult else {
                    await self.finishSpecialFlight(key: key, subjectId: subjectId)
                    return
                }

                if case .failed(let failure) = result {
                    let shouldReadServer = failure != .sessionChanged && self.isLatestSpecial(key: key, intent: intent)
                    let serverEntries: Outcome<[Int: EpisodeWatchEntry]>?
                    if shouldReadServer {
                        serverEntries = try? await watchStore.fetchServerEpisodeWatchEntries(
                            subjectId: subjectId,
                            expectedSession: session
                        )
                    } else {
                        serverEntries = nil
                    }
                    await self.rollbackSpecialIfLatest(
                        key: key,
                        subjectId: subjectId,
                        episodeId: episode.id,
                        session: session,
                        intent: intent,
                        serverEntries: serverEntries
                    )
                }
                await self.finishSpecialFlight(key: key, subjectId: subjectId)
                if case .failed(let failure) = result {
                    self.emitError(ProgressWriteError(origin: origin, subjectId: subjectId, failure: failure))
                }
            }
            commitTasks[taskId] = specialTask
        }

        private func recordSpecialConfirmed(key: SpecialKey, entry: EpisodeWatchEntry) {
            guard var flight = specialFlights[key] else { return }
            flight.confirmed = entry
            specialFlights[key] = flight
        }

        private func isLatestSpecial(key: SpecialKey, intent: Int64) -> Bool {
            specialFlights[key]?.intent == intent
        }

        private func rollbackSpecialIfLatest(
            key: SpecialKey,
            subjectId: Int,
            episodeId: Int,
            session: AccountSession,
            intent: Int64,
            serverEntries: Outcome<[Int: EpisodeWatchEntry]>?
        ) async {
            _ = try? await localWriteGates.withLock(subjectId: subjectId) {
                guard let entry = await self.resolveSpecialRollbackEntry(
                    key: key,
                    episodeId: episodeId,
                    intent: intent,
                    serverEntries: serverEntries
                ) else {
                    return
                }
                _ = try? await self.watchStateStore.restoreSingleEpisodeWatchEntry(
                    subjectId: subjectId,
                    episodeId: episodeId,
                    entry: entry,
                    session: session
                )
            }
        }

        private func resolveSpecialRollbackEntry(
            key: SpecialKey,
            episodeId: Int,
            intent: Int64,
            serverEntries: Outcome<[Int: EpisodeWatchEntry]>?
        ) -> EpisodeWatchEntry? {
            guard var flight = specialFlights[key], flight.intent == intent else { return nil }
            if case .success(let map) = serverEntries {
                flight.confirmed = map[episodeId] ?? EpisodeWatchEntry(status: EpisodeStatus.none, updatedAtMillis: 0)
                specialFlights[key] = flight
            }
            return flight.confirmed
        }

        private func finishSpecialFlight(key: SpecialKey, subjectId: Int) async {
            if var flight = specialFlights[key] {
                flight.count -= 1
                if flight.count <= 0 {
                    specialFlights.removeValue(forKey: key)
                } else {
                    specialFlights[key] = flight
                }
            }
            await endSend(subjectId: subjectId)
        }

        // MARK: - Intent, Holds & Broadcasts

        private func isLatest(subjectId: Int, intent: Int64) -> Bool {
            latestIntent[subjectId] == intent
        }

        private func publishGate(
            subjectId: Int,
            intent: Int64,
            clearInFlightAfterPublish: @escaping @Sendable () -> Bool = { false }
        ) -> LocalPublish {
            let gates = localWriteGates
            return LocalPublish { block in
                try await gates.withLock(subjectId: subjectId) {
                    guard await self.isLatest(subjectId: subjectId, intent: intent) else { return }
                    try await block()
                    if clearInFlightAfterPublish() {
                        await self.removeInFlightState(subjectId: subjectId, intent: intent)
                    }
                }
            }
        }

        private func beginSend(subject: ProgressSubject, session: AccountSession) {
            let id = subject.subjectId
            inFlight[id, default: 0] += 1
            if !subject.hasCollection {
                var set = creatingBySubject[id] ?? []
                set.insert(session)
                creatingBySubject[id] = set
                broadcastCreating()
            }
        }

        private func endSend(subjectId: Int) async {
            let remaining = (inFlight[subjectId] ?? 1) - 1
            if remaining > 0 {
                inFlight[subjectId] = remaining
            } else {
                inFlight.removeValue(forKey: subjectId)
            }
            await settle(subjectId: subjectId)
        }

        private func settle(subjectId: Int) async {
            if inFlight[subjectId] != nil || windows[subjectId] != nil {
                await progressHolds.hold(subjectId: subjectId)
            } else {
                await progressHolds.release(subjectId: subjectId)
                latestIntent.removeValue(forKey: subjectId)
                lastSpecialSubmitTask.removeValue(forKey: subjectId)
                inFlightBooks.removeValue(forKey: subjectId)
                confirmedBooks.removeValue(forKey: subjectId)
                inFlightEpisodeSnapshots.removeValue(forKey: subjectId)
                confirmedEpisodeStates.removeValue(forKey: subjectId)
                if creatingBySubject.removeValue(forKey: subjectId) != nil {
                    broadcastCreating()
                }
                if activeSubjects.remove(subjectId) != nil {
                    broadcastActive()
                    if let waiters = idleWaiters.removeValue(forKey: subjectId) {
                        let failure = waiterFailureBySubject.removeValue(forKey: subjectId)
                        for continuation in waiters.values {
                            continuation.resume(returning: failure)
                        }
                    }
                }
            }
        }

        private func insertActive(_ subjectId: Int) {
            if activeSubjects.insert(subjectId).inserted {
                waiterFailureBySubject.removeValue(forKey: subjectId)
                broadcastActive()
            }
        }

        private func filteredPending() -> [Int: EpPendingVisual] {
            var map: [Int: EpPendingVisual] = [:]
            for (id, entry) in pendingEntries where entry.session == currentSession {
                map[id] = entry.visual
            }
            return map
        }

        private func filteredCreating() -> Set<Int> {
            var set = Set<Int>()
            for (id, sessions) in creatingBySubject where sessions.contains(currentSession) {
                set.insert(id)
            }
            return set
        }

        private func broadcastPending() {
            let snapshot = filteredPending()
            for continuation in pendingSubscribers.values {
                continuation.yield(snapshot)
            }
        }

        private func broadcastActive() {
            let snapshot = activeSubjects
            for continuation in activeSubscribers.values {
                continuation.yield(snapshot)
            }
        }

        private func broadcastCreating() {
            let snapshot = filteredCreating()
            for continuation in creatingSubscribers.values {
                continuation.yield(snapshot)
            }
        }

        private func emitError(
            _ error: ProgressWriteError,
            recordsWaiterFailure: Bool = true
        ) {
            if recordsWaiterFailure {
                waiterFailureBySubject[error.subjectId] = error.failure
            }
            for continuation in errorSubscribers.values {
                continuation.yield(error)
            }
        }
    }

    private let state: State
    private let tokenStore: TokenStore
    private let actionContinuation: AsyncStream<Action>.Continuation
    private let loopTask: Task<Void, Never>
    private let sessionObserverTask: Task<Void, Never>

    public init(
        progressOrchestrator: ProgressOrchestrator,
        collectionStore: CollectionStore,
        watchStateStore: WatchStateStore,
        progressHolds: LocalProgressHolds,
        tokenStore: TokenStore,
        clock: @escaping @Sendable () -> UInt64 = CommitClock.nowNanos,
        awaitCommit: @escaping @Sendable (UInt64) async throws -> Void = { commitAt in
            let now = CommitClock.nowNanos()
            if commitAt > now {
                try await Task.sleep(nanoseconds: commitAt - now)
            }
        }
    ) {
        self.tokenStore = tokenStore
        let (stream, continuation) = AsyncStream<Action>.makeStream()
        self.actionContinuation = continuation
        let enqueue: @Sendable (Action) -> Void = { action in
            continuation.yield(action)
        }
        let state = State(
            progressOrchestrator: progressOrchestrator,
            collectionStore: collectionStore,
            watchStateStore: watchStateStore,
            progressHolds: progressHolds,
            tokenStore: tokenStore,
            clock: clock,
            awaitCommit: awaitCommit,
            enqueue: enqueue
        )
        self.state = state
        self.loopTask = Task {
            for await action in stream {
                await state.handle(action)
            }
        }
        self.sessionObserverTask = Task {
            let sessions = await tokenStore.sessionsWhenAvailable()
            for await session in sessions {
                continuation.yield(.sessionChanged(session))
            }
        }
    }

    deinit {
        actionContinuation.finish()
        loopTask.cancel()
        sessionObserverTask.cancel()
        let actorState = state
        Task { await actorState.shutdown() }
    }

    public func advance(origin: ProgressOrigin, subject: ProgressSubject, today: BangumiSite.CalendarDay, expectedSession: AccountSession) {
        actionContinuation.yield(
            .advance(
                origin: origin,
                subject: subject,
                today: today,
                expectedEpisodeId: nil,
                preCapturedSession: .success(expectedSession)
            )
        )
    }

    /// 供小组件等需先异步读取目标信息的入口调用：在调用时刻先捕获当前会话，期间换号则作废。
    public func advanceResolved(
        origin: ProgressOrigin,
        resolve: @Sendable () async throws -> AdvanceTarget?
    ) async throws(CancellationError) -> Bool {
        let captured = try await outcomeOf {
            try await self.tokenStore.requireSession()
        }
        let target: AdvanceTarget?
        do {
            target = try await resolve()
        } catch let cancel as CancellationError {
            throw cancel
        } catch {
            return false
        }
        guard let target else { return false }
        actionContinuation.yield(
            .advance(
                origin: origin,
                subject: target.subject,
                today: target.today,
                expectedEpisodeId: target.expectedEpisodeId,
                preCapturedSession: captured
            )
        )
        return true
    }

    /// 供后台通知「看过了」动作调用：先校验绑定会话再解析目标并入队推进，随后挂起直至该条目提交或回滚落定，
    /// 确保系统不会在网络提交完成前提前回收后台执行时间。
    public func advanceResolvedAndWait(
        origin: ProgressOrigin,
        expectedSession: AccountSession,
        resolve: @Sendable () async throws -> AdvanceTarget?
    ) async throws(CancellationError) -> Bool {
        let outcome = try await advanceResolvedAndWaitOutcome(
            origin: origin,
            expectedSession: expectedSession,
            resolve: resolve
        )
        return outcome != .notDispatched
    }

    /// 供小组件勾选与通知动作共用：校验会话、解析目标并等待该条目完成提交或失败回滚，返回原子捕获的最终结果。
    public func advanceResolvedAndWaitOutcome(
        origin: ProgressOrigin,
        expectedSession: AccountSession,
        resolve: @Sendable () async throws -> AdvanceTarget?
    ) async throws(CancellationError) -> ProgressAdvanceWaitOutcome {
        let captured = try await outcomeOf { () async throws -> AccountSession in
            try await self.tokenStore.requireCurrent(expectedSession)
            return expectedSession
        }
        guard case .success = captured else { return .notDispatched }
        let target: AdvanceTarget?
        do {
            target = try await resolve()
        } catch let cancel as CancellationError {
            throw cancel
        } catch {
            return .notDispatched
        }
        guard let target else { return .notDispatched }
        let subjectId = target.subject.subjectId
        actionContinuation.yield(
            .advance(
                origin: origin,
                subject: target.subject,
                today: target.today,
                expectedEpisodeId: target.expectedEpisodeId,
                preCapturedSession: captured
            )
        )
        let waiterId = UUID()
        let actorState = state
        let capturedFailure = await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Failure?, Never>) in
                actionContinuation.yield(.awaitIdle(subjectId: subjectId, waiterId: waiterId, continuation: continuation))
            }
        } onCancel: {
            Task { await actorState.cancelIdleWaiter(subjectId: subjectId, waiterId: waiterId) }
        }
        if Task.isCancelled {
            throw CancellationError()
        }
        if let capturedFailure {
            return .failed(capturedFailure)
        }
        return .succeeded
    }

    /// 供交互式小组件后台勾选调用：
    /// 在串行协调队列中校验会话与 `expectedEpisodeId`、立即完成本地 SQLite 乐观写入并入队远端提交后立刻返回，
    /// 让系统及时解除交互挂起锁并刷新小组件；远端网络提交与失败回滚通过返回的 `waitForSettlement` 在后台异步结案。
    public func advanceResolvedOptimistically(
        origin: ProgressOrigin,
        expectedSession: AccountSession,
        resolve: @Sendable () async throws -> AdvanceTarget?
    ) async throws(CancellationError) -> ProgressOptimisticAdvanceResult {
        let captured = try await outcomeOf { () async throws -> AccountSession in
            try await self.tokenStore.requireCurrent(expectedSession)
            return expectedSession
        }
        guard case .success = captured else { return .notDispatched }
        let target: AdvanceTarget?
        do {
            target = try await resolve()
        } catch let cancel as CancellationError {
            throw cancel
        } catch {
            return .notDispatched
        }
        guard let target else { return .notDispatched }
        let completion = OptimisticDispatchCompletion()
        actionContinuation.yield(
            .advanceOptimistic(
                origin: origin,
                subject: target.subject,
                today: target.today,
                expectedEpisodeId: target.expectedEpisodeId,
                preCapturedSession: captured,
                completion: completion
            )
        )
        let dispatched = await completion.wait()
        if Task.isCancelled {
            throw CancellationError()
        }
        switch dispatched {
        case .notDispatched:
            return .notDispatched
        case .failedLocally(let failure):
            return .failedLocally(failure)
        case .dispatched(let subjectId, let intent, let promise):
            return .dispatched(
                subjectId: subjectId,
                intent: intent,
                waitForSettlement: { () async throws(CancellationError) -> ProgressSettlementOutcome in
                    try await promise.wait()
                }
            )
        case .cancelled:
            throw CancellationError()
        }
    }

    public func watchUpTo(origin: ProgressOrigin, subject: ProgressSubject, target: EpisodeProgressTarget, expectedSession: AccountSession) {
        actionContinuation.yield(.watchUpTo(origin: origin, subject: subject, target: target, expectedSession: expectedSession))
    }

    public func toggleSpecial(origin: ProgressOrigin, subject: ProgressSubject, episode: EpisodeBo, expectedSession: AccountSession) {
        actionContinuation.yield(.toggleSpecial(origin: origin, subject: subject, episode: episode, expectedSession: expectedSession))
    }

    public func pendingSnapshot() async -> [Int: EpPendingVisual] {
        await state.pendingSnapshot()
    }

    public func activeSnapshot() async -> Set<Int> {
        await state.activeSnapshot()
    }

    public func creatingCollectionSnapshot() async -> Set<Int> {
        await state.creatingSnapshot()
    }

    public func observePending() -> AsyncStream<[Int: EpPendingVisual]> {
        let actorState = state
        return AsyncStream { continuation in
            let id = UUID()
            let task = Task {
                await actorState.addPendingSubscriber(id: id, continuation: continuation)
            }
            continuation.onTermination = { _ in
                task.cancel()
                Task { await actorState.removePendingSubscriber(id: id) }
            }
        }
    }

    public func observeActive() -> AsyncStream<Set<Int>> {
        let actorState = state
        return AsyncStream { continuation in
            let id = UUID()
            let task = Task {
                await actorState.addActiveSubscriber(id: id, continuation: continuation)
            }
            continuation.onTermination = { _ in
                task.cancel()
                Task { await actorState.removeActiveSubscriber(id: id) }
            }
        }
    }

    public func observeCreatingCollection() -> AsyncStream<Set<Int>> {
        let actorState = state
        return AsyncStream { continuation in
            let id = UUID()
            let task = Task {
                await actorState.addCreatingSubscriber(id: id, continuation: continuation)
            }
            continuation.onTermination = { _ in
                task.cancel()
                Task { await actorState.removeCreatingSubscriber(id: id) }
            }
        }
    }

    public func observeErrors() -> AsyncStream<ProgressWriteError> {
        let actorState = state
        return AsyncStream { continuation in
            let id = UUID()
            let task = Task {
                await actorState.addErrorSubscriber(id: id, continuation: continuation)
            }
            continuation.onTermination = { _ in
                task.cancel()
                Task { await actorState.removeErrorSubscriber(id: id) }
            }
        }
    }
}

private final class SubjectLocalWriteGates: Sendable {
    private actor LockTable {
        private var locks: [Int: AsyncSerialLock] = [:]

        func lock(for subjectId: Int) -> AsyncSerialLock {
            if let existing = locks[subjectId] {
                return existing
            }
            let created = AsyncSerialLock()
            locks[subjectId] = created
            return created
        }
    }

    private let table = LockTable()

    func withLock<T: Sendable>(
        subjectId: Int,
        operation: @Sendable () async throws -> T
    ) async throws -> T {
        let lock = await table.lock(for: subjectId)
        return try await lock.withLock(operation)
    }
}

private final class ReconciledFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var flag = false

    func mark() {
        lock.lock()
        flag = true
        lock.unlock()
    }

    var value: Bool {
        lock.lock()
        defer { lock.unlock() }
        return flag
    }
}

private final class OptimisticDispatchCompletion: Sendable {
    private struct Box {
        var continuation: CheckedContinuation<EpTapCoordinator.OptimisticDispatchOutcome, Never>?
        var result: EpTapCoordinator.OptimisticDispatchOutcome?
    }

    private let box = Mutex<Box>(Box())

    var isCancelled: Bool {
        box.withLock {
            if case .cancelled = $0.result {
                return true
            }
            return false
        }
    }

    func finish(_ outcome: EpTapCoordinator.OptimisticDispatchOutcome) {
        let cont = box.withLock { state -> CheckedContinuation<EpTapCoordinator.OptimisticDispatchOutcome, Never>? in
            guard state.result == nil else { return nil }
            state.result = outcome
            let pending = state.continuation
            state.continuation = nil
            return pending
        }
        cont?.resume(returning: outcome)
    }

    func cancel() {
        finish(.cancelled)
    }

    func wait() async -> EpTapCoordinator.OptimisticDispatchOutcome {
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let ready = box.withLock { state -> EpTapCoordinator.OptimisticDispatchOutcome? in
                    if let result = state.result {
                        return result
                    }
                    if Task.isCancelled {
                        state.result = .cancelled
                        return .cancelled
                    }
                    state.continuation = continuation
                    return nil
                }
                if let ready {
                    continuation.resume(returning: ready)
                }
            }
        } onCancel: {
            self.cancel()
        }
    }
}

private final class IntentSettlementPromise: Sendable {
    private struct Box {
        var outcome: ProgressSettlementOutcome?
        var waiters: [UUID: CheckedContinuation<ProgressSettlementOutcome, any Error>] = [:]
        var cancelledWaiters: Set<UUID> = []
    }

    private enum WaitRegistration {
        case resolved(ProgressSettlementOutcome)
        case cancelled
        case registered
    }

    private let box = Mutex<Box>(Box())

    func resolve(_ outcome: ProgressSettlementOutcome) {
        let waiters = box.withLock { state -> [CheckedContinuation<ProgressSettlementOutcome, any Error>] in
            guard state.outcome == nil else { return [] }
            state.outcome = outcome
            let pending = Array(state.waiters.values)
            state.waiters.removeAll()
            state.cancelledWaiters.removeAll()
            return pending
        }
        for waiter in waiters {
            waiter.resume(returning: outcome)
        }
    }

    func wait() async throws(CancellationError) -> ProgressSettlementOutcome {
        let waiterId = UUID()
        do {
            return try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { continuation in
                    let registration = box.withLock { state -> WaitRegistration in
                        if let outcome = state.outcome {
                            state.cancelledWaiters.remove(waiterId)
                            return .resolved(outcome)
                        }
                        if state.cancelledWaiters.remove(waiterId) != nil || Task.isCancelled {
                            return .cancelled
                        }
                        state.waiters[waiterId] = continuation
                        return .registered
                    }
                    switch registration {
                    case .resolved(let outcome):
                        continuation.resume(returning: outcome)
                    case .cancelled:
                        continuation.resume(throwing: CancellationError())
                    case .registered:
                        break
                    }
                }
            } onCancel: {
                let waiter = self.box.withLock { state -> CheckedContinuation<ProgressSettlementOutcome, any Error>? in
                    if let existing = state.waiters.removeValue(forKey: waiterId) {
                        return existing
                    }
                    if state.outcome == nil {
                        state.cancelledWaiters.insert(waiterId)
                    }
                    return nil
                }
                waiter?.resume(throwing: CancellationError())
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw CancellationError()
        }
    }
}
