import ChogumiModel
import ChogumiNetwork
import Synchronization
import XCTest

final class SubjectDetailAndHomeNetworkTests: XCTestCase {
    func testWebPageAPIParsesChartSetsAndRetriesColdPage502() async throws {
        let attempts = Mutex(0)
        let capturedAuthHeaders = Mutex<[String?]>([])
        let sleepCalls = Mutex<[UInt64]>([])

        let html = """
        <html><head></head><body><script>
        var note = "brace } inside string";
        var CHART_SETS = {
            "interest_type": {
                "title": "hello } \\"world\\"",
                "data": [
                    {"title": 10, "2": 30, "3": 12, "flag": true},
                    {"title": 1, "2": 5},
                    {"title": 11, "2": 99}
                ]
            },
            "airdate": {
                "data": [
                    {"title": 8, "1": 4, "3": 25}
                ]
            }
        };
        </script></body></html>
        """

        let transport = StubHTTPTransport { request, _, _ in
            let current = attempts.withLock { n -> Int in
                n += 1
                return n
            }
            capturedAuthHeaders.withLock { $0.append(request.value(forHTTPHeaderField: "Authorization")) }
            if current <= 2 {
                return (Data("Bad Gateway".utf8), StubHTTPTransport.response(url: request.url!, status: 502))
            }
            return (Data(html.utf8), StubHTTPTransport.response(url: request.url!, status: 200))
        }

        let client = APIClient(transport: transport, userAgent: "Chogumi/test")
        let api = WebPageAPI(
            client: client,
            retryDelayMillis: 10,
            maxAttempts: 5,
            sleepMillis: { delay in sleepCalls.withLock { $0.append(delay) } }
        )

        let charts = try await api.getSubjectStatsCharts(subjectId: 400602)
        XCTAssertEqual(attempts.withLock { $0 }, 3)
        XCTAssertEqual(sleepCalls.withLock { $0 }, [10, 10])
        XCTAssertEqual(capturedAuthHeaders.withLock { $0 }, [nil, nil, nil])
        XCTAssertEqual(charts["interest_type"]?.counts["2"], [5, 0, 0, 0, 0, 0, 0, 0, 0, 30])
        XCTAssertEqual(charts["interest_type"]?.counts["3"], [0, 0, 0, 0, 0, 0, 0, 0, 0, 12])
        XCTAssertNil(charts["interest_type"]?.counts["flag"])
        XCTAssertEqual(charts["airdate"]?.counts["1"], [0, 0, 0, 0, 0, 0, 0, 4, 0, 0])
        XCTAssertEqual(charts["airdate"]?.counts["3"], [0, 0, 0, 0, 0, 0, 0, 25, 0, 0])

        // 缺少 CHART_SETS 时必须抛出 badResponse
        XCTAssertThrowsError(try WebPageAPI.parseStatsCharts(html: "<html><body>no chart</body></html>")) { error in
            XCTAssertEqual(error as? Failure, .badResponse)
        }
    }

    func testWebHTMLParserSinglePassUnescapePreventsDoubleDecoding() {
        XCTAssertEqual(
            WebHTMLParser.unescapeHTMLEntities("&amp;lt;b&amp;gt; &quot;A&#39;B&quot; &#x4E2D;&nbsp;&apos;"),
            "&lt;b&gt; \"A'B\" 中\u{00A0}'"
        )
        // 无效码点保留原文
        XCTAssertEqual(WebHTMLParser.unescapeHTMLEntities("&#99999999;"), "&#99999999;")
    }

    func testNextAPIAndSubjectAPIEndpointsAndAuthHeaderOmission() async throws {
        let recorded = Mutex<[URLRequest]>([])
        let transport = StubHTTPTransport { request, _, _ in
            recorded.withLock { $0.append(request) }
            let path = request.url?.path ?? ""
            if path == "/p1/home" {
                // 包含未映射的大块字段（timeline/calendar），仅解析 progress
                let json = #"{"progress":[],"timeline":[{"id":1}],"calendar":{"1":[]}}"#
                return (Data(json.utf8), StubHTTPTransport.response(url: request.url!, status: 200))
            }
            if path == "/p1/subjects/100/relations" || path == "/p1/subjects/100/recs" || path == "/p1/me/friends/subject-collections" {
                let json = #"{"data":[],"total":0}"#
                return (Data(json.utf8), StubHTTPTransport.response(url: request.url!, status: 200))
            }
            if path == "/v0/subjects/100/persons" {
                let json = #"[{"id":7,"name":"Studio","type":2,"career":["producer"],"relation":"动画制作","eps":""}]"#
                return (Data(json.utf8), StubHTTPTransport.response(url: request.url!, status: 200))
            }
            return (Data(), StubHTTPTransport.response(url: request.url!, status: 204))
        }

        let client = APIClient(transport: transport, userAgent: "Chogumi/test")
        let nextAPI = NextAPI(client: client)
        let subjectAPI = SubjectAPI(client: client)

        let home = try await nextAPI.getHome(accessToken: nil)
        XCTAssertTrue(home.progress.isEmpty)
        _ = try await nextAPI.getSubjectRelations(subjectId: 100, offprint: true, limit: 100, offset: 0)
        _ = try await nextAPI.getSubjectRecs(subjectId: 100)
        _ = try await nextAPI.getFriendsSubjectCollections(subjectType: 2, limit: 10, accessToken: "tok_1")
        try await nextAPI.setSubjectCollectReaction(collectId: 55, value: 140, accessToken: "tok_1")
        try await nextAPI.setEpisodeCommentReaction(commentId: 66, value: nil, accessToken: "tok_1")
        let persons = try await subjectAPI.getPersons(subjectId: 100)
        XCTAssertEqual(persons.first?.relation, "动画制作")

        let reqs = recorded.withLock { $0 }
        XCTAssertNil(reqs[0].value(forHTTPHeaderField: "Authorization"))
        XCTAssertTrue(reqs[1].url?.query?.contains("offprint=true") == true)
        XCTAssertTrue(reqs[2].url?.query?.contains("limit=10") == true)
        XCTAssertTrue(reqs[3].url?.query?.contains("subjectType=2") == true)
        XCTAssertEqual(reqs[3].value(forHTTPHeaderField: "Authorization"), "Bearer tok_1")
        XCTAssertEqual(reqs[4].httpMethod, "PUT")
        XCTAssertEqual(reqs[4].url?.path, "/p1/subjects/-/collects/55/like")
        XCTAssertEqual(String(data: reqs[4].httpBody ?? Data(), encoding: .utf8), #"{"value":140}"#)
        XCTAssertEqual(reqs[5].httpMethod, "DELETE")
        XCTAssertEqual(reqs[5].url?.path, "/p1/episodes/-/comments/66/like")

        XCTAssertEqual(BgmWeb.subjectStatsURL(id: 42).absoluteString, "https://bgm.tv/subject/42/stats")
        XCTAssertEqual(
            BgmWeb.userAvatarURL(username: "alice")?.absoluteString,
            "https://api.bgm.tv/v0/users/alice/avatar?type=large"
        )
        XCTAssertNil(BgmWeb.userAvatarURL(username: "   "))
    }
}
