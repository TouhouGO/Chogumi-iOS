import Foundation

/// 生涯统计纯函数输入（本人与他人共用同一份计算入口）。
public struct StatisticsInput: Sendable {
    public let collections: [UserCollectionBo]
    public let watchedMainEpisodes: [Int: Int]
    public let episodesApproximate: Bool
    public let currentYear: Int
    public let displayTimeZone: TimeZone
    public let episodeMarks: EpisodeMarks?
    public let lineups: [Int: SubjectLineup]?

    public init(
        collections: [UserCollectionBo],
        watchedMainEpisodes: [Int: Int] = [:],
        episodesApproximate: Bool = false,
        currentYear: Int,
        displayTimeZone: TimeZone = BangumiSite.displayTimeZone,
        episodeMarks: EpisodeMarks? = nil,
        lineups: [Int: SubjectLineup]? = nil
    ) {
        self.collections = collections
        self.watchedMainEpisodes = watchedMainEpisodes
        self.episodesApproximate = episodesApproximate
        self.currentYear = currentYear
        self.displayTimeZone = displayTimeZone
        self.episodeMarks = episodeMarks
        self.lineups = lineups
    }

    public func calculateCollectionStatistics() -> CollectionStatistics {
        var statusCounts: [CollectionType: Int] = [:]
        var scoreCounts: [Int: Int] = [:]
        var genreCounts: [String: Int] = [:]
        var formCounts: [String: Int] = [:]
        var genreScores: [String: [Int]] = [:]
        var withSubject: [(UserCollectionBo, SubjectBo)] = []

        var ratedCount = 0
        var ratingTotal = 0
        var volumeProgress = 0
        var chapterProgress = 0
        var lengthUpTo13 = 0
        var length14To26 = 0
        var length27To52 = 0
        var lengthOver52 = 0

        var ratedPairs: [RatedPair] = []
        var highRated: [(Int64, RatedSubject)] = []
        var withCover: [UserCollectionBo] = []

        for collection in collections {
            statusCounts[collection.type, default: 0] += 1
            volumeProgress += collection.volStatus
            if EpisodeTracking.tracksCounts(collection.subjectType) {
                chapterProgress += collection.epStatus
            }

            if (1...10).contains(collection.rate) {
                ratedCount += 1
                ratingTotal += collection.rate
                scoreCounts[collection.rate, default: 0] += 1
            }

            guard let subject = collection.subject else { continue }

            if (CareerStatisticsConstants.highScoreMin...10).contains(collection.rate) {
                highRated.append((collection.updatedAtMillis, RatedSubject(subject: subject, score: collection.rate)))
            }
            if subject.coverURL != nil {
                withCover.append(collection)
            }

            let distinctTags = Array(Set(subject.tags.map(\.name)))
            for genre in AnimeTaxonomy.extractGenres(distinctTags) {
                genreCounts[genre, default: 0] += 1
                if (1...10).contains(collection.rate) {
                    genreScores[genre, default: []].append(collection.rate)
                }
            }

            if let form = formOf(subject) {
                formCounts[form, default: 0] += 1
            }

            withSubject.append((collection, subject))

            if subject.type == .anime {
                switch subject.eps ?? 0 {
                case 1...13: lengthUpTo13 += 1
                case 14...26: length14To26 += 1
                case 27...52: length27To52 += 1
                case 53...Int.max: lengthOver52 += 1
                default: break
                }
            }

            if (1...10).contains(collection.rate), subject.ratingScore > 0 {
                ratedPairs.append(
                    RatedPair(
                        subjectId: subject.id,
                        title: subject.displayName,
                        myScore: collection.rate,
                        publicScore: subject.ratingScore
                    )
                )
            }
        }

        let avg: Double? = ratedCount > 0 ? Double(ratingTotal) / Double(ratedCount) : nil
        let done = statusCounts[.done] ?? 0
        let dropped = statusCounts[.dropped] ?? 0
        let finishRate: Int? = (done + dropped) > 0 ? percentOf(count: done, total: done + dropped) : nil

        let watchedEpisodes = watchedMainEpisodes.values.reduce(0) { $0 + max(0, $1) }
        let estimated = episodesApproximate || watchedEpisodes > 0
        let watchMinutes = Int64(watchedEpisodes) * Int64(CareerStatisticsConstants.watchMinutesPerEpisodeFallback)

        let topRated = highRated
            .sorted { lhs, rhs in
                if lhs.1.score != rhs.1.score { return lhs.1.score > rhs.1.score }
                return lhs.0 > rhs.0
            }
            .prefix(CareerStatisticsConstants.topRatedLimit)
            .map(\.1)

        let coverPicks = withCover
            .sorted { lhs, rhs in
                let lr = min(max(lhs.rate, 0), 10)
                let rr = min(max(rhs.rate, 0), 10)
                if lr != rr { return lr > rr }
                let lCore = settledOrOngoing.contains(lhs.type)
                let rCore = settledOrOngoing.contains(rhs.type)
                if lCore != rCore { return lCore && !rCore }
                return lhs.updatedAtMillis > rhs.updatedAtMillis
            }
            .prefix(CareerStatisticsConstants.coverPicksLimit)
            .compactMap(\.subject)

        let genreRatings = genreScores.mapValues { scores -> Double in
            let sum = scores.reduce(0, +)
            return round1(Double(sum) / Double(scores.count))
        }

        let rankedForms = rankedStatistics(from: formCounts)
        var resolvedFormCovers: [String: SubjectBo] = [:]
        for formEntry in rankedForms.prefix(8) {
            if let cover = formCover(collections: collections, form: formEntry.label) {
                resolvedFormCovers[formEntry.label] = cover
            }
        }

        return CollectionStatistics(
            totalCount: collections.count,
            ratedCount: ratedCount,
            averageRating: avg,
            statusCounts: statusCounts,
            scoreCounts: scoreCounts,
            topRated: Array(topRated),
            coverPicks: Array(coverPicks),
            genreCounts: rankedStatistics(from: genreCounts),
            formCounts: rankedForms,
            genreRatings: genreRatings,
            timeMachine: timeMachineOf(withSubject, currentYear: currentYear),
            popularity: popularityOf(withSubject),
            rhythm: episodeMarks.flatMap { watchRhythmOf(collections: collections, marks: $0) },
            lineup: lineups.flatMap { lineupOf(collections: collections, lineups: $0) },
            lengthDistribution: lengthDistributionOf(
                upTo13: lengthUpTo13,
                from14To26: length14To26,
                from27To52: length27To52,
                over52: lengthOver52
            ),
            ratingVerdict: ratingVerdictOf(ratedPairs),
            finishRate: finishRate,
            episodeProgress: watchedEpisodes,
            volumeProgress: volumeProgress,
            chapterProgress: chapterProgress,
            watchTime: WatchTime(
                minutes: Int(clamping: watchMinutes),
                estimated: estimated
            ),
            careerSpan: careerSpan(collections: collections, timeZone: displayTimeZone),
            longestBookSeries: longestSeries(collections: collections),
            formCovers: resolvedFormCovers
        )
    }
}

// MARK: - 生涯故事新增纯函数（§9 单一真源）

/// 最早与最近一条有效收藏的年份区间与跨度天数。
public func careerSpan(
    collections: [UserCollectionBo],
    timeZone: TimeZone = BangumiSite.displayTimeZone
) -> CareerSpan? {
    let timestamps = collections.map(\.updatedAtMillis).filter { $0 > 0 }
    guard let minMillis = timestamps.min(), let maxMillis = timestamps.max() else { return nil }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone

    func calendarDay(atMillis millis: Int64) -> BangumiSite.CalendarDay {
        let date = Date(timeIntervalSince1970: TimeInterval(millis) / 1000.0)
        let comps = calendar.dateComponents([.year, .month, .day, .weekday], from: date)
        let gregorianWeekday = comps.weekday ?? 1
        let iso = gregorianWeekday == 1 ? 7 : gregorianWeekday - 1
        return BangumiSite.CalendarDay(
            year: comps.year ?? 1970,
            month: comps.month ?? 1,
            day: comps.day ?? 1,
            isoWeekday: iso
        )
    }

    let firstDay = calendarDay(atMillis: minMillis)
    let lastDay = calendarDay(atMillis: maxMillis)
    let spanDays = max(1, firstDay.daysUntil(lastDay) + 1)
    return CareerSpan(startYear: firstDay.year, endYear: lastDay.year, days: spanDays)
}

/// 书籍收藏中卷数最多的一套系列（优先 `subject.volumes`，缺失时回落 `collection.volStatus`）。
public func longestSeries(collections: [UserCollectionBo]) -> LongestBookSeries? {
    var best: (collection: UserCollectionBo, subject: SubjectBo, volumes: Int)?
    for collection in collections where collection.subjectType == .book {
        guard let subject = collection.subject else { continue }
        let volumes = (subject.volumes ?? 0) > 0 ? (subject.volumes ?? 0) : collection.volStatus
        guard volumes > 0 else { continue }
        if let current = best {
            if volumes != current.volumes {
                if volumes > current.volumes {
                    best = (collection, subject, volumes)
                }
            } else {
                let lhsSettled = settledOrOngoing.contains(collection.type)
                let rhsSettled = settledOrOngoing.contains(current.collection.type)
                if lhsSettled != rhsSettled {
                    if lhsSettled { best = (collection, subject, volumes) }
                } else if collection.rate != current.collection.rate {
                    if collection.rate > current.collection.rate { best = (collection, subject, volumes) }
                } else if collection.updatedAtMillis > current.collection.updatedAtMillis {
                    best = (collection, subject, volumes)
                }
            }
        } else {
            best = (collection, subject, volumes)
        }
    }
    guard let best else { return nil }
    return LongestBookSeries(subject: best.subject, volumes: best.volumes)
}

/// 某形式下评分最高的一部作品（复用 `formOf` 单一真源，优先有封面、个人分高、大众分高）。
public func formCover(collections: [UserCollectionBo], form: String) -> SubjectBo? {
    let matches = collections.compactMap { collection -> (collection: UserCollectionBo, subject: SubjectBo)? in
        guard let subject = collection.subject, formOf(subject) == form else { return nil }
        return (collection, subject)
    }
    guard !matches.isEmpty else { return nil }
    return matches.max { lhs, rhs in
        let lHasCover = lhs.subject.coverURL != nil
        let rHasCover = rhs.subject.coverURL != nil
        if lHasCover != rHasCover { return !lHasCover && rHasCover }
        if lhs.collection.rate != rhs.collection.rate {
            return lhs.collection.rate < rhs.collection.rate
        }
        if lhs.subject.ratingScore != rhs.subject.ratingScore {
            return lhs.subject.ratingScore < rhs.subject.ratingScore
        }
        if lhs.collection.updatedAtMillis != rhs.collection.updatedAtMillis {
            return lhs.collection.updatedAtMillis < rhs.collection.updatedAtMillis
        }
        return lhs.subject.id > rhs.subject.id
    }?.subject
}

/// 时光机剧照取最早年份的第一部（优先有封面）。
public func oldestSubject(timeMachine: TimeMachine) -> TimeMachineSubjectPick? {
    var best: (year: Int, cellYear: Int, hasCover: Bool, subject: SubjectBo)?
    for cell in timeMachine.cells {
        for subject in cell.subjects {
            let year = yearFromDate(subject.date) ?? cell.decade
            let hasCover = subject.coverURL != nil
            let candidate = (year: year, cellYear: cell.year, hasCover: hasCover, subject: subject)
            if let current = best {
                if candidate.year != current.year {
                    if candidate.year < current.year { best = candidate }
                } else if candidate.hasCover != current.hasCover {
                    if candidate.hasCover { best = candidate }
                } else if candidate.cellYear != current.cellYear {
                    if candidate.cellYear < current.cellYear { best = candidate }
                }
            } else {
                best = candidate
            }
        }
    }
    guard let best else { return nil }
    return TimeMachineSubjectPick(year: best.year, subject: best.subject)
}

/// 时光机中最近年份的作品（`averageLag < 1` 年时用于剧照）。
public func newestSubject(timeMachine: TimeMachine) -> TimeMachineSubjectPick? {
    var best: (year: Int, cellYear: Int, hasCover: Bool, subject: SubjectBo)?
    for cell in timeMachine.cells {
        for subject in cell.subjects {
            let year = yearFromDate(subject.date) ?? cell.decade
            let hasCover = subject.coverURL != nil
            let candidate = (year: year, cellYear: cell.year, hasCover: hasCover, subject: subject)
            if let current = best {
                if candidate.year != current.year {
                    if candidate.year > current.year { best = candidate }
                } else if candidate.hasCover != current.hasCover {
                    if candidate.hasCover { best = candidate }
                } else if candidate.cellYear > current.cellYear {
                    best = candidate
                }
            } else {
                best = candidate
            }
        }
    }
    guard let best else { return nil }
    return TimeMachineSubjectPick(year: best.year, subject: best.subject)
}

/// 完成 / 抛弃 的整数倍数（四舍五入）；无抛弃或完成少于抛弃时返回 `nil`。
public func finishRatio(statusCounts: [CollectionType: Int]) -> Int? {
    let done = statusCounts[.done] ?? 0
    let dropped = statusCounts[.dropped] ?? 0
    guard done > 0, dropped > 0, done >= dropped else { return nil }
    return Int((Double(done) / Double(dropped)).rounded())
}

/// 他人收藏的看过正片数近似（仅逐集推进型条目参与；喂给统计时须将 `episodesApproximate` 置 `true`）。
public func otherWatchedEpisodes(_ collections: [UserCollectionBo]) -> [Int: Int] {
    var result: [Int: Int] = [:]
    for collection in collections where EpisodeTracking.tracksEpisodes(collection.subjectType) && collection.epStatus > 0 {
        result[collection.subjectId] = collection.epStatus
    }
    return result
}

/// 一条收藏是否纳入阵容统计与补拉（看过或在看，且该类型有 `studioPosition`）。
public func countsForLineup(type: CollectionType, subjectType: SubjectType) -> Bool {
    settledOrOngoing.contains(type) && subjectTypeSpec(subjectType).studioPosition != nil
}

/// 统计收藏集合里出现最多的声优与制作公司。
public func lineupOf(
    collections: [UserCollectionBo],
    lineups: [Int: SubjectLineup]
) -> Lineup? {
    let counted = collections
        .filter { countsForLineup(type: $0.type, subjectType: $0.subjectType) }
        .compactMap { lineups[$0.subjectId] }

    func rank(_ extract: (SubjectLineup) -> [LineupName], limit: Int) -> [LineupCount] {
        var people: [Int: LineupName] = [:]
        var works: [Int: Int] = [:]
        for lineup in counted {
            for name in extract(lineup) {
                if people[name.id] == nil {
                    people[name.id] = name
                }
                works[name.id, default: 0] += 1
            }
        }
        return people.values
            .map { LineupCount(name: $0, works: works[$0.id] ?? 0) }
            .sorted { lhs, rhs in
                if lhs.works != rhs.works { return lhs.works > rhs.works }
                return lhs.name.name < rhs.name.name
            }
            .prefix(limit)
            .map { $0 }
    }

    let voiceActors = rank(\.voiceActors, limit: lineupVoiceLimit)
    let studios = rank(\.studios, limit: lineupStudioLimit)
    guard !voiceActors.isEmpty || !studios.isEmpty else { return nil }
    return Lineup(voiceActors: voiceActors, studios: studios)
}

/// 根据本人逐集记录计算观影节奏（年轮、钟点、星期、追新紧密度、观看跨度）。
public func watchRhythmOf(
    collections: [UserCollectionBo],
    marks: EpisodeMarks
) -> WatchRhythm? {
    struct MarkEvent {
        let markedAtMillis: Int64
        let date: BangumiSite.CalendarDay
        let title: String?
    }

    var localCalendar = Calendar(identifier: .gregorian)
    localCalendar.timeZone = marks.timeZone

    func localDateAndHour(atMillis millis: Int64) -> (day: BangumiSite.CalendarDay, hour: Int, isoWeekday: Int) {
        let date = Date(timeIntervalSince1970: TimeInterval(millis) / 1000.0)
        let comps = localCalendar.dateComponents([.year, .month, .day, .hour, .weekday], from: date)
        let gregorianWeekday = comps.weekday ?? 1
        let iso = gregorianWeekday == 1 ? 7 : gregorianWeekday - 1
        let day = BangumiSite.CalendarDay(
            year: comps.year ?? 1970,
            month: comps.month ?? 1,
            day: comps.day ?? 1,
            isoWeekday: iso
        )
        return (day, comps.hour ?? 0, iso)
    }

    var events: [MarkEvent] = []
    var spans: [(Int64, WatchSpan)] = []
    var hours = Array(repeating: 0, count: 24)
    var weekdays = Array(repeating: 0, count: 7)
    var lagTiers = Array(repeating: 0, count: CareerStatisticsConstants.lagTierLimits.count)
    let dayMillis: Double = 86_400_000.0

    for collection in collections {
        let subjectMarks = (marks.bySubject[collection.subjectId] ?? []).filter { $0.markedAtMillis > 0 }
        guard !subjectMarks.isEmpty else { continue }
        let title = collection.subject?.displayName
        let isSeries = (collection.subject?.eps ?? 0) > 1

        var countsPerSecond: [Int64: Int] = [:]
        for mark in subjectMarks {
            countsPerSecond[mark.markedAtMillis / 1_000, default: 0] += 1
        }
        let batchSeconds = Set(countsPerSecond.compactMap { $0.value >= CareerStatisticsConstants.batchMarkMin ? $0.key : nil })

        var anyLive = false
        var perDay: [BangumiSite.CalendarDay: Int] = [:]
        var maxMarkedAt: Int64 = 0

        for mark in subjectMarks {
            let local = localDateAndHour(atMillis: mark.markedAtMillis)
            events.append(MarkEvent(markedAtMillis: mark.markedAtMillis, date: local.day, title: title))
            perDay[local.day, default: 0] += 1
            if mark.markedAtMillis > maxMarkedAt {
                maxMarkedAt = mark.markedAtMillis
            }
            if batchSeconds.contains(mark.markedAtMillis / 1_000) {
                continue
            }
            anyLive = true
            if (0..<24).contains(local.hour) {
                hours[local.hour] += 1
            }
            if (1...7).contains(local.isoWeekday) {
                weekdays[local.isoWeekday - 1] += 1
            }
            if isSeries, let airdate = mark.airdate {
                let sinceAir = Double(max(0, mark.markedAtMillis - airdate.startOfDayMillis)) / dayMillis
                if let tier = CareerStatisticsConstants.lagTierLimits.firstIndex(where: { sinceAir < Double($0) }) {
                    lagTiers[tier] += 1
                }
            }
        }

        if collection.type == .done, isSeries, let title, subjectMarks.count >= 2, anyLive,
           let startDay = perDay.keys.min(), let endDay = perDay.keys.max() {
            spans.append(
                (
                    maxMarkedAt,
                    WatchSpan(
                        subjectId: collection.subjectId,
                        title: title,
                        start: startDay,
                        end: endDay,
                        days: perDay
                    )
                )
            )
        }
    }

    guard !events.isEmpty else { return nil }

    let sortedEvents = events.sorted { $0.markedAtMillis < $1.markedAtMillis }
    var byDay: [BangumiSite.CalendarDay: [MarkEvent]] = [:]
    for event in sortedEvents {
        byDay[event.date, default: []].append(event)
    }
    var byYear: [Int: [(BangumiSite.CalendarDay, WatchDay)]] = [:]
    for (day, dayEvents) in byDay {
        var seenTitles = Set<String>()
        var titles: [String] = []
        for event in dayEvents {
            if let title = event.title, seenTitles.insert(title).inserted {
                titles.append(title)
            }
        }
        byYear[day.year, default: []].append((day, WatchDay(episodes: dayEvents.count, titles: titles)))
    }
    let rings: [YearRing] = byYear.keys.sorted().compactMap { year in
        let entries = (byYear[year] ?? []).sorted { $0.0 < $1.0 }
        guard let busiest = entries.max(by: { lhs, rhs in
            if lhs.1.episodes != rhs.1.episodes { return lhs.1.episodes < rhs.1.episodes }
            return lhs.0 > rhs.0
        }) else {
            return nil
        }
        let dayMap = Dictionary(uniqueKeysWithValues: entries)
        let totalEpisodes = entries.reduce(0) { $0 + $1.1.episodes }
        return YearRing(
            year: year,
            days: dayMap,
            episodes: totalEpisodes,
            activeDays: entries.count,
            longestStreak: longestStreakOf(entries.map(\.0)),
            busiestDay: busiest.0
        )
    }

    let lengths = spans.map(\.1.length).sorted()
    let liveTotal = hours.reduce(0, +)
    let nightCount = CareerStatisticsConstants.nightHours.reduce(0) { $0 + hours[$1] }
    let nightShare: Int? = liveTotal == 0 ? nil : percentOf(count: nightCount, total: liveTotal)
    let lagTotal = lagTiers.reduce(0, +)
    let chaseCount = lagTiers.prefix(CareerStatisticsConstants.chaseTiers).reduce(0, +)
    let chaseShare: Int? = lagTotal > 0 ? percentOf(count: chaseCount, total: lagTotal) : nil
    let topSpans = spans
        .sorted { $0.0 > $1.0 }
        .prefix(CareerStatisticsConstants.spanLanes)
        .map(\.1)

    return WatchRhythm(
        rings: rings,
        hours: hours,
        weekdays: weekdays,
        nightShare: nightShare,
        lagTiers: lagTiers,
        chaseShare: chaseShare,
        spans: Array(topSpans),
        medianSpanDays: lengths.isEmpty ? nil : lengths[lengths.count / 2]
    )
}

// MARK: - Private Helpers

private let settledOrOngoing: Set<CollectionType> = [.done, .doing]

private struct RatedPair {
    let subjectId: Int
    let title: String
    let myScore: Int
    let publicScore: Double
}

private func round1(_ value: Double) -> Double {
    (value * 10.0).rounded() / 10.0
}

private func ratingVerdictOf(_ pairs: [RatedPair]) -> RatingVerdict? {
    guard pairs.count >= CareerStatisticsConstants.minRatedForVerdict else { return nil }
    let myAverage = round1(Double(pairs.reduce(0) { $0 + $1.myScore }) / Double(pairs.count))
    let publicAverage = round1(pairs.reduce(0.0) { $0 + $1.publicScore } / Double(pairs.count))
    let works = pairs.map { pair in
        RatedWork(
            subjectId: pair.subjectId,
            title: pair.title,
            myScore: pair.myScore,
            publicScore: round1(pair.publicScore),
            gap: round1(Double(pair.myScore) - pair.publicScore)
        )
    }
    return RatingVerdict(
        ratedCount: pairs.count,
        myAverage: myAverage,
        publicAverage: publicAverage,
        gap: round1(myAverage - publicAverage),
        works: works
    )
}

private func lengthDistributionOf(
    upTo13: Int,
    from14To26: Int,
    from27To52: Int,
    over52: Int
) -> LengthDistribution? {
    guard upTo13 + from14To26 + from27To52 + over52 > 0 else { return nil }
    return LengthDistribution(upTo13: upTo13, from14To26: from14To26, from27To52: from27To52, over52: over52)
}

private func timeMachineOf(
    _ collections: [(UserCollectionBo, SubjectBo)],
    currentYear: Int
) -> TimeMachine {
    struct Dated {
        let collection: UserCollectionBo
        let subject: SubjectBo
        let aired: Int
        let collected: Int
    }

    let dated: [Dated] = collections.compactMap { collection, subject in
        guard let aired = yearFromDate(subject.date), collection.updatedAtMillis > 0 else { return nil }
        let collected = BangumiSite.businessDate(atMillis: collection.updatedAtMillis).year
        return Dated(collection: collection, subject: subject, aired: aired, collected: collected)
    }

    let lags = dated
        .filter { $0.collection.type == .done }
        .map { max(0, $0.collected - $0.aired) }
    let averageLag: Double? = lags.isEmpty ? nil : round1(Double(lags.reduce(0, +)) / Double(lags.count))

    let minRecentYear = currentYear - CareerStatisticsConstants.timeMachineYears + 1
    let recent = dated.filter { (minRecentYear...currentYear).contains($0.collected) }
    guard let earliestCollected = recent.map(\.collected).min() else {
        return TimeMachine(averageLag: averageLag)
    }

    struct CellKey: Hashable {
        let decade: Int
        let year: Int
    }

    var grouped: [CellKey: [Dated]] = [:]
    for row in recent {
        grouped[CellKey(decade: decadeOf(row.aired), year: row.collected), default: []].append(row)
    }
    let cells = grouped.map { key, rows in
        TimeMachineCell(
            decade: key.decade,
            year: key.year,
            subjects: rows.sorted { $0.collection.updatedAtMillis > $1.collection.updatedAtMillis }.map(\.subject)
        )
    }.sorted { lhs, rhs in
        if lhs.decade != rhs.decade { return lhs.decade < rhs.decade }
        return lhs.year < rhs.year
    }

    let decades = Array(Set(cells.map(\.decade))).sorted()
    let years = Array(earliestCollected...currentYear)
    return TimeMachine(years: years, decades: decades, cells: cells, averageLag: averageLag)
}

private func popularityOf(_ collections: [(UserCollectionBo, SubjectBo)]) -> Popularity? {
    let known = collections
        .filter { $0.1.collectionTotal > 0 }
        .sorted { $0.1.collectionTotal < $1.1.collectionTotal }
    guard !known.isEmpty else { return nil }

    let tierCount = CareerStatisticsConstants.rankTierLimits.count + 1
    var tiers = Array(repeating: 0, count: tierCount)
    for (_, subject) in collections {
        let rank = subject.ratingRank
        let index: Int
        if rank <= 0 {
            index = CareerStatisticsConstants.rankTierLimits.count
        } else {
            index = CareerStatisticsConstants.rankTierLimits.firstIndex(where: { rank <= $0 })
                ?? (CareerStatisticsConstants.rankTierLimits.count - 1)
        }
        tiers[index] += 1
    }

    let points = known.map { collection, subject in
        PopularityPoint(
            subjectId: subject.id,
            title: subject.displayName,
            members: subject.collectionTotal,
            status: collection.type
        )
    }
    let niche = Array(known.map(\.1).filter { $0.coverURL != nil }.prefix(CareerStatisticsConstants.nichePicks))
    return Popularity(
        points: points,
        medianMembers: known[known.count / 2].1.collectionTotal,
        niche: niche,
        rankTiers: tiers
    )
}

private func rankedStatistics(from map: [String: Int]) -> [RankedStatistic] {
    map.map { RankedStatistic(label: $0.key, count: $0.value) }
        .sorted { lhs, rhs in
            if lhs.count != rhs.count { return lhs.count > rhs.count }
            return lhs.label < rhs.label
        }
}

private func yearFromDate(_ raw: String?) -> Int? {
    guard let raw else { return nil }
    let prefix = raw.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
    guard let year = Int(prefix), (1...9999).contains(year) else { return nil }
    return year
}

private let formTagsByType: [SubjectType: [String]] = [
    .anime: ["TV", "剧场版", "OVA", "OAD", "WEB", "动态漫", "泡面番", "特摄", "短片"],
    .book: ["漫画", "轻小说", "小说", "画集", "绘本", "写真"],
    .music: ["迷你专辑", "专辑", "单曲", "原声", "角色歌", "同人音乐"],
    .game: ["PC", "Switch", "PS5", "PS4", "Xbox", "手游", "街机", "掌机"],
    .real: ["电视剧", "电影", "综艺", "纪录片", "舞台剧"],
]

/// 从条目的元标签、用户标签与平台字段识别首个命中的内容形式（全仓唯一真源）。
public func formOf(_ subject: SubjectBo) -> String? {
    guard let candidates = formTagsByType[subject.type] else { return nil }
    let haystack = subject.metaTags + subject.tags.map(\.name) + [subject.platform]
    return candidates.first { candidate in
        haystack.contains { $0.range(of: candidate, options: .caseInsensitive) != nil }
    }
}

private func longestStreakOf(_ dates: [BangumiSite.CalendarDay]) -> Int {
    var best = 0
    var current = 0
    var previous: BangumiSite.CalendarDay?
    for date in dates {
        if let previous, previous.addingDays(1) == date {
            current += 1
        } else {
            current = 1
        }
        if current > best {
            best = current
        }
        previous = date
    }
    return best
}
