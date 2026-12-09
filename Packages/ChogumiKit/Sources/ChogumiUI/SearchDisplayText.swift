import ChogumiModel
import Foundation

// MARK: - 条目类型与排序

public extension SubjectType {
    /// 条目类型中文显示名。`.unknown` 返回中性占位「全部类型」。
    var displayName: String {
        switch self {
        case .book: "书籍"
        case .anime: "动画"
        case .music: "音乐"
        case .game: "游戏"
        case .real: "三次元"
        case .unknown: "全部类型"
        }
    }

    /// 原生 SF Symbols 图标名。
    var symbolName: String {
        switch self {
        case .anime: "play.tv"
        case .book: "book"
        case .music: "music.note"
        case .game: "gamecontroller"
        case .real: "film"
        case .unknown: "square.grid.2x2"
        }
    }
}

public extension Optional where Wrapped == SubjectType {
    /// 条目类型（可空）显示名：`nil` 显示「全部」。
    var displayNameOrAll: String {
        self?.displayName ?? "全部"
    }

    /// 条目类型（可空）图标名。
    var symbolNameOrAll: String {
        self?.symbolName ?? "square.grid.2x2"
    }
}

public extension SearchSort {
    /// 排序展示文案；纯标签浏览下 `.collects` 显示「标注数」。
    func displayLabel(isTagBrowse: Bool = false) -> String {
        switch self {
        case .rank: "排名"
        case .trends: "热度"
        case .collects: isTagBrowse ? "标注数" : "收藏"
        case .date: "日期"
        case .title: "名称"
        }
    }
}

public extension SearchInputError {
    /// 搜索条件校验错误的中文提示。
    var userMessage: String {
        switch self {
        case .outOfRange: "数值超出允许范围"
        case .emptyTag: "标签不能为空"
        case .excludedPublicTag: "暂不支持排除标签"
        case .unknownType: "无效条目类型"
        case .unknownDimensionValue: "该分类不适用于当前条目类型"
        }
    }
}

// MARK: - 维度与筛选条件

public extension SearchDimension {
    /// 维度分组标题（`.genre` 按条目类型分别显示为「玩法」「形式」「题材」）。
    func displayTitle(for type: SubjectType?) -> String {
        switch self {
        case .category: "形式"
        case .series: "系列或单本"
        case .platform: "平台"
        case .source: "来源"
        case .genre:
            switch type {
            case .game: "玩法"
            case .music: "形式"
            default: "题材"
            }
        case .theme: "题材"
        case .region: "地区"
        case .audience: "受众"
        case .contentRating: "分级"
        case .publicationStatus: "连载状态"
        }
    }
}

public extension DimensionSelectionMode {
    /// 维度选择模式提示文案。
    var displayHint: String {
        switch self {
        case .single: "单选"
        case .multi: "可多选，同时满足"
        }
    }
}

/// 搜索条件下的一条已生效条件。
public enum ActiveCondition: Equatable, Sendable, Hashable {
    case dimension(SearchDimension, SearchDimensionOption)
    case tag(TagFilter)
    case time
}

public extension SearchAirtime {
    /// 时间条件可读文案。
    func airtimeReadout() -> String {
        Optional(self).airtimeReadout()
    }

    /// 筛选面板时间区底部提示文案。
    var airtimeHint: String {
        Optional(self).airtimeHint
    }
}

public extension Optional where Wrapped == SearchAirtime {
    /// 时间条件可读文案：不限 / YYYY 年 / YYYY 年 M 月 / YYYY–YYYY 年 / YYYY 年及以后 / YYYY 年及以前 / YYYY 年代。
    func airtimeReadout() -> String {
        guard let airtime = self else { return "不限" }
        if airtime.isSingleYear, let startYear = airtime.startYear {
            if let month = airtime.month {
                return "\(startYear) 年 \(month) 月"
            }
            return "\(startYear) 年"
        }
        guard let startYear = airtime.startYear else {
            return "\(airtime.endYear ?? 0) 年及以前"
        }
        guard let endYear = airtime.endYear else {
            return "\(startYear) 年及以后"
        }
        if startYear % 10 == 0 && endYear == startYear + 9 {
            return "\(startYear) 年代"
        }
        return "\(startYear)–\(endYear) 年"
    }

    /// 筛选面板时间区底部提示文案。
    var airtimeHint: String {
        guard let airtime = self else {
            return "拖动两端选年份范围，两端停在同一年后可以选月份。"
        }
        if airtime.isSingleYear {
            return "同一年里还可以选月份，选完月份按月份筛。"
        }
        return "拉到同一年后才能选月份。年份范围只能按排名、收藏排序。"
    }
}

public extension SearchCriteria {
    /// 按固定顺序展开已生效条件：先词典维度、再标签、最后时间。
    func activeConditions() -> [ActiveCondition] {
        let dimensionItems: [ActiveCondition] = searchDimensionsFor(subjectType).flatMap { group in
            let chosen = Set(filters.dimensions[group.dimension] ?? [])
            return group.options
                .filter { chosen.contains($0) }
                .map { ActiveCondition.dimension(group.dimension, $0) }
        }
        let tagItems = filters.tags.map(ActiveCondition.tag)
        let timeItems: [ActiveCondition] = filters.airtime == nil ? [] : [.time]
        return dimensionItems + tagItems + timeItems
    }

    /// 已生效筛选条件计数（维度取值 + 标签 + 时间，不含排序）。
    var activeConditionCount: Int {
        filters.dimensions.values.reduce(0) { $0 + $1.count }
            + (filters.airtime != nil ? 1 : 0)
            + filters.tags.count
    }

    /// 已选标签的分类名称：属于该类型题材表的显示「题材」，其余显示「标签」。
    func conditionTitle(for tag: TagFilter) -> String {
        tag.isThemeWord(for: subjectType) ? "题材" : "标签"
    }

    /// 单条标签摘要：「题材：奇幻」或「标签：京都动画」。
    func tagSummary(_ tag: TagFilter) -> String {
        "\(conditionTitle(for: tag))：\(tag.value)"
    }

    /// 单条条件完整读法：「形式：TV」「题材：奇幻」「标签：菅野洋子」「时间：1990 年代」。
    func conditionText(_ condition: ActiveCondition) -> String {
        switch condition {
        case .dimension(let dimension, let option):
            "\(dimension.displayTitle(for: subjectType))：\(option.label)"
        case .tag(let tag):
            tagSummary(tag)
        case .time:
            "时间：\(filters.airtime.airtimeReadout())"
        }
    }

    /// 固定为探索页自定义模块时的默认标题。
    var defaultPinnedShelfTitle: String {
        let labels = activeConditions().map { condition -> String in
            switch condition {
            case .dimension(_, let option):
                option.label
            case .tag(let tag):
                tag.value
            case .time:
                filters.airtime.airtimeReadout()
            }
        }
        if !labels.isEmpty {
            return combinationTitle(labels).displayTitle
        }
        return query.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - 搜索框提示与范围

/// 搜索框单行提示：`value` 为可局部截断的条件值。
public struct SearchHint: Sendable, Equatable {
    public let text: String
    public let value: String?

    public init(text: String, value: String? = nil) {
        self.text = text
        self.value = value
    }
}

public extension SearchCriteria {
    /// 生成与当前已提交筛选一致的搜索框单行提示。
    func searchHint() -> SearchHint {
        let count = activeConditionCount
        let singleDimValue: String? = if filters.dimensions.count == 1,
                                         let values = filters.dimensions.values.first,
                                         values.count == 1 {
            values.first?.label
        } else {
            nil
        }
        let singleTagValue = filters.tags.count == 1 ? filters.tags.first?.value : nil

        if count >= 2 {
            return SearchHint(text: "在 \(count) 项条件下搜索")
        }
        if let single = singleDimValue ?? singleTagValue {
            return SearchHint(text: "在「\(single)」下搜索", value: single)
        }
        if let concrete = subjectType.concreteOrNil {
            return SearchHint(text: "搜索\(concrete.displayName)")
        }
        return SearchHint(text: "搜索动画、书籍、游戏…")
    }
}

public extension SearchScope {
    /// 搜索范围菜单中的中文名称。
    var displayLabel: String {
        switch self {
        case .subjects(let type): type.displayNameOrAll
        case .character: "角色"
        case .person: "人物"
        }
    }

    /// 搜索范围菜单中的 SF Symbols 图标名。
    var symbolName: String {
        switch self {
        case .subjects(let type): type.symbolNameOrAll
        case .character: "person.crop.circle"
        case .person: "person"
        }
    }
}

public extension SearchForm {
    /// 当前整页搜索框单行提示：作品随条件与类型变化，角色/人物只显示范围名称。
    func searchHint() -> SearchHint {
        switch scope {
        case .subjects:
            applied.searchHint()
        case .character, .person:
            SearchHint(text: "搜索\(scope.displayLabel)")
        }
    }
}

// MARK: - 探索页标题、组合标题与模块样式

public extension ExploreTitle {
    /// 探索页入口与模块标题中文显示名。
    var displayTitle: String {
        switch self {
        case .dailyCalendar: "每日放送"
        case .filters: "全部筛选"
        case .ranking: "排行榜"
        case .newSeason(let month): "\(month) 月新番"
        case .catchUpSeason(let month): "\(month) 月番回顾"
        case .thisMonth(let type):
            switch type {
            case .book: "本月新刊"
            case .music: "本月新碟"
            case .game: "本月发售"
            case .real: "本月开播"
            case .anime, .unknown: "本月新作"
            }
        case .trending: "近期热门"
        case .todayOnAir: "今日放送"
        case .themeBrowse: "按题材浏览"
        case .decadeBrowse: "按年代浏览"
        case .companyBrowse(let type):
            switch type {
            case .anime: "按动画公司浏览"
            case .game: "按游戏公司浏览"
            case .book, .music, .real, .unknown: "按制作公司浏览"
            }
        case .platformBrowse: "按平台浏览"
        case .genreBrowse: "按玩法浏览"
        case .formatBrowse: "按形式浏览"
        case .regionBrowse: "按地区浏览"
        case .tokusatsu: "特摄专区"
        case .named(let name): name
        }
    }
}

public extension CombinationTitle {
    /// 多条件组合标题，超过 3 项后缀「 等」。
    var displayTitle: String {
        more ? "\(joined) 等" : joined
    }
}

public extension TileLabel {
    /// 探索页方块展示文案。
    var displayTitle: String {
        switch self {
        case .word(let word): word
        case .decade(let startYear): "\(startYear) 年代"
        case .allOf(let word): "全部\(word)"
        case .preset(_, let name): name
        }
    }
}

public extension WorkShelfStyle {
    /// 作品模块样式中文名称（竖版 3:4 封面导向媒体库模板）。
    var displayTitle: String {
        switch self {
        case .posterRow: "海报行"
        case .posterWall: "双排海报墙"
        case .featurePoster: "大海报焦点"
        case .rankingCard: "榜单策展卡"
        case .laureateCard: "桂冠合集卡"
        case .curatedHero: "策展大卡"
        case .posterCollage: "海报拼贴墙"
        }
    }

    /// 作品模块样式在模板选择器中的一行简述。
    var displaySummary: String {
        switch self {
        case .posterRow: "单排竖版海报直出画布"
        case .posterWall: "双排纯竖版封面高密度览图"
        case .featurePoster: "大尺寸竖版海报叠印评分简介"
        case .rankingCard: "桂冠排行分页卡片配浮雕位次"
        case .laureateCard: "纵深三连竖版封面配精选名录"
        case .curatedHero: "主封面氛围顶图配无缝海报抽屉"
        case .posterCollage: "三行错落竖版海报拼贴展示卡"
        }
    }
}

public extension TileDrawing {
    /// 方块模块画法中文名称（竖版 3:4 封面导向媒体库入口模板）。
    var displayTitle: String {
        switch self {
        case .cascadeWide: "斜瀑宽卡"
        case .stackedTile: "叠层方卡"
        case .coverTile: "纯封面卡"
        case .eraStrip: "年代海报行"
        case .logoPlate: "厂牌铭牌"
        }
    }

    /// 方块模块画法在模板选择器中的一行简述。
    var displaySummary: String {
        switch self {
        case .cascadeWide: "浅彩宽卡配右侧斜瀑竖版海报"
        case .stackedTile: "圆角方卡配三层纵深竖版封叠"
        case .coverTile: "无框竖版代表作大封面入口"
        case .eraStrip: "年代药丸切换直连竖版海报行"
        case .logoPlate: "官方标志与去白边纯白铭牌"
        }
    }
}
