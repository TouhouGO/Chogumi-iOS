import ChogumiModel
import ChogumiNetwork
import XCTest

final class FailureMappingTests: XCTestCase {
    func testP1ErrorCodesTakePrecedenceOver401Status() throws {
        let captchaBody = Data(#"{"code":"CAPTCHA_ERROR","title":"Unauthorized"}"#.utf8)
        XCTAssertEqual(
            try FailureMapper.toFailure(HTTPStatusError(statusCode: 401, body: captchaBody)),
            .rejected(.verificationFailed)
        )

        let privateGroupBody = Data(#"{"code":"NOT_JOIN_PRIVATE_GROUP_ERROR"}"#.utf8)
        XCTAssertEqual(
            try FailureMapper.toFailure(HTTPStatusError(statusCode: 401, body: privateGroupBody)),
            .rejected(.groupMembersOnly)
        )
    }

    func testOAuthErrorBodyMapsToHttpWithOAuthError() throws {
        let body = Data(#"{"error":"INVALID_GRANT","error_description":"expired"}"#.utf8)
        XCTAssertEqual(
            try FailureMapper.toFailure(HTTPStatusError(statusCode: 400, body: body)),
            .http(status: 400, oauth: .invalidGrant)
        )
    }

    func testNextOAuthFastifyCodeFieldsMapToCanonicalOAuthErrors() throws {
        let badCode = Data(#"{"statusCode":400,"code":"INVALID_AUTHORIZATION_CODE","error":"Bad Request","message":"invalid authorization code"}"#.utf8)
        let badRefresh = Data(#"{"statusCode":400,"code":"INVALID_REFRESH_TOKEN","error":"Bad Request","message":"invalid refresh token"}"#.utf8)
        let badClientId = Data(#"{"statusCode":400,"code":"INVALID_CLIENT_ID","error":"Bad Request","message":"invalid client_id"}"#.utf8)
        let badSecret = Data(#"{"statusCode":400,"code":"INVALID_CLIENT_SECRET","error":"Bad Request","message":"invalid client_secret"}"#.utf8)
        let missingApp = Data(#"{"statusCode":404,"code":"APP_NONEXISTENCE","error":"Not Found","message":"app not found"}"#.utf8)

        XCTAssertEqual(try FailureMapper.toFailure(HTTPStatusError(statusCode: 400, body: badCode)), .http(status: 400, oauth: .invalidGrant))
        XCTAssertEqual(try FailureMapper.toFailure(HTTPStatusError(statusCode: 400, body: badRefresh)), .http(status: 400, oauth: .invalidGrant))
        XCTAssertEqual(try FailureMapper.toFailure(HTTPStatusError(statusCode: 400, body: badClientId)), .http(status: 400, oauth: .invalidClient))
        XCTAssertEqual(try FailureMapper.toFailure(HTTPStatusError(statusCode: 400, body: badSecret)), .http(status: 400, oauth: .invalidClient))
        XCTAssertEqual(try FailureMapper.toFailure(HTTPStatusError(statusCode: 404, body: missingApp)), .http(status: 404, oauth: .invalidClient))

        for code in [
            "INVALID_REQUEST",
            "REDIRECT_URI_MISMATCH",
            "INVALID_RESPONSE_TYPE",
            "MISSING_AUTHORIZATION_CODE",
            "MISSING_REFRESH_TOKEN",
            "INVALID_GRANT_TYPE",
        ] {
            let body = Data(#"{"statusCode":400,"code":"\#(code)","error":"Bad Request","message":"bad request"}"#.utf8)
            XCTAssertEqual(
                try FailureMapper.toFailure(HTTPStatusError(statusCode: 400, body: body)),
                .http(status: 400, oauth: .invalidRequest),
                code
            )
        }
    }

    func testAuthAPIUsesNextHostAndExplicit12ScopesForAuthorizeExchangeAndRefresh() async throws {
        let transport = StubHTTPTransport { request, _, _ in
            let url = request.url ?? BangumiSite.nextAPIBaseURL
            let json = #"{"access_token":"at_1","expires_in":1209600,"token_type":"Bearer","refresh_token":"rt_1","user_id":42}"#
            return (Data(json.utf8), StubHTTPTransport.response(url: url, status: 200))
        }
        let config = AuthConfig(clientId: "cid", clientSecret: "secret", redirectURI: "chogumi://oauth/callback")
        let api = AuthAPI(client: APIClient.tokenClient(transport: transport, appVersion: "1.0"), config: config)

        let expectedScope =
            "read:collection,write:collection,read:indices,write:indices,read:topic,write:topic,"
            + "read:relationship,write:relationship,read:notify,write:notify,read:user,write:user"
        let authorizeURL = api.authorizeURL(state: "st_42")
        let components = try XCTUnwrap(URLComponents(url: authorizeURL, resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.scheme, "https")
        XCTAssertEqual(components.host, "next.bgm.tv")
        XCTAssertEqual(components.path, "/oauth/authorize")
        let queryItems = components.queryItems ?? []
        XCTAssertEqual(queryItems.first(where: { $0.name == "client_id" })?.value, "cid")
        XCTAssertEqual(queryItems.first(where: { $0.name == "response_type" })?.value, "code")
        XCTAssertEqual(queryItems.first(where: { $0.name == "redirect_uri" })?.value, "chogumi://oauth/callback")
        XCTAssertEqual(queryItems.first(where: { $0.name == "scope" })?.value, expectedScope)
        XCTAssertEqual(queryItems.last, URLQueryItem(name: "state", value: "st_42"))

        _ = try await api.exchangeCode("code_1")
        _ = try await api.refresh(refreshToken: "rt_0")

        let hostsAndPaths = transport.recordedRequests.map {
            "\($0.urlRequest.url?.host ?? "")\($0.urlRequest.url?.path ?? "")"
        }
        XCTAssertEqual(hostsAndPaths, ["next.bgm.tv/oauth/access_token", "next.bgm.tv/oauth/access_token"])
    }

    func testURLErrorsAndDecodingErrorMapCorrectly() throws {
        XCTAssertEqual(try FailureMapper.toFailure(URLError(.timedOut)), .timeout)
        XCTAssertEqual(try FailureMapper.toFailure(URLError(.notConnectedToInternet)), .offline)
        XCTAssertEqual(try FailureMapper.toFailure(URLError(.cannotFindHost)), .offline)
        XCTAssertEqual(try FailureMapper.toFailure(URLError(.networkConnectionLost)), .interrupted)

        let decoding = DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "bad"))
        XCTAssertEqual(try FailureMapper.toFailure(decoding), .badResponse)
    }

    func testTokenScopeMissingAndNsfw403DistinguishedFromOrdinaryBusiness403() throws {
        let p1WriteScope = Data(
            #"{"code":"NOT_ALLOWED","error":"Forbidden","message":"you don't have permission to write:topic","statusCode":403}"#.utf8
        )
        let p1ReadScope = Data(
            #"{"code":"NOT_ALLOWED","error":"Forbidden","message":"you don't have permission to read:user","statusCode":403}"#.utf8
        )
        let v0Scope = Data(
            #"{"title":"Forbidden","description":"insufficient token scope"}"#.utf8
        )
        let nsfwDenied = Data(
            #"{"code":"NOT_ALLOWED","error":"Forbidden","message":"you don't have permission to set nsfw subject preference","statusCode":403}"#.utf8
        )
        let closedTopic = Data(
            #"{"code":"NOT_ALLOWED","error":"Forbidden","message":"you don't have permission to reply to a closed topic","statusCode":403}"#.utf8
        )

        XCTAssertEqual(try FailureMapper.toFailure(HTTPStatusError(statusCode: 403, body: p1WriteScope)), .rejected(.tokenScopeMissing))
        XCTAssertEqual(try FailureMapper.toFailure(HTTPStatusError(statusCode: 403, body: p1ReadScope)), .rejected(.tokenScopeMissing))
        XCTAssertEqual(try FailureMapper.toFailure(HTTPStatusError(statusCode: 403, body: v0Scope)), .rejected(.tokenScopeMissing))
        XCTAssertEqual(try FailureMapper.toFailure(HTTPStatusError(statusCode: 403, body: nsfwDenied)), .rejected(.nsfwSettingNotAllowed))
        XCTAssertEqual(try FailureMapper.toFailure(HTTPStatusError(statusCode: 403, body: closedTopic)), .http(status: 403))
    }

    func testParseOAuthCallbackURLMatchesEndpointIgnoringFragmentAndSeparatesCodeErrorAndInvalid() {
        let redirect = "chogumi://oauth/callback"

        XCTAssertEqual(
            AuthAPI.parseOAuthCallbackURL(
                URL(string: "chogumi://oauth/callback?code=c_1&state=s_1#frag")!,
                expectedRedirectURI: redirect
            ),
            .authorized(code: "c_1", state: "s_1")
        )
        XCTAssertEqual(
            AuthAPI.parseOAuthCallbackURL(
                URL(string: "chogumi://oauth/callback?error=access_denied&state=s_1#frag")!,
                expectedRedirectURI: redirect
            ),
            .error(error: "access_denied", state: "s_1")
        )
        XCTAssertEqual(
            AuthAPI.parseOAuthCallbackURL(
                URL(string: "chogumi://oauth/callback?error=access_denied")!,
                expectedRedirectURI: redirect
            ),
            .error(error: "access_denied", state: "")
        )
        XCTAssertEqual(
            AuthAPI.parseOAuthCallbackURL(
                URL(string: "chogumi://oauth/callback?code=%20&error=invalid_scope&state=s_1")!,
                expectedRedirectURI: redirect
            ),
            .error(error: "invalid_scope", state: "s_1")
        )
        XCTAssertEqual(
            AuthAPI.parseOAuthCallbackURL(
                URL(string: "chogumi://oauth/callback?state=s_1")!,
                expectedRedirectURI: redirect
            ),
            .invalid(state: "s_1")
        )
        XCTAssertEqual(
            AuthAPI.parseOAuthCallbackURL(
                URL(string: "chogumi://oauth/callback-evil?code=c_1&state=s_1")!,
                expectedRedirectURI: redirect
            ),
            .notRedirectEndpoint
        )
    }
}
