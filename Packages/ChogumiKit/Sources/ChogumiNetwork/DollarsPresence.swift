import ChogumiModel
import Foundation

protocol DollarsSocket: Sendable {
    func send(_ frame: String) async throws
    func receive() async throws -> Data
    func cancel()
}

private final class PresenceSocket: DollarsSocket {
    private let session: URLSession
    private let task: URLSessionWebSocketTask

    init(configurer: any NetworkSessionConfiguring) {
        let config = URLSessionHTTPTransport.makeSessionConfiguration(sessionConfigurers: [configurer])
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = URLSessionConfiguration.ephemeral.timeoutIntervalForResource
        session = URLSession(configuration: config, delegate: NoRedirectDelegate(), delegateQueue: nil)
        var request = URLRequest(url: URL(string: "wss://rd.ry.mk/ws")!)
        request.httpShouldHandleCookies = false
        task = session.webSocketTask(with: request)
        task.maximumMessageSize = 1024 * 1024
        task.resume()
    }

    func send(_ frame: String) async throws {
        try Task.checkCancellation()
        try await task.send(.string(frame))
    }

    func receive() async throws -> Data {
        switch try await task.receive() {
        case .string(let text): return Data(text.utf8)
        case .data(let bytes): return bytes
        @unknown default: throw Failure.badResponse
        }
    }

    func cancel() {
        task.cancel(with: .goingAway, reason: nil)
        session.invalidateAndCancel()
    }
}

/// 一条连接的订阅集合只由这个 actor 修改。迟到的查询结果不能让已屏蔽的人重新上线。
private actor PresenceMembers {
    private var watching: Set<Int> = []
    private var online: Set<Int> = []
    private let publish: @Sendable (Set<Int>) async -> Void

    init(publish: @escaping @Sendable (Set<Int>) async -> Void) {
        self.publish = publish
    }

    func subscribe(_ users: Set<Int>) async -> [String] {
        let added = users.subtracting(watching)
        let removed = watching.subtracting(users)
        watching = users
        online.formIntersection(users)
        await publish(online)
        var frames: [String] = []
        func include(_ type: String, ids: Set<Int>) {
            guard !ids.isEmpty else { return }
            let values = ids.sorted().map { "\"\($0)\"" }.joined(separator: ",")
            frames.append(#"{"type":"\#(type)","uids":[\#(values)]}"#)
        }
        include("presence_unsubscribe", ids: removed)
        include("presence_subscribe", ids: added)
        include("presence_query", ids: added)
        return frames
    }

    func receive(_ data: Data) async {
        guard let frame = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        let users: [Any]
        switch frame["type"] as? String {
        case "presence_result": users = frame["users"] as? [Any] ?? []
        case "presence_update": users = frame["user"].map { [$0] } ?? []
        default: return
        }
        let before = online
        for case let user as [String: Any] in users {
            guard let raw = user["id"], let uid = Int(String(describing: raw)), watching.contains(uid),
                  let active = (user["active"] as? Bool) ?? (user["active"] as? String).flatMap(Bool.init) else { continue }
            if active { online.insert(uid) } else { online.remove(uid) }
        }
        if before != online { await publish(online) }
    }
}

public struct DollarsPresence: Sendable {
    private let makeSocket: @Sendable () -> any DollarsSocket

    public init(configurer: any NetworkSessionConfiguring) {
        makeSocket = { PresenceSocket(configurer: configurer) }
    }

    init(makeSocket: @escaping @Sendable () -> any DollarsSocket) {
        self.makeSocket = makeSocket
    }

    /// open 只启用推送。只有本账号同意共享才发 join，撤销授权必须销毁原连接。
    public func observe<Users: AsyncSequence & Sendable>(
        viewer: Int, share: Bool, users: Users, publish: @escaping @Sendable (Set<Int>) async -> Void
    ) async throws where Users.Element == Set<Int> {
        guard viewer > 0 else { throw Failure.notLoggedIn }
        try Task.checkCancellation()
        let socket = makeSocket()
        let members = PresenceMembers(publish: publish)
        try await withTaskCancellationHandler {
            try await withThrowingTaskGroup(of: Void.self) { group in
                defer {
                    group.cancelAll()
                    socket.cancel()
                }
                try await socket.send(#"{"type":"presence","open":true}"#)
                if share {
                    try Task.checkCancellation()
                    try await socket.send(#"{"type":"join","user":{"id":"\#(viewer)"}}"#)
                }
                group.addTask {
                    for try await ids in users {
                        try Task.checkCancellation()
                        let frames = await members.subscribe(ids.filter { $0 > 0 && $0 != viewer })
                        for frame in frames { try await socket.send(frame) }
                    }
                }
                group.addTask {
                    while !Task.isCancelled {
                        let data = try await socket.receive()
                        await members.receive(data)
                    }
                }
                group.addTask {
                    while !Task.isCancelled {
                        try await Task.sleep(for: .seconds(25))
                        try await socket.send(#"{"type":"ping"}"#)
                    }
                }
                _ = try await group.next()
            }
        } onCancel: {
            socket.cancel()
        }
    }
}
