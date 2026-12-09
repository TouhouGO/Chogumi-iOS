import ChogumiModel
import ChogumiNetwork
import XCTest

final class WebSessionAPITests: XCTestCase {
    func testParseWebAccountFromInputAndLinkFormhashFallback() throws {
        let htmlWithInput = """
            <script>var CHOBITS_UID = 12345;</script>
            <form method="post"><input value="deadbeef" name="formhash" type="hidden" /></form>
            """
        let account1 = try WebHTMLParser.parseWebAccount(html: htmlWithInput)
        XCTAssertEqual(account1, WebAccount(userId: 12345, formhash: "deadbeef"))

        let htmlWithLink = """
            <script>var CHOBITS_UID = 99;</script>
            <a href="/logout/abc123ef">登出</a>
            """
        let account2 = try WebHTMLParser.parseWebAccount(html: htmlWithLink)
        XCTAssertEqual(account2, WebAccount(userId: 99, formhash: "abc123ef"))

        let loggedOutHTML = #"<script>var CHOBITS_UID = 0;</script>"#
        XCTAssertThrowsError(try WebHTMLParser.parseWebAccount(html: loggedOutHTML)) { error in
            XCTAssertEqual(error as? Failure, .rejected(.webLoginRequired))
        }
    }

    func testFollowSubmitsConfirmationPostFormWithNoRedirects() async throws {
        let confirmationHTML = """
            <html><body>
            <form action="/group/sakuga/join?gh=abcd" method="POST">
                <input type="hidden" name="formhash" value="abcd&amp;1">
                <input type="submit" name="action" value="加入小组">
                <input type="text" name="ignored" value="user">
            </form>
            </body></html>
            """
        let transport = StubHTTPTransport { request, followRedirects, index in
            XCTAssertFalse(followRedirects)
            if index == 0 {
                XCTAssertEqual(request.httpMethod, "GET")
                return (Data(confirmationHTML.utf8), StubHTTPTransport.response(url: request.url!, status: 200))
            }
            XCTAssertEqual(request.httpMethod, "POST")
            return (Data(), StubHTTPTransport.response(url: request.url!, status: 302))
        }

        let api = WebSessionAPI(transport: transport)
        let session = WebSession(cookie: "chii_auth=secret")
        let referer = URL(string: "https://bgm.tv/group/sakuga")!

        try await api.follow(session: session, link: "/group/sakuga/join?gh=abcd", referer: referer) {}

        XCTAssertEqual(transport.recordedRequests.count, 2)
        let getReq = transport.recordedRequests[0].urlRequest
        XCTAssertEqual(getReq.value(forHTTPHeaderField: "Cookie"), "chii_auth=secret")
        XCTAssertEqual(getReq.value(forHTTPHeaderField: "User-Agent"), NetworkConstants.webUserAgent)

        let postBody = String(data: transport.recordedRequests[1].urlRequest.httpBody ?? Data(), encoding: .utf8) ?? ""
        XCTAssertTrue(postBody.contains("formhash=abcd%261"))
        XCTAssertTrue(postBody.contains("action="))
        XCTAssertFalse(postBody.contains("ignored"))
    }

    func testRejectsNonBgmSiteURLBeforeSendingCookie() async {
        let transport = StubHTTPTransport { request, _, _ in
            (Data(), StubHTTPTransport.response(url: request.url!, status: 200))
        }
        let api = WebSessionAPI(transport: transport)

        do {
            _ = try await api.page(
                session: WebSession(cookie: "chii_auth=secret"),
                url: URL(string: "https://evil.example/settings")!
            )
            XCTFail("Expected badResponse rejection")
        } catch let failure as Failure {
            XCTAssertEqual(failure, .badResponse)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
        XCTAssertTrue(transport.recordedRequests.isEmpty)
    }

    func testSendMessageSubmitsCustomUsernameReceiverAndComposeURL() async throws {
        XCTAssertEqual(BgmWeb.pmComposeURL.absoluteString, "https://bgm.tv/pm/compose.chii")

        let transport = StubHTTPTransport { request, followRedirects, _ in
            XCTAssertFalse(followRedirects)
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.url?.path, "/pm/create.chii")
            return (
                Data(),
                StubHTTPTransport.response(
                    url: request.url!,
                    status: 302,
                    headers: ["Location": "/pm/conversation/303.chii#bottom"]
                )
            )
        }
        let api = WebSessionAPI(transport: transport)
        let convId = try await api.sendMessage(
            session: WebSession(cookie: "chii_auth=secret"),
            formhash: "fh123",
            message: PmOutgoing(
                receiver: "alice-dev",
                title: "你好",
                body: "首封私信",
                related: nil,
                newTopic: false
            ),
            referer: BgmWeb.pmComposeURL
        ) {}
        XCTAssertEqual(convId, 303)
        XCTAssertEqual(transport.recordedRequests.count, 1)
        let req = transport.recordedRequests[0].urlRequest
        XCTAssertEqual(req.value(forHTTPHeaderField: "Referer"), "https://bgm.tv/pm/compose.chii")
        let body = String(data: req.httpBody ?? Data(), encoding: .utf8) ?? ""
        XCTAssertTrue(body.contains("formhash=fh123"))
        XCTAssertTrue(body.contains("msg_receivers=alice-dev"))
        XCTAssertFalse(body.contains("related="))
    }
}
