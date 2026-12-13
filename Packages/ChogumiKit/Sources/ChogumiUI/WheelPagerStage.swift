import Observation
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

// MARK: - 共享滚轮 1:1 横向跟手翻页度量与纯算法

/// 「进度」与「全站搜索」共用的横向滚轮 1:1 跟手翻页手势与几何常量表。
public enum ChogumiWheelSwipeMetrics {
    /// 松手触发翻页的容器宽度占比阈值（结合上限 `maxCommitDistance` 取较小值）。
    public nonisolated static let commitWidthRatio: CGFloat = 0.24
    /// 松手触发翻页的位移阈值上限（pt）。
    public nonisolated static let maxCommitDistance: CGFloat = 96
    /// 松手触发翻页的瞬时速度阈值（pt/s）。
    public nonisolated static let commitVelocityThreshold: CGFloat = 420
    /// 横向主轴判定比：仅在横向分量显著大于纵向分量时接管，确保纵向滚动与下拉刷新零干扰。
    public nonisolated static let horizontalDominanceRatio: CGFloat = 1.25
    /// 反向甩回取消翻页的位移容差（pt）。
    public nonisolated static let reverseCancelSlack: CGFloat = ChogumiSpacing.sm
    /// 容器宽度尚未上报时的安全回退宽度（pt）。
    public nonisolated static let fallbackPageWidth: CGFloat = 393
    /// 容器宽度变化触发同步更新的最小阈值（pt）。
    public nonisolated static let widthChangeEpsilon: CGFloat = 0.5
    /// 水平裁切遮罩上下延展余量（pt），保留纵向内容进入顶栏柔边虚化与底部悬浮底栏的完整视觉通透。
    public nonisolated static let verticalClipBleed: CGFloat = 1000
}

/// 横向三槽循环翻页舞台中的单个可见页面槽位。
public struct ChogumiWheelPagerSlot<Item: Hashable & Sendable>: Equatable, Sendable {
    public let item: Item
    public let slotIndex: Int

    public init(item: Item, slotIndex: Int) {
        self.item = item
        self.slotIndex = slotIndex
    }
}

/// 滚轮横向翻页纯数学推导（无副作用，供 `ChogumiUITests` 与共享翻页舞台唯一复用）。
public enum ChogumiWheelSwipeMath {
    /// 根据松手位移与瞬时速度判定翻页步长（左滑前进 `+1`、右滑后退 `-1`、取消或回弹 `0`）。
    public nonisolated static func resolveStepDelta(
        translationX: CGFloat,
        velocityX: CGFloat,
        pageWidth: CGFloat,
        isCancelled: Bool
    ) -> Int {
        guard !isCancelled, translationX.isFinite, velocityX.isFinite else {
            return 0
        }
        let effectiveWidth = pageWidth > 0 ? pageWidth : ChogumiWheelSwipeMetrics.fallbackPageWidth
        let distanceThreshold = min(
            effectiveWidth * ChogumiWheelSwipeMetrics.commitWidthRatio,
            ChogumiWheelSwipeMetrics.maxCommitDistance
        )
        let velocityThreshold = ChogumiWheelSwipeMetrics.commitVelocityThreshold

        if velocityX <= -velocityThreshold {
            return translationX > ChogumiWheelSwipeMetrics.reverseCancelSlack ? 0 : 1
        }
        if velocityX >= velocityThreshold {
            return translationX < -ChogumiWheelSwipeMetrics.reverseCancelSlack ? 0 : -1
        }
        if translationX <= -distanceThreshold {
            return 1
        }
        if translationX >= distanceThreshold {
            return -1
        }
        return 0
    }

    /// 计算当前选中项在 1:1 跟手翻页舞台中需要挂载的可见页面槽位（常规三槽 `-1 / 0 / +1`，两项时按拖向动态放位）。
    public nonisolated static func visibleSlots<Item: Hashable & Sendable>(
        for current: Item,
        in items: [Item],
        wrapsAround: Bool = true,
        pageWidth: CGFloat,
        dragOffsetX: CGFloat = 0,
        reduceMotion: Bool
    ) -> [ChogumiWheelPagerSlot<Item>] {
        guard !reduceMotion, pageWidth > 0, items.count > 1 else {
            return [ChogumiWheelPagerSlot(item: current, slotIndex: 0)]
        }
        let previous = WheelCapsulePicker.steppedItem(
            from: current,
            by: -1,
            in: items,
            wrapsAround: wrapsAround
        )
        let next = WheelCapsulePicker.steppedItem(
            from: current,
            by: 1,
            in: items,
            wrapsAround: wrapsAround
        )
        var slots = [ChogumiWheelPagerSlot(item: current, slotIndex: 0)]
        if let previous, let next, previous == next, previous != current {
            let neighborSlot = dragOffsetX < 0 ? 1 : -1
            slots.append(ChogumiWheelPagerSlot(item: previous, slotIndex: neighborSlot))
            return slots
        }
        if let previous, previous != current {
            slots.append(ChogumiWheelPagerSlot(item: previous, slotIndex: -1))
        }
        if let next, next != current, next != previous {
            slots.append(ChogumiWheelPagerSlot(item: next, slotIndex: 1))
        }
        return slots
    }

    /// 单个槽位相对于舞台原点的静态排位偏移（`-pageWidth / 0 / +pageWidth`）。
    /// 该偏移只表达槽位拓扑排位，严禁参与任何动画插值（否则跨 2 步切页或 2/3 项循环切页时会令离屏槽从 `-W` 穿越视口飞向 `+W`）。
    public nonisolated static func slotBaseOffsetX(
        slotIndex: Int,
        pageWidth: CGFloat,
        reduceMotion: Bool
    ) -> CGFloat {
        guard !reduceMotion, pageWidth.isFinite, pageWidth > 0 else {
            return 0
        }
        return CGFloat(slotIndex) * pageWidth
    }

    /// 整条三槽刚性轨道随跟手拖拽与松手落定动画产生的统一水平位移。
    public nonisolated static func trackOffsetX(
        dragOffsetX: CGFloat,
        reduceMotion: Bool
    ) -> CGFloat {
        guard !reduceMotion, dragOffsetX.isFinite else {
            return 0
        }
        return dragOffsetX
    }
}

/// 水平轴向锁定拖拽策略（无副作用纯算法，供滚轮舞台与页内横向浮雕画廊共享并直接覆盖单测）。
public enum ChogumiHorizontalPanPolicy {
    /// 判定在给定触点横坐标下，页内横向手势是否应接收该触点（避让左边缘 `<= 28pt` 侧栏滑出区）。
    public nonisolated static func shouldReceiveTouch(
        isEnabled: Bool,
        locationX: CGFloat,
        edgeWidth: CGFloat = ChogumiControlMetrics.screenEdgeSwipeWidth
    ) -> Bool {
        ChogumiEdgeSwipePolicy.shouldReceiveContentHorizontalTouch(
            isEnabled: isEnabled,
            locationX: locationX,
            edgeWidth: edgeWidth
        )
    }

    /// 判定当前手势位移/瞬时速度是否满足横向主轴显著占优（`dx > dy * 1.25` 且 `dx > 0`），
    /// 确保纵向滚动与 `.refreshable` 下拉刷新当帧放行。
    public nonisolated static func shouldBegin(
        isEnabled: Bool,
        velocity: CGPoint,
        translation: CGPoint,
        dominanceRatio: CGFloat = ChogumiWheelSwipeMetrics.horizontalDominanceRatio
    ) -> Bool {
        guard isEnabled,
              velocity.x.isFinite, velocity.y.isFinite,
              translation.x.isFinite, translation.y.isFinite,
              dominanceRatio.isFinite, dominanceRatio > 0 else {
            return false
        }
        let hasVelocity = abs(velocity.x) > 1 || abs(velocity.y) > 1
        let dx = hasVelocity ? abs(velocity.x) : abs(translation.x)
        let dy = hasVelocity ? abs(velocity.y) : abs(translation.y)
        return dx > 0 && dx > dy * dominanceRatio
    }

    /// 判定外部 `UIScrollView` 拖动手势是否应等待当前水平轴向手势失败后再启动：
    /// 仅阻塞纵向滚动容器（非横向可滚动 `UIScrollView`），放行横向滚动条与非滚动手势。
    public nonisolated static func shouldRequireFailureOfVerticalScroll(
        isEnabled: Bool,
        contentWidth: CGFloat,
        boundsWidth: CGFloat
    ) -> Bool {
        guard isEnabled, contentWidth.isFinite, boundsWidth.isFinite else {
            return false
        }
        let isHorizontallyScrollable = contentWidth > boundsWidth + 1
        return !isHorizontallyScrollable
    }
}

/// 页内循环横向画廊（如探索页影院浮雕画廊）的跟手位移钳制、切卡决策与循环索引纯算法。
public enum ChogumiHorizontalCarouselSwipeMath {
    /// 影院画廊卡片保持挂载的 `abs(effectiveDelta)` 上限。
    public nonisolated static let visibilityDeltaLimit: CGFloat = 1.85
    /// 单次跟手拖移允许偏离中心的最大步幅倍数（严格小于 `1.75` 渐隐阈值与 `1.85` 卸载上限，确保拖拽任意距离都不会令当前卡消失）。
    public nonisolated static let maxDragStepMultiple: CGFloat = 1.25

    /// 钳制横向跟手位移，确保 `abs(dragOffsetX / stepOffset) <= maxStepMultiple` 并在减弱动态效果下归零。
    public nonisolated static func clampedDragOffsetX(
        _ rawTranslationX: CGFloat,
        stepOffset: CGFloat,
        itemCount: Int,
        reduceMotion: Bool,
        maxStepMultiple: CGFloat = maxDragStepMultiple
    ) -> CGFloat {
        guard !reduceMotion,
              itemCount > 1,
              rawTranslationX.isFinite,
              stepOffset.isFinite, stepOffset > 0,
              maxStepMultiple.isFinite, maxStepMultiple > 0 else {
            return 0
        }
        let maxOffset = stepOffset * maxStepMultiple
        return min(max(rawTranslationX, -maxOffset), maxOffset)
    }

    /// 根据松手位移、瞬时速度与取消状态解析切卡步长（左滑 `+1`、右滑 `-1`、取消或回弹 `0`）。
    public nonisolated static func resolveStepDelta(
        translationX: CGFloat,
        velocityX: CGFloat,
        commitDistance: CGFloat,
        commitVelocity: CGFloat,
        itemCount: Int,
        isCancelled: Bool,
        reverseCancelSlack: CGFloat = ChogumiWheelSwipeMetrics.reverseCancelSlack
    ) -> Int {
        guard !isCancelled,
              itemCount > 1,
              translationX.isFinite,
              velocityX.isFinite,
              commitDistance.isFinite, commitDistance > 0,
              commitVelocity.isFinite, commitVelocity > 0,
              reverseCancelSlack.isFinite, reverseCancelSlack >= 0 else {
            return 0
        }
        if velocityX <= -commitVelocity {
            return translationX > reverseCancelSlack ? 0 : 1
        }
        if velocityX >= commitVelocity {
            return translationX < -reverseCancelSlack ? 0 : -1
        }
        if translationX <= -commitDistance {
            return 1
        }
        if translationX >= commitDistance {
            return -1
        }
        return 0
    }

    /// 计算循环画廊推进 `stepDelta` 后的安全索引。
    public nonisolated static func steppedIndex(
        from currentIndex: Int,
        by stepDelta: Int,
        count: Int
    ) -> Int {
        guard count > 0 else { return 0 }
        let normalizedCurrent = min(max(0, currentIndex), count - 1)
        let remainder = (normalizedCurrent + stepDelta) % count
        return remainder >= 0 ? remainder : remainder + count
    }
}

/// 仅沿水平边界裁切相邻离屏页，纵向允许滚入顶栏软边缘虚化与底部悬浮底栏下方。
private struct ChogumiHorizontalBoundsClipShape: Shape {
    nonisolated func path(in rect: CGRect) -> Path {
        Path(
            CGRect(
                x: rect.minX,
                y: rect.minY - ChogumiWheelSwipeMetrics.verticalClipBleed,
                width: rect.width,
                height: rect.height + ChogumiWheelSwipeMetrics.verticalClipBleed * 2
            )
        )
    }
}

// MARK: - 共享滚轮翻页手势状态控制器

/// 顶栏 `WheelCapsulePicker` 与主体 `ChogumiWheelPagerStage` 之间的单一 1:1 跟手联动控制器。
@Observable
@MainActor
public final class ChogumiWheelSwipeController<Item: Hashable & Sendable> {
    private struct PendingSettle: Equatable {
        let generation: UInt64
        let targetItem: Item
    }

    public private(set) var wheelSelection: Item
    public private(set) var pageWidth: CGFloat = 0
    public private(set) var dragOffsetX: CGFloat = 0
    public private(set) var wheelSwipeProgress: Double = 0
    public private(set) var isHorizontalDragging = false

    @ObservationIgnored private var settleGeneration: UInt64 = 0
    private var pendingSettle: PendingSettle?

    public init(initialSelection: Item) {
        self.wheelSelection = initialSelection
    }

    /// 是否处于交互拖动或松手落定动画期（用于禁用离屏/过渡中列表误触）。
    public var isSwipeActive: Bool {
        isHorizontalDragging || pendingSettle != nil
    }

    /// 供顶栏 `WheelCapsulePicker` 直接绑定的选项通道：点按或滑动胶囊时即刻清零页面拖移态并提交新项。
    public func wheelSelectionBinding(onSelect: @escaping @MainActor (Item) -> Void) -> Binding<Item> {
        Binding(
            get: { self.wheelSelection },
            set: { next in
                self.handleWheelPickerSelected(next, onSelect: onSelect)
            }
        )
    }

    /// 外部业务状态（如筛选变更、预置条件或重置）切换选中项时同步滚轮显示态。
    public func syncExternalSelection(_ next: Item) {
        if pendingSettle == nil, wheelSelection != next {
            wheelSelection = next
        }
    }

    /// 取消在途翻页与动画并将位移归零至当前权威选中项。
    public func cancelActiveGesture(syncingTo current: Item) {
        settleGeneration &+= 1
        pendingSettle = nil
        isHorizontalDragging = false
        if dragOffsetX != 0 || wheelSwipeProgress != 0 {
            withoutAnimation {
                dragOffsetX = 0
                wheelSwipeProgress = 0
            }
        }
        if wheelSelection != current {
            wheelSelection = current
        }
    }

    /// 容器宽度变更时先落定挂起翻页再更新页宽，避免旋转或分屏造成偏移错位。
    public func handlePageWidthChanged(
        _ newWidth: CGFloat,
        current: Item,
        onCommit: @escaping @MainActor (Item) -> Void
    ) {
        guard newWidth.isFinite, newWidth > 0 else { return }
        guard abs(pageWidth - newWidth) > ChogumiWheelSwipeMetrics.widthChangeEpsilon else { return }
        if pendingSettle != nil {
            commitPendingSettleIfNeededOrReset(current: current, onCommit: onCommit)
        }
        withoutAnimation {
            pageWidth = newWidth
        }
    }

    /// 开启系统「减弱动态效果」时立即落定在途翻页并归零位移。
    public func handleReduceMotionChanged(
        _ isReduced: Bool,
        current: Item,
        onCommit: @escaping @MainActor (Item) -> Void
    ) {
        if isReduced {
            commitPendingSettleIfNeededOrReset(current: current, onCommit: onCommit)
        }
    }

    fileprivate func handlePanBegan(
        _ translationX: CGFloat,
        reduceMotion: Bool,
        onCommit: @escaping @MainActor (Item) -> Void
    ) {
        isHorizontalDragging = true
        if let activeSettle = pendingSettle {
            settleGeneration &+= 1
            pendingSettle = nil
            withoutAnimation {
                dragOffsetX = 0
                wheelSwipeProgress = 0
                wheelSelection = activeSettle.targetItem
                onCommit(activeSettle.targetItem)
            }
        } else if dragOffsetX != 0 || wheelSwipeProgress != 0 {
            settleGeneration &+= 1
        }
        applyInteractiveHorizontalOffset(translationX, reduceMotion: reduceMotion)
    }

    fileprivate func handlePanChanged(_ translationX: CGFloat, reduceMotion: Bool) {
        applyInteractiveHorizontalOffset(translationX, reduceMotion: reduceMotion)
    }

    fileprivate func handlePanEnded(
        translationX: CGFloat,
        velocityX: CGFloat,
        isCancelled: Bool,
        current: Item,
        items: [Item],
        wrapsAround: Bool,
        reduceMotion: Bool,
        onCommit: @escaping @MainActor (Item) -> Void
    ) {
        isHorizontalDragging = false
        let stepDelta = ChogumiWheelSwipeMath.resolveStepDelta(
            translationX: translationX,
            velocityX: velocityX,
            pageWidth: pageWidth,
            isCancelled: isCancelled
        )

        guard stepDelta != 0,
              let targetItem = WheelCapsulePicker.steppedItem(
                  from: current,
                  by: stepDelta,
                  in: items,
                  wrapsAround: wrapsAround
              ),
              targetItem != current else {
            settleGeneration &+= 1
            pendingSettle = nil
            let reboundAnimation = ChogumiMotion.resolved(
                ChogumiMotion.releaseSpring,
                reducedMotion: reduceMotion,
                allowCrossFade: false
            )
            withAnimation(reboundAnimation) {
                dragOffsetX = 0
                wheelSwipeProgress = 0
            }
            return
        }

        if reduceMotion || pageWidth <= 0 {
            settleGeneration &+= 1
            pendingSettle = nil
            withoutAnimation {
                dragOffsetX = 0
                wheelSwipeProgress = 0
                wheelSelection = targetItem
                onCommit(targetItem)
            }
            return
        }

        let targetOffsetX: CGFloat = stepDelta > 0 ? -pageWidth : pageWidth
        settleGeneration &+= 1
        let activeGeneration = settleGeneration
        pendingSettle = PendingSettle(
            generation: activeGeneration,
            targetItem: targetItem
        )
        withAnimation(ChogumiMotion.wheelSlide, completionCriteria: .logicallyComplete) {
            dragOffsetX = targetOffsetX
            wheelSwipeProgress = 0
            wheelSelection = targetItem
        } completion: {
            self.completeSwipeSettleIfCurrent(
                generation: activeGeneration,
                targetItem: targetItem,
                onCommit: onCommit
            )
        }
    }

    private func handleWheelPickerSelected(
        _ next: Item,
        onSelect: @escaping @MainActor (Item) -> Void
    ) {
        if pendingSettle != nil || dragOffsetX != 0 || wheelSwipeProgress != 0 {
            settleGeneration &+= 1
            pendingSettle = nil
            withoutAnimation {
                dragOffsetX = 0
                wheelSwipeProgress = 0
            }
        }
        wheelSelection = next
        onSelect(next)
    }

    private func commitPendingSettleIfNeededOrReset(
        current: Item,
        onCommit: @escaping @MainActor (Item) -> Void
    ) {
        settleGeneration &+= 1
        let activeSettle = pendingSettle
        pendingSettle = nil
        isHorizontalDragging = false
        withoutAnimation {
            dragOffsetX = 0
            wheelSwipeProgress = 0
            if let activeSettle {
                wheelSelection = activeSettle.targetItem
                onCommit(activeSettle.targetItem)
            } else if wheelSelection != current {
                wheelSelection = current
            }
        }
    }

    private func applyInteractiveHorizontalOffset(_ translationX: CGFloat, reduceMotion: Bool) {
        guard !reduceMotion, pageWidth > 0, translationX.isFinite else {
            if dragOffsetX != 0 || wheelSwipeProgress != 0 {
                withoutAnimation {
                    dragOffsetX = 0
                    wheelSwipeProgress = 0
                }
            }
            return
        }
        let clampedOffset = min(max(translationX, -pageWidth), pageWidth)
        let progress = min(max(Double(-clampedOffset / max(pageWidth, 1)), -1), 1)
        withoutAnimation {
            dragOffsetX = clampedOffset
            wheelSwipeProgress = progress
        }
    }

    private func completeSwipeSettleIfCurrent(
        generation: UInt64,
        targetItem: Item,
        onCommit: @escaping @MainActor (Item) -> Void
    ) {
        guard settleGeneration == generation,
              pendingSettle?.generation == generation else {
            return
        }
        pendingSettle = nil
        withoutAnimation {
            onCommit(targetItem)
            dragOffsetX = 0
            wheelSwipeProgress = 0
        }
    }

    private func withoutAnimation(_ body: () -> Void) {
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction, body)
    }
}

// MARK: - 共享三槽循环 1:1 横向跟手翻页舞台

/// 全应用「顶栏 `WheelCapsulePicker` + 正文 1:1 横向跟手翻页」唯一共享容器（进度页与全站搜索结果页共用）：
/// - 保留左边缘 `<= 28pt` 给侧栏拉开或搜索右滑返回，内容区（`> 28pt`）以横向主轴占比 `> 1.25` 1:1 跟手翻页；
/// - 仅沿水平边界裁切相邻离屏页，纵向自然融入顶栏柔边虚化与底部悬浮底栏；
/// - 开启 `accessibilityReduceMotion` 时零位移动画直接切页。
public struct ChogumiWheelPagerStage<Item: Hashable & Sendable, PageContent: View>: View {
    public let items: [Item]
    public let currentItem: Item
    public let controller: ChogumiWheelSwipeController<Item>
    public let wrapsAround: Bool
    public let isSwipeEnabled: Bool
    public let drawsCanvasBackground: Bool
    public let onCommitSelection: @MainActor (Item) -> Void
    private let pageContent: (Item) -> PageContent

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        items: [Item],
        currentItem: Item,
        controller: ChogumiWheelSwipeController<Item>,
        wrapsAround: Bool = true,
        isSwipeEnabled: Bool = true,
        drawsCanvasBackground: Bool = true,
        onCommitSelection: @escaping @MainActor (Item) -> Void,
        @ViewBuilder pageContent: @escaping (Item) -> PageContent
    ) {
        self.items = items
        self.currentItem = currentItem
        self.controller = controller
        self.wrapsAround = wrapsAround
        self.isSwipeEnabled = isSwipeEnabled
        self.drawsCanvasBackground = drawsCanvasBackground
        self.onCommitSelection = onCommitSelection
        self.pageContent = pageContent
    }

    public var body: some View {
        let slots = ChogumiWheelSwipeMath.visibleSlots(
            for: currentItem,
            in: items,
            wrapsAround: wrapsAround,
            pageWidth: controller.pageWidth,
            dragOffsetX: controller.dragOffsetX,
            reduceMotion: reduceMotion
        )
        let effectiveSwipeEnabled = isSwipeEnabled && items.count > 1

        stageContent(slots: slots, effectiveSwipeEnabled: effectiveSwipeEnabled)
            .sensoryFeedback(.selection, trigger: controller.wheelSelection)
            .onChange(of: currentItem) { _, nextItem in
                controller.syncExternalSelection(nextItem)
            }
            .onChange(of: reduceMotion) { _, isReduced in
                controller.handleReduceMotionChanged(
                    isReduced,
                    current: currentItem,
                    onCommit: onCommitSelection
                )
            }
    }

    @ViewBuilder
    private func stageContent(
        slots: [ChogumiWheelPagerSlot<Item>],
        effectiveSwipeEnabled: Bool
    ) -> some View {
        let baseStage = ZStack {
            ForEach(slots, id: \.item) { slot in
                pageContent(slot.item)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipShape(ChogumiHorizontalBoundsClipShape())
                    .transaction { transaction in
                        transaction.animation = nil
                        transaction.disablesAnimations = true
                    } body: { content in
                        content.offset(
                            x: ChogumiWheelSwipeMath.slotBaseOffsetX(
                                slotIndex: slot.slotIndex,
                                pageWidth: controller.pageWidth,
                                reduceMotion: reduceMotion
                            )
                        )
                    }
                    .zIndex(slot.slotIndex == 0 ? 1 : 0)
                    .allowsHitTesting(slot.slotIndex == 0 && !controller.isSwipeActive)
                    .accessibilityHidden(slot.slotIndex != 0)
                    .transition(.identity)
            }
        }
        .offset(
            x: ChogumiWheelSwipeMath.trackOffsetX(
                dragOffsetX: controller.dragOffsetX,
                reduceMotion: reduceMotion
            )
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            controller.handlePageWidthChanged(
                newWidth,
                current: currentItem,
                onCommit: onCommitSelection
            )
        }
        .clipShape(ChogumiHorizontalBoundsClipShape())
        .background {
            if drawsCanvasBackground {
                ChogumiCanvasBackdrop()
            }
        }

        #if canImport(UIKit)
        baseStage.gesture(
            ChogumiHorizontalWheelPanGesture(
                isEnabled: effectiveSwipeEnabled,
                onBegan: { translationX in
                    controller.handlePanBegan(
                        translationX,
                        reduceMotion: reduceMotion,
                        onCommit: onCommitSelection
                    )
                },
                onChanged: { translationX in
                    controller.handlePanChanged(translationX, reduceMotion: reduceMotion)
                },
                onEnded: { translationX, velocityX, isCancelled in
                    controller.handlePanEnded(
                        translationX: translationX,
                        velocityX: velocityX,
                        isCancelled: isCancelled,
                        current: currentItem,
                        items: items,
                        wrapsAround: wrapsAround,
                        reduceMotion: reduceMotion,
                        onCommit: onCommitSelection
                    )
                }
            )
        )
        #else
        baseStage
        #endif
    }
}

#if canImport(UIKit)
/// 主体横向 1:1 跟手翻页的 UIKit 手势桥接（全应用唯一实现）：
/// - 仅接收左边缘侧滑区之外（`x > ChogumiControlMetrics.screenEdgeSwipeWidth`）的触点；
/// - 要求横向分量显著占优（`abs(dx) > abs(dy) * 1.25`），纵向拖动当帧失败并放行 `ScrollView` 与下拉刷新；
/// - 轻点与长按不进入 `.began`，卡片跳转、快捷打卡胶囊与长按上下文菜单零延迟响应。
private struct ChogumiHorizontalWheelPanGesture: UIGestureRecognizerRepresentable {
    let isEnabled: Bool
    let onBegan: @MainActor (CGFloat) -> Void
    let onChanged: @MainActor (CGFloat) -> Void
    let onEnded: @MainActor (CGFloat, CGFloat, Bool) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator(isEnabled: isEnabled)
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.maximumNumberOfTouches = 1
        recognizer.delaysTouchesBegan = false
        recognizer.cancelsTouchesInView = true
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        context.coordinator.isEnabled = isEnabled
        recognizer.isEnabled = isEnabled
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let translationX = recognizer.translation(in: recognizer.view).x
        let velocityX = recognizer.velocity(in: recognizer.view).x

        switch recognizer.state {
        case .began:
            onBegan(translationX)

        case .changed:
            onChanged(translationX)

        case .ended:
            onEnded(translationX, velocityX, false)

        case .cancelled, .failed:
            onEnded(translationX, velocityX, true)

        default:
            break
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var isEnabled: Bool

        init(isEnabled: Bool) {
            self.isEnabled = isEnabled
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let view = gestureRecognizer.view else { return false }
            let location = touch.location(in: view)
            guard ChogumiHorizontalPanPolicy.shouldReceiveTouch(
                isEnabled: isEnabled,
                locationX: location.x
            ) else {
                return false
            }
            return !Self.isTouchInsideNestedHorizontalControl(
                touch.view,
                locationInAncestor: location,
                stoppingAt: view
            )
        }

        private static func isTouchInsideNestedHorizontalControl(
            _ startView: UIView?,
            locationInAncestor: CGPoint,
            stoppingAt ancestor: UIView
        ) -> Bool {
            var cursor = startView
            while let current = cursor, current !== ancestor {
                if let scrollView = current as? UIScrollView,
                   scrollView.isScrollEnabled,
                   scrollView.contentSize.width > scrollView.bounds.width + 1 {
                    return true
                }
                cursor = current.superview
            }
            return ChogumiWheelSwipeExclusionMarkerView.contains(
                point: locationInAncestor,
                in: ancestor
            )
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            return ChogumiHorizontalPanPolicy.shouldBegin(
                isEnabled: isEnabled,
                velocity: pan.velocity(in: pan.view),
                translation: pan.translation(in: pan.view)
            )
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            guard let scrollView = otherGestureRecognizer.view as? UIScrollView,
                  otherGestureRecognizer === scrollView.panGestureRecognizer else {
                return false
            }
            return ChogumiHorizontalPanPolicy.shouldRequireFailureOfVerticalScroll(
                isEnabled: isEnabled,
                contentWidth: scrollView.contentSize.width,
                boundsWidth: scrollView.bounds.width
            )
        }
    }
}

@MainActor
private final class ChogumiWheelSwipeExclusionMarkerView: UIView {
    private static let activeViews = NSHashTable<ChogumiWheelSwipeExclusionMarkerView>.weakObjects()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            Self.activeViews.add(self)
        } else {
            Self.activeViews.remove(self)
        }
    }

    static func contains(point: CGPoint, in ancestor: UIView) -> Bool {
        guard let targetWindow = ancestor.window else { return false }
        for view in activeViews.allObjects {
            guard view.window === targetWindow,
                  !view.isHidden,
                  view.alpha > 0.01,
                  view.bounds.width > 0,
                  view.bounds.height > 0,
                  view.isDescendant(of: ancestor) else {
                continue
            }
            let rectInAncestor = view.convert(view.bounds, to: ancestor)
            if rectInAncestor.contains(point) {
                return true
            }
        }
        return false
    }
}

private struct ChogumiWheelSwipeExclusionHost: UIViewRepresentable {
    func makeUIView(context: Context) -> ChogumiWheelSwipeExclusionMarkerView {
        ChogumiWheelSwipeExclusionMarkerView()
    }

    func updateUIView(_ uiView: ChogumiWheelSwipeExclusionMarkerView, context: Context) {}
}
#endif

#if os(iOS)
/// 页内水平轴向锁定拖拽的 UIKit 手势桥接（供 `.chogumiWheelSwipeExcluded()` 区域内的影院浮雕画廊等横向舞台共用）：
/// - 经 `ChogumiHorizontalPanPolicy.shouldReceiveTouch` 保留左边缘 `<= 28pt` 给侧栏滑出，但不排斥 `ChogumiWheelSwipeExclusionMarkerView`；
/// - 经 `ChogumiHorizontalPanPolicy.shouldBegin` 要求横向占优（`dx > dy * 1.25` 且 `dx > 0`），纵向滚动与 `.refreshable` 下拉刷新当帧放行；
/// - 水平拖曳成立后经 `shouldBeRequiredToFailBy` 阻断纵向 `UIScrollView` 联动，并借 `cancelsTouchesInView = true` 抑制子按钮误触；
/// - 轻点与长按不进入 `.began`，子按钮点击、`.chogumiCardZoomSource` 压栈缩放与 `.subjectCollectionContextMenu` 长按菜单零延迟响应；
/// - `.cancelled`/`.failed` 恒回调 `isCancelled = true`，确保拖拽位移绝不滞留。
struct ChogumiAxisLockedHorizontalPanGesture: UIGestureRecognizerRepresentable {
    let isEnabled: Bool
    let onBegan: (@MainActor () -> Void)?
    let onChanged: @MainActor (CGFloat) -> Void
    let onEnded: @MainActor (CGFloat, CGFloat, Bool) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator(isEnabled: isEnabled)
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.maximumNumberOfTouches = 1
        recognizer.delaysTouchesBegan = false
        recognizer.cancelsTouchesInView = true
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        context.coordinator.isEnabled = isEnabled
        recognizer.isEnabled = isEnabled
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let coordinateView = recognizer.view?.window ?? recognizer.view
        let translationX = recognizer.translation(in: coordinateView).x
        let velocityX = recognizer.velocity(in: coordinateView).x

        switch recognizer.state {
        case .began:
            onBegan?()
            onChanged(translationX)

        case .changed:
            onChanged(translationX)

        case .ended:
            onEnded(translationX, velocityX, false)

        case .cancelled, .failed:
            onEnded(translationX, velocityX, true)

        default:
            break
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var isEnabled: Bool

        init(isEnabled: Bool) {
            self.isEnabled = isEnabled
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let view = gestureRecognizer.view else { return false }
            let coordinateView = view.window ?? view
            let locationX = touch.location(in: coordinateView).x
            return ChogumiHorizontalPanPolicy.shouldReceiveTouch(
                isEnabled: isEnabled,
                locationX: locationX
            )
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let coordinateView = pan.view?.window ?? pan.view
            return ChogumiHorizontalPanPolicy.shouldBegin(
                isEnabled: isEnabled,
                velocity: pan.velocity(in: coordinateView),
                translation: pan.translation(in: coordinateView)
            )
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            guard let scrollView = otherGestureRecognizer.view as? UIScrollView,
                  otherGestureRecognizer === scrollView.panGestureRecognizer else {
                return false
            }
            return ChogumiHorizontalPanPolicy.shouldRequireFailureOfVerticalScroll(
                isEnabled: isEnabled,
                contentWidth: scrollView.contentSize.width,
                boundsWidth: scrollView.bounds.width
            )
        }
    }
}
#endif

public extension View {
    /// 挂载水平轴向锁定的页内拖拽手势（基于 UIKit `UIPanGestureRecognizer` 桥接，覆盖子按钮且不排斥 `.chogumiWheelSwipeExcluded()`）。
    func chogumiHorizontalPanGesture(
        isEnabled: Bool = true,
        onBegan: (@MainActor () -> Void)? = nil,
        onChanged: @escaping @MainActor (CGFloat) -> Void,
        onEnded: @escaping @MainActor (_ translationX: CGFloat, _ velocityX: CGFloat, _ isCancelled: Bool) -> Void
    ) -> some View {
        #if os(iOS)
        gesture(
            ChogumiAxisLockedHorizontalPanGesture(
                isEnabled: isEnabled,
                onBegan: onBegan,
                onChanged: onChanged,
                onEnded: onEnded
            )
        )
        #else
        self
        #endif
    }

    /// 声明该区域内部拥有独立水平交互（如影院浮雕画廊或年代药丸横轨），外层 `ChogumiWheelPagerStage` 触及该区域时自动退让不抢手势。
    func chogumiWheelSwipeExcluded() -> some View {
        #if canImport(UIKit)
        background {
            ChogumiWheelSwipeExclusionHost()
        }
        #else
        self
        #endif
    }

    /// 将 `ChogumiWheelPagerStage` 内单槽纵向 `ScrollView` 绑定到持久化于父容器的 `ChogumiWheelPagerScrollStore`，
    /// 使离开 `-1 / 0 / +1` 三槽滑窗或切换模式卸载重挂后仍可精准恢复各槽位独立滚动偏移。
    func chogumiWheelPagerScrollPosition<Item: Hashable & Sendable>(
        store: ChogumiWheelPagerScrollStore<Item>,
        item: Item
    ) -> some View {
        modifier(ChogumiWheelPagerScrollModifier(store: store, item: item))
    }
}

// MARK: - 共享滚轮翻页跨槽位独立纵向滚动记忆仓库

/// 挂载于 `ChogumiWheelPagerStage`（及条件模式分支）之上的每槽独立纵向滚动记忆仓库：
/// - `ChogumiWheelPagerStage` 仅常驻当前页与紧邻左右两槽，离窗或切模式（如每日放送切七日多列表）会销毁槽位视图；
/// - 全部偏移记录（`savedOffsetsY`）与槽位世代令牌均声明为 `@ObservationIgnored`，严禁由多个并存 `ScrollView`
///   共享同一个 `@Observable` `ScrollPosition` 字典绑定（否则 `ScrollToScrollStateRequest` 回写会触发跨槽
///   `ObservationCenter.invalidate` 引发主线程无限更新死循环）；
/// - 每个挂载槽位独持本地 `@State private var scrollPosition` 并在初始化时按 `initialScrollPosition(for:)` 恢复，
///   仅通过单向信号 `resetAllGeneration` / `scrollToTopRequest` 下发显式回顶指令。
@Observable
@MainActor
public final class ChogumiWheelPagerScrollStore<Item: Hashable & Sendable> {
    public struct ScrollToTopRequest: Equatable, Sendable {
        public let id: UInt64
        public let item: Item
        public let animated: Bool

        public init(id: UInt64, item: Item, animated: Bool) {
            self.id = id
            self.item = item
            self.animated = animated
        }
    }

    /// 视为位于顶缘的容差（pt），避免像素舍入使顶缘失去 `.edge(.top)` 稳定性。
    public nonisolated static var topEdgeTolerance: CGFloat { 1.0 }

    public private(set) var resetAllGeneration: UInt64 = 0
    public private(set) var scrollToTopRequest: ScrollToTopRequest?

    @ObservationIgnored private var savedOffsetsY: [Item: CGFloat] = [:]
    @ObservationIgnored private var activeSlotTokens: [Item: UInt64] = [:]
    @ObservationIgnored private var nextSlotToken: UInt64 = 0
    @ObservationIgnored private var nextScrollToTopId: UInt64 = 0

    public init() {}

    /// 派生指定槽位挂载时应采用的初始 `ScrollPosition`（非观察读取，零跨槽失效风险）。
    public func initialScrollPosition(for item: Item) -> ScrollPosition {
        Self.makePosition(forOffsetY: savedOffsetsY[item])
    }

    /// 指定槽位当前持久化记录的纵向滚动距离（pt；位于顶缘或未滚过时为 `nil`）。
    public func savedOffsetY(for item: Item) -> CGFloat? {
        savedOffsetsY[item]
    }

    /// 指定槽位当前是否已离开顶缘（供底栏复点 / 顶栏滚轮复点决定先回顶还是直接刷新）。
    public func isScrolledDown(for item: Item) -> Bool {
        (savedOffsetsY[item] ?? 0) > Self.topEdgeTolerance
    }

    /// 槽位挂载时登记活跃世代令牌（纯非观察写入，避免触发任何视图重建）。
    @discardableResult
    public func registerActiveSlot(for item: Item) -> UInt64 {
        nextSlotToken &+= 1
        let token = nextSlotToken
        activeSlotTokens[item] = token
        return token
    }

    /// 槽位离屏卸载时按世代令牌校验后注销（已记录的 `savedOffsetsY[item]` 保持不动供后续重挂恢复）。
    public func unregisterActiveSlot(_ token: UInt64, for item: Item) {
        guard activeSlotTokens[item] == token else { return }
        activeSlotTokens.removeValue(forKey: item)
    }

    /// 记录槽位上的真实纵向滚动距离（`contentOffset.y + contentInsets.top`）；非法值与旧/已注销世代回调自动忽略。
    public func recordScrolledOffset(
        _ rawOffsetY: CGFloat,
        for item: Item,
        token: UInt64? = nil
    ) {
        if let token, activeSlotTokens[item] != token {
            return
        }
        guard rawOffsetY.isFinite else { return }
        let normalized = Self.normalizedOffsetY(rawOffsetY)
        if normalized > 0 {
            savedOffsetsY[item] = normalized
        } else {
            savedOffsetsY.removeValue(forKey: item)
        }
    }

    /// 按条件回收已退场的历史槽位偏移记忆（纯非观察清理，不向在场槽位发送归顶信号）。
    public func pruneSavedOffsets(where shouldRemove: (Item) -> Bool) {
        savedOffsetsY = savedOffsetsY.filter { key, _ in
            !shouldRemove(key)
        }
    }

    /// 将单个槽位复位至顶缘并清除其历史偏移记忆。
    public func scrollToTop(for item: Item, animated: Bool = false) {
        savedOffsetsY.removeValue(forKey: item)
        nextScrollToTopId &+= 1
        scrollToTopRequest = ScrollToTopRequest(
            id: nextScrollToTopId,
            item: item,
            animated: animated
        )
    }

    /// 清空全部槽位的偏移记忆并通知全部已挂载槽位单向复位至顶缘（切账号、改筛选或发起新检索时调用）。
    public func resetAll() {
        savedOffsetsY.removeAll()
        resetAllGeneration &+= 1
    }

    public nonisolated static func normalizedOffsetY(_ rawOffsetY: CGFloat) -> CGFloat {
        guard rawOffsetY.isFinite, rawOffsetY > topEdgeTolerance else {
            return 0
        }
        return rawOffsetY
    }

    private static func makePosition(forOffsetY offsetY: CGFloat?) -> ScrollPosition {
        if let offsetY, offsetY > topEdgeTolerance {
            return ScrollPosition(y: offsetY)
        }
        return ScrollPosition(edge: .top)
    }
}

public struct ChogumiWheelPagerScrollModifier<Item: Hashable & Sendable>: ViewModifier {
    let store: ChogumiWheelPagerScrollStore<Item>
    let item: Item

    @State private var scrollPosition: ScrollPosition
    @State private var mountToken: UInt64?
    @State private var isUserDrivenScroll = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(store: ChogumiWheelPagerScrollStore<Item>, item: Item) {
        self.store = store
        self.item = item
        self._scrollPosition = State(initialValue: store.initialScrollPosition(for: item))
    }

    public func body(content: Content) -> some View {
        content
            .scrollPosition($scrollPosition)
            .onScrollPhaseChange { oldPhase, newPhase, context in
                let userDriven = newPhase == .tracking || newPhase == .interacting || newPhase == .decelerating
                if isUserDrivenScroll != userDriven {
                    isUserDrivenScroll = userDriven
                }
                guard let mountToken else { return }
                if userDriven || (oldPhase != .idle && newPhase == .idle) {
                    let scrolledY = context.geometry.contentOffset.y + context.geometry.contentInsets.top
                    store.recordScrolledOffset(scrolledY, for: item, token: mountToken)
                }
            }
            .onScrollGeometryChange(for: Int.self) { geometry in
                let raw = geometry.contentOffset.y + geometry.contentInsets.top
                return raw.isFinite ? Int(raw.rounded()) : 0
            } action: { _, nextOffsetY in
                guard isUserDrivenScroll, let mountToken else { return }
                store.recordScrolledOffset(CGFloat(nextOffsetY), for: item, token: mountToken)
            }
            .onAppear {
                let token = store.registerActiveSlot(for: item)
                mountToken = token
                if let restoreY = store.savedOffsetY(for: item),
                   restoreY > ChogumiWheelPagerScrollStore<Item>.topEdgeTolerance,
                   !scrollPosition.isPositionedByUser,
                   scrollPosition.y != restoreY {
                    var transaction = Transaction(animation: nil)
                    transaction.disablesAnimations = true
                    withTransaction(transaction) {
                        scrollPosition.scrollTo(y: restoreY)
                    }
                }
            }
            .onDisappear {
                if let token = mountToken {
                    store.unregisterActiveSlot(token, for: item)
                    mountToken = nil
                }
                isUserDrivenScroll = false
            }
            .onChange(of: store.resetAllGeneration) { _, _ in
                isUserDrivenScroll = false
                scrollPosition.scrollTo(edge: .top)
            }
            .onChange(of: store.scrollToTopRequest) { _, request in
                guard let request, request.item == item else { return }
                isUserDrivenScroll = false
                let animation = request.animated
                    ? ChogumiMotion.resolved(ChogumiMotion.wheelSlide, reducedMotion: reduceMotion)
                    : nil
                withAnimation(animation) {
                    scrollPosition.scrollTo(edge: .top)
                }
            }
    }
}

// MARK: - 根标签底栏与顶栏滚轮复点回顶 / 刷新策略（纯函数）

/// 复点当前已选底栏标签或顶栏滚轮当前频道时应执行的单次动作。
public enum ChogumiRootTabRetapAction: Equatable, Hashable, Sendable {
    /// 已偏离顶缘的单次复点：平滑滚回顶部。
    case scrollToTop
    /// 已偏离顶缘但在双击窗口内连续复点：回顶同时触发刷新。
    case scrollToTopAndRefresh
    /// 已位于顶缘：直接触发刷新。
    case refresh
    /// 正在刷新或冷却期内：忽略防抖。
    case ignore
}

/// 顶层标签页复点回顶 / 双击与到顶刷新决策器（无副作用纯算法，覆盖全部四个根标签）。
public enum ChogumiRootTabRetapPolicy {
    /// 已滚离顶部时连续双击直接「回顶 + 刷新」的时间窗（秒）。
    public nonisolated static let doubleTapWindow: TimeInterval = 0.55
    /// 两次复点刷新的最小间隔冷却期（秒），避免连续误触打爆服务端。
    public nonisolated static let refreshCooldown: TimeInterval = 0.80

    public nonisolated static func resolve(
        isScrolledDown: Bool,
        now: TimeInterval,
        lastRetapUptime: TimeInterval?,
        lastRefreshUptime: TimeInterval?,
        isRefreshing: Bool
    ) -> ChogumiRootTabRetapAction {
        let canRefresh: Bool = {
            guard !isRefreshing else { return false }
            if let lastRefreshUptime {
                let elapsed = now - lastRefreshUptime
                if elapsed >= 0, elapsed < refreshCooldown {
                    return false
                }
            }
            return true
        }()

        let isRapidRepeat: Bool = {
            guard let lastRetapUptime else { return false }
            let elapsed = now - lastRetapUptime
            return elapsed >= 0 && elapsed <= doubleTapWindow
        }()

        if isScrolledDown {
            if isRapidRepeat, canRefresh {
                return .scrollToTopAndRefresh
            }
            return .scrollToTop
        }
        return canRefresh ? .refresh : .ignore
    }
}

/// 根标签复点状态追踪器（值类型，随视图 `@State` 持有并委托 `ChogumiRootTabRetapPolicy` 决策）。
public struct ChogumiRootTabRetapTracker: Equatable, Sendable {
    public var lastRetapUptime: TimeInterval?
    public var lastRefreshUptime: TimeInterval?
    public var isRefreshing: Bool

    public nonisolated init(
        lastRetapUptime: TimeInterval? = nil,
        lastRefreshUptime: TimeInterval? = nil,
        isRefreshing: Bool = false
    ) {
        self.lastRetapUptime = lastRetapUptime
        self.lastRefreshUptime = lastRefreshUptime
        self.isRefreshing = isRefreshing
    }

    public nonisolated mutating func resolve(
        isScrolledDown: Bool,
        now: TimeInterval = ProcessInfo.processInfo.systemUptime
    ) -> ChogumiRootTabRetapAction {
        let action = ChogumiRootTabRetapPolicy.resolve(
            isScrolledDown: isScrolledDown,
            now: now,
            lastRetapUptime: lastRetapUptime,
            lastRefreshUptime: lastRefreshUptime,
            isRefreshing: isRefreshing
        )
        if action != .ignore {
            lastRetapUptime = now
        }
        if action == .refresh || action == .scrollToTopAndRefresh {
            lastRefreshUptime = now
            isRefreshing = true
        }
        return action
    }

    public nonisolated mutating func finishRefreshing() {
        isRefreshing = false
    }

    public nonisolated mutating func resetTapHistory() {
        lastRetapUptime = nil
    }
}
