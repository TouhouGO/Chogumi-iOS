import ChogumiModel
import Foundation
import SQLite3

public extension CacheDatabase {
    // MARK: - 屏蔽小组

    func mutedGroups(accountId: Int) throws -> [GroupSummaryBo] {
        let handle = try requireDB()
        let sql = """
            SELECT name, title, icon, members
            FROM muted_groups
            WHERE account_id = ?1
            ORDER BY muted_at_ms DESC, name ASC;
            """
        let stmt = try Self.prepare(db: handle, sql: sql)
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_bind_int64(stmt, 1, Int64(accountId)) == SQLITE_OK else {
            throw Failure.storage
        }
        var results: [GroupSummaryBo] = []
        while true {
            let step = sqlite3_step(stmt)
            if step == SQLITE_DONE { break }
            guard step == SQLITE_ROW else { throw Failure.storage }
            results.append(
                GroupSummaryBo(
                    name: Self.readText(stmt, column: 0) ?? "",
                    title: Self.readText(stmt, column: 1) ?? "",
                    icon: Self.readText(stmt, column: 2),
                    members: Int(sqlite3_column_int64(stmt, 3))
                )
            )
        }
        return results
    }

    func upsertMutedGroup(accountId: Int, group: GroupSummaryBo, mutedAtMillis: Int64) throws {
        let handle = try requireDB()
        let sql = """
            INSERT INTO muted_groups (account_id, name, title, icon, members, muted_at_ms)
            VALUES (?1, ?2, ?3, ?4, ?5, ?6)
            ON CONFLICT(account_id, name) DO UPDATE SET
                title = excluded.title,
                icon = excluded.icon,
                members = excluded.members,
                muted_at_ms = excluded.muted_at_ms;
            """
        let stmt = try Self.prepare(db: handle, sql: sql)
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_bind_int64(stmt, 1, Int64(accountId)) == SQLITE_OK else {
            throw Failure.storage
        }
        try Self.bindText(stmt, index: 2, value: group.name)
        try Self.bindText(stmt, index: 3, value: group.title)
        try Self.bindNullableText(stmt, index: 4, value: group.icon)
        guard sqlite3_bind_int64(stmt, 5, Int64(group.members)) == SQLITE_OK,
              sqlite3_bind_int64(stmt, 6, mutedAtMillis) == SQLITE_OK,
              sqlite3_step(stmt) == SQLITE_DONE else {
            throw Failure.storage
        }
    }

    func deleteMutedGroup(accountId: Int, name: String) throws {
        let handle = try requireDB()
        let sql = "DELETE FROM muted_groups WHERE account_id = ?1 AND name = ?2;"
        let stmt = try Self.prepare(db: handle, sql: sql)
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_bind_int64(stmt, 1, Int64(accountId)) == SQLITE_OK else {
            throw Failure.storage
        }
        try Self.bindText(stmt, index: 2, value: name)
        guard sqlite3_step(stmt) == SQLITE_DONE else {
            throw Failure.storage
        }
    }

    // MARK: - 置顶小组

    func pinnedGroupNames(accountId: Int) throws -> [String] {
        let handle = try requireDB()
        let sql = """
            SELECT name
            FROM pinned_groups
            WHERE account_id = ?1
            ORDER BY position ASC, name ASC;
            """
        let stmt = try Self.prepare(db: handle, sql: sql)
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_bind_int64(stmt, 1, Int64(accountId)) == SQLITE_OK else {
            throw Failure.storage
        }
        var names: [String] = []
        while true {
            let step = sqlite3_step(stmt)
            if step == SQLITE_DONE { break }
            guard step == SQLITE_ROW else { throw Failure.storage }
            if let name = Self.readText(stmt, column: 0), !name.isEmpty {
                names.append(name)
            }
        }
        return names
    }

    func setPinnedGroup(accountId: Int, name: String, pinned: Bool) throws {
        try inTransaction { database in
            let current = try database.pinnedGroupNames(accountId: accountId)
            let rest = current.filter { $0 != name }
            let updated = pinned ? ([name] + rest) : rest
            try database.replacePinnedGroupNames(accountId: accountId, names: updated)
        }
    }

    func replacePinnedGroupNames(accountId: Int, names: [String]) throws {
        try inTransaction { database in
            let handle = try database.requireDB()
            let deleteStmt = try Self.prepare(db: handle, sql: "DELETE FROM pinned_groups WHERE account_id = ?1;")
            defer { sqlite3_finalize(deleteStmt) }
            guard sqlite3_bind_int64(deleteStmt, 1, Int64(accountId)) == SQLITE_OK,
                  sqlite3_step(deleteStmt) == SQLITE_DONE else {
                throw Failure.storage
            }

            let insertSQL = "INSERT INTO pinned_groups (account_id, name, position) VALUES (?1, ?2, ?3);"
            let insertStmt = try Self.prepare(db: handle, sql: insertSQL)
            defer { sqlite3_finalize(insertStmt) }
            for (index, name) in names.enumerated() {
                sqlite3_reset(insertStmt)
                sqlite3_clear_bindings(insertStmt)
                guard sqlite3_bind_int64(insertStmt, 1, Int64(accountId)) == SQLITE_OK else {
                    throw Failure.storage
                }
                try Self.bindText(insertStmt, index: 2, value: name)
                guard sqlite3_bind_int64(insertStmt, 3, Int64(index)) == SQLITE_OK,
                      sqlite3_step(insertStmt) == SQLITE_DONE else {
                    throw Failure.storage
                }
            }
        }
    }

    // MARK: - 话题回复草稿

    func topicReplyDrafts(accountId: Int) throws -> [TopicReplyDraft] {
        let handle = try requireDB()
        let sql = """
            SELECT topic_type, topic_id, topic_title, post_id, reply_to, floor,
                   quote_author, quote_excerpt, quote, text, updated_at_ms
            FROM topic_reply_drafts
            WHERE account_id = ?1
            ORDER BY updated_at_ms DESC;
            """
        let stmt = try Self.prepare(db: handle, sql: sql)
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_bind_int64(stmt, 1, Int64(accountId)) == SQLITE_OK else {
            throw Failure.storage
        }
        var drafts: [TopicReplyDraft] = []
        while true {
            let step = sqlite3_step(stmt)
            if step == SQLITE_DONE { break }
            guard step == SQLITE_ROW else { throw Failure.storage }
            // 未知话题类型（未来版本写入）跳过不显示也不删除。
            if let draft = Self.readTopicReplyDraftRow(stmt) {
                drafts.append(draft)
            }
        }
        return drafts
    }

    func topicReplyDraft(
        accountId: Int,
        topicType: TopicType,
        topicId: Int,
        postId: Int
    ) throws -> TopicReplyDraft? {
        let handle = try requireDB()
        let sql = """
            SELECT topic_type, topic_id, topic_title, post_id, reply_to, floor,
                   quote_author, quote_excerpt, quote, text, updated_at_ms
            FROM topic_reply_drafts
            WHERE account_id = ?1 AND topic_type = ?2 AND topic_id = ?3 AND post_id = ?4;
            """
        let stmt = try Self.prepare(db: handle, sql: sql)
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_bind_int64(stmt, 1, Int64(accountId)) == SQLITE_OK else {
            throw Failure.storage
        }
        try Self.bindText(stmt, index: 2, value: topicType.rawValue)
        guard sqlite3_bind_int64(stmt, 3, Int64(topicId)) == SQLITE_OK,
              sqlite3_bind_int64(stmt, 4, Int64(postId)) == SQLITE_OK else {
            throw Failure.storage
        }
        let step = sqlite3_step(stmt)
        if step == SQLITE_DONE { return nil }
        guard step == SQLITE_ROW else { throw Failure.storage }
        return Self.readTopicReplyDraftRow(stmt)
    }

    func upsertTopicReplyDraft(accountId: Int, draft: TopicReplyDraft) throws {
        let handle = try requireDB()
        let sql = """
            INSERT INTO topic_reply_drafts (
                account_id, topic_type, topic_id, post_id, topic_title, reply_to,
                floor, quote_author, quote_excerpt, quote, text, updated_at_ms
            )
            VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12)
            ON CONFLICT(account_id, topic_type, topic_id, post_id) DO UPDATE SET
                topic_title = excluded.topic_title,
                reply_to = excluded.reply_to,
                floor = excluded.floor,
                quote_author = excluded.quote_author,
                quote_excerpt = excluded.quote_excerpt,
                quote = excluded.quote,
                text = excluded.text,
                updated_at_ms = excluded.updated_at_ms;
            """
        let stmt = try Self.prepare(db: handle, sql: sql)
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_bind_int64(stmt, 1, Int64(accountId)) == SQLITE_OK else {
            throw Failure.storage
        }
        try Self.bindText(stmt, index: 2, value: draft.topicType.rawValue)
        guard sqlite3_bind_int64(stmt, 3, Int64(draft.topicId)) == SQLITE_OK,
              sqlite3_bind_int64(stmt, 4, Int64(draft.postId)) == SQLITE_OK else {
            throw Failure.storage
        }
        try Self.bindText(stmt, index: 5, value: draft.topicTitle)
        guard sqlite3_bind_int64(stmt, 6, Int64(draft.replyTo)) == SQLITE_OK else {
            throw Failure.storage
        }
        try Self.bindNullableText(stmt, index: 7, value: draft.floor)
        try Self.bindNullableText(stmt, index: 8, value: draft.quoteAuthor)
        try Self.bindNullableText(stmt, index: 9, value: draft.quoteExcerpt)
        try Self.bindNullableText(stmt, index: 10, value: draft.quote)
        try Self.bindText(stmt, index: 11, value: draft.text)
        guard sqlite3_bind_int64(stmt, 12, draft.updatedAtMillis) == SQLITE_OK,
              sqlite3_step(stmt) == SQLITE_DONE else {
            throw Failure.storage
        }
    }

    func deleteTopicReplyDraft(
        accountId: Int,
        topicType: TopicType,
        topicId: Int,
        postId: Int
    ) throws {
        let handle = try requireDB()
        let sql = """
            DELETE FROM topic_reply_drafts
            WHERE account_id = ?1 AND topic_type = ?2 AND topic_id = ?3 AND post_id = ?4;
            """
        let stmt = try Self.prepare(db: handle, sql: sql)
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_bind_int64(stmt, 1, Int64(accountId)) == SQLITE_OK else {
            throw Failure.storage
        }
        try Self.bindText(stmt, index: 2, value: topicType.rawValue)
        guard sqlite3_bind_int64(stmt, 3, Int64(topicId)) == SQLITE_OK,
              sqlite3_bind_int64(stmt, 4, Int64(postId)) == SQLITE_OK,
              sqlite3_step(stmt) == SQLITE_DONE else {
            throw Failure.storage
        }
    }

    // MARK: - 通用草稿（发动态、小组发帖、动态回复、对象评论区回复、私信）

    func postDraft(accountId: Int, kind: PostDraftKind, key: String) throws -> PostDraft? {
        let handle = try requireDB()
        let sql = """
            SELECT title, text, updated_at_ms
            FROM post_drafts
            WHERE account_id = ?1 AND kind = ?2 AND draft_key = ?3;
            """
        let stmt = try Self.prepare(db: handle, sql: sql)
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_bind_int64(stmt, 1, Int64(accountId)) == SQLITE_OK else {
            throw Failure.storage
        }
        try Self.bindText(stmt, index: 2, value: kind.rawValue)
        try Self.bindText(stmt, index: 3, value: key)
        let step = sqlite3_step(stmt)
        if step == SQLITE_DONE { return nil }
        guard step == SQLITE_ROW else { throw Failure.storage }
        return PostDraft(
            kind: kind,
            key: key,
            title: Self.readText(stmt, column: 0) ?? "",
            text: Self.readText(stmt, column: 1) ?? "",
            updatedAtMillis: sqlite3_column_int64(stmt, 2)
        )
    }

    func upsertPostDraft(accountId: Int, draft: PostDraft) throws {
        let handle = try requireDB()
        let sql = """
            INSERT INTO post_drafts (account_id, kind, draft_key, title, text, updated_at_ms)
            VALUES (?1, ?2, ?3, ?4, ?5, ?6)
            ON CONFLICT(account_id, kind, draft_key) DO UPDATE SET
                title = excluded.title,
                text = excluded.text,
                updated_at_ms = excluded.updated_at_ms;
            """
        let stmt = try Self.prepare(db: handle, sql: sql)
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_bind_int64(stmt, 1, Int64(accountId)) == SQLITE_OK else {
            throw Failure.storage
        }
        try Self.bindText(stmt, index: 2, value: draft.kind.rawValue)
        try Self.bindText(stmt, index: 3, value: draft.key)
        try Self.bindText(stmt, index: 4, value: draft.title)
        try Self.bindText(stmt, index: 5, value: draft.text)
        guard sqlite3_bind_int64(stmt, 6, draft.updatedAtMillis) == SQLITE_OK,
              sqlite3_step(stmt) == SQLITE_DONE else {
            throw Failure.storage
        }
    }

    func deletePostDraft(accountId: Int, kind: PostDraftKind, key: String) throws {
        let handle = try requireDB()
        let sql = "DELETE FROM post_drafts WHERE account_id = ?1 AND kind = ?2 AND draft_key = ?3;"
        let stmt = try Self.prepare(db: handle, sql: sql)
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_bind_int64(stmt, 1, Int64(accountId)) == SQLITE_OK else {
            throw Failure.storage
        }
        try Self.bindText(stmt, index: 2, value: kind.rawValue)
        try Self.bindText(stmt, index: 3, value: key)
        guard sqlite3_step(stmt) == SQLITE_DONE else {
            throw Failure.storage
        }
    }

    // MARK: - Private

    private static func readTopicReplyDraftRow(_ stmt: OpaquePointer) -> TopicReplyDraft? {
        guard let rawType = readText(stmt, column: 0),
              let topicType = TopicType(rawValue: rawType) else {
            return nil
        }
        return TopicReplyDraft(
            topicType: topicType,
            topicId: Int(sqlite3_column_int64(stmt, 1)),
            topicTitle: readText(stmt, column: 2) ?? "",
            postId: Int(sqlite3_column_int64(stmt, 3)),
            replyTo: Int(sqlite3_column_int64(stmt, 4)),
            floor: readText(stmt, column: 5),
            quoteAuthor: readText(stmt, column: 6),
            quoteExcerpt: readText(stmt, column: 7),
            quote: readText(stmt, column: 8),
            text: readText(stmt, column: 9) ?? "",
            updatedAtMillis: sqlite3_column_int64(stmt, 10)
        )
    }
}
