import ChogumiModel
import ChogumiNetwork
import Foundation

/// 社区功能可见性闸门（专注模式下关闭社区时，停止一切通知/未读短信网络请求并将计数强制归零）。
public protocol CommunityFeatureGate: Sendable {
    func isCommunityEnabled() async throws -> Bool
    func communityEnabledChanges() -> AsyncStream<Bool>
}

/// 固定开关实现（适用于默认始终开启或关闭社区的调用方）。
public struct StaticCommunityFeatureGate: CommunityFeatureGate {
    public let enabled: Bool

    public init(enabled: Bool = true) {
        self.enabled = enabled
    }

    public func isCommunityEnabled() async throws -> Bool {
        enabled
    }

    public func communityEnabledChanges() -> AsyncStream<Bool> {
        AsyncStream { continuation in
            continuation.yield(enabled)
        }
    }
}

/// 可动态切换的内存社区开关（供设置页接入与单元测试使用）。
public actor InMemoryCommunityFeatureGate: CommunityFeatureGate {
    private var enabled: Bool
    private var continuations: [UUID: AsyncStream<Bool>.Continuation] = [:]

    public init(enabled: Bool = true) {
        self.enabled = enabled
    }

    public func setEnabled(_ next: Bool) {
        guard enabled != next else { return }
        enabled = next
        for continuation in continuations.values {
            continuation.yield(next)
        }
    }

    public func isCommunityEnabled() async throws -> Bool {
        enabled
    }

    public nonisolated func communityEnabledChanges() -> AsyncStream<Bool> {
        AsyncStream { continuation in
            let id = UUID()
            Task {
                await self.register(id: id, continuation: continuation)
            }
            continuation.onTermination = { [weak self] _ in
                Task { await self?.remove(id: id) }
            }
        }
    }

    private func register(id: UUID, continuation: AsyncStream<Bool>.Continuation) {
        continuations[id] = continuation
        continuation.yield(enabled)
    }

    private func remove(id: UUID) {
        continuations.removeValue(forKey: id)
    }
}

/// 社区通知与站内未读短信仓库：
///
/// - `GET /p1/notify?unread=true&limit=1` 返回的 `total` 为当前用户全部未读通知数（`user_new_notify`）；
/// - 站内未读短信读取网页 `/json/notify` 的 `pm_count`（无网页会话时恒为 0、不发请求）；
/// - 以 `featureGate.isCommunityEnabled()` 与 `session.isAuthenticated` 为唯二闸门，任一关闭时归零且不发请求；
/// - 读写分离锁与代数（`accessGeneration` / `writeGeneration` / `readGeneration` / `messagesEpoch`）保证清已读或换号期间迟到的旧读取绝不倒灌覆盖。
public final class NotificationRepository: Sendable {
    public static let unreadNoticeLimit = 40
    public static let defaultListLimit = 40
    private static let maxSupersededListRetries = 3

    private struct Access: Equatable, Sendable {
        let session: AccountSession
        let community: Bool

        var isAllowed: Bool { community && session.isAuthenticated }
    }

    private struct Round: Sendable {
        let access: Access
        let accessEpoch: UInt64
        let writeGeneration: UInt64
        let readGeneration: UInt64
        let readingDuringWrite: Bool
    }

    private enum PublishReadOutcome: Equatable, Sendable {
        case published
        case superseded
        case accessInvalid
    }

    private actor State {
        private var currentAccess: Access?
        private var accessGeneration: UInt64 = 0
        private var writeGeneration: UInt64 = 0
        private var readGeneration: UInt64 = 0
        private var publishedRead: UInt64 = 0
        private var activeWrites = 0
        private var messagesEpoch: UInt64 = 0
        private var messagesReadGeneration: UInt64 = 0
        private var publishedMessagesRead: UInt64 = 0

        private var unreadNoticesCount = 0
        private var unreadMessagesCount = 0
        private var knownUnreadNoticeIds: Set<Int> = []
        private var knownReadNoticeIds: Set<Int> = []

        private var noticeContinuations: [UUID: AsyncStream<Int>.Continuation] = [:]
        private var messageContinuations: [UUID: AsyncStream<Int>.Continuation] = [:]
        private var totalContinuations: [UUID: AsyncStream<Int>.Continuation] = [:]
        private var writeIdleWaiters: [UUID: CheckedContinuation<Void, any Error>] = [:]

        func currentNotices() -> Int { unreadNoticesCount }
        func currentMessages() -> Int { unreadMessagesCount }
        func currentTotal() -> Int { unreadNoticesCount + unreadMessagesCount }

        func noticesStream() -> AsyncStream<Int> {
            let id = UUID()
            let (stream, continuation) = AsyncStream<Int>.makeStream()
            noticeContinuations[id] = continuation
            continuation.yield(unreadNoticesCount)
            continuation.onTermination = { [weak self] _ in
                Task { await self?.removeNoticeContinuation(id) }
            }
            return stream
        }

        func messagesStream() -> AsyncStream<Int> {
            let id = UUID()
            let (stream, continuation) = AsyncStream<Int>.makeStream()
            messageContinuations[id] = continuation
            continuation.yield(unreadMessagesCount)
            continuation.onTermination = { [weak self] _ in
                Task { await self?.removeMessageContinuation(id) }
            }
            return stream
        }

        func totalStream() -> AsyncStream<Int> {
            let id = UUID()
            let (stream, continuation) = AsyncStream<Int>.makeStream()
            totalContinuations[id] = continuation
            continuation.yield(unreadNoticesCount + unreadMessagesCount)
            continuation.onTermination = { [weak self] _ in
                Task { await self?.removeTotalContinuation(id) }
            }
            return stream
        }

        @discardableResult
        func synchronize(_ access: Access) -> Access {
            if access != currentAccess {
                currentAccess = access
                accessGeneration &+= 1
                activeWrites = 0
                messagesEpoch &+= 1
                knownUnreadNoticeIds.removeAll()
                knownReadNoticeIds.removeAll()
                setUnreadCounts(notices: 0, messages: 0)
                resumeWriteIdleWaitersIfIdle()
            }
            return access
        }

        func beginRound(access: Access, write: Bool) -> Round? {
            let synced = synchronize(access)
            guard synced.isAllowed else { return nil }
            if write {
                writeGeneration &+= 1
                activeWrites += 1
            } else {
                readGeneration &+= 1
            }
            return Round(
                access: synced,
                accessEpoch: accessGeneration,
                writeGeneration: writeGeneration,
                readGeneration: readGeneration,
                readingDuringWrite: activeWrites > 0
            )
        }

        func publishRead(
            round: Round,
            latestAccess: Access,
            total: Int,
            notices: [NoticeBo] = []
        ) -> PublishReadOutcome {
            let synced = synchronize(latestAccess)
            guard isCurrent(round: round, access: synced) else { return .accessInvalid }
            guard round.writeGeneration == writeGeneration &&
                !round.readingDuringWrite &&
                activeWrites == 0 &&
                round.readGeneration >= publishedRead else {
                return .superseded
            }
            for notice in notices {
                if notice.unread {
                    knownUnreadNoticeIds.insert(notice.id)
                    knownReadNoticeIds.remove(notice.id)
                } else {
                    knownReadNoticeIds.insert(notice.id)
                    knownUnreadNoticeIds.remove(notice.id)
                }
            }
            if total <= 0 {
                knownReadNoticeIds.formUnion(knownUnreadNoticeIds)
                knownUnreadNoticeIds.removeAll()
            }
            setUnreadCounts(notices: max(0, total), messages: unreadMessagesCount)
            publishedRead = round.readGeneration
            return .published
        }

        /// 收尾清已读写入；若 `markedId` 属于未知已读态（既不在已知未读集合也不在已知已读集合），返回 `true` 通知调用方从服务端对账。
        @discardableResult
        func finishWrite(
            round: Round,
            latestAccess: Access?,
            succeeded: Bool,
            all: Bool,
            markedId: Int? = nil
        ) -> Bool {
            if let latestAccess {
                let synced = synchronize(latestAccess)
                guard isCurrent(round: round, access: synced) else { return false }
            } else if round.accessEpoch != accessGeneration {
                return false
            }
            activeWrites = max(0, activeWrites - 1)
            writeGeneration &+= 1
            resumeWriteIdleWaitersIfIdle()
            guard succeeded else { return false }
            if all {
                knownReadNoticeIds.formUnion(knownUnreadNoticeIds)
                knownUnreadNoticeIds.removeAll()
                setUnreadCounts(notices: 0, messages: unreadMessagesCount)
                return false
            }
            guard let id = markedId else { return false }
            if knownUnreadNoticeIds.remove(id) != nil {
                knownReadNoticeIds.insert(id)
                setUnreadCounts(notices: max(0, unreadNoticesCount - 1), messages: unreadMessagesCount)
                return false
            }
            if knownReadNoticeIds.contains(id) {
                return false
            }
            knownReadNoticeIds.insert(id)
            return true
        }

        func bumpMessagesEpoch() {
            messagesEpoch &+= 1
        }

        func beginMessagesRead(access: Access) -> (access: Access, accessEpoch: UInt64, epoch: UInt64, readGeneration: UInt64)? {
            let synced = synchronize(access)
            guard synced.isAllowed else { return nil }
            messagesReadGeneration &+= 1
            return (synced, accessGeneration, messagesEpoch, messagesReadGeneration)
        }

        func publishMessagesRead(
            expectedAccess: Access,
            expectedAccessEpoch: UInt64,
            expectedEpoch: UInt64,
            readGeneration: UInt64,
            latestAccess: Access,
            count: Int
        ) -> Int? {
            let synced = synchronize(latestAccess)
            guard synced == expectedAccess,
                  synced.isAllowed,
                  expectedAccessEpoch == accessGeneration,
                  expectedEpoch == messagesEpoch,
                  readGeneration >= publishedMessagesRead else {
                return nil
            }
            publishedMessagesRead = readGeneration
            let clamped = max(0, count)
            setUnreadCounts(notices: unreadNoticesCount, messages: clamped)
            return clamped
        }

        func beginMarkAllMessagesRead(access: Access) -> (access: Access, accessEpoch: UInt64)? {
            let synced = synchronize(access)
            guard synced.isAllowed else { return nil }
            messagesEpoch &+= 1
            return (synced, accessGeneration)
        }

        func finishMarkAllMessagesRead(expectedAccess: Access, expectedAccessEpoch: UInt64, latestAccess: Access?) {
            if let latestAccess {
                let synced = synchronize(latestAccess)
                guard synced == expectedAccess, expectedAccessEpoch == accessGeneration else { return }
            } else if expectedAccessEpoch != accessGeneration {
                return
            }
            messagesEpoch &+= 1
            setUnreadCounts(notices: unreadNoticesCount, messages: 0)
        }

        func waitUntilNoActiveWrites() async throws {
            if activeWrites == 0 {
                try Task.checkCancellation()
                return
            }
            let waiterId = UUID()
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                    if Task.isCancelled {
                        continuation.resume(throwing: CancellationError())
                        return
                    }
                    if activeWrites == 0 {
                        continuation.resume()
                        return
                    }
                    writeIdleWaiters[waiterId] = continuation
                }
            } onCancel: {
                Task { await self.cancelWriteIdleWaiter(waiterId) }
            }
        }

        private func cancelWriteIdleWaiter(_ id: UUID) {
            if let cont = writeIdleWaiters.removeValue(forKey: id) {
                cont.resume(throwing: CancellationError())
            }
        }

        private func resumeWriteIdleWaitersIfIdle() {
            guard activeWrites == 0, !writeIdleWaiters.isEmpty else { return }
            let waiters = Array(writeIdleWaiters.values)
            writeIdleWaiters.removeAll()
            for cont in waiters {
                cont.resume()
            }
        }

        private func isCurrent(round: Round, access: Access) -> Bool {
            access.isAllowed && access == round.access && round.accessEpoch == accessGeneration
        }

        private func setUnreadCounts(notices: Int, messages: Int) {
            let prevTotal = unreadNoticesCount + unreadMessagesCount
            let noticesChanged = unreadNoticesCount != notices
            let messagesChanged = unreadMessagesCount != messages
            unreadNoticesCount = notices
            unreadMessagesCount = messages
            let nextTotal = notices + messages

            if noticesChanged {
                for continuation in noticeContinuations.values {
                    continuation.yield(notices)
                }
            }
            if messagesChanged {
                for continuation in messageContinuations.values {
                    continuation.yield(messages)
                }
            }
            if prevTotal != nextTotal {
                for continuation in totalContinuations.values {
                    continuation.yield(nextTotal)
                }
            }
        }

        private func removeNoticeContinuation(_ id: UUID) {
            noticeContinuations.removeValue(forKey: id)
        }

        private func removeMessageContinuation(_ id: UUID) {
            messageContinuations.removeValue(forKey: id)
        }

        private func removeTotalContinuation(_ id: UUID) {
            totalContinuations.removeValue(forKey: id)
        }
    }

    private let nextAPI: NextAPI
    private let tokenStore: TokenStore
    private let webSessions: WebSessionRepository
    private let featureGate: any CommunityFeatureGate
    private let state = State()
    private let observerTask: Task<Void, Never>

    public init(
        nextAPI: NextAPI,
        tokenStore: TokenStore,
        webSessions: WebSessionRepository,
        featureGate: any CommunityFeatureGate = StaticCommunityFeatureGate(enabled: true)
    ) {
        self.nextAPI = nextAPI
        self.tokenStore = tokenStore
        self.webSessions = webSessions
        self.featureGate = featureGate

        self.observerTask = Task { [state, tokenStore, featureGate] in
            async let sessionWatch: Void = {
                let stream = await tokenStore.sessionsWhenAvailable()
                for await _ in stream {
                    if Task.isCancelled { break }
                    if let access = try? await Self.readAccess(tokenStore: tokenStore, featureGate: featureGate) {
                        await state.synchronize(access)
                    }
                }
            }()
            async let featureWatch: Void = {
                for await _ in featureGate.communityEnabledChanges() {
                    if Task.isCancelled { break }
                    if let access = try? await Self.readAccess(tokenStore: tokenStore, featureGate: featureGate) {
                        await state.synchronize(access)
                    }
                }
            }()
            _ = await (sessionWatch, featureWatch)
        }
    }

    deinit {
        observerTask.cancel()
    }

    /// 停止后台会话/开关监听任务。
    public func stop() {
        observerTask.cancel()
    }

    public func unreadCount() async -> Int {
        await state.currentNotices()
    }

    public func unreadMessagesCount() async -> Int {
        await state.currentMessages()
    }

    public func unreadTotalCount() async -> Int {
        await state.currentTotal()
    }

    public func unreadCountStream() async -> AsyncStream<Int> {
        await state.noticesStream()
    }

    public func unreadMessagesStream() async -> AsyncStream<Int> {
        await state.messagesStream()
    }

    public func unreadTotalStream() async -> AsyncStream<Int> {
        await state.totalStream()
    }

    /// 按需刷新通知与站内短信未读数；各自失败保留本会话已有数，访问失效的回包丢弃。
    public func refreshUnreadCount(expectedSession: AccountSession? = nil) async {
        await refreshNoticeUnreadCountOnly(expectedSession: expectedSession)
        _ = await readUnreadMessages(expectedSession: expectedSession)
    }

    private func refreshNoticeUnreadCountOnly(expectedSession: AccountSession? = nil) async {
        let noticesResult = try? await outcomeOf {
            guard let round = try await self.beginRound(write: false, expectedSession: expectedSession) else { return }
            let page = try await self.tokenStore.withSessionToken(knownSession: round.access.session) { _, token in
                try await self.nextAPI.getNotifications(unread: true, limit: 1, accessToken: token)
            }
            let latest = try await Self.readAccess(tokenStore: self.tokenStore, featureGate: self.featureGate)
            _ = await self.state.publishRead(
                round: round,
                latestAccess: latest,
                total: page.total,
                notices: page.data.map { $0.toBo() }
            )
        }
        if case .failed = noticesResult {
            await resynchronizeAccess()
        }
    }

    /// 外部仓库打开短信会话使网页侧未读数变化后调用：作废在途旧读数并立即重读。
    public func messagesChanged() async {
        await state.bumpMessagesEpoch()
        _ = await readUnreadMessages(expectedSession: nil)
    }

    /// 后台单轮未读检查快照（同时更新角标）；社区关闭、未登录或途中换号返回 `.success(nil)`。
    public func unreadSnapshot() async throws(CancellationError) -> Outcome<UnreadSnapshot?> {
        try await outcomeOf {
            guard let round = try await self.beginRound(write: false) else {
                return nil
            }
            let page = try await self.tokenStore.withSessionToken(knownSession: round.access.session) { _, token in
                try await self.nextAPI.getNotifications(
                    unread: true,
                    limit: Self.unreadNoticeLimit,
                    accessToken: token
                )
            }
            let notices = page.data.map { $0.toBo() }
            let afterNotices = try await Self.readAccess(tokenStore: self.tokenStore, featureGate: self.featureGate)
            guard await self.state.publishRead(round: round, latestAccess: afterNotices, total: page.total, notices: notices) == .published else {
                return nil
            }
            let messages = await self.readUnreadMessages(expectedSession: round.access.session)
            try await self.tokenStore.requireCurrent(round.access.session)
            let afterMessages = try await Self.readAccess(tokenStore: self.tokenStore, featureGate: self.featureGate)
            guard await self.state.publishRead(round: round, latestAccess: afterMessages, total: page.total, notices: notices) == .published else {
                return nil
            }
            return UnreadSnapshot(
                session: round.access.session,
                notices: notices,
                messages: messages,
                total: page.total
            )
        }
    }

    /// 快照消费方提交本机结果前重新校验会话与社区开关；失效则抛出 `SessionChangedError`。
    public func withUnreadSnapshot<T: Sendable>(
        _ snapshot: UnreadSnapshot,
        block: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        try await tokenStore.commitForSession(snapshot.session) {
            let enabled = try await self.featureGate.isCommunityEnabled()
            guard enabled else { throw SessionChangedError() }
            return try await block()
        }
    }

    /// 网页端未读短信全部标为已读并归零；未登录或社区关闭时直接成功。
    public func markAllMessagesRead(
        expectedSession: AccountSession? = nil
    ) async throws(CancellationError) -> Outcome<Void> {
        try await outcomeOf {
            let current = try await Self.readAccess(tokenStore: self.tokenStore, featureGate: self.featureGate)
            if let expectedSession {
                try await self.tokenStore.requireCurrent(expectedSession)
            }
            guard let started = await self.state.beginMarkAllMessagesRead(access: current) else {
                return
            }
            try await self.webSessions.markMessagesRead(knownSession: started.access.session)
            let latest = try? await Self.readAccess(tokenStore: self.tokenStore, featureGate: self.featureGate)
            await self.state.finishMarkAllMessagesRead(
                expectedAccess: started.access,
                expectedAccessEpoch: started.accessEpoch,
                latestAccess: latest
            )
        }
    }

    /// 拉取最近的通知列表（含已读与未读）；访问关闭时返回空数组。
    /// 注：bgm.tv `/p1/notify` 无论是否传 `unread` 参数，其 `total` 字段均恒为当前用户的未读通知总数（`user_new_notify`），
    /// 故可直接经 `publishRead` 同步未读角标；若请求在途期间被清已读写入取代，自动等待在途写完成后重试拉取新页，避免返回过期的未读状态。
    public func getNotifications(limit: Int = NotificationRepository.defaultListLimit) async throws(CancellationError) -> Outcome<[NoticeBo]> {
        try await outcomeOf {
            for _ in 0..<Self.maxSupersededListRetries {
                try await self.state.waitUntilNoActiveWrites()
                guard let round = try await self.beginRound(write: false) else {
                    return []
                }
                let page = try await self.tokenStore.withSessionToken(knownSession: round.access.session) { _, token in
                    try await self.nextAPI.getNotifications(limit: limit, accessToken: token)
                }
                let notices = page.data.map { $0.toBo() }
                let latest = try await Self.readAccess(tokenStore: self.tokenStore, featureGate: self.featureGate)
                switch await self.state.publishRead(round: round, latestAccess: latest, total: page.total, notices: notices) {
                case .published:
                    return notices
                case .superseded:
                    continue
                case .accessInvalid:
                    return []
                }
            }
            return []
        }
    }

    /// 将全部通知标为已读并归零。
    public func markAllAsRead(
        expectedSession: AccountSession? = nil
    ) async throws(CancellationError) -> Outcome<Void> {
        try await clearNotifications(
            all: true,
            markedId: nil,
            request: P1ClearNotifyRequestDTO(id: nil),
            expectedSession: expectedSession
        )
    }

    /// 将单条通知标为已读：已知未读则未读数减一，已知已读不扣减，未知状态向服务端对账。
    public func markRead(
        id: Int,
        expectedSession: AccountSession? = nil
    ) async throws(CancellationError) -> Outcome<Void> {
        try await clearNotifications(
            all: false,
            markedId: id,
            request: P1ClearNotifyRequestDTO(id: [id]),
            expectedSession: expectedSession
        )
    }

    // MARK: - Private

    private func clearNotifications(
        all: Bool,
        markedId: Int?,
        request: P1ClearNotifyRequestDTO,
        expectedSession: AccountSession? = nil
    ) async throws(CancellationError) -> Outcome<Void> {
        try await outcomeOf {
            guard let round = try await self.beginRound(write: true, expectedSession: expectedSession) else {
                return
            }
            var succeeded = false
            do {
                try await self.tokenStore.withSessionToken(knownSession: round.access.session) { _, token in
                    guard let token else { throw Failure.notLoggedIn }
                    try await self.nextAPI.clearNotifications(request, accessToken: token)
                }
                succeeded = true
            } catch {
                let latest = try? await Self.readAccess(tokenStore: self.tokenStore, featureGate: self.featureGate)
                await self.state.finishWrite(round: round, latestAccess: latest, succeeded: false, all: all, markedId: markedId)
                throw error
            }
            let latest = try? await Self.readAccess(tokenStore: self.tokenStore, featureGate: self.featureGate)
            let needsReconcile = await self.state.finishWrite(
                round: round,
                latestAccess: latest,
                succeeded: succeeded,
                all: all,
                markedId: markedId
            )
            if needsReconcile {
                await self.refreshNoticeUnreadCountOnly()
            }
        }
    }

    private func beginRound(write: Bool, expectedSession: AccountSession? = nil) async throws -> Round? {
        let access = try await Self.readAccess(tokenStore: tokenStore, featureGate: featureGate)
        if let expectedSession {
            try await tokenStore.requireCurrent(expectedSession)
        }
        return await state.beginRound(access: access, write: write)
    }

    private func readUnreadMessages(expectedSession: AccountSession?) async -> Int? {
        let result = try? await outcomeOf { () async throws -> Int? in
            let current = try await Self.readAccess(tokenStore: self.tokenStore, featureGate: self.featureGate)
            if let expectedSession {
                try await self.tokenStore.requireCurrent(expectedSession)
            }
            guard let started = await self.state.beginMessagesRead(access: current) else {
                return nil
            }
            let count = try await self.webSessions.unreadMessages(knownSession: started.access.session)?.count ?? 0
            let latest = try await Self.readAccess(tokenStore: self.tokenStore, featureGate: self.featureGate)
            return await self.state.publishMessagesRead(
                expectedAccess: started.access,
                expectedAccessEpoch: started.accessEpoch,
                expectedEpoch: started.epoch,
                readGeneration: started.readGeneration,
                latestAccess: latest,
                count: count
            )
        }
        if case .failed = result {
            await resynchronizeAccess()
        }
        return result?.valueOrNil ?? nil
    }

    private func resynchronizeAccess() async {
        if let access = try? await Self.readAccess(tokenStore: tokenStore, featureGate: featureGate) {
            await state.synchronize(access)
        }
    }

    private static func readAccess(
        tokenStore: TokenStore,
        featureGate: any CommunityFeatureGate
    ) async throws -> Access {
        let session = try await tokenStore.session()
        let community = try await featureGate.isCommunityEnabled()
        return Access(session: session, community: community)
    }
}
