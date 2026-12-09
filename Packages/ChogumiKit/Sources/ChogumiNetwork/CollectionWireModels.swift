import ChogumiModel
import Foundation

/// v0 收藏响应中嵌套的简要条目（`SlimSubject`）。
public struct V0SlimSubjectDTO: Decodable, Sendable, Equatable {
    public let id: Int
    public let type: Int
    public let name: String
    public let nameCn: String
    public let shortSummary: String
    public let date: String?
    public let images: V0ImagesDTO?
    public let volumes: Int
    public let eps: Int
    public let collectionTotal: Int
    public let score: Double
    public let rank: Int
    public let tags: [V0TagDTO]

    private enum CodingKeys: String, CodingKey {
        case id, type, name, date, images, volumes, eps, score, rank, tags
        case nameCn = "name_cn"
        case shortSummary = "short_summary"
        case collectionTotal = "collection_total"
    }

    public init(
        id: Int,
        type: Int = 0,
        name: String = "",
        nameCn: String = "",
        shortSummary: String = "",
        date: String? = nil,
        images: V0ImagesDTO? = nil,
        volumes: Int = 0,
        eps: Int = 0,
        collectionTotal: Int = 0,
        score: Double = 0.0,
        rank: Int = 0,
        tags: [V0TagDTO] = []
    ) {
        self.id = id
        self.type = type
        self.name = name
        self.nameCn = nameCn
        self.shortSummary = shortSummary
        self.date = date
        self.images = images
        self.volumes = volumes
        self.eps = eps
        self.collectionTotal = collectionTotal
        self.score = score
        self.rank = rank
        self.tags = tags
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(Int.self, forKey: .id)
        self.type = try container.decodeIfPresent(Int.self, forKey: .type) ?? 0
        self.name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        self.nameCn = try container.decodeIfPresent(String.self, forKey: .nameCn) ?? ""
        self.shortSummary = try container.decodeIfPresent(String.self, forKey: .shortSummary) ?? ""
        self.date = try container.decodeIfPresent(String.self, forKey: .date)
        self.images = try container.decodeIfPresent(V0ImagesDTO.self, forKey: .images)
        self.volumes = try container.decodeIfPresent(Int.self, forKey: .volumes) ?? 0
        self.eps = try container.decodeIfPresent(Int.self, forKey: .eps) ?? 0
        self.collectionTotal = try container.decodeIfPresent(Int.self, forKey: .collectionTotal) ?? 0
        self.score = try container.decodeIfPresent(Double.self, forKey: .score) ?? 0.0
        self.rank = try container.decodeIfPresent(Int.self, forKey: .rank) ?? 0
        self.tags = try container.decodeIfPresent([V0TagDTO].self, forKey: .tags) ?? []
    }
}

/// v0 用户单条收藏记录。
public struct V0UserCollectionDTO: Decodable, Sendable, Equatable {
    public let subjectId: Int
    public let subjectType: Int
    public let rate: Int
    public let type: Int
    public let comment: String
    public let tags: [String]
    public let epStatus: Int
    public let volStatus: Int
    public let updatedAt: String
    public let isPrivate: Bool
    public let subject: V0SlimSubjectDTO?

    private enum CodingKeys: String, CodingKey {
        case rate, type, comment, tags, subject
        case subjectId = "subject_id"
        case subjectType = "subject_type"
        case epStatus = "ep_status"
        case volStatus = "vol_status"
        case updatedAt = "updated_at"
        case isPrivate = "private"
    }

    public init(
        subjectId: Int,
        subjectType: Int,
        rate: Int = 0,
        type: Int,
        comment: String = "",
        tags: [String] = [],
        epStatus: Int = 0,
        volStatus: Int = 0,
        updatedAt: String = "",
        isPrivate: Bool = false,
        subject: V0SlimSubjectDTO? = nil
    ) {
        self.subjectId = subjectId
        self.subjectType = subjectType
        self.rate = rate
        self.type = type
        self.comment = comment
        self.tags = tags
        self.epStatus = epStatus
        self.volStatus = volStatus
        self.updatedAt = updatedAt
        self.isPrivate = isPrivate
        self.subject = subject
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.subjectId = try container.decode(Int.self, forKey: .subjectId)
        self.subjectType = try container.decode(Int.self, forKey: .subjectType)
        self.rate = try container.decodeIfPresent(Int.self, forKey: .rate) ?? 0
        self.type = try container.decode(Int.self, forKey: .type)
        self.comment = try container.decodeIfPresent(String.self, forKey: .comment) ?? ""
        self.tags = try container.decodeIfPresent([String].self, forKey: .tags) ?? []
        self.epStatus = try container.decodeIfPresent(Int.self, forKey: .epStatus) ?? 0
        self.volStatus = try container.decodeIfPresent(Int.self, forKey: .volStatus) ?? 0
        self.updatedAt = try container.decodeIfPresent(String.self, forKey: .updatedAt) ?? ""
        self.isPrivate = try container.decodeIfPresent(Bool.self, forKey: .isPrivate) ?? false
        self.subject = try container.decodeIfPresent(V0SlimSubjectDTO.self, forKey: .subject)
    }
}

/// v0 收藏创建 / 部分更新请求体；`nil` 字段不序列化，空字符串 / 空数组显式发送。
public struct V0CollectionModifyDTO: Encodable, Sendable, Equatable {
    public let type: Int?
    public let rate: Int?
    public let epStatus: Int?
    public let volStatus: Int?
    public let comment: String?
    public let isPrivate: Bool?
    public let tags: [String]?

    private enum CodingKeys: String, CodingKey {
        case type, rate, comment, tags
        case epStatus = "ep_status"
        case volStatus = "vol_status"
        case isPrivate = "private"
    }

    public var isEmpty: Bool {
        type == nil &&
            rate == nil &&
            epStatus == nil &&
            volStatus == nil &&
            comment == nil &&
            isPrivate == nil &&
            tags == nil
    }

    public init(
        type: Int? = nil,
        rate: Int? = nil,
        epStatus: Int? = nil,
        volStatus: Int? = nil,
        comment: String? = nil,
        isPrivate: Bool? = nil,
        tags: [String]? = nil
    ) {
        self.type = type
        self.rate = rate
        self.epStatus = epStatus
        self.volStatus = volStatus
        self.comment = comment
        self.isPrivate = isPrivate
        self.tags = tags
    }
}

/// v0 章节 DTO。
public struct V0EpisodeDTO: Decodable, Sendable, Equatable {
    public let id: Int
    public let subjectId: Int
    public let type: Int
    public let name: String
    public let nameCn: String
    public let sort: Double
    public let ep: Double?
    public let airdate: String
    public let comment: Int
    public let duration: String
    public let desc: String
    public let disc: Int
    public let durationSeconds: Int

    private enum CodingKeys: String, CodingKey {
        case id, type, name, sort, ep, airdate, comment, duration, desc, disc
        case subjectId = "subject_id"
        case nameCn = "name_cn"
        case durationSeconds = "duration_seconds"
    }

    public init(
        id: Int,
        subjectId: Int = 0,
        type: Int = 0,
        name: String = "",
        nameCn: String = "",
        sort: Double = 0.0,
        ep: Double? = nil,
        airdate: String = "",
        comment: Int = 0,
        duration: String = "",
        desc: String = "",
        disc: Int = 0,
        durationSeconds: Int = 0
    ) {
        self.id = id
        self.subjectId = subjectId
        self.type = type
        self.name = name
        self.nameCn = nameCn
        self.sort = sort
        self.ep = ep
        self.airdate = airdate
        self.comment = comment
        self.duration = duration
        self.desc = desc
        self.disc = disc
        self.durationSeconds = durationSeconds
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(Int.self, forKey: .id)
        self.subjectId = try container.decodeIfPresent(Int.self, forKey: .subjectId) ?? 0
        self.type = try container.decodeIfPresent(Int.self, forKey: .type) ?? 0
        self.name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        self.nameCn = try container.decodeIfPresent(String.self, forKey: .nameCn) ?? ""
        self.sort = try container.decodeIfPresent(Double.self, forKey: .sort) ?? 0.0
        self.ep = try container.decodeIfPresent(Double.self, forKey: .ep)
        self.airdate = try container.decodeIfPresent(String.self, forKey: .airdate) ?? ""
        self.comment = try container.decodeIfPresent(Int.self, forKey: .comment) ?? 0
        self.duration = try container.decodeIfPresent(String.self, forKey: .duration) ?? ""
        self.desc = try container.decodeIfPresent(String.self, forKey: .desc) ?? ""
        self.disc = try container.decodeIfPresent(Int.self, forKey: .disc) ?? 0
        self.durationSeconds = try container.decodeIfPresent(Int.self, forKey: .durationSeconds) ?? 0
    }

    public func toDomain(fallbackSubjectId: Int? = nil) -> EpisodeBo {
        EpisodeBo(
            id: id,
            subjectId: subjectId > 0 ? subjectId : (fallbackSubjectId ?? 0),
            type: type,
            name: name,
            nameCn: nameCn,
            sort: sort,
            ep: ep,
            airdate: airdate,
            comment: comment,
            desc: desc,
            disc: disc,
            duration: duration,
            durationSeconds: durationSeconds
        )
    }
}

public struct V0EpisodeStatusDTO: Encodable, Sendable, Equatable {
    public let type: Int

    public init(type: Int) {
        self.type = type
    }
}

public struct V0BatchEpisodeStatusDTO: Encodable, Sendable, Equatable {
    public let episodeIds: [Int]
    public let type: Int

    private enum CodingKeys: String, CodingKey {
        case episodeIds = "episode_id"
        case type
    }

    public init(episodeIds: [Int], type: Int) {
        self.episodeIds = episodeIds
        self.type = type
    }
}

public struct V0UserEpisodeCollectionDTO: Decodable, Sendable, Equatable {
    public let episode: V0EpisodeDTO
    public let type: Int
    public let updatedAt: Int64

    private enum CodingKeys: String, CodingKey {
        case episode, type
        case updatedAt = "updated_at"
    }

    public init(episode: V0EpisodeDTO, type: Int, updatedAt: Int64 = 0) {
        self.episode = episode
        self.type = type
        self.updatedAt = updatedAt
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.episode = try container.decode(V0EpisodeDTO.self, forKey: .episode)
        self.type = try container.decodeIfPresent(Int.self, forKey: .type) ?? 0
        self.updatedAt = try container.decodeIfPresent(Int64.self, forKey: .updatedAt) ?? 0
    }
}

/// p1 简要条目附带的收藏摘要（不含完整进度与私密性时，禁止覆盖本地完整收藏行）。
public struct P1SubjectInterestDTO: Decodable, Sendable, Equatable {
    public let type: Int
    public let rate: Int
    public let tags: [String]
    public let comment: String
    public let epStatus: Int
    public let volStatus: Int
    public let isPrivate: Bool
    /// Unix 秒。
    public let updatedAt: Int64

    private enum CodingKeys: String, CodingKey {
        case type, rate, tags, comment, epStatus, volStatus, updatedAt
        case isPrivate = "private"
    }

    public init(
        type: Int,
        rate: Int = 0,
        tags: [String] = [],
        comment: String = "",
        epStatus: Int = 0,
        volStatus: Int = 0,
        isPrivate: Bool = false,
        updatedAt: Int64 = 0
    ) {
        self.type = type
        self.rate = rate
        self.tags = tags
        self.comment = comment
        self.epStatus = epStatus
        self.volStatus = volStatus
        self.isPrivate = isPrivate
        self.updatedAt = updatedAt
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.type = try container.decode(Int.self, forKey: .type)
        self.rate = try container.decodeIfPresent(Int.self, forKey: .rate) ?? 0
        self.tags = try container.decodeIfPresent([String].self, forKey: .tags) ?? []
        self.comment = try container.decodeIfPresent(String.self, forKey: .comment) ?? ""
        self.epStatus = try container.decodeIfPresent(Int.self, forKey: .epStatus) ?? 0
        self.volStatus = try container.decodeIfPresent(Int.self, forKey: .volStatus) ?? 0
        self.isPrivate = try container.decodeIfPresent(Bool.self, forKey: .isPrivate) ?? false
        self.updatedAt = try container.decodeIfPresent(Int64.self, forKey: .updatedAt) ?? 0
    }
}

/// p1 每日放送条目项。
public struct P1CalendarItemDTO: Decodable, Sendable, Equatable {
    public let subject: P1SlimSubjectDTO
    public let watchers: Int

    private enum CodingKeys: String, CodingKey {
        case subject, watchers
    }

    public init(subject: P1SlimSubjectDTO, watchers: Int = 0) {
        self.subject = subject
        self.watchers = watchers
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.subject = try container.decode(P1SlimSubjectDTO.self, forKey: .subject)
        self.watchers = try container.decodeIfPresent(Int.self, forKey: .watchers) ?? 0
    }
}

/// bangumi-data 原始文件结构（仅解析放送时刻相关字段）。
public struct BangumiDataDTO: Decodable, Sendable, Equatable {
    public let items: [BangumiDataItemDTO]

    private enum CodingKeys: String, CodingKey {
        case items
    }

    public init(items: [BangumiDataItemDTO] = []) {
        self.items = items
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.items = try container.decodeIfPresent([BangumiDataItemDTO].self, forKey: .items) ?? []
    }
}

public struct BangumiDataItemDTO: Decodable, Sendable, Equatable {
    public let begin: String
    public let broadcast: String?
    public let sites: [BangumiDataSiteDTO]

    private enum CodingKeys: String, CodingKey {
        case begin, broadcast, sites
    }

    public init(begin: String = "", broadcast: String? = nil, sites: [BangumiDataSiteDTO] = []) {
        self.begin = begin
        self.broadcast = broadcast
        self.sites = sites
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.begin = try container.decodeIfPresent(String.self, forKey: .begin) ?? ""
        self.broadcast = try container.decodeIfPresent(String.self, forKey: .broadcast)
        self.sites = try container.decodeIfPresent([BangumiDataSiteDTO].self, forKey: .sites) ?? []
    }
}

public struct BangumiDataSiteDTO: Decodable, Sendable, Equatable {
    public let site: String
    public let id: String?

    private enum CodingKeys: String, CodingKey {
        case site, id
    }

    public init(site: String = "", id: String? = nil) {
        self.site = site
        self.id = id
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.site = try container.decodeIfPresent(String.self, forKey: .site) ?? ""
        if let strId = try? container.decodeIfPresent(String.self, forKey: .id) {
            self.id = strId
        } else if let intId = try? container.decodeIfPresent(Int64.self, forKey: .id) {
            self.id = String(intId)
        } else {
            self.id = nil
        }
    }
}
