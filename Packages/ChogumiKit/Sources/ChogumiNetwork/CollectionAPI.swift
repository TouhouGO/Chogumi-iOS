import ChogumiModel
import Foundation

/// `PATCH /v0/users/-/collections/{subject_id}` 返回 HTTP 404 的类型化信号（条目未收藏）。
public struct CollectionNotCollectedError: Error, Sendable, Equatable {
    public init() {}
}

/// v0 用户收藏与逐集进度接口客户端。
///
/// 写接口强制要求显式传入非空 `accessToken`，防止匿名发出后触发无意义的 401。
public final class CollectionAPI: Sendable {
    // 整分区替换必须明确给出 data 和 total，过滤后空页仍可有正数 total。
    private struct CollectionPage<Item: Decodable & Sendable>: Decodable {
        let data: [Item]
        let total: Int
        let limit: Int?
        let offset: Int?

        func validated() throws -> V0PagedDTO<Item> {
            guard total >= 0 else { throw Failure.badResponse }
            return V0PagedDTO(data: data, total: total, limit: limit ?? 0, offset: offset ?? 0)
        }
    }

    private let client: APIClient

    public init(client: APIClient) {
        self.client = client
    }

    public func getUserCollections(
        username: String,
        subjectType: Int,
        type: Int? = nil,
        limit: Int = 50,
        offset: Int = 0,
        accessToken: String? = nil
    ) async throws -> V0PagedDTO<V0UserCollectionDTO> {
        var queryItems = [
            URLQueryItem(name: "subject_type", value: String(subjectType)),
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "offset", value: String(offset)),
        ]
        if let type {
            queryItems.append(URLQueryItem(name: "type", value: String(type)))
        }
        return try await client.send(
            APIRequest(
                method: "GET",
                url: BangumiSite.apiV0BaseURL
                    .appending(path: "/v0/users")
                    .appending(component: username)
                    .appending(path: "collections"),
                queryItems: queryItems,
                accessToken: accessToken
            ),
            as: CollectionPage<V0UserCollectionDTO>.self
        ).validated()
    }

    public func getCollection(
        username: String,
        subjectId: Int,
        accessToken: String? = nil
    ) async throws -> V0UserCollectionDTO {
        try await client.send(
            APIRequest(
                method: "GET",
                url: BangumiSite.apiV0BaseURL
                    .appending(path: "/v0/users")
                    .appending(component: username)
                    .appending(path: "collections/\(subjectId)"),
                accessToken: accessToken
            )
        )
    }

    public func postCollection(
        subjectId: Int,
        body: V0CollectionModifyDTO,
        accessToken: String
    ) async throws {
        let data = try bangumiJSONEncoder().encode(body)
        try await client.sendEmpty(
            APIRequest(
                method: "POST",
                url: BangumiSite.apiV0BaseURL.appending(path: "/v0/users/-/collections/\(subjectId)"),
                headers: ["Content-Type": "application/json"],
                body: data,
                accessToken: accessToken
            )
        )
    }

    /// 部分更新收藏；仅在服务端回 HTTP 404 时翻译为 `CollectionNotCollectedError` 供数据层按需回退 POST。
    public func patchCollection(
        subjectId: Int,
        body: V0CollectionModifyDTO,
        accessToken: String
    ) async throws {
        let data = try bangumiJSONEncoder().encode(body)
        do {
            try await client.sendEmpty(
                APIRequest(
                    method: "PATCH",
                    url: BangumiSite.apiV0BaseURL.appending(path: "/v0/users/-/collections/\(subjectId)"),
                    headers: ["Content-Type": "application/json"],
                    body: data,
                    accessToken: accessToken
                )
            )
        } catch let error as HTTPStatusError where error.statusCode == 404 {
            throw CollectionNotCollectedError()
        }
    }

    /// 单集观看状态 PUT（常用于特别篇切换；条目未收藏时服务端回 400 / 404）。
    public func putEpisodeStatus(
        episodeId: Int,
        type: Int,
        accessToken: String
    ) async throws {
        let data = try bangumiJSONEncoder().encode(V0EpisodeStatusDTO(type: type))
        try await client.sendEmpty(
            APIRequest(
                method: "PUT",
                url: BangumiSite.apiV0BaseURL.appending(path: "/v0/users/-/collections/-/episodes/\(episodeId)"),
                headers: ["Content-Type": "application/json"],
                body: data,
                accessToken: accessToken
            )
        )
    }

    /// 批量更新章节观看状态 PATCH（不把 404 翻译为未收藏）。
    public func patchEpisodeBatch(
        subjectId: Int,
        episodeIds: [Int],
        type: Int,
        accessToken: String
    ) async throws {
        let data = try bangumiJSONEncoder().encode(V0BatchEpisodeStatusDTO(episodeIds: episodeIds, type: type))
        try await client.sendEmpty(
            APIRequest(
                method: "PATCH",
                url: BangumiSite.apiV0BaseURL.appending(path: "/v0/users/-/collections/\(subjectId)/episodes"),
                headers: ["Content-Type": "application/json"],
                body: data,
                accessToken: accessToken
            )
        )
    }

    /// 分页读取当前账号某作品的完整逐集观看状态（未标过的集显式返回 `type = 0`）。
    public func getUserEpisodeCollections(
        subjectId: Int,
        limit: Int = 100,
        offset: Int = 0,
        accessToken: String? = nil
    ) async throws -> V0PagedDTO<V0UserEpisodeCollectionDTO> {
        try await client.send(
            APIRequest(
                method: "GET",
                url: BangumiSite.apiV0BaseURL.appending(path: "/v0/users/-/collections/\(subjectId)/episodes"),
                queryItems: [
                    URLQueryItem(name: "limit", value: String(limit)),
                    URLQueryItem(name: "offset", value: String(offset)),
                ],
                accessToken: accessToken
            ),
            as: CollectionPage<V0UserEpisodeCollectionDTO>.self
        ).validated()
    }
}
