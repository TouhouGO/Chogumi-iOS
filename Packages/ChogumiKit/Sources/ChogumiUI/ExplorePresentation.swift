import ChogumiModel
import CoreGraphics
import Foundation
import SwiftUI
import Synchronization

// MARK: - 探索页纯展示投影与几何数学（跨平台可单测）

/// 探索页模块整理列表单行模型（固定排除顶部的「近期热门」沉浸舞台）。
public struct ExploreArrangeRow: Identifiable, Sendable, Equatable {
    public let id: String
    public let shelf: ExploreShelf
    public let entry: ShelfEntry
    public let title: String
    public let detailParts: [String]

    public init(
        id: String,
        shelf: ExploreShelf,
        entry: ShelfEntry,
        title: String,
        detailParts: [String]
    ) {
        self.id = id
        self.shelf = shelf
        self.entry = entry
        self.title = title
        self.detailParts = detailParts
    }
}

/// 探索页「近期热门」全幅影院画廊单张海报的几何变换参数。
public nonisolated struct ExploreCinemaSlideGeometry: Equatable, Sendable {
    public let offsetX: CGFloat
    public let scale: CGFloat
    public let rotationDegrees: Double
    public let opacity: Double
    public let dimOpacity: Double
    public let zIndex: Double

    public init(
        offsetX: CGFloat,
        scale: CGFloat,
        rotationDegrees: Double,
        opacity: Double,
        dimOpacity: Double,
        zIndex: Double
    ) {
        self.offsetX = offsetX
        self.scale = scale
        self.rotationDegrees = rotationDegrees
        self.opacity = opacity
        self.dimOpacity = dimOpacity
        self.zIndex = zIndex
    }
}

/// 探索页媒体库榜单策展卡与桂冠合集卡中的单条排名条目。
public nonisolated struct ExploreRankingCardItem: Identifiable, Sendable, Equatable {
    public let rank: Int
    public let subject: SubjectBo

    public var id: Int { subject.id }

    public init(rank: Int, subject: SubjectBo) {
        self.rank = rank
        self.subject = subject
    }
}

/// 探索页媒体库榜单策展卡单页数据（每页 3 条，如 `TOP 1–3` / `TOP 4–6` / `TOP 7–9`）。
public nonisolated struct ExploreRankingCardPage: Identifiable, Sendable, Equatable {
    public let id: Int
    public let rangeLabel: String
    public let items: [ExploreRankingCardItem]

    public init(id: Int, rangeLabel: String, items: [ExploreRankingCardItem]) {
        self.id = id
        self.rangeLabel = rangeLabel
        self.items = items
    }
}

/// 探索页媒体库双排海报墙单列（上、下两张竖版 3:4 封面）。
public nonisolated struct ExplorePosterWallColumn: Identifiable, Sendable, Equatable {
    public let id: String
    public let top: SubjectBo
    public let bottom: SubjectBo?

    public init(id: String, top: SubjectBo, bottom: SubjectBo?) {
        self.id = id
        self.top = top
        self.bottom = bottom
    }
}

/// 探索页媒体库桂冠合集卡单组数据（每组最多 3 部作品，驱动纵深三连封面与精选名录）。
public nonisolated struct ExploreLaureateGroup: Identifiable, Sendable, Equatable {
    public let id: Int
    public let pageIndex: Int
    public let items: [ExploreRankingCardItem]

    public init(id: Int, pageIndex: Int, items: [ExploreRankingCardItem]) {
        self.id = id
        self.pageIndex = pageIndex
        self.items = items
    }
}

/// 探索页媒体库海报拼贴墙单个错落格位（带行列稳定唯一 ID，防止重复循环填充时 SwiftUI 身份冲突）。
public nonisolated struct ExploreCollageCell: Identifiable, Sendable, Equatable {
    public let id: String
    public let subject: SubjectBo

    public init(id: String, subject: SubjectBo) {
        self.id = id
        self.subject = subject
    }
}

/// 探索页整页拉取轮次与单模块内联重试生命周期跟踪器：
/// - 整页轮次（`pageRound`）仅由页面级切换或全量下拉刷新推进，单模块内联重试（`singleShelfRetry`）按 `type + shelfId` 独立追踪；
/// - 重试单个失败模块绝不作废仍在加载的其他模块，多个并行单模块重试互不干扰，同一模块重复点击仅顶替自身前序令牌。
public nonisolated struct ExploreFetchLifetimeTracker: Sendable, Equatable {
    public nonisolated enum Scope: Sendable, Equatable, Hashable {
        case pageRound(token: UUID, type: SubjectType)
        case singleShelfRetry(key: String, token: UUID, type: SubjectType)

        public var type: SubjectType {
            switch self {
            case .pageRound(_, let type), .singleShelfRetry(_, _, let type):
                type
            }
        }
    }

    private var activePageRoundToken: UUID?
    private var activePageRoundType: SubjectType?
    private var reportedPageRoundFailure: Bool = false
    private var activeShelfRetryTokens: [String: UUID] = [:]
    private var reportedShelfRetryTokens: Set<UUID> = []

    public init() {}

    public static func shelfKey(type: SubjectType, shelfId: String) -> String {
        "\(type.rawValue)::\(shelfId)"
    }

    public mutating func beginPageRound(type: SubjectType, cancelRetries: Bool) -> Scope {
        if let previousType = activePageRoundType, previousType != type {
            cancelShelfRetries(for: previousType)
        }
        if cancelRetries {
            cancelShelfRetries(for: type)
        }
        let token = UUID()
        activePageRoundToken = token
        activePageRoundType = type
        reportedPageRoundFailure = false
        return .pageRound(token: token, type: type)
    }

    public mutating func beginShelfRetry(type: SubjectType, shelfId: String) -> Scope {
        let key = Self.shelfKey(type: type, shelfId: shelfId)
        if let prior = activeShelfRetryTokens.removeValue(forKey: key) {
            reportedShelfRetryTokens.remove(prior)
        }
        let token = UUID()
        activeShelfRetryTokens[key] = token
        return .singleShelfRetry(key: key, token: token, type: type)
    }

    public func isScopeActive(_ scope: Scope, selectedType: SubjectType) -> Bool {
        switch scope {
        case .pageRound(let token, let type):
            return selectedType == type
                && activePageRoundToken == token
                && activePageRoundType == type
        case .singleShelfRetry(let key, let token, let type):
            return selectedType == type
                && activeShelfRetryTokens[key] == token
        }
    }

    public func hasActiveShelfRetry(type: SubjectType, shelfId: String) -> Bool {
        activeShelfRetryTokens[Self.shelfKey(type: type, shelfId: shelfId)] != nil
    }

    /// 若 `scope` 仍是该模块的当前活动重试令牌则清理并返回 `true`；若已被更新的重试替换则返回 `false`。
    @discardableResult
    public mutating func finishShelfRetry(_ scope: Scope) -> Bool {
        guard case .singleShelfRetry(let key, let token, _) = scope,
              activeShelfRetryTokens[key] == token else {
            return false
        }
        activeShelfRetryTokens.removeValue(forKey: key)
        reportedShelfRetryTokens.remove(token)
        return true
    }

    public mutating func cancelShelfRetry(type: SubjectType, shelfId: String) {
        let key = Self.shelfKey(type: type, shelfId: shelfId)
        if let prior = activeShelfRetryTokens.removeValue(forKey: key) {
            reportedShelfRetryTokens.remove(prior)
        }
    }

    public mutating func cancelShelfRetries(for type: SubjectType) {
        let prefix = "\(type.rawValue)::"
        for (key, token) in activeShelfRetryTokens where key.hasPrefix(prefix) {
            activeShelfRetryTokens.removeValue(forKey: key)
            reportedShelfRetryTokens.remove(token)
        }
    }

    public mutating func invalidatePageRound(for type: SubjectType) {
        if activePageRoundType == type {
            activePageRoundToken = nil
            activePageRoundType = nil
            reportedPageRoundFailure = false
        }
    }

    public mutating func resetAll() {
        activePageRoundToken = nil
        activePageRoundType = nil
        reportedPageRoundFailure = false
        activeShelfRetryTokens.removeAll()
        reportedShelfRetryTokens.removeAll()
    }

    public mutating func consumeFailureReportPermit(for scope: Scope, selectedType: SubjectType) -> Bool {
        guard isScopeActive(scope, selectedType: selectedType) else { return false }
        switch scope {
        case .pageRound:
            guard !reportedPageRoundFailure else { return false }
            reportedPageRoundFailure = true
            return true
        case .singleShelfRetry(_, let token, _):
            guard !reportedShelfRetryTokens.contains(token) else { return false }
            reportedShelfRetryTokens.insert(token)
            return true
        }
    }
}

public enum ExplorePresentation {
    /// 探索页顶栏五类作品顺序（与领域 `SubjectType.contentDomains` 唯一对齐）。
    public nonisolated static let subjectTypes: [SubjectType] = SubjectType.contentDomains

    /// 将可能含换行符的标题压平为单行空白分隔文本，配合定高单行槽位杜绝折行高度抖动。
    public nonisolated static func singleLineTitle(_ raw: String) -> String {
        raw
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    /// 探索页全幅影院浮雕画廊头图高度：`min(max(width * 1.32, 520), 556)`，为放大后的 3:4 影院海报舞台留足顶栏与字幕呼吸空间，同时保留下方单排玻璃控制台与首条模块露出。
    public nonisolated static func cinemaHeroHeight(forScreenWidth width: CGFloat) -> CGFloat {
        let safeWidth = width.isFinite && width > 0 ? width : 393
        return min(max(safeWidth * 1.32, 520), 556)
    }

    /// 模块显示裁决：加载中显示骨架占位，有内容显示内容，失败保留模块标题与内联重试条（确保已启用模块在服务端异常时不静默消失）；仅已确认无结果时隐藏。
    public nonisolated static func shouldShowShelf(_ load: Load<[SubjectBo]>) -> Bool {
        switch load {
        case .pending, .failed:
            true
        case .ready(let items, _):
            !items.isEmpty
        }
    }

    /// 整行方块（斜瀑宽卡 / 叠层方卡 / 纯封面卡）作品去重（与安卓端 `rowWorks` 严格一致）：
    /// - 任一块尚在 `.pending` 时整行保持 `.pending`，防止后到块引起先画封面跳变；
    /// - 按顺序为每块挑出前面各块未用过的前 `take` 部作品；全被用完时退回自身前 `take` 部，保证方块不空。
    public nonisolated static func rowWorks(
        loads: [Load<[SubjectBo]>],
        take: Int
    ) -> [Load<[SubjectBo]>] {
        guard take > 0 else { return loads }
        if loads.contains(where: {
            if case .pending = $0 { return true }
            return false
        }) {
            return Array(repeating: .pending, count: loads.count)
        }
        var used = Set<Int>()
        return loads.map { load in
            guard case .ready(let items, let fromCache) = load else {
                return load
            }
            let fresh = items.filter { !used.contains($0.id) }.prefix(take)
            let picked = fresh.isEmpty ? Array(items.prefix(take)) : Array(fresh)
            for item in picked {
                used.insert(item.id)
            }
            return .ready(picked, fromCache: fromCache)
        }
    }

    /// 将作品列表分页为媒体库榜单策展卡页（每页 `pageSize` 条，最多 `maxItems` 条，如 `TOP 1–3` / `TOP 4–6` / `TOP 7–9`）。
    public nonisolated static func rankingCardPages(
        from subjects: [SubjectBo],
        pageSize: Int = 3,
        maxItems: Int = 9
    ) -> [ExploreRankingCardPage] {
        let safePageSize = max(1, pageSize)
        let limited = Array(subjects.prefix(max(0, maxItems)))
        guard !limited.isEmpty else { return [] }
        var pages: [ExploreRankingCardPage] = []
        var cursor = 0
        var pageIdx = 0
        while cursor < limited.count {
            let end = min(cursor + safePageSize, limited.count)
            let items = (cursor..<end).map { idx in
                ExploreRankingCardItem(rank: idx + 1, subject: limited[idx])
            }
            let startRank = cursor + 1
            let endRank = end
            let rangeLabel = startRank == endRank
                ? "TOP \(startRank)"
                : "TOP \(startRank)–\(endRank)"
            pages.append(ExploreRankingCardPage(id: pageIdx, rangeLabel: rangeLabel, items: items))
            cursor = end
            pageIdx += 1
        }
        return pages
    }

    /// 将作品列表配对为双排纯竖版海报墙的水平列集合（每列上下 2 张 3:4 海报）。
    public nonisolated static func posterWallColumns(
        from subjects: [SubjectBo],
        maxItems: Int = 16
    ) -> [ExplorePosterWallColumn] {
        let limited = Array(subjects.prefix(max(0, maxItems)))
        guard !limited.isEmpty else { return [] }
        var columns: [ExplorePosterWallColumn] = []
        var cursor = 0
        while cursor < limited.count {
            let top = limited[cursor]
            let bottom = (cursor + 1 < limited.count) ? limited[cursor + 1] : nil
            let colId = bottom.map { "\(top.id)_\($0.id)" } ?? "\(top.id)_single"
            columns.append(ExplorePosterWallColumn(id: colId, top: top, bottom: bottom))
            cursor += 2
        }
        return columns
    }

    /// 将作品列表分组为桂冠合集卡组（每组 `groupSize` 部作品，最多 `maxGroups` 组）。
    public nonisolated static func laureateGroups(
        from subjects: [SubjectBo],
        groupSize: Int = 3,
        maxGroups: Int = 3
    ) -> [ExploreLaureateGroup] {
        let safeGroup = max(1, groupSize)
        let safeCap = max(0, maxGroups)
        guard safeCap > 0, !subjects.isEmpty else { return [] }
        let limited = Array(subjects.prefix(safeGroup * safeCap))
        var groups: [ExploreLaureateGroup] = []
        var cursor = 0
        var pageIndex = 0
        while cursor < limited.count {
            let end = min(cursor + safeGroup, limited.count)
            let items = (cursor..<end).map { idx in
                ExploreRankingCardItem(rank: idx + 1, subject: limited[idx])
            }
            groups.append(ExploreLaureateGroup(id: pageIndex, pageIndex: pageIndex, items: items))
            cursor = end
            pageIndex += 1
        }
        return groups
    }

    /// 构建海报拼贴墙的错落行矩阵（默认 3 行 × 每行 6 张 3:4 竖版海报）；
    /// 当作品数不足总格数时按行交错循环补齐，保证拼贴墙饱满无空洞且相邻行同列不重图。
    public nonisolated static func collageRows(
        from subjects: [SubjectBo],
        rowCount: Int = 3,
        itemsPerRow: Int = 6
    ) -> [[ExploreCollageCell]] {
        guard !subjects.isEmpty, rowCount > 0, itemsPerRow > 0 else { return [] }
        let count = subjects.count
        var rows: [[ExploreCollageCell]] = []
        rows.reserveCapacity(rowCount)
        var usedStarts = Set<Int>()
        var previousStart = -1

        for row in 0..<rowCount {
            var start = (row * itemsPerRow) % count
            if count > 1 && (start == previousStart || (usedStarts.contains(start) && usedStarts.count < count)) {
                let preferredStep = max(1, count / max(2, rowCount))
                var candidate = (max(0, previousStart) + preferredStep) % count
                var attempts = 0
                while attempts < count && (candidate == previousStart || (usedStarts.contains(candidate) && usedStarts.count < count)) {
                    candidate = (candidate + 1) % count
                    attempts += 1
                }
                start = candidate
            }
            usedStarts.insert(start)
            previousStart = start

            var cells: [ExploreCollageCell] = []
            cells.reserveCapacity(itemsPerRow)
            for col in 0..<itemsPerRow {
                let rawIndex = (start + col) % count
                let subject = subjects[rawIndex]
                cells.append(ExploreCollageCell(id: "\(row)_\(col)_\(subject.id)", subject: subject))
            }
            rows.append(cells)
        }
        return rows
    }

    /// 将探索页可见模块表投影为整理列表行（固定排除顶部不可移除的 `.trending` 沉浸舞台）。
    public nonisolated static func arrangeRows(
        type: SubjectType,
        today: BangumiSite.CalendarDay,
        layout: [ShelfEntry],
        shelves: [ExploreShelf]
    ) -> [ExploreArrangeRow] {
        _ = type
        _ = today
        let byId = Dictionary(uniqueKeysWithValues: layout.map { ($0.id, $0) })
        return shelves.compactMap { shelf in
            guard let entry = byId[shelf.id] else { return nil }
            let detailParts: [String]
            switch shelf {
            case .trending:
                return nil
            case .works(_, _, let content, let style):
                let isFixed: Bool = if case .works(let workEntry) = entry,
                                       case .fixed = workEntry.source {
                    true
                } else {
                    false
                }
                var parts = [style.displayTitle]
                if !isFixed, case .search(let criteria) = content {
                    parts.append(criteria.effectiveSort.displayLabel(isTagBrowse: criteria.isTagBrowse))
                }
                detailParts = parts
            case .tiles(_, _, _, let drawing):
                detailParts = ["方块", drawing.displayTitle]
            }
            return ExploreArrangeRow(
                id: entry.id,
                shelf: shelf,
                entry: entry,
                title: shelf.title.displayTitle,
                detailParts: detailParts
            )
        }
    }

    /// 顶部单排控制台入口紧凑文案（4 格紧凑排布不挤折行）。
    public nonisolated static func entryCompactLabel(for title: ExploreTitle) -> String {
        switch title {
        case .dailyCalendar: "放送"
        case .ranking: "排行"
        case .filters: "筛选"
        default: title.displayTitle
        }
    }

    /// 顶部单排控制台入口已核实 SF Symbols 图标名。
    public nonisolated static func entrySymbolName(for title: ExploreTitle) -> String {
        switch title {
        case .dailyCalendar: "calendar"
        case .ranking: "chart.bar.fill"
        case .filters: "slider.horizontal.3"
        default: "sparkles"
        }
    }

    /// 「今日放送」模块副标题段（星期 + 部数，供 `MetaText` 零中点排版）。
    public nonisolated static func todayOnAirMetaParts(
        today: BangumiSite.CalendarDay,
        count: Int
    ) -> [String] {
        var parts = [weekdayName(for: today.isoWeekday)]
        if count > 0 {
            parts.append("\(count) 部")
        }
        return parts
    }

    /// 1...7（周一至周日）对应的中文星期简名。
    public nonisolated static func weekdayName(for dayOfWeek: Int) -> String {
        switch dayOfWeek {
        case 1: "周一"
        case 2: "周二"
        case 3: "周三"
        case 4: "周四"
        case 5: "周五"
        case 6: "周六"
        default: "周日"
        }
    }

    /// 作品单行元信息段（年份 + 话数/卷数，供 `MetaText` 零中点排版）。
    public nonisolated static func subjectMetaParts(_ subject: SubjectBo) -> [String] {
        var parts: [String] = []
        if let date = subject.date, let ym = parseSubjectYearMonth(date) {
            parts.append(String(ym.year))
        }
        if subject.type == .book {
            if let volumes = subject.volumes, volumes > 0 {
                parts.append("\(volumes) 卷")
            } else if let eps = subject.eps, eps > 0 {
                parts.append("\(eps) 话")
            }
        } else if let eps = subject.eps, eps > 0 {
            parts.append("\(eps) 话")
        }
        return parts
    }

    /// 大海报焦点卡、榜单策展卡与策展大卡使用的丰满元信息段（年份 + 话数/卷数 + 最多 `maxTags` 项精选元标签，零中点）。
    public nonisolated static func heroMetaParts(_ subject: SubjectBo, maxTags: Int = 2) -> [String] {
        var parts = subjectMetaParts(subject)
        var seen = Set(parts)
        var addedTags = 0
        for rawTag in subject.metaTags {
            guard addedTags < maxTags else { break }
            let trimmed = rawTag.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !seen.contains(trimmed) else { continue }
            seen.insert(trimmed)
            parts.append(trimmed)
            addedTags += 1
        }
        return parts
    }

    /// 两张海报时左右邻居是同一部作品。按拖动方向排定两张卡的左右顺序，
    /// 回弹和切换焦点时保留该顺序，避免松手时海报穿过中心换边。
    public nonisolated static func cinemaPairLeadingIndex(active: Int, dragDelta: CGFloat, resting: Int) -> Int {
        guard dragDelta != 0 else { return resting }
        return dragDelta > 0 ? 1 - active : active
    }

    public nonisolated static func cinemaSlideDelta(
        from active: Int, to index: Int, count: Int, dragDelta: CGFloat, pairLeadingIndex: Int = 0
    ) -> CGFloat {
        guard count > 1 else { return 0 }
        if count == 2, index != active {
            let leading = cinemaPairLeadingIndex(active: active, dragDelta: dragDelta, resting: pairLeadingIndex)
            return (leading == active ? 1 : -1) + dragDelta
        }
        var diff = index - active
        let half = count / 2
        if diff > half {
            diff -= count
        } else if diff < -half {
            diff += count
        }
        return CGFloat(diff) + dragDelta
    }

    /// 近期热门影院浮雕画廊（方案 A）中距中心 `delta` 步的海报几何参数（支持循环索引与 1:1 跟手偏移）。
    public nonisolated static func cinemaSlideGeometry(
        delta: CGFloat,
        stepOffset: CGFloat = 168
    ) -> ExploreCinemaSlideGeometry {
        let absDelta = abs(delta)
        let clampedFar = min(absDelta, 2.0)
        let scale = max(0.68, 1.0 - clampedFar * 0.18)
        let rotation = max(-22.0, min(22.0, Double(-delta * 14.0)))
        let opacity: Double = if absDelta >= 1.75 {
            0.0
        } else if absDelta <= 1.0 {
            1.0 - Double(absDelta) * 0.38
        } else {
            max(0.0, 0.62 * (1.0 - Double(absDelta - 1.0) / 0.75))
        }
        let dim = min(0.30, Double(clampedFar) * 0.18)
        return ExploreCinemaSlideGeometry(
            offsetX: delta * stepOffset,
            scale: scale,
            rotationDegrees: rotation,
            opacity: opacity,
            dimOpacity: dim,
            zIndex: 10.0 - Double(absDelta)
        )
    }

    /// 顶层标签点击底栏右侧搜索钮时的统一路由决策（供 `AppRouter.openContextualSearch()` 与单元测试共用单一真源）。
    public nonisolated enum ContextualSearchTab: Sendable, Equatable {
        case today
        case explore
        case progress
        case circle
    }

    /// 底栏搜索浮钮的解析目标。
    public nonisolated enum ContextualSearchDispatch: Sendable, Equatable {
        case progressInline
        case globalOverlay(initialCriteria: SearchCriteria?)
    }

    /// 解析探索页点击底栏搜索浮钮时的初始全站搜索条件：
    /// - `searchAll == false`（默认，对齐安卓）：返回当前选中分类 `SearchCriteria(subjectType:)`（默认按收藏标注数 `.collects` 排序，首帧进入激活结果并收起键盘，保留底部搜索坞）；
    /// - `searchAll == true`：返回 `nil`，进入「全部」空闲搜索舞台（展示搜索历史并支持跨分类搜索）。
    public nonisolated static func contextualSearchCriteria(
        selectedType: SubjectType,
        searchAll: Bool
    ) -> SearchCriteria? {
        guard !searchAll else { return nil }
        return SearchCriteria(subjectType: selectedType.concreteOrNil ?? .anime)
    }

    public nonisolated static func resolveContextualSearch(
        tab: ContextualSearchTab,
        exploreSelectedType: SubjectType,
        exploreSearchAll: Bool
    ) -> ContextualSearchDispatch {
        switch tab {
        case .progress:
            .progressInline
        case .explore:
            .globalOverlay(
                initialCriteria: contextualSearchCriteria(
                    selectedType: exploreSelectedType,
                    searchAll: exploreSearchAll
                )
            )
        case .today, .circle:
            .globalOverlay(initialCriteria: nil)
        }
    }
}

// MARK: - 游戏平台官方矢量标志（Simple Icons 路径数据，严禁自绘设备轮廓）

/// 游戏平台官方矢量标志形状（24×24 视口等比缩放居中）：
/// - Nintendo Switch（Simple Icons 13.0.0, CC0 1.0）
/// - PlayStation 5（Simple Icons 16.36.0, CC0 1.0）
/// - Windows 11 / PC（Simple Icons 11.0.0, CC0 1.0）
/// - Xbox（Simple Icons 11.0.0, CC0 1.0）
/// - Android（Simple Icons 16.36.0, CC BY 3.0 Google）
public struct ExplorePlatformLogoShape: Shape, Sendable {
    public let platform: GamePlatform

    public init(platform: GamePlatform) {
        self.platform = platform
    }

    public func path(in rect: CGRect) -> Path {
        let raw = SVGPathBuilder.build(pathData: Self.svgPathData(for: platform))
        let bounds = raw.boundingRect
        guard bounds.width > 0, bounds.height > 0, rect.width > 0, rect.height > 0 else {
            return Path()
        }
        let scale = min(rect.width / bounds.width, rect.height / bounds.height)
        let dx = rect.midX - bounds.midX * scale
        let dy = rect.midY - bounds.midY * scale
        let transform = CGAffineTransform(translationX: dx, y: dy).scaledBy(x: scale, y: scale)
        return raw.applying(transform)
    }

    public nonisolated static func svgPathData(for platform: GamePlatform) -> String {
        switch platform {
        case .switch:
            "M 14.176 24 h 3.674 c 3.376 0 6.15 -2.774 6.15 -6.15 V 6.15 C 24 2.775 21.226 0 17.85 0 H 14.1 c -.074 0 -.15 .074 -.15 .15 v 23.7 c -.001 .076 .075 .15 .226 .15z m 4.574 -13.199 c 1.351 0 2.399 1.125 2.399 2.398 0 1.352 -1.125 2.4 -2.399 2.4 -1.35 0 -2.4 -1.049 -2.4 -2.4 -.075 -1.349 1.05 -2.398 2.4 -2.398z M 11.4 0 H 6.15 C 2.775 0 0 2.775 0 6.15 v 11.7 C 0 21.226 2.775 24 6.15 24 h 5.25 c .074 0 .15 -.074 .15 -.149 V .15 c .001 -.076 -.075 -.15 -.15 -.15z M 9.676 22.051 H 6.15 c -2.326 0 -4.201 -1.875 -4.201 -4.201 V 6.15 c 0 -2.326 1.875 -4.201 4.201 -4.201 H 9.6 l .076 20.102z M 3.75 7.199 c 0 1.275 .975 2.25 2.25 2.25 s 2.25 -.975 2.25 -2.25 c 0 -1.273 -.975 -2.25 -2.25 -2.25 s -2.25 .977 -2.25 2.25z"
        case .ps5:
            "M 10.4499 14.56905 a 1.38287 1.38287 0 0 0 1.38287 -1.38287 v -2.37841 a .83315 .83315 0 0 1 .83416 -.83315 h 2.68403 a .03732 .03732 0 0 0 .03631 -.03732 V 9.4612 a .03631 .03631 0 0 0 -.0363 -.0363 H 12.1172 a 1.38287 1.38287 0 0 0 -1.38388 1.38286 v 2.38043 a .83416 .83416 0 0 1 -.83315 .83415 H 7.25347 a .03631 .03631 0 0 0 -.03631 .03632 v .47608 a .03631 .03631 0 0 0 .03631 .03631z m 6.04488 -3.21156 V 9.4612 a .03631 .03631 0 0 1 .0363 -.0363 h 7.30772 a .03732 .03732 0 0 1 .03732 .0363 v .47609 a .03833 .03833 0 0 1 -.03732 .03732 h -6.20929 a .03631 .03631 0 0 0 -.0363 .03631 v 1.2356 a .3954 .3954 0 0 0 .3964 .39741 h 4.62267 a 1.46457 1.46457 0 0 1 0 2.9251 h -6.0812 a .03631 .03631 0 0 1 -.0363 -.0363 v -.47407 a .03631 .03631 0 0 1 .0363 -.03632 h 5.53047 a .91586 .91586 0 1 0 -.00706 -1.8307 h -4.72656 a .83315 .83315 0 0 1 -.83315 -.83416 m -10.84608 .28645 a .83466 .83466 0 0 0 0 -1.66932 H .03654 a .03732 .03732 0 0 1 -.03632 -.03732 V 9.4612 a .03631 .03631 0 0 1 .03632 -.0363 h 6.1528 a 1.38388 1.38388 0 0 1 0 2.76673 H 1.9328 a .83315 .83315 0 0 0 -.83315 .83416 v 1.51299 a .03631 .03631 0 0 1 -.03631 .0363 H .03654 a .03631 .03631 0 0 1 -.03632 -.04034 v -1.51298 a 1.38287 1.38287 0 0 1 1.38388 -1.37783Z"
        case .pc:
            "M 0 0 H 11.377 V 11.372 H 0Z M 12.623 0 H 24 V 11.372 H 12.623Z M 0 12.623 H 11.377 V 24 H 0Z m 12.623 0 H 24 V 24 H 12.623Z"
        case .xboxSeries:
            "M 4.102 21.033 C 6.211 22.881 8.977 24 12 24 c 3.026 0 5.789 -1.119 7.902 -2.967 1.877 -1.912 -4.316 -8.709 -7.902 -11.417 -3.582 2.708 -9.779 9.505 -7.898 11.417z m 11.16 -14.406 c 2.5 2.961 7.484 10.313 6.076 12.912 C 23.002 17.48 24 14.861 24 12.004 c 0 -3.34 -1.365 -6.362 -3.57 -8.536 0 0 -.027 -.022 -.082 -.042 -.063 -.022 -.152 -.045 -.281 -.045 -.592 0 -1.985 .434 -4.805 3.246z M 3.654 3.426 c -.057 .02 -.082 .041 -.086 .042 C 1.365 5.642 0 8.664 0 12.004 c 0 2.854 .998 5.473 2.661 7.533 -1.401 -2.605 3.579 -9.951 6.08 -12.91 -2.82 -2.813 -4.216 -3.245 -4.806 -3.245 -.131 0 -.223 .021 -.281 .046 v -.002z M 12 3.551 S 9.055 1.828 6.755 1.746 c -.903 -.033 -1.454 .295 -1.521 .339 C 7.379 .646 9.659 0 11.984 0 H 12 c 2.334 0 4.605 .646 6.766 2.085 -.068 -.046 -.615 -.372 -1.52 -.339 C 14.946 1.828 12 3.545 12 3.545 v .006z"
        case .android:
            "M 18.4395 5.5586 c -.675 1.1664 -1.352 2.3318 -2.0274 3.498 -.0366 -.0155 -.0742 -.0286 -.1113 -.043 -1.8249 -.6957 -3.484 -.8 -4.42 -.787 -1.8551 .0185 -3.3544 .4643 -4.2597 .8203 -.084 -.1494 -1.7526 -3.021 -2.0215 -3.4864 a 1.1451 1.1451 0 0 0 -.1406 -.1914 c -.3312 -.364 -.9054 -.4859 -1.379 -.203 -.475 .282 -.7136 .9361 -.3886 1.5019 1.9466 3.3696 -.0966 -.2158 1.9473 3.3593 .0172 .031 -.4946 .2642 -1.3926 1.0177 C 2.8987 12.176 .452 14.772 0 18.9902 h 24 c -.119 -1.1108 -.3686 -2.099 -.7461 -3.0683 -.7438 -1.9118 -1.8435 -3.2928 -2.7402 -4.1836 a 12.1048 12.1048 0 0 0 -2.1309 -1.6875 c .6594 -1.122 1.312 -2.2559 1.9649 -3.3848 .2077 -.3615 .1886 -.7956 -.0079 -1.1191 a 1.1001 1.1001 0 0 0 -.8515 -.5332 c -.5225 -.0536 -.9392 .3128 -1.0488 .5449z m -.0391 8.461 c .3944 .5926 .324 1.3306 -.1563 1.6503 -.4799 .3197 -1.188 .0985 -1.582 -.4941 -.3944 -.5927 -.324 -1.3307 .1563 -1.6504 .4727 -.315 1.1812 -.1086 1.582 .4941z M 7.207 13.5273 c .4803 .3197 .5506 1.0577 .1563 1.6504 -.394 .5926 -1.1038 .8138 -1.584 .4941 -.48 -.3197 -.5503 -1.0577 -.1563 -1.6504 .4008 -.6021 1.1087 -.8106 1.584 -.4941z"
        }
    }
}

/// 游戏平台官方矢量标志视图（集中复用品牌色，支持深浅自适应对比度）。
public struct ExplorePlatformLogoView: View {
    public let platform: GamePlatform
    public let maxSize: CGSize

    public init(
        platform: GamePlatform,
        maxSize: CGSize = CGSize(width: 56, height: 34)
    ) {
        self.platform = platform
        self.maxSize = maxSize
    }

    public var body: some View {
        ExplorePlatformLogoShape(platform: platform)
            .fill(ChogumiExploreColors.platformBrandColor(for: platform), style: FillStyle(eoFill: true))
            .frame(width: maxSize.width, height: maxSize.height)
            .accessibilityHidden(true)
    }
}

// MARK: - 制作公司标志图白边自动裁切与纯白底板承托（复刻安卓端 `LogoTrim` + `LogoImage`）

/// Bangumi 制作公司标志图白边自动裁切器：
/// - 四角像素均为近白（`R,G,B >= 235`）或近透明（`A < 16`）时，定位内容外接框并保留长边 `4%` 安全余量；
/// - 至少能裁掉单边 `8%` 留白时才执行裁切；红底/黑底等有色底标志原样保留。
public enum ExploreLogoTrimmer {
    private nonisolated static let blankAlphaThreshold: Int = 16
    private nonisolated static let blankChannelLevel: Int = 235
    private nonisolated static let marginRatio: Double = 0.04
    private nonisolated static let minimumTrimRatio: Double = 0.08

    public nonisolated static func contentBounds(in cgImage: CGImage) -> CGRect? {
        let width = cgImage.width
        let height = cgImage.height
        guard width > 0, height > 0 else { return nil }

        let bytesPerPixel = 4
        let bytesPerRow = width * bytesPerPixel
        var pixels = [UInt8](repeating: 0, count: height * bytesPerRow)

        guard let context = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        func isBlankPixel(x: Int, y: Int) -> Bool {
            let offset = (y * width + x) * bytesPerPixel
            let a = Int(pixels[offset + 3])
            if a < blankAlphaThreshold {
                return true
            }
            let r = min(255, Int(pixels[offset]) * 255 / a)
            let g = min(255, Int(pixels[offset + 1]) * 255 / a)
            let b = min(255, Int(pixels[offset + 2]) * 255 / a)
            return r >= blankChannelLevel && g >= blankChannelLevel && b >= blankChannelLevel
        }

        let corners = [(0, 0), (width - 1, 0), (0, height - 1), (width - 1, height - 1)]
        guard corners.allSatisfy({ isBlankPixel(x: $0.0, y: $0.1) }) else {
            return nil
        }

        var left = width
        var top = height
        var right = -1
        var bottom = -1

        for y in 0..<height {
            for x in 0..<width where !isBlankPixel(x: x, y: y) {
                if x < left { left = x }
                if x > right { right = x }
                if y < top { top = y }
                if y > bottom { bottom = y }
            }
        }
        guard right >= 0, bottom >= 0 else { return nil }

        let longestContentSide = max(right - left + 1, bottom - top + 1)
        let margin = Int(Double(longestContentSide) * marginRatio)
        let cropLeft = max(0, left - margin)
        let cropTop = max(0, top - margin)
        let cropRight = min(width, right + 1 + margin)
        let cropBottom = min(height, bottom + 1 + margin)

        let cropWidth = cropRight - cropLeft
        let cropHeight = cropBottom - cropTop
        guard cropWidth > 0, cropHeight > 0 else { return nil }

        let trimmedX = 1.0 - Double(cropWidth) / Double(width)
        let trimmedY = 1.0 - Double(cropHeight) / Double(height)
        guard trimmedX >= minimumTrimRatio || trimmedY >= minimumTrimRatio else {
            return nil
        }

        return CGRect(x: cropLeft, y: cropTop, width: cropWidth, height: cropHeight)
    }

    public nonisolated static func trimWhiteMarginIfNeeded(_ cgImage: CGImage) -> CGImage {
        guard let rect = contentBounds(in: cgImage),
              let cropped = cgImage.cropping(to: rect) else {
            return cgImage
        }
        return cropped
    }

    @concurrent
    public static func trimWhiteMarginAsync(_ cgImage: CGImage) async -> CGImage {
        trimWhiteMarginIfNeeded(cgImage)
    }
}

private final class ExploreTrimmedLogoCache: Sendable {
    static let shared = ExploreTrimmedLogoCache()
    private let storage = Mutex<[String: CGImage]>([:])

    func image(for url: URL) -> CGImage? {
        storage.withLock { $0[url.absoluteString] }
    }

    func store(_ image: CGImage, for url: URL) {
        storage.withLock { map in
            if map.count >= 64, let firstKey = map.keys.first {
                map.removeValue(forKey: firstKey)
            }
            map[url.absoluteString] = image
        }
    }
}

/// 探索页制作公司标志承托视图：有图时自动去白边并铺于纯白承托底板，缺图或取图失败时呈现克制中性图片占位（零截断双字母缩写）。
public struct ExploreCompanyLogoPlateView: View {
    public let loadState: Load<String?>
    public let resolvedURL: URL?
    public let maxPixelSize: Int
    public let size: CGSize
    public let cornerRadius: CGFloat

    @Environment(\.chogumiImageProvider) private var imageProvider
    @State private var loadedURL: URL?
    @State private var trimmedImage: CGImage?
    @State private var imageLoadFailed = false

    public init(
        loadState: Load<String?>,
        resolvedURL: URL?,
        maxPixelSize: Int = 240,
        size: CGSize,
        cornerRadius: CGFloat = ChogumiRadius.lg
    ) {
        self.loadState = loadState
        self.resolvedURL = resolvedURL
        self.maxPixelSize = maxPixelSize
        self.size = size
        self.cornerRadius = cornerRadius
    }

    public var body: some View {
        let shape = ChogumiCornerShape(radius: cornerRadius)

        Group {
            switch loadState {
            case .pending:
                shape
                    .fill(ChogumiColors.skeletonFill)

            case .ready:
                if let url = resolvedURL {
                    let activeImage = (loadedURL == url ? trimmedImage : nil)
                        ?? ExploreTrimmedLogoCache.shared.image(for: url)
                    Group {
                        if let activeImage {
                            ZStack {
                                shape
                                    .fill(ChogumiExploreColors.logoPlateBackground)
                                Image(decorative: activeImage, scale: 1, orientation: .up)
                                    .resizable()
                                    .scaledToFit()
                                    .padding(.horizontal, ChogumiSpacing.sm)
                                    .padding(.vertical, ChogumiSpacing.xs)
                            }
                            .clipShape(shape)
                            .overlay {
                                shape.strokeBorder(
                                    ChogumiColors.strokeSubtle,
                                    lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                                )
                            }
                        } else if imageLoadFailed && loadedURL == url {
                            missingLogoPlate(shape: shape)
                        } else {
                            shape
                                .fill(ChogumiColors.skeletonFill)
                        }
                    }
                    .task(id: url) {
                        await loadAndTrimIfNeeded(url: url)
                    }
                } else {
                    missingLogoPlate(shape: shape)
                }

            case .failed:
                missingLogoPlate(shape: shape)
            }
        }
        .frame(width: size.width, height: size.height)
        .accessibilityHidden(true)
    }

    private func missingLogoPlate(shape: ChogumiCornerShape) -> some View {
        ZStack {
            shape
                .fill(ChogumiColors.elevated)
                .overlay {
                    shape.strokeBorder(
                        ChogumiColors.strokeSubtle,
                        lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                    )
                }

            Image(systemName: "photo")
                .font(ChogumiTypography.sectionTitle)
                .foregroundStyle(ChogumiColors.inkTertiary)
        }
    }

    @MainActor
    private func loadAndTrimIfNeeded(url: URL) async {
        if loadedURL == url && trimmedImage != nil {
            return
        }
        imageLoadFailed = false
        let decoded = await CachedImageLoadCoordinator.load(
            url: url,
            maxPixelSize: maxPixelSize,
            imageProvider: imageProvider,
            cache: .shared
        )
        guard !Task.isCancelled else { return }
        guard let cgImage = decoded?.primaryCGImage else {
            loadedURL = url
            trimmedImage = nil
            imageLoadFailed = true
            return
        }
        let trimmed = await ExploreLogoTrimmer.trimWhiteMarginAsync(cgImage)
        guard !Task.isCancelled else { return }
        ExploreTrimmedLogoCache.shared.store(trimmed, for: url)
        loadedURL = url
        trimmedImage = trimmed
        imageLoadFailed = false
    }
}

/// 精简 SVG Path 解析器（完整覆盖 M/L/H/V/C/S/A/Z 绝对与相对指令，专供 Simple Icons 官方路径零失真绘制）。
private enum SVGPathBuilder {
    private enum Token {
        case command(Character)
        case number(Double)
    }

    nonisolated static func build(pathData: String) -> Path {
        let tokens = tokenize(pathData)
        var path = Path()
        var index = 0
        var command: Character = " "
        var current = CGPoint.zero
        var subpathStart = CGPoint.zero
        var lastCubicControl: CGPoint?

        func nextNumber() -> Double? {
            guard index < tokens.count, case .number(let value) = tokens[index] else {
                return nil
            }
            index += 1
            return value
        }

        func nextFlag() -> Bool? {
            guard let n = nextNumber() else { return nil }
            return n != 0
        }

        while index < tokens.count {
            if case .command(let cmd) = tokens[index] {
                command = cmd
                index += 1
                if command == "Z" || command == "z" {
                    path.closeSubpath()
                    current = subpathStart
                    lastCubicControl = nil
                    continue
                }
            }

            switch command {
            case "M", "m":
                guard let x = nextNumber(), let y = nextNumber() else { break }
                let pt = command == "m"
                    ? CGPoint(x: current.x + x, y: current.y + y)
                    : CGPoint(x: x, y: y)
                path.move(to: pt)
                current = pt
                subpathStart = pt
                lastCubicControl = nil
                command = command == "m" ? "l" : "L"

            case "L", "l":
                guard let x = nextNumber(), let y = nextNumber() else { break }
                let pt = command == "l"
                    ? CGPoint(x: current.x + x, y: current.y + y)
                    : CGPoint(x: x, y: y)
                path.addLine(to: pt)
                current = pt
                lastCubicControl = nil

            case "H", "h":
                guard let x = nextNumber() else { break }
                let pt = CGPoint(x: command == "h" ? current.x + x : x, y: current.y)
                path.addLine(to: pt)
                current = pt
                lastCubicControl = nil

            case "V", "v":
                guard let y = nextNumber() else { break }
                let pt = CGPoint(x: current.x, y: command == "v" ? current.y + y : y)
                path.addLine(to: pt)
                current = pt
                lastCubicControl = nil

            case "C", "c":
                guard let x1 = nextNumber(), let y1 = nextNumber(),
                      let x2 = nextNumber(), let y2 = nextNumber(),
                      let x = nextNumber(), let y = nextNumber() else { break }
                let rel = command == "c"
                let c1 = CGPoint(x: rel ? current.x + x1 : x1, y: rel ? current.y + y1 : y1)
                let c2 = CGPoint(x: rel ? current.x + x2 : x2, y: rel ? current.y + y2 : y2)
                let end = CGPoint(x: rel ? current.x + x : x, y: rel ? current.y + y : y)
                path.addCurve(to: end, control1: c1, control2: c2)
                current = end
                lastCubicControl = c2

            case "S", "s":
                guard let x2 = nextNumber(), let y2 = nextNumber(),
                      let x = nextNumber(), let y = nextNumber() else { break }
                let rel = command == "s"
                let c1: CGPoint = if let prev = lastCubicControl {
                    CGPoint(x: 2 * current.x - prev.x, y: 2 * current.y - prev.y)
                } else {
                    current
                }
                let c2 = CGPoint(x: rel ? current.x + x2 : x2, y: rel ? current.y + y2 : y2)
                let end = CGPoint(x: rel ? current.x + x : x, y: rel ? current.y + y : y)
                path.addCurve(to: end, control1: c1, control2: c2)
                current = end
                lastCubicControl = c2

            case "A", "a":
                guard let rx = nextNumber(), let ry = nextNumber(),
                      let xAxisRotation = nextNumber(),
                      let largeArc = nextFlag(), let sweep = nextFlag(),
                      let x = nextNumber(), let y = nextNumber() else { break }
                let rel = command == "a"
                let end = CGPoint(x: rel ? current.x + x : x, y: rel ? current.y + y : y)
                addSVGArc(
                    to: &path,
                    from: current,
                    to: end,
                    rx: rx,
                    ry: ry,
                    xAxisRotationDegrees: xAxisRotation,
                    largeArc: largeArc,
                    sweep: sweep
                )
                current = end
                lastCubicControl = nil

            default:
                index += 1
            }
        }
        return path
    }

    private nonisolated static func tokenize(_ raw: String) -> [Token] {
        var tokens: [Token] = []
        let chars = Array(raw)
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if ch.isWhitespace || ch == "," {
                i += 1
                continue
            }
            if ch.isLetter {
                tokens.append(.command(ch))
                i += 1
                continue
            }
            var buffer = ""
            if ch == "-" || ch == "+" {
                buffer.append(ch)
                i += 1
            }
            var sawDot = false
            while i < chars.count {
                let c = chars[i]
                if c.isNumber {
                    buffer.append(c)
                    i += 1
                } else if c == "." && !sawDot {
                    sawDot = true
                    buffer.append(c)
                    i += 1
                } else {
                    break
                }
            }
            if let value = Double(buffer) {
                tokens.append(.number(value))
            } else {
                i += 1
            }
        }
        return tokens
    }

    /// W3C SVG F.6.5 端点参数化椭圆弧转贝塞尔段。
    private nonisolated static func addSVGArc(
        to path: inout Path,
        from p1: CGPoint,
        to p2: CGPoint,
        rx rawRx: Double,
        ry rawRy: Double,
        xAxisRotationDegrees: Double,
        largeArc: Bool,
        sweep: Bool
    ) {
        if p1 == p2 { return }
        var rx = abs(rawRx)
        var ry = abs(rawRy)
        guard rx > 1e-6, ry > 1e-6 else {
            path.addLine(to: p2)
            return
        }

        let phi = xAxisRotationDegrees * .pi / 180.0
        let cosPhi = cos(phi)
        let sinPhi = sin(phi)

        let dx2 = (Double(p1.x - p2.x)) / 2.0
        let dy2 = (Double(p1.y - p2.y)) / 2.0
        let x1p = cosPhi * dx2 + sinPhi * dy2
        let y1p = -sinPhi * dx2 + cosPhi * dy2

        let lambda = (x1p * x1p) / (rx * rx) + (y1p * y1p) / (ry * ry)
        if lambda > 1.0 {
            let scale = sqrt(lambda)
            rx *= scale
            ry *= scale
        }

        let rx2 = rx * rx
        let ry2 = ry * ry
        let x1p2 = x1p * x1p
        let y1p2 = y1p * y1p
        let num = max(0.0, rx2 * ry2 - rx2 * y1p2 - ry2 * x1p2)
        let den = max(1e-9, rx2 * y1p2 + ry2 * x1p2)
        let sign = (largeArc == sweep) ? -1.0 : 1.0
        let coef = sign * sqrt(num / den)

        let cxp = coef * (rx * y1p / ry)
        let cyp = coef * -(ry * x1p / rx)

        let cx = cosPhi * cxp - sinPhi * cyp + Double(p1.x + p2.x) / 2.0
        let cy = sinPhi * cxp + cosPhi * cyp + Double(p1.y + p2.y) / 2.0

        func angle(_ ux: Double, _ uy: Double, _ vx: Double, _ vy: Double) -> Double {
            let dot = ux * vx + uy * vy
            let mag = max(1e-9, hypot(ux, uy) * hypot(vx, vy))
            let val = acos(min(1.0, max(-1.0, dot / mag)))
            return (ux * vy - uy * vx < 0) ? -val : val
        }

        let startAngle = angle(1, 0, (x1p - cxp) / rx, (y1p - cyp) / ry)
        var deltaAngle = angle(
            (x1p - cxp) / rx,
            (y1p - cyp) / ry,
            (-x1p - cxp) / rx,
            (-y1p - cyp) / ry
        )
        if !sweep && deltaAngle > 0 {
            deltaAngle -= 2 * .pi
        } else if sweep && deltaAngle < 0 {
            deltaAngle += 2 * .pi
        }

        let segments = max(1, Int(ceil(abs(deltaAngle) / (.pi / 2.0))))
        let step = deltaAngle / Double(segments)
        for seg in 0..<segments {
            let t1 = startAngle + Double(seg) * step
            let t2 = t1 + step
            let alpha = sin(step) * (sqrt(4.0 + 3.0 * pow(tan(step / 2.0), 2.0)) - 1.0) / 3.0

            let cos1 = cos(t1)
            let sin1 = sin(t1)
            let cos2 = cos(t2)
            let sin2 = sin(t2)

            let q1x = cos1 - alpha * sin1
            let q1y = sin1 + alpha * cos1
            let q2x = cos2 + alpha * sin2
            let q2y = sin2 - alpha * cos2

            func mapPoint(_ ux: Double, _ uy: Double) -> CGPoint {
                let x = cosPhi * (rx * ux) - sinPhi * (ry * uy) + cx
                let y = sinPhi * (rx * ux) + cosPhi * (ry * uy) + cy
                return CGPoint(x: x, y: y)
            }

            path.addCurve(
                to: mapPoint(cos2, sin2),
                control1: mapPoint(q1x, q1y),
                control2: mapPoint(q2x, q2y)
            )
        }
    }
}

// MARK: - 模块编辑面板高对比媒体库模板骨架缩略图（7 种作品样式 + 5 种方块画法）

/// 高对比度媒体库模板微缩骨架示意（以竖版 3:4 封面色块勾勒不同展示模板的结构差异）。
public struct ExploreStyleSketchView: View {
    public enum Kind: Equatable, Sendable {
        case work(WorkShelfStyle)
        case tile(TileDrawing)
    }

    public let kind: Kind

    public init(workStyle: WorkShelfStyle) {
        self.kind = .work(workStyle)
    }

    public init(tileDrawing: TileDrawing) {
        self.kind = .tile(tileDrawing)
    }

    private var blockColor: Color {
        ChogumiColors.accent.opacity(0.84)
    }

    private var mutedBlockColor: Color {
        ChogumiColors.accent.opacity(0.42)
    }

    private var softSurfaceColor: Color {
        ChogumiColors.accent.opacity(0.16)
    }

    private var lineColor: Color {
        ChogumiColors.inkTertiary.opacity(0.55)
    }

    public var body: some View {
        ZStack {
            ChogumiCornerShape(radius: ChogumiRadius.sm)
                .fill(ChogumiColors.surfaceRaised)

            content
                .padding(ChogumiSpacing.xs)
        }
        .frame(height: 60)
        .clipped()
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var content: some View {
        switch kind {
        case .work(.posterRow):
            HStack(spacing: 5) {
                ForEach(0..<4, id: \.self) { _ in
                    VStack(spacing: 3) {
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(blockColor)
                            .frame(width: 21, height: 28)
                        Capsule().fill(lineColor).frame(width: 17, height: 3)
                    }
                }
            }

        case .work(.posterWall):
            VStack(spacing: 4) {
                ForEach(0..<2, id: \.self) { row in
                    HStack(spacing: 4) {
                        ForEach(0..<5, id: \.self) { col in
                            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                .fill((row + col).isMultiple(of: 2) ? blockColor : mutedBlockColor)
                                .frame(width: 15, height: 20)
                        }
                    }
                }
            }

        case .work(.featurePoster):
            HStack(spacing: 7) {
                ForEach(0..<2, id: \.self) { idx in
                    ZStack(alignment: .bottomLeading) {
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(idx == 0 ? blockColor : mutedBlockColor)
                            .frame(width: 34, height: 44)
                        VStack(alignment: .leading, spacing: 2) {
                            Capsule().fill(Color.white.opacity(0.88)).frame(width: 20, height: 3)
                            Capsule().fill(Color.white.opacity(0.58)).frame(width: 14, height: 2.5)
                        }
                        .padding(4)
                    }
                }
            }

        case .work(.rankingCard):
            VStack(spacing: 4) {
                Capsule().fill(lineColor).frame(width: 34, height: 3)
                VStack(spacing: 3) {
                    ForEach(0..<3, id: \.self) { _ in
                        HStack(spacing: 5) {
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(blockColor)
                                .frame(width: 9, height: 11)
                            VStack(alignment: .leading, spacing: 2) {
                                Capsule().fill(lineColor).frame(width: 44, height: 3)
                                Capsule().fill(mutedBlockColor).frame(width: 24, height: 2.5)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(softSurfaceColor, in: RoundedRectangle(cornerRadius: 6, style: .continuous))

        case .work(.laureateCard):
            VStack(spacing: 4) {
                ZStack {
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(mutedBlockColor.opacity(0.65))
                        .frame(width: 16, height: 21)
                        .offset(x: 15)
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(mutedBlockColor)
                        .frame(width: 18, height: 24)
                        .offset(x: 2)
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(blockColor)
                        .frame(width: 20, height: 26)
                        .offset(x: -13)
                }
                VStack(spacing: 2.5) {
                    Capsule().fill(lineColor).frame(width: 52, height: 2.5)
                    Capsule().fill(lineColor).frame(width: 42, height: 2.5)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .background(softSurfaceColor, in: RoundedRectangle(cornerRadius: 6, style: .continuous))

        case .work(.curatedHero):
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(blockColor)
                        .frame(width: 16, height: 21)
                    VStack(alignment: .leading, spacing: 3) {
                        Capsule().fill(Color.white.opacity(0.86)).frame(width: 34, height: 3.5)
                        Capsule().fill(Color.white.opacity(0.55)).frame(width: 22, height: 2.5)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .background(mutedBlockColor.opacity(0.85))

                HStack(spacing: 4) {
                    ForEach(0..<4, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(blockColor.opacity(0.75))
                            .frame(width: 14, height: 15)
                    }
                }
                .padding(.vertical, 3)
                .frame(maxWidth: .infinity)
                .background(softSurfaceColor)
            }
            .frame(width: 88)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

        case .work(.posterCollage):
            VStack(spacing: 3) {
                HStack(spacing: 3) {
                    ForEach(0..<5, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(mutedBlockColor)
                            .frame(width: 13, height: 15)
                    }
                }
                .offset(x: -4)
                HStack(spacing: 3) {
                    ForEach(0..<5, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(blockColor)
                            .frame(width: 13, height: 15)
                    }
                }
                .offset(x: 4)
                Capsule().fill(lineColor).frame(width: 38, height: 3.5)
            }
            .frame(width: 88)
            .clipped()

        case .tile(.cascadeWide):
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 3) {
                    Capsule().fill(lineColor).frame(width: 28, height: 4.5)
                    Capsule().fill(lineColor.opacity(0.6)).frame(width: 20, height: 3)
                }
                Spacer(minLength: 0)
                HStack(spacing: 3) {
                    VStack(spacing: 3) {
                        RoundedRectangle(cornerRadius: 2, style: .continuous).fill(blockColor).frame(width: 14, height: 18)
                        RoundedRectangle(cornerRadius: 2, style: .continuous).fill(mutedBlockColor).frame(width: 14, height: 18)
                    }
                    VStack(spacing: 3) {
                        RoundedRectangle(cornerRadius: 2, style: .continuous).fill(mutedBlockColor).frame(width: 14, height: 18)
                        RoundedRectangle(cornerRadius: 2, style: .continuous).fill(blockColor).frame(width: 14, height: 18)
                    }
                }
                .rotationEffect(.degrees(-14))
            }
            .padding(.horizontal, 8)
            .frame(width: 96, height: 42)
            .background(softSurfaceColor, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

        case .tile(.stackedTile):
            HStack(spacing: 8) {
                ForEach(0..<2, id: \.self) { _ in
                    VStack(spacing: 3) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                .fill(mutedBlockColor.opacity(0.6))
                                .frame(width: 18, height: 24)
                                .offset(x: 5)
                            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                .fill(mutedBlockColor)
                                .frame(width: 19, height: 26)
                                .offset(x: 2.5)
                            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                .fill(blockColor)
                                .frame(width: 20, height: 27)
                        }
                        Capsule().fill(lineColor).frame(width: 22, height: 3)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(softSurfaceColor, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
            }

        case .tile(.coverTile):
            HStack(spacing: 6) {
                ForEach(0..<3, id: \.self) { idx in
                    ZStack(alignment: .bottomLeading) {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(idx == 0 ? blockColor : mutedBlockColor)
                            .frame(width: 28, height: 38)
                        Capsule()
                            .fill(Color.white.opacity(0.86))
                            .frame(width: 16, height: 3)
                            .padding(4)
                    }
                }
            }

        case .tile(.eraStrip):
            VStack(spacing: 5) {
                HStack(spacing: 4) {
                    Capsule().fill(blockColor).frame(width: 24, height: 8)
                    Capsule().fill(lineColor).frame(width: 20, height: 7)
                    Capsule().fill(lineColor).frame(width: 20, height: 7)
                }
                HStack(spacing: 5) {
                    ForEach(0..<4, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                            .fill(mutedBlockColor)
                            .frame(width: 18, height: 24)
                    }
                }
            }

        case .tile(.logoPlate):
            HStack(spacing: 6) {
                ForEach(0..<3, id: \.self) { _ in
                    VStack(spacing: 3) {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(mutedBlockColor.opacity(0.55))
                            .frame(width: 30, height: 22)
                            .overlay {
                                Circle().fill(blockColor).frame(width: 10, height: 10)
                            }
                        Capsule().fill(lineColor).frame(width: 20, height: 3)
                    }
                }
            }
        }
    }
}

// MARK: - 恒定垂直几何头图字幕槽位（消除切卡上下跳动并完整支持无障碍大字号）

private enum ExploreCaptionSlotMetrics {
    static let metricStrutSample = "Ag国"
    static let blockGap: CGFloat = 8
    static let dotSlotHeight: CGFloat = 6
    static let dotHeight: CGFloat = 5
    static let dotInactiveWidth: CGFloat = 5
    static let dotActiveWidth: CGFloat = 18
    static let dotSpacing: CGFloat = 5
}

/// 探索页全幅影院头图底部恒定高度信息槽位：
/// 眉标胶囊、单行加粗标题与分页指示点各自以恒定参考字形标尺（`Ag国` + 对应语义字体）度量行高，
/// 在任意 Dynamic Type（含 `AX1–AX5` 无障碍字号）下自然放大不裁切，同时在同一字号档位下跨长短标题及骨架态保持逐像素等高。
public struct ExploreHeroCaptionView: View {
    public let rankIndex: Int
    public let totalCount: Int
    public let title: String
    public let year: Int?
    public let ratingScore: Double?
    public let isSkeleton: Bool
    public let onTapTitle: @MainActor () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        rankIndex: Int,
        totalCount: Int,
        title: String,
        year: Int?,
        ratingScore: Double?,
        isSkeleton: Bool = false,
        onTapTitle: @escaping @MainActor () -> Void = {}
    ) {
        self.rankIndex = rankIndex
        self.totalCount = totalCount
        self.title = title
        self.year = year
        self.ratingScore = ratingScore
        self.isSkeleton = isSkeleton
        self.onTapTitle = onTapTitle
    }

    public var body: some View {
        VStack(spacing: 0) {
            eyebrowSlot

            Color.clear
                .frame(height: ExploreCaptionSlotMetrics.blockGap)
                .accessibilityHidden(true)

            titleSlot

            Color.clear
                .frame(height: ExploreCaptionSlotMetrics.blockGap)
                .accessibilityHidden(true)

            dotsSlot
                .frame(height: ExploreCaptionSlotMetrics.dotSlotHeight)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, ChogumiSpacing.md)
    }

    private var eyebrowSlot: some View {
        Text(verbatim: ExploreCaptionSlotMetrics.metricStrutSample)
            .font(ChogumiTypography.numericBadge)
            .lineLimit(1)
            .padding(.vertical, ChogumiSpacing.xxs)
            .hidden()
            .accessibilityHidden(true)
            .frame(maxWidth: .infinity)
            .overlay {
                if isSkeleton {
                    Capsule()
                        .fill(ChogumiColors.skeletonFill)
                        .frame(width: 112)
                        .padding(.vertical, 2)
                        .accessibilityHidden(true)
                } else {
                    HStack(spacing: ChogumiSpacing.xs) {
                        Text(verbatim: "近期热门 #\(String(rankIndex + 1))")
                            .font(ChogumiTypography.numericBadge)
                            .foregroundStyle(ChogumiColors.accent)

                        if let year {
                            Text(verbatim: String(year))
                                .font(ChogumiTypography.numericBadge)
                                .foregroundStyle(ChogumiColors.inkSecondary)
                        }

                        if let ratingScore, ratingScore > 0 {
                            HStack(spacing: 2) {
                                Image(systemName: "star.fill")
                                    .font(ChogumiTypography.numericBadge)
                                    .foregroundStyle(ChogumiColors.ratingStar)
                                    .accessibilityHidden(true)
                                Text(verbatim: String(format: "%.1f", ratingScore))
                                    .font(ChogumiTypography.numericBadge)
                                    .foregroundStyle(ChogumiColors.inkPrimary)
                            }
                        }
                    }
                    .lineLimit(1)
                    .padding(.horizontal, ChogumiSpacing.sm)
                    .frame(maxHeight: .infinity)
                    .background {
                        Capsule()
                            .fill(.ultraThinMaterial)
                            .overlay {
                                Capsule()
                                    .strokeBorder(
                                        ChogumiColors.strokeSubtle,
                                        lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                                    )
                            }
                    }
                }
            }
    }

    @ViewBuilder
    private var titleSlot: some View {
        if isSkeleton {
            titleLineStrut
                .overlay {
                    Capsule()
                        .fill(ChogumiColors.skeletonFill)
                        .frame(width: 184)
                        .padding(.vertical, 4)
                }
                .accessibilityHidden(true)
        } else {
            Button(action: onTapTitle) {
                titleLineStrut
                    .overlay {
                        Text(verbatim: ExplorePresentation.singleLineTitle(title))
                            .font(ChogumiTypography.pageTitle)
                            .fontWeight(.bold)
                            .foregroundStyle(ChogumiColors.inkPrimary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .frame(maxWidth: .infinity)
                    }
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
    }

    private var titleLineStrut: some View {
        Text(verbatim: ExploreCaptionSlotMetrics.metricStrutSample)
            .font(ChogumiTypography.pageTitle)
            .fontWeight(.bold)
            .lineLimit(1)
            .padding(.vertical, 1)
            .hidden()
            .accessibilityHidden(true)
            .frame(maxWidth: .infinity)
    }

    private var dotsSlot: some View {
        ZStack {
            if !isSkeleton && totalCount > 1 {
                HStack(spacing: ExploreCaptionSlotMetrics.dotSpacing) {
                    ForEach(0..<totalCount, id: \.self) { index in
                        let selected = index == rankIndex
                        Capsule()
                            .fill(selected ? ChogumiColors.accent : ChogumiColors.inkTertiary.opacity(0.45))
                            .frame(
                                width: selected
                                    ? ExploreCaptionSlotMetrics.dotActiveWidth
                                    : ExploreCaptionSlotMetrics.dotInactiveWidth,
                                height: ExploreCaptionSlotMetrics.dotHeight
                            )
                    }
                }
                .animation(
                    ChogumiMotion.resolved(ChogumiMotion.indicator, reducedMotion: reduceMotion),
                    value: rankIndex
                )
            }
        }
        .frame(maxWidth: .infinity)
    }
}
