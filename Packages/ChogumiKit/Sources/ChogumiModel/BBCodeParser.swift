import Foundation

/// bgm.tv 旧站方言 BBCode 解析器（治愈式嵌套语义）。
///
/// 关键约束：
/// - 换行在解析期统一归一为 `\n`，`&nbsp;` 转为不换行空格 `U+00A0`；
/// - `[code]` 逐字捕获至对应 `[/code]`，内部方括号绝不按 BBCode 解析；
/// - 未知标签先对预索引的闭合标签表二分查找：后方无闭合标签时直接按字面文本处理，避免指数级回溯；
/// - 畸形或交叠闭合标签按旧站策略治愈（匹配祖先时隐式关闭内层、孤立已知闭合标签关闭最内层或顶层静默丢弃）；
/// - 嵌套深度上限 64，防止极端输入爆栈。
public enum BBCodeParser {
    /// 一个顶层闭合 `[list]` 在原文中的范围与解析结果（用于投票等块级插件）。
    public struct ListSource: Sendable, Equatable {
        public let range: Range<String.Index>
        public let items: [[BBCodeNode]]

        public init(range: Range<String.Index>, items: [[BBCodeNode]]) {
            self.range = range
            self.items = items
        }
    }

    private static let wordJoiner: UnicodeScalar = "\u{2060}"
    private static let nbsp = "&nbsp;"
    private static let listItemMarker = "[*]"
    private static let maxNesting = 64

    private static let knownTags: Set<String> = [
        "b", "i", "u", "s", "size", "color", "mask", "quote",
        "url", "user", "img", "photo", "code",
        "left", "center", "right", "align", "indent", "float", "subject", "list",
    ]

    /// 必须成对闭合才成立的容器标签：后方剩余闭合标签不足以闭合当前层级时退回字面文本，不吞掉后续正文。
    /// `[code]`、`[img]`、`[photo]` 作为叶子标签单独解析，同样要求闭合。
    private static let pairedTags: Set<String> = [
        "mask", "url", "user", "subject",
    ]

    private static let aligns: [String: BBCodeAlign] = [
        "left": .start,
        "center": .center,
        "right": .end,
    ]

    public static func parse(_ source: String) -> BBCodeAst {
        let normalized = normalizeLineEndings(source)
        let parser = Parser(source: normalized)
        return BBCodeAst(nodes: parser.parseSequence(stopTag: nil).nodes)
    }

    /// 提取原文中可交互的纯顶层闭合 `[list]` 块（不在 `[quote]`、`[mask]`、其他 `[list]` 或任何容器标签内，保留原文索引）。
    public static func interactiveLists(_ source: String) -> [ListSource] {
        let parser = Parser(source: source)
        _ = parser.parseSequence(stopTag: nil)
        return parser.lists
    }

    /// 将字面文本转义为经本解析器解析后仍还原原文的写法：在会被识别为标记起点的字符后插入 `U+2060 WORD JOINER`。
    public static func literal(_ text: String) -> String {
        guard text.contains(where: { $0 == "[" || $0 == "(" || $0 == "&" }) else {
            return text
        }
        let probe = Parser(source: text)
        var out = ""
        out.reserveCapacity(text.count)
        for index in probe.characters.indices {
            let ch = probe.characters[index]
            out.append(ch)
            if probe.startsMarkup(at: index) {
                out.unicodeScalars.append(wordJoiner)
            }
        }
        return out
    }

    /// `literal` 的逆操作：移除紧跟在 `[` / `(` / `&` 后的 `U+2060 WORD JOINER`。
    public static func literalText(_ text: String) -> String {
        guard text.unicodeScalars.contains(wordJoiner) else { return text }
        var out = ""
        out.reserveCapacity(text.count)
        let scalars = Array(text.unicodeScalars)
        var i = 0
        while i < scalars.count {
            let scalar = scalars[i]
            out.unicodeScalars.append(scalar)
            i += 1
            if (scalar == "[" || scalar == "(" || scalar == "&"),
               i < scalars.count,
               scalars[i] == wordJoiner {
                i += 1
            }
        }
        return out
    }

    private static func normalizeLineEndings(_ source: String) -> String {
        var normalized = source
        if normalized.contains("\r") {
            normalized = normalized
                .replacingOccurrences(of: "\r\n", with: "\n")
                .replacingOccurrences(of: "\r", with: "\n")
        }
        if normalized.contains(nbsp) {
            normalized = normalized.replacingOccurrences(of: nbsp, with: "\u{00A0}")
        }
        return normalized
    }

    private struct Tag {
        let name: String
        let value: String?
        let raw: String
    }

    private struct SequenceResult {
        let nodes: [BBCodeNode]
        let closed: Bool
        let itemStarts: [Int]
    }

    private final class Parser {
        let source: String
        let characters: [Character]
        let indices: [String.Index]
        private var cursor = 0
        private var open: [String] = []
        var lists: [ListSource] = []

        private struct OpeningHeader {
            let name: String
            let equalsIndex: Int?
            let end: Int
        }

        /// 图片叶子标签校验边界索引：仅在遇到带闭合标签的 `[img]` / `[photo]` 时单趟线性建表，
        /// 随后每次检查区间内是否存在 `[/` 或同类开标签均为 O(log N) 二分且零后缀子串拷贝。
        private struct ImageBoundaries {
            let closingMarkers: [Int]
            let imgOpenStarts: [Int]
            let imgOpenDelims: [Int]
            let photoOpenStarts: [Int]
            let photoOpenDelims: [Int]
        }

        private lazy var closingTags: [String: [Range<Int>]] = buildClosingTagIndex()
        private lazy var imageBoundaries: ImageBoundaries = buildImageBoundaries()

        /// `nextCloseBracket[i]` 为位置 `i` 及之后首个 `]` 的下标，无则为 `-1`（单次线性逆扫）。
        private lazy var nextCloseBracket: [Int] = {
            var table = Array(repeating: -1, count: characters.count + 1)
            var next = -1
            for i in stride(from: characters.count - 1, through: 0, by: -1) {
                if characters[i] == "]" {
                    next = i
                }
                table[i] = next
            }
            return table
        }()

        /// `matchingCloseParen[i]`（当 `characters[i] == "("`）为右侧首个 `)` 且中间不含 `(` 的下标，无则为 `-1`。
        private lazy var matchingCloseParen: [Int] = {
            var table = Array(repeating: -1, count: characters.count)
            var nextClose = -1
            for i in stride(from: characters.count - 1, through: 0, by: -1) {
                let ch = characters[i]
                if ch == ")" {
                    nextClose = i
                } else if ch == "(" {
                    table[i] = nextClose
                    nextClose = -1
                }
            }
            return table
        }()

        init(source: String) {
            self.source = source
            var chars: [Character] = []
            var idx: [String.Index] = []
            chars.reserveCapacity(source.count)
            idx.reserveCapacity(source.count + 1)
            var current = source.startIndex
            while current < source.endIndex {
                idx.append(current)
                chars.append(source[current])
                current = source.index(after: current)
            }
            idx.append(source.endIndex)
            self.characters = chars
            self.indices = idx
        }

        func parseSequence(stopTag: String?) -> SequenceResult {
            var nodes: [BBCodeNode] = []
            var text = ""
            var itemStarts: [Int] = []

            func flush() {
                guard !text.isEmpty else { return }
                if case .text(let previous) = nodes.last, itemStarts.last != nodes.count {
                    nodes[nodes.count - 1] = .text(previous + text)
                } else {
                    nodes.append(.text(text))
                }
                text.removeAll(keepingCapacity: true)
            }

            while cursor < characters.count {
                if stopTag == "list", matchesLiteral(listItemMarker, at: cursor) {
                    flush()
                    itemStarts.append(nodes.count)
                    cursor += 3
                    continue
                }

                if characters[cursor] == "[" {
                    let tagStart = cursor
                    if let closing = parseClosingTag() {
                        if closing.name == stopTag {
                            flush()
                            return SequenceResult(nodes: nodes, closed: true, itemStarts: itemStarts)
                        }
                        if open.contains(closing.name) {
                            cursor = tagStart
                            flush()
                            return SequenceResult(nodes: nodes, closed: false, itemStarts: itemStarts)
                        }
                        if knownTags.contains(closing.name) {
                            if stopTag == nil {
                                continue
                            }
                            flush()
                            return SequenceResult(nodes: nodes, closed: false, itemStarts: itemStarts)
                        }
                        text.append(closing.raw)
                        continue
                    }

                    if let opening = parseOpeningTag() {
                        if opening.name == "code" {
                            let afterOpening = cursor
                            if let close = findClosingTag(name: "code") {
                                flush()
                                nodes.append(.codeBlock(substring(from: cursor, to: close.lowerBound)))
                                cursor = close.upperBound
                                continue
                            }
                            cursor = afterOpening
                            text.append(opening.raw)
                            continue
                        }

                        if opening.name == "img" || opening.name == "photo" {
                            let afterOpening = cursor
                            if let close = findClosingTag(name: opening.name),
                               let body = directImageBody(start: cursor, end: close.lowerBound, tagName: opening.name) {
                                flush()
                                cursor = close.upperBound
                                nodes.append(makeImageNode(opening: opening, trimmedBody: body))
                                continue
                            }
                            cursor = afterOpening
                            text.append(opening.raw)
                            continue
                        }

                        if pairedTags.contains(opening.name) {
                            let openSameCount = open.reduce(0) { $0 + ($1 == opening.name ? 1 : 0) }
                            if closingTagsRemaining(name: opening.name) < openSameCount + 1 {
                                text.append(opening.raw)
                                continue
                            }
                        }

                        if !knownTags.contains(opening.name), findClosingTag(name: opening.name) == nil {
                            text.append(opening.raw)
                            continue
                        }

                        if open.count >= maxNesting {
                            text.append(opening.raw)
                            continue
                        }

                        open.append(opening.name)
                        let childResult = parseSequence(stopTag: opening.name)
                        open.removeLast()
                        flush()
                        let node: BBCodeNode
                        if opening.name == "list" {
                            let items = listItems(children: childResult.nodes, itemStarts: childResult.itemStarts)
                            node = .listBlock(items)
                            if childResult.closed, open.isEmpty {
                                lists.append(
                                    ListSource(
                                        range: indices[tagStart]..<indices[cursor],
                                        items: items
                                    )
                                )
                            }
                        } else {
                            node = makeNode(opening: opening, children: childResult.nodes, hasClosingTag: childResult.closed)
                        }
                        nodes.append(node)
                        continue
                    }
                }

                if characters[cursor] == "(" {
                    if let smiley = parseSmiley() {
                        flush()
                        nodes.append(.smiley(smiley))
                        continue
                    }
                }

                text.append(characters[cursor])
                cursor += 1
            }

            flush()
            return SequenceResult(nodes: nodes, closed: false, itemStarts: itemStarts)
        }

        func startsMarkup(at index: Int) -> Bool {
            switch characters[index] {
            case "[":
                if let closing = scanClosingTag(at: index) {
                    return knownTags.contains(closing.name)
                }
                if let opening = scanOpeningTag(at: index) {
                    if knownTags.contains(opening.name) {
                        return true
                    }
                    return findClosingTag(name: opening.name, from: opening.end + 1) != nil
                }
                return matchesLiteral(listItemMarker, at: index)
            case "(":
                cursor = index
                return parseSmiley() != nil
            case "&":
                return matchesLiteral(nbsp, at: index)
            default:
                return false
            }
        }

        private func scanOpeningTag(at start: Int) -> OpeningHeader? {
            guard start + 1 < characters.count, characters[start] == "[" else { return nil }
            let firstEnd = nextCloseBracket[start + 1]
            guard firstEnd >= 0 else { return nil }
            if start + 1 < firstEnd, characters[start + 1] == "/" {
                return nil
            }

            var i = start + 1
            while i < firstEnd, characters[i].isWhitespace {
                i += 1
            }
            let nameStart = i
            while i < firstEnd, isASCIILetter(characters[i]) {
                i += 1
            }
            let nameEnd = i
            guard nameEnd > nameStart else { return nil }

            while i < firstEnd, characters[i].isWhitespace {
                i += 1
            }

            let equalsIndex: Int?
            if i == firstEnd {
                equalsIndex = nil
            } else if characters[i] == "=" {
                equalsIndex = i
            } else {
                return nil
            }

            let name = substring(from: nameStart, to: nameEnd).lowercased()
            var end = firstEnd
            if let eq = equalsIndex,
               nameStart == start + 1,
               eq == nameEnd,
               name == "url",
               firstEnd + 1 < characters.count,
               characters[firstEnd + 1] == "]" {
                end = firstEnd + 1
            }
            return OpeningHeader(name: name, equalsIndex: equalsIndex, end: end)
        }

        private func parseOpeningTag() -> Tag? {
            let start = cursor
            guard let header = scanOpeningTag(at: start) else { return nil }
            let raw = substring(from: start, to: header.end + 1)
            let value = header.equalsIndex.map { substring(from: $0 + 1, to: header.end) }
            cursor = header.end + 1
            return Tag(name: header.name, value: value, raw: raw)
        }

        private func scanClosingTag(at start: Int) -> (name: String, end: Int)? {
            guard start + 2 < characters.count,
                  characters[start] == "[",
                  characters[start + 1] == "/" else {
                return nil
            }
            let end = nextCloseBracket[start + 2]
            guard end > start + 2 else { return nil }
            var i = start + 2
            while i < end {
                guard isASCIILetter(characters[i]) else { return nil }
                i += 1
            }
            let name = substring(from: start + 2, to: end).lowercased()
            return (name, end)
        }

        private func parseClosingTag() -> Tag? {
            let start = cursor
            guard let closing = scanClosingTag(at: start) else { return nil }
            let raw = substring(from: start, to: closing.end + 1)
            cursor = closing.end + 1
            return Tag(name: closing.name, value: nil, raw: raw)
        }

        private func parseSmiley() -> String? {
            guard cursor < characters.count, characters[cursor] == "(" else { return nil }
            let end = matchingCloseParen[cursor]
            guard end > cursor + 1 else { return nil }
            let code = substring(from: cursor + 1, to: end)
            guard SmileyCatalog.detectBare(code) != nil else { return nil }
            cursor = end + 1
            return code
        }

        private func buildClosingTagIndex() -> [String: [Range<Int>]] {
            var table: [String: [Range<Int>]] = [:]
            var i = 0
            while i + 2 < characters.count {
                if characters[i] == "[", characters[i + 1] == "/" {
                    var end = i + 2
                    while end < characters.count, isASCIILetter(characters[end]) {
                        end += 1
                    }
                    if end > i + 2, end < characters.count, characters[end] == "]" {
                        let name = substring(from: i + 2, to: end).lowercased()
                        table[name, default: []].append(i..<(end + 1))
                    }
                }
                i += 1
            }
            return table
        }

        private func findClosingTag(name: String, from position: Int? = nil) -> Range<Int>? {
            let start = position ?? cursor
            guard let ranges = closingTags[name], !ranges.isEmpty else { return nil }
            var low = 0
            var high = ranges.count
            while low < high {
                let mid = (low + high) / 2
                if ranges[mid].lowerBound < start {
                    low = mid + 1
                } else {
                    high = mid
                }
            }
            return low < ranges.count ? ranges[low] : nil
        }

        private func closingTagsRemaining(name: String) -> Int {
            guard let ranges = closingTags[name], !ranges.isEmpty else { return 0 }
            var low = 0
            var high = ranges.count
            while low < high {
                let mid = (low + high) / 2
                if ranges[mid].lowerBound < cursor {
                    low = mid + 1
                } else {
                    high = mid
                }
            }
            return ranges.count - low
        }

        private func buildImageBoundaries() -> ImageBoundaries {
            var closeMarkers: [Int] = []
            var imgStarts: [Int] = []
            var imgDelims: [Int] = []
            var photoStarts: [Int] = []
            var photoDelims: [Int] = []
            let count = characters.count
            var i = 0
            while i < count {
                if characters[i] == "[" {
                    if i + 1 < count, characters[i + 1] == "/" {
                        closeMarkers.append(i)
                    } else {
                        var nameStart = i + 1
                        while nameStart < count, characters[nameStart].isWhitespace {
                            nameStart += 1
                        }
                        let matched: (name: String, length: Int)? = if matchesCaseInsensitiveASCII("img", at: nameStart) {
                            ("img", 3)
                        } else if matchesCaseInsensitiveASCII("photo", at: nameStart) {
                            ("photo", 5)
                        } else {
                            nil
                        }
                        if let matched {
                            var after = nameStart + matched.length
                            while after < count, characters[after].isWhitespace {
                                after += 1
                            }
                            if after < count, characters[after] == "]" || characters[after] == "=" {
                                if matched.name == "img" {
                                    imgStarts.append(i)
                                    imgDelims.append(after)
                                } else {
                                    photoStarts.append(i)
                                    photoDelims.append(after)
                                }
                            }
                        }
                    }
                }
                i += 1
            }
            return ImageBoundaries(
                closingMarkers: closeMarkers,
                imgOpenStarts: imgStarts,
                imgOpenDelims: imgDelims,
                photoOpenStarts: photoStarts,
                photoOpenDelims: photoDelims
            )
        }

        private func directImageBody(start: Int, end: Int, tagName: String) -> String? {
            if hasClosingMarkerIn(start: start, end: end) {
                return nil
            }
            if hasOpeningTagIn(tagName: tagName, start: start, end: end) {
                return nil
            }
            var trimStart = start
            while trimStart < end, characters[trimStart].isWhitespace {
                trimStart += 1
            }
            var trimEnd = end
            while trimEnd > trimStart, characters[trimEnd - 1].isWhitespace {
                trimEnd -= 1
            }
            for idx in trimStart..<trimEnd {
                let ch = characters[idx]
                if ch == "\n" || ch == "\r" || ch == "\r\n" {
                    return nil
                }
            }
            return trimStart == trimEnd ? "" : substring(from: trimStart, to: trimEnd)
        }

        private func hasClosingMarkerIn(start: Int, end: Int) -> Bool {
            guard end - start >= 2 else { return false }
            let markers = imageBoundaries.closingMarkers
            let idx = lowerBoundIndex(in: markers, target: start)
            return idx < markers.count && markers[idx] <= end - 2
        }

        private func hasOpeningTagIn(tagName: String, start: Int, end: Int) -> Bool {
            guard start < end else { return false }
            let starts: [Int]
            let delims: [Int]
            if tagName == "img" {
                starts = imageBoundaries.imgOpenStarts
                delims = imageBoundaries.imgOpenDelims
            } else {
                starts = imageBoundaries.photoOpenStarts
                delims = imageBoundaries.photoOpenDelims
            }
            let idx = lowerBoundIndex(in: starts, target: start)
            return idx < starts.count && delims[idx] < end
        }

        private func lowerBoundIndex(in sorted: [Int], target: Int) -> Int {
            var low = 0
            var high = sorted.count
            while low < high {
                let mid = (low + high) / 2
                if sorted[mid] < target {
                    low = mid + 1
                } else {
                    high = mid
                }
            }
            return low
        }

        private func matchesCaseInsensitiveASCII(_ word: StaticString, at start: Int) -> Bool {
            let count = word.utf8CodeUnitCount
            guard start + count <= characters.count else { return false }
            return word.withUTF8Buffer { buf in
                for offset in 0..<count {
                    let ch = characters[start + offset]
                    guard ch.isASCII, ch.unicodeScalars.count == 1, let scalar = ch.unicodeScalars.first else {
                        return false
                    }
                    let lower = (65...90).contains(scalar.value) ? UInt8(scalar.value + 32) : UInt8(scalar.value)
                    if lower != buf[offset] {
                        return false
                    }
                }
                return true
            }
        }

        private func makeImageNode(opening: Tag, trimmedBody: String) -> BBCodeNode {
            switch opening.name {
            case "img":
                var urlStr = trimmedBody
                if urlStr.isEmpty {
                    urlStr = opening.value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                }
                if let smileyCode = SmileyCatalog.code(fromImagePath: urlStr) {
                    return .smiley(smileyCode)
                }
                let (width, height) = parseDimensions(opening.value)
                return .image(source: urlStr.isEmpty ? nil : urlStr, width: width, height: height, link: nil)
            case "photo":
                return .image(source: trimmedBody.isEmpty ? nil : trimmedBody, width: nil, height: nil, link: nil)
            default:
                return .unknown(name: opening.name, value: opening.value, children: [], hasClosingTag: false)
            }
        }

        private func makeNode(opening: Tag, children: [BBCodeNode], hasClosingTag: Bool) -> BBCodeNode {
            switch opening.name {
            case "b":
                return .bold(children)
            case "i":
                return .italic(children)
            case "u":
                return .underline(children)
            case "s":
                return .strike(children)
            case "size":
                return .size(opening.value.flatMap(Double.init), children)
            case "color":
                return .color(opening.value, children)
            case "mask":
                return .mask(children)
            case "quote":
                return .quote(children)
            case "url":
                let rawValue = opening.value ?? children.map { $0.plainText() }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
                let resolved = rawValue.isEmpty ? nil : rawValue
                let linkedChildren = children.map { child -> BBCodeNode in
                    if case .image(let src, let w, let h, _) = child {
                        return .image(source: src, width: w, height: h, link: resolved)
                    }
                    return child
                }
                return .url(resolved, linkedChildren)
            case "subject":
                let raw = (opening.value ?? children.map { $0.plainText() }.joined()).trimmingCharacters(in: .whitespacesAndNewlines)
                if let id = Int(raw), id > 0 {
                    return .subjectLink(id, children)
                }
                return .unknown(name: opening.name, value: opening.value, children: children, hasClosingTag: hasClosingTag)
            case "left", "center", "right":
                let align = aligns[opening.name] ?? .start
                return .section(.aligned(align), children)
            case "align":
                if let key = opening.value?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
                   let align = aligns[key] {
                    return .section(.aligned(align), children)
                }
                return .unknown(name: opening.name, value: opening.value, children: children, hasClosingTag: hasClosingTag)
            case "indent":
                return .section(.indent, children)
            case "float":
                let side: BBCodeAlign = opening.value?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "right" ? .end : .start
                return .section(.floating(side), children)
            case "user":
                let username = (opening.value ?? children.map { $0.plainText() }.joined()).trimmingCharacters(in: .whitespacesAndNewlines)
                return .user(username: username, children: children)
            default:
                return .unknown(name: opening.name, value: opening.value, children: children, hasClosingTag: hasClosingTag)
            }
        }

        private func listItems(children: [BBCodeNode], itemStarts: [Int]) -> [[BBCodeNode]] {
            let bounds = [0] + itemStarts + [children.count]
            var result: [[BBCodeNode]] = []
            for idx in 0..<(bounds.count - 1) {
                let from = bounds[idx]
                let to = bounds[idx + 1]
                let slice = trimItem(Array(children[from..<to]))
                if idx == 0 && slice.isEmpty {
                    continue
                }
                result.append(slice)
            }
            return result
        }

        private func trimItem(_ nodes: [BBCodeNode]) -> [BBCodeNode] {
            var trimmed = nodes
            if case .text(let first) = trimmed.first {
                let stripped = String(first.drop(while: \.isWhitespace))
                if stripped.isEmpty {
                    trimmed.removeFirst()
                } else {
                    trimmed[0] = .text(stripped)
                }
            }
            if case .text(let last) = trimmed.last {
                var end = last.endIndex
                while end > last.startIndex {
                    let prev = last.index(before: end)
                    if last[prev].isWhitespace {
                        end = prev
                    } else {
                        break
                    }
                }
                let stripped = String(last[..<end])
                if stripped.isEmpty {
                    trimmed.removeLast()
                } else {
                    trimmed[trimmed.count - 1] = .text(stripped)
                }
            }
            return trimmed
        }

        private func parseDimensions(_ value: String?) -> (Double?, Double?) {
            guard let value else { return (nil, nil) }
            let separator: Character
            if value.contains(",") {
                separator = ","
            } else if value.contains("x") {
                separator = "x"
            } else {
                return (nil, nil)
            }
            let parts = value.split(separator: separator, omittingEmptySubsequences: false)
            guard parts.count >= 2 else { return (nil, nil) }
            let w = Double(parts[0].trimmingCharacters(in: .whitespacesAndNewlines))
            let h = Double(parts[1].trimmingCharacters(in: .whitespacesAndNewlines))
            return (w, h)
        }

        private func matchesLiteral(_ literal: String, at index: Int) -> Bool {
            let target = Array(literal)
            guard index + target.count <= characters.count else { return false }
            for offset in target.indices {
                if characters[index + offset] != target[offset] {
                    return false
                }
            }
            return true
        }

        private func substring(from start: Int, to end: Int) -> String {
            guard start < end else { return "" }
            return String(source[indices[start]..<indices[end]])
        }

        private func isASCIILetter(_ ch: Character) -> Bool {
            guard ch.isASCII, let scalar = ch.unicodeScalars.first, ch.unicodeScalars.count == 1 else {
                return false
            }
            return (65...90).contains(scalar.value) || (97...122).contains(scalar.value)
        }
    }
}
