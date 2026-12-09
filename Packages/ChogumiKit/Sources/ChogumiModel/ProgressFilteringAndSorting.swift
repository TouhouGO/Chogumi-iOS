import Foundation

// MARK: - 进度页排序与筛选

/// 进度页排序档位唯一枚举；各档比较规则仅由 `sortProgress` 实现。
public enum ProgressSort: String, Codable, Sendable, Equatable, Hashable, CaseIterable {
    case recent
    case latestAired
    case date
    case title
    case publicRating
    case myRating
}

/// 进度页排序配置（档位 + 是否反序）。
public struct ProgressOrder: Sendable, Equatable, Hashable {
    public let sort: ProgressSort
    public let reversed: Bool

    public init(sort: ProgressSort = .recent, reversed: Bool = false) {
        self.sort = sort
        self.reversed = reversed
    }

    /// 是否「大 / 新 / 高在前」唯一判定点：名称默认 A→Z（升序），其余档位默认降序。
    public var descending: Bool {
        sort == .title ? reversed : !reversed
    }

    /// 在指定分类与公共评分可见性下的有效排序；当前档不可用时退回默认排序。
    public func on(type: SubjectType?, publicRatings: Bool) -> ProgressOrder {
        progressSortsFor(type: type, publicRatings: publicRatings).contains(sort) ? self : ProgressOrder()
    }
}

/// 指定分类页允许的排序档位唯一判定点。
public func progressSortsFor(type: SubjectType?, publicRatings: Bool) -> [ProgressSort] {
    ProgressSort.allCases.filter { sort in
        switch sort {
        case .latestAired:
            return type == nil || type.map(EpisodeTracking.tracksEpisodes) ?? true
        case .publicRating:
            return publicRatings
        case .recent, .date, .title, .myRating:
            return true
        }
    }
}

/// 「最近操作时刻」唯一判定点：收藏记录更新时间与最后一次看过某集时刻取较大者。
public func lastActiveAt(collectionUpdatedAt: Int64, latestWatchedAt: Int64?) -> Int64 {
    max(collectionUpdatedAt, latestWatchedAt ?? 0)
}

private let simplifiedChineseLocale = Locale(identifier: "zh-Hans")

/// 作品名与标签的唯一比较器：中文按拼音、拉丁字母不分大小写。
public func compareTitles(_ lhs: String, _ rhs: String) -> ComparisonResult {
    lhs.compare(
        rhs,
        options: [.caseInsensitive, .diacriticInsensitive],
        range: nil,
        locale: simplifiedChineseLocale
    )
}

private let sortableDateRegex: NSRegularExpression = try! NSRegularExpression(pattern: #"^\d{4}-\d{2}.*$"#)

private func sortableDate(_ raw: String?) -> String? {
    guard let raw else { return nil }
    let ns = raw as NSString
    let range = NSRange(location: 0, length: ns.length)
    return sortableDateRegex.firstMatch(in: raw, range: range) != nil ? raw : nil
}

/// 进度页排序唯一入口：缺失值不论方向恒排在最后，平局按 `subjectId` 升序稳定打破。
public func sortProgress(
    items: [UserCollectionBo],
    order: ProgressOrder,
    today: BangumiSite.CalendarDay,
    latestWatchedAt: [Int: Int64],
    episodes: [Int: [EpisodeBo]]
) -> [UserCollectionBo] {
    let descending = order.descending
    return items.sorted { lhs, rhs in
        let cmp: ComparisonResult
        switch order.sort {
        case .recent:
            let a = lastActiveAt(collectionUpdatedAt: lhs.updatedAtMillis, latestWatchedAt: latestWatchedAt[lhs.subjectId])
            let b = lastActiveAt(collectionUpdatedAt: rhs.updatedAtMillis, latestWatchedAt: latestWatchedAt[rhs.subjectId])
            cmp = compareOptionalComparable(a, b, descending: descending)
        case .latestAired:
            let a = episodes[lhs.subjectId].flatMap { EpisodeTracking.lastAiredEpisode(episodes: $0, today: today) }?.airdate
            let b = episodes[rhs.subjectId].flatMap { EpisodeTracking.lastAiredEpisode(episodes: $0, today: today) }?.airdate
            cmp = compareOptionalComparable(a, b, descending: descending)
        case .date:
            let a = sortableDate(lhs.subject?.date)
            let b = sortableDate(rhs.subject?.date)
            cmp = compareOptionalComparable(a, b, descending: descending)
        case .title:
            let a = lhs.subject?.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
            let b = rhs.subject?.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
            let cleanA = (a?.isEmpty == false) ? a : nil
            let cleanB = (b?.isEmpty == false) ? b : nil
            cmp = compareOptional(cleanA, cleanB, descending: descending, compare: compareTitles)
        case .publicRating:
            let a = lhs.subject.flatMap { $0.ratingScore > 0 ? $0.ratingScore : nil }
            let b = rhs.subject.flatMap { $0.ratingScore > 0 ? $0.ratingScore : nil }
            cmp = compareOptionalComparable(a, b, descending: descending)
        case .myRating:
            let a = lhs.rate > 0 ? lhs.rate : nil
            let b = rhs.rate > 0 ? rhs.rate : nil
            cmp = compareOptionalComparable(a, b, descending: descending)
        }
        if cmp != .orderedSame {
            return cmp == .orderedAscending
        }
        return lhs.subjectId < rhs.subjectId
    }
}

private func compareOptionalComparable<T: Comparable>(
    _ lhs: T?,
    _ rhs: T?,
    descending: Bool
) -> ComparisonResult {
    compareOptional(lhs, rhs, descending: descending) { a, b in
        if a < b { return .orderedAscending }
        if a > b { return .orderedDescending }
        return .orderedSame
    }
}

private func compareOptional<T>(
    _ lhs: T?,
    _ rhs: T?,
    descending: Bool,
    compare: (T, T) -> ComparisonResult
) -> ComparisonResult {
    switch (lhs, rhs) {
    case (nil, nil):
        return .orderedSame
    case (nil, .some):
        return .orderedDescending
    case (.some, nil):
        return .orderedAscending
    case (.some(let a), .some(let b)):
        return descending ? compare(b, a) : compare(a, b)
    }
}

/// 逐集数据就绪状态。
public enum EpisodeDataState: Sendable, Equatable, Hashable {
    case loading
    case failed
    case ready
}

/// 逐集数据是否齐备的唯一判定点（空列表代表已返回零集，与 `nil` 尚未返回严格区分）。
public func episodeDataState(
    subjectType: SubjectType,
    episodes: [EpisodeBo]?,
    watchStates: [Int: EpisodeStatus]?,
    loadFailed: Bool
) -> EpisodeDataState {
    if !EpisodeTracking.tracksEpisodes(subjectType) || (episodes != nil && watchStates != nil) {
        return .ready
    }
    return loadFailed ? .failed : .loading
}

/// 进度筛选面板里的一项（标签或分类取值）：命中部数及最近动过的最多 3 部封面。
public struct ProgressFilterOption<Key: Sendable & Hashable>: Sendable, Equatable {
    public let key: Key
    public let count: Int
    public let recent: [SubjectBo]

    public init(key: Key, count: Int, recent: [SubjectBo]) {
        self.key = key
        self.count = count
        self.recent = recent
    }
}

private let filterOptionCoversLimit = 3

/// 按最近操作顺序汇总各筛选键的计数与代表封面。
public func filterOptionsOf<Key: Sendable & Hashable>(
    items: [UserCollectionBo],
    latestWatchedAt: [Int: Int64],
    keysOf: (UserCollectionBo) -> [Key]
) -> [ProgressFilterOption<Key>] {
    let byRecent = items.sorted { lhs, rhs in
        let a = lastActiveAt(collectionUpdatedAt: lhs.updatedAtMillis, latestWatchedAt: latestWatchedAt[lhs.subjectId])
        let b = lastActiveAt(collectionUpdatedAt: rhs.updatedAtMillis, latestWatchedAt: latestWatchedAt[rhs.subjectId])
        if a != b { return a > b }
        return lhs.subjectId < rhs.subjectId
    }
    var order: [Key] = []
    var members: [Key: [UserCollectionBo]] = [:]
    for item in byRecent {
        var seenInItem = Set<Key>()
        for key in keysOf(item) where seenInItem.insert(key).inserted {
            if members[key] == nil {
                order.append(key)
            }
            members[key, default: []].append(item)
        }
    }
    return order.map { key in
        let works = members[key] ?? []
        let covers = Array(works.compactMap(\.subject).prefix(filterOptionCoversLimit))
        return ProgressFilterOption(key: key, count: works.count, recent: covers)
    }
}

/// 可选用户标签统计：按部数降序，同部数按拼音名称升序。
public func availableProgressTags(
    collections: [UserCollectionBo],
    latestWatchedAt: [Int: Int64]
) -> [ProgressFilterOption<String>] {
    filterOptionsOf(items: collections, latestWatchedAt: latestWatchedAt) { item in
        item.tags.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }.sorted { lhs, rhs in
        if lhs.count != rhs.count { return lhs.count > rhs.count }
        return compareTitles(lhs.key, rhs.key) == .orderedAscending
    }
}

/// 筛选面板标签排列：打开时已选中的置顶，其余维持原序。
public func progressPanelTags(
    options: [ProgressFilterOption<String>],
    pinned: Set<String>
) -> [ProgressFilterOption<String>] {
    let top = options.filter { pinned.contains($0.key) }
    let rest = options.filter { !pinned.contains($0.key) }
    return top + rest
}

/// 标签筛选并集匹配；未选中任何标签时恒通过。
public func matchesTagFilter(tags: [String], selected: Set<String>) -> Bool {
    selected.isEmpty || tags.contains(where: selected.contains)
}

// MARK: - 延迟提交时钟与待提交模型

public enum CommitClock {
    /// 逐集连点合并停手窗口（1.5 秒，避开 5 分钟 10 次限流）。
    public static let epCommitDelayMillis: Int64 = 1_500
    public static let epCommitDelayNanos: UInt64 = 1_500_000_000

    /// 海报长按标记可撤销窗口（4 秒）。
    public static let collectionMarkWindowMillis: Int64 = 4_000
    public static let collectionMarkWindowNanos: UInt64 = 4_000_000_000

    /// 单调纳秒时钟（用于跨页面同步待提交倒计时）。
    public static func nowNanos() -> UInt64 {
        DispatchTime.now().uptimeNanoseconds
    }

    /// 距 `commitAtNanos` 还剩的比例（`1.0` 刚开始，`0.0` 到点）。
    public static func remainingFraction(
        commitAtNanos: UInt64,
        nowNanos: UInt64,
        windowNanos: UInt64
    ) -> Double {
        guard windowNanos > 0, commitAtNanos > nowNanos else { return 0 }
        let remaining = Double(commitAtNanos - nowNanos) / Double(windowNanos)
        return min(max(remaining, 0), 1)
    }
}

/// 逐集连点待提交视觉态（`+N` 次数、提交时刻与是否展示增量角标）。
public struct EpPendingVisual: Sendable, Equatable, Hashable {
    public let count: Int
    public let commitAtNanos: UInt64
    public let showsIncrementBadge: Bool

    public init(count: Int, commitAtNanos: UInt64, showsIncrementBadge: Bool = true) {
        self.count = count
        self.commitAtNanos = commitAtNanos
        self.showsIncrementBadge = showsIncrementBadge
    }
}

/// 海报长按窗口内待提交的一笔收藏状态标记。
public struct PendingMark: Sendable, Equatable, Hashable {
    public let subjectId: Int
    public let type: CollectionType
    public let commitAtNanos: UInt64

    public init(subjectId: Int, type: CollectionType, commitAtNanos: UInt64) {
        self.subjectId = subjectId
        self.type = type
        self.commitAtNanos = commitAtNanos
    }
}

/// 全应用统一的「我的海报收藏状态 + 唯一待提交标记」视图快照。
public struct CollectionMarks: Sendable, Equatable {
    public let types: [Int: CollectionType]
    public let pending: PendingMark?

    public init(types: [Int: CollectionType] = [:], pending: PendingMark? = nil) {
        self.types = types
        self.pending = pending
    }

    public func pending(for subjectId: Int) -> PendingMark? {
        pending?.subjectId == subjectId ? pending : nil
    }
}

/// 发起页面身份句柄（值语义 UUID 区分不同页面实例）。
public struct MarkOrigin: Sendable, Equatable, Hashable {
    public let id: UUID

    public init(id: UUID = UUID()) {
        self.id = id
    }
}

/// 一笔海报标记提交失败通知（仅在发起页提示一次）。
public struct CollectionMarkFailure: Sendable, Equatable {
    public let origin: MarkOrigin
    public let subjectId: Int
    public let failure: Failure

    public init(origin: MarkOrigin, subjectId: Int, failure: Failure) {
        self.origin = origin
        self.subjectId = subjectId
        self.failure = failure
    }
}
