import ChogumiModel
import Foundation
import Observation
import SwiftUI

// MARK: - 阅读与策展三件套共享几何尺度

/// 话题（`.topic`）、日志长评（`.blog`）与目录详情（`.index`）共享几何尺度与阈值常量（严格遵守 4pt 网格）。
public enum ReaderLayoutMetrics {
    public nonisolated static let replyThumbButtonSide: CGFloat = ChogumiControlMetrics.searchCloseCircleSide
    public nonisolated static let replyDockNoticeExtraInset: CGFloat = 72
    public nonisolated static let replyComposerMaxLines = 1...4
    public nonisolated static let replyComposerCornerRadius: CGFloat = ChogumiRadius.xl
    public nonisolated static let replyTargetDismissSide: CGFloat = 28

    public nonisolated static let parentPillPosterSize = CGSize(width: 22, height: 29)
    public nonisolated static let parentPillMaxWidth: CGFloat = 224
    public nonisolated static let parentPillAvatarSize: CGFloat = 24

    public nonisolated static let blogBookmarkPosterSize = CGSize(width: 28, height: 38)
    public nonisolated static let blogBookmarkMaxWidth: CGFloat = 220
    public nonisolated static let blogReferenceDividerHeight: CGFloat = 24
    public nonisolated static let readingProgressRailHeight: CGFloat = 2

    public nonisolated static let indexPosterSize = CGSize(width: 52, height: 70)
    public nonisolated static let indexAvatarSize: CGFloat = 46
    public nonisolated static let indexCreatorAvatarSize: CGFloat = 26
    public nonisolated static let indexRankMinWidth: CGFloat = 22
    public nonisolated static let indexMastheadCollapseThreshold: CGFloat = 88
    public nonisolated static let indexBinarySegmentHeight: CGFloat = 36
    public nonisolated static let indexBinarySegmentMinWidth: CGFloat = 176
    public nonisolated static let indexCategoryUnderlineHeight: CGFloat = 2
    public nonisolated static let indexCardOuterRadius: CGFloat = ChogumiRadius.lg
    public nonisolated static let indexQuoteInsetRadius: CGFloat = ChogumiRadius.concentric(
        outer: ChogumiRadius.lg,
        padding: ChogumiSpacing.xxs
    )
    public nonisolated static let indexQuoteRailWidth: CGFloat = 2.5
    public nonisolated static let indexFloatingActionHeight: CGFloat = ChogumiControlMetrics.primaryButtonMinHeight
    public nonisolated static let indexScrollTopOrbSide: CGFloat = ChogumiControlMetrics.primaryButtonMinHeight
    public nonisolated static let indexEditorDescriptionLines = 3...6
    public nonisolated static let indexCommentEditorLines = 3...6
    public nonisolated static let indexSkeletonCardCount = 5
}

// MARK: - 共享回复目标与折叠式回复输入状态机

/// 跨话题、日志、目录留言与单集讨论复用的指定楼层回复目标。
public struct ReaderReplyTarget: Identifiable, Equatable, Hashable, Sendable {
    public var id: Int { postId }
    public let postId: Int
    public let replyToId: Int
    public let floorLabel: String
    public let authorName: String
    public let rawQuoteContent: String

    public nonisolated init(
        postId: Int,
        replyToId: Int,
        floorLabel: String,
        authorName: String,
        rawQuoteContent: String
    ) {
        self.postId = postId
        self.replyToId = replyToId
        self.floorLabel = floorLabel
        self.authorName = authorName
        self.rawQuoteContent = rawQuoteContent
    }

    /// 供界面回复提示胶囊展示的无中点文案（例如 `"回复 #2 北方藏书馆"`）。
    public nonisolated var bannerText: String {
        let trimmedLabel = floorLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedAuthor = authorName.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedLabel.isEmpty {
            return "回复 \(trimmedAuthor)"
        }
        if trimmedAuthor.isEmpty {
            return "回复 \(trimmedLabel)"
        }
        return "回复 \(trimmedLabel) \(trimmedAuthor)"
    }
}

/// 折叠式回复拇指坞纯状态机：
/// - 常态严格收拢（`isExpanded == false`），屏幕底部仅显示右下角单枚回复按钮，绝不常驻左侧宽输入框；
/// - 点击右下角按钮或点按楼层回复某层时展开输入栏；收起时保留未发送草稿文本不丢字。
public struct ReaderReplyComposerState: Equatable, Sendable {
    public static let maskSnippet = "[mask]剧透内容[/mask]"

    public var isExpanded: Bool
    public var replyTarget: ReaderReplyTarget?
    public var text: String
    public var isSending: Bool

    public nonisolated init(
        isExpanded: Bool = false,
        replyTarget: ReaderReplyTarget? = nil,
        text: String = "",
        isSending: Bool = false
    ) {
        self.isExpanded = isExpanded
        self.replyTarget = replyTarget
        self.text = text
        self.isSending = isSending
    }

    public nonisolated var trimmedText: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public nonisolated var canSubmit: Bool {
        !trimmedText.isEmpty && !isSending
    }

    public nonisolated var hasUnsentDraft: Bool {
        !trimmedText.isEmpty
    }

    public nonisolated mutating func expand(for target: ReaderReplyTarget? = nil) {
        if let target {
            replyTarget = target
        }
        isExpanded = true
    }

    public nonisolated mutating func collapse() {
        isExpanded = false
    }

    public nonisolated mutating func clearReplyTarget() {
        replyTarget = nil
    }

    /// 插入 `[mask]...[/mask]` 剧透包裹片段（若当前末尾非空非换行则先补一个空格）。
    public nonisolated mutating func appendMaskSnippet() {
        if text.isEmpty || text.hasSuffix(" ") || text.hasSuffix("\n") {
            text += Self.maskSnippet
        } else {
            text += " " + Self.maskSnippet
        }
    }

    public nonisolated mutating func resetAfterSubmit() {
        text = ""
        replyTarget = nil
        isExpanded = false
        isSending = false
    }
}

/// 独立细粒度可观测回复输入存储（将草稿文本与展开态从父级阅读页状态树解耦）：
/// - 父级阅读页仅读取 `isSending` 控制楼层回复禁点，不订阅 `text`、`isExpanded` 或 `replyTarget`；
/// - 底部收拢态圆钮仅订阅布尔 `hasUnsentDraft`，首字之后连续按键零触发外部视图树重绘；
/// - 实际草稿正文仅在模态编辑器弹窗叶子子树内读写。
@Observable
@MainActor
public final class ReaderReplyComposerStore {
    public var isExpanded: Bool
    public var replyTarget: ReaderReplyTarget?
    public var text: String {
        didSet {
            let nextHasDraft = !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if hasUnsentDraft != nextHasDraft {
                hasUnsentDraft = nextHasDraft
            }
        }
    }
    public private(set) var hasUnsentDraft: Bool
    public var isSending: Bool

    public init(_ initial: ReaderReplyComposerState = ReaderReplyComposerState()) {
        self.isExpanded = initial.isExpanded
        self.replyTarget = initial.replyTarget
        self.text = initial.text
        self.hasUnsentDraft = initial.hasUnsentDraft
        self.isSending = initial.isSending
    }

    public var trimmedText: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var canSubmit: Bool {
        !trimmedText.isEmpty && !isSending
    }

    public var snapshot: ReaderReplyComposerState {
        ReaderReplyComposerState(
            isExpanded: isExpanded,
            replyTarget: replyTarget,
            text: text,
            isSending: isSending
        )
    }

    public func reset(_ next: ReaderReplyComposerState = ReaderReplyComposerState()) {
        if isExpanded != next.isExpanded {
            isExpanded = next.isExpanded
        }
        if replyTarget != next.replyTarget {
            replyTarget = next.replyTarget
        }
        if text != next.text {
            text = next.text
        }
        if isSending != next.isSending {
            isSending = next.isSending
        }
    }

    public func resetAfterSubmit() {
        reset(ReaderReplyComposerState())
    }
}

/// 跨楼层切换回复目标时的草稿落盘守卫：
/// 防止在旧目标草稿异步恢复完成前快速切换至新目标，误将切换期间的空白占位写回磁盘覆盖并删除既有草稿。
public struct ReaderDraftPersistenceGate: Equatable, Sendable {
    public private(set) var canPersistCurrent: Bool

    public nonisolated init(canPersistCurrent: Bool = false) {
        self.canPersistCurrent = canPersistCurrent
    }

    public nonisolated mutating func markUserEdited() {
        canPersistCurrent = true
    }

    public nonisolated mutating func markRestored() {
        canPersistCurrent = true
    }

    /// 切换回复目标：返回旧目标是否允许写回，并将新目标置为待恢复（`false`）。
    @discardableResult
    public nonisolated mutating func beginTargetTransition() -> Bool {
        let shouldPersistPrevious = canPersistCurrent
        canPersistCurrent = false
        return shouldPersistPrevious
    }

    public nonisolated mutating func reset() {
        canPersistCurrent = false
    }
}

// MARK: - 引用双向穿梭定位状态

/// 楼层引用双向穿梭状态：点击引用跳至原楼脉冲高亮，同时提供「返回刚才读到的楼层」一键穿梭回位。
public struct QuoteJumpReturnState: Equatable, Sendable {
    public private(set) var highlightedPostId: Int?
    public private(set) var returnPostId: Int?
    public private(set) var returnFloorLabel: String?

    public nonisolated init(
        highlightedPostId: Int? = nil,
        returnPostId: Int? = nil,
        returnFloorLabel: String? = nil
    ) {
        self.highlightedPostId = highlightedPostId
        self.returnPostId = returnPostId
        self.returnFloorLabel = returnFloorLabel
    }

    public nonisolated var returnPillTitle: String? {
        guard returnPostId != nil else { return nil }
        if let label = returnFloorLabel, !label.isEmpty {
            return "返回 \(label)"
        }
        return "返回原楼层"
    }

    public nonisolated mutating func jump(
        from originPostId: Int,
        originFloorLabel: String,
        to targetPostId: Int
    ) {
        highlightedPostId = targetPostId
        if originPostId != targetPostId {
            returnPostId = originPostId
            returnFloorLabel = originFloorLabel
        }
    }

    public nonisolated mutating func focusDeepLink(postId: Int?) {
        highlightedPostId = postId
        returnPostId = nil
        returnFloorLabel = nil
    }

    @discardableResult
    public nonisolated mutating func consumeReturn() -> Int? {
        let target = returnPostId
        highlightedPostId = target
        returnPostId = nil
        returnFloorLabel = nil
        return target
    }

    public nonisolated mutating func clear() {
        highlightedPostId = nil
        returnPostId = nil
        returnFloorLabel = nil
    }
}

// MARK: - 楼层深链与引用滚动锚定协调（纯状态机 + 非可观测运行时控制器）

/// 单次楼层定位目标载荷（通知深链、站内锚点、引用跳转与返回原楼共用）。
public struct ReaderFloorAnchorTarget: Equatable, Hashable, Sendable {
    public let postId: Int
    public let anchorId: Int
    public let isSubReply: Bool
    public let generation: UInt64

    public nonisolated init(
        postId: Int,
        anchorId: Int,
        isSubReply: Bool,
        generation: UInt64
    ) {
        self.postId = postId
        self.anchorId = anchorId
        self.isSubReply = isSubReply
        self.generation = generation
    }

    public nonisolated var finalAnchor: UnitPoint {
        isSubReply ? .center : .top
    }
}

/// 楼层定位状态机输出动作。
public enum ReaderFloorAnchorAction: Equatable, Hashable, Sendable {
    case none
    case scroll(id: Int, anchor: UnitPoint)
    case twoPhaseScroll(anchorId: Int, targetPostId: Int)
}

/// 楼层深链与引用定位纯状态机：
/// - 同一 `focusPostId` 进页仅自动定位一次，弹窗关闭或页面重现不重复抢滚；
/// - 远程图片回填真实宽高比或 `LazyVStack` 行高二次量测导致内容高度漂移时，在稳定窗口内自动重锚回目标楼层；
/// - 任意用户触摸/拖滚（`.tracking` / `.interacting` / `.decelerating`）或主动交互立刻释放接管，绝不与用户抢滚动。
public struct ReaderFloorAnchorState: Equatable, Sendable {
    public nonisolated static let heightChangeThreshold: CGFloat = 4
    public nonisolated static let largeHeightShiftThreshold: CGFloat = 320
    public nonisolated static let maxTwoPhaseEscalations: Int = 2
    public nonisolated static let quietSettleWindowNanos: UInt64 = 1_200_000_000
    public nonisolated static let maxSettleWindowNanos: UInt64 = 5_000_000_000

    public private(set) var consumedFocusPostId: Int?
    public private(set) var activeTarget: ReaderFloorAnchorTarget?
    public private(set) var isScrollActionPending = false
    public private(set) var pendingPositiveGrowth: CGFloat = 0
    public private(set) var twoPhaseEscalations = 0
    public private(set) var startedAtNanos: UInt64 = 0
    public private(set) var lastHeightChangeAtNanos: UInt64 = 0
    public private(set) var lastObservedContentHeight: CGFloat?
    public private(set) var nextGeneration: UInt64 = 0

    public nonisolated init() {}

    public nonisolated static func isUserDrivenScrollPhase(_ phase: ScrollPhase) -> Bool {
        phase == .tracking || phase == .interacting || phase == .decelerating
    }

    public nonisolated mutating func handleFocusPostIdChanged(_ newFocusPostId: Int?) {
        if consumedFocusPostId != newFocusPostId {
            consumedFocusPostId = nil
        }
        cancelActiveAnchor()
    }

    public nonisolated mutating func consumeInitialFocusIfNeeded(
        focusPostId: Int?,
        in reading: FloorReading,
        nowNanos: UInt64
    ) -> (target: ReaderFloorAnchorTarget, action: ReaderFloorAnchorAction)? {
        guard let focusPostId,
              consumedFocusPostId != focusPostId else {
            return nil
        }
        guard let started = beginJump(to: focusPostId, in: reading, nowNanos: nowNanos) else {
            return nil
        }
        consumedFocusPostId = focusPostId
        return started
    }

    public nonisolated mutating func beginJump(
        to targetPostId: Int,
        in reading: FloorReading,
        nowNanos: UInt64
    ) -> (target: ReaderFloorAnchorTarget, action: ReaderFloorAnchorAction)? {
        guard let floorIndex = reading.floorIndexByPostMap[targetPostId],
              reading.floors.indices.contains(floorIndex) else {
            return nil
        }
        let anchorId = reading.floors[floorIndex].thread.anchor.id
        nextGeneration &+= 1
        let isSubReply = targetPostId != anchorId
        let target = ReaderFloorAnchorTarget(
            postId: targetPostId,
            anchorId: anchorId,
            isSubReply: isSubReply,
            generation: nextGeneration
        )
        activeTarget = target
        isScrollActionPending = true
        pendingPositiveGrowth = 0
        twoPhaseEscalations = 0
        startedAtNanos = nowNanos
        lastHeightChangeAtNanos = nowNanos
        let action: ReaderFloorAnchorAction = isSubReply
            ? .twoPhaseScroll(anchorId: anchorId, targetPostId: targetPostId)
            : .scroll(id: targetPostId, anchor: .top)
        return (target, action)
    }

    /// 消费当前定位动作阶段内累计的大幅正向增高（如首楼多张远端图片落地导致目标被推离视口）。
    @discardableResult
    public nonisolated mutating func consumePendingLargePositiveGrowth(generation: UInt64) -> Bool {
        guard activeTarget?.generation == generation, isScrollActionPending else { return false }
        let hadLargeGrowth = pendingPositiveGrowth >= Self.largeHeightShiftThreshold
        pendingPositiveGrowth = 0
        return hadLargeGrowth
    }

    /// 消费当前定位动作阶段内累计的正向增高，同时保持 `isScrollActionPending == true`，
    /// 以便单次补滚及其回声吸收窗口在屏蔽期内完成，防止补滚触发的 `LazyVStack` 回声再次重入定位。
    @discardableResult
    public nonisolated mutating func consumePendingPositiveGrowth(generation: UInt64) -> Bool {
        guard activeTarget?.generation == generation, isScrollActionPending else { return false }
        let grew = pendingPositiveGrowth >= Self.heightChangeThreshold
        pendingPositiveGrowth = 0
        return grew
    }

    /// 结束当前单步或两段定位动作：解除回声吸收屏蔽并清空残余增高计数，返回解除前是否仍有待跟进的正向增高。
    @discardableResult
    public nonisolated mutating func markScrollActionCompleted(generation: UInt64, nowNanos: UInt64) -> Bool {
        guard activeTarget?.generation == generation else { return false }
        let needsPositiveFollowUp = pendingPositiveGrowth >= Self.heightChangeThreshold
        isScrollActionPending = false
        pendingPositiveGrowth = 0
        if nowNanos > lastHeightChangeAtNanos {
            lastHeightChangeAtNanos = nowNanos
        }
        return needsPositiveFollowUp
    }

    public nonisolated mutating func handleContentHeightChanged(
        _ newHeight: CGFloat,
        previousHeight: CGFloat? = nil,
        nowNanos: UInt64
    ) -> ReaderFloorAnchorAction {
        guard newHeight.isFinite, newHeight > 0 else { return .none }
        let baseline = lastObservedContentHeight
            ?? previousHeight.flatMap { ($0.isFinite && $0 > 0) ? $0 : nil }
        lastObservedContentHeight = newHeight
        guard let target = activeTarget else { return .none }
        if nowNanos >= startedAtNanos, (nowNanos - startedAtNanos) >= Self.maxSettleWindowNanos {
            cancelActiveAnchor()
            return .none
        }
        let signedDelta = baseline.map { newHeight - $0 } ?? Self.heightChangeThreshold
        let absDelta = abs(signedDelta)
        guard absDelta >= Self.heightChangeThreshold else { return .none }
        lastHeightChangeAtNanos = nowNanos
        if isScrollActionPending {
            if signedDelta > 0 {
                pendingPositiveGrowth += signedDelta
            }
            return .none
        }
        isScrollActionPending = true
        pendingPositiveGrowth = 0
        if target.isSubReply {
            if signedDelta >= Self.largeHeightShiftThreshold,
               twoPhaseEscalations < Self.maxTwoPhaseEscalations {
                twoPhaseEscalations += 1
                return .twoPhaseScroll(anchorId: target.anchorId, targetPostId: target.postId)
            }
            return .scroll(id: target.postId, anchor: .center)
        }
        return .scroll(id: target.postId, anchor: .top)
    }

    @discardableResult
    public nonisolated mutating func expireIfSettled(nowNanos: UInt64) -> Bool {
        guard activeTarget != nil, !isScrollActionPending else { return false }
        let sinceStart = nowNanos >= startedAtNanos ? (nowNanos - startedAtNanos) : 0
        let sinceLastHeight = nowNanos >= lastHeightChangeAtNanos ? (nowNanos - lastHeightChangeAtNanos) : 0
        if sinceStart >= Self.maxSettleWindowNanos || sinceLastHeight >= Self.quietSettleWindowNanos {
            cancelActiveAnchor()
            return true
        }
        return false
    }

    public nonisolated mutating func cancelActiveAnchor() {
        activeTarget = nil
        isScrollActionPending = false
        pendingPositiveGrowth = 0
        twoPhaseEscalations = 0
    }
}

/// 非可观测楼层锚定运行时协调器：持有 `ReaderFloorAnchorState` 与可取消协程任务，驱动 `ScrollViewProxy` 精准定位，零触发视图 `body` 重绘。
@MainActor
public final class ReaderFloorAnchorController {
    public nonisolated static let scrollEchoAbsorptionDuration: Duration = .milliseconds(50)
    public nonisolated static let settlePollInterval: Duration = .milliseconds(200)

    private enum ScrollExecutor {
        case proxy(ScrollViewProxy)
        case handler(@MainActor (Int, UnitPoint) -> Void)

        @MainActor
        func perform(id: Int, anchor: UnitPoint) {
            switch self {
            case .proxy(let proxy):
                var tx = Transaction(animation: nil)
                tx.disablesAnimations = true
                withTransaction(tx) {
                    proxy.scrollTo(id, anchor: anchor)
                }
            case .handler(let handler):
                handler(id, anchor)
            }
        }
    }

    private var state = ReaderFloorAnchorState()
    private var scrollTask: Task<Void, Never>?
    private var settleTask: Task<Void, Never>?
    private let nowNanos: @MainActor () -> UInt64
    private let sleep: @Sendable (Duration) async throws -> Void

    public init(
        nowNanos: @escaping @MainActor () -> UInt64 = { CommitClock.nowNanos() },
        sleep: @escaping @Sendable (Duration) async throws -> Void = { duration in
            try await Task.sleep(for: duration)
        }
    ) {
        self.nowNanos = nowNanos
        self.sleep = sleep
    }

    isolated deinit {
        scrollTask?.cancel()
        settleTask?.cancel()
    }

    internal var currentState: ReaderFloorAnchorState {
        state
    }

    public func handleFocusPostIdChanged(_ newFocusPostId: Int?) {
        cancelTasks()
        state.handleFocusPostIdChanged(newFocusPostId)
    }

    public func consumeInitialFocusIfNeeded(
        focusPostId: Int?,
        reading: FloorReading,
        proxy: ScrollViewProxy,
        expansionStore: CommentFloorExpansionStore,
        onConsumed: (@MainActor (Int) -> Void)? = nil
    ) {
        consumeInitialFocusIfNeeded(
            focusPostId: focusPostId,
            reading: reading,
            expansionStore: expansionStore,
            onConsumed: onConsumed,
            executor: .proxy(proxy)
        )
    }

    internal func consumeInitialFocusIfNeeded(
        focusPostId: Int?,
        reading: FloorReading,
        expansionStore: CommentFloorExpansionStore,
        onConsumed: (@MainActor (Int) -> Void)? = nil,
        scrollTo: @escaping @MainActor (Int, UnitPoint) -> Void
    ) {
        consumeInitialFocusIfNeeded(
            focusPostId: focusPostId,
            reading: reading,
            expansionStore: expansionStore,
            onConsumed: onConsumed,
            executor: .handler(scrollTo)
        )
    }

    private func consumeInitialFocusIfNeeded(
        focusPostId: Int?,
        reading: FloorReading,
        expansionStore: CommentFloorExpansionStore,
        onConsumed: (@MainActor (Int) -> Void)?,
        executor: ScrollExecutor
    ) {
        let now = nowNanos()
        guard let started = state.consumeInitialFocusIfNeeded(
            focusPostId: focusPostId,
            in: reading,
            nowNanos: now
        ) else {
            return
        }
        expandTargetRepliesIfNeeded(postId: started.target.postId, reading: reading, expansionStore: expansionStore)
        onConsumed?(started.target.postId)
        execute(started.action, generation: started.target.generation, executor: executor)
    }

    public func jump(
        to targetPostId: Int,
        reading: FloorReading,
        proxy: ScrollViewProxy,
        expansionStore: CommentFloorExpansionStore
    ) {
        jump(
            to: targetPostId,
            reading: reading,
            expansionStore: expansionStore,
            executor: .proxy(proxy)
        )
    }

    internal func jump(
        to targetPostId: Int,
        reading: FloorReading,
        expansionStore: CommentFloorExpansionStore,
        scrollTo: @escaping @MainActor (Int, UnitPoint) -> Void
    ) {
        jump(
            to: targetPostId,
            reading: reading,
            expansionStore: expansionStore,
            executor: .handler(scrollTo)
        )
    }

    private func jump(
        to targetPostId: Int,
        reading: FloorReading,
        expansionStore: CommentFloorExpansionStore,
        executor: ScrollExecutor
    ) {
        let now = nowNanos()
        guard let started = state.beginJump(to: targetPostId, in: reading, nowNanos: now) else {
            return
        }
        expandTargetRepliesIfNeeded(postId: started.target.postId, reading: reading, expansionStore: expansionStore)
        execute(started.action, generation: started.target.generation, executor: executor)
    }

    public func handleScrollPhaseChanged(_ newPhase: ScrollPhase) {
        if ReaderFloorAnchorState.isUserDrivenScrollPhase(newPhase) {
            cancel()
        }
    }

    public func handleContentHeightChanged(
        _ newHeight: CGFloat,
        previousHeight: CGFloat? = nil,
        proxy: ScrollViewProxy
    ) {
        handleContentHeightChanged(
            newHeight,
            previousHeight: previousHeight,
            executor: .proxy(proxy)
        )
    }

    internal func handleContentHeightChanged(
        _ newHeight: CGFloat,
        previousHeight: CGFloat? = nil,
        scrollTo: @escaping @MainActor (Int, UnitPoint) -> Void
    ) {
        handleContentHeightChanged(
            newHeight,
            previousHeight: previousHeight,
            executor: .handler(scrollTo)
        )
    }

    private func handleContentHeightChanged(
        _ newHeight: CGFloat,
        previousHeight: CGFloat?,
        executor: ScrollExecutor
    ) {
        let now = nowNanos()
        let action = state.handleContentHeightChanged(
            newHeight,
            previousHeight: previousHeight,
            nowNanos: now
        )
        guard let generation = state.activeTarget?.generation else {
            cancelTasks()
            return
        }
        switch action {
        case .none:
            if !state.isScrollActionPending {
                scheduleSettleExpirationCheck(generation: generation)
            }
        case .scroll, .twoPhaseScroll:
            execute(action, generation: generation, executor: executor)
        }
    }

    public func cancel() {
        cancelTasks()
        state.cancelActiveAnchor()
    }

    private func cancelTasks() {
        scrollTask?.cancel()
        scrollTask = nil
        settleTask?.cancel()
        settleTask = nil
    }

    private func expandTargetRepliesIfNeeded(
        postId: Int,
        reading: FloorReading,
        expansionStore: CommentFloorExpansionStore
    ) {
        guard let floorIndex = reading.floorIndexByPostMap[postId],
              reading.floors.indices.contains(floorIndex) else {
            return
        }
        let thread = reading.floors[floorIndex].thread
        expansionStore.expandRepliesIfNeededForTarget(
            postId: postId,
            anchorId: thread.anchor.id,
            replies: thread.replies
        )
    }

    private func execute(
        _ action: ReaderFloorAnchorAction,
        generation: UInt64,
        executor: ScrollExecutor
    ) {
        scrollTask?.cancel()
        settleTask?.cancel()
        settleTask = nil
        let sleepClosure = sleep
        let echoDuration = Self.scrollEchoAbsorptionDuration
        switch action {
        case .none:
            return
        case .scroll(let id, let anchor):
            scrollTask = Task { @MainActor [weak self] in
                await Task.yield()
                guard !Task.isCancelled,
                      self?.state.activeTarget?.generation == generation else {
                    return
                }
                executor.perform(id: id, anchor: anchor)
                do {
                    try await sleepClosure(echoDuration)
                } catch {
                    return
                }
                guard !Task.isCancelled,
                      self?.state.activeTarget?.generation == generation else {
                    return
                }
                if self?.state.consumePendingPositiveGrowth(generation: generation) == true {
                    executor.perform(id: id, anchor: anchor)
                    do {
                        try await sleepClosure(echoDuration)
                    } catch {
                        return
                    }
                    guard !Task.isCancelled,
                          self?.state.activeTarget?.generation == generation else {
                        return
                    }
                }
                guard let self, self.state.activeTarget?.generation == generation else {
                    return
                }
                _ = self.state.markScrollActionCompleted(
                    generation: generation,
                    nowNanos: self.nowNanos()
                )
                self.scheduleSettleExpirationCheck(generation: generation)
            }
        case .twoPhaseScroll(let anchorId, let targetPostId):
            scrollTask = Task { @MainActor [weak self] in
                await Task.yield()
                guard !Task.isCancelled,
                      self?.state.activeTarget?.generation == generation else {
                    return
                }
                executor.perform(id: anchorId, anchor: .top)
                do {
                    try await sleepClosure(echoDuration)
                } catch {
                    return
                }
                guard !Task.isCancelled,
                      self?.state.activeTarget?.generation == generation else {
                    return
                }
                if self?.state.consumePendingLargePositiveGrowth(generation: generation) == true {
                    executor.perform(id: anchorId, anchor: .top)
                    do {
                        try await sleepClosure(echoDuration)
                    } catch {
                        return
                    }
                    guard !Task.isCancelled,
                          self?.state.activeTarget?.generation == generation else {
                        return
                    }
                    _ = self?.state.consumePendingLargePositiveGrowth(generation: generation)
                }
                executor.perform(id: targetPostId, anchor: .center)
                do {
                    try await sleepClosure(echoDuration)
                } catch {
                    return
                }
                guard !Task.isCancelled,
                      self?.state.activeTarget?.generation == generation else {
                    return
                }
                if self?.state.consumePendingPositiveGrowth(generation: generation) == true {
                    executor.perform(id: targetPostId, anchor: .center)
                    do {
                        try await sleepClosure(echoDuration)
                    } catch {
                        return
                    }
                    guard !Task.isCancelled,
                          self?.state.activeTarget?.generation == generation else {
                        return
                    }
                }
                guard let self, self.state.activeTarget?.generation == generation else {
                    return
                }
                _ = self.state.markScrollActionCompleted(
                    generation: generation,
                    nowNanos: self.nowNanos()
                )
                self.scheduleSettleExpirationCheck(generation: generation)
            }
        }
    }

    private func scheduleSettleExpirationCheck(generation: UInt64) {
        settleTask?.cancel()
        let sleepClosure = sleep
        let pollInterval = Self.settlePollInterval
        settleTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do {
                    try await sleepClosure(pollInterval)
                } catch {
                    return
                }
                guard !Task.isCancelled,
                      let self,
                      self.state.activeTarget?.generation == generation else {
                    return
                }
                if self.state.expireIfSettled(nowNanos: self.nowNanos()) {
                    return
                }
            }
        }
    }
}

// MARK: - 日志长评阅读进度与字号切换投影

public enum BlogReadingPresentation {
    private nonisolated static let charsPerMinute = 350

    /// 按滚动偏移、内容总高与视口高度计算 `[0, 1]` 阅读进度（短文或非法浮点安全归零）。
    public nonisolated static func readingProgress(
        scrollOffsetY: CGFloat,
        contentHeight: CGFloat,
        viewportHeight: CGFloat
    ) -> Double {
        guard scrollOffsetY.isFinite,
              contentHeight.isFinite,
              viewportHeight.isFinite else {
            return 0
        }
        let scrollable = contentHeight - viewportHeight
        guard scrollable > 1 else { return 0 }
        let ratio = Double(scrollOffsetY / scrollable)
        return min(max(ratio, 0), 1)
    }

    /// 循环切换三档阅读字号（较小 -> 标准 -> 较大 -> 较小）。
    public nonisolated static func nextTextSize(after current: ReadingTextSize) -> ReadingTextSize {
        switch current {
        case .small: .standard
        case .standard: .large
        case .large: .small
        }
    }

    /// 顶栏字号按钮极简角标字（零冗余文字）。
    public nonisolated static func compactTextSizeBadge(for size: ReadingTextSize) -> String {
        switch size {
        case .small: "小"
        case .standard: "标"
        case .large: "大"
        }
    }

    /// 根据 BBCode 剥离后的纯文本字数估算阅读时长（分钟，至少 1 分钟）。
    public nonisolated static func estimatedReadingMinutes(for rawBBCode: String) -> Int {
        let plain = copyTextOf(rawBBCode)
        let effective = plain.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !effective.isEmpty else { return 1 }
        let nonWhitespaceCount = effective.unicodeScalars.count { !CharacterSet.whitespacesAndNewlines.contains($0) }
        return max(1, Int(ceil(Double(nonWhitespaceCount) / Double(charsPerMinute))))
    }

    /// 构造日志作者副行无中点元信息片段（日期 + 预计阅读时长）。
    public nonisolated static func headerMetaParts(
        createdAtMillis: Int64,
        rawContent: String,
        nowMillis: Int64,
        timeZone: TimeZone = BangumiSite.displayTimeZone
    ) -> [String] {
        var parts: [String] = []
        let dateText = ChogumiTextFormatting.relativeTimeText(
            millis: createdAtMillis,
            nowMillis: nowMillis,
            timeZone: timeZone
        )
        if !dateText.isEmpty {
            parts.append(dateText)
        }
        let minutes = estimatedReadingMinutes(for: rawContent)
        parts.append("阅读约 \(String(minutes)) 分钟")
        return parts
    }
}

// MARK: - 目录详情纯状态与布局投影（对齐安卓 IndexDetails 全要素 + iOS 26 控件分层）

/// 目录详情二元分页（严格仅 2 项：收录 / 留言，采用原生双段滑块而非三槽拨轮）。
public enum IndexPane: String, CaseIterable, Hashable, Sendable {
    case entries
    case comments

    public nonisolated var title: String {
        switch self {
        case .entries: "收录"
        case .comments: "留言"
        }
    }
}

/// 目录条目按 7 类收录对象区分的真实媒体呈现形态（绝不为无图类型伪造封面）。
public enum IndexEntryPictureMode: Equatable, Hashable, Sendable {
    case poster
    case avatar
    case none
}

/// 目录名称校验结果（供编辑目录面板实时校验长度与提交门控）。
public struct IndexTitleValidation: Equatable, Sendable {
    public let trimmed: String
    public let count: Int
    public let maxLength: Int
    public let isOverLimit: Bool
    public let canSubmit: Bool

    public nonisolated init(rawTitle: String, maxLength: Int, isBusy: Bool = false) {
        let trimmed = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        self.trimmed = trimmed
        self.count = trimmed.count
        self.maxLength = maxLength
        self.isOverLimit = trimmed.count > maxLength
        self.canSubmit = !trimmed.isEmpty && !self.isOverLimit && !isBusy
    }
}

public enum IndexDetailsPresentation {
    /// 7 类收录对象的真实媒体形态映射：作品为 3:4 海报、角色/人物为圆形头像、章节/日志/话题为无图纯排。
    public nonisolated static func pictureMode(for category: IndexCategory) -> IndexEntryPictureMode {
        switch category {
        case .subject: .poster
        case .character, .person: .avatar
        case .episode, .blog, .groupTopic, .subjectTopic: .none
        }
    }

    /// 过滤出计数 > 0 的可见分类；若目录无任何计数则返回空。
    public nonisolated static func visibleCategories(from details: IndexDetailsBo) -> [IndexCategoryCount] {
        details.categoryCounts.filter { $0.count > 0 }
    }

    /// 仅在多分类混合目录（> 1 个非空类别）时展示无框线分类切换栏，单分类目录自动收起零噪音。
    public nonisolated static func shouldShowCategoryTabs(for details: IndexDetailsBo) -> Bool {
        visibleCategories(from: details).count > 1
    }

    /// 根据最新目录详情收口当前已选分类：
    /// 当前分类仍非空或整个目录已全空时保留原选择；当前分类已空但其他分类仍有条目时切换至首个非空分类。
    public nonisolated static func reconciledCategory(
        current: IndexCategory,
        details: IndexDetailsBo
    ) -> IndexCategory {
        let visible = visibleCategories(from: details)
        guard !visible.isEmpty else { return current }
        if visible.contains(where: { $0.category == current }) {
            return current
        }
        return defaultIndexCategory(details)
    }

    /// 当「作品」下包含多种媒介（如动画 + 书籍）时输出无中点内联构成说明（否则返回空数组避免冗余）。
    public nonisolated static func subjectSubtypeParts(from details: IndexDetailsBo) -> [String] {
        let nonEmpty = details.typeCounts.filter { $0.count > 0 && $0.type != .unknown }
        guard nonEmpty.count > 1 else { return [] }
        return nonEmpty.map { "\($0.type.displayName) \(String($0.count))" }
    }

    /// 右侧上下文排序按钮可见性：收录页仅在「作品 + 公共评分开启」时提供按评分切换；留言页始终提供排序与只看创建者。
    public nonisolated static func showsSortControl(
        pane: IndexPane,
        category: IndexCategory,
        features: AppFeatures
    ) -> Bool {
        switch pane {
        case .entries:
            indexEntrySortOptions(category: category, publicRatings: features.publicRatings).count > 1
        case .comments:
            true
        }
    }

    /// 是否允许原地拖拽重排（严格对齐安卓端：`isOwn && sort == .order && !hasMore && !isLoading`）。
    public nonisolated static func canReorderEntries(
        details: IndexDetailsBo?,
        sort: IndexEntrySort,
        hasMore: Bool,
        isLoading: Bool
    ) -> Bool {
        guard let details, details.isOwn else { return false }
        return sort == .order && !hasMore && !isLoading
    }

    /// 顶栏目录收藏按钮可见性（直接由领域真源 `IndexDetailsBo.canToggleCollection` 派生，自建目录隐藏收藏入口）。
    public nonisolated static func showsCollectControl(for details: IndexDetailsBo?) -> Bool {
        details?.canToggleCollection == true
    }

    /// 头部总收录数展示（优先取 `details.total`，回退非空类别计数之和）。
    public nonisolated static func totalEntriesCount(from details: IndexDetailsBo) -> Int {
        if details.total > 0 {
            return details.total
        }
        return details.categoryCounts.reduce(0) { $0 + max(0, $1.count) }
    }

    /// 序号标签（两位数等宽对齐，如 `"01"`、`"12"`）。
    public nonisolated static func rankLabel(for zeroBasedIndex: Int) -> String {
        let number = max(1, zeroBasedIndex + 1)
        return number < 10 ? "0\(String(number))" : String(number)
    }

    /// 为任意 7 类目录条目派生前置短标签与无中点副行元信息片段。
    public nonisolated static func entryMetadata(
        for entry: IndexEntryBo
    ) -> (kindTag: String?, metaParts: [String]) {
        let trimmedParent = entry.parentName.trimmingCharacters(in: .whitespacesAndNewlines)
        switch entry.category {
        case .subject:
            return (nil, subjectInfoHead(entry.info))
        case .character, .person:
            if !trimmedParent.isEmpty {
                return (nil, [trimmedParent])
            }
            return (nil, subjectInfoHead(entry.info))
        case .episode:
            let epTag = entry.episodeSort.map { "EP \(ChogumiTextFormatting.episodeBadgeText($0))" }
                ?? CommunityDisplayText.label(for: IndexCategory.episode)
            return (epTag, trimmedParent.isEmpty ? [] : [trimmedParent])
        case .blog, .groupTopic, .subjectTopic:
            let tag = CommunityDisplayText.label(for: entry.category)
            return (tag, trimmedParent.isEmpty ? [] : [trimmedParent])
        }
    }

    /// 作品公共评分文案（严格受 `features.publicRatings` 门控）。
    public nonisolated static func ratingText(
        for entry: IndexEntryBo,
        features: AppFeatures
    ) -> String? {
        guard features.publicRatings,
              entry.category == .subject,
              entry.ratingScore > 0 else {
            return nil
        }
        return "★ \(String(format: "%.1f", entry.ratingScore))"
    }

    /// 7 类目录条目到站内强类型 `InAppRoute` 的唯一映射。
    public nonisolated static func route(for entry: IndexEntryBo) -> InAppRoute {
        switch entry.category {
        case .subject:
            .subject(id: entry.targetId)
        case .character:
            .mono(type: .character, id: entry.targetId)
        case .person:
            .mono(type: .person, id: entry.targetId)
        case .episode:
            .episode(id: entry.targetId, focusPostId: nil)
        case .blog:
            .blog(id: entry.targetId, focusPostId: nil)
        case .groupTopic:
            .topic(type: .group, id: entry.targetId, focusPostId: nil)
        case .subjectTopic:
            .topic(type: .subject, id: entry.targetId, focusPostId: nil)
        }
    }

    /// 顶栏是否应淡入折叠标题（当头部滚出视口阈值后显现）。
    public nonisolated static func shouldShowCollapsedTitle(scrollOffsetY: CGFloat) -> Bool {
        scrollOffsetY.isFinite && scrollOffsetY > ReaderLayoutMetrics.indexMastheadCollapseThreshold
    }
}

// MARK: - 原生二元滑动分段控件（专用于 2 项切换，严禁替代为三槽循环拨轮）

/// iOS 26 原生二元滑动分段控件：用于目录「收录 / 留言」等严格只有两项的视图切换，
/// 内置单指示滑块平滑过渡（减弱动态效果下降级为利落淡变），绝不重复槽位。
public struct ChogumiBinarySlidingSwitch<Option: Hashable & Sendable>: View {
    public let leadingOption: Option
    public let trailingOption: Option
    @Binding public var selection: Option
    public let title: (Option) -> String
    public let count: (Option) -> Int?

    @Namespace private var thumbNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        leading: Option,
        trailing: Option,
        selection: Binding<Option>,
        title: @escaping (Option) -> String,
        count: @escaping (Option) -> Int? = { _ in nil }
    ) {
        self.leadingOption = leading
        self.trailingOption = trailing
        self._selection = selection
        self.title = title
        self.count = count
    }

    public var body: some View {
        HStack(spacing: 0) {
            segmentButton(for: leadingOption)
            segmentButton(for: trailingOption)
        }
        .padding(3)
        .frame(minWidth: ReaderLayoutMetrics.indexBinarySegmentMinWidth, minHeight: ReaderLayoutMetrics.indexBinarySegmentHeight)
        .background(ChogumiColors.surface, in: .capsule)
        .overlay {
            Capsule()
                .strokeBorder(
                    ChogumiColors.strokeSubtle,
                    lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                )
        }
        .animation(
            ChogumiMotion.resolved(ChogumiMotion.indicatorSpring, reducedMotion: reduceMotion),
            value: selection
        )
    }

    private func segmentButton(for option: Option) -> some View {
        let isSelected = selection == option
        let badgeCount = count(option)
        let optionTitle = title(option)

        return Button {
            guard selection != option else { return }
            selection = option
        } label: {
            HStack(spacing: ChogumiSpacing.xxs) {
                Text(verbatim: optionTitle)
                    .font(ChogumiTypography.actionSecondary)
                    .fontWeight(.semibold)
                    .lineLimit(1)
                    .hidden()
                    .overlay {
                        Text(verbatim: optionTitle)
                            .font(ChogumiTypography.actionSecondary)
                            .fontWeight(isSelected ? .semibold : .medium)
                            .lineLimit(1)
                    }

                if let badgeCount, badgeCount > 0 {
                    Text(verbatim: String(badgeCount))
                        .font(ChogumiTypography.numericBadge)
                        .opacity(isSelected ? 0.78 : 0.65)
                        .lineLimit(1)
                }
            }
            .foregroundStyle(isSelected ? ChogumiColors.inkPrimary : ChogumiColors.inkSecondary)
            .padding(.horizontal, ChogumiSpacing.sm)
            .frame(maxWidth: .infinity, minHeight: ReaderLayoutMetrics.indexBinarySegmentHeight - 6)
            .background {
                if isSelected {
                    if !reduceMotion {
                        thumbCapsule
                            .matchedGeometryEffect(id: "binary-switch-thumb", in: thumbNamespace)
                    } else {
                        thumbCapsule
                    }
                }
            }
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var thumbCapsule: some View {
        Capsule()
            .fill(ChogumiColors.elevated)
            .overlay {
                Capsule()
                    .strokeBorder(
                        ChogumiColors.strokeSubtle,
                        lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                    )
            }
    }
}

#if DEBUG
#Preview("Binary Sliding Switch") {
    @Previewable @State var pane: IndexPane = .entries
    ZStack {
        ChogumiCanvasBackdrop()
        ChogumiBinarySlidingSwitch(
            leading: IndexPane.entries,
            trailing: IndexPane.comments,
            selection: $pane,
            title: \.title,
            count: { $0 == .entries ? 24 : 12 }
        )
        .fixedSize(horizontal: true, vertical: false)
    }
}
#endif
