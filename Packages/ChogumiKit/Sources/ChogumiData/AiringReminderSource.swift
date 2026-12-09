import ChogumiModel
import Foundation

/// 放送提醒本地快照（全量本地只读，单次读取内所有表绑定同一 `AccountSession`，杜绝换号串数据）。
public struct AiringReminderLocalSnapshot: Sendable, Equatable {
    public let session: AccountSession
    public let allowNsfw: Bool
    public let today: BangumiSite.CalendarDay
    public let week: [Int: CalendarDaySections]
    public let followed: [FollowedWork]
    public let watchStatesBySubject: [Int: [Int: EpisodeStatus]]
    public let nextEpisodeIdBySubject: [Int: Int]
    public let collectionsBySubject: [Int: UserCollectionBo]

    public var accountId: Int? { session.userId }

    public init(
        session: AccountSession,
        allowNsfw: Bool = false,
        today: BangumiSite.CalendarDay,
        week: [Int: CalendarDaySections],
        followed: [FollowedWork],
        watchStatesBySubject: [Int: [Int: EpisodeStatus]],
        nextEpisodeIdBySubject: [Int: Int],
        collectionsBySubject: [Int: UserCollectionBo]
    ) {
        self.session = session
        self.allowNsfw = allowNsfw
        self.today = today
        self.week = week
        self.followed = followed
        self.watchStatesBySubject = watchStatesBySubject
        self.nextEpisodeIdBySubject = nextEpisodeIdBySubject
        self.collectionsBySubject = collectionsBySubject
    }
}

/// 放送提醒统一数据源（与每日放送页、首页进度共享同一份本地缓存，不额外发独立接口）：
/// - `loadLocalSnapshot()` 全程零网络，读前读后双重绑定同一 `AccountSession`，并严格按 `NsfwControlling` 过滤隐藏条目；
/// - `refreshStaleSources()` 供后台刷新任务按 TTL 续鲜放送表、时刻表与首页进度，单项失败不阻断其余项。
public final class AiringReminderSource: Sendable {
    private let calendarRepository: CalendarRepository
    private let airingTimeRepository: AiringTimeRepository
    private let homeRepository: HomeRepository
    private let collectionStore: CollectionStore
    private let watchStateStore: WatchStateStore
    private let subjectEpisodesRepository: SubjectEpisodesRepository?
    private let nsfwControl: any NsfwControlling
    private let tokenStore: TokenStore
    private let clock: any AppClock

    public init(
        calendarRepository: CalendarRepository,
        airingTimeRepository: AiringTimeRepository,
        homeRepository: HomeRepository,
        collectionStore: CollectionStore,
        watchStateStore: WatchStateStore,
        subjectEpisodesRepository: SubjectEpisodesRepository? = nil,
        nsfwControl: any NsfwControlling = StaticNsfwFilter(showNsfw: false),
        tokenStore: TokenStore,
        clock: any AppClock = SystemClock()
    ) {
        self.calendarRepository = calendarRepository
        self.airingTimeRepository = airingTimeRepository
        self.homeRepository = homeRepository
        self.collectionStore = collectionStore
        self.watchStateStore = watchStateStore
        self.subjectEpisodesRepository = subjectEpisodesRepository
        self.nsfwControl = nsfwControl
        self.tokenStore = tokenStore
        self.clock = clock
    }

    /// 仅读本地：组装当前登录账号的整周放送表、在追作品、逐集观看态与下一集映射；未登录或途中换号返回 `nil`。
    public func loadLocalSnapshot() async throws -> AiringReminderLocalSnapshot? {
        let session = try await tokenStore.session()
        guard session.isAuthenticated, session.userId != nil else { return nil }
        let allowNsfw = await nsfwControl.showNsfw(for: session)

        let calendar = try await calendarRepository.cachedCalendar(expectedSession: session)
        let broadcastStarts: [Int: Int64]
        switch try await airingTimeRepository.cachedBroadcastStarts() {
        case .success(let map):
            broadcastStarts = map
        case .failed(let failure):
            throw failure
        }

        let animeDoing = try await collectionStore.cachedUserCollections(
            subjectType: .anime,
            type: .doing,
            expectedSession: session
        )
        let realDoing = try await collectionStore.cachedUserCollections(
            subjectType: .real,
            type: .doing,
            expectedSession: session
        )
        let rawDoing = animeDoing + realDoing
        let doingCollections = allowNsfw
            ? rawDoing
            : rawDoing.filter { !($0.subject?.nsfw ?? false) }
        let airingEpisodes = try await homeRepository.cachedEpisodes(expectedSession: session)
        let rawFollowed = followedWorks(
            collections: doingCollections,
            calendar: calendar,
            airingEpisodes: airingEpisodes
        )
        let followed = allowNsfw ? rawFollowed : rawFollowed.filter { !$0.subject.nsfw }

        let today = airingDate(atMillis: clock.nowMillis())
        let week = calendarWeek(
            calendar: calendar,
            followed: followed,
            today: today,
            broadcastStarts: broadcastStarts
        )

        var collectionsBySubject: [Int: UserCollectionBo] = [:]
        collectionsBySubject.reserveCapacity(doingCollections.count)
        for item in doingCollections {
            collectionsBySubject[item.subjectId] = item
        }

        var watchStatesBySubject: [Int: [Int: EpisodeStatus]] = [:]
        var nextEpisodeIdBySubject: [Int: Int] = [:]
        for work in followed {
            let states = try await watchStateStore.cachedWatchStates(
                subjectId: work.subject.id,
                expectedSession: session
            )
            watchStatesBySubject[work.subject.id] = states
            if let episodes = work.episodes,
               case .next(let nextEpisode, _) = EpisodeTracking.epButtonState(
                   episodes: episodes,
                   watchStates: states,
                   today: today
               ) {
                nextEpisodeIdBySubject[work.subject.id] = nextEpisode.id
            }
        }

        try await tokenStore.requireCurrent(session)
        return AiringReminderLocalSnapshot(
            session: session,
            allowNsfw: allowNsfw,
            today: today,
            week: week,
            followed: followed,
            watchStatesBySubject: watchStatesBySubject,
            nextEpisodeIdBySubject: nextEpisodeIdBySubject,
            collectionsBySubject: collectionsBySubject
        )
    }

    /// 供通知「看过了」与小组件勾选动作共用：按 `subjectId` 与 `expectedEpisodeId` 解析延迟进度目标；
    /// 仅当该集仍严格等于条目的「下一集」时返回有效目标，避免过时通知或旧快照误标后续集数。
    public func resolveWatchedActionTarget(
        subjectId: Int,
        expectedEpisodeId: Int,
        expectedSession: AccountSession,
        todayOverride: BangumiSite.CalendarDay? = nil
    ) async throws -> AdvanceTarget? {
        try await tokenStore.requireCurrent(expectedSession)
        let allowNsfw = await nsfwControl.showNsfw(for: expectedSession)
        guard let collection = try await collectionStore.cachedCollection(
            subjectId: subjectId,
            expectedSession: expectedSession
        ), collection.type == .doing,
              allowNsfw || !(collection.subject?.nsfw ?? false) else {
            return nil
        }
        let resolvedEpisodes: [EpisodeBo]
        if let homeEpisodes = try await homeRepository.cachedEpisodes(
            subjectId: subjectId,
            expectedSession: expectedSession
        ), !homeEpisodes.isEmpty {
            resolvedEpisodes = homeEpisodes
        } else if let cachedEpisodes = try await subjectEpisodesRepository?.cachedEpisodes(subjectId: subjectId),
                  !cachedEpisodes.isEmpty {
            resolvedEpisodes = cachedEpisodes
        } else {
            return nil
        }
        let states = try await watchStateStore.cachedWatchStates(
            subjectId: subjectId,
            expectedSession: expectedSession
        )
        let today = todayOverride ?? airingDate(atMillis: clock.nowMillis())
        guard case .next(let nextEpisode, _) = EpisodeTracking.epButtonState(
            episodes: resolvedEpisodes,
            watchStates: states,
            today: today
        ), nextEpisode.id == expectedEpisodeId else {
            return nil
        }
        let subjectType = collection.subject?.type ?? collection.subjectType
        let totalEps = collection.subject?.eps ?? 0
        let totalVols = collection.subject?.volumes ?? 0
        try await tokenStore.requireCurrent(expectedSession)
        return AdvanceTarget(
            subject: ProgressSubject(
                subjectId: subjectId,
                subjectType: subjectType,
                episodes: resolvedEpisodes,
                totalEps: totalEps,
                totalVols: totalVols,
                hasCollection: true
            ),
            today: today,
            expectedEpisodeId: expectedEpisodeId
        )
    }

    /// 仅读本地：解析指定在看作品当前的「下一话」章节 ID（供乐观写入失败回滚后精确绑定失败提示对应的章节 ID）。
    public func resolveCurrentNextEpisodeId(
        subjectId: Int,
        expectedSession: AccountSession,
        todayOverride: BangumiSite.CalendarDay? = nil
    ) async throws -> Int? {
        try await tokenStore.requireCurrent(expectedSession)
        let allowNsfw = await nsfwControl.showNsfw(for: expectedSession)
        guard let collection = try await collectionStore.cachedCollection(
            subjectId: subjectId,
            expectedSession: expectedSession
        ), collection.type == .doing,
              allowNsfw || !(collection.subject?.nsfw ?? false) else {
            return nil
        }
        let resolvedEpisodes: [EpisodeBo]
        if let homeEpisodes = try await homeRepository.cachedEpisodes(
            subjectId: subjectId,
            expectedSession: expectedSession
        ), !homeEpisodes.isEmpty {
            resolvedEpisodes = homeEpisodes
        } else if let cachedEpisodes = try await subjectEpisodesRepository?.cachedEpisodes(subjectId: subjectId),
                  !cachedEpisodes.isEmpty {
            resolvedEpisodes = cachedEpisodes
        } else {
            return nil
        }
        let states = try await watchStateStore.cachedWatchStates(
            subjectId: subjectId,
            expectedSession: expectedSession
        )
        let today = todayOverride ?? airingDate(atMillis: clock.nowMillis())
        guard case .next(let nextEpisode, _) = EpisodeTracking.epButtonState(
            episodes: resolvedEpisodes,
            watchStates: states,
            today: today
        ) else {
            return nil
        }
        try await tokenStore.requireCurrent(expectedSession)
        return nextEpisode.id
    }

    /// 后台刷新按各自 TTL 续鲜放送表、时刻表与首页进度（全部为 best-effort，断网或单项失败互不影响）。
    public func refreshStaleSources() async {
        _ = try? await airingTimeRepository.refreshIfStale()
        for await load in calendarRepository.getCalendar(refresh: false) {
            if case .ready(_, fromCache: false) = load { break }
            if case .failed = load { break }
        }
        for await load in homeRepository.getHomeProgress(refresh: false) {
            if case .ready(_, fromCache: false) = load { break }
            if case .failed = load { break }
        }
    }
}

/// 通知快捷动作与小组件勾选共用的后台限时标记协调入口（单一真源，避免各自维护超时竞速逻辑）。
public enum WatchedActionRunner {
    public static let defaultTimeoutSeconds: TimeInterval = 15.0

    @discardableResult
    public static func runWithTimeout(
        origin: ProgressOrigin,
        subjectId: Int,
        episodeId: Int,
        expectedSession: AccountSession,
        todayOverride: BangumiSite.CalendarDay? = nil,
        timeoutSeconds: TimeInterval = defaultTimeoutSeconds,
        coordinator: EpTapCoordinator,
        source: AiringReminderSource
    ) async -> ProgressAdvanceWaitOutcome {
        await withTaskGroup(of: ProgressAdvanceWaitOutcome.self) { group in
            group.addTask {
                do {
                    return try await coordinator.advanceResolvedAndWaitOutcome(
                        origin: origin,
                        expectedSession: expectedSession
                    ) {
                        try await source.resolveWatchedActionTarget(
                            subjectId: subjectId,
                            expectedEpisodeId: episodeId,
                            expectedSession: expectedSession,
                            todayOverride: todayOverride
                        )
                    }
                } catch {
                    return .failed(.interrupted)
                }
            }
            group.addTask {
                do {
                    try await Task.sleep(for: .seconds(timeoutSeconds))
                    return .failed(.timeout)
                } catch {
                    return .notDispatched
                }
            }
            let first = await group.next() ?? .failed(.timeout)
            group.cancelAll()
            return first
        }
    }
}
