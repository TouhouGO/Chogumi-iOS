import ChogumiModel
import SwiftUI

// MARK: - 进度推进胶囊

private enum ProgressPillMetrics {
    static let toWatchHorizontalPadding: CGFloat = ChogumiSpacing.sm
    static let compactHorizontalPadding: CGFloat = ChogumiSpacing.xs
    static let iconTextSpacing: CGFloat = ChogumiSpacing.xxs
    static let minimumScaleFactor: CGFloat = 0.82
    static let pendingDrainBarHeight: CGFloat = 2
    static let pendingBadgeMinWidth: CGFloat = 19
    static let pendingBadgeHeight: CGFloat = 15
    static let pendingBadgeHorizontalPadding: CGFloat = 4
    static let pendingBadgeOffsetX: CGFloat = 4
    static let pendingBadgeOffsetY: CGFloat = -9
    static let avatarOverlapRatio: CGFloat = 0.28
}

/// `ProgressActionPill` 的确定性状态投影结果，供视图渲染与单元测试共用唯一真源。
public struct ProgressActionPresentation: Sendable, Equatable, Hashable {
    public enum VisualTone: Sendable, Equatable, Hashable {
        case accentSoft
        case accentSolid
        case pendingAccent
        case waitingMuted
        case finishedPositive
    }

    public let isHidden: Bool
    public let isSkeleton: Bool
    public let isInteractive: Bool
    public let text: String?
    public let leadingSystemImage: String?
    public let pendingBadgeText: String?
    public let tone: VisualTone
    public let accessibilityLabel: String

    public init(
        isHidden: Bool,
        isSkeleton: Bool,
        isInteractive: Bool,
        text: String?,
        leadingSystemImage: String?,
        pendingBadgeText: String?,
        tone: VisualTone,
        accessibilityLabel: String
    ) {
        self.isHidden = isHidden
        self.isSkeleton = isSkeleton
        self.isInteractive = isInteractive
        self.text = text
        self.leadingSystemImage = leadingSystemImage
        self.pendingBadgeText = pendingBadgeText
        self.tone = tone
        self.accessibilityLabel = accessibilityLabel
    }
}

/// 全应用统一的进度推进动作胶囊：覆盖首页「待看」/「继续」、进度列表卡片与三列网格 `+1` 四种形态，
/// 统一接入 `EpButtonState`、`EpPendingVisual?` 与 `>= 44×44pt` 无障碍命中区。
public struct ProgressActionPill: View {
    public enum Variant: Sendable, Equatable, Hashable {
        /// 首页「待看」卡片左对齐胶囊：`+ 第 N 集` / `+ 话 N` / `3 天后` / `标为看过`。
        case toWatch
        /// 首页「继续」列表行紧凑胶囊：固定 `74×26pt` 视觉胶囊。
        case todayCompact
        /// 进度页列表卡片主动作胶囊：固定 `90×28pt` 视觉胶囊。
        case progressList
        /// 进度页三列网格紧凑 `+1` 胶囊：固定 `42×24pt` 视觉胶囊。
        case gridCompact
    }

    public let state: EpButtonState
    public let pending: EpPendingVisual?
    public let subjectType: SubjectType
    public let variant: Variant
    public let hitAlignment: Alignment?
    public let onAdvance: @MainActor () -> Void
    public let onMarkFinished: @MainActor () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        state: EpButtonState,
        pending: EpPendingVisual? = nil,
        subjectType: SubjectType,
        variant: Variant,
        hitAlignment: Alignment? = nil,
        onAdvance: @escaping @MainActor () -> Void,
        onMarkFinished: @escaping @MainActor () -> Void
    ) {
        self.state = state
        self.pending = pending
        self.subjectType = subjectType
        self.variant = variant
        self.hitAlignment = hitAlignment
        self.onAdvance = onAdvance
        self.onMarkFinished = onMarkFinished
    }

    /// 纯推导当前胶囊的展示文案、色阶、图标与读屏描述（全应用唯一映射）。
    public nonisolated static func presentation(
        for state: EpButtonState,
        pending: EpPendingVisual?,
        subjectType: SubjectType,
        variant: Variant
    ) -> ProgressActionPresentation {
        let pendingText: String? = if let pending, pending.showsIncrementBadge, pending.count > 0 {
            "+\(String(pending.count))"
        } else {
            nil
        }
        let pendingSuffix = pendingText.map { "，待提交 \($0)" } ?? ""

        switch state {
        case .empty:
            return ProgressActionPresentation(
                isHidden: true,
                isSkeleton: false,
                isInteractive: false,
                text: nil,
                leadingSystemImage: nil,
                pendingBadgeText: nil,
                tone: .accentSoft,
                accessibilityLabel: ""
            )

        case .loading:
            return ProgressActionPresentation(
                isHidden: false,
                isSkeleton: true,
                isInteractive: false,
                text: nil,
                leadingSystemImage: nil,
                pendingBadgeText: nil,
                tone: .waitingMuted,
                accessibilityLabel: "正在加载进度"
            )

        case .next(_, let position):
            let fullProgress = episodeProgressLabel(Double(position))
            let displayText: String = switch variant {
            case .toWatch:
                "+ \(fullProgress)"
            case .todayCompact:
                position >= 1000 ? "+ \(String(position)) 集" : "+ \(fullProgress)"
            case .progressList:
                "+ \(fullProgress)"
            case .gridCompact:
                pendingText ?? "+1"
            }
            let floatingBadge: String? = variant == .gridCompact ? nil : pendingText
            let baseTone: ProgressActionPresentation.VisualTone = variant == .progressList ? .accentSolid : .accentSoft
            return ProgressActionPresentation(
                isHidden: false,
                isSkeleton: false,
                isInteractive: true,
                text: displayText,
                leadingSystemImage: nil,
                pendingBadgeText: floatingBadge,
                tone: pendingText == nil ? baseTone : .pendingAccent,
                accessibilityLabel: "标记\(fullProgress)为已看\(pendingSuffix)"
            )

        case .bookNext(let current, let unit):
            let nextNumber = current + 1
            let fullProgress = bookProgressLabel(unit: unit, value: nextNumber)
            let displayText: String = switch variant {
            case .toWatch, .todayCompact, .progressList:
                "+ \(unit.displayLabel) \(String(nextNumber))"
            case .gridCompact:
                pendingText ?? "+1"
            }
            let floatingBadge: String? = variant == .gridCompact ? nil : pendingText
            let baseTone: ProgressActionPresentation.VisualTone = variant == .progressList ? .accentSolid : .accentSoft
            return ProgressActionPresentation(
                isHidden: false,
                isSkeleton: false,
                isInteractive: true,
                text: displayText,
                leadingSystemImage: nil,
                pendingBadgeText: floatingBadge,
                tone: pendingText == nil ? baseTone : .pendingAccent,
                accessibilityLabel: "标记\(fullProgress)为已读\(pendingSuffix)"
            )

        case .waiting(_, let daysUntil, let position, _):
            let offsetText = dayOffsetLabel(daysUntil: daysUntil)
            let fullWaitAccessibility = "\(episodeProgressLabel(Double(position)))尚未播出，\(offsetText)\(pendingSuffix)"
            if variant == .gridCompact {
                guard let pendingText else {
                    return ProgressActionPresentation(
                        isHidden: true,
                        isSkeleton: false,
                        isInteractive: false,
                        text: nil,
                        leadingSystemImage: nil,
                        pendingBadgeText: nil,
                        tone: .waitingMuted,
                        accessibilityLabel: ""
                    )
                }
                return ProgressActionPresentation(
                    isHidden: false,
                    isSkeleton: false,
                    isInteractive: false,
                    text: pendingText,
                    leadingSystemImage: "clock",
                    pendingBadgeText: nil,
                    tone: .pendingAccent,
                    accessibilityLabel: fullWaitAccessibility
                )
            }
            let iconName: String? = (variant == .toWatch || variant == .progressList) ? "clock" : nil
            return ProgressActionPresentation(
                isHidden: false,
                isSkeleton: false,
                isInteractive: false,
                text: offsetText,
                leadingSystemImage: iconName,
                pendingBadgeText: pendingText,
                tone: pendingText == nil ? .waitingMuted : .pendingAccent,
                accessibilityLabel: fullWaitAccessibility
            )

        case .finished:
            let fullDoneLabel = CollectionType.done.markDoneLabel(for: subjectType)
            let displayText: String? = switch variant {
            case .toWatch, .progressList:
                fullDoneLabel
            case .todayCompact:
                CollectionType.done.displayLabel(for: subjectType)
            case .gridCompact:
                pendingText
            }
            let floatingBadge: String? = variant == .gridCompact ? nil : pendingText
            let iconName: String? = (variant == .gridCompact || variant == .todayCompact) ? "checkmark" : nil
            return ProgressActionPresentation(
                isHidden: false,
                isSkeleton: false,
                isInteractive: true,
                text: displayText,
                leadingSystemImage: iconName,
                pendingBadgeText: floatingBadge,
                tone: pendingText == nil ? .finishedPositive : .pendingAccent,
                accessibilityLabel: "\(fullDoneLabel)\(pendingSuffix)"
            )
        }
    }

    public var body: some View {
        let model = Self.presentation(
            for: state,
            pending: pending,
            subjectType: subjectType,
            variant: variant
        )

        if !model.isHidden {
            if model.isSkeleton {
                ProgressPillSkeleton(variant: variant, alignment: resolvedHitAlignment)
            } else if model.isInteractive {
                Button(action: handleTap) {
                    ProgressPillChrome(
                        presentation: model,
                        pending: pending,
                        variant: variant,
                        reduceMotion: reduceMotion
                    )
                    .frame(
                        minWidth: ChogumiControlMetrics.circularIconSide,
                        minHeight: ChogumiControlMetrics.circularIconSide,
                        alignment: resolvedHitAlignment
                    )
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: model.accessibilityLabel))
            } else {
                ProgressPillChrome(
                    presentation: model,
                    pending: pending,
                    variant: variant,
                    reduceMotion: reduceMotion
                )
                .frame(
                    minWidth: ChogumiControlMetrics.circularIconSide,
                    minHeight: ChogumiControlMetrics.circularIconSide,
                    alignment: resolvedHitAlignment
                )
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: model.accessibilityLabel))
            }
        }
    }

    private var resolvedHitAlignment: Alignment {
        if let hitAlignment {
            return hitAlignment
        }
        return variant == .toWatch ? .leading : .trailing
    }

    private func handleTap() {
        if case .finished = state {
            // 连点防抖窗口尚未落定时不抢先标为看过，遵循与 Android EpButton 一致的收口语义。
            if pending == nil {
                onMarkFinished()
            } else {
                onAdvance()
            }
        } else {
            onAdvance()
        }
    }
}

private struct ProgressPillSkeleton: View {
    let variant: ProgressActionPill.Variant
    let alignment: Alignment

    var body: some View {
        Capsule()
            .fill(ChogumiColors.skeletonFill)
            .modifier(ProgressPillVisualFrame(variant: variant))
            .frame(
                minWidth: ChogumiControlMetrics.circularIconSide,
                minHeight: ChogumiControlMetrics.circularIconSide,
                alignment: alignment
            )
            .accessibilityHidden(true)
    }
}

private struct ProgressPillChrome: View {
    let presentation: ProgressActionPresentation
    let pending: EpPendingVisual?
    let variant: ProgressActionPill.Variant
    let reduceMotion: Bool

    var body: some View {
        let surfaceColors = resolvedColors

        HStack(spacing: ProgressPillMetrics.iconTextSpacing) {
            if let icon = presentation.leadingSystemImage {
                Image(systemName: icon)
                    .font(ChogumiTypography.actionCompact)
                    .accessibilityHidden(true)
            }
            if let text = presentation.text {
                Text(verbatim: text)
                    .font(ChogumiTypography.actionCompact)
                    .lineLimit(1)
                    .minimumScaleFactor(ProgressPillMetrics.minimumScaleFactor)
                    .contentTransition(reduceMotion ? .identity : .numericText())
            }
        }
        .foregroundStyle(surfaceColors.foreground)
        .padding(.horizontal, horizontalPadding)
        .modifier(ProgressPillVisualFrame(variant: variant))
        .overlay(alignment: .bottom) {
            if let pending, pending.showsIncrementBadge, pending.count > 0 {
                PendingCommitDrainBar(
                    commitAtNanos: pending.commitAtNanos,
                    tint: surfaceColors.foreground,
                    height: ProgressPillMetrics.pendingDrainBarHeight,
                    activeOpacity: 0.75,
                    reduceMotion: reduceMotion
                )
            }
        }
        .background(surfaceColors.background, in: .capsule)
        .overlay {
            if let border = surfaceColors.border {
                Capsule()
                    .strokeBorder(border, lineWidth: ChogumiControlMetrics.strokeBorderWidth)
            }
        }
        .clipShape(.capsule)
        .overlay(alignment: .topTrailing) {
            if let badgeText = presentation.pendingBadgeText {
                Text(verbatim: badgeText)
                    .font(ChogumiTypography.numericBadge)
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, ProgressPillMetrics.pendingBadgeHorizontalPadding)
                    .frame(
                        minWidth: ProgressPillMetrics.pendingBadgeMinWidth,
                        minHeight: ProgressPillMetrics.pendingBadgeHeight
                    )
                    .background(ChogumiColors.accent, in: .capsule)
                    .offset(
                        x: ProgressPillMetrics.pendingBadgeOffsetX,
                        y: ProgressPillMetrics.pendingBadgeOffsetY
                    )
                    .transition(reduceMotion ? .opacity : .scale.combined(with: .opacity))
            }
        }
        .animation(
            ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion),
            value: presentation.text
        )
        .animation(
            ChogumiMotion.resolved(ChogumiMotion.badgePop, reducedMotion: reduceMotion),
            value: presentation.pendingBadgeText
        )
    }

    private var horizontalPadding: CGFloat {
        switch variant {
        case .toWatch:
            ProgressPillMetrics.toWatchHorizontalPadding
        case .todayCompact, .progressList:
            ProgressPillMetrics.compactHorizontalPadding
        case .gridCompact:
            ChogumiSpacing.xxs
        }
    }

    private var resolvedColors: (background: Color, foreground: Color, border: Color?) {
        switch presentation.tone {
        case .accentSoft:
            (ChogumiColors.accentSoft, ChogumiColors.accent, nil)
        case .accentSolid:
            (ChogumiColors.accent, Color.white, nil)
        case .pendingAccent:
            (ChogumiColors.accentSoft, ChogumiColors.accent, ChogumiColors.accent)
        case .waitingMuted:
            (ChogumiColors.surface, ChogumiColors.inkSecondary, ChogumiColors.strokeSubtle)
        case .finishedPositive:
            (ChogumiColors.positive, Color.white, nil)
        }
    }
}

private struct ProgressPillVisualFrame: ViewModifier {
    let variant: ProgressActionPill.Variant

    func body(content: Content) -> some View {
        switch variant {
        case .toWatch:
            content.frame(height: ChogumiControlMetrics.toWatchActionPillHeight)
        case .todayCompact:
            content.frame(
                width: ChogumiControlMetrics.todayCompactPillSize.width,
                height: ChogumiControlMetrics.todayCompactPillSize.height
            )
        case .progressList:
            content.frame(
                width: ChogumiControlMetrics.progressListPillSize.width,
                height: ChogumiControlMetrics.progressListPillSize.height
            )
        case .gridCompact:
            content.frame(
                width: ChogumiControlMetrics.gridPlusOnePillSize.width,
                height: ChogumiControlMetrics.gridPlusOnePillSize.height
            )
        }
    }
}

/// 全应用唯一的待提交单调倒计时排空条：每帧读取 `CommitClock` 剩余比例，通过 `.overlay(alignment: .bottom)` 贴附于定宽胶囊底部。
public struct PendingCommitDrainBar: View {
    public let commitAtNanos: UInt64
    public let tint: Color
    public let height: CGFloat
    public let activeOpacity: Double
    public let reduceMotion: Bool

    public init(
        commitAtNanos: UInt64,
        tint: Color,
        height: CGFloat = 2,
        activeOpacity: Double = 0.75,
        reduceMotion: Bool
    ) {
        self.commitAtNanos = commitAtNanos
        self.tint = tint
        self.height = max(0, height)
        self.activeOpacity = activeOpacity
        self.reduceMotion = reduceMotion
    }

    public var body: some View {
        if reduceMotion {
            tint.opacity(0.45)
                .frame(height: height)
        } else {
            TimelineView(.animation) { _ in
                let fraction = CommitClock.remainingFraction(
                    commitAtNanos: commitAtNanos,
                    nowNanos: CommitClock.nowNanos(),
                    windowNanos: CommitClock.epCommitDelayNanos
                )
                Color.clear
                    .frame(height: height)
                    .overlay(alignment: .leading) {
                        tint.opacity(activeOpacity)
                            .scaleEffect(x: max(0, min(1, fraction)), y: 1, anchor: .leading)
                    }
            }
        }
    }
}

// MARK: - 好友堆叠圆形头像簇

/// 好友堆叠头像簇中的单枚头像描述。
public struct StackedAvatarItem: Identifiable, Sendable, Equatable, Hashable {
    public let id: String
    public let url: URL?
    public let fallbackInitial: String
    public let seed: Int

    public init(
        id: String,
        url: URL?,
        fallbackInitial: String,
        seed: Int = 0
    ) {
        self.id = id
        self.url = url
        self.fallbackInitial = fallbackInitial
        self.seed = seed
    }
}

/// 最多展示 3 枚叠压的好友圆形头像簇（自带画布色描边环与 `CachedAsyncImage` 无闪烁加载）。
public struct StackedAvatarCluster: View {
    public let items: [StackedAvatarItem]
    public let avatarSize: CGFloat
    public let maxVisible: Int
    public let ringColor: Color

    public init(
        items: [StackedAvatarItem],
        avatarSize: CGFloat = ChogumiControlMetrics.friendStackedAvatarSize,
        maxVisible: Int = 3,
        ringColor: Color = ChogumiColors.canvas
    ) {
        self.items = items
        self.avatarSize = avatarSize
        self.maxVisible = max(0, maxVisible)
        self.ringColor = ringColor
    }

    public var body: some View {
        let visibleItems = Array(items.prefix(maxVisible))
        if !visibleItems.isEmpty {
            let overlapSpacing = -(avatarSize * ProgressPillMetrics.avatarOverlapRatio)
            HStack(spacing: overlapSpacing) {
                ForEach(visibleItems.enumerated(), id: \.element.id) { index, item in
                    StackedAvatarCircle(
                        item: item,
                        size: avatarSize,
                        ringColor: ringColor,
                        fallbackFill: ChogumiPortraitCrestPalette.primaryColor(seed: item.seed)
                    )
                    .zIndex(Double(visibleItems.count - index))
                }
            }
            .accessibilityHidden(true)
        }
    }
}

private struct StackedAvatarCircle: View {
    let item: StackedAvatarItem
    let size: CGFloat
    let ringColor: Color
    let fallbackFill: Color

    var body: some View {
        CachedAsyncImage(
            url: item.url,
            maxPixelSize: max(48, Int(ceil(size * 3)))
        ) { image in
            image
                .resizable()
                .scaledToFill()
        } placeholder: {
            fallbackView
        }
        .frame(width: size, height: size)
        .clipShape(.circle)
        .overlay {
            Circle()
                .strokeBorder(ringColor, lineWidth: ChogumiControlMetrics.friendStackedAvatarStrokeWidth)
        }
    }

    private var fallbackView: some View {
        let glyph = CharacterPortraitCrest.monogram(for: item.fallbackInitial)
        return ZStack {
            fallbackFill
            if glyph.isEmpty {
                Image(systemName: "person.fill")
                    .font(.system(size: size * 0.46, weight: .semibold))
                    .foregroundStyle(Color.white)
            } else {
                Text(verbatim: glyph)
                    .font(.system(size: size * 0.46, weight: .semibold))
                    .foregroundStyle(Color.white)
            }
        }
    }
}

#if DEBUG
#Preview("Progress Action Pills & Badges") {
    let sampleEpisode = EpisodeBo(
        id: 1,
        subjectId: 100,
        type: EpisodeType.normal,
        name: "Episode 12",
        nameCn: "第 12 话",
        sort: 12,
        ep: 12,
        airdate: "2026-11-25"
    )
    VStack(alignment: .leading, spacing: ChogumiSpacing.md) {
        HStack(spacing: ChogumiSpacing.md) {
            ProgressActionPill(
                state: .next(episode: sampleEpisode, position: 12),
                subjectType: .anime,
                variant: .toWatch,
                onAdvance: {},
                onMarkFinished: {}
            )
            ProgressActionPill(
                state: .next(episode: sampleEpisode, position: 12),
                pending: EpPendingVisual(count: 2, commitAtNanos: CommitClock.nowNanos() + CommitClock.epCommitDelayNanos),
                subjectType: .anime,
                variant: .progressList,
                onAdvance: {},
                onMarkFinished: {}
            )
            ProgressActionPill(
                state: .next(episode: sampleEpisode, position: 12),
                subjectType: .anime,
                variant: .gridCompact,
                onAdvance: {},
                onMarkFinished: {}
            )
        }
        HStack(spacing: ChogumiSpacing.sm) {
            ChogumiCountBadge(text: "2")
            StackedAvatarCluster(items: [
                StackedAvatarItem(id: "1", url: nil, fallbackInitial: "M", seed: 1),
                StackedAvatarItem(id: "2", url: nil, fallbackInitial: "K", seed: 2),
                StackedAvatarItem(id: "3", url: nil, fallbackInitial: "S", seed: 3),
            ])
        }
    }
    .padding()
    .background(ChogumiColors.canvas)
}
#endif
