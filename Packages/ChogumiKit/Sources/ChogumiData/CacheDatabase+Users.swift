import ChogumiModel
import Foundation
import SQLite3

/// 本地 SQLite `users` 表行记录（按 `viewerId` 隔离，缓存基础资料与 p1 扩展统计，带 `profileComplete` 与 `updatedAtMillis` TTL 戳）。
public struct UserRecord: Sendable, Equatable {
    public let viewerId: Int
    public let id: Int
    public let username: String
    public let nickname: String
    public let avatarLarge: String
    public let avatarMedium: String
    public let avatarSmall: String
    public let sign: String
    public let site: String
    public let location: String
    public let bio: String
    public let joinedAtMillis: Int64
    public let subjectStats: [SubjectType: [CollectionType: Int]]
    public let characterCount: Int
    public let personCount: Int
    public let blogCount: Int
    public let friendCount: Int
    public let groupCount: Int
    public let indexCreateCount: Int
    public let indexCollectCount: Int
    public let profileComplete: Bool
    public let updatedAtMillis: Int64

    public init(
        viewerId: Int = 0,
        id: Int,
        username: String,
        nickname: String,
        avatarLarge: String = "",
        avatarMedium: String = "",
        avatarSmall: String = "",
        sign: String = "",
        site: String = "",
        location: String = "",
        bio: String = "",
        joinedAtMillis: Int64 = 0,
        subjectStats: [SubjectType: [CollectionType: Int]] = [:],
        characterCount: Int = 0,
        personCount: Int = 0,
        blogCount: Int = 0,
        friendCount: Int = 0,
        groupCount: Int = 0,
        indexCreateCount: Int = 0,
        indexCollectCount: Int = 0,
        profileComplete: Bool = false,
        updatedAtMillis: Int64
    ) {
        self.viewerId = viewerId
        self.id = id
        self.username = username
        self.nickname = nickname
        self.avatarLarge = avatarLarge
        self.avatarMedium = avatarMedium
        self.avatarSmall = avatarSmall
        self.sign = sign
        self.site = site
        self.location = location
        self.bio = bio
        self.joinedAtMillis = joinedAtMillis
        self.subjectStats = subjectStats
        self.characterCount = characterCount
        self.personCount = personCount
        self.blogCount = blogCount
        self.friendCount = friendCount
        self.groupCount = groupCount
        self.indexCreateCount = indexCreateCount
        self.indexCollectCount = indexCollectCount
        self.profileComplete = profileComplete
        self.updatedAtMillis = updatedAtMillis
    }

    public func toBo() -> UserBo {
        UserBo(
            id: id,
            username: username,
            nickname: nickname,
            avatarLarge: avatarLarge,
            avatarMedium: avatarMedium,
            avatarSmall: avatarSmall,
            sign: sign,
            site: site,
            location: location,
            bio: bio,
            joinedAtMillis: joinedAtMillis,
            subjectStats: subjectStats,
            characterCount: characterCount,
            personCount: personCount,
            blogCount: blogCount,
            friendCount: friendCount,
            groupCount: groupCount,
            indexCreateCount: indexCreateCount,
            indexCollectCount: indexCollectCount
        )
    }
}

public extension UserBo {
    func toRecord(
        viewerId: Int = 0,
        profileComplete: Bool = false,
        updatedAtMillis: Int64
    ) -> UserRecord {
        UserRecord(
            viewerId: viewerId,
            id: id,
            username: username,
            nickname: nickname,
            avatarLarge: avatarLarge,
            avatarMedium: avatarMedium,
            avatarSmall: avatarSmall,
            sign: sign,
            site: site,
            location: location,
            bio: bio,
            joinedAtMillis: joinedAtMillis,
            subjectStats: subjectStats,
            characterCount: characterCount,
            personCount: personCount,
            blogCount: blogCount,
            friendCount: friendCount,
            groupCount: groupCount,
            indexCreateCount: indexCreateCount,
            indexCollectCount: indexCollectCount,
            profileComplete: profileComplete,
            updatedAtMillis: updatedAtMillis
        )
    }
}

public extension CacheDatabase {
    func user(viewerId: Int, id: Int) throws -> UserRecord? {
        let handle = try requireDB()
        let sql = """
            SELECT viewer_id, id, username, nickname, avatar_large, avatar_medium, avatar_small, sign,
                   site, location, bio, joined_at_ms, subject_stats_json,
                   character_count, person_count, blog_count, friend_count, group_count,
                   index_create_count, index_collect_count, profile_complete, updated_at_ms
            FROM users
            WHERE viewer_id = ?1 AND id = ?2;
            """
        let stmt = try Self.prepare(db: handle, sql: sql)
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_bind_int64(stmt, 1, Int64(viewerId)) == SQLITE_OK,
              sqlite3_bind_int64(stmt, 2, Int64(id)) == SQLITE_OK else {
            throw Failure.storage
        }
        return try readSingleUser(stmt)
    }

    func user(viewerId: Int, username: String) throws -> UserRecord? {
        let handle = try requireDB()
        let sql = """
            SELECT viewer_id, id, username, nickname, avatar_large, avatar_medium, avatar_small, sign,
                   site, location, bio, joined_at_ms, subject_stats_json,
                   character_count, person_count, blog_count, friend_count, group_count,
                   index_create_count, index_collect_count, profile_complete, updated_at_ms
            FROM users
            WHERE viewer_id = ?1 AND username = ?2;
            """
        let stmt = try Self.prepare(db: handle, sql: sql)
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_bind_int64(stmt, 1, Int64(viewerId)) == SQLITE_OK else {
            throw Failure.storage
        }
        try Self.bindText(stmt, index: 2, value: username)
        return try readSingleUser(stmt)
    }

    func upsertUser(_ record: UserRecord) throws {
        let handle = try requireDB()
        let sql = """
            INSERT INTO users (
                viewer_id, id, username, nickname, avatar_large, avatar_medium, avatar_small, sign,
                site, location, bio, joined_at_ms, subject_stats_json,
                character_count, person_count, blog_count, friend_count, group_count,
                index_create_count, index_collect_count, profile_complete, updated_at_ms
            )
            VALUES (
                ?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8,
                ?9, ?10, ?11, ?12, ?13,
                ?14, ?15, ?16, ?17, ?18,
                ?19, ?20, ?21, ?22
            )
            ON CONFLICT(viewer_id, id) DO UPDATE SET
                username = excluded.username,
                nickname = excluded.nickname,
                avatar_large = excluded.avatar_large,
                avatar_medium = excluded.avatar_medium,
                avatar_small = excluded.avatar_small,
                sign = excluded.sign,
                site = excluded.site,
                location = excluded.location,
                bio = excluded.bio,
                joined_at_ms = excluded.joined_at_ms,
                subject_stats_json = excluded.subject_stats_json,
                character_count = excluded.character_count,
                person_count = excluded.person_count,
                blog_count = excluded.blog_count,
                friend_count = excluded.friend_count,
                group_count = excluded.group_count,
                index_create_count = excluded.index_create_count,
                index_collect_count = excluded.index_collect_count,
                profile_complete = excluded.profile_complete,
                updated_at_ms = excluded.updated_at_ms;
            """
        let stmt = try Self.prepare(db: handle, sql: sql)
        defer { sqlite3_finalize(stmt) }

        let statsJSON = Self.encodeSubjectStats(record.subjectStats)
        guard sqlite3_bind_int64(stmt, 1, Int64(record.viewerId)) == SQLITE_OK,
              sqlite3_bind_int64(stmt, 2, Int64(record.id)) == SQLITE_OK else {
            throw Failure.storage
        }
        try Self.bindText(stmt, index: 3, value: record.username)
        try Self.bindText(stmt, index: 4, value: record.nickname)
        try Self.bindText(stmt, index: 5, value: record.avatarLarge)
        try Self.bindText(stmt, index: 6, value: record.avatarMedium)
        try Self.bindText(stmt, index: 7, value: record.avatarSmall)
        try Self.bindText(stmt, index: 8, value: record.sign)
        try Self.bindText(stmt, index: 9, value: record.site)
        try Self.bindText(stmt, index: 10, value: record.location)
        try Self.bindText(stmt, index: 11, value: record.bio)
        guard sqlite3_bind_int64(stmt, 12, record.joinedAtMillis) == SQLITE_OK else {
            throw Failure.storage
        }
        try Self.bindText(stmt, index: 13, value: statsJSON)
        guard sqlite3_bind_int64(stmt, 14, Int64(record.characterCount)) == SQLITE_OK,
              sqlite3_bind_int64(stmt, 15, Int64(record.personCount)) == SQLITE_OK,
              sqlite3_bind_int64(stmt, 16, Int64(record.blogCount)) == SQLITE_OK,
              sqlite3_bind_int64(stmt, 17, Int64(record.friendCount)) == SQLITE_OK,
              sqlite3_bind_int64(stmt, 18, Int64(record.groupCount)) == SQLITE_OK,
              sqlite3_bind_int64(stmt, 19, Int64(record.indexCreateCount)) == SQLITE_OK,
              sqlite3_bind_int64(stmt, 20, Int64(record.indexCollectCount)) == SQLITE_OK,
              sqlite3_bind_int64(stmt, 21, record.profileComplete ? 1 : 0) == SQLITE_OK,
              sqlite3_bind_int64(stmt, 22, record.updatedAtMillis) == SQLITE_OK,
              sqlite3_step(stmt) == SQLITE_DONE else {
            throw Failure.storage
        }
    }

    /// 标记指定缓存用户记录为过期（保留展示字段供 SWR 首帧使用，但强制下次读取在后台重拉）。
    func markUserStale(viewerId: Int, id: Int) throws {
        let handle = try requireDB()
        let sql = "UPDATE users SET updated_at_ms = 0 WHERE viewer_id = ?1 AND id = ?2;"
        let stmt = try Self.prepare(db: handle, sql: sql)
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_bind_int64(stmt, 1, Int64(viewerId)) == SQLITE_OK,
              sqlite3_bind_int64(stmt, 2, Int64(id)) == SQLITE_OK,
              sqlite3_step(stmt) == SQLITE_DONE else {
            throw Failure.storage
        }
    }

    /// 资料修改成功后同步更新本地缓存行中的可编辑字段并置为过期，避免短时间内读取到旧昵称/签名/头像。
    func updateCachedUserProfile(viewerId: Int, profile: UserBo) throws {
        let handle = try requireDB()
        let sql = """
            UPDATE users
            SET nickname = ?3,
                avatar_large = ?4,
                avatar_medium = ?5,
                avatar_small = ?6,
                sign = ?7,
                bio = ?8,
                updated_at_ms = 0
            WHERE viewer_id = ?1 AND id = ?2;
            """
        let stmt = try Self.prepare(db: handle, sql: sql)
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_bind_int64(stmt, 1, Int64(viewerId)) == SQLITE_OK,
              sqlite3_bind_int64(stmt, 2, Int64(profile.id)) == SQLITE_OK else {
            throw Failure.storage
        }
        try Self.bindText(stmt, index: 3, value: profile.nickname)
        try Self.bindText(stmt, index: 4, value: profile.avatarLarge)
        try Self.bindText(stmt, index: 5, value: profile.avatarMedium)
        try Self.bindText(stmt, index: 6, value: profile.avatarSmall)
        try Self.bindText(stmt, index: 7, value: profile.sign)
        try Self.bindText(stmt, index: 8, value: profile.bio)
        guard sqlite3_step(stmt) == SQLITE_DONE else {
            throw Failure.storage
        }
    }

    private func readSingleUser(_ stmt: OpaquePointer) throws -> UserRecord? {
        let step = sqlite3_step(stmt)
        if step == SQLITE_DONE { return nil }
        guard step == SQLITE_ROW else { throw Failure.storage }
        return UserRecord(
            viewerId: Int(sqlite3_column_int64(stmt, 0)),
            id: Int(sqlite3_column_int64(stmt, 1)),
            username: Self.readText(stmt, column: 2) ?? "",
            nickname: Self.readText(stmt, column: 3) ?? "",
            avatarLarge: Self.readText(stmt, column: 4) ?? "",
            avatarMedium: Self.readText(stmt, column: 5) ?? "",
            avatarSmall: Self.readText(stmt, column: 6) ?? "",
            sign: Self.readText(stmt, column: 7) ?? "",
            site: Self.readText(stmt, column: 8) ?? "",
            location: Self.readText(stmt, column: 9) ?? "",
            bio: Self.readText(stmt, column: 10) ?? "",
            joinedAtMillis: sqlite3_column_int64(stmt, 11),
            subjectStats: Self.decodeSubjectStats(Self.readText(stmt, column: 12) ?? "{}"),
            characterCount: Int(sqlite3_column_int64(stmt, 13)),
            personCount: Int(sqlite3_column_int64(stmt, 14)),
            blogCount: Int(sqlite3_column_int64(stmt, 15)),
            friendCount: Int(sqlite3_column_int64(stmt, 16)),
            groupCount: Int(sqlite3_column_int64(stmt, 17)),
            indexCreateCount: Int(sqlite3_column_int64(stmt, 18)),
            indexCollectCount: Int(sqlite3_column_int64(stmt, 19)),
            profileComplete: sqlite3_column_int64(stmt, 20) != 0,
            updatedAtMillis: sqlite3_column_int64(stmt, 21)
        )
    }

    private static func encodeSubjectStats(_ stats: [SubjectType: [CollectionType: Int]]) -> String {
        guard !stats.isEmpty else { return "{}" }
        var raw: [String: [String: Int]] = [:]
        raw.reserveCapacity(stats.count)
        for (subjectType, buckets) in stats {
            var inner: [String: Int] = [:]
            inner.reserveCapacity(buckets.count)
            for (collectionType, count) in buckets {
                inner[String(collectionType.rawValue)] = count
            }
            raw[String(subjectType.rawValue)] = inner
        }
        guard let data = try? JSONEncoder().encode(raw),
              let string = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return string
    }

    private static func decodeSubjectStats(_ json: String) -> [SubjectType: [CollectionType: Int]] {
        guard let data = json.data(using: .utf8),
              let raw = try? JSONDecoder().decode([String: [String: Int]].self, from: data) else {
            return [:]
        }
        var mapped: [SubjectType: [CollectionType: Int]] = [:]
        for (typeKey, buckets) in raw {
            guard let typeRaw = Int(typeKey), let subjectType = SubjectType(rawValue: typeRaw) else {
                continue
            }
            var inner: [CollectionType: Int] = [:]
            for (bucketKey, count) in buckets {
                guard let bucketRaw = Int(bucketKey), let collectionType = CollectionType(rawValue: bucketRaw) else {
                    continue
                }
                inner[collectionType] = count
            }
            if !inner.isEmpty {
                mapped[subjectType] = inner
            }
        }
        return mapped
    }
}
