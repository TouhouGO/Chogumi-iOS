import ChogumiModel
import ChogumiNetwork
import Foundation
import Synchronization

/// 单类公开收藏分页拉取进度。
public struct CollectionSyncProgress: Sendable, Equatable {
    public let active: Bool
    public let completedPages: Int
    public let totalPages: Int?

    public init(active: Bool, completedPages: Int, totalPages: Int?) {
        self.active = active
        self.completedPages = completedPages
        self.totalPages = totalPages
    }
}

/// 他人某一类公开收藏的自动汇总上限（1,000 条 = v0 每页 50 的 20 页）。
public let autoSummarizeCollectionLimit = 1_000

/// 是否在打开他人资料「关于」时自动汇总该类公开收藏。
public func shouldAutoSummarize(count: Int) -> Bool {
    (1...autoSummarizeCollectionLimit).contains(count)
}

/// 他人公开收藏的会话内内存缓存（LRU 保留最近 3 位用户，绝不落本地 `user_collections` 表）。
///
/// 约束：
/// - 仅将条目摘要合并进公共 `subjects` 表，收藏行只在内存存活并随查看者 `AccountSession` 切换整体作废；
/// - 非刷新冷读经 `SharedFetch` 单飞合并，并向所有并发调用方广播单调推进的页进度；
/// - 刷新拉取携带单调版本号，旧请求晚返回绝不覆盖新结果；
/// - 统计复用与本人相同的 `StatisticsInput.calculateCollectionStatistics()`，以 `otherWatchedEpisodes` 近似集数并标估算。
public final class OtherUserCollectionsCache: Sendable {
    public static let maxUsers = 3
    public static let pageSize = 50
    public static let fetchConcurrency = 4

    private struct FetchKey: Hashable, Sendable {
        let session: AccountSession
        let username: String
        let subjectType: SubjectType
    }

    private struct CachedBucket: Sendable {
        let values: [UserCollectionBo]
        let version: Int64
    }

    private struct WriteOrder: Sendable {
        var active: Int = 0
        var newestSuccess: Int64 = Int64.min
    }

    private struct CacheState: Sendable {
        var session: AccountSession?
        var buckets = LRUCache<String, [SubjectType: CachedBucket]>(maxCount: OtherUserCollectionsCache.maxUsers)
        var nextVersion: Int64 = 0
        var writeOrders: [FetchKey: WriteOrder] = [:]
    }

    private struct ProgressListener: Sendable {
        let id: UUID
        let callback: @Sendable (CollectionSyncProgress) -> Void
    }

    private struct ProgressGroup: Sendable {
        var listeners: [ProgressListener] = []
        var latest: CollectionSyncProgress?
    }

    private let collectionAPI: CollectionAPI
    private let database: CacheDatabase
    private let tokenStore: TokenStore
    private let clock: any AppClock
    private let state = Mutex(CacheState())
    private let progressGroups = Mutex<[FetchKey: ProgressGroup]>([:])
    private let fetches = SharedFetch<FetchKey, Outcome<[UserCollectionBo]>>()

    public init(
        collectionAPI: CollectionAPI,
        database: CacheDatabase,
        tokenStore: TokenStore,
        clock: any AppClock = SystemClock()
    ) {
        self.collectionAPI = collectionAPI
        self.database = database
        self.tokenStore = tokenStore
        self.clock = clock
    }

    public func hasCached(username: String, subjectType: SubjectType) -> Bool {
        state.withLock { state in
            state.buckets.peekValue(forKey: username)?[subjectType] != nil
        }
    }

    /// 读取某用户某类型的全部公开收藏（命中同会话缓存直接返回，否则单飞拉取）。
    public func collections(
        for username: String,
        subjectType: SubjectType,
        refresh: Bool = false,
        onProgress: @escaping @Sendable (CollectionSyncProgress) -> Void = { _ in }
    ) async throws(CancellationError) -> Outcome<[UserCollectionBo]> {
        let session: AccountSession
        do {
            session = try await tokenStore.session()
        } catch let cancel as CancellationError {
            throw cancel
        } catch {
            return .failed(try classifyFailure(error))
        }

        let key = FetchKey(session: session, username: username, subjectType: subjectType)
        if let hit = state.withLock({ state -> [UserCollectionBo]? in
            if state.session != session {
                state.buckets.removeAll()
                state.session = session
            }
            guard !refresh else { return nil }
            return state.buckets.value(forKey: username)?[subjectType]?.values
        }) {
            return .success(hit)
        }

        if refresh {
            return try await performTrackedFetch(key: key, onProgress: onProgress)
        }

        let listenerId = UUID()
        let listener = ProgressListener(id: listenerId, callback: onProgress)
        let replay: CollectionSyncProgress? = progressGroups.withLock { groups in
            var group = groups[key] ?? ProgressGroup()
            group.listeners.append(listener)
            groups[key] = group
            return group.latest
        }
        if let replay {
            onProgress(replay)
        }

        defer {
            progressGroups.withLock { groups in
                guard var group = groups[key] else { return }
                group.listeners.removeAll { $0.id == listenerId }
                if group.listeners.isEmpty {
                    groups.removeValue(forKey: key)
                } else {
                    groups[key] = group
                }
            }
        }

        let fetched: Outcome<[UserCollectionBo]>
        do {
            fetched = try await fetches.fetch(for: key) {
                if let hit = self.state.withLock({ state -> [UserCollectionBo]? in
                    guard state.session == session else { return nil }
                    return state.buckets.value(forKey: username)?[subjectType]?.values
                }) {
                    return .success(hit)
                }
                self.broadcastProgress(
                    key: key,
                    progress: CollectionSyncProgress(active: true, completedPages: 0, totalPages: nil)
                )
                return try await self.performTrackedFetch(key: key) { progress in
                    self.broadcastProgress(key: key, progress: progress)
                }
            }
        } catch let cancel as CancellationError {
            throw cancel
        } catch {
            return .failed(try classifyFailure(error))
        }

        let sessionCheck = try await outcomeOf {
            try await self.tokenStore.requireCurrent(session)
        }
        if case .failed(let failure) = sessionCheck {
            return .failed(failure)
        }
        return fetched
    }

    public func statistics(
        for username: String,
        subjectType: SubjectType,
        currentYear: Int,
        refresh: Bool = false,
        onProgress: @escaping @Sendable (CollectionSyncProgress) -> Void = { _ in }
    ) async throws(CancellationError) -> Outcome<CollectionStatistics> {
        switch try await collections(
            for: username,
            subjectType: subjectType,
            refresh: refresh,
            onProgress: onProgress
        ) {
        case .success(let items):
            return .success(Self.computeStatistics(items, currentYear: currentYear))
        case .failed(let failure):
            return .failed(failure)
        }
    }

    public func overallStatistics(
        for username: String,
        subjectTypes: [SubjectType],
        currentYear: Int
    ) async throws(CancellationError) -> Outcome<CollectionStatistics> {
        var combined: [UserCollectionBo] = []
        for subjectType in subjectTypes {
            switch try await collections(for: username, subjectType: subjectType) {
            case .success(let items):
                combined.append(contentsOf: items)
            case .failed(let failure):
                return .failed(failure)
            }
        }
        return .success(Self.computeStatistics(combined, currentYear: currentYear))
    }

    /// 汇总他人指定内容域的完整生涯统计（复用 `StatisticsInput`，无逐集记录与阵容，估算集数时长）。
    public func careerStatistics(
        for username: String,
        subjectTypes: [SubjectType],
        currentYear: Int,
        refresh: Bool = false
    ) async throws(CancellationError) -> Outcome<CareerStatistics> {
        var byType: [SubjectType: CollectionStatistics] = [:]
        var combined: [UserCollectionBo] = []

        for subjectType in subjectTypes {
            switch try await collections(for: username, subjectType: subjectType, refresh: refresh) {
            case .success(let items):
                byType[subjectType] = Self.computeStatistics(items, currentYear: currentYear)
                combined.append(contentsOf: items)
            case .failed(let failure):
                return .failed(failure)
            }
        }
        for domain in SubjectType.contentDomains where byType[domain] == nil {
            byType[domain] = CollectionStatistics()
        }
        let overall = Self.computeStatistics(combined, currentYear: currentYear)
        return .success(CareerStatistics(byType: byType, overall: overall))
    }

    /// 用户卡片封面拼图：非强制刷新且命中完整缓存时读缓存，否则取最新第 1 页且不写入完整缓存。
    public func coverPicks(
        for username: String,
        subjectType: SubjectType,
        currentYear: Int,
        refresh: Bool = false
    ) async throws(CancellationError) -> Outcome<[SubjectBo]> {
        let session: AccountSession
        do {
            session = try await tokenStore.session()
        } catch let cancel as CancellationError {
            throw cancel
        } catch {
            return .failed(try classifyFailure(error))
        }

        if !refresh,
           let cached = state.withLock({ state -> [UserCollectionBo]? in
               guard state.session == session else { return nil }
               return state.buckets.value(forKey: username)?[subjectType]?.values
           }) {
            return .success(Self.computeStatistics(cached, currentYear: currentYear).coverPicks)
        }

        let firstPage = try await outcomeOf {
            let token: String?
            if session.isAuthenticated {
                token = try await self.tokenStore.token(for: session)
            } else {
                token = nil
            }
            let page = try await self.collectionAPI.getUserCollections(
                username: username,
                subjectType: subjectType.rawValue,
                type: nil,
                limit: Self.pageSize,
                offset: 0,
                accessToken: token
            )
            try await self.tokenStore.requireCurrent(session)
            return projectPublicCollections(uniquePublicCollectionRows(page.data), mergedRecords: [])
        }
        switch firstPage {
        case .success(let items):
            return .success(Self.computeStatistics(items, currentYear: currentYear).coverPicks)
        case .failed(let failure):
            return .failed(failure)
        }
    }

    // MARK: - Private

    private func performTrackedFetch(
        key: FetchKey,
        onProgress: @escaping @Sendable (CollectionSyncProgress) -> Void
    ) async throws(CancellationError) -> Outcome<[UserCollectionBo]> {
        let version: Int64 = state.withLock { state in
            state.nextVersion += 1
            var order = state.writeOrders[key] ?? WriteOrder()
            order.active += 1
            state.writeOrders[key] = order
            return state.nextVersion
        }
        defer {
            state.withLock { state in
                guard var order = state.writeOrders[key] else { return }
                order.active -= 1
                if order.active <= 0 {
                    state.writeOrders.removeValue(forKey: key)
                } else {
                    state.writeOrders[key] = order
                }
            }
        }

        let result = try await fetchCollections(
            viewer: key.session,
            username: key.username,
            subjectType: key.subjectType,
            onProgress: onProgress
        )
        if case .success(let items) = result {
            state.withLock { state in
                guard state.session == key.session,
                      var order = state.writeOrders[key],
                      version > order.newestSuccess else {
                    return
                }
                order.newestSuccess = version
                state.writeOrders[key] = order
                var userMap = state.buckets.value(forKey: key.username) ?? [:]
                if (userMap[key.subjectType]?.version ?? Int64.min) < version {
                    userMap[key.subjectType] = CachedBucket(values: items, version: version)
                    state.buckets.setValue(userMap, forKey: key.username)
                }
            }
        }
        return result
    }

    private func fetchCollections(
        viewer: AccountSession,
        username: String,
        subjectType: SubjectType,
        onProgress: @escaping @Sendable (CollectionSyncProgress) -> Void
    ) async throws(CancellationError) -> Outcome<[UserCollectionBo]> {
        try await outcomeOf {
            let token: String?
            if viewer.isAuthenticated {
                token = try await self.tokenStore.token(for: viewer)
            } else {
                token = nil
            }
            let counter = Mutex<(completed: Int, totalPages: Int?)>((0, nil))
            let dtos = try await fetchAllPages(
                limit: Self.pageSize,
                maxConcurrentPages: Self.fetchConcurrency
            ) { offset, limit in
                try await self.tokenStore.requireCurrent(viewer)
                let page = try await self.collectionAPI.getUserCollections(
                    username: username,
                    subjectType: subjectType.rawValue,
                    type: nil,
                    limit: limit,
                    offset: offset,
                    accessToken: token
                )
                let slice = page.toSlice()
                let effectiveLimit = page.limit > 0 ? page.limit : limit
                let planned: Int? = slice.total > 0 ? ((slice.total + effectiveLimit - 1) / effectiveLimit) : nil
                let snapshot = counter.withLock { state -> CollectionSyncProgress in
                    state.completed += 1
                    if let planned {
                        state.totalPages = max(state.totalPages ?? 0, planned)
                    }
                    return CollectionSyncProgress(
                        active: true,
                        completedPages: state.completed,
                        totalPages: state.totalPages
                    )
                }
                onProgress(snapshot)
                return slice
            }

            try await self.tokenStore.requireCurrent(viewer)
            let now = self.clock.nowMillis()
            let rows = uniquePublicCollectionRows(dtos)
            let snapshots = rows.compactMap { $0.subject?.toSnapshot(updatedAtMillis: now) }
            let mergedRecords = try await self.database.mergeSubjects(snapshots)
            try await self.tokenStore.requireCurrent(viewer)
            return projectPublicCollections(rows, mergedRecords: mergedRecords)
        }
    }

    private func broadcastProgress(key: FetchKey, progress: CollectionSyncProgress) {
        let listeners = progressGroups.withLock { groups -> [@Sendable (CollectionSyncProgress) -> Void] in
            guard var group = groups[key] else { return [] }
            if let previous = group.latest {
                let advances = progress.completedPages > previous.completedPages
                    || (progress.completedPages == previous.completedPages
                        && (progress.totalPages ?? 0) >= (previous.totalPages ?? 0))
                guard advances else { return [] }
            }
            group.latest = progress
            groups[key] = group
            return group.listeners.map(\.callback)
        }
        for callback in listeners {
            callback(progress)
        }
    }

    private static func computeStatistics(
        _ collections: [UserCollectionBo],
        currentYear: Int
    ) -> CollectionStatistics {
        StatisticsInput(
            collections: collections,
            watchedMainEpisodes: otherWatchedEpisodes(collections),
            episodesApproximate: true,
            currentYear: currentYear
        ).calculateCollectionStatistics()
    }
}
