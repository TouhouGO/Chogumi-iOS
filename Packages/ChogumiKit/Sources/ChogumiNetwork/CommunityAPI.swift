import ChogumiModel
import Foundation

/// 社区开放接口（`/p1/rakuen/topics`、`/p1/groups`、小组详情/帖子列表与发帖）。
public final class CommunityAPI: Sendable {
    public static let maxRakuenLimit = 200
    public static let maxGroupTopicsLimit = 100
    public static let maxGroupsLimit = 100

    private let client: APIClient

    public init(client: APIClient) {
        self.client = client
    }

    public func getRakuenTopics(
        type: String,
        limit: Int = CommunityAPI.maxRakuenLimit,
        accessToken: String? = nil
    ) async throws -> P1PagedDTO<P1RakuenTopicDTO> {
        guard (1...Self.maxRakuenLimit).contains(limit) else {
            throw Failure.badResponse
        }
        return try await client.send(
            APIRequest(
                method: "GET",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/rakuen/topics"),
                queryItems: [
                    URLQueryItem(name: "type", value: type),
                    URLQueryItem(name: "limit", value: String(limit)),
                ],
                accessToken: accessToken
            )
        )
    }

    public func getGroupTopics(
        mode: String,
        limit: Int = 20,
        offset: Int = 0,
        accessToken: String? = nil
    ) async throws -> P1PagedDTO<P1GroupTopicDTO> {
        guard (1...Self.maxGroupTopicsLimit).contains(limit) else {
            throw Failure.badResponse
        }
        return try await client.send(
            APIRequest(
                method: "GET",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/groups/-/topics"),
                queryItems: [
                    URLQueryItem(name: "mode", value: mode),
                    URLQueryItem(name: "limit", value: String(limit)),
                    URLQueryItem(name: "offset", value: String(offset)),
                ],
                accessToken: accessToken
            )
        )
    }

    public func getGroups(
        mode: String,
        sort: String,
        limit: Int = 20,
        offset: Int = 0,
        accessToken: String? = nil
    ) async throws -> P1PagedDTO<P1SlimGroupDTO> {
        guard (1...Self.maxGroupsLimit).contains(limit) else {
            throw Failure.badResponse
        }
        return try await client.send(
            APIRequest(
                method: "GET",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/groups"),
                queryItems: [
                    URLQueryItem(name: "mode", value: mode),
                    URLQueryItem(name: "sort", value: sort),
                    URLQueryItem(name: "limit", value: String(limit)),
                    URLQueryItem(name: "offset", value: String(offset)),
                ],
                accessToken: accessToken
            )
        )
    }

    public func getGroup(name: String, accessToken: String? = nil) async throws -> P1GroupDTO {
        let encoded = BgmWeb.encodePathSegment(name)
        let url = URL(string: "\(BangumiSite.nextAPIBaseURL.absoluteString)/p1/groups/\(encoded)")!
        return try await client.send(
            APIRequest(method: "GET", url: url, accessToken: accessToken)
        )
    }

    public func getTopicsOfGroup(
        name: String,
        limit: Int = 20,
        offset: Int = 0,
        accessToken: String? = nil
    ) async throws -> P1PagedDTO<P1TopicDTO> {
        guard (1...Self.maxGroupTopicsLimit).contains(limit) else {
            throw Failure.badResponse
        }
        let encoded = BgmWeb.encodePathSegment(name)
        let url = URL(string: "\(BangumiSite.nextAPIBaseURL.absoluteString)/p1/groups/\(encoded)/topics")!
        return try await client.send(
            APIRequest(
                method: "GET",
                url: url,
                queryItems: [
                    URLQueryItem(name: "limit", value: String(limit)),
                    URLQueryItem(name: "offset", value: String(offset)),
                ],
                accessToken: accessToken
            )
        )
    }

    public func createGroupTopic(
        name: String,
        title: String,
        content: String,
        turnstileToken: String,
        accessToken: String
    ) async throws -> Int {
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw Failure.badResponse
        }
        let encoded = BgmWeb.encodePathSegment(name)
        let url = URL(string: "\(BangumiSite.nextAPIBaseURL.absoluteString)/p1/groups/\(encoded)/topics")!
        let payload = try bangumiJSONEncoder().encode(
            P1CreateTopicRequestDTO(title: title, content: content, turnstileToken: turnstileToken)
        )
        let created: P1CreatedIDDTO = try await client.send(
            APIRequest(
                method: "POST",
                url: url,
                headers: ["Content-Type": "application/json"],
                body: payload,
                accessToken: accessToken
            )
        )
        return Int(created.id)
    }
}
