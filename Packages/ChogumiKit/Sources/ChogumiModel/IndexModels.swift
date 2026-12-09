import Foundation

// MARK: - 目录类别、详情与收录项

/// 目录收录的 7 类对象（对齐 p1 `IndexRelatedCategory`）。
public enum IndexCategory: Int, Sendable, Equatable, Hashable, CaseIterable {
    case subject = 0
    case character = 1
    case person = 2
    case episode = 3
    case blog = 4
    case groupTopic = 5
    case subjectTopic = 6

    public static func from(_ code: Int) -> IndexCategory? {
        IndexCategory(rawValue: code)
    }
}

public struct IndexTarget: Sendable, Equatable, Hashable {
    public let category: IndexCategory
    public let id: Int

    public init(category: IndexCategory, id: Int) {
        self.category = category
        self.id = id
    }
}

public func indexCategoryOf(_ type: TopicType) -> IndexCategory {
    switch type {
    case .subject: .subjectTopic
    case .group: .groupTopic
    }
}

public struct SubjectTypeCount: Sendable, Equatable, Hashable {
    public let type: SubjectType
    public let count: Int

    public init(type: SubjectType, count: Int) {
        self.type = type
        self.count = count
    }
}

public struct IndexCategoryCount: Sendable, Equatable, Hashable {
    public let category: IndexCategory
    public let count: Int

    public init(category: IndexCategory, count: Int) {
        self.category = category
        self.count = count
    }
}

public struct IndexDetailsBo: Identifiable, Sendable, Equatable, Hashable {
    public let id: Int
    public let title: String
    public let description: String
    public let total: Int
    public let collects: Int
    public let replies: Int
    public let typeCounts: [SubjectTypeCount]
    public let categoryCounts: [IndexCategoryCount]
    public let createdAtMillis: Int64
    public let updatedAtMillis: Int64
    public let creator: UserBo?
    public let isCollected: Bool
    public let isPrivate: Bool
    public let isOwn: Bool

    public init(
        id: Int,
        title: String,
        description: String = "",
        total: Int = 0,
        collects: Int = 0,
        replies: Int = 0,
        typeCounts: [SubjectTypeCount] = [],
        categoryCounts: [IndexCategoryCount] = [],
        createdAtMillis: Int64 = 0,
        updatedAtMillis: Int64 = 0,
        creator: UserBo? = nil,
        isCollected: Bool = false,
        isPrivate: Bool = false,
        isOwn: Bool = false
    ) {
        self.id = id
        self.title = title
        self.description = description
        self.total = total
        self.collects = collects
        self.replies = replies
        self.typeCounts = typeCounts
        self.categoryCounts = categoryCounts
        self.createdAtMillis = createdAtMillis
        self.updatedAtMillis = updatedAtMillis
        self.creator = creator
        self.isCollected = isCollected
        self.isPrivate = isPrivate
        self.isOwn = isOwn
    }

    /// 当前目录是否允许切换收藏状态（顶栏收藏按钮显隐与写保护共用同一真源）：
    /// 与 bgm.tv 网页端一致，自己创建的目录不允许收藏也不展示取消收藏入口。
    public var canToggleCollection: Bool {
        !isOwn
    }
}

public struct IndexMembership: Sendable, Equatable, Hashable {
    public let index: IndexBo
    /// 已收录时为收录行自身 `id`，未收录为 `nil`。
    public let relatedId: Int?

    public init(index: IndexBo, relatedId: Int?) {
        self.index = index
        self.relatedId = relatedId
    }
}

public func defaultIndexCategory(_ details: IndexDetailsBo) -> IndexCategory {
    details.categoryCounts.first?.category ?? .subject
}

/// 目录收录项（7 类统一模型）。
public struct IndexEntryBo: Identifiable, WorkSortKey, Sendable, Equatable, Hashable {
    /// 收录行自身 ID（移出 / 修改评语与排序用）。
    public let id: Int
    /// 被收录对象 ID。
    public let targetId: Int
    public let category: IndexCategory
    public let name: String
    public let nameCn: String
    public let cover: String?
    public let subjectType: SubjectType
    public let info: String
    public let parentName: String
    public let episodeSort: Double?
    public let comment: String
    public let order: Int
    public let ratingScore: Double
    public let ratingTotal: Int
    public let date: SubjectYearMonth?

    public var target: IndexTarget {
        IndexTarget(category: category, id: targetId)
    }

    public var displayName: String {
        displayNameOf(name: name, nameCn: nameCn)
    }

    public init(
        id: Int,
        targetId: Int,
        category: IndexCategory = .subject,
        name: String,
        nameCn: String = "",
        cover: String? = nil,
        subjectType: SubjectType = .unknown,
        info: String = "",
        parentName: String = "",
        episodeSort: Double? = nil,
        comment: String = "",
        order: Int = 0,
        ratingScore: Double = 0,
        ratingTotal: Int = 0,
        date: SubjectYearMonth? = nil
    ) {
        self.id = id
        self.targetId = targetId
        self.category = category
        self.name = name
        self.nameCn = nameCn
        self.cover = cover
        self.subjectType = subjectType
        self.info = info
        self.parentName = parentName
        self.episodeSort = episodeSort
        self.comment = comment
        self.order = order
        self.ratingScore = ratingScore
        self.ratingTotal = ratingTotal
        self.date = date
    }

    public func withOrder(_ newOrder: Int) -> IndexEntryBo {
        IndexEntryBo(
            id: id,
            targetId: targetId,
            category: category,
            name: name,
            nameCn: nameCn,
            cover: cover,
            subjectType: subjectType,
            info: info,
            parentName: parentName,
            episodeSort: episodeSort,
            comment: comment,
            order: newOrder,
            ratingScore: ratingScore,
            ratingTotal: ratingTotal,
            date: date
        )
    }
}

public enum IndexEntrySort: String, Sendable, Equatable, Hashable, CaseIterable {
    case order
    case rating
}

public func indexEntrySortOptions(category: IndexCategory, publicRatings: Bool) -> [IndexEntrySort] {
    (publicRatings && category == .subject) ? [.order, .rating] : [.order]
}

public func indexEntriesNeedAll(sort: IndexEntrySort, isOwn: Bool) -> Bool {
    sort == .rating || isOwn
}

public func sortIndexEntries(
    _ entries: [IndexEntryBo],
    sort: IndexEntrySort,
    publicRatings: Bool
) -> [IndexEntryBo] {
    let effective: IndexEntrySort = publicRatings ? sort : .order
    switch effective {
    case .order:
        return entries
    case .rating:
        return sortByRating(entries)
    }
}

/// 条目 `info` 取前两段（空段丢弃）。
public func subjectInfoHead(_ info: String) -> [String] {
    info.components(separatedBy: " / ")
        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
        .prefix(2)
        .map { $0 }
}

// MARK: - 最小编辑重排（O(n²) DP）

/// 服务端目录写入频控上限：单账号每 5 分钟最多 15 次（`LimitAction.IndexEdit`）。
public let indexEditsPerWindow = 15
/// 服务端目录写入频控滑动窗口时长（5 分钟，单位毫秒）。
public let indexEditWindowMillis: Int64 = 5 * 60 * 1_000

private let indexMinOrder: Int64 = 0
private let indexMaxOrder: Int64 = 16_777_215
private let indexOrderGap: Int64 = 1_024

/// 单条收录需要写入的排序变更（带原值供失败回滚及评语原样回传）。
public struct IndexOrderChange: Sendable, Equatable, Hashable {
    public let relatedId: Int
    public let order: Int
    public let previous: Int
    public let comment: String

    public init(relatedId: Int, order: Int, previous: Int, comment: String) {
        self.relatedId = relatedId
        self.order = order
        self.previous = previous
        self.comment = comment
    }
}

public struct IndexReorder: Sendable, Equatable {
    public let entries: [IndexEntryBo]
    public let changes: [IndexOrderChange]

    public init(entries: [IndexEntryBo], changes: [IndexOrderChange]) {
        self.entries = entries
        self.changes = changes
    }
}

private struct IndexSortKey: Comparable {
    let order: Int64
    let id: Int

    static func < (lhs: IndexSortKey, rhs: IndexSortKey) -> Bool {
        lhs.order != rhs.order ? lhs.order < rhs.order : lhs.id < rhs.id
    }

    func next(id: Int) -> IndexSortKey {
        id > self.id ? IndexSortKey(order: order, id: id) : IndexSortKey(order: order + 1, id: id)
    }
}

/// 将目录同一类别的全量收录 `entries` 按目标排列 `ids` 排出改动条数最少的 `order` 序列；
/// `ids` 必须是 `entries.map(\.id)` 的一个排列，否则返回 `nil`。
public func indexReorderOf(entries: [IndexEntryBo], ids: [Int]) -> IndexReorder? {
    var byId: [Int: IndexEntryBo] = [:]
    byId.reserveCapacity(entries.count)
    for entry in entries {
        byId[entry.id] = entry
    }
    guard ids.count == entries.count, Set(ids) == Set(byId.keys) else {
        return nil
    }
    let sequence = ids.compactMap { byId[$0] }
    guard sequence.count == entries.count else { return nil }

    let keys = sequence.map { IndexSortKey(order: Int64($0.order), id: $0.id) }
    let kept = keptSlots(keys)
    var orders = keys.map(\.order)

    for pairIndex in 0..<(kept.count - 1) {
        let lower = kept[pairIndex]
        let upper = kept[pairIndex + 1]
        if lower + 1 >= upper { continue }
        let positions = Array((lower + 1)..<upper).map { $0 - 1 }
        let lowerKey: IndexSortKey? = lower > 0 ? keys[lower - 1] : nil
        let upperKey: IndexSortKey? = upper <= keys.count ? keys[upper - 1] : nil
        let filled = fillOrders(
            lower: lowerKey,
            upper: upperKey,
            ids: positions.map { keys[$0].id }
        )
        for (i, pos) in positions.enumerated() {
            orders[pos] = filled[i]
        }
    }

    let reordered = sequence.enumerated().map { index, entry in
        entry.withOrder(Int(orders[index]))
    }
    let changes: [IndexOrderChange] = zip(reordered, sequence).compactMap { updated, old in
        guard updated.order != old.order else { return nil }
        return IndexOrderChange(
            relatedId: updated.id,
            order: updated.order,
            previous: old.order,
            comment: old.comment
        )
    }
    return IndexReorder(entries: reordered, changes: changes)
}

private func keptSlots(_ keys: [IndexSortKey]) -> [Int] {
    let startSentinel = IndexSortKey(order: indexMinOrder, id: Int.min)
    let end = keys.count + 1
    var best = Array(repeating: -1, count: end + 1)
    var previous = Array(repeating: -1, count: end + 1)
    best[0] = 0

    for from in 0..<end {
        guard best[from] >= 0 else { continue }
        var placed = from == 0 ? startSentinel : keys[from - 1]
        for to in (from + 1)...end {
            let feasible = (to == end) ? (placed.order <= indexMaxOrder) : (keys[to - 1] > placed)
            if feasible {
                let score = best[from] + (to == end ? 0 : 1)
                if score > best[to] {
                    best[to] = score
                    previous[to] = from
                }
            }
            if to == end { break }
            placed = placed.next(id: keys[to - 1].id)
        }
    }

    var path: [Int] = []
    var cursor = end
    while cursor >= 0 {
        path.append(cursor)
        if cursor == 0 { break }
        cursor = previous[cursor]
    }
    return path.reversed()
}

/// 仅由 `keptSlots` 调用：调用方已按同一 `placed.next(id:)` 递推核实每对 `(lower, upper)` 之间严格满足 `placed < upper`
/// （当 `upper == nil` 时 `placed.order <= indexMaxOrder`），因此兜底分支绝不会越过上界锚点。
private func fillOrders(lower: IndexSortKey?, upper: IndexSortKey?, ids: [Int]) -> [Int64] {
    let count = ids.count
    guard count > 0 else { return [] }
    let floorOrder = lower?.order ?? (indexMinOrder - 1)
    if let upper {
        let span = upper.order - floorOrder
        if span > Int64(count) {
            return (0..<count).map { i in
                floorOrder + span * Int64(i + 1) / Int64(count + 1)
            }
        }
    } else {
        let base = lower?.order ?? (indexMinOrder - indexOrderGap)
        if base + indexOrderGap * Int64(count) <= indexMaxOrder {
            return (0..<count).map { i in
                base + indexOrderGap * Int64(i + 1)
            }
        }
    }
    var placed = lower ?? IndexSortKey(order: indexMinOrder, id: Int.min)
    return ids.map { id in
        placed = placed.next(id: id)
        return placed.order
    }
}
