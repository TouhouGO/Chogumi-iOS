import ChogumiModel
import Foundation
import SQLite3

/// `user_collections` 表持久化行模型。
public struct UserCollectionRecord: Sendable, Equatable {
    public let accountId: Int
    public let subjectId: Int
    public let subjectType: Int
    public let type: Int
    public let rate: Int
    public let tagsJson: String
    public let epStatus: Int
    public let volStatus: Int
    public let comment: String
    public let isPrivate: Bool
    public let updatedAtMillis: Int64
    public let detailsLoaded: Bool

    public init(
        accountId: Int,
        subjectId: Int,
        subjectType: Int,
        type: Int,
        rate: Int = 0,
        tagsJson: String = "[]",
        epStatus: Int = 0,
        volStatus: Int = 0,
        comment: String = "",
        isPrivate: Bool = false,
        updatedAtMillis: Int64 = 0,
        detailsLoaded: Bool = true
    ) {
        self.accountId = accountId
        self.subjectId = subjectId
        self.subjectType = subjectType
        self.type = type
        self.rate = rate
        self.tagsJson = tagsJson
        self.epStatus = epStatus
        self.volStatus = volStatus
        self.comment = comment
        self.isPrivate = isPrivate
        self.updatedAtMillis = updatedAtMillis
        self.detailsLoaded = detailsLoaded
    }

    public func toBo(subject: SubjectBo?) -> UserCollectionBo {
        let decodedTags: [String]
        if let data = tagsJson.data(using: .utf8),
           let list = try? JSONDecoder().decode([String].self, from: data) {
            decodedTags = list
        } else {
            decodedTags = []
        }
        return UserCollectionBo(
            subjectId: subjectId,
            subjectType: SubjectType.from(subjectType) ?? .unknown,
            type: CollectionType.from(type) ?? .unknown,
            rate: rate,
            tags: decodedTags,
            epStatus: epStatus,
            volStatus: volStatus,
            comment: comment,
            isPrivate: isPrivate,
            updatedAtMillis: updatedAtMillis,
            subject: subject,
            rawSubjectType: subjectType,
            rawType: type
        )
    }

    public static func encodeTags(_ tags: [String]) -> String {
        guard let data = try? JSONEncoder().encode(tags),
              let text = String(data: data, encoding: .utf8) else {
            return "[]"
        }
        return text
    }

    public static func fromDomain(
        _ domain: UserCollectionBo,
        accountId: Int,
        detailsLoaded: Bool = true
    ) -> UserCollectionRecord {
        UserCollectionRecord(
            accountId: accountId,
            subjectId: domain.subjectId,
            subjectType: domain.rawSubjectType,
            type: domain.rawType,
            rate: domain.rate,
            tagsJson: encodeTags(domain.tags),
            epStatus: domain.epStatus,
            volStatus: domain.volStatus,
            comment: domain.comment,
            isPrivate: domain.isPrivate,
            updatedAtMillis: domain.updatedAtMillis,
            detailsLoaded: detailsLoaded
        )
    }
}

/// `episode_watch_states` 表持久化行模型。
public struct EpisodeWatchStateRecord: Sendable, Equatable {
    public let accountId: Int
    public let subjectId: Int
    public let episodeId: Int
    public let status: Int
    public let updatedAtMillis: Int64

    public init(
        accountId: Int,
        subjectId: Int,
        episodeId: Int,
        status: Int,
        updatedAtMillis: Int64
    ) {
        self.accountId = accountId
        self.subjectId = subjectId
        self.episodeId = episodeId
        self.status = status
        self.updatedAtMillis = updatedAtMillis
    }
}

/// `episodes` 与元数据读取快照（区分「从未拉取过」与「已拉取且确认为 0 集」）。
public struct CachedEpisodesPage: Sendable, Equatable {
    public let episodes: [EpisodeBo]
    public let fetchedAtMillis: Int64

    public init(episodes: [EpisodeBo], fetchedAtMillis: Int64) {
        self.episodes = episodes
        self.fetchedAtMillis = fetchedAtMillis
    }
}

/// `calendar_items` 表持久化行模型。
public struct CalendarItemRecord: Sendable, Equatable {
    public let weekday: Int
    public let position: Int
    public let subjectId: Int
    public let name: String
    public let nameCn: String
    public let imageLarge: String?
    public let watchers: Int
    public let updatedAtMillis: Int64
    public let nsfw: Bool

    public init(
        weekday: Int,
        position: Int,
        subjectId: Int,
        name: String,
        nameCn: String,
        imageLarge: String?,
        watchers: Int,
        updatedAtMillis: Int64,
        nsfw: Bool
    ) {
        self.weekday = weekday
        self.position = position
        self.subjectId = subjectId
        self.name = name
        self.nameCn = nameCn
        self.imageLarge = imageLarge
        self.watchers = watchers
        self.updatedAtMillis = updatedAtMillis
        self.nsfw = nsfw
    }
}

/// `airing_time_meta` 表持久化元数据。
public struct AiringTimeMetaRecord: Sendable, Equatable {
    public let refreshedAtMillis: Int64
    public let attemptedAtMillis: Int64
    public let etag: String?

    public init(refreshedAtMillis: Int64 = 0, attemptedAtMillis: Int64 = 0, etag: String? = nil) {
        self.refreshedAtMillis = refreshedAtMillis
        self.attemptedAtMillis = attemptedAtMillis
        self.etag = etag
    }
}

private let collectionInChunkSize = 900

public extension CacheDatabase {
    // MARK: - User Collections

    func userCollections(
        accountId: Int,
        subjectType: Int,
        type: Int? = nil
    ) throws -> [UserCollectionRecord] {
        let handle = try requireDB()
        let sql: String
        if type != nil {
            sql = """
                SELECT account_id, subject_id, subject_type, type, rate, tags_json,
                       ep_status, vol_status, comment, is_private, updated_at_ms, details_loaded
                FROM user_collections
                WHERE account_id = ?1 AND subject_type = ?2 AND type = ?3
                ORDER BY updated_at_ms DESC, subject_id ASC;
                """
        } else {
            sql = """
                SELECT account_id, subject_id, subject_type, type, rate, tags_json,
                       ep_status, vol_status, comment, is_private, updated_at_ms, details_loaded
                FROM user_collections
                WHERE account_id = ?1 AND subject_type = ?2
                ORDER BY updated_at_ms DESC, subject_id ASC;
                """
        }
        let stmt = try Self.prepare(db: handle, sql: sql)
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_bind_int64(stmt, 1, Int64(accountId)) == SQLITE_OK,
              sqlite3_bind_int64(stmt, 2, Int64(subjectType)) == SQLITE_OK else {
            throw Failure.storage
        }
        if let type {
            guard sqlite3_bind_int64(stmt, 3, Int64(type)) == SQLITE_OK else {
                throw Failure.storage
            }
        }
        var results: [UserCollectionRecord] = []
        while true {
            let step = sqlite3_step(stmt)
            if step == SQLITE_DONE { break }
            guard step == SQLITE_ROW else { throw Failure.storage }
            results.append(Self.readUserCollectionRecord(stmt))
        }
        return results
    }

    func userCollection(accountId: Int, subjectId: Int) throws -> UserCollectionRecord? {
        try userCollections(accountId: accountId, subjectIds: [subjectId]).first
    }

    func userCollections(accountId: Int, subjectIds: [Int]) throws -> [UserCollectionRecord] {
        var uniqueIds: [Int] = []
        var seen = Set<Int>()
        for id in subjectIds where seen.insert(id).inserted {
            uniqueIds.append(id)
        }
        guard !uniqueIds.isEmpty else { return [] }
        let handle = try requireDB()
        var results: [UserCollectionRecord] = []
        var start = 0
        while start < uniqueIds.count {
            let end = min(start + collectionInChunkSize, uniqueIds.count)
            let slice = Array(uniqueIds[start..<end])
            let placeholders = slice.enumerated().map { "?\($0.offset + 2)" }.joined(separator: ",")
            let sql = """
                SELECT account_id, subject_id, subject_type, type, rate, tags_json,
                       ep_status, vol_status, comment, is_private, updated_at_ms, details_loaded
                FROM user_collections
                WHERE account_id = ?1 AND subject_id IN (\(placeholders));
                """
            let stmt = try Self.prepare(db: handle, sql: sql)
            defer { sqlite3_finalize(stmt) }
            guard sqlite3_bind_int64(stmt, 1, Int64(accountId)) == SQLITE_OK else {
                throw Failure.storage
            }
            for (idx, subjectId) in slice.enumerated() {
                guard sqlite3_bind_int64(stmt, Int32(idx + 2), Int64(subjectId)) == SQLITE_OK else {
                    throw Failure.storage
                }
            }
            while true {
                let step = sqlite3_step(stmt)
                if step == SQLITE_DONE { break }
                guard step == SQLITE_ROW else { throw Failure.storage }
                results.append(Self.readUserCollectionRecord(stmt))
            }
            start = end
        }
        return results
    }

    func upsertUserCollection(_ record: UserCollectionRecord) throws {
        try upsertUserCollections([record])
    }

    func saveCollectionWithActivity(_ record: UserCollectionRecord, at millis: Int64) throws {
        try inTransaction { database in
            try database.upsertUserCollection(record)
            try database.recordProgressActivity(accountId: record.accountId, at: millis)
        }
    }

    func upsertUserCollections(_ records: [UserCollectionRecord]) throws {
        guard !records.isEmpty else { return }
        let handle = try requireDB()
        let sql = """
            INSERT INTO user_collections (
                account_id, subject_id, subject_type, type, rate, tags_json,
                ep_status, vol_status, comment, is_private, updated_at_ms, details_loaded
            ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12)
            ON CONFLICT(account_id, subject_id) DO UPDATE SET
                subject_type = excluded.subject_type,
                type = excluded.type,
                rate = excluded.rate,
                tags_json = excluded.tags_json,
                ep_status = excluded.ep_status,
                vol_status = excluded.vol_status,
                comment = excluded.comment,
                is_private = excluded.is_private,
                updated_at_ms = excluded.updated_at_ms,
                details_loaded = excluded.details_loaded;
            """
        let stmt = try Self.prepare(db: handle, sql: sql)
        defer { sqlite3_finalize(stmt) }
        for record in records {
            sqlite3_reset(stmt)
            sqlite3_clear_bindings(stmt)
            guard sqlite3_bind_int64(stmt, 1, Int64(record.accountId)) == SQLITE_OK,
                  sqlite3_bind_int64(stmt, 2, Int64(record.subjectId)) == SQLITE_OK,
                  sqlite3_bind_int64(stmt, 3, Int64(record.subjectType)) == SQLITE_OK,
                  sqlite3_bind_int64(stmt, 4, Int64(record.type)) == SQLITE_OK,
                  sqlite3_bind_int64(stmt, 5, Int64(record.rate)) == SQLITE_OK else {
                throw Failure.storage
            }
            try Self.bindText(stmt, index: 6, value: record.tagsJson)
            guard sqlite3_bind_int64(stmt, 7, Int64(record.epStatus)) == SQLITE_OK,
                  sqlite3_bind_int64(stmt, 8, Int64(record.volStatus)) == SQLITE_OK else {
                throw Failure.storage
            }
            try Self.bindText(stmt, index: 9, value: record.comment)
            guard sqlite3_bind_int64(stmt, 10, record.isPrivate ? 1 : 0) == SQLITE_OK,
                  sqlite3_bind_int64(stmt, 11, record.updatedAtMillis) == SQLITE_OK,
                  sqlite3_bind_int64(stmt, 12, record.detailsLoaded ? 1 : 0) == SQLITE_OK,
                  sqlite3_step(stmt) == SQLITE_DONE else {
                throw Failure.storage
            }
        }
    }

    /// 原子替换指定分区（`accountId × subjectType × optional type`）的收藏快照，同时合并条目摘要。
    func replaceUserCollectionPartition(
        accountId: Int,
        subjectType: Int,
        type: Int?,
        records: [UserCollectionRecord],
        subjectSnapshots: [SubjectSnapshot],
        syncedAtMillis: Int64? = nil
    ) throws {
        try inTransaction { database in
            if let syncedAtMillis {
                try database.recordProgressActivity(accountId: accountId, at: syncedAtMillis)
            }
            if !subjectSnapshots.isEmpty {
                _ = try database.mergeSubjects(subjectSnapshots)
            }
            let handle = try database.requireDB()
            let deleteSQL: String
            if type != nil {
                deleteSQL = "DELETE FROM user_collections WHERE account_id = ?1 AND subject_type = ?2 AND type = ?3;"
            } else {
                deleteSQL = "DELETE FROM user_collections WHERE account_id = ?1 AND subject_type = ?2;"
            }
            let stmt = try Self.prepare(db: handle, sql: deleteSQL)
            defer { sqlite3_finalize(stmt) }
            guard sqlite3_bind_int64(stmt, 1, Int64(accountId)) == SQLITE_OK,
                  sqlite3_bind_int64(stmt, 2, Int64(subjectType)) == SQLITE_OK else {
                throw Failure.storage
            }
            if let type {
                guard sqlite3_bind_int64(stmt, 3, Int64(type)) == SQLITE_OK else {
                    throw Failure.storage
                }
            }
            guard sqlite3_step(stmt) == SQLITE_DONE else {
                throw Failure.storage
            }
            try database.upsertUserCollections(records)
        }
    }

    func deleteUserCollectionAndWatchStates(accountId: Int, subjectId: Int, at millis: Int64) throws {
        try inTransaction { database in
            try database.recordProgressActivity(accountId: accountId, at: millis)
            let handle = try database.requireDB()
            let delCollection = try Self.prepare(
                db: handle,
                sql: "DELETE FROM user_collections WHERE account_id = ?1 AND subject_id = ?2;"
            )
            defer { sqlite3_finalize(delCollection) }
            guard sqlite3_bind_int64(delCollection, 1, Int64(accountId)) == SQLITE_OK,
                  sqlite3_bind_int64(delCollection, 2, Int64(subjectId)) == SQLITE_OK,
                  sqlite3_step(delCollection) == SQLITE_DONE else {
                throw Failure.storage
            }

            let delStates = try Self.prepare(
                db: handle,
                sql: "DELETE FROM episode_watch_states WHERE account_id = ?1 AND subject_id = ?2;"
            )
            defer { sqlite3_finalize(delStates) }
            guard sqlite3_bind_int64(delStates, 1, Int64(accountId)) == SQLITE_OK,
                  sqlite3_bind_int64(delStates, 2, Int64(subjectId)) == SQLITE_OK,
                  sqlite3_step(delStates) == SQLITE_DONE else {
                throw Failure.storage
            }
        }
    }

    // MARK: - Episodes

    func cachedEpisodes(subjectId: Int) throws -> CachedEpisodesPage? {
        let handle = try requireDB()
        let metaStmt = try Self.prepare(
            db: handle,
            sql: "SELECT fetched_at_ms FROM episodes_meta WHERE subject_id = ?1;"
        )
        defer { sqlite3_finalize(metaStmt) }
        guard sqlite3_bind_int64(metaStmt, 1, Int64(subjectId)) == SQLITE_OK else {
            throw Failure.storage
        }
        let metaStep = sqlite3_step(metaStmt)
        if metaStep == SQLITE_DONE {
            return nil
        }
        guard metaStep == SQLITE_ROW else {
            throw Failure.storage
        }
        let fetchedAt = sqlite3_column_int64(metaStmt, 0)

        let epStmt = try Self.prepare(
            db: handle,
            sql: """
                SELECT id, subject_id, type, name, name_cn, sort, ep, airdate, comment,
                       desc_text, disc, duration, duration_seconds
                FROM episodes
                WHERE subject_id = ?1
                ORDER BY sort ASC, id ASC;
                """
        )
        defer { sqlite3_finalize(epStmt) }
        guard sqlite3_bind_int64(epStmt, 1, Int64(subjectId)) == SQLITE_OK else {
            throw Failure.storage
        }
        var items: [EpisodeBo] = []
        while true {
            let step = sqlite3_step(epStmt)
            if step == SQLITE_DONE { break }
            guard step == SQLITE_ROW else { throw Failure.storage }
            let epValue: Double? = sqlite3_column_type(epStmt, 6) == SQLITE_NULL
                ? nil
                : sqlite3_column_double(epStmt, 6)
            items.append(
                EpisodeBo(
                    id: Int(sqlite3_column_int64(epStmt, 0)),
                    subjectId: Int(sqlite3_column_int64(epStmt, 1)),
                    type: Int(sqlite3_column_int64(epStmt, 2)),
                    name: Self.readText(epStmt, column: 3) ?? "",
                    nameCn: Self.readText(epStmt, column: 4) ?? "",
                    sort: sqlite3_column_double(epStmt, 5),
                    ep: epValue,
                    airdate: Self.readText(epStmt, column: 7) ?? "",
                    comment: Int(sqlite3_column_int64(epStmt, 8)),
                    desc: Self.readText(epStmt, column: 9) ?? "",
                    disc: Int(sqlite3_column_int64(epStmt, 10)),
                    duration: Self.readText(epStmt, column: 11) ?? "",
                    durationSeconds: Int(sqlite3_column_int64(epStmt, 12))
                )
            )
        }
        return CachedEpisodesPage(episodes: items, fetchedAtMillis: fetchedAt)
    }

    func replaceEpisodes(
        subjectId: Int,
        episodes: [EpisodeBo],
        fetchedAtMillis: Int64
    ) throws {
        try inTransaction { database in
            try database.replaceEpisodesUnlocked(
                subjectId: subjectId,
                episodes: episodes,
                fetchedAtMillis: fetchedAtMillis
            )
        }
    }

    // MARK: - Episode Watch States

    func episodeWatchStates(accountId: Int, subjectId: Int) throws -> [EpisodeWatchStateRecord] {
        let handle = try requireDB()
        let stmt = try Self.prepare(
            db: handle,
            sql: """
                SELECT account_id, subject_id, episode_id, status, updated_at_ms
                FROM episode_watch_states
                WHERE account_id = ?1 AND subject_id = ?2;
                """
        )
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_bind_int64(stmt, 1, Int64(accountId)) == SQLITE_OK,
              sqlite3_bind_int64(stmt, 2, Int64(subjectId)) == SQLITE_OK else {
            throw Failure.storage
        }
        var results: [EpisodeWatchStateRecord] = []
        while true {
            let step = sqlite3_step(stmt)
            if step == SQLITE_DONE { break }
            guard step == SQLITE_ROW else { throw Failure.storage }
            results.append(
                EpisodeWatchStateRecord(
                    accountId: Int(sqlite3_column_int64(stmt, 0)),
                    subjectId: Int(sqlite3_column_int64(stmt, 1)),
                    episodeId: Int(sqlite3_column_int64(stmt, 2)),
                    status: Int(sqlite3_column_int64(stmt, 3)),
                    updatedAtMillis: sqlite3_column_int64(stmt, 4)
                )
            )
        }
        return results
    }

    /// 统计指定账号在 `sinceMillis` 及之后标记为「看过」的正片/单集条数（供锁屏小组件容量环使用）。
    func watchedEpisodeCountSince(accountId: Int, sinceMillis: Int64) throws -> Int {
        let handle = try requireDB()
        let stmt = try Self.prepare(
            db: handle,
            sql: """
                SELECT COUNT(*)
                FROM episode_watch_states
                WHERE account_id = ?1 AND status = ?2 AND updated_at_ms >= ?3;
                """
        )
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_bind_int64(stmt, 1, Int64(accountId)) == SQLITE_OK,
              sqlite3_bind_int64(stmt, 2, Int64(EpisodeStatus.done.rawValue)) == SQLITE_OK,
              sqlite3_bind_int64(stmt, 3, sinceMillis) == SQLITE_OK else {
            throw Failure.storage
        }
        guard sqlite3_step(stmt) == SQLITE_ROW else {
            throw Failure.storage
        }
        return Int(sqlite3_column_int64(stmt, 0))
    }

    func replaceEpisodeWatchStates(
        accountId: Int,
        subjectId: Int,
        records: [EpisodeWatchStateRecord],
        syncedAtMillis: Int64? = nil
    ) throws {
        try inTransaction { database in
            if let syncedAtMillis {
                try database.recordProgressActivity(accountId: accountId, at: syncedAtMillis)
            }
            try database.replaceEpisodeWatchStatesUnlocked(
                accountId: accountId,
                subjectId: subjectId,
                records: records
            )
        }
    }

    /// 单事务同步写入某作品的章节与逐集状态（用于完整逐集历史拉取）。
    func replaceEpisodeHistory(
        accountId: Int,
        subjectId: Int,
        episodes: [EpisodeBo],
        watchStates: [EpisodeWatchStateRecord]?,
        fetchedAtMillis: Int64
    ) throws {
        try inTransaction { database in
            if let watchStates {
                try database.recordProgressActivity(accountId: accountId, at: fetchedAtMillis)
                try database.replaceEpisodeWatchStatesUnlocked(
                    accountId: accountId,
                    subjectId: subjectId,
                    records: watchStates
                )
            }
            try database.replaceEpisodesUnlocked(
                subjectId: subjectId,
                episodes: episodes,
                fetchedAtMillis: fetchedAtMillis
            )
        }
    }

    /// 写穿逐集变更并在同一事务更新对应收藏行的 `ep_status`（绝不删除未列出的特别篇记录）。
    func upsertWatchStatesAndSyncCount(
        accountId: Int,
        subjectId: Int,
        target: [Int: EpisodeStatus],
        nowMillis: Int64,
        updatedAtMillisByEpisode: [Int: Int64] = [:]
    ) throws {
        try inTransaction { database in
            try database.recordProgressActivity(accountId: accountId, at: nowMillis)
            let existing = try database.episodeWatchStates(accountId: accountId, subjectId: subjectId)
            let existingByEp = Dictionary(uniqueKeysWithValues: existing.map { ($0.episodeId, $0) })
            let changed = target.compactMap { episodeId, status -> EpisodeWatchStateRecord? in
                let explicitTimestamp = updatedAtMillisByEpisode[episodeId]
                let desiredUpdatedAt = explicitTimestamp ?? nowMillis
                if let current = existingByEp[episodeId],
                   current.status == status.rawValue,
                   (explicitTimestamp == nil || current.updatedAtMillis == desiredUpdatedAt) {
                    return nil
                }
                return EpisodeWatchStateRecord(
                    accountId: accountId,
                    subjectId: subjectId,
                    episodeId: episodeId,
                    status: status.rawValue,
                    updatedAtMillis: desiredUpdatedAt
                )
            }
            if !changed.isEmpty {
                try database.upsertEpisodeWatchStatesUnlocked(changed)
            }

            var mergedStates: [Int: EpisodeStatus] = [:]
            for row in existing {
                mergedStates[row.episodeId] = EpisodeStatus.from(row.status) ?? EpisodeStatus.none
            }
            for (episodeId, status) in target {
                mergedStates[episodeId] = status
            }
            let watchedCount = EpisodeTracking.watchedRecordCount(mergedStates.values)
            try database.syncCollectionWatchedCountUnlocked(
                accountId: accountId,
                subjectId: subjectId,
                watchedCount: watchedCount,
                updatedAtMillis: nowMillis
            )
        }
    }

    // MARK: - Calendar

    func calendarItems() throws -> [CalendarItemRecord] {
        let handle = try requireDB()
        let stmt = try Self.prepare(
            db: handle,
            sql: """
                SELECT weekday, position, subject_id, name, name_cn, image_large, watchers, updated_at_ms, nsfw
                FROM calendar_items
                ORDER BY weekday ASC, position ASC;
                """
        )
        defer { sqlite3_finalize(stmt) }
        var rows: [CalendarItemRecord] = []
        while true {
            let step = sqlite3_step(stmt)
            if step == SQLITE_DONE { break }
            guard step == SQLITE_ROW else { throw Failure.storage }
            rows.append(
                CalendarItemRecord(
                    weekday: Int(sqlite3_column_int64(stmt, 0)),
                    position: Int(sqlite3_column_int64(stmt, 1)),
                    subjectId: Int(sqlite3_column_int64(stmt, 2)),
                    name: Self.readText(stmt, column: 3) ?? "",
                    nameCn: Self.readText(stmt, column: 4) ?? "",
                    imageLarge: Self.readText(stmt, column: 5),
                    watchers: Int(sqlite3_column_int64(stmt, 6)),
                    updatedAtMillis: sqlite3_column_int64(stmt, 7),
                    nsfw: sqlite3_column_int64(stmt, 8) != 0
                )
            )
        }
        return rows
    }

    func replaceCalendarItems(_ records: [CalendarItemRecord]) throws {
        try inTransaction { database in
            let handle = try database.requireDB()
            try Self.execute(db: handle, sql: "DELETE FROM calendar_items;")
            let stmt = try Self.prepare(
                db: handle,
                sql: """
                    INSERT INTO calendar_items (
                        weekday, position, subject_id, name, name_cn, image_large, watchers, updated_at_ms, nsfw
                    ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9);
                    """
            )
            defer { sqlite3_finalize(stmt) }
            for record in records {
                sqlite3_reset(stmt)
                sqlite3_clear_bindings(stmt)
                guard sqlite3_bind_int64(stmt, 1, Int64(record.weekday)) == SQLITE_OK,
                      sqlite3_bind_int64(stmt, 2, Int64(record.position)) == SQLITE_OK,
                      sqlite3_bind_int64(stmt, 3, Int64(record.subjectId)) == SQLITE_OK else {
                    throw Failure.storage
                }
                try Self.bindText(stmt, index: 4, value: record.name)
                try Self.bindText(stmt, index: 5, value: record.nameCn)
                try Self.bindNullableText(stmt, index: 6, value: record.imageLarge)
                guard sqlite3_bind_int64(stmt, 7, Int64(record.watchers)) == SQLITE_OK,
                      sqlite3_bind_int64(stmt, 8, record.updatedAtMillis) == SQLITE_OK,
                      sqlite3_bind_int64(stmt, 9, record.nsfw ? 1 : 0) == SQLITE_OK,
                      sqlite3_step(stmt) == SQLITE_DONE else {
                    throw Failure.storage
                }
            }
        }
    }

    // MARK: - Airing Times

    func airingBroadcastStarts() throws -> [Int: Int64] {
        let handle = try requireDB()
        let stmt = try Self.prepare(
            db: handle,
            sql: "SELECT subject_id, broadcast_start_ms FROM airing_times;"
        )
        defer { sqlite3_finalize(stmt) }
        var map: [Int: Int64] = [:]
        while true {
            let step = sqlite3_step(stmt)
            if step == SQLITE_DONE { break }
            guard step == SQLITE_ROW else { throw Failure.storage }
            map[Int(sqlite3_column_int64(stmt, 0))] = sqlite3_column_int64(stmt, 1)
        }
        return map
    }

    func airingTimeMeta() throws -> AiringTimeMetaRecord? {
        let handle = try requireDB()
        let stmt = try Self.prepare(
            db: handle,
            sql: "SELECT refreshed_at_ms, attempted_at_ms, etag FROM airing_time_meta WHERE singleton_id = 1;"
        )
        defer { sqlite3_finalize(stmt) }
        let step = sqlite3_step(stmt)
        if step == SQLITE_DONE { return nil }
        guard step == SQLITE_ROW else { throw Failure.storage }
        return AiringTimeMetaRecord(
            refreshedAtMillis: sqlite3_column_int64(stmt, 0),
            attemptedAtMillis: sqlite3_column_int64(stmt, 1),
            etag: Self.readText(stmt, column: 2)
        )
    }

    func upsertAiringTimeMeta(_ meta: AiringTimeMetaRecord) throws {
        let handle = try requireDB()
        let stmt = try Self.prepare(
            db: handle,
            sql: """
                INSERT INTO airing_time_meta (singleton_id, refreshed_at_ms, attempted_at_ms, etag)
                VALUES (1, ?1, ?2, ?3)
                ON CONFLICT(singleton_id) DO UPDATE SET
                    refreshed_at_ms = excluded.refreshed_at_ms,
                    attempted_at_ms = excluded.attempted_at_ms,
                    etag = excluded.etag;
                """
        )
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_bind_int64(stmt, 1, meta.refreshedAtMillis) == SQLITE_OK,
              sqlite3_bind_int64(stmt, 2, meta.attemptedAtMillis) == SQLITE_OK else {
            throw Failure.storage
        }
        try Self.bindNullableText(stmt, index: 3, value: meta.etag)
        guard sqlite3_step(stmt) == SQLITE_DONE else {
            throw Failure.storage
        }
    }

    func replaceAiringTimes(
        _ starts: [Int: Int64],
        meta: AiringTimeMetaRecord
    ) throws {
        try inTransaction { database in
            let handle = try database.requireDB()
            try Self.execute(db: handle, sql: "DELETE FROM airing_times;")
            let stmt = try Self.prepare(
                db: handle,
                sql: "INSERT INTO airing_times (subject_id, broadcast_start_ms) VALUES (?1, ?2);"
            )
            defer { sqlite3_finalize(stmt) }
            for (subjectId, broadcastStart) in starts {
                sqlite3_reset(stmt)
                sqlite3_clear_bindings(stmt)
                guard sqlite3_bind_int64(stmt, 1, Int64(subjectId)) == SQLITE_OK,
                      sqlite3_bind_int64(stmt, 2, broadcastStart) == SQLITE_OK,
                      sqlite3_step(stmt) == SQLITE_DONE else {
                    throw Failure.storage
                }
            }
            try database.upsertAiringTimeMeta(meta)
        }
    }

    // MARK: - Private Unlocked Helpers

    private func replaceEpisodesUnlocked(
        subjectId: Int,
        episodes: [EpisodeBo],
        fetchedAtMillis: Int64
    ) throws {
        let handle = try requireDB()
        let deleteStmt = try Self.prepare(db: handle, sql: "DELETE FROM episodes WHERE subject_id = ?1;")
        defer { sqlite3_finalize(deleteStmt) }
        guard sqlite3_bind_int64(deleteStmt, 1, Int64(subjectId)) == SQLITE_OK,
              sqlite3_step(deleteStmt) == SQLITE_DONE else {
            throw Failure.storage
        }

        let insertStmt = try Self.prepare(
            db: handle,
            sql: """
                INSERT INTO episodes (
                    id, subject_id, type, name, name_cn, sort, ep, airdate, comment,
                    desc_text, disc, duration, duration_seconds, updated_at_ms
                ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14)
                ON CONFLICT(id) DO UPDATE SET
                    subject_id = excluded.subject_id,
                    type = excluded.type,
                    name = excluded.name,
                    name_cn = excluded.name_cn,
                    sort = excluded.sort,
                    ep = excluded.ep,
                    airdate = excluded.airdate,
                    comment = excluded.comment,
                    desc_text = excluded.desc_text,
                    disc = excluded.disc,
                    duration = excluded.duration,
                    duration_seconds = excluded.duration_seconds,
                    updated_at_ms = excluded.updated_at_ms;
                """
        )
        defer { sqlite3_finalize(insertStmt) }
        for ep in episodes {
            sqlite3_reset(insertStmt)
            sqlite3_clear_bindings(insertStmt)
            guard sqlite3_bind_int64(insertStmt, 1, Int64(ep.id)) == SQLITE_OK,
                  sqlite3_bind_int64(insertStmt, 2, Int64(subjectId)) == SQLITE_OK,
                  sqlite3_bind_int64(insertStmt, 3, Int64(ep.type)) == SQLITE_OK else {
                throw Failure.storage
            }
            try Self.bindText(insertStmt, index: 4, value: ep.name)
            try Self.bindText(insertStmt, index: 5, value: ep.nameCn)
            guard sqlite3_bind_double(insertStmt, 6, ep.sort) == SQLITE_OK else {
                throw Failure.storage
            }
            if let epNumber = ep.ep {
                guard sqlite3_bind_double(insertStmt, 7, epNumber) == SQLITE_OK else {
                    throw Failure.storage
                }
            } else if sqlite3_bind_null(insertStmt, 7) != SQLITE_OK {
                throw Failure.storage
            }
            try Self.bindText(insertStmt, index: 8, value: ep.airdate)
            guard sqlite3_bind_int64(insertStmt, 9, Int64(ep.comment)) == SQLITE_OK else {
                throw Failure.storage
            }
            try Self.bindText(insertStmt, index: 10, value: ep.desc)
            guard sqlite3_bind_int64(insertStmt, 11, Int64(ep.disc)) == SQLITE_OK else {
                throw Failure.storage
            }
            try Self.bindText(insertStmt, index: 12, value: ep.duration)
            guard sqlite3_bind_int64(insertStmt, 13, Int64(ep.durationSeconds)) == SQLITE_OK,
                  sqlite3_bind_int64(insertStmt, 14, fetchedAtMillis) == SQLITE_OK,
                  sqlite3_step(insertStmt) == SQLITE_DONE else {
                throw Failure.storage
            }
        }

        let metaStmt = try Self.prepare(
            db: handle,
            sql: """
                INSERT INTO episodes_meta (subject_id, fetched_at_ms)
                VALUES (?1, ?2)
                ON CONFLICT(subject_id) DO UPDATE SET fetched_at_ms = excluded.fetched_at_ms;
                """
        )
        defer { sqlite3_finalize(metaStmt) }
        guard sqlite3_bind_int64(metaStmt, 1, Int64(subjectId)) == SQLITE_OK,
              sqlite3_bind_int64(metaStmt, 2, fetchedAtMillis) == SQLITE_OK,
              sqlite3_step(metaStmt) == SQLITE_DONE else {
            throw Failure.storage
        }
    }

    private func replaceEpisodeWatchStatesUnlocked(
        accountId: Int,
        subjectId: Int,
        records: [EpisodeWatchStateRecord]
    ) throws {
        let handle = try requireDB()
        let delStmt = try Self.prepare(
            db: handle,
            sql: "DELETE FROM episode_watch_states WHERE account_id = ?1 AND subject_id = ?2;"
        )
        defer { sqlite3_finalize(delStmt) }
        guard sqlite3_bind_int64(delStmt, 1, Int64(accountId)) == SQLITE_OK,
              sqlite3_bind_int64(delStmt, 2, Int64(subjectId)) == SQLITE_OK,
              sqlite3_step(delStmt) == SQLITE_DONE else {
            throw Failure.storage
        }
        try upsertEpisodeWatchStatesUnlocked(records)
    }

    private func syncCollectionWatchedCountUnlocked(
        accountId: Int,
        subjectId: Int,
        watchedCount: Int,
        updatedAtMillis: Int64?
    ) throws {
        if let collection = try userCollection(accountId: accountId, subjectId: subjectId),
           collection.epStatus != watchedCount {
            try upsertUserCollection(
                UserCollectionRecord(
                    accountId: collection.accountId,
                    subjectId: collection.subjectId,
                    subjectType: collection.subjectType,
                    type: collection.type,
                    rate: collection.rate,
                    tagsJson: collection.tagsJson,
                    epStatus: watchedCount,
                    volStatus: collection.volStatus,
                    comment: collection.comment,
                    isPrivate: collection.isPrivate,
                    updatedAtMillis: updatedAtMillis ?? collection.updatedAtMillis,
                    detailsLoaded: collection.detailsLoaded
                )
            )
        }
    }

    private func upsertEpisodeWatchStatesUnlocked(_ records: [EpisodeWatchStateRecord]) throws {
        guard !records.isEmpty else { return }
        let handle = try requireDB()
        let stmt = try Self.prepare(
            db: handle,
            sql: """
                INSERT INTO episode_watch_states (
                    account_id, subject_id, episode_id, status, updated_at_ms
                ) VALUES (?1, ?2, ?3, ?4, ?5)
                ON CONFLICT(account_id, episode_id) DO UPDATE SET
                    subject_id = excluded.subject_id,
                    status = excluded.status,
                    updated_at_ms = excluded.updated_at_ms;
                """
        )
        defer { sqlite3_finalize(stmt) }
        for row in records {
            sqlite3_reset(stmt)
            sqlite3_clear_bindings(stmt)
            guard sqlite3_bind_int64(stmt, 1, Int64(row.accountId)) == SQLITE_OK,
                  sqlite3_bind_int64(stmt, 2, Int64(row.subjectId)) == SQLITE_OK,
                  sqlite3_bind_int64(stmt, 3, Int64(row.episodeId)) == SQLITE_OK,
                  sqlite3_bind_int64(stmt, 4, Int64(row.status)) == SQLITE_OK,
                  sqlite3_bind_int64(stmt, 5, row.updatedAtMillis) == SQLITE_OK,
                  sqlite3_step(stmt) == SQLITE_DONE else {
                throw Failure.storage
            }
        }
    }

    private static func readUserCollectionRecord(_ stmt: OpaquePointer) -> UserCollectionRecord {
        UserCollectionRecord(
            accountId: Int(sqlite3_column_int64(stmt, 0)),
            subjectId: Int(sqlite3_column_int64(stmt, 1)),
            subjectType: Int(sqlite3_column_int64(stmt, 2)),
            type: Int(sqlite3_column_int64(stmt, 3)),
            rate: Int(sqlite3_column_int64(stmt, 4)),
            tagsJson: readText(stmt, column: 5) ?? "[]",
            epStatus: Int(sqlite3_column_int64(stmt, 6)),
            volStatus: Int(sqlite3_column_int64(stmt, 7)),
            comment: readText(stmt, column: 8) ?? "",
            isPrivate: sqlite3_column_int64(stmt, 9) != 0,
            updatedAtMillis: sqlite3_column_int64(stmt, 10),
            detailsLoaded: sqlite3_column_int64(stmt, 11) != 0
        )
    }
}
