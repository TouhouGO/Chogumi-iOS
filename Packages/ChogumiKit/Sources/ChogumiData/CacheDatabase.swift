import ChogumiModel
import Foundation
import SQLite3

/// 数据库迁移规则：从 `fromVersion` 升至 `toVersion` 时依次执行 `statements`。
public struct SchemaMigration: Sendable, Equatable {
    public let fromVersion: Int32
    public let toVersion: Int32
    public let statements: [String]

    public init(fromVersion: Int32, toVersion: Int32, statements: [String]) {
        self.fromVersion = fromVersion
        self.toVersion = toVersion
        self.statements = statements
    }
}

/// 取回时刻记录。
public struct FetchStamp: Sendable, Equatable {
    public let viewerId: Int
    public let resourceKey: String
    public let fetchedAtMillis: Int64
    public let etag: String?

    public init(viewerId: Int, resourceKey: String, fetchedAtMillis: Int64, etag: String? = nil) {
        self.viewerId = viewerId
        self.resourceKey = resourceKey
        self.fetchedAtMillis = fetchedAtMillis
        self.etag = etag
    }
}

/// 本地编码缓存记录。
public struct CachedJSONRecord: Sendable, Equatable {
    public let viewerId: Int
    public let cacheKey: String
    public let payload: Data
    public let updatedAtMillis: Int64

    public init(viewerId: Int, cacheKey: String, payload: Data, updatedAtMillis: Int64) {
        self.viewerId = viewerId
        self.cacheKey = cacheKey
        self.payload = payload
        self.updatedAtMillis = updatedAtMillis
    }
}

/// 基于原生 SQLite3（WAL + 排除系统备份）的持久化缓存底座。
///
/// 升降级策略：缓存可从服务端重建；版本升高时按迁移链升级，
/// 降级安装导致磁盘版本高于当前代码目标版本时直接删库重建，不为降级写迁移。
public actor CacheDatabase {
    public enum Location: Sendable {
        case file(URL)
        case inMemory
    }

    private static let baseSchemaVersion: Int32 = 1
    /// SQLite `IN (...)` 批量参数安全切块上限（全仓库统一常量）。
    static let sqlInChunkSize = 900
    private static let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    private static let baseSchemaSQL = """
        CREATE TABLE IF NOT EXISTS fetch_stamps (
            viewer_id INTEGER NOT NULL,
            resource_key TEXT NOT NULL,
            fetched_at_ms INTEGER NOT NULL,
            etag TEXT,
            PRIMARY KEY (viewer_id, resource_key)
        );
        CREATE TABLE IF NOT EXISTS json_cache (
            viewer_id INTEGER NOT NULL,
            cache_key TEXT NOT NULL,
            payload BLOB NOT NULL,
            updated_at_ms INTEGER NOT NULL,
            PRIMARY KEY (viewer_id, cache_key)
        );
        CREATE TABLE IF NOT EXISTS subjects (
            id INTEGER PRIMARY KEY,
            type INTEGER NOT NULL,
            name TEXT NOT NULL,
            name_cn TEXT NOT NULL,
            summary TEXT NOT NULL DEFAULT '',
            nsfw INTEGER NOT NULL DEFAULT 0,
            date TEXT,
            image_large TEXT,
            image_common TEXT,
            rating_score REAL NOT NULL DEFAULT 0.0,
            rating_rank INTEGER NOT NULL DEFAULT 0,
            rating_total INTEGER NOT NULL DEFAULT 0,
            collection_total INTEGER NOT NULL DEFAULT 0,
            eps INTEGER,
            volumes INTEGER,
            total_episodes INTEGER,
            collection_wish INTEGER NOT NULL DEFAULT 0,
            collection_collect INTEGER NOT NULL DEFAULT 0,
            collection_doing INTEGER NOT NULL DEFAULT 0,
            collection_on_hold INTEGER NOT NULL DEFAULT 0,
            collection_dropped INTEGER NOT NULL DEFAULT 0,
            meta_tags_json TEXT NOT NULL DEFAULT '[]',
            tags_json TEXT NOT NULL DEFAULT '[]',
            updated_at_ms INTEGER NOT NULL DEFAULT 0,
            platform TEXT NOT NULL DEFAULT '',
            infobox_json TEXT NOT NULL DEFAULT '[]',
            touched_at_ms INTEGER NOT NULL DEFAULT 0,
            rating_counts_json TEXT NOT NULL DEFAULT '[]'
        );
        CREATE TABLE IF NOT EXISTS search_first_pages (
            cache_key TEXT PRIMARY KEY,
            subject_ids_json TEXT NOT NULL,
            total INTEGER NOT NULL,
            next_offset INTEGER,
            updated_at_ms INTEGER NOT NULL
        );
        CREATE TABLE IF NOT EXISTS recent_searches (
            query TEXT PRIMARY KEY,
            searched_at_ms INTEGER NOT NULL
        );
        CREATE TABLE IF NOT EXISTS search_meta (
            meta_key TEXT PRIMARY KEY,
            meta_value TEXT NOT NULL
        );
        CREATE TABLE IF NOT EXISTS tag_catalog (
            type INTEGER NOT NULL,
            name TEXT NOT NULL,
            count INTEGER NOT NULL,
            rank INTEGER NOT NULL,
            PRIMARY KEY (type, name)
        );
        CREATE INDEX IF NOT EXISTS idx_tag_catalog_type_count ON tag_catalog(type, count DESC, rank ASC);
        CREATE TABLE IF NOT EXISTS tag_catalog_meta (
            type INTEGER PRIMARY KEY,
            refreshed_at_ms INTEGER NOT NULL,
            retry_after_ms INTEGER NOT NULL DEFAULT 0
        );
        CREATE TABLE IF NOT EXISTS explore_shelves (
            subject_type INTEGER NOT NULL,
            position INTEGER NOT NULL,
            entry_json TEXT NOT NULL,
            PRIMARY KEY (subject_type, position)
        );
        CREATE TABLE IF NOT EXISTS user_collections (
            account_id INTEGER NOT NULL,
            subject_id INTEGER NOT NULL,
            subject_type INTEGER NOT NULL,
            type INTEGER NOT NULL,
            rate INTEGER NOT NULL DEFAULT 0,
            tags_json TEXT NOT NULL DEFAULT '[]',
            ep_status INTEGER NOT NULL DEFAULT 0,
            vol_status INTEGER NOT NULL DEFAULT 0,
            comment TEXT NOT NULL DEFAULT '',
            is_private INTEGER NOT NULL DEFAULT 0,
            updated_at_ms INTEGER NOT NULL DEFAULT 0,
            details_loaded INTEGER NOT NULL DEFAULT 1,
            PRIMARY KEY (account_id, subject_id)
        );
        CREATE INDEX IF NOT EXISTS idx_user_collections_partition
            ON user_collections(account_id, subject_type, type, updated_at_ms DESC);
        CREATE TABLE IF NOT EXISTS episodes (
            id INTEGER PRIMARY KEY,
            subject_id INTEGER NOT NULL,
            type INTEGER NOT NULL DEFAULT 0,
            name TEXT NOT NULL DEFAULT '',
            name_cn TEXT NOT NULL DEFAULT '',
            sort REAL NOT NULL DEFAULT 0.0,
            ep REAL,
            airdate TEXT NOT NULL DEFAULT '',
            comment INTEGER NOT NULL DEFAULT 0,
            desc_text TEXT NOT NULL DEFAULT '',
            disc INTEGER NOT NULL DEFAULT 0,
            duration TEXT NOT NULL DEFAULT '',
            duration_seconds INTEGER NOT NULL DEFAULT 0,
            updated_at_ms INTEGER NOT NULL DEFAULT 0
        );
        CREATE INDEX IF NOT EXISTS idx_episodes_subject_sort ON episodes(subject_id, sort ASC, id ASC);
        CREATE TABLE IF NOT EXISTS episodes_meta (
            subject_id INTEGER PRIMARY KEY,
            fetched_at_ms INTEGER NOT NULL
        );
        CREATE TABLE IF NOT EXISTS episode_watch_states (
            account_id INTEGER NOT NULL,
            subject_id INTEGER NOT NULL,
            episode_id INTEGER NOT NULL,
            status INTEGER NOT NULL DEFAULT 0,
            updated_at_ms INTEGER NOT NULL DEFAULT 0,
            PRIMARY KEY (account_id, episode_id)
        );
        CREATE INDEX IF NOT EXISTS idx_watch_states_account_subject
            ON episode_watch_states(account_id, subject_id);
        CREATE TABLE IF NOT EXISTS calendar_items (
            weekday INTEGER NOT NULL,
            position INTEGER NOT NULL,
            subject_id INTEGER NOT NULL,
            name TEXT NOT NULL DEFAULT '',
            name_cn TEXT NOT NULL DEFAULT '',
            image_large TEXT,
            watchers INTEGER NOT NULL DEFAULT 0,
            updated_at_ms INTEGER NOT NULL DEFAULT 0,
            nsfw INTEGER NOT NULL DEFAULT 0,
            PRIMARY KEY (weekday, subject_id)
        );
        CREATE TABLE IF NOT EXISTS airing_times (
            subject_id INTEGER PRIMARY KEY,
            broadcast_start_ms INTEGER NOT NULL
        );
        CREATE TABLE IF NOT EXISTS airing_time_meta (
            singleton_id INTEGER PRIMARY KEY CHECK (singleton_id = 1),
            refreshed_at_ms INTEGER NOT NULL DEFAULT 0,
            attempted_at_ms INTEGER NOT NULL DEFAULT 0,
            etag TEXT
        );
        CREATE TABLE IF NOT EXISTS subject_sections (
            subject_id INTEGER NOT NULL,
            section TEXT NOT NULL,
            viewer_id INTEGER NOT NULL,
            json TEXT NOT NULL,
            updated_at_ms INTEGER NOT NULL,
            fetched_at_ms INTEGER NOT NULL,
            PRIMARY KEY (subject_id, section, viewer_id)
        );
        CREATE TABLE IF NOT EXISTS home_progress (
            account_id INTEGER NOT NULL,
            subject_id INTEGER NOT NULL,
            subject_type INTEGER NOT NULL,
            eps_json TEXT NOT NULL DEFAULT '[]',
            updated_at_ms INTEGER NOT NULL DEFAULT 0,
            PRIMARY KEY (account_id, subject_id)
        );
        CREATE INDEX IF NOT EXISTS idx_home_progress_account_updated
            ON home_progress(account_id, updated_at_ms DESC);
        CREATE TABLE IF NOT EXISTS account_progress_activity (
            account_id INTEGER PRIMARY KEY,
            updated_at_ms INTEGER NOT NULL
        );
        CREATE TABLE IF NOT EXISTS home_progress_meta (
            account_id INTEGER PRIMARY KEY,
            updated_at_ms INTEGER NOT NULL DEFAULT 0
        );
        CREATE TABLE IF NOT EXISTS users (
            viewer_id INTEGER NOT NULL DEFAULT 0,
            id INTEGER NOT NULL,
            username TEXT NOT NULL,
            nickname TEXT NOT NULL,
            avatar_large TEXT NOT NULL DEFAULT '',
            avatar_medium TEXT NOT NULL DEFAULT '',
            avatar_small TEXT NOT NULL DEFAULT '',
            sign TEXT NOT NULL DEFAULT '',
            site TEXT NOT NULL DEFAULT '',
            location TEXT NOT NULL DEFAULT '',
            bio TEXT NOT NULL DEFAULT '',
            joined_at_ms INTEGER NOT NULL DEFAULT 0,
            subject_stats_json TEXT NOT NULL DEFAULT '{}',
            character_count INTEGER NOT NULL DEFAULT 0,
            person_count INTEGER NOT NULL DEFAULT 0,
            blog_count INTEGER NOT NULL DEFAULT 0,
            friend_count INTEGER NOT NULL DEFAULT 0,
            group_count INTEGER NOT NULL DEFAULT 0,
            index_create_count INTEGER NOT NULL DEFAULT 0,
            index_collect_count INTEGER NOT NULL DEFAULT 0,
            profile_complete INTEGER NOT NULL DEFAULT 0,
            updated_at_ms INTEGER NOT NULL DEFAULT 0,
            PRIMARY KEY (viewer_id, id)
        );
        CREATE INDEX IF NOT EXISTS idx_users_viewer_username ON users(viewer_id, username);
        CREATE TABLE IF NOT EXISTS muted_groups (
            account_id INTEGER NOT NULL,
            name TEXT NOT NULL,
            title TEXT NOT NULL,
            icon TEXT,
            members INTEGER NOT NULL DEFAULT 0,
            muted_at_ms INTEGER NOT NULL,
            PRIMARY KEY (account_id, name)
        );
        CREATE INDEX IF NOT EXISTS idx_muted_groups_account_time
            ON muted_groups(account_id, muted_at_ms DESC);
        CREATE TABLE IF NOT EXISTS pinned_groups (
            account_id INTEGER NOT NULL,
            name TEXT NOT NULL,
            position INTEGER NOT NULL,
            PRIMARY KEY (account_id, name)
        );
        CREATE INDEX IF NOT EXISTS idx_pinned_groups_account_pos
            ON pinned_groups(account_id, position ASC);
        CREATE TABLE IF NOT EXISTS topic_reply_drafts (
            account_id INTEGER NOT NULL,
            topic_type TEXT NOT NULL,
            topic_id INTEGER NOT NULL,
            post_id INTEGER NOT NULL,
            topic_title TEXT NOT NULL,
            reply_to INTEGER NOT NULL,
            floor TEXT,
            quote_author TEXT,
            quote_excerpt TEXT,
            quote TEXT,
            text TEXT NOT NULL,
            updated_at_ms INTEGER NOT NULL,
            PRIMARY KEY (account_id, topic_type, topic_id, post_id)
        );
        CREATE INDEX IF NOT EXISTS idx_topic_reply_drafts_account_updated
            ON topic_reply_drafts(account_id, updated_at_ms DESC);
        CREATE TABLE IF NOT EXISTS post_drafts (
            account_id INTEGER NOT NULL,
            kind TEXT NOT NULL,
            draft_key TEXT NOT NULL,
            title TEXT NOT NULL DEFAULT '',
            text TEXT NOT NULL,
            updated_at_ms INTEGER NOT NULL,
            PRIMARY KEY (account_id, kind, draft_key)
        );
        CREATE TABLE IF NOT EXISTS stats_modules (
            position INTEGER PRIMARY KEY,
            entry_json TEXT NOT NULL
        );
        """

    private let location: Location
    private var db: OpaquePointer?
    private var transactionDepth: Int = 0

    public init(
        location: Location = .inMemory,
        targetSchemaVersion: Int32 = 1,
        migrations: [SchemaMigration] = []
    ) throws {
        self.location = location
        self.db = try Self.openAndInitialize(
            location: location,
            targetSchemaVersion: targetSchemaVersion,
            migrations: migrations
        )
    }

    isolated deinit {
        if let db {
            sqlite3_close_v2(db)
        }
    }

    public static func defaultFileURL() throws -> URL {
        let cachesDir = try FileManager.default.url(
            for: .cachesDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        return cachesDir
            .appending(path: "ChogumiCache", directoryHint: .isDirectory)
            .appending(path: "chogumi_cache.sqlite")
    }

    public func schemaVersion() throws -> Int32 {
        let handle = try requireDB()
        return try Self.readUserVersion(db: handle)
    }

    public func inTransaction<T: Sendable>(
        _ block: (isolated CacheDatabase) throws -> T
    ) throws -> T {
        let handle = try requireDB()
        if transactionDepth == 0 {
            try Self.execute(db: handle, sql: "BEGIN IMMEDIATE;")
            transactionDepth = 1
            do {
                let result = try block(self)
                try Self.execute(db: handle, sql: "COMMIT;")
                transactionDepth = 0
                return result
            } catch {
                try? Self.execute(db: handle, sql: "ROLLBACK;")
                transactionDepth = 0
                throw error
            }
        } else {
            let savepoint = "sp_\(transactionDepth)"
            try Self.execute(db: handle, sql: "SAVEPOINT \(savepoint);")
            transactionDepth += 1
            do {
                let result = try block(self)
                try Self.execute(db: handle, sql: "RELEASE SAVEPOINT \(savepoint);")
                transactionDepth -= 1
                return result
            } catch {
                try? Self.execute(db: handle, sql: "ROLLBACK TO SAVEPOINT \(savepoint);")
                try? Self.execute(db: handle, sql: "RELEASE SAVEPOINT \(savepoint);")
                transactionDepth -= 1
                throw error
            }
        }
    }

    public func executeStatement(_ sql: String) throws {
        let handle = try requireDB()
        try Self.execute(db: handle, sql: sql)
    }

    // MARK: - Fetch Stamps

    public func stamp(viewerId: Int, key: String) throws -> FetchStamp? {
        let handle = try requireDB()
        let sql = """
            SELECT fetched_at_ms, etag
            FROM fetch_stamps
            WHERE viewer_id = ?1 AND resource_key = ?2;
            """
        let stmt = try Self.prepare(db: handle, sql: sql)
        defer { sqlite3_finalize(stmt) }

        guard sqlite3_bind_int64(stmt, 1, Int64(viewerId)) == SQLITE_OK else {
            throw Failure.storage
        }
        try Self.bindText(stmt, index: 2, value: key)

        let step = sqlite3_step(stmt)
        if step == SQLITE_DONE {
            return nil
        }
        guard step == SQLITE_ROW else {
            throw Failure.storage
        }

        let fetchedAt = sqlite3_column_int64(stmt, 0)
        let etag: String? = sqlite3_column_type(stmt, 1) == SQLITE_NULL
            ? nil
            : sqlite3_column_text(stmt, 1).map { String(cString: $0) }
        return FetchStamp(
            viewerId: viewerId,
            resourceKey: key,
            fetchedAtMillis: fetchedAt,
            etag: etag
        )
    }

    public func upsertStamp(
        viewerId: Int,
        key: String,
        fetchedAtMillis: Int64,
        etag: String? = nil
    ) throws {
        let handle = try requireDB()
        let sql = """
            INSERT INTO fetch_stamps (viewer_id, resource_key, fetched_at_ms, etag)
            VALUES (?1, ?2, ?3, ?4)
            ON CONFLICT(viewer_id, resource_key) DO UPDATE SET
                fetched_at_ms = excluded.fetched_at_ms,
                etag = excluded.etag;
            """
        let stmt = try Self.prepare(db: handle, sql: sql)
        defer { sqlite3_finalize(stmt) }

        guard sqlite3_bind_int64(stmt, 1, Int64(viewerId)) == SQLITE_OK else {
            throw Failure.storage
        }
        try Self.bindText(stmt, index: 2, value: key)
        guard sqlite3_bind_int64(stmt, 3, fetchedAtMillis) == SQLITE_OK else {
            throw Failure.storage
        }
        if let etag {
            try Self.bindText(stmt, index: 4, value: etag)
        } else {
            guard sqlite3_bind_null(stmt, 4) == SQLITE_OK else {
                throw Failure.storage
            }
        }

        guard sqlite3_step(stmt) == SQLITE_DONE else {
            throw Failure.storage
        }
    }

    // MARK: - JSON & Payload Cache

    public func readPayload(forKey key: String, viewerId: Int) throws -> CachedJSONRecord? {
        let handle = try requireDB()
        let sql = """
            SELECT payload, updated_at_ms
            FROM json_cache
            WHERE viewer_id = ?1 AND cache_key = ?2;
            """
        let stmt = try Self.prepare(db: handle, sql: sql)
        defer { sqlite3_finalize(stmt) }

        guard sqlite3_bind_int64(stmt, 1, Int64(viewerId)) == SQLITE_OK else {
            throw Failure.storage
        }
        try Self.bindText(stmt, index: 2, value: key)

        let step = sqlite3_step(stmt)
        if step == SQLITE_DONE {
            return nil
        }
        guard step == SQLITE_ROW else {
            throw Failure.storage
        }

        let payload = try Self.readBlob(stmt, column: 0)
        let updatedAt = sqlite3_column_int64(stmt, 1)
        return CachedJSONRecord(
            viewerId: viewerId,
            cacheKey: key,
            payload: payload,
            updatedAtMillis: updatedAt
        )
    }

    public func writePayload(
        _ payload: Data,
        forKey key: String,
        viewerId: Int,
        updatedAtMillis: Int64
    ) throws {
        let handle = try requireDB()
        let sql = """
            INSERT INTO json_cache (viewer_id, cache_key, payload, updated_at_ms)
            VALUES (?1, ?2, ?3, ?4)
            ON CONFLICT(viewer_id, cache_key) DO UPDATE SET
                payload = excluded.payload,
                updated_at_ms = excluded.updated_at_ms;
            """
        let stmt = try Self.prepare(db: handle, sql: sql)
        defer { sqlite3_finalize(stmt) }

        guard sqlite3_bind_int64(stmt, 1, Int64(viewerId)) == SQLITE_OK else {
            throw Failure.storage
        }
        try Self.bindText(stmt, index: 2, value: key)
        try Self.bindBlob(stmt, index: 3, data: payload)
        guard sqlite3_bind_int64(stmt, 4, updatedAtMillis) == SQLITE_OK else {
            throw Failure.storage
        }

        guard sqlite3_step(stmt) == SQLITE_DONE else {
            throw Failure.storage
        }
    }

    public func readJSON<Value: Decodable>(
        _ type: Value.Type,
        forKey key: String,
        viewerId: Int
    ) throws -> (value: Value, updatedAtMillis: Int64)? {
        guard let record = try readPayload(forKey: key, viewerId: viewerId) else {
            return nil
        }
        do {
            let decoded = try JSONDecoder().decode(type, from: record.payload)
            return (decoded, record.updatedAtMillis)
        } catch {
            throw Failure.badResponse
        }
    }

    public func writeJSON<Value: Encodable>(
        _ value: Value,
        forKey key: String,
        viewerId: Int,
        updatedAtMillis: Int64
    ) throws {
        let data: Data
        do {
            data = try JSONEncoder().encode(value)
        } catch {
            throw Failure.storage
        }
        try writePayload(data, forKey: key, viewerId: viewerId, updatedAtMillis: updatedAtMillis)
    }

    public func clearViewer(_ viewerId: Int) throws {
        try inTransaction { database in
            let handle = try database.requireDB()
            for table in ["fetch_stamps", "json_cache", "users"] {
                let stmt = try Self.prepare(db: handle, sql: "DELETE FROM \(table) WHERE viewer_id = ?1;")
                defer { sqlite3_finalize(stmt) }
                guard sqlite3_bind_int64(stmt, 1, Int64(viewerId)) == SQLITE_OK,
                      sqlite3_step(stmt) == SQLITE_DONE else {
                    throw Failure.storage
                }
            }
        }
    }

    // MARK: - Internal SQLite Helpers

    func requireDB() throws -> OpaquePointer {
        guard let db else { throw Failure.storage }
        return db
    }

    private static func openAndInitialize(
        location: Location,
        targetSchemaVersion: Int32,
        migrations: [SchemaMigration]
    ) throws -> OpaquePointer {
        guard targetSchemaVersion >= baseSchemaVersion else {
            throw Failure.storage
        }

        var handle = try openRaw(location: location)
        do {
            try applyPragmas(db: handle, location: location)
            let storedVersion = try readUserVersion(db: handle)

            if storedVersion > targetSchemaVersion {
                sqlite3_close_v2(handle)
                if case .file(let url) = location {
                    removeDatabaseFiles(at: url)
                }
                handle = try openRaw(location: location)
                try applyPragmas(db: handle, location: location)
                try initializeFreshSchema(
                    db: handle,
                    targetSchemaVersion: targetSchemaVersion,
                    migrations: migrations
                )
            } else if storedVersion == 0 {
                try initializeFreshSchema(
                    db: handle,
                    targetSchemaVersion: targetSchemaVersion,
                    migrations: migrations
                )
            } else {
                try ensureBaseSchemaCompatibility(db: handle)
                if storedVersion < targetSchemaVersion {
                    try runMigrations(
                        db: handle,
                        from: storedVersion,
                        to: targetSchemaVersion,
                        migrations: migrations
                    )
                }
            }

            if case .file(let url) = location {
                excludeFromBackup(at: url)
            }
            return handle
        } catch {
            sqlite3_close_v2(handle)
            throw error
        }
    }

    private static func openRaw(location: Location) throws -> OpaquePointer {
        let path: String
        switch location {
        case .inMemory:
            path = ":memory:"
        case .file(let url):
            let parent = url.deletingLastPathComponent()
            if !FileManager.default.fileExists(atPath: parent.path(percentEncoded: false)) {
                do {
                    try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
                    var dirValues = URLResourceValues()
                    dirValues.isExcludedFromBackup = true
                    var mutableParent = parent
                    try mutableParent.setResourceValues(dirValues)
                } catch {
                    throw Failure.storage
                }
            }
            path = url.path(percentEncoded: false)
        }

        var rawDB: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        let rc = sqlite3_open_v2(path, &rawDB, flags, nil)
        guard rc == SQLITE_OK, let opened = rawDB else {
            if let rawDB { sqlite3_close_v2(rawDB) }
            throw Failure.storage
        }
        return opened
    }

    private static func applyPragmas(db: OpaquePointer, location: Location) throws {
        if case .file = location {
            try execute(db: db, sql: "PRAGMA journal_mode = WAL;")
        }
        try execute(db: db, sql: "PRAGMA synchronous = NORMAL;")
        try execute(db: db, sql: "PRAGMA foreign_keys = ON;")
    }

    private static func initializeFreshSchema(
        db: OpaquePointer,
        targetSchemaVersion: Int32,
        migrations: [SchemaMigration]
    ) throws {
        try execute(db: db, sql: "BEGIN IMMEDIATE;")
        do {
            try execute(db: db, sql: baseSchemaSQL)
            if targetSchemaVersion > baseSchemaVersion {
                try applyMigrationSteps(
                    db: db,
                    from: baseSchemaVersion,
                    to: targetSchemaVersion,
                    migrations: migrations
                )
            }
            try execute(db: db, sql: "PRAGMA user_version = \(targetSchemaVersion);")
            try execute(db: db, sql: "COMMIT;")
        } catch {
            try? execute(db: db, sql: "ROLLBACK;")
            throw error
        }
    }

    private static func ensureBaseSchemaCompatibility(db: OpaquePointer) throws {
        try execute(db: db, sql: "BEGIN IMMEDIATE;")
        do {
            if try tableExists(db: db, table: "users"),
               try !tableHasColumn(db: db, table: "users", column: "viewer_id") {
                try execute(db: db, sql: "DROP TABLE users;")
            }
            try execute(db: db, sql: baseSchemaSQL)
            if try !tableHasColumn(db: db, table: "tag_catalog_meta", column: "retry_after_ms") {
                try execute(
                    db: db,
                    sql: "ALTER TABLE tag_catalog_meta ADD COLUMN retry_after_ms INTEGER NOT NULL DEFAULT 0;"
                )
            }
            try execute(db: db, sql: "COMMIT;")
        } catch {
            try? execute(db: db, sql: "ROLLBACK;")
            throw error
        }
    }

    private static func tableExists(db: OpaquePointer, table: String) throws -> Bool {
        let stmt = try prepare(
            db: db,
            sql: "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?1 LIMIT 1;"
        )
        defer { sqlite3_finalize(stmt) }
        try bindText(stmt, index: 1, value: table)
        let step = sqlite3_step(stmt)
        if step == SQLITE_DONE { return false }
        guard step == SQLITE_ROW else { throw Failure.storage }
        return true
    }

    private static func tableHasColumn(db: OpaquePointer, table: String, column: String) throws -> Bool {
        let stmt = try prepare(db: db, sql: "PRAGMA table_info(\(table));")
        defer { sqlite3_finalize(stmt) }
        while true {
            let step = sqlite3_step(stmt)
            if step == SQLITE_DONE { return false }
            guard step == SQLITE_ROW else { throw Failure.storage }
            if readText(stmt, column: 1) == column {
                return true
            }
        }
    }

    private static func runMigrations(
        db: OpaquePointer,
        from storedVersion: Int32,
        to targetVersion: Int32,
        migrations: [SchemaMigration]
    ) throws {
        try execute(db: db, sql: "BEGIN IMMEDIATE;")
        do {
            try applyMigrationSteps(
                db: db,
                from: storedVersion,
                to: targetVersion,
                migrations: migrations
            )
            try execute(db: db, sql: "PRAGMA user_version = \(targetVersion);")
            try execute(db: db, sql: "COMMIT;")
        } catch {
            try? execute(db: db, sql: "ROLLBACK;")
            throw error
        }
    }

    private static func applyMigrationSteps(
        db: OpaquePointer,
        from startVersion: Int32,
        to targetVersion: Int32,
        migrations: [SchemaMigration]
    ) throws {
        var version = startVersion
        while version < targetVersion {
            let nextVersion = version + 1
            guard let migration = migrations.first(where: {
                $0.fromVersion == version && $0.toVersion == nextVersion
            }) else {
                throw Failure.storage
            }
            for sql in migration.statements {
                try execute(db: db, sql: sql)
            }
            version = nextVersion
        }
    }

    private static func readUserVersion(db: OpaquePointer) throws -> Int32 {
        let stmt = try prepare(db: db, sql: "PRAGMA user_version;")
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else {
            throw Failure.storage
        }
        return sqlite3_column_int(stmt, 0)
    }

    private static func removeDatabaseFiles(at url: URL) {
        let basePath = url.path(percentEncoded: false)
        for path in [basePath, "\(basePath)-wal", "\(basePath)-shm"] {
            try? FileManager.default.removeItem(atPath: path)
        }
    }

    private static func excludeFromBackup(at url: URL) {
        let basePath = url.path(percentEncoded: false)
        for path in [basePath, "\(basePath)-wal", "\(basePath)-shm"] {
            guard FileManager.default.fileExists(atPath: path) else { continue }
            var fileURL = URL(filePath: path)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? fileURL.setResourceValues(values)
        }
    }

    static func prepare(db: OpaquePointer, sql: String) throws -> OpaquePointer {
        var stmt: OpaquePointer?
        let rc = sqlite3_prepare_v2(db, sql, -1, &stmt, nil)
        guard rc == SQLITE_OK, let prepared = stmt else {
            throw Failure.storage
        }
        return prepared
    }

    static func execute(db: OpaquePointer, sql: String) throws {
        let rc = sqlite3_exec(db, sql, nil, nil, nil)
        guard rc == SQLITE_OK else {
            throw Failure.storage
        }
    }

    static func bindText(_ stmt: OpaquePointer, index: Int32, value: String) throws {
        let bytes = Array(value.utf8)
        let rc: Int32
        if bytes.isEmpty {
            rc = sqlite3_bind_text(stmt, index, "", 0, sqliteTransient)
        } else {
            rc = bytes.withUnsafeBufferPointer { buffer in
                let pointer = UnsafeRawPointer(buffer.baseAddress!).assumingMemoryBound(to: CChar.self)
                return sqlite3_bind_text(stmt, index, pointer, Int32(bytes.count), sqliteTransient)
            }
        }
        guard rc == SQLITE_OK else {
            throw Failure.storage
        }
    }

    static func bindNullableText(_ stmt: OpaquePointer, index: Int32, value: String?) throws {
        if let value {
            try bindText(stmt, index: index, value: value)
        } else if sqlite3_bind_null(stmt, index) != SQLITE_OK {
            throw Failure.storage
        }
    }

    static func bindNullableInt(_ stmt: OpaquePointer, index: Int32, value: Int?) throws {
        if let value {
            guard sqlite3_bind_int64(stmt, index, Int64(value)) == SQLITE_OK else {
                throw Failure.storage
            }
        } else if sqlite3_bind_null(stmt, index) != SQLITE_OK {
            throw Failure.storage
        }
    }

    static func readText(_ stmt: OpaquePointer, column: Int32) -> String? {
        guard sqlite3_column_type(stmt, column) != SQLITE_NULL,
              let pointer = sqlite3_column_text(stmt, column) else {
            return nil
        }
        return String(cString: pointer)
    }

    static func readNullableInt(_ stmt: OpaquePointer, column: Int32) -> Int? {
        sqlite3_column_type(stmt, column) == SQLITE_NULL ? nil : Int(sqlite3_column_int64(stmt, column))
    }

    private static func bindBlob(_ stmt: OpaquePointer, index: Int32, data: Data) throws {
        let rc: Int32
        if data.isEmpty {
            rc = sqlite3_bind_zeroblob(stmt, index, 0)
        } else {
            rc = data.withUnsafeBytes { buffer in
                sqlite3_bind_blob(stmt, index, buffer.baseAddress, Int32(buffer.count), sqliteTransient)
            }
        }
        guard rc == SQLITE_OK else {
            throw Failure.storage
        }
    }

    private static func readBlob(_ stmt: OpaquePointer, column: Int32) throws -> Data {
        guard sqlite3_column_type(stmt, column) != SQLITE_NULL else {
            throw Failure.storage
        }
        let count = Int(sqlite3_column_bytes(stmt, column))
        if count == 0 {
            return Data()
        }
        guard let pointer = sqlite3_column_blob(stmt, column) else {
            throw Failure.storage
        }
        return Data(bytes: pointer, count: count)
    }
}
