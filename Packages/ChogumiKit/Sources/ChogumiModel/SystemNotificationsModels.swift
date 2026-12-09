import Foundation

// MARK: - 系统通知偏好与提醒规则（全应用唯一纯函数真源）

/// 社区提醒后台检查最短间隔（分钟）；系统省电或后台预算受限时会自动向后顺延。
public enum CommunityCheckInterval: String, Codable, Sendable, Equatable, Hashable, CaseIterable, Identifiable {
    case minutes15 = "MINUTES_15"
    case minutes30 = "MINUTES_30"
    case hour1 = "HOUR_1"
    case hours3 = "HOURS_3"

    public static let `default`: CommunityCheckInterval = .minutes15

    public var id: Self { self }

    public var minutes: Int {
        switch self {
        case .minutes15: 15
        case .minutes30: 30
        case .hour1: 60
        case .hours3: 180
        }
    }

    public var seconds: TimeInterval {
        TimeInterval(minutes * 60)
    }
}

/// 放送提醒触发方式：按每部开播时刻逐条发送，或每天在本地选定时刻发送一条汇总。
public enum AiringReminderMode: String, Codable, Sendable, Equatable, Hashable, CaseIterable, Identifiable {
    case atAiring = "AT_AIRING"
    case daily = "DAILY"

    public var id: Self { self }
}

/// 系统通知的两类提醒设置（设置 › 通知）：
/// - 社区提醒：后台按 `interval` 轮询未读提醒（`/p1/notify`）与未读短信（`/json/notify`）；
/// - 放送提醒：基于本机缓存的放送表、时刻表与在追作品，按 `airingMode` 在开播时刻或每天 `dailyMinute` 排程提醒。
public struct NotificationSettings: Codable, Sendable, Equatable, Hashable {
    public static let defaultDailyMinute: Int = 9 * 60
    public static let minutesPerDay: Int = 24 * 60

    public var community: Bool
    public var interval: CommunityCheckInterval
    public var airing: Bool
    public var airingMode: AiringReminderMode
    /// 每天定时汇总的本地时刻（距设备本地 00:00 的分钟数，有效范围 `0..<1440`）。
    public var dailyMinute: Int

    public init(
        community: Bool = false,
        interval: CommunityCheckInterval = .default,
        airing: Bool = false,
        airingMode: AiringReminderMode = .atAiring,
        dailyMinute: Int = NotificationSettings.defaultDailyMinute
    ) {
        self.community = community
        self.interval = interval
        self.airing = airing
        self.airingMode = airingMode
        self.dailyMinute = Self.dailyMinuteOf(dailyMinute)
    }

    /// 校验持久化读回的汇总时刻：缺失或越界一律回落默认 `09:00`。
    public static func dailyMinuteOf(_ stored: Int?) -> Int {
        guard let stored, (0..<minutesPerDay).contains(stored) else {
            return defaultDailyMinute
        }
        return stored
    }

    private enum CodingKeys: String, CodingKey {
        case community
        case interval
        case airing
        case airingMode
        case dailyMinute
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.community = (try? container.decodeIfPresent(Bool.self, forKey: .community)) ?? false
        self.interval = (try? container.decodeIfPresent(String.self, forKey: .interval))
            .flatMap(CommunityCheckInterval.init(rawValue:)) ?? .default
        self.airing = (try? container.decodeIfPresent(Bool.self, forKey: .airing)) ?? false
        self.airingMode = (try? container.decodeIfPresent(String.self, forKey: .airingMode))
            .flatMap(AiringReminderMode.init(rawValue:)) ?? .atAiring
        let rawMinute = try? container.decodeIfPresent(Int.self, forKey: .dailyMinute)
        self.dailyMinute = Self.dailyMinuteOf(rawMinute)
    }
}

/// 系统通知语义分组（用于通知中心线程归组与语义标识）。
public enum NoticeChannel: String, Sendable, Equatable, Hashable, CaseIterable {
    case reply
    case mention
    case friend
    case message
    case other
    case airing
}

/// 50 种站内提醒到系统通知分组的全仓唯一映射。
public func noticeChannelOf(_ kind: NoticeKind) -> NoticeChannel {
    switch kind {
    case .groupTopicReply, .groupPostReply,
         .subjectTopicReply, .subjectPostReply,
         .characterTopicReply, .characterPostReply,
         .blogTopicReply, .blogPostReply,
         .episodeTopicReply, .episodePostReply,
         .indexComment, .indexReply, .personReply,
         .doujinClubTopicReply, .doujinClubPostReply, .doujinSubjectReply,
         .doujinEventTopicReply, .doujinEventPostReply,
         .timelineReply:
        return .reply

    case .groupMention, .subjectMention, .characterMention, .personMention,
         .indexMention, .timelineMention, .blogMention, .episodeMention,
         .doujinClubShoutboxMention, .doujinClubTopicMention, .doujinSubjectMention,
         .doujinEventTopicMention:
        return .mention

    case .requestFriend, .acceptFriend:
        return .friend

    case .unknown,
         .subjectPatchAccepted, .episodePatchAccepted,
         .subjectPatchRejected, .episodePatchRejected,
         .subjectPatchExpired, .episodePatchExpired,
         .characterPatchAccepted, .personPatchAccepted,
         .characterPatchRejected, .personPatchRejected,
         .characterPatchExpired, .personPatchExpired,
         .subjectPatchReply, .episodePatchReply,
         .characterPatchReply, .personPatchReply:
        return .other
    }
}

// MARK: - 社区提醒轮询状态机

/// 一轮社区提醒检查的计算结论：
/// - `post`：本轮应新投递给系统的提醒（按提醒 ID 升序）；
/// - `cancel`：通知中心仍挂着、但服务端已不再未读的提醒 ID（仅在未读页完整时计算）；
/// - `baseline`：下一轮比较基线（单调不降）；
/// - `deferred`：尚未成功交付系统但仍未读的提醒 ID 集合。
public struct NoticeRound: Sendable, Equatable {
    public let post: [NoticeBo]
    public let cancel: Set<Int>
    public let baseline: Int
    public let deferred: Set<Int>

    public init(post: [NoticeBo], cancel: Set<Int>, baseline: Int, deferred: Set<Int>) {
        self.post = post
        self.cancel = cancel
        self.baseline = baseline
        self.deferred = deferred
    }
}

/// 社区提醒单轮判定纯函数（单一真源）：
/// - `baseline == nil`（首次打开开关或切换账号）或 `suppress == true`（应用位于前台）：只推进基线，不弹旧未读；
/// - `isComplete == true`（`unread.count >= total`）时才用缺席证明已读，撤掉已读通知并清理已读的 `deferred`；
/// - 截断页（最多 40 条）绝不用缺席误撤旧通知。
public func noticeRoundOf(
    unread: [NoticeBo],
    baseline: Int?,
    shown: Set<Int>,
    suppress: Bool,
    isComplete: Bool,
    deferred: Set<Int>
) -> NoticeRound {
    let newest = max(baseline ?? 0, unread.map(\.id).max() ?? 0)
    let unreadIds = Set(unread.map(\.id))
    let cancel = isComplete ? shown.subtracting(unreadIds) : []
    let retained = isComplete ? deferred.intersection(unreadIds) : deferred
    guard let baseline, !suppress else {
        return NoticeRound(
            post: [],
            cancel: cancel,
            baseline: newest,
            deferred: retained.subtracting(unreadIds)
        )
    }
    let post = unread
        .filter { ($0.id > baseline || deferred.contains($0.id)) && !shown.contains($0.id) }
        .sorted { $0.id < $1.id }
    return NoticeRound(
        post: post,
        cancel: cancel,
        baseline: newest,
        deferred: retained.subtracting(shown)
    )
}

/// 未读站内短信单轮判定结论。
public enum MessageRound: Sendable, Equatable {
    case post(count: Int)
    case cancel
    case keep
}

/// 未读短信单轮判定纯函数：归零撤掉；首次记录或应用前台仅记数不发；未读条数增加时投递或刷新汇总通知。
public func messageRoundOf(count: Int, notified: Int?, suppress: Bool) -> MessageRound {
    if count <= 0 {
        return .cancel
    }
    guard let notified, !suppress else {
        return .keep
    }
    if count > notified {
        return .post(count: count)
    }
    return .keep
}

// MARK: - 放送提醒与多日排程状态机

/// 未公布精确开播时刻的作品在放送日中午 12:00（北京时间）提醒。
public let untimedAiringReminder = AiringMinute(minutes: 12 * 60)

/// 放送提醒补发宽限窗口（1 小时）：错过开播时刻超过此值不再补发。
public let airingReminderGraceMillis: Int64 = 60 * 60 * 1000

private let beijingFixedTimeZone = TimeZone(secondsFromGMT: 8 * 3600)!

/// 单部在追作品在某个放送日的提醒条目。
public struct AiringReminder: Sendable, Equatable, Hashable {
    public let subject: SubjectBo
    public let episode: EpisodeBo?
    public let airing: AiringMinute?

    public init(subject: SubjectBo, episode: EpisodeBo?, airing: AiringMinute?) {
        self.subject = subject
        self.episode = episode
        self.airing = airing
    }
}

/// 计算指定放送日 `date` 应在追提醒列表：仅取 `day.following`（已按开播时刻排序），
/// 并从 `followed` 匹配该日播出的正片集数（24:00 后的深夜番同时认可放送日与次日历日）。
public func airingRemindersOf(
    day: CalendarDaySections,
    followed: [FollowedWork],
    date: BangumiSite.CalendarDay
) -> [AiringReminder] {
    var episodesBySubject: [Int: [EpisodeBo]] = [:]
    episodesBySubject.reserveCapacity(followed.count)
    for work in followed {
        if let eps = work.episodes {
            episodesBySubject[work.subject.id] = eps
        }
    }
    let nextDay = date.addingDays(1)
    return day.following.map { entry in
        let isLateNight = entry.airing.map { $0.minutes >= NotificationSettings.minutesPerDay } ?? false
        let episode: EpisodeBo?
        if let eps = episodesBySubject[entry.subject.id],
           let upcoming = EpisodeTracking.nextUpcomingEpisode(episodes: eps, today: date),
           let airdate = EpisodeTracking.airdate(of: upcoming),
           airdate == date || (isLateNight && airdate == nextDay) {
            episode = upcoming
        } else {
            episode = nil
        }
        return AiringReminder(subject: entry.subject, episode: episode, airing: entry.airing)
    }
}

/// 计算放送日 `date` 内时刻 `minute`（距北京时间 00:00 的分钟数，可大于 1440）的 UTC epoch 毫秒。
public func airingMillisOf(date: BangumiSite.CalendarDay, minute: AiringMinute) -> Int64 {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = beijingFixedTimeZone
    let startDate = calendar.date(
        from: DateComponents(year: date.year, month: date.month, day: date.day, hour: 0, minute: 0, second: 0)
    ) ?? Date(timeIntervalSince1970: 0)
    let startMillis = Int64((startDate.timeIntervalSince1970 * 1000.0).rounded())
    return startMillis + Int64(minute.minutes) * 60_000
}

/// 计算单条放送提醒在放送日 `date` 的触发时刻（无时刻回落北京时间 12:00）。
public func airingReminderMillisOf(_ reminder: AiringReminder, date: BangumiSite.CalendarDay) -> Int64 {
    airingMillisOf(date: date, minute: reminder.airing ?? untimedAiringReminder)
}

/// 放送提醒在某一刻的即时触发结果。
public struct AiringSchedule: Sendable, Equatable {
    public let due: [AiringReminder]
    public let nextMillis: Int64?

    public init(due: [AiringReminder], nextMillis: Int64?) {
        self.due = due
        self.nextMillis = nextMillis
    }
}

/// 开播时提醒即时判定纯函数：已到点且未超过 1 小时宽限期的归入 `due`，其余最早一条归入 `nextMillis`。
public func airingScheduleOf(
    reminders: [AiringReminder],
    date: BangumiSite.CalendarDay,
    posted: Set<Int>,
    nowMillis: Int64
) -> AiringSchedule {
    let pending = reminders
        .filter { !posted.contains($0.subject.id) }
        .map { (reminder: $0, atMillis: airingReminderMillisOf($0, date: date)) }
        .filter { $0.atMillis >= nowMillis - airingReminderGraceMillis }
        .sorted { lhs, rhs in
            if lhs.atMillis != rhs.atMillis { return lhs.atMillis < rhs.atMillis }
            return lhs.reminder.subject.id < rhs.reminder.subject.id
        }
    return AiringSchedule(
        due: pending.filter { $0.atMillis <= nowMillis }.map(\.reminder),
        nextMillis: pending.first(where: { $0.atMillis > nowMillis })?.atMillis
    )
}

/// 每天定时汇总的上一次时刻（不晚于 `nowMillis`）；按本地日历日步进，正确处理夏令时 23/25 小时日。
public func lastDailyMillisOf(
    nowMillis: Int64,
    minuteOfDay: Int,
    timeZone: TimeZone
) -> Int64 {
    let clamped = NotificationSettings.dailyMinuteOf(minuteOfDay)
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    let nowDate = Date(timeIntervalSince1970: TimeInterval(nowMillis) / 1000.0)
    let todayComps = calendar.dateComponents([.year, .month, .day], from: nowDate)
    let todayTarget = dailyTargetDate(calendar: calendar, dayComponents: todayComps, minuteOfDay: clamped)
    let chosen: Date
    if todayTarget > nowDate,
       let yesterday = calendar.date(byAdding: .day, value: -1, to: nowDate) {
        let prevComps = calendar.dateComponents([.year, .month, .day], from: yesterday)
        chosen = dailyTargetDate(calendar: calendar, dayComponents: prevComps, minuteOfDay: clamped)
    } else {
        chosen = todayTarget
    }
    return Int64((chosen.timeIntervalSince1970 * 1000.0).rounded())
}

/// 每天定时汇总的下一次时刻（严格晚于 `nowMillis`）；按本地日历日步进，正确处理夏令时。
public func nextDailyMillisOf(
    nowMillis: Int64,
    minuteOfDay: Int,
    timeZone: TimeZone
) -> Int64 {
    let clamped = NotificationSettings.dailyMinuteOf(minuteOfDay)
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    let nowDate = Date(timeIntervalSince1970: TimeInterval(nowMillis) / 1000.0)
    let todayComps = calendar.dateComponents([.year, .month, .day], from: nowDate)
    let todayTarget = dailyTargetDate(calendar: calendar, dayComponents: todayComps, minuteOfDay: clamped)
    let chosen: Date
    if todayTarget > nowDate {
        chosen = todayTarget
    } else if let tomorrow = calendar.date(byAdding: .day, value: 1, to: nowDate) {
        let nextComps = calendar.dateComponents([.year, .month, .day], from: tomorrow)
        chosen = dailyTargetDate(calendar: calendar, dayComponents: nextComps, minuteOfDay: clamped)
    } else {
        chosen = todayTarget.addingTimeInterval(86_400)
    }
    return Int64((chosen.timeIntervalSince1970 * 1000.0).rounded())
}

private func dailyTargetDate(
    calendar: Calendar,
    dayComponents: DateComponents,
    minuteOfDay: Int
) -> Date {
    let hour = minuteOfDay / 60
    let minute = minuteOfDay % 60
    var target = DateComponents()
    target.year = dayComponents.year
    target.month = dayComponents.month
    target.day = dayComponents.day
    target.hour = hour
    target.minute = minute
    target.second = 0
    if let exact = calendar.date(from: target) {
        return exact
    }
    // 极少数夏令时春跳缺口（如 02:30 不存在）：按系统规则向后寻找最近合法时刻。
    var noon = DateComponents()
    noon.year = dayComponents.year
    noon.month = dayComponents.month
    noon.day = dayComponents.day
    noon.hour = 0
    noon.minute = 0
    let dayStart = calendar.date(from: noon) ?? Date(timeIntervalSince1970: 0)
    return calendar.nextDate(
        after: dayStart.addingTimeInterval(-1),
        matching: DateComponents(hour: hour, minute: minute, second: 0),
        matchingPolicy: .nextTimePreservingSmallerComponents
    ) ?? dayStart.addingTimeInterval(TimeInterval(minuteOfDay * 60))
}

// MARK: - iOS 本地滚动排程规划（严格受控在系统 64 条上限内）

/// 计划写入 iOS 本地通知中心的一条开播提醒。
public struct PlannedAiringNotification: Sendable, Equatable {
    public let accountId: Int
    public let date: BangumiSite.CalendarDay
    public let reminder: AiringReminder
    public let fireAtMillis: Int64
    /// 该集是否正对应条目「下一集」（允许在通知动作栏提供「看过了」快捷标记）。
    public let canMarkWatched: Bool

    public init(
        accountId: Int,
        date: BangumiSite.CalendarDay,
        reminder: AiringReminder,
        fireAtMillis: Int64,
        canMarkWatched: Bool
    ) {
        self.accountId = accountId
        self.date = date
        self.reminder = reminder
        self.fireAtMillis = fireAtMillis
        self.canMarkWatched = canMarkWatched
    }
}

/// 计划写入 iOS 本地通知中心的一条每日定时汇总提醒。
public struct PlannedDailyDigest: Sendable, Equatable {
    public let accountId: Int
    public let date: BangumiSite.CalendarDay
    public let reminders: [AiringReminder]
    public let fireAtMillis: Int64

    public init(
        accountId: Int,
        date: BangumiSite.CalendarDay,
        reminders: [AiringReminder],
        fireAtMillis: Int64
    ) {
        self.accountId = accountId
        self.date = date
        self.reminders = reminders
        self.fireAtMillis = fireAtMillis
    }
}

/// 已成功提交给系统的定时放送排程记录（用于系统按时触发并被用户划掉后，在 1 小时宽限期内准确识别为已触发而杜绝重复补发）。
public struct ScheduledAiringEntry: Codable, Sendable, Equatable, Hashable {
    public let accountId: Int
    public let dateISO: String
    public let subjectId: Int
    public let fireAtMillis: Int64

    public init(accountId: Int, dateISO: String, subjectId: Int, fireAtMillis: Int64) {
        self.accountId = accountId
        self.dateISO = dateISO
        self.subjectId = subjectId
        self.fireAtMillis = fireAtMillis
    }
}

/// 对账当日已发 / 已按时触发的放送提醒集合：
/// - `scheduledEntries` 中早于或等于 `nowMillis` 且已离开系统待发队列（`pendingSubjectIds`）的条目视为已由系统按时触发，即使已被用户划掉也计入 `newlyFired`；
/// - `deliveredSubjectIds` 同样视为已触发；仍在系统待发队列中的未来条目不计入 `effectivePosted`，以便重建滚动排程时按最新进度与标题原地刷新。
public func reconcileAiringPostedIds(
    accountId: Int,
    date: BangumiSite.CalendarDay,
    nowMillis: Int64,
    recordedPosted: Set<Int>,
    deliveredSubjectIds: Set<Int>,
    pendingSubjectIds: Set<Int>,
    scheduledEntries: [ScheduledAiringEntry]
) -> (effectivePosted: Set<Int>, newlyFired: Set<Int>) {
    let dateISO = date.isoDateString
    var firedFromSchedule: Set<Int> = []
    for entry in scheduledEntries where entry.accountId == accountId && entry.dateISO == dateISO {
        if entry.fireAtMillis <= nowMillis && !pendingSubjectIds.contains(entry.subjectId) {
            firedFromSchedule.insert(entry.subjectId)
        }
    }
    let confirmedDelivered = deliveredSubjectIds.union(firedFromSchedule)
    let newlyFired = confirmedDelivered.subtracting(recordedPosted)
    let effectivePosted = recordedPosted.union(confirmedDelivered)
    return (effectivePosted: effectivePosted, newlyFired: newlyFired)
}

/// 生成未来最多 7 天内的「开播时」本地提醒排程：
/// - 跳过已看过的目标集、当日已由账本标记发过的作品，以及不晚于 `nowMillis` 的过去时刻；
/// - 按触发时刻升序排列并受 `maxPendingCount`（默认 48，为社区通知留出充足余量）上限约束。
public func plannedAiringNotifications(
    accountId: Int,
    week: [Int: CalendarDaySections],
    followed: [FollowedWork],
    today: BangumiSite.CalendarDay,
    nowMillis: Int64,
    postedToday: Set<Int>,
    watchStatesBySubject: [Int: [Int: EpisodeStatus]],
    nextEpisodeIdBySubject: [Int: Int],
    horizonDays: Int = 7,
    maxPendingCount: Int = 48
) -> [PlannedAiringNotification] {
    guard horizonDays > 0, maxPendingCount > 0 else { return [] }
    var planned: [PlannedAiringNotification] = []
    for offset in 0..<horizonDays {
        let date = today.addingDays(offset)
        let daySections = week[date.isoWeekday] ?? .empty
        let reminders = airingRemindersOf(day: daySections, followed: followed, date: date)
        for reminder in reminders {
            if offset == 0, postedToday.contains(reminder.subject.id) {
                continue
            }
            if let episode = reminder.episode,
               watchStatesBySubject[reminder.subject.id]?[episode.id] == .done {
                continue
            }
            let fireAt = airingReminderMillisOf(reminder, date: date)
            guard fireAt > nowMillis else { continue }
            let canMarkWatched: Bool = if let episode = reminder.episode {
                nextEpisodeIdBySubject[reminder.subject.id] == episode.id
            } else {
                false
            }
            planned.append(
                PlannedAiringNotification(
                    accountId: accountId,
                    date: date,
                    reminder: reminder,
                    fireAtMillis: fireAt,
                    canMarkWatched: canMarkWatched
                )
            )
        }
    }
    planned.sort { lhs, rhs in
        if lhs.fireAtMillis != rhs.fireAtMillis { return lhs.fireAtMillis < rhs.fireAtMillis }
        return lhs.reminder.subject.id < rhs.reminder.subject.id
    }
    if planned.count > maxPendingCount {
        return Array(planned.prefix(maxPendingCount))
    }
    return planned
}

/// 生成未来最多 7 天内的「每天定时」本地汇总排程：
/// - 按设备时区日历日步进计算每次触发时刻，再映射至对应的北京时间 04:00 切日放送日；
/// - 跳过当日无在追更新的日期，以及当日已由账本标记发过的汇总（`digestSubjectId`）。
public func plannedDailyDigestNotifications(
    accountId: Int,
    week: [Int: CalendarDaySections],
    followed: [FollowedWork],
    minuteOfDay: Int,
    nowMillis: Int64,
    timeZone: TimeZone,
    postedTodayDate: BangumiSite.CalendarDay,
    postedToday: Set<Int>,
    digestSubjectId: Int = 0,
    horizonDays: Int = 7
) -> [PlannedDailyDigest] {
    guard horizonDays > 0 else { return [] }
    var cursorMillis = nowMillis
    var results: [PlannedDailyDigest] = []
    var scheduledDates: Set<BangumiSite.CalendarDay> = []
    for _ in 0..<horizonDays {
        let fireAt = nextDailyMillisOf(nowMillis: cursorMillis, minuteOfDay: minuteOfDay, timeZone: timeZone)
        cursorMillis = fireAt
        let broadcastDate = airingDate(atMillis: fireAt)
        guard !scheduledDates.contains(broadcastDate) else { continue }
        if broadcastDate == postedTodayDate, postedToday.contains(digestSubjectId) {
            continue
        }
        let daySections = week[broadcastDate.isoWeekday] ?? .empty
        let reminders = airingRemindersOf(day: daySections, followed: followed, date: broadcastDate)
        guard !reminders.isEmpty else { continue }
        scheduledDates.insert(broadcastDate)
        results.append(
            PlannedDailyDigest(
                accountId: accountId,
                date: broadcastDate,
                reminders: reminders,
                fireAtMillis: fireAt
            )
        )
    }
    return results
}

// MARK: - 定时放送排程差量比对（避免无关本地写入重复重建全部系统通知与临时附件）

/// 单条日历触发器的可比对规范键（按公历年月日时分秒与固定时区偏移比对）。
public struct AiringScheduledTriggerKey: Sendable, Equatable, Hashable {
    public let year: Int?
    public let month: Int?
    public let day: Int?
    public let hour: Int?
    public let minute: Int?
    public let second: Int?
    public let timeZoneSecondsFromGMT: Int?

    public init(
        year: Int?,
        month: Int?,
        day: Int?,
        hour: Int?,
        minute: Int?,
        second: Int?,
        timeZoneSecondsFromGMT: Int?
    ) {
        self.year = year
        self.month = month
        self.day = day
        self.hour = hour
        self.minute = minute
        self.second = second
        self.timeZoneSecondsFromGMT = timeZoneSecondsFromGMT
    }
}

/// 一条已排程或期望排程的放送本地通知摘要指纹（用于差量判定，跳过内容与触发器未变的重复 `UNUserNotificationCenter.add`）。
public struct AiringScheduledNotificationFingerprint: Sendable, Equatable, Hashable {
    public let identifier: String
    public let title: String
    public let body: String
    public let categoryIdentifier: String
    public let threadIdentifier: String
    public let payloadKey: String
    public let trigger: AiringScheduledTriggerKey
    public let hasAttachment: Bool

    public init(
        identifier: String,
        title: String,
        body: String,
        categoryIdentifier: String,
        threadIdentifier: String,
        payloadKey: String,
        trigger: AiringScheduledTriggerKey,
        hasAttachment: Bool
    ) {
        self.identifier = identifier
        self.title = title
        self.body = body
        self.categoryIdentifier = categoryIdentifier
        self.threadIdentifier = threadIdentifier
        self.payloadKey = payloadKey
        self.trigger = trigger
        self.hasAttachment = hasAttachment
    }

    public func matchesUnchanged(
        desired: AiringScheduledNotificationFingerprint,
        requiresAttachment: Bool
    ) -> Bool {
        identifier == desired.identifier
            && title == desired.title
            && body == desired.body
            && categoryIdentifier == desired.categoryIdentifier
            && threadIdentifier == desired.threadIdentifier
            && payloadKey == desired.payloadKey
            && trigger == desired.trigger
            && (!requiresAttachment || hasAttachment)
    }
}

/// 放送本地通知队列的最小更新差量：仅移除过期标识、仅重投新增或语义变动的通知。
public struct AiringScheduledNotificationDiff: Sendable, Equatable {
    public let staleIdentifiers: [String]
    public let identifiersToAdd: Set<String>

    public init(staleIdentifiers: [String], identifiersToAdd: Set<String>) {
        self.staleIdentifiers = staleIdentifiers
        self.identifiersToAdd = identifiersToAdd
    }
}

/// 比对系统当前待发放送通知与本轮期望排程，产出最小删除与最小重投集合。
public func diffAiringScheduledNotifications(
    existing: [String: AiringScheduledNotificationFingerprint],
    desired: [AiringScheduledNotificationFingerprint],
    requiresAttachmentByIdentifier: [String: Bool] = [:]
) -> AiringScheduledNotificationDiff {
    let desiredIds = Set(desired.map(\.identifier))
    let staleIdentifiers = existing.keys
        .filter { !desiredIds.contains($0) }
        .sorted()

    var identifiersToAdd = Set<String>()
    for item in desired {
        let requiresAttachment = requiresAttachmentByIdentifier[item.identifier] ?? false
        if let current = existing[item.identifier],
           current.matchesUnchanged(desired: item, requiresAttachment: requiresAttachment) {
            continue
        }
        identifiersToAdd.insert(item.identifier)
    }
    return AiringScheduledNotificationDiff(
        staleIdentifiers: staleIdentifiers,
        identifiersToAdd: identifiersToAdd
    )
}

/// 判断本次本地逐集状态变更的条目集合是否与本周在追放送作品存在交集。
public func airingWatchChangeAffectsFollowed(
    changedSubjectIds: Set<Int>,
    followed: [FollowedWork]
) -> Bool {
    guard !changedSubjectIds.isEmpty else { return false }
    return followed.contains { changedSubjectIds.contains($0.subject.id) }
}
