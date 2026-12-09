import ChogumiModel
import Foundation

/// p1 时间线开放接口（`until` 游标是上一页最后一条动态的 ID，而非时间戳或 offset）。
public final class TimelineAPI: Sendable {
    private let client: APIClient

    public init(client: APIClient) {
        self.client = client
    }

    public func getTimeline(
        mode: String,
        limit: Int = 20,
        until: Int64? = nil,
        accessToken: String? = nil
    ) async throws -> [P1TimelineDTO] {
        guard mode == "friends" || mode == "all", (1...20).contains(limit) else {
            throw Failure.badResponse
        }
        var components = URLComponents(
            url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/timeline"),
            resolvingAgainstBaseURL: false
        )!
        var items = [
            URLQueryItem(name: "mode", value: mode),
            URLQueryItem(name: "limit", value: String(limit)),
        ]
        if let until {
            items.append(URLQueryItem(name: "until", value: String(until)))
        }
        components.queryItems = items
        return try await client.send(
            APIRequest(method: "GET", url: components.url!, accessToken: accessToken)
        )
    }

    public func getUserTimeline(
        username: String,
        limit: Int = 20,
        until: Int64? = nil,
        accessToken: String? = nil
    ) async throws -> [P1TimelineDTO] {
        let trimmed = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, (1...20).contains(limit) else {
            throw Failure.badResponse
        }
        let encoded = BgmWeb.encodePathSegment(trimmed)
        var components = URLComponents(
            string: "\(BangumiSite.nextAPIBaseURL.absoluteString)/p1/users/\(encoded)/timeline"
        )!
        var items = [URLQueryItem(name: "limit", value: String(limit))]
        if let until {
            items.append(URLQueryItem(name: "until", value: String(until)))
        }
        components.queryItems = items
        return try await client.send(
            APIRequest(method: "GET", url: components.url!, accessToken: accessToken)
        )
    }

    public func getReplies(id: Int64, accessToken: String? = nil) async throws -> [P1CommentDTO] {
        try await client.send(
            APIRequest(
                method: "GET",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/timeline/\(id)/replies"),
                accessToken: accessToken
            )
        )
    }

    public func publish(
        content: String,
        turnstileToken: String,
        accessToken: String
    ) async throws -> Int64 {
        guard !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !turnstileToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw Failure.badResponse
        }
        let payload = try bangumiJSONEncoder().encode(
            P1CreateTimelineSayRequestDTO(content: content, turnstileToken: turnstileToken)
        )
        let response: P1CreatedIDDTO = try await client.send(
            APIRequest(
                method: "POST",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/timeline"),
                headers: ["Content-Type": "application/json"],
                body: payload,
                accessToken: accessToken
            )
        )
        return response.id
    }

    public func reply(
        id: Int64,
        content: String,
        replyTo: Int64,
        turnstileToken: String,
        accessToken: String
    ) async throws -> Int64 {
        guard !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              replyTo >= 0,
              !turnstileToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw Failure.badResponse
        }
        let payload = try bangumiJSONEncoder().encode(
            P1CreateTimelineReplyRequestDTO(
                content: content,
                turnstileToken: turnstileToken,
                replyTo: replyTo
            )
        )
        let response: P1CreatedIDDTO = try await client.send(
            APIRequest(
                method: "POST",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/timeline/\(id)/replies"),
                headers: ["Content-Type": "application/json"],
                body: payload,
                accessToken: accessToken
            )
        )
        return response.id
    }

    public func delete(id: Int64, accessToken: String) async throws {
        try await client.sendEmpty(
            APIRequest(
                method: "DELETE",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/timeline/\(id)"),
                accessToken: accessToken
            )
        )
    }

    /// 说说贴贴：`value != nil` 为替换/贴上，`nil` 为取消。
    public func react(id: Int64, value: Int?, accessToken: String) async throws {
        let url = BangumiSite.nextAPIBaseURL.appending(path: "/p1/timeline/\(id)/like")
        if let value {
            let payload = try bangumiJSONEncoder().encode(P1ReactionRequestDTO(value: value))
            try await client.sendEmpty(
                APIRequest(
                    method: "PUT",
                    url: url,
                    headers: ["Content-Type": "application/json"],
                    body: payload,
                    accessToken: accessToken
                )
            )
        } else {
            try await client.sendEmpty(
                APIRequest(method: "DELETE", url: url, accessToken: accessToken)
            )
        }
    }
}
