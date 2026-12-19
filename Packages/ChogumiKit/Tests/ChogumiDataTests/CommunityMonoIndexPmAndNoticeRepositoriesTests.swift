@testable import ChogumiData
import ChogumiModel
import ChogumiNetwork
import Foundation
import Synchronization
import XCTest

private final class Batch3BClock: AppClock {
    private let now: Mutex<Int64>
    init(_ initial: Int64) { self.now = Mutex(initial) }
    func nowMillis() -> Int64 { now.withLock { $0 } }
    func advance(by delta: Int64) { now.withLock { $0 += delta } }
}

private final class Batch3BDataStubTransport: HTTPTransport {
    private let handler: @Sendable (URLRequest, Bool) async throws -> (Data, HTTPURLResponse)

    init(_ handler: @escaping @Sendable (URLRequest, Bool) async throws -> (Data, HTTPURLResponse)) {
        self.handler = handler
    }

    func perform(_ request: URLRequest, followRedirects: Bool) async throws -> (Data, HTTPURLResponse) {
        try await handler(request, followRedirects)
    }

    static func response(
        _ request: URLRequest,
        status: Int = 200,
        headers: [String: String] = [:]
    ) -> HTTPURLResponse {
        HTTPURLResponse(
            url: request.url ?? URL(string: "https://bgm.tv")!,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: headers
        )!
    }
}

private struct Batch3BPassthroughCipher: CookieCipher {
    func seal(_ plaintext: String) -> String? { "sealed:\(plaintext)" }
    func open(_ sealed: String) -> String? {
        sealed.hasPrefix("sealed:") ? String(sealed.dropFirst("sealed:".count)) : nil
    }
}

private final class ToggleableNsfwController: NsfwControlling {
    private let allow: Mutex<Bool>
    init(_ initial: Bool) { self.allow = Mutex(initial) }
    func set(_ value: Bool) { allow.withLock { $0 = value } }
    func showNsfw(for session: AccountSession) async -> Bool { allow.withLock { $0 } }
}

final class CommunityMonoIndexPmAndNoticeRepositoriesTests: XCTestCase {
    private static let privacyAccountHTML = """
    <html><script>var CHOBITS_UID = 7;</script><input type="hidden" name="formhash" value="fh7"></html>
    """

    func testCancelledMarkReconcilesAndAllowsSameTargetRetry() async throws {
        let db = try CacheDatabase(location: .inMemory)
        let tokens = TokenStore(backend: InMemoryTokenStorageBackend(
            initial: StoredTokenSnapshot(generation: 1, accessToken: "tok", userId: 7, username: "u7")
        ))
        let writes = Mutex(0)
        let reads = Mutex(0)
        let transport = Batch3BDataStubTransport { request, _ in
            if request.httpMethod == "PATCH" {
                writes.withLock { $0 += 1 }
                throw CancellationError()
            }
            let read = reads.withLock { $0 += 1; return $0 }
            if read == 1 { throw CancellationError() }
            let type = read == 2 ? 1 : 3
            let body = #"{"subject_id":42,"subject_type":2,"type":\#(type)}"#
            return (Data(body.utf8), Batch3BDataStubTransport.response(request))
        }
        let api = APIClient(transport: transport, userAgent: "Chogumi/test")
        let collections = CollectionStore(
            collectionAPI: CollectionAPI(client: api), subjectAPI: SubjectAPI(client: api),
            database: db, tokenStore: tokens,
            webSessions: WebSessionRepository(tokenStore: tokens, cipher: Batch3BPassthroughCipher(), api: WebSessionAPI(transport: transport))
        )
        let watch = WatchStateStore(collectionAPI: CollectionAPI(client: api), database: db, tokenStore: tokens)
        let episodes = SubjectEpisodesRepository(subjectAPI: SubjectAPI(client: api), database: db, tokenStore: tokens)
        try await db.upsertUserCollection(UserCollectionRecord(accountId: 7, subjectId: 42, subjectType: 2, type: 1))
        let coordinator = CollectionMarkCoordinator(
            collectionStore: collections, tokenStore: tokens,
            progressOrchestrator: ProgressOrchestrator(episodesRepository: episodes, watchStateStore: watch),
            awaitCommit: { _ in }
        )
        let session = try await tokens.requireSession()
        // 依次模拟回读也取消、服务端未收到修改、服务端已落库。
        for attempt in 1...3 {
            coordinator.mark(origin: MarkOrigin(), subjectId: 42, type: .doing, expectedSession: session)
            let expected: CollectionType = attempt < 3 ? .wish : .doing
            let deadline = ContinuousClock.now + .seconds(2)
            while ContinuousClock.now < deadline {
                let marks = await coordinator.currentMarks()
                let row = try await db.userCollection(accountId: 7, subjectId: 42)
                if reads.withLock({ $0 }) == attempt, marks.types[42] == expected, row?.type == expected.rawValue { break }
                await Task.yield()
            }
            let marks = await coordinator.currentMarks()
            let row = try await db.userCollection(accountId: 7, subjectId: 42)
            XCTAssertEqual(writes.withLock { $0 }, attempt)
            XCTAssertEqual(reads.withLock { $0 }, attempt)
            XCTAssertEqual(marks.types[42], expected)
            XCTAssertEqual(row?.type, expected.rawValue)
        }
    }

    // MARK: - CommunityRepository & k-way mergeNewest

    func testCommunityMergeNewestPartialFailureDedupAndSessionChangedAbort() async throws {
        let g1 = GroupSummaryBo(name: "g1", title: "G1")
        let g2 = GroupSummaryBo(name: "g2", title: "G2")
        let g3 = GroupSummaryBo(name: "g3", title: "G3")

        let runs = [
            GroupTopicRun(group: g1, buffered: [], nextOffset: 0),
            GroupTopicRun(group: g2, buffered: [], nextOffset: 0),
            GroupTopicRun(group: g3, buffered: [], nextOffset: 0),
        ]

        // g1 返回两条（含与后续重复 key），g2 失败不拖垮整页并保留 nextOffset=0，g3 返回最新一条
        let merged = try await mergeNewestGroupTopics(runs: runs, size: 3) { group, offset in
            switch group.name {
            case "g1":
                if offset == 0 {
                    return .success((
                        items: [
                            CommunityTopicBo(key: "group:20", webURL: "https://bgm.tv/group/topic/20", title: "T20", source: .group(g1), updatedAtMillis: 200),
                            CommunityTopicBo(key: "group:10", webURL: "https://bgm.tv/group/topic/10", title: "T10", source: .group(g1), updatedAtMillis: 100),
                        ],
                        nextOffset: 2
                    ))
                }
                return .success((
                    items: [
                        CommunityTopicBo(key: "group:20", webURL: "https://bgm.tv/group/topic/20", title: "T20 dup", source: .group(g1), updatedAtMillis: 90),
                    ],
                    nextOffset: nil
                ))
            case "g2":
                return .failed(.timeout)
            case "g3":
                return .success((
                    items: [
                        CommunityTopicBo(key: "group:30", webURL: "https://bgm.tv/group/topic/30", title: "T30", source: .group(g3), updatedAtMillis: 300),
                    ],
                    nextOffset: nil
                ))
            default:
                return .success((items: [], nextOffset: nil))
            }
        }

        XCTAssertEqual(merged.items.map(\.key), ["group:30", "group:20", "group:10"])
        XCTAssertEqual(merged.failedRuns, 1)
        XCTAssertEqual(merged.runs.first(where: { $0.group.name == "g2" })?.nextOffset, 0, "失败路必须保留原 nextOffset")

        // 遇 SessionChanged 立即中止向上抛出
        do {
            _ = try await mergeNewestGroupTopics(runs: runs, size: 3) { group, _ in
                group.name == "g2" ? .failed(.sessionChanged) : .success((items: [], nextOffset: nil))
            }
            XCTFail("Expected Failure.sessionChanged")
        } catch let failure as Failure {
            XCTAssertEqual(failure, .sessionChanged)
        }

        // 全路失败且无结果抛出首个失败
        do {
            _ = try await mergeNewestGroupTopics(runs: [GroupTopicRun(group: g1, nextOffset: 0)], size: 3) { _, _ in
                .failed(.offline)
            }
            XCTFail("Expected Failure.offline")
        } catch let failure as Failure {
            XCTAssertEqual(failure, .offline)
        }
    }

    func testCommunityGroupFeedNeverCallsStaleJoinedEndpointAndGroupSetJoinedWorks() async throws {
        let db = try CacheDatabase(location: .inMemory)
        let calledModeJoinedTopics = Mutex(false)
        let groupJoinedOnServer = Mutex(false)
        let joinLinkFollowed = Mutex(false)

        let transport = Batch3BDataStubTransport { request, _ in
            let path = request.url?.path ?? ""
            let query = request.url?.query ?? ""
            if path == "/p1/groups/-/topics" {
                if query.contains("mode=joined") {
                    calledModeJoinedTopics.withLock { $0 = true }
                }
                return (Data(#"{"data":[],"total":0}"#.utf8), Batch3BDataStubTransport.response(request, status: 200))
            }
            if path == "/p1/groups" && query.contains("mode=joined") {
                let body = #"{"data":[{"id":1,"name":"dev","title":"Dev &amp; Ops","icon":{"large":"https://img/g.jpg","medium":"","small":""},"members":10}],"total":1}"#
                return (Data(body.utf8), Batch3BDataStubTransport.response(request, status: 200))
            }
            if path == "/p1/groups/dev/topics" {
                let body = #"{"data":[{"id":55,"title":"新帖 &amp; 1","creatorID":7,"replyCount":3,"createdAt":1700000000,"updatedAt":1700000500}],"total":1}"#
                return (Data(body.utf8), Batch3BDataStubTransport.response(request, status: 200))
            }
            if path == "/p1/groups/dev" {
                let membership = groupJoinedOnServer.withLock({ $0 }) ? #","membership":{"uid":7,"role":0,"joinedAt":1700000000}"# : ""
                let body = #"{"id":1,"name":"dev","title":"Dev","topics":1,"members":10\#(membership)}"#
                return (Data(body.utf8), Batch3BDataStubTransport.response(request, status: 200))
            }
            if path == "/settings/privacy" {
                return (Data(Self.privacyAccountHTML.utf8), Batch3BDataStubTransport.response(request, status: 200))
            }
            if path == "/group/dev" {
                let html = #"<a href="/group/dev/join?gh=fh7">加入小组</a>"#
                return (Data(html.utf8), Batch3BDataStubTransport.response(request, status: 200))
            }
            if path == "/group/dev/join" {
                joinLinkFollowed.withLock { $0 = true }
                groupJoinedOnServer.withLock { $0 = true }
                return (Data("ok".utf8), Batch3BDataStubTransport.response(request, status: 302))
            }
            return (Data(), Batch3BDataStubTransport.response(request, status: 404))
        }

        let tokenStore = TokenStore(
            backend: InMemoryTokenStorageBackend(
                initial: StoredTokenSnapshot(
                    generation: 1,
                    accessToken: "tok7",
                    userId: 7,
                    username: "u7",
                    sealedWebCookie: "sealed:chii_auth=c7"
                )
            )
        )
        let api = CommunityAPI(client: APIClient(transport: transport, userAgent: "Chogumi/test"))
        let webSessions = WebSessionRepository(
            tokenStore: tokenStore,
            cipher: Batch3BPassthroughCipher(),
            api: WebSessionAPI(transport: transport)
        )
        let groupRepo = GroupRepository(communityAPI: api, tokenStore: tokenStore, database: db, webSessions: webSessions)
        let communityRepo = CommunityRepository(communityAPI: api, tokenStore: tokenStore, groupRepository: groupRepo)

        let feedOutcome = try await communityRepo.getGroupFeed(scope: nil)
        guard case .success(let feed) = feedOutcome else { return XCTFail("Expected feed success, got \(feedOutcome)") }
        XCTAssertFalse(calledModeJoinedTopics.withLock { $0 }, "我加入的小组新帖绝不调用服务端缓存滞后的 mode=joined")
        XCTAssertEqual(feed.scope, .joined)
        XCTAssertEqual(feed.items.first?.title, "新帖 & 1")
        XCTAssertEqual(groupOf(feed.items[0])?.title, "Dev & Ops")

        // 网页加入小组 + 回读接口确认 membership.role >= 0
        let joinOutcome = try await groupRepo.setJoined(name: "dev", joined: true)
        guard case .success(let joinedGroup) = joinOutcome else { return XCTFail("Expected join success, got \(joinOutcome)") }
        XCTAssertTrue(joinLinkFollowed.withLock { $0 })
        XCTAssertTrue(joinedGroup.joined)

        // 置顶小组持久化与顺序
        _ = try await groupRepo.setPinned(name: "dev", pinned: true)
        _ = try await groupRepo.setPinned(name: "art", pinned: true)
        let pinnedSnapshot = try await db.pinnedGroupNames(accountId: 7)
        XCTAssertEqual(pinnedSnapshot, ["art", "dev"])
    }

    // MARK: - GroupMuteRepository & DraftRepository

    func testGroupMuteAndDraftRepositoryAccountIsolationAndStaging() async throws {
        let db = try CacheDatabase(location: .inMemory)
        let clock = Batch3BClock(50_000)
        let tokenStore = TokenStore(
            backend: InMemoryTokenStorageBackend(
                initial: StoredTokenSnapshot(generation: 1, accessToken: "tok7", userId: 7, username: "u7")
            )
        )
        let muteRepo = GroupMuteRepository(database: db, tokenStore: tokenStore, clock: clock)
        let draftRepo = DraftRepository(database: db, tokenStore: tokenStore, clock: clock)

        _ = try await muteRepo.mute(GroupSummaryBo(name: "spam", title: "水区", members: 99))
        let muted7 = try await muteRepo.list()
        XCTAssertEqual(muted7.valueOrNil?.map(\.name), ["spam"])

        // 绑定账号 7 写草稿，中途换到账号 8 后仍安全写回账号 7 不污染账号 8
        let bound7 = try await draftRepo.bind().valueOrNil
        let owner7 = try XCTUnwrap(bound7)
        try draftRepo.stagePostDraft(
            owner: owner7,
            kind: .groupTopic,
            key: "dev",
            draft: ComposerDraft(title: "草稿标题", text: "暂存正文")
        )
        let staged = try await draftRepo.loadPostDraft(owner: owner7, kind: .groupTopic, key: "dev").valueOrNil ?? nil
        XCTAssertEqual(staged, ComposerDraft(title: "草稿标题", text: "暂存正文"))

        let s8 = try await tokenStore.beginSession(accessToken: "tok8")
        _ = try await tokenStore.completeSession(s8, userId: 8, username: "u8")
        let check7 = try await draftRepo.checkCurrent(owner7)
        XCTAssertEqual(check7.failureOrNil, .sessionChanged)

        let oldMute = try await muteRepo.mute(GroupSummaryBo(name: "old", title: "旧操作"), expectedSession: owner7.session)
        XCTAssertEqual(oldMute.failureOrNil, .sessionChanged)
        let oldUndo = try await muteRepo.unmute(name: "spam", expectedSession: owner7.session)
        XCTAssertEqual(oldUndo.failureOrNil, .sessionChanged)
        let originalMuted = try await db.mutedGroups(accountId: 7)
        XCTAssertEqual(originalMuted.map(\.name), ["spam"])

        // flushPending 落盘回原绑定账号 7；账号 8 查不到该草稿且静音列表独立
        let flushed = try await draftRepo.flushPending()
        XCTAssertNotNil(flushed.valueOrNil)
        let muted8 = try await muteRepo.list().valueOrNil
        XCTAssertEqual(muted8, [])
        let bound8 = try await draftRepo.bind().valueOrNil
        let owner8 = try XCTUnwrap(bound8)
        let draft8 = try await draftRepo.getPostDraft(owner: owner8, kind: .groupTopic, key: "dev").valueOrNil ?? nil
        XCTAssertNil(draft8)
        let draft7 = try await draftRepo.getPostDraft(owner: owner7, kind: .groupTopic, key: "dev").valueOrNil ?? nil
        XCTAssertEqual(draft7?.text, "暂存正文")

        // 空白保存自动删除草稿
        _ = try await draftRepo.savePostDraft(owner: owner7, kind: .groupTopic, key: "dev", title: "  ", text: "   ")
        let afterBlank = try await draftRepo.getPostDraft(owner: owner7, kind: .groupTopic, key: "dev").valueOrNil ?? nil
        XCTAssertNil(afterBlank)
    }

    func testDraftSubmissionRebindsOnlyForNewActionOfSameAccount() async throws {
        let store = TokenStore(backend: InMemoryTokenStorageBackend(initial: StoredTokenSnapshot(
            generation: 1, accessToken: "old", userId: 7, username: "first"
        )))
        let drafts = DraftRepository(database: try CacheDatabase(location: .inMemory), tokenStore: store)
        let original = try await store.requireSession()
        let owner = try await drafts.bind().valueOrNil
        let originalOwner = try XCTUnwrap(owner)
        let text = ComposerDraft(text: "续期后保留的回复")
        try drafts.stagePostDraft(owner: originalOwner, kind: .commentReply, key: "reply", draft: text)

        let renewed = try await store.installAuthenticatedSession(
            replacing: original, accessToken: "renewed", refreshToken: nil,
            userId: 7, username: "renamed", sealedWebCookie: nil
        )
        let oldClick = try await drafts.bind(reusing: originalOwner, expectedSession: original)
        XCTAssertEqual(oldClick.failureOrNil, .sessionChanged)
        let newClick = try await drafts.bind(reusing: originalOwner, expectedSession: renewed)
        let renewedOwner = try XCTUnwrap(newClick.valueOrNil)
        XCTAssertEqual(renewedOwner.session, renewed)
        let restored = try await drafts.loadPostDraft(owner: renewedOwner, kind: .commentReply, key: "reply")
        XCTAssertEqual(restored.valueOrNil, text)

        let other = try await store.installAuthenticatedSession(
            replacing: renewed, accessToken: "other", refreshToken: nil,
            userId: 8, username: "second", sealedWebCookie: nil
        )
        let lateClick = try await drafts.bind(reusing: renewedOwner, expectedSession: renewed)
        let wrongOwner = try await drafts.bind(reusing: originalOwner, expectedSession: other)
        XCTAssertEqual(lateClick.failureOrNil, .sessionChanged)
        XCTAssertEqual(wrongOwner.failureOrNil, .sessionChanged)
        let otherDraftOwner = try await drafts.bind().valueOrNil
        let isolatedOwner = try XCTUnwrap(otherDraftOwner)
        let otherDraft = try await drafts.loadPostDraft(owner: isolatedOwner, kind: .commentReply, key: "reply")
        XCTAssertNil(otherDraft.valueOrNil ?? nil)
    }

    func testTopicReplyDraftStagingReadYourWritesFlushAccountIsolationAndDelete() async throws {
        let db = try CacheDatabase(location: .inMemory)
        let clock = Batch3BClock(60_000)
        let tokenStore = TokenStore(
            backend: InMemoryTokenStorageBackend(
                initial: StoredTokenSnapshot(generation: 1, accessToken: "tok7", userId: 7, username: "u7")
            )
        )
        let draftRepo = DraftRepository(database: db, tokenStore: tokenStore, clock: clock)
        let bound7 = try await draftRepo.bind().valueOrNil
        let owner7 = try XCTUnwrap(bound7)

        let draftFloor3 = TopicReplyDraft(
            topicType: .group,
            topicId: 4001,
            topicTitle: "话题标题",
            postId: 303,
            replyTo: 300,
            floor: "#3",
            quoteAuthor: "霜月",
            text: "暂存中的楼层回复",
            updatedAtMillis: 0
        )
        try draftRepo.stageTopicReplyDraft(owner: owner7, draft: draftFloor3)

        // 未落盘前 getTopicReplyDraft 应立刻读到内存暂存稿（read-your-own-writes）
        let stagedRead = try await draftRepo.getTopicReplyDraft(
            owner: owner7,
            type: .group,
            topicId: 4001,
            postId: 303
        ).valueOrNil ?? nil
        XCTAssertEqual(stagedRead?.text, "暂存中的楼层回复")
        XCTAssertEqual(stagedRead?.updatedAtMillis, 60_000)

        // 此时尚未写库，切换账号至 8 后执行 flushPending 仍应安全落盘回原账号 7
        let s8 = try await tokenStore.beginSession(accessToken: "tok8")
        _ = try await tokenStore.completeSession(s8, userId: 8, username: "u8")
        let bound8 = try await draftRepo.bind().valueOrNil
        let owner8 = try XCTUnwrap(bound8)

        let flushed = try await draftRepo.flushPending()
        XCTAssertNotNil(flushed.valueOrNil)

        let account8Read = try await draftRepo.getTopicReplyDraft(
            owner: owner8,
            type: .group,
            topicId: 4001,
            postId: 303
        ).valueOrNil ?? nil
        XCTAssertNil(account8Read)

        let persisted7 = try await db.topicReplyDraft(
            accountId: 7,
            topicType: .group,
            topicId: 4001,
            postId: 303
        )
        XCTAssertEqual(persisted7?.text, "暂存中的楼层回复")

        // 暂存空白草稿应立即屏蔽旧库内容，并在 flushPending 后删除库行
        let blankFloor3 = TopicReplyDraft(
            topicType: .group,
            topicId: 4001,
            topicTitle: "话题标题",
            postId: 303,
            replyTo: 300,
            text: "   ",
            updatedAtMillis: 0
        )
        try draftRepo.stageTopicReplyDraft(owner: owner7, draft: blankFloor3)
        let maskedRead = try await draftRepo.getTopicReplyDraft(
            owner: owner7,
            type: .group,
            topicId: 4001,
            postId: 303
        ).valueOrNil ?? nil
        XCTAssertNil(maskedRead)
        _ = try await draftRepo.flushPending()
        let persistedAfterBlank = try await db.topicReplyDraft(
            accountId: 7,
            topicType: .group,
            topicId: 4001,
            postId: 303
        )
        XCTAssertNil(persistedAfterBlank)

        // deleteTopicReplyDraft 应同时清除 SQLite 与尚未冲刷的同键暂存稿
        try draftRepo.stageTopicReplyDraft(owner: owner7, draft: draftFloor3)
        _ = try await draftRepo.deleteTopicReplyDraft(owner: owner7, type: .group, topicId: 4001, postId: 303)
        let afterDelete = try await draftRepo.getTopicReplyDraft(
            owner: owner7,
            type: .group,
            topicId: 4001,
            postId: 303
        ).valueOrNil ?? nil
        XCTAssertNil(afterDelete)
        _ = try await draftRepo.flushPending()
        let persistedAfterDelete = try await db.topicReplyDraft(
            accountId: 7,
            topicType: .group,
            topicId: 4001,
            postId: 303
        )
        XCTAssertNil(persistedAfterDelete)
    }

    func testTimelineReplyDraftKeyIsolatesSubRepliesUnderSameAnchor() async throws {
        let timelineId: Int64 = 90_001
        let rootKey = DraftRepository.timelineReplyDraftKey(timelineId: timelineId, postId: 0)
        let anchorKey = DraftRepository.timelineReplyDraftKey(timelineId: timelineId, postId: 100)
        let subReplyAKey = DraftRepository.timelineReplyDraftKey(timelineId: timelineId, postId: 101)
        let subReplyBKey = DraftRepository.timelineReplyDraftKey(timelineId: timelineId, postId: 102)

        XCTAssertEqual(Set([rootKey, anchorKey, subReplyAKey, subReplyBKey]).count, 4)

        let db = try CacheDatabase(location: .inMemory)
        let clock = Batch3BClock(70_000)
        let tokenStore = TokenStore(
            backend: InMemoryTokenStorageBackend(
                initial: StoredTokenSnapshot(generation: 1, accessToken: "tok9", userId: 9, username: "u9")
            )
        )
        let draftRepo = DraftRepository(database: db, tokenStore: tokenStore, clock: clock)
        let bound = try await draftRepo.bind().valueOrNil
        let owner = try XCTUnwrap(bound)

        _ = try await draftRepo.savePostDraft(owner: owner, kind: .timelineReply, key: rootKey, text: "直接回复动态")
        _ = try await draftRepo.savePostDraft(owner: owner, kind: .timelineReply, key: subReplyAKey, text: "回复子楼 A")
        _ = try await draftRepo.savePostDraft(owner: owner, kind: .timelineReply, key: subReplyBKey, text: "回复子楼 B")

        let loadedRoot = try await draftRepo.loadPostDraft(owner: owner, kind: .timelineReply, key: rootKey).valueOrNil ?? nil
        let loadedA = try await draftRepo.loadPostDraft(owner: owner, kind: .timelineReply, key: subReplyAKey).valueOrNil ?? nil
        let loadedB = try await draftRepo.loadPostDraft(owner: owner, kind: .timelineReply, key: subReplyBKey).valueOrNil ?? nil

        XCTAssertEqual(loadedRoot?.text, "直接回复动态")
        XCTAssertEqual(loadedA?.text, "回复子楼 A")
        XCTAssertEqual(loadedB?.text, "回复子楼 B")
    }

    // MARK: - TopicRepository & CommentRepository (ReplyFallback + Deleted State)

    func testTopicAndCommentReplyFallbackDedupAndWebSubmissionAndDeletedFloorSanitization() async throws {
        let topicFloorsState = Mutex<String>("initial")
        let webReplyCalled = Mutex(0)
        let lastWebBody = Mutex("")

        let transport = Batch3BDataStubTransport { request, _ in
            let path = request.url?.path ?? ""
            let method = request.httpMethod ?? "GET"

            if path == "/p1/groups/-/topics/10" && method == "GET" {
                let state = topicFloorsState.withLock { $0 }
                let extraReply: String
                switch state {
                case "api_already_wrote":
                    extraReply = #",{"id":202,"creatorID":7,"createdAt":1700000020,"content":"A &amp; B","state":0,"replies":[]}"#
                case "web_wrote_sub":
                    extraReply = ""
                default:
                    extraReply = ""
                }
                let subReplies = state == "web_wrote_sub"
                    ? #"[{"id":301,"creatorID":7,"createdAt":1700000030,"content":"楼中楼内容","state":0}]"#
                    : "[]"
                let json = """
                {
                    "id": 10, "title": "测试帖", "creatorID": 9, "replyCount": 2, "createdAt": 1700000000,
                    "group": {"id": 1, "name": "dev", "title": "Dev", "members": 5},
                    "replies": [
                        {"id": 100, "creatorID": 9, "createdAt": 1700000001, "content": "主楼", "state": 0, "replies": \(subReplies)},
                        {"id": 101, "creatorID": 8, "createdAt": 1700000002, "content": "绝不能泄露的已删正文", "state": 2, "replies": []}
                        \(extraReply)
                    ]
                }
                """
                return (Data(json.utf8), Batch3BDataStubTransport.response(request, status: 200))
            }
            if path == "/p1/groups/-/topics/10/replies" && method == "POST" {
                return (Data("{}".utf8), Batch3BDataStubTransport.response(request, status: 500))
            }
            if path == "/p1/groups/-/posts/100" && method == "PUT" {
                return (Data("{}".utf8), Batch3BDataStubTransport.response(request, status: 403))
            }
            if path == "/settings/privacy" {
                return (Data(Self.privacyAccountHTML.utf8), Batch3BDataStubTransport.response(request, status: 200))
            }
            if path == "/group/topic/10" && method == "GET" {
                let html = """
                <form id="ReplyForm" method="post" action="/group/topic/10/new_reply">
                    <input type="hidden" name="formhash" value="fh7">
                    <textarea name="content"></textarea>
                    <input type="submit" name="submit" value="提交">
                </form>
                """
                return (Data(html.utf8), Batch3BDataStubTransport.response(request, status: 200))
            }
            if path == "/group/topic/10/new_reply" && method == "POST" {
                webReplyCalled.withLock { $0 += 1 }
                lastWebBody.withLock { $0 = String(decoding: request.httpBody ?? Data(), as: UTF8.self) }
                topicFloorsState.withLock { $0 = "web_wrote_sub" }
                return (Data("ok".utf8), Batch3BDataStubTransport.response(request, status: 302))
            }
            if path == "/p1/blogs/5/comments" && method == "POST" {
                return (Data("{}".utf8), Batch3BDataStubTransport.response(request, status: 403))
            }
            return (Data(), Batch3BDataStubTransport.response(request, status: 404))
        }

        let tokenStore = TokenStore(
            backend: InMemoryTokenStorageBackend(
                initial: StoredTokenSnapshot(
                    generation: 1,
                    accessToken: "tok7",
                    userId: 7,
                    username: "u7",
                    sealedWebCookie: "sealed:chii_auth=c7"
                )
            )
        )
        let nextAPI = NextAPI(client: APIClient(transport: transport, userAgent: "Chogumi/test"))
        let webSessions = WebSessionRepository(
            tokenStore: tokenStore,
            cipher: Batch3BPassthroughCipher(),
            api: WebSessionAPI(transport: transport)
        )
        let topicRepo = TopicRepository(nextAPI: nextAPI, tokenStore: tokenStore, webSessions: webSessions)
        let commentRepo = CommentRepository(nextAPI: nextAPI, tokenStore: tokenStore, webSessions: webSessions)

        // 1. 已删楼层（state=2）正文强制置空
        let detailValue = try await topicRepo.getTopic(type: .group, topicId: 10).valueOrNil
        let detail = try XCTUnwrap(detailValue)
        XCTAssertEqual(detail.threads[1].anchor.state, .deleted)
        XCTAssertEqual(detail.threads[1].anchor.content, "")

        // 2. 5xx 但接口已实际写库（含 HTML 实体 &amp;）：直接认出 202，不触发网页二次发送
        let apiWroteTransport = Batch3BDataStubTransport { request, follow in
            if request.url?.path == "/p1/groups/-/topics/10/replies" && request.httpMethod == "POST" {
                topicFloorsState.withLock { $0 = "api_already_wrote" }
            }
            return try await transport.perform(request, followRedirects: follow)
        }
        let dedupTopicRepo = TopicRepository(
            nextAPI: NextAPI(client: APIClient(transport: apiWroteTransport, userAgent: "Chogumi/test")),
            tokenStore: tokenStore,
            webSessions: webSessions
        )
        let dedupResult = try await dedupTopicRepo.reply(type: .group, topicId: 10, content: "A & B", replyTo: 0, turnstileToken: "cf")
        XCTAssertEqual(dedupResult, .success(202))
        XCTAssertEqual(webReplyCalled.withLock { $0 }, 0, "接口已落库时绝不重复提交网页回复")

        // 3. 5xx 且未写库：走网页楼中楼提交（携带 related=100, sub_reply_uid=9）并回读确认 301
        topicFloorsState.withLock { $0 = "initial" }
        let webResult = try await topicRepo.reply(type: .group, topicId: 10, content: "楼中楼内容", replyTo: 100, turnstileToken: "cf")
        XCTAssertEqual(webResult, .success(301))
        XCTAssertEqual(webReplyCalled.withLock { $0 }, 1)
        XCTAssertTrue(lastWebBody.withLock { $0 }.contains("related=100"))
        XCTAssertTrue(lastWebBody.withLock { $0 }.contains("sub_reply_uid=9"))

        // 4. 403 映射：编辑 -> .editNotAllowed，评论区回复 -> .postingNotAllowed
        let editOutcome = try await topicRepo.editPost(type: .group, postId: 100, content: "x")
        XCTAssertEqual(editOutcome.failureOrNil, .rejected(.editNotAllowed))
        let commentOutcome = try await commentRepo.reply(box: .blog(blogId: 5), content: "hi", replyTo: 0, turnstileToken: "cf")
        XCTAssertEqual(commentOutcome, .failed(.rejected(.postingNotAllowed)))
        XCTAssertEqual(CommentRepository.draftKey(box: .index(indexId: 9), postId: 3), "indexes/9/3")
    }

    // MARK: - MonoRepository & IndexRepository

    func testMonoNsfwBoundaryCachingWebUncollectAndIndexRollbackAndMemberships() async throws {
        let worksCalls = Mutex(0)
        let personDetailCalls = Mutex(0)
        let monoCollected = Mutex(true)
        let indexOrderWrites = Mutex<[(Int, Int)]>([])

        let transport = Batch3BDataStubTransport { request, _ in
            let path = request.url?.path ?? ""
            let method = request.httpMethod ?? "GET"

            if path == "/p1/persons/50" && method == "GET" {
                personDetailCalls.withLock { $0 += 1 }
                return (Data(#"{"id":50,"name":"NoImg","nameCN":""}"#.utf8), Batch3BDataStubTransport.response(request, status: 200))
            }
            if path == "/p1/characters/10" && method == "GET" {
                let col = monoCollected.withLock({ $0 }) ? #","collectedAt":1700000000"# : ""
                return (Data(#"{"id":10,"name":"Char10","nameCN":"角色10"\#(col)}"#.utf8), Batch3BDataStubTransport.response(request, status: 200))
            }
            if path == "/p1/characters/10/casts" {
                worksCalls.withLock { $0 += 1 }
                let json = """
                {
                    "data": [
                        {"subject":{"id":1,"name":"SFW","nameCN":"","type":2,"nsfw":false,"rating":{"score":8.0,"total":100}},"casts":[],"type":1},
                        {"subject":{"id":2,"name":"NSFW","nameCN":"","type":4,"nsfw":true,"rating":{"score":9.0,"total":100}},"casts":[],"type":1}
                    ],
                    "total": 2
                }
                """
                return (Data(json.utf8), Batch3BDataStubTransport.response(request, status: 200))
            }
            if path == "/p1/collections/characters/10" && method == "DELETE" {
                return (Data("{}".utf8), Batch3BDataStubTransport.response(request, status: 500))
            }
            if path == "/settings/privacy" {
                return (Data(Self.privacyAccountHTML.utf8), Batch3BDataStubTransport.response(request, status: 200))
            }
            if path == "/character/10/erase_collect" {
                monoCollected.withLock { $0 = false }
                return (Data("ok".utf8), Batch3BDataStubTransport.response(request, status: 302))
            }
            if path == "/p1/indexes/88/related/101" && method == "PATCH" {
                let body = try JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any]
                let order = body?["order"] as? Int ?? -1
                indexOrderWrites.withLock { $0.append((101, order)) }
                return (Data(), Batch3BDataStubTransport.response(request, status: 204))
            }
            if path == "/p1/indexes/88/related/102" && method == "PATCH" {
                return (Data("{}".utf8), Batch3BDataStubTransport.response(request, status: 500))
            }
            if path == "/p1/users/u7/indexes" {
                let body = #"{"data":[{"id":88,"title":"目录A","total":2},{"id":89,"title":"目录B","total":1}],"total":2}"#
                return (Data(body.utf8), Batch3BDataStubTransport.response(request, status: 200))
            }
            if path == "/p1/indexes/88/related" {
                let body = #"{"data":[{"id":9001,"cat":0,"sid":777,"order":0}],"total":1}"#
                return (Data(body.utf8), Batch3BDataStubTransport.response(request, status: 200))
            }
            if path == "/p1/indexes/89/related" {
                let body = #"{"data":[],"total":0}"#
                return (Data(body.utf8), Batch3BDataStubTransport.response(request, status: 200))
            }
            return (Data(), Batch3BDataStubTransport.response(request, status: 404))
        }

        let tokenStore = TokenStore(
            backend: InMemoryTokenStorageBackend(
                initial: StoredTokenSnapshot(
                    generation: 1,
                    accessToken: "tok7",
                    userId: 7,
                    username: "u7",
                    sealedWebCookie: "sealed:chii_auth=c7"
                )
            )
        )
        let client = APIClient(transport: transport, userAgent: "Chogumi/test")
        let nsfw = ToggleableNsfwController(false)
        let webSessions = WebSessionRepository(
            tokenStore: tokenStore,
            cipher: Batch3BPassthroughCipher(),
            api: WebSessionAPI(transport: transport)
        )
        let db = try CacheDatabase(location: .inMemory)
        let monoRepo = MonoRepository(monoAPI: MonoAPI(client: client), tokenStore: tokenStore, nsfwFilter: nsfw, webSessions: webSessions, database: db)
        let indexRepo = IndexRepository(indexAPI: IndexAPI(client: client), userAPI: UserAPI(client: client), tokenStore: tokenStore, webSessions: webSessions)

        // 1. 人物无图（nil）同样缓存并跨冷启动持久化至 SQLite，重建实例也不重拉网络
        let img1 = try await monoRepo.getPersonImage(id: 50).valueOrNil ?? "non-nil"
        let img2 = try await monoRepo.getPersonImage(id: 50).valueOrNil ?? "non-nil"
        let coldMonoRepo = MonoRepository(monoAPI: MonoAPI(client: client), tokenStore: tokenStore, nsfwFilter: nsfw, webSessions: webSessions, database: db)
        let img3 = try await coldMonoRepo.getPersonImage(id: 50).valueOrNil ?? "non-nil"
        XCTAssertNil(img1)
        XCTAssertNil(img2)
        XCTAssertNil(img3)
        XCTAssertEqual(personDetailCalls.withLock { $0 }, 1)

        // 2. 全量作品缓存：切换 NSFW 开关直接边界重滤，不再请求网络
        let worksSfw = try await monoRepo.getAllWorks(type: .character, id: 10).valueOrNil?.map(\.id)
        XCTAssertEqual(worksSfw, [1])
        nsfw.set(true)
        let worksAll = try await monoRepo.getAllWorks(type: .character, id: 10).valueOrNil?.map(\.id)
        XCTAssertEqual(worksAll, [1, 2])
        XCTAssertEqual(worksCalls.withLock { $0 }, 1)

        // 3. 角色取消收藏 5xx -> 网页 erase_collect + 回读详情确认，并广播 MonoCollectionChange
        var changeIterator = monoRepo.observeCollectionChanges().makeAsyncIterator()
        let uncollectOutcome = try await monoRepo.setCollected(type: .character, id: 10, collected: false)
        XCTAssertNotNil(uncollectOutcome.valueOrNil)
        let emittedChange = await changeIterator.next()
        XCTAssertEqual(emittedChange?.type, .character)
        XCTAssertEqual(emittedChange?.id, 10)
        XCTAssertEqual(emittedChange?.isCollected, false)
        XCTAssertEqual(emittedChange?.userId, 7)

        // 4. 目录重排第 2 条失败时，第 1 条尽力写回原值 100 且 writes 不递增
        let reorderOutcome = try await indexRepo.reorderEntries(
            indexId: 88,
            changes: [
                IndexOrderChange(relatedId: 101, order: 50, previous: 100, comment: "c1"),
                IndexOrderChange(relatedId: 102, order: 60, previous: 200, comment: "c2"),
            ]
        )
        XCTAssertEqual(reorderOutcome.failureOrNil, .http(status: 500))
        XCTAssertEqual(indexOrderWrites.withLock { $0 }.map(\.1), [50, 100])
        let writesAfterFailed = await indexRepo.writeCount()
        XCTAssertEqual(writesAfterFailed, 0)

        // 5. membershipsOf 反查个人目录收录状态
        let membershipsValue = try await indexRepo.membershipsOf(target: IndexTarget(category: .subject, id: 777)).valueOrNil
        let memberships = try XCTUnwrap(membershipsValue)
        XCTAssertEqual(memberships.map(\.relatedId), [9001, nil])
    }

    // MARK: - NotificationRepository & PmRepository

    func testNotificationRepositoryRaceSafetyFeatureGateAndPmRepositoryFullLifecycle() async throws {
        let pmCount = Mutex(2)
        let notifyCalls = Mutex(0)
        let slowReadGate = Mutex<CheckedContinuation<Void, Never>?>(nil)
        let slowReadEntered = Mutex<CheckedContinuation<Void, Never>?>(nil)
        let slowReadWaiting = Mutex(false)
        let shouldHoldNotifyRead = Mutex(false)
        let messageDeletedOnServer = Mutex(false)

        let transport = Batch3BDataStubTransport { request, _ in
            let path = request.url?.path ?? ""
            let method = request.httpMethod ?? "GET"

            if path == "/p1/notify" && method == "GET" {
                notifyCalls.withLock { $0 += 1 }
                if shouldHoldNotifyRead.withLock({ $0 }) {
                    await withCheckedContinuation { cont in
                        slowReadGate.withLock { $0 = cont }
                        slowReadWaiting.withLock { $0 = true }
                        slowReadEntered.withLock { let c = $0; $0 = nil; return c }?.resume()
                    }
                }
                let body = """
                {
                    "data": [{
                        "id": 11, "type": 1, "title": "讨论 &amp; 标题", "mainID": 500, "relatedID": 600,
                        "createdAt": 1700000000, "unread": true,
                        "sender": {"id": 9, "username": "u9", "nickname": "N9", "avatar": {"large": "", "medium": "", "small": ""}}
                    }],
                    "total": 5
                }
                """
                return (Data(body.utf8), Batch3BDataStubTransport.response(request, status: 200))
            }
            if path == "/p1/clear-notify" && method == "POST" {
                return (Data(), Batch3BDataStubTransport.response(request, status: 204))
            }
            if path == "/json/notify" {
                let count = pmCount.withLock { $0 }
                let body = #"{"pm_count":\#(count),"pm_ignore_url":"/pm/ignore.chii?gh=fh7"}"#
                return (Data(body.utf8), Batch3BDataStubTransport.response(request, status: 200))
            }
            if path == "/pm/ignore.chii" {
                pmCount.withLock { $0 = 0 }
                return (Data(#"{"status":"ok"}"#.utf8), Batch3BDataStubTransport.response(request, status: 200))
            }
            if path == "/settings/privacy" {
                return (Data(Self.privacyAccountHTML.utf8), Batch3BDataStubTransport.response(request, status: 200))
            }
            if path == "/v0/me" {
                return (Data(#"{"id":7,"username":"u7","nickname":"U7","time_offset":9}"#.utf8), Batch3BDataStubTransport.response(request, status: 200))
            }
            if path == "/pm/inbox.chii" {
                let pageQuery = request.url?.query ?? ""
                if pageQuery.contains("page=1") {
                    let html = """
                    <html><script>var CHOBITS_UID = 7;</script>
                    <div id="contentPM">
                        <div class="pm-conversation-list">
                            <a class="pm-conversation-item" href="/pm/conversation/70.chii">
                                <span class="avatarNeue" style="background-image:url('//lain.bgm.tv/pic/user/m/icon.jpg')"></span>
                                <span class="pm-conversation-name">Bob</span>
                                <span class="pm-conversation-date">2026-10-26</span>
                                <span class="pm-conversation-desc">hi</span>
                                <span class="pm-conversation-unread">1</span>
                            </a>
                        </div>
                    </div></html>
                    """
                    return (Data(html.utf8), Batch3BDataStubTransport.response(request, status: 200))
                }
                return (Data(#"<html><script>var CHOBITS_UID = 7;</script><div id="contentPM"><div class="pm-conversation-list"></div></div></html>"#.utf8), Batch3BDataStubTransport.response(request, status: 200))
            }
            if path == "/pm/conversation/70.chii" {
                pmCount.withLock { $0 = 0 }
                if messageDeletedOnServer.withLock({ $0 }) {
                    return (Data(), Batch3BDataStubTransport.response(request, status: 302, headers: ["Location": "https://bgm.tv/pm/inbox.chii"]))
                }
                let html = """
                <html><script>var CHOBITS_UID = 7;</script>
                <div id="contentPM">
                    <div class="pm-chat-panel">
                        <div class="pm-chat-header">
                            <div class="pm-chat-title"><strong><a href="/user/88">Bob</a></strong></div>
                        </div>
                        <div class="pm-thread-filter">
                            <a href="/pm/conversation/70.chii?thread=700">招呼</a>
                        </div>
                        <div class="pm-message-list">
                            <div class="pm-thread-label">招呼</div>
                            <div class="pm-message" id="msg_701">
                                <div class="pm-message-body"><span style="font-weight:bold">早安</span></div>
                                <div class="pm-message-info">2026-10-26 09:00</div>
                            </div>
                        </div>
                        <form id="pmReplyForm" action="/pm/create.chii">
                            <input type="hidden" name="msg_receivers" value="88">
                            <input type="hidden" name="related" value="700">
                        </form>
                    </div>
                </div></html>
                """
                return (Data(html.utf8), Batch3BDataStubTransport.response(request, status: 200))
            }
            if path == "/user/88" {
                return (Data(), Batch3BDataStubTransport.response(request, status: 302, headers: ["Location": "https://bgm.tv/user/bob_name"]))
            }
            if path == "/pm/create.chii" && method == "POST" {
                return (Data(), Batch3BDataStubTransport.response(request, status: 302, headers: ["Location": "https://bgm.tv/pm/conversation/70.chii"]))
            }
            if path == "/pm/erase/701.chii" {
                messageDeletedOnServer.withLock { $0 = true }
                return (Data(), Batch3BDataStubTransport.response(request, status: 302, headers: ["Location": "https://bgm.tv/pm/inbox.chii"]))
            }
            return (Data(), Batch3BDataStubTransport.response(request, status: 404))
        }

        let tokenStore = TokenStore(
            backend: InMemoryTokenStorageBackend(
                initial: StoredTokenSnapshot(
                    generation: 1,
                    accessToken: "tok7",
                    userId: 7,
                    username: "u7",
                    sealedWebCookie: "sealed:chii_auth=c7"
                )
            )
        )
        let client = APIClient(transport: transport, userAgent: "Chogumi/test")
        let webSessions = WebSessionRepository(
            tokenStore: tokenStore,
            cipher: Batch3BPassthroughCipher(),
            api: WebSessionAPI(transport: transport)
        )
        let featureGate = InMemoryCommunityFeatureGate(enabled: true)
        let notifyRepo = NotificationRepository(
            nextAPI: NextAPI(client: client),
            tokenStore: tokenStore,
            webSessions: webSessions,
            featureGate: featureGate
        )
        defer { notifyRepo.stop() }
        let accountMe = AccountMe(userAPI: UserAPI(client: client), tokenStore: tokenStore)
        let pmRepo = PmRepository(
            tokenStore: tokenStore,
            webSessions: webSessions,
            notifications: notifyRepo,
            accountMe: accountMe
        )

        // 1. 刷新双源未读：通知 5 + 私信 2 = 总计 7
        await notifyRepo.refreshUnreadCount()
        let noticesCount = await notifyRepo.unreadCount()
        let messagesCount = await notifyRepo.unreadMessagesCount()
        let totalCount = await notifyRepo.unreadTotalCount()
        XCTAssertEqual(noticesCount, 5)
        XCTAssertEqual(messagesCount, 2)
        XCTAssertEqual(totalCount, 7)

        // 2. 在途旧读取不得在 markAllAsRead 归零后倒灌覆盖
        shouldHoldNotifyRead.withLock { $0 = true }
        let slowRefresh = Task { await notifyRepo.refreshUnreadCount() }
        if !slowReadWaiting.withLock({ $0 }) {
            await withCheckedContinuation { cont in
                if slowReadWaiting.withLock({ $0 }) {
                    cont.resume()
                } else {
                    slowReadEntered.withLock { $0 = cont }
                }
            }
        }
        _ = try await notifyRepo.markAllAsRead()
        let afterClear = await notifyRepo.unreadCount()
        XCTAssertEqual(afterClear, 0)
        shouldHoldNotifyRead.withLock { $0 = false }
        slowReadGate.withLock { let c = $0; $0 = nil; return c }?.resume()
        await slowRefresh.value
        let afterStaleReturn = await notifyRepo.unreadCount()
        XCTAssertEqual(afterStaleReturn, 0, "清已读前发起的迟到读取绝不能把未读数倒灌回 5")

        // 3. 默认头像未读会话不自动试读；主动打开后验证正文、时区和已读广播。
        let readStream = await pmRepo.conversationsRead()
        let firstReadTask = Task { () -> Int? in
            for await cid in readStream { return cid }
            return nil
        }
        let pmMessagesStream = await notifyRepo.unreadMessagesStream()
        let pmClearedTask = Task { () -> Int in
            for await value in pmMessagesStream {
                if value == 0 { return value }
            }
            return -1
        }
        let lookup = try await pmRepo.findConversation(peer: UserBo(id: 88, username: "bob_name", nickname: "Bob"))
        XCTAssertEqual(lookup, .success(nil))
        XCTAssertEqual(pmCount.withLock { $0 }, 2)
        let foundValue = try await pmRepo.conversation(id: 70).valueOrNil ?? nil
        let found = try XCTUnwrap(foundValue)
        XCTAssertEqual(found.id, 70)
        XCTAssertEqual(found.peer.username, "bob_name")
        XCTAssertEqual(found.messages.first?.body, "[b]早安[/b]")
        // 2026-10-26 09:00 UTC+9 == 2026-10-26 00:00 UTC
        XCTAssertEqual(found.messages.first?.sentAtMillis, 1_792_972_800_000)
        let emittedCid = await firstReadTask.value
        XCTAssertEqual(emittedCid, 70)
        let pmAfterOpen = await pmClearedTask.value
        XCTAssertEqual(pmAfterOpen, 0, "打开会话网页应触发 NotificationRepository 重读未读私信并归零")

        // 4. 发信与删最后一封短信（会话消失回 nil 且从 peer 缓存移除）
        let sentId = try await pmRepo.send(draft: PmDraft(receiver: "88", receiverId: 88, body: "hi", replyTo: 700), conversationId: 70)
        XCTAssertEqual(sentId, .success(70))
        let actionSession = try await tokenStore.requireSession()
        let stale = AccountSession(generation: actionSession.generation - 1, userId: actionSession.userId,
                                   username: actionSession.username, hasToken: true)
        let oldErase = try await pmRepo.erase(conversationId: 70, messageId: 701, expectedSession: stale)
        XCTAssertEqual(oldErase, .failed(.sessionChanged))
        let oldRead = try await pmRepo.conversation(id: 70, expectedSession: stale)
        XCTAssertEqual(oldRead, .failed(.sessionChanged))
        let oldSend = try await pmRepo.send(draft: PmDraft(receiver: "88", receiverId: 88, body: "stale"), expectedSession: stale)
        XCTAssertEqual(oldSend, .failed(.sessionChanged))
        let afterErase = try await pmRepo.erase(conversationId: 70, messageId: 701, expectedSession: actionSession)
        XCTAssertEqual(afterErase, .success(nil))
        let cachedPeerConv = await pmRepo.conversationWith(peerId: 88)
        XCTAssertNil(cachedPeerConv)

        // 5. 关闭社区闸门（专注模式）：强制归零且不再发起网络请求
        await notifyRepo.refreshUnreadCount()
        let noticesBeforeDisable = await notifyRepo.unreadCount()
        XCTAssertEqual(noticesBeforeDisable, 5)
        let noticesStream = await notifyRepo.unreadCountStream()
        let gateClearedTask = Task { () -> Int in
            for await value in noticesStream {
                if value == 0 { return value }
            }
            return -1
        }
        await featureGate.setEnabled(false)
        let noticesAfterDisable = await gateClearedTask.value
        XCTAssertEqual(noticesAfterDisable, 0)
        let callsBeforeGate = notifyCalls.withLock { $0 }
        let snap = try await notifyRepo.unreadSnapshot()
        XCTAssertEqual(snap, .success(nil))
        XCTAssertEqual(notifyCalls.withLock { $0 }, callsBeforeGate)
    }

    func testPmRepositorySupportsCustomUsernamesDefaultAvatarsAndReadOnlyConversations() async throws {
        let userRedirectHits = Mutex(0)
        let inboxHits = Mutex(0)
        let lastSendReferer = Mutex<String?>(nil)
        let lastSendBody = Mutex<String?>(nil)
        let unreadProbes = Mutex(0)
        let aliceConvDeleted = Mutex(false)
        let transport = Batch3BDataStubTransport { request, _ in
            let path = request.url?.path ?? ""
            if path == "/json/notify" {
                return (Data(#"{"count":0,"pm_count":0,"pm_ignore_url":"/pm/ignore.chii?gh=abc"}"#.utf8), Batch3BDataStubTransport.response(request))
            }
            if path == "/settings/privacy" {
                return (Data(Self.privacyAccountHTML.utf8), Batch3BDataStubTransport.response(request))
            }
            if path == "/v0/me" {
                return (Data(#"{"id":7,"username":"u7","nickname":"U7","time_offset":8}"#.utf8), Batch3BDataStubTransport.response(request))
            }
            if path.hasPrefix("/user/") {
                userRedirectHits.withLock { $0 += 1 }
                return (Data(), Batch3BDataStubTransport.response(request, status: 404))
            }
            if path == "/pm/inbox.chii" {
                inboxHits.withLock { $0 += 1 }
                let aliceRow = aliceConvDeleted.withLock { $0 } ? "" : """
                  <a href="/pm/conversation/303.chii?page=1" class="pm-conversation-item">
                    <span class="avatarNeue" style="background-image:url('//lain.bgm.tv/pic/user/l/icon.jpg')"></span>
                    <span class="pm-conversation-name">Alice</span>
                    <span class="pm-conversation-date">2026-10-26</span>
                    <span class="pm-conversation-desc">正主</span>
                  </a>
                """
                let html = """
                <html><script>var CHOBITS_UID = 7;</script>
                <div id="contentPM"><div class="pm-conversation-list">
                  <a href="/pm/conversation/302.chii?page=1" class="pm-conversation-item">
                    <span class="pm-conversation-name">Alice</span>
                    <span class="pm-conversation-unread">2</span>
                    <span class="pm-conversation-desc">未读同名他人</span>
                  </a>
                  <a href="/pm/conversation/301.chii?page=1" class="pm-conversation-item">
                    <span class="avatarNeue" style="background-image:url('//lain.bgm.tv/pic/user/l/icon.jpg')"></span>
                    <span class="pm-conversation-name">Alice</span>
                    <span class="pm-conversation-date">2026-10-25</span>
                    <span class="pm-conversation-desc">同名他人</span>
                  </a>
                  \(aliceRow)
                </div></div></html>
                """
                return (Data(html.utf8), Batch3BDataStubTransport.response(request))
            }
            if path == "/pm/conversation/302.chii" {
                unreadProbes.withLock { $0 += 1 }
                return (Data(), Batch3BDataStubTransport.response(request, status: 404))
            }
            if path == "/pm/conversation/301.chii" {
                let html = """
                <html><script>var CHOBITS_UID = 7;</script>
                <div id="contentPM"><div class="pm-chat-panel">
                  <div class="pm-chat-header">
                    <a href="/user/alice_other" class="avatar"><span class="avatarNeue" style="background-image:url('//lain.bgm.tv/pic/user/l/icon.jpg')"></span></a>
                    <div class="pm-chat-title"><strong><a href="/user/alice_other" class="l">Alice</a></strong></div>
                  </div>
                  <div class="pm-message-list">
                    <div class="pm-thread-label">主题</div>
                    <div id="msg_601" class="pm-message pm-message-peer">
                      <div class="pm-message-body">你好</div>
                      <div class="pm-message-info"><small>2026-10-25 10:00</small></div>
                    </div>
                  </div>
                  <form id="pmReplyForm" method="post" action="/pm/create.chii">
                    <input type="hidden" name="msg_receivers" value="alice_other">
                    <input type="hidden" name="related" value="601">
                  </form>
                </div></div></html>
                """
                return (Data(html.utf8), Batch3BDataStubTransport.response(request))
            }
            if path == "/pm/conversation/303.chii" {
                if aliceConvDeleted.withLock({ $0 }) {
                    let goneHTML = #"<html><script>var CHOBITS_UID = 7;</script><div id="contentPM"><div class="pm-conversation-list"></div></div></html>"#
                    return (Data(goneHTML.utf8), Batch3BDataStubTransport.response(request))
                }
                let html = """
                <html><script>var CHOBITS_UID = 7;</script>
                <div id="contentPM"><div class="pm-chat-panel">
                  <div class="pm-chat-header">
                    <a href="/user/alice-dev" class="avatar"><span class="avatarNeue" style="background-image:url('//lain.bgm.tv/pic/user/l/icon.jpg')"></span></a>
                    <div class="pm-chat-title"><strong><a href="/user/alice-dev" class="l">Alice</a></strong></div>
                  </div>
                  <div class="pm-message-list">
                    <div class="pm-thread-label">主题</div>
                    <div id="msg_603" class="pm-message pm-message-peer">
                      <div class="pm-message-body">正主消息</div>
                      <div class="pm-message-info"><small>2026-10-26 12:09</small></div>
                    </div>
                  </div>
                  <form id="pmReplyForm" method="post" action="/pm/create.chii">
                    <input type="hidden" name="msg_receivers" value="alice-dev">
                    <input type="hidden" name="related" value="603">
                  </form>
                </div></div></html>
                """
                return (Data(html.utf8), Batch3BDataStubTransport.response(request))
            }
            if path == "/pm/create.chii" {
                lastSendReferer.withLock { $0 = request.value(forHTTPHeaderField: "Referer") }
                lastSendBody.withLock { $0 = String(data: request.httpBody ?? Data(), encoding: .utf8) }
                return (
                    Data(),
                    Batch3BDataStubTransport.response(
                        request,
                        status: 302,
                        headers: ["Location": "https://bgm.tv/pm/conversation/505.chii#bottom"]
                    )
                )
            }
            if path == "/pm/erase/603.chii" {
                aliceConvDeleted.withLock { $0 = true }
                return (
                    Data(),
                    Batch3BDataStubTransport.response(
                        request,
                        status: 302,
                        headers: ["Location": "https://bgm.tv/pm/inbox.chii"]
                    )
                )
            }
            if path == "/pm/conversation/900.chii" {
                let html = """
                <html><script>var CHOBITS_UID = 7;</script>
                <div id="contentPM"><div class="pm-chat-panel">
                  <div class="pm-chat-header">
                    <span class="avatarNeue" style="background-image:url('//lain.bgm.tv/pic/user/l/icon.jpg')"></span>
                    <div class="pm-chat-title">
                      <strong>系统通知</strong>
                      <div class="pm-thread-filter"><a href="/pm/conversation/900.chii?thread=9001">条目收录提醒</a></div>
                    </div>
                  </div>
                  <div class="pm-message-list">
                    <div class="pm-thread-label">条目收录提醒</div>
                    <div id="msg_9001" class="pm-message pm-message-peer">
                      <div class="pm-message-body">条目已通过审核</div>
                      <div class="pm-message-info"><small>2026-10-26 12:09</small></div>
                    </div>
                  </div>
                </div></div></html>
                """
                return (Data(html.utf8), Batch3BDataStubTransport.response(request))
            }
            return (Data(), Batch3BDataStubTransport.response(request, status: 404))
        }

        let tokenStore = TokenStore(
            backend: InMemoryTokenStorageBackend(
                initial: StoredTokenSnapshot(
                    generation: 1,
                    accessToken: "tok7",
                    userId: 7,
                    username: "u7",
                    sealedWebCookie: "sealed:chii_auth=c7"
                )
            )
        )
        let client = APIClient(transport: transport, userAgent: "Chogumi/test")
        let webSessions = WebSessionRepository(
            tokenStore: tokenStore,
            cipher: Batch3BPassthroughCipher(),
            api: WebSessionAPI(transport: transport)
        )
        let featureGate = InMemoryCommunityFeatureGate(enabled: true)
        let notifyRepo = NotificationRepository(
            nextAPI: NextAPI(client: client),
            tokenStore: tokenStore,
            webSessions: webSessions,
            featureGate: featureGate
        )
        defer { notifyRepo.stop() }
        let accountMe = AccountMe(userAPI: UserAPI(client: client), tokenStore: tokenStore)
        let pmRepo = PmRepository(
            tokenStore: tokenStore,
            webSessions: webSessions,
            notifications: notifyRepo,
            accountMe: accountMe
        )

        // 1. 默认头像 + 自定义用户名：跳过同名异人 301 命中正主 303，且不写 peerId == 0 桶、不触发 /user/ 重定向
        var reads = await pmRepo.conversationsRead().makeAsyncIterator()
        let matchedOutcome = try await pmRepo.findConversation(
            peer: UserBo(id: 400100, username: "alice-dev", nickname: "Alice")
        )
        let matched = try XCTUnwrap(matchedOutcome.valueOrNil ?? nil)
        XCTAssertEqual(matched.id, 303)
        let firstRead = await reads.next()
        XCTAssertEqual(firstRead, 303)
        XCTAssertEqual(unreadProbes.withLock { $0 }, 0)
        XCTAssertEqual(matched.peer.id, 0)
        XCTAssertEqual(matched.peer.username, "alice-dev")
        XCTAssertEqual(matched.replyReceiver, "alice-dev")
        XCTAssertTrue(matched.canReply)
        XCTAssertFalse(matched.isReadOnly)
        let zeroBucket = await pmRepo.conversationWith(peerId: 0)
        XCTAssertNil(zeroBucket)

        // 2. 再次按大小写不同的用户名查找：直接走内存用户名索引，不再扫描收件箱
        let inboxHitsBeforeCachedLookup = inboxHits.withLock { $0 }
        let cachedByUsernameOutcome = try await pmRepo.findConversation(
            peer: UserBo(id: 0, username: "ALICE-DEV", nickname: "Alice")
        )
        let cachedByUsername = try XCTUnwrap(cachedByUsernameOutcome.valueOrNil ?? nil)
        XCTAssertEqual(cachedByUsername.id, 303)
        XCTAssertEqual(inboxHits.withLock { $0 }, inboxHitsBeforeCachedLookup)

        // 3. 删光 303 最后一封信后：同步清理用户名索引，后续按用户名查找不再命中过期会话
        let eraseSession = try await tokenStore.requireSession()
        let afterErase303 = try await pmRepo.erase(conversationId: 303, messageId: 603, expectedSession: eraseSession)
        XCTAssertEqual(afterErase303, .success(nil))
        let afterGoneLookup = try await pmRepo.findConversation(
            peer: UserBo(id: 0, username: "alice-dev", nickname: "Alice")
        )
        XCTAssertEqual(afterGoneLookup, .success(nil))

        // 4. 未知数字 UID 的自定义用户名首封发信：Referer 回退 /pm/compose.chii，提交非数字 msg_receivers
        let firstSendOutcome = try await pmRepo.send(
            draft: PmDraft(receiver: "new-custom_user", receiverId: nil, body: "你好", title: "打招呼"),
            conversationId: nil
        )
        XCTAssertEqual(firstSendOutcome, .success(505))
        XCTAssertEqual(lastSendReferer.withLock { $0 }, "https://bgm.tv/pm/compose.chii")
        XCTAssertTrue((lastSendBody.withLock { $0 } ?? "").contains("msg_receivers=new-custom_user"))

        // 5. 只读系统会话：正常返回只读模型，不抛错且零 /user/ 请求
        let readOnlyOutcome = try await pmRepo.conversation(id: 900)
        let readOnly = try XCTUnwrap(readOnlyOutcome.valueOrNil ?? nil)
        XCTAssertEqual(readOnly.peer.id, 0)
        XCTAssertEqual(readOnly.peer.username, "")
        XCTAssertEqual(readOnly.peer.nickname, "系统通知")
        XCTAssertNil(readOnly.replyReceiver)
        XCTAssertFalse(readOnly.canReply)
        XCTAssertTrue(readOnly.isReadOnly)
        XCTAssertEqual(userRedirectHits.withLock { $0 }, 0)
    }

    func testCommunityGroupFeedDeduplicatesTopicsAcrossPageBoundaries() async throws {
        let tokenStore = TokenStore(
            backend: InMemoryTokenStorageBackend(
                initial: StoredTokenSnapshot(
                    generation: 1,
                    accessToken: "tok7",
                    userId: 7,
                    username: "u7"
                )
            )
        )
        let db = try CacheDatabase(location: .inMemory)

        @Sendable func topicJSON(id: Int, updatedAt: Int, groupName: String = "g1") -> String {
            """
            {"id":\(id),"title":"T\(id)","createdAt":1000,"updatedAt":\(updatedAt),"replyCount":1,"creator":{"id":1,"username":"u1","nickname":"U1"},"group":{"id":1,"name":"\(groupName)","title":"G1","members":10}}
            """
        }

        let transport = Batch3BDataStubTransport { request, _ in
            let path = request.url?.path ?? ""
            let components = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)
            let offset = Int(components?.queryItems?.first(where: { $0.name == "offset" })?.value ?? "0") ?? 0
            if path == "/p1/groups" {
                let json = """
                {"total":1,"data":[{"id":1,"name":"g1","title":"G1","members":10}]}
                """
                return (Data(json.utf8), Batch3BDataStubTransport.response(request))
            }
            if path == "/p1/groups/g1/topics" || path == "/p1/groups/-/topics" {
                if offset == 0 {
                    // 第 1 页返回 20 条：id 100..81
                    let rows = (0..<20).map { idx in
                        topicJSON(id: 100 - idx, updatedAt: 2000 - idx)
                    }.joined(separator: ",")
                    return (Data("{\"total\":22,\"data\":[\(rows)]}".utf8), Batch3BDataStubTransport.response(request))
                }
                // 翻到第 2 页前有新帖顶到队首，导致第 1 页末尾 id=81 再次出现在 offset=20 的结果中
                let rows = [
                    topicJSON(id: 81, updatedAt: 1981),
                    topicJSON(id: 80, updatedAt: 1980),
                ].joined(separator: ",")
                return (Data("{\"total\":22,\"data\":[\(rows)]}".utf8), Batch3BDataStubTransport.response(request))
            }
            XCTFail("Unexpected request: \(path)")
            return (Data(), Batch3BDataStubTransport.response(request, status: 404))
        }

        let client = APIClient(transport: transport, userAgent: "Chogumi/test")
        let communityAPI = CommunityAPI(client: client)
        let webSessions = WebSessionRepository(
            tokenStore: tokenStore,
            cipher: Batch3BPassthroughCipher(),
            api: WebSessionAPI(transport: transport)
        )
        let groupRepo = GroupRepository(
            communityAPI: communityAPI,
            tokenStore: tokenStore,
            database: db,
            webSessions: webSessions
        )
        let repo = CommunityRepository(
            communityAPI: communityAPI,
            tokenStore: tokenStore,
            groupRepository: groupRepo
        )

        // 1. 「我加入的小组」k 路归并流跨页去重
        let joinedPage1Value = try await repo.getGroupFeed(scope: nil, cursor: .start).valueOrNil
        let joinedPage1 = try XCTUnwrap(joinedPage1Value)
        XCTAssertEqual(joinedPage1.scope, .joined)
        XCTAssertEqual(joinedPage1.items.count, 20)
        XCTAssertEqual(joinedPage1.items.last?.key, "group:81")
        let joinedNext = try XCTUnwrap(joinedPage1.next)
        let joinedPage2Value = try await repo.getGroupFeed(scope: .joined, cursor: joinedNext).valueOrNil
        let joinedPage2 = try XCTUnwrap(joinedPage2Value)
        XCTAssertEqual(joinedPage2.items.map(\.key), ["group:80"])

        // 2. 「全部小组」流跨页去重
        let allPage1Value = try await repo.getGroupFeed(scope: .all, cursor: .start).valueOrNil
        let allPage1 = try XCTUnwrap(allPage1Value)
        XCTAssertEqual(allPage1.scope, .all)
        XCTAssertEqual(allPage1.items.count, 20)
        let allNext = try XCTUnwrap(allPage1.next)
        let allPage2Value = try await repo.getGroupFeed(scope: .all, cursor: allNext).valueOrNil
        let allPage2 = try XCTUnwrap(allPage2Value)
        XCTAssertEqual(allPage2.items.map(\.key), ["group:80"])
    }

    func testIndexRepositoryRejectsReorderExceedingFiveMinuteEditQuotaWithoutPartialWrites() async throws {
        let tokenStore = TokenStore(
            backend: InMemoryTokenStorageBackend(
                initial: StoredTokenSnapshot(
                    generation: 1,
                    accessToken: "tok7",
                    userId: 7,
                    username: "u7"
                )
            )
        )
        let clock = Batch3BClock(1_000_000)
        let patchCount = Mutex(0)
        let forceRateLimit = Mutex(false)
        let transport = Batch3BDataStubTransport { request, _ in
            if forceRateLimit.withLock({ $0 }) {
                return (Data(), Batch3BDataStubTransport.response(request, status: 429))
            }
            if request.httpMethod == "PATCH" {
                patchCount.withLock { $0 += 1 }
                return (Data("{}".utf8), Batch3BDataStubTransport.response(request))
            }
            if request.httpMethod == "PUT" {
                return (Data(#"{"id":999}"#.utf8), Batch3BDataStubTransport.response(request))
            }
            return (Data("{}".utf8), Batch3BDataStubTransport.response(request))
        }
        let client = APIClient(transport: transport, userAgent: "Chogumi/test")
        let webSessions = WebSessionRepository(
            tokenStore: tokenStore,
            cipher: Batch3BPassthroughCipher(),
            api: WebSessionAPI(transport: transport)
        )
        let repo = IndexRepository(
            indexAPI: IndexAPI(client: client),
            userAPI: UserAPI(client: client),
            tokenStore: tokenStore,
            webSessions: webSessions,
            clock: clock
        )

        let stale = AccountSession(generation: 0, userId: 7, username: "u7", hasToken: true)
        let staleCreation = try await repo.createIndex(title: "旧草稿", description: "", isPrivate: false, expectedSession: stale)
        let staleAdd = try await repo.addEntry(indexId: 50, target: IndexTarget(category: .subject, id: 1), expectedSession: stale)
        XCTAssertEqual(staleCreation.failureOrNil, .sessionChanged)
        XCTAssertEqual(staleAdd.failureOrNil, .sessionChanged)
        let unchangedQuota = await repo.remainingEditQuota()
        XCTAssertEqual(unchangedQuota, indexEditsPerWindow)

        // 1. 单次 16 条变更直接超出 5 分钟 15 次上限：发 0 个请求即拒绝
        let sixteenChanges = (1...16).map { i in
            IndexOrderChange(relatedId: i, order: i * 10, previous: i, comment: "")
        }
        let overLimit = try await repo.reorderEntries(indexId: 50, changes: sixteenChanges)
        XCTAssertEqual(overLimit.failureOrNil, .rejected(.indexEditQuotaExceeded))
        XCTAssertEqual(patchCount.withLock { $0 }, 0, "超出每 5 分钟 15 次配额的重排不得先发出部分写请求")

        // 2. 先在窗口内执行 12 次目录编辑（10 次重排 + 2 次 addEntry），剩余配额为 3
        let tenChanges = (1...10).map { i in
            IndexOrderChange(relatedId: i, order: i * 10, previous: i, comment: "")
        }
        let tenResult = try await repo.reorderEntries(indexId: 50, changes: tenChanges)
        XCTAssertNotNil(tenResult.valueOrNil)
        let add1 = try await repo.addEntry(indexId: 50, target: IndexTarget(category: .subject, id: 1))
        let add2 = try await repo.addEntry(indexId: 50, target: IndexTarget(category: .subject, id: 2))
        XCTAssertNotNil(add1.valueOrNil)
        XCTAssertNotNil(add2.valueOrNil)
        let remainingAfter12 = await repo.remainingEditQuota()
        XCTAssertEqual(remainingAfter12, 3)

        // 再尝试 4 条重排（12 + 4 > 15）：发 0 个额外请求即拒绝
        let fourChanges = (11...14).map { i in
            IndexOrderChange(relatedId: i, order: i * 10, previous: i, comment: "")
        }
        let beforeReject = patchCount.withLock { $0 }
        let blocked = try await repo.reorderEntries(indexId: 50, changes: fourChanges)
        XCTAssertEqual(blocked.failureOrNil, .rejected(.indexEditQuotaExceeded))
        XCTAssertEqual(patchCount.withLock { $0 }, beforeReject)

        // 3. 推进时钟越过 5 分钟窗口后，配额恢复为 15，4 条重排成功执行
        clock.advance(by: indexEditWindowMillis)
        let remainingAfterWindow = await repo.remainingEditQuota()
        XCTAssertEqual(remainingAfterWindow, indexEditsPerWindow)
        let recovered = try await repo.reorderEntries(indexId: 50, changes: fourChanges)
        XCTAssertNotNil(recovered.valueOrNil)
        XCTAssertEqual(patchCount.withLock { $0 }, beforeReject + 4)

        // 4. 任一目录写操作收到服务端 429 后，立即标记当前窗口饱和，后续重排不再盲目发起部分写
        forceRateLimit.withLock { $0 = true }
        let hit429 = try await repo.updateEntry(indexId: 50, relatedId: 1, order: 1, comment: "")
        XCTAssertEqual(hit429.failureOrNil, .http(status: 429))
        let remainingAfter429 = await repo.remainingEditQuota()
        XCTAssertEqual(remainingAfter429, 0)
        forceRateLimit.withLock { $0 = false }
        let beforeAfter429 = patchCount.withLock { $0 }
        let blockedAfter429 = try await repo.reorderEntries(
            indexId: 50,
            changes: [IndexOrderChange(relatedId: 1, order: 2, previous: 1, comment: "")]
        )
        XCTAssertEqual(blockedAfter429.failureOrNil, .rejected(.indexEditQuotaExceeded))
        XCTAssertEqual(patchCount.withLock { $0 }, beforeAfter429)
    }

    func testIndexRepositoryRollsBackCompletedEditsWhenReorderIsCancelled() async throws {
        let tokenStore = TokenStore(
            backend: InMemoryTokenStorageBackend(
                initial: StoredTokenSnapshot(
                    generation: 1,
                    accessToken: "tok7",
                    userId: 7,
                    username: "u7"
                )
            )
        )
        let writes = Mutex<[(Int, Int)]>([])
        let secondStarted = Mutex<CheckedContinuation<Void, Never>?>(nil)
        let secondReached = Mutex(false)

        let transport = Batch3BDataStubTransport { request, _ in
            let path = request.url?.path ?? ""
            let relatedId = Int(path.split(separator: "/").last.map(String.init) ?? "0") ?? 0
            let body = request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            let order = body?["order"] as? Int ?? -1

            if relatedId == 102 && order == 60 {
                let hold = Mutex<CheckedContinuation<Void, any Error>?>(nil)
                try await withTaskCancellationHandler {
                    try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, any Error>) in
                        if Task.isCancelled {
                            cont.resume(throwing: CancellationError())
                            return
                        }
                        hold.withLock { $0 = cont }
                        secondReached.withLock { $0 = true }
                        secondStarted.withLock { let c = $0; $0 = nil; return c }?.resume()
                    }
                } onCancel: {
                    hold.withLock { let c = $0; $0 = nil; return c }?.resume(throwing: CancellationError())
                }
            }

            writes.withLock { $0.append((relatedId, order)) }
            return (Data("{}".utf8), Batch3BDataStubTransport.response(request))
        }
        let client = APIClient(transport: transport, userAgent: "Chogumi/test")
        let webSessions = WebSessionRepository(
            tokenStore: tokenStore,
            cipher: Batch3BPassthroughCipher(),
            api: WebSessionAPI(transport: transport)
        )
        let repo = IndexRepository(
            indexAPI: IndexAPI(client: client),
            userAPI: UserAPI(client: client),
            tokenStore: tokenStore,
            webSessions: webSessions
        )

        let reorderTask = Task {
            try await repo.reorderEntries(
                indexId: 88,
                changes: [
                    IndexOrderChange(relatedId: 101, order: 50, previous: 100, comment: "c1"),
                    IndexOrderChange(relatedId: 102, order: 60, previous: 200, comment: "c2"),
                ]
            )
        }

        if !secondReached.withLock({ $0 }) {
            await withCheckedContinuation { cont in
                if secondReached.withLock({ $0 }) {
                    cont.resume()
                } else {
                    secondStarted.withLock { $0 = cont }
                }
            }
        }
        reorderTask.cancel()

        do {
            let outcome = try await reorderTask.value
            XCTFail("Expected CancellationError, got \(outcome)")
        } catch is CancellationError {
            // expected
        }

        let recorded = writes.withLock { $0 }
        XCTAssertEqual(recorded.map(\.0), [101, 101, 102], "第 2 条在途被取消时，必须尽力把已写成的第 1 条与不确定状态的在途第 2 条一并回滚")
        XCTAssertEqual(recorded.map(\.1), [50, 100, 200], "第 1 条回滚到 100，在途被取消的第 2 条幂等回滚到 200")
    }

    func testNotificationRepositoryMarkReadDoesNotDecrementAlreadyReadNotice() async throws {
        let tokenStore = TokenStore(
            backend: InMemoryTokenStorageBackend(
                initial: StoredTokenSnapshot(
                    generation: 1,
                    accessToken: "tok7",
                    userId: 7,
                    username: "u7"
                )
            )
        )
        let serverUnreadTotal = Mutex(2)
        let transport = Batch3BDataStubTransport { request, _ in
            let path = request.url?.path ?? ""
            let method = request.httpMethod ?? "GET"
            if path == "/p1/notify" && method == "GET" {
                let total = serverUnreadTotal.withLock { $0 }
                let body = """
                {
                    "data": [
                        {
                            "id": 11, "type": 1, "title": "未读通知", "mainID": 500, "relatedID": 600,
                            "createdAt": 1700000001, "unread": true,
                            "sender": {"id": 9, "username": "u9", "nickname": "N9", "avatar": {"large": "", "medium": "", "small": ""}}
                        },
                        {
                            "id": 12, "type": 1, "title": "已读通知", "mainID": 501, "relatedID": 601,
                            "createdAt": 1700000000, "unread": false,
                            "sender": {"id": 10, "username": "u10", "nickname": "N10", "avatar": {"large": "", "medium": "", "small": ""}}
                        }
                    ],
                    "total": \(total)
                }
                """
                return (Data(body.utf8), Batch3BDataStubTransport.response(request, status: 200))
            }
            if path == "/p1/clear-notify" && method == "POST" {
                return (Data(), Batch3BDataStubTransport.response(request, status: 204))
            }
            return (Data(), Batch3BDataStubTransport.response(request, status: 404))
        }
        let client = APIClient(transport: transport, userAgent: "Chogumi/test")
        let webSessions = WebSessionRepository(
            tokenStore: tokenStore,
            cipher: Batch3BPassthroughCipher(),
            api: WebSessionAPI(transport: transport)
        )
        let repo = NotificationRepository(
            nextAPI: NextAPI(client: client),
            tokenStore: tokenStore,
            webSessions: webSessions
        )
        defer { repo.stop() }

        let notices = try await repo.getNotifications().valueOrNil ?? []
        XCTAssertEqual(notices.map(\.id), [11, 12])
        let initialUnread = await repo.unreadCount()
        XCTAssertEqual(initialUnread, 2)

        // 对已读通知 12 调用 markRead 不得扣减未读角标
        _ = try await repo.markRead(id: 12)
        let afterReadRow = await repo.unreadCount()
        XCTAssertEqual(afterReadRow, 2, "对已读通知调用 markRead 不应扣减未读数")

        // 对未读通知 11 首次 markRead 减 1；再次重复 markRead(11) 不得继续扣减
        _ = try await repo.markRead(id: 11)
        let afterUnreadRow = await repo.unreadCount()
        XCTAssertEqual(afterUnreadRow, 1)

        _ = try await repo.markRead(id: 11)
        let afterDuplicateMark = await repo.unreadCount()
        XCTAssertEqual(afterDuplicateMark, 1, "同一条通知重复 markRead 不应重复扣减未读数")

        // 对未在列表中见过的未知 ID（如已读历史通知 99）调用 markRead：向服务端对账（仍为 1），不盲目减到 0
        serverUnreadTotal.withLock { $0 = 1 }
        _ = try await repo.markRead(id: 99)
        let afterUnknownId = await repo.unreadCount()
        XCTAssertEqual(afterUnknownId, 1, "未知已读态 ID 应向服务端对账而不误减")
    }

    func testIndexRepositoryRollsBackAmbiguousInFlightEditOnTimeout() async throws {
        let tokenStore = TokenStore(
            backend: InMemoryTokenStorageBackend(
                initial: StoredTokenSnapshot(
                    generation: 1,
                    accessToken: "tok7",
                    userId: 7,
                    username: "u7"
                )
            )
        )
        let writes = Mutex<[(Int, Int)]>([])
        let transport = Batch3BDataStubTransport { request, _ in
            let path = request.url?.path ?? ""
            let relatedId = Int(path.split(separator: "/").last.map(String.init) ?? "0") ?? 0
            let body = request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            let order = body?["order"] as? Int ?? -1
            if relatedId == 102 && order == 60 {
                // 模拟服务端已写但响应超时（mayHaveReachedServer == true）
                throw URLError(.timedOut)
            }
            writes.withLock { $0.append((relatedId, order)) }
            return (Data("{}".utf8), Batch3BDataStubTransport.response(request))
        }
        let client = APIClient(transport: transport, userAgent: "Chogumi/test")
        let webSessions = WebSessionRepository(
            tokenStore: tokenStore,
            cipher: Batch3BPassthroughCipher(),
            api: WebSessionAPI(transport: transport)
        )
        let repo = IndexRepository(
            indexAPI: IndexAPI(client: client),
            userAPI: UserAPI(client: client),
            tokenStore: tokenStore,
            webSessions: webSessions
        )

        let outcome = try await repo.reorderEntries(
            indexId: 88,
            changes: [
                IndexOrderChange(relatedId: 101, order: 50, previous: 100, comment: "c1"),
                IndexOrderChange(relatedId: 102, order: 60, previous: 200, comment: "c2"),
            ]
        )
        XCTAssertEqual(outcome.failureOrNil, .timeout)
        let recorded = writes.withLock { $0 }
        XCTAssertEqual(recorded.map(\.0), [101, 101, 102], "超时等可能已达服务端的在途编辑也必须纳入尽力回滚")
        XCTAssertEqual(recorded.map(\.1), [50, 100, 200], "101 与在途超时的 102 均应回滚到各自原值")
    }

    func testNotificationRepositoryUnreadSnapshotDiscardsRoundSupersededByMarkAllAsRead() async throws {
        let tokenStore = TokenStore(
            backend: InMemoryTokenStorageBackend(
                initial: StoredTokenSnapshot(
                    generation: 1,
                    accessToken: "tok7",
                    userId: 7,
                    username: "u7"
                )
            )
        )
        let holdGate = Mutex<CheckedContinuation<Void, Never>?>(nil)
        let entered = Mutex<CheckedContinuation<Void, Never>?>(nil)
        let isHolding = Mutex(false)

        let transport = Batch3BDataStubTransport { request, _ in
            let path = request.url?.path ?? ""
            let method = request.httpMethod ?? "GET"
            if path == "/p1/notify" && method == "GET" {
                await withCheckedContinuation { cont in
                    holdGate.withLock { $0 = cont }
                    isHolding.withLock { $0 = true }
                    entered.withLock { let c = $0; $0 = nil; return c }?.resume()
                }
                let body = """
                {
                    "data": [{
                        "id": 11, "type": 1, "title": "旧未读通知", "mainID": 500, "relatedID": 600,
                        "createdAt": 1700000000, "unread": true,
                        "sender": {"id": 9, "username": "u9", "nickname": "N9", "avatar": {"large": "", "medium": "", "small": ""}}
                    }],
                    "total": 5
                }
                """
                return (Data(body.utf8), Batch3BDataStubTransport.response(request, status: 200))
            }
            if path == "/p1/clear-notify" && method == "POST" {
                return (Data(), Batch3BDataStubTransport.response(request, status: 204))
            }
            return (Data(), Batch3BDataStubTransport.response(request, status: 404))
        }
        let client = APIClient(transport: transport, userAgent: "Chogumi/test")
        let webSessions = WebSessionRepository(
            tokenStore: tokenStore,
            cipher: Batch3BPassthroughCipher(),
            api: WebSessionAPI(transport: transport)
        )
        let repo = NotificationRepository(
            nextAPI: NextAPI(client: client),
            tokenStore: tokenStore,
            webSessions: webSessions
        )
        defer { repo.stop() }

        let snapshotTask = Task {
            try await repo.unreadSnapshot()
        }
        if !isHolding.withLock({ $0 }) {
            await withCheckedContinuation { cont in
                if isHolding.withLock({ $0 }) {
                    cont.resume()
                } else {
                    entered.withLock { $0 = cont }
                }
            }
        }

        // 快照拉取在途期间，用户清空全部未读通知
        let cleared = try await repo.markAllAsRead()
        XCTAssertNotNil(cleared.valueOrNil)

        // 放行迟到的旧快照响应：必须被作废返回 .success(nil)，绝不把清已读前的旧通知交给后台消费方
        holdGate.withLock { let c = $0; $0 = nil; return c }?.resume()
        let snapshotOutcome = try await snapshotTask.value
        XCTAssertEqual(snapshotOutcome, .success(nil), "被清已读写入取代的旧 unreadSnapshot 必须丢弃返回 nil")
    }

    func testNotificationRepositoryGetNotificationsRetriesWhenSupersededByMarkAllAsRead() async throws {
        let tokenStore = TokenStore(
            backend: InMemoryTokenStorageBackend(
                initial: StoredTokenSnapshot(
                    generation: 1,
                    accessToken: "tok7",
                    userId: 7,
                    username: "u7"
                )
            )
        )
        let holdGate = Mutex<CheckedContinuation<Void, Never>?>(nil)
        let entered = Mutex<CheckedContinuation<Void, Never>?>(nil)
        let isHolding = Mutex(false)
        let getCount = Mutex(0)

        let transport = Batch3BDataStubTransport { request, _ in
            let path = request.url?.path ?? ""
            let method = request.httpMethod ?? "GET"
            if path == "/p1/notify" && method == "GET" {
                let attempt = getCount.withLock { $0 += 1; return $0 }
                if attempt == 1 {
                    await withCheckedContinuation { cont in
                        holdGate.withLock { $0 = cont }
                        isHolding.withLock { $0 = true }
                        entered.withLock { let c = $0; $0 = nil; return c }?.resume()
                    }
                    // 清已读前的旧响应：仍标为未读
                    let stale = """
                    {
                        "data": [{
                            "id": 11, "type": 1, "title": "旧未读通知", "mainID": 500, "relatedID": 600,
                            "createdAt": 1700000000, "unread": true,
                            "sender": {"id": 9, "username": "u9", "nickname": "N9", "avatar": {"large": "", "medium": "", "small": ""}}
                        }],
                        "total": 1
                    }
                    """
                    return (Data(stale.utf8), Batch3BDataStubTransport.response(request, status: 200))
                }
                // 清已读后的新响应：已读且未读数为 0
                let fresh = """
                {
                    "data": [{
                        "id": 11, "type": 1, "title": "旧未读通知", "mainID": 500, "relatedID": 600,
                        "createdAt": 1700000000, "unread": false,
                        "sender": {"id": 9, "username": "u9", "nickname": "N9", "avatar": {"large": "", "medium": "", "small": ""}}
                    }],
                    "total": 0
                }
                """
                return (Data(fresh.utf8), Batch3BDataStubTransport.response(request, status: 200))
            }
            if path == "/p1/clear-notify" && method == "POST" {
                return (Data(), Batch3BDataStubTransport.response(request, status: 204))
            }
            return (Data(), Batch3BDataStubTransport.response(request, status: 404))
        }
        let client = APIClient(transport: transport, userAgent: "Chogumi/test")
        let webSessions = WebSessionRepository(
            tokenStore: tokenStore,
            cipher: Batch3BPassthroughCipher(),
            api: WebSessionAPI(transport: transport)
        )
        let repo = NotificationRepository(
            nextAPI: NextAPI(client: client),
            tokenStore: tokenStore,
            webSessions: webSessions
        )
        defer { repo.stop() }

        let listTask = Task {
            try await repo.getNotifications()
        }
        if !isHolding.withLock({ $0 }) {
            await withCheckedContinuation { cont in
                if isHolding.withLock({ $0 }) {
                    cont.resume()
                } else {
                    entered.withLock { $0 = cont }
                }
            }
        }

        // 列表请求在途期间执行全部标已读
        let cleared = try await repo.markAllAsRead()
        XCTAssertNotNil(cleared.valueOrNil)

        // 放行旧响应后，getNotifications 必须丢弃过期页并重试拉取已读新页
        holdGate.withLock { let c = $0; $0 = nil; return c }?.resume()
        let noticesValue = try await listTask.value.valueOrNil
        let notices = try XCTUnwrap(noticesValue)
        XCTAssertEqual(notices.count, 1)
        XCTAssertEqual(notices[0].unread, false, "被清已读写入取代的 getNotifications 不得返回过期的未读状态页")
        XCTAssertEqual(getCount.withLock { $0 }, 2)
        let finalUnread = await repo.unreadCount()
        XCTAssertEqual(finalUnread, 0)
    }

    func testSlimIndexDecodesAndMapsCreatorAvatarURLAcrossSizesAndMissingCreator() throws {
        let rawJSON = """
        [
            {
                "id": 101,
                "uid": 7,
                "title": "经典剧场版 &amp; OVA",
                "total": 18,
                "private": false,
                "createdAt": 1700000100,
                "user": {
                    "id": 7,
                    "username": "curator",
                    "nickname": "策展员",
                    "avatar": {
                        "large": "https://lain.bgm.tv/pic/user/l/000/00/00/7.jpg",
                        "medium": "https://lain.bgm.tv/pic/user/m/000/00/00/7.jpg",
                        "small": "https://lain.bgm.tv/pic/user/s/000/00/00/7.jpg"
                    }
                }
            },
            {
                "id": 102,
                "uid": 8,
                "title": "仅中图头像目录",
                "total": 4,
                "user": {
                    "id": 8,
                    "username": "mid",
                    "nickname": "中图用户",
                    "avatar": {
                        "large": "",
                        "medium": "https://lain.bgm.tv/pic/user/m/000/00/00/8.jpg",
                        "small": ""
                    }
                }
            },
            {
                "id": 103,
                "uid": 9,
                "title": "缺省创建者目录",
                "total": 2
            }
        ]
        """
        let decoded = try bangumiJSONDecoder().decode([P1SlimIndexDTO].self, from: Data(rawJSON.utf8))
        let mapped = decoded.map { $0.toBo() }

        XCTAssertEqual(mapped.count, 3)
        XCTAssertEqual(mapped[0].title, "经典剧场版 & OVA")
        XCTAssertEqual(mapped[0].creator?.id, 7)
        XCTAssertEqual(mapped[0].creator?.displayName, "策展员")
        XCTAssertEqual(mapped[0].creator?.avatarURL, "https://lain.bgm.tv/pic/user/l/000/00/00/7.jpg")

        XCTAssertEqual(mapped[1].creator?.avatarURL, "https://lain.bgm.tv/pic/user/m/000/00/00/8.jpg")

        XCTAssertNil(mapped[2].creator)
        XCTAssertNil(mapped[2].creator?.avatarURL)
    }

    func testIndexDetailsCollectedAtZeroAndUncollectWebSessionFallback() async throws {
        // 1. collectedAt 映射：nil 与 0 均为未收藏，> 0 才视为已收藏；自建目录 canToggleCollection 恒为 false
        @Sendable func makeIndexJSON(uid: Int, collectedAt: Int64?) -> String {
            let collectedField = collectedAt.map { #","collectedAt":\#($0)"# } ?? ""
            return """
            {
                "id": 91, "uid": \(uid), "type": 0, "title": "测试目录", "desc": "",
                "private": false, "total": 0, "replies": 0, "collects": 3,
                "stats": {"subject": {}}, "award": 0, "createdAt": 1, "updatedAt": 1\(collectedField)
            }
            """
        }

        let dtoNull = try bangumiJSONDecoder().decode(P1IndexDTO.self, from: Data(makeIndexJSON(uid: 8, collectedAt: nil).utf8))
        let dtoZero = try bangumiJSONDecoder().decode(P1IndexDTO.self, from: Data(makeIndexJSON(uid: 8, collectedAt: 0).utf8))
        let dtoCollected = try bangumiJSONDecoder().decode(P1IndexDTO.self, from: Data(makeIndexJSON(uid: 8, collectedAt: 1_700_000_000).utf8))
        let dtoOwnMiscollected = try bangumiJSONDecoder().decode(P1IndexDTO.self, from: Data(makeIndexJSON(uid: 7, collectedAt: 1_700_000_000).utf8))

        XCTAssertFalse(dtoNull.toDetailsBo(currentUserId: 7).isCollected)
        XCTAssertFalse(dtoZero.toDetailsBo(currentUserId: 7).isCollected)
        XCTAssertTrue(dtoCollected.toDetailsBo(currentUserId: 7).isCollected)
        XCTAssertTrue(dtoCollected.toDetailsBo(currentUserId: 7).canToggleCollection)
        XCTAssertTrue(dtoOwnMiscollected.toDetailsBo(currentUserId: 7).isOwn)
        XCTAssertFalse(dtoOwnMiscollected.toDetailsBo(currentUserId: 7).canToggleCollection)

        // 2. 无网页会话时：取消目录收藏遇 5xx 返回 .rejected(.webLoginRequired)，收藏 PUT 500 与 DELETE 404 原样返回
        let noWebStore = TokenStore(
            backend: InMemoryTokenStorageBackend(
                initial: StoredTokenSnapshot(
                    generation: 1,
                    accessToken: "tok7",
                    userId: 7,
                    username: "u7"
                )
            )
        )
        let noWebTransport = Batch3BDataStubTransport { request, _ in
            let path = request.url?.path ?? ""
            let method = request.httpMethod ?? "GET"
            if path == "/p1/collections/indexes/91" && method == "DELETE" {
                return (Data("{}".utf8), Batch3BDataStubTransport.response(request, status: 500))
            }
            if path == "/p1/collections/indexes/91" && method == "PUT" {
                return (Data("{}".utf8), Batch3BDataStubTransport.response(request, status: 500))
            }
            if path == "/p1/collections/indexes/92" && method == "DELETE" {
                return (Data("{}".utf8), Batch3BDataStubTransport.response(request, status: 404))
            }
            return (Data("{}".utf8), Batch3BDataStubTransport.response(request, status: 404))
        }
        let noWebClient = APIClient(transport: noWebTransport, userAgent: "Chogumi/test")
        let noWebRepo = IndexRepository(
            indexAPI: IndexAPI(client: noWebClient),
            userAPI: UserAPI(client: noWebClient),
            tokenStore: noWebStore,
            webSessions: WebSessionRepository(
                tokenStore: noWebStore,
                cipher: Batch3BPassthroughCipher(),
                api: WebSessionAPI(transport: noWebTransport)
            )
        )
        let missingWebOutcome = try await noWebRepo.setCollected(indexId: 91, collected: false)
        let put500Outcome = try await noWebRepo.setCollected(indexId: 91, collected: true)
        let delete404Outcome = try await noWebRepo.setCollected(indexId: 92, collected: false)
        XCTAssertEqual(missingWebOutcome.failureOrNil, .rejected(.webLoginRequired))
        XCTAssertEqual(put500Outcome.failureOrNil, .http(status: 500))
        XCTAssertEqual(delete404Outcome.failureOrNil, .http(status: 404))

        // 3. 有网页会话时：DELETE 500 自动走 /index/91/erase_collect?gh=fh7 并回读确认，成功后记一次目录写；
        //    若回读仍为已收藏，则返回 .rejected(.indexUncollectUnavailable) 且不计写
        let readBackCollected = Mutex<Int64?>(nil)
        let openedWebLinks = Mutex<[(url: String, cookie: String?, referer: String?)]>([])
        let webStore = TokenStore(
            backend: InMemoryTokenStorageBackend(
                initial: StoredTokenSnapshot(
                    generation: 1,
                    accessToken: "tok7",
                    userId: 7,
                    username: "u7",
                    sealedWebCookie: "sealed:chii_auth=c7"
                )
            )
        )
        let webTransport = Batch3BDataStubTransport { request, _ in
            let path = request.url?.path ?? ""
            let method = request.httpMethod ?? "GET"
            if path == "/p1/collections/indexes/91" && method == "DELETE" {
                return (Data("{}".utf8), Batch3BDataStubTransport.response(request, status: 500))
            }
            if path == "/settings/privacy" {
                return (Data(Self.privacyAccountHTML.utf8), Batch3BDataStubTransport.response(request, status: 200))
            }
            if path == "/index/91/erase_collect" {
                openedWebLinks.withLock {
                    $0.append((
                        url: request.url?.absoluteString ?? "",
                        cookie: request.value(forHTTPHeaderField: "Cookie"),
                        referer: request.value(forHTTPHeaderField: "Referer")
                    ))
                }
                return (Data("ok".utf8), Batch3BDataStubTransport.response(request, status: 302))
            }
            if path == "/p1/indexes/91" && method == "GET" {
                let col = readBackCollected.withLock { $0 }
                return (Data(makeIndexJSON(uid: 8, collectedAt: col).utf8), Batch3BDataStubTransport.response(request, status: 200))
            }
            return (Data("{}".utf8), Batch3BDataStubTransport.response(request, status: 404))
        }
        let webClient = APIClient(transport: webTransport, userAgent: "Chogumi/test")
        let webRepo = IndexRepository(
            indexAPI: IndexAPI(client: webClient),
            userAPI: UserAPI(client: webClient),
            tokenStore: webStore,
            webSessions: WebSessionRepository(
                tokenStore: webStore,
                cipher: Batch3BPassthroughCipher(),
                api: WebSessionAPI(transport: webTransport)
            )
        )

        let beforeWrites = await webRepo.writeCount()
        let okUncollect = try await webRepo.setCollected(indexId: 91, collected: false)
        XCTAssertNotNil(okUncollect.valueOrNil)
        let afterWrites = await webRepo.writeCount()
        XCTAssertEqual(afterWrites, beforeWrites + 1)
        let recordedWeb = openedWebLinks.withLock { $0 }
        XCTAssertEqual(recordedWeb.count, 1)
        XCTAssertEqual(recordedWeb.first?.url, "https://bgm.tv/index/91/erase_collect?gh=fh7")
        XCTAssertEqual(recordedWeb.first?.cookie, "chii_auth=c7")
        XCTAssertEqual(recordedWeb.first?.referer, "https://bgm.tv/index/91")

        // 回读仍为已收藏：报 .indexUncollectUnavailable 且 writeCount 不变
        readBackCollected.withLock { $0 = 1_700_000_000 }
        let stillCollected = try await webRepo.setCollected(indexId: 91, collected: false)
        XCTAssertEqual(stillCollected.failureOrNil, .rejected(.indexUncollectUnavailable))
        let afterFailedWrites = await webRepo.writeCount()
        XCTAssertEqual(afterFailedWrites, afterWrites)

        // 4. DELETE 500 在途期间换号：返回 .sessionChanged 且绝不使用新账号的网页会话
        let switchedWebCalls = Mutex(0)
        let switchingStore = TokenStore(
            backend: InMemoryTokenStorageBackend(
                initial: StoredTokenSnapshot(
                    generation: 1,
                    accessToken: "tok7",
                    userId: 7,
                    username: "u7",
                    sealedWebCookie: "sealed:chii_auth=c7"
                )
            )
        )
        let switchingTransport = Batch3BDataStubTransport { request, _ in
            let path = request.url?.path ?? ""
            let method = request.httpMethod ?? "GET"
            if path == "/p1/collections/indexes/91" && method == "DELETE" {
                let pending = try await switchingStore.beginSession(accessToken: "tok8")
                let nextSession = try await switchingStore.completeSession(pending, userId: 8, username: "bob")
                try await switchingStore.saveWebSession(nextSession, sealedCookie: "sealed:chii_auth=bob")
                return (Data("{}".utf8), Batch3BDataStubTransport.response(request, status: 500))
            }
            if path == "/settings/privacy" || path == "/index/91/erase_collect" {
                switchedWebCalls.withLock { $0 += 1 }
            }
            return (Data("{}".utf8), Batch3BDataStubTransport.response(request, status: 200))
        }
        let switchingClient = APIClient(transport: switchingTransport, userAgent: "Chogumi/test")
        let switchingRepo = IndexRepository(
            indexAPI: IndexAPI(client: switchingClient),
            userAPI: UserAPI(client: switchingClient),
            tokenStore: switchingStore,
            webSessions: WebSessionRepository(
                tokenStore: switchingStore,
                cipher: Batch3BPassthroughCipher(),
                api: WebSessionAPI(transport: switchingTransport)
            )
        )
        let switchedOutcome = try await switchingRepo.setCollected(indexId: 91, collected: false)
        XCTAssertEqual(switchedOutcome.failureOrNil, .sessionChanged)
        XCTAssertEqual(switchedWebCalls.withLock { $0 }, 0)
    }

    func testCharacterSubjectMapperPreservesCastSummaryAndMultipleVoiceActors() throws {
        let json = """
        {
            "subject": {
                "id": 1979,
                "name": "ドラえもん",
                "nameCN": "哆啦A梦 (1979)",
                "type": 2,
                "nsfw": false,
                "rating": {"score": 8.6, "total": 1200}
            },
            "casts": [
                {
                    "person": {"id": 4001, "name": "小原乃梨子", "nameCN": ""},
                    "relation": 0,
                    "summary": ""
                },
                {
                    "person": {"id": 4004, "name": "丸山裕子", "nameCN": ""},
                    "relation": 0,
                    "summary": "代理演出"
                }
            ],
            "type": 1
        }
        """
        let dto = try JSONDecoder().decode(P1CharacterSubjectDTO.self, from: Data(json.utf8))
        let work = dto.toBo()
        XCTAssertEqual(work.id, 1979)
        XCTAssertEqual(work.actors.count, 2)
        XCTAssertEqual(work.actors[0].id, 4001)
        XCTAssertEqual(work.actors[0].name, "小原乃梨子")
        XCTAssertEqual(work.actors[0].summary, "")
        XCTAssertEqual(work.actors[1].id, 4004)
        XCTAssertEqual(work.actors[1].name, "丸山裕子")
        XCTAssertEqual(work.actors[1].summary, "代理演出")
    }
}
