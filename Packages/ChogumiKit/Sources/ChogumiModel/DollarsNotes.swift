import Foundation

public struct DollarsNotes: Codable, Equatable, Sendable {
    public init() {}

    public var enhanced: Bool? {
        didSet { if enhanced != true { sharePresence = false } }
    }
    public var sharePresence = false
    public var draft = ""
    public var reply: Int64?
    public var masked = false
    public private(set) var mentions: [String: Int] = [:]
    private var mentionNames: [String: String]?
    public var read: String?
    public var anchor: String?
    public var blocked: Set<Int> = []
    public var saved: Set<String> = []
    public var alerts = 1
    public private(set) var outbox: [DollarsPost] = []

    private enum CodingKeys: String, CodingKey {
        case enhanced, sharePresence, draft, reply, masked, mentions, mentionNames, read, anchor, blocked, saved, alerts, outbox
    }

    private enum Legacy: String, CodingKey { case pending, seen, rejected }

    public init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        enhanced = try fields.decodeIfPresent(Bool.self, forKey: .enhanced)
        sharePresence = enhanced == true && (try? fields.decode(Bool.self, forKey: .sharePresence)) == true
        draft = try fields.decodeIfPresent(String.self, forKey: .draft) ?? ""
        reply = try fields.decodeIfPresent(Int64.self, forKey: .reply)
        masked = try fields.decodeIfPresent(Bool.self, forKey: .masked) ?? false
        mentions = try fields.decodeIfPresent([String: Int].self, forKey: .mentions) ?? [:]
        mentionNames = try fields.decodeIfPresent([String: String].self, forKey: .mentionNames)
        read = try fields.decodeIfPresent(String.self, forKey: .read)
        anchor = try fields.decodeIfPresent(String.self, forKey: .anchor)
        blocked = try fields.decodeIfPresent(Set<Int>.self, forKey: .blocked) ?? []
        saved = try fields.decodeIfPresent(Set<String>.self, forKey: .saved) ?? []
        alerts = try fields.decodeIfPresent(Int.self, forKey: .alerts) ?? 1
        if let posts = try fields.decodeIfPresent([DollarsPost].self, forKey: .outbox) {
            outbox = posts
        } else {
            let legacy = try decoder.container(keyedBy: Legacy.self)
            if let wire = try legacy.decodeIfPresent(String.self, forKey: .pending) {
                let rejected = try legacy.decodeIfPresent(Bool.self, forKey: .rejected) ?? false
                let seen = try legacy.decodeIfPresent(Set<String>.self, forKey: .seen) ?? []
                outbox = [DollarsPost(wire: wire, seen: rejected ? nil : seen)]
            }
        }
    }

    /// 原站摘要包含正文，编辑后要跟随组件编号迁移。只处理实际改写，翻页裁掉的消息仍保留收藏。
    public mutating func applyRevision(from old: DollarsMessage?, to new: DollarsMessage) {
        guard let id = new.roomID else { return }
        // 关闭页面期间原消息也可能被撤回，此时只有持久化的回复编号。
        if new.removed && reply == id { reply = nil }
        guard let old, old.roomID == id, old.uid == new.uid, !old.removed,
              old.id != new.id || new.removed else { return }
        let target = new.removed ? nil : new.id
        if saved.remove(old.id) != nil, let target { saved.insert(target) }
        if anchor == old.id { anchor = target }
        if read == old.id { read = target }
    }

    public mutating func insertMention(_ message: DollarsMessage) {
        guard message.uid > 0 else { return }
        let prefix = draft.replacingOccurrences(of: #"(?:^|(?<=\s))@[^@\s]*$"#, with: "", options: .regularExpression)
        // 已插入的标记始终绑定原账号。仅在同名冲突时为编辑器追加可辨识的 UID。
        let name = message.name
        var label = name
        while let uid = mentions[label], uid != message.uid || (mentionNames?[label] ?? label) != name {
            label += "（#\(message.uid)）"
        }
        if label != name {
            if mentionNames == nil { mentionNames = [:] }
            mentionNames?[label] = name
        }
        mentions[label] = message.uid
        draft = message.appendingMention(to: prefix, label: label)
    }

    private func encodedDraft(connected: Bool) -> String {
        guard !mentions.isEmpty else { return draft }
        let labels = mentions.keys.sorted { $0.count > $1.count }
        var remaining = draft[...]
        var result = ""
        // 只扫描原草稿，避免把昵称内的 @ 或刚生成的标签再次展开。
        while let start = remaining.firstIndex(of: "@") {
            result += remaining[..<start]
            remaining = remaining[remaining.index(after: start)...]
            guard let label = labels.first(where: { label in
                remaining.hasPrefix(label) && remaining.dropFirst(label.count).first?.isWhitespace != false
            }), let uid = mentions[label] else {
                result += "@"
                continue
            }
            let name = mentionNames?[label] ?? label
            if connected && uid > 0 && !name.contains("[") && !name.contains("]") {
                result += "[user=\(uid)]\(name)[/user]"
            } else {
                result += "@\(name)"
            }
            remaining = remaining.dropFirst(label.count)
        }
        return result + remaining
    }

    public func wire(attachment: String?, connected: Bool) -> String {
        var body = encodedDraft(connected: connected).trimmingCharacters(in: .whitespacesAndNewlines)
        if masked && !body.isEmpty { body = "[mask]\(body)[/mask]" }
        if let attachment { body += (body.isEmpty ? "" : "\n") + attachment }
        return (reply.map { "[quote=\($0)][/quote]" } ?? "") + body
    }

    /// 先持久化待发记录，写入失败不改变编辑器或队列。
    public mutating func stage(
        _ wire: String, clearDraft: Bool, persist: (Self) throws -> Void
    ) throws -> UUID {
        var next = self
        let post = DollarsPost(wire: wire)
        next.outbox.append(post)
        if clearDraft {
            next.draft = ""
            next.masked = false
            next.mentions = [:]
            next.mentionNames = nil
            next.reply = nil
        }
        try persist(next)
        self = next
        return post.id
    }

    /// 轮到这条发言时，上一条可能已有回执。先写入此时的基线，成功后才允许提交。
    public mutating func prepare(
        _ id: UUID, history: DollarsHistory, persist: (Self) throws -> Void
    ) throws -> String? {
        guard let index = outbox.firstIndex(where: { $0.id == id && $0.canRetry }) else { return nil }
        var next = self
        next.outbox[index].track(history)
        try persist(next)
        self = next
        return outbox[index].wire
    }

    public mutating func reject(_ id: UUID) {
        guard let index = outbox.firstIndex(where: { $0.id == id }) else { return }
        outbox[index].reset()
    }

    public mutating func dismiss(_ id: UUID) {
        outbox.removeAll { $0.id == id }
    }

    /// 翻页本身不产生回执。旧版记录缺少时间和组件编号，在合入旧消息前记下已有范围。
    public mutating func beforePaging(_ previous: DollarsHistory) {
        for index in outbox.indices where !outbox[index].canRetry && outbox[index].afterRoomID == nil {
            outbox[index].track(previous)
        }
    }

    /// 同文消息只能认领一次。未确认项也要记住已被认领的键，防止下次轮询重复使用。
    public mutating func reconcile(_ history: DollarsHistory) {
        guard !outbox.isEmpty else { return }
        var claimed: [String: Set<String>] = [:]
        outbox.removeAll { post in
            guard let seen = post.seen, let key = history.confirmation(
                for: post.wire, excluding: seen.union(claimed[post.wire] ?? []),
                fromSecond: post.fromSecond, afterRoomID: post.afterRoomID
            ) else { return false }
            claimed[post.wire, default: []].insert(key)
            return true
        }
        guard !claimed.isEmpty else { return }
        for index in outbox.indices {
            if let keys = claimed[outbox[index].wire] { outbox[index].seen?.formUnion(keys) }
        }
    }
}

public struct DollarsPost: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let wire: String
    // nil 表示还未提交或明确被拒。空集合也已经提交，结果不明时只能核对。
    fileprivate var seen: Set<String>?
    fileprivate var fromSecond: Int64?
    fileprivate var afterRoomID: Int64?

    fileprivate init(wire: String, seen: Set<String>? = nil) {
        id = UUID()
        self.wire = wire
        self.seen = seen
    }

    public var canRetry: Bool { seen == nil }
    public var replyTo: Int64? { DollarsMessage.splitQuote(wire).parent }
    public var preview: String { DollarsMessage.preview(of: DollarsMessage.splitQuote(wire).content) }

    fileprivate mutating func track(_ history: DollarsHistory) {
        seen = (seen ?? []).union(history.matchingKeys(wire))
        fromSecond = fromSecond ?? history.messages.last?.timestamp
        afterRoomID = afterRoomID ?? history.cursor
    }

    fileprivate mutating func reset() {
        seen = nil
        fromSecond = nil
        afterRoomID = nil
    }
}
