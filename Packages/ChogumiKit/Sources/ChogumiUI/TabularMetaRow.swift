import SwiftUI

// MARK: - 列表定宽元信息列度量

/// 列表定宽元信息行（作者 / 计数 / 日期）共享的列宽与间距常量表（基准对应 `.footnote` 字阶，随 Dynamic Type 自动缩放）。
public enum ChogumiTabularColumnMetrics {
    /// 左列、计数列与右侧日期/时间列之间的水平列间距。
    public nonisolated static let columnSpacing: CGFloat = ChogumiSpacing.sm
    /// 窄宽或无障碍大字号堆叠回落时的纵向行间距。
    public nonisolated static let stackedRowSpacing: CGFloat = ChogumiSpacing.xxs
    /// 单行定宽模式下为左列保留的最小可读宽度；低于此预算时自动降级为纵向堆叠布局。
    public nonisolated static let minimumLeadingColumnWidth: CGFloat = 64
    /// 中间计数列默认最小宽度（确保「共 12 项」与「共 1111 项」、「12 回复」与「1284 回复」同列右对齐）。
    public nonisolated static let defaultCountColumnMinWidth: CGFloat = 72
    /// 右侧日期/时间列默认最小宽度（确保「10-01」、「11-14」与跨年「2025-04-02」同列右对齐）。
    public nonisolated static let defaultTrailingColumnMinWidth: CGFloat = 80
    /// 2×2 四角锚定行内回复数胶囊的垂直内边距。
    public nonisolated static let replyPillVerticalPadding: CGFloat = 3
    /// 2×2 四角锚定行内上下两行默认纵向间距。
    public nonisolated static let editorialRowVerticalSpacing: CGFloat = ChogumiSpacing.xs
}

private enum TabularMetaSlot: Sendable {
    case leading
    case count
    case trailing
}

private struct TabularMetaSlotKey: LayoutValueKey {
    static let defaultValue: TabularMetaSlot = .leading
}

private struct TabularMetaPlaceholderKey: LayoutValueKey {
    static let defaultValue: Bool = false
}

/// 零 `GeometryReader` 的列表元信息自适应布局器：
/// - 宽度充裕且非无障碍超大字号时：三列严格单行 `.firstTextBaseline` 对齐，左列弹性尾部省略，中/右列按定宽右对齐；
/// - 容器过窄或无障碍大字号时：自动降级为纵向堆叠（左列独占首行，计数与日期置于次行，仍超宽则拆为第三行），确保零挤压、零溢出。
private struct TabularMetaRowLayout: Layout {
    let horizontalSpacing: CGFloat
    let verticalSpacing: CGFloat
    let minimumLeadingWidth: CGFloat
    let countMinWidth: CGFloat
    let trailingMinWidth: CGFloat
    let prefersStacked: Bool

    private struct ResolvedSubtree {
        let leading: LayoutSubview?
        let count: LayoutSubview?
        let trailing: LayoutSubview?
        let hasLeadingContent: Bool
        let hasCountContent: Bool
        let hasTrailingContent: Bool
    }

    private func resolve(_ subviews: Subviews) -> ResolvedSubtree {
        var leading: LayoutSubview?
        var count: LayoutSubview?
        var trailing: LayoutSubview?
        var hasLeadingContent = false
        var hasCountContent = false
        var hasTrailingContent = false

        for subview in subviews {
            let isPlaceholder = subview[TabularMetaPlaceholderKey.self]
            switch subview[TabularMetaSlotKey.self] {
            case .leading:
                leading = subview
                hasLeadingContent = !isPlaceholder
            case .count:
                count = subview
                hasCountContent = !isPlaceholder
            case .trailing:
                trailing = subview
                hasTrailingContent = !isPlaceholder
            }
        }

        return ResolvedSubtree(
            leading: leading,
            count: count,
            trailing: trailing,
            hasLeadingContent: hasLeadingContent,
            hasCountContent: hasCountContent,
            hasTrailingContent: hasTrailingContent
        )
    }

    private func slotNaturalWidth(_ subview: LayoutSubview?, minWidth: CGFloat) -> CGFloat {
        guard let subview else { return 0 }
        let natural = ceil(subview.sizeThatFits(.unspecified).width)
        return max(minWidth, natural)
    }

    private func shouldStack(tree: ResolvedSubtree, availableWidth: CGFloat, countWidth: CGFloat, trailingWidth: CGFloat) -> Bool {
        guard availableWidth.isFinite else { return false }
        let hasRightColumns = tree.count != nil || tree.trailing != nil
        if prefersStacked && tree.hasLeadingContent && hasRightColumns {
            return true
        }
        var requiredWidth: CGFloat = 0
        var columns = 0
        if tree.hasLeadingContent {
            requiredWidth += minimumLeadingWidth
            columns += 1
        }
        if tree.count != nil {
            requiredWidth += countWidth
            columns += 1
        }
        if tree.trailing != nil {
            requiredWidth += trailingWidth
            columns += 1
        }
        if columns > 1 {
            requiredWidth += horizontalSpacing * CGFloat(columns - 1)
        }
        return requiredWidth > availableWidth + 0.5
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let tree = resolve(subviews)
        let availableWidth = proposal.width ?? .infinity
        let countWidth = slotNaturalWidth(tree.count, minWidth: countMinWidth)
        let trailingWidth = slotNaturalWidth(tree.trailing, minWidth: trailingMinWidth)

        if shouldStack(tree: tree, availableWidth: availableWidth, countWidth: countWidth, trailingWidth: trailingWidth) {
            return stackedSize(tree: tree, availableWidth: availableWidth)
        }

        var rightTotalWidth: CGFloat = 0
        if tree.count != nil {
            rightTotalWidth += countWidth
        }
        if tree.trailing != nil {
            if tree.count != nil {
                rightTotalWidth += horizontalSpacing
            }
            rightTotalWidth += trailingWidth
        }

        let leadingWidth: CGFloat
        if let leading = tree.leading {
            if availableWidth.isFinite {
                let gap = rightTotalWidth > 0 ? horizontalSpacing : 0
                leadingWidth = max(0, availableWidth - rightTotalWidth - gap)
            } else {
                leadingWidth = ceil(leading.sizeThatFits(.unspecified).width)
            }
        } else {
            leadingWidth = 0
        }

        var maxAscent: CGFloat = 0
        var maxDescent: CGFloat = 0

        if let leading = tree.leading, tree.hasLeadingContent {
            let dims = leading.dimensions(in: ProposedViewSize(width: leadingWidth, height: nil))
            let baseline = dims[.firstTextBaseline]
            maxAscent = max(maxAscent, baseline)
            maxDescent = max(maxDescent, max(0, dims.height - baseline))
        }
        if let count = tree.count, tree.hasCountContent {
            let dims = count.dimensions(in: ProposedViewSize(width: countWidth, height: nil))
            let baseline = dims[.firstTextBaseline]
            maxAscent = max(maxAscent, baseline)
            maxDescent = max(maxDescent, max(0, dims.height - baseline))
        }
        if let trailing = tree.trailing, tree.hasTrailingContent {
            let dims = trailing.dimensions(in: ProposedViewSize(width: trailingWidth, height: nil))
            let baseline = dims[.firstTextBaseline]
            maxAscent = max(maxAscent, baseline)
            maxDescent = max(maxDescent, max(0, dims.height - baseline))
        }

        let totalWidth: CGFloat
        if availableWidth.isFinite {
            totalWidth = availableWidth
        } else {
            let gap = (leadingWidth > 0 && rightTotalWidth > 0) ? horizontalSpacing : 0
            totalWidth = leadingWidth + gap + rightTotalWidth
        }

        return CGSize(width: totalWidth, height: ceil(maxAscent + maxDescent))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let tree = resolve(subviews)
        let availableWidth = bounds.width
        let countWidth = slotNaturalWidth(tree.count, minWidth: countMinWidth)
        let trailingWidth = slotNaturalWidth(tree.trailing, minWidth: trailingMinWidth)

        if shouldStack(tree: tree, availableWidth: availableWidth, countWidth: countWidth, trailingWidth: trailingWidth) {
            placeStacked(tree: tree, in: bounds)
            return
        }

        var rightTotalWidth: CGFloat = 0
        if tree.count != nil {
            rightTotalWidth += countWidth
        }
        if tree.trailing != nil {
            if tree.count != nil {
                rightTotalWidth += horizontalSpacing
            }
            rightTotalWidth += trailingWidth
        }

        let leadingWidth: CGFloat = {
            guard tree.leading != nil else { return 0 }
            let gap = rightTotalWidth > 0 ? horizontalSpacing : 0
            return max(0, availableWidth - rightTotalWidth - gap)
        }()

        var maxAscent: CGFloat = 0
        let leadingDims = tree.leading.map { $0.dimensions(in: ProposedViewSize(width: leadingWidth, height: nil)) }
        let countDims = tree.count.map { $0.dimensions(in: ProposedViewSize(width: countWidth, height: nil)) }
        let trailingDims = tree.trailing.map { $0.dimensions(in: ProposedViewSize(width: trailingWidth, height: nil)) }

        if let dims = leadingDims, tree.hasLeadingContent {
            maxAscent = max(maxAscent, dims[.firstTextBaseline])
        }
        if let dims = countDims, tree.hasCountContent {
            maxAscent = max(maxAscent, dims[.firstTextBaseline])
        }
        if let dims = trailingDims, tree.hasTrailingContent {
            maxAscent = max(maxAscent, dims[.firstTextBaseline])
        }

        if let leading = tree.leading, let dims = leadingDims {
            let y = tree.hasLeadingContent ? bounds.minY + maxAscent - dims[.firstTextBaseline] : bounds.minY
            leading.place(
                at: CGPoint(x: bounds.minX, y: y),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: leadingWidth, height: dims.height)
            )
        }

        var rightEdge = bounds.maxX
        if let trailing = tree.trailing, let dims = trailingDims {
            let y = tree.hasTrailingContent ? bounds.minY + maxAscent - dims[.firstTextBaseline] : bounds.minY
            trailing.place(
                at: CGPoint(x: rightEdge, y: y),
                anchor: .topTrailing,
                proposal: ProposedViewSize(width: trailingWidth, height: dims.height)
            )
            rightEdge -= trailingWidth
            if tree.count != nil {
                rightEdge -= horizontalSpacing
            }
        }

        if let count = tree.count, let dims = countDims {
            let y = tree.hasCountContent ? bounds.minY + maxAscent - dims[.firstTextBaseline] : bounds.minY
            count.place(
                at: CGPoint(x: rightEdge, y: y),
                anchor: .topTrailing,
                proposal: ProposedViewSize(width: countWidth, height: dims.height)
            )
        }
    }

    private func stackedSize(tree: ResolvedSubtree, availableWidth: CGFloat) -> CGSize {
        let cappedWidth = max(0, availableWidth)
        var totalHeight: CGFloat = 0
        var hasPreviousRow = false

        if let leading = tree.leading, tree.hasLeadingContent {
            let size = leading.sizeThatFits(ProposedViewSize(width: cappedWidth, height: nil))
            totalHeight += ceil(size.height)
            hasPreviousRow = true
        }

        let activeRight: [LayoutSubview] = [
            tree.hasCountContent ? tree.count : nil,
            tree.hasTrailingContent ? tree.trailing : nil,
        ].compactMap { $0 }

        if activeRight.count == 2 {
            let firstNatural = ceil(activeRight[0].sizeThatFits(.unspecified).width)
            let secondNatural = ceil(activeRight[1].sizeThatFits(.unspecified).width)
            if firstNatural + horizontalSpacing + secondNatural <= cappedWidth + 0.5 {
                if hasPreviousRow { totalHeight += verticalSpacing }
                let h0 = activeRight[0].sizeThatFits(ProposedViewSize(width: firstNatural, height: nil)).height
                let h1 = activeRight[1].sizeThatFits(ProposedViewSize(width: secondNatural, height: nil)).height
                totalHeight += ceil(max(h0, h1))
            } else {
                for item in activeRight {
                    if hasPreviousRow { totalHeight += verticalSpacing }
                    let size = item.sizeThatFits(ProposedViewSize(width: cappedWidth, height: nil))
                    totalHeight += ceil(size.height)
                    hasPreviousRow = true
                }
            }
        } else if let single = activeRight.first {
            if hasPreviousRow { totalHeight += verticalSpacing }
            let size = single.sizeThatFits(ProposedViewSize(width: cappedWidth, height: nil))
            totalHeight += ceil(size.height)
        }

        return CGSize(width: cappedWidth, height: totalHeight)
    }

    private func placeStacked(tree: ResolvedSubtree, in bounds: CGRect) {
        let cappedWidth = max(0, bounds.width)
        var currentY = bounds.minY
        var hasPreviousRow = false

        if let leading = tree.leading {
            if tree.hasLeadingContent {
                let size = leading.sizeThatFits(ProposedViewSize(width: cappedWidth, height: nil))
                leading.place(
                    at: CGPoint(x: bounds.minX, y: currentY),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(width: cappedWidth, height: size.height)
                )
                currentY += ceil(size.height)
                hasPreviousRow = true
            } else {
                leading.place(
                    at: CGPoint(x: bounds.minX, y: currentY),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(width: 0, height: 0)
                )
            }
        }

        if let count = tree.count, !tree.hasCountContent {
            count.place(
                at: CGPoint(x: bounds.minX, y: currentY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: 0, height: 0)
            )
        }
        if let trailing = tree.trailing, !tree.hasTrailingContent {
            trailing.place(
                at: CGPoint(x: bounds.minX, y: currentY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: 0, height: 0)
            )
        }

        let activeRight: [LayoutSubview] = [
            tree.hasCountContent ? tree.count : nil,
            tree.hasTrailingContent ? tree.trailing : nil,
        ].compactMap { $0 }

        if activeRight.count == 2 {
            let firstNatural = ceil(activeRight[0].sizeThatFits(.unspecified).width)
            let secondNatural = ceil(activeRight[1].sizeThatFits(.unspecified).width)
            if firstNatural + horizontalSpacing + secondNatural <= cappedWidth + 0.5 {
                if hasPreviousRow { currentY += verticalSpacing }
                let d0 = activeRight[0].dimensions(in: ProposedViewSize(width: firstNatural, height: nil))
                let d1 = activeRight[1].dimensions(in: ProposedViewSize(width: secondNatural, height: nil))
                let maxAscent = max(d0[.firstTextBaseline], d1[.firstTextBaseline])
                activeRight[0].place(
                    at: CGPoint(x: bounds.minX, y: currentY + maxAscent - d0[.firstTextBaseline]),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(width: firstNatural, height: d0.height)
                )
                activeRight[1].place(
                    at: CGPoint(x: bounds.maxX, y: currentY + maxAscent - d1[.firstTextBaseline]),
                    anchor: .topTrailing,
                    proposal: ProposedViewSize(width: secondNatural, height: d1.height)
                )
            } else {
                for item in activeRight {
                    if hasPreviousRow { currentY += verticalSpacing }
                    let size = item.sizeThatFits(ProposedViewSize(width: cappedWidth, height: nil))
                    item.place(
                        at: CGPoint(x: bounds.minX, y: currentY),
                        anchor: .topLeading,
                        proposal: ProposedViewSize(width: cappedWidth, height: size.height)
                    )
                    currentY += ceil(size.height)
                    hasPreviousRow = true
                }
            }
        } else if let single = activeRight.first {
            if hasPreviousRow { currentY += verticalSpacing }
            let size = single.sizeThatFits(ProposedViewSize(width: cappedWidth, height: nil))
            single.place(
                at: CGPoint(x: bounds.minX, y: currentY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: cappedWidth, height: size.height)
            )
        }
    }
}

// MARK: - 同列定宽对齐元信息行

/// 列表项底部三列/两列定宽对齐元信息行：
/// - 常规宽度下：左列（`leadingText`）弹性左对齐并单行尾部省略，中间计数列（`countText`，可选）与右侧日期/时间列（`trailingText`，可选）均采用 `.monospacedDigit()` + `@ScaledMetric(relativeTo: .footnote)` 固定最小列宽右对齐，确保跨行同列数字与日期严丝合缝对齐；
/// - 窄宽或无障碍超大字号下：经 `TabularMetaRowLayout` 自动降级为纵向堆叠布局，避免挤压作者名或溢出卡片边界；
/// - 传入 `nil` 时不渲染该列，传入空串 `""` 时在单行模式保留等宽占位以维持同列表跨行对齐。
public struct ChogumiTabularMetaRow: View {
    public let leadingText: String
    public let countText: String?
    public let trailingText: String?
    public let font: Font
    public let leadingColor: Color
    public let countColor: Color
    public let trailingColor: Color

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric private var scaledLeadingMinWidth: CGFloat
    @ScaledMetric private var scaledCountMinWidth: CGFloat
    @ScaledMetric private var scaledTrailingMinWidth: CGFloat

    public init(
        leadingText: String,
        countText: String? = nil,
        trailingText: String? = nil,
        font: Font = ChogumiTypography.meta,
        leadingColor: Color = ChogumiColors.inkSecondary,
        countColor: Color? = nil,
        trailingColor: Color? = nil,
        countColumnMinWidth: CGFloat = ChogumiTabularColumnMetrics.defaultCountColumnMinWidth,
        trailingColumnMinWidth: CGFloat = ChogumiTabularColumnMetrics.defaultTrailingColumnMinWidth
    ) {
        self.leadingText = leadingText
        self.countText = countText
        self.trailingText = trailingText
        self.font = font
        self.leadingColor = leadingColor
        self.countColor = countColor ?? leadingColor
        self.trailingColor = trailingColor ?? leadingColor
        self._scaledLeadingMinWidth = ScaledMetric(
            wrappedValue: ChogumiTabularColumnMetrics.minimumLeadingColumnWidth,
            relativeTo: .footnote
        )
        self._scaledCountMinWidth = ScaledMetric(
            wrappedValue: countColumnMinWidth.isFinite ? max(0, countColumnMinWidth) : ChogumiTabularColumnMetrics.defaultCountColumnMinWidth,
            relativeTo: .footnote
        )
        self._scaledTrailingMinWidth = ScaledMetric(
            wrappedValue: trailingColumnMinWidth.isFinite ? max(0, trailingColumnMinWidth) : ChogumiTabularColumnMetrics.defaultTrailingColumnMinWidth,
            relativeTo: .footnote
        )
    }

    public var body: some View {
        let trimmedLeading = leadingText.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedCount = countText?.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedTrailing = trailingText?.trimmingCharacters(in: .whitespacesAndNewlines)

        TabularMetaRowLayout(
            horizontalSpacing: ChogumiTabularColumnMetrics.columnSpacing,
            verticalSpacing: ChogumiTabularColumnMetrics.stackedRowSpacing,
            minimumLeadingWidth: scaledLeadingMinWidth,
            countMinWidth: scaledCountMinWidth,
            trailingMinWidth: scaledTrailingMinWidth,
            prefersStacked: dynamicTypeSize.isAccessibilitySize
        ) {
            if trimmedLeading.isEmpty {
                Color.clear
                    .frame(width: 0, height: 0)
                    .layoutValue(key: TabularMetaSlotKey.self, value: .leading)
                    .layoutValue(key: TabularMetaPlaceholderKey.self, value: true)
                    .accessibilityHidden(true)
            } else {
                Text(verbatim: trimmedLeading)
                    .font(font)
                    .foregroundStyle(leadingColor)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                    .truncationMode(.tail)
                    .layoutValue(key: TabularMetaSlotKey.self, value: .leading)
                    .layoutValue(key: TabularMetaPlaceholderKey.self, value: false)
            }

            if let trimmedCount {
                if trimmedCount.isEmpty {
                    Color.clear
                        .frame(width: scaledCountMinWidth, height: 0)
                        .layoutValue(key: TabularMetaSlotKey.self, value: .count)
                        .layoutValue(key: TabularMetaPlaceholderKey.self, value: true)
                        .accessibilityHidden(true)
                } else {
                    Text(verbatim: trimmedCount)
                        .font(font.monospacedDigit())
                        .foregroundStyle(countColor)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .layoutValue(key: TabularMetaSlotKey.self, value: .count)
                        .layoutValue(key: TabularMetaPlaceholderKey.self, value: false)
                }
            }

            if let trimmedTrailing {
                if trimmedTrailing.isEmpty {
                    Color.clear
                        .frame(width: scaledTrailingMinWidth, height: 0)
                        .layoutValue(key: TabularMetaSlotKey.self, value: .trailing)
                        .layoutValue(key: TabularMetaPlaceholderKey.self, value: true)
                        .accessibilityHidden(true)
                } else {
                    Text(verbatim: trimmedTrailing)
                        .font(font.monospacedDigit())
                        .foregroundStyle(trailingColor)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .layoutValue(key: TabularMetaSlotKey.self, value: .trailing)
                        .layoutValue(key: TabularMetaPlaceholderKey.self, value: false)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 2×2 四角锚定社区列表行与回复数微囊

/// 讨论版与长评列表共用的紧凑回复数微囊（`+N`）：`count <= 0` 时不渲染，恒定单行且紧贴卡片右缘。
public struct ChogumiReplyCountPill: View {
    public let count: Int

    public init(count: Int) {
        self.count = count
    }

    public var body: some View {
        if count > 0 {
            Text(verbatim: "+\(String(count))")
                .font(ChogumiTypography.numericBadge)
                .foregroundStyle(ChogumiColors.accent)
                .lineLimit(1)
                .padding(.horizontal, ChogumiSpacing.xs)
                .padding(.vertical, ChogumiTabularColumnMetrics.replyPillVerticalPadding)
                .background(ChogumiColors.accentSoft, in: .capsule)
                .fixedSize(horizontal: true, vertical: false)
        }
    }
}

/// 社区与归档列表统一的 2×2 四角锚定内容原语（关联目录、讨论版、社区摘要行与角色/人物目录共用）：
/// - 左列承载语义主体（左上标题、左下作者/副标识），右列垂直叠放数字元信息（右上计数/回复胶囊、右下日期时间）；
/// - 无论右上计数是否存在或位数如何变化，左上/左下严格左齐、右上/右下严格右齐于同一垂直光学基准线，彻底消除中段悬空孤列与右缘缺口；
/// - 无障碍超大字号下自动降级为纵向阅读流，避免挤压标题或截断元信息。
public struct ChogumiEditorialCornerRow<TopTrailing: View>: View {
    public let title: String
    public let titleFont: Font
    public let titleLineLimit: Int
    public let excerpt: String?
    public let excerptLineLimit: Int
    public let subtitle: String
    public let subtitleColor: Color
    public let trailingDate: String
    public let trailingDateColor: Color
    public let rowSpacing: CGFloat
    private let hasTopTrailing: Bool
    private let topTrailing: TopTrailing

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    public init(
        title: String,
        titleFont: Font = ChogumiTypography.cardTitle,
        titleLineLimit: Int = 2,
        excerpt: String? = nil,
        excerptLineLimit: Int = 2,
        subtitle: String,
        subtitleColor: Color = ChogumiColors.inkSecondary,
        trailingDate: String,
        trailingDateColor: Color = ChogumiColors.inkTertiary,
        rowSpacing: CGFloat = ChogumiTabularColumnMetrics.editorialRowVerticalSpacing,
        hasTopTrailing: Bool = true,
        @ViewBuilder topTrailing: () -> TopTrailing
    ) {
        self.title = title
        self.titleFont = titleFont
        self.titleLineLimit = titleLineLimit
        self.excerpt = excerpt
        self.excerptLineLimit = excerptLineLimit
        self.subtitle = subtitle
        self.subtitleColor = subtitleColor
        self.trailingDate = trailingDate
        self.trailingDateColor = trailingDateColor
        self.rowSpacing = rowSpacing
        self.hasTopTrailing = hasTopTrailing
        self.topTrailing = topTrailing()
    }

    public var body: some View {
        let trimmedExcerpt = excerpt?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let trimmedSubtitle = subtitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedDate = trailingDate.trimmingCharacters(in: .whitespacesAndNewlines)

        VStack(alignment: .leading, spacing: rowSpacing) {
            if dynamicTypeSize.isAccessibilitySize {
                titleText
                if !trimmedExcerpt.isEmpty {
                    excerptText(trimmedExcerpt)
                }
                if !trimmedSubtitle.isEmpty {
                    Text(verbatim: trimmedSubtitle)
                        .font(ChogumiTypography.meta)
                        .foregroundStyle(subtitleColor)
                        .lineLimit(2)
                }
                if hasTopTrailing || !trimmedDate.isEmpty {
                    HStack(alignment: .firstTextBaseline, spacing: ChogumiSpacing.sm) {
                        if hasTopTrailing {
                            topTrailing
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        if !trimmedDate.isEmpty {
                            Text(verbatim: trimmedDate)
                                .font(ChogumiTypography.meta.monospacedDigit())
                                .foregroundStyle(trailingDateColor)
                                .lineLimit(1)
                        }
                    }
                }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: ChogumiSpacing.sm) {
                    titleText
                        .frame(maxWidth: .infinity, alignment: .leading)

                    if hasTopTrailing {
                        topTrailing
                            .fixedSize(horizontal: true, vertical: false)
                            .layoutPriority(1)
                    }
                }

                if !trimmedExcerpt.isEmpty {
                    excerptText(trimmedExcerpt)
                }

                if !trimmedSubtitle.isEmpty || !trimmedDate.isEmpty {
                    ChogumiTabularMetaRow(
                        leadingText: trimmedSubtitle,
                        trailingText: trimmedDate.isEmpty ? nil : trimmedDate,
                        font: ChogumiTypography.meta,
                        leadingColor: subtitleColor,
                        trailingColor: trailingDateColor,
                        trailingColumnMinWidth: 0
                    )
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var titleText: some View {
        Text(verbatim: title)
            .font(titleFont)
            .foregroundStyle(ChogumiColors.inkPrimary)
            .lineLimit(titleLineLimit)
            .multilineTextAlignment(.leading)
    }

    private func excerptText(_ text: String) -> some View {
        Text(verbatim: text)
            .font(ChogumiTypography.body)
            .foregroundStyle(ChogumiColors.inkSecondary)
            .lineLimit(excerptLineLimit)
            .multilineTextAlignment(.leading)
    }
}

public extension ChogumiEditorialCornerRow where TopTrailing == EmptyView {
    init(
        title: String,
        titleFont: Font = ChogumiTypography.cardTitle,
        titleLineLimit: Int = 2,
        excerpt: String? = nil,
        excerptLineLimit: Int = 2,
        subtitle: String,
        subtitleColor: Color = ChogumiColors.inkSecondary,
        trailingDate: String,
        trailingDateColor: Color = ChogumiColors.inkTertiary,
        rowSpacing: CGFloat = ChogumiTabularColumnMetrics.editorialRowVerticalSpacing
    ) {
        self.init(
            title: title,
            titleFont: titleFont,
            titleLineLimit: titleLineLimit,
            excerpt: excerpt,
            excerptLineLimit: excerptLineLimit,
            subtitle: subtitle,
            subtitleColor: subtitleColor,
            trailingDate: trailingDate,
            trailingDateColor: trailingDateColor,
            rowSpacing: rowSpacing,
            hasTopTrailing: false
        ) {
            EmptyView()
        }
    }
}
