import Foundation

public enum SearchInputError: Sendable, Equatable, Hashable {
    case outOfRange
    case emptyTag
    case excludedPublicTag
    case unknownType
    case unknownDimensionValue
}

public struct SearchValidationError: Sendable, Equatable, Hashable {
    public let reason: SearchInputError

    public init(reason: SearchInputError) {
        self.reason = reason
    }
}

public enum SearchValidation<Value: Sendable>: Sendable {
    case valid(Value)
    case invalid([SearchValidationError])
}

extension SearchValidation: Equatable where Value: Equatable {}

public enum TagSource: String, Codable, Sendable, Equatable, Hashable {
    case publicTag = "PUBLIC"
    case user = "USER"

    fileprivate var sortOrder: Int {
        switch self {
        case .publicTag: 0
        case .user: 1
        }
    }
}

/// 标签来源条件：区分公共标签（`meta_tags`）与用户标签（`tag` / `tags`）。
public enum TagFilter: Codable, Sendable, Equatable, Hashable {
    case publicTag(String)
    case user(String)

    public var value: String {
        switch self {
        case .publicTag(let v), .user(let v): v
        }
    }

    public var source: TagSource {
        switch self {
        case .publicTag: .publicTag
        case .user: .user
        }
    }

    public var stableKey: String {
        "\(source.rawValue):\(value)"
    }

    public func isThemeWord(for type: SubjectType?) -> Bool {
        guard case .user(let value) = self else { return false }
        return themeWordsFor(type).contains(value)
    }

    private enum CodingKeys: String, CodingKey {
        case type
        case value
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try container.decode(String.self, forKey: .type)
        let value = try container.decode(String.self, forKey: .value)
        switch kind {
        case "public":
            self = .publicTag(value)
        case "user":
            self = .user(value)
        default:
            throw DecodingError.dataCorruptedError(
                forKey: .type,
                in: container,
                debugDescription: "Unknown TagFilter type: \(kind)"
            )
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .publicTag(let value):
            try container.encode("public", forKey: .type)
            try container.encode(value, forKey: .value)
        case .user(let value):
            try container.encode("user", forKey: .type)
            try container.encode(value, forKey: .value)
        }
    }
}

/// 从详情页点击标签构造初始搜索条件：公共标签在当前类型词典内时自动落成维度，其余作为标签保留。
public func tagSearchCriteria(
    type: SubjectType?,
    value: String,
    source: TagSource
) -> SearchCriteria? {
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    let tag: TagFilter = switch source {
    case .publicTag: .publicTag(trimmed)
    case .user: .user(trimmed)
    }
    return SearchCriteria(
        subjectType: type.concreteOrNil,
        filters: SearchFilters(tags: [tag])
    ).withCategoriesPlaced()
}

/// 放送 / 发售时间范围。
public struct SearchAirtime: Codable, Sendable, Equatable, Hashable {
    public static let yearMin = 1
    public static let yearMax = 9999

    public let startYear: Int?
    public let endYear: Int?
    public let month: Int?

    public init(startYear: Int? = nil, endYear: Int? = nil, month: Int? = nil) {
        self.startYear = startYear
        self.endYear = endYear
        self.month = month
    }

    public var isSingleYear: Bool {
        startYear != nil && startYear == endYear
    }

    public var isRange: Bool {
        !isSingleYear
    }
}

public extension Optional where Wrapped == SearchAirtime {
    var isSingleYear: Bool {
        self?.isSingleYear ?? false
    }

    var isRange: Bool {
        self?.isRange ?? false
    }

    /// 滑块两端更新为时间条件：全空返回 `nil`；起止同一年且与原年份相同时保留月份，否则清空月份。
    func withYears(startYear: Int?, endYear: Int?) -> SearchAirtime? {
        if startYear == nil && endYear == nil {
            return nil
        }
        let preservedMonth: Int? = if let month = self?.month,
            let startYear,
            startYear == endYear,
            self?.startYear == startYear {
            month
        } else {
            nil
        }
        return SearchAirtime(startYear: startYear, endYear: endYear, month: preservedMonth)
    }
}

public struct SearchFilters: Codable, Sendable, Equatable, Hashable {
    public var dimensions: [SearchDimension: [SearchDimensionOption]]
    public var tags: [TagFilter]
    public var airtime: SearchAirtime?

    public init(
        dimensions: [SearchDimension: [SearchDimensionOption]] = [:],
        tags: [TagFilter] = [],
        airtime: SearchAirtime? = nil
    ) {
        self.dimensions = dimensions
        self.tags = tags
        self.airtime = airtime
    }

    public var hasAdditionalFilters: Bool {
        !dimensions.isEmpty || !tags.isEmpty || airtime != nil
    }

    private enum CodingKeys: String, CodingKey {
        case dimensions
        case tags
        case airtime
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawDimensions = try container.decodeIfPresent([String: [SearchDimensionOption]].self, forKey: .dimensions) ?? [:]
        var decodedDimensions: [SearchDimension: [SearchDimensionOption]] = [:]
        for (key, value) in rawDimensions {
            if let dimension = SearchDimension.allCases.first(where: { $0.presetKeyName == key || $0.rawValue == key }) {
                decodedDimensions[dimension] = value
            }
        }
        self.dimensions = decodedDimensions
        self.tags = try container.decodeIfPresent([TagFilter].self, forKey: .tags) ?? []
        self.airtime = try container.decodeIfPresent(SearchAirtime.self, forKey: .airtime)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        let encodedDimensions = Dictionary(uniqueKeysWithValues: dimensions.map { ($0.key.presetKeyName, $0.value) })
        try container.encode(encodedDimensions, forKey: .dimensions)
        try container.encode(tags, forKey: .tags)
        try container.encodeIfPresent(airtime, forKey: .airtime)
    }
}

private func validateSearchAirtime(_ airtime: SearchAirtime?) -> SearchValidation<SearchAirtime?> {
    guard let airtime else { return .valid(nil) }
    let start = airtime.startYear
    let end = airtime.endYear
    let yearValid = [start, end].compactMap { $0 }.allSatisfy { (SearchAirtime.yearMin...SearchAirtime.yearMax).contains($0) }
    let notBothNil = start != nil || end != nil
    let ordered = start == nil || end == nil || start! <= end!
    let monthValid: Bool = if let month = airtime.month {
        (1...12).contains(month) && start != nil && start == end
    } else {
        true
    }
    if yearValid && notBothNil && ordered && monthValid {
        return .valid(airtime)
    }
    return .invalid([SearchValidationError(reason: .outOfRange)])
}

private func normalizeSearchTags(_ tags: [TagFilter]) -> SearchValidation<[TagFilter]> {
    var errors: [SearchValidationError] = []
    var normalized: [TagFilter] = []
    for tag in tags {
        let trimmedValue = tag.value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedValue.isEmpty {
            errors.append(SearchValidationError(reason: .emptyTag))
        } else if tag.source == .publicTag && trimmedValue.hasPrefix("-") {
            errors.append(SearchValidationError(reason: .excludedPublicTag))
        } else {
            normalized.append(tag.source == .publicTag ? .publicTag(trimmedValue) : .user(trimmedValue))
        }
    }
    guard errors.isEmpty else {
        return .invalid(errors)
    }
    var seen = Set<TagFilter>()
    let deduped = normalized.filter { seen.insert($0).inserted }
    let sorted = deduped.sorted { lhs, rhs in
        if lhs.source.sortOrder != rhs.source.sortOrder {
            return lhs.source.sortOrder < rhs.source.sortOrder
        }
        return lhs.value.utf16.lexicographicallyPrecedes(rhs.value.utf16)
    }
    return .valid(sorted)
}

public func normalizeSearchFilters(_ filters: SearchFilters) -> SearchValidation<SearchFilters> {
    var errors: [SearchValidationError] = []
    var tags = filters.tags

    switch normalizeSearchTags(filters.tags) {
    case .valid(let value):
        tags = value
    case .invalid(let tagErrors):
        errors.append(contentsOf: tagErrors)
    }

    switch validateSearchAirtime(filters.airtime) {
    case .valid:
        break
    case .invalid(let timeErrors):
        errors.append(contentsOf: timeErrors)
    }

    if errors.isEmpty {
        return .valid(SearchFilters(dimensions: filters.dimensions, tags: tags, airtime: filters.airtime))
    }
    return .invalid(errors)
}

public enum SearchSort: String, Codable, Sendable, Equatable, Hashable, CaseIterable {
    case rank = "RANK"
    case trends = "TRENDS"
    case collects = "COLLECTS"
    case date = "DATE"
    case title = "TITLE"

    public var presetKeyName: String { rawValue }
}

public enum SearchSource: Sendable, Equatable, Hashable {
    case browse
    case search
    case datedSearch
}

public enum SearchScope: Sendable, Equatable, Hashable {
    case subjects(SubjectType?)
    case character
    case person

    public var isMono: Bool {
        switch self {
        case .subjects: false
        case .character, .person: true
        }
    }
}

public let searchScopeOptions: [SearchScope] =
    [.subjects(nil)] + SubjectType.contentDomains.map(SearchScope.subjects) + [.character, .person]

/// 完整搜索与浏览条件：关键词、条目类型、排序与附加筛选可自由组合。
public struct SearchCriteria: Codable, Sendable, Equatable, Hashable {
    public var query: String
    public var subjectType: SubjectType?
    public var sort: SearchSort
    public var filters: SearchFilters

    public init(
        query: String = "",
        subjectType: SubjectType? = nil,
        sort: SearchSort = .collects,
        filters: SearchFilters = SearchFilters()
    ) {
        self.query = query
        self.subjectType = subjectType
        self.sort = sort
        self.filters = filters
    }

    private var isQueryBlank: Bool {
        query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// 是否有可执行搜索或浏览请求（仅选排序不构成激活条件）。
    public var isActive: Bool {
        !isQueryBlank || subjectType.concreteOrNil != nil || filters.hasAdditionalFilters
    }

    /// 能否用图钉固定到探索页货架（无关键词、具体类型且至少有一项附加条件）。
    public var isPinnable: Bool {
        isQueryBlank && subjectType.concreteOrNil != nil && filters.hasAdditionalFilters
    }

    /// 单用户标签浏览（无关键词 + 具体类型 + 仅 1 个用户标签 + 无维度/公共标签/年份范围）。
    public var isTagBrowse: Bool {
        let typed = subjectType.concreteOrNil != nil
        let userTagsCount = filters.tags.count(where: { $0.source == .user })
        let hasPublicTag = filters.tags.contains { $0.source == .publicTag }
        let hasDimensions = !filters.dimensions.isEmpty
        return isQueryBlank && typed && userTagsCount == 1 && !hasDimensions && !hasPublicTag && !filters.airtime.isRange
    }

    /// 分类浏览（无关键词 + 具体类型 + 无用户标签 + 所有公共标签都在词典内 + 非年份范围）。
    public var isCategoryBrowse: Bool {
        let typed = subjectType.concreteOrNil != nil
        let hasUserTag = filters.tags.contains { $0.source == .user }
        let hasUnlistedCategory = filters.tags.contains { tag in
            if case .publicTag(let value) = tag {
                return searchDimensionOptionFor(type: subjectType, metaTag: value) == nil
            }
            return false
        }
        return isQueryBlank && typed && !hasUserTag && !hasUnlistedCategory && !filters.airtime.isRange
    }

    private var isBrowsable: Bool {
        isCategoryBrowse || isTagBrowse
    }

    private static let browseOnlySorts: Set<SearchSort> = [.trends, .date, .title]

    /// 当前条件下可用的排序集合。
    public var availableSorts: Set<SearchSort> {
        if !isActive || !isQueryBlank {
            return []
        }
        if isTagBrowse {
            return [.rank, .collects, .date, .title]
        }
        if isCategoryBrowse {
            return Set(SearchSort.allCases)
        }
        return [.rank, .collects]
    }

    /// 按固定展示顺序排列的可用排序。
    public var orderedAvailableSorts: [SearchSort] {
        let allowed = availableSorts
        return SearchSort.allCases.filter { allowed.contains($0) }
    }

    /// 实际生效排序：所选可用时沿用，否则暂时回落为 `.collects`（保留 `sort` 原值）。
    public var effectiveSort: SearchSort {
        availableSorts.contains(sort) ? sort : .collects
    }

    /// 服务端三路接口唯一分流判定。
    public var searchSource: SearchSource {
        if isBrowsable && Self.browseOnlySorts.contains(effectiveSort) {
            return .browse
        }
        if filters.airtime != nil {
            return .datedSearch
        }
        return .search
    }

    /// 一组条件的唯一规范判等键：不含关键词，独立于维度/标签插入顺序且识别有效排序。
    public func presetKey() -> String {
        var canonical = self
        canonical.query = ""

        let sortedDimensions: [[String]] = canonical.filters.dimensions
            .sorted { $0.key.presetKeyName < $1.key.presetKeyName }
            .map { dimension, options in
                [dimension.presetKeyName] + options.map(\.metaTag).sorted { $0.utf16.lexicographicallyPrecedes($1.utf16) }
            }

        let sortedTags: [String] = canonical.filters.tags
            .map(\.stableKey)
            .sorted { $0.utf16.lexicographicallyPrecedes($1.utf16) }

        let airtimeString: String
        if let airtime = canonical.filters.airtime {
            let elements: [Any] = [
                airtime.startYear as Any? ?? NSNull(),
                airtime.endYear as Any? ?? NSNull(),
                airtime.month as Any? ?? NSNull(),
            ]
            if let data = try? JSONSerialization.data(withJSONObject: elements, options: [.withoutEscapingSlashes]),
               let encoded = String(data: data, encoding: .utf8) {
                airtimeString = encoded
            } else {
                airtimeString = ""
            }
        } else {
            airtimeString = ""
        }

        let payload: [Any] = [
            canonical.subjectType?.presetKeyName ?? "ALL",
            sortedDimensions,
            sortedTags,
            airtimeString,
            canonical.effectiveSort.presetKeyName,
        ]
        if let data = try? JSONSerialization.data(withJSONObject: payload, options: [.withoutEscapingSlashes]),
           let encoded = String(data: data, encoding: .utf8) {
            return encoded
        }
        return "[]"
    }

    public func toggleDimension(_ dimension: SearchDimension, option: SearchDimensionOption) -> SearchCriteria {
        let current = filters.dimensions[dimension] ?? []
        let next: [SearchDimensionOption]
        if current.contains(option) {
            next = current.filter { $0 != option }
        } else if dimensionSelectionMode(type: subjectType, dimension: dimension) == .multi {
            next = current + [option]
        } else {
            next = [option]
        }
        return withDimensionOptions(dimension, options: next)
    }

    private func withDimensionOptions(
        _ dimension: SearchDimension,
        options: [SearchDimensionOption]
    ) -> SearchCriteria {
        var copy = self
        if options.isEmpty {
            copy.filters.dimensions.removeValue(forKey: dimension)
        } else {
            copy.filters.dimensions[dimension] = options
        }
        return copy
    }

    public func withSubjectType(_ type: SubjectType?) -> SearchCriteria {
        guard type != subjectType else { return self }
        var copy = self
        copy.subjectType = type
        return copy.withCategoriesPlaced()
    }

    /// 按当前条目类型重新落位已选维度与公共标签；落不进词典或单选已满的保留为 `.publicTag`。
    public func withCategoriesPlaced() -> SearchCriteria {
        let orderedFromDictionary = dimensionMetaTags(type: subjectType, selections: filters.dimensions)
        var seen = Set(orderedFromDictionary)
        var orderedMetaTags = orderedFromDictionary
        for group in filters.dimensions.values {
            for option in group where seen.insert(option.metaTag).inserted {
                orderedMetaTags.append(option.metaTag)
            }
        }

        var categorySeen = Set<String>()
        var categories: [String] = []
        for metaTag in orderedMetaTags where categorySeen.insert(metaTag).inserted {
            categories.append(metaTag)
        }
        for tag in filters.tags {
            if case .publicTag(let value) = tag, categorySeen.insert(value).inserted {
                categories.append(value)
            }
        }

        var placedDimensions: [SearchDimension: [SearchDimensionOption]] = [:]
        var leftover: [TagFilter] = []
        for metaTag in categories {
            if let match = searchDimensionOptionFor(type: subjectType, metaTag: metaTag) {
                let canPlace = dimensionSelectionMode(type: subjectType, dimension: match.dimension) == .multi
                    || (placedDimensions[match.dimension]?.isEmpty ?? true)
                if canPlace {
                    placedDimensions[match.dimension, default: []].append(match.option)
                    continue
                }
            }
            leftover.append(.publicTag(metaTag))
        }

        var copy = self
        copy.filters.dimensions = placedDimensions
        copy.filters.tags = leftover + filters.tags.filter { $0.source == .user }
        return copy
    }

    public func isWordSelected(_ text: String) -> Bool {
        guard let resolved = resolveTagInput(type: subjectType, text: text) else {
            return false
        }
        return isSelected(resolved)
    }

    public func pickWord(_ text: String, pick: WordPick) -> SearchCriteria {
        guard let resolved = resolveTagInput(type: subjectType, text: text) else {
            return self
        }
        let selected = isSelected(resolved)
        if selected && pick == .add {
            return self
        }
        switch resolved {
        case .dimension(let dimension, let option):
            return toggleDimension(dimension, option: option)
        case .userTag(let value):
            let tag = TagFilter.user(value)
            var copy = self
            if selected {
                copy.filters.tags.removeAll { $0 == tag }
            } else {
                copy.filters.tags.append(tag)
            }
            return copy
        }
    }

    private func isSelected(_ resolution: TagInputResolution) -> Bool {
        switch resolution {
        case .dimension(let dimension, let option):
            (filters.dimensions[dimension] ?? []).contains(option)
        case .userTag(let value):
            filters.tags.contains(.user(value))
        }
    }
}

public func normalizeSearchCriteria(_ criteria: SearchCriteria) -> SearchValidation<SearchCriteria> {
    if criteria.subjectType == .unknown {
        return .invalid([SearchValidationError(reason: .unknownType)])
    }
    if !dimensionSelectionsValid(type: criteria.subjectType, selections: criteria.filters.dimensions) {
        return .invalid([SearchValidationError(reason: .unknownDimensionValue)])
    }
    let normalizedQuery = criteria.query.trimmingCharacters(in: .whitespacesAndNewlines)
    switch normalizeSearchFilters(criteria.filters) {
    case .invalid(let errors):
        return .invalid(errors)
    case .valid(let filters):
        return .valid(
            SearchCriteria(
                query: normalizedQuery,
                subjectType: criteria.subjectType,
                sort: criteria.sort,
                filters: filters
            )
        )
    }
}

public struct CombinationTitle: Sendable, Equatable {
    public let joined: String
    public let more: Bool

    public init(joined: String, more: Bool) {
        self.joined = joined
        self.more = more
    }
}

/// 一组条件默认名规则：前 3 项用 ` × ` 连接，超过 3 项置 `more = true`。
public func combinationTitle(_ parts: [String]) -> CombinationTitle {
    CombinationTitle(
        joined: parts.prefix(3).joined(separator: " × "),
        more: parts.count > 3
    )
}
