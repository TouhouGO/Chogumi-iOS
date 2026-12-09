import Foundation

/// 时间线拉取范围。
public enum TimelineMode: String, Sendable, Equatable, Hashable, CaseIterable {
    case friends
    case all
    case user

    /// 好友动态里每条作者均为关注对象，界面无需在名字旁重复标「好友」。
    public var onlyFriends: Bool {
        self == .friends
    }
}

/// 时间线查询键。
public struct TimelineQuery: Sendable, Equatable, Hashable {
    public let mode: TimelineMode
    public let username: String?

    public init(mode: TimelineMode = .friends, username: String? = nil) {
        self.mode = mode
        self.username = username
    }
}

/// 服务端时间线大类（`cat`）；未识别编号在 `timelineCategoryOf(_:)` 返回 `nil`。
public enum TimelineCategory: Int, Sendable, Equatable, Hashable, CaseIterable {
    case daily = 1
    case wiki = 2
    case collect = 3
    case progress = 4
    case status = 5
    case blog = 6
    case index = 7
    case mono = 8
    /// 天窗：服务端不提供内容。
    case skylight = 9
}

public func timelineCategoryOf(_ cat: Int) -> TimelineCategory? {
    TimelineCategory(rawValue: cat)
}

/// 单条时间线吐槽字数上限（服务端在 HTML 转义后校验）。
public let timelineTextLimit = 380

/// 时间线目标附带的结构化统计片段（只携带数据值，文案由 `ChogumiUI` 拼接）。
public enum TimelineSegmentBo: Sendable, Equatable, Hashable {
    case groupMembers(count: Int)
    case indexTotal(count: Int)
    /// 批量收视进度：`epsTotal` / `volsTotal` 保留字符串以兼容历史 `??` 缺失值。
    case progressBatch(epsTotal: String, epsUpdate: Int?, volsTotal: String, volsUpdate: Int?)
    case episodeProgress(sort: Double, name: String)

    /// 批量进度中话数与卷数均未推进（<= 0）时返回 `true`。
    public var hasNoProgress: Bool {
        switch self {
        case .progressBatch(_, let epsUpdate, _, let volsUpdate):
            (epsUpdate ?? 0) <= 0 && (volsUpdate ?? 0) <= 0
        default:
            false
        }
    }
}

/// 时间线动态关联的展示目标（仅承载服务端数据与地址，不拼界面文案）。
public struct TimelineTargetBo: Sendable, Equatable, Hashable {
    public let title: String
    public let url: String
    public let subject: SubjectBo?
    public let description: String
    public let rating: Double?
    public let segments: [TimelineSegmentBo]
    public let imageURL: String?

    public init(
        title: String,
        url: String,
        subject: SubjectBo? = nil,
        description: String = "",
        rating: Double? = nil,
        segments: [TimelineSegmentBo] = [],
        imageURL: String? = nil
    ) {
        self.title = title
        self.url = url
        self.subject = subject
        self.description = description
        self.rating = rating
        self.segments = segments
        self.imageURL = imageURL
    }
}

/// 动态贴贴归属目标：说说挂在动态本体，带短评的单条收藏挂在收藏记录上。
public enum TimelineReactionTarget: Sendable, Equatable, Hashable {
    case status
    case collect(subjectId: Int, collectId: Int)

    /// 此目标允许贴的表情列表（顺序与服务端一致）。
    public var palette: [Int] {
        switch self {
        case .status:
            commonReactions
        case .collect(let subjectId, _):
            reactionsOf(surface: .subjectComments(subjectId: subjectId))
        }
    }
}

/// 单条时间线动态领域模型（`createdAtMillis` 均为 epoch 毫秒）。
public struct TimelineItemBo: Identifiable, Sendable, Equatable, Hashable {
    public let id: Int64
    public let uid: Int
    public let user: UserBo?
    public let cat: Int
    public let type: Int
    public let createdAtMillis: Int64
    public let text: String
    public let targets: [TimelineTargetBo]
    public let reactions: [CommentReactionBo]
    public let replies: Int
    public let reactionTarget: TimelineReactionTarget?
    public let batch: Bool
    public let isOwn: Bool

    public init(
        id: Int64,
        uid: Int,
        user: UserBo?,
        cat: Int,
        type: Int,
        createdAtMillis: Int64,
        text: String,
        targets: [TimelineTargetBo] = [],
        reactions: [CommentReactionBo] = [],
        replies: Int = 0,
        reactionTarget: TimelineReactionTarget? = nil,
        batch: Bool = false,
        isOwn: Bool = false
    ) {
        self.id = id
        self.uid = uid
        self.user = user
        self.cat = cat
        self.type = type
        self.createdAtMillis = createdAtMillis
        self.text = text
        self.targets = targets
        self.reactions = reactions
        self.replies = replies
        self.reactionTarget = reactionTarget
        self.batch = batch
        self.isOwn = isOwn
    }
}

/// 动态卡片展示的贴贴：过滤零票并按票数降序排列（同票保序）。
public func reactionsShownOf(_ item: TimelineItemBo) -> [CommentReactionBo] {
    item.reactions
        .enumerated()
        .filter { $0.element.count > 0 }
        .sorted { lhs, rhs in
            if lhs.element.count != rhs.element.count {
                return lhs.element.count > rhs.element.count
            }
            return lhs.offset < rhs.offset
        }
        .map(\.element)
}
