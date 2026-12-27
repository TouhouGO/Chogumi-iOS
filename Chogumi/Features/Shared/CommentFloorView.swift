import ChogumiData
import ChogumiModel
import ChogumiNetwork
import ChogumiUI
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

// MARK: - 楼层间细分割线（1px 水平缩进，无嵌套卡片框）

/// 全应用评论楼层统一分割线：1 物理像素 `strokeSubtle`，左右与楼层内容齐平缩进。
struct ChogumiCommentFloorDivider: View {
    var horizontalInset: CGFloat = CommentFloorMetrics.horizontalPadding

    @Environment(\.displayScale) private var displayScale

    var body: some View {
        Rectangle()
            .fill(ChogumiColors.strokeSubtle)
            .frame(height: 1.0 / max(1.0, displayScale))
            .padding(.horizontal, horizontalInset)
            .accessibilityHidden(true)
    }
}

// MARK: - 同构平铺楼层骨架占位

/// 与真实平铺楼层同构的骨架占位列表，滚回或首载期维持一致视觉框架。
struct ChogumiCommentFloorSkeletonListView: View {
    var count: Int = 3

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(0..<max(1, count), id: \.self) { index in
                if index > 0 {
                    ChogumiCommentFloorDivider()
                }
                CommentFloorSkeletonRowView()
            }
        }
        .accessibilityHidden(true)
    }
}

private struct CommentFloorSkeletonRowView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: CommentFloorMetrics.bodyTopGap) {
            HStack(spacing: CommentFloorMetrics.avatarGap) {
                Circle()
                    .fill(ChogumiColors.skeletonFill)
                    .frame(
                        width: CommentFloorMetrics.mainAvatarSize,
                        height: CommentFloorMetrics.mainAvatarSize
                    )

                VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                    Capsule()
                        .fill(ChogumiColors.skeletonFill)
                        .frame(width: 92, height: 12)
                    Capsule()
                        .fill(ChogumiColors.skeletonFill.opacity(0.75))
                        .frame(width: 56, height: 10)
                }

                Spacer(minLength: 0)
            }

            VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                Capsule()
                    .fill(ChogumiColors.skeletonFill)
                    .frame(maxWidth: .infinity)
                    .frame(height: 13)
                Capsule()
                    .fill(ChogumiColors.skeletonFill.opacity(0.8))
                    .frame(width: 210, height: 13)
            }
        }
        .padding(.horizontal, CommentFloorMetrics.horizontalPadding)
        .padding(.vertical, CommentFloorMetrics.verticalPadding)
    }
}

// MARK: - 全应用唯一评论楼层与贴贴组件

/// 全应用唯一的评论楼层组件：覆盖作品吐槽、单集讨论、角色/人物吐槽与话题/日志/目录楼层。
/// - 扁平分割线版式，无嵌套卡片框；
/// - 头部结构：左正圆头像 + 昵称/楼主/收藏状态胶囊（紧跟昵称右侧）+ 昵称正下方日期（楼中楼时间并入首行）+ 右上角评分胶囊/楼层号；
/// - 正文通栏与头像左缘对齐，支持 BBCode `[mask]` 剧透与超出 6 行折叠；
/// - 底部贴贴栏仅在存在计数 > 0 的贴贴时出现，绝不默认渲染笑脸按钮；
/// - 长按楼层弹出原生 iOS 26 浮层（顶部 4×2 / 6×2 纯图形 Bangumi 表情网格 + 清晰操作列表）。
struct ChogumiCommentFloorView: View {
    let thread: CommentThreadBo
    let contentKeyPrefix: String
    var subjectType: SubjectType = .unknown
    var opCreatorId: Int? = nil
    var opBadgeTitle: String = "楼主"
    var isOpeningPost: Bool = false
    var neverCollapseBody: Bool = false
    var floorNumber: Int? = nil
    var highlightedPostId: Int? = nil
    var publicRatingsEnabled: Bool = false
    var allowedReactions: [Int] = []
    var mutatingReactionIds: Set<Int> = []
    var isReplyDisabled: Bool = false
    var quoteTargets: [Int: Int] = [:]
    var onQuoteTap: (@MainActor (Int) -> Void)? = nil
    var onQuoteTapWithOrigin: (@MainActor (Int, Int, String) -> Void)? = nil
    var ownFloorActions: ((CommentItemBo, Int, Bool) -> OwnFloorActions)? = nil
    var onEditOwnPost: (@MainActor (CommentItemBo) -> Void)? = nil
    var onDeleteOwnPost: (@MainActor (CommentItemBo) -> Void)? = nil
    var pendingDeletePostId: Int? = nil
    var onConfirmDeleteOwnPost: (@MainActor () -> Void)? = nil
    var onCancelDeleteOwnPost: (@MainActor () -> Void)? = nil
    var expansionStore: CommentFloorExpansionStore? = nil
    let container: AppContainer
    let onOpenUser: @MainActor (String) -> Void
    let onRoute: @MainActor @Sendable (InAppRoute) -> Void
    var onOpenExternalURL: (@MainActor @Sendable (URL) -> Void)? = nil
    var onReply: (@MainActor (CommentItemBo) -> Void)? = nil
    var onToggleReaction: (@MainActor (Int, Int?) -> Void)? = nil
    var onShowReactionUsers: (@MainActor (Int, Int) -> Void)? = nil
    var webURL: ((CommentItemBo) -> URL?)? = nil
    var surface: CommentSurface? = nil
    var onModerate: (@MainActor (CommentFloorModerationAction) -> Void)? = nil

    @State private var fallbackExpansionStore = CommentFloorExpansionStore()

    init(
        thread: CommentThreadBo,
        contentKeyPrefix: String,
        subjectType: SubjectType = .unknown,
        opCreatorId: Int? = nil,
        opBadgeTitle: String = "楼主",
        isOpeningPost: Bool = false,
        neverCollapseBody: Bool = false,
        floorNumber: Int? = nil,
        highlightedPostId: Int? = nil,
        publicRatingsEnabled: Bool = false,
        allowedReactions: [Int] = [],
        mutatingReactionIds: Set<Int> = [],
        isReplyDisabled: Bool = false,
        quoteTargets: [Int: Int] = [:],
        onQuoteTap: (@MainActor (Int) -> Void)? = nil,
        onQuoteTapWithOrigin: (@MainActor (Int, Int, String) -> Void)? = nil,
        ownFloorActions: ((CommentItemBo, Int, Bool) -> OwnFloorActions)? = nil,
        onEditOwnPost: (@MainActor (CommentItemBo) -> Void)? = nil,
        onDeleteOwnPost: (@MainActor (CommentItemBo) -> Void)? = nil,
        pendingDeletePostId: Int? = nil,
        onConfirmDeleteOwnPost: (@MainActor () -> Void)? = nil,
        onCancelDeleteOwnPost: (@MainActor () -> Void)? = nil,
        expansionStore: CommentFloorExpansionStore? = nil,
        container: AppContainer,
        onOpenUser: @escaping @MainActor (String) -> Void,
        onRoute: @escaping @MainActor @Sendable (InAppRoute) -> Void,
        onOpenExternalURL: (@MainActor @Sendable (URL) -> Void)? = nil,
        onReply: (@MainActor (CommentItemBo) -> Void)? = nil,
        onToggleReaction: (@MainActor (Int, Int?) -> Void)? = nil,
        onShowReactionUsers: (@MainActor (Int, Int) -> Void)? = nil,
        webURL: ((CommentItemBo) -> URL?)? = nil,
        surface: CommentSurface? = nil,
        onModerate: (@MainActor (CommentFloorModerationAction) -> Void)? = nil
    ) {
        self.thread = thread
        self.contentKeyPrefix = contentKeyPrefix
        self.subjectType = subjectType
        self.opCreatorId = opCreatorId
        self.opBadgeTitle = opBadgeTitle
        self.isOpeningPost = isOpeningPost
        self.neverCollapseBody = neverCollapseBody
        self.floorNumber = floorNumber
        self.highlightedPostId = highlightedPostId
        self.publicRatingsEnabled = publicRatingsEnabled
        self.allowedReactions = allowedReactions
        self.mutatingReactionIds = mutatingReactionIds
        self.isReplyDisabled = isReplyDisabled
        self.quoteTargets = quoteTargets
        self.onQuoteTap = onQuoteTap
        self.onQuoteTapWithOrigin = onQuoteTapWithOrigin
        self.ownFloorActions = ownFloorActions
        self.onEditOwnPost = onEditOwnPost
        self.onDeleteOwnPost = onDeleteOwnPost
        self.pendingDeletePostId = pendingDeletePostId
        self.onConfirmDeleteOwnPost = onConfirmDeleteOwnPost
        self.onCancelDeleteOwnPost = onCancelDeleteOwnPost
        self.expansionStore = expansionStore
        self.container = container
        self.onOpenUser = onOpenUser
        self.onRoute = onRoute
        self.onOpenExternalURL = onOpenExternalURL
        self.onReply = onReply
        self.onToggleReaction = onToggleReaction
        self.onShowReactionUsers = onShowReactionUsers
        self.webURL = webURL
        self.surface = surface
        self.onModerate = onModerate
    }

    init(
        item: CommentItemBo,
        contentKeyPrefix: String,
        subjectType: SubjectType = .unknown,
        opCreatorId: Int? = nil,
        opBadgeTitle: String = "楼主",
        isOpeningPost: Bool = false,
        neverCollapseBody: Bool = false,
        floorNumber: Int? = nil,
        highlightedPostId: Int? = nil,
        publicRatingsEnabled: Bool = false,
        allowedReactions: [Int] = [],
        mutatingReactionIds: Set<Int> = [],
        isReplyDisabled: Bool = false,
        quoteTargets: [Int: Int] = [:],
        onQuoteTap: (@MainActor (Int) -> Void)? = nil,
        onQuoteTapWithOrigin: (@MainActor (Int, Int, String) -> Void)? = nil,
        ownFloorActions: ((CommentItemBo, Int, Bool) -> OwnFloorActions)? = nil,
        onEditOwnPost: (@MainActor (CommentItemBo) -> Void)? = nil,
        onDeleteOwnPost: (@MainActor (CommentItemBo) -> Void)? = nil,
        pendingDeletePostId: Int? = nil,
        onConfirmDeleteOwnPost: (@MainActor () -> Void)? = nil,
        onCancelDeleteOwnPost: (@MainActor () -> Void)? = nil,
        expansionStore: CommentFloorExpansionStore? = nil,
        container: AppContainer,
        onOpenUser: @escaping @MainActor (String) -> Void,
        onRoute: @escaping @MainActor @Sendable (InAppRoute) -> Void,
        onOpenExternalURL: (@MainActor @Sendable (URL) -> Void)? = nil,
        onReply: (@MainActor (CommentItemBo) -> Void)? = nil,
        onToggleReaction: (@MainActor (Int, Int?) -> Void)? = nil,
        onShowReactionUsers: (@MainActor (Int, Int) -> Void)? = nil,
        webURL: ((CommentItemBo) -> URL?)? = nil,
        surface: CommentSurface? = nil,
        onModerate: (@MainActor (CommentFloorModerationAction) -> Void)? = nil
    ) {
        self.init(
            thread: CommentThreadBo(anchor: item),
            contentKeyPrefix: contentKeyPrefix,
            subjectType: subjectType,
            opCreatorId: opCreatorId,
            opBadgeTitle: opBadgeTitle,
            isOpeningPost: isOpeningPost,
            neverCollapseBody: neverCollapseBody,
            floorNumber: floorNumber,
            highlightedPostId: highlightedPostId,
            publicRatingsEnabled: publicRatingsEnabled,
            allowedReactions: allowedReactions,
            mutatingReactionIds: mutatingReactionIds,
            isReplyDisabled: isReplyDisabled,
            quoteTargets: quoteTargets,
            onQuoteTap: onQuoteTap,
            onQuoteTapWithOrigin: onQuoteTapWithOrigin,
            ownFloorActions: ownFloorActions,
            onEditOwnPost: onEditOwnPost,
            onDeleteOwnPost: onDeleteOwnPost,
            pendingDeletePostId: pendingDeletePostId,
            onConfirmDeleteOwnPost: onConfirmDeleteOwnPost,
            onCancelDeleteOwnPost: onCancelDeleteOwnPost,
            expansionStore: expansionStore,
            container: container,
            onOpenUser: onOpenUser,
            onRoute: onRoute,
            onOpenExternalURL: onOpenExternalURL,
            onReply: onReply,
            onToggleReaction: onToggleReaction,
            onShowReactionUsers: onShowReactionUsers,
            webURL: webURL,
            surface: surface,
            onModerate: onModerate
        )
    }

    private var activeExpansionStore: CommentFloorExpansionStore {
        expansionStore ?? fallbackExpansionStore
    }

    var body: some View {
        let anchorOwnActions = ownFloorActions?(thread.anchor, thread.replies.count, isOpeningPost) ?? .none

        VStack(alignment: .leading, spacing: 0) {
            CommentFloorItemView(
                item: thread.anchor,
                contentKeyPrefix: contentKeyPrefix,
                subjectType: subjectType,
                opCreatorId: opCreatorId,
                opBadgeTitle: opBadgeTitle,
                isOpeningPost: isOpeningPost,
                neverCollapseBody: neverCollapseBody,
                floorNumber: floorNumber,
                replyIndex: nil,
                isReply: false,
                isHighlighted: highlightedPostId == thread.anchor.id,
                publicRatingsEnabled: publicRatingsEnabled,
                allowedReactions: allowedReactions,
                isReactionDisabled: mutatingReactionIds.contains(thread.anchor.id),
                isReplyDisabled: isReplyDisabled,
                quoteTargetPostId: quoteTargets[thread.anchor.id],
                onQuoteTap: onQuoteTap,
                onQuoteTapWithOrigin: onQuoteTapWithOrigin,
                ownActions: anchorOwnActions,
                onEditOwnPost: onEditOwnPost,
                onDeleteOwnPost: onDeleteOwnPost,
                pendingDeletePostId: pendingDeletePostId,
                onConfirmDeleteOwnPost: onConfirmDeleteOwnPost,
                onCancelDeleteOwnPost: onCancelDeleteOwnPost,
                expansionStore: activeExpansionStore,
                container: container,
                onOpenUser: onOpenUser,
                onRoute: onRoute,
                onOpenExternalURL: onOpenExternalURL,
                onReply: onReply,
                onToggleReaction: onToggleReaction,
                onShowReactionUsers: onShowReactionUsers,
                webURL: webURL?(thread.anchor),
                surface: surface,
                onModerate: onModerate
            )

            if !thread.replies.isEmpty {
                CommentFloorRepliesThreadView(
                    anchorId: thread.anchor.id,
                    replies: thread.replies,
                    contentKeyPrefix: contentKeyPrefix,
                    subjectType: subjectType,
                    opCreatorId: opCreatorId,
                    opBadgeTitle: opBadgeTitle,
                    floorNumber: floorNumber,
                    highlightedPostId: highlightedPostId,
                    publicRatingsEnabled: publicRatingsEnabled,
                    allowedReactions: allowedReactions,
                    mutatingReactionIds: mutatingReactionIds,
                    isReplyDisabled: isReplyDisabled,
                    quoteTargets: quoteTargets,
                    onQuoteTap: onQuoteTap,
                    onQuoteTapWithOrigin: onQuoteTapWithOrigin,
                    ownFloorActions: ownFloorActions,
                    onEditOwnPost: onEditOwnPost,
                    onDeleteOwnPost: onDeleteOwnPost,
                    pendingDeletePostId: pendingDeletePostId,
                    onConfirmDeleteOwnPost: onConfirmDeleteOwnPost,
                    onCancelDeleteOwnPost: onCancelDeleteOwnPost,
                    expansionStore: activeExpansionStore,
                    container: container,
                    onOpenUser: onOpenUser,
                    onRoute: onRoute,
                    onOpenExternalURL: onOpenExternalURL,
                    onReply: onReply,
                    onToggleReaction: onToggleReaction,
                    onShowReactionUsers: onShowReactionUsers,
                    webURL: webURL,
                    surface: surface,
                    onModerate: onModerate
                )
            }
        }
    }
}

// MARK: - 单层楼条目（主楼与楼中楼共用唯一实现）

extension EnvironmentValues {
    @Entry var readerFloorAnchorController: ReaderFloorAnchorController? = nil
}

private struct CommentFloorItemView: View {
    @Environment(\.readerFloorAnchorController) private var floorAnchorController
    let item: CommentItemBo
    let contentKeyPrefix: String
    let subjectType: SubjectType
    let opCreatorId: Int?
    let opBadgeTitle: String
    var isOpeningPost: Bool = false
    let neverCollapseBody: Bool
    let floorNumber: Int?
    let replyIndex: Int?
    let isReply: Bool
    let isHighlighted: Bool
    let publicRatingsEnabled: Bool
    let allowedReactions: [Int]
    let isReactionDisabled: Bool
    let isReplyDisabled: Bool
    let quoteTargetPostId: Int?
    let onQuoteTap: (@MainActor (Int) -> Void)?
    let onQuoteTapWithOrigin: (@MainActor (Int, Int, String) -> Void)?
    let ownActions: OwnFloorActions
    let onEditOwnPost: (@MainActor (CommentItemBo) -> Void)?
    let onDeleteOwnPost: (@MainActor (CommentItemBo) -> Void)?
    let pendingDeletePostId: Int?
    let onConfirmDeleteOwnPost: (@MainActor () -> Void)?
    let onCancelDeleteOwnPost: (@MainActor () -> Void)?
    let expansionStore: CommentFloorExpansionStore
    let container: AppContainer
    let onOpenUser: @MainActor (String) -> Void
    let onRoute: @MainActor @Sendable (InAppRoute) -> Void
    let onOpenExternalURL: (@MainActor @Sendable (URL) -> Void)?
    let onReply: (@MainActor (CommentItemBo) -> Void)?
    let onToggleReaction: (@MainActor (Int, Int?) -> Void)?
    let onShowReactionUsers: (@MainActor (Int, Int) -> Void)?
    let webURL: URL?
    let surface: CommentSurface?
    let onModerate: (@MainActor (CommentFloorModerationAction) -> Void)?

    @State private var isPopoverPresented = false
    @State private var popoverAnchor = CommentFloorPopoverAnchor(
        rect: CGRect(x: 1, y: 1, width: 1, height: 1),
        arrowEdge: .top
    )
    @State private var floorSize: CGSize = .zero
    @State private var popoverHapticTrigger = 0
    @State private var reactionHapticTrigger = 0
    @State private var floorTouchGate = ChogumiFloorTouchGate()

    @Environment(\.openURL) private var environmentOpenURL
    @Environment(\.commentModerationController) private var moderationController

    private var floorAnchorID: String {
        "\(contentKeyPrefix)#\(String(item.id))"
    }

    var body: some View {
        let header = CommentFloorHeaderPresentation(
            item: item,
            subjectType: subjectType,
            opCreatorId: opCreatorId,
            floorNumber: floorNumber,
            replyIndex: replyIndex,
            isReply: isReply,
            publicRatings: publicRatingsEnabled
        )

        Group {
            if item.state == .deleted {
                deletedFloorRow(header: header)
            } else {
                activeFloorContent(header: header)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, isReply ? 0 : CommentFloorMetrics.horizontalPadding)
        .padding(.vertical, isReply ? CommentFloorMetrics.replyVerticalPadding : CommentFloorMetrics.verticalPadding)
        .background {
            if isHighlighted {
                Group {
                    if isReply {
                        ChogumiCornerShape(radius: ChogumiRadius.sm)
                            .fill(ChogumiColors.accentSoft)
                            .padding(.horizontal, -ChogumiSpacing.xs)
                    } else {
                        ChogumiColors.accentSoft
                    }
                }
                .onGeometryChange(for: Bool.self) { proxy in
                    ReaderFloorAnchorState.isFloorVisible(
                        size: proxy.size, viewport: proxy.bounds(of: .scrollView(axis: .vertical))
                    )
                } action: { visible in
                    floorAnchorController?.setFloorVisible(visible, postId: item.id)
                }
                .onDisappear {
                    floorAnchorController?.setFloorVisible(false, postId: item.id)
                }
            }
        }
        .sensoryFeedback(.impact(flexibility: .solid, intensity: 0.65), trigger: popoverHapticTrigger)
        .sensoryFeedback(.selection, trigger: reactionHapticTrigger)
    }

    private func deletedFloorRow(header: CommentFloorHeaderPresentation) -> some View {
        HStack(spacing: ChogumiSpacing.xs) {
            Image(systemName: "eye.slash")
                .font(ChogumiTypography.meta)
                .foregroundStyle(ChogumiColors.inkTertiary)
                .accessibilityHidden(true)

            Text(verbatim: header.floorNumberText.map { "\($0) 该回复不可见" } ?? "该回复不可见")
                .font(ChogumiTypography.meta)
                .foregroundStyle(ChogumiColors.inkTertiary)
        }
    }

    private func activeFloorContent(header: CommentFloorHeaderPresentation) -> some View {
        let activeReactions = ReactionGridLayout.activeReactions(from: item.reactions)
        let bodyTopGap = isReply ? CommentFloorMetrics.replyBodyTopGap : CommentFloorMetrics.bodyTopGap
        let canTapToReply = onReply != nil && !isReplyDisabled
        let rowToggleReaction: (@MainActor @Sendable (Int?) -> Void)? = if onToggleReaction != nil {
            { targetValue in
                triggerReactionToggle(targetValue)
            }
        } else {
            nil
        }
        let rowShowReactionUsers: (@MainActor @Sendable (Int) -> Void)? = if let onShowReactionUsers {
            { [itemId = item.id] reactionValue in
                onShowReactionUsers(itemId, reactionValue)
            }
        } else {
            nil
        }
        let pollPlugin: AnyBBCodeBlockPlugin? = if !allowedReactions.isEmpty {
            AnyBBCodeBlockPlugin(
                ReactionPollBBCodePlugin(
                    palette: allowedReactions,
                    reactions: item.reactions,
                    markerURL: BgmWeb.devAppURL(id: ReactionPollSpec.appId),
                    isDisabled: isReactionDisabled,
                    zoomTarget: .comment(item.id),
                    onVote: rowToggleReaction,
                    onShowVoters: rowShowReactionUsers
                )
            )
        } else {
            nil
        }

        return VStack(alignment: .leading, spacing: 0) {
            CommentFloorHeaderRowView(
                header: header,
                appTime: container.appTime,
                opBadgeTitle: opBadgeTitle,
                onOpenUser: {
                    onOpenUser(header.userKey)
                }
            )

            CommentFloorBodySectionView(
                item: item,
                isReply: isReply,
                contentKeyPrefix: contentKeyPrefix,
                textSize: container.preferences?.readingTextSize ?? .standard,
                readingRole: isOpeningPost ? .article : .comment,
                neverCollapseBody: neverCollapseBody,
                quoteTargetPostId: quoteTargetPostId,
                blockPlugin: pollPlugin,
                onQuoteTap: { targetPostId in
                    if let onQuoteTapWithOrigin {
                        onQuoteTapWithOrigin(targetPostId, item.id, header.floorNumberText ?? "")
                    } else {
                        onQuoteTap?(targetPostId)
                    }
                },
                expansionStore: expansionStore,
                container: container,
                onRoute: onRoute,
                onOpenExternalURL: onOpenExternalURL
            )
            .padding(.top, bodyTopGap)

            if !activeReactions.isEmpty {
                CommentFloorReactionsRowView(
                    activeReactions: activeReactions,
                    allowedReactions: allowedReactions,
                    isDisabled: isReactionDisabled,
                    reactionTarget: .comment(item.id),
                    onToggleReaction: rowToggleReaction,
                    onShowReactionUsers: rowShowReactionUsers
                )
                .padding(.top, CommentFloorMetrics.reactionsTopGap)
            }
        }
        .contentShape(.rect)
        .environment(\.chogumiFloorTouchGate, floorTouchGate)
        .onGeometryChange(for: CGSize.self) { proxy in
            proxy.size
        } action: { newSize in
            if newSize.width.isFinite, newSize.height.isFinite,
               abs(newSize.width - floorSize.width) > 0.5 || abs(newSize.height - floorSize.height) > 0.5 {
                floorSize = newSize
            }
        }
        .modifier(
            CommentFloorGestureModifier(
                canTapToReply: canTapToReply,
                floorTouchGate: floorTouchGate,
                onTapReply: triggerReply,
                onLongPress: { localPoint, viewportY, viewportHeight in
                    openPopover(
                        at: localPoint,
                        pressYInViewport: viewportY,
                        viewportHeight: viewportHeight
                    )
                }
            )
        )
        .accessibilityAction(named: Text(verbatim: "楼层操作")) {
            openPopover(at: nil, pressYInViewport: nil, viewportHeight: 800)
        }
        .accessibilityAction(named: Text(verbatim: "回复")) {
            if canTapToReply {
                triggerReply()
            }
        }
        .popover(
            isPresented: $isPopoverPresented,
            attachmentAnchor: .rect(.rect(popoverAnchor.rect)),
            arrowEdge: popoverAnchor.arrowEdge
        ) {
            popoverContent(header: header)
        }
        .overlay(alignment: .topLeading) {
            floorOwnDeleteDialogAnchorView
        }
        .overlay(alignment: .topLeading) {
            floorModerationBlockDialogAnchorView
        }
    }

    private var floorOwnDeleteDialogAnchorView: some View {
        let ownDeleteBinding = Binding<Bool>(
            get: { pendingDeletePostId == item.id },
            set: { presented in
                if !presented, pendingDeletePostId == item.id {
                    onCancelDeleteOwnPost?()
                }
            }
        )

        return Color.clear
            .frame(width: popoverAnchor.rect.width, height: popoverAnchor.rect.height)
            .padding(.leading, popoverAnchor.rect.minX)
            .padding(.top, popoverAnchor.rect.minY)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .confirmationDialog(
                "删除这条回复？",
                isPresented: ownDeleteBinding,
                titleVisibility: .visible
            ) {
                Button("删除回复", role: .destructive) {
                    onConfirmDeleteOwnPost?()
                }
                Button("取消", role: .cancel) {
                    onCancelDeleteOwnPost?()
                }
            } message: {
                Text(verbatim: "删除后原楼层内容将变为不可见，且无法恢复。")
            }
    }

    private var floorModerationBlockDialogAnchorView: some View {
        let anchorID = floorAnchorID
        let blockBinding = Binding<Bool>(
            get: {
                moderationController?.pendingBlockConfirm?.matchesAnchor(anchorID) == true
            },
            set: { presented in
                if !presented,
                   moderationController?.pendingBlockConfirm?.matchesAnchor(anchorID) == true {
                    moderationController?.dismissBlockConfirm()
                }
            }
        )

        return Color.clear
            .frame(width: popoverAnchor.rect.width, height: popoverAnchor.rect.height)
            .padding(.leading, popoverAnchor.rect.minX)
            .padding(.top, popoverAnchor.rect.minY)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .confirmationDialog(
                moderationController?.pendingBlockConfirm?.dialogTitle ?? "",
                isPresented: blockBinding,
                titleVisibility: .visible
            ) {
                Button("确认绝交", role: .destructive) {
                    moderationController?.confirmBlock()
                }
                Button("取消", role: .cancel) {
                    moderationController?.dismissBlockConfirm()
                }
            } message: {
                Text(verbatim: "绝交后将隐藏对方在话题、吐槽与时间线中的发言。")
            }
    }

    @ViewBuilder
    private func popoverContent(header: CommentFloorHeaderPresentation) -> some View {
        let toggleReactionAction: (@MainActor (Int?) -> Void)? = if onToggleReaction != nil {
            { targetValue in
                isPopoverPresented = false
                triggerReactionToggle(targetValue)
            }
        } else {
            nil
        }
        let replyAction: (@MainActor () -> Void)? = if onReply != nil {
            {
                isPopoverPresented = false
                triggerReply()
            }
        } else {
            nil
        }
        let editAction: (@MainActor () -> Void)? = if ownActions.edit, let onEditOwnPost {
            {
                isPopoverPresented = false
                onEditOwnPost(item)
            }
        } else {
            nil
        }
        let deleteAction: (@MainActor () -> Void)? = if ownActions.delete, let onDeleteOwnPost {
            {
                isPopoverPresented = false
                onDeleteOwnPost(item)
            }
        } else {
            nil
        }
        let openBrowserAction: (@MainActor (URL) -> Void)? = if webURL != nil {
            { targetURL in
                isPopoverPresented = false
                openExternal(targetURL)
            }
        } else {
            nil
        }
        let authenticatedUserId: Int? = if case .authenticated(let account) = container.sessionState {
            account.userId
        } else {
            nil
        }
        let moderation = CommentFloorModerationPresentation(
            item: item,
            surface: surface,
            isOpeningPost: isOpeningPost,
            authenticatedUserId: authenticatedUserId,
            communityEnabled: container.isCommunityEnabled,
            hasHandler: onModerate != nil
        )
        let reportAction: (@MainActor () -> Void)? = if let reportTarget = moderation.reportTarget,
                                                         let onModerate {
            {
                isPopoverPresented = false
                container.makeLoginGate().run {
                    onModerate(.report(target: reportTarget, displayName: moderation.targetDisplayName))
                }
            }
        } else {
            nil
        }
        let anchorID = floorAnchorID
        let blockAction: (@MainActor () -> Void)? = if moderation.canBlock,
                                                        let onModerate {
            {
                isPopoverPresented = false
                container.makeLoginGate().run {
                    onModerate(
                        .block(
                            username: moderation.targetUsername,
                            displayName: moderation.targetDisplayName,
                            sourceAnchorID: anchorID
                        )
                    )
                }
            }
        } else {
            nil
        }

        CommentFloorActionPopoverView(
            item: item,
            allowedReactions: allowedReactions,
            isReactionDisabled: isReactionDisabled,
            isReplyDisabled: isReplyDisabled,
            onToggleReaction: toggleReactionAction,
            onReply: replyAction,
            onEdit: editAction,
            onDelete: deleteAction,
            onCopyBody: {
                isPopoverPresented = false
                copyFloorBody(item.content)
            },
            onOpenProfile: {
                isPopoverPresented = false
                onOpenUser(header.userKey)
            },
            webURL: webURL,
            onOpenInBrowser: openBrowserAction,
            onReport: reportAction,
            onBlock: blockAction
        )
        .presentationCompactAdaptation(.popover)
        .environment(\.chogumiImageProvider, container.imageDataProvider)
        .environment(\.chogumiMediaURLResolver, container.mediaURLResolver)
        .preferredColorScheme(container.preferredColorScheme)
        .tint(ChogumiColors.accent)
    }

    @MainActor
    private func openPopover(
        at pressLocation: CGPoint?,
        pressYInViewport: CGFloat?,
        viewportHeight: CGFloat
    ) {
        guard !isPopoverPresented else { return }
        popoverAnchor = CommentFloorPopoverAnchor.resolve(
            pressLocation: pressLocation,
            pressYInViewport: pressYInViewport,
            floorSize: floorSize,
            viewportHeight: viewportHeight
        )
        popoverHapticTrigger += 1
        isPopoverPresented = true
    }

    @MainActor
    private func triggerReply() {
        guard !isPopoverPresented, !isReplyDisabled, let onReply else { return }
        container.makeLoginGate().run {
            onReply(item)
        }
    }

    @MainActor
    private func triggerReactionToggle(_ targetValue: Int?) {
        guard !isReactionDisabled, let onToggleReaction else { return }
        reactionHapticTrigger += 1
        container.makeLoginGate().run {
            onToggleReaction(item.id, targetValue)
        }
    }

    @MainActor
    private func copyFloorBody(_ rawContent: String) {
        let stripped = floorCopyTextOf(rawContent)
        let candidate = stripped.isEmpty ? copyTextOf(rawContent) : stripped
        let final = candidate.isEmpty
            ? rawContent.trimmingCharacters(in: .whitespacesAndNewlines)
            : candidate
        guard !final.isEmpty else { return }
        #if canImport(UIKit)
        UIPasteboard.general.string = final
        #endif
        reactionHapticTrigger += 1
    }

    @MainActor
    private func openExternal(_ url: URL) {
        if let onOpenExternalURL {
            onOpenExternalURL(url)
        } else {
            environmentOpenURL(url)
        }
    }
}

// MARK: - 楼层手势协调（短按回复 + 精确落点长按浮层，避让右侧系统滚动条并与滚动严格互斥）

private struct CommentFloorGestureModifier: ViewModifier {
    let canTapToReply: Bool
    let floorTouchGate: ChogumiFloorTouchGate
    let onTapReply: @MainActor () -> Void
    let onLongPress: @MainActor (CGPoint?, CGFloat?, CGFloat) -> Void

    @State private var lastLongPressNanos: UInt64 = 0

    func body(content: Content) -> some View {
        #if canImport(UIKit)
        let withLongPress = content.chogumiScrollSafeLongPress(
            cancelsTouchesInView: false,
            shouldIgnoreTouchView: { $0 is ChogumiLongPressInterceptingTouchView },
            onBegan: { pressContext in
                lastLongPressNanos = CommitClock.nowNanos()
                onLongPress(
                    pressContext.localLocation,
                    pressContext.pressYInViewport,
                    pressContext.viewportHeight
                )
            },
            onEnded: {
                lastLongPressNanos = CommitClock.nowNanos()
            }
        )
        #else
        let withLongPress = content.chogumiScrollSafeLongPress(
            cancelsTouchesInView: false,
            onBegan: { pressContext in
                lastLongPressNanos = CommitClock.nowNanos()
                onLongPress(
                    pressContext.localLocation,
                    pressContext.pressYInViewport,
                    pressContext.viewportHeight
                )
            },
            onEnded: {
                lastLongPressNanos = CommitClock.nowNanos()
            }
        )
        #endif

        if canTapToReply {
            withLongPress.onTapGesture {
                let now = CommitClock.nowNanos()
                if ChogumiScrollSafeLongPressPolicy.shouldSuppressTapAfterLongPress(
                    lastLongPressNanos: lastLongPressNanos,
                    nowNanos: now
                ) {
                    return
                }
                if floorTouchGate.shouldSuppressFloorTap(nowNanos: now) {
                    return
                }
                onTapReply()
            }
        } else {
            withLongPress
        }
    }
}

// MARK: - 楼层头部行

private struct CommentFloorHeaderRowView: View {
    let header: CommentFloorHeaderPresentation
    let appTime: AppTime
    var opBadgeTitle: String = "楼主"
    let onOpenUser: @MainActor () -> Void

    var body: some View {
        let avatarSize = header.isReply
            ? CommentFloorMetrics.replyAvatarSize
            : CommentFloorMetrics.mainAvatarSize

        HStack(alignment: header.isReply ? .center : .top, spacing: CommentFloorMetrics.avatarGap) {
            Button(action: onOpenUser) {
                MonoCircularAvatarView(
                    rawURL: header.avatarURL,
                    name: header.userName,
                    seed: header.avatarSeed,
                    size: avatarSize
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: "查看 \(header.userName) 主页"))

            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .center, spacing: ChogumiSpacing.xs) {
                    Text(verbatim: header.userName)
                        .font(ChogumiReadingMetrics.floorAuthorFont)
                        .foregroundStyle(ChogumiColors.inkPrimary)
                        .lineLimit(1)

                    if header.isOP {
                        Text(verbatim: opBadgeTitle)
                            .font(ChogumiTypography.badge)
                            .foregroundStyle(ChogumiColors.onAccent)
                            .padding(.horizontal, CommentFloorMetrics.pillHorizontalPadding)
                            .padding(.vertical, CommentFloorMetrics.pillVerticalPadding)
                            .background(ChogumiColors.accent, in: .capsule)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .layoutPriority(1)
                    }

                    if let statusLabel = header.collectionStatusLabel {
                        Text(verbatim: statusLabel)
                            .font(ChogumiTypography.badge)
                            .foregroundStyle(ChogumiColors.inkSecondary)
                            .padding(.horizontal, CommentFloorMetrics.pillHorizontalPadding)
                            .padding(.vertical, CommentFloorMetrics.pillVerticalPadding)
                            .background(ChogumiColors.surface, in: .capsule)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .layoutPriority(1)
                    }

                    if header.showsInlineTime {
                        CommentFloorTimeLabel(header: header, appTime: appTime)
                            .font(ChogumiTypography.meta)
                            .foregroundStyle(ChogumiColors.inkTertiary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .layoutPriority(1)
                    }
                }

                if header.showsSublineTime {
                    CommentFloorTimeLabel(header: header, appTime: appTime)
                        .font(ChogumiTypography.meta)
                        .foregroundStyle(ChogumiColors.inkTertiary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if header.topRightRatingText != nil || header.floorNumberText != nil {
                HStack(alignment: .center, spacing: ChogumiSpacing.xs) {
                    if let ratingText = header.topRightRatingText {
                        Text(verbatim: ratingText)
                            .font(ChogumiTypography.numericBadge)
                            .foregroundStyle(ChogumiColors.warning)
                            .padding(.horizontal, ChogumiSpacing.xs)
                            .padding(.vertical, CommentFloorMetrics.pillVerticalPadding)
                            .background(ChogumiColors.warning.opacity(0.14), in: .capsule)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .layoutPriority(1)
                    }

                    if let floorNumberText = header.floorNumberText {
                        Text(verbatim: floorNumberText)
                            .font(ChogumiTypography.meta.monospacedDigit())
                            .foregroundStyle(ChogumiColors.inkTertiary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .layoutPriority(1)
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
            }
        }
    }
}

// MARK: - 楼层正文区（折叠状态 + 引用条 + BBCode 整行与完整首图折叠）

private struct CommentFloorBodySectionView: View {
    @Environment(\.commentFloorColumnWidth) private var columnWidth

    let item: CommentItemBo
    let isReply: Bool
    let contentKeyPrefix: String
    let textSize: ReadingTextSize
    var readingRole: ChogumiReadingRole = .comment
    var neverCollapseBody: Bool = false
    let quoteTargetPostId: Int?
    var blockPlugin: AnyBBCodeBlockPlugin? = nil
    let onQuoteTap: (@MainActor (Int) -> Void)?
    let expansionStore: CommentFloorExpansionStore
    let container: AppContainer
    let onRoute: @MainActor @Sendable (InAppRoute) -> Void
    let onOpenExternalURL: (@MainActor @Sendable (URL) -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isFoldedExpanded = expansionStore.isFoldedExpanded(itemId: item.id)

        if item.state == .folded, !isFoldedExpanded {
            Button {
                withAnimation(ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion)) {
                    expansionStore.expandFolded(itemId: item.id)
                }
            } label: {
                HStack(spacing: ChogumiSpacing.xxs) {
                    Image(systemName: "eye.slash")
                        .font(ChogumiTypography.badge)
                        .accessibilityHidden(true)
                    Text(verbatim: "该条留言已被折叠，轻点展开")
                        .font(ChogumiTypography.meta)
                        .lineLimit(1)
                }
                .foregroundStyle(ChogumiColors.inkSecondary)
                .padding(.horizontal, ChogumiSpacing.sm)
                .padding(.vertical, ChogumiSpacing.xs)
                .background(ChogumiColors.surface, in: .capsule)
            }
            .buttonStyle(.plain)
        } else {
            let split = splitLeadingQuote(item.content)
            let trimmedBody = split.body.trimmingCharacters(in: .whitespacesAndNewlines)
            let isExpanded = expansionStore.isBodyExpanded(itemId: item.id)

            VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                if let quote = split.quote {
                    let quoteTapAction: (@MainActor () -> Void)? = if let targetId = quoteTargetPostId, let onQuoteTap {
                        { onQuoteTap(targetId) }
                    } else {
                        nil
                    }
                    CommentFloorQuoteStripView(
                        quote: quote,
                        onTap: quoteTapAction
                    )
                }

                if !trimmedBody.isEmpty {
                    CollapsibleBBCodeView(
                        source: split.body,
                        contentKey: "\(contentKeyPrefix)-\(String(item.id))",
                        textSize: textSize,
                        readingRole: readingRole,
                        collapsePolicy: neverCollapseBody ? nil : BBCodeCollapsePolicy.commentFloor,
                        isExpanded: neverCollapseBody || isExpanded,
                        measuredWidth: CommentFloorMetrics.bodyWidth(columnWidth: columnWidth, isReply: isReply),
                        maskStore: container.bbCodeMaskStore,
                        imageAspectCache: container.bbCodeImageAspectCache,
                        blockPlugin: blockPlugin,
                        onRoute: onRoute,
                        onResolveURLRoute: { url in
                            BgmWeb.parseInAppRoute(url.absoluteString)
                        },
                        onOpenExternalURL: onOpenExternalURL
                    ) { summary in
                        let toggle = CommentFloorCollapseTogglePresentation(
                            isExpanded: isExpanded,
                            summary: summary
                        )
                        if !neverCollapseBody, toggle.isVisible {
                            Button {
                                withAnimation(ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion)) {
                                    expansionStore.toggleBodyExpanded(itemId: item.id)
                                }
                            } label: {
                                HStack(spacing: ChogumiSpacing.xs) {
                                    HStack(spacing: ChogumiSpacing.xxs) {
                                        Text(verbatim: toggle.title)
                                            .font(ChogumiTypography.badge.weight(.medium))
                                        Image(systemName: toggle.symbolName)
                                            .font(ChogumiTypography.badge)
                                            .accessibilityHidden(true)
                                    }
                                    .foregroundStyle(ChogumiColors.accent)

                                    if let hiddenImagesHint = toggle.hiddenImagesHint {
                                        HStack(spacing: ChogumiSpacing.xxs) {
                                            Image(systemName: "photo")
                                                .font(ChogumiTypography.badge)
                                                .accessibilityHidden(true)
                                            Text(verbatim: hiddenImagesHint)
                                                .font(ChogumiTypography.meta)
                                        }
                                        .foregroundStyle(ChogumiColors.inkSecondary)
                                    }
                                }
                                .padding(.vertical, CommentFloorMetrics.pillVerticalPadding)
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text(verbatim: toggle.accessibilityLabel))
                        }
                    }
                }
            }
        }
    }
}

private struct CommentFloorQuoteStripView: View {
    let quote: QuoteHeader
    let onTap: (@MainActor () -> Void)?

    var body: some View {
        let projected = CommentFloorQuotePresentation(quote: quote)
        let strip = HStack(alignment: .top, spacing: ChogumiSpacing.xs) {
            Capsule()
                .fill(ChogumiColors.strokeSubtle)
                .frame(width: CommentFloorMetrics.replyRailWidth)
                .padding(.vertical, 2)
                .accessibilityHidden(true)

            let authorText = Text(verbatim: projected.author)
                .font(ChogumiTypography.meta.weight(.semibold))
                .foregroundStyle(ChogumiColors.inkPrimary)
            let excerptText = Text(verbatim: projected.excerpt.isEmpty ? "" : "：\(projected.excerpt)")
                .font(ChogumiTypography.meta)
                .foregroundStyle(ChogumiColors.inkSecondary)

            Text("\(authorText)\(excerptText)")
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, ChogumiSpacing.sm)
        .padding(.vertical, ChogumiSpacing.xs)
        .background(ChogumiColors.surface, in: ChogumiCornerShape(radius: ChogumiRadius.sm))
        .fixedSize(horizontal: false, vertical: true)

        if let onTap {
            Button(action: onTap) {
                strip
                    .contentShape(ChogumiCornerShape(radius: ChogumiRadius.sm))
            }
            .buttonStyle(.plain)
        } else {
            strip
        }
    }
}

// MARK: - 贴贴表情芯片流（仅存在有效贴贴时渲染，绝不渲染默认笑脸按钮）

struct CommentFloorReactionsRowView: View {
    let activeReactions: [CommentReactionBo]
    let allowedReactions: [Int]
    let isDisabled: Bool
    var reactionTarget: ReactionUsersTarget? = nil
    let onToggleReaction: (@MainActor (Int?) -> Void)?
    var onShowReactionUsers: (@MainActor (Int) -> Void)? = nil

    var body: some View {
        ChogumiFlowLayout(
            horizontalSpacing: CommentFloorMetrics.reactionChipSpacing,
            verticalSpacing: CommentFloorMetrics.reactionChipSpacing
        ) {
            ForEach(activeReactions, id: \.value) { reaction in
                CommentFloorReactionChipView(
                    reaction: reaction,
                    allowedReactions: allowedReactions,
                    isDisabled: isDisabled,
                    reactionTarget: reactionTarget,
                    onToggleReaction: onToggleReaction,
                    onShowReactionUsers: onShowReactionUsers
                )
            }
        }
    }
}

private struct CommentFloorReactionChipView: View {
    let reaction: CommentReactionBo
    let allowedReactions: [Int]
    let isDisabled: Bool
    let reactionTarget: ReactionUsersTarget?
    let onToggleReaction: (@MainActor (Int?) -> Void)?
    let onShowReactionUsers: (@MainActor (Int) -> Void)?

    @Environment(\.chogumiReactionUsersZoomContext) private var reactionZoomContext
    @State private var isPressed = false
    @State private var showUsersHapticTrigger = 0

    private var zoomAnchor: ReactionUsersZoomAnchor? {
        guard let reactionTarget else { return nil }
        return ReactionUsersZoomAnchor(
            target: reactionTarget,
            reactionValue: reaction.value,
            sourceKind: .chip
        )
    }

    private var accessibilityTraits: AccessibilityTraits {
        var traits: AccessibilityTraits = []
        if hasAnyInteraction {
            _ = traits.insert(.isButton)
        }
        if reaction.selected {
            _ = traits.insert(.isSelected)
        }
        return traits
    }

    private var isAllowedToToggle: Bool {
        onToggleReaction != nil && (reaction.selected || allowedReactions.contains(reaction.value))
    }

    private var toggleAction: (@MainActor () -> Void)? {
        guard isAllowedToToggle, !isDisabled, let onToggleReaction else { return nil }
        let targetValue: Int? = reaction.selected ? nil : reaction.value
        return {
            onToggleReaction(targetValue)
        }
    }

    private var showUsersAction: (@MainActor () -> Void)? {
        guard let onShowReactionUsers else { return nil }
        let reactionValue = reaction.value
        let anchor = zoomAnchor
        let zoomContext = reactionZoomContext
        return {
            if let anchor {
                zoomContext?.recordTriggerAnchor(anchor)
            }
            onShowReactionUsers(reactionValue)
        }
    }

    // 对齐安卓 ReactionBar：可贴时短按切换贴贴、长按看名单；只读或不在允许贴贴表内时短按也看名单。
    private var primaryTapAction: (@MainActor () -> Void)? {
        isAllowedToToggle ? toggleAction : showUsersAction
    }

    private var hasAnyInteraction: Bool {
        primaryTapAction != nil || showUsersAction != nil
    }

    var body: some View {
        let tapHandler = primaryTapAction
        let showUsersHandler = showUsersAction
        let longPressHandler: (@MainActor () -> Void)? = if let showUsersHandler {
            {
                showUsersHapticTrigger += 1
                showUsersHandler()
            }
        } else {
            nil
        }

        return HStack(spacing: CommentFloorMetrics.reactionChipGap) {
            CommentSmileyGraphicView(
                reactionValue: reaction.value,
                size: CommentFloorMetrics.reactionChipSmileySize
            )

            Text(verbatim: String(reaction.count))
                .font(ChogumiTypography.reactionCount)
                .foregroundStyle(
                    reaction.selected ? ChogumiColors.accent : ChogumiColors.inkSecondary
                )
                .contentTransition(.numericText(value: Double(reaction.count)))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, CommentFloorMetrics.reactionChipHorizontalPadding)
        .frame(minHeight: CommentFloorMetrics.reactionChipMinHeight)
        .background(
            reaction.selected ? ChogumiColors.accentSoft : ChogumiColors.surface,
            in: .capsule
        )
        .overlay {
            if reaction.selected {
                Capsule()
                    .strokeBorder(
                        ChogumiColors.accent.opacity(0.45),
                        lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                    )
            }
        }
        .opacity(isPressed ? ChogumiControlMetrics.pressedButtonOpacity : 1.0)
        .contentShape(.capsule)
        .overlay {
            #if canImport(UIKit)
            ChogumiReactionTouchOverlay(
                onTap: tapHandler,
                onLongPress: longPressHandler,
                onPressingChanged: { pressing in
                    isPressed = pressing
                }
            )
            .padding(-CommentFloorMetrics.reactionChipHitExpansion)
            #else
            Color.clear
                .contentShape(.capsule)
                .padding(-CommentFloorMetrics.reactionChipHitExpansion)
                .onTapGesture {
                    tapHandler?()
                }
            #endif
        }
        .sensoryFeedback(.selection, trigger: showUsersHapticTrigger)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            Text(
                verbatim: ReactionGridLayout.accessibilityLabel(
                    for: reaction.value,
                    selected: reaction.selected,
                    count: reaction.count
                )
            )
        )
        .accessibilityAddTraits(accessibilityTraits)
        .modifier(
            ReactionChipAccessibilityActionsModifier(
                primaryTapAction: tapHandler,
                showUsersAction: showUsersHandler
            )
        )
        .chogumiZoomSource(
            id: zoomAnchor?.sourceID,
            in: reactionZoomContext?.namespace,
            cornerRadius: CommentFloorMetrics.reactionChipCornerRadius
        )
    }
}

private struct ReactionChipAccessibilityActionsModifier: ViewModifier {
    let primaryTapAction: (@MainActor () -> Void)?
    let showUsersAction: (@MainActor () -> Void)?

    func body(content: Content) -> some View {
        if let primaryTapAction, let showUsersAction {
            content
                .accessibilityAction {
                    primaryTapAction()
                }
                .accessibilityAction(named: Text(verbatim: ReactionUsersSheetProjection.openAccessibilityActionName)) {
                    showUsersAction()
                }
        } else if let primaryTapAction {
            content
                .accessibilityAction {
                    primaryTapAction()
                }
        } else if let showUsersAction {
            content
                .accessibilityAction(named: Text(verbatim: ReactionUsersSheetProjection.openAccessibilityActionName)) {
                    showUsersAction()
                }
        } else {
            content
        }
    }
}

// MARK: - 楼中楼子回复线程（左侧 2pt 竖轨 + 复用唯一 CommentFloorItemView）

private struct CommentFloorRepliesThreadView: View {
    let anchorId: Int
    let replies: [CommentItemBo]
    let contentKeyPrefix: String
    let subjectType: SubjectType
    let opCreatorId: Int?
    let opBadgeTitle: String
    let floorNumber: Int?
    let highlightedPostId: Int?
    let publicRatingsEnabled: Bool
    let allowedReactions: [Int]
    let mutatingReactionIds: Set<Int>
    let isReplyDisabled: Bool
    let quoteTargets: [Int: Int]
    let onQuoteTap: (@MainActor (Int) -> Void)?
    let onQuoteTapWithOrigin: (@MainActor (Int, Int, String) -> Void)?
    let ownFloorActions: ((CommentItemBo, Int, Bool) -> OwnFloorActions)?
    let onEditOwnPost: (@MainActor (CommentItemBo) -> Void)?
    let onDeleteOwnPost: (@MainActor (CommentItemBo) -> Void)?
    let pendingDeletePostId: Int?
    let onConfirmDeleteOwnPost: (@MainActor () -> Void)?
    let onCancelDeleteOwnPost: (@MainActor () -> Void)?
    let expansionStore: CommentFloorExpansionStore
    let container: AppContainer
    let onOpenUser: @MainActor (String) -> Void
    let onRoute: @MainActor @Sendable (InAppRoute) -> Void
    let onOpenExternalURL: (@MainActor @Sendable (URL) -> Void)?
    let onReply: (@MainActor (CommentItemBo) -> Void)?
    let onToggleReaction: (@MainActor (Int, Int?) -> Void)?
    let onShowReactionUsers: (@MainActor (Int, Int) -> Void)?
    let webURL: ((CommentItemBo) -> URL?)?
    let surface: CommentSurface?
    let onModerate: (@MainActor (CommentFloorModerationAction) -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let projection = CommentFloorRepliesPresentation(
            replies: replies,
            userExpandedOverride: expansionStore.replyExpansionOverride(anchorId: anchorId),
            highlightedPostId: highlightedPostId
        )

        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(projection.visibleReplies.enumerated()), id: \.element.id) { index, reply in
                let replyOwnActions = ownFloorActions?(reply, 0, false) ?? .none
                CommentFloorItemView(
                    item: reply,
                    contentKeyPrefix: "\(contentKeyPrefix)-reply",
                    subjectType: subjectType,
                    opCreatorId: opCreatorId,
                    opBadgeTitle: opBadgeTitle,
                    neverCollapseBody: false,
                    floorNumber: floorNumber,
                    replyIndex: index + 1,
                    isReply: true,
                    isHighlighted: highlightedPostId == reply.id,
                    publicRatingsEnabled: publicRatingsEnabled,
                    allowedReactions: allowedReactions,
                    isReactionDisabled: mutatingReactionIds.contains(reply.id),
                    isReplyDisabled: isReplyDisabled,
                    quoteTargetPostId: quoteTargets[reply.id],
                    onQuoteTap: onQuoteTap,
                    onQuoteTapWithOrigin: onQuoteTapWithOrigin,
                    ownActions: replyOwnActions,
                    onEditOwnPost: onEditOwnPost,
                    onDeleteOwnPost: onDeleteOwnPost,
                    pendingDeletePostId: pendingDeletePostId,
                    onConfirmDeleteOwnPost: onConfirmDeleteOwnPost,
                    onCancelDeleteOwnPost: onCancelDeleteOwnPost,
                    expansionStore: expansionStore,
                    container: container,
                    onOpenUser: onOpenUser,
                    onRoute: onRoute,
                    onOpenExternalURL: onOpenExternalURL,
                    onReply: onReply,
                    onToggleReaction: onToggleReaction,
                    onShowReactionUsers: onShowReactionUsers,
                    webURL: webURL?(reply),
                    surface: surface,
                    onModerate: onModerate
                )
                .id(reply.id)
            }

            if projection.canToggleExpansion {
                Button {
                    withAnimation(ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion)) {
                        expansionStore.setReplyExpansionOverride(!projection.isExpanded, anchorId: anchorId)
                    }
                } label: {
                    HStack(spacing: ChogumiSpacing.xxs) {
                        Text(verbatim: projection.toggleButtonTitle)
                            .font(ChogumiTypography.badge.monospacedDigit())
                        Image(systemName: projection.isExpanded ? "chevron.up" : "chevron.down")
                            .font(.system(.caption2, design: .default, weight: .semibold))
                            .accessibilityHidden(true)
                    }
                    .foregroundStyle(ChogumiColors.accent)
                    .padding(.vertical, ChogumiSpacing.xs)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.leading, CommentFloorMetrics.replyIndent)
        .overlay(alignment: .leading) {
            Capsule()
                .fill(ChogumiColors.strokeSubtle)
                .frame(width: CommentFloorMetrics.replyRailWidth)
                .padding(.vertical, CommentFloorMetrics.replyRailVerticalInset)
                .accessibilityHidden(true)
        }
        .padding(.leading, CommentFloorMetrics.horizontalPadding)
        .padding(.trailing, CommentFloorMetrics.horizontalPadding)
        .padding(.top, CommentFloorMetrics.replyThreadTopGap)
        .padding(.bottom, ChogumiSpacing.xs)
    }
}

// MARK: - 长按原生浮动浮层（顶部 2 行纯图形 Bangumi 表情网格 + 清晰操作列表）

private struct CommentFloorActionPopoverView: View {
    let item: CommentItemBo
    let allowedReactions: [Int]
    let isReactionDisabled: Bool
    let isReplyDisabled: Bool
    let onToggleReaction: (@MainActor (Int?) -> Void)?
    let onReply: (@MainActor () -> Void)?
    var onEdit: (@MainActor () -> Void)? = nil
    var onDelete: (@MainActor () -> Void)? = nil
    let onCopyBody: @MainActor () -> Void
    let onOpenProfile: @MainActor () -> Void
    let webURL: URL?
    let onOpenInBrowser: (@MainActor (URL) -> Void)?
    var onReport: (@MainActor () -> Void)? = nil
    var onBlock: (@MainActor () -> Void)? = nil

    var body: some View {
        let reactionRows = ReactionGridLayout.rows(for: allowedReactions)
        let showsReactionGrid = !reactionRows.isEmpty && onToggleReaction != nil
        let mySelectedValue = item.reactions.first(where: \.selected)?.value
        let popoverWidth = showsReactionGrid
            ? max(CommentFloorMetrics.popoverMinWidth, ReactionGridLayout.gridWidth(for: allowedReactions.count))
            : CommentFloorMetrics.popoverMinWidth

        VStack(alignment: .leading, spacing: 0) {
            if showsReactionGrid, let onToggleReaction {
                ChogumiReactionPickerGridView(
                    allowedReactions: allowedReactions,
                    selectedValue: mySelectedValue,
                    isDisabled: isReactionDisabled,
                    onSelect: onToggleReaction
                )

                Divider()
                    .overlay(ChogumiColors.strokeSubtle)
            }

            VStack(spacing: 0) {
                if let onReply {
                    popoverActionRow(
                        title: "回复",
                        systemImage: "arrowshape.turn.up.left",
                        isDisabled: isReplyDisabled,
                        action: onReply
                    )
                }

                if let onEdit {
                    popoverActionRow(
                        title: "编辑回复",
                        systemImage: "pencil",
                        isDisabled: false,
                        action: onEdit
                    )
                }

                popoverActionRow(
                    title: "复制正文",
                    systemImage: "doc.on.doc",
                    isDisabled: false,
                    action: onCopyBody
                )

                popoverActionRow(
                    title: "查看主页",
                    systemImage: "person",
                    isDisabled: false,
                    action: onOpenProfile
                )

                if let webURL, let onOpenInBrowser {
                    popoverActionRow(
                        title: "在浏览器打开",
                        systemImage: "safari",
                        isDisabled: false,
                        action: {
                            onOpenInBrowser(webURL)
                        }
                    )
                }

                if let onDelete {
                    Divider()
                        .overlay(ChogumiColors.strokeSubtle)

                    popoverActionRow(
                        title: "删除回复",
                        systemImage: "trash",
                        isDisabled: false,
                        isDestructive: true,
                        action: onDelete
                    )
                }

                if onReport != nil || onBlock != nil {
                    Divider()
                        .overlay(ChogumiColors.strokeSubtle)

                    if let onReport {
                        popoverActionRow(
                            title: "举报发言",
                            systemImage: "flag",
                            isDisabled: false,
                            action: onReport
                        )
                    }

                    if let onBlock {
                        popoverActionRow(
                            title: "与对方绝交",
                            systemImage: "hand.raised.slash",
                            isDisabled: false,
                            isDestructive: true,
                            action: onBlock
                        )
                    }
                }
            }
            .padding(.vertical, ChogumiSpacing.xxs)
        }
        .frame(width: popoverWidth)
        .fixedSize(horizontal: true, vertical: true)
    }

    private func popoverActionRow(
        title: String,
        systemImage: String,
        isDisabled: Bool,
        isDestructive: Bool = false,
        action: @escaping @MainActor () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: ChogumiSpacing.sm) {
                Image(systemName: systemImage)
                    .font(ChogumiTypography.body)
                    .foregroundStyle(isDestructive ? ChogumiColors.danger : ChogumiColors.inkSecondary)
                    .frame(width: CommentFloorMetrics.popoverActionIconWidth)
                    .accessibilityHidden(true)

                Text(verbatim: title)
                    .font(ChogumiTypography.body)
                    .foregroundStyle(isDestructive ? ChogumiColors.danger : ChogumiColors.inkPrimary)
                    .lineLimit(1)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, ChogumiSpacing.md)
            .frame(minHeight: CommentFloorMetrics.popoverActionRowMinHeight)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .opacity(isDisabled ? ChogumiControlMetrics.disabledButtonOpacity : 1)
    }
}

// MARK: - 共享 2 行纯图形 Bangumi 贴贴网格（楼层长按浮层与动态贴贴共用唯一实现）

struct ChogumiReactionPickerGridView: View {
    let allowedReactions: [Int]
    let selectedValue: Int?
    let isDisabled: Bool
    let onSelect: @MainActor (Int?) -> Void

    var body: some View {
        let reactionRows = ReactionGridLayout.rows(for: allowedReactions)
        VStack(spacing: 0) {
            ForEach(Array(reactionRows.enumerated()), id: \.offset) { _, rowValues in
                HStack(spacing: 0) {
                    ForEach(rowValues, id: \.self) { candidate in
                        let isSelected = selectedValue == candidate
                        let shape = ChogumiCornerShape(radius: ChogumiRadius.md)

                        Button {
                            onSelect(isSelected ? nil : candidate)
                        } label: {
                            CommentSmileyGraphicView(
                                reactionValue: candidate,
                                size: ReactionGridLayout.smileySize
                            )
                            .frame(
                                width: ReactionGridLayout.cellSize,
                                height: ReactionGridLayout.cellSize
                            )
                            .background {
                                if isSelected {
                                    shape.fill(ChogumiColors.accentSoft)
                                }
                            }
                            .overlay {
                                if isSelected {
                                    shape.strokeBorder(
                                        ChogumiColors.accent.opacity(0.35),
                                        lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                                    )
                                }
                            }
                            .contentShape(shape)
                        }
                        .buttonStyle(.plain)
                        .disabled(isDisabled)
                        .accessibilityLabel(
                            Text(
                                verbatim: ReactionGridLayout.accessibilityLabel(
                                    for: candidate,
                                    selected: isSelected
                                )
                            )
                        )
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, ReactionGridLayout.horizontalPadding)
        .padding(.vertical, ChogumiSpacing.xs)
    }
}

// MARK: - Bangumi 原版贴贴表情图形渲染（唯一走 SmileyCatalog + CachedAsyncImage）

struct CommentSmileyGraphicView: View {
    private let code: String?
    private let fallback: String
    private let size: CGFloat

    init(reactionValue: Int, size: CGFloat) {
        code = SmileyCatalog.code(ofReaction: reactionValue)
        fallback = String(reactionValue)
        self.size = size
    }

    init(smiley: SmileyCatalog.Entry, size: CGFloat) {
        code = smiley.code
        fallback = smileyTextOf(smiley.code)
        self.size = size
    }

    @Environment(\.chogumiMediaURLResolver) private var mediaResolver

    var body: some View {
        if let code, let url = mediaResolver.smileyURL(code: code) {
            CachedAsyncImage(url: url, maxPixelSize: 64) { image in
                image
                    .resizable()
                    .scaledToFit()
            } placeholder: {
                Circle()
                    .fill(ChogumiColors.skeletonFill)
                    .frame(width: size * 0.72, height: size * 0.72)
            }
            .frame(width: size, height: size)
        } else {
            Text(verbatim: fallback)
                .font(ChogumiTypography.numericBadge)
                .foregroundStyle(ChogumiColors.inkSecondary)
                .frame(minWidth: size, minHeight: size)
        }
    }
}

// MARK: - Preview

#if DEBUG
#Preview("Unified Comment Floor & Visual Reaction Popover") {
    let container = AppContainer()
    let nowMillis = container.appTime.nowMillis

    let subjectComment = CommentItemBo(
        id: 8001,
        mainId: 400_602,
        relatedId: 0,
        creatorId: 101,
        creatorNickname: "辛美尔",
        creatorUsername: "himmel",
        creatorAvatar: nil,
        content: "平淡却极具穿透力的公路奇幻。[mask]第十话断头台阿乌拉的反转[/mask]与配乐配合太绝了。",
        createdAtMillis: nowMillis - 3 * 3_600_000,
        state: .normal,
        reactions: [
            CommentReactionBo(
                value: 0,
                others: [ReactionUserBo(id: 1, username: "a", nickname: "A"), ReactionUserBo(id: 2, username: "b", nickname: "B")],
                selected: true
            ),
            CommentReactionBo(
                value: 104,
                others: [ReactionUserBo(id: 3, username: "c", nickname: "C")],
                selected: false
            ),
        ],
        collection: CommentCollectionBo(type: .done, rate: 9)
    )

    let quietSubjectComment = CommentItemBo(
        id: 8002,
        mainId: 400_602,
        relatedId: 0,
        creatorId: 102,
        creatorNickname: "菲伦",
        creatorUsername: "fern",
        creatorAvatar: nil,
        content: "没有贴贴时底部完全零高度，绝不渲染默认笑脸按钮。",
        createdAtMillis: nowMillis - 86_400_000 * 2,
        state: .normal,
        reactions: [],
        collection: CommentCollectionBo(type: .doing, rate: 8)
    )

    let episodeThread = CommentThreadBo(
        anchor: CommentItemBo(
            id: 9001,
            mainId: 2019,
            relatedId: 0,
            creatorId: 201,
            creatorNickname: "芙莉莲",
            creatorUsername: "frieren",
            creatorAvatar: nil,
            content: "这一集最后的长镜头调度太细腻了，光影细节直接拉满。",
            createdAtMillis: nowMillis - 45 * 60_000,
            state: .normal,
            reactions: [
                CommentReactionBo(value: 79, others: [ReactionUserBo(id: 4, username: "d", nickname: "D")], selected: true),
                CommentReactionBo(value: 54, others: [ReactionUserBo(id: 5, username: "e", nickname: "E")], selected: false),
            ]
        ),
        replies: [
            CommentItemBo(
                id: 9002,
                mainId: 2019,
                relatedId: 9001,
                creatorId: 202,
                creatorNickname: "休塔尔克",
                creatorUsername: "stark",
                creatorAvatar: nil,
                content: "同感，ED 切入的时机刚好卡在呼吸停顿上。",
                createdAtMillis: nowMillis - 20 * 60_000,
                state: .normal
            ),
            CommentItemBo(
                id: 9003,
                mainId: 2019,
                relatedId: 9001,
                creatorId: 201,
                creatorNickname: "芙莉莲",
                creatorUsername: "frieren",
                creatorAvatar: nil,
                content: "[quote][b]休塔尔克[/b] 说: 同感，ED 切入的时机刚好卡在呼吸停顿上。[/quote]\n而且背景音还留了一段风声。",
                createdAtMillis: nowMillis - 12 * 60_000,
                state: .normal
            ),
            CommentItemBo(
                id: 9004,
                mainId: 2019,
                relatedId: 9001,
                creatorId: 203,
                creatorNickname: "赞因",
                creatorUsername: "sein",
                creatorAvatar: nil,
                content: "第 3 条折叠回复，点展开其余 1 条回复可见。",
                createdAtMillis: nowMillis - 5 * 60_000,
                state: .normal
            ),
        ]
    )

    return ScrollView {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: "作品吐槽（状态紧跟昵称 + 底部日期 + 右上角星级）")
                .font(ChogumiTypography.meta)
                .foregroundStyle(ChogumiColors.inkSecondary)
                .padding(.horizontal, ChogumiSpacing.md)
                .padding(.top, ChogumiSpacing.md)
                .padding(.bottom, ChogumiSpacing.xs)

            ChogumiCommentFloorView(
                item: subjectComment,
                contentKeyPrefix: "preview-subject",
                subjectType: .anime,
                publicRatingsEnabled: true,
                allowedReactions: subjectCollectReactions,
                container: container,
                onOpenUser: { _ in },
                onRoute: { _ in },
                onToggleReaction: { _, _ in }
            )

            ChogumiCommentFloorDivider()

            ChogumiCommentFloorView(
                item: quietSubjectComment,
                contentKeyPrefix: "preview-subject",
                subjectType: .anime,
                publicRatingsEnabled: true,
                allowedReactions: subjectCollectReactions,
                container: container,
                onOpenUser: { _ in },
                onRoute: { _ in },
                onToggleReaction: { _, _ in }
            )

            ChogumiCommentFloorDivider()

            Text(verbatim: "单集讨论（#1 楼层 + 楼主 + 楼中楼竖轨）")
                .font(ChogumiTypography.meta)
                .foregroundStyle(ChogumiColors.inkSecondary)
                .padding(.horizontal, ChogumiSpacing.md)
                .padding(.top, ChogumiSpacing.lg)
                .padding(.bottom, ChogumiSpacing.xs)

            ChogumiCommentFloorView(
                thread: episodeThread,
                contentKeyPrefix: "preview-ep",
                opCreatorId: 201,
                floorNumber: 1,
                allowedReactions: commonReactions,
                container: container,
                onOpenUser: { _ in },
                onRoute: { _ in },
                onReply: { _ in },
                onToggleReaction: { _, _ in },
                webURL: { item in
                    BgmWeb.floorURL(surface: .episode(episodeId: 2019), postId: item.id, isPost: false)
                        .flatMap(URL.init(string:))
                }
            )

            ChogumiCommentFloorDivider()

            Text(verbatim: "长按浮层示意（6×2 图形贴贴网格 + 清晰动作列表）")
                .font(ChogumiTypography.meta)
                .foregroundStyle(ChogumiColors.inkSecondary)
                .padding(.horizontal, ChogumiSpacing.md)
                .padding(.top, ChogumiSpacing.lg)
                .padding(.bottom, ChogumiSpacing.xs)

            CommentFloorActionPopoverView(
                item: episodeThread.anchor,
                allowedReactions: commonReactions,
                isReactionDisabled: false,
                isReplyDisabled: false,
                onToggleReaction: { _ in },
                onReply: {},
                onCopyBody: {},
                onOpenProfile: {},
                webURL: URL(string: BgmWeb.episodeURL(id: 2019)),
                onOpenInBrowser: { _ in }
            )
            .background(ChogumiColors.elevated, in: ChogumiCornerShape(radius: ChogumiRadius.lg))
            .overlay {
                ChogumiCornerShape(radius: ChogumiRadius.lg)
                    .strokeBorder(ChogumiColors.strokeSubtle, lineWidth: ChogumiControlMetrics.strokeHairlineWidth)
            }
            .padding(.horizontal, ChogumiSpacing.md)
            .padding(.bottom, ChogumiSpacing.xl)
        }
    }
    .chogumiCanvasBackground()
    .environment(\.chogumiImageProvider, container.imageDataProvider)
    .environment(\.chogumiMediaURLResolver, container.mediaURLResolver)
}
#endif
