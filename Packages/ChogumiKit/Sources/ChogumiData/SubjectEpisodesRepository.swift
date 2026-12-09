import ChogumiModel
import ChogumiNetwork
import Foundation

/// 条目章节列表仓库：基于 `/v0/episodes` 全量分页与本地 SQLite 缓存。
///
/// 明确区分「本地无缓存」与「已向服务端确认零集」：即使某条目确实有 0 集，`episodes_meta` 仍记录拉取时间，
/// 缓存命中直接返回 `.ready([])` 而不会无限重拉。
public final class SubjectEpisodesRepository: Sendable {
    public static let pageSize = 100

    private let subjectAPI: SubjectAPI
    private let database: CacheDatabase
    private let tokenStore: TokenStore
    private let clock: any AppClock

    public init(
        subjectAPI: SubjectAPI,
        database: CacheDatabase,
        tokenStore: TokenStore,
        clock: any AppClock = SystemClock()
    ) {
        self.subjectAPI = subjectAPI
        self.database = database
        self.tokenStore = tokenStore
        self.clock = clock
    }

    public func cachedEpisodes(subjectId: Int) async throws -> [EpisodeBo]? {
        try await database.cachedEpisodes(subjectId: subjectId)?.episodes
    }

    public func getEpisodes(
        subjectId: Int,
        refresh: Bool = false
    ) -> AsyncStream<Load<[EpisodeBo]>> {
        let subjectAPI = self.subjectAPI
        let database = self.database
        let tokenStore = self.tokenStore
        let clock = self.clock

        return cachedNetworkStream(
            refresh: refresh,
            ttlMillis: CacheTTL.episodesMillis,
            clock: clock,
            readCache: {
                try await database.cachedEpisodes(subjectId: subjectId)
            },
            mapCache: { page in
                page.episodes
            },
            cachedAtMillis: { page in
                page.fetchedAtMillis
            },
            fetchNetwork: {
                try await tokenStore.withSessionToken { _, token in
                    let dtos = try await fetchAllPages(limit: Self.pageSize) { offset, limit in
                        try await subjectAPI.getEpisodes(
                            subjectId: subjectId,
                            type: nil,
                            limit: limit,
                            offset: offset,
                            accessToken: token
                        ).toSlice()
                    }
                    return dtos
                        .map { $0.toDomain(fallbackSubjectId: subjectId) }
                        .sorted { lhs, rhs in
                            if lhs.sort != rhs.sort { return lhs.sort < rhs.sort }
                            return lhs.id < rhs.id
                        }
                }
            },
            writeCache: { episodes in
                try await database.replaceEpisodes(
                    subjectId: subjectId,
                    episodes: episodes,
                    fetchedAtMillis: clock.nowMillis()
                )
            }
        )
    }
}
