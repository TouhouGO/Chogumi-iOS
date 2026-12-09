import ChogumiModel
import ChogumiNetwork
import Foundation
import Synchronization

/// 条目详情、章节、关联作品、角色/制作人员、评分拆分、推荐与系列数据仓库（SWR 缓存优先 + 查看者隔离）。
public final class SubjectRepository: Sendable {
    public static let p1PageLimit = 100
    public static let v0EpisodePageLimit = 100
    public static let recentCollectsLimit = 100
    public static let seriesMaxSteps = 8
    private static let lineupMemoSize = 512

    private struct LineupMemoKey: Hashable, Sendable {
        let viewerId: Int
        let subjectId: Int
    }

    private struct LineupMemoEntry: Sendable {
        let stamps: [Int64]
        let lineup: SubjectLineup?
    }

    private let subjectAPI: SubjectAPI
    private let nextAPI: NextAPI
    private let webPageAPI: WebPageAPI
    private let database: CacheDatabase
    private let nsfwFilter: any NsfwControlling
    private let tokenStore: TokenStore
    private let clock: any AppClock
    private let lineupMemo = Mutex<LRUCache<LineupMemoKey, LineupMemoEntry>>(LRUCache(maxCount: lineupMemoSize))

    public init(
        subjectAPI: SubjectAPI,
        nextAPI: NextAPI,
        webPageAPI: WebPageAPI,
        database: CacheDatabase,
        nsfwFilter: any NsfwControlling,
        tokenStore: TokenStore,
        clock: any AppClock = SystemClock()
    ) {
        self.subjectAPI = subjectAPI
        self.nextAPI = nextAPI
        self.webPageAPI = webPageAPI
        self.database = database
        self.nsfwFilter = nsfwFilter
        self.tokenStore = tokenStore
        self.clock = clock
    }

    /// 条目详情本体：缓存优先 + 过新鲜期后台以完整详情快照合并刷新。
    public func getSubject(id: Int, refresh: Bool = false) -> AsyncStream<Load<SubjectBo>> {
        cachedNetworkStream(
            refresh: refresh,
            ttlMillis: CacheTTL.subjectDetailMillis,
            clock: clock,
            readCache: {
                try await self.database.subject(id: id)
            },
            mapCache: { record in
                record.toBo()
            },
            cachedAtMillis: { record in
                record.updatedAtMillis
            },
            fetchNetwork: {
                let session = try await self.tokenStore.session()
                let snapshot = try await self.tokenStore.withSessionToken(knownSession: session) { _, token in
                    let dto = try await self.subjectAPI.getSubject(id: id, accessToken: token)
                    return dto.toSnapshot(updatedAtMillis: self.clock.nowMillis(), detail: true)
                }
                return try await self.tokenStore.commitForSession(session) {
                    let merged = try await self.database.mergeSubjects([snapshot])
                    guard let record = merged.first else {
                        throw Failure.storage
                    }
                    return record.toBo()
                }
            },
            writeCache: { _ in
                // 网络拍已在 mergeSubjects 事务中落库。
            }
        )
    }

    /// 作品全量章节列表（`/v0/episodes?subject_id=...` 全量分页 + 零集元数据确认）。
    public func getEpisodes(subjectId: Int, refresh: Bool = false) -> AsyncStream<Load<[EpisodeBo]>> {
        cachedNetworkStream(
            refresh: refresh,
            ttlMillis: CacheTTL.episodesMillis,
            clock: clock,
            readCache: {
                try await self.database.cachedEpisodes(subjectId: subjectId)
            },
            mapCache: { page in
                page.episodes
            },
            cachedAtMillis: { page in
                page.fetchedAtMillis
            },
            fetchNetwork: {
                try await self.tokenStore.withSessionToken { _, token in
                    let dtos = try await fetchAllPages(limit: Self.v0EpisodePageLimit) { offset, limit in
                        try await self.subjectAPI.getEpisodes(
                            subjectId: subjectId,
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
                try await self.database.replaceEpisodes(
                    subjectId: subjectId,
                    episodes: episodes,
                    fetchedAtMillis: self.clock.nowMillis()
                )
            }
        )
    }

    public func hasCachedEpisodes(subjectId: Int) async throws -> Bool {
        try await database.cachedEpisodes(subjectId: subjectId) != nil
    }

    public func cachedEpisodes(subjectIds: Set<Int>) async throws -> [Int: [EpisodeBo]] {
        guard !subjectIds.isEmpty else { return [:] }
        let rows = try await database.episodes(subjectIds: Array(subjectIds))
        return Dictionary(grouping: rows, by: \.subjectId)
    }

    /// 关联条目（p1）：`offprint = false` 与 `offprint = true` 严格互斥，并行两路缺一不可；
    /// 合并后非单行本优先按 `id` 去重，缓存存全量并在读取边界按 NSFW 开关过滤。
    public func getRelations(subjectId: Int, refresh: Bool = false) -> AsyncStream<Load<[SubjectRelationBo]>> {
        let baseStream = sectionStream(
            subjectId: subjectId,
            section: .relations,
            cachedType: [SubjectRelationBo].self,
            refresh: refresh,
            toValue: { $0 },
            fetch: { token in
                async let nonOffprint = fetchAllPages(limit: Self.p1PageLimit) { offset, limit in
                    try await self.nextAPI.getSubjectRelations(
                        subjectId: subjectId,
                        offprint: false,
                        limit: limit,
                        offset: offset,
                        accessToken: token
                    ).toSlice()
                }
                async let offprint = fetchAllPages(limit: Self.p1PageLimit) { offset, limit in
                    try await self.nextAPI.getSubjectRelations(
                        subjectId: subjectId,
                        offprint: true,
                        limit: limit,
                        offset: offset,
                        accessToken: token
                    ).toSlice()
                }
                let combined = try await nonOffprint + offprint
                var seen = Set<Int>()
                var unique: [SubjectRelationBo] = []
                unique.reserveCapacity(combined.count)
                for dto in combined where seen.insert(dto.subject.id).inserted {
                    unique.append(dto.toBo())
                }
                return unique
            }
        )
        return filterNsfwStream(baseStream, isNsfw: \.nsfw)
    }

    /// 条目角色列表（p1 全量分页，按 `id` 去重）。
    public func getCharacters(subjectId: Int, refresh: Bool = false) -> AsyncStream<Load<[RelatedCharacterBo]>> {
        sectionStream(
            subjectId: subjectId,
            section: .characters,
            cachedType: [RelatedCharacterBo].self,
            refresh: refresh,
            toValue: { $0 },
            fetch: { token in
                let dtos = try await fetchAllPages(limit: Self.p1PageLimit) { offset, limit in
                    try await self.nextAPI.getSubjectCharacters(
                        subjectId: subjectId,
                        limit: limit,
                        offset: offset,
                        accessToken: token
                    ).toSlice()
                }
                var seen = Set<Int>()
                var unique: [RelatedCharacterBo] = []
                unique.reserveCapacity(dtos.count)
                for dto in dtos where seen.insert(dto.character.id).inserted {
                    unique.append(dto.toBo())
                }
                return unique
            }
        )
    }

    /// 条目制作人员与相关人物（v0）。
    public func getPersons(subjectId: Int, refresh: Bool = false) -> AsyncStream<Load<[RelatedPersonBo]>> {
        sectionStream(
            subjectId: subjectId,
            section: .persons,
            cachedType: [RelatedPersonBo].self,
            refresh: refresh,
            toValue: { $0 },
            fetch: { token in
                let dtos = try await self.subjectAPI.getPersons(subjectId: subjectId, accessToken: token)
                return dtos.map { $0.toDomain() }
            }
        )
    }

    /// 网页「透视」页评分拆分（不带 OAuth 令牌，冷页 5xx 自动重试）。
    public func getRatingSplit(subjectId: Int, refresh: Bool = false) -> AsyncStream<Load<SubjectRatingSplit>> {
        sectionStream(
            subjectId: subjectId,
            section: .ratingSplit,
            cachedType: SubjectRatingSplit.self,
            refresh: refresh,
            toValue: { $0 },
            fetch: { _ in
                let charts = try await self.webPageAPI.getSubjectStatsCharts(subjectId: subjectId)
                return ratingSplitOf(charts)
            }
        )
    }

    /// 条目推荐：作品合并进 `subjects` 表，子模块缓存仅存 id 列表；读取边界按 NSFW 过滤。
    public func getRecs(subjectId: Int, refresh: Bool = false) -> AsyncStream<Load<[SubjectBo]>> {
        let baseStream = sectionStream(
            subjectId: subjectId,
            section: .recs,
            cachedType: [Int].self,
            refresh: refresh,
            toValue: { ids in
                let records = try await self.database.subjects(ids: ids)
                let byId = Dictionary(uniqueKeysWithValues: records.map { ($0.id, $0.toBo()) })
                return ids.compactMap { byId[$0] }
            },
            fetch: { token in
                try await self.nextAPI.getSubjectRecs(subjectId: subjectId, accessToken: token).data
            },
            beforeSave: { recs in
                let now = self.clock.nowMillis()
                _ = try await self.database.mergeSubjects(recs.map { $0.subject.toSnapshot(updatedAtMillis: now) })
                return recs.map(\.subject.id)
            }
        )
        return filterNsfwStream(baseStream, isNsfw: \.nsfw)
    }

    /// 最近 100 位收藏者的收藏时刻（epoch 毫秒，供收藏速度计算）。
    public func getRecentCollectTimes(subjectId: Int, refresh: Bool = false) -> AsyncStream<Load<[Int64]>> {
        sectionStream(
            subjectId: subjectId,
            section: .recentCollects,
            cachedType: [Int64].self,
            refresh: refresh,
            toValue: { $0 },
            fetch: { token in
                let page = try await self.nextAPI.getSubjectCollects(
                    subjectId: subjectId,
                    type: nil,
                    limit: Self.recentCollectsLimit,
                    offset: 0,
                    accessToken: token
                )
                return page.data.map { $0.interest.updatedAt * 1000 }
            }
        )
    }

    /// 作品所在系列：沿前传往前、沿续集往后并行追踪同类型作品（每方向最多 8 步，环路重叠仅留前部）。
    public func getSeries(
        subjectId: Int,
        type: SubjectType,
        relations: [SubjectRelationBo]
    ) async -> SubjectSeries {
        async let beforeSteps = seriesSteps(start: relations, kind: .prequel, type: type, subjectId: subjectId)
        async let afterSteps = seriesSteps(start: relations, kind: .sequel, type: type, subjectId: subjectId)

        let earlier = await beforeSteps.reversed().flatMap { $0 }
        let earlierIds = Set(earlier.map(\.id))
        let later = await afterSteps.flatMap { $0 }.filter { !earlierIds.contains($0.id) }
        return SubjectSeries(before: earlier, after: later)
    }

    // MARK: - 生涯阵容缓存访问

    public func cachedLineups(subjects: [Int: SubjectType]) async throws -> [Int: SubjectLineup] {
        guard !subjects.isEmpty else { return [:] }
        let viewerId = try await tokenStore.session().viewerId
        let stamps = try await lineupStamps(subjectIds: Array(subjects.keys), viewerId: viewerId)
        var result: [Int: SubjectLineup] = [:]

        for (subjectId, type) in subjects {
            let sectionStamps = lineupSectionKeys.compactMap { stamps[SectionStampKey(subjectId: subjectId, section: $0)] }
            guard sectionStamps.count == lineupSectionKeys.count else { continue }
            let memoKey = LineupMemoKey(viewerId: viewerId, subjectId: subjectId)
            if let cached = lineupMemo.withLock({ $0.value(forKey: memoKey) }),
               cached.stamps == sectionStamps {
                if let lineup = cached.lineup {
                    result[subjectId] = lineup
                }
                continue
            }
            let computed = try await readLineup(subjectId: subjectId, type: type, viewerId: viewerId)
            lineupMemo.withLock { $0.setValue(LineupMemoEntry(stamps: sectionStamps, lineup: computed), forKey: memoKey) }
            if let computed {
                result[subjectId] = computed
            }
        }
        return result
    }

    public func missingLineups(subjectIds: [Int]) async throws -> [Int] {
        guard !subjectIds.isEmpty else { return [] }
        let viewerId = try await tokenStore.session().viewerId
        let stamps = try await lineupStamps(subjectIds: subjectIds, viewerId: viewerId)
        return subjectIds.filter { id in
            lineupSectionKeys.contains { section in
                stamps[SectionStampKey(subjectId: id, section: section)] == nil
            }
        }
    }

    /// 为生涯统计补拉单部作品的角色与制作人员进同一份详情子模块缓存（失败不落库，下次仍在 `missingLineups`）。
    public func fetchLineup(subjectId: Int) async throws(CancellationError) -> Outcome<Void> {
        let charactersResult = try await settled(getCharacters(subjectId: subjectId))
        if case .failed(let failure) = charactersResult {
            return .failed(failure)
        }
        let personsResult = try await settled(getPersons(subjectId: subjectId))
        if case .failed(let failure) = personsResult {
            return .failed(failure)
        }
        return .success(())
    }

    // MARK: - Private

    private struct SectionStampKey: Hashable {
        let subjectId: Int
        let section: SubjectSectionKey
    }

    private struct FetchedSection<Content: Sendable>: Sendable {
        let content: Content
        let fetchedAtMillis: Int64
    }

    private func seriesSteps(
        start: [SubjectRelationBo],
        kind: SubjectRelationKind,
        type: SubjectType,
        subjectId: Int
    ) async -> [[SubjectRelationBo]] {
        var seen: Set<Int> = [subjectId]
        func filterStep(_ relations: [SubjectRelationBo]) -> [SubjectRelationBo] {
            var localSeen = Set<Int>()
            return relations
                .filter {
                    relationKindOf(relationId: $0.relationId, relatedType: $0.type) == kind &&
                        $0.type == type &&
                        !seen.contains($0.id) &&
                        localSeen.insert($0.id).inserted
                }
                .sorted { lhs, rhs in
                    if lhs.order != rhs.order { return lhs.order < rhs.order }
                    return lhs.id < rhs.id
                }
        }

        var steps: [[SubjectRelationBo]] = []
        var current = filterStep(start)
        while !current.isEmpty {
            steps.append(current)
            for item in current {
                seen.insert(item.id)
            }
            if steps.count >= Self.seriesMaxSteps {
                break
            }
            let nextBatches: [[SubjectRelationBo]?] = await withTaskGroup(of: (Int, [SubjectRelationBo]?).self) { group in
                for (index, item) in current.enumerated() {
                    group.addTask {
                        let outcome = try? await settled(self.getRelations(subjectId: item.id, refresh: false))
                        return (index, outcome?.valueOrNil)
                    }
                }
                var ordered = Array<[SubjectRelationBo]?>(repeating: nil, count: current.count)
                for await (index, batch) in group {
                    ordered[index] = batch
                }
                return ordered
            }
            if nextBatches.contains(where: { $0 == nil }) {
                break
            }
            current = filterStep(nextBatches.compactMap { $0 }.flatMap { $0 })
        }
        return steps
    }

    private func sectionStream<Fetched: Sendable, Cached: Codable & Sendable, Value: Sendable>(
        subjectId: Int,
        section: SubjectSectionKey,
        cachedType: Cached.Type,
        refresh: Bool,
        toValue: @escaping @Sendable (Cached) async throws -> Value,
        fetch: @escaping @Sendable (String?) async throws -> Fetched,
        beforeSave: @escaping @Sendable (Fetched) async throws -> Cached
    ) -> AsyncStream<Load<Value>> {
        AsyncStream { continuation in
            let task = Task {
                let session: AccountSession
                do {
                    session = try await self.tokenStore.session()
                } catch {
                    if let failure = try? classifyFailure(error) {
                        continuation.yield(.failed(failure))
                    }
                    continuation.finish()
                    return
                }
                let viewerId = session.viewerId

                let inner = cachedNetworkStream(
                    refresh: refresh,
                    ttlMillis: CacheTTL.subjectDetailMillis,
                    clock: self.clock,
                    readCache: { () async throws -> FetchedSection<Cached>? in
                        guard let row = try await self.database.subjectSection(
                            subjectId: subjectId,
                            section: section,
                            viewerId: viewerId
                        ) else {
                            return nil
                        }
                        guard let data = row.json.data(using: .utf8),
                              let decoded = try? JSONDecoder().decode(cachedType, from: data) else {
                            // 模型字段演进导致旧缓存解码失败，按未命中处理触发重新拉取。
                            return nil
                        }
                        return FetchedSection(content: decoded, fetchedAtMillis: row.fetchedAtMillis)
                    },
                    mapCache: { fetched in
                        try await toValue(fetched.content)
                    },
                    cachedAtMillis: { fetched in
                        fetched.fetchedAtMillis
                    },
                    fetchNetwork: {
                        let fetched = try await self.tokenStore.withSessionToken(knownSession: session) { _, token in
                            try await fetch(token)
                        }
                        let cached = try await self.tokenStore.commitForSession(session) {
                            let prepared = try await beforeSave(fetched)
                            let encoded: Data
                            do {
                                let encoder = JSONEncoder()
                                encoder.outputFormatting = [.sortedKeys]
                                encoded = try encoder.encode(prepared)
                            } catch {
                                throw Failure.storage
                            }
                            guard let jsonString = String(data: encoded, encoding: .utf8) else {
                                throw Failure.storage
                            }
                            try await self.database.writeSubjectSection(
                                subjectId: subjectId,
                                section: section,
                                viewerId: viewerId,
                                json: jsonString,
                                nowMillis: self.clock.nowMillis()
                            )
                            return prepared
                        }
                        return try await toValue(cached)
                    },
                    writeCache: { _ in
                        // 已在 fetchNetwork 阶段按会话提交写库。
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

    private func sectionStream<Cached: Codable & Sendable, Value: Sendable>(
        subjectId: Int,
        section: SubjectSectionKey,
        cachedType: Cached.Type,
        refresh: Bool,
        toValue: @escaping @Sendable (Cached) async throws -> Value,
        fetch: @escaping @Sendable (String?) async throws -> Cached
    ) -> AsyncStream<Load<Value>> {
        sectionStream(
            subjectId: subjectId,
            section: section,
            cachedType: cachedType,
            refresh: refresh,
            toValue: toValue,
            fetch: fetch,
            beforeSave: { $0 }
        )
    }

    private func filterNsfwStream<Item: Sendable>(
        _ stream: AsyncStream<Load<[Item]>>,
        isNsfw: @escaping @Sendable (Item) -> Bool
    ) -> AsyncStream<Load<[Item]>> {
        AsyncStream { continuation in
            let task = Task {
                for await load in stream {
                    switch load {
                    case .pending:
                        continuation.yield(.pending)
                    case .failed(let failure):
                        continuation.yield(.failed(failure))
                    case .ready(let items, let fromCache):
                        do {
                            let session = try await self.tokenStore.session()
                            let showNsfw = await self.nsfwFilter.showNsfw(for: session)
                            let filtered = showNsfw ? items : items.filter { !isNsfw($0) }
                            continuation.yield(.ready(filtered, fromCache: fromCache))
                        } catch is CancellationError {
                            break
                        } catch {
                            if let failure = try? classifyFailure(error) {
                                continuation.yield(.failed(failure))
                            }
                        }
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    private func lineupStamps(subjectIds: [Int], viewerId: Int) async throws -> [SectionStampKey: Int64] {
        let rows = try await database.subjectSectionStamps(
            subjectIds: subjectIds,
            sections: lineupSectionKeys,
            viewerId: viewerId
        )
        var map: [SectionStampKey: Int64] = [:]
        map.reserveCapacity(rows.count)
        for row in rows {
            map[SectionStampKey(subjectId: row.subjectId, section: row.section)] = row.updatedAtMillis
        }
        return map
    }

    private func readLineup(subjectId: Int, type: SubjectType, viewerId: Int) async throws -> SubjectLineup? {
        guard let charactersRow = try await database.subjectSection(
            subjectId: subjectId,
            section: .characters,
            viewerId: viewerId
        ),
              let personsRow = try await database.subjectSection(
                  subjectId: subjectId,
                  section: .persons,
                  viewerId: viewerId
              ),
              let charsData = charactersRow.json.data(using: .utf8),
              let personsData = personsRow.json.data(using: .utf8),
              let characters = try? JSONDecoder().decode([RelatedCharacterBo].self, from: charsData),
              let persons = try? JSONDecoder().decode([RelatedPersonBo].self, from: personsData) else {
            return nil
        }
        return subjectLineupOf(type: type, characters: characters, persons: persons)
    }
}
