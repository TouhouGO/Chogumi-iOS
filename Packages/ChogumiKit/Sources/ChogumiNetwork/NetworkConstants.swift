import ChogumiModel
import Foundation

/// 网络超时、并发、重试策略与 User-Agent 约定。
public enum NetworkConstants {
    /// 只读搜索接口路径；与 `GET` 一并列入只读瞬断重试白名单。
    public static let v0SearchSubjectsPath = "/v0/search/subjects"
    /// bangumi-data 上游放送时刻原始文件地址。
    public static let bangumiDataURL = URL(string: "https://raw.githubusercontent.com/bangumi-data/bangumi-data/master/dist/data.json")!

    public static let requestTimeoutSeconds: TimeInterval = 15
    public static let resourceTimeoutSeconds: TimeInterval = 30
    public static let bangumiDataTimeoutSeconds: TimeInterval = 60
    public static let maxConnectionsPerHost = 10

    public static let readRetryMax = 2
    public static let readRetryBaseDelayMillis: UInt64 = 500
    public static let readRetryJitterMillis: UInt64 = 500

    public static func apiUserAgent(appVersion: String) -> String {
        "Chogumi/\(appVersion) (iOS; https://github.com/TouhouGO/Chogumi)"
    }

    /// 网页登录与网页会话使用的固定 UA：bgm.tv 登录 Cookie 与 UA 绑定，
    /// UA 变化会导致已有网页会话失效，因此不带版本号且保持稳定。
    public static let webUserAgent = "Chogumi (iOS; https://github.com/TouhouGO/Chogumi)"
}

/// OAuth 应用凭据。
public struct AuthConfig: Sendable, Equatable {
    public let clientId: String
    public let clientSecret: String
    public let redirectURI: String

    public init(clientId: String, clientSecret: String, redirectURI: String) {
        self.clientId = clientId
        self.clientSecret = clientSecret
        self.redirectURI = redirectURI
    }
}

/// 访问令牌刷新器：由 `ChogumiData` 实现，在 `api.bgm.tv` 收到 401 时触发。
///
/// 只有服务端以 400 / 401 且错误明确为 `invalid_grant` 拒绝刷新令牌时，实现方才清空会话；
/// 其余 4xx 抛回刷新端点失败由原请求报告并保留凭据；断网、超时与 5xx 返回 `false` 并保留登录。
public protocol TokenRefresher: Sendable {
    func refresh(rejectedAccessToken: String?) async throws -> Bool
}
