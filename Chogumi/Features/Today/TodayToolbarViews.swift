import ChogumiUI
import SwiftUI

private enum ToolbarMetrics {
    static let avatarSide: CGFloat = 34
    static let unreadDotSide: CGFloat = ChogumiSpacing.xs
    static let unreadDotStrokeWidth: CGFloat = 1.5
    static let unreadDotOffset: CGFloat = 1
}

/// 今日顶栏左侧圆形头像入口（带社区未读提醒点，剥离共享玻璃背景）。
struct TodayLeadingAvatarButton: View {
    let rawAvatarURL: String?
    let hasUnread: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .topTrailing) {
                ShellAvatarView(
                    rawURL: rawAvatarURL,
                    size: ToolbarMetrics.avatarSide,
                    placeholderSymbolFont: ChogumiTypography.body
                )

                if hasUnread {
                    Circle()
                        .fill(ChogumiColors.accent)
                        .strokeBorder(
                            ChogumiColors.canvas,
                            lineWidth: ToolbarMetrics.unreadDotStrokeWidth
                        )
                        .frame(
                            width: ToolbarMetrics.unreadDotSide,
                            height: ToolbarMetrics.unreadDotSide
                        )
                        .offset(
                            x: ToolbarMetrics.unreadDotOffset,
                            y: -ToolbarMetrics.unreadDotOffset
                        )
                        .accessibilityHidden(true)
                }
            }
            .frame(
                minWidth: ChogumiControlMetrics.circularIconSide,
                minHeight: ChogumiControlMetrics.circularIconSide,
                alignment: .leading
            )
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: hasUnread ? "打开个人面板，有未读提醒" : "打开个人面板"))
    }
}

/// 今日顶栏右侧「每日放送」日历图标入口。
struct TodayTrailingCalendarButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            SwiftUI.Label {
                Text(verbatim: "每日放送")
            } icon: {
                Image(systemName: "calendar")
            }
            .labelStyle(.iconOnly)
            .font(ChogumiTypography.actionPrimary)
        }
    }
}

/// 今日各区块统一标题栏（可选行尾 `>= 44×44pt` 无障碍热区跳转箭头）。
struct TodaySectionHeader: View {
    let title: String
    let trailingAccessibilityLabel: String?
    let onTrailingTap: (() -> Void)?

    init(
        title: String,
        trailingAccessibilityLabel: String? = nil,
        onTrailingTap: (() -> Void)? = nil
    ) {
        self.title = title
        self.trailingAccessibilityLabel = trailingAccessibilityLabel
        self.onTrailingTap = onTrailingTap
    }

    var body: some View {
        HStack(alignment: .center, spacing: ChogumiSpacing.xs) {
            Text(verbatim: title)
                .font(ChogumiTypography.sectionTitle)
                .foregroundStyle(ChogumiColors.inkPrimary)

            Spacer(minLength: ChogumiSpacing.xs)

            if let onTrailingTap {
                Button(action: onTrailingTap) {
                    Image(systemName: "chevron.right")
                        .font(ChogumiTypography.actionCompact)
                        .foregroundStyle(ChogumiColors.inkTertiary)
                        .accessibilityHidden(true)
                        .frame(
                            minWidth: ChogumiControlMetrics.circularIconSide,
                            minHeight: ChogumiControlMetrics.circularIconSide,
                            alignment: .trailing
                        )
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    Text(verbatim: trailingAccessibilityLabel ?? "查看\(title)")
                )
            }
        }
        .padding(.horizontal, ChogumiSpacing.md)
    }
}
