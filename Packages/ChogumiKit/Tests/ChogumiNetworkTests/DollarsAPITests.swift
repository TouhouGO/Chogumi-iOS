import ChogumiModel
import ChogumiNetwork
import XCTest

final class DollarsAPITests: XCTestCase {
    func testRawAndHTMLBatchesAndSingleFieldWrite() async throws {
        let first = #"[{"msg":"[b]你好[/b]\n\n(bgm38)","id":"12345678901234567","uid":"42","timestamp":99},{"id":12,"uid":7,"timestamp":99,"msg":"<span style=\"font-weight:bold\">文字</span>","is_html":1}]"#
        let transport = StubHTTPTransport { request, followRedirects, index in
            XCTAssertFalse(followRedirects)
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-Requested-With"), "XMLHttpRequest")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Referer"), "https://bgm.tv/dollars")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Cookie"), "chii_auth=test")
            return (Data((index == 0 ? first : "null").utf8), StubHTTPTransport.response(url: request.url!, status: 200))
        }
        let api = WebSessionAPI(transport: transport)
        let session = WebSession(cookie: "chii_auth=test")
        let batch = try await api.dollars(session: session, since: 0)
        XCTAssertEqual(batch.first?.id, "12345678901234567")
        XCTAssertEqual(batch.first?.body, "[b]你好[/b]\n\n(bgm38)")
        XCTAssertEqual(batch.last?.body, "[b]文字[/b]")
        let empty = try await api.dollars(session: session, since: 98)
        XCTAssertTrue(empty.isEmpty)
        try await api.postDollars(session: session, text: "a+b&c") {}
        let requests = transport.recordedRequests.map(\.urlRequest)
        XCTAssertEqual(requests.compactMap { $0.url?.query }, ["since_id=0", "since_id=98", "ajax=1"])
        XCTAssertEqual(requests.last?.httpMethod, "POST")
        XCTAssertEqual(String(decoding: requests.last?.httpBody ?? Data(), as: UTF8.self), "message=a%2Bb%26c")
    }

    func testZeroUIDMessagesArePreservedInMixedBatches() async throws {
        let body = """
            [
                {"id":"a","uid":"42","timestamp":100,"msg":"前"},
                {"id":"bot_1","uid":0,"nickname":"Bangumi娘","timestamp":101,"msg":"(bgm38)","is_html":0},
                {"id":"bot_2","uid":"0","nickname":"Bangumi娘","timestamp":101,"msg":"通知"},
                {"id":"b","uid":7,"timestamp":102,"msg":"后"}
            ]
            """
        let transport = StubHTTPTransport { request, _, _ in
            (Data(body.utf8), StubHTTPTransport.response(url: request.url!, status: 200))
        }
        let api = WebSessionAPI(transport: transport)
        let rows = try await api.dollars(session: WebSession(cookie: "chii_auth=test"), since: 0)
        XCTAssertEqual(rows.map(\.uid), [42, 0, 0, 7])
        XCTAssertEqual(rows.map(\.body), ["前", "(bgm38)", "通知", "后"])
        XCTAssertEqual(rows[1].nickname, "Bangumi娘")
    }

    func testWrongResponsesAndChangedSessionNeverAdvanceOrPost() async throws {
        let invalid = [
            "<html>登录</html>", "[{}]", "{}",
            #"[{"id":"x","uid":-1,"timestamp":100,"msg":"x"}]"#,
            #"[{"id":"x","uid":null,"timestamp":100,"msg":"x"}]"#,
            #"[{"id":"x","timestamp":100,"msg":"x"}]"#,
            #"[{"id":"x","uid":0,"timestamp":0,"msg":"x"}]"#,
            #"[{"id":"x","uid":0,"timestamp":100,"msg":null}]"#
        ]
        let transport = StubHTTPTransport { request, _, index in
            let body = invalid[index]
            return (Data(body.utf8), StubHTTPTransport.response(url: request.url!, status: 200))
        }
        let api = WebSessionAPI(transport: transport)
        let session = WebSession(cookie: "chii_auth=test")
        for _ in invalid {
            do {
                _ = try await api.dollars(session: session, since: 0)
                XCTFail("无效响应不应清空消息")
            } catch {
                XCTAssertEqual(error as? Failure, .badResponse)
            }
        }
        do {
            try await api.postDollars(session: session, text: "test") { throw Failure.sessionChanged }
            XCTFail("换号后不应发出请求")
        } catch {
            XCTAssertEqual(error as? Failure, .sessionChanged)
        }
        XCTAssertEqual(transport.recordedRequests.count, invalid.count)
    }
}
