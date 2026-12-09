import ChogumiModel
import SwiftUI

// MARK: - 封面角标几何尺度

/// 全应用封面角标唯一几何尺度表，消除各业务页散落手写的角标内边距、间距与圆标尺寸。
public enum ChogumiCoverBadgeMetrics {
    /// 角标组相对海报四边的统一内边距。
    public nonisolated static let inset: CGFloat = 6
    /// 同行左右角标之间的最小间隙。
    public nonisolated static let spacing: CGFloat = 4
    /// 收藏五态语义圆标直径（`22×22pt`）。
    public nonisolated static let orbSize: CGFloat = 22
    /// 收藏五态圆标内部 SF Symbol 字号。
    public nonisolated static let orbIconSize: CGFloat = 11
    /// 收藏圆标常规高光描边宽度。
    public nonisolated static let orbBorderWidth: CGFloat = 0.5
    /// 收藏圆标待提交态白色隔离内环宽度。
    public nonisolated static let orbPendingInnerBorderWidth: CGFloat = 1.5
    /// 收藏圆标待提交态外圈强调光环宽度。
    public nonisolated static let orbPendingRingWidth: CGFloat = 2
    /// 收藏圆标待提交态外圈强调光环外扩量。
    public nonisolated static let orbPendingRingOutset: CGFloat = 2
    /// 收藏圆标待提交态发光半径与透明度。
    public nonisolated static let orbPendingGlowRadius: CGFloat = 4
    public nonisolated static let orbPendingGlowOpacity: Double = 0.55
    /// `play.fill` 三角形视觉重心水平微调量（转发自 `ChogumiCollectionStatusSymbol` 唯一真源）。
    public nonisolated static let orbPlayOpticalOffsetX: CGFloat = ChogumiCollectionStatusSymbol.playOpticalOffsetX
    /// 光学暗玻璃微囊水平内边距。
    public nonisolated static let pillHorizontalPadding: CGFloat = 6.5
    /// 光学暗玻璃微囊垂直内边距。
    public nonisolated static let pillVerticalPadding: CGFloat = 3.5
    /// 光学暗玻璃微囊高光描边线宽。
    public nonisolated static let pillBorderWidth: CGFloat = 0.5
    /// 微囊内图标与数字之间的间距。
    public nonisolated static let pillIconSpacing: CGFloat = 3
    /// 强调色数字角标最小宽高（`20×20pt`）。
    public nonisolated static let unwatchedMinSide: CGFloat = 20
    /// 强调色数字角标水平内边距。
    public nonisolated static let unwatchedHorizontalPadding: CGFloat = 6
    /// 强调色数字角标垂直内边距。
    public nonisolated static let unwatchedVerticalPadding: CGFloat = 2
    /// 圆形玻璃/实心工具栏按钮右上角数字角标向外探出偏移量（`4pt`）。
    public nonisolated static let orbBadgeOffset: CGFloat = ChogumiSpacing.xxs
    /// 圆形工具栏按钮右上角数字角标的画布色镂空描边宽度（`1.5pt`）。
    public nonisolated static let orbBadgeCutoutWidth: CGFloat = 1.5
    /// 封面角标统一轻阴影参数。
    public nonisolated static let shadowRadius: CGFloat = 3
    public nonisolated static let shadowY: CGFloat = 1
    public nonisolated static let shadowOpacity: Double = 0.22

    /// 按同心圆角规则由海报外圆角推导角标内圆角：`max(4, posterCornerRadius - inset)`。
    public nonisolated static func concentricRadius(forPosterCornerRadius posterCornerRadius: CGFloat) -> CGFloat {
        ChogumiRadius.concentric(outer: posterCornerRadius, padding: inset)
    }
}

// MARK: - 封面角标表面风格与环境传递

/// 封面微囊表面风格：常规光学暗玻璃护读底与高亮强调底（用于「本作」等标识）。
public enum ChogumiCoverBadgeStyle: Sendable, Equatable, Hashable {
    case opticalGlass
    case highlighted
}

/// 封面顶行左右双角标在窄宽或无障碍大字号下的排布策略。
public enum ChogumiCoverTopRowOverflowPolicy: Sendable, Equatable, Hashable {
    /// 默认弹性策略：右侧固定完整（`layoutPriority(2)`），左侧享有最大剩余宽度（`layoutPriority(1)`）并在超宽时单行省略。
    case truncateLeading
    /// 预算收起策略（追更时间表）：宽度不足以完整并排时优先保留右上角标并收起左上时刻角标。
    case hideLeadingWhenTight
}

private extension EnvironmentValues {
    @Entry var chogumiCoverPosterCornerRadius: CGFloat = ChogumiRadius.md
}

private struct ChogumiCoverMicroPillModifier: ViewModifier {
    let style: ChogumiCoverBadgeStyle
    let explicitPosterCornerRadius: CGFloat?
    let borderColorOverride: Color?

    @Environment(\.chogumiCoverPosterCornerRadius) private var environmentPosterCornerRadius

    init(
        style: ChogumiCoverBadgeStyle,
        explicitPosterCornerRadius: CGFloat?,
        borderColorOverride: Color? = nil
    ) {
        self.style = style
        self.explicitPosterCornerRadius = explicitPosterCornerRadius
        self.borderColorOverride = borderColorOverride
    }

    func body(content: Content) -> some View {
        let outerRadius = explicitPosterCornerRadius ?? environmentPosterCornerRadius
        let innerRadius = ChogumiCoverBadgeMetrics.concentricRadius(forPosterCornerRadius: outerRadius)
        let shape = ChogumiCornerShape(radius: innerRadius)

        content
            .padding(.horizontal, ChogumiCoverBadgeMetrics.pillHorizontalPadding)
            .padding(.vertical, ChogumiCoverBadgeMetrics.pillVerticalPadding)
            .background {
                switch style {
                case .opticalGlass:
                    ZStack {
                        shape.fill(.regularMaterial)
                        shape.fill(ChogumiColors.coverBadgeSurface)
                    }
                case .highlighted:
                    shape.fill(ChogumiColors.coverBadgeHighlightSurface)
                }
            }
            .overlay {
                shape.strokeBorder(
                    borderColorOverride ?? ChogumiColors.coverBadgeBorder,
                    lineWidth: borderColorOverride != nil
                        ? ChogumiControlMetrics.strokeHairlineWidth
                        : ChogumiCoverBadgeMetrics.pillBorderWidth
                )
            }
            .shadow(
                color: Color.black.opacity(ChogumiCoverBadgeMetrics.shadowOpacity),
                radius: ChogumiCoverBadgeMetrics.shadowRadius,
                x: 0,
                y: ChogumiCoverBadgeMetrics.shadowY
            )
    }
}

// MARK: - 光学暗玻璃微囊标签角标

/// 封面文字标签微囊（关系名、职位、播出时刻、集数、本作高亮等）：
/// 采用光学暗玻璃护读底 + 同心连续圆角 + `0.5pt` 微亮描边 + 轻阴影；`highlighted == true` 时切换强调底色；
/// 可选 `leadingDotColor` 与 `borderColor` 供下一档播出时刻等克制点缀场景复用，避免另写第二套微囊。
public struct ChogumiCoverTagBadge: View {
    private static let leadingDotSize: CGFloat = 5

    public let text: String
    public let highlighted: Bool
    public let cornerRadius: CGFloat?
    public let leadingDotColor: Color?
    public let borderColor: Color?

    public var style: ChogumiCoverBadgeStyle {
        highlighted ? .highlighted : .opticalGlass
    }

    public init(
        text: String,
        highlighted: Bool = false,
        cornerRadius: CGFloat? = nil,
        leadingDotColor: Color? = nil,
        borderColor: Color? = nil
    ) {
        self.text = text
        self.highlighted = highlighted
        self.cornerRadius = cornerRadius
        self.leadingDotColor = leadingDotColor
        self.borderColor = borderColor
    }

    public var body: some View {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            HStack(spacing: ChogumiSpacing.xxs) {
                if let leadingDotColor {
                    Circle()
                        .fill(leadingDotColor)
                        .frame(width: Self.leadingDotSize, height: Self.leadingDotSize)
                        .accessibilityHidden(true)
                }

                Text(verbatim: trimmed)
                    .font(ChogumiTypography.numericBadge)
                    .foregroundStyle(ChogumiColors.coverBadgeForeground)
                    .lineLimit(1)
            }
            .modifier(
                ChogumiCoverMicroPillModifier(
                    style: style,
                    explicitPosterCornerRadius: cornerRadius,
                    borderColorOverride: borderColor
                )
            )
        }
    }
}

// MARK: - 右上角 22pt 收藏五态语义圆标

/// 封面右上角 `22×22pt` 我的收藏五态语义实心圆标：
/// - `.doing` -> `"play.fill"` + `collectionDoing`
/// - `.done` -> `"checkmark"` + `collectionDone`
/// - `.wish` -> `"star.fill"` + `collectionWish`
/// - `.onHold` -> `"pause.fill"` + `collectionOnHold`
/// - `.dropped` -> `"xmark"` + `collectionDropped`
/// 待提交态（`isPending == true`）外加清晰强调色光环区分实时落库与 4 秒待撤销窗口。
public struct ChogumiCoverCollectionOrb: View {
    public let collectionType: CollectionType
    public let subjectType: SubjectType?
    public let isPending: Bool

    public init(
        collectionType: CollectionType,
        subjectType: SubjectType? = nil,
        isPending: Bool = false
    ) {
        self.collectionType = collectionType
        self.subjectType = subjectType
        self.isPending = isPending
    }

    /// 收藏五态对应的已核实 SF Symbol 名称（转发自解耦原语 `ChogumiCollectionStatusSymbol`）。
    public nonisolated static func symbolName(for collectionType: CollectionType) -> String? {
        ChogumiCollectionStatusSymbol.symbolName(for: collectionType)
    }

    /// 收藏五态对应的语义实底填充色（转发自解耦原语 `ChogumiCollectionStatusSymbol`）。
    public nonisolated static func fillColor(for collectionType: CollectionType) -> Color {
        ChogumiCollectionStatusSymbol.semanticColor(for: collectionType)
    }

    public var body: some View {
        if Self.symbolName(for: collectionType) != nil {
            let label = collectionType.displayLabel(for: subjectType)
            ZStack {
                Circle()
                    .fill(Self.fillColor(for: collectionType))

                ChogumiCollectionStatusIcon(
                    collectionType: collectionType,
                    font: .system(size: ChogumiCoverBadgeMetrics.orbIconSize, weight: .bold, design: .default),
                    tint: ChogumiColors.coverBadgeForeground,
                    appliesOpticalOffset: true
                )
                .accessibilityHidden(true)
            }
            .frame(
                width: ChogumiCoverBadgeMetrics.orbSize,
                height: ChogumiCoverBadgeMetrics.orbSize
            )
            .overlay {
                Circle()
                    .strokeBorder(
                        isPending ? ChogumiColors.coverBadgeForeground : ChogumiColors.coverBadgeBorder,
                        lineWidth: isPending
                            ? ChogumiCoverBadgeMetrics.orbPendingInnerBorderWidth
                            : ChogumiCoverBadgeMetrics.orbBorderWidth
                    )
            }
            .overlay {
                if isPending {
                    Circle()
                        .inset(by: -ChogumiCoverBadgeMetrics.orbPendingRingOutset)
                        .strokeBorder(
                            ChogumiColors.accent,
                            lineWidth: ChogumiCoverBadgeMetrics.orbPendingRingWidth
                        )
                }
            }
            .shadow(
                color: isPending
                    ? ChogumiColors.accent.opacity(ChogumiCoverBadgeMetrics.orbPendingGlowOpacity)
                    : Color.black.opacity(ChogumiCoverBadgeMetrics.shadowOpacity),
                radius: isPending
                    ? ChogumiCoverBadgeMetrics.orbPendingGlowRadius
                    : ChogumiCoverBadgeMetrics.shadowRadius,
                x: 0,
                y: isPending ? 0 : ChogumiCoverBadgeMetrics.shadowY
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: label))
            .accessibilityValue(isPending ? Text(verbatim: "待提交") : Text(verbatim: ""))
        }
    }
}

// MARK: - 强门控封面评分 / 排名微囊

/// 封面评分/排名角标的纯值展示投影：由 `ChogumiCoverScoreBadge.resolvedBadge(score:rank:features:)` 唯一派生。
public enum ChogumiCoverScorePresentation: Sendable, Equatable, Hashable {
    /// 格式化至小数点后一位的公共评分（如 `"8.7"`），渲染时配暖金 `star.fill`。
    case score(String)
    /// 不含千分位逗号的站内排名（如 `"#12"`）。
    case rank(String)
}

/// 封面右下角评分/排名微囊：编译期强制要求传入 `features: AppFeatures`，
/// 仅当 `features.publicRatings && features.coverScores` 同时成立时才渲染。
public struct ChogumiCoverScoreBadge: View {
    public let score: Double
    public let rank: Int
    public let features: AppFeatures
    public let cornerRadius: CGFloat?

    public init(
        score: Double,
        rank: Int = 0,
        features: AppFeatures,
        cornerRadius: CGFloat? = nil
    ) {
        self.score = score
        self.rank = rank
        self.features = features
        self.cornerRadius = cornerRadius
    }

    /// 唯一封面评分门控纯函数：`features.publicRatings && features.coverScores` 为 `false` 时恒返回 `nil`。
    public nonisolated static func resolvedBadge(
        score: Double,
        rank: Int = 0,
        features: AppFeatures
    ) -> ChogumiCoverScorePresentation? {
        guard features.publicRatings, features.coverScores else {
            return nil
        }
        if score.isFinite, score > 0 {
            return .score(String(format: "%.1f", score))
        }
        if rank > 0 {
            return .rank("#\(String(rank))")
        }
        return nil
    }

    public var body: some View {
        if let resolved = Self.resolvedBadge(score: score, rank: rank, features: features) {
            Group {
                switch resolved {
                case .score(let value):
                    HStack(spacing: ChogumiCoverBadgeMetrics.pillIconSpacing) {
                        Image(systemName: "star.fill")
                            .font(ChogumiTypography.badge)
                            .foregroundStyle(ChogumiColors.ratingStar)
                            .accessibilityHidden(true)

                        Text(verbatim: value)
                            .font(ChogumiTypography.numericBadge)
                            .foregroundStyle(ChogumiColors.coverBadgeForeground)
                            .lineLimit(1)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: "评分 \(value)"))

                case .rank(let value):
                    Text(verbatim: value)
                        .font(ChogumiTypography.numericBadge)
                        .foregroundStyle(ChogumiColors.coverBadgeForeground)
                        .lineLimit(1)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text(verbatim: "排名 \(value)"))
                }
            }
            .modifier(
                ChogumiCoverMicroPillModifier(
                    style: .opticalGlass,
                    explicitPosterCornerRadius: cornerRadius
                )
            )
        }
    }
}

// MARK: - 强调色数字计数胶囊（未看集数 / 按钮计数复用）

/// 通用 `20pt` 强调色数字计数胶囊：覆盖工具栏筛选圆钮计数与封面未看集数标。
public struct ChogumiCountBadge: View {
    public let text: String
    public let borderColor: Color?
    public let borderWidth: CGFloat

    public init(
        text: String,
        borderColor: Color? = nil,
        borderWidth: CGFloat = 0
    ) {
        self.text = text
        self.borderColor = borderColor
        self.borderWidth = max(0, borderWidth)
    }

    public var body: some View {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            let fillInset = (borderColor != nil && borderWidth > 0) ? borderWidth * 0.5 : 0

            Text(verbatim: trimmed)
                .font(ChogumiTypography.numericBadge)
                .foregroundStyle(ChogumiColors.onAccent)
                .lineLimit(1)
                .padding(.horizontal, ChogumiCoverBadgeMetrics.unwatchedHorizontalPadding)
                .padding(.vertical, ChogumiCoverBadgeMetrics.unwatchedVerticalPadding)
                .frame(
                    minWidth: ChogumiCoverBadgeMetrics.unwatchedMinSide,
                    minHeight: ChogumiCoverBadgeMetrics.unwatchedMinSide
                )
                .background {
                    Capsule()
                        .inset(by: fillInset)
                        .fill(ChogumiColors.accent)
                }
                .overlay {
                    if let borderColor, borderWidth > 0 {
                        Capsule().strokeBorder(borderColor, lineWidth: borderWidth)
                    }
                }
        }
    }
}

/// 顶栏及悬浮场景复用的单一稳定挂载圆形图标按钮（支持激活态实心圆底、连续弹层 `.zoom` 锚点与零裁切右上角计数角标）：
/// - 全程维持唯一无条件 `Button` 根视图与恒定修饰链，面板内改写状态（`0 <-> N`）时绝不销毁重建触发锚点；
/// - `.chogumiZoomSource` 严格绑定于 `44×44pt` 圆形主体之上，`ChogumiCountBadge` 在其外层 `.overlay` 渲染，避免缩放门户圆角裁切突出角标。
public struct ChogumiBadgedOrbButton: View {
    public let systemImage: String
    public let isActive: Bool
    public let badgeText: String?
    public let accessibilityLabel: String
    public let orbSide: CGFloat
    public let badgeOffset: CGFloat
    public let badgeBorderColor: Color?
    public let badgeBorderWidth: CGFloat
    public let zoomSourceID: ChogumiTransitionSourceID?
    public let zoomNamespace: Namespace.ID?
    public let action: @MainActor () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        systemImage: String,
        isActive: Bool,
        badgeText: String? = nil,
        accessibilityLabel: String,
        orbSide: CGFloat = ChogumiControlMetrics.circularIconSide,
        badgeOffset: CGFloat = ChogumiCoverBadgeMetrics.orbBadgeOffset,
        badgeBorderColor: Color? = ChogumiColors.canvas,
        badgeBorderWidth: CGFloat = ChogumiCoverBadgeMetrics.orbBadgeCutoutWidth,
        zoomSourceID: ChogumiTransitionSourceID? = nil,
        zoomNamespace: Namespace.ID? = nil,
        action: @escaping @MainActor () -> Void
    ) {
        self.systemImage = systemImage
        self.isActive = isActive
        let trimmedBadge = badgeText?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.badgeText = (trimmedBadge?.isEmpty == false) ? trimmedBadge : nil
        self.accessibilityLabel = accessibilityLabel
        self.orbSide = orbSide
        self.badgeOffset = badgeOffset
        self.badgeBorderColor = badgeBorderColor
        self.badgeBorderWidth = max(0, badgeBorderWidth)
        self.zoomSourceID = zoomSourceID
        self.zoomNamespace = zoomNamespace
        self.action = action
    }

    public var body: some View {
        let stateAnimation = ChogumiMotion.resolved(
            ChogumiMotion.tapPlace,
            reducedMotion: reduceMotion
        )

        Button(action: action) {
            ZStack {
                Circle()
                    .fill(ChogumiColors.accent)
                    .opacity(isActive ? 1 : 0)

                Image(systemName: systemImage)
                    .font(ChogumiTypography.actionSecondary)
                    .foregroundStyle(isActive ? ChogumiColors.onAccent : ChogumiColors.inkPrimary)
            }
            .frame(width: orbSide, height: orbSide)
            .glassEffect(isActive ? .identity : .regular.interactive(), in: .circle)
            .chogumiZoomSource(
                id: zoomSourceID,
                in: zoomNamespace,
                cornerRadius: orbSide / 2
            )
            .overlay(alignment: .topTrailing) {
                if let badgeText {
                    ChogumiCountBadge(
                        text: badgeText,
                        borderColor: badgeBorderColor,
                        borderWidth: badgeBorderWidth
                    )
                    .fixedSize()
                    .offset(x: badgeOffset, y: -badgeOffset)
                    .transition(reduceMotion ? .opacity : .scale.combined(with: .opacity))
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: accessibilityLabel))
        .accessibilityAddTraits(isActive ? .isSelected : [])
        .animation(stateAnimation, value: isActive)
        .animation(stateAnimation, value: badgeText)
    }
}

/// 封面未看集数强调色胶囊（`20pt` 最小宽高 + 细亮描边 + 轻阴影），供今日待看与追更时间表复用。
public struct ChogumiCoverUnwatchedBadge: View {
    public let text: String

    public init(text: String) {
        self.text = text
    }

    public var body: some View {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            ChogumiCountBadge(
                text: trimmed,
                borderColor: ChogumiColors.coverBadgeBorder,
                borderWidth: ChogumiCoverBadgeMetrics.pillBorderWidth
            )
            .shadow(
                color: Color.black.opacity(ChogumiCoverBadgeMetrics.shadowOpacity),
                radius: ChogumiCoverBadgeMetrics.shadowRadius,
                x: 0,
                y: ChogumiCoverBadgeMetrics.shadowY
            )
        }
    }
}

// MARK: - 封面四角统一槽位容器

/// 全应用作品封面四角角标统一容器：
/// - 统一应用 `ChogumiCoverBadgeMetrics.inset` 内边距，并将 `posterCornerRadius` 向下透传给子微囊计算同心圆角；
/// - 顶行默认采用 `HStack(spacing: 0)` + 左 `layoutPriority(1)` + 中 `Spacer(minLength: 4)` + 右 `fixedSize().layoutPriority(2)`，
///   确保 22pt 收藏圆标恒完整且左侧长标签（如「相同世界观」）获得最大宽度；
/// - `topRowOverflow == .hideLeadingWhenTight` 模式支持追更时间表宽度预算：窄宽或大字号下优先保留右上未看数并收起左上时刻。
public struct ChogumiCoverBadgeOverlay<
    TopLeading: View,
    TopTrailing: View,
    BottomLeading: View,
    BottomTrailing: View
>: View {
    public let posterCornerRadius: CGFloat
    public let topRowOverflow: ChogumiCoverTopRowOverflowPolicy
    private let topLeading: TopLeading
    private let topTrailing: TopTrailing
    private let bottomLeading: BottomLeading
    private let bottomTrailing: BottomTrailing

    public init(
        posterCornerRadius: CGFloat = ChogumiRadius.md,
        topRowOverflow: ChogumiCoverTopRowOverflowPolicy = .truncateLeading,
        @ViewBuilder topLeading: () -> TopLeading = { EmptyView() },
        @ViewBuilder topTrailing: () -> TopTrailing = { EmptyView() },
        @ViewBuilder bottomLeading: () -> BottomLeading = { EmptyView() },
        @ViewBuilder bottomTrailing: () -> BottomTrailing = { EmptyView() }
    ) {
        self.posterCornerRadius = posterCornerRadius
        self.topRowOverflow = topRowOverflow
        self.topLeading = topLeading()
        self.topTrailing = topTrailing()
        self.bottomLeading = bottomLeading()
        self.bottomTrailing = bottomTrailing()
    }

    public var body: some View {
        VStack(spacing: 0) {
            topRow

            Spacer(minLength: 0)

            bottomRow
        }
        .padding(ChogumiCoverBadgeMetrics.inset)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.chogumiCoverPosterCornerRadius, posterCornerRadius)
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private var topRow: some View {
        let hasStaticLeading = TopLeading.self != EmptyView.self
        let hasStaticTrailing = TopTrailing.self != EmptyView.self

        if hasStaticLeading || hasStaticTrailing {
            switch topRowOverflow {
            case .truncateLeading:
                HStack(alignment: .top, spacing: 0) {
                    if hasStaticLeading {
                        topLeading
                            .layoutPriority(1)
                    }

                    Spacer(minLength: (hasStaticLeading && hasStaticTrailing) ? ChogumiCoverBadgeMetrics.spacing : 0)

                    if hasStaticTrailing {
                        topTrailing
                            .fixedSize(horizontal: true, vertical: false)
                            .layoutPriority(2)
                    }
                }
                .frame(maxWidth: .infinity)

            case .hideLeadingWhenTight:
                if hasStaticLeading && hasStaticTrailing {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .top, spacing: ChogumiCoverBadgeMetrics.spacing) {
                            topLeading
                                .fixedSize(horizontal: true, vertical: false)
                            Spacer(minLength: 0)
                            topTrailing
                                .fixedSize(horizontal: true, vertical: false)
                        }

                        HStack(alignment: .top, spacing: 0) {
                            Spacer(minLength: 0)
                            topTrailing
                                .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                    .frame(maxWidth: .infinity)
                } else if hasStaticLeading {
                    HStack(alignment: .top, spacing: 0) {
                        topLeading
                            .layoutPriority(1)
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity)
                } else {
                    HStack(alignment: .top, spacing: 0) {
                        Spacer(minLength: 0)
                        topTrailing
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    @ViewBuilder
    private var bottomRow: some View {
        let hasStaticLeading = BottomLeading.self != EmptyView.self
        let hasStaticTrailing = BottomTrailing.self != EmptyView.self

        if hasStaticLeading || hasStaticTrailing {
            HStack(alignment: .bottom, spacing: 0) {
                if hasStaticLeading {
                    bottomLeading
                        .layoutPriority(1)
                }

                Spacer(minLength: (hasStaticLeading && hasStaticTrailing) ? ChogumiCoverBadgeMetrics.spacing : 0)

                if hasStaticTrailing {
                    bottomTrailing
                        .fixedSize(horizontal: true, vertical: false)
                        .layoutPriority(2)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }
}
