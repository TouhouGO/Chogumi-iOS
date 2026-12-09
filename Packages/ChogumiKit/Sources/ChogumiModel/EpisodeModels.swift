import Foundation

/// 章节领域模型。
public struct EpisodeBo: Identifiable, Sendable, Equatable, Hashable {
    public let id: Int
    public let subjectId: Int
    public let type: Int
    public let name: String
    public let nameCn: String
    public let sort: Double
    public let ep: Double?
    public let airdate: String
    public let comment: Int
    public let desc: String
    /// 碟号（音乐曲目按碟分组；0 表示未知或不分碟）。
    public let disc: Int
    public let duration: String
    public let durationSeconds: Int

    public var displayName: String {
        displayNameOf(name: name, nameCn: nameCn)
    }

    public init(
        id: Int,
        subjectId: Int,
        type: Int = EpisodeType.normal,
        name: String = "",
        nameCn: String = "",
        sort: Double = 0.0,
        ep: Double? = nil,
        airdate: String = "",
        comment: Int = 0,
        desc: String = "",
        disc: Int = 0,
        duration: String = "",
        durationSeconds: Int = 0
    ) {
        self.id = id
        self.subjectId = subjectId
        self.type = type
        self.name = name
        self.nameCn = nameCn
        self.sort = sort
        self.ep = ep
        self.airdate = airdate
        self.comment = comment
        self.desc = desc
        self.disc = disc
        self.duration = duration
        self.durationSeconds = durationSeconds
    }
}

/// 集类型常量（与 bgm.tv `EpisodeType` 逐一对齐；不把未知值静默归入特别篇）。
public enum EpisodeType {
    public static let normal = 0
    public static let special = 1
    public static let op = 2
    public static let ed = 3
    public static let pre = 4
    public static let mad = 5
    public static let other = 6

    public static let all: [Int] = [normal, special, op, ed, pre, mad, other]

    public static func isMain(_ type: Int) -> Bool {
        type == normal
    }

    public static func isKnown(_ type: Int) -> Bool {
        all.contains(type)
    }
}

/// 逐集观看状态。
public enum EpisodeStatus: Int, Codable, Sendable, Equatable, Hashable, CaseIterable {
    case none = 0
    case wish = 1
    case done = 2
    case dropped = 3

    public static func from(_ value: Int) -> EpisodeStatus? {
        Self(rawValue: value)
    }
}

/// 章节播出状态判定。今天播出归为 `.aired`，便于当天标记。
public enum AirState: Sendable, Equatable, Hashable {
    case aired
    case unaired
    case unknown
}

/// 集号格式化：整数输出 `"12"`，分集小数保留 `"12.5"`。
public func formatEpisodeSort(_ sort: Double) -> String {
    if sort.isFinite && sort == Double(Int64(sort)) {
        return String(Int64(sort))
    }
    return String(sort)
}

/// 「看到这里」的显式进度目标：空进度与合法的 `sort = 0.0` 严格分离。
public enum EpisodeProgressTarget: Sendable, Equatable, Hashable {
    case empty
    case episode(id: Int, sort: Double)

    public static func of(_ episode: EpisodeBo?) -> EpisodeProgressTarget {
        guard let episode else { return .empty }
        return .episode(id: episode.id, sort: episode.sort)
    }
}

/// 章节网格单元种类。
public enum EpisodeCellKind: Sendable, Equatable, Hashable {
    case watched
    case current
    case next
    case aired
    case wish
    case dropped
    case unaired
}

/// 网格单元。
public struct EpisodeCell: Sendable, Equatable, Hashable {
    public let episode: EpisodeBo
    public let kind: EpisodeCellKind
    public let airdate: BangumiSite.CalendarDay?
    public let airsToday: Bool
    public let upcomingAirdate: BangumiSite.CalendarDay?

    public var isMarkable: Bool {
        kind != .unaired
    }

    public init(
        episode: EpisodeBo,
        kind: EpisodeCellKind,
        airdate: BangumiSite.CalendarDay?,
        airsToday: Bool,
        upcomingAirdate: BangumiSite.CalendarDay?
    ) {
        self.episode = episode
        self.kind = kind
        self.airdate = airdate
        self.airsToday = airsToday
        self.upcomingAirdate = upcomingAirdate
    }
}

/// 本行内连续看过的列区间（0 起闭区间）。
public struct EpisodeBand: Sendable, Equatable, Hashable {
    public let startColumn: Int
    public let endColumn: Int

    public init(startColumn: Int, endColumn: Int) {
        self.startColumn = startColumn
        self.endColumn = endColumn
    }
}

/// 章节网格单行。
public struct EpisodeRow: Sendable, Equatable, Hashable {
    public let cells: [EpisodeCell]
    public let bands: [EpisodeBand]

    public init(cells: [EpisodeCell], bands: [EpisodeBand]) {
        self.cells = cells
        self.bands = bands
    }
}

/// 分段网格计算结果。
public struct EpisodeGrid: Sendable, Equatable, Hashable {
    public let rows: [EpisodeRow]
    public let ranges: [[EpisodeBo]]
    public let rangeWatched: [Int]
    public let selectedRange: Int

    public init(rows: [EpisodeRow], ranges: [[EpisodeBo]], rangeWatched: [Int], selectedRange: Int) {
        self.rows = rows
        self.ranges = ranges
        self.rangeWatched = rangeWatched
        self.selectedRange = selectedRange
    }
}

/// 单集在一次进度变更中的方向。
public enum WatchChange: Sendable, Equatable, Hashable {
    case fill
    case clear
}

/// 点击某一格推导出的变更意图。
public struct EpisodeTap: Sendable, Equatable, Hashable {
    public let target: EpisodeProgressTarget
    public let forward: Bool
    public let changes: [Int: WatchChange]
    public let completes: Bool

    public var filledCount: Int {
        changes.values.count { $0 == .fill }
    }

    public var clearedCount: Int {
        changes.values.count { $0 == .clear }
    }

    public var targetSort: Double? {
        if case .episode(_, let sort) = target { return sort }
        return nil
    }

    public var needsConfirm: Bool {
        filledCount + clearedCount > EpisodeTracking.watchJumpConfirmOver
    }

    public init(
        target: EpisodeProgressTarget,
        forward: Bool,
        changes: [Int: WatchChange],
        completes: Bool
    ) {
        self.target = target
        self.forward = forward
        self.changes = changes
        self.completes = completes
    }
}

/// 章节连载摘要状态。
public enum EpisodeAiring: Sendable, Equatable, Hashable {
    case ongoing(aired: Int)
    case finished
    case unknown
}

/// 章节分区顶部摘要。
public struct EpisodeSummary: Sendable, Equatable, Hashable {
    public let current: EpisodeBo?
    public let total: Int
    public let airing: EpisodeAiring
    public let allWatched: Bool

    public init(current: EpisodeBo?, total: Int, airing: EpisodeAiring, allWatched: Bool) {
        self.current = current
        self.total = total
        self.airing = airing
        self.allWatched = allWatched
    }
}

/// 书籍进度单位。
public enum BookUnit: Sendable, Equatable, Hashable {
    case ep
    case vol
}

/// 书籍进度单位判定：`volStatus > 0 && epStatus == 0` 时用卷，否则用话。
public func bookUnit(epStatus: Int, volStatus: Int) -> BookUnit {
    (volStatus > 0 && epStatus == 0) ? .vol : .ep
}

/// 条目级进度计数。
public enum ProgressCount: Sendable, Equatable, Hashable {
    case none
    case loading
    case known(unit: BookUnit?, current: Int, total: Int)
}

/// EP 快捷按钮状态。
public enum EpButtonState: Sendable, Equatable, Hashable {
    case next(episode: EpisodeBo, position: Int)
    case bookNext(current: Int, unit: BookUnit)
    case waiting(episode: EpisodeBo, daysUntil: Int, position: Int, intervalDays: Int?)
    case finished
    case loading
    case empty

    public var waitingElapsedFraction: Double {
        guard case .waiting(_, let daysUntil, _, let intervalDays) = self,
              let intervalDays,
              intervalDays > 0 else {
            return 0.0
        }
        let raw = Double(intervalDays - daysUntil) / Double(intervalDays)
        return min(max(raw, 0.0), 1.0)
    }
}

/// 首页区块归属。
public enum HomeSection: Sendable, Equatable, Hashable {
    case toWatch
    case scheduleOnly
    case `continue`
    case inProgress
}

/// 待看排序键。
public struct ToWatchRank: Sendable, Equatable, Hashable {
    public let subjectId: Int
    public let lastActiveAtMillis: Int64
    public let relevantAtMillis: Int64
    public let airedUnwatchedCount: Int

    public init(
        subjectId: Int,
        lastActiveAtMillis: Int64,
        relevantAtMillis: Int64,
        airedUnwatchedCount: Int
    ) {
        self.subjectId = subjectId
        self.lastActiveAtMillis = lastActiveAtMillis
        self.relevantAtMillis = relevantAtMillis
        self.airedUnwatchedCount = airedUnwatchedCount
    }
}
