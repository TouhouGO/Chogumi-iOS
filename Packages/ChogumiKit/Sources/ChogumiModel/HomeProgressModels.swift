import Foundation

/// 首页「进度」区块条目（对应 `/p1/home` 的 `progress[]`；收藏状态与实时话/卷数统一从收藏表读取）。
public struct HomeProgressItemBo: Identifiable, Sendable, Equatable, Hashable {
    public var id: Int { subject.id }
    public let subject: SubjectBo
    /// 章节元数据：`/p1/home` 窗口完整时直接采用，否则由全量章节回填。
    public let eps: [EpisodeBo]
    /// 首页快照里的收藏更新时间（epoch 毫秒），用作「继续」排序与待看后备时间，避免点击 EP 按钮时列表跳位。
    public let updatedAtMillis: Int64

    public init(subject: SubjectBo, eps: [EpisodeBo], updatedAtMillis: Int64) {
        self.subject = subject
        self.eps = eps
        self.updatedAtMillis = updatedAtMillis
    }
}

/// 好友条目收藏动态（`GET /p1/me/friends/subject-collections`）。
public struct FriendActivityBo: Sendable, Equatable, Hashable {
    public let userId: Int
    public let username: String
    public let nickname: String
    public let avatarURL: String?
    public let subject: SubjectBo
    public let collectionType: CollectionType
    public let updatedAtMillis: Int64

    public init(
        userId: Int,
        username: String,
        nickname: String,
        avatarURL: String?,
        subject: SubjectBo,
        collectionType: CollectionType,
        updatedAtMillis: Int64
    ) {
        self.userId = userId
        self.username = username
        self.nickname = nickname
        self.avatarURL = avatarURL
        self.subject = subject
        self.collectionType = collectionType
        self.updatedAtMillis = updatedAtMillis
    }
}

public struct FriendUserBo: Identifiable, Sendable, Equatable, Hashable {
    public var id: Int { userId }
    public let userId: Int
    public let username: String
    public let nickname: String
    public let avatarURL: String?

    public init(userId: Int, username: String, nickname: String, avatarURL: String?) {
        self.userId = userId
        self.username = username
        self.nickname = nickname
        self.avatarURL = avatarURL
    }
}

/// 首页「好友在看」按作品聚合后的展示项。
public struct FriendSubjectGroupBo: Identifiable, Sendable, Equatable, Hashable {
    public var id: Int { subject.id }
    public let subject: SubjectBo
    public let latestCollectionType: CollectionType
    public let latestUpdatedAtMillis: Int64
    public let friends: [FriendUserBo]

    public init(
        subject: SubjectBo,
        latestCollectionType: CollectionType,
        latestUpdatedAtMillis: Int64,
        friends: [FriendUserBo]
    ) {
        self.subject = subject
        self.latestCollectionType = latestCollectionType
        self.latestUpdatedAtMillis = latestUpdatedAtMillis
        self.friends = friends
    }
}

/// 好友在看动态只纳入最近 7 天内。
public let friendsActivityWindowMillis: Int64 = 7 * 24 * 60 * 60 * 1000

/// 好友在看动态聚合纯函数：
/// 1. 只保留 `updatedAtMillis >= nowMillis - 7d`（允许略大于 `nowMillis` 的服务端时钟偏差）；
/// 2. 按 `subject.id` 聚合，组内好友按时间倒序去重；
/// 3. 组间按 `latestUpdatedAtMillis` 倒序；动词状态取最新一条的 `collectionType`。
public func aggregateFriendsActivities(
    _ activities: [FriendActivityBo],
    nowMillis: Int64
) -> [FriendSubjectGroupBo] {
    let cutoff = nowMillis - friendsActivityWindowMillis
    let recent = activities.filter { $0.updatedAtMillis >= cutoff }
    let grouped = Dictionary(grouping: recent, by: \.subject.id)
    return grouped.values.compactMap { bucket in
        let sorted = bucket.sorted { lhs, rhs in
            if lhs.updatedAtMillis != rhs.updatedAtMillis {
                return lhs.updatedAtMillis > rhs.updatedAtMillis
            }
            return lhs.userId < rhs.userId
        }
        guard let latest = sorted.first else { return nil }
        var seenUsers = Set<Int>()
        var friends: [FriendUserBo] = []
        for activity in sorted where seenUsers.insert(activity.userId).inserted {
            friends.append(
                FriendUserBo(
                    userId: activity.userId,
                    username: activity.username,
                    nickname: activity.nickname,
                    avatarURL: activity.avatarURL
                )
            )
        }
        return FriendSubjectGroupBo(
            subject: latest.subject,
            latestCollectionType: latest.collectionType,
            latestUpdatedAtMillis: latest.updatedAtMillis,
            friends: friends
        )
    }.sorted { lhs, rhs in
        if lhs.latestUpdatedAtMillis != rhs.latestUpdatedAtMillis {
            return lhs.latestUpdatedAtMillis > rhs.latestUpdatedAtMillis
        }
        return lhs.subject.id < rhs.subject.id
    }
}
