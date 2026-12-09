import ChogumiModel
import Foundation
import SQLite3

public struct StoredSearchFirstPage: Sendable, Equatable {
    public let cacheKey: String
    public let subjectIds: [Int]
    public let total: Int
    public let nextOffset: Int?
    public let updatedAtMillis: Int64

    public init(
        cacheKey: String,
        subjectIds: [Int],
        total: Int,
        nextOffset: Int?,
        updatedAtMillis: Int64
    ) {
        self.cacheKey = cacheKey
        self.subjectIds = subjectIds
        self.total = total
        self.nextOffset = nextOffset
        self.updatedAtMillis = updatedAtMillis
    }
}

private let sqliteInChunkSize = 900
private let recentSearchOwnerMetaKey = "RECENT_SEARCH_OWNER"
private let personImageMetaPrefix = "PERSON_IMAGE:"
private let personImageNoneSentinel = "<NONE>"

public extension CacheDatabase {
    // MARK: - Subjects

    func subject(id: Int) throws -> SubjectRecord? {
        try subjects(ids: [id]).first
    }

    func subjects(ids: [Int]) throws -> [SubjectRecord] {
        var uniqueIds: [Int] = []
        var seen = Set<Int>()
        for id in ids where seen.insert(id).inserted {
            uniqueIds.append(id)
        }
        guard !uniqueIds.isEmpty else { return [] }
        let handle = try requireDB()
        var results: [SubjectRecord] = []
        var start = 0
        while start < uniqueIds.count {
            let end = min(start + sqliteInChunkSize, uniqueIds.count)
            let slice = Array(uniqueIds[start..<end])
            let placeholders = slice.enumerated().map { "?\($0.offset + 1)" }.joined(separator: ",")
            let sql = """
                SELECT id, type, name, name_cn, summary, nsfw, date, image_large, image_common,
                       rating_score, rating_rank, rating_total, collection_total, eps, volumes, total_episodes,
                       collection_wish, collection_collect, collection_doing, collection_on_hold, collection_dropped,
                       meta_tags_json, tags_json, updated_at_ms, platform, infobox_json, touched_at_ms, rating_counts_json
                FROM subjects
                WHERE id IN (\(placeholders));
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
                results.append(Self.readSubjectRecord(stmt))
            }
            start = end
        }
        return results
    }

    /// 在单事务内按批读取、依次折叠合并、只写变化行，避免摘要覆盖详情或误触无变更行。
    func mergeSubjects(_ snapshots: [SubjectSnapshot]) throws -> [SubjectRecord] {
        guard !snapshots.isEmpty else { return [] }
        return try inTransaction { database in
            let existing = try database.subjects(ids: snapshots.map(\.value.id))
            let stored = Dictionary(uniqueKeysWithValues: existing.map { ($0.id, $0) })
            var running = stored
            var merged: [SubjectRecord] = []
            merged.reserveCapacity(snapshots.count)

            for snapshot in snapshots {
                let result = snapshot.mergeInto(running[snapshot.value.id])
                running[snapshot.value.id] = result
                merged.append(result)
            }

            let changed = running.values.filter { $0 != stored[$0.id] }
            if !changed.isEmpty {
                try database.upsertSubjectRecords(changed)
            }
            return merged
        }
    }

    private func upsertSubjectRecords(_ records: [SubjectRecord]) throws {
        let handle = try requireDB()
        let sql = """
            INSERT INTO subjects (
                id, type, name, name_cn, summary, nsfw, date, image_large, image_common,
                rating_score, rating_rank, rating_total, collection_total, eps, volumes, total_episodes,
                collection_wish, collection_collect, collection_doing, collection_on_hold, collection_dropped,
                meta_tags_json, tags_json, updated_at_ms, platform, infobox_json, touched_at_ms, rating_counts_json
            )
            VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14, ?15, ?16, ?17, ?18, ?19, ?20, ?21, ?22, ?23, ?24, ?25, ?26, ?27, ?28)
            ON CONFLICT(id) DO UPDATE SET
                type = excluded.type,
                name = excluded.name,
                name_cn = excluded.name_cn,
                summary = excluded.summary,
                nsfw = excluded.nsfw,
                date = excluded.date,
                image_large = excluded.image_large,
                image_common = excluded.image_common,
                rating_score = excluded.rating_score,
                rating_rank = excluded.rating_rank,
                rating_total = excluded.rating_total,
                collection_total = excluded.collection_total,
                eps = excluded.eps,
                volumes = excluded.volumes,
                total_episodes = excluded.total_episodes,
                collection_wish = excluded.collection_wish,
                collection_collect = excluded.collection_collect,
                collection_doing = excluded.collection_doing,
                collection_on_hold = excluded.collection_on_hold,
                collection_dropped = excluded.collection_dropped,
                meta_tags_json = excluded.meta_tags_json,
                tags_json = excluded.tags_json,
                updated_at_ms = excluded.updated_at_ms,
                platform = excluded.platform,
                infobox_json = excluded.infobox_json,
                touched_at_ms = excluded.touched_at_ms,
                rating_counts_json = excluded.rating_counts_json;
            """
        let stmt = try Self.prepare(db: handle, sql: sql)
        defer { sqlite3_finalize(stmt) }

        for record in records {
            sqlite3_reset(stmt)
            sqlite3_clear_bindings(stmt)
            guard sqlite3_bind_int64(stmt, 1, Int64(record.id)) == SQLITE_OK,
                  sqlite3_bind_int64(stmt, 2, Int64(record.type)) == SQLITE_OK else {
                throw Failure.storage
            }
            try Self.bindText(stmt, index: 3, value: record.name)
            try Self.bindText(stmt, index: 4, value: record.nameCn)
            try Self.bindText(stmt, index: 5, value: record.summary)
            guard sqlite3_bind_int64(stmt, 6, record.nsfw ? 1 : 0) == SQLITE_OK else {
                throw Failure.storage
            }
            try Self.bindNullableText(stmt, index: 7, value: record.date)
            try Self.bindNullableText(stmt, index: 8, value: record.imageLarge)
            try Self.bindNullableText(stmt, index: 9, value: record.imageCommon)
            guard sqlite3_bind_double(stmt, 10, record.ratingScore) == SQLITE_OK,
                  sqlite3_bind_int64(stmt, 11, Int64(record.ratingRank)) == SQLITE_OK,
                  sqlite3_bind_int64(stmt, 12, Int64(record.ratingTotal)) == SQLITE_OK,
                  sqlite3_bind_int64(stmt, 13, Int64(record.collectionTotal)) == SQLITE_OK else {
                throw Failure.storage
            }
            try Self.bindNullableInt(stmt, index: 14, value: record.eps)
            try Self.bindNullableInt(stmt, index: 15, value: record.volumes)
            try Self.bindNullableInt(stmt, index: 16, value: record.totalEpisodes)
            guard sqlite3_bind_int64(stmt, 17, Int64(record.collectionWish)) == SQLITE_OK,
                  sqlite3_bind_int64(stmt, 18, Int64(record.collectionCollect)) == SQLITE_OK,
                  sqlite3_bind_int64(stmt, 19, Int64(record.collectionDoing)) == SQLITE_OK,
                  sqlite3_bind_int64(stmt, 20, Int64(record.collectionOnHold)) == SQLITE_OK,
                  sqlite3_bind_int64(stmt, 21, Int64(record.collectionDropped)) == SQLITE_OK else {
                throw Failure.storage
            }
            try Self.bindText(stmt, index: 22, value: record.metaTagsJson)
            try Self.bindText(stmt, index: 23, value: record.tagsJson)
            guard sqlite3_bind_int64(stmt, 24, record.updatedAtMillis) == SQLITE_OK else {
                throw Failure.storage
            }
            try Self.bindText(stmt, index: 25, value: record.platform)
            try Self.bindText(stmt, index: 26, value: record.infoboxJson)
            guard sqlite3_bind_int64(stmt, 27, record.touchedAtMillis) == SQLITE_OK else {
                throw Failure.storage
            }
            try Self.bindText(stmt, index: 28, value: record.ratingCountsJson)

            guard sqlite3_step(stmt) == SQLITE_DONE else {
                throw Failure.storage
            }
        }
    }

    private static func readSubjectRecord(_ stmt: OpaquePointer) -> SubjectRecord {
        SubjectRecord(
            id: Int(sqlite3_column_int64(stmt, 0)),
            type: Int(sqlite3_column_int64(stmt, 1)),
            name: readText(stmt, column: 2) ?? "",
            nameCn: readText(stmt, column: 3) ?? "",
            summary: readText(stmt, column: 4) ?? "",
            nsfw: sqlite3_column_int64(stmt, 5) != 0,
            date: readText(stmt, column: 6),
            imageLarge: readText(stmt, column: 7),
            imageCommon: readText(stmt, column: 8),
            ratingScore: sqlite3_column_double(stmt, 9),
            ratingRank: Int(sqlite3_column_int64(stmt, 10)),
            ratingTotal: Int(sqlite3_column_int64(stmt, 11)),
            collectionTotal: Int(sqlite3_column_int64(stmt, 12)),
            eps: readNullableInt(stmt, column: 13),
            volumes: readNullableInt(stmt, column: 14),
            totalEpisodes: readNullableInt(stmt, column: 15),
            collectionWish: Int(sqlite3_column_int64(stmt, 16)),
            collectionCollect: Int(sqlite3_column_int64(stmt, 17)),
            collectionDoing: Int(sqlite3_column_int64(stmt, 18)),
            collectionOnHold: Int(sqlite3_column_int64(stmt, 19)),
            collectionDropped: Int(sqlite3_column_int64(stmt, 20)),
            metaTagsJson: readText(stmt, column: 21) ?? "[]",
            tagsJson: readText(stmt, column: 22) ?? "[]",
            updatedAtMillis: sqlite3_column_int64(stmt, 23),
            platform: readText(stmt, column: 24) ?? "",
            infoboxJson: readText(stmt, column: 25) ?? "[]",
            touchedAtMillis: sqlite3_column_int64(stmt, 26),
            ratingCountsJson: readText(stmt, column: 27) ?? "[]"
        )
    }

    // MARK: - Search First Pages

    func readSearchFirstPage(forKey key: String) throws -> StoredSearchFirstPage? {
        let handle = try requireDB()
        let sql = """
            SELECT subject_ids_json, total, next_offset, updated_at_ms
            FROM search_first_pages
            WHERE cache_key = ?1;
            """
        let stmt = try Self.prepare(db: handle, sql: sql)
        defer { sqlite3_finalize(stmt) }
        try Self.bindText(stmt, index: 1, value: key)
        let step = sqlite3_step(stmt)
        if step == SQLITE_DONE { return nil }
        guard step == SQLITE_ROW else { throw Failure.storage }

        let idsJson = Self.readText(stmt, column: 0) ?? "[]"
        guard let idsData = idsJson.data(using: .utf8),
              let ids = try? JSONDecoder().decode([Int].self, from: idsData) else {
            return nil
        }
        return StoredSearchFirstPage(
            cacheKey: key,
            subjectIds: ids,
            total: Int(sqlite3_column_int64(stmt, 1)),
            nextOffset: Self.readNullableInt(stmt, column: 2),
            updatedAtMillis: sqlite3_column_int64(stmt, 3)
        )
    }

    func upsertSearchFirstPage(_ page: StoredSearchFirstPage) throws {
        let handle = try requireDB()
        let idsData: Data
        do {
            idsData = try JSONEncoder().encode(page.subjectIds)
        } catch {
            throw Failure.storage
        }
        guard let idsJson = String(data: idsData, encoding: .utf8) else {
            throw Failure.storage
        }
        let sql = """
            INSERT INTO search_first_pages (cache_key, subject_ids_json, total, next_offset, updated_at_ms)
            VALUES (?1, ?2, ?3, ?4, ?5)
            ON CONFLICT(cache_key) DO UPDATE SET
                subject_ids_json = excluded.subject_ids_json,
                total = excluded.total,
                next_offset = excluded.next_offset,
                updated_at_ms = excluded.updated_at_ms;
            """
        let stmt = try Self.prepare(db: handle, sql: sql)
        defer { sqlite3_finalize(stmt) }
        try Self.bindText(stmt, index: 1, value: page.cacheKey)
        try Self.bindText(stmt, index: 2, value: idsJson)
        guard sqlite3_bind_int64(stmt, 3, Int64(page.total)) == SQLITE_OK else {
            throw Failure.storage
        }
        try Self.bindNullableInt(stmt, index: 4, value: page.nextOffset)
        guard sqlite3_bind_int64(stmt, 5, page.updatedAtMillis) == SQLITE_OK else {
            throw Failure.storage
        }
        guard sqlite3_step(stmt) == SQLITE_DONE else {
            throw Failure.storage
        }
    }

    // MARK: - Recent Searches (Session-Owned)

    func prepareRecentSearches(owner: String) throws {
        try inTransaction { database in
            try database.ensureRecentSearchOwnerLocked(owner)
        }
    }

    func recentSearches(owner: String, limit: Int) throws -> [String] {
        let handle = try requireDB()
        guard try readSearchMeta(key: recentSearchOwnerMetaKey) == owner else {
            return []
        }
        let sql = """
            SELECT query
            FROM recent_searches
            ORDER BY searched_at_ms DESC
            LIMIT ?1;
            """
        let stmt = try Self.prepare(db: handle, sql: sql)
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_bind_int64(stmt, 1, Int64(limit)) == SQLITE_OK else {
            throw Failure.storage
        }
        var queries: [String] = []
        while true {
            let step = sqlite3_step(stmt)
            if step == SQLITE_DONE { break }
            guard step == SQLITE_ROW else { throw Failure.storage }
            if let query = Self.readText(stmt, column: 0) {
                queries.append(query)
            }
        }
        return queries
    }

    func recordRecentSearch(query: String, owner: String, searchedAtMillis: Int64, keep: Int) throws {
        try inTransaction { database in
            let handle = try database.requireDB()
            try database.ensureRecentSearchOwnerLocked(owner)
            let upsertSQL = """
                INSERT INTO recent_searches (query, searched_at_ms)
                VALUES (?1, ?2)
                ON CONFLICT(query) DO UPDATE SET searched_at_ms = excluded.searched_at_ms;
                """
            let upsertStmt = try Self.prepare(db: handle, sql: upsertSQL)
            defer { sqlite3_finalize(upsertStmt) }
            try Self.bindText(upsertStmt, index: 1, value: query)
            guard sqlite3_bind_int64(upsertStmt, 2, searchedAtMillis) == SQLITE_OK,
                  sqlite3_step(upsertStmt) == SQLITE_DONE else {
                throw Failure.storage
            }

            let trimSQL = """
                DELETE FROM recent_searches
                WHERE query NOT IN (
                    SELECT query FROM recent_searches ORDER BY searched_at_ms DESC LIMIT ?1
                );
                """
            let trimStmt = try Self.prepare(db: handle, sql: trimSQL)
            defer { sqlite3_finalize(trimStmt) }
            guard sqlite3_bind_int64(trimStmt, 1, Int64(keep)) == SQLITE_OK,
                  sqlite3_step(trimStmt) == SQLITE_DONE else {
                throw Failure.storage
            }
        }
    }

    func clearRecentSearches(owner: String) throws {
        try inTransaction { database in
            let handle = try database.requireDB()
            let revokeStmt = try Self.prepare(db: handle, sql: "DELETE FROM search_meta WHERE meta_key = ?1;")
            defer { sqlite3_finalize(revokeStmt) }
            try Self.bindText(revokeStmt, index: 1, value: recentSearchOwnerMetaKey)
            guard sqlite3_step(revokeStmt) == SQLITE_DONE else {
                throw Failure.storage
            }
            try Self.execute(db: handle, sql: "DELETE FROM recent_searches;")
            try database.setSearchMetaLocked(key: recentSearchOwnerMetaKey, value: owner)
        }
    }

    private func ensureRecentSearchOwnerLocked(_ owner: String) throws {
        if try readSearchMeta(key: recentSearchOwnerMetaKey) == owner {
            return
        }
        let handle = try requireDB()
        try Self.execute(db: handle, sql: "DELETE FROM recent_searches;")
        try setSearchMetaLocked(key: recentSearchOwnerMetaKey, value: owner)
    }

    private func readSearchMeta(key: String) throws -> String? {
        let handle = try requireDB()
        let stmt = try Self.prepare(db: handle, sql: "SELECT meta_value FROM search_meta WHERE meta_key = ?1;")
        defer { sqlite3_finalize(stmt) }
        try Self.bindText(stmt, index: 1, value: key)
        let step = sqlite3_step(stmt)
        if step == SQLITE_DONE { return nil }
        guard step == SQLITE_ROW else { throw Failure.storage }
        return Self.readText(stmt, column: 0)
    }

    private func setSearchMetaLocked(key: String, value: String) throws {
        let handle = try requireDB()
        let sql = """
            INSERT INTO search_meta (meta_key, meta_value)
            VALUES (?1, ?2)
            ON CONFLICT(meta_key) DO UPDATE SET meta_value = excluded.meta_value;
            """
        let stmt = try Self.prepare(db: handle, sql: sql)
        defer { sqlite3_finalize(stmt) }
        try Self.bindText(stmt, index: 1, value: key)
        try Self.bindText(stmt, index: 2, value: value)
        guard sqlite3_step(stmt) == SQLITE_DONE else {
            throw Failure.storage
        }
    }

    // MARK: - Cached Person Images (Explore Studio Logos)

    func readCachedPersonImage(personId: Int) throws -> (found: Bool, url: String?) {
        guard let raw = try readSearchMeta(key: "\(personImageMetaPrefix)\(personId)") else {
            return (false, nil)
        }
        if raw == personImageNoneSentinel {
            return (true, nil)
        }
        return (true, raw)
    }

    func upsertCachedPersonImage(personId: Int, url: String?) throws {
        try inTransaction { database in
            try database.setSearchMetaLocked(
                key: "\(personImageMetaPrefix)\(personId)",
                value: url ?? personImageNoneSentinel
            )
        }
    }

    // MARK: - Tag Catalog

    struct TagCatalogMetaRecord: Sendable, Equatable {
        let refreshedAtMillis: Int64
        let retryAfterMillis: Int64
    }

    func tagCatalogMeta(type: Int) throws -> TagCatalogMetaRecord? {
        let handle = try requireDB()
        let stmt = try Self.prepare(
            db: handle,
            sql: "SELECT refreshed_at_ms, retry_after_ms FROM tag_catalog_meta WHERE type = ?1;"
        )
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_bind_int64(stmt, 1, Int64(type)) == SQLITE_OK else {
            throw Failure.storage
        }
        let step = sqlite3_step(stmt)
        if step == SQLITE_DONE { return nil }
        guard step == SQLITE_ROW else { throw Failure.storage }
        return TagCatalogMetaRecord(
            refreshedAtMillis: sqlite3_column_int64(stmt, 0),
            retryAfterMillis: sqlite3_column_int64(stmt, 1)
        )
    }

    func upsertTagCatalogMeta(type: Int, refreshedAtMillis: Int64, retryAfterMillis: Int64) throws {
        let handle = try requireDB()
        let stmt = try Self.prepare(
            db: handle,
            sql: """
                INSERT INTO tag_catalog_meta (type, refreshed_at_ms, retry_after_ms)
                VALUES (?1, ?2, ?3)
                ON CONFLICT(type) DO UPDATE SET
                    refreshed_at_ms = excluded.refreshed_at_ms,
                    retry_after_ms = excluded.retry_after_ms;
                """
        )
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_bind_int64(stmt, 1, Int64(type)) == SQLITE_OK,
              sqlite3_bind_int64(stmt, 2, refreshedAtMillis) == SQLITE_OK,
              sqlite3_bind_int64(stmt, 3, retryAfterMillis) == SQLITE_OK,
              sqlite3_step(stmt) == SQLITE_DONE else {
            throw Failure.storage
        }
    }

    func replaceTagCatalog(type: Int, entries: [TagCatalogEntry], refreshedAtMillis: Int64) throws {
        try inTransaction { database in
            let handle = try database.requireDB()
            let delStmt = try Self.prepare(db: handle, sql: "DELETE FROM tag_catalog WHERE type = ?1;")
            defer { sqlite3_finalize(delStmt) }
            guard sqlite3_bind_int64(delStmt, 1, Int64(type)) == SQLITE_OK,
                  sqlite3_step(delStmt) == SQLITE_DONE else {
                throw Failure.storage
            }

            if !entries.isEmpty {
                let insertSQL = """
                    INSERT INTO tag_catalog (type, name, count, rank)
                    VALUES (?1, ?2, ?3, ?4)
                    ON CONFLICT(type, name) DO UPDATE SET
                        count = excluded.count,
                        rank = excluded.rank;
                    """
                let insStmt = try Self.prepare(db: handle, sql: insertSQL)
                defer { sqlite3_finalize(insStmt) }
                for entry in entries {
                    sqlite3_reset(insStmt)
                    sqlite3_clear_bindings(insStmt)
                    guard sqlite3_bind_int64(insStmt, 1, Int64(type)) == SQLITE_OK else {
                        throw Failure.storage
                    }
                    try Self.bindText(insStmt, index: 2, value: entry.name)
                    guard sqlite3_bind_int64(insStmt, 3, Int64(entry.count)) == SQLITE_OK,
                          sqlite3_bind_int64(insStmt, 4, Int64(entry.rank)) == SQLITE_OK,
                          sqlite3_step(insStmt) == SQLITE_DONE else {
                        throw Failure.storage
                    }
                }
            }

            let metaSQL = """
                INSERT INTO tag_catalog_meta (type, refreshed_at_ms, retry_after_ms)
                VALUES (?1, ?2, 0)
                ON CONFLICT(type) DO UPDATE SET
                    refreshed_at_ms = excluded.refreshed_at_ms,
                    retry_after_ms = 0;
                """
            let metaStmt = try Self.prepare(db: handle, sql: metaSQL)
            defer { sqlite3_finalize(metaStmt) }
            guard sqlite3_bind_int64(metaStmt, 1, Int64(type)) == SQLITE_OK,
                  sqlite3_bind_int64(metaStmt, 2, refreshedAtMillis) == SQLITE_OK,
                  sqlite3_step(metaStmt) == SQLITE_DONE else {
                throw Failure.storage
            }
        }
    }

    func searchTagCatalog(type: Int, escapedKeyword: String, limit: Int) throws -> [TagCatalogEntry] {
        let handle = try requireDB()
        let sql = """
            SELECT name, count, rank
            FROM tag_catalog
            WHERE type = ?1 AND name LIKE '%' || ?2 || '%' ESCAPE '\\'
            ORDER BY count DESC, rank ASC
            LIMIT ?3;
            """
        let stmt = try Self.prepare(db: handle, sql: sql)
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_bind_int64(stmt, 1, Int64(type)) == SQLITE_OK else {
            throw Failure.storage
        }
        try Self.bindText(stmt, index: 2, value: escapedKeyword)
        guard sqlite3_bind_int64(stmt, 3, Int64(limit)) == SQLITE_OK else {
            throw Failure.storage
        }
        var results: [TagCatalogEntry] = []
        while true {
            let step = sqlite3_step(stmt)
            if step == SQLITE_DONE { break }
            guard step == SQLITE_ROW else { throw Failure.storage }
            let name = Self.readText(stmt, column: 0) ?? ""
            let count = Int(sqlite3_column_int64(stmt, 1))
            let rank = Int(sqlite3_column_int64(stmt, 2))
            results.append(TagCatalogEntry(name: name, count: count, rank: rank))
        }
        return results
    }

    // MARK: - Explore Shelf Layout

    func readExploreShelfRows(type: Int) throws -> [String] {
        let handle = try requireDB()
        let sql = """
            SELECT entry_json
            FROM explore_shelves
            WHERE subject_type = ?1
            ORDER BY position ASC;
            """
        let stmt = try Self.prepare(db: handle, sql: sql)
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_bind_int64(stmt, 1, Int64(type)) == SQLITE_OK else {
            throw Failure.storage
        }
        var rows: [String] = []
        while true {
            let step = sqlite3_step(stmt)
            if step == SQLITE_DONE { break }
            guard step == SQLITE_ROW else { throw Failure.storage }
            if let row = Self.readText(stmt, column: 0) {
                rows.append(row)
            }
        }
        return rows
    }

    func replaceExploreShelfRows(type: Int, entriesJSON: [String]) throws {
        try inTransaction { database in
            try database.deleteExploreShelfRowsLocked(type: type)
            guard !entriesJSON.isEmpty else { return }
            let handle = try database.requireDB()
            let sql = """
                INSERT INTO explore_shelves (subject_type, position, entry_json)
                VALUES (?1, ?2, ?3);
                """
            let stmt = try Self.prepare(db: handle, sql: sql)
            defer { sqlite3_finalize(stmt) }
            for (index, jsonString) in entriesJSON.enumerated() {
                sqlite3_reset(stmt)
                sqlite3_clear_bindings(stmt)
                guard sqlite3_bind_int64(stmt, 1, Int64(type)) == SQLITE_OK,
                      sqlite3_bind_int64(stmt, 2, Int64(index)) == SQLITE_OK else {
                    throw Failure.storage
                }
                try Self.bindText(stmt, index: 3, value: jsonString)
                guard sqlite3_step(stmt) == SQLITE_DONE else {
                    throw Failure.storage
                }
            }
        }
    }

    func deleteExploreShelfRows(type: Int) throws {
        try inTransaction { database in
            try database.deleteExploreShelfRowsLocked(type: type)
        }
    }

    private func deleteExploreShelfRowsLocked(type: Int) throws {
        let handle = try requireDB()
        let stmt = try Self.prepare(db: handle, sql: "DELETE FROM explore_shelves WHERE subject_type = ?1;")
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_bind_int64(stmt, 1, Int64(type)) == SQLITE_OK,
              sqlite3_step(stmt) == SQLITE_DONE else {
            throw Failure.storage
        }
    }
}
