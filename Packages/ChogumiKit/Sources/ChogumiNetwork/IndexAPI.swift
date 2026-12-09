import ChogumiModel
import Foundation

/// 目录 p1 开放接口客户端（详情、分类收录、留言、收藏及目录/收录增删改）。
public final class IndexAPI: Sendable {
    public static let maxIndexTitleLength = 80

    private let client: APIClient

    public init(client: APIClient) {
        self.client = client
    }

    public func getIndex(indexId: Int, accessToken: String? = nil) async throws -> P1IndexDTO {
        try await client.send(
            APIRequest(
                method: "GET",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/indexes/\(indexId)"),
                accessToken: accessToken
            )
        )
    }

    public func getIndexRelated(
        indexId: Int,
        cat: Int,
        limit: Int,
        offset: Int,
        accessToken: String? = nil
    ) async throws -> P1PagedDTO<P1IndexRelatedDTO> {
        try await client.send(
            APIRequest(
                method: "GET",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/indexes/\(indexId)/related"),
                queryItems: [
                    URLQueryItem(name: "cat", value: String(cat)),
                    URLQueryItem(name: "limit", value: String(limit)),
                    URLQueryItem(name: "offset", value: String(offset)),
                ],
                accessToken: accessToken
            )
        )
    }

    public func getIndexComments(indexId: Int, accessToken: String? = nil) async throws -> [P1CommentDTO] {
        try await client.send(
            APIRequest(
                method: "GET",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/indexes/\(indexId)/comments"),
                accessToken: accessToken
            )
        )
    }

    public func collectIndex(indexId: Int, accessToken: String) async throws {
        try await client.sendEmpty(
            APIRequest(
                method: "PUT",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/collections/indexes/\(indexId)"),
                accessToken: accessToken
            )
        )
    }

    /// 取消收藏目录（需要登录）。
    /// 服务端 `DELETE /p1/collections/indexes/{id}` 与 `DELETE /v0/indices/{id}/collect` 均返回 500；
    /// 数据层对 5xx 自动改走网页会话取消并回读确认。
    public func uncollectIndex(indexId: Int, accessToken: String) async throws {
        try await client.sendEmpty(
            APIRequest(
                method: "DELETE",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/collections/indexes/\(indexId)"),
                accessToken: accessToken
            )
        )
    }

    public func createIndex(
        title: String,
        desc: String,
        isPrivate: Bool,
        accessToken: String
    ) async throws -> Int {
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              title.count <= Self.maxIndexTitleLength else {
            throw Failure.badResponse
        }
        let payload = try bangumiJSONEncoder().encode(
            P1CreateIndexRequestDTO(title: title, desc: desc, isPrivate: isPrivate)
        )
        let created: P1CreatedIDDTO = try await client.send(
            APIRequest(
                method: "POST",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/indexes"),
                headers: ["Content-Type": "application/json"],
                body: payload,
                accessToken: accessToken
            )
        )
        return Int(created.id)
    }

    public func updateIndex(
        indexId: Int,
        title: String,
        desc: String,
        isPrivate: Bool,
        accessToken: String
    ) async throws {
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              title.count <= Self.maxIndexTitleLength else {
            throw Failure.badResponse
        }
        let payload = try bangumiJSONEncoder().encode(
            P1UpdateIndexRequestDTO(title: title, desc: desc, isPrivate: isPrivate)
        )
        try await client.sendEmpty(
            APIRequest(
                method: "PATCH",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/indexes/\(indexId)"),
                headers: ["Content-Type": "application/json"],
                body: payload,
                accessToken: accessToken
            )
        )
    }

    public func deleteIndex(indexId: Int, accessToken: String) async throws {
        try await client.sendEmpty(
            APIRequest(
                method: "DELETE",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/indexes/\(indexId)"),
                accessToken: accessToken
            )
        )
    }

    public func addRelated(
        indexId: Int,
        cat: Int,
        sid: Int,
        comment: String,
        accessToken: String
    ) async throws -> Int {
        let payload = try bangumiJSONEncoder().encode(
            P1CreateIndexRelatedRequestDTO(cat: cat, sid: sid, comment: comment.isEmpty ? nil : comment)
        )
        let created: P1CreatedIDDTO = try await client.send(
            APIRequest(
                method: "PUT",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/indexes/\(indexId)/related"),
                headers: ["Content-Type": "application/json"],
                body: payload,
                accessToken: accessToken
            )
        )
        return Int(created.id)
    }

    public func updateRelated(
        indexId: Int,
        relatedId: Int,
        order: Int,
        comment: String,
        accessToken: String
    ) async throws {
        let payload = try bangumiJSONEncoder().encode(
            P1UpdateIndexRelatedRequestDTO(order: order, comment: comment)
        )
        try await client.sendEmpty(
            APIRequest(
                method: "PATCH",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/indexes/\(indexId)/related/\(relatedId)"),
                headers: ["Content-Type": "application/json"],
                body: payload,
                accessToken: accessToken
            )
        )
    }

    public func deleteRelated(indexId: Int, relatedId: Int, accessToken: String) async throws {
        try await client.sendEmpty(
            APIRequest(
                method: "DELETE",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/indexes/\(indexId)/related/\(relatedId)"),
                accessToken: accessToken
            )
        )
    }
}
