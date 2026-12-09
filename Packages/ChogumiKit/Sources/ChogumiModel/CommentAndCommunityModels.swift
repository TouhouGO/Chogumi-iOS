import Foundation

// MARK: - 评论楼层与贴贴

/// 评论状态（后端 0..8 映射到 3 态；`deleted` 状态正文必须强制置空防止泄露）。
public enum CommentState: Sendable, Equatable, Hashable {
    case normal
    case deleted
    case folded
}

/// 服务端原始评论状态值 -> `CommentState`。
public func commentState(from rawState: Int) -> CommentState {
    switch rawState {
    case 0, 3, 4: .normal
    case 1, 2, 5, 6, 7: .deleted
    case 8: .folded
    default: .normal
    }
}

public struct ReactionUserBo: Identifiable, Sendable, Equatable, Hashable {
    public let id: Int
    public let username: String
    public let nickname: String

    public init(id: Int, username: String, nickname: String) {
        self.id = id
        self.username = username
        self.nickname = nickname
    }
}

/// 单个表情的贴贴记录：`others` 不含当前用户，我贴没贴仅由 `selected` 决定，`count` 由二者派生。
public struct CommentReactionBo: Sendable, Equatable, Hashable {
    public let value: Int
    public let others: [ReactionUserBo]
    public let selected: Bool

    public var count: Int {
        others.count + (selected ? 1 : 0)
    }

    public init(value: Int, others: [ReactionUserBo], selected: Bool) {
        self.value = value
        self.others = others
        self.selected = selected
    }
}

/// 吐槽（作品短评）附带的收藏状态与评分（`rate == 0` 表示未打分）。
public struct CommentCollectionBo: Sendable, Equatable, Hashable {
    public let type: CollectionType
    public let rate: Int

    public init(type: CollectionType, rate: Int) {
        self.type = type
        self.rate = rate
    }
}

/// 单条评论楼层模型。
public struct CommentItemBo: Identifiable, Sendable, Equatable, Hashable {
    public let id: Int
    public let mainId: Int
    public let relatedId: Int
    public let creatorId: Int
    public let creatorNickname: String
    public let creatorUsername: String
    public let creatorAvatar: String?
    public let content: String
    public let createdAtMillis: Int64
    public let state: CommentState
    public let reactions: [CommentReactionBo]
    public let creatorSign: String
    public let collection: CommentCollectionBo?
    public let isOwn: Bool

    public init(
        id: Int,
        mainId: Int,
        relatedId: Int,
        creatorId: Int,
        creatorNickname: String,
        creatorUsername: String,
        creatorAvatar: String?,
        content: String,
        createdAtMillis: Int64,
        state: CommentState,
        reactions: [CommentReactionBo] = [],
        creatorSign: String = "",
        collection: CommentCollectionBo? = nil,
        isOwn: Bool = false
    ) {
        self.id = id
        self.mainId = mainId
        self.relatedId = relatedId
        self.creatorId = creatorId
        self.creatorNickname = creatorNickname
        self.creatorUsername = creatorUsername
        self.creatorAvatar = creatorAvatar
        self.content = content
        self.createdAtMillis = createdAtMillis
        self.state = state
        self.reactions = reactions
        self.creatorSign = creatorSign
        self.collection = collection
        self.isOwn = isOwn
    }
}

/// 两层楼中楼评论树。
public struct CommentThreadBo: Sendable, Equatable, Hashable {
    public let anchor: CommentItemBo
    public let replies: [CommentItemBo]

    public init(anchor: CommentItemBo, replies: [CommentItemBo] = []) {
        self.anchor = anchor
        self.replies = replies
    }
}

/// 讨论回复、章节吐槽、动态允许贴的 12 个表情（顺序严格对齐服务端）。
public let commonReactions: [Int] = [0, 79, 54, 140, 62, 122, 104, 80, 141, 88, 85, 90]

/// 作品吐槽允许贴的 8 个表情（`commonReactions` 的子集，顺序严格对齐服务端）。
public let subjectCollectReactions: [Int] = [0, 104, 54, 140, 122, 90, 88, 80]

public extension Array where Element == CommentReactionBo {
    /// 替换或取消「我」在这层楼的贴贴（每人每楼至多保留一个；取消后若无人贴则整项移除）。
    func withMyReaction(_ value: Int?) -> [CommentReactionBo] {
        let withoutMine: [CommentReactionBo] = compactMap { reaction in
            guard reaction.selected else { return reaction }
            guard !reaction.others.isEmpty else { return nil }
            return CommentReactionBo(value: reaction.value, others: reaction.others, selected: false)
        }
        guard let value else { return withoutMine }
        if withoutMine.contains(where: { $0.value == value }) {
            return withoutMine.map { reaction in
                reaction.value == value
                    ? CommentReactionBo(value: reaction.value, others: reaction.others, selected: true)
                    : reaction
            }
        }
        return withoutMine + [CommentReactionBo(value: value, others: [], selected: true)]
    }
}

public extension Array where Element == CommentThreadBo {
    func findItem(id itemId: Int) -> CommentItemBo? {
        for thread in self {
            if thread.anchor.id == itemId {
                return thread.anchor
            }
            if let reply = thread.replies.first(where: { $0.id == itemId }) {
                return reply
            }
        }
        return nil
    }

    func withReactions(itemId: Int, reactions: [CommentReactionBo]) -> [CommentThreadBo] {
        func patch(_ item: CommentItemBo) -> CommentItemBo {
            guard item.id == itemId else { return item }
            return CommentItemBo(
                id: item.id,
                mainId: item.mainId,
                relatedId: item.relatedId,
                creatorId: item.creatorId,
                creatorNickname: item.creatorNickname,
                creatorUsername: item.creatorUsername,
                creatorAvatar: item.creatorAvatar,
                content: item.content,
                createdAtMillis: item.createdAtMillis,
                state: item.state,
                reactions: reactions,
                creatorSign: item.creatorSign,
                collection: item.collection,
                isOwn: item.isOwn
            )
        }
        return map { thread in
            CommentThreadBo(anchor: patch(thread.anchor), replies: thread.replies.map(patch))
        }
    }
}

// MARK: - 评论区能力规则

public enum TopicType: String, Sendable, Equatable, Hashable, CaseIterable {
    case subject = "SUBJECT"
    case group = "GROUP"
}

/// 对象评论区（日志/目录留言、角色/人物吐槽箱、单集评论），均支持统一回复与网页回退。
public enum CommentBox: Sendable, Equatable, Hashable {
    case blog(blogId: Int)
    case index(indexId: Int)
    case mono(type: MonoType, id: Int)
    case episode(episodeId: Int)

    public var surface: CommentSurface {
        switch self {
        case .blog(let blogId): .blog(blogId: blogId)
        case .index(let indexId): .index(indexId: indexId)
        case .mono(let type, let id): .mono(type: type, id: id)
        case .episode(let episodeId): .episode(episodeId: episodeId)
        }
    }
}

public enum CommentSurface: Sendable, Equatable, Hashable {
    case topic(type: TopicType, topicId: Int)
    case subjectComments(subjectId: Int)
    case blog(blogId: Int)
    case index(indexId: Int)
    case mono(type: MonoType, id: Int)
    case episode(episodeId: Int)
    case timeline(timelineId: Int64)
}

public enum ReplyStyle: Sendable, Equatable, Hashable {
    case threaded
    case flat
}

public struct OwnFloorActions: Sendable, Equatable, Hashable {
    public static let none = OwnFloorActions(edit: false, delete: false)

    public let edit: Bool
    public let delete: Bool

    public init(edit: Bool, delete: Bool) {
        self.edit = edit
        self.delete = delete
    }
}

public func reactionsOf(surface: CommentSurface) -> [Int] {
    switch surface {
    case .topic, .episode: commonReactions
    case .subjectComments: subjectCollectReactions
    case .blog, .index, .mono, .timeline: []
    }
}

public func replyStyleOf(surface: CommentSurface) -> ReplyStyle? {
    switch surface {
    case .topic, .blog, .index, .mono, .episode: .threaded
    case .timeline: .flat
    case .subjectComments: nil
    }
}

public func ownFloorActionsOf(
    surface: CommentSurface,
    item: CommentItemBo,
    repliesBelow: Int,
    isPost: Bool
) -> OwnFloorActions {
    guard case .topic = surface, item.isOwn, item.state != .deleted else {
        return .none
    }
    return OwnFloorActions(edit: repliesBelow == 0, delete: !isPost)
}

// MARK: - 条目社区列表项

public struct SubjectTopicBo: Identifiable, Sendable, Equatable, Hashable {
    public let id: Int
    public let title: String
    public let creator: UserBo?
    public let replyCount: Int
    public let createdAtMillis: Int64
    public let updatedAtMillis: Int64

    public init(
        id: Int,
        title: String,
        creator: UserBo?,
        replyCount: Int,
        createdAtMillis: Int64,
        updatedAtMillis: Int64
    ) {
        self.id = id
        self.title = title
        self.creator = creator
        self.replyCount = replyCount
        self.createdAtMillis = createdAtMillis
        self.updatedAtMillis = updatedAtMillis
    }
}

public struct TopicSubjectBo: Identifiable, Sendable, Equatable, Hashable {
    public let id: Int
    public let type: SubjectType
    public let name: String
    public let nameCn: String
    public let cover: String?

    public var displayName: String {
        displayNameOf(name: name, nameCn: nameCn)
    }

    public init(id: Int, type: SubjectType, name: String, nameCn: String, cover: String?) {
        self.id = id
        self.type = type
        self.name = name
        self.nameCn = nameCn
        self.cover = cover
    }
}

public struct EpisodeThreadBo: Sendable, Equatable, Hashable {
    public let episode: EpisodeBo
    public let subject: TopicSubjectBo?

    public init(episode: EpisodeBo, subject: TopicSubjectBo?) {
        self.episode = episode
        self.subject = subject
    }
}

public struct SubjectCollectorBo: Sendable, Equatable, Hashable {
    public let user: UserBo
    public let type: CollectionType
    public let rate: Int
    public let updatedAtMillis: Int64

    public init(user: UserBo, type: CollectionType, rate: Int, updatedAtMillis: Int64) {
        self.user = user
        self.type = type
        self.rate = rate
        self.updatedAtMillis = updatedAtMillis
    }
}

public struct IndexBo: Identifiable, Sendable, Equatable, Hashable {
    public let id: Int
    public let title: String
    public let total: Int
    public let creator: UserBo?
    public let createdAtMillis: Int64
    public let isPrivate: Bool

    public init(
        id: Int,
        title: String,
        total: Int,
        creator: UserBo? = nil,
        createdAtMillis: Int64 = 0,
        isPrivate: Bool = false
    ) {
        self.id = id
        self.title = title
        self.total = total
        self.creator = creator
        self.createdAtMillis = createdAtMillis
        self.isPrivate = isPrivate
    }
}

public struct SlimBlogBo: Identifiable, Sendable, Equatable, Hashable {
    public let id: Int
    public let title: String
    public let summary: String
    public let replies: Int
    public let createdAtMillis: Int64
    public let author: UserBo?

    public init(
        id: Int,
        title: String,
        summary: String = "",
        replies: Int = 0,
        createdAtMillis: Int64 = 0,
        author: UserBo? = nil
    ) {
        self.id = id
        self.title = title
        self.summary = summary
        self.replies = replies
        self.createdAtMillis = createdAtMillis
        self.author = author
    }
}
