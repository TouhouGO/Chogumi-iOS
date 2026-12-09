import Foundation

/// bgm.tv 站点域名、业务时区（北京时间）与显示时区定义。
public enum BangumiSite {
    public static let webBaseURL = URL(string: "https://bgm.tv")!
    public static let apiV0BaseURL = URL(string: "https://api.bgm.tv")!
    public static let nextAPIBaseURL = URL(string: "https://next.bgm.tv")!

    /// 业务口径时区（Asia/Shanghai）：「今天」、放送星期、播出日零点均按此计算，避免海外时区错判。
    public static let bangumiTimeZone = TimeZone(identifier: "Asia/Shanghai")!

    public struct CalendarDay: Codable, Sendable, Equatable, Hashable, Comparable {
        public let year: Int
        public let month: Int
        public let day: Int
        /// ISO 星期（1 = 周一 ... 7 = 周日）。
        public let isoWeekday: Int

        public init(year: Int, month: Int, day: Int, isoWeekday: Int) {
            self.year = year
            self.month = month
            self.day = day
            self.isoWeekday = isoWeekday
        }

        public init(year: Int, month: Int, day: Int) {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = BangumiSite.bangumiTimeZone
            let comps = DateComponents(year: year, month: month, day: day, hour: 12)
            let date = calendar.date(from: comps) ?? Date(timeIntervalSince1970: 0)
            let extracted = calendar.dateComponents([.year, .month, .day, .weekday], from: date)
            let gregorianWeekday = extracted.weekday ?? 1
            let iso = gregorianWeekday == 1 ? 7 : gregorianWeekday - 1
            self.year = extracted.year ?? year
            self.month = extracted.month ?? month
            self.day = extracted.day ?? day
            self.isoWeekday = iso
        }

        public static func < (lhs: CalendarDay, rhs: CalendarDay) -> Bool {
            if lhs.year != rhs.year { return lhs.year < rhs.year }
            if lhs.month != rhs.month { return lhs.month < rhs.month }
            return lhs.day < rhs.day
        }

        public func addingDays(_ days: Int) -> CalendarDay {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = BangumiSite.bangumiTimeZone
            let current = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))
                ?? Date(timeIntervalSince1970: 0)
            let shifted = calendar.date(byAdding: .day, value: days, to: current) ?? current
            let comps = calendar.dateComponents([.year, .month, .day, .weekday], from: shifted)
            let gregorianWeekday = comps.weekday ?? 1
            let iso = gregorianWeekday == 1 ? 7 : gregorianWeekday - 1
            return CalendarDay(
                year: comps.year ?? year,
                month: comps.month ?? month,
                day: comps.day ?? day,
                isoWeekday: iso
            )
        }

        /// 当前日期到 `other` 相差的天数（`other` 更晚为正）。
        public func daysUntil(_ other: CalendarDay) -> Int {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = BangumiSite.bangumiTimeZone
            let start = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))
                ?? Date(timeIntervalSince1970: 0)
            let end = calendar.date(from: DateComponents(year: other.year, month: other.month, day: other.day, hour: 12))
                ?? Date(timeIntervalSince1970: 0)
            return calendar.dateComponents([.day], from: start, to: end).day ?? 0
        }

        /// 该业务日 00:00:00（北京时间 UTC+8）对应的 epoch 毫秒。
        public var startOfDayMillis: Int64 {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = BangumiSite.bangumiTimeZone
            let date = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 0, minute: 0, second: 0))
                ?? Date(timeIntervalSince1970: 0)
            return Int64((date.timeIntervalSince1970 * 1000.0).rounded())
        }

        /// 补零 ISO 日期文本（如 `"2026-12-01"`）。
        public var isoDateString: String {
            let y = String(format: "%04d", year)
            let m = String(format: "%02d", month)
            let d = String(format: "%02d", day)
            return "\(y)-\(m)-\(d)"
        }

        /// 严格解析补零 ISO 日期 `YYYY-MM-DD`；拒绝非补零（如 `2026-7-4`）与非法日历日（如 `2026-02-30`）。
        public static func parseISODate(_ text: String) -> CalendarDay? {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.count == 10 else { return nil }
            let bytes = Array(trimmed.utf8)
            guard bytes[4] == UInt8(ascii: "-"), bytes[7] == UInt8(ascii: "-") else { return nil }
            for idx in [0, 1, 2, 3, 5, 6, 8, 9] {
                guard bytes[idx] >= UInt8(ascii: "0"), bytes[idx] <= UInt8(ascii: "9") else { return nil }
            }
            let yearStr = String(trimmed.prefix(4))
            let monthStart = trimmed.index(trimmed.startIndex, offsetBy: 5)
            let monthEnd = trimmed.index(monthStart, offsetBy: 2)
            let dayStart = trimmed.index(trimmed.startIndex, offsetBy: 8)
            guard let year = Int(yearStr),
                  let month = Int(trimmed[monthStart..<monthEnd]),
                  let day = Int(trimmed[dayStart...]),
                  (1...12).contains(month),
                  (1...31).contains(day) else {
                return nil
            }
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = BangumiSite.bangumiTimeZone
            let comps = DateComponents(year: year, month: month, day: day, hour: 12)
            guard let date = calendar.date(from: comps) else { return nil }
            let verified = calendar.dateComponents([.year, .month, .day, .weekday], from: date)
            guard verified.year == year, verified.month == month, verified.day == day else {
                return nil
            }
            let gregorianWeekday = verified.weekday ?? 1
            let iso = gregorianWeekday == 1 ? 7 : gregorianWeekday - 1
            return CalendarDay(year: year, month: month, day: day, isoWeekday: iso)
        }
    }

    public static func businessDate(atMillis millis: Int64) -> CalendarDay {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = bangumiTimeZone
        let date = Date(timeIntervalSince1970: TimeInterval(millis) / 1000.0)
        let components = calendar.dateComponents([.year, .month, .day, .weekday], from: date)
        let gregorianWeekday = components.weekday ?? 1
        let isoWeekday = gregorianWeekday == 1 ? 7 : gregorianWeekday - 1
        return CalendarDay(
            year: components.year ?? 1970,
            month: components.month ?? 1,
            day: components.day ?? 1,
            isoWeekday: isoWeekday
        )
    }

    /// 显示口径时区（跟随系统）：帖子、动态与加入日等「谁在何时做了什么」按观看者所在时区展示。
    public static var displayTimeZone: TimeZone {
        .autoupdatingCurrent
    }
}
