import Foundation

/// 用户对条目的收藏状态（与 bgm.tv 接口枚举对齐）。
public enum CollectionType: Int, Codable, Sendable, Equatable, Hashable, CaseIterable {
    case unknown = 0
    case wish = 1
    case done = 2
    case doing = 3
    case onHold = 4
    case dropped = 5

    /// 可供用户选择的五种状态（`unknown` 仅为未知值占位，禁止回写服务端）。
    public static let choices: [CollectionType] = [.wish, .done, .doing, .onHold, .dropped]

    /// 未收藏作品产生进度写入时默认建立的收藏状态。
    public static let startedByProgress: CollectionType = .doing

    public static func from(_ value: Int) -> CollectionType? {
        Self(rawValue: value)
    }
}

/// 用户对单部条目的收藏记录领域模型。
public struct UserCollectionBo: Identifiable, Sendable, Equatable, Hashable {
    public var id: Int { subjectId }
    public let subjectId: Int
    public let subjectType: SubjectType
    public let type: CollectionType
    public let rate: Int
    public let tags: [String]
    public let epStatus: Int
    public let volStatus: Int
    public let comment: String
    public let isPrivate: Bool
    /// 收藏最近更新时间（epoch 毫秒）。
    public let updatedAtMillis: Int64
    public let subject: SubjectBo?
    public let rawSubjectType: Int
    public let rawType: Int

    public init(
        subjectId: Int,
        subjectType: SubjectType,
        type: CollectionType,
        rate: Int = 0,
        tags: [String] = [],
        epStatus: Int = 0,
        volStatus: Int = 0,
        comment: String = "",
        isPrivate: Bool = false,
        updatedAtMillis: Int64 = 0,
        subject: SubjectBo? = nil,
        rawSubjectType: Int? = nil,
        rawType: Int? = nil
    ) {
        self.subjectId = subjectId
        self.subjectType = subjectType
        self.type = type
        self.rate = rate
        self.tags = tags
        self.epStatus = epStatus
        self.volStatus = volStatus
        self.comment = comment
        self.isPrivate = isPrivate
        self.updatedAtMillis = updatedAtMillis
        self.subject = subject
        self.rawSubjectType = rawSubjectType ?? subjectType.rawValue
        self.rawType = rawType ?? type.rawValue
    }
}

/// 收藏部分更新请求模型。`nil` 表示不修改；空字符串 / 空数组表示显式清空。
public struct CollectionModify: Sendable, Equatable, Hashable {
    public let type: CollectionType?
    public let rate: Int?
    public let epStatus: Int?
    public let volStatus: Int?
    public let comment: String?
    public let isPrivate: Bool?
    public let tags: [String]?

    public init(
        type: CollectionType? = nil,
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

    public var isEmpty: Bool {
        type == nil &&
            rate == nil &&
            epStatus == nil &&
            volStatus == nil &&
            comment == nil &&
            isPrivate == nil &&
            tags == nil
    }

    /// 仅保留相对 `original` 实际发生变化的字段，其余置 `nil`。
    ///
    /// - 已有收藏时，避免原样回发未改动的 `comment` / `rate` 导致改状态在时间线重发旧吐槽，
    ///   同时避免仅改吐槽或标签时附带 `type` 误发时间线。
    /// - 新建收藏（`original == nil`）时剔除为 `0` 的进度字段，避免服务端额外生成「读到 0 话 0 卷」动态。
    public func changedFrom(_ original: UserCollectionBo?) -> CollectionModify {
        guard let original else {
            return CollectionModify(
                type: type,
                rate: rate,
                epStatus: epStatus.flatMap { $0 > 0 ? $0 : nil },
                volStatus: volStatus.flatMap { $0 > 0 ? $0 : nil },
                comment: comment,
                isPrivate: isPrivate,
                tags: tags
            )
        }
        return CollectionModify(
            type: type.flatMap { $0 != original.type ? $0 : nil },
            rate: rate.flatMap { $0 != original.rate ? $0 : nil },
            epStatus: epStatus.flatMap { $0 != original.epStatus ? $0 : nil },
            volStatus: volStatus.flatMap { $0 != original.volStatus ? $0 : nil },
            comment: comment.flatMap {
                $0.trimmingCharacters(in: .whitespacesAndNewlines) !=
                    original.comment.trimmingCharacters(in: .whitespacesAndNewlines) ? $0 : nil
            },
            isPrivate: isPrivate.flatMap { $0 != original.isPrivate ? $0 : nil },
            tags: tags.flatMap { $0 != original.tags ? $0 : nil }
        )
    }
}

/// 收藏标签与输入校验规矩（与服务端 `web/req/collection.go` 对齐）：
/// 标签最多 `maxTags`（10）个、每个至少 `minTagLength`（2）个 Unicode 标量字符、不含空白，校验前执行 Unicode NFKC 归一。
public enum CollectionInput {
    public static let maxTags: Int = 10
    public static let minTagLength: Int = 2

    /// 向当前标签列表添加一个候选标签时的校验问题。
    public enum TagProblem: Sendable, Equatable, Hashable {
        case tooShort
        case duplicate
        case full
    }

    public static func tags(in raw: String) -> [String] {
        raw.precomposedStringWithCompatibilityMapping
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
    }

    public static func normalizedSuggestionTag(_ raw: String) -> String? {
        let tokens = tags(in: raw)
        guard tokens.count == 1, let single = tokens.first else {
            return nil
        }
        guard characterLength(single) >= minTagLength else {
            return nil
        }
        return single
    }

    public static func tagProblem(in tags: [String], adding tag: String) -> TagProblem? {
        let normalized = tag.precomposedStringWithCompatibilityMapping
        if tags.contains(where: { $0 == normalized || $0.precomposedStringWithCompatibilityMapping == normalized }) {
            return .duplicate
        }
        if tags.count >= maxTags {
            return .full
        }
        if characterLength(normalized) < minTagLength {
            return .tooShort
        }
        return nil
    }

    public static func characterLength(_ text: String) -> Int {
        text.unicodeScalars.count
    }
}

/// 详情页第二个信息分区类型（游戏无此分区）。
public enum SubjectSecondTab: Sendable, Equatable, Hashable {
    case episodes
    case volumes
    case tracks
}

/// 进度记法单位：`nil` 表示该类型不记进度（游戏、音乐、未知类型）。
public enum ProgressUnit: Sendable, Equatable, Hashable {
    /// 动画、三次元：逐集状态，通过章节接口写入。
    case episode
    /// 书籍：话数与卷数，通过收藏 PATCH 写入。
    case volume

    public var bookUnitOverride: BookUnit? {
        self == .volume ? .vol : nil
    }
}

/// 条目类型对应的动作词（看 / 读 / 听 / 玩）。
public enum SubjectVerb: Sendable, Equatable, Hashable {
    case watch
    case read
    case listen
    case play
}

/// 头部元信息计数单位。
public enum SubjectCountUnit: Sendable, Equatable, Hashable {
    case episode
    case volume
    case track
}

/// 头部元信息字段规格。
public enum SubjectMetaField: Sendable, Equatable, Hashable {
    case form
    case typeName
    case yearMonth
    case count(SubjectCountUnit)
    case infobox([String])
}

/// 按条目类型决定的全部行为与元信息规格（全仓唯一真源）。
public struct SubjectTypeSpec: Sendable, Equatable, Hashable {
    public let verb: SubjectVerb
    public let metaFields: [SubjectMetaField]
    public let secondTab: SubjectSecondTab?
    public let progressUnit: ProgressUnit?
    public let keyPositions: [String]
    public let studioPosition: String?

    public init(
        verb: SubjectVerb,
        metaFields: [SubjectMetaField],
        secondTab: SubjectSecondTab?,
        progressUnit: ProgressUnit?,
        keyPositions: [String],
        studioPosition: String? = nil
    ) {
        self.verb = verb
        self.metaFields = metaFields
        self.secondTab = secondTab
        self.progressUnit = progressUnit
        self.keyPositions = keyPositions
        self.studioPosition = studioPosition
    }
}

private let animeTypeSpec = SubjectTypeSpec(
    verb: .watch,
    metaFields: [
        .form,
        .yearMonth,
        .count(.episode),
        .infobox(["动画制作"]),
    ],
    secondTab: .episodes,
    progressUnit: .episode,
    keyPositions: ["原作", "导演", "系列构成", "脚本", "人物设定", "音乐", "动画制作"],
    studioPosition: "动画制作"
)

/// 按条目类型查找唯一规格表；`nil` 占位阶段按动画版式，`.unknown` 禁止进度与二级章节。
public func subjectTypeSpec(_ type: SubjectType?) -> SubjectTypeSpec {
    switch type {
    case .anime, nil:
        return animeTypeSpec
    case .unknown:
        return SubjectTypeSpec(
            verb: animeTypeSpec.verb,
            metaFields: animeTypeSpec.metaFields,
            secondTab: nil,
            progressUnit: nil,
            keyPositions: animeTypeSpec.keyPositions,
            studioPosition: nil
        )
    case .book:
        return SubjectTypeSpec(
            verb: .read,
            metaFields: [
                .form,
                .yearMonth,
                .count(.volume),
                .infobox(["出版社"]),
            ],
            secondTab: .volumes,
            progressUnit: .volume,
            keyPositions: ["作者", "插图", "出版社", "连载杂志", "品牌"]
        )
    case .game:
        return SubjectTypeSpec(
            verb: .play,
            metaFields: [
                .typeName,
                .infobox(["平台"]),
                .yearMonth,
            ],
            secondTab: nil,
            progressUnit: nil,
            keyPositions: ["开发", "发行", "剧本", "原画", "音乐"]
        )
    case .music:
        return SubjectTypeSpec(
            verb: .listen,
            metaFields: [
                .typeName,
                .yearMonth,
                .count(.track),
            ],
            secondTab: .tracks,
            progressUnit: nil,
            keyPositions: ["艺术家", "作词", "作曲", "编曲", "录音", "发行方"]
        )
    case .real:
        return SubjectTypeSpec(
            verb: .watch,
            metaFields: [
                .form,
                .yearMonth,
                .count(.episode),
                .infobox(["电视台", "播放电视台"]),
            ],
            secondTab: .episodes,
            progressUnit: .episode,
            keyPositions: ["导演", "编剧", "主演", "电视台"],
            studioPosition: nil
        )
    }
}

/// 头部元信息解析片段。
public enum SubjectMetaPart: Sendable, Equatable, Hashable {
    case text(String)
    case infoboxValue(String)
    case typeName(SubjectType)
    case date(SubjectYearMonth)
    case count(SubjectCountUnit, Int)
}

/// 按 `subjectTypeSpec` 顺序抽取条目头部元信息片段，缺失段直接跳过。
public func subjectMetaParts(_ subject: SubjectBo) -> [SubjectMetaPart] {
    subjectTypeSpec(subject.type).metaFields.compactMap { field in
        switch field {
        case .form:
            let trimmed = subject.platform.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : .text(trimmed)
        case .typeName:
            return .typeName(subject.type)
        case .yearMonth:
            guard let date = subject.date, let ym = parseSubjectYearMonth(date) else { return nil }
            return .date(ym)
        case .count(let unit):
            let raw: Int?
            switch unit {
            case .episode: raw = subject.eps
            case .volume: raw = subject.volumes
            case .track: raw = subject.totalEpisodes
            }
            guard let raw, raw > 0 else { return nil }
            return .count(unit, raw)
        case .infobox(let keys):
            for key in keys {
                if let entry = subject.infobox.first(where: { $0.key == key }) {
                    let values = entry.values
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty }
                    if !values.isEmpty {
                        return .infoboxValue(values.joined(separator: "、"))
                    }
                }
            }
            return nil
        }
    }
}
