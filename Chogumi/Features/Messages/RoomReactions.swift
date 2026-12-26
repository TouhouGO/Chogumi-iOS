import ChogumiModel
import ChogumiUI
import SwiftUI

struct RoomReactionTarget: Identifiable {
    let id: String
    let code: String
    var source: ChogumiTransitionSourceID {
        .init(surface: "dollars", section: id, itemID: code)
    }
}

struct RoomReactions: View {
    let message: DollarsMessage
    let viewer: Int
    let namespace: Namespace.ID
    let react: @MainActor (String) -> Void
    let show: @MainActor (RoomReactionTarget) -> Void

    var body: some View {
        let groups = DollarsReactionGroup.groups(message.reactions, viewer: viewer)
        ViewThatFits(in: .horizontal) {
            chips(groups).fixedSize()
            ScrollView(.horizontal) { chips(groups) }.scrollIndicators(.hidden)
        }
    }

    private func chips(_ groups: [DollarsReactionGroup]) -> some View {
        HStack(spacing: ChogumiSpacing.xxs) {
            ForEach(groups) { group in
                let target = RoomReactionTarget(id: message.id, code: group.id)
                RoomReactionChip(group: group, mine: message.mine, tap: { react(group.id) }, show: { show(target) })
                    .chogumiZoomSource(id: target.source, in: namespace, cornerRadius: CommentFloorMetrics.reactionChipCornerRadius)
            }
        }
    }
}

private struct RoomReactionChip: View {
    let group: DollarsReactionGroup
    let mine: Bool
    let tap: @MainActor () -> Void
    let show: @MainActor () -> Void
    @State private var pressing = false
    @State private var opened = 0

    var body: some View {
        let filter = ReactionUsersSheet.Filter(group)
        let tint = mine ? ChogumiColors.onAccent : ChogumiColors.accent
        HStack(spacing: CommentFloorMetrics.reactionChipGap) {
            filter.graphic
            Text(group.members.count, format: .number)
                .font(ChogumiTypography.reactionCount)
                .contentTransition(.numericText(value: Double(group.members.count)))
        }
        .padding(.horizontal, CommentFloorMetrics.reactionChipHorizontalPadding)
        .frame(minHeight: CommentFloorMetrics.reactionChipMinHeight)
        .background(tint.opacity(group.selected ? 0.28 : 0.13), in: .capsule)
        .opacity(pressing ? ChogumiControlMetrics.pressedButtonOpacity : 1)
        .contentShape(.capsule)
        .overlay {
            ChogumiReactionTouchOverlay(
                onTap: tap, onLongPress: { opened += 1; show() },
                onPressingChanged: { pressing = $0 }
            )
        }
        .sensoryFeedback(.selection, trigger: opened)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: filter.label(selected: group.selected)))
        .accessibilityAddTraits(group.selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { tap() }
        .accessibilityAction(named: Text(verbatim: ReactionUsersSheetProjection.openAccessibilityActionName)) { show() }
    }
}

/// 选中的原码独立于触发点。刷新时保留当前分组，最后一位成员离开时关闭名单。
struct RoomReactionUsers: View {
    let target: RoomReactionTarget
    let model: DollarsViewModel
    let container: AppContainer
    let namespace: Namespace.ID
    let onOpenUser: @MainActor (String) -> Void
    @State private var code: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let row = model.rows.first { $0.id == target.id }
        let groups = DollarsReactionGroup.groups(row?.reactions ?? [:], viewer: model.viewer)
        if let current = groups.first(where: { $0.id == (code ?? target.code) }) ?? groups.first {
            ReactionUsersSheet(
                filters: groups.map(ReactionUsersSheet.Filter.init), selectedID: current.id, members: current.members,
                contentKey: target.id, container: container,
                onSelectReaction: { code = $0.id }, onDismiss: {}, onOpenUser: onOpenUser
            )
            .chogumiAnchoredSheetTransition(
                sourceID: groups.contains { $0.id == target.code } ? target.source : nil, in: namespace
            )
        } else {
            Color.clear.onAppear { dismiss() }
        }
    }
}
