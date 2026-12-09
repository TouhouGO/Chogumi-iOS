import ChogumiModel
import ChogumiNetwork
import Foundation

/// 频道热门标签目录（每类型缓存使用次数前 5000，筛选面板输入建议的本地数据源）。
public actor TagCatalogRepository {
    public static let catalogSize = 5000
    public static let pageSize = 100
    public static let refreshParallelism = 2
    public static let defaultSearchLimit = 50
    /// 刷新失败后的退避时长（5 分钟），避免空库或服务异常时重复打满全部标签分页。
    public static let failureBackoffMillis: Int64 = 5 * 60 * 1000

    private let nextAPI: NextAPI
    private let database: CacheDatabase
    private let nsfwFilter: any NsfwControlling
    private let tokenStore: TokenStore
    private let clock: any AppClock

    private var lockedTypes: Set<Int> = []
    private var waitersByType: [Int: [CheckedContinuation<Void, Never>]] = [:]

    public init(
        nextAPI: NextAPI,
        database: CacheDatabase,
        nsfwFilter: any NsfwControlling,
        tokenStore: TokenStore,
        clock: any AppClock = SystemClock()
    ) {
        self.nextAPI = nextAPI
        self.database = database
        self.nsfwFilter = nsfwFilter
        self.tokenStore = tokenStore
        self.clock = clock
    }

    /// 保证指定条目类型存在可用目录快照；同一类型并发调用仅执行一轮拉取，拉取失败且已有快照时保留旧快照。
    public func refreshIfNeeded(type: SubjectType) async throws(CancellationError) -> Outcome<Void> {
        guard let concrete = type.concreteOrNil else {
            return .success(())
        }
        do {
            try await withTypeLock(concrete.rawValue) {
                let now = clock.nowMillis()
                let meta = try await database.tagCatalogMeta(type: concrete.rawValue)
                let hasSnapshot = (meta?.refreshedAtMillis ?? 0) > 0
                if hasSnapshot,
                   let refreshedAt = meta?.refreshedAtMillis,
                   !CacheTTL.isCacheStale(
                       cachedAtMillis: refreshedAt,
                       ttlMillis: CacheTTL.tagCatalogRefreshMillis,
                       nowMillis: now
                   ) {
                    return
                }
                if let retryAfter = meta?.retryAfterMillis, retryAfter > now {
                    return
                }
                do {
                    let entries = try await fetchCatalog(type: concrete)
                    try await database.replaceTagCatalog(
                        type: concrete.rawValue,
                        entries: entries,
                        refreshedAtMillis: clock.nowMillis()
                    )
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    let retryAfter = clock.nowMillis() + Self.failureBackoffMillis
                    try? await database.upsertTagCatalogMeta(
                        type: concrete.rawValue,
                        refreshedAtMillis: meta?.refreshedAtMillis ?? 0,
                        retryAfterMillis: retryAfter
                    )
                    if hasSnapshot {
                        return
                    }
                    throw error
                }
            }
            return .success(())
        } catch {
            return .failed(try classifyFailure(error))
        }
    }

    /// 按关键词本地查找该类型标签目录（按使用次数倒序、名称含关键词，开关关闭时剔除明确成人向词）。
    public func search(
        type: SubjectType,
        keyword: String,
        limit: Int = TagCatalogRepository.defaultSearchLimit
    ) async throws -> [TagCatalogEntry] {
        guard let concrete = type.concreteOrNil else { return [] }
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        let escaped = Self.escapeLike(trimmed)
        let rows = try await database.searchTagCatalog(
            type: concrete.rawValue,
            escapedKeyword: escaped,
            limit: limit
        )
        let session = try await tokenStore.session()
        let showNsfw = await nsfwFilter.showNsfw(for: session)
        if showNsfw {
            return rows
        }
        return rows.filter { !isExplicitAdultTag($0.name) }
    }

    /// SQL `LIKE ... ESCAPE '\'` 通配符转义（反斜杠必须最先转义）。
    public static func escapeLike(_ keyword: String) -> String {
        keyword
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "%", with: "\\%")
            .replacingOccurrences(of: "_", with: "\\_")
    }

    private func fetchCatalog(type: SubjectType) async throws -> [TagCatalogEntry] {
        let rawTags = try await fetchAllPages(
            limit: Self.pageSize,
            maxRows: Self.catalogSize,
            maxConcurrentPages: Self.refreshParallelism
        ) { offset, limit in
            try await self.nextAPI.channelTags(type: type.rawValue, limit: limit, offset: offset).toSlice()
        }
        var seen = Set<String>()
        var entries: [TagCatalogEntry] = []
        entries.reserveCapacity(rawTags.count)
        for tag in rawTags where seen.insert(tag.name).inserted {
            entries.append(TagCatalogEntry(name: tag.name, count: tag.count, rank: entries.count + 1))
        }
        return entries
    }

    private func withTypeLock(_ rawType: Int, _ operation: () async throws -> Void) async throws {
        if lockedTypes.contains(rawType) {
            await withCheckedContinuation { continuation in
                waitersByType[rawType, default: []].append(continuation)
            }
        }
        lockedTypes.insert(rawType)
        defer {
            if var waiters = waitersByType[rawType], !waiters.isEmpty {
                let next = waiters.removeFirst()
                if waiters.isEmpty {
                    waitersByType.removeValue(forKey: rawType)
                } else {
                    waitersByType[rawType] = waiters
                }
                next.resume()
            } else {
                lockedTypes.remove(rawType)
            }
        }
        try Task.checkCancellation()
        try await operation()
    }
}
