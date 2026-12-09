import ChogumiModel
import Foundation

/// 本人收藏的生涯统计仓库：复用 `EpisodeTracking.progressCount` 逐集口径与 `SubjectRepository` 阵容缓存，
/// 五类内容各自计算一份并输出汇总 `overall`。
public final class LocalCareerStatistics: Sendable {
    private let database: CacheDatabase
    private let tokenStore: TokenStore
    private let subjectRepository: SubjectRepository

    public init(
        database: CacheDatabase,
        tokenStore: TokenStore,
        subjectRepository: SubjectRepository
    ) {
        self.database = database
        self.tokenStore = tokenStore
        self.subjectRepository = subjectRepository
    }

    /// 计算当前登录账号（或指定会话）的本地生涯统计快照；`currentYear` 与 `displayTimeZone` 显式注入便于确定性测试。
    public func compute(
        currentYear: Int,
        displayTimeZone: TimeZone = BangumiSite.displayTimeZone,
        expectedSession: AccountSession? = nil
    ) async throws(CancellationError) -> Outcome<CareerStatistics> {
        try await outcomeOf {
            let session: AccountSession
            if let expectedSession {
                session = expectedSession
            } else {
                session = try await self.tokenStore.session()
            }
            guard session.isAuthenticated, let accountId = session.userId else {
                let empty = StatisticsInput(collections: [], currentYear: currentYear).calculateCollectionStatistics()
                let byType = Dictionary(uniqueKeysWithValues: SubjectType.contentDomains.map { ($0, empty) })
                return CareerStatistics(byType: byType, overall: empty)
            }

            let collectionRecords = try await self.database.allUserCollections(accountId: accountId)
            let subjectIds = collectionRecords.map(\.subjectId)
            let subjectRecords = subjectIds.isEmpty ? [] : try await self.database.subjects(ids: subjectIds)
            let subjectsById = Dictionary(uniqueKeysWithValues: subjectRecords.map { ($0.id, $0.toBo()) })
            let collections = collectionRecords.map { $0.toBo(subject: subjectsById[$0.subjectId]) }

            let episodeRows = subjectIds.isEmpty ? [] : try await self.database.episodes(subjectIds: subjectIds)
            let episodesBySubject = Dictionary(grouping: episodeRows, by: \.subjectId)
            let watchRows = try await self.database.allEpisodeWatchStates(accountId: accountId)
            let watchRowsBySubject = Dictionary(grouping: watchRows, by: \.subjectId)

            var watchedBySubject: [Int: Int] = [:]
            var marksBySubject: [Int: [EpisodeMark]] = [:]

            for collection in collections where EpisodeTracking.tracksEpisodes(collection.subjectType) {
                let rows = watchRowsBySubject[collection.subjectId] ?? []
                var states: [Int: EpisodeStatus] = [:]
                var watchedAt: [Int: Int64] = [:]
                for row in rows {
                    let status = EpisodeStatus.from(row.status) ?? EpisodeStatus.none
                    states[row.episodeId] = status
                    if status == .done && row.updatedAtMillis > 0 {
                        watchedAt[row.episodeId] = row.updatedAtMillis
                    }
                }
                let chapters = episodesBySubject[collection.subjectId]
                if let chapters, !watchedAt.isEmpty {
                    let mainMarks: [EpisodeMark] = EpisodeTracking.mainEpisodes(chapters).compactMap { episode in
                        guard let markedAt = watchedAt[episode.id] else { return nil }
                        return EpisodeMark(
                            markedAtMillis: markedAt,
                            airdate: EpisodeTracking.airdate(of: episode)
                        )
                    }
                    if !mainMarks.isEmpty {
                        marksBySubject[collection.subjectId] = mainMarks
                    }
                }
                if let chapters, !states.isEmpty {
                    if case .known(_, let current, _) = EpisodeTracking.progressCount(
                        subjectType: collection.subjectType,
                        episodes: chapters,
                        watchStates: states,
                        collectionType: collection.type
                    ), current > 0 {
                        watchedBySubject[collection.subjectId] = current
                    }
                } else if collection.epStatus > 0 {
                    watchedBySubject[collection.subjectId] = collection.epStatus
                }
            }

            let episodeMarks = EpisodeMarks(bySubject: marksBySubject, timeZone: displayTimeZone)
            let lineupSubjects = Dictionary(
                uniqueKeysWithValues: collections
                    .filter { countsForLineup(type: $0.type, subjectType: $0.subjectType) }
                    .map { ($0.subjectId, $0.subjectType) }
            )
            let lineups = try await self.subjectRepository.cachedLineups(subjects: lineupSubjects)

            func stats(for group: [UserCollectionBo]) -> CollectionStatistics {
                var groupWatched: [Int: Int] = [:]
                for item in group {
                    if let count = watchedBySubject[item.subjectId] {
                        groupWatched[item.subjectId] = count
                    }
                }
                return StatisticsInput(
                    collections: group,
                    watchedMainEpisodes: groupWatched,
                    episodesApproximate: false,
                    currentYear: currentYear,
                    displayTimeZone: displayTimeZone,
                    episodeMarks: episodeMarks,
                    lineups: lineups
                ).calculateCollectionStatistics()
            }

            let grouped = Dictionary(grouping: collections, by: \.subjectType)
            let byType = Dictionary(
                uniqueKeysWithValues: SubjectType.contentDomains.map { type in
                    (type, stats(for: grouped[type] ?? []))
                }
            )
            let domainCollections = collections.filter { SubjectType.contentDomains.contains($0.subjectType) }
            return CareerStatistics(byType: byType, overall: stats(for: domainCollections))
        }
    }
}
