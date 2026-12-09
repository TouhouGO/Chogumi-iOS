import ChogumiModel
import Foundation
import SwiftUI

// MARK: - 单行元信息（宽字距留白，零中点分隔）

/// 单行多段元信息视图：各段之间仅使用约 1em 的宽字距空白分隔，不使用任何圆点分隔符，
/// 整行以单个 `Text` 渲染以保持中英文基线对齐。
public struct MetaText: View {
    /// 纯文本导出或测试断言使用的 1em 宽空白分隔符（U+2003 EM SPACE）。
    public nonisolated static let plainSeparator = "\u{2003}"

    private let parts: [String]
    private let font: Font
    private let color: Color
    private let lineLimit: Int?

    @ScaledMetric(relativeTo: .footnote) private var separatorKern: CGFloat = 9

    public init(
        _ parts: [String],
        font: Font = ChogumiTypography.meta,
        color: Color = ChogumiColors.inkSecondary,
        lineLimit: Int? = 1
    ) {
        self.parts = parts
        self.font = font
        self.color = color
        self.lineLimit = lineLimit
    }

    /// 将非空元信息段按 1em 宽空白拼接为纯文本；自动跳过空段与纯空白段。
    public nonisolated static func joined(_ parts: [String]) -> String {
        nonEmptyParts(parts).joined(separator: plainSeparator)
    }

    public var body: some View {
        let visible = Self.nonEmptyParts(parts)
        if !visible.isEmpty {
            Text(Self.attributedLine(visible, separatorKern: separatorKern))
                .font(font)
                .foregroundStyle(color)
                .lineLimit(lineLimit)
        }
    }

    private nonisolated static func nonEmptyParts(_ parts: [String]) -> [String] {
        parts.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    private static func attributedLine(_ parts: [String], separatorKern: CGFloat) -> AttributedString {
        var result = AttributedString()
        for (index, part) in parts.enumerated() {
            if index > 0 {
                var gap = AttributedString(" ")
                gap.kern = separatorKern
                result.append(gap)
            }
            result.append(AttributedString(part))
        }
        return result
    }
}

// MARK: - 文本与日期纯格式化

/// 全应用统一的 UI 文本、集数与日期纯格式化函数；所有依赖当前时刻与时区的函数均显式传参，
/// 不在内部读取系统墙钟，确保列表重算与单元测试完全确定。
public enum ChogumiTextFormatting {
    private static let minuteMillis: Int64 = 60_000
    private static let hourMillis: Int64 = 60 * minuteMillis
    private static let dayMillis: Int64 = 24 * hourMillis
    private static let weekMillis: Int64 = 7 * dayMillis

    /// 在中文汉字与 ASCII 拉丁字母或数字之间补一个半角空格；仅用于界面文案格式化，不改写服务端原文。
    public static func spacedCJK(_ text: String) -> String {
        guard !text.isEmpty else { return text }
        var output = String()
        output.reserveCapacity(text.count + 4)
        var previousLastScalar: Unicode.Scalar?

        for character in text {
            let scalars = character.unicodeScalars
            if let prev = previousLastScalar, let first = scalars.first {
                if (isCJK(prev) && isASCIILatinOrDigit(first))
                    || (isASCIILatinOrDigit(prev) && isCJK(first)) {
                    output.append(" ")
                }
            }
            output.append(character)
            previousLastScalar = scalars.last
        }
        return output
    }

    /// 进度计数文本（供 `Text(verbatim:)` 使用，不含千分位逗号）；总数未知（`<= 0`）时仅显示当前值。
    public static func episodeCountText(current: Int, total: Int) -> String {
        if total > 0 {
            return "\(String(current)) / \(String(total))"
        }
        return String(current)
    }

    /// 单集徽标编号文本（供 `Text(verbatim:)` 使用，不含千分位逗号），复用 `ChogumiModel.formatEpisodeSort`。
    public static func episodeBadgeText(_ sort: Double) -> String {
        guard sort.isFinite else { return "" }
        if sort >= Double(Int64.min), sort < Double(Int64.max) {
            return formatEpisodeSort(sort)
        }
        return String(sort)
    }

    /// 相对播出天数唯一映射：`0 -> "今天"`、`1 -> "明天"`、`n -> "\(n) 天后"`（负值 `-1 -> "昨天"`、`n < -1 -> "\(-n) 天前"`）。
    public static func dayOffsetLabel(daysUntil: Int) -> String {
        switch daysUntil {
        case 0:
            "今天"
        case 1:
            "明天"
        case -1:
            "昨天"
        case ..<(-1):
            "\(String(-daysUntil)) 天前"
        default:
            "\(String(daysUntil)) 天后"
        }
    }

    /// 剧集进度唯一文案（如 `"第 12 集"`、`"第 1024 集"`，不含千分位逗号）。
    public static func episodeProgressLabel(_ sort: Double) -> String {
        let number = episodeBadgeText(sort)
        guard !number.isEmpty else { return "" }
        return "第 \(number) 集"
    }

    /// 书籍进度唯一文案（如 `"第 5 话"`、`"第 3 卷"`，不含千分位逗号）。
    public static func bookProgressLabel(unit: BookUnit, value: Int) -> String {
        "第 \(String(value)) \(unit.displayLabel)"
    }

    /// 「月、日、星期」文案（如 `"9 月 30 日 周三"`），星期文案复用 `EpisodeDisplayText.weekdayLabel`。
    public static func formatMonthDay(day: BangumiSite.CalendarDay) -> String {
        let weekday = EpisodeDisplayText.weekdayLabel(day.isoWeekday)
        if weekday.isEmpty {
            return "\(String(day.month)) 月 \(String(day.day)) 日"
        }
        return "\(String(day.month)) 月 \(String(day.day)) 日 \(weekday)"
    }

    /// 过去日期文案：同一年输出 `"10 月 2 日"`，跨年输出 `"2024 年 3 月 2 日"`；无效时间戳（`<= 0`）返回空串。
    public static func formatPastDate(
        millis: Int64,
        nowMillis: Int64,
        timeZone: TimeZone
    ) -> String {
        guard millis > 0 else { return "" }
        let target = calendarComponents(atMillis: millis, timeZone: timeZone)
        let now = calendarComponents(atMillis: nowMillis, timeZone: timeZone)
        if target.year == now.year {
            return "\(String(target.month)) 月 \(String(target.day)) 日"
        }
        return "\(String(target.year)) 年 \(String(target.month)) 月 \(String(target.day)) 日"
    }

    /// 列表定宽对齐专用补零日期文案：同一年输出 `"MM-dd"`（如 `"04-20"`、`"11-14"`），
    /// 跨年输出 `"yyyy-MM-dd"`（如 `"2025-04-02"`）；无效时间戳（`<= 0`）返回空串。
    public static func formatTabularPastDate(
        millis: Int64,
        nowMillis: Int64,
        timeZone: TimeZone
    ) -> String {
        guard millis > 0 else { return "" }
        let target = calendarComponents(atMillis: millis, timeZone: timeZone)
        let now = calendarComponents(atMillis: nowMillis, timeZone: timeZone)
        let monthDay = "\(zeroPadded(target.month, width: 2))-\(zeroPadded(target.day, width: 2))"
        if target.year == now.year {
            return monthDay
        }
        return "\(zeroPadded(target.year, width: 4))-\(monthDay)"
    }

    /// 标准补零 ISO 日期文本（`"YYYY-MM-DD"`），与区域设置无关。
    public static func formatIsoDate(day: BangumiSite.CalendarDay) -> String {
        "\(zeroPadded(day.year, width: 4))-\(zeroPadded(day.month, width: 2))-\(zeroPadded(day.day, width: 2))"
    }

    /// 相对时间文案：`"刚刚"` / `"N 分钟前"` / `"N 小时前"` / `"昨天"` / `"N 天前"`，满 7 天落回 `formatPastDate`。
    /// 满 24 小时后按 `timeZone` 下的自然日差计算，避免夏令时 23/25 小时日误判天数；无效时间戳返回空串。
    public static func relativeTimeText(
        millis: Int64,
        nowMillis: Int64,
        timeZone: TimeZone
    ) -> String {
        resolveRelativeTimeText(
            millis: millis,
            nowMillis: nowMillis,
            timeZone: timeZone,
            pastDateFormatter: formatPastDate
        )
    }

    /// 列表定宽对齐专用相对时间文案：7 天内输出 `"刚刚"` / `"N 分钟前"` / `"N 小时前"` / `"昨天"` / `"N 天前"`，
    /// 满 7 天直接落回等宽补零日期 `formatTabularPastDate`（`"MM-dd"` / `"yyyy-MM-dd"`）；无效时间戳返回空串。
    public static func tabularRelativeTimeText(
        millis: Int64,
        nowMillis: Int64,
        timeZone: TimeZone
    ) -> String {
        resolveRelativeTimeText(
            millis: millis,
            nowMillis: nowMillis,
            timeZone: timeZone,
            pastDateFormatter: formatTabularPastDate
        )
    }

    private static func resolveRelativeTimeText(
        millis: Int64,
        nowMillis: Int64,
        timeZone: TimeZone,
        pastDateFormatter: (Int64, Int64, TimeZone) -> String
    ) -> String {
        guard millis > 0 else { return "" }
        let elapsed = nowMillis - millis
        if elapsed < minuteMillis {
            return "刚刚"
        }
        if elapsed < hourMillis {
            return "\(String(elapsed / minuteMillis)) 分钟前"
        }
        if elapsed >= weekMillis {
            return pastDateFormatter(millis, nowMillis, timeZone)
        }
        let dayDiff = calendarDayDifference(fromMillis: millis, toMillis: nowMillis, timeZone: timeZone)
        if elapsed < dayMillis || dayDiff <= 0 {
            return "\(String(elapsed / hourMillis)) 小时前"
        }
        if dayDiff == 1 {
            return "昨天"
        }
        if dayDiff >= 7 {
            return pastDateFormatter(millis, nowMillis, timeZone)
        }
        return "\(String(dayDiff)) 天前"
    }

    // MARK: 内部辅助

    private static func isCJK(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x3400...0x4DBF,
             0x4E00...0x9FFF,
             0xF900...0xFAFF,
             0x20000...0x2EBEF:
            return true
        default:
            return false
        }
    }

    private static func isASCIILatinOrDigit(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x30...0x39,
             0x41...0x5A,
             0x61...0x7A:
            return true
        default:
            return false
        }
    }

    private static func zeroPadded(_ value: Int, width: Int) -> String {
        let sign = value < 0 ? "-" : ""
        let raw = String(abs(value))
        if raw.count >= width {
            return sign + raw
        }
        return sign + String(repeating: "0", count: width - raw.count) + raw
    }

    private static func gregorianCalendar(in timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    private static func calendarComponents(
        atMillis millis: Int64,
        timeZone: TimeZone
    ) -> (year: Int, month: Int, day: Int) {
        let calendar = gregorianCalendar(in: timeZone)
        let date = Date(timeIntervalSince1970: TimeInterval(millis) / 1000.0)
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        return (
            year: comps.year ?? 1970,
            month: comps.month ?? 1,
            day: comps.day ?? 1
        )
    }

    private static func calendarDayDifference(
        fromMillis startMillis: Int64,
        toMillis endMillis: Int64,
        timeZone: TimeZone
    ) -> Int {
        let calendar = gregorianCalendar(in: timeZone)
        let start = calendarComponents(atMillis: startMillis, timeZone: timeZone)
        let end = calendarComponents(atMillis: endMillis, timeZone: timeZone)
        let startAnchor = calendar.date(
            from: DateComponents(year: start.year, month: start.month, day: start.day, hour: 12)
        ) ?? Date(timeIntervalSince1970: 0)
        let endAnchor = calendar.date(
            from: DateComponents(year: end.year, month: end.month, day: end.day, hour: 12)
        ) ?? Date(timeIntervalSince1970: 0)
        return calendar.dateComponents([.day], from: startAnchor, to: endAnchor).day ?? 0
    }
}
