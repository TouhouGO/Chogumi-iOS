import Foundation

// MARK: - 条目关联与权重分组

/// 条目关联项：对面条目 + 服务端关系类型 ID（关系语义全部由 `relationKindOf` 归类，不依赖服务端中文名）。
public struct SubjectRelationBo: Codable, Identifiable, Sendable, Equatable, Hashable {
    public let id: Int
    public let type: SubjectType
    public let name: String
    public let nameCn: String
    public let images: RelatedImagesBo?
    public let relationId: Int
    public let order: Int
    public let nsfw: Bool
    /// 对面条目评分（0 表示无评分）；解码不提供默认值，缺字段的旧缓存行按失效重新拉取。
    public let score: Double

    public var displayName: String {
        displayNameOf(name: name, nameCn: nameCn)
    }

    public init(
        id: Int,
        type: SubjectType,
        name: String,
        nameCn: String,
        images: RelatedImagesBo? = nil,
        relationId: Int,
        order: Int = 0,
        nsfw: Bool = false,
        score: Double
    ) {
        self.id = id
        self.type = type
        self.name = name
        self.nameCn = nameCn
        self.images = images
        self.relationId = relationId
        self.order = order
        self.nsfw = nsfw
        self.score = score
    }
}

/// 关联作品权重组（声明顺序即显示顺序）。
public enum SubjectRelationWeight: Int, Sendable, Equatable, Hashable, CaseIterable {
    case main = 0
    case derivative = 1
    case musicAndMerch = 2
    case other = 3
}

/// 关联关系语义归类（声明顺序即详情页分组排序）。
public enum SubjectRelationKind: Int, Sendable, Equatable, Hashable, CaseIterable {
    case adaptation = 0
    case prequel
    case sequel
    case parentStory
    case series
    case summary
    case fullStory
    case sideStory
    case alternativeVersion
    case sameSetting
    case spinOff
    case offprint
    case version
    case ost
    case openingSong
    case endingSong
    case insertSong
    case characterSong
    case imageSong
    case drama
    case album
    case character
    case alternativeSetting
    case collaboration
    case mainVersion
    case dlc
    case collection
    case inCollection
    case other

    public var weight: SubjectRelationWeight {
        switch self {
        case .adaptation, .prequel, .sequel, .parentStory, .series, .summary, .fullStory:
            .main
        case .sideStory, .alternativeVersion, .sameSetting, .spinOff, .offprint, .version:
            .derivative
        case .ost, .openingSong, .endingSong, .insertSong, .characterSong, .imageSong, .drama, .album:
            .musicAndMerch
        case .character, .alternativeSetting, .collaboration, .mainVersion, .dlc, .collection, .inCollection, .other:
            .other
        }
    }
}

/// 服务端关系 ID + 对面条目类型 -> 语义归类（唯一映射）。
///
/// 关系 ID 按被描述方条目类型分表；若 ID 不在对面条目类型的表内，则它描述的是当前条目一侧
/// （如音乐条目的关联里游戏带 3001），按对面条目类型归入 `.adaptation`。
public func relationKindOf(relationId: Int, relatedType: SubjectType) -> SubjectRelationKind {
    if let table = relationTableOf(relationId),
       relatedType != .unknown,
       !table.contains(relatedType) {
        return .adaptation
    }
    return kindOfRelationId(relationId)
}

private func relationTableOf(_ relationId: Int) -> Set<SubjectType>? {
    switch relationId {
    case 1:
        [.anime, .real, .book, .game]
    case 2...98:
        [.anime, .real]
    case 1002...1098:
        [.book]
    case 3001...3098:
        [.music]
    case 4002...4098:
        [.game]
    default:
        nil
    }
}

private func kindOfRelationId(_ relationId: Int) -> SubjectRelationKind {
    switch relationId {
    case 1: .adaptation
    case 2, 1005, 4002: .prequel
    case 3, 1006, 4003: .sequel
    case 4: .summary
    case 5: .fullStory
    case 6, 1007, 4006: .sideStory
    case 7, 1011, 4007: .character
    case 8, 1012, 4008: .sameSetting
    case 9, 1013, 4009: .alternativeSetting
    case 10, 1015, 4010: .alternativeVersion
    case 11: .spinOff
    case 12, 1008, 4012: .parentStory
    case 14, 1014, 4014: .collaboration
    case 1002: .series
    case 1003: .offprint
    case 1004: .album
    case 1010, 4016: .version
    case 4015: .dlc
    case 4017: .mainVersion
    case 4018: .collection
    case 4019: .inCollection
    case 3001: .ost
    case 3002: .characterSong
    case 3003: .openingSong
    case 3004: .endingSong
    case 3005: .insertSong
    case 3006: .imageSong
    case 3007: .drama
    default: .other
    }
}

/// 详情页关联分组；仅当 `kind == .adaptation` 时按对面条目类型细分（`adaptationType` 非空）。
public struct SubjectRelationGroup: Sendable, Equatable, Hashable {
    public let kind: SubjectRelationKind
    public let adaptationType: SubjectType?
    public let items: [SubjectRelationBo]

    public init(kind: SubjectRelationKind, adaptationType: SubjectType?, items: [SubjectRelationBo]) {
        self.kind = kind
        self.adaptationType = adaptationType
        self.items = items
    }
}

private struct RelationGroupKey: Hashable {
    let kind: SubjectRelationKind
    let adaptationType: SubjectType?
}

/// 关联条目分组与排序（唯一真源）：组按 `SubjectRelationKind` 声明顺序排，改编组内按 `SubjectType` 声明顺序排，
/// 组内按服务端 `order` 升序，同 `order` 按评分降序，再按原始顺序决胜。
public func groupSubjectRelations(_ relations: [SubjectRelationBo]) -> [SubjectRelationGroup] {
    var grouped: [RelationGroupKey: [(offset: Int, item: SubjectRelationBo)]] = [:]
    for (offset, relation) in relations.enumerated() {
        let kind = relationKindOf(relationId: relation.relationId, relatedType: relation.type)
        let key = RelationGroupKey(kind: kind, adaptationType: kind == .adaptation ? relation.type : nil)
        grouped[key, default: []].append((offset, relation))
    }

    let typeOrder = Dictionary(uniqueKeysWithValues: SubjectType.allCases.enumerated().map { ($1, $0) })
    return grouped.map { key, entries in
        let sortedItems = entries
            .sorted { lhs, rhs in
                if lhs.item.order != rhs.item.order {
                    return lhs.item.order < rhs.item.order
                }
                let leftScore = lhs.item.score.isFinite ? lhs.item.score : 0
                let rightScore = rhs.item.score.isFinite ? rhs.item.score : 0
                if leftScore != rightScore {
                    return leftScore > rightScore
                }
                return lhs.offset < rhs.offset
            }
            .map(\.item)
        return SubjectRelationGroup(kind: key.kind, adaptationType: key.adaptationType, items: sortedItems)
    }.sorted { lhs, rhs in
        if lhs.kind.rawValue != rhs.kind.rawValue {
            return lhs.kind.rawValue < rhs.kind.rawValue
        }
        let leftType = lhs.adaptationType.flatMap { typeOrder[$0] } ?? -1
        let rightType = rhs.adaptationType.flatMap { typeOrder[$0] } ?? -1
        return leftType < rightType
    }
}

// MARK: - 系列

/// 作品所在系列：沿前传往前、沿续集往后找到的同类型作品（不含作品本身）。
public struct SubjectSeries: Sendable, Equatable, Hashable {
    /// 从最早到紧挨着的前一部。
    public let before: [SubjectRelationBo]
    /// 从紧挨着的后一部到最晚。
    public let after: [SubjectRelationBo]

    public var isEmpty: Bool {
        before.isEmpty && after.isEmpty
    }

    public init(before: [SubjectRelationBo], after: [SubjectRelationBo]) {
        self.before = before
        self.after = after
    }
}

// MARK: - 阵容摘要

public struct LineupName: Sendable, Equatable, Hashable {
    public let id: Int
    public let name: String
    public let avatarURL: String?

    public init(id: Int, name: String, avatarURL: String?) {
        self.id = id
        self.name = name
        self.avatarURL = avatarURL
    }
}

public struct SubjectLineup: Sendable, Equatable, Hashable {
    public let voiceActors: [LineupName]
    public let studios: [LineupName]

    public init(voiceActors: [LineupName], studios: [LineupName]) {
        self.voiceActors = voiceActors
        self.studios = studios
    }
}

public struct LineupCount: Sendable, Equatable, Hashable {
    public let name: LineupName
    public let works: Int

    public init(name: LineupName, works: Int) {
        self.name = name
        self.works = works
    }
}

public struct Lineup: Sendable, Equatable, Hashable {
    public let voiceActors: [LineupCount]
    public let studios: [LineupCount]

    public init(voiceActors: [LineupCount], studios: [LineupCount]) {
        self.voiceActors = voiceActors
        self.studios = studios
    }
}

public let lineupVoiceLimit = 9
public let lineupStudioLimit = 8

private let countedLineupRoles: Set<CastRole> = [.main, .supporting]

/// 作品阵容提取：仅计主角与配角声优及 `studioPosition` 对应制作方；该类型无阵容概念时返回 `nil`。
public func subjectLineupOf(
    type: SubjectType,
    characters: [RelatedCharacterBo],
    persons: [RelatedPersonBo]
) -> SubjectLineup? {
    guard let studioPosition = subjectTypeSpec(type).studioPosition else { return nil }
    var seenActors = Set<Int>()
    var voiceActors: [LineupName] = []
    for character in characters {
        guard let role = character.role, countedLineupRoles.contains(role) else { continue }
        for actor in character.actors where seenActors.insert(actor.id).inserted {
            voiceActors.append(LineupName(id: actor.id, name: actor.name, avatarURL: actor.images?.avatarURL))
        }
    }
    var seenStudios = Set<Int>()
    var studios: [LineupName] = []
    for person in persons where person.relation == studioPosition && seenStudios.insert(person.id).inserted {
        studios.append(LineupName(id: person.id, name: person.name, avatarURL: person.images?.avatarURL))
    }
    return SubjectLineup(voiceActors: voiceActors, studios: studios)
}

// MARK: - 评分拆分与统计计算

/// 打分时作品所处放送阶段（网页「透视」页放送时间分布）。
public enum AirPhase: String, Codable, Sendable, Equatable, Hashable, CaseIterable {
    case before
    case airing
    case after
}

/// 网页透视页评分拆分的实际组编号与展示顺序。
public let totalCollectGroups: [Int] = [1, 10, 50, 100, 200, 500, 1000, 1001]
public let regdateGroups: [Int] = [10, 30, 180, 365, 730, 1095, 1825]

/// 作品评分按人群维度拆分（每组恒为 1–10 分 10 项计数）。
public struct SubjectRatingSplit: Codable, Sendable, Equatable, Hashable {
    public let byCollection: [CollectionType: [Int]]
    public let byAirPhase: [AirPhase: [Int]]
    public let byTotalCollects: [Int: [Int]]
    public let byRegdate: [Int: [Int]]

    public init(
        byCollection: [CollectionType: [Int]],
        byAirPhase: [AirPhase: [Int]],
        byTotalCollects: [Int: [Int]] = [:],
        byRegdate: [Int: [Int]] = [:]
    ) {
        self.byCollection = byCollection
        self.byAirPhase = byAirPhase
        self.byTotalCollects = byTotalCollects
        self.byRegdate = byRegdate
    }
}

/// 统计面板与卡片计算常量。
public let statsMinRatings = 10
public let statsMinGroupRatings = 20

public struct GroupMean<Key: Hashable & Sendable>: Sendable, Equatable, Hashable {
    public let group: Key
    public let mean: Double
    public let count: Int
    public let counts: [Int]

    public init(group: Key, mean: Double, count: Int, counts: [Int]) {
        self.group = group
        self.mean = mean
        self.count = count
        self.counts = counts
    }
}

/// 争议度分档（左闭右开边界：`1.0 / 1.2 / 1.4 / 1.6`）。
public enum ControversyTier: Int, Sendable, Equatable, Hashable, CaseIterable {
    case unanimous = 0
    case concentrated = 1
    case someDisagreement = 2
    case mixed = 3
    case polarized = 4
}

public struct RatingControversy: Sendable, Equatable, Hashable {
    public let count: Int64
    public let mean: Double
    public let sigma: Double
    public let tier: ControversyTier
    public let gaugePosition: Double
    /// 三大阵营人数：低分（1–4）、中分（5–7）、高分（8–10）。
    public let camps: [Int64]
    public let insideLow: Int
    public let insideHigh: Int
    public let insideShare: Double

    public init(
        count: Int64,
        mean: Double,
        sigma: Double,
        tier: ControversyTier,
        gaugePosition: Double,
        camps: [Int64],
        insideLow: Int,
        insideHigh: Int,
        insideShare: Double
    ) {
        self.count = count
        self.mean = mean
        self.sigma = sigma
        self.tier = tier
        self.gaugePosition = gaugePosition
        self.camps = camps
        self.insideLow = insideLow
        self.insideHigh = insideHigh
        self.insideShare = insideShare
    }
}

public struct ScoreCard: Sendable, Equatable, Hashable {
    public let counts: [Int]
    public let byCollection: [GroupMean<CollectionType>]
    public let mine: Int?

    public init(counts: [Int], byCollection: [GroupMean<CollectionType>], mine: Int?) {
        self.counts = counts
        self.byCollection = byCollection
        self.mine = mine
    }
}

public struct EpisodeHeatCell: Sendable, Equatable, Hashable {
    public let episodeId: Int
    public let sort: Double
    public let comments: Int
    public let watched: Bool

    public init(episodeId: Int, sort: Double, comments: Int, watched: Bool) {
        self.episodeId = episodeId
        self.sort = sort
        self.comments = comments
        self.watched = watched
    }
}

public struct EpisodeHeatCard: Sendable, Equatable, Hashable {
    public let cells: [EpisodeHeatCell]

    public init(cells: [EpisodeHeatCell]) {
        self.cells = cells
    }
}

public struct FlowBranch: Sendable, Equatable, Hashable {
    public let type: CollectionType
    public let count: Int
    public let share: Double

    public init(type: CollectionType, count: Int, share: Double) {
        self.type = type
        self.count = count
        self.share = share
    }
}

public struct FlowCard: Sendable, Equatable, Hashable {
    public let started: Int
    public let branches: [FlowBranch]
    public let wish: Int

    public init(started: Int, branches: [FlowBranch], wish: Int) {
        self.started = started
        self.branches = branches
        self.wish = wish
    }
}

public struct LifelineEpisode: Sendable, Equatable, Hashable {
    public let episodeId: Int
    public let sort: Double
    public let airdate: BangumiSite.CalendarDay
    public let comments: Int

    public init(episodeId: Int, sort: Double, airdate: BangumiSite.CalendarDay, comments: Int) {
        self.episodeId = episodeId
        self.sort = sort
        self.airdate = airdate
        self.comments = comments
    }
}

public enum PaceUnit: Int, Sendable, Equatable, Hashable, CaseIterable {
    case day = 1
    case week = 7
    case month = 30

    public var days: Int { rawValue }
}

public struct CollectPace: Sendable, Equatable, Hashable {
    public let count: Int
    public let unit: PaceUnit

    public init(count: Int, unit: PaceUnit) {
        self.count = count
        self.unit = unit
    }
}

public struct LifelineCard: Sendable, Equatable, Hashable {
    public let phases: [GroupMean<AirPhase>]
    public let episodes: [LifelineEpisode]
    public let ended: Bool
    public let sequels: [SubjectRelationBo]
    public let pace: CollectPace?

    public init(
        phases: [GroupMean<AirPhase>],
        episodes: [LifelineEpisode],
        ended: Bool,
        sequels: [SubjectRelationBo],
        pace: CollectPace?
    ) {
        self.phases = phases
        self.episodes = episodes
        self.ended = ended
        self.sequels = sequels
        self.pace = pace
    }
}

public struct SubjectStats: Sendable, Equatable, Hashable {
    public let score: ScoreCard?
    public let episodeHeat: EpisodeHeatCard?
    public let lifeline: LifelineCard?
    public let flow: FlowCard?
    public let controversy: RatingControversy?
    public let airPhases: [GroupMean<AirPhase>]
    public let totalCollects: [GroupMean<Int>]
    public let regdate: [GroupMean<Int>]
    public let tags: [TagBo]

    public init(
        score: ScoreCard?,
        episodeHeat: EpisodeHeatCard?,
        lifeline: LifelineCard?,
        flow: FlowCard?,
        controversy: RatingControversy?,
        airPhases: [GroupMean<AirPhase>],
        totalCollects: [GroupMean<Int>],
        regdate: [GroupMean<Int>],
        tags: [TagBo]
    ) {
        self.score = score
        self.episodeHeat = episodeHeat
        self.lifeline = lifeline
        self.flow = flow
        self.controversy = controversy
        self.airPhases = airPhases
        self.totalCollects = totalCollects
        self.regdate = regdate
        self.tags = tags
    }
}

public struct SubjectStatsInput: Sendable, Equatable, Hashable {
    public let subject: SubjectBo
    public let split: SubjectRatingSplit?
    public let myRate: Int
    public let episodes: [EpisodeBo]
    public let watchStates: [Int: EpisodeStatus]
    public let series: SubjectSeries?
    public let recentCollectTimesMillis: [Int64]

    public init(
        subject: SubjectBo,
        split: SubjectRatingSplit? = nil,
        myRate: Int = 0,
        episodes: [EpisodeBo] = [],
        watchStates: [Int: EpisodeStatus] = [:],
        series: SubjectSeries? = nil,
        recentCollectTimesMillis: [Int64] = []
    ) {
        self.subject = subject
        self.split = split
        self.myRate = myRate
        self.episodes = episodes
        self.watchStates = watchStates
        self.series = series
        self.recentCollectTimesMillis = recentCollectTimesMillis
    }
}

private let ratingLevels = 10
private let startedCollectionStates: [CollectionType] = [.done, .doing, .onHold, .dropped]
private let dayMillis: Double = 24 * 60 * 60 * 1000

/// 1–10 分分布的加权平均分；无人评分返回 `nil`。
public func meanScoreOf(_ counts: [Int]) -> Double? {
    let total = counts.reduce(Int64(0)) { $0 + Int64($1) }
    guard total > 0 else { return nil }
    var weighted: Double = 0
    for (index, count) in counts.enumerated() {
        weighted += Double(index + 1) * Double(count)
    }
    return weighted / Double(total)
}

/// 评分争议度（总体标准差）；不足 100 票或非法分布返回 `nil`。
public func ratingControversyOf(_ counts: [Int]) -> RatingControversy? {
    guard counts.count == ratingLevels, counts.allSatisfy({ $0 >= 0 }) else { return nil }
    let n = counts.reduce(Int64(0)) { $0 + Int64($1) }
    guard n >= 100, let mean = meanScoreOf(counts) else { return nil }

    var varianceSum: Double = 0
    for (index, count) in counts.enumerated() {
        let diff = Double(index + 1) - mean
        varianceSum += Double(count) * diff * diff
    }
    let sigma = sqrt(varianceSum / Double(n))

    let boundaries: [Double] = [1.0, 1.2, 1.4, 1.6]
    let tierIndex = boundaries.firstIndex(where: { sigma < $0 }) ?? 4
    let tier = ControversyTier.allCases[tierIndex]

    let edges: [Double] = [0.8, 1.0, 1.2, 1.4, 1.6, 2.0]
    let clamped = min(max(sigma, edges[0]), edges[5])
    let slot = (0..<5).first { clamped <= edges[$0 + 1] } ?? 4
    let gaugePosition = (Double(slot) + (clamped - edges[slot]) / (edges[slot + 1] - edges[slot])) / 5.0

    let low = max(Int(ceil(mean - sigma)), 1)
    let high = min(Int(floor(mean + sigma)), 10)
    var inside: Int64 = 0
    if low <= high {
        for score in low...high {
            inside += Int64(counts[score - 1])
        }
    }

    let lowCamp = counts[0..<4].reduce(Int64(0)) { $0 + Int64($1) }
    let midCamp = counts[4..<7].reduce(Int64(0)) { $0 + Int64($1) }
    let highCamp = counts[7..<10].reduce(Int64(0)) { $0 + Int64($1) }

    return RatingControversy(
        count: n,
        mean: mean,
        sigma: sigma,
        tier: tier,
        gaugePosition: gaugePosition,
        camps: [lowCamp, midCamp, highCamp],
        insideLow: low,
        insideHigh: high,
        insideShare: Double(inside) / Double(n)
    )
}

/// 最近收藏速度：按最早一位到 `nowMillis` 的跨度依次以天、周、月四舍五入，少于 2 人或不足 1 人/月返回 `nil`。
public func collectPaceOf(timesMillis: [Int64], nowMillis: Int64) -> CollectPace? {
    guard timesMillis.count >= 2, let earliest = timesMillis.min() else { return nil }
    let spanMillis = nowMillis - earliest
    guard spanMillis > 0 else { return nil }
    let perDay = Double(timesMillis.count) * dayMillis / Double(spanMillis)
    for unit in PaceUnit.allCases {
        let rounded = Int((perDay * Double(unit.days)).rounded())
        if rounded >= 1 {
            return CollectPace(count: rounded, unit: unit)
        }
    }
    return nil
}

/// 作品详情统计面板各卡片的唯一计算入口。
public func subjectStatsOf(
    input: SubjectStatsInput,
    today: BangumiSite.CalendarDay,
    nowMillis: Int64
) -> SubjectStats {
    let mains = EpisodeTracking.mainEpisodes(input.episodes)
    let airedMains = mains.filter { EpisodeTracking.airState(of: $0, today: today) == .aired }
    let metaTagSet = Set(input.subject.metaTags)
    let filteredTags = input.subject.tags
        .filter { !metaTagSet.contains($0.name) && $0.name != input.subject.name && $0.name != input.subject.nameCn }
        .prefix(18)

    return SubjectStats(
        score: buildScoreCard(input),
        episodeHeat: buildEpisodeHeatCard(airedMains: airedMains, watchStates: input.watchStates),
        lifeline: buildLifelineCard(
            input: input,
            airedMains: airedMains,
            ended: !mains.isEmpty && airedMains.count == mains.count,
            nowMillis: nowMillis
        ),
        flow: buildFlowCard(subject: input.subject),
        controversy: ratingControversyOf(input.subject.ratingCounts),
        airPhases: input.split.map { groupMeansOf($0.byAirPhase, order: AirPhase.allCases) } ?? [],
        totalCollects: input.split.map { groupMeansOf($0.byTotalCollects, order: totalCollectGroups) } ?? [],
        regdate: input.split.map { groupMeansOf($0.byRegdate, order: regdateGroups) } ?? [],
        tags: Array(filteredTags)
    )
}

private func groupMeansOf<K: Hashable & Sendable>(
    _ groups: [K: [Int]],
    order: [K]
) -> [GroupMean<K>] {
    order.compactMap { key in
        guard let counts = groups[key],
              counts.count == ratingLevels else {
            return nil
        }
        let total = counts.reduce(Int64(0)) { $0 + Int64($1) }
        guard total >= Int64(statsMinGroupRatings),
              let mean = meanScoreOf(counts) else {
            return nil
        }
        return GroupMean(group: key, mean: mean, count: Int(total), counts: counts)
    }
}

private func buildScoreCard(_ input: SubjectStatsInput) -> ScoreCard? {
    let counts = input.subject.ratingCounts
    guard counts.count == ratingLevels, counts.reduce(0, +) > 0 else { return nil }
    let byCollection = input.split.map { groupMeansOf($0.byCollection, order: startedCollectionStates) } ?? []
    let mine = (1...ratingLevels).contains(input.myRate) ? input.myRate : nil
    return ScoreCard(counts: counts, byCollection: byCollection, mine: mine)
}

private func buildEpisodeHeatCard(
    airedMains: [EpisodeBo],
    watchStates: [Int: EpisodeStatus]
) -> EpisodeHeatCard? {
    let recent = Array(airedMains.suffix(EpisodeTracking.episodeRangeSize))
    guard recent.contains(where: { $0.comment > 0 }) else { return nil }
    let cells = recent.map { episode in
        EpisodeHeatCell(
            episodeId: episode.id,
            sort: episode.sort,
            comments: episode.comment,
            watched: watchStates[episode.id] == .done
        )
    }
    return EpisodeHeatCard(cells: cells)
}

private func buildLifelineCard(
    input: SubjectStatsInput,
    airedMains: [EpisodeBo],
    ended: Bool,
    nowMillis: Int64
) -> LifelineCard? {
    let episodes = airedMains.compactMap { episode -> LifelineEpisode? in
        guard let day = EpisodeTracking.airdate(of: episode) else { return nil }
        return LifelineEpisode(episodeId: episode.id, sort: episode.sort, airdate: day, comments: episode.comment)
    }.sorted { $0.airdate < $1.airdate }
    guard episodes.count >= 2 else { return nil }
    return LifelineCard(
        phases: input.split.map { groupMeansOf($0.byAirPhase, order: AirPhase.allCases) } ?? [],
        episodes: episodes,
        ended: ended,
        sequels: input.series?.after ?? [],
        pace: collectPaceOf(timesMillis: input.recentCollectTimesMillis, nowMillis: nowMillis)
    )
}

private func buildFlowCard(subject: SubjectBo) -> FlowCard? {
    let counts = startedCollectionStates.map { subject.collectionCount(for: $0) }
    let started = counts.reduce(0, +)
    guard started > 0 else { return nil }
    let branches = zip(startedCollectionStates, counts).map { type, count in
        FlowBranch(type: type, count: count, share: Double(count) / Double(started))
    }
    return FlowCard(started: started, branches: branches, wish: subject.collectionWish)
}

/// 作品统计透视当前确认拥有可绘制数据的维度集合（唯一判定：视图层与模块选择器共用，不按条目类型硬编码）。
public func availableStatsData(
    stats: SubjectStats,
    hasSeries: Bool,
    hasRecommendations: Bool
) -> Set<StatsData> {
    var result = Set<StatsData>()
    if stats.score != nil {
        result.insert(.rating)
    }
    if let byCollection = stats.score?.byCollection, !byCollection.isEmpty {
        result.insert(.statusRating)
    }
    if stats.flow != nil {
        result.insert(.collection)
    }
    if stats.lifeline != nil {
        result.insert(.lifeline)
    }
    if stats.episodeHeat != nil {
        result.insert(.episodeDiscussion)
    }
    if hasSeries {
        result.insert(.series)
    }
    if hasRecommendations {
        result.insert(.recommendations)
    }
    if stats.controversy != nil {
        result.insert(.controversy)
    }
    if !stats.airPhases.isEmpty {
        result.insert(.airPhase)
    }
    if !stats.totalCollects.isEmpty {
        result.insert(.totalCollects)
    }
    if !stats.regdate.isEmpty {
        result.insert(.regdate)
    }
    if !stats.tags.isEmpty {
        result.insert(.tags)
    }
    return result
}
