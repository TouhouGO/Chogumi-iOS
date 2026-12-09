import ChogumiModel
import Foundation
import Synchronization

/// 幂等一次性后台执行保护令牌：确保系统后台任务（`UIBackgroundTaskIdentifier`）在远端提交结案、任务取消或系统到期回调中
/// 严格只释放一次，既防止主 App 在 `perform()` 返回后被提前挂起，也杜绝重复释放或超时看门狗终止。
public final class WidgetBackgroundTaskToken: Sendable {
    private let ended = Mutex<Bool>(false)
    private let endHandler: @Sendable () -> Void

    public init(endHandler: @escaping @Sendable () -> Void) {
        self.endHandler = endHandler
    }

    public var isEnded: Bool {
        ended.withLock { $0 }
    }

    public func end() {
        let shouldEnd = ended.withLock { alreadyEnded -> Bool in
            guard !alreadyEnded else { return false }
            alreadyEnded = true
            return true
        }
        if shouldEnd {
            endHandler()
        }
    }
}

/// 交互式小组件勾选意图的乐观提交与后台结案驱动器（`@MainActor` 单一真源）：
/// - `execute(...)` 仅等待本地 SQLite 乐观写入 + 纯本地快照落盘（几十毫秒内返回），绝不在 `perform()` 内阻塞等待远端 HTTP 往返；
/// - 返回前向系统申请 `WidgetBackgroundTaskToken` 保护主 App 进程存活直至远端批量 `PATCH` 完成或失败回滚写盘；
/// - 远端成功时不触发多余时间线重载；远端失败时回读本地已回滚的「下一话」章节 ID、写入失败表并强制重载小组件；
/// - 正确处理同集并发去重、连点推进（旧意图被接管不覆写新态）、跨号/登出隔离、后台任务到期与 `stop()` 取消。
@MainActor
public final class WidgetMarkWatchedExecutor {
    public static let defaultBackgroundTaskName = "chogumi.widget.markWatched"

    public typealias BeginBackgroundTask = @MainActor @Sendable (
        _ name: String,
        _ onExpiration: @escaping @MainActor @Sendable () -> Void
    ) -> WidgetBackgroundTaskToken

    public typealias ResolveRolledBackEpisodeId = @Sendable (
        _ subjectId: Int,
        _ expectedSession: AccountSession,
        _ todayOverride: BangumiSite.CalendarDay
    ) async throws -> Int?

    public struct Callbacks: Sendable {
        public let clearFailure: @MainActor @Sendable (_ subjectId: Int, _ account: WidgetSnapshotAccount) -> Void
        public let recordFailure: @MainActor @Sendable (_ failure: WidgetWriteFailure, _ account: WidgetSnapshotAccount) -> Void
        public let rebuildOptimistic: @MainActor @Sendable (_ sourceKind: String?) async -> [String]
        public let reloadCompanionKind: @MainActor @Sendable (_ kind: String) -> Void
        public let rebuildAndReloadAfterRollback: @MainActor @Sendable () async -> Void
        public let rebuildOnly: @MainActor @Sendable (_ forceReload: Bool) async -> Void
        public let onSettlementCompleted: @MainActor @Sendable (_ subjectId: Int, _ outcome: ProgressSettlementOutcome) async -> Void

        public init(
            clearFailure: @escaping @MainActor @Sendable (_ subjectId: Int, _ account: WidgetSnapshotAccount) -> Void,
            recordFailure: @escaping @MainActor @Sendable (_ failure: WidgetWriteFailure, _ account: WidgetSnapshotAccount) -> Void,
            rebuildOptimistic: @escaping @MainActor @Sendable (_ sourceKind: String?) async -> [String],
            reloadCompanionKind: @escaping @MainActor @Sendable (_ kind: String) -> Void,
            rebuildAndReloadAfterRollback: @escaping @MainActor @Sendable () async -> Void,
            rebuildOnly: @escaping @MainActor @Sendable (_ forceReload: Bool) async -> Void,
            onSettlementCompleted: @escaping @MainActor @Sendable (_ subjectId: Int, _ outcome: ProgressSettlementOutcome) async -> Void = { _, _ in }
        ) {
            self.clearFailure = clearFailure
            self.recordFailure = recordFailure
            self.rebuildOptimistic = rebuildOptimistic
            self.reloadCompanionKind = reloadCompanionKind
            self.rebuildAndReloadAfterRollback = rebuildAndReloadAfterRollback
            self.rebuildOnly = rebuildOnly
            self.onSettlementCompleted = onSettlementCompleted
        }
    }

    private struct InFlightOptimisticKey: Hashable {
        let account: WidgetSnapshotAccount
        let subjectId: Int
        let episodeId: Int
    }

    private struct ActiveSettlement {
        let subjectId: Int
        let task: Task<Void, Never>
        let token: WidgetBackgroundTaskToken
    }

    private let authRepository: AuthRepository
    private let tokenStore: TokenStore
    private let epTapCoordinator: EpTapCoordinator
    private let airingReminderSource: AiringReminderSource
    private let clock: any AppClock
    private let beginBackgroundTask: BeginBackgroundTask
    private let resolveRolledBackEpisodeId: ResolveRolledBackEpisodeId
    private let callbacks: Callbacks

    private var inFlightOptimisticWaiters: [InFlightOptimisticKey: [UUID: CheckedContinuation<Void, Never>]] = [:]
    private var activeOptimisticCountsBySubject: [Int: Int] = [:]
    private var latestDispatchedIntentBySubject: [Int: Int64] = [:]
    private var activeSettlements: [UUID: ActiveSettlement] = [:]

    public init(
        authRepository: AuthRepository,
        tokenStore: TokenStore,
        epTapCoordinator: EpTapCoordinator,
        airingReminderSource: AiringReminderSource,
        clock: any AppClock = SystemClock(),
        beginBackgroundTask: @escaping BeginBackgroundTask,
        resolveRolledBackEpisodeId: ResolveRolledBackEpisodeId? = nil,
        callbacks: Callbacks
    ) {
        self.authRepository = authRepository
        self.tokenStore = tokenStore
        self.epTapCoordinator = epTapCoordinator
        self.airingReminderSource = airingReminderSource
        self.clock = clock
        self.beginBackgroundTask = beginBackgroundTask
        self.resolveRolledBackEpisodeId = resolveRolledBackEpisodeId ?? { subjectId, expectedSession, todayOverride in
            try await airingReminderSource.resolveCurrentNextEpisodeId(
                subjectId: subjectId,
                expectedSession: expectedSession,
                todayOverride: todayOverride
            )
        }
        self.callbacks = callbacks
    }

    isolated deinit {
        stop()
    }

    /// 当前是否有小组件乐观写入正在直接重建快照（供协调器跳过 `watchStateStore` 触发的重复排队重建）。
    public func isOptimisticWriteActive(for subjectIds: Set<Int>) -> Bool {
        guard !subjectIds.isEmpty else { return false }
        return subjectIds.isSubset(of: Set(activeOptimisticCountsBySubject.keys))
    }

    /// 指定条目是否正由后台结案任务跟踪远端提交（避免 `observeErrors()` 重复记录失败与二次重建）。
    public func hasActiveSettlement(for subjectId: Int) -> Bool {
        activeSettlements.values.contains { $0.subjectId == subjectId }
    }

    /// 当前仍在后台等待远端结案的任务数量（供确定性测试与生命周期收敛使用）。
    public var activeSettlementCount: Int {
        activeSettlements.count
    }

    /// 取消所有后台结案任务并释放尚未结束的系统后台任务令牌。
    public func stop() {
        let settlements = Array(activeSettlements.values)
        activeSettlements.removeAll()
        for entry in settlements {
            entry.task.cancel()
            entry.token.end()
        }
        let waiterGroups = Array(inFlightOptimisticWaiters.values)
        inFlightOptimisticWaiters.removeAll()
        for group in waiterGroups {
            for continuation in group.values {
                continuation.resume()
            }
        }
        activeOptimisticCountsBySubject.removeAll()
        latestDispatchedIntentBySubject.removeAll()
    }

    /// 执行一次小组件勾选意图：仅等待本地乐观写与快照写盘即返回，远端提交由带后台断言的跟踪任务异步结案。
    public func execute(
        subjectId: Int,
        episodeId: Int,
        userId: Int,
        sourceKind: String? = nil
    ) async {
        try? await authRepository.ensureInitialized()
        let currentSession = (try? await tokenStore.session())
            ?? AccountSession(generation: 0, userId: nil, username: nil, hasToken: false)

        switch WidgetMarkWatchedPlanner.decide(
            requestedSubjectId: subjectId,
            requestedEpisodeId: episodeId,
            requestedUserId: userId,
            currentSession: currentSession
        ) {
        case .rebuildOnly:
            await callbacks.rebuildOnly(true)
            return

        case .advance(let targetSubjectId, let targetEpisodeId, let session):
            let owningAccount = WidgetSnapshotAccount.signedIn(
                userId: session.userId ?? userId,
                generation: session.generation
            )
            let dedupeKey = InFlightOptimisticKey(
                account: owningAccount,
                subjectId: targetSubjectId,
                episodeId: targetEpisodeId
            )

            // 同一会话、同一作品、同一集在乐观写盘窗口内的并发重复触控直接合并等待，不重复推进。
            if inFlightOptimisticWaiters[dedupeKey] != nil {
                let waiterId = UUID()
                await withTaskCancellationHandler {
                    await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                        if inFlightOptimisticWaiters[dedupeKey] != nil {
                            inFlightOptimisticWaiters[dedupeKey]?[waiterId] = continuation
                        } else {
                            continuation.resume()
                        }
                    }
                } onCancel: {
                    Task { @MainActor [weak self] in
                        self?.cancelOptimisticWaiter(for: dedupeKey, waiterId: waiterId)
                    }
                }
                return
            }

            inFlightOptimisticWaiters[dedupeKey] = [:]
            activeOptimisticCountsBySubject[targetSubjectId, default: 0] += 1
            defer {
                decrementOptimisticCount(for: targetSubjectId)
                let waiters = inFlightOptimisticWaiters.removeValue(forKey: dedupeKey) ?? [:]
                for waiter in waiters.values {
                    waiter.resume()
                }
            }

            let settlementId = UUID()
            let tokenBox = Mutex<WidgetBackgroundTaskToken?>(nil)
            let backgroundToken = beginBackgroundTask(Self.defaultBackgroundTaskName) { [weak self] in
                self?.handleBackgroundTaskExpiration(settlementId: settlementId)
                let captured = tokenBox.withLock { $0 }
                captured?.end()
            }
            tokenBox.withLock { $0 = backgroundToken }

            let today = BangumiSite.businessDate(atMillis: clock.nowMillis())
            let source = airingReminderSource
            let optimisticResult: ProgressOptimisticAdvanceResult
            do {
                optimisticResult = try await epTapCoordinator.advanceResolvedOptimistically(
                    origin: .widget,
                    expectedSession: session
                ) {
                    try await source.resolveWatchedActionTarget(
                        subjectId: targetSubjectId,
                        expectedEpisodeId: targetEpisodeId,
                        expectedSession: session,
                        todayOverride: today
                    )
                }
            } catch {
                backgroundToken.end()
                return
            }

            switch optimisticResult {
            case .notDispatched:
                backgroundToken.end()
                let sessionStillCurrent = (try? await tokenStore.requireCurrent(session)) != nil
                if sessionStillCurrent {
                    callbacks.clearFailure(targetSubjectId, owningAccount)
                }
                await callbacks.rebuildOnly(false)
                return

            case .failedLocally(let failure):
                backgroundToken.end()
                let sessionStillCurrent = (try? await tokenStore.requireCurrent(session)) != nil
                if sessionStillCurrent {
                    let widgetFailure = WidgetWriteFailure(
                        subjectId: targetSubjectId,
                        episodeId: targetEpisodeId,
                        kind: WidgetWriteFailureKind.from(failure),
                        recordedAtMillis: clock.nowMillis()
                    )
                    callbacks.recordFailure(widgetFailure, owningAccount)
                    await callbacks.rebuildAndReloadAfterRollback()
                } else {
                    await callbacks.rebuildOnly(false)
                }
                return

            case .dispatched(_, let intent, let waitForSettlement):
                latestDispatchedIntentBySubject[targetSubjectId] = intent
                callbacks.clearFailure(targetSubjectId, owningAccount)
                let changedKinds = await callbacks.rebuildOptimistic(sourceKind)
                let companionKinds = Self.companionWidgetKinds(for: sourceKind, changedKinds: changedKinds)

                // 直接等待底层 `EpTapCoordinator` 的真实远端结案（由 URLSession 15s/30s 超时兜底），
                // 不另设早于串联排队完成的合成超时，避免在尚未回滚前误把失败重试绑到未触碰的下一话。
                let task = Task { @MainActor [weak self] in
                    defer {
                        backgroundToken.end()
                        self?.activeSettlements.removeValue(forKey: settlementId)
                    }
                    for companionKind in companionKinds {
                        self?.callbacks.reloadCompanionKind(companionKind)
                    }
                    let outcome: ProgressSettlementOutcome
                    do {
                        outcome = try await waitForSettlement()
                    } catch {
                        outcome = .cancelled
                    }
                    guard !Task.isCancelled, let self else { return }
                    await self.finishSettlement(
                        subjectId: targetSubjectId,
                        episodeId: targetEpisodeId,
                        intent: intent,
                        session: session,
                        account: owningAccount,
                        outcome: outcome
                    )
                }
                activeSettlements[settlementId] = ActiveSettlement(
                    subjectId: targetSubjectId,
                    task: task,
                    token: backgroundToken
                )
            }
        }
    }

    /// 供测试或宿主等待当前所有后台结案任务全部结束（不阻塞正常 `execute()` 返回路径）。
    public func waitForAllSettlements() async {
        while let first = activeSettlements.values.first {
            await first.task.value
        }
    }

    // MARK: - Private

    private func finishSettlement(
        subjectId: Int,
        episodeId: Int,
        intent: Int64,
        session: AccountSession,
        account: WidgetSnapshotAccount,
        outcome: ProgressSettlementOutcome
    ) async {
        let sessionStillCurrent = (try? await tokenStore.requireCurrent(session)) != nil
        guard sessionStillCurrent else {
            await callbacks.rebuildOnly(false)
            await callbacks.onSettlementCompleted(subjectId, outcome)
            return
        }

        switch outcome {
        case .succeeded:
            if latestDispatchedIntentBySubject[subjectId] == intent {
                callbacks.clearFailure(subjectId, account)
            }
        case .superseded, .cancelled, .rollbackFailed:
            // 已有更新意图接管、提交取消或本地回滚未成功写回，不覆盖最新态也不把重试错误绑到未触碰章节。
            break
        case .failed(let failure):
            guard latestDispatchedIntentBySubject[subjectId] == intent,
                  activeOptimisticCountsBySubject[subjectId] == nil else {
                break
            }
            let today = BangumiSite.businessDate(atMillis: clock.nowMillis())
            let rolledBackEpisodeId = (try? await resolveRolledBackEpisodeId(
                subjectId,
                session,
                today
            )) ?? episodeId
            guard !Task.isCancelled else { break }
            let stillCurrent = (try? await tokenStore.requireCurrent(session)) != nil
            guard stillCurrent else {
                await callbacks.rebuildOnly(false)
                break
            }
            // 跨 `await` 回读完成后必须在 `@MainActor` 同步复验最新意图与在途乐观写状态，
            // 防止回读挂起期间用户再次点击推进下一话后，旧失败被误绑到未触碰的新一话。
            guard latestDispatchedIntentBySubject[subjectId] == intent,
                  activeOptimisticCountsBySubject[subjectId] == nil else {
                break
            }
            let widgetFailure = WidgetWriteFailure(
                subjectId: subjectId,
                episodeId: rolledBackEpisodeId,
                kind: WidgetWriteFailureKind.from(failure),
                recordedAtMillis: clock.nowMillis()
            )
            callbacks.recordFailure(widgetFailure, account)
            await callbacks.rebuildAndReloadAfterRollback()
        }
        await callbacks.onSettlementCompleted(subjectId, outcome)
    }

    private func handleBackgroundTaskExpiration(settlementId: UUID) {
        // 系统后台任务预算耗尽时立即释放系统断言防止 watchdog 终止，同时保留结案跟踪任务：
        // 不在底层写入未回滚前伪造失败态；进程恢复或回前台后底层提交真实落定时仍可按真实结果收口。
        if let entry = activeSettlements[settlementId] {
            entry.token.end()
        }
    }

    private func cancelOptimisticWaiter(for key: InFlightOptimisticKey, waiterId: UUID) {
        if let continuation = inFlightOptimisticWaiters[key]?.removeValue(forKey: waiterId) {
            continuation.resume()
        }
    }

    private func decrementOptimisticCount(for subjectId: Int) {
        guard let current = activeOptimisticCountsBySubject[subjectId] else { return }
        if current <= 1 {
            activeOptimisticCountsBySubject.removeValue(forKey: subjectId)
        } else {
            activeOptimisticCountsBySubject[subjectId] = current - 1
        }
    }

    private static func companionWidgetKinds(
        for sourceKind: String?,
        changedKinds: [String]
    ) -> [String] {
        let normalized = sourceKind?.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidates: [String]
        if normalized == WidgetShared.toWatchKind {
            candidates = [WidgetShared.continueKind]
        } else if normalized == WidgetShared.continueKind {
            candidates = [WidgetShared.toWatchKind]
        } else {
            candidates = [WidgetShared.toWatchKind, WidgetShared.continueKind]
        }
        return candidates.filter { changedKinds.contains($0) }
    }
}
