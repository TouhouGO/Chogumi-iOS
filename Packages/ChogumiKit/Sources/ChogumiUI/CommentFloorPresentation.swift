import ChogumiModel
import Foundation
import Observation
import SwiftUI
#if canImport(UIKit)
import UIKit
import UIKit.UIGestureRecognizerSubclass
#endif

// MARK: - 评论楼层共享几何尺度

/// 全应用统一评论楼层、楼中楼与贴贴芯片的几何尺度常量（均直接引用唯一真源 `ChogumiReadingMetrics`）。
public enum CommentFloorMetrics {
    public nonisolated static let mainAvatarSize: CGFloat = ChogumiReadingMetrics.floorMainAvatarSize
    public nonisolated static let replyAvatarSize: CGFloat = ChogumiReadingMetrics.floorReplyAvatarSize
    public nonisolated static let avatarGap: CGFloat = ChogumiReadingMetrics.floorAvatarGap

    public nonisolated static let horizontalPadding: CGFloat = ChogumiReadingMetrics.horizontalMargin
    public nonisolated static let verticalPadding: CGFloat = ChogumiReadingMetrics.floorVerticalPadding
    public nonisolated static let replyVerticalPadding: CGFloat = ChogumiReadingMetrics.replyVerticalPadding

    public nonisolated static let bodyTopGap: CGFloat = ChogumiReadingMetrics.floorHeaderToBodyGap
    public nonisolated static let replyBodyTopGap: CGFloat = ChogumiReadingMetrics.replyHeaderToBodyGap
    public nonisolated static let reactionsTopGap: CGFloat = ChogumiReadingMetrics.floorBodyToReactionsGap

    public nonisolated static let replyThreadTopGap: CGFloat = ChogumiReadingMetrics.replyThreadTopGap
    public nonisolated static let replyRailWidth: CGFloat = 2
    public nonisolated static let replyRailVerticalInset: CGFloat = ChogumiSpacing.xxs
    public nonisolated static let replyIndent: CGFloat = ChogumiReadingMetrics.replyIndent
    public nonisolated static let initialVisibleReplies: Int = 2

    /// 阅读列表的主楼和楼中楼分别扣除实际使用的两侧边距和回复缩进。
    public nonisolated static func bodyWidth(columnWidth: CGFloat?, isReply: Bool) -> CGFloat? {
        guard let columnWidth, columnWidth.isFinite else { return nil }
        let width = columnWidth - horizontalPadding * 2 - (isReply ? replyIndent : 0)
        return width > 1 ? width : nil
    }

    public nonisolated static let collapsedBodyLineLimit: Int = 6
    public nonisolated static let collapsedBodyMaxImages: Int = 1
    public nonisolated static let collapsedImageLineCost: Int = 3
    public nonisolated static let collapsedRichBlockLineCost: Int = 3

    public nonisolated static let pillHorizontalPadding: CGFloat = 6
    public nonisolated static let pillVerticalPadding: CGFloat = 2

    public nonisolated static let reactionChipSmileySize: CGFloat = 20
    public nonisolated static let reactionChipMinHeight: CGFloat = 28
    public nonisolated static let reactionChipCornerRadius: CGFloat = 14
    public nonisolated static let reactionChipHorizontalPadding: CGFloat = 10
    public nonisolated static let reactionChipGap: CGFloat = ChogumiSpacing.xxs
    public nonisolated static let reactionChipSpacing: CGFloat = 6
    public nonisolated static let reactionChipHitExpansion: CGFloat = 3

    public nonisolated static let popoverMinWidth: CGFloat = 216
    public nonisolated static let popoverActionRowMinHeight: CGFloat = ChogumiControlMetrics.primaryButtonMinHeight
    public nonisolated static let popoverActionIconWidth: CGFloat = ChogumiSpacing.lg
}

/// 评论楼层正文折叠/展开触发器纯状态投影：
/// - 仅在整行/图片折叠实际截断内容时可见；
/// - 折叠态隐藏了后续图片时附带「还有 N 张图片」提示（零中点、零千分位逗号、半角数字空格）。
public struct CommentFloorCollapseTogglePresentation: Sendable, Equatable, Hashable {
    public let isVisible: Bool
    public let isExpanded: Bool
    public let title: String
    public let symbolName: String
    public let hiddenImagesHint: String?
    public let accessibilityLabel: String

    public nonisolated init(
        isExpanded: Bool,
        summary: BBCodeCollapseSummary
    ) {
        self.isVisible = summary.isTruncated
        self.isExpanded = isExpanded
        self.title = isExpanded ? "收起" : "展开全文"
        self.symbolName = isExpanded ? "chevron.up" : "chevron.down"
        if !isExpanded, summary.hiddenImageCount > 0 {
            let hint = "还有 \(String(summary.hiddenImageCount)) 张图片"
            self.hiddenImagesHint = hint
            self.accessibilityLabel = "展开全文，\(hint)"
        } else {
            self.hiddenImagesHint = nil
            self.accessibilityLabel = self.title
        }
    }
}

// MARK: - 两行可视化贴贴表情网格几何

/// 贴贴表情选择器两行网格几何与有效贴贴过滤唯一真源：
/// 8 个作品吐槽表情排为 `4×2`，12 个常规讨论表情排为 `6×2`，每格 `44×44pt` 内置 `24×24pt` Bangumi 原版表情图。
public enum ReactionGridLayout {
    public nonisolated static let rows: Int = 2
    public nonisolated static let cellSize: CGFloat = 44
    public nonisolated static let smileySize: CGFloat = 24
    public nonisolated static let horizontalPadding: CGFloat = ChogumiSpacing.xs

    /// 给定表情总数时的单行列数：`max(1, (count + 1) / 2)`（8 -> 4，12 -> 6）。
    public nonisolated static func columns(for count: Int) -> Int {
        guard count > 0 else { return 1 }
        return max(1, (count + rows - 1) / rows)
    }

    /// 将允许贴贴的表情列表均匀拆分为至多 2 行（空数组返回空）。
    public nonisolated static func rows(for palette: [Int]) -> [[Int]] {
        guard !palette.isEmpty else { return [] }
        let perRow = columns(for: palette.count)
        return stride(from: 0, to: palette.count, by: perRow).map { start in
            Array(palette[start..<min(start + perRow, palette.count)])
        }
    }

    /// 按列数计算的网格理想宽度（12 表情为 `6 × 44 + 16 = 280pt`）。
    public nonisolated static func gridWidth(for count: Int) -> CGFloat {
        CGFloat(columns(for: count)) * cellSize + horizontalPadding * 2
    }

    /// 过滤出计数值大于 0 的有效贴贴；为空时楼层底部不渲染任何贴贴行。
    public nonisolated static func activeReactions(from reactions: [CommentReactionBo]) -> [CommentReactionBo] {
        reactions.filter { $0.count > 0 }
    }

    /// 仅用于 VoiceOver 无障碍朗读的表情语义名称（界面上严格以图形呈现，不展示文字标签）。
    public nonisolated static func accessibilityLabel(
        for reactionValue: Int,
        selected: Bool = false,
        count: Int? = nil
    ) -> String {
        let baseName: String = switch reactionValue {
        case 0: "贴心"
        case 54: "鼓掌"
        case 62: "感动"
        case 79: "点赞"
        case 80: "笑哭"
        case 85: "思考"
        case 88: "吃惊"
        case 90: "飙泪"
        case 104: "喝彩"
        case 122: "抱抱"
        case 140: "震撼"
        case 141: "期待"
        default: "表情 \(String(reactionValue))"
        }
        var parts = [baseName]
        if let count, count > 0 {
            parts.append("\(String(count)) 人")
        }
        if selected {
            parts.append("已选择")
        }
        return parts.joined(separator: " ")
    }
}

// MARK: - 楼层头部纯状态投影

/// 评论楼层头部纯状态投影：
/// - 第一行：昵称 + 可选「楼主」+ 收藏状态胶囊（紧跟昵称右侧）+ 楼中楼行内时间；
/// - 第二行（仅主楼）：相对时间或日期（紧落昵称正下方）；
/// - 右上角：受 `publicRatings` 门控的评分胶囊（`"★ 9"`）与可选楼层号（`"#1"` / `"#1-2"`）；
/// - 严格零中点分隔符与零千分位逗号。
public struct CommentFloorHeaderPresentation: Sendable, Equatable, Hashable {
    public let userName: String
    public let userKey: String
    public let avatarURL: String?
    public let avatarSeed: Int
    public let isOP: Bool
    public let collectionStatusLabel: String?
    private let createdAtMillis: Int64
    public let isReply: Bool
    public let topRightRatingText: String?
    public let floorNumberText: String?

    public nonisolated func timeText(
        nowMillis: Int64,
        timeZone: TimeZone = BangumiSite.displayTimeZone
    ) -> String {
        ChogumiTextFormatting.relativeTimeText(
            millis: createdAtMillis,
            nowMillis: nowMillis,
            timeZone: timeZone
        )
    }

    /// 楼中楼将时间并入第一行昵称尾部。
    public nonisolated var showsInlineTime: Bool {
        isReply && createdAtMillis > 0
    }

    /// 主楼将时间放在昵称正下方第二行。
    public nonisolated var showsSublineTime: Bool {
        !isReply && createdAtMillis > 0
    }

    public nonisolated init(
        item: CommentItemBo,
        subjectType: SubjectType = .unknown,
        opCreatorId: Int? = nil,
        floorNumber: Int? = nil,
        replyIndex: Int? = nil,
        isReply: Bool = false,
        publicRatings: Bool = false
    ) {
        self.userName = userDisplayNameOf(
            username: item.creatorUsername,
            nickname: item.creatorNickname,
            uid: item.creatorId
        )
        self.userKey = userKeyOf(
            username: item.creatorUsername,
            uid: item.creatorId
        )
        self.avatarURL = item.creatorAvatar
        self.avatarSeed = item.creatorId
        self.isOP = opCreatorId != nil && item.creatorId > 0 && item.creatorId == opCreatorId

        if let collection = item.collection, collection.type != .unknown {
            self.collectionStatusLabel = collection.type.displayLabel(for: subjectType)
        } else {
            self.collectionStatusLabel = nil
        }

        self.createdAtMillis = item.createdAtMillis
        self.isReply = isReply

        if publicRatings, let collection = item.collection, collection.rate > 0 {
            self.topRightRatingText = "★ \(String(collection.rate))"
        } else {
            self.topRightRatingText = nil
        }

        if let floorNumber, floorNumber > 0 {
            if let replyIndex, replyIndex > 0 {
                self.floorNumberText = "#\(String(floorNumber))-\(String(replyIndex))"
            } else {
                self.floorNumberText = "#\(String(floorNumber))"
            }
        } else {
            self.floorNumberText = nil
        }
    }
}

// MARK: - 楼中楼展开与深链定位投影

/// 楼中楼显示裁剪与高亮自动展开纯投影（默认展示前 2 条，命中折叠深链目标时自动展开）。
public struct CommentFloorRepliesPresentation: Sendable, Equatable {
    public let visibleReplies: [CommentItemBo]
    public let totalCount: Int
    public let hiddenCount: Int
    public let isExpanded: Bool
    public let isAutoExpandedForHighlight: Bool

    public nonisolated var canToggleExpansion: Bool {
        hiddenCount > 0
    }

    public nonisolated var toggleButtonTitle: String {
        isExpanded ? "收起回复" : "展开其余 \(String(hiddenCount)) 条回复"
    }

    public nonisolated init(
        replies: [CommentItemBo],
        userExpandedOverride: Bool? = nil,
        highlightedPostId: Int? = nil,
        initialLimit: Int = CommentFloorMetrics.initialVisibleReplies
    ) {
        let safeLimit = max(1, initialLimit)
        self.totalCount = replies.count
        self.hiddenCount = max(0, replies.count - safeLimit)

        let autoExpanded: Bool
        if let highlightedPostId, self.hiddenCount > 0 {
            autoExpanded = replies.dropFirst(safeLimit).contains { $0.id == highlightedPostId }
        } else {
            autoExpanded = false
        }
        self.isAutoExpandedForHighlight = autoExpanded
        let expanded = userExpandedOverride ?? autoExpanded
        self.isExpanded = expanded
        self.visibleReplies = (expanded || self.hiddenCount == 0)
            ? replies
            : Array(replies.prefix(safeLimit))
    }
}

// MARK: - 列表之上的楼层展开状态存储

/// 提升至懒加载列表之上的楼层展开态存储，按稳定定长评论 ID 键控，防止滚出重建后丢失展开状态。
@Observable
@MainActor
public final class CommentFloorExpansionStore {
    private var expandedBodyIds: Set<Int> = []
    private var expandedFoldedIds: Set<Int> = []
    private var replyThreadOverrides: [Int: Bool] = [:]

    public init() {}

    public func isBodyExpanded(itemId: Int) -> Bool {
        expandedBodyIds.contains(itemId)
    }

    public func toggleBodyExpanded(itemId: Int) {
        if expandedBodyIds.contains(itemId) {
            expandedBodyIds.remove(itemId)
        } else {
            expandedBodyIds.insert(itemId)
        }
    }

    public func isFoldedExpanded(itemId: Int) -> Bool {
        expandedFoldedIds.contains(itemId)
    }

    public func expandFolded(itemId: Int) {
        expandedFoldedIds.insert(itemId)
    }

    public func replyExpansionOverride(anchorId: Int) -> Bool? {
        replyThreadOverrides[anchorId]
    }

    public func setReplyExpansionOverride(_ expanded: Bool, anchorId: Int) {
        replyThreadOverrides[anchorId] = expanded
    }

    /// 引用跳转或深链定位命中折叠区子回复（第 `initialLimit + 1` 条及之后）时，强制将该主楼回复串展开覆盖设为 `true`。
    public func expandRepliesIfNeededForTarget(
        postId: Int,
        anchorId: Int,
        replies: [CommentItemBo],
        initialLimit: Int = CommentFloorMetrics.initialVisibleReplies
    ) {
        guard postId != anchorId else { return }
        let safeLimit = max(1, initialLimit)
        if replies.dropFirst(safeLimit).contains(where: { $0.id == postId }) {
            replyThreadOverrides[anchorId] = true
        }
    }
}

// MARK: - 楼层内联引用条剧透脱敏投影

/// 楼层内联引用条与回复摘要脱敏投影：解析 BBCode AST 将闭合或截断未闭合的 `[mask]` 剧透统一替换为安全占位符 `██`。
public struct CommentFloorQuotePresentation: Sendable, Equatable, Hashable {
    private nonisolated static let unclosedMaskTailRegex: NSRegularExpression = try! NSRegularExpression(
        pattern: #"\[mask\](?:(?!\[/mask\]).)*$"#,
        options: [.caseInsensitive, .dotMatchesLineSeparators]
    )

    public let author: String
    public let excerpt: String

    public nonisolated init(quote: QuoteHeader) {
        self.author = quote.author
        self.excerpt = Self.sanitizedExcerpt(from: quote.excerpt)
    }

    public nonisolated static func sanitizedExcerpt(from raw: String, maxLength: Int? = nil) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let ns = trimmed as NSString
        let range = NSRange(location: 0, length: ns.length)
        let closedMasks = if unclosedMaskTailRegex.firstMatch(in: trimmed, range: range) != nil {
            trimmed + "[/mask]"
        } else {
            trimmed
        }
        let plain = excerptOf(closedMasks)
        if let maxLength, maxLength > 0, plain.count > maxLength {
            return String(plain.prefix(maxLength)) + "…"
        }
        return plain
    }
}

// MARK: - 楼层长按审核（举报发言 / 与对方绝交）与共享举报草稿投影

/// 评论楼层或他人主页发起的审核写动作（经 `LoginGate` 门控后交给共享 `CommentModerationController`）。
public enum CommentFloorModerationAction: Sendable, Equatable, Hashable {
    case report(target: ReportTarget, displayName: String)
    case block(username: String, displayName: String, sourceAnchorID: String? = nil)
}

/// 楼层长按浮层审核项可见性与举报目标投影：
/// - 仅对他人的有效用户名楼层、社区开启且提供处理回调时生效；
/// - 同时核对 `item.isOwn` 与 `authenticatedUserId == item.creatorId`；
/// - 举报目标唯一委托 `ChogumiModel.floorReportTargetOf`，作品吐槽（`.subjectComments`）自动返回 `nil` 仅保留绝交。
public struct CommentFloorModerationPresentation: Sendable, Equatable, Hashable {
    public let reportTarget: ReportTarget?
    public let canBlock: Bool
    public let targetUsername: String
    public let targetDisplayName: String

    public nonisolated var canReport: Bool {
        reportTarget != nil
    }

    public nonisolated var hasAnyAction: Bool {
        canReport || canBlock
    }

    public nonisolated init(
        item: CommentItemBo,
        surface: CommentSurface?,
        isOpeningPost: Bool,
        authenticatedUserId: Int?,
        communityEnabled: Bool,
        hasHandler: Bool
    ) {
        let trimmedUsername = item.creatorUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        let isOwnFloor = item.isOwn
            || (authenticatedUserId != nil && item.creatorId > 0 && authenticatedUserId == item.creatorId)
        let eligible = hasHandler
            && communityEnabled
            && !isOwnFloor
            && !trimmedUsername.isEmpty

        self.targetUsername = trimmedUsername
        self.targetDisplayName = userDisplayNameOf(
            username: trimmedUsername,
            nickname: item.creatorNickname,
            uid: item.creatorId
        )
        if eligible {
            self.canBlock = true
            if let surface {
                self.reportTarget = floorReportTargetOf(
                    surface: surface,
                    postId: item.id,
                    isPost: isOpeningPost
                )
            } else {
                self.reportTarget = nil
            }
        } else {
            self.canBlock = false
            self.reportTarget = nil
        }
    }
}

/// 共享举报面板状态模型（用户举报与全部评论区楼层举报共用，2000 字上限、动态标题与原地确认态）。
public struct ModerationReportDraft: Sendable, Equatable, Hashable {
    public nonisolated static let maxCommentLength: Int = 2000

    public let target: ReportTarget
    public let displayName: String
    public var selectedReason: UserReportReason?
    public var comment: String
    public var isSubmitting: Bool
    public var submittedMessage: String?

    public nonisolated init(
        target: ReportTarget,
        displayName: String,
        selectedReason: UserReportReason? = nil,
        comment: String = "",
        isSubmitting: Bool = false,
        submittedMessage: String? = nil
    ) {
        self.target = target
        self.displayName = displayName
        self.selectedReason = selectedReason
        self.comment = Self.clampedComment(comment)
        self.isSubmitting = isSubmitting
        self.submittedMessage = submittedMessage
    }

    public nonisolated var canSubmit: Bool {
        selectedReason != nil && !isSubmitting && submittedMessage == nil
    }

    public nonisolated var isFormFrozen: Bool {
        isSubmitting || submittedMessage != nil
    }

    public nonisolated var sheetTitle: String {
        let safeName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        if target.type == .user {
            return safeName.isEmpty ? "举报用户" : "举报 \(safeName)"
        }
        return safeName.isEmpty ? "举报发言" : "举报 \(safeName) 的发言"
    }

    public nonisolated static func clampedComment(_ raw: String) -> String {
        if raw.count <= maxCommentLength {
            return raw
        }
        return String(raw.prefix(maxCommentLength))
    }

    public nonisolated mutating func selectReason(_ reason: UserReportReason) {
        guard !isFormFrozen else { return }
        selectedReason = reason
    }

    public nonisolated mutating func updateComment(_ raw: String) {
        guard !isFormFrozen else { return }
        comment = Self.clampedComment(raw)
    }
}

/// 待二次确认的绝交目标（携带触发楼层的 `sourceAnchorID`，使二次确认浮动气泡精确锚定于被长按楼层的触点）。
public struct ModerationBlockConfirm: Identifiable, Sendable, Equatable, Hashable {
    public let username: String
    public let displayName: String
    public let sourceAnchorID: String?

    public nonisolated var id: String { username }

    public nonisolated init(
        username: String,
        displayName: String,
        sourceAnchorID: String? = nil
    ) {
        self.username = username
        self.displayName = displayName
        self.sourceAnchorID = sourceAnchorID
    }

    public nonisolated var dialogTitle: String {
        let safeName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return "与「\(safeName.isEmpty ? username : safeName)」绝交？"
    }

    public nonisolated func matchesAnchor(_ anchorID: String) -> Bool {
        sourceAnchorID == anchorID
    }
}

// MARK: - 楼层长按浮层紧凑锚点几何

/// 楼层长按操作浮层的紧凑锚点几何（1×1 点锚区 + 严格纵向箭头方向）：
/// 避免直接锚在整层全宽/超长主帖矩形上，导致 UIKit 在垂直空间不足时切到左右侧箭头并把 280pt 浮层压窄裁切。
public struct CommentFloorPopoverAnchor: Sendable, Equatable, Hashable {
    public nonisolated static let horizontalEdgeInset: CGFloat = 24
    public nonisolated static let verticalEdgeInset: CGFloat = 12
    public nonisolated static let anchorSide: CGFloat = 1
    public nonisolated static let defaultEstimatedHeight: CGFloat = 420

    public let rect: CGRect
    public let arrowEdge: Edge

    public nonisolated init(rect: CGRect, arrowEdge: Edge) {
        self.rect = rect
        self.arrowEdge = arrowEdge
    }

    /// 根据楼层局部按压点与视口安全区高度计算 1×1 紧凑锚点与纵向箭头边（仅 `.top` / `.bottom`）：
    /// - `pressLocation` 为 `nil`（如 VoiceOver 无障碍操作）时锚在楼层上部居中；
    /// - 优先朝垂直可用空间更大的一侧弹出，若仍略小于估算高度则在楼层边界内做最小幅度微调，绝不退化为左右侧压窄。
    public nonisolated static func resolve(
        pressLocation: CGPoint?,
        pressYInViewport: CGFloat?,
        floorSize: CGSize,
        viewportHeight: CGFloat,
        estimatedPopoverHeight: CGFloat = defaultEstimatedHeight
    ) -> CommentFloorPopoverAnchor {
        let safeW = floorSize.width.isFinite && floorSize.width > 0 ? floorSize.width : 1
        let safeH = floorSize.height.isFinite && floorSize.height > 0 ? floorSize.height : 1
        let hInset = min(horizontalEdgeInset, safeW * 0.5)
        let vInset = min(verticalEdgeInset, safeH * 0.5)

        let rawX = (pressLocation?.x.isFinite == true) ? pressLocation!.x : safeW * 0.5
        let clampedX = min(max(rawX, hInset), max(hInset, safeW - hInset))

        let defaultY = min(CommentFloorMetrics.mainAvatarSize, safeH * 0.5)
        let rawY = (pressLocation?.y.isFinite == true) ? pressLocation!.y : defaultY
        var clampedY = min(max(rawY, vInset), max(vInset, safeH - vInset))

        let safeViewportH = viewportHeight.isFinite && viewportHeight > 0 ? viewportHeight : 800
        let safePopoverH = estimatedPopoverHeight.isFinite && estimatedPopoverHeight > 0
            ? estimatedPopoverHeight
            : defaultEstimatedHeight

        let resolvedViewportY: CGFloat = if let pressYInViewport, pressYInViewport.isFinite {
            min(max(pressYInViewport, 0), safeViewportH)
        } else {
            safeViewportH * 0.25
        }

        let spaceBelow = safeViewportH - resolvedViewportY
        let spaceAbove = resolvedViewportY

        let openBelow = spaceBelow >= spaceAbove
        let arrowEdge: Edge = openBelow ? .top : .bottom

        if openBelow, spaceBelow < safePopoverH {
            let deficit = safePopoverH - spaceBelow
            clampedY = max(vInset, clampedY - deficit)
        } else if !openBelow, spaceAbove < safePopoverH {
            let deficit = safePopoverH - spaceAbove
            clampedY = min(max(vInset, safeH - vInset), clampedY + deficit)
        }

        let sideW = min(anchorSide, safeW)
        let sideH = min(anchorSide, safeH)
        let rect = CGRect(
            x: max(0, min(clampedX, max(0, safeW - sideW))),
            y: max(0, min(clampedY, max(0, safeH - sideH))),
            width: sideW,
            height: sideH
        )
        return CommentFloorPopoverAnchor(rect: rect, arrowEdge: arrowEdge)
    }
}

// MARK: - 滚动安全长按策略（避让右侧系统滚动条抓手 + 严禁与滚动/快拖共存）

public enum ChogumiScrollSafeLongPressPolicy {
    public nonisolated static let minimumPressDuration: TimeInterval = 0.45
    public nonisolated static let allowableMovement: CGFloat = 10
    public nonisolated static let trailingScrollbarGrabWidth: CGFloat = ChogumiControlMetrics.screenEdgeSwipeWidth
    public nonisolated static let scrollIndicatorHitHaloX: CGFloat = 20
    public nonisolated static let scrollIndicatorHitHaloY: CGFloat = 12
    public nonisolated static let maxAllowedScrollOffsetDrift: CGFloat = 2.0
    public nonisolated static let postLongPressTapCooldownNanos: UInt64 = 500_000_000
    public nonisolated static let postChildTapCooldownNanos: UInt64 = 300_000_000

    public struct ScrollContainerSnapshot: Sendable, Equatable, Hashable {
        public let bounds: CGRect
        public let contentSize: CGSize
        public let safeAreaLeft: CGFloat
        public let safeAreaRight: CGFloat
        public let isRightToLeft: Bool
        public let isScrollEnabled: Bool
        public let alwaysBounceVertical: Bool
        public let showsVerticalScrollIndicator: Bool
        public let isDragging: Bool
        public let isDecelerating: Bool
        public let hasActiveScrollGesture: Bool
        public let visibleVerticalIndicatorFrames: [CGRect]
        public let touchLocationInScrollView: CGPoint?
        public let initialContentOffset: CGPoint?
        public let currentContentOffset: CGPoint

        public nonisolated init(
            bounds: CGRect,
            contentSize: CGSize,
            safeAreaLeft: CGFloat = 0,
            safeAreaRight: CGFloat = 0,
            isRightToLeft: Bool = false,
            isScrollEnabled: Bool = true,
            alwaysBounceVertical: Bool = false,
            showsVerticalScrollIndicator: Bool = true,
            isDragging: Bool = false,
            isDecelerating: Bool = false,
            hasActiveScrollGesture: Bool = false,
            visibleVerticalIndicatorFrames: [CGRect] = [],
            touchLocationInScrollView: CGPoint? = nil,
            initialContentOffset: CGPoint? = nil,
            currentContentOffset: CGPoint = .zero
        ) {
            self.bounds = bounds
            self.contentSize = contentSize
            self.safeAreaLeft = safeAreaLeft
            self.safeAreaRight = safeAreaRight
            self.isRightToLeft = isRightToLeft
            self.isScrollEnabled = isScrollEnabled
            self.alwaysBounceVertical = alwaysBounceVertical
            self.showsVerticalScrollIndicator = showsVerticalScrollIndicator
            self.isDragging = isDragging
            self.isDecelerating = isDecelerating
            self.hasActiveScrollGesture = hasActiveScrollGesture
            self.visibleVerticalIndicatorFrames = visibleVerticalIndicatorFrames
            self.touchLocationInScrollView = touchLocationInScrollView
            self.initialContentOffset = initialContentOffset
            self.currentContentOffset = currentContentOffset
        }
    }

    public nonisolated static func isScrollIndicatorClassName(_ className: String) -> Bool {
        className.contains("ScrollIndicator")
    }

    public nonisolated static func isScrollDrivingGestureClassName(_ className: String) -> Bool {
        className.contains("Knob")
            || className.contains("ScrollIndicator")
            || className.contains("AutoScroll")
    }

    public nonisolated static func isDelayedTouchesBeganGestureClassName(_ className: String) -> Bool {
        className.contains("DelayedTouchesBegan")
    }

    public nonisolated static func shouldRecognizeSimultaneously(
        otherIsPanOrPinch: Bool,
        otherGestureClassName: String,
        otherViewClassName: String? = nil
    ) -> Bool {
        if otherIsPanOrPinch {
            return false
        }
        if isScrollDrivingGestureClassName(otherGestureClassName) {
            return false
        }
        if let otherViewClassName, isScrollIndicatorClassName(otherViewClassName) {
            return false
        }
        return true
    }

    /// 贴贴芯片 / 贴贴投票选项覆盖层的手势共存策略：
    /// - 贴贴短按（`isLongPress == false`）严禁与任何外层手势（含父楼层 `.onTapGesture` / SwiftUI 宿主识别器）同时识别；
    /// - 贴贴长按（`isLongPress == true`）仅允许与 `UIScrollViewDelayedTouchesBeganGestureRecognizer` 共存，
    ///   对滚动手势与外层点击/长按一律互斥，杜绝点贴贴穿透触发楼层回复框。
    public nonisolated static func shouldReactionOverlayRecognizeSimultaneously(
        isLongPress: Bool,
        otherIsPanOrPinch: Bool,
        otherGestureClassName: String,
        otherViewClassName: String? = nil
    ) -> Bool {
        guard shouldRecognizeSimultaneously(
            otherIsPanOrPinch: otherIsPanOrPinch,
            otherGestureClassName: otherGestureClassName,
            otherViewClassName: otherViewClassName
        ) else {
            return false
        }
        return isLongPress && isDelayedTouchesBeganGestureClassName(otherGestureClassName)
    }

    /// 贴贴覆盖层的失败依赖策略：外层非滚动/非指示条手势（如父楼层点击与 SwiftUI 宿主识别器）必须等待贴贴手势失败后才可识别，
    /// 同时绝不阻塞 `UIScrollView` 拖拽、缩放、滚条快拖与延迟触摸识别器。
    public nonisolated static func shouldReactionOverlayRequireFailure(
        otherIsPanOrPinch: Bool,
        otherGestureClassName: String,
        otherViewClassName: String? = nil
    ) -> Bool {
        guard shouldRecognizeSimultaneously(
            otherIsPanOrPinch: otherIsPanOrPinch,
            otherGestureClassName: otherGestureClassName,
            otherViewClassName: otherViewClassName
        ) else {
            return false
        }
        return !isDelayedTouchesBeganGestureClassName(otherGestureClassName)
    }

    public nonisolated static func isVerticallyScrollable(_ container: ScrollContainerSnapshot) -> Bool {
        guard container.isScrollEnabled else { return false }
        if container.alwaysBounceVertical || container.contentSize.height > container.bounds.height + 1 {
            return true
        }
        return container.contentSize.width <= container.bounds.width + 1
    }

    public nonisolated static func isPointInScrollbarGrabZone(
        _ point: CGPoint,
        container: ScrollContainerSnapshot,
        grabWidth: CGFloat = trailingScrollbarGrabWidth
    ) -> Bool {
        guard point.x.isFinite, point.y.isFinite else { return false }

        for indicatorFrame in container.visibleVerticalIndicatorFrames
        where indicatorFrame.width > 0 && indicatorFrame.height > 0 {
            let expanded = indicatorFrame.insetBy(
                dx: -scrollIndicatorHitHaloX,
                dy: -scrollIndicatorHitHaloY
            )
            if expanded.contains(point) {
                return true
            }
        }

        guard isVerticallyScrollable(container),
              container.showsVerticalScrollIndicator,
              container.bounds.width.isFinite else {
            return false
        }

        let safeGrab = max(0, grabWidth)
        guard container.bounds.width > safeGrab * 2 else {
            return false
        }

        if container.isRightToLeft {
            let safeLeftEdge = container.bounds.minX + max(0, container.safeAreaLeft)
            return point.x >= container.bounds.minX - 1 && point.x <= safeLeftEdge + safeGrab
        } else {
            let safeRightEdge = container.bounds.maxX - max(0, container.safeAreaRight)
            return point.x >= safeRightEdge - safeGrab && point.x <= container.bounds.maxX + 1
        }
    }

    public nonisolated static func isContainerActivelyScrolling(
        _ container: ScrollContainerSnapshot,
        maxOffsetDrift: CGFloat = maxAllowedScrollOffsetDrift
    ) -> Bool {
        if container.isDragging || container.isDecelerating || container.hasActiveScrollGesture {
            return true
        }
        if let initial = container.initialContentOffset,
           initial.x.isFinite,
           initial.y.isFinite,
           container.currentContentOffset.x.isFinite,
           container.currentContentOffset.y.isFinite {
            let drift = hypot(
                container.currentContentOffset.x - initial.x,
                container.currentContentOffset.y - initial.y
            )
            if drift > max(0, maxOffsetDrift) {
                return true
            }
        }
        return false
    }

    public nonisolated static func shouldAllowLongPress(
        touchHitScrollIndicator: Bool,
        touchInterceptedByChild: Bool = false,
        containers: [ScrollContainerSnapshot]
    ) -> Bool {
        if touchHitScrollIndicator || touchInterceptedByChild {
            return false
        }
        for container in containers {
            if isContainerActivelyScrolling(container) {
                return false
            }
            if let point = container.touchLocationInScrollView,
               isPointInScrollbarGrabZone(point, container: container) {
                return false
            }
        }
        return true
    }

    public nonisolated static func shouldSuppressTapAfterLongPress(
        lastLongPressNanos: UInt64,
        nowNanos: UInt64,
        cooldownNanos: UInt64 = postLongPressTapCooldownNanos
    ) -> Bool {
        lastLongPressNanos > 0 && nowNanos >= lastLongPressNanos && (nowNanos - lastLongPressNanos) < cooldownNanos
    }

    public nonisolated static func shouldSuppressTapAfterChildInteraction(
        lastChildInteractionNanos: UInt64,
        nowNanos: UInt64,
        cooldownNanos: UInt64 = postChildTapCooldownNanos
    ) -> Bool {
        lastChildInteractionNanos > 0
            && nowNanos >= lastChildInteractionNanos
            && (nowNanos - lastChildInteractionNanos) < cooldownNanos
    }
}

/// 单个评论楼层的子交互触控门控：
/// 挂载于每层 `CommentFloorItemView` 并经环境注入该楼层内的 `ChogumiReactionTouchOverlay`（贴贴芯片与贴贴投票项），
/// 确保触点落入贴贴子视图期间及抬手冷却窗口内，外层楼层 SwiftUI `.onTapGesture` 绝不会穿透弹出回复框，
/// 同时彼此楼层完全隔离，不影响点贴贴后立刻点击其他楼层回复。
@MainActor
public final class ChogumiFloorTouchGate {
    private var activeTouchIDs: Set<ObjectIdentifier> = []
    public private(set) var lastChildTapNanos: UInt64 = 0
    public private(set) var lastChildLongPressNanos: UInt64 = 0

    public init() {}

    public var hasActiveChildTouch: Bool {
        !activeTouchIDs.isEmpty
    }

    public func recordChildTouchReceived(nowNanos: UInt64) {
        lastChildTapNanos = max(lastChildTapNanos, nowNanos)
    }

    public func beginChildTouch(id: ObjectIdentifier, nowNanos: UInt64) {
        activeTouchIDs.insert(id)
        lastChildTapNanos = max(lastChildTapNanos, nowNanos)
    }

    public func endChildTouch(id: ObjectIdentifier, nowNanos: UInt64) {
        activeTouchIDs.remove(id)
        lastChildTapNanos = max(lastChildTapNanos, nowNanos)
    }

    public func cancelChildTouches(ids: Set<ObjectIdentifier>) {
        activeTouchIDs.subtract(ids)
    }

    public func recordChildTapFired(nowNanos: UInt64) {
        lastChildTapNanos = max(lastChildTapNanos, nowNanos)
    }

    public func recordChildLongPress(nowNanos: UInt64) {
        lastChildLongPressNanos = max(lastChildLongPressNanos, nowNanos)
    }

    public func shouldSuppressFloorTap(nowNanos: UInt64) -> Bool {
        if !activeTouchIDs.isEmpty {
            return true
        }
        if ChogumiScrollSafeLongPressPolicy.shouldSuppressTapAfterChildInteraction(
            lastChildInteractionNanos: lastChildTapNanos,
            nowNanos: nowNanos
        ) {
            return true
        }
        return ChogumiScrollSafeLongPressPolicy.shouldSuppressTapAfterLongPress(
            lastLongPressNanos: lastChildLongPressNanos,
            nowNanos: nowNanos
        )
    }
}

public extension EnvironmentValues {
    /// 当前评论楼层的子交互触控门控（用于隔离贴贴芯片 / 贴贴投票点击与父楼层回复点击）。
    @Entry var chogumiFloorTouchGate: ChogumiFloorTouchGate? = nil
}

/// 滚动安全长按触发时的视口与局部坐标载荷（供评论楼层 `.popover` 紧凑锚点与通用长按共用）。
public struct ChogumiScrollSafeLongPressContext: Sendable, Equatable {
    public let localLocation: CGPoint?
    public let pressYInViewport: CGFloat?
    public let viewportHeight: CGFloat

    public nonisolated init(
        localLocation: CGPoint?,
        pressYInViewport: CGFloat?,
        viewportHeight: CGFloat
    ) {
        self.localLocation = localLocation
        self.pressYInViewport = pressYInViewport
        self.viewportHeight = viewportHeight
    }
}

#if canImport(UIKit)
/// UIKit 运行时滚动容器与系统滚动指示条检测器（统一服务评论楼层、贴贴芯片/投票与章节/统计/探索长按）。
@MainActor
public enum ChogumiScrollSafeLongPressInspector {
    public static func isTouchOnScrollIndicator(_ touch: UITouch) -> Bool {
        var cursor = touch.view
        while let view = cursor {
            if ChogumiScrollSafeLongPressPolicy.isScrollIndicatorClassName(NSStringFromClass(type(of: view))) {
                return true
            }
            cursor = view.superview
        }
        return false
    }

    public static func isTouchInsideIgnoredView(
        _ touch: UITouch,
        stoppingAt boundary: UIView?,
        predicate: (@MainActor (UIView) -> Bool)?
    ) -> Bool {
        guard let predicate else { return false }
        var cursor = touch.view
        while let view = cursor, view !== boundary {
            if predicate(view) {
                return true
            }
            cursor = view.superview
        }
        return false
    }

    public static func hasActiveScrollDrivingGesture(on scrollView: UIScrollView) -> Bool {
        let panState = scrollView.panGestureRecognizer.state
        if panState == .began || panState == .changed {
            return true
        }
        for gr in scrollView.gestureRecognizers ?? [] {
            guard gr.state == .began || gr.state == .changed else { continue }
            if gr is UIPanGestureRecognizer || gr is UIPinchGestureRecognizer {
                return true
            }
            let className = NSStringFromClass(type(of: gr))
            if ChogumiScrollSafeLongPressPolicy.isScrollDrivingGestureClassName(className) {
                return true
            }
        }
        for subview in scrollView.subviews
        where !subview.isHidden && subview.alpha > 0.01 {
            let subviewClass = NSStringFromClass(type(of: subview))
            guard ChogumiScrollSafeLongPressPolicy.isScrollIndicatorClassName(subviewClass) else {
                continue
            }
            for gr in subview.gestureRecognizers ?? [] where gr.state == .began || gr.state == .changed {
                return true
            }
        }
        return false
    }

    public static func visibleVerticalIndicatorFrames(in scrollView: UIScrollView) -> [CGRect] {
        var frames: [CGRect] = []
        for subview in scrollView.subviews {
            guard !subview.isHidden,
                  subview.alpha > 0.01,
                  subview.frame.width > 0,
                  subview.frame.height >= subview.frame.width else {
                continue
            }
            let subviewClass = NSStringFromClass(type(of: subview))
            if ChogumiScrollSafeLongPressPolicy.isScrollIndicatorClassName(subviewClass) {
                frames.append(subview.frame)
            }
        }
        return frames
    }

    public static func ancestorScrollSnapshots(
        from anchorView: UIView?,
        locationProvider: (UIScrollView) -> CGPoint?,
        initialOffsetProvider: ((UIScrollView) -> CGPoint?)? = nil
    ) -> [ChogumiScrollSafeLongPressPolicy.ScrollContainerSnapshot] {
        var snapshots: [ChogumiScrollSafeLongPressPolicy.ScrollContainerSnapshot] = []
        var cursor = anchorView
        while let current = cursor {
            if let scrollView = current as? UIScrollView, scrollView.isScrollEnabled {
                let insets = scrollView.safeAreaInsets
                snapshots.append(
                    ChogumiScrollSafeLongPressPolicy.ScrollContainerSnapshot(
                        bounds: scrollView.bounds,
                        contentSize: scrollView.contentSize,
                        safeAreaLeft: insets.left,
                        safeAreaRight: insets.right,
                        isRightToLeft: scrollView.effectiveUserInterfaceLayoutDirection == .rightToLeft,
                        isScrollEnabled: scrollView.isScrollEnabled,
                        alwaysBounceVertical: scrollView.alwaysBounceVertical,
                        showsVerticalScrollIndicator: scrollView.showsVerticalScrollIndicator,
                        isDragging: scrollView.isDragging,
                        isDecelerating: scrollView.isDecelerating,
                        hasActiveScrollGesture: hasActiveScrollDrivingGesture(on: scrollView),
                        visibleVerticalIndicatorFrames: visibleVerticalIndicatorFrames(in: scrollView),
                        touchLocationInScrollView: locationProvider(scrollView),
                        initialContentOffset: initialOffsetProvider?(scrollView),
                        currentContentOffset: scrollView.contentOffset
                    )
                )
            }
            cursor = current.superview
        }
        return snapshots
    }

    public static func shouldReceiveTouch(
        _ touch: UITouch,
        for recognizer: UIGestureRecognizer,
        shouldIgnoreTouchView: (@MainActor (UIView) -> Bool)? = nil
    ) -> Bool {
        let hitIndicator = isTouchOnScrollIndicator(touch)
        let intercepted = isTouchInsideIgnoredView(
            touch,
            stoppingAt: recognizer.view,
            predicate: shouldIgnoreTouchView
        )
        let snapshots = ancestorScrollSnapshots(
            from: recognizer.view,
            locationProvider: { touch.location(in: $0) }
        )
        return ChogumiScrollSafeLongPressPolicy.shouldAllowLongPress(
            touchHitScrollIndicator: hitIndicator,
            touchInterceptedByChild: intercepted,
            containers: snapshots
        )
    }

    public static func shouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        let guarded = recognizer as? ChogumiScrollGuardedLongPressRecognizer
        let snapshots = ancestorScrollSnapshots(
            from: recognizer.view,
            locationProvider: { recognizer.location(in: $0) },
            initialOffsetProvider: { scrollView in guarded?.initialOffset(for: scrollView) }
        )
        return ChogumiScrollSafeLongPressPolicy.shouldAllowLongPress(
            touchHitScrollIndicator: false,
            containers: snapshots
        )
    }

    public static func hasActivelyScrollingAncestor(for recognizer: UIGestureRecognizer) -> Bool {
        let guarded = recognizer as? ChogumiScrollGuardedLongPressRecognizer
        let snapshots = ancestorScrollSnapshots(
            from: recognizer.view,
            locationProvider: { _ in nil },
            initialOffsetProvider: { scrollView in guarded?.initialOffset(for: scrollView) }
        )
        return snapshots.contains { ChogumiScrollSafeLongPressPolicy.isContainerActivelyScrolling($0) }
    }

    public static func hasActivelyScrollingAncestor(from view: UIView?) -> Bool {
        let snapshots = ancestorScrollSnapshots(
            from: view,
            locationProvider: { _ in nil }
        )
        return snapshots.contains { ChogumiScrollSafeLongPressPolicy.isContainerActivelyScrolling($0) }
    }

    public static func shouldRecognizeSimultaneously(
        _ recognizer: UIGestureRecognizer,
        with otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        let otherIsPanOrPinch = otherGestureRecognizer is UIPanGestureRecognizer
            || otherGestureRecognizer is UIPinchGestureRecognizer
        let otherClassName = NSStringFromClass(type(of: otherGestureRecognizer))
        let otherViewClassName = otherGestureRecognizer.view.map { NSStringFromClass(type(of: $0)) }
        let allowed = ChogumiScrollSafeLongPressPolicy.shouldRecognizeSimultaneously(
            otherIsPanOrPinch: otherIsPanOrPinch,
            otherGestureClassName: otherClassName,
            otherViewClassName: otherViewClassName
        )
        if !allowed,
           otherGestureRecognizer.state == .began || otherGestureRecognizer.state == .changed {
            (recognizer as? ChogumiScrollGuardedLongPressRecognizer)?.cancelOrFailForActiveScroll()
        }
        return allowed
    }

    public static func shouldReactionTouchRecognizeSimultaneously(
        _ recognizer: UIGestureRecognizer,
        isLongPress: Bool,
        with otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        let otherIsPanOrPinch = otherGestureRecognizer is UIPanGestureRecognizer
            || otherGestureRecognizer is UIPinchGestureRecognizer
        let otherClassName = NSStringFromClass(type(of: otherGestureRecognizer))
        let otherViewClassName = otherGestureRecognizer.view.map { NSStringFromClass(type(of: $0)) }
        let scrollAllowed = ChogumiScrollSafeLongPressPolicy.shouldRecognizeSimultaneously(
            otherIsPanOrPinch: otherIsPanOrPinch,
            otherGestureClassName: otherClassName,
            otherViewClassName: otherViewClassName
        )
        if !scrollAllowed,
           otherGestureRecognizer.state == .began || otherGestureRecognizer.state == .changed {
            (recognizer as? ChogumiScrollGuardedLongPressRecognizer)?.cancelOrFailForActiveScroll()
        }
        return ChogumiScrollSafeLongPressPolicy.shouldReactionOverlayRecognizeSimultaneously(
            isLongPress: isLongPress,
            otherIsPanOrPinch: otherIsPanOrPinch,
            otherGestureClassName: otherClassName,
            otherViewClassName: otherViewClassName
        )
    }

    public static func shouldReactionTouchBeRequiredToFail(
        by otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        let otherIsPanOrPinch = otherGestureRecognizer is UIPanGestureRecognizer
            || otherGestureRecognizer is UIPinchGestureRecognizer
        let otherClassName = NSStringFromClass(type(of: otherGestureRecognizer))
        let otherViewClassName = otherGestureRecognizer.view.map { NSStringFromClass(type(of: $0)) }
        return ChogumiScrollSafeLongPressPolicy.shouldReactionOverlayRequireFailure(
            otherIsPanOrPinch: otherIsPanOrPinch,
            otherGestureClassName: otherClassName,
            otherViewClassName: otherViewClassName
        )
    }
}

/// 具备在途滚动偏移漂移检测与即时取消能力的共享 `UILongPressGestureRecognizer` 子类：
/// 一旦任意外层 `UIScrollView` 进入拖拽、减速、指示条快拖或 `contentOffset` 发生有效位移，当帧立即失败/取消长按。
@MainActor
public final class ChogumiScrollGuardedLongPressRecognizer: UILongPressGestureRecognizer {
    private struct TrackedScrollOffset {
        weak var scrollView: UIScrollView?
        let initialOffset: CGPoint
    }

    private var trackedScrollOffsets: [TrackedScrollOffset] = []
    public var onScrollCancelled: (@MainActor () -> Void)?

    override public init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        minimumPressDuration = ChogumiScrollSafeLongPressPolicy.minimumPressDuration
        allowableMovement = ChogumiScrollSafeLongPressPolicy.allowableMovement
    }

    public func captureInitialScrollOffsets(from anchorView: UIView?) {
        trackedScrollOffsets.removeAll(keepingCapacity: true)
        var cursor = anchorView
        while let current = cursor {
            if let scrollView = current as? UIScrollView, scrollView.isScrollEnabled {
                trackedScrollOffsets.append(
                    TrackedScrollOffset(scrollView: scrollView, initialOffset: scrollView.contentOffset)
                )
            }
            cursor = current.superview
        }
    }

    public func initialOffset(for scrollView: UIScrollView) -> CGPoint? {
        trackedScrollOffsets.first { $0.scrollView === scrollView }?.initialOffset
    }

    override public func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        captureInitialScrollOffsets(from: view)
        super.touchesBegan(touches, with: event)
    }

    override public func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        if ChogumiScrollSafeLongPressInspector.hasActivelyScrollingAncestor(for: self) {
            cancelOrFailForActiveScroll()
            return
        }
        super.touchesMoved(touches, with: event)
    }

    override public func reset() {
        super.reset()
        trackedScrollOffsets.removeAll(keepingCapacity: true)
    }

    public func cancelOrFailForActiveScroll() {
        onScrollCancelled?()
        switch state {
        case .possible:
            state = .failed
        case .began, .changed:
            state = .cancelled
        default:
            break
        }
    }
}

private struct ChogumiScrollSafeLongPressRepresentable: UIGestureRecognizerRepresentable {
    let isEnabled: Bool
    let cancelsTouchesInView: Bool
    let shouldIgnoreTouchView: (@MainActor (UIView) -> Bool)?
    let onBegan: @MainActor (ChogumiScrollSafeLongPressContext) -> Void
    let onEnded: (@MainActor () -> Void)?

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var isEnabled: Bool
        var shouldIgnoreTouchView: (@MainActor (UIView) -> Bool)?

        init(isEnabled: Bool, shouldIgnoreTouchView: (@MainActor (UIView) -> Bool)?) {
            self.isEnabled = isEnabled
            self.shouldIgnoreTouchView = shouldIgnoreTouchView
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldReceive touch: UITouch
        ) -> Bool {
            guard isEnabled else { return false }
            return ChogumiScrollSafeLongPressInspector.shouldReceiveTouch(
                touch,
                for: gestureRecognizer,
                shouldIgnoreTouchView: shouldIgnoreTouchView
            )
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard isEnabled else { return false }
            return ChogumiScrollSafeLongPressInspector.shouldBegin(gestureRecognizer)
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            ChogumiScrollSafeLongPressInspector.shouldRecognizeSimultaneously(
                gestureRecognizer,
                with: otherGestureRecognizer
            )
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator(isEnabled: isEnabled, shouldIgnoreTouchView: shouldIgnoreTouchView)
    }

    func makeUIGestureRecognizer(context: Context) -> ChogumiScrollGuardedLongPressRecognizer {
        let recognizer = ChogumiScrollGuardedLongPressRecognizer(target: nil, action: nil)
        recognizer.isEnabled = isEnabled
        recognizer.cancelsTouchesInView = cancelsTouchesInView
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func updateUIGestureRecognizer(
        _ recognizer: ChogumiScrollGuardedLongPressRecognizer,
        context: Context
    ) {
        context.coordinator.isEnabled = isEnabled
        context.coordinator.shouldIgnoreTouchView = shouldIgnoreTouchView
        recognizer.isEnabled = isEnabled
        recognizer.cancelsTouchesInView = cancelsTouchesInView
    }

    func handleUIGestureRecognizerAction(
        _ recognizer: ChogumiScrollGuardedLongPressRecognizer,
        context: Context
    ) {
        switch recognizer.state {
        case .began:
            let localPoint = context.converter.localLocation
            let window = recognizer.view?.window
            let safeTop = window?.safeAreaInsets.top ?? 0
            let safeBottom = window?.safeAreaInsets.bottom ?? 0
            let windowHeight = window?.bounds.height ?? 0
            let viewportHeight = windowHeight > 0 ? max(1, windowHeight - safeTop - safeBottom) : 800
            let windowY = window.map { recognizer.location(in: $0).y } ?? context.converter.location(in: .global).y
            let pressYInViewport = windowY - safeTop
            onBegan(
                ChogumiScrollSafeLongPressContext(
                    localLocation: localPoint,
                    pressYInViewport: pressYInViewport,
                    viewportHeight: viewportHeight
                )
            )
        case .ended, .cancelled:
            onEnded?()
        default:
            break
        }
    }
}
#endif

public extension View {
    /// 挂载避让右侧系统滚动条抓手且与外层 `UIScrollView` 滚动/快拖严格互斥的长按手势（带视口与局部按压点上下文）。
    func chogumiScrollSafeLongPress(
        isEnabled: Bool = true,
        cancelsTouchesInView: Bool = true,
        onBegan: @escaping @MainActor (ChogumiScrollSafeLongPressContext) -> Void,
        onEnded: (@MainActor () -> Void)? = nil
    ) -> some View {
        #if canImport(UIKit)
        gesture(
            ChogumiScrollSafeLongPressRepresentable(
                isEnabled: isEnabled,
                cancelsTouchesInView: cancelsTouchesInView,
                shouldIgnoreTouchView: nil,
                onBegan: onBegan,
                onEnded: onEnded
            )
        )
        #else
        simultaneousGesture(
            LongPressGesture(
                minimumDuration: ChogumiScrollSafeLongPressPolicy.minimumPressDuration,
                maximumDistance: ChogumiScrollSafeLongPressPolicy.allowableMovement
            )
            .onEnded { _ in
                guard isEnabled else { return }
                onBegan(
                    ChogumiScrollSafeLongPressContext(
                        localLocation: nil,
                        pressYInViewport: nil,
                        viewportHeight: 800
                    )
                )
                onEnded?()
            }
        )
        #endif
    }

    /// 挂载避让右侧系统滚动条抓手且与外层 `UIScrollView` 滚动/快拖严格互斥的简洁长按手势。
    func chogumiScrollSafeLongPress(
        isEnabled: Bool = true,
        cancelsTouchesInView: Bool = true,
        action: @escaping @MainActor () -> Void
    ) -> some View {
        chogumiScrollSafeLongPress(
            isEnabled: isEnabled,
            cancelsTouchesInView: cancelsTouchesInView,
            onBegan: { _ in action() },
            onEnded: nil
        )
    }

    #if canImport(UIKit)
    /// 挂载支持跳过指定子视图（如 `ChogumiLongPressInterceptingTouchView`）的滚动安全长按手势。
    func chogumiScrollSafeLongPress(
        isEnabled: Bool = true,
        cancelsTouchesInView: Bool = true,
        shouldIgnoreTouchView: @escaping @MainActor (UIView) -> Bool,
        onBegan: @escaping @MainActor (ChogumiScrollSafeLongPressContext) -> Void,
        onEnded: (@MainActor () -> Void)? = nil
    ) -> some View {
        gesture(
            ChogumiScrollSafeLongPressRepresentable(
                isEnabled: isEnabled,
                cancelsTouchesInView: cancelsTouchesInView,
                shouldIgnoreTouchView: shouldIgnoreTouchView,
                onBegan: onBegan,
                onEnded: onEnded
            )
        )
    }
    #endif
}
