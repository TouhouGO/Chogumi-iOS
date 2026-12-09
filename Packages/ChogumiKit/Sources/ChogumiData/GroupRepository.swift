import ChogumiModel
import ChogumiNetwork
import Foundation

/// 小组仓库：小组详情、小组帖子、全部小组、我加入的小组（并发合并）、发帖、网页加入/退出与本机置顶名单。
public final class GroupRepository: Sendable {
    public static let pageSize = 20

    private actor PinHub {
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

    private let communityAPI: CommunityAPI
    private let tokenStore: TokenStore
    private let database: CacheDatabase
    private let webSessions: WebSessionRepository
    private let joinedFetches = SharedFetch<AccountSession, [GroupSummaryBo]>()
    private let pinChanges = PinHub()

    public init(
        communityAPI: CommunityAPI,
        tokenStore: TokenStore,
        database: CacheDatabase,
        webSessions: WebSessionRepository
    ) {
        self.communityAPI = communityAPI
        self.tokenStore = tokenStore
        self.database = database
        self.webSessions = webSessions
    }

    public func getGroup(name: String) async throws(CancellationError) -> Outcome<GroupBo> {
        try await outcomeOf {
            try await self.tokenStore.withSessionToken { _, token in
                try await self.communityAPI.getGroup(name: name, accessToken: token).toGroupBo()
            }
        }
    }

    public func getTopics(name: String, offset: Int = 0) async throws(CancellationError) -> Outcome<PagedResult<CommunityTopicBo>> {
        try await outcomeOf {
            try await self.tokenStore.withSessionToken { _, token in
                let page = try await self.communityAPI.getTopicsOfGroup(
                    name: name,
                    limit: Self.pageSize,
                    offset: offset,
                    accessToken: token
                )
                return page.toPagedResult(offset: offset, limit: Self.pageSize) { $0.toGroupPageTopicBo() }
            }
        }
    }

    public func getAllGroups(offset: Int = 0) async throws(CancellationError) -> Outcome<PagedResult<GroupSummaryBo>> {
        try await outcomeOf {
            try await self.tokenStore.withSessionToken { _, token in
                let page = try await self.communityAPI.getGroups(
                    mode: "all",
                    sort: "members",
                    limit: Self.pageSize,
                    offset: offset,
                    accessToken: token
                )
                return page.toPagedResult(offset: offset, limit: Self.pageSize) { $0.toGroupSummaryBo() }
            }
        }
    }

    /// 我加入的全部小组（按成员数排序，并发请求共用同一 `SharedFetch`）；未登录返回空数组。
    public func getJoinedGroups(expectedSession: AccountSession? = nil) async throws -> [GroupSummaryBo] {
        try await tokenStore.withSessionToken(knownSession: expectedSession) { session, token in
            guard let token else { return [] }
            return try await self.joinedFetches.fetch(for: session) {
                let rows = try await fetchAllPages(limit: CommunityAPI.maxGroupsLimit) { offset, limit in
                    try await self.communityAPI.getGroups(
                        mode: "joined",
                        sort: "members",
                        limit: limit,
                        offset: offset,
                        accessToken: token
                    ).toSlice()
                }
                return rows.map { $0.toGroupSummaryBo() }
            }
        }
    }

    /// 在小组里发表新帖；403 映射为 `.postingNotAllowed`。
    public func createTopic(
        name: String,
        title: String,
        content: String,
        turnstileToken: String,
        expectedSession: AccountSession? = nil
    ) async throws(CancellationError) -> Outcome<Int> {
        let result = try await tokenStore.authenticatedOutcome(expectedSession: expectedSession) { _, token in
            try await outcomeOf {
                try await self.communityAPI.createGroupTopic(
                    name: name,
                    title: title,
                    content: content,
                    turnstileToken: turnstileToken,
                    accessToken: token
                )
            }
        }
        return result.forbiddenAs(.postingNotAllowed)
    }

    /// 经网页会话加入（`joined == true`）或退出小组，并回读开放接口 `membership` 验证终态。
    public func setJoined(
        name: String, joined: Bool, expectedSession: AccountSession? = nil
    ) async throws(CancellationError) -> Outcome<GroupBo> {
        try await tokenStore.authenticatedOutcome(expectedSession: expectedSession) { session, token in
            try await outcomeOf {
                let unavailable = Failure.rejected(.groupMembershipUnavailable)
                guard let groupURL = URL(string: BgmWeb.groupURL(name: name)) else {
                    throw unavailable
                }
                try await self.webSessions.performOnPage(
                    page: groupURL,
                    missing: unavailable,
                    knownSession: session
                ) { html in
                    WebHTMLParser.groupMembershipLink(in: html, name: name, joined: joined)
                }
                let updated = try await self.communityAPI.getGroup(name: name, accessToken: token).toGroupBo()
                guard updated.joined == joined else {
                    throw unavailable
                }
                return updated
            }
        }
    }

    /// 观察当前账号置顶小组名列表（最近置顶在前）；游客恒为空数组。
    public func pinned() -> AsyncStream<Load<[String]>> {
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
                    guard let userId = session.userId else {
                        emitter.emit(.ready([], fromCache: true), token: token)
                        continue
                    }
                    let updates = await self.pinChanges.stream()
                    innerTask = Task {
                        for await _ in updates {
                            if Task.isCancelled { break }
                            do {
                                let names = try await self.database.pinnedGroupNames(accountId: userId)
                                emitter.emit(.ready(names, fromCache: true), token: token)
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

    /// 置顶或取消置顶指定小组（按账号存于本机 SQLite）；未登录时无操作。
    public func setPinned(
        name: String, pinned: Bool, expectedSession: AccountSession? = nil
    ) async throws(CancellationError) -> Outcome<Void> {
        let result = try await storageOutcomeOf {
            let session = if let expectedSession { expectedSession } else { try await self.tokenStore.session() }
            guard let userId = session.userId else { return }
            try await self.tokenStore.commitForSession(session) {
                try await self.database.setPinnedGroup(accountId: userId, name: name, pinned: pinned)
            }
        }
        if case .success = result {
            await pinChanges.bump()
        }
        return result
    }
}
