import ChogumiModel
import Foundation

// MARK: - 待看冻结阶段与追踪器

/// 单轮首页加载内「待看」顺序所处阶段（单调前进，不后退）：
/// - `waiting`：本轮 `/p1/home` 数据尚未返回，不拿上一轮快照重排；
/// - `provisional`：本地缓存先返回，按最近相关时刻即时展示，但不记录冻结序（等待网络更新观看时刻）；
/// - `frozen`：网络数据返回或本轮不再发起请求（缓存未过期 / 刷新失败保留旧内容），锁定全量顺序防止点按跳位。
public enum TodayOrderPhase: Int, Comparable, Sendable, Equatable, Hashable {
    case waiting = 0
    case provisional = 1
    case frozen = 2

    public static func < (lhs: TodayOrderPhase, rhs: TodayOrderPhase) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// 管理单账号「待看」顺序阶段与已冻结全量 ID 列表的纯值状态机。
public struct TodayOrderTracker: Sendable, Equatable, Hashable {
    public private(set) var generation: UInt64
    public private(set) var phase: TodayOrderPhase
    public private(set) var frozenOrder: [Int]?

    public init(
        generation: UInt64 = 0,
        phase: TodayOrderPhase = .waiting,
        frozenOrder: [Int]? = nil
    ) {
        self.generation = generation
        self.phase = phase
        self.frozenOrder = frozenOrder
    }

    /// 开启新一轮加载（首载或下拉刷新）：递增世代、回到 `waiting` 并清空上一轮冻结序。
    public mutating func beginLoad() -> UInt64 {
        generation &+= 1
        phase = .waiting
        frozenOrder = nil
        return generation
    }

    /// 收到本轮 `/p1/home` 结果：缓存命中进入 `provisional`，网络返回直接进入 `frozen`。
    @discardableResult
    public mutating func receiveProgress(generation expected: UInt64, fromCache: Bool) -> Bool {
        guard generation == expected else { return false }
        let target: TodayOrderPhase = fromCache ? .provisional : .frozen
        if target > phase {
            phase = target
        }
        return true
    }

    /// 本轮流结束或带已有内容刷新失败时收口为 `frozen`。
    @discardableResult
    public mutating func settle(generation expected: UInt64) -> Bool {
        guard generation == expected else { return false }
        if phase < .frozen {
            phase = .frozen
        }
        return true
    }

    /// 当前重算应传入 `resolveTodaySections` 的历史冻结序（仅在 `frozen` 阶段生效）。
    public var activeFrozenOrder: [Int]? {
        phase == .frozen ? frozenOrder : nil
    }

    /// 接受一次分区解析结果：若当前已处于 `frozen` 阶段则记录全量 `toWatchOrder`。
    public mutating func recordResolvedOrder(_ order: [Int]) {
        if phase == .frozen {
            frozenOrder = order
        }
    }
}

// MARK: - 今日各区块展示投影模型

/// 首页单部有进度作品的统一派生摘要（供「待看」与「继续」共用）。
public struct TodayProgressCard: Identifiable, Sendable, Equatable, Hashable {
    public var id: Int { subject.id }
    public let subject: SubjectBo
    public let episodes: [EpisodeBo]
    public let epButtonState: EpButtonState
    public let progressCount: ProgressCount
    public let watchedCount: Int
    public let airedCount: Int
    public let totalCount: Int
    public let bookEpStatus: Int
    public let bookTotalEps: Int
    public let bookTotalVols: Int

    public init(
        subject: SubjectBo,
        episodes: [EpisodeBo],
        epButtonState: EpButtonState,
        progressCount: ProgressCount,
        watchedCount: Int,
        airedCount: Int,
        totalCount: Int,
        bookEpStatus: Int = 0,
        bookTotalEps: Int = 0,
        bookTotalVols: Int = 0
    ) {
        self.subject = subject
        self.episodes = episodes
        self.epButtonState = epButtonState
        self.progressCount = progressCount
        self.watchedCount = max(0, watchedCount)
        self.airedCount = max(0, airedCount)
        self.totalCount = max(0, totalCount)
        self.bookEpStatus = max(0, bookEpStatus)
        self.bookTotalEps = max(0, bookTotalEps)
        self.bookTotalVols = max(0, bookTotalVols)
    }
}

/// 首页「① 待看」竖版海报卡片投影。
public struct TodayToWatchItem: Identifiable, Sendable, Equatable, Hashable {
    public var id: Int { card.subject.id }
    public let card: TodayProgressCard
    public let airedUnwatchedCount: Int

    /// 右上角已播未看数字角标文案（`<= 0` 时返回 `nil`）。
    public var unwatchedBadgeText: String? {
        airedUnwatchedCount > 0 ? String(airedUnwatchedCount) : nil
    }

    public init(card: TodayProgressCard, airedUnwatchedCount: Int) {
        self.card = card
        self.airedUnwatchedCount = max(0, airedUnwatchedCount)
    }
}

/// 首页「② 追更时间表」单张海报投影。
public struct TodayScheduleItem: Identifiable, Sendable, Equatable, Hashable {
    public var id: Int { subject.id }
    public let subject: SubjectBo
    public let nextUpcomingSort: Double
    public let airedUnwatchedCount: Int
    public let airing: AiringMinute?

    /// 左上角播出时刻文案（如 `"23:00"`、`"24:26"`；未知时为 `nil`）。
    public var timeBadgeText: String? {
        airing?.label
    }

    /// 右上角已播未看集数文案（`<= 0` 时为 `nil`）。
    public var unwatchedBadgeText: String? {
        airedUnwatchedCount > 0 ? String(airedUnwatchedCount) : nil
    }

    /// 左下角下一集完整文案（如 `"第 14 集"`、`"第 1126 集"`，不含千分位逗号）。
    public var episodeBadgeText: String {
        episodeProgressLabel(nextUpcomingSort)
    }

    /// 大字号窄空间回退的纯集号文案（如 `"14"`、`"1126"`，不含千分位逗号）。
    public var compactEpisodeBadgeText: String {
        ChogumiTextFormatting.episodeBadgeText(nextUpcomingSort)
    }

    public init(
        subject: SubjectBo,
        nextUpcomingSort: Double,
        airedUnwatchedCount: Int,
        airing: AiringMinute?
    ) {
        self.subject = subject
        self.nextUpcomingSort = nextUpcomingSort
        self.airedUnwatchedCount = max(0, airedUnwatchedCount)
        self.airing = airing
    }
}

/// 首页「② 追更时间表」单日列投影（具备完整 `Equatable` / `Identifiable` 值语义）。
public struct TodayScheduleDayGroup: Identifiable, Sendable, Equatable, Hashable {
    public let id: String
    public let daysUntil: Int
    public let date: BangumiSite.CalendarDay
    public let dayWord: String
    public let dateText: String
    public let items: [TodayScheduleItem]

    public var isToday: Bool {
        daysUntil == 0
    }

    public init(
        daysUntil: Int,
        date: BangumiSite.CalendarDay,
        items: [TodayScheduleItem]
    ) {
        self.id = "\(String(daysUntil))_\(ChogumiTextFormatting.formatIsoDate(day: date))"
        self.daysUntil = daysUntil
        self.date = date
        self.dayWord = dayOffsetLabel(daysUntil: daysUntil)
        self.dateText = ChogumiTextFormatting.formatMonthDay(day: date)
        self.items = items
    }
}

/// 首页「③ 继续」单行投影。
public struct TodayContinueItem: Identifiable, Sendable, Equatable, Hashable {
    public var id: Int { collection.subjectId }
    public let card: TodayProgressCard
    public let collection: UserCollectionBo

    public init(card: TodayProgressCard, collection: UserCollectionBo) {
        self.card = card
        self.collection = collection
    }
}

/// 首页「⑤ 好友在看」单张聚合海报卡投影。
public struct TodayFriendCardPresentation: Identifiable, Sendable, Equatable, Hashable {
    public var id: Int { group.subject.id }
    public let group: FriendSubjectGroupBo
    public let title: String
    public let subtitle: String
    public let avatars: [StackedAvatarItem]

    public init(
        group: FriendSubjectGroupBo,
        avatarURLResolver: (String?) -> URL? = { $0.flatMap(URL.init(string:)) }
    ) {
        self.group = group
        self.title = group.subject.displayName
        let verbLabel = group.latestCollectionType.displayLabel(for: group.subject.type)
        self.subtitle = "\(String(group.friends.count)) 位好友\(verbLabel)"
        self.avatars = group.friends.prefix(3).map { friend in
            let displayName = userDisplayNameOf(
                username: friend.username,
                nickname: friend.nickname,
                uid: friend.userId
            )
            return StackedAvatarItem(
                id: String(friend.userId),
                url: avatarURLResolver(friend.avatarURL),
                fallbackInitial: displayName,
                seed: friend.userId
            )
        }
    }
}

// MARK: - 候选准备与最终展示收敛（1:1 对齐核心业务不变量）

/// 未套用冻结顺序与顶部去重前的不可变区块候选快照。
public struct TodaySectionCandidates: Sendable, Equatable {
    public let toWatch: [TodayToWatchItem]
    public let scheduleGroups: [TodayScheduleDayGroup]
    public let continueItems: [TodayContinueItem]
    public let doingItems: [UserCollectionBo]

    public init(
        toWatch: [TodayToWatchItem],
        scheduleGroups: [TodayScheduleDayGroup],
        continueItems: [TodayContinueItem],
        doingItems: [UserCollectionBo]
    ) {
        self.toWatch = toWatch
        self.scheduleGroups = scheduleGroups
        self.continueItems = continueItems
        self.doingItems = doingItems
    }
}

/// 首页前四块个人追番/在看区块的最终确定性投影结果。
public struct TodaySections: Sendable, Equatable {
    public static let continueLimit = 5

    /// 最终展示的「待看」列表（已应用冻结顺序并截断至 `toWatchLimit`）。
    public let toWatch: [TodayToWatchItem]
    /// 冻结后的全量「待看」作品 ID 顺序（含超出 `toWatchLimit` 的后备项，追平离开时按序补位）。
    public let toWatchOrder: [Int]
    /// 按未来播出日分组的「追更时间表」天列。
    public let scheduleGroups: [TodayScheduleDayGroup]
    /// 扣除顶部已展示条目、按有效分类筛选并截断至 5 条后的「继续」列表。
    public let continueItems: [TodayContinueItem]
    /// 「继续」候选实际出现的分类列表（按 `SubjectType.contentDomains` 排序；不足 2 类时为空以隐藏冗余筛选菜单）。
    public let continueChips: [SubjectType]
    /// 实际生效的「继续」分类筛选（若原选分类已无候选则自动退回 `nil` 全部）。
    public let continueFilter: SubjectType?
    /// 「继续」候选已被上方「待看 / 追更时间表」完全覆盖时收合为单行「查看全部在看进度」。
    public let continueCollapsed: Bool
    /// 无逐集/卷话进度的在看作品（游戏、音乐）。
    public let doingItems: [UserCollectionBo]

    public static let empty = TodaySections(
        toWatch: [],
        toWatchOrder: [],
        scheduleGroups: [],
        continueItems: [],
        continueChips: [],
        continueFilter: nil,
        continueCollapsed: false,
        doingItems: []
    )

    /// 个人在看四区块是否全部为空（决定整页是否进入 `.empty` 引导态）。
    public var isEmpty: Bool {
        toWatch.isEmpty
            && scheduleGroups.isEmpty
            && continueItems.isEmpty
            && !continueCollapsed
            && doingItems.isEmpty
    }

    public init(
        toWatch: [TodayToWatchItem],
        toWatchOrder: [Int],
        scheduleGroups: [TodayScheduleDayGroup],
        continueItems: [TodayContinueItem],
        continueChips: [SubjectType],
        continueFilter: SubjectType?,
        continueCollapsed: Bool,
        doingItems: [UserCollectionBo]
    ) {
        self.toWatch = toWatch
        self.toWatchOrder = toWatchOrder
        self.scheduleGroups = scheduleGroups
        self.continueItems = continueItems
        self.continueChips = continueChips
        self.continueFilter = continueFilter
        self.continueCollapsed = continueCollapsed
        self.doingItems = doingItems
    }
}

/// 稳定顺序收敛纯函数：
/// - `previous == nil` 时直接采用 `sorted`；
/// - 否则已在 `previous` 中的元素保持原有相对位置（消失元素自动剔除），新增元素按 `newItemsFirst` 插入头部或追加尾部。
public func stableTodayOrder<Element, Key: Hashable>(
    previous: [Key]?,
    sorted: [Element],
    newItemsFirst: Bool = true,
    key: (Element) -> Key
) -> [Element] {
    guard let previous else { return sorted }
    var byKey: [Key: Element] = [:]
    byKey.reserveCapacity(sorted.count)
    for element in sorted where byKey[key(element)] == nil {
        byKey[key(element)] = element
    }
    let known = Set(previous)
    let added = sorted.filter { !known.contains(key($0)) }
    var kept: [Element] = []
    kept.reserveCapacity(previous.count)
    var seenPrevious = Set<Key>()
    for id in previous where seenPrevious.insert(id).inserted {
        if let match = byKey[id] {
            kept.append(match)
        }
    }
    return newItemsFirst ? (added + kept) : (kept + added)
}

/// 过滤本轮尚需发起后台补拉的条目集合：已在本轮成功尝试过（哪怕服务端章节仍少于 `eps` 计划集数）、已失败或在途的条目均不再重复发起，避免无限回填循环。
public func pendingBackfillSubjectIds(
    requested: Set<Int>,
    completed: Set<Int>,
    failed: Set<Int>,
    inFlight: Set<Int>
) -> Set<Int> {
    requested
        .subtracting(completed)
        .subtracting(failed)
        .subtracting(inFlight)
}

private func mergeTodayItemEpisodes(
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

/// 准备今日各区块不可变候选集合：
/// - 统一经 `EpisodeTracking.homeSection`、`EpisodeTracking.rankToWatch` 与 `groupScheduleByDay` 归类排序；
/// - 仅纳入收藏状态仍为 `.doing` 的条目，状态变更或移除收藏后自动下架；
/// - 自动合并本地刷新的最新章节列表，并吸纳在本地标为 `.doing` 但尚未进入上一次 `/p1/home` 快照的动画、书籍与三次元作品。
public func prepareTodaySectionCandidates(
    items: [HomeProgressItemBo],
    collections: [UserCollectionBo],
    watchStates: [Int: [Int: EpisodeStatus]],
    today: BangumiSite.CalendarDay,
    latestWatchedAt: [Int: Int64] = [:],
    broadcastStarts: [Int: Int64] = [:],
    cachedEpisodesBySubject: [Int: [EpisodeBo]] = [:]
) -> TodaySectionCandidates {
    var collectionById: [Int: UserCollectionBo] = [:]
    collectionById.reserveCapacity(collections.count)
    for collection in collections where collectionById[collection.subjectId] == nil {
        collectionById[collection.subjectId] = collection
    }

    var effectiveItems: [HomeProgressItemBo] = []
    effectiveItems.reserveCapacity(items.count + collections.count)
    var existingItemIds = Set<Int>()
    existingItemIds.reserveCapacity(items.count)
    for item in items where existingItemIds.insert(item.subject.id).inserted {
        let mergedEps = mergeTodayItemEpisodes(
            homeEpisodes: item.eps,
            cachedEpisodes: cachedEpisodesBySubject[item.subject.id]
        )
        effectiveItems.append(
            HomeProgressItemBo(
                subject: item.subject,
                eps: mergedEps,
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
              existingItemIds.insert(collection.subjectId).inserted else {
            continue
        }
        let resolvedSubject = collection.subject ?? SubjectBo(
            id: collection.subjectId,
            type: resolvedType,
            name: "作品 #\(String(collection.subjectId))",
            nameCn: "",
            hasFullDetail: false
        )
        effectiveItems.append(
            HomeProgressItemBo(
                subject: resolvedSubject,
                eps: cachedEpisodesBySubject[collection.subjectId] ?? [],
                updatedAtMillis: collection.updatedAtMillis
            )
        )
    }

    struct ResolvedEntry: Sendable {
        let item: HomeProgressItemBo
        let collection: UserCollectionBo
        let states: [Int: EpisodeStatus]
        let section: HomeSection
        let card: TodayProgressCard
    }

    let entries: [ResolvedEntry] = effectiveItems.compactMap { item in
        guard let collection = collectionById[item.subject.id], collection.type == .doing else {
            return nil
        }
        let states = watchStates[item.subject.id] ?? [:]
        // 优先合并收藏行里更新过的条目信息（如封面或总话数），缺失时回退 /p1/home 快照条目。
        let subject = collection.subject ?? item.subject
        let resolvedType = subject.type.concreteOrNil
            ?? collection.subjectType.concreteOrNil
            ?? item.subject.type.concreteOrNil
            ?? .unknown
        guard resolvedType != .unknown else { return nil }
        let totalEps = subject.eps ?? item.subject.eps ?? 0
        let totalVols = subject.volumes ?? item.subject.volumes ?? 0
        let section = EpisodeTracking.homeSection(
            subjectType: resolvedType,
            episodes: item.eps,
            watchStates: states,
            today: today
        )
        let buttonState = EpisodeTracking.epButtonState(
            subjectType: resolvedType,
            episodes: item.eps,
            watchStates: states,
            today: today,
            epStatus: collection.epStatus,
            volStatus: collection.volStatus,
            totalEps: totalEps,
            totalVols: totalVols
        )
        let progressCount = EpisodeTracking.progressCount(
            subjectType: resolvedType,
            episodes: item.eps,
            watchStates: states,
            epStatus: collection.epStatus,
            volStatus: collection.volStatus,
            totalEps: totalEps,
            totalVols: totalVols,
            collectionType: collection.type
        )
        let mains = EpisodeTracking.mainEpisodes(item.eps)
        let watchedCount = mains.isEmpty
            ? max(0, collection.epStatus)
            : mains.count { states[$0.id] == .done }
        let subjectDate = [subject.date, item.subject.date]
            .compactMap { $0 }
            .first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let airedCount = max(
            watchedCount,
            EpisodeTracking.gaugeAiredCount(
                episodes: item.eps,
                subjectDate: subjectDate,
                today: today
            )
        )
        let resolvedTotal = mains.isEmpty ? max(0, totalEps) : mains.count

        let card = TodayProgressCard(
            subject: subject,
            episodes: item.eps,
            epButtonState: buttonState,
            progressCount: progressCount,
            watchedCount: watchedCount,
            airedCount: airedCount,
            totalCount: resolvedTotal,
            bookEpStatus: collection.epStatus,
            bookTotalEps: totalEps,
            bookTotalVols: totalVols
        )
        return ResolvedEntry(
            item: item,
            collection: collection,
            states: states,
            section: section,
            card: card
        )
    }

    var entriesById: [Int: ResolvedEntry] = [:]
    entriesById.reserveCapacity(entries.count)
    for entry in entries where entriesById[entry.item.subject.id] == nil {
        entriesById[entry.item.subject.id] = entry
    }

    let rankedToWatch = EpisodeTracking.rankToWatch(
        entries
            .filter { $0.section == .toWatch }
            .map { entry in
                let activeAt = lastActiveAt(
                    collectionUpdatedAt: entry.item.updatedAtMillis,
                    latestWatchedAt: latestWatchedAt[entry.item.subject.id]
                )
                return ToWatchRank(
                    subjectId: entry.item.subject.id,
                    lastActiveAtMillis: activeAt,
                    relevantAtMillis: EpisodeTracking.toWatchRecency(
                        episodes: entry.item.eps,
                        watchStates: entry.states,
                        today: today,
                        lastActiveAtMillis: activeAt
                    ),
                    airedUnwatchedCount: EpisodeTracking.airedUnwatchedCount(
                        episodes: entry.item.eps,
                        watchStates: entry.states,
                        today: today
                    )
                )
            },
        today: today
    )

    let toWatch: [TodayToWatchItem] = rankedToWatch.compactMap { rank in
        guard let entry = entriesById[rank.subjectId] else { return nil }
        return TodayToWatchItem(
            card: entry.card,
            airedUnwatchedCount: rank.airedUnwatchedCount
        )
    }

    let ongoing = entries.filter { $0.section == .toWatch || $0.section == .scheduleOnly }
    let airingOf: (ResolvedEntry, BangumiSite.CalendarDay) -> AiringMinute? = { entry, date in
        guard let start = broadcastStarts[entry.item.subject.id] else { return nil }
        return airingMinute(bgmWeekday: date.isoWeekday, broadcastStartMillis: start)
    }

    let rawSchedule = groupScheduleByDay(
        items: ongoing,
        today: today,
        episodes: { $0.item.eps },
        airing: airingOf
    )

    let scheduleGroups: [TodayScheduleDayGroup] = rawSchedule.compactMap { group in
        let scheduleItems: [TodayScheduleItem] = group.items.compactMap { entry in
            guard let upcoming = EpisodeTracking.nextUpcomingEpisode(episodes: entry.item.eps, today: today) else {
                return nil
            }
            return TodayScheduleItem(
                subject: entry.card.subject,
                nextUpcomingSort: upcoming.sort,
                airedUnwatchedCount: EpisodeTracking.airedUnwatchedCount(
                    episodes: entry.item.eps,
                    watchStates: entry.states,
                    today: today
                ),
                airing: airingOf(entry, group.date)
            )
        }
        guard !scheduleItems.isEmpty else { return nil }
        return TodayScheduleDayGroup(
            daysUntil: group.daysUntil,
            date: group.date,
            items: scheduleItems
        )
    }

    let continueItems = entries
        .filter { $0.section != .inProgress }
        .sorted { lhs, rhs in
            if lhs.item.updatedAtMillis != rhs.item.updatedAtMillis {
                return lhs.item.updatedAtMillis > rhs.item.updatedAtMillis
            }
            return lhs.item.subject.id < rhs.item.subject.id
        }
        .map { TodayContinueItem(card: $0.card, collection: $0.collection) }

    let doingItems = collections
        .filter { collection in
            let resolvedType = collection.subjectType.concreteOrNil
                ?? collection.subject?.type.concreteOrNil
                ?? .unknown
            return collection.type == .doing
                && resolvedType != .unknown
                && EpisodeTracking.homeSection(
                    subjectType: resolvedType,
                    episodes: [],
                    watchStates: [:],
                    today: today
                ) == .inProgress
        }
        .sorted { lhs, rhs in
            if lhs.updatedAtMillis != rhs.updatedAtMillis {
                return lhs.updatedAtMillis > rhs.updatedAtMillis
            }
            return lhs.subjectId < rhs.subjectId
        }

    return TodaySectionCandidates(
        toWatch: toWatch,
        scheduleGroups: scheduleGroups,
        continueItems: continueItems,
        doingItems: doingItems
    )
}

/// 将候选集合收敛为最终展示区块：
/// 1. 按 `previousToWatchOrder` 稳定重排全量「待看」（新进项排末尾，不挤走已有卡片）并截断至 `toWatchLimit`；
/// 2. 从「继续」中剔除已在「待看」可见区或「追更时间表」出现的作品，使未挤入「待看」前 N 名且已完结的作品回落至「继续」；
/// 3. 推导有效分类菜单（`>= 2` 个分类才披露 `Menu`）、最多 5 条截断与全覆盖收合态（`continueCollapsed`）。
public func resolveTodaySections(
    candidates: TodaySectionCandidates,
    continueFilter: SubjectType?,
    previousToWatchOrder: [Int]? = nil,
    toWatchLimit: Int = ToWatchLimit.default
) -> TodaySections {
    let ordered = stableTodayOrder(
        previous: previousToWatchOrder,
        sorted: candidates.toWatch,
        newItemsFirst: false,
        key: \.card.subject.id
    )
    let clampedLimit = max(0, toWatchLimit)
    let visibleToWatch = Array(ordered.prefix(clampedLimit))

    var displayedAboveIds = Set<Int>()
    displayedAboveIds.reserveCapacity(visibleToWatch.count + candidates.scheduleGroups.count * 2)
    for item in visibleToWatch {
        displayedAboveIds.insert(item.card.subject.id)
    }
    for group in candidates.scheduleGroups {
        for item in group.items {
            displayedAboveIds.insert(item.subject.id)
        }
    }

    let continueCandidates = candidates.continueItems.filter { !displayedAboveIds.contains($0.card.subject.id) }
    let continueDomains = SubjectType.contentDomains.filter { domain in
        continueCandidates.contains { $0.card.subject.type == domain }
    }
    let effectiveFilter: SubjectType? = if let continueFilter, continueDomains.contains(continueFilter) {
        continueFilter
    } else {
        nil
    }
    let continueItems = Array(
        continueCandidates
            .filter { effectiveFilter == nil || $0.card.subject.type == effectiveFilter }
            .prefix(TodaySections.continueLimit)
    )

    return TodaySections(
        toWatch: visibleToWatch,
        toWatchOrder: ordered.map(\.card.subject.id),
        scheduleGroups: candidates.scheduleGroups,
        continueItems: continueItems,
        continueChips: continueDomains.count >= 2 ? continueDomains : [],
        continueFilter: effectiveFilter,
        continueCollapsed: continueCandidates.isEmpty && !displayedAboveIds.isEmpty,
        doingItems: candidates.doingItems
    )
}
