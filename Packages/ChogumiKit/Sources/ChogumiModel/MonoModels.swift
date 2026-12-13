import Foundation

// MARK: - 作品排序共用协议与纯函数

/// 人物/角色作品列表与目录收录共用的排序键。
public protocol WorkSortKey {
    var ratingScore: Double { get }
    var ratingTotal: Int { get }
    var date: SubjectYearMonth? { get }
}

/// 作品列表排序方式。
public enum MonoWorkSort: String, Sendable, Equatable, Hashable, CaseIterable {
    case rating
    case time
}

/// 「按评分」排序最低有效评分人数（低于此阈值沉底，避免 1 人 10 分特典排第一）。
public let workMinVotes = 50

/// 详情页海报横排预览上限。
public let monoWorksPreviewCount = 10

public func monoWorkSortOptions(publicRatings: Bool) -> [MonoWorkSort] {
    publicRatings ? [.rating, .time] : [.time]
}

public func defaultMonoWorkSort(owner: MonoType, publicRatings: Bool) -> MonoWorkSort {
    publicRatings ? monoTypeSpec(owner).defaultSort : .time
}

/// 「按评分」稳定排序：评分人数 `>= workMinVotes` 的按分数降序（同分按人数降序），不足的沉底后按人数降序（同人数按分数降序）。
public func sortByRating<T: WorkSortKey>(_ items: [T]) -> [T] {
    items.enumerated()
        .sorted { lhs, rhs in
            let a = lhs.element
            let b = rhs.element
            let aQualified = a.ratingTotal >= workMinVotes
            let bQualified = b.ratingTotal >= workMinVotes
            if aQualified != bQualified {
                return aQualified
            }
            if aQualified {
                if a.ratingScore != b.ratingScore { return a.ratingScore > b.ratingScore }
                if a.ratingTotal != b.ratingTotal { return a.ratingTotal > b.ratingTotal }
            } else {
                if a.ratingTotal != b.ratingTotal { return a.ratingTotal > b.ratingTotal }
                if a.ratingScore != b.ratingScore { return a.ratingScore > b.ratingScore }
            }
            return lhs.offset < rhs.offset
        }
        .map(\.element)
}

/// 全量作品排序（公共评分关闭时强制按时间；日期未知沉底；同月保序）。
public func sortMonoWorks<T: WorkSortKey>(
    _ items: [T],
    sort: MonoWorkSort,
    publicRatings: Bool
) -> [T] {
    let effective: MonoWorkSort = publicRatings ? sort : .time
    switch effective {
    case .rating:
        return sortByRating(items)
    case .time:
        return items.enumerated()
            .sorted { lhs, rhs in
                switch (lhs.element.date, rhs.element.date) {
                case (.some(let ld), .some(let rd)):
                    return ld != rd ? ld > rd : lhs.offset < rhs.offset
                case (.some, .none):
                    return true
                case (.none, .some):
                    return false
                case (.none, .none):
                    return lhs.offset < rhs.offset
                }
            }
            .map(\.element)
    }
}

// MARK: - 角色 / 人物领域模型

public struct MonoDetailsBo: Identifiable, Sendable, Equatable, Hashable {
    public let id: Int
    public let name: String
    public let nameCn: String
    public let careers: [String]
    public let summary: String
    public let image: String?
    public let infobox: [SubjectInfoboxBo]
    public let collectCount: Int
    public let isCollected: Bool

    public init(
        id: Int,
        name: String,
        nameCn: String = "",
        careers: [String] = [],
        summary: String = "",
        image: String? = nil,
        infobox: [SubjectInfoboxBo] = [],
        collectCount: Int = 0,
        isCollected: Bool = false
    ) {
        self.id = id
        self.name = name
        self.nameCn = nameCn
        self.careers = careers
        self.summary = summary
        self.image = image
        self.infobox = infobox
        self.collectCount = collectCount
        self.isCollected = isCollected
    }

    public var displayName: String {
        displayNameOf(name: name, nameCn: nameCn)
    }
}

public struct MonoRelationBo: Identifiable, Sendable, Equatable, Hashable {
    public let id: Int
    public let name: String
    public let nameCn: String
    public let relation: String
    public let image: String?

    public init(id: Int, name: String, nameCn: String = "", relation: String, image: String? = nil) {
        self.id = id
        self.name = name
        self.nameCn = nameCn
        self.relation = relation
        self.image = image
    }

    public var displayName: String {
        displayNameOf(name: name, nameCn: nameCn)
    }
}

public struct MonoPersonRefBo: Identifiable, Sendable, Equatable, Hashable {
    public let id: Int
    public let name: String
    public let avatarURL: String?
    public let summary: String

    public init(id: Int, name: String, avatarURL: String? = nil, summary: String = "") {
        self.id = id
        self.name = name
        self.avatarURL = avatarURL
        self.summary = summary
    }
}

/// 角色「出演作品」与人物「参与作品」共用领域模型。
public struct MonoWorkBo: Identifiable, WorkSortKey, Sendable, Equatable, Hashable {
    public let id: Int
    public let name: String
    public let nameCn: String
    public let image: String?
    public let subjectType: SubjectType
    public let ratingScore: Double
    public let ratingTotal: Int
    public let date: SubjectYearMonth?
    public let role: CastRole?
    public let positions: [String]
    public let actors: [MonoPersonRefBo]

    public init(
        id: Int,
        name: String,
        nameCn: String = "",
        image: String? = nil,
        subjectType: SubjectType,
        ratingScore: Double = 0,
        ratingTotal: Int = 0,
        date: SubjectYearMonth? = nil,
        role: CastRole? = nil,
        positions: [String] = [],
        actors: [MonoPersonRefBo] = []
    ) {
        self.id = id
        self.name = name
        self.nameCn = nameCn
        self.image = image
        self.subjectType = subjectType
        self.ratingScore = ratingScore
        self.ratingTotal = ratingTotal
        self.date = date
        self.role = role
        self.positions = positions
        self.actors = actors
    }

    public var displayName: String {
        displayNameOf(name: name, nameCn: nameCn)
    }
}

/// 人物出演的代表角色。
public struct MonoCharacterRefBo: Identifiable, Sendable, Equatable, Hashable {
    public let id: Int
    public let name: String
    public let nameCn: String
    public let avatarURL: String?
    public let subjectName: String

    public init(
        id: Int,
        name: String,
        nameCn: String = "",
        avatarURL: String? = nil,
        subjectName: String = ""
    ) {
        self.id = id
        self.name = name
        self.nameCn = nameCn
        self.avatarURL = avatarURL
        self.subjectName = subjectName
    }

    public var displayName: String {
        displayNameOf(name: name, nameCn: nameCn)
    }
}

// MARK: - 角色 / 人物规格表、事实提取与多维筛选

public enum MonoFactKind: String, Sendable, Equatable, Hashable, CaseIterable {
    case gender
    case birthday
    case birthplace
    case agency

    public var keys: [String] {
        switch self {
        case .gender: ["性别"]
        case .birthday: ["生日"]
        case .birthplace: ["出身地", "出生地"]
        case .agency: ["事务所", "所属事务所"]
        }
    }
}

public struct MonoFact: Sendable, Equatable, Hashable {
    public let kind: MonoFactKind
    public let value: String

    public init(kind: MonoFactKind, value: String) {
        self.kind = kind
        self.value = value
    }
}

public enum MonoWorkFacetBy: Sendable, Equatable, Hashable {
    case position
    case role
}

/// 角色与人物差异化业务规则的唯一规格表。
public struct MonoTypeSpec: Sendable, Equatable {
    public let factKinds: [MonoFactKind]
    public let facetBy: MonoWorkFacetBy
    public let defaultSort: MonoWorkSort
    public let hasCastCharacters: Bool
    public let replyReportType: ReportType
    public let indexCategory: IndexCategory

    public init(
        factKinds: [MonoFactKind],
        facetBy: MonoWorkFacetBy,
        defaultSort: MonoWorkSort,
        hasCastCharacters: Bool,
        replyReportType: ReportType,
        indexCategory: IndexCategory
    ) {
        self.factKinds = factKinds
        self.facetBy = facetBy
        self.defaultSort = defaultSort
        self.hasCastCharacters = hasCastCharacters
        self.replyReportType = replyReportType
        self.indexCategory = indexCategory
    }
}

public func monoTypeSpec(_ type: MonoType) -> MonoTypeSpec {
    switch type {
    case .character:
        MonoTypeSpec(
            factKinds: [.gender, .birthday],
            facetBy: .role,
            defaultSort: .time,
            hasCastCharacters: false,
            replyReportType: .characterReply,
            indexCategory: .character
        )
    case .person:
        MonoTypeSpec(
            factKinds: [.birthday, .birthplace, .agency],
            facetBy: .position,
            defaultSort: .rating,
            hasCastCharacters: true,
            replyReportType: .personReply,
            indexCategory: .person
        )
    }
}

/// 角色在所有作品中最主要的定位（主角 > 配角 > 客串 > 闲角 > 旁白）。
public func characterBillingRole(_ works: [MonoWorkBo]) -> CastRole? {
    works.compactMap(\.role).min()
}

/// 角色聚合后的单条声优条目（唯一领域推导输出，排除三次元真人作品、按作品 ID 去重计数）。
public struct CharacterVoiceActorBo: Identifiable, Sendable, Equatable, Hashable {
    public let id: Int
    public let name: String
    public let avatarURL: String?
    public let workCount: Int
    public let workTitles: [String]
    public let summaries: [String]
    public let matchesPreferredSubject: Bool

    public init(
        id: Int,
        name: String,
        avatarURL: String? = nil,
        workCount: Int,
        workTitles: [String] = [],
        summaries: [String] = [],
        matchesPreferredSubject: Bool = false
    ) {
        self.id = id
        self.name = name
        self.avatarURL = avatarURL
        self.workCount = workCount
        self.workTitles = workTitles
        self.summaries = summaries
        self.matchesPreferredSubject = matchesPreferredSubject
    }
}

/// 角色的声优列表（排除三次元作品，真人演员非声优）：
/// - 按声优 ID 聚合去重并按去重作品 ID 统计出演作品数，同时保留作品标题与 `cast.summary` 备注；
/// - 若 `preferredSubjectId` 命中一部存在声优的非三次元作品，则将该来源作品的声优按其在作品内出现顺序置顶，
///   并将其代表作品列表首位对齐为该来源作品标题；
/// - 其余声优按出演作品数降序排列，同票按首次出现顺序决胜。
public func characterVoiceActors(
    _ works: [MonoWorkBo],
    preferredSubjectId: Int? = nil
) -> [CharacterVoiceActorBo] {
    struct Accumulator {
        let id: Int
        var name: String
        var avatarURL: String?
        let firstAppearanceIndex: Int
        var originatingOrder: Int?
        var originatingWorkTitle: String?
        var seenSubjectIds: Set<Int> = []
        var workTitles: [String] = []
        var seenWorkTitles: Set<String> = []
        var summaries: [String] = []
        var seenSummaries: Set<String> = []
    }

    var accumulators: [Int: Accumulator] = [:]
    var nextAppearanceIndex = 0
    var nextOriginatingOrder = 0

    for work in works where work.subjectType != .real {
        let isPreferredWork = preferredSubjectId != nil && work.id == preferredSubjectId
        let trimmedWorkTitle = work.displayName.trimmingCharacters(in: .whitespacesAndNewlines)

        for actor in work.actors {
            let trimmedName = actor.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let normalizedAvatar: String? = {
                guard let raw = actor.avatarURL?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !raw.isEmpty else {
                    return nil
                }
                return raw
            }()
            let trimmedSummary = actor.summary.trimmingCharacters(in: .whitespacesAndNewlines)

            var entry: Accumulator
            if let existing = accumulators[actor.id] {
                entry = existing
                if entry.name.isEmpty, !trimmedName.isEmpty {
                    entry.name = trimmedName
                }
                if entry.avatarURL == nil, let normalizedAvatar {
                    entry.avatarURL = normalizedAvatar
                }
            } else {
                entry = Accumulator(
                    id: actor.id,
                    name: trimmedName,
                    avatarURL: normalizedAvatar,
                    firstAppearanceIndex: nextAppearanceIndex
                )
                nextAppearanceIndex += 1
            }

            if isPreferredWork {
                if entry.originatingOrder == nil {
                    entry.originatingOrder = nextOriginatingOrder
                    nextOriginatingOrder += 1
                }
                if entry.originatingWorkTitle == nil, !trimmedWorkTitle.isEmpty {
                    entry.originatingWorkTitle = trimmedWorkTitle
                }
            }

            if entry.seenSubjectIds.insert(work.id).inserted {
                if !trimmedWorkTitle.isEmpty, entry.seenWorkTitles.insert(trimmedWorkTitle).inserted {
                    entry.workTitles.append(trimmedWorkTitle)
                }
            }

            if !trimmedSummary.isEmpty, entry.seenSummaries.insert(trimmedSummary).inserted {
                entry.summaries.append(trimmedSummary)
            }

            accumulators[actor.id] = entry
        }
    }

    let sorted = accumulators.values.sorted { lhs, rhs in
        switch (lhs.originatingOrder, rhs.originatingOrder) {
        case (.some(let lo), .some(let ro)):
            return lo < ro
        case (.some, .none):
            return true
        case (.none, .some):
            return false
        case (.none, .none):
            if lhs.seenSubjectIds.count != rhs.seenSubjectIds.count {
                return lhs.seenSubjectIds.count > rhs.seenSubjectIds.count
            }
            return lhs.firstAppearanceIndex < rhs.firstAppearanceIndex
        }
    }

    return sorted.map { entry in
        var orderedTitles = entry.workTitles
        if let originatingTitle = entry.originatingWorkTitle, !originatingTitle.isEmpty {
            orderedTitles.removeAll { $0 == originatingTitle }
            orderedTitles.insert(originatingTitle, at: 0)
        }
        return CharacterVoiceActorBo(
            id: entry.id,
            name: entry.name,
            avatarURL: entry.avatarURL,
            workCount: entry.seenSubjectIds.count,
            workTitles: orderedTitles,
            summaries: entry.summaries,
            matchesPreferredSubject: entry.originatingOrder != nil
        )
    }
}

/// 头部事实标签提取（仅取 `monoTypeSpec` 定义的种类，缺失跳过）。
public func monoFacts(type: MonoType, infobox: [SubjectInfoboxBo]) -> [MonoFact] {
    monoTypeSpec(type).factKinds.compactMap { kind in
        for key in kind.keys {
            if let value = infobox.first(where: { $0.key == key })?.displayValue.trimmingCharacters(in: .whitespacesAndNewlines),
               !value.isEmpty {
                return MonoFact(kind: kind, value: value)
            }
        }
        return nil
    }
}

/// 「全部资料」行过滤：与主标题重复的「简体中文名」不重复列出。
public func monoInfoRows(infobox: [SubjectInfoboxBo], title: String) -> [SubjectInfoboxBo] {
    let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
    return infobox.filter {
        !($0.key == "简体中文名" && $0.displayValue.trimmingCharacters(in: .whitespacesAndNewlines) == trimmedTitle)
    }
}

/// 详情页作品横排预览：先按默认排序，再按定位主次稳定提前，截取前 `monoWorksPreviewCount` 部。
public func monoWorksPreview(
    owner: MonoType,
    works: [MonoWorkBo],
    publicRatings: Bool
) -> [MonoWorkBo] {
    let sorted = sortMonoWorks(works, sort: defaultMonoWorkSort(owner: owner, publicRatings: publicRatings), publicRatings: publicRatings)
    let byRole = sorted.enumerated()
        .sorted { lhs, rhs in
            switch (lhs.element.role, rhs.element.role) {
            case (.some(let lr), .some(let rr)):
                return lr != rr ? lr < rr : lhs.offset < rhs.offset
            case (.some, .none):
                return true
            case (.none, .some):
                return false
            case (.none, .none):
                return lhs.offset < rhs.offset
            }
        }
        .map(\.element)
    return Array(byRole.prefix(monoWorksPreviewCount))
}

public enum MonoWorkFacet: Sendable, Equatable, Hashable {
    case position(String)
    case role(CastRole)
}

public struct MonoWorkFilter: Sendable, Equatable, Hashable {
    public let type: SubjectType?
    public let facet: MonoWorkFacet?

    public init(type: SubjectType? = nil, facet: MonoWorkFacet? = nil) {
        self.type = type
        self.facet = facet
    }

    public func matches(_ work: MonoWorkBo) -> Bool {
        if let type, work.subjectType != type {
            return false
        }
        switch facet {
        case nil:
            return true
        case .position(let name):
            return work.positions.contains(name)
        case .role(let role):
            return work.role == role
        }
    }
}

public struct MonoWorkOption<Value: Sendable & Hashable>: Sendable, Equatable, Hashable {
    public let value: Value
    public let count: Int

    public init(value: Value, count: Int) {
        self.value = value
        self.count = count
    }
}

public struct MonoWorkFilterOptions: Sendable, Equatable {
    public let types: [MonoWorkOption<SubjectType>]
    public let facets: [MonoWorkOption<MonoWorkFacet>]

    public init(types: [MonoWorkOption<SubjectType>], facets: [MonoWorkOption<MonoWorkFacet>]) {
        self.types = types
        self.facets = facets
    }
}

/// 作品子页两维交叉计数选项：项集来自全量首次出现顺序，计数相互约束。
public func monoWorkFilterOptions(
    type: MonoType,
    works: [MonoWorkBo],
    filter: MonoWorkFilter
) -> MonoWorkFilterOptions {
    let facetsOf: (MonoWorkBo) -> [MonoWorkFacet] = switch monoTypeSpec(type).facetBy {
    case .position:
        { work in
            var seen = Set<String>()
            return work.positions.compactMap { name in
                seen.insert(name).inserted ? .position(name) : nil
            }
        }
    case .role:
        { work in work.role.map { [.role($0)] } ?? [] }
    }

    let worksMatchingFacet = works.filter { work in
        guard let wanted = filter.facet else { return true }
        return facetsOf(work).contains(wanted)
    }
    let worksMatchingType = works.filter { work in
        guard let wanted = filter.type else { return true }
        return work.subjectType == wanted
    }

    let types = countOptionsInOrder(all: works, within: worksMatchingFacet) { [$0.subjectType] }
    let facets = countOptionsInOrder(all: works, within: worksMatchingType, keysOf: facetsOf)
    return MonoWorkFilterOptions(types: types, facets: facets)
}

private func countOptionsInOrder<Value: Sendable & Hashable>(
    all: [MonoWorkBo],
    within: [MonoWorkBo],
    keysOf: (MonoWorkBo) -> [Value]
) -> [MonoWorkOption<Value>] {
    var order: [Value] = []
    var counts: [Value: Int] = [:]
    for work in all {
        for key in keysOf(work) where counts[key] == nil {
            counts[key] = 0
            order.append(key)
        }
    }
    for work in within {
        for key in keysOf(work) where counts[key] != nil {
            counts[key, default: 0] += 1
        }
    }
    return order.map { MonoWorkOption(value: $0, count: counts[$0] ?? 0) }
}

public struct PersonCastFilter: Sendable, Equatable, Hashable {
    public let type: SubjectType?
    public let role: CastRole?

    public init(type: SubjectType? = nil, role: CastRole? = nil) {
        self.type = type
        self.role = role
    }
}

public let personCastTypeOptions: [SubjectType] = SubjectType.allCases.filter { $0 != .unknown }

public struct PersonCastFilterOptions: Sendable, Equatable {
    public let types: [MonoWorkOption<SubjectType>]
    public let roles: [MonoWorkOption<CastRole>]

    public init(types: [MonoWorkOption<SubjectType>], roles: [MonoWorkOption<CastRole>]) {
        self.types = types
        self.roles = roles
    }
}
