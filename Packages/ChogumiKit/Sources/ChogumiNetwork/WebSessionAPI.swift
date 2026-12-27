import ChogumiModel
import Foundation

/// 网页会话凭据（Cookie 串）。
public struct WebSession: Sendable, Equatable {
    public let cookie: String

    public init(cookie: String) {
        self.cookie = cookie
    }
}

/// 网页会话当前登录的身份与表单校验值。
public struct WebAccount: Sendable, Equatable {
    public let userId: Int
    public let formhash: String

    public init(userId: Int, formhash: String) {
        self.userId = userId
        self.formhash = formhash
    }
}

/// 个人设置页整张表单提交的 FIFO 可取消串行锁，避免并发修改相互读旧值覆盖。
private actor SettingsFormGate {
    private var isLocked = false
    private var waiters: [(id: UUID, continuation: CheckedContinuation<Void, any Error>)] = []
    private var pendingRegistration: Set<UUID> = []
    private var cancelledBeforeEnqueue: Set<UUID> = []

    func withLock<T: Sendable>(_ operation: @Sendable () async throws -> T) async throws -> T {
        try await acquire()
        defer { release() }
        try Task.checkCancellation()
        return try await operation()
    }

    private func acquire() async throws {
        try Task.checkCancellation()
        if !isLocked {
            isLocked = true
            return
        }
        let id = UUID()
        pendingRegistration.insert(id)
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                pendingRegistration.remove(id)
                if cancelledBeforeEnqueue.remove(id) != nil || Task.isCancelled {
                    continuation.resume(throwing: CancellationError())
                    return
                }
                if !isLocked {
                    isLocked = true
                    continuation.resume()
                    return
                }
                waiters.append((id, continuation))
            }
        } onCancel: {
            Task { await self.cancelWaiter(id: id) }
        }
    }

    private func cancelWaiter(id: UUID) {
        if let idx = waiters.firstIndex(where: { $0.id == id }) {
            let waiter = waiters.remove(at: idx)
            waiter.continuation.resume(throwing: CancellationError())
        } else if pendingRegistration.contains(id) {
            cancelledBeforeEnqueue.insert(id)
        }
    }

    private func release() {
        if !waiters.isEmpty {
            let next = waiters.removeFirst()
            next.continuation.resume()
        } else {
            isLocked = false
        }
    }
}

/// 带登录 Cookie 访问 bgm.tv 网页的客户端。
///
/// 使用不跟随跳转的传输模式、不附带 OAuth 令牌，并强校验所有带 Cookie 请求只发往 `https://bgm.tv`。
public final class WebSessionAPI: Sendable {
    public static let accountPagePath = "/settings/privacy"
    public static var settingsPagePath: String { BgmWeb.accountSettingsURL.path() }
    private static let timelinePagesScanned = 5
    private static let nsfwCheckboxField = "show_nsfw_subject"
    private static let nicknameField = "nickname"
    private static let signField = "sign_input"
    private static let bioField = "newbio"
    private static let avatarField = "picfile"
    private static let avatarFilename = "avatar.jpg"

    private let transport: any HTTPTransport
    private let settingsGate = SettingsFormGate()

    public init(transport: any HTTPTransport) {
        self.transport = transport
    }

    public func account(session: WebSession) async throws -> WebAccount {
        let url = BangumiSite.webBaseURL.appending(path: Self.accountPagePath)
        let (data, response) = try await fetch(session: session, url: url)
        if (300...399).contains(response.statusCode) {
            throw Failure.rejected(.webLoginRequired)
        }
        guard let html = String(data: data, encoding: .utf8) else {
            throw Failure.badResponse
        }
        return try WebHTMLParser.parseWebAccount(html: html)
    }

    public func page(session: WebSession, url: URL) async throws -> String {
        let (data, _) = try await fetch(session: session, url: url)
        guard let html = String(data: data, encoding: .utf8) else {
            throw Failure.badResponse
        }
        return html
    }

    public func pageOrNull(session: WebSession, url: URL) async throws -> String? {
        let (data, response) = try await fetch(session: session, url: url)
        if (300...399).contains(response.statusCode) {
            return nil
        }
        guard let html = String(data: data, encoding: .utf8) else {
            throw Failure.badResponse
        }
        return html
    }

    /// 打开带 `gh=` 的操作链接；若服务端先返回二次确认 POST 表单则代为提交。
    public func follow(
        session: WebSession,
        link: String,
        referer: URL? = nil,
        beforeSend: @Sendable () async throws -> Void
    ) async throws {
        let baseURL = try referer.map(requireBgmSite) ?? BangumiSite.webBaseURL
        guard let resolvedURL = URL(string: link, relativeTo: baseURL)?.absoluteURL else {
            throw Failure.badResponse
        }
        let targetURL = try requireBgmSite(resolvedURL)

        try await beforeSend()
        let (data, response) = try await fetch(session: session, url: targetURL, referer: referer)
        guard (200...299).contains(response.statusCode) else { return }

        guard let html = String(data: data, encoding: .utf8) else {
            throw Failure.badResponse
        }
        let actionPath = URLComponents(url: targetURL, resolvingAgainstBaseURL: false)?.percentEncodedPath ?? targetURL.path
        guard let form = WebHTMLParser.parseConfirmationPostForm(html: html, actionPath: actionPath) else {
            return
        }

        let postURL = try resolveFormAction(form.action, relativeTo: targetURL)
        try await beforeSend()
        try await postForm(session: session, url: postURL, form: form, referer: targetURL)
    }

    /// 公开查询数字 UID 对应的用户名（不带 Cookie、不跟随跳转）：3xx 取跳转目标，2xx 表示用户名即数字 ID。
    public func usernameOfId(_ id: Int) async throws -> String? {
        let url = BangumiSite.webBaseURL.appending(path: "/user/\(id)")
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(NetworkConstants.webUserAgent, forHTTPHeaderField: "User-Agent")
        let (_, response) = try await transport.perform(request, followRedirects: false)
        switch response.statusCode {
        case 300...399:
            guard let location = response.value(forHTTPHeaderField: "Location") else { return nil }
            return WebHTMLParser.parseRedirectUsername(location: location)
        case 200...299:
            return String(id)
        default:
            return nil
        }
    }

    /// 网页绝交 `userId`：提交 `/settings/privacy` 的绝交表单。
    public func block(
        session: WebSession,
        formhash: String,
        userId: Int,
        beforeSend: @Sendable () async throws -> Void
    ) async throws {
        let pageURL = BangumiSite.webBaseURL.appending(path: Self.accountPagePath)
        let form = WebPostForm(
            action: pageURL.absoluteString,
            fields: [
                FormField(name: "ignore_user", value: String(userId)),
                FormField(name: "formhash", value: formhash),
                FormField(name: "submit_ignore", value: "保存"),
            ]
        )
        try await beforeSend()
        try await postForm(session: session, url: pageURL, form: form, referer: pageURL)
    }

    /// 网页隐私设置页上的绝交名单行。
    public func blocklist(session: WebSession) async throws -> [BlocklistRow] {
        let pageURL = BangumiSite.webBaseURL.appending(path: Self.accountPagePath)
        let html = try await page(session: session, url: pageURL)
        return WebHTMLParser.blocklistRows(in: html)
    }

    /// 网页取消与 `userId` 的绝交：找到 `/settings/privacy` 对应 `ignore_reset={id}` 链接并 GET 提交。
    public func unblock(
        session: WebSession,
        userId: Int,
        beforeSend: @Sendable () async throws -> Void
    ) async throws {
        try await beforeSend()
        let rows = try await blocklist(session: session)
        guard let row = rows.first(where: { $0.id == userId }) else { return }
        let pageURL = BangumiSite.webBaseURL.appending(path: Self.accountPagePath)
        guard let targetURL = URL(string: row.unblockLink, relativeTo: pageURL)?.absoluteURL else {
            throw Failure.badResponse
        }
        try await beforeSend()
        _ = try await fetch(session: session, url: targetURL, referer: pageURL)
    }

    /// 网页修改「显示 NSFW 条目」勾选框（整张 `/settings` 表单串行现读现交，只改该项）。
    public func setShowNsfw(
        session: WebSession,
        show: Bool,
        beforeSend: @escaping @Sendable () async throws -> Void
    ) async throws {
        try await editSettings(
            session: session,
            edit: WebFormEdit(checks: [Self.nsfwCheckboxField: show]),
            beforeSend: beforeSend
        )
    }

    /// 网页修改个人资料（昵称、签名、自我介绍、头像；整张 `/settings` 表单串行现读现交，只改传入项）。
    public func editProfile(
        session: WebSession,
        edit: ProfileForm,
        beforeSend: @escaping @Sendable () async throws -> Void
    ) async throws {
        var values: [String: String] = [:]
        if let nickname = edit.nickname { values[Self.nicknameField] = nickname }
        if let sign = edit.sign { values[Self.signField] = sign }
        if let bio = edit.bio { values[Self.bioField] = bio }
        var files: [String: WebFormFile] = [:]
        if let jpeg = edit.avatarJpeg {
            files[Self.avatarField] = WebFormFile(
                filename: Self.avatarFilename,
                contentType: "image/jpeg",
                data: jpeg
            )
        }
        try await editSettings(
            session: session,
            edit: WebFormEdit(values: values, files: files),
            beforeSend: beforeSend
        )
    }

    /// 网页删除自己的动态：最多扫描前 5 页个人时间线寻找 `a.tml_del`，附加 `ajax=1` POST 提交并校验 `"status":"ok"`。
    public func eraseTimeline(
        session: WebSession,
        id: Int64,
        pageURL: @Sendable (Int) -> URL,
        beforeSend: @Sendable () async throws -> Void
    ) async throws {
        for pageNumber in 1...Self.timelinePagesScanned {
            let currentURL = try requireBgmSite(pageURL(pageNumber))
            try await beforeSend()
            let html = try await page(session: session, url: currentURL)
            let links = WebHTMLParser.timelineEraseLinks(in: html)
            if links.isEmpty { break }
            guard let matched = links.first(where: { $0.id == id }) else { continue }
            let separator = matched.href.contains("?") ? "&" : "?"
            let rawLink = "\(matched.href)\(separator)ajax=1"
            guard let target = URL(string: rawLink, relativeTo: currentURL)?.absoluteURL else {
                throw Failure.badResponse
            }
            let safeTarget = try requireBgmSite(target)
            try await beforeSend()

            var request = URLRequest(url: safeTarget)
            request.httpMethod = "POST"
            request.setValue(NetworkConstants.webUserAgent, forHTTPHeaderField: "User-Agent")
            request.setValue(session.cookie, forHTTPHeaderField: "Cookie")
            request.setValue(currentURL.absoluteString, forHTTPHeaderField: "Referer")
            request.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
            request.httpBody = Data()

            let (data, response) = try await transport.perform(request, followRedirects: false)
            if response.statusCode >= 400 {
                throw HTTPStatusError(statusCode: response.statusCode, body: data)
            }
            guard let text = String(data: data, encoding: .utf8),
                  WebHTMLParser.isAjaxEraseOK(text) else {
                throw Failure.badResponse
            }
            return
        }
        throw Failure.badResponse
    }

    /// 网页回帖补偿：现读话题/评论页提取 `/new_reply` 表单（遇 Turnstile 拒绝），提交正文与可选楼中楼父级信息。
    public func reply(
        session: WebSession,
        pageURL: URL,
        content: String,
        parent: WebReplyParent?,
        beforeSend: @Sendable () async throws -> Void
    ) async throws {
        let safePage = try requireBgmSite(pageURL)
        try await beforeSend()
        let html = try await page(session: session, url: safePage)
        guard let form = WebHTMLParser.replyForm(html: html, content: content, parent: parent) else {
            throw Failure.badResponse
        }
        let postURL = try resolveFormAction(form.action, relativeTo: safePage)
        try await beforeSend()
        try await postForm(session: session, url: postURL, form: form, referer: safePage)
    }

    /// 网页发送站内短信（新信/回复/新主题）：3xx 跳回会话页提取会话 ID；2xx 停留在写信页解析 `span.alarm` 拒绝原因。
    public func sendMessage(
        session: WebSession,
        formhash: String,
        message: PmOutgoing,
        referer: URL,
        beforeSend: @Sendable () async throws -> Void
    ) async throws -> Int {
        let safeTarget = try requireBgmSite(BgmWeb.pmCreateURL)
        let safeReferer = try requireBgmSite(referer)
        var fields: [FormField] = [
            FormField(name: "formhash", value: formhash),
            FormField(name: "msg_receivers", value: message.receiver),
        ]
        if let related = message.related {
            fields.append(FormField(name: "related", value: String(related)))
        }
        if message.newTopic {
            fields.append(FormField(name: "new_topic", value: "1"))
        }
        fields.append(FormField(name: "msg_title", value: message.title))
        fields.append(FormField(name: "msg_body", value: message.body))
        fields.append(FormField(name: "submit", value: "发送"))

        try await beforeSend()
        var request = URLRequest(url: safeTarget)
        request.httpMethod = "POST"
        request.setValue(NetworkConstants.webUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(session.cookie, forHTTPHeaderField: "Cookie")
        request.setValue(safeReferer.absoluteString, forHTTPHeaderField: "Referer")
        request.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.httpBody = formUrlEncodedBody(fields)

        let (data, response) = try await transport.perform(request, followRedirects: false)
        switch response.statusCode {
        case 300...399:
            guard let location = response.value(forHTTPHeaderField: "Location"),
                  let conversationId = PmPageParsers.conversationId(fromLocation: location) else {
                throw Failure.badResponse
            }
            return conversationId
        case 200...299:
            let html = String(data: data, encoding: .utf8) ?? ""
            throw Failure.rejected(PmPageParsers.pmRejection(in: html))
        default:
            throw HTTPStatusError(statusCode: response.statusCode, body: data)
        }
    }

    /// 网页顶栏未读短信数（`GET /json/notify`）。
    public func unreadMessages(session: WebSession) async throws -> WebUnreadMessages {
        let (data, _) = try await fetch(session: session, url: BgmWeb.webNotifyURL)
        return try PmPageParsers.unreadMessages(fromJSON: data)
    }

    /// 将网页未读短信全部标为已读（附加 `ajax=1` 并校验 `"status":"ok"`）。
    public func markMessagesRead(
        session: WebSession,
        link: String,
        beforeSend: @Sendable () async throws -> Void
    ) async throws {
        let separator = link.contains("?") ? "&" : "?"
        guard let target = URL(string: "\(link)\(separator)ajax=1", relativeTo: BangumiSite.webBaseURL)?.absoluteURL else {
            throw Failure.badResponse
        }
        try await beforeSend()
        let (data, _) = try await fetch(session: session, url: target)
        guard let text = String(data: data, encoding: .utf8),
              WebHTMLParser.isAjaxEraseOK(text) else {
            throw Failure.badResponse
        }
    }

    public func dollars(session: WebSession, since: Int64) async throws -> [DollarsRow] {
        let request = try dollarsRequest(session: session, url: BgmWeb.dollarsUpdatesURL(since: since))
        return try DollarsRow.parse(await dollarsResponse(request))
    }

    public func postDollars(
        session: WebSession,
        text: String,
        beforeSend: @Sendable () async throws -> Void
    ) async throws {
        var request = try dollarsRequest(session: session, url: BgmWeb.dollarsPostURL)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.httpBody = formUrlEncodedBody([FormField(name: "message", value: text)])
        try await beforeSend()
        _ = try await dollarsResponse(request)
    }

    private func dollarsRequest(session: WebSession, url: URL) throws -> URLRequest {
        var request = URLRequest(url: try requireBgmSite(url), cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue(NetworkConstants.webUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(session.cookie, forHTTPHeaderField: "Cookie")
        request.setValue(BgmWeb.dollarsURL.absoluteString, forHTTPHeaderField: "Referer")
        request.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        return request
    }

    private func dollarsResponse(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await transport.perform(request, followRedirects: false)
        if (300...399).contains(response.statusCode) { throw Failure.rejected(.webLoginRequired) }
        guard (200...299).contains(response.statusCode) else {
            throw HTTPStatusError(statusCode: response.statusCode, body: data)
        }
        return data
    }

    public func requireBgmSite(_ url: URL) throws -> URL {
        guard url.scheme?.lowercased() == "https",
              url.host?.lowercased() == BangumiSite.webBaseURL.host?.lowercased() else {
            throw Failure.badResponse
        }
        return url
    }

    // MARK: - Private

    private func editSettings(
        session: WebSession,
        edit: WebFormEdit,
        beforeSend: @escaping @Sendable () async throws -> Void
    ) async throws {
        try await settingsGate.withLock {
            let pageURL = BgmWeb.accountSettingsURL
            try await beforeSend()
            let html = try await self.page(session: session, url: pageURL)
            guard let form = WebHTMLParser.editedPostForm(html: html, edit: edit) else {
                throw Failure.rejected(.privacySettingUnavailable)
            }
            let postURL = try self.resolveFormAction(form.action, relativeTo: pageURL)
            try await beforeSend()
            try await self.postForm(session: session, url: postURL, form: form, referer: pageURL)
        }
    }

    private func resolveFormAction(_ action: String, relativeTo baseURL: URL) throws -> URL {
        if action.isEmpty {
            return try requireBgmSite(baseURL)
        }
        guard let resolved = URL(string: action, relativeTo: baseURL)?.absoluteURL else {
            throw Failure.badResponse
        }
        return try requireBgmSite(resolved)
    }

    private func fetch(
        session: WebSession,
        url: URL,
        referer: URL? = nil
    ) async throws -> (Data, HTTPURLResponse) {
        let safeURL = try requireBgmSite(url)
        var request = URLRequest(url: safeURL)
        request.httpMethod = "GET"
        request.setValue(NetworkConstants.webUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(session.cookie, forHTTPHeaderField: "Cookie")
        if let referer {
            let safeReferer = try requireBgmSite(referer)
            request.setValue(safeReferer.absoluteString, forHTTPHeaderField: "Referer")
        }
        let (data, response) = try await transport.perform(request, followRedirects: false)
        if response.statusCode >= 400 {
            throw HTTPStatusError(statusCode: response.statusCode, body: data)
        }
        return (data, response)
    }

    private func postForm(
        session: WebSession,
        url: URL,
        form: WebPostForm,
        referer: URL
    ) async throws {
        let safeURL = try requireBgmSite(url)
        let safeReferer = try requireBgmSite(referer)
        var request = URLRequest(url: safeURL)
        request.httpMethod = "POST"
        request.setValue(NetworkConstants.webUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(session.cookie, forHTTPHeaderField: "Cookie")
        request.setValue(safeReferer.absoluteString, forHTTPHeaderField: "Referer")

        if form.isMultipart || !form.files.isEmpty {
            let boundary = "ChogumiBoundary-\(UUID().uuidString.replacing("-", with: ""))"
            request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
            request.httpBody = multipartBody(fields: form.fields, files: form.files, boundary: boundary)
        } else {
            request.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
            request.httpBody = formUrlEncodedBody(form.fields)
        }

        let (data, response) = try await transport.perform(request, followRedirects: false)
        if response.statusCode >= 400 {
            throw HTTPStatusError(statusCode: response.statusCode, body: data)
        }
    }

    private func multipartBody(
        fields: [FormField],
        files: [WebPostForm.FilePart],
        boundary: String
    ) -> Data {
        var body = Data()
        for field in fields {
            let escapedName = field.name.replacing("\"", with: "%22")
            body.append(Data("--\(boundary)\r\n".utf8))
            body.append(Data("Content-Disposition: form-data; name=\"\(escapedName)\"\r\n\r\n".utf8))
            body.append(Data(field.value.utf8))
            body.append(Data("\r\n".utf8))
        }
        for part in files {
            let escapedName = part.name.replacing("\"", with: "%22")
            let escapedFilename = part.file.filename.replacing("\"", with: "%22")
            body.append(Data("--\(boundary)\r\n".utf8))
            body.append(Data("Content-Disposition: form-data; name=\"\(escapedName)\"; filename=\"\(escapedFilename)\"\r\n".utf8))
            body.append(Data("Content-Type: \(part.file.contentType)\r\n\r\n".utf8))
            body.append(part.file.data)
            body.append(Data("\r\n".utf8))
        }
        body.append(Data("--\(boundary)--\r\n".utf8))
        return body
    }

    private func formUrlEncodedBody(_ fields: [FormField]) -> Data {
        let pairs = fields.map { "\(formEncode($0.name))=\(formEncode($0.value))" }
        return Data(pairs.joined(separator: "&").utf8)
    }

    private func formEncode(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._*")
        let encoded = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
        return encoded.replacing("%20", with: "+")
    }
}
