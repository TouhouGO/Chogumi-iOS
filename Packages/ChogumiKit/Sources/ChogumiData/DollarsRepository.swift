import ChogumiModel
import ChogumiNetwork
import Foundation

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
                               parent: row.replyTo, reactions: row.reactions, removed: row.removed)
            }
            var next = history.merging(messages, older: older)
            next.connected = component
            if component && (older || history.cursor == nil) { next.oldestReached = rows.count < 100 }
            return next
        }
    }

    public func post(_ text: String, session: AccountSession) async throws(CancellationError) -> Outcome<Void> {
        try await withViewer(session) { _ in try await web.postDollars(knownSession: session, text: text) }
    }

    public func authorize(_ token: String, session: AccountSession) async throws(CancellationError) -> Outcome<String> {
        try await tokens.authenticatedOutcome(expectedSession: session) { viewer, accessToken in
            guard let uid = viewer.userId, token != accessToken, !token.isEmpty,
                  !token.contains(where: { $0.isWhitespace || $0.isNewline }) else { return .failed(.badResponse) }
            return try await outcomeOf { try await api.authorize(token: token, viewer: uid) }
        }
    }

    public func react(id: Int64, emoji: String, token: String, nickname: String, expectedSession session: AccountSession) async throws(CancellationError) -> Outcome<Void> {
        try await withViewer(session) { uid in
            try await api.react(id: id, emoji: emoji, token: token, viewer: uid, nickname: nickname)
        }
    }

    public func voice(_ url: URL, session: AccountSession) async throws(CancellationError) -> Outcome<Data> {
        try await withViewer(session) { _ in try await api.voice(url) }
    }

    public func upload(_ bytes: Data, audio: Bool, token: String?, session: AccountSession) async throws(CancellationError) -> Outcome<String> {
        try await withViewer(session) { _ in try await api.upload(bytes, audio: audio, token: token) }
    }
}
