import ChogumiModel
import ChogumiNetwork
import XCTest

private struct VoiceDownloadStub: HTTPFileDownloadTransport {
    func download(
        _ request: URLRequest, options: HTTPFileDownloadOptions,
        onResponse: @escaping @Sendable (HTTPURLResponse, Int64?) -> Void,
        onChunk: @escaping @Sendable (Data) throws -> Void
    ) async throws -> HTTPURLResponse {
        let url = try XCTUnwrap(request.url)
        XCTAssertEqual(url.host(), "up.ry.mk")
        XCTAssertFalse(request.httpShouldHandleCookies)
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        XCTAssertEqual(options.maxRedirects, 0)
        let response = StubHTTPTransport.response(url: url, status: 200)
        onResponse(response, nil)
        try onChunk(Data([1, 2]))
        try onChunk(url.lastPathComponent == "large" ? Data(count: 4 * 1024 * 1024) : Data([3]))
        return response
    }
}

final class DollarsAPITests: XCTestCase {
    func testOAuthOpensOnlyFromTheSiteAndNeverReusesState() throws {
        let flow = DollarsOAuth()
        XCTAssertNotEqual(flow.state, DollarsOAuth().state)
        let url = try XCTUnwrap(flow.startURL)
        let start = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(url.host(), "auth.ry.mk")
        XCTAssertEqual(url.path, "/api/auth/bangumi/start")
        XCTAssertEqual(start.queryItems?.first(where: { $0.name == "state" })?.value, flow.state)
        XCTAssertEqual(start.queryItems?.first(where: { $0.name == "origin" })?.value, BangumiSite.webBaseURL.absoluteString)
        XCTAssertTrue(DollarsOAuth.allows(url))
        XCTAssertTrue(DollarsOAuth.isOpener(URL(string: "https://bgm.tv/")))
        XCTAssertFalse(DollarsOAuth.isOpener(URL(string: "https://bgm.tv/login")))
        for value in ["http://bgm.tv", "https://bgm.tv:443/", "https://auth.ry.mk.example.org",
                      "https://example.org@auth.ry.mk/", "https://bgm.tv.evil.example/", "file:///test"] {
            XCTAssertFalse(DollarsOAuth.allows(try XCTUnwrap(URL(string: value))))
        }
    }

    func testOAuthUsesExchangeOnlyOnceAndRevisionsUseTheComponentCredential() async throws {
        let transport = StubHTTPTransport { request, follow, index in
            let url = try XCTUnwrap(request.url)
            XCTAssertEqual(url.host(), "rd.ry.mk")
            XCTAssertFalse(follow)
            XCTAssertFalse(request.httpShouldHandleCookies)
            XCTAssertNil(request.value(forHTTPHeaderField: "Cookie"))
            let auth = request.value(forHTTPHeaderField: "Authorization")
            let body = try request.httpBody.map { try JSONDecoder().decode([String: String].self, from: $0) }
            let json: String
            switch index {
            case 0:
                XCTAssertEqual(request.httpMethod, "POST")
                XCTAssertEqual(url.path, "/api/v1/auth/token-login")
                XCTAssertNil(auth)
                XCTAssertEqual(body, ["token": "popup"])
                json = #"{"status":true,"token":"component","user":{"id":42}}"#
            case 1:
                XCTAssertEqual(request.httpMethod, "GET")
                XCTAssertEqual(url.path, "/api/v1/auth/me")
                XCTAssertEqual(auth, "Bearer component")
                json = #"{"status":true,"user":{"id":"42","nickname":"本人"}}"#
            default:
                XCTAssertEqual(request.httpMethod, index == 2 ? "PUT" : "DELETE")
                XCTAssertEqual(url.path, "/api/v1/messages/87")
                XCTAssertEqual(auth, "Bearer component")
                XCTAssertEqual(body, index == 2 ? ["content": "新正文"] : nil)
                json = #"{"status":true}"#
            }
            return (Data(json.utf8), StubHTTPTransport.response(url: url, status: 200))
        }
        let api = ReDollarsAPI(transport: transport)
        let token = try await api.exchange("popup", viewer: 42)
        let name = try await api.authorize(token: token, viewer: 42)
        XCTAssertEqual(name, "本人")
        try await api.revise(id: 87, content: " 新正文 ", token: token)
        try await api.revise(id: 87, content: nil, token: token)
        XCTAssertEqual(transport.recordedRequests.count, 4)
    }

    func testRejectWrongIdentityInvalidCredentialAndNegativeReceipts() async throws {
        let payloads = [
            #"{"status":true,"token":"wrong","user":{"id":77}}"#,
            #"{"status":true,"token":"has space","user":{"id":42}}"#,
            #"{"status":true,"user":{"id":42}}"#,
            #"{"status":false}"#
        ]
        let transport = StubHTTPTransport { request, _, index in
            (Data(payloads[index].utf8), StubHTTPTransport.response(url: request.url!, status: 200))
        }
        let api = ReDollarsAPI(transport: transport)
        for index in 0..<6 {
            do {
                switch index {
                case 0...2: _ = try await api.exchange("popup", viewer: 42)
                case 3: try await api.revise(id: 10, content: nil, token: "ok")
                case 4: try await api.revise(id: 0, content: nil, token: "ok")
                default: try await api.revise(id: 10, content: "  ", token: "ok")
                }
                XCTFail("不应接受异常授权或写入结果")
            } catch { XCTAssertEqual(error as? Failure, .badResponse) }
        }
        XCTAssertEqual(transport.recordedRequests.count, 4)
    }

    func testEditedAndDeletedRowsAreDistinct() async throws {
        let json = """
        [{"id":7,"uid":42,"message":"已改","timestamp":10,"edited_at":"2026-12-26"},
         {"id":8,"uid":42,"message":"原文","timestamp":11,"edited_at":null},
         {"id":9,"uid":42,"is_deleted":true,"timestamp":12,"edited_at":13,"reactions":[{"user_id":42,"emoji":"(bgm67)"}]}]
        """
        let transport = StubHTTPTransport { request, _, _ in
            (Data(json.utf8), StubHTTPTransport.response(url: request.url!, status: 200))
        }
        let rows = try await ReDollarsAPI(transport: transport).messages(after: nil, before: nil)
        XCTAssertEqual(rows.map(\.edited), [true, false, false])
        XCTAssertTrue(rows[2].removed)
        XCTAssertTrue(rows[2].reactions.isEmpty)
    }

    func testSiteAndComponentKeepOneQuotedMessageAndOneLayerOfEntities() async throws {
        let site = #"[{"id":"msg_0012-3","uid":42,"timestamp":99,"msg":"[quote=4][/quote]a&amp;b&nbsp;&amp;lt;"}]"#
        let component = #"[{"db_id":87,"bangumi_id":"00123","uid":"42","timestamp":"99","message":"[quote=4][/quote]a&b &lt;","reactions":[{"user_id":"7","emoji":"(bgm67)","nickname":"小七","avatar":"/user/l/7.jpg"},{"user_id":1}]}]"#
        let transport = StubHTTPTransport { request, _, index in
            (Data((index == 0 ? site : component).utf8), StubHTTPTransport.response(url: request.url!, status: 200))
        }
        let origin = try await WebSessionAPI(transport: transport).dollars(session: WebSession(cookie: "test"), since: 0)
        let current = try await ReDollarsAPI(transport: transport).messages(after: nil, before: nil)
        let first = try XCTUnwrap(origin.first)
        let second = try XCTUnwrap(current.first)
        XCTAssertEqual(first.id, "00123")
        XCTAssertEqual(first.id, second.id)
        XCTAssertEqual(first.body, "[quote=4][/quote]a&b &lt;")
        XCTAssertEqual(first.body, second.body)
        XCTAssertEqual(second.reactions.count, 1)
        XCTAssertEqual(second.reactions[7]?.nickname, "小七")
        XCTAssertEqual(second.reactions[7]?.code, "(bgm67)")
        XCTAssertEqual(second.reactions[7]?.avatar, "https://lain.bgm.tv/pic/user/l/7.jpg")
        XCTAssertEqual(BgmWeb.dollarsAvatar("00/00/42.jpg"), "https://lain.bgm.tv/pic/user/m/00/00/42.jpg")
        XCTAssertEqual(BgmWeb.dollarsAvatar("/pic/user/m/42.jpg"), "https://lain.bgm.tv/pic/user/m/42.jpg")
        XCTAssertNil(BgmWeb.dollarsAvatar("https://example.org/1.jpg"))
    }

    func testComponentAcceptsMessageEnvelopeAndFallbackRoomID() async throws {
        let payload = #"{"messages":[{"id":88,"uid":42,"timestamp":99,"message":"原文"}]}"#
        let transport = StubHTTPTransport { request, _, _ in
            (Data(payload.utf8), StubHTTPTransport.response(url: request.url!, status: 200))
        }
        let rows = try await ReDollarsAPI(transport: transport).messages(after: nil, before: nil)
        XCTAssertEqual(rows.first?.roomID, 88)
        XCTAssertEqual(rows.first?.id, "rd-88")
    }

    func testVoiceAndReactionsUseOnlyComponentServices() async throws {
        let transport = StubHTTPTransport { req, follow, index in
            let url = try XCTUnwrap(req.url)
            XCTAssertFalse(follow)
            XCTAssertFalse(req.httpShouldHandleCookies)
            XCTAssertEqual(req.httpMethod, "POST")
            if index == 0 {
                XCTAssertEqual(url.absoluteString, "https://rd.ry.mk/api/v1/messages/33/reactions")
                XCTAssertEqual(req.value(forHTTPHeaderField: "Authorization"), "Bearer fixture")
                return (Data(#"{"status":true}"#.utf8), StubHTTPTransport.response(url: url, status: 200))
            }
            XCTAssertEqual(url.absoluteString, "https://up.ry.mk/api/upload/file")
            XCTAssertNil(req.value(forHTTPHeaderField: "Authorization"))
            return (Data(#"{"status":true,"data":{"url":"/clip.m4a"}}"#.utf8), StubHTTPTransport.response(url: url, status: 200))
        }
        let api = ReDollarsAPI(transport: transport, download: VoiceDownloadStub())
        try await api.react(id: 33, emoji: "👀", token: "fixture", viewer: 42, nickname: "用户")
        let tag = try await api.upload(Data([1]), audio: true, token: "fixture")
        XCTAssertEqual(tag, "[audio]https://up.ry.mk/clip.m4a[/audio]")
        let sample = try await api.voice(XCTUnwrap(URL(string: "https://up.ry.mk/clip.m4a")))
        XCTAssertEqual(sample, Data([1, 2, 3]))
        for address in ["https://other.example/clip.m4a", "https://up.ry.mk/large"] {
            do {
                _ = try await api.voice(XCTUnwrap(URL(string: address)))
                XCTFail("应拒绝其他来源和超限文件")
            } catch {
                XCTAssertEqual(error as? Failure, .badResponse)
            }
        }
    }

    func testComponentIdentityAndAuthenticationStaySeparateFromTheSite() async throws {
        let transport = StubHTTPTransport { request, follow, index in
            XCTAssertFalse(follow)
            XCTAssertFalse(request.httpShouldHandleCookies)
            XCTAssertNil(request.value(forHTTPHeaderField: "Cookie"))
            let url = try XCTUnwrap(request.url)
            XCTAssertEqual(url.host, "rd.ry.mk")
            if index == 0 {
                XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
                XCTAssertTrue(url.query?.contains("before_id=55") == true)
                let row = #"[{"id":33,"bangumi_id":"00123","uid":"0","timestamp":"22","message":"[quote=4][/quote]好","reply_to_id":4,"reactions":[{"emoji":"👀","user_id":42}]}]"#
                return (Data(row.utf8), StubHTTPTransport.response(url: url, status: 200))
            }
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer fixture")
            return (Data(#"{"status":true,"user":{"id":"42","nickname":"昵称"}}"#.utf8), StubHTTPTransport.response(url: url, status: 200))
        }
        let api = ReDollarsAPI(transport: transport)
        let rows = try await api.messages(after: nil, before: 55)
        XCTAssertEqual(rows.first?.id, "00123")
        XCTAssertEqual(rows.first?.roomID, 33)
        XCTAssertEqual(rows.first?.uid, 0)
        XCTAssertEqual(rows.first?.replyTo, 4)
        XCTAssertEqual(rows.first?.reactions[42]?.code, "👀")
        let name = try await api.authorize(token: "fixture", viewer: 42)
        XCTAssertEqual(name, "昵称")
        do {
            _ = try await api.authorize(token: "fixture", viewer: 7)
            XCTFail("必须拒绝其他账号的令牌")
        } catch {
            XCTAssertEqual(error as? Failure, .badResponse)
        }
    }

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
