@testable import ChogumiNetwork
import Synchronization
import XCTest

private final class FixtureSocket: DollarsSocket {
    let sent = Mutex<[String]>([])
    let closed = Mutex(false)
    let read = AsyncStream<Data>.makeStream()
    let onSend: @Sendable (String) -> Void

    init(onSend: @escaping @Sendable (String) -> Void) { self.onSend = onSend }
    func send(_ frame: String) async throws {
        sent.withLock { $0.append(frame) }
        onSend(frame)
    }

    func receive() async throws -> Data {
        for await frame in read.stream { return frame }
        throw CancellationError()
    }

    func cancel() {
        closed.withLock { $0 = true }
        read.continuation.finish()
    }
}

final class DollarsPresenceTests: XCTestCase {
    func testAnonymousQueryHandlesUpdatesMembershipAndCancellation() async throws {
        let queried = expectation(description: "第一次查询")
        let removed = expectation(description: "退订已屏蔽用户")
        let socket = FixtureSocket { frame in
            if frame.contains("presence_query") { queried.fulfill() }
            if frame.contains("presence_unsubscribe") { removed.fulfill() }
        }
        let users = AsyncStream<Set<Int>>.makeStream()
        let presence = DollarsPresence { socket }
        let first = expectation(description: "有用户上线")
        let changed = expectation(description: "单人更新")
        let log = Mutex<[Set<Int>]>([])
        let task = Task {
            try await presence.observe(viewer: 42, share: false, users: users.stream) { online in
                log.withLock { $0.append(online) }
                if online == [7] { first.fulfill() }
                if online == [7, 9] { changed.fulfill() }
            }
        }
        defer { task.cancel() }
        users.continuation.yield([0, 7, 9, 42])
        await fulfillment(of: [queried], timeout: 3)
        socket.read.continuation.yield(Data(#"{"type":"presence_result","users":[{"id":42,"active":true},{"id":"7","active":true},{"id":"9","active":false},null]}"#.utf8))
        await fulfillment(of: [first], timeout: 3)
        socket.read.continuation.yield(Data(#"{"type":"presence_update","user":{"id":"9","active":"true"}}"#.utf8))
        await fulfillment(of: [changed], timeout: 3)
        users.continuation.yield([9])
        await fulfillment(of: [removed], timeout: 3)
        socket.read.continuation.yield(Data(#"{"type":"presence_update","user":{"id":"7","active":true}}"#.utf8))
        task.cancel()
        _ = await task.result
        XCTAssertEqual(log.withLock { $0.last }, [9])
        XCTAssertTrue(socket.closed.withLock { $0 })
        XCTAssertEqual(socket.sent.withLock { $0 }, [
            #"{"type":"presence","open":true}"#,
            #"{"type":"presence_subscribe","uids":["7","9"]}"#,
            #"{"type":"presence_query","uids":["7","9"]}"#,
            #"{"type":"presence_unsubscribe","uids":["7"]}"#
        ])
    }

    func testSharingHasExactlyOneJoinAndCancelsTheSocketEvenWithNoMessages() async {
        let joined = expectation(description: "共享时才上传本人编号")
        let socket = FixtureSocket { frame in
            if frame.contains("join") { joined.fulfill() }
        }
        let presence = DollarsPresence { socket }
        let users = AsyncStream<Set<Int>>.makeStream()
        let task = Task {
            try await presence.observe(viewer: 42, share: true, users: users.stream) { _ in }
        }
        await fulfillment(of: [joined], timeout: 3)
        task.cancel()
        _ = await task.result
        XCTAssertTrue(socket.closed.withLock { $0 })
        XCTAssertEqual(socket.sent.withLock { $0 }, [
            #"{"type":"presence","open":true}"#, #"{"type":"join","user":{"id":"42"}}"#
        ])
    }
}
