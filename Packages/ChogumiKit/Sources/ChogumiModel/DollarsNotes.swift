import Foundation

public struct DollarsNotes: Codable, Equatable, Sendable {
    public init() {}

    public var enhanced: Bool?
    public var draft = ""
    public var reply: Int64?
    public var masked = false
    public var mentions: [String: Int] = [:]
    public var read: String?
    public var anchor: String?
    public var blocked: Set<Int> = []
    public var saved: Set<String> = []
    public var alerts = 1
    public var pending: String?
    public var seen: Set<String> = []
    public var rejected = false

    public mutating func clearReceipt() {
        pending = nil
        seen = []
        rejected = false
    }

    public func wire(attachment: String?, connected: Bool) -> String {
        var body = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if connected {
            body.append(" ")
            for (name, uid) in mentions.sorted(by: { $0.key.count > $1.key.count })
            where uid > 0 && !name.contains("[") && !name.contains("]") {
                body = body.replacingOccurrences(of: "@\(name) ", with: "[user=\(uid)]\(name)[/user] ")
            }
            body = body.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if masked && !body.isEmpty { body = "[mask]\(body)[/mask]" }
        if let attachment { body += (body.isEmpty ? "" : "\n") + attachment }
        return (reply.map { "[quote=\($0)][/quote]" } ?? "") + body
    }

    /// 先持久化待核对的原始发言，写入失败不改变编辑器或待发状态。
    public mutating func stage(
        _ wire: String, seen: Set<String>, clearDraft: Bool,
        persist: (Self) throws -> Void
    ) throws {
        var next = self
        next.pending = wire
        next.seen = seen
        next.rejected = false
        if clearDraft {
            next.draft = ""
            next.masked = false
            next.mentions = [:]
            next.reply = nil
        }
        try persist(next)
        self = next
    }
}
