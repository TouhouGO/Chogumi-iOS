import ChogumiModel
import SwiftUI

private enum WheelCapsuleMetrics {
    static let baseSlotStride: CGFloat = 56
    static let extraCharacterStride: CGFloat = 6
    static let minimumSlotStride: CGFloat = 38
    static let highlightHeight: CGFloat = 28
    static let highlightInset: CGFloat = 2
    static let dragMinimumDistance: CGFloat = ChogumiSpacing.sm
    static let dragStepThreshold: CGFloat = ChogumiSpacing.xl
    static let dragPredictedThreshold: CGFloat = 48
    static let neighborScaleReduction: Double = 0.14
    static let centerEmphasisThreshold: Double = 0.45
    static let boundaryResistanceFactor: Double = 0.22
    static let maxRubberBandOvershoot: Double = 0.20
    static let rubberBandSoftness: Double = 0.60
    static let fadeEdgeLocation: Double = 0.08
    static let fadeInnerLocation: Double = 0.22
}

/// 可复用横向滚轮胶囊选择器：居中固定高亮槽位，由连续 `Animatable` 滚筒轨道驱动各项水平滑动、缩放与渐隐，
/// 支持轻点左右邻项、胶囊直接拖拽、页面外部 1:1 跟手进度注入、窄容器等比收敛与系统减弱动态效果回落。
public struct WheelCapsulePicker<Item: Hashable & Sendable>: View {
    public let items: [Item]
    @Binding public var selection: Item
    public let wrapsAround: Bool
    public let externalStepProgress: Double
    public let accessibilityTitle: String
    public let onReselectCurrent: (@MainActor () -> Void)?
    public let label: (Item) -> String

    @State private var continuousStep: Double
    @State private var localDragStepProgress: Double = 0
    @State private var lastProgressDirection: Int = 0
    @GestureState private var isCapsuleDragging = false

    @ScaledMetric(relativeTo: .subheadline) private var baseSlotStride: CGFloat = WheelCapsuleMetrics.baseSlotStride
    @ScaledMetric(relativeTo: .subheadline) private var extraCharacterStride: CGFloat = WheelCapsuleMetrics.extraCharacterStride
    @ScaledMetric(relativeTo: .subheadline) private var minimumSlotStride: CGFloat = WheelCapsuleMetrics.minimumSlotStride
    @ScaledMetric(relativeTo: .subheadline) private var highlightHeight: CGFloat = WheelCapsuleMetrics.highlightHeight
    @ScaledMetric(relativeTo: .subheadline) private var capsuleHeight: CGFloat = ChogumiControlMetrics.wheelCapsuleHeight

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        items: [Item],
        selection: Binding<Item>,
        wrapsAround: Bool = true,
        externalStepProgress: Double = 0,
        accessibilityTitle: String = "切换选项",
        onReselectCurrent: (@MainActor () -> Void)? = nil,
        label: @escaping (Item) -> String
    ) {
        self.items = items
        self._selection = selection
        self.wrapsAround = wrapsAround
        self.externalStepProgress = externalStepProgress.isFinite ? externalStepProgress : 0
        self.accessibilityTitle = accessibilityTitle
        self.onReselectCurrent = onReselectCurrent
        self.label = label
        let initialIndex = Self.resolvedIndex(of: selection.wrappedValue, in: items) ?? 0
        self._continuousStep = State(initialValue: Double(initialIndex))
    }

    /// 解析 `selection` 在 `items` 中的索引；未命中时回落首项索引（空数组返回 `nil`）。
    public nonisolated static func resolvedIndex(of selection: Item, in items: [Item]) -> Int? {
        guard !items.isEmpty else { return nil }
        return items.firstIndex(of: selection) ?? 0
    }

    /// 计算从 `currentIndex` 切至 `targetIndex` 的最短有符号步长：
    /// `wrapsAround == true` 时在环形序列中取 `-(count/2)...(count/2)` 最短路径（如 `4 -> 0` 为 `+1`、`0 -> 4` 为 `-1`）；
    /// 偶数项对径平局（如 2 项滚轮 `0 <-> 1`）按手势方向提示 `preferredDirection` 保持顺向滚动。
    public nonisolated static func shortestSignedDelta(
        from currentIndex: Int,
        to targetIndex: Int,
        count: Int,
        wrapsAround: Bool,
        preferredDirection: Int = 0
    ) -> Int {
        guard count > 1 else { return 0 }
        let safeCurrent = min(max(currentIndex, 0), count - 1)
        let safeTarget = min(max(targetIndex, 0), count - 1)
        let direct = safeTarget - safeCurrent
        guard wrapsAround else { return direct }
        var wrapped = (direct % count + count) % count
        if count.isMultiple(of: 2) && wrapped == count / 2 {
            return preferredDirection < 0 ? -wrapped : wrapped
        }
        if wrapped > count / 2 {
            wrapped -= count
        }
        return wrapped
    }

    /// 将水平手势位移映射为连续滚轮步进进度（左滑 `translationX < 0` 为正，把右侧下一项拉向中心；超 `±1.0` 阻尼收敛至 `±1.2`）。
    public nonisolated static func interactiveStepProgress(
        forTranslationX translationX: CGFloat,
        fullStepDistance: CGFloat,
        canStepPrevious: Bool = true,
        canStepNext: Bool = true
    ) -> Double {
        guard fullStepDistance > 0, translationX.isFinite else { return 0 }
        let raw = Double(-translationX / fullStepDistance)
        if (raw > 0 && !canStepNext) || (raw < 0 && !canStepPrevious) {
            let limit = WheelCapsuleMetrics.boundaryResistanceFactor
            return min(max(raw * limit, -limit), limit)
        }
        let absRaw = abs(raw)
        guard absRaw > 1.0 else { return raw }
        let excess = absRaw - 1.0
        let damped = 1.0 + min(
            WheelCapsuleMetrics.maxRubberBandOvershoot,
            excess * WheelCapsuleMetrics.maxRubberBandOvershoot / (excess + WheelCapsuleMetrics.rubberBandSoftness)
        )
        return raw >= 0 ? damped : -damped
    }

    /// 根据松手位移与瞬时速度判定滚轮步进方向（左滑返回 `+1`，右滑返回 `-1`，取消或未达阈值返回 `0`）。
    public nonisolated static func interactiveStepDelta(
        forTranslationX translationX: CGFloat,
        velocityX: CGFloat,
        isCancelled: Bool = false,
        distanceThreshold: CGFloat,
        velocityThreshold: CGFloat
    ) -> Int {
        guard !isCancelled, translationX.isFinite, velocityX.isFinite else { return 0 }
        if translationX <= -distanceThreshold || velocityX <= -velocityThreshold {
            return 1
        }
        if translationX >= distanceThreshold || velocityX >= velocityThreshold {
            return -1
        }
        return 0
    }

    /// 按偏移步长 `delta` 计算目标项；`wrapsAround == true` 时环形回绕，否则钳制在首尾边界。
    public nonisolated static func steppedItem(
        from selection: Item,
        by delta: Int,
        in items: [Item],
        wrapsAround: Bool = true
    ) -> Item? {
        guard let currentIndex = resolvedIndex(of: selection, in: items) else { return nil }
        guard items.count > 1, delta != 0 else { return items[currentIndex] }
        if wrapsAround {
            let nextIndex = ((currentIndex + delta) % items.count + items.count) % items.count
            return items[nextIndex]
        }
        let clampedIndex = min(max(currentIndex + delta, 0), items.count - 1)
        return items[clampedIndex]
    }

    /// 返回当前项及其左右相邻预览项（仅 1 项时左右为空，2 项非循环按边界显示）。
    public nonisolated static func neighborItems(
        around selection: Item,
        in items: [Item],
        wrapsAround: Bool = true
    ) -> (previous: Item?, current: Item?, next: Item?) {
        guard let index = resolvedIndex(of: selection, in: items) else {
            return (nil, nil, nil)
        }
        let current = items[index]
        guard items.count > 1 else {
            return (nil, current, nil)
        }
        let previous: Item? = if index > 0 {
            items[index - 1]
        } else if wrapsAround {
            items[items.count - 1]
        } else {
            nil
        }
        let next: Item? = if index + 1 < items.count {
            items[index + 1]
        } else if wrapsAround {
            items[0]
        } else {
            nil
        }
        return (previous, current, next)
    }

    public var body: some View {
        let neighbors = Self.neighborItems(around: selection, in: items, wrapsAround: wrapsAround)

        if let current = neighbors.current {
            let resolvedLabels = items.map(label)
            let maxChars = resolvedLabels.map(\.count).max() ?? 2
            let horizontalPadding = ChogumiSpacing.xxs
            let preferredSlotStride = baseSlotStride + CGFloat(max(0, maxChars - 2)) * extraCharacterStride
            let preferredTrackWidth = items.count <= 1 ? (preferredSlotStride + ChogumiSpacing.md) : (preferredSlotStride * 3)
            let minTrackWidth = items.count <= 1 ? (minimumSlotStride + ChogumiSpacing.xs) : (minimumSlotStride * 3)
            let preferredOuterWidth = preferredTrackWidth + horizontalPadding * 2
            let minimumOuterWidth = min(preferredOuterWidth, minTrackWidth + horizontalPadding * 2)
            let outerHitHeight = max(capsuleHeight, ChogumiControlMetrics.secondaryButtonHitHeight)
            let effectivePosition = continuousStep + (reduceMotion ? 0 : (localDragStepProgress + externalStepProgress))

            WheelCapsuleSizingLayout(
                preferredWidth: preferredOuterWidth,
                minimumWidth: minimumOuterWidth,
                height: outerHitHeight
            ) {
                GeometryReader { proxy in
                    let outerWidth = max(proxy.size.width, minimumOuterWidth)
                    let trackWidth = max(outerWidth - horizontalPadding * 2, minimumSlotStride)
                    let slotStride = items.count <= 1 ? trackWidth : (trackWidth / 3.0)

                    ZStack {
                        Capsule()
                            .fill(ChogumiColors.surfaceRaised)
                            .frame(
                                width: max(slotStride - WheelCapsuleMetrics.highlightInset, ChogumiSpacing.xl),
                                height: highlightHeight
                            )
                            .accessibilityHidden(true)

                        WheelDrumTrack(
                            position: effectivePosition,
                            labels: resolvedLabels,
                            wrapsAround: wrapsAround,
                            slotStride: slotStride,
                            trackHeight: capsuleHeight
                        )
                        .frame(width: trackWidth, height: capsuleHeight)
                        .clipped()
                        .mask {
                            WheelEdgeFadeMask(
                                hasLeadingNeighbor: hasLeadingVisualNeighbor(at: effectivePosition, neighbors: neighbors),
                                hasTrailingNeighbor: hasTrailingVisualNeighbor(at: effectivePosition, neighbors: neighbors)
                            )
                        }

                        if items.count > 1 {
                            HStack(spacing: 0) {
                                if neighbors.previous != nil {
                                    Button {
                                        step(by: -1)
                                    } label: {
                                        Color.clear
                                            .frame(width: slotStride, height: capsuleHeight)
                                            .contentShape(.rect)
                                    }
                                    .buttonStyle(.plain)
                                } else {
                                    Color.clear
                                        .frame(width: slotStride, height: capsuleHeight)
                                }

                                if let onReselectCurrent {
                                    Button {
                                        onReselectCurrent()
                                    } label: {
                                        Color.clear
                                            .frame(width: slotStride, height: capsuleHeight)
                                            .contentShape(.rect)
                                    }
                                    .buttonStyle(.plain)
                                } else {
                                    Color.clear
                                        .frame(width: slotStride, height: capsuleHeight)
                                }

                                if neighbors.next != nil {
                                    Button {
                                        step(by: 1)
                                    } label: {
                                        Color.clear
                                            .frame(width: slotStride, height: capsuleHeight)
                                            .contentShape(.rect)
                                    }
                                    .buttonStyle(.plain)
                                } else {
                                    Color.clear
                                        .frame(width: slotStride, height: capsuleHeight)
                                }
                            }
                            .frame(width: trackWidth, height: capsuleHeight)
                        } else if let onReselectCurrent {
                            Button {
                                onReselectCurrent()
                            } label: {
                                Color.clear
                                    .frame(width: trackWidth, height: capsuleHeight)
                                    .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, horizontalPadding)
                    .frame(width: outerWidth, height: capsuleHeight)
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .frame(width: outerWidth, height: proxy.size.height)
                    .contentShape(.capsule)
                    .highPriorityGesture(horizontalStepGesture(slotStride: slotStride, neighbors: neighbors))
                }
            }
            .onAppear {
                syncContinuousStep(to: selection, animated: false)
            }
            .onChange(of: items) { _, nextItems in
                let resetIndex = Self.resolvedIndex(of: selection, in: nextItems) ?? 0
                withTransaction(Transaction(animation: nil)) {
                    continuousStep = Double(resetIndex)
                    localDragStepProgress = 0
                    lastProgressDirection = 0
                }
            }
            .onChange(of: externalStepProgress) { _, progress in
                if progress > 0.01 {
                    lastProgressDirection = 1
                } else if progress < -0.01 {
                    lastProgressDirection = -1
                }
            }
            .onChange(of: selection) { _, nextSelection in
                syncContinuousStep(to: nextSelection, animated: true)
            }
            .onChange(of: isCapsuleDragging) { _, dragging in
                if !dragging, localDragStepProgress != 0 {
                    withAnimation(wheelAnimation) {
                        localDragStepProgress = 0
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: accessibilityTitle))
            .accessibilityValue(Text(verbatim: label(current)))
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment:
                    step(by: 1)
                case .decrement:
                    step(by: -1)
                @unknown default:
                    break
                }
            }
        }
    }

    private var wheelAnimation: Animation? {
        // 减弱动态效果下禁止空间位移动画，直接落定目标槽位。
        ChogumiMotion.resolved(ChogumiMotion.wheelSlide, reducedMotion: reduceMotion, allowCrossFade: false)
    }

    private func hasLeadingVisualNeighbor(
        at position: Double,
        neighbors: (previous: Item?, current: Item?, next: Item?)
    ) -> Bool {
        if wrapsAround && items.count > 1 {
            return true
        }
        return neighbors.previous != nil || position > 0.05
    }

    private func hasTrailingVisualNeighbor(
        at position: Double,
        neighbors: (previous: Item?, current: Item?, next: Item?)
    ) -> Bool {
        if wrapsAround && items.count > 1 {
            return true
        }
        return neighbors.next != nil || position < Double(max(items.count - 1, 0)) - 0.05
    }

    private func horizontalStepGesture(
        slotStride: CGFloat,
        neighbors: (previous: Item?, current: Item?, next: Item?)
    ) -> some Gesture {
        DragGesture(minimumDistance: WheelCapsuleMetrics.dragMinimumDistance, coordinateSpace: .local)
            .updating($isCapsuleDragging) { _, state, _ in
                state = true
            }
            .onChanged { value in
                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                let progress = Self.interactiveStepProgress(
                    forTranslationX: value.translation.width,
                    fullStepDistance: max(slotStride, 1),
                    canStepPrevious: neighbors.previous != nil,
                    canStepNext: neighbors.next != nil
                )
                withTransaction(Transaction(animation: nil)) {
                    localDragStepProgress = progress
                    if progress > 0.01 {
                        lastProgressDirection = 1
                    } else if progress < -0.01 {
                        lastProgressDirection = -1
                    }
                }
            }
            .onEnded { value in
                let width = value.translation.width
                let predicted = value.predictedEndTranslation.width
                let isHorizontal = abs(width) > abs(value.translation.height)
                var delta = 0
                if isHorizontal {
                    if width <= -WheelCapsuleMetrics.dragStepThreshold
                        || predicted <= -WheelCapsuleMetrics.dragPredictedThreshold {
                        delta = 1
                    } else if width >= WheelCapsuleMetrics.dragStepThreshold
                        || predicted >= WheelCapsuleMetrics.dragPredictedThreshold {
                        delta = -1
                    }
                }
                if delta != 0 {
                    step(by: delta)
                } else {
                    withAnimation(wheelAnimation) {
                        localDragStepProgress = 0
                    }
                }
            }
    }

    private func step(by delta: Int) {
        guard let next = Self.steppedItem(from: selection, by: delta, in: items, wrapsAround: wrapsAround),
              next != selection else {
            withAnimation(wheelAnimation) {
                localDragStepProgress = 0
            }
            return
        }
        let currentSlot = Int(continuousStep.rounded())
        lastProgressDirection = 0
        withAnimation(wheelAnimation) {
            continuousStep = Double(currentSlot + delta)
            localDragStepProgress = 0
        }
        // 滚轮滚动动效仅驱动胶囊自身 `continuousStep`，不向外部绑定泄漏事务动画导致翻页舞台离屏槽穿越视口。
        selection = next
    }

    private func syncContinuousStep(to targetSelection: Item, animated: Bool) {
        guard !items.isEmpty, let targetIndex = Self.resolvedIndex(of: targetSelection, in: items) else {
            return
        }
        let directionHint = lastProgressDirection
        lastProgressDirection = 0
        let currentSlot = Int(continuousStep.rounded())
        let delta: Int
        if wrapsAround && items.count > 1 {
            let count = items.count
            let currentIndex = ((currentSlot % count) + count) % count
            guard currentIndex != targetIndex else { return }
            delta = Self.shortestSignedDelta(
                from: currentIndex,
                to: targetIndex,
                count: count,
                wrapsAround: true,
                preferredDirection: directionHint
            )
        } else {
            guard currentSlot != targetIndex else { return }
            delta = targetIndex - currentSlot
        }
        let nextStep = Double(currentSlot + delta)
        if animated {
            withAnimation(wheelAnimation) {
                continuousStep = nextStep
                localDragStepProgress = 0
            }
        } else {
            withTransaction(Transaction(animation: nil)) {
                continuousStep = nextStep
                localDragStepProgress = 0
            }
        }
    }
}

private struct WheelCapsuleSizingLayout: Layout {
    let preferredWidth: CGFloat
    let minimumWidth: CGFloat
    let height: CGFloat

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        let safePreferred = max(preferredWidth, minimumWidth)
        let resolvedWidth: CGFloat
        if let proposedWidth = proposal.width, proposedWidth.isFinite {
            resolvedWidth = min(safePreferred, max(minimumWidth, proposedWidth))
        } else {
            resolvedWidth = safePreferred
        }
        return CGSize(width: resolvedWidth, height: height)
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        guard let first = subviews.first else { return }
        first.place(
            at: CGPoint(x: bounds.midX, y: bounds.midY),
            anchor: .center,
            proposal: ProposedViewSize(width: bounds.width, height: bounds.height)
        )
    }
}

private struct WheelDrumTrack: View, Animatable {
    var position: Double
    let labels: [String]
    let wrapsAround: Bool
    let slotStride: CGFloat
    let trackHeight: CGFloat

    nonisolated var animatableData: Double {
        get { position }
        set { position = newValue }
    }

    var body: some View {
        let safePosition = position.isFinite ? position : 0
        let centerSlot = Int(safePosition.rounded())

        ZStack {
            ForEach((centerSlot - 2)...(centerSlot + 2), id: \.self) { slot in
                if let itemIndex = resolvedItemIndex(for: slot) {
                    let delta = Double(slot) - safePosition
                    let absDelta = abs(delta)
                    let scale = 1.0 - WheelCapsuleMetrics.neighborScaleReduction * min(absDelta, 1.0)
                    let opacity = slotOpacity(for: absDelta)
                    let isCentered = absDelta < WheelCapsuleMetrics.centerEmphasisThreshold

                    Text(verbatim: labels[itemIndex])
                        .font(ChogumiTypography.actionSecondary)
                        .fontWeight(isCentered ? .semibold : .medium)
                        .foregroundStyle(isCentered ? ChogumiColors.inkPrimary : ChogumiColors.inkSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(width: slotStride, height: trackHeight)
                        .scaleEffect(scale)
                        .opacity(opacity)
                        .offset(x: CGFloat(delta) * slotStride)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func resolvedItemIndex(for slot: Int) -> Int? {
        let count = labels.count
        guard count > 0 else { return nil }
        if count == 1 || !wrapsAround {
            return (0..<count).contains(slot) ? slot : nil
        }
        return ((slot % count) + count) % count
    }

    private func slotOpacity(for absDelta: Double) -> Double {
        if absDelta <= 1.0 {
            return 1.0 - 0.50 * absDelta
        }
        return max(0.0, 0.50 * (1.85 - absDelta) / 0.85)
    }
}

private struct WheelEdgeFadeMask: View {
    let hasLeadingNeighbor: Bool
    let hasTrailingNeighbor: Bool

    var body: some View {
        LinearGradient(
            stops: [
                .init(color: .black.opacity(hasLeadingNeighbor ? 0.38 : 1.0), location: 0.0),
                .init(color: .black.opacity(hasLeadingNeighbor ? 0.85 : 1.0), location: WheelCapsuleMetrics.fadeEdgeLocation),
                .init(color: .black, location: WheelCapsuleMetrics.fadeInnerLocation),
                .init(color: .black, location: 1.0 - WheelCapsuleMetrics.fadeInnerLocation),
                .init(color: .black.opacity(hasTrailingNeighbor ? 0.85 : 1.0), location: 1.0 - WheelCapsuleMetrics.fadeEdgeLocation),
                .init(color: .black.opacity(hasTrailingNeighbor ? 0.38 : 1.0), location: 1.0),
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
    }
}

#if DEBUG
#Preview("Wheel Capsule - Progress States") {
    @Previewable @State var state: CollectionType = .doing
    ZStack {
        ChogumiCanvasBackdrop()
        WheelCapsulePicker(
            items: CollectionType.progressDisplayOrder,
            selection: $state,
            accessibilityTitle: "收藏状态"
        ) { item in
            item.displayLabel(for: .anime)
        }
    }
}

#Preview("Wheel Capsule - Search 2-Item Cyclic") {
    @Previewable @State var sort: SearchSort = .rank
    ZStack {
        ChogumiCanvasBackdrop()
        WheelCapsulePicker(
            items: [.rank, .collects],
            selection: $sort,
            accessibilityTitle: "排序方式"
        ) { item in
            item.displayLabel()
        }
    }
}
#endif
