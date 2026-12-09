import Foundation

/// 哪个维度归入「题材区」。
public func themeDimensionFor(_ type: SubjectType?) -> SearchDimension? {
    switch type {
    case .anime: .genre
    case .book: .theme
    case .real: .theme
    case .game, .music, .unknown, nil: nil
    }
}

private let themeExtraByType: [SubjectType: [String]] = [
    .anime: ["异世界", "治愈", "热血", "青春", "致郁", "催泪", "群像", "乐队", "偶像", "魔法少女", "转生", "女主控"],
    .book: ["治愈", "热血", "致郁", "群像", "转生", "恶役千金"],
    .game: ["纯爱", "百合", "解谜", "推理", "恐怖", "开放世界", "魂系", "科幻", "奇幻", "悬疑"],
    .music: [],
    .real: [],
]

private let themeOrderByType: [SubjectType: [String]] = [
    .anime: [
        "恋爱", "校园", "奇幻", "战斗", "日常", "异世界", "科幻", "喜剧", "百合", "治愈", "热血", "青春",
        "悬疑", "后宫", "运动", "音乐", "萌系", "冒险", "致郁", "催泪", "群像", "乐队", "偶像", "魔法少女",
        "转生", "机战", "推理", "惊悚", "恐怖", "耽美", "穿越", "玄幻", "乙女", "历史", "剧情", "武侠",
        "美食", "职场", "女主控",
    ],
    .book: [
        "恋爱", "校园", "奇幻", "异世界", "战斗", "日常", "百合", "推理", "悬疑", "科幻", "治愈", "热血",
        "转生", "恶役千金", "搞笑", "后宫",
    ],
]

/// 题材区全部词：题材维度取值与精选常用标签合并并按规定顺序排列。
public func themeWordsFor(_ type: SubjectType?) -> [String] {
    guard let type = type.concreteOrNil else { return [] }
    let dictionaryWords: [String]
    if let dimension = themeDimensionFor(type) {
        dictionaryWords = searchDimensionsFor(type)
            .first(where: { $0.dimension == dimension })?
            .options.map(\.label) ?? []
    } else {
        dictionaryWords = []
    }
    let words = dictionaryWords + (themeExtraByType[type] ?? [])
    let wordSet = Set(words)
    let order = themeOrderByType[type] ?? []
    let orderSet = Set(order)
    return order.filter { wordSet.contains($0) } + words.filter { !orderSet.contains($0) }
}

/// 词输入在当前类型下的唯一解析结果。
public enum TagInputResolution: Sendable, Equatable {
    case dimension(SearchDimension, SearchDimensionOption)
    case userTag(String)
}

/// 将用户输入或点选的词解析为维度取值或自由用户标签（先比 `label`，再比 `metaTag`）。
public func resolveTagInput(type: SubjectType?, text: String) -> TagInputResolution? {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    let groups = searchDimensionsFor(type)
    for group in groups {
        if let option = group.options.first(where: { $0.label == trimmed }) {
            return .dimension(group.dimension, option)
        }
    }
    for group in groups {
        if let option = group.options.first(where: { $0.metaTag == trimmed }) {
            return .dimension(group.dimension, option)
        }
    }
    return .userTag(trimmed)
}

/// 选词交互模式：`toggle` 为点选切换（可取消），`add` 为只加不减（搜索建议/回车）。
public enum WordPick: Sendable, Equatable {
    case toggle
    case add
}
