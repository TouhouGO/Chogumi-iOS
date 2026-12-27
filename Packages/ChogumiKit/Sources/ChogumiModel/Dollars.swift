import Foundation
import CryptoKit

/// 原站可能复用编号。组件的记录号单独参与定向回复和回应。
public struct DollarsMessage: Identifiable, Equatable, Sendable {
    public fileprivate(set) var id: String
    fileprivate let digest: String
    public let wireID: String
    public let uid: Int
    public let timestamp: Int64
    public let body: String
    public let nickname: String
    public let avatar: String?
    public let mine: Bool
    public let roomID: Int64?
    public let replyTo: Int64?
    public let reactions: [Int: DollarsReaction]
    public let removed: Bool
    public let edited: Bool
    public let content: String
    public var name: String { userDisplayNameOf(username: "", nickname: nickname, uid: uid) }
    public var userKey: String { userKeyOrNull(username: nil, uid: uid) ?? "" }
    public var masked: Bool { content.localizedCaseInsensitiveContains("[mask]") }
    public var media: Bool { content.range(of: Self.attachment, options: [.regularExpression, .caseInsensitive]) != nil }
    public var preview: String { removed ? "消息已移除" : Self.preview(of: content) }

    static func splitQuote(_ body: String) -> (parent: Int64?, content: String) {
        let quote = body.prefixMatch(of: /\s*\[quote=([0-9]+)\]\[\/quote\]/.ignoresCase())
        let text = body[(quote?.range.upperBound ?? body.startIndex)...].trimmingCharacters(in: .whitespacesAndNewlines)
        return (quote.flatMap { Int64($0.1) }, text)
    }

    static func preview(of content: String) -> String {
        if content.localizedCaseInsensitiveContains("[mask]") { return "[剧透内容已隐藏]" }
        let summary = content.replacingOccurrences(of: #"\[quote=[0-9]+\]\[/quote\]"#, with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: attachment, with: "[媒体]", options: [.regularExpression, .caseInsensitive])
        return String(summary.replacingOccurrences(of: #"\[user=[^\]]+\]([\s\S]*?)\[/user\]"#, with: "@$1", options: [.regularExpression, .caseInsensitive]).prefix(160))
    }

    public var audioURL: URL? {
        guard !masked, let value = content.firstMatch(of: /\[audio\](https:\/\/[^\s\[\]]+)\[\/audio\]/.ignoresCase()) else { return nil }
        return URL(string: String(value.1))
    }
    public var displayBody: String {
        guard audioURL != nil, let match = content.firstMatch(of: /\[audio\](https:\/\/[^\s\[\]]+)\[\/audio\]/.ignoresCase()) else { return content }
        return content.replacingCharacters(in: match.range, with: "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    public var subject: Int? {
        guard !masked, let link = content.firstMatch(of: /(?:https?:\/\/(?:bgm\.tv|bangumi\.tv|chii\.in)\/subject\/|\[subject(?:=|\]))([0-9]+)/) else { return nil }
        return Int(link.1)
    }
    private static let attachment = #"\[(img|photo|audio|video|emoji|sticker)(?:=[^\]]+)?\][\s\S]*?\[/\1\]"#

    public init(id: String, uid: Int, nickname: String, avatar: String?, timestamp: Int64, body: String, mine: Bool,
                roomID: Int64? = nil, parent: Int64? = nil, reactions: [Int: DollarsReaction] = [:],
                removed: Bool = false, edited: Bool = false) {
        // 原站和未修改的组件副本共用摘要。编辑后的正文可能碰巧与同秒的另一条消息相同。
        let version = edited && !removed ? roomID.map { "edited:\($0):" } ?? "" : ""
        let key = "\(version)\(timestamp):\(uid):\(id.utf8.count):\(id):\(body)"
        digest = Data(SHA256.hash(data: Data(key.utf8))).base64EncodedString()
        self.id = digest
        wireID = id
        self.uid = uid
        self.timestamp = timestamp
        self.nickname = nickname
        self.avatar = avatar
        self.mine = mine
        self.body = body
        self.roomID = roomID
        self.reactions = reactions
        self.removed = removed
        self.edited = edited && !removed
        let quote = Self.splitQuote(body)
        replyTo = parent ?? quote.parent
        content = quote.content
    }

    public func appendingMention(to text: String, label: String? = nil) -> String {
        text + (text.last?.isWhitespace == false ? " " : "") + "@\(label ?? name) "
    }

    public func mentions(_ viewer: Int) -> Bool {
        viewer > 0 && content.localizedCaseInsensitiveContains("[user=\(viewer)]")
    }

    public func canManage(viewer: Int) -> Bool {
        viewer > 0 && mine && uid == viewer && !removed && (roomID ?? 0) > 0
    }

    /// 只改引用后的正文。nil 表示明确撤回，空白或没有修改的输入都不能提交。
    public func revision(_ replacement: String?, viewer: Int) -> Self? {
        guard canManage(viewer: viewer) else { return nil }
        var wire = ""
        if let replacement {
            let text = replacement.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, text != content else { return nil }
            wire = (Self.splitQuote(body).parent.map { "[quote=\($0)][/quote]" } ?? "") + text
        }
        return Self(id: wireID, uid: uid, nickname: nickname, avatar: avatar, timestamp: timestamp,
                    body: wire, mine: mine, roomID: roomID, parent: replyTo,
                    reactions: replacement == nil ? [:] : reactions, removed: replacement == nil, edited: replacement != nil)
    }
}

public struct DollarsHistory: Equatable, Sendable {
    public static let maximumLoaded = 2_000
    public private(set) var messages: [DollarsMessage] = []
    public var connected = false
    public var oldestReached = false
    private var originalKeys: [Int64: String] = [:]

    private struct Origin: Hashable {
        let id: String
        let uid: Int
        let timestamp: Int64

        init(_ row: DollarsMessage) {
            id = row.wireID
            uid = row.uid
            timestamp = row.timestamp
        }
    }
    public var since: Int64 { max(0, (messages.last?.timestamp ?? 0) - 1) }
    public var cursor: Int64? { messages.compactMap(\.roomID).max() }

    public init() {}

    public static func resume(in rows: [DollarsMessage], anchor: String?, read: String?) -> String? {
        if let anchor, rows.contains(where: { $0.id == anchor }) { return anchor }
        guard let index = rows.firstIndex(where: { $0.id == read }), index + 1 < rows.count else { return nil }
        return rows[index + 1].id
    }

    public func resolve(_ id: Int64) -> DollarsMessage? {
        messages.first { $0.roomID == id && !$0.removed }
    }

    public func merging(_ batch: [DollarsMessage], older: Bool = false) -> Self {
        guard !batch.isEmpty else { return self }
        var next = self
        var siteCopies = [String: Int]()
        var records = [Int64: Int]()
        var occupied = Set<String>()
        for (index, row) in messages.enumerated() {
            if let room = row.roomID {
                records[room] = index
                occupied.insert(row.id)
            } else {
                siteCopies[row.digest] = index
            }
        }
        for var row in batch {
            guard let room = row.roomID else {
                if siteCopies[row.digest] == nil {
                    siteCopies[row.digest] = next.messages.count
                    next.messages.append(row)
                }
                continue
            }
            // 只允许未映射的原站副本按摘要升级。不同组件编号即使同秒同文也各自保留。
            let match = records[room] ?? (row.removed || row.edited ? nil : siteCopies.removeValue(forKey: row.digest))
            if let match {
                let old = next.messages[match]
                if old.roomID != nil { occupied.remove(old.id) }
                if old.digest == row.digest { row.id = old.id }
                if !old.removed, !old.edited, row.removed || row.digest != old.digest,
                   next.originalKeys[room] == nil { next.originalKeys[room] = old.digest }
            }
            // 首次映射沿用原站阅读锚点，发生冲突才追加组件编号。重放时沿用已分配的键。
            if occupied.contains(row.id) { row.id = "\(row.digest):\(room)" }
            occupied.insert(row.id)
            records[room] = match ?? next.messages.count
            if !row.removed, next.originalKeys[room] == row.digest { next.originalKeys[room] = nil }
            if let match { next.messages[match] = row } else { next.messages.append(row) }
        }
        // 编辑和撤回只遮住原站副本，保留同秒内有独立组件编号的其他消息。
        var hidden = Set(next.originalKeys.values)
        for row in next.messages where row.roomID != nil && !row.edited && !row.removed {
            hidden.insert(row.digest)
        }
        let unmapped = Set(next.messages.compactMap { row -> Origin? in
            guard row.removed || row.edited, let room = row.roomID, next.originalKeys[room] == nil else { return nil }
            return Origin(row)
        })
        next.messages.removeAll {
            $0.roomID == nil && (hidden.contains($0.digest) || unmapped.contains(Origin($0)))
        }
        next.messages.sort { $0.timestamp < $1.timestamp }
        let limit = max(500, messages.count)
        if !older && next.messages.count > limit {
            next.messages = Array(next.messages.suffix(limit))
            next.oldestReached = false
        }
        if !next.originalKeys.isEmpty {
            let kept = Set(next.messages.compactMap(\.roomID))
            next.originalKeys = next.originalKeys.filter { kept.contains($0.key) }
        }
        return next
    }

    func matchingKeys(_ wire: String) -> Set<String> {
        Set(messages.lazy.filter { $0.matchesPost(wire) }.map(\.id))
    }

    /// 只认提交之后的本人新消息。原站会在同一秒复用编号，需同时排除已知消息键。
    func confirmation(for wire: String, excluding seen: Set<String>, fromSecond: Int64?, afterRoomID: Int64?) -> String? {
        messages.first { row in
            if let fromSecond, row.timestamp < fromSecond { return false }
            if let afterRoomID, let id = row.roomID, id <= afterRoomID { return false }
            return !seen.contains(row.id) && row.matchesPost(wire)
        }?.id
    }

}

private extension DollarsMessage {
    func matchesPost(_ wire: String) -> Bool {
        mine && !removed && body.trimmingCharacters(in: .whitespacesAndNewlines) == wire
    }
}
