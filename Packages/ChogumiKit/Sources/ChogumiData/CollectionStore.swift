import ChogumiModel
import ChogumiNetwork
import Foundation
import Synchronization

/// 本人收藏记录仓库：列表分区拉取与快照替换、单条收藏查询、收藏改写与网页取消收藏、p1 摘要安全合并。
///
/// 核心约束：
/// - 非书籍条目在 `PATCH / POST` 收藏时严禁携带 `ep_status` / `vol_status`；
/// - 剥离后无任何有效字段的空 PATCH 不发送（防止误刷服务端 `updated_at`）；
/// - `PATCH` 404 仅在显式指定 `modify.type` 时回退 `POST` 创建，否则透传 404；
/// - 服务端快照落库经 `LocalProgressHolds` 跳过正写或读取发起后写过的条目；
/// - 网页取消收藏先经 `WebSessionRepository.perform`，再回读 `getCollection` 确认 404 后才删本地缓存。
public final class CollectionStore: Sendable {
    public static let pageSize = 50
    private static let fetchMemoCapacity = 64

    private struct CollectionsKey: Hashable, Sendable {
        let accountId: Int
        let subjectType: SubjectType
        let type: CollectionType?
    }

    private let collectionAPI: CollectionAPI
    private let subjectAPI: SubjectAPI
    private let database: CacheDatabase
    private let tokenStore: TokenStore
    private let clock: any AppClock
    private let holds: LocalProgressHolds
    private let webSessions: WebSessionRepository
    private let fetchedAtMemo = Mutex<LRUCache<CollectionsKey, Int64>>(LRUCache(maxCount: fetchMemoCapacity))
    private let fullSyncAtByAccount = Mutex<[Int: Int64]>([:])
    private let fullSyncFetches = SharedFetch<AccountSession, Outcome<Void>>()
    private let changeSubscribers = Mutex<[UUID: AsyncStream<Void>.Continuation]>([:])

    public init(
        collectionAPI: CollectionAPI,
        subjectAPI: SubjectAPI,
        database: CacheDatabase,
        tokenStore: TokenStore,
        clock: any AppClock = SystemClock(),
        holds: LocalProgressHolds = LocalProgressHolds(),
        webSessions: WebSessionRepository
    ) {
        self.collectionAPI = collectionAPI
        self.subjectAPI = subjectAPI
        self.database = database
        self.tokenStore = tokenStore
        self.clock = clock
        self.holds = holds
        self.webSessions = webSessions
    }

    /// 读取当前账号指定分区收藏：缓存优先 + 过新鲜期后台全量分页替换。
    public func getUserCollections(
        subjectType: SubjectType,
        type: CollectionType? = nil,
        refresh: Bool = false
    ) -> AsyncStream<Load<[UserCollectionBo]>> {
        AsyncStream { continuation in
            let task = Task {
                let session: AccountSession
                do {
                    session = try await self.tokenStore.requireSession()
                } catch {
                    if let failure = try? classifyFailure(error) {
                        continuation.yield(.failed(failure))
                    }
                    continuation.finish()
                    return
                }
                guard let accountId = session.userId, let username = session.username else {
                    continuation.yield(.failed(.notLoggedIn))
                    continuation.finish()
                    return
                }
                let partitionKey = CollectionsKey(accountId: accountId, subjectType: subjectType, type: type)
                let domainKey = CollectionsKey(accountId: accountId, subjectType: subjectType, type: nil)
                let (partitionFetchedAt, domainFetchedAt) = self.fetchedAtMemo.withLock { memo in
                    (
                        memo.value(forKey: partitionKey),
                        type != nil ? memo.value(forKey: domainKey) : nil
                    )
                }
                let fullSyncedAt: Int64? = SubjectType.contentDomains.contains(subjectType)
                    ? self.fullSyncAtByAccount.withLock { $0[accountId] }
                    : nil
                let cachedAt = [partitionFetchedAt, domainFetchedAt, fullSyncedAt]
                    .compactMap { $0 }
                    .max() ?? 0

                let inner = cachedNetworkStream(
                    refresh: refresh,
                    ttlMillis: CacheTTL.userCollectionsMillis,
                    clock: self.clock,
                    readCache: {
                        let rows = try await self.database.userCollections(
                            accountId: accountId,
                            subjectType: subjectType.rawValue,
                            type: type?.rawValue
                        )
                        if !rows.isEmpty {
                            return rows
                        }
                        let hasMemo = self.fetchedAtMemo.withLock { memo in
                            memo.peekValue(forKey: partitionKey) != nil
                                || memo.peekValue(forKey: domainKey) != nil
                        }
                        let hasAccountFullSync = SubjectType.contentDomains.contains(subjectType)
                            && self.fullSyncAtByAccount.withLock { $0[accountId] != nil }
                        if hasMemo {
                            return []
                        }
                        if hasAccountFullSync, await self.hasCompletedFullSync() {
                            return []
                        }
                        return nil
                    },
                    mapCache: { rows in
                        try await self.hydrate(rows)
                    },
                    cachedAtMillis: { _ in
                        cachedAt
                    },
                    fetchNetwork: {
                        let start = await self.holds.beginRead()
                        let token = try await self.tokenStore.token(for: session)
                        let all = try await fetchAllPages(limit: Self.pageSize) { offset, limit in
                            try await self.tokenStore.requireCurrent(session)
                            return try await self.collectionAPI.getUserCollections(
                                username: username,
                                subjectType: subjectType.rawValue,
                                type: type?.rawValue,
                                limit: limit,
                                offset: offset,
                                accessToken: token
                            ).toSlice()
                        }
                        try await self.applySnapshot(
                            session: session,
                            subjectType: subjectType,
                            type: type,
                            dtos: all,
                            start: start
                        )
                        let updatedRows = try await self.database.userCollections(
                            accountId: accountId,
                            subjectType: subjectType.rawValue,
                            type: type?.rawValue
                        )
                        return try await self.hydrate(updatedRows)
                    },
                    writeCache: { _ in
                        let now = self.clock.nowMillis()
                        self.fetchedAtMemo.withLock { $0.setValue(now, forKey: partitionKey) }
                    }
                )

                for await load in inner {
                    continuation.yield(load)
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    /// 当前登录账号是否已在本次运行中完成全部五类内容的完整收藏同步。
    public func hasCompletedFullSync() async -> Bool {
        guard let session = try? await tokenStore.session(),
              session.isAuthenticated,
              let accountId = session.userId else {
            return false
        }
        return fullSyncAtByAccount.withLock { $0[accountId] != nil }
    }

    /// 当前登录账号的指定收藏域或状态分区是否已在本次运行中完成过完整分页同步。
    public func hasSyncedUserCollections(
        subjectType: SubjectType,
        type: CollectionType? = nil
    ) async -> Bool {
        guard let session = try? await tokenStore.session(),
              session.isAuthenticated,
              let accountId = session.userId else {
            return false
        }
        let partitionKey = CollectionsKey(accountId: accountId, subjectType: subjectType, type: type)
        let domainKey = CollectionsKey(accountId: accountId, subjectType: subjectType, type: nil)
        let hasMemo = fetchedAtMemo.withLock { memo in
            memo.peekValue(forKey: partitionKey) != nil
                || memo.peekValue(forKey: domainKey) != nil
        }
        if hasMemo {
            return true
        }
        guard SubjectType.contentDomains.contains(subjectType) else {
            return false
        }
        return await hasCompletedFullSync()
    }

    /// 同步当前登录账号全部五类内容域（`SubjectType.contentDomains`）的全状态收藏至本地库，
    /// 供「我的生涯」在确认快照完整前绝不发布残缺统计；同会话并发调用经 `SharedFetch` 单飞合并，
    /// 非强制模式下遵循 `CacheTTL.userCollectionsMillis`（30 分钟）新鲜期。
    public func syncAllUserCollections(force: Bool = false) async throws(CancellationError) -> Outcome<Void> {
        let session: AccountSession
        do {
            session = try await tokenStore.requireSession()
        } catch let cancel as CancellationError {
            throw cancel
        } catch {
            return .failed(try classifyFailure(error))
        }
        guard let accountId = session.userId, let username = session.username else {
            return .failed(.notLoggedIn)
        }

        if !force {
            let now = clock.nowMillis()
            let fresh = fullSyncAtByAccount.withLock { map -> Bool in
                guard let syncedAt = map[accountId] else { return false }
                return (now - syncedAt) < CacheTTL.userCollectionsMillis
            }
            if fresh {
                return .success(())
            }
        }

        do {
            return try await fullSyncFetches.fetch(for: session) {
                if !force {
                    let now = self.clock.nowMillis()
                    let fresh = self.fullSyncAtByAccount.withLock { map -> Bool in
                        guard let syncedAt = map[accountId] else { return false }
                        return (now - syncedAt) < CacheTTL.userCollectionsMillis
                    }
                    if fresh {
                        return .success(())
                    }
                }
                return try await outcomeOf {
                    let token = try await self.tokenStore.token(for: session)
                    for domain in SubjectType.contentDomains {
                        try await self.tokenStore.requireCurrent(session)
                        let start = await self.holds.beginRead()
                        let all = try await fetchAllPages(limit: Self.pageSize) { offset, limit in
                            try await self.tokenStore.requireCurrent(session)
                            return try await self.collectionAPI.getUserCollections(
                                username: username,
                                subjectType: domain.rawValue,
                                type: nil,
                                limit: limit,
                                offset: offset,
                                accessToken: token
                            ).toSlice()
                        }
                        try await self.applySnapshot(
                            session: session,
                            subjectType: domain,
                            type: nil,
                            dtos: all,
                            start: start
                        )
                        let now = self.clock.nowMillis()
                        let key = CollectionsKey(accountId: accountId, subjectType: domain, type: nil)
                        self.fetchedAtMemo.withLock { $0.setValue(now, forKey: key) }
                    }
                    try await self.tokenStore.requireCurrent(session)
                    let completedAt = self.clock.nowMillis()
                    self.fullSyncAtByAccount.withLock { $0[accountId] = completedAt }
                }
            }
        } catch let cancel as CancellationError {
            throw cancel
        } catch {
            return .failed(try classifyFailure(error))
        }
    }

    /// 分页读取任意用户的公开收藏（用于他人主页收藏网格，绝不写入本地 `user_collections` 表，仅顺带合并条目公共摘要）。
    public func getUserCollectionsPage(
        username: String,
        subjectType: SubjectType,
        type: CollectionType? = nil,
        offset: Int = 0,
        limit: Int = CollectionStore.pageSize
    ) async throws(CancellationError) -> Outcome<PagedResult<UserCollectionBo>> {
        try await outcomeOf {
            try await self.tokenStore.withSessionToken { _, token in
                let page = try await self.collectionAPI.getUserCollections(
                    username: username,
                    subjectType: subjectType.rawValue,
                    type: type?.rawValue,
                    limit: limit,
                    offset: offset,
                    accessToken: token
                )
                let now = self.clock.nowMillis()
                let rows = uniquePublicCollectionRows(page.data)
                let snapshots = rows.compactMap { $0.subject?.toSnapshot(updatedAtMillis: now) }
                let mergedRecords = (try? await self.database.mergeSubjects(snapshots)) ?? []
                let items = projectPublicCollections(rows, mergedRecords: mergedRecords)
                return PagedResult(
                    items: items,
                    total: page.total,
                    nextOffset: PagedCursor.nextOffset(
                        offset: offset,
                        requestedLimit: limit,
                        total: page.total,
                        isEmpty: page.data.isEmpty,
                        responseLimit: page.limit
                    )
                )
            }
        }
    }

    /// 原子应用一次完整分页快照，保留 `LocalProgressHolds` 保护中的本分区行。
    public func applySnapshot(
        session: AccountSession,
        subjectType: SubjectType,
        type: CollectionType?,
        dtos: [V0UserCollectionDTO],
        start: ReadStart
    ) async throws {
        guard let accountId = session.userId else { throw Failure.notLoggedIn }
        try await tokenStore.commitForSession(session) {
            try await self.holds.applyRead(start) { protected in
                let now = self.clock.nowMillis()
                let snapshots = dtos.compactMap { $0.subject?.toSnapshot(updatedAtMillis: now) }
                let incomingRows = dtos
                    .filter { !protected.contains($0.subjectId) }
                    .map { UserCollectionRecord.fromDomain($0.toDomain(), accountId: accountId, detailsLoaded: true) }
                let protectedRows = try await self.database
                    .userCollections(accountId: accountId, subjectIds: Array(protected))
                    .filter { $0.subjectType == subjectType.rawValue && (type == nil || $0.type == type?.rawValue) }
                try await self.database.replaceUserCollectionPartition(
                    accountId: accountId,
                    subjectType: subjectType.rawValue,
                    type: type?.rawValue,
                    records: incomingRows + protectedRows,
                    subjectSnapshots: snapshots,
                    syncedAtMillis: now
                )
            }
        }
        notifyLocalChange()
    }

    /// 读取本地缓存的当前账号分区收藏列表（不发网络请求，供本地写入广播后无循环刷新 UI）。
    public func cachedUserCollections(
        subjectType: SubjectType,
        type: CollectionType? = nil,
        expectedSession: AccountSession? = nil
    ) async throws -> [UserCollectionBo] {
        let session: AccountSession
        if let expectedSession {
            session = expectedSession
        } else {
            session = try await tokenStore.requireSession()
        }
        guard let accountId = session.userId else { throw Failure.notLoggedIn }
        let rows = try await database.userCollections(
            accountId: accountId,
            subjectType: subjectType.rawValue,
            type: type?.rawValue
        )
        return try await hydrate(rows)
    }

    /// 读取本地缓存的单条收藏（不发网络请求）。
    public func cachedCollection(
        subjectId: Int,
        expectedSession: AccountSession? = nil
    ) async throws -> UserCollectionBo? {
        let session: AccountSession
        if let expectedSession {
            session = expectedSession
        } else {
            session = try await tokenStore.requireSession()
        }
        guard let accountId = session.userId else { throw Failure.notLoggedIn }
        guard let record = try await database.userCollection(accountId: accountId, subjectId: subjectId) else {
            return nil
        }
        let subject = try await database.subject(id: subjectId)?.toBo()
        return record.toBo(subject: subject)
    }

    /// 读取本地缓存的全部收藏状态映射（`subjectId → CollectionType`）。
    public func cachedCollectionTypes(
        expectedSession: AccountSession? = nil
    ) async throws -> [Int: CollectionType] {
        let session: AccountSession
        if let expectedSession {
            session = expectedSession
        } else {
            session = try await tokenStore.session()
        }
        guard session.isAuthenticated, let accountId = session.userId else { return [:] }
        let rows = try await database.allUserCollections(accountId: accountId)
        var result: [Int: CollectionType] = [:]
        result.reserveCapacity(rows.count)
        for row in rows {
            if let type = CollectionType.from(row.type), type != .unknown {
                result[row.subjectId] = type
            }
        }
        return result
    }

    /// 订阅本地收藏表写入通知（供协调器与视图刷新本地快照）。
    public func observeLocalChanges() -> AsyncStream<Void> {
        AsyncStream { continuation in
            let id = UUID()
            self.changeSubscribers.withLock { $0[id] = continuation }
            continuation.onTermination = { _ in
                self.changeSubscribers.withLock { _ = $0.removeValue(forKey: id) }
            }
        }
    }

    /// 读取当前账号对单部作品的收藏：有完整缓存先回显，再拉取服务端；HTTP 404 表示确认未收藏（`.ready(nil)`）。
    public func getCollection(
        subjectId: Int,
        expectedSession: AccountSession? = nil
    ) -> AsyncStream<Load<UserCollectionBo?>> {
        AsyncStream { continuation in
            let task = Task {
                do {
                    let session: AccountSession
                    if let expectedSession {
                        try await self.tokenStore.requireCurrent(expectedSession)
                        session = expectedSession
                    } else {
                        session = try await self.tokenStore.requireSession()
                    }
                    guard session.isAuthenticated, let accountId = session.userId, let username = session.username else {
                        continuation.yield(.failed(.notLoggedIn))
                        continuation.finish()
                        return
                    }
                    if let cached = try await self.database.userCollection(accountId: accountId, subjectId: subjectId),
                       cached.detailsLoaded {
                        let subject = try await self.database.subject(id: subjectId)?.toBo()
                        try await self.tokenStore.requireCurrent(session)
                        continuation.yield(.ready(cached.toBo(subject: subject), fromCache: true))
                    } else {
                        continuation.yield(.pending)
                    }

                    let start = await self.holds.beginRead()
                    let fetched = try await outcomeOf {
                        let token = try await self.tokenStore.token(for: session)
                        return try await self.collectionAPI.getCollection(
                            username: username,
                            subjectId: subjectId,
                            accessToken: token
                        )
                    }

                    let value: UserCollectionBo? = try await self.tokenStore.commitForSession(session) {
                        if case .failed(let failure) = fetched {
                            if case .http(let status, _) = failure, status == 404 {
                                // 404 = 确认未收藏
                            } else {
                                throw failure
                            }
                        }
                        return try await self.holds.applyRead(start) { protected in
                            if protected.contains(subjectId) {
                                guard let latest = try await self.database.userCollection(accountId: accountId, subjectId: subjectId) else {
                                    return nil
                                }
                                let subject = try await self.database.subject(id: subjectId)?.toBo()
                                return latest.toBo(subject: subject)
                            }
                            switch fetched {
                            case .success(let dto):
                                return try await self.saveSingle(dto: dto, accountId: accountId)
                            case .failed:
                                return nil
                            }
                        }
                    }
                    continuation.yield(.ready(value, fromCache: false))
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

    /// 网页移除收藏：通过网页会话打开 `/subject/{id}/remove?gh=`，回读开放接口确认 404 后才删本地记录。
    public func removeCollection(
        subjectId: Int,
        expectedSession: AccountSession
    ) async throws(CancellationError) -> Outcome<Void> {
        try await outcomeOf {
            guard let accountId = expectedSession.userId, let username = expectedSession.username else {
                throw Failure.notLoggedIn
            }
            try await self.webSessions.perform(knownSession: expectedSession) { formhash in
                BgmWeb.subjectUncollectPath(id: subjectId, formhash: formhash)
            }
            let checked = try await outcomeOf {
                let token = try await self.tokenStore.token(for: expectedSession)
                _ = try await self.collectionAPI.getCollection(
                    username: username,
                    subjectId: subjectId,
                    accessToken: token
                )
            }
            try await self.tokenStore.requireCurrent(expectedSession)
            switch checked {
            case .success:
                throw Failure.rejected(.subjectUncollectUnavailable)
            case .failed(let failure):
                guard case .http(let status, _) = failure, status == 404 else {
                    throw failure
                }
            }
            try await self.tokenStore.commitForSession(expectedSession) {
                await self.holds.markWritten(subjectId: subjectId)
                try await self.database.deleteUserCollectionAndWatchStates(
                    accountId: accountId, subjectId: subjectId, at: self.clock.nowMillis()
                )
            }
            self.notifyLocalChange()
        }
    }

    /// 写请求可能已到达服务端。在同一条目写锁内回读，仅向原会话发布。
    func reconcileCollection(
        subjectId: Int,
        session: AccountSession,
        localPublish: LocalPublish = .immediate,
        onReconciled: @escaping @Sendable () -> Void = {}
    ) async throws {
        guard let accountId = session.userId, let username = session.username else { throw Failure.notLoggedIn }
        try await tokenStore.requireCurrent(session)
        let readBack = try await outcomeOf {
            let token = try await self.tokenStore.token(for: session)
            return try await self.collectionAPI.getCollection(
                username: username,
                subjectId: subjectId,
                accessToken: token
            )
        }
        try await self.tokenStore.requireCurrent(session)
        if case .success(let reconciledDTO) = readBack, reconciledDTO.subjectId == subjectId {
            try await localPublish.publish {
                try await self.tokenStore.commitForSession(session) {
                    await self.holds.markWritten(subjectId: subjectId)
                    _ = try await self.saveSingle(dto: reconciledDTO, accountId: accountId)
                    onReconciled()
                }
            }
        }
    }

    /// 创建或部分更新收藏。
    public func updateCollection(
        subjectId: Int,
        modify: CollectionModify,
        subjectType: SubjectType? = nil,
        expectedSession: AccountSession? = nil,
        localPublish: LocalPublish = .immediate,
        onReconciled: @escaping @Sendable () -> Void = {}
    ) async throws(CancellationError) -> Outcome<Void> {
        try await outcomeOf {
            if let type = modify.type, !CollectionType.choices.contains(type) {
                throw Failure.badResponse
            }
            if let rate = modify.rate, !(0...10).contains(rate) {
                throw Failure.badResponse
            }
            if (modify.epStatus ?? 0) < 0 || (modify.volStatus ?? 0) < 0 {
                throw Failure.badResponse
            }

            let session: AccountSession
            if let expectedSession {
                session = expectedSession
            } else {
                session = try await self.tokenStore.requireSession()
            }
            guard let accountId = session.userId, let username = session.username else {
                throw Failure.notLoggedIn
            }

            let cached = try await self.database.userCollection(accountId: accountId, subjectId: subjectId)
            let subjectRecord = try await self.database.subject(id: subjectId)
            var resolvedType = subjectType?.concreteOrNil
                ?? subjectRecord.flatMap { SubjectType.from($0.type)?.concreteOrNil }
                ?? cached.flatMap { SubjectType.from($0.subjectType)?.concreteOrNil }

            // 携带话/卷进度但本地尚无条目类型时，先向服务端解析条目类型，绝不默认按非书籍静默剥离。
            if resolvedType == nil, modify.epStatus != nil || modify.volStatus != nil {
                resolvedType = try await self.resolveSubjectTypeForProgress(
                    subjectId: subjectId,
                    session: session
                )
            }
            let countsInRecord = resolvedType.map(EpisodeTracking.tracksCounts) ?? false

            // 非书籍条目严禁在单条收藏 PATCH/POST 中携带 ep_status / vol_status（服务端实测返回 400）。
            let dto = V0CollectionModifyDTO(
                type: modify.type?.rawValue,
                rate: modify.rate,
                epStatus: countsInRecord ? modify.epStatus : nil,
                volStatus: countsInRecord ? modify.volStatus : nil,
                comment: modify.comment,
                isPrivate: modify.isPrivate,
                tags: modify.tags
            )
            // 剥离后无改动字段时不发空请求，防止误刷服务端更新时间。
            guard !dto.isEmpty else { return }

            let written = try await outcomeOf {
                let token = try await self.tokenStore.requireToken(for: session)
                do {
                    try await self.collectionAPI.patchCollection(subjectId: subjectId, body: dto, accessToken: token)
                } catch is CollectionNotCollectedError {
                    guard modify.type != nil else {
                        throw CollectionNotCollectedError()
                    }
                    try await self.collectionAPI.postCollection(subjectId: subjectId, body: dto, accessToken: token)
                }
            }

            if case .failed(let failure) = written {
                try await self.tokenStore.requireCurrent(session)
                if failure.mayHaveReachedServer {
                    try await self.reconcileCollection(
                        subjectId: subjectId, session: session, localPublish: localPublish, onReconciled: onReconciled
                    )
                }
                throw failure
            }

            try await self.tokenStore.requireCurrent(session)
            if let cached, cached.detailsLoaded {
                try await localPublish.publish {
                    try await self.tokenStore.commitForSession(session) {
                        await self.holds.markWritten(subjectId: subjectId)
                        let latest = try await self.database.userCollection(accountId: accountId, subjectId: subjectId) ?? cached
                        let next = UserCollectionRecord(
                            accountId: latest.accountId,
                            subjectId: latest.subjectId,
                            subjectType: latest.subjectType,
                            type: modify.type?.rawValue ?? latest.type,
                            rate: modify.rate ?? latest.rate,
                            tagsJson: modify.tags.map(UserCollectionRecord.encodeTags) ?? latest.tagsJson,
                            epStatus: (countsInRecord ? modify.epStatus : nil) ?? latest.epStatus,
                            volStatus: (countsInRecord ? modify.volStatus : nil) ?? latest.volStatus,
                            comment: modify.comment ?? latest.comment,
                            isPrivate: modify.isPrivate ?? latest.isPrivate,
                            updatedAtMillis: self.clock.nowMillis(),
                            detailsLoaded: true
                        )
                        try await self.database.saveCollectionWithActivity(next, at: next.updatedAtMillis)
                    }
                }
                self.notifyLocalChange()
            } else {
                let token = try await self.tokenStore.token(for: session)
                let refreshed = try await self.collectionAPI.getCollection(
                    username: username,
                    subjectId: subjectId,
                    accessToken: token
                )
                try await localPublish.publish {
                    try await self.tokenStore.commitForSession(session) {
                        await self.holds.markWritten(subjectId: subjectId)
                        _ = try await self.saveSingle(dto: refreshed, accountId: accountId)
                    }
                }
            }
        }
    }

    /// 合并 p1 列表项附带的摘要收藏：不覆盖本地已加载的完整收藏行（`detailsLoaded == true`）。
    public func mergeP1Interests(
        subjects: [P1SlimSubjectDTO],
        session: AccountSession
    ) async throws {
        guard session.isAuthenticated, let accountId = session.userId else { return }
        let withInterest = subjects.filter { $0.interest != nil }
        guard !withInterest.isEmpty else { return }

        try await tokenStore.commitForSession(session) {
            let existing = try await self.database.userCollections(
                accountId: accountId,
                subjectIds: withInterest.map(\.id)
            )
            let detailedIds = Set(existing.filter(\.detailsLoaded).map(\.subjectId))
            let rows = withInterest.compactMap { subject -> UserCollectionRecord? in
                guard let interest = subject.interest, !detailedIds.contains(subject.id) else {
                    return nil
                }
                return UserCollectionRecord(
                    accountId: accountId,
                    subjectId: subject.id,
                    subjectType: subject.type,
                    type: interest.type,
                    rate: interest.rate,
                    tagsJson: UserCollectionRecord.encodeTags(interest.tags),
                    epStatus: interest.epStatus,
                    volStatus: interest.volStatus,
                    comment: interest.comment,
                    isPrivate: interest.isPrivate,
                    updatedAtMillis: interest.updatedAt * 1000,
                    detailsLoaded: false
                )
            }
            if !rows.isEmpty {
                try await self.database.upsertUserCollections(rows)
            }
        }
        notifyLocalChange()
    }

    // MARK: - Private

    private func notifyLocalChange() {
        let continuations = changeSubscribers.withLock { Array($0.values) }
        for continuation in continuations {
            continuation.yield(())
        }
    }

    private func resolveSubjectTypeForProgress(
        subjectId: Int,
        session: AccountSession
    ) async throws -> SubjectType {
        let token = try await tokenStore.token(for: session)
        let subjectDTO = try await subjectAPI.getSubject(id: subjectId, accessToken: token)
        try await tokenStore.requireCurrent(session)
        _ = try await database.mergeSubjects([subjectDTO.toSnapshot(updatedAtMillis: clock.nowMillis())])
        return SubjectType.from(subjectDTO.type) ?? .unknown
    }

    private func saveSingle(dto: V0UserCollectionDTO, accountId: Int) async throws -> UserCollectionBo {
        if let slim = dto.subject {
            _ = try await database.mergeSubjects([slim.toSnapshot(updatedAtMillis: clock.nowMillis())])
        }
        let record = UserCollectionRecord.fromDomain(dto.toDomain(), accountId: accountId, detailsLoaded: true)
        try await database.saveCollectionWithActivity(record, at: clock.nowMillis())
        notifyLocalChange()
        let subject = try await database.subject(id: dto.subjectId)?.toBo()
        return record.toBo(subject: subject)
    }

    private func hydrate(_ records: [UserCollectionRecord]) async throws -> [UserCollectionBo] {
        guard !records.isEmpty else { return [] }
        let subjectRecords = try await database.subjects(ids: records.map(\.subjectId))
        let byId = Dictionary(uniqueKeysWithValues: subjectRecords.map { ($0.id, $0.toBo()) })
        return records.map { $0.toBo(subject: byId[$0.subjectId]) }
    }
}
