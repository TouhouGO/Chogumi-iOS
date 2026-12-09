import ChogumiModel
import Foundation
import Synchronization

/// 编辑器正在输入中的草稿内容（标题可选，仅发动态/小组新帖使用）。
public struct ComposerDraft: Sendable, Equatable, Hashable {
    public let title: String
    public let text: String

    public init(title: String = "", text: String) {
        self.title = title
        self.text = text
    }
}

/// 绑定到特定 `DraftRepository` 与会话的草稿归属凭证（防止换号后草稿串写到新账号）。
public struct DraftOwner: Sendable, Equatable {
    fileprivate let repositoryId: ObjectIdentifier
    public let session: AccountSession

    public var accountId: Int { session.viewerId }

    fileprivate init(repositoryId: ObjectIdentifier, session: AccountSession) {
        self.repositoryId = repositoryId
        self.session = session
    }
}

/// 本机编辑器草稿仓库（按账号分库，带内存暂存区防止页面退出或瞬时存储故障丢字）。
public final class DraftRepository: Sendable {
    private struct PendingKey: Hashable, Sendable {
        let accountId: Int
        let kind: String
        let key: String
    }

    private enum PendingPayload: Sendable {
        case post(ComposerDraft)
        case topicReply(TopicReplyDraft)
    }

    private struct PendingEntry: Sendable {
        let id: UUID
        let payload: PendingPayload
        let write: @Sendable () async throws -> Void
    }

    private actor ChangeHub {
        private var version = 0
        private var continuations: [UUID: AsyncStream<Int>.Continuation] = [:]

        func bump() {
            version += 1
            for continuation in continuations.values {
                continuation.yield(version)
            }
        }

        func stream() -> AsyncStream<Int> {
            let id = UUID()
            let (stream, continuation) = AsyncStream<Int>.makeStream()
            continuations[id] = continuation
            continuation.yield(version)
            continuation.onTermination = { [weak self] _ in
                Task { await self?.remove(id) }
            }
            return stream
        }

        private func remove(_ id: UUID) {
            continuations.removeValue(forKey: id)
        }
    }

    private let database: CacheDatabase
    private let tokenStore: TokenStore
    private let clock: any AppClock
    private let pending = Mutex<[PendingKey: PendingEntry]>([:])
    private let draftLock = AsyncSerialLock()
    private let replyChanges = ChangeHub()

    public init(
        database: CacheDatabase,
        tokenStore: TokenStore,
        clock: any AppClock = SystemClock()
    ) {
        self.database = database
        self.tokenStore = tokenStore
        self.clock = clock
    }

    /// 在编辑开始时捕获账号会话归属；后续保存/读取/删除都写回该归属账号，不因中途换号串号或丢失。
    public func bind() async throws(CancellationError) -> Outcome<DraftOwner> {
        try await storageOutcomeOf {
            let session = try await self.tokenStore.session()
            return DraftOwner(repositoryId: ObjectIdentifier(self), session: session)
        }
    }

    /// 校验归属凭证是否仍为当前账号会话。
    public func checkCurrent(_ owner: DraftOwner) async throws(CancellationError) -> Outcome<Void> {
        try await storageOutcomeOf {
            _ = try self.requireOwner(owner)
            try await self.tokenStore.requireCurrent(owner.session)
        }
    }

    /// 绑定发起操作时的会话。已绑定草稿只允许同一账号更新凭据。
    public func bind(
        reusing owner: DraftOwner? = nil,
        expectedSession: AccountSession
    ) async throws(CancellationError) -> Outcome<DraftOwner> {
        try await storageOutcomeOf {
            guard expectedSession.isAuthenticated else { throw Failure.notLoggedIn }
            if let owner, try self.requireOwner(owner) != expectedSession.viewerId {
                throw Failure.sessionChanged
            }
            try await self.tokenStore.requireCurrent(expectedSession)
            return DraftOwner(repositoryId: ObjectIdentifier(self), session: expectedSession)
        }
    }

    // MARK: - 话题回复草稿

    /// 观察当前账号的全部话题回复草稿（最近更新在前），换号自动切换。
    public func observeTopicReplyDrafts() -> AsyncStream<Load<[TopicReplyDraft]>> {
        AsyncStream { continuation in
            let task = Task {
                let emitter = SessionGatedEmitter(continuation: continuation)
                let sessions = await self.tokenStore.sessionsWhenAvailable {
                    continuation.yield(.failed(.storage))
                }
                var innerTask: Task<Void, Never>?
                for await session in sessions {
                    if Task.isCancelled { break }
                    innerTask?.cancel()
                    let token = emitter.nextSessionToken()
                    let accountId = session.viewerId
                    let updates = await self.replyChanges.stream()
                    innerTask = Task {
                        for await _ in updates {
                            if Task.isCancelled { break }
                            do {
                                let drafts = try await self.database.topicReplyDrafts(accountId: accountId)
                                emitter.emit(.ready(drafts, fromCache: true), token: token)
                            } catch is CancellationError {
                                break
                            } catch {
                                let failure = (try? classifyStorageFailure(error)) ?? .storage
                                emitter.emit(.failed(failure), token: token)
                            }
                        }
                    }
                }
                innerTask?.cancel()
                continuation.finish()
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    public func getTopicReplyDraft(
        owner: DraftOwner,
        type: TopicType,
        topicId: Int,
        postId: Int
    ) async throws(CancellationError) -> Outcome<TopicReplyDraft?> {
        try await storageOutcomeOf {
            try await self.draftLock.withLock {
                let accountId = try self.requireOwner(owner)
                let pendingKey = Self.topicPendingKey(
                    accountId: accountId,
                    type: type,
                    topicId: topicId,
                    postId: postId
                )
                if case .topicReply(let staged) = self.pending.withLock({ $0[pendingKey]?.payload }) {
                    let isBlank = staged.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    return isBlank ? nil : staged
                }
                return try await self.database.topicReplyDraft(
                    accountId: accountId,
                    topicType: type,
                    topicId: topicId,
                    postId: postId
                )
            }
        }
    }

    public func saveTopicReplyDraft(
        owner: DraftOwner,
        draft: TopicReplyDraft,
        nowMillis: Int64? = nil
    ) async throws(CancellationError) -> Outcome<Void> {
        let timestamp = nowMillis ?? clock.nowMillis()
        let stamped = Self.stampedTopicReplyDraft(draft, timestamp: timestamp)
        return try await storageOutcomeOf {
            try await self.draftLock.withLock {
                let accountId = try self.requireOwner(owner)
                let pendingKey = Self.topicPendingKey(
                    accountId: accountId,
                    type: stamped.topicType,
                    topicId: stamped.topicId,
                    postId: stamped.postId
                )
                let existingId = self.pending.withLock { $0[pendingKey]?.id }
                try await self.writeTopicReplyDraft(accountId: accountId, draft: stamped)
                if let existingId {
                    self.pending.withLock { map in
                        if map[pendingKey]?.id == existingId {
                            map.removeValue(forKey: pendingKey)
                        }
                    }
                }
            }
        }
    }

    public func deleteTopicReplyDraft(
        owner: DraftOwner,
        type: TopicType,
        topicId: Int,
        postId: Int
    ) async throws(CancellationError) -> Outcome<Void> {
        try await storageOutcomeOf {
            try await self.draftLock.withLock {
                let accountId = try self.requireOwner(owner)
                let pendingKey = Self.topicPendingKey(
                    accountId: accountId,
                    type: type,
                    topicId: topicId,
                    postId: postId
                )
                let existingId = self.pending.withLock { $0[pendingKey]?.id }
                try await self.database.deleteTopicReplyDraft(
                    accountId: accountId,
                    topicType: type,
                    topicId: topicId,
                    postId: postId
                )
                if let existingId {
                    self.pending.withLock { map in
                        if map[pendingKey]?.id == existingId {
                            map.removeValue(forKey: pendingKey)
                        }
                    }
                }
                await self.replyChanges.bump()
            }
        }
    }

    /// 将一篇话题回复草稿暂存至内存队列，随后由 `flushPending()` 落盘；若落盘前重开编辑器，`getTopicReplyDraft` 优先返回暂存稿。
    public func stageTopicReplyDraft(
        owner: DraftOwner,
        draft: TopicReplyDraft,
        nowMillis: Int64? = nil
    ) throws {
        let accountId = try requireOwner(owner)
        let timestamp = nowMillis ?? clock.nowMillis()
        let stamped = Self.stampedTopicReplyDraft(draft, timestamp: timestamp)
        let pendingKey = Self.topicPendingKey(
            accountId: accountId,
            type: stamped.topicType,
            topicId: stamped.topicId,
            postId: stamped.postId
        )
        let entry = PendingEntry(id: UUID(), payload: .topicReply(stamped)) { [weak self] in
            guard let self else { return }
            try await self.writeTopicReplyDraft(accountId: accountId, draft: stamped)
        }
        pending.withLock { $0[pendingKey] = entry }
    }

    // MARK: - 通用草稿（发动态、小组新帖、动态回复、对象评论区回复、私信）

    /// 动态回复草稿键：按动态 ID 与具体回复目标 `postId` 隔离（直接回复动态为 `0`），同一楼层下的不同子回复互不串稿。
    public nonisolated static func timelineReplyDraftKey(timelineId: Int64, postId: Int) -> String {
        "\(String(timelineId)):\(String(postId))"
    }

    public func getPostDraft(
        owner: DraftOwner,
        kind: PostDraftKind,
        key: String
    ) async throws(CancellationError) -> Outcome<PostDraft?> {
        try await storageOutcomeOf {
            let accountId = try self.requireOwner(owner)
            return try await self.database.postDraft(accountId: accountId, kind: kind, key: key)
        }
    }

    public func savePostDraft(
        owner: DraftOwner,
        kind: PostDraftKind,
        key: String,
        title: String = "",
        text: String,
        nowMillis: Int64? = nil
    ) async throws(CancellationError) -> Outcome<Void> {
        let timestamp = nowMillis ?? clock.nowMillis()
        return try await storageOutcomeOf {
            try await self.draftLock.withLock {
                let accountId = try self.requireOwner(owner)
                let pendingKey = PendingKey(accountId: accountId, kind: "post/\(kind.rawValue)", key: key)
                let existingId = self.pending.withLock { $0[pendingKey]?.id }
                try await self.writePostDraft(
                    accountId: accountId,
                    kind: kind,
                    key: key,
                    title: title,
                    text: text,
                    timestamp: timestamp
                )
                if let existingId {
                    self.pending.withLock { map in
                        if map[pendingKey]?.id == existingId {
                            map.removeValue(forKey: pendingKey)
                        }
                    }
                }
            }
        }
    }

    public func deletePostDraft(
        owner: DraftOwner,
        kind: PostDraftKind,
        key: String
    ) async throws(CancellationError) -> Outcome<Void> {
        try await discardPostDraft(owner: owner, kind: kind, key: key)
    }

    // MARK: - 暂存与冲刷（应对页面消失或瞬时存储异常）

    /// 将一篇通用草稿暂存至内存队列，随后由 `flushPending()` 落盘；若落盘前重开编辑器，`loadPostDraft` 优先返回暂存稿。
    public func stagePostDraft(
        owner: DraftOwner,
        kind: PostDraftKind,
        key: String,
        draft: ComposerDraft
    ) throws {
        let accountId = try requireOwner(owner)
        let pendingKey = PendingKey(accountId: accountId, kind: "post/\(kind.rawValue)", key: key)
        let timestamp = clock.nowMillis()
        let entry = PendingEntry(id: UUID(), payload: .post(draft)) { [weak self] in
            guard let self else { return }
            try await self.writePostDraft(
                accountId: accountId,
                kind: kind,
                key: key,
                title: draft.title,
                text: draft.text,
                timestamp: timestamp
            )
        }
        pending.withLock { $0[pendingKey] = entry }
    }

    /// 优先返回尚未落盘的暂存稿（若暂存稿标题与正文皆为空白则返回 `nil`），没有暂存时读库。
    public func loadPostDraft(
        owner: DraftOwner,
        kind: PostDraftKind,
        key: String
    ) async throws(CancellationError) -> Outcome<ComposerDraft?> {
        try await storageOutcomeOf {
            try await self.draftLock.withLock {
                let accountId = try self.requireOwner(owner)
                let pendingKey = PendingKey(accountId: accountId, kind: "post/\(kind.rawValue)", key: key)
                if case .post(let staged) = self.pending.withLock({ $0[pendingKey]?.payload }) {
                    let isBlank = staged.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        && staged.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    return isBlank ? nil : staged
                }
                let stored = try await self.database.postDraft(accountId: accountId, kind: kind, key: key)
                return stored.map { ComposerDraft(title: $0.title, text: $0.text) }
            }
        }
    }

    /// 冲刷所有暂存草稿至 SQLite；单条失败保留在暂存区待下次重试。
    public func flushPending() async throws(CancellationError) -> Outcome<Void> {
        try await storageOutcomeOf {
            try await self.draftLock.withLock {
                let snapshot = self.pending.withLock { Array($0) }
                var lastFailure: Failure?
                for (key, entry) in snapshot {
                    let saved = try await storageOutcomeOf { try await entry.write() }
                    switch saved {
                    case .success:
                        self.pending.withLock { map in
                            if map[key]?.id == entry.id {
                                map.removeValue(forKey: key)
                            }
                        }
                    case .failed(let failure):
                        lastFailure = failure
                    }
                }
                if let lastFailure {
                    throw lastFailure
                }
            }
        }
    }

    /// 删除通用草稿，同时清掉同键尚未冲刷的旧暂存项。
    public func discardPostDraft(
        owner: DraftOwner,
        kind: PostDraftKind,
        key: String
    ) async throws(CancellationError) -> Outcome<Void> {
        try await storageOutcomeOf {
            try await self.draftLock.withLock {
                let accountId = try self.requireOwner(owner)
                let pendingKey = PendingKey(accountId: accountId, kind: "post/\(kind.rawValue)", key: key)
                let existingId = self.pending.withLock { $0[pendingKey]?.id }
                try await self.database.deletePostDraft(accountId: accountId, kind: kind, key: key)
                if let existingId {
                    self.pending.withLock { map in
                        if map[pendingKey]?.id == existingId {
                            map.removeValue(forKey: pendingKey)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Private

    private static func topicPendingKey(
        accountId: Int,
        type: TopicType,
        topicId: Int,
        postId: Int
    ) -> PendingKey {
        PendingKey(accountId: accountId, kind: "topic/\(type.rawValue)/\(topicId)", key: String(postId))
    }

    private static func stampedTopicReplyDraft(_ draft: TopicReplyDraft, timestamp: Int64) -> TopicReplyDraft {
        TopicReplyDraft(
            topicType: draft.topicType,
            topicId: draft.topicId,
            topicTitle: draft.topicTitle,
            postId: draft.postId,
            replyTo: draft.replyTo,
            floor: draft.floor,
            quoteAuthor: draft.quoteAuthor,
            quoteExcerpt: draft.quoteExcerpt,
            quote: draft.quote,
            text: draft.text,
            updatedAtMillis: timestamp
        )
    }

    private func writeTopicReplyDraft(
        accountId: Int,
        draft: TopicReplyDraft
    ) async throws {
        if draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            try await database.deleteTopicReplyDraft(
                accountId: accountId,
                topicType: draft.topicType,
                topicId: draft.topicId,
                postId: draft.postId
            )
        } else {
            try await database.upsertTopicReplyDraft(accountId: accountId, draft: draft)
        }
        await replyChanges.bump()
    }

    private func writePostDraft(
        accountId: Int,
        kind: PostDraftKind,
        key: String,
        title: String,
        text: String,
        timestamp: Int64
    ) async throws {
        let isTitleBlank = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let isTextBlank = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if isTitleBlank && isTextBlank {
            try await database.deletePostDraft(accountId: accountId, kind: kind, key: key)
        } else {
            try await database.upsertPostDraft(
                accountId: accountId,
                draft: PostDraft(
                    kind: kind,
                    key: key,
                    title: title,
                    text: text,
                    updatedAtMillis: timestamp
                )
            )
        }
    }

    private func requireOwner(_ owner: DraftOwner) throws -> Int {
        guard owner.repositoryId == ObjectIdentifier(self) else {
            throw Failure.badResponse
        }
        return owner.accountId
    }
}
