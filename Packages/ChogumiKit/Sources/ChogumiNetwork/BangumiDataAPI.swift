import Foundation

/// bangumi-data 放送时刻表拉取结果。
public enum BangumiDataResult: Sendable, Equatable {
    case fresh(items: [BangumiDataItemDTO], etag: String?)
    case notModified
}

/// bangumi-data 上游原始文件客户端。
///
/// 不附带 bgm.tv 令牌，走 `If-None-Match` / 304 协商并直接按 JSON 解码（上游 `Content-Type` 为 `text/plain`）。
public final class BangumiDataAPI: Sendable {
    private let client: APIClient
    private let url: URL

    public init(client: APIClient, url: URL = NetworkConstants.bangumiDataURL) {
        self.client = client
        self.url = url
    }

    public func getData(etag: String? = nil) async throws -> BangumiDataResult {
        var headers: [String: String] = [:]
        if let etag, !etag.isEmpty {
            headers["If-None-Match"] = etag
        }
        let (data, response) = try await client.sendResponse(
            APIRequest(
                method: "GET",
                url: url,
                headers: headers,
                accessToken: nil,
                timeoutInterval: NetworkConstants.bangumiDataTimeoutSeconds
            ),
            acceptingStatusCodes: [304]
        )
        if response.statusCode == 304 {
            return .notModified
        }
        let decoded = try bangumiJSONDecoder().decode(BangumiDataDTO.self, from: data)
        let nextETag = response.value(forHTTPHeaderField: "ETag")
        return .fresh(items: decoded.items, etag: nextETag)
    }
}
