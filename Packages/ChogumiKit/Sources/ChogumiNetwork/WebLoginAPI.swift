import ChogumiModel
import Foundation
import Synchronization

private enum WebLoginCookieNames {
    static let login = "chii_auth"
    static let csrf = "csrf-secret"
    static let deletedValues: Set<String> = ["delete", "deleted"]
}

/// 按 RFC 6265 域、路径、安全标志与过期时刻筛选的临时 Cookie 罐，
/// 用于仅向 `next.bgm.tv` 授权页发送域允许的登录 Cookie 与当次授权的临时 `csrf-secret`，不回写旧站持久会话。
final class ScopedLoginCookies: Sendable {
    private struct Entry: Sendable {
        let name: String
        let value: String
        let domain: String
        let path: String
        let isSecure: Bool
        let expiresDate: Date?

        func matches(_ url: URL, now: Date) -> Bool {
            if let expiresDate, expiresDate <= now {
                return false
            }
            guard let host = url.host?.lowercased(), !host.isEmpty else {
                return false
            }
            if isSecure && url.scheme?.lowercased() != "https" {
                return false
            }
            let loweredDomain = domain.lowercased()
            let domainMatches: Bool
            if loweredDomain.hasPrefix(".") {
                let bare = String(loweredDomain.dropFirst())
                domainMatches = host == bare || host.hasSuffix(loweredDomain)
            } else {
                domainMatches = host == loweredDomain
            }
            guard domainMatches else { return false }

            let requestPath = url.path.isEmpty ? "/" : url.path
            if requestPath == path {
                return true
            }
            if requestPath.hasPrefix(path) {
                if path.hasSuffix("/") {
                    return true
                }
                let boundary = requestPath.index(requestPath.startIndex, offsetBy: path.count)
                return requestPath[boundary] == "/"
            }
            return false
        }
    }

    private let entries: Mutex<[Entry]>

    init() {
        self.entries = Mutex([])
    }

    private init(entries: [Entry]) {
        self.entries = Mutex(entries)
    }

    func copy() -> ScopedLoginCookies {
        let snapshot = entries.withLock { $0 }
        return ScopedLoginCookies(entries: snapshot)
    }

    func absorb(_ response: HTTPURLResponse, url: URL, name: String, now: Date = Date()) {
        let parsed = Self.parseCookies(from: response, url: url)
        entries.withLock { stored in
            for cookie in parsed where cookie.name == name {
                stored.removeAll {
                    $0.name == cookie.name &&
                        $0.domain.caseInsensitiveCompare(cookie.domain) == .orderedSame &&
                        $0.path == cookie.path
                }
                let lowered = cookie.value.lowercased()
                let isExpired = cookie.expiresDate.map { $0 <= now } ?? false
                if !cookie.value.isEmpty,
                   !WebLoginCookieNames.deletedValues.contains(lowered),
                   !isExpired {
                    stored.append(
                        Entry(
                            name: cookie.name,
                            value: cookie.value,
                            domain: cookie.domain,
                            path: cookie.path,
                            isSecure: cookie.isSecure,
                            expiresDate: cookie.expiresDate
                        )
                    )
                }
            }
        }
    }

    func header(for target: URL, now: Date = Date()) -> String {
        entries.withLock { stored in
            stored
                .filter { $0.matches(target, now: now) }
                .map { "\($0.name)=\($0.value)" }
                .joined(separator: "; ")
        }
    }

    static func parseCookies(from response: HTTPURLResponse, url: URL) -> [HTTPCookie] {
        var headerFields: [String: String] = [:]
        for (key, value) in response.allHeaderFields {
            guard let k = key as? String, let v = value as? String else { continue }
            if k.caseInsensitiveCompare("Set-Cookie") == .orderedSame {
                if let existing = headerFields["Set-Cookie"] {
                    headerFields["Set-Cookie"] = "\(existing), \(v)"
                } else {
                    headerFields["Set-Cookie"] = v
                }
            } else {
                headerFields[k] = v
            }
        }
        return HTTPCookie.cookies(withResponseHeaderFields: headerFields, for: url)
    }
}

/// 一次账号密码登录途中的网页会话状态（维护旧站 Cookie 罐、域匹配登录 Cookie 与表单 `formhash`）。
public final class WebLoginAttempt: Sendable {
    public let formhash: String

    private struct CookieState: Sendable {
        var order: [String] = []
        var values: [String: String] = [:]
    }

    private let cookies = Mutex<CookieState>(CookieState())
    private let sharedLogin = ScopedLoginCookies()

    public init(formhash: String) {
        self.formhash = formhash
    }

    public var cookieHeader: String {
        cookies.withLock { state in
            state.order.compactMap { name in
                state.values[name].map { "\(name)=\($0)" }
            }.joined(separator: "; ")
        }
    }

    public var session: WebSession {
        WebSession(cookie: cookieHeader)
    }

    func authorizationCookies() -> ScopedLoginCookies {
        sharedLogin.copy()
    }

    /// 吸收旧站响应 `Set-Cookie`：新值覆盖同名旧值，空值或 `"delete"` / `"deleted"` 视为删除。
    public func absorb(_ response: HTTPURLResponse, url: URL) {
        sharedLogin.absorb(response, url: url, name: WebLoginCookieNames.login)
        let parsed = ScopedLoginCookies.parseCookies(from: response, url: url)
        cookies.withLock { state in
            for cookie in parsed {
                let lowered = cookie.value.lowercased()
                if cookie.value.isEmpty || WebLoginCookieNames.deletedValues.contains(lowered) {
                    state.values.removeValue(forKey: cookie.name)
                    state.order.removeAll { $0 == cookie.name }
                } else {
                    if state.values[cookie.name] == nil {
                        state.order.append(cookie.name)
                    }
                    state.values[cookie.name] = cookie.value
                }
            }
        }
    }
}

/// bgm.tv 网页账号密码登录与应用内 OAuth 授权客户端。
///
/// 全程使用不跟随跳转模式与固定 `NetworkConstants.webUserAgent`：
/// 密码与验证码只提交旧站 `bgm.tv`，`next.bgm.tv` 授权页仅携带域与路径匹配的登录 Cookie，
/// 授权表单的临时 Cookie 不回写旧站持久会话。
public final class WebLoginAPI: Sendable {
    private static let loginPath = "/login"
    private static let captchaPath = "/signup/captcha"
    private static let signInPath = "/FollowTheRabbit"
    private static let signInButton = "登录"

    private let transport: any HTTPTransport
    private let config: AuthConfig

    public init(transport: any HTTPTransport, config: AuthConfig) {
        self.transport = transport
        self.config = config
    }

    /// 打开登录页，提取 `formhash` 并收集初始 Cookie。
    public func start() async throws -> WebLoginAttempt {
        let url = BangumiSite.webBaseURL.appending(path: Self.loginPath)
        let (data, response) = try await get(url: url, cookie: nil)
        try requireOK(response, body: data)
        guard let html = String(data: data, encoding: .utf8),
              let formhash = WebHTMLParser.formhash(in: html) else {
            throw Failure.badResponse
        }
        let attempt = WebLoginAttempt(formhash: formhash)
        attempt.absorb(response, url: url)
        return attempt
    }

    /// 拉取一张新的图片验证码（GIF）；服务端按 Cookie 绑定最后一张图。
    public func captcha(attempt: WebLoginAttempt) async throws -> Data {
        var components = URLComponents(
            url: BangumiSite.webBaseURL.appending(path: Self.captchaPath),
            resolvingAgainstBaseURL: false
        )!
        components.query = String(UInt64.random(in: 1...UInt64(Int64.max)))
        let url = components.url!
        let (data, response) = try await get(url: url, cookie: attempt.cookieHeader)
        try requireOK(response, body: data)
        attempt.absorb(response, url: url)
        return data
    }

    /// 提交登录表单；3xx 视为成功，2xx 时识别出错页原因并在无法识别时回查隐私页 `CHOBITS_UID > 0`。
    public func signIn(
        attempt: WebLoginAttempt,
        email: String,
        password: String,
        captcha: String
    ) async throws {
        let url = BangumiSite.webBaseURL.appending(path: Self.signInPath)
        let fields = [
            FormField(name: "formhash", value: attempt.formhash),
            FormField(name: "referer", value: ""),
            FormField(name: "dreferer", value: ""),
            FormField(name: "email", value: email),
            FormField(name: "password", value: password),
            FormField(name: "captcha_challenge_field", value: captcha),
            FormField(name: "loginsubmit", value: Self.signInButton),
        ]
        let (data, response) = try await postForm(url: url, fields: fields, cookie: attempt.cookieHeader)
        attempt.absorb(response, url: url)
        if (300...399).contains(response.statusCode) {
            return
        }
        try requireOK(response, body: data)
        guard let html = String(data: data, encoding: .utf8) else {
            throw Failure.badResponse
        }
        let reason = WebHTMLParser.signInRejection(in: html)
        if reason == .loginFailed, try await isSignedIn(attempt: attempt) {
            return
        }
        throw Failure.rejected(reason)
    }

    /// 用域允许的登录 Cookie 访问新站 OAuth 授权页并自动完成授权，返回回调地址中的授权码 `code`；
    /// 授权页的临时 `csrf-secret` 仅用于本次表单提交，不写入旧站网页会话。
    public func authorize(attempt: WebLoginAttempt, authorizeURL: URL) async throws -> String {
        let pageURL = try authorizeEndpoint(authorizeURL)
        let cookies = attempt.authorizationCookies()
        let pageCookieHeader = cookies.header(for: pageURL)
        let (data, response) = try await get(
            url: pageURL,
            cookie: pageCookieHeader.isEmpty ? nil : pageCookieHeader
        )
        if let code = try callbackCode(from: response) {
            return code
        }
        try requireOK(response, body: data)
        guard let html = String(data: data, encoding: .utf8),
              let form = WebHTMLParser.parseAuthorizeForm(html: html) else {
            throw Failure.badResponse
        }
        let submitURL = try resolveAuthorizeFormAction(form.action, base: pageURL)
        cookies.absorb(response, url: pageURL, name: WebLoginCookieNames.csrf)
        let submitCookieHeader = cookies.header(for: submitURL)
        let (submittedData, submittedResponse) = try await postForm(
            url: submitURL,
            fields: form.fields,
            cookie: submitCookieHeader.isEmpty ? nil : submitCookieHeader
        )
        if let code = try callbackCode(from: submittedResponse) {
            return code
        }
        if submittedResponse.statusCode >= 400 {
            throw HTTPStatusError(statusCode: submittedResponse.statusCode, body: submittedData)
        }
        throw Failure.badResponse
    }

    // MARK: - Private

    private func isSignedIn(attempt: WebLoginAttempt) async throws -> Bool {
        let url = BangumiSite.webBaseURL.appending(path: WebSessionAPI.accountPagePath)
        let (data, response) = try await get(url: url, cookie: attempt.cookieHeader)
        attempt.absorb(response, url: url)
        guard (200...299).contains(response.statusCode),
              let html = String(data: data, encoding: .utf8) else {
            return false
        }
        return (WebHTMLParser.webUserId(in: html) ?? 0) > 0
    }

    private func callbackCode(from response: HTTPURLResponse) throws -> String? {
        guard (300...399).contains(response.statusCode),
              let location = response.value(forHTTPHeaderField: "Location") else {
            return nil
        }
        let withoutFragment = location
            .split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
            .first.map(String.init) ?? location
        let endpoint = withoutFragment
            .split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
            .first.map(String.init) ?? withoutFragment
        guard endpoint == config.redirectURI else {
            return nil
        }
        let queryItems = URLComponents(string: location)?.queryItems ?? []
        if let code = queryItems.first(where: { $0.name == "code" })?.value?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !code.isEmpty {
            return code
        }
        let errorParam = queryItems.first(where: { $0.name == "error" })?.value
        throw oauthCallbackFailure(errorParam)
    }

    private func resolveAuthorizeFormAction(_ action: String, base: URL) throws -> URL {
        if action.isEmpty {
            return base
        }
        guard let resolved = URL(string: action, relativeTo: base)?.absoluteURL else {
            throw Failure.badResponse
        }
        return try authorizeEndpoint(resolved)
    }

    private func authorizeEndpoint(_ url: URL) throws -> URL {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let expected = URLComponents(url: AuthAPI.authorizeEndpoint, resolvingAgainstBaseURL: false),
              components.scheme?.lowercased() == expected.scheme?.lowercased(),
              components.host?.lowercased() == expected.host?.lowercased(),
              components.port == expected.port,
              components.path == expected.path else {
            throw Failure.badResponse
        }
        return url
    }

    private func requireOK(_ response: HTTPURLResponse, body: Data) throws {
        guard (200...299).contains(response.statusCode) else {
            throw HTTPStatusError(statusCode: response.statusCode, body: body)
        }
    }

    private func get(url: URL, cookie: String?) async throws -> (Data, HTTPURLResponse) {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(NetworkConstants.webUserAgent, forHTTPHeaderField: "User-Agent")
        if let cookie, !cookie.isEmpty {
            request.setValue(cookie, forHTTPHeaderField: "Cookie")
        }
        return try await transport.perform(request, followRedirects: false)
    }

    private func postForm(
        url: URL,
        fields: [FormField],
        cookie: String?
    ) async throws -> (Data, HTTPURLResponse) {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(NetworkConstants.webUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        if let cookie, !cookie.isEmpty {
            request.setValue(cookie, forHTTPHeaderField: "Cookie")
        }
        request.httpBody = formUrlEncodedBody(fields)
        return try await transport.perform(request, followRedirects: false)
    }

    private func formUrlEncodedBody(_ fields: [FormField]) -> Data {
        let pairs = fields.map { "\(formEncode($0.name))=\(formEncode($0.value))" }
        return Data(pairs.joined(separator: "&").utf8)
    }

    private func formEncode(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._*")
        let encoded = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
        return encoded.replacing("%20", with: "+")
    }
}
