@testable import ChogumiData
import ChogumiModel
import ChogumiNetwork
import Foundation
import Synchronization
import XCTest

private struct FixedClock: AppClock {
    let millis: Int64
    func nowMillis() -> Int64 { millis }
}

private final class MutableClock: AppClock {
    private let current: Mutex<Int64>
    init(_ millis: Int64) { self.current = Mutex(millis) }
    func nowMillis() -> Int64 { current.withLock { $0 } }
    func advance(by delta: Int64) { current.withLock { $0 += delta } }
}

private final class StubSearchTransport: HTTPTransport {
    typealias Handler = @Sendable (URLRequest, Bool, Int) async throws -> (Data, HTTPURLResponse)
    private let requests = Mutex<[URLRequest]>([])
    private let handler: Handler

    init(handler: @escaping Handler) {
        self.handler = handler
    }

    var recordedRequests: [URLRequest] {
        requests.withLock { $0 }
    }

    func perform(_ request: URLRequest, followRedirects: Bool) async throws -> (Data, HTTPURLResponse) {
        let idx = requests.withLock {
            let count = $0.count
            $0.append(request)
            return count
        }
        return try await handler(request, followRedirects, idx)
    }

    static func response(url: URL, status: Int) -> HTTPURLResponse {
        HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!
    }
}

final class SearchAndCatalogRepositoryTests: XCTestCase {
    func testRequestMapperDateRangesLeapYearsAndBrowseQuery() {
        // 预测公历润年计算（2000 闰年，1900 非闰年，四位补零）
        XCTAssertEqual(
            SearchAirtime(startYear: 2000, endYear: 2000, month: 2).dateRange(),
            [">=2000-02-01", "<=2000-02-29"]
        )
        XCTAssertEqual(
            SearchAirtime(startYear: 1900, endYear: 1900, month: 2).dateRange(),
            [">=1900-02-01", "<=1900-02-28"]
        )
        XCTAssertEqual(
            SearchAirtime(startYear: 950, endYear: 1999).dateRange(),
            [">=0950-01-01", "<=1999-12-31"]
        )

        // NSFW 开启传 nil 放行，关闭显式传 false；无关键词且有效排名排序附带 rank >= 1
        let tvOption = searchDimensionOptionFor(type: .anime, metaTag: "TV")!.option
        let rankedBrowse = SearchCriteria(
            query: "",
            subjectType: .anime,
            sort: .rank,
            filters: SearchFilters(dimensions: [.category: [tvOption]])
        )
        XCTAssertNil(rankedBrowse.toP1SearchRequestDTO(nsfwEnabled: true).filter?.nsfw)
        XCTAssertEqual(rankedBrowse.toP1SearchRequestDTO(nsfwEnabled: false).filter?.nsfw, false)
        XCTAssertEqual(rankedBrowse.toSearchRequestDTO(nsfwEnabled: false).filter?.rank, [">=1"])
        // 含关键词时有效排序恒为 collects，不额外加 rank 门槛
        let keywordSearch = SearchCriteria(query: "Frieren", subjectType: .anime, sort: .rank)
        XCTAssertNil(keywordSearch.toSearchRequestDTO(nsfwEnabled: false).filter?.rank)

        // 标签浏览携带 tagsCat = "subject"
        let tagBrowse = tagSearchCriteria(type: .anime, value: "京都动画", source: .user)!
        let query = tagBrowse.toBrowseQuery()
        XCTAssertEqual(query.tags, ["京都动画"])
        XCTAssertEqual(query.tagsCat, "subject")
    }

    func testSubjectSnapshotPartialVsDetailMergeAndBatchFold() async throws {
        let db = try CacheDatabase(location: .inMemory)

        // 1) 完整详情先入库
        let fullDetail = V0SubjectDTO(
            id: 42,
            type: 2,
            name: "Orig",
            nameCn: "中文名",
            summary: "详细简介内容",
            rating: V0RatingDTO(rank: 10, total: 500, score: 8.6),
            collection: V0SubjectCollectionCountDTO(wish: 100, collect: 200, doing: 50, onHold: 5, dropped: 3),
            metaTags: ["TV"],
            tags: [V0TagDTO(name: "奇幻", count: 800)],
            infobox: [V0InfoboxItemDTO(key: "动画制作", value: .text("MADHOUSE"))]
        ).toSnapshot(updatedAtMillis: 1_000, detail: true)
        _ = try await db.mergeSubjects([fullDetail])

        // 2) 同条目部分快照（detail: false）写入，仅更新评分/排名，保留详情简介、infobox、tags、collectionCounts
        let partialSearch = P1SlimSubjectDTO(
            id: 42,
            name: "Orig",
            nameCN: "新译名",
            type: 2,
            metaTags: ["TV", "奇幻"],
            rating: P1RatingDTO(rank: 8, count: [1, 2], score: 8.9, total: 600)
        ).toSnapshot(updatedAtMillis: 2_000)

        // 同批内多条同 ID 顺序折叠：第三条同一 ID 更新分数不丢前两条信息
        let partialAgain = P1SlimSubjectDTO(
            id: 42,
            name: "Orig",
            nameCN: "最终译名",
            type: 2,
            metaTags: ["TV", "奇幻"],
            rating: P1RatingDTO(rank: 7, count: [1, 2], score: 9.0, total: 650)
        ).toSnapshot(updatedAtMillis: 2_500)

        _ = try await db.mergeSubjects([partialSearch, partialAgain])

        let storedRaw = try await db.subject(id: 42)
        let stored = try XCTUnwrap(storedRaw)
        let bo = stored.toBo()
        XCTAssertEqual(bo.nameCn, "最终译名")
        XCTAssertEqual(bo.ratingScore, 9.0)
        XCTAssertEqual(bo.ratingRank, 7)
        XCTAssertEqual(bo.summary, "详细简介内容")
        XCTAssertEqual(bo.tags.map(\.name), ["奇幻"])
        XCTAssertEqual(bo.infobox.first?.key, "动画制作")
        XCTAssertEqual(bo.collectionCollect, 200)
        XCTAssertEqual(stored.updatedAtMillis, 1_000)

        // 3) 若原先只是浅快照（updatedAtMillis == 0），后续浅快照若拥有 detailField 也能补入
        let seedShallow = P1SlimSubjectDTO(id: 99, name: "Shallow", type: 2).toSnapshot(updatedAtMillis: 1_000)
        let richDetail = V0SubjectDTO(id: 99, type: 2, name: "Shallow", summary: "后补简介").toSnapshot(updatedAtMillis: 2_000, detail: true)
        _ = try await db.mergeSubjects([seedShallow, richDetail])
        let s99 = try await db.subject(id: 99)
        XCTAssertEqual(s99?.summary, "后补简介")
    }

    func testSearchRepositoryCachingSparseBackfillOffsetsPersonsAndHistory() async throws {
        let clock = MutableClock(10_000)
        let db = try CacheDatabase(location: .inMemory)
        let tokenStore = TokenStore(backend: InMemoryTokenStorageBackend())
        let session = try await tokenStore.beginSession(accessToken: "acc", refreshToken: "ref")
        let authed = try await tokenStore.completeSession(session, userId: 7, username: "albert")

        let transport = StubSearchTransport { request, _, _ in
            let url = request.url!
            let path = url.path()
            if path == "/p1/subjects" {
                let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
                let page = comps?.queryItems?.first(where: { $0.name == "page" })?.value ?? "1"
                let items: String
                if page == "1" {
                    // 第 1 页全部被 nsfw 过滤后仅剩 1 条，触发 loadSparse 继续翻页补足
                    items = """
                    {"id":101,"name":"S101","nameCN":"安全一条","type":2,"nsfw":false,"rating":{"score":8.0,"rank":10,"total":100}},
                    {"id":102,"name":"S102","nameCN":"Adult","type":2,"nsfw":true,"rating":{"score":7.0,"rank":20,"total":50}}
                    """
                } else {
                    items = """
                    {"id":103,"name":"S103","nameCN":"补齐A","type":2,"nsfw":false,"rating":{"score":8.1,"rank":11,"total":100}},
                    {"id":104,"name":"S104","nameCN":"补齐B","type":2,"nsfw":false,"rating":{"score":8.2,"rank":12,"total":100}},
                    {"id":105,"name":"S105","nameCN":"补齐C","type":2,"nsfw":false,"rating":{"score":8.3,"rank":13,"total":100}},
                    {"id":106,"name":"S106","nameCN":"补齐D","type":2,"nsfw":false,"rating":{"score":8.4,"rank":14,"total":100}}
                    """
                }
                let json = "{\"data\":[\(items)],\"total\":50}"
                return (Data(json.utf8), StubSearchTransport.response(url: url, status: 200))
            }
            if path == "/p1/search/subjects" {
                let items = (1...12).map { i in
                    "{\"id\":\(200 + i),\"name\":\"K\(i)\",\"nameCN\":\"结果\(i)\",\"type\":2,\"nsfw\":false}"
                }.joined(separator: ",")
                let json = "{\"data\":[\(items)],\"total\":2000}"
                return (Data(json.utf8), StubSearchTransport.response(url: url, status: 200))
            }
            if path == "/p1/search/persons" {
                // 接口无 filter.nsfw，由仓库在本地按 nsfw 过滤
                let json = """
                {"data":[{"id":1,"name":"P1","career":["mangaka"],"nsfw":false},{"id":2,"name":"P2","career":[],"nsfw":true}],"total":2}
                """
                return (Data(json.utf8), StubSearchTransport.response(url: url, status: 200))
            }
            return (Data("{\"data\":[],\"total\":0}".utf8), StubSearchTransport.response(url: url, status: 200))
        }

        let client = APIClient(transport: transport, userAgent: "Chogumi/1.0")
        let repo = SearchRepository(
            subjectAPI: SubjectAPI(client: client),
            nextAPI: NextAPI(client: client),
            database: db,
            nsfwFilter: StaticNsfwFilter(showNsfw: false),
            tokenStore: tokenStore,
            clock: clock
        )

        // 1) 稀疏页补足（日期排序单标签浏览走 GET /p1/subjects）+ 首页缓存复用
        var criteria = tagSearchCriteria(type: .anime, value: "京阿尼", source: .user)!
        criteria.sort = .date
        let first = try await repo.search(criteria: criteria, offset: 0, session: authed, reuseFirstPage: true)
        guard case .success(let page) = first else { return XCTFail("Expected success, got \(first)") }
        XCTAssertEqual(page.items.map(\.id), [101, 103, 104, 105, 106])
        let callCountAfterFirst = transport.recordedRequests.count
        XCTAssertGreaterThan(callCountAfterFirst, 1)

        // TTL 内 reuseFirstPage 命中本地缓存，不发网络
        clock.advance(by: 60_000)
        let second = try await repo.search(criteria: criteria, offset: 0, session: authed, reuseFirstPage: true)
        guard case .success(let cachedPage) = second else { return XCTFail("Expected cached success") }
        XCTAssertEqual(cachedPage.items.map(\.id), [101, 103, 104, 105, 106])
        XCTAssertEqual(transport.recordedRequests.count, callCountAfterFirst)

        // 2) 搜索在 offset 900 + limit 100 达到 1000 上限时 nextOffset 截断为 nil；而浏览不受 1000 上限限制
        let cappedSearch = try await repo.search(
            criteria: SearchCriteria(query: "Frieren", subjectType: .anime),
            offset: 900,
            session: authed
        )
        guard case .success(let cappedResult) = cappedSearch else { return XCTFail("Expected capped result") }
        XCTAssertNil(cappedResult.nextOffset)

        let unlimitedBrowse = try await repo.search(
            criteria: criteria,
            offset: 984,
            session: authed
        )
        guard case .success(let browseResult) = unlimitedBrowse else { return XCTFail("Expected unlimited browse result") }
        XCTAssertEqual(browseResult.nextOffset, 1128)

        // 3) 人物搜索本地 nsfw 过滤
        let persons = try await repo.searchPersons(keyword: "田中", session: authed)
        guard case .success(let personPage) = persons else { return XCTFail("Expected person success") }
        XCTAssertEqual(personPage.items.map(\.id), [1])

        // 4) 搜索历史按会话隔离，切账号清空旧号历史
        _ = try await repo.recordSearch("芙莉莲")
        clock.advance(by: 1)
        _ = try await repo.recordSearch("孤独摇滚")
        if case .success(let history) = try await repo.recentSearches() {
            XCTAssertEqual(history, ["孤独摇滚", "芙莉莲"])
        } else {
            XCTFail("Expected history")
        }

        _ = try await tokenStore.clear()
        let nextPending = try await tokenStore.beginSession(accessToken: "acc2", refreshToken: "ref2")
        let nextAuthed = try await tokenStore.completeSession(nextPending, userId: 8, username: "other")
        _ = try await repo.maintainRecentSearches(session: nextAuthed)
        if case .success(let cleanedHistory) = try await repo.recentSearches() {
            XCTAssertTrue(cleanedHistory.isEmpty)
        } else {
            XCTFail("Expected empty history after account switch")
        }
    }

    func testTagCatalogRepositoryCapFailurePreservationEscapeAndAdultFilter() async throws {
        let clock = MutableClock(1_000_000)
        let db = try CacheDatabase(location: .inMemory)
        let tokenStore = TokenStore(backend: InMemoryTokenStorageBackend())
        let shouldFail = Mutex(false)

        let transport = StubSearchTransport { request, _, _ in
            if shouldFail.withLock({ $0 }) {
                return (Data(), StubSearchTransport.response(url: request.url!, status: 500))
            }
            let comps = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)
            let offset = Int(comps?.queryItems?.first(where: { $0.name == "offset" })?.value ?? "0") ?? 0
            // 总量返回 6000，测试最多拉满 5000 条（50 页 * 100）并含成人向与特殊通配符标签
            var tags: [[String: Any]] = (0..<100).map { i in
                let idx = offset + i
                let name: String = switch idx {
                case 0: "100%_match\\x"
                case 1: "100A_match\\x"
                case 2: "里番"
                default: "tag-\(idx)"
                }
                return ["name": name, "count": 10_000 - idx]
            }
            if offset >= TagCatalogRepository.catalogSize {
                tags = []
            }
            let payload: [String: Any] = ["data": tags, "total": 6000]
            let data = try JSONSerialization.data(withJSONObject: payload)
            return (data, StubSearchTransport.response(url: request.url!, status: 200))
        }

        let repo = TagCatalogRepository(
            nextAPI: NextAPI(client: APIClient(transport: transport, userAgent: "Chogumi/1.0")),
            database: db,
            nsfwFilter: StaticNsfwFilter(showNsfw: false),
            tokenStore: tokenStore,
            clock: clock
        )

        let firstRefresh = try await repo.refreshIfNeeded(type: .anime)
        guard case .success = firstRefresh else { return XCTFail("Expected refresh success, got \(firstRefresh)") }

        // 5000 条上限（每页 100 -> 50 次请求）
        XCTAssertEqual(transport.recordedRequests.count, 50)

        // LIKE 通配符精确转义（不把 100% 匹配成 100A）
        let escapedHits = try await repo.search(type: .anime, keyword: "100%_")
        XCTAssertEqual(escapedHits.map(\.name), ["100%_match\\x"])

        // 明确成人向词在 NSFW 关闭时剔除
        let adultHits = try await repo.search(type: .anime, keyword: "里番")
        XCTAssertTrue(adultHits.isEmpty)

        // 过期后刷新失败仍保留旧快照，不清空已有目录
        clock.advance(by: CacheTTL.tagCatalogRefreshMillis + 1)
        shouldFail.withLock { $0 = true }
        let staleRefresh = try await repo.refreshIfNeeded(type: .anime)
        guard case .success = staleRefresh else { return XCTFail("Expected graceful stale keep") }
        let retainedHits = try await repo.search(type: .anime, keyword: "100%_")
        XCTAssertEqual(retainedHits.map(\.name), ["100%_match\\x"])
    }

    @MainActor
    func testExploreLayoutRepositoryAndPagerShowLRU() async throws {
        let db = try CacheDatabase(location: .inMemory)
        let layoutRepo = ExploreLayoutRepository(database: db)

        let initial = try await layoutRepo.layout(for: .anime)
        XCTAssertEqual(initial, defaultShelfLayout(for: .anime))

        let custom = SearchCriteria(subjectType: .anime, filters: SearchFilters(tags: [.user("赛博朋克")]))
        try await layoutRepo.pin(criteria: custom, name: "赛博专场")
        let updated = try await layoutRepo.layout(for: .anime)
        let pin = try XCTUnwrap(pinnedShelfOf(type: .anime, layout: updated, criteria: custom))
        XCTAssertEqual(pin.name, "赛博专场")

        try await layoutRepo.rename(type: .anime, id: pin.id, name: "重命名后")
        let renamed = try await layoutRepo.layout(for: .anime)
        XCTAssertEqual(pinnedShelfOf(type: .anime, layout: renamed, criteria: custom)?.name, "重命名后")

        try await layoutRepo.reset(type: .anime)
        let resetLayout = try await layoutRepo.layout(for: .anime)
        XCTAssertEqual(resetLayout, defaultShelfLayout(for: .anime))

        // 旧版 SQLite 持久化行（含旧版 style / drawing 字符串）可无损平滑迁移加载，绝不静默丢模块
        let legacyRows = [
            #"{"type":"works","id":"fixed:RANKING","source":{"type":"fixed","shelf":"RANKING"},"style":"CHART","hidden":false}"#,
            #"{"type":"works","id":"preset:奇幻","source":{"type":"preset","presetId":"奇幻","sort":"COLLECTS"},"style":"FOCUS","hidden":false}"#,
            #"{"type":"works","id":"preset:战斗","source":{"type":"preset","presetId":"战斗","sort":"COLLECTS"},"style":"BENTO","hidden":false}"#,
            #"{"type":"works","id":"preset:日常","source":{"type":"preset","presetId":"日常","sort":"COLLECTS"},"style":"DECK","hidden":false}"#,
            #"{"type":"works","id":"preset:剧场版","source":{"type":"preset","presetId":"剧场版","sort":"COLLECTS"},"style":"COVER_FLOW","hidden":false}"#,
            #"{"type":"tiles","id":"tiles:THEME","source":{"type":"fixed","set":"THEME"},"drawing":"STACK","hidden":false}"#,
            #"{"type":"tiles","id":"tiles:DECADE","source":{"type":"fixed","set":"DECADE"},"drawing":"RULER","hidden":false}"#,
            #"{"type":"tiles","id":"tiles:COMPANY","source":{"type":"fixed","set":"COMPANY"},"drawing":"LOGO","hidden":false}"#,
        ]
        try await db.replaceExploreShelfRows(type: SubjectType.anime.rawValue, entriesJSON: legacyRows)
        let migrated = try await layoutRepo.layout(for: .anime)
        XCTAssertEqual(migrated.count, legacyRows.count)
        let migratedStyles: [WorkShelfStyle] = migrated.compactMap {
            if case .works(let entry) = $0 { return entry.style }
            return nil
        }
        XCTAssertEqual(migratedStyles, [.rankingCard, .featurePoster, .curatedHero, .laureateCard, .posterCollage])
        let migratedDrawings: [TileDrawing] = migrated.compactMap {
            if case .tiles(let entry) = $0 { return entry.drawing }
            return nil
        }
        XCTAssertEqual(migratedDrawings, [.cascadeWide, .eraStrip, .logoPlate])

        // Pager.show 在不同 key 间切换时保留 LRU 状态并避免重复打网
        final class Box: @unchecked Sendable { var state = PagedList<String>() }
        let box = Box()
        let fetchedKeys = Mutex<[String]>([])
        let pager = Pager<String, String>(
            read: { box.state },
            write: { $0(&box.state) },
            fetchPage: { offset in
                .success(PagedResult(items: ["item-\(offset)"], total: 1, nextOffset: nil))
            }
        )
        // 测试不同 key show/clear 正常工作
        let scopedPager = Pager<String, String>(
            read: { box.state },
            write: { $0(&box.state) },
            fetchFirstShown: {
                fetchedKeys.withLock { $0.append("shown") }
                return .success(PagedResult(items: ["A", "B"], total: 2, nextOffset: nil))
            },
            fetchPage: { _ in .success(PagedResult(items: ["fallback"], total: 1, nextOffset: nil)) }
        )
        scopedPager.show("key-1")
        for _ in 0..<20 where box.state.items.isEmpty {
            await Task.yield()
        }
        XCTAssertEqual(box.state.items, ["A", "B"])

        scopedPager.show("key-2")
        for _ in 0..<20 where fetchedKeys.withLock({ $0.count }) < 2 {
            await Task.yield()
        }
        // 切回 key-1 命中 8 槽 LRU，无需再次触发 fetchFirstShown
        scopedPager.show("key-1")
        XCTAssertEqual(box.state.items, ["A", "B"])
        XCTAssertEqual(fetchedKeys.withLock { $0.count }, 2)

        scopedPager.clear()
        XCTAssertTrue(box.state.items.isEmpty)
        _ = pager
    }
}
