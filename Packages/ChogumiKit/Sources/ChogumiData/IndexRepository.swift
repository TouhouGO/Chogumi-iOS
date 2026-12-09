import ChogumiModel
import ChogumiNetwork
import Foundation
import Synchronization

/// 目录仓库：详情、按类分页收录、留言、收藏与增删改查、带 5 分钟 15 次编辑配额守卫的最小编辑重排（失败尽力回滚）及收录归属反查。
public final class IndexRepository: Sendable {
    public static let entriesPageLimit = 100
    public static let titleMaxLength = IndexAPI.maxIndexTitleLength
    private static let userIndexesPageLimit = 100
    private static let membershipParallelRequests = 4

    private struct AccountQuota {
        var timestamps: [Int64] = []
        var reservations: [UUID: Int] = [:]

        mutating func prune(now: Int64) {
            let cutoff = now - indexEditWindowMillis
            timestamps.removeAll { $0 <= cutoff }
        }

        mutating func usedCount(now: Int64) -> Int {
            prune(now: now)
            return timestamps.count + reservations.values.reduce(0, +)
        }
    }

    private actor WriteCounter {
        private var count = 0
        private var continuations: [UUID: AsyncStream<Int>.Continuation] = [:]

        func current() -> Int { count }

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

    private let indexAPI: IndexAPI
    private let userAPI: UserAPI
    private let tokenStore: TokenStore
    private let webSessions: WebSessionRepository
    private let clock: any AppClock
    private let counter = WriteCounter()
    private let editQuotas = Mutex<[Int: AccountQuota]>([:])

    public init(
        indexAPI: IndexAPI,
        userAPI: UserAPI,
        tokenStore: TokenStore,
        webSessions: WebSessionRepository,
        clock: any AppClock = SystemClock()
    ) {
        self.indexAPI = indexAPI
        self.userAPI = userAPI
        self.tokenStore = tokenStore
        self.webSessions = webSessions
        self.clock = clock
    }

    /// 目录写成功次数流（供个人主页与目录列表页自动触发重拉）。
    public func writes() async -> AsyncStream<Int> {
        await counter.stream()
    }

    /// 当前累计目录写成功次数。
    public func writeCount() async -> Int {
        await counter.current()
    }

    /// 当前登录账号在 5 分钟滑动窗口内剩余的目录编辑配额（未登录返回 0）。
    public func remainingEditQuota() async -> Int {
        guard let session = try? await tokenStore.session(), session.isAuthenticated else {
            return 0
        }
        let now = clock.nowMillis()
        return editQuotas.withLock { quotas in
            var entry = quotas[session.viewerId] ?? AccountQuota()
            let used = entry.usedCount(now: now)
            quotas[session.viewerId] = entry
            return max(0, indexEditsPerWindow - used)
        }
    }

    public func getIndex(id: Int) async throws(CancellationError) -> Outcome<IndexDetailsBo> {
        try await outcomeOf {
            try await self.tokenStore.withSessionToken { session, token in
                try await self.indexAPI.getIndex(indexId: id, accessToken: token)
                    .toDetailsBo(currentUserId: session.userId)
            }
        }
    }

    public func getEntries(
        indexId: Int,
        category: IndexCategory,
        offset: Int = 0,
        limit: Int = IndexRepository.entriesPageLimit
    ) async throws(CancellationError) -> Outcome<PagedResult<IndexEntryBo>> {
        try await outcomeOf {
            try await self.tokenStore.withSessionToken { _, token in
                let page = try await self.indexAPI.getIndexRelated(
                    indexId: indexId,
                    cat: category.rawValue,
                    limit: limit,
                    offset: offset,
                    accessToken: token
                )
                return PagedResult(
                    items: page.data.compactMap { $0.toEntryBo() },
                    total: page.total,
                    nextOffset: PagedCursor.nextOffset(
                        offset: offset,
                        requestedLimit: limit,
                        total: page.total,
                        isEmpty: page.data.isEmpty
                    )
                )
            }
        }
    }

    public func getComments(indexId: Int) async throws(CancellationError) -> Outcome<[CommentThreadBo]> {
        try await outcomeOf {
            try await self.tokenStore.withSessionToken { session, token in
                try await self.indexAPI.getIndexComments(indexId: indexId, accessToken: token)
                    .map { $0.toCommentThreadBo(currentUserId: session.userId) }
            }
        }
    }

    /// 收藏或取消收藏目录（需要登录）：
    /// 服务端取消收藏目录接口恒返回 5xx，对 5xx 改走网页会话取消并回读确认。
    public func setCollected(indexId: Int, collected: Bool, expectedSession: AccountSession? = nil) async throws(CancellationError) -> Outcome<Void> {
        let result = try await tokenStore.authenticatedOutcome(expectedSession: expectedSession) { session, token in
            let apiOutcome = try await outcomeOf {
                if collected {
                    try await self.indexAPI.collectIndex(indexId: indexId, accessToken: token)
                } else {
                    try await self.indexAPI.uncollectIndex(indexId: indexId, accessToken: token)
                }
            }
            if collected {
                return apiOutcome
            }
            return try await apiOutcome.onWebIfServerError(reason: .indexUncollectUnavailable) {
                try await self.webSessions.perform(
                    knownSession: session,
                    referer: URL(string: BgmWeb.indexURL(id: indexId))
                ) { formhash in
                    BgmWeb.indexUncollectPath(id: indexId, formhash: formhash)
                }
                let refreshed = try await self.tokenStore.withSessionToken(knownSession: session) { _, currentToken in
                    try await self.indexAPI.getIndex(indexId: indexId, accessToken: currentToken)
                        .toDetailsBo(currentUserId: session.userId)
                }
                if refreshed.isCollected {
                    throw Failure.rejected(.indexUncollectUnavailable)
                }
            }
        }
        return await counted(result)
    }

    public func createIndex(
        title: String,
        description: String,
        isPrivate: Bool,
        expectedSession: AccountSession? = nil
    ) async throws(CancellationError) -> Outcome<Int> {
        let result: Outcome<Int> = try await tokenStore.authenticatedOutcome(expectedSession: expectedSession) { session, token in
            let outcome = try await outcomeOf {
                self.recordEdit(accountId: session.viewerId)
                return try await self.indexAPI.createIndex(
                    title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                    desc: description.trimmingCharacters(in: .whitespacesAndNewlines),
                    isPrivate: isPrivate,
                    accessToken: token
                )
            }
            self.observeRateLimit(accountId: session.viewerId, outcome: outcome)
            return outcome
        }
        return await counted(result)
    }

    public func updateIndex(
        indexId: Int,
        title: String,
        description: String,
        isPrivate: Bool,
        expectedSession: AccountSession? = nil
    ) async throws(CancellationError) -> Outcome<Void> {
        let result: Outcome<Void> = try await tokenStore.authenticatedOutcome(expectedSession: expectedSession) { session, token in
            let outcome = try await outcomeOf {
                self.recordEdit(accountId: session.viewerId)
                try await self.indexAPI.updateIndex(
                    indexId: indexId,
                    title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                    desc: description.trimmingCharacters(in: .whitespacesAndNewlines),
                    isPrivate: isPrivate,
                    accessToken: token
                )
            }
            self.observeRateLimit(accountId: session.viewerId, outcome: outcome)
            return outcome
        }
        return await counted(result)
    }

    public func deleteIndex(indexId: Int, expectedSession: AccountSession? = nil) async throws(CancellationError) -> Outcome<Void> {
        let result: Outcome<Void> = try await tokenStore.authenticatedOutcome(expectedSession: expectedSession) { session, token in
            let outcome = try await outcomeOf {
                self.recordEdit(accountId: session.viewerId)
                try await self.indexAPI.deleteIndex(indexId: indexId, accessToken: token)
            }
            self.observeRateLimit(accountId: session.viewerId, outcome: outcome)
            return outcome
        }
        return await counted(result)
    }

    public func addEntry(
        indexId: Int,
        target: IndexTarget,
        comment: String = "",
        expectedSession: AccountSession? = nil
    ) async throws(CancellationError) -> Outcome<Int> {
        let result: Outcome<Int> = try await tokenStore.authenticatedOutcome(expectedSession: expectedSession) { session, token in
            let outcome = try await outcomeOf {
                self.recordEdit(accountId: session.viewerId)
                return try await self.indexAPI.addRelated(
                    indexId: indexId,
                    cat: target.category.rawValue,
                    sid: target.id,
                    comment: comment.trimmingCharacters(in: .whitespacesAndNewlines),
                    accessToken: token
                )
            }
            self.observeRateLimit(accountId: session.viewerId, outcome: outcome)
            return outcome
        }
        return await counted(result)
    }

    public func removeEntry(indexId: Int, relatedId: Int, expectedSession: AccountSession? = nil) async throws(CancellationError) -> Outcome<Void> {
        let result: Outcome<Void> = try await tokenStore.authenticatedOutcome(expectedSession: expectedSession) { session, token in
            let outcome = try await outcomeOf {
                self.recordEdit(accountId: session.viewerId)
                try await self.indexAPI.deleteRelated(indexId: indexId, relatedId: relatedId, accessToken: token)
            }
            self.observeRateLimit(accountId: session.viewerId, outcome: outcome)
            return outcome
        }
        return await counted(result)
    }

    public func updateEntry(
        indexId: Int,
        relatedId: Int,
        order: Int,
        comment: String,
        expectedSession: AccountSession? = nil
    ) async throws(CancellationError) -> Outcome<Void> {
        let result: Outcome<Void> = try await tokenStore.authenticatedOutcome(expectedSession: expectedSession) { session, token in
            let outcome = try await outcomeOf {
                self.recordEdit(accountId: session.viewerId)
                try await self.indexAPI.updateRelated(
                    indexId: indexId,
                    relatedId: relatedId,
                    order: order,
                    comment: comment.trimmingCharacters(in: .whitespacesAndNewlines),
                    accessToken: token
                )
            }
            self.observeRateLimit(accountId: session.viewerId, outcome: outcome)
            return outcome
        }
        return await counted(result)
    }

    /// 逐条写入拖拽重排变更：
    /// - 写入前先在当前账号 5 分钟 15 次编辑配额窗口内原子预留 `changes.count` 个额度；配额不足直接返回 `.rejected(.indexEditQuotaExceeded)` 且不发任何写请求；
    /// - 中途遇非 429 失败或任务取消时，在独立非取消上下文里尽力将已写成的条目写回原排序值（429 限频时立刻停止并标记窗口饱和，避免无效回滚风暴）。
    public func reorderEntries(
        indexId: Int,
        changes: [IndexOrderChange],
        expectedSession: AccountSession? = nil
    ) async throws(CancellationError) -> Outcome<Void> {
        guard !changes.isEmpty else {
            return try await tokenStore.authenticatedOutcome(expectedSession: expectedSession) { _, _ in .success(()) }
        }
        let result: Outcome<Void> = try await tokenStore.authenticatedOutcome(expectedSession: expectedSession) { session, token in
            let accountId = session.viewerId
            guard let reservation = self.tryReserveEdits(accountId: accountId, count: changes.count) else {
                return .failed(.rejected(.indexEditQuotaExceeded))
            }
            defer {
                self.releaseReservation(accountId: accountId, token: reservation)
            }

            var written: [IndexOrderChange] = []
            var inFlight: IndexOrderChange?
            do {
                for change in changes {
                    try Task.checkCancellation()
                    self.consumeReservedEdit(accountId: accountId, token: reservation)
                    inFlight = change
                    let step = try await outcomeOf {
                        try await self.indexAPI.updateRelated(
                            indexId: indexId,
                            relatedId: change.relatedId,
                            order: change.order,
                            comment: change.comment,
                            accessToken: token
                        )
                    }
                    inFlight = nil
                    if case .failed(let failure) = step {
                        if case .http(status: 429, _) = failure {
                            self.markRateLimited(accountId: accountId)
                            return step
                        }
                        let toRollback = failure.mayHaveReachedServer ? (written + [change]) : written
                        await self.rollbackReorderEdits(
                            accountId: accountId,
                            indexId: indexId,
                            written: toRollback,
                            accessToken: token
                        )
                        return step
                    }
                    written.append(change)
                }
                return .success(())
            } catch is CancellationError {
                let toRollback = inFlight.map { written + [$0] } ?? written
                await self.rollbackReorderEdits(
                    accountId: accountId,
                    indexId: indexId,
                    written: toRollback,
                    accessToken: token
                )
                throw CancellationError()
            }
        }
        return await counted(result)
    }

    /// 反查当前账号创建的全部目录（含私密）是否已收录 `target`（有界 4 路并发）。
    public func membershipsOf(
        target: IndexTarget, expectedSession: AccountSession? = nil
    ) async throws(CancellationError) -> Outcome<[IndexMembership]> {
        try await tokenStore.authenticatedOutcome(expectedSession: expectedSession) { session, token in
            try await outcomeOf {
                guard let username = session.username, !username.isEmpty else {
                    throw Failure.notLoggedIn
                }
                let indexes = try await fetchAllPages(
                    limit: Self.userIndexesPageLimit,
                    maxConcurrentPages: Self.membershipParallelRequests
                ) { offset, limit in
                    try await self.userAPI.getUserIndexes(
                        username: username,
                        limit: limit,
                        offset: offset,
                        accessToken: token
                    ).toSlice()
                }.map { $0.toBo() }

                guard !indexes.isEmpty else { return [] }

                return try await withThrowingTaskGroup(of: (Int, IndexMembership).self) { group in
                    var nextIdx = 0
                    let initial = min(Self.membershipParallelRequests, indexes.count)
                    while nextIdx < initial {
                        let pos = nextIdx
                        let indexBo = indexes[pos]
                        nextIdx += 1
                        group.addTask {
                            let rows = try await fetchAllPages(
                                limit: Self.entriesPageLimit,
                                maxConcurrentPages: 1
                            ) { offset, limit in
                                try await self.indexAPI.getIndexRelated(
                                    indexId: indexBo.id,
                                    cat: target.category.rawValue,
                                    limit: limit,
                                    offset: offset,
                                    accessToken: token
                                ).toSlice()
                            }
                            let relatedId = rows.first(where: { $0.sid == target.id })?.id
                            return (pos, IndexMembership(index: indexBo, relatedId: relatedId))
                        }
                    }

                    var ordered = Array<IndexMembership?>(repeating: nil, count: indexes.count)
                    while let (pos, membership) = try await group.next() {
                        ordered[pos] = membership
                        if nextIdx < indexes.count {
                            let nextPos = nextIdx
                            let indexBo = indexes[nextPos]
                            nextIdx += 1
                            group.addTask {
                                let rows = try await fetchAllPages(
                                    limit: Self.entriesPageLimit,
                                    maxConcurrentPages: 1
                                ) { offset, limit in
                                    try await self.indexAPI.getIndexRelated(
                                        indexId: indexBo.id,
                                        cat: target.category.rawValue,
                                        limit: limit,
                                        offset: offset,
                                        accessToken: token
                                    ).toSlice()
                                }
                                let relatedId = rows.first(where: { $0.sid == target.id })?.id
                                return (nextPos, IndexMembership(index: indexBo, relatedId: relatedId))
                            }
                        }
                    }
                    return ordered.compactMap { $0 }
                }
            }
        }
    }

    // MARK: - Private

    private func rollbackReorderEdits(
        accountId: Int,
        indexId: Int,
        written: [IndexOrderChange],
        accessToken: String
    ) async {
        guard !written.isEmpty else { return }
        // 放入独立非取消任务执行尽力回滚，避免外部任务取消时在服务端留下部分重排状态。
        let rollbackTask = Task {
            for done in written {
                self.recordEdit(accountId: accountId)
                let rollback = try? await outcomeOf {
                    try await self.indexAPI.updateRelated(
                        indexId: indexId,
                        relatedId: done.relatedId,
                        order: done.previous,
                        comment: done.comment,
                        accessToken: accessToken
                    )
                }
                if case .failed(.http(status: 429, _)) = rollback {
                    self.markRateLimited(accountId: accountId)
                    break
                }
            }
        }
        await rollbackTask.value
    }

    private func tryReserveEdits(accountId: Int, count: Int) -> UUID? {
        guard count > 0 else { return UUID() }
        let now = clock.nowMillis()
        return editQuotas.withLock { quotas in
            var entry = quotas[accountId] ?? AccountQuota()
            let used = entry.usedCount(now: now)
            guard used + count <= indexEditsPerWindow else {
                quotas[accountId] = entry
                return nil
            }
            let token = UUID()
            entry.reservations[token] = count
            quotas[accountId] = entry
            return token
        }
    }

    private func consumeReservedEdit(accountId: Int, token: UUID) {
        let now = clock.nowMillis()
        editQuotas.withLock { quotas in
            var entry = quotas[accountId] ?? AccountQuota()
            entry.prune(now: now)
            if let remaining = entry.reservations[token], remaining > 1 {
                entry.reservations[token] = remaining - 1
            } else {
                entry.reservations.removeValue(forKey: token)
            }
            entry.timestamps.append(now)
            quotas[accountId] = entry
        }
    }

    private func releaseReservation(accountId: Int, token: UUID) {
        editQuotas.withLock { quotas in
            guard var entry = quotas[accountId] else { return }
            entry.reservations.removeValue(forKey: token)
            quotas[accountId] = entry
        }
    }

    private func recordEdit(accountId: Int) {
        let now = clock.nowMillis()
        editQuotas.withLock { quotas in
            var entry = quotas[accountId] ?? AccountQuota()
            entry.prune(now: now)
            entry.timestamps.append(now)
            quotas[accountId] = entry
        }
    }

    private func markRateLimited(accountId: Int) {
        let now = clock.nowMillis()
        editQuotas.withLock { quotas in
            var entry = quotas[accountId] ?? AccountQuota()
            entry.prune(now: now)
            let missing = max(0, indexEditsPerWindow - entry.timestamps.count)
            if missing > 0 {
                entry.timestamps.append(contentsOf: repeatElement(now, count: missing))
            }
            quotas[accountId] = entry
        }
    }

    private func observeRateLimit<T>(accountId: Int, outcome: Outcome<T>) {
        if case .failed(.http(status: 429, _)) = outcome {
            markRateLimited(accountId: accountId)
        }
    }

    private func counted<T>(_ outcome: Outcome<T>) async -> Outcome<T> {
        if case .success = outcome {
            await counter.increment()
        }
        return outcome
    }
}
