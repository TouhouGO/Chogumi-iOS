import ChogumiModel
import ChogumiNetwork
import Foundation

/// 条目社区数据仓库（吐槽、讨论版、评论、目录、谁在看、单集讨论）：仅走网络与内存，不落库。
public final class SubjectCommunityRepository: Sendable {
    /// 服务端 `/p1/subjects/{id}/collects` 契约的 `offset` 硬上限（超过即 400）。
    public static let maxCollectsOffset = 500

    private let nextAPI: NextAPI
    private let tokenStore: TokenStore

    public init(nextAPI: NextAPI, tokenStore: TokenStore) {
        self.nextAPI = nextAPI
        self.tokenStore = tokenStore
    }

    /// 条目吐槽（收藏短评）；`type` 非空时只看对应收藏状态。
    public func getComments(
        subjectId: Int,
        type: CollectionType? = nil,
        limit: Int = 20,
        offset: Int = 0
    ) async throws -> PagedResult<CommentThreadBo> {
        try await tokenStore.withSessionToken { session, token in
            let page = try await self.nextAPI.getSubjectComments(
                subjectId: subjectId,
                type: type?.rawValue,
                limit: limit,
                offset: offset,
                accessToken: token
            )
            return page.toPagedResult(offset: offset, limit: limit) {
                $0.toCommentThreadBo(subjectId: subjectId, currentUserId: session.userId)
            }
        }
    }

    /// 条目讨论版话题列表（不含楼层）。
    public func getTopics(
        subjectId: Int,
        limit: Int = 20,
        offset: Int = 0
    ) async throws -> PagedResult<SubjectTopicBo> {
        try await tokenStore.withSessionToken { _, token in
            let page = try await self.nextAPI.getSubjectTopics(
                subjectId: subjectId,
                limit: limit,
                offset: offset,
                accessToken: token
            )
            return page.toPagedResult(offset: offset, limit: limit) { $0.toBo() }
        }
    }

    /// 条目评论（用户日志，limit 上限 20）。
    public func getReviews(
        subjectId: Int,
        limit: Int = 20,
        offset: Int = 0
    ) async throws -> PagedResult<SlimBlogBo> {
        try await tokenStore.withSessionToken { _, token in
            let page = try await self.nextAPI.getSubjectReviews(
                subjectId: subjectId,
                limit: limit,
                offset: offset,
                accessToken: token
            )
            return page.toPagedResult(offset: offset, limit: limit) { $0.toBo() }
        }
    }

    /// 收录该条目的目录列表。
    public func getIndexes(
        subjectId: Int,
        limit: Int = 20,
        offset: Int = 0
    ) async throws -> PagedResult<IndexBo> {
        try await tokenStore.withSessionToken { _, token in
            let page = try await self.nextAPI.getSubjectIndexes(
                subjectId: subjectId,
                limit: limit,
                offset: offset,
                accessToken: token
            )
            return page.toPagedResult(offset: offset, limit: limit) { $0.toBo() }
        }
    }

    /// 条目收藏者（「谁在看」）；`nextOffset` 严格封顶至 `maxCollectsOffset`（500）。
    public func getCollectors(
        subjectId: Int,
        type: CollectionType? = nil,
        limit: Int = 20,
        offset: Int = 0
    ) async throws -> PagedResult<SubjectCollectorBo> {
        try await tokenStore.withSessionToken { _, token in
            let page = try await self.nextAPI.getSubjectCollects(
                subjectId: subjectId,
                type: type?.rawValue,
                limit: limit,
                offset: offset,
                accessToken: token
            )
            let paged = page.toPagedResult(offset: offset, limit: limit) { $0.toBo() }
            let clampedNext = paged.nextOffset.flatMap { $0 <= Self.maxCollectsOffset ? $0 : nil }
            return PagedResult(items: paged.items, total: paged.total, nextOffset: clampedNext)
        }
    }

    /// 作品吐槽贴贴：`value != nil` 替换/贴上，`nil` 取消。
    public func setCommentReaction(
        commentId: Int, value: Int?, expectedSession: AccountSession? = nil
    ) async throws(CancellationError) -> Outcome<Void> {
        try await tokenStore.authenticatedOutcome(expectedSession: expectedSession) { _, token in
            try await outcomeOf {
                try await self.nextAPI.setSubjectCollectReaction(
                    collectId: commentId,
                    value: value,
                    accessToken: token
                )
            }
        }
    }

    /// 单集讨论页头部信息（单集 + 所属作品简要信息）。
    public func getEpisode(episodeId: Int) async throws -> EpisodeThreadBo {
        try await tokenStore.withSessionToken { _, token in
            let dto = try await self.nextAPI.getEpisode(episodeId: episodeId, accessToken: token)
            return EpisodeThreadBo(episode: dto.toEpisodeBo(), subject: dto.subject?.toTopicSubjectBo())
        }
    }

    /// 单集评论全部楼层（不分页）。
    public func getEpisodeComments(episodeId: Int) async throws -> [CommentThreadBo] {
        try await tokenStore.withSessionToken { session, token in
            let dtos = try await self.nextAPI.getEpisodeComments(episodeId: episodeId, accessToken: token)
            return dtos.map { $0.toCommentThreadBo(currentUserId: session.userId) }
        }
    }

    /// 单集评论贴贴：`value != nil` 替换/贴上，`nil` 取消。
    public func setEpisodeCommentReaction(
        commentId: Int, value: Int?, expectedSession: AccountSession? = nil
    ) async throws(CancellationError) -> Outcome<Void> {
        try await tokenStore.authenticatedOutcome(expectedSession: expectedSession) { _, token in
            try await outcomeOf {
                try await self.nextAPI.setEpisodeCommentReaction(
                    commentId: commentId,
                    value: value,
                    accessToken: token
                )
            }
        }
    }
}
