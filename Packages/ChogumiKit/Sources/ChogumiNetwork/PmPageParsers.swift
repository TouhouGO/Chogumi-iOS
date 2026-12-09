import ChogumiModel
import Foundation

/// 站内短信网页解析器（会话列表、会话页、发信拒绝页、未读数 JSON）与旧站渲染 HTML → BBCode 还原器。
public enum PmPageParsers {
    private static let voidTags: Set<String> = [
        "area", "base", "br", "col", "embed", "hr", "img", "input",
        "link", "meta", "param", "source", "track", "wbr",
    ]
    private static let alignValues: Set<String> = ["left", "center", "right"]

    // MARK: - 公开解析接口

    /// 解析 `/pm/inbox.chii` 会话列表页（最近在前；无 `#contentPM` 或 `.pm-conversation-list` 抛出 `.badResponse`）。
    public static func conversationRows(in html: String) throws -> [PmConversationRow] {
        let root = parseHTMLFragment(html)
        guard let contentPM = root.firstElement(where: { $0.id == "contentPM" }),
              let list = contentPM.firstElement(where: { $0.hasClass("pm-conversation-list") }) else {
            throw Failure.badResponse
        }
        let conversationHrefRegex = #//pm/conversation/(\d+)\.chii/#
        var rows: [PmConversationRow] = []
        for item in list.allElements(where: { $0.tagName == "a" && $0.hasClass("pm-conversation-item") && $0.attribute("href") != nil }) {
            guard let href = item.attribute("href"),
                  let match = href.firstMatch(of: conversationHrefRegex),
                  let id = Int(match.output.1) else {
                continue
            }
            let avatar = extractAvatarURL(from: item.firstElement(where: { $0.hasClass("avatarNeue") }))
            let peerName = item.firstElement(where: { $0.hasClass("pm-conversation-name") })?.normalizedText() ?? ""
            let date = item.firstElement(where: { $0.hasClass("pm-conversation-date") })?.normalizedText() ?? ""
            let preview = item.firstElement(where: { $0.hasClass("pm-conversation-desc") })?.wholeText()
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let unreadText = item.firstElement(where: { $0.hasClass("pm-conversation-unread") })?
                .normalizedText()
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let unread = Int(unreadText) ?? 0
            rows.append(
                PmConversationRow(
                    id: id,
                    peerName: peerName,
                    peerAvatar: avatar,
                    peerId: avatarUserId(from: avatar),
                    date: date,
                    preview: preview,
                    unread: unread
                )
            )
        }
        return rows
    }

    /// 解析 `/pm/conversation/{id}.chii` 会话页；无打开的会话（信已删光）返回 `nil`；非短信页抛出 `.badResponse`。
    public static func conversation(in html: String) throws -> PmConversationPage? {
        let root = parseHTMLFragment(html)
        guard let contentPM = root.firstElement(where: { $0.id == "contentPM" }) else {
            throw Failure.badResponse
        }
        guard let panel = contentPM.firstElement(where: { $0.hasClass("pm-chat-panel") }),
              let list = panel.firstElement(where: { $0.hasClass("pm-message-list") }) else {
            return nil
        }

        let titleStrong = panel.firstElement(where: { $0.hasClass("pm-chat-title") })?
            .firstElement(where: { $0.tagName == "strong" })
        let peerLink = titleStrong?
            .firstElement(where: { $0.tagName == "a" && $0.attribute("href") != nil })
        let userPathRegex = #/^(?:https?://[^/]+)?/user/([^/?#]+)/?$/#
        let peerKey: String = peerLink?.attribute("href").flatMap { href in
            href.wholeMatch(of: userPathRegex).map { match in
                let raw = String(match.output.1)
                return raw.removingPercentEncoding ?? raw
            }
        } ?? ""

        let headerAvatar = panel.firstElement(where: { $0.hasClass("pm-chat-header") })?
            .firstElement(where: { $0.hasClass("avatarNeue") })
        let peerAvatar = extractAvatarURL(from: headerAvatar)

        let form = panel.firstElement(where: { $0.tagName == "form" && $0.id == "pmReplyForm" })
        let rawReceiver = form?
            .firstElement(where: { $0.tagName == "input" && $0.attribute("name") == "msg_receivers" })?
            .attribute("value")?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let replyReceiver: String? = rawReceiver.isEmpty ? nil : rawReceiver

        let peerId: Int? = positiveInt(replyReceiver)
            ?? positiveInt(peerKey)
            ?? avatarUserId(from: peerAvatar)

        let linkedName = peerLink?.normalizedText() ?? ""
        let peerName = !linkedName.isEmpty ? linkedName : (titleStrong?.normalizedText() ?? "")

        let threadParamRegex = #/[?&]thread=(\d+)/#
        var threads: [PmThreadRef] = []
        if let filterBar = panel.firstElement(where: { $0.hasClass("pm-thread-filter") }) {
            for link in filterBar.allElements(where: { $0.tagName == "a" && $0.attribute("href") != nil }) {
                if let href = link.attribute("href"),
                   let match = href.firstMatch(of: threadParamRegex),
                   let tid = Int(match.output.1) {
                    threads.append(PmThreadRef(id: tid, title: link.normalizedText()))
                }
            }
        }

        let messageIdRegex = #/^msg_(\d+)$/#
        let sentAtRegex = #/\d{4}-\d{1,2}-\d{1,2} \d{1,2}:\d{2}/#
        var messages: [PmMessageItem] = []
        var claimed = Set<Int>()
        var currentTitle: String?
        var currentThreadId: Int?

        for child in list.elementChildren {
            if child.hasClass("pm-thread-label") {
                currentTitle = child.normalizedText()
                currentThreadId = nil
            } else if child.hasClass("pm-message") {
                guard let idMatch = child.id?.wholeMatch(of: messageIdRegex),
                      let msgId = Int(idMatch.output.1) else {
                    continue
                }
                let threadId: Int
                if let active = currentThreadId {
                    threadId = active
                } else {
                    let resolved = resolveThreadId(
                        firstMessageId: msgId,
                        title: currentTitle,
                        threads: threads,
                        claimed: claimed
                    )
                    currentThreadId = resolved
                    claimed.insert(resolved)
                    threadId = resolved
                }
                let bodyHTML = child.firstElement(where: { $0.hasClass("pm-message-body") })?.innerRawHTML ?? ""
                let infoText = child.firstElement(where: { $0.hasClass("pm-message-info") })?.normalizedText() ?? ""
                let sentAt = infoText.firstMatch(of: sentAtRegex).map { String($0.output) } ?? ""
                messages.append(
                    PmMessageItem(
                        id: msgId,
                        threadId: threadId,
                        mine: child.hasClass("pm-message-self"),
                        bodyHTML: bodyHTML,
                        sentAt: sentAt
                    )
                )
            }
        }

        let replyThreadId: Int? = if replyReceiver != nil {
            form?
                .firstElement(where: { $0.tagName == "input" && $0.attribute("name") == "related" })?
                .attribute("value")
                .flatMap(Int.init)
        } else {
            nil
        }

        return PmConversationPage(
            peerId: peerId,
            peerKey: peerKey,
            peerName: peerName,
            peerAvatar: peerAvatar,
            threads: threads,
            messages: messages,
            replyReceiver: replyReceiver,
            replyThreadId: replyThreadId
        )
    }

    /// 发信未跳转时，从页面 `span.alarm` 中识别拒绝原因。
    public static func pmRejection(in html: String) -> RejectReason {
        let root = parseHTMLFragment(html)
        let alarms = root
            .allElements(where: { $0.tagName == "span" && $0.hasClass("alarm") })
            .map { $0.normalizedText() }
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return alarms.contains(where: { $0.contains("收件人不存在") }) ? .pmReceiverNotFound : .pmNotSent
    }

    /// 从发信成功 3xx `Location` 头中提取会话 ID。
    public static func conversationId(fromLocation location: String) -> Int? {
        let regex = #//pm/conversation/(\d+)\.chii/#
        guard let match = location.firstMatch(of: regex) else { return nil }
        return Int(match.output.1)
    }

    /// 解析 `/json/notify` 的未读短信条数与「全部已读」链接。
    public static func unreadMessages(fromJSON data: Data) throws -> WebUnreadMessages {
        do {
            let payload = try JSONDecoder().decode(WebNotifyPayload.self, from: data)
            return WebUnreadMessages(count: payload.pmCount, markAllReadLink: payload.pmIgnoreURL)
        } catch {
            throw Failure.badResponse
        }
    }

    private struct WebNotifyPayload: Decodable {
        let pmCount: Int
        let pmIgnoreURL: String

        private enum CodingKeys: String, CodingKey {
            case pmCount = "pm_count"
            case pmIgnoreURL = "pm_ignore_url"
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            if let integer = try? container.decode(Int.self, forKey: .pmCount) {
                pmCount = integer
            } else if let text = try? container.decode(String.self, forKey: .pmCount),
                      let parsed = Int(text) {
                pmCount = parsed
            } else {
                throw Failure.badResponse
            }
            pmIgnoreURL = try container.decode(String.self, forKey: .pmIgnoreURL)
        }
    }

    // MARK: - 旧站渲染 HTML → BBCode

    /// 将旧站渲染好的正文 HTML（如 `.pm-message-body`）还原为 BBCode，保留原始格式与字面方括号。
    public static func bbcodeOfHtml(_ html: String) -> String {
        let root = parseHTMLFragment(html)
        let converter = HTMLToBBCodeConverter()
        converter.visitChildren(of: root)
        return converter.finish()
    }

    /// 对字面文本中可能被 BBCode 渲染器误识别为标签/表情/引用的起点插入不可见 `U+2060 WORD JOINER`。
    public static func escapeBBCodeLiteral(_ text: String) -> String {
        BBCodeParser.literal(text)
    }

    /// `escapeBBCodeLiteral` 的逆操作：剥离 `[` / `(` / `&` 后紧跟的 `U+2060`。
    public static func unescapeBBCodeLiteral(_ text: String) -> String {
        BBCodeParser.literalText(text)
    }

    // MARK: - Private Helpers

    private static func resolveThreadId(
        firstMessageId: Int,
        title: String?,
        threads: [PmThreadRef],
        claimed: Set<Int>
    ) -> Int {
        if threads.contains(where: { $0.id == firstMessageId }) {
            return firstMessageId
        }
        let candidate = threads
            .filter { $0.title == title && !claimed.contains($0.id) && $0.id < firstMessageId }
            .max(by: { $0.id < $1.id })
        return candidate?.id ?? firstMessageId
    }

    private static func extractAvatarURL(from element: DOMElement?) -> String {
        guard let style = element?.attribute("style") else { return "" }
        let regex = #/url\(\s*['"]?([^'")]+)/#
        guard let match = style.firstMatch(of: regex) else { return "" }
        let raw = String(match.output.1).trimmingCharacters(in: .whitespacesAndNewlines)
        return raw.hasPrefix("//") ? "https:\(raw)" : raw
    }

    private static func positiveInt(_ raw: String?) -> Int? {
        guard let raw, let parsed = Int(raw), parsed > 0 else { return nil }
        return parsed
    }

    private static func avatarUserId(from avatar: String) -> Int? {
        let regex = #//pic/user/[a-z]/(?:\d+/)*(\d+)(?:_[^/.]*)?\.\w+(?:\?.*)?$/#
        guard let match = avatar.firstMatch(of: regex),
              let id = Int(match.output.1),
              id > 0 else { return nil }
        return id
    }

    // MARK: - 轻量 HTML 片段 DOM 树

    private enum DOMNode {
        case text(String)
        case element(DOMElement)
    }

    private final class DOMElement {
        let tagName: String
        let attributes: [String: String]
        let classes: Set<String>
        var children: [DOMNode] = []
        var innerRawHTML: String = ""

        var id: String? { attributes["id"] }

        init(tagName: String, attributes: [String: String]) {
            self.tagName = tagName
            self.attributes = attributes
            if let cls = attributes["class"] {
                self.classes = Set(cls.split(whereSeparator: \.isWhitespace).map(String.init))
            } else {
                self.classes = []
            }
        }

        func attribute(_ name: String) -> String? {
            attributes[name.lowercased()]
        }

        func hasClass(_ name: String) -> Bool {
            classes.contains(name)
        }

        var elementChildren: [DOMElement] {
            children.compactMap { node in
                if case .element(let el) = node { return el }
                return nil
            }
        }

        func firstElement(where predicate: (DOMElement) -> Bool) -> DOMElement? {
            for node in children {
                guard case .element(let el) = node else { continue }
                if predicate(el) { return el }
                if let nested = el.firstElement(where: predicate) { return nested }
            }
            return nil
        }

        func allElements(where predicate: (DOMElement) -> Bool) -> [DOMElement] {
            var results: [DOMElement] = []
            collectElements(where: predicate, into: &results)
            return results
        }

        private func collectElements(where predicate: (DOMElement) -> Bool, into results: inout [DOMElement]) {
            for node in children {
                guard case .element(let el) = node else { continue }
                if predicate(el) { results.append(el) }
                el.collectElements(where: predicate, into: &results)
            }
        }

        func wholeText() -> String {
            var out = ""
            appendWholeText(into: &out)
            return out
        }

        private func appendWholeText(into out: inout String) {
            for node in children {
                switch node {
                case .text(let t):
                    out.append(t)
                case .element(let el):
                    el.appendWholeText(into: &out)
                }
            }
        }

        func normalizedText() -> String {
            wholeText()
                .replacing(/\s+/, with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    private struct OpenFrame {
        let element: DOMElement
        let contentStart: String.Index
    }

    private static func parseHTMLFragment(_ html: String) -> DOMElement {
        let root = DOMElement(tagName: "#root", attributes: [:])
        var stack: [OpenFrame] = [OpenFrame(element: root, contentStart: html.startIndex)]
        var cursor = html.startIndex

        while cursor < html.endIndex {
            guard let lt = html[cursor...].firstIndex(of: "<") else {
                appendText(String(html[cursor..<html.endIndex]), to: stack.last!.element)
                break
            }
            if lt > cursor {
                appendText(String(html[cursor..<lt]), to: stack.last!.element)
            }
            // HTML 注释 `<!-- ... -->`
            if html[lt...].hasPrefix("<!--") {
                if let endRange = html[lt...].range(of: "-->") {
                    cursor = endRange.upperBound
                    continue
                } else {
                    break
                }
            }
            // 结束标签 `</tag>`
            let afterLt = html.index(after: lt)
            if afterLt < html.endIndex, html[afterLt] == "/" {
                if let gt = html[afterLt...].firstIndex(of: ">") {
                    let closeName = html[html.index(after: afterLt)..<gt]
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                        .lowercased()
                    if let matchIndex = stack.lastIndex(where: { $0.element.tagName == closeName }), matchIndex > 0 {
                        while stack.count > matchIndex {
                            let popped = stack.removeLast()
                            popped.element.innerRawHTML = String(html[popped.contentStart..<lt])
                        }
                    }
                    cursor = html.index(after: gt)
                    continue
                }
            }
            // 开始标签 `<tag ...>`
            if let parsed = parseStartTag(in: html, from: lt) {
                let element = DOMElement(tagName: parsed.tagName, attributes: parsed.attributes)
                stack.last!.element.children.append(.element(element))
                if !parsed.selfClosing && !voidTags.contains(parsed.tagName) {
                    stack.append(OpenFrame(element: element, contentStart: parsed.endIndex))
                }
                cursor = parsed.endIndex
            } else {
                appendText("<", to: stack.last!.element)
                cursor = afterLt
            }
        }

        // 未闭合标签补全 innerRawHTML
        while stack.count > 1 {
            let popped = stack.removeLast()
            popped.element.innerRawHTML = String(html[popped.contentStart..<html.endIndex])
        }
        return root
    }

    private static func appendText(_ raw: String, to element: DOMElement) {
        guard !raw.isEmpty else { return }
        element.children.append(.text(WebHTMLParser.unescapeHTMLEntities(raw)))
    }

    private struct ParsedStartTag {
        let tagName: String
        let attributes: [String: String]
        let selfClosing: Bool
        let endIndex: String.Index
    }

    private static func parseStartTag(in html: String, from lt: String.Index) -> ParsedStartTag? {
        let nameStart = html.index(after: lt)
        guard nameStart < html.endIndex,
              html[nameStart].isASCII,
              html[nameStart].isLetter else {
            return nil
        }
        var nameEnd = nameStart
        while nameEnd < html.endIndex {
            let ch = html[nameEnd]
            if ch.isASCII && (ch.isLetter || ch.isNumber || ch == "-" || ch == "_" || ch == ":") {
                nameEnd = html.index(after: nameEnd)
            } else {
                break
            }
        }
        let tagName = html[nameStart..<nameEnd].lowercased()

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
        let rawAttrs = html[nameEnd..<gt]
        let trimmedEnd = rawAttrs.trimmingCharacters(in: .whitespacesAndNewlines)
        let selfClosing = trimmedEnd.hasSuffix("/")
        let attrs = parseRawAttributes(rawAttrs)
        return ParsedStartTag(
            tagName: tagName,
            attributes: attrs,
            selfClosing: selfClosing,
            endIndex: html.index(after: gt)
        )
    }

    private static func parseRawAttributes(_ raw: Substring) -> [String: String] {
        var values: [String: String] = [:]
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
            while idx < raw.endIndex, raw[idx].isWhitespace {
                idx = raw.index(after: idx)
            }
            guard idx < raw.endIndex, raw[idx] == "=" else {
                values[name] = ""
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
                values[name] = WebHTMLParser.unescapeHTMLEntities(String(raw[valStart..<valEnd]))
                idx = valEnd < raw.endIndex ? raw.index(after: valEnd) : valEnd
            } else {
                let valStart = idx
                while idx < raw.endIndex, !raw[idx].isWhitespace, raw[idx] != ">" {
                    idx = raw.index(after: idx)
                }
                values[name] = WebHTMLParser.unescapeHTMLEntities(String(raw[valStart..<idx]))
            }
        }
        return values
    }

    // MARK: - HTML → BBCode 转换状态机

    private final class HTMLToBBCodeConverter {
        private struct Wrapper {
            let tag: String
            let value: String?
        }

        private var output = ""
        private var pending = ""
        private var afterBreak = false

        func finish() -> String {
            flush()
            return output
        }

        func visitChildren(of element: DOMElement) {
            for child in element.children {
                visit(child)
            }
        }

        private func visit(_ node: DOMNode) {
            let dropNewline = afterBreak
            afterBreak = false
            switch node {
            case .text(let raw):
                pending.append(cleanText(raw, dropLeadingNewline: dropNewline))
            case .element(let el):
                visitElement(el)
            }
        }

        private func visitElement(_ element: DOMElement) {
            switch element.tagName {
            case "br":
                appendMarkup("\n")
                afterBreak = true
            case "img":
                if element.hasClass("smile"), let alt = element.attribute("alt") {
                    appendMarkup(alt)
                }
            case "a":
                visitLink(element)
            case "span":
                visitSpan(element)
            case "div":
                if element.hasClass("quote") {
                    wrap([Wrapper(tag: "quote", value: nil)], element: element)
                } else if element.hasClass("codeHighlight") {
                    appendMarkup("[code]\(extractCodeText(from: element))[/code]")
                } else {
                    visitChildren(of: element)
                }
            case "p":
                let style = parseStyle(element.attribute("style") ?? "")
                if let align = style["text-align"], alignValues.contains(align) {
                    wrap([Wrapper(tag: align, value: nil)], element: element)
                } else {
                    visitChildren(of: element)
                }
            default:
                visitChildren(of: element)
            }
        }

        private func visitSpan(_ element: DOMElement) {
            if element.hasClass("text_mask") {
                wrap([Wrapper(tag: "mask", value: nil)], element: element)
                return
            }
            let style = parseStyle(element.attribute("style") ?? "")
            let decorations = (style["text-decoration"] ?? "").split(whereSeparator: \.isWhitespace).map(String.init)
            var wrappers: [Wrapper] = []
            if style["font-weight"] == "bold" { wrappers.append(Wrapper(tag: "b", value: nil)) }
            if style["font-style"] == "italic" { wrappers.append(Wrapper(tag: "i", value: nil)) }
            if decorations.contains("underline") { wrappers.append(Wrapper(tag: "u", value: nil)) }
            if decorations.contains("line-through") { wrappers.append(Wrapper(tag: "s", value: nil)) }
            if let sizeStr = style["font-size"], sizeStr.hasSuffix("px"),
               let sizeInt = Int(sizeStr.dropLast(2)) {
                wrappers.append(Wrapper(tag: "size", value: String(sizeInt)))
            }
            if let color = style["color"], !color.isEmpty {
                wrappers.append(Wrapper(tag: "color", value: color))
            }
            wrap(wrappers, element: element)
        }

        private func visitLink(_ element: DOMElement) {
            guard let rawHref = element.attribute("href"),
                  !rawHref.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let resolved = URL(string: rawHref, relativeTo: BangumiSite.webBaseURL)?.absoluteURL.absoluteString else {
                visitChildren(of: element)
                return
            }
            let innerText = element.wholeText().replacing("\u{00A0}", with: " ")
            let param: String? = (innerText == resolved) ? nil : resolved
            wrap([Wrapper(tag: "url", value: param)], element: element)
        }

        private func wrap(_ wrappers: [Wrapper], element: DOMElement) {
            for wrapper in wrappers {
                if let value = wrapper.value {
                    appendMarkup("[\(wrapper.tag)=\(value)]")
                } else {
                    appendMarkup("[\(wrapper.tag)]")
                }
            }
            visitChildren(of: element)
            for wrapper in wrappers.reversed() {
                appendMarkup("[/\(wrapper.tag)]")
            }
        }

        private func appendMarkup(_ text: String) {
            flush()
            output.append(text)
        }

        private func flush() {
            guard !pending.isEmpty else { return }
            output.append(PmPageParsers.escapeBBCodeLiteral(pending))
            pending = ""
        }

        private func extractCodeText(from element: DOMElement) -> String {
            var text = ""
            var afterCodeBreak = false
            func collect(_ node: DOMNode) {
                let drop = afterCodeBreak
                afterCodeBreak = false
                switch node {
                case .text(let raw):
                    text.append(cleanText(raw, dropLeadingNewline: drop))
                case .element(let el) where el.tagName == "br":
                    text.append("\n")
                    afterCodeBreak = true
                case .element(let el):
                    for child in el.children {
                        collect(child)
                    }
                }
            }
            for child in element.children {
                collect(child)
            }
            return text
        }

        private func cleanText(_ raw: String, dropLeadingNewline: Bool) -> String {
            let spaces = raw.replacing("\u{00A0}", with: " ")
            if dropLeadingNewline,
               let first = spaces.first,
               first == "\r\n" || first == "\n" || first == "\r" {
                return String(spaces.dropFirst())
            }
            return spaces
        }

        private func parseStyle(_ raw: String) -> [String: String] {
            var map: [String: String] = [:]
            for decl in raw.split(separator: ";") {
                let parts = decl.split(separator: ":", maxSplits: 1)
                guard parts.count == 2 else { continue }
                let key = parts[0].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                let value = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
                if !key.isEmpty {
                    map[key] = value
                }
            }
            return map
        }
    }
}
