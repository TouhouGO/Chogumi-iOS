import ChogumiModel
import Foundation

// MARK: - 星期选择状态机（默认锁定首次进入时的 04:00 放送日星期，刷新不重置）

/// 每日放送页的星期选择纯值状态（`1 = 周一 ... 7 = 周日`）：
/// - 首次进入按 `airingNow(atMillis:)`（UTC+4，北京时间 `04:00` 切日）锁定当天星期；
/// - 用户手动切换后在下拉刷新、后台静默更新与跨 `04:00` 切日期间始终保持用户所选星期。
public struct CalendarWeekdaySelection: Sendable, Equatable, Hashable {
    public static let weekdays: [Int] = Array(1...7)

    public private(set) var selectedWeekday: Int?

    public init(initialWeekday: Int? = nil) {
        if let initialWeekday, (1...7).contains(initialWeekday) {
            self.selectedWeekday = initialWeekday
        } else {
            self.selectedWeekday = nil
        }
    }

    /// 首次进入时按放送日口径解析默认星期；已解析或已手动选择时原样保留。
    @discardableResult
    public mutating func resolveInitialIfNeeded(atMillis nowMillis: Int64) -> Int {
        if let existing = selectedWeekday {
            return existing
        }
        let resolved = Self.clampedWeekday(airingNow(atMillis: nowMillis).weekday)
        selectedWeekday = resolved
        return resolved
    }

    /// 用户主动切换星期（非法值静默忽略）。
    public mutating func select(_ weekday: Int) {
        guard (1...7).contains(weekday) else { return }
        selectedWeekday = weekday
    }

    /// 读取当前有效选中星期（尚未落定时按给定 `nowMillis` 即时推导）。
    public func effectiveWeekday(atMillis nowMillis: Int64) -> Int {
        selectedWeekday ?? Self.clampedWeekday(airingNow(atMillis: nowMillis).weekday)
    }

    public static func clampedWeekday(_ weekday: Int) -> Int {
        min(max(weekday, 1), 7)
    }
}

// MARK: - 顶部 7 日吸顶条展示模型

/// 顶部七天切换条单项展示模型（`周一`..`周日` + `MM/dd` + 今日圆点）。
public struct CalendarDayTabItem: Identifiable, Sendable, Equatable, Hashable {
    public var id: Int { weekday }
    public let weekday: Int
    public let weekdayLabel: String
    public let date: BangumiSite.CalendarDay
    public let dateText: String
    public let isToday: Bool
    public let isSelected: Bool
    public let accessibilityLabel: String

    public init(
        weekday: Int,
        weekdayLabel: String,
        date: BangumiSite.CalendarDay,
        dateText: String,
        isToday: Bool,
        isSelected: Bool,
        accessibilityLabel: String
    ) {
        self.weekday = weekday
        self.weekdayLabel = weekdayLabel
        self.date = date
        self.dateText = dateText
        self.isToday = isToday
        self.isSelected = isSelected
        self.accessibilityLabel = accessibilityLabel
    }
}

// MARK: - 「我在追」置顶区与「全天时刻轴」展示模型

/// 「我在追」条目的语义状态胶囊类型。
public enum CalendarFollowingPillKind: Sendable, Equatable, Hashable {
    /// 当日已过播出时刻或存在历史未看正片。
    case airedToWatch
    /// 今日放送但尚未到达播出时刻。
    case airingTonight
    /// 今日播出集数已标为看过且无积压。
    case caughtUp
    /// 未来放送日（或已追平等待下一话播出）。
    case upcoming

    public var displayLabel: String {
        switch self {
        case .airedToWatch:
            "已播待看"
        case .airingTonight:
            "今晚待播"
        case .caughtUp:
            "今日已看"
        case .upcoming:
            "待播"
        }
    }
}

/// 置顶「我在追」单条展示投影。
public struct CalendarFollowingItemPresentation: Identifiable, Sendable, Equatable, Hashable {
    public var id: Int { subject.id }
    public let subject: SubjectBo
    public let title: String
    public let timeText: String
    public let hasKnownTime: Bool
    public let metaParts: [String]
    public let ratingText: String?
    public let pill: CalendarFollowingPillKind
    public let currentCollectionType: CollectionType
    public let accessibilitySummary: String

    public init(
        subject: SubjectBo,
        title: String,
        timeText: String,
        hasKnownTime: Bool,
        metaParts: [String],
        ratingText: String?,
        pill: CalendarFollowingPillKind,
        currentCollectionType: CollectionType = .doing,
        accessibilitySummary: String
    ) {
        self.subject = subject
        self.title = title
        self.timeText = timeText
        self.hasKnownTime = hasKnownTime
        self.metaParts = metaParts
        self.ratingText = ratingText
        self.pill = pill
        self.currentCollectionType = currentCollectionType
        self.accessibilitySummary = accessibilitySummary
    }
}

/// 全天时刻轴左侧时刻文字的语义色调。
public enum CalendarSlotTimeTone: Sendable, Equatable, Hashable {
    /// 非今日常规时刻。
    case regular
    /// 今日已过时刻。
    case past
    /// 今日紧接「现在」指示线之后的首个待播时刻。
    case nextUpcoming
    /// 时刻未知（`"--:--"`）。
    case unknown
}

/// 全天时刻轴单张作品卡展示投影。
public struct CalendarTimelineCardPresentation: Identifiable, Sendable, Equatable, Hashable {
    public var id: Int { subject.id }
    public let subject: SubjectBo
    public let title: String
    /// 所属放送时刻文本（已知为 `"HH:mm"` 如 `"09:30"` / `"24:30"`，未知为 `"--:--"`）。
    public let timeText: String
    /// 是否在左侧时刻列绘制时刻文字（同一时刻组仅首行绘制，避免重复堆砌）。
    public let showsTimeLabel: Bool
    /// 是否与上一条共享同一时刻槽位（控制组内紧凑间距）。
    public let isContinuationInSlot: Bool
    public let timeTone: CalendarSlotTimeTone
    /// `MetaText` 主体片段（集数/进度、在看人数，零中点、零千分位逗号）。
    public let primaryMetaParts: [String]
    /// 门控后的公共评分文案（如 `"★ 8.8"`；`publicRatings == false` 或无分时为 `nil`）。
    public let ratingText: String?
    /// 当前用户的有效收藏状态（合并待提交长按标记与本地收藏缓存）。
    public let currentCollectionType: CollectionType?
    /// 是否处于在追状态（`.doing`），用于高亮显示 `"在追"` 强调标签。
    public var isFollowing: Bool {
        currentCollectionType == .doing
    }
    /// 卡片元信息尾部的收藏状态标签（`.doing` 显示 `"在追"`，其余已收藏状态按条目动词派生如 `"想看"` / `"看过"`）。
    public let collectionBadgeText: String?
    /// 在看人数原始计数值（供高密度海报底栏紧凑格式化复用）。
    public let watchers: Int
    /// 是否有待提交的 4 秒可撤销标记。
    public let hasPendingMark: Bool
    public let accessibilitySummary: String

    public init(
        subject: SubjectBo,
        title: String,
        timeText: String,
        showsTimeLabel: Bool,
        isContinuationInSlot: Bool,
        timeTone: CalendarSlotTimeTone,
        primaryMetaParts: [String],
        ratingText: String?,
        currentCollectionType: CollectionType?,
        collectionBadgeText: String?,
        watchers: Int = 0,
        hasPendingMark: Bool,
        accessibilitySummary: String
    ) {
        self.subject = subject
        self.title = title
        self.timeText = timeText
        self.showsTimeLabel = showsTimeLabel
        self.isContinuationInSlot = isContinuationInSlot
        self.timeTone = timeTone
        self.primaryMetaParts = primaryMetaParts
        self.ratingText = ratingText
        self.currentCollectionType = currentCollectionType
        self.collectionBadgeText = collectionBadgeText
        self.watchers = max(0, watchers)
        self.hasPendingMark = hasPendingMark
        self.accessibilitySummary = accessibilitySummary
    }
}

/// 全天时刻轴渲染序列节点：将定时槽位、实时 `"现在 HH:mm"` 指示线与未知时刻条目收口为单一有序列表。
public enum CalendarTimelineNode: Identifiable, Sendable, Equatable, Hashable {
    case nowIndicator(timeText: String, label: String)
    case unknownSectionHeader(countText: String)
    case entry(CalendarTimelineCardPresentation)

    public var id: String {
        switch self {
        case .nowIndicator:
            "calendar_now_indicator"
        case .unknownSectionHeader:
            "calendar_unknown_header"
        case .entry(let card):
            "calendar_entry_\(String(card.id))"
        }
    }
}

/// 单日完整展示投影（供 `CalendarScreen` 与 `CalendarSectionsView` 直接消费）。
public struct CalendarDayPresentation: Sendable, Equatable, Hashable {
    public let weekday: Int
    public let weekdayLabel: String
    public let date: BangumiSite.CalendarDay
    public let isToday: Bool
    public let followingCountText: String
    public let following: [CalendarFollowingItemPresentation]
    public let timelineCountText: String
    public let timelineNodes: [CalendarTimelineNode]

    public var isEmpty: Bool {
        following.isEmpty && !timelineNodes.contains { node in
            if case .entry = node { return true }
            return false
        }
    }

    public init(
        weekday: Int,
        weekdayLabel: String,
        date: BangumiSite.CalendarDay,
        isToday: Bool,
        followingCountText: String,
        following: [CalendarFollowingItemPresentation],
        timelineCountText: String,
        timelineNodes: [CalendarTimelineNode]
    ) {
        self.weekday = weekday
        self.weekdayLabel = weekdayLabel
        self.date = date
        self.isToday = isToday
        self.followingCountText = followingCountText
        self.following = following
        self.timelineCountText = timelineCountText
        self.timelineNodes = timelineNodes
    }
}

/// 每日放送视图模式：单日 3 列高密度海报墙与七日多列横向排期表。
public enum CalendarDisplayMode: String, CaseIterable, Sendable, Equatable, Hashable {
    case dayGrid
    case weekBoard

    /// 顶栏切换按钮对应的已核实 SF Symbol（显示「将要切换到的目标模式」图标）。
    public var toggleTargetSymbolName: String {
        switch self {
        case .dayGrid: "square.grid.3x3"
        case .weekBoard: "square.grid.2x2"
        }
    }

    public var toggleAccessibilityLabel: String {
        switch self {
        case .dayGrid: "切换到七日多列表"
        case .weekBoard: "切换到单日海报墙"
        }
    }
}

/// 单日海报墙分区投影：将有序 `CalendarTimelineNode` 拆分为「已播 / 实时现在线 / 待播 / 时刻待定」四段，
/// 供 3 列海报网格在今日准确插入横向「现在 HH:mm」分界线并支持「只看我在追」筛选。
public struct CalendarDayGridPartition: Sendable, Equatable, Hashable {
    public struct NowIndicator: Sendable, Equatable, Hashable {
        public let timeText: String
        public let label: String

        public init(timeText: String, label: String) {
            self.timeText = timeText
            self.label = label
        }
    }

    public let aired: [CalendarTimelineCardPresentation]
    public let nowIndicator: NowIndicator?
    public let upcoming: [CalendarTimelineCardPresentation]
    public let unknown: [CalendarTimelineCardPresentation]

    public var totalVisibleCount: Int {
        aired.count + upcoming.count + unknown.count
    }

    public var isEmpty: Bool {
        totalVisibleCount == 0
    }

    public init(
        aired: [CalendarTimelineCardPresentation],
        nowIndicator: NowIndicator?,
        upcoming: [CalendarTimelineCardPresentation],
        unknown: [CalendarTimelineCardPresentation]
    ) {
        self.aired = aired
        self.nowIndicator = nowIndicator
        self.upcoming = upcoming
        self.unknown = unknown
    }
}

/// 七日多列横向排期表的单列展示投影。
public struct CalendarWeekColumnPresentation: Identifiable, Sendable, Equatable, Hashable {
    public var id: Int { weekday }
    public let weekday: Int
    public let fullLabel: String
    public let englishCode: String
    public let dateText: String
    public let isToday: Bool
    public let isSelected: Bool
    public let countText: String
    public let entries: [CalendarTimelineCardPresentation]

    public init(
        weekday: Int,
        fullLabel: String,
        englishCode: String,
        dateText: String,
        isToday: Bool,
        isSelected: Bool,
        countText: String,
        entries: [CalendarTimelineCardPresentation]
    ) {
        self.weekday = weekday
        self.fullLabel = fullLabel
        self.englishCode = englishCode
        self.dateText = dateText
        self.isToday = isToday
        self.isSelected = isSelected
        self.countText = countText
        self.entries = entries
    }
}

// MARK: - 纯推导与格式化入口（零隐式墙钟、零中点、零千分位逗号）

public enum CalendarPresentation {
    public static let unknownTimePlaceholder = "--:--"
    public static let rolloverCaption = "04:00 切日"

    /// 格式化放送时刻：已知时刻输出两位补零小时与分钟（如 `"09:30"`、`"23:26"`、`"24:30"`），未知输出 `"--:--"`。
    public static func formatAiringTime(_ minute: AiringMinute?) -> String {
        guard let minute else { return unknownTimePlaceholder }
        return "\(twoDigits(minute.hour)):\(twoDigits(minute.minute))"
    }

    /// 格式化实时「现在」指针线文案（如 `"现在 22:15"`、`"现在 24:30"`）。
    public static func nowLineLabel(now: AiringMinute) -> String {
        "现在 \(formatAiringTime(now))"
    }

    /// 格式化 7 日条的短日期文本（`"MM/dd"`，如 `"11/27"`、`"01/05"`）。
    public static func formatStripMonthDay(_ day: BangumiSite.CalendarDay) -> String {
        "\(twoDigits(day.month))/\(twoDigits(day.day))"
    }

    /// 格式化公共评分文案：`showPublicRatings == true` 且 `score > 0` 时返回 `"★ X.X"`，否则返回 `nil`。
    public static func formatPublicRating(score: Double, showPublicRatings: Bool) -> String? {
        guard showPublicRatings, score.isFinite, score > 0 else { return nil }
        let roundedTenths = Int((score * 10.0).rounded())
        guard roundedTenths > 0 else { return nil }
        return "★ \(String(roundedTenths / 10)).\(String(roundedTenths % 10))"
    }

    /// 格式化在看人数文案（`<= 0` 时返回 `nil`）。
    public static func formatWatchers(_ watchers: Int) -> String? {
        guard watchers > 0 else { return nil }
        return "\(formatAbbreviatedCount(watchers, languageCode: "zh")) 人在看"
    }

    /// 高密度海报瓦片底栏使用的紧凑在看人数（无千分位逗号、无中点，如 `"1.9W"` / `"420"`）。
    public static func formatCompactWatchers(_ watchers: Int) -> String? {
        guard watchers > 0 else { return nil }
        return formatAbbreviatedCount(watchers, languageCode: "zh")
    }

    /// 紧凑七日条使用的单字汉字星期（`1 = 一 ... 7 = 日`）。
    public static func weekdayShortKanji(_ weekday: Int) -> String {
        switch CalendarWeekdaySelection.clampedWeekday(weekday) {
        case 1: "一"
        case 2: "二"
        case 3: "三"
        case 4: "四"
        case 5: "五"
        case 6: "六"
        default: "日"
        }
    }

    /// 单日抬头与七日列头使用的完整中文星期（`星期一`..`星期日`）。
    public static func weekdayFullLabel(_ weekday: Int) -> String {
        "星期\(weekdayShortKanji(weekday))"
    }

    /// 经典 Bangumi 日历基因英文星期简码（`MON`..`SUN`）。
    public static func weekdayEnglishCode(_ weekday: Int) -> String {
        switch CalendarWeekdaySelection.clampedWeekday(weekday) {
        case 1: "MON"
        case 2: "TUE"
        case 3: "WED"
        case 4: "THU"
        case 5: "FRI"
        case 6: "SAT"
        default: "SUN"
        }
    }

    /// 紧凑七日条使用的两位数日期日号（`"01"`..`"31"`）。
    public static func formatStripDayNumber(_ day: BangumiSite.CalendarDay) -> String {
        twoDigits(day.day)
    }

    /// 为紧凑单排「我在追」迷你卡剥离冗余状态动词前缀（如 `"看过 9/24"` -> `"9/24"`），避免窄宽下截断省略。
    public static func compactFollowingProgressText(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        for prefix in ["看过 ", "读过 ", "听过 ", "玩过 ", "看到 ", "读到 "] where trimmed.hasPrefix(prefix) {
            let stripped = String(trimmed.dropFirst(prefix.count))
            if !stripped.isEmpty {
                return stripped
            }
        }
        return trimmed
    }

    /// 将单日时间线节点切分为 3 列高密度海报墙所需的「已播 / 现在线 / 待播 / 时刻待定」四段，支持「只看我在追」筛选。
    public static func partitionDayForGrid(
        _ day: CalendarDayPresentation,
        onlyFollowing: Bool = false
    ) -> CalendarDayGridPartition {
        var aired: [CalendarTimelineCardPresentation] = []
        var upcoming: [CalendarTimelineCardPresentation] = []
        var unknown: [CalendarTimelineCardPresentation] = []
        var nowIndicator: CalendarDayGridPartition.NowIndicator?
        var seenNow = false
        var seenUnknownHeader = false

        for node in day.timelineNodes {
            switch node {
            case .nowIndicator(let timeText, let label):
                nowIndicator = CalendarDayGridPartition.NowIndicator(timeText: timeText, label: label)
                seenNow = true

            case .unknownSectionHeader:
                seenUnknownHeader = true

            case .entry(let card):
                if onlyFollowing && !card.isFollowing {
                    continue
                }
                if seenUnknownHeader || card.timeTone == .unknown {
                    unknown.append(card)
                } else if day.isToday && !seenNow && card.timeTone == .past {
                    aired.append(card)
                } else {
                    upcoming.append(card)
                }
            }
        }

        if onlyFollowing && aired.isEmpty && upcoming.isEmpty {
            nowIndicator = nil
        }

        return CalendarDayGridPartition(
            aired: aired,
            nowIndicator: nowIndicator,
            upcoming: upcoming,
            unknown: unknown
        )
    }

    /// 为七日多列横向排期表投影全部 7 天（`1...7`）列数据。
    public static func makeWeekBoard(
        week: [Int: CalendarDaySections],
        selectedWeekday: Int,
        nowMillis: Int64,
        progressCounts: [Int: ProgressCount] = [:],
        episodesBySubject: [Int: [EpisodeBo]] = [:],
        watchStatesBySubject: [Int: [Int: EpisodeStatus]] = [:],
        collectionMarks: CollectionMarks = CollectionMarks(),
        followedSubjectIds: Set<Int> = [],
        showPublicRatings: Bool = true,
        onlyFollowing: Bool = false
    ) -> [CalendarWeekColumnPresentation] {
        let clampedSelected = CalendarWeekdaySelection.clampedWeekday(selectedWeekday)

        return CalendarWeekdaySelection.weekdays.map { weekday in
            let sections = week[weekday] ?? .empty
            let dayPresentation = makeDayPresentation(
                weekday: weekday,
                sections: sections,
                nowMillis: nowMillis,
                progressCounts: progressCounts,
                episodesBySubject: episodesBySubject,
                watchStatesBySubject: watchStatesBySubject,
                collectionMarks: collectionMarks,
                followedSubjectIds: followedSubjectIds,
                showPublicRatings: showPublicRatings
            )
            let entries = dayPresentation.timelineNodes.compactMap { node -> CalendarTimelineCardPresentation? in
                guard case .entry(let card) = node else { return nil }
                if onlyFollowing && !card.isFollowing {
                    return nil
                }
                return card
            }
            return CalendarWeekColumnPresentation(
                weekday: weekday,
                fullLabel: weekdayFullLabel(weekday),
                englishCode: weekdayEnglishCode(weekday),
                dateText: formatStripMonthDay(dayPresentation.date),
                isToday: dayPresentation.isToday,
                isSelected: weekday == clampedSelected,
                countText: "\(String(entries.count)) 部",
                entries: entries
            )
        }
    }

    /// 生成顶部七天切换条（`周一`..`周日`），日期对齐 `airingDate(atMillis:)` 所在 ISO 自然周，圆点标记放送日「今天」。
    public static func makeDayStrip(
        nowMillis: Int64,
        selectedWeekday: Int
    ) -> [CalendarDayTabItem] {
        let broadcastToday = airingDate(atMillis: nowMillis)
        let clampedSelected = CalendarWeekdaySelection.clampedWeekday(selectedWeekday)

        return CalendarWeekdaySelection.weekdays.map { weekday in
            let dayOffset = weekday - broadcastToday.isoWeekday
            let itemDate = broadcastToday.addingDays(dayOffset)
            let label = EpisodeDisplayText.weekdayLabel(weekday)
            let shortDate = formatStripMonthDay(itemDate)
            let isToday = weekday == broadcastToday.isoWeekday
            let isSelected = weekday == clampedSelected

            var a11yParts = [label, "\(String(itemDate.month)) 月 \(String(itemDate.day)) 日"]
            if isToday {
                a11yParts.append("今天")
            }
            return CalendarDayTabItem(
                weekday: weekday,
                weekdayLabel: label,
                date: itemDate,
                dateText: shortDate,
                isToday: isToday,
                isSelected: isSelected,
                accessibilityLabel: a11yParts.joined(separator: "，")
            )
        }
    }

    /// 将本地收藏列表叠加 `CollectionMarks`（含 4 秒可撤销待提交窗口与在途提交），
    /// 使长按海报切换「在看 / 搁置 / 看过」立即同步反映在置顶「我在追」与整周分组上。
    public static func effectiveCollections(
        localCollections: [UserCollectionBo],
        calendar: [Int: [CalendarItemBo]],
        collectionMarks: CollectionMarks
    ) -> [UserCollectionBo] {
        var calendarSubjects: [Int: SubjectBo] = [:]
        for items in calendar.values {
            for item in items where calendarSubjects[item.subject.id] == nil {
                calendarSubjects[item.subject.id] = item.subject
            }
        }

        var byId: [Int: UserCollectionBo] = [:]
        byId.reserveCapacity(localCollections.count + 4)
        for item in localCollections where byId[item.subjectId] == nil {
            let overrideType = resolvedCollectionType(
                for: item.subjectId,
                marks: collectionMarks,
                fallback: item.type
            ) ?? item.type
            let hydratedSubject = item.subject ?? calendarSubjects[item.subjectId]
            byId[item.subjectId] = UserCollectionBo(
                subjectId: item.subjectId,
                subjectType: item.subjectType.concreteOrNil ?? hydratedSubject?.type ?? .anime,
                type: overrideType,
                rate: item.rate,
                tags: item.tags,
                epStatus: item.epStatus,
                volStatus: item.volStatus,
                comment: item.comment,
                isPrivate: item.isPrivate,
                updatedAtMillis: item.updatedAtMillis,
                subject: hydratedSubject,
                rawSubjectType: item.rawSubjectType,
                rawType: overrideType.rawValue
            )
        }

        // 若用户在当前页通过长按首次将某部未收藏放送番剧标为「在看」（尚在 4s 窗口内未落库），即时补入合成项。
        var effectiveTypes = collectionMarks.types
        if let pending = collectionMarks.pending {
            effectiveTypes[pending.subjectId] = pending.type
        }
        for (subjectId, markType) in effectiveTypes where markType == .doing && byId[subjectId] == nil {
            guard let subject = calendarSubjects[subjectId] else { continue }
            byId[subjectId] = UserCollectionBo(
                subjectId: subjectId,
                subjectType: subject.type,
                type: .doing,
                subject: subject
            )
        }

        return byId.values.sorted { lhs, rhs in
            if lhs.updatedAtMillis != rhs.updatedAtMillis {
                return lhs.updatedAtMillis > rhs.updatedAtMillis
            }
            return lhs.subjectId < rhs.subjectId
        }
    }

    /// 过滤仅保留非空章节缓存映射：无本地章节的条目必须保持 `nil`（而非空数组 `[]`），
    /// 以便 `followedAiringDate` 在无本地章节时正确回落至放送表星期。
    public static func nonEmptyEpisodesMap(_ episodesBySubject: [Int: [EpisodeBo]]) -> [Int: [EpisodeBo]] {
        var filtered: [Int: [EpisodeBo]] = [:]
        filtered.reserveCapacity(episodesBySubject.count)
        for (subjectId, episodes) in episodesBySubject where !episodes.isEmpty {
            filtered[subjectId] = episodes
        }
        return filtered
    }

    /// 单一真源整周推导：组合 `followedWorks` 与 `calendarWeek` 生成 `1...7` 每日分组，并为在追作品计算 `ProgressCount`。
    public static func buildWeek(
        rawCalendar: [Int: [CalendarItemBo]],
        localCollections: [UserCollectionBo],
        airingEpisodesBySubject: [Int: [EpisodeBo]],
        fullEpisodesBySubject: [Int: [EpisodeBo]],
        watchStatesBySubject: [Int: [Int: EpisodeStatus]],
        broadcastStarts: [Int: Int64],
        collectionMarks: CollectionMarks,
        nowMillis: Int64
    ) -> (week: [Int: CalendarDaySections], progressCounts: [Int: ProgressCount]) {
        let broadcastToday = airingDate(atMillis: nowMillis)
        let mergedCollections = effectiveCollections(
            localCollections: localCollections,
            calendar: rawCalendar,
            collectionMarks: collectionMarks
        )

        var mergedAiringEpisodes = nonEmptyEpisodesMap(airingEpisodesBySubject)
        for (subjectId, fullEps) in fullEpisodesBySubject where !fullEps.isEmpty {
            if let existing = mergedAiringEpisodes[subjectId] {
                mergedAiringEpisodes[subjectId] = mergeEpisodeLists(primary: fullEps, secondary: existing)
            } else {
                mergedAiringEpisodes[subjectId] = fullEps
            }
        }

        let followed = followedWorks(
            collections: mergedCollections,
            calendar: rawCalendar,
            airingEpisodes: mergedAiringEpisodes
        )
        let week = calendarWeek(
            calendar: rawCalendar,
            followed: followed,
            today: broadcastToday,
            broadcastStarts: broadcastStarts
        )

        var calendarSubjects: [Int: SubjectBo] = [:]
        for items in rawCalendar.values {
            for item in items where calendarSubjects[item.subject.id] == nil {
                calendarSubjects[item.subject.id] = item.subject
            }
        }

        var progressCounts: [Int: ProgressCount] = [:]
        for collection in mergedCollections where collection.type == .doing {
            let subjectId = collection.subjectId
            let calendarSubject = calendarSubjects[subjectId]
            let fullEps = fullEpisodesBySubject[subjectId].flatMap { $0.isEmpty ? nil : $0 }
            let eps = fullEps ?? mergedAiringEpisodes[subjectId]
            let states = eps != nil ? watchStatesBySubject[subjectId] : nil
            let fallbackTotalEps = calendarSubject?.eps
                ?? collection.subject?.eps
                ?? fullEps.map { EpisodeTracking.mainEpisodes($0).count }
                ?? 0
            progressCounts[subjectId] = EpisodeTracking.progressCount(
                subjectType: collection.subjectType,
                episodes: eps,
                watchStates: states,
                epStatus: collection.epStatus,
                volStatus: collection.volStatus,
                totalEps: fallbackTotalEps,
                totalVols: calendarSubject?.volumes ?? collection.subject?.volumes ?? 0,
                collectionType: collection.type,
                // 每日放送页不阻塞等待逐集历史，本地逐集基线未就绪时回退收藏记录 epStatus 计数。
                loadFailed: true
            )
        }

        return (week: week, progressCounts: progressCounts)
    }

    /// 推导「我在追」单条的语义状态胶囊（精确结合 `04:00` 放送日与当日实时播出分钟比较）。
    public static func resolveFollowingPill(
        entry: CalendarEntry,
        selectedWeekday: Int,
        nowMillis: Int64,
        episodes: [EpisodeBo]?,
        watchStates: [Int: EpisodeStatus]?,
        knownWatchedCount: Int? = nil
    ) -> CalendarFollowingPillKind {
        let now = airingNow(atMillis: nowMillis)
        let broadcastToday = airingDate(atMillis: nowMillis)
        let clampedSelected = CalendarWeekdaySelection.clampedWeekday(selectedWeekday)
        let isTodaySelected = clampedSelected == now.weekday

        let mains = episodes.map(EpisodeTracking.mainEpisodes) ?? []

        if let states = watchStates {
            if isTodaySelected {
                let priorBacklog = mains.isEmpty
                    ? 0
                    : EpisodeTracking.airedUnwatchedCount(
                        episodes: mains,
                        watchStates: states,
                        today: broadcastToday.addingDays(-1)
                    )
                let todayEpisodes = mains.filter { EpisodeTracking.airdate(of: $0) == broadcastToday }
                let hasWatchedTodayEpisode = !todayEpisodes.isEmpty
                    && todayEpisodes.allSatisfy { states[$0.id] == .done }

                if hasWatchedTodayEpisode && priorBacklog == 0 {
                    return .caughtUp
                }
                let hasTimePassed = entry.airing.map { $0 <= now.minute } ?? false
                if hasTimePassed || priorBacklog > 0 {
                    return .airedToWatch
                }
                return .airingTonight
            }

            if !mains.isEmpty {
                let totalUnwatched = EpisodeTracking.airedUnwatchedCount(
                    episodes: mains,
                    watchStates: states,
                    today: broadcastToday
                )
                return totalUnwatched > 0 ? .airedToWatch : .upcoming
            }

            return clampedSelected < now.weekday ? .airedToWatch : .upcoming
        }

        let watchedCount = max(0, knownWatchedCount ?? 0)
        if !mains.isEmpty {
            let yesterday = broadcastToday.addingDays(-1)
            let airedPrior = mains.count { EpisodeTracking.airState(of: $0, today: yesterday) == .aired }
            let airedThroughToday = mains.count { EpisodeTracking.airState(of: $0, today: broadcastToday) == .aired }

            if isTodaySelected {
                let hasTodayEpisode = airedThroughToday > airedPrior
                if hasTodayEpisode && watchedCount >= airedThroughToday {
                    return .caughtUp
                }
                let priorBacklog = max(0, airedPrior - watchedCount)
                let hasTimePassed = entry.airing.map { $0 <= now.minute } ?? false
                if hasTimePassed || priorBacklog > 0 {
                    return .airedToWatch
                }
                return .airingTonight
            }

            let totalUnwatched = max(0, airedThroughToday - watchedCount)
            return totalUnwatched > 0 ? .airedToWatch : .upcoming
        }

        if isTodaySelected {
            let hasTimePassed = entry.airing.map { $0 <= now.minute } ?? false
            return hasTimePassed ? .airedToWatch : .airingTonight
        }
        return clampedSelected < now.weekday ? .airedToWatch : .upcoming
    }

    /// 构造选定星期的完整单日展示投影（置顶「我在追」+ 含实时「现在 HH:mm」指针的全天时刻轴）。
    public static func makeDayPresentation(
        weekday: Int,
        sections: CalendarDaySections,
        nowMillis: Int64,
        progressCounts: [Int: ProgressCount] = [:],
        episodesBySubject: [Int: [EpisodeBo]] = [:],
        watchStatesBySubject: [Int: [Int: EpisodeStatus]] = [:],
        collectionMarks: CollectionMarks = CollectionMarks(),
        followedSubjectIds: Set<Int> = [],
        showPublicRatings: Bool = true
    ) -> CalendarDayPresentation {
        let clampedWeekday = CalendarWeekdaySelection.clampedWeekday(weekday)
        let now = airingNow(atMillis: nowMillis)
        let broadcastToday = airingDate(atMillis: nowMillis)
        let isToday = clampedWeekday == now.weekday
        let selectedDate = broadcastToday.addingDays(clampedWeekday - broadcastToday.isoWeekday)
        let weekdayLabel = EpisodeDisplayText.weekdayLabel(clampedWeekday)

        let effectiveFollowingIds = followedSubjectIds.union(sections.following.map(\.subject.id))

        let followingItems: [CalendarFollowingItemPresentation] = sections.following.map { entry in
            let subject = entry.subject
            let title = resolvedSubjectTitle(subject)
            let timeText = formatAiringTime(entry.airing)
            let episodes = episodesBySubject[subject.id]
            let watchStates = watchStatesBySubject[subject.id]
            let progressCount = progressCounts[subject.id] ?? .none
            let knownWatched: Int? = if case .known(let unit, let current, _) = progressCount, unit == nil {
                current
            } else {
                nil
            }
            let pill = resolveFollowingPill(
                entry: entry,
                selectedWeekday: clampedWeekday,
                nowMillis: nowMillis,
                episodes: episodes,
                watchStates: watchStates,
                knownWatchedCount: knownWatched
            )

            var metaParts: [String] = []
            if let epText = episodeTextForDay(
                subject: subject,
                targetDate: selectedDate,
                broadcastToday: broadcastToday,
                episodes: episodes,
                progressCount: progressCount,
                prefersProgressSummary: true
            ) {
                metaParts.append(epText)
            }
            if let watchersText = formatWatchers(entry.watchers) {
                metaParts.append(watchersText)
            }

            let ratingText = formatPublicRating(score: subject.ratingScore, showPublicRatings: showPublicRatings)
            let currentType = resolvedCollectionType(
                for: subject.id,
                marks: collectionMarks,
                fallback: .doing
            ) ?? .doing

            var a11yParts = [title, entry.airing != nil ? timeText : "时刻待定", pill.displayLabel]
            a11yParts.append(contentsOf: metaParts)
            if let ratingText {
                a11yParts.append(ratingText)
            }

            return CalendarFollowingItemPresentation(
                subject: subject,
                title: title,
                timeText: timeText,
                hasKnownTime: entry.airing != nil,
                metaParts: metaParts,
                ratingText: ratingText,
                pill: pill,
                currentCollectionType: currentType,
                accessibilitySummary: a11yParts.joined(separator: "，")
            )
        }

        var timelineNodes: [CalendarTimelineNode] = []
        let nowInsertionIndex: Int? = isToday ? nowLineIndex(in: sections.slots, now: now.minute) : nil

        for (slotIndex, slot) in sections.slots.enumerated() {
            if nowInsertionIndex == slotIndex {
                timelineNodes.append(
                    .nowIndicator(
                        timeText: formatAiringTime(now.minute),
                        label: nowLineLabel(now: now.minute)
                    )
                )
            }

            let tone: CalendarSlotTimeTone = if let nowInsertionIndex {
                if slotIndex < nowInsertionIndex {
                    .past
                } else if slotIndex == nowInsertionIndex {
                    .nextUpcoming
                } else {
                    .regular
                }
            } else {
                .regular
            }

            for (entryIndex, entry) in slot.entries.enumerated() {
                timelineNodes.append(
                    .entry(
                        makeTimelineCard(
                            entry: entry,
                            timeText: formatAiringTime(slot.minute),
                            showsTimeLabel: entryIndex == 0,
                            isContinuationInSlot: entryIndex > 0,
                            timeTone: tone,
                            selectedDate: selectedDate,
                            broadcastToday: broadcastToday,
                            progressCount: progressCounts[entry.subject.id] ?? .none,
                            episodes: episodesBySubject[entry.subject.id],
                            collectionMarks: collectionMarks,
                            isKnownFollowing: effectiveFollowingIds.contains(entry.subject.id),
                            showPublicRatings: showPublicRatings
                        )
                    )
                )
            }
        }

        if let nowInsertionIndex,
           nowInsertionIndex == sections.slots.count,
           !sections.slots.isEmpty {
            timelineNodes.append(
                .nowIndicator(
                    timeText: formatAiringTime(now.minute),
                    label: nowLineLabel(now: now.minute)
                )
            )
        }

        if !sections.unknown.isEmpty {
            if !sections.slots.isEmpty {
                timelineNodes.append(
                    .unknownSectionHeader(countText: "\(String(sections.unknown.count)) 部")
                )
            }
            for (entryIndex, entry) in sections.unknown.enumerated() {
                timelineNodes.append(
                    .entry(
                        makeTimelineCard(
                            entry: entry,
                            timeText: unknownTimePlaceholder,
                            showsTimeLabel: entryIndex == 0,
                            isContinuationInSlot: entryIndex > 0,
                            timeTone: .unknown,
                            selectedDate: selectedDate,
                            broadcastToday: broadcastToday,
                            progressCount: progressCounts[entry.subject.id] ?? .none,
                            episodes: episodesBySubject[entry.subject.id],
                            collectionMarks: collectionMarks,
                            isKnownFollowing: effectiveFollowingIds.contains(entry.subject.id),
                            showPublicRatings: showPublicRatings
                        )
                    )
                )
            }
        }

        let totalEntriesCount = sections.slots.reduce(0) { $0 + $1.entries.count } + sections.unknown.count
        return CalendarDayPresentation(
            weekday: clampedWeekday,
            weekdayLabel: weekdayLabel,
            date: selectedDate,
            isToday: isToday,
            followingCountText: "\(String(followingItems.count)) 部",
            following: followingItems,
            timelineCountText: "\(String(totalEntriesCount)) 部",
            timelineNodes: timelineNodes
        )
    }

    /// 推导每日放送整页 `PageState`（严格对齐全应用唯一状态机）。
    public static func resolveCalendarPageState(
        sessionState: SessionState,
        weekLoad: Load<[Int: CalendarDaySections]>,
        selectedWeekday: Int,
        nowMillis: Int64,
        progressCounts: [Int: ProgressCount] = [:],
        episodesBySubject: [Int: [EpisodeBo]] = [:],
        watchStatesBySubject: [Int: [Int: EpisodeStatus]] = [:],
        collectionMarks: CollectionMarks = CollectionMarks(),
        followedSubjectIds: Set<Int> = [],
        showPublicRatings: Bool = true,
        isRefreshing: Bool = false,
        hasGlobalSearchAction: Bool = true
    ) -> PageState<CalendarDayPresentation> {
        switch sessionState {
        case .initializing:
            return .initializing
        case .initializationError:
            return resolvePageFailure(from: .storage)
        case .authenticated, .unauthenticated:
            break
        }

        switch weekLoad {
        case .pending:
            return .loading
        case .failed(let failure):
            return resolvePageFailure(from: failure)
        case .ready(let week, let fromCache):
            let clampedWeekday = CalendarWeekdaySelection.clampedWeekday(selectedWeekday)
            let todayWeekday = CalendarWeekdaySelection.clampedWeekday(airingNow(atMillis: nowMillis).weekday)
            let isWholeWeekEmpty = CalendarWeekdaySelection.weekdays.allSatisfy { day in
                guard let section = week[day] else { return true }
                return section.isEmpty && section.following.isEmpty
            }
            if isWholeWeekEmpty {
                return .empty(emptyWeekCopy(hasGlobalSearchAction: hasGlobalSearchAction))
            }

            let sections = week[clampedWeekday] ?? .empty
            let presentation = makeDayPresentation(
                weekday: clampedWeekday,
                sections: sections,
                nowMillis: nowMillis,
                progressCounts: progressCounts,
                episodesBySubject: episodesBySubject,
                watchStatesBySubject: watchStatesBySubject,
                collectionMarks: collectionMarks,
                followedSubjectIds: followedSubjectIds,
                showPublicRatings: showPublicRatings
            )
            if presentation.isEmpty {
                return .empty(emptyDayCopy(weekday: clampedWeekday, todayWeekday: todayWeekday))
            }
            return .content(presentation, fromCache: fromCache, isRefreshing: isRefreshing)
        }
    }

    public static func emptyWeekCopy(hasGlobalSearchAction: Bool) -> PageStateCopy {
        PageStateCopy(
            title: "暂无放送时间表",
            message: "当前未获取到本周放送番剧数据，可下拉刷新或前往全站搜索查找作品。",
            wireframeStyle: .list,
            primaryActionTitle: hasGlobalSearchAction ? "打开全站搜索" : nil
        )
    }

    public static func emptyDayCopy(weekday: Int, todayWeekday: Int) -> PageStateCopy {
        let dayName = EpisodeDisplayText.weekdayLabel(weekday)
        let isToday = weekday == todayWeekday
        return PageStateCopy(
            title: "\(dayName)暂无放送安排",
            message: isToday
                ? "今天没有记录在册的放送番剧，可切换其他星期查看。"
                : "这一天没有记录在册的放送番剧。",
            wireframeStyle: .list,
            primaryActionTitle: isToday ? nil : "回到今天"
        )
    }

    /// 查询条目合并待提交窗口后的有效收藏状态。
    public static func resolvedCollectionType(
        for subjectId: Int,
        marks: CollectionMarks,
        fallback: CollectionType? = nil
    ) -> CollectionType? {
        if let pending = marks.pending(for: subjectId) {
            return pending.type
        }
        return marks.types[subjectId] ?? fallback
    }

    // MARK: - 私有辅助

    private static func makeTimelineCard(
        entry: CalendarEntry,
        timeText: String,
        showsTimeLabel: Bool,
        isContinuationInSlot: Bool,
        timeTone: CalendarSlotTimeTone,
        selectedDate: BangumiSite.CalendarDay,
        broadcastToday: BangumiSite.CalendarDay,
        progressCount: ProgressCount,
        episodes: [EpisodeBo]?,
        collectionMarks: CollectionMarks,
        isKnownFollowing: Bool,
        showPublicRatings: Bool
    ) -> CalendarTimelineCardPresentation {
        let subject = entry.subject
        let title = resolvedSubjectTitle(subject)
        let fallbackType: CollectionType? = isKnownFollowing ? .doing : nil
        let effectiveType = resolvedCollectionType(
            for: subject.id,
            marks: collectionMarks,
            fallback: fallbackType
        )
        let hasPendingMark = collectionMarks.pending(for: subject.id) != nil

        var primaryMetaParts: [String] = []
        if let epText = episodeTextForDay(
            subject: subject,
            targetDate: selectedDate,
            broadcastToday: broadcastToday,
            episodes: episodes,
            progressCount: effectiveType == .doing ? progressCount : .none,
            prefersProgressSummary: false
        ) {
            primaryMetaParts.append(epText)
        }
        if let watchersText = formatWatchers(entry.watchers) {
            primaryMetaParts.append(watchersText)
        }

        let ratingText = formatPublicRating(score: subject.ratingScore, showPublicRatings: showPublicRatings)
        let collectionBadgeText: String? = switch effectiveType {
        case .doing:
            "在追"
        case .wish, .done, .onHold, .dropped:
            effectiveType?.displayLabel(for: subject.type)
        case .unknown, nil:
            nil
        }

        var a11yParts = [
            title,
            entry.airing != nil ? timeText : "时刻待定",
        ]
        a11yParts.append(contentsOf: primaryMetaParts)
        if let ratingText {
            a11yParts.append(ratingText)
        }
        if let collectionBadgeText {
            a11yParts.append(collectionBadgeText)
        }

        return CalendarTimelineCardPresentation(
            subject: subject,
            title: title,
            timeText: timeText,
            showsTimeLabel: showsTimeLabel,
            isContinuationInSlot: isContinuationInSlot,
            timeTone: timeTone,
            primaryMetaParts: primaryMetaParts,
            ratingText: ratingText,
            currentCollectionType: effectiveType,
            collectionBadgeText: collectionBadgeText,
            watchers: entry.watchers,
            hasPendingMark: hasPendingMark,
            accessibilitySummary: a11yParts.joined(separator: "，")
        )
    }

    private static func episodeTextForDay(
        subject: SubjectBo,
        targetDate: BangumiSite.CalendarDay,
        broadcastToday: BangumiSite.CalendarDay,
        episodes: [EpisodeBo]?,
        progressCount: ProgressCount,
        prefersProgressSummary: Bool
    ) -> String? {
        if let episodes, !episodes.isEmpty {
            let mains = EpisodeTracking.mainEpisodes(episodes)
            if let exact = mains.first(where: { EpisodeTracking.airdate(of: $0) == targetDate }) {
                let label = episodeProgressLabel(exact.sort)
                if !label.isEmpty {
                    return label
                }
            }
            if let upcoming = EpisodeTracking.nextUpcomingEpisode(episodes: mains, today: broadcastToday) {
                let label = episodeProgressLabel(upcoming.sort)
                if !label.isEmpty {
                    return label
                }
            }
        }
        if prefersProgressSummary, let progressText = collectionProgressLabel(progressCount) {
            return progressText
        }
        if let progressText = collectionProgressLabel(progressCount) {
            return progressText
        }
        if let eps = subject.eps, eps > 0 {
            return "全 \(String(eps)) 集"
        }
        return nil
    }

    private static func resolvedSubjectTitle(_ subject: SubjectBo) -> String {
        let name = subject.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "作品 #\(String(subject.id))" : name
    }

    private static func mergeEpisodeLists(primary: [EpisodeBo], secondary: [EpisodeBo]) -> [EpisodeBo] {
        var byId: [Int: EpisodeBo] = [:]
        byId.reserveCapacity(primary.count + secondary.count)
        for ep in secondary {
            byId[ep.id] = ep
        }
        for ep in primary {
            byId[ep.id] = ep
        }
        return byId.values.sorted { lhs, rhs in
            if lhs.sort != rhs.sort { return lhs.sort < rhs.sort }
            return lhs.id < rhs.id
        }
    }

    private static func twoDigits(_ value: Int) -> String {
        let nonNegative = max(0, value)
        return nonNegative < 10 ? "0\(String(nonNegative))" : String(nonNegative)
    }
}
