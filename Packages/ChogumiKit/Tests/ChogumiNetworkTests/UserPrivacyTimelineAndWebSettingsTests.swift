import ChogumiModel
import ChogumiNetwork
import Foundation
import Synchronization
import XCTest

private final class Batch3AStubTransport: HTTPTransport {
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

final class UserPrivacyTimelineAndWebSettingsTests: XCTestCase {
    func testPrivacyAPI403PreservesHTTPStatusErrorForFailureMapperWhile500RemainsHTTPStatus() async throws {
        let responseSpec = Mutex<(status: Int, body: String)>((
            403,
            #"{"code":"NOT_ALLOWED","error":"Forbidden","message":"you don't have permission to set nsfw subject preference","statusCode":403}"#
        ))
        let transport = Batch3AStubTransport { request, _ in
            if request.httpMethod == "PATCH", request.url?.path == "/p1/privacy" {
                let spec = responseSpec.withLock { $0 }
                return (Data(spec.body.utf8), Batch3AStubTransport.response(request, status: spec.status))
            }
            let body = #"{"preferences":{"allowNsfw":true,"showNsfwSubject":true,"canSetNsfwSubject":true}}"#
            return (Data(body.utf8), Batch3AStubTransport.response(request, status: 200))
        }
        let api = PrivacyAPI(client: APIClient(transport: transport, userAgent: "Chogumi/test"))

        let current = try await api.getPrivacy(accessToken: "tok")
        XCTAssertTrue(current.preferences.allowNsfw)

        let cases: [(status: Int, body: String, expected: Failure)] = [
            (
                403,
                #"{"code":"NOT_ALLOWED","error":"Forbidden","message":"you don't have permission to set nsfw subject preference","statusCode":403}"#,
                .rejected(.nsfwSettingNotAllowed)
            ),
            (
                403,
                #"{"code":"NOT_ALLOWED","error":"Forbidden","message":"you don't have permission to write:user","statusCode":403}"#,
                .rejected(.tokenScopeMissing)
            ),
            (403, "{}", .http(status: 403)),
            (500, "{}", .http(status: 500)),
        ]
        for (status, body, expected) in cases {
            responseSpec.withLock { $0 = (status, body) }
            do {
                _ = try await api.patchShowNsfw(accessToken: "tok", value: true)
                XCTFail("Expected HTTPStatusError(\(status))")
            } catch let httpError as HTTPStatusError {
                XCTAssertEqual(httpError.statusCode, status)
                XCTAssertEqual(try FailureMapper.toFailure(httpError), expected)
            }
        }
    }

    func testUserAPIAndTimelineAPIEndpointsEncodePathsPayloadsAndMethods() async throws {
        let captured = Mutex<[(method: String, url: String, body: String?, auth: String?)]>([])
        let transport = Batch3AStubTransport { request, _ in
            let bodyString = request.httpBody.flatMap { String(data: $0, encoding: .utf8) }
            captured.withLock {
                $0.append((
                    method: request.httpMethod ?? "",
                    url: request.url?.absoluteString ?? "",
                    body: bodyString,
                    auth: request.value(forHTTPHeaderField: "Authorization")
                ))
            }
            let path = request.url?.path ?? ""
            if path == "/p1/report" {
                return (Data(#"{"message":"已收到举报"}"#.utf8), Batch3AStubTransport.response(request, status: 200))
            }
            if path == "/p1/blocklist" || path.hasPrefix("/p1/blocklist/") {
                return (Data(#"{"blocklist":[101,202]}"#.utf8), Batch3AStubTransport.response(request, status: 200))
            }
            if path == "/p1/timeline" && request.httpMethod == "POST" {
                return (Data(#"{"id":9001}"#.utf8), Batch3AStubTransport.response(request, status: 200))
            }
            if path == "/p1/timeline/9001/replies" && request.httpMethod == "POST" {
                return (Data(#"{"id":9002}"#.utf8), Batch3AStubTransport.response(request, status: 200))
            }
            if path == "/p1/timeline" && request.httpMethod == "GET" {
                return (Data("[]".utf8), Batch3AStubTransport.response(request, status: 200))
            }
            return (Data(), Batch3AStubTransport.response(request, status: 204))
        }
        let client = APIClient(transport: transport, userAgent: "Chogumi/test")
        let userAPI = UserAPI(client: client)
        let timelineAPI = TimelineAPI(client: client)

        let block = try await userAPI.addUserToBlocklist(username: "bob", accessToken: "tok_a")
        XCTAssertEqual(block.blocklist, [101, 202])
        let msg = try await userAPI.createReport(
            P1CreateReportRequestDTO(type: ReportType.user.rawValue, id: 77, value: 1, comment: "spam"),
            accessToken: "tok_a"
        )
        XCTAssertEqual(msg.message, "已收到举报")

        _ = try await timelineAPI.getTimeline(mode: "friends", limit: 20, until: 888, accessToken: "tok_a")
        let publishedID = try await timelineAPI.publish(content: "你好世界", turnstileToken: "cf_tok", accessToken: "tok_a")
        XCTAssertEqual(publishedID, 9001)
        let replyID = try await timelineAPI.reply(id: 9001, content: "回复", replyTo: 0, turnstileToken: "cf_tok", accessToken: "tok_a")
        XCTAssertEqual(replyID, 9002)
        try await timelineAPI.react(id: 9001, value: 140, accessToken: "tok_a")
        try await timelineAPI.react(id: 9001, value: nil, accessToken: "tok_a")
        try await timelineAPI.delete(id: 9001, accessToken: "tok_a")

        let calls = captured.withLock { $0 }
        XCTAssertTrue(calls.contains { $0.method == "GET" && $0.url.contains("/p1/timeline?mode=friends&limit=20&until=888") })
        XCTAssertTrue(calls.contains { $0.method == "PUT" && $0.url.hasSuffix("/p1/timeline/9001/like") && ($0.body?.contains("140") == true) })
        XCTAssertTrue(calls.contains { $0.method == "DELETE" && $0.url.hasSuffix("/p1/timeline/9001/like") })
        XCTAssertTrue(calls.contains { $0.method == "DELETE" && $0.url.hasSuffix("/p1/timeline/9001") })
    }

    func testEditedPostFormPreservesControlsAndRejectsAmbiguousOrDisabledForms() {
        let settingsHTML = """
        <html><body>
        <!-- <form method="post" action="/evil"><input name="nickname" value="commented"></form> -->
        <form method="post" action="/settings" enctype="multipart/form-data">
            <input type="hidden" name="formhash" value="abc123">
            <input type="text" name="nickname" value="Old &amp; Name">
            <input type="text" name="sign_input" value="a &gt; b disabled">
            <textarea name="newbio">\nLine 1 &amp; 2</textarea>
            <input type="checkbox" name="show_nsfw_subject" value="1">
            <input type="checkbox" name="keep_checked" value="yes" checked>
            <input type="radio" name="gender" value="1">
            <input type="radio" name="gender" value="2" checked>
            <select name="timeoffsetnew">
                <option value="0">UTC</option>
                <option value="8" selected>UTC+8</option>
            </select>
            <input type="file" name="picfile">
            <input type="submit" name="submit" value="保存修改">
            <input type="submit" name="submit_second" value="忽略第二个提交按钮">
        </form>
        </body></html>
        """

        // 1. 仅开启 NSFW 勾选框：保留其余所有现有字段（含单层解码与去除 textarea 首换行）
        let nsfwForm = WebHTMLParser.editedPostForm(
            html: settingsHTML,
            edit: WebFormEdit(checks: ["show_nsfw_subject": true])
        )
        XCTAssertNotNil(nsfwForm)
        XCTAssertEqual(nsfwForm?.action, "/settings")
        XCTAssertEqual(nsfwForm?.isMultipart, true)
        let fieldMap = Dictionary(uniqueKeysWithValues: (nsfwForm?.fields ?? []).map { ($0.name, $0.value) })
        XCTAssertEqual(fieldMap["formhash"], "abc123")
        XCTAssertEqual(fieldMap["nickname"], "Old & Name")
        XCTAssertEqual(fieldMap["sign_input"], "a > b disabled")
        XCTAssertEqual(fieldMap["newbio"], "Line 1 & 2")
        XCTAssertEqual(fieldMap["show_nsfw_subject"], "1")
        XCTAssertEqual(fieldMap["keep_checked"], "yes")
        XCTAssertEqual(fieldMap["gender"], "2")
        XCTAssertEqual(fieldMap["timeoffsetnew"], "8")
        XCTAssertEqual(fieldMap["submit"], "保存修改")
        XCTAssertNil(fieldMap["submit_second"])

        // 2. 取消勾选：该 checkbox 不应出现在提交字段中
        let offForm = WebHTMLParser.editedPostForm(
            html: settingsHTML,
            edit: WebFormEdit(checks: ["keep_checked": false])
        )
        XCTAssertNotNil(offForm)
        XCTAssertFalse(offForm!.fields.contains { $0.name == "keep_checked" })

        // 3. 文件上传：picfile 进入 files 而非 fields
        let avatarData = Data([0xFF, 0xD8, 0xFF, 0xE0])
        let avatarForm = WebHTMLParser.editedPostForm(
            html: settingsHTML,
            edit: WebFormEdit(files: ["picfile": WebFormFile(filename: "avatar.jpg", contentType: "image/jpeg", data: avatarData)])
        )
        XCTAssertEqual(avatarForm?.files.count, 1)
        XCTAssertEqual(avatarForm?.files.first?.name, "picfile")
        XCTAssertEqual(avatarForm?.files.first?.file.data, avatarData)

        // 4. 拒绝空编辑、disabled 目标、select multiple、带 name 的 submit button、未知 input 类型
        XCTAssertNil(WebHTMLParser.editedPostForm(html: settingsHTML, edit: WebFormEdit()))

        let disabledTargetHTML = """
        <form method="post" action="/settings">
            <input type="checkbox" name="show_nsfw_subject" value="1" disabled>
        </form>
        """
        XCTAssertNil(WebHTMLParser.editedPostForm(html: disabledTargetHTML, edit: WebFormEdit(checks: ["show_nsfw_subject": true])))

        let multiSelectHTML = """
        <form method="post" action="/settings">
            <input type="text" name="nickname" value="a">
            <select name="tags" multiple><option value="1" selected>1</option></select>
        </form>
        """
        XCTAssertNil(WebHTMLParser.editedPostForm(html: multiSelectHTML, edit: WebFormEdit(values: ["nickname": "b"])))

        let namedButtonHTML = """
        <form method="post" action="/settings">
            <input type="text" name="nickname" value="a">
            <button name="save">Save</button>
        </form>
        """
        XCTAssertNil(WebHTMLParser.editedPostForm(html: namedButtonHTML, edit: WebFormEdit(values: ["nickname": "b"])))

        let unknownInputHTML = """
        <form method="post" action="/settings">
            <input type="text" name="nickname" value="a">
            <input type="custom_widget" name="mystery" value="x">
        </form>
        """
        XCTAssertNil(WebHTMLParser.editedPostForm(html: unknownInputHTML, edit: WebFormEdit(values: ["nickname": "b"])))
    }

    func testBlocklistRowsTimelineEraseLinksAndRedirectUsernameParsers() {
        let privacyHTML = """
        <table>
            <tr><td><a href="/user/alice">Alice</a></td><td><a class="tip_i" href="/settings/privacy?ignore_reset=12345&amp;gh=ff00">解除</a></td></tr>
            <tr><td><a href="/user/other">Other</a></td><td><a class="tip_i" href="/settings/other?x=1">忽略</a></td></tr>
            <tr><td><a href="/user/bob">Bob</a></td><td><a class="btn tip_i" href="https://bgm.tv/settings/privacy?foo=1&amp;ignore_reset=67890&amp;gh=aa11">解除</a></td></tr>
        </table>
        """
        let rows = WebHTMLParser.blocklistRows(in: privacyHTML)
        XCTAssertEqual(rows.map(\.id), [12345, 67890])
        XCTAssertEqual(rows[0].unblockLink, "/settings/privacy?ignore_reset=12345&gh=ff00")

        let timelineHTML = """
        <div>
            <a class="tml_del" href="/erase/tml/555666?gh=abcd">删除</a>
            <a class="btn tml_del" href="/user/100/erase/tml/777888?gh=ef01">删除</a>
            <a class="other" href="/erase/tml/999999?gh=zzzz">非删除按钮</a>
        </div>
        """
        let links = WebHTMLParser.timelineEraseLinks(in: timelineHTML)
        XCTAssertEqual(links.map(\.id), [555666, 777888])

        XCTAssertEqual(WebHTMLParser.parseRedirectUsername(location: "https://bgm.tv/user/alice_1"), "alice_1")
        XCTAssertEqual(WebHTMLParser.parseRedirectUsername(location: "/user/hello%20world/"), "hello world")
        XCTAssertNil(WebHTMLParser.parseRedirectUsername(location: "https://bgm.tv/login"))
        XCTAssertTrue(WebHTMLParser.isAjaxEraseOK(#"{"status": "ok"}"#))
        XCTAssertFalse(WebHTMLParser.isAjaxEraseOK(#"{"status": "error"}"#))
    }

    func testWebSessionAPISerializesSettingsEditsAndHandlesUsernameBlockAndTimelineErase() async throws {
        // 验证两次并发 /settings 修改严格串行（第二次读到第一次写入后的最新表单状态）
        let nicknameState = Mutex("OldNick")
        let nsfwState = Mutex(false)
        let erasePageCalls = Mutex<[Int]>([])
        let erasedURLs = Mutex<[String]>([])
        let blockSubmitted = Mutex<String?>("")

        let transport = Batch3AStubTransport { request, _ in
            let urlString = request.url?.absoluteString ?? ""
            let path = request.url?.path ?? ""

            if path == "/user/1001" {
                return (Data(), Batch3AStubTransport.response(request, status: 302, headers: ["Location": "https://bgm.tv/user/alice"]))
            }
            if path == "/user/1002" {
                return (Data("<html>profile</html>".utf8), Batch3AStubTransport.response(request, status: 200))
            }
            if path == "/user/9999" {
                return (Data(), Batch3AStubTransport.response(request, status: 404))
            }
            if path == "/settings" && request.httpMethod == "GET" {
                let nick = nicknameState.withLock { $0 }
                let checked = nsfwState.withLock { $0 } ? " checked" : ""
                let html = """
                <form method="post" action="/settings" enctype="multipart/form-data">
                    <input type="hidden" name="formhash" value="fh1">
                    <input type="text" name="nickname" value="\(nick)">
                    <input type="checkbox" name="show_nsfw_subject" value="1"\(checked)>
                    <input type="file" name="picfile">
                    <input type="submit" name="submit" value="保存修改">
                </form>
                """
                return (Data(html.utf8), Batch3AStubTransport.response(request, status: 200))
            }
            if path == "/settings" && request.httpMethod == "POST" {
                // 延迟一点以制造并发交叠窗口
                try await Task.sleep(for: .milliseconds(25))
                let raw = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
                if raw.contains("name=\"nickname\"\r\n\r\nNewNick") {
                    nicknameState.withLock { $0 = "NewNick" }
                }
                nsfwState.withLock { $0 = raw.contains("name=\"show_nsfw_subject\"") }
                return (Data("ok".utf8), Batch3AStubTransport.response(request, status: 302))
            }
            if path == "/settings/privacy" && request.httpMethod == "POST" {
                let raw = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
                blockSubmitted.withLock { $0 = raw }
                return (Data("ok".utf8), Batch3AStubTransport.response(request, status: 302))
            }
            if path == "/user/u1/timeline" && request.httpMethod == "GET" {
                let pageNum = URLComponents(string: urlString)?.queryItems?.first(where: { $0.name == "page" })?.value.flatMap(Int.init) ?? 1
                erasePageCalls.withLock { $0.append(pageNum) }
                if pageNum == 1 {
                    let html = #"<a class="tml_del" href="/erase/tml/111?gh=abc">del</a>"#
                    return (Data(html.utf8), Batch3AStubTransport.response(request, status: 200))
                }
                let html = #"<a class="tml_del" href="/erase/tml/222?gh=def">del</a>"#
                return (Data(html.utf8), Batch3AStubTransport.response(request, status: 200))
            }
            if path == "/erase/tml/222" && request.httpMethod == "POST" {
                erasedURLs.withLock { $0.append(urlString) }
                return (Data(#"{"status":"ok"}"#.utf8), Batch3AStubTransport.response(request, status: 200))
            }
            return (Data(), Batch3AStubTransport.response(request, status: 404))
        }

        let api = WebSessionAPI(transport: transport)
        let webSession = WebSession(cookie: "chii_auth=tok")

        let u1 = try await api.usernameOfId(1001)
        let u2 = try await api.usernameOfId(1002)
        let u3 = try await api.usernameOfId(9999)
        XCTAssertEqual(u1, "alice")
        XCTAssertEqual(u2, "1002")
        XCTAssertNil(u3)

        // 并发发起昵称修改与 NSFW 开关修改：串行门控应保证两项修改最终同时保留，不互相覆盖
        async let firstEdit: Void = api.editProfile(
            session: webSession,
            edit: ProfileForm(nickname: "NewNick"),
            beforeSend: {}
        )
        async let secondEdit: Void = api.setShowNsfw(
            session: webSession,
            show: true,
            beforeSend: {}
        )
        _ = try await (firstEdit, secondEdit)
        XCTAssertEqual(nicknameState.withLock { $0 }, "NewNick")
        XCTAssertEqual(nsfwState.withLock { $0 }, true)

        try await api.block(session: webSession, formhash: "fh9", userId: 404, beforeSend: {})
        let blockBody = blockSubmitted.withLock { $0 } ?? ""
        XCTAssertTrue(blockBody.contains("ignore_user=404"))
        XCTAssertTrue(blockBody.contains("formhash=fh9"))

        try await api.eraseTimeline(
            session: webSession,
            id: 222,
            pageURL: { page in BgmWeb.userTimelineURL(userKey: "u1", page: page) },
            beforeSend: {}
        )
        XCTAssertEqual(erasePageCalls.withLock { $0 }, [1, 2])
        XCTAssertEqual(erasedURLs.withLock { $0 }, ["https://bgm.tv/erase/tml/222?gh=def&ajax=1"])
    }
}
