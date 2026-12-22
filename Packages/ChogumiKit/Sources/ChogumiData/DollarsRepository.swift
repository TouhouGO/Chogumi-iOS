import ChogumiModel
import ChogumiNetwork

/// 一个页面绑定打开时的登录世代。公开发言独立于短信的会话、主题、草稿和未读同步。
public struct DollarsRepository: Sendable {
    private let tokenStore: TokenStore
    private let webSessions: WebSessionRepository

    public init(tokenStore: TokenStore, webSessions: WebSessionRepository) {
        self.tokenStore = tokenStore
        self.webSessions = webSessions
    }

    public func read(previous: DollarsHistory, expectedSession: AccountSession) async throws(CancellationError) -> Outcome<DollarsHistory> {
        try await tokenStore.authenticatedOutcome(expectedSession: expectedSession) { session, _ in
            try await outcomeOf {
                let rows = try await webSessions.dollars(knownSession: session, since: previous.since)
                return previous.merging(rows.map { row in
                    DollarsMessage(
                        id: row.id, uid: row.uid, nickname: row.nickname, avatar: BgmWeb.dollarsAvatar(row.avatar),
                        timestamp: row.timestamp, body: row.body,
                        mine: session.userId == row.uid
                    )
                })
            }
        }
    }

    public func post(_ text: String, expectedSession: AccountSession) async throws(CancellationError) -> Outcome<Void> {
        try await tokenStore.authenticatedOutcome(expectedSession: expectedSession) { session, _ in
            try await outcomeOf {
                try await webSessions.postDollars(knownSession: session, text: text)
            }
        }
    }
}
