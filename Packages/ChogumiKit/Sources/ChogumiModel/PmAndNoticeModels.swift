import Foundation

// MARK: - 站内短信

/// 无时区日历日期（短信会话列表页仅给日期 `YYYY-M-D`）。
public struct CalendarDate: Comparable, Sendable, Equatable, Hashable {
    public let year: Int
    public let month: Int
    public let day: Int

    public init?(year: Int, month: Int, day: Int) {
        guard (1...9999).contains(year), (1...12).contains(month), (1...31).contains(day) else {
            return nil
        }
        var comps = DateComponents()
        comps.calendar = Calendar(identifier: .gregorian)
        comps.year = year
        comps.month = month
        comps.day = day
        guard comps.isValidDate else { return nil }
        self.year = year
        self.month = month
        self.day = day
    }

    /// 解析 `YYYY-M-D`（允许单位月/日）。
    public static func parse(_ raw: String) -> CalendarDate? {
        let parts = raw.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "-")
        guard parts.count == 3,
              let y = Int(parts[0]),
              let m = Int(parts[1]),
              let d = Int(parts[2]) else {
            return nil
        }
        return CalendarDate(year: y, month: m, day: d)
    }

    public static func < (lhs: CalendarDate, rhs: CalendarDate) -> Bool {
        if lhs.year != rhs.year { return lhs.year < rhs.year }
        if lhs.month != rhs.month { return lhs.month < rhs.month }
        return lhs.day < rhs.day
    }
}

/// 短信会话列表行。
public struct PmConversationSummary: Identifiable, Sendable, Equatable, Hashable {
    public let id: Int
    public let peer: UserBo
    public let date: CalendarDate?
    public let preview: String
    public let unread: Int

    public init(
        id: Int,
        peer: UserBo,
        date: CalendarDate? = nil,
        preview: String = "",
        unread: Int = 0
    ) {
        self.id = id
        self.peer = peer
        self.date = date
        self.preview = preview
        self.unread = unread
    }
}

/// 会话内的单条主题线。
public struct PmThread: Identifiable, Sendable, Equatable, Hashable {
    public let id: Int
    public let title: String

    public init(id: Int, title: String) {
        self.id = id
        self.title = title
    }
}

/// 会话内的单封短信（正文已还原为 BBCode）。
public struct PmMessage: Identifiable, Sendable, Equatable, Hashable {
    public let id: Int
    public let threadId: Int
    public let mine: Bool
    public let body: String
    public let sentAtMillis: Int64

    public init(id: Int, threadId: Int, mine: Bool, body: String, sentAtMillis: Int64) {
        self.id = id
        self.threadId = threadId
        self.mine = mine
        self.body = body
        self.sentAtMillis = sentAtMillis
    }
}

/// 用户主页、提及与发信标识：优先非空白 `username`，否则正数 `uid`；两者皆无（如无主页链接的系统会话对端）时返回 `nil`。
public func userKeyOrNull(username: String?, uid: Int) -> String? {
    if let trimmed = username?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty {
        return trimmed
    }
    return uid > 0 ? String(uid) : nil
}

/// 完整短信会话（按时间从旧到新）。
///
/// - `peer`：对方资料（自定义用户名配默认头像或无主页链接的系统会话时 `peer.id == 0`）；
/// - `replyReceiver`：网页回复表单 `msg_receivers` 字段值（自定义用户名或数字 UID），无回复表单的只读或系统会话为 `nil`。
public struct PmConversation: Identifiable, Sendable, Equatable, Hashable {
    public let id: Int
    public let peer: UserBo
    public let threads: [PmThread]
    public let messages: [PmMessage]
    public let replyReceiver: String?
    public let replyThreadId: Int?

    /// 网页给出了有效回复收件人时可回复；无回复表单（只读或系统会话）时为 `false`。
    public var canReply: Bool {
        guard let replyReceiver else { return false }
        return !replyReceiver.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// 已有消息但网页未提供可回复收件人时处于只读会话状态。
    public var isReadOnly: Bool {
        !messages.isEmpty && !canReply
    }

    public init(
        id: Int,
        peer: UserBo,
        threads: [PmThread],
        messages: [PmMessage],
        replyReceiver: String?,
        replyThreadId: Int?
    ) {
        self.id = id
        self.peer = peer
        self.threads = threads
        self.messages = messages
        let trimmedReceiver = replyReceiver?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.replyReceiver = trimmedReceiver.isEmpty ? nil : trimmedReceiver
        self.replyThreadId = replyThreadId
    }
}

/// 待发送短信草稿。
///
/// - `receiver`：网页 `msg_receivers` 收件人标识（自定义用户名或数字 UID）；
/// - `receiverId`：已知的对方正数数字 UID（用于拼写信页 `Referer` 与本机 UID 缓存），未知时为 `nil`。
public struct PmDraft: Sendable, Equatable, Hashable {
    public let receiver: String
    public let receiverId: Int?
    public let body: String
    public let title: String
    public let replyTo: Int?
    public let newTopic: Bool

    public init(
        receiver: String,
        receiverId: Int? = nil,
        body: String,
        title: String = "",
        replyTo: Int? = nil,
        newTopic: Bool = false
    ) {
        self.receiver = receiver.trimmingCharacters(in: .whitespacesAndNewlines)
        self.receiverId = (receiverId ?? 0) > 0 ? receiverId : nil
        self.body = body
        self.title = title
        self.replyTo = replyTo
        self.newTopic = newTopic
    }
}

// MARK: - 社区通知

public struct NoticeSenderBo: Identifiable, Sendable, Equatable, Hashable {
    public let id: Int
    public let username: String
    public let nickname: String
    public let avatar: String

    public init(id: Int, username: String, nickname: String, avatar: String = "") {
        self.id = id
        self.username = username
        self.nickname = nickname
        self.avatar = avatar
    }

    /// 规范化展示名（昵称优先，回退用户名与数字 UID）。
    public var displayName: String {
        userDisplayNameOf(username: username, nickname: nickname, uid: id)
    }

    /// 主页跳转标识（用户名优先，未设用户名回退正数 UID；两者皆无则返回空串）。
    public var userKey: String {
        userKeyOrNull(username: username, uid: id) ?? ""
    }
}

public struct NoticeBo: Identifiable, Sendable, Equatable, Hashable {
    public let id: Int
    public let type: Int
    public let sender: NoticeSenderBo
    public let title: String
    public let mainId: Int
    public let relatedId: Int
    public let createdAtMillis: Int64
    public let unread: Bool

    public init(
        id: Int,
        type: Int,
        sender: NoticeSenderBo,
        title: String,
        mainId: Int,
        relatedId: Int,
        createdAtMillis: Int64,
        unread: Bool
    ) {
        self.id = id
        self.type = type
        self.sender = sender
        self.title = title
        self.mainId = mainId
        self.relatedId = relatedId
        self.createdAtMillis = createdAtMillis
        self.unread = unread
    }

    /// 解析后的通知语义种类。
    public var kind: NoticeKind {
        noticeKindOf(type)
    }

    /// 点击通知后的站内目标路由；未知类型、同人/时间线/维基补丁等无站内目标或无效 ID 返回 `nil`。
    public var destinationRoute: InAppRoute? {
        let focusPostId: Int? = relatedId > 0 ? relatedId : nil
        switch kind.place {
        case .groupTopic:
            return mainId > 0 ? .topic(type: .group, id: mainId, focusPostId: focusPostId) : nil
        case .subjectTopic:
            return mainId > 0 ? .topic(type: .subject, id: mainId, focusPostId: focusPostId) : nil
        case .blog:
            return mainId > 0 ? .blog(id: mainId, focusPostId: focusPostId) : nil
        case .character:
            return mainId > 0 ? .mono(type: .character, id: mainId) : nil
        case .person:
            return mainId > 0 ? .mono(type: .person, id: mainId) : nil
        case .episode:
            return mainId > 0 ? .episode(id: mainId, focusPostId: focusPostId) : nil
        case .index:
            return mainId > 0 ? .index(id: mainId) : nil
        case .sender:
            let key = sender.userKey
            return key.isEmpty ? nil : .user(userKey: key)
        case .none:
            return nil
        }
    }

    /// 返回修改已读态后的副本（供点开通知乐观去红点及失败回滚使用）。
    public func withUnread(_ unread: Bool) -> NoticeBo {
        NoticeBo(
            id: id,
            type: type,
            sender: sender,
            title: title,
            mainId: mainId,
            relatedId: relatedId,
            createdAtMillis: createdAtMillis,
            unread: unread
        )
    }
}

/// 通知跳转目标所在域。
public enum NoticePlace: Sendable, Equatable, Hashable {
    case groupTopic
    case subjectTopic
    case blog
    case character
    case person
    case episode
    case index
    case sender
    case none
}

/// 服务端通知类型语义（依据站点实际链接表：3/4 为条目讨论，7/8 为日志，16 未定义）。
public enum NoticeKind: Sendable, Equatable, Hashable, CaseIterable {
    case unknown
    case groupTopicReply
    case groupPostReply
    case subjectTopicReply
    case subjectPostReply
    case characterTopicReply
    case characterPostReply
    case blogTopicReply
    case blogPostReply
    case episodeTopicReply
    case episodePostReply
    case indexComment
    case indexReply
    case personReply
    case requestFriend
    case acceptFriend
    case doujinClubTopicReply
    case doujinClubPostReply
    case doujinSubjectReply
    case doujinEventTopicReply
    case doujinEventPostReply
    case timelineReply
    case groupMention
    case subjectMention
    case characterMention
    case personMention
    case indexMention
    case timelineMention
    case blogMention
    case episodeMention
    case doujinClubShoutboxMention
    case doujinClubTopicMention
    case doujinSubjectMention
    case doujinEventTopicMention
    case subjectPatchAccepted
    case episodePatchAccepted
    case subjectPatchRejected
    case episodePatchRejected
    case subjectPatchExpired
    case episodePatchExpired
    case characterPatchAccepted
    case personPatchAccepted
    case characterPatchRejected
    case personPatchRejected
    case characterPatchExpired
    case personPatchExpired
    case subjectPatchReply
    case episodePatchReply
    case characterPatchReply
    case personPatchReply

    public var place: NoticePlace {
        switch self {
        case .groupTopicReply, .groupPostReply, .groupMention:
            .groupTopic
        case .subjectTopicReply, .subjectPostReply, .subjectMention:
            .subjectTopic
        case .blogTopicReply, .blogPostReply, .blogMention:
            .blog
        case .characterTopicReply, .characterPostReply, .characterMention:
            .character
        case .personReply, .personMention:
            .person
        case .episodeTopicReply, .episodePostReply, .episodeMention:
            .episode
        case .indexComment, .indexReply, .indexMention:
            .index
        case .requestFriend, .acceptFriend:
            .sender
        default:
            .none
        }
    }
}

public func noticeKindOf(_ type: Int) -> NoticeKind {
    switch type {
    case 1: .groupTopicReply
    case 2: .groupPostReply
    case 3: .subjectTopicReply
    case 4: .subjectPostReply
    case 5: .characterTopicReply
    case 6: .characterPostReply
    case 7: .blogTopicReply
    case 8: .blogPostReply
    case 9: .episodeTopicReply
    case 10: .episodePostReply
    case 11: .indexComment
    case 12: .indexReply
    case 13: .personReply
    case 14: .requestFriend
    case 15: .acceptFriend
    case 17: .doujinClubTopicReply
    case 18: .doujinClubPostReply
    case 19: .doujinSubjectReply
    case 20: .doujinEventTopicReply
    case 21: .doujinEventPostReply
    case 22: .timelineReply
    case 23: .groupMention
    case 24: .subjectMention
    case 25: .characterMention
    case 26: .personMention
    case 27: .indexMention
    case 28: .timelineMention
    case 29: .blogMention
    case 30: .episodeMention
    case 31: .doujinClubShoutboxMention
    case 32: .doujinClubTopicMention
    case 33: .doujinSubjectMention
    case 34: .doujinEventTopicMention
    case 35: .subjectPatchAccepted
    case 36: .episodePatchAccepted
    case 37: .subjectPatchRejected
    case 38: .episodePatchRejected
    case 39: .subjectPatchExpired
    case 40: .episodePatchExpired
    case 41: .characterPatchAccepted
    case 42: .personPatchAccepted
    case 43: .characterPatchRejected
    case 44: .personPatchRejected
    case 45: .characterPatchExpired
    case 46: .personPatchExpired
    case 47: .subjectPatchReply
    case 48: .episodePatchReply
    case 49: .characterPatchReply
    case 50: .personPatchReply
    default: .unknown
    }
}

/// 后台单轮未读检查快照。
public struct UnreadSnapshot: Sendable, Equatable {
    public let session: AccountSession
    public let notices: [NoticeBo]
    /// 未读短信数（无网页会话为 0，读取失败为 `nil`）。
    public let messages: Int?
    public let total: Int

    public var accountId: Int { session.viewerId }
    public var isComplete: Bool { notices.count >= total }

    public init(session: AccountSession, notices: [NoticeBo], messages: Int?, total: Int) {
        self.session = session
        self.notices = notices
        self.messages = messages
        self.total = total
    }
}

// MARK: - 统一消息中心与短信会话领域编排

/// 统一消息中心分页（顶栏「通知 | 短信」分段真源）。
public enum InboxTab: String, CaseIterable, Hashable, Identifiable, Sendable {
    case notices
    case messages

    public var id: Self { self }

    /// 合并铃铛入口智能落地页：仅当存在未读短信且无未读通知时直达「短信」，其余默认落地「通知」。
    public static func initialTab(unreadNotices: Int, unreadMessages: Int) -> InboxTab {
        unreadMessages > 0 && unreadNotices <= 0 ? .messages : .notices
    }
}

/// 短信会话时间线中的单行元素：主题切换标记行或单条短信气泡行（含十分钟连续归组边界）。
public enum PmTimelineRow: Identifiable, Sendable, Equatable, Hashable {
    case topic(thread: PmThread, firstMessageId: Int)
    case bubble(message: PmMessage, startsRun: Bool, endsRun: Bool)

    public var id: String {
        switch self {
        case .topic(_, let firstMessageId):
            "thread-\(firstMessageId)"
        case .bubble(let message, _, _):
            "message-\(message.id)"
        }
    }
}

/// 短信会话时间线归组纯函数（与服务端按时间从旧到新顺序对齐）：
/// 每次切换主题线插入居中的主题标记行；同一人、同一主题线且与上一封相隔不超过 10 分钟归为同一气泡连组。
public enum PmConversationTimeline {
    /// 同一气泡连组的最大时间间隔（10 分钟）。
    public static let runGapMillis: Int64 = 10 * 60_000

    public static func buildRows(from conversation: PmConversation) -> [PmTimelineRow] {
        let threadsById = Dictionary(uniqueKeysWithValues: conversation.threads.map { ($0.id, $0) })
        var rows: [PmTimelineRow] = []
        rows.reserveCapacity(conversation.messages.count + conversation.threads.count)

        var previous: PmMessage?
        for (index, message) in conversation.messages.enumerated() {
            if previous?.threadId != message.threadId,
               let thread = threadsById[message.threadId] {
                rows.append(.topic(thread: thread, firstMessageId: message.id))
            }
            let next = index + 1 < conversation.messages.count ? conversation.messages[index + 1] : nil
            let startsRun = previous.map { !isSameRun(earlier: $0, later: message) } ?? true
            let endsRun = next.map { !isSameRun(earlier: message, later: $0) } ?? true
            rows.append(.bubble(message: message, startsRun: startsRun, endsRun: endsRun))
            previous = message
        }
        return rows
    }

    public static func isSameRun(earlier: PmMessage, later: PmMessage) -> Bool {
        earlier.mine == later.mine
            && earlier.threadId == later.threadId
            && (later.sentAtMillis - earlier.sentAtMillis) <= runGapMillis
    }
}

/// 短信撰写规则与字数限制。
public enum PmComposeConstraints {
    public static let maxBodyLength = 1000
    public static let maxTitleLength = 100
}

/// 短信回复目标（收件人标识 `msg_receivers` + 可选正数 UID + 当前回复主题线；`threadId == nil` 表示新建会话的第一封信）。
public struct PmReplyTarget: Sendable, Equatable, Hashable {
    public let receiver: String
    public let receiverId: Int?
    public let threadId: Int?
    public let threadTitle: String
    public let quoteExcerpt: String

    public init(
        receiver: String,
        receiverId: Int? = nil,
        threadId: Int?,
        threadTitle: String = "",
        quoteExcerpt: String = ""
    ) {
        self.receiver = receiver.trimmingCharacters(in: .whitespacesAndNewlines)
        self.receiverId = (receiverId ?? 0) > 0 ? receiverId : nil
        self.threadId = threadId
        self.threadTitle = threadTitle
        self.quoteExcerpt = quoteExcerpt
    }

    /// 持久化草稿键：已知对方正数 UID 时沿用 UID 键以兼容既有草稿，UID 未知（默认头像且自定义用户名）时按收件人用户名分桶，新建会话记为 `0`。
    public var draftKey: String {
        let ownerKey: String = if let receiverId, receiverId > 0 {
            String(receiverId)
        } else {
            receiver
        }
        return "\(ownerKey)/\(threadId ?? 0)"
    }

    /// 构造待发送的 `PmDraft`：已有主题线且填写非空新标题时，在同一会话下开启新主题。
    public func makeDraft(title: String, body: String) -> PmDraft {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return PmDraft(
            receiver: receiver,
            receiverId: receiverId,
            body: body,
            title: trimmedTitle,
            replyTo: threadId,
            newTopic: threadId != nil && !trimmedTitle.isEmpty
        )
    }

    /// 从完整会话中解析指定主题线（为空时采用网页默认回复线 `conversation.replyThreadId`）的回复目标；只读或系统会话返回 `nil`。
    public static func resolve(
        in conversation: PmConversation,
        threadId: Int? = nil,
        fallbackPeerId: Int = 0
    ) -> PmReplyTarget? {
        guard let rawReceiver = conversation.replyReceiver?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawReceiver.isEmpty else {
            return nil
        }
        let resolvedThreadId = threadId ?? conversation.replyThreadId
        let thread = resolvedThreadId.flatMap { id in
            conversation.threads.first(where: { $0.id == id })
        }
        let latestInThread = resolvedThreadId.flatMap { id in
            conversation.messages.last(where: { $0.threadId == id })
        }
        let resolvedPeerId: Int? = if conversation.peer.id > 0 {
            conversation.peer.id
        } else if fallbackPeerId > 0 {
            fallbackPeerId
        } else {
            nil
        }
        return PmReplyTarget(
            receiver: rawReceiver,
            receiverId: resolvedPeerId,
            threadId: resolvedThreadId,
            threadTitle: thread?.title ?? "",
            quoteExcerpt: latestInThread.map { excerptOf($0.body) } ?? ""
        )
    }

    /// 解析会话页当前上下文的回复目标：新建首封信要求对方有合法 `userKeyOrNull`，已有会话要求有消息且网页含回复表单。
    public static func resolveForChat(
        peer: UserBo,
        conversation: PmConversation?,
        selectedThreadId: Int? = nil
    ) -> PmReplyTarget? {
        if let conversation {
            guard !conversation.messages.isEmpty else { return nil }
            return resolve(in: conversation, threadId: selectedThreadId, fallbackPeerId: peer.id)
        }
        guard let receiver = userKeyOrNull(username: peer.username, uid: peer.id) else {
            return nil
        }
        return PmReplyTarget(
            receiver: receiver,
            receiverId: peer.id > 0 ? peer.id : nil,
            threadId: nil
        )
    }
}

/// 写新短信选收件人的一屏结果：直接输入的合法用户名、过滤后的最近联系与去重后的好友列表。
public struct PmRecipientSelection: Sendable, Equatable, Hashable {
    public let directUsername: String?
    public let recent: [PmConversationSummary]
    public let friends: [UserBo]

    public init(
        directUsername: String?,
        recent: [PmConversationSummary],
        friends: [UserBo]
    ) {
        self.directUsername = directUsername
        self.recent = recent
        self.friends = friends
    }
}

/// 写新短信收件人筛选规则：过滤绝交名单与自己、对好友按最近联系去重，并识别可直接写信的 `@username` / `username`（字母、数字、下划线、连字符）。
public enum PmRecipientFilter {
    public static func isValidUsername(_ raw: String) -> Bool {
        guard !raw.isEmpty else { return false }
        return raw.unicodeScalars.allSatisfy { scalar in
            (scalar.value >= 0x30 && scalar.value <= 0x39)
                || (scalar.value >= 0x41 && scalar.value <= 0x5A)
                || (scalar.value >= 0x61 && scalar.value <= 0x7A)
                || scalar.value == 0x5F
                || scalar.value == 0x2D
        }
    }

    public static func filter(
        query: String,
        recent: [PmConversationSummary],
        friends: [UserBo],
        blocked: BlockedUsers,
        viewerId: Int? = nil,
        viewerUsername: String? = nil
    ) -> PmRecipientSelection {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let stripped = trimmed.hasPrefix("@") ? String(trimmed.dropFirst()) : trimmed

        func matches(_ user: UserBo) -> Bool {
            guard !stripped.isEmpty else { return true }
            if user.displayName.localizedStandardContains(stripped) {
                return true
            }
            if !user.username.isEmpty && user.username.localizedStandardContains(stripped) {
                return true
            }
            if user.id > 0 && String(user.id).contains(stripped) {
                return true
            }
            return false
        }

        let shownRecent = recent.filter { summary in
            let peerId = summary.peer.id > 0 ? summary.peer.id : nil
            if blocked.hides(peerId) { return false }
            if let viewerId, let peerId, peerId == viewerId { return false }
            return matches(summary.peer)
        }

        let recentPositiveIds = Set(shownRecent.compactMap { $0.peer.id > 0 ? $0.peer.id : nil })
        let shownFriends = friends.filter { friend in
            if friend.id > 0 && recentPositiveIds.contains(friend.id) { return false }
            if blocked.hides(friend.id > 0 ? friend.id : nil) { return false }
            if let viewerId, friend.id == viewerId { return false }
            return matches(friend)
        }

        let alreadyFriend = friends.contains { friend in
            !friend.username.isEmpty && friend.username.caseInsensitiveCompare(stripped) == .orderedSame
        }
        let isViewerSelf: Bool = {
            if let viewerUsername, !viewerUsername.isEmpty,
               viewerUsername.caseInsensitiveCompare(stripped) == .orderedSame {
                return true
            }
            if let viewerId, Int(stripped) == viewerId {
                return true
            }
            return false
        }()

        let directUsername = (isValidUsername(stripped) && !alreadyFriend && !isViewerSelf) ? stripped : nil
        return PmRecipientSelection(
            directUsername: directUsername,
            recent: shownRecent,
            friends: shownFriends
        )
    }
}
