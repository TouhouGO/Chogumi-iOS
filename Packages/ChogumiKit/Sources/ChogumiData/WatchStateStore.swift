import ChogumiModel
import ChogumiNetwork
import Foundation
import Synchronization

/// 单集本地/服务端观看状态及其时间戳（供回滚恢复历史观看日期，避免污染生涯统计）。
public struct EpisodeWatchEntry: Sendable, Equatable {
    public let status: EpisodeStatus
    public let updatedAtMillis: Int64

    public init(status: EpisodeStatus, updatedAtMillis: Int64) {
        self.status = status
        self.updatedAtMillis = updatedAtMillis
    }
}

/// 单次完整逐集历史拉取的结果（含章节列表与「服务端确认为零集」标志）。
public struct EpisodeHistory: Sendable, Equatable {
    public let episodes: [EpisodeBo]
    public let confirmedEmpty: Bool

    public init(episodes: [EpisodeBo], confirmedEmpty: Bool) {
        self.episodes = episodes
        self.confirmedEmpty = confirmedEmpty
    }
}

/// 本地逐集历史账本：区分「已有章节」「与服务端已看条数一致」「含已看记录」三组条目集合。
public struct WatchHistoryLedger: Sendable, Equatable {
    public let chaptered: Set<Int>
    public let current: Set<Int>
    public let withWatchedRecords: Set<Int>

    public init(chaptered: Set<Int>, current: Set<Int>, withWatchedRecords: Set<Int>) {
        self.chaptered = chaptered
        self.current = current
        self.withWatchedRecords = withWatchedRecords
    }
}

/// 一部作品的本地逐集记录是否仍与服务端对得上（首页长篇补全与全量同步共用的唯一判定）：
/// 本地有章节且本地「看过」记录数等于收藏行的 `epStatus`（含 SP）。
public func watchHistoryCurrent(hasChapters: Bool, watchedRows: Int, epStatus: Int) -> Bool {
    hasChapters && watchedRows == epStatus
}

/// 本人逐集观看状态读写仓库。
///
/// 关键约束：
/// - 逐集刷新一律走 v0 `/v0/users/-/collections/{subjectId}/episodes` 全量分页（无 72 集窗口截断且显式返回 `type = 0`）；
/// - 服务端落库经 `LocalProgressHolds` 跳过正写或读后已改条目；
/// - 写穿仅 upsert 变化的正片行，严禁 `replaceForSubject` 误删 SP/OP/ED，同时在同事务更新收藏行的 `ep_status`。
public final class WatchStateStore: Sendable {
    public static let pageSize = 100

    private let collectionAPI: CollectionAPI
    private let database: CacheDatabase
    private let tokenStore: TokenStore
    private let clock: any AppClock
    private let holds: LocalProgressHolds
    private let changeSubscribers = Mutex<[UUID: AsyncStream<Set<Int>>.Continuation]>([:])

    public init(
        collectionAPI: CollectionAPI,
        database: CacheDatabase,
        tokenStore: TokenStore,
        clock: any AppClock = SystemClock(),
        holds: LocalProgressHolds = LocalProgressHolds()
    ) {
        self.collectionAPI = collectionAPI
        self.database = database
        self.tokenStore = tokenStore
        self.clock = clock
        self.holds = holds
    }

    /// 订阅本地逐集观看状态与书籍进度写穿通知（发送变更的条目 ID 集合，覆盖乐观写入、失败回滚与服务端刷新落库）。
    public func observeLocalChanges() -> AsyncStream<Set<Int>> {
        AsyncStream { continuation in
            let id = UUID()
            self.changeSubscribers.withLock { $0[id] = continuation }
            continuation.onTermination = { _ in
                self.changeSubscribers.withLock { _ = $0.removeValue(forKey: id) }
            }
        }
    }

    /// 读取本地已缓存的逐集观看状态。
    public func cachedWatchStates(
        subjectId: Int,
        expectedSession: AccountSession? = nil
    ) async throws -> [Int: EpisodeStatus] {
        try await cachedWatchEntries(subjectId: subjectId, expectedSession: expectedSession).mapValues(\.status)
    }

    /// 读取本地已缓存的逐集观看状态及其时间戳。
    public func cachedWatchEntries(
        subjectId: Int,
        expectedSession: AccountSession? = nil
    ) async throws -> [Int: EpisodeWatchEntry] {
        let session: AccountSession
        if let expectedSession {
            session = expectedSession
        } else {
            session = try await tokenStore.requireSession()
        }
        guard let accountId = session.userId else { throw Failure.notLoggedIn }
        let rows = try await database.episodeWatchStates(accountId: accountId, subjectId: subjectId)
        return Self.toWatchEntryMap(rows)
    }

    /// 仅读本地：`subjectIds` 中本地逐集记录仍与服务端 `epStatus` 对得上的作品集合。
    public func currentWatchHistories(
        subjectIds: [Int],
        session: AccountSession
    ) async throws -> Set<Int> {
        try await watchHistoryLedger(subjectIds: subjectIds, session: session).current
    }

    /// 仅读本地：汇总 `subjectIds` 的章节存在性、一致性与已看记录集合。
    public func watchHistoryLedger(
        subjectIds: [Int],
        session: AccountSession
    ) async throws -> WatchHistoryLedger {
        guard session.isAuthenticated, let accountId = session.userId, !subjectIds.isEmpty else {
            return WatchHistoryLedger(chaptered: [], current: [], withWatchedRecords: [])
        }
        let collections = try await database.userCollections(accountId: accountId, subjectIds: subjectIds)
        let epStatusById = Dictionary(uniqueKeysWithValues: collections.map { ($0.subjectId, $0.epStatus) })
        let chapters = try await database.episodes(subjectIds: subjectIds)
        let chaptered = Set(chapters.map(\.subjectId))
        let stateRows = try await database.episodeWatchStates(accountId: accountId, subjectIds: subjectIds)
        let groupedStates = Dictionary(grouping: stateRows, by: \.subjectId)
        var watchedCountById: [Int: Int] = [:]
        for (subjectId, rows) in groupedStates {
            let states = Self.toWatchStateMap(rows)
            watchedCountById[subjectId] = EpisodeTracking.watchedRecordCount(states.values)
        }
        var current = Set<Int>()
        for id in subjectIds {
            if let epStatus = epStatusById[id],
               watchHistoryCurrent(
                   hasChapters: chaptered.contains(id),
                   watchedRows: watchedCountById[id] ?? 0,
                   epStatus: epStatus
               ) {
                current.insert(id)
            }
        }
        let withWatched = Set(watchedCountById.compactMap { $0.value > 0 ? $0.key : nil })
        return WatchHistoryLedger(chaptered: chaptered, current: current, withWatchedRecords: withWatched)
    }

    /// 单集观看状态写入（例如特别篇单独切换）。
    public func updateEpisodeStatus(
        episodeId: Int,
        status: EpisodeStatus,
        expectedSession: AccountSession? = nil
    ) async throws(CancellationError) -> Outcome<Void> {
        try await outcomeOf {
            let session: AccountSession
            if let expectedSession {
                session = expectedSession
            } else {
                session = try await self.tokenStore.requireSession()
            }
            let token = try await self.tokenStore.requireToken(for: session)
            try await self.collectionAPI.putEpisodeStatus(episodeId: episodeId, type: status.rawValue, accessToken: token)
            try await self.tokenStore.requireCurrent(session)
        }
    }

    /// 批量更新章节观看状态。
    public func updateEpisodeBatch(
        subjectId: Int,
        episodeIds: [Int],
        status: EpisodeStatus,
        expectedSession: AccountSession? = nil
    ) async throws(CancellationError) -> Outcome<Void> {
        try await outcomeOf {
            let session: AccountSession
            if let expectedSession {
                session = expectedSession
            } else {
                session = try await self.tokenStore.requireSession()
            }
            let token = try await self.tokenStore.requireToken(for: session)
            try await self.collectionAPI.patchEpisodeBatch(
                subjectId: subjectId,
                episodeIds: episodeIds,
                type: status.rawValue,
                accessToken: token
            )
            try await self.tokenStore.requireCurrent(session)
        }
    }

    /// 从服务端全量拉取逐集状态并原子替换落库（受 `LocalProgressHolds` 保护）。
    public func refreshEpisodeWatchStates(
        subjectId: Int,
        expectedSession: AccountSession? = nil
    ) async throws(CancellationError) -> Outcome<[Int: EpisodeStatus]> {
        try await outcomeOf {
            let session: AccountSession
            if let expectedSession {
                session = expectedSession
            } else {
                session = try await self.tokenStore.requireSession()
            }
            guard let accountId = session.userId else { throw Failure.notLoggedIn }
            let start = await self.holds.beginRead()
            let (rows, _, _) = try await self.fetchUserEpisodeRows(subjectId: subjectId, session: session)
            let didWrite = try await self.tokenStore.commitForSession(session) {
                try await self.holds.applyRead(start) { protected -> Bool in
                    guard !protected.contains(subjectId) else { return false }
                    try await self.database.replaceEpisodeWatchStates(
                        accountId: accountId,
                        subjectId: subjectId,
                        records: rows,
                        syncedAtMillis: self.clock.nowMillis()
                    )
                    return true
                }
            }
            if didWrite {
                self.notifyLocalChanges(subjectIds: [subjectId])
            }
            return Self.toWatchStateMap(rows)
        }
    }

    /// 仅读取服务端逐集状态、不落库（用于进度提交前计算状态式差量，避免覆盖本地乐观态）。
    public func fetchServerEpisodeWatchStates(
        subjectId: Int,
        expectedSession: AccountSession? = nil
    ) async throws(CancellationError) -> Outcome<[Int: EpisodeStatus]> {
        switch try await fetchServerEpisodeWatchEntries(subjectId: subjectId, expectedSession: expectedSession) {
        case .success(let entries):
            return .success(entries.mapValues(\.status))
        case .failed(let failure):
            return .failed(failure)
        }
    }

    /// 仅读取服务端逐集状态及原始观看时间戳、不落库（供失败回滚还原历史观看日期）。
    public func fetchServerEpisodeWatchEntries(
        subjectId: Int,
        expectedSession: AccountSession? = nil
    ) async throws(CancellationError) -> Outcome<[Int: EpisodeWatchEntry]> {
        try await outcomeOf {
            let session: AccountSession
            if let expectedSession {
                session = expectedSession
            } else {
                session = try await self.tokenStore.requireSession()
            }
            let (rows, _, _) = try await self.fetchUserEpisodeRows(subjectId: subjectId, session: session)
            return Self.toWatchEntryMap(rows)
        }
    }

    /// 一次拉取同时刷新章节列表与逐集状态（单事务落库；受保护条目仅写章节、不动逐集状态）。
    public func refreshEpisodeHistory(
        subjectId: Int,
        expectedSession: AccountSession? = nil
    ) async throws(CancellationError) -> Outcome<EpisodeHistory> {
        try await outcomeOf {
            let session: AccountSession
            if let expectedSession {
                session = expectedSession
            } else {
                session = try await self.tokenStore.requireSession()
            }
            guard let accountId = session.userId else { throw Failure.notLoggedIn }
            let start = await self.holds.beginRead()
            let (rows, episodes, confirmedEmpty) = try await self.fetchUserEpisodeRows(subjectId: subjectId, session: session)
            let didWriteWatchStates = try await self.tokenStore.commitForSession(session) {
                try await self.holds.applyRead(start) { protected -> Bool in
                    let isProtected = protected.contains(subjectId)
                    try await self.database.replaceEpisodeHistory(
                        accountId: accountId,
                        subjectId: subjectId,
                        episodes: episodes,
                        watchStates: isProtected ? nil : rows,
                        fetchedAtMillis: self.clock.nowMillis()
                    )
                    return !isProtected
                }
            }
            if didWriteWatchStates {
                self.notifyLocalChanges(subjectIds: [subjectId])
            }
            return EpisodeHistory(episodes: episodes, confirmedEmpty: confirmedEmpty)
        }
    }

    /// 逐集状态写穿：仅 upsert 目标中实际变化的正片行（绝不碰非正片），并在同事务更新收藏行的 `ep_status`。
    public func syncEpisodeWatchStates(
        subjectId: Int,
        episodes: [EpisodeBo],
        target: [Int: EpisodeStatus],
        session: AccountSession,
        updatedAtMillisByEpisode: [Int: Int64] = [:]
    ) async throws(CancellationError) -> Outcome<Void> {
        let mainTarget = Dictionary(
            uniqueKeysWithValues: EpisodeTracking.mainEpisodes(episodes).map { ep in
                (ep.id, target[ep.id] ?? .none)
            }
        )
        return try await syncLocalStates(
            subjectId: subjectId,
            target: mainTarget,
            session: session,
            updatedAtMillisByEpisode: updatedAtMillisByEpisode
        )
    }

    /// 回滚恢复正片状态及其历史观看时间戳（绝不碰非正片），并在同事务重算收藏行的 `ep_status`。
    public func restoreEpisodeWatchEntries(
        subjectId: Int,
        episodes: [EpisodeBo],
        entries: [Int: EpisodeWatchEntry],
        session: AccountSession
    ) async throws(CancellationError) -> Outcome<Void> {
        let mains = EpisodeTracking.mainEpisodes(episodes)
        var mainTarget: [Int: EpisodeStatus] = [:]
        var timestamps: [Int: Int64] = [:]
        mainTarget.reserveCapacity(mains.count)
        timestamps.reserveCapacity(mains.count)
        for ep in mains {
            let entry = entries[ep.id]
            mainTarget[ep.id] = entry?.status ?? EpisodeStatus.none
            timestamps[ep.id] = entry?.updatedAtMillis ?? 0
        }
        return try await syncLocalStates(
            subjectId: subjectId,
            target: mainTarget,
            session: session,
            updatedAtMillisByEpisode: timestamps
        )
    }

    /// 写穿单集（含特别篇）状态变更并同步收藏行的 `ep_status`。
    public func syncSingleEpisodeWatchState(
        subjectId: Int,
        episodeId: Int,
        status: EpisodeStatus,
        session: AccountSession
    ) async throws(CancellationError) -> Outcome<Void> {
        try await syncLocalStates(subjectId: subjectId, target: [episodeId: status], session: session)
    }

    /// 回滚恢复单集（含特别篇）状态及其历史观看时间戳，并在同事务重算收藏行的 `ep_status`。
    public func restoreSingleEpisodeWatchEntry(
        subjectId: Int,
        episodeId: Int,
        entry: EpisodeWatchEntry,
        session: AccountSession
    ) async throws(CancellationError) -> Outcome<Void> {
        try await syncLocalStates(
            subjectId: subjectId,
            target: [episodeId: entry.status],
            session: session,
            updatedAtMillisByEpisode: [episodeId: entry.updatedAtMillis]
        )
    }

    /// 按本地 `episode_watch_states` 当前真源重算并同步收藏行的 `ep_status`（不改动任何逐集行）。
    public func resyncCollectionWatchedCount(
        subjectId: Int,
        session: AccountSession
    ) async throws(CancellationError) -> Outcome<Void> {
        try await syncLocalStates(subjectId: subjectId, target: [:], session: session)
    }

    func currentTimeMillis() -> Int64 {
        clock.nowMillis()
    }

    /// 写穿书籍收藏的话数 / 卷数进度（供 `EpTapCoordinator` 乐观写入与失败回滚）。
    public func syncBookProgress(
        subjectId: Int,
        session: AccountSession,
        epStatus: Int? = nil,
        volStatus: Int? = nil
    ) async throws(CancellationError) -> Outcome<Void> {
        try await outcomeOf {
            guard let accountId = session.userId else { throw Failure.notLoggedIn }
            let now = self.clock.nowMillis()
            try await self.tokenStore.commitForSession(session) {
                await self.holds.markWritten(subjectId: subjectId)
                try await self.database.updateBookCollectionProgress(
                    accountId: accountId,
                    subjectId: subjectId,
                    epStatus: epStatus,
                    volStatus: volStatus,
                    nowMillis: now
                )
            }
            self.notifyLocalChanges(subjectIds: [subjectId])
        }
    }

    // MARK: - Private

    private func notifyLocalChanges(subjectIds: Set<Int>) {
        guard !subjectIds.isEmpty else { return }
        let continuations = changeSubscribers.withLock { Array($0.values) }
        for continuation in continuations {
            continuation.yield(subjectIds)
        }
    }

    private func syncLocalStates(
        subjectId: Int,
        target: [Int: EpisodeStatus],
        session: AccountSession,
        updatedAtMillisByEpisode: [Int: Int64] = [:]
    ) async throws(CancellationError) -> Outcome<Void> {
        try await outcomeOf {
            guard let accountId = session.userId else { throw Failure.notLoggedIn }
            let now = self.clock.nowMillis()
            try await self.tokenStore.commitForSession(session) {
                await self.holds.markWritten(subjectId: subjectId)
                try await self.database.upsertWatchStatesAndSyncCount(
                    accountId: accountId,
                    subjectId: subjectId,
                    target: target,
                    nowMillis: now,
                    updatedAtMillisByEpisode: updatedAtMillisByEpisode
                )
            }
            self.notifyLocalChanges(subjectIds: [subjectId])
        }
    }

    private func fetchUserEpisodeRows(
        subjectId: Int,
        session: AccountSession
    ) async throws -> (rows: [EpisodeWatchStateRecord], episodes: [EpisodeBo], confirmedEmpty: Bool) {
        guard let accountId = session.userId else { throw Failure.notLoggedIn }
        let token = try await tokenStore.token(for: session)
        let firstTotal = FirstPageTotalBox()
        let dtos = try await fetchAllPages(limit: Self.pageSize) { offset, limit in
            try await self.tokenStore.requireCurrent(session)
            let page = try await self.collectionAPI.getUserEpisodeCollections(
                subjectId: subjectId,
                limit: limit,
                offset: offset,
                accessToken: token
            )
            if offset == 0 {
                firstTotal.set(page.total)
            }
            return page.toSlice()
        }
        try await tokenStore.requireCurrent(session)
        let rows = dtos.map { dto in
            EpisodeWatchStateRecord(
                accountId: accountId,
                subjectId: subjectId,
                episodeId: dto.episode.id,
                status: dto.type,
                updatedAtMillis: dto.updatedAt * 1000
            )
        }
        let episodes = dtos
            .map { $0.episode.toDomain(fallbackSubjectId: subjectId) }
            .sorted { lhs, rhs in
                if lhs.sort != rhs.sort { return lhs.sort < rhs.sort }
                return lhs.id < rhs.id
            }
        let confirmedEmpty = firstTotal.value == 0 && dtos.isEmpty
        return (rows, episodes, confirmedEmpty)
    }

    private static func toWatchStateMap(_ rows: [EpisodeWatchStateRecord]) -> [Int: EpisodeStatus] {
        var result: [Int: EpisodeStatus] = [:]
        result.reserveCapacity(rows.count)
        for row in rows {
            result[row.episodeId] = EpisodeStatus.from(row.status) ?? EpisodeStatus.none
        }
        return result
    }

    private static func toWatchEntryMap(_ rows: [EpisodeWatchStateRecord]) -> [Int: EpisodeWatchEntry] {
        var result: [Int: EpisodeWatchEntry] = [:]
        result.reserveCapacity(rows.count)
        for row in rows {
            result[row.episodeId] = EpisodeWatchEntry(
                status: EpisodeStatus.from(row.status) ?? EpisodeStatus.none,
                updatedAtMillis: row.updatedAtMillis
            )
        }
        return result
    }
}

private final class FirstPageTotalBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored = -1

    func set(_ value: Int) {
        lock.lock()
        stored = value
        lock.unlock()
    }

    var value: Int {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }
}
