import Foundation

/// BBCode 水平对齐方向。
public enum BBCodeAlign: String, Sendable, Equatable, Hashable {
    case start
    case center
    case end
}

/// `[left]` / `[center]` / `[right]` / `[align]` / `[indent]` / `[float]` 的块级排法。
public enum BBCodeSectionLayout: Sendable, Equatable, Hashable {
    case aligned(BBCodeAlign)
    case indent
    case floating(BBCodeAlign)
}

/// bgm.tv 旧站方言 BBCode 语法树节点。
public indirect enum BBCodeNode: Sendable, Equatable, Hashable {
    case text(String)
    case bold([BBCodeNode])
    case italic([BBCodeNode])
    case underline([BBCodeNode])
    case strike([BBCodeNode])
    case size(Double?, [BBCodeNode])
    case color(String?, [BBCodeNode])
    case mask([BBCodeNode])
    case quote([BBCodeNode])
    case url(String?, [BBCodeNode])
    /// `[subject=12]作品名[/subject]` 站内条目引用，保留语义 ID 而不硬编码网页路径。
    case subjectLink(Int, [BBCodeNode])
    case user(username: String, children: [BBCodeNode])
    /// `(bgm38)` 等表情节点，`code` 保留不含外层括号的原文。
    case smiley(String)
    /// `[img]` / `[photo]` 节点；`source` 为裁剪后的原始地址或相对存储键，由网络层归一为绝对 URL。
    case image(source: String?, width: Double?, height: Double?, link: String?)
    case section(BBCodeSectionLayout, [BBCodeNode])
    case codeBlock(String)
    case listBlock([[BBCodeNode]])
    case unknown(name: String, value: String?, children: [BBCodeNode], hasClosingTag: Bool)

    public var openingLiteral: String {
        guard case .unknown(let name, let value, _, _) = self else { return "" }
        if let value {
            return "[\(name)=\(value)]"
        }
        return "[\(name)]"
    }

    public var closingLiteral: String {
        guard case .unknown(let name, _, _, let hasClosingTag) = self, hasClosingTag else { return "" }
        return "[/\(name)]"
    }

    public func plainText() -> String {
        switch self {
        case .text(let value):
            value
        case .bold(let children),
             .italic(let children),
             .underline(let children),
             .strike(let children),
             .size(_, let children),
             .color(_, let children),
             .mask(let children),
             .quote(let children),
             .subjectLink(_, let children),
             .user(_, let children),
             .section(_, let children):
            children.map { $0.plainText() }.joined()
        case .url(let url, let children):
            {
                let text = children.map { $0.plainText() }.joined()
                return text.isEmpty ? (url ?? "") : text
            }()
        case .smiley(let code):
            "(\(code))"
        case .image(let source, _, _, _):
            source ?? "[img]"
        case .codeBlock(let text):
            text
        case .listBlock(let items):
            items.map { $0.map { $0.plainText() }.joined() }.joined(separator: "\n")
        case .unknown(_, _, let children, _):
            openingLiteral + children.map { $0.plainText() }.joined() + closingLiteral
        }
    }

    fileprivate func excerptText() -> String {
        switch self {
        case .mask:
            BBCodeConstants.spoilerPlaceholder
        case .image, .smiley:
            ""
        case .bold(let children),
             .italic(let children),
             .underline(let children),
             .strike(let children),
             .size(_, let children),
             .color(_, let children),
             .quote(let children),
             .subjectLink(_, let children),
             .user(_, let children):
            children.map { $0.excerptText() }.joined()
        case .url(let url, let children):
            {
                let text = children.map { $0.excerptText() }.joined()
                return text.isEmpty ? (url ?? "") : text
            }()
        case .section(_, let children):
            " " + children.map { $0.excerptText() }.joined() + " "
        case .listBlock(let items):
            " " + items.map { $0.map { $0.excerptText() }.joined() }.joined(separator: " ") + " "
        case .unknown(_, _, let children, let hasClosingTag):
            hasClosingTag ? children.map { $0.excerptText() }.joined() : plainText()
        case .text, .codeBlock:
            plainText()
        }
    }
}

public enum BBCodeConstants {
    /// 摘要中的剧透占位块，避免泄露原文。
    public static let spoilerPlaceholder = "██"
}

public struct BBCodeAst: Sendable, Equatable, Hashable {
    public let nodes: [BBCodeNode]

    public init(nodes: [BBCodeNode]) {
        self.nodes = nodes
    }

    public var plainText: String {
        nodes.map { $0.plainText() }.joined()
    }
}

/// BBCode 原文 → 复制用纯文本：保留换行、剧透原文、图片地址与表情代码。
public func copyTextOf(_ content: String) -> String {
    BBCodeParser.parse(content).plainText.trimmingCharacters(in: .whitespacesAndNewlines)
}

/// 单层楼正文 → 复制用纯文本：去除开头的回复引用块，其余同 `copyTextOf`。
public func floorCopyTextOf(_ content: String) -> String {
    copyTextOf(splitLeadingQuote(content).body)
}

/// 服务端截断的 BBCode 摘要 → 单行纯文本（剥离截断半标签、剧透替换为 `██`、图片与表情不出字、空白收拢）。
public func excerptOf(_ source: String) -> String {
    let whole: String
    if let open = source.lastIndex(of: "["),
       source[open...].firstIndex(of: "]") == nil,
       isTruncatedOpeningOrClosingTag(source[open...]) {
        whole = String(source[..<open])
    } else {
        whole = source
    }
    return excerptOf(BBCodeParser.parse(whole).nodes)
}

/// 已解析节点 → 单行纯文本摘要。
public func excerptOf(_ nodes: [BBCodeNode]) -> String {
    let raw = nodes.map { $0.excerptText() }.joined()
    return collapseWhitespace(raw)
}

private func isTruncatedOpeningOrClosingTag(_ suffix: Substring) -> Bool {
    guard suffix.first == "[" else { return false }
    var index = suffix.index(after: suffix.startIndex)
    if index < suffix.endIndex, suffix[index] == "/" {
        index = suffix.index(after: index)
    }
    while index < suffix.endIndex, suffix[index].isASCII && suffix[index].isLetter {
        index = suffix.index(after: index)
    }
    if index == suffix.endIndex {
        return true
    }
    return suffix[index] == "="
}

private func collapseWhitespace(_ text: String) -> String {
    var result = ""
    result.reserveCapacity(text.count)
    var inWhitespace = false
    for ch in text {
        if ch.isWhitespace {
            if !result.isEmpty && !inWhitespace {
                result.append(" ")
            }
            inWhitespace = true
        } else {
            result.append(ch)
            inWhitespace = false
        }
    }
    if result.last == " " {
        result.removeLast()
    }
    return result
}

// MARK: - 编辑器工具栏辅助

/// 编辑器工具栏包裹选中文字的 BBCode 标记（与网页回复框一致）。
public enum BBCodeTag: String, Sendable, Equatable, Hashable, CaseIterable {
    case bold
    case italic
    case underline
    case strike
    case sizeLarge
    case sizeMedium
    case sizeSmall
    case quote
    case mask
    case code

    public var open: String {
        switch self {
        case .bold: "[b]"
        case .italic: "[i]"
        case .underline: "[u]"
        case .strike: "[s]"
        case .sizeLarge: "[size=25]"
        case .sizeMedium: "[size=12]"
        case .sizeSmall: "[size=10]"
        case .quote: "[quote]"
        case .mask: "[mask]"
        case .code: "[code]"
        }
    }

    public var close: String {
        switch self {
        case .bold: "[/b]"
        case .italic: "[/i]"
        case .underline: "[/u]"
        case .strike: "[/s]"
        case .sizeLarge, .sizeMedium, .sizeSmall: "[/size]"
        case .quote: "[/quote]"
        case .mask: "[/mask]"
        case .code: "[/code]"
        }
    }
}

/// 编辑器正文与选区（按字符偏移计数，支持反向选区）。
public struct BBCodeTextEdit: Sendable, Equatable, Hashable {
    public let text: String
    public let selectionStart: Int
    public let selectionEnd: Int

    public init(text: String, selectionStart: Int, selectionEnd: Int) {
        let count = text.count
        self.text = text
        self.selectionStart = min(max(selectionStart, 0), count)
        self.selectionEnd = min(max(selectionEnd, 0), count)
    }

    private var from: Int { min(selectionStart, selectionEnd) }
    private var to: Int { max(selectionStart, selectionEnd) }

    public var selected: String {
        let start = text.index(text.startIndex, offsetBy: from)
        let end = text.index(text.startIndex, offsetBy: to)
        return String(text[start..<end])
    }

    public func wrap(with tag: BBCodeTag) -> BBCodeTextEdit {
        let chosen = selected
        let wrapped = tag.open + chosen + tag.close
        let caret = chosen.isEmpty ? from + tag.open.count : from + wrapped.count
        let startIdx = text.index(text.startIndex, offsetBy: from)
        let endIdx = text.index(text.startIndex, offsetBy: to)
        let next = String(text[..<startIdx]) + wrapped + String(text[endIdx...])
        return BBCodeTextEdit(text: next, selectionStart: caret, selectionEnd: caret)
    }

    public func insert(_ snippet: String) -> BBCodeTextEdit {
        let caret = from + snippet.count
        let startIdx = text.index(text.startIndex, offsetBy: from)
        let endIdx = text.index(text.startIndex, offsetBy: to)
        let next = String(text[..<startIdx]) + snippet + String(text[endIdx...])
        return BBCodeTextEdit(text: next, selectionStart: caret, selectionEnd: caret)
    }

    public func link(url: String, label: String) -> BBCodeTextEdit {
        let trimmedURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
        if label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return insert("[url]\(trimmedURL)[/url]")
        }
        return insert("[url=\(trimmedURL)]\(label)[/url]")
    }

    public func image(url: String) -> BBCodeTextEdit {
        insert("[img]\(url.trimmingCharacters(in: .whitespacesAndNewlines))[/img]")
    }
}

/// 表情在正文中的写法：`(bgm38)`。
public func smileyTextOf(_ code: String) -> String {
    "(\(code))"
}

// MARK: - 楼层引用拆分与反查

public struct QuotablePost: Sendable, Equatable, Hashable {
    public let id: Int
    public let threadId: Int
    public let author: String
    public let content: String

    public init(id: Int, threadId: Int, author: String, content: String) {
        self.id = id
        self.threadId = threadId
        self.author = author
        self.content = content
    }
}

public struct QuoteHeader: Sendable, Equatable, Hashable {
    public let author: String
    public let excerpt: String

    public init(author: String, excerpt: String) {
        self.author = author
        self.excerpt = excerpt
    }
}

public struct QuotedContent: Sendable, Equatable, Hashable {
    public let quote: QuoteHeader?
    public let body: String

    public init(quote: QuoteHeader?, body: String) {
        self.quote = quote
        self.body = body
    }
}

private let leadingQuoteRegex: NSRegularExpression = try! NSRegularExpression(
    pattern: #"^\s*\[quote\]\s*\[b\](.*?)\[/b\]\s*说:\s*(.*?)\[/quote\]"#,
    options: [.dotMatchesLineSeparators]
)
private let quoteBlockRegex: NSRegularExpression = try! NSRegularExpression(
    pattern: #"\[quote\].*?\[/quote\]"#,
    options: [.dotMatchesLineSeparators]
)
private let bbcodeMarkupRegex: NSRegularExpression = try! NSRegularExpression(
    pattern: #"\[/?[a-zA-Z]+(?:=[^\]]*)?\]"#
)
private let unclosedMaskTailRegex: NSRegularExpression = try! NSRegularExpression(
    pattern: #"\[mask\](?:(?!\[/mask\]).)*$"#,
    options: [.caseInsensitive, .dotMatchesLineSeparators]
)
private let quoteExcerptLength = 80
private let quoteEllipsis = "..."

/// 拆分楼层开头的回复引用（`[quote][b]昵称[/b] 说: 摘要[/quote]`）。
public func splitLeadingQuote(_ content: String) -> QuotedContent {
    let ns = content as NSString
    let fullRange = NSRange(location: 0, length: ns.length)
    guard let match = leadingQuoteRegex.firstMatch(in: content, range: fullRange) else {
        return QuotedContent(quote: nil, body: content)
    }
    let author = ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
    var excerpt = ns.substring(with: match.range(at: 2)).trimmingCharacters(in: .whitespacesAndNewlines)
    if excerpt.hasSuffix(quoteEllipsis) {
        excerpt = String(excerpt.dropLast(quoteEllipsis.count))
    }
    let restStart = match.range.location + match.range.length
    let rest = ns.substring(from: restStart)
    let trimmedBody = String(rest.drop(while: \.isWhitespace))
    return QuotedContent(quote: QuoteHeader(author: author, excerpt: excerpt), body: trimmedBody)
}

/// 生成回复引用头。
public func quoteOf(author: String, content: String) -> String {
    "[quote][b]\(author)[/b] 说: \(quoteExcerptOf(content))[/quote]\n"
}

/// 生成平铺评论区的 `@` 提及标记。
public func mentionOf(userKey: String, name: String) -> String {
    "[user=\(userKey)]\(name)[/user] "
}

/// 被引楼摘要：去引用块、去非剧透标签并保留平衡闭合的 `[mask]...[/mask]` 剧透保护、收拢空白，超过 80 可见字符截断并接 `...`。
public func quoteExcerptOf(_ content: String) -> String {
    let ns = content as NSString
    let withoutQuotes = quoteBlockRegex.stringByReplacingMatches(
        in: content,
        range: NSRange(location: 0, length: ns.length),
        withTemplate: ""
    )
    let trimmed = withoutQuotes.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return "" }

    let trimmedNS = trimmed as NSString
    let closedSource: String
    if unclosedMaskTailRegex.firstMatch(
        in: trimmed,
        range: NSRange(location: 0, length: trimmedNS.length)
    ) != nil {
        closedSource = trimmed + "[/mask]"
    } else {
        closedSource = trimmed
    }

    var rawSegments: [(text: String, isMasked: Bool)] = []
    appendQuoteExcerptSegments(
        nodes: BBCodeParser.parse(closedSource).nodes,
        isMasked: false,
        into: &rawSegments
    )

    var collapsed: [(ch: Character, isMasked: Bool)] = []
    var hasEmittedChar = false
    var pendingSpace = false
    var prevNonSpaceMasked = false

    for segment in rawSegments {
        for ch in segment.text {
            if ch.isWhitespace {
                if hasEmittedChar {
                    pendingSpace = true
                }
            } else {
                if pendingSpace {
                    collapsed.append((" ", prevNonSpaceMasked && segment.isMasked))
                    pendingSpace = false
                }
                collapsed.append((ch, segment.isMasked))
                hasEmittedChar = true
                prevNonSpaceMasked = segment.isMasked
            }
        }
    }

    guard !collapsed.isEmpty else { return "" }
    let didTruncate = collapsed.count > quoteExcerptLength
    let slice = collapsed.prefix(quoteExcerptLength)

    var output = ""
    var currentRun = ""
    var currentMasked: Bool?

    func flushRun() {
        guard let isMasked = currentMasked, !currentRun.isEmpty else { return }
        if isMasked {
            output += "[mask]\(currentRun)[/mask]"
        } else {
            output += currentRun
        }
        currentRun.removeAll(keepingCapacity: true)
    }

    for entry in slice {
        if currentMasked != entry.isMasked {
            flushRun()
            currentMasked = entry.isMasked
        }
        currentRun.append(entry.ch)
    }
    flushRun()

    if didTruncate {
        output += quoteEllipsis
    }
    return output
}

private func appendQuoteExcerptSegments(
    nodes: [BBCodeNode],
    isMasked: Bool,
    into segments: inout [(text: String, isMasked: Bool)]
) {
    for node in nodes {
        switch node {
        case .text(let value), .codeBlock(let value):
            segments.append((value, isMasked))
        case .mask(let children):
            appendQuoteExcerptSegments(nodes: children, isMasked: true, into: &segments)
        case .quote:
            break
        case .bold(let children),
             .italic(let children),
             .underline(let children),
             .strike(let children),
             .size(_, let children),
             .color(_, let children),
             .subjectLink(_, let children),
             .user(_, let children):
            appendQuoteExcerptSegments(nodes: children, isMasked: isMasked, into: &segments)
        case .section(_, let children):
            segments.append((" ", isMasked))
            appendQuoteExcerptSegments(nodes: children, isMasked: isMasked, into: &segments)
            segments.append((" ", isMasked))
        case .url(let url, let children):
            if children.isEmpty {
                segments.append((url ?? "", isMasked))
            } else {
                appendQuoteExcerptSegments(nodes: children, isMasked: isMasked, into: &segments)
            }
        case .smiley(let code):
            segments.append(("(\(code))", isMasked))
        case .image(let source, _, _, _):
            segments.append((source ?? "", isMasked))
        case .listBlock(let items):
            for item in items {
                segments.append((" ", isMasked))
                appendQuoteExcerptSegments(nodes: item, isMasked: isMasked, into: &segments)
            }
        case .unknown(let name, _, let children, let hasClosingTag):
            if name.lowercased() == "mask" {
                appendQuoteExcerptSegments(nodes: children, isMasked: true, into: &segments)
            } else if hasClosingTag {
                appendQuoteExcerptSegments(nodes: children, isMasked: isMasked, into: &segments)
            } else {
                segments.append((node.plainText(), isMasked))
            }
        }
    }
}

/// 引用反查（全仓唯一真源）：每条带引用的楼层 ID → 被引楼层 ID。
/// 按三级回退：1) 同串内同作者且正文以摘要开头（最近优先）；2) 同串内正文以摘要开头；3) 全帖更早楼层正文以摘要开头。
public func resolveQuoteTargets(_ posts: [QuotablePost]) -> [Int: Int] {
    var headers: [(header: QuoteHeader, comparableExcerpt: String)?] = []
    headers.reserveCapacity(posts.count)
    var nonEmptyExcerpts: [String] = []
    for post in posts {
        if let quote = splitLeadingQuote(post.content).quote {
            let comparable = removeWhitespace(stripMarkupOnly(quote.excerpt))
            headers.append((quote, comparable))
            if !comparable.isEmpty {
                nonEmptyExcerpts.append(comparable)
            }
        } else {
            headers.append(nil)
        }
    }

    let trie = QuoteTargetTrie(excerpts: nonEmptyExcerpts)
    var result: [Int: Int] = [:]
    for (postIndex, post) in posts.enumerated() {
        if let entry = headers[postIndex], !entry.comparableExcerpt.isEmpty {
            if let targetIndex = trie.target(
                for: entry.comparableExcerpt,
                threadId: post.threadId,
                author: entry.header.author
            ) {
                result[post.id] = posts[targetIndex].id
            }
        }
        let comparableBody = removeWhitespace(stripQuoteAndMarkup(post.content))
        trie.add(index: postIndex, threadId: post.threadId, author: post.author, content: comparableBody)
    }
    return result
}

private func stripQuoteAndMarkup(_ text: String) -> String {
    let ns = text as NSString
    let withoutQuotes = quoteBlockRegex.stringByReplacingMatches(
        in: text,
        range: NSRange(location: 0, length: ns.length),
        withTemplate: ""
    )
    return stripMarkupOnly(withoutQuotes)
}

private func stripMarkupOnly(_ text: String) -> String {
    let ns = text as NSString
    return bbcodeMarkupRegex.stringByReplacingMatches(
        in: text,
        range: NSRange(location: 0, length: ns.length),
        withTemplate: ""
    )
}

private func removeWhitespace(_ text: String) -> String {
    String(text.filter { !$0.isWhitespace })
}

private final class QuoteTargetTrie {
    private struct ThreadAuthor: Hashable {
        let threadId: Int
        let author: String
    }

    private final class Match {
        var latest: Int?
        var byThread: [Int: Int] = [:]
        var byThreadAuthor: [ThreadAuthor: Int] = [:]
    }

    private final class Node {
        var children: [Character: Node] = [:]
        var terminal: Match?
    }

    private let root = Node()

    init(excerpts: [String]) {
        for excerpt in excerpts {
            var node = root
            for ch in excerpt {
                if let existing = node.children[ch] {
                    node = existing
                } else {
                    let created = Node()
                    node.children[ch] = created
                    node = created
                }
            }
            if node.terminal == nil {
                node.terminal = Match()
            }
        }
    }

    func target(for excerpt: String, threadId: Int, author: String) -> Int? {
        var node = root
        for ch in excerpt {
            guard let next = node.children[ch] else { return nil }
            node = next
        }
        guard let match = node.terminal else { return nil }
        return match.byThreadAuthor[ThreadAuthor(threadId: threadId, author: author)]
            ?? match.byThread[threadId]
            ?? match.latest
    }

    func add(index: Int, threadId: Int, author: String, content: String) {
        var node = root
        let key = ThreadAuthor(threadId: threadId, author: author)
        for ch in content {
            guard let next = node.children[ch] else { return }
            node = next
            if let match = node.terminal {
                match.latest = index
                match.byThread[threadId] = index
                match.byThreadAuthor[key] = index
            }
        }
    }
}
