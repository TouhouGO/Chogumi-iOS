import AppIntents
import ChogumiModel
import ChogumiUI
import SwiftUI
import UIKit
import WidgetKit

/// 「待看」小组件主入口视图：按家族分发主屏三尺寸与锁屏双尺寸，统一挂载系统 `containerBackground(for: .widget)`。
struct ToWatchWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family

    let entry: ToWatchEntry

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
            ToWatchSmallView(entry: entry)
        case .systemMedium:
            ToWatchMediumView(entry: entry)
        case .systemLarge:
            ToWatchLargeView(entry: entry)
        case .accessoryCircular:
            ToWatchAccessoryCircularView(entry: entry)
        case .accessoryRectangular:
            ToWatchAccessoryRectangularView(entry: entry)
        default:
            ToWatchMediumView(entry: entry)
        }
    }
}

// MARK: - 小尺寸（清单式）

private struct ToWatchSmallView: View {
    @Environment(\.colorScheme) private var colorScheme

    let entry: ToWatchEntry

    var body: some View {
        switch entry.state {
        case .signedOut(let accent, let loginURL):
            ToWatchCenteredStateView(
                symbol: WidgetSymbols.tv,
                message: WidgetCopy.signedOutPrompt,
                accent: accent,
                compact: true
            )
            .widgetURL(loginURL)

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
            let visibleItems = Array(payload.frame.items.prefix(WidgetLayoutMetrics.toWatchSmallMaxRows))

            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: ChogumiSpacing.xs) {
                    WidgetAccentBadge(
                        symbol: WidgetSymbols.tv,
                        accent: payload.accent,
                        side: WidgetLayoutMetrics.headerBadgeSide
                    )
                    Spacer(minLength: 0)
                    Text(verbatim: String(payload.displayedRemainingEpisodes))
                        .font(ChogumiTypography.widgetCompactCount)
                        .foregroundStyle(.primary)
                        .contentTransition(.numericText(countsDown: true))
                        .invalidatableContent()
                }

                Text(WidgetCopy.toWatchLabel)
                    .font(ChogumiTypography.widgetLabel)
                    .foregroundStyle(accentColor)
                    .widgetAccentable()
                    .padding(.top, ChogumiSpacing.xxs)
                    .padding(.bottom, ChogumiSpacing.xxs)

                if visibleItems.isEmpty {
                    Spacer(minLength: 0)
                    ToWatchEmptyOrCaughtUpCopyView(
                        hasAnyDoingSubjects: payload.frame.hasAnyDoingSubjects,
                        caughtUpNext: payload.frame.caughtUpNext,
                        compact: true
                    )
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(visibleItems.enumerated()), id: \.element.subjectId) { index, item in
                            if index > 0 {
                                Divider()
                                    .padding(.leading, WidgetLayoutMetrics.rowSeparatorLeadingInset)
                            }
                            ToWatchChecklistRow(
                                item: item,
                                subtitle: item.episodeLabel,
                                payload: payload,
                                coverImage: nil,
                                compact: true
                            )
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .widgetURL(payload.homeURL)
        }
    }
}

// MARK: - 中尺寸（提醒事项式左右分栏）

private struct ToWatchMediumView: View {
    @Environment(\.colorScheme) private var colorScheme

    let entry: ToWatchEntry

    var body: some View {
        switch entry.state {
        case .signedOut(let accent, let loginURL):
            ToWatchCenteredStateView(
                symbol: WidgetSymbols.tv,
                message: WidgetCopy.signedOutPrompt,
                accent: accent,
                compact: false
            )
            .widgetURL(loginURL)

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
            let visibleItems = Array(payload.frame.items.prefix(WidgetLayoutMetrics.toWatchMediumMaxRows))

            HStack(alignment: .center, spacing: ChogumiSpacing.sm) {
                VStack(alignment: .leading, spacing: 0) {
                    WidgetAccentBadge(
                        symbol: WidgetSymbols.tv,
                        accent: payload.accent,
                        side: WidgetLayoutMetrics.headerBadgeSide
                    )
                    Spacer(minLength: 0)
                    Text(verbatim: String(payload.displayedRemainingEpisodes))
                        .font(ChogumiTypography.widgetCount)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .contentTransition(.numericText(countsDown: true))
                        .invalidatableContent()
                    Text(WidgetCopy.toWatchLabel)
                        .font(ChogumiTypography.widgetLabel)
                        .foregroundStyle(accentColor)
                        .widgetAccentable()
                        .padding(.top, ChogumiSpacing.xxs)
                }
                .frame(width: WidgetLayoutMetrics.mediumSidebarWidth, alignment: .leading)
                .frame(maxHeight: .infinity, alignment: .topLeading)

                if visibleItems.isEmpty {
                    ToWatchEmptyOrCaughtUpCopyView(
                        hasAnyDoingSubjects: payload.frame.hasAnyDoingSubjects,
                        caughtUpNext: payload.frame.caughtUpNext,
                        compact: false
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(visibleItems.enumerated()), id: \.element.subjectId) { index, item in
                            if index > 0 {
                                Divider()
                                    .padding(.leading, WidgetLayoutMetrics.rowSeparatorLeadingInset)
                            }
                            ToWatchChecklistRow(
                                item: item,
                                subtitle: item.episodeLabel,
                                payload: payload,
                                coverImage: nil,
                                compact: false
                            )
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .widgetURL(payload.homeURL)
        }
    }
}

// MARK: - 大尺寸（分组 + 小封面）

private struct ToWatchLargeView: View {
    @Environment(\.colorScheme) private var colorScheme

    let entry: ToWatchEntry

    var body: some View {
        switch entry.state {
        case .signedOut(let accent, let loginURL):
            ToWatchCenteredStateView(
                symbol: WidgetSymbols.tv,
                message: WidgetCopy.signedOutPrompt,
                accent: accent,
                compact: false
            )
            .widgetURL(loginURL)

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
            let slice = WidgetToWatchLargeSlice.make(
                from: payload.frame.items,
                maxRows: WidgetLayoutMetrics.toWatchLargeMaxRows
            )
            let nowMillis = Int64(entry.date.timeIntervalSince1970 * 1000)

            VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                HStack(alignment: .center, spacing: ChogumiSpacing.xs) {
                    WidgetAccentBadge(
                        symbol: WidgetSymbols.tv,
                        accent: payload.accent,
                        side: WidgetLayoutMetrics.headerBadgeSide
                    )
                    Text(WidgetCopy.toWatchLabel)
                        .font(ChogumiTypography.cardTitle)
                        .foregroundStyle(accentColor)
                        .widgetAccentable()
                    Spacer(minLength: 0)
                    Text(verbatim: String(payload.displayedRemainingEpisodes))
                        .font(ChogumiTypography.widgetCompactCount)
                        .foregroundStyle(.primary)
                        .contentTransition(.numericText(countsDown: true))
                        .invalidatableContent()
                }

                if slice.isEmpty {
                    Spacer(minLength: 0)
                    ToWatchEmptyOrCaughtUpCopyView(
                        hasAnyDoingSubjects: payload.frame.hasAnyDoingSubjects,
                        caughtUpNext: payload.frame.caughtUpNext,
                        compact: false
                    )
                    Spacer(minLength: 0)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        if !slice.airedToday.isEmpty {
                            ToWatchGroupHeader(title: WidgetCopy.airedTodayHeader)
                            ForEach(Array(slice.airedToday.enumerated()), id: \.element.subjectId) { index, item in
                                if index > 0 {
                                    Divider()
                                        .padding(.leading, WidgetLayoutMetrics.rowSeparatorLeadingInset)
                                }
                                ToWatchChecklistRow(
                                    item: item,
                                    subtitle: WidgetCopy.largeRowSubtitle(
                                        item: item,
                                        nowMillis: nowMillis,
                                        timeZone: .autoupdatingCurrent
                                    ),
                                    payload: payload,
                                    coverImage: item.coverFile.flatMap { payload.coverImagesByFile[$0] },
                                    compact: false,
                                    showsCoverSlot: true
                                )
                            }
                        }

                        if !slice.backlog.isEmpty {
                            ToWatchGroupHeader(title: WidgetCopy.backlogHeader)
                                .padding(.top, slice.airedToday.isEmpty ? 0 : ChogumiSpacing.xs)
                            ForEach(Array(slice.backlog.enumerated()), id: \.element.subjectId) { index, item in
                                if index > 0 {
                                    Divider()
                                        .padding(.leading, WidgetLayoutMetrics.rowSeparatorLeadingInset)
                                }
                                ToWatchChecklistRow(
                                    item: item,
                                    subtitle: WidgetCopy.largeRowSubtitle(
                                        item: item,
                                        nowMillis: nowMillis,
                                        timeZone: .autoupdatingCurrent
                                    ),
                                    payload: payload,
                                    coverImage: item.coverFile.flatMap { payload.coverImagesByFile[$0] },
                                    compact: false,
                                    showsCoverSlot: true
                                )
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .widgetURL(payload.homeURL)
        }
    }
}

private struct ToWatchGroupHeader: View {
    let title: String

    var body: some View {
        Text(title)
            .font(ChogumiTypography.badge)
            .foregroundStyle(.secondary)
            .padding(.leading, WidgetLayoutMetrics.rowSeparatorLeadingInset)
            .padding(.bottom, ChogumiSpacing.xxs)
    }
}

// MARK: - 锁屏圆形（系统容量环）

private struct ToWatchAccessoryCircularView: View {
    let entry: ToWatchEntry

    var body: some View {
        switch entry.state {
        case .signedOut(_, let loginURL):
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: WidgetSymbols.tv)
                    .font(ChogumiTypography.cardTitle)
            }
            .widgetURL(loginURL)

        case .unreadable(_, let openURL):
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: WidgetSymbols.failure)
                    .font(ChogumiTypography.cardTitle)
            }
            .widgetURL(openURL)

        case .ready(let payload):
            let remaining = payload.displayedRemainingEpisodes
            let pendingCompleted = max(0, payload.frame.remainingEpisodes - remaining)
            Group {
                if let watchedToday = payload.frame.watchedTodayCount,
                   watchedToday + payload.frame.remainingEpisodes > 0 {
                    let total = watchedToday + payload.frame.remainingEpisodes
                    let completed = min(total, watchedToday + pendingCompleted)
                    Gauge(value: Double(completed), in: 0...Double(total)) {
                        Image(systemName: WidgetSymbols.tv)
                    } currentValueLabel: {
                        Text(verbatim: String(remaining))
                            .font(ChogumiTypography.widgetAccessoryCount)
                            .contentTransition(.numericText(countsDown: true))
                            .invalidatableContent()
                    }
                    .gaugeStyle(.accessoryCircularCapacity)
                } else {
                    ZStack {
                        AccessoryWidgetBackground()
                        VStack(spacing: 1) {
                            Text(verbatim: String(remaining))
                                .font(ChogumiTypography.widgetAccessoryCount)
                                .contentTransition(.numericText(countsDown: true))
                                .invalidatableContent()
                            Image(systemName: WidgetSymbols.tv)
                                .font(ChogumiTypography.badge)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .widgetURL(payload.homeURL)
        }
    }
}

// MARK: - 锁屏矩形（无勾选圈，纯展示 + 点击直达）

private struct ToWatchAccessoryRectangularView: View {
    let entry: ToWatchEntry

    var body: some View {
        switch entry.state {
        case .signedOut(_, let loginURL):
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: ChogumiSpacing.xxs) {
                    Image(systemName: WidgetSymbols.tv)
                    Text(WidgetCopy.toWatchLabel)
                }
                .font(ChogumiTypography.badge)
                .foregroundStyle(.secondary)
                .widgetAccentable()

                Text(WidgetCopy.signedOutPrompt)
                    .font(ChogumiTypography.widgetRowSubtitle)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .widgetURL(loginURL)

        case .unreadable(_, let openURL):
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: ChogumiSpacing.xxs) {
                    Image(systemName: WidgetSymbols.failure)
                    Text(WidgetCopy.toWatchLabel)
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
            if let first = payload.frame.items.first {
                let targetURL = URL(string: first.routeURL) ?? payload.homeURL
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: ChogumiSpacing.xxs) {
                        Image(systemName: WidgetSymbols.tv)
                        Text(WidgetCopy.accessoryRectangularHeader(remainingSubjectCount: payload.frame.items.count))
                    }
                    .font(ChogumiTypography.badge)
                    .foregroundStyle(.secondary)
                    .widgetAccentable()

                    Text(first.title)
                        .font(ChogumiTypography.widgetRowTitle)
                        .lineLimit(1)
                        .widgetPrivacySensitive(first.isNsfw)

                    Text(first.episodeLabel)
                        .font(ChogumiTypography.widgetRowSubtitle)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .contentTransition(.numericText())
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .widgetURL(targetURL)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: ChogumiSpacing.xxs) {
                        Image(systemName: WidgetSymbols.tv)
                        Text(WidgetCopy.toWatchLabel)
                    }
                    .font(ChogumiTypography.badge)
                    .foregroundStyle(.secondary)
                    .widgetAccentable()

                    Text(payload.frame.hasAnyDoingSubjects ? WidgetCopy.caughtUpTitle : WidgetCopy.emptyTitle)
                        .font(ChogumiTypography.widgetRowTitle)
                        .lineLimit(1)

                    if payload.frame.hasAnyDoingSubjects, let preview = payload.frame.caughtUpNext {
                        Text(WidgetCopy.caughtUpNextSubtitle(preview))
                            .font(ChogumiTypography.widgetRowSubtitle)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .widgetPrivacySensitive(preview.isNsfw)
                    } else if !payload.frame.hasAnyDoingSubjects {
                        Text(WidgetCopy.emptySubtitle)
                            .font(ChogumiTypography.widgetRowSubtitle)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .widgetURL(payload.homeURL)
            }
        }
    }
}

// MARK: - 列表行与勾选控件

private struct ToWatchChecklistRow: View {
    @Environment(\.widgetRenderingMode) private var renderingMode

    let item: WidgetToWatchItem
    let subtitle: String
    let payload: ToWatchReadyPayload
    let coverImage: UIImage?
    let compact: Bool
    var showsCoverSlot = false

    private var isPending: Bool {
        payload.isPending(item)
    }

    private var failure: WidgetWriteFailure? {
        payload.failure(for: item)
    }

    private var destinationURL: URL {
        if failure?.kind == .authExpired {
            return payload.loginURL
        }
        return URL(string: item.routeURL) ?? payload.homeURL
    }

    private var effectiveSubtitle: String {
        if let failure {
            return WidgetCopy.failureSubtitle(episodeLabel: item.episodeLabel, kind: failure.kind)
        }
        return subtitle
    }

    private var subtitleColor: Color {
        if failure != nil, renderingMode == .fullColor {
            return .red
        }
        return isPending ? Color(.tertiaryLabel) : Color(.secondaryLabel)
    }

    var body: some View {
        HStack(alignment: .center, spacing: 0) {
            ToWatchCheckControl(
                item: item,
                userId: payload.userId,
                accent: payload.accent,
                loginURL: payload.loginURL,
                isPending: isPending,
                failure: failure,
                compact: compact
            )

            Link(destination: destinationURL) {
                HStack(alignment: .center, spacing: ChogumiSpacing.xs) {
                    if showsCoverSlot {
                        ToWatchCoverThumbnail(image: coverImage, isNsfw: item.isNsfw)
                    }

                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.title)
                            .font(compact ? ChogumiTypography.widgetLabel : ChogumiTypography.widgetRowTitle)
                            .foregroundStyle(isPending ? Color(.tertiaryLabel) : Color(.label))
                            .lineLimit(1)
                            .widgetPrivacySensitive(item.isNsfw)

                        Text(effectiveSubtitle)
                            .font(ChogumiTypography.widgetRowSubtitle)
                            .foregroundStyle(subtitleColor)
                            .lineLimit(1)
                            .contentTransition(.numericText())
                            .invalidatableContent()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
        }
        .frame(
            minHeight: compact ? WidgetLayoutMetrics.rowMinHeightCompact : WidgetLayoutMetrics.rowMinHeightRegular,
            alignment: .center
        )
        .padding(.vertical, showsCoverSlot ? ChogumiSpacing.xxs : 0)
    }
}

private struct ToWatchCheckControl: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.widgetRenderingMode) private var renderingMode

    let item: WidgetToWatchItem
    let userId: Int
    let accent: WidgetAccentPair
    let loginURL: URL
    let isPending: Bool
    let failure: WidgetWriteFailure?
    let compact: Bool

    private var accentColor: Color {
        WidgetLayoutMetrics.resolvedAccentColor(accent, colorScheme: colorScheme)
    }

    private var hitWidth: CGFloat {
        WidgetLayoutMetrics.checkHitWidth
    }

    private var hitHeight: CGFloat {
        WidgetLayoutMetrics.checkHitHeight(compact: compact)
    }

    var body: some View {
        Group {
            if let failure, !isPending {
                if failure.kind == .authExpired {
                    Link(destination: loginURL) {
                        paddedHitTarget {
                            failureBadge
                        }
                    }
                    .accessibilityLabel(WidgetCopy.authExpiredSubtitle)
                } else {
                    retryButton
                        .buttonStyle(.plain)
                        .accessibilityLabel(
                            WidgetCopy.retryAccessibilityLabel(title: item.title, episodeLabel: item.episodeLabel)
                        )
                }
            } else {
                let markLabel = WidgetCopy.markWatchedAccessibilityLabel(
                    title: item.title,
                    episodeLabel: item.episodeLabel
                )
                checkButton
                    .buttonStyle(.plain)
                    .allowsHitTesting(!isPending)
                    .accessibilityLabel(markLabel)
            }
        }
        .frame(width: hitWidth, height: hitHeight, alignment: .leading)
    }

    @ViewBuilder
    private var checkButton: some View {
        if #available(iOS 27.0, *) {
            Button(
                intent: MarkEpisodeWatchedIntent(
                    subjectId: item.subjectId,
                    episodeId: item.episodeId,
                    userId: userId,
                    sourceKind: WidgetShared.toWatchKind
                )
            ) {
                paddedHitTarget {
                    checkCircleVisual
                }
            }
        } else {
            Button(
                intent: MarkEpisodeWatchedLegacyIntent(
                    subjectId: item.subjectId,
                    episodeId: item.episodeId,
                    userId: userId,
                    sourceKind: WidgetShared.toWatchKind
                )
            ) {
                paddedHitTarget {
                    checkCircleVisual
                }
            }
        }
    }

    private var checkCircleVisual: some View {
        ZStack {
            if isPending {
                if renderingMode == .fullColor {
                    Circle()
                        .fill(accentColor)
                    Image(systemName: WidgetSymbols.checkmark)
                        .font(ChogumiTypography.badge)
                        .foregroundStyle(WidgetLayoutMetrics.resolvedOnAccentColor(accent, colorScheme: colorScheme))
                } else {
                    Circle()
                        .fill(accentColor.opacity(0.24))
                        .widgetAccentable()
                    Image(systemName: WidgetSymbols.checkmark)
                        .font(ChogumiTypography.badge)
                        .foregroundStyle(accentColor)
                        .widgetAccentable()
                }
            } else {
                Circle()
                    .strokeBorder(
                        Color(.tertiaryLabel),
                        lineWidth: WidgetLayoutMetrics.checkCircleStrokeWidth
                    )
            }
        }
        .frame(
            width: WidgetLayoutMetrics.checkCircleSide,
            height: WidgetLayoutMetrics.checkCircleSide
        )
        .invalidatableContent()
    }

    private func paddedHitTarget<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(.vertical, WidgetLayoutMetrics.checkVerticalPadding(compact: compact))
            .padding(.trailing, WidgetLayoutMetrics.checkTrailingPadding)
            .contentShape(Rectangle())
    }

    @ViewBuilder
    private var retryButton: some View {
        if #available(iOS 27.0, *) {
            Button(
                intent: MarkEpisodeWatchedIntent(
                    subjectId: item.subjectId,
                    episodeId: item.episodeId,
                    userId: userId,
                    sourceKind: WidgetShared.toWatchKind
                )
            ) {
                paddedHitTarget {
                    failureBadge
                }
            }
        } else {
            Button(
                intent: MarkEpisodeWatchedLegacyIntent(
                    subjectId: item.subjectId,
                    episodeId: item.episodeId,
                    userId: userId,
                    sourceKind: WidgetShared.toWatchKind
                )
            ) {
                paddedHitTarget {
                    failureBadge
                }
            }
        }
    }

    private var failureBadge: some View {
        Image(systemName: WidgetSymbols.failure)
            .font(ChogumiTypography.cardTitle)
            .foregroundStyle(renderingMode == .fullColor ? Color.red : accentColor)
            .widgetAccentable(renderingMode != .fullColor)
            .frame(width: WidgetLayoutMetrics.checkCircleSide, height: WidgetLayoutMetrics.checkCircleSide)
    }
}
