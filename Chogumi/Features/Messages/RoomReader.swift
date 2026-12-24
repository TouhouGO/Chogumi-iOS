import ChogumiModel
import SwiftUI

/// 只在导航时读取几何缓存。逐帧滚动不让整个消息流重绘。
@MainActor
@Observable
final class RoomReader {
    var position = ScrollPosition(idType: String.self)
    private(set) var bottomGeneration = 0
    var atBottom = true
    var showLatest = false
    @ObservationIgnored var tracking = false {
        didSet { if tracking { destination = nil } }
    }
    var marker: String?
    var flash: String?
    private(set) var trail = DollarsTrail()
    @ObservationIgnored private var frames: [String: CGRect] = [:]
    @ObservationIgnored private var offset: CGFloat = 0
    private struct Destination {
        let id: String
        let shift: CGFloat?
        // 惰性行实测、上下栏伸缩可能分批完成，边界处无法再滚时也要收敛。
        var remaining = 4
    }
    @ObservationIgnored private var destination: Destination?
    @ObservationIgnored private var pendingLayout = false
    @ObservationIgnored private var height: CGFloat = 0
    @ObservationIgnored var visible: [String] = [] {
        didSet { scheduleAlignment() }
    }
    @ObservationIgnored var restored = false

    func measured(_ id: String, _ rect: CGRect) {
        frames[id] = rect
        if destination?.id == id { scheduleAlignment() }
    }

    func forget(_ id: String) { frames[id] = nil }

    // 只在贴底时跟随编辑器伸缩。按底边定位，不重新查找惰性列表的末行。
    func resize(_ next: CGFloat) {
        defer { height = next }
        guard height > 0, next > 0, next != height, atBottom, !tracking, trail.depth == 0 else { return }
        position.scrollTo(edge: .bottom)
    }

    func moved(to y: CGFloat) {
        offset = y
        scheduleAlignment()
    }

    func follow(_ message: DollarsMessage, from source: String? = nil, last: String?) {
        let selected = source.flatMap { frames[$0] != nil ? $0 : nil }
        let order = selected.map { current in [current] + visible.filter { $0 != current } } ?? visible
        let anchors = order.compactMap { id in
            frames[id].map { DollarsTrail.Anchor(id: id, shift: $0.minY) }
        }
        trail.push(anchors, latest: atBottom ? last : nil)
        tracking = false
        atBottom = false
        seek(Destination(id: message.id, shift: nil))
        flash = message.id
    }

    func back(_ rows: [DollarsMessage]) {
        tracking = false
        flash = nil
        switch trail.pop(available: Set(rows.map(\.id)), latest: rows.last?.id) {
        case .anchor(let target):
            atBottom = false
            seek(Destination(id: target.id, shift: target.shift))
        case .bottom, nil:
            latest()
        }
    }

    private func seek(_ target: Destination) {
        destination = target
        if visible.contains(target.id), frames[target.id] != nil {
            scheduleAlignment()
        } else {
            position.scrollTo(id: target.id, anchor: .center)
        }
    }

    // 行坐标相对视口测量，避免惰性列表估高变化。合并同一轮布局的行坐标与滚动偏移回调。
    private func scheduleAlignment() {
        guard let destination, destination.remaining > 0, !pendingLayout else { return }
        pendingLayout = true
        Task { @MainActor [weak self] in
            await Task.yield()
            self?.align()
        }
    }

    private func align() {
        pendingLayout = false
        guard let target = destination, target.remaining > 0, let rect = frames[target.id] else { return }
        let shift = target.shift ?? max(0, (height - rect.height) / 2)
        let y = max(0, offset + rect.minY - shift)
        guard abs(offset - y) > 0.5 else { return }
        destination?.remaining -= 1
        position.scrollTo(y: y)
    }

    func latest() {
        trail = DollarsTrail()
        destination = nil
        flash = nil
        tracking = false
        atBottom = true
        showLatest = false
        // 长历史回到底端与收起回位栏在同一帧。重新从末端排版，避免用前一屏估高定位到空白区。
        frames.removeAll(keepingCapacity: true)
        visible = []
        position = ScrollPosition(idType: String.self)
        bottomGeneration &+= 1
    }
}
