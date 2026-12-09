import ChogumiModel
import SwiftUI

// MARK: - 共享人物圆形头像网格尺度与列数推导（「谁在看」与「好友列表」唯一真源）

/// 圆形头像人物网格（「谁在看」、好友/关注列表共用）几何与排版常量，严禁视图内硬编码魔数。
public enum ChogumiPersonGridMetrics {
    /// 标准宽度（4 列）头像直径。
    public nonisolated static let avatarSizeRegular: CGFloat = 68
    /// 紧凑宽度或无障碍字号（3 列）头像直径。
    public nonisolated static let avatarSizeCompact: CGFloat = 76
    /// 极窄容器（2 列）头像直径。
    public nonisolated static let avatarSizeNarrow: CGFloat = 84

    /// 启用 4 列网格的最小容器宽度（覆盖 393pt–440pt 标准 iPhone 屏宽，375pt 自动落 3 列）。
    public nonisolated static let fourColumnMinWidth: CGFloat = 384
    /// 启用 3 列网格的最小容器宽度。
    public nonisolated static let threeColumnMinWidth: CGFloat = 280

    public nonisolated static let horizontalSpacing: CGFloat = ChogumiSpacing.sm
    public nonisolated static let verticalSpacing: CGFloat = ChogumiSpacing.lg
    public nonisolated static let itemInnerSpacing: CGFloat = ChogumiSpacing.xs

    /// 挂接在头像边缘的评分与好友胶囊共享的画布色镂空描边宽度。
    public nonisolated static let badgeKnockoutBorderWidth: CGFloat = 1.5
    public nonisolated static let badgeKnockoutOutset: CGFloat = 0.75
    public nonisolated static let badgeHorizontalPadding: CGFloat = 6
    public nonisolated static let badgeVerticalPadding: CGFloat = 2
    public nonisolated static let ratingBadgeSpacing: CGFloat = 2
    public nonisolated static let ratingBadgeOffsetX: CGFloat = 5
    public nonisolated static let ratingBadgeOffsetY: CGFloat = 2
    public nonisolated static let friendBadgeOffsetX: CGFloat = 4
    public nonisolated static let friendBadgeOffsetY: CGFloat = -3
    public nonisolated static let defaultViewportWidth: CGFloat = 393
    public nonisolated static let selectedChipCountOpacity: Double = 0.84

    public nonisolated static let skeletonItemCount: Int = 12
    public nonisolated static let skeletonNameWidth: CGFloat = 52
    public nonisolated static let skeletonNameHeight: CGFloat = 11
}

/// 圆形头像人物网格自适应列数与头像尺寸纯函数。
public enum ChogumiPersonGridLayout {
    public nonisolated static func columnCount(
        forAvailableWidth width: CGFloat,
        isAccessibilitySize: Bool
    ) -> Int {
        guard width.isFinite else { return 3 }
        if isAccessibilitySize {
            return width >= ChogumiPersonGridMetrics.threeColumnMinWidth ? 3 : 2
        }
        if width >= ChogumiPersonGridMetrics.fourColumnMinWidth {
            return 4
        }
        if width >= ChogumiPersonGridMetrics.threeColumnMinWidth {
            return 3
        }
        return 2
    }

    public nonisolated static func avatarDiameter(forColumnCount columns: Int) -> CGFloat {
        switch columns {
        case ...2:
            return ChogumiPersonGridMetrics.avatarSizeNarrow
        case 3:
            return ChogumiPersonGridMetrics.avatarSizeCompact
        default:
            return ChogumiPersonGridMetrics.avatarSizeRegular
        }
    }

    /// 紧凑计数文案（`>= 10_000` 显示 `1.9万`，`< 10_000` 显示无千分位纯数字，供「谁在看」状态胶囊与同类统计复用）。
    public nonisolated static func compactCountText(_ count: Int) -> String? {
        guard count > 0 else { return nil }
        if count >= 10_000 {
            let wan = Double(count) / 10_000.0
            return String(format: "%.1f万", wan)
        }
        return String(count)
    }
}

/// 单个圆形头像网格项的展示语义投影（统一门控 `features.publicRatings` 与 `features.friendMarks`）。
public struct ChogumiPersonGridItemPresentation: Sendable, Equatable, Hashable {
    public let displayName: String
    public let ratingBadgeText: String?
    public let showsFriendBadge: Bool
    public let accessibilityLabel: String

    public nonisolated init(
        displayName: String,
        ratingScore: Int? = nil,
        isFriend: Bool = false,
        features: AppFeatures
    ) {
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        self.displayName = trimmed
        let validScore: Int? = (features.publicRatings && (ratingScore ?? 0) > 0) ? ratingScore : nil
        self.ratingBadgeText = validScore.map { String($0) }
        self.showsFriendBadge = features.friendMarks && isFriend

        var segments: [String] = [trimmed]
        if self.showsFriendBadge {
            segments.append("好友")
        }
        if let validScore {
            segments.append("评分 \(String(validScore)) 分")
        }
        self.accessibilityLabel = segments.joined(separator: "，")
    }
}

/// 共享圆形头像 + 居中昵称/ID 网格单元（「谁在看」面板与未来「好友列表」唯一组件）：
/// - 复用 `MonoCircularAvatarView`，严禁重复绘制头像或回退纹章；
/// - 头像下方仅保留恒定 2 行居中昵称，不叠放日期或状态副行；
/// - 评分胶囊挂接在头像右下边缘（受 `features.publicRatings` 门控），好友胶囊挂接在右上边缘（受 `features.friendMarks` 门控），物理上隔直径绝不碰撞。
public struct ChogumiPersonGridItem: View {
    public let avatarURL: String?
    public let displayName: String
    public let seed: Int
    public let avatarSize: CGFloat
    public let ratingScore: Int?
    public let isFriend: Bool
    public let features: AppFeatures
    public let zoomTarget: ChogumiPushZoomTarget?
    public let zoomSurface: String
    public let onTap: @MainActor () -> Void

    public init(
        avatarURL: String?,
        displayName: String,
        seed: Int,
        avatarSize: CGFloat = ChogumiPersonGridMetrics.avatarSizeRegular,
        ratingScore: Int? = nil,
        isFriend: Bool = false,
        features: AppFeatures,
        zoomTarget: ChogumiPushZoomTarget? = nil,
        zoomSurface: String = "personGrid",
        onTap: @escaping @MainActor () -> Void
    ) {
        self.avatarURL = avatarURL
        self.displayName = displayName
        self.seed = seed
        self.avatarSize = max(1, avatarSize)
        self.ratingScore = ratingScore
        self.isFriend = isFriend
        self.features = features
        self.zoomTarget = zoomTarget
        self.zoomSurface = zoomSurface
        self.onTap = onTap
    }

    public var body: some View {
        let presentation = ChogumiPersonGridItemPresentation(
            displayName: displayName,
            ratingScore: ratingScore,
            isFriend: isFriend,
            features: features
        )

        Button(action: onTap) {
            VStack(spacing: ChogumiPersonGridMetrics.itemInnerSpacing) {
                MonoCircularAvatarView(
                    rawURL: avatarURL,
                    name: presentation.displayName,
                    seed: seed,
                    size: avatarSize
                )
                .overlay(alignment: .topTrailing) {
                    if presentation.showsFriendBadge {
                        friendPill
                            .offset(
                                x: ChogumiPersonGridMetrics.friendBadgeOffsetX,
                                y: ChogumiPersonGridMetrics.friendBadgeOffsetY
                            )
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if let ratingText = presentation.ratingBadgeText {
                        ratingPill(text: ratingText)
                            .offset(
                                x: ChogumiPersonGridMetrics.ratingBadgeOffsetX,
                                y: ChogumiPersonGridMetrics.ratingBadgeOffsetY
                            )
                    }
                }

                Text(verbatim: presentation.displayName)
                    .font(ChogumiTypography.meta.weight(.medium))
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2, reservesSpace: true)
                    .frame(maxWidth: .infinity)
            }
            .contentShape(.rect)
        }
        .buttonStyle(ChogumiTactileKeyButtonStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: presentation.accessibilityLabel))
        .accessibilityAddTraits(.isButton)
        .chogumiCardZoomSource(
            target: zoomTarget,
            surface: zoomSurface,
            cornerRadius: ChogumiRadius.md
        )
    }

    private var friendPill: some View {
        Text(verbatim: "好友")
            .font(ChogumiTypography.badge.weight(.bold))
            .foregroundStyle(ChogumiColors.onAccent)
            .lineLimit(1)
            .padding(.horizontal, ChogumiPersonGridMetrics.badgeHorizontalPadding)
            .padding(.vertical, ChogumiPersonGridMetrics.badgeVerticalPadding)
            .background(ChogumiColors.accent, in: .capsule)
            .overlay {
                Capsule()
                    .strokeBorder(
                        ChogumiColors.canvas,
                        lineWidth: ChogumiPersonGridMetrics.badgeKnockoutBorderWidth
                    )
            }
            .fixedSize()
            .accessibilityHidden(true)
    }

    private func ratingPill(text: String) -> some View {
        HStack(spacing: ChogumiPersonGridMetrics.ratingBadgeSpacing) {
            Image(systemName: "star.fill")
                .font(ChogumiTypography.badge)
                .imageScale(.small)
                .foregroundStyle(ChogumiColors.ratingStar)

            Text(verbatim: text)
                .font(ChogumiTypography.numericBadge)
                .foregroundStyle(ChogumiColors.coverBadgeForeground)
                .lineLimit(1)
        }
        .padding(.horizontal, ChogumiPersonGridMetrics.badgeHorizontalPadding)
        .padding(.vertical, ChogumiPersonGridMetrics.badgeVerticalPadding)
        .background(ChogumiColors.coverBadgeSurface, in: .capsule)
        .overlay {
            Capsule()
                .strokeBorder(
                    ChogumiColors.coverBadgeBorder,
                    lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                )
        }
        .overlay {
            Capsule()
                .strokeBorder(
                    ChogumiColors.canvas,
                    lineWidth: ChogumiPersonGridMetrics.badgeKnockoutBorderWidth
                )
                .padding(-ChogumiPersonGridMetrics.badgeKnockoutOutset)
        }
        .fixedSize()
        .accessibilityHidden(true)
    }
}

/// 圆形头像人物网格首屏占位骨架，几何尺度与真实单元严格一致，杜绝加载跳动。
public struct ChogumiPersonGridItemSkeleton: View {
    public let avatarSize: CGFloat

    public init(avatarSize: CGFloat = ChogumiPersonGridMetrics.avatarSizeRegular) {
        self.avatarSize = max(1, avatarSize)
    }

    public var body: some View {
        VStack(spacing: ChogumiPersonGridMetrics.itemInnerSpacing) {
            Circle()
                .fill(ChogumiColors.skeletonFill)
                .frame(width: avatarSize, height: avatarSize)

            VStack(spacing: ChogumiSpacing.xxs) {
                Capsule()
                    .fill(ChogumiColors.skeletonFill)
                    .frame(
                        width: ChogumiPersonGridMetrics.skeletonNameWidth,
                        height: ChogumiPersonGridMetrics.skeletonNameHeight
                    )
                Color.clear
                    .frame(height: ChogumiPersonGridMetrics.skeletonNameHeight)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }
}
