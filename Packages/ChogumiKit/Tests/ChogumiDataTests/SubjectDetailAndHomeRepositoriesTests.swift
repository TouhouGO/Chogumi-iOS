@testable import ChogumiData
import ChogumiModel
import ChogumiNetwork
import Synchronization
import XCTest

private final class Batch2StubTransport: HTTPTransport {
    typealias Handler = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)

    private let requestsMutex = Mutex<[URLRequest]>([])
    private let handler: Handler

    init(handler: @escaping Handler) {
        self.handler = handler
    }

    var requests: [URLRequest] {
        requestsMutex.withLock { $0 }
    }

    func perform(_ request: URLRequest, followRedirects: Bool) async throws -> (Data, HTTPURLResponse) {
        requestsMutex.withLock { $0.append(request) }
        return try await handler(request)
    }

    static func response(_ request: URLRequest, status: Int) -> HTTPURLResponse {
        HTTPURLResponse(
            url: request.url ?? BangumiSite.nextAPIBaseURL,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: nil
        )!
    }
}

private final class Batch2Clock: AppClock {
    private let millis: Mutex<Int64>
    init(_ initial: Int64) { self.millis = Mutex(initial) }
    func nowMillis() -> Int64 { millis.withLock { $0 } }
    func advance(by delta: Int64) { millis.withLock { $0 += delta } }
}

private final class MutableNsfwControl: NsfwControlling {
    private let enabled: Mutex<Bool>
    init(_ initial: Bool) { self.enabled = Mutex(initial) }
    func setEnabled(_ value: Bool) { enabled.withLock { $0 = value } }
    func showNsfw(for session: AccountSession) async -> Bool { enabled.withLock { $0 } }
}

final class SubjectDetailAndHomeRepositoriesTests: XCTestCase {
    func testSubjectRepositoryDualOffprintRelationsMergeFailureAndNsfwViewerIsolation() async throws {
        let db = try CacheDatabase(location: .inMemory)
        let backend = InMemoryTokenStorageBackend(
            initial: StoredTokenSnapshot(generation: 1, accessToken: "tok_7", userId: 7, username: "u7")
        )
        let tokenStore = TokenStore(backend: backend)
        let nsfw = MutableNsfwControl(false)
        let clock = Batch2Clock(1_000_000)
        let failOffprint = Mutex(false)

        let transport = Batch2StubTransport { request in
            let query = request.url?.query ?? ""
            if request.url?.path == "/p1/subjects/100/relations" {
                if query.contains("offprint=false") {
                    let body = """
                    {"data":[
                        {"subject":{"id":200,"name":"Sequel","nameCN":"续作","type":2,"nsfw":false,"rating":{"score":8.5}},"relation":{"id":3,"cn":"续集"},"order":1},
                        {"subject":{"id":201,"name":"Adult","nameCN":"成人向","type":2,"nsfw":true,"rating":{"score":7.2}},"relation":{"id":6,"cn":"番外"},"order":2},
                        {"subject":{"id":202,"name":"Overlap","nameCN":"重叠","type":1,"nsfw":false,"rating":{"score":8.0}},"relation":{"id":1,"cn":"改编"},"order":3}
                    ],"total":3}
                    """
                    return (Data(body.utf8), Batch2StubTransport.response(request, status: 200))
                }
                if query.contains("offprint=true") {
                    if failOffprint.withLock({ $0 }) {
                        return (Data(), Batch2StubTransport.response(request, status: 500))
                    }
                    let body = """
                    {"data":[
                        {"subject":{"id":202,"name":"Overlap","nameCN":"重叠","type":1,"nsfw":false,"rating":{"score":8.0}},"relation":{"id":1003,"cn":"单行本"},"order":1},
                        {"subject":{"id":203,"name":"Vol 1","nameCN":"第一卷","type":1,"nsfw":false,"rating":{"score":8.3}},"relation":{"id":1003,"cn":"单行本"},"order":1}
                    ],"total":2}
                    """
                    return (Data(body.utf8), Batch2StubTransport.response(request, status: 200))
                }
            }
            return (Data(), Batch2StubTransport.response(request, status: 404))
        }

        let client = APIClient(transport: transport, userAgent: "Chogumi/test")
        let repo = SubjectRepository(
            subjectAPI: SubjectAPI(client: client),
            nextAPI: NextAPI(client: client),
            webPageAPI: WebPageAPI(client: client, retryDelayMillis: 1, maxAttempts: 1),
            database: db,
            nsfwFilter: nsfw,
            tokenStore: tokenStore,
            clock: clock
        )

        // 1. 首次拉取：两路合并、id 202 保留非单行本（relationId=1），NSFW 关时输出过滤掉 201
        let first = try await settled(repo.getRelations(subjectId: 100))
        guard case .success(let listHidden) = first else {
            return XCTFail("Expected success, got \(first)")
        }
        XCTAssertEqual(listHidden.map(\.id), [200, 202, 203])
        XCTAssertEqual(listHidden.first { $0.id == 202 }?.relationId, 1)
        let requestCountAfterFirst = transport.requests.count
        XCTAssertEqual(requestCountAfterFirst, 2)

        // 2. 打开 NSFW 开关命中缓存：不重发网络，立刻露出 201
        nsfw.setEnabled(true)
        let second = try await settled(repo.getRelations(subjectId: 100))
        guard case .success(let listShown) = second else {
            return XCTFail("Expected cached success, got \(second)")
        }
        XCTAssertEqual(listShown.map(\.id), [200, 201, 202, 203])
        XCTAssertEqual(transport.requests.count, requestCountAfterFirst)

        // 3. 登出切换游客（viewerId = 0）：不复用账号 7 的缓存，单行本失败时绝不静默吞掉
        try await tokenStore.clear()
        failOffprint.withLock { $0 = true }
        let guestOutcome = try await settled(repo.getRelations(subjectId: 100))
        guard case .failed(let failure) = guestOutcome else {
            return XCTFail("Expected failure when offprint path returns 500, got \(guestOutcome)")
        }
        XCTAssertEqual(failure, .http(status: 500, oauth: nil))
    }

    func testSubjectRepositorySeriesTraversalHandlesCyclesAndStepCap() async throws {
        let db = try CacheDatabase(location: .inMemory)
        let tokenStore = TokenStore(backend: InMemoryTokenStorageBackend())

        // 构造链：10 <-> 20 -> 30（且 30 续集指回 10 成环），加一部不同类型（book）的续集 99 应被跳过。
        let transport = Batch2StubTransport { request in
            let path = request.url?.path ?? ""
            let isOffprint = request.url?.query?.contains("offprint=true") == true
            if isOffprint {
                return (Data(#"{"data":[],"total":0}"#.utf8), Batch2StubTransport.response(request, status: 200))
            }
            let body: String
            switch path {
            case "/p1/subjects/10/relations":
                body = #"{"data":[{"subject":{"id":20,"name":"S20","nameCN":"","type":2,"nsfw":false,"rating":{"score":8.0}},"relation":{"id":3},"order":1}],"total":1}"#
            case "/p1/subjects/30/relations":
                body = #"{"data":[{"subject":{"id":10,"name":"S10","nameCN":"","type":2,"nsfw":false,"rating":{"score":8.0}},"relation":{"id":3},"order":1},{"subject":{"id":40,"name":"S40","nameCN":"","type":2,"nsfw":false,"rating":{"score":8.0}},"relation":{"id":3},"order":2}],"total":2}"#
            case "/p1/subjects/40/relations":
                body = #"{"data":[],"total":0}"#
            default:
                body = #"{"data":[],"total":0}"#
            }
            return (Data(body.utf8), Batch2StubTransport.response(request, status: 200))
        }

        let client = APIClient(transport: transport, userAgent: "Chogumi/test")
        let repo = SubjectRepository(
            subjectAPI: SubjectAPI(client: client),
            nextAPI: NextAPI(client: client),
            webPageAPI: WebPageAPI(client: client),
            database: db,
            nsfwFilter: StaticNsfwFilter(showNsfw: true),
            tokenStore: tokenStore
        )

        let startRelations = [
            SubjectRelationBo(id: 10, type: .anime, name: "S10", nameCn: "", relationId: 2, order: 1, score: 8.0),
            SubjectRelationBo(id: 30, type: .anime, name: "S30", nameCn: "", relationId: 3, order: 1, score: 8.0),
            SubjectRelationBo(id: 99, type: .book, name: "Book99", nameCn: "", relationId: 1006, order: 1, score: 8.0),
        ]

        let series = await repo.getSeries(subjectId: 20, type: .anime, relations: startRelations)
        XCTAssertEqual(series.before.map(\.id), [10])
        // 30 指向的 10 已在 before 中，环路重叠只保留在 before；40 留在 after；99 因类型不同被忽略
        XCTAssertEqual(series.after.map(\.id), [30, 40])
    }

    func testSubjectRepositoryRecsRatingSplitLineupsAndNestedTransaction() async throws {
        let db = try CacheDatabase(location: .inMemory)
        let tokenStore = TokenStore(backend: InMemoryTokenStorageBackend())
        let clock = Batch2Clock(10_000)

        let statsHTML = """
        <script>
        var CHART_SETS = {
            "interest_type": {"data": [{"title": 9, "2": 40}]},
            "airdate": {"data": [{"title": 8, "2": 25}]}
        };
        </script>
        """

        let transport = Batch2StubTransport { request in
            let path = request.url?.path ?? ""
            switch path {
            case "/p1/subjects/50/recs":
                let body = """
                {"data":[
                    {"subject":{"id":51,"name":"RecSafe","nameCN":"推荐1","type":2,"nsfw":false,"rating":{"score":8.1}},"sim":1.0,"count":0},
                    {"subject":{"id":52,"name":"RecAdult","nameCN":"成人推荐","type":2,"nsfw":true,"rating":{"score":7.0}},"sim":2.0,"count":0}
                ],"total":2}
                """
                return (Data(body.utf8), Batch2StubTransport.response(request, status: 200))
            case "/subject/50/stats":
                return (Data(statsHTML.utf8), Batch2StubTransport.response(request, status: 200))
            case "/p1/subjects/50/characters":
                let body = """
                {"data":[
                    {"character":{"id":1,"name":"Hero","nameCN":"主角","role":1,"info":"","comment":0,"lock":false,"nsfw":false},"casts":[{"person":{"id":900,"name":"VA","nameCN":"声优甲","type":1,"info":"","career":["seiyu"],"comment":0,"lock":false,"nsfw":false},"relation":0,"summary":""}],"type":1,"order":1}
                ],"total":1}
                """
                return (Data(body.utf8), Batch2StubTransport.response(request, status: 200))
            case "/v0/subjects/50/persons":
                let body = #"[{"id":901,"name":"Kyoto Animation","type":2,"career":[],"relation":"动画制作","eps":""}]"#
                return (Data(body.utf8), Batch2StubTransport.response(request, status: 200))
            default:
                return (Data(), Batch2StubTransport.response(request, status: 404))
            }
        }

        let client = APIClient(transport: transport, userAgent: "Chogumi/test")
        let repo = SubjectRepository(
            subjectAPI: SubjectAPI(client: client),
            nextAPI: NextAPI(client: client),
            webPageAPI: WebPageAPI(client: client, retryDelayMillis: 1, maxAttempts: 1),
            database: db,
            nsfwFilter: StaticNsfwFilter(showNsfw: false),
            tokenStore: tokenStore,
            clock: clock
        )

        // 推荐：合入 subjects 表，NSFW 在输出边界过滤
        let recsOutcome = try await settled(repo.getRecs(subjectId: 50))
        guard case .success(let recs) = recsOutcome else { return XCTFail("Expected recs success") }
        XCTAssertEqual(recs.map(\.id), [51])
        let stored52 = try await db.subject(id: 52)
        XCTAssertEqual(stored52?.nsfw, true)

        // 透视页评分拆分 + 内容未变刷新不改 updated_at_ms、只推进 fetched_at_ms
        let split1 = try await settled(repo.getRatingSplit(subjectId: 50))
        guard case .success(let parsedSplit) = split1 else { return XCTFail("Expected split success") }
        XCTAssertEqual(parsedSplit.byCollection[.done], [0, 0, 0, 0, 0, 0, 0, 0, 40, 0])
        XCTAssertEqual(parsedSplit.byAirPhase[.airing], [0, 0, 0, 0, 0, 0, 0, 25, 0, 0])

        clock.advance(by: CacheTTL.subjectDetailMillis + 1_000)
        var splitUpdates: [Load<SubjectRatingSplit>] = []
        for await load in repo.getRatingSplit(subjectId: 50, refresh: true) {
            splitUpdates.append(load)
        }
        XCTAssertEqual(splitUpdates.count, 2)
        let sectionRow = try await db.subjectSection(subjectId: 50, section: .ratingSplit, viewerId: 0)
        XCTAssertEqual(sectionRow?.updatedAtMillis, 10_000)
        XCTAssertEqual(sectionRow?.fetchedAtMillis, 10_000 + CacheTTL.subjectDetailMillis + 1_000)

        // 阵容读取（characters + persons）
        let missingBefore = try await repo.missingLineups(subjectIds: [50])
        XCTAssertEqual(missingBefore, [50])
        _ = try await settled(repo.getCharacters(subjectId: 50))
        _ = try await settled(repo.getPersons(subjectId: 50))
        let missingAfter = try await repo.missingLineups(subjectIds: [50])
        XCTAssertTrue(missingAfter.isEmpty)
        let lineups = try await repo.cachedLineups(subjects: [50: .anime])
        XCTAssertEqual(lineups[50]?.voiceActors.map(\.id), [900])
        XCTAssertEqual(lineups[50]?.studios.map(\.id), [901])

        // 验证可重入嵌套事务（SAVEPOINT）：replaceUserCollectionPartition 携带非空 subjectSnapshots 不报 SQLITE_ERROR
        let snap = SubjectSnapshot(
            value: SubjectBo(id: 777, type: .anime, name: "Nested", nameCn: "嵌套").toRecord(updatedAtMillis: 1),
            fields: [.type, .name, .nameCn],
            detail: false
        )
        try await db.replaceUserCollectionPartition(
            accountId: 7,
            subjectType: SubjectType.anime.rawValue,
            type: CollectionType.doing.rawValue,
            records: [UserCollectionRecord(accountId: 7, subjectId: 777, subjectType: 2, type: 3)],
            subjectSnapshots: [snap]
        )
        let mergedNested = try await db.subject(id: 777)
        XCTAssertEqual(mergedNested?.nameCn, "嵌套")
    }

    func testSubjectCommunityRepositoryCommentsDeletedMaskCollectorsOffsetCapAndReactions() async throws {
        let backend = InMemoryTokenStorageBackend(
            initial: StoredTokenSnapshot(generation: 1, accessToken: "tok_7", userId: 7, username: "u7")
        )
        let tokenStore = TokenStore(backend: backend)

        let transport = Batch2StubTransport { request in
            let path = request.url?.path ?? ""
            switch path {
            case "/p1/subjects/10/comments":
                let body = """
                {"data":[{
                    "id": 900,
                    "user": {"id": 7, "username": "u7", "nickname": "A&amp;B", "avatar": {"large": "https://img/l.jpg", "medium": "", "small": ""}},
                    "type": 2,
                    "rate": 9,
                    "comment": "Great &lt;3",
                    "updatedAt": 1700000000,
                    "reactions": [{"value": 140, "users": [{"id": 7, "username": "u7", "nickname": "A&amp;B"}, {"id": 8, "username": "u8", "nickname": "C"}]}]
                }],"total":1}
                """
                return (Data(body.utf8), Batch2StubTransport.response(request, status: 200))
            case "/p1/episodes/88/comments":
                let body = """
                [{
                    "id": 1, "mainID": 88, "creatorID": 9, "relatedID": 0, "createdAt": 1700000000,
                    "content": "SECRET DELETED TEXT", "state": 6, "replies": []
                }]
                """
                return (Data(body.utf8), Batch2StubTransport.response(request, status: 200))
            case "/p1/subjects/10/collects":
                let body = """
                {"data":[{
                    "user": {"id": 9, "username": "u9", "nickname": "U9"},
                    "interest": {"type": 3, "rate": 8, "updatedAt": 1700000000}
                }],"total":999}
                """
                return (Data(body.utf8), Batch2StubTransport.response(request, status: 200))
            default:
                return (Data(), Batch2StubTransport.response(request, status: 204))
            }
        }

        let client = APIClient(transport: transport, userAgent: "Chogumi/test")
        let repo = SubjectCommunityRepository(nextAPI: NextAPI(client: client), tokenStore: tokenStore)

        let comments = try await repo.getComments(subjectId: 10)
        XCTAssertEqual(comments.items.first?.anchor.isOwn, true)
        XCTAssertEqual(comments.items.first?.anchor.creatorNickname, "A&B")
        XCTAssertEqual(comments.items.first?.anchor.content, "Great <3")
        XCTAssertEqual(comments.items.first?.anchor.reactions.first?.selected, true)
        XCTAssertEqual(comments.items.first?.anchor.reactions.first?.others.map(\.id), [8])
        XCTAssertEqual(comments.items.first?.anchor.reactions.first?.count, 2)

        // state = 6 (用户删除) 绝不泄露正文
        let epComments = try await repo.getEpisodeComments(episodeId: 88)
        XCTAssertEqual(epComments.first?.anchor.state, .deleted)
        XCTAssertEqual(epComments.first?.anchor.content, "")

        // 收藏者 offset 封顶 500
        let pageAt480 = try await repo.getCollectors(subjectId: 10, limit: 20, offset: 480)
        XCTAssertEqual(pageAt480.nextOffset, 500)
        let pageAt500 = try await repo.getCollectors(subjectId: 10, limit: 20, offset: 500)
        XCTAssertNil(pageAt500.nextOffset)

        // 贴贴登录后成功，登出后报 notLoggedIn 且不发请求
        let okReaction = try await repo.setCommentReaction(commentId: 900, value: 140)
        if case .failed(let f) = okReaction { XCTFail("Expected success, got \(f)") }
        try await tokenStore.clear()
        let beforeGuestCalls = transport.requests.count
        let guestReaction = try await repo.setEpisodeCommentReaction(commentId: 1, value: 0)
        guard case .failed(let guestFailure) = guestReaction else {
            return XCTFail("Expected notLoggedIn for guest")
        }
        XCTAssertEqual(guestFailure, .notLoggedIn)
        XCTAssertEqual(transport.requests.count, beforeGuestCalls)
    }

    func testHomeRepositoryAtomicWriteEmptyProgressPreservesCacheAndGuestOmitsAuth() async throws {
        let db = try CacheDatabase(location: .inMemory)
        let backend = InMemoryTokenStorageBackend(
            initial: StoredTokenSnapshot(generation: 1, accessToken: "tok_7", userId: 7, username: "u7")
        )
        let tokenStore = TokenStore(backend: backend)
        let clock = Batch2Clock(1_000_000)
        let holds = LocalProgressHolds()
        let returnEmpty = Mutex(false)

        let transport = Batch2StubTransport { request in
            if request.url?.path == "/p1/home" {
                if returnEmpty.withLock({ $0 }) {
                    return (Data(#"{"progress":[]}"#.utf8), Batch2StubTransport.response(request, status: 200))
                }
                let body = """
                {"progress":[{
                    "subject": {"id": 300, "name": "ShortAnime", "nameCN": "短番", "type": 2, "eps": 2, "volumes": 0, "nsfw": false, "rating": {"score": 8.2, "total": 100}},
                    "interest": {"type": 3, "rate": 8, "comment": "nice", "tags": ["追番"], "epStatus": 1, "volStatus": 0, "private": false, "updatedAt": 1700000000},
                    "eps": [
                        {"id": 3001, "subjectID": 300, "sort": 1, "type": 0, "name": "Ep 1", "nameCN": "第1集", "airdate": "2026-01-01", "collection": {"status": 2, "updatedAt": 1700000000}},
                        {"id": 3002, "subjectID": 300, "sort": 2, "type": 0, "name": "Ep 2", "nameCN": "第2集", "airdate": "2026-01-08"}
                    ]
                }]}
                """
                return (Data(body.utf8), Batch2StubTransport.response(request, status: 200))
            }
            return (Data(), Batch2StubTransport.response(request, status: 404))
        }

        let client = APIClient(transport: transport, userAgent: "Chogumi/test")
        let watchStateStore = WatchStateStore(
            collectionAPI: CollectionAPI(client: client),
            database: db,
            tokenStore: tokenStore,
            clock: clock,
            holds: holds
        )
        let repo = HomeRepository(
            nextAPI: NextAPI(client: client),
            database: db,
            tokenStore: tokenStore,
            watchStateStore: watchStateStore,
            holds: holds,
            clock: clock
        )

        // 1. 首次拉取：四表原子写入，缺 collection 的第 2 集记为 .none
        let outcome = try await settled(repo.getHomeProgress(refresh: true))
        guard case .success(let items) = outcome else { return XCTFail("Expected success, got \(outcome)") }
        XCTAssertEqual(items.map(\.subject.id), [300])
        let storedSubject = try await db.subject(id: 300)
        XCTAssertEqual(storedSubject?.eps, 2)
        let storedCol = try await db.userCollection(accountId: 7, subjectId: 300)
        XCTAssertEqual(storedCol?.detailsLoaded, true)
        XCTAssertEqual(storedCol?.epStatus, 1)
        let states = try await watchStateStore.cachedWatchStates(subjectId: 300)
        XCTAssertEqual(states[3001], .done)
        XCTAssertEqual(states[3002], EpisodeStatus.none)

        // 2. 空 progress 绝不清空本地 home_progress 缓存，且强制刷新与过期刷新都返回保留的缓存而非空数组
        returnEmpty.withLock { $0 = true }
        clock.advance(by: CacheTTL.homeProgressMillis + 1_000)
        let forcedEmptyOutcome = try await settled(repo.getHomeProgress(refresh: true))
        guard case .success(let forcedEmptyItems) = forcedEmptyOutcome else {
            return XCTFail("Expected preserved cached items on forced refresh, got \(forcedEmptyOutcome)")
        }
        XCTAssertEqual(forcedEmptyItems.map(\.subject.id), [300], "服务端空 progress 强制刷新必须返回保留的缓存")

        var staleEmissions: [[Int]] = []
        for await load in repo.getHomeProgress(refresh: false) {
            if case .ready(let list, _) = load {
                staleEmissions.append(list.map(\.subject.id))
            }
        }
        XCTAssertEqual(staleEmissions, [[300], [300]], "服务端空 progress 过期刷新不得用空数组覆盖既有展示")
        let stillCached = try await db.homeProgress(accountId: 7)
        XCTAssertEqual(stillCached.map(\.subjectId), [300], "服务端空 progress 不得清空既有首页进度缓存")

        // 3. 未登录请求完全省略 Authorization 头
        try await tokenStore.clear()
        let guestOutcome = try await settled(repo.getHomeProgress())
        guard case .success(let guestItems) = guestOutcome else { return XCTFail("Expected guest empty success") }
        XCTAssertTrue(guestItems.isEmpty)
        XCTAssertNil(transport.requests.last?.value(forHTTPHeaderField: "Authorization"))
    }

    func testHomeRepositoryAppliesReadHoldsWhenReplacingHomeProgress() async throws {
        let db = try CacheDatabase(location: .inMemory)
        let backend = InMemoryTokenStorageBackend(
            initial: StoredTokenSnapshot(generation: 1, accessToken: "tok_7", userId: 7, username: "u7")
        )
        let tokenStore = TokenStore(backend: backend)
        let clock = Batch2Clock(3_000_000)
        let holds = LocalProgressHolds()

        // 预置初始本地状态：
        // - 301：在看，本地在请求在途被更新（newer updatedAtMillis = 2_000_000, ep 3019）
        // - 302：已被本地移出在看（不在 home_progress 中），请求在途被标记写入
        // - 303：本地新加入在看（updatedAtMillis = 2_500_000），旧服务端响应中尚未出现
        // - 304：未受保护且服务端响应已移除，应被正常删除
        let localSubjects: [SubjectSnapshot] = [
            SubjectSnapshot(value: SubjectBo(id: 301, type: .anime, name: "S301", nameCn: "作品301", eps: 1).toRecord(updatedAtMillis: 1), fields: [.type, .name, .nameCn, .eps], detail: false),
            SubjectSnapshot(value: SubjectBo(id: 303, type: .anime, name: "S303", nameCn: "作品303", eps: 1).toRecord(updatedAtMillis: 1), fields: [.type, .name, .nameCn, .eps], detail: false),
            SubjectSnapshot(value: SubjectBo(id: 304, type: .anime, name: "S304", nameCn: "作品304", eps: 1).toRecord(updatedAtMillis: 1), fields: [.type, .name, .nameCn, .eps], detail: false),
        ]
        try await db.commitHomeSnapshot(
            accountId: 7,
            subjectSnapshots: localSubjects,
            collectionRows: [],
            watchStateRows: [],
            progressRows: [
                HomeProgressRecord(
                    accountId: 7,
                    subjectId: 301,
                    subjectType: 2,
                    epsJson: #"[{"id":3019,"type":0,"name":"Local Ep","nameCn":"本地集","sort":1,"airdate":"2026-01-01"}]"#,
                    updatedAtMillis: 2_000_000
                ),
                HomeProgressRecord(
                    accountId: 7,
                    subjectId: 303,
                    subjectType: 2,
                    epsJson: #"[{"id":3031,"type":0,"name":"Added Ep","nameCn":"新加集","sort":1,"airdate":"2026-01-01"}]"#,
                    updatedAtMillis: 2_500_000
                ),
                HomeProgressRecord(
                    accountId: 7,
                    subjectId: 304,
                    subjectType: 2,
                    epsJson: #"[{"id":3041,"type":0,"name":"Old Ep","nameCn":"旧集","sort":1,"airdate":"2026-01-01"}]"#,
                    updatedAtMillis: 1_000_000
                ),
            ],
            protectedSubjectIds: [],
            syncedAtMillis: 1_000_000
        )

        let transport = Batch2StubTransport { request in
            if request.url?.path == "/p1/home" {
                // 模拟请求在途期间发生本地写操作（保护 301、302、303）
                await holds.markWritten(subjectId: 301)
                await holds.markWritten(subjectId: 302)
                await holds.markWritten(subjectId: 303)
                let body = """
                {"progress":[
                    {
                        "subject": {"id": 301, "name": "S301", "nameCN": "作品301", "type": 2, "eps": 1, "volumes": 0, "nsfw": false, "rating": {"score": 8.0, "total": 100}},
                        "interest": {"type": 3, "rate": 0, "comment": "", "tags": [], "epStatus": 0, "volStatus": 0, "private": false, "updatedAt": 1000},
                        "eps": [{"id": 3011, "subjectID": 301, "sort": 1, "type": 0, "name": "Stale Ep", "nameCN": "旧窗口", "airdate": "2026-01-01"}]
                    },
                    {
                        "subject": {"id": 302, "name": "S302", "nameCN": "已移出作品", "type": 2, "eps": 1, "volumes": 0, "nsfw": false, "rating": {"score": 8.0, "total": 100}},
                        "interest": {"type": 3, "rate": 0, "comment": "", "tags": [], "epStatus": 0, "volStatus": 0, "private": false, "updatedAt": 1500},
                        "eps": [{"id": 3021, "subjectID": 302, "sort": 1, "type": 0, "name": "Resurrected", "nameCN": "", "airdate": "2026-01-01"}]
                    },
                    {
                        "subject": {"id": 305, "name": "S305", "nameCN": "服务端新在看", "type": 2, "eps": 1, "volumes": 0, "nsfw": false, "rating": {"score": 8.0, "total": 100}},
                        "interest": {"type": 3, "rate": 0, "comment": "", "tags": [], "epStatus": 0, "volStatus": 0, "private": false, "updatedAt": 1800},
                        "eps": [{"id": 3051, "subjectID": 305, "sort": 1, "type": 0, "name": "Server Ep", "nameCN": "", "airdate": "2026-01-01"}]
                    }
                ]}
                """
                return (Data(body.utf8), Batch2StubTransport.response(request, status: 200))
            }
            return (Data(), Batch2StubTransport.response(request, status: 404))
        }

        let client = APIClient(transport: transport, userAgent: "Chogumi/test")
        let watchStateStore = WatchStateStore(
            collectionAPI: CollectionAPI(client: client),
            database: db,
            tokenStore: tokenStore,
            clock: clock,
            holds: holds
        )
        let repo = HomeRepository(
            nextAPI: NextAPI(client: client),
            database: db,
            tokenStore: tokenStore,
            watchStateStore: watchStateStore,
            holds: holds,
            clock: clock
        )

        let outcome = try await settled(repo.getHomeProgress(refresh: true))
        guard case .success(let items) = outcome else {
            return XCTFail("Expected success, got \(outcome)")
        }

        let rowsAfter = try await db.homeProgress(accountId: 7)
        XCTAssertEqual(rowsAfter.map(\.subjectId), [303, 301, 305], "受保护的 302 不得复活、303 不得被删、未受保护的 304 应被删且 305 写入")
        XCTAssertEqual(rowsAfter.first { $0.subjectId == 301 }?.updatedAtMillis, 2_000_000, "受保护的 301 不得被旧响应覆盖")
        XCTAssertTrue(rowsAfter.first { $0.subjectId == 301 }?.epsJson.contains("3019") == true)

        XCTAssertEqual(items.map(\.subject.id), [303, 301, 305], "刷新返回的列表同样应反映受保护的本地状态")
        XCTAssertEqual(items.first { $0.subject.id == 301 }?.eps.map(\.id), [3019])
    }

    func testHomeRepositoryPersistsUpdatedTotalsOverCachedFullDetail() async throws {
        let db = try CacheDatabase(location: .inMemory)
        let backend = InMemoryTokenStorageBackend(
            initial: StoredTokenSnapshot(generation: 1, accessToken: "tok_7", userId: 7, username: "u7")
        )
        let tokenStore = TokenStore(backend: backend)
        let clock = Batch2Clock(5_000_000)
        let homeCalls = Mutex(0)

        // 先写入完整详情（eps = 12, volumes = 2, updatedAtMillis = 1_000）
        let detailSnap = V0SubjectDTO(
            id: 350,
            type: 2,
            name: "UpdatingShow",
            nameCn: "更新话数作品",
            summary: "完整详情简介",
            volumes: 2,
            eps: 12
        ).toSnapshot(updatedAtMillis: 1_000, detail: true)
        _ = try await db.mergeSubjects([detailSnap])

        let transport = Batch2StubTransport { request in
            if request.url?.path == "/p1/home" {
                homeCalls.withLock { $0 += 1 }
                let epsJSON = (1...24).map { sort in
                    #"{"id":\#(35000 + sort),"subjectID":350,"sort":\#(sort),"type":0,"name":"Ep \#(sort)","nameCN":"","airdate":"2026-01-01"}"#
                }.joined(separator: ",")
                let body = """
                {"progress":[{
                    "subject": {"id": 350, "name": "UpdatingShow", "nameCN": "更新话数作品", "type": 2, "eps": 24, "volumes": 5, "nsfw": false, "rating": {"score": 8.5, "total": 200}},
                    "interest": {"type": 3, "rate": 0, "comment": "", "tags": [], "epStatus": 0, "volStatus": 0, "private": false, "updatedAt": 1700000000},
                    "eps": [\(epsJSON)]
                }]}
                """
                return (Data(body.utf8), Batch2StubTransport.response(request, status: 200))
            }
            return (Data(), Batch2StubTransport.response(request, status: 404))
        }

        let client = APIClient(transport: transport, userAgent: "Chogumi/test")
        let watchStateStore = WatchStateStore(
            collectionAPI: CollectionAPI(client: client),
            database: db,
            tokenStore: tokenStore,
            clock: clock
        )
        let repo = HomeRepository(
            nextAPI: NextAPI(client: client),
            database: db,
            tokenStore: tokenStore,
            watchStateStore: watchStateStore,
            clock: clock
        )

        // 1. /p1/home 刷新后，subjects 应持久化更新后的 eps/volumes，且不覆盖完整详情简介与 updatedAtMillis
        _ = try await settled(repo.getHomeProgress(refresh: true))
        let storedAfterHome = try await db.subject(id: 350)
        XCTAssertEqual(storedAfterHome?.eps, 24, "首页进度返回的新总集数必须覆盖旧缓存详情中的 eps")
        XCTAssertEqual(storedAfterHome?.volumes, 5, "首页进度返回的新总卷数必须覆盖旧缓存详情中的 volumes")
        XCTAssertEqual(storedAfterHome?.summary, "完整详情简介")
        XCTAssertEqual(storedAfterHome?.updatedAtMillis, 1_000)

        // 2. 新鲜期内的缓存首页读取应拿到更新后的 eps/volumes（不触发第二次网络请求）
        let cachedOutcome = try await settled(repo.getHomeProgress(refresh: false))
        guard case .success(let cachedItems) = cachedOutcome else {
            return XCTFail("Expected cached home success, got \(cachedOutcome)")
        }
        XCTAssertEqual(homeCalls.withLock { $0 }, 1)
        XCTAssertEqual(cachedItems.first?.subject.eps, 24)
        XCTAssertEqual(cachedItems.first?.subject.volumes, 5)

        // 3. V0SlimSubjectDTO 携带未知 0 话/0 卷时不得抹掉已持久化的正值话数/卷数
        let zeroSlim = V0SlimSubjectDTO(id: 350, type: 2, name: "UpdatingShow", volumes: 0, eps: 0)
            .toSnapshot(updatedAtMillis: 6_000_000)
        _ = try await db.mergeSubjects([zeroSlim])
        let storedAfterZeroSlim = try await db.subject(id: 350)
        XCTAssertEqual(storedAfterZeroSlim?.eps, 24)
        XCTAssertEqual(storedAfterZeroSlim?.volumes, 5)
    }

    func testHomeRepositoryPersistsInfoAndAirDateOnColdCacheWithoutOverwritingFullDetailSummary() async throws {
        let db = try CacheDatabase(location: .inMemory)
        let backend = InMemoryTokenStorageBackend(
            initial: StoredTokenSnapshot(generation: 1, accessToken: "tok_7", userId: 7, username: "u7")
        )
        let tokenStore = TokenStore(backend: backend)
        let clock = Batch2Clock(5_000_000)

        // 352 已有完整详情：/p1/home 的短 info 不得覆盖其完整 summary，但非空 airDate 可更新 date
        let detailSnap = V0SubjectDTO(
            id: 352,
            type: 2,
            name: "CachedDetailShow",
            nameCn: "已有完整详情",
            summary: "来自 /v0/subjects 的完整详情简介",
            date: "2025-10-01",
            volumes: 0,
            eps: 1
        ).toSnapshot(updatedAtMillis: 1_000, detail: true)
        _ = try await db.mergeSubjects([detailSnap])

        let transport = Batch2StubTransport { request in
            if request.url?.path == "/p1/home" {
                let body = """
                {"progress":[
                    {
                        "subject": {
                            "id": 351,
                            "name": "ColdShow",
                            "nameCN": "冷缓存作品",
                            "type": 2,
                            "info": "12话 / 2026年1月5日 / 导演A",
                            "airDate": "2026-01-05",
                            "eps": 1,
                            "volumes": 0,
                            "nsfw": false,
                            "rating": {"score": 8.2, "total": 120}
                        },
                        "interest": {"type": 3, "rate": 0, "comment": "", "tags": [], "epStatus": 0, "volStatus": 0, "private": false, "updatedAt": 1700000200},
                        "eps": [{"id": 35101, "subjectID": 351, "sort": 1, "type": 0, "name": "Ep 1", "nameCN": "", "airdate": "2026-01-05"}]
                    },
                    {
                        "subject": {
                            "id": 352,
                            "name": "CachedDetailShow",
                            "nameCN": "已有完整详情",
                            "type": 2,
                            "info": "短摘要行",
                            "airDate": "2025-10-02",
                            "eps": 1,
                            "volumes": 0,
                            "nsfw": false,
                            "rating": {"score": 8.4, "total": 200}
                        },
                        "interest": {"type": 3, "rate": 0, "comment": "", "tags": [], "epStatus": 0, "volStatus": 0, "private": false, "updatedAt": 1700000100},
                        "eps": [{"id": 35201, "subjectID": 352, "sort": 1, "type": 0, "name": "Ep 1", "nameCN": "", "airdate": "2025-10-02"}]
                    }
                ]}
                """
                return (Data(body.utf8), Batch2StubTransport.response(request, status: 200))
            }
            return (Data(), Batch2StubTransport.response(request, status: 404))
        }

        let client = APIClient(transport: transport, userAgent: "Chogumi/test")
        let watchStateStore = WatchStateStore(
            collectionAPI: CollectionAPI(client: client),
            database: db,
            tokenStore: tokenStore,
            clock: clock
        )
        let repo = HomeRepository(
            nextAPI: NextAPI(client: client),
            database: db,
            tokenStore: tokenStore,
            watchStateStore: watchStateStore,
            clock: clock
        )

        // 1. 首次冷拉取
        _ = try await settled(repo.getHomeProgress(refresh: true))

        // 2. 再次从缓存水合（新鲜期内不发网）：冷缓存条目 351 必须保留 info 与 airDate
        let cachedOutcome = try await settled(repo.getHomeProgress(refresh: false))
        guard case .success(let cachedItems) = cachedOutcome else {
            return XCTFail("Expected cached home success, got \(cachedOutcome)")
        }
        let coldCached = cachedItems.first { $0.subject.id == 351 }?.subject
        XCTAssertEqual(coldCached?.summary, "12话 / 2026年1月5日 / 导演A", "冷缓存从 /p1/home 写入后缓存水合必须保留 info")
        XCTAssertEqual(coldCached?.date, "2026-01-05", "冷缓存从 /p1/home 写入后缓存水合必须保留 airDate")

        // 3. 已有完整详情的条目 352：summary 不得被短 info 覆盖，airDate 应同步为新值
        let detailCached = try await db.subject(id: 352)
        XCTAssertEqual(detailCached?.summary, "来自 /v0/subjects 的完整详情简介")
        XCTAssertEqual(detailCached?.date, "2025-10-02")
    }

    func testHomeRepositoryBackfillsTruncatedWorksAndHonorsKeepsLocalHistory() async throws {
        let db = try CacheDatabase(location: .inMemory)
        let backend = InMemoryTokenStorageBackend(
            initial: StoredTokenSnapshot(generation: 1, accessToken: "tok_7", userId: 7, username: "u7")
        )
        let tokenStore = TokenStore(backend: backend)
        let clock = Batch2Clock(1_000_000)
        let v0EpisodeCalls = Mutex(0)

        // 长篇动画 975：总集数 80，/p1/home 截断为 73 集窗口（sort 8...80），已看 5 集。
        let windowEpsJSON = (8...80).map { sort in
            #"{"id":\#(10_000 + sort),"subjectID":975,"sort":\#(sort),"type":0,"name":"Ep \#(sort)","nameCN":"","airdate":"2026-01-01"}"#
        }.joined(separator: ",")
        let fullEpsJSON = (1...80).map { sort in
            let status = sort <= 5 ? 2 : 0
            return #"{"episode":{"id":\#(10_000 + sort),"subject_id":975,"type":0,"name":"Ep \#(sort)","name_cn":"","sort":\#(sort),"airdate":"2026-01-01"},"type":\#(status),"updated_at":1700000000}"#
        }.joined(separator: ",")

        let transport = Batch2StubTransport { request in
            let path = request.url?.path ?? ""
            if path == "/p1/home" {
                let body = """
                {"progress":[{
                    "subject": {"id": 975, "name": "LongAnime", "nameCN": "长篇", "type": 2, "eps": 80, "volumes": 0, "nsfw": false, "rating": {"score": 8.0, "total": 500}},
                    "interest": {"type": 3, "rate": 0, "comment": "", "tags": [], "epStatus": 5, "volStatus": 0, "private": false, "updatedAt": 1700000000},
                    "eps": [\(windowEpsJSON)]
                }]}
                """
                return (Data(body.utf8), Batch2StubTransport.response(request, status: 200))
            }
            if path == "/v0/users/-/collections/975/episodes" {
                v0EpisodeCalls.withLock { $0 += 1 }
                let body = #"{"total":80,"limit":100,"offset":0,"data":[\#(fullEpsJSON)]}"#
                return (Data(body.utf8), Batch2StubTransport.response(request, status: 200))
            }
            return (Data(), Batch2StubTransport.response(request, status: 404))
        }

        let client = APIClient(transport: transport, userAgent: "Chogumi/test")
        let watchStateStore = WatchStateStore(
            collectionAPI: CollectionAPI(client: client),
            database: db,
            tokenStore: tokenStore,
            clock: clock
        )
        let repo = HomeRepository(
            nextAPI: NextAPI(client: client),
            database: db,
            tokenStore: tokenStore,
            watchStateStore: watchStateStore,
            clock: clock
        )

        // 1. 首次拉取：绝不发射 73 集截断窗口，而是补齐 80 集后发射完整结果
        var firstEmissions: [Load<[HomeProgressItemBo]>] = []
        for await load in repo.getHomeProgress() {
            firstEmissions.append(load)
        }
        let readyLists = firstEmissions.compactMap { load -> [HomeProgressItemBo]? in
            if case .ready(let list, _) = load { return list }
            return nil
        }
        XCTAssertFalse(readyLists.isEmpty)
        for list in readyLists {
            XCTAssertEqual(list.first?.eps.count, 80, "绝不能向界面发射截断的 73 集窗口")
        }
        XCTAssertEqual(v0EpisodeCalls.withLock { $0 }, 1)

        // 2. 首页缓存过期但章节仍在 24h 新鲜期且 watchedRows == epStatus：自动刷新应跳过 v0 重拉
        clock.advance(by: CacheTTL.homeProgressMillis + 1_000)
        for await _ in repo.getHomeProgress(refresh: false) {}
        XCTAssertEqual(v0EpisodeCalls.withLock { $0 }, 1, "keepsLocalHistory 命中时不应重复分页拉取 80 集长篇")

        // 3. 下拉强制刷新（refresh = true）：跳过 keepsLocalHistory，重新分页确认服务端最新逐集状态
        for await _ in repo.getHomeProgress(refresh: true) {}
        XCTAssertEqual(v0EpisodeCalls.withLock { $0 }, 2, "下拉刷新必须重新分页核对长篇作品")
    }

    func testHomeRepositoryFriendsActivitiesMergesSubjectsAndRequiresAuth() async throws {
        let db = try CacheDatabase(location: .inMemory)
        let backend = InMemoryTokenStorageBackend()
        let tokenStore = TokenStore(backend: backend)
        let clock = Batch2Clock(50_000)

        let transport = Batch2StubTransport { request in
            let body = """
            {"data":[{
                "user": {"id": 88, "username": "bob", "nickname": "Bob &amp; Co", "avatar": {"large": "https://img/bob.jpg", "medium": "", "small": ""}},
                "subject": {"id": 601, "name": "Sub601", "nameCN": "好友在看作品", "type": 2, "nsfw": false, "rating": {"score": 8.4, "total": 200}},
                "collectionType": 3,
                "updatedAt": 1700000000
            }],"total":1}
            """
            return (Data(body.utf8), Batch2StubTransport.response(request, status: 200))
        }

        let client = APIClient(transport: transport, userAgent: "Chogumi/test")
        let watchStateStore = WatchStateStore(
            collectionAPI: CollectionAPI(client: client),
            database: db,
            tokenStore: tokenStore,
            clock: clock
        )
        let repo = HomeRepository(
            nextAPI: NextAPI(client: client),
            database: db,
            tokenStore: tokenStore,
            watchStateStore: watchStateStore,
            clock: clock
        )

        // 未登录直接失败
        let guestOutcome = try await repo.getFriendsSubjectCollections(subjectType: .anime)
        guard case .failed(let guestFailure) = guestOutcome else {
            return XCTFail("Expected notLoggedIn")
        }
        XCTAssertEqual(guestFailure, .notLoggedIn)

        // 登录后拉取并合并 subjects 表
        let session = try await tokenStore.beginSession(accessToken: "tok_1")
        _ = try await tokenStore.completeSession(session, userId: 7, username: "u7")

        let outcome = try await repo.getFriendsSubjectCollections(subjectType: .anime)
        guard case .success(let list) = outcome else { return XCTFail("Expected success, got \(outcome)") }
        XCTAssertEqual(list.count, 1)
        XCTAssertEqual(list[0].nickname, "Bob & Co")
        XCTAssertEqual(list[0].collectionType, .doing)
        XCTAssertEqual(list[0].subject.nameCn, "好友在看作品")
        let merged = try await db.subject(id: 601)
        XCTAssertEqual(merged?.nameCn, "好友在看作品")
    }
}
