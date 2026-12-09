import ChogumiModel
import ChogumiNetwork
import Foundation

/// `GET /p1/subjects` 分类与单标签浏览查询参数。
public struct BrowseQuery: Sendable, Equatable {
    public let type: Int
    public let sort: String
    public let tags: [String]
    public let year: Int?
    public let month: Int?
    public let tagsCat: String?

    public init(
        type: Int,
        sort: String,
        tags: [String],
        year: Int?,
        month: Int?,
        tagsCat: String? = nil
    ) {
        self.type = type
        self.sort = sort
        self.tags = tags
        self.year = year
        self.month = month
        self.tagsCat = tagsCat
    }
}

public extension SearchCriteria {
    /// 映射为分类/标签浏览参数（调用前须确保已通过 `normalizeSearchCriteria` 且拥有具体类型）。
    func toBrowseQuery() -> BrowseQuery {
        guard let concreteType = subjectType.concreteOrNil else {
            preconditionFailure("分类浏览必须有具体条目类型")
        }
        let effective = effectiveSort
        if isTagBrowse {
            let userTag = filters.tags.first(where: { $0.source == .user })!.value
            return BrowseQuery(
                type: concreteType.rawValue,
                sort: effective.browseWireValue,
                tags: [userTag],
                year: filters.airtime?.startYear,
                month: filters.airtime?.month,
                tagsCat: "subject"
            )
        }
        return BrowseQuery(
            type: concreteType.rawValue,
            sort: effective.browseWireValue,
            tags: collectedMetaTags(),
            year: filters.airtime?.startYear,
            month: filters.airtime?.month,
            tagsCat: nil
        )
    }

    /// 映射为 v0 搜索请求体（`SearchSource.datedSearch`）。
    func toSearchRequestDTO(nsfwEnabled: Bool) -> V0SearchRequestDTO {
        let parts = buildSearchFilterParts(nsfwEnabled: nsfwEnabled)
        return V0SearchRequestDTO(
            keyword: query,
            sort: effectiveSort.searchWireValue,
            filter: parts.map {
                V0SearchFilterDTO(
                    type: $0.type,
                    tag: $0.userTags,
                    airDate: $0.airDate,
                    nsfw: $0.nsfw,
                    metaTags: $0.metaTags,
                    rank: $0.rank
                )
            }
        )
    }

    /// 映射为 p1 搜索请求体（`SearchSource.search`）。
    func toP1SearchRequestDTO(nsfwEnabled: Bool) -> P1SearchSubjectRequestDTO {
        let parts = buildSearchFilterParts(nsfwEnabled: nsfwEnabled)
        return P1SearchSubjectRequestDTO(
            keyword: query,
            sort: effectiveSort.searchWireValue,
            filter: parts.map {
                P1SubjectSearchFilterDTO(
                    type: $0.type,
                    tags: $0.userTags,
                    metaTags: $0.metaTags,
                    date: $0.airDate,
                    rank: $0.rank,
                    nsfw: $0.nsfw
                )
            }
        )
    }

    private func collectedMetaTags() -> [String] {
        let combined = dimensionMetaTags(type: subjectType, selections: filters.dimensions)
            + filters.tags.compactMap { tag -> String? in
                if case .publicTag(let value) = tag { return value }
                return nil
            }
        var seen = Set<String>()
        return combined.filter { seen.insert($0).inserted }
    }

    private func buildSearchFilterParts(nsfwEnabled: Bool) -> SearchFilterParts? {
        let typeFilter = subjectType.concreteOrNil.map { [$0.rawValue] }
        let meta = collectedMetaTags()
        let metaTagsFilter = meta.isEmpty ? nil : meta
        let user = filters.tags.compactMap { tag -> String? in
            if case .user(let value) = tag { return value }
            return nil
        }
        let userTagsFilter = user.isEmpty ? nil : user
        let airDateFilter = filters.airtime?.dateRange()
        let rankFilter = effectiveSort == .rank ? [">=1"] : nil
        // 开启 NSFW 时不传 `nsfw` 让服务端放行；关闭时显式传 `false` 使结果密集。
        let nsfwFilter: Bool? = nsfwEnabled ? nil : false

        if typeFilter == nil && metaTagsFilter == nil && userTagsFilter == nil
            && airDateFilter == nil && rankFilter == nil && nsfwFilter == nil {
            return nil
        }
        return SearchFilterParts(
            type: typeFilter,
            metaTags: metaTagsFilter,
            userTags: userTagsFilter,
            airDate: airDateFilter,
            rank: rankFilter,
            nsfw: nsfwFilter
        )
    }
}

private struct SearchFilterParts {
    let type: [Int]?
    let metaTags: [String]?
    let userTags: [String]?
    let airDate: [String]?
    let rank: [String]?
    let nsfw: Bool?
}

public extension SearchAirtime {
    /// 转换为搜索接口的闭合日期区间数组（预测性公历润年计算，四位年份补零）。
    func dateRange() -> [String] {
        if let startYear, let endYear, startYear == endYear {
            let y = paddedYear(startYear)
            guard let month else {
                return [">=\(y)-01-01", "<=\(y)-12-31"]
            }
            let mm = paddedTwoDigits(month)
            let lastDay = prolepticLastDayOfMonth(year: startYear, month: month)
            return [">=\(y)-\(mm)-01", "<=\(y)-\(mm)-\(paddedTwoDigits(lastDay))"]
        }
        var result: [String] = []
        if let startYear {
            result.append(">=\(paddedYear(startYear))-01-01")
        }
        if let endYear {
            result.append("<=\(paddedYear(endYear))-12-31")
        }
        return result
    }
}

private func paddedYear(_ year: Int) -> String {
    let raw = String(year)
    return raw.count >= 4 ? raw : String(repeating: "0", count: 4 - raw.count) + raw
}

private func paddedTwoDigits(_ value: Int) -> String {
    value < 10 ? "0\(value)" : "\(value)"
}

private func prolepticLastDayOfMonth(year: Int, month: Int) -> Int {
    let isLeap = (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0)
    switch month {
    case 2: return isLeap ? 29 : 28
    case 4, 6, 9, 11: return 30
    default: return 31
    }
}

private extension SearchSort {
    var browseWireValue: String {
        switch self {
        case .rank: "rank"
        case .trends: "trends"
        case .collects: "collects"
        case .date: "date"
        case .title: "title"
        }
    }

    var searchWireValue: String {
        switch self {
        case .rank: "rank"
        case .collects: "heat"
        case .trends, .date, .title:
            preconditionFailure("搜索接口不支持排序: \(self)")
        }
    }
}
