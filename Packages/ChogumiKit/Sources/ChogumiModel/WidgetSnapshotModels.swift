import Foundation

/// 小组件快照当前协议版本号；扩展读到不认识的版本时降级为「读不出来」，绝不崩溃。
public enum WidgetSnapshotSchema {
    public static let currentVersion = 1
}

/// 快照所属账号态（整帧绑定单一 `AccountSession`，杜绝跨号拼凑）。
public enum WidgetSnapshotAccount: Codable, Sendable, Equatable, Hashable {
    case signedOut
    case signedIn(userId: Int, generation: Int64)

    public var userId: Int? {
        switch self {
        case .signedOut:
            nil
        case .signedIn(let userId, _):
            userId
        }
    }

    public var isSignedIn: Bool {
        if case .signedIn = self {
            return true
        }
        return false
    }
}

/// 跨进程持久化的线性 sRGB 颜色四元组（0...1）。
public struct WidgetRGBA: Codable, Sendable, Equatable, Hashable {
    public var red: Double
    public var green: Double
    public var blue: Double
    public var opacity: Double

    public init(red: Double, green: Double, blue: Double, opacity: Double = 1.0) {
        self.red = red
        self.green = green
        self.blue = blue
        self.opacity = opacity
    }
}

/// 随用户「主题配色」同步的小组件明暗双套强调色与高对比前景色。
public struct WidgetAccentPair: Codable, Sendable, Equatable, Hashable {
    public var light: WidgetRGBA
    public var dark: WidgetRGBA
    public var onLight: WidgetRGBA
    public var onDark: WidgetRGBA

    public init(
        light: WidgetRGBA,
        dark: WidgetRGBA,
        onLight: WidgetRGBA,
        onDark: WidgetRGBA
    ) {
        self.light = light
        self.dark = dark
        self.onLight = onLight
        self.onDark = onDark
    }

    /// 默认钴蓝主题色（与 `ChogumiThemeColorRamp.defaultLight` / `.defaultDark` 对齐）。
    public static let defaultCobalt = WidgetAccentPair(
        light: WidgetRGBA(red: 47.0 / 255.0, green: 93.0 / 255.0, blue: 168.0 / 255.0, opacity: 1.0),
        dark: WidgetRGBA(red: 110.0 / 255.0, green: 158.0 / 255.0, blue: 235.0 / 255.0, opacity: 1.0),
        onLight: WidgetRGBA(red: 1.0, green: 1.0, blue: 1.0, opacity: 1.0),
        onDark: WidgetRGBA(red: 12.0 / 255.0, green: 12.0 / 255.0, blue: 14.0 / 255.0, opacity: 1.0)
    )
}

/// 「待看」大尺寸小组件内的分组归属（按北京时间 04:00 切日放送日判定）。
public enum WidgetToWatchGroup: String, Codable, Sendable, Equatable, Hashable {
    case airedToday
    case backlog
}

/// 单条「待看」小组件作品项。
public struct WidgetToWatchItem: Identifiable, Codable, Sendable, Equatable, Hashable {
    public var id: Int { subjectId }
    public var subjectId: Int
    public var title: String
    public var episodeId: Int
    public var episodeLabel: String
    public var group: WidgetToWatchGroup
    public var airedAtMillis: Int64?
    public var backlogCount: Int
    public var watchedCount: Int
    public var totalCount: Int
    public var coverFile: String?
    public var isNsfw: Bool
    public var routeURL: String

    public init(
        subjectId: Int,
        title: String,
        episodeId: Int,
        episodeLabel: String,
        group: WidgetToWatchGroup,
        airedAtMillis: Int64? = nil,
        backlogCount: Int,
        watchedCount: Int = 0,
        totalCount: Int = 0,
        coverFile: String? = nil,
        isNsfw: Bool = false,
        routeURL: String
    ) {
        self.subjectId = subjectId
        self.title = title
        self.episodeId = episodeId
        self.episodeLabel = episodeLabel
        self.group = group
        self.airedAtMillis = airedAtMillis
        self.backlogCount = max(0, backlogCount)
        self.watchedCount = max(0, watchedCount)
        self.totalCount = max(0, totalCount)
        self.coverFile = coverFile
        self.isNsfw = isNsfw
        self.routeURL = routeURL
    }
}

/// 已追平时在「待看」小组件内展示的下一话预告。
public struct WidgetAiringPreview: Codable, Sendable, Equatable, Hashable {
    public var subjectId: Int
    public var title: String
    public var airAtMillis: Int64
    public var timeLabel: String
    public var episodeLabel: String?
    public var isNsfw: Bool
    public var routeURL: String

    public init(
        subjectId: Int,
        title: String,
        airAtMillis: Int64,
        timeLabel: String,
        episodeLabel: String?,
        isNsfw: Bool,
        routeURL: String
    ) {
        self.subjectId = subjectId
        self.title = title
        self.airAtMillis = airAtMillis
        self.timeLabel = timeLabel
        self.episodeLabel = episodeLabel
        self.isNsfw = isNsfw
        self.routeURL = routeURL
    }
}

/// 某一生效时刻对应的「待看」小组件帧，支持零刷新跨开播与跨切日自动翻页。
public struct WidgetToWatchFrame: Codable, Sendable, Equatable, Hashable {
    public var validFromMillis: Int64
    public var items: [WidgetToWatchItem]
    public var remainingEpisodes: Int
    /// 当日已标记看过的集数（供锁屏圆形容量环计算比例；不可用时为 `nil` 不画环）。
    public var watchedTodayCount: Int?
    public var hasAnyDoingSubjects: Bool
    public var caughtUpNext: WidgetAiringPreview?

    public init(
        validFromMillis: Int64,
        items: [WidgetToWatchItem],
        remainingEpisodes: Int,
        watchedTodayCount: Int? = nil,
        hasAnyDoingSubjects: Bool = false,
        caughtUpNext: WidgetAiringPreview? = nil
    ) {
        self.validFromMillis = validFromMillis
        self.items = items
        self.remainingEpisodes = max(0, remainingEpisodes)
        self.watchedTodayCount = watchedTodayCount.map { max(0, $0) }
        self.hasAnyDoingSubjects = hasAnyDoingSubjects
        self.caughtUpNext = caughtUpNext
    }

    /// 对比除 `validFromMillis` 之外的帧展示语义（供当前首帧剔除重建时刻比对）。
    public func hasSamePayload(as other: WidgetToWatchFrame) -> Bool {
        items == other.items
            && remainingEpisodes == other.remainingEpisodes
            && watchedTodayCount == other.watchedTodayCount
            && hasAnyDoingSubjects == other.hasAnyDoingSubjects
            && caughtUpNext == other.caughtUpNext
    }

    /// 按具体 `(subjectId, episodeId)` 匹配的在途勾选扣除剩余集数，避免 DB 乐观推进到下一话后二次扣减。
    public func displayedRemainingEpisodes(pendingEpisodes: Set<WidgetPendingEpisode>) -> Int {
        guard !pendingEpisodes.isEmpty else { return remainingEpisodes }
        let matchedCount = items.reduce(into: 0) { count, item in
            if pendingEpisodes.contains(WidgetPendingEpisode(subjectId: item.subjectId, episodeId: item.episodeId)) {
                count += 1
            }
        }
        return max(0, remainingEpisodes - matchedCount)
    }
}

/// 单条放送小组件条目（供后续放送小组件直接复用同一快照协议）。
public struct WidgetAiringEntry: Identifiable, Codable, Sendable, Equatable, Hashable {
    public var id: Int { subjectId }
    public var subjectId: Int
    public var title: String
    public var airAtMillis: Int64
    public var timeLabel: String
    public var isFollowed: Bool
    public var episodeId: Int?
    public var episodeLabel: String?
    public var watchersLabel: String?
    public var isNsfw: Bool
    public var routeURL: String

    public init(
        subjectId: Int,
        title: String,
        airAtMillis: Int64,
        timeLabel: String,
        isFollowed: Bool,
        episodeId: Int? = nil,
        episodeLabel: String? = nil,
        watchersLabel: String? = nil,
        isNsfw: Bool = false,
        routeURL: String
    ) {
        self.subjectId = subjectId
        self.title = title
        self.airAtMillis = airAtMillis
        self.timeLabel = timeLabel
        self.isFollowed = isFollowed
        self.episodeId = episodeId
        self.episodeLabel = episodeLabel
        self.watchersLabel = watchersLabel
        self.isNsfw = isNsfw
        self.routeURL = routeURL
    }
}

/// 单日放送数据（北京时间 04:00 切日）。
public struct WidgetAiringDay: Codable, Sendable, Equatable, Hashable {
    public var day: BangumiSite.CalendarDay
    public var weekdayLabel: String
    public var dayNumber: Int
    public var entries: [WidgetAiringEntry]

    public init(
        day: BangumiSite.CalendarDay,
        weekdayLabel: String,
        dayNumber: Int,
        entries: [WidgetAiringEntry]
    ) {
        self.day = day
        self.weekdayLabel = weekdayLabel
        self.dayNumber = dayNumber
        self.entries = entries
    }
}

/// 单部「继续看」小组件可选作品候选的当前观看状态。
public enum WidgetContinueCandidateState: String, Codable, Sendable, Equatable, Hashable {
    case actionable
    case completed
    case waiting
}

/// 单部「继续看」小组件可选作品候选。
public struct WidgetContinueCandidate: Identifiable, Codable, Sendable, Equatable, Hashable {
    public var id: Int { subjectId }
    public var subjectId: Int
    public var title: String
    public var episodeId: Int?
    public var episodeLabel: String
    public var watchedCount: Int
    public var totalCount: Int
    public var coverFile: String?
    public var isNsfw: Bool
    public var routeURL: String
    public var state: WidgetContinueCandidateState

    public var isActionable: Bool {
        state == .actionable && episodeId != nil
    }

    public init(
        subjectId: Int,
        title: String,
        episodeId: Int?,
        episodeLabel: String,
        watchedCount: Int,
        totalCount: Int,
        coverFile: String? = nil,
        isNsfw: Bool = false,
        routeURL: String,
        state: WidgetContinueCandidateState = .actionable
    ) {
        self.subjectId = subjectId
        self.title = title
        self.episodeId = episodeId
        self.episodeLabel = episodeLabel
        self.watchedCount = max(0, watchedCount)
        self.totalCount = max(0, totalCount)
        self.coverFile = coverFile
        self.isNsfw = isNsfw
        self.routeURL = routeURL
        self.state = state
    }

    private enum CodingKeys: String, CodingKey {
        case subjectId
        case title
        case episodeId
        case episodeLabel
        case watchedCount
        case totalCount
        case coverFile
        case isNsfw
        case routeURL
        case state
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.subjectId = try container.decode(Int.self, forKey: .subjectId)
        self.title = try container.decode(String.self, forKey: .title)
        self.episodeId = try container.decodeIfPresent(Int.self, forKey: .episodeId)
        self.episodeLabel = try container.decodeIfPresent(String.self, forKey: .episodeLabel) ?? ""
        self.watchedCount = max(0, try container.decodeIfPresent(Int.self, forKey: .watchedCount) ?? 0)
        self.totalCount = max(0, try container.decodeIfPresent(Int.self, forKey: .totalCount) ?? 0)
        self.coverFile = try container.decodeIfPresent(String.self, forKey: .coverFile)
        self.isNsfw = try container.decodeIfPresent(Bool.self, forKey: .isNsfw) ?? false
        self.routeURL = try container.decode(String.self, forKey: .routeURL)
        if let decodedState = try container.decodeIfPresent(WidgetContinueCandidateState.self, forKey: .state) {
            self.state = decodedState
        } else {
            self.state = self.episodeId != nil ? .actionable : .completed
        }
    }
}

/// 小组件勾选写回失败的强类型分类。
public enum WidgetWriteFailureKind: String, Codable, Sendable, Equatable, Hashable {
    case network
    case authExpired
    case other

    public static func from(_ failure: Failure) -> WidgetWriteFailureKind {
        switch failure {
        case .notLoggedIn,
             .http(status: 401, _),
             .http(_, oauth: .unauthorized),
             .http(_, oauth: .invalidGrant),
             .rejected(.webLoginRequired):
            .authExpired
        case .offline,
             .timeout,
             .interrupted,
             .http(status: 429, _),
             .http(status: 500...599, _):
            .network
        case .http, .storage, .badResponse, .sessionChanged, .rejected, .unknown:
            .other
        }
    }
}

/// 单条未解决的小组件进度写回失败记录。
public struct WidgetWriteFailure: Codable, Sendable, Equatable, Hashable {
    public var subjectId: Int
    public var episodeId: Int
    public var kind: WidgetWriteFailureKind
    public var recordedAtMillis: Int64

    public init(
        subjectId: Int,
        episodeId: Int,
        kind: WidgetWriteFailureKind,
        recordedAtMillis: Int64
    ) {
        self.subjectId = subjectId
        self.episodeId = episodeId
        self.kind = kind
        self.recordedAtMillis = recordedAtMillis
    }
}

/// 正在提交中的小组件勾选目标（严格绑定具体 `subjectId` 与 `episodeId`，避免 DB 乐观推进到下一话后误涂下一话或重复扣减剩余集数）。
public struct WidgetPendingEpisode: Codable, Sendable, Equatable, Hashable, Comparable {
    public var subjectId: Int
    public var episodeId: Int

    public init(subjectId: Int, episodeId: Int) {
        self.subjectId = subjectId
        self.episodeId = episodeId
    }

    public static func < (lhs: WidgetPendingEpisode, rhs: WidgetPendingEpisode) -> Bool {
        if lhs.subjectId != rhs.subjectId {
            return lhs.subjectId < rhs.subjectId
        }
        return lhs.episodeId < rhs.episodeId
    }
}

/// 主 App 写入 App Group、由小组件扩展只读消费的完整快照。
public struct WidgetSnapshot: Codable, Sendable, Equatable, Hashable {
    public var schemaVersion: Int
    public var generatedAtMillis: Int64
    public var account: WidgetSnapshotAccount
    public var accent: WidgetAccentPair
    public var homeURL: String
    public var calendarURL: String
    public var toWatchFrames: [WidgetToWatchFrame]
    public var airingDays: [WidgetAiringDay]
    public var continueCandidates: [WidgetContinueCandidate]
    public var pendingEpisodes: [WidgetPendingEpisode]
    public var failures: [WidgetWriteFailure]

    public init(
        schemaVersion: Int = WidgetSnapshotSchema.currentVersion,
        generatedAtMillis: Int64,
        account: WidgetSnapshotAccount,
        accent: WidgetAccentPair,
        homeURL: String,
        calendarURL: String,
        toWatchFrames: [WidgetToWatchFrame],
        airingDays: [WidgetAiringDay],
        continueCandidates: [WidgetContinueCandidate],
        pendingEpisodes: [WidgetPendingEpisode] = [],
        failures: [WidgetWriteFailure] = []
    ) {
        self.schemaVersion = schemaVersion
        self.generatedAtMillis = generatedAtMillis
        self.account = account
        self.accent = accent
        self.homeURL = homeURL
        self.calendarURL = calendarURL
        self.toWatchFrames = toWatchFrames
        self.airingDays = airingDays
        self.continueCandidates = continueCandidates
        self.pendingEpisodes = pendingEpisodes
        self.failures = failures
    }

    /// 选取 `validFromMillis <= nowMillis` 的最新一帧；全部帧都在未来时退回首帧。
    public func activeToWatchFrame(atMillis nowMillis: Int64) -> WidgetToWatchFrame? {
        guard !toWatchFrames.isEmpty else { return nil }
        var chosen = toWatchFrames[0]
        for frame in toWatchFrames where frame.validFromMillis <= nowMillis {
            chosen = frame
        }
        return chosen
    }

    /// 仅当在途勾选与当前展示的 `(subjectId, episodeId)` 严格匹配时返回 `true`。
    public func isPending(subjectId: Int, episodeId: Int) -> Bool {
        pendingEpisodes.contains(WidgetPendingEpisode(subjectId: subjectId, episodeId: episodeId))
    }

    /// 仅当失败记录与当前展示的 `(subjectId, episodeId)` 严格匹配时返回，避免过时报错滞留。
    public func failure(for subjectId: Int, episodeId: Int) -> WidgetWriteFailure? {
        failures.first { $0.subjectId == subjectId && $0.episodeId == episodeId }
    }

    /// 对比除 `generatedAtMillis` 与当前首帧重建时刻之外的语义内容是否完全一致（决定是否需要写盘与 reload）。
    public func hasSameSemanticContent(as other: WidgetSnapshot) -> Bool {
        schemaVersion == other.schemaVersion
            && account == other.account
            && accent == other.accent
            && homeURL == other.homeURL
            && calendarURL == other.calendarURL
            && Self.hasSameToWatchFrames(toWatchFrames, other.toWatchFrames)
            && airingDays == other.airingDays
            && continueCandidates == other.continueCandidates
            && pendingEpisodes == other.pendingEpisodes
            && failures == other.failures
    }

    /// 比较仅影响「待看」小组件的语义内容是否变化，避免无关变更浪费 reload 预算。
    public func hasSameToWatchContent(as other: WidgetSnapshot) -> Bool {
        schemaVersion == other.schemaVersion
            && account == other.account
            && accent == other.accent
            && homeURL == other.homeURL
            && Self.hasSameToWatchFrames(toWatchFrames, other.toWatchFrames)
            && pendingEpisodes == other.pendingEpisodes
            && failures == other.failures
    }

    /// 比较仅影响「放送」小组件的语义内容是否变化。
    public func hasSameAiringContent(as other: WidgetSnapshot) -> Bool {
        schemaVersion == other.schemaVersion
            && account == other.account
            && accent == other.accent
            && calendarURL == other.calendarURL
            && airingDays == other.airingDays
    }

    /// 比较仅影响「继续看」小组件的语义内容是否变化。
    public func hasSameContinueContent(as other: WidgetSnapshot) -> Bool {
        schemaVersion == other.schemaVersion
            && account == other.account
            && accent == other.accent
            && homeURL == other.homeURL
            && Self.hasSameToWatchFrames(toWatchFrames, other.toWatchFrames)
            && continueCandidates == other.continueCandidates
            && pendingEpisodes == other.pendingEpisodes
            && failures == other.failures
    }

    /// 比较待看时间线帧序列：首帧仅比对展示载荷（剔除 `nowMillis` 重建时间戳），未来帧保留完整时间边界比对。
    private static func hasSameToWatchFrames(
        _ lhs: [WidgetToWatchFrame],
        _ rhs: [WidgetToWatchFrame]
    ) -> Bool {
        guard lhs.count == rhs.count else { return false }
        guard let lhsFirst = lhs.first, let rhsFirst = rhs.first else {
            return true
        }
        guard lhsFirst.hasSamePayload(as: rhsFirst) else { return false }
        return lhs.dropFirst().elementsEqual(rhs.dropFirst())
    }

    /// 计算发生变化、需要通知 `WidgetCenter.reloadTimelines(ofKind:)` 的 kind 列表。
    public func changedReloadKinds(comparedTo previous: WidgetSnapshot?) -> [String] {
        guard let previous else { return WidgetShared.allKinds }
        var kinds: [String] = []
        if !hasSameToWatchContent(as: previous) {
            kinds.append(WidgetShared.toWatchKind)
        }
        if !hasSameAiringContent(as: previous) {
            kinds.append(WidgetShared.airingKind)
        }
        if !hasSameContinueContent(as: previous) {
            kinds.append(WidgetShared.continueKind)
        }
        return kinds
    }

    /// 计算下一次独立小组件后台续期（`BGAppRefreshTask`）建议延迟秒数：
    /// 优先在最后一帧未来边界前 2 小时续期，无未来帧时默认 6 小时，并钳制在 1–18 小时之间。
    public func nextBackgroundRefreshDelaySeconds(nowMillis: Int64) -> TimeInterval {
        let minDelay: TimeInterval = 3600
        let defaultDelay: TimeInterval = 6 * 3600
        let leadBeforeLastFrame: TimeInterval = 2 * 3600
        let maxDelay: TimeInterval = 18 * 3600

        guard let lastFutureMillis = toWatchFrames
            .map(\.validFromMillis)
            .filter({ $0 > nowMillis })
            .max() else {
            return defaultDelay
        }
        let rawDelay = Double(lastFutureMillis - nowMillis) / 1000.0 - leadBeforeLastFrame
        return min(maxDelay, max(minDelay, rawDelay))
    }

    /// 返回将已导出缩略图与海报文件名原地回填至各帧与候选列表后的副本（避免重跑整轮帧构建）。
    public func applyingCoverFiles(
        thumbnails: [Int: String],
        posters: [Int: String]
    ) -> WidgetSnapshot {
        var copy = self
        for frameIndex in copy.toWatchFrames.indices {
            for itemIndex in copy.toWatchFrames[frameIndex].items.indices {
                let subjectId = copy.toWatchFrames[frameIndex].items[itemIndex].subjectId
                copy.toWatchFrames[frameIndex].items[itemIndex].coverFile = thumbnails[subjectId]
            }
        }
        for candidateIndex in copy.continueCandidates.indices {
            let subjectId = copy.continueCandidates[candidateIndex].subjectId
            copy.continueCandidates[candidateIndex].coverFile = posters[subjectId] ?? thumbnails[subjectId]
        }
        return copy
    }

    /// 返回追加写入中标记（绑定具体 `(subjectId, episodeId)` 并清除该条目既有失败项）的乐观快照副本，供勾选后立刻落盘呈现填满状态。
    public func markingPending(subjectId: Int, episodeId: Int) -> WidgetSnapshot {
        var copy = self
        let target = WidgetPendingEpisode(subjectId: subjectId, episodeId: episodeId)
        if !copy.pendingEpisodes.contains(target) {
            copy.pendingEpisodes.append(target)
            copy.pendingEpisodes.sort()
        }
        copy.failures.removeAll { $0.subjectId == subjectId }
        return copy
    }

    /// 返回当前快照引用的全部封面文件名集合，供主 App 写盘后清理孤立缩略图。
    public func referencedCoverFiles() -> Set<String> {
        var files = Set<String>()
        for frame in toWatchFrames {
            for item in frame.items {
                if let file = item.coverFile, !file.isEmpty {
                    files.insert(file)
                }
            }
        }
        for candidate in continueCandidates {
            if let file = candidate.coverFile, !file.isEmpty {
                files.insert(file)
            }
        }
        return files
    }
}

/// 快照读取结果：明确区分「尚未首次写入」「已合法解码」「损坏或版本不兼容」。
public enum WidgetSnapshotLoadResult: Sendable, Equatable {
    case loaded(WidgetSnapshot)
    case missing
    case unreadable
}

/// 跨进程快照 JSON 编解码器：固定开启 `.sortedKeys` 保证相同内容字节完全稳定。
public enum WidgetSnapshotCodec {
    public static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    public static func encode(_ snapshot: WidgetSnapshot) throws -> Data {
        try makeEncoder().encode(snapshot)
    }

    public static func decode(_ data: Data) -> WidgetSnapshotLoadResult {
        guard let snapshot = try? JSONDecoder().decode(WidgetSnapshot.self, from: data) else {
            return .unreadable
        }
        guard snapshot.schemaVersion == WidgetSnapshotSchema.currentVersion else {
            return .unreadable
        }
        return .loaded(snapshot)
    }

    public static func read(
        from widgetsDirectoryURL: URL?,
        fileManager: FileManager = .default
    ) -> WidgetSnapshotLoadResult {
        guard let widgetsDirectoryURL else {
            return .unreadable
        }
        let fileURL = widgetsDirectoryURL.appending(path: WidgetShared.snapshotFileName, directoryHint: .notDirectory)
        guard fileManager.fileExists(atPath: fileURL.path(percentEncoded: false)) else {
            return .missing
        }
        guard let data = try? Data(contentsOf: fileURL) else {
            return .unreadable
        }
        return decode(data)
    }

    /// 原子写盘并排除云备份；若磁盘上已有完全一致的字节则跳过写入并返回 `false`。
    @discardableResult
    public static func writeIfChanged(
        _ snapshot: WidgetSnapshot,
        to widgetsDirectoryURL: URL,
        fileManager: FileManager = .default
    ) throws -> Bool {
        if !fileManager.fileExists(atPath: widgetsDirectoryURL.path(percentEncoded: false)) {
            try fileManager.createDirectory(at: widgetsDirectoryURL, withIntermediateDirectories: true)
            var dirValues = URLResourceValues()
            dirValues.isExcludedFromBackup = true
            var mutableDir = widgetsDirectoryURL
            try? mutableDir.setResourceValues(dirValues)
        }
        let encoded = try encode(snapshot)
        let fileURL = widgetsDirectoryURL.appending(path: WidgetShared.snapshotFileName, directoryHint: .notDirectory)
        if let existing = try? Data(contentsOf: fileURL), existing == encoded {
            return false
        }
        try encoded.write(to: fileURL, options: [.atomic])
        var fileValues = URLResourceValues()
        fileValues.isExcludedFromBackup = true
        var mutableFile = fileURL
        try? mutableFile.setResourceValues(fileValues)
        return true
    }
}

/// 勾选意图的纯逻辑决策，独立于系统 `AppIntent` 外壳以供确定性单元测试。
public enum WidgetMarkWatchedDecision: Sendable, Equatable {
    case rebuildOnly
    case advance(subjectId: Int, episodeId: Int, session: AccountSession)
}

/// 勾选意图提交后的纯结果归类。
public enum WidgetMarkWatchedOutcome: Sendable, Equatable {
    case succeeded
    case staleTargetIgnored
    case failed(WidgetWriteFailure)
}

public enum WidgetMarkWatchedPlanner {
    /// 入口校验：仅当当前已登录账号与快照参数里的 `userId` 一致、且目标 ID 有效时放行写入；
    /// 换号或登出后绝不跨号写入，仅静默触发快照重建。
    public static func decide(
        requestedSubjectId: Int,
        requestedEpisodeId: Int,
        requestedUserId: Int,
        currentSession: AccountSession
    ) -> WidgetMarkWatchedDecision {
        guard requestedSubjectId > 0,
              requestedEpisodeId > 0,
              currentSession.isAuthenticated,
              let currentUserId = currentSession.userId,
              currentUserId == requestedUserId else {
            return .rebuildOnly
        }
        return .advance(
            subjectId: requestedSubjectId,
            episodeId: requestedEpisodeId,
            session: currentSession
        )
    }

    /// 汇总一次 `advanceResolvedAndWait` 执行后的纯结果：
    /// - 目标解析为 `nil`（小组件过时）归类为 `.staleTargetIgnored`，不写入失败表；
    /// - 写回期间捕获到同条目错误归类为 `.failed`，落入失败表供重试。
    public static func settle(
        subjectId: Int,
        episodeId: Int,
        dispatched: Bool,
        capturedFailure: Failure?,
        nowMillis: Int64
    ) -> WidgetMarkWatchedOutcome {
        if let capturedFailure {
            return .failed(
                WidgetWriteFailure(
                    subjectId: subjectId,
                    episodeId: episodeId,
                    kind: WidgetWriteFailureKind.from(capturedFailure),
                    recordedAtMillis: nowMillis
                )
            )
        }
        if !dispatched {
            return .staleTargetIgnored
        }
        return .succeeded
    }

    /// 过滤并合并失败表：移除所有已不再匹配当前待看/继续看「下一话」的过时失败记录。
    public static func pruneStaleFailures(
        _ failures: [WidgetWriteFailure],
        activeNextEpisodeBySubject: [Int: Int]
    ) -> [WidgetWriteFailure] {
        var latestBySubject: [Int: WidgetWriteFailure] = [:]
        for failure in failures {
            guard activeNextEpisodeBySubject[failure.subjectId] == failure.episodeId else {
                continue
            }
            if let existing = latestBySubject[failure.subjectId],
               existing.recordedAtMillis > failure.recordedAtMillis {
                continue
            }
            latestBySubject[failure.subjectId] = failure
        }
        return latestBySubject.values.sorted { lhs, rhs in
            lhs.subjectId < rhs.subjectId
        }
    }
}
