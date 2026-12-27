import ChogumiModel
import ChogumiNetwork
import Foundation

/// 只有完成组件身份检查后才能构造。由页面持有，不能随草稿编码或跨会话复用。
public struct DollarsIdentity: Sendable {
    fileprivate let session: AccountSession
    fileprivate let token: String
    fileprivate let nickname: String
}

public struct DollarsRepository: Sendable {
    private let tokens: TokenStore
    private let web: WebSessionRepository
    private let api: ReDollarsAPI

    public init(tokenStore: TokenStore, webSessions: WebSessionRepository, api: ReDollarsAPI) {
        tokens = tokenStore
        web = webSessions
        self.api = api
    }

    private func withViewer<T: Sendable>(_ session: AccountSession, action: @Sendable @escaping (Int) async throws -> T) async throws(CancellationError) -> Outcome<T> {
        try await tokens.authenticatedOutcome(expectedSession: session) { viewer, _ in
            guard let uid = viewer.userId else { return .failed(.notLoggedIn) }
            return try await outcomeOf { try await action(uid) }
        }
    }

    public func timeline(_ history: DollarsHistory, session: AccountSession, component: Bool,
                         older: Bool = false, refresh: Bool = false) async throws(CancellationError) -> Outcome<DollarsHistory> {
        try await withViewer(session) { viewer in
            let rows: [DollarsRow]
            if component {
                let before = older ? history.messages.compactMap(\.roomID).min() : nil
                let after = refresh || !history.connected || older ? nil : history.cursor
                rows = try await api.messages(after: after, before: before)
            } else {
                rows = try await web.dollars(knownSession: session, since: history.since)
            }
            let messages = rows.map { row in
                DollarsMessage(id: row.id, uid: row.uid, nickname: row.nickname, avatar: BgmWeb.dollarsAvatar(row.avatar),
                               timestamp: row.timestamp, body: row.body, mine: row.uid == viewer, roomID: row.roomID,
                               parent: row.replyTo, reactions: row.reactions, removed: row.removed, edited: row.edited)
            }
            // 先判断当前页是否到头。合并若挤掉了旧消息，以新的窗口边界为准。
            var base = history
            base.connected = component
            if component && (older || history.cursor == nil) { base.oldestReached = rows.count < 100 }
            return base.merging(messages, older: older)
        }
    }

    public func post(
        _ text: String, session: AccountSession, beforeSend: @escaping @Sendable () async throws -> Void
    ) async throws(CancellationError) -> Outcome<Void> {
        try await withViewer(session) { _ in
            try await web.postDollars(knownSession: session, text: text, beforeSend: beforeSend)
        }
    }

    public func observePresence<Users: AsyncSequence & Sendable>(
        _ presence: DollarsPresence, session: AccountSession, share: Bool, users: Users,
        publish: @escaping @Sendable (Set<Int>) async -> Void
    ) async throws where Users.Element == Set<Int> {
        guard session.isAuthenticated, let viewer = session.userId else { throw Failure.notLoggedIn }
        try await tokens.requireCurrent(session)
        try await withThrowingTaskGroup(of: Void.self) { group in
            defer { group.cancelAll() }
            group.addTask {
                for await current in try await tokens.sessions() where current != session { throw Failure.sessionChanged }
            }
            group.addTask {
                try await presence.observe(viewer: viewer, share: share, users: users, publish: publish)
            }
            _ = try await group.next()
        }
    }

    public func authorize(_ token: String, oauth: Bool, session: AccountSession) async throws(CancellationError) -> Outcome<DollarsIdentity> {
        try await tokens.authenticatedOutcome(expectedSession: session) { viewer, accessToken in
            guard let uid = viewer.userId, uid > 0, token != accessToken, !token.isEmpty,
                  !token.contains(where: \.isWhitespace) else { return .failed(.badResponse) }
            return try await outcomeOf {
                let credential = oauth ? try await api.exchange(token, viewer: uid) : token
                guard credential != accessToken else { throw Failure.badResponse }
                try Task.checkCancellation()
                try await tokens.requireCurrent(session)
                let name = try await api.authorize(token: credential, viewer: uid)
                return DollarsIdentity(session: session, token: credential, nickname: name)
            }
        }
    }

    public func revise(_ row: DollarsMessage, replacement: String?, identity: DollarsIdentity,
                       expectedSession session: AccountSession) async throws(CancellationError) -> Outcome<DollarsMessage> {
        try await withViewer(session) { uid in
            guard identity.session == session else { throw Failure.sessionChanged }
            guard let id = row.roomID,
                  let updated = row.revision(replacement, viewer: uid) else { throw Failure.badResponse }
            try await api.revise(id: id, content: updated.removed ? nil : updated.body, token: identity.token)
            return updated
        }
    }

    public func react(id: Int64, emoji: String, identity: DollarsIdentity, expectedSession session: AccountSession) async throws(CancellationError) -> Outcome<Void> {
        try await withViewer(session) { uid in
            guard identity.session == session else { throw Failure.sessionChanged }
            try await api.react(id: id, emoji: emoji, token: identity.token, viewer: uid, nickname: identity.nickname)
        }
    }

    public func voice(_ url: URL, session: AccountSession) async throws(CancellationError) -> Outcome<Data> {
        try await withViewer(session) { _ in try await api.voice(url) }
    }

    public func upload(_ bytes: Data, audio: Bool, identity: DollarsIdentity?, session: AccountSession) async throws(CancellationError) -> Outcome<String> {
        try await withViewer(session) { _ in
            if let identity, identity.session != session { throw Failure.sessionChanged }
            return try await api.upload(bytes, audio: audio, token: identity?.token)
        }
    }
}
