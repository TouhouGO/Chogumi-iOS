import ChogumiModel
import Foundation

/// 评论区所属资源路径（日志、目录、角色、人物、单集共用回复与楼层拉取）。
public enum CommentOwner: String, Sendable, Equatable, Hashable {
    case blog = "blogs"
    case index = "indexes"
    case character = "characters"
    case person = "persons"
    case episode = "episodes"

    public static func of(_ box: CommentBox) -> (owner: CommentOwner, id: Int) {
        switch box {
        case .blog(let blogId): (.blog, blogId)
        case .index(let indexId): (.index, indexId)
        case .mono(let type, let id): (type == .character ? .character : .person, id)
        case .episode(let episodeId): (.episode, episodeId)
        }
    }
}

/// next.bgm.tv（p1）搜索、分类浏览、标签目录、首页聚合、条目详情、社区话题与通知接口客户端。
public final class NextAPI: Sendable {
    public static let subjectRecsLimit = 10

    private let client: APIClient

    public init(client: APIClient) {
        self.client = client
    }

    /// 首页聚合（未登录必须传 `nil` 完全省略 Authorization 头；响应体较大，仅解析进度区块）。
    public func getHome(accessToken: String? = nil) async throws -> P1HomeResponseDTO {
        try await client.send(
            APIRequest(
                method: "GET",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/home"),
                accessToken: accessToken
            )
        )
    }

    /// 好友的条目收藏动态（`subjectType` 必填，匿名返回 401）。
    public func getFriendsSubjectCollections(
        subjectType: Int,
        limit: Int = 10,
        offset: Int = 0,
        accessToken: String? = nil
    ) async throws -> P1PagedDTO<P1FriendSubjectCollectionActivityDTO> {
        try await client.send(
            APIRequest(
                method: "GET",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/me/friends/subject-collections"),
                queryItems: [
                    URLQueryItem(name: "subjectType", value: String(subjectType)),
                    URLQueryItem(name: "limit", value: String(limit)),
                    URLQueryItem(name: "offset", value: String(offset)),
                ],
                accessToken: accessToken
            )
        )
    }

    /// 条目关联：`offprint = false` 仅返回非单行本，`offprint = true` 仅返回单行本（关系 1003），严格互斥。
    public func getSubjectRelations(
        subjectId: Int,
        offprint: Bool,
        limit: Int = 100,
        offset: Int = 0,
        accessToken: String? = nil
    ) async throws -> P1PagedDTO<P1SubjectRelationDTO> {
        try await client.send(
            APIRequest(
                method: "GET",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/subjects/\(subjectId)/relations"),
                queryItems: [
                    URLQueryItem(name: "offprint", value: offprint ? "true" : "false"),
                    URLQueryItem(name: "limit", value: String(limit)),
                    URLQueryItem(name: "offset", value: String(offset)),
                ],
                accessToken: accessToken
            )
        )
    }

    /// 条目角色列表（含中文名、定位与声优，每页上限 100）。
    public func getSubjectCharacters(
        subjectId: Int,
        limit: Int = 100,
        offset: Int = 0,
        accessToken: String? = nil
    ) async throws -> P1PagedDTO<P1SubjectCharacterDTO> {
        try await client.send(
            APIRequest(
                method: "GET",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/subjects/\(subjectId)/characters"),
                queryItems: [
                    URLQueryItem(name: "limit", value: String(limit)),
                    URLQueryItem(name: "offset", value: String(offset)),
                ],
                accessToken: accessToken
            )
        )
    }

    /// 条目推荐（契约 limit 上限 10）。
    public func getSubjectRecs(
        subjectId: Int,
        accessToken: String? = nil
    ) async throws -> P1PagedDTO<P1SubjectRecDTO> {
        try await client.send(
            APIRequest(
                method: "GET",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/subjects/\(subjectId)/recs"),
                queryItems: [
                    URLQueryItem(name: "limit", value: String(Self.subjectRecsLimit)),
                ],
                accessToken: accessToken
            )
        )
    }

    /// 条目收藏者（「谁在看」，契约 offset 上限 500，超过返回 400）。
    public func getSubjectCollects(
        subjectId: Int,
        type: Int? = nil,
        limit: Int = 20,
        offset: Int = 0,
        accessToken: String? = nil
    ) async throws -> P1PagedDTO<P1SubjectCollectDTO> {
        var queryItems: [URLQueryItem] = []
        if let type {
            queryItems.append(URLQueryItem(name: "type", value: String(type)))
        }
        queryItems.append(URLQueryItem(name: "limit", value: String(limit)))
        queryItems.append(URLQueryItem(name: "offset", value: String(offset)))
        return try await client.send(
            APIRequest(
                method: "GET",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/subjects/\(subjectId)/collects"),
                queryItems: queryItems,
                accessToken: accessToken
            )
        )
    }

    /// 条目吐槽（收藏短评，新的在前；可按收藏状态 `type` 筛选）。
    public func getSubjectComments(
        subjectId: Int,
        type: Int? = nil,
        limit: Int = 20,
        offset: Int = 0,
        accessToken: String? = nil
    ) async throws -> P1PagedDTO<P1SubjectInterestCommentDTO> {
        var queryItems: [URLQueryItem] = []
        if let type {
            queryItems.append(URLQueryItem(name: "type", value: String(type)))
        }
        queryItems.append(URLQueryItem(name: "limit", value: String(limit)))
        queryItems.append(URLQueryItem(name: "offset", value: String(offset)))
        return try await client.send(
            APIRequest(
                method: "GET",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/subjects/\(subjectId)/comments"),
                queryItems: queryItems,
                accessToken: accessToken
            )
        )
    }

    /// 条目讨论版话题列表（不含楼层）。
    public func getSubjectTopics(
        subjectId: Int,
        limit: Int = 20,
        offset: Int = 0,
        accessToken: String? = nil
    ) async throws -> P1PagedDTO<P1TopicDTO> {
        try await client.send(
            APIRequest(
                method: "GET",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/subjects/\(subjectId)/topics"),
                queryItems: [
                    URLQueryItem(name: "limit", value: String(limit)),
                    URLQueryItem(name: "offset", value: String(offset)),
                ],
                accessToken: accessToken
            )
        )
    }

    /// 条目评论（用户日志，契约 limit 上限 20）。
    public func getSubjectReviews(
        subjectId: Int,
        limit: Int = 20,
        offset: Int = 0,
        accessToken: String? = nil
    ) async throws -> P1PagedDTO<P1SubjectReviewDTO> {
        try await client.send(
            APIRequest(
                method: "GET",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/subjects/\(subjectId)/reviews"),
                queryItems: [
                    URLQueryItem(name: "limit", value: String(limit)),
                    URLQueryItem(name: "offset", value: String(offset)),
                ],
                accessToken: accessToken
            )
        )
    }

    /// 收录该条目的目录列表。
    public func getSubjectIndexes(
        subjectId: Int,
        limit: Int = 20,
        offset: Int = 0,
        accessToken: String? = nil
    ) async throws -> P1PagedDTO<P1SlimIndexDTO> {
        try await client.send(
            APIRequest(
                method: "GET",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/subjects/\(subjectId)/indexes"),
                queryItems: [
                    URLQueryItem(name: "limit", value: String(limit)),
                    URLQueryItem(name: "offset", value: String(offset)),
                ],
                accessToken: accessToken
            )
        )
    }

    /// 单集信息（含所属作品简要信息，供单集讨论页眉题使用）。
    public func getEpisode(episodeId: Int, accessToken: String? = nil) async throws -> P1EpisodeDTO {
        try await client.send(
            APIRequest(
                method: "GET",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/episodes/\(episodeId)"),
                accessToken: accessToken
            )
        )
    }

    /// 单集评论（一次返回全部楼层，不分页）。
    public func getEpisodeComments(episodeId: Int, accessToken: String? = nil) async throws -> [P1CommentDTO] {
        try await client.send(
            APIRequest(
                method: "GET",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/episodes/\(episodeId)/comments"),
                accessToken: accessToken
            )
        )
    }

    /// 作品吐槽贴贴：`value != nil` 替换/贴上，`nil` 取消。
    public func setSubjectCollectReaction(collectId: Int, value: Int?, accessToken: String) async throws {
        try await setReaction(
            path: "/p1/subjects/-/collects/\(collectId)/like",
            value: value,
            accessToken: accessToken
        )
    }

    /// 单集评论贴贴：`value != nil` 替换/贴上，`nil` 取消。
    public func setEpisodeCommentReaction(commentId: Int, value: Int?, accessToken: String) async throws {
        try await setReaction(
            path: "/p1/episodes/-/comments/\(commentId)/like",
            value: value,
            accessToken: accessToken
        )
    }

    // MARK: - 话题详情、回复、楼层编辑删除与贴贴

    public func getSubjectTopic(topicId: Int, accessToken: String? = nil) async throws -> P1SubjectTopicDTO {
        try await client.send(
            APIRequest(
                method: "GET",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/subjects/-/topics/\(topicId)"),
                accessToken: accessToken
            )
        )
    }

    public func getGroupTopic(topicId: Int, accessToken: String? = nil) async throws -> P1GroupTopicDTO {
        try await client.send(
            APIRequest(
                method: "GET",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/groups/-/topics/\(topicId)"),
                accessToken: accessToken
            )
        )
    }

    public func replySubjectTopic(
        topicId: Int,
        content: String,
        replyTo: Int,
        turnstileToken: String,
        accessToken: String
    ) async throws -> Int {
        try await postReply(
            path: "/p1/subjects/-/topics/\(topicId)/replies",
            content: content,
            replyTo: replyTo,
            turnstileToken: turnstileToken,
            accessToken: accessToken
        )
    }

    public func replyGroupTopic(
        topicId: Int,
        content: String,
        replyTo: Int,
        turnstileToken: String,
        accessToken: String
    ) async throws -> Int {
        try await postReply(
            path: "/p1/groups/-/topics/\(topicId)/replies",
            content: content,
            replyTo: replyTo,
            turnstileToken: turnstileToken,
            accessToken: accessToken
        )
    }

    public func replyComments(
        owner: CommentOwner,
        id: Int,
        content: String,
        replyTo: Int,
        turnstileToken: String,
        accessToken: String
    ) async throws -> Int {
        try await postReply(
            path: "/p1/\(owner.rawValue)/\(id)/comments",
            content: content,
            replyTo: replyTo,
            turnstileToken: turnstileToken,
            accessToken: accessToken
        )
    }

    public func getComments(
        owner: CommentOwner,
        id: Int,
        accessToken: String
    ) async throws -> [P1CommentDTO] {
        try await client.send(
            APIRequest(
                method: "GET",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/\(owner.rawValue)/\(id)/comments"),
                accessToken: accessToken
            )
        )
    }

    public func editSubjectPost(postId: Int, content: String, accessToken: String) async throws {
        try await editPost(path: "/p1/subjects/-/posts/\(postId)", content: content, accessToken: accessToken)
    }

    public func deleteSubjectPost(postId: Int, accessToken: String) async throws {
        try await client.sendEmpty(
            APIRequest(
                method: "DELETE",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/subjects/-/posts/\(postId)"),
                accessToken: accessToken
            )
        )
    }

    public func editGroupPost(postId: Int, content: String, accessToken: String) async throws {
        try await editPost(path: "/p1/groups/-/posts/\(postId)", content: content, accessToken: accessToken)
    }

    public func deleteGroupPost(postId: Int, accessToken: String) async throws {
        try await client.sendEmpty(
            APIRequest(
                method: "DELETE",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/groups/-/posts/\(postId)"),
                accessToken: accessToken
            )
        )
    }

    public func setSubjectPostReaction(postId: Int, value: Int?, accessToken: String) async throws {
        try await setReaction(
            path: "/p1/subjects/-/posts/\(postId)/like",
            value: value,
            accessToken: accessToken
        )
    }

    public func setGroupPostReaction(postId: Int, value: Int?, accessToken: String) async throws {
        try await setReaction(
            path: "/p1/groups/-/posts/\(postId)/like",
            value: value,
            accessToken: accessToken
        )
    }

    // MARK: - 通知

    public func getNotifications(
        unread: Bool? = nil,
        limit: Int = 40,
        accessToken: String? = nil
    ) async throws -> P1PagedDTO<P1NoticeDTO> {
        var queryItems: [URLQueryItem] = []
        if let unread {
            queryItems.append(URLQueryItem(name: "unread", value: unread ? "true" : "false"))
        }
        queryItems.append(URLQueryItem(name: "limit", value: String(limit)))
        return try await client.send(
            APIRequest(
                method: "GET",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/notify"),
                queryItems: queryItems,
                accessToken: accessToken
            )
        )
    }

    public func clearNotifications(
        _ request: P1ClearNotifyRequestDTO = P1ClearNotifyRequestDTO(),
        accessToken: String
    ) async throws {
        let payload = try bangumiJSONEncoder().encode(request)
        try await client.sendEmpty(
            APIRequest(
                method: "POST",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/clear-notify"),
                headers: ["Content-Type": "application/json"],
                body: payload,
                accessToken: accessToken
            )
        )
    }

    private func editPost(path: String, content: String, accessToken: String) async throws {
        guard !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw Failure.badResponse
        }
        let payload = try bangumiJSONEncoder().encode(P1UpdateContentRequestDTO(content: content))
        try await client.sendEmpty(
            APIRequest(
                method: "PUT",
                url: BangumiSite.nextAPIBaseURL.appending(path: path),
                headers: ["Content-Type": "application/json"],
                body: payload,
                accessToken: accessToken
            )
        )
    }

    private func postReply(
        path: String,
        content: String,
        replyTo: Int,
        turnstileToken: String,
        accessToken: String
    ) async throws -> Int {
        guard !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              replyTo >= 0 else {
            throw Failure.badResponse
        }
        let payload = try bangumiJSONEncoder().encode(
            P1CreateTimelineReplyRequestDTO(
                content: content,
                turnstileToken: turnstileToken,
                replyTo: Int64(replyTo)
            )
        )
        let created: P1CreatedIDDTO = try await client.send(
            APIRequest(
                method: "POST",
                url: BangumiSite.nextAPIBaseURL.appending(path: path),
                headers: ["Content-Type": "application/json"],
                body: payload,
                accessToken: accessToken
            )
        )
        return Int(created.id)
    }

    private func setReaction(path: String, value: Int?, accessToken: String) async throws {
        let url = BangumiSite.nextAPIBaseURL.appending(path: path)
        if let value {
            let body = try bangumiJSONEncoder().encode(P1ReactionRequestDTO(value: value))
            try await client.sendEmpty(
                APIRequest(
                    method: "PUT",
                    url: url,
                    headers: ["Content-Type": "application/json"],
                    body: body,
                    accessToken: accessToken
                )
            )
        } else {
            try await client.sendEmpty(
                APIRequest(
                    method: "DELETE",
                    url: url,
                    accessToken: accessToken
                )
            )
        }
    }

    /// 每日放送（星期字符串 `"1"..."7"` -> 条目列表）。
    public func getCalendar(accessToken: String? = nil) async throws -> [String: [P1CalendarItemDTO]] {
        try await client.send(
            APIRequest(
                method: "GET",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/calendar"),
                accessToken: accessToken
            )
        )
    }

    /// 分类与单标签浏览：`tags` 使用同名重复 query 参数，`total` 返回总页数（每页 24 条）。
    public func browseSubjects(
        type: Int,
        sort: String,
        tags: [String] = [],
        year: Int? = nil,
        month: Int? = nil,
        page: Int = 1,
        tagsCat: String? = nil,
        accessToken: String? = nil
    ) async throws -> P1PagedDTO<P1SlimSubjectDTO> {
        var queryItems: [URLQueryItem] = [
            URLQueryItem(name: "type", value: String(type)),
            URLQueryItem(name: "sort", value: sort),
        ]
        if let tagsCat {
            queryItems.append(URLQueryItem(name: "tagsCat", value: tagsCat))
        }
        for tag in tags {
            queryItems.append(URLQueryItem(name: "tags", value: tag))
        }
        if let year {
            queryItems.append(URLQueryItem(name: "year", value: String(year)))
        }
        if let month {
            queryItems.append(URLQueryItem(name: "month", value: String(month)))
        }
        queryItems.append(URLQueryItem(name: "page", value: String(page)))

        return try await client.send(
            APIRequest(
                method: "GET",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/subjects"),
                queryItems: queryItems,
                accessToken: accessToken
            )
        )
    }

    /// 无时间条件条目搜索（p1 `/p1/search/subjects`，单页最多 100 条，回短行）。
    public func searchSubjects(
        _ request: P1SearchSubjectRequestDTO,
        limit: Int,
        offset: Int,
        accessToken: String? = nil
    ) async throws -> P1PagedDTO<P1SlimSubjectDTO> {
        try await postSearch(path: "/p1/search/subjects", request: request, limit: limit, offset: offset, accessToken: accessToken)
    }

    public func searchCharacters(
        _ request: P1SearchCharacterRequestDTO,
        limit: Int,
        offset: Int,
        accessToken: String? = nil
    ) async throws -> P1PagedDTO<P1SlimCharacterDTO> {
        try await postSearch(path: "/p1/search/characters", request: request, limit: limit, offset: offset, accessToken: accessToken)
    }

    public func searchPersons(
        _ request: P1SearchPersonRequestDTO,
        limit: Int,
        offset: Int,
        accessToken: String? = nil
    ) async throws -> P1PagedDTO<P1SlimPersonDTO> {
        try await postSearch(path: "/p1/search/persons", request: request, limit: limit, offset: offset, accessToken: accessToken)
    }

    /// 频道热门标签目录（按使用次数倒序，恒为匿名请求）。
    public func channelTags(
        type: Int,
        limit: Int = 100,
        offset: Int = 0
    ) async throws -> P1PagedDTO<P1SubjectTagDTO> {
        try await client.send(
            APIRequest(
                method: "GET",
                url: BangumiSite.nextAPIBaseURL.appending(path: "/p1/channels/\(type)/tags"),
                queryItems: [
                    URLQueryItem(name: "limit", value: String(limit)),
                    URLQueryItem(name: "offset", value: String(offset)),
                ],
                accessToken: nil
            )
        )
    }

    private func postSearch<Body: Encodable, Response: Decodable & Sendable>(
        path: String,
        request: Body,
        limit: Int,
        offset: Int,
        accessToken: String?
    ) async throws -> Response {
        let body = try bangumiJSONEncoder().encode(request)
        return try await client.send(
            APIRequest(
                method: "POST",
                url: BangumiSite.nextAPIBaseURL.appending(path: path),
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
