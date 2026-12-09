import Foundation

public extension WidgetAiringEntry {
    /// 条目是否拥有已知精确开播时刻（空 `timeLabel` 代表时刻待定，其 `airAtMillis` 仅为 12:00 占位）。
    var hasKnownTime: Bool {
        !timeLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// 仅对拥有已知开播时刻的条目判定是否已到点开播（`airAtMillis <= nowMillis`）。
    func isAired(atMillis nowMillis: Int64) -> Bool {
        hasKnownTime && airAtMillis <= nowMillis
    }
}

/// 「放送」小组件的时间线排程规划结果（纯值类型，供 `AiringTimelineProvider` 与模型单测共同消费）。
public struct WidgetAiringTimelinePlan: Sendable, Equatable, Hashable {
    /// 按升序排列的时间线条目时刻（毫秒，首元素恒为 `nowMillis`）。
    public let entryTimestampsMillis: [Int64]
    /// 供 `Timeline(entries:policy: .after(...))` 使用的下次重载时刻（毫秒）。
    public let reloadAtMillis: Int64

    public init(entryTimestampsMillis: [Int64], reloadAtMillis: Int64) {
        self.entryTimestampsMillis = entryTimestampsMillis
        self.reloadAtMillis = reloadAtMillis
    }
}

/// 「放送」小组件纯时间线边界计算器：
/// - 在当前时刻、每一条未来已知开播时刻（用于已播变淡与切换倒计时目标）以及每个北京时间 `04:00` 切日边界生成条目；
/// - 存在未来边界时在末条时刻触发重载（`.after(lastEntry)`），无未来边界时退回 6 小时后重载（`.after(now + 6h)`）。
public enum WidgetAiringTimelinePlanner {
    public static let defaultReloadIntervalMillis: Int64 = 6 * 60 * 60 * 1000
    public static let maxTimelineEntries = 64

    private static let fourAMMinute = AiringMinute(minutes: airingDayStartMinute)

    /// 计算给定放送日 `day` 的北京时间 `04:00` 起算时刻（UTC epoch 毫秒）。
    public static func airingDayStartMillis(for day: BangumiSite.CalendarDay) -> Int64 {
        airingMillisOf(date: day, minute: fourAMMinute)
    }

    /// 按北京时间 `04:00` 切日口径定位 `nowMillis` 对应的放送日条目集合。
    public static func activeAiringDay(
        in airingDays: [WidgetAiringDay],
        atMillis nowMillis: Int64
    ) -> WidgetAiringDay? {
        let currentDay = airingDate(atMillis: nowMillis)
        return airingDays.first { $0.day == currentDay }
    }

    /// 计算从 `nowMillis` 起的所有时间线条目时刻与重载策略时刻。
    public static func plan(
        airingDays: [WidgetAiringDay],
        nowMillis: Int64,
        maxEntries: Int = maxTimelineEntries
    ) -> WidgetAiringTimelinePlan {
        let effectiveCap = max(1, maxEntries)
        var futureBoundaries = Set<Int64>()

        let sortedDays = airingDays.sorted { $0.day < $1.day }
        for airingDay in sortedDays {
            let dayRolloverMillis = airingDayStartMillis(for: airingDay.day)
            if dayRolloverMillis > nowMillis {
                futureBoundaries.insert(dayRolloverMillis)
            }
            for entry in airingDay.entries where entry.hasKnownTime && entry.airAtMillis > nowMillis {
                futureBoundaries.insert(entry.airAtMillis)
            }
        }

        if let lastDay = sortedDays.last {
            let afterLastDayRollover = airingDayStartMillis(for: lastDay.day.addingDays(1))
            if afterLastDayRollover > nowMillis {
                futureBoundaries.insert(afterLastDayRollover)
            }
        }

        let sortedFuture = futureBoundaries.sorted()
        let allowedFutureCount = max(0, effectiveCap - 1)
        var timestamps: [Int64] = [nowMillis]
        timestamps.reserveCapacity(1 + min(sortedFuture.count, allowedFutureCount))
        timestamps.append(contentsOf: sortedFuture.prefix(allowedFutureCount))

        let reloadAtMillis: Int64
        if timestamps.count > 1, let lastMillis = timestamps.last {
            reloadAtMillis = lastMillis
        } else {
            reloadAtMillis = nowMillis + defaultReloadIntervalMillis
        }

        return WidgetAiringTimelinePlan(
            entryTimestampsMillis: timestamps,
            reloadAtMillis: reloadAtMillis
        )
    }
}
