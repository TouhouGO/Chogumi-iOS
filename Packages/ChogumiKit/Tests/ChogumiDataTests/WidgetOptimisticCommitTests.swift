@testable import ChogumiData
import ChogumiModel
import ChogumiNetwork
import Foundation
import Synchronization
import Testing

struct WidgetOptimisticCommitTests {
    // MARK: - EpTapCoordinator.advanceResolvedOptimistically

    @Test
    func optimisticAdvanceReturnsBeforeRemotePatchAndFiresZeroGetsOnLongSeries() async throws {
        let fixture = try await OptimisticCommitFixture.make(
            subjectId: 899,
            episodeCount: 1350,
            initiallyWatchedCount: 21
        )

        let patchGate = DeterministicHTTPGate()
        fixture.transport.enqueue(.gated(gate: patchGate, result: .status(204)))

        let targetEpisodeId = fixture.episodes[21].id // Ep 22
        let result = try await fixture.epTapCoordinator.advanceResolvedOptimistically(
            origin: .widget,
            expectedSession: fixture.session
        ) {
            AdvanceTarget(
                subject: fixture.progressSubject,
                today: fixture.today,
                expectedEpisodeId: targetEpisodeId
            )
        }

        // Must return immediately while the remote PATCH is still blocked on the gate.
        guard case .dispatched(let subjectId, _, let waitForSettlement) = result else {
            Issue.record("Expected optimistic dispatch to succeed immediately")
            return
        }
        #expect(subjectId == 899)

        // Wait until the background commit actually hits the transport gate so we prove
        // advanceResolvedOptimistically returned BEFORE the remote HTTP call finished.
        await patchGate.waitUntilArrived()

        // Local SQLite already reflects Ep 22 == .done and epStatus == 22 before remote HTTP finishes.
        let localStates = try await fixture.database.episodeWatchStates(accountId: 42, subjectId: 899)
        let localMap = Dictionary(uniqueKeysWithValues: localStates.map { ($0.episodeId, $0.status) })
        #expect(localMap[targetEpisodeId] == EpisodeStatus.done.rawValue)
        let collection = try await fixture.database.userCollection(accountId: 42, subjectId: 899)
        #expect(collection?.epStatus == 22)

        // Unblock remote PATCH and verify settlement.
        await patchGate.release()
        let outcome = try await waitForSettlement()
        #expect(outcome == .succeeded)

        // Regression lock for the 14-GET storm on 1,350-episode series:
        // zero GET requests and strictly one batch PATCH carrying only [ep22].
        #expect(fixture.transport.getCount() == 0)
        #expect(fixture.transport.patchCount() == 1)
        #expect(fixture.transport.patchPayloads() == [[targetEpisodeId]])
    }

    @Test
    func rapidConsecutiveOptimisticTapsHandleSuccessPartialFailureAndSupersededRecovery() async throws {
        let fixture = try await OptimisticCommitFixture.make(
            subjectId: 910,
            episodeCount: 10,
            initiallyWatchedCount: 0
        )

        // Case A: Ep 1 -> Ep 2 tapped back-to-back while Ep 1 PATCH is still in flight; both succeed with 0 GETs.
        let gate1 = DeterministicHTTPGate()
        let gate2 = DeterministicHTTPGate()
        fixture.transport.enqueue(.gated(gate: gate1, result: .status(204)))
        fixture.transport.enqueue(.gated(gate: gate2, result: .status(204)))

        let ep1 = fixture.episodes[0].id
        let ep2 = fixture.episodes[1].id
        let r1 = try await fixture.epTapCoordinator.advanceResolvedOptimistically(
            origin: .widget,
            expectedSession: fixture.session
        ) {
            AdvanceTarget(subject: fixture.progressSubject, today: fixture.today, expectedEpisodeId: ep1)
        }
        guard case .dispatched(_, _, let wait1) = r1 else {
            Issue.record("Expected ep1 dispatched")
            return
        }
        await gate1.waitUntilArrived()

        let r2 = try await fixture.epTapCoordinator.advanceResolvedOptimistically(
            origin: .widget,
            expectedSession: fixture.session
        ) {
            AdvanceTarget(subject: fixture.progressSubject, today: fixture.today, expectedEpisodeId: ep2)
        }
        guard case .dispatched(_, _, let wait2) = r2 else {
            Issue.record("Expected ep2 dispatched")
            return
        }

        // Local SQLite already shows both Ep 1 and Ep 2 watched before either HTTP finishes.
        let optimisticStates = try await fixture.watchStatusMap()
        #expect(optimisticStates[ep1] == .done)
        #expect(optimisticStates[ep2] == .done)

        await gate1.release()
        #expect(try await wait1() == .succeeded)
        await gate2.waitUntilArrived()
        await gate2.release()
        #expect(try await wait2() == .succeeded)
        #expect(fixture.transport.getCount() == 0)
        #expect(fixture.transport.patchPayloads() == [[ep1], [ep2]])

        // Case B: Ep 3 succeeds, Ep 4 fails offline -> Ep 3 remains .done, only Ep 4 rolls back.
        let gate3 = DeterministicHTTPGate()
        let gate4 = DeterministicHTTPGate()
        fixture.transport.enqueue(.gated(gate: gate3, result: .status(204)))
        fixture.transport.enqueue(.gated(gate: gate4, result: .error(URLError(.notConnectedToInternet))))

        let ep3 = fixture.episodes[2].id
        let ep4 = fixture.episodes[3].id
        let r3 = try await fixture.epTapCoordinator.advanceResolvedOptimistically(
            origin: .widget,
            expectedSession: fixture.session
        ) {
            AdvanceTarget(subject: fixture.progressSubject, today: fixture.today, expectedEpisodeId: ep3)
        }
        guard case .dispatched(_, _, let wait3) = r3 else {
            Issue.record("Expected ep3 dispatched")
            return
        }
        await gate3.waitUntilArrived()

        let r4 = try await fixture.epTapCoordinator.advanceResolvedOptimistically(
            origin: .widget,
            expectedSession: fixture.session
        ) {
            AdvanceTarget(subject: fixture.progressSubject, today: fixture.today, expectedEpisodeId: ep4)
        }
        guard case .dispatched(_, _, let wait4) = r4 else {
            Issue.record("Expected ep4 dispatched")
            return
        }

        await gate3.release()
        #expect(try await wait3() == .succeeded)
        await gate4.waitUntilArrived()
        await gate4.release()
        #expect(try await wait4() == .failed(.offline))

        let afterCaseB = try await fixture.watchStatusMap()
        #expect(afterCaseB[ep3] == .done)
        #expect((afterCaseB[ep4] ?? EpisodeStatus.none) == EpisodeStatus.none)

        // Case C: Ep 4 fails transiently while Ep 5 is already queued, then Ep 5's PATCH sends [ep4, ep5] and succeeds.
        let gate5 = DeterministicHTTPGate()
        let gate6 = DeterministicHTTPGate()
        fixture.transport.enqueue(.gated(gate: gate5, result: .error(URLError(.notConnectedToInternet))))
        fixture.transport.enqueue(.gated(gate: gate6, result: .status(204)))

        let ep5 = fixture.episodes[4].id
        let r5 = try await fixture.epTapCoordinator.advanceResolvedOptimistically(
            origin: .widget,
            expectedSession: fixture.session
        ) {
            AdvanceTarget(subject: fixture.progressSubject, today: fixture.today, expectedEpisodeId: ep4)
        }
        guard case .dispatched(_, _, let wait5) = r5 else {
            Issue.record("Expected ep4 dispatched in case C")
            return
        }
        await gate5.waitUntilArrived()

        let r6 = try await fixture.epTapCoordinator.advanceResolvedOptimistically(
            origin: .widget,
            expectedSession: fixture.session
        ) {
            AdvanceTarget(subject: fixture.progressSubject, today: fixture.today, expectedEpisodeId: ep5)
        }
        guard case .dispatched(_, _, let wait6) = r6 else {
            Issue.record("Expected ep5 dispatched in case C")
            return
        }

        await gate5.release()
        #expect(try await wait5() == .superseded)

        await gate6.waitUntilArrived()
        await gate6.release()
        #expect(try await wait6() == .succeeded)

        let afterCaseC = try await fixture.watchStatusMap()
        #expect(afterCaseC[ep4] == .done)
        #expect(afterCaseC[ep5] == .done)
        #expect(fixture.transport.getCount() == 0)
        #expect(fixture.transport.patchPayloads().last == [ep4, ep5])

        // Case D: Both Ep 6 and Ep 7 fail offline -> Ep 6 settles .superseded, Ep 7 settles .failed(.offline)
        // and rolls back BOTH Ep 6 and Ep 7 cleanly.
        let gate7 = DeterministicHTTPGate()
        let gate8 = DeterministicHTTPGate()
        fixture.transport.enqueue(.gated(gate: gate7, result: .error(URLError(.notConnectedToInternet))))
        fixture.transport.enqueue(.gated(gate: gate8, result: .error(URLError(.notConnectedToInternet))))

        let ep6 = fixture.episodes[5].id
        let ep7 = fixture.episodes[6].id
        let r7 = try await fixture.epTapCoordinator.advanceResolvedOptimistically(
            origin: .widget,
            expectedSession: fixture.session
        ) {
            AdvanceTarget(subject: fixture.progressSubject, today: fixture.today, expectedEpisodeId: ep6)
        }
        guard case .dispatched(_, _, let wait7) = r7 else {
            Issue.record("Expected ep6 dispatched in case D")
            return
        }
        await gate7.waitUntilArrived()

        let r8 = try await fixture.epTapCoordinator.advanceResolvedOptimistically(
            origin: .widget,
            expectedSession: fixture.session
        ) {
            AdvanceTarget(subject: fixture.progressSubject, today: fixture.today, expectedEpisodeId: ep7)
        }
        guard case .dispatched(_, _, let wait8) = r8 else {
            Issue.record("Expected ep7 dispatched in case D")
            return
        }

        await gate7.release()
        #expect(try await wait7() == .superseded)
        await gate8.waitUntilArrived()
        await gate8.release()
        #expect(try await wait8() == .failed(.offline))

        let afterCaseD = try await fixture.watchStatusMap()
        #expect(afterCaseD[ep5] == .done)
        #expect((afterCaseD[ep6] ?? EpisodeStatus.none) == EpisodeStatus.none)
        #expect((afterCaseD[ep7] ?? EpisodeStatus.none) == EpisodeStatus.none)
    }

    @Test
    func optimisticAdvanceRejectsStaleEpisodeIdAndCrossSessionMismatch() async throws {
        let fixture = try await OptimisticCommitFixture.make(
            subjectId: 912,
            episodeCount: 5,
            initiallyWatchedCount: 1
        )

        // Ep 1 is already watched; requesting expectedEpisodeId == ep1 returns .notDispatched with 0 network calls.
        let staleResult = try await fixture.epTapCoordinator.advanceResolvedOptimistically(
            origin: .widget,
            expectedSession: fixture.session
        ) {
            AdvanceTarget(
                subject: fixture.progressSubject,
                today: fixture.today,
                expectedEpisodeId: fixture.episodes[0].id
            )
        }
        if case .notDispatched = staleResult {
            // Expected
        } else {
            Issue.record("Expected .notDispatched for already-watched episode")
        }
        #expect(fixture.transport.getCount() == 0)
        #expect(fixture.transport.patchCount() == 0)

        // Switching/clearing session before dispatch also returns .notDispatched.
        try await fixture.tokenStore.clear()
        let sessionChangedResult = try await fixture.epTapCoordinator.advanceResolvedOptimistically(
            origin: .widget,
            expectedSession: fixture.session
        ) {
            AdvanceTarget(
                subject: fixture.progressSubject,
                today: fixture.today,
                expectedEpisodeId: fixture.episodes[1].id
            )
        }
        if case .notDispatched = sessionChangedResult {
            // Expected
        } else {
            Issue.record("Expected .notDispatched after session clear")
        }
        #expect(fixture.transport.patchCount() == 0)
    }

    @Test
    func preCancelledSettlementWaiterThrowsImmediatelyWithoutWaitingForResolve() async throws {
        let fixture = try await OptimisticCommitFixture.make(
            subjectId: 913,
            episodeCount: 5,
            initiallyWatchedCount: 0
        )
        let patchGate = DeterministicHTTPGate()
        fixture.transport.enqueue(.gated(gate: patchGate, result: .status(204)))

        let ep1 = fixture.episodes[0].id
        let dispatched = try await fixture.epTapCoordinator.advanceResolvedOptimistically(
            origin: .widget,
            expectedSession: fixture.session
        ) {
            AdvanceTarget(subject: fixture.progressSubject, today: fixture.today, expectedEpisodeId: ep1)
        }
        guard case .dispatched(_, _, let waitForSettlement) = dispatched else {
            Issue.record("Expected dispatched optimistic advance")
            return
        }
        await patchGate.waitUntilArrived()

        // A waiter whose Task is already cancelled BEFORE calling waitForSettlement() must throw
        // CancellationError immediately without hanging on the unreleased patchGate.
        let cancelledTask = Task<Bool, Never> {
            withUnsafeCurrentTask { $0?.cancel() }
            do {
                _ = try await waitForSettlement()
                return false
            } catch {
                return true
            }
        }
        let threwImmediately = await cancelledTask.value
        #expect(threwImmediately)

        // Release gate and confirm a non-cancelled waiter still observes the real .succeeded outcome.
        await patchGate.release()
        #expect(try await waitForSettlement() == .succeeded)
    }

    @Test
    func settlementReportsRollbackFailedWhenLocalRestorationDoesNotSucceed() async throws {
        let fixture = try await OptimisticCommitFixture.make(
            subjectId: 914,
            episodeCount: 5,
            initiallyWatchedCount: 0
        )
        let patchGate = DeterministicHTTPGate()
        fixture.transport.enqueue(.gated(gate: patchGate, result: .error(URLError(.notConnectedToInternet))))

        let ep1 = fixture.episodes[0].id
        let dispatched = try await fixture.epTapCoordinator.advanceResolvedOptimistically(
            origin: .widget,
            expectedSession: fixture.session
        ) {
            AdvanceTarget(subject: fixture.progressSubject, today: fixture.today, expectedEpisodeId: ep1)
        }
        guard case .dispatched(_, _, let waitForSettlement) = dispatched else {
            Issue.record("Expected dispatched optimistic advance")
            return
        }
        await patchGate.waitUntilArrived()

        // Invalidate the session mid-flight so watchStateStore.restoreEpisodeWatchEntries returns
        // .failed(.sessionChanged) instead of .success; settlement must report .rollbackFailed
        // rather than rollback-confirmed .failed(.offline).
        try await fixture.tokenStore.clear()
        await patchGate.release()

        let outcome = try await waitForSettlement()
        #expect(outcome == .rollbackFailed(.offline))
    }

    // MARK: - WidgetMarkWatchedExecutor

    @Test
    @MainActor
    func executorReturnsOptimisticallyAcquiresBackgroundTaskAndReloadsOnlyCompanionKind() async throws {
        let fixture = try await OptimisticCommitFixture.make(
            subjectId: 920,
            episodeCount: 6,
            initiallyWatchedCount: 0
        )
        let patchGate = DeterministicHTTPGate()
        fixture.transport.enqueue(.gated(gate: patchGate, result: .status(204)))

        let spy = ExecutorSpy(optimisticChangedKinds: [WidgetShared.toWatchKind, WidgetShared.continueKind])
        let executor = fixture.makeExecutor(spy: spy)

        let ep1 = fixture.episodes[0].id
        await executor.execute(
            subjectId: 920,
            episodeId: ep1,
            userId: 42,
            sourceKind: WidgetShared.toWatchKind
        )

        // execute() already returned while remote HTTP PATCH is still gated!
        await patchGate.waitUntilArrived()
        #expect(spy.begunTaskNames == [WidgetMarkWatchedExecutor.defaultBackgroundTaskName])
        #expect(spy.endedTokenCount == 0)
        #expect(spy.optimisticRebuildSources == [WidgetShared.toWatchKind])
        #expect(spy.rollbackRebuildCount == 0)
        #expect(spy.recordedFailures.isEmpty)
        #expect(executor.activeSettlementCount == 1)

        // Local SQLite is already advanced to Ep 1 done before remote PATCH finishes.
        let localBeforePatch = try await fixture.watchStatusMap()
        #expect(localBeforePatch[ep1] == .done)

        // Unblock remote PATCH and await settlement completion.
        await patchGate.release()
        await executor.waitForAllSettlements()

        #expect(spy.endedTokenCount == 1)
        #expect(executor.activeSettlementCount == 0)
        #expect(spy.reloadedCompanionKinds == [WidgetShared.continueKind])
        #expect(spy.recordedFailures.isEmpty)
        #expect(spy.rollbackRebuildCount == 0)
        #expect(spy.settlementCompletions.count == 1)
        #expect(fixture.transport.getCount() == 0)
        #expect(fixture.transport.patchCount() == 1)
    }

    @Test
    @MainActor
    func executorRollsBackAndRecordsFailureOnOfflineAuthExpiredAndRapidOfflineTaps() async throws {
        let fixture = try await OptimisticCommitFixture.make(
            subjectId: 921,
            episodeCount: 6,
            initiallyWatchedCount: 0
        )
        let spy = ExecutorSpy(optimisticChangedKinds: [WidgetShared.toWatchKind])
        let executor = fixture.makeExecutor(spy: spy)

        let ep1 = fixture.episodes[0].id
        let ep2 = fixture.episodes[1].id

        // 1. Rapid two-tap offline rollback (ep1 -> ep2 both fail offline):
        // Failure must be recorded ONCE and bound to rolled-back ep1 (not stale ep2).
        let gate1 = DeterministicHTTPGate()
        let gate2 = DeterministicHTTPGate()
        fixture.transport.enqueue(.gated(gate: gate1, result: .error(URLError(.notConnectedToInternet))))
        fixture.transport.enqueue(.gated(gate: gate2, result: .error(URLError(.notConnectedToInternet))))

        await executor.execute(subjectId: 921, episodeId: ep1, userId: 42, sourceKind: WidgetShared.toWatchKind)
        await gate1.waitUntilArrived()
        await executor.execute(subjectId: 921, episodeId: ep2, userId: 42, sourceKind: WidgetShared.toWatchKind)

        await gate1.release()
        await gate2.waitUntilArrived()
        await gate2.release()
        await executor.waitForAllSettlements()

        #expect(spy.endedTokenCount == 2)
        #expect(spy.recordedFailures.count == 1)
        #expect(spy.recordedFailures.first?.subjectId == 921)
        #expect(spy.recordedFailures.first?.episodeId == ep1)
        #expect(spy.recordedFailures.first?.kind == .network)
        #expect(spy.rollbackRebuildCount == 1)

        let rolledBack = try await fixture.watchStatusMap()
        #expect((rolledBack[ep1] ?? EpisodeStatus.none) == EpisodeStatus.none)
        #expect((rolledBack[ep2] ?? EpisodeStatus.none) == EpisodeStatus.none)

        // 2. HTTP 401 authExpired records .authExpired and triggers rollback rebuild+reload.
        let gate401 = DeterministicHTTPGate()
        fixture.transport.enqueue(.gated(gate: gate401, result: .status(401)))
        await executor.execute(subjectId: 921, episodeId: ep1, userId: 42, sourceKind: WidgetShared.continueKind)
        await gate401.waitUntilArrived()
        await gate401.release()
        await executor.waitForAllSettlements()

        #expect(spy.recordedFailures.count == 2)
        #expect(spy.recordedFailures.last?.episodeId == ep1)
        #expect(spy.recordedFailures.last?.kind == .authExpired)
        #expect(spy.rollbackRebuildCount == 2)
        #expect(spy.endedTokenCount == 3)
    }

    @Test
    @MainActor
    func executorHandlesBackgroundTaskExpirationCrossSessionSwitchAndStopCleanly() async throws {
        let fixture = try await OptimisticCommitFixture.make(
            subjectId: 922,
            episodeCount: 6,
            initiallyWatchedCount: 0
        )
        let spy = ExecutorSpy(optimisticChangedKinds: [WidgetShared.toWatchKind])
        let executor = fixture.makeExecutor(spy: spy)
        let ep1 = fixture.episodes[0].id
        let ep2 = fixture.episodes[1].id
        let ep3 = fixture.episodes[2].id
        let ep4 = fixture.episodes[3].id

        // 1a. Background task expiration releases the system assertion immediately without fabricating
        // a bogus failure on an un-rolled-back episode, and still reconciles cleanly once HTTP succeeds.
        let expireSuccessGate = DeterministicHTTPGate()
        fixture.transport.enqueue(.gated(gate: expireSuccessGate, result: .status(204)))
        await executor.execute(subjectId: 922, episodeId: ep1, userId: 42, sourceKind: WidgetShared.toWatchKind)
        await expireSuccessGate.waitUntilArrived()
        #expect(spy.endedTokenCount == 0)

        spy.triggerLatestExpiration()
        #expect(spy.endedTokenCount == 1)
        #expect(spy.recordedFailures.isEmpty)
        #expect(executor.activeSettlementCount == 1)

        await expireSuccessGate.release()
        await executor.waitForAllSettlements()
        #expect(spy.endedTokenCount == 1)
        #expect(executor.activeSettlementCount == 0)
        #expect(spy.recordedFailures.isEmpty)
        #expect(spy.rollbackRebuildCount == 0)
        await fixture.waitUntilInactive(subjectId: 922)

        // 1b. Background task expiration followed by an actual offline rollback still records the real
        // failure on the rolled-back episode (ep2) once the underlying commit settles.
        let expireFailureGate = DeterministicHTTPGate()
        fixture.transport.enqueue(.gated(gate: expireFailureGate, result: .error(URLError(.notConnectedToInternet))))
        await executor.execute(subjectId: 922, episodeId: ep2, userId: 42, sourceKind: WidgetShared.toWatchKind)
        await expireFailureGate.waitUntilArrived()
        #expect(spy.endedTokenCount == 1)

        spy.triggerLatestExpiration()
        #expect(spy.endedTokenCount == 2)
        #expect(spy.recordedFailures.isEmpty)

        await expireFailureGate.release()
        await executor.waitForAllSettlements()
        #expect(spy.endedTokenCount == 2)
        #expect(spy.recordedFailures.count == 1)
        #expect(spy.recordedFailures.first?.episodeId == ep2)
        #expect(spy.recordedFailures.first?.kind == .network)
        #expect(spy.rollbackRebuildCount == 1)
        await fixture.waitUntilInactive(subjectId: 922)

        // 2. Cross-session logout mid-flight discards stale failure and rebuilds current session only.
        let logoutGate = DeterministicHTTPGate()
        fixture.transport.enqueue(.gated(gate: logoutGate, result: .error(URLError(.notConnectedToInternet))))
        await executor.execute(subjectId: 922, episodeId: ep2, userId: 42, sourceKind: WidgetShared.toWatchKind)
        await logoutGate.waitUntilArrived()
        try await fixture.tokenStore.clear()
        await logoutGate.release()
        await executor.waitForAllSettlements()

        #expect(spy.recordedFailures.count == 1)
        #expect(spy.rebuildOnlyCalls == [false])
        #expect(spy.endedTokenCount == 3)

        // 3. Re-sign in and verify stop() cancels active settlement immediately (even while HTTP is still gated)
        // and releases the background task token strictly once.
        let begun = try await fixture.tokenStore.beginSession(
            accessToken: "tok-new",
            refreshToken: "ref-new"
        )
        _ = try await fixture.tokenStore.completeSession(begun, userId: 42, username: "alice")
        await fixture.waitUntilInactive(subjectId: 922)
        let stopGate = DeterministicHTTPGate()
        fixture.transport.enqueue(.gated(gate: stopGate, result: .status(204)))
        await executor.execute(subjectId: 922, episodeId: ep3, userId: 42, sourceKind: WidgetShared.toWatchKind)
        #expect(executor.activeSettlementCount == 1)
        await stopGate.waitUntilArrived()

        executor.stop()
        #expect(executor.activeSettlementCount == 0)
        #expect(spy.endedTokenCount == 4)
        await stopGate.release()
        await fixture.waitUntilInactive(subjectId: 922)
        #expect(spy.endedTokenCount == 4)

        // Confirm ep4 remains untouched throughout.
        let finalMap = try await fixture.watchStatusMap()
        #expect((finalMap[ep4] ?? EpisodeStatus.none) == EpisodeStatus.none)
    }

    @Test
    @MainActor
    func executorDiscardsStaleFailureWhenNewerIntentDispatchesDuringRollbackEpisodeLookup() async throws {
        let fixture = try await OptimisticCommitFixture.make(
            subjectId: 923,
            episodeCount: 6,
            initiallyWatchedCount: 0
        )
        let spy = ExecutorSpy(optimisticChangedKinds: [WidgetShared.toWatchKind])
        let lookupGate = DeterministicHTTPGate()
        let source = fixture.airingReminderSource
        let executor = fixture.makeExecutor(
            spy: spy,
            resolveRolledBackEpisodeId: { subjectId, session, today in
                await lookupGate.arriveAndWait()
                return try await source.resolveCurrentNextEpisodeId(
                    subjectId: subjectId,
                    expectedSession: session,
                    todayOverride: today
                )
            }
        )

        let ep1 = fixture.episodes[0].id
        let ep2 = fixture.episodes[1].id

        // 1. Tap ep1 -> PATCH #1 fails offline and rolls back ep1, then settlement pauses inside lookupGate.
        let failGate = DeterministicHTTPGate()
        fixture.transport.enqueue(.gated(gate: failGate, result: .error(URLError(.notConnectedToInternet))))
        await executor.execute(subjectId: 923, episodeId: ep1, userId: 42, sourceKind: WidgetShared.toWatchKind)
        await failGate.waitUntilArrived()
        await failGate.release()
        await lookupGate.waitUntilArrived()

        // 2. While the older settlement is suspended in resolveCurrentNextEpisodeId(), a new widget tap
        // for ep1 arrives and advances SQLite optimistically (so next episode in SQLite is now ep2).
        let retryGate = DeterministicHTTPGate()
        fixture.transport.enqueue(.gated(gate: retryGate, result: .status(204)))
        await executor.execute(subjectId: 923, episodeId: ep1, userId: 42, sourceKind: WidgetShared.toWatchKind)
        await retryGate.waitUntilArrived()

        // 3. Resume the older settlement's lookup (which now reads ep2 from SQLite!).
        // Revalidating latestDispatchedIntentBySubject after the await MUST discard the stale failure
        // rather than binding it to untouched ep2.
        await lookupGate.release()
        await retryGate.release()
        await executor.waitForAllSettlements()

        #expect(spy.recordedFailures.isEmpty)
        #expect(spy.rollbackRebuildCount == 0)
        #expect(spy.endedTokenCount == 2)
        let finalMap = try await fixture.watchStatusMap()
        #expect(finalMap[ep1] == .done)
        #expect((finalMap[ep2] ?? EpisodeStatus.none) == EpisodeStatus.none)
    }
}

// MARK: - Deterministic Test Harness (Zero Task.sleep)

private struct OptimisticCommitFixture {
    let database: CacheDatabase
    let tokenStore: TokenStore
    let authRepository: AuthRepository
    let transport: ScriptedPatchTransport
    let epTapCoordinator: EpTapCoordinator
    let airingReminderSource: AiringReminderSource
    let session: AccountSession
    let today: BangumiSite.CalendarDay
    let nowMillis: Int64
    let episodes: [EpisodeBo]
    let progressSubject: ProgressSubject

    static func make(
        subjectId: Int,
        episodeCount: Int,
        initiallyWatchedCount: Int
    ) async throws -> OptimisticCommitFixture {
        let db = try CacheDatabase(location: .inMemory)
        let tokenBackend = InMemoryTokenStorageBackend(
            initial: StoredTokenSnapshot(
                generation: 5,
                accessToken: "tok",
                refreshToken: "ref",
                userId: 42,
                username: "alice"
            )
        )
        let tokenStore = TokenStore(backend: tokenBackend)
        let transport = ScriptedPatchTransport()
        let apiClient = APIClient.tokenClient(transport: transport, appVersion: "1.0")
        let holds = LocalProgressHolds()
        let webSessions = WebSessionRepository(
            tokenStore: tokenStore,
            cipher: OptimisticTestCookieCipher(),
            api: WebSessionAPI(transport: transport)
        )
        let authRepository = AuthRepository(
            authAPI: AuthAPI(
                client: apiClient,
                config: AuthConfig(clientId: "cid", clientSecret: "csec", redirectURI: "chogumi://cb")
            ),
            userAPI: UserAPI(client: apiClient),
            webLoginAPI: WebLoginAPI(
                transport: transport,
                config: AuthConfig(clientId: "cid", clientSecret: "csec", redirectURI: "chogumi://cb")
            ),
            webSessions: webSessions,
            tokenStore: tokenStore
        )
        let episodesRepo = SubjectEpisodesRepository(
            subjectAPI: SubjectAPI(client: apiClient),
            database: db,
            tokenStore: tokenStore
        )
        let collectionStore = CollectionStore(
            collectionAPI: CollectionAPI(client: apiClient),
            subjectAPI: SubjectAPI(client: apiClient),
            database: db,
            tokenStore: tokenStore,
            holds: holds,
            webSessions: webSessions
        )
        let watchStateStore = WatchStateStore(
            collectionAPI: CollectionAPI(client: apiClient),
            database: db,
            tokenStore: tokenStore,
            holds: holds
        )
        let progressOrchestrator = ProgressOrchestrator(
            episodesRepository: episodesRepo,
            watchStateStore: watchStateStore
        )
        let homeRepo = HomeRepository(
            nextAPI: NextAPI(client: apiClient),
            database: db,
            tokenStore: tokenStore,
            watchStateStore: watchStateStore,
            holds: holds
        )
        let calendarRepo = CalendarRepository(
            nextAPI: NextAPI(client: apiClient),
            database: db,
            nsfwControl: OptimisticStaticNsfwFilter(),
            tokenStore: tokenStore,
            collectionStore: collectionStore
        )
        let airingRepo = AiringTimeRepository(
            api: BangumiDataAPI(client: apiClient),
            database: db
        )
        let airingReminderSource = AiringReminderSource(
            calendarRepository: calendarRepo,
            airingTimeRepository: airingRepo,
            homeRepository: homeRepo,
            collectionStore: collectionStore,
            watchStateStore: watchStateStore,
            subjectEpisodesRepository: episodesRepo,
            nsfwControl: OptimisticStaticNsfwFilter(),
            tokenStore: tokenStore
        )
        let epTapCoordinator = EpTapCoordinator(
            progressOrchestrator: progressOrchestrator,
            collectionStore: collectionStore,
            watchStateStore: watchStateStore,
            progressHolds: holds,
            tokenStore: tokenStore
        )

        let today = BangumiSite.CalendarDay(year: 2026, month: 12, day: 2)
        let nowMillis = today.startOfDayMillis + 12 * 3_600_000
        let episodes: [EpisodeBo] = (1...episodeCount).map { index in
            EpisodeBo(
                id: subjectId * 10_000 + index,
                subjectId: subjectId,
                type: EpisodeType.normal,
                name: "EP \(index)",
                nameCn: "",
                sort: Double(index),
                ep: Double(index),
                airdate: "2026-11-01"
            )
        }

        _ = try await db.mergeSubjects([
            SubjectSnapshot(
                value: SubjectRecord(
                    id: subjectId,
                    type: SubjectType.anime.rawValue,
                    name: "Series \(subjectId)",
                    nameCn: "测试番 \(subjectId)",
                    nsfw: false,
                    eps: episodeCount,
                    updatedAtMillis: nowMillis
                )
            ),
        ])
        try await db.upsertUserCollections([
            UserCollectionRecord(
                accountId: 42,
                subjectId: subjectId,
                subjectType: SubjectType.anime.rawValue,
                type: CollectionType.doing.rawValue,
                rate: 0,
                tagsJson: "[]",
                epStatus: initiallyWatchedCount,
                volStatus: 0,
                comment: "",
                isPrivate: false,
                updatedAtMillis: nowMillis,
                detailsLoaded: true
            ),
        ])
        try await db.replaceEpisodes(subjectId: subjectId, episodes: episodes, fetchedAtMillis: nowMillis)
        if initiallyWatchedCount > 0 {
            let watchedRecords = episodes.prefix(initiallyWatchedCount).map { ep in
                EpisodeWatchStateRecord(
                    accountId: 42,
                    subjectId: subjectId,
                    episodeId: ep.id,
                    status: EpisodeStatus.done.rawValue,
                    updatedAtMillis: nowMillis - 10_000
                )
            }
            try await db.replaceEpisodeWatchStates(
                accountId: 42,
                subjectId: subjectId,
                records: watchedRecords
            )
        }

        let session = try await tokenStore.requireSession()
        let progressSubject = ProgressSubject(
            subjectId: subjectId,
            subjectType: .anime,
            episodes: episodes,
            totalEps: episodeCount,
            hasCollection: true
        )
        return OptimisticCommitFixture(
            database: db,
            tokenStore: tokenStore,
            authRepository: authRepository,
            transport: transport,
            epTapCoordinator: epTapCoordinator,
            airingReminderSource: airingReminderSource,
            session: session,
            today: today,
            nowMillis: nowMillis,
            episodes: episodes,
            progressSubject: progressSubject
        )
    }

    func watchStatusMap() async throws -> [Int: EpisodeStatus] {
        let rows = try await database.episodeWatchStates(accountId: 42, subjectId: progressSubject.subjectId)
        var map: [Int: EpisodeStatus] = [:]
        for row in rows {
            map[row.episodeId] = EpisodeStatus(rawValue: row.status) ?? EpisodeStatus.none
        }
        return map
    }

    func waitUntilInactive(subjectId: Int) async {
        for await active in epTapCoordinator.observeActive() {
            if !active.contains(subjectId) {
                return
            }
        }
    }

    @MainActor
    func makeExecutor(
        spy: ExecutorSpy,
        resolveRolledBackEpisodeId: WidgetMarkWatchedExecutor.ResolveRolledBackEpisodeId? = nil
    ) -> WidgetMarkWatchedExecutor {
        WidgetMarkWatchedExecutor(
            authRepository: authRepository,
            tokenStore: tokenStore,
            epTapCoordinator: epTapCoordinator,
            airingReminderSource: airingReminderSource,
            clock: FixedOptimisticClock(nowMillis: nowMillis),
            beginBackgroundTask: { name, onExpiration in
                spy.beginBackgroundTask(name: name, onExpiration: onExpiration)
            },
            resolveRolledBackEpisodeId: resolveRolledBackEpisodeId,
            callbacks: WidgetMarkWatchedExecutor.Callbacks(
                clearFailure: { subjectId, _ in
                    spy.clearedFailureSubjects.append(subjectId)
                },
                recordFailure: { failure, _ in
                    spy.recordedFailures.append(failure)
                },
                rebuildOptimistic: { sourceKind in
                    spy.optimisticRebuildSources.append(sourceKind)
                    return spy.optimisticChangedKinds
                },
                reloadCompanionKind: { kind in
                    spy.reloadedCompanionKinds.append(kind)
                },
                rebuildAndReloadAfterRollback: {
                    spy.rollbackRebuildCount += 1
                },
                rebuildOnly: { forceReload in
                    spy.rebuildOnlyCalls.append(forceReload)
                },
                onSettlementCompleted: { subjectId, outcome in
                    spy.settlementCompletions.append((subjectId, outcome))
                }
            )
        )
    }
}

private final class AtomicIntBox: Sendable {
    private let count = Mutex<Int>(0)
    func increment() { count.withLock { $0 += 1 } }
    var value: Int { count.withLock { $0 } }
}

@MainActor
private final class ExecutorSpy {
    let optimisticChangedKinds: [String]
    var begunTaskNames: [String] = []
    private let endedCounter = AtomicIntBox()
    var expirationHandlers: [@MainActor @Sendable () -> Void] = []
    var clearedFailureSubjects: [Int] = []
    var recordedFailures: [WidgetWriteFailure] = []
    var optimisticRebuildSources: [String?] = []
    var reloadedCompanionKinds: [String] = []
    var rollbackRebuildCount = 0
    var rebuildOnlyCalls: [Bool] = []
    var settlementCompletions: [(Int, ProgressSettlementOutcome)] = []

    init(optimisticChangedKinds: [String]) {
        self.optimisticChangedKinds = optimisticChangedKinds
    }

    var endedTokenCount: Int {
        endedCounter.value
    }

    func beginBackgroundTask(
        name: String,
        onExpiration: @escaping @MainActor @Sendable () -> Void
    ) -> WidgetBackgroundTaskToken {
        begunTaskNames.append(name)
        expirationHandlers.append(onExpiration)
        let counter = endedCounter
        return WidgetBackgroundTaskToken {
            counter.increment()
        }
    }

    func triggerLatestExpiration() {
        expirationHandlers.last?()
    }
}

private actor DeterministicHTTPGate {
    private var arrived = false
    private var released = false
    private var arrivalWaiters: [CheckedContinuation<Void, Never>] = []
    private var releaseWaiters: [CheckedContinuation<Void, Never>] = []

    func arriveAndWait() async {
        arrived = true
        let waiters = arrivalWaiters
        arrivalWaiters.removeAll()
        for waiter in waiters {
            waiter.resume()
        }
        if released { return }
        await withCheckedContinuation { continuation in
            if released {
                continuation.resume()
            } else {
                releaseWaiters.append(continuation)
            }
        }
    }

    func waitUntilArrived() async {
        if arrived { return }
        await withCheckedContinuation { continuation in
            if arrived {
                continuation.resume()
            } else {
                arrivalWaiters.append(continuation)
            }
        }
    }

    func release() {
        released = true
        let waiters = releaseWaiters
        releaseWaiters.removeAll()
        for waiter in waiters {
            waiter.resume()
        }
    }
}

private final class ScriptedPatchTransport: HTTPTransport, Sendable {
    enum StepResult: Sendable {
        case status(Int)
        case error(URLError)
    }

    struct Step: Sendable {
        let gate: DeterministicHTTPGate?
        let result: StepResult

        static func gated(gate: DeterministicHTTPGate, result: StepResult) -> Step {
            Step(gate: gate, result: result)
        }
    }

    private struct State {
        var queue: [Step] = []
        var getCount = 0
        var patchCount = 0
        var patchPayloads: [[Int]] = []
    }

    private struct PatchBody: Decodable {
        let episode_id: [Int]
    }

    private let state = Mutex<State>(State())

    func enqueue(_ step: Step) {
        state.withLock { $0.queue.append(step) }
    }

    func getCount() -> Int {
        state.withLock { $0.getCount }
    }

    func patchCount() -> Int {
        state.withLock { $0.patchCount }
    }

    func patchPayloads() -> [[Int]] {
        state.withLock { $0.patchPayloads }
    }

    func perform(_ request: URLRequest, followRedirects: Bool) async throws -> (Data, HTTPURLResponse) {
        let url = request.url ?? URL(filePath: "/")
        let method = request.httpMethod?.uppercased() ?? "GET"
        if method == "GET" {
            state.withLock { $0.getCount += 1 }
            let payload = Data("{\"data\":[],\"total\":0,\"limit\":100,\"offset\":0}".utf8)
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (payload, response)
        }

        let ids: [Int] = if let body = request.httpBody,
                            let decoded = try? JSONDecoder().decode(PatchBody.self, from: body) {
            decoded.episode_id.sorted()
        } else {
            []
        }

        let step = state.withLock { s -> Step? in
            s.patchCount += 1
            s.patchPayloads.append(ids)
            return s.queue.isEmpty ? nil : s.queue.removeFirst()
        }

        if let gate = step?.gate {
            await gate.arriveAndWait()
        }
        switch step?.result ?? .status(204) {
        case .status(let code):
            let response = HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: nil)!
            return (Data(), response)
        case .error(let err):
            throw err
        }
    }
}

private struct OptimisticTestCookieCipher: CookieCipher {
    func seal(_ plaintext: String) -> String? { plaintext }
    func open(_ sealed: String) -> String? { sealed }
}

private struct OptimisticStaticNsfwFilter: NsfwControlling {
    func showNsfw(for session: AccountSession) async -> Bool { false }
}

private struct FixedOptimisticClock: AppClock {
    let nowMillisValue: Int64

    init(nowMillis: Int64) {
        self.nowMillisValue = nowMillis
    }

    func nowMillis() -> Int64 {
        nowMillisValue
    }
}
