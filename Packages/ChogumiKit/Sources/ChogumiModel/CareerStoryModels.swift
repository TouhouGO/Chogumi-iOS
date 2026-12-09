import Foundation

/// 收藏时间跨度（最早与最近一条有效收藏的年份及自然日天数）。
public struct CareerSpan: Sendable, Equatable, Hashable {
    public let startYear: Int
    public let endYear: Int
    public let days: Int

    public init(startYear: Int, endYear: Int, days: Int) {
        self.startYear = startYear
        self.endYear = endYear
        self.days = max(1, days)
    }

    public var yearRangeText: String {
        startYear == endYear ? "\(String(startYear))" : "\(String(startYear)) — \(String(endYear))"
    }
}

/// 书架章展示的最长一套书籍系列。
public struct LongestBookSeries: Sendable, Equatable, Hashable {
    public let subject: SubjectBo
    public let volumes: Int

    public init(subject: SubjectBo, volumes: Int) {
        self.subject = subject
        self.volumes = volumes
    }
}

/// 时光机剧照条目（带解析出的发行/首播年份）。
public struct TimeMachineSubjectPick: Sendable, Equatable, Hashable {
    public let year: Int
    public let subject: SubjectBo

    public init(year: Int, subject: SubjectBo) {
        self.year = year
        self.subject = subject
    }
}

/// 故事式生涯回顾的内容域选择（「全部」或五个具体内容域）。
public enum CareerStoryDomain: String, CaseIterable, Hashable, Identifiable, Sendable {
    case all
    case anime
    case book
    case game
    case music
    case real

    public var id: Self { self }

    public var subjectType: SubjectType? {
        switch self {
        case .all: nil
        case .anime: .anime
        case .book: .book
        case .game: .game
        case .music: .music
        case .real: .real
        }
    }

    public static func from(_ subjectType: SubjectType?) -> CareerStoryDomain {
        switch subjectType {
        case nil, .unknown: .all
        case .anime: .anime
        case .book: .book
        case .game: .game
        case .music: .music
        case .real: .real
        }
    }
}

/// 故事式生涯回顾的全部 16 个章节标识（唯一编排真源）。
public enum CareerStoryChapterID: String, CaseIterable, Hashable, Identifiable, Sendable {
    case opening
    case doneCount
    case watchTime
    case bookshelf
    case finishRate
    case yearRing
    case watchHours
    case chaseLag
    case ratingTaste
    case topRated
    case genreMap
    case formStamps
    case niche
    case timeMachine
    case lineup
    case persona

    public var id: Self { self }

    /// 是否依赖本人逐集观看记录（他人模式强制跳过）。
    public var requiresEpisodeRhythm: Bool {
        switch self {
        case .yearRing, .watchHours, .chaseLag:
            true
        default:
            false
        }
    }
}

/// 形式邮票章单枚邮票的领域数据。
public struct CareerFormStampEntry: Identifiable, Sendable, Equatable, Hashable {
    public let id: String
    public let domain: SubjectType
    public let formName: String
    public let count: Int
    public let coverSubject: SubjectBo?

    public init(
        id: String,
        domain: SubjectType,
        formName: String,
        count: Int,
        coverSubject: SubjectBo?
    ) {
        self.id = id
        self.domain = domain
        self.formName = formName
        self.count = count
        self.coverSubject = coverSubject
    }
}

/// 时光机年代汇总行。
public struct CareerDecadeRow: Identifiable, Sendable, Equatable, Hashable {
    public let decade: Int
    public let count: Int

    public var id: Int { decade }

    public init(decade: Int, count: Int) {
        self.decade = decade
        self.count = count
    }
}

/// 故事式生涯回顾章节编排、可用性判定与跨章领域推导（单一真源）。
public enum CareerStoryPlanner {
    /// 各内容域固定的章节顺序（严格对齐规格 §5.6）。
    public static func chapterOrder(for domain: CareerStoryDomain) -> [CareerStoryChapterID] {
        switch domain {
        case .all, .anime:
            [
                .opening,
                .doneCount,
                .watchTime,
                .yearRing,
                .watchHours,
                .chaseLag,
                .ratingTaste,
                .topRated,
                .genreMap,
                .formStamps,
                .niche,
                .timeMachine,
                .lineup,
                .persona,
            ]
        case .real:
            [
                .opening,
                .doneCount,
                .watchTime,
                .yearRing,
                .watchHours,
                .chaseLag,
                .formStamps,
                .ratingTaste,
                .topRated,
                .niche,
                .timeMachine,
                .persona,
            ]
        case .book:
            [
                .opening,
                .doneCount,
                .bookshelf,
                .finishRate,
                .ratingTaste,
                .topRated,
                .genreMap,
                .formStamps,
                .niche,
                .timeMachine,
                .persona,
            ]
        case .game:
            [
                .opening,
                .doneCount,
                .finishRate,
                .formStamps,
                .ratingTaste,
                .topRated,
                .niche,
                .timeMachine,
                .persona,
            ]
        case .music:
            [
                .opening,
                .doneCount,
                .formStamps,
                .ratingTaste,
                .topRated,
                .niche,
                .timeMachine,
                .persona,
            ]
        }
    }

    /// 获取有收藏的内容域列表（不含 `.all`）。
    public static func nonEmptySubjectDomains(in statistics: CareerStatistics) -> [SubjectType] {
        SubjectType.contentDomains.filter { (statistics.byType[$0]?.totalCount ?? 0) > 0 }
    }

    /// 决定初始默认内容域：多域默认「全部」，仅单一内容域有收藏时直接进入该域。
    public static func initialDomain(in statistics: CareerStatistics) -> CareerStoryDomain {
        let nonEmpty = nonEmptySubjectDomains(in: statistics)
        if nonEmpty.count == 1, let only = nonEmpty.first {
            return CareerStoryDomain.from(only)
        }
        return .all
    }

    /// 是否在片头显示内容域切换条（仅单一内容域有收藏时隐藏）。
    public static func showsDomainSwitcher(in statistics: CareerStatistics) -> Bool {
        nonEmptySubjectDomains(in: statistics).count > 1
    }

    /// 某内容域在切换条中是否可点。
    public static func isDomainEnabled(_ domain: CareerStoryDomain, in statistics: CareerStatistics) -> Bool {
        switch domain {
        case .all:
            statistics.overall.totalCount > 0
        default:
            statistics.collection(for: domain).totalCount > 0
        }
    }

    /// 判定单章在指定内容域、本人/他人及评分开关下是否可用（缺数据整章跳过，不画空态）。
    public static func isAvailable(
        _ chapter: CareerStoryChapterID,
        domain: CareerStoryDomain,
        statistics: CareerStatistics,
        isSelf: Bool,
        publicRatings: Bool = true
    ) -> Bool {
        guard chapterOrder(for: domain).contains(chapter) else { return false }
        let stats = statistics.collection(for: domain)
        guard stats.totalCount > 0 else { return false }

        switch chapter {
        case .opening, .doneCount, .persona:
            return true

        case .watchTime:
            switch domain {
            case .all:
                return stats.watchTime.minutes > 0
                    || stats.episodeProgress > 0
                    || stats.volumeProgress > 0
                    || stats.chapterProgress > 0
            case .anime, .real:
                return stats.watchTime.minutes > 0 || stats.episodeProgress > 0
            case .book, .game, .music:
                return false
            }

        case .bookshelf:
            guard domain == .book else { return false }
            return stats.volumeProgress > 0 || stats.chapterProgress > 0

        case .finishRate:
            guard domain == .book || domain == .game else { return false }
            let done = stats.statusCounts[.done] ?? 0
            let dropped = stats.statusCounts[.dropped] ?? 0
            return (done + dropped) >= 5 && stats.finishRate != nil

        case .yearRing:
            guard isSelf else { return false }
            return !(stats.rhythm?.rings.filter { $0.activeDays > 0 }.isEmpty ?? true)

        case .watchHours:
            guard isSelf, let rhythm = stats.rhythm else { return false }
            return rhythm.nightShare != nil && rhythm.hours.reduce(0, +) > 0

        case .chaseLag:
            guard isSelf, let rhythm = stats.rhythm else { return false }
            return rhythm.chaseShare != nil && rhythm.lagTiers.reduce(0, +) > 0

        case .ratingTaste:
            return stats.ratedCount > 0

        case .topRated:
            return !stats.topRated.isEmpty

        case .genreMap:
            return !stats.genreCounts.isEmpty

        case .formStamps:
            return totalDistinctFormsCount(for: domain, statistics: statistics) >= 2
                && !formStamps(for: domain, statistics: statistics).isEmpty

        case .niche:
            guard publicRatings, let pop = stats.popularity else { return false }
            return !pop.points.isEmpty

        case .timeMachine:
            return !stats.timeMachine.cells.isEmpty && !stats.timeMachine.decades.isEmpty

        case .lineup:
            guard let lineup = stats.lineup else { return false }
            return !lineup.voiceActors.isEmpty || !lineup.studios.isEmpty
        }
    }

    /// 某内容域实际可播放的章节列表。
    public static func availableChapters(
        for domain: CareerStoryDomain,
        statistics: CareerStatistics,
        isSelf: Bool,
        publicRatings: Bool = true
    ) -> [CareerStoryChapterID] {
        chapterOrder(for: domain).filter {
            isAvailable(
                $0,
                domain: domain,
                statistics: statistics,
                isSelf: isSelf,
                publicRatings: publicRatings
            )
        }
    }

    /// 统计当前内容域（或全部域去重）命中的形式种类总数。
    public static func totalDistinctFormsCount(
        for domain: CareerStoryDomain,
        statistics: CareerStatistics
    ) -> Int {
        switch domain {
        case .all:
            let forms = SubjectType.contentDomains.flatMap { type in
                (statistics.byType[type]?.formCounts ?? []).map { "\(type.rawValue):\($0.label)" }
            }
            if !forms.isEmpty {
                return Set(forms).count
            }
            return statistics.overall.formCounts.count
        default:
            return statistics.collection(for: domain).formCounts.count
        }
    }

    /// 生成「形式」邮票章的邮票列表：
    /// - 「全部」且多域命中形式：每域一枚（按该域完成数降序，主力域放首位压在最上层）；
    /// - 单一内容域（或「全部」里仅一个域有形式）：该域前 4 种形式各一枚。
    public static func formStamps(
        for domain: CareerStoryDomain,
        statistics: CareerStatistics
    ) -> [CareerFormStampEntry] {
        if case .all = domain {
            let rankedTypes = rankedSubjectTypes(in: statistics)
            let perDomain: [CareerFormStampEntry] = rankedTypes.compactMap { type in
                guard let typeStats = statistics.byType[type],
                      let topForm = typeStats.formCounts.first else {
                    return nil
                }
                return CareerFormStampEntry(
                    id: "\(type.rawValue):\(topForm.label)",
                    domain: type,
                    formName: topForm.label,
                    count: topForm.count,
                    coverSubject: typeStats.formCovers[topForm.label]
                        ?? typeStats.topRated.first?.subject
                        ?? typeStats.coverPicks.first
                )
            }
            if perDomain.count >= 2 {
                return perDomain
            }
            if let onlyType = perDomain.first?.domain,
               let onlyStats = statistics.byType[onlyType] {
                return singleDomainStamps(for: onlyType, stats: onlyStats, limit: 3)
            }
            return []
        }

        guard let type = domain.subjectType else { return [] }
        let stats = statistics.collection(for: domain)
        return singleDomainStamps(for: type, stats: stats, limit: 4)
    }

    /// 主力内容域（按已完成数降序，平票遵循 `SubjectType.contentDomains`）。
    public static func primarySubjectType(in statistics: CareerStatistics) -> SubjectType {
        rankedSubjectTypes(in: statistics).first ?? .anime
    }

    /// 按已完成数降序排列所有有收藏的内容域。
    public static func rankedSubjectTypes(in statistics: CareerStatistics) -> [SubjectType] {
        let counts = statistics.byType.mapValues(\.statusCounts)
        return CareerPortrait.rankedLadders(from: counts).map(\.type)
    }

    /// 推导指定内容域的生涯画像（复用 `CareerPortrait.classifyPersona` 单一真源）。
    public static func persona(
        for domain: CareerStoryDomain,
        statistics: CareerStatistics,
        publicRatings: Bool
    ) -> CareerPersona {
        let stats = statistics.collection(for: domain)
        let targetType: SubjectType
        let topGenre: String?
        switch domain {
        case .all:
            targetType = primarySubjectType(in: statistics)
            topGenre = statistics.byType[targetType]?.genreCounts.first?.label
                ?? statistics.overall.genreCounts.first?.label
        default:
            targetType = domain.subjectType ?? .anime
            topGenre = stats.genreCounts.first?.label
        }
        let verdict = publicRatings ? stats.ratingVerdict : nil
        return CareerPortrait.classifyPersona(
            totalCount: stats.totalCount,
            topType: targetType,
            topGenre: topGenre,
            ratingVerdict: verdict
        )
    }

    /// 将 `TimeMachine` 汇总为按年代升序排列的条形统计行。
    public static func decadeRows(from timeMachine: TimeMachine) -> [CareerDecadeRow] {
        var countsByDecade: [Int: Int] = [:]
        for cell in timeMachine.cells {
            countsByDecade[cell.decade, default: 0] += cell.subjects.count
        }
        return timeMachine.decades
            .sorted()
            .compactMap { decade in
                let count = countsByDecade[decade] ?? 0
                return count > 0 ? CareerDecadeRow(decade: decade, count: count) : nil
            }
    }

    /// 最常回去的年代（优先除最近年代外的最高峰，若全在单年代则取总量最高）。
    public static func topDecade(from rows: [CareerDecadeRow]) -> Int? {
        guard !rows.isEmpty else { return nil }
        return rows.max { lhs, rhs in
            if lhs.count != rhs.count { return lhs.count < rhs.count }
            return lhs.decade > rhs.decade
        }?.decade
    }

    /// 按用户资料的五域计数决定他人统计需拉取哪些内容域：
    /// - 仅在资料新鲜或已刷新成功（`profileRefreshFailed == false`）且 `subjectStats` 非空时才按非零域裁剪；
    /// - 若资料仅命中过期缓存且后续刷新失败，则保守拉取全部五域，避免漏掉对方新增的内容域。
    public static func domainsToFetch(
        subjectStats: [SubjectType: [CollectionType: Int]],
        profileRefreshFailed: Bool
    ) -> [SubjectType] {
        guard !profileRefreshFailed else { return SubjectType.contentDomains }
        let nonEmpty = SubjectType.contentDomains.filter { type in
            StatusLadder.of(subjectStats[type] ?? [:]).total > 0
        }
        return nonEmpty.isEmpty ? SubjectType.contentDomains : nonEmpty
    }

    private static func singleDomainStamps(
        for type: SubjectType,
        stats: CollectionStatistics,
        limit: Int
    ) -> [CareerFormStampEntry] {
        stats.formCounts.prefix(limit).enumerated().map { index, item in
            let fallbackCover = stats.coverPicks.isEmpty
                ? stats.topRated.first?.subject
                : stats.coverPicks[index % stats.coverPicks.count]
            return CareerFormStampEntry(
                id: "\(type.rawValue):\(item.label)",
                domain: type,
                formName: item.label,
                count: item.count,
                coverSubject: stats.formCovers[item.label] ?? fallbackCover
            )
        }
    }
}
