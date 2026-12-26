import ChogumiModel
import CoreGraphics
import Foundation
import SwiftUI

// MARK: - 侧栏与统一消息中心几何常量表（4pt 网格）

public enum SidebarLayoutMetrics {
    public nonisolated static let avatarSize: CGFloat = 48
    public nonisolated static let bellOrbSize: CGFloat = ChogumiControlMetrics.circularIconSide
    public nonisolated static let settingsOrbSize: CGFloat = ChogumiControlMetrics.circularIconSide
    public nonisolated static let headerTitleSubtitleSpacing: CGFloat = 2
    public nonisolated static let headerBottomSpacing: CGFloat = ChogumiSpacing.xl
    public nonisolated static let menuRowMinHeight: CGFloat = ChogumiControlMetrics.circularIconSide
    public nonisolated static let menuRowSpacing: CGFloat = 2
    public nonisolated static let menuIconBaseFontSize: CGFloat = 20
    public nonisolated static let menuIconColumnWidth: CGFloat = 26
    public nonisolated static let menuIconTextGap: CGFloat = ChogumiSpacing.sm
    public nonisolated static let contentHorizontalPadding: CGFloat = ChogumiReadingMetrics.horizontalMargin
    public nonisolated static let ambientWashCoverageRatio: CGFloat = 0.34
    public nonisolated static let unreadBadgeMinWidth: CGFloat = 18
    public nonisolated static let unreadBadgeHeight: CGFloat = 18
    public nonisolated static let unreadBadgeHorizontalPadding: CGFloat = 5
    public nonisolated static let groupDividerVerticalPadding: CGFloat = ChogumiSpacing.sm
    public nonisolated static let skeletonNameWidth: CGFloat = 112
    public nonisolated static let skeletonHandleWidth: CGFloat = 76
}

public enum InboxLayoutMetrics {
    public nonisolated static let navSegmentedWidth: CGFloat = 152
    public nonisolated static let noticeAvatarSize: CGFloat = 40
    public nonisolated static let noticeUnreadDotSize: CGFloat = 8
    public nonisolated static let pmRowAvatarSize: CGFloat = 46
    public nonisolated static let pmPeerNavAvatarSize: CGFloat = 26
    public nonisolated static let pmBubbleAvatarSize: CGFloat = 30
    public nonisolated static let pmBubbleOuterRadius: CGFloat = 19
    public nonisolated static let pmBubbleInnerSeamRadius: CGFloat = 6
    public nonisolated static let pmBubbleHorizontalPadding: CGFloat = 14
    public nonisolated static let pmBubbleVerticalPadding: CGFloat = 10
    public nonisolated static let pmBubbleMaxWidthFraction: CGFloat = 0.76
    public nonisolated static let pmBubbleFallbackMaxWidth: CGFloat = 280
    public nonisolated static let pmSameRunGap: CGFloat = 3
    public nonisolated static let pmDifferentRunGap: CGFloat = 14
    public nonisolated static let pmComposerSendOrbSize: CGFloat = 34
    public static nonisolated let pmComposerFieldMinHeight: CGFloat = 38
    public static nonisolated let pmComposerFieldMaxHeight: CGFloat = 112
    public static nonisolated let recipientAvatarSize: CGFloat = 40
}

/// 右侧操作和「+」菜单共用一个判断。未连接时只禁用附件，不影响文字发送。
public enum DollarsComposerAction: Equatable, Sendable {
    case record, send, uploading

    public init(text: String, hasAttachment: Bool, uploading: Bool) {
        if uploading { self = .uploading }
        else if hasAttachment || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { self = .send }
        else { self = .record }
    }
}

/// 聊天室用扣除上下栏后的可见高度计算底边，所有位置都从正文起点量起。
public struct DollarsViewport: Equatable, Sendable {
    public let top: CGFloat
    public let height: CGFloat
    public let bottom: CGFloat

    public init(top: CGFloat, height: CGFloat, contentHeight: CGFloat) {
        self.top = top
        self.height = height
        bottom = max(0, contentHeight - height)
    }

    public var nearBottom: Bool { bottom == 0 || bottom - top < ChogumiSpacing.sm }

    /// 首屏到达时只继承用户向上翻过的距离，不继承占位内容的回弹或估高。
    public var distanceFromBottom: CGFloat { nearBottom ? 0 : bottom - max(0, top) }

    public func offsetFromBottom(_ distance: CGFloat) -> CGFloat {
        min(bottom, max(0, bottom - distance))
    }

    /// 只校正内容边界变化后留下的空隙或遮挡。单独的系统位置回写不能再触发定位。
    public func bottomCorrection(after previous: Self) -> CGFloat? {
        guard height > 0, bottom > 0, abs(bottom - previous.bottom) > 0.5,
              abs(bottom - top) > ChogumiSpacing.sm else { return nil }
        return bottom
    }
}

/// 只读短信会话（系统通知或网页未渲染回复表单）的底部提示栏：
/// 挂载于 `PmConversationScreen` 的 `.safeAreaBar(edge: .bottom)`，采用原生 Liquid Glass 承载，零交互动作、零中点符号与零硬编码色值。
public struct ChogumiPmReadOnlyNoticeBar: View {
    public nonisolated static let noticeText = "此会话不支持回复"

    public init() {}

    public var body: some View {
        HStack(spacing: ChogumiSpacing.xs) {
            Image(systemName: "lock.fill")
                .font(ChogumiTypography.meta)
                .foregroundStyle(ChogumiColors.inkTertiary)
                .accessibilityHidden(true)

            Text(verbatim: Self.noticeText)
                .font(ChogumiTypography.meta)
                .foregroundStyle(ChogumiColors.inkSecondary)
                .lineLimit(2)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, ChogumiSpacing.md)
        .frame(maxWidth: .infinity, minHeight: InboxLayoutMetrics.pmComposerFieldMinHeight)
        .padding(.vertical, ChogumiSpacing.xxs)
        .glassEffect(.regular, in: ChogumiCornerShape(radius: ChogumiRadius.xxl))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 统一消息中心文案与未读数格式化

public enum PmUnreadBadgeFormatting {
    /// 未读角标紧凑文案：0 或负数返回 `nil`，超过 99 显示 `"99+"`。
    public nonisolated static func compactText(_ count: Int) -> String? {
        guard count > 0 else { return nil }
        return count > 99 ? "99+" : String(count)
    }
}

public extension InboxTab {
    nonisolated var title: String {
        switch self {
        case .notices: "通知"
        case .messages: "短信"
        }
    }

    /// 顶栏分段器文案：有未读时附带等宽紧凑计数，无未读时保持纯标题。
    nonisolated func segmentedTitle(unreadCount: Int) -> String {
        if let badge = PmUnreadBadgeFormatting.compactText(unreadCount) {
            return "\(title) \(badge)"
        }
        return title
    }
}

// MARK: - 50 种社区通知动作文案真源

public extension NoticeKind {
    nonisolated var actionLabel: String {
        switch self {
        case .unknown:
            "收到新通知"
        case .groupTopicReply:
            "在你的小组话题中发表了新回复"
        case .groupPostReply:
            "在小组话题中回复了你"
        case .subjectTopicReply:
            "在你的条目讨论中发表了新回复"
        case .subjectPostReply:
            "在条目讨论中回复了你"
        case .characterTopicReply:
            "在角色讨论中发表了新回复"
        case .characterPostReply:
            "在角色讨论中回复了你"
        case .blogTopicReply:
            "在你的日志中发表了新回复"
        case .blogPostReply:
            "在日志中回复了你"
        case .episodeTopicReply:
            "在章节讨论中发表了新回复"
        case .episodePostReply:
            "在章节讨论中回复了你"
        case .indexComment:
            "在目录中给你留言了"
        case .indexReply:
            "在目录中回复了你"
        case .personReply:
            "在人物讨论中回复了你"
        case .requestFriend:
            "请求与你成为好友"
        case .acceptFriend:
            "通过了你的好友请求"
        case .doujinClubTopicReply:
            "在你的社团讨论中发表了新回复"
        case .doujinClubPostReply:
            "在社团讨论中回复了你"
        case .doujinSubjectReply:
            "在同人作品中回复了你"
        case .doujinEventTopicReply:
            "在你的展会讨论中发表了新回复"
        case .doujinEventPostReply:
            "在展会讨论中回复了你"
        case .timelineReply:
            "回复了你的吐槽"
        case .groupMention:
            "在小组话题中提到了你"
        case .subjectMention:
            "在条目讨论中提到了你"
        case .characterMention:
            "在角色讨论中提到了你"
        case .personMention:
            "在人物讨论中提到了你"
        case .indexMention:
            "在目录中提到了你"
        case .timelineMention:
            "在动态中提到了你"
        case .blogMention:
            "在日志中提到了你"
        case .episodeMention:
            "在章节讨论中提到了你"
        case .doujinClubShoutboxMention:
            "在社团的留言板中提到了你"
        case .doujinClubTopicMention:
            "在社团讨论中提到了你"
        case .doujinSubjectMention:
            "在同人作品中提到了你"
        case .doujinEventTopicMention:
            "在展会讨论中提到了你"
        case .subjectPatchAccepted:
            "你的条目修改已被接受"
        case .episodePatchAccepted:
            "你的章节修改已被接受"
        case .subjectPatchRejected:
            "你的条目修改已被拒绝"
        case .episodePatchRejected:
            "你的章节修改已被拒绝"
        case .subjectPatchExpired:
            "你的条目修改已经过期"
        case .episodePatchExpired:
            "你的章节修改已经过期"
        case .characterPatchAccepted:
            "你的角色修改已被接受"
        case .personPatchAccepted:
            "你的人物修改已被接受"
        case .characterPatchRejected:
            "你的角色修改已被拒绝"
        case .personPatchRejected:
            "你的人物修改已被拒绝"
        case .characterPatchExpired:
            "你的角色修改已经过期"
        case .personPatchExpired:
            "你的人物修改已经过期"
        case .subjectPatchReply:
            "你参与的条目修改有新回复"
        case .episodePatchReply:
            "你参与的章节修改有新回复"
        case .characterPatchReply:
            "你参与的角色修改有新回复"
        case .personPatchReply:
            "你参与的人物修改有新回复"
        }
    }
}

public enum NoticeDisplayPresentation {
    /// 清洗目标标题：去首尾空白；好友类通知若标题与发送人显示名完全重合则返回 `nil` 避免双行重复。
    public nonisolated static func targetTitle(for notice: NoticeBo) -> String? {
        let trimmed = notice.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if notice.kind.place == .sender,
           trimmed.caseInsensitiveCompare(notice.sender.displayName) == .orderedSame {
            return nil
        }
        return trimmed
    }

    /// 供无障碍朗读的单行完整描述。
    public nonisolated static func accessibilitySummary(
        for notice: NoticeBo,
        timeText: String
    ) -> String {
        var parts: [String] = []
        if notice.unread {
            parts.append("未读")
        }
        parts.append(notice.sender.displayName)
        parts.append(notice.kind.actionLabel)
        if let target = targetTitle(for: notice) {
            parts.append("「\(target)」")
        }
        if !timeText.isEmpty {
            parts.append(timeText)
        }
        return parts.joined(separator: "，")
    }
}

// MARK: - 站内短信日期与气泡几何

public enum PmDateFormatting {
    /// 格式化短信会话列表的无时区日历日期（今天 / 昨天 / 同年 `M 月 D 日` / 跨年 `YYYY 年 M 月 D 日`）。
    public nonisolated static func formatCalendarDate(
        _ date: CalendarDate?,
        nowMillis: Int64,
        timeZone: TimeZone = BangumiSite.displayTimeZone
    ) -> String {
        guard let date else { return "" }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone

        let now = Date(timeIntervalSince1970: TimeInterval(nowMillis) / 1000.0)
        let nowComps = calendar.dateComponents([.year, .month, .day], from: now)
        let nowYear = nowComps.year ?? 1970
        let nowAnchor = calendar.date(
            from: DateComponents(year: nowYear, month: nowComps.month ?? 1, day: nowComps.day ?? 1, hour: 12)
        )
        let targetAnchor = calendar.date(
            from: DateComponents(year: date.year, month: date.month, day: date.day, hour: 12)
        )

        if let nowAnchor, let targetAnchor,
           let dayDiff = calendar.dateComponents([.day], from: targetAnchor, to: nowAnchor).day {
            if dayDiff == 0 {
                return "今天"
            }
            if dayDiff == 1 {
                return "昨天"
            }
        }

        if date.year == nowYear {
            return "\(String(date.month)) 月 \(String(date.day)) 日"
        }
        return "\(String(date.year)) 年 \(String(date.month)) 月 \(String(date.day)) 日"
    }
}

/// 短信气泡连续归组四角圆角几何：单条或外侧保持 `19pt` 柔和圆角，同组相邻贴合侧收紧至 `6pt`。
public struct PmBubbleCornerRadii: Sendable, Equatable, Hashable {
    public let topLeading: CGFloat
    public let topTrailing: CGFloat
    public let bottomLeading: CGFloat
    public let bottomTrailing: CGFloat

    public nonisolated init(
        topLeading: CGFloat,
        topTrailing: CGFloat,
        bottomLeading: CGFloat,
        bottomTrailing: CGFloat
    ) {
        self.topLeading = topLeading
        self.topTrailing = topTrailing
        self.bottomLeading = bottomLeading
        self.bottomTrailing = bottomTrailing
    }

    public nonisolated static func resolve(
        mine: Bool,
        startsRun: Bool,
        endsRun: Bool
    ) -> PmBubbleCornerRadii {
        let outer = InboxLayoutMetrics.pmBubbleOuterRadius
        let seam = InboxLayoutMetrics.pmBubbleInnerSeamRadius
        if mine {
            return PmBubbleCornerRadii(
                topLeading: outer,
                topTrailing: startsRun ? outer : seam,
                bottomLeading: outer,
                bottomTrailing: endsRun ? outer : seam
            )
        } else {
            return PmBubbleCornerRadii(
                topLeading: startsRun ? outer : seam,
                topTrailing: outer,
                bottomLeading: endsRun ? outer : seam,
                bottomTrailing: outer
            )
        }
    }

    public var rectangleCornerRadii: RectangleCornerRadii {
        RectangleCornerRadii(
            topLeading: topLeading,
            bottomLeading: bottomLeading,
            bottomTrailing: bottomTrailing,
            topTrailing: topTrailing
        )
    }
}

/// 私信气泡固有宽封顶布局：
/// 子视图在不超过 `maxWidth` 的前提下按内容固有宽度自然收缩，
/// 避免 SwiftUI `.frame(maxWidth:)` 在 `HStack` 内将短消息气泡强行拉伸至最大宽度，
/// 并令背景圆角与长按菜单热区精确贴合气泡实际尺寸。
public struct PmBubbleMaxWidthLayout: Layout {
    public let maxWidth: CGFloat

    public init(maxWidth: CGFloat) {
        self.maxWidth = max(0, maxWidth)
    }

    public nonisolated static func resolvedMaxBubbleWidth(
        containerWidth: CGFloat,
        mine: Bool
    ) -> CGFloat {
        guard containerWidth.isFinite, containerWidth > 0 else {
            return InboxLayoutMetrics.pmBubbleFallbackMaxWidth
        }
        let fractionCap = min(containerWidth * InboxLayoutMetrics.pmBubbleMaxWidthFraction, 340)
        let rowWidth = max(0, containerWidth - ChogumiSpacing.md * 2)
        let rowAvailable: CGFloat = mine
            ? rowWidth - ChogumiSpacing.xxl - ChogumiSpacing.xs
            : rowWidth - InboxLayoutMetrics.pmBubbleAvatarSize - ChogumiSpacing.xxl - ChogumiSpacing.xs * 2
        guard rowAvailable > 0 else {
            return max(1, fractionCap)
        }
        return max(1, min(fractionCap, rowAvailable))
    }

    public func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        guard let subview = subviews.first else { return .zero }
        let proposedLimit: CGFloat = if let proposed = proposal.width, proposed.isFinite {
            min(max(0, proposed), maxWidth)
        } else {
            maxWidth
        }
        let measured = subview.sizeThatFits(
            ProposedViewSize(width: proposedLimit, height: proposal.height)
        )
        let upperBound: CGFloat = if let proposed = proposal.width, proposed.isFinite, proposed > 0 {
            proposedLimit
        } else {
            maxWidth
        }
        return CGSize(
            width: min(measured.width, upperBound),
            height: measured.height
        )
    }

    public func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        guard let subview = subviews.first else { return }
        subview.place(
            at: bounds.origin,
            anchor: .topLeading,
            proposal: ProposedViewSize(bounds.size)
        )
    }
}

// MARK: - 侧栏顶部柔和头像氛围光洗

/// 侧栏顶部克制版头像环境氛围背景（仅染亮顶部约 1/3 区域后无痕溶入画布底色，保持中下区编辑感留白克制）。
public struct ChogumiSidebarAmbientBackdrop: View {
    public let palette: CoverAmbientPalette

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(palette: CoverAmbientPalette) {
        self.palette = palette
    }

    public var body: some View {
        let isDark = colorScheme == .dark
        let primary = palette.profileGlowPrimary(for: colorScheme)
        let secondary = palette.profileGlowSecondary(for: colorScheme)

        GeometryReader { proxy in
            let height = max(proxy.size.height, 400)
            let washHeight = height * SidebarLayoutMetrics.ambientWashCoverageRatio

            ZStack(alignment: .top) {
                ChogumiColors.canvas

                LinearGradient(
                    stops: [
                        .init(color: primary.opacity(isDark ? 0.56 : 0.44), location: 0.00),
                        .init(color: secondary.opacity(isDark ? 0.34 : 0.24), location: 0.52),
                        .init(color: ChogumiColors.canvas.opacity(0), location: 1.00),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: washHeight)

                RadialGradient(
                    stops: [
                        .init(color: primary.opacity(isDark ? 0.40 : 0.30), location: 0.00),
                        .init(color: ChogumiColors.canvas.opacity(0), location: 1.00),
                    ],
                    center: UnitPoint(x: 0.18, y: 0.18),
                    startRadius: 8,
                    endRadius: max(proxy.size.width * 0.85, washHeight * 0.72)
                )
                .frame(height: washHeight)
            }
            .animation(
                reduceMotion ? nil : .easeOut(duration: 0.32),
                value: palette
            )
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
