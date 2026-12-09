import ChogumiModel
import SwiftUI

// MARK: - 贴贴投票独立模组（以 BBCodeBlockPlugin 接入 BBCodeView，不侵入核心渲染器）

/// 贴贴投票块级插件：绑定单层楼的允许贴贴表、当前贴贴数据与投票回调，
/// 将符合 `/dev/app/3792` 约定格式的 `[list]` 认领为交互式 `ChogumiReactionPollCard`。
public struct ReactionPollBBCodePlugin: BBCodeBlockPlugin {
    public let palette: [Int]
    public let reactions: [CommentReactionBo]
    public let markerURL: String
    public let isDisabled: Bool
    public let zoomTarget: ReactionUsersTarget?
    public let onVote: (@MainActor @Sendable (Int?) -> Void)?
    public let onShowVoters: (@MainActor @Sendable (Int) -> Void)?

    public init(
        palette: [Int],
        reactions: [CommentReactionBo],
        markerURL: String,
        isDisabled: Bool = false,
        zoomTarget: ReactionUsersTarget? = nil,
        onVote: (@MainActor @Sendable (Int?) -> Void)? = nil,
        onShowVoters: (@MainActor @Sendable (Int) -> Void)? = nil
    ) {
        self.palette = palette
        self.reactions = reactions
        self.markerURL = markerURL
        self.isDisabled = isDisabled
        self.zoomTarget = zoomTarget
        self.onVote = onVote
        self.onShowVoters = onShowVoters
    }

    public func claim(listItems: [[BBCodeNode]]) -> BBCodePluginBlock? {
        guard let poll = ReactionPoll.parse(
            listItems: listItems,
            palette: palette,
            markerURL: markerURL
        ) else {
            return nil
        }
        let tally = poll.tally(from: reactions)
        let blockId = Self.stableIdentity(
            poll: poll,
            tally: tally,
            isDisabled: isDisabled,
            isInteractive: onVote != nil
        )
        let voteCallback = onVote
        let votersCallback = onShowVoters
        let disabled = isDisabled
        let resolvedZoomTarget = zoomTarget
        return BBCodePluginBlock(id: blockId) {
            ChogumiReactionPollCard(
                poll: poll,
                tally: tally,
                isDisabled: disabled,
                zoomTarget: resolvedZoomTarget,
                onVote: voteCallback,
                onShowVoters: votersCallback
            )
        }
    }

    private static func stableIdentity(
        poll: ReactionPoll,
        tally: ReactionPollTally,
        isDisabled: Bool,
        isInteractive: Bool
    ) -> String {
        let optionSummary = poll.options.enumerated().map { idx, opt in
            "\(opt.reaction.map(String.init) ?? "n"):\(opt.smiley ?? ""):\(opt.label):\(opt.votable ? 1 : 0):\(tally.counts[idx])"
        }.joined(separator: "|")
        return "reaction-poll|\(poll.question ?? "")|\(tally.mine.map(String.init) ?? "none")|\(isDisabled ? 1 : 0)|\(isInteractive ? 1 : 0)|\(optionSummary)"
    }
}

// MARK: - 贴贴投票共享几何常量

public enum ReactionPollLayoutMetrics {
    public nonisolated static let cardPadding: CGFloat = ChogumiSpacing.md
    public nonisolated static let cardCornerRadius: CGFloat = ChogumiRadius.lg
    public nonisolated static let cardItemSpacing: CGFloat = ChogumiSpacing.xs
    public nonisolated static let headerIconSide: CGFloat = 36
    public nonisolated static let optionMinHeight: CGFloat = 48
    public nonisolated static let optionCornerRadius: CGFloat = ChogumiRadius.md
    public nonisolated static let optionHorizontalPadding: CGFloat = ChogumiSpacing.sm
    public nonisolated static let optionVerticalPadding: CGFloat = ChogumiSpacing.xs
    public nonisolated static let smileyCellSide: CGFloat = 24
    public nonisolated static let smileyGlyphSide: CGFloat = 20
    public nonisolated static let selectedCheckSide: CGFloat = 13
    public nonisolated static let shareBarHeight: CGFloat = 5
    public nonisolated static let editorCardPadding: CGFloat = ChogumiSpacing.sm
    public nonisolated static let editorSmileyButtonSide: CGFloat = 40
    public nonisolated static let editorFieldMinHeight: CGFloat = 38
    public nonisolated static let editorActionIconSide: CGFloat = 36
}

// MARK: - 贴贴投票展示与交互卡（零高度跳动：未投 / 已投 / 切换结果恒定几何）

/// 阅读端与编辑器预览端共用的贴贴投票卡片。
public struct ChogumiReactionPollCard: View {
    public let poll: ReactionPoll
    public let tally: ReactionPollTally
    public var isDisabled: Bool
    public var zoomTarget: ReactionUsersTarget?
    public var onVote: (@MainActor @Sendable (Int?) -> Void)?
    public var onShowVoters: (@MainActor @Sendable (Int) -> Void)?

    private struct ResultsOverride: Equatable {
        let whenVoted: Bool
        let show: Bool
    }

    @State private var resultsOverride: ResultsOverride?
    @Environment(\.chogumiMediaURLResolver) private var mediaURLResolver
    @Environment(\.chogumiReactionUsersZoomContext) private var reactionZoomContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        poll: ReactionPoll,
        tally: ReactionPollTally,
        isDisabled: Bool = false,
        zoomTarget: ReactionUsersTarget? = nil,
        onVote: (@MainActor @Sendable (Int?) -> Void)? = nil,
        onShowVoters: (@MainActor @Sendable (Int) -> Void)? = nil
    ) {
        self.poll = poll
        self.tally = tally
        self.isDisabled = isDisabled
        self.zoomTarget = zoomTarget
        self.onVote = onVote
        self.onShowVoters = onShowVoters
    }

    private var hasVoted: Bool {
        tally.mine != nil
    }

    private var showResults: Bool {
        if let override = resultsOverride, override.whenVoted == hasVoted {
            return override.show
        }
        return hasVoted
    }

    public var body: some View {
        let cardShape = ChogumiCornerShape(radius: ReactionPollLayoutMetrics.cardCornerRadius)

        VStack(alignment: .leading, spacing: ReactionPollLayoutMetrics.cardItemSpacing) {
            HStack(alignment: .center, spacing: ChogumiSpacing.xs) {
                Button {
                    withAnimation(ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion)) {
                        resultsOverride = ResultsOverride(whenVoted: hasVoted, show: !showResults)
                    }
                } label: {
                    Image(systemName: showResults ? "chart.bar.fill" : "chart.bar")
                        .font(ChogumiTypography.body.weight(.semibold))
                        .foregroundStyle(showResults ? ChogumiColors.accent : ChogumiColors.inkSecondary)
                        .frame(
                            width: ReactionPollLayoutMetrics.headerIconSide,
                            height: ReactionPollLayoutMetrics.headerIconSide
                        )
                        .background(
                            showResults ? ChogumiColors.accentSoft : ChogumiColors.surface,
                            in: .circle
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: showResults ? "隐藏投票结果" : "查看投票结果"))

                Text(verbatim: poll.question ?? "贴贴投票")
                    .font(ChogumiTypography.cardTitle)
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            ForEach(Array(poll.options.enumerated()), id: \.offset) { index, option in
                let count = index < tally.counts.count ? tally.counts[index] : 0
                let isSelected = tally.isMine(option)
                let optionZoomAnchor: ReactionUsersZoomAnchor? = if let zoomTarget,
                                                                    let reaction = option.reaction {
                    ReactionUsersZoomAnchor(
                        target: zoomTarget,
                        reactionValue: reaction,
                        sourceKind: .pollOption(index: index)
                    )
                } else {
                    nil
                }
                let voteAction: (@MainActor () -> Void)? = if !isDisabled,
                                                               option.votable,
                                                               let reaction = option.reaction,
                                                               let onVote {
                    {
                        onVote(ReactionPoll.voteValue(for: reaction, currentMine: tally.mine))
                    }
                } else {
                    nil
                }
                let showVotersAction: (@MainActor () -> Void)? = if count > 0,
                                                                     let reaction = option.reaction,
                                                                     let onShowVoters {
                    {
                        if let optionZoomAnchor {
                            reactionZoomContext?.recordTriggerAnchor(optionZoomAnchor)
                        }
                        onShowVoters(reaction)
                    }
                } else {
                    nil
                }

                ReactionPollOptionRow(
                    option: option,
                    count: count,
                    total: tally.total,
                    isSelected: isSelected,
                    showResults: showResults,
                    mediaURLResolver: mediaURLResolver,
                    zoomSourceID: optionZoomAnchor?.sourceID,
                    zoomNamespace: reactionZoomContext?.namespace,
                    onTapVote: voteAction,
                    onShowVoters: showVotersAction
                )
            }

            Text(verbatim: "共 \(String(tally.total)) 人投票")
                .font(ChogumiTypography.meta.monospacedDigit())
                .foregroundStyle(ChogumiColors.inkTertiary)
                .contentTransition(.numericText(value: Double(tally.total)))
                .padding(.top, ChogumiSpacing.xxs)
        }
        .padding(ReactionPollLayoutMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardShape.fill(ChogumiColors.elevated))
        .overlay(
            cardShape.strokeBorder(
                ChogumiColors.strokeSubtle,
                lineWidth: ChogumiControlMetrics.strokeHairlineWidth
            )
        )
    }
}

private struct ReactionPollOptionRow: View {
    let option: ReactionPoll.Option
    let count: Int
    let total: Int
    let isSelected: Bool
    let showResults: Bool
    let mediaURLResolver: any MediaURLResolving
    var zoomSourceID: ChogumiTransitionSourceID? = nil
    var zoomNamespace: Namespace.ID? = nil
    let onTapVote: (@MainActor () -> Void)?
    let onShowVoters: (@MainActor () -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isPressed = false
    @State private var longPressHapticTrigger = 0

    private var share: Double {
        ReactionPoll.share(count: count, total: total)
    }

    private var percent: Int {
        Int((share * 100.0).rounded())
    }

    var body: some View {
        let shape = ChogumiCornerShape(radius: ReactionPollLayoutMetrics.optionCornerRadius)
        let rowContent = VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
            HStack(alignment: .center, spacing: ChogumiSpacing.xs) {
                ZStack(alignment: .bottomTrailing) {
                    if let code = option.smiley,
                       let normalized = SmileyCatalog.detectBare(code),
                       let url = mediaURLResolver.smileyURL(code: normalized) {
                        CachedAsyncImage(url: url, maxPixelSize: 96) { image in
                            image
                                .resizable()
                                .interpolation(.none)
                                .scaledToFit()
                        } placeholder: {
                            Color.clear
                        }
                        .frame(
                            width: ReactionPollLayoutMetrics.smileyGlyphSide,
                            height: ReactionPollLayoutMetrics.smileyGlyphSide
                        )
                    }

                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: ReactionPollLayoutMetrics.selectedCheckSide, weight: .semibold))
                            .foregroundStyle(ChogumiColors.accent)
                            .background(ChogumiColors.elevated, in: .circle)
                            .offset(x: 2, y: 2)
                            .accessibilityHidden(true)
                    }
                }
                .frame(
                    width: ReactionPollLayoutMetrics.smileyCellSide,
                    height: ReactionPollLayoutMetrics.smileyCellSide
                )

                Text(verbatim: option.label)
                    .font(ChogumiTypography.body)
                    .foregroundStyle(isSelected ? ChogumiColors.inkPrimary : ChogumiColors.inkPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)

                // 按最宽「100%」恒定占位，确保切换结果态时文字折行与行高零跳动。
                ZStack(alignment: .trailing) {
                    Text(verbatim: "100%")
                        .font(ChogumiTypography.meta.weight(.semibold).monospacedDigit())
                        .opacity(0)
                        .accessibilityHidden(true)

                    if showResults {
                        Text(verbatim: "\(String(percent))%")
                            .font(ChogumiTypography.meta.weight(.semibold).monospacedDigit())
                            .foregroundStyle(isSelected ? ChogumiColors.accent : ChogumiColors.inkSecondary)
                            .contentTransition(.numericText(value: Double(percent)))
                    }
                }
            }

            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(showResults ? ChogumiColors.surfaceRaised : Color.clear)

                    if showResults {
                        Capsule()
                            .fill(isSelected ? ChogumiColors.accent : ChogumiColors.inkTertiary)
                            .frame(width: max(0, proxy.size.width * share))
                            .animation(
                                ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion),
                                value: share
                            )
                    }
                }
            }
            .frame(height: ReactionPollLayoutMetrics.shareBarHeight)
        }
        .padding(.horizontal, ReactionPollLayoutMetrics.optionHorizontalPadding)
        .padding(.vertical, ReactionPollLayoutMetrics.optionVerticalPadding)
        .frame(minHeight: ReactionPollLayoutMetrics.optionMinHeight, alignment: .center)
        .background(shape.fill(isSelected ? ChogumiColors.accentSoft : ChogumiColors.surface))
        .overlay {
            if isSelected {
                shape.strokeBorder(
                    ChogumiColors.accent.opacity(0.42),
                    lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                )
            }
        }
        .contentShape(shape)

        let primaryTapAction = onTapVote ?? onShowVoters
        let showVotersAction = onShowVoters
        let longPressAction: (@MainActor () -> Void)? = if let showVotersAction {
            {
                longPressHapticTrigger += 1
                showVotersAction()
            }
        } else {
            nil
        }
        let hasInteraction = primaryTapAction != nil || showVotersAction != nil

        var traits: AccessibilityTraits = []
        if hasInteraction {
            _ = traits.insert(.isButton)
        }
        if isSelected {
            _ = traits.insert(.isSelected)
        }

        return rowContent
            .opacity(isPressed ? ChogumiControlMetrics.pressedButtonOpacity : 1.0)
            .overlay {
                if hasInteraction {
                    #if canImport(UIKit)
                    ChogumiReactionTouchOverlay(
                        onTap: primaryTapAction,
                        onLongPress: longPressAction,
                        onPressingChanged: { pressing in
                            isPressed = pressing
                        }
                    )
                    #else
                    Color.clear
                        .contentShape(shape)
                        .onTapGesture {
                            primaryTapAction?()
                        }
                    #endif
                }
            }
            .sensoryFeedback(.selection, trigger: longPressHapticTrigger)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(traits)
            .modifier(
                ReactionPollOptionAccessibilityActionsModifier(
                    primaryTapAction: primaryTapAction,
                    showVotersAction: onShowVoters
                )
            )
            .chogumiZoomSource(
                id: zoomSourceID,
                in: zoomNamespace,
                cornerRadius: ReactionPollLayoutMetrics.optionCornerRadius
            )
    }
}

private struct ReactionPollOptionAccessibilityActionsModifier: ViewModifier {
    let primaryTapAction: (@MainActor () -> Void)?
    let showVotersAction: (@MainActor () -> Void)?

    func body(content: Content) -> some View {
        if let primaryTapAction, let showVotersAction {
            content
                .accessibilityAction {
                    primaryTapAction()
                }
                .accessibilityAction(named: Text(verbatim: ReactionUsersSheetProjection.openAccessibilityActionName)) {
                    showVotersAction()
                }
        } else if let primaryTapAction {
            content
                .accessibilityAction {
                    primaryTapAction()
                }
        } else if let showVotersAction {
            content
                .accessibilityAction(named: Text(verbatim: ReactionUsersSheetProjection.openAccessibilityActionName)) {
                    showVotersAction()
                }
        } else {
            content
        }
    }
}

// MARK: - 贴贴投票编辑器卡片（独立模组，嵌入统一编辑器使用）

/// 编辑器内嵌的贴贴投票卡片：支持填写可选问题、切换每个选项对应的贴贴表情（已占用项置灰不可重选）、增删选项与整卡移除。
public struct ChogumiReactionPollEditor: View {
    @Binding public var draft: ReactionPollDraft
    public let palette: [Int]
    public var isEnabled: Bool
    public let onRemovePoll: @MainActor () -> Void

    @Environment(\.chogumiMediaURLResolver) private var mediaURLResolver

    public init(
        draft: Binding<ReactionPollDraft>,
        palette: [Int],
        isEnabled: Bool,
        onRemovePoll: @escaping @MainActor () -> Void
    ) {
        self._draft = draft
        self.palette = palette
        self.isEnabled = isEnabled
        self.onRemovePoll = onRemovePoll
    }

    public var body: some View {
        let cardShape = ChogumiCornerShape(radius: ReactionPollLayoutMetrics.cardCornerRadius)
        let fieldShape = ChogumiCornerShape(radius: ChogumiRadius.sm)

        VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
            HStack(alignment: .center, spacing: ChogumiSpacing.xs) {
                Image(systemName: "chart.bar.fill")
                    .font(ChogumiTypography.body.weight(.semibold))
                    .foregroundStyle(ChogumiColors.accent)
                    .frame(
                        width: ReactionPollLayoutMetrics.headerIconSide,
                        height: ReactionPollLayoutMetrics.headerIconSide
                    )
                    .background(ChogumiColors.accentSoft, in: .circle)
                    .accessibilityHidden(true)

                TextField(
                    "",
                    text: $draft.question,
                    prompt: Text(verbatim: "投票问题（选填）").foregroundStyle(ChogumiColors.inkTertiary)
                )
                .font(ChogumiTypography.body)
                .foregroundStyle(ChogumiColors.inkPrimary)
                .disabled(!isEnabled)
                .padding(.horizontal, ChogumiSpacing.sm)
                .frame(minHeight: ReactionPollLayoutMetrics.editorFieldMinHeight)
                .background(fieldShape.fill(ChogumiColors.surface))

                Button(action: onRemovePoll) {
                    Image(systemName: "xmark")
                        .font(ChogumiTypography.meta.weight(.semibold))
                        .foregroundStyle(ChogumiColors.inkSecondary)
                        .frame(
                            width: ReactionPollLayoutMetrics.editorActionIconSide,
                            height: ReactionPollLayoutMetrics.editorActionIconSide
                        )
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .disabled(!isEnabled)
                .accessibilityLabel(Text(verbatim: "移除投票"))
            }

            ForEach(Array(draft.options.enumerated()), id: \.element.id) { index, option in
                let takenReactions = Set(draft.options.map(\.reaction)).subtracting([option.reaction])
                ReactionPollOptionEditorRow(
                    number: index + 1,
                    option: Binding(
                        get: {
                            index < draft.options.count ? draft.options[index] : option
                        },
                        set: { updated in
                            guard index < draft.options.count else { return }
                            draft.options[index] = updated
                        }
                    ),
                    palette: palette,
                    takenReactions: takenReactions,
                    canRemove: draft.options.count > ReactionPollSpec.minOptions,
                    isEnabled: isEnabled,
                    mediaURLResolver: mediaURLResolver,
                    onRemove: {
                        guard index < draft.options.count,
                              draft.options.count > ReactionPollSpec.minOptions else { return }
                        draft.options.remove(at: index)
                    }
                )
            }

            Button {
                draft = draft.addingOption(from: palette)
            } label: {
                SwiftUI.Label {
                    Text(verbatim: "添加选项")
                } icon: {
                    Image(systemName: "plus")
                }
                .font(ChogumiTypography.actionSecondary)
                .foregroundStyle(ChogumiColors.accent)
                .padding(.vertical, ChogumiSpacing.xxs)
                .padding(.horizontal, ChogumiSpacing.xs)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(!isEnabled || !draft.canAdd(in: palette))
        }
        .padding(ReactionPollLayoutMetrics.editorCardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardShape.fill(ChogumiColors.elevated))
        .overlay(
            cardShape.strokeBorder(
                ChogumiColors.strokeSubtle,
                lineWidth: ChogumiControlMetrics.strokeHairlineWidth
            )
        )
    }
}

private struct ReactionPollOptionEditorRow: View {
    let number: Int
    @Binding var option: ReactionPollDraft.Option
    let palette: [Int]
    let takenReactions: Set<Int>
    let canRemove: Bool
    let isEnabled: Bool
    let mediaURLResolver: any MediaURLResolving
    let onRemove: @MainActor () -> Void

    @State private var isPickerPresented = false

    var body: some View {
        let fieldShape = ChogumiCornerShape(radius: ChogumiRadius.sm)

        HStack(alignment: .center, spacing: ChogumiSpacing.xs) {
            Button {
                isPickerPresented = true
            } label: {
                ZStack {
                    if let code = SmileyCatalog.code(ofReaction: option.reaction),
                       let url = mediaURLResolver.smileyURL(code: code) {
                        CachedAsyncImage(url: url, maxPixelSize: 96) { image in
                            image
                                .resizable()
                                .interpolation(.none)
                                .scaledToFit()
                        } placeholder: {
                            Color.clear
                        }
                        .frame(
                            width: ReactionPollLayoutMetrics.smileyGlyphSide,
                            height: ReactionPollLayoutMetrics.smileyGlyphSide
                        )
                    } else {
                        Image(systemName: "face.smiling")
                            .font(ChogumiTypography.body)
                            .foregroundStyle(ChogumiColors.inkSecondary)
                    }
                }
                .frame(
                    width: ReactionPollLayoutMetrics.editorSmileyButtonSide,
                    height: ReactionPollLayoutMetrics.editorSmileyButtonSide
                )
                .background(fieldShape.fill(isPickerPresented ? ChogumiColors.accentSoft : ChogumiColors.surface))
                .overlay(
                    fieldShape.strokeBorder(
                        isPickerPresented ? ChogumiColors.accent.opacity(0.45) : ChogumiColors.strokeSubtle,
                        lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                    )
                )
            }
            .buttonStyle(.plain)
            .disabled(!isEnabled)
            .accessibilityLabel(Text(verbatim: "选项 \(String(number)) 贴贴表情"))
            .popover(isPresented: $isPickerPresented) {
                ReactionPollSmileyPopover(
                    palette: palette,
                    selected: option.reaction,
                    taken: takenReactions,
                    mediaURLResolver: mediaURLResolver
                ) { chosen in
                    option.reaction = chosen
                    isPickerPresented = false
                }
                .presentationCompactAdaptation(.popover)
            }

            TextField(
                "",
                text: $option.label,
                prompt: Text(verbatim: "选项 \(String(number))").foregroundStyle(ChogumiColors.inkTertiary)
            )
            .font(ChogumiTypography.body)
            .foregroundStyle(ChogumiColors.inkPrimary)
            .disabled(!isEnabled)
            .padding(.horizontal, ChogumiSpacing.sm)
            .frame(minHeight: ReactionPollLayoutMetrics.editorFieldMinHeight)
            .background(fieldShape.fill(ChogumiColors.surface))

            Button(action: onRemove) {
                Image(systemName: "minus.circle")
                    .font(ChogumiTypography.body)
                    .foregroundStyle(canRemove ? ChogumiColors.inkSecondary : ChogumiColors.inkTertiary)
                    .frame(
                        width: ReactionPollLayoutMetrics.editorActionIconSide,
                        height: ReactionPollLayoutMetrics.editorActionIconSide
                    )
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .disabled(!isEnabled || !canRemove)
            .opacity(canRemove ? 1.0 : ChogumiControlMetrics.disabledButtonOpacity)
            .accessibilityLabel(Text(verbatim: "删除选项 \(String(number))"))
        }
    }
}

private struct ReactionPollSmileyPopover: View {
    let palette: [Int]
    let selected: Int
    let taken: Set<Int>
    let mediaURLResolver: any MediaURLResolving
    let onSelect: @MainActor (Int) -> Void

    var body: some View {
        let rows = ReactionGridLayout.rows(for: palette)
        VStack(alignment: .center, spacing: ChogumiSpacing.xxs) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 0) {
                    ForEach(row, id: \.self) { value in
                        let isSelected = value == selected
                        let isTaken = taken.contains(value)
                        Button {
                            onSelect(value)
                        } label: {
                            ZStack {
                                if let code = SmileyCatalog.code(ofReaction: value),
                                   let url = mediaURLResolver.smileyURL(code: code) {
                                    CachedAsyncImage(url: url, maxPixelSize: 96) { image in
                                        image
                                            .resizable()
                                            .interpolation(.none)
                                            .scaledToFit()
                                    } placeholder: {
                                        Color.clear
                                    }
                                    .frame(
                                        width: ReactionGridLayout.smileySize,
                                        height: ReactionGridLayout.smileySize
                                    )
                                }
                            }
                            .frame(
                                width: ReactionGridLayout.cellSize,
                                height: ReactionGridLayout.cellSize
                            )
                            .background(isSelected ? ChogumiColors.accentSoft : Color.clear, in: .circle)
                            .opacity(isTaken ? 0.28 : 1.0)
                            .contentShape(.circle)
                        }
                        .buttonStyle(.plain)
                        .disabled(isTaken)
                        .accessibilityLabel(
                            Text(verbatim: ReactionGridLayout.accessibilityLabel(for: value, selected: isSelected))
                        )
                    }
                }
            }
        }
        .padding(.horizontal, ReactionGridLayout.horizontalPadding)
        .padding(.vertical, ChogumiSpacing.xs)
    }
}
