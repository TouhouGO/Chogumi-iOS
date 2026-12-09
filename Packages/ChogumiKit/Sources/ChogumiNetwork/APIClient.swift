import ChogumiModel
import Foundation

/// 单次 API 请求描述。认证头必须由调用方按会话显式指定，不读取全局可变令牌。
public struct APIRequest: Sendable {
    public let method: String
    public let url: URL
    public let queryItems: [URLQueryItem]
    public let headers: [String: String]
    public let body: Data?
    public let accessToken: String?
    public let isWebOperation: Bool
    public let timeoutInterval: TimeInterval?

    public init(
        method: String = "GET",
        url: URL,
        queryItems: [URLQueryItem] = [],
        headers: [String: String] = [:],
        body: Data? = nil,
        accessToken: String? = nil,
        isWebOperation: Bool = false,
        timeoutInterval: TimeInterval? = nil
    ) {
        self.method = method.uppercased()
        self.url = url
        self.queryItems = queryItems
        self.headers = headers
        self.body = body
        self.accessToken = accessToken
        self.isWebOperation = isWebOperation
        self.timeoutInterval = timeoutInterval
    }

    /// 重复发送不会改变服务端状态的请求才允许瞬断自动重试：
    /// 普通 GET 与 `/v0/search/subjects` 只读 POST 属于此类；其余写请求与网页操作一概不重试。
    public var isReadOnly: Bool {
        guard !isWebOperation else { return false }
        if method == "GET" {
            return true
        }
        if method == "POST",
           url.host == BangumiSite.apiV0BaseURL.host,
           url.path == NetworkConstants.v0SearchSubjectsPath {
            return true
        }
        return false
    }
}

/// bgm.tv 开放接口客户端：
/// - 不预注入全局令牌，杜绝换号时覆盖显式会话凭据导致串号；
/// - 仅在 `api.bgm.tv` 收到 401 且请求曾携带令牌时通知 `TokenRefresher` 单飞刷新；
/// - 仅对只读请求的网络层瞬断按指数退避重试。
public final class APIClient: Sendable {
    private let transport: any HTTPTransport
    private let userAgent: String
    private let tokenRefresher: (any TokenRefresher)?
    private let sleepMillis: @Sendable (UInt64) async throws -> Void
    private let jitterMillis: @Sendable () -> UInt64

    public init(
        transport: any HTTPTransport,
        userAgent: String,
        tokenRefresher: (any TokenRefresher)? = nil,
        sleepMillis: @escaping @Sendable (UInt64) async throws -> Void = {
            try await Task.sleep(for: .milliseconds($0))
        },
        jitterMillis: @escaping @Sendable () -> UInt64 = {
            UInt64.random(in: 0..<NetworkConstants.readRetryJitterMillis)
        }
    ) {
        self.transport = transport
        self.userAgent = userAgent
        self.tokenRefresher = tokenRefresher
        self.sleepMillis = sleepMillis
        self.jitterMillis = jitterMillis
    }

    public static func sharedAPI(
        transport: any HTTPTransport,
        appVersion: String,
        tokenRefresher: any TokenRefresher
    ) -> APIClient {
        APIClient(
            transport: transport,
            userAgent: NetworkConstants.apiUserAgent(appVersion: appVersion),
            tokenRefresher: tokenRefresher
        )
    }

    /// 独立凭据客户端：OAuth 换码与刷新不挂载 401 刷新器，避免循环依赖。
    public static func tokenClient(
        transport: any HTTPTransport,
        appVersion: String
    ) -> APIClient {
        APIClient(
            transport: transport,
            userAgent: NetworkConstants.apiUserAgent(appVersion: appVersion),
            tokenRefresher: nil
        )
    }

    public func sendResponse(
        _ apiRequest: APIRequest,
        acceptingStatusCodes: Set<Int> = []
    ) async throws -> (Data, HTTPURLResponse) {
        let (urlRequest, finalURL, sentToken) = buildURLRequest(for: apiRequest)

        var retryCount = 0
        while true {
            try Task.checkCancellation()
            do {
                let (data, response) = try await transport.perform(urlRequest, followRedirects: true)
                if (200...299).contains(response.statusCode) || acceptingStatusCodes.contains(response.statusCode) {
                    return (data, response)
                }
                if response.statusCode == 401,
                   finalURL.host == BangumiSite.apiV0BaseURL.host,
                   let sentToken,
                   let tokenRefresher {
                    _ = try await tokenRefresher.refresh(rejectedAccessToken: sentToken)
                }
                throw HTTPStatusError(statusCode: response.statusCode, body: data)
            } catch {
                if error is CancellationError {
                    throw error
                }
                if let urlError = error as? URLError, urlError.code == .cancelled, Task.isCancelled {
                    throw CancellationError()
                }
                guard apiRequest.isReadOnly,
                      retryCount < NetworkConstants.readRetryMax,
                      FailureMapper.isRetryableNetworkError(error) else {
                    throw error
                }
                let delay = (NetworkConstants.readRetryBaseDelayMillis * (UInt64(1) << retryCount)) + jitterMillis()
                retryCount += 1
                try await sleepMillis(delay)
            }
        }
    }

    public func sendData(_ apiRequest: APIRequest) async throws -> Data {
        try await sendResponse(apiRequest).0
    }

    public func sendEmpty(_ apiRequest: APIRequest) async throws {
        _ = try await sendResponse(apiRequest)
    }

    public func send<Response: Decodable & Sendable>(
        _ apiRequest: APIRequest,
        as type: Response.Type = Response.self
    ) async throws -> Response {
        let data = try await sendData(apiRequest)
        return try bangumiJSONDecoder().decode(type, from: data)
    }

    private func buildURLRequest(for apiRequest: APIRequest) -> (URLRequest, URL, String?) {
        let finalURL: URL
        if apiRequest.queryItems.isEmpty {
            finalURL = apiRequest.url
        } else if var components = URLComponents(url: apiRequest.url, resolvingAgainstBaseURL: false) {
            components.queryItems = (components.queryItems ?? []) + apiRequest.queryItems
            finalURL = components.url ?? apiRequest.url
        } else {
            finalURL = apiRequest.url
        }

        var urlRequest = URLRequest(url: finalURL)
        urlRequest.httpMethod = apiRequest.method
        if let timeoutInterval = apiRequest.timeoutInterval {
            urlRequest.setExplicitTimeoutInterval(timeoutInterval)
        }
        for (field, value) in apiRequest.headers {
            urlRequest.setValue(value, forHTTPHeaderField: field)
        }
        urlRequest.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        // 先清掉已有 Authorization，再按捕获时刻的会话令牌显式绑定。
        urlRequest.setValue(nil, forHTTPHeaderField: "Authorization")
        let trimmedToken = apiRequest.accessToken?.trimmingCharacters(in: .whitespacesAndNewlines)
        let sentToken = (trimmedToken?.isEmpty == false) ? trimmedToken : nil
        if let sentToken {
            urlRequest.setValue("Bearer \(sentToken)", forHTTPHeaderField: "Authorization")
        }
        urlRequest.httpBody = apiRequest.body
        return (urlRequest, finalURL, sentToken)
    }
}
