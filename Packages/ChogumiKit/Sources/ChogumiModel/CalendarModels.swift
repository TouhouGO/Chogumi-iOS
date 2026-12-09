import Foundation

/// 放送日时区（UTC+4）：北京时间 04:00（日本时间 05:00）切日，深夜番归属前一天。
public let airingDayTimeZone = TimeZone(secondsFromGMT: 4 * 3600)!

/// 放送日从北京时间几点起算（分钟）。
public let airingDayStartMinute = 4 * 60

/// 放送日内的时刻（距北京时间 00:00 的分钟数，范围 240...1679，即 4:00 至 27:59）。
public struct AiringMinute: Comparable, Sendable, Equatable, Hashable {
    public let minutes: Int

    public var hour: Int { minutes / 60 }
    public var minute: Int { minutes % 60 }

    public init(minutes: Int) {
        self.minutes = minutes
    }

    public static func < (lhs: AiringMinute, rhs: AiringMinute) -> Bool {
        lhs.minutes < rhs.minutes
    }

    /// 格式如 `"22:30"`、`"24:20"`（小时不补零，分钟两位）。
    public var label: String {
        let minuteText = minute < 10 ? "0\(minute)" : "\(minute)"
        return "\(hour):\(minuteText)"
    }
}

/// 放送日语义下的当前星期（1 = 周一 ... 7 = 周日）与时刻。
public struct AiringNow: Sendable, Equatable, Hashable {
    public let weekday: Int
    public let minute: AiringMinute

    public init(weekday: Int, minute: AiringMinute) {
        self.weekday = weekday
        self.minute = minute
    }
}

/// 计算 `nowMillis` 在放送日口径（UTC+4）下的星期与时刻。
public func airingNow(atMillis nowMillis: Int64) -> AiringNow {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = airingDayTimeZone
    let date = Date(timeIntervalSince1970: TimeInterval(nowMillis) / 1000.0)
    let comps = calendar.dateComponents([.weekday, .hour, .minute], from: date)
    let gregorianWeekday = comps.weekday ?? 1
    let isoWeekday = gregorianWeekday == 1 ? 7 : gregorianWeekday - 1
    let minutes = (comps.hour ?? 0) * 60 + (comps.minute ?? 0) + airingDayStartMinute
    return AiringNow(weekday: isoWeekday, minute: AiringMinute(minutes: minutes))
}

/// 计算 `nowMillis` 对应的放送日日期（UTC+4）。
public func airingDate(atMillis nowMillis: Int64) -> BangumiSite.CalendarDay {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = airingDayTimeZone
    let date = Date(timeIntervalSince1970: TimeInterval(nowMillis) / 1000.0)
    let comps = calendar.dateComponents([.year, .month, .day, .weekday], from: date)
    let gregorianWeekday = comps.weekday ?? 1
    let isoWeekday = gregorianWeekday == 1 ? 7 : gregorianWeekday - 1
    return BangumiSite.CalendarDay(
        year: comps.year ?? 1970,
        month: comps.month ?? 1,
        day: comps.day ?? 1,
        isoWeekday: isoWeekday
    )
}

/// 计算每周首播时刻在指定 `bgmWeekday` 放送日内的时刻；若首播日与给定星期不一致则返回 `nil`。
public func airingMinute(bgmWeekday: Int, broadcastStartMillis: Int64) -> AiringMinute? {
    let parsed = airingNow(atMillis: broadcastStartMillis)
    guard parsed.weekday == bgmWeekday else { return nil }
    return parsed.minute
}

/// 解析 bangumi-data 的每周放送字段 `R/<ISO8601-with-offset>/P7D` 为 epoch 毫秒；仅接受 `P7D`。
public func weeklyBroadcastStart(of broadcast: String?) -> Int64? {
    guard let broadcast else { return nil }
    let parts = broadcast.split(separator: "/", omittingEmptySubsequences: false)
    guard parts.count == 3, parts[0] == "R", parts[2] == "P7D" else { return nil }
    let isoText = String(parts[1])
    let withFractional = ISO8601DateFormatter()
    withFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let date = withFractional.date(from: isoText) {
        return Int64((date.timeIntervalSince1970 * 1000.0).rounded())
    }
    let standard = ISO8601DateFormatter()
    standard.formatOptions = [.withInternetDateTime]
    if let date = standard.date(from: isoText) {
        return Int64((date.timeIntervalSince1970 * 1000.0).rounded())
    }
    return nil
}

/// 每日放送单条记录。
public struct CalendarItemBo: Sendable, Equatable, Hashable {
    public let subject: SubjectBo
    public let watchers: Int

    public init(subject: SubjectBo, watchers: Int = 0) {
        self.subject = subject
        self.watchers = watchers
    }
}

/// 每日放送带时刻的条目。
public struct CalendarEntry: Sendable, Equatable, Hashable {
    public let item: CalendarItemBo
    public let airing: AiringMinute?

    public var subject: SubjectBo { item.subject }
    public var watchers: Int { item.watchers }

    public init(item: CalendarItemBo, airing: AiringMinute?) {
        self.item = item
        self.airing = airing
    }
}

/// 同一放送时刻的作品组（组内按在看人数降序）。
public struct AiringSlot: Sendable, Equatable, Hashable {
    public let minute: AiringMinute
    public let entries: [CalendarEntry]

    public init(minute: AiringMinute, entries: [CalendarEntry]) {
        self.minute = minute
        self.entries = entries
    }
}

/// 每日放送一天的分组结果。
public struct CalendarDaySections: Sendable, Equatable, Hashable {
    public static let empty = CalendarDaySections(following: [], slots: [], unknown: [])

    public let following: [CalendarEntry]
    public let slots: [AiringSlot]
    public let unknown: [CalendarEntry]

    public var isEmpty: Bool {
        slots.isEmpty && unknown.isEmpty
    }

    public init(
        following: [CalendarEntry],
        slots: [AiringSlot],
        unknown: [CalendarEntry]
    ) {
        self.following = following
        self.slots = slots
        self.unknown = unknown
    }
}

/// 每日放送单日分组与排序纯函数。
public func calendarDaySections(
    weekday: Int,
    items: [CalendarItemBo],
    followedSubjectIds: Set<Int>,
    broadcastStarts: [Int: Int64]
) -> CalendarDaySections {
    guard !items.isEmpty else { return .empty }
    let byWatchers: (CalendarEntry, CalendarEntry) -> Bool = { lhs, rhs in
        if lhs.watchers != rhs.watchers {
            return lhs.watchers > rhs.watchers
        }
        return lhs.subject.id < rhs.subject.id
    }
    let entries = items.map { item in
        let minute = broadcastStarts[item.subject.id].flatMap { start in
            airingMinute(bgmWeekday: weekday, broadcastStartMillis: start)
        }
        return CalendarEntry(item: item, airing: minute)
    }.sorted(by: byWatchers)

    var timedByMinute: [AiringMinute: [CalendarEntry]] = [:]
    var unknown: [CalendarEntry] = []
    for entry in entries {
        if let minute = entry.airing {
            timedByMinute[minute, default: []].append(entry)
        } else {
            unknown.append(entry)
        }
    }
    let slots = timedByMinute.keys.sorted().map { minute in
        AiringSlot(minute: minute, entries: timedByMinute[minute] ?? [])
    }
    let following = entries
        .filter { followedSubjectIds.contains($0.subject.id) }
        .sorted { lhs, rhs in
            switch (lhs.airing, rhs.airing) {
            case let (l?, r?) where l != r:
                return l < r
            case (_?, nil):
                return true
            case (nil, _?):
                return false
            default:
                return byWatchers(lhs, rhs)
            }
        }
    return CalendarDaySections(following: following, slots: slots, unknown: unknown)
}

/// 一部在追作品及其本地章节缓存。
public struct FollowedWork: Sendable, Equatable, Hashable {
    public let subject: SubjectBo
    public let episodes: [EpisodeBo]?

    public init(subject: SubjectBo, episodes: [EpisodeBo]?) {
        self.subject = subject
        self.episodes = episodes
    }
}

/// 提取当前用户在追作品（收藏状态为 `.doing`），优先取收藏自带条目，缺失时回落放送表。
public func followedWorks(
    collections: [UserCollectionBo],
    calendar: [Int: [CalendarItemBo]],
    airingEpisodes: [Int: [EpisodeBo]]
) -> [FollowedWork] {
    var calendarSubjects: [Int: SubjectBo] = [:]
    for items in calendar.values {
        for item in items where calendarSubjects[item.subject.id] == nil {
            calendarSubjects[item.subject.id] = item.subject
        }
    }
    return collections
        .filter { $0.type == .doing }
        .compactMap { collection in
            guard let subject = collection.subject ?? calendarSubjects[collection.subjectId] else {
                return nil
            }
            return FollowedWork(subject: subject, episodes: airingEpisodes[collection.subjectId])
        }
}

/// 判定在追作品下一次在哪天播：有本地章节以 `nextUpcomingAirdate` 为准，否则回落放送表星期。
public func followedAiringDate(
    episodes: [EpisodeBo]?,
    calendarWeekday: Int?,
    today: BangumiSite.CalendarDay
) -> BangumiSite.CalendarDay? {
    if let episodes {
        return EpisodeTracking.nextUpcomingAirdate(episodes: episodes, today: today)
    }
    guard let calendarWeekday else { return nil }
    let delta = (calendarWeekday - today.isoWeekday + 7) % 7
    return today.addingDays(delta)
}

/// 每日放送一整周（1...7）的分组与在追并入纯函数。
public func calendarWeek(
    calendar: [Int: [CalendarItemBo]],
    followed: [FollowedWork],
    today: BangumiSite.CalendarDay,
    broadcastStarts: [Int: Int64]
) -> [Int: CalendarDaySections] {
    var listed: [Int: (weekday: Int, item: CalendarItemBo)] = [:]
    for weekday in calendar.keys.sorted() {
        for item in calendar[weekday] ?? [] where listed[item.subject.id] == nil {
            listed[item.subject.id] = (weekday, item)
        }
    }
    let followedIds = Set(followed.map(\.subject.id))
    var placed: [Int: [CalendarItemBo]] = [:]
    for work in followed {
        let inCalendar = listed[work.subject.id]
        guard let date = followedAiringDate(
            episodes: work.episodes,
            calendarWeekday: inCalendar?.weekday,
            today: today
        ) else {
            continue
        }
        let delta = today.daysUntil(date)
        guard delta >= 0, delta < 7 else { continue }
        let item = inCalendar?.item ?? CalendarItemBo(subject: work.subject, watchers: 0)
        placed[date.isoWeekday, default: []].append(item)
    }
    var result: [Int: CalendarDaySections] = [:]
    for weekday in 1...7 {
        let others = (calendar[weekday] ?? []).filter { !followedIds.contains($0.subject.id) }
        let items = others + (placed[weekday] ?? [])
        result[weekday] = calendarDaySections(
            weekday: weekday,
            items: items,
            followedSubjectIds: followedIds,
            broadcastStarts: broadcastStarts
        )
    }
    return result
}

/// 「现在」指示线应插入的槽位下标；全部已开播则返回 `slots.count`。
public func nowLineIndex(in slots: [AiringSlot], now: AiringMinute) -> Int {
    slots.firstIndex { $0.minute > now } ?? slots.count
}

/// 追更时间表按天分组结果。
public struct ScheduleDayGroup<Item: Sendable>: Sendable {
    public let daysUntil: Int
    public let date: BangumiSite.CalendarDay
    public let items: [Item]

    public init(daysUntil: Int, date: BangumiSite.CalendarDay, items: [Item]) {
        self.daysUntil = daysUntil
        self.date = date
        self.items = items
    }
}

/// 追更时间表按播出日分组纯函数：组间按距今天数升序，组内按播出时刻升序（无时刻排后并保序）。
public func groupScheduleByDay<Item: Sendable>(
    items: [Item],
    today: BangumiSite.CalendarDay,
    episodes: (Item) -> [EpisodeBo],
    airing: (Item, BangumiSite.CalendarDay) -> AiringMinute?
) -> [ScheduleDayGroup<Item>] {
    var grouped: [BangumiSite.CalendarDay: (daysUntil: Int, items: [(offset: Int, item: Item)])] = [:]
    for (offset, item) in items.enumerated() {
        guard let date = followedAiringDate(episodes: episodes(item), calendarWeekday: nil, today: today) else {
            continue
        }
        let days = today.daysUntil(date)
        if var bucket = grouped[date] {
            bucket.items.append((offset, item))
            grouped[date] = bucket
        } else {
            grouped[date] = (days, [(offset, item)])
        }
    }
    return grouped
        .sorted { lhs, rhs in lhs.value.daysUntil < rhs.value.daysUntil }
        .map { date, bucket in
            let sortedItems = bucket.items
                .map { (offset: $0.offset, item: $0.item, minute: airing($0.item, date)) }
                .sorted { lhs, rhs in
                    switch (lhs.minute, rhs.minute) {
                    case let (l?, r?) where l != r:
                        return l < r
                    case (_?, nil):
                        return true
                    case (nil, _?):
                        return false
                    default:
                        return lhs.offset < rhs.offset
                    }
                }
                .map(\.item)
            return ScheduleDayGroup(daysUntil: bucket.daysUntil, date: date, items: sortedItems)
        }
}
