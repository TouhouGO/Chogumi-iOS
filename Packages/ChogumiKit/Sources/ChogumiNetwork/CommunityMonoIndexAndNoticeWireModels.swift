import Foundation

// MARK: - p1 小组与话题

public struct P1GroupMemberDTO: Decodable, Sendable, Equatable {
    public let uid: Int
    public let user: P1UserDTO?
    public let role: Int
    public let joinedAt: Int64

    private enum CodingKeys: String, CodingKey {
        case uid, user, role, joinedAt
    }

    public init(uid: Int = 0, user: P1UserDTO? = nil, role: Int = 0, joinedAt: Int64 = 0) {
        self.uid = uid
        self.user = user
        self.role = role
        self.joinedAt = joinedAt
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        uid = try c.decodeIfPresent(Int.self, forKey: .uid) ?? 0
        user = try c.decodeIfPresent(P1UserDTO.self, forKey: .user)
        role = try c.decodeIfPresent(Int.self, forKey: .role) ?? 0
        joinedAt = try c.decodeIfPresent(Int64.self, forKey: .joinedAt) ?? 0
    }
}

public struct P1GroupDTO: Decodable, Sendable, Equatable {
    public let id: Int
    public let cat: Int
    public let name: String
    public let nsfw: Bool
    public let title: String
    public let icon: P1AvatarDTO
    public let creatorID: Int
    public let creator: P1UserDTO?
    public let topics: Int
    public let posts: Int
    public let members: Int
    public let description: String
    public let accessible: Bool
    public let createdAt: Int64
    public let membership: P1GroupMemberDTO?

    private enum CodingKeys: String, CodingKey {
        case id, cat, name, nsfw, title, icon, creatorID, creator, topics, posts, members, description, accessible, createdAt, membership
    }

    public init(
        id: Int,
        cat: Int = 0,
        name: String,
        nsfw: Bool = false,
        title: String,
        icon: P1AvatarDTO = P1AvatarDTO(),
        creatorID: Int = 0,
        creator: P1UserDTO? = nil,
        topics: Int = 0,
        posts: Int = 0,
        members: Int = 0,
        description: String = "",
        accessible: Bool = true,
        createdAt: Int64 = 0,
        membership: P1GroupMemberDTO? = nil
    ) {
        self.id = id
        self.cat = cat
        self.name = name
        self.nsfw = nsfw
        self.title = title
        self.icon = icon
        self.creatorID = creatorID
        self.creator = creator
        self.topics = topics
        self.posts = posts
        self.members = members
        self.description = description
        self.accessible = accessible
        self.createdAt = createdAt
        self.membership = membership
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        cat = try c.decodeIfPresent(Int.self, forKey: .cat) ?? 0
        name = try c.decode(String.self, forKey: .name)
        nsfw = try c.decodeIfPresent(Bool.self, forKey: .nsfw) ?? false
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        icon = try c.decodeIfPresent(P1AvatarDTO.self, forKey: .icon) ?? P1AvatarDTO()
        creatorID = try c.decodeIfPresent(Int.self, forKey: .creatorID) ?? 0
        creator = try c.decodeIfPresent(P1UserDTO.self, forKey: .creator)
        topics = try c.decodeIfPresent(Int.self, forKey: .topics) ?? 0
        posts = try c.decodeIfPresent(Int.self, forKey: .posts) ?? 0
        members = try c.decodeIfPresent(Int.self, forKey: .members) ?? 0
        description = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
        accessible = try c.decodeIfPresent(Bool.self, forKey: .accessible) ?? true
        createdAt = try c.decodeIfPresent(Int64.self, forKey: .createdAt) ?? 0
        membership = try c.decodeIfPresent(P1GroupMemberDTO.self, forKey: .membership)
    }
}

public struct P1ReplyBaseDTO: Decodable, Sendable, Equatable {
    public let id: Int
    public let creatorID: Int
    public let creator: P1UserDTO?
    public let createdAt: Int64
    public let content: String
    public let state: Int
    public let reactions: [P1ReactionDTO]?

    private enum CodingKeys: String, CodingKey {
        case id, creatorID, creator, createdAt, content, state, reactions
    }

    public init(
        id: Int,
        creatorID: Int,
        creator: P1UserDTO? = nil,
        createdAt: Int64 = 0,
        content: String = "",
        state: Int = 0,
        reactions: [P1ReactionDTO]? = nil
    ) {
        self.id = id
        self.creatorID = creatorID
        self.creator = creator
        self.createdAt = createdAt
        self.content = content
        self.state = state
        self.reactions = reactions
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        creatorID = try c.decodeIfPresent(Int.self, forKey: .creatorID) ?? 0
        creator = try c.decodeIfPresent(P1UserDTO.self, forKey: .creator)
        createdAt = try c.decodeIfPresent(Int64.self, forKey: .createdAt) ?? 0
        content = try c.decodeIfPresent(String.self, forKey: .content) ?? ""
        state = try c.decodeIfPresent(Int.self, forKey: .state) ?? 0
        reactions = try c.decodeIfPresent([P1ReactionDTO].self, forKey: .reactions)
    }
}

public struct P1ReplyDTO: Decodable, Sendable, Equatable {
    public let id: Int
    public let creatorID: Int
    public let creator: P1UserDTO?
    public let createdAt: Int64
    public let content: String
    public let state: Int
    public let reactions: [P1ReactionDTO]?
    public let replies: [P1ReplyBaseDTO]

    private enum CodingKeys: String, CodingKey {
        case id, creatorID, creator, createdAt, content, state, reactions, replies
    }

    public init(
        id: Int,
        creatorID: Int,
        creator: P1UserDTO? = nil,
        createdAt: Int64 = 0,
        content: String = "",
        state: Int = 0,
        reactions: [P1ReactionDTO]? = nil,
        replies: [P1ReplyBaseDTO] = []
    ) {
        self.id = id
        self.creatorID = creatorID
        self.creator = creator
        self.createdAt = createdAt
        self.content = content
        self.state = state
        self.reactions = reactions
        self.replies = replies
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        creatorID = try c.decodeIfPresent(Int.self, forKey: .creatorID) ?? 0
        creator = try c.decodeIfPresent(P1UserDTO.self, forKey: .creator)
        createdAt = try c.decodeIfPresent(Int64.self, forKey: .createdAt) ?? 0
        content = try c.decodeIfPresent(String.self, forKey: .content) ?? ""
        state = try c.decodeIfPresent(Int.self, forKey: .state) ?? 0
        reactions = try c.decodeIfPresent([P1ReactionDTO].self, forKey: .reactions)
        replies = try c.decodeIfPresent([P1ReplyBaseDTO].self, forKey: .replies) ?? []
    }
}

public struct P1GroupTopicDTO: Decodable, Sendable, Equatable {
    public let id: Int
    public let title: String
    public let creatorID: Int
    public let creator: P1UserDTO?
    public let parentID: Int
    public let replyCount: Int
    public let createdAt: Int64
    public let updatedAt: Int64
    public let state: Int
    public let display: Int
    public let group: P1SlimGroupDTO
    public let replies: [P1ReplyDTO]

    private enum CodingKeys: String, CodingKey {
        case id, title, creatorID, creator, parentID, replyCount, createdAt, updatedAt, state, display, group, replies
    }

    public init(
        id: Int,
        title: String,
        creatorID: Int = 0,
        creator: P1UserDTO? = nil,
        parentID: Int = 0,
        replyCount: Int = 0,
        createdAt: Int64 = 0,
        updatedAt: Int64 = 0,
        state: Int = 0,
        display: Int = 1,
        group: P1SlimGroupDTO,
        replies: [P1ReplyDTO] = []
    ) {
        self.id = id
        self.title = title
        self.creatorID = creatorID
        self.creator = creator
        self.parentID = parentID
        self.replyCount = replyCount
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.state = state
        self.display = display
        self.group = group
        self.replies = replies
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        creatorID = try c.decodeIfPresent(Int.self, forKey: .creatorID) ?? 0
        creator = try c.decodeIfPresent(P1UserDTO.self, forKey: .creator)
        parentID = try c.decodeIfPresent(Int.self, forKey: .parentID) ?? 0
        replyCount = try c.decodeIfPresent(Int.self, forKey: .replyCount) ?? 0
        createdAt = try c.decodeIfPresent(Int64.self, forKey: .createdAt) ?? 0
        updatedAt = try c.decodeIfPresent(Int64.self, forKey: .updatedAt) ?? 0
        state = try c.decodeIfPresent(Int.self, forKey: .state) ?? 0
        display = try c.decodeIfPresent(Int.self, forKey: .display) ?? 1
        group = try c.decode(P1SlimGroupDTO.self, forKey: .group)
        replies = try c.decodeIfPresent([P1ReplyDTO].self, forKey: .replies) ?? []
    }
}

public struct P1SubjectTopicDTO: Decodable, Sendable, Equatable {
    public let id: Int
    public let title: String
    public let creatorID: Int
    public let creator: P1UserDTO?
    public let parentID: Int
    public let replyCount: Int
    public let createdAt: Int64
    public let updatedAt: Int64
    public let state: Int
    public let display: Int
    public let subject: P1SlimSubjectDTO
    public let replies: [P1ReplyDTO]

    private enum CodingKeys: String, CodingKey {
        case id, title, creatorID, creator, parentID, replyCount, createdAt, updatedAt, state, display, subject, replies
    }

    public init(
        id: Int,
        title: String,
        creatorID: Int = 0,
        creator: P1UserDTO? = nil,
        parentID: Int = 0,
        replyCount: Int = 0,
        createdAt: Int64 = 0,
        updatedAt: Int64 = 0,
        state: Int = 0,
        display: Int = 1,
        subject: P1SlimSubjectDTO,
        replies: [P1ReplyDTO] = []
    ) {
        self.id = id
        self.title = title
        self.creatorID = creatorID
        self.creator = creator
        self.parentID = parentID
        self.replyCount = replyCount
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.state = state
        self.display = display
        self.subject = subject
        self.replies = replies
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        creatorID = try c.decodeIfPresent(Int.self, forKey: .creatorID) ?? 0
        creator = try c.decodeIfPresent(P1UserDTO.self, forKey: .creator)
        parentID = try c.decodeIfPresent(Int.self, forKey: .parentID) ?? 0
        replyCount = try c.decodeIfPresent(Int.self, forKey: .replyCount) ?? 0
        createdAt = try c.decodeIfPresent(Int64.self, forKey: .createdAt) ?? 0
        updatedAt = try c.decodeIfPresent(Int64.self, forKey: .updatedAt) ?? 0
        state = try c.decodeIfPresent(Int.self, forKey: .state) ?? 0
        display = try c.decodeIfPresent(Int.self, forKey: .display) ?? 1
        subject = try c.decode(P1SlimSubjectDTO.self, forKey: .subject)
        replies = try c.decodeIfPresent([P1ReplyDTO].self, forKey: .replies) ?? []
    }
}

public struct P1CreateTopicRequestDTO: Encodable, Sendable, Equatable {
    public let title: String
    public let content: String
    public let turnstileToken: String

    public init(title: String, content: String, turnstileToken: String) {
        self.title = title
        self.content = content
        self.turnstileToken = turnstileToken
    }
}

public struct P1UpdateContentRequestDTO: Encodable, Sendable, Equatable {
    public let content: String

    public init(content: String) {
        self.content = content
    }
}

// MARK: - p1 超展开多态条目（未知 type 落入 .unknown 不拖垮整页）

public struct P1RakuenGroupTopicDTO: Decodable, Sendable, Equatable {
    public let type: String
    public let id: Int
    public let title: String
    public let replyCount: Int
    public let creator: P1UserDTO
    public let group: P1SlimGroupDTO
    public let updatedAt: Int64

    private enum CodingKeys: String, CodingKey {
        case type, id, title, replyCount, creator, group, updatedAt
    }

    public init(
        type: String = "group",
        id: Int,
        title: String = "",
        replyCount: Int = 0,
        creator: P1UserDTO,
        group: P1SlimGroupDTO,
        updatedAt: Int64 = 0
    ) {
        self.type = type
        self.id = id
        self.title = title
        self.replyCount = replyCount
        self.creator = creator
        self.group = group
        self.updatedAt = updatedAt
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        type = try c.decode(String.self, forKey: .type)
        id = try c.decode(Int.self, forKey: .id)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        replyCount = try c.decodeIfPresent(Int.self, forKey: .replyCount) ?? 0
        creator = try c.decode(P1UserDTO.self, forKey: .creator)
        group = try c.decode(P1SlimGroupDTO.self, forKey: .group)
        updatedAt = try c.decodeIfPresent(Int64.self, forKey: .updatedAt) ?? 0
    }
}

public struct P1RakuenSubjectTopicDTO: Decodable, Sendable, Equatable {
    public let type: String
    public let id: Int
    public let title: String
    public let replyCount: Int
    public let creator: P1UserDTO
    public let subject: P1SlimSubjectDTO
    public let updatedAt: Int64

    private enum CodingKeys: String, CodingKey {
        case type, id, title, replyCount, creator, subject, updatedAt
    }

    public init(
        type: String = "subject",
        id: Int,
        title: String = "",
        replyCount: Int = 0,
        creator: P1UserDTO,
        subject: P1SlimSubjectDTO,
        updatedAt: Int64 = 0
    ) {
        self.type = type
        self.id = id
        self.title = title
        self.replyCount = replyCount
        self.creator = creator
        self.subject = subject
        self.updatedAt = updatedAt
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        type = try c.decode(String.self, forKey: .type)
        id = try c.decode(Int.self, forKey: .id)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        replyCount = try c.decodeIfPresent(Int.self, forKey: .replyCount) ?? 0
        creator = try c.decode(P1UserDTO.self, forKey: .creator)
        subject = try c.decode(P1SlimSubjectDTO.self, forKey: .subject)
        updatedAt = try c.decodeIfPresent(Int64.self, forKey: .updatedAt) ?? 0
    }
}

public struct P1RakuenEpisodeSummaryDTO: Decodable, Sendable, Equatable {
    public let id: Int
    public let sort: Double
    public let type: Int
    public let name: String
    public let nameCN: String
    public let comment: Int

    private enum CodingKeys: String, CodingKey {
        case id, sort, type, name, nameCN, comment
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        sort = try c.decodeIfPresent(Double.self, forKey: .sort) ?? 0
        type = try c.decodeIfPresent(Int.self, forKey: .type) ?? 0
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        nameCN = try c.decodeIfPresent(String.self, forKey: .nameCN) ?? ""
        comment = try c.decodeIfPresent(Int.self, forKey: .comment) ?? 0
    }
}

public struct P1RakuenEpisodeDTO: Decodable, Sendable, Equatable {
    public let type: String
    public let id: Int
    public let subject: P1SlimSubjectDTO
    public let episode: P1RakuenEpisodeSummaryDTO
    public let updatedAt: Int64

    private enum CodingKeys: String, CodingKey {
        case type, id, subject, episode, updatedAt
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        type = try c.decode(String.self, forKey: .type)
        id = try c.decode(Int.self, forKey: .id)
        subject = try c.decode(P1SlimSubjectDTO.self, forKey: .subject)
        episode = try c.decode(P1RakuenEpisodeSummaryDTO.self, forKey: .episode)
        updatedAt = try c.decodeIfPresent(Int64.self, forKey: .updatedAt) ?? 0
    }
}

public struct P1RakuenCharacterDTO: Decodable, Sendable, Equatable {
    public let type: String
    public let id: Int
    public let name: String
    public let nameCN: String
    public let images: P1PersonImagesDTO?
    public let comment: Int
    public let updatedAt: Int64

    private enum CodingKeys: String, CodingKey {
        case type, id, name, nameCN, images, comment, updatedAt
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        type = try c.decode(String.self, forKey: .type)
        id = try c.decode(Int.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        nameCN = try c.decodeIfPresent(String.self, forKey: .nameCN) ?? ""
        images = try c.decodeIfPresent(P1PersonImagesDTO.self, forKey: .images)
        comment = try c.decodeIfPresent(Int.self, forKey: .comment) ?? 0
        updatedAt = try c.decodeIfPresent(Int64.self, forKey: .updatedAt) ?? 0
    }
}

public struct P1RakuenPersonDTO: Decodable, Sendable, Equatable {
    public let type: String
    public let id: Int
    public let name: String
    public let nameCN: String
    public let images: P1PersonImagesDTO?
    public let comment: Int
    public let updatedAt: Int64

    private enum CodingKeys: String, CodingKey {
        case type, id, name, nameCN, images, comment, updatedAt
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        type = try c.decode(String.self, forKey: .type)
        id = try c.decode(Int.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        nameCN = try c.decodeIfPresent(String.self, forKey: .nameCN) ?? ""
        images = try c.decodeIfPresent(P1PersonImagesDTO.self, forKey: .images)
        comment = try c.decodeIfPresent(Int.self, forKey: .comment) ?? 0
        updatedAt = try c.decodeIfPresent(Int64.self, forKey: .updatedAt) ?? 0
    }
}

public enum P1RakuenTopicDTO: Decodable, Sendable, Equatable {
    case group(P1RakuenGroupTopicDTO)
    case subject(P1RakuenSubjectTopicDTO)
    case episode(P1RakuenEpisodeDTO)
    case character(P1RakuenCharacterDTO)
    case person(P1RakuenPersonDTO)
    case unknown

    private enum TypeKey: String, CodingKey {
        case type
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: TypeKey.self)
        let type = try container.decodeIfPresent(String.self, forKey: .type)
        switch type {
        case "group":
            self = .group(try P1RakuenGroupTopicDTO(from: decoder))
        case "subject":
            self = .subject(try P1RakuenSubjectTopicDTO(from: decoder))
        case "episode":
            self = .episode(try P1RakuenEpisodeDTO(from: decoder))
        case "character":
            self = .character(try P1RakuenCharacterDTO(from: decoder))
        case "person":
            self = .person(try P1RakuenPersonDTO(from: decoder))
        default:
            self = .unknown
        }
    }
}

// MARK: - p1 角色与人物

public struct P1InfoboxValueDTO: Decodable, Sendable, Equatable {
    public let k: String?
    public let v: String

    private enum CodingKeys: String, CodingKey {
        case k, v
    }

    public init(k: String? = nil, v: String = "") {
        self.k = k
        self.v = v
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        k = try c.decodeIfPresent(String.self, forKey: .k)
        if let strVal = try? c.decodeIfPresent(String.self, forKey: .v) {
            v = strVal
        } else if let intVal = try? c.decodeIfPresent(Int64.self, forKey: .v) {
            v = String(intVal)
        } else if let doubleVal = try? c.decodeIfPresent(Double.self, forKey: .v) {
            v = String(doubleVal)
        } else {
            v = ""
        }
    }
}

public struct P1InfoboxItemDTO: Decodable, Sendable, Equatable {
    public let key: String
    public let values: [P1InfoboxValueDTO]

    private enum CodingKeys: String, CodingKey {
        case key, values
    }

    public init(key: String = "", values: [P1InfoboxValueDTO] = []) {
        self.key = key
        self.values = values
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = try c.decodeIfPresent(String.self, forKey: .key) ?? ""
        values = try c.decodeIfPresent([P1InfoboxValueDTO].self, forKey: .values) ?? []
    }
}

public struct P1SubjectStaffPositionTypeDTO: Decodable, Sendable, Equatable {
    public let id: Int
    public let en: String
    public let cn: String
    public let jp: String

    private enum CodingKeys: String, CodingKey {
        case id, en, cn, jp
    }

    public init(id: Int = 0, en: String = "", cn: String = "", jp: String = "") {
        self.id = id
        self.en = en
        self.cn = cn
        self.jp = jp
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(Int.self, forKey: .id) ?? 0
        en = try c.decodeIfPresent(String.self, forKey: .en) ?? ""
        cn = try c.decodeIfPresent(String.self, forKey: .cn) ?? ""
        jp = try c.decodeIfPresent(String.self, forKey: .jp) ?? ""
    }
}

public struct P1SubjectStaffPositionDTO: Decodable, Sendable, Equatable {
    public let type: P1SubjectStaffPositionTypeDTO
    public let summary: String
    public let appearEps: String

    private enum CodingKeys: String, CodingKey {
        case type, summary, appearEps
    }

    public init(type: P1SubjectStaffPositionTypeDTO, summary: String = "", appearEps: String = "") {
        self.type = type
        self.summary = summary
        self.appearEps = appearEps
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        type = try c.decode(P1SubjectStaffPositionTypeDTO.self, forKey: .type)
        summary = try c.decodeIfPresent(String.self, forKey: .summary) ?? ""
        appearEps = try c.decodeIfPresent(String.self, forKey: .appearEps) ?? ""
    }
}

public struct P1CharacterDTO: Decodable, Sendable, Equatable {
    public let id: Int
    public let name: String
    public let nameCN: String
    public let role: Int
    public let infobox: [P1InfoboxItemDTO]
    public let info: String
    public let summary: String
    public let images: P1PersonImagesDTO?
    public let comment: Int
    public let collects: Int
    public let lock: Bool
    public let redirect: Int
    public let nsfw: Bool
    public let collectedAt: Int64?

    private enum CodingKeys: String, CodingKey {
        case id, name, nameCN, role, infobox, info, summary, images, comment, collects, lock, redirect, nsfw, collectedAt
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        nameCN = try c.decodeIfPresent(String.self, forKey: .nameCN) ?? ""
        role = try c.decodeIfPresent(Int.self, forKey: .role) ?? 0
        infobox = try c.decodeIfPresent([P1InfoboxItemDTO].self, forKey: .infobox) ?? []
        info = try c.decodeIfPresent(String.self, forKey: .info) ?? ""
        summary = try c.decodeIfPresent(String.self, forKey: .summary) ?? ""
        images = try c.decodeIfPresent(P1PersonImagesDTO.self, forKey: .images)
        comment = try c.decodeIfPresent(Int.self, forKey: .comment) ?? 0
        collects = try c.decodeIfPresent(Int.self, forKey: .collects) ?? 0
        lock = try c.decodeIfPresent(Bool.self, forKey: .lock) ?? false
        redirect = try c.decodeIfPresent(Int.self, forKey: .redirect) ?? 0
        nsfw = try c.decodeIfPresent(Bool.self, forKey: .nsfw) ?? false
        collectedAt = try c.decodeIfPresent(Int64.self, forKey: .collectedAt)
    }
}

public struct P1PersonDTO: Decodable, Sendable, Equatable {
    public let id: Int
    public let name: String
    public let nameCN: String
    public let type: Int
    public let infobox: [P1InfoboxItemDTO]
    public let info: String
    public let career: [String]
    public let summary: String
    public let images: P1PersonImagesDTO?
    public let comment: Int
    public let collects: Int
    public let lock: Bool
    public let redirect: Int
    public let nsfw: Bool
    public let collectedAt: Int64?

    private enum CodingKeys: String, CodingKey {
        case id, name, nameCN, type, infobox, info, career, summary, images, comment, collects, lock, redirect, nsfw, collectedAt
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        nameCN = try c.decodeIfPresent(String.self, forKey: .nameCN) ?? ""
        type = try c.decodeIfPresent(Int.self, forKey: .type) ?? 0
        infobox = try c.decodeIfPresent([P1InfoboxItemDTO].self, forKey: .infobox) ?? []
        info = try c.decodeIfPresent(String.self, forKey: .info) ?? ""
        career = try c.decodeIfPresent([String].self, forKey: .career) ?? []
        summary = try c.decodeIfPresent(String.self, forKey: .summary) ?? ""
        images = try c.decodeIfPresent(P1PersonImagesDTO.self, forKey: .images)
        comment = try c.decodeIfPresent(Int.self, forKey: .comment) ?? 0
        collects = try c.decodeIfPresent(Int.self, forKey: .collects) ?? 0
        lock = try c.decodeIfPresent(Bool.self, forKey: .lock) ?? false
        redirect = try c.decodeIfPresent(Int.self, forKey: .redirect) ?? 0
        nsfw = try c.decodeIfPresent(Bool.self, forKey: .nsfw) ?? false
        collectedAt = try c.decodeIfPresent(Int64.self, forKey: .collectedAt)
    }
}

public struct P1PersonRelationTypeDTO: Decodable, Sendable, Equatable {
    public let id: Int
    public let cn: String
    public let desc: String
    public let viceVersaTo: Int?
    public let skipViceVersa: Bool?
    public let primary: Bool?

    private enum CodingKeys: String, CodingKey {
        case id, cn, desc, viceVersaTo, skipViceVersa, primary
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(Int.self, forKey: .id) ?? 0
        cn = try c.decodeIfPresent(String.self, forKey: .cn) ?? ""
        desc = try c.decodeIfPresent(String.self, forKey: .desc) ?? ""
        viceVersaTo = try c.decodeIfPresent(Int.self, forKey: .viceVersaTo)
        skipViceVersa = try c.decodeIfPresent(Bool.self, forKey: .skipViceVersa)
        primary = try c.decodeIfPresent(Bool.self, forKey: .primary)
    }
}

public struct P1CharacterRelationDTO: Decodable, Sendable, Equatable {
    public let character: P1SlimCharacterDTO
    public let relation: P1PersonRelationTypeDTO
    public let spoiler: Bool
    public let ended: Bool
    public let comment: String

    private enum CodingKeys: String, CodingKey {
        case character, relation, spoiler, ended, comment
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        character = try c.decode(P1SlimCharacterDTO.self, forKey: .character)
        relation = try c.decode(P1PersonRelationTypeDTO.self, forKey: .relation)
        spoiler = try c.decodeIfPresent(Bool.self, forKey: .spoiler) ?? false
        ended = try c.decodeIfPresent(Bool.self, forKey: .ended) ?? false
        comment = try c.decodeIfPresent(String.self, forKey: .comment) ?? ""
    }
}

public struct P1PersonRelationDTO: Decodable, Sendable, Equatable {
    public let person: P1SlimPersonDTO
    public let relation: P1PersonRelationTypeDTO
    public let spoiler: Bool
    public let ended: Bool
    public let comment: String

    private enum CodingKeys: String, CodingKey {
        case person, relation, spoiler, ended, comment
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        person = try c.decode(P1SlimPersonDTO.self, forKey: .person)
        relation = try c.decode(P1PersonRelationTypeDTO.self, forKey: .relation)
        spoiler = try c.decodeIfPresent(Bool.self, forKey: .spoiler) ?? false
        ended = try c.decodeIfPresent(Bool.self, forKey: .ended) ?? false
        comment = try c.decodeIfPresent(String.self, forKey: .comment) ?? ""
    }
}

public struct P1CharacterSubjectDTO: Decodable, Sendable, Equatable {
    public let subject: P1SlimSubjectDTO
    public let casts: [P1CharacterCastDTO]
    public let type: Int

    private enum CodingKeys: String, CodingKey {
        case subject, casts, type
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        subject = try c.decode(P1SlimSubjectDTO.self, forKey: .subject)
        casts = try c.decodeIfPresent([P1CharacterCastDTO].self, forKey: .casts) ?? []
        type = try c.decodeIfPresent(Int.self, forKey: .type) ?? 0
    }
}

public struct P1CharacterSubjectRelationDTO: Decodable, Sendable, Equatable {
    public let subject: P1SlimSubjectDTO
    public let type: Int

    private enum CodingKeys: String, CodingKey {
        case subject, type
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        subject = try c.decode(P1SlimSubjectDTO.self, forKey: .subject)
        type = try c.decodeIfPresent(Int.self, forKey: .type) ?? 0
    }
}

public struct P1PersonCharacterDTO: Decodable, Sendable, Equatable {
    public let character: P1SlimCharacterDTO
    public let relations: [P1CharacterSubjectRelationDTO]

    private enum CodingKeys: String, CodingKey {
        case character, relations
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        character = try c.decode(P1SlimCharacterDTO.self, forKey: .character)
        relations = try c.decodeIfPresent([P1CharacterSubjectRelationDTO].self, forKey: .relations) ?? []
    }
}

public struct P1PersonWorkDTO: Decodable, Sendable, Equatable {
    public let subject: P1SlimSubjectDTO
    public let positions: [P1SubjectStaffPositionDTO]

    private enum CodingKeys: String, CodingKey {
        case subject, positions
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        subject = try c.decode(P1SlimSubjectDTO.self, forKey: .subject)
        positions = try c.decodeIfPresent([P1SubjectStaffPositionDTO].self, forKey: .positions) ?? []
    }
}

// MARK: - p1 目录详情、收录与写请求

public struct P1IndexSubjectStatsDTO: Decodable, Sendable, Equatable {
    public let anime: Int?
    public let book: Int?
    public let music: Int?
    public let game: Int?
    public let real: Int?

    public init(anime: Int? = nil, book: Int? = nil, music: Int? = nil, game: Int? = nil, real: Int? = nil) {
        self.anime = anime
        self.book = book
        self.music = music
        self.game = game
        self.real = real
    }
}

public struct P1IndexStatsDTO: Decodable, Sendable, Equatable {
    public let subject: P1IndexSubjectStatsDTO
    public let character: Int?
    public let person: Int?
    public let episode: Int?
    public let blog: Int?
    public let groupTopic: Int?
    public let subjectTopic: Int?

    private enum CodingKeys: String, CodingKey {
        case subject, character, person, episode, blog, groupTopic, subjectTopic
    }

    public init(
        subject: P1IndexSubjectStatsDTO = P1IndexSubjectStatsDTO(),
        character: Int? = nil,
        person: Int? = nil,
        episode: Int? = nil,
        blog: Int? = nil,
        groupTopic: Int? = nil,
        subjectTopic: Int? = nil
    ) {
        self.subject = subject
        self.character = character
        self.person = person
        self.episode = episode
        self.blog = blog
        self.groupTopic = groupTopic
        self.subjectTopic = subjectTopic
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        subject = try c.decodeIfPresent(P1IndexSubjectStatsDTO.self, forKey: .subject) ?? P1IndexSubjectStatsDTO()
        character = try c.decodeIfPresent(Int.self, forKey: .character)
        person = try c.decodeIfPresent(Int.self, forKey: .person)
        episode = try c.decodeIfPresent(Int.self, forKey: .episode)
        blog = try c.decodeIfPresent(Int.self, forKey: .blog)
        groupTopic = try c.decodeIfPresent(Int.self, forKey: .groupTopic)
        subjectTopic = try c.decodeIfPresent(Int.self, forKey: .subjectTopic)
    }
}

public struct P1IndexDTO: Decodable, Sendable, Equatable {
    public let id: Int
    public let uid: Int
    public let user: P1UserDTO?
    public let type: Int
    public let title: String
    public let desc: String
    public let isPrivate: Bool
    public let total: Int
    public let replies: Int
    public let collects: Int
    public let stats: P1IndexStatsDTO
    public let award: Int
    public let createdAt: Int64
    public let updatedAt: Int64
    public let collectedAt: Int64?

    private enum CodingKeys: String, CodingKey {
        case id, uid, user, type, title, desc, total, replies, collects, stats, award, createdAt, updatedAt, collectedAt
        case isPrivate = "private"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        uid = try c.decodeIfPresent(Int.self, forKey: .uid) ?? 0
        user = try c.decodeIfPresent(P1UserDTO.self, forKey: .user)
        type = try c.decodeIfPresent(Int.self, forKey: .type) ?? 0
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        desc = try c.decodeIfPresent(String.self, forKey: .desc) ?? ""
        isPrivate = try c.decodeIfPresent(Bool.self, forKey: .isPrivate) ?? false
        total = try c.decodeIfPresent(Int.self, forKey: .total) ?? 0
        replies = try c.decodeIfPresent(Int.self, forKey: .replies) ?? 0
        collects = try c.decodeIfPresent(Int.self, forKey: .collects) ?? 0
        stats = try c.decodeIfPresent(P1IndexStatsDTO.self, forKey: .stats) ?? P1IndexStatsDTO()
        award = try c.decodeIfPresent(Int.self, forKey: .award) ?? 0
        createdAt = try c.decodeIfPresent(Int64.self, forKey: .createdAt) ?? 0
        updatedAt = try c.decodeIfPresent(Int64.self, forKey: .updatedAt) ?? 0
        collectedAt = try c.decodeIfPresent(Int64.self, forKey: .collectedAt)
    }
}

public struct P1IndexRelatedDTO: Decodable, Sendable, Equatable {
    public let id: Int
    public let cat: Int
    public let rid: Int
    public let type: Int
    public let sid: Int
    public let order: Int
    public let comment: String
    public let award: String
    public let createdAt: Int64
    public let subject: P1SlimSubjectDTO?
    public let character: P1SlimCharacterDTO?
    public let person: P1SlimPersonDTO?
    public let episode: P1EpisodeDTO?
    public let blog: P1SlimBlogEntryDTO?
    public let groupTopic: P1GroupTopicDTO?
    public let subjectTopic: P1SubjectTopicDTO?

    private enum CodingKeys: String, CodingKey {
        case id, cat, rid, type, sid, order, comment, award, createdAt
        case subject, character, person, episode, blog, groupTopic, subjectTopic
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        cat = try c.decodeIfPresent(Int.self, forKey: .cat) ?? 0
        rid = try c.decodeIfPresent(Int.self, forKey: .rid) ?? 0
        type = try c.decodeIfPresent(Int.self, forKey: .type) ?? 0
        sid = try c.decodeIfPresent(Int.self, forKey: .sid) ?? 0
        order = try c.decodeIfPresent(Int.self, forKey: .order) ?? 0
        comment = try c.decodeIfPresent(String.self, forKey: .comment) ?? ""
        award = try c.decodeIfPresent(String.self, forKey: .award) ?? ""
        createdAt = try c.decodeIfPresent(Int64.self, forKey: .createdAt) ?? 0
        subject = try c.decodeIfPresent(P1SlimSubjectDTO.self, forKey: .subject)
        character = try c.decodeIfPresent(P1SlimCharacterDTO.self, forKey: .character)
        person = try c.decodeIfPresent(P1SlimPersonDTO.self, forKey: .person)
        episode = try c.decodeIfPresent(P1EpisodeDTO.self, forKey: .episode)
        blog = try c.decodeIfPresent(P1SlimBlogEntryDTO.self, forKey: .blog)
        groupTopic = try c.decodeIfPresent(P1GroupTopicDTO.self, forKey: .groupTopic)
        subjectTopic = try c.decodeIfPresent(P1SubjectTopicDTO.self, forKey: .subjectTopic)
    }
}

public struct P1CreateIndexRequestDTO: Encodable, Sendable, Equatable {
    public let title: String
    public let desc: String
    public let isPrivate: Bool

    private enum CodingKeys: String, CodingKey {
        case title, desc
        case isPrivate = "private"
    }

    public init(title: String, desc: String, isPrivate: Bool) {
        self.title = title
        self.desc = desc
        self.isPrivate = isPrivate
    }
}

public struct P1UpdateIndexRequestDTO: Encodable, Sendable, Equatable {
    public let title: String
    public let desc: String
    public let isPrivate: Bool

    private enum CodingKeys: String, CodingKey {
        case title, desc
        case isPrivate = "private"
    }

    public init(title: String, desc: String, isPrivate: Bool) {
        self.title = title
        self.desc = desc
        self.isPrivate = isPrivate
    }
}

public struct P1CreateIndexRelatedRequestDTO: Encodable, Sendable, Equatable {
    public let cat: Int
    public let sid: Int
    public let comment: String?

    public init(cat: Int, sid: Int, comment: String? = nil) {
        self.cat = cat
        self.sid = sid
        self.comment = comment
    }
}

public struct P1UpdateIndexRelatedRequestDTO: Encodable, Sendable, Equatable {
    public let order: Int
    public let comment: String

    public init(order: Int, comment: String) {
        self.order = order
        self.comment = comment
    }
}

// MARK: - p1 通知

public struct P1NoticeDTO: Decodable, Sendable, Equatable {
    public let id: Int
    public let type: Int
    public let sender: P1UserDTO
    public let title: String
    public let mainID: Int
    public let relatedID: Int
    public let createdAt: Int64
    public let unread: Bool

    private enum CodingKeys: String, CodingKey {
        case id, type, sender, title, mainID, relatedID, createdAt, unread
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        type = try c.decodeIfPresent(Int.self, forKey: .type) ?? 0
        sender = try c.decode(P1UserDTO.self, forKey: .sender)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        mainID = try c.decodeIfPresent(Int.self, forKey: .mainID) ?? 0
        relatedID = try c.decodeIfPresent(Int.self, forKey: .relatedID) ?? 0
        createdAt = try c.decodeIfPresent(Int64.self, forKey: .createdAt) ?? 0
        unread = try c.decodeIfPresent(Bool.self, forKey: .unread) ?? false
    }
}

public struct P1ClearNotifyRequestDTO: Encodable, Sendable, Equatable {
    public let id: [Int]?

    public init(id: [Int]? = nil) {
        self.id = id
    }
}

// MARK: - 网页回复与站内短信中间结构

/// 网页回复楼中楼时附带的主楼 ID 与作者 UID。
public struct WebReplyParent: Sendable, Equatable {
    public let postId: Int
    public let userId: Int

    public init(postId: Int, userId: Int) {
        self.postId = postId
        self.userId = userId
    }
}

public struct PmConversationRow: Sendable, Equatable {
    public let id: Int
    public let peerName: String
    public let peerAvatar: String
    public let peerId: Int?
    public let date: String
    public let preview: String
    public let unread: Int

    public init(
        id: Int,
        peerName: String,
        peerAvatar: String,
        peerId: Int?,
        date: String,
        preview: String,
        unread: Int
    ) {
        self.id = id
        self.peerName = peerName
        self.peerAvatar = peerAvatar
        self.peerId = peerId
        self.date = date
        self.preview = preview
        self.unread = unread
    }
}

public struct PmThreadRef: Sendable, Equatable {
    public let id: Int
    public let title: String

    public init(id: Int, title: String) {
        self.id = id
        self.title = title
    }
}

public struct PmMessageItem: Sendable, Equatable {
    public let id: Int
    public let threadId: Int
    public let mine: Bool
    public let bodyHTML: String
    public let sentAt: String

    public init(id: Int, threadId: Int, mine: Bool, bodyHTML: String, sentAt: String) {
        self.id = id
        self.threadId = threadId
        self.mine = mine
        self.bodyHTML = bodyHTML
        self.sentAt = sentAt
    }
}

public struct PmConversationPage: Sendable, Equatable {
    public let peerId: Int?
    public let peerKey: String
    public let peerName: String
    public let peerAvatar: String
    public let threads: [PmThreadRef]
    public let messages: [PmMessageItem]
    public let replyReceiver: String?
    public let replyThreadId: Int?

    public init(
        peerId: Int?,
        peerKey: String,
        peerName: String,
        peerAvatar: String,
        threads: [PmThreadRef],
        messages: [PmMessageItem],
        replyReceiver: String?,
        replyThreadId: Int?
    ) {
        self.peerId = peerId
        self.peerKey = peerKey
        self.peerName = peerName
        self.peerAvatar = peerAvatar
        self.threads = threads
        self.messages = messages
        self.replyReceiver = replyReceiver
        self.replyThreadId = replyThreadId
    }
}

public struct PmOutgoing: Sendable, Equatable {
    public let receiver: String
    public let title: String
    public let body: String
    public let related: Int?
    public let newTopic: Bool

    public init(
        receiver: String,
        title: String,
        body: String,
        related: Int? = nil,
        newTopic: Bool = false
    ) {
        self.receiver = receiver
        self.title = title
        self.body = body
        self.related = related
        self.newTopic = newTopic
    }
}

public struct WebUnreadMessages: Sendable, Equatable {
    public let count: Int
    public let markAllReadLink: String

    public init(count: Int, markAllReadLink: String) {
        self.count = count
        self.markAllReadLink = markAllReadLink
    }
}
