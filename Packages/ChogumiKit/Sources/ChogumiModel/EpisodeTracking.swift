import Foundation

/// 追番状态与章节网格推导（纯函数，全应用唯一真源）。
///
/// 服务端条目级 `epStatus` 是看过的记录条数而非「看到第几集」，所有「当前集 / 下一集 / 已播未看」
/// 均从逐集观看状态与正片列表推导；涉及「今天」的函数一律显式接收 `CalendarDay`，不读系统时钟。
public enum EpisodeTracking {
    public static let upcomingAirdateDays = 31
    public static let watchJumpConfirmOver = 15
    public static let episodeRangeSize = 100

    private static let episodeRangeThreshold = 100
    private static let toWatchTightBacklogLimit = 2
    public static let toWatchColdDays = 10

    /// 收藏记录中的已看条数（含特别篇，不含想看 / 抛弃）。
    public static func watchedRecordCount<S: Sequence>(_ states: S) -> Int where S.Element == EpisodeStatus {
        states.count { $0 == .done }
    }

    /// 正片列表（按 `sort` 升序；`sort` 相同时保持稳定顺序）。
    public static func mainEpisodes(_ episodes: [EpisodeBo]) -> [EpisodeBo] {
        episodes
            .enumerated()
            .filter { EpisodeType.isMain($0.element.type) }
            .sorted { lhs, rhs in
                if lhs.element.sort != rhs.element.sort {
                    return lhs.element.sort < rhs.element.sort
                }
                return lhs.offset < rhs.offset
            }
            .map(\.element)
    }

    /// 非正片列表（按 `sort` 升序）。
    public static func specialEpisodes(_ episodes: [EpisodeBo]) -> [EpisodeBo] {
        episodes
            .enumerated()
            .filter { !EpisodeType.isMain($0.element.type) }
            .sorted { lhs, rhs in
                if lhs.element.sort != rhs.element.sort {
                    return lhs.element.sort < rhs.element.sort
                }
                return lhs.offset < rhs.offset
            }
            .map(\.element)
    }

    /// 非正片按已知类型分组，仅保留接口定义的合法类型。
    public static func specialGroups(_ episodes: [EpisodeBo]) -> [(type: Int, episodes: [EpisodeBo])] {
        let grouped = Dictionary(
            grouping: specialEpisodes(episodes).filter { EpisodeType.isKnown($0.type) },
            by: \.type
        )
        return EpisodeType.all.compactMap { type in
            guard let group = grouped[type], !group.isEmpty else { return nil }
            return (type: type, episodes: group)
        }
    }

    public static func hasTiles(_ episodes: [EpisodeBo]) -> Bool {
        !mainEpisodes(episodes).isEmpty || !specialGroups(episodes).isEmpty
    }

    /// 「看到这里」那一集：正片列表中最后一集看过的；没有则 `nil`。
    public static func currentEpisode(
        episodes: [EpisodeBo],
        watchStates: [Int: EpisodeStatus]
    ) -> EpisodeBo? {
        mainEpisodes(episodes).last { watchStates[$0.id] == .done }
    }

    /// 下一集正片：「看到这里」之后的第一集正片；全部看过返回 `nil`。
    public static func nextEpisode(
        episodes: [EpisodeBo],
        watchStates: [Int: EpisodeStatus]
    ) -> EpisodeBo? {
        afterCurrent(episodes: episodes, watchStates: watchStates).first
    }

    /// 是否看完正片（`upTo` 为最后一集正片）。
    public static func watchedAllMains(episodes: [EpisodeBo], upTo: EpisodeBo?) -> Bool {
        guard let upTo else { return false }
        return upTo.id == mainEpisodes(episodes).last?.id
    }

    /// `target` 在正片列表中的下标；`.empty` 为 `-1`，找不到对应 id 返回 `nil`。
    public static func progressIndex(in mains: [EpisodeBo], target: EpisodeProgressTarget) -> Int? {
        switch target {
        case .empty:
            return -1
        case .episode(let id, _):
            return mains.firstIndex { $0.id == id }
        }
    }

    /// 「看到 `target`」之后各正片应处的状态：
    /// - 目标集及之前的正片设为 `.done`；
    /// - 之后的正片仅将 `.done` 清为 `.none`，保留 `.wish` / `.dropped`。
    /// - 目标集不在正片中返回 `nil`，调用方应按失败处理而非清空。
    public static func statesAfterWatchedUpTo(
        episodes: [EpisodeBo],
        current: [Int: EpisodeStatus],
        target: EpisodeProgressTarget
    ) -> [Int: EpisodeStatus]? {
        let mains = mainEpisodes(episodes)
        guard let cut = progressIndex(in: mains, target: target) else { return nil }
        return statesAfterCut(mains: mains, current: current, cut: cut)
    }

    public static func airdate(of episode: EpisodeBo) -> BangumiSite.CalendarDay? {
        BangumiSite.CalendarDay.parseISODate(episode.airdate)
    }

    public static func airState(of episode: EpisodeBo, today: BangumiSite.CalendarDay) -> AirState {
        guard let day = airdate(of: episode) else { return .unknown }
        return day > today ? .unaired : .aired
    }

    /// 「看到这里」之后且已播出（`airdate <= today`）的正片数量；未知播出日不计入（供首页「待看」货架保守归类）。
    public static func airedUnwatchedCount(
        episodes: [EpisodeBo],
        watchStates: [Int: EpisodeStatus],
        today: BangumiSite.CalendarDay
    ) -> Int {
        afterCurrent(episodes: episodes, watchStates: watchStates)
            .count { airState(of: $0, today: today) == .aired }
    }

    /// 供进度标尺与卡片「已播未看」展示的已播出正片集数：
    /// - 若存在明确 `airdate <= today` 的正片（`lastAiredIdx`）：`0...lastAiredIdx` 均视为已播出（覆盖中间漏填播出日的空洞）；
    ///   若整季无 `.unaired` 且自最后一集已知播出日起按每周一集推算至 `today` 已足以播完尾部留空集数，则全季视为已播；
    /// - 若整季无任何明确 `.aired` 且无 `.unaired`：当条目开播日 `subjectDate <= today` 时，整季视为已上线播出（覆盖整季上线但未录入逐集播出日的三次元剧集、网络剧与 OVA）。
    public static func gaugeAiredCount(
        episodes: [EpisodeBo],
        subjectDate: String?,
        today: BangumiSite.CalendarDay
    ) -> Int {
        let mains = mainEpisodes(episodes)
        guard !mains.isEmpty else { return 0 }
        let states = mains.map { airState(of: $0, today: today) }

        if let lastAiredIdx = states.lastIndex(of: .aired) {
            if !states.contains(.unaired) {
                let trailing = mains.count - 1 - lastAiredIdx
                if trailing > 0,
                   let lastDay = airdate(of: mains[lastAiredIdx]),
                   lastDay.addingDays(trailing * 7) <= today {
                    return mains.count
                }
            }
            return lastAiredIdx + 1
        }

        guard !states.contains(.unaired) else { return 0 }
        if let subjectDay = subjectDate.flatMap({ BangumiSite.CalendarDay.parseISODate($0) }),
           subjectDay <= today {
            return mains.count
        }
        if let rawDate = subjectDate,
           let ym = parseSubjectYearMonth(rawDate),
           ym.year < today.year || (ym.year == today.year && (ym.month ?? 13) < today.month) {
            return mains.count
        }
        return 0
    }

    /// 结合 `gaugeAiredCount` 推导「看到这里」之后的已播未看正片集数（与进度尺琥珀格数保持一致）。
    public static func gaugeAiredUnwatchedCount(
        episodes: [EpisodeBo],
        watchStates: [Int: EpisodeStatus],
        subjectDate: String?,
        today: BangumiSite.CalendarDay
    ) -> Int {
        let mains = mainEpisodes(episodes)
        let effectiveAired = gaugeAiredCount(
            episodes: episodes,
            subjectDate: subjectDate,
            today: today
        )
        let cutIdx = currentEpisode(episodes: mains, watchStates: watchStates)
            .flatMap { cur in mains.firstIndex { $0.id == cur.id } } ?? -1
        return mains.enumerated().count { offset, element in
            offset > cutIdx
                && watchStates[element.id] != .done
                && (offset < effectiveAired || airState(of: element, today: today) == .aired)
        }
    }

    /// 已播出的最后一集正片。
    public static func lastAiredEpisode(
        episodes: [EpisodeBo],
        today: BangumiSite.CalendarDay
    ) -> EpisodeBo? {
        mainEpisodes(episodes).last { airState(of: $0, today: today) == .aired }
    }

    /// 待看排序的「最近相关时刻」：`max(lastActiveAtMillis, freshAirAtMillis)`。
    public static func toWatchRecency(
        episodes: [EpisodeBo],
        watchStates: [Int: EpisodeStatus],
        today: BangumiSite.CalendarDay,
        lastActiveAtMillis: Int64
    ) -> Int64 {
        let backlog = airedUnwatchedCount(episodes: episodes, watchStates: watchStates, today: today)
        let freshAirAt: Int64
        if backlog <= toWatchTightBacklogLimit,
           let airedDay = lastAiredEpisode(episodes: episodes, today: today).flatMap({ airdate(of: $0) }) {
            freshAirAt = airedDay.startOfDayMillis
        } else {
            freshAirAt = 0
        }
        return max(lastActiveAtMillis, freshAirAt)
    }

    /// 首页「待看」的冷却出局与排序唯一入口。
    public static func rankToWatch(
        _ ranks: [ToWatchRank],
        today: BangumiSite.CalendarDay
    ) -> [ToWatchRank] {
        let cutoff = today.addingDays(-toWatchColdDays).startOfDayMillis
        return ranks
            .filter { $0.relevantAtMillis >= cutoff }
            .sorted { lhs, rhs in
                if lhs.relevantAtMillis != rhs.relevantAtMillis {
                    return lhs.relevantAtMillis > rhs.relevantAtMillis
                }
                if lhs.lastActiveAtMillis != rhs.lastActiveAtMillis {
                    return lhs.lastActiveAtMillis > rhs.lastActiveAtMillis
                }
                if lhs.airedUnwatchedCount != rhs.airedUnwatchedCount {
                    return lhs.airedUnwatchedCount < rhs.airedUnwatchedCount
                }
                return lhs.subjectId < rhs.subjectId
            }
    }

    /// 是否连载中：存在播出日 `>= today` 的正片。
    public static func isOngoing(episodes: [EpisodeBo], today: BangumiSite.CalendarDay) -> Bool {
        nextUpcomingEpisode(episodes: episodes, today: today) != nil
    }

    /// 第一个播出日 `>= today` 的正片。
    public static func nextUpcomingEpisode(
        episodes: [EpisodeBo],
        today: BangumiSite.CalendarDay
    ) -> EpisodeBo? {
        mainEpisodes(episodes).first { episode in
            guard let day = airdate(of: episode) else { return false }
            return day >= today
        }
    }

    public static func nextUpcomingAirdate(
        episodes: [EpisodeBo],
        today: BangumiSite.CalendarDay
    ) -> BangumiSite.CalendarDay? {
        nextUpcomingEpisode(episodes: episodes, today: today).flatMap { airdate(of: $0) }
    }

    /// 首页区块领域归类。
    public static func homeSection(
        subjectType: SubjectType,
        episodes: [EpisodeBo],
        watchStates: [Int: EpisodeStatus],
        today: BangumiSite.CalendarDay
    ) -> HomeSection {
        if !hasProgress(subjectType) {
            return .inProgress
        }
        if tracksEpisodes(subjectType) && airedUnwatchedCount(episodes: episodes, watchStates: watchStates, today: today) > 0 {
            return .toWatch
        }
        if isOngoing(episodes: episodes, today: today) {
            return .scheduleOnly
        }
        return .continue
    }

    public static func specialCell(
        episode: EpisodeBo,
        watchStates: [Int: EpisodeStatus],
        today: BangumiSite.CalendarDay
    ) -> EpisodeCell {
        let status = watchStates[episode.id]
        let kind: EpisodeCellKind
        if status == .done {
            kind = .watched
        } else if airState(of: episode, today: today) == .unaired {
            kind = .unaired
        } else {
            kind = markedKind(status)
        }
        return cell(episode: episode, kind: kind, status: status, today: today)
    }

    public static func specialToggleTarget(current: EpisodeStatus?) -> EpisodeStatus {
        current == .done ? .none : .done
    }

    public static func splitsIntoRanges(mainCount: Int) -> Bool {
        mainCount > episodeRangeThreshold
    }

    public static func episodeRanges(_ mains: [EpisodeBo]) -> [[EpisodeBo]] {
        guard splitsIntoRanges(mainCount: mains.count) else {
            return [mains]
        }
        var chunks: [[EpisodeBo]] = []
        var start = 0
        while start < mains.count {
            let end = min(start + episodeRangeSize, mains.count)
            chunks.append(Array(mains[start..<end]))
            start = end
        }
        return chunks
    }

    public static func defaultRangeIndex(
        ranges: [[EpisodeBo]],
        watchStates: [Int: EpisodeStatus]
    ) -> Int {
        guard !ranges.isEmpty else { return 0 }
        let flattened = ranges.flatMap { $0 }
        let anchorId = nextEpisode(episodes: flattened, watchStates: watchStates)?.id ?? flattened.last?.id
        guard let anchorId,
              let idx = ranges.firstIndex(where: { chunk in chunk.contains { $0.id == anchorId } }) else {
            return 0
        }
        return idx
    }

    /// 分段网格构建：锚点始终按完整正片列表计算。
    public static func episodeGrid(
        episodes: [EpisodeBo],
        watchStates: [Int: EpisodeStatus],
        today: BangumiSite.CalendarDay,
        selectedRange: Int,
        columns: Int
    ) -> EpisodeGrid {
        precondition(columns > 0, "网格列数必须为正")
        let mains = mainEpisodes(episodes)
        let ranges = episodeRanges(mains)
        let clamped = min(max(selectedRange, 0), max(ranges.count - 1, 0))
        let shown = ranges.indices.contains(clamped) ? ranges[clamped] : []
        return EpisodeGrid(
            rows: rows(visible: shown, all: episodes, watchStates: watchStates, today: today, columns: columns),
            ranges: ranges,
            rangeWatched: ranges.map { range in range.count { watchStates[$0.id] == .done } },
            selectedRange: clamped
        )
    }

    public static func bands(of kinds: [EpisodeCellKind]) -> [EpisodeBand] {
        var result: [EpisodeBand] = []
        var runStart: Int?
        for (column, kind) in kinds.enumerated() {
            let watched = kind == .watched || kind == .current
            if watched && runStart == nil {
                runStart = column
            } else if !watched, let start = runStart {
                result.append(EpisodeBand(startColumn: start, endColumn: column - 1))
                runStart = nil
            }
        }
        if let start = runStart {
            result.append(EpisodeBand(startColumn: start, endColumn: kinds.count - 1))
        }
        return result
    }

    public static func tap(
        episodes: [EpisodeBo],
        watchStates: [Int: EpisodeStatus],
        episode: EpisodeBo
    ) -> EpisodeTap {
        let mains = mainEpisodes(episodes)
        let current = currentEpisode(episodes: episodes, watchStates: watchStates)
        let upTo: EpisodeBo?
        if episode.id == current?.id {
            upTo = revertTarget(episodes: episodes, watchStates: watchStates)
        } else {
            upTo = episode
        }
        let cut = index(in: mains, episode: upTo)
        let after = statesAfterCut(mains: mains, current: watchStates, cut: cut)
        var changes: [Int: WatchChange] = [:]
        for main in mains {
            let wasWatched = watchStates[main.id] == .done
            let nowWatched = after[main.id] == .done
            if nowWatched && !wasWatched {
                changes[main.id] = .fill
            } else if wasWatched && !nowWatched {
                changes[main.id] = .clear
            }
        }
        return EpisodeTap(
            target: EpisodeProgressTarget.of(upTo),
            forward: cut > index(in: mains, episode: current),
            changes: changes,
            completes: watchedAllMains(episodes: episodes, upTo: upTo)
        )
    }

    public static func episodeSummary(
        episodes: [EpisodeBo],
        watchStates: [Int: EpisodeStatus],
        today: BangumiSite.CalendarDay
    ) -> EpisodeSummary {
        let mains = mainEpisodes(episodes)
        let airing: EpisodeAiring
        if isOngoing(episodes: episodes, today: today) {
            airing = .ongoing(aired: mains.count { airState(of: $0, today: today) == .aired })
        } else if !mains.isEmpty && mains.allSatisfy({ airState(of: $0, today: today) == .aired }) {
            airing = .finished
        } else {
            airing = .unknown
        }
        let current = currentEpisode(episodes: episodes, watchStates: watchStates)
        return EpisodeSummary(
            current: current,
            total: mains.count,
            airing: airing,
            allWatched: watchedAllMains(episodes: episodes, upTo: current)
        )
    }

    public static func mainEpisodePosition(in mains: [EpisodeBo], episode: EpisodeBo) -> Int {
        guard let idx = mains.firstIndex(where: { $0.id == episode.id }) else {
            preconditionFailure("第 \(episode.sort) 集不在正片列表里")
        }
        return idx + 1
    }

    public static func progressCount(
        subjectType: SubjectType,
        episodes: [EpisodeBo]?,
        watchStates: [Int: EpisodeStatus]?,
        epStatus: Int = 0,
        volStatus: Int = 0,
        totalEps: Int = 0,
        totalVols: Int = 0,
        bookUnitOverride: BookUnit? = nil,
        collectionType: CollectionType,
        loadFailed: Bool = false
    ) -> ProgressCount {
        if !hasProgress(subjectType) {
            return .none
        }
        if tracksCounts(subjectType) {
            let unit = bookUnitOverride ?? bookUnit(epStatus: epStatus, volStatus: volStatus)
            if unit == .vol {
                return .known(unit: unit, current: volStatus, total: totalVols)
            }
            return .known(unit: unit, current: epStatus, total: totalEps)
        }
        if let episodes, let watchStates {
            let mains = mainEpisodes(episodes)
            let watched = mains.count { watchStates[$0.id] == .done }
            return .known(unit: nil, current: watched, total: mains.count)
        }
        if loadsEpisodeStates(subjectType: subjectType, collectionType: collectionType) && !loadFailed {
            return .loading
        }
        return .known(unit: nil, current: epStatus, total: totalEps)
    }

    public static func epButtonState(
        episodes: [EpisodeBo],
        watchStates: [Int: EpisodeStatus],
        today: BangumiSite.CalendarDay
    ) -> EpButtonState {
        let mains = mainEpisodes(episodes)
        guard !mains.isEmpty else { return .empty }
        guard let next = nextEpisode(episodes: episodes, watchStates: watchStates) else {
            return .finished
        }
        let position = mainEpisodePosition(in: mains, episode: next)
        if airState(of: next, today: today) != .unaired {
            return .next(episode: next, position: position)
        }
        guard let nextAirdate = airdate(of: next) else {
            preconditionFailure("未播出的集必须有合法播出日：\(next.airdate)")
        }
        let daysUntil = today.daysUntil(nextAirdate)
        let intervalDays: Int?
        if position >= 2,
           let prevAirdate = airdate(of: mains[position - 2]) {
            let gap = prevAirdate.daysUntil(nextAirdate)
            intervalDays = gap > 0 ? gap : nil
        } else {
            intervalDays = nil
        }
        return .waiting(episode: next, daysUntil: daysUntil, position: position, intervalDays: intervalDays)
    }

    public static func epButtonState(
        subjectType: SubjectType,
        episodes: [EpisodeBo],
        watchStates: [Int: EpisodeStatus],
        today: BangumiSite.CalendarDay,
        epStatus: Int = 0,
        volStatus: Int = 0,
        totalEps: Int = 0,
        totalVols: Int = 0,
        bookUnitOverride: BookUnit? = nil
    ) -> EpButtonState {
        if tracksCounts(subjectType) {
            guard case .known(let unit, let current, let total) = progressCount(
                subjectType: subjectType,
                episodes: nil,
                watchStates: nil,
                epStatus: epStatus,
                volStatus: volStatus,
                totalEps: totalEps,
                totalVols: totalVols,
                bookUnitOverride: bookUnitOverride,
                collectionType: .doing
            ), let unit else {
                return .empty
            }
            if total > 0 && current >= total {
                return .finished
            }
            return .bookNext(current: current, unit: unit)
        }
        return epButtonState(episodes: episodes, watchStates: watchStates, today: today)
    }

    public static func tracksEpisodes(_ subjectType: SubjectType) -> Bool {
        subjectTypeSpec(subjectType).progressUnit == .episode
    }

    public static func tracksCounts(_ subjectType: SubjectType) -> Bool {
        subjectTypeSpec(subjectType).progressUnit == .volume
    }

    public static func hasProgress(_ subjectType: SubjectType) -> Bool {
        subjectTypeSpec(subjectType).progressUnit != nil
    }

    public static func loadsEpisodeStates(
        subjectType: SubjectType,
        collectionType: CollectionType
    ) -> Bool {
        tracksEpisodes(subjectType) && collectionType == .doing
    }

    public static func reservesEpSlot(
        subjectType: SubjectType,
        collectionType: CollectionType
    ) -> Bool {
        hasProgress(subjectType) && collectionType == .doing
    }

    /// 判定 `/p1/home` 返回的 `eps[]` 是否未遭 72 集窗口截断。
    public static func isEpisodeListComplete(
        subjectType: SubjectType,
        subjectEps: Int,
        episodes: [EpisodeBo]
    ) -> Bool {
        guard tracksEpisodes(subjectType) else { return true }
        guard subjectEps > 0, episodes.count <= 72 else { return false }
        return mainEpisodes(episodes).count >= subjectEps
    }

    // MARK: - Private

    private static func afterCurrent(
        episodes: [EpisodeBo],
        watchStates: [Int: EpisodeStatus]
    ) -> [EpisodeBo] {
        let mains = mainEpisodes(episodes)
        guard let current = currentEpisode(episodes: episodes, watchStates: watchStates),
              let idx = mains.firstIndex(where: { $0.id == current.id }) else {
            return mains
        }
        return Array(mains.dropFirst(idx + 1))
    }

    private static func statesAfterCut(
        mains: [EpisodeBo],
        current: [Int: EpisodeStatus],
        cut: Int
    ) -> [Int: EpisodeStatus] {
        var result: [Int: EpisodeStatus] = [:]
        result.reserveCapacity(mains.count)
        for (idx, episode) in mains.enumerated() {
            let now = current[episode.id]
            if idx <= cut {
                result[episode.id] = .done
            } else if now == .done {
                result[episode.id] = EpisodeStatus.none
            } else {
                result[episode.id] = now ?? EpisodeStatus.none
            }
        }
        return result
    }

    private static func markedKind(_ status: EpisodeStatus?) -> EpisodeCellKind {
        switch status {
        case .wish: .wish
        case .dropped: .dropped
        default: .aired
        }
    }

    private static func cell(
        episode: EpisodeBo,
        kind: EpisodeCellKind,
        status: EpisodeStatus?,
        today: BangumiSite.CalendarDay
    ) -> EpisodeCell {
        let day = airdate(of: episode)
        let limit = today.addingDays(upcomingAirdateDays)
        let upcoming: BangumiSite.CalendarDay? = if kind == .unaired, let day, day <= limit {
            day
        } else {
            nil
        }
        return EpisodeCell(
            episode: episode,
            kind: kind,
            airdate: day,
            airsToday: day == today && status != .done,
            upcomingAirdate: upcoming
        )
    }

    private static func rows(
        visible: [EpisodeBo],
        all: [EpisodeBo],
        watchStates: [Int: EpisodeStatus],
        today: BangumiSite.CalendarDay,
        columns: Int
    ) -> [EpisodeRow] {
        guard !visible.isEmpty else { return [] }
        let currentId = currentEpisode(episodes: all, watchStates: watchStates)?.id
        let nextId = nextEpisode(episodes: all, watchStates: watchStates)?.id
        var result: [EpisodeRow] = []
        var start = 0
        while start < visible.count {
            let end = min(start + columns, visible.count)
            let chunk = visible[start..<end]
            let cells = chunk.map { episode -> EpisodeCell in
                let status = watchStates[episode.id]
                let kind: EpisodeCellKind
                if status == .done {
                    kind = episode.id == currentId ? .current : .watched
                } else if airState(of: episode, today: today) == .unaired {
                    kind = .unaired
                } else if episode.id == nextId {
                    kind = .next
                } else {
                    kind = markedKind(status)
                }
                return cell(episode: episode, kind: kind, status: status, today: today)
            }
            result.append(EpisodeRow(cells: cells, bands: bands(of: cells.map(\.kind))))
            start = end
        }
        return result
    }

    private static func revertTarget(
        episodes: [EpisodeBo],
        watchStates: [Int: EpisodeStatus]
    ) -> EpisodeBo? {
        guard let current = currentEpisode(episodes: episodes, watchStates: watchStates) else {
            return nil
        }
        let mains = mainEpisodes(episodes)
        guard let idx = mains.firstIndex(where: { $0.id == current.id }), idx > 0 else {
            return nil
        }
        return mains[idx - 1]
    }

    private static func index(in mains: [EpisodeBo], episode: EpisodeBo?) -> Int {
        guard let episode, let idx = mains.firstIndex(where: { $0.id == episode.id }) else {
            return -1
        }
        return idx
    }
}
