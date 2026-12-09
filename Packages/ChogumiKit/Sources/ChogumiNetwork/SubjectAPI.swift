import ChogumiModel
import Foundation

/// v0 条目搜索与开放接口客户端。
public final class SubjectAPI: Sendable {
    private let client: APIClient

    public init(client: APIClient) {
        self.client = client
    }

    public func getSubject(id: Int, accessToken: String? = nil) async throws -> V0SubjectDTO {
        try await client.send(
            APIRequest(
                method: "GET",
                url: BangumiSite.apiV0BaseURL.appending(path: "/v0/subjects/\(id)"),
                accessToken: accessToken
            )
        )
    }

    /// 章节列表（端点为 `/v0/episodes?subject_id=...`，非 `/v0/subjects/{id}/episodes`）。
    public func getEpisodes(
        subjectId: Int,
        type: Int? = nil,
        limit: Int = 100,
        offset: Int = 0,
        accessToken: String? = nil
    ) async throws -> V0PagedDTO<V0EpisodeDTO> {
        var queryItems = [
            URLQueryItem(name: "subject_id", value: String(subjectId)),
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "offset", value: String(offset)),
        ]
        if let type {
            queryItems.append(URLQueryItem(name: "type", value: String(type)))
        }
        return try await client.send(
            APIRequest(
                method: "GET",
                url: BangumiSite.apiV0BaseURL.appending(path: "/v0/episodes"),
                queryItems: queryItems,
                accessToken: accessToken
            )
        )
    }

    /// 条目制作人员与相关人物（监督、原作、音乐、动画制作等）。
    public func getPersons(subjectId: Int, accessToken: String? = nil) async throws -> [V0RelatedPersonDTO] {
        try await client.send(
            APIRequest(
                method: "GET",
                url: BangumiSite.apiV0BaseURL.appending(path: "/v0/subjects/\(subjectId)/persons"),
                accessToken: accessToken
            )
        )
    }

    /// 带时间条件条目搜索（v0 `/v0/search/subjects`）：列入只读瞬断重试白名单。
    public func searchSubjects(
        _ request: V0SearchRequestDTO,
        limit: Int = 20,
        offset: Int = 0,
        accessToken: String? = nil
    ) async throws -> V0PagedDTO<V0SubjectDTO> {
        let body = try bangumiJSONEncoder().encode(request)
        return try await client.send(
            APIRequest(
                method: "POST",
                url: BangumiSite.apiV0BaseURL.appending(path: NetworkConstants.v0SearchSubjectsPath),
                queryItems: [
                    URLQueryItem(name: "limit", value: String(limit)),
                    URLQueryItem(name: "offset", value: String(offset)),
                ],
                headers: ["Content-Type": "application/json"],
                body: body,
                accessToken: accessToken
            )
        )
    }
}
