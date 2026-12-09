import ChogumiModel
import Foundation
import SwiftUI

/// 「放送」小组件几何与透明度常量（集中收口，避免视图散落魔法数字）。
public enum WidgetAiringLayoutMetrics {
    public static let smallMaxRows = 2
    public static let mediumMaxRows = 3
    public static let largeMaxRows = 4
    public static let maxWeekStripFollowedDots = 3
    public static let mediumSidebarWidth: CGFloat = 88

    public static let eventBarWidth: CGFloat = 3.5
    public static let eventBarCornerRadius: CGFloat = 2
    public static let eventStripCornerRadius: CGFloat = 6
    public static let followedStripBackgroundOpacityFullColor: Double = 0.14
    public static let followedStripBackgroundOpacityAccented: Double = 0.18
    public static let airedStripOpacity: Double = 0.45

    public static let weekDayCircleSide: CGFloat = 24
    public static let weekDotSide: CGFloat = 4
    public static let weekDotRowHeight: CGFloat = 5
    public static let weekDotSpacing: CGFloat = 2
    public static let weekColumnSpacing: CGFloat = 2
    public static let weekCellVerticalSpacing: CGFloat = 2

    public static let smallHeaderBottomSpacing: CGFloat = 2
    public static let smallStripVerticalPadding: CGFloat = 1.5
    public static let mediumStripVerticalPaddingFollowed: CGFloat = 2
    public static let mediumStripVerticalPaddingOther: CGFloat = 1
    public static let largeStripVerticalPadding: CGFloat = 3
    public static let stripLeadingPaddingFollowed: CGFloat = 5
    public static let stripTrailingPaddingFollowed: CGFloat = 7
    public static let stripBarContentSpacing: CGFloat = 6
    public static let stripTextSpacingCompact: CGFloat = 0
    public static let stripTextSpacingLarge: CGFloat = 1
    public static let smallStripSpacing: CGFloat = 2
    public static let mediumStripSpacing: CGFloat = 2
    public static let largeStripSpacing: CGFloat = 4
    public static let largeSectionSpacing: CGFloat = 6
    public static let largeTodayHeaderSpacing: CGFloat = 4

    public static let accessoryCircularSpacing: CGFloat = 2
    public static let accessoryRectangularSpacing: CGFloat = 2
}

/// 「放送」小组件全套文案与格式化真源（零中点分隔符，统一中文标点与中西文空格）。
public enum WidgetAiringCopy {
    public static let displayName = "放送"
    public static let description = "在主屏幕与锁屏查看每日放送与开播倒计时，不错过在看作品的新一话。"
    public static let todaySectionHeader = "今天"
    public static let emptyToday = "今天没有更新"
    public static let untimedHeaderFallback = "今日放送"
    public static let countdownJoiner = "，"
    public static let countdownSuffix = " 后"

    public static func monthHeader(month: Int) -> String {
        "\(String(max(1, min(12, month))))月"
    }

    public static func weeklyFollowedSummary(count: Int, isSignedIn: Bool) -> String? {
        guard isSignedIn else { return nil }
        return "本周 \(String(max(0, count))) 部在看"
    }

    public static func mediumSummary(
        totalCount: Int,
        followedCount: Int,
        isSignedIn: Bool
    ) -> String {
        let safeTotal = max(0, totalCount)
        guard isSignedIn else {
            return "今天 \(String(safeTotal)) 部更新"
        }
        return "今天 \(String(safeTotal)) 部更新，在看 \(String(max(0, followedCount))) 部"
    }

    /// 规范化开播时刻文本：单数字小时补零为两位（如 `"9:30"` 补为 `"09:30"`），保留 `"23:00"`、`"24:30"`，空串保持空串。
    public static func formattedTimeLabel(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let parts = trimmed.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        if parts.count == 2, parts[0].count == 1, parts[0].allSatisfy(\.isASCII), parts[0].allSatisfy(\.isNumber) {
            return "0\(parts[0]):\(parts[1])"
        }
        return trimmed
    }

    /// 归一化在看人数文案：兼容已含「在看」后缀（如 `"2.8k 在看"`）与紧凑裸数（如 `"2.8K"`），统一输出 `"X 在看"`。
    public static func normalizedWatchersLabel(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.contains("在看") {
            return trimmed
        }
        return "\(trimmed) 在看"
    }

    /// 中/大尺寸事件条的静态副标题前缀（不含倒计时片段）。
    public static func regularPrefixSubtitle(
        for entry: WidgetAiringEntry,
        isFollowed: Bool
    ) -> String {
        let timeText = formattedTimeLabel(entry.timeLabel)
        let episodeText = entry.episodeLabel?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let watchersText = normalizedWatchersLabel(entry.watchersLabel) ?? ""

        var parts: [String] = []
        if !timeText.isEmpty {
            parts.append(timeText)
        }
        if isFollowed {
            if !episodeText.isEmpty {
                parts.append(episodeText)
            } else if parts.isEmpty, !watchersText.isEmpty {
                parts.append(watchersText)
            }
        } else if !watchersText.isEmpty {
            parts.append(watchersText)
        }
        return parts.joined(separator: " ")
    }

    /// 小尺寸事件条非倒计时态的紧凑静态副标题（优先展示开播时刻）。
    public static func smallStaticSubtitle(
        for entry: WidgetAiringEntry,
        isFollowed: Bool
    ) -> String {
        let timeText = formattedTimeLabel(entry.timeLabel)
        if !timeText.isEmpty {
            return timeText
        }
        if isFollowed, let ep = entry.episodeLabel?.trimmingCharacters(in: .whitespacesAndNewlines), !ep.isEmpty {
            return ep
        }
        return normalizedWatchersLabel(entry.watchersLabel) ?? ""
    }

    /// 锁屏矩形第三行说明：优先集数文案，无集数时回落归一化在看人数。
    public static func accessoryRectangularDetail(for entry: WidgetAiringEntry) -> String? {
        if let ep = entry.episodeLabel?.trimmingCharacters(in: .whitespacesAndNewlines), !ep.isEmpty {
            return ep
        }
        return normalizedWatchersLabel(entry.watchersLabel)
    }

    /// 锁屏矩形第一行时刻标题（今日展示 `HH:mm`，跨日回落展示 `周X HH:mm`）。
    public static func accessoryRectangularHeader(
        timeLabel: String,
        weekdayLabel: String,
        isToday: Bool
    ) -> String {
        let formattedTime = formattedTimeLabel(timeLabel)
        if isToday {
            return formattedTime.isEmpty ? untimedHeaderFallback : formattedTime
        }
        var parts: [String] = []
        let trimmedWeekday = weekdayLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedWeekday.isEmpty {
            parts.append(trimmedWeekday)
        }
        if !formattedTime.isEmpty {
            parts.append(formattedTime)
        }
        return parts.isEmpty ? displayName : parts.joined(separator: " ")
    }

    /// 锁屏内联单行文案（今日展示 `HH:mm 标题`，跨日展示 `周X HH:mm 标题`）。
    public static func accessoryInlineText(
        title: String,
        timeLabel: String,
        weekdayLabel: String,
        isToday: Bool
    ) -> String {
        let formattedTime = formattedTimeLabel(timeLabel)
        var parts: [String] = []
        if !isToday {
            let trimmedWeekday = weekdayLabel.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedWeekday.isEmpty {
                parts.append(trimmedWeekday)
            }
        }
        if !formattedTime.isEmpty {
            parts.append(formattedTime)
        }
        parts.append(title)
        return parts.joined(separator: " ")
    }
}

/// 大尺寸 7 日周条圆点语义类型。
public enum WidgetAiringWeekDotKind: Sendable, Equatable, Hashable {
    case followed
    case other
}

/// 大尺寸 7 日周条单列数据（周一起对齐当前 ISO 自然周）。
public struct WidgetAiringWeekDayCell: Identifiable, Sendable, Equatable, Hashable {
    public var id: Int { weekday }
    public let weekday: Int
    public let shortLabel: String
    public let day: BangumiSite.CalendarDay
    public let dayNumber: Int
    public let isToday: Bool
    public let dots: [WidgetAiringWeekDotKind]

    public init(
        weekday: Int,
        shortLabel: String,
        day: BangumiSite.CalendarDay,
        dayNumber: Int,
        isToday: Bool,
        dots: [WidgetAiringWeekDotKind]
    ) {
        self.weekday = weekday
        self.shortLabel = shortLabel
        self.day = day
        self.dayNumber = dayNumber
        self.isToday = isToday
        self.dots = dots
    }
}

/// 单条放送事件条展示模型（供小、中、大三种主屏尺寸复用）。
public struct WidgetAiringStripRow: Identifiable, Sendable, Equatable, Hashable {
    public let id: String
    public let entry: WidgetAiringEntry
    public let isFollowed: Bool
    public let isAired: Bool
    public let countdownRange: ClosedRange<Date>?
    public let smallStaticSubtitle: String
    public let regularPrefixSubtitle: String
    public let destinationURLString: String

    public init(
        id: String,
        entry: WidgetAiringEntry,
        isFollowed: Bool,
        isAired: Bool,
        countdownRange: ClosedRange<Date>?,
        smallStaticSubtitle: String,
        regularPrefixSubtitle: String,
        destinationURLString: String
    ) {
        self.id = id
        self.entry = entry
        self.isFollowed = isFollowed
        self.isAired = isAired
        self.countdownRange = countdownRange
        self.smallStaticSubtitle = smallStaticSubtitle
        self.regularPrefixSubtitle = regularPrefixSubtitle
        self.destinationURLString = destinationURLString
    }
}

/// 锁屏矩形与内联小组件选定的焦点放送条目。
public struct WidgetAiringFeaturedEntry: Sendable, Equatable, Hashable {
    public let entry: WidgetAiringEntry
    public let isToday: Bool
    public let weekdayLabel: String
    public let formattedTimeLabel: String
    public let detailLabel: String?
    public let destinationURLString: String

    public init(
        entry: WidgetAiringEntry,
        isToday: Bool,
        weekdayLabel: String,
        formattedTimeLabel: String,
        detailLabel: String?,
        destinationURLString: String
    ) {
        self.entry = entry
        self.isToday = isToday
        self.weekdayLabel = weekdayLabel
        self.formattedTimeLabel = formattedTimeLabel
        self.detailLabel = detailLabel
        self.destinationURLString = destinationURLString
    }
}

/// 锁屏圆形小组件内容：今日下一部未播在看走实时倒计时，否则显示下一部开播时刻，全部为空时展示兜底占位。
public enum WidgetAiringCircularContent: Sendable, Equatable, Hashable {
    case countdown(range: ClosedRange<Date>, destinationURLString: String)
    case time(label: String, destinationURLString: String)
    case empty
}

/// 「放送」小组件在给定时刻的完整纯展示投影（全 6 种家族共用同一真源）。
public struct WidgetAiringDayProjection: Sendable, Equatable, Hashable {
    public let date: BangumiSite.CalendarDay
    public let weekdayLabel: String
    public let dayNumber: Int
    public let monthHeader: String
    public let weeklyFollowedSummary: String?
    public let mediumSummary: String
    public let totalTodayCount: Int
    public let followedTodayCount: Int
    public let weekStrip: [WidgetAiringWeekDayCell]
    public let smallRows: [WidgetAiringStripRow]
    public let mediumRows: [WidgetAiringStripRow]
    public let largeRows: [WidgetAiringStripRow]
    public let circular: WidgetAiringCircularContent
    public let featured: WidgetAiringFeaturedEntry?

    public var isTodayEmpty: Bool {
        totalTodayCount == 0
    }

    public init(
        date: BangumiSite.CalendarDay,
        weekdayLabel: String,
        dayNumber: Int,
        monthHeader: String,
        weeklyFollowedSummary: String?,
        mediumSummary: String,
        totalTodayCount: Int,
        followedTodayCount: Int,
        weekStrip: [WidgetAiringWeekDayCell],
        smallRows: [WidgetAiringStripRow],
        mediumRows: [WidgetAiringStripRow],
        largeRows: [WidgetAiringStripRow],
        circular: WidgetAiringCircularContent,
        featured: WidgetAiringFeaturedEntry?
    ) {
        self.date = date
        self.weekdayLabel = weekdayLabel
        self.dayNumber = dayNumber
        self.monthHeader = monthHeader
        self.weeklyFollowedSummary = weeklyFollowedSummary
        self.mediumSummary = mediumSummary
        self.totalTodayCount = totalTodayCount
        self.followedTodayCount = followedTodayCount
        self.weekStrip = weekStrip
        self.smallRows = smallRows
        self.mediumRows = mediumRows
        self.largeRows = largeRows
        self.circular = circular
        self.featured = featured
    }
}

/// 「放送」小组件纯展示投影推导器（零隐式墙钟，严格遵循北京时间 `04:00` 放送日与未登录公开口径）。
public enum WidgetAiringPresentation {
    public static func project(
        airingDays: [WidgetAiringDay],
        isSignedIn: Bool,
        nowMillis: Int64,
        calendarURL: String
    ) -> WidgetAiringDayProjection {
        let currentDay = airingDate(atMillis: nowMillis)
        let activeDay = WidgetAiringTimelinePlanner.activeAiringDay(in: airingDays, atMillis: nowMillis)
        let weekdayLabel = activeDay.flatMap { day in
            let trimmed = day.weekdayLabel.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        } ?? EpisodeDisplayText.weekdayLabel(currentDay.isoWeekday)

        let rawTodayEntries = activeDay?.entries ?? []
        let sortedToday = sortEntries(rawTodayEntries, isSignedIn: isSignedIn)

        let followedToday = sortedToday.filter { isSignedIn && $0.isFollowed }
        let otherToday = sortedToday.filter { !(isSignedIn && $0.isFollowed) }

        let upcomingFollowed = followedToday.filter { !$0.isAired(atMillis: nowMillis) }
        let airedFollowed = followedToday.filter { $0.isAired(atMillis: nowMillis) }
        let upcomingOthers = otherToday.filter { !$0.isAired(atMillis: nowMillis) }
        let airedOthers = otherToday.filter { $0.isAired(atMillis: nowMillis) }

        let countdownTarget = upcomingFollowed.first { $0.hasKnownTime && $0.airAtMillis > nowMillis }

        let allRegularRows = sortedToday.enumerated().map { index, entry in
            makeStripRow(
                entry: entry,
                index: index,
                isSignedIn: isSignedIn,
                nowMillis: nowMillis,
                countdownTarget: countdownTarget,
                calendarURL: calendarURL
            )
        }

        let smallEntries = selectSmallEntries(
            upcomingFollowed: upcomingFollowed,
            upcomingOthers: upcomingOthers,
            airedFollowed: airedFollowed,
            airedOthers: airedOthers
        )
        let smallRows = smallEntries.enumerated().map { index, entry in
            makeStripRow(
                entry: entry,
                index: index,
                isSignedIn: isSignedIn,
                nowMillis: nowMillis,
                countdownTarget: countdownTarget,
                calendarURL: calendarURL
            )
        }

        let weekStrip = buildWeekStrip(
            airingDays: airingDays,
            currentDay: currentDay,
            isSignedIn: isSignedIn
        )

        let weeklyFollowedCount: Int = if isSignedIn {
            Set(
                airingDays
                    .flatMap(\.entries)
                    .filter(\.isFollowed)
                    .map(\.subjectId)
            ).count
        } else {
            0
        }

        let circular = resolveCircularContent(
            countdownTarget: countdownTarget,
            upcomingOthersToday: upcomingOthers,
            airingDays: airingDays,
            currentDay: currentDay,
            isSignedIn: isSignedIn,
            nowMillis: nowMillis,
            calendarURL: calendarURL
        )

        let featured = resolveFeaturedEntry(
            upcomingFollowedToday: upcomingFollowed,
            upcomingOthersToday: upcomingOthers,
            airedFollowedToday: airedFollowed,
            airedOthersToday: airedOthers,
            airingDays: airingDays,
            currentDay: currentDay,
            currentWeekdayLabel: weekdayLabel,
            isSignedIn: isSignedIn,
            nowMillis: nowMillis,
            calendarURL: calendarURL
        )

        return WidgetAiringDayProjection(
            date: currentDay,
            weekdayLabel: weekdayLabel,
            dayNumber: currentDay.day,
            monthHeader: WidgetAiringCopy.monthHeader(month: currentDay.month),
            weeklyFollowedSummary: WidgetAiringCopy.weeklyFollowedSummary(
                count: weeklyFollowedCount,
                isSignedIn: isSignedIn
            ),
            mediumSummary: WidgetAiringCopy.mediumSummary(
                totalCount: sortedToday.count,
                followedCount: followedToday.count,
                isSignedIn: isSignedIn
            ),
            totalTodayCount: sortedToday.count,
            followedTodayCount: followedToday.count,
            weekStrip: weekStrip,
            smallRows: smallRows,
            mediumRows: Array(allRegularRows.prefix(WidgetAiringLayoutMetrics.mediumMaxRows)),
            largeRows: Array(allRegularRows.prefix(WidgetAiringLayoutMetrics.largeMaxRows)),
            circular: circular,
            featured: featured
        )
    }

    // MARK: - 内部投影辅助

    private static func sortEntries(
        _ entries: [WidgetAiringEntry],
        isSignedIn: Bool
    ) -> [WidgetAiringEntry] {
        entries.enumerated()
            .sorted { lhs, rhs in
                let lhsFollowed = isSignedIn && lhs.element.isFollowed
                let rhsFollowed = isSignedIn && rhs.element.isFollowed
                if lhsFollowed != rhsFollowed {
                    return lhsFollowed
                }
                let lhsTimed = lhs.element.hasKnownTime
                let rhsTimed = rhs.element.hasKnownTime
                if lhsTimed != rhsTimed {
                    return lhsTimed
                }
                if lhsTimed, lhs.element.airAtMillis != rhs.element.airAtMillis {
                    return lhs.element.airAtMillis < rhs.element.airAtMillis
                }
                return lhs.offset < rhs.offset
            }
            .map(\.element)
    }

    private static func selectSmallEntries(
        upcomingFollowed: [WidgetAiringEntry],
        upcomingOthers: [WidgetAiringEntry],
        airedFollowed: [WidgetAiringEntry],
        airedOthers: [WidgetAiringEntry]
    ) -> [WidgetAiringEntry] {
        if let firstFollowed = upcomingFollowed.first {
            var chosen: [WidgetAiringEntry] = [firstFollowed]
            if upcomingFollowed.count > 1 {
                chosen.append(upcomingFollowed[1])
            } else if firstFollowed.hasKnownTime,
                      let nextOtherAfter = upcomingOthers.first(where: {
                          $0.hasKnownTime && $0.airAtMillis >= firstFollowed.airAtMillis
                      }) {
                chosen.append(nextOtherAfter)
            } else if let firstOther = upcomingOthers.first {
                chosen.append(firstOther)
            }
            return Array(chosen.prefix(WidgetAiringLayoutMetrics.smallMaxRows))
        }
        if !upcomingOthers.isEmpty {
            return Array(upcomingOthers.prefix(WidgetAiringLayoutMetrics.smallMaxRows))
        }
        let aired = airedFollowed + airedOthers
        return Array(aired.prefix(WidgetAiringLayoutMetrics.smallMaxRows))
    }

    private static func makeStripRow(
        entry: WidgetAiringEntry,
        index: Int,
        isSignedIn: Bool,
        nowMillis: Int64,
        countdownTarget: WidgetAiringEntry?,
        calendarURL: String
    ) -> WidgetAiringStripRow {
        let effectiveFollowed = isSignedIn && entry.isFollowed
        let isAired = entry.isAired(atMillis: nowMillis)
        let countdownRange: ClosedRange<Date>?
        if effectiveFollowed,
           let target = countdownTarget,
           entry.subjectId == target.subjectId,
           entry.airAtMillis == target.airAtMillis,
           entry.hasKnownTime,
           entry.airAtMillis > nowMillis {
            countdownRange = makeCountdownRange(nowMillis: nowMillis, airAtMillis: entry.airAtMillis)
        } else {
            countdownRange = nil
        }
        let resolvedRoute = entry.routeURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let destination = resolvedRoute.isEmpty ? calendarURL : resolvedRoute

        return WidgetAiringStripRow(
            id: "\(String(entry.subjectId))-\(String(entry.airAtMillis))-\(String(index))",
            entry: entry,
            isFollowed: effectiveFollowed,
            isAired: isAired,
            countdownRange: countdownRange,
            smallStaticSubtitle: WidgetAiringCopy.smallStaticSubtitle(
                for: entry,
                isFollowed: effectiveFollowed
            ),
            regularPrefixSubtitle: WidgetAiringCopy.regularPrefixSubtitle(
                for: entry,
                isFollowed: effectiveFollowed
            ),
            destinationURLString: destination
        )
    }

    private static func buildWeekStrip(
        airingDays: [WidgetAiringDay],
        currentDay: BangumiSite.CalendarDay,
        isSignedIn: Bool
    ) -> [WidgetAiringWeekDayCell] {
        CalendarWeekdaySelection.weekdays.map { weekday in
            let stripDate = currentDay.addingDays(weekday - currentDay.isoWeekday)
            let matchedDay = airingDays.first { $0.day == stripDate }
                ?? airingDays.first { $0.day.isoWeekday == weekday }
            let entries = matchedDay?.entries ?? []
            let followedCount = isSignedIn ? entries.count(where: \.isFollowed) : 0
            let otherCount = isSignedIn ? entries.count(where: { !$0.isFollowed }) : entries.count

            let dots: [WidgetAiringWeekDotKind]
            if followedCount > 0 {
                dots = Array(
                    repeating: .followed,
                    count: min(WidgetAiringLayoutMetrics.maxWeekStripFollowedDots, followedCount)
                )
            } else if otherCount > 0 {
                dots = [.other]
            } else {
                dots = []
            }

            return WidgetAiringWeekDayCell(
                weekday: weekday,
                shortLabel: CalendarPresentation.weekdayShortKanji(weekday),
                day: stripDate,
                dayNumber: stripDate.day,
                isToday: weekday == currentDay.isoWeekday,
                dots: dots
            )
        }
    }

    private static func resolveCircularContent(
        countdownTarget: WidgetAiringEntry?,
        upcomingOthersToday: [WidgetAiringEntry],
        airingDays: [WidgetAiringDay],
        currentDay: BangumiSite.CalendarDay,
        isSignedIn: Bool,
        nowMillis: Int64,
        calendarURL: String
    ) -> WidgetAiringCircularContent {
        if let target = countdownTarget,
           let range = makeCountdownRange(nowMillis: nowMillis, airAtMillis: target.airAtMillis) {
            return .countdown(
                range: range,
                destinationURLString: resolvedRoute(for: target, fallback: calendarURL)
            )
        }

        if let nextTodayTimed = upcomingOthersToday.first(where: { $0.hasKnownTime && $0.airAtMillis > nowMillis }) {
            return .time(
                label: WidgetAiringCopy.formattedTimeLabel(nextTodayTimed.timeLabel),
                destinationURLString: resolvedRoute(for: nextTodayTimed, fallback: calendarURL)
            )
        }

        if let nextFuture = earliestFutureUpcoming(
            in: airingDays,
            afterDay: currentDay,
            isSignedIn: isSignedIn,
            nowMillis: nowMillis,
            requireKnownTime: true
        ) {
            return .time(
                label: WidgetAiringCopy.formattedTimeLabel(nextFuture.entry.timeLabel),
                destinationURLString: resolvedRoute(for: nextFuture.entry, fallback: calendarURL)
            )
        }

        return .empty
    }

    private static func resolveFeaturedEntry(
        upcomingFollowedToday: [WidgetAiringEntry],
        upcomingOthersToday: [WidgetAiringEntry],
        airedFollowedToday: [WidgetAiringEntry],
        airedOthersToday: [WidgetAiringEntry],
        airingDays: [WidgetAiringDay],
        currentDay: BangumiSite.CalendarDay,
        currentWeekdayLabel: String,
        isSignedIn: Bool,
        nowMillis: Int64,
        calendarURL: String
    ) -> WidgetAiringFeaturedEntry? {
        if let entry = upcomingFollowedToday.first {
            return makeFeaturedEntry(
                entry: entry,
                isToday: true,
                weekdayLabel: currentWeekdayLabel,
                calendarURL: calendarURL
            )
        }
        if let entry = upcomingOthersToday.first {
            return makeFeaturedEntry(
                entry: entry,
                isToday: true,
                weekdayLabel: currentWeekdayLabel,
                calendarURL: calendarURL
            )
        }
        if let future = earliestFutureUpcoming(
            in: airingDays,
            afterDay: currentDay,
            isSignedIn: isSignedIn,
            nowMillis: nowMillis,
            requireKnownTime: false
        ) {
            return makeFeaturedEntry(
                entry: future.entry,
                isToday: false,
                weekdayLabel: future.weekdayLabel,
                calendarURL: calendarURL
            )
        }
        if let aired = airedFollowedToday.first ?? airedOthersToday.first {
            return makeFeaturedEntry(
                entry: aired,
                isToday: true,
                weekdayLabel: currentWeekdayLabel,
                calendarURL: calendarURL
            )
        }
        return nil
    }

    private static func earliestFutureUpcoming(
        in airingDays: [WidgetAiringDay],
        afterDay currentDay: BangumiSite.CalendarDay,
        isSignedIn: Bool,
        nowMillis: Int64,
        requireKnownTime: Bool
    ) -> (entry: WidgetAiringEntry, weekdayLabel: String)? {
        let futureDays = airingDays
            .filter { $0.day > currentDay }
            .sorted { $0.day < $1.day }

        func pick(onlyFollowed: Bool) -> (entry: WidgetAiringEntry, weekdayLabel: String)? {
            for day in futureDays {
                let sorted = sortEntries(day.entries, isSignedIn: isSignedIn)
                for entry in sorted {
                    let effectiveFollowed = isSignedIn && entry.isFollowed
                    if onlyFollowed && !effectiveFollowed {
                        continue
                    }
                    if requireKnownTime && !entry.hasKnownTime {
                        continue
                    }
                    if entry.hasKnownTime && entry.airAtMillis <= nowMillis {
                        continue
                    }
                    let weekday = day.weekdayLabel.trimmingCharacters(in: .whitespacesAndNewlines)
                    let label = weekday.isEmpty ? EpisodeDisplayText.weekdayLabel(day.day.isoWeekday) : weekday
                    return (entry: entry, weekdayLabel: label)
                }
            }
            return nil
        }

        if isSignedIn, let followed = pick(onlyFollowed: true) {
            return followed
        }
        return pick(onlyFollowed: false)
    }

    private static func makeFeaturedEntry(
        entry: WidgetAiringEntry,
        isToday: Bool,
        weekdayLabel: String,
        calendarURL: String
    ) -> WidgetAiringFeaturedEntry {
        WidgetAiringFeaturedEntry(
            entry: entry,
            isToday: isToday,
            weekdayLabel: weekdayLabel,
            formattedTimeLabel: WidgetAiringCopy.formattedTimeLabel(entry.timeLabel),
            detailLabel: WidgetAiringCopy.accessoryRectangularDetail(for: entry),
            destinationURLString: resolvedRoute(for: entry, fallback: calendarURL)
        )
    }

    private static func makeCountdownRange(
        nowMillis: Int64,
        airAtMillis: Int64
    ) -> ClosedRange<Date>? {
        guard airAtMillis > nowMillis else { return nil }
        let start = Date(timeIntervalSince1970: Double(nowMillis) / 1000.0)
        let end = Date(timeIntervalSince1970: Double(airAtMillis) / 1000.0)
        guard start < end else { return nil }
        return start...end
    }

    private static func resolvedRoute(for entry: WidgetAiringEntry, fallback: String) -> String {
        let trimmed = entry.routeURL.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? fallback : trimmed
    }
}

/// 供「放送」小组件库预览、占位态与 `#Preview` 使用的静态样例快照（零真实用户数据、零硬编码站点域名）。
public enum WidgetAiringPlaceholderFixtures {
    /// 2026-12-05 21:01 Asia/Shanghai（周六），用于对齐原型视觉与测试基准。
    public static let defaultPreviewNowMillis: Int64 = {
        let saturday = BangumiSite.CalendarDay(year: 2026, month: 12, day: 5)
        return saturday.startOfDayMillis + (21 * 60 + 1) * 60_000
    }()

    /// 2026-12-05 23:50 Asia/Shanghai（周六），用于「今日全部已播」预览。
    public static let defaultAllAiredPreviewNowMillis: Int64 = {
        let saturday = BangumiSite.CalendarDay(year: 2026, month: 12, day: 5)
        return saturday.startOfDayMillis + (23 * 60 + 50) * 60_000
    }()

    public static func snapshot(
        nowMillis: Int64 = defaultPreviewNowMillis,
        isSignedIn: Bool = true,
        emptyToday: Bool = false,
        allAired: Bool = false
    ) -> WidgetSnapshot {
        let today = airingDate(atMillis: nowMillis)
        let hourMillis: Int64 = 3_600_000
        let upcomingPrimaryMillis = allAired ? (nowMillis - 35 * 60_000) : (nowMillis + 118 * 60_000 + 42_000)
        let upcomingSecondaryMillis = allAired ? (nowMillis - 10 * 60_000) : (nowMillis + 148 * 60_000)
        let earlierFollowedMillis = nowMillis - 90 * 60_000
        let earlierOtherMillis = nowMillis - 3 * hourMillis

        let todayEntries: [WidgetAiringEntry]
        if emptyToday {
            todayEntries = []
        } else {
            todayEntries = [
                WidgetAiringEntry(
                    subjectId: 389772,
                    title: "迷宫饭",
                    airAtMillis: earlierFollowedMillis,
                    timeLabel: "19:30",
                    isFollowed: isSignedIn,
                    episodeId: 210001,
                    episodeLabel: isSignedIn ? "第 21 集" : nil,
                    watchersLabel: "1.9K 在看",
                    isNsfw: false,
                    routeURL: WidgetShared.openAppURLString
                ),
                WidgetAiringEntry(
                    subjectId: 400602,
                    title: "葬送的芙莉莲 第二季",
                    airAtMillis: upcomingPrimaryMillis,
                    timeLabel: "23:00",
                    isFollowed: isSignedIn,
                    episodeId: 210002,
                    episodeLabel: isSignedIn ? "第 12 集" : nil,
                    watchersLabel: "4.6K 在看",
                    isNsfw: false,
                    routeURL: WidgetShared.openAppURLString
                ),
                WidgetAiringEntry(
                    subjectId: 425998,
                    title: "药屋少女的呢喃",
                    airAtMillis: earlierOtherMillis,
                    timeLabel: "17:30",
                    isFollowed: false,
                    episodeId: nil,
                    episodeLabel: nil,
                    watchersLabel: "3.2K 在看",
                    isNsfw: false,
                    routeURL: WidgetShared.openAppURLString
                ),
                WidgetAiringEntry(
                    subjectId: 441230,
                    title: "咒术回战 死灭回游",
                    airAtMillis: upcomingSecondaryMillis,
                    timeLabel: "23:30",
                    isFollowed: false,
                    episodeId: nil,
                    episodeLabel: nil,
                    watchersLabel: "2.8K 在看",
                    isNsfw: false,
                    routeURL: WidgetShared.openAppURLString
                ),
            ]
        }

        let airingDays: [WidgetAiringDay] = (0..<WidgetSnapshotBuilder.airingDayHorizon).map { offset in
            let date = today.addingDays(offset)
            let label = EpisodeDisplayText.weekdayLabel(date.isoWeekday)
            if offset == 0 {
                return WidgetAiringDay(
                    day: date,
                    weekdayLabel: label,
                    dayNumber: date.day,
                    entries: todayEntries
                )
            }
            let sampleEntries = sampleEntriesForWeekday(
                date: date,
                isSignedIn: isSignedIn
            )
            return WidgetAiringDay(
                day: date,
                weekdayLabel: label,
                dayNumber: date.day,
                entries: sampleEntries
            )
        }

        return WidgetSnapshot(
            generatedAtMillis: nowMillis,
            account: isSignedIn ? .signedIn(userId: 1, generation: 1) : .signedOut,
            accent: .defaultCobalt,
            homeURL: WidgetShared.openAppURLString,
            calendarURL: WidgetShared.openAppURLString,
            toWatchFrames: [],
            airingDays: airingDays,
            continueCandidates: [],
            pendingEpisodes: [],
            failures: []
        )
    }

    private static func sampleEntriesForWeekday(
        date: BangumiSite.CalendarDay,
        isSignedIn: Bool
    ) -> [WidgetAiringEntry] {
        let baseMillis = airingMillisOf(date: date, minute: AiringMinute(minutes: 22 * 60))
        switch date.isoWeekday {
        case 1:
            return [
                WidgetAiringEntry(
                    subjectId: 500101,
                    title: "周一热门番剧",
                    airAtMillis: baseMillis,
                    timeLabel: "22:00",
                    isFollowed: false,
                    watchersLabel: "1.4K 在看",
                    routeURL: WidgetShared.openAppURLString
                ),
            ]
        case 2:
            return [
                WidgetAiringEntry(
                    subjectId: 500201,
                    title: "周二在看番剧",
                    airAtMillis: baseMillis,
                    timeLabel: "22:00",
                    isFollowed: isSignedIn,
                    episodeId: isSignedIn ? 5002011 : nil,
                    episodeLabel: isSignedIn ? "第 8 集" : nil,
                    watchersLabel: "2.1K 在看",
                    routeURL: WidgetShared.openAppURLString
                ),
            ]
        case 3:
            return []
        case 4:
            return [
                WidgetAiringEntry(
                    subjectId: 500401,
                    title: "周四在看番剧甲",
                    airAtMillis: baseMillis,
                    timeLabel: "22:00",
                    isFollowed: isSignedIn,
                    episodeId: isSignedIn ? 5004011 : nil,
                    episodeLabel: isSignedIn ? "第 5 集" : nil,
                    watchersLabel: "1.6K 在看",
                    routeURL: WidgetShared.openAppURLString
                ),
                WidgetAiringEntry(
                    subjectId: 500402,
                    title: "周四在看番剧乙",
                    airAtMillis: baseMillis + 1_800_000,
                    timeLabel: "22:30",
                    isFollowed: isSignedIn,
                    episodeId: isSignedIn ? 5004021 : nil,
                    episodeLabel: isSignedIn ? "第 9 集" : nil,
                    watchersLabel: "1.2K 在看",
                    routeURL: WidgetShared.openAppURLString
                ),
            ]
        case 5:
            return [
                WidgetAiringEntry(
                    subjectId: 500501,
                    title: "周五在看番剧",
                    airAtMillis: baseMillis + 3_600_000,
                    timeLabel: "23:00",
                    isFollowed: isSignedIn,
                    episodeId: isSignedIn ? 5005011 : nil,
                    episodeLabel: isSignedIn ? "第 11 集" : nil,
                    watchersLabel: "2.5K 在看",
                    routeURL: WidgetShared.openAppURLString
                ),
            ]
        case 6:
            return [
                WidgetAiringEntry(
                    subjectId: 500601,
                    title: "周六在看番剧",
                    airAtMillis: baseMillis + 3_600_000,
                    timeLabel: "23:00",
                    isFollowed: isSignedIn,
                    episodeId: isSignedIn ? 5006011 : nil,
                    episodeLabel: isSignedIn ? "第 12 集" : nil,
                    watchersLabel: "3.0K 在看",
                    routeURL: WidgetShared.openAppURLString
                ),
            ]
        default:
            return [
                WidgetAiringEntry(
                    subjectId: 500701,
                    title: "孤独摇滚！第二季",
                    airAtMillis: baseMillis,
                    timeLabel: "22:00",
                    isFollowed: isSignedIn,
                    episodeId: isSignedIn ? 5007011 : nil,
                    episodeLabel: isSignedIn ? "第 3 集" : nil,
                    watchersLabel: "3.4K 在看",
                    routeURL: WidgetShared.openAppURLString
                ),
            ]
        }
    }
}
