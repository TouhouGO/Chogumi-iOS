import AppIntents
import ChogumiModel
import ChogumiUI
import SwiftUI
import UIKit
import WidgetKit

/// 「继续看」小组件主入口视图：全状态分发并统一挂载 `.containerBackground(for: .widget)`。
struct ContinueWatchingWidgetEntryView: View {
    @Environment(\.widgetContentMargins) private var contentMargins
    @Environment(\.colorScheme) private var colorScheme

    let entry: ContinueWatchingEntry

    var body: some View {
        content
            .redacted(reason: entry.isPlaceholder ? .placeholder : [])
            .containerBackground(for: .widget) {
                Color(.systemBackground)
            }
    }

    @ViewBuilder
    private var content: some View {
        switch entry.resolution {
        case .signedOut(let accent):
            ToWatchCenteredStateView(
                symbol: WidgetSymbols.play,
                message: WidgetCopy.signedOutPrompt,
                accent: accent,
                compact: true
            )
            .padding(contentMargins)
            .widgetURL(ContinueWatchingEntry.fallbackLoginURL)

        case .unreadable(let accent):
            ToWatchCenteredStateView(
                symbol: WidgetSymbols.failure,
                message: WidgetCopy.unreadablePrompt,
                accent: accent,
                compact: true
            )
            .padding(contentMargins)
            .widgetURL(ContinueWatchingEntry.fallbackOpenURL)

        case .subject(let userId, let accent, let homeURL, let loginURL, let subject):
            ContinueWatchingPosterCardView(
                userId: userId,
                accent: accent,
                homeURL: URL(string: homeURL) ?? ContinueWatchingEntry.fallbackOpenURL,
                loginURL: URL(string: loginURL) ?? ContinueWatchingEntry.fallbackLoginURL,
                subject: subject,
                posterImage: entry.posterImage
            )

        case .empty(let accent, let homeURL):
            ContinueWatchingStateCardView(
                accent: accent,
                colorScheme: colorScheme,
                contentMargins: contentMargins,
                destinationURL: URL(string: homeURL) ?? ContinueWatchingEntry.fallbackOpenURL
            ) {
                ToWatchEmptyOrCaughtUpCopyView(
                    hasAnyDoingSubjects: false,
                    caughtUpNext: nil,
                    compact: true
                )
            }

        case .caughtUp(let accent, let homeURL, let nextPreview):
            ContinueWatchingStateCardView(
                accent: accent,
                colorScheme: colorScheme,
                contentMargins: contentMargins,
                destinationURL: URL(string: homeURL) ?? ContinueWatchingEntry.fallbackOpenURL
            ) {
                ToWatchEmptyOrCaughtUpCopyView(
                    hasAnyDoingSubjects: true,
                    caughtUpNext: nextPreview,
                    compact: true
                )
            }

        case .removedFromDoing(let accent, let homeURL):
            ContinueWatchingStateCardView(
                accent: accent,
                colorScheme: colorScheme,
                contentMargins: contentMargins,
                destinationURL: URL(string: homeURL) ?? ContinueWatchingEntry.fallbackOpenURL
            ) {
                VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                    Text(WidgetContinueCopy.removedFromDoingTitle)
                        .font(ChogumiTypography.widgetRowTitle)
                        .foregroundStyle(.primary)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(WidgetContinueCopy.longPressToEditLabel)
                        .font(ChogumiTypography.badge)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, WidgetContinueLayoutMetrics.removedCapsuleHorizontalPadding)
                        .padding(.vertical, WidgetContinueLayoutMetrics.removedCapsuleVerticalPadding)
                        .background(Color(.tertiarySystemFill), in: Capsule())
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

// MARK: - 满版海报主卡片

private struct ContinueWatchingPosterCardView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.widgetRenderingMode) private var renderingMode

    let userId: Int
    let accent: WidgetAccentPair
    let homeURL: URL
    let loginURL: URL
    let subject: WidgetContinueResolvedSubject
    let posterImage: UIImage?

    private var accentColor: Color {
        WidgetLayoutMetrics.resolvedAccentColor(accent, colorScheme: colorScheme)
    }

    private var destinationURL: URL {
        let resolvedString = subject.effectiveDestinationURLString(
            loginURLString: loginURL.absoluteString
        )
        return URL(string: resolvedString) ?? homeURL
    }

    private var isFullColor: Bool {
        renderingMode == .fullColor
    }

    private var titleColor: Color {
        if isFullColor {
            return subject.actionState.isPending
                ? Color.white.opacity(WidgetContinueLayoutMetrics.posterOverlayPendingTitleOpacity)
                : Color.white
        }
        return subject.actionState.isPending
            ? Color.primary.opacity(WidgetContinueLayoutMetrics.posterOverlayPendingTitleOpacity)
            : Color.primary
    }

    private var subtitleColor: Color {
        if subject.actionState.isErrorSubtitle {
            return isFullColor ? Color.red : accentColor
        }
        if isFullColor {
            return subject.actionState.isPending
                ? Color.white.opacity(WidgetContinueLayoutMetrics.posterOverlayPendingTitleOpacity)
                : Color.white.opacity(WidgetContinueLayoutMetrics.posterOverlaySubtitleOpacity)
        }
        return subject.actionState.isPending
            ? Color.primary.opacity(WidgetContinueLayoutMetrics.posterOverlayPendingTitleOpacity)
            : Color.secondary
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: ChogumiSpacing.xxs) {
                Image(systemName: WidgetSymbols.play)
                Text(WidgetContinueCopy.headerLabel)
            }
            .font(ChogumiTypography.widgetLabel)
            .foregroundStyle(
                isFullColor
                    ? Color.white.opacity(WidgetContinueLayoutMetrics.posterOverlayHeaderOpacity)
                    : accentColor
            )
            .widgetAccentable(!isFullColor)
            .shadow(
                color: isFullColor
                    ? Color.black.opacity(WidgetContinueLayoutMetrics.posterTextShadowOpacity)
                    : .clear,
                radius: WidgetContinueLayoutMetrics.posterTextShadowRadius,
                y: 1
            )
            .padding(.trailing, WidgetContinueLayoutMetrics.trailingPadding)

            Spacer(minLength: 0)

            HStack(alignment: .bottom, spacing: WidgetContinueLayoutMetrics.bottomRowHitAdjustedSpacing) {
                VStack(alignment: .leading, spacing: WidgetContinueLayoutMetrics.titleSubtitleSpacing) {
                    Text(subject.title)
                        .font(ChogumiTypography.widgetRowTitle)
                        .foregroundStyle(titleColor)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .widgetPrivacySensitive(subject.isNsfw)

                    subtitleView
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, WidgetContinueLayoutMetrics.checkHitInset)
                .shadow(
                    color: isFullColor
                        ? Color.black.opacity(WidgetContinueLayoutMetrics.posterTextShadowOpacity)
                        : .clear,
                    radius: WidgetContinueLayoutMetrics.posterTextShadowRadius,
                    y: 1
                )

                ContinueWatchingCheckControl(
                    subject: subject,
                    userId: userId,
                    accent: accent,
                    loginURL: loginURL
                )
            }
            .padding(.trailing, WidgetContinueLayoutMetrics.trailingHitAdjustedPadding)
            .padding(.bottom, WidgetContinueLayoutMetrics.bottomHitAdjustedPadding)
        }
        .padding(.top, WidgetContinueLayoutMetrics.topPadding)
        .padding(.leading, WidgetContinueLayoutMetrics.leadingPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            posterBackground
        }
        .widgetURL(destinationURL)
    }

    @ViewBuilder
    private var subtitleView: some View {
        let baseText = Text(verbatim: subject.actionState.subtitle)
            .font(ChogumiTypography.widgetRowSubtitle.monospacedDigit())
            .foregroundStyle(subtitleColor)
            .lineLimit(subject.actionState.isErrorSubtitle ? 2 : 1)
            .multilineTextAlignment(.leading)
            .contentTransition(.numericText())
            .widgetPrivacySensitive(subject.isNsfw)

        if subject.actionState.isErrorSubtitle && isFullColor {
            baseText
                .environment(\.colorScheme, .dark)
                .invalidatableContent()
        } else {
            switch subject.actionState {
            case .idle, .pending, .failed:
                baseText.invalidatableContent()
            case .completed, .waiting:
                baseText
            }
        }
    }

    @ViewBuilder
    private var posterBackground: some View {
        ZStack {
            Color.clear
                .overlay {
                    if let posterImage {
                        if isFullColor {
                            Image(uiImage: posterImage)
                                .resizable()
                                .widgetAccentedRenderingMode(.desaturated)
                                .scaledToFill()
                        } else {
                            // 着色与透明模式下保留去色封面，用边缘柔化遮罩替代黑幕（系统会把透明黑渐变着成白雾），保证上下白字清晰可读。
                            Image(uiImage: posterImage)
                                .resizable()
                                .widgetAccentedRenderingMode(.desaturated)
                                .scaledToFill()
                                .mask {
                                    LinearGradient(
                                        stops: [
                                            .init(
                                                color: Color.white.opacity(WidgetContinueLayoutMetrics.accentedPosterTopMaskOpacity),
                                                location: 0.0
                                            ),
                                            .init(
                                                color: Color.white.opacity(WidgetContinueLayoutMetrics.accentedPosterMidMaskOpacity),
                                                location: WidgetContinueLayoutMetrics.topScrimEndLocation
                                            ),
                                            .init(
                                                color: Color.white.opacity(WidgetContinueLayoutMetrics.accentedPosterMidMaskOpacity),
                                                location: WidgetContinueLayoutMetrics.bottomScrimStartLocation
                                            ),
                                            .init(
                                                color: Color.white.opacity(WidgetContinueLayoutMetrics.accentedPosterBottomMaskOpacity),
                                                location: 1.0
                                            ),
                                        ],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                }
                        }
                    } else {
                        posterFallbackSurface
                    }
                }
                .clipped()
                .widgetPrivacySensitive(subject.isNsfw)

            if isFullColor {
                LinearGradient(
                    stops: [
                        .init(
                            color: Color.black.opacity(WidgetContinueLayoutMetrics.topScrimOpacity),
                            location: 0.0
                        ),
                        .init(
                            color: Color.black.opacity(0.0),
                            location: WidgetContinueLayoutMetrics.topScrimEndLocation
                        ),
                        .init(
                            color: Color.black.opacity(0.0),
                            location: WidgetContinueLayoutMetrics.bottomScrimStartLocation
                        ),
                        .init(
                            color: Color.black.opacity(WidgetContinueLayoutMetrics.bottomScrimOpacity),
                            location: 1.0
                        ),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        }
        .accessibilityHidden(true)
    }

    private var posterFallbackSurface: some View {
        ZStack {
            if isFullColor {
                Rectangle()
                    .fill(Color(.secondarySystemFill))
                Rectangle()
                    .fill(Color.black.opacity(WidgetContinueLayoutMetrics.bottomScrimOpacity))
            } else {
                Rectangle()
                    .fill(Color.primary.opacity(WidgetContinueLayoutMetrics.posterCheckIdleFillOpacity))
            }
            Image(systemName: WidgetSymbols.tv)
                .font(ChogumiTypography.heroTitle)
                .foregroundStyle(
                    isFullColor
                        ? Color.white.opacity(WidgetContinueLayoutMetrics.posterFallbackIconOpacity)
                        : Color.primary.opacity(WidgetContinueLayoutMetrics.posterFallbackIconOpacity)
                )
        }
    }
}

// MARK: - 右下勾选圈与状态徽标

private struct ContinueWatchingCheckControl: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.widgetRenderingMode) private var renderingMode

    let subject: WidgetContinueResolvedSubject
    let userId: Int
    let accent: WidgetAccentPair
    let loginURL: URL

    private var accentColor: Color {
        WidgetLayoutMetrics.resolvedAccentColor(accent, colorScheme: colorScheme)
    }

    private var onAccentColor: Color {
        WidgetLayoutMetrics.resolvedOnAccentColor(accent, colorScheme: colorScheme)
    }

    private var isFullColor: Bool {
        renderingMode == .fullColor
    }

    private var circleSide: CGFloat {
        WidgetContinueLayoutMetrics.checkCircleSide
    }

    private var hitSide: CGFloat {
        WidgetContinueLayoutMetrics.checkHitSide
    }

    var body: some View {
        Group {
            switch subject.actionState {
            case .idle(let episodeId, let episodeLabel),
                 .pending(let episodeId, let episodeLabel):
                let isPending = subject.actionState.isPending
                let markLabel = WidgetCopy.markWatchedAccessibilityLabel(
                    title: subject.title,
                    episodeLabel: episodeLabel
                )
                checkButton(episodeId: episodeId, isPending: isPending)
                    .buttonStyle(.plain)
                    .allowsHitTesting(!isPending)
                    .accessibilityLabel(markLabel)

            case .failed(let episodeId, let episodeLabel, let kind):
                if kind == .authExpired {
                    Link(destination: loginURL) {
                        paddedHitTarget {
                            failureBadge
                        }
                    }
                    .accessibilityLabel(WidgetCopy.authExpiredSubtitle)
                } else {
                    retryButton(episodeId: episodeId)
                        .buttonStyle(.plain)
                        .accessibilityLabel(
                            WidgetCopy.retryAccessibilityLabel(
                                title: subject.title,
                                episodeLabel: episodeLabel
                            )
                        )
                }

            case .completed(let watchedCount, let totalCount):
                filledCheckCircle
                    .accessibilityLabel(
                        WidgetContinueCopy.completedAccessibilityLabel(
                            title: subject.title,
                            watchedCount: watchedCount,
                            totalCount: totalCount
                        )
                    )

            case .waiting(let nextEpisodeLabel):
                waitingCheckCircle
                    .accessibilityLabel(
                        WidgetContinueCopy.waitingAccessibilityLabel(
                            title: subject.title,
                            nextEpisodeLabel: nextEpisodeLabel
                        )
                    )
            }
        }
        .frame(width: hitSide, height: hitSide)
    }

    @ViewBuilder
    private func checkButton(
        episodeId: Int,
        isPending: Bool
    ) -> some View {
        if #available(iOS 27.0, *) {
            Button(
                intent: MarkEpisodeWatchedIntent(
                    subjectId: subject.subjectId,
                    episodeId: episodeId,
                    userId: userId,
                    sourceKind: WidgetShared.continueKind
                )
            ) {
                paddedHitTarget {
                    checkCircleVisual(isPending: isPending)
                }
            }
        } else {
            Button(
                intent: MarkEpisodeWatchedLegacyIntent(
                    subjectId: subject.subjectId,
                    episodeId: episodeId,
                    userId: userId,
                    sourceKind: WidgetShared.continueKind
                )
            ) {
                paddedHitTarget {
                    checkCircleVisual(isPending: isPending)
                }
            }
        }
    }

    private func checkCircleVisual(isPending: Bool) -> some View {
        Group {
            if isPending {
                filledCheckCircle
            } else {
                idleGlassCircle
            }
        }
        .invalidatableContent()
    }

    private func paddedHitTarget<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(WidgetContinueLayoutMetrics.checkHitInset)
            .contentShape(Rectangle())
    }

    @ViewBuilder
    private var idleGlassCircle: some View {
        if isFullColor {
            ZStack {
                Circle()
                    .fill(Color.white.opacity(WidgetContinueLayoutMetrics.posterCheckIdleFillOpacity))
                Circle()
                    .strokeBorder(
                        Color.white.opacity(WidgetContinueLayoutMetrics.posterCheckIdleStrokeOpacity),
                        lineWidth: WidgetContinueLayoutMetrics.checkCircleStrokeWidth
                    )
            }
            .background {
                Circle()
                    .fill(.clear)
                    .glassEffect(.regular, in: .circle)
            }
            .frame(width: circleSide, height: circleSide)
        } else {
            Circle()
                .fill(accentColor.opacity(WidgetContinueLayoutMetrics.posterCheckIdleFillOpacity))
                .strokeBorder(
                    Color.primary.opacity(WidgetContinueLayoutMetrics.posterCheckIdleStrokeOpacity),
                    lineWidth: WidgetContinueLayoutMetrics.checkCircleStrokeWidth
                )
                .widgetAccentable()
                .frame(width: circleSide, height: circleSide)
        }
    }

    @ViewBuilder
    private func retryButton(episodeId: Int) -> some View {
        if #available(iOS 27.0, *) {
            Button(
                intent: MarkEpisodeWatchedIntent(
                    subjectId: subject.subjectId,
                    episodeId: episodeId,
                    userId: userId,
                    sourceKind: WidgetShared.continueKind
                )
            ) {
                paddedHitTarget {
                    failureBadge
                }
            }
        } else {
            Button(
                intent: MarkEpisodeWatchedLegacyIntent(
                    subjectId: subject.subjectId,
                    episodeId: episodeId,
                    userId: userId,
                    sourceKind: WidgetShared.continueKind
                )
            ) {
                paddedHitTarget {
                    failureBadge
                }
            }
        }
    }

    private var filledCheckCircle: some View {
        ZStack {
            if isFullColor {
                Circle()
                    .fill(accentColor)
                Image(systemName: WidgetSymbols.checkmark)
                    .font(ChogumiTypography.widgetLabel)
                    .foregroundStyle(onAccentColor)
            } else {
                Circle()
                    .fill(accentColor.opacity(WidgetContinueLayoutMetrics.posterCheckCompletedFillOpacity))
                    .widgetAccentable()
                Image(systemName: WidgetSymbols.checkmark)
                    .font(ChogumiTypography.widgetLabel)
                    .foregroundStyle(accentColor)
                    .widgetAccentable()
            }
        }
        .frame(width: circleSide, height: circleSide)
    }

    private var waitingCheckCircle: some View {
        ZStack {
            if isFullColor {
                Circle()
                    .fill(Color.white.opacity(WidgetContinueLayoutMetrics.posterCheckCompletedFillOpacity))
                    .background {
                        Circle()
                            .fill(.clear)
                            .glassEffect(.regular, in: .circle)
                    }
                Circle()
                    .strokeBorder(
                        Color.white.opacity(WidgetContinueLayoutMetrics.posterCheckIdleStrokeOpacity),
                        lineWidth: WidgetContinueLayoutMetrics.checkCircleStrokeWidth
                    )
                Image(systemName: WidgetSymbols.checkmark)
                    .font(ChogumiTypography.widgetLabel)
                    .foregroundStyle(Color.white)
            } else {
                Circle()
                    .fill(accentColor.opacity(WidgetContinueLayoutMetrics.posterCheckCompletedFillOpacity))
                    .widgetAccentable()
                Image(systemName: WidgetSymbols.checkmark)
                    .font(ChogumiTypography.widgetLabel)
                    .foregroundStyle(accentColor)
                    .widgetAccentable()
            }
        }
        .frame(width: circleSide, height: circleSide)
    }

    private var failureBadge: some View {
        ZStack {
            if isFullColor {
                Circle()
                    .fill(Color.white)
                    .padding(ChogumiSpacing.xxs)
                Image(systemName: WidgetSymbols.failure)
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(Color.red)
                    .environment(\.colorScheme, .dark)
            } else {
                Image(systemName: WidgetSymbols.failure)
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(accentColor)
                    .widgetAccentable()
            }
        }
        .frame(width: circleSide, height: circleSide)
    }
}

// MARK: - 非海报状态卡（空态 / 已追平 / 已不在在看列表）

private struct ContinueWatchingStateCardView<Content: View>: View {
    let accent: WidgetAccentPair
    let colorScheme: ColorScheme
    let contentMargins: EdgeInsets
    let destinationURL: URL
    @ViewBuilder let bodyContent: () -> Content

    var body: some View {
        let accentColor = WidgetLayoutMetrics.resolvedAccentColor(accent, colorScheme: colorScheme)
        VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
            HStack(spacing: ChogumiSpacing.xxs) {
                Image(systemName: WidgetSymbols.play)
                Text(WidgetContinueCopy.headerLabel)
            }
            .font(ChogumiTypography.widgetLabel)
            .foregroundStyle(accentColor)
            .widgetAccentable()

            Spacer(minLength: 0)

            bodyContent()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(contentMargins)
        .widgetURL(destinationURL)
    }
}
