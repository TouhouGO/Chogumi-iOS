import ChogumiModel
import Foundation

// MARK: - 系统通知设置项展示文案

public extension CommunityCheckInterval {
    nonisolated var displayLabel: String {
        switch self {
        case .minutes15: "15 分钟"
        case .minutes30: "30 分钟"
        case .hour1: "1 小时"
        case .hours3: "3 小时"
        }
    }
}

public extension AiringReminderMode {
    nonisolated var displayLabel: String {
        switch self {
        case .atAiring: "开播时"
        case .daily: "每天定时"
        }
    }
}

public extension NoticeChannel {
    nonisolated var displayLabel: String {
        switch self {
        case .reply: "回复"
        case .mention: "提到我"
        case .friend: "好友"
        case .message: "短信"
        case .other: "其他"
        case .airing: "放送"
        }
    }
}

// MARK: - 系统通知标识符与线程分组常量

public enum SystemNotificationIdentifiers {
    public static let backgroundRefreshTaskId = "io.github.touhougo.chogumi.notifications.refresh"

    public static let noticeCategoryId = "chogumi.notice"
    public static let messageCategoryId = "chogumi.message"
    public static let airingCategoryId = "chogumi.airing"
    public static let airingWatchedCategoryId = "chogumi.airing.watched"
    public static let airingDigestCategoryId = "chogumi.airing.digest"

    public static let markReadActionId = "chogumi.action.markRead"
    public static let markWatchedActionId = "chogumi.action.markWatched"

    public static let noticePrefix = "notice."
    public static let messageIdentifier = "message.summary"
    public static let airingPrefix = "airing."
    public static let airingDigestPrefix = "airing_digest."

    public static func noticeIdentifier(id: Int) -> String {
        "\(noticePrefix)\(id)"
    }

    public static func noticeId(fromIdentifier identifier: String) -> Int? {
        guard identifier.hasPrefix(noticePrefix) else { return nil }
        return Int(identifier.dropFirst(noticePrefix.count))
    }

    public static func airingIdentifier(
        accountId: Int,
        date: BangumiSite.CalendarDay,
        subjectId: Int
    ) -> String {
        "\(airingPrefix)\(accountId).\(date.isoDateString).\(subjectId)"
    }

    public static func airingDigestIdentifier(
        accountId: Int,
        date: BangumiSite.CalendarDay
    ) -> String {
        "\(airingDigestPrefix)\(accountId).\(date.isoDateString)"
    }

    /// 解析放送提醒（`airing.<accountId>.<YYYY-MM-DD>.<subjectId>`）与每日汇总（`airing_digest.<accountId>.<YYYY-MM-DD>`，汇总记为 `subjectId = 0`）。
    public static func airingEntry(
        fromIdentifier identifier: String
    ) -> (accountId: Int, dateISO: String, subjectId: Int)? {
        if identifier.hasPrefix(airingPrefix) {
            let rest = identifier.dropFirst(airingPrefix.count)
            let parts = rest.split(separator: ".", omittingEmptySubsequences: false)
            guard parts.count == 3,
                  let accountId = Int(parts[0]),
                  let subjectId = Int(parts[2]) else {
                return nil
            }
            return (accountId: accountId, dateISO: String(parts[1]), subjectId: subjectId)
        }
        if identifier.hasPrefix(airingDigestPrefix) {
            let rest = identifier.dropFirst(airingDigestPrefix.count)
            let parts = rest.split(separator: ".", omittingEmptySubsequences: false)
            guard parts.count == 2,
                  let accountId = Int(parts[0]) else {
                return nil
            }
            return (accountId: accountId, dateISO: String(parts[1]), subjectId: 0)
        }
        return nil
    }

    public static func isCommunityIdentifier(_ identifier: String) -> Bool {
        identifier.hasPrefix(noticePrefix) || identifier == messageIdentifier
    }

    public static func isAiringIdentifier(_ identifier: String) -> Bool {
        identifier.hasPrefix(airingPrefix) || identifier.hasPrefix(airingDigestPrefix)
    }

    public static func threadIdentifier(for channel: NoticeChannel) -> String {
        "chogumi.thread.\(channel.rawValue)"
    }
}

// MARK: - 通知文本构造纯函数（严格使用「集」且禁用中点分隔符）

public struct SystemNotificationText: Sendable, Equatable {
    public let title: String
    public let body: String

    public init(title: String, body: String) {
        self.title = title
        self.body = body
    }
}

public enum SystemNotificationCopy {
    public static let markReadActionTitle = "标为已读"
    public static let markWatchedActionTitle = "看过了"
    public static let unknownTimeLabel = "时间待定"

    public static func communityNotice(_ notice: NoticeBo) -> SystemNotificationText {
        let sender = notice.sender.displayName
        let action = notice.kind.actionLabel
        let trimmedTitle = notice.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = trimmedTitle.isEmpty ? action : "\(action)\n「\(trimmedTitle)」"
        return SystemNotificationText(title: sender, body: body)
    }

    public static func unreadMessages(count: Int) -> SystemNotificationText {
        let safeCount = max(1, count)
        return SystemNotificationText(
            title: "\(safeCount) 封未读短信",
            body: "轻点查看站内短信"
        )
    }

    public static func airingReminder(_ reminder: AiringReminder) -> SystemNotificationText {
        let title = reminder.subject.displayName
        let sort = reminder.episode.map { formatEpisodeSort($0.sort) }
        let time = reminder.airing?.label
        let body: String
        switch (sort, time) {
        case let (s?, t?):
            body = "第 \(s) 集 \(t) 开播"
        case let (s?, nil):
            body = "第 \(s) 集 今天更新"
        case let (nil, t?):
            body = "\(t) 开播"
        case (nil, nil):
            body = "今天更新"
        }
        return SystemNotificationText(title: title, body: body)
    }

    public static func airingDigest(_ reminders: [AiringReminder]) -> SystemNotificationText {
        let title = "今天要播 \(reminders.count) 部"
        let lines = reminders.map { reminder -> String in
            let time = reminder.airing?.label ?? unknownTimeLabel
            let name = reminder.subject.displayName
            if let episode = reminder.episode {
                return "\(time) \(name) 第 \(formatEpisodeSort(episode.sort)) 集"
            }
            return "\(time) \(name)"
        }
        return SystemNotificationText(title: title, body: lines.joined(separator: "\n"))
    }
}

// MARK: - 通知负载编解码（显式绑定账号与会话代数，杜绝跨账号或过期动作误写）

public enum SystemNotificationPayload: Sendable, Equatable {
    case notice(accountId: Int, sessionGeneration: Int64, noticeId: Int, routeURL: String?)
    case message(accountId: Int, sessionGeneration: Int64)
    case airing(accountId: Int, sessionGeneration: Int64, subjectId: Int, episodeId: Int?)
    case airingDigest(accountId: Int, sessionGeneration: Int64)

    private enum Keys {
        static let kind = "chogumi_kind"
        static let accountId = "chogumi_account_id"
        static let sessionGeneration = "chogumi_session_gen"
        static let noticeId = "chogumi_notice_id"
        static let routeURL = "chogumi_route_url"
        static let subjectId = "chogumi_subject_id"
        static let episodeId = "chogumi_episode_id"
    }

    private enum KindValue {
        static let notice = "notice"
        static let message = "message"
        static let airing = "airing"
        static let airingDigest = "airing_digest"
    }

    public var accountId: Int {
        switch self {
        case .notice(let accountId, _, _, _),
             .message(let accountId, _),
             .airing(let accountId, _, _, _),
             .airingDigest(let accountId, _):
            accountId
        }
    }

    public var sessionGeneration: Int64 {
        switch self {
        case .notice(_, let generation, _, _),
             .message(_, let generation),
             .airing(_, let generation, _, _),
             .airingDigest(_, let generation):
            generation
        }
    }

    public var isCommunity: Bool {
        switch self {
        case .notice, .message:
            true
        case .airing, .airingDigest:
            false
        }
    }

    public var canonicalKey: String {
        switch self {
        case .notice(let accountId, let sessionGeneration, let noticeId, let routeURL):
            "notice|\(accountId)|\(sessionGeneration)|\(noticeId)|\(routeURL ?? "")"
        case .message(let accountId, let sessionGeneration):
            "message|\(accountId)|\(sessionGeneration)"
        case .airing(let accountId, let sessionGeneration, let subjectId, let episodeId):
            "airing|\(accountId)|\(sessionGeneration)|\(subjectId)|\(episodeId.map(String.init) ?? "")"
        case .airingDigest(let accountId, let sessionGeneration):
            "airing_digest|\(accountId)|\(sessionGeneration)"
        }
    }

    public func toUserInfo() -> [String: Any] {
        switch self {
        case .notice(let accountId, let sessionGeneration, let noticeId, let routeURL):
            var dict: [String: Any] = [
                Keys.kind: KindValue.notice,
                Keys.accountId: accountId,
                Keys.sessionGeneration: sessionGeneration,
                Keys.noticeId: noticeId,
            ]
            if let routeURL, !routeURL.isEmpty {
                dict[Keys.routeURL] = routeURL
            }
            return dict
        case .message(let accountId, let sessionGeneration):
            return [
                Keys.kind: KindValue.message,
                Keys.accountId: accountId,
                Keys.sessionGeneration: sessionGeneration,
            ]
        case .airing(let accountId, let sessionGeneration, let subjectId, let episodeId):
            var dict: [String: Any] = [
                Keys.kind: KindValue.airing,
                Keys.accountId: accountId,
                Keys.sessionGeneration: sessionGeneration,
                Keys.subjectId: subjectId,
            ]
            if let episodeId, episodeId > 0 {
                dict[Keys.episodeId] = episodeId
            }
            return dict
        case .airingDigest(let accountId, let sessionGeneration):
            return [
                Keys.kind: KindValue.airingDigest,
                Keys.accountId: accountId,
                Keys.sessionGeneration: sessionGeneration,
            ]
        }
    }

    public static func from(userInfo: [AnyHashable: Any]) -> SystemNotificationPayload? {
        guard let kind = userInfo[Keys.kind] as? String,
              let accountId = intValue(userInfo[Keys.accountId]),
              let sessionGeneration = int64Value(userInfo[Keys.sessionGeneration]) else {
            return nil
        }
        switch kind {
        case KindValue.notice:
            guard let noticeId = intValue(userInfo[Keys.noticeId]), noticeId > 0 else { return nil }
            let routeURL = (userInfo[Keys.routeURL] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return .notice(
                accountId: accountId,
                sessionGeneration: sessionGeneration,
                noticeId: noticeId,
                routeURL: routeURL?.isEmpty == false ? routeURL : nil
            )
        case KindValue.message:
            return .message(accountId: accountId, sessionGeneration: sessionGeneration)
        case KindValue.airing:
            guard let subjectId = intValue(userInfo[Keys.subjectId]), subjectId > 0 else { return nil }
            let episodeId = intValue(userInfo[Keys.episodeId]).flatMap { $0 > 0 ? $0 : nil }
            return .airing(
                accountId: accountId,
                sessionGeneration: sessionGeneration,
                subjectId: subjectId,
                episodeId: episodeId
            )
        case KindValue.airingDigest:
            return .airingDigest(accountId: accountId, sessionGeneration: sessionGeneration)
        default:
            return nil
        }
    }

    private static func intValue(_ raw: Any?) -> Int? {
        if let value = raw as? Int { return value }
        if let value = raw as? Int64 { return Int(exactly: value) }
        if let number = raw as? NSNumber { return number.intValue }
        return nil
    }

    private static func int64Value(_ raw: Any?) -> Int64? {
        if let value = raw as? Int64 { return value }
        if let value = raw as? Int { return Int64(value) }
        if let number = raw as? NSNumber { return number.int64Value }
        return nil
    }
}

// MARK: - 每日定时时间换算辅助（供 SwiftUI DatePicker 绑定与文案展示）

public enum SettingsNotificationTimeFormatting {
    /// 将距当天 00:00 的分钟数（`0..<1440`）映射到给定参考日期当天本地时区的 `Date`（供 `DatePicker` 绑定）。
    public static func date(
        forMinuteOfDay minuteOfDay: Int,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> Date {
        let clamped = NotificationSettings.dailyMinuteOf(minuteOfDay)
        var comps = calendar.dateComponents([.year, .month, .day], from: referenceDate)
        comps.hour = clamped / 60
        comps.minute = clamped % 60
        comps.second = 0
        return calendar.date(from: comps) ?? referenceDate
    }

    /// 从 `DatePicker` 选中的本地 `Date` 提取 `0..<1440` 分钟数。
    public static func minuteOfDay(
        from date: Date,
        calendar: Calendar = .current
    ) -> Int {
        let comps = calendar.dateComponents([.hour, .minute], from: date)
        let minutes = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
        return NotificationSettings.dailyMinuteOf(minutes)
    }
}

// MARK: - 通知权限与后台刷新状态投影（与 SettingsNotificationsView 共用纯函数真源）

public enum SystemNotificationPermissionState: String, Sendable, Equatable {
    case notDetermined
    case denied
    case authorized
    case provisional
    case ephemeral

    public var isAllowed: Bool {
        switch self {
        case .authorized, .provisional, .ephemeral:
            true
        case .notDetermined, .denied:
            false
        }
    }
}

public enum SystemBackgroundRefreshState: String, Sendable, Equatable {
    case available
    case denied
    case restricted
}

public enum NotificationSettingsViewPolicy {
    public static func effectiveCommunityOn(
        settings: NotificationSettings,
        permission: SystemNotificationPermissionState,
        communityAvailable: Bool
    ) -> Bool {
        settings.community && permission.isAllowed && communityAvailable
    }

    public static func effectiveAiringOn(
        settings: NotificationSettings,
        permission: SystemNotificationPermissionState
    ) -> Bool {
        settings.airing && permission.isAllowed
    }

    public static func communitySubtitle(
        settings: NotificationSettings,
        permission: SystemNotificationPermissionState,
        communityAvailable: Bool
    ) -> String? {
        if !communityAvailable {
            return "专注模式开着"
        }
        if settings.community && !permission.isAllowed {
            return "系统里关掉了通知，点这里去打开"
        }
        return nil
    }

    public static func airingSubtitle(
        settings: NotificationSettings,
        permission: SystemNotificationPermissionState
    ) -> String? {
        if settings.airing && !permission.isAllowed {
            return "系统里关掉了通知，点这里去打开"
        }
        return nil
    }

    public static func backgroundRefreshSubtitle(for status: SystemBackgroundRefreshState) -> String? {
        switch status {
        case .available:
            nil
        case .denied:
            "系统已关闭后台 App 刷新，点这里去开启"
        case .restricted:
            "系统限制了后台 App 刷新"
        }
    }
}
