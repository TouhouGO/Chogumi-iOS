import ChogumiModel
import ChogumiUI
import SwiftUI
import WidgetKit

/// 「放送」小组件主入口视图：按家族分发主屏三尺寸与锁屏三尺寸，统一挂载系统 `containerBackground(for: .widget)`。
struct AiringWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family

    let entry: AiringEntry

    var body: some View {
        content
            .redacted(reason: entry.isPlaceholder ? .placeholder : [])
            .containerBackground(for: .widget) {
                Color(.systemBackground)
            }
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        case .systemSmall:
            AiringSmallView(entry: entry)
        case .systemMedium:
            AiringMediumView(entry: entry)
        case .systemLarge:
            AiringLargeView(entry: entry)
        case .accessoryCircular:
            AiringAccessoryCircularView(entry: entry)
        case .accessoryRectangular:
            AiringAccessoryRectangularView(entry: entry)
        case .accessoryInline:
            AiringAccessoryInlineView(entry: entry)
        default:
            AiringMediumView(entry: entry)
        }
    }
}

// MARK: - 小尺寸（日期 + 下一部实时倒计时，垂直预算受限时自适应收拢为整行）

private struct AiringSmallView: View {
    @Environment(\.colorScheme) private var colorScheme

    let entry: AiringEntry

    var body: some View {
        switch entry.state {
        case .unreadable(let accent, let openURL):
            ToWatchCenteredStateView(
                symbol: WidgetSymbols.failure,
                message: WidgetCopy.unreadablePrompt,
                accent: accent,
                compact: true
            )
            .widgetURL(openURL)

        case .ready(let payload):
            let accentColor = WidgetLayoutMetrics.resolvedAccentColor(payload.accent, colorScheme: colorScheme)
            let projection = payload.projection

            Group {
                if projection.smallRows.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        AiringSmallDateHeader(
                            weekdayLabel: projection.weekdayLabel,
                            dayNumber: projection.dayNumber,
                            accentColor: accentColor,
                            weekdayFont: ChogumiTypography.widgetLabel,
                            dayFont: ChogumiTypography.widgetDayNumber
                        )
                        Spacer(minLength: 0)
                        AiringEmptyTodayView(compact: true)
                    }
                } else if projection.smallRows.count == 1 {
                    ViewThatFits(in: .vertical) {
                        AiringSmallLayoutColumn(
                            projection: projection,
                            accent: payload.accent,
                            accentColor: accentColor,
                            calendarURL: payload.calendarURL,
                            weekdayFont: ChogumiTypography.widgetLabel,
                            dayFont: ChogumiTypography.widgetDayNumber,
                            rowLimit: 1
                        )
                        AiringSmallLayoutColumn(
                            projection: projection,
                            accent: payload.accent,
                            accentColor: accentColor,
                            calendarURL: payload.calendarURL,
                            weekdayFont: ChogumiTypography.widgetSectionHeader,
                            dayFont: ChogumiTypography.widgetCompactCount,
                            rowLimit: 1
                        )
                    }
                } else {
                    // Pro Max 呈现大号日期 + 2 整条；6.1 英寸自动收拢日期字阶保住 2 整条；超大字号降为 1 整条绝不半截裁切。
                    ViewThatFits(in: .vertical) {
                        AiringSmallLayoutColumn(
                            projection: projection,
                            accent: payload.accent,
                            accentColor: accentColor,
                            calendarURL: payload.calendarURL,
                            weekdayFont: ChogumiTypography.widgetSectionHeader,
                            dayFont: ChogumiTypography.heroTitle.monospacedDigit(),
                            rowLimit: WidgetAiringLayoutMetrics.smallMaxRows
                        )
                        AiringSmallLayoutColumn(
                            projection: projection,
                            accent: payload.accent,
                            accentColor: accentColor,
                            calendarURL: payload.calendarURL,
                            weekdayFont: ChogumiTypography.widgetSectionHeader,
                            dayFont: ChogumiTypography.widgetCompactCount,
                            rowLimit: WidgetAiringLayoutMetrics.smallMaxRows
                        )
                        AiringSmallLayoutColumn(
                            projection: projection,
                            accent: payload.accent,
                            accentColor: accentColor,
                            calendarURL: payload.calendarURL,
                            weekdayFont: ChogumiTypography.widgetSectionHeader,
                            dayFont: ChogumiTypography.widgetCompactCount,
                            rowLimit: 1
                        )
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .widgetURL(payload.calendarURL)
        }
    }
}

private struct AiringSmallDateHeader: View {
    let weekdayLabel: String
    let dayNumber: Int
    let accentColor: Color
    let weekdayFont: Font
    let dayFont: Font

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(weekdayLabel)
                .font(weekdayFont)
                .foregroundStyle(accentColor)
                .widgetAccentable()
                .lineLimit(1)

            Text(verbatim: String(dayNumber))
                .font(dayFont)
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
    }
}

private struct AiringSmallLayoutColumn: View {
    let projection: WidgetAiringDayProjection
    let accent: WidgetAccentPair
    let accentColor: Color
    let calendarURL: URL
    let weekdayFont: Font
    let dayFont: Font
    let rowLimit: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            AiringSmallDateHeader(
                weekdayLabel: projection.weekdayLabel,
                dayNumber: projection.dayNumber,
                accentColor: accentColor,
                weekdayFont: weekdayFont,
                dayFont: dayFont
            )
            .padding(.bottom, WidgetAiringLayoutMetrics.smallHeaderBottomSpacing)

            VStack(alignment: .leading, spacing: WidgetAiringLayoutMetrics.smallStripSpacing) {
                ForEach(projection.smallRows.prefix(rowLimit)) { row in
                    AiringEventStripRow(
                        row: row,
                        accent: accent,
                        fallbackURL: calendarURL,
                        style: .small
                    )
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

// MARK: - 中尺寸（日历式左右分栏，右栏严格整行呈现）

private struct AiringMediumView: View {
    @Environment(\.colorScheme) private var colorScheme

    let entry: AiringEntry

    var body: some View {
        switch entry.state {
        case .unreadable(let accent, let openURL):
            ToWatchCenteredStateView(
                symbol: WidgetSymbols.failure,
                message: WidgetCopy.unreadablePrompt,
                accent: accent,
                compact: false
            )
            .widgetURL(openURL)

        case .ready(let payload):
            let accentColor = WidgetLayoutMetrics.resolvedAccentColor(payload.accent, colorScheme: colorScheme)
            let projection = payload.projection

            HStack(alignment: .top, spacing: ChogumiSpacing.sm) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(projection.weekdayLabel)
                        .font(ChogumiTypography.widgetLabel)
                        .foregroundStyle(accentColor)
                        .widgetAccentable()
                        .lineLimit(1)

                    Text(verbatim: String(projection.dayNumber))
                        .font(ChogumiTypography.widgetDayNumber)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)

                    Spacer(minLength: ChogumiSpacing.xxs)

                    Text(projection.mediumSummary)
                        .font(ChogumiTypography.widgetRowSubtitle.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                        .minimumScaleFactor(0.85)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(width: WidgetAiringLayoutMetrics.mediumSidebarWidth, alignment: .leading)
                .frame(maxHeight: .infinity, alignment: .topLeading)

                if projection.mediumRows.isEmpty {
                    AiringEmptyTodayView(compact: false)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                } else {
                    AiringWholeRowsStack(
                        rows: projection.mediumRows,
                        accent: payload.accent,
                        fallbackURL: payload.calendarURL,
                        style: .medium,
                        spacing: WidgetAiringLayoutMetrics.mediumStripSpacing
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .widgetURL(payload.calendarURL)
        }
    }
}

// MARK: - 大尺寸（周一起 7 日周条 + 今日事件，严格整行呈现）

private struct AiringLargeView: View {
    @Environment(\.colorScheme) private var colorScheme

    let entry: AiringEntry

    var body: some View {
        switch entry.state {
        case .unreadable(let accent, let openURL):
            ToWatchCenteredStateView(
                symbol: WidgetSymbols.failure,
                message: WidgetCopy.unreadablePrompt,
                accent: accent,
                compact: false
            )
            .widgetURL(openURL)

        case .ready(let payload):
            let accentColor = WidgetLayoutMetrics.resolvedAccentColor(payload.accent, colorScheme: colorScheme)
            let projection = payload.projection

            VStack(alignment: .leading, spacing: WidgetAiringLayoutMetrics.largeSectionSpacing) {
                HStack(alignment: .firstTextBaseline, spacing: ChogumiSpacing.xs) {
                    Text(verbatim: projection.monthHeader)
                        .font(ChogumiTypography.cardTitle.monospacedDigit())
                        .foregroundStyle(accentColor)
                        .widgetAccentable()
                        .lineLimit(1)

                    if let weeklySummary = projection.weeklyFollowedSummary {
                        Text(weeklySummary)
                            .font(ChogumiTypography.meta.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 0)
                }

                AiringWeekStripView(
                    days: projection.weekStrip,
                    accent: payload.accent
                )

                Divider()

                VStack(alignment: .leading, spacing: WidgetAiringLayoutMetrics.largeTodayHeaderSpacing) {
                    Text(WidgetAiringCopy.todaySectionHeader)
                        .font(ChogumiTypography.widgetSectionHeader)
                        .foregroundStyle(.secondary)

                    if projection.largeRows.isEmpty {
                        Spacer(minLength: 0)
                        AiringEmptyTodayView(compact: false)
                        Spacer(minLength: 0)
                    } else {
                        AiringWholeRowsStack(
                            rows: projection.largeRows,
                            accent: payload.accent,
                            fallbackURL: payload.calendarURL,
                            style: .large,
                            spacing: WidgetAiringLayoutMetrics.largeStripSpacing
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .widgetURL(payload.calendarURL)
        }
    }
}

// MARK: - 锁屏圆形（铃铛 + 实时倒计时或下一部开播时刻）

private struct AiringAccessoryCircularView: View {
    let entry: AiringEntry

    var body: some View {
        switch entry.state {
        case .unreadable(_, let openURL):
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: WidgetSymbols.failure)
                    .font(ChogumiTypography.cardTitle)
            }
            .widgetURL(openURL)

        case .ready(let payload):
            let destinationURL = resolvedCircularURL(
                content: payload.projection.circular,
                fallback: payload.calendarURL
            )

            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: WidgetAiringLayoutMetrics.accessoryCircularSpacing) {
                    Image(systemName: WidgetSymbols.bell)
                        .font(ChogumiTypography.badge)
                        .widgetAccentable()

                    AiringCircularValueLabel(content: payload.projection.circular)
                }
                .padding(.horizontal, ChogumiSpacing.xxs)
            }
            .widgetURL(destinationURL)
        }
    }

    private func resolvedCircularURL(
        content: WidgetAiringCircularContent,
        fallback: URL
    ) -> URL {
        switch content {
        case .countdown(_, let urlString), .time(_, let urlString):
            return URL(string: urlString) ?? fallback
        case .empty:
            return fallback
        }
    }
}

private struct AiringCircularValueLabel: View {
    let content: WidgetAiringCircularContent

    var body: some View {
        switch content {
        case .countdown(let range, _):
            Text(timerInterval: range, countsDown: true)
                .font(ChogumiTypography.numericBadge)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .multilineTextAlignment(.center)

        case .time(let label, _):
            Text(verbatim: label)
                .font(ChogumiTypography.numericBadge)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .multilineTextAlignment(.center)

        case .empty:
            Text(verbatim: CalendarPresentation.unknownTimePlaceholder)
                .font(ChogumiTypography.numericBadge)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}

// MARK: - 锁屏矩形（三行：tv.fill + 时刻 / 标题 / 集数或在看人数）

private struct AiringAccessoryRectangularView: View {
    let entry: AiringEntry

    var body: some View {
        switch entry.state {
        case .unreadable(_, let openURL):
            VStack(alignment: .leading, spacing: WidgetAiringLayoutMetrics.accessoryRectangularSpacing) {
                HStack(spacing: ChogumiSpacing.xxs) {
                    Image(systemName: WidgetSymbols.failure)
                    Text(WidgetAiringCopy.displayName)
                }
                .font(ChogumiTypography.badge)
                .foregroundStyle(.secondary)
                .widgetAccentable()

                Text(WidgetCopy.unreadablePrompt)
                    .font(ChogumiTypography.widgetRowSubtitle)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .widgetURL(openURL)

        case .ready(let payload):
            if let featured = payload.projection.featured {
                let targetURL = URL(string: featured.destinationURLString) ?? payload.calendarURL
                let headerText = WidgetAiringCopy.accessoryRectangularHeader(
                    timeLabel: featured.formattedTimeLabel,
                    weekdayLabel: featured.weekdayLabel,
                    isToday: featured.isToday
                )

                VStack(alignment: .leading, spacing: WidgetAiringLayoutMetrics.accessoryRectangularSpacing) {
                    HStack(spacing: ChogumiSpacing.xxs) {
                        Image(systemName: WidgetSymbols.tv)
                        Text(verbatim: headerText)
                            .monospacedDigit()
                    }
                    .font(ChogumiTypography.badge)
                    .foregroundStyle(.secondary)
                    .widgetAccentable()

                    Text(featured.entry.title)
                        .font(ChogumiTypography.widgetRowTitle)
                        .lineLimit(1)
                        .widgetPrivacySensitive(featured.entry.isNsfw)

                    if let detail = featured.detailLabel {
                        Text(detail)
                            .font(ChogumiTypography.widgetRowSubtitle)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .widgetURL(targetURL)
            } else {
                VStack(alignment: .leading, spacing: WidgetAiringLayoutMetrics.accessoryRectangularSpacing) {
                    HStack(spacing: ChogumiSpacing.xxs) {
                        Image(systemName: WidgetSymbols.tv)
                        Text(WidgetAiringCopy.displayName)
                    }
                    .font(ChogumiTypography.badge)
                    .foregroundStyle(.secondary)
                    .widgetAccentable()

                    Text(WidgetAiringCopy.emptyToday)
                        .font(ChogumiTypography.widgetRowTitle)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .widgetURL(payload.calendarURL)
            }
        }
    }
}

// MARK: - 锁屏内联（tv.fill + HH:mm 标题）

private struct AiringAccessoryInlineView: View {
    let entry: AiringEntry

    var body: some View {
        switch entry.state {
        case .unreadable(_, let openURL):
            Label(WidgetCopy.unreadablePrompt, systemImage: WidgetSymbols.failure)
                .widgetURL(openURL)

        case .ready(let payload):
            if let featured = payload.projection.featured {
                let targetURL = URL(string: featured.destinationURLString) ?? payload.calendarURL
                let inlineText = WidgetAiringCopy.accessoryInlineText(
                    title: featured.entry.title,
                    timeLabel: featured.formattedTimeLabel,
                    weekdayLabel: featured.weekdayLabel,
                    isToday: featured.isToday
                )

                Label {
                    Text(inlineText)
                        .monospacedDigit()
                        .widgetPrivacySensitive(featured.entry.isNsfw)
                } icon: {
                    Image(systemName: WidgetSymbols.tv)
                }
                .widgetURL(targetURL)
            } else {
                Label(WidgetAiringCopy.emptyToday, systemImage: WidgetSymbols.tv)
                    .widgetURL(payload.calendarURL)
            }
        }
    }
}

// MARK: - 共享子视图：整行自适应栈、日历事件条、7 日周条与今日无更新态

private enum AiringEventStripStyle {
    case small
    case medium
    case large

    var titleFont: Font {
        switch self {
        case .small, .medium:
            ChogumiTypography.widgetLabel
        case .large:
            ChogumiTypography.widgetRowTitle
        }
    }

    var textSpacing: CGFloat {
        switch self {
        case .small, .medium:
            WidgetAiringLayoutMetrics.stripTextSpacingCompact
        case .large:
            WidgetAiringLayoutMetrics.stripTextSpacingLarge
        }
    }

    func verticalPadding(isFollowed: Bool) -> CGFloat {
        switch self {
        case .small:
            WidgetAiringLayoutMetrics.smallStripVerticalPadding
        case .medium:
            isFollowed
                ? WidgetAiringLayoutMetrics.mediumStripVerticalPaddingFollowed
                : WidgetAiringLayoutMetrics.mediumStripVerticalPaddingOther
        case .large:
            WidgetAiringLayoutMetrics.largeStripVerticalPadding
        }
    }
}

/// 严格按垂直空间预算只画整行：空间不足时递减条数（4 -> 3 -> 2 -> 1），绝不半截裁切最后一条。
private struct AiringWholeRowsStack: View {
    let rows: [WidgetAiringStripRow]
    let accent: WidgetAccentPair
    let fallbackURL: URL
    let style: AiringEventStripStyle
    let spacing: CGFloat

    var body: some View {
        ViewThatFits(in: .vertical) {
            if rows.count >= 4 {
                AiringStripRowColumn(
                    rows: Array(rows.prefix(4)),
                    accent: accent,
                    fallbackURL: fallbackURL,
                    style: style,
                    spacing: spacing
                )
            }
            if rows.count >= 3 {
                AiringStripRowColumn(
                    rows: Array(rows.prefix(3)),
                    accent: accent,
                    fallbackURL: fallbackURL,
                    style: style,
                    spacing: spacing
                )
            }
            if rows.count >= 2 {
                AiringStripRowColumn(
                    rows: Array(rows.prefix(2)),
                    accent: accent,
                    fallbackURL: fallbackURL,
                    style: style,
                    spacing: spacing
                )
            }
            AiringStripRowColumn(
                rows: Array(rows.prefix(1)),
                accent: accent,
                fallbackURL: fallbackURL,
                style: style,
                spacing: spacing
            )
        }
    }
}

private struct AiringStripRowColumn: View {
    let rows: [WidgetAiringStripRow]
    let accent: WidgetAccentPair
    let fallbackURL: URL
    let style: AiringEventStripStyle
    let spacing: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            ForEach(rows) { row in
                AiringEventStripRow(
                    row: row,
                    accent: accent,
                    fallbackURL: fallbackURL,
                    style: style
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

private struct AiringEventStripRow: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.widgetRenderingMode) private var renderingMode

    let row: WidgetAiringStripRow
    let accent: WidgetAccentPair
    let fallbackURL: URL
    let style: AiringEventStripStyle

    private var accentColor: Color {
        WidgetLayoutMetrics.resolvedAccentColor(accent, colorScheme: colorScheme)
    }

    private var destinationURL: URL {
        URL(string: row.destinationURLString) ?? fallbackURL
    }

    private var stripShape: ChogumiCornerShape {
        ChogumiCornerShape(radius: WidgetAiringLayoutMetrics.eventStripCornerRadius)
    }

    var body: some View {
        Link(destination: destinationURL) {
            HStack(alignment: .center, spacing: WidgetAiringLayoutMetrics.stripBarContentSpacing) {
                ChogumiCornerShape(radius: WidgetAiringLayoutMetrics.eventBarCornerRadius)
                    .fill(row.isFollowed ? accentColor : Color(.tertiaryLabel))
                    .widgetAccentable(row.isFollowed)
                    .frame(width: WidgetAiringLayoutMetrics.eventBarWidth)

                VStack(alignment: .leading, spacing: style.textSpacing) {
                    Text(row.entry.title)
                        .font(style.titleFont)
                        .foregroundStyle(Color(.label))
                        .lineLimit(1)
                        .widgetPrivacySensitive(row.entry.isNsfw)

                    AiringEventStripSubtitleView(
                        row: row,
                        accentColor: accentColor,
                        style: style
                    )
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, style.verticalPadding(isFollowed: row.isFollowed))
            .padding(.leading, row.isFollowed ? WidgetAiringLayoutMetrics.stripLeadingPaddingFollowed : 0)
            .padding(.trailing, row.isFollowed ? WidgetAiringLayoutMetrics.stripTrailingPaddingFollowed : 0)
            .background {
                if row.isFollowed {
                    stripShape
                        .fill(
                            accentColor.opacity(
                                renderingMode == .fullColor
                                    ? WidgetAiringLayoutMetrics.followedStripBackgroundOpacityFullColor
                                    : WidgetAiringLayoutMetrics.followedStripBackgroundOpacityAccented
                            )
                        )
                        .widgetAccentable()
                }
            }
            .contentShape(stripShape)
        }
        .opacity(row.isAired ? WidgetAiringLayoutMetrics.airedStripOpacity : 1.0)
    }
}

private struct AiringEventStripSubtitleView: View {
    let row: WidgetAiringStripRow
    let accentColor: Color
    let style: AiringEventStripStyle

    var body: some View {
        switch style {
        case .small:
            if let range = row.countdownRange {
                Text(timerInterval: range, countsDown: true)
                    .font(ChogumiTypography.widgetSectionHeader.monospacedDigit())
                    .foregroundStyle(accentColor)
                    .widgetAccentable()
                    .lineLimit(1)
            } else if !row.smallStaticSubtitle.isEmpty {
                Text(verbatim: row.smallStaticSubtitle)
                    .font(ChogumiTypography.widgetSectionHeader.weight(.regular).monospacedDigit())
                    .foregroundStyle(Color(.secondaryLabel))
                    .lineLimit(1)
            }

        case .medium, .large:
            if let range = row.countdownRange {
                let countdownText = Text(timerInterval: range, countsDown: true)
                    .foregroundStyle(accentColor)
                    .fontWeight(.semibold)
                    .monospacedDigit()
                if row.regularPrefixSubtitle.isEmpty {
                    Text("\(countdownText)\(WidgetAiringCopy.countdownSuffix)")
                        .font(ChogumiTypography.widgetRowSubtitle.monospacedDigit())
                        .foregroundStyle(Color(.secondaryLabel))
                        .lineLimit(1)
                } else {
                    let prefixText = Text(verbatim: row.regularPrefixSubtitle)
                    Text("\(prefixText)\(WidgetAiringCopy.countdownJoiner)\(countdownText)\(WidgetAiringCopy.countdownSuffix)")
                        .font(ChogumiTypography.widgetRowSubtitle.monospacedDigit())
                        .foregroundStyle(Color(.secondaryLabel))
                        .lineLimit(1)
                }
            } else if !row.regularPrefixSubtitle.isEmpty {
                Text(verbatim: row.regularPrefixSubtitle)
                    .font(ChogumiTypography.widgetRowSubtitle.monospacedDigit())
                    .foregroundStyle(Color(.secondaryLabel))
                    .lineLimit(1)
            }
        }
    }
}

private struct AiringWeekStripView: View {
    let days: [WidgetAiringWeekDayCell]
    let accent: WidgetAccentPair

    var body: some View {
        HStack(spacing: WidgetAiringLayoutMetrics.weekColumnSpacing) {
            ForEach(days) { day in
                AiringWeekDayColumnView(day: day, accent: accent)
            }
        }
    }
}

private struct AiringWeekDayColumnView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.widgetRenderingMode) private var renderingMode

    let day: WidgetAiringWeekDayCell
    let accent: WidgetAccentPair

    private var accentColor: Color {
        WidgetLayoutMetrics.resolvedAccentColor(accent, colorScheme: colorScheme)
    }

    private var onAccentColor: Color {
        WidgetLayoutMetrics.resolvedOnAccentColor(accent, colorScheme: colorScheme)
    }

    var body: some View {
        VStack(spacing: WidgetAiringLayoutMetrics.weekCellVerticalSpacing) {
            Text(day.shortLabel)
                .font(ChogumiTypography.widgetSectionHeader)
                .foregroundStyle(.secondary)
                .lineLimit(1)

            ZStack {
                if day.isToday {
                    if renderingMode == .fullColor {
                        Circle()
                            .fill(accentColor)
                    } else {
                        Circle()
                            .fill(accentColor.opacity(0.24))
                            .widgetAccentable()
                    }
                }
                Text(verbatim: String(day.dayNumber))
                    .font(ChogumiTypography.widgetLabel.monospacedDigit())
                    .foregroundStyle(todayNumberForeground)
                    .widgetAccentable(day.isToday && renderingMode != .fullColor)
                    .lineLimit(1)
            }
            .frame(
                width: WidgetAiringLayoutMetrics.weekDayCircleSide,
                height: WidgetAiringLayoutMetrics.weekDayCircleSide
            )

            HStack(spacing: WidgetAiringLayoutMetrics.weekDotSpacing) {
                ForEach(day.dots.enumerated(), id: \.offset) { _, dot in
                    Circle()
                        .fill(dot == .followed ? accentColor : Color(.tertiaryLabel))
                        .widgetAccentable(dot == .followed)
                        .frame(
                            width: WidgetAiringLayoutMetrics.weekDotSide,
                            height: WidgetAiringLayoutMetrics.weekDotSide
                        )
                }
            }
            .frame(height: WidgetAiringLayoutMetrics.weekDotRowHeight)
        }
        .frame(maxWidth: .infinity)
    }

    private var todayNumberForeground: Color {
        guard day.isToday else { return Color(.label) }
        return renderingMode == .fullColor ? onAccentColor : accentColor
    }
}

private struct AiringEmptyTodayView: View {
    let compact: Bool

    var body: some View {
        Text(WidgetAiringCopy.emptyToday)
            .font(compact ? ChogumiTypography.widgetRowSubtitle : ChogumiTypography.meta)
            .foregroundStyle(.secondary)
            .lineLimit(2)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
