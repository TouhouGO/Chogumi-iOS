import ChogumiModel
import ChogumiNetwork
import Foundation

/// 话题详情与楼层写操作仓库（作品讨论版与小组话题统一抽象，纯网络不落库）。
public final class TopicRepository: Sendable {
    private let nextAPI: NextAPI
    private let tokenStore: TokenStore
    private let webSessions: WebSessionRepository

    public init(
        nextAPI: NextAPI,
        tokenStore: TokenStore,
        webSessions: WebSessionRepository
    ) {
        self.nextAPI = nextAPI
        self.tokenStore = tokenStore
        self.webSessions = webSessions
    }

    public func getTopic(type: TopicType, topicId: Int) async throws(CancellationError) -> Outcome<TopicDetailBo> {
        try await outcomeOf {
            try await self.tokenStore.withSessionToken { session, token in
                switch type {
                case .subject:
                    try await self.nextAPI.getSubjectTopic(topicId: topicId, accessToken: token)
                        .toDetailBo(currentUserId: session.userId)
                case .group:
                    try await self.nextAPI.getGroupTopic(topicId: topicId, accessToken: token)
                        .toDetailBo(currentUserId: session.userId)
                }
            }
        }
    }

    /// 楼层贴贴（主楼与楼中楼）：`value != nil` 为贴/替换，`nil` 为取消。
    public func setPostReaction(
        type: TopicType,
        postId: Int,
        value: Int?,
        expectedSession: AccountSession? = nil
    ) async throws(CancellationError) -> Outcome<Void> {
        try await tokenStore.authenticatedOutcome(expectedSession: expectedSession) { _, token in
            try await outcomeOf {
                switch type {
                case .subject:
                    try await self.nextAPI.setSubjectPostReaction(postId: postId, value: value, accessToken: token)
                case .group:
                    try await self.nextAPI.setGroupPostReaction(postId: postId, value: value, accessToken: token)
                }
            }
        }
    }

    /// 回复话题（`replyTo == 0` 新开一层，否则归属该主楼 ID）；
    /// 403 映射为 `.postingNotAllowed`，5xx 走 `replyWithWebFallback` 网页补偿并查重确认。
    public func reply(
        type: TopicType,
        topicId: Int,
        content: String,
        replyTo: Int,
        turnstileToken: String,
        expectedSession: AccountSession? = nil
    ) async throws(CancellationError) -> Outcome<Int> {
        let result: Outcome<Int> = try await tokenStore.authenticatedOutcome(expectedSession: expectedSession) { session, token in
            guard let pageURL = URL(string: BgmWeb.topicURL(type: type, id: topicId)) else {
                return .failed(.badResponse)
            }
            return try await replyWithWebFallback(
                webSessions: self.webSessions,
                session: session,
                pageURL: pageURL,
                content: content,
                replyTo: replyTo,
                floors: {
                    switch type {
                    case .subject:
                        try await self.nextAPI.getSubjectTopic(topicId: topicId, accessToken: token).replies.toReplyFloors()
                    case .group:
                        try await self.nextAPI.getGroupTopic(topicId: topicId, accessToken: token).replies.toReplyFloors()
                    }
                },
                send: {
                    try await self.tokenStore.requireCurrent(session)
                    switch type {
                    case .subject:
                        return try await self.nextAPI.replySubjectTopic(
                            topicId: topicId,
                            content: content,
                            replyTo: replyTo,
                            turnstileToken: turnstileToken,
                            accessToken: token
                        )
                    case .group:
                        return try await self.nextAPI.replyGroupTopic(
                            topicId: topicId,
                            content: content,
                            replyTo: replyTo,
                            turnstileToken: turnstileToken,
                            accessToken: token
                        )
                    }
                }
            )
        }
        return result.forbiddenAs(.postingNotAllowed)
    }

    /// 编辑自己的一层楼（403 映射为 `.editNotAllowed`）。
    public func editPost(
        type: TopicType,
        postId: Int,
        content: String,
        expectedSession: AccountSession? = nil
    ) async throws(CancellationError) -> Outcome<Void> {
        let result = try await tokenStore.authenticatedOutcome(expectedSession: expectedSession) { _, token in
            try await outcomeOf {
                switch type {
                case .subject:
                    try await self.nextAPI.editSubjectPost(postId: postId, content: content, accessToken: token)
                case .group:
                    try await self.nextAPI.editGroupPost(postId: postId, content: content, accessToken: token)
                }
            }
        }
        return result.forbiddenAs(.editNotAllowed)
    }

    /// 删除自己的一层楼。
    public func deletePost(
        type: TopicType, postId: Int, expectedSession: AccountSession? = nil
    ) async throws(CancellationError) -> Outcome<Void> {
        try await tokenStore.authenticatedOutcome(expectedSession: expectedSession) { _, token in
            try await outcomeOf {
                switch type {
                case .subject:
                    try await self.nextAPI.deleteSubjectPost(postId: postId, accessToken: token)
                case .group:
                    try await self.nextAPI.deleteGroupPost(postId: postId, accessToken: token)
                }
            }
        }
    }
}
