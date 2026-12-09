import ChogumiModel
import ChogumiNetwork
import ChogumiUI
import SwiftUI

// MARK: - 共享「贴贴」人员名单抽屉（评论楼层、贴贴投票与动态本体共用唯一实现）

/// 全应用唯一的「贴贴」名单抽屉（对齐安卓 `ReactionUsersSheet` 与 iOS `SubjectCollectorsSheet` 工艺标准）：
/// - 顶部横向表情胶囊筛选条（Bangumi 原版表情图 + 等宽数字人数），点按切换表情并自动回到网格顶部；
/// - 当前登录用户若已贴该表情，「我」排在第一格，后续为其余贴贴成员，点击任意成员直达个人主页；
/// - 数据 100% 源自楼层/动态已有 `CommentReactionBo`，零额外网络请求；所有贴贴归零时自动收起。
struct ReactionUsersSheet: View {
    let projection: ReactionUsersSheetProjection
    let contentKey: String
    let container: AppContainer
    let onSelectReaction: @MainActor (Int) -> Void
    let onDismiss: @MainActor () -> Void
    let onOpenUser: @MainActor (String) -> Void

    @State private var gridAvailableWidth: CGFloat = ChogumiPersonGridMetrics.defaultViewportWidth
    @Namespace private var filterPillNamespace
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let memberGridFeatures = AppFeatures(
        community: true,
        publicRatings: false,
        coverScores: false,
        friendMarks: false
    )

    var body: some View {
        let columnCount = ChogumiPersonGridLayout.columnCount(
            forAvailableWidth: gridAvailableWidth,
            isAccessibilitySize: dynamicTypeSize.isAccessibilitySize
        )
        let avatarSize = ChogumiPersonGridLayout.avatarDiameter(forColumnCount: columnCount)
        let selectedValue = projection.selectedReaction.value

        NavigationStack {
            VStack(spacing: 0) {
                filterBar(selectedValue: selectedValue)
                    .padding(.vertical, ChogumiSpacing.xs)

                ChogumiCommentFloorDivider(horizontalInset: 0)

                ZStack {
                    membersGrid(
                        columnCount: columnCount,
                        avatarSize: avatarSize
                    )
                    .id("\(contentKey)-\(String(selectedValue))")
                    .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .animation(
                    ChogumiMotion.resolved(ChogumiMotion.stageCrossfade, reducedMotion: reduceMotion),
                    value: selectedValue
                )
            }
            .chogumiCanvasBackground()
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { newWidth in
                if newWidth > 0 {
                    gridAvailableWidth = newWidth
                }
            }
            .navigationTitle(Text(verbatim: ReactionUsersSheetProjection.sheetTitle))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        dismiss()
                        onDismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel(Text(verbatim: "关闭"))
                }
            }
            .sensoryFeedback(.selection, trigger: selectedValue)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .environment(\.chogumiImageProvider, container.imageDataProvider)
        .environment(\.chogumiMediaURLResolver, container.mediaURLResolver)
        .preferredColorScheme(container.preferredColorScheme)
        .tint(ChogumiColors.accent)
    }

    private func filterBar(selectedValue: Int) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: ChogumiSpacing.xs) {
                ForEach(projection.activeReactions, id: \.value) { reaction in
                    let isSelected = reaction.value == selectedValue
                    Button {
                        onSelectReaction(reaction.value)
                    } label: {
                        HStack(spacing: CommentFloorMetrics.reactionChipGap) {
                            CommentSmileyGraphicView(
                                reactionValue: reaction.value,
                                size: CommentFloorMetrics.reactionChipSmileySize
                            )

                            Text(verbatim: String(reaction.count))
                                .font(ChogumiTypography.reactionCount)
                                .foregroundStyle(
                                    isSelected ? ChogumiColors.accent : ChogumiColors.inkSecondary
                                )
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .padding(.horizontal, ChogumiSpacing.sm)
                        .frame(minHeight: ChogumiControlMetrics.secondaryButtonMinHeight)
                        .background {
                            if isSelected {
                                if !reduceMotion {
                                    activeFilterCapsule
                                        .matchedGeometryEffect(
                                            id: "reaction-users-active-filter-pill",
                                            in: filterPillNamespace
                                        )
                                } else {
                                    activeFilterCapsule
                                }
                            } else {
                                Capsule()
                                    .fill(ChogumiColors.surface)
                                    .overlay {
                                        Capsule()
                                            .strokeBorder(
                                                ChogumiColors.strokeSubtle,
                                                lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                                            )
                                    }
                            }
                        }
                        .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .zIndex(isSelected ? 1 : 0)
                    .accessibilityLabel(
                        Text(
                            verbatim: ReactionGridLayout.accessibilityLabel(
                                for: reaction.value,
                                selected: isSelected,
                                count: reaction.count
                            )
                        )
                    )
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(.horizontal, ChogumiSpacing.md)
            .animation(
                ChogumiMotion.resolved(ChogumiMotion.indicatorSpring, reducedMotion: reduceMotion),
                value: selectedValue
            )
        }
        .scrollIndicators(.hidden)
    }

    private var activeFilterCapsule: some View {
        Capsule()
            .fill(ChogumiColors.accentSoft)
            .overlay {
                Capsule()
                    .strokeBorder(
                        ChogumiColors.accent.opacity(0.45),
                        lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                    )
            }
    }

    private func membersGrid(columnCount: Int, avatarSize: CGFloat) -> some View {
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: ChogumiPersonGridMetrics.horizontalSpacing, alignment: .top),
            count: columnCount
        )

        return ScrollView(.vertical) {
            LazyVGrid(columns: columns, spacing: ChogumiPersonGridMetrics.verticalSpacing) {
                ForEach(projection.members) { member in
                    let avatarURL = BgmWeb.userAvatarURL(username: member.username)?.absoluteString
                    ChogumiPersonGridItem(
                        avatarURL: avatarURL,
                        displayName: member.displayName,
                        seed: member.seed,
                        avatarSize: avatarSize,
                        features: Self.memberGridFeatures
                    ) {
                        dismiss()
                        onOpenUser(member.userKey)
                    }
                }
            }
            .padding(.horizontal, ChogumiSpacing.md)
            .padding(.top, ChogumiSpacing.md)
            .padding(.bottom, ChogumiSpacing.xxl)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .chogumiCanvasBackground()
    }
}

// MARK: - 屏幕级挂载修饰符（脱离懒加载列表生命周期统一承载贴贴人员抽屉）

private struct CommentReactionUsersHostModifier: ViewModifier {
    @Bindable var state: ReactionUsersState
    let threads: [CommentThreadBo]
    let timelineId: Int64?
    let timelineReactions: [CommentReactionBo]
    let container: AppContainer
    let onOpenUser: @MainActor (String) -> Void

    @Namespace private var reactionZoomNamespace

    private var signedInAccount: SignedInAccount? {
        if case .authenticated(let account) = container.sessionState {
            return account
        }
        return nil
    }

    private var resolvedTargetReactions: (contentKey: String, reactions: [CommentReactionBo])? {
        guard let selection = state.selection else { return nil }
        switch selection.target {
        case .comment(let id):
            guard let item = ReactionUsersSheetProjection.findCommentItem(in: threads, id: id) else {
                return nil
            }
            return ("c-\(String(id))", item.reactions)
        case .timeline(let id):
            guard timelineId == id else { return nil }
            return ("tl-\(String(id))", timelineReactions)
        }
    }

    private var activeProjection: (
        selection: ReactionUsersSelection,
        contentKey: String,
        projection: ReactionUsersSheetProjection
    )? {
        guard let selection = state.selection,
              let target = resolvedTargetReactions,
              let projection = ReactionUsersSheetProjection.resolve(
                  reactions: target.reactions,
                  requestedValue: selection.reactionValue,
                  signedInAccount: signedInAccount
              ) else {
            return nil
        }
        return (selection, target.contentKey, projection)
    }

    func body(content: Content) -> some View {
        let currentResolved = resolvedTargetReactions
        let currentActive = activeProjection
        let zoomContext = ChogumiReactionUsersZoomContext(
            namespace: reactionZoomNamespace,
            recordTriggerAnchor: { [state] anchor in
                state.recordPendingZoomAnchor(anchor)
            }
        )
        let isSheetPresented = Binding<Bool>(
            get: { currentActive != nil },
            set: { presented in
                if !presented {
                    state.close()
                }
            }
        )

        content
            .environment(\.chogumiReactionUsersZoomContext, zoomContext)
            .onChange(of: currentResolved != nil && currentActive == nil) { _, becameEmpty in
                if becameEmpty {
                    state.close()
                }
            }
            .sheet(isPresented: isSheetPresented) {
                if let currentActive {
                    let zoomSourceID = currentActive.projection.resolvedZoomSourceID(
                        for: currentActive.selection
                    )
                    ReactionUsersSheet(
                        projection: currentActive.projection,
                        contentKey: currentActive.contentKey,
                        container: container,
                        onSelectReaction: { value in
                            state.select(value: value)
                        },
                        onDismiss: {
                            state.close()
                        },
                        onOpenUser: { userKey in
                            state.close()
                            onOpenUser(userKey)
                        }
                    )
                    .chogumiAnchoredSheetTransition(
                        sourceID: zoomSourceID,
                        in: reactionZoomNamespace
                    )
                }
            }
    }
}

extension View {
    /// 在屏幕或详情面板根层级挂载共享「贴贴」人员名单抽屉。
    func commentReactionUsersHost(
        state: ReactionUsersState,
        threads: [CommentThreadBo],
        timelineId: Int64? = nil,
        timelineReactions: [CommentReactionBo] = [],
        container: AppContainer,
        onOpenUser: @escaping @MainActor (String) -> Void
    ) -> some View {
        modifier(
            CommentReactionUsersHostModifier(
                state: state,
                threads: threads,
                timelineId: timelineId,
                timelineReactions: timelineReactions,
                container: container,
                onOpenUser: onOpenUser
            )
        )
    }
}
