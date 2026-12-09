import ChogumiNetwork
import Foundation

/// 从 `Info.plist` 读取 bgm.tv OAuth 应用凭据的纯辅助器。
///
/// 本机未提供 `Config/OAuthApp.local.xcconfig` 时不会崩溃，而是返回空凭据字段的 `AuthConfig`
/// 并以 `isConfigured == false` 通知上层禁用网页 OAuth 授权入口。
nonisolated struct OAuthConfigLoader: Sendable, Equatable {
    static let clientIDKey = "ChogumiOAuthClientID"
    static let clientSecretKey = "ChogumiOAuthClientSecret"
    static let redirectURIKey = "ChogumiOAuthRedirectURI"

    let config: AuthConfig

    var isConfigured: Bool {
        Self.isConfigured(config)
    }

    init(infoDictionary: [String: Any] = Bundle.main.infoDictionary ?? [:]) {
        self.config = Self.load(from: infoDictionary)
    }

    static func isConfigured(_ config: AuthConfig) -> Bool {
        !config.clientId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !config.clientSecret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !config.redirectURI.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func load(from infoDictionary: [String: Any] = Bundle.main.infoDictionary ?? [:]) -> AuthConfig {
        AuthConfig(
            clientId: normalizedValue(forKey: clientIDKey, in: infoDictionary),
            clientSecret: normalizedValue(forKey: clientSecretKey, in: infoDictionary),
            redirectURI: normalizedValue(forKey: redirectURIKey, in: infoDictionary)
        )
    }

    private static func normalizedValue(forKey key: String, in infoDictionary: [String: Any]) -> String {
        guard let raw = infoDictionary[key] as? String else { return "" }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("$("), trimmed.hasSuffix(")") {
            return ""
        }
        return trimmed
    }
}
