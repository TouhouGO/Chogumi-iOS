import CoreGraphics
import SwiftUI

// MARK: - 单一几何真源模型

/// 图表上单个可交互标记：绘制、命中与读屏共享同一份几何。
///
/// - `drawnRect` 为实际绘制边界，气泡锚点 `anchor` 直接由其顶部中点推导。
/// - `hitRect` 可在 `drawnRect` 之外扩展周围空白（如整列或整行），默认与 `drawnRect` 一致。
/// - 宽或高非正的标记不参与绘制、命中与无障碍树。
public struct ChartMark<ID: Hashable & Sendable>: Identifiable, Sendable, Equatable {
    public let id: ID
    public let drawnRect: CGRect
    public let hitRect: CGRect
    public let anchor: CGPoint
    public let accessibilityLabel: String
    /// 同组标记标识（如百点矩阵中同一分数的多个圆点）：共享选中高亮、再次点按同组任意标记即取消选中，且无障碍树按组去重避免冗余焦点。
    public let groupKey: String?

    public init(
        id: ID,
        drawnRect: CGRect,
        hitRect: CGRect? = nil,
        accessibilityLabel: String,
        groupKey: String? = nil
    ) {
        self.id = id
        self.drawnRect = drawnRect
        self.hitRect = hitRect ?? drawnRect
        self.anchor = CGPoint(x: drawnRect.midX, y: drawnRect.minY)
        self.accessibilityLabel = accessibilityLabel
        self.groupKey = groupKey
    }
}

// MARK: - 命中与气泡几何

/// 统计图交互命中与气泡定位的纯几何计算。
public enum TapChartGeometry {
    /// 气泡在图表坐标系内的建议中心与朝向。
    public struct CalloutPlacement: Sendable, Equatable {
        public let center: CGPoint
        public let showsAbove: Bool

        public init(center: CGPoint, showsAbove: Bool) {
            self.center = center
            self.showsAbove = showsAbove
        }
    }

    /// 过滤掉宽、高非正或坐标非有限值的无效标记，保证绘制、命中与读屏严格同源。
    public static func validMarks<ID: Hashable & Sendable>(
        in marks: [ChartMark<ID>]
    ) -> [ChartMark<ID>] {
        marks.filter { isValidRect($0.drawnRect) }
    }

    /// 将同一 `groupKey` 的有效标记合并为单个无障碍元素（取组内绘制矩形并集），避免百点矩阵等分块图产生上百个重复读屏焦点。
    public static func accessibilityMarks<ID: Hashable & Sendable>(
        in marks: [ChartMark<ID>]
    ) -> [ChartMark<ID>] {
        let valid = validMarks(in: marks)
        var result: [ChartMark<ID>] = []
        var groupIndexByKey: [String: Int] = [:]
        for mark in valid {
            guard let key = mark.groupKey else {
                result.append(mark)
                continue
            }
            if let existingIndex = groupIndexByKey[key] {
                let existing = result[existingIndex]
                let mergedRect = existing.drawnRect.union(mark.drawnRect)
                result[existingIndex] = ChartMark(
                    id: existing.id,
                    drawnRect: mergedRect,
                    hitRect: existing.hitRect.union(mark.hitRect),
                    accessibilityLabel: existing.accessibilityLabel,
                    groupKey: key
                )
            } else {
                groupIndexByKey[key] = result.count
                result.append(mark)
            }
        }
        return result
    }

    /// 按画出来的几何判定点击落点对应的标记：
    /// 1. 仅宽、高均为正且坐标有限的 `drawnRect` 参与判定，零尺寸标记永不命中。
    /// 2. 落点直接位于任意标记的 `drawnRect` 内时，取 `drawnRect` 中心距离落点最近的标记。
    /// 3. 否则在 `hitRect` 包含落点的标记中，取 `drawnRect` 中心距离落点最近的标记。
    /// 4. 若 `slop > 0` 且上述均未命中，则在 `hitRect` 距离不超过 `slop` 的标记中取最近者。
    /// 同距离平局时优先后绘制（位于上层）的标记。
    public static func markAt<ID: Hashable & Sendable>(
        point: CGPoint,
        marks: [ChartMark<ID>],
        slop: CGFloat = 0
    ) -> ChartMark<ID>? {
        guard point.x.isFinite, point.y.isFinite else { return nil }

        let drawable = marks.filter { isValidRect($0.drawnRect) }
        guard !drawable.isEmpty else { return nil }

        if let direct = nearestByDrawnCenter(
            to: point,
            among: drawable.filter { containsInclusively($0.drawnRect, point: point) }
        ) {
            return direct
        }

        if let expanded = nearestByDrawnCenter(
            to: point,
            among: drawable.filter { isValidRect($0.hitRect) && containsInclusively($0.hitRect, point: point) }
        ) {
            return expanded
        }

        guard slop.isFinite, slop > 0 else { return nil }
        let maxSlop = Double(slop)
        var bestMark: ChartMark<ID>?
        var bestEdgeDistance = Double.infinity
        var bestCenterDistanceSquared = Double.infinity

        for mark in drawable where isValidRect(mark.hitRect) {
            let edgeDistance = edgeDistance(from: point, to: mark.hitRect)
            guard edgeDistance <= maxSlop else { continue }
            let centerDistance = centerDistanceSquared(from: point, to: mark.drawnRect)
            if bestMark == nil
                || edgeDistance < bestEdgeDistance
                || (edgeDistance == bestEdgeDistance && centerDistance <= bestCenterDistanceSquared)
            {
                bestMark = mark
                bestEdgeDistance = edgeDistance
                bestCenterDistanceSquared = centerDistance
            }
        }

        return bestMark
    }

    /// 计算气泡相对于选中标记 `anchor` 与 `drawnRect` 的定位：
    /// 水平方向夹在图表边界内；纵向优先显示在标记上方，上方放不下且下方足够时翻至下方。
    public static func calloutPlacement<ID: Hashable & Sendable>(
        for mark: ChartMark<ID>,
        in chartBounds: CGRect,
        calloutSize: CGSize,
        verticalSpacing: CGFloat = 6,
        horizontalPadding: CGFloat = 4
    ) -> CalloutPlacement {
        let halfWidth = max(0, calloutSize.width) / 2
        let halfHeight = max(0, calloutSize.height) / 2
        let minCenterX = chartBounds.minX + horizontalPadding + halfWidth
        let maxCenterX = chartBounds.maxX - horizontalPadding - halfWidth
        let clampedX: CGFloat
        if minCenterX <= maxCenterX {
            clampedX = min(max(mark.anchor.x, minCenterX), maxCenterX)
        } else {
            clampedX = chartBounds.midX
        }

        let aboveTop = mark.anchor.y - verticalSpacing - calloutSize.height
        let aboveCenterY = mark.anchor.y - verticalSpacing - halfHeight
        if aboveTop >= chartBounds.minY {
            return CalloutPlacement(center: CGPoint(x: clampedX, y: aboveCenterY), showsAbove: true)
        }

        let belowBottom = mark.drawnRect.maxY + verticalSpacing + calloutSize.height
        let belowCenterY = mark.drawnRect.maxY + verticalSpacing + halfHeight
        if belowBottom <= chartBounds.maxY {
            return CalloutPlacement(center: CGPoint(x: clampedX, y: belowCenterY), showsAbove: false)
        }

        let spaceAbove = mark.anchor.y - chartBounds.minY
        let spaceBelow = chartBounds.maxY - mark.drawnRect.maxY
        if spaceBelow > spaceAbove {
            return CalloutPlacement(center: CGPoint(x: clampedX, y: belowCenterY), showsAbove: false)
        }
        return CalloutPlacement(center: CGPoint(x: clampedX, y: aboveCenterY), showsAbove: true)
    }

    enum ScrubAxis: Sendable, Equatable {
        case undecided
        case horizontal
        case vertical
    }

    static func resolvedScrubAxis(current: ScrubAxis, translation: CGSize) -> ScrubAxis {
        switch current {
        case .undecided:
            abs(translation.width) >= abs(translation.height) ? .horizontal : .vertical
        case .horizontal, .vertical:
            current
        }
    }

    static func isValidRect(_ rect: CGRect) -> Bool {
        rect.origin.x.isFinite
            && rect.origin.y.isFinite
            && rect.size.width.isFinite
            && rect.size.height.isFinite
            && rect.size.width > 0
            && rect.size.height > 0
    }

    private static func containsInclusively(_ rect: CGRect, point: CGPoint) -> Bool {
        point.x >= rect.minX
            && point.x <= rect.maxX
            && point.y >= rect.minY
            && point.y <= rect.maxY
    }

    private static func nearestByDrawnCenter<ID: Hashable & Sendable>(
        to point: CGPoint,
        among candidates: [ChartMark<ID>]
    ) -> ChartMark<ID>? {
        var bestMark: ChartMark<ID>?
        var bestDistanceSquared = Double.infinity

        for mark in candidates {
            let distance = centerDistanceSquared(from: point, to: mark.drawnRect)
            if bestMark == nil || distance <= bestDistanceSquared {
                bestMark = mark
                bestDistanceSquared = distance
            }
        }

        return bestMark
    }

    private static func centerDistanceSquared(from point: CGPoint, to rect: CGRect) -> Double {
        let dx = Double(point.x) - Double(rect.midX)
        let dy = Double(point.y) - Double(rect.midY)
        return dx * dx + dy * dy
    }

    private static func edgeDistance(from point: CGPoint, to rect: CGRect) -> Double {
        let dx = max(max(Double(rect.minX) - Double(point.x), 0), Double(point.x) - Double(rect.maxX))
        let dy = max(max(Double(rect.minY) - Double(point.y), 0), Double(point.y) - Double(rect.maxY))
        return hypot(dx, dy)
    }
}

// MARK: - 柱状图宽度预算布局

/// 计数柱状图的纯几何布局：柱间隔随柱数与画布宽收敛，保证每根柱恒有正宽且整列命中区按中线无缝切分。
public enum CountBarLayout {
    public struct Bar: Sendable, Equatable {
        public let index: Int
        public let value: Double
        public let drawnRect: CGRect
        public let hitRect: CGRect
        public var anchor: CGPoint { CGPoint(x: drawnRect.midX, y: drawnRect.minY) }

        public init(index: Int, value: Double, drawnRect: CGRect, hitRect: CGRect) {
            self.index = index
            self.value = value
            self.drawnRect = drawnRect
            self.hitRect = hitRect
        }
    }

    /// 在 `rect` 内按宽度预算排布 `count` 根柱。
    ///
    /// - 柱间隔在 `preferredSpacing`、单柱宽度的三分之一、以及维持 `minBarWidth` 所需上限之间取最小值；
    ///   柱数极密时自动收敛为 0，确保每根柱宽严格大于 0。
    /// - 相邻柱的 `hitRect` 在缝隙中点切分并贯通整列高度，互不重叠且无死区。
    public static func layout(
        count: Int,
        values: [Double],
        in rect: CGRect,
        preferredSpacing: CGFloat = 6,
        minBarWidth: CGFloat = 2
    ) -> [Bar] {
        guard count > 0, TapChartGeometry.isValidRect(rect) else { return [] }

        let sanitizedValues: [Double] = (0..<count).map { index in
            guard index < values.count else { return 0 }
            let value = values[index]
            return value.isFinite ? max(0, value) : 0
        }
        let peak = sanitizedValues.max() ?? 0

        let plotWidth = Double(rect.width)
        let plotHeight = Double(rect.height)
        let originX = Double(rect.minX)
        let maxX = Double(rect.maxX)
        let maxY = Double(rect.maxY)

        let spacing: Double
        if count == 1 {
            spacing = 0
        } else {
            let preferred = preferredSpacing.isFinite ? max(0, Double(preferredSpacing)) : 0
            let minBar = minBarWidth.isFinite ? max(0, Double(minBarWidth)) : 0
            let gapCount = Double(count - 1)
            let ratioCap = plotWidth / Double(count) / 3.0
            let minBarCap = max(0, (plotWidth - Double(count) * minBar) / gapCount)
            spacing = min(preferred, min(ratioCap, minBarCap))
        }

        let barWidth = (plotWidth - spacing * Double(count - 1)) / Double(count)
        let step = barWidth + spacing
        let zeroHeight = min(plotHeight, 2.0)
        let minPositiveHeight = min(plotHeight, 4.0)

        var horizontalSpans: [(left: Double, right: Double)] = []
        horizontalSpans.reserveCapacity(count)
        for index in 0..<count {
            let left = originX + Double(index) * step
            let right = index == count - 1 ? maxX : min(maxX, left + barWidth)
            horizontalSpans.append((left: left, right: right))
        }

        var result: [Bar] = []
        result.reserveCapacity(count)
        for index in 0..<count {
            let span = horizontalSpans[index]
            let value = sanitizedValues[index]
            let barHeight: Double
            if value > 0, peak > 0 {
                let proportional = plotHeight * (value / peak)
                barHeight = min(plotHeight, max(minPositiveHeight, proportional))
            } else {
                barHeight = zeroHeight
            }

            let drawnRect = CGRect(
                x: CGFloat(span.left),
                y: CGFloat(maxY - barHeight),
                width: CGFloat(span.right - span.left),
                height: CGFloat(barHeight)
            )

            let hitLeft = index == 0
                ? originX
                : (horizontalSpans[index - 1].right + span.left) / 2.0
            let hitRight = index == count - 1
                ? maxX
                : (span.right + horizontalSpans[index + 1].left) / 2.0
            let hitRect = CGRect(
                x: CGFloat(hitLeft),
                y: rect.minY,
                width: CGFloat(hitRight - hitLeft),
                height: rect.height
            )

            result.append(Bar(index: index, value: value, drawnRect: drawnRect, hitRect: hitRect))
        }

        return result
    }

    /// 按真实文字宽度预算疏化横轴刻度下标，保证首尾优先展示且相邻标签互不重叠。
    public static func axisLabelIndices(
        count: Int,
        plotWidth: CGFloat,
        minLabelWidth: CGFloat
    ) -> [Int] {
        guard count > 0, plotWidth.isFinite, plotWidth > 0 else { return [] }
        guard count > 1 else { return [0] }
        guard minLabelWidth.isFinite, minLabelWidth > 0 else { return Array(0..<count) }

        let width = Double(plotWidth)
        let labelWidth = Double(minLabelWidth)
        let epsilon = 1e-9

        func clampedLeft(for index: Int) -> Double {
            let center = (Double(index) + 0.5) * width / Double(count)
            return min(max(0, center - labelWidth / 2.0), max(0, width - labelWidth))
        }

        var selected: [Int] = [0]
        var occupiedRight = clampedLeft(for: 0) + labelWidth
        let lastIndex = count - 1
        let lastLeft = clampedLeft(for: lastIndex)

        if occupiedRight <= lastLeft + epsilon {
            for index in 1..<lastIndex {
                let left = clampedLeft(for: index)
                let right = left + labelWidth
                if left + epsilon >= occupiedRight && right <= lastLeft + epsilon {
                    selected.append(index)
                    occupiedRight = right
                }
            }
            selected.append(lastIndex)
        }

        return selected
    }
}

// MARK: - 水平比例条单一几何布局

/// 水平比例条的纯几何布局：正权重段共享宽度预算，绘制与命中共用同一份分段矩形；非正权重不生成标记。
public enum ProportionalStripLayout {
    public struct Segment: Sendable, Equatable {
        public let index: Int
        public let weight: Double
        public let share: Double
        public let drawnRect: CGRect
        public var hitRect: CGRect { drawnRect }
        public var anchor: CGPoint { CGPoint(x: drawnRect.midX, y: drawnRect.minY) }

        public init(index: Int, weight: Double, share: Double, drawnRect: CGRect) {
            self.index = index
            self.weight = weight
            self.share = share
            self.drawnRect = drawnRect
        }
    }

    /// 计算比例条正权重段的统一矩形；权重 `<= 0` 或非有限值的项不产生段，也不占用间隔预算。
    public static func layout(
        weights: [Double],
        in rect: CGRect,
        gap: CGFloat = 2,
        minSegmentWidth: CGFloat = 4
    ) -> [Segment] {
        guard TapChartGeometry.isValidRect(rect) else { return [] }

        let present: [(index: Int, weight: Double)] = weights.enumerated().compactMap { index, weight in
            guard weight.isFinite, weight > 0 else { return nil }
            return (index: index, weight: weight)
        }
        guard !present.isEmpty else { return [] }

        let total = present.reduce(0.0) { $0 + $1.weight }
        guard total.isFinite, total > 0 else { return [] }

        let plotWidth = Double(rect.width)
        let originX = Double(rect.minX)
        let maxX = Double(rect.maxX)
        let gapValue = gap.isFinite ? max(0, Double(gap)) : 0
        let minWidth = minSegmentWidth.isFinite ? max(0, Double(minSegmentWidth)) : 0
        let segmentCount = Double(present.count)
        let gapCount = Double(present.count - 1)

        let reservedWidth: Double
        let reservedGap: Double
        let remainder: Double

        if minWidth > 0 {
            let minimumBudget = minWidth * segmentCount + gapValue * gapCount
            let scale = min(1.0, plotWidth / minimumBudget)
            reservedWidth = minWidth * scale
            reservedGap = gapValue * scale
            remainder = max(0, plotWidth - minimumBudget)
        } else {
            reservedWidth = 0
            reservedGap = present.count > 1 ? min(gapValue, plotWidth / segmentCount / 3.0) : 0
            remainder = max(0, plotWidth - reservedGap * gapCount)
        }

        var cursor = originX
        var segments: [Segment] = []
        segments.reserveCapacity(present.count)

        for (offset, item) in present.enumerated() {
            let share = item.weight / total
            let computedRight = cursor + reservedWidth + remainder * share
            let left = min(cursor, maxX)
            let right = offset == present.count - 1 ? maxX : min(maxX, computedRight)
            let segmentWidth = max(0, right - left)

            if segmentWidth > 0 {
                let bounds = CGRect(
                    x: CGFloat(left),
                    y: rect.minY,
                    width: CGFloat(segmentWidth),
                    height: rect.height
                )
                segments.append(
                    Segment(index: item.index, weight: item.weight, share: share, drawnRect: bounds)
                )
            }
            cursor = computedRight + reservedGap
        }

        return segments
    }
}

// MARK: - 折线点与中线切分列命中布局

/// 折线图数据点的纯几何布局：每个点绘制外接方块，相邻点在中线处无缝切分整列命中区。
public enum LinePointLayout {
    public struct PointMark: Sendable, Equatable {
        public let index: Int
        public let center: CGPoint
        public let drawnRect: CGRect
        public let hitRect: CGRect
        public var anchor: CGPoint { CGPoint(x: drawnRect.midX, y: drawnRect.minY) }

        public init(index: Int, center: CGPoint, drawnRect: CGRect, hitRect: CGRect) {
            self.index = index
            self.center = center
            self.drawnRect = drawnRect
            self.hitRect = hitRect
        }
    }

    /// 为折线上的点生成绘制框与按相邻横坐标中线切分的整列命中区（首尾延伸至画布左右边缘）。
    public static func layout(
        points: [CGPoint],
        in rect: CGRect,
        pointRadius: CGFloat = 5
    ) -> [PointMark] {
        guard !points.isEmpty, TapChartGeometry.isValidRect(rect) else { return [] }

        let radius = pointRadius.isFinite && pointRadius > 0 ? pointRadius : 5
        let validEntries: [(index: Int, point: CGPoint)] = points.enumerated().compactMap { index, point in
            guard point.x.isFinite, point.y.isFinite else { return nil }
            return (index: index, point: point)
        }
        guard !validEntries.isEmpty else { return [] }

        let sorted = validEntries.sorted { lhs, rhs in
            if lhs.point.x != rhs.point.x {
                return lhs.point.x < rhs.point.x
            }
            return lhs.index < rhs.index
        }

        let originX = Double(rect.minX)
        let maxX = Double(rect.maxX)

        var horizontalBoundsByIndex: [Int: (left: Double, right: Double)] = [:]
        horizontalBoundsByIndex.reserveCapacity(sorted.count)

        for rank in sorted.indices {
            let currentX = Double(sorted[rank].point.x)

            var prevDistinctX: Double?
            var leftScan = rank - 1
            while leftScan >= 0 {
                let candidateX = Double(sorted[leftScan].point.x)
                if candidateX < currentX {
                    prevDistinctX = candidateX
                    break
                }
                leftScan -= 1
            }

            var nextDistinctX: Double?
            var rightScan = rank + 1
            while rightScan < sorted.count {
                let candidateX = Double(sorted[rightScan].point.x)
                if candidateX > currentX {
                    nextDistinctX = candidateX
                    break
                }
                rightScan += 1
            }

            let rawLeft = prevDistinctX.map { ($0 + currentX) / 2.0 } ?? originX
            let rawRight = nextDistinctX.map { (currentX + $0) / 2.0 } ?? maxX
            let clampedLeft = min(max(rawLeft, originX), maxX)
            let clampedRight = min(max(rawRight, clampedLeft), maxX)
            horizontalBoundsByIndex[sorted[rank].index] = (left: clampedLeft, right: clampedRight)
        }

        return validEntries.map { entry in
            let drawnRect = CGRect(
                x: entry.point.x - radius,
                y: entry.point.y - radius,
                width: radius * 2,
                height: radius * 2
            )
            let bounds = horizontalBoundsByIndex[entry.index] ?? (originX, maxX)
            let hitRect = CGRect(
                x: CGFloat(bounds.left),
                y: rect.minY,
                width: CGFloat(bounds.right - bounds.left),
                height: rect.height
            )
            return PointMark(index: entry.index, center: entry.point, drawnRect: drawnRect, hitRect: hitRect)
        }
    }
}

// MARK: - SwiftUI 交互式统计图容器

/// 单帧图表布局产物：由 `TapChartView` 统一消费，确保底图、标记、前景与命中完全同源。
public struct TapChartLayout<ID: Hashable & Sendable> {
    public let marks: [ChartMark<ID>]
    public let drawBackdrop: (inout GraphicsContext, CGSize) -> Void
    public let drawMark: (inout GraphicsContext, ChartMark<ID>, Bool) -> Void
    public let drawForeground: (inout GraphicsContext, CGSize) -> Void

    public init(
        marks: [ChartMark<ID>],
        drawBackdrop: @escaping (inout GraphicsContext, CGSize) -> Void = { _, _ in },
        drawMark: @escaping (inout GraphicsContext, ChartMark<ID>, Bool) -> Void,
        drawForeground: @escaping (inout GraphicsContext, CGSize) -> Void = { _, _ in }
    ) {
        self.marks = marks
        self.drawBackdrop = drawBackdrop
        self.drawMark = drawMark
        self.drawForeground = drawForeground
    }
}

/// 统计图默认液态玻璃气泡：等宽数字显示，不拦截手势且不对读屏重复播报。
public struct TapChartCallout: View {
    private let text: String

    public init(text: String) {
        self.text = text
    }

    public var body: some View {
        Text(verbatim: text)
            .font(ChogumiTypography.numericBadge)
            .foregroundStyle(.primary)
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .padding(.horizontal, ChogumiSpacing.sm)
            .padding(.vertical, ChogumiSpacing.xxs)
            .glassEffect(.regular, in: .capsule)
    }
}

/// 统一交互式统计图容器：
/// - 在单次几何求值中同时驱动 `Canvas` 绘制、`SpatialTapGesture` 与横向拖动擦选、选中气泡（或外置顶栏实时读数回调）以及 VoiceOver 子节点。
/// - 只有经过 `TapChartGeometry.validMarks` 过滤的实际绘制标记才会进入画布、命中表与无障碍树，测量候选不会泄漏。
public struct TapChartView<ID: Hashable & Sendable, Callout: View>: View {
    private let accessibilityLabel: String
    private let tapSlop: CGFloat
    private let showsCallout: Bool
    private let externalSelection: Binding<ID?>?
    private let onSelectionChanged: ((ChartMark<ID>?) -> Void)?
    private let makeLayout: (CGSize) -> TapChartLayout<ID>
    private let calloutContent: (ChartMark<ID>) -> Callout

    @State private var internalSelectedID: ID?
    @GestureState private var scrubAxis: TapChartGeometry.ScrubAxis = .undecided
    @State private var calloutSize: CGSize = .zero
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        accessibilityLabel: String,
        tapSlop: CGFloat = 8,
        showsCallout: Bool = true,
        selection: Binding<ID?>? = nil,
        onSelectionChanged: ((ChartMark<ID>?) -> Void)? = nil,
        layout: @escaping (CGSize) -> TapChartLayout<ID>,
        @ViewBuilder callout: @escaping (ChartMark<ID>) -> Callout
    ) {
        self.accessibilityLabel = accessibilityLabel
        self.tapSlop = tapSlop
        self.showsCallout = showsCallout
        self.externalSelection = selection
        self.onSelectionChanged = onSelectionChanged
        self.makeLayout = layout
        self.calloutContent = callout
    }

    private var effectiveSelectedID: ID? {
        externalSelection?.wrappedValue ?? internalSelectedID
    }

    private func updateSelectedID(_ next: ID?) {
        if let externalSelection {
            externalSelection.wrappedValue = next
        } else {
            internalSelectedID = next
        }
    }

    public var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let bounds = CGRect(origin: .zero, size: size)
            let layout = makeLayout(size)
            let validMarks = TapChartGeometry.validMarks(in: layout.marks)
            let a11yMarks = TapChartGeometry.accessibilityMarks(in: validMarks)
            let selectedMark = effectiveSelectedID.flatMap { id in validMarks.first { $0.id == id } }

            ZStack(alignment: .topLeading) {
                Canvas { context, canvasSize in
                    layout.drawBackdrop(&context, canvasSize)
                    for mark in validMarks {
                        layout.drawMark(&context, mark, isMarkSelected(mark, selectedMark: selectedMark))
                    }
                    layout.drawForeground(&context, canvasSize)
                }
                .contentShape(Rectangle())
                .gesture(
                    SpatialTapGesture(coordinateSpace: .local)
                        .onEnded { value in
                            handleTap(at: value.location, in: validMarks, selectedMark: selectedMark)
                        }
                )
                .simultaneousGesture(
                    DragGesture(minimumDistance: 12, coordinateSpace: .local)
                        .updating($scrubAxis) { value, state, _ in
                            state = TapChartGeometry.resolvedScrubAxis(
                                current: state,
                                translation: value.translation
                            )
                        }
                        .onChanged { value in
                            handleDragChanged(value, in: validMarks)
                        }
                )
                .accessibilityChildren {
                    ZStack(alignment: .topLeading) {
                        ForEach(a11yMarks) { mark in
                            Color.clear
                                .frame(width: mark.drawnRect.width, height: mark.drawnRect.height)
                                .offset(x: mark.drawnRect.minX, y: mark.drawnRect.minY)
                                .accessibilityElement()
                                .accessibilityLabel(mark.accessibilityLabel)
                                .accessibilityAddTraits(
                                    isMarkSelected(mark, selectedMark: selectedMark) ? [.isButton, .isSelected] : .isButton
                                )
                                .accessibilityAction {
                                    toggleSelection(mark, selectedMark: selectedMark)
                                }
                        }
                    }
                    .frame(
                        width: max(0, size.width),
                        height: max(0, size.height),
                        alignment: .topLeading
                    )
                }
                .accessibilityLabel(accessibilityLabel)

                if showsCallout, let selectedMark {
                    let placement = TapChartGeometry.calloutPlacement(
                        for: selectedMark,
                        in: bounds,
                        calloutSize: calloutSize
                    )
                    calloutContent(selectedMark)
                        .fixedSize()
                        .onGeometryChange(for: CGSize.self) { $0.size } action: { newSize in
                            calloutSize = newSize
                        }
                        .position(placement.center)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                        .transition(.opacity)
                }
            }
            .animation(
                reduceMotion ? .easeInOut(duration: 0.15) : .snappy(duration: 0.22),
                value: effectiveSelectedID
            )
            .onChange(of: selectedMark) { _, nextMark in
                onSelectionChanged?(nextMark)
            }
            .onDisappear {
                if effectiveSelectedID != nil {
                    updateSelectedID(nil)
                    onSelectionChanged?(nil)
                }
            }
        }
    }

    private func isMarkSelected(_ mark: ChartMark<ID>, selectedMark: ChartMark<ID>?) -> Bool {
        guard let selectedMark else { return false }
        if let group = mark.groupKey, let selectedGroup = selectedMark.groupKey {
            return group == selectedGroup
        }
        return mark.id == selectedMark.id
    }

    private func handleTap(at location: CGPoint, in marks: [ChartMark<ID>], selectedMark: ChartMark<ID>?) {
        guard let hit = TapChartGeometry.markAt(point: location, marks: marks, slop: tapSlop) else {
            updateSelectedID(nil)
            return
        }
        toggleSelection(hit, selectedMark: selectedMark)
    }

    private func handleDragChanged(_ value: DragGesture.Value, in marks: [ChartMark<ID>]) {
        guard TapChartGeometry.resolvedScrubAxis(
            current: scrubAxis,
            translation: value.translation
        ) == .horizontal else {
            return
        }
        if let hit = TapChartGeometry.markAt(point: value.location, marks: marks, slop: tapSlop) {
            updateSelectedID(hit.id)
        }
    }

    private func toggleSelection(_ mark: ChartMark<ID>, selectedMark: ChartMark<ID>?) {
        updateSelectedID(isMarkSelected(mark, selectedMark: selectedMark) ? nil : mark.id)
    }
}

public extension TapChartView where Callout == TapChartCallout {
    init(
        accessibilityLabel: String,
        tapSlop: CGFloat = 8,
        selection: Binding<ID?>? = nil,
        onSelectionChanged: ((ChartMark<ID>?) -> Void)? = nil,
        layout: @escaping (CGSize) -> TapChartLayout<ID>
    ) {
        self.init(
            accessibilityLabel: accessibilityLabel,
            tapSlop: tapSlop,
            showsCallout: true,
            selection: selection,
            onSelectionChanged: onSelectionChanged,
            layout: layout,
            callout: { mark in TapChartCallout(text: mark.accessibilityLabel) }
        )
    }
}

public extension TapChartView where Callout == EmptyView {
    /// 无遮挡顶栏读数模式：不绘制覆盖手指的浮动气泡，所有点按与横滑擦选直接回调给卡片顶栏实时读数。
    init(
        accessibilityLabel: String,
        tapSlop: CGFloat = 8,
        selection: Binding<ID?>? = nil,
        onSelectionChanged: ((ChartMark<ID>?) -> Void)? = nil,
        layout: @escaping (CGSize) -> TapChartLayout<ID>
    ) {
        self.init(
            accessibilityLabel: accessibilityLabel,
            tapSlop: tapSlop,
            showsCallout: false,
            selection: selection,
            onSelectionChanged: onSelectionChanged,
            layout: layout,
            callout: { _ in EmptyView() }
        )
    }
}
