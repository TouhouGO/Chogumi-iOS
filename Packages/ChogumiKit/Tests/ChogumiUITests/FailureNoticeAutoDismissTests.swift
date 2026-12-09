import ChogumiModel
import ChogumiUI
import XCTest

@MainActor
final class FailureNoticeAutoDismissTests: XCTestCase {
    func testHTTP502NoticeWithoutRetryAutoDismissesAtThreeSeconds() async {
        let clock = VirtualNoticeClock()
        let center = FailureNoticeCenter(sleep: clock.makeSleepClosure())

        XCTAssertEqual(FailureNoticeCenter.defaultAutoDismissDuration, .seconds(3))

        let id = center.post(failure: .http(status: 502))
        await clock.settle()

        XCTAssertEqual(center.current?.id, id)
        XCTAssertEqual(center.current?.failure, .http(status: 502))
        XCTAssertEqual(center.current?.message, "服务器暂时出现异常，请稍后再试（HTTP 502）")
        XCTAssertNil(center.current?.retryAction)
        XCTAssertEqual(clock.recordedDurations, [.seconds(3)])

        await clock.advance(by: .milliseconds(2_999))
        XCTAssertEqual(center.current?.id, id, "HTTP 502 toast must remain visible before 3.0s elapses")

        await clock.advance(by: .milliseconds(1))
        XCTAssertNil(center.current, "HTTP 502 toast without retry must auto-dismiss at 3.0s")
        XCTAssertEqual(clock.activeSleeperCount, 0)
    }

    func testHTTP502NoticeWithRetryAutoDismissesAtThreeSecondsWithoutInvokingRetry() async {
        let clock = VirtualNoticeClock()
        let center = FailureNoticeCenter(sleep: clock.makeSleepClosure())
        var retryInvocations = 0

        let id = center.post(failure: .http(status: 502)) {
            retryInvocations += 1
        }
        await clock.settle()

        XCTAssertEqual(center.current?.id, id)
        XCTAssertNotNil(center.current?.retryAction)
        XCTAssertEqual(clock.recordedDurations, [.seconds(3)])

        await clock.advance(by: .seconds(2))
        XCTAssertEqual(center.current?.id, id)
        XCTAssertEqual(retryInvocations, 0)

        await clock.advance(by: .seconds(1))
        XCTAssertNil(center.current, "Retryable HTTP 502 toast must also auto-dismiss at 3.0s")
        XCTAssertEqual(retryInvocations, 0, "Auto-dismiss must never invoke retryAction")
    }

    func testDirectReplacementAtTwoSecondsGivesReplacementFullThreeSecondWindow() async {
        let clock = VirtualNoticeClock()
        // Simulate worst-case uncooperative sleep that ignores task cancellation to prove
        // per-notice ID + generation token isolation prevents Notice A's timer from dismissing Notice B.
        clock.ignoresCancellation = true
        let center = FailureNoticeCenter(sleep: clock.makeSleepClosure())

        // t = 0.0s: Notice A (.http(status: 502)) posted.
        let idA = center.post(failure: .http(status: 502))
        await clock.settle()
        XCTAssertEqual(center.current?.id, idA)

        // t = 2.0s: Notice B (.offline) replaces Notice A (e.g. viewer page switch or dismiss + post).
        await clock.advance(by: .seconds(2))
        center.dismiss(id: idA)
        let idB = center.post(failure: .offline) { }
        await clock.settle()
        XCTAssertEqual(center.current?.id, idB)

        // t = 3.0s: Notice A's original deadline fires — MUST NOT dismiss Notice B!
        await clock.advance(by: .seconds(1))
        XCTAssertEqual(
            center.current?.id,
            idB,
            "Notice A's stale 3.0s timer must never dismiss replacement Notice B at t = 3.0s"
        )

        // t = 4.999s (2.999s into Notice B's window): still visible.
        await clock.advance(by: .milliseconds(1_999))
        XCTAssertEqual(center.current?.id, idB)

        // t = 5.0s (full 3.0s into Notice B's window): Notice B auto-dismisses.
        await clock.advance(by: .milliseconds(1))
        XCTAssertNil(center.current, "Replacement Notice B must auto-dismiss after its own full 3.0s window")
    }

    func testDeduplicatedRepostAtTwoSecondsResetsThreeSecondTimerGeneration() async {
        let clock = VirtualNoticeClock()
        clock.ignoresCancellation = true
        let center = FailureNoticeCenter(sleep: clock.makeSleepClosure())

        // t = 0.0s: Initial HTTP 502 notice.
        let id1 = center.post(failure: .http(status: 502))
        await clock.settle()

        // t = 2.0s: Same HTTP 502 failure reposted (keeps same notice ID, resets timer generation).
        await clock.advance(by: .seconds(2))
        var updatedRetryCount = 0
        let id2 = center.post(failure: .http(status: 502)) {
            updatedRetryCount += 1
        }
        await clock.settle()
        XCTAssertEqual(id1, id2)

        // t = 3.0s: First generation's 3.0s wakeup arrives — must be ignored despite matching ID!
        await clock.advance(by: .seconds(1))
        XCTAssertEqual(
            center.current?.id,
            id1,
            "Reposted duplicate notice at t = 2.0s must not be dismissed by generation-1 wakeup at t = 3.0s"
        )

        // t = 4.999s: Still visible.
        await clock.advance(by: .milliseconds(1_999))
        XCTAssertEqual(center.current?.id, id1)

        // t = 5.0s: Generation-2 timer expires after full 3.0s from repost.
        await clock.advance(by: .milliseconds(1))
        XCTAssertNil(center.current)
        XCTAssertEqual(updatedRetryCount, 0)
    }

    func testQueuedNoticesAutoAdvanceAndEachReceivesFreshThreeSecondWindow() async {
        let clock = VirtualNoticeClock()
        let center = FailureNoticeCenter(sleep: clock.makeSleepClosure())

        // t = 0.0s: Notice A shows; Notice B (.timeout) and Notice C (.interrupted) queue behind it.
        let idA = center.post(failure: .http(status: 502))
        await clock.settle()

        await clock.advance(by: .seconds(1))
        let idB = center.post(failure: .timeout)
        let idC = center.post(failure: .interrupted)
        XCTAssertEqual(center.current?.id, idA)
        XCTAssertEqual(center.queued.map(\.id), [idB, idC])

        // t = 3.0s: Notice A auto-dismisses -> Notice B promoted with fresh 3.0s window (until t = 6.0s).
        await clock.advance(by: .seconds(2))
        XCTAssertEqual(center.current?.id, idB)
        XCTAssertEqual(center.queued.map(\.id), [idC])

        // t = 5.999s: Notice B still visible.
        await clock.advance(by: .milliseconds(2_999))
        XCTAssertEqual(center.current?.id, idB)

        // t = 6.0s: Notice B auto-dismisses -> Notice C promoted with fresh 3.0s window (until t = 9.0s).
        await clock.advance(by: .milliseconds(1))
        XCTAssertEqual(center.current?.id, idC)
        XCTAssertTrue(center.queued.isEmpty)

        // t = 9.0s: Notice C auto-dismisses -> queue completely drained.
        await clock.advance(by: .seconds(3))
        XCTAssertNil(center.current)
        XCTAssertEqual(clock.activeSleeperCount, 0)
    }

    func testManualCloseAndRetryTapCancelPendingTimerCleanly() async {
        let clock = VirtualNoticeClock()
        let center = FailureNoticeCenter(sleep: clock.makeSleepClosure())

        // 1. Manual close at t = 1.2s cancels pending sleeper immediately.
        let id1 = center.post(failure: .http(status: 502))
        await clock.settle()
        XCTAssertEqual(clock.activeSleeperCount, 1)

        await clock.advance(by: .milliseconds(1_200))
        center.dismiss(id: id1)
        await clock.settle()
        XCTAssertNil(center.current)
        XCTAssertEqual(clock.activeSleeperCount, 0)
        XCTAssertEqual(clock.cancelledCount, 1)

        // 2. Retry tap (mirrors FailureNoticeHost: dismiss then invoke retryAction) cancels timer cleanly,
        // and if retry fails again at t = 2.0s with HTTP 502, the new notice gets a full 3.0s window.
        var retryTappedCount = 0
        let id2 = center.post(failure: .http(status: 502)) {
            retryTappedCount += 1
        }
        await clock.settle()
        XCTAssertEqual(clock.activeSleeperCount, 1)

        await clock.advance(by: .milliseconds(800))
        let retryAction = center.current?.retryAction
        center.dismiss(id: id2)
        retryAction?()
        await clock.settle()

        XCTAssertEqual(retryTappedCount, 1)
        XCTAssertNil(center.current)
        XCTAssertEqual(clock.activeSleeperCount, 0)
        XCTAssertEqual(clock.cancelledCount, 2)

        // New HTTP 502 arrives right after retry fails; cancelled timer from id2 never interferes.
        let id3 = center.post(failure: .http(status: 502))
        await clock.settle()
        await clock.advance(by: .milliseconds(2_999))
        XCTAssertEqual(center.current?.id, id3)
        await clock.advance(by: .milliseconds(1))
        XCTAssertNil(center.current)

        // 3. clearAll() also cancels active timer immediately.
        _ = center.post(failure: .offline)
        _ = center.post(failure: .http(status: 502))
        await clock.settle()
        XCTAssertEqual(clock.activeSleeperCount, 1)
        center.clearAll()
        await clock.settle()
        XCTAssertNil(center.current)
        XCTAssertTrue(center.queued.isEmpty)
        XCTAssertEqual(clock.activeSleeperCount, 0)
    }

    func testCenterDeallocatesWithoutRetainCycleWhileTimerIsSuspended() async {
        let clock = VirtualNoticeClock()
        var center: FailureNoticeCenter? = FailureNoticeCenter(sleep: clock.makeSleepClosure())
        weak let weakCenter = center

        _ = center?.post(failure: .http(status: 502))
        await clock.settle()
        XCTAssertEqual(clock.activeSleeperCount, 1)

        center = nil
        await clock.settle()
        XCTAssertNil(weakCenter, "FailureNoticeCenter must not retain self inside sleeping auto-dismiss Task")
        XCTAssertEqual(clock.activeSleeperCount, 0)
    }
}

// MARK: - Deterministic Virtual Clock (Zero Wall-Clock Task.sleep)

@MainActor
private final class VirtualNoticeClock {
    private struct Sleeper {
        let id: UUID
        let sequence: UInt64
        let deadline: Duration
        let continuation: CheckedContinuation<Void, any Error>
    }

    var ignoresCancellation = false
    private(set) var now: Duration = .zero
    private(set) var recordedDurations: [Duration] = []
    private(set) var cancelledCount = 0

    private var nextSequence: UInt64 = 0
    private var sleepers: [UUID: Sleeper] = [:]

    var activeSleeperCount: Int {
        sleepers.count
    }

    func makeSleepClosure() -> @Sendable (Duration) async throws -> Void {
        { [weak self] duration in
            guard let self else { return }
            try await self.sleep(for: duration)
        }
    }

    func sleep(for duration: Duration) async throws {
        recordedDurations.append(duration)
        let id = UUID()
        nextSequence &+= 1
        let sequence = nextSequence
        let deadline = now + duration

        try await withTaskCancellationHandler {
            if Task.isCancelled && !ignoresCancellation {
                cancelledCount += 1
                throw CancellationError()
            }
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                if Task.isCancelled && !ignoresCancellation {
                    cancelledCount += 1
                    continuation.resume(throwing: CancellationError())
                    return
                }
                sleepers[id] = Sleeper(
                    id: id,
                    sequence: sequence,
                    deadline: deadline,
                    continuation: continuation
                )
            }
        } onCancel: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, !self.ignoresCancellation else { return }
                if let removed = self.sleepers.removeValue(forKey: id) {
                    self.cancelledCount += 1
                    removed.continuation.resume(throwing: CancellationError())
                }
            }
        }
    }

    func settle() async {
        for _ in 0..<6 {
            await Task.yield()
        }
    }

    func advance(by step: Duration) async {
        await settle()
        let target = now + step

        while let nextDeadline = sleepers.values
            .filter({ $0.deadline <= target })
            .map(\.deadline)
            .min()
        {
            now = nextDeadline
            let due = sleepers.values
                .filter { $0.deadline <= nextDeadline }
                .sorted { $0.sequence < $1.sequence }
            for item in due {
                sleepers.removeValue(forKey: item.id)
            }
            for item in due {
                item.continuation.resume(returning: ())
            }
            await settle()
        }

        now = target
        await settle()
    }
}
