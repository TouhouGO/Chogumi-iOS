import Foundation

/// 探索页货架标题语义（无 UI 资源依赖）。
public enum ExploreTitle: Sendable, Equatable, Hashable {
    case dailyCalendar
    case filters
    case ranking
    case newSeason(month: Int)
    case catchUpSeason(month: Int)
    case thisMonth(SubjectType)
    case trending
    case todayOnAir
    case themeBrowse
    case decadeBrowse
    case companyBrowse(SubjectType)
    case platformBrowse
    case genreBrowse
    case formatBrowse
    case regionBrowse
    case tokusatsu
    case named(String)
}

/// 探索页固定快捷入口。
public enum ExploreEntry: Sendable, Equatable, Hashable {
    case calendar
    case openFilters(SearchCriteria)
    case search(title: ExploreTitle, criteria: SearchCriteria)

    public var title: ExploreTitle {
        switch self {
        case .calendar: .dailyCalendar
        case .openFilters: .filters
        case .search(let title, _): title
        }
    }
}

public enum TileLabel: Sendable, Equatable, Hashable {
    case word(String)
    case decade(startYear: Int)
    case allOf(String)
    case preset(id: String, name: String)

    public var key: String {
        switch self {
        case .word(let word): "word:\(word)"
        case .decade(let startYear): "decade:\(startYear)"
        case .allOf(let word): "all:\(word)"
        case .preset(let id, _): "preset:\(id)"
        }
    }
}

public enum GamePlatform: String, Codable, Sendable, Equatable, Hashable, CaseIterable {
    case `switch` = "SWITCH"
    case ps5 = "PS5"
    case pc = "PC"
    case xboxSeries = "XBOX_SERIES"
    case android = "ANDROID"

    public var word: String {
        switch self {
        case .switch: "Nintendo Switch"
        case .ps5: "PS5"
        case .pc: "PC"
        case .xboxSeries: "Xbox Series X/S"
        case .android: "Android"
        }
    }
}

public enum TileLogo: Sendable, Equatable, Hashable {
    case company(personId: Int)
    case platform(GamePlatform)
}

public struct ExploreTile: Sendable, Equatable, Hashable {
    public let label: TileLabel
    public let big: String
    public let criteria: SearchCriteria
    public let logo: TileLogo?
    public let subtitle: String?

    public init(
        label: TileLabel,
        big: String,
        criteria: SearchCriteria,
        logo: TileLogo? = nil,
        subtitle: String? = nil
    ) {
        self.label = label
        self.big = big
        self.criteria = criteria
        self.logo = logo
        self.subtitle = subtitle
    }
}

public enum WorkShelfContent: Sendable, Equatable, Hashable {
    case search(SearchCriteria)
    case todayOnAir
}

/// 探索页作品模块媒体库展示样式（竖版 3:4 封面导向，支持旧版持久化值无损迁移解码）。
public enum WorkShelfStyle: String, Codable, Sendable, Equatable, Hashable, CaseIterable {
    case posterRow = "POSTER_ROW"
    case posterWall = "POSTER_WALL"
    case featurePoster = "FEATURE_POSTER"
    case rankingCard = "RANKING_CARD"
    case laureateCard = "LAUREATE_CARD"
    case curatedHero = "CURATED_HERO"
    case posterCollage = "POSTER_COLLAGE"

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        if let direct = Self(rawValue: raw) {
            self = direct
            return
        }
        switch raw {
        case "FOCUS":
            self = .featurePoster
        case "CHART":
            self = .rankingCard
        case "BENTO":
            self = .curatedHero
        case "DECK", "SPINE":
            self = .laureateCard
        case "COVER_FLOW", "TIMELINE":
            self = .posterCollage
        default:
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Unknown WorkShelfStyle raw value: \(raw)"
            )
        }
    }
}

public enum TileNeed: Sendable, Equatable, Hashable {
    case works
    case logo
}

/// 探索页分类入口模块媒体库呈现方式（竖版 3:4 封面导向，支持旧版持久化值无损迁移解码）。
public enum TileDrawing: String, Codable, Sendable, Equatable, Hashable, CaseIterable {
    case cascadeWide = "CASCADE_WIDE"
    case stackedTile = "STACKED_TILE"
    case coverTile = "COVER_TILE"
    case eraStrip = "ERA_STRIP"
    case logoPlate = "LOGO_PLATE"

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        if let direct = Self(rawValue: raw) {
            self = direct
            return
        }
        switch raw {
        case "STACK":
            self = .cascadeWide
        case "COLOR":
            self = .stackedTile
        case "COVER":
            self = .coverTile
        case "RULER":
            self = .eraStrip
        case "LOGO":
            self = .logoPlate
        default:
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Unknown TileDrawing raw value: \(raw)"
            )
        }
    }

    public var needs: TileNeed {
        switch self {
        case .cascadeWide, .stackedTile, .coverTile, .eraStrip: .works
        case .logoPlate: .logo
        }
    }
}

public enum FixedWorkShelf: String, Codable, Sendable, Equatable, Hashable, CaseIterable {
    case todayOnAir = "TODAY_ON_AIR"
    case ranking = "RANKING"
    case catchUpSeason = "CATCH_UP_SEASON"

    public var defaultStyle: WorkShelfStyle {
        switch self {
        case .todayOnAir, .catchUpSeason: .posterRow
        case .ranking: .rankingCard
        }
    }

    public func isAvailable(for type: SubjectType) -> Bool {
        switch self {
        case .ranking:
            type.concreteOrNil != nil
        case .todayOnAir, .catchUpSeason:
            type == .anime
        }
    }
}

public enum TileSet: String, Codable, Sendable, Equatable, Hashable, CaseIterable {
    case theme = "THEME"
    case decade = "DECADE"
    case company = "COMPANY"
    case platform = "PLATFORM"
    case genre = "GENRE"
    case format = "FORMAT"
    case region = "REGION"
    case tokusatsu = "TOKUSATSU"

    public var defaultDrawing: TileDrawing {
        switch self {
        case .theme, .region: .cascadeWide
        case .decade: .eraStrip
        case .company, .platform: .logoPlate
        case .genre: .stackedTile
        case .format, .tokusatsu: .coverTile
        }
    }

    public func title(for type: SubjectType) -> ExploreTitle {
        switch self {
        case .theme: .themeBrowse
        case .decade: .decadeBrowse
        case .company: .companyBrowse(type)
        case .platform: .platformBrowse
        case .genre: .genreBrowse
        case .format: .formatBrowse
        case .region: .regionBrowse
        case .tokusatsu: .tokusatsu
        }
    }
}

public enum WorkShelfSource: Codable, Sendable, Equatable, Hashable {
    case fixed(FixedWorkShelf)
    case preset(presetId: String, sort: SearchSort, name: String?)
    case custom(criteria: SearchCriteria, name: String)

    private enum CodingKeys: String, CodingKey {
        case type, shelf, presetId, sort, name, criteria
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)
        switch type {
        case "fixed":
            self = .fixed(try container.decode(FixedWorkShelf.self, forKey: .shelf))
        case "preset":
            self = .preset(
                presetId: try container.decode(String.self, forKey: .presetId),
                sort: try container.decode(SearchSort.self, forKey: .sort),
                name: try container.decodeIfPresent(String.self, forKey: .name)
            )
        case "custom":
            self = .custom(
                criteria: try container.decode(SearchCriteria.self, forKey: .criteria),
                name: try container.decode(String.self, forKey: .name)
            )
        default:
            throw DecodingError.dataCorruptedError(
                forKey: .type,
                in: container,
                debugDescription: "Unknown WorkShelfSource type: \(type)"
            )
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .fixed(let shelf):
            try container.encode("fixed", forKey: .type)
            try container.encode(shelf, forKey: .shelf)
        case .preset(let presetId, let sort, let name):
            try container.encode("preset", forKey: .type)
            try container.encode(presetId, forKey: .presetId)
            try container.encode(sort, forKey: .sort)
            try container.encodeIfPresent(name, forKey: .name)
        case .custom(let criteria, let name):
            try container.encode("custom", forKey: .type)
            try container.encode(criteria, forKey: .criteria)
            try container.encode(name, forKey: .name)
        }
    }

    public func kept(by type: SubjectType, criteria: SearchCriteria) -> ShelfPreset? {
        guard case .preset(let presetId, _, _) = self,
              let preset = shelfPresetOf(type: type, id: presetId) else {
            return nil
        }
        var adjusted = preset.criteria
        adjusted.sort = criteria.sort
        return adjusted.presetKey() == criteria.presetKey() ? preset : nil
    }
}

public struct WorkShelfEntry: Sendable, Equatable, Hashable {
    public let id: String
    public let source: WorkShelfSource
    public let style: WorkShelfStyle
    public let hidden: Bool

    public init(id: String, source: WorkShelfSource, style: WorkShelfStyle, hidden: Bool = false) {
        self.id = id
        self.source = source
        self.style = style
        self.hidden = hidden
    }
}

public enum TileShelfSource: Codable, Sendable, Equatable, Hashable {
    case fixed(TileSet)
    case custom(name: String)

    private enum CodingKeys: String, CodingKey {
        case type, set, name
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)
        switch type {
        case "fixed":
            self = .fixed(try container.decode(TileSet.self, forKey: .set))
        case "custom":
            self = .custom(name: try container.decode(String.self, forKey: .name))
        default:
            throw DecodingError.dataCorruptedError(
                forKey: .type,
                in: container,
                debugDescription: "Unknown TileShelfSource type: \(type)"
            )
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .fixed(let set):
            try container.encode("fixed", forKey: .type)
            try container.encode(set, forKey: .set)
        case .custom(let name):
            try container.encode("custom", forKey: .type)
            try container.encode(name, forKey: .name)
        }
    }
}

public struct TileShelfEntry: Sendable, Equatable, Hashable {
    public let id: String
    public let source: TileShelfSource
    public let tileKeys: [String]?
    public let drawing: TileDrawing
    public let hidden: Bool

    public init(
        id: String,
        source: TileShelfSource,
        tileKeys: [String]?,
        drawing: TileDrawing,
        hidden: Bool = false
    ) {
        self.id = id
        self.source = source
        self.tileKeys = tileKeys
        self.drawing = drawing
        self.hidden = hidden
    }
}

/// 探索页货架持久化布局项。
public enum ShelfEntry: Codable, Sendable, Equatable, Hashable {
    case works(WorkShelfEntry)
    case tiles(TileShelfEntry)

    public var id: String {
        switch self {
        case .works(let entry): entry.id
        case .tiles(let entry): entry.id
        }
    }

    public var hidden: Bool {
        switch self {
        case .works(let entry): entry.hidden
        case .tiles(let entry): entry.hidden
        }
    }

    private enum CodingKeys: String, CodingKey {
        case type, id, source, style, hidden, tileKeys, drawing
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)
        let id = try container.decode(String.self, forKey: .id)
        let hidden = try container.decodeIfPresent(Bool.self, forKey: .hidden) ?? false
        switch type {
        case "works":
            self = .works(
                WorkShelfEntry(
                    id: id,
                    source: try container.decode(WorkShelfSource.self, forKey: .source),
                    style: try container.decode(WorkShelfStyle.self, forKey: .style),
                    hidden: hidden
                )
            )
        case "tiles":
            self = .tiles(
                TileShelfEntry(
                    id: id,
                    source: try container.decode(TileShelfSource.self, forKey: .source),
                    tileKeys: try container.decodeIfPresent([String].self, forKey: .tileKeys),
                    drawing: try container.decode(TileDrawing.self, forKey: .drawing),
                    hidden: hidden
                )
            )
        default:
            throw DecodingError.dataCorruptedError(
                forKey: .type,
                in: container,
                debugDescription: "Unknown ShelfEntry type: \(type)"
            )
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .works(let entry):
            try container.encode("works", forKey: .type)
            try container.encode(entry.id, forKey: .id)
            try container.encode(entry.source, forKey: .source)
            try container.encode(entry.style, forKey: .style)
            try container.encode(entry.hidden, forKey: .hidden)
        case .tiles(let entry):
            try container.encode("tiles", forKey: .type)
            try container.encode(entry.id, forKey: .id)
            try container.encode(entry.source, forKey: .source)
            try container.encodeIfPresent(entry.tileKeys, forKey: .tileKeys)
            try container.encode(entry.drawing, forKey: .drawing)
            try container.encode(entry.hidden, forKey: .hidden)
        }
    }

    fileprivate func withHiddenFlag(_ hidden: Bool) -> ShelfEntry {
        switch self {
        case .works(let entry):
            .works(WorkShelfEntry(id: entry.id, source: entry.source, style: entry.style, hidden: hidden))
        case .tiles(let entry):
            .tiles(TileShelfEntry(id: entry.id, source: entry.source, tileKeys: entry.tileKeys, drawing: entry.drawing, hidden: hidden))
        }
    }
}

public enum ExploreShelf: Sendable, Equatable {
    case trending(id: String, title: ExploreTitle, criteria: SearchCriteria)
    case works(id: String, title: ExploreTitle, content: WorkShelfContent, style: WorkShelfStyle)
    case tiles(id: String, title: ExploreTitle, tiles: [ExploreTile], drawing: TileDrawing)

    public var id: String {
        switch self {
        case .trending(let id, _, _), .works(let id, _, _, _), .tiles(let id, _, _, _):
            id
        }
    }

    public var title: ExploreTitle {
        switch self {
        case .trending(_, let title, _), .works(_, let title, _, _), .tiles(_, let title, _, _):
            title
        }
    }
}

public let trendingShelfID = "trending"

public struct ShelfWords: Sendable, Equatable {
    public let name: String
    public let criteria: SearchCriteria

    public init(name: String, criteria: SearchCriteria) {
        self.name = name
        self.criteria = criteria
    }
}

public struct PinnedShelf: Sendable, Equatable {
    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

public struct ShelfChoice: Sendable, Equatable {
    public let entry: ShelfEntry
    public let shown: Bool
    public let detail: String?

    public init(entry: ShelfEntry, shown: Bool, detail: String? = nil) {
        self.entry = entry
        self.shown = shown
        self.detail = detail
    }
}

public struct ShelfChoices: Sendable, Equatable {
    public let custom: [ShelfChoice]
    public let fixed: [ShelfChoice]
    public let presets: [(group: String, choices: [ShelfChoice])]

    public init(
        custom: [ShelfChoice],
        fixed: [ShelfChoice],
        presets: [(group: String, choices: [ShelfChoice])]
    ) {
        self.custom = custom
        self.fixed = fixed
        self.presets = presets
    }

    public static func == (lhs: ShelfChoices, rhs: ShelfChoices) -> Bool {
        lhs.custom == rhs.custom
            && lhs.fixed == rhs.fixed
            && lhs.presets.count == rhs.presets.count
            && zip(lhs.presets, rhs.presets).allSatisfy { $0.group == $1.group && $0.choices == $1.choices }
    }
}

// MARK: - 固定入口与货架展开

private let seasonLeadDays = 14

/// 今天往后 14 天所在季度的首月（9 月 17 日起进入 10 月新番）。
public func seasonFor(today: BangumiSite.CalendarDay) -> (year: Int, month: Int) {
    let shifted = today.addingDays(seasonLeadDays)
    let quarterStartMonth = ((shifted.month - 1) / 3) * 3 + 1
    return (shifted.year, quarterStartMonth)
}

/// 上一季度的首月。
public func previousSeasonFor(today: BangumiSite.CalendarDay) -> (year: Int, month: Int) {
    let current = seasonFor(today: today)
    if current.month == 1 {
        return (current.year - 1, 10)
    }
    return (current.year, current.month - 3)
}

private func monthCriteria(type: SubjectType, year: Int, month: Int, sort: SearchSort) -> SearchCriteria {
    SearchCriteria(
        subjectType: type,
        sort: sort,
        filters: SearchFilters(airtime: SearchAirtime(startYear: year, endYear: year, month: month))
    )
}

/// 探索页顶部固定入口。
public func exploreEntriesFor(type: SubjectType, today: BangumiSite.CalendarDay) -> [ExploreEntry] {
    guard let concrete = type.concreteOrNil else { return [] }
    let ranking = ExploreEntry.search(
        title: .ranking,
        criteria: SearchCriteria(subjectType: concrete, sort: .rank)
    )
    let filters = ExploreEntry.openFilters(SearchCriteria(subjectType: concrete))

    switch concrete {
    case .anime:
        let season = seasonFor(today: today)
        return [
            .calendar,
            .search(
                title: .newSeason(month: season.month),
                criteria: monthCriteria(type: .anime, year: season.year, month: season.month, sort: .trends)
            ),
            ranking,
            filters,
        ]
    case .book, .music, .game, .real:
        return [
            .search(
                title: .thisMonth(concrete),
                criteria: monthCriteria(type: concrete, year: today.year, month: today.month, sort: .date)
            ),
            ranking,
            filters,
        ]
    case .unknown:
        return []
    }
}

public func exploreShelvesFor(
    type: SubjectType,
    today: BangumiSite.CalendarDay,
    layout: [ShelfEntry]
) -> [ExploreShelf] {
    guard let concrete = type.concreteOrNil else { return [] }
    let trending = ExploreShelf.trending(
        id: trendingShelfID,
        title: .trending,
        criteria: SearchCriteria(subjectType: concrete, sort: .trends)
    )
    let items: [ExploreShelf] = layout.compactMap { entry in
        guard !entry.hidden else { return nil }
        switch entry {
        case .works(let workEntry):
            guard let resolved = resolveWorkShelf(type: concrete, today: today, entry: workEntry) else {
                return nil
            }
            return .works(id: workEntry.id, title: resolved.title, content: resolved.content, style: workEntry.style)
        case .tiles(let tileEntry):
            let tiles = tilesOf(type: concrete, source: tileEntry.source, keys: tileEntry.tileKeys)
            guard !tiles.isEmpty, let title = shelfTitleOf(type: concrete, today: today, entry: entry) else {
                return nil
            }
            let allowedDrawings = tileDrawingsFor(tileEntry.source)
            let drawing = allowedDrawings.contains(tileEntry.drawing) ? tileEntry.drawing : .stackedTile
            return .tiles(id: tileEntry.id, title: title, tiles: tiles, drawing: drawing)
        }
    }
    return [trending] + items
}

public extension WorkShelfSource {
    func words(for type: SubjectType) -> ShelfWords? {
        switch self {
        case .fixed:
            return nil
        case .preset(let presetId, let sort, let name):
            guard let preset = shelfPresetOf(type: type, id: presetId) else { return nil }
            var criteria = preset.criteria
            criteria.sort = sort
            return ShelfWords(name: name ?? preset.name, criteria: criteria)
        case .custom(let criteria, let name):
            return ShelfWords(name: name, criteria: criteria)
        }
    }
}

private func resolveWorkShelf(
    type: SubjectType,
    today: BangumiSite.CalendarDay,
    entry: WorkShelfEntry
) -> (title: ExploreTitle, content: WorkShelfContent)? {
    switch entry.source {
    case .fixed(let shelf):
        return resolveFixedWorkShelf(type: type, today: today, shelf: shelf)
    case .preset, .custom:
        guard let words = entry.source.words(for: type) else { return nil }
        return (.named(words.name), .search(words.criteria))
    }
}

private func resolveFixedWorkShelf(
    type: SubjectType,
    today: BangumiSite.CalendarDay,
    shelf: FixedWorkShelf
) -> (title: ExploreTitle, content: WorkShelfContent)? {
    guard shelf.isAvailable(for: type) else { return nil }
    switch shelf {
    case .todayOnAir:
        return (.todayOnAir, .todayOnAir)
    case .ranking:
        return (.ranking, .search(SearchCriteria(subjectType: type, sort: .rank)))
    case .catchUpSeason:
        let prev = previousSeasonFor(today: today)
        return (
            .catchUpSeason(month: prev.month),
            .search(monthCriteria(type: type, year: prev.year, month: prev.month, sort: .rank))
        )
    }
}

public func shelfTitleOf(
    type: SubjectType,
    today: BangumiSite.CalendarDay,
    entry: ShelfEntry
) -> ExploreTitle? {
    switch entry {
    case .works(let workEntry):
        switch workEntry.source {
        case .fixed(let shelf):
            resolveFixedWorkShelf(type: type, today: today, shelf: shelf)?.title
        case .preset, .custom:
            workEntry.source.words(for: type).map { .named($0.name) }
        }
    case .tiles(let tileEntry):
        switch tileEntry.source {
        case .fixed(let tileSet):
            tileSet.title(for: type)
        case .custom(let name):
            .named(name)
        }
    }
}

public func tileDrawingsFor(_ source: TileShelfSource) -> [TileDrawing] {
    TileDrawing.allCases.filter { drawing in
        switch drawing {
        case .cascadeWide, .stackedTile, .coverTile:
            true
        case .logoPlate:
            source == .fixed(.company) || source == .fixed(.platform)
        case .eraStrip:
            source == .fixed(.decade)
        }
    }
}

public func fixedWorkShelfEntry(_ shelf: FixedWorkShelf) -> ShelfEntry {
    .works(WorkShelfEntry(id: "fixed:\(shelf.rawValue)", source: .fixed(shelf), style: shelf.defaultStyle))
}

public func presetShelfEntry(_ preset: ShelfPreset) -> ShelfEntry {
    .works(
        WorkShelfEntry(
            id: "preset:\(preset.id)",
            source: .preset(presetId: preset.id, sort: preset.sort, name: nil),
            style: preset.style
        )
    )
}

public func tileSetShelfEntry(_ tileSet: TileSet) -> ShelfEntry {
    .tiles(
        TileShelfEntry(
            id: "tiles:\(tileSet.rawValue)",
            source: .fixed(tileSet),
            tileKeys: nil,
            drawing: tileSet.defaultDrawing
        )
    )
}

/// 每个具体条目类型的默认探索页货架布局。
public func defaultShelfLayout(for type: SubjectType) -> [ShelfEntry] {
    func preset(_ id: String) -> ShelfEntry {
        guard let found = shelfPresetOf(type: type, id: id) else {
            preconditionFailure("\(type) preset missing: \(id)")
        }
        return presetShelfEntry(found)
    }
    let ranking = fixedWorkShelfEntry(.ranking)
    let decades = tileSetShelfEntry(.decade)

    switch type.concreteOrNil {
    case .anime:
        return [
            fixedWorkShelfEntry(.todayOnAir),
            ranking,
            preset("奇幻"),
            preset("恋爱"),
            tileSetShelfEntry(.theme),
            preset("战斗"),
            preset("校园"),
            preset("日常"),
            decades,
            preset("搞笑"),
            preset("剧场版"),
            tileSetShelfEntry(.company),
            preset("科幻"),
            preset("悬疑"),
            preset("百合"),
            fixedWorkShelfEntry(.catchUpSeason),
        ]
    case .book:
        return [
            ranking,
            preset("漫画+少年"),
            preset("漫画+少女"),
            tileSetShelfEntry(.theme),
            preset("轻小说"),
            preset("漫画+青年"),
            preset("漫画+奇幻"),
            preset("漫画+连载中"),
            preset("小说+推理"),
            preset("小说+科幻"),
            preset("漫画+百合"),
            preset("漫画+搞笑"),
            decades,
        ]
    case .game:
        return [
            ranking,
            tileSetShelfEntry(.platform),
            preset("RPG"),
            preset("ACT"),
            tileSetShelfEntry(.genre),
            preset("AVG"),
            preset("Galgame"),
            preset("独立游戏"),
            tileSetShelfEntry(.company),
            preset("解谜"),
            preset("FPS"),
            preset("SLG"),
            preset("恐怖"),
            preset("MUG"),
            tileSetShelfEntry(.theme),
            decades,
        ]
    case .music:
        return [
            ranking,
            tileSetShelfEntry(.format),
            preset("OP"),
            preset("ED"),
            preset("OST"),
            preset("游戏"),
            preset("galgame"),
            preset("Vocaloid"),
            preset("同人音乐"),
            decades,
        ]
    case .real:
        return [
            ranking,
            tileSetShelfEntry(.format),
            tileSetShelfEntry(.region),
            preset("电视剧+日本"),
            preset("电视剧+美国"),
            preset("电影+欧美"),
            preset("电影+日本"),
            preset("特摄"),
            preset("电视剧+英国"),
            preset("华语"),
            preset("电视剧+韩国"),
            tileSetShelfEntry(.theme),
            decades,
        ]
    case .unknown, nil:
        return []
    }
}

// MARK: - 固定、编辑与重排纯函数

public func pinnedShelfOf(
    type: SubjectType,
    layout: [ShelfEntry],
    criteria: SearchCriteria
) -> PinnedShelf? {
    let key = criteria.presetKey()
    for entry in layout {
        guard case .works(let workEntry) = entry, !workEntry.hidden else { continue }
        if let words = workEntry.source.words(for: type), words.criteria.presetKey() == key {
            return PinnedShelf(id: workEntry.id, name: words.name)
        }
    }
    return nil
}

private let customShelfPrefix = "custom:"

public func newCustomShelfId(in layout: [ShelfEntry]) -> String {
    let maxExisting = layout.compactMap { entry -> Int? in
        guard entry.id.hasPrefix(customShelfPrefix) else { return nil }
        return Int(entry.id.dropFirst(customShelfPrefix.count))
    }.max() ?? 0
    return "\(customShelfPrefix)\(maxExisting + 1)"
}

public extension Array where Element == ShelfEntry {
    func pinned(
        type: SubjectType,
        criteria: SearchCriteria,
        name: String,
        style: WorkShelfStyle = .posterRow
    ) -> [ShelfEntry] {
        let key = criteria.presetKey()
        if let existing = first(where: { entry in
            guard case .works(let workEntry) = entry else { return false }
            return workEntry.source.words(for: type)?.criteria.presetKey() == key
        }) {
            return existing.hidden ? withShown(existing) : self
        }
        let created = ShelfEntry.works(
            WorkShelfEntry(
                id: newCustomShelfId(in: self),
                source: .custom(criteria: criteria, name: name),
                style: style
            )
        )
        return withShown(created)
    }

    func withHidden(_ id: String) -> [ShelfEntry] {
        map { $0.id == id ? $0.withHiddenFlag(true) : $0 }
    }

    func withShown(_ entry: ShelfEntry) -> [ShelfEntry] {
        let existing = first(where: { $0.id == entry.id }) ?? entry
        return [existing.withHiddenFlag(false)] + filter { $0.id != entry.id }
    }

    func withShelfName(id: String, name: String) -> [ShelfEntry] {
        map { entry in
            guard entry.id == id, case .works(let workEntry) = entry else { return entry }
            switch workEntry.source {
            case .fixed:
                return entry
            case .preset(let presetId, let sort, _):
                return .works(
                    WorkShelfEntry(
                        id: workEntry.id,
                        source: .preset(presetId: presetId, sort: sort, name: name),
                        style: workEntry.style,
                        hidden: workEntry.hidden
                    )
                )
            case .custom(let criteria, _):
                return .works(
                    WorkShelfEntry(
                        id: workEntry.id,
                        source: .custom(criteria: criteria, name: name),
                        style: workEntry.style,
                        hidden: workEntry.hidden
                    )
                )
            }
        }
    }

    func reordered(ids: [String]) -> [ShelfEntry] {
        let byId = Dictionary(uniqueKeysWithValues: map { ($0.id, $0) })
        var seen = Set<String>()
        var moved: [ShelfEntry] = []
        for id in ids where seen.insert(id).inserted {
            if let entry = byId[id] {
                moved.append(entry)
            }
        }
        return moved + filter { !seen.contains($0.id) }
    }

    func withWorkShelfSaved(
        type: SubjectType,
        originalId: String?,
        criteria: SearchCriteria,
        name: String,
        style: WorkShelfStyle
    ) -> [ShelfEntry] {
        guard let originalId else {
            return pinned(type: type, criteria: criteria, name: name, style: style)
        }
        guard let existing = first(where: { $0.id == originalId }),
              case .works(let original) = existing else {
            return self
        }
        let saved: WorkShelfEntry
        switch original.source {
        case .fixed:
            saved = WorkShelfEntry(id: original.id, source: original.source, style: style, hidden: original.hidden)
        case .preset(let presetId, _, _):
            if let preset = original.source.kept(by: type, criteria: criteria) {
                saved = WorkShelfEntry(
                    id: original.id,
                    source: .preset(presetId: presetId, sort: criteria.sort, name: name == preset.name ? nil : name),
                    style: style,
                    hidden: original.hidden
                )
            } else {
                saved = WorkShelfEntry(
                    id: newCustomShelfId(in: self),
                    source: .custom(criteria: criteria, name: name),
                    style: style
                )
            }
        case .custom:
            saved = WorkShelfEntry(
                id: original.id,
                source: .custom(criteria: criteria, name: name),
                style: style,
                hidden: original.hidden
            )
        }
        return map { $0.id == originalId ? .works(saved) : $0 }
    }

    func withTileShelfSaved(
        type: SubjectType,
        originalId: String?,
        name: String,
        tileKeys: [String],
        drawing: TileDrawing
    ) -> [ShelfEntry] {
        guard let originalId else {
            let created = ShelfEntry.tiles(
                TileShelfEntry(
                    id: newCustomShelfId(in: self),
                    source: .custom(name: name),
                    tileKeys: tileKeys,
                    drawing: drawing
                )
            )
            return withShown(created)
        }
        guard let existing = first(where: { $0.id == originalId }),
              case .tiles(let original) = existing else {
            return self
        }
        let source: TileShelfSource = switch original.source {
        case .fixed: original.source
        case .custom: .custom(name: name)
        }
        let resolvedKeys: [String]? =
            tilesOf(type: type, source: source, keys: tileKeys) == tilesOf(type: type, source: source, keys: nil)
            ? nil
            : tileKeys
        let saved = ShelfEntry.tiles(
            TileShelfEntry(
                id: original.id,
                source: source,
                tileKeys: resolvedKeys,
                drawing: drawing,
                hidden: original.hidden
            )
        )
        return map { $0.id == originalId ? saved : $0 }
    }
}

public func shelfChoicesFor(type: SubjectType, layout: [ShelfEntry]) -> ShelfChoices {
    let byId = Dictionary(uniqueKeysWithValues: layout.map { ($0.id, $0) })
    func makeChoice(_ entry: ShelfEntry, detail: String? = nil) -> ShelfChoice {
        let existing = byId[entry.id]
        return ShelfChoice(
            entry: existing ?? entry,
            shown: existing != nil && existing?.hidden == false,
            detail: detail
        )
    }

    let custom: [ShelfChoice] = layout.compactMap { entry in
        switch entry {
        case .works(let workEntry):
            guard case .custom = workEntry.source else { return nil }
            return makeChoice(entry)
        case .tiles(let tileEntry):
            guard case .custom = tileEntry.source else { return nil }
            return makeChoice(entry)
        }
    }

    let fixedWorks = FixedWorkShelf.allCases
        .filter { $0.isAvailable(for: type) }
        .map { makeChoice(fixedWorkShelfEntry($0)) }
    let fixedTiles = TileSet.allCases
        .filter { !tileCandidates(type: type, source: .fixed($0)).isEmpty }
        .map { makeChoice(tileSetShelfEntry($0)) }

    var groupOrder: [String] = []
    var groupedPresets: [String: [ShelfPreset]] = [:]
    for preset in shelfPresetsFor(type: type) {
        if groupedPresets[preset.group] == nil {
            groupOrder.append(preset.group)
        }
        groupedPresets[preset.group, default: []].append(preset)
    }

    let presets = groupOrder.map { groupName in
        let choices = (groupedPresets[groupName] ?? []).map { preset in
            let words = combinationTitle(preset.words).joined
            return makeChoice(
                presetShelfEntry(preset),
                detail: words == preset.name ? nil : words
            )
        }
        return (group: groupName, choices: choices)
    }

    return ShelfChoices(custom: custom, fixed: fixedWorks + fixedTiles, presets: presets)
}
