import ChogumiModel
import Foundation

/// 浏览器 / 系统回调 URL 解析结果（忽略查询串外的片段，并与配置的 `redirectURI` 严格比对）。
public enum OAuthCallbackResolution: Sendable, Equatable {
    case notRedirectEndpoint
    case authorized(code: String, state: String)
    case error(error: String, state: String)
    case invalid(state: String)
}

/// OAuth 授权地址与令牌端点接口（授权、换码与刷新统一使用 `https://next.bgm.tv/oauth/*`）。
public final class AuthAPI: Sendable {
    static let authorizePath = "/oauth/authorize"
    static let authorizeEndpoint = BangumiSite.nextAPIBaseURL.appending(path: authorizePath)
    private static let tokenEndpoint = BangumiSite.nextAPIBaseURL.appending(path: "/oauth/access_token")

    /// 客户端业务所需的 12 项 OAuth 权限清单（应用不调用维基接口，不请求 `read:wiki` 与 `write:wiki`）。
    /// `next.bgm.tv/oauth/authorize` 实际以开发者后台（`bgm.tv/dev/app`）为该客户端配置的权限为准并忽略请求中的 `scope` 参数；
    /// 授权请求仍显式携带此逗号分隔列表以标明所需权限并保持向后兼容。
    public static let oauthScope =
        "read:collection,write:collection,read:indices,write:indices,read:topic,write:topic,"
        + "read:relationship,write:relationship,read:notify,write:notify,read:user,write:user"

    private let client: APIClient
    private let config: AuthConfig

    public init(client: APIClient, config: AuthConfig) {
        self.client = client
        self.config = config
    }

    /// OAuth 授权页地址（浏览器登录与账号密码登录共用）；`state` 置于末尾供回调核对。
    public func authorizeURL(state: String) -> URL {
        var components = URLComponents(
            url: Self.authorizeEndpoint,
            resolvingAgainstBaseURL: false
        )!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: config.clientId),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: config.redirectURI),
            URLQueryItem(name: "scope", value: Self.oauthScope),
            URLQueryItem(name: "state", value: state),
        ]
        return components.url!
    }

    /// 授权码换取访问令牌与刷新令牌。
    public func exchangeCode(_ code: String) async throws -> TokenResponseDTO {
        let payload = TokenRequestDTO(
            clientId: config.clientId,
            clientSecret: config.clientSecret,
            grantType: "authorization_code",
            code: code,
            redirectUri: config.redirectURI
        )
        let body = try bangumiJSONEncoder().encode(payload)
        return try await client.send(
            APIRequest(
                method: "POST",
                url: Self.tokenEndpoint,
                headers: ["Content-Type": "application/json"],
                body: body
            )
        )
    }

    /// 用 `refresh_token` 换新令牌；`redirect_uri` 与换授权码时保持一致。
    public func refresh(refreshToken: String) async throws -> TokenResponseDTO {
        let payload = TokenRequestDTO(
            clientId: config.clientId,
            clientSecret: config.clientSecret,
            grantType: "refresh_token",
            redirectUri: config.redirectURI,
            refreshToken: refreshToken
        )
        let body = try bangumiJSONEncoder().encode(payload)
        return try await client.send(
            APIRequest(
                method: "POST",
                url: Self.tokenEndpoint,
                headers: ["Content-Type": "application/json"],
                body: body
            )
        )
    }

    /// 从 `AuthConfig.redirectURI` 提取注册的自定义 URL scheme（如 `chogumi`）。
    public static func callbackScheme(from redirectURI: String) -> String? {
        let trimmed = redirectURI.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let scheme = URLComponents(string: trimmed)?.scheme?.trimmingCharacters(in: .whitespacesAndNewlines),
              !scheme.isEmpty else {
            return nil
        }
        return scheme
    }

    /// 从 OAuth 授权地址或回调地址中提取非空 `state` 查询参数。
    public static func oauthState(from url: URL) -> String? {
        guard let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else {
            return nil
        }
        return trimmedQueryValue(named: "state", in: items)
    }

    /// 纯函数解析 OAuth 回调地址：剥离查询串与片段后核对 `expectedRedirectURI`，再区分授权码、错误参数与无效回调。
    public static func parseOAuthCallbackURL(
        _ url: URL,
        expectedRedirectURI: String? = nil
    ) -> OAuthCallbackResolution {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return .invalid(state: "")
        }

        if let expectedRedirectURI {
            let trimmedExpected = expectedRedirectURI.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedExpected.isEmpty {
                guard let expectedComponents = URLComponents(string: trimmedExpected),
                      matchesRedirectEndpoint(components, expected: expectedComponents) else {
                    return .notRedirectEndpoint
                }
            }
        }

        let queryItems = components.queryItems ?? []
        let state = trimmedQueryValue(named: "state", in: queryItems) ?? ""

        if let code = trimmedQueryValue(named: "code", in: queryItems), !state.isEmpty {
            return .authorized(code: code, state: state)
        }
        if let rawError = queryItems.first(where: { $0.name == "error" })?.value {
            return .error(error: rawError, state: state)
        }
        return .invalid(state: state)
    }

    private static func matchesRedirectEndpoint(
        _ actual: URLComponents,
        expected: URLComponents
    ) -> Bool {
        guard actual.scheme?.lowercased() == expected.scheme?.lowercased(),
              actual.host?.lowercased() == expected.host?.lowercased(),
              actual.port == expected.port else {
            return false
        }
        return normalizedPath(actual.path) == normalizedPath(expected.path)
    }

    private static func normalizedPath(_ path: String) -> String {
        guard path.count > 1, path.hasSuffix("/") else { return path }
        return String(path.dropLast())
    }

    private static func trimmedQueryValue(named name: String, in items: [URLQueryItem]) -> String? {
        guard let value = items.first(where: { $0.name == name })?.value else {
            return nil
        }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
