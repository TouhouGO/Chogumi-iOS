import ChogumiModel
import Foundation

/// 网页表单里的单个提交字段。
public struct FormField: Sendable, Equatable {
    public let name: String
    public let value: String

    public init(name: String, value: String) {
        self.name = name
        self.value = value
    }
}

/// 网页表单上传的单个二进制文件。
public struct WebFormFile: Sendable, Equatable {
    public let filename: String
    public let contentType: String
    public let data: Data

    public init(filename: String, contentType: String, data: Data) {
        self.filename = filename
        self.contentType = contentType
        self.data = data
    }
}

/// 网页表单编辑意图（未提及的控件原样按页面当前值提交）。
public struct WebFormEdit: Sendable, Equatable {
    public let values: [String: String]
    public let checks: [String: Bool]
    public let files: [String: WebFormFile]

    public init(
        values: [String: String] = [:],
        checks: [String: Bool] = [:],
        files: [String: WebFormFile] = [:]
    ) {
        self.values = values
        self.checks = checks
        self.files = files
    }
}

/// 网页 POST 表单（提交地址、字段列表、是否分段编码及附带上传文件）。
public struct WebPostForm: Sendable, Equatable {
    public struct FilePart: Sendable, Equatable {
        public let name: String
        public let file: WebFormFile

        public init(name: String, file: WebFormFile) {
            self.name = name
            self.file = file
        }
    }

    public let action: String
    public let fields: [FormField]
    public let isMultipart: Bool
    public let files: [FilePart]

    public init(
        action: String,
        fields: [FormField],
        isMultipart: Bool = false,
        files: [FilePart] = []
    ) {
        self.action = action
        self.fields = fields
        self.isMultipart = isMultipart
        self.files = files
    }
}

/// bgm.tv 网页 HTML 解析工具：提取 `CHOBITS_UID`、`formhash`、POST 表单、绝交名单与动态删除链接。
public enum WebHTMLParser {
    private static let valueInputTypes: Set<String> = [
        "text", "hidden", "password", "email", "url", "tel", "number",
        "search", "color", "date", "datetime-local", "month", "week", "time", "range",
    ]
    private static let textInputTypes: Set<String> = [
        "text", "email", "url", "tel", "number", "search",
    ]
    private static let ignoredInputTypes: Set<String> = [
        "file", "button", "reset", "image",
    ]

    public static func webUserId(in html: String) -> Int? {
        let pattern = /CHOBITS_UID\s*=\s*(\d+)/
        guard let match = html.firstMatch(of: pattern) else { return nil }
        return Int(match.output.1)
    }

    public static func formhash(in html: String) -> String? {
        let cleaned = stripHTMLComments(html)
        for tag in scanOpeningTags(named: "input", in: cleaned) {
            if tag.attributes["name"] == "formhash",
               let value = tag.attributes["value"],
               !value.isEmpty {
                return value
            }
        }

        let logoutPattern = #//logout/([0-9a-f]+)/#
            .ignoresCase()
        let ghPattern = #/[?&]gh=([0-9a-f]+)/#
            .ignoresCase()

        for tag in scanOpeningTags(named: "a", in: cleaned) {
            guard let href = tag.attributes["href"] else { continue }
            if let logoutMatch = href.firstMatch(of: logoutPattern) {
                return String(logoutMatch.output.1)
            }
            if let ghMatch = href.firstMatch(of: ghPattern) {
                return String(ghMatch.output.1)
            }
        }
        return nil
    }

    public static func parseWebAccount(html: String) throws -> WebAccount {
        guard let userId = webUserId(in: html) else {
            throw Failure.badResponse
        }
        if userId == 0 {
            throw Failure.rejected(.webLoginRequired)
        }
        guard let hash = formhash(in: html) else {
            throw Failure.badResponse
        }
        return WebAccount(userId: userId, formhash: hash)
    }

    public static func parseConfirmationPostForm(html: String, actionPath: String) -> WebPostForm? {
        let cleaned = stripHTMLComments(html)
        for form in scanElements(named: "form", in: cleaned) {
            guard form.attributes["method"]?.lowercased() == "post" else { continue }
            let action = form.attributes["action"] ?? ""
            if !action.isEmpty, !action.hasPrefix("?"), !action.contains(actionPath) {
                continue
            }
            var submitted = false
            var fields: [FormField] = []
            for input in scanOpeningTags(named: "input", in: form.innerHTML) {
                guard let name = input.attributes["name"],
                      !name.isEmpty,
                      !input.attributes.has("disabled") else {
                    continue
                }
                let type = inputType(of: input.attributes)
                if type == "hidden" {
                    fields.append(FormField(name: name, value: input.attributes["value"] ?? ""))
                } else if type == "submit", !submitted {
                    fields.append(FormField(name: name, value: input.attributes["value"] ?? ""))
                    submitted = true
                }
            }
            let isMultipart = form.attributes["enctype"]?.lowercased() == "multipart/form-data"
            return WebPostForm(action: action, fields: fields, isMultipart: isMultipart)
        }
        return nil
    }

    public static func parseAuthorizeForm(html: String) -> WebPostForm? {
        parseConfirmationPostForm(html: html, actionPath: "/oauth/authorize")
    }

    /// 抽取携带 `edit` 目标控件的 POST 表单，按浏览器提交语义保留其余所有现有控件值；
    /// 任一目标控件缺失、类型不匹配、被 `disabled`，或表单含无法精确判断的控件（`<select multiple>`、
    /// 带 `name` 的 `<button>`、未知 `<input>` 类型）时返回 `nil`，宁可不提交也不误清空别的设置。
    public static func editedPostForm(html: String, edit: WebFormEdit) -> WebPostForm? {
        let wanted = Set(edit.values.keys)
            .union(edit.checks.keys)
            .union(edit.files.keys)
        guard !wanted.isEmpty else { return nil }
        let cleaned = stripHTMLComments(html)
        let postForms = scanElements(named: "form", in: cleaned)
            .filter { $0.attributes["method"]?.lowercased() == "post" }

        var matchedForm: (element: ScannedElement, controls: [ScannedControl])?
        for form in postForms {
            let controls = scanFormControls(in: form.innerHTML)
            let names = Set(controls.compactMap { $0.attributes["name"] })
            if wanted.isSubset(of: names) {
                matchedForm = (form, controls)
                break
            }
        }
        guard let (form, controls) = matchedForm else { return nil }

        let editableNames = Set(
            controls.compactMap { control -> String? in
                guard let name = control.attributes["name"],
                      !control.attributes.has("disabled"),
                      isEditable(control, for: edit) else {
                    return nil
                }
                return name
            }
        )
        guard wanted.isSubset(of: editableNames) else { return nil }

        var submitted = false
        var fields: [FormField] = []
        for control in controls {
            let name = control.attributes["name"]
            let disabled = control.attributes.has("disabled")
            switch control.tagName {
            case "input":
                let type = inputType(of: control.attributes)
                guard let name, !disabled, !ignoredInputTypes.contains(type) else {
                    continue
                }
                if type == "checkbox" {
                    let on = edit.checks[name] ?? control.attributes.has("checked")
                    if on {
                        fields.append(FormField(name: name, value: control.attributes["value"] ?? "on"))
                    }
                } else if type == "radio" {
                    if control.attributes.has("checked") {
                        fields.append(FormField(name: name, value: control.attributes["value"] ?? "on"))
                    }
                } else if type == "submit" {
                    if !submitted {
                        fields.append(FormField(name: name, value: control.attributes["value"] ?? ""))
                        submitted = true
                    }
                } else if valueInputTypes.contains(type) {
                    fields.append(FormField(name: name, value: edit.values[name] ?? control.attributes["value"] ?? ""))
                } else {
                    return nil
                }
            case "textarea":
                guard let name, !disabled else { continue }
                let raw = stripSingleLeadingNewline(control.innerHTML)
                let current = unescapeHTMLEntities(raw)
                fields.append(FormField(name: name, value: edit.values[name] ?? current))
            case "select":
                if control.attributes.has("multiple") {
                    return nil
                }
                guard let name, !disabled else { continue }
                let options = scanElements(named: "option", in: control.innerHTML)
                guard let chosen = options.first(where: { $0.attributes.has("selected") }) ?? options.first else {
                    continue
                }
                let optionValue: String
                if chosen.attributes.has("value") {
                    optionValue = chosen.attributes["value"] ?? ""
                } else {
                    let stripped = chosen.innerHTML.replacing(/<[^>]+>/, with: "")
                    optionValue = unescapeHTMLEntities(stripped).trimmingCharacters(in: .whitespacesAndNewlines)
                }
                fields.append(FormField(name: name, value: optionValue))
            case "button":
                if name != nil, !disabled {
                    let type = (control.attributes["type"] ?? "").lowercased()
                    if type.isEmpty || type == "submit" {
                        return nil
                    }
                }
            default:
                continue
            }
        }

        let isMultipart = form.attributes["enctype"]?.lowercased() == "multipart/form-data"
        let fileParts = edit.files
            .sorted { $0.key < $1.key }
            .map { WebPostForm.FilePart(name: $0.key, file: $0.value) }
        return WebPostForm(
            action: form.attributes["action"] ?? "",
            fields: fields,
            isMultipart: isMultipart,
            files: fileParts
        )
    }

    /// 隐私设置页 `/settings/privacy` 中的绝交名单行（识别 `tr` 中带 `tip_i` 类且含 `ignore_reset={uid}` 的链接）。
    public static func blocklistRows(in html: String) -> [BlocklistRow] {
        let cleaned = stripHTMLComments(html)
        let hrefPattern = #/^(?:https?://[^/?#]+)?/settings/privacy\?(?:[^#]*&)?ignore_reset=(\d+)(?:[&#].*)?$/#
        var rows: [BlocklistRow] = []
        for tr in scanElements(named: "tr", in: cleaned) {
            for anchor in scanOpeningTags(named: "a", in: tr.innerHTML) {
                guard hasCSSClass("tip_i", in: anchor.attributes),
                      let href = anchor.attributes["href"],
                      let match = href.wholeMatch(of: hrefPattern),
                      let uid = Int(match.output.1) else {
                    continue
                }
                rows.append(BlocklistRow(id: uid, unblockLink: href))
                break
            }
        }
        return rows
    }

    /// 个人时间线网页上的动态删除链接（`a.tml_del[href]`）。
    public static func timelineEraseLinks(in html: String) -> [TimelineEraseLink] {
        let cleaned = stripHTMLComments(html)
        let trailingIdPattern = #//(\d+)/?$/#
        var links: [TimelineEraseLink] = []
        for anchor in scanOpeningTags(named: "a", in: cleaned) {
            guard hasCSSClass("tml_del", in: anchor.attributes),
                  let href = anchor.attributes["href"] else {
                continue
            }
            let pathPart = String(href.prefix { $0 != "?" && $0 != "#" })
            guard let match = pathPart.firstMatch(of: trailingIdPattern),
                  let id = Int64(match.output.1) else {
                continue
            }
            links.append(TimelineEraseLink(id: id, href: href))
        }
        return links
    }

    /// 解析 `/user/{id}` 跳转目标中的用户名路径段。
    public static func parseRedirectUsername(location: String) -> String? {
        let pattern = #/^(?:https?://[^/]+)?/user/([^/?#]+)/?$/#
        guard let match = location.trimmingCharacters(in: .whitespacesAndNewlines).wholeMatch(of: pattern) else {
            return nil
        }
        let raw = String(match.output.1)
        return raw.removingPercentEncoding ?? raw
    }

    /// 网页 `ajax=1` 操作响应是否返回 `"status":"ok"`。
    public static func isAjaxEraseOK(_ responseText: String) -> Bool {
        responseText.firstMatch(of: /"status"\s*:\s*"ok"/) != nil
    }

    /// 小组网页上加入（`joined == true`）或退出（`joined == false`）`name` 小组的站内操作链接。
    public static func groupMembershipLink(in html: String, name: String, joined: Bool) -> String? {
        let cleaned = stripHTMLComments(html)
        let action = joined ? "join" : "bye"
        let escapedSite = NSRegularExpression.escapedPattern(for: BangumiSite.webBaseURL.absoluteString)
        let escapedName = NSRegularExpression.escapedPattern(for: name)
        guard let regex = try? NSRegularExpression(
            pattern: "^(?:\(escapedSite))?/group/\(escapedName)/\(action)\\b.*$"
        ) else {
            return nil
        }
        for anchor in scanOpeningTags(named: "a", in: cleaned) {
            guard let href = anchor.attributes["href"] else { continue }
            let range = NSRange(href.startIndex..<href.endIndex, in: href)
            if regex.firstMatch(in: href, range: range) != nil {
                return href
            }
        }
        return nil
    }

    /// 提取话题/评论区网页的 `/new_reply` POST 表单并填入正文（楼中楼附带 `related`/`sub_reply_uid`/`post_uid`）。
    /// 任一回复表单含 Turnstile 控件（`.cf-turnstile` 或 `[name=cf-turnstile-response]`）时返回 `nil` 拒绝提交。
    public static func replyForm(
        html: String,
        content: String,
        parent: WebReplyParent?
    ) -> WebPostForm? {
        let cleaned = stripHTMLComments(html)
        let replyForms = scanElements(named: "form", in: cleaned).filter { form in
            form.attributes["method"]?.lowercased() == "post" &&
                (form.attributes["action"] ?? "").contains("/new_reply")
        }
        guard !replyForms.isEmpty else { return nil }
        for form in replyForms {
            if hasTurnstileWidget(in: form.innerHTML) {
                return nil
            }
        }
        let target = replyForms[0]
        let reconstructed = "<form method=\"post\" action=\"\(escapeAttribute(target.attributes["action"] ?? ""))\"" +
            (target.attributes["enctype"].map { " enctype=\"\(escapeAttribute($0))\"" } ?? "") +
            ">\(target.innerHTML)</form>"
        guard let base = editedPostForm(html: reconstructed, edit: WebFormEdit(values: ["content": content])) else {
            return nil
        }
        guard let parent else {
            return base
        }
        let nestedFields = [
            FormField(name: "related", value: String(parent.postId)),
            FormField(name: "sub_reply_uid", value: String(parent.userId)),
            FormField(name: "post_uid", value: String(parent.userId)),
        ]
        let nestedNames = Set(nestedFields.map(\.name))
        let merged = base.fields.filter { !nestedNames.contains($0.name) } + nestedFields
        return WebPostForm(
            action: base.action,
            fields: merged,
            isMultipart: base.isMultipart,
            files: base.files
        )
    }

    private static func hasTurnstileWidget(in html: String) -> Bool {
        var idx = html.startIndex
        while idx < html.endIndex {
            guard let lt = html[idx...].firstIndex(of: "<") else { break }
            if let tag = parseOpeningTag(in: html, from: lt) {
                if hasCSSClass("cf-turnstile", in: tag.attributes) ||
                    tag.attributes["name"] == "cf-turnstile-response" {
                    return true
                }
                idx = tag.endIndex
            } else {
                idx = html.index(after: lt)
            }
        }
        return false
    }

    private static func escapeAttribute(_ value: String) -> String {
        value
            .replacing("&", with: "&amp;")
            .replacing("\"", with: "&quot;")
    }

    /// 登录出错页 → 拒绝原因：先识别暂时封禁，再读取 `div.message` 内的 `p.text`。
    public static func signInRejection(in html: String) -> RejectReason {
        if html.contains("分钟内您将不能登录本站") {
            return .loginTooManyAttempts
        }
        let messageText = extractMessageText(from: html)
        if messageText.contains("验证码") {
            return .loginCaptchaWrong
        }
        let credentialWords = ["密码", "邮箱", "Email", "帐号", "账号"]
        if credentialWords.contains(where: { messageText.contains($0) }) {
            return .loginCredentialsWrong
        }
        return .loginFailed
    }

    /// 服务端 HTML 转义文本严格单层解码（保留 BBCode 原文，避免 `&amp;lt;` 被二次解码为 `<`）。
    public static func unescapeHTMLEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        let entityPattern = /&(#x[0-9a-fA-F]+|#[0-9]+|amp|lt|gt|quot|apos|nbsp);/
        var output = ""
        output.reserveCapacity(text.count)
        var cursor = text.startIndex
        for match in text.matches(of: entityPattern) {
            output.append(contentsOf: text[cursor..<match.range.lowerBound])
            let entity = match.output.1
            let replacement: String? = switch entity {
            case "amp": "&"
            case "lt": "<"
            case "gt": ">"
            case "quot": "\""
            case "apos": "'"
            case "nbsp": "\u{00A0}"
            default:
                if entity.hasPrefix("#x") {
                    UInt32(entity.dropFirst(2), radix: 16).flatMap(UnicodeScalar.init).map(String.init)
                } else if entity.hasPrefix("#") {
                    UInt32(entity.dropFirst(1), radix: 10).flatMap(UnicodeScalar.init).map(String.init)
                } else {
                    nil
                }
            }
            output.append(replacement ?? String(text[match.range]))
            cursor = match.range.upperBound
        }
        output.append(contentsOf: text[cursor..<text.endIndex])
        return output
    }

    // MARK: - Internal HTML Scanner Helpers

    private struct HTMLAttributes {
        let values: [String: String]
        let present: Set<String>

        subscript(_ name: String) -> String? {
            values[name.lowercased()]
        }

        func has(_ name: String) -> Bool {
            present.contains(name.lowercased())
        }
    }

    private struct ScannedOpeningTag {
        let tagName: String
        let attributes: HTMLAttributes
        let endIndex: String.Index
    }

    private struct ScannedElement {
        let tagName: String
        let attributes: HTMLAttributes
        let innerHTML: String
    }

    private struct ScannedControl {
        let tagName: String
        let attributes: HTMLAttributes
        let innerHTML: String
    }

    private static func stripHTMLComments(_ html: String) -> String {
        guard html.contains("<!--") else { return html }
        return html.replacing(/<!--[\s\S]*?-->/, with: "")
    }

    private static func inputType(of attrs: HTMLAttributes) -> String {
        let raw = (attrs["type"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return raw.isEmpty ? "text" : raw
    }

    private static func isEditable(_ control: ScannedControl, for edit: WebFormEdit) -> Bool {
        guard let name = control.attributes["name"] else { return false }
        switch control.tagName {
        case "textarea":
            return edit.values[name] != nil
        case "input":
            let type = inputType(of: control.attributes)
            if type == "checkbox" { return edit.checks[name] != nil }
            if type == "file" { return edit.files[name] != nil }
            if textInputTypes.contains(type) { return edit.values[name] != nil }
            return false
        default:
            return false
        }
    }

    private static func stripSingleLeadingNewline(_ text: String) -> String {
        guard let first = text.first, first == "\r\n" || first == "\n" || first == "\r" else {
            return text
        }
        return String(text.dropFirst())
    }

    private static func hasCSSClass(_ target: String, in attrs: HTMLAttributes) -> Bool {
        guard let classValue = attrs["class"] else { return false }
        return classValue.split(whereSeparator: \.isWhitespace).contains { $0 == target }
    }

    private static func extractMessageText(from html: String) -> String {
        let messageBlockPattern = /<div\b[^>]*class\s*=\s*["'][^"']*\bmessage\b[^"']*["'][^>]*>([\s\S]*?)<\/div>/
            .ignoresCase()
        let textParagraphPattern = /<p\b[^>]*class\s*=\s*["'][^"']*\btext\b[^"']*["'][^>]*>([\s\S]*?)<\/p>/
            .ignoresCase()
        let tagStripPattern = /<[^>]+>/

        guard let blockMatch = html.firstMatch(of: messageBlockPattern) else { return "" }
        let searchScope = String(blockMatch.output.1)
        guard let pMatch = searchScope.firstMatch(of: textParagraphPattern) else { return "" }
        let stripped = String(pMatch.output.1).replacing(tagStripPattern, with: "")
        return unescapeHTMLEntities(stripped).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func scanOpeningTags(named targetName: String, in html: String) -> [ScannedOpeningTag] {
        let loweredTarget = targetName.lowercased()
        var results: [ScannedOpeningTag] = []
        var idx = html.startIndex
        while idx < html.endIndex {
            guard let lt = html[idx...].firstIndex(of: "<") else { break }
            let afterLt = html.index(after: lt)
            guard afterLt < html.endIndex else { break }
            if let tag = parseOpeningTag(in: html, from: lt) {
                if tag.tagName == loweredTarget {
                    results.append(tag)
                }
                idx = tag.endIndex
            } else {
                idx = afterLt
            }
        }
        return results
    }

    private static func scanElements(named targetName: String, in html: String) -> [ScannedElement] {
        let loweredTarget = targetName.lowercased()
        var results: [ScannedElement] = []
        var idx = html.startIndex
        while idx < html.endIndex {
            guard let lt = html[idx...].firstIndex(of: "<") else { break }
            if let tag = parseOpeningTag(in: html, from: lt), tag.tagName == loweredTarget {
                if let close = findClosingTag(named: loweredTarget, in: html, from: tag.endIndex) {
                    let inner = String(html[tag.endIndex..<close.start])
                    results.append(ScannedElement(tagName: loweredTarget, attributes: tag.attributes, innerHTML: inner))
                    idx = close.end
                } else {
                    idx = tag.endIndex
                }
            } else {
                idx = html.index(after: lt)
            }
        }
        return results
    }

    private static func scanFormControls(in formInnerHTML: String) -> [ScannedControl] {
        let controlTags: Set<String> = ["input", "textarea", "select", "button"]
        var controls: [ScannedControl] = []
        var idx = formInnerHTML.startIndex
        while idx < formInnerHTML.endIndex {
            guard let lt = formInnerHTML[idx...].firstIndex(of: "<") else { break }
            if let tag = parseOpeningTag(in: formInnerHTML, from: lt), controlTags.contains(tag.tagName) {
                if tag.tagName == "input" {
                    controls.append(ScannedControl(tagName: "input", attributes: tag.attributes, innerHTML: ""))
                    idx = tag.endIndex
                } else if let close = findClosingTag(named: tag.tagName, in: formInnerHTML, from: tag.endIndex) {
                    let inner = String(formInnerHTML[tag.endIndex..<close.start])
                    controls.append(ScannedControl(tagName: tag.tagName, attributes: tag.attributes, innerHTML: inner))
                    idx = close.end
                } else {
                    idx = tag.endIndex
                }
            } else {
                idx = formInnerHTML.index(after: lt)
            }
        }
        return controls
    }

    private static func findClosingTag(
        named loweredName: String,
        in html: String,
        from start: String.Index
    ) -> (start: String.Index, end: String.Index)? {
        var idx = start
        while idx < html.endIndex {
            guard let lt = html[idx...].firstIndex(of: "<") else { return nil }
            let next = html.index(after: lt)
            guard next < html.endIndex else { return nil }
            if html[next] == "/" {
                var nameStart = html.index(after: next)
                while nameStart < html.endIndex, html[nameStart].isWhitespace {
                    nameStart = html.index(after: nameStart)
                }
                var nameEnd = nameStart
                while nameEnd < html.endIndex, isTagNameChar(html[nameEnd]) {
                    nameEnd = html.index(after: nameEnd)
                }
                if html[nameStart..<nameEnd].lowercased() == loweredName {
                    if let gt = html[nameEnd...].firstIndex(of: ">") {
                        return (lt, html.index(after: gt))
                    }
                    return nil
                }
            }
            idx = next
        }
        return nil
    }

    private static func parseOpeningTag(in html: String, from lt: String.Index) -> ScannedOpeningTag? {
        let nameStart = html.index(after: lt)
        guard nameStart < html.endIndex, isTagNameStart(html[nameStart]) else { return nil }
        var nameEnd = nameStart
        while nameEnd < html.endIndex, isTagNameChar(html[nameEnd]) {
            nameEnd = html.index(after: nameEnd)
        }
        let tagName = html[nameStart..<nameEnd].lowercased()

        // 查找标签结束 `>`（跳过单双引号内的字符）
        var scan = nameEnd
        var quote: Character?
        var gtIndex: String.Index?
        while scan < html.endIndex {
            let ch = html[scan]
            if let q = quote {
                if ch == q { quote = nil }
            } else if ch == "\"" || ch == "'" {
                quote = ch
            } else if ch == ">" {
                gtIndex = scan
                break
            }
            scan = html.index(after: scan)
        }
        guard let gt = gtIndex else { return nil }
        let attrsRaw = html[nameEnd..<gt]
        let attributes = parseAttributes(attrsRaw)
        return ScannedOpeningTag(tagName: tagName, attributes: attributes, endIndex: html.index(after: gt))
    }

    private static func parseAttributes(_ raw: Substring) -> HTMLAttributes {
        var values: [String: String] = [:]
        var present: Set<String> = []
        var idx = raw.startIndex
        while idx < raw.endIndex {
            while idx < raw.endIndex, raw[idx].isWhitespace || raw[idx] == "/" {
                idx = raw.index(after: idx)
            }
            guard idx < raw.endIndex else { break }
            let nameStart = idx
            while idx < raw.endIndex, !raw[idx].isWhitespace, raw[idx] != "=", raw[idx] != "/", raw[idx] != ">" {
                idx = raw.index(after: idx)
            }
            guard idx > nameStart else {
                idx = raw.index(after: idx)
                continue
            }
            let name = raw[nameStart..<idx].lowercased()
            present.insert(name)

            while idx < raw.endIndex, raw[idx].isWhitespace {
                idx = raw.index(after: idx)
            }
            guard idx < raw.endIndex, raw[idx] == "=" else {
                continue
            }
            idx = raw.index(after: idx)
            while idx < raw.endIndex, raw[idx].isWhitespace {
                idx = raw.index(after: idx)
            }
            guard idx < raw.endIndex else {
                values[name] = ""
                break
            }
            let ch = raw[idx]
            if ch == "\"" || ch == "'" {
                let quote = ch
                let valStart = raw.index(after: idx)
                var valEnd = valStart
                while valEnd < raw.endIndex, raw[valEnd] != quote {
                    valEnd = raw.index(after: valEnd)
                }
                values[name] = unescapeHTMLEntities(String(raw[valStart..<valEnd]))
                idx = valEnd < raw.endIndex ? raw.index(after: valEnd) : valEnd
            } else {
                let valStart = idx
                while idx < raw.endIndex, !raw[idx].isWhitespace, raw[idx] != ">" {
                    idx = raw.index(after: idx)
                }
                values[name] = unescapeHTMLEntities(String(raw[valStart..<idx]))
            }
        }
        return HTMLAttributes(values: values, present: present)
    }

    private static func isTagNameStart(_ ch: Character) -> Bool {
        ch.isASCII && ch.isLetter
    }

    private static func isTagNameChar(_ ch: Character) -> Bool {
        ch.isASCII && (ch.isLetter || ch.isNumber || ch == "-" || ch == "_" || ch == ":")
    }
}
