import Foundation

// MARK: - 统计公共工具与题材词表

/// 统计百分比整数（四舍五入；分母 ≤ 0 记 0）。
public func percentOf(count: Int, total: Int) -> Int {
    guard total > 0 else { return 0 }
    return Int((Double(count) * 100.0 / Double(total)).rounded())
}

/// 某一年所属年代（年代首年，如 `1997 -> 1990`）。
public func decadeOf(_ year: Int) -> Int {
    (year / 10) * 10
}

/// 动漫标准题材分类与同义别名映射。
public enum AnimeTaxonomy {
    private static let genreMappings: [(String, [String])] = [
        ("搞笑", ["搞笑", "喜剧", "沙雕", "幽默", "爆笑"]),
        ("后宫", ["后宫", "逆后宫"]),
        ("恋爱", ["恋爱", "爱情", "纯爱", "少女爱情", "青春恋爱"]),
        ("日常", ["日常", "轻松"]),
        ("战斗", ["战斗", "热血", "动作", "格斗"]),
        ("奇幻", ["奇幻", "魔幻", "神魔"]),
        ("科幻", ["科幻", "SF"]),
        ("悬疑", ["悬疑", "推理", "惊悚", "心理"]),
        ("治愈", ["治愈", "温情", "治愈系"]),
        ("致郁", ["致郁", "催泪", "胃痛", "黑深残", "悲剧"]),
        ("百合", ["百合", "轻百合"]),
        ("耽美", ["耽美", "BL"]),
        ("校园", ["校园", "学园", "青春校园"]),
        ("冒险", ["冒险"]),
        ("运动", ["运动", "体育", "竞技"]),
        ("音乐", ["音乐", "偶像", "乐队"]),
        ("美食", ["美食", "料理"]),
        ("历史", ["历史", "时代剧", "古风"]),
    ]

    private static let tagToGenre: [String: String] = {
        var map: [String: String] = [:]
        for (genre, aliases) in genreMappings {
            map[genre] = genre
            for alias in aliases {
                map[alias] = genre
                map[alias.lowercased()] = genre
                map[alias.uppercased()] = genre
            }
        }
        return map
    }()

    /// 从一组标签中提取命中的标准题材流派（去重）。
    public static func extractGenres<S: Sequence>(_ tags: S) -> Set<String> where S.Element == String {
        var result = Set<String>()
        for tag in tags {
            let trimmed = tag.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            if let genre = tagToGenre[trimmed] ?? tagToGenre[trimmed.lowercased()] {
                result.insert(genre)
            }
        }
        return result
    }
}

// MARK: - 生涯统计领域模型

public enum CareerStatisticsConstants {
    public static let timeMachineYears = 8
    public static let nichePicks = 3
    public static let rankTierLimits: [Int] = [100, 500, 2000, Int.max]
    public static let highScoreMin = 8
    public static let topRatedLimit = 10
    public static let coverPicksLimit = 64
    public static let minRatedForVerdict = 5
    public static let newcomerLimit = 10
    public static let likesLimit = 3
    public static let tasteLeanThreshold = 0.05
    public static let watchMinutesPerEpisodeFallback = 24
    public static let batchMarkMin = 5
    public static let nightHours: Set<Int> = [22, 23, 0, 1, 2]
    public static let lagTierLimits: [Int] = [1, 7, 30, 365, Int.max]
    public static let chaseTiers = 2
    public static let spanLanes = 12
    public static let ringLevelLimits: [Int] = [0, 2, 4, 8]
    public static var ringLevels: Int { ringLevelLimits.count }
}

/// 年轮单日深浅档（`0...4`）。
public func ringLevelOf(episodes: Int) -> Int {
    if let index = CareerStatisticsConstants.ringLevelLimits.firstIndex(where: { episodes <= $0 }) {
        return index
    }
    return CareerStatisticsConstants.ringLevelLimits.count
}

public struct RankedStatistic: Sendable, Equatable, Hashable {
    public let label: String
    public let count: Int

    public init(label: String, count: Int) {
        self.label = label
        self.count = count
    }
}

public struct RatedWork: Sendable, Equatable, Hashable {
    public let subjectId: Int
    public let title: String
    public let myScore: Int
    public let publicScore: Double
    public let gap: Double

    public init(subjectId: Int, title: String, myScore: Int, publicScore: Double, gap: Double) {
        self.subjectId = subjectId
        self.title = title
        self.myScore = myScore
        self.publicScore = publicScore
        self.gap = gap
    }
}

public struct RatingVerdict: Sendable, Equatable, Hashable {
    public let ratedCount: Int
    public let myAverage: Double
    public let publicAverage: Double
    public let gap: Double
    public let works: [RatedWork]

    public init(
        ratedCount: Int,
        myAverage: Double,
        publicAverage: Double,
        gap: Double,
        works: [RatedWork] = []
    ) {
        self.ratedCount = ratedCount
        self.myAverage = myAverage
        self.publicAverage = publicAverage
        self.gap = gap
        self.works = works
    }
}

public struct LengthDistribution: Sendable, Equatable, Hashable {
    public let upTo13: Int
    public let from14To26: Int
    public let from27To52: Int
    public let over52: Int

    public init(upTo13: Int, from14To26: Int, from27To52: Int, over52: Int) {
        self.upTo13 = upTo13
        self.from14To26 = from14To26
        self.from27To52 = from27To52
        self.over52 = over52
    }

    public var counts: [Int] { [upTo13, from14To26, from27To52, over52] }
    public var total: Int { upTo13 + from14To26 + from27To52 + over52 }
}

public struct WatchTime: Sendable, Equatable, Hashable {
    public let minutes: Int
    public let estimated: Bool

    public init(minutes: Int = 0, estimated: Bool = false) {
        self.minutes = minutes
        self.estimated = estimated
    }
}

public struct TimeMachineCell: Sendable, Equatable, Hashable {
    public let decade: Int
    public let year: Int
    public let subjects: [SubjectBo]

    public init(decade: Int, year: Int, subjects: [SubjectBo]) {
        self.decade = decade
        self.year = year
        self.subjects = subjects
    }
}

public struct TimeMachine: Sendable, Equatable, Hashable {
    public let years: [Int]
    public let decades: [Int]
    public let cells: [TimeMachineCell]
    public let averageLag: Double?

    public init(
        years: [Int] = [],
        decades: [Int] = [],
        cells: [TimeMachineCell] = [],
        averageLag: Double? = nil
    ) {
        self.years = years
        self.decades = decades
        self.cells = cells
        self.averageLag = averageLag
    }
}

public struct PopularityPoint: Sendable, Equatable, Hashable {
    public let subjectId: Int
    public let title: String
    public let members: Int
    public let status: CollectionType

    public init(subjectId: Int, title: String, members: Int, status: CollectionType) {
        self.subjectId = subjectId
        self.title = title
        self.members = members
        self.status = status
    }
}

public struct Popularity: Sendable, Equatable, Hashable {
    public let points: [PopularityPoint]
    public let medianMembers: Int
    public let niche: [SubjectBo]
    public let rankTiers: [Int]

    public init(
        points: [PopularityPoint],
        medianMembers: Int,
        niche: [SubjectBo],
        rankTiers: [Int]
    ) {
        self.points = points
        self.medianMembers = medianMembers
        self.niche = niche
        self.rankTiers = rankTiers
    }
}

public struct RatedSubject: Sendable, Equatable, Hashable {
    public let subject: SubjectBo
    public let score: Int

    public init(subject: SubjectBo, score: Int) {
        self.subject = subject
        self.score = score
    }
}

public struct EpisodeMark: Sendable, Equatable, Hashable {
    public let markedAtMillis: Int64
    public let airdate: BangumiSite.CalendarDay?

    public init(markedAtMillis: Int64, airdate: BangumiSite.CalendarDay?) {
        self.markedAtMillis = markedAtMillis
        self.airdate = airdate
    }
}

public struct EpisodeMarks: Sendable, Equatable {
    public let bySubject: [Int: [EpisodeMark]]
    public let timeZone: TimeZone

    public init(bySubject: [Int: [EpisodeMark]], timeZone: TimeZone = BangumiSite.displayTimeZone) {
        self.bySubject = bySubject
        self.timeZone = timeZone
    }
}

public struct WatchDay: Sendable, Equatable, Hashable {
    public let episodes: Int
    public let titles: [String]

    public init(episodes: Int, titles: [String]) {
        self.episodes = episodes
        self.titles = titles
    }
}

public struct YearRing: Sendable, Equatable, Hashable {
    public let year: Int
    public let days: [BangumiSite.CalendarDay: WatchDay]
    public let episodes: Int
    public let activeDays: Int
    public let longestStreak: Int
    public let busiestDay: BangumiSite.CalendarDay

    public init(
        year: Int,
        days: [BangumiSite.CalendarDay: WatchDay],
        episodes: Int,
        activeDays: Int,
        longestStreak: Int,
        busiestDay: BangumiSite.CalendarDay
    ) {
        self.year = year
        self.days = days
        self.episodes = episodes
        self.activeDays = activeDays
        self.longestStreak = longestStreak
        self.busiestDay = busiestDay
    }
}

public struct WatchSpan: Sendable, Equatable, Hashable {
    public let subjectId: Int
    public let title: String
    public let start: BangumiSite.CalendarDay
    public let end: BangumiSite.CalendarDay
    public let days: [BangumiSite.CalendarDay: Int]

    public init(
        subjectId: Int,
        title: String,
        start: BangumiSite.CalendarDay,
        end: BangumiSite.CalendarDay,
        days: [BangumiSite.CalendarDay: Int]
    ) {
        self.subjectId = subjectId
        self.title = title
        self.start = start
        self.end = end
        self.days = days
    }

    public var length: Int {
        start.daysUntil(end) + 1
    }
}

public struct WatchRhythm: Sendable, Equatable, Hashable {
    public let rings: [YearRing]
    public let hours: [Int]
    public let weekdays: [Int]
    public let nightShare: Int?
    public let lagTiers: [Int]
    public let chaseShare: Int?
    public let spans: [WatchSpan]
    public let medianSpanDays: Int?

    public init(
        rings: [YearRing],
        hours: [Int],
        weekdays: [Int],
        nightShare: Int?,
        lagTiers: [Int],
        chaseShare: Int?,
        spans: [WatchSpan],
        medianSpanDays: Int?
    ) {
        self.rings = rings
        self.hours = hours
        self.weekdays = weekdays
        self.nightShare = nightShare
        self.lagTiers = lagTiers
        self.chaseShare = chaseShare
        self.spans = spans
        self.medianSpanDays = medianSpanDays
    }
}

public struct CollectionStatistics: Sendable, Equatable {
    public let totalCount: Int
    public let ratedCount: Int
    public let averageRating: Double?
    public let statusCounts: [CollectionType: Int]
    public let scoreCounts: [Int: Int]
    public let topRated: [RatedSubject]
    public let coverPicks: [SubjectBo]
    public let genreCounts: [RankedStatistic]
    public let formCounts: [RankedStatistic]
    public let genreRatings: [String: Double]
    public let timeMachine: TimeMachine
    public let popularity: Popularity?
    public let rhythm: WatchRhythm?
    public let lineup: Lineup?
    public let lengthDistribution: LengthDistribution?
    public let ratingVerdict: RatingVerdict?
    public let finishRate: Int?
    public let episodeProgress: Int
    public let volumeProgress: Int
    public let chapterProgress: Int
    public let watchTime: WatchTime
    public let careerSpan: CareerSpan?
    public let longestBookSeries: LongestBookSeries?
    public let formCovers: [String: SubjectBo]

    public init(
        totalCount: Int = 0,
        ratedCount: Int = 0,
        averageRating: Double? = nil,
        statusCounts: [CollectionType: Int] = [:],
        scoreCounts: [Int: Int] = [:],
        topRated: [RatedSubject] = [],
        coverPicks: [SubjectBo] = [],
        genreCounts: [RankedStatistic] = [],
        formCounts: [RankedStatistic] = [],
        genreRatings: [String: Double] = [:],
        timeMachine: TimeMachine = TimeMachine(),
        popularity: Popularity? = nil,
        rhythm: WatchRhythm? = nil,
        lineup: Lineup? = nil,
        lengthDistribution: LengthDistribution? = nil,
        ratingVerdict: RatingVerdict? = nil,
        finishRate: Int? = nil,
        episodeProgress: Int = 0,
        volumeProgress: Int = 0,
        chapterProgress: Int = 0,
        watchTime: WatchTime = WatchTime(),
        careerSpan: CareerSpan? = nil,
        longestBookSeries: LongestBookSeries? = nil,
        formCovers: [String: SubjectBo] = [:]
    ) {
        self.totalCount = totalCount
        self.ratedCount = ratedCount
        self.averageRating = averageRating
        self.statusCounts = statusCounts
        self.scoreCounts = scoreCounts
        self.topRated = topRated
        self.coverPicks = coverPicks
        self.genreCounts = genreCounts
        self.formCounts = formCounts
        self.genreRatings = genreRatings
        self.timeMachine = timeMachine
        self.popularity = popularity
        self.rhythm = rhythm
        self.lineup = lineup
        self.lengthDistribution = lengthDistribution
        self.ratingVerdict = ratingVerdict
        self.finishRate = finishRate
        self.episodeProgress = episodeProgress
        self.volumeProgress = volumeProgress
        self.chapterProgress = chapterProgress
        self.watchTime = watchTime
        self.careerSpan = careerSpan
        self.longestBookSeries = longestBookSeries
        self.formCovers = formCovers
    }
}

public struct CareerStatistics: Sendable, Equatable {
    public let byType: [SubjectType: CollectionStatistics]
    public let overall: CollectionStatistics

    public init(byType: [SubjectType: CollectionStatistics], overall: CollectionStatistics) {
        self.byType = byType
        self.overall = overall
    }

    public func collection(for domain: CareerStoryDomain) -> CollectionStatistics {
        switch domain {
        case .all:
            overall
        default:
            domain.subjectType.flatMap { byType[$0] } ?? CollectionStatistics()
        }
    }
}

// MARK: - 生涯画像与称号领域推导（单一真源，UI 层仅负责文案渲染）

public struct StatusLadder: Sendable, Equatable, Hashable {
    public let wish: Int
    public let doing: Int
    public let done: Int
    public let onHold: Int
    public let dropped: Int

    public init(wish: Int, doing: Int, done: Int, onHold: Int, dropped: Int) {
        self.wish = wish
        self.doing = doing
        self.done = done
        self.onHold = onHold
        self.dropped = dropped
    }

    public var total: Int {
        wish + doing + done + onHold + dropped
    }

    public static func of(_ counts: [CollectionType: Int]) -> StatusLadder {
        StatusLadder(
            wish: counts[.wish] ?? 0,
            doing: counts[.doing] ?? 0,
            done: counts[.done] ?? 0,
            onHold: counts[.onHold] ?? 0,
            dropped: counts[.dropped] ?? 0
        )
    }
}

public enum TasteLean: Sendable, Equatable, Hashable {
    case stricter
    case same
    case lenient

    public static func of(gap: Double) -> TasteLean {
        if gap < -CareerStatisticsConstants.tasteLeanThreshold { return .stricter }
        if gap > CareerStatisticsConstants.tasteLeanThreshold { return .lenient }
        return .same
    }
}

public enum CareerPersonaTrait: Sendable, Equatable, Hashable {
    case newcomer
    case strict
    case even
    case lenient
}

public struct CareerPersona: Sendable, Equatable, Hashable {
    public let type: SubjectType
    public let genre: String?
    public let trait: CareerPersonaTrait?

    public init(type: SubjectType, genre: String?, trait: CareerPersonaTrait?) {
        self.type = type
        self.genre = genre
        self.trait = trait
    }
}

public struct CareerDomainDoneEntry: Identifiable, Sendable, Equatable, Hashable {
    public let type: SubjectType
    public let done: Int

    public var id: SubjectType { type }

    public init(type: SubjectType, done: Int) {
        self.type = type
        self.done = done
    }
}

public struct CareerPortrait: Sendable, Equatable {
    public let done: Int
    public let doing: Int
    public let doneByType: [CareerDomainDoneEntry]
    public let average: Double?
    public let publicGap: Double?
    public let persona: CareerPersona
    public let likes: [String]
    public let covers: [SubjectBo]

    public init(
        done: Int,
        doing: Int,
        doneByType: [CareerDomainDoneEntry],
        average: Double?,
        publicGap: Double?,
        persona: CareerPersona,
        likes: [String],
        covers: [SubjectBo]
    ) {
        self.done = done
        self.doing = doing
        self.doneByType = doneByType
        self.average = average
        self.publicGap = publicGap
        self.persona = persona
        self.likes = likes
        self.covers = covers
    }

    /// 按各内容域已完成（看过/读过/玩过/听过）数量降序排列，平票保持 `SubjectType.contentDomains` 稳定顺序。
    public static func rankedLadders(
        from counts: [SubjectType: [CollectionType: Int]]
    ) -> [(type: SubjectType, ladder: StatusLadder)] {
        SubjectType.contentDomains
            .map { (type: $0, ladder: StatusLadder.of(counts[$0] ?? [:])) }
            .filter { $0.ladder.total > 0 }
            .sorted { lhs, rhs in
                if lhs.ladder.done != rhs.ladder.done {
                    return lhs.ladder.done > rhs.ladder.done
                }
                let leftOrder = SubjectType.contentDomains.firstIndex(of: lhs.type) ?? 0
                let rightOrder = SubjectType.contentDomains.firstIndex(of: rhs.type) ?? 0
                return leftOrder < rightOrder
            }
    }

    public static func mainType(
        from counts: [SubjectType: [CollectionType: Int]]
    ) -> SubjectType? {
        rankedLadders(from: counts).first?.type
    }

    /// 按收藏总数门槛与大众均分差值判定生涯称号性格特征。
    public static func classifyPersona(
        totalCount: Int,
        topType: SubjectType,
        topGenre: String?,
        ratingVerdict: RatingVerdict?
    ) -> CareerPersona {
        let trait: CareerPersonaTrait?
        if totalCount < CareerStatisticsConstants.newcomerLimit {
            trait = .newcomer
        } else if let ratingVerdict {
            switch TasteLean.of(gap: ratingVerdict.gap) {
            case .stricter: trait = .strict
            case .same: trait = .even
            case .lenient: trait = .lenient
            }
        } else {
            trait = nil
        }
        return CareerPersona(type: topType, genre: topGenre, trait: trait)
    }

    /// 从按域计数、汇总统计与精选封面派生完整生涯画像；无任何收藏时返回 `nil`。
    public static func derive(
        counts: [SubjectType: [CollectionType: Int]],
        overall: CollectionStatistics,
        byType: [SubjectType: CollectionStatistics],
        covers: [SubjectBo],
        publicRatings: Bool
    ) -> (portrait: CareerPortrait, openType: SubjectType)? {
        let ranked = rankedLadders(from: counts)
        guard let top = ranked.first?.type else { return nil }

        let verdict: RatingVerdict? = publicRatings ? overall.ratingVerdict : nil
        let totalAll = ranked.reduce(0) { $0 + $1.ladder.total }
        let persona = classifyPersona(
            totalCount: totalAll,
            topType: top,
            topGenre: byType[top]?.genreCounts.first?.label,
            ratingVerdict: verdict
        )
        let portrait = CareerPortrait(
            done: ranked.reduce(0) { $0 + $1.ladder.done },
            doing: ranked.reduce(0) { $0 + $1.ladder.doing },
            doneByType: ranked.map { CareerDomainDoneEntry(type: $0.type, done: $0.ladder.done) },
            average: overall.averageRating,
            publicGap: verdict?.gap,
            persona: persona,
            likes: overall.genreCounts.prefix(CareerStatisticsConstants.likesLimit).map(\.label),
            covers: covers
        )
        return (portrait: portrait, openType: top)
    }
}

// MARK: - 作品统计透视自定义布局模型

public enum StatsDrawing: String, Codable, Sendable, Equatable, Hashable, CaseIterable {
    case ratingBars = "RATING_BARS"
    case ratingRows = "RATING_ROWS"
    case ratingDots = "RATING_DOTS"
    case statusRuler = "STATUS_RULER"
    case statusDelta = "STATUS_DELTA"
    case collectionFlow = "COLLECTION_FLOW"
    case collectionBar = "COLLECTION_BAR"
    case collectionRing = "COLLECTION_RING"
    case lifeline = "LIFELINE"
    case episodeGrid = "EPISODE_GRID"
    case episodeBars = "EPISODE_BARS"
    case episodeLine = "EPISODE_LINE"
    case series = "SERIES"
    case recommendations = "RECOMMENDATIONS"
    case controversySpectrum = "CONTROVERSY_SPECTRUM"
    case controversyCamps = "CONTROVERSY_CAMPS"
    case controversyRidge = "CONTROVERSY_RIDGE"
    case controversyDial = "CONTROVERSY_DIAL"
    case phaseSlope = "PHASE_SLOPE"
    case phaseDistributions = "PHASE_DISTRIBUTIONS"
    case collectLine = "COLLECT_LINE"
    case collectStrip = "COLLECT_STRIP"
    case regdateLine = "REGDATE_LINE"
    case regdateDelta = "REGDATE_DELTA"
    case tagCloud = "TAG_CLOUD"
    case tagRank = "TAG_RANK"
}

public enum StatsData: String, Codable, Sendable, Equatable, Hashable, CaseIterable {
    case rating = "RATING"
    case statusRating = "STATUS_RATING"
    case collection = "COLLECTION"
    case lifeline = "LIFELINE"
    case episodeDiscussion = "EPISODE_DISCUSSION"
    case series = "SERIES"
    case recommendations = "RECOMMENDATIONS"
    case controversy = "CONTROVERSY"
    case airPhase = "AIR_PHASE"
    case totalCollects = "TOTAL_COLLECTS"
    case regdate = "REGDATE"
    case tags = "TAGS"

    public var drawings: [StatsDrawing] {
        switch self {
        case .rating: [.ratingBars, .ratingRows, .ratingDots]
        case .statusRating: [.statusRuler, .statusDelta]
        case .collection: [.collectionFlow, .collectionBar, .collectionRing]
        case .lifeline: [.lifeline]
        case .episodeDiscussion: [.episodeGrid, .episodeBars, .episodeLine]
        case .series: [.series]
        case .recommendations: [.recommendations]
        case .controversy: [.controversySpectrum, .controversyCamps, .controversyRidge, .controversyDial]
        case .airPhase: [.phaseSlope, .phaseDistributions]
        case .totalCollects: [.collectLine, .collectStrip]
        case .regdate: [.regdateLine, .regdateDelta]
        case .tags: [.tagCloud, .tagRank]
        }
    }
}

public struct StatsModule: Identifiable, Codable, Sendable, Equatable, Hashable {
    public let id: String
    public let data: StatsData
    public let drawing: StatsDrawing
    public let name: String
    public let hidden: Bool

    public init(
        id: String,
        data: StatsData,
        drawing: StatsDrawing,
        name: String = "",
        hidden: Bool = false
    ) {
        self.id = id
        self.data = data
        self.drawing = drawing
        self.name = name
        self.hidden = hidden
    }
}

public func defaultStatsLayout() -> [StatsModule] {
    StatsData.allCases.prefix(7).map { data in
        StatsModule(id: "default:\(data.rawValue)", data: data, drawing: data.drawings[0])
    }
}

public extension Array where Element == StatsModule {
    func newStatsModule(data: StatsData) -> StatsModule {
        let existing = Set(map(\.id))
        var next = 1
        while existing.contains("module:\(next)") {
            next += 1
        }
        return StatsModule(id: "module:\(next)", data: data, drawing: data.drawings[0])
    }

    func reorderedStats(ids: [String]) -> [StatsModule] {
        let order = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($0.element, $0.offset) })
        let original = Dictionary(uniqueKeysWithValues: enumerated().map { ($0.element.id, $0.offset) })
        return sorted { lhs, rhs in
            let leftRank = order[lhs.id] ?? (ids.count + (original[lhs.id] ?? 0))
            let rightRank = order[rhs.id] ?? (ids.count + (original[rhs.id] ?? 0))
            return leftRank < rightRank
        }
    }

    func withoutStatsModule(id: String) -> [StatsModule] {
        map { $0.id == id ? StatsModule(id: $0.id, data: $0.data, drawing: $0.drawing, name: $0.name, hidden: true) : $0 }
    }

    func restoringStatsModule(id: String) -> [StatsModule] {
        map { $0.id == id ? StatsModule(id: $0.id, data: $0.data, drawing: $0.drawing, name: $0.name, hidden: false) : $0 }
    }

    /// 原地切换单个模块的图表画法；非法画法（不属于该模块 `data.drawings`）保持原样不变。
    func withStatsDrawing(id: String, drawing: StatsDrawing) -> [StatsModule] {
        map { module in
            guard module.id == id, module.data.drawings.contains(drawing) else { return module }
            return StatsModule(
                id: module.id,
                data: module.data,
                drawing: drawing,
                name: module.name,
                hidden: module.hidden
            )
        }
    }

    func withStatsModule(_ module: StatsModule, isNew: Bool) -> [StatsModule] {
        if isNew {
            let allocated = newStatsModule(data: module.data)
            let created = StatsModule(
                id: allocated.id,
                data: module.data,
                drawing: module.drawing,
                name: module.name,
                hidden: module.hidden
            )
            return self + [created]
        }
        return map { $0.id == module.id ? module : $0 }
    }
}
