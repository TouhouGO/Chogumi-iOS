import ChogumiModel
import Foundation
import SwiftUI

/// 小组件视觉布局常量与明暗主题色桥接（集中收口，避免小组件视图散落魔法数字）。
public enum WidgetLayoutMetrics {
    /// 「待看」各尺寸严格整行上限（小 2、中 3、大 5，条目不足少画，绝不裁切半行）。
    public static let toWatchSmallMaxRows = 2
    public static let toWatchMediumMaxRows = 3
    public static let toWatchLargeMaxRows = 5

    public static let mediumSidebarWidth: CGFloat = 78
    public static let headerBadgeSide: CGFloat = 28
    public static let emptyBadgeSide: CGFloat = 38
    public static let checkCircleSide: CGFloat = 22
    public static let checkCircleStrokeWidth: CGFloat = 1.6
    public static let rowSeparatorLeadingInset: CGFloat = 30
    /// 列表行勾选控件的横向命中热区宽度（22pt 视觉圆环左对齐 + 8pt 右侧热区吸收行间距，零像素改变原有视觉排布）。
    public static let checkHitWidth: CGFloat = rowSeparatorLeadingInset
    public static let largeCoverWidth: CGFloat = 28
    public static let largeCoverHeight: CGFloat = 38
    public static let largeCoverCornerRadius: CGFloat = 5
    public static let rowMinHeightCompact: CGFloat = 36
    public static let rowMinHeightRegular: CGFloat = 42
    public static let thumbnailMaxPixelSize: CGFloat = 120
    public static let posterMaxPixelSize: CGFloat = 510

    /// 列表行勾选控件的纵向命中热区高度（贴合整行高度而不扩张小/中/大尺寸 6.1 英寸垂直预算）。
    public static func checkHitHeight(compact: Bool) -> CGFloat {
        compact ? rowMinHeightCompact : rowMinHeightRegular
    }

    /// 勾选圈上下热区内边距，使 22pt 圆环在整行热区内严格垂直居中而非顶对齐。
    public static func checkVerticalPadding(compact: Bool) -> CGFloat {
        max(0, (checkHitHeight(compact: compact) - checkCircleSide) / 2)
    }

    /// 勾选圈右侧热区内边距，吸收行内左间距且不改变右侧文本起止坐标。
    public static let checkTrailingPadding: CGFloat = max(0, checkHitWidth - checkCircleSide)

    public static func accentPair(from palette: ChogumiThemePalette) -> WidgetAccentPair {
        WidgetAccentPair(
            light: rgba(from: palette.light.accent),
            dark: rgba(from: palette.dark.accent),
            onLight: rgba(from: palette.light.onAccent),
            onDark: rgba(from: palette.dark.onAccent)
        )
    }

    public static func resolvedAccentColor(
        _ pair: WidgetAccentPair,
        colorScheme: ColorScheme
    ) -> Color {
        let rgba = colorScheme == .dark ? pair.dark : pair.light
        return Color(
            Color.Resolved(
                colorSpace: .sRGB,
                red: Float(rgba.red),
                green: Float(rgba.green),
                blue: Float(rgba.blue),
                opacity: Float(rgba.opacity)
            )
        )
    }

    public static func resolvedOnAccentColor(
        _ pair: WidgetAccentPair,
        colorScheme: ColorScheme
    ) -> Color {
        let rgba = colorScheme == .dark ? pair.onDark : pair.onLight
        return Color(
            Color.Resolved(
                colorSpace: .sRGB,
                red: Float(rgba.red),
                green: Float(rgba.green),
                blue: Float(rgba.blue),
                opacity: Float(rgba.opacity)
            )
        )
    }

    private static func rgba(from resolved: Color.Resolved) -> WidgetRGBA {
        WidgetRGBA(
            red: Double(resolved.red),
            green: Double(resolved.green),
            blue: Double(resolved.blue),
            opacity: Double(resolved.opacity)
        )
    }
}

/// 小组件全套文案与 SF Symbols 真源（零中点分隔符，统一中文标点与中西文空格）。
public enum WidgetCopy {
    public static let toWatchDisplayName = "待看"
    public static let toWatchDescription = "在主屏幕与锁屏查看待看剧集，轻点勾选圈直接标记看完下一话。"
    public static let toWatchLabel = "待看"
    public static let airedTodayHeader = "今天更新"
    public static let backlogHeader = "可以补"

    public static let signedOutPrompt = "登录 Bangumi 后显示你的待看"
    public static let unreadablePrompt = "暂时读不出来，打开 Chogumi 重试"
    public static let emptyTitle = "还没有在看的作品"
    public static let emptySubtitle = "在条目页标为在看后会出现在这里"
    public static let caughtUpTitle = "都追上了"
    public static let authExpiredSubtitle = "登录已过期，打开 Chogumi"

    public static func failureSubtitle(episodeLabel: String, kind: WidgetWriteFailureKind) -> String {
        switch kind {
        case .authExpired:
            authExpiredSubtitle
        case .network, .other:
            "\(episodeLabel)没同步上，点圈重试"
        }
    }

    public static func caughtUpNextSubtitle(_ preview: WidgetAiringPreview) -> String {
        var parts = ["下一话", preview.timeLabel, preview.title]
        if let episodeLabel = preview.episodeLabel, !episodeLabel.isEmpty {
            parts.append(episodeLabel)
        }
        return parts.joined(separator: " ")
    }

    public static func largeRowSubtitle(
        item: WidgetToWatchItem,
        nowMillis: Int64,
        timeZone: TimeZone
    ) -> String {
        switch item.group {
        case .airedToday:
            if let airedAtMillis = item.airedAtMillis, airedAtMillis <= nowMillis {
                let relative = ChogumiTextFormatting.relativeTimeText(
                    millis: airedAtMillis,
                    nowMillis: nowMillis,
                    timeZone: timeZone
                )
                if !relative.isEmpty, relative != "刚刚" {
                    return "\(item.episodeLabel)，\(relative)更新"
                }
                return "\(item.episodeLabel)，今天更新"
            }
            return item.episodeLabel
        case .backlog:
            if item.backlogCount > 1 {
                return "\(item.episodeLabel)，还剩 \(String(item.backlogCount)) 集"
            }
            return item.episodeLabel
        }
    }

    public static func accessoryRectangularHeader(remainingSubjectCount: Int) -> String {
        "待看 \(String(max(0, remainingSubjectCount))) 部"
    }

    public static func markWatchedAccessibilityLabel(title: String, episodeLabel: String) -> String {
        "标记\(title)\(episodeLabel)为已看"
    }

    public static func retryAccessibilityLabel(title: String, episodeLabel: String) -> String {
        "重试标记\(title)\(episodeLabel)"
    }
}

/// 经 SDK 核验的小组件专用 SF Symbols 名称真源。
public enum WidgetSymbols {
    public static let tv = "tv.fill"
    public static let circle = "circle"
    public static let checkmark = "checkmark"
    public static let failure = "exclamationmark.circle.fill"
    public static let play = "play.fill"
    public static let calendar = "calendar"
    public static let bell = "bell.fill"
}

/// 「待看」大尺寸小组件严格整行切片投影（合计不超过 `maxRows`，空组不展示分组抬头）。
public struct WidgetToWatchLargeSlice: Sendable, Equatable {
    public let airedToday: [WidgetToWatchItem]
    public let backlog: [WidgetToWatchItem]

    public var isEmpty: Bool {
        airedToday.isEmpty && backlog.isEmpty
    }

    public init(airedToday: [WidgetToWatchItem], backlog: [WidgetToWatchItem]) {
        self.airedToday = airedToday
        self.backlog = backlog
    }

    public static func make(
        from items: [WidgetToWatchItem],
        maxRows: Int = WidgetLayoutMetrics.toWatchLargeMaxRows
    ) -> WidgetToWatchLargeSlice {
        guard maxRows > 0 else {
            return WidgetToWatchLargeSlice(airedToday: [], backlog: [])
        }
        let todayItems = items.filter { $0.group == .airedToday }
        let backlogItems = items.filter { $0.group == .backlog }
        let takenToday = Array(todayItems.prefix(maxRows))
        let remaining = max(0, maxRows - takenToday.count)
        let takenBacklog = Array(backlogItems.prefix(remaining))
        return WidgetToWatchLargeSlice(airedToday: takenToday, backlog: takenBacklog)
    }
}

/// 供小组件库预览与首次加载占用的静态样例快照（不含真实用户数据）。
public enum WidgetPlaceholderFixtures {
    public static func toWatchSnapshot(nowMillis: Int64 = 1_764_590_400_000) -> WidgetSnapshot {
        let items: [WidgetToWatchItem] = [
            WidgetToWatchItem(
                subjectId: 400602,
                title: "葬送的芙莉莲",
                episodeId: 120001,
                episodeLabel: "第 12 集",
                group: .airedToday,
                airedAtMillis: nowMillis - 30 * 60 * 1000,
                backlogCount: 1,
                watchedCount: 11,
                totalCount: 28,
                coverFile: nil,
                isNsfw: false,
                routeURL: WidgetShared.openAppURLString
            ),
            WidgetToWatchItem(
                subjectId: 425998,
                title: "药屋少女的呢喃",
                episodeId: 120002,
                episodeLabel: "第 6 集",
                group: .backlog,
                airedAtMillis: nil,
                backlogCount: 3,
                watchedCount: 5,
                totalCount: 24,
                coverFile: nil,
                isNsfw: false,
                routeURL: WidgetShared.openAppURLString
            ),
            WidgetToWatchItem(
                subjectId: 328609,
                title: "孤独摇滚！",
                episodeId: 120003,
                episodeLabel: "第 3 集",
                group: .backlog,
                airedAtMillis: nil,
                backlogCount: 1,
                watchedCount: 2,
                totalCount: 12,
                coverFile: nil,
                isNsfw: false,
                routeURL: WidgetShared.openAppURLString
            ),
            WidgetToWatchItem(
                subjectId: 389772,
                title: "迷宫饭",
                episodeId: 120004,
                episodeLabel: "第 21 集",
                group: .backlog,
                airedAtMillis: nil,
                backlogCount: 2,
                watchedCount: 20,
                totalCount: 24,
                coverFile: nil,
                isNsfw: false,
                routeURL: WidgetShared.openAppURLString
            ),
        ]
        return WidgetSnapshot(
            generatedAtMillis: nowMillis,
            account: .signedIn(userId: 1, generation: 1),
            accent: .defaultCobalt,
            homeURL: WidgetShared.openAppURLString,
            calendarURL: WidgetShared.openAppURLString,
            toWatchFrames: [
                WidgetToWatchFrame(
                    validFromMillis: nowMillis,
                    items: items,
                    remainingEpisodes: 7,
                    watchedTodayCount: 2,
                    hasAnyDoingSubjects: true,
                    caughtUpNext: nil
                ),
            ],
            airingDays: [],
            continueCandidates: [],
            pendingEpisodes: [],
            failures: []
        )
    }
}
