import Foundation

/// 分类浏览维度（顺序与主站网页 `bangumi.tv/<type>/browser` 一致）。
public enum SearchDimension: String, Codable, Sendable, Equatable, Hashable, CaseIterable {
    case category
    case series
    case platform
    case source
    case genre
    case theme
    case region
    case audience
    case contentRating
    case publicationStatus

    public var presetKeyName: String {
        switch self {
        case .category: "CATEGORY"
        case .series: "SERIES"
        case .platform: "PLATFORM"
        case .source: "SOURCE"
        case .genre: "GENRE"
        case .theme: "THEME"
        case .region: "REGION"
        case .audience: "AUDIENCE"
        case .contentRating: "CONTENT_RATING"
        case .publicationStatus: "PUBLICATION_STATUS"
        }
    }
}

public enum DimensionSelectionMode: Sendable, Equatable {
    case single
    case multi
}

/// 维度取值：`label` 为网页展示文字，`metaTag` 为实际请求时的公共标签值。
public struct SearchDimensionOption: Codable, Sendable, Equatable, Hashable {
    public let label: String
    public let metaTag: String

    public init(label: String, metaTag: String? = nil) {
        self.label = label
        self.metaTag = metaTag ?? label
    }
}

public struct SearchDimensionGroup: Sendable, Equatable {
    public let dimension: SearchDimension
    public let options: [SearchDimensionOption]

    public init(dimension: SearchDimension, options: [SearchDimensionOption]) {
        self.dimension = dimension
        self.options = options
    }
}

private func opt(_ label: String, _ metaTag: String? = nil) -> SearchDimensionOption {
    SearchDimensionOption(label: label, metaTag: metaTag)
}

private func group(_ dimension: SearchDimension, _ options: [SearchDimensionOption]) -> SearchDimensionGroup {
    SearchDimensionGroup(dimension: dimension, options: options)
}

/// 各条目类型实测命中的分类维度词典。
public enum SearchDimensionDictionary {
    public static let anime: [SearchDimensionGroup] = [
        group(.category, [
            opt("TV"), opt("WEB"), opt("OVA"), opt("剧场版"), opt("动态漫画"),
        ]),
        group(.source, [
            opt("原创"), opt("漫画改"), opt("游戏改"), opt("小说改"), opt("动画改"), opt("影视改"),
        ]),
        group(.genre, [
            opt("科幻"), opt("喜剧"), opt("同人"), opt("百合"), opt("校园"), opt("惊悚"), opt("后宫"), opt("机战"), opt("悬疑"), opt("恋爱"), opt("奇幻"),
            opt("推理"), opt("运动"), opt("耽美"), opt("音乐"), opt("战斗"), opt("冒险"), opt("萌系"), opt("穿越"), opt("玄幻"), opt("乙女"), opt("恐怖"),
            opt("历史"), opt("日常"), opt("剧情"), opt("武侠"), opt("短片集"), opt("美食"), opt("职场"),
        ]),
        group(.region, [
            opt("日本"), opt("欧美"), opt("中国"), opt("美国"), opt("韩国"), opt("法国"), opt("英国"), opt("中国香港", "香港"), opt("俄罗斯"), opt("苏联"),
            opt("捷克"), opt("中国台湾", "台湾"), opt("马来西亚"),
        ]),
        group(.audience, [
            opt("BL"), opt("GL"), opt("子供向"), opt("女性向"), opt("少女向"), opt("少年向"), opt("青年向"), opt("无cp"),
        ]),
    ]

    public static let book: [SearchDimensionGroup] = [
        group(.category, [
            opt("漫画"), opt("小说"), opt("画集"), opt("绘本"), opt("公式书"),
        ]),
        group(.series, [
            opt("系列"), opt("单行本"),
        ]),
        group(.source, [
            opt("游戏改"), opt("原创"), opt("小说改"), opt("动画改"), opt("漫画改"), opt("影视改"),
        ]),
        group(.theme, [
            opt("推理"), opt("后宫"), opt("科幻"), opt("百合"), opt("恐怖"), opt("恋爱"), opt("音乐"), opt("爱情"), opt("校园"), opt("穿越"), opt("战斗"),
            opt("运动"), opt("游戏"), opt("武侠"), opt("现实"), opt("奇幻"), opt("惊悚"), opt("搞笑"), opt("日常"), opt("悬疑"), opt("剧情"), opt("冒险"),
            opt("异世界"), opt("历史"), opt("军事"), opt("乙女"), opt("美食"), opt("职场"), opt("玄幻"), opt("机战"), opt("都市"), opt("仙侠"), opt("无限"),
        ]),
        group(.audience, [
            opt("少年"), opt("少女"), opt("青年"), opt("BL"), opt("一般向"), opt("名著"), opt("儿童"), opt("女性"), opt("TL"), opt("无cp"),
        ]),
        group(.region, [
            opt("日本"), opt("中国"), opt("韩国"), opt("中国台湾", "台湾"), opt("美国"), opt("法国"), opt("泰国"), opt("中国香港", "香港"), opt("马来西亚"),
        ]),
        group(.publicationStatus, [
            opt("已完结"), opt("连载中"), opt("停载"),
        ]),
    ]

    public static let game: [SearchDimensionGroup] = [
        group(.category, [
            opt("游戏"), opt("扩展包"), opt("软件"), opt("桌游"),
        ]),
        group(.platform, [
            opt("PC"), opt("Web"), opt("Windows"), opt("Mac"), opt("Linux"), opt("PS5"), opt("Xbox Series X/S", "XSX"),
            opt("Nintendo Switch", "NS"), opt("Nintendo Switch 2", "NS2"), opt("Android"), opt("VR"), opt("PSVR2"),
            opt("街机"), opt("Xbox One", "XboxOne"), opt("Xbox"), opt("Xbox 360", "Xbox360"), opt("Wii"), opt("Wii U", "WiiU"),
            opt("NDS"), opt("FC"), opt("GBA"), opt("3DS"), opt("GBC"), opt("GB"), opt("N64"), opt("NGC"), opt("SFC"), opt("PS4"),
            opt("PSVR"), opt("PS3"), opt("PSP"), opt("PS2"), opt("PS"), opt("Dreamcast", "DC"), opt("MD"),
            opt("Sega Saturn", "SS"), opt("DOS"), opt("PCE"), opt("Apple II", "AppleII"), opt("Amiga"), opt("PC98"),
            opt("X68000"), opt("PC88"), opt("Symbian"),
        ]),
        group(.genre, [
            opt("AAVG"), opt("ACT"), opt("ADV"), opt("ARPG"), opt("AVG"), opt("CCG"), opt("CRPG"), opt("DBG"), opt("DRPG"), opt("EDU"),
            opt("FPS"), opt("FTG"), opt("Fly"), opt("Horror"), opt("JRPG"), opt("MMORPG"), opt("MOBA"), opt("MUG"), opt("PUZ"),
            opt("Platform"), opt("RAC"), opt("RPG"), opt("RTS"), opt("RTT"), opt("Rhythm"), opt("Roguelike"), opt("SIM"), opt("SLG"),
            opt("SPG"), opt("SRPG"), opt("STG"), opt("Sandbox"), opt("Strategy"), opt("Survival"), opt("TAB"), opt("TBS"),
            opt("TBT"), opt("TCG"), opt("TPS"), opt("VN"), opt("休闲"),
        ]),
        group(.audience, [
            opt("同人"), opt("BL"), opt("乙女"), opt("GL"),
        ]),
        group(.contentRating, [
            opt("全年龄"), opt("R18"),
        ]),
    ]

    public static let music: [SearchDimensionGroup] = [
        group(.genre, [
            opt("OST"), opt("同人音乐"), opt("ED"), opt("OP"), opt("角色歌"), opt("Vocaloid"), opt("Drama"), opt("Remix"), opt("IN"),
            opt("印象曲"), opt("VOCAL"), opt("Radio"), opt("Arrange"), opt("单曲"), opt("精选集"), opt("TM"), opt("朗读剧"), opt("艺人专辑"),
        ]),
        group(.source, [
            opt("动画"), opt("游戏"), opt("原创"), opt("电影"), opt("小说"), opt("电视剧"), opt("漫画"), opt("有声作品"),
        ]),
        group(.audience, [
            opt("BL"), opt("乙女"), opt("TL"),
        ]),
    ]

    public static let real: [SearchDimensionGroup] = [
        group(.category, [
            opt("电视剧"), opt("电影"), opt("演出"), opt("综艺"),
        ]),
        group(.theme, [
            opt("犯罪"), opt("悬疑"), opt("推理"), opt("喜剧"), opt("爱情"), opt("特摄"), opt("科幻"), opt("音乐"), opt("校园"), opt("美食"), opt("奇幻"),
            opt("动作"), opt("家庭"), opt("战争"), opt("玄幻"), opt("西部"), opt("歌舞"), opt("历史"), opt("传记"), opt("剧情"), opt("纪录片"), opt("恐怖"),
            opt("惊悚"), opt("职场"), opt("武侠"), opt("古装"), opt("布袋戏"), opt("灾难"), opt("冒险"), opt("少儿"), opt("运动"), opt("同性"), opt("选集剧"),
        ]),
        group(.region, [
            opt("日本"), opt("欧美"), opt("美国"), opt("中国"), opt("华语"), opt("英国"), opt("韩国"), opt("中国香港", "香港"), opt("中国台湾", "台湾"),
            opt("加拿大"), opt("法国"), opt("意大利"), opt("泰国"), opt("俄罗斯"), opt("新西兰"),
        ]),
    ]
}

/// 条目类型对应的可用维度组（`nil` 或 `.unknown` 为空）。
public func searchDimensionsFor(_ type: SubjectType?) -> [SearchDimensionGroup] {
    switch type {
    case .anime: SearchDimensionDictionary.anime
    case .book: SearchDimensionDictionary.book
    case .game: SearchDimensionDictionary.game
    case .music: SearchDimensionDictionary.music
    case .real: SearchDimensionDictionary.real
    case .unknown, nil: []
    }
}

/// 维度在指定条目类型下是单选还是多选。
public func dimensionSelectionMode(type: SubjectType?, dimension: SearchDimension) -> DimensionSelectionMode {
    switch dimension {
    case .category, .series, .publicationStatus, .audience, .contentRating:
        .single
    case .source:
        type == .music ? .multi : .single
    case .platform, .genre, .theme:
        .multi
    case .region:
        type == .book ? .single : .multi
    }
}

/// 将已选维度映射为请求用的 `meta_tags`（严格按当前类型词典的维度与取值顺序输出）。
public func dimensionMetaTags(
    type: SubjectType?,
    selections: [SearchDimension: [SearchDimensionOption]]
) -> [String] {
    searchDimensionsFor(type).flatMap { group in
        let chosen = Set(selections[group.dimension] ?? [])
        return group.options.filter { chosen.contains($0) }.map(\.metaTag)
    }
}

/// 按请求用的 `metaTag` 反查所属维度与选项。
public func searchDimensionOptionFor(
    type: SubjectType?,
    metaTag: String
) -> (dimension: SearchDimension, option: SearchDimensionOption)? {
    for group in searchDimensionsFor(type) {
        if let match = group.options.first(where: { $0.metaTag == metaTag }) {
            return (group.dimension, match)
        }
    }
    return nil
}

/// 校验维度选择是否完全落入当前类型词典且单选维度不超过 1 项。
public func dimensionSelectionsValid(
    type: SubjectType?,
    selections: [SearchDimension: [SearchDimensionOption]]
) -> Bool {
    let groups = Dictionary(uniqueKeysWithValues: searchDimensionsFor(type).map { ($0.dimension, $0.options) })
    for (dimension, options) in selections {
        guard let dictionary = groups[dimension] else {
            return false
        }
        var seen = Set<SearchDimensionOption>()
        for option in options {
            if !seen.insert(option).inserted || !dictionary.contains(option) {
                return false
            }
        }
        if dimensionSelectionMode(type: type, dimension: dimension) == .single, options.count > 1 {
            return false
        }
    }
    return true
}
