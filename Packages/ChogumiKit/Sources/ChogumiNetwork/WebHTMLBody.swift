import ChogumiModel
import Foundation

/// 旧站网页正文转换及片段解析。短信页面与公开发言共用，无会话或收件人依赖。
extension WebHTMLParser {
    private static let voidTags: Set<String> = [
        "area", "base", "br", "col", "embed", "hr", "img", "input",
        "link", "meta", "param", "source", "track", "wbr",
    ]
    private static let alignValues: Set<String> = ["left", "center", "right"]

    /// 将旧站渲染好的正文 HTML（如 `.pm-message-body`）还原为 BBCode，保留原始格式与字面方括号。
    public static func bbcodeOfHtml(_ html: String) -> String {
        let root = parseHTMLFragment(html)
        let converter = HTMLToBBCodeConverter()
        converter.visitChildren(of: root)
        return converter.finish()
    }

    // MARK: - 轻量 HTML 片段 DOM 树

    enum DOMNode {
        case text(String)
        case element(DOMElement)
    }

    final class DOMElement {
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

    static func parseHTMLFragment(_ html: String) -> DOMElement {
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
            output.append(BBCodeParser.literal(pending))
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
