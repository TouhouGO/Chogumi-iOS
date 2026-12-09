import Foundation

/// 主 App 侧小组件快照纯函数构建器：
/// - 全部「待看」归类、排序与下一话判定严格复用 `EpisodeTracking` 单一真源，与「今日」页保持 100% 同序；
/// - 全程显式注入 `nowMillis`、`allowNsfw` 与 URL/文案闭包，无隐式时钟读取与网络边界泄漏；
/// - 一次预生成未来 24 小时内的多帧待看快照（最多 12 帧）与 7 日放送表，支撑扩展零刷新跨开播与跨 04:00 切日翻页。
public enum WidgetSnapshotBuilder {
    public static let maxToWatchFrames = 12
    public static let frameHorizonMillis: Int64 = 24 * 60 * 60 * 1000
    public static let airingDayHorizon = 7

    private static let fourAMMinute = AiringMinute(minutes: airingDayStartMinute)

    public struct Input: Sendable {
        public let nowMillis: Int64
        public let account: WidgetSnapshotAccount
        public let allowNsfw: Bool
        public let accent: WidgetAccentPair
        public let homeURL: String
        public let calendarURL: String
        public let homeItems: [HomeProgressItemBo]
        public let collections: [UserCollectionBo]
        public let cachedEpisodesBySubject: [Int: [EpisodeBo]]
        public let watchStates: [Int: [Int: EpisodeStatus]]
        public let latestWatchedAt: [Int: Int64]
        public let watchedTodayCount: Int?
        public let calendar: [Int: [CalendarItemBo]]
        public let broadcastStarts: [Int: Int64]
        public let coverFilesBySubject: [Int: String]
        public let posterCoverFilesBySubject: [Int: String]
        public let pendingEpisodes: Set<WidgetPendingEpisode>
        public let failures: [WidgetWriteFailure]

        public init(
            nowMillis: Int64,
            account: WidgetSnapshotAccount,
            allowNsfw: Bool,
            accent: WidgetAccentPair,
            homeURL: String,
            calendarURL: String,
            homeItems: [HomeProgressItemBo] = [],
            collections: [UserCollectionBo] = [],
            cachedEpisodesBySubject: [Int: [EpisodeBo]] = [:],
            watchStates: [Int: [Int: EpisodeStatus]] = [:],
            latestWatchedAt: [Int: Int64] = [:],
            watchedTodayCount: Int? = nil,
            calendar: [Int: [CalendarItemBo]] = [:],
            broadcastStarts: [Int: Int64] = [:],
            coverFilesBySubject: [Int: String] = [:],
            posterCoverFilesBySubject: [Int: String] = [:],
            pendingEpisodes: Set<WidgetPendingEpisode> = [],
            failures: [WidgetWriteFailure] = []
        ) {
            self.nowMillis = nowMillis
            self.account = account
            self.allowNsfw = allowNsfw
            self.accent = accent
            self.homeURL = homeURL
            self.calendarURL = calendarURL
            self.homeItems = homeItems
            self.collections = collections
            self.cachedEpisodesBySubject = cachedEpisodesBySubject
            self.watchStates = watchStates
            self.latestWatchedAt = latestWatchedAt
            self.watchedTodayCount = watchedTodayCount
            self.calendar = calendar
            self.broadcastStarts = broadcastStarts
            self.coverFilesBySubject = coverFilesBySubject
            self.posterCoverFilesBySubject = posterCoverFilesBySubject
            self.pendingEpisodes = pendingEpisodes
            self.failures = failures
        }
    }

    public struct Formatters: Sendable {
        public let subjectURL: @Sendable (Int) -> String
        public let titleOf: @Sendable (SubjectBo) -> String
        public let episodeLabel: @Sendable (Double) -> String
        public let weekdayLabel: @Sendable (Int) -> String
        public let watchersLabel: @Sendable (Int) -> String?

        public init(
            subjectURL: @escaping @Sendable (Int) -> String,
            titleOf: @escaping @Sendable (SubjectBo) -> String = { subject in
                let trimmed = subject.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
                return trimmed.isEmpty ? "作品 #\(String(subject.id))" : trimmed
            },
            episodeLabel: @escaping @Sendable (Double) -> String = { sort in
                let formatted = formatEpisodeSort(sort)
                return formatted.isEmpty ? "" : "第 \(formatted) 集"
            },
            weekdayLabel: @escaping @Sendable (Int) -> String = { isoWeekday in
                switch isoWeekday {
                case 1: "周一"
                case 2: "周二"
                case 3: "周三"
                case 4: "周四"
                case 5: "周五"
                case 6: "周六"
                case 7: "周日"
                default: ""
                }
            },
            watchersLabel: @escaping @Sendable (Int) -> String? = { watchers in
                guard watchers > 0 else { return nil }
                if watchers >= 1000 {
                    let rounded = (Double(watchers) / 100.0).rounded() / 10.0
                    let text = rounded.truncatingRemainder(dividingBy: 1) == 0
                        ? String(Int(rounded))
                        : String(format: "%.1f", rounded)
                    return "\(text)k 在看"
                }
                return "\(String(watchers)) 在看"
            }
        ) {
            self.subjectURL = subjectURL
            self.titleOf = titleOf
            self.episodeLabel = episodeLabel
            self.weekdayLabel = weekdayLabel
            self.watchersLabel = watchersLabel
        }
    }

    /// 构建一份完整的小组件快照；未登录时仅生成 7 日公开放送表，待看与继续看保持为空。
    public static func build(
        input: Input,
        formatters: Formatters
    ) -> WidgetSnapshot {
        let filteredCalendar = filterCalendar(input.calendar, allowNsfw: input.allowNsfw)
        let todayAiringDate = airingDate(atMillis: input.nowMillis)

        guard input.account.isSignedIn else {
            let publicWeek = calendarWeek(
                calendar: filteredCalendar,
                followed: [],
                today: todayAiringDate,
                broadcastStarts: input.broadcastStarts
            )
            let airingDays = buildAiringDays(
                startDate: todayAiringDate,
                week: publicWeek,
                followed: [],
                nextEpisodeBySubject: [:],
                formatters: formatters
            )
            return WidgetSnapshot(
                generatedAtMillis: input.nowMillis,
                account: .signedOut,
                accent: input.accent,
                homeURL: input.homeURL,
                calendarURL: input.calendarURL,
                toWatchFrames: [],
                airingDays: airingDays,
                continueCandidates: [],
                pendingEpisodes: [],
                failures: []
            )
        }

        let filteredCollections = input.allowNsfw
            ? input.collections
            : input.collections.filter { !($0.subject?.nsfw ?? false) }
        let filteredHomeItems = input.allowNsfw
            ? input.homeItems
            : input.homeItems.filter { !$0.subject.nsfw }

        let resolvedEntries = resolveTrackedEntries(
            homeItems: filteredHomeItems,
            collections: filteredCollections,
            cachedEpisodesBySubject: input.cachedEpisodesBySubject,
            watchStates: input.watchStates
        )

        let doingAnimeAndReal = filteredCollections.filter { collection in
            guard collection.type == .doing else { return false }
            let type = collection.subject?.type.concreteOrNil
                ?? collection.subjectType.concreteOrNil
                ?? .unknown
            return type == .anime || type == .real
        }
        var episodesForFollowed: [Int: [EpisodeBo]] = [:]
        episodesForFollowed.reserveCapacity(resolvedEntries.count)
        for entry in resolvedEntries {
            episodesForFollowed[entry.subject.id] = entry.episodes
        }

        let rawFollowed = followedWorks(
            collections: doingAnimeAndReal,
            calendar: filteredCalendar,
            airingEpisodes: episodesForFollowed
        )
        let followed = input.allowNsfw ? rawFollowed : rawFollowed.filter { !$0.subject.nsfw }
        let week = calendarWeek(
            calendar: filteredCalendar,
            followed: followed,
            today: todayAiringDate,
            broadcastStarts: input.broadcastStarts
        )

        let frameTimestamps = computeToWatchFrameTimestamps(
            nowMillis: input.nowMillis,
            todayAiringDate: todayAiringDate,
            week: week,
            followed: followed
        )
        let hasAnyDoingSubjects = filteredCollections.contains { $0.type == .doing }

        let nowBusinessDay = BangumiSite.businessDate(atMillis: input.nowMillis)
        let frames = frameTimestamps.map { frameMillis in
            let frameBusinessDay = BangumiSite.businessDate(atMillis: frameMillis)
            let frameWatchedToday: Int? = if let baseWatchedToday = input.watchedTodayCount {
                frameBusinessDay == nowBusinessDay ? baseWatchedToday : 0
            } else {
                nil
            }
            return buildToWatchFrame(
                atMillis: frameMillis,
                entries: resolvedEntries,
                latestWatchedAt: input.latestWatchedAt,
                watchedTodayCount: frameWatchedToday,
                hasAnyDoingSubjects: hasAnyDoingSubjects,
                week: week,
                followed: followed,
                coverFilesBySubject: input.coverFilesBySubject,
                formatters: formatters
            )
        }

        let continueCandidates = buildContinueCandidates(
            entries: resolvedEntries,
            latestWatchedAt: input.latestWatchedAt,
            today: nowBusinessDay,
            posterCoverFilesBySubject: input.posterCoverFilesBySubject,
            fallbackCoverFilesBySubject: input.coverFilesBySubject,
            formatters: formatters
        )

        var activeNextEpisodeBySubject: [Int: Int] = [:]
        if let firstFrame = frames.first {
            for item in firstFrame.items {
                activeNextEpisodeBySubject[item.subjectId] = item.episodeId
            }
        }
        for candidate in continueCandidates where activeNextEpisodeBySubject[candidate.subjectId] == nil {
            if candidate.isActionable, let episodeId = candidate.episodeId {
                activeNextEpisodeBySubject[candidate.subjectId] = episodeId
            }
        }

        let airingDays = buildAiringDays(
            startDate: todayAiringDate,
            week: week,
            followed: followed,
            nextEpisodeBySubject: activeNextEpisodeBySubject,
            formatters: formatters
        )

        let prunedFailures = WidgetMarkWatchedPlanner.pruneStaleFailures(
            input.failures,
            activeNextEpisodeBySubject: activeNextEpisodeBySubject
        )
        let validPending = input.pendingEpisodes
            .filter { activeNextEpisodeBySubject[$0.subjectId] == $0.episodeId }
            .sorted()

        return WidgetSnapshot(
            generatedAtMillis: input.nowMillis,
            account: input.account,
            accent: input.accent,
            homeURL: input.homeURL,
            calendarURL: input.calendarURL,
            toWatchFrames: frames,
            airingDays: airingDays,
            continueCandidates: continueCandidates,
            pendingEpisodes: validPending,
            failures: prunedFailures
        )
    }

    // MARK: - 内部归并、帧时刻与单帧构建

    private struct ResolvedTrackedEntry: Sendable {
        let subject: SubjectBo
        let subjectType: SubjectType
        let collection: UserCollectionBo
        let episodes: [EpisodeBo]
        let watchStates: [Int: EpisodeStatus]
        let updatedAtMillis: Int64
    }

    private static func filterCalendar(
        _ calendar: [Int: [CalendarItemBo]],
        allowNsfw: Bool
    ) -> [Int: [CalendarItemBo]] {
        guard !allowNsfw else { return calendar }
        return calendar.mapValues { items in
            items.filter { !$0.subject.nsfw }
        }
    }

    private static func mergeEpisodes(
        homeEpisodes: [EpisodeBo],
        cachedEpisodes: [EpisodeBo]?
    ) -> [EpisodeBo] {
        guard let cachedEpisodes, !cachedEpisodes.isEmpty else {
            return homeEpisodes
        }
        if homeEpisodes.isEmpty {
            return cachedEpisodes
        }
        var byId: [Int: EpisodeBo] = [:]
        byId.reserveCapacity(max(homeEpisodes.count, cachedEpisodes.count))
        for ep in homeEpisodes {
            byId[ep.id] = ep
        }
        for ep in cachedEpisodes {
            byId[ep.id] = ep
        }
        return byId.values.sorted { lhs, rhs in
            if lhs.sort != rhs.sort { return lhs.sort < rhs.sort }
            return lhs.id < rhs.id
        }
    }

    private static func resolveTrackedEntries(
        homeItems: [HomeProgressItemBo],
        collections: [UserCollectionBo],
        cachedEpisodesBySubject: [Int: [EpisodeBo]],
        watchStates: [Int: [Int: EpisodeStatus]]
    ) -> [ResolvedTrackedEntry] {
        var collectionById: [Int: UserCollectionBo] = [:]
        collectionById.reserveCapacity(collections.count)
        for collection in collections where collectionById[collection.subjectId] == nil {
            collectionById[collection.subjectId] = collection
        }

        var effectiveItems: [HomeProgressItemBo] = []
        effectiveItems.reserveCapacity(homeItems.count + collections.count)
        var seenIds = Set<Int>()
        for item in homeItems where seenIds.insert(item.subject.id).inserted {
            let merged = mergeEpisodes(
                homeEpisodes: item.eps,
                cachedEpisodes: cachedEpisodesBySubject[item.subject.id]
            )
            effectiveItems.append(
                HomeProgressItemBo(
                    subject: item.subject,
                    eps: merged,
                    updatedAtMillis: item.updatedAtMillis
                )
            )
        }
        for collection in collections {
            let resolvedType = collection.subjectType.concreteOrNil
                ?? collection.subject?.type.concreteOrNil
                ?? .unknown
            guard collection.type == .doing,
                  EpisodeTracking.hasProgress(resolvedType),
                  seenIds.insert(collection.subjectId).inserted else {
                continue
            }
            let subject = collection.subject ?? SubjectBo(
                id: collection.subjectId,
                type: resolvedType,
                name: "作品 #\(String(collection.subjectId))",
                nameCn: "",
                hasFullDetail: false
            )
            effectiveItems.append(
                HomeProgressItemBo(
                    subject: subject,
                    eps: cachedEpisodesBySubject[collection.subjectId] ?? [],
                    updatedAtMillis: collection.updatedAtMillis
                )
            )
        }

        return effectiveItems.compactMap { item in
            guard let collection = collectionById[item.subject.id], collection.type == .doing else {
                return nil
            }
            let subject = collection.subject ?? item.subject
            let resolvedType = subject.type.concreteOrNil
                ?? collection.subjectType.concreteOrNil
                ?? item.subject.type.concreteOrNil
                ?? .unknown
            guard resolvedType != .unknown else { return nil }
            return ResolvedTrackedEntry(
                subject: subject,
                subjectType: resolvedType,
                collection: collection,
                episodes: item.eps,
                watchStates: watchStates[item.subject.id] ?? [:],
                updatedAtMillis: item.updatedAtMillis
            )
        }
    }

    private static func computeToWatchFrameTimestamps(
        nowMillis: Int64,
        todayAiringDate: BangumiSite.CalendarDay,
        week: [Int: CalendarDaySections],
        followed: [FollowedWork]
    ) -> [Int64] {
        let horizonEnd = nowMillis + frameHorizonMillis
        var boundaries = Set<Int64>()

        let nextMidnightMillis = BangumiSite.businessDate(atMillis: nowMillis)
            .addingDays(1)
            .startOfDayMillis
        if nextMidnightMillis > nowMillis && nextMidnightMillis <= horizonEnd {
            boundaries.insert(nextMidnightMillis)
        }

        let nextFourAMMillis = airingMillisOf(
            date: todayAiringDate.addingDays(1),
            minute: fourAMMinute
        )
        if nextFourAMMillis > nowMillis && nextFourAMMillis <= horizonEnd {
            boundaries.insert(nextFourAMMillis)
        }

        for offset in 0...1 {
            let date = todayAiringDate.addingDays(offset)
            let daySections = week[date.isoWeekday] ?? .empty
            let reminders = airingRemindersOf(day: daySections, followed: followed, date: date)
            for reminder in reminders {
                let airMillis = airingReminderMillisOf(reminder, date: date)
                if airMillis > nowMillis && airMillis <= horizonEnd {
                    boundaries.insert(airMillis)
                }
            }
        }

        let sortedFuture = boundaries.sorted()
        var timestamps = [nowMillis]
        timestamps.append(contentsOf: sortedFuture)
        if timestamps.count > maxToWatchFrames {
            return Array(timestamps.prefix(maxToWatchFrames))
        }
        return timestamps
    }

    private static func buildToWatchFrame(
        atMillis frameMillis: Int64,
        entries: [ResolvedTrackedEntry],
        latestWatchedAt: [Int: Int64],
        watchedTodayCount: Int?,
        hasAnyDoingSubjects: Bool,
        week: [Int: CalendarDaySections],
        followed: [FollowedWork],
        coverFilesBySubject: [Int: String],
        formatters: Formatters
    ) -> WidgetToWatchFrame {
        let businessToday = BangumiSite.businessDate(atMillis: frameMillis)
        let airingToday = airingDate(atMillis: frameMillis)

        var entriesById: [Int: ResolvedTrackedEntry] = [:]
        entriesById.reserveCapacity(entries.count)
        for entry in entries {
            entriesById[entry.subject.id] = entry
        }

        let todayDaySections = week[airingToday.isoWeekday] ?? .empty
        let todayReminders = airingRemindersOf(day: todayDaySections, followed: followed, date: airingToday)
        var todayAiredMillisBySubject: [Int: Int64] = [:]
        for reminder in todayReminders {
            let airMillis = airingReminderMillisOf(reminder, date: airingToday)
            if airMillis <= frameMillis {
                todayAiredMillisBySubject[reminder.subject.id] = airMillis
            }
        }

        var ranks: [ToWatchRank] = []
        for entry in entries {
            let section = EpisodeTracking.homeSection(
                subjectType: entry.subjectType,
                episodes: entry.episodes,
                watchStates: entry.watchStates,
                today: businessToday
            )
            guard section == .toWatch else { continue }
            let activeAt = lastActiveAt(
                collectionUpdatedAt: entry.updatedAtMillis,
                latestWatchedAt: latestWatchedAt[entry.subject.id]
            )
            ranks.append(
                ToWatchRank(
                    subjectId: entry.subject.id,
                    lastActiveAtMillis: activeAt,
                    relevantAtMillis: EpisodeTracking.toWatchRecency(
                        episodes: entry.episodes,
                        watchStates: entry.watchStates,
                        today: businessToday,
                        lastActiveAtMillis: activeAt
                    ),
                    airedUnwatchedCount: EpisodeTracking.airedUnwatchedCount(
                        episodes: entry.episodes,
                        watchStates: entry.watchStates,
                        today: businessToday
                    )
                )
            )
        }

        let ranked = EpisodeTracking.rankToWatch(ranks, today: businessToday)
        var items: [WidgetToWatchItem] = []
        items.reserveCapacity(ranked.count)
        var remainingEpisodes = 0

        for rank in ranked {
            guard let entry = entriesById[rank.subjectId] else { continue }
            let buttonState = EpisodeTracking.epButtonState(
                episodes: entry.episodes,
                watchStates: entry.watchStates,
                today: businessToday
            )
            guard case .next(let nextEpisode, _) = buttonState else { continue }

            let mains = EpisodeTracking.mainEpisodes(entry.episodes)
            let watchedCount = mains.isEmpty
                ? max(0, entry.collection.epStatus)
                : mains.count { entry.watchStates[$0.id] == .done }
            let totalCount = mains.isEmpty ? max(0, entry.subject.eps ?? 0) : mains.count

            let lastAiredDay = EpisodeTracking.lastAiredEpisode(
                episodes: entry.episodes,
                today: businessToday
            ).flatMap(EpisodeTracking.airdate(of:))
            let airedToday = (lastAiredDay == airingToday)
                || (lastAiredDay == businessToday)
                || (todayAiredMillisBySubject[entry.subject.id] != nil)
            let group: WidgetToWatchGroup = airedToday ? .airedToday : .backlog

            remainingEpisodes += rank.airedUnwatchedCount
            items.append(
                WidgetToWatchItem(
                    subjectId: entry.subject.id,
                    title: formatters.titleOf(entry.subject),
                    episodeId: nextEpisode.id,
                    episodeLabel: formatters.episodeLabel(nextEpisode.sort),
                    group: group,
                    airedAtMillis: todayAiredMillisBySubject[entry.subject.id],
                    backlogCount: rank.airedUnwatchedCount,
                    watchedCount: watchedCount,
                    totalCount: totalCount,
                    coverFile: coverFilesBySubject[entry.subject.id],
                    isNsfw: entry.subject.nsfw,
                    routeURL: formatters.subjectURL(entry.subject.id)
                )
            )
        }

        let caughtUpNext = findNextUpcomingFollowedPreview(
            afterMillis: frameMillis,
            startDate: airingToday,
            week: week,
            followed: followed,
            formatters: formatters
        )

        return WidgetToWatchFrame(
            validFromMillis: frameMillis,
            items: items,
            remainingEpisodes: remainingEpisodes,
            watchedTodayCount: watchedTodayCount,
            hasAnyDoingSubjects: hasAnyDoingSubjects,
            caughtUpNext: caughtUpNext
        )
    }

    private static func findNextUpcomingFollowedPreview(
        afterMillis nowMillis: Int64,
        startDate: BangumiSite.CalendarDay,
        week: [Int: CalendarDaySections],
        followed: [FollowedWork],
        formatters: Formatters
    ) -> WidgetAiringPreview? {
        var best: WidgetAiringPreview?
        for offset in 0..<airingDayHorizon {
            let date = startDate.addingDays(offset)
            let daySections = week[date.isoWeekday] ?? .empty
            let reminders = airingRemindersOf(day: daySections, followed: followed, date: date)
            for reminder in reminders {
                let airMillis = airingReminderMillisOf(reminder, date: date)
                guard airMillis > nowMillis else { continue }
                let candidate = WidgetAiringPreview(
                    subjectId: reminder.subject.id,
                    title: formatters.titleOf(reminder.subject),
                    airAtMillis: airMillis,
                    timeLabel: reminder.airing?.label ?? untimedAiringReminder.label,
                    episodeLabel: reminder.episode.map { formatters.episodeLabel($0.sort) },
                    isNsfw: reminder.subject.nsfw,
                    routeURL: formatters.subjectURL(reminder.subject.id)
                )
                if let existing = best {
                    if candidate.airAtMillis < existing.airAtMillis
                        || (candidate.airAtMillis == existing.airAtMillis && candidate.subjectId < existing.subjectId) {
                        best = candidate
                    }
                } else {
                    best = candidate
                }
            }
            if best != nil {
                break
            }
        }
        return best
    }

    private static func buildContinueCandidates(
        entries: [ResolvedTrackedEntry],
        latestWatchedAt: [Int: Int64],
        today: BangumiSite.CalendarDay,
        posterCoverFilesBySubject: [Int: String],
        fallbackCoverFilesBySubject: [Int: String],
        formatters: Formatters
    ) -> [WidgetContinueCandidate] {
        let sorted = entries
            .filter { $0.subjectType == .anime || $0.subjectType == .real }
            .sorted { lhs, rhs in
                let lhsActive = lastActiveAt(
                    collectionUpdatedAt: lhs.updatedAtMillis,
                    latestWatchedAt: latestWatchedAt[lhs.subject.id]
                )
                let rhsActive = lastActiveAt(
                    collectionUpdatedAt: rhs.updatedAtMillis,
                    latestWatchedAt: latestWatchedAt[rhs.subject.id]
                )
                if lhsActive != rhsActive {
                    return lhsActive > rhsActive
                }
                return lhs.subject.id < rhs.subject.id
            }
        return sorted.compactMap { entry in
            let buttonState = EpisodeTracking.epButtonState(
                episodes: entry.episodes,
                watchStates: entry.watchStates,
                today: today
            )
            let candidateState: WidgetContinueCandidateState
            let episodeId: Int?
            let episodeLabel: String
            switch buttonState {
            case .next(let nextEpisode, _):
                candidateState = .actionable
                episodeId = nextEpisode.id
                episodeLabel = formatters.episodeLabel(nextEpisode.sort)
            case .finished:
                candidateState = .completed
                episodeId = nil
                episodeLabel = ""
            case .waiting(let nextEpisode, _, _, _):
                candidateState = .waiting
                episodeId = nil
                episodeLabel = formatters.episodeLabel(nextEpisode.sort)
            case .bookNext, .loading, .empty:
                return nil
            }
            let mains = EpisodeTracking.mainEpisodes(entry.episodes)
            let watchedCount = mains.isEmpty
                ? max(0, entry.collection.epStatus)
                : mains.count { entry.watchStates[$0.id] == .done }
            let totalCount = mains.isEmpty ? max(0, entry.subject.eps ?? 0) : mains.count
            return WidgetContinueCandidate(
                subjectId: entry.subject.id,
                title: formatters.titleOf(entry.subject),
                episodeId: episodeId,
                episodeLabel: episodeLabel,
                watchedCount: watchedCount,
                totalCount: totalCount,
                coverFile: posterCoverFilesBySubject[entry.subject.id]
                    ?? fallbackCoverFilesBySubject[entry.subject.id],
                isNsfw: entry.subject.nsfw,
                routeURL: formatters.subjectURL(entry.subject.id),
                state: candidateState
            )
        }
    }

    private static func buildAiringDays(
        startDate: BangumiSite.CalendarDay,
        week: [Int: CalendarDaySections],
        followed: [FollowedWork],
        nextEpisodeBySubject: [Int: Int],
        formatters: Formatters
    ) -> [WidgetAiringDay] {
        var followedEpisodesBySubject: [Int: [EpisodeBo]] = [:]
        for work in followed {
            if let episodes = work.episodes {
                followedEpisodesBySubject[work.subject.id] = episodes
            }
        }

        return (0..<airingDayHorizon).map { offset in
            let date = startDate.addingDays(offset)
            let daySections = week[date.isoWeekday] ?? .empty
            let remindersById = Dictionary(
                uniqueKeysWithValues: airingRemindersOf(day: daySections, followed: followed, date: date)
                    .map { ($0.subject.id, $0) }
            )

            let followedIds = Set(daySections.following.map(\.subject.id))
            let otherEntries = (daySections.slots.flatMap(\.entries) + daySections.unknown)
                .filter { !followedIds.contains($0.subject.id) }

            var entries: [WidgetAiringEntry] = []
            entries.reserveCapacity(daySections.following.count + otherEntries.count)

            for followedEntry in daySections.following {
                let reminder = remindersById[followedEntry.subject.id]
                let airMinute = followedEntry.airing ?? untimedAiringReminder
                let airMillis = airingMillisOf(date: date, minute: airMinute)
                let episode = reminder?.episode
                let episodeLabel: String? = if let episode {
                    formatters.episodeLabel(episode.sort)
                } else {
                    nil
                }
                let episodeId = episode?.id ?? nextEpisodeBySubject[followedEntry.subject.id]
                entries.append(
                    WidgetAiringEntry(
                        subjectId: followedEntry.subject.id,
                        title: formatters.titleOf(followedEntry.subject),
                        airAtMillis: airMillis,
                        timeLabel: followedEntry.airing?.label ?? "",
                        isFollowed: true,
                        episodeId: episodeId,
                        episodeLabel: episodeLabel,
                        watchersLabel: formatters.watchersLabel(followedEntry.watchers),
                        isNsfw: followedEntry.subject.nsfw,
                        routeURL: formatters.subjectURL(followedEntry.subject.id)
                    )
                )
            }

            for otherEntry in otherEntries {
                let airMinute = otherEntry.airing ?? untimedAiringReminder
                let airMillis = airingMillisOf(date: date, minute: airMinute)
                entries.append(
                    WidgetAiringEntry(
                        subjectId: otherEntry.subject.id,
                        title: formatters.titleOf(otherEntry.subject),
                        airAtMillis: airMillis,
                        timeLabel: otherEntry.airing?.label ?? "",
                        isFollowed: false,
                        episodeId: nil,
                        episodeLabel: nil,
                        watchersLabel: formatters.watchersLabel(otherEntry.watchers),
                        isNsfw: otherEntry.subject.nsfw,
                        routeURL: formatters.subjectURL(otherEntry.subject.id)
                    )
                )
            }

            return WidgetAiringDay(
                day: date,
                weekdayLabel: formatters.weekdayLabel(date.isoWeekday),
                dayNumber: date.day,
                entries: entries
            )
        }
    }
}
