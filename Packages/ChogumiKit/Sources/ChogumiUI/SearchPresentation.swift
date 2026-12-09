import ChogumiModel
import CoreGraphics
import Foundation

// MARK: - 顶栏范围菜单与类型选项

public enum SearchPresentation {
    /// 顶层全站搜索控制台的范围切换顺序：全部作品 + 五类具体作品 + 角色 + 现实人物。
    public static let consoleScopeOptions: [SearchScope] = [
        .subjects(nil),
        .subjects(.anime),
        .subjects(.book),
        .subjects(.music),
        .subjects(.game),
        .subjects(.real),
        .character,
        .person,
    ]

    /// 筛选面板与进度检索共用的条目类型选项顺序（`nil` 表示全部）。
    public static let subjectTypeFilterOptions: [SubjectType?] = [
        nil,
        .anime,
        .book,
        .music,
        .game,
        .real,
    ]

    /// 按宿主是否允许「全部作品（`nil`）」解析筛选面板的条目类型选项：
    /// - 全站搜索浮层允许 `nil`（`全部` + 五类具体作品）；
    /// - 推入式结构化浏览子页限定为具体五域（`SubjectType.contentDomains`），确保无搜索坞时 `form.isActive` 恒为 `true`。
    public static func subjectTypeFilterOptions(allowsAllSubjectTypes: Bool) -> [SubjectType?] {
        allowsAllSubjectTypes ? subjectTypeFilterOptions : SubjectType.contentDomains.map { Optional($0) }
    }

    /// 维度分组超过该数量时默认折叠，保留已选中项并提供原地展开开关。
    public static let collapsedDimensionOptionLimit = 12

    /// 放送年份滑块起始年份（最左端 0 档表示「更早 / 不限下限」）。
    public static let sliderMinYear = 1960

    /// 裁决全站作品搜索提交对按排序分槽缓存的复用与失效策略：
    /// - 仅排序导航（`isSortNavigation == true`）且基准条件未变时允许复用已就绪或在途的排序槽；
    /// - 显式重提交（再次提交搜索、点历史记录等，`isSortNavigation == false`）绝不跳过刷新：同基准且同排序槽存在时清兄弟槽并保留当前 `Pager` 让 `Pager.show(sameKey)` 走绕过本地首屏缓存的网络 `refresh`，其余情形重置全部槽位。
    public static func resolveSubjectSortSlotAction(
        isSortNavigation: Bool,
        sameBaseQuery: Bool,
        hasExistingPagerForSort: Bool,
        sameCriteriaForSort: Bool,
        isSlotLoading: Bool,
        hasSlotError: Bool,
        hasSlotItemsOrConfirmedEmpty: Bool
    ) -> SubjectSortSlotAction {
        if isSortNavigation, sameBaseQuery {
            if sameCriteriaForSort,
               isSlotLoading || (!hasSlotError && hasSlotItemsOrConfirmedEmpty) {
                return .reuseCachedSlot
            }
            return .loadSortSlotKeepingSiblings
        }
        if !isSortNavigation, sameBaseQuery, hasExistingPagerForSort, sameCriteriaForSort {
            return .refreshActiveSlotClearingSiblings
        }
        return .resetAllSlotsAndLoad
    }

    /// 解析筛选面板内「固定到探索页模块 / 从探索页移除此模块」的纯状态：
    /// - 仅在作品范围、具体条目类型、关键词为空且至少含一项附加筛选条件（`normalized.isPinnable`）时可用，
    ///   杜绝含非空关键词检索时因 `presetKey()` 忽略 `query` 而误命中已固定模块；
    /// - 草稿与当前 `appliedCriteria` 一致时沿用既有预设标题 `title`，草稿改动后自动回退 `defaultPinnedShelfTitle` 避免旧标题串名。
    public static func resolveExplorePinState(
        scope: SearchScope,
        query: String,
        subjectType: SubjectType?,
        sort: SearchSort,
        draftFilters: SearchFilters,
        appliedCriteria: SearchCriteria,
        title: String?,
        exploreLayout: [ShelfEntry]
    ) -> SearchExplorePinState {
        guard !scope.isMono,
              let concreteType = subjectType.concreteOrNil else {
            return .unavailable
        }
        let candidate = SearchCriteria(
            query: query,
            subjectType: concreteType,
            sort: sort,
            filters: draftFilters
        )
        guard case .valid(let normalized) = normalizeSearchCriteria(candidate),
              normalized.isPinnable else {
            return .unavailable
        }
        let existing = pinnedShelfOf(
            type: concreteType,
            layout: exploreLayout,
            criteria: normalized
        )
        let trimmedTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName: String = if let existing {
            existing.name
        } else if normalized == appliedCriteria, let trimmedTitle, !trimmedTitle.isEmpty {
            trimmedTitle
        } else {
            normalized.defaultPinnedShelfTitle
        }
        return SearchExplorePinState(
            canTogglePin: true,
            concreteSubjectType: concreteType,
            targetCriteria: normalized,
            existingShelf: existing,
            resolvedShelfName: resolvedName
        )
    }

    /// 校验在给定屏宽与导航栏左/右圆形按钮数下，居中 `WheelCapsulePicker`（`midX == screenWidth / 2`）是否不与两侧按钮最小安全间距碰撞。
    public static func canCenterSortWheelWithoutCollision(
        screenWidth: CGFloat,
        wheelWidth: CGFloat,
        leadingItemCount: Int,
        trailingItemCount: Int,
        horizontalMargin: CGFloat = ChogumiSpacing.md,
        orbSide: CGFloat = ChogumiControlMetrics.circularIconSide,
        interItemSpacing: CGFloat = ChogumiSpacing.sm,
        minimumCenterClearance: CGFloat = ChogumiSpacing.sm
    ) -> Bool {
        guard screenWidth > 0, wheelWidth > 0, leadingItemCount >= 0, trailingItemCount >= 0 else {
            return false
        }
        let leadingOccupied: CGFloat = if leadingItemCount == 0 {
            horizontalMargin
        } else {
            horizontalMargin
                + CGFloat(leadingItemCount) * orbSide
                + CGFloat(max(0, leadingItemCount - 1)) * interItemSpacing
                + minimumCenterClearance
        }
        let trailingOccupied: CGFloat = if trailingItemCount == 0 {
            horizontalMargin
        } else {
            horizontalMargin
                + CGFloat(trailingItemCount) * orbSide
                + CGFloat(max(0, trailingItemCount - 1)) * interItemSpacing
                + minimumCenterClearance
        }
        let wheelMinX = (screenWidth - wheelWidth) * 0.5
        let wheelMaxX = (screenWidth + wheelWidth) * 0.5
        return wheelMinX >= leadingOccupied && wheelMaxX <= (screenWidth - trailingOccupied)
    }
}

/// 筛选面板内固定至探索页模块的纯投影结果。
public struct SearchExplorePinState: Sendable, Equatable {
    public static let unavailable = SearchExplorePinState(
        canTogglePin: false,
        concreteSubjectType: nil,
        targetCriteria: nil,
        existingShelf: nil,
        resolvedShelfName: ""
    )

    public let canTogglePin: Bool
    public let concreteSubjectType: SubjectType?
    public let targetCriteria: SearchCriteria?
    public let existingShelf: PinnedShelf?
    public let resolvedShelfName: String

    public var isPinned: Bool {
        existingShelf != nil
    }

    public init(
        canTogglePin: Bool,
        concreteSubjectType: SubjectType?,
        targetCriteria: SearchCriteria?,
        existingShelf: PinnedShelf?,
        resolvedShelfName: String
    ) {
        self.canTogglePin = canTogglePin
        self.concreteSubjectType = concreteSubjectType
        self.targetCriteria = targetCriteria
        self.existingShelf = existingShelf
        self.resolvedShelfName = resolvedShelfName
    }
}

/// 全站作品搜索提交时对按排序分槽缓存的复用与失效动作。
public enum SubjectSortSlotAction: Sendable, Equatable, Hashable {
    /// 排序切换命中已就绪或在途槽位：保留全部排序槽缓存，跳过重复 `Pager.show`。
    case reuseCachedSlot
    /// 排序切换命中未访问或上次失败的槽位：保留兄弟排序槽缓存，仅拉取目标槽位。
    case loadSortSlotKeepingSiblings
    /// 同基准同排序显式重提交：清空兄弟排序槽，保留当前排序 `Pager` 以触发 `Pager.show(sameKey)` 网络刷新。
    case refreshActiveSlotClearingSiblings
    /// 基准条件变更或冷启动查询：清空全部排序槽并从头拉取目标排序槽。
    case resetAllSlotsAndLoad
}

public extension SearchScope {
    /// 顶层搜索控制台左上角范围菜单文案。
    var consoleDisplayLabel: String {
        switch self {
        case .subjects(let type):
            type.concreteOrNil?.displayName ?? "全部作品"
        case .character:
            "角色"
        case .person:
            "现实人物"
        }
    }
}

// MARK: - 全站空态 2×2 题材探索卡片预设

/// 全站搜索空闲态的 2×2 题材分面预设卡片模型（纯值类型，仅依赖 `ChogumiModel`）。
public struct SearchFacetPreset: Identifiable, Sendable, Equatable, Hashable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let primaryTag: String
    public let symbolName: String

    public init(
        id: String,
        title: String,
        subtitle: String,
        primaryTag: String,
        symbolName: String
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.primaryTag = primaryTag
        self.symbolName = symbolName
    }

    /// 全站作品空闲态固定的四张题材探索卡片。
    public static let defaults: [SearchFacetPreset] = [
        SearchFacetPreset(
            id: "fantasy-adventure",
            title: "奇幻与冒险",
            subtitle: "异世界、魔法与远征旅途",
            primaryTag: "奇幻",
            symbolName: "sparkles"
        ),
        SearchFacetPreset(
            id: "scifi-mecha",
            title: "科幻与机战",
            subtitle: "星际太空、赛博与机甲",
            primaryTag: "科幻",
            symbolName: "cpu"
        ),
        SearchFacetPreset(
            id: "school-youth",
            title: "校园与青春",
            subtitle: "日常群像、社团与成长",
            primaryTag: "校园",
            symbolName: "graduationcap"
        ),
        SearchFacetPreset(
            id: "mystery-suspense",
            title: "推理与悬疑",
            subtitle: "诡计解谜、智斗与心理",
            primaryTag: "推理",
            symbolName: "magnifyingglass"
        ),
    ]

    /// 结合当前作品范围（具体类型或全部作品）派生规范化的 `SearchCriteria`：
    /// - 当前具体类型词典中存在同名公共维度时经 `tagSearchCriteria(..., source: .publicTag)` 落入维度（激活完整分类浏览排序）；
    /// - 全部作品或词典不含该词的类型（如游戏、音乐）经 `tagSearchCriteria(..., source: .user)` 落入用户标签检索。
    public func criteria(for subjectType: SubjectType?) -> SearchCriteria {
        let concrete = subjectType.concreteOrNil
        let hasDimension = searchDimensionOptionFor(type: concrete, metaTag: primaryTag) != nil
        let source: TagSource = hasDimension ? .publicTag : .user
        if let built = tagSearchCriteria(type: concrete, value: primaryTag, source: source),
           case .valid(let normalized) = normalizeSearchCriteria(built) {
            return normalized
        }
        return SearchCriteria(
            subjectType: concrete,
            filters: SearchFilters(tags: [.user(primaryTag)])
        )
    }
}

// MARK: - 筛选表单辅助

public extension SearchCriteria {
    /// 一键清空所有附加筛选条件（保留关键词、条目类型与排序倾向）。
    func clearingAdditionalFilters() -> SearchCriteria {
        var copy = self
        copy.filters = SearchFilters()
        if case .valid(let normalized) = normalizeSearchCriteria(copy) {
            return normalized
        }
        return copy
    }
}

/// 在筛选面板开启期间切换条目类型：
/// 1) 先用 `SearchCriteria.withSubjectType` 将面板草稿按新类型词典重新落位（不兼容的旧维度自动保留为 `.publicTag`，绝不产生非法维度）；
/// 2) 再经 `reduceSearchForm(_:intent:)` 同步作用域与已提交类型并保留迁移后的 `filterDraft`。
public func applyFilterSheetSubjectType(
    _ targetType: SubjectType?,
    to form: SearchForm
) -> SearchReduction {
    let concrete = targetType.concreteOrNil
    let targetScope = SearchScope.subjects(concrete)
    guard form.scope != targetScope else {
        return SearchReduction(form: form)
    }

    let migratedDraft: SearchFilters? = form.filterDraft.map { currentDraft in
        SearchCriteria(subjectType: form.applied.subjectType, filters: currentDraft)
            .withSubjectType(concrete)
            .filters
    }

    let baseReduction = reduceSearchForm(form, intent: .scopeChanged(targetScope))
    guard migratedDraft != nil else {
        return baseReduction
    }

    var updatedForm = baseReduction.form
    updatedForm.filterDraft = migratedDraft
    return SearchReduction(
        form: updatedForm,
        submit: baseReduction.submit,
        writeHistory: baseReduction.writeHistory,
        errors: baseReduction.errors
    )
}

/// 将一屏题材卡片或外部预置条件直接应用到当前 `SearchForm`（保持单源 `normalizeSearchCriteria` 校验）。
public func applyPresetCriteria(
    _ preset: SearchCriteria,
    title: String? = nil,
    to form: SearchForm
) -> SearchReduction {
    switch normalizeSearchCriteria(preset) {
    case .invalid(let errors):
        return SearchReduction(form: form, errors: errors)
    case .valid(let normalized):
        let nextScope = SearchScope.subjects(normalized.subjectType)
        let changed = normalized != form.applied || nextScope != form.scope
        let nextForm = SearchForm(
            draftQuery: normalized.query,
            applied: normalized,
            scope: nextScope,
            filterDraft: nil,
            title: title
        )
        return SearchReduction(
            form: nextForm,
            submit: changed || !form.isActive,
            writeHistory: false
        )
    }
}

// MARK: - 筛选面板建议辅助与年份刻度纯推导

/// 筛选面板建议条目的展示文案与右侧说明（零中点分隔符）。
public struct SearchSuggestionRowPresentation: Identifiable, Sendable, Equatable, Hashable {
    public let id: String
    public let rawWord: String
    public let title: String
    public let note: String
    public let isSelected: Bool

    public init(
        id: String,
        rawWord: String,
        title: String,
        note: String,
        isSelected: Bool
    ) {
        self.id = id
        self.rawWord = rawWord
        self.title = title
        self.note = note
        self.isSelected = isSelected
    }
}

public extension SearchPresentation {
    /// 将领域层 `filterSuggestions` 映射为界面可直接渲染的行模型。
    static func suggestionPresentations(
        criteria: SearchCriteria,
        rawQuery: String,
        catalog: [TagCatalogEntry] = []
    ) -> [SearchSuggestionRowPresentation] {
        guard let suggestions = filterSuggestions(
            subjectType: criteria.subjectType,
            raw: rawQuery,
            catalog: catalog
        ) else {
            return []
        }
        let themeSet = Set(themeWordsFor(criteria.subjectType))
        return suggestions.enumerated().map { index, item in
            let isSelected = criteria.isWordSelected(item.label)
            let isFreeFallback: Bool
            let baseNote: String
            switch item {
            case .dimension(let dimension, let label):
                isFreeFallback = false
                baseNote = dimension.displayTitle(for: criteria.subjectType)
                _ = label
            case .catalog(_, let count):
                isFreeFallback = false
                baseNote = "\(formatAbbreviatedCount(count, languageCode: "zh")) 人标注"
            case .word(let label):
                if themeSet.contains(label) {
                    isFreeFallback = false
                    baseNote = "题材"
                } else {
                    isFreeFallback = true
                    baseNote = "自由标签"
                }
            }
            let title = isFreeFallback ? "添加标签「\(item.label)」" : item.label
            let note: String = if isSelected {
                baseNote.isEmpty ? "已选" : "\(baseNote)  已选"
            } else {
                baseNote
            }
            return SearchSuggestionRowPresentation(
                id: "\(index):\(item.label)",
                rawWord: item.label,
                title: title,
                note: note,
                isSelected: isSelected
            )
        }
    }

    /// 折叠态维度选项推导：超过 `collapsedDimensionOptionLimit` 且未展开时保留前 N 项并追加已选中的后续项。
    static func visibleDimensionOptions(
        in group: SearchDimensionGroup,
        selected: [SearchDimensionOption],
        isExpanded: Bool
    ) -> (options: [SearchDimensionOption], canToggleExpansion: Bool) {
        let limit = collapsedDimensionOptionLimit
        guard group.options.count > limit else {
            return (group.options, false)
        }
        if isExpanded {
            return (group.options, true)
        }
        let selectedSet = Set(selected)
        let head = Array(group.options.prefix(limit))
        let tailSelected = group.options.dropFirst(limit).filter { selectedSet.contains($0) }
        return (head + tailSelected, true)
    }
}

/// 放送时间双端年份滑块的纯数学换算（索引 `0` = 不限下限，`yearCount + 1` = 不限上限）。
public struct SearchAirtimeSliderScale: Sendable, Equatable, Hashable {
    public let minYear: Int
    public let maxYear: Int

    public init(minYear: Int = SearchPresentation.sliderMinYear, currentYear: Int) {
        let resolvedMin = min(minYear, currentYear)
        self.minYear = resolvedMin
        self.maxYear = max(resolvedMin, currentYear + 1)
    }

    public var yearCount: Int {
        maxYear - minYear + 1
    }

    public var lowerUnboundedIndex: Int {
        0
    }

    public var upperUnboundedIndex: Int {
        yearCount + 1
    }

    public func indexForStartYear(_ year: Int?) -> Int {
        guard let year else { return lowerUnboundedIndex }
        let clamped = min(max(year, minYear), maxYear)
        return clamped - minYear + 1
    }

    public func indexForEndYear(_ year: Int?) -> Int {
        guard let year else { return upperUnboundedIndex }
        let clamped = min(max(year, minYear), maxYear)
        return clamped - minYear + 1
    }

    public func year(atIndex index: Int) -> Int? {
        if index <= lowerUnboundedIndex || index >= upperUnboundedIndex {
            return nil
        }
        return minYear + index - 1
    }

    public func airtime(
        from existing: SearchAirtime?,
        lowerIndex: Int,
        upperIndex: Int
    ) -> SearchAirtime? {
        let orderedLower = min(lowerIndex, upperIndex)
        let orderedUpper = max(lowerIndex, upperIndex)
        return existing.withYears(
            startYear: year(atIndex: orderedLower),
            endYear: year(atIndex: orderedUpper)
        )
    }
}

// MARK: - 抽屉式手风琴矩阵（Concentric Bento Summary Matrix）纯展示推导

/// 筛选面板手风琴抽屉唯一打开项标识（单开互斥）。
public enum SearchFilterBentoDrawerID: Sendable, Equatable, Hashable {
    case themeWords
    case dimension(SearchDimension)
    case airtime
}

/// 单个 Bento 摘要卡右侧实时摘要模型（严格双空格分隔，零中点符号）。
public struct SearchFilterBentoSummary: Sendable, Equatable, Hashable {
    public static let unlimited = SearchFilterBentoSummary(text: "不限", isActive: false)

    public let text: String
    public let isActive: Bool

    public init(text: String, isActive: Bool) {
        self.text = text
        self.isActive = isActive
    }
}

/// 筛选面板时间卡折叠态微缩跨度预览条的归一化区间（`0...1`）。
public struct SearchFilterYearSpan: Sendable, Equatable, Hashable {
    public let startRatio: Double
    public let endRatio: Double
    public let isActive: Bool

    public init(startRatio: Double, endRatio: Double, isActive: Bool) {
        self.startRatio = startRatio
        self.endRatio = endRatio
        self.isActive = isActive
    }

    public func resolvedSparkSegment(
        trackWidth: CGFloat,
        minimumFillWidth: CGFloat = 8
    ) -> (offsetX: CGFloat, width: CGFloat) {
        guard trackWidth.isFinite, trackWidth > 0 else { return (0, 0) }
        let safeStart = startRatio.isFinite ? min(max(startRatio, 0), 1) : 0
        let safeEnd = endRatio.isFinite ? min(max(endRatio, safeStart), 1) : safeStart
        let safeMinWidth = minimumFillWidth.isFinite ? min(max(minimumFillWidth, 0), trackWidth) : 0
        let rawWidth = trackWidth * CGFloat(safeEnd - safeStart)
        let width = min(trackWidth, max(safeMinWidth, rawWidth))
        let maxOffset = max(0, trackWidth - width)
        let offsetX: CGFloat
        if rawWidth < safeMinWidth {
            let center = trackWidth * CGFloat((safeStart + safeEnd) * 0.5)
            offsetX = min(max(0, center - width * 0.5), maxOffset)
        } else {
            offsetX = min(max(0, trackWidth * CGFloat(safeStart)), maxOffset)
        }
        return (offsetX, width)
    }
}

/// 单年锁定后顶行的四季新番直达快捷项。
public struct SearchAirtimeSeasonPreset: Identifiable, Sendable, Equatable, Hashable {
    public let month: Int
    public let title: String

    public var id: Int { month }

    public init(month: Int, title: String) {
        self.month = month
        self.title = title
    }
}

/// 展开抽屉内的选项组造型分类：紧凑单选采用同心键帽条，多选或长列表采用细发丝矩阵。
public enum SearchFilterDimensionControlStyle: Sendable, Equatable, Hashable {
    case keycapStrip
    case hairlineMatrix
}

/// 年代标尺双端拖拽把手标识。
public enum SearchAirtimeRulerHandle: Sendable, Equatable, Hashable {
    case lower
    case upper
}

/// 搜索筛选面板方案 B（抽屉式手风琴矩阵）的纯状态与摘要推导。
public enum SearchFilterBentoPresentation {
    public static let defaultSheetTitle = "筛选"
    public static let collapsedThemeWordLimit = 18
    public static let keycapMaxOptionCount = 5

    public static let seasonPresets: [SearchAirtimeSeasonPreset] = [
        SearchAirtimeSeasonPreset(month: 1, title: "冬 1 月"),
        SearchAirtimeSeasonPreset(month: 4, title: "春 4 月"),
        SearchAirtimeSeasonPreset(month: 7, title: "夏 7 月"),
        SearchAirtimeSeasonPreset(month: 10, title: "秋 10 月"),
    ]

    /// 手风琴单开互斥切换：点按当前已开抽屉则收拢为 `nil`，点按其他抽屉则切换至目标抽屉。
    public static func toggledDrawer(
        current: SearchFilterBentoDrawerID?,
        tapped: SearchFilterBentoDrawerID
    ) -> SearchFilterBentoDrawerID? {
        current == tapped ? nil : tapped
    }

    /// 按内容域解析同心手风琴抽屉的纵向排列顺序：
    /// - 凡具备题材词库的内容域（动画、书籍、游戏、三次元），「题材」（`.themeWords`）恒排第 1 位（紧接顶部标签检索井正下方）；
    /// - 随后按词典顺序排列除已并入题材区外的分类维度（`.dimension`）；
    /// - 末尾为时间范围抽屉（`.airtime`）。
    public static func orderedDrawers(for subjectType: SubjectType?) -> [SearchFilterBentoDrawerID] {
        let concrete = subjectType.concreteOrNil
        let themeDimension = themeDimensionFor(concrete)
        var drawers: [SearchFilterBentoDrawerID] = []
        if !themeWordsFor(concrete).isEmpty {
            drawers.append(.themeWords)
        }
        for group in searchDimensionsFor(concrete) where group.dimension != themeDimension {
            drawers.append(.dimension(group.dimension))
        }
        drawers.append(.airtime)
        return drawers
    }

    /// 摘要格式化（严格以双半角空格分隔，零中点符号，超出 `maxVisible` 后追加 `+N`）。
    public static func formatLabelsSummary(
        _ labels: [String],
        maxVisible: Int = 2,
        emptyPlaceholder: String = "不限"
    ) -> SearchFilterBentoSummary {
        let cleaned = labels
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !cleaned.isEmpty else {
            return SearchFilterBentoSummary(text: emptyPlaceholder, isActive: false)
        }
        let cap = max(1, maxVisible)
        let head = cleaned.prefix(cap).joined(separator: "  ")
        let overflow = cleaned.count - cap
        let text = overflow > 0 ? "\(head) +\(overflow)" : head
        return SearchFilterBentoSummary(text: text, isActive: true)
    }

    /// 按题材词库规范顺序提取当前草稿中已选中的题材词（同时兼容词典维度题材词与 `.user` 题材词）。
    public static func selectedThemeWords(in criteria: SearchCriteria) -> [String] {
        themeWordsFor(criteria.subjectType).filter { criteria.isWordSelected($0) }
    }

    /// 题材词 Bento 卡片右侧实时摘要。
    public static func themeWordsSummary(
        in criteria: SearchCriteria,
        maxVisible: Int = 2
    ) -> SearchFilterBentoSummary {
        formatLabelsSummary(selectedThemeWords(in: criteria), maxVisible: maxVisible)
    }

    /// 分类维度 Bento 卡片右侧实时摘要（严格遵循词典规范顺序）。
    public static func dimensionSummary(
        in group: SearchDimensionGroup,
        selected: [SearchDimensionOption],
        maxVisible: Int = 2
    ) -> SearchFilterBentoSummary {
        guard !selected.isEmpty else { return .unlimited }
        let selectedSet = Set(selected)
        let orderedInDict = group.options.filter { selectedSet.contains($0) }
        let dictSet = Set(orderedInDict)
        let extras = selected.filter { !dictSet.contains($0) }
        let labels = (orderedInDict + extras).map(\.label)
        return formatLabelsSummary(labels, maxVisible: maxVisible)
    }

    /// 按内容域解析时间筛选卡片标题（动画/三次元称「放送时间」，书籍/游戏/音乐称「发行时间」，全部称「放送与发售时间」）。
    public static func airtimeTitle(for subjectType: SubjectType?) -> String {
        switch subjectType.concreteOrNil {
        case .anime, .real:
            "放送时间"
        case .book, .game, .music:
            "发行时间"
        case nil, .unknown:
            "放送与发售时间"
        }
    }

    /// 时间筛选 Bento 卡片右侧实时摘要。
    public static func airtimeSummary(_ airtime: SearchAirtime?) -> SearchFilterBentoSummary {
        SearchFilterBentoSummary(
            text: airtime.airtimeReadout(),
            isActive: airtime != nil
        )
    }

    /// 计算时间条件在年份刻度尺上的归一化落点跨度（`0...1`），供静息态微缩预览条使用。
    public static func yearSpan(
        for airtime: SearchAirtime?,
        scale: SearchAirtimeSliderScale
    ) -> SearchFilterYearSpan {
        guard let airtime else {
            return SearchFilterYearSpan(startRatio: 0, endRatio: 1, isActive: false)
        }
        let maxIdx = Double(max(1, scale.upperUnboundedIndex))
        let lower = min(max(Double(scale.indexForStartYear(airtime.startYear)) / maxIdx, 0), 1)
        let upper = min(max(Double(scale.indexForEndYear(airtime.endYear)) / maxIdx, lower), 1)
        return SearchFilterYearSpan(startRatio: lower, endRatio: upper, isActive: true)
    }

    /// 单年锁定下的月份切换（四季快捷项与 6×2 月份矩阵共用同一纯状态转换；再次点击取消月份）。
    public static func toggledMonth(
        _ month: Int,
        in airtime: SearchAirtime?
    ) -> SearchAirtime? {
        guard (1...12).contains(month),
              airtime.isSingleYear,
              let year = airtime?.startYear else {
            return airtime
        }
        let nextMonth: Int? = airtime?.month == month ? nil : month
        return SearchAirtime(startYear: year, endYear: year, month: nextMonth)
    }

    /// 将当前时间草稿锁定至单一年份以便继续选择季度或月份。
    public static func lockedSingleYear(
        from airtime: SearchAirtime?,
        currentYear: Int,
        scale: SearchAirtimeSliderScale
    ) -> SearchAirtime {
        let rawTarget = airtime?.endYear ?? airtime?.startYear ?? currentYear
        let clamped = min(max(rawTarget, scale.minYear), scale.maxYear)
        let preservedMonth: Int? = (airtime.isSingleYear && airtime?.startYear == clamped)
            ? airtime?.month
            : nil
        return SearchAirtime(startYear: clamped, endYear: clamped, month: preservedMonth)
    }

    /// 单年锁定态下的前后年份微调（保留已选月份并在滑轨首尾年份边界钳制）。
    public static func steppedSingleYear(
        in airtime: SearchAirtime?,
        delta: Int,
        scale: SearchAirtimeSliderScale
    ) -> SearchAirtime? {
        guard airtime.isSingleYear, let startYear = airtime?.startYear else {
            return airtime
        }
        let clamped = min(max(startYear + delta, scale.minYear), scale.maxYear)
        return SearchAirtime(startYear: clamped, endYear: clamped, month: airtime?.month)
    }

    /// 提取搜索输入井下方展示的可移除自定义/迁移标签：
    /// 仅排除当前类型「题材」抽屉实际代表并能直接切换移除的 `.user` 题材词（即 `resolveTagInput` 仍解析为 `.userTag` 的词）；
    /// 若从「全部」迁入具体分类后残留与词典维度同名的 `.user` 标签（如动画下的 `.user("恋爱")`），保留在芯片列表中供用户单独移除。
    public static func customTags(in criteria: SearchCriteria) -> [TagFilter] {
        let themeSet = Set(themeWordsFor(criteria.subjectType))
        return criteria.filters.tags.filter { tag in
            guard case .user(let value) = tag,
                  themeSet.contains(value),
                  resolveTagInput(type: criteria.subjectType, text: value) == .userTag(value) else {
                return true
            }
            return false
        }
    }

    /// 解析年代标尺当前触摸帧应锁定的拖拽把手：
    /// - 单年锁定（`lowerIndex == upperIndex`）且手指尚在把手原位（`targetIndex == lowerIndex`）时不抢锁把手，待拖移方向明确后再锁定 `.lower` 或 `.upper`，确保单年把手可双向自由拖开；
    /// - 跨年区间按触点起点距左右把手的距离就近锁定（中点同距时按目标刻度距哪端更近决胜）。
    public static func resolveRulerActiveHandle(
        activeHandle: SearchAirtimeRulerHandle?,
        lowerIndex: Int,
        upperIndex: Int,
        targetIndex: Int,
        distanceToLower: CGFloat,
        distanceToUpper: CGFloat
    ) -> SearchAirtimeRulerHandle? {
        if let existing = activeHandle {
            return existing
        }
        if lowerIndex == upperIndex {
            guard targetIndex != lowerIndex else { return nil }
            return targetIndex < lowerIndex ? .lower : .upper
        }
        if distanceToLower == distanceToUpper {
            return abs(targetIndex - lowerIndex) <= abs(targetIndex - upperIndex) ? .lower : .upper
        }
        return distanceToLower < distanceToUpper ? .lower : .upper
    }

    /// 校验手动输入的标签词：空输入报 `.emptyTag`，`-` 前缀排除尝试报 `.excludedPublicTag`。
    public static func validateTagInput(_ raw: String) -> SearchInputError? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return .emptyTag
        }
        if trimmed.hasPrefix("-") {
            return .excludedPublicTag
        }
        return nil
    }

    /// 解析维度选项组在手风琴抽屉内的控件样式（短单选采用同心键帽条，其余采用细发丝矩阵）。
    public static func controlStyle(
        for group: SearchDimensionGroup,
        subjectType: SubjectType?
    ) -> SearchFilterDimensionControlStyle {
        let mode = dimensionSelectionMode(type: subjectType, dimension: group.dimension)
        return (mode == .single && group.options.count <= keycapMaxOptionCount)
            ? .keycapStrip
            : .hairlineMatrix
    }

    /// 折叠态题材词列表推导：超过阈值且未展开时保留前 N 项并追加尾部已选词。
    public static func visibleThemeWords(
        words: [String],
        in criteria: SearchCriteria,
        isExpanded: Bool
    ) -> (words: [String], canToggleExpansion: Bool) {
        let limit = collapsedThemeWordLimit
        guard words.count > limit else {
            return (words, false)
        }
        if isExpanded {
            return (words, true)
        }
        let head = Array(words.prefix(limit))
        let tailSelected = words.dropFirst(limit).filter { criteria.isWordSelected($0) }
        return (head + tailSelected, true)
    }
}

// MARK: - 个人进度与收藏即时检索（Collection Search）

/// 个人收藏检索的筛选条件快照。
public struct CollectionSearchFilter: Sendable, Equatable, Hashable {
    public var query: String
    public var collectionType: CollectionType?
    public var subjectType: SubjectType?

    public init(
        query: String = "",
        collectionType: CollectionType? = nil,
        subjectType: SubjectType? = nil
    ) {
        self.query = query
        self.collectionType = collectionType
        self.subjectType = subjectType
    }

    public var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public enum CollectionSearchMatcher {
    private static let matchOptions: String.CompareOptions = [
        .caseInsensitive,
        .diacriticInsensitive,
        .widthInsensitive,
    ]

    /// 判断单条 `UserCollectionBo` 是否命中即时检索条件（覆盖 `displayName`、`name`、`tags` 与 `comment`）。
    public static func matches(
        _ item: UserCollectionBo,
        filter: CollectionSearchFilter
    ) -> Bool {
        if let wantedCollectionType = filter.collectionType, item.type != wantedCollectionType {
            return false
        }
        if let wantedSubjectType = filter.subjectType.concreteOrNil, item.subjectType != wantedSubjectType {
            return false
        }

        let trimmed = filter.trimmedQuery
        guard !trimmed.isEmpty else {
            return true
        }

        let tokens = trimmed.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !tokens.isEmpty else {
            return true
        }

        return tokens.allSatisfy { token in
            containsToken(token, in: item)
        }
    }

    /// 对个人收藏按 `subjectId` 去重、筛选并按最近活跃时刻排序（复用 `ChogumiModel.sortProgress` 与 `ProgressPresentation.stableOrder` 原位锚定）。
    public static func filterAndSort(
        items: [UserCollectionBo],
        filter: CollectionSearchFilter,
        today: BangumiSite.CalendarDay,
        latestWatchedAt: [Int: Int64] = [:],
        episodes: [Int: [EpisodeBo]] = [:],
        anchoredIds: [Int]? = nil
    ) -> [UserCollectionBo] {
        var dedupedBySubject: [Int: UserCollectionBo] = [:]
        dedupedBySubject.reserveCapacity(items.count)
        for item in items {
            if let existing = dedupedBySubject[item.subjectId] {
                if item.updatedAtMillis >= existing.updatedAtMillis {
                    dedupedBySubject[item.subjectId] = item
                }
            } else {
                dedupedBySubject[item.subjectId] = item
            }
        }

        let filtered = dedupedBySubject.values.filter { matches($0, filter: filter) }
        let sorted = sortProgress(
            items: filtered,
            order: ProgressOrder(sort: .recent, reversed: false),
            today: today,
            latestWatchedAt: latestWatchedAt,
            episodes: episodes
        )
        return ProgressPresentation.stableOrder(previousIds: anchoredIds, sortedItems: sorted)
    }

    private static func containsToken(_ token: String, in item: UserCollectionBo) -> Bool {
        if let subject = item.subject {
            if matchesSubstring(token, in: subject.displayName)
                || matchesSubstring(token, in: subject.name)
                || matchesSubstring(token, in: subject.nameCn) {
                return true
            }
        }
        if item.tags.contains(where: { matchesSubstring(token, in: $0) }) {
            return true
        }
        if matchesSubstring(token, in: item.comment) {
            return true
        }
        return false
    }

    private static func matchesSubstring(_ needle: String, in haystack: String) -> Bool {
        guard !needle.isEmpty, !haystack.isEmpty else { return false }
        return haystack.range(of: needle, options: matchOptions) != nil
    }
}
