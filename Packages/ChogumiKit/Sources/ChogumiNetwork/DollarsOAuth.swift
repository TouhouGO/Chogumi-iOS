import ChogumiModel
import Foundation

/// 组件只接受站内弹窗回调。本次随机 state 不与应用自身登录流程共用。
public struct DollarsOAuth: Sendable {
    public static let origin = "https://auth.ry.mk"
    public let state = UUID().uuidString
    public init() {}

    public var startURL: URL? {
        var components = URLComponents(string: Self.origin + "/api/auth/bangumi/start")
        components?.queryItems = [
            URLQueryItem(name: "mode", value: "popup"),
            URLQueryItem(name: "client", value: "re-dollars"),
            URLQueryItem(name: "origin", value: BangumiSite.webBaseURL.absoluteString),
            URLQueryItem(name: "state", value: state)
        ]
        return components?.url
    }

    public static func allows(_ url: URL) -> Bool {
        guard url.scheme == "https", url.port == nil, url.user == nil, url.password == nil,
              let host = url.host(percentEncoded: true) else { return false }
        return ["bgm.tv", "bangumi.tv", "chii.in", "auth.ry.mk"].contains(host)
    }

    public static func isOpener(_ url: URL?) -> Bool {
        guard let url, allows(url), url.host() == BangumiSite.webBaseURL.host(),
              url.query() == nil, url.fragment() == nil else { return false }
        return url.path().isEmpty || url.path() == "/"
    }
}
