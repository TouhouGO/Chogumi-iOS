import ChogumiModel
import ChogumiNetwork
import Foundation

/// 搜索、分类浏览、角色/人物检索与账号隔离的搜索历史仓库。
public final class SearchRepository: Sendable {
    public static let recentSearchLimit = 10
    public static let browsePageSize = 24
    public static let datedSearchPageSize = 20
    public static let p1SearchPageSize = 100
    public static let shelfSize = 20
    public static let searchMaxOffset = 1000
    public static let minVisiblePerLoad = 12
    public static let maxPagesPerLoad = 6

    private let subjectAPI: SubjectAPI
    private let nextAPI: NextAPI
    private let database: CacheDatabase
    private let nsfwFilter: any NsfwControlling
    private let tokenStore: TokenStore
    private let clock: any AppClock
    private let historyLock = HistoryLock()

    private actor HistoryLock {
        private var locked = false
        private var waiters: [CheckedContinuation<Void, Never>] = []

        func withLock<T: Sendable>(_ operation: @Sendable () async throws -> T) async rethrows -> T {
            if locked {
                await withCheckedContinuation { cont in
                    waiters.append(cont)
                }
            }
            locked = true
            defer {
                if let next = waiters.first {
                    waiters.removeFirst()
                    next.resume()
                } else {
                    locked = false
                }
            }
            return try await operation()
        }
    }

    private actor FirstPageKeyResolver {
        private let tokenStore: TokenStore
        private let nsfwFilter: any NsfwControlling
        private var cached: (session: AccountSession, showNsfw: Bool, key: String)?

        init(tokenStore: TokenStore, nsfwFilter: any NsfwControlling) {
            self.tokenStore = tokenStore
            self.nsfwFilter = nsfwFilter
        }

        func resolve(criteria: SearchCriteria, limit: Int) async throws -> (session: AccountSession, showNsfw: Bool, key: String) {
            if let cached {
                return cached
            }
            let session = try await tokenStore.session()
            let showNsfw = await nsfwFilter.showNsfw(for: session)
            let key = SearchRepository.firstPageKey(
                criteria: criteria,
                session: session,
                showNsfw: showNsfw,
                limit: limit
            )
            let resolved = (session, showNsfw, key)
            cached = resolved
            return resolved
        }
    }

    public init(
        subjectAPI: SubjectAPI,
        nextAPI: NextAPI,
        database: CacheDatabase,
        nsfwFilter: any NsfwControlling,
        tokenStore: TokenStore,
        clock: any AppClock = SystemClock()
    ) {
        self.subjectAPI = subjectAPI
        self.nextAPI = nextAPI
        self.database = database
        self.nsfwFilter = nsfwFilter
        self.tokenStore = tokenStore
        self.clock = clock
    }

    // MARK: - 作品搜索与浏览

    /// 搜索页唯一取页入口：条件在仓库侧再次校验，非法直接返回 `.failed(.unknown)` 且零请求、零落库。
    public func search(
        criteria: SearchCriteria,
        offset: Int = 0,
        session: AccountSession? = nil,
        reuseFirstPage: Bool = false
    ) async throws(CancellationError) -> Outcome<PagedResult<SubjectBo>> {
        guard case .valid(let normalized) = normalizeSearchCriteria(criteria) else {
            return .failed(.unknown)
        }
        guard normalized.isActive else {
            return .success(PagedResult(items: [], total: 0, nextOffset: nil))
        }
        return try await outcomeOf {
            let effectiveSession = try await self.resolveSession(session)
            if offset == 0 {
                return try await self.searchFirstPage(
                    normalized: normalized,
                    session: effectiveSession,
                    reuse: reuseFirstPage
                )
            }
            return try await self.load(
                normalized: normalized,
                offset: offset,
                session: effectiveSession,
                searchLimit: Self.p1SearchPageSize
            )
        }
    }

    /// 探索页货架首屏 SWR 流：命中新鲜缓存不打网络；任一引用条目不在 `subjects` 表则按未命中处理。
    public func firstPage(criteria: SearchCriteria, refresh: Bool) -> AsyncStream<Load<[SubjectBo]>> {
        guard case .valid(let normalized) = normalizeSearchCriteria(criteria) else {
            return AsyncStream { continuation in
                continuation.yield(.failed(.unknown))
                continuation.finish()
            }
        }
        guard normalized.isActive else {
            return AsyncStream { continuation in
                continuation.yield(.ready([], fromCache: false))
                continuation.finish()
            }
        }

        let resolver = FirstPageKeyResolver(tokenStore: tokenStore, nsfwFilter: nsfwFilter)
        let baseStream = cachedNetworkStream(
            refresh: refresh,
            ttlMillis: CacheTTL.searchFirstPageMillis,
            clock: clock,
            readCache: { () async throws -> (page: PagedResult<SubjectBo>, updatedAtMillis: Int64)? in
                let ctx = try await resolver.resolve(criteria: normalized, limit: Self.shelfSize)
                return try await self.cachedFirstPage(key: ctx.key, showNsfw: ctx.showNsfw)
            },
            mapCache: { $0.page },
            cachedAtMillis: { $0.updatedAtMillis },
            fetchNetwork: {
                let ctx = try await resolver.resolve(criteria: normalized, limit: Self.shelfSize)
                return try await self.load(
                    normalized: normalized,
                    offset: 0,
                    session: ctx.session,
                    searchLimit: Self.shelfSize
                )
            },
            writeCache: { page in
                let ctx = try await resolver.resolve(criteria: normalized, limit: Self.shelfSize)
                try await self.storeFirstPage(key: ctx.key, page: page)
            }
        )

        return AsyncStream { continuation in
            let task = Task {
                for await load in baseStream {
                    if Task.isCancelled { break }
                    continuation.yield(load.map(\.items))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    // MARK: - 角色与人物纯关键词搜索

    public func searchCharacters(
        keyword: String,
        offset: Int = 0,
        session: AccountSession? = nil
    ) async throws(CancellationError) -> Outcome<PagedResult<RelatedCharacterBo>> {
        try await searchMono(keyword: keyword, offset: offset, idOf: \.id) { trimmed, pageOffset in
            try await self.searchCharactersPage(keyword: trimmed, offset: pageOffset, session: session)
        }
    }

    public func searchPersons(
        keyword: String,
        offset: Int = 0,
        session: AccountSession? = nil
    ) async throws(CancellationError) -> Outcome<PagedResult<RelatedPersonBo>> {
        try await searchMono(keyword: keyword, offset: offset, idOf: \.id) { trimmed, pageOffset in
            try await self.searchPersonsPage(keyword: trimmed, offset: pageOffset, session: session)
        }
    }

    // MARK: - 搜索历史（账号代数隔离）

    public func maintainRecentSearches(session: AccountSession) async throws(CancellationError) -> Outcome<UnitResult> {
        let owner = Self.historyOwner(for: session)
        return try await storageOutcomeOf {
            try await self.historyLock.withLock {
                try await self.tokenStore.requireCurrent(session)
                try await self.database.prepareRecentSearches(owner: owner)
                return UnitResult()
            }
        }
    }

    public func recentSearches() async throws(CancellationError) -> Outcome<[String]> {
        try await storageOutcomeOf {
            let session = try await self.tokenStore.session()
            let owner = Self.historyOwner(for: session)
            let items = try await self.database.recentSearches(owner: owner, limit: Self.recentSearchLimit)
            guard try await self.tokenStore.isCurrent(session) else {
                return []
            }
            return items
        }
    }

    @discardableResult
    public func recordSearch(_ query: String) async throws(CancellationError) -> Outcome<Void> {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .success(())
        }
        return try await storageOutcomeOf {
            let session = try await self.tokenStore.session()
            let owner = Self.historyOwner(for: session)
            let now = self.clock.nowMillis()
            try await self.historyLock.withLock {
                try await self.tokenStore.requireCurrent(session)
                try await self.database.recordRecentSearch(
                    query: trimmed,
                    owner: owner,
                    searchedAtMillis: now,
                    keep: Self.recentSearchLimit
                )
            }
        }
    }

    @discardableResult
    public func clearRecentSearches() async throws(CancellationError) -> Outcome<Void> {
        try await storageOutcomeOf {
            let session = try await self.tokenStore.session()
            let owner = Self.historyOwner(for: session)
            try await self.historyLock.withLock {
                try await self.tokenStore.requireCurrent(session)
                try await self.database.clearRecentSearches(owner: owner)
            }
        }
    }

    private static func historyOwner(for session: AccountSession) -> String {
        "\(session.generation):\(session.viewerId)"
    }

    // MARK: - 内部取页与稀疏补页

    private func searchFirstPage(
        normalized: SearchCriteria,
        session: AccountSession,
        reuse: Bool
    ) async throws -> PagedResult<SubjectBo> {
        let showNsfw = await nsfwFilter.showNsfw(for: session)
        let key = Self.firstPageKey(
            criteria: normalized,
            session: session,
            showNsfw: showNsfw,
            limit: Self.p1SearchPageSize
        )
        if reuse,
           let cached = try await cachedFirstPage(key: key, showNsfw: showNsfw),
           !CacheTTL.isCacheStale(
               cachedAtMillis: cached.updatedAtMillis,
               ttlMillis: CacheTTL.searchFirstPageMillis,
               nowMillis: clock.nowMillis()
           ) {
            return cached.page
        }
        let fresh = try await load(
            normalized: normalized,
            offset: 0,
            session: session,
            searchLimit: Self.p1SearchPageSize
        )
        try await storeFirstPage(key: key, page: fresh)
        return fresh
    }

    private func cachedFirstPage(
        key: String,
        showNsfw: Bool
    ) async throws -> (page: PagedResult<SubjectBo>, updatedAtMillis: Int64)? {
        guard let stored = try await database.readSearchFirstPage(forKey: key),
              !stored.subjectIds.isEmpty else {
            return nil
        }
        let rows = try await database.subjects(ids: stored.subjectIds)
        let byId = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) })
        var ordered: [SubjectRecord] = []
        ordered.reserveCapacity(stored.subjectIds.count)
        for subjectId in stored.subjectIds {
            guard let row = byId[subjectId] else {
                return nil
            }
            ordered.append(row)
        }
        let visible = ordered
            .filter { isSubjectVisible(nsfw: $0.nsfw, showNsfw: showNsfw) }
            .map { $0.toBo() }
        return (
            PagedResult(items: visible, total: stored.total, nextOffset: stored.nextOffset),
            stored.updatedAtMillis
        )
    }

    private func storeFirstPage(key: String, page: PagedResult<SubjectBo>) async throws {
        try await database.upsertSearchFirstPage(
            StoredSearchFirstPage(
                cacheKey: key,
                subjectIds: page.items.map(\.id),
                total: page.total,
                nextOffset: page.nextOffset,
                updatedAtMillis: clock.nowMillis()
            )
        )
    }

    public static func firstPageKey(
        criteria: SearchCriteria,
        session: AccountSession,
        showNsfw: Bool,
        limit: Int
    ) -> String {
        let payload: [Any] = [
            criteria.presetKey(),
            criteria.query,
            criteria.effectiveSort.presetKeyName,
            showNsfw,
            session.userId ?? 0,
            limit,
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.withoutEscapingSlashes]),
              let key = String(data: data, encoding: .utf8) else {
            return criteria.presetKey()
        }
        return key
    }

    private func load(
        normalized: SearchCriteria,
        offset: Int,
        session: AccountSession,
        searchLimit: Int
    ) async throws -> PagedResult<SubjectBo> {
        let source = normalized.searchSource
        let maxOffset: Int? = source == .browse ? nil : Self.searchMaxOffset
        return try await loadSparse(offset: offset, maxOffset: maxOffset, idOf: \.id) { pageOffset in
            try await self.fetchPage(
                source: source,
                criteria: normalized,
                offset: pageOffset,
                session: session,
                searchLimit: searchLimit
            )
        }
    }

    private func searchMono<Item: Sendable>(
        keyword: String,
        offset: Int,
        idOf: @escaping @Sendable (Item) -> Int,
        fetchPage: @escaping @Sendable (String, Int) async throws -> PagedResult<Item>
    ) async throws(CancellationError) -> Outcome<PagedResult<Item>> {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .success(PagedResult(items: [], total: 0, nextOffset: nil))
        }
        return try await outcomeOf {
            try await self.loadSparse(offset: offset, maxOffset: Self.searchMaxOffset, idOf: idOf) { pageOffset in
                try await fetchPage(trimmed, pageOffset)
            }
        }
    }

    /// 起始页先行；若过滤后可见条目不足 `minVisiblePerLoad` 且仍有后续页，并发补取最多 `maxPagesPerLoad - 1` 页合并去重。
    private func loadSparse<Item: Sendable>(
        offset: Int,
        maxOffset: Int?,
        idOf: (Item) -> Int,
        fetchPage: @escaping @Sendable (Int) async throws -> PagedResult<Item>
    ) async throws -> PagedResult<Item> {
        let first = try await fetchPage(offset)
        guard first.items.count < Self.minVisiblePerLoad, let firstCursor = first.nextOffset else {
            return first
        }

        let span = firstCursor - offset
        var offsets: [Int] = []
        var next: Int? = firstCursor
        while offsets.count < Self.maxPagesPerLoad - 1, let current = next {
            offsets.append(current)
            let candidate = PagedCursor.nextOffset(
                offset: current,
                requestedLimit: span,
                total: first.total,
                isEmpty: false
            )
            if let candidate, maxOffset == nil || candidate < maxOffset! {
                next = candidate
            } else {
                next = nil
            }
        }

        let indexedRest = try await withThrowingTaskGroup(of: (Int, PagedResult<Item>).self) { group in
            for (index, pageOffset) in offsets.enumerated() {
                group.addTask {
                    (index, try await fetchPage(pageOffset))
                }
            }
            var ordered = Array<PagedResult<Item>?>(repeating: nil, count: offsets.count)
            for try await (index, page) in group {
                ordered[index] = page
            }
            return ordered.compactMap { $0 }
        }

        return mergeInPageOrder([first] + indexedRest, idOf: idOf)
    }

    private func mergeInPageOrder<Item>(_ pages: [PagedResult<Item>], idOf: (Item) -> Int) -> PagedResult<Item> {
        var seen = Set<Int>()
        var merged: [Item] = []
        for page in pages {
            for item in page.items where seen.insert(idOf(item)).inserted {
                merged.append(item)
            }
        }
        let last = pages.last!
        return PagedResult(items: merged, total: last.total, nextOffset: last.nextOffset)
    }

    private func fetchPage(
        source: SearchSource,
        criteria: SearchCriteria,
        offset: Int,
        session: AccountSession,
        searchLimit: Int
    ) async throws -> PagedResult<SubjectBo> {
        switch source {
        case .browse:
            try await browse(criteria: criteria, offset: offset, session: session)
        case .search:
            try await searchPage(criteria: criteria, offset: offset, session: session, limit: searchLimit)
        case .datedSearch:
            try await datedSearchPage(criteria: criteria, offset: offset, session: session)
        }
    }

    private func browse(
        criteria: SearchCriteria,
        offset: Int,
        session: AccountSession
    ) async throws -> PagedResult<SubjectBo> {
        let query = criteria.toBrowseQuery()
        let pageNo = offset / Self.browsePageSize + 1
        let page = try await tokenStore.withSessionToken(knownSession: session) { _, token in
            try await self.nextAPI.browseSubjects(
                type: query.type,
                sort: query.sort,
                tags: query.tags,
                year: query.year,
                month: query.month,
                page: pageNo,
                tagsCat: query.tagsCat,
                accessToken: token
            )
        }
        let now = clock.nowMillis()
        let records = try await database.mergeSubjects(page.data.map { $0.toSnapshot(updatedAtMillis: now) })
        let totalItems = page.total * Self.browsePageSize
        let nextOffset = PagedCursor.nextOffset(
            offset: offset,
            requestedLimit: Self.browsePageSize,
            total: totalItems,
            isEmpty: page.data.isEmpty
        )
        let showNsfw = await nsfwFilter.showNsfw(for: session)
        let visible = records
            .filter { isSubjectVisible(nsfw: $0.nsfw, showNsfw: showNsfw) }
            .map { $0.toBo() }
        return PagedResult(items: visible, total: totalItems, nextOffset: nextOffset)
    }

    private func searchPage(
        criteria: SearchCriteria,
        offset: Int,
        session: AccountSession,
        limit: Int
    ) async throws -> PagedResult<SubjectBo> {
        let showNsfw = await nsfwFilter.showNsfw(for: session)
        let page = try await tokenStore.withSessionToken(knownSession: session) { _, token in
            try await self.nextAPI.searchSubjects(
                criteria.toP1SearchRequestDTO(nsfwEnabled: showNsfw),
                limit: limit,
                offset: offset,
                accessToken: token
            )
        }
        let now = clock.nowMillis()
        let records = try await database.mergeSubjects(page.data.map { $0.toSnapshot(updatedAtMillis: now) })
        let cursor = PagedCursor.nextOffset(
            offset: offset,
            requestedLimit: limit,
            total: page.total,
            isEmpty: page.data.isEmpty
        )
        return searchResult(
            items: records,
            total: page.total,
            cursor: cursor,
            showNsfw: showNsfw,
            isNsfw: \.nsfw,
            map: { $0.toBo() }
        )
    }

    private func datedSearchPage(
        criteria: SearchCriteria,
        offset: Int,
        session: AccountSession
    ) async throws -> PagedResult<SubjectBo> {
        let showNsfw = await nsfwFilter.showNsfw(for: session)
        let page = try await tokenStore.withSessionToken(knownSession: session) { _, token in
            try await self.subjectAPI.searchSubjects(
                criteria.toSearchRequestDTO(nsfwEnabled: showNsfw),
                limit: Self.datedSearchPageSize,
                offset: offset,
                accessToken: token
            )
        }
        let now = clock.nowMillis()
        let records = try await database.mergeSubjects(page.data.map { $0.toSnapshot(updatedAtMillis: now, detail: false) })
        let cursor = PagedCursor.nextOffset(
            offset: offset,
            requestedLimit: Self.datedSearchPageSize,
            total: page.total,
            isEmpty: page.data.isEmpty,
            responseLimit: page.limit
        )
        return searchResult(
            items: records,
            total: page.total,
            cursor: cursor,
            showNsfw: showNsfw,
            isNsfw: \.nsfw,
            map: { $0.toBo() }
        )
    }

    private func searchCharactersPage(
        keyword: String,
        offset: Int,
        session: AccountSession?
    ) async throws -> PagedResult<RelatedCharacterBo> {
        let effectiveSession = try await resolveSession(session)
        let showNsfw = await nsfwFilter.showNsfw(for: effectiveSession)
        let page = try await tokenStore.withSessionToken(knownSession: effectiveSession) { _, token in
            try await self.nextAPI.searchCharacters(
                P1SearchCharacterRequestDTO(
                    keyword: keyword,
                    filter: showNsfw ? nil : P1CharacterSearchFilterDTO(nsfw: false)
                ),
                limit: Self.p1SearchPageSize,
                offset: offset,
                accessToken: token
            )
        }
        let cursor = PagedCursor.nextOffset(
            offset: offset,
            requestedLimit: Self.p1SearchPageSize,
            total: page.total,
            isEmpty: page.data.isEmpty
        )
        return searchResult(
            items: page.data,
            total: page.total,
            cursor: cursor,
            showNsfw: showNsfw,
            isNsfw: \.nsfw,
            map: { $0.toBo() }
        )
    }

    private func searchPersonsPage(
        keyword: String,
        offset: Int,
        session: AccountSession?
    ) async throws -> PagedResult<RelatedPersonBo> {
        let effectiveSession = try await resolveSession(session)
        let showNsfw = await nsfwFilter.showNsfw(for: effectiveSession)
        let page = try await tokenStore.withSessionToken(knownSession: effectiveSession) { _, token in
            try await self.nextAPI.searchPersons(
                P1SearchPersonRequestDTO(keyword: keyword),
                limit: Self.p1SearchPageSize,
                offset: offset,
                accessToken: token
            )
        }
        let cursor = PagedCursor.nextOffset(
            offset: offset,
            requestedLimit: Self.p1SearchPageSize,
            total: page.total,
            isEmpty: page.data.isEmpty
        )
        return searchResult(
            items: page.data,
            total: page.total,
            cursor: cursor,
            showNsfw: showNsfw,
            isNsfw: \.nsfw,
            map: { $0.toBo() }
        )
    }

    private func searchResult<Raw, Mapped: Sendable>(
        items: [Raw],
        total: Int,
        cursor: Int?,
        showNsfw: Bool,
        isNsfw: (Raw) -> Bool,
        map: (Raw) -> Mapped
    ) -> PagedResult<Mapped> {
        let visible = items
            .filter { isSubjectVisible(nsfw: isNsfw($0), showNsfw: showNsfw) }
            .map(map)
        let clampedCursor = cursor.flatMap { $0 < Self.searchMaxOffset ? $0 : nil }
        return PagedResult(items: visible, total: total, nextOffset: clampedCursor)
    }

    private func resolveSession(_ session: AccountSession?) async throws -> AccountSession {
        if let session {
            return session
        }
        return try await tokenStore.session()
    }
}

public struct UnitResult: Sendable, Equatable {
    public init() {}
}
