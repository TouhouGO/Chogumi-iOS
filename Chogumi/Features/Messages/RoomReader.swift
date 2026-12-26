import ChogumiModel
import ChogumiUI
import SwiftUI

/// 只在导航时读取几何缓存。逐帧滚动不让整个消息流重绘。
@MainActor
@Observable
final class RoomReader {
    // 这里只下发定位请求。系统回写的实时位置留在列表内部，不触发消息行重建。
    private(set) var scrollRevision = 0
    @ObservationIgnored var requestedPosition = ScrollPosition(idType: String.self) {
        didSet { scrollRevision &+= 1 }
    }
    private(set) var bottomGeneration = 0
    var atBottom = true
    @ObservationIgnored var tracking = false {
        didSet {
            if tracking {
                destination = nil
                animating = false
            }
        }
    }
    @ObservationIgnored var animating = false {
        didSet { if !animating { scheduleAlignment() } }
    }
    private(set) var visited: Set<String> = []
    var flash: String?
    private(set) var trail = DollarsTrail()
    @ObservationIgnored private var frames: [String: CGRect] = [:]
    @ObservationIgnored private var viewport = DollarsViewport(top: 0, height: 0, contentHeight: 0)
    private struct Destination {
        var id: String
        let shift: CGFloat?
        var mention = false
        var returning: DollarsTrail?
        // 惰性行实测、上下栏伸缩可能分批完成，边界处无法再滚时也要收敛。
        var remaining = 4
    }
    @ObservationIgnored private var destination: Destination?
    @ObservationIgnored private var pendingLayout = false
    @ObservationIgnored var visible: [String] = [] {
        didSet { scheduleAlignment() }
    }
    @ObservationIgnored var restored = false

    func measured(_ id: String, _ rect: CGRect) {
        frames[id] = rect
        if destination?.id == id { scheduleAlignment() }
    }

    func forget(_ id: String) { frames[id] = nil }

    func applyRevisions(from previous: [DollarsMessage], to rows: [DollarsMessage]) {
        guard !previous.isEmpty, trail.depth > 0 || !visited.isEmpty || destination != nil else { return }
        var changes: [String: String] = [:]
        let byRoom = Dictionary(uniqueKeysWithValues: previous.compactMap { old in old.roomID.map { ($0, old.id) } })
        for row in rows where row.edited {
            guard let room = row.roomID, let old = byRoom[room], old != row.id else { continue }
            changes[old] = row.id
        }
        guard !changes.isEmpty else { return }
        trail.remap(changes)
        visited = Set(visited.map { changes[$0] ?? $0 })
        destination?.returning?.remap(changes)
        if let id = destination?.id, let updated = changes[id] { destination?.id = updated }
    }

    func moved(to next: DollarsViewport) {
        let previous = viewport
        viewport = next
        scheduleAlignment(after: previous)
    }

    func follow(_ message: DollarsMessage, from source: String? = nil, last: String?, mention: Bool = false) {
        let selected = source.flatMap { frames[$0] != nil ? $0 : nil }
        let order = selected.map { current in [current] + visible.filter { $0 != current } } ?? visible
        let anchors = order.compactMap { id in
            frames[id].map { DollarsTrail.Anchor(id: id, shift: $0.minY) }
        }
        trail.push(anchors, latest: atBottom ? last : nil, mention: mention)
        tracking = false
        atBottom = false
        flash = nil
        seek(Destination(id: message.id, shift: nil, mention: mention))
    }

    func back(_ rows: [DollarsMessage], last: String?) {
        tracking = false
        flash = nil
        // 先在副本上查找。手指打断滚动时，仍能回到同一个出发点。
        var trail = self.trail
        switch trail.pop(available: Set(rows.map(\.id)), latest: last) {
        case .anchor(let target):
            atBottom = false
            seek(Destination(id: target.id, shift: target.shift, returning: trail))
        case .bottom:
            latest(keeping: trail)
        case nil:
            latest()
        }
    }

    private func seek(_ target: Destination) {
        destination = target
        if visible.contains(target.id), frames[target.id] != nil {
            scheduleAlignment()
        } else {
            // 不用前一次显示时的坐标校正新位置。远处的行还没有排版，直接交给系统按 ID 定位。
            let measured = frames.removeValue(forKey: target.id) != nil
            if measured {
                requestedPosition.scrollTo(id: target.id, anchor: .center)
            } else {
                withAnimation(nil) { requestedPosition.scrollTo(id: target.id, anchor: .center) }
            }
        }
    }

    private func bottomCorrection(after previous: DollarsViewport?) -> CGFloat? {
        guard atBottom, trail.depth == 0, let previous else { return nil }
        return viewport.bottomCorrection(after: previous)
    }

    // 合并这一轮布局的行坐标与视口更新，等图片和输入栏量完再检查是否仍需定位。
    private func scheduleAlignment(after previous: DollarsViewport? = nil) {
        guard !pendingLayout, !animating, !tracking,
              destination != nil || bottomCorrection(after: previous) != nil else { return }
        pendingLayout = true
        Task { @MainActor [weak self] in
            await Task.yield()
            self?.align(after: previous)
        }
    }

    private func align(after previous: DollarsViewport?) {
        pendingLayout = false
        let height = viewport.height
        guard !animating, !tracking, height > 0 else { return }
        if let y = bottomCorrection(after: previous) {
            requestedPosition.scrollTo(y: y)
            return
        }
        guard let target = destination, let rect = frames[target.id] else { return }
        // 预取的行也会发来几何回调，尚未进入视口时不能中断按 ID 定位。
        guard rect.maxY > 0, rect.minY < height else { return }
        let shift = target.shift ?? max(0, (height - rect.height) / 2)
        let offset = viewport.top
        let y = min(viewport.bottom, max(0, offset + rect.minY - shift))
        if abs(offset - y) > 0.5, target.remaining > 0 {
            destination?.remaining -= 1
            requestedPosition.scrollTo(y: y)
            // 等下一次实测偏移或行坐标再校准，避免同一轮布局反复使用旧坐标。
            return
        }
        destination = nil
        if let returning = target.returning {
            trail = returning
        } else {
            flash = target.id
            if target.mention { visited.insert(target.id) }
        }
    }

    func latest(keeping path: DollarsTrail = DollarsTrail()) {
        trail = path
        visited.removeAll()
        destination = nil
        flash = nil
        tracking = false
        atBottom = true
        // 长历史重新从末端排版，避免用前一屏估高定位到空白区。
        frames.removeAll(keepingCapacity: true)
        visible = []
        bottomGeneration &+= 1
    }
}
