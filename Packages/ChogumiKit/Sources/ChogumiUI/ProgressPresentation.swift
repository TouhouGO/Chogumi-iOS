import ChogumiModel
import Foundation
import SwiftUI

// MARK: - 进度页统一几何与排版度量（遵循 4pt 网格与共享令牌）

/// 「进度」列表与三列海报网格共用的几何尺度常量，杜绝视图内散落魔法数字。
public enum ProgressLayoutMetrics {
    public static let posterAspectRatio: CGFloat = 0.71
    public static let listCardCornerRadius: CGFloat = ChogumiRadius.lg
    public static let listCardPadding: CGFloat = ChogumiSpacing.sm
    public static let listPosterSize: CGSize = ChogumiControlMetrics.progressListPosterSize
    public static let listPosterCornerRadius: CGFloat = ChogumiRadius.concentric(
        outer: ChogumiRadius.lg,
        padding: ChogumiSpacing.xs
    )
    public static let listActionSlotSize: CGSize = ChogumiControlMetrics.progressListPillSize
    public static let listCardSpacing: CGFloat = ChogumiSpacing.sm
    public static let listColumnSpacing: CGFloat = ChogumiSpacing.sm
    public static let listRowSpacing: CGFloat = ChogumiSpacing.xs

    public static let gridColumnCount: Int = 3
    public static let gridHorizontalSpacing: CGFloat = ChogumiSpacing.sm
    public static let gridVerticalSpacing: CGFloat = ChogumiSpacing.lg
    public static let gridPosterCornerRadius: CGFloat = ChogumiRadius.md
    public static let gridCellItemSpacing: CGFloat = ChogumiSpacing.xxs
    public static let gridSlimBarHeight: CGFloat = ChogumiSpacing.xxs
    public static let gridActionSlotSize: CGSize = ChogumiControlMetrics.gridPlusOnePillSize

    public static let screenHorizontalPadding: CGFloat = ChogumiSpacing.md
    public static let screenTopPadding: CGFloat = ChogumiSpacing.sm
    public static let screenBottomPadding: CGFloat = ChogumiSpacing.xxl
    public static let gaugeSkeletonHeight: CGFloat = ChogumiSpacing.xs
    public static let bookGaugeBarHeight: CGFloat = ChogumiSpacing.xxs
    public static let unknownTotalPartialFillRatio: Double = 0.35

    public static let skeletonItemCountList: Int = 5
    public static let skeletonItemCountGrid: Int = 9
    public static let skeletonMetaHeight: CGFloat = ChogumiSpacing.sm
    public static let skeletonTitleHeight: CGFloat = ChogumiSpacing.md
    public static let skeletonProgressLabelWidth: CGFloat = 84
    public static let skeletonGridMetaWidth: CGFloat = 48
    public static let skeletonGridTitleHeight: CGFloat = ChogumiSpacing.sm
}

// MARK: - 视图模式与分类范围

/// 进度页展示形态：编辑态卡片列表与三列海报网格。
public enum ProgressViewMode: String, Codable, Sendable, Equatable, Hashable, CaseIterable, Identifiable {
    case list
    case grid

    public static let storageKey = "chogumi.progress.viewMode"

    public var id: Self { self }

    public var title: String {
        switch self {
        case .list:
            "列表"
        case .grid:
            "三列网格"
        }
    }

    public var symbolName: String {
        switch self {
        case .list:
            "list.bullet"
        case .grid:
            "square.grid.2x2"
        }
    }

    public var wireframeStyle: EmptyWireframeView.WireframeStyle {
        switch self {
        case .list:
            .list
        case .grid:
            .grid
        }
    }
}

/// 顶栏左侧类型筛选菜单使用的非可选范围枚举（与 `SubjectType?` 一一双向映射）。
public enum ProgressSubjectScope: Sendable, Equatable, Hashable, Identifiable {
    case all
    case specific(SubjectType)

    /// 顶栏菜单固定展示顺序：全部 / 动画 / 书籍 / 音乐 / 游戏 / 三次元。
    public static let menuOrder: [ProgressSubjectScope] = [
        .all,
        .specific(.anime),
        .specific(.book),
        .specific(.music),
        .specific(.game),
        .specific(.real),
    ]

    /// 选择「全部」时并发拉取与按序合并错误采用的五个具体条目类型。
    public static let concreteLoadDomains: [SubjectType] = [
        .anime,
        .book,
        .music,
        .game,
        .real,
    ]

    public init(subjectType: SubjectType?) {
        if let concrete = subjectType?.concreteOrNil, Self.concreteLoadDomains.contains(concrete) {
            self = .specific(concrete)
        } else {
            self = .all
        }
    }

    public var id: String {
        switch self {
        case .all:
            "ALL"
        case .specific(let type):
            type.presetKeyName
        }
    }

    public var subjectType: SubjectType? {
        switch self {
        case .all:
            nil
        case .specific(let type):
            type
        }
    }

    public var title: String {
        subjectType.displayNameOrAll
    }

    public var symbolName: String {
        subjectType.symbolNameOrAll
    }
}

// MARK: - 排序档位与方向文案（1:1 对齐领域排序规格）

public extension ProgressSort {
    /// 按当前选中的条目类型派生排序档位名称。
    func displayLabel(for subjectType: SubjectType?) -> String {
        switch self {
        case .recent:
            return "最近操作"
        case .latestAired:
            return "最近更新"
        case .date:
            guard let concrete = subjectType?.concreteOrNil else {
                return "日期"
            }
            return EpisodeTracking.tracksEpisodes(concrete) ? "放送日期" : "发售日期"
        case .title:
            return "名称"
        case .publicRating:
            return "公共评分"
        case .myRating:
            return "个人评分"
        }
    }

    /// 该排序档位的正反两种方向文案（`defaultOrder` 对应 `reversed == false`，`reversedOrder` 对应 `reversed == true`）。
    var directionLabels: (defaultOrder: String, reversedOrder: String) {
        switch self {
        case .recent, .latestAired, .date:
            ("新到旧", "旧到新")
        case .publicRating, .myRating:
            ("高到低", "低到高")
        case .title:
            ("A 到 Z", "Z 到 A")
        }
    }
}

// MARK: - 书籍双轨（话 / 卷）进度模型与组件

/// 书籍单条单位轨（话或卷）的确定性数值投影。
public struct ProgressBookTrack: Sendable, Equatable, Hashable, Identifiable {
    public let unit: BookUnit
    public let current: Int
    public let total: Int
    public let fillFraction: Double
    public let labelText: String

    public var id: BookUnit { unit }

    public init(unit: BookUnit, current: Int, total: Int) {
        let safeCurrent = max(0, current)
        let safeTotal = max(0, total)
        self.unit = unit
        self.current = safeCurrent
        self.total = safeTotal
        if safeTotal > 0 {
            self.fillFraction = min(max(Double(safeCurrent) / Double(safeTotal), 0), 1)
        } else {
            self.fillFraction = safeCurrent > 0 ? ProgressLayoutMetrics.unknownTotalPartialFillRatio : 0
        }
        let countString = ChogumiTextFormatting.episodeCountText(current: safeCurrent, total: safeTotal)
        self.labelText = "\(unit.displayLabel) \(countString)"
    }
}

/// 书籍话数与卷数双进度标尺投影。
public struct ProgressBookGaugeModel: Sendable, Equatable, Hashable {
    public let tracks: [ProgressBookTrack]
    public let accessibilitySummary: String

    public init(epStatus: Int, volStatus: Int, totalEps: Int, totalVols: Int) {
        let safeEp = max(0, epStatus)
        let safeVol = max(0, volStatus)
        let safeTotalEps = max(0, totalEps)
        let safeTotalVols = max(0, totalVols)

        let hasChapters = safeEp > 0 || safeTotalEps > 0
        let hasVolumes = safeVol > 0 || safeTotalVols > 0

        var built: [ProgressBookTrack] = []
        if hasChapters {
            built.append(ProgressBookTrack(unit: .ep, current: safeEp, total: safeTotalEps))
        }
        if hasVolumes {
            built.append(ProgressBookTrack(unit: .vol, current: safeVol, total: safeTotalVols))
        }
        if built.isEmpty {
            built.append(ProgressBookTrack(unit: .ep, current: 0, total: 0))
        }
        self.tracks = built

        let parts = built.map { track in
            let countText = ChogumiTextFormatting.episodeCountText(current: track.current, total: track.total)
            return "已读 \(countText) \(track.unit.displayLabel)"
        }
        self.accessibilitySummary = parts.joined(separator: "，")
    }
}

/// 书籍双轨（话 / 卷）自适应进度尺：与 `EpisodeProgressGauge` 配对覆盖全部可记进度条目类型。
public struct BookDualProgressGauge: View {
    public let model: ProgressBookGaugeModel

    public init(model: ProgressBookGaugeModel) {
        self.model = model
    }

    public var body: some View {
        HStack(spacing: ChogumiSpacing.sm) {
            ForEach(model.tracks) { track in
                BookProgressTrackView(track: track)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "阅读进度"))
        .accessibilityValue(Text(verbatim: model.accessibilitySummary))
    }
}

private struct BookProgressTrackView: View {
    let track: ProgressBookTrack

    var body: some View {
        HStack(spacing: ChogumiSpacing.xs) {
            Canvas { context, size in
                let radius = size.height * 0.5
                let trackRect = CGRect(origin: .zero, size: size)
                let trackPath = Path(roundedRect: trackRect, cornerRadius: radius, style: .continuous)
                context.fill(trackPath, with: .color(ChogumiColors.surfaceRaised))

                let fillWidth = max(0, min(size.width, size.width * track.fillFraction))
                if fillWidth > 0 {
                    let fillRect = CGRect(x: 0, y: 0, width: fillWidth, height: size.height)
                    let fillPath = Path(roundedRect: fillRect, cornerRadius: radius, style: .continuous)
                    context.fill(fillPath, with: .color(ChogumiColors.accent))
                }
            }
            .frame(height: ProgressLayoutMetrics.bookGaugeBarHeight)
            .clipShape(.capsule)
            .accessibilityHidden(true)

            Text(verbatim: track.labelText)
                .font(ChogumiTypography.numericBadge)
                .foregroundStyle(ChogumiColors.inkSecondary)
                .lineLimit(1)
                .fixedSize()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - 列表卡片与三列网格状态投影模型

/// 列表卡片中部进度尺形态。
public enum ProgressGaugePresentation: Sendable, Equatable, Hashable {
    case none
    case loading
    case episodes(watched: Int, aired: Int, total: Int)
    case book(ProgressBookGaugeModel)
}

/// 列表卡片右下角恒定 `90×28pt` 槽位内容。
public enum ProgressListTrailingSlot: Sendable, Equatable, Hashable {
    case actionPill(EpButtonState)
    case wishStartButton(title: String)
    case statusBadge(title: String)
}

/// `EditorialProgressCardView` 的纯值投影模型（列表卡片仅保留标题、个人评分、进度尺、底栏计数、右侧动作槽与可选 1 行静默短评摘录，不展示类型/年份/已播未看眉栏）。
public struct ProgressCardPresentation: Sendable, Equatable, Hashable {
    public let subjectId: Int
    public let resolvedSubjectType: SubjectType
    public let title: String
    public let ratingBadgeText: String?
    public let gauge: ProgressGaugePresentation
    public let progressLabel: String?
    public let secondaryTagsPreview: [String]
    public let trailingSlot: ProgressListTrailingSlot
    public let pending: EpPendingVisual?
    public let commentExcerpt: String?

    public init(
        subjectId: Int,
        resolvedSubjectType: SubjectType,
        title: String,
        ratingBadgeText: String?,
        gauge: ProgressGaugePresentation,
        progressLabel: String?,
        secondaryTagsPreview: [String],
        trailingSlot: ProgressListTrailingSlot,
        pending: EpPendingVisual?,
        commentExcerpt: String? = nil
    ) {
        self.subjectId = subjectId
        self.resolvedSubjectType = resolvedSubjectType
        self.title = title
        self.ratingBadgeText = ratingBadgeText
        self.gauge = gauge
        self.progressLabel = progressLabel
        self.secondaryTagsPreview = secondaryTagsPreview
        self.trailingSlot = trailingSlot
        self.pending = pending
        self.commentExcerpt = commentExcerpt
    }

    public func withListCommentsVisible(_ isVisible: Bool) -> ProgressCardPresentation {
        guard !isVisible, commentExcerpt != nil else { return self }
        return ProgressCardPresentation(
            subjectId: subjectId,
            resolvedSubjectType: resolvedSubjectType,
            title: title,
            ratingBadgeText: ratingBadgeText,
            gauge: gauge,
            progressLabel: progressLabel,
            secondaryTagsPreview: secondaryTagsPreview,
            trailingSlot: trailingSlot,
            pending: pending,
            commentExcerpt: nil
        )
    }
}

/// 三列海报网格封面下方细进度条模型（非「看过」且具备进度单位时展示）。
public struct ProgressSlimBarModel: Sendable, Equatable, Hashable {
    public let watchedFraction: Double
    public let airedFraction: Double
    public let isLoading: Bool

    public init(watchedFraction: Double, airedFraction: Double, isLoading: Bool = false) {
        let clampedWatched = min(max(watchedFraction, 0), 1)
        let clampedAired = min(max(airedFraction, clampedWatched), 1)
        self.watchedFraction = clampedWatched
        self.airedFraction = clampedAired
        self.isLoading = isLoading
    }
}

/// 三列海报网格底栏左侧元信息文本样式。
public struct ProgressGridBottomText: Sendable, Equatable, Hashable {
    public enum Tone: Sendable, Equatable, Hashable {
        case secondaryNumeric
        case warningRating
    }

    public let text: String
    public let tone: Tone

    public init(text: String, tone: Tone) {
        self.text = text
        self.tone = tone
    }
}

/// `ProgressPosterGridView` 单个网格项的纯值投影模型。
public struct ProgressGridCellPresentation: Sendable, Equatable, Hashable {
    public let subjectId: Int
    public let resolvedSubjectType: SubjectType
    public let title: String
    public let slimBar: ProgressSlimBarModel?
    public let bottomLeading: ProgressGridBottomText?
    public let isCountLoading: Bool
    public let showsCompactActionPill: Bool
    public let epButtonState: EpButtonState
    public let pending: EpPendingVisual?

    public init(
        subjectId: Int,
        resolvedSubjectType: SubjectType,
        title: String,
        slimBar: ProgressSlimBarModel?,
        bottomLeading: ProgressGridBottomText?,
        isCountLoading: Bool,
        showsCompactActionPill: Bool,
        epButtonState: EpButtonState,
        pending: EpPendingVisual?
    ) {
        self.subjectId = subjectId
        self.resolvedSubjectType = resolvedSubjectType
        self.title = title
        self.slimBar = slimBar
        self.bottomLeading = bottomLeading
        self.isCountLoading = isCountLoading
        self.showsCompactActionPill = showsCompactActionPill
        self.epButtonState = epButtonState
        self.pending = pending
    }
}

/// 当前选中分区经过标签筛选、领域排序与稳定锚定后的计算快照。
public struct ProgressPartitionProjection: Sendable, Equatable {
    /// 仅按类型与收藏状态过滤的本分区原始集合（用于触发章节预取与同步阶段判断）。
    public let matchingItems: [UserCollectionBo]
    /// 菜单展示顺序的标签列表（已选置顶，其余维持部数顺序）。
    public let menuTagOptions: [ProgressFilterOption<String>]
    /// 最终展示的有序收藏列表（绝不按年份分组）。
    public let displayedItems: [UserCollectionBo]

    public init(
        matchingItems: [UserCollectionBo],
        menuTagOptions: [ProgressFilterOption<String>],
        displayedItems: [UserCollectionBo]
    ) {
        self.matchingItems = matchingItems
        self.menuTagOptions = menuTagOptions
        self.displayedItems = displayedItems
    }
}

// MARK: - 纯推导入口（唯一真源，零副作用）

public enum ProgressPresentation {
    /// 解析作品年份纯文本（支持 `YYYY-MM-DD`、`YYYY 年 M 月`、`YYYY/MM` 及四位纯年份，不含千分位逗号）。
    public static func subjectYearText(from rawDate: String?) -> String? {
        guard let rawDate else { return nil }
        if let ym = parseSubjectYearMonth(rawDate) {
            return String(ym.year)
        }
        let trimmed = rawDate.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count == 4, let year = Int(trimmed), (1900...2999).contains(year) {
            return String(year)
        }
        return nil
    }

    /// 解析条目展示标题，缺失时回退 `"作品 #<id>"`。
    public static func displayTitle(for item: UserCollectionBo) -> String {
        if let rawTitle = item.subject?.displayName {
            let trimmed = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }
        return "作品 #\(String(item.subjectId))"
    }

    /// 解析单条收藏对应的具体 `SubjectType`。
    public static func resolvedSubjectType(for item: UserCollectionBo) -> SubjectType {
        item.subjectType.concreteOrNil
            ?? item.subject?.type.concreteOrNil
            ?? .unknown
    }

    /// 「想看 / 想读 / 想听 / 想玩」卡片的开始动作按钮文案。
    public static func wishStartActionLabel(for subjectType: SubjectType?) -> String {
        "开始\(CollectionType.doing.displayLabel(for: subjectType))"
    }

    /// 判断本地缓存的章节与逐集状态是否可直接复用而跳过远程 `refreshEpisodeHistory`（进度页、今日页、个人收藏搜索共用）。
    public static func canReuseCachedEpisodeHistory(
        forceRefresh: Bool,
        isLedgerCurrent: Bool,
        cachedEpisodes: [EpisodeBo]?,
        expectedMainEpisodes: Int,
        isChapterCacheStale: Bool
    ) -> Bool {
        guard !forceRefresh,
              isLedgerCurrent,
              let cachedEpisodes,
              !cachedEpisodes.isEmpty,
              !isChapterCacheStale else {
            return false
        }
        if expectedMainEpisodes > 0,
           EpisodeTracking.mainEpisodes(cachedEpisodes).count < expectedMainEpisodes {
            return false
        }
        return true
    }

    /// 原位更新稳定排序：当存在上一次锚定顺序 `previousIds` 时保留仍在列表中的条目相对次序，新增条目按 `sortedItems` 顺序追加在末尾。
    public static func stableOrder(
        previousIds: [Int]?,
        sortedItems: [UserCollectionBo]
    ) -> [UserCollectionBo] {
        guard let previousIds, !previousIds.isEmpty else {
            return sortedItems
        }
        var byId: [Int: UserCollectionBo] = [:]
        byId.reserveCapacity(sortedItems.count)
        for item in sortedItems {
            byId[item.subjectId] = item
        }
        var result: [UserCollectionBo] = []
        result.reserveCapacity(sortedItems.count)
        var placed = Set<Int>()
        for id in previousIds {
            if let existing = byId[id], placed.insert(id).inserted {
                result.append(existing)
            }
        }
        for item in sortedItems where placed.insert(item.subjectId).inserted {
            result.append(item)
        }
        return result
    }

    /// 计算当前选中（类型范围 × 收藏状态）分区的标签统计、关键词过滤与稳定排序结果。
    public static func projectPartition(
        collections: [UserCollectionBo],
        selectedSubjectType: SubjectType?,
        selectedCollectionType: CollectionType,
        selectedTags: Set<String>,
        searchQuery: String = "",
        order: ProgressOrder,
        publicRatings: Bool,
        today: BangumiSite.CalendarDay,
        latestWatchedAt: [Int: Int64],
        episodesBySubject: [Int: [EpisodeBo]],
        anchoredIds: [Int]?
    ) -> ProgressPartitionProjection {
        let concreteFilter = selectedSubjectType?.concreteOrNil
        let matching = collections.filter { item in
            let matchesSubject = concreteFilter == nil || resolvedSubjectType(for: item) == concreteFilter
            return matchesSubject && item.type == selectedCollectionType
        }
        let tagOptions = availableProgressTags(
            collections: matching,
            latestWatchedAt: latestWatchedAt
        )
        let existingKeys = Set(tagOptions.map(\.key))
        let missingSelectedOptions = selectedTags
            .subtracting(existingKeys)
            .sorted { compareTitles($0, $1) == .orderedAscending }
            .map { ProgressFilterOption(key: $0, count: 0, recent: []) }
        let menuTags = missingSelectedOptions + progressPanelTags(options: tagOptions, pinned: selectedTags)
        let tagFiltered = matching.filter { item in
            matchesTagFilter(tags: item.tags, selected: selectedTags)
        }
        let trimmedQuery = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let queryFiltered: [UserCollectionBo]
        if trimmedQuery.isEmpty {
            queryFiltered = tagFiltered
        } else {
            let filter = CollectionSearchFilter(query: trimmedQuery)
            queryFiltered = tagFiltered.filter { CollectionSearchMatcher.matches($0, filter: filter) }
        }
        let effectiveOrder = order.on(type: concreteFilter, publicRatings: publicRatings)
        let sorted = sortProgress(
            items: queryFiltered,
            order: effectiveOrder,
            today: today,
            latestWatchedAt: latestWatchedAt,
            episodes: episodesBySubject
        )
        let ordered = stableOrder(previousIds: anchoredIds, sortedItems: sorted)
        return ProgressPartitionProjection(
            matchingItems: matching,
            menuTagOptions: menuTags,
            displayedItems: ordered
        )
    }

    /// 唯一推导单条收藏的 `EpButtonState`（严格通过 `EpisodeTracking` 与 `episodeDataState`）。
    public static func deriveEpButtonState(
        for item: UserCollectionBo,
        episodes: [EpisodeBo]?,
        watchStates: [Int: EpisodeStatus]?,
        loadFailed: Bool,
        today: BangumiSite.CalendarDay
    ) -> EpButtonState {
        let subjectType = resolvedSubjectType(for: item)
        guard EpisodeTracking.reservesEpSlot(subjectType: subjectType, collectionType: item.type) else {
            return .empty
        }
        switch episodeDataState(
            subjectType: subjectType,
            episodes: episodes,
            watchStates: watchStates,
            loadFailed: loadFailed
        ) {
        case .loading:
            return .loading
        case .failed:
            return .empty
        case .ready:
            return EpisodeTracking.epButtonState(
                subjectType: subjectType,
                episodes: episodes ?? [],
                watchStates: watchStates ?? [:],
                today: today,
                epStatus: item.epStatus,
                volStatus: item.volStatus,
                totalEps: item.subject?.eps ?? 0,
                totalVols: item.subject?.volumes ?? 0
            )
        }
    }

    /// 唯一推导单条收藏的 `ProgressCount`。
    public static func deriveProgressCount(
        for item: UserCollectionBo,
        episodes: [EpisodeBo]?,
        watchStates: [Int: EpisodeStatus]?,
        loadFailed: Bool
    ) -> ProgressCount {
        let subjectType = resolvedSubjectType(for: item)
        return EpisodeTracking.progressCount(
            subjectType: subjectType,
            episodes: episodes,
            watchStates: watchStates,
            epStatus: item.epStatus,
            volStatus: item.volStatus,
            totalEps: item.subject?.eps ?? 0,
            totalVols: item.subject?.volumes ?? 0,
            collectionType: item.type,
            loadFailed: loadFailed
        )
    }

    /// 规范化进度列表卡片底部的 1 行静默短评摘录（受共享 `showListComments` 偏好门控，合并换行并剔除首尾空白，空串返回 `nil`）。
    public static func listCommentExcerpt(
        for rawComment: String,
        showListComments: Bool
    ) -> String? {
        guard showListComments else { return nil }
        let normalized = rawComment
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return normalized.isEmpty ? nil : normalized
    }

    /// 推导列表模式卡片 `EditorialProgressCardView` 的全部展示字段（不展示类型/年份/已播未看眉栏，仅保留标题、个人评分、进度尺、底栏操作与可选 1 行静默短评摘录）。
    public static func cardPresentation(
        for item: UserCollectionBo,
        episodes: [EpisodeBo]?,
        watchStates: [Int: EpisodeStatus]?,
        loadFailed: Bool,
        pending: EpPendingVisual?,
        today: BangumiSite.CalendarDay,
        showListComments: Bool = true
    ) -> ProgressCardPresentation {
        let subjectType = resolvedSubjectType(for: item)
        let title = displayTitle(for: item)
        let ratingBadge: String? = item.rate > 0 ? "★ \(String(item.rate))" : nil

        let progressCount = deriveProgressCount(
            for: item,
            episodes: episodes,
            watchStates: watchStates,
            loadFailed: loadFailed
        )
        let progressText = collectionProgressLabel(progressCount)

        let gauge = deriveGaugePresentation(
            for: item,
            subjectType: subjectType,
            episodes: episodes,
            watchStates: watchStates,
            loadFailed: loadFailed,
            today: today
        )

        let trailingSlot: ProgressListTrailingSlot
        if item.type == .doing && EpisodeTracking.hasProgress(subjectType) {
            let buttonState = deriveEpButtonState(
                for: item,
                episodes: episodes,
                watchStates: watchStates,
                loadFailed: loadFailed,
                today: today
            )
            trailingSlot = .actionPill(buttonState)
        } else if item.type == .wish {
            trailingSlot = .wishStartButton(title: wishStartActionLabel(for: subjectType))
        } else {
            trailingSlot = .statusBadge(title: item.type.displayLabel(for: subjectType))
        }

        let cleanTags = Array(
            item.tags
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .prefix(2)
        )

        let commentExcerpt = listCommentExcerpt(
            for: item.comment,
            showListComments: showListComments
        )

        return ProgressCardPresentation(
            subjectId: item.subjectId,
            resolvedSubjectType: subjectType,
            title: title,
            ratingBadgeText: ratingBadge,
            gauge: gauge,
            progressLabel: progressText,
            secondaryTagsPreview: cleanTags,
            trailingSlot: trailingSlot,
            pending: pending,
            commentExcerpt: commentExcerpt
        )
    }

    /// 推导三列海报网格单元 `ProgressPosterGridView` 的全部展示字段。
    public static func gridCellPresentation(
        for item: UserCollectionBo,
        selectedCollectionType: CollectionType,
        episodes: [EpisodeBo]?,
        watchStates: [Int: EpisodeStatus]?,
        loadFailed: Bool,
        pending: EpPendingVisual?,
        today: BangumiSite.CalendarDay
    ) -> ProgressGridCellPresentation {
        let subjectType = resolvedSubjectType(for: item)
        let title = displayTitle(for: item)
        let hasProgress = EpisodeTracking.hasProgress(subjectType)
        let yearText = subjectYearText(from: item.subject?.date)

        let progressCount = deriveProgressCount(
            for: item,
            episodes: episodes,
            watchStates: watchStates,
            loadFailed: loadFailed
        )

        let slimBar: ProgressSlimBarModel?
        if selectedCollectionType != .done && hasProgress {
            slimBar = deriveSlimBar(
                for: item,
                subjectType: subjectType,
                progressCount: progressCount,
                episodes: episodes,
                watchStates: watchStates,
                loadFailed: loadFailed,
                today: today
            )
        } else {
            slimBar = nil
        }

        let isDoingWithProgress = selectedCollectionType == .doing && hasProgress
        let epState: EpButtonState = isDoingWithProgress
            ? deriveEpButtonState(
                for: item,
                episodes: episodes,
                watchStates: watchStates,
                loadFailed: loadFailed,
                today: today
            )
            : .empty
        let showsCompactPill = isDoingWithProgress && !ProgressActionPill.presentation(
            for: epState,
            pending: pending,
            subjectType: subjectType,
            variant: .gridCompact
        ).isHidden

        let bottomLeading: ProgressGridBottomText?
        let isCountLoading: Bool

        if selectedCollectionType == .done {
            isCountLoading = false
            if item.rate > 0 {
                bottomLeading = ProgressGridBottomText(
                    text: "★ \(String(item.rate))",
                    tone: .warningRating
                )
            } else if let yearText {
                bottomLeading = ProgressGridBottomText(
                    text: yearText,
                    tone: .secondaryNumeric
                )
            } else {
                bottomLeading = nil
            }
        } else if isDoingWithProgress {
            switch progressCount {
            case .loading:
                isCountLoading = true
                bottomLeading = nil
            case .known(_, let current, let total):
                isCountLoading = false
                bottomLeading = ProgressGridBottomText(
                    text: ChogumiTextFormatting.episodeCountText(current: current, total: total),
                    tone: .secondaryNumeric
                )
            case .none:
                isCountLoading = false
                bottomLeading = nil
            }
        } else {
            isCountLoading = false
            if case .known(_, let current, let total) = progressCount, current > 0 {
                bottomLeading = ProgressGridBottomText(
                    text: ChogumiTextFormatting.episodeCountText(current: current, total: total),
                    tone: .secondaryNumeric
                )
            } else if item.rate > 0 {
                bottomLeading = ProgressGridBottomText(
                    text: "★ \(String(item.rate))",
                    tone: .warningRating
                )
            } else if let yearText {
                bottomLeading = ProgressGridBottomText(
                    text: yearText,
                    tone: .secondaryNumeric
                )
            } else {
                bottomLeading = nil
            }
        }

        return ProgressGridCellPresentation(
            subjectId: item.subjectId,
            resolvedSubjectType: subjectType,
            title: title,
            slimBar: slimBar,
            bottomLeading: bottomLeading,
            isCountLoading: isCountLoading,
            showsCompactActionPill: showsCompactPill,
            epButtonState: epState,
            pending: pending
        )
    }

    /// 推导空态文案与主操作（优先响应页内搜索词，其次响应已选标签筛选，否则打开全站搜索）。
    public static func emptyStateCopy(
        subjectType: SubjectType?,
        collectionType: CollectionType,
        viewMode: ProgressViewMode,
        activeTags: Set<String>,
        searchQuery: String = ""
    ) -> PageStateCopy {
        let trimmedQuery = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedQuery.isEmpty {
            return PageStateCopy(
                title: "未找到匹配的收藏",
                message: "当前状态下没有匹配「\(trimmedQuery)」的作品，可左右滑动切换状态或清空搜索词。",
                wireframeStyle: viewMode.wireframeStyle,
                primaryActionTitle: "清空搜索词"
            )
        }
        if !activeTags.isEmpty {
            let sortedTags = activeTags.sorted { compareTitles($0, $1) == .orderedAscending }
            return PageStateCopy(
                title: "没有匹配所选标签的条目",
                message: "当前分区下没有包含所选标签的收藏，清除标签筛选即可查看全部。",
                metadataParts: Array(sortedTags.prefix(3)),
                wireframeStyle: viewMode.wireframeStyle,
                primaryActionTitle: "清除标签筛选"
            )
        }
        let stateLabel = collectionType.displayLabel(for: subjectType)
        let noun = subjectType?.concreteOrNil?.displayName ?? "作品"
        return PageStateCopy(
            title: "暂无\(stateLabel)的\(noun)",
            message: "前往搜索感兴趣的\(noun)，记录你的进度与收藏。",
            wireframeStyle: viewMode.wireframeStyle,
            primaryActionTitle: "搜索作品"
        )
    }

    // MARK: - Private

    private static func deriveGaugePresentation(
        for item: UserCollectionBo,
        subjectType: SubjectType,
        episodes: [EpisodeBo]?,
        watchStates: [Int: EpisodeStatus]?,
        loadFailed: Bool,
        today: BangumiSite.CalendarDay
    ) -> ProgressGaugePresentation {
        guard EpisodeTracking.hasProgress(subjectType) else {
            return .none
        }
        if EpisodeTracking.tracksCounts(subjectType) {
            return .book(
                ProgressBookGaugeModel(
                    epStatus: item.epStatus,
                    volStatus: item.volStatus,
                    totalEps: item.subject?.eps ?? 0,
                    totalVols: item.subject?.volumes ?? 0
                )
            )
        }
        let state = episodeDataState(
            subjectType: subjectType,
            episodes: episodes,
            watchStates: watchStates,
            loadFailed: loadFailed
        )
        if EpisodeTracking.loadsEpisodeStates(subjectType: subjectType, collectionType: item.type),
           state == .loading {
            return .loading
        }
        if let episodes {
            let mains = EpisodeTracking.mainEpisodes(episodes)
            let total = mains.isEmpty ? max(0, item.subject?.eps ?? 0) : mains.count
            let aired = EpisodeTracking.gaugeAiredCount(
                episodes: episodes,
                subjectDate: item.subject?.date,
                today: today
            )
            let watched: Int
            if let watchStates {
                watched = mains.count { watchStates[$0.id] == .done }
            } else {
                watched = max(0, item.epStatus)
            }
            return .episodes(watched: watched, aired: max(watched, aired), total: total)
        }
        let fallbackWatched = max(0, item.epStatus)
        let fallbackTotal = max(0, item.subject?.eps ?? 0)
        return .episodes(watched: fallbackWatched, aired: fallbackWatched, total: fallbackTotal)
    }

    private static func deriveSlimBar(
        for item: UserCollectionBo,
        subjectType: SubjectType,
        progressCount: ProgressCount,
        episodes: [EpisodeBo]?,
        watchStates: [Int: EpisodeStatus]?,
        loadFailed: Bool,
        today: BangumiSite.CalendarDay
    ) -> ProgressSlimBarModel {
        if case .loading = progressCount {
            return ProgressSlimBarModel(watchedFraction: 0, airedFraction: 0, isLoading: true)
        }
        if EpisodeTracking.tracksCounts(subjectType) {
            guard case .known(_, let current, let total) = progressCount else {
                return ProgressSlimBarModel(watchedFraction: 0, airedFraction: 0)
            }
            let ratio: Double = if total > 0 {
                Double(max(0, current)) / Double(total)
            } else {
                current > 0 ? ProgressLayoutMetrics.unknownTotalPartialFillRatio : 0
            }
            return ProgressSlimBarModel(watchedFraction: ratio, airedFraction: ratio)
        }

        let gauge = deriveGaugePresentation(
            for: item,
            subjectType: subjectType,
            episodes: episodes,
            watchStates: watchStates,
            loadFailed: loadFailed,
            today: today
        )
        switch gauge {
        case .episodes(let watched, let aired, let total):
            if total > 0 {
                let watchedRatio = Double(max(0, watched)) / Double(total)
                let airedRatio = Double(max(watched, aired)) / Double(total)
                return ProgressSlimBarModel(watchedFraction: watchedRatio, airedFraction: airedRatio)
            }
            let partial = watched > 0 ? ProgressLayoutMetrics.unknownTotalPartialFillRatio : 0
            return ProgressSlimBarModel(watchedFraction: partial, airedFraction: partial)
        case .loading:
            return ProgressSlimBarModel(watchedFraction: 0, airedFraction: 0, isLoading: true)
        case .book, .none:
            return ProgressSlimBarModel(watchedFraction: 0, airedFraction: 0)
        }
    }
}

// MARK: - 共享收藏编辑草稿与基线门控状态机

/// 收藏编辑面板的纯值草稿与基线协调状态：
/// - 收藏记录基线（`collectionLoad`）与条目基础信息（`hasSubjectBaseline`）未就绪前禁止保存；
/// - 收藏字段修改（状态、评分、话卷计数、吐槽、隐私）与正片逐集步进修改独立维护脏标记，互不阻断基线回填。
public struct CollectionEditDraftState: Sendable, Equatable {
    public var collectionLoad: Load<UserCollectionBo?> = .pending
    public var committedCollectionOverride: UserCollectionBo?
    public var hasSubjectBaseline: Bool

    public private(set) var selectedType: CollectionType = .doing
    public private(set) var score: Int = 0
    public private(set) var episodeIndex: Int = 0
    public private(set) var initialEpisodeIndex: Int = 0
    public private(set) var bookEpStatus: Int = 0
    public private(set) var bookVolStatus: Int = 0
    public private(set) var comment: String = ""
    public private(set) var isPrivate: Bool = false

    public private(set) var hasEditedCollectionFields: Bool = false
    public private(set) var hasEditedEpisodeProgress: Bool = false
    public private(set) var hasLoadedEpisodeBaseline: Bool = false

    public init(hasSubjectBaseline: Bool = false, collectionLoad: Load<UserCollectionBo?> = .pending) {
        self.hasSubjectBaseline = hasSubjectBaseline
        self.collectionLoad = collectionLoad
    }

    public var existingCollection: UserCollectionBo? {
        committedCollectionOverride ?? collectionLoad.valueOrNil ?? nil
    }

    public var hasCollectionBaseline: Bool {
        if committedCollectionOverride != nil {
            return true
        }
        if case .ready = collectionLoad {
            return true
        }
        return false
    }

    public var hasBaseline: Bool {
        hasCollectionBaseline && hasSubjectBaseline
    }

    public func canSave(isBusy: Bool) -> Bool {
        hasBaseline && !isBusy
    }

    public mutating func setSelectedType(_ value: CollectionType) {
        guard selectedType != value else { return }
        selectedType = value
        hasEditedCollectionFields = true
    }

    public mutating func setScore(_ value: Int) {
        let clamped = min(max(value, 0), 10)
        guard score != clamped else { return }
        score = clamped
        hasEditedCollectionFields = true
    }

    public mutating func setEpisodeIndex(_ value: Int) {
        let clamped = max(0, value)
        guard episodeIndex != clamped else { return }
        episodeIndex = clamped
        hasEditedEpisodeProgress = true
    }

    public mutating func setBookEpStatus(_ value: Int) {
        let clamped = max(0, value)
        guard bookEpStatus != clamped else { return }
        bookEpStatus = clamped
        hasEditedCollectionFields = true
    }

    public mutating func setBookVolStatus(_ value: Int) {
        let clamped = max(0, value)
        guard bookVolStatus != clamped else { return }
        bookVolStatus = clamped
        hasEditedCollectionFields = true
    }

    public mutating func setComment(_ value: String) {
        guard comment != value else { return }
        comment = value
        hasEditedCollectionFields = true
    }

    public mutating func setIsPrivate(_ value: Bool) {
        guard isPrivate != value else { return }
        isPrivate = value
        hasEditedCollectionFields = true
    }

    public mutating func applyCollectionBaseline(_ collection: UserCollectionBo?) {
        guard !hasEditedCollectionFields else { return }
        if let collection {
            selectedType = CollectionType.choices.contains(collection.type) ? collection.type : .doing
            score = min(max(collection.rate, 0), 10)
            bookEpStatus = max(0, collection.epStatus)
            bookVolStatus = max(0, collection.volStatus)
            comment = collection.comment
            isPrivate = collection.isPrivate
        } else {
            selectedType = .doing
            score = 0
            bookEpStatus = 0
            bookVolStatus = 0
            comment = ""
            isPrivate = false
        }
    }

    public mutating func applyEpisodeBaseline(
        episodes: [EpisodeBo],
        watchStates: [Int: EpisodeStatus]
    ) {
        let mains = EpisodeTracking.mainEpisodes(episodes)
        let current = EpisodeTracking.currentEpisode(episodes: episodes, watchStates: watchStates)
        let resolvedIndex: Int = if let current, let idx = mains.firstIndex(where: { $0.id == current.id }) {
            idx + 1
        } else {
            0
        }
        initialEpisodeIndex = resolvedIndex
        hasLoadedEpisodeBaseline = true
        if !hasEditedEpisodeProgress {
            episodeIndex = resolvedIndex
        } else if !mains.isEmpty {
            episodeIndex = min(episodeIndex, mains.count)
        }
    }

    public func episodeTarget(
        progressUnit: ProgressUnit?,
        mainEpisodes: [EpisodeBo]
    ) -> EpisodeProgressTarget? {
        guard progressUnit == .episode,
              hasLoadedEpisodeBaseline,
              episodeIndex != initialEpisodeIndex else {
            return nil
        }
        if episodeIndex <= 0 {
            return .empty
        }
        guard !mainEpisodes.isEmpty else { return nil }
        return EpisodeProgressTarget.of(mainEpisodes[min(episodeIndex - 1, mainEpisodes.count - 1)])
    }
}

/// 进度页首次打开默认分类同步状态机（兼容 `NativeTabBarController` 冷启动预创建 4 个标签页）：
/// - 冷启动构建 `ProgressViewModel` 时先按当前偏好快照（缺失时回退默认快照）归一化初始分类；
/// - 若用户在首次真正进入「进度」标签前于「设置 › 首页与进度」修改了默认分类，首次进入（`resolveFirstOpen`）将同步最新偏好；
/// - 若已通过外部预设路由（`markExplicitScopeApplied`）或已打开过「进度」页，后续在设置中修改默认分类不再改动已打开页面。
public nonisolated struct ProgressInitialScopeTracker: Sendable, Equatable {
    public nonisolated enum FirstOpenDecision: Sendable, Equatable {
        case keepCurrent
        case applyPreferred(SubjectType?)
    }

    public private(set) var hasOpenedOnce: Bool

    public init(hasOpenedOnce: Bool = false) {
        self.hasOpenedOnce = hasOpenedOnce
    }

    public static func resolvedDefaultSubjectType(_ preferred: SubjectType?) -> SubjectType? {
        guard let concrete = preferred?.concreteOrNil,
              ProgressSubjectScope.concreteLoadDomains.contains(concrete) else {
            return nil
        }
        return concrete
    }

    public mutating func markExplicitScopeApplied() {
        hasOpenedOnce = true
    }

    public mutating func resolveFirstOpen(
        currentSelection: SubjectType?,
        preferredDefault: SubjectType?
    ) -> FirstOpenDecision {
        guard !hasOpenedOnce else { return .keepCurrent }
        hasOpenedOnce = true
        let resolved = Self.resolvedDefaultSubjectType(preferredDefault)
        guard currentSelection != resolved else { return .keepCurrent }
        return .applyPreferred(resolved)
    }
}
