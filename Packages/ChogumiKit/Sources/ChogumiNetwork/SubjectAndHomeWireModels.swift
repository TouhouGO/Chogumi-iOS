import Foundation

// MARK: - p1 通用用户与贴贴模型

public struct P1AvatarDTO: Decodable, Sendable, Equatable {
    public let small: String
    public let medium: String
    public let large: String

    private enum CodingKeys: String, CodingKey {
        case small, medium, large
    }

    public init(small: String = "", medium: String = "", large: String = "") {
        self.small = small
        self.medium = medium
        self.large = large
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.small = try container.decodeIfPresent(String.self, forKey: .small) ?? ""
        self.medium = try container.decodeIfPresent(String.self, forKey: .medium) ?? ""
        self.large = try container.decodeIfPresent(String.self, forKey: .large) ?? ""
    }
}

public struct P1UserDTO: Decodable, Sendable, Equatable {
    public let id: Int
    public let username: String
    public let nickname: String
    public let avatar: P1AvatarDTO
    public let group: Int
    public let sign: String
    public let joinedAt: Int64
    public let isFriend: Bool

    private enum CodingKeys: String, CodingKey {
        case id, username, nickname, avatar, group, sign, joinedAt, isFriend
    }

    public init(
        id: Int,
        username: String,
        nickname: String,
        avatar: P1AvatarDTO = P1AvatarDTO(),
        group: Int = 10,
        sign: String = "",
        joinedAt: Int64 = 0,
        isFriend: Bool = false
    ) {
        self.id = id
        self.username = username
        self.nickname = nickname
        self.avatar = avatar
        self.group = group
        self.sign = sign
        self.joinedAt = joinedAt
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
        self.sign = try container.decodeIfPresent(String.self, forKey: .sign) ?? ""
        self.joinedAt = try container.decodeIfPresent(Int64.self, forKey: .joinedAt) ?? 0
        self.isFriend = try container.decodeIfPresent(Bool.self, forKey: .isFriend) ?? false
    }
}

public struct P1SimpleUserDTO: Decodable, Sendable, Equatable {
    public let id: Int
    public let username: String
    public let nickname: String

    private enum CodingKeys: String, CodingKey {
        case id, username, nickname
    }

    public init(id: Int, username: String = "", nickname: String = "") {
        self.id = id
        self.username = username
        self.nickname = nickname
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(Int.self, forKey: .id)
        if let strUsername = try? container.decodeIfPresent(String.self, forKey: .username) {
            self.username = strUsername
        } else if let intUsername = try? container.decodeIfPresent(Int64.self, forKey: .username) {
            self.username = String(intUsername)
        } else {
            self.username = ""
        }
        self.nickname = try container.decodeIfPresent(String.self, forKey: .nickname) ?? ""
    }
}

public struct P1ReactionDTO: Decodable, Sendable, Equatable {
    public let users: [P1SimpleUserDTO]
    public let value: Int

    private enum CodingKeys: String, CodingKey {
        case users, value
    }

    public init(users: [P1SimpleUserDTO] = [], value: Int = 0) {
        self.users = users
        self.value = value
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.users = try container.decodeIfPresent([P1SimpleUserDTO].self, forKey: .users) ?? []
        self.value = try container.decodeIfPresent(Int.self, forKey: .value) ?? 0
    }
}

public struct P1ReactionRequestDTO: Encodable, Sendable, Equatable {
    public let value: Int

    public init(value: Int) {
        self.value = value
    }
}

// MARK: - p1 章节与评论模型

public struct P1EpisodeCollectionDTO: Decodable, Sendable, Equatable {
    public let status: Int
    public let updatedAt: Int64?

    private enum CodingKeys: String, CodingKey {
        case status, updatedAt
    }

    public init(status: Int = 0, updatedAt: Int64? = nil) {
        self.status = status
        self.updatedAt = updatedAt
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.status = try container.decodeIfPresent(Int.self, forKey: .status) ?? 0
        self.updatedAt = try container.decodeIfPresent(Int64.self, forKey: .updatedAt)
    }
}

public struct P1EpisodeDTO: Decodable, Sendable, Equatable {
    public let id: Int
    public let subjectID: Int
    public let sort: Double
    public let type: Int
    public let disc: Int
    public let name: String
    public let nameCN: String
    public let duration: String
    public let airdate: String
    public let comment: Int
    public let desc: String
    public let subject: P1SlimSubjectDTO?
    public let collection: P1EpisodeCollectionDTO?

    private enum CodingKeys: String, CodingKey {
        case id, subjectID, sort, type, disc, name, nameCN, duration, airdate, comment, desc, subject, collection
    }

    public init(
        id: Int,
        subjectID: Int,
        sort: Double,
        type: Int = 0,
        disc: Int = 0,
        name: String = "",
        nameCN: String = "",
        duration: String = "",
        airdate: String = "",
        comment: Int = 0,
        desc: String = "",
        subject: P1SlimSubjectDTO? = nil,
        collection: P1EpisodeCollectionDTO? = nil
    ) {
        self.id = id
        self.subjectID = subjectID
        self.sort = sort
        self.type = type
        self.disc = disc
        self.name = name
        self.nameCN = nameCN
        self.duration = duration
        self.airdate = airdate
        self.comment = comment
        self.desc = desc
        self.subject = subject
        self.collection = collection
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(Int.self, forKey: .id)
        self.subjectID = try container.decode(Int.self, forKey: .subjectID)
        self.sort = try container.decodeIfPresent(Double.self, forKey: .sort) ?? 0.0
        self.type = try container.decodeIfPresent(Int.self, forKey: .type) ?? 0
        self.disc = try container.decodeIfPresent(Int.self, forKey: .disc) ?? 0
        self.name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        self.nameCN = try container.decodeIfPresent(String.self, forKey: .nameCN) ?? ""
        self.duration = try container.decodeIfPresent(String.self, forKey: .duration) ?? ""
        self.airdate = try container.decodeIfPresent(String.self, forKey: .airdate) ?? ""
        self.comment = try container.decodeIfPresent(Int.self, forKey: .comment) ?? 0
        self.desc = try container.decodeIfPresent(String.self, forKey: .desc) ?? ""
        self.subject = try container.decodeIfPresent(P1SlimSubjectDTO.self, forKey: .subject)
        self.collection = try container.decodeIfPresent(P1EpisodeCollectionDTO.self, forKey: .collection)
    }
}

public struct P1CommentBaseDTO: Decodable, Sendable, Equatable {
    public let id: Int64
    public let mainID: Int64
    public let creatorID: Int
    public let relatedID: Int64
    public let createdAt: Int64
    public let content: String
    public let state: Int
    public let user: P1UserDTO?
    public let reactions: [P1ReactionDTO]?

    private enum CodingKeys: String, CodingKey {
        case id, mainID, creatorID, relatedID, createdAt, content, state, user, reactions
    }

    public init(
        id: Int64,
        mainID: Int64,
        creatorID: Int,
        relatedID: Int64,
        createdAt: Int64,
        content: String,
        state: Int,
        user: P1UserDTO? = nil,
        reactions: [P1ReactionDTO]? = nil
    ) {
        self.id = id
        self.mainID = mainID
        self.creatorID = creatorID
        self.relatedID = relatedID
        self.createdAt = createdAt
        self.content = content
        self.state = state
        self.user = user
        self.reactions = reactions
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(Int64.self, forKey: .id)
        self.mainID = try container.decodeIfPresent(Int64.self, forKey: .mainID) ?? 0
        self.creatorID = try container.decodeIfPresent(Int.self, forKey: .creatorID) ?? 0
        self.relatedID = try container.decodeIfPresent(Int64.self, forKey: .relatedID) ?? 0
        self.createdAt = try container.decodeIfPresent(Int64.self, forKey: .createdAt) ?? 0
        self.content = try container.decodeIfPresent(String.self, forKey: .content) ?? ""
        self.state = try container.decodeIfPresent(Int.self, forKey: .state) ?? 0
        self.user = try container.decodeIfPresent(P1UserDTO.self, forKey: .user)
        self.reactions = try container.decodeIfPresent([P1ReactionDTO].self, forKey: .reactions)
    }
}

public struct P1CommentDTO: Decodable, Sendable, Equatable {
    public let id: Int64
    public let mainID: Int64
    public let creatorID: Int
    public let relatedID: Int64
    public let createdAt: Int64
    public let content: String
    public let state: Int
    public let replies: [P1CommentBaseDTO]
    public let user: P1UserDTO?
    public let reactions: [P1ReactionDTO]?

    private enum CodingKeys: String, CodingKey {
        case id, mainID, creatorID, relatedID, createdAt, content, state, replies, user, reactions
    }

    public init(
        id: Int64,
        mainID: Int64,
        creatorID: Int,
        relatedID: Int64,
        createdAt: Int64,
        content: String,
        state: Int,
        replies: [P1CommentBaseDTO] = [],
        user: P1UserDTO? = nil,
        reactions: [P1ReactionDTO]? = nil
    ) {
        self.id = id
        self.mainID = mainID
        self.creatorID = creatorID
        self.relatedID = relatedID
        self.createdAt = createdAt
        self.content = content
        self.state = state
        self.replies = replies
        self.user = user
        self.reactions = reactions
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(Int64.self, forKey: .id)
        self.mainID = try container.decodeIfPresent(Int64.self, forKey: .mainID) ?? 0
        self.creatorID = try container.decodeIfPresent(Int.self, forKey: .creatorID) ?? 0
        self.relatedID = try container.decodeIfPresent(Int64.self, forKey: .relatedID) ?? 0
        self.createdAt = try container.decodeIfPresent(Int64.self, forKey: .createdAt) ?? 0
        self.content = try container.decodeIfPresent(String.self, forKey: .content) ?? ""
        self.state = try container.decodeIfPresent(Int.self, forKey: .state) ?? 0
        self.replies = try container.decodeIfPresent([P1CommentBaseDTO].self, forKey: .replies) ?? []
        self.user = try container.decodeIfPresent(P1UserDTO.self, forKey: .user)
        self.reactions = try container.decodeIfPresent([P1ReactionDTO].self, forKey: .reactions)
    }
}

// MARK: - p1 作品详情关联、角色、推荐与社区模型

public struct P1SubjectRelationTypeDTO: Decodable, Sendable, Equatable {
    public let id: Int
    public let en: String
    public let cn: String
    public let jp: String
    public let desc: String

    private enum CodingKeys: String, CodingKey {
        case id, en, cn, jp, desc
    }

    public init(id: Int, en: String = "", cn: String = "", jp: String = "", desc: String = "") {
        self.id = id
        self.en = en
        self.cn = cn
        self.jp = jp
        self.desc = desc
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(Int.self, forKey: .id)
        self.en = try container.decodeIfPresent(String.self, forKey: .en) ?? ""
        self.cn = try container.decodeIfPresent(String.self, forKey: .cn) ?? ""
        self.jp = try container.decodeIfPresent(String.self, forKey: .jp) ?? ""
        self.desc = try container.decodeIfPresent(String.self, forKey: .desc) ?? ""
    }
}

public struct P1SubjectRelationDTO: Decodable, Sendable, Equatable {
    public let subject: P1SlimSubjectDTO
    public let relation: P1SubjectRelationTypeDTO
    public let order: Int

    private enum CodingKeys: String, CodingKey {
        case subject, relation, order
    }

    public init(subject: P1SlimSubjectDTO, relation: P1SubjectRelationTypeDTO, order: Int = 0) {
        self.subject = subject
        self.relation = relation
        self.order = order
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.subject = try container.decode(P1SlimSubjectDTO.self, forKey: .subject)
        self.relation = try container.decode(P1SubjectRelationTypeDTO.self, forKey: .relation)
        self.order = try container.decodeIfPresent(Int.self, forKey: .order) ?? 0
    }
}

public struct P1CharacterCastDTO: Decodable, Sendable, Equatable {
    public let person: P1SlimPersonDTO
    public let relation: Int
    public let summary: String

    private enum CodingKeys: String, CodingKey {
        case person, relation, summary
    }

    public init(person: P1SlimPersonDTO, relation: Int = 0, summary: String = "") {
        self.person = person
        self.relation = relation
        self.summary = summary
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.person = try container.decode(P1SlimPersonDTO.self, forKey: .person)
        self.relation = try container.decodeIfPresent(Int.self, forKey: .relation) ?? 0
        self.summary = try container.decodeIfPresent(String.self, forKey: .summary) ?? ""
    }
}

public struct P1SubjectCharacterDTO: Decodable, Sendable, Equatable {
    public let character: P1SlimCharacterDTO
    public let casts: [P1CharacterCastDTO]
    public let type: Int
    public let order: Int

    private enum CodingKeys: String, CodingKey {
        case character, casts, type, order
    }

    public init(character: P1SlimCharacterDTO, casts: [P1CharacterCastDTO] = [], type: Int, order: Int = 0) {
        self.character = character
        self.casts = casts
        self.type = type
        self.order = order
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.character = try container.decode(P1SlimCharacterDTO.self, forKey: .character)
        self.casts = try container.decodeIfPresent([P1CharacterCastDTO].self, forKey: .casts) ?? []
        self.type = try container.decodeIfPresent(Int.self, forKey: .type) ?? 0
        self.order = try container.decodeIfPresent(Int.self, forKey: .order) ?? 0
    }
}

public struct P1SubjectRecDTO: Decodable, Sendable, Equatable {
    public let subject: P1SlimSubjectDTO
    public let sim: Double
    public let count: Int

    private enum CodingKeys: String, CodingKey {
        case subject, sim, count
    }

    public init(subject: P1SlimSubjectDTO, sim: Double = 0.0, count: Int = 0) {
        self.subject = subject
        self.sim = sim
        self.count = count
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.subject = try container.decode(P1SlimSubjectDTO.self, forKey: .subject)
        self.sim = try container.decodeIfPresent(Double.self, forKey: .sim) ?? 0.0
        self.count = try container.decodeIfPresent(Int.self, forKey: .count) ?? 0
    }
}

public struct P1SubjectCollectDTO: Decodable, Sendable, Equatable {
    public let user: P1UserDTO
    public let interest: P1SubjectInterestDTO

    public init(user: P1UserDTO, interest: P1SubjectInterestDTO) {
        self.user = user
        self.interest = interest
    }
}

public struct P1SubjectInterestCommentDTO: Decodable, Sendable, Equatable {
    public let id: Int
    public let user: P1UserDTO
    public let type: Int
    public let rate: Int
    public let comment: String
    public let updatedAt: Int64
    public let reactions: [P1ReactionDTO]?

    private enum CodingKeys: String, CodingKey {
        case id, user, type, rate, comment, updatedAt, reactions
    }

    public init(
        id: Int,
        user: P1UserDTO,
        type: Int,
        rate: Int = 0,
        comment: String = "",
        updatedAt: Int64 = 0,
        reactions: [P1ReactionDTO]? = nil
    ) {
        self.id = id
        self.user = user
        self.type = type
        self.rate = rate
        self.comment = comment
        self.updatedAt = updatedAt
        self.reactions = reactions
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(Int.self, forKey: .id)
        self.user = try container.decode(P1UserDTO.self, forKey: .user)
        self.type = try container.decode(Int.self, forKey: .type)
        self.rate = try container.decodeIfPresent(Int.self, forKey: .rate) ?? 0
        self.comment = try container.decodeIfPresent(String.self, forKey: .comment) ?? ""
        self.updatedAt = try container.decodeIfPresent(Int64.self, forKey: .updatedAt) ?? 0
        self.reactions = try container.decodeIfPresent([P1ReactionDTO].self, forKey: .reactions)
    }
}

public struct P1TopicDTO: Decodable, Sendable, Equatable {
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

    private enum CodingKeys: String, CodingKey {
        case id, title, creatorID, creator, parentID, replyCount, createdAt, updatedAt, state, display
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
        display: Int = 0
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
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(Int.self, forKey: .id)
        self.title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        self.creatorID = try container.decodeIfPresent(Int.self, forKey: .creatorID) ?? 0
        self.creator = try container.decodeIfPresent(P1UserDTO.self, forKey: .creator)
        self.parentID = try container.decodeIfPresent(Int.self, forKey: .parentID) ?? 0
        self.replyCount = try container.decodeIfPresent(Int.self, forKey: .replyCount) ?? 0
        self.createdAt = try container.decodeIfPresent(Int64.self, forKey: .createdAt) ?? 0
        self.updatedAt = try container.decodeIfPresent(Int64.self, forKey: .updatedAt) ?? 0
        self.state = try container.decodeIfPresent(Int.self, forKey: .state) ?? 0
        self.display = try container.decodeIfPresent(Int.self, forKey: .display) ?? 0
    }
}

public struct P1SlimBlogEntryDTO: Decodable, Sendable, Equatable {
    public let id: Int
    public let type: Int
    public let uid: Int
    public let user: P1UserDTO?
    public let title: String
    public let icon: String
    public let summary: String
    public let replies: Int
    public let isPublic: Bool
    public let createdAt: Int64
    public let updatedAt: Int64

    private enum CodingKeys: String, CodingKey {
        case id, type, uid, user, title, icon, summary, replies, createdAt, updatedAt
        case isPublic = "public"
    }

    public init(
        id: Int,
        type: Int = 0,
        uid: Int = 0,
        user: P1UserDTO? = nil,
        title: String,
        icon: String = "",
        summary: String = "",
        replies: Int = 0,
        isPublic: Bool = true,
        createdAt: Int64 = 0,
        updatedAt: Int64 = 0
    ) {
        self.id = id
        self.type = type
        self.uid = uid
        self.user = user
        self.title = title
        self.icon = icon
        self.summary = summary
        self.replies = replies
        self.isPublic = isPublic
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(Int.self, forKey: .id)
        self.type = try container.decodeIfPresent(Int.self, forKey: .type) ?? 0
        self.uid = try container.decodeIfPresent(Int.self, forKey: .uid) ?? 0
        self.user = try container.decodeIfPresent(P1UserDTO.self, forKey: .user)
        self.title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        self.icon = try container.decodeIfPresent(String.self, forKey: .icon) ?? ""
        self.summary = try container.decodeIfPresent(String.self, forKey: .summary) ?? ""
        self.replies = try container.decodeIfPresent(Int.self, forKey: .replies) ?? 0
        self.isPublic = try container.decodeIfPresent(Bool.self, forKey: .isPublic) ?? true
        self.createdAt = try container.decodeIfPresent(Int64.self, forKey: .createdAt) ?? 0
        self.updatedAt = try container.decodeIfPresent(Int64.self, forKey: .updatedAt) ?? 0
    }
}

public struct P1SubjectReviewDTO: Decodable, Sendable, Equatable {
    public let id: Int
    public let user: P1UserDTO
    public let entry: P1SlimBlogEntryDTO

    public init(id: Int, user: P1UserDTO, entry: P1SlimBlogEntryDTO) {
        self.id = id
        self.user = user
        self.entry = entry
    }
}

public struct P1SlimIndexDTO: Decodable, Sendable, Equatable {
    public let id: Int
    public let uid: Int
    public let user: P1UserDTO?
    public let type: Int
    public let title: String
    public let isPrivate: Bool
    public let total: Int
    public let createdAt: Int64
    public let updatedAt: Int64

    private enum CodingKeys: String, CodingKey {
        case id, uid, user, type, title, total, createdAt, updatedAt
        case isPrivate = "private"
    }

    public init(
        id: Int,
        uid: Int = 0,
        user: P1UserDTO? = nil,
        type: Int = 0,
        title: String,
        isPrivate: Bool = false,
        total: Int = 0,
        createdAt: Int64 = 0,
        updatedAt: Int64 = 0
    ) {
        self.id = id
        self.uid = uid
        self.user = user
        self.type = type
        self.title = title
        self.isPrivate = isPrivate
        self.total = total
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(Int.self, forKey: .id)
        self.uid = try container.decodeIfPresent(Int.self, forKey: .uid) ?? 0
        self.user = try container.decodeIfPresent(P1UserDTO.self, forKey: .user)
        self.type = try container.decodeIfPresent(Int.self, forKey: .type) ?? 0
        self.title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        self.isPrivate = try container.decodeIfPresent(Bool.self, forKey: .isPrivate) ?? false
        self.total = try container.decodeIfPresent(Int.self, forKey: .total) ?? 0
        self.createdAt = try container.decodeIfPresent(Int64.self, forKey: .createdAt) ?? 0
        self.updatedAt = try container.decodeIfPresent(Int64.self, forKey: .updatedAt) ?? 0
    }
}

// MARK: - p1 首页进度与好友在看模型

public struct P1ProgressSubjectDTO: Decodable, Sendable, Equatable {
    public let id: Int
    public let name: String
    public let nameCN: String
    public let type: Int
    public let images: P1SubjectImagesDTO?
    public let info: String
    public let metaTags: [String]
    public let rating: P1RatingDTO
    public let locked: Bool
    public let nsfw: Bool
    public let eps: Int
    public let volumes: Int
    public let series: Bool
    public let doing: Int
    public let airDate: String
    public let weekday: Int

    private enum CodingKeys: String, CodingKey {
        case id, name, nameCN, type, images, info, metaTags, rating, locked, nsfw
        case eps, volumes, series, doing, airDate, weekday
    }

    public init(
        id: Int,
        name: String,
        nameCN: String = "",
        type: Int,
        images: P1SubjectImagesDTO? = nil,
        info: String = "",
        metaTags: [String] = [],
        rating: P1RatingDTO = P1RatingDTO(),
        locked: Bool = false,
        nsfw: Bool = false,
        eps: Int = 0,
        volumes: Int = 0,
        series: Bool = false,
        doing: Int = 0,
        airDate: String = "",
        weekday: Int = 0
    ) {
        self.id = id
        self.name = name
        self.nameCN = nameCN
        self.type = type
        self.images = images
        self.info = info
        self.metaTags = metaTags
        self.rating = rating
        self.locked = locked
        self.nsfw = nsfw
        self.eps = eps
        self.volumes = volumes
        self.series = series
        self.doing = doing
        self.airDate = airDate
        self.weekday = weekday
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(Int.self, forKey: .id)
        self.name = try container.decode(String.self, forKey: .name)
        self.nameCN = try container.decodeIfPresent(String.self, forKey: .nameCN) ?? ""
        self.type = try container.decode(Int.self, forKey: .type)
        self.images = try container.decodeIfPresent(P1SubjectImagesDTO.self, forKey: .images)
        self.info = try container.decodeIfPresent(String.self, forKey: .info) ?? ""
        self.metaTags = try container.decodeIfPresent([String].self, forKey: .metaTags) ?? []
        self.rating = try container.decodeIfPresent(P1RatingDTO.self, forKey: .rating) ?? P1RatingDTO()
        self.locked = try container.decodeIfPresent(Bool.self, forKey: .locked) ?? false
        self.nsfw = try container.decodeIfPresent(Bool.self, forKey: .nsfw) ?? false
        self.eps = try container.decodeIfPresent(Int.self, forKey: .eps) ?? 0
        self.volumes = try container.decodeIfPresent(Int.self, forKey: .volumes) ?? 0
        self.series = try container.decodeIfPresent(Bool.self, forKey: .series) ?? false
        self.doing = try container.decodeIfPresent(Int.self, forKey: .doing) ?? 0
        self.airDate = try container.decodeIfPresent(String.self, forKey: .airDate) ?? ""
        self.weekday = try container.decodeIfPresent(Int.self, forKey: .weekday) ?? 0
    }
}

public struct P1LastUnwatchedEpisodeDTO: Decodable, Sendable, Equatable {
    public let id: Int
    public let sort: Double

    private enum CodingKeys: String, CodingKey {
        case id, sort
    }

    public init(id: Int, sort: Double = 0.0) {
        self.id = id
        self.sort = sort
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(Int.self, forKey: .id)
        self.sort = try container.decodeIfPresent(Double.self, forKey: .sort) ?? 0.0
    }
}

public struct P1ProgressItemDTO: Decodable, Sendable, Equatable {
    public let subject: P1ProgressSubjectDTO
    public let interest: P1SubjectInterestDTO
    public let percent: Double
    public let todayOnAir: Bool
    public let lastUnwatchedEp: P1LastUnwatchedEpisodeDTO?
    public let eps: [P1EpisodeDTO]

    private enum CodingKeys: String, CodingKey {
        case subject, interest, percent, todayOnAir, lastUnwatchedEp, eps
    }

    public init(
        subject: P1ProgressSubjectDTO,
        interest: P1SubjectInterestDTO,
        percent: Double = 0.0,
        todayOnAir: Bool = false,
        lastUnwatchedEp: P1LastUnwatchedEpisodeDTO? = nil,
        eps: [P1EpisodeDTO] = []
    ) {
        self.subject = subject
        self.interest = interest
        self.percent = percent
        self.todayOnAir = todayOnAir
        self.lastUnwatchedEp = lastUnwatchedEp
        self.eps = eps
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.subject = try container.decode(P1ProgressSubjectDTO.self, forKey: .subject)
        self.interest = try container.decode(P1SubjectInterestDTO.self, forKey: .interest)
        self.percent = try container.decodeIfPresent(Double.self, forKey: .percent) ?? 0.0
        self.todayOnAir = try container.decodeIfPresent(Bool.self, forKey: .todayOnAir) ?? false
        self.lastUnwatchedEp = try container.decodeIfPresent(P1LastUnwatchedEpisodeDTO.self, forKey: .lastUnwatchedEp)
        self.eps = try container.decodeIfPresent([P1EpisodeDTO].self, forKey: .eps) ?? []
    }
}

/// `/p1/home` 聚合响应（仅解码首页需要的 `progress` 区块，跳过其余 600+ KB 无关区块反序列化开销）。
public struct P1HomeResponseDTO: Decodable, Sendable, Equatable {
    public let progress: [P1ProgressItemDTO]

    private enum CodingKeys: String, CodingKey {
        case progress
    }

    public init(progress: [P1ProgressItemDTO] = []) {
        self.progress = progress
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.progress = try container.decodeIfPresent([P1ProgressItemDTO].self, forKey: .progress) ?? []
    }
}

public struct P1FriendSubjectCollectionActivityDTO: Decodable, Sendable, Equatable {
    public let user: P1UserDTO
    public let subject: P1SlimSubjectDTO
    public let collectionType: Int
    public let updatedAt: Int64

    private enum CodingKeys: String, CodingKey {
        case user, subject, collectionType, updatedAt
    }

    public init(user: P1UserDTO, subject: P1SlimSubjectDTO, collectionType: Int = 0, updatedAt: Int64 = 0) {
        self.user = user
        self.subject = subject
        self.collectionType = collectionType
        self.updatedAt = updatedAt
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.user = try container.decode(P1UserDTO.self, forKey: .user)
        self.subject = try container.decode(P1SlimSubjectDTO.self, forKey: .subject)
        self.collectionType = try container.decodeIfPresent(Int.self, forKey: .collectionType) ?? 0
        self.updatedAt = try container.decodeIfPresent(Int64.self, forKey: .updatedAt) ?? 0
    }
}

// MARK: - v0 条目制作人员模型

public struct V0PersonImagesDTO: Decodable, Sendable, Equatable {
    public let large: String
    public let medium: String
    public let small: String
    public let grid: String

    private enum CodingKeys: String, CodingKey {
        case large, medium, small, grid
    }

    public init(large: String = "", medium: String = "", small: String = "", grid: String = "") {
        self.large = large
        self.medium = medium
        self.small = small
        self.grid = grid
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.large = try container.decodeIfPresent(String.self, forKey: .large) ?? ""
        self.medium = try container.decodeIfPresent(String.self, forKey: .medium) ?? ""
        self.small = try container.decodeIfPresent(String.self, forKey: .small) ?? ""
        self.grid = try container.decodeIfPresent(String.self, forKey: .grid) ?? ""
    }
}

public struct V0RelatedPersonDTO: Decodable, Sendable, Equatable {
    public let id: Int
    public let name: String
    public let type: Int
    public let career: [String]
    public let images: V0PersonImagesDTO?
    public let relation: String
    public let eps: String

    private enum CodingKeys: String, CodingKey {
        case id, name, type, career, images, relation, eps
    }

    public init(
        id: Int,
        name: String,
        type: Int = 1,
        career: [String] = [],
        images: V0PersonImagesDTO? = nil,
        relation: String = "",
        eps: String = ""
    ) {
        self.id = id
        self.name = name
        self.type = type
        self.career = career
        self.images = images
        self.relation = relation
        self.eps = eps
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(Int.self, forKey: .id)
        self.name = try container.decode(String.self, forKey: .name)
        self.type = try container.decodeIfPresent(Int.self, forKey: .type) ?? 1
        self.career = try container.decodeIfPresent([String].self, forKey: .career) ?? []
        self.images = try container.decodeIfPresent(V0PersonImagesDTO.self, forKey: .images)
        self.relation = try container.decodeIfPresent(String.self, forKey: .relation) ?? ""
        self.eps = try container.decodeIfPresent(String.self, forKey: .eps) ?? ""
    }
}

// MARK: - 网页「透视」图表结构

/// 网页「透视」页单张图：各组编号 -> 1–10 分人数数组（下标 0 为 1 分，恒为 10 项）。
public struct StatsChartSet: Sendable, Equatable {
    public let counts: [String: [Int]]

    public init(counts: [String: [Int]]) {
        self.counts = counts
    }
}
