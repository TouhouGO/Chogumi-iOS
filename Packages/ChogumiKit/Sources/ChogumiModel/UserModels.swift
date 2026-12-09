import Foundation

/// 用户头像统一选档规则：优先大图，为空才依次回退中图、小图；三档全空返回 `nil`。
public func userAvatarURL(large: String, medium: String, small: String) -> String? {
    for candidate in [large, medium, small] {
        let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed
        }
    }
    return nil
}

/// 用户资料领域模型（v0 基础资料 + p1 扩展资料与统计）。
public struct UserBo: Identifiable, Sendable, Equatable, Hashable {
    public let id: Int
    public let username: String
    public let nickname: String
    public let avatarLarge: String
    public let avatarMedium: String
    public let avatarSmall: String
    public let sign: String
    public let site: String
    public let location: String
    public let bio: String
    /// 注册时间（epoch 毫秒；0 表示未知）。
    public let joinedAtMillis: Int64
    public let subjectStats: [SubjectType: [CollectionType: Int]]
    public let characterCount: Int
    public let personCount: Int
    public let blogCount: Int
    public let friendCount: Int
    public let groupCount: Int
    public let indexCreateCount: Int
    public let indexCollectCount: Int

    public init(
        id: Int,
        username: String,
        nickname: String,
        avatarLarge: String = "",
        avatarMedium: String = "",
        avatarSmall: String = "",
        sign: String = "",
        site: String = "",
        location: String = "",
        bio: String = "",
        joinedAtMillis: Int64 = 0,
        subjectStats: [SubjectType: [CollectionType: Int]] = [:],
        characterCount: Int = 0,
        personCount: Int = 0,
        blogCount: Int = 0,
        friendCount: Int = 0,
        groupCount: Int = 0,
        indexCreateCount: Int = 0,
        indexCollectCount: Int = 0
    ) {
        self.id = id
        self.username = username
        self.nickname = nickname
        self.avatarLarge = avatarLarge
        self.avatarMedium = avatarMedium
        self.avatarSmall = avatarSmall
        self.sign = sign
        self.site = site
        self.location = location
        self.bio = bio
        self.joinedAtMillis = joinedAtMillis
        self.subjectStats = subjectStats
        self.characterCount = characterCount
        self.personCount = personCount
        self.blogCount = blogCount
        self.friendCount = friendCount
        self.groupCount = groupCount
        self.indexCreateCount = indexCreateCount
        self.indexCollectCount = indexCollectCount
    }

    public var displayName: String {
        userDisplayNameOf(username: username, nickname: nickname, uid: id)
    }

    public var avatarURL: String? {
        userAvatarURL(large: avatarLarge, medium: avatarMedium, small: avatarSmall)
    }

    public func count(of type: SubjectType) -> Int {
        subjectStats[type]?.values.reduce(0, +) ?? 0
    }

    public func count(of type: SubjectType, status: CollectionType) -> Int {
        subjectStats[type]?[status] ?? 0
    }

    /// 用 `source` 中可编辑资料项（昵称、签名、自我介绍与三档头像）替换本实例对应字段，其余统计字段保持不变。
    public func withProfile(of source: UserBo) -> UserBo {
        UserBo(
            id: id,
            username: username,
            nickname: source.nickname,
            avatarLarge: source.avatarLarge,
            avatarMedium: source.avatarMedium,
            avatarSmall: source.avatarSmall,
            sign: source.sign,
            site: site,
            location: location,
            bio: source.bio,
            joinedAtMillis: joinedAtMillis,
            subjectStats: subjectStats,
            characterCount: characterCount,
            personCount: personCount,
            blogCount: blogCount,
            friendCount: friendCount,
            groupCount: groupCount,
            indexCreateCount: indexCreateCount,
            indexCollectCount: indexCollectCount
        )
    }
}

// MARK: - 好友与绝交名单

/// 当前账号关注的人（bgm.tv 的「好友」为单向关注，`ids` 为对方数字 UID）。
public struct Friends: Sendable, Equatable, Hashable {
    public static let none = Friends(ids: [])

    public let ids: Set<Int>

    public init(ids: Set<Int>) {
        self.ids = ids
    }

    /// `userId` 是否在当前账号关注名单内；未知（`nil`）恒为 `false`。
    public func includes(_ userId: Int?) -> Bool {
        guard let userId else { return false }
        return ids.contains(userId)
    }
}

/// 当前账号绝交（屏蔽）的用户数字 UID 集合；名单以服务端为准。
public struct BlockedUsers: Sendable, Equatable, Hashable {
    public static let none = BlockedUsers(ids: [])

    public let ids: Set<Int>

    public init(ids: Set<Int>) {
        self.ids = ids
    }

    /// `userId` 发布的内容是否隐藏；未知作者（`nil`）不隐藏。
    public func hides(_ userId: Int?) -> Bool {
        guard let userId else { return false }
        return ids.contains(userId)
    }
}

public extension CommentThreadBo {
    /// 按当前绝交名单裁剪楼层串：主楼作者被绝交则整串返回 `nil`，否则剔除被绝交用户的楼中楼。
    func visibleThread(blocked: BlockedUsers) -> CommentThreadBo? {
        guard !blocked.hides(anchor.creatorId) else { return nil }
        return withoutBlockedReplies(blocked: blocked)
    }

    /// 仅剔除绝交用户的楼中楼，保留主楼（适用于话题 #1 楼正文本身）。
    func withoutBlockedReplies(blocked: BlockedUsers) -> CommentThreadBo {
        guard replies.contains(where: { blocked.hides($0.creatorId) }) else { return self }
        return CommentThreadBo(
            anchor: anchor,
            replies: replies.filter { !blocked.hides($0.creatorId) }
        )
    }
}

public extension Load {
    /// 绝交名单首帧尚未到达（`blocked == nil`）时，将已就绪的内容压回 `.pending` 避免被绝交内容闪现。
    func shownUnder(blocked: BlockedUsers?) -> Load<Value> {
        if blocked == nil, case .ready = self {
            return .pending
        }
        return self
    }
}

// MARK: - 个人资料修改

/// 自己资料中可在客户端修改的四项（一次改一项，不触碰用户名与个人主页等安全字段）。
public enum ProfileChange: Sendable, Equatable {
    case nickname(String)
    case sign(String)
    case bio(String)
    /// 已在本地裁切压缩好的正方形 JPEG 字节。
    case avatar(Data)

    /// 规范化提交与比对形态：昵称/签名去首尾空白，自我介绍统一换行 `\n` 并去首尾空白，头像原样。
    public func normalized() -> ProfileChange {
        switch self {
        case .nickname(let value):
            .nickname(value.trimmingCharacters(in: .whitespacesAndNewlines))
        case .sign(let value):
            .sign(value.trimmingCharacters(in: .whitespacesAndNewlines))
        case .bio(let value):
            .bio(Self.normalizeBio(value))
        case .avatar:
            self
        }
    }

    /// 判定回读到的 p1 资料 `after` 是否已落地本次修改（头像以提交前后大图地址变化为准）。
    public func landedIn(after: UserBo, avatarBefore: String?) -> Bool {
        switch normalized() {
        case .nickname(let expected):
            after.nickname == expected
        case .sign(let expected):
            after.sign == expected
        case .bio(let expected):
            Self.normalizeBio(after.bio) == expected
        case .avatar:
            !after.avatarLarge.isEmpty && after.avatarLarge != avatarBefore
        }
    }

    private static func normalizeBio(_ text: String) -> String {
        text.replacing("\r\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - NSFW 服务端偏好

/// 服务端隐私设置中与 NSFW 可见性相关的三项；`allowNsfw` 仅以服务端计算结果为准。
public struct NsfwPreference: Codable, Sendable, Equatable, Hashable {
    public let allowNsfw: Bool
    public let showNsfwSubject: Bool
    public let canSetNsfwSubject: Bool

    public init(allowNsfw: Bool, showNsfwSubject: Bool, canSetNsfwSubject: Bool) {
        self.allowNsfw = allowNsfw
        self.showNsfwSubject = showNsfwSubject
        self.canSetNsfwSubject = canSetNsfwSubject
    }
}

// MARK: - 举报与社交操作

/// 服务端举报对象类型（对齐 `CreateReport.type` 枚举值）。
public enum ReportType: Int, Sendable, Equatable, Hashable, CaseIterable {
    case user = 6
    case groupTopic = 7
    case groupReply = 8
    case subjectTopic = 9
    case subjectReply = 10
    case episodeReply = 11
    case characterReply = 12
    case personReply = 13
    case blog = 14
    case blogReply = 15
    case timelineReply = 17
    case indexReply = 19
}

/// 举报目标（类型 + 目标 ID）。
public struct ReportTarget: Sendable, Equatable, Hashable {
    public let type: ReportType
    public let id: Int

    public init(type: ReportType, id: Int) {
        self.type = type
        self.id = id
    }
}

public func userReportTargetOf(userId: Int) -> ReportTarget {
    ReportTarget(type: .user, id: userId)
}

/// 楼层举报目标唯一判定：话题/日志主楼正文对应话题/日志自身，其余对应楼层 ID；作品吐槽无对应举报类型返回 `nil`。
public func floorReportTargetOf(surface: CommentSurface, postId: Int, isPost: Bool) -> ReportTarget? {
    switch surface {
    case .topic(let type, let topicId):
        switch type {
        case .group:
            isPost ? ReportTarget(type: .groupTopic, id: topicId) : ReportTarget(type: .groupReply, id: postId)
        case .subject:
            isPost ? ReportTarget(type: .subjectTopic, id: topicId) : ReportTarget(type: .subjectReply, id: postId)
        }
    case .blog(let blogId):
        isPost ? ReportTarget(type: .blog, id: blogId) : ReportTarget(type: .blogReply, id: postId)
    case .episode:
        ReportTarget(type: .episodeReply, id: postId)
    case .mono(let type, _):
        ReportTarget(type: type == .character ? .characterReply : .personReply, id: postId)
    case .index:
        ReportTarget(type: .indexReply, id: postId)
    case .timeline:
        ReportTarget(type: .timelineReply, id: postId)
    case .subjectComments:
        nil
    }
}

/// 服务端举报原因枚举（对齐 `CreateReport.value` 实测枚举 1–9 / 99）。
public enum UserReportReason: Int, CaseIterable, Hashable, Identifiable, Sendable {
    case abuse = 1
    case spam = 2
    case political = 3
    case illegal = 4
    case privacy = 5
    case cheatScore = 6
    case flame = 7
    case advertisement = 8
    case spoiler = 9
    case other = 99

    public nonisolated var id: Int { rawValue }
}

/// 针对他人的社交/审核写操作接口（举报、加好友、解除好友、绝交）。
public protocol UserModeration: Sendable {
    func report(target: ReportTarget, reason: UserReportReason, comment: String?) async throws(CancellationError) -> Outcome<String>
    func addFriend(username: String) async throws(CancellationError) -> Outcome<Void>
    func removeFriend(username: String) async throws(CancellationError) -> Outcome<Void>
    func addUserToBlocklist(username: String) async throws(CancellationError) -> Outcome<Void>
}

// MARK: - 日志详情

/// 用户日志详情（BBCode 正文；留言另取）。
public struct BlogDetailsBo: Identifiable, Sendable, Equatable, Hashable {
    public let id: Int
    public let title: String
    public let content: String
    public let replies: Int
    public let createdAtMillis: Int64
    public let author: UserBo?
    public let isOwn: Bool

    public init(
        id: Int,
        title: String,
        content: String,
        replies: Int = 0,
        createdAtMillis: Int64 = 0,
        author: UserBo? = nil,
        isOwn: Bool = false
    ) {
        self.id = id
        self.title = title
        self.content = content
        self.replies = replies
        self.createdAtMillis = createdAtMillis
        self.author = author
        self.isOwn = isOwn
    }

    /// 将日志正文组装为与话题 #1 楼同形的开篇楼层（ID 取 `-id` 避免与留言 ID 冲突）。
    public func openingPost() -> CommentThreadBo {
        CommentThreadBo(
            anchor: CommentItemBo(
                id: -id,
                mainId: id,
                relatedId: 0,
                creatorId: author?.id ?? 0,
                creatorNickname: author?.nickname ?? "",
                creatorUsername: author?.username ?? "",
                creatorAvatar: author?.avatarURL,
                content: content,
                createdAtMillis: createdAtMillis,
                state: .normal,
                creatorSign: author?.sign ?? "",
                isOwn: isOwn
            ),
            replies: []
        )
    }
}
