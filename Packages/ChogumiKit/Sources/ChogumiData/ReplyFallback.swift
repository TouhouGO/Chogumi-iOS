import ChogumiModel
import ChogumiNetwork
import Foundation

/// 回帖容灾所需的最小楼层摘要（ID、作者、所在主楼 ID、服务端原始正文）。
public struct ReplyFloor: Sendable, Equatable, Hashable {
    public let id: Int
    public let creatorId: Int
    public let parentId: Int
    public let content: String

    public init(id: Int, creatorId: Int, parentId: Int, content: String) {
        self.id = id
        self.creatorId = creatorId
        self.parentId = parentId
        self.content = content
    }
}

public extension Array where Element == P1ReplyDTO {
    func toReplyFloors() -> [ReplyFloor] {
        flatMap { main in
            [ReplyFloor(id: main.id, creatorId: main.creatorID, parentId: 0, content: main.content)]
                + main.replies.map { ReplyFloor(id: $0.id, creatorId: $0.creatorID, parentId: main.id, content: $0.content) }
        }
    }
}

public extension Array where Element == P1CommentDTO {
    func toCommentFloors() -> [ReplyFloor] {
        flatMap { main in
            let mainId = Int(main.id)
            return [ReplyFloor(id: mainId, creatorId: main.creatorID, parentId: 0, content: main.content)]
                + main.replies.map { ReplyFloor(id: Int($0.id), creatorId: $0.creatorID, parentId: mainId, content: $0.content) }
        }
    }
}

/// 带 5xx 网页回退的统一回帖容灾（话题与对象评论区共用）：
///
/// 1. 仅当当前账号本地存有网页会话时才在发送前拉取楼层基线；
/// 2. 开放接口返回 5xx 时，先重读楼层查重——若接口实际已写入（存在基线外、本人、同父楼、同正文的新楼层），直接返回该楼 ID 不重复发送；
/// 3. 否则通过网页会话提交同一正文（楼中楼自动补齐主楼 `postId` 与作者 `userId`），再重读楼层确认新楼 ID；
/// 4. 网页提交或回读未确认时经 `onWebIfServerError` 归为 `.rejected(.replyUnavailable)`（掉会话/换号/断网/超时等原样透传）。
public func replyWithWebFallback(
    webSessions: WebSessionRepository,
    session: AccountSession,
    pageURL: URL,
    content: String,
    replyTo: Int,
    floors: @escaping @Sendable () async throws -> [ReplyFloor],
    send: @escaping @Sendable () async throws -> Int
) async throws(CancellationError) -> Outcome<Int> {
    let currentUserId = session.userId
    let hasWebSession: Bool
    if currentUserId != nil {
        hasWebSession = try await outcomeOf {
            try await webSessions.available(knownSession: session)
        }.valueOrNil ?? false
    } else {
        hasWebSession = false
    }
    let baseline: [ReplyFloor]?
    if hasWebSession {
        baseline = try await outcomeOf { try await floors() }.valueOrNil
    } else {
        baseline = nil
    }

    let sent = try await outcomeOf { try await send() }
    guard let me = currentUserId, let baseline else {
        return sent
    }

    return try await sent.onWebIfServerError(reason: .replyUnavailable) {
        let known = Set(baseline.map(\.id))
        let afterAPI = try await floors()
        if let alreadyWritten = newestMatchingFloorId(
            in: afterAPI,
            me: me,
            replyTo: replyTo,
            known: known,
            submitted: content
        ) {
            return alreadyWritten
        }

        let parent: WebReplyParent?
        if replyTo == 0 {
            parent = nil
        } else {
            guard let main = afterAPI.first(where: { $0.id == replyTo && $0.parentId == 0 }) else {
                throw Failure.badResponse
            }
            parent = WebReplyParent(postId: main.id, userId: main.creatorId)
        }

        try await webSessions.reply(
            knownSession: session,
            pageURL: pageURL,
            content: content,
            parent: parent
        )
        let afterWeb = try await floors()
        let allPrevious = known.union(afterAPI.map(\.id))
        guard let createdId = newestMatchingFloorId(
            in: afterWeb,
            me: me,
            replyTo: replyTo,
            known: allPrevious,
            submitted: content
        ) else {
            throw Failure.badResponse
        }
        return createdId
    }
}

private func newestMatchingFloorId(
    in floors: [ReplyFloor],
    me: Int,
    replyTo: Int,
    known: Set<Int>,
    submitted: String
) -> Int? {
    floors
        .filter { floor in
            floor.creatorId == me &&
            floor.parentId == replyTo &&
            !known.contains(floor.id) &&
            isSameReplyText(floor.content, submitted: submitted)
        }
        .map(\.id)
        .max()
}

private func isSameReplyText(_ serverText: String, submitted: String) -> Bool {
    let wanted = normalizeReplyText(submitted)
    if normalizeReplyText(serverText) == wanted {
        return true
    }
    return normalizeReplyText(WebHTMLParser.unescapeHTMLEntities(serverText)) == wanted
}

private func normalizeReplyText(_ text: String) -> String {
    text.replacing("\r\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
}
