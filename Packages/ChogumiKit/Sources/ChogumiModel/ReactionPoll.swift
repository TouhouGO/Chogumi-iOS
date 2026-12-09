import Foundation

// MARK: - 贴贴投票独立社区组件模组（对应站点用户自制组件 /dev/app/3792）

/// 贴贴投票社区组件的协议常量（站点地址由网络层 `BgmWeb.devAppURL(id:)` 拼装并经参数注入）。
public enum ReactionPollSpec {
    /// 社区组件「讨论贴贴贴投票」在站点上的编号（介绍页 `/dev/app/3792`）。
    public static let appId: Int = 3792
    /// 一个合法投票至少包含的选项数。
    public static let minOptions: Int = 2
    /// 写入正文时组件链接的展示文案（解析时仅校验链接地址，不依赖文案）。
    public static let markerText: String = "投票组件"
}

/// 贴贴投票只读/展示模型（从 `[list]` 块按组件约定格式解析，由独立块级插件认领渲染）。
public struct ReactionPoll: Sendable, Equatable, Hashable {
    /// 单个投票选项：
    /// - `reaction` 为该项对应的贴贴值（表情不是贴贴或与前项重复时为 `nil`，恒 0 票）；
    /// - `votable` 为当前页面是否允许点击该项投票（`reaction != nil` 且在允许贴贴表内）。
    public struct Option: Sendable, Equatable, Hashable {
        public let reaction: Int?
        public let smiley: String?
        public let label: String
        public let votable: Bool

        public init(reaction: Int?, smiley: String?, label: String, votable: Bool) {
            self.reaction = reaction
            self.smiley = smiley
            self.label = label
            self.votable = votable
        }
    }

    public let question: String?
    public let options: [Option]

    public init(question: String?, options: [Option]) {
        self.question = question
        self.options = options
    }

    private static let questionPrefixes = ["投票：", "投票:"]
    private static let optionColons: Set<Character> = [":", "："]

    /// 按组件约定识别 `[list]` 项列表：
    /// - 任意一项含指向 `markerURL` 的 `[url]` 节点即视为投票标记（标记项不显示）；
    /// - 剩余首项以「投票：」或「投票:」开头时视作问题；
    /// - 其余每一项必须满足「可选表情 + 冒号 + 非空文字」，只要存在无法归类的项即放弃认领（返回 `nil` 退回普通列表渲染）。
    public static func parse(
        listItems: [[BBCodeNode]],
        palette: [Int],
        markerURL: String
    ) -> ReactionPoll? {
        let normalizedMarker = markerURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedMarker.isEmpty else { return nil }

        guard let markerIndex = listItems.firstIndex(where: { item in
            item.contains { isMarkerNode($0, markerURL: normalizedMarker) }
        }) else {
            return nil
        }

        let body = listItems.enumerated().compactMap { index, item in
            index == markerIndex ? nil : item
        }
        guard !body.isEmpty else { return nil }

        let question = body.first.flatMap(questionOf(_:))
        let optionItems = question != nil ? Array(body.dropFirst()) : body
        guard !optionItems.isEmpty else { return nil }

        var written: [(smiley: String?, label: String)] = []
        written.reserveCapacity(optionItems.count)
        for item in optionItems {
            guard let parsed = writtenOptionOf(item) else { return nil }
            written.append(parsed)
        }

        let allowedSet = Set(palette)
        var usedReactions = Set<Int>()
        let options = written.map { entry in
            let reaction: Int?
            if let smiley = entry.smiley,
               let value = SmileyCatalog.reaction(ofCode: smiley),
               usedReactions.insert(value).inserted {
                reaction = value
            } else {
                reaction = nil
            }
            return Option(
                reaction: reaction,
                smiley: entry.smiley,
                label: entry.label,
                votable: reaction.map(allowedSet.contains) ?? false
            )
        }

        return ReactionPoll(question: question, options: options)
    }

    /// 结合当前楼层的贴贴数据统计各项票数与我投的选项。
    public func tally(from reactions: [CommentReactionBo]) -> ReactionPollTally {
        let byValue = Dictionary(uniqueKeysWithValues: reactions.map { ($0.value, $0) })
        let optionReactions = Set(options.compactMap(\.reaction))
        let mine: Int? = if let selectedValue = reactions.first(where: \.selected)?.value,
                            optionReactions.contains(selectedValue) {
            selectedValue
        } else {
            nil
        }
        let counts = options.map { option in
            option.reaction.flatMap { byValue[$0]?.count } ?? 0
        }
        return ReactionPollTally(counts: counts, mine: mine)
    }

    /// 点击某选项（贴贴值 `reaction`）时应当发出的贴贴参数：点击已选项为撤票（`nil`），点他项为投票/改投。
    public static func voteValue(for reaction: Int, currentMine: Int?) -> Int? {
        reaction == currentMine ? nil : reaction
    }

    /// 单项票数占比（`0...1`），总票数为 0 时返回 `0`。
    public static func share(count: Int, total: Int) -> Double {
        guard total > 0, count > 0 else { return 0 }
        return min(1, max(0, Double(count) / Double(total)))
    }

    private static func isMarkerNode(_ node: BBCodeNode, markerURL: String) -> Bool {
        if case .url(let rawURL, _) = node,
           rawURL?.trimmingCharacters(in: .whitespacesAndNewlines) == markerURL {
            return true
        }
        return false
    }

    private static func questionOf(_ item: [BBCodeNode]) -> String? {
        let text = excerptOf(item)
        guard let prefix = questionPrefixes.first(where: { text.hasPrefix($0) }) else {
            return nil
        }
        let trimmed = String(text.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func writtenOptionOf(_ item: [BBCodeNode]) -> (smiley: String?, label: String)? {
        let trimmedNodes = item.drop(while: { node in
            if case .text(let value) = node {
                return value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
            return false
        })
        let smiley: String?
        let restNodes: [BBCodeNode]
        if let first = trimmedNodes.first, case .smiley(let code) = first {
            smiley = code
            restNodes = Array(trimmedNodes.dropFirst())
        } else {
            smiley = nil
            restNodes = Array(trimmedNodes)
        }
        let restText = excerptOf(restNodes)
        guard let firstChar = restText.first, optionColons.contains(firstChar) else {
            return nil
        }
        let label = String(restText.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !label.isEmpty else { return nil }
        return (smiley: smiley, label: label)
    }
}

/// 贴贴投票计票结果：`counts` 与 `ReactionPoll.options` 一一对应，`mine` 为我所投选项的贴贴值。
public struct ReactionPollTally: Sendable, Equatable, Hashable {
    public let counts: [Int]
    public let mine: Int?

    public var total: Int {
        counts.reduce(0, +)
    }

    public init(counts: [Int], mine: Int?) {
        self.counts = counts
        self.mine = mine
    }

    public func isMine(_ option: ReactionPoll.Option) -> Bool {
        guard let mine, let reaction = option.reaction else { return false }
        return reaction == mine
    }
}

// MARK: - 编辑器内的贴贴投票草稿与正文往返序列化

/// 编辑器正在编辑的贴贴投票草稿：问题（可选）与至少 `ReactionPollSpec.minOptions` 个不重复贴贴选项。
public struct ReactionPollDraft: Sendable, Equatable, Hashable {
    public struct Option: Identifiable, Sendable, Equatable, Hashable {
        /// 每个选项占用唯一贴贴值，以此作为稳定身份防止删除前项时后项状态错位。
        public var id: Int { reaction }
        public var reaction: Int
        public var label: String

        public init(reaction: Int, label: String) {
            self.reaction = reaction
            self.label = label
        }
    }

    public var question: String
    public var options: [Option]

    public init(question: String, options: [Option]) {
        self.question = question
        self.options = options
    }

    /// 新建投票默认取可用贴贴表的前两项。
    public static func makeNew(palette: [Int]) -> ReactionPollDraft? {
        let initial = Array(palette.prefix(ReactionPollSpec.minOptions))
        guard initial.count >= ReactionPollSpec.minOptions else { return nil }
        return ReactionPollDraft(
            question: "",
            options: initial.map { Option(reaction: $0, label: "") }
        )
    }

    /// 至少两项且每项均有非空文字才允许随正文提交。
    public var isComplete: Bool {
        options.count >= ReactionPollSpec.minOptions
            && options.allSatisfy { !$0.label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    /// 是否仍有未占用的贴贴可用于新增选项。
    public func canAdd(in palette: [Int]) -> Bool {
        let taken = Set(options.map(\.reaction))
        return palette.contains { !taken.contains($0) }
    }

    /// 追加一个使用首个空闲贴贴的空选项；若无空闲贴贴则原样返回。
    public func addingOption(from palette: [Int]) -> ReactionPollDraft {
        let taken = Set(options.map(\.reaction))
        guard let free = palette.first(where: { !taken.contains($0) }) else {
            return self
        }
        var copy = self
        copy.options.append(Option(reaction: free, label: ""))
        return copy
    }

    /// 将草稿序列化为站点组件约定的 `[list]` BBCode 块。
    public func toBBCode(markerURL: String) -> String {
        var lines: [String] = ["[list]"]
        let q = Self.singleLine(question)
        if !q.isEmpty {
            lines.append("[*]投票：\(BBCodeParser.literal(q))")
        }
        for option in options {
            guard let code = SmileyCatalog.code(ofReaction: option.reaction) else { continue }
            let label = BBCodeParser.literal(Self.singleLine(option.label))
            lines.append("[*]\(smileyTextOf(code)) : \(label)")
        }
        lines.append("[*][url=\(markerURL)]\(ReactionPollSpec.markerText)[/url]")
        lines.append("[/list]")
        return lines.joined(separator: "\n")
    }

    /// 将正文与可选投票草稿合并为待发布或落盘的完整 BBCode 原文。
    public static func join(
        body: String,
        draft: ReactionPollDraft?,
        markerURL: String
    ) -> String {
        guard let draft else { return body }
        let block = draft.toBBCode(markerURL: markerURL)
        let trimmedEnd = body.replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression)
        return trimmedEnd.isEmpty ? block : "\(trimmedEnd)\n\(block)"
    }

    /// 从正文拆出最后一个可编辑的顶层贴贴投票块（保留引用块内与含不可投选项的投票留在正文中防丢项）。
    public struct SplitResult: Sendable, Equatable {
        public let body: String
        public let poll: ReactionPollDraft?

        public init(body: String, poll: ReactionPollDraft?) {
            self.body = body
            self.poll = poll
        }
    }

    public static func split(
        source: String,
        palette: [Int],
        markerURL: String
    ) -> SplitResult {
        guard !palette.isEmpty else {
            return SplitResult(body: source, poll: nil)
        }
        let lists = BBCodeParser.interactiveLists(source)
        guard let match = lists.last(where: { editableDraft(from: $0.items, palette: palette, markerURL: markerURL) != nil }),
              let draft = editableDraft(from: match.items, palette: palette, markerURL: markerURL) else {
            return SplitResult(body: source, poll: nil)
        }

        let before = String(source[..<match.range.lowerBound])
            .replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression)
        let after = String(source[match.range.upperBound...])
            .replacingOccurrences(of: "^\\s+", with: "", options: .regularExpression)
        let mergedBody = [before, after].filter { !$0.isEmpty }.joined(separator: "\n")
        return SplitResult(body: mergedBody, poll: draft)
    }

    private static func editableDraft(
        from items: [[BBCodeNode]],
        palette: [Int],
        markerURL: String
    ) -> ReactionPollDraft? {
        guard let poll = ReactionPoll.parse(listItems: items, palette: palette, markerURL: markerURL) else {
            return nil
        }
        var draftOptions: [Option] = []
        draftOptions.reserveCapacity(poll.options.count)
        for option in poll.options {
            guard option.votable, let reaction = option.reaction else {
                return nil
            }
            draftOptions.append(
                Option(reaction: reaction, label: BBCodeParser.literalText(option.label))
            )
        }
        guard draftOptions.count >= ReactionPollSpec.minOptions else { return nil }
        return ReactionPollDraft(
            question: BBCodeParser.literalText(poll.question ?? ""),
            options: draftOptions
        )
    }

    private static func singleLine(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\\s*\\n\\s*", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
