import Foundation

// MARK: - v0 条目搜索请求与响应模型（snake_case）

public struct V0SearchFilterDTO: Codable, Sendable, Equatable {
    public let type: [Int]?
    public let tag: [String]?
    public let airDate: [String]?
    public let rating: [String]?
    public let nsfw: Bool?
    public let metaTags: [String]?
    public let ratingCount: [String]?
    public let rank: [String]?

    public init(
        type: [Int]? = nil,
        tag: [String]? = nil,
        airDate: [String]? = nil,
        rating: [String]? = nil,
        nsfw: Bool? = nil,
        metaTags: [String]? = nil,
        ratingCount: [String]? = nil,
        rank: [String]? = nil
    ) {
        self.type = type
        self.tag = tag
        self.airDate = airDate
        self.rating = rating
        self.nsfw = nsfw
        self.metaTags = metaTags
        self.ratingCount = ratingCount
        self.rank = rank
    }

    enum CodingKeys: String, CodingKey {
        case type
        case tag
        case airDate = "air_date"
        case rating
        case nsfw
        case metaTags = "meta_tags"
        case ratingCount = "rating_count"
        case rank
    }
}

public struct V0SearchRequestDTO: Codable, Sendable, Equatable {
    public let keyword: String
    public let sort: String
    public let filter: V0SearchFilterDTO?

    public init(keyword: String, sort: String = "match", filter: V0SearchFilterDTO? = nil) {
        self.keyword = keyword
        self.sort = sort
        self.filter = filter
    }
}

public struct V0ImagesDTO: Decodable, Sendable, Equatable {
    public let large: String
    public let common: String
    public let medium: String
    public let small: String
    public let grid: String

    public init(
        large: String = "",
        common: String = "",
        medium: String = "",
        small: String = "",
        grid: String = ""
    ) {
        self.large = large
        self.common = common
        self.medium = medium
        self.small = small
        self.grid = grid
    }

    private enum CodingKeys: String, CodingKey {
        case large, common, medium, small, grid
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.large = try container.decodeIfPresent(String.self, forKey: .large) ?? ""
        self.common = try container.decodeIfPresent(String.self, forKey: .common) ?? ""
        self.medium = try container.decodeIfPresent(String.self, forKey: .medium) ?? ""
        self.small = try container.decodeIfPresent(String.self, forKey: .small) ?? ""
        self.grid = try container.decodeIfPresent(String.self, forKey: .grid) ?? ""
    }
}

public struct V0RatingDTO: Decodable, Sendable, Equatable {
    public let rank: Int
    public let total: Int
    public let score: Double
    public let count: [String: Int]

    public init(rank: Int = 0, total: Int = 0, score: Double = 0.0, count: [String: Int] = [:]) {
        self.rank = rank
        self.total = total
        self.score = score
        self.count = count
    }

    private enum CodingKeys: String, CodingKey {
        case rank, total, score, count
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.rank = try container.decodeIfPresent(Int.self, forKey: .rank) ?? 0
        self.total = try container.decodeIfPresent(Int.self, forKey: .total) ?? 0
        self.score = try container.decodeIfPresent(Double.self, forKey: .score) ?? 0.0
        self.count = try container.decodeIfPresent([String: Int].self, forKey: .count) ?? [:]
    }
}

public struct V0SubjectCollectionCountDTO: Decodable, Sendable, Equatable {
    public let wish: Int
    public let collect: Int
    public let doing: Int
    public let onHold: Int
    public let dropped: Int

    public init(wish: Int = 0, collect: Int = 0, doing: Int = 0, onHold: Int = 0, dropped: Int = 0) {
        self.wish = wish
        self.collect = collect
        self.doing = doing
        self.onHold = onHold
        self.dropped = dropped
    }

    private enum CodingKeys: String, CodingKey {
        case wish, collect, doing
        case onHold = "on_hold"
        case dropped
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.wish = try container.decodeIfPresent(Int.self, forKey: .wish) ?? 0
        self.collect = try container.decodeIfPresent(Int.self, forKey: .collect) ?? 0
        self.doing = try container.decodeIfPresent(Int.self, forKey: .doing) ?? 0
        self.onHold = try container.decodeIfPresent(Int.self, forKey: .onHold) ?? 0
        self.dropped = try container.decodeIfPresent(Int.self, forKey: .dropped) ?? 0
    }
}

public struct V0TagDTO: Decodable, Sendable, Equatable {
    public let name: String
    public let count: Int
    public let totalCount: Int

    public init(name: String = "", count: Int = 0, totalCount: Int = 0) {
        self.name = name
        self.count = count
        self.totalCount = totalCount
    }

    private enum CodingKeys: String, CodingKey {
        case name, count
        case totalCount = "total_count"
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        self.count = try container.decodeIfPresent(Int.self, forKey: .count) ?? 0
        self.totalCount = try container.decodeIfPresent(Int.self, forKey: .totalCount) ?? 0
    }
}

public struct V0InfoboxEntryDTO: Decodable, Sendable, Equatable {
    public let k: String?
    public let v: String

    public init(k: String? = nil, v: String = "") {
        self.k = k
        self.v = v
    }

    private enum CodingKeys: String, CodingKey {
        case k, v
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.k = try container.decodeIfPresent(String.self, forKey: .k)
        if let strVal = try? container.decodeIfPresent(String.self, forKey: .v) {
            self.v = strVal
        } else if let intVal = try? container.decodeIfPresent(Int64.self, forKey: .v) {
            self.v = String(intVal)
        } else if let doubleVal = try? container.decodeIfPresent(Double.self, forKey: .v) {
            self.v = String(doubleVal)
        } else {
            self.v = ""
        }
    }
}

public enum V0InfoboxValueDTO: Decodable, Sendable, Equatable {
    case text(String)
    case list([V0InfoboxEntryDTO])

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .text("")
            return
        }
        if let text = try? container.decode(String.self) {
            self = .text(text)
            return
        }
        if let intVal = try? container.decode(Int64.self) {
            self = .text(String(intVal))
            return
        }
        if let doubleVal = try? container.decode(Double.self) {
            self = .text(String(doubleVal))
            return
        }
        if let entries = try? container.decode([V0InfoboxEntryDTO].self) {
            self = .list(entries)
            return
        }
        throw DecodingError.typeMismatch(
            V0InfoboxValueDTO.self,
            DecodingError.Context(
                codingPath: decoder.codingPath,
                debugDescription: "infobox value 必须为字符串、数值或键值数组"
            )
        )
    }
}

public struct V0InfoboxItemDTO: Decodable, Sendable, Equatable {
    public let key: String
    public let value: V0InfoboxValueDTO

    private enum CodingKeys: String, CodingKey {
        case key, value
    }

    public init(key: String = "", value: V0InfoboxValueDTO = .text("")) {
        self.key = key
        self.value = value
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.key = try container.decodeIfPresent(String.self, forKey: .key) ?? ""
        self.value = try container.decodeIfPresent(V0InfoboxValueDTO.self, forKey: .value) ?? .text("")
    }
}

public struct V0SubjectDTO: Decodable, Sendable, Equatable {
    public let id: Int
    public let type: Int
    public let name: String
    public let nameCn: String
    public let summary: String
    public let series: Bool
    public let nsfw: Bool
    public let locked: Bool
    public let date: String?
    public let platform: String
    public let images: V0ImagesDTO
    public let volumes: Int
    public let eps: Int
    public let totalEpisodes: Int
    public let rating: V0RatingDTO
    public let collection: V0SubjectCollectionCountDTO
    public let metaTags: [String]
    public let tags: [V0TagDTO]
    public let infobox: [V0InfoboxItemDTO]?

    public init(
        id: Int,
        type: Int,
        name: String,
        nameCn: String = "",
        summary: String = "",
        series: Bool = false,
        nsfw: Bool = false,
        locked: Bool = false,
        date: String? = nil,
        platform: String = "",
        images: V0ImagesDTO = V0ImagesDTO(),
        volumes: Int = 0,
        eps: Int = 0,
        totalEpisodes: Int = 0,
        rating: V0RatingDTO = V0RatingDTO(),
        collection: V0SubjectCollectionCountDTO = V0SubjectCollectionCountDTO(),
        metaTags: [String] = [],
        tags: [V0TagDTO] = [],
        infobox: [V0InfoboxItemDTO]? = nil
    ) {
        self.id = id
        self.type = type
        self.name = name
        self.nameCn = nameCn
        self.summary = summary
        self.series = series
        self.nsfw = nsfw
        self.locked = locked
        self.date = date
        self.platform = platform
        self.images = images
        self.volumes = volumes
        self.eps = eps
        self.totalEpisodes = totalEpisodes
        self.rating = rating
        self.collection = collection
        self.metaTags = metaTags
        self.tags = tags
        self.infobox = infobox
    }

    private enum CodingKeys: String, CodingKey {
        case id, type, name
        case nameCn = "name_cn"
        case summary, series, nsfw, locked, date, platform, images, volumes, eps
        case totalEpisodes = "total_episodes"
        case rating, collection
        case metaTags = "meta_tags"
        case tags, infobox
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(Int.self, forKey: .id)
        self.type = try container.decode(Int.self, forKey: .type)
        self.name = try container.decode(String.self, forKey: .name)
        self.nameCn = try container.decodeIfPresent(String.self, forKey: .nameCn) ?? ""
        self.summary = try container.decodeIfPresent(String.self, forKey: .summary) ?? ""
        self.series = try container.decodeIfPresent(Bool.self, forKey: .series) ?? false
        self.nsfw = try container.decodeIfPresent(Bool.self, forKey: .nsfw) ?? false
        self.locked = try container.decodeIfPresent(Bool.self, forKey: .locked) ?? false
        self.date = try container.decodeIfPresent(String.self, forKey: .date)
        self.platform = try container.decodeIfPresent(String.self, forKey: .platform) ?? ""
        self.images = try container.decodeIfPresent(V0ImagesDTO.self, forKey: .images) ?? V0ImagesDTO()
        self.volumes = try container.decodeIfPresent(Int.self, forKey: .volumes) ?? 0
        self.eps = try container.decodeIfPresent(Int.self, forKey: .eps) ?? 0
        self.totalEpisodes = try container.decodeIfPresent(Int.self, forKey: .totalEpisodes) ?? 0
        self.rating = try container.decodeIfPresent(V0RatingDTO.self, forKey: .rating) ?? V0RatingDTO()
        self.collection = try container.decodeIfPresent(V0SubjectCollectionCountDTO.self, forKey: .collection)
            ?? V0SubjectCollectionCountDTO()
        self.metaTags = try container.decodeIfPresent([String].self, forKey: .metaTags) ?? []
        self.tags = try container.decodeIfPresent([V0TagDTO].self, forKey: .tags) ?? []
        self.infobox = try container.decodeIfPresent([V0InfoboxItemDTO].self, forKey: .infobox)
    }
}

// MARK: - p1 搜索、浏览、标签目录与隐私模型（camelCase）

public struct P1SubjectImagesDTO: Decodable, Sendable, Equatable {
    public let large: String
    public let common: String
    public let medium: String
    public let small: String
    public let grid: String

    private enum CodingKeys: String, CodingKey {
        case large, common, medium, small, grid
    }

    public init(
        large: String = "",
        common: String = "",
        medium: String = "",
        small: String = "",
        grid: String = ""
    ) {
        self.large = large
        self.common = common
        self.medium = medium
        self.small = small
        self.grid = grid
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.large = try container.decodeIfPresent(String.self, forKey: .large) ?? ""
        self.common = try container.decodeIfPresent(String.self, forKey: .common) ?? ""
        self.medium = try container.decodeIfPresent(String.self, forKey: .medium) ?? ""
        self.small = try container.decodeIfPresent(String.self, forKey: .small) ?? ""
        self.grid = try container.decodeIfPresent(String.self, forKey: .grid) ?? ""
    }
}

public struct P1PersonImagesDTO: Decodable, Sendable, Equatable {
    public let large: String
    public let medium: String
    public let small: String
    public let grid: String

    private enum CodingKeys: String, CodingKey {
        case large, medium, small, grid
    }

    public init(
        large: String = "",
        medium: String = "",
        small: String = "",
        grid: String = ""
    ) {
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

public struct P1RatingDTO: Decodable, Sendable, Equatable {
    public let rank: Int
    public let count: [Int]
    public let score: Double
    public let total: Int

    public init(rank: Int = 0, count: [Int] = [], score: Double = 0.0, total: Int = 0) {
        self.rank = rank
        self.count = count
        self.score = score
        self.total = total
    }

    private enum CodingKeys: String, CodingKey {
        case rank, count, score, total
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.rank = try container.decodeIfPresent(Int.self, forKey: .rank) ?? 0
        self.count = try container.decodeIfPresent([Int].self, forKey: .count) ?? []
        self.score = try container.decodeIfPresent(Double.self, forKey: .score) ?? 0.0
        self.total = try container.decodeIfPresent(Int.self, forKey: .total) ?? 0
    }
}

public struct P1SlimSubjectDTO: Decodable, Sendable, Equatable {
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
    public let interest: P1SubjectInterestDTO?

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
        interest: P1SubjectInterestDTO? = nil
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
        self.interest = interest
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, nameCN, type, images, info, metaTags, rating, locked, nsfw, interest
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
        self.interest = try container.decodeIfPresent(P1SubjectInterestDTO.self, forKey: .interest)
    }
}

public struct P1SubjectSearchFilterDTO: Codable, Sendable, Equatable {
    public let type: [Int]?
    public let tags: [String]?
    public let metaTags: [String]?
    public let date: [String]?
    public let rating: [String]?
    public let rank: [String]?
    public let nsfw: Bool?

    public init(
        type: [Int]? = nil,
        tags: [String]? = nil,
        metaTags: [String]? = nil,
        date: [String]? = nil,
        rating: [String]? = nil,
        rank: [String]? = nil,
        nsfw: Bool? = nil
    ) {
        self.type = type
        self.tags = tags
        self.metaTags = metaTags
        self.date = date
        self.rating = rating
        self.rank = rank
        self.nsfw = nsfw
    }
}

public struct P1SearchSubjectRequestDTO: Codable, Sendable, Equatable {
    public let keyword: String
    public let sort: String?
    public let filter: P1SubjectSearchFilterDTO?

    public init(keyword: String, sort: String? = nil, filter: P1SubjectSearchFilterDTO? = nil) {
        self.keyword = keyword
        self.sort = sort
        self.filter = filter
    }
}

public struct P1CharacterSearchFilterDTO: Codable, Sendable, Equatable {
    public let nsfw: Bool?

    public init(nsfw: Bool? = nil) {
        self.nsfw = nsfw
    }
}

public struct P1SearchCharacterRequestDTO: Codable, Sendable, Equatable {
    public let keyword: String
    public let filter: P1CharacterSearchFilterDTO?

    public init(keyword: String, filter: P1CharacterSearchFilterDTO? = nil) {
        self.keyword = keyword
        self.filter = filter
    }
}

public struct P1SlimCharacterDTO: Decodable, Sendable, Equatable {
    public let id: Int
    public let name: String
    public let nameCN: String
    public let role: Int
    public let info: String
    public let images: P1PersonImagesDTO?
    public let comment: Int
    public let lock: Bool
    public let nsfw: Bool

    public init(
        id: Int,
        name: String,
        nameCN: String = "",
        role: Int = 1,
        info: String = "",
        images: P1PersonImagesDTO? = nil,
        comment: Int = 0,
        lock: Bool = false,
        nsfw: Bool = false
    ) {
        self.id = id
        self.name = name
        self.nameCN = nameCN
        self.role = role
        self.info = info
        self.images = images
        self.comment = comment
        self.lock = lock
        self.nsfw = nsfw
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, nameCN, role, info, images, comment, lock, nsfw
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(Int.self, forKey: .id)
        self.name = try container.decode(String.self, forKey: .name)
        self.nameCN = try container.decodeIfPresent(String.self, forKey: .nameCN) ?? ""
        self.role = try container.decodeIfPresent(Int.self, forKey: .role) ?? 1
        self.info = try container.decodeIfPresent(String.self, forKey: .info) ?? ""
        self.images = try container.decodeIfPresent(P1PersonImagesDTO.self, forKey: .images)
        self.comment = try container.decodeIfPresent(Int.self, forKey: .comment) ?? 0
        self.lock = try container.decodeIfPresent(Bool.self, forKey: .lock) ?? false
        self.nsfw = try container.decodeIfPresent(Bool.self, forKey: .nsfw) ?? false
    }
}

public struct P1SearchPersonRequestDTO: Codable, Sendable, Equatable {
    public let keyword: String

    public init(keyword: String) {
        self.keyword = keyword
    }
}

public struct P1SlimPersonDTO: Decodable, Sendable, Equatable {
    public let id: Int
    public let name: String
    public let nameCN: String
    public let type: Int
    public let info: String
    public let career: [String]
    public let images: P1PersonImagesDTO?
    public let comment: Int
    public let lock: Bool
    public let nsfw: Bool

    public init(
        id: Int,
        name: String,
        nameCN: String = "",
        type: Int = 1,
        info: String = "",
        career: [String] = [],
        images: P1PersonImagesDTO? = nil,
        comment: Int = 0,
        lock: Bool = false,
        nsfw: Bool = false
    ) {
        self.id = id
        self.name = name
        self.nameCN = nameCN
        self.type = type
        self.info = info
        self.career = career
        self.images = images
        self.comment = comment
        self.lock = lock
        self.nsfw = nsfw
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, nameCN, type, info, career, images, comment, lock, nsfw
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(Int.self, forKey: .id)
        self.name = try container.decode(String.self, forKey: .name)
        self.nameCN = try container.decodeIfPresent(String.self, forKey: .nameCN) ?? ""
        self.type = try container.decodeIfPresent(Int.self, forKey: .type) ?? 1
        self.info = try container.decodeIfPresent(String.self, forKey: .info) ?? ""
        self.career = try container.decodeIfPresent([String].self, forKey: .career) ?? []
        self.images = try container.decodeIfPresent(P1PersonImagesDTO.self, forKey: .images)
        self.comment = try container.decodeIfPresent(Int.self, forKey: .comment) ?? 0
        self.lock = try container.decodeIfPresent(Bool.self, forKey: .lock) ?? false
        self.nsfw = try container.decodeIfPresent(Bool.self, forKey: .nsfw) ?? false
    }
}

public struct P1SubjectTagDTO: Decodable, Sendable, Equatable {
    public let name: String
    public let count: Int

    private enum CodingKeys: String, CodingKey {
        case name, count
    }

    public init(name: String = "", count: Int = 0) {
        self.name = name
        self.count = count
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        self.count = try container.decodeIfPresent(Int.self, forKey: .count) ?? 0
    }
}

public struct P1PrivacyPreferencesDTO: Decodable, Sendable, Equatable {
    public let showNsfwSubject: Bool
    public let canSetNsfwSubject: Bool
    public let allowNsfw: Bool

    private enum CodingKeys: String, CodingKey {
        case showNsfwSubject, canSetNsfwSubject, allowNsfw
    }

    public init(
        showNsfwSubject: Bool = false,
        canSetNsfwSubject: Bool = false,
        allowNsfw: Bool = false
    ) {
        self.showNsfwSubject = showNsfwSubject
        self.canSetNsfwSubject = canSetNsfwSubject
        self.allowNsfw = allowNsfw
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.showNsfwSubject = try container.decodeIfPresent(Bool.self, forKey: .showNsfwSubject) ?? false
        self.canSetNsfwSubject = try container.decodeIfPresent(Bool.self, forKey: .canSetNsfwSubject) ?? false
        self.allowNsfw = try container.decodeIfPresent(Bool.self, forKey: .allowNsfw) ?? false
    }
}

public struct P1PrivacyDTO: Decodable, Sendable, Equatable {
    public let preferences: P1PrivacyPreferencesDTO

    private enum CodingKeys: String, CodingKey {
        case preferences
    }

    public init(preferences: P1PrivacyPreferencesDTO = P1PrivacyPreferencesDTO()) {
        self.preferences = preferences
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.preferences = try container.decodeIfPresent(P1PrivacyPreferencesDTO.self, forKey: .preferences)
            ?? P1PrivacyPreferencesDTO()
    }
}
