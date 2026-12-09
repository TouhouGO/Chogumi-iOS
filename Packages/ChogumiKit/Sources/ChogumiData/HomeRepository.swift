import ChogumiModel
import ChogumiNetwork
import Foundation
import Synchronization

/// 首页数据仓库（`/p1/home` 进度区块与好友在看动态）。
///
/// 关键约束：
/// - `/p1/home` 响应大且慢，必须缓存优先（`CacheTTL.homeProgressMillis`）；
/// - 服务端各区块独立 `.catch()`，空 `progress` 不可区分「无在看」与「区块失败」，故仅在非空时替换本地缓存；
/// - 未登录请求必须传 `accessToken: nil` 完全省略 `Authorization` 头；
/// - `eps[]` 在条目超 72 集时被截断为 73 元素窗口，绝不向界面发射截断窗口，未补全前先经 `WatchStateStore.refreshEpisodeHistory` 并行回填。
public final class HomeRepository: Sendable {
    public static let syncConcurrency = 4

    private struct CachedHomeEpisode: Codable, Sendable {
        let id: Int
        let type: Int
        let name: String
        let nameCn: String
        let sort: Double
        let airdate: String

        init(from episode: EpisodeBo) {
            self.id = episode.id
            self.type = episode.type
            self.name = episode.name
            self.nameCn = episode.nameCn
            self.sort = episode.sort
            self.airdate = episode.airdate
        }

        func toBo(subjectId: Int) -> EpisodeBo {
            EpisodeBo(
                id: id,
                subjectId: subjectId,
                type: type,
                name: name,
                nameCn: nameCn,
                sort: sort,
                airdate: airdate
            )
        }
    }

    private struct BackfillResult: Sendable {
        let subjectId: Int
        let history: EpisodeHistory?
        let failure: Failure?
    }

    private struct BackfillOutcome: Sendable {
        let items: [HomeProgressItemBo]
        let confirmedEmpty: Set<Int>
        let failure: Failure?
    }

    private let nextAPI: NextAPI
    private let database: CacheDatabase
    private let tokenStore: TokenStore
    private let watchStateStore: WatchStateStore
    private let holds: LocalProgressHolds
    private let clock: any AppClock
    private let changeSubscribers = Mutex<[UUID: AsyncStream<Void>.Continuation]>([:])

    public init(
        nextAPI: NextAPI,
        database: CacheDatabase,
        tokenStore: TokenStore,
        watchStateStore: WatchStateStore,
        holds: LocalProgressHolds = LocalProgressHolds(),
        clock: any AppClock = SystemClock()
    ) {
        self.nextAPI = nextAPI
        self.database = database
        self.tokenStore = tokenStore
        self.watchStateStore = watchStateStore
        self.holds = holds
        self.clock = clock
    }

    /// 首页进度区块：缓存优先 + 后台刷新 + 截断作品并行回填（绝不发射截断窗口）。
    public func getHomeProgress(refresh: Bool = false) -> AsyncStream<Load<[HomeProgressItemBo]>> {
        AsyncStream { continuation in
            let task = Task {
                let rawSession: AccountSession
                do {
                    rawSession = try await self.tokenStore.session()
                } catch {
                    if let failure = try? classifyFailure(error) {
                        continuation.yield(.failed(failure))
                    }
                    continuation.finish()
                    return
                }
                let session: AccountSession? = rawSession.isAuthenticated ? rawSession : nil
                let cachedAt: Int64
                if let accountId = session?.userId {
                    cachedAt = (try? await self.database.homeProgressMeta(accountId: accountId)) ?? 0
                } else {
                    cachedAt = 0
                }

                let inner = cachedNetworkStream(
                    refresh: refresh,
                    ttlMillis: CacheTTL.homeProgressMillis,
                    clock: self.clock,
                    readCache: { () async throws -> [HomeProgressRecord]? in
                        guard let accountId = session?.userId else { return nil }
                        let rows = try await self.database.homeProgress(accountId: accountId)
                        return rows.isEmpty ? nil : rows
                    },
                    mapCache: { rows in
                        try await self.hydrateProgressRows(rows)
                    },
                    cachedAtMillis: { _ in
                        cachedAt
                    },
                    fetchNetwork: {
                        try await self.fetchProgress(session: session)
                    },
                    writeCache: { _ in
                        // 四表落库已在 fetchProgress 的单事务中完成。
                    }
                )

                do {
                    for await load in inner {
                        try Task.checkCancellation()
                        switch load {
                        case .pending, .failed:
                            continuation.yield(load)
                        case .ready(let items, let fromCache):
                            let restored = try await self.restoreCompleteProgress(items: items, session: session)
                            if let restored {
                                continuation.yield(.ready(restored, fromCache: fromCache))
                            }
                            if !fromCache || restored == nil {
                                let forceRepaginate = !fromCache && refresh
                                if let backfill = try await self.backfillTruncated(
                                    items: items,
                                    forceRepaginate: forceRepaginate,
                                    session: session
                                ) {
                                    let completed = try await self.restoreCompleteProgress(
                                        items: backfill.items,
                                        session: session,
                                        confirmedEmpty: backfill.confirmedEmpty
                                    )
                                    if let completed {
                                        continuation.yield(.ready(completed, fromCache: false))
                                    } else if restored == nil {
                                        continuation.yield(.failed(backfill.failure ?? .unknown))
                                    }
                                } else if restored == nil {
                                    continuation.yield(.failed(.unknown))
                                }
                            }
                        }
                    }
                } catch is CancellationError {
                    // 正常取消
                } catch {
                    if let failure = try? classifyFailure(error) {
                        continuation.yield(.failed(failure))
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    /// 订阅首页进度快照落库事件（每次 `/p1/home` 成功提交至本地缓存后广播一次）。
    public func observeLocalChanges() -> AsyncStream<Void> {
        AsyncStream { continuation in
            let id = UUID()
            self.changeSubscribers.withLock { $0[id] = continuation }
            continuation.onTermination = { [weak self] _ in
                self?.changeSubscribers.withLock { _ = $0.removeValue(forKey: id) }
            }
        }
    }

    /// 仅读本地：返回指定账号已缓存的首页进度条目，供小组件等本地消费者零网络复用。
    public func cachedHomeProgress(expectedSession: AccountSession) async throws -> [HomeProgressItemBo] {
        try await tokenStore.requireCurrent(expectedSession)
        guard expectedSession.isAuthenticated, let accountId = expectedSession.userId else { return [] }
        let rows = try await database.homeProgress(accountId: accountId)
        guard !rows.isEmpty else { return [] }
        let hydrated = try await hydrateProgressRows(rows)
        try await tokenStore.requireCurrent(expectedSession)
        return hydrated
    }

    /// 仅读本地：返回指定或当前账号首页进度缓存中每部作品的章节列表（按元数据新鲜度合并本地全章节与首页窗口）。
    public func cachedEpisodes(expectedSession: AccountSession? = nil) async throws -> [Int: [EpisodeBo]] {
        let session: AccountSession
        if let expectedSession {
            try await tokenStore.requireCurrent(expectedSession)
            session = expectedSession
        } else {
            session = try await tokenStore.session()
        }
        guard session.isAuthenticated, let accountId = session.userId else { return [:] }
        let rows = try await database.homeProgress(accountId: accountId)
        guard !rows.isEmpty else { return [:] }
        let homeSnapshotMillis = (try? await database.homeProgressMeta(accountId: accountId)) ?? 0
        let subjectIds = rows.map(\.subjectId)
        let fullBySubject = Dictionary(
            grouping: try await database.episodes(subjectIds: subjectIds),
            by: \.subjectId
        )
        let fetchedAtBySubject = (try? await database.episodesFetchedAt(subjectIds: subjectIds)) ?? [:]
        var result: [Int: [EpisodeBo]] = [:]
        result.reserveCapacity(rows.count)
        for row in rows {
            let window = Self.decodeCachedEpisodes(row.epsJson, subjectId: row.subjectId)
            let localEpisodes = fullBySubject[row.subjectId] ?? []
            let localFetchedAt = localEpisodes.isEmpty ? 0 : (fetchedAtBySubject[row.subjectId] ?? 0)
            result[row.subjectId] = Self.mergeFreshEpisodes(
                localEpisodes: localEpisodes,
                homeEpisodes: window,
                localFetchedAtMillis: localFetchedAt,
                homeSnapshotMillis: homeSnapshotMillis
            )
        }
        return result
    }

    /// 单条目本地快路径：仅读取并解码指定 `subjectId` 的首页窗口与本地全章节缓存（与 `cachedEpisodes(expectedSession:)` 共用同一新鲜度合并函数）。
    public func cachedEpisodes(
        subjectId: Int,
        expectedSession: AccountSession? = nil
    ) async throws -> [EpisodeBo]? {
        let session: AccountSession
        if let expectedSession {
            try await tokenStore.requireCurrent(expectedSession)
            session = expectedSession
        } else {
            session = try await tokenStore.session()
        }
        guard session.isAuthenticated, let accountId = session.userId else { return nil }
        guard let row = try await database.homeProgress(accountId: accountId, subjectId: subjectId) else {
            return nil
        }
        let homeSnapshotMillis = (try? await database.homeProgressMeta(accountId: accountId)) ?? 0
        let window = Self.decodeCachedEpisodes(row.epsJson, subjectId: subjectId)
        let localEpisodes = try await database.episodes(subjectIds: [subjectId])
        let localFetchedAt = localEpisodes.isEmpty
            ? 0
            : ((try? await database.episodesFetchedAt(subjectId: subjectId)) ?? 0)
        return Self.mergeFreshEpisodes(
            localEpisodes: localEpisodes,
            homeEpisodes: window,
            localFetchedAtMillis: localFetchedAt,
            homeSnapshotMillis: homeSnapshotMillis
        )
    }

    /// 按元数据新鲜度合并本地全章节缓存与首页窗口章节（小组件快照构建与动作解析共用单一真源）：
    /// - 本地章节 `localFetchedAtMillis >= homeSnapshotMillis` 且非空时，以更新的本地元数据覆盖首页窗口；
    /// - 否则以更新的首页窗口元数据覆盖本地全章节，同时保留窗口外已缓存的完整章节。
    public static func mergeFreshEpisodes(
        localEpisodes: [EpisodeBo],
        homeEpisodes: [EpisodeBo],
        localFetchedAtMillis: Int64,
        homeSnapshotMillis: Int64
    ) -> [EpisodeBo] {
        guard !localEpisodes.isEmpty else { return homeEpisodes }
        guard !homeEpisodes.isEmpty else { return localEpisodes }
        let preferLocal = localFetchedAtMillis >= homeSnapshotMillis
        var byId: [Int: EpisodeBo] = [:]
        byId.reserveCapacity(max(localEpisodes.count, homeEpisodes.count))
        if preferLocal {
            for ep in homeEpisodes {
                byId[ep.id] = ep
            }
            for ep in localEpisodes {
                byId[ep.id] = ep
            }
        } else {
            for ep in localEpisodes {
                byId[ep.id] = ep
            }
            for ep in homeEpisodes {
                byId[ep.id] = ep
            }
        }
        return byId.values.sorted { lhs, rhs in
            if lhs.sort != rhs.sort { return lhs.sort < rhs.sort }
            return lhs.id < rhs.id
        }
    }

    /// 好友条目收藏动态（不缓存，仅登录可读；条目摘要批量合并入 `subjects` 表）。
    public func getFriendsSubjectCollections(
        subjectType: SubjectType,
        limit: Int = 10
    ) async throws(CancellationError) -> Outcome<[FriendActivityBo]> {
        try await outcomeOf {
            let session = try await self.tokenStore.session()
            guard session.isAuthenticated else {
                throw Failure.notLoggedIn
            }
            let page = try await self.tokenStore.withSessionToken(knownSession: session) { _, token in
                try await self.nextAPI.getFriendsSubjectCollections(
                    subjectType: subjectType.rawValue,
                    limit: limit,
                    offset: 0,
                    accessToken: token
                )
            }
            return try await self.tokenStore.commitForSession(session) {
                let now = self.clock.nowMillis()
                let snapshots = page.data.map { $0.subject.toSnapshot(updatedAtMillis: now) }
                let mergedSubjects = try await self.database.mergeSubjects(snapshots)
                return zip(page.data, mergedSubjects).map { dto, record in
                    FriendActivityBo(
                        userId: dto.user.id,
                        username: dto.user.username,
                        nickname: WebHTMLParser.unescapeHTMLEntities(dto.user.nickname),
                        avatarURL: userAvatarURL(
                            large: dto.user.avatar.large,
                            medium: dto.user.avatar.medium,
                            small: dto.user.avatar.small
                        ),
                        subject: record.toBo(),
                        collectionType: CollectionType.from(dto.collectionType) ?? .unknown,
                        updatedAtMillis: dto.updatedAt * 1000
                    )
                }
            }
        }
    }

    // MARK: - Private

    private func fetchProgress(session: AccountSession?) async throws -> [HomeProgressItemBo] {
        let start = await holds.beginRead()
        let token: String?
        if let session {
            token = try await tokenStore.token(for: session)
        } else {
            token = nil
        }
        let response = try await nextAPI.getHome(accessToken: token)
        if let session {
            try await tokenStore.requireCurrent(session)
        }

        let items = response.progress.map { $0.toBo() }
        let now = clock.nowMillis()
        let snapshots = response.progress.map { $0.subject.toProgressSnapshot(updatedAtMillis: now) }

        guard let session, let accountId = session.userId else {
            _ = try await database.mergeSubjects(snapshots)
            return items
        }

        let collectionRows = response.progress.map { item in
            UserCollectionRecord(
                accountId: accountId,
                subjectId: item.subject.id,
                subjectType: item.subject.type,
                type: item.interest.type,
                rate: item.interest.rate,
                tagsJson: UserCollectionRecord.encodeTags(item.interest.tags),
                epStatus: item.interest.epStatus,
                volStatus: item.interest.volStatus,
                comment: item.interest.comment,
                isPrivate: item.interest.isPrivate,
                updatedAtMillis: item.interest.updatedAt * 1000,
                detailsLoaded: true
            )
        }

        let watchStateRows = response.progress.flatMap { item in
            item.eps.map { ep in
                EpisodeWatchStateRecord(
                    accountId: accountId,
                    subjectId: item.subject.id,
                    episodeId: ep.id,
                    status: ep.collection?.status ?? EpisodeStatus.none.rawValue,
                    updatedAtMillis: (ep.collection?.updatedAt ?? 0) * 1000
                )
            }
        }

        let progressRows = items.map { item in
            HomeProgressRecord(
                accountId: accountId,
                subjectId: item.subject.id,
                subjectType: item.subject.type.rawValue,
                epsJson: Self.encodeCachedEpisodes(item.eps),
                updatedAtMillis: item.updatedAtMillis
            )
        }

        let resolvedItems: [HomeProgressItemBo] = try await tokenStore.commitForSession(session) {
            try await self.holds.applyRead(start) { protected in
                try await self.database.commitHomeSnapshot(
                    accountId: accountId,
                    subjectSnapshots: snapshots,
                    collectionRows: collectionRows,
                    watchStateRows: watchStateRows,
                    progressRows: progressRows,
                    protectedSubjectIds: protected,
                    syncedAtMillis: now
                )
                if progressRows.isEmpty {
                    let cachedRows = try await self.database.homeProgress(accountId: accountId)
                    return cachedRows.isEmpty ? [] : try await self.hydrateProgressRows(cachedRows)
                }
                guard !protected.isEmpty else {
                    return items
                }
                let unprotected = items.filter { !protected.contains($0.subject.id) }
                let preservedRows = try await self.database.homeProgress(accountId: accountId)
                    .filter { protected.contains($0.subjectId) }
                let preservedItems = preservedRows.isEmpty ? [] : try await self.hydrateProgressRows(preservedRows)
                return (unprotected + preservedItems).sorted { lhs, rhs in
                    if lhs.updatedAtMillis != rhs.updatedAtMillis {
                        return lhs.updatedAtMillis > rhs.updatedAtMillis
                    }
                    return lhs.subject.id < rhs.subject.id
                }
            }
        }
        broadcastLocalChange()
        return resolvedItems
    }

    private func broadcastLocalChange() {
        let continuations = changeSubscribers.withLock { Array($0.values) }
        for continuation in continuations {
            continuation.yield(())
        }
    }

    private func hydrateProgressRows(_ rows: [HomeProgressRecord]) async throws -> [HomeProgressItemBo] {
        let subjects = try await database.subjects(ids: rows.map(\.subjectId))
        let byId = Dictionary(uniqueKeysWithValues: subjects.map { ($0.id, $0.toBo()) })
        return rows.map { row in
            HomeProgressItemBo(
                subject: byId[row.subjectId] ?? SubjectBo(
                    id: row.subjectId,
                    type: SubjectType.from(row.subjectType) ?? .unknown,
                    name: "",
                    nameCn: ""
                ),
                eps: Self.decodeCachedEpisodes(row.epsJson, subjectId: row.subjectId),
                updatedAtMillis: row.updatedAtMillis
            )
        }
    }

    private func restoreCompleteProgress(
        items: [HomeProgressItemBo],
        session: AccountSession?,
        confirmedEmpty: Set<Int> = []
    ) async throws -> [HomeProgressItemBo]? {
        var restored: [HomeProgressItemBo] = []
        restored.reserveCapacity(items.count)
        for item in items {
            if confirmedEmpty.contains(item.subject.id) {
                restored.append(item)
            } else if let complete = try await restoreComplete(item: item, session: session) {
                restored.append(complete)
            } else {
                return nil
            }
        }
        return restored
    }

    private func restoreComplete(
        item: HomeProgressItemBo,
        session: AccountSession?
    ) async throws -> HomeProgressItemBo? {
        if EpisodeTracking.isEpisodeListComplete(
            subjectType: item.subject.type,
            subjectEps: item.subject.eps ?? 0,
            episodes: item.eps
        ) {
            return item
        }
        let full = try await database.episodes(subjectIds: [item.subject.id])
        guard !full.isEmpty else { return nil }
        let merged = Self.mergeEpisodeMetadata(full: full, window: item.eps)
        let states: [Int: EpisodeStatus]
        if let session {
            states = try await watchStateStore.cachedWatchStates(subjectId: item.subject.id, expectedSession: session)
        } else {
            states = [:]
        }
        let mains = EpisodeTracking.mainEpisodes(merged)
        if mains.contains(where: { states[$0.id] == nil }) {
            return nil
        }
        return HomeProgressItemBo(subject: item.subject, eps: merged, updatedAtMillis: item.updatedAtMillis)
    }

    private func backfillTruncated(
        items: [HomeProgressItemBo],
        forceRepaginate: Bool,
        session: AccountSession?
    ) async throws -> BackfillOutcome? {
        let truncated = items.filter {
            !EpisodeTracking.isEpisodeListComplete(
                subjectType: $0.subject.type,
                subjectEps: $0.subject.eps ?? 0,
                episodes: $0.eps
            )
        }
        guard !truncated.isEmpty else { return nil }

        let stale: [HomeProgressItemBo]
        if forceRepaginate {
            stale = truncated
        } else {
            let currentIds: Set<Int>
            if let session {
                currentIds = try await watchStateStore.currentWatchHistories(
                    subjectIds: truncated.map(\.subject.id),
                    session: session
                )
            } else {
                currentIds = []
            }
            let now = clock.nowMillis()
            var needsBackfill: [HomeProgressItemBo] = []
            for item in truncated {
                if try await !keepsLocalHistory(item: item, currentIds: currentIds, nowMillis: now, session: session) {
                    needsBackfill.append(item)
                }
            }
            stale = needsBackfill
        }
        guard !stale.isEmpty else { return nil }

        var results: [BackfillResult] = []
        results.reserveCapacity(stale.count)
        try await withThrowingTaskGroup(of: BackfillResult.self) { group in
            var iterator = stale.makeIterator()
            for _ in 0..<min(Self.syncConcurrency, stale.count) {
                if let item = iterator.next() {
                    group.addTask {
                        try await self.backfillOne(subjectId: item.subject.id, session: session)
                    }
                }
            }
            while let result = try await group.next() {
                results.append(result)
                if let nextItem = iterator.next() {
                    group.addTask {
                        try await self.backfillOne(subjectId: nextItem.subject.id, session: session)
                    }
                }
            }
        }

        var fullBySubject: [Int: [EpisodeBo]] = [:]
        var confirmedEmpty = Set<Int>()
        var firstFailure: Failure?
        for result in results {
            if let history = result.history {
                fullBySubject[result.subjectId] = history.episodes
                if history.confirmedEmpty {
                    confirmedEmpty.insert(result.subjectId)
                }
            } else if firstFailure == nil {
                firstFailure = result.failure
            }
        }

        let updatedItems = items.map { item -> HomeProgressItemBo in
            guard let fullEpisodes = fullBySubject[item.subject.id] else { return item }
            return HomeProgressItemBo(subject: item.subject, eps: fullEpisodes, updatedAtMillis: item.updatedAtMillis)
        }
        return BackfillOutcome(items: updatedItems, confirmedEmpty: confirmedEmpty, failure: firstFailure)
    }

    private func backfillOne(subjectId: Int, session: AccountSession?) async throws -> BackfillResult {
        let outcome = try await watchStateStore.refreshEpisodeHistory(subjectId: subjectId, expectedSession: session)
        switch outcome {
        case .success(let history):
            return BackfillResult(subjectId: subjectId, history: history, failure: nil)
        case .failed(let failure):
            return BackfillResult(subjectId: subjectId, history: nil, failure: failure)
        }
    }

    private func keepsLocalHistory(
        item: HomeProgressItemBo,
        currentIds: Set<Int>,
        nowMillis: Int64,
        session: AccountSession?
    ) async throws -> Bool {
        guard currentIds.contains(item.subject.id) else { return false }
        let chapters = try await database.episodes(subjectIds: [item.subject.id])
        guard !chapters.isEmpty else { return false }
        let fetchedAt = try await database.episodesFetchedAt(subjectId: item.subject.id)
        if CacheTTL.isCacheStale(cachedAtMillis: fetchedAt, ttlMillis: CacheTTL.episodesMillis, nowMillis: nowMillis) {
            return false
        }
        if EpisodeTracking.mainEpisodes(chapters).count < (item.subject.eps ?? 0) {
            return false
        }
        return try await restoreComplete(item: item, session: session) != nil
    }

    private static func mergeEpisodeMetadata(full: [EpisodeBo], window: [EpisodeBo]) -> [EpisodeBo] {
        mergeFreshEpisodes(
            localEpisodes: full,
            homeEpisodes: window,
            localFetchedAtMillis: 0,
            homeSnapshotMillis: 1
        )
    }

    private static func encodeCachedEpisodes(_ episodes: [EpisodeBo]) -> String {
        let cached = episodes.map(CachedHomeEpisode.init(from:))
        guard let data = try? JSONEncoder().encode(cached),
              let text = String(data: data, encoding: .utf8) else {
            return "[]"
        }
        return text
    }

    private static func decodeCachedEpisodes(_ json: String, subjectId: Int) -> [EpisodeBo] {
        guard let data = json.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([CachedHomeEpisode].self, from: data) else {
            return []
        }
        return decoded.map { $0.toBo(subjectId: subjectId) }
    }
}
