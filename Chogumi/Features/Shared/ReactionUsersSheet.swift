import ChogumiModel
import ChogumiNetwork
import ChogumiUI
import SwiftUI

/// 评论、动态与聊天室共用同一份贴贴名单。筛选键保留原始值，未知表情仍可查看成员。
struct ReactionUsersSheet: View {
    struct Filter: Identifiable {
        let id: String
        let value: Int?
        let count: Int

        init(_ reaction: CommentReactionBo) {
            id = String(reaction.value)
            value = reaction.value
            count = reaction.count
        }

        init(_ group: DollarsReactionGroup) {
            id = group.id
            value = group.value
            count = group.members.count
        }

        @ViewBuilder var graphic: some View {
            if let value {
                CommentSmileyGraphicView(reactionValue: value, size: CommentFloorMetrics.reactionChipSmileySize)
            } else if let code = SmileyCatalog.detect(id), let smiley = SmileyCatalog.entry(of: code) {
                CommentSmileyGraphicView(smiley: smiley, size: CommentFloorMetrics.reactionChipSmileySize)
            } else {
                Text(verbatim: id).lineLimit(1)
            }
        }

        func label(selected: Bool) -> String {
            if let value { return ReactionGridLayout.accessibilityLabel(for: value, selected: selected, count: count) }
            return "\(id)，\(count) 人"
        }
    }

    let filters: [Filter]
    let selectedID: String
    let members: [ReactionUsersMemberItem]
    let contentKey: String
    let container: AppContainer
    let onSelectReaction: @MainActor (Filter) -> Void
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

        NavigationStack {
            VStack(spacing: 0) {
                filterBar
                    .padding(.vertical, ChogumiSpacing.xs)

                ChogumiCommentFloorDivider(horizontalInset: 0)

                ZStack {
                    membersGrid(
                        columnCount: columnCount,
                        avatarSize: avatarSize
                    )
                    .id("\(contentKey)-\(selectedID)")
                    .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .animation(
                    ChogumiMotion.resolved(ChogumiMotion.stageCrossfade, reducedMotion: reduceMotion),
                    value: selectedID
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
            .sensoryFeedback(.selection, trigger: selectedID)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .environment(\.chogumiImageProvider, container.imageDataProvider)
        .environment(\.chogumiMediaURLResolver, container.mediaURLResolver)
        .preferredColorScheme(container.preferredColorScheme)
        .tint(ChogumiColors.accent)
    }

    private var filterBar: some View {
        ScrollView(.horizontal) {
            HStack(spacing: ChogumiSpacing.xs) {
                ForEach(filters) { reaction in
                    let isSelected = reaction.id == selectedID
                    Button {
                        onSelectReaction(reaction)
                    } label: {
                        HStack(spacing: CommentFloorMetrics.reactionChipGap) {
                            reaction.graphic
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
                    .accessibilityLabel(Text(verbatim: reaction.label(selected: isSelected)))
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(.horizontal, ChogumiSpacing.md)
            .animation(
                ChogumiMotion.resolved(ChogumiMotion.indicatorSpring, reducedMotion: reduceMotion),
                value: selectedID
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
                ForEach(members) { member in
                    let avatarURL = member.avatarURL ?? BgmWeb.userAvatarURL(username: member.username)?.absoluteString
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
                        filters: currentActive.projection.activeReactions.map(ReactionUsersSheet.Filter.init),
                        selectedID: String(currentActive.projection.selectedReaction.value),
                        members: currentActive.projection.members,
                        contentKey: currentActive.contentKey,
                        container: container,
                        onSelectReaction: { filter in
                            if let value = filter.value { state.select(value: value) }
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
