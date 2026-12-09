import ChogumiNetwork
import Foundation

/// 仅供模拟器真实入口回归。由本机夹具响应，所有站点请求都只发往回环地址。
nonisolated struct SimulatorEntryTransport: NetworkTransportFactory, HTTPTransport, HTTPFileDownloadTransport {
    // 换号场景由测试端放行。真实网络的 15 秒读超时会在 UI 输入期间先重试该页。
    private static let fixtureTimeout: TimeInterval = 180
    private let transport = URLSessionHTTPTransport(requestTimeout: fixtureTimeout, resourceTimeout: fixtureTimeout)

    func makeTransport(configuration: NetworkTransportConfiguration) -> any HTTPTransport { self }

    func perform(_ request: URLRequest, followRedirects: Bool) async throws -> (Data, HTTPURLResponse) {
        guard let original = request.url,
              var parts = URLComponents(url: original, resolvingAgainstBaseURL: false),
              let port = ProcessInfo.processInfo.environment["CHOGUMI_FIXTURE_PORT"].flatMap(Int.init)
        else { throw URLError(.badURL) }
        parts.scheme = "http"
        parts.host = "127.0.0.1"
        parts.port = port
        guard let local = parts.url else { throw URLError(.badURL) }
        var forwarded = request
        forwarded.url = local
        forwarded.timeoutInterval = Self.fixtureTimeout
        let (data, response) = try await transport.perform(forwarded, followRedirects: false)
        let headers = response.allHeaderFields.reduce(into: [String: String]()) { result, field in
            if let key = field.key as? String, let value = field.value as? String {
                result[key] = value
            }
        }
        guard let result = HTTPURLResponse(url: original, statusCode: response.statusCode, httpVersion: nil,
                                           headerFields: headers)
        else { throw URLError(.badServerResponse) }
        return (data, result)
    }
    // 这些场景不会下载更新包，任何误发的下载也不能使用系统网络。
    func download(_ request: URLRequest, options: HTTPFileDownloadOptions,
                  onResponse: @escaping @Sendable (HTTPURLResponse, Int64?) -> Void,
                  onChunk: @escaping @Sendable (Data) throws -> Void) async throws -> HTTPURLResponse {
        throw URLError(.unsupportedURL)
    }
}
