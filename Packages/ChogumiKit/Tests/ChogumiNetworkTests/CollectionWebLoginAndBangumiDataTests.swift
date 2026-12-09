import ChogumiModel
import ChogumiNetwork
import XCTest

final class CollectionWebLoginAndBangumiDataTests: XCTestCase {
    func testCollectionAPIPatch404TranslatesBut400PreservesHTTPStatus() async throws {
        let transport = StubHTTPTransport { request, _, index in
            let url = request.url ?? BangumiSite.apiV0BaseURL
            if index == 0 {
                return (Data("{}".utf8), StubHTTPTransport.response(url: url, status: 404))
            }
            return (Data(#"{"title":"Bad Request"}"#.utf8), StubHTTPTransport.response(url: url, status: 400))
        }
        let client = APIClient(transport: transport, userAgent: "Chogumi/test")
        let api = CollectionAPI(client: client)

        do {
            try await api.patchCollection(subjectId: 100, body: V0CollectionModifyDTO(type: 3), accessToken: "tok")
            XCTFail("Expected CollectionNotCollectedError")
        } catch is CollectionNotCollectedError {
            // Expected
        }

        do {
            try await api.patchCollection(subjectId: 100, body: V0CollectionModifyDTO(epStatus: 1), accessToken: "tok")
            XCTFail("Expected HTTPStatusError(400)")
        } catch let error as HTTPStatusError {
            XCTAssertEqual(error.statusCode, 400)
        }
    }

    func testSubjectEpisodesAndBatchEndpointsUseVerifiedPaths() async throws {
        let transport = StubHTTPTransport { request, _, index in
            let url = request.url ?? BangumiSite.apiV0BaseURL
            if index == 0 {
                let body = #"{"total":1,"limit":100,"offset":0,"data":[{"id":501,"subject_id":88,"type":0,"name":"Ep1","name_cn":"第一话","sort":1.0,"airdate":"2026-10-01"}]}"#
                return (Data(body.utf8), StubHTTPTransport.response(url: url, status: 200))
            }
            return (Data(), StubHTTPTransport.response(url: url, status: 204))
        }
        let client = APIClient(transport: transport, userAgent: "Chogumi/test")
        let subjectAPI = SubjectAPI(client: client)
        let collectionAPI = CollectionAPI(client: client)

        let page = try await subjectAPI.getEpisodes(subjectId: 88, accessToken: "tok")
        XCTAssertEqual(page.data.count, 1)
        XCTAssertEqual(page.data.first?.id, 501)

        try await collectionAPI.patchEpisodeBatch(subjectId: 88, episodeIds: [501, 502], type: 2, accessToken: "tok")

        let recorded = transport.recordedRequests
        XCTAssertEqual(recorded.count, 2)
        XCTAssertEqual(recorded[0].urlRequest.url?.path, "/v0/episodes")
        XCTAssertTrue(recorded[0].urlRequest.url?.query?.contains("subject_id=88") == true)
        XCTAssertEqual(recorded[1].urlRequest.url?.path, "/v0/users/-/collections/88/episodes")
        XCTAssertEqual(recorded[1].urlRequest.httpMethod, "PATCH")
        let bodyText = String(data: recorded[1].urlRequest.httpBody ?? Data(), encoding: .utf8) ?? ""
        XCTAssertTrue(bodyText.contains(#""episode_id":[501,502]"#))
    }

    func testWebLoginAPIFullFlowAndRejectionParsing() async throws {
        let transport = StubHTTPTransport { request, followRedirects, index in
            XCTAssertFalse(followRedirects)
            let url = request.url ?? BangumiSite.webBaseURL
            switch index {
            case 0: // GET /login
                return (
                    Data(#"<form action="/FollowTheRabbit" method="post"><input type="hidden" name="formhash" value="fh999"></form>"#.utf8),
                    StubHTTPTransport.response(url: url, status: 200, headers: ["Set-Cookie": "chii_sid=init123; Path=/"])
                )
            case 1: // GET /signup/captcha
                return (
                    Data([0x47, 0x49, 0x46]),
                    StubHTTPTransport.response(url: url, status: 200, headers: ["Set-Cookie": "chii_sec_id=cap456; Path=/"])
                )
            case 2: // POST /FollowTheRabbit
                return (
                    Data(),
                    StubHTTPTransport.response(
                        url: url,
                        status: 302,
                        headers: [
                            "Location": "/",
                            "Set-Cookie": "chii_auth=auth789; Domain=.bgm.tv; Path=/; Secure, chii_sec_id=deleted; Path=/",
                        ]
                    )
                )
            case 3: // GET https://next.bgm.tv/oauth/authorize -> authorize form
                return (
                    Data(#"<form method="post" action="/oauth/authorize?client_id=bgm_client"><input type="hidden" name="formhash" value="fh999"><input type="submit" name="submit" value="授权"></form>"#.utf8),
                    StubHTTPTransport.response(url: url, status: 200)
                )
            default: // POST https://next.bgm.tv/oauth/authorize -> 302 callback with code
                return (
                    Data(),
                    StubHTTPTransport.response(
                        url: url,
                        status: 302,
                        headers: ["Location": "chogumi://oauth/callback?code=auth_code_42&state=st1"]
                    )
                )
            }
        }
        let config = AuthConfig(
            clientId: "bgm_client",
            clientSecret: "bgm_secret",
            redirectURI: "chogumi://oauth/callback"
        )
        let webLoginAPI = WebLoginAPI(transport: transport, config: config)
        let authAPI = AuthAPI(client: APIClient.tokenClient(transport: transport, appVersion: "1.0"), config: config)

        let attempt = try await webLoginAPI.start()
        XCTAssertEqual(attempt.formhash, "fh999")
        let gif = try await webLoginAPI.captcha(attempt: attempt)
        XCTAssertEqual(gif, Data([0x47, 0x49, 0x46]))
        try await webLoginAPI.signIn(attempt: attempt, email: "u@example.com", password: "pw", captcha: "abcd")
        XCTAssertTrue(attempt.cookieHeader.contains("chii_auth=auth789"))
        XCTAssertFalse(attempt.cookieHeader.contains("chii_sec_id"))

        let authURL = authAPI.authorizeURL(state: "st1")
        let code = try await webLoginAPI.authorize(attempt: attempt, authorizeURL: authURL)
        XCTAssertEqual(code, "auth_code_42")

        XCTAssertEqual(
            WebHTMLParser.signInRejection(in: "<div>15 分钟内您将不能登录本站</div>"),
            .loginTooManyAttempts
        )
        XCTAssertEqual(
            WebHTMLParser.signInRejection(in: #"<div class="message"><p class="text">验证码错误</p></div>"#),
            .loginCaptchaWrong
        )
        XCTAssertEqual(
            WebHTMLParser.signInRejection(in: #"<div class="message"><p class="text">您的密码不正确</p></div>"#),
            .loginCredentialsWrong
        )
    }

    func testBangumiDataAPIHandles304AndTextPlainJSON() async throws {
        let payload = #"{"items":[{"begin":"2026-10-01T15:00:00.000Z","broadcast":"R/2026-10-01T15:00:00.000Z/P7D","sites":[{"site":"bangumi","id":"400602"}]}]}"#
        let transport = StubHTTPTransport { request, _, index in
            let url = request.url ?? NetworkConstants.bangumiDataURL
            if index == 0 {
                return (
                    Data(payload.utf8),
                    StubHTTPTransport.response(
                        url: url,
                        status: 200,
                        headers: ["Content-Type": "text/plain; charset=utf-8", "ETag": #"W/"abc123""#]
                    )
                )
            }
            return (Data(), StubHTTPTransport.response(url: url, status: 304))
        }
        let client = APIClient(transport: transport, userAgent: "Chogumi/test")
        let api = BangumiDataAPI(client: client)

        let first = try await api.getData(etag: nil)
        guard case .fresh(let items, let etag) = first else {
            return XCTFail("Expected .fresh")
        }
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(etag, #"W/"abc123""#)

        let second = try await api.getData(etag: etag)
        XCTAssertEqual(second, .notModified)

        let recorded = transport.recordedRequests
        XCTAssertNil(recorded[0].urlRequest.value(forHTTPHeaderField: "Authorization"))
        XCTAssertEqual(recorded[1].urlRequest.value(forHTTPHeaderField: "If-None-Match"), #"W/"abc123""#)
    }

    func testOAuthTokenResponseSiblingWireDTOsAndConfirmationFormResilience() throws {
        let decoder = bangumiJSONDecoder()

        // 1. OAuth /oauth/access_token 真实返回：authorization_code 下 user_id 为整数，refresh_token 下省略 user_id
        let authCodeJSON = Data(
            #"{"access_token":"at_live_1","expires_in":604800,"token_type":"Bearer","scope":null,"refresh_token":"rt_live_1","user_id":854123}"#
                .utf8
        )
        let authToken = try decoder.decode(TokenResponseDTO.self, from: authCodeJSON)
        XCTAssertEqual(authToken.accessToken, "at_live_1")
        XCTAssertEqual(authToken.expiresIn, 604_800)
        XCTAssertEqual(authToken.tokenType, "Bearer")
        XCTAssertNil(authToken.scope)
        XCTAssertEqual(authToken.refreshToken, "rt_live_1")
        XCTAssertEqual(authToken.userId, "854123")

        let stringIdJSON = Data(
            #"{"access_token":"at_str","expires_in":"3600","refresh_token":"rt_str","user_id":"42"}"#
                .utf8
        )
        let stringIdToken = try decoder.decode(TokenResponseDTO.self, from: stringIdJSON)
        XCTAssertEqual(stringIdToken.userId, "42")
        XCTAssertEqual(stringIdToken.expiresIn, 3_600)

        let refreshJSON = Data(
            #"{"access_token":"at_refreshed","expires_in":604800,"token_type":"Bearer","scope":null,"refresh_token":"rt_refreshed"}"#
                .utf8
        )
        let refreshedToken = try decoder.decode(TokenResponseDTO.self, from: refreshJSON)
        XCTAssertEqual(refreshedToken.accessToken, "at_refreshed")
        XCTAssertEqual(refreshedToken.refreshToken, "rt_refreshed")
        XCTAssertEqual(refreshedToken.userId, "")

        // 2. 兄弟 Wire DTO 缺省/null 字段与数值型 Wiki Infobox 容错
        let pagedTags = try decoder.decode(
            P1PagedDTO<P1SubjectTagDTO>.self,
            from: Data(#"{"data":[{"name":"科幻"}],"total":null}"#.utf8)
        )
        XCTAssertEqual(pagedTags.total, 0)
        XCTAssertEqual(pagedTags.data, [P1SubjectTagDTO(name: "科幻", count: 0)])

        let subjectImages = try decoder.decode(
            P1SubjectImagesDTO.self,
            from: Data(#"{"large":"https://lain.bgm.tv/pic/cover/l/a.jpg","medium":null}"#.utf8)
        )
        XCTAssertEqual(subjectImages.large, "https://lain.bgm.tv/pic/cover/l/a.jpg")
        XCTAssertEqual(subjectImages.common, "")
        XCTAssertEqual(subjectImages.medium, "")

        let personImages = try decoder.decode(
            P1PersonImagesDTO.self,
            from: Data(#"{"grid":"https://lain.bgm.tv/pic/crt/g/b.jpg"}"#.utf8)
        )
        XCTAssertEqual(personImages.grid, "https://lain.bgm.tv/pic/crt/g/b.jpg")
        XCTAssertEqual(personImages.large, "")

        let privacy = try decoder.decode(
            P1PrivacyPreferencesDTO.self,
            from: Data(#"{"showNsfwSubject":true}"#.utf8)
        )
        XCTAssertTrue(privacy.showNsfwSubject)
        XCTAssertFalse(privacy.canSetNsfwSubject)
        XCTAssertFalse(privacy.allowNsfw)

        let p1Infobox = try decoder.decode(
            [P1InfoboxValueDTO].self,
            from: Data(#"[{"k":"身高","v":165},{"k":null,"v":48.5},{"v":null},{"k":"CV","v":"种崎敦美"}]"#.utf8)
        )
        XCTAssertEqual(
            p1Infobox,
            [
                P1InfoboxValueDTO(k: "身高", v: "165"),
                P1InfoboxValueDTO(k: nil, v: "48.5"),
                P1InfoboxValueDTO(k: nil, v: ""),
                P1InfoboxValueDTO(k: "CV", v: "种崎敦美"),
            ]
        )

        let v0Infobox = try decoder.decode(
            [V0InfoboxItemDTO].self,
            from: Data(#"[{"key":"话数","value":28},{"key":"年份","value":[{"v":2023}]}]"#.utf8)
        )
        XCTAssertEqual(v0Infobox.count, 2)
        XCTAssertEqual(v0Infobox[0].value, .text("28"))
        XCTAssertEqual(v0Infobox[1].value, .list([V0InfoboxEntryDTO(k: nil, v: "2023")]))

        let indexStats = try decoder.decode(P1UserIndexStatsDTO.self, from: Data(#"{"create":3}"#.utf8))
        XCTAssertEqual(indexStats, P1UserIndexStatsDTO(create: 3, collect: 0))
        let monoStats = try decoder.decode(P1UserMonoStatsDTO.self, from: Data(#"{}"#.utf8))
        XCTAssertEqual(monoStats, P1UserMonoStatsDTO(character: 0, person: 0))
        let service = try decoder.decode(P1UserNetworkServiceDTO.self, from: Data(#"{"name":"psn","account":"bgm_user"}"#.utf8))
        XCTAssertEqual(service.title, "")
        XCTAssertEqual(service.account, "bgm_user")
        let homepage = try decoder.decode(P1UserHomepageDTO.self, from: Data(#"{"left":["anime"]}"#.utf8))
        XCTAssertEqual(homepage, P1UserHomepageDTO(left: ["anime"], right: []))
        let blocklist = try decoder.decode(P1BlockListDTO.self, from: Data(#"{}"#.utf8))
        XCTAssertEqual(blocklist.blocklist, [])
        let nickname = try decoder.decode(P1TimelineNicknameDTO.self, from: Data(#"{"after":"新昵称"}"#.utf8))
        XCTAssertEqual(nickname, P1TimelineNicknameDTO(before: "", after: "新昵称"))
        let reaction = try decoder.decode(
            P1ReactionDTO.self,
            from: Data(#"{"users":[{"id":7,"username":null}],"value":null}"#.utf8)
        )
        XCTAssertEqual(reaction, P1ReactionDTO(users: [P1SimpleUserDTO(id: 7, username: "", nickname: "")], value: 0))

        // 3. 网页授权/二次确认表单：支持仅带查询串的相对 action（?client_id=...）且仅提交首个未禁用 submit 按钮
        let authorizeHTML = """
        <form method="post" action="?client_id=bgm123&amp;response_type=code">
            <input type="hidden" name="formhash" value="fh_ok">
            <input type="hidden" name="disabled_field" value="nope" disabled>
            <input type="submit" name="submit" value="授权">
            <input type="submit" name="cancel" value="取消">
        </form>
        """
        let parsedForm = WebHTMLParser.parseAuthorizeForm(html: authorizeHTML)
        XCTAssertEqual(parsedForm?.action, "?client_id=bgm123&response_type=code")
        XCTAssertEqual(
            parsedForm?.fields,
            [
                FormField(name: "formhash", value: "fh_ok"),
                FormField(name: "submit", value: "授权"),
            ]
        )
    }

    func testWebLoginAPIAuthorizeIsolatesCookiesAcrossSitesAndPreservesTemporaryCsrf() async throws {
        let config = AuthConfig(clientId: "cid", clientSecret: "secret", redirectURI: "chogumi://oauth/callback")
        let loginHTML = #"<form method="post" action="/FollowTheRabbit"><input type="hidden" name="formhash" value="f0f0"></form>"#
        let authorizeHTML = """
        <form action="/subject_search" method="get"><input type="hidden" name="cat" value="all"></form>
        <form id='authForm' method='post' name='auth'>
        <input type='hidden' name='csrf_token' value='form-nonce'>
        <input type='hidden' name='redirect_uri' value='chogumi://oauth/callback'>
        <input type='hidden' name='client_id' value='cid'>
        <input type='hidden' name='state' value='s'>
        <input type='hidden' name='scope' value='\(AuthAPI.oauthScope)'>
        <input type='text' name='note' value='不提交'>
        <button type='submit'>授权</button>
        </form>
        """

        let cases: [(attributes: String, shared: Bool)] = [
            ("Domain=.bgm.tv; Path=/", true),
            ("Path=/", false),
            ("Domain=bgm.tv; Path=/settings", false),
        ]
        for (attributes, shared) in cases {
            let transport = StubHTTPTransport { request, _, _ in
                let url = request.url!
                switch url.path {
                case "/login":
                    return (
                        Data(loginHTML.utf8),
                        StubHTTPTransport.response(url: url, status: 200, headers: ["Set-Cookie": "web_only=legacy; Path=/"])
                    )
                case "/FollowTheRabbit":
                    return (
                        Data(),
                        StubHTTPTransport.response(
                            url: url,
                            status: 302,
                            headers: ["Set-Cookie": "chii_auth=session%2Bvalue; Secure; \(attributes)"]
                        )
                    )
                case "/oauth/authorize":
                    if request.httpMethod == "GET" {
                        return (
                            Data(authorizeHTML.utf8),
                            StubHTTPTransport.response(
                                url: url,
                                status: 200,
                                headers: ["Set-Cookie": "csrf-secret=nonce%3Asignature; Secure; HttpOnly"]
                            )
                        )
                    }
                    return (
                        Data(),
                        StubHTTPTransport.response(
                            url: url,
                            status: 302,
                            headers: ["Location": "chogumi://oauth/callback?code=CODE&state=s"]
                        )
                    )
                default:
                    XCTFail("Unexpected request: \(url)")
                    return (Data(), StubHTTPTransport.response(url: url, status: 404))
                }
            }

            let webLoginAPI = WebLoginAPI(transport: transport, config: config)
            let authAPI = AuthAPI(client: APIClient.tokenClient(transport: transport, appVersion: "1.0"), config: config)
            let attempt = try await webLoginAPI.start()
            try await webLoginAPI.signIn(attempt: attempt, email: "a@b.c", password: "pw", captcha: "abcd")
            let webCookieBefore = attempt.session.cookie

            let code = try await webLoginAPI.authorize(attempt: attempt, authorizeURL: authAPI.authorizeURL(state: "s"))
            XCTAssertEqual(code, "CODE")

            let recorded = transport.recordedRequests
            XCTAssertEqual(recorded.map { $0.urlRequest.url?.host }, ["bgm.tv", "bgm.tv", "next.bgm.tv", "next.bgm.tv"])

            let getCookieParts = recorded[2].urlRequest.value(forHTTPHeaderField: "Cookie")?
                .split(separator: "; ").map(String.init) ?? []
            let postCookieParts = recorded[3].urlRequest.value(forHTTPHeaderField: "Cookie")?
                .split(separator: "; ").map(String.init) ?? []
            let expectedShared = shared ? ["chii_auth=session%2Bvalue"] : []
            XCTAssertEqual(getCookieParts, expectedShared, attributes)
            XCTAssertEqual(postCookieParts, expectedShared + ["csrf-secret=nonce%3Asignature"], attributes)

            let postBody = String(data: recorded[3].urlRequest.httpBody ?? Data(), encoding: .utf8) ?? ""
            XCTAssertTrue(postBody.contains("csrf_token=form-nonce"))
            XCTAssertTrue(postBody.contains("scope=read%3Acollection"))
            XCTAssertFalse(postBody.contains("note="))
            XCTAssertEqual(attempt.session.cookie, webCookieBefore, "next.bgm.tv 临时 csrf-secret 不得写回旧站会话")
        }
    }

    func testWebLoginAPIAuthorizeValidatesEndpointHandlesFragmentStatusAndCallbackErrors() async throws {
        let config = AuthConfig(clientId: "cid", clientSecret: "secret", redirectURI: "chogumi://oauth/callback")
        let loginHTML = #"<form method="post" action="/FollowTheRabbit"><input type="hidden" name="formhash" value="f0f0"></form>"#
        let makeAuthorizeHTML: @Sendable (String) -> String = { action in
            let attr = action.isEmpty ? "" : #" action="\#(action)""#
            return #"<form method="post"\#(attr)><input type="hidden" name="csrf_token" value="n1"><button type="submit">授权</button></form>"#
        }
        let dummyAuthAPI = AuthAPI(
            client: APIClient.tokenClient(
                transport: StubHTTPTransport { req, _, _ in (Data(), StubHTTPTransport.response(url: req.url!, status: 200)) },
                appVersion: "1.0"
            ),
            config: config
        )
        let authorizeURL = dummyAuthAPI.authorizeURL(state: "s")

        // 1. 拒绝外站与旧站 action，绝不把 Cookie 发到非 next.bgm.tv/oauth/authorize
        for badAction in ["https://evil.example/oauth/authorize?client_id=cid", "https://bgm.tv/oauth/authorize?client_id=cid"] {
            let transport = StubHTTPTransport { request, _, _ in
                let url = request.url!
                if url.path == "/login" {
                    return (Data(loginHTML.utf8), StubHTTPTransport.response(url: url, status: 200))
                }
                return (Data(makeAuthorizeHTML(badAction).utf8), StubHTTPTransport.response(url: url, status: 200))
            }
            let api = WebLoginAPI(transport: transport, config: config)
            let attempt = try await api.start()
            do {
                _ = try await api.authorize(attempt: attempt, authorizeURL: authorizeURL)
                XCTFail("Expected badResponse for \(badAction)")
            } catch let failure as Failure {
                XCTAssertEqual(failure, .badResponse)
            }
            XCTAssertEqual(transport.recordedRequests.map { $0.urlRequest.url?.host }, ["bgm.tv", "next.bgm.tv"])
        }

        // 2. action 带 #fragment 时通过校验
        do {
            let transport = StubHTTPTransport { request, _, _ in
                let url = request.url!
                if url.path == "/login" {
                    return (Data(loginHTML.utf8), StubHTTPTransport.response(url: url, status: 200))
                }
                if request.httpMethod == "GET" {
                    return (Data(makeAuthorizeHTML("/oauth/authorize#submit").utf8), StubHTTPTransport.response(url: url, status: 200))
                }
                return (
                    Data(),
                    StubHTTPTransport.response(url: url, status: 302, headers: ["Location": "chogumi://oauth/callback?code=FRAG_OK&state=s"])
                )
            }
            let api = WebLoginAPI(transport: transport, config: config)
            let attempt = try await api.start()
            let code = try await api.authorize(attempt: attempt, authorizeURL: authorizeURL)
            XCTAssertEqual(code, "FRAG_OK")
        }

        // 3. POST 授权表单：4xx/5xx 按 HTTPStatusError 映射状态码；非回调 2xx 与 3xx 按 badResponse
        let postCases: [(status: Int, headers: [String: String], expected: Failure)] = [
            (400, [:], .http(status: 400)),
            (500, [:], .http(status: 500)),
            (200, [:], .badResponse),
            (302, ["Location": "/demo/login"], .badResponse),
            (302, ["Location": "chogumi://oauth/callback-evil?code=FAKE"], .badResponse),
        ]
        for (status, headers, expected) in postCases {
            let transport = StubHTTPTransport { request, _, _ in
                let url = request.url!
                if url.path == "/login" {
                    return (Data(loginHTML.utf8), StubHTTPTransport.response(url: url, status: 200))
                }
                if request.httpMethod == "GET" {
                    return (Data(makeAuthorizeHTML("").utf8), StubHTTPTransport.response(url: url, status: 200))
                }
                return (Data("error".utf8), StubHTTPTransport.response(url: url, status: status, headers: headers))
            }
            let api = WebLoginAPI(transport: transport, config: config)
            let attempt = try await api.start()
            do {
                _ = try await api.authorize(attempt: attempt, authorizeURL: authorizeURL)
                XCTFail("Expected \(expected) for status \(status)")
            } catch {
                XCTAssertEqual(try FailureMapper.toFailure(error), expected, "status=\(status)")
            }
        }

        // 4. 回调 ?error=... 与缺 code 精确分类
        let callbackErrorCases: [(location: String, expected: Failure)] = [
            ("chogumi://oauth/callback?error=access_denied&state=s", .http(status: 403, oauth: .accessDenied)),
            ("chogumi://oauth/callback?error=invalid_client&state=s", .http(status: 400, oauth: .invalidClient)),
            ("chogumi://oauth/callback?error=invalid_grant&state=s", .http(status: 400, oauth: .invalidGrant)),
            ("chogumi://oauth/callback?error=invalid_scope&state=s", .badResponse),
            ("chogumi://oauth/callback?state=s", .badResponse),
        ]
        for (location, expected) in callbackErrorCases {
            let transport = StubHTTPTransport { request, _, _ in
                let url = request.url!
                if url.path == "/login" {
                    return (Data(loginHTML.utf8), StubHTTPTransport.response(url: url, status: 200))
                }
                return (Data(), StubHTTPTransport.response(url: url, status: 302, headers: ["Location": location]))
            }
            let api = WebLoginAPI(transport: transport, config: config)
            let attempt = try await api.start()
            do {
                _ = try await api.authorize(attempt: attempt, authorizeURL: authorizeURL)
                XCTFail("Expected \(expected) for \(location)")
            } catch let failure as Failure {
                XCTAssertEqual(failure, expected, location)
            }
        }
    }
}
