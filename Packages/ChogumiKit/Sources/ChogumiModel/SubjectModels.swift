import Foundation

/// 条目类型枚举（服务端无 5）。
public enum SubjectType: Int, Codable, Sendable, Equatable, Hashable, CaseIterable {
    case unknown = 0
    case book = 1
    case anime = 2
    case music = 3
    case game = 4
    case real = 6

    /// 全应用统一的内容分区展示顺序。
    public static let contentDomains: [SubjectType] = [.anime, .book, .game, .music, .real]

    public static func from(_ value: Int) -> SubjectType? {
        Self(rawValue: value)
    }

    public var concreteOrNil: SubjectType? {
        self == .unknown ? nil : self
    }

    /// 用于组合键与序列化标识的稳定大写枚举名。
    public var presetKeyName: String {
        switch self {
        case .unknown: "UNKNOWN"
        case .book: "BOOK"
        case .anime: "ANIME"
        case .music: "MUSIC"
        case .game: "GAME"
        case .real: "REAL"
        }
    }
}

public extension Optional where Wrapped == SubjectType {
    /// 「全部」（`nil`）与 `.unknown` 均视为没有具体类型。
    var concreteOrNil: SubjectType? {
        self?.concreteOrNil
    }
}

/// 统一条目显示名规则：中文名非空白优先，否则回落原名。
public func displayNameOf(name: String, nameCn: String) -> String {
    nameCn.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? name : nameCn
}

/// 用户显示名：昵称 -> 用户名 -> `#uid`。
public func userDisplayNameOf(username: String, nickname: String, uid: Int) -> String {
    if !nickname.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        return nickname
    }
    if !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        return username
    }
    return "#\(uid)"
}

/// 用户的路由/链接标识：优先 `username`，为空时退回数字 UID 字符串。
public func userKeyOf(username: String, uid: Int) -> String {
    let trimmed = username.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? String(uid) : trimmed
}

/// 从条目 `date` 文本解析出的年月，用于排序与年表分组。
public struct SubjectYearMonth: Comparable, Sendable, Equatable, Hashable {
    public let year: Int
    public let month: Int?

    public init(year: Int, month: Int?) {
        self.year = year
        self.month = month
    }

    public static func < (lhs: SubjectYearMonth, rhs: SubjectYearMonth) -> Bool {
        if lhs.year != rhs.year {
            return lhs.year < rhs.year
        }
        return (lhs.month ?? 0) < (rhs.month ?? 0)
    }
}

private let subjectDateRegex: NSRegularExpression? = try? NSRegularExpression(
    pattern: #"(?<!\d)(\d{4})\s*(?:年\s*(?:(\d{1,2})\s*月)?|[-/.]\s*(\d{1,2})(?!\d))"#
)

/// 解析 `YYYY-MM-DD`、`YYYY 年 M 月`、`YYYY/MM` 等日期文本；裸四位数字不匹配。
public func parseSubjectYearMonth(_ text: String) -> SubjectYearMonth? {
    guard let regex = subjectDateRegex else { return nil }
    let nsText = text as NSString
    let matches = regex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
    for match in matches {
        let yearRange = match.range(at: 1)
        guard yearRange.location != NSNotFound,
              let year = Int(nsText.substring(with: yearRange)),
              (1900...2999).contains(year) else {
            continue
        }
        let m2 = match.range(at: 2)
        let m3 = match.range(at: 3)
        let monthRange = m2.location != NSNotFound ? m2 : m3
        let month: Int? = monthRange.location != NSNotFound ? Int(nsText.substring(with: monthRange)) : nil
        if let month, !(1...12).contains(month) {
            continue
        }
        return SubjectYearMonth(year: year, month: month)
    }
    return nil
}

/// 资料表条目值归一化：带有效值才输出；子键与值用全角冒号连接，空白值丢弃。
public func infoboxValueText(subKey: String?, value: String) -> String? {
    let k = subKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let v = value.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !v.isEmpty else { return nil }
    return k.isEmpty ? v : "\(k)：\(v)"
}

public struct TagBo: Codable, Sendable, Equatable, Hashable {
    public let name: String
    public let count: Int

    public init(name: String, count: Int) {
        self.name = name
        self.count = count
    }
}

public struct SubjectInfoboxBo: Codable, Sendable, Equatable, Hashable {
    public let key: String
    public let values: [String]

    public init(key: String, values: [String]) {
        self.key = key
        self.values = values
    }

    public var displayValue: String {
        values.joined(separator: "、")
    }
}

/// 作品领域模型。
public struct SubjectBo: Identifiable, Sendable, Equatable, Hashable {
    public let id: Int
    public let type: SubjectType
    public let name: String
    public let nameCn: String
    public let summary: String
    public let nsfw: Bool
    public let date: String?
    public let imageLarge: String?
    public let imageCommon: String?
    public let ratingScore: Double
    public let ratingRank: Int
    public let ratingTotal: Int
    public let ratingCounts: [Int]
    public let collectionTotal: Int
    public let eps: Int?
    public let volumes: Int?
    public let totalEpisodes: Int?
    public let collectionWish: Int
    public let collectionCollect: Int
    public let collectionDoing: Int
    public let collectionOnHold: Int
    public let collectionDropped: Int
    public let metaTags: [String]
    public let tags: [TagBo]
    public let rawType: Int
    public let platform: String
    public let infobox: [SubjectInfoboxBo]
    public let hasFullDetail: Bool

    public init(
        id: Int,
        type: SubjectType,
        name: String,
        nameCn: String,
        summary: String = "",
        nsfw: Bool = false,
        date: String? = nil,
        imageLarge: String? = nil,
        imageCommon: String? = nil,
        ratingScore: Double = 0.0,
        ratingRank: Int = 0,
        ratingTotal: Int = 0,
        ratingCounts: [Int] = [],
        collectionTotal: Int = 0,
        eps: Int? = nil,
        volumes: Int? = nil,
        totalEpisodes: Int? = nil,
        collectionWish: Int = 0,
        collectionCollect: Int = 0,
        collectionDoing: Int = 0,
        collectionOnHold: Int = 0,
        collectionDropped: Int = 0,
        metaTags: [String] = [],
        tags: [TagBo] = [],
        rawType: Int? = nil,
        platform: String = "",
        infobox: [SubjectInfoboxBo] = [],
        hasFullDetail: Bool = true
    ) {
        self.id = id
        self.type = type
        self.name = name
        self.nameCn = nameCn
        self.summary = summary
        self.nsfw = nsfw
        self.date = date
        self.imageLarge = imageLarge
        self.imageCommon = imageCommon
        self.ratingScore = ratingScore
        self.ratingRank = ratingRank
        self.ratingTotal = ratingTotal
        self.ratingCounts = ratingCounts
        self.collectionTotal = collectionTotal
        self.eps = eps
        self.volumes = volumes
        self.totalEpisodes = totalEpisodes
        self.collectionWish = collectionWish
        self.collectionCollect = collectionCollect
        self.collectionDoing = collectionDoing
        self.collectionOnHold = collectionOnHold
        self.collectionDropped = collectionDropped
        self.metaTags = metaTags
        self.tags = tags
        self.rawType = rawType ?? type.rawValue
        self.platform = platform
        self.infobox = infobox
        self.hasFullDetail = hasFullDetail
    }

    public var displayName: String {
        displayNameOf(name: name, nameCn: nameCn)
    }

    public var coverURL: String? {
        if let imageLarge, !imageLarge.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return imageLarge
        }
        if let imageCommon, !imageCommon.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return imageCommon
        }
        return nil
    }

    public func collectionCount(for collectionType: CollectionType) -> Int {
        switch collectionType {
        case .wish: collectionWish
        case .done: collectionCollect
        case .doing: collectionDoing
        case .onHold: collectionOnHold
        case .dropped: collectionDropped
        case .unknown: 0
        }
    }
}

public enum MonoType: String, Codable, Sendable, Equatable, Hashable, CaseIterable {
    case character
    case person
}

public enum CastRole: Int, Codable, Comparable, Sendable, Equatable, Hashable, CaseIterable {
    case main = 1
    case supporting = 2
    case guest = 3
    case extra = 4
    case narrator = 5

    public static func < (lhs: CastRole, rhs: CastRole) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    public static func from(_ code: Int) -> CastRole? {
        Self(rawValue: code)
    }
}

/// 图片多档位 URL 容器。
public struct RelatedImagesBo: Codable, Sendable, Equatable, Hashable {
    public let large: String?
    public let common: String?
    public let medium: String?
    public let small: String?
    public let grid: String?

    public init(
        large: String? = nil,
        common: String? = nil,
        medium: String? = nil,
        small: String? = nil,
        grid: String? = nil
    ) {
        self.large = large?.orNilIfBlank
        self.common = common?.orNilIfBlank
        self.medium = medium?.orNilIfBlank
        self.small = small?.orNilIfBlank
        self.grid = grid?.orNilIfBlank
    }

    /// 圆形头像优先取未裁剪的 `medium` / `large`，避免 `grid` 居中裁切截断头顶。
    public var avatarURL: String? {
        medium ?? large ?? small ?? grid
    }

    /// 竖版海报与立绘优先取大图。
    public var posterURL: String? {
        large ?? common ?? medium ?? grid
    }
}

public struct RelatedPersonBo: Codable, Identifiable, Sendable, Equatable, Hashable {
    public let id: Int
    public let name: String
    public let type: Int
    public let images: RelatedImagesBo?
    public let relation: String

    public init(
        id: Int,
        name: String,
        type: Int,
        images: RelatedImagesBo? = nil,
        relation: String = ""
    ) {
        self.id = id
        self.name = name
        self.type = type
        self.images = images
        self.relation = relation
    }
}

public struct RelatedCharacterBo: Codable, Identifiable, Sendable, Equatable, Hashable {
    public let id: Int
    public let name: String
    public let summary: String
    public let type: Int
    public let role: CastRole?
    public let images: RelatedImagesBo?
    public let actors: [RelatedPersonBo]
    public let nameCn: String

    public init(
        id: Int,
        name: String,
        summary: String,
        type: Int,
        role: CastRole? = nil,
        images: RelatedImagesBo? = nil,
        actors: [RelatedPersonBo] = [],
        nameCn: String = ""
    ) {
        self.id = id
        self.name = name
        self.summary = summary
        self.type = type
        self.role = role
        self.images = images
        self.actors = actors
        self.nameCn = nameCn
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, summary, type, role, images, actors, nameCn
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(Int.self, forKey: .id)
        self.name = try container.decode(String.self, forKey: .name)
        self.summary = try container.decode(String.self, forKey: .summary)
        self.type = try container.decode(Int.self, forKey: .type)
        // 要求缓存行显式携带 role 键（值可为 null）；缺失键视为旧模型失效以触发重拉。
        guard container.contains(.role) else {
            throw DecodingError.keyNotFound(
                CodingKeys.role,
                DecodingError.Context(codingPath: container.codingPath, debugDescription: "Missing role key")
            )
        }
        self.role = try container.decodeIfPresent(CastRole.self, forKey: .role)
        self.images = try container.decodeIfPresent(RelatedImagesBo.self, forKey: .images)
        self.actors = try container.decodeIfPresent([RelatedPersonBo].self, forKey: .actors) ?? []
        self.nameCn = try container.decodeIfPresent(String.self, forKey: .nameCn) ?? ""
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(summary, forKey: .summary)
        try container.encode(type, forKey: .type)
        if let role {
            try container.encode(role, forKey: .role)
        } else {
            try container.encodeNil(forKey: .role)
        }
        try container.encodeIfPresent(images, forKey: .images)
        try container.encode(actors, forKey: .actors)
        try container.encode(nameCn, forKey: .nameCn)
    }
}

/// 频道热门标签目录条目。
public struct TagCatalogEntry: Codable, Sendable, Equatable, Hashable {
    public let name: String
    public let count: Int
    public let rank: Int

    public init(name: String, count: Int, rank: Int) {
        self.name = name
        self.count = count
        self.rank = rank
    }
}

/// 缩写整数计数：严格按 1 位小数向下截断（绝不四舍五入），中文以万（`W`）/ 千（`K`），其余以百万（`M`）/ 千（`K`）。
public func formatAbbreviatedCount(_ count: Int, languageCode: String = "zh") -> String {
    guard count >= 1_000 else {
        return String(count)
    }
    let units: [(threshold: Int64, suffix: String)] = languageCode.hasPrefix("zh")
        ? [(10_000, "W"), (1_000, "K")]
        : [(1_000_000, "M"), (1_000, "K")]
    let value = Int64(count)
    for (threshold, suffix) in units where value >= threshold {
        let tenths = (value * 10) / threshold
        return "\(tenths / 10).\(tenths % 10)\(suffix)"
    }
    return String(count)
}

private extension String {
    var orNilIfBlank: String? {
        trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : self
    }
}
