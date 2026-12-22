import ChogumiModel
import Foundation
import SQLite3

/// `subject_sections` 淘汰判断键。
public struct SubjectSectionAgeKey: Sendable, Equatable, Hashable {
    public let subjectId: Int
    public let section: String
    public let viewerId: Int

    public init(subjectId: Int, section: String, viewerId: Int) {
        self.subjectId = subjectId
        self.section = section
        self.viewerId = viewerId
    }
}

/// `users` 淘汰判断键。
public struct UserAgeKey: Sendable, Equatable, Hashable {
    public let viewerId: Int
    public let id: Int

    public init(viewerId: Int, id: Int) {
        self.viewerId = viewerId
        self.id = id
    }
}

/// `(subjectId, accountId)` 收藏保护键。
public struct CollectedSubjectKey: Sendable, Equatable, Hashable {
    public let subjectId: Int
    public let accountId: Int

    public init(subjectId: Int, accountId: Int) {
        self.subjectId = subjectId
        self.accountId = accountId
    }
}

extension CacheDatabase {
    // MARK: - Stats Modules

    func statsModuleJSONRows() throws -> [String] {
        let handle = try requireDB()
        let stmt = try Self.prepare(
            db: handle,
            sql: "SELECT entry_json FROM stats_modules ORDER BY position ASC;"
        )
        defer { sqlite3_finalize(stmt) }
        var rows: [String] = []
        while true {
            let step = sqlite3_step(stmt)
            if step == SQLITE_DONE { break }
            guard step == SQLITE_ROW else { throw Failure.storage }
            if let text = Self.readText(stmt, column: 0) {
                rows.append(text)
            }
        }
        return rows
    }

    func replaceStatsModuleJSONRows(_ rows: [String]) throws {
        try inTransaction { database in
            let handle = try database.requireDB()
            try Self.execute(db: handle, sql: "DELETE FROM stats_modules;")
            guard !rows.isEmpty else { return }
            let stmt = try Self.prepare(
                db: handle,
                sql: "INSERT INTO stats_modules (position, entry_json) VALUES (?1, ?2);"
            )
            defer { sqlite3_finalize(stmt) }
            for (index, json) in rows.enumerated() {
                sqlite3_reset(stmt)
                sqlite3_clear_bindings(stmt)
                guard sqlite3_bind_int64(stmt, 1, Int64(index)) == SQLITE_OK else {
                    throw Failure.storage
                }
                try Self.bindText(stmt, index: 2, value: json)
                guard sqlite3_step(stmt) == SQLITE_DONE else {
                    throw Failure.storage
                }
            }
        }
    }

    // MARK: - Collections & Book Progress Queries

    func allUserCollections(accountId: Int) throws -> [UserCollectionRecord] {
        let handle = try requireDB()
        let stmt = try Self.prepare(
            db: handle,
            sql: """
                SELECT account_id, subject_id, subject_type, type, rate, tags_json,
                       ep_status, vol_status, comment, is_private, updated_at_ms, details_loaded
                FROM user_collections
                WHERE account_id = ?1
                ORDER BY updated_at_ms DESC, subject_id ASC;
                """
        )
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_bind_int64(stmt, 1, Int64(accountId)) == SQLITE_OK else {
            throw Failure.storage
        }
        var results: [UserCollectionRecord] = []
        while true {
            let step = sqlite3_step(stmt)
            if step == SQLITE_DONE { break }
            guard step == SQLITE_ROW else { throw Failure.storage }
            results.append(
                UserCollectionRecord(
                    accountId: Int(sqlite3_column_int64(stmt, 0)),
                    subjectId: Int(sqlite3_column_int64(stmt, 1)),
                    subjectType: Int(sqlite3_column_int64(stmt, 2)),
                    type: Int(sqlite3_column_int64(stmt, 3)),
                    rate: Int(sqlite3_column_int64(stmt, 4)),
                    tagsJson: Self.readText(stmt, column: 5) ?? "[]",
                    epStatus: Int(sqlite3_column_int64(stmt, 6)),
                    volStatus: Int(sqlite3_column_int64(stmt, 7)),
                    comment: Self.readText(stmt, column: 8) ?? "",
                    isPrivate: sqlite3_column_int(stmt, 9) != 0,
                    updatedAtMillis: sqlite3_column_int64(stmt, 10),
                    detailsLoaded: sqlite3_column_int(stmt, 11) != 0
                )
            )
        }
        return results
    }

    func allEpisodeWatchStates(accountId: Int) throws -> [EpisodeWatchStateRecord] {
        let handle = try requireDB()
        let stmt = try Self.prepare(
            db: handle,
            sql: """
                SELECT account_id, subject_id, episode_id, status, updated_at_ms
                FROM episode_watch_states
                WHERE account_id = ?1;
                """
        )
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_bind_int64(stmt, 1, Int64(accountId)) == SQLITE_OK else {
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

    /// 乐观写穿书籍收藏的话数 / 卷数进度（仅修改已有收藏行，不凭空伪造行）。
    func updateBookCollectionProgress(
        accountId: Int,
        subjectId: Int,
        epStatus: Int?,
        volStatus: Int?,
        nowMillis: Int64
    ) throws {
        try inTransaction { database in
            guard let existing = try database.userCollection(accountId: accountId, subjectId: subjectId) else {
                return
            }
            let nextEp = epStatus ?? existing.epStatus
            let nextVol = volStatus ?? existing.volStatus
            guard nextEp != existing.epStatus || nextVol != existing.volStatus else { return }
            try database.recordProgressActivity(accountId: accountId, at: nowMillis)
            try database.upsertUserCollection(
                UserCollectionRecord(
                    accountId: existing.accountId,
                    subjectId: existing.subjectId,
                    subjectType: existing.subjectType,
                    type: existing.type,
                    rate: existing.rate,
                    tagsJson: existing.tagsJson,
                    epStatus: nextEp,
                    volStatus: nextVol,
                    comment: existing.comment,
                    isPrivate: existing.isPrivate,
                    updatedAtMillis: nowMillis,
                    detailsLoaded: existing.detailsLoaded
                )
            )
        }
    }

    // MARK: - Cache Eviction Queries & Deletions

    func accountsWithProgressData() throws -> Set<Int> {
        let handle = try requireDB()
        let sql = """
            SELECT DISTINCT account_id FROM user_collections
            UNION
            SELECT DISTINCT account_id FROM episode_watch_states
            UNION
            SELECT DISTINCT account_id FROM home_progress
            UNION
            SELECT DISTINCT account_id FROM home_progress_meta
            UNION
            SELECT account_id FROM account_progress_activity;
            """
        let stmt = try Self.prepare(db: handle, sql: sql)
        defer { sqlite3_finalize(stmt) }
        var accounts = Set<Int>()
        while true {
            let step = sqlite3_step(stmt)
            if step == SQLITE_DONE { break }
            guard step == SQLITE_ROW else { throw Failure.storage }
            accounts.insert(Int(sqlite3_column_int64(stmt, 0)))
        }
        return accounts
    }

    // 服务器给出的条目更新时间可能远早于本机同步时间，单独记录本机活动。
    func recordProgressActivity(accountId: Int, at millis: Int64) throws {
        let stmt = try Self.prepare(db: requireDB(), sql: """
            INSERT INTO account_progress_activity (account_id, updated_at_ms) VALUES (?1, ?2)
            ON CONFLICT(account_id) DO UPDATE SET updated_at_ms = MAX(updated_at_ms, excluded.updated_at_ms);
            """)
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_bind_int64(stmt, 1, Int64(accountId)) == SQLITE_OK,
              sqlite3_bind_int64(stmt, 2, millis) == SQLITE_OK,
              sqlite3_step(stmt) == SQLITE_DONE else { throw Failure.storage }
    }

    // 老版本没有活动表，仍需保护已有的近期收藏和逐集记录。
    // 旧的服务端时间不能证明本机闲置。没有本机活动依据时只用近期记录保护缓存。
    private func progressTouches(since cutoff: Int64) throws -> [Int: Int64] {
        let stmt = try Self.prepare(db: requireDB(), sql: """
            SELECT account_id, MAX(updated_at_ms) FROM (
                SELECT account_id, updated_at_ms FROM account_progress_activity
                UNION ALL SELECT account_id, updated_at_ms FROM home_progress_meta
                UNION ALL SELECT account_id, MAX(updated_at_ms) AS updated_at_ms FROM home_progress WHERE updated_at_ms > ?1 GROUP BY account_id
                UNION ALL SELECT account_id, MAX(updated_at_ms) AS updated_at_ms FROM user_collections WHERE updated_at_ms > ?1 GROUP BY account_id
                UNION ALL SELECT account_id, MAX(updated_at_ms) AS updated_at_ms FROM episode_watch_states WHERE updated_at_ms > ?1 GROUP BY account_id
            ) GROUP BY account_id;
            """)
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_bind_int64(stmt, 1, cutoff) == SQLITE_OK else { throw Failure.storage }
        var result: [Int: Int64] = [:]
        while true {
            let step = sqlite3_step(stmt)
            if step == SQLITE_DONE { break }
            guard step == SQLITE_ROW else { throw Failure.storage }
            result[Int(sqlite3_column_int64(stmt, 0))] = sqlite3_column_int64(stmt, 1)
        }
        return result
    }

    func referencedSubjectIds() throws -> Set<Int> {
        let handle = try requireDB()
        let sql = """
            SELECT DISTINCT subject_id FROM user_collections
            UNION
            SELECT DISTINCT subject_id FROM home_progress
            UNION
            SELECT DISTINCT subject_id FROM calendar_items;
            """
        let stmt = try Self.prepare(db: handle, sql: sql)
        defer { sqlite3_finalize(stmt) }
        var ids = Set<Int>()
        while true {
            let step = sqlite3_step(stmt)
            if step == SQLITE_DONE { break }
            guard step == SQLITE_ROW else { throw Failure.storage }
            ids.insert(Int(sqlite3_column_int64(stmt, 0)))
        }
        return ids
    }

    func subjectAges() throws -> [CachedRowAge<Int>] {
        let handle = try requireDB()
        let stmt = try Self.prepare(
            db: handle,
            sql: "SELECT id, MAX(touched_at_ms, updated_at_ms) FROM subjects;"
        )
        defer { sqlite3_finalize(stmt) }
        var rows: [CachedRowAge<Int>] = []
        while true {
            let step = sqlite3_step(stmt)
            if step == SQLITE_DONE { break }
            guard step == SQLITE_ROW else { throw Failure.storage }
            rows.append(
                CachedRowAge(
                    key: Int(sqlite3_column_int64(stmt, 0)),
                    touchedAtMillis: sqlite3_column_int64(stmt, 1)
                )
            )
        }
        return rows
    }

    func collectedSubjectPairs() throws -> Set<CollectedSubjectKey> {
        let handle = try requireDB()
        let stmt = try Self.prepare(
            db: handle,
            sql: "SELECT subject_id, account_id FROM user_collections;"
        )
        defer { sqlite3_finalize(stmt) }
        var keys = Set<CollectedSubjectKey>()
        while true {
            let step = sqlite3_step(stmt)
            if step == SQLITE_DONE { break }
            guard step == SQLITE_ROW else { throw Failure.storage }
            keys.insert(
                CollectedSubjectKey(
                    subjectId: Int(sqlite3_column_int64(stmt, 0)),
                    accountId: Int(sqlite3_column_int64(stmt, 1))
                )
            )
        }
        return keys
    }

    func sectionAges() throws -> [CachedRowAge<SubjectSectionAgeKey>] {
        let handle = try requireDB()
        let stmt = try Self.prepare(
            db: handle,
            sql: "SELECT subject_id, section, viewer_id, MAX(updated_at_ms, fetched_at_ms) FROM subject_sections;"
        )
        defer { sqlite3_finalize(stmt) }
        var rows: [CachedRowAge<SubjectSectionAgeKey>] = []
        while true {
            let step = sqlite3_step(stmt)
            if step == SQLITE_DONE { break }
            guard step == SQLITE_ROW else { throw Failure.storage }
            let key = SubjectSectionAgeKey(
                subjectId: Int(sqlite3_column_int64(stmt, 0)),
                section: Self.readText(stmt, column: 1) ?? "",
                viewerId: Int(sqlite3_column_int64(stmt, 2))
            )
            rows.append(CachedRowAge(key: key, touchedAtMillis: sqlite3_column_int64(stmt, 3)))
        }
        return rows
    }

    func searchFirstPageAges() throws -> [CachedRowAge<String>] {
        let handle = try requireDB()
        let stmt = try Self.prepare(
            db: handle,
            sql: "SELECT cache_key, updated_at_ms FROM search_first_pages;"
        )
        defer { sqlite3_finalize(stmt) }
        var rows: [CachedRowAge<String>] = []
        while true {
            let step = sqlite3_step(stmt)
            if step == SQLITE_DONE { break }
            guard step == SQLITE_ROW else { throw Failure.storage }
            if let key = Self.readText(stmt, column: 0) {
                rows.append(CachedRowAge(key: key, touchedAtMillis: sqlite3_column_int64(stmt, 1)))
            }
        }
        return rows
    }

    func userAges() throws -> [CachedRowAge<UserAgeKey>] {
        let handle = try requireDB()
        let stmt = try Self.prepare(
            db: handle,
            sql: "SELECT viewer_id, id, updated_at_ms FROM users;"
        )
        defer { sqlite3_finalize(stmt) }
        var rows: [CachedRowAge<UserAgeKey>] = []
        while true {
            let step = sqlite3_step(stmt)
            if step == SQLITE_DONE { break }
            guard step == SQLITE_ROW else { throw Failure.storage }
            let key = UserAgeKey(
                viewerId: Int(sqlite3_column_int64(stmt, 0)),
                id: Int(sqlite3_column_int64(stmt, 1))
            )
            rows.append(CachedRowAge(key: key, touchedAtMillis: sqlite3_column_int64(stmt, 2)))
        }
        return rows
    }

    func runEvictionTransaction(
        currentAccountId: Int?,
        accounts: Set<Int>,
        syncedAtByAccount: [Int: Int64],
        nowMillis: Int64,
        accountMaxIdleMillis: Int64,
        subjectsPolicy: CacheEvictionPolicy,
        sectionsPolicy: CacheEvictionPolicy,
        searchFirstPagesPolicy: CacheEvictionPolicy,
        usersPolicy: CacheEvictionPolicy
    ) throws {
        try inTransaction { db in
            let touches = try db.progressTouches(since: nowMillis - accountMaxIdleMillis)
            var lastActive: [Int: Int64] = [:]
            for accountId in accounts {
                lastActive[accountId] = max(syncedAtByAccount[accountId] ?? 0, touches[accountId] ?? 0)
            }
            let inactive = Array(
                inactiveAccounts(
                    lastActiveAtMillis: lastActive,
                    currentAccountId: currentAccountId,
                    nowMillis: nowMillis,
                    maxIdleMillis: accountMaxIdleMillis
                )
            )
            // 先清旧账号进度：其引用解除后本轮即可顺带淘汰孤立条目。
            try db.deleteAccountProgressData(accountIds: inactive)

            let referenced = try db.referencedSubjectIds()
            let subjectVictims = Array(
                cacheEvictionVictims(
                    rows: try db.subjectAges(),
                    isProtected: { referenced.contains($0) },
                    nowMillis: nowMillis,
                    policy: subjectsPolicy
                )
            )
            try db.deleteSubjectsAndDependents(subjectIds: subjectVictims)

            // 收藏中作品的角色与制作人员按查看者视角受保护，避免生涯阵容反复重拉。
            let collected = try db.collectedSubjectPairs()
            let lineupNames = Set(lineupSectionKeys.map(\.rawValue))
            let sectionVictims = Array(
                cacheEvictionVictims(
                    rows: try db.sectionAges(),
                    isProtected: { key in
                        lineupNames.contains(key.section)
                            && collected.contains(CollectedSubjectKey(subjectId: key.subjectId, accountId: key.viewerId))
                    },
                    nowMillis: nowMillis,
                    policy: sectionsPolicy
                )
            )
            try db.deleteSubjectSections(sectionVictims)

            let searchVictims = Array(
                cacheEvictionVictims(
                    rows: try db.searchFirstPageAges(),
                    isProtected: { _ in false },
                    nowMillis: nowMillis,
                    policy: searchFirstPagesPolicy
                )
            )
            try db.deleteSearchFirstPages(keys: searchVictims)

            let userVictims = Array(
                cacheEvictionVictims(
                    rows: try db.userAges(),
                    isProtected: { _ in false },
                    nowMillis: nowMillis,
                    policy: usersPolicy
                )
            )
            try db.deleteUsers(userVictims)
        }
    }

    func deleteAccountProgressData(accountIds: [Int]) throws {
        guard !accountIds.isEmpty else { return }
        for chunk in chunked(accountIds, size: Self.sqlInChunkSize) {
            try deleteByIntColumn(table: "user_collections", column: "account_id", values: chunk)
            try deleteByIntColumn(table: "episode_watch_states", column: "account_id", values: chunk)
            try deleteByIntColumn(table: "home_progress", column: "account_id", values: chunk)
            try deleteByIntColumn(table: "account_progress_activity", column: "account_id", values: chunk)
            try deleteByIntColumn(table: "home_progress_meta", column: "account_id", values: chunk)
        }
    }

    func deleteSubjectsAndDependents(subjectIds: [Int]) throws {
        guard !subjectIds.isEmpty else { return }
        for chunk in chunked(subjectIds, size: Self.sqlInChunkSize) {
            try deleteByIntColumn(table: "subjects", column: "id", values: chunk)
            try deleteByIntColumn(table: "episodes", column: "subject_id", values: chunk)
            try deleteByIntColumn(table: "episodes_meta", column: "subject_id", values: chunk)
            try deleteByIntColumn(table: "subject_sections", column: "subject_id", values: chunk)
        }
    }

    func deleteSubjectSections(_ keys: [SubjectSectionAgeKey]) throws {
        guard !keys.isEmpty else { return }
        let handle = try requireDB()
        let stmt = try Self.prepare(
            db: handle,
            sql: "DELETE FROM subject_sections WHERE subject_id = ?1 AND section = ?2 AND viewer_id = ?3;"
        )
        defer { sqlite3_finalize(stmt) }
        for key in keys {
            sqlite3_reset(stmt)
            sqlite3_clear_bindings(stmt)
            guard sqlite3_bind_int64(stmt, 1, Int64(key.subjectId)) == SQLITE_OK else { throw Failure.storage }
            try Self.bindText(stmt, index: 2, value: key.section)
            guard sqlite3_bind_int64(stmt, 3, Int64(key.viewerId)) == SQLITE_OK else { throw Failure.storage }
            guard sqlite3_step(stmt) == SQLITE_DONE else { throw Failure.storage }
        }
    }

    func deleteSearchFirstPages(keys: [String]) throws {
        guard !keys.isEmpty else { return }
        let handle = try requireDB()
        for chunk in chunked(keys, size: Self.sqlInChunkSize) {
            let placeholders = (1...chunk.count).map { "?\($0)" }.joined(separator: ", ")
            let stmt = try Self.prepare(
                db: handle,
                sql: "DELETE FROM search_first_pages WHERE cache_key IN (\(placeholders));"
            )
            defer { sqlite3_finalize(stmt) }
            for (idx, value) in chunk.enumerated() {
                try Self.bindText(stmt, index: Int32(idx + 1), value: value)
            }
            guard sqlite3_step(stmt) == SQLITE_DONE else { throw Failure.storage }
        }
    }

    func deleteUsers(_ keys: [UserAgeKey]) throws {
        guard !keys.isEmpty else { return }
        let handle = try requireDB()
        let stmt = try Self.prepare(
            db: handle,
            sql: "DELETE FROM users WHERE viewer_id = ?1 AND id = ?2;"
        )
        defer { sqlite3_finalize(stmt) }
        for key in keys {
            sqlite3_reset(stmt)
            sqlite3_clear_bindings(stmt)
            guard sqlite3_bind_int64(stmt, 1, Int64(key.viewerId)) == SQLITE_OK,
                  sqlite3_bind_int64(stmt, 2, Int64(key.id)) == SQLITE_OK,
                  sqlite3_step(stmt) == SQLITE_DONE else {
                throw Failure.storage
            }
        }
    }

    private func deleteByIntColumn(table: String, column: String, values: [Int]) throws {
        guard !values.isEmpty else { return }
        let handle = try requireDB()
        let placeholders = (1...values.count).map { "?\($0)" }.joined(separator: ", ")
        let stmt = try Self.prepare(
            db: handle,
            sql: "DELETE FROM \(table) WHERE \(column) IN (\(placeholders));"
        )
        defer { sqlite3_finalize(stmt) }
        for (idx, value) in values.enumerated() {
            guard sqlite3_bind_int64(stmt, Int32(idx + 1), Int64(value)) == SQLITE_OK else {
                throw Failure.storage
            }
        }
        guard sqlite3_step(stmt) == SQLITE_DONE else {
            throw Failure.storage
        }
    }

    private func chunked<T>(_ items: [T], size: Int) -> [[T]] {
        guard size > 0, !items.isEmpty else { return [] }
        var chunks: [[T]] = []
        var start = 0
        while start < items.count {
            let end = min(start + size, items.count)
            chunks.append(Array(items[start..<end]))
            start = end
        }
        return chunks
    }
}
