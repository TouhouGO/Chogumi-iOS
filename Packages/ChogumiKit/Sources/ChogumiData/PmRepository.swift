import ChogumiModel
import ChogumiNetwork
import Foundation
import Synchronization

/// 站内短信仓库（开放接口无短信能力，全部走旧站网页会话）：
///
/// - 打开会话网页即视作已读，统一经 `publishRead` 发出 `conversationsRead` 并通知 `NotificationRepository.messagesChanged()`；
/// - 发信成功由 302 跳转至 `/pm/conversation/{id}.chii` 确认并提取会话 ID；
/// - 删信执行网页链接后重读会话确认该封已不在列，仍在列返回 `.rejected(.pmDeleteUnavailable)`；
/// - 进程内维护 200 槽 `(accountId, peerId) -> conversationId`、`(accountId, peerUsername) -> conversationId` 与 `peerId -> username` LRU 缓存。
public final class PmRepository: Sendable {
    public static let peerMemoSize = 200

    private struct PeerIdKey: Hashable, Sendable {
        let accountId: Int
        let peerId: Int
    }

    private struct PeerUsernameKey: Hashable, Sendable {
        let accountId: Int
        let username: String
    }

    private struct PeerMemo: Sendable {
        var byId = LRUCache<PeerIdKey, Int>(maxCount: PmRepository.peerMemoSize)
        var byUsername = LRUCache<PeerUsernameKey, Int>(maxCount: PmRepository.peerMemoSize)
    }

    private actor ReadHub {
        private var continuations: [UUID: AsyncStream<Int>.Continuation] = [:]

        func emit(_ conversationId: Int) {
            for continuation in continuations.values {
                continuation.yield(conversationId)
            }
        }

        func stream() -> AsyncStream<Int> {
            let id = UUID()
            let (stream, continuation) = AsyncStream<Int>.makeStream()
            continuations[id] = continuation
            continuation.onTermination = { [weak self] _ in
                Task { await self?.remove(id) }
            }
            return stream
        }

        private func remove(_ id: UUID) {
            continuations.removeValue(forKey: id)
        }
    }

    private let tokenStore: TokenStore
    private let webSessions: WebSessionRepository
    private let notifications: NotificationRepository
    private let accountMe: AccountMe

    private let peerMemo = Mutex(PeerMemo())
    private let usernames = Mutex(LRUCache<Int, String>(maxCount: PmRepository.peerMemoSize))
    private let readHub = ReadHub()

    public init(
        tokenStore: TokenStore,
        webSessions: WebSessionRepository,
        notifications: NotificationRepository,
        accountMe: AccountMe
    ) {
        self.tokenStore = tokenStore
        self.webSessions = webSessions
        self.notifications = notifications
        self.accountMe = accountMe
    }

    /// 每次成功读出某个会话（网页侧计为已读）时发射该会话 ID。
    public func conversationsRead() async -> AsyncStream<Int> {
        await readHub.stream()
    }

    /// 短信会话列表一页（`position` 从 0 起，对应网页 `page = position + 1`）；空页即到底。
    public func conversations(position: Int, expectedSession: AccountSession? = nil) async throws(CancellationError) -> Outcome<PagedResult<PmConversationSummary>> {
        try await tokenStore.authenticatedOutcome(expectedSession: expectedSession) { session, _ in
            try await outcomeOf {
                guard let html = try await self.webSessions.page(
                    knownSession: session,
                    url: BgmWeb.pmInboxURL(page: position + 1)
                ) else {
                    throw Failure.badResponse
                }
                let rows = try PmPageParsers.conversationRows(in: html)
                for row in rows {
                    if let peerId = row.peerId {
                        self.remember(session: session, peerId: peerId, peerUsername: nil, conversationId: row.id)
                    }
                }
                return PagedResult(
                    items: rows.map { $0.toSummary() },
                    total: 0,
                    nextOffset: rows.isEmpty ? nil : position + 1
                )
            }
        }
    }

    /// 读取完整会话（已删光不存在返回 `.success(nil)`）；读到即算已读并通知未读短信刷新。
    public func conversation(id: Int, expectedSession: AccountSession? = nil) async throws(CancellationError) -> Outcome<PmConversation?> {
        try await tokenStore.authenticatedOutcome(expectedSession: expectedSession) { session, _ in
            try await outcomeOf {
                try await self.read(session: session, id: id)
            }
        }
    }

    /// 发送短信（新信/回复/新主题），返回网页跳转后的会话 ID。
    /// 传入 `expectedSession` 时，会在发送前二次校验当前会话未切换，避免慢写跨号误发。
    public func send(
        draft: PmDraft,
        conversationId: Int? = nil,
        expectedSession: AccountSession? = nil
    ) async throws(CancellationError) -> Outcome<Int> {
        try await tokenStore.authenticatedOutcome(expectedSession: expectedSession) { session, _ in
            try await outcomeOf {
                let receiver = draft.receiver.trimmingCharacters(in: .whitespacesAndNewlines)
                let peerId = draft.receiverId.flatMap { $0 > 0 ? $0 : nil }
                    ?? Int(receiver).flatMap { $0 > 0 ? $0 : nil }
                let outgoing = PmOutgoing(
                    receiver: receiver,
                    title: draft.title,
                    body: draft.body,
                    related: draft.replyTo,
                    newTopic: draft.newTopic
                )
                let referer = conversationId.map { BgmWeb.pmConversationURL(id: $0) }
                    ?? peerId.map { BgmWeb.pmComposeURL(userId: $0) }
                    ?? BgmWeb.pmComposeURL
                let resolvedId = try await self.webSessions.sendMessage(
                    knownSession: session,
                    message: outgoing,
                    referer: referer
                )
                self.remember(
                    session: session,
                    peerId: peerId,
                    peerUsername: receiver.isEmpty ? nil : receiver,
                    conversationId: resolvedId
                )
                return resolvedId
            }
        }
    }

    /// 删除自己视角下的单封短信并重读会话确认（非撤回）；删除最后一封后会话消失返回 `nil`。
    public func erase(
        conversationId: Int,
        messageId: Int,
        expectedSession: AccountSession? = nil
    ) async throws(CancellationError) -> Outcome<PmConversation?> {
        try await tokenStore.authenticatedOutcome(expectedSession: expectedSession) { session, _ in
            try await self.eraseInSession(session, conversationId: conversationId, messageId: messageId)
        }
    }

    /// 查找当前账号与 `peer` 已有的会话（先查内存 UID/用户名缓存，再扫收件箱首屏，默认头像用户仅按显示名试读已读候选并校验 `peer.id` 或 `peer.username`）。
    public func findConversation(peer: UserBo, expectedSession: AccountSession? = nil) async throws(CancellationError) -> Outcome<PmConversation?> {
        try await tokenStore.authenticatedOutcome(expectedSession: expectedSession) { session, _ in
            try await outcomeOf {
                let knownId = self.cachedConversationWith(userId: session.userId, peer: peer)
                if let direct = try await self.readWith(session: session, peer: peer, id: knownId) {
                    return direct
                }
                guard let html = try await self.webSessions.page(
                    knownSession: session,
                    url: BgmWeb.pmInboxURL(page: 1)
                ) else {
                    throw Failure.badResponse
                }
                let rows = try PmPageParsers.conversationRows(in: html)
                for row in rows {
                    if let peerId = row.peerId {
                        self.remember(session: session, peerId: peerId, peerUsername: nil, conversationId: row.id)
                    }
                }
                let targetName = peer.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
                // 旧站打开会话可能直接改变未读状态，不能靠试读未读消息来确认身份。
                let byName = rows
                    .filter { $0.unread == 0 && $0.peerId == nil && $0.peerName.trimmingCharacters(in: .whitespacesAndNewlines) == targetName }
                    .map(\.id)
                var candidates: [Int] = []
                if let cached = self.cachedConversationWith(userId: session.userId, peer: peer) {
                    candidates.append(cached)
                }
                for cid in byName where !candidates.contains(cid) {
                    candidates.append(cid)
                }
                for cid in candidates {
                    if let matched = try await self.readWith(session: session, peer: peer, id: cid) {
                        return matched
                    }
                }
                return nil
            }
        }
    }

    /// 本机内存记住的当前账号与正数 `peerId` 的会话 ID（未记录或 `peerId <= 0` 返回 `nil`）。
    public func conversationWith(peerId: Int) async -> Int? {
        guard peerId > 0, let userId = (try? await tokenStore.session())?.userId else { return nil }
        return peerMemo.withLock { $0.byId.value(forKey: PeerIdKey(accountId: userId, peerId: peerId)) }
    }

    // MARK: - Private

    private func cachedConversationWith(userId: Int?, peer: UserBo) -> Int? {
        guard let userId else { return nil }
        let positiveId = peer.id > 0 ? peer.id : nil
        let normalizedUsername = Self.normalizePeerUsername(peer.username)
        return peerMemo.withLock { memo in
            if let positiveId, let found = memo.byId.value(forKey: PeerIdKey(accountId: userId, peerId: positiveId)) {
                return found
            }
            if let normalizedUsername, let found = memo.byUsername.value(forKey: PeerUsernameKey(accountId: userId, username: normalizedUsername)) {
                return found
            }
            return nil
        }
    }

    private func eraseInSession(
        _ session: AccountSession,
        conversationId: Int,
        messageId: Int
    ) async throws(CancellationError) -> Outcome<PmConversation?> {
        try await outcomeOf {
            try await self.webSessions.perform(
                knownSession: session,
                referer: BgmWeb.pmConversationURL(id: conversationId)
            ) { formhash in
                BgmWeb.pmErasePath(messageId: messageId, formhash: formhash)
            }
            let after = try await self.read(session: session, id: conversationId)
            if let after, after.messages.contains(where: { $0.id == messageId }) {
                throw Failure.rejected(.pmDeleteUnavailable)
            }
            if after == nil {
                self.forget(session: session, conversationId: conversationId)
            }
            return after
        }
    }

    private func readWith(
        session: AccountSession,
        peer: UserBo,
        id: Int?
    ) async throws -> PmConversation? {
        guard let id else { return nil }
        guard let conversation = try await fetchConversation(session: session, id: id) else {
            forget(session: session, conversationId: id)
            return nil
        }
        guard Self.isConversation(conversation, with: peer) else {
            return nil
        }
        remember(session: session, peerId: peer.id, peerUsername: peer.username, conversationId: conversation.id)
        await publishRead(id)
        return conversation
    }

    private func read(session: AccountSession, id: Int) async throws -> PmConversation? {
        guard let conversation = try await fetchConversation(session: session, id: id) else { return nil }
        await publishRead(id)
        return conversation
    }

    private func fetchConversation(session: AccountSession, id: Int) async throws -> PmConversation? {
        guard let html = try await webSessions.page(
            knownSession: session,
            url: BgmWeb.pmConversationURL(id: id)
        ), let page = try PmPageParsers.conversation(in: html) else {
            return nil
        }
        let username = try await usernameOf(page: page)
        let timeZone = try await accountMe.webTimeZone(session: session)
        let conversation = page.toConversation(id: id, peerUsername: username, timeZone: timeZone)
        remember(session: session, peerId: page.peerId, peerUsername: username, conversationId: id)
        return conversation
    }

    private func publishRead(_ id: Int) async {
        await readHub.emit(id)
        Task { [notifications] in
            await notifications.messagesChanged()
        }
    }

    private func usernameOf(page: PmConversationPage) async throws(CancellationError) -> String {
        if !page.peerKey.isEmpty && Int(page.peerKey) == nil {
            return page.peerKey
        }
        guard let peerId = page.peerId, peerId > 0 else {
            return ""
        }
        if let cached = usernames.withLock({ $0.value(forKey: peerId) }) {
            return cached
        }
        if let resolved = try await outcomeOf({ try await self.webSessions.usernameOfId(peerId) }).valueOrNil ?? nil {
            usernames.withLock { $0.setValue(resolved, forKey: peerId) }
            return resolved
        }
        return String(peerId)
    }

    private func remember(session: AccountSession, peerId: Int?, peerUsername: String?, conversationId: Int) {
        guard let userId = session.userId else { return }
        let validId = peerId.flatMap { $0 > 0 ? $0 : nil }
        let normalizedUsername = Self.normalizePeerUsername(peerUsername)
        guard validId != nil || normalizedUsername != nil else { return }
        peerMemo.withLock { memo in
            if let validId {
                memo.byId.setValue(conversationId, forKey: PeerIdKey(accountId: userId, peerId: validId))
            }
            if let normalizedUsername {
                memo.byUsername.setValue(conversationId, forKey: PeerUsernameKey(accountId: userId, username: normalizedUsername))
            }
        }
    }

    private func forget(session: AccountSession, conversationId: Int) {
        guard let userId = session.userId else { return }
        peerMemo.withLock { memo in
            memo.byId.removeAll { key, value in
                key.accountId == userId && value == conversationId
            }
            memo.byUsername.removeAll { key, value in
                key.accountId == userId && value == conversationId
            }
        }
    }

    private static func isConversation(_ conversation: PmConversation, with peer: UserBo) -> Bool {
        if conversation.peer.id > 0 && peer.id > 0 {
            return conversation.peer.id == peer.id
        }
        guard let target = normalizePeerUsername(peer.username),
              let existing = normalizePeerUsername(conversation.peer.username) else {
            return false
        }
        return existing == target
    }

    private static func normalizePeerUsername(_ username: String?) -> String? {
        guard let trimmed = username?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed.lowercased()
    }
}
