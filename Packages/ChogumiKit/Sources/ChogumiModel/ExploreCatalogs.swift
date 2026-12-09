import Foundation

// MARK: - 探索页公司名单

public struct ExploreCompany: Sendable, Equatable, Hashable {
    public let name: String
    public let tag: String
    public let personId: Int

    public init(name: String, tag: String, personId: Int) {
        self.name = name
        self.tag = tag
        self.personId = personId
    }

    public func toCriteria(for type: SubjectType) -> SearchCriteria {
        SearchCriteria(
            subjectType: type,
            sort: .rank,
            filters: SearchFilters(tags: [.user(tag)])
        )
    }
}

private let animeCompanies: [ExploreCompany] = [
    ExploreCompany(name: "京都动画", tag: "京阿尼", personId: 2481),
    ExploreCompany(name: "MAPPA", tag: "MAPPA", personId: 7357),
    ExploreCompany(name: "ufotable", tag: "ufotable", personId: 3059),
    ExploreCompany(name: "CloverWorks", tag: "CloverWorks", personId: 32356),
    ExploreCompany(name: "WIT STUDIO", tag: "WITSTUDIO", personId: 8481),
    ExploreCompany(name: "P.A.WORKS", tag: "P.A.WORKS", personId: 5917),
    ExploreCompany(name: "SHAFT", tag: "SHAFT", personId: 2751),
    ExploreCompany(name: "BONES", tag: "BONES", personId: 44),
    ExploreCompany(name: "动画工房", tag: "动画工房", personId: 6305),
    ExploreCompany(name: "A-1 Pictures", tag: "A-1Pictures", personId: 3525),
    ExploreCompany(name: "MADHOUSE", tag: "MADHouse", personId: 603),
    ExploreCompany(name: "J.C.STAFF", tag: "J.C.STAFF", personId: 390),
    ExploreCompany(name: "SUNRISE", tag: "SUNRISE", personId: 189),
    ExploreCompany(name: "Production I.G", tag: "Production.I.G", personId: 1286),
    ExploreCompany(name: "东映动画", tag: "東映アニメーション", personId: 3045),
    ExploreCompany(name: "Studio DEEN", tag: "studiodeen", personId: 181),
    ExploreCompany(name: "Studio Pierrot", tag: "StudioPierrot", personId: 320),
    ExploreCompany(name: "SILVER LINK.", tag: "SILVERLINK.", personId: 6352),
    ExploreCompany(name: "Brain's Base", tag: "BrainsBase", personId: 3329),
    ExploreCompany(name: "WHITE FOX", tag: "WHITEFOX", personId: 7512),
    ExploreCompany(name: "david production", tag: "davidproduction", personId: 6331),
    ExploreCompany(name: "8bit", tag: "8bit", personId: 6885),
    ExploreCompany(name: "feel.", tag: "Feel.", personId: 1275),
    ExploreCompany(name: "Lerche", tag: "Lerche", personId: 8203),
    ExploreCompany(name: "TRIGGER", tag: "TRIGGER", personId: 8008),
    ExploreCompany(name: "吉卜力", tag: "吉卜力", personId: 2216),
    ExploreCompany(name: "CoMix Wave Films", tag: "CoMixWaveFilms", personId: 2153),
]

private let gameCompanies: [ExploreCompany] = [
    ExploreCompany(name: "任天堂", tag: "任天堂", personId: 6734),
    ExploreCompany(name: "CAPCOM", tag: "Capcom", personId: 471),
    ExploreCompany(name: "SQUARE ENIX", tag: "SquareEnix", personId: 497),
    ExploreCompany(name: "万代南梦宫", tag: "万代南梦宫", personId: 3502),
    ExploreCompany(name: "SEGA", tag: "SEGA", personId: 1541),
    ExploreCompany(name: "KONAMI", tag: "KONAMI", personId: 747),
    ExploreCompany(name: "索尼互动娱乐", tag: "SCE", personId: 1018),
    ExploreCompany(name: "ATLUS", tag: "ATLUS", personId: 6913),
    ExploreCompany(name: "FromSoftware", tag: "FROMSOFTWARE", personId: 7595),
    ExploreCompany(name: "光荣特库摩", tag: "KOEI", personId: 1203),
    ExploreCompany(name: "Falcom", tag: "Falcom", personId: 6792),
    ExploreCompany(name: "Game Freak", tag: "GameFreak", personId: 9043),
    ExploreCompany(name: "SNK", tag: "SNK", personId: 705),
    ExploreCompany(name: "Spike Chunsoft", tag: "Chunsoft", personId: 1947),
    ExploreCompany(name: "日本一", tag: "日本一", personId: 2924),
    ExploreCompany(name: "Ubisoft", tag: "Ubisoft", personId: 8105),
    ExploreCompany(name: "EA", tag: "EA", personId: 13930),
    ExploreCompany(name: "Bethesda", tag: "Bethesda", personId: 10310),
    ExploreCompany(name: "Valve", tag: "Valve", personId: 16323),
    ExploreCompany(name: "Rockstar", tag: "Rockstar", personId: 10302),
    ExploreCompany(name: "网易游戏", tag: "网易", personId: 28561),
    ExploreCompany(name: "KEY", tag: "key", personId: 47),
    ExploreCompany(name: "TYPE-MOON", tag: "Type-Moon", personId: 1465),
    ExploreCompany(name: "Nitro+", tag: "Nitro+", personId: 1736),
    ExploreCompany(name: "ALICESOFT", tag: "ALICESOFT", personId: 2116),
]

public func exploreCompaniesFor(type: SubjectType) -> [ExploreCompany] {
    switch type {
    case .anime: animeCompanies
    case .game: gameCompanies
    default: []
    }
}

// MARK: - 作品货架预设目录

public struct ShelfPreset: Sendable, Equatable, Hashable {
    public let type: SubjectType
    public let group: String
    public let words: [String]
    public let name: String
    public let sort: SearchSort
    public let style: WorkShelfStyle

    public init(
        type: SubjectType,
        group: String,
        words: [String],
        name: String,
        sort: SearchSort,
        style: WorkShelfStyle = .posterRow
    ) {
        self.type = type
        self.group = group
        self.words = words
        self.name = name
        self.sort = sort
        self.style = style
    }

    public var id: String {
        words.joinToStringPlus()
    }

    public var criteria: SearchCriteria {
        words.reduce(SearchCriteria(subjectType: type, sort: sort)) { current, word in
            current.pickWord(word, pick: .add)
        }
    }
}

private extension Array where Element == String {
    func joinToStringPlus() -> String {
        joined(separator: "+")
    }
}

private func p(
    _ type: SubjectType,
    _ group: String,
    _ words: String,
    name: String? = nil,
    sort: SearchSort,
    style: WorkShelfStyle = .posterRow
) -> ShelfPreset {
    ShelfPreset(
        type: type,
        group: group,
        words: words.split(separator: "+").map(String.init),
        name: name ?? words,
        sort: sort,
        style: style
    )
}

private let animePresets: [ShelfPreset] = [
    // 奇幻
    p(.anime, "奇幻", "奇幻", sort: .collects, style: .featurePoster),
    p(.anime, "奇幻", "异世界", sort: .collects),
    p(.anime, "奇幻", "奇幻+战斗", name: "奇幻战斗", sort: .collects),
    p(.anime, "奇幻", "冒险+奇幻", name: "冒险奇幻", sort: .rank),
    p(.anime, "奇幻", "异世界+转生", name: "转生异世界", sort: .collects),
    p(.anime, "奇幻", "魔法少女", sort: .rank),
    // 恋爱
    p(.anime, "恋爱", "恋爱", sort: .collects, style: .posterWall),
    p(.anime, "恋爱", "恋爱+搞笑", name: "恋爱喜剧", sort: .collects),
    p(.anime, "恋爱", "后宫", sort: .collects),
    p(.anime, "恋爱", "校园+恋爱", name: "校园恋爱", sort: .rank),
    p(.anime, "恋爱", "女性向", sort: .rank),
    // 战斗
    p(.anime, "战斗", "战斗", sort: .collects, style: .curatedHero),
    p(.anime, "战斗", "热血", sort: .collects),
    p(.anime, "战斗", "战斗+热血", name: "热血战斗", sort: .collects),
    p(.anime, "战斗", "机战", sort: .rank),
    // 校园
    p(.anime, "校园", "校园", sort: .collects),
    p(.anime, "校园", "青春", sort: .collects),
    // 日常
    p(.anime, "日常", "日常", sort: .collects, style: .laureateCard),
    p(.anime, "日常", "治愈", sort: .collects),
    p(.anime, "日常", "日常+治愈", name: "日常治愈", sort: .collects),
    p(.anime, "日常", "美食", sort: .collects),
    p(.anime, "日常", "催泪", sort: .rank),
    // 搞笑
    p(.anime, "搞笑", "搞笑", sort: .collects),
    // 剧场版
    p(.anime, "剧场版", "剧场版", sort: .rank, style: .posterCollage),
    p(.anime, "剧场版", "剧场版+原创", name: "原创剧场版", sort: .rank),
    // 科幻
    p(.anime, "科幻", "科幻", sort: .rank, style: .featurePoster),
    p(.anime, "科幻", "机战+科幻", name: "机战科幻", sort: .rank),
    // 悬疑
    p(.anime, "悬疑", "悬疑", sort: .rank),
    p(.anime, "悬疑", "推理", sort: .rank),
    p(.anime, "悬疑", "致郁", sort: .rank),
    p(.anime, "悬疑", "惊悚", sort: .rank),
    // 百合
    p(.anime, "百合", "百合", sort: .collects, style: .posterWall),
    // 运动音乐
    p(.anime, "运动音乐", "运动", sort: .collects),
    p(.anime, "运动音乐", "音乐", sort: .collects),
    p(.anime, "运动音乐", "偶像", sort: .collects),
    p(.anime, "运动音乐", "乐队", sort: .collects),
    // 国创
    p(.anime, "国创", "中国", name: "国创", sort: .trends, style: .rankingCard),
    p(.anime, "国创", "中国+玄幻", name: "国创玄幻", sort: .trends),
    p(.anime, "国创", "中国+武侠", name: "国创武侠", sort: .rank),
]

private let bookPresets: [ShelfPreset] = [
    // 少年漫画
    p(.book, "少年漫画", "漫画+少年", name: "少年漫画", sort: .collects),
    p(.book, "少年漫画", "漫画+热血", name: "热血漫画", sort: .collects),
    p(.book, "少年漫画", "漫画+战斗", name: "战斗漫画", sort: .collects),
    // 少女漫画
    p(.book, "少女漫画", "漫画+少女", name: "少女漫画", sort: .collects, style: .posterWall),
    p(.book, "少女漫画", "漫画+恋爱", name: "恋爱漫画", sort: .collects),
    // 轻小说
    p(.book, "轻小说", "轻小说", sort: .collects, style: .laureateCard),
    p(.book, "轻小说", "轻小说+转生", name: "转生轻小说", sort: .collects),
    p(.book, "轻小说", "轻小说+奇幻", name: "奇幻轻小说", sort: .rank),
    p(.book, "轻小说", "轻小说+恋爱", name: "恋爱轻小说", sort: .collects),
    // 青年漫画
    p(.book, "青年漫画", "漫画+青年", name: "青年漫画", sort: .collects),
    p(.book, "青年漫画", "漫画+猎奇", name: "猎奇漫画", sort: .rank),
    // 奇幻漫画
    p(.book, "奇幻漫画", "漫画+奇幻", name: "奇幻漫画", sort: .collects, style: .curatedHero),
    p(.book, "奇幻漫画", "漫画+科幻", name: "科幻漫画", sort: .rank),
    // 连载
    p(.book, "连载", "漫画+连载中", name: "连载中", sort: .trends),
    p(.book, "连载", "漫画+已完结", name: "已完结", sort: .rank, style: .rankingCard),
    // 推理小说
    p(.book, "推理小说", "小说+推理", name: "推理小说", sort: .rank),
    p(.book, "推理小说", "小说+悬疑", name: "悬疑小说", sort: .rank),
    // 科幻小说
    p(.book, "科幻小说", "小说+科幻", name: "科幻小说", sort: .rank),
    // 百合漫画
    p(.book, "百合漫画", "漫画+百合", name: "百合漫画", sort: .collects),
    p(.book, "百合漫画", "漫画+GL", name: "GL 漫画", sort: .collects),
    // 搞笑漫画
    p(.book, "搞笑漫画", "漫画+搞笑", name: "搞笑漫画", sort: .collects),
    p(.book, "搞笑漫画", "漫画+治愈", name: "治愈漫画", sort: .collects),
    p(.book, "搞笑漫画", "漫画+日常", name: "日常漫画", sort: .collects),
    // 国漫
    p(.book, "国漫", "漫画+中国", name: "国漫", sort: .trends),
    // 画集
    p(.book, "画集", "画集", sort: .collects, style: .posterCollage),
]

private let gamePresets: [ShelfPreset] = [
    // 角色扮演
    p(.game, "角色扮演", "RPG", name: "角色扮演", sort: .rank, style: .featurePoster),
    p(.game, "角色扮演", "JRPG", sort: .rank),
    p(.game, "角色扮演", "Nintendo Switch+RPG", name: "Switch 角色扮演", sort: .rank),
    p(.game, "角色扮演", "SRPG", name: "战棋角色扮演", sort: .rank),
    // 动作
    p(.game, "动作", "ACT", name: "动作", sort: .collects),
    p(.game, "动作", "ARPG", name: "动作角色扮演", sort: .collects),
    p(.game, "动作", "魂系", sort: .collects),
    p(.game, "动作", "PS5+ACT", name: "PS5 动作", sort: .collects),
    // 文字冒险
    p(.game, "文字冒险", "AVG", name: "文字冒险", sort: .rank),
    p(.game, "文字冒险", "AVG+悬疑", name: "悬疑冒险", sort: .rank),
    p(.game, "文字冒险", "推理", sort: .rank),
    // Galgame
    p(.game, "Galgame", "Galgame", sort: .rank, style: .laureateCard),
    p(.game, "Galgame", "纯爱", sort: .collects),
    p(.game, "Galgame", "百合", sort: .collects),
    p(.game, "Galgame", "VN", name: "视觉小说", sort: .rank),
    // 独立游戏
    p(.game, "独立游戏", "独立游戏", sort: .collects, style: .posterWall),
    p(.game, "独立游戏", "Roguelike", sort: .rank),
    p(.game, "独立游戏", "开放世界", sort: .collects),
    // 解谜
    p(.game, "解谜", "解谜", sort: .rank),
    p(.game, "解谜", "PUZ", name: "益智", sort: .collects),
    // 格斗
    p(.game, "格斗", "FTG", name: "格斗", sort: .collects),
    // 射击
    p(.game, "射击", "FPS", name: "射击", sort: .collects),
    p(.game, "射击", "STG", name: "弹幕射击", sort: .rank),
    p(.game, "射击", "TPS", name: "第三人称射击", sort: .collects),
    // 策略
    p(.game, "策略", "SLG", name: "策略", sort: .rank),
    p(.game, "策略", "战棋", sort: .rank),
    // 恐怖
    p(.game, "恐怖", "恐怖", sort: .rank),
    // 音游
    p(.game, "音游", "MUG", name: "音游", sort: .collects),
    // 模拟
    p(.game, "模拟", "SIM", name: "模拟", sort: .collects),
    p(.game, "模拟", "休闲", sort: .collects),
    // 竞速与体育
    p(.game, "竞速与体育", "RAC", name: "竞速", sort: .collects),
    p(.game, "竞速与体育", "SPG", name: "体育", sort: .collects),
    // 国产
    p(.game, "国产", "国产", sort: .collects),
]

private let musicPresets: [ShelfPreset] = [
    // 主题曲
    p(.music, "主题曲", "OP", name: "片头曲", sort: .collects),
    p(.music, "主题曲", "ED", name: "片尾曲", sort: .collects),
    p(.music, "主题曲", "角色歌", sort: .collects),
    // 原声
    p(.music, "原声", "OST", name: "原声", sort: .collects, style: .curatedHero),
    p(.music, "原声", "OST+动画", name: "动画原声", sort: .collects),
    p(.music, "原声", "OST+电影", name: "电影原声", sort: .rank),
    p(.music, "原声", "OST+电视剧", name: "剧集原声", sort: .rank),
    // 游戏音乐
    p(.music, "游戏音乐", "游戏", name: "游戏音乐", sort: .collects),
    p(.music, "游戏音乐", "OST+游戏", name: "游戏原声", sort: .collects),
    p(.music, "游戏音乐", "Arrange", name: "改编", sort: .rank),
    // Galgame 音乐
    p(.music, "Galgame 音乐", "galgame", name: "Galgame 音乐", sort: .collects),
    // Vocaloid
    p(.music, "Vocaloid", "Vocaloid", sort: .trends, style: .posterCollage),
    // 同人音乐
    p(.music, "同人音乐", "同人音乐", sort: .collects),
    p(.music, "同人音乐", "東方+同人音乐", name: "东方同人", sort: .collects),
    // 广播剧
    p(.music, "广播剧", "Drama", name: "广播剧", sort: .collects),
    p(.music, "广播剧", "Radio", name: "广播", sort: .date),
    // 风格
    p(.music, "风格", "摇滚", sort: .collects),
]

private let realPresets: [ShelfPreset] = [
    // 日剧
    p(.real, "日剧", "电视剧+日本", name: "日剧", sort: .collects),
    p(.real, "日剧", "电视剧+日本+悬疑", name: "日本悬疑剧", sort: .collects),
    // 美剧
    p(.real, "美剧", "电视剧+美国", name: "美剧", sort: .collects),
    p(.real, "美剧", "情景喜剧", sort: .collects),
    p(.real, "美剧", "电视剧+犯罪", name: "犯罪剧", sort: .rank),
    // 欧美电影
    p(.real, "欧美电影", "电影+欧美", name: "欧美电影", sort: .collects, style: .featurePoster),
    p(.real, "欧美电影", "电影+动作", name: "动作片", sort: .collects),
    p(.real, "欧美电影", "电影+科幻", name: "科幻片", sort: .rank),
    p(.real, "欧美电影", "超级英雄", sort: .collects),
    // 日本电影
    p(.real, "日本电影", "电影+日本", name: "日本电影", sort: .rank, style: .posterCollage),
    // 特摄
    p(.real, "特摄", "特摄", sort: .collects, style: .curatedHero),
    p(.real, "特摄", "假面骑士", sort: .collects),
    p(.real, "特摄", "超级战队", sort: .collects),
    p(.real, "特摄", "奥特曼", sort: .collects),
    // 英剧
    p(.real, "英剧", "电视剧+英国", name: "英剧", sort: .rank),
    // 华语
    p(.real, "华语", "华语", sort: .collects),
    p(.real, "华语", "电视剧+华语+古装", name: "古装剧", sort: .rank),
    // 韩剧
    p(.real, "韩剧", "电视剧+韩国", name: "韩剧", sort: .collects),
    p(.real, "韩剧", "电视剧+韩国+爱情", name: "韩国爱情剧", sort: .collects),
    // 纪录综艺
    p(.real, "纪录综艺", "纪录片", sort: .rank),
    p(.real, "纪录综艺", "综艺", sort: .trends),
]

public func shelfPresetsFor(type: SubjectType) -> [ShelfPreset] {
    switch type.concreteOrNil {
    case .anime: animePresets
    case .book: bookPresets
    case .game: gamePresets
    case .music: musicPresets
    case .real: realPresets
    case .unknown, nil: []
    }
}

public func shelfPresetOf(type: SubjectType, id: String) -> ShelfPreset? {
    shelfPresetsFor(type: type).first { $0.id == id }
}

// MARK: - 方块货架候选池

private let defaultTileCounts: [TileSet: Int] = [
    .theme: 10,
    .genre: 12,
]

private let tileAbbr: [String: String] = [
    "Nintendo Switch": "NS",
    "Xbox Series X/S": "XSX",
]

private let themeTileExclude: [SubjectType: Set<String>] = [
    .book: ["异世界"],
    .real: ["特摄"],
]

private let gameGenreTileWords = [
    "RPG", "ACT", "AVG", "SLG", "FTG", "STG", "FPS", "PUZ", "SIM", "RAC", "SPG", "Roguelike",
    "ARPG", "SRPG", "TPS", "MUG", "VN", "休闲",
]

private let musicFormatTileWords = ["OST", "OP", "ED", "精选集", "Vocaloid", "同人音乐", "IN", "单曲"]
private let realFormatTileWords = ["电视剧", "电影", "演出", "综艺"]
private let realRegionTileWords = ["日本", "美国", "韩国", "华语", "英国", "中国香港"]

private let shortDecadeStartYears = [2020, 2010, 2000, 1990, 1980]
private let fullDecadeStartYears = [2020, 2010, 2000, 1990, 1980, 1970]

private func wordTile(type: SubjectType, word: String, label: TileLabel? = nil) -> ExploreTile {
    let criteria = SearchCriteria(subjectType: type, sort: .collects).pickWord(word, pick: .add)
    let subtitle = shelfPresetOf(type: type, id: word)?.name
    return ExploreTile(
        label: label ?? .word(word),
        big: tileAbbr[word] ?? word,
        criteria: criteria,
        subtitle: subtitle == word ? nil : subtitle
    )
}

private func decadeAbbr(startYear: Int) -> String {
    let twoDigit = startYear % 100
    let padded = twoDigit < 10 ? "0\(twoDigit)" : "\(twoDigit)"
    return "\(padded)s"
}

private func companyAbbr(_ name: String) -> String {
    String(name.filter { $0.isLetter || $0.isNumber }.prefix(2))
}

private func decadeTiles(for type: SubjectType) -> [ExploreTile] {
    guard let concrete = type.concreteOrNil else { return [] }
    let starts: [Int] = switch concrete {
    case .game, .music: shortDecadeStartYears
    default: fullDecadeStartYears
    }
    return starts.map { start in
        ExploreTile(
            label: .decade(startYear: start),
            big: decadeAbbr(startYear: start),
            criteria: SearchCriteria(
                subjectType: concrete,
                sort: .rank,
                filters: SearchFilters(airtime: SearchAirtime(startYear: start, endYear: start + 9))
            )
        )
    }
}

public func tileCandidates(type: SubjectType, source: TileShelfSource) -> [ExploreTile] {
    switch source {
    case .custom:
        return shelfPresetsFor(type: type).map { preset in
            ExploreTile(
                label: .preset(id: preset.id, name: preset.name),
                big: tileAbbr[preset.name] ?? preset.name,
                criteria: preset.criteria
            )
        }
    case .fixed(let tileSet):
        switch tileSet {
        case .theme:
            let excluded = themeTileExclude[type] ?? []
            return themeWordsFor(type)
                .filter { !excluded.contains($0) }
                .map { wordTile(type: type, word: $0) }
        case .decade:
            return decadeTiles(for: type)
        case .company:
            return exploreCompaniesFor(type: type).map { company in
                ExploreTile(
                    label: .word(company.name),
                    big: companyAbbr(company.name),
                    criteria: company.toCriteria(for: type),
                    logo: .company(personId: company.personId)
                )
            }
        case .tokusatsu:
            guard type == .real else { return [] }
            let lead = wordTile(type: type, word: "特摄", label: .allOf("特摄"))
            let rest = ["假面骑士", "超级战队", "奥特曼"].map { wordTile(type: type, word: $0) }
            return [lead] + rest
        case .platform:
            guard type == .game else { return [] }
            return GamePlatform.allCases.map { platform in
                let base = wordTile(type: type, word: platform.word)
                return ExploreTile(
                    label: base.label,
                    big: base.big,
                    criteria: base.criteria,
                    logo: .platform(platform),
                    subtitle: base.subtitle
                )
            }
        case .genre:
            let words = type == .game ? gameGenreTileWords : []
            return words.map { wordTile(type: type, word: $0) }
        case .format:
            let words: [String] = switch type {
            case .music: musicFormatTileWords
            case .real: realFormatTileWords
            default: []
            }
            return words.map { wordTile(type: type, word: $0) }
        case .region:
            let words = type == .real ? realRegionTileWords : []
            return words.map { wordTile(type: type, word: $0) }
        }
    }
}

public func defaultTileKeys(type: SubjectType, source: TileShelfSource) -> [String] {
    switch source {
    case .custom:
        return []
    case .fixed(let tileSet):
        let candidates = tileCandidates(type: type, source: source)
        let limited = defaultTileCounts[tileSet].map { Array(candidates.prefix($0)) } ?? candidates
        return limited.map(\.label.key)
    }
}

public func tilesOf(
    type: SubjectType,
    source: TileShelfSource,
    keys: [String]?
) -> [ExploreTile] {
    let candidates = tileCandidates(type: type, source: source)
    let chosen = keys ?? defaultTileKeys(type: type, source: source)
    if source == .fixed(.decade) {
        let chosenSet = Set(chosen)
        return candidates.filter { chosenSet.contains($0.label.key) }
    }
    let byKey = Dictionary(uniqueKeysWithValues: candidates.map { ($0.label.key, $0) })
    var seen = Set<String>()
    return chosen.compactMap { key in
        guard seen.insert(key).inserted else { return nil }
        return byKey[key]
    }
}
