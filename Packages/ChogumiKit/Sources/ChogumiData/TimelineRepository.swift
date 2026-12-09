import ChogumiModel
import ChogumiNetwork
import Foundation

/// 时间线仓库（纯内存、按账户会话与 `TimelineQuery` 隔离、不落 SQLite）：
///
/// - 每份 feed 由 `Pager` 管理首屏、刷新、续取与错误状态；游标按 `until`（上一页最后一条 ID）推进，
///   短页仍继续，仅以空页或游标不前进停止；
/// - 全站、好友 feed 经 `BlockedUsersFilter` 动态隐藏绝交用户动态（原始数据留在 `Pager` 中，名单变更当场重算）；
///   个人时间线（`.user`）是主动查看对方主页，不过滤也不等待绝交名单；
/// - 个人时间线按需淘汰已无订阅者的旧 feed；写操作（发、回复、删、贴贴）按会话排队串行执行。
@MainActor
public final class TimelineRepository {
    public static let userCacheSize = 200
    private static let userTimelinePageLimit = 20
    private static let poisonSkipRefinementLimit = 10

    private struct FeedKey: Hashable, Sendable {
        let session: AccountSession
        let query: TimelineQuery
    }

    private final class Feed {
        let key: FeedKey
        var pager: Pager<TimelineItemBo, TimelineItemBo>!
        /// 第 n 页请求使用的 `until`：第 0 页为 `nil`，后续每页为上一页最后一条的 ID。
        var cursors: [Int64?] = [nil]

        init(key: FeedKey) {
            self.key = key
        }
    }

    private final class ObserverSlot {
        var value: PagedList<TimelineItemBo> = PagedList()
        var continuations: [UUID: AsyncStream<PagedList<TimelineItemBo>>.Continuation] = [:]

        func set(_ next: PagedList<TimelineItemBo>) {
            value = next
            for continuation in continuations.values {
                continuation.yield(next)
            }
        }
    }

    private let timelineAPI: TimelineAPI
    private let nextAPI: NextAPI
    private let userAPI: UserAPI
    private let tokenStore: TokenStore
    private let webSessions: WebSessionRepository

    private var feeds: [FeedKey: Feed] = [:]
    private var observers: [TimelineQuery: ObserverSlot] = [:]
    private var users = LRUCache<Int, UserBo>(maxCount: TimelineRepository.userCacheSize)
    private var userAliases = LRUCache<String, UserBo>(maxCount: TimelineRepository.userCacheSize * 3)
    private var activeSession: AccountSession?

    private let actionLock = AsyncSerialLock()
    private let authorLock = AsyncSerialLock()

    private var blocked: BlockedUsersFilter!
    private var sessionObserverTask: Task<Void, Never>?
    private var backgroundRefreshTasks: [UUID: Task<Void, Never>] = [:]

    public init(
        timelineAPI: TimelineAPI,
        nextAPI: NextAPI,
        userAPI: UserAPI,
        tokenStore: TokenStore,
        webSessions: WebSessionRepository,
        blockedUsers: any BlockedUsersFeed = NoopBlockedUsersFeed()
    ) {
        self.timelineAPI = timelineAPI
        self.nextAPI = nextAPI
        self.userAPI = userAPI
        self.tokenStore = tokenStore
        self.webSessions = webSessions

        self.blocked = BlockedUsersFilter(feed: blockedUsers) { [weak self] in
            guard let self else { return }
            for feed in self.feeds.values where feed.key.query.mode != .user {
                feed.pager.represent()
            }
        }

        self.sessionObserverTask = Task { @MainActor [weak self] in
            let stream = await tokenStore.sessionsWhenAvailable()
            for await session in stream {
                guard !Task.isCancelled, let self else { break }
                if (try? await tokenStore.isCurrent(session)) == true {
                    self.activate(session)
                }
            }
        }
    }

    isolated deinit {
        sessionObserverTask?.cancel()
        for task in backgroundRefreshTasks.values {
            task.cancel()
        }
        backgroundRefreshTasks.removeAll()
        for feed in feeds.values {
            feed.pager.clear()
        }
        for slot in observers.values {
            for continuation in slot.continuations.values {
                continuation.finish()
            }
        }
    }

    /// 订阅某 `query` 的分页状态流；首次加载 / 重试由 `refresh` 显式触发。
    public func observe(_ query: TimelineQuery) -> AsyncStream<PagedList<TimelineItemBo>> {
        let normalized = normalize(query)
        if normalized.mode == .user {
            dropUnwatchedUserFeeds(except: normalized)
        }
        let slot = observerOf(normalized)
        let id = UUID()
        let (stream, continuation) = AsyncStream<PagedList<TimelineItemBo>>.makeStream()
        slot.continuations[id] = continuation
        continuation.yield(slot.value)
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.observers[normalized]?.continuations.removeValue(forKey: id)
            }
        }
        return stream
    }

    /// 同步读取某 `query` 当前分页状态快照。
    public func currentState(for query: TimelineQuery) -> PagedList<TimelineItemBo> {
        let normalized = normalize(query)
        return observers[normalized]?.value ?? PagedList()
    }

    /// 从第一页重取。返回界面未直接展示的刷新失败原因（已有内容时刷新失败）；
    /// 成功、或失败已记入 `PagedList.error`、或仅因换号取消时返回 `nil`。
    @discardableResult
    public func refresh(
        _ query: TimelineQuery,
        userInitiated: Bool = false
    ) async -> Failure? {
        let normalized = normalize(query)
        let feed: Feed
        do {
            feed = try await feedOf(normalized)
        } catch is CancellationError {
            return nil
        } catch {
            let failure = (try? classifyFailure(error)) ?? .unknown
            let slot = observerOf(normalized)
            if slot.value.items.isEmpty {
                slot.set(PagedList(isLoading: false, error: failure))
                return nil
            }
            return failure == .sessionChanged ? nil : failure
        }

        if feed.pager.isActive && !observerOf(feed.key.query).value.isLoadingMore {
            await feed.pager.waitForIdle()
            return nil
        }

        var failure: Failure?
        feed.pager.reload(showIndicator: userInitiated) { reloadFailure in
            failure = reloadFailure
        }
        await feed.pager.waitForIdle()
        return failure == .sessionChanged ? nil : failure
    }

    /// 触底续取下一页；失败记入 `PagedList.loadMoreError`。
    public func loadMore(_ query: TimelineQuery) async {
        let normalized = normalize(query)
        guard let feed = try? await feedOf(normalized) else { return }
        feed.pager.loadMore()
        if observerOf(feed.key.query).value.isLoadingMore {
            await feed.pager.waitForIdle()
        }
    }

    /// 拉取某条动态的回复列表（楼层 + 楼中楼），顺带刷新内存作者缓存。
    public func replies(id: Int64) async throws(CancellationError) -> Outcome<[CommentThreadBo]> {
        try await outcomeOf {
            let session = try await self.tokenStore.session()
            let token = try await self.tokenStore.token(for: session)
            let comments = try await self.timelineAPI.getReplies(id: id, accessToken: token)
            return try await self.tokenStore.commitForSession(session) {
                await MainActor.run {
                    for comment in comments {
                        if let author = comment.user?.toUserBo() {
                            self.cacheUser(author)
                        }
                        for sub in comment.replies {
                            if let subAuthor = sub.user?.toUserBo() {
                                self.cacheUser(subAuthor)
                            }
                        }
                    }
                    return comments.map { $0.toCommentThreadBo(currentUserId: session.userId) }
                }
            }
        }
    }

    /// 发表吐槽说说：通过后刷新当前会话已加载 feed；403 映射为 `.postingNotAllowed`。
    public func publish(
        text: String,
        turnstileToken: String,
        expectedSession: AccountSession? = nil
    ) async throws(CancellationError) -> Outcome<Int64> {
        let result = try await tokenStore.queuedAuthenticatedOutcome(lock: actionLock, expectedSession: expectedSession) { session, token in
            try await outcomeOf {
                try Self.validateContent(text: text, turnstileToken: turnstileToken)
                guard text.count <= timelineTextLimit else {
                    throw Failure.badResponse
                }
                let id = try await self.timelineAPI.publish(
                    content: text,
                    turnstileToken: turnstileToken,
                    accessToken: token
                )
                try await self.tokenStore.requireCurrent(session)
                await MainActor.run {
                    self.refreshLoadedFeeds(for: session)
                }
                return id
            }
        }
        return result.forbiddenAs(.postingNotAllowed)
    }

    /// 回复一条动态（`replyTo == 0` 表示直接回复动态本体）；成功后各列表回复数 +1。
    public func reply(
        id: Int64,
        text: String,
        replyTo: Int,
        turnstileToken: String,
        expectedSession: AccountSession? = nil
    ) async throws(CancellationError) -> Outcome<Int64> {
        let result = try await tokenStore.queuedAuthenticatedOutcome(lock: actionLock, expectedSession: expectedSession) { session, token in
            try await outcomeOf {
                try Self.validateContent(text: text, turnstileToken: turnstileToken)
                guard replyTo >= 0 else {
                    throw Failure.badResponse
                }
                let replyId = try await self.timelineAPI.reply(
                    id: id,
                    content: text,
                    replyTo: Int64(replyTo),
                    turnstileToken: turnstileToken,
                    accessToken: token
                )
                try await self.updateItems(session: session, id: id) { current in
                    current.withReplies(current.replies + 1)
                }
                return replyId
            }
        }
        return result.forbiddenAs(.postingNotAllowed)
    }

    /// 发布未获得确切结果（超时/断连）时，重取当前账号已加载的所有 feed。
    public func refreshLoadedFeeds() async {
        guard let session = try? await tokenStore.session() else { return }
        refreshLoadedFeeds(for: session)
    }

    /// 删除自己的动态：开放接口 5xx 时经网页会话删除，成功后直接从本地各 feed 移除（不回读服务端缓存）。
    public func delete(
        id: Int64, expectedSession: AccountSession? = nil
    ) async throws(CancellationError) -> Outcome<Void> {
        try await tokenStore.queuedAuthenticatedOutcome(lock: actionLock, expectedSession: expectedSession) { session, token in
            let item = await MainActor.run { self.cachedItem(session: session, id: id) }
            guard let item, item.isOwn else {
                return .failed(.badResponse)
            }
            let deleted = try await outcomeOf {
                try await self.tokenStore.requireCurrent(session)
                try await self.timelineAPI.delete(id: id, accessToken: token)
            }.onWebIfServerError(reason: .timelineDeleteUnavailable) {
                guard let userKey = session.username, !userKey.isEmpty else {
                    throw Failure.rejected(.timelineDeleteUnavailable)
                }
                try await self.webSessions.eraseTimeline(knownSession: session, id: id) { page in
                    BgmWeb.userTimelineURL(userKey: userKey, page: page)
                }
            }
            switch deleted {
            case .success:
                return try await outcomeOf {
                    try await self.updateItems(session: session, id: id) { _ in nil }
                }
            case .failed:
                return deleted
            }
        }
    }

    /// 动态贴贴：`value != nil` 为替换/贴上，`nil` 为取消；按 `reactionTarget` 分流至说说或收藏短评接口并本地回写。
    public func react(
        id: Int64, value: Int?, expectedSession: AccountSession? = nil
    ) async throws(CancellationError) -> Outcome<Void> {
        try await tokenStore.queuedAuthenticatedOutcome(lock: actionLock, expectedSession: expectedSession) { session, token in
            try await outcomeOf {
                let item = await MainActor.run { self.cachedItem(session: session, id: id) }
                guard let item, let target = item.reactionTarget else {
                    throw Failure.badResponse
                }
                if let value, !target.palette.contains(value) {
                    throw Failure.badResponse
                }
                try await self.tokenStore.requireCurrent(session)
                switch target {
                case .status:
                    try await self.timelineAPI.react(id: id, value: value, accessToken: token)
                case .collect(_, let collectId):
                    try await self.nextAPI.setSubjectCollectReaction(
                        collectId: collectId,
                        value: value,
                        accessToken: token
                    )
                }
                try await self.updateItems(session: session, id: id) { current in
                    current.withReactions(current.reactions.withMyReaction(value))
                }
            }
        }
    }

    // MARK: - Private

    private func observerOf(_ query: TimelineQuery) -> ObserverSlot {
        if let existing = observers[query] {
            return existing
        }
        let created = ObserverSlot()
        observers[query] = created
        return created
    }

    private func dropUnwatchedUserFeeds(except: TimelineQuery) {
        let unwatched = observers.compactMap { query, slot -> TimelineQuery? in
            guard query.mode == .user, query != except, slot.continuations.isEmpty else {
                return nil
            }
            return query
        }
        guard !unwatched.isEmpty else { return }
        let unwatchedSet = Set(unwatched)
        for query in unwatchedSet {
            observers.removeValue(forKey: query)
        }
        let droppedKeys = feeds.keys.filter { unwatchedSet.contains($0.query) }
        for key in droppedKeys {
            if let dropped = feeds.removeValue(forKey: key) {
                dropped.pager.clear()
            }
        }
    }

    private func normalize(_ query: TimelineQuery) -> TimelineQuery {
        if query.mode == .user {
            TimelineQuery(
                mode: .user,
                username: query.username?.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        } else {
            TimelineQuery(mode: query.mode, username: nil)
        }
    }

    private func activate(_ session: AccountSession) {
        guard activeSession != session else { return }
        let oldFeeds = Array(feeds.values)
        feeds.removeAll()
        for feed in oldFeeds {
            feed.pager.clear()
        }
        users.removeAll()
        userAliases.removeAll()
        for slot in observers.values {
            slot.set(PagedList())
        }
        activeSession = session
    }

    private func feedOf(_ query: TimelineQuery) async throws -> Feed {
        let session = try await tokenStore.session()
        try await tokenStore.commitForSession(session) {
            await MainActor.run {
                self.activate(session)
            }
        }
        let key = FeedKey(session: session, query: query)
        if let existing = feeds[key] {
            return existing
        }
        let created = newFeed(key: key)
        feeds[key] = created
        return created
    }

    private func newFeed(key: FeedKey) -> Feed {
        let feed = Feed(key: key)
        let slot = observerOf(key.query)
        feed.pager = Pager<TimelineItemBo, TimelineItemBo>(
            read: { slot.value },
            // Feed 拥有 Pager。淘汰 Feed 后，Pager 的回写闭包不能继续持有它。
            write: { [weak self, weak feed] transform in
                guard let self, let feed, self.feeds[key] === feed else { return }
                var copy = slot.value
                transform(&copy)
                slot.set(copy)
            },
            idOf: { $0.id },
            present: { [weak self] items in
                guard key.query.mode != .user, let self else { return items }
                return self.blocked.visible(items, authorOf: \.uid)
            },
            fetchPage: { [weak self] position in
                guard let self else { return .failed(.unknown) }
                return try await self.fetchPage(key: key, position: position)
            }
        )
        return feed
    }

    private func fetchPage(
        key: FeedKey,
        position: Int
    ) async throws(CancellationError) -> Outcome<PagedResult<TimelineItemBo>> {
        try await outcomeOf {
            guard let feed = self.feeds[key] else {
                throw SessionChangedError()
            }
            let feedID = ObjectIdentifier(feed)
            let cursor: Int64? = position < feed.cursors.count ? feed.cursors[position] : nil
            let target: UserBo?
            if key.query.mode == .user {
                guard let name = key.query.username, !name.isEmpty else {
                    throw Failure.badResponse
                }
                target = try await self.resolveUser(name: name, session: key.session)
            } else {
                target = nil
            }
            let token = try await self.tokenStore.token(for: key.session)
            let page: [P1TimelineDTO]
            if let target {
                page = try await self.fetchUserTimelinePage(
                    username: target.username,
                    cursor: cursor,
                    token: token
                )
            } else {
                let mode = (!key.session.isAuthenticated || key.query.mode == .all) ? "all" : "friends"
                page = try await self.blocked.alongside {
                    try await self.timelineAPI.getTimeline(mode: mode, until: cursor, accessToken: token)
                }
            }
            return try await self.tokenStore.commitForSession(key.session) {
                await MainActor.run {
                    if let target {
                        self.cacheUser(target)
                    }
                    for dto in page {
                        if let author = dto.user?.toUserBo() {
                            self.cacheUser(author)
                        }
                    }
                    let items = page.map { dto in
                        dto.toTimelineItem(
                            currentUserId: key.session.userId,
                            fallbackUser: self.users.value(forKey: dto.uid) ?? target
                        )
                    }
                    let next = page.last?.id
                    let stopped: Bool
                    if let next {
                        stopped = cursor != nil && next >= cursor!
                    } else {
                        stopped = true
                    }
                    if !stopped, let next, let activeFeed = self.feeds[key], ObjectIdentifier(activeFeed) == feedID {
                        if activeFeed.cursors.count > position + 1 {
                            activeFeed.cursors.removeSubrange((position + 1)...)
                        }
                        activeFeed.cursors.append(next)
                    }
                    return PagedResult(
                        items: items,
                        total: 0,
                        nextOffset: stopped ? nil : position + 1
                    )
                }
            }
        }
    }

    private func cacheUser(_ user: UserBo) {
        users.setValue(user, forKey: user.id)
        userAliases.setValue(user, forKey: user.username)
        userAliases.setValue(user, forKey: String(user.id))
    }

    private func resolveUser(name: String, session: AccountSession) async throws -> UserBo {
        try await authorLock.withLock {
            if let cached = await MainActor.run(body: { self.userAliases.value(forKey: name) }) {
                return cached
            }
            let token = try await self.tokenStore.token(for: session)
            let user = try await self.userAPI.getUser(username: name, accessToken: token).toUserBo()
            try await self.tokenStore.commitForSession(session) {
                await MainActor.run {
                    self.cacheUser(user)
                    self.userAliases.setValue(user, forKey: name)
                }
            }
            return user
        }
    }

    private func refreshLoadedFeeds(for session: AccountSession) {
        let queries = feeds.keys.filter { $0.session == session }.map(\.query)
        for query in queries {
            let taskID = UUID()
            let task = Task { @MainActor [weak self] in
                defer { self?.backgroundRefreshTasks.removeValue(forKey: taskID) }
                guard let self else { return }
                let stillCurrent = (try? await self.tokenStore.isCurrent(session)) ?? false
                if stillCurrent {
                    _ = await self.refresh(query)
                }
            }
            backgroundRefreshTasks[taskID] = task
        }
    }

    private func cachedItem(session: AccountSession, id: Int64) -> TimelineItemBo? {
        for key in feeds.keys where key.session == session {
            if let found = observers[key.query]?.value.items.first(where: { $0.id == id }) {
                return found
            }
        }
        return nil
    }

    private func updateItems(
        session: AccountSession,
        id: Int64,
        transform: @escaping @Sendable (TimelineItemBo) -> TimelineItemBo?
    ) async throws {
        try await tokenStore.commitForSession(session) {
            await MainActor.run {
                for (key, feed) in self.feeds where key.session == session {
                    feed.pager.edit { items in
                        items.compactMap { item in
                            item.id == id ? transform(item) : item
                        }
                    }
                }
            }
        }
    }

    /// 拉取个人时间线一页；当某 `until` 窗口命中服务端已知 500（关联条目已被删除，上游 issue #1467）时，
    /// 先二分收缩 `limit` 抢救坏行之前的正常条目，若紧邻游标即是坏行则在确认端点本身健康（`until=1` 返回 200）后
    /// 指数向下跨过坏行并有界二分收紧边界，避免翻页在坏游标处永久卡死。
    private func fetchUserTimelinePage(
        username: String,
        cursor: Int64?,
        token: String?
    ) async throws -> [P1TimelineDTO] {
        do {
            return try await timelineAPI.getUserTimeline(
                username: username,
                limit: Self.userTimelinePageLimit,
                until: cursor,
                accessToken: token
            )
        } catch let primaryError {
            guard Self.isHTTP500(primaryError) else {
                throw primaryError
            }
            return try await recoverUserTimelinePageFrom500(
                username: username,
                cursor: cursor,
                token: token,
                primaryError: primaryError
            )
        }
    }

    private func recoverUserTimelinePageFrom500(
        username: String,
        cursor: Int64?,
        token: String?,
        primaryError: any Error
    ) async throws -> [P1TimelineDTO] {
        try Task.checkCancellation()
        // Phase A：先用 limit=1 判断紧邻游标是否正常；若正常，二分最大可用 limit 保留坏行之前的全部正常条目。
        do {
            let firstPage = try await timelineAPI.getUserTimeline(
                username: username,
                limit: 1,
                until: cursor,
                accessToken: token
            )
            if firstPage.isEmpty {
                return []
            }
            return try await salvagePrefixBeforePoison(
                username: username,
                cursor: cursor,
                firstPage: firstPage,
                token: token
            )
        } catch let probeError {
            guard Self.isHTTP500(probeError) else {
                throw probeError
            }
        }

        // Phase B：紧邻游标即是坏行，仅当存在可递减的正游标时跨过坏行。
        guard let startCursor = cursor, startCursor > 1 else {
            throw primaryError
        }

        // 健康探针：若 until=1 也 500 说明服务端整体故障而非单行坏数据，立刻停止探测并原样报错。
        try Task.checkCancellation()
        let sanityPage: [P1TimelineDTO]
        do {
            sanityPage = try await timelineAPI.getUserTimeline(
                username: username,
                limit: 1,
                until: 1,
                accessToken: token
            )
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw primaryError
        }

        var bestLow: Int64 = 1
        var bestPage = sanityPage
        var failingHigh = startCursor
        var step: Int64 = 1

        // 指数倍增向下探测，定位紧邻坏行下方的有效游标区间 [bestLow, failingHigh)。
        while failingHigh > 1 {
            try Task.checkCancellation()
            let candidate = startCursor - step
            if candidate <= 1 {
                break
            }
            do {
                let page = try await timelineAPI.getUserTimeline(
                    username: username,
                    limit: 1,
                    until: candidate,
                    accessToken: token
                )
                bestLow = candidate
                bestPage = page
                break
            } catch let gallopError {
                guard Self.isHTTP500(gallopError) else {
                    throw gallopError
                }
                failingHigh = candidate
                if step > Int64.max / 8 {
                    break
                }
                step *= 8
            }
        }

        // 有界二分收紧 [bestLow, failingHigh)，尽量不跳过紧跟在坏行之后的正常条目。
        var refineSteps = 0
        while failingHigh - bestLow > 1 && refineSteps < Self.poisonSkipRefinementLimit {
            try Task.checkCancellation()
            refineSteps += 1
            let mid = bestLow + (failingHigh - bestLow) / 2
            do {
                let page = try await timelineAPI.getUserTimeline(
                    username: username,
                    limit: 1,
                    until: mid,
                    accessToken: token
                )
                bestLow = mid
                bestPage = page
            } catch is CancellationError {
                throw CancellationError()
            } catch let refineError where Self.isHTTP500(refineError) {
                failingHigh = mid
            } catch {
                // 已有可推进的 (bestLow, bestPage)，收紧阶段遇到非 500 瞬断时保留已确认恢复结果。
                break
            }
        }

        if bestPage.isEmpty {
            return []
        }

        // 从确认安全的新起点恢复整页拉取；若紧接着 20 条内又含另一条坏行，回退到 Phase A 抢救安全前缀。
        do {
            return try await timelineAPI.getUserTimeline(
                username: username,
                limit: Self.userTimelinePageLimit,
                until: bestLow,
                accessToken: token
            )
        } catch is CancellationError {
            throw CancellationError()
        } catch let fullPageError where Self.isHTTP500(fullPageError) {
            return try await salvagePrefixBeforePoison(
                username: username,
                cursor: bestLow,
                firstPage: bestPage,
                token: token
            )
        } catch {
            return bestPage
        }
    }

    private func salvagePrefixBeforePoison(
        username: String,
        cursor: Int64?,
        firstPage: [P1TimelineDTO],
        token: String?
    ) async throws -> [P1TimelineDTO] {
        var bestPage = firstPage
        var low = 1
        var high = Self.userTimelinePageLimit - 1
        while low < high {
            try Task.checkCancellation()
            let mid = low + (high - low + 1) / 2
            do {
                let candidate = try await timelineAPI.getUserTimeline(
                    username: username,
                    limit: mid,
                    until: cursor,
                    accessToken: token
                )
                bestPage = candidate
                if candidate.count < mid {
                    break
                }
                low = mid
            } catch is CancellationError {
                throw CancellationError()
            } catch let probeError where Self.isHTTP500(probeError) {
                high = mid - 1
            } catch {
                break
            }
        }
        return bestPage
    }

    private nonisolated static func isHTTP500(_ error: any Error) -> Bool {
        if let failure = try? classifyFailure(error),
           case .http(let status, _) = failure {
            return status == 500
        }
        return false
    }

    private nonisolated static func validateContent(text: String, turnstileToken: String) throws {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !turnstileToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw Failure.badResponse
        }
    }
}

private extension TimelineItemBo {
    func withReplies(_ newReplies: Int) -> TimelineItemBo {
        TimelineItemBo(
            id: id,
            uid: uid,
            user: user,
            cat: cat,
            type: type,
            createdAtMillis: createdAtMillis,
            text: text,
            targets: targets,
            reactions: reactions,
            replies: newReplies,
            reactionTarget: reactionTarget,
            batch: batch,
            isOwn: isOwn
        )
    }

    func withReactions(_ newReactions: [CommentReactionBo]) -> TimelineItemBo {
        TimelineItemBo(
            id: id,
            uid: uid,
            user: user,
            cat: cat,
            type: type,
            createdAtMillis: createdAtMillis,
            text: text,
            targets: targets,
            reactions: newReactions,
            replies: replies,
            reactionTarget: reactionTarget,
            batch: batch,
            isOwn: isOwn
        )
    }
}
