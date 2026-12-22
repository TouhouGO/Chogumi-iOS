import ChogumiModel
import ChogumiNetwork
import Foundation
import Synchronization

/// 用户资料、个人主页分页列表、日志详情、社交关系写操作与个人资料修改仓库。
public final class UserRepository: UserModeration, Sendable {
    public static let maxPageSize = 100

    private struct UserFetchKey: Hashable, Sendable {
        let username: String
        let token: String?
    }

    private struct IndexCounts: Sendable {
        let created: Int
        let collected: Int
    }

    private struct FetchedProfile: Sendable {
        let user: UserBo
        let isComplete: Bool
    }

    private actor ProfileEditCounter {
        private var count = 0
        private var continuations: [UUID: AsyncStream<Int>.Continuation] = [:]

        func current() -> Int {
            count
        }

        func increment() {
            count += 1
            for continuation in continuations.values {
                continuation.yield(count)
            }
        }

        func stream() -> AsyncStream<Int> {
            let id = UUID()
            let (stream, continuation) = AsyncStream<Int>.makeStream()
            continuations[id] = continuation
            continuation.yield(count)
            continuation.onTermination = { [weak self] _ in
                Task { await self?.remove(id) }
            }
            return stream
        }

        private func remove(_ id: UUID) {
            continuations.removeValue(forKey: id)
        }
    }

    private let userAPI: UserAPI
    private let tokenStore: TokenStore
    private let database: CacheDatabase
    private let clock: any AppClock
    private let webSessions: WebSessionRepository
    private let friends: FriendsRepository
    private let blocked: any BlockedUsersSource
    private let accountMe: AccountMe

    private let userFetches = SharedFetch<UserFetchKey, FetchedProfile>()
    private let editCounter = ProfileEditCounter()

    public init(
        userAPI: UserAPI,
        tokenStore: TokenStore,
        database: CacheDatabase,
        clock: any AppClock = SystemClock(),
        webSessions: WebSessionRepository,
        friends: FriendsRepository,
        blocked: any BlockedUsersSource = NoopBlockedUsersSource(),
        accountMe: AccountMe
    ) {
        self.userAPI = userAPI
        self.tokenStore = tokenStore
        self.database = database
        self.clock = clock
        self.webSessions = webSessions
        self.friends = friends
        self.blocked = blocked
        self.accountMe = accountMe
    }

    // MARK: - 用户资料（SWR）

    /// 当前登录用户的完整资料（v0 `/v0/me` 必需 + p1 资料/真实目录与好友数并行增强）。
    public func getMe(refresh: Bool = false) async -> AsyncStream<Load<UserBo>> {
        let session: AccountSession
        do {
            session = try await tokenStore.session()
        } catch {
            let failure = (try? classifyFailure(error)) ?? .unknown
            return Self.singleLoadStream(.failed(failure))
        }
        guard session.isAuthenticated,
              let userId = session.userId,
              let username = session.username,
              !username.isEmpty else {
            return Self.singleLoadStream(.failed(.notLoggedIn))
        }
        return cachedUser(
            session: session,
            readCache: { try await self.database.user(viewerId: session.viewerId, id: userId) },
            refresh: refresh,
            fetch: {
                try await self.tokenStore.withSessionToken(knownSession: session) { _, token in
                    try await self.withProfile(username: username, token: token) {
                        try await self.accountMe.get(session: session)
                    }
                }
            }
        )
    }

    /// Dollars 等入口只有 UID。资料接口需要用户名，打开时才在主页与生涯共享的请求里解析。
    public func getUser(username: String, refresh: Bool = false) async -> AsyncStream<Load<UserBo>> {
        let session: AccountSession
        do {
            session = try await tokenStore.session()
        } catch {
            let failure = (try? classifyFailure(error)) ?? .unknown
            return Self.singleLoadStream(.failed(failure))
        }
        let uid = Int(username).flatMap { $0 > 0 && String($0) == username ? $0 : nil }
        return cachedUser(
            session: session,
            readCache: {
                if let uid { return try await self.database.user(viewerId: session.viewerId, id: uid) }
                return try await self.database.user(viewerId: session.viewerId, username: username)
            },
            refresh: refresh,
            fetch: {
                try await self.tokenStore.withSessionToken(knownSession: session) { _, token in
                    let key = UserFetchKey(username: username, token: token)
                    return try await self.userFetches.fetch(for: key) {
                        let name: String
                        if let uid, let resolved = try await outcomeOf({
                            try await self.webSessions.usernameOfId(uid)
                        }).valueOrNil ?? nil {
                            name = resolved
                        } else {
                            name = username
                        }
                        return try await self.withProfile(username: name, token: token) {
                            let user = try await self.userAPI.getUser(username: name, accessToken: token)
                            if let uid, user.id != uid { throw Failure.badResponse }
                            return user
                        }
                    }
                }
            }
        )
    }

    // MARK: - 个人主页分页内容

    /// 取一页好友（单向关注，契约 `limit` 上限 100）。
    public func getFriendsPage(
        username: String,
        offset: Int = 0,
        limit: Int = UserRepository.maxPageSize
    ) async throws(CancellationError) -> Outcome<PagedResult<UserBo>> {
        try await fetchPublicPage(
            offset: offset,
            limit: limit,
            fetch: { token in
                try await self.userAPI.getFriends(
                    username: username,
                    limit: limit,
                    offset: offset,
                    accessToken: token
                )
            },
            transform: { $0.toBo() }
        )
    }

    /// 取一页关注者。
    public func getFollowersPage(
        username: String,
        offset: Int = 0,
        limit: Int = UserRepository.maxPageSize
    ) async throws(CancellationError) -> Outcome<PagedResult<UserBo>> {
        try await fetchPublicPage(
            offset: offset,
            limit: limit,
            fetch: { token in
                try await self.userAPI.getFollowers(
                    username: username,
                    limit: limit,
                    offset: offset,
                    accessToken: token
                )
            },
            transform: { $0.toBo() }
        )
    }

    /// 取一页角色收藏。
    public func getCharacterCollectionsPage(
        username: String,
        offset: Int = 0,
        limit: Int = UserRepository.maxPageSize
    ) async throws(CancellationError) -> Outcome<PagedResult<RelatedCharacterBo>> {
        try await fetchPublicPage(
            offset: offset,
            limit: limit,
            fetch: { token in
                try await self.userAPI.getCharacterCollections(
                    username: username,
                    limit: limit,
                    offset: offset,
                    accessToken: token
                )
            },
            transform: { $0.toBo() }
        )
    }

    /// 取一页人物收藏。
    public func getPersonCollectionsPage(
        username: String,
        offset: Int = 0,
        limit: Int = UserRepository.maxPageSize
    ) async throws(CancellationError) -> Outcome<PagedResult<RelatedPersonBo>> {
        try await fetchPublicPage(
            offset: offset,
            limit: limit,
            fetch: { token in
                try await self.userAPI.getPersonCollections(
                    username: username,
                    limit: limit,
                    offset: offset,
                    accessToken: token
                )
            },
            transform: { $0.toBo() }
        )
    }

    /// 取一页目录收藏。
    public func getIndexCollectionsPage(
        username: String,
        offset: Int = 0,
        limit: Int = UserRepository.maxPageSize
    ) async throws(CancellationError) -> Outcome<PagedResult<IndexBo>> {
        try await fetchPublicPage(
            offset: offset,
            limit: limit,
            fetch: { token in
                try await self.userAPI.getIndexCollections(
                    username: username,
                    limit: limit,
                    offset: offset,
                    accessToken: token
                )
            },
            transform: { $0.toBo() }
        )
    }

    /// 取一页用户创建的日志。
    public func getUserBlogsPage(
        username: String,
        offset: Int = 0,
        limit: Int = UserRepository.maxPageSize
    ) async throws(CancellationError) -> Outcome<PagedResult<SlimBlogBo>> {
        try await fetchPublicPage(
            offset: offset,
            limit: limit,
            fetch: { token in
                try await self.userAPI.getUserBlogs(
                    username: username,
                    limit: limit,
                    offset: offset,
                    accessToken: token
                )
            },
            transform: { $0.toBo() }
        )
    }

    /// 取一页用户创建的目录：接口行不含 `user`，用本地缓存的该用户资料顺手补上创建者。
    public func getUserIndexesPage(
        username: String,
        offset: Int = 0,
        limit: Int = UserRepository.maxPageSize
    ) async throws(CancellationError) -> Outcome<PagedResult<IndexBo>> {
        let owner = (try? await outcomeOf {
            let viewerId = (try? await self.tokenStore.session().viewerId) ?? 0
            return try await self.database.user(viewerId: viewerId, username: username)?.toBo()
        }.valueOrNil) ?? nil
        return try await fetchPublicPage(
            offset: offset,
            limit: limit,
            fetch: { token in
                try await self.userAPI.getUserIndexes(
                    username: username,
                    limit: limit,
                    offset: offset,
                    accessToken: token
                )
            },
            transform: { dto in
                let index = dto.toBo()
                guard index.creator == nil, let owner else {
                    return index
                }
                return IndexBo(
                    id: index.id,
                    title: index.title,
                    total: index.total,
                    creator: owner,
                    createdAtMillis: index.createdAtMillis,
                    isPrivate: index.isPrivate
                )
            }
        )
    }

    // MARK: - 日志详情与留言

    public func getBlogDetails(entryId: Int) async throws(CancellationError) -> Outcome<BlogDetailsBo> {
        try await outcomeOf {
            try await self.tokenStore.withSessionToken { session, token in
                try await self.userAPI.getBlogEntry(entryId: entryId, accessToken: token)
                    .toBo(currentUserId: session.userId)
            }
        }
    }

    public func getBlogSubjects(entryId: Int) async throws(CancellationError) -> Outcome<[TopicSubjectBo]> {
        try await outcomeOf {
            try await self.tokenStore.withSessionToken { _, token in
                try await self.userAPI.getBlogSubjects(entryId: entryId, accessToken: token)
                    .map { $0.toTopicSubjectBo() }
            }
        }
    }

    public func getBlogComments(entryId: Int) async throws(CancellationError) -> Outcome<[CommentThreadBo]> {
        try await outcomeOf {
            try await self.tokenStore.withSessionToken { session, token in
                try await self.userAPI.getBlogComments(entryId: entryId, accessToken: token)
                    .map { $0.toCommentThreadBo(currentUserId: session.userId) }
            }
        }
    }

    // MARK: - 社交写操作（`UserModeration`）

    /// 加好友（单向关注，幂等）；成功后回读自己的好友名单更新本地状态。
    public func addFriend(username: String) async throws(CancellationError) -> Outcome<Void> {
        try await addFriend(username: username, expectedSession: nil)
    }

    public func addFriend(
        username: String, expectedSession: AccountSession?
    ) async throws(CancellationError) -> Outcome<Void> {
        try await tokenStore.authenticatedOutcome(expectedSession: expectedSession) { session, token in
            let added = try await outcomeOf {
                try await self.userAPI.addFriend(username: username, accessToken: token)
            }
            if case .success = added {
                if let userId = session.userId {
                    try? await self.database.markUserStale(viewerId: session.viewerId, id: userId)
                }
                _ = try? await outcomeOf {
                    _ = try await self.friends.confirmWrite(session: session)
                }
            }
            return added
        }
    }

    /// 取消好友：接口 5xx 时经网页会话解除，再回读自己的好友名单确认对方已不在列。
    public func removeFriend(username: String) async throws(CancellationError) -> Outcome<Void> {
        try await removeFriend(username: username, expectedSession: nil)
    }

    public func removeFriend(
        username: String, expectedSession: AccountSession?
    ) async throws(CancellationError) -> Outcome<Void> {
        try await tokenStore.authenticatedOutcome(expectedSession: expectedSession) { session, token in
            let readBackFlag = Mutex(false)
            let removed = try await outcomeOf {
                try await self.userAPI.removeFriend(username: username, accessToken: token)
            }.onWebIfServerError(reason: .unfriendUnavailable) {
                let targetBox = Mutex<Int?>(nil)
                try await self.webSessions.perform(knownSession: session) { formhash in
                    let targetId = try await self.userAPI.getP1User(username: username, accessToken: token).id
                    targetBox.withLock { $0 = targetId }
                    return BgmWeb.unfriendPath(userId: targetId, formhash: formhash)
                }
                readBackFlag.withLock { $0 = true }
                let updated = try await self.friends.confirmWrite(session: session)
                guard let targetId = targetBox.withLock({ $0 }), !updated.includes(targetId) else {
                    throw Failure.rejected(.unfriendUnavailable)
                }
            }
            if case .success = removed {
                if let userId = session.userId {
                    try? await self.database.markUserStale(viewerId: session.viewerId, id: userId)
                }
                if !readBackFlag.withLock({ $0 }) {
                    _ = try? await outcomeOf {
                        _ = try await self.friends.confirmWrite(session: session)
                    }
                }
            }
            return removed
        }
    }

    /// 绝交：接口 5xx 时经网页隐私设置页提交绝交表单并回读 `/p1/blocklist` 确认。
    public func addUserToBlocklist(username: String) async throws(CancellationError) -> Outcome<Void> {
        try await addUserToBlocklist(username: username, expectedSession: nil)
    }

    /// 绑定发起会话的绝交提交：跨账号切换后立即返回 `.sessionChanged` 而不误发网络请求。
    public func addUserToBlocklist(
        username: String,
        expectedSession: AccountSession?
    ) async throws(CancellationError) -> Outcome<Void> {
        try await blocklistWrite(
            username: username,
            blocking: true,
            expectedSession: expectedSession
        ) { token in
            try await self.userAPI.addUserToBlocklist(username: username, accessToken: token).blocklist
        }
    }

    /// 取消绝交：接口 5xx 时经网页隐私设置页点击取消链接并回读 `/p1/blocklist` 确认。
    public func removeUserFromBlocklist(username: String) async throws(CancellationError) -> Outcome<Void> {
        try await removeUserFromBlocklist(username: username, expectedSession: nil)
    }

    /// 绑定发起会话的取消绝交提交：跨账号切换后立即返回 `.sessionChanged` 而不误发网络请求。
    public func removeUserFromBlocklist(
        username: String,
        expectedSession: AccountSession?
    ) async throws(CancellationError) -> Outcome<Void> {
        try await blocklistWrite(
            username: username,
            blocking: false,
            expectedSession: expectedSession
        ) { token in
            try await self.userAPI.removeUserFromBlocklist(username: username, accessToken: token).blocklist
        }
    }

    /// 举报用户或内容；重复举报服务端返回 409。
    public func report(
        target: ReportTarget,
        reason: UserReportReason,
        comment: String?
    ) async throws(CancellationError) -> Outcome<String> {
        try await report(target: target, reason: reason, comment: comment, expectedSession: nil)
    }

    /// 绑定发起会话的举报提交：跨账号切换后立即返回 `.sessionChanged` 而不误发网络请求。
    public func report(
        target: ReportTarget,
        reason: UserReportReason,
        comment: String?,
        expectedSession: AccountSession?
    ) async throws(CancellationError) -> Outcome<String> {
        try await tokenStore.authenticatedOutcome(expectedSession: expectedSession) { _, token in
            try await outcomeOf {
                try await self.userAPI.createReport(
                    P1CreateReportRequestDTO(
                        type: target.type.rawValue,
                        id: target.id,
                        value: reason.rawValue,
                        comment: comment
                    ),
                    accessToken: token
                ).message
            }
        }
    }

    // MARK: - 社交状态读取与观察

    /// 当前账号是否已与 `userId` 绝交；本机存储失败原样返回 `.storage` 而非伪装为 `false`。
    public func isBlocked(userId: Int) async throws(CancellationError) -> Outcome<Bool> {
        try await storageOutcomeOf {
            try await self.tokenStore.withSessionToken { session, _ in
                try await self.blocked.of(session: session).hides(userId)
            }
        }
    }

    /// 跟随当前账号绝交名单变化输出是否已绝交 `userId`。
    public func blockedChanges(userId: Int) -> AsyncStream<Bool> {
        AsyncStream { continuation in
            let task = Task {
                let sessionStream = await self.tokenStore.sessionsWhenAvailable()
                var innerTask: Task<Void, Never>?
                let emitter = SessionGatedEmitter(continuation: continuation)

                for await session in sessionStream {
                    if Task.isCancelled { break }
                    innerTask?.cancel()
                    let token = emitter.nextSessionToken()
                    guard session.isAuthenticated else {
                        emitter.emit(false, token: token)
                        continue
                    }
                    innerTask = Task {
                        do {
                            let updates = try await self.blocked.changes(session: session)
                            for await list in updates {
                                if Task.isCancelled { break }
                                emitter.emit(list.hides(userId), token: token)
                            }
                        } catch {
                            // 读取失败结束当前账号订阅，换号后由外层会话流恢复。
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

    /// 跟随当前账号好友名单变化输出是否已关注 `userId`（避免读服务端滞后 1 小时的 `isFriend` 缓存）。
    public func friendChanges(userId: Int) -> AsyncStream<Bool> {
        let source = friends.changes()
        return AsyncStream { continuation in
            let task = Task {
                var last: Bool?
                for await list in source {
                    if Task.isCancelled { break }
                    let included = list.includes(userId)
                    if last != included {
                        last = included
                        continuation.yield(included)
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    /// 当前账号整份好友名单变化流。
    public func friendsChanges() -> AsyncStream<Friends> {
        friends.changes()
    }

    // MARK: - 个人资料修改

    /// 每次成功修改自己资料后递增 1 的通知流（供主页与设置页触发重读）。
    public func profileEdits() async -> AsyncStream<Int> {
        await editCounter.stream()
    }

    /// 当前累计已成功的资料修改次数。
    public func profileEditCount() async -> Int {
        await editCounter.current()
    }

    /// 本地是否存有当前登录会话的网页 Cookie（开放接口不提供改资料写端点）。
    public func canEditProfile(expectedSession: AccountSession? = nil) async -> Bool {
        let current = if let expectedSession { expectedSession } else { try? await tokenStore.session() }
        guard let current, current.isAuthenticated else { return false }
        return (try? await webSessions.available(knownSession: current)) ?? false
    }

    /// 取自己当前可编辑四项的真源（仅来自 p1 资料，避免 v0 空自我介绍覆盖网页端已有内容）。
    public func getEditableProfile(
        expectedSession: AccountSession? = nil
    ) async throws(CancellationError) -> Outcome<UserBo> {
        try await tokenStore.authenticatedOutcome(expectedSession: expectedSession) { session, token in
            guard let username = session.username, !username.isEmpty else {
                return .failed(.notLoggedIn)
            }
            return try await outcomeOf {
                try await self.ownProfile(username: username, token: token)
            }
        }
    }

    /// 通过网页会话提交单项资料修改并回读 p1 确认已落地。
    public func editProfile(
        _ change: ProfileChange,
        expectedSession: AccountSession? = nil
    ) async throws(CancellationError) -> Outcome<UserBo> {
        try await tokenStore.authenticatedOutcome(expectedSession: expectedSession) { session, token in
            guard let username = session.username, !username.isEmpty else {
                return .failed(.notLoggedIn)
            }
            let normalized = change.normalized()
            let result = try await outcomeOf {
                let avatarBefore: String?
                if case .avatar = normalized {
                    avatarBefore = try await self.userAPI.getP1User(username: username, accessToken: token).avatar.large
                } else {
                    avatarBefore = nil
                }
                try await self.webSessions.editProfile(knownSession: session, form: normalized.toForm())
                let after = try await self.tokenStore.withSessionToken(knownSession: session) { _, readToken in
                    try await self.ownProfile(username: username, token: readToken)
                }
                guard normalized.landedIn(after: after, avatarBefore: avatarBefore) else {
                    throw Failure.rejected(.privacySettingUnavailable)
                }
                return after
            }
            if case .success(let updatedProfile) = result {
                try? await self.database.updateCachedUserProfile(
                    viewerId: session.viewerId,
                    profile: updatedProfile
                )
                await self.editCounter.increment()
            }
            return result
        }
    }

    // MARK: - Private

    private func ownProfile(username: String, token: String?) async throws -> UserBo {
        try await userAPI.getP1User(username: username, accessToken: token).toFullBo()
    }

    private func cachedUser(
        session: AccountSession,
        readCache: @escaping @Sendable () async throws -> UserRecord?,
        refresh: Bool,
        fetch: @escaping @Sendable () async throws -> FetchedProfile
    ) -> AsyncStream<Load<UserBo>> {
        let fetchedComplete = Mutex(false)
        return cachedNetworkStream(
            refresh: refresh,
            ttlMillis: CacheTTL.userProfileMillis,
            clock: clock,
            readCache: { () async throws -> UserRecord? in
                try await self.tokenStore.requireCurrent(session)
                guard let record = try await readCache(), record.profileComplete else {
                    return nil
                }
                return record
            },
            mapCache: { (record: UserRecord) in
                try await self.tokenStore.requireCurrent(session)
                return record.toBo()
            },
            cachedAtMillis: { $0.profileComplete ? $0.updatedAtMillis : nil },
            fetchNetwork: {
                let fetched = try await fetch()
                fetchedComplete.withLock { $0 = fetched.isComplete }
                return fetched.user
            },
            writeCache: { user in
                let isComplete = fetchedComplete.withLock { $0 }
                try await self.tokenStore.commitForSession(session) {
                    try await self.database.upsertUser(
                        user.toRecord(
                            viewerId: session.viewerId,
                            profileComplete: isComplete,
                            updatedAtMillis: self.clock.nowMillis()
                        )
                    )
                }
            }
        )
    }

    private func withProfile(
        username: String,
        token: String?,
        basic: @escaping @Sendable () async throws -> MeDTO
    ) async throws -> FetchedProfile {
        async let base = basic()
        async let profile = outcomeOf {
            try await self.userAPI.getP1User(username: username, accessToken: token).toFullBo()
        }
        async let indexes = outcomeOf {
            try await self.indexCounts(username: username, token: token)
        }
        async let friendCount = outcomeOf {
            try await self.userAPI.getFriends(
                username: username,
                limit: 1,
                offset: 0,
                accessToken: token
            ).total
        }
        let baseBo = try await base.toUserBo()
        let profileBo = try await profile.valueOrNil
        let indexCounts = try await indexes.valueOrNil
        let friendsTotal = try await friendCount.valueOrNil
        let merged = baseBo.mergingProfile(
            profile: profileBo,
            indexes: indexCounts.map { (created: $0.created, collected: $0.collected) },
            friendCount: friendsTotal
        )
        let isComplete = profileBo != nil && indexCounts != nil && friendsTotal != nil
        return FetchedProfile(user: merged, isComplete: isComplete)
    }

    private func indexCounts(username: String, token: String?) async throws -> IndexCounts {
        async let created = userAPI.getUserIndexes(username: username, limit: 1, offset: 0, accessToken: token).total
        async let collected = userAPI.getIndexCollections(username: username, limit: 1, offset: 0, accessToken: token).total
        return try await IndexCounts(created: created, collected: collected)
    }

    private func blocklistWrite(
        username: String,
        blocking: Bool,
        expectedSession: AccountSession? = nil,
        request: @escaping @Sendable (String) async throws -> [Int]
    ) async throws(CancellationError) -> Outcome<Void> {
        try await tokenStore.authenticatedOutcome(expectedSession: expectedSession) { session, token in
            let written = try await outcomeOf {
                try await request(token)
            }.onWebIfServerError(reason: .blockUnavailable) {
                let targetBox = Mutex<Int?>(nil)
                let resolveTargetId: @Sendable () async throws -> Int = {
                    let uid = try await self.userAPI.getP1User(username: username, accessToken: token).id
                    targetBox.withLock { $0 = uid }
                    return uid
                }
                if blocking {
                    try await self.webSessions.block(knownSession: session, userId: resolveTargetId)
                } else {
                    try await self.webSessions.unblock(knownSession: session, userId: resolveTargetId)
                }
                let blocklist = try await self.tokenStore.withSessionToken(knownSession: session) { _, readToken in
                    guard let readToken else { throw Failure.notLoggedIn }
                    return try await self.userAPI.getBlocklist(accessToken: readToken).blocklist
                }
                guard let targetId = targetBox.withLock({ $0 }),
                      blocklist.contains(targetId) == blocking else {
                    throw Failure.rejected(.blockUnavailable)
                }
                return blocklist
            }
            switch written {
            case .success(let ids):
                return try await outcomeOf {
                    try await self.blocked.record(session: session, ids: ids)
                }
            case .failed(let failure):
                return .failed(failure)
            }
        }
    }

    private func fetchPublicPage<DTO: Sendable, Mapped: Sendable>(
        offset: Int,
        limit: Int,
        fetch: @escaping @Sendable (String?) async throws -> P1PagedDTO<DTO>,
        transform: (DTO) -> Mapped
    ) async throws(CancellationError) -> Outcome<PagedResult<Mapped>> {
        try await outcomeOf {
            let page = try await self.tokenStore.withSessionToken { _, token in
                try await fetch(token)
            }
            return page.toPagedResult(offset: offset, limit: limit, transform: transform)
        }
    }

    private static func singleLoadStream(_ load: Load<UserBo>) -> AsyncStream<Load<UserBo>> {
        AsyncStream { continuation in
            continuation.yield(load)
            continuation.finish()
        }
    }
}

private extension UserBo {
    func mergingProfile(
        profile: UserBo?,
        indexes: (created: Int, collected: Int)?,
        friendCount: Int?
    ) -> UserBo {
        let base = profile.map { withProfile(of: $0) } ?? self
        return UserBo(
            id: base.id,
            username: base.username,
            nickname: base.nickname,
            avatarLarge: base.avatarLarge,
            avatarMedium: base.avatarMedium,
            avatarSmall: base.avatarSmall,
            sign: base.sign,
            site: profile?.site ?? base.site,
            location: profile?.location ?? base.location,
            bio: base.bio,
            joinedAtMillis: profile?.joinedAtMillis ?? base.joinedAtMillis,
            subjectStats: profile?.subjectStats ?? base.subjectStats,
            characterCount: profile?.characterCount ?? base.characterCount,
            personCount: profile?.personCount ?? base.personCount,
            blogCount: profile?.blogCount ?? base.blogCount,
            friendCount: friendCount ?? base.friendCount,
            groupCount: profile?.groupCount ?? base.groupCount,
            indexCreateCount: indexes?.created ?? base.indexCreateCount,
            indexCollectCount: indexes?.collected ?? base.indexCollectCount
        )
    }
}

private extension ProfileChange {
    func toForm() -> ProfileForm {
        switch self {
        case .nickname(let value):
            ProfileForm(nickname: value)
        case .sign(let value):
            ProfileForm(sign: value)
        case .bio(let value):
            ProfileForm(bio: value)
        case .avatar(let jpeg):
            ProfileForm(avatarJpeg: jpeg)
        }
    }
}
