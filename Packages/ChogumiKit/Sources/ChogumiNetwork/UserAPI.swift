import ChogumiModel
import Foundation

/// 用户资料、社交关系、黑名单、举报与日志开放接口。
public final class UserAPI: Sendable {
    private let client: APIClient

    public init(client: APIClient) {
        self.client = client
    }

    /// 当前登录用户基础资料（`GET /v0/me`，需显式绑定会话令牌）。
    public func getMe(accessToken: String?) async throws -> MeDTO {
        try await client.send(
            APIRequest(
                method: "GET",
                url: BangumiSite.apiV0BaseURL.appending(path: "/v0/me"),
                accessToken: accessToken
            )
        )
    }

    /// 按用户名或数字 ID 查 v0 用户基础资料（`GET /v0/users/{username}`）。
    public func getUser(username: String, accessToken: String?) async throws -> MeDTO {
        let encoded = BgmWeb.encodePathSegment(username)
        let url = URL(string: "\(BangumiSite.apiV0BaseURL.absoluteString)/v0/users/\(encoded)")!
        return try await client.send(
            APIRequest(method: "GET", url: url, accessToken: accessToken)
        )
    }

    /// p1 用户完整资料与统计（`GET /p1/users/{username}`，匿名可读）。
    public func getP1User(username: String, accessToken: String? = nil) async throws -> P1FullUserDTO {
        let encoded = BgmWeb.encodePathSegment(username)
        let url = URL(string: "\(BangumiSite.nextAPIBaseURL.absoluteString)/p1/users/\(encoded)")!
        return try await client.send(
            APIRequest(method: "GET", url: url, accessToken: accessToken)
        )
    }

    // MARK: - 个人主页分页内容

    /// 该用户单向关注的人（`GET /p1/users/{username}/friends`）。
    public func getFriends(
        username: String,
        limit: Int = 50,
        offset: Int = 0,
        accessToken: String? = nil
    ) async throws -> P1PagedDTO<P1SlimUserDTO> {
        try await pagedUserResource(
            username: username,
            suffix: "friends",
            limit: limit,
            offset: offset,
            accessToken: accessToken
        )
    }

    /// 关注该用户的人（`GET /p1/users/{username}/followers`）。
    public func getFollowers(
        username: String,
        limit: Int = 50,
        offset: Int = 0,
        accessToken: String? = nil
    ) async throws -> P1PagedDTO<P1SlimUserDTO> {
        try await pagedUserResource(
            username: username,
            suffix: "followers",
            limit: limit,
            offset: offset,
            accessToken: accessToken
        )
    }

    public func getCharacterCollections(
        username: String,
        limit: Int = 50,
        offset: Int = 0,
        accessToken: String? = nil
    ) async throws -> P1PagedDTO<P1SlimCharacterDTO> {
        try await pagedUserResource(
            username: username,
            suffix: "collections/characters",
            limit: limit,
            offset: offset,
            accessToken: accessToken
        )
    }

    public func getPersonCollections(
        username: String,
        limit: Int = 50,
        offset: Int = 0,
        accessToken: String? = nil
    ) async throws -> P1PagedDTO<P1SlimPersonDTO> {
        try await pagedUserResource(
            username: username,
            suffix: "collections/persons",
            limit: limit,
            offset: offset,
            accessToken: accessToken
        )
    }

    public func getIndexCollections(
        username: String,
        limit: Int = 50,
        offset: Int = 0,
        accessToken: String? = nil
    ) async throws -> P1PagedDTO<P1SlimIndexDTO> {
        try await pagedUserResource(
            username: username,
            suffix: "collections/indexes",
            limit: limit,
            offset: offset,
            accessToken: accessToken
        )
    }

    public func getUserBlogs(
        username: String,
        limit: Int = 50,
        offset: Int = 0,
        accessToken: String? = nil
    ) async throws -> P1PagedDTO<P1SlimBlogEntryDTO> {
        try await pagedUserResource(
            username: username,
            suffix: "blogs",
            limit: limit,
            offset: offset,
            accessToken: accessToken
        )
    }

    public func getUserIndexes(
        username: String,
        limit: Int = 50,
        offset: Int = 0,
        accessToken: String? = nil
    ) async throws -> P1PagedDTO<P1SlimIndexDTO> {
        try await pagedUserResource(
            username: username,
            suffix: "indexes",
            limit: limit,
            offset: offset,
            accessToken: accessToken
        )
    }

    // MARK: - 日志详情与留言

    public func getBlogEntry(entryId: Int, accessToken: String? = nil) async throws -> P1BlogEntryDTO {
        try await client.send(
            APIRequest(
                method: "GET",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/blogs/\(entryId)"),
                accessToken: accessToken
            )
        )
    }

    public func getBlogSubjects(entryId: Int, accessToken: String? = nil) async throws -> [P1SlimSubjectDTO] {
        try await client.send(
            APIRequest(
                method: "GET",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/blogs/\(entryId)/subjects"),
                accessToken: accessToken
            )
        )
    }

    public func getBlogComments(entryId: Int, accessToken: String? = nil) async throws -> [P1CommentDTO] {
        try await client.send(
            APIRequest(
                method: "GET",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/blogs/\(entryId)/comments"),
                accessToken: accessToken
            )
        )
    }

    // MARK: - 社交写操作与黑名单

    /// 加好友（单向关注，`PUT /p1/friends/{username}`，服务端幂等）。
    public func addFriend(username: String, accessToken: String) async throws {
        let encoded = BgmWeb.encodePathSegment(username)
        let url = URL(string: "\(BangumiSite.nextAPIBaseURL.absoluteString)/p1/friends/\(encoded)")!
        try await client.sendEmpty(
            APIRequest(method: "PUT", url: url, accessToken: accessToken)
        )
    }

    /// 取消关注（`DELETE /p1/friends/{username}`；服务端 5xx 时由仓库改走网页会话补偿）。
    public func removeFriend(username: String, accessToken: String) async throws {
        let encoded = BgmWeb.encodePathSegment(username)
        let url = URL(string: "\(BangumiSite.nextAPIBaseURL.absoluteString)/p1/friends/\(encoded)")!
        try await client.sendEmpty(
            APIRequest(method: "DELETE", url: url, accessToken: accessToken)
        )
    }

    /// 当前账号绝交名单（`GET /p1/blocklist`）。
    public func getBlocklist(accessToken: String) async throws -> P1BlockListDTO {
        try await client.send(
            APIRequest(
                method: "GET",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/blocklist"),
                accessToken: accessToken
            )
        )
    }

    /// 绝交用户（`PUT /p1/blocklist/{username}`），返回完整绝交 UID 数组。
    public func addUserToBlocklist(username: String, accessToken: String) async throws -> P1BlockListDTO {
        let encoded = BgmWeb.encodePathSegment(username)
        let url = URL(string: "\(BangumiSite.nextAPIBaseURL.absoluteString)/p1/blocklist/\(encoded)")!
        return try await client.send(
            APIRequest(method: "PUT", url: url, accessToken: accessToken)
        )
    }

    /// 取消绝交（`DELETE /p1/blocklist/{username}`），返回完整绝交 UID 数组。
    public func removeUserFromBlocklist(username: String, accessToken: String) async throws -> P1BlockListDTO {
        let encoded = BgmWeb.encodePathSegment(username)
        let url = URL(string: "\(BangumiSite.nextAPIBaseURL.absoluteString)/p1/blocklist/\(encoded)")!
        return try await client.send(
            APIRequest(method: "DELETE", url: url, accessToken: accessToken)
        )
    }

    /// 举报用户或内容（`POST /p1/report`；重复举报服务端回 409）。
    public func createReport(_ body: P1CreateReportRequestDTO, accessToken: String) async throws -> P1MessageDTO {
        let payload = try bangumiJSONEncoder().encode(body)
        return try await client.send(
            APIRequest(
                method: "POST",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/report"),
                headers: ["Content-Type": "application/json"],
                body: payload,
                accessToken: accessToken
            )
        )
    }

    // MARK: - Private

    private func pagedUserResource<Item: Decodable & Sendable>(
        username: String,
        suffix: String,
        limit: Int,
        offset: Int,
        accessToken: String?
    ) async throws -> P1PagedDTO<Item> {
        let encoded = BgmWeb.encodePathSegment(username)
        var components = URLComponents(
            string: "\(BangumiSite.nextAPIBaseURL.absoluteString)/p1/users/\(encoded)/\(suffix)"
        )!
        components.queryItems = [
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "offset", value: String(offset)),
        ]
        return try await client.send(
            APIRequest(method: "GET", url: components.url!, accessToken: accessToken)
        )
    }
}
