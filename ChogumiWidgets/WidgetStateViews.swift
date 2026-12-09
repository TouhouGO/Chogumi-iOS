import ChogumiModel
import ChogumiUI
import SwiftUI
import UIKit
import WidgetKit

/// 按需对 NSFW 条目套用系统锁屏 / 待机隐私遮罩。
extension View {
    @ViewBuilder
    func widgetPrivacySensitive(_ enabled: Bool) -> some View {
        if enabled {
            privacySensitive()
        } else {
            self
        }
    }
}

/// 提醒事项风格的圆形主题徽章（全彩模式为实心强调色底，着色与透明模式自动切至柔和玻璃态并随系统强调着色）。
struct WidgetAccentBadge: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.widgetRenderingMode) private var renderingMode

    let symbol: String
    let accent: WidgetAccentPair
    let side: CGFloat

    private var accentColor: Color {
        WidgetLayoutMetrics.resolvedAccentColor(accent, colorScheme: colorScheme)
    }

    private var onAccentColor: Color {
        WidgetLayoutMetrics.resolvedOnAccentColor(accent, colorScheme: colorScheme)
    }

    private var iconFont: Font {
        side > WidgetLayoutMetrics.headerBadgeSide
            ? ChogumiTypography.cardTitle
            : ChogumiTypography.widgetLabel
    }

    var body: some View {
        ZStack {
            if renderingMode == .fullColor {
                Circle()
                    .fill(accentColor)
                Image(systemName: symbol)
                    .font(iconFont)
                    .foregroundStyle(onAccentColor)
            } else {
                Circle()
                    .fill(accentColor.opacity(0.22))
                    .widgetAccentable()
                Image(systemName: symbol)
                    .font(iconFont)
                    .foregroundStyle(accentColor)
                    .widgetAccentable()
            }
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }
}

/// 未登录或快照不可读时的居中占位说明视图。
struct ToWatchCenteredStateView: View {
    @Environment(\.colorScheme) private var colorScheme

    let symbol: String
    let message: String
    let accent: WidgetAccentPair
    let compact: Bool

    private var iconSide: CGFloat {
        compact ? WidgetLayoutMetrics.headerBadgeSide : WidgetLayoutMetrics.emptyBadgeSide
    }

    var body: some View {
        VStack(spacing: compact ? ChogumiSpacing.xs : ChogumiSpacing.sm) {
            if symbol == WidgetSymbols.failure {
                Image(systemName: symbol)
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(WidgetLayoutMetrics.resolvedAccentColor(accent, colorScheme: colorScheme))
                    .widgetAccentable()
                    .frame(width: iconSide, height: iconSide)
                    .accessibilityHidden(true)
            } else {
                WidgetAccentBadge(
                    symbol: symbol,
                    accent: accent,
                    side: iconSide
                )
            }
            Text(message)
                .font(compact ? ChogumiTypography.widgetRowSubtitle : ChogumiTypography.meta)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// 全部追平或暂无在看作品时的状态说明块。
struct ToWatchEmptyOrCaughtUpCopyView: View {
    let hasAnyDoingSubjects: Bool
    let caughtUpNext: WidgetAiringPreview?
    let compact: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
            Text(hasAnyDoingSubjects ? WidgetCopy.caughtUpTitle : WidgetCopy.emptyTitle)
                .font(compact ? ChogumiTypography.widgetLabel : ChogumiTypography.widgetRowTitle)
                .foregroundStyle(.primary)
                .lineLimit(1)

            if hasAnyDoingSubjects {
                if let preview = caughtUpNext {
                    Text(WidgetCopy.caughtUpNextSubtitle(preview))
                        .font(ChogumiTypography.widgetRowSubtitle)
                        .foregroundStyle(.secondary)
                        .lineLimit(compact ? 2 : 2)
                        .widgetPrivacySensitive(preview.isNsfw)
                }
            } else {
                Text(WidgetCopy.emptySubtitle)
                    .font(ChogumiTypography.widgetRowSubtitle)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 大尺寸列表行左侧的小封面（严格使用 `.widgetAccentedRenderingMode(.desaturated)` 与连续圆角）。
struct ToWatchCoverThumbnail: View {
    let image: UIImage?
    let isNsfw: Bool

    private var clipShape: ChogumiCornerShape {
        ChogumiCornerShape(radius: WidgetLayoutMetrics.largeCoverCornerRadius)
    }

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .widgetAccentedRenderingMode(.desaturated)
                    .scaledToFill()
            } else {
                ZStack {
                    clipShape
                        .fill(Color(.tertiarySystemFill))
                    Image(systemName: WidgetSymbols.tv)
                        .font(ChogumiTypography.badge)
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .frame(
            width: WidgetLayoutMetrics.largeCoverWidth,
            height: WidgetLayoutMetrics.largeCoverHeight
        )
        .clipShape(clipShape)
        .widgetPrivacySensitive(isNsfw)
        .accessibilityHidden(true)
    }
}
