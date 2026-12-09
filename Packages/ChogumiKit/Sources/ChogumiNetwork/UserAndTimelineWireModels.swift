import Foundation

// MARK: - p1 用户完整资料、关注列表、黑名单与举报

public struct P1UserIndexStatsDTO: Decodable, Sendable, Equatable {
    public let create: Int
    public let collect: Int

    private enum CodingKeys: String, CodingKey {
        case create, collect
    }

    public init(create: Int = 0, collect: Int = 0) {
        self.create = create
        self.collect = collect
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.create = try container.decodeIfPresent(Int.self, forKey: .create) ?? 0
        self.collect = try container.decodeIfPresent(Int.self, forKey: .collect) ?? 0
    }
}

public struct P1UserMonoStatsDTO: Decodable, Sendable, Equatable {
    public let character: Int
    public let person: Int

    private enum CodingKeys: String, CodingKey {
        case character, person
    }

    public init(character: Int = 0, person: Int = 0) {
        self.character = character
        self.person = person
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.character = try container.decodeIfPresent(Int.self, forKey: .character) ?? 0
        self.person = try container.decodeIfPresent(Int.self, forKey: .person) ?? 0
    }
}

public struct P1UserStatsDTO: Decodable, Sendable, Equatable {
    public let subject: [String: [String: Int]]
    public let mono: P1UserMonoStatsDTO
    public let blog: Int
    public let friend: Int
    public let group: Int
    public let index: P1UserIndexStatsDTO

    private enum CodingKeys: String, CodingKey {
        case subject, mono, blog, friend, group, index
    }

    public init(
        subject: [String: [String: Int]] = [:],
        mono: P1UserMonoStatsDTO = P1UserMonoStatsDTO(),
        blog: Int = 0,
        friend: Int = 0,
        group: Int = 0,
        index: P1UserIndexStatsDTO = P1UserIndexStatsDTO()
    ) {
        self.subject = subject
        self.mono = mono
        self.blog = blog
        self.friend = friend
        self.group = group
        self.index = index
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.subject = try container.decodeIfPresent([String: [String: Int]].self, forKey: .subject) ?? [:]
        self.mono = try container.decodeIfPresent(P1UserMonoStatsDTO.self, forKey: .mono) ?? P1UserMonoStatsDTO()
        self.blog = try container.decodeIfPresent(Int.self, forKey: .blog) ?? 0
        self.friend = try container.decodeIfPresent(Int.self, forKey: .friend) ?? 0
        self.group = try container.decodeIfPresent(Int.self, forKey: .group) ?? 0
        self.index = try container.decodeIfPresent(P1UserIndexStatsDTO.self, forKey: .index) ?? P1UserIndexStatsDTO()
    }
}

public struct P1UserNetworkServiceDTO: Decodable, Sendable, Equatable {
    public let name: String
    public let title: String
    public let url: String
    public let color: String
    public let account: String

    private enum CodingKeys: String, CodingKey {
        case name, title, url, color, account
    }

    public init(name: String = "", title: String = "", url: String = "", color: String = "", account: String = "") {
        self.name = name
        self.title = title
        self.url = url
        self.color = color
        self.account = account
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        self.title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        self.url = try container.decodeIfPresent(String.self, forKey: .url) ?? ""
        self.color = try container.decodeIfPresent(String.self, forKey: .color) ?? ""
        self.account = try container.decodeIfPresent(String.self, forKey: .account) ?? ""
    }
}

public struct P1UserHomepageDTO: Decodable, Sendable, Equatable {
    public let left: [String]
    public let right: [String]

    private enum CodingKeys: String, CodingKey {
        case left, right
    }

    public init(left: [String] = [], right: [String] = []) {
        self.left = left
        self.right = right
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.left = try container.decodeIfPresent([String].self, forKey: .left) ?? []
        self.right = try container.decodeIfPresent([String].self, forKey: .right) ?? []
    }
}

/// `GET /p1/users/{username}` 完整资料响应。
public struct P1FullUserDTO: Decodable, Sendable, Equatable {
    public let id: Int
    public let username: String
    public let nickname: String
    public let avatar: P1AvatarDTO
    public let group: Int
    public let joinedAt: Int64
    public let sign: String
    public let site: String
    public let location: String
    public let bio: String
    public let networkServices: [P1UserNetworkServiceDTO]
    public let homepage: P1UserHomepageDTO
    public let stats: P1UserStatsDTO
    public let isFriend: Bool

    private enum CodingKeys: String, CodingKey {
        case id, username, nickname, avatar, group, joinedAt, sign, site, location, bio
        case networkServices, homepage, stats, isFriend
    }

    public init(
        id: Int,
        username: String,
        nickname: String,
        avatar: P1AvatarDTO = P1AvatarDTO(),
        group: Int = 10,
        joinedAt: Int64 = 0,
        sign: String = "",
        site: String = "",
        location: String = "",
        bio: String = "",
        networkServices: [P1UserNetworkServiceDTO] = [],
        homepage: P1UserHomepageDTO = P1UserHomepageDTO(),
        stats: P1UserStatsDTO = P1UserStatsDTO(),
        isFriend: Bool = false
    ) {
        self.id = id
        self.username = username
        self.nickname = nickname
        self.avatar = avatar
        self.group = group
        self.joinedAt = joinedAt
        self.sign = sign
        self.site = site
        self.location = location
        self.bio = bio
        self.networkServices = networkServices
        self.homepage = homepage
        self.stats = stats
        self.isFriend = isFriend
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(Int.self, forKey: .id)
        if let strUsername = try? container.decodeIfPresent(String.self, forKey: .username) {
            self.username = strUsername
        } else if let intUsername = try? container.decodeIfPresent(Int64.self, forKey: .username) {
            self.username = String(intUsername)
        } else {
            self.username = String(self.id)
        }
        self.nickname = try container.decodeIfPresent(String.self, forKey: .nickname) ?? ""
        self.avatar = try container.decodeIfPresent(P1AvatarDTO.self, forKey: .avatar) ?? P1AvatarDTO()
        self.group = try container.decodeIfPresent(Int.self, forKey: .group) ?? 10
        self.joinedAt = try container.decodeIfPresent(Int64.self, forKey: .joinedAt) ?? 0
        self.sign = try container.decodeIfPresent(String.self, forKey: .sign) ?? ""
        self.site = try container.decodeIfPresent(String.self, forKey: .site) ?? ""
        self.location = try container.decodeIfPresent(String.self, forKey: .location) ?? ""
        self.bio = try container.decodeIfPresent(String.self, forKey: .bio) ?? ""
        self.networkServices = try container.decodeIfPresent([P1UserNetworkServiceDTO].self, forKey: .networkServices) ?? []
        self.homepage = try container.decodeIfPresent(P1UserHomepageDTO.self, forKey: .homepage) ?? P1UserHomepageDTO()
        self.stats = try container.decodeIfPresent(P1UserStatsDTO.self, forKey: .stats) ?? P1UserStatsDTO()
        self.isFriend = try container.decodeIfPresent(Bool.self, forKey: .isFriend) ?? false
    }
}

/// 关注/粉丝分页列表项（`SlimUser`，不含 `site`/`location`/`bio`/`stats`）。
public struct P1SlimUserDTO: Decodable, Sendable, Equatable {
    public let id: Int
    public let username: String
    public let nickname: String
    public let avatar: P1AvatarDTO
    public let group: Int
    public let joinedAt: Int64
    public let sign: String
    public let isFriend: Bool

    private enum CodingKeys: String, CodingKey {
        case id, username, nickname, avatar, group, joinedAt, sign, isFriend
    }

    public init(
        id: Int,
        username: String,
        nickname: String,
        avatar: P1AvatarDTO = P1AvatarDTO(),
        group: Int = 10,
        joinedAt: Int64 = 0,
        sign: String = "",
        isFriend: Bool = false
    ) {
        self.id = id
        self.username = username
        self.nickname = nickname
        self.avatar = avatar
        self.group = group
        self.joinedAt = joinedAt
        self.sign = sign
        self.isFriend = isFriend
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(Int.self, forKey: .id)
        if let strUsername = try? container.decodeIfPresent(String.self, forKey: .username) {
            self.username = strUsername
        } else if let intUsername = try? container.decodeIfPresent(Int64.self, forKey: .username) {
            self.username = String(intUsername)
        } else {
            self.username = String(self.id)
        }
        self.nickname = try container.decodeIfPresent(String.self, forKey: .nickname) ?? ""
        self.avatar = try container.decodeIfPresent(P1AvatarDTO.self, forKey: .avatar) ?? P1AvatarDTO()
        self.group = try container.decodeIfPresent(Int.self, forKey: .group) ?? 10
        self.joinedAt = try container.decodeIfPresent(Int64.self, forKey: .joinedAt) ?? 0
        self.sign = try container.decodeIfPresent(String.self, forKey: .sign) ?? ""
        self.isFriend = try container.decodeIfPresent(Bool.self, forKey: .isFriend) ?? false
    }
}

public struct P1BlockListDTO: Decodable, Sendable, Equatable {
    public let blocklist: [Int]

    private enum CodingKeys: String, CodingKey {
        case blocklist
    }

    public init(blocklist: [Int] = []) {
        self.blocklist = blocklist
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.blocklist = try container.decodeIfPresent([Int].self, forKey: .blocklist) ?? []
    }
}

public struct P1CreateReportRequestDTO: Encodable, Sendable, Equatable {
    public let type: Int
    public let id: Int
    public let value: Int
    public let comment: String?

    public init(type: Int, id: Int, value: Int, comment: String? = nil) {
        self.type = type
        self.id = id
        self.value = value
        self.comment = comment
    }
}

public struct P1MessageDTO: Decodable, Sendable, Equatable {
    public let message: String

    private enum CodingKeys: String, CodingKey {
        case message
    }

    public init(message: String = "") {
        self.message = message
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.message = try container.decodeIfPresent(String.self, forKey: .message) ?? ""
    }
}

/// `GET /p1/blogs/{entryID}` 日志详情响应。
public struct P1BlogEntryDTO: Decodable, Sendable, Equatable {
    public let id: Int
    public let type: Int
    public let uid: Int
    public let user: P1UserDTO
    public let title: String
    public let icon: String
    public let content: String
    public let tags: [String]
    public let views: Int
    public let replies: Int
    public let createdAt: Int64
    public let updatedAt: Int64
    public let noreply: Int
    public let related: Int
    public let isPublic: Bool

    private enum CodingKeys: String, CodingKey {
        case id, type, uid, user, title, icon, content, tags, views, replies, createdAt, updatedAt, noreply, related
        case isPublic = "public"
    }

    public init(
        id: Int,
        type: Int = 0,
        uid: Int,
        user: P1UserDTO,
        title: String,
        icon: String = "",
        content: String,
        tags: [String] = [],
        views: Int = 0,
        replies: Int = 0,
        createdAt: Int64 = 0,
        updatedAt: Int64 = 0,
        noreply: Int = 0,
        related: Int = 0,
        isPublic: Bool = true
    ) {
        self.id = id
        self.type = type
        self.uid = uid
        self.user = user
        self.title = title
        self.icon = icon
        self.content = content
        self.tags = tags
        self.views = views
        self.replies = replies
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.noreply = noreply
        self.related = related
        self.isPublic = isPublic
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(Int.self, forKey: .id)
        self.type = try container.decodeIfPresent(Int.self, forKey: .type) ?? 0
        self.uid = try container.decode(Int.self, forKey: .uid)
        self.user = try container.decode(P1UserDTO.self, forKey: .user)
        self.title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        self.icon = try container.decodeIfPresent(String.self, forKey: .icon) ?? ""
        self.content = try container.decodeIfPresent(String.self, forKey: .content) ?? ""
        self.tags = try container.decodeIfPresent([String].self, forKey: .tags) ?? []
        self.views = try container.decodeIfPresent(Int.self, forKey: .views) ?? 0
        self.replies = try container.decodeIfPresent(Int.self, forKey: .replies) ?? 0
        self.createdAt = try container.decodeIfPresent(Int64.self, forKey: .createdAt) ?? 0
        self.updatedAt = try container.decodeIfPresent(Int64.self, forKey: .updatedAt) ?? 0
        self.noreply = try container.decodeIfPresent(Int.self, forKey: .noreply) ?? 0
        self.related = try container.decodeIfPresent(Int.self, forKey: .related) ?? 0
        self.isPublic = try container.decodeIfPresent(Bool.self, forKey: .isPublic) ?? true
    }
}

// MARK: - 隐私设置修改请求

public struct P1PrivacyPreferencesPatchDTO: Encodable, Sendable, Equatable {
    public let showNsfwSubject: Bool?

    public init(showNsfwSubject: Bool?) {
        self.showNsfwSubject = showNsfwSubject
    }
}

public struct P1PrivacyPatchDTO: Encodable, Sendable, Equatable {
    public let preferences: P1PrivacyPreferencesPatchDTO?

    public init(preferences: P1PrivacyPreferencesPatchDTO?) {
        self.preferences = preferences
    }
}

// MARK: - p1 时间线 DTO

public struct P1SlimGroupDTO: Decodable, Sendable, Equatable {
    public let id: Int
    public let name: String
    public let nsfw: Bool
    public let title: String
    public let icon: P1AvatarDTO
    public let creatorID: Int
    public let members: Int
    public let accessible: Bool
    public let createdAt: Int64

    private enum CodingKeys: String, CodingKey {
        case id, name, nsfw, title, icon, creatorID, members, accessible, createdAt
    }

    public init(
        id: Int,
        name: String,
        nsfw: Bool = false,
        title: String,
        icon: P1AvatarDTO = P1AvatarDTO(),
        creatorID: Int = 0,
        members: Int = 0,
        accessible: Bool = true,
        createdAt: Int64 = 0
    ) {
        self.id = id
        self.name = name
        self.nsfw = nsfw
        self.title = title
        self.icon = icon
        self.creatorID = creatorID
        self.members = members
        self.accessible = accessible
        self.createdAt = createdAt
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(Int.self, forKey: .id)
        self.name = try container.decode(String.self, forKey: .name)
        self.nsfw = try container.decodeIfPresent(Bool.self, forKey: .nsfw) ?? false
        self.title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        self.icon = try container.decodeIfPresent(P1AvatarDTO.self, forKey: .icon) ?? P1AvatarDTO()
        self.creatorID = try container.decodeIfPresent(Int.self, forKey: .creatorID) ?? 0
        self.members = try container.decodeIfPresent(Int.self, forKey: .members) ?? 0
        self.accessible = try container.decodeIfPresent(Bool.self, forKey: .accessible) ?? true
        self.createdAt = try container.decodeIfPresent(Int64.self, forKey: .createdAt) ?? 0
    }
}

public struct P1TimelineDailyDTO: Decodable, Sendable, Equatable {
    public let users: [P1UserDTO]?
    public let groups: [P1SlimGroupDTO]?

    public init(users: [P1UserDTO]? = nil, groups: [P1SlimGroupDTO]? = nil) {
        self.users = users
        self.groups = groups
    }
}

public struct P1TimelineWikiDTO: Decodable, Sendable, Equatable {
    public let subject: P1SlimSubjectDTO?

    public init(subject: P1SlimSubjectDTO? = nil) {
        self.subject = subject
    }
}

public struct P1TimelineSubjectDTO: Decodable, Sendable, Equatable {
    public let subject: P1SlimSubjectDTO
    public let comment: String
    public let rate: Double?
    public let collectID: Int?

    private enum CodingKeys: String, CodingKey {
        case subject, comment, rate, collectID
    }

    public init(subject: P1SlimSubjectDTO, comment: String = "", rate: Double? = nil, collectID: Int? = nil) {
        self.subject = subject
        self.comment = comment
        self.rate = rate
        self.collectID = collectID
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.subject = try container.decode(P1SlimSubjectDTO.self, forKey: .subject)
        self.comment = try container.decodeIfPresent(String.self, forKey: .comment) ?? ""
        self.rate = try container.decodeIfPresent(Double.self, forKey: .rate)
        self.collectID = try container.decodeIfPresent(Int.self, forKey: .collectID)
    }
}

public struct P1TimelineProgressBatchDTO: Decodable, Sendable, Equatable {
    public let epsTotal: String
    public let volsTotal: String
    public let subject: P1SlimSubjectDTO
    public let epsUpdate: Int?
    public let volsUpdate: Int?

    private enum CodingKeys: String, CodingKey {
        case epsTotal, volsTotal, subject, epsUpdate, volsUpdate
    }

    public init(
        epsTotal: String = "",
        volsTotal: String = "",
        subject: P1SlimSubjectDTO,
        epsUpdate: Int? = nil,
        volsUpdate: Int? = nil
    ) {
        self.epsTotal = epsTotal
        self.volsTotal = volsTotal
        self.subject = subject
        self.epsUpdate = epsUpdate
        self.volsUpdate = volsUpdate
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let strEps = try? container.decodeIfPresent(String.self, forKey: .epsTotal) {
            self.epsTotal = strEps
        } else if let intEps = try? container.decodeIfPresent(Int64.self, forKey: .epsTotal) {
            self.epsTotal = String(intEps)
        } else {
            self.epsTotal = ""
        }
        if let strVols = try? container.decodeIfPresent(String.self, forKey: .volsTotal) {
            self.volsTotal = strVols
        } else if let intVols = try? container.decodeIfPresent(Int64.self, forKey: .volsTotal) {
            self.volsTotal = String(intVols)
        } else {
            self.volsTotal = ""
        }
        self.subject = try container.decode(P1SlimSubjectDTO.self, forKey: .subject)
        self.epsUpdate = try container.decodeIfPresent(Int.self, forKey: .epsUpdate)
        self.volsUpdate = try container.decodeIfPresent(Int.self, forKey: .volsUpdate)
    }
}

public struct P1TimelineProgressSingleDTO: Decodable, Sendable, Equatable {
    public let episode: P1EpisodeDTO
    public let subject: P1SlimSubjectDTO

    public init(episode: P1EpisodeDTO, subject: P1SlimSubjectDTO) {
        self.episode = episode
        self.subject = subject
    }
}

public struct P1TimelineProgressDTO: Decodable, Sendable, Equatable {
    public let batch: P1TimelineProgressBatchDTO?
    public let single: P1TimelineProgressSingleDTO?

    public init(batch: P1TimelineProgressBatchDTO? = nil, single: P1TimelineProgressSingleDTO? = nil) {
        self.batch = batch
        self.single = single
    }
}

public struct P1TimelineNicknameDTO: Decodable, Sendable, Equatable {
    public let before: String
    public let after: String

    private enum CodingKeys: String, CodingKey {
        case before, after
    }

    public init(before: String = "", after: String = "") {
        self.before = before
        self.after = after
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.before = try container.decodeIfPresent(String.self, forKey: .before) ?? ""
        self.after = try container.decodeIfPresent(String.self, forKey: .after) ?? ""
    }
}

public struct P1TimelineStatusDTO: Decodable, Sendable, Equatable {
    public let sign: String?
    public let tsukkomi: String?
    public let nickname: P1TimelineNicknameDTO?

    public init(sign: String? = nil, tsukkomi: String? = nil, nickname: P1TimelineNicknameDTO? = nil) {
        self.sign = sign
        self.tsukkomi = tsukkomi
        self.nickname = nickname
    }
}

public struct P1TimelineMonoDTO: Decodable, Sendable, Equatable {
    public let characters: [P1SlimCharacterDTO]
    public let persons: [P1SlimPersonDTO]

    private enum CodingKeys: String, CodingKey {
        case characters, persons
    }

    public init(characters: [P1SlimCharacterDTO] = [], persons: [P1SlimPersonDTO] = []) {
        self.characters = characters
        self.persons = persons
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.characters = try container.decodeIfPresent([P1SlimCharacterDTO].self, forKey: .characters) ?? []
        self.persons = try container.decodeIfPresent([P1SlimPersonDTO].self, forKey: .persons) ?? []
    }
}

public struct P1TimelineMemoDTO: Decodable, Sendable, Equatable {
    public let daily: P1TimelineDailyDTO?
    public let wiki: P1TimelineWikiDTO?
    public let subject: [P1TimelineSubjectDTO]?
    public let progress: P1TimelineProgressDTO?
    public let status: P1TimelineStatusDTO?
    public let blog: P1SlimBlogEntryDTO?
    public let index: P1SlimIndexDTO?
    public let mono: P1TimelineMonoDTO?

    public init(
        daily: P1TimelineDailyDTO? = nil,
        wiki: P1TimelineWikiDTO? = nil,
        subject: [P1TimelineSubjectDTO]? = nil,
        progress: P1TimelineProgressDTO? = nil,
        status: P1TimelineStatusDTO? = nil,
        blog: P1SlimBlogEntryDTO? = nil,
        index: P1SlimIndexDTO? = nil,
        mono: P1TimelineMonoDTO? = nil
    ) {
        self.daily = daily
        self.wiki = wiki
        self.subject = subject
        self.progress = progress
        self.status = status
        self.blog = blog
        self.index = index
        self.mono = mono
    }
}

public struct P1TimelineSourceDTO: Decodable, Sendable, Equatable {
    public let name: String
    public let url: String?

    private enum CodingKeys: String, CodingKey {
        case name, url
    }

    public init(name: String = "", url: String? = nil) {
        self.name = name
        self.url = url
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        self.url = try container.decodeIfPresent(String.self, forKey: .url)
    }
}

public struct P1TimelineDTO: Decodable, Sendable, Equatable {
    public let id: Int64
    public let uid: Int
    public let user: P1UserDTO?
    public let cat: Int
    public let type: Int
    public let memo: P1TimelineMemoDTO
    public let batch: Bool
    public let source: P1TimelineSourceDTO
    public let replies: Int
    public let createdAt: Int64
    public let reactions: [P1ReactionDTO]?

    private enum CodingKeys: String, CodingKey {
        case id, uid, user, cat, type, memo, batch, source, replies, createdAt, reactions
    }

    public init(
        id: Int64,
        uid: Int,
        user: P1UserDTO? = nil,
        cat: Int = 0,
        type: Int = 0,
        memo: P1TimelineMemoDTO = P1TimelineMemoDTO(),
        batch: Bool = false,
        source: P1TimelineSourceDTO = P1TimelineSourceDTO(),
        replies: Int = 0,
        createdAt: Int64 = 0,
        reactions: [P1ReactionDTO]? = nil
    ) {
        self.id = id
        self.uid = uid
        self.user = user
        self.cat = cat
        self.type = type
        self.memo = memo
        self.batch = batch
        self.source = source
        self.replies = replies
        self.createdAt = createdAt
        self.reactions = reactions
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(Int64.self, forKey: .id)
        self.uid = try container.decode(Int.self, forKey: .uid)
        self.user = try container.decodeIfPresent(P1UserDTO.self, forKey: .user)
        self.cat = try container.decodeIfPresent(Int.self, forKey: .cat) ?? 0
        self.type = try container.decodeIfPresent(Int.self, forKey: .type) ?? 0
        self.memo = try container.decodeIfPresent(P1TimelineMemoDTO.self, forKey: .memo) ?? P1TimelineMemoDTO()
        self.batch = try container.decodeIfPresent(Bool.self, forKey: .batch) ?? false
        self.source = try container.decodeIfPresent(P1TimelineSourceDTO.self, forKey: .source) ?? P1TimelineSourceDTO()
        self.replies = try container.decodeIfPresent(Int.self, forKey: .replies) ?? 0
        self.createdAt = try container.decodeIfPresent(Int64.self, forKey: .createdAt) ?? 0
        self.reactions = try container.decodeIfPresent([P1ReactionDTO].self, forKey: .reactions)
    }
}

public struct P1CreateTimelineSayRequestDTO: Encodable, Sendable, Equatable {
    public let content: String
    public let turnstileToken: String

    public init(content: String, turnstileToken: String) {
        self.content = content
        self.turnstileToken = turnstileToken
    }
}

public struct P1CreateTimelineReplyRequestDTO: Encodable, Sendable, Equatable {
    public let content: String
    public let turnstileToken: String
    public let replyTo: Int64?

    public init(content: String, turnstileToken: String, replyTo: Int64? = nil) {
        self.content = content
        self.turnstileToken = turnstileToken
        self.replyTo = replyTo
    }
}

public struct P1CreatedIDDTO: Decodable, Sendable, Equatable {
    public let id: Int64

    public init(id: Int64) {
        self.id = id
    }
}

// MARK: - 网页个人设置、绝交与删动态模型

/// 网页 `/settings` 表单修改载荷（为 `nil` 的项保留页面原值）。
public struct ProfileForm: Sendable, Equatable {
    public let nickname: String?
    public let sign: String?
    public let bio: String?
    public let avatarJpeg: Data?

    public init(
        nickname: String? = nil,
        sign: String? = nil,
        bio: String? = nil,
        avatarJpeg: Data? = nil
    ) {
        self.nickname = nickname
        self.sign = sign
        self.bio = bio
        self.avatarJpeg = avatarJpeg
    }
}

/// 网页 `/settings/privacy` 绝交名单单行。
public struct BlocklistRow: Sendable, Equatable {
    public let id: Int
    public let unblockLink: String

    public init(id: Int, unblockLink: String) {
        self.id = id
        self.unblockLink = unblockLink
    }
}

/// 网页个人时间线上的单条动态删除链接。
public struct TimelineEraseLink: Sendable, Equatable {
    public let id: Int64
    public let href: String

    public init(id: Int64, href: String) {
        self.id = id
        self.href = href
    }
}
