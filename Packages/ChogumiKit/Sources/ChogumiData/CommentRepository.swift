import ChogumiModel
import ChogumiNetwork
import Foundation

/// 对象评论区写操作仓库（日志、目录留言，角色/人物吐槽箱，单集评论）：统一回复、5xx 网页回退与草稿键映射。
public final class CommentRepository: Sendable {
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

    /// 在指定评论区发新评论或回复主楼（`replyTo == 0` 新开一层）；
    /// 403 映射为 `.postingNotAllowed`，5xx 走 `replyWithWebFallback` 网页补偿并查重确认。
    public func reply(
        box: CommentBox,
        content: String,
        replyTo: Int,
        turnstileToken: String,
        expectedSession: AccountSession? = nil
    ) async throws(CancellationError) -> Outcome<Int> {
        let (owner, targetId) = CommentOwner.of(box)
        let pageURL = BgmWeb.commentsPageURL(for: box)
        let result = try await tokenStore.authenticatedOutcome(expectedSession: expectedSession) { session, token in
            try await replyWithWebFallback(
                webSessions: self.webSessions,
                session: session,
                pageURL: pageURL,
                content: content,
                replyTo: replyTo,
                floors: {
                    try await self.nextAPI.getComments(owner: owner, id: targetId, accessToken: token).toCommentFloors()
                },
                send: {
                    try await self.tokenStore.requireCurrent(session)
                    return try await self.nextAPI.replyComments(
                        owner: owner,
                        id: targetId,
                        content: content,
                        replyTo: replyTo,
                        turnstileToken: turnstileToken,
                        accessToken: token
                    )
                }
            )
        }
        return result.forbiddenAs(.postingNotAllowed)
    }

    /// 对象评论区草稿在 `PostDraftKind.commentReply` 下的唯一存储键。
    public static func draftKey(box: CommentBox, postId: Int) -> String {
        let (owner, targetId) = CommentOwner.of(box)
        return "\(owner.rawValue)/\(targetId)/\(postId)"
    }
}
