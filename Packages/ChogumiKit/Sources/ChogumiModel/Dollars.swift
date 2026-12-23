import Foundation

/// 站点偶有复用消息编号，身份还需要包括发言者、时间和正文。
public struct DollarsMessage: Identifiable, Equatable, Sendable {
    public struct ID: Hashable, Sendable {
        let wireID: String
        let uid: Int
        let timestamp: Int64
        let body: String
    }

    public let id: ID
    public let nickname: String
    public let avatar: String?
    public let mine: Bool
    public var uid: Int { id.uid }
    /// 只为普通用户提供资料入口。UID 为 0 的站点消息没有可访问的主页。
    public var userKey: String { userKeyOrNull(username: nil, uid: uid) ?? "" }

    public func appendingMention(to text: String) -> String {
        let separator = text.last?.isWhitespace == false ? " " : ""
        return text + separator + "@\(name) "
    }

    public var timestamp: Int64 { id.timestamp }
    public var body: String { id.body }
    public var name: String { userDisplayNameOf(username: "", nickname: nickname, uid: uid) }

    public init(id: String, uid: Int, nickname: String, avatar: String?, timestamp: Int64, body: String, mine: Bool) {
        self.id = ID(wireID: id, uid: uid, timestamp: timestamp, body: body)
        self.nickname = nickname
        self.avatar = avatar
        self.mine = mine
    }
}

/// 仅保留本次打开的最近消息。since_id 是排他的秒级时间戳，需回看一秒。
public struct DollarsHistory: Equatable, Sendable {
    public private(set) var messages: [DollarsMessage] = []
    public var since: Int64 { max(0, (messages.last?.timestamp ?? 0) - 1) }

    public init() {}

    public func merging(_ batch: [DollarsMessage]) -> Self {
        guard !batch.isEmpty, !messages.suffix(batch.count).elementsEqual(batch) else { return self }
        var known = Set(messages.map(\.id))
        let fresh = batch.filter { known.insert($0.id).inserted }
        guard !fresh.isEmpty else { return self }
        var next = Self()
        next.messages = Array((messages + fresh).sorted { $0.timestamp < $1.timestamp }.suffix(500))
        return next
    }

    public func confirms(previous: Self, text: String) -> Bool {
        let known = Set(previous.messages.map(\.id))
        return messages.contains { $0.mine && $0.body.trimmingCharacters(in: .whitespacesAndNewlines) == text && !known.contains($0.id) }
    }
}
