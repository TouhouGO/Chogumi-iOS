import ChogumiModel
import Foundation
import SQLite3

/// 条目详情页独立缓存的子模块标识。
public enum SubjectSectionKey: String, Sendable, Equatable, Hashable, CaseIterable {
    case relations = "RELATIONS"
    case characters = "CHARACTERS"
    case persons = "PERSONS"
    case ratingSplit = "RATING_SPLIT"
    case recs = "RECS"
    case recentCollects = "RECENT_COLLECTS"
}

/// 生涯阵容统计共用的条目子模块。
public let lineupSectionKeys: [SubjectSectionKey] = [.characters, .persons]

/// `subject_sections` 持久化行模型：正文变更时刻（`updatedAtMillis`）与 SWR 新鲜度时刻（`fetchedAtMillis`）独立保存。
public struct SubjectSectionRecord: Sendable, Equatable {
    public let subjectId: Int
    public let section: SubjectSectionKey
    public let viewerId: Int
    public let json: String
    public let updatedAtMillis: Int64
    public let fetchedAtMillis: Int64

    public init(
        subjectId: Int,
        section: SubjectSectionKey,
        viewerId: Int,
        json: String,
        updatedAtMillis: Int64,
        fetchedAtMillis: Int64
    ) {
        self.subjectId = subjectId
        self.section = section
        self.viewerId = viewerId
        self.json = json
        self.updatedAtMillis = updatedAtMillis
        self.fetchedAtMillis = fetchedAtMillis
    }
}

/// 条目子模块正文落库时刻摘要（供阵容缓存跳过未变化条目的 JSON 反序列化）。
public struct SubjectSectionStamp: Sendable, Equatable {
    public let subjectId: Int
    public let section: SubjectSectionKey
    public let updatedAtMillis: Int64

    public init(subjectId: Int, section: SubjectSectionKey, updatedAtMillis: Int64) {
        self.subjectId = subjectId
        self.section = section
        self.updatedAtMillis = updatedAtMillis
    }
}

/// `home_progress` 持久化行模型（按账户隔离）。
public struct HomeProgressRecord: Sendable, Equatable {
    public let accountId: Int
    public let subjectId: Int
    public let subjectType: Int
    public let epsJson: String
    public let updatedAtMillis: Int64

    public init(
        accountId: Int,
        subjectId: Int,
        subjectType: Int,
        epsJson: String = "[]",
        updatedAtMillis: Int64 = 0
    ) {
        self.accountId = accountId
        self.subjectId = subjectId
        self.subjectType = subjectType
        self.epsJson = epsJson
        self.updatedAtMillis = updatedAtMillis
    }
}

private let sectionAndHomeInChunkSize = 900

public extension CacheDatabase {
    // MARK: - Subject Sections

    func subjectSection(
        subjectId: Int,
        section: SubjectSectionKey,
        viewerId: Int
    ) throws -> SubjectSectionRecord? {
        let handle = try requireDB()
        let sql = """
            SELECT json, updated_at_ms, fetched_at_ms
            FROM subject_sections
            WHERE subject_id = ?1 AND section = ?2 AND viewer_id = ?3;
            """
        let stmt = try Self.prepare(db: handle, sql: sql)
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_bind_int64(stmt, 1, Int64(subjectId)) == SQLITE_OK else {
            throw Failure.storage
        }
        try Self.bindText(stmt, index: 2, value: section.rawValue)
        guard sqlite3_bind_int64(stmt, 3, Int64(viewerId)) == SQLITE_OK else {
            throw Failure.storage
        }
        let step = sqlite3_step(stmt)
        if step == SQLITE_DONE { return nil }
        guard step == SQLITE_ROW else { throw Failure.storage }
        return SubjectSectionRecord(
            subjectId: subjectId,
            section: section,
            viewerId: viewerId,
            json: Self.readText(stmt, column: 0) ?? "",
            updatedAtMillis: sqlite3_column_int64(stmt, 1),
            fetchedAtMillis: sqlite3_column_int64(stmt, 2)
        )
    }

    /// 写入子模块正文并推进 SWR 取回时刻：正文未变时保留原 `updated_at_ms`，仅更新 `fetched_at_ms`。
    func writeSubjectSection(
        subjectId: Int,
        section: SubjectSectionKey,
        viewerId: Int,
        json: String,
        nowMillis: Int64
    ) throws {
        try inTransaction { database in
            let existing = try database.subjectSection(subjectId: subjectId, section: section, viewerId: viewerId)
            let updatedAt = (existing?.json == json) ? (existing?.updatedAtMillis ?? nowMillis) : nowMillis
            let handle = try database.requireDB()
            let sql = """
                INSERT INTO subject_sections (subject_id, section, viewer_id, json, updated_at_ms, fetched_at_ms)
                VALUES (?1, ?2, ?3, ?4, ?5, ?6)
                ON CONFLICT(subject_id, section, viewer_id) DO UPDATE SET
                    json = excluded.json,
                    updated_at_ms = excluded.updated_at_ms,
                    fetched_at_ms = excluded.fetched_at_ms;
                """
            let stmt = try Self.prepare(db: handle, sql: sql)
            defer { sqlite3_finalize(stmt) }
            guard sqlite3_bind_int64(stmt, 1, Int64(subjectId)) == SQLITE_OK else {
                throw Failure.storage
            }
            try Self.bindText(stmt, index: 2, value: section.rawValue)
            guard sqlite3_bind_int64(stmt, 3, Int64(viewerId)) == SQLITE_OK else {
                throw Failure.storage
            }
            try Self.bindText(stmt, index: 4, value: json)
            guard sqlite3_bind_int64(stmt, 5, updatedAt) == SQLITE_OK,
                  sqlite3_bind_int64(stmt, 6, nowMillis) == SQLITE_OK,
                  sqlite3_step(stmt) == SQLITE_DONE else {
                throw Failure.storage
            }
        }
    }

    func subjectSectionStamps(
        subjectIds: [Int],
        sections: [SubjectSectionKey],
        viewerId: Int
    ) throws -> [SubjectSectionStamp] {
        var uniqueIds: [Int] = []
        var seen = Set<Int>()
        for id in subjectIds where seen.insert(id).inserted {
            uniqueIds.append(id)
        }
        guard !uniqueIds.isEmpty, !sections.isEmpty else { return [] }
        let handle = try requireDB()
        var results: [SubjectSectionStamp] = []
        let sectionPlaceholders = sections.enumerated().map { "?\($0.offset + 2)" }.joined(separator: ",")
        let idBaseIndex = sections.count + 2

        var start = 0
        while start < uniqueIds.count {
            let end = min(start + sectionAndHomeInChunkSize, uniqueIds.count)
            let slice = Array(uniqueIds[start..<end])
            let idPlaceholders = slice.enumerated().map { "?\($0.offset + idBaseIndex)" }.joined(separator: ",")
            let sql = """
                SELECT subject_id, section, updated_at_ms
                FROM subject_sections
                WHERE viewer_id = ?1
                  AND section IN (\(sectionPlaceholders))
                  AND subject_id IN (\(idPlaceholders));
                """
            let stmt = try Self.prepare(db: handle, sql: sql)
            defer { sqlite3_finalize(stmt) }
            guard sqlite3_bind_int64(stmt, 1, Int64(viewerId)) == SQLITE_OK else {
                throw Failure.storage
            }
            for (idx, section) in sections.enumerated() {
                try Self.bindText(stmt, index: Int32(idx + 2), value: section.rawValue)
            }
            for (idx, subjectId) in slice.enumerated() {
                guard sqlite3_bind_int64(stmt, Int32(idx + idBaseIndex), Int64(subjectId)) == SQLITE_OK else {
                    throw Failure.storage
                }
            }
            while true {
                let step = sqlite3_step(stmt)
                if step == SQLITE_DONE { break }
                guard step == SQLITE_ROW else { throw Failure.storage }
                let subjectId = Int(sqlite3_column_int64(stmt, 0))
                if let rawSection = Self.readText(stmt, column: 1),
                   let key = SubjectSectionKey(rawValue: rawSection) {
                    results.append(
                        SubjectSectionStamp(
                            subjectId: subjectId,
                            section: key,
                            updatedAtMillis: sqlite3_column_int64(stmt, 2)
                        )
                    )
                }
            }
            start = end
        }
        return results
    }

    // MARK: - Batch Episode & Watch State Queries

    func episodes(subjectIds: [Int]) throws -> [EpisodeBo] {
        var uniqueIds: [Int] = []
        var seen = Set<Int>()
        for id in subjectIds where seen.insert(id).inserted {
            uniqueIds.append(id)
        }
        guard !uniqueIds.isEmpty else { return [] }
        let handle = try requireDB()
        var results: [EpisodeBo] = []
        var start = 0
        while start < uniqueIds.count {
            let end = min(start + sectionAndHomeInChunkSize, uniqueIds.count)
            let slice = Array(uniqueIds[start..<end])
            let placeholders = slice.enumerated().map { "?\($0.offset + 1)" }.joined(separator: ",")
            let sql = """
                SELECT id, subject_id, type, name, name_cn, sort, ep, airdate, comment,
                       desc_text, disc, duration, duration_seconds
                FROM episodes
                WHERE subject_id IN (\(placeholders))
                ORDER BY subject_id ASC, sort ASC, id ASC;
                """
            let stmt = try Self.prepare(db: handle, sql: sql)
            defer { sqlite3_finalize(stmt) }
            for (idx, subjectId) in slice.enumerated() {
                guard sqlite3_bind_int64(stmt, Int32(idx + 1), Int64(subjectId)) == SQLITE_OK else {
                    throw Failure.storage
                }
            }
            while true {
                let step = sqlite3_step(stmt)
                if step == SQLITE_DONE { break }
                guard step == SQLITE_ROW else { throw Failure.storage }
                let epValue: Double? = sqlite3_column_type(stmt, 6) == SQLITE_NULL
                    ? nil
                    : sqlite3_column_double(stmt, 6)
                results.append(
                    EpisodeBo(
                        id: Int(sqlite3_column_int64(stmt, 0)),
                        subjectId: Int(sqlite3_column_int64(stmt, 1)),
                        type: Int(sqlite3_column_int64(stmt, 2)),
                        name: Self.readText(stmt, column: 3) ?? "",
                        nameCn: Self.readText(stmt, column: 4) ?? "",
                        sort: sqlite3_column_double(stmt, 5),
                        ep: epValue,
                        airdate: Self.readText(stmt, column: 7) ?? "",
                        comment: Int(sqlite3_column_int64(stmt, 8)),
                        desc: Self.readText(stmt, column: 9) ?? "",
                        disc: Int(sqlite3_column_int64(stmt, 10)),
                        duration: Self.readText(stmt, column: 11) ?? "",
                        durationSeconds: Int(sqlite3_column_int64(stmt, 12))
                    )
                )
            }
            start = end
        }
        return results
    }

    func episodesFetchedAt(subjectId: Int) throws -> Int64? {
        let handle = try requireDB()
        let stmt = try Self.prepare(
            db: handle,
            sql: "SELECT fetched_at_ms FROM episodes_meta WHERE subject_id = ?1;"
        )
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_bind_int64(stmt, 1, Int64(subjectId)) == SQLITE_OK else {
            throw Failure.storage
        }
        let step = sqlite3_step(stmt)
        if step == SQLITE_DONE { return nil }
        guard step == SQLITE_ROW else { throw Failure.storage }
        return sqlite3_column_int64(stmt, 0)
    }

    func episodesFetchedAt(subjectIds: [Int]) throws -> [Int: Int64] {
        var uniqueIds: [Int] = []
        var seen = Set<Int>()
        for id in subjectIds where seen.insert(id).inserted {
            uniqueIds.append(id)
        }
        guard !uniqueIds.isEmpty else { return [:] }
        let handle = try requireDB()
        var results: [Int: Int64] = [:]
        results.reserveCapacity(uniqueIds.count)
        var start = 0
        while start < uniqueIds.count {
            let end = min(start + sectionAndHomeInChunkSize, uniqueIds.count)
            let slice = Array(uniqueIds[start..<end])
            let placeholders = slice.enumerated().map { "?\($0.offset + 1)" }.joined(separator: ",")
            let sql = "SELECT subject_id, fetched_at_ms FROM episodes_meta WHERE subject_id IN (\(placeholders));"
            let stmt = try Self.prepare(db: handle, sql: sql)
            defer { sqlite3_finalize(stmt) }
            for (index, id) in slice.enumerated() {
                guard sqlite3_bind_int64(stmt, Int32(index + 1), Int64(id)) == SQLITE_OK else {
                    throw Failure.storage
                }
            }
            while true {
                let step = sqlite3_step(stmt)
                if step == SQLITE_DONE { break }
                guard step == SQLITE_ROW else { throw Failure.storage }
                let subjectId = Int(sqlite3_column_int64(stmt, 0))
                results[subjectId] = sqlite3_column_int64(stmt, 1)
            }
            start = end
        }
        return results
    }

    func episodeWatchStates(accountId: Int, subjectIds: [Int]) throws -> [EpisodeWatchStateRecord] {
        var uniqueIds: [Int] = []
        var seen = Set<Int>()
        for id in subjectIds where seen.insert(id).inserted {
            uniqueIds.append(id)
        }
        guard !uniqueIds.isEmpty else { return [] }
        let handle = try requireDB()
        var results: [EpisodeWatchStateRecord] = []
        var start = 0
        while start < uniqueIds.count {
            let end = min(start + sectionAndHomeInChunkSize, uniqueIds.count)
            let slice = Array(uniqueIds[start..<end])
            let placeholders = slice.enumerated().map { "?\($0.offset + 2)" }.joined(separator: ",")
            let sql = """
                SELECT account_id, subject_id, episode_id, status, updated_at_ms
                FROM episode_watch_states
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
            start = end
        }
        return results
    }

    // MARK: - Home Progress

    func homeProgress(accountId: Int) throws -> [HomeProgressRecord] {
        let handle = try requireDB()
        let sql = """
            SELECT account_id, subject_id, subject_type, eps_json, updated_at_ms
            FROM home_progress
            WHERE account_id = ?1
            ORDER BY updated_at_ms DESC, subject_id ASC;
            """
        let stmt = try Self.prepare(db: handle, sql: sql)
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_bind_int64(stmt, 1, Int64(accountId)) == SQLITE_OK else {
            throw Failure.storage
        }
        var rows: [HomeProgressRecord] = []
        while true {
            let step = sqlite3_step(stmt)
            if step == SQLITE_DONE { break }
            guard step == SQLITE_ROW else { throw Failure.storage }
            rows.append(
                HomeProgressRecord(
                    accountId: Int(sqlite3_column_int64(stmt, 0)),
                    subjectId: Int(sqlite3_column_int64(stmt, 1)),
                    subjectType: Int(sqlite3_column_int64(stmt, 2)),
                    epsJson: Self.readText(stmt, column: 3) ?? "[]",
                    updatedAtMillis: sqlite3_column_int64(stmt, 4)
                )
            )
        }
        return rows
    }

    func homeProgress(accountId: Int, subjectId: Int) throws -> HomeProgressRecord? {
        let handle = try requireDB()
        let sql = """
            SELECT account_id, subject_id, subject_type, eps_json, updated_at_ms
            FROM home_progress
            WHERE account_id = ?1 AND subject_id = ?2
            LIMIT 1;
            """
        let stmt = try Self.prepare(db: handle, sql: sql)
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_bind_int64(stmt, 1, Int64(accountId)) == SQLITE_OK,
              sqlite3_bind_int64(stmt, 2, Int64(subjectId)) == SQLITE_OK else {
            throw Failure.storage
        }
        let step = sqlite3_step(stmt)
        if step == SQLITE_DONE { return nil }
        guard step == SQLITE_ROW else { throw Failure.storage }
        return HomeProgressRecord(
            accountId: Int(sqlite3_column_int64(stmt, 0)),
            subjectId: Int(sqlite3_column_int64(stmt, 1)),
            subjectType: Int(sqlite3_column_int64(stmt, 2)),
            epsJson: Self.readText(stmt, column: 3) ?? "[]",
            updatedAtMillis: sqlite3_column_int64(stmt, 4)
        )
    }

    func homeProgressMeta(accountId: Int) throws -> Int64? {
        let handle = try requireDB()
        let stmt = try Self.prepare(
            db: handle,
            sql: "SELECT updated_at_ms FROM home_progress_meta WHERE account_id = ?1;"
        )
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_bind_int64(stmt, 1, Int64(accountId)) == SQLITE_OK else {
            throw Failure.storage
        }
        let step = sqlite3_step(stmt)
        if step == SQLITE_DONE { return nil }
        guard step == SQLITE_ROW else { throw Failure.storage }
        return sqlite3_column_int64(stmt, 0)
    }

    /// 首页 `/p1/home` 四表单事务落库：
    /// 1. 合并条目快照；
    /// 2. 写入非受保护条目的完整收藏行（`details_loaded = 1`）；
    /// 3. 灌入非受保护条目的 `eps[]` 逐集状态（不删窗口外记录）；
    /// 4. 仅在 `progressRows` 非空时原子替换 `home_progress` 的非受保护行并更新 `home_progress_meta`（保留受保护条目与空 `progress` 时的旧缓存）。
    func commitHomeSnapshot(
        accountId: Int,
        subjectSnapshots: [SubjectSnapshot],
        collectionRows: [UserCollectionRecord],
        watchStateRows: [EpisodeWatchStateRecord],
        progressRows: [HomeProgressRecord],
        protectedSubjectIds: Set<Int>,
        syncedAtMillis: Int64
    ) throws {
        try inTransaction { database in
            if !subjectSnapshots.isEmpty {
                _ = try database.mergeSubjects(subjectSnapshots)
            }
            let allowedCollections = collectionRows.filter { !protectedSubjectIds.contains($0.subjectId) }
            if !allowedCollections.isEmpty {
                try database.upsertUserCollections(allowedCollections)
            }
            let allowedWatchStates = watchStateRows.filter { !protectedSubjectIds.contains($0.subjectId) }
            if !allowedWatchStates.isEmpty {
                try database.upsertHomeWatchStatesLocked(allowedWatchStates)
            }
            if !progressRows.isEmpty {
                try database.replaceHomeProgressLocked(
                    accountId: accountId,
                    rows: progressRows,
                    protectedSubjectIds: protectedSubjectIds,
                    syncedAtMillis: syncedAtMillis
                )
            }
        }
    }

    private func upsertHomeWatchStatesLocked(_ records: [EpisodeWatchStateRecord]) throws {
        let handle = try requireDB()
        let sql = """
            INSERT INTO episode_watch_states (account_id, subject_id, episode_id, status, updated_at_ms)
            VALUES (?1, ?2, ?3, ?4, ?5)
            ON CONFLICT(account_id, episode_id) DO UPDATE SET
                subject_id = excluded.subject_id,
                status = excluded.status,
                updated_at_ms = excluded.updated_at_ms;
            """
        let stmt = try Self.prepare(db: handle, sql: sql)
        defer { sqlite3_finalize(stmt) }
        for record in records {
            sqlite3_reset(stmt)
            sqlite3_clear_bindings(stmt)
            guard sqlite3_bind_int64(stmt, 1, Int64(record.accountId)) == SQLITE_OK,
                  sqlite3_bind_int64(stmt, 2, Int64(record.subjectId)) == SQLITE_OK,
                  sqlite3_bind_int64(stmt, 3, Int64(record.episodeId)) == SQLITE_OK,
                  sqlite3_bind_int64(stmt, 4, Int64(record.status)) == SQLITE_OK,
                  sqlite3_bind_int64(stmt, 5, record.updatedAtMillis) == SQLITE_OK,
                  sqlite3_step(stmt) == SQLITE_DONE else {
                throw Failure.storage
            }
        }
    }

    private func replaceHomeProgressLocked(
        accountId: Int,
        rows: [HomeProgressRecord],
        protectedSubjectIds: Set<Int>,
        syncedAtMillis: Int64
    ) throws {
        let handle = try requireDB()
        if protectedSubjectIds.isEmpty {
            let delStmt = try Self.prepare(db: handle, sql: "DELETE FROM home_progress WHERE account_id = ?1;")
            defer { sqlite3_finalize(delStmt) }
            guard sqlite3_bind_int64(delStmt, 1, Int64(accountId)) == SQLITE_OK,
                  sqlite3_step(delStmt) == SQLITE_DONE else {
                throw Failure.storage
            }
        } else {
            let selectStmt = try Self.prepare(
                db: handle,
                sql: "SELECT subject_id FROM home_progress WHERE account_id = ?1;"
            )
            defer { sqlite3_finalize(selectStmt) }
            guard sqlite3_bind_int64(selectStmt, 1, Int64(accountId)) == SQLITE_OK else {
                throw Failure.storage
            }
            var removableIds: [Int] = []
            while true {
                let step = sqlite3_step(selectStmt)
                if step == SQLITE_DONE { break }
                guard step == SQLITE_ROW else { throw Failure.storage }
                let subjectId = Int(sqlite3_column_int64(selectStmt, 0))
                if !protectedSubjectIds.contains(subjectId) {
                    removableIds.append(subjectId)
                }
            }
            if !removableIds.isEmpty {
                let delOneStmt = try Self.prepare(
                    db: handle,
                    sql: "DELETE FROM home_progress WHERE account_id = ?1 AND subject_id = ?2;"
                )
                defer { sqlite3_finalize(delOneStmt) }
                for subjectId in removableIds {
                    sqlite3_reset(delOneStmt)
                    sqlite3_clear_bindings(delOneStmt)
                    guard sqlite3_bind_int64(delOneStmt, 1, Int64(accountId)) == SQLITE_OK,
                          sqlite3_bind_int64(delOneStmt, 2, Int64(subjectId)) == SQLITE_OK,
                          sqlite3_step(delOneStmt) == SQLITE_DONE else {
                        throw Failure.storage
                    }
                }
            }
        }

        let allowedRows = protectedSubjectIds.isEmpty
            ? rows
            : rows.filter { !protectedSubjectIds.contains($0.subjectId) }

        let insSQL = """
            INSERT INTO home_progress (account_id, subject_id, subject_type, eps_json, updated_at_ms)
            VALUES (?1, ?2, ?3, ?4, ?5)
            ON CONFLICT(account_id, subject_id) DO UPDATE SET
                subject_type = excluded.subject_type,
                eps_json = excluded.eps_json,
                updated_at_ms = excluded.updated_at_ms;
            """
        let insStmt = try Self.prepare(db: handle, sql: insSQL)
        defer { sqlite3_finalize(insStmt) }
        for row in allowedRows {
            sqlite3_reset(insStmt)
            sqlite3_clear_bindings(insStmt)
            guard sqlite3_bind_int64(insStmt, 1, Int64(row.accountId)) == SQLITE_OK,
                  sqlite3_bind_int64(insStmt, 2, Int64(row.subjectId)) == SQLITE_OK,
                  sqlite3_bind_int64(insStmt, 3, Int64(row.subjectType)) == SQLITE_OK else {
                throw Failure.storage
            }
            try Self.bindText(insStmt, index: 4, value: row.epsJson)
            guard sqlite3_bind_int64(insStmt, 5, row.updatedAtMillis) == SQLITE_OK,
                  sqlite3_step(insStmt) == SQLITE_DONE else {
                throw Failure.storage
            }
        }

        let metaSQL = """
            INSERT INTO home_progress_meta (account_id, updated_at_ms)
            VALUES (?1, ?2)
            ON CONFLICT(account_id) DO UPDATE SET updated_at_ms = excluded.updated_at_ms;
            """
        let metaStmt = try Self.prepare(db: handle, sql: metaSQL)
        defer { sqlite3_finalize(metaStmt) }
        guard sqlite3_bind_int64(metaStmt, 1, Int64(accountId)) == SQLITE_OK,
              sqlite3_bind_int64(metaStmt, 2, syncedAtMillis) == SQLITE_OK,
              sqlite3_step(metaStmt) == SQLITE_DONE else {
            throw Failure.storage
        }
    }
}
