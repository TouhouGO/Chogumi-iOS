import ChogumiModel
import ChogumiNetwork
import Foundation

/// 本机登录凭据的只读诊断快照（仅用于连接诊断核对与在途令牌轮换比对，不向界面或报告暴露凭据原文）。
public enum LocalAuthDiagnosticSnapshot: Sendable, Equatable, CustomStringConvertible, CustomDebugStringConvertible {
    case guest
    case storageError
    case loggedIn(session: AccountSession, accessToken: String, webSession: WebSessionStatus)

    public var description: String {
        switch self {
        case .guest:
            "LocalAuthDiagnosticSnapshot.guest"
        case .storageError:
            "LocalAuthDiagnosticSnapshot.storageError"
        case .loggedIn(_, _, let webSession):
            "LocalAuthDiagnosticSnapshot.loggedIn(redacted, webSession: \(webSession.rawValue))"
        }
    }

    public var debugDescription: String {
        description
    }
}

/// 当前账号的 bgm.tv 网页会话仓库：把开放接口 5xx 或缺失能力的网页补偿绑定到同一操作会话。
public final class WebSessionRepository: Sendable {
    private static let maxDiagnosticReadAttempts = 2

    private let tokenStore: TokenStore
    private let cipher: any CookieCipher
    private let api: WebSessionAPI

    public init(tokenStore: TokenStore, cipher: any CookieCipher, api: WebSessionAPI) {
        self.tokenStore = tokenStore
        self.cipher = cipher
        self.api = api
    }

    public func save(for expected: AccountSession, session: WebSession) async throws {
        guard let sealed = sealedCookie(for: session) else { return }
        try await tokenStore.saveWebSession(expected, sealedCookie: sealed)
    }

    func sealedCookie(for session: WebSession) -> String? {
        cipher.seal(session.cookie)
    }

    /// 本地是否存有当前会话的网页 Cookie（不发网络请求；浏览器授权 / 手动 Token 登录为 `false`）。
    public func available(knownSession: AccountSession) async throws -> Bool {
        try await tokenStore.hasWebSession(for: knownSession)
    }

    /// 只读检查 `knownSession` 的本机网页会话就绪状态：不发网络请求，解不开时也不清理存着的密文。
    public func localStatus(knownSession: AccountSession) async throws -> WebSessionStatus {
        guard let sealed = try await tokenStore.webCookie(for: knownSession),
              !sealed.isEmpty else {
            return .absent
        }
        return cipher.open(sealed) != nil ? .ready : .unreadable
    }

    /// 只读读取本机当前登录会话、访问令牌与网页会话就绪状态，供连接诊断使用；绝不触发刷新或清理任何凭据。
    public func readLocalAuthDiagnosticSnapshot() async -> LocalAuthDiagnosticSnapshot {
        for _ in 0..<Self.maxDiagnosticReadAttempts {
            do {
                let session = try await tokenStore.session()
                guard session.isAuthenticated else {
                    return .guest
                }
                guard let token = try await tokenStore.token(for: session)?
                    .trimmingCharacters(in: .whitespacesAndNewlines),
                      !token.isEmpty else {
                    return .guest
                }
                let webStatus = try await localStatus(knownSession: session)
                return .loggedIn(session: session, accessToken: token, webSession: webStatus)
            } catch is SessionChangedError {
                continue
            } catch {
                return .storageError
            }
        }
        return .storageError
    }

    /// 公开查询数字 UID 对应的用户名（不带 Cookie）；查不到返回 `nil`。
    public func usernameOfId(_ id: Int) async throws -> String? {
        try await api.usernameOfId(id)
    }

    /// 先验证网页上登录的仍为当前账号并取到 `formhash`，再构造地址执行操作链接。
    public func perform(
        knownSession: AccountSession? = nil,
        referer: URL? = nil,
        link: @escaping @Sendable (String) async throws -> String
    ) async throws {
        let expected: AccountSession
        if let knownSession {
            expected = knownSession
        } else {
            expected = try await tokenStore.requireSession()
        }
        _ = try await tokenStore.withSessionToken(knownSession: expected) { _, _ in
            let (session, account) = try await self.verified(expected)
            let target = try await link(account.formhash)
            try await self.api.follow(session: session, link: target, referer: referer) {
                try await self.tokenStore.requireCurrent(expected)
            }
        }
    }

    public func performOnPage(
        page: URL,
        missing: Failure,
        knownSession: AccountSession? = nil,
        pick: @escaping @Sendable (String) -> String?
    ) async throws {
        let expected: AccountSession
        if let knownSession {
            expected = knownSession
        } else {
            expected = try await tokenStore.requireSession()
        }
        _ = try await tokenStore.withSessionToken(knownSession: expected) { _, _ in
            let (session, _) = try await self.verified(expected)
            let html = try await self.api.page(session: session, url: page)
            try await self.tokenStore.requireCurrent(expected)
            guard let link = pick(html) else {
                throw missing
            }
            try await self.api.follow(session: session, link: link, referer: page) {
                try await self.tokenStore.requireCurrent(expected)
            }
        }
    }

    /// 网页会话绝交（先校验网页会话，再求值 `userId` 避免无网页会话时多发请求）。
    public func block(
        knownSession: AccountSession,
        userId: @escaping @Sendable () async throws -> Int
    ) async throws {
        _ = try await tokenStore.withSessionToken(knownSession: knownSession) { _, _ in
            let (session, account) = try await self.verified(knownSession)
            let targetId = try await userId()
            try await self.api.block(session: session, formhash: account.formhash, userId: targetId) {
                try await self.tokenStore.requireCurrent(knownSession)
            }
        }
    }

    /// 网页会话取消绝交（先校验网页会话，再求值 `userId`）。
    public func unblock(
        knownSession: AccountSession,
        userId: @escaping @Sendable () async throws -> Int
    ) async throws {
        _ = try await tokenStore.withSessionToken(knownSession: knownSession) { _, _ in
            let (session, _) = try await self.verified(knownSession)
            let targetId = try await userId()
            try await self.api.unblock(session: session, userId: targetId) {
                try await self.tokenStore.requireCurrent(knownSession)
            }
        }
    }

    /// 网页会话修改个人设置页的「显示 NSFW 条目」开关（整张表单原样提交，只改该项）。
    public func setShowNsfw(knownSession: AccountSession, show: Bool) async throws {
        _ = try await tokenStore.withSessionToken(knownSession: knownSession) { _, _ in
            let (session, _) = try await self.verified(knownSession)
            try await self.api.setShowNsfw(session: session, show: show) {
                try await self.tokenStore.requireCurrent(knownSession)
            }
        }
    }

    /// 网页会话修改个人资料（昵称、签名、自我介绍、头像）。
    public func editProfile(knownSession: AccountSession, form: ProfileForm) async throws {
        _ = try await tokenStore.withSessionToken(knownSession: knownSession) { _, _ in
            let (session, _) = try await self.verified(knownSession)
            try await self.api.editProfile(session: session, edit: form) {
                try await self.tokenStore.requireCurrent(knownSession)
            }
        }
    }

    /// 网页会话删除自己的时间线动态。
    public func eraseTimeline(
        knownSession: AccountSession,
        id: Int64,
        pageURL: @escaping @Sendable (Int) -> URL
    ) async throws {
        _ = try await tokenStore.withSessionToken(knownSession: knownSession) { _, _ in
            let (session, _) = try await self.verified(knownSession)
            try await self.api.eraseTimeline(session: session, id: id, pageURL: pageURL) {
                try await self.tokenStore.requireCurrent(knownSession)
            }
        }
    }

    /// 网页回帖补偿（开放接口 5xx 后由 `replyWithWebFallback` 调用）。
    public func reply(
        knownSession: AccountSession,
        pageURL: URL,
        content: String,
        parent: WebReplyParent?
    ) async throws {
        _ = try await tokenStore.withSessionToken(knownSession: knownSession) { _, _ in
            let (session, _) = try await self.verified(knownSession)
            try await self.api.reply(
                session: session,
                pageURL: pageURL,
                content: content,
                parent: parent
            ) {
                try await self.tokenStore.requireCurrent(knownSession)
            }
        }
    }

    func dollars(knownSession: AccountSession, since: Int64) async throws -> [DollarsRow] {
        try await tokenStore.withSessionToken(knownSession: knownSession) { _, _ in
            let session = if since == 0 {
                try await self.verified(knownSession).0
            } else {
                try await self.stored(knownSession)
            }
            let rows = try await self.api.dollars(session: session, since: since)
            try await self.tokenStore.requireCurrent(knownSession)
            return rows
        }
    }

    func postDollars(
        knownSession: AccountSession, text: String, beforeSend: @Sendable () async throws -> Void
    ) async throws {
        try await tokenStore.withSessionToken(knownSession: knownSession) { _, _ in
            let (session, _) = try await self.verified(knownSession)
            try await self.api.postDollars(session: session, text: text) {
                try await self.tokenStore.requireCurrent(knownSession)
                try Task.checkCancellation()
                try await beforeSend()
                try await self.tokenStore.requireCurrent(knownSession)
            }
        }
    }

    /// 网页发送站内短信（新信/回复/新主题），返回网页跳转后的会话 ID。
    public func sendMessage(
        knownSession: AccountSession,
        message: PmOutgoing,
        referer: URL
    ) async throws -> Int {
        try await tokenStore.withSessionToken(knownSession: knownSession) { _, _ in
            let (session, account) = try await self.verified(knownSession)
            return try await self.api.sendMessage(
                session: session,
                formhash: account.formhash,
                message: message,
                referer: referer
            ) {
                try await self.tokenStore.requireCurrent(knownSession)
            }
        }
    }

    /// 读取网页顶栏未读短信数（`/json/notify`）；无本地网页会话或 Cookie 无法解密时返回 `nil` 且不发请求。
    public func unreadMessages(knownSession: AccountSession) async throws -> WebUnreadMessages? {
        try await tokenStore.withSessionToken(knownSession: knownSession) { _, _ in
            guard let sealed = try await self.tokenStore.webCookie(for: knownSession),
                  let cookie = self.cipher.open(sealed) else {
                return nil
            }
            let unread = try await self.api.unreadMessages(session: WebSession(cookie: cookie))
            try await self.tokenStore.requireCurrent(knownSession)
            return unread
        }
    }

    /// 将网页未读短信全部标为已读（使用 `/json/notify` 给出的 `pm_ignore_url`）。
    public func markMessagesRead(knownSession: AccountSession) async throws {
        _ = try await tokenStore.withSessionToken(knownSession: knownSession) { _, _ in
            let (session, _) = try await self.verified(knownSession)
            let unread = try await self.api.unreadMessages(session: session)
            try await self.tokenStore.requireCurrent(knownSession)
            guard !unread.markAllReadLink.isEmpty else { return }
            try await self.api.markMessagesRead(session: session, link: unread.markAllReadLink) {
                try await self.tokenStore.requireCurrent(knownSession)
            }
        }
    }

    public func page(knownSession: AccountSession, url: URL) async throws -> String? {
        try await tokenStore.withSessionToken(knownSession: knownSession) { _, _ in
            let html = try await self.api.pageOrNull(session: try await self.stored(knownSession), url: url)
            try await self.tokenStore.requireCurrent(knownSession)
            if let html, WebHTMLParser.webUserId(in: html) == knownSession.userId {
                return html
            }
            _ = try await self.verified(knownSession)
            if html != nil {
                throw Failure.badResponse
            }
            return nil
        }
    }

    private func verified(_ expected: AccountSession) async throws -> (WebSession, WebAccount) {
        let session = try await stored(expected)
        let account: WebAccount
        do {
            account = try await api.account(session: session)
        } catch let failure as Failure {
            if failure == .rejected(.webLoginRequired) {
                try await discard(expected)
            }
            throw failure
        } catch {
            if let mapped = try? FailureMapper.toFailure(error),
               mapped == .rejected(.webLoginRequired) {
                try await discard(expected)
            }
            throw error
        }

        try await tokenStore.requireCurrent(expected)
        guard account.userId == expected.userId else {
            try await discard(expected)
        }
        return (session, account)
    }

    private func stored(_ expected: AccountSession) async throws -> WebSession {
        guard let sealed = try await tokenStore.webCookie(for: expected),
              let cookie = cipher.open(sealed) else {
            try await discard(expected)
        }
        return WebSession(cookie: cookie)
    }

    private func discard(_ expected: AccountSession) async throws -> Never {
        try await tokenStore.clearWebSession(expected)
        throw Failure.rejected(.webLoginRequired)
    }
}
