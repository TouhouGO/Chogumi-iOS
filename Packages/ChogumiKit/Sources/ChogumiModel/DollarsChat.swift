import Foundation

/// 可见消息切段后同时决定昵称、日期与组尾头像。未读标记本身就是分段点。
public struct DollarsLine: Identifiable, Sendable {
    public let message: DollarsMessage
    public let starts: Bool
    public let ends: Bool
    public let newDay: Bool
    public var id: String { message.id }

    public static func group(_ rows: [DollarsMessage], firstUnread: String?, zone: TimeZone) -> [Self] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        var result: [Self] = []
        var previous: DollarsMessage?
        var previousDay: Date?
        var starts = true
        var newDay = true
        for row in rows {
            let day = calendar.startOfDay(for: Date(timeIntervalSince1970: TimeInterval(row.timestamp)))
            if let previous {
                let crossesDay = previousDay != day
                let split = crossesDay || row.id == firstUnread || row.uid <= 0 || row.uid != previous.uid ||
                    row.mine != previous.mine || TimeInterval(row.timestamp) - TimeInterval(previous.timestamp) > 180
                result.append(Self(message: previous, starts: starts, ends: split, newDay: newDay))
                starts = split
                newDay = crossesDay
            }
            previous = row
            previousDay = day
        }
        if let previous { result.append(Self(message: previous, starts: starts, ends: true, newDay: newDay)) }
        return result
    }
}

extension DollarsMessage {
    // 混合或嵌套遮罩交给富文本渲染器。只有完整的一层才折叠为整条提示。
    private var maskedText: String? {
        guard masked, let mask = displayBody.wholeMatch(of: /\[mask\]([\s\S]+)\[\/mask\]/.ignoresCase()),
              !mask.1.localizedCaseInsensitiveContains("[mask]"),
              !mask.1.localizedCaseInsensitiveContains("[/mask]") else { return nil }
        return String(mask.1)
    }

    public var wholeMask: Bool { maskedText != nil }

    public var chatText: String {
        if let maskedText { return maskedText }
        let text = displayBody
        guard subject != nil, let link = text.firstMatch(of: /(?:^|\s)https?:\/\/(?:bgm\.tv|bangumi\.tv|chii\.in)\/subject\/([0-9]+)\/?$/),
              Int(link.1) == subject else { return text }
        return String(text[..<link.range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// 只保存消息身份和纵向偏移，不快照正文。返回时重新查找可见消息，避免带回已屏蔽的内容。
public struct DollarsTrail: Sendable {
    public struct Anchor: Sendable, Equatable {
        public let id: String
        public let shift: CGFloat
        public let height: CGFloat

        public init(id: String, shift: CGFloat, height: CGFloat = 0) {
            self.id = id
            self.shift = shift
            self.height = height
        }

        /// 滚动容器与目标行用同一比例点对齐。按原行高预估，排版变化后再实测。
        public func alignment(in viewport: CGFloat) -> CGFloat {
            guard viewport > height else { return 0 }
            return min(1, max(0, shift / (viewport - height)))
        }
    }

    public enum Target: Sendable, Equatable {
        case bottom
        case anchor(Anchor)
    }

    private struct Stop: Sendable, Equatable {
        let anchors: [Anchor]
        let latest: String?
        let mention: Bool
    }

    private var stops: [Stop] = []
    public init() {}
    public var depth: Int { stops.count }
    public var source: String? { stops.last?.anchors.first?.id }

    public func returnsToLatest(_ last: String?) -> Bool {
        stops.count == 1 && last != nil && stops.last?.latest == last
    }

    /// 已编辑消息改用新摘要，屏内偏移和返回层次不变。撤回仍由 pop 选择同屏替补。
    public mutating func remap(_ edits: [String: String]) {
        stops = stops.map { stop in
            let anchors = stop.anchors.map { Anchor(id: edits[$0.id] ?? $0.id, shift: $0.shift, height: $0.height) }
            let latest = stop.latest.map { edits[$0] ?? $0 }
            return Stop(anchors: anchors, latest: latest, mention: stop.mention)
        }
    }

    public mutating func push(_ anchors: [Anchor], latest: String?, mention: Bool = false) {
        guard !anchors.isEmpty, stops.last?.anchors != anchors, !mention || stops.last?.mention != true else { return }
        let next = Stop(anchors: anchors, latest: latest, mention: mention)
        if stops.count == 32 { stops.removeFirst() }
        stops.append(next)
    }

    public mutating func pop(available: Set<String>, latest: String?) -> Target? {
        while let stop = stops.popLast() {
            if let last = stop.latest, last == latest { return .bottom }
            if let target = stop.anchors.first(where: { available.contains($0.id) }) { return .anchor(target) }
        }
        return nil
    }
}

/// 仅计算本次阅读尚未抵达的提及。查找消息使用完整记录，不受提醒偏好和访问进度影响。
public struct DollarsUnread: Sendable {
    public let count: Int
    public let mentions: [DollarsMessage]

    public init(rows: [DollarsMessage], read: String?, alerts: Int, visited: Set<String>,
                addressed: (DollarsMessage) -> Bool) {
        guard alerts != 2, let read, let index = rows.lastIndex(where: { $0.id == read }) else {
            count = 0
            mentions = []
            return
        }
        let unread = rows.dropFirst(index + 1).filter { !$0.mine }
        count = alerts == 0 ? unread.count : 0
        mentions = unread.filter { !visited.contains($0.id) && addressed($0) }
    }
}
