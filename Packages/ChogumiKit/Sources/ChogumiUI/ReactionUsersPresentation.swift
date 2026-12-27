import ChogumiModel
import Foundation
import Observation
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

// MARK: - 贴贴名单抽屉状态机与纯状态投影（对齐安卓 ReactionUsers.kt）

/// 贴贴名单抽屉指向的目标实体（评论楼层 / 动态本体共用同一状态容器）。
public enum ReactionUsersTarget: Hashable, Sendable, Codable {
    case comment(Int)
    case timeline(Int64)
}

/// 唤起「贴贴」名单抽屉的触发源形态（隔离同层楼内的底部贴贴胶囊与正文内贴贴投票项）。
public enum ReactionUsersSourceKind: Hashable, Sendable, Codable {
    case chip
    case pollOption(index: Int)

    public nonisolated var transitionSection: String {
        switch self {
        case .chip:
            "reactionChip"
        case .pollOption(let index):
            "reactionPollOption.\(String(max(0, index)))"
        }
    }
}

/// 记录本次打开「贴贴」名单抽屉时的精确触发源锚点（抽屉内切换其他表情标签时保持原触发源不漂移）。
public struct ReactionUsersZoomAnchor: Hashable, Sendable, Codable {
    public let target: ReactionUsersTarget
    public let reactionValue: Int
    public let sourceKind: ReactionUsersSourceKind

    public nonisolated init(
        target: ReactionUsersTarget,
        reactionValue: Int,
        sourceKind: ReactionUsersSourceKind = .chip
    ) {
        self.target = target
        self.reactionValue = reactionValue
        self.sourceKind = sourceKind
    }

    public nonisolated var sourceID: ChogumiTransitionSourceID {
        .reactionUsersTrigger(
            target: target,
            reactionValue: reactionValue,
            sourceKind: sourceKind
        )
    }
}

/// 由屏幕级 `commentReactionUsersHost` 注入子树的缩放过渡上下文。
public struct ChogumiReactionUsersZoomContext: Sendable {
    public let namespace: Namespace.ID
    public let recordTriggerAnchor: @MainActor @Sendable (ReactionUsersZoomAnchor) -> Void

    public nonisolated init(
        namespace: Namespace.ID,
        recordTriggerAnchor: @escaping @MainActor @Sendable (ReactionUsersZoomAnchor) -> Void
    ) {
        self.namespace = namespace
        self.recordTriggerAnchor = recordTriggerAnchor
    }
}

public extension EnvironmentValues {
    /// 当前页面或详情面板承载「贴贴」名单抽屉连续缩放过渡的命名空间与触发源记录器。
    @Entry var chogumiReactionUsersZoomContext: ChogumiReactionUsersZoomContext? = nil
}

/// 当前打开的贴贴名单锚点（目标实体 + 当前选中的贴贴表情值 + 初始触发源缩放锚点）。
public struct ReactionUsersSelection: Hashable, Sendable, Codable {
    public let target: ReactionUsersTarget
    public var reactionValue: Int
    public let zoomAnchor: ReactionUsersZoomAnchor?

    public nonisolated init(
        target: ReactionUsersTarget,
        reactionValue: Int,
        zoomAnchor: ReactionUsersZoomAnchor? = nil
    ) {
        self.target = target
        self.reactionValue = reactionValue
        self.zoomAnchor = zoomAnchor
    }
}

/// 提升至屏幕/面板根层级持有的「谁贴了」名单状态（独立于懒加载楼层行生命周期）。
@Observable
@MainActor
public final class ReactionUsersState {
    public private(set) var selection: ReactionUsersSelection?
    @ObservationIgnored private var pendingZoomAnchor: ReactionUsersZoomAnchor?

    public init(initialSelection: ReactionUsersSelection? = nil) {
        self.selection = initialSelection
    }

    public var isPresented: Bool {
        selection != nil
    }

    public var commentId: Int? {
        if case .comment(let id) = selection?.target {
            return id
        }
        return nil
    }

    public var timelineId: Int64? {
        if case .timeline(let id) = selection?.target {
            return id
        }
        return nil
    }

    public var reactionValue: Int? {
        selection?.reactionValue
    }

    /// 在贴贴胶囊或投票项触发长按/点按时记录精确过渡源锚点，紧随其后的 `open` 将一对一消费。
    public func recordPendingZoomAnchor(_ anchor: ReactionUsersZoomAnchor) {
        pendingZoomAnchor = anchor
    }

    public func open(
        commentId: Int,
        value: Int,
        zoomAnchor: ReactionUsersZoomAnchor? = nil
    ) {
        let target: ReactionUsersTarget = .comment(commentId)
        let resolvedAnchor = zoomAnchor ?? consumeMatchingPendingAnchor(target: target, reactionValue: value)
        selection = ReactionUsersSelection(
            target: target,
            reactionValue: value,
            zoomAnchor: resolvedAnchor
        )
    }

    public func openTimeline(
        id: Int64,
        value: Int,
        zoomAnchor: ReactionUsersZoomAnchor? = nil
    ) {
        let target: ReactionUsersTarget = .timeline(id)
        let resolvedAnchor = zoomAnchor ?? consumeMatchingPendingAnchor(target: target, reactionValue: value)
        selection = ReactionUsersSelection(
            target: target,
            reactionValue: value,
            zoomAnchor: resolvedAnchor
        )
    }

    public func select(value: Int) {
        guard let current = selection else { return }
        guard current.reactionValue != value else { return }
        selection = ReactionUsersSelection(
            target: current.target,
            reactionValue: value,
            zoomAnchor: current.zoomAnchor
        )
    }

    public func close() {
        selection = nil
        pendingZoomAnchor = nil
    }

    private func consumeMatchingPendingAnchor(
        target: ReactionUsersTarget,
        reactionValue: Int
    ) -> ReactionUsersZoomAnchor? {
        defer { pendingZoomAnchor = nil }
        guard let candidate = pendingZoomAnchor,
              candidate.target == target,
              candidate.reactionValue == reactionValue else {
            return nil
        }
        return candidate
    }
}

/// 单个贴贴成员网格项的纯数据投影。
public struct ReactionUsersMemberItem: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let displayName: String
    public let username: String
    public let seed: Int
    public let userKey: String
    public let isMe: Bool
    public let avatarURL: String?

    public nonisolated init(
        id: String,
        displayName: String,
        username: String,
        seed: Int,
        userKey: String,
        isMe: Bool,
        avatarURL: String? = nil
    ) {
        self.id = id
        self.displayName = displayName
        self.username = username
        self.seed = seed
        self.userKey = userKey
        self.isMe = isMe
        self.avatarURL = avatarURL
    }
}

/// 聊天室允许不同原码映射到同一张图。按原码分组、切换与取消，保留组件提供的头像和 UID。
public struct DollarsReactionGroup: Identifiable, Sendable {
    public let id: String
    public let members: [ReactionUsersMemberItem]
    public var value: Int? { SmileyCatalog.reaction(ofCode: id) }
    public var selected: Bool { members.first?.isMe == true }

    public static func groups(_ reactions: [Int: DollarsReaction], viewer: Int) -> [Self] {
        let groups = Dictionary(grouping: reactions, by: { $0.value.code })
        return groups.keys.sorted().map { code in
            let people = (groups[code] ?? []).sorted { lhs, rhs in
                if lhs.key == viewer || rhs.key == viewer { return lhs.key == viewer && rhs.key != viewer }
                return lhs.key < rhs.key
            }
            return Self(id: code, members: people.map { uid, reaction in
                let name = userDisplayNameOf(username: "", nickname: reaction.nickname, uid: uid)
                return ReactionUsersMemberItem(
                    id: String(uid), displayName: uid == viewer ? ReactionUsersSheetProjection.meDisplayName : name,
                    username: "", seed: uid, userKey: userKeyOf(username: "", uid: uid),
                    isMe: uid == viewer, avatarURL: reaction.avatar
                )
            })
        }
    }
}

/// 「贴贴」名单抽屉纯展示投影（零额外网络请求，直接从楼层/动态已有 `CommentReactionBo` 推导）：
/// - 仅保留 `count > 0` 的贴贴项；全部归零时返回 `nil` 自动收起面板；
/// - 目标表情已无人贴时自动回退至第一枚有效贴贴；
/// - 当前登录账号自己贴过（`selected == true`）时，将「我」固定排在首位，其余按服务端顺序展示。
public struct ReactionUsersSheetProjection: Equatable, Hashable, Sendable {
    public nonisolated static let sheetTitle = "贴贴"
    public nonisolated static let meDisplayName = "我"
    public nonisolated static let openAccessibilityActionName = "看谁贴了"

    public let activeReactions: [CommentReactionBo]
    public let selectedReaction: CommentReactionBo
    public let members: [ReactionUsersMemberItem]

    public nonisolated init(
        activeReactions: [CommentReactionBo],
        selectedReaction: CommentReactionBo,
        members: [ReactionUsersMemberItem]
    ) {
        self.activeReactions = activeReactions
        self.selectedReaction = selectedReaction
        self.members = members
    }

    public nonisolated static func resolve(
        reactions: [CommentReactionBo],
        requestedValue: Int,
        signedInAccount: SignedInAccount?
    ) -> ReactionUsersSheetProjection? {
        let active = ReactionGridLayout.activeReactions(from: reactions)
        guard let first = active.first else {
            return nil
        }
        let shown = active.first(where: { $0.value == requestedValue }) ?? first
        var members: [ReactionUsersMemberItem] = []
        members.reserveCapacity(shown.others.count + (shown.selected ? 1 : 0))

        let meUserId: Int?
        if shown.selected, let me = signedInAccount {
            meUserId = me.userId
            members.append(
                ReactionUsersMemberItem(
                    id: "me",
                    displayName: meDisplayName,
                    username: me.username,
                    seed: me.userId,
                    userKey: userKeyOf(username: me.username, uid: me.userId),
                    isMe: true
                )
            )
        } else {
            meUserId = nil
        }

        for other in shown.others {
            if let meUserId, meUserId > 0, other.id == meUserId {
                continue
            }
            let displayName = userDisplayNameOf(
                username: other.username,
                nickname: other.nickname,
                uid: other.id
            )
            members.append(
                ReactionUsersMemberItem(
                    id: "u-\(String(other.id))-\(other.username)",
                    displayName: displayName,
                    username: other.username,
                    seed: other.id,
                    userKey: userKeyOf(username: other.username, uid: other.id),
                    isMe: false
                )
            )
        }

        return ReactionUsersSheetProjection(
            activeReactions: active,
            selectedReaction: shown,
            members: members
        )
    }

    /// 解析当前贴贴抽屉应挂载的触发源缩放标识：仅当初始触发的那枚表情在当前活跃列表内仍存活（`count > 0`）时返回该标识，
    /// 若在抽屉打开期间该表情计数归零消失则安全回落 `nil`（走原生滑动收起，绝不飞向失效坐标）。
    public nonisolated func resolvedZoomSourceID(
        for selection: ReactionUsersSelection
    ) -> ChogumiTransitionSourceID? {
        guard let anchor = selection.zoomAnchor,
              anchor.target == selection.target,
              activeReactions.contains(where: { $0.value == anchor.reactionValue }) else {
            return nil
        }
        return anchor.sourceID
    }

    /// 在整页楼层树（含主楼 `anchor` 与楼中楼 `replies`）中按评论 ID 查找对应楼层。
    public nonisolated static func findCommentItem(
        in threads: [CommentThreadBo],
        id: Int
    ) -> CommentItemBo? {
        for thread in threads {
            if thread.anchor.id == id {
                return thread.anchor
            }
            if let reply = thread.replies.first(where: { $0.id == id }) {
                return reply
            }
        }
        return nil
    }
}

// MARK: - 贴贴芯片与投票选项专用手势拦截层（隔离父楼层长按浮层与短按回复，保留滚动穿透）

#if canImport(UIKit)
/// 标记承载贴贴短按/长按的触控视图：父楼层的 `CommentFloorLongPressGesture` 检测到触摸落入此视图时直接放行，
/// 从而保证长按贴贴芯片或投票选项只打开「贴贴」名单抽屉，绝不同时触发楼层操作浮层或抬手误投票。
public final class ChogumiLongPressInterceptingTouchView: UIView, UIGestureRecognizerDelegate {
    public var onTap: (@MainActor () -> Void)? {
        didSet {
            updateTapRecognizerEnabled()
        }
    }

    public var onLongPress: (@MainActor () -> Void)? {
        didSet {
            longPressRecognizer.isEnabled = onLongPress != nil
        }
    }

    /// 为 `true` 时即使当前禁用/无短按动作（例如贴贴写请求进行中），仍保持短按识别器拦截并通知 `floorTouchGate`，
    /// 避免二次点击穿透贴贴芯片或投票选项触发父楼层回复。
    public var absorbsTapWhenDisabled: Bool = true {
        didSet {
            updateTapRecognizerEnabled()
        }
    }

    public weak var floorTouchGate: ChogumiFloorTouchGate? {
        didSet {
            if oldValue !== floorTouchGate, !ownedTouchIDs.isEmpty {
                oldValue?.cancelChildTouches(ids: ownedTouchIDs)
                ownedTouchIDs.removeAll()
            }
        }
    }

    public var onPressingChanged: (@MainActor (Bool) -> Void)?

    private var ownedTouchIDs: Set<ObjectIdentifier> = []

    private lazy var tapRecognizer: UITapGestureRecognizer = {
        let recognizer = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        recognizer.cancelsTouchesInView = true
        recognizer.delegate = self
        return recognizer
    }()

    private lazy var longPressRecognizer: ChogumiScrollGuardedLongPressRecognizer = {
        let recognizer = ChogumiScrollGuardedLongPressRecognizer(
            target: self,
            action: #selector(handleLongPress(_:))
        )
        recognizer.cancelsTouchesInView = true
        recognizer.delegate = self
        recognizer.onScrollCancelled = { [weak self] in
            self?.onPressingChanged?(false)
        }
        return recognizer
    }()

    override public init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        isAccessibilityElement = false
        addGestureRecognizer(longPressRecognizer)
        addGestureRecognizer(tapRecognizer)
        tapRecognizer.require(toFail: longPressRecognizer)
        updateTapRecognizerEnabled()
        longPressRecognizer.isEnabled = onLongPress != nil
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func updateTapRecognizerEnabled() {
        tapRecognizer.isEnabled = onTap != nil || absorbsTapWhenDisabled
    }

    override public func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil {
            releaseOwnedTouches()
        }
    }

    override public func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesBegan(touches, with: event)
        let now = CommitClock.nowNanos()
        for touch in touches {
            let touchID = ObjectIdentifier(touch)
            ownedTouchIDs.insert(touchID)
            floorTouchGate?.beginChildTouch(id: touchID, nowNanos: now)
        }
        if onTap != nil || onLongPress != nil {
            onPressingChanged?(true)
        }
    }

    override public func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesEnded(touches, with: event)
        finishTouches(touches)
    }

    override public func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesCancelled(touches, with: event)
        finishTouches(touches)
    }

    private func finishTouches(_ touches: Set<UITouch>) {
        let now = CommitClock.nowNanos()
        for touch in touches {
            let touchID = ObjectIdentifier(touch)
            ownedTouchIDs.remove(touchID)
            floorTouchGate?.endChildTouch(id: touchID, nowNanos: now)
        }
        onPressingChanged?(false)
    }

    private func releaseOwnedTouches() {
        guard !ownedTouchIDs.isEmpty else { return }
        floorTouchGate?.cancelChildTouches(ids: ownedTouchIDs)
        ownedTouchIDs.removeAll()
        onPressingChanged?(false)
    }

    @objc
    private func handleTap(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended else { return }
        floorTouchGate?.recordChildTapFired(nowNanos: CommitClock.nowNanos())
        onPressingChanged?(false)
        onTap?()
    }

    @objc
    private func handleLongPress(_ recognizer: UILongPressGestureRecognizer) {
        if recognizer.state == .began {
            floorTouchGate?.recordChildLongPress(nowNanos: CommitClock.nowNanos())
            onPressingChanged?(false)
            onLongPress?()
        } else if recognizer.state == .ended || recognizer.state == .cancelled || recognizer.state == .failed {
            if recognizer.state == .ended {
                floorTouchGate?.recordChildLongPress(nowNanos: CommitClock.nowNanos())
            }
            onPressingChanged?(false)
        }
    }

    public func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldReceive touch: UITouch
    ) -> Bool {
        if gestureRecognizer === longPressRecognizer {
            let allowed = ChogumiScrollSafeLongPressInspector.shouldReceiveTouch(
                touch,
                for: gestureRecognizer
            )
            if allowed {
                floorTouchGate?.recordChildTouchReceived(nowNanos: CommitClock.nowNanos())
            }
            return allowed
        }
        if gestureRecognizer === tapRecognizer {
            let allowed = !ChogumiScrollSafeLongPressInspector.isTouchOnScrollIndicator(touch)
                && !ChogumiScrollSafeLongPressInspector.hasActivelyScrollingAncestor(from: self)
            if allowed {
                floorTouchGate?.recordChildTouchReceived(nowNanos: CommitClock.nowNanos())
            }
            return allowed
        }
        return true
    }

    override public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === longPressRecognizer {
            return ChogumiScrollSafeLongPressInspector.shouldBegin(gestureRecognizer)
        }
        if gestureRecognizer === tapRecognizer {
            return !ChogumiScrollSafeLongPressInspector.hasActivelyScrollingAncestor(from: self)
        }
        return super.gestureRecognizerShouldBegin(gestureRecognizer)
    }

    public func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        if otherGestureRecognizer === tapRecognizer || otherGestureRecognizer === longPressRecognizer {
            return false
        }
        return ChogumiScrollSafeLongPressInspector.shouldReactionTouchRecognizeSimultaneously(
            gestureRecognizer,
            isLongPress: gestureRecognizer === longPressRecognizer,
            with: otherGestureRecognizer
        )
    }

    public func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        guard gestureRecognizer.isEnabled else { return false }
        if otherGestureRecognizer === tapRecognizer || otherGestureRecognizer === longPressRecognizer {
            return false
        }
        return ChogumiScrollSafeLongPressInspector.shouldReactionTouchBeRequiredToFail(
            by: otherGestureRecognizer
        )
    }
}

/// 贴贴芯片与贴贴投票选项共用的短按 + 长按叠加层（兼容 `ScrollView` 顺滑滚动与父楼层手势隔离）。
public struct ChogumiReactionTouchOverlay: UIViewRepresentable {
    public let onTap: (@MainActor () -> Void)?
    public let onLongPress: (@MainActor () -> Void)?
    public var onPressingChanged: (@MainActor (Bool) -> Void)?
    public var absorbsTapWhenDisabled: Bool

    @Environment(\.chogumiFloorTouchGate) private var floorTouchGate

    public init(
        onTap: (@MainActor () -> Void)?,
        onLongPress: (@MainActor () -> Void)?,
        onPressingChanged: (@MainActor (Bool) -> Void)? = nil,
        absorbsTapWhenDisabled: Bool = true
    ) {
        self.onTap = onTap
        self.onLongPress = onLongPress
        self.onPressingChanged = onPressingChanged
        self.absorbsTapWhenDisabled = absorbsTapWhenDisabled
    }

    public func makeUIView(context: Context) -> ChogumiLongPressInterceptingTouchView {
        let view = ChogumiLongPressInterceptingTouchView()
        view.onTap = onTap
        view.onLongPress = onLongPress
        view.onPressingChanged = onPressingChanged
        view.absorbsTapWhenDisabled = absorbsTapWhenDisabled
        view.floorTouchGate = floorTouchGate
        return view
    }

    public func updateUIView(_ uiView: ChogumiLongPressInterceptingTouchView, context: Context) {
        uiView.onTap = onTap
        uiView.onLongPress = onLongPress
        uiView.onPressingChanged = onPressingChanged
        uiView.absorbsTapWhenDisabled = absorbsTapWhenDisabled
        uiView.floorTouchGate = floorTouchGate
    }
}
#endif
