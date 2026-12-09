import ChogumiModel
import ChogumiNetwork
import Foundation
import Synchronization

/// 单次角色或人物收藏变更事件（供导航栈内其余同 ID `MonoViewModel` 即刻对齐状态）。
public struct MonoCollectionChange: Sendable, Equatable {
    public let userId: Int?
    public let type: MonoType
    public let id: Int
    public let isCollected: Bool
    public let confirmedCollectCount: Int?

    public init(
        userId: Int?,
        type: MonoType,
        id: Int,
        isCollected: Bool,
        confirmedCollectCount: Int? = nil
    ) {
        self.userId = userId
        self.type = type
        self.id = id
        self.isCollected = isCollected
        self.confirmedCollectCount = confirmedCollectCount
    }
}

/// 角色与人物详情数据仓库：
///
/// - 人物图按进程内 `LRUCache` 缓存（容量 64，允许缓存「无图」`nil`）；
/// - 全量作品按 `(viewerId, type, id)` 缓存在 8 槽 LRU，并在输出边界按 `NsfwControlling` 过滤（切换开关不重拉）；
/// - 取消收藏在服务端 5xx 时走网页 `/{character|person}/{id}/erase_collect?gh=` 并回读详情确认 `isCollected == false`。
public final class MonoRepository: Sendable {
    public static let worksPageLimit = 100
    public static let worksCacheSize = 8
    public static let personImageCacheSize = 64

    private struct WorksKey: Hashable, Sendable {
        let viewerId: Int
        let type: MonoType
        let id: Int
    }

    private struct TaggedWork: Sendable, Equatable {
        let nsfw: Bool
        let work: MonoWorkBo
    }

    private struct CachedImage: Sendable {
        let url: String?
    }

    private let monoAPI: MonoAPI
    private let tokenStore: TokenStore
    private let nsfwFilter: any NsfwControlling
    private let webSessions: WebSessionRepository
    private let database: CacheDatabase?

    private let personImages = Mutex(LRUCache<Int, CachedImage>(maxCount: MonoRepository.personImageCacheSize))
    private let worksCache = Mutex(LRUCache<WorksKey, [TaggedWork]>(maxCount: MonoRepository.worksCacheSize))
    private let collectionSubscribers = Mutex<[UUID: AsyncStream<MonoCollectionChange>.Continuation]>([:])

    public init(
        monoAPI: MonoAPI,
        tokenStore: TokenStore,
        nsfwFilter: any NsfwControlling,
        webSessions: WebSessionRepository,
        database: CacheDatabase? = nil
    ) {
        self.monoAPI = monoAPI
        self.tokenStore = tokenStore
        self.nsfwFilter = nsfwFilter
        self.webSessions = webSessions
        self.database = database
    }

    public func getDetails(type: MonoType, id: Int) async throws(CancellationError) -> Outcome<MonoDetailsBo> {
        try await outcomeOf {
            try await self.fetchDetails(type: type, id: id, knownSession: nil)
        }
    }

    /// 人物条目封面图（探索页公司方块图标），进程内有界缓存 + 本地 SQLite 跨冷启动持久化（含无图 `nil`）。
    public func getPersonImage(id: Int, refresh: Bool = false) async throws(CancellationError) -> Outcome<String?> {
        if !refresh, let cached = personImages.withLock({ $0.value(forKey: id) }) {
            return .success(cached.url)
        }
        if !refresh,
           let database,
           let diskCached = try? await database.readCachedPersonImage(personId: id),
           diskCached.found {
            personImages.withLock { $0.setValue(CachedImage(url: diskCached.url), forKey: id) }
            return .success(diskCached.url)
        }
        return try await outcomeOf {
            let image = try await self.fetchDetails(type: .person, id: id, knownSession: nil).image
            self.personImages.withLock { $0.setValue(CachedImage(url: image), forKey: id) }
            if let database = self.database {
                try? await database.upsertCachedPersonImage(personId: id, url: image)
            }
            return image
        }
    }

    /// 角色出演作品 / 人物参与作品全量拉取（按查看者缓存 8 项，输出边界过滤 NSFW）。
    public func getAllWorks(
        type: MonoType,
        id: Int,
        refresh: Bool = false
    ) async throws(CancellationError) -> Outcome<[MonoWorkBo]> {
        try await outcomeOf {
            let session = try await self.tokenStore.session()
            let key = WorksKey(viewerId: session.viewerId, type: type, id: id)
            let cached = refresh ? nil : self.worksCache.withLock { $0.value(forKey: key) }
            let all: [TaggedWork]
            if let cached {
                all = cached
            } else {
                let fetched = try await self.fetchAllWorks(type: type, id: id, session: session)
                self.worksCache.withLock { $0.setValue(fetched, forKey: key) }
                all = fetched
            }
            let allowNsfw = await self.nsfwFilter.showNsfw(for: session)
            return allowNsfw ? all.map(\.work) : all.filter { !$0.nsfw }.map(\.work)
        }
    }

    /// 人物配音/出演的角色列表（服务端筛选 `subjectType` 与 `type`，输出边界过滤 NSFW，游标按原始跨度推进）。
    public func getPersonCharacters(
        id: Int,
        limit: Int = 30,
        offset: Int = 0,
        filter: PersonCastFilter = PersonCastFilter()
    ) async throws(CancellationError) -> Outcome<PagedResult<MonoCharacterRefBo>> {
        try await outcomeOf {
            try await self.tokenStore.withSessionToken { session, token in
                let page = try await self.monoAPI.getPersonCasts(
                    id: id,
                    limit: limit,
                    offset: offset,
                    subjectType: filter.type?.rawValue,
                    type: filter.role?.rawValue,
                    accessToken: token
                )
                let allowNsfw = await self.nsfwFilter.showNsfw(for: session)
                let visible = allowNsfw ? page.data : page.data.filter { !$0.character.nsfw }
                return PagedResult(
                    items: visible.map { $0.toBo() },
                    total: page.total,
                    nextOffset: PagedCursor.nextOffset(
                        offset: offset,
                        requestedLimit: limit,
                        total: page.total,
                        isEmpty: page.data.isEmpty
                    )
                )
            }
        }
    }

    public func getRelations(
        type: MonoType,
        id: Int,
        limit: Int = 30,
        offset: Int = 0
    ) async throws(CancellationError) -> Outcome<PagedResult<MonoRelationBo>> {
        try await outcomeOf {
            try await self.tokenStore.withSessionToken { _, token in
                switch type {
                case .character:
                    try await self.monoAPI.getCharacterRelations(id: id, limit: limit, offset: offset, accessToken: token)
                        .toPagedResult(offset: offset, limit: limit) { $0.toBo() }
                case .person:
                    try await self.monoAPI.getPersonRelations(id: id, limit: limit, offset: offset, accessToken: token)
                        .toPagedResult(offset: offset, limit: limit) { $0.toBo() }
                }
            }
        }
    }

    public func getIndexes(
        type: MonoType,
        id: Int,
        limit: Int = 30,
        offset: Int = 0
    ) async throws(CancellationError) -> Outcome<PagedResult<IndexBo>> {
        try await outcomeOf {
            try await self.tokenStore.withSessionToken { _, token in
                try await self.monoAPI.getIndexes(
                    resource: MonoResource.of(type),
                    id: id,
                    limit: limit,
                    offset: offset,
                    accessToken: token
                ).toPagedResult(offset: offset, limit: limit) { $0.toBo() }
            }
        }
    }

    public func getComments(type: MonoType, id: Int) async throws(CancellationError) -> Outcome<[CommentThreadBo]> {
        try await outcomeOf {
            try await self.tokenStore.withSessionToken { session, token in
                try await self.monoAPI.getComments(
                    resource: MonoResource.of(type),
                    id: id,
                    accessToken: token
                ).map { $0.toCommentThreadBo(currentUserId: session.userId) }
            }
        }
    }

    public func observeCollectionChanges() -> AsyncStream<MonoCollectionChange> {
        let subscriberId = UUID()
        let (stream, continuation) = AsyncStream<MonoCollectionChange>.makeStream()
        collectionSubscribers.withLock { $0[subscriberId] = continuation }
        continuation.onTermination = { [weak self] _ in
            _ = self?.collectionSubscribers.withLock { $0.removeValue(forKey: subscriberId) }
        }
        return stream
    }

    /// 收藏 / 取消收藏角色或人物；取消收藏遇服务端 5xx 时改由网页会话取消并回读详情确认终态。
    public func setCollected(
        type: MonoType,
        id: Int,
        collected: Bool,
        expectedSession: AccountSession? = nil
    ) async throws(CancellationError) -> Outcome<Void> {
        try await tokenStore.authenticatedOutcome(expectedSession: expectedSession) { session, token in
            let result = try await outcomeOf {
                try await self.monoAPI.setCollected(
                    resource: MonoResource.of(type),
                    id: id,
                    collected: collected,
                    accessToken: token
                )
            }
            if collected {
                if case .success = result {
                    self.broadcastCollectionChange(
                        MonoCollectionChange(
                            userId: session.userId,
                            type: type,
                            id: id,
                            isCollected: true
                        )
                    )
                }
                return result
            }
            if case .success = result {
                self.broadcastCollectionChange(
                    MonoCollectionChange(
                        userId: session.userId,
                        type: type,
                        id: id,
                        isCollected: false
                    )
                )
                return result
            }
            var webConfirmedCount: Int?
            let fallbackOutcome = try await result.onWebIfServerError(reason: .monoUncollectUnavailable) {
                try await self.webSessions.perform(knownSession: session) { formhash in
                    BgmWeb.monoUncollectPath(type: type, id: id, formhash: formhash)
                }
                let updated = try await self.fetchDetails(type: type, id: id, knownSession: session)
                if updated.isCollected {
                    throw Failure.rejected(.monoUncollectUnavailable)
                }
                webConfirmedCount = updated.collectCount
            }
            if case .success = fallbackOutcome {
                self.broadcastCollectionChange(
                    MonoCollectionChange(
                        userId: session.userId,
                        type: type,
                        id: id,
                        isCollected: false,
                        confirmedCollectCount: webConfirmedCount
                    )
                )
            }
            return fallbackOutcome
        }
    }

    // MARK: - Private

    private func broadcastCollectionChange(_ change: MonoCollectionChange) {
        let continuations = collectionSubscribers.withLock { Array($0.values) }
        for continuation in continuations {
            continuation.yield(change)
        }
    }

    private func fetchDetails(
        type: MonoType,
        id: Int,
        knownSession: AccountSession?
    ) async throws -> MonoDetailsBo {
        try await tokenStore.withSessionToken(knownSession: knownSession) { _, token in
            switch type {
            case .character:
                try await self.monoAPI.getCharacter(id: id, accessToken: token).toBo()
            case .person:
                try await self.monoAPI.getPerson(id: id, accessToken: token).toBo()
            }
        }
    }

    private func fetchAllWorks(
        type: MonoType,
        id: Int,
        session: AccountSession
    ) async throws -> [TaggedWork] {
        try await tokenStore.withSessionToken(knownSession: session) { _, token in
            try await fetchAllPages(limit: Self.worksPageLimit) { offset, limit in
                switch type {
                case .character:
                    let page = try await self.monoAPI.getCharacterCasts(
                        id: id,
                        limit: limit,
                        offset: offset,
                        accessToken: token
                    )
                    return PageSlice(
                        data: page.data.map { TaggedWork(nsfw: $0.subject.nsfw, work: $0.toBo()) },
                        total: page.total
                    )
                case .person:
                    let page = try await self.monoAPI.getPersonWorks(
                        id: id,
                        limit: limit,
                        offset: offset,
                        accessToken: token
                    )
                    return PageSlice(
                        data: page.data.map { TaggedWork(nsfw: $0.subject.nsfw, work: $0.toBo()) },
                        total: page.total
                    )
                }
            }
        }
    }
}
