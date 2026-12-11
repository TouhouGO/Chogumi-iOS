import Foundation

// MARK: - 小组与置顶

/// 小组概要（列表项、帖子来源、帖子页眉题共用）。
public struct GroupSummaryBo: Identifiable, Sendable, Equatable, Hashable {
    public var id: String { name }
    public let name: String
    public let title: String
    public let icon: String?
    public let members: Int

    public init(name: String, title: String, icon: String? = nil, members: Int = 0) {
        self.name = name
        self.title = title
        self.icon = icon
        self.members = members
    }
}

/// 小组详情头部。
public struct GroupBo: Sendable, Equatable, Hashable {
    public let summary: GroupSummaryBo
    public let description: String
    public let topics: Int
    public let createdAtMillis: Int64
    public let joined: Bool

    public init(
        summary: GroupSummaryBo,
        description: String = "",
        topics: Int = 0,
        createdAtMillis: Int64 = 0,
        joined: Bool = false
    ) {
        self.summary = summary
        self.description = description
        self.topics = topics
        self.createdAtMillis = createdAtMillis
        self.joined = joined
    }
}

/// 置顶小组排在最前（按 `pinned` 顺序，最近置顶在前），其余我加入的小组按服务端顺序排列；已退出的置顶项不显示。
public func pinnedFirst(joined: [GroupSummaryBo], pinned: [String]) -> [GroupSummaryBo] {
    var byName: [String: GroupSummaryBo] = [:]
    byName.reserveCapacity(joined.count)
    for group in joined {
        byName[group.name] = group
    }
    var top: [GroupSummaryBo] = []
    var topNames = Set<String>()
    for name in pinned {
        if let found = byName[name], topNames.insert(name).inserted {
            top.append(found)
        }
    }
    let rest = joined.filter { !topNames.contains($0.name) }
    return top + rest
}

// MARK: - 社区帖子流（超展开 / 小组新帖 / 我的帖子）

/// 一帖挂在哪里（决定来源文案与缺省作者时的左列图像）。
public enum CommunityTopicSource: Sendable, Equatable, Hashable {
    case group(GroupSummaryBo)
    case subject(TopicSubjectBo)
    case mono(type: MonoType, imageURL: String?)
}

/// 社区帖子流里的单条帖子（列表 key 按种类前缀防跨类型 ID 撞车）。
public struct CommunityTopicBo: Identifiable, Sendable, Equatable, Hashable {
    public var id: String { key }
    public let key: String
    public let webURL: String
    public let title: String
    public let episode: EpisodeBo?
    public let source: CommunityTopicSource?
    public let author: UserBo?
    public let replies: Int
    public let updatedAtMillis: Int64

    public init(
        key: String,
        webURL: String,
        title: String,
        episode: EpisodeBo? = nil,
        source: CommunityTopicSource? = nil,
        author: UserBo? = nil,
        replies: Int = 0,
        updatedAtMillis: Int64 = 0
    ) {
        self.key = key
        self.webURL = webURL
        self.title = title
        self.episode = episode
        self.source = source
        self.author = author
        self.replies = replies
        self.updatedAtMillis = updatedAtMillis
    }
}

/// 超展开分类。
public enum RakuenFilter: String, Sendable, Equatable, Hashable, CaseIterable {
    case all
    case group
    case subject
    case episode
    case character
    case person
}

/// 小组帖子范围。
public enum GroupTopicScope: String, Sendable, Equatable, Hashable, CaseIterable {
    case all
    case joined
    case created
    case replied
}

/// 「我加入的小组新帖」k 路归并中的单路状态。
public struct GroupTopicRun: Sendable, Equatable, Hashable {
    public let group: GroupSummaryBo
    public let buffered: [CommunityTopicBo]
    public let nextOffset: Int?

    public init(group: GroupSummaryBo, buffered: [CommunityTopicBo] = [], nextOffset: Int? = 0) {
        self.group = group
        self.buffered = buffered
        self.nextOffset = nextOffset
    }
}

/// 小组新帖分页游标（全站流按 `offset`，我加入的小组流按各路 `runs`，并跨页保留已返回帖子的 `seenKeys` 防顶帖重复）。
public struct GroupFeedCursor: Sendable, Equatable, Hashable {
    public let offset: Int
    public let runs: [GroupTopicRun]?
    public let seenKeys: Set<String>

    public static let start = GroupFeedCursor(offset: 0, runs: nil, seenKeys: [])

    public init(offset: Int = 0, runs: [GroupTopicRun]? = nil, seenKeys: Set<String> = []) {
        self.offset = offset
        self.runs = runs
        self.seenKeys = seenKeys
    }
}

/// 一页小组新帖结果及回退范围 / 失败路数统计。
public struct GroupFeedPage: Sendable, Equatable {
    public let scope: GroupTopicScope
    public let items: [CommunityTopicBo]
    public let next: GroupFeedCursor?
    public let failedRuns: Int

    public init(
        scope: GroupTopicScope,
        items: [CommunityTopicBo],
        next: GroupFeedCursor?,
        failedRuns: Int = 0
    ) {
        self.scope = scope
        self.items = items
        self.next = next
        self.failedRuns = failedRuns
    }
}

public func groupOf(_ topic: CommunityTopicBo) -> GroupSummaryBo? {
    if case .group(let group) = topic.source {
        return group
    }
    return nil
}

/// 社区主信息流过滤本机屏蔽的小组。
public func withoutMutedGroups(_ topics: [CommunityTopicBo], muted: Set<String>) -> [CommunityTopicBo] {
    guard !muted.isEmpty else { return topics }
    return topics.filter { topic in
        guard let name = groupOf(topic)?.name else { return true }
        return !muted.contains(name)
    }
}

/// 「我加入的小组新帖」按实时加入名单过滤（名单未到达为 `nil` 时不过滤）。
public func onlyJoinedGroups(_ topics: [CommunityTopicBo], joined: Set<String>?) -> [CommunityTopicBo] {
    guard let joined else { return topics }
    return topics.filter { topic in
        guard let name = groupOf(topic)?.name else { return false }
        return joined.contains(name)
    }
}

/// 实时加入名单清空或新增小组时需重取整个加入流以建立新路。
public func groupFeedNeedsReload(
    scope: GroupTopicScope?,
    previous: Set<String>?,
    joined: Set<String>?
) -> Bool {
    if scope == .joined, let joined, joined.isEmpty {
        return true
    }
    if let previous, let joined, !joined.isSubset(of: previous) {
        return true
    }
    return false
}

// MARK: - 话题详情与楼层阅读视图

public enum TopicParent: Sendable, Equatable, Hashable {
    case subject(TopicSubjectBo)
    case group(GroupSummaryBo)
}

/// 话题详情（作品讨论版与小组共用，服务端一次返回全部楼层）。
public struct TopicDetailBo: Identifiable, Sendable, Equatable, Hashable {
    public let id: Int
    public let title: String
    public let parent: TopicParent
    public let creatorId: Int
    public let replyCount: Int
    public let createdAtMillis: Int64
    public let threads: [CommentThreadBo]

    public init(
        id: Int,
        title: String,
        parent: TopicParent,
        creatorId: Int,
        replyCount: Int,
        createdAtMillis: Int64,
        threads: [CommentThreadBo]
    ) {
        self.id = id
        self.title = title
        self.parent = parent
        self.creatorId = creatorId
        self.replyCount = replyCount
        self.createdAtMillis = createdAtMillis
        self.threads = threads
    }
}

/// 楼层排序（话题、日志留言、目录留言共用）。
public enum TopicSort: String, Sendable, Equatable, Hashable, CaseIterable {
    case floor
    case hot
    case latest
}

/// 带原始 1-based 楼层号的楼层串。
public struct TopicFloor: Sendable, Equatable, Hashable {
    public let number: Int
    public let thread: CommentThreadBo

    public init(number: Int, thread: CommentThreadBo) {
        self.number = number
        self.thread = thread
    }
}

/// 楼层热度：主楼贴贴总数 + 楼中楼条数 × 2；已删除楼层恒为 -1 沉底。
public func topicFloorHeat(_ thread: CommentThreadBo) -> Int {
    if thread.anchor.state == .deleted {
        return -1
    }
    let reactionCount = thread.anchor.reactions.reduce(0) { $0 + $1.count }
    return reactionCount + thread.replies.count * 2
}

/// 楼层筛选与排序唯一真源（保留原始楼层号；`firstIsPost` 时 #1 楼固定置顶且仅过滤其中的绝交楼中楼）。
public func topicFloors(
    threads: [CommentThreadBo],
    sort: TopicSort,
    opOnly: Bool,
    opCreatorId: Int?,
    firstIsPost: Bool = true,
    blocked: BlockedUsers = .none
) -> [TopicFloor] {
    let numbered = threads.enumerated().map { TopicFloor(number: $0.offset + 1, thread: $0.element) }
    let head: [TopicFloor]
    if firstIsPost, let first = numbered.first {
        head = [TopicFloor(number: first.number, thread: first.thread.withoutBlockedReplies(blocked: blocked))]
    } else {
        head = []
    }
    let rest: [TopicFloor] = numbered.dropFirst(head.count).compactMap { floor in
        guard let visible = floor.thread.visibleThread(blocked: blocked) else {
            return nil
        }
        if opOnly, let opCreatorId {
            let hasOp = visible.anchor.state != .deleted && (
                visible.anchor.creatorId == opCreatorId ||
                visible.replies.contains { $0.creatorId == opCreatorId }
            )
            guard hasOp else { return nil }
        }
        return TopicFloor(number: floor.number, thread: visible)
    }
    let sorted: [TopicFloor]
    switch sort {
    case .floor:
        sorted = rest
    case .hot:
        sorted = rest.enumerated()
            .sorted { lhs, rhs in
                let lh = topicFloorHeat(lhs.element.thread)
                let rh = topicFloorHeat(rhs.element.thread)
                return lh != rh ? lh > rh : lhs.offset < rhs.offset
            }
            .map(\.element)
    case .latest:
        sorted = Array(rest.reversed())
    }
    return head + sorted
}

/// 一次建表：楼层 ID（主楼与楼中楼）→ 在当前展示数组中的下标。
public func floorIndexByPost(_ floors: [TopicFloor]) -> [Int: Int] {
    var map: [Int: Int] = [:]
    map.reserveCapacity(floors.count * 2)
    for (index, floor) in floors.enumerated() {
        map[floor.thread.anchor.id] = index
        for reply in floor.thread.replies {
            map[reply.id] = index
        }
    }
    return map
}

/// 楼层阅读派生视图（绝交名单首帧未到达时 `floors` 为空，避免闪现被绝交楼层）。
public struct FloorReading: Sendable, Equatable {
    public let threads: [CommentThreadBo]
    public let allQuoteTargets: [Int: Int]
    public let opCreatorId: Int?
    public let firstIsPost: Bool
    public let sort: TopicSort
    public let opOnly: Bool
    public let blocked: BlockedUsers?

    public let floors: [TopicFloor]
    public let post: TopicFloor?
    public let replies: [TopicFloor]
    public let floorIndexByPostMap: [Int: Int]
    public let quoteTargets: [Int: Int]

    public init(
        threads: [CommentThreadBo] = [],
        allQuoteTargets: [Int: Int] = [:],
        opCreatorId: Int? = nil,
        firstIsPost: Bool = true,
        sort: TopicSort = .floor,
        opOnly: Bool = false,
        blocked: BlockedUsers? = nil
    ) {
        self.threads = threads
        self.allQuoteTargets = allQuoteTargets
        self.opCreatorId = opCreatorId
        self.firstIsPost = firstIsPost
        self.sort = sort
        self.opOnly = opOnly
        self.blocked = blocked

        let computedFloors = blocked.map {
            topicFloors(
                threads: threads,
                sort: sort,
                opOnly: opOnly,
                opCreatorId: opCreatorId,
                firstIsPost: firstIsPost,
                blocked: $0
            )
        } ?? []
        self.floors = computedFloors
        self.post = firstIsPost ? computedFloors.first : nil
        self.replies = self.post != nil ? Array(computedFloors.dropFirst()) : computedFloors
        let indexMap = floorIndexByPost(computedFloors)
        self.floorIndexByPostMap = indexMap
        self.quoteTargets = allQuoteTargets.filter { indexMap[$0.value] != nil }
    }
}

/// 从楼层串提取引用反查输入（全仓唯一真源，避免各阅读器 ViewModel 重复拼装）。
public func quotablePostsOf(_ threads: [CommentThreadBo]) -> [QuotablePost] {
    var result: [QuotablePost] = []
    result.reserveCapacity(threads.count * 2)
    for thread in threads {
        let threadId = thread.anchor.id
        result.append(
            QuotablePost(
                id: thread.anchor.id,
                threadId: threadId,
                author: userDisplayNameOf(
                    username: thread.anchor.creatorUsername,
                    nickname: thread.anchor.creatorNickname,
                    uid: thread.anchor.creatorId
                ),
                content: thread.anchor.content
            )
        )
        for item in thread.replies {
            result.append(
                QuotablePost(
                    id: item.id,
                    threadId: threadId,
                    author: userDisplayNameOf(
                        username: item.creatorUsername,
                        nickname: item.creatorNickname,
                        uid: item.creatorId
                    ),
                    content: item.content
                )
            )
        }
    }
    return result
}

/// `FloorReading` 两级增量缓存（全仓阅读器共享唯一真源）：
/// - 仅当帖子楼层 ID / 作者 / 正文发生变化时重算 `resolveQuoteTargets`（排序、只看楼主、绝交名单或贴贴计数变更直接复用既有引用表）；
/// - 仅当楼层列表、楼主 ID、排序、筛选或绝交名单实际变化时重建 `FloorReading` 并返回 `true`，杜绝打字或弹窗开关期间在视图 `body` 内重复跑全帖正则与 Trie。
public struct FloorReadingCache: Sendable, Equatable {
    private var cachedQuotablePosts: [QuotablePost] = []
    private var cachedAllQuoteTargets: [Int: Int] = [:]
    private var cachedThreads: [CommentThreadBo] = []
    private var cachedOpCreatorId: Int?
    private let firstIsPost: Bool
    private var cachedSort: TopicSort = .floor
    private var cachedOpOnly = false
    private var cachedBlocked: BlockedUsers?
    private var hasBuilt = false

    public private(set) var reading: FloorReading

    public init(firstIsPost: Bool) {
        self.firstIsPost = firstIsPost
        self.reading = FloorReading(
            threads: [],
            allQuoteTargets: [:],
            opCreatorId: nil,
            firstIsPost: firstIsPost,
            sort: .floor,
            opOnly: false,
            blocked: nil
        )
    }

    @discardableResult
    public mutating func update(
        threads: [CommentThreadBo],
        opCreatorId: Int? = nil,
        sort: TopicSort,
        opOnly: Bool = false,
        blocked: BlockedUsers?
    ) -> Bool {
        let nextQuotablePosts = quotablePostsOf(threads)
        let quotableChanged = !hasBuilt || cachedQuotablePosts != nextQuotablePosts
        if quotableChanged {
            cachedQuotablePosts = nextQuotablePosts
            cachedAllQuoteTargets = resolveQuoteTargets(nextQuotablePosts)
        }
        let needsReadingRebuild = !hasBuilt
            || quotableChanged
            || cachedThreads != threads
            || cachedOpCreatorId != opCreatorId
            || cachedSort != sort
            || cachedOpOnly != opOnly
            || cachedBlocked != blocked
        guard needsReadingRebuild else { return false }

        cachedThreads = threads
        cachedOpCreatorId = opCreatorId
        cachedSort = sort
        cachedOpOnly = opOnly
        cachedBlocked = blocked
        hasBuilt = true
        reading = FloorReading(
            threads: threads,
            allQuoteTargets: cachedAllQuoteTargets,
            opCreatorId: opCreatorId,
            firstIsPost: firstIsPost,
            sort: sort,
            opOnly: opOnly,
            blocked: blocked
        )
        return true
    }
}

// MARK: - 编辑器草稿

/// 编辑器草稿种类。
public enum PostDraftKind: String, Sendable, Equatable, Hashable, CaseIterable {
    case timeline = "TIMELINE"
    case groupTopic = "GROUP_TOPIC"
    case timelineReply = "TIMELINE_REPLY"
    case commentReply = "COMMENT_REPLY"
    case pm = "PM"
}

/// 非话题回复类草稿（发动态、小组新帖、动态回复、对象评论区回复、写短信）。
public struct PostDraft: Sendable, Equatable, Hashable {
    public let kind: PostDraftKind
    public let key: String
    public let title: String
    public let text: String
    public let updatedAtMillis: Int64

    public init(
        kind: PostDraftKind,
        key: String,
        title: String = "",
        text: String,
        updatedAtMillis: Int64
    ) {
        self.kind = kind
        self.key = key
        self.title = title
        self.text = text
        self.updatedAtMillis = updatedAtMillis
    }
}

/// 话题回复草稿（作品讨论版 / 小组话题，按 `(accountId, topicType, topicId, postId)` 唯一存储）。
public struct TopicReplyDraft: Sendable, Equatable, Hashable {
    public let topicType: TopicType
    public let topicId: Int
    public let topicTitle: String
    public let postId: Int
    public let replyTo: Int
    public let floor: String?
    public let quoteAuthor: String?
    public let quoteExcerpt: String?
    public let quote: String?
    public let text: String
    public let updatedAtMillis: Int64

    public init(
        topicType: TopicType,
        topicId: Int,
        topicTitle: String,
        postId: Int,
        replyTo: Int,
        floor: String? = nil,
        quoteAuthor: String? = nil,
        quoteExcerpt: String? = nil,
        quote: String? = nil,
        text: String,
        updatedAtMillis: Int64
    ) {
        self.topicType = topicType
        self.topicId = topicId
        self.topicTitle = topicTitle
        self.postId = postId
        self.replyTo = replyTo
        self.floor = floor
        self.quoteAuthor = quoteAuthor
        self.quoteExcerpt = quoteExcerpt
        self.quote = quote
        self.text = text
        self.updatedAtMillis = updatedAtMillis
    }
}
