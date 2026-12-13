import ChogumiModel
import CoreGraphics
import CoreText
import CryptoKit
import Foundation
import Observation
import SwiftUI
import Synchronization

// MARK: - 稳定摘要与列表外状态存储

/// BBCode 正文稳定摘要工具：生成跨进程恒定的定长 SHA-256 十六进制字符串，用于缺省状态键。
public enum BBCodeContentDigest {
    public static func sha256Hex(of source: String) -> String {
        hexString(of: SHA256.hash(data: Data(source.utf8)))
    }

    /// 对完整 `BBCodeAst` 结构做确定性规范序列化并计算 SHA-256 摘要，
    /// 保留 `[mask]` 等所有节点边界与属性，确保纯文本相同但结构不同的 AST 拥有独立状态键。
    public static func sha256Hex(of ast: BBCodeAst) -> String {
        var hasher = SHA256()
        updateString("ast:v1", into: &hasher)
        updateNodes(ast.nodes, into: &hasher)
        return hexString(of: hasher.finalize())
    }

    private static func hexString(of digest: SHA256.Digest) -> String {
        digest.map { byte in
            let hex = String(byte, radix: 16)
            return byte < 16 ? "0" + hex : hex
        }.joined()
    }

    private static func updateUInt8(_ value: UInt8, into hasher: inout SHA256) {
        withUnsafeBytes(of: value) { hasher.update(bufferPointer: $0) }
    }

    private static func updateUInt64(_ value: UInt64, into hasher: inout SHA256) {
        var big = value.bigEndian
        withUnsafeBytes(of: &big) { hasher.update(bufferPointer: $0) }
    }

    private static func updateBool(_ value: Bool, into hasher: inout SHA256) {
        updateUInt8(value ? 1 : 0, into: &hasher)
    }

    private static func updateString(_ value: String, into hasher: inout SHA256) {
        let utf8 = Array(value.utf8)
        updateUInt64(UInt64(utf8.count), into: &hasher)
        utf8.withUnsafeBytes { hasher.update(bufferPointer: $0) }
    }

    private static func updateOptionalString(_ value: String?, into hasher: inout SHA256) {
        if let value {
            updateUInt8(1, into: &hasher)
            updateString(value, into: &hasher)
        } else {
            updateUInt8(0, into: &hasher)
        }
    }

    private static func updateOptionalDouble(_ value: Double?, into hasher: inout SHA256) {
        if let value {
            updateUInt8(1, into: &hasher)
            let canonicalBits: UInt64
            if value.isNaN {
                canonicalBits = Double.nan.bitPattern
            } else if value.isZero {
                canonicalBits = 0
            } else {
                canonicalBits = value.bitPattern
            }
            updateUInt64(canonicalBits, into: &hasher)
        } else {
            updateUInt8(0, into: &hasher)
        }
    }

    private static func updateAlign(_ align: BBCodeAlign, into hasher: inout SHA256) {
        switch align {
        case .start: updateUInt8(0, into: &hasher)
        case .center: updateUInt8(1, into: &hasher)
        case .end: updateUInt8(2, into: &hasher)
        }
    }

    private static func updateNodes(_ nodes: [BBCodeNode], into hasher: inout SHA256) {
        updateUInt64(UInt64(nodes.count), into: &hasher)
        for node in nodes {
            updateNode(node, into: &hasher)
        }
    }

    private static func updateNode(_ node: BBCodeNode, into hasher: inout SHA256) {
        switch node {
        case .text(let value):
            updateUInt8(1, into: &hasher)
            updateString(value, into: &hasher)
        case .bold(let children):
            updateUInt8(2, into: &hasher)
            updateNodes(children, into: &hasher)
        case .italic(let children):
            updateUInt8(3, into: &hasher)
            updateNodes(children, into: &hasher)
        case .underline(let children):
            updateUInt8(4, into: &hasher)
            updateNodes(children, into: &hasher)
        case .strike(let children):
            updateUInt8(5, into: &hasher)
            updateNodes(children, into: &hasher)
        case .size(let value, let children):
            updateUInt8(6, into: &hasher)
            updateOptionalDouble(value, into: &hasher)
            updateNodes(children, into: &hasher)
        case .color(let value, let children):
            updateUInt8(7, into: &hasher)
            updateOptionalString(value, into: &hasher)
            updateNodes(children, into: &hasher)
        case .mask(let children):
            updateUInt8(8, into: &hasher)
            updateNodes(children, into: &hasher)
        case .quote(let children):
            updateUInt8(9, into: &hasher)
            updateNodes(children, into: &hasher)
        case .url(let value, let children):
            updateUInt8(10, into: &hasher)
            updateOptionalString(value, into: &hasher)
            updateNodes(children, into: &hasher)
        case .subjectLink(let id, let children):
            updateUInt8(11, into: &hasher)
            updateUInt64(UInt64(bitPattern: Int64(id)), into: &hasher)
            updateNodes(children, into: &hasher)
        case .user(let username, let children):
            updateUInt8(12, into: &hasher)
            updateString(username, into: &hasher)
            updateNodes(children, into: &hasher)
        case .smiley(let code):
            updateUInt8(13, into: &hasher)
            updateString(code, into: &hasher)
        case .image(let source, let width, let height, let link):
            updateUInt8(14, into: &hasher)
            updateOptionalString(source, into: &hasher)
            updateOptionalDouble(width, into: &hasher)
            updateOptionalDouble(height, into: &hasher)
            updateOptionalString(link, into: &hasher)
        case .section(let layout, let children):
            updateUInt8(15, into: &hasher)
            switch layout {
            case .aligned(let align):
                updateUInt8(0, into: &hasher)
                updateAlign(align, into: &hasher)
            case .indent:
                updateUInt8(1, into: &hasher)
            case .floating(let align):
                updateUInt8(2, into: &hasher)
                updateAlign(align, into: &hasher)
            }
            updateNodes(children, into: &hasher)
        case .codeBlock(let text):
            updateUInt8(16, into: &hasher)
            updateString(text, into: &hasher)
        case .listBlock(let items):
            updateUInt8(17, into: &hasher)
            updateUInt64(UInt64(items.count), into: &hasher)
            for item in items {
                updateNodes(item, into: &hasher)
            }
        case .unknown(let name, let value, let children, let hasClosingTag):
            updateUInt8(18, into: &hasher)
            updateString(name, into: &hasher)
            updateOptionalString(value, into: &hasher)
            updateBool(hasClosingTag, into: &hasher)
            updateNodes(children, into: &hasher)
        }
    }
}

/// 列表之上的 BBCode `[mask]` 剧透揭示状态存储：
/// 按稳定 `contentKey`（调用方传入条目/楼层键，缺失时回落为正文 SHA-256 摘要）与文档内遮罩下标隔离，
/// 避免懒加载容器滚出销毁后丢失揭示状态，亦不拿可变原文充当持久键。
@Observable
@MainActor
public final class BBCodeMaskRevealStore {
    private var revealedByKey: [String: Set<Int>] = [:]
    private var keyOrder: [String] = []
    private let maxEntries: Int

    public init(maxEntries: Int = 512) {
        self.maxEntries = max(1, maxEntries)
    }

    /// 优先使用调用方提供的非空稳定键，缺失或纯空白时回落为正文稳定 SHA-256 摘要。
    public nonisolated static func resolvedContentKey(explicitKey: String?, source: String) -> String {
        if let explicitKey {
            let trimmed = explicitKey.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }
        return BBCodeContentDigest.sha256Hex(of: source)
    }

    /// 优先使用调用方提供的非空稳定键，缺失或纯空白时回落为保留完整节点结构的 AST SHA-256 摘要。
    public nonisolated static func resolvedContentKey(explicitKey: String?, ast: BBCodeAst) -> String {
        if let explicitKey {
            let trimmed = explicitKey.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }
        return BBCodeContentDigest.sha256Hex(of: ast)
    }

    public func isRevealed(contentKey: String, maskIndex: Int) -> Bool {
        revealedByKey[contentKey]?.contains(maskIndex) ?? false
    }

    public func revealedIndices(for contentKey: String) -> Set<Int> {
        revealedByKey[contentKey] ?? []
    }

    public func setRevealed(_ revealed: Bool, contentKey: String, maskIndex: Int) {
        guard maskIndex >= 0 else { return }
        if revealed {
            var set = revealedByKey[contentKey] ?? []
            let inserted = set.insert(maskIndex).inserted
            if inserted || revealedByKey[contentKey] == nil {
                revealedByKey[contentKey] = set
                touchOrder(for: contentKey)
            }
        } else if var set = revealedByKey[contentKey] {
            set.remove(maskIndex)
            if set.isEmpty {
                revealedByKey.removeValue(forKey: contentKey)
                keyOrder.removeAll { $0 == contentKey }
            } else {
                revealedByKey[contentKey] = set
            }
        }
    }

    @discardableResult
    public func toggle(contentKey: String, maskIndex: Int) -> Bool {
        let next = !isRevealed(contentKey: contentKey, maskIndex: maskIndex)
        setRevealed(next, contentKey: contentKey, maskIndex: maskIndex)
        return next
    }

    public func clear(contentKey: String) {
        revealedByKey.removeValue(forKey: contentKey)
        keyOrder.removeAll { $0 == contentKey }
    }

    public func clearAll() {
        revealedByKey.removeAll()
        keyOrder.removeAll()
    }

    private func touchOrder(for key: String) {
        keyOrder.removeAll { $0 == key }
        keyOrder.append(key)
        while keyOrder.count > maxEntries {
            let oldest = keyOrder.removeFirst()
            revealedByKey.removeValue(forKey: oldest)
        }
    }
}

/// 列表之上的 BBCode 图片尺寸、宽高比与临时失败态有界 LRU 缓存（线程安全且支持 SwiftUI 观测刷新）：
/// - 保留完整自然逻辑尺寸（不放大徽章、不误裁超宽徽章），同时维持 `0.25...4.0` 钳制宽高比向后兼容；
/// - 失败记录带有短 TTL（默认 30 秒）并支持显式 `clearFailure(forKey:)` 重试，既避免列表快滑回滚反复闪现 16:9 灰框，
///   也保证断网恢复、重进帖子或手动点击「重试」后能重新拉取恢复。
public final class BBCodeImageAspectRatioCache: Observable, Sendable {
    public static let minAspectRatio: CGFloat = 0.25
    public static let maxAspectRatio: CGFloat = 4.0
    public static let defaultAspectRatio: CGFloat = 16.0 / 9.0
    public static let defaultFailureRetentionInterval: TimeInterval = 30

    private struct Node: Sendable {
        var ratio: CGFloat
        var naturalSize: CGSize?
        var isVector: Bool
        var prev: String?
        var next: String?
    }

    private struct State: Sendable {
        let capacity: Int
        var revision: UInt64 = 0
        var nodes: [String: Node] = [:]
        var head: String?
        var tail: String?
        var failedAtByKey: [String: TimeInterval] = [:]
        var failedOrder: [String] = []

        mutating func get(_ key: String) -> Node? {
            guard let node = nodes[key] else { return nil }
            moveToTail(key)
            return node
        }

        func isFailed(
            for key: String,
            now: TimeInterval,
            retentionInterval: TimeInterval
        ) -> Bool {
            guard let failedAt = failedAtByKey[key] else { return false }
            guard retentionInterval > 0 else { return false }
            return (now - failedAt) < retentionInterval
        }

        mutating func touchIfEqual(
            ratio: CGFloat,
            naturalSize: CGSize?,
            isVector: Bool,
            for key: String
        ) -> Bool {
            guard failedAtByKey[key] == nil,
                  let existing = nodes[key],
                  abs(existing.ratio - ratio) <= 1e-6,
                  existing.isVector == isVector else {
                return false
            }
            let sameNaturalSize: Bool = switch (existing.naturalSize, naturalSize) {
            case (.none, .none):
                true
            case (.some(let lhs), .some(let rhs)):
                abs(lhs.width - rhs.width) <= 0.5 && abs(lhs.height - rhs.height) <= 0.5
            default:
                false
            }
            guard sameNaturalSize else { return false }
            moveToTail(key)
            return true
        }

        mutating func set(
            ratio: CGFloat,
            naturalSize: CGSize?,
            isVector: Bool,
            for key: String
        ) -> Bool {
            guard capacity > 0 else { return false }
            let clearedFailure = clearFailure(for: key)
            if var existing = nodes[key] {
                let ratioChanged = abs(existing.ratio - ratio) > 1e-6
                let sizeChanged: Bool = switch (existing.naturalSize, naturalSize) {
                case (.none, .none):
                    false
                case (.some(let lhs), .some(let rhs)):
                    abs(lhs.width - rhs.width) > 0.5 || abs(lhs.height - rhs.height) > 0.5
                default:
                    true
                }
                let vectorChanged = existing.isVector != isVector
                let changed = ratioChanged || sizeChanged || vectorChanged || clearedFailure
                existing.ratio = ratio
                existing.naturalSize = naturalSize
                existing.isVector = isVector
                nodes[key] = existing
                moveToTail(key)
                if changed {
                    revision &+= 1
                }
                return changed
            }

            let node = Node(
                ratio: ratio,
                naturalSize: naturalSize,
                isVector: isVector,
                prev: tail,
                next: nil
            )
            if let currentTail = tail {
                nodes[currentTail]?.next = key
            } else {
                head = key
            }
            tail = key
            nodes[key] = node
            revision &+= 1

            while nodes.count > capacity, let oldest = head {
                remove(oldest)
            }
            return true
        }

        mutating func markFailed(
            for key: String,
            now: TimeInterval,
            retentionInterval: TimeInterval
        ) -> Bool {
            guard capacity > 0, retentionInterval > 0 else { return false }
            pruneExpiredFailures(now: now, retentionInterval: retentionInterval)
            let wasActive = failedAtByKey[key] != nil
            failedAtByKey[key] = now
            failedOrder.removeAll { $0 == key }
            failedOrder.append(key)
            while failedOrder.count > capacity {
                let oldest = failedOrder.removeFirst()
                failedAtByKey.removeValue(forKey: oldest)
            }
            revision &+= 1
            return !wasActive
        }

        @discardableResult
        mutating func clearFailure(for key: String) -> Bool {
            guard failedAtByKey.removeValue(forKey: key) != nil else { return false }
            failedOrder.removeAll { $0 == key }
            return true
        }

        mutating func pruneExpiredFailures(now: TimeInterval, retentionInterval: TimeInterval) {
            guard !failedOrder.isEmpty else { return }
            if retentionInterval <= 0 {
                failedAtByKey.removeAll()
                failedOrder.removeAll()
                return
            }
            failedOrder.removeAll { key in
                guard let failedAt = failedAtByKey[key] else { return true }
                if (now - failedAt) >= retentionInterval {
                    failedAtByKey.removeValue(forKey: key)
                    return true
                }
                return false
            }
        }

        mutating func clear() -> Bool {
            guard !nodes.isEmpty || !failedAtByKey.isEmpty else { return false }
            nodes.removeAll()
            head = nil
            tail = nil
            failedAtByKey.removeAll()
            failedOrder.removeAll()
            revision &+= 1
            return true
        }

        private mutating func moveToTail(_ key: String) {
            guard key != tail, let node = nodes[key] else { return }
            if let prev = node.prev {
                nodes[prev]?.next = node.next
            } else {
                head = node.next
            }
            if let next = node.next {
                nodes[next]?.prev = node.prev
            }
            nodes[key]?.prev = tail
            nodes[key]?.next = nil
            if let currentTail = tail {
                nodes[currentTail]?.next = key
            } else {
                head = key
            }
            tail = key
        }

        private mutating func remove(_ key: String) {
            guard let node = nodes.removeValue(forKey: key) else { return }
            if let prev = node.prev {
                nodes[prev]?.next = node.next
            } else {
                head = node.next
            }
            if let next = node.next {
                nodes[next]?.prev = node.prev
            } else {
                tail = node.prev
            }
        }
    }

    private let state: Mutex<State>
    private let registrar = ObservationRegistrar()
    private let failureRetentionInterval: TimeInterval
    private let clock: @Sendable () -> TimeInterval

    public init(
        capacity: Int = 256,
        failureRetentionInterval: TimeInterval = BBCodeImageAspectRatioCache.defaultFailureRetentionInterval
    ) {
        self.state = Mutex(State(capacity: max(1, capacity)))
        self.failureRetentionInterval = max(0, failureRetentionInterval)
        self.clock = { ProcessInfo.processInfo.systemUptime }
    }

    internal init(
        capacity: Int = 256,
        failureRetentionInterval: TimeInterval = BBCodeImageAspectRatioCache.defaultFailureRetentionInterval,
        clock: @escaping @Sendable () -> TimeInterval
    ) {
        self.state = Mutex(State(capacity: max(1, capacity)))
        self.failureRetentionInterval = max(0, failureRetentionInterval)
        self.clock = clock
    }

    /// 将原始宽高比钳制到 `0.25...4.0`；非有限或非正数返回 `nil`。
    public static func clampedAspectRatio(_ ratio: Double) -> CGFloat? {
        guard ratio.isFinite, ratio > 0 else { return nil }
        return min(max(CGFloat(ratio), minAspectRatio), maxAspectRatio)
    }

    /// 由像素或声明尺寸推导钳制后的宽高比；无效尺寸返回 `nil`。
    public static func clampedAspectRatio(width: Double, height: Double) -> CGFloat? {
        guard width.isFinite, height.isFinite, width > 0, height > 0 else { return nil }
        return clampedAspectRatio(width / height)
    }

    private static func validatedSize(_ size: CGSize) -> CGSize? {
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 else {
            return nil
        }
        let ratio = size.width / size.height
        guard ratio.isFinite, ratio > 0 else { return nil }
        return size
    }

    /// 缓存当前条目数。
    public var count: Int {
        state.withLock { $0.nodes.count }
    }

    private var revision: UInt64 {
        registrar.access(self, keyPath: \.revision)
        return state.withLock(\.revision)
    }

    /// 查询缓存宽高比（命中时刷新 LRU 活跃度并向 SwiftUI 登记观测依赖）。
    public func aspectRatio(forKey key: String) -> CGFloat? {
        registrar.access(self, keyPath: \.revision)
        return state.withLock { $0.get(key)?.ratio }
    }

    /// 查询缓存自然逻辑尺寸（未钳制宽高比，区分徽章与高清图）。
    public func naturalSize(forKey key: String) -> CGSize? {
        registrar.access(self, keyPath: \.revision)
        return state.withLock { $0.get(key)?.naturalSize }
    }

    /// 查询该图是否由矢量 SVG 光栅化而来。
    public func isVector(forKey key: String) -> Bool {
        registrar.access(self, keyPath: \.revision)
        return state.withLock { $0.get(key)?.isVector ?? false }
    }

    /// 查询该图当前是否处于临时失败退避窗口内（超过 `failureRetentionInterval` 自动失效并允许重新加载）。
    public func isFailed(forKey key: String) -> Bool {
        registrar.access(self, keyPath: \.revision)
        let now = clock()
        let retention = failureRetentionInterval
        return state.withLock { $0.isFailed(for: key, now: now, retentionInterval: retention) }
    }

    /// 写入解码像素尺寸对应的自然尺寸与钳制宽高比；尺寸无效返回 `nil`。
    @discardableResult
    public func record(size: CGSize, forKey key: String) -> CGFloat? {
        record(naturalSize: size, isVector: false, forKey: key)
    }

    /// 写入解码后的自然逻辑尺寸（区分矢量 SVG 与位图）及对应钳制宽高比。
    @discardableResult
    public func record(naturalSize size: CGSize, isVector: Bool, forKey key: String) -> CGFloat? {
        guard let validSize = Self.validatedSize(size),
              let clamped = Self.clampedAspectRatio(width: Double(validSize.width), height: Double(validSize.height)) else {
            return nil
        }
        if state.withLock({ $0.touchIfEqual(ratio: clamped, naturalSize: validSize, isVector: isVector, for: key) }) {
            return clamped
        }
        registrar.withMutation(of: self, keyPath: \.revision) {
            _ = state.withLock {
                $0.set(ratio: clamped, naturalSize: validSize, isVector: isVector, for: key)
            }
        }
        return clamped
    }

    /// 写入原始宽高比（自动钳制到 `0.25...4.0`）；仅在值变化时触发观测通知。
    @discardableResult
    public func record(aspectRatio rawRatio: Double, forKey key: String) -> CGFloat? {
        guard let clamped = Self.clampedAspectRatio(rawRatio) else { return nil }
        if state.withLock({ $0.touchIfEqual(ratio: clamped, naturalSize: nil, isVector: false, for: key) }) {
            return clamped
        }
        registrar.withMutation(of: self, keyPath: \.revision) {
            _ = state.withLock {
                $0.set(ratio: clamped, naturalSize: nil, isVector: false, for: key)
            }
        }
        return clamped
    }

    /// 记录指定图片地址加载失败（带短 TTL 与有界 LRU 容量，避免回滚反复闪灰框同时允许超时后自动恢复）。
    public func recordFailure(forKey key: String) {
        let now = clock()
        let retention = failureRetentionInterval
        guard retention > 0 else { return }
        registrar.withMutation(of: self, keyPath: \.revision) {
            _ = state.withLock { $0.markFailed(for: key, now: now, retentionInterval: retention) }
        }
    }

    /// 显式清除指定图片地址的失败标记以触发立即重试。
    public func clearFailure(forKey key: String) {
        guard state.withLock({ $0.failedAtByKey[key] != nil }) else { return }
        registrar.withMutation(of: self, keyPath: \.revision) {
            state.withLock { state in
                if state.clearFailure(for: key) {
                    state.revision &+= 1
                }
            }
        }
    }

    public func clear() {
        guard state.withLock({ !$0.nodes.isEmpty || !$0.failedAtByKey.isEmpty }) else { return }
        registrar.withMutation(of: self, keyPath: \.revision) {
            _ = state.withLock { $0.clear() }
        }
    }

    /// 解析用于排版的自然逻辑尺寸：缓存实测尺寸优先，其次 BBCode 显式声明 `[img=W,H]`，未知返回 `nil`。
    public func resolvedNaturalSize(
        forKey key: String,
        declaredWidth: Double?,
        declaredHeight: Double?
    ) -> CGSize? {
        if let cached = naturalSize(forKey: key) {
            return cached
        }
        if let declaredWidth,
           let declaredHeight,
           let valid = Self.validatedSize(CGSize(width: declaredWidth, height: declaredHeight)) {
            return valid
        }
        return nil
    }

    /// 计算图片块当前应采用的展示宽高比：缓存实测值优先，其次 BBCode 声明尺寸，最后默认 `16:9`。
    public func resolvedAspectRatio(
        forKey key: String,
        declaredWidth: Double?,
        declaredHeight: Double?
    ) -> CGFloat {
        if let cached = aspectRatio(forKey: key) {
            return cached
        }
        if let declaredWidth,
           let declaredHeight,
           let declared = Self.clampedAspectRatio(width: declaredWidth, height: declaredHeight) {
            return declared
        }
        return Self.defaultAspectRatio
    }
}

public extension EnvironmentValues {
    /// 列表之上共享的 BBCode 遮罩揭示状态；未注入时由组件局部状态兜底。
    @Entry var chogumiBBCodeMaskStore: BBCodeMaskRevealStore? = nil
    /// 列表之上共享的 BBCode 图片宽高比缓存；未注入时由组件局部缓存兜底。
    @Entry var chogumiBBCodeImageAspectCache: BBCodeImageAspectRatioCache? = nil
}

// MARK: - 纯几何与语义渲染模型

/// `[size=...]` 相对缩放倍率钳制规则（配合 Dynamic Type 随系统字号缩放）。
public enum BBCodeSizeScale {
    public static let referencePoints: Double = 16.0
    public static let minScale: Double = 0.75
    public static let maxScale: Double = 2.5

    public static func clampedScale(for rawSize: Double?) -> Double {
        guard let rawSize, rawSize.isFinite, rawSize > 0 else { return 1.0 }
        return min(max(rawSize / referencePoints, minScale), maxScale)
    }
}

/// `[color=...]` 支持的明暗自适应具名色。
public enum BBCodeNamedColor: String, Sendable, Equatable, Hashable, CaseIterable {
    case red
    case orange
    case yellow
    case green
    case blue
    case purple
    case pink
    case brown
    case black
    case gray
    case white

    public var swiftUIColor: Color {
        switch self {
        case .red:
            ChogumiColors.dynamic(
                light: Color.Resolved(colorSpace: .sRGB, red: 0.70, green: 0.15, blue: 0.12, opacity: 1),
                dark: Color.Resolved(colorSpace: .sRGB, red: 0.96, green: 0.47, blue: 0.49, opacity: 1)
            )
        case .orange:
            ChogumiColors.dynamic(
                light: Color.Resolved(colorSpace: .sRGB, red: 0.60, green: 0.29, blue: 0.00, opacity: 1),
                dark: Color.Resolved(colorSpace: .sRGB, red: 1.00, green: 0.72, blue: 0.42, opacity: 1)
            )
        case .yellow:
            ChogumiColors.dynamic(
                light: Color.Resolved(colorSpace: .sRGB, red: 0.48, green: 0.35, blue: 0.00, opacity: 1),
                dark: Color.Resolved(colorSpace: .sRGB, red: 0.96, green: 0.83, blue: 0.37, opacity: 1)
            )
        case .green:
            ChogumiColors.dynamic(
                light: Color.Resolved(colorSpace: .sRGB, red: 0.11, green: 0.43, blue: 0.14, opacity: 1),
                dark: Color.Resolved(colorSpace: .sRGB, red: 0.53, green: 0.85, blue: 0.55, opacity: 1)
            )
        case .blue:
            ChogumiColors.dynamic(
                light: Color.Resolved(colorSpace: .sRGB, red: 0.11, green: 0.37, blue: 0.75, opacity: 1),
                dark: Color.Resolved(colorSpace: .sRGB, red: 0.62, green: 0.78, blue: 1.00, opacity: 1)
            )
        case .purple:
            ChogumiColors.dynamic(
                light: Color.Resolved(colorSpace: .sRGB, red: 0.42, green: 0.18, blue: 0.70, opacity: 1),
                dark: Color.Resolved(colorSpace: .sRGB, red: 0.82, green: 0.66, blue: 0.96, opacity: 1)
            )
        case .pink:
            ChogumiColors.dynamic(
                light: Color.Resolved(colorSpace: .sRGB, red: 0.65, green: 0.19, blue: 0.40, opacity: 1),
                dark: Color.Resolved(colorSpace: .sRGB, red: 0.95, green: 0.66, blue: 0.81, opacity: 1)
            )
        case .brown:
            ChogumiColors.dynamic(
                light: Color.Resolved(colorSpace: .sRGB, red: 0.42, green: 0.26, blue: 0.15, opacity: 1),
                dark: Color.Resolved(colorSpace: .sRGB, red: 0.83, green: 0.65, blue: 0.52, opacity: 1)
            )
        case .black:
            ChogumiColors.inkPrimary
        case .gray:
            ChogumiColors.inkSecondary
        case .white:
            ChogumiColors.dynamic(
                light: Color.Resolved(colorSpace: .sRGB, red: 0.34, green: 0.33, blue: 0.35, opacity: 1),
                dark: Color.Resolved(colorSpace: .sRGB, red: 1.00, green: 1.00, blue: 1.00, opacity: 1)
            )
        }
    }
}

/// `[color=...]` 解析后的颜色语义值。
public enum BBCodeColorValue: Sendable, Equatable, Hashable {
    case named(BBCodeNamedColor)
    case rgb(red: Double, green: Double, blue: Double)

    /// 解析 `#rgb`、`#rrggbb` 与常见具名色；不可识别值返回 `nil` 回退正文默认色。
    public static func parse(_ raw: String?) -> BBCodeColorValue? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return nil }

        if trimmed.hasPrefix("#") {
            let hex = String(trimmed.dropFirst())
            if hex.count == 3 {
                let chars = Array(hex)
                guard let r = Int(String(chars[0]), radix: 16),
                      let g = Int(String(chars[1]), radix: 16),
                      let b = Int(String(chars[2]), radix: 16) else {
                    return nil
                }
                return .rgb(
                    red: Double(r * 17) / 255.0,
                    green: Double(g * 17) / 255.0,
                    blue: Double(b * 17) / 255.0
                )
            }
            if hex.count == 6 {
                guard let value = UInt32(hex, radix: 16) else { return nil }
                let r = Double((value >> 16) & 0xFF) / 255.0
                let g = Double((value >> 8) & 0xFF) / 255.0
                let b = Double(value & 0xFF) / 255.0
                return .rgb(red: r, green: g, blue: b)
            }
            return nil
        }

        if trimmed == "grey" {
            return .named(.gray)
        }
        return BBCodeNamedColor(rawValue: trimmed).map(Self.named)
    }

    public var swiftUIColor: Color {
        switch self {
        case .named(let named):
            named.swiftUIColor
        case .rgb(let red, let green, let blue):
            Color(.sRGB, red: red, green: green, blue: blue, opacity: 1)
        }
    }
}

/// 行内链接目标：站内强类型路由（`[subject]` / `[user]`）或合法 `http(s)` 地址（`[url]`）。
public enum BBCodeLinkTarget: Sendable, Equatable, Hashable {
    case route(InAppRoute)
    case url(URL)
}

/// 行内排版叠加样式。
public struct BBCodeInlineStyle: Sendable, Equatable, Hashable {
    public var isBold: Bool
    public var isItalic: Bool
    public var isUnderline: Bool
    public var isStrikethrough: Bool
    public var isMonospaced: Bool
    public var sizeScale: Double
    public var color: BBCodeColorValue?
    public var link: BBCodeLinkTarget?

    public init(
        isBold: Bool = false,
        isItalic: Bool = false,
        isUnderline: Bool = false,
        isStrikethrough: Bool = false,
        isMonospaced: Bool = false,
        sizeScale: Double = 1.0,
        color: BBCodeColorValue? = nil,
        link: BBCodeLinkTarget? = nil
    ) {
        self.isBold = isBold
        self.isItalic = isItalic
        self.isUnderline = isUnderline
        self.isStrikethrough = isStrikethrough
        self.isMonospaced = isMonospaced
        self.sizeScale = sizeScale
        self.color = color
        self.link = link
    }
}

/// 单个带样式的纯文本片段。
public struct BBCodeTextRun: Sendable, Equatable, Hashable {
    public let text: String
    public let style: BBCodeInlineStyle

    public init(text: String, style: BBCodeInlineStyle) {
        self.text = text
        self.style = style
    }
}

/// 单个行内表情片段，覆盖 `SmileyCatalog.Family` 全部 7 个家族。
public struct BBCodeSmileyRun: Sendable, Equatable, Hashable {
    public let rawCode: String
    public let normalizedCode: String?
    public let family: SmileyCatalog.Family?
    public let scale: SmileyCatalog.Scale
    public let widthRatio: Double
    public let accessibilityLabel: String
    public let link: BBCodeLinkTarget?

    public init(rawCode: String, link: BBCodeLinkTarget? = nil) {
        self.rawCode = rawCode
        let entry = SmileyCatalog.entry(of: rawCode)
        self.normalizedCode = entry?.code
        self.family = entry?.family
        self.scale = entry.map { SmileyCatalog.scale(of: $0.family) } ?? .small
        self.widthRatio = SmileyCatalog.widthRatio(of: rawCode)
        self.accessibilityLabel = entry.flatMap { SmileyCatalog.name(of: $0.code) } ?? rawCode
        self.link = link
    }

    /// 表情无法加载或未配置地址解析器时的文本降级写法。
    public var fallbackText: String {
        smileyTextOf(rawCode)
    }
}

/// 遮罩内部可承载的行内元素。
public enum BBCodeMaskItem: Sendable, Equatable, Hashable {
    case text(BBCodeTextRun)
    case smiley(BBCodeSmileyRun)
}

/// 行内剧透遮罩片段：随正文自然折行，持有文档内唯一顺序 `maskIndex`。
public struct BBCodeMaskRun: Sendable, Equatable, Hashable {
    public let maskIndex: Int
    public let items: [BBCodeMaskItem]

    public init(maskIndex: Int, items: [BBCodeMaskItem]) {
        self.maskIndex = maskIndex
        self.items = items
    }

    public var containsSmiley: Bool {
        items.contains {
            if case .smiley = $0 { return true }
            return false
        }
    }
}

/// 行内段落中的顺序片段。
public enum BBCodeInlineSegment: Sendable, Equatable, Hashable {
    case text(BBCodeTextRun)
    case smiley(BBCodeSmileyRun)
    case mask(BBCodeMaskRun)

    public var maskIndex: Int? {
        if case .mask(let run) = self {
            return run.maskIndex
        }
        return nil
    }
}

/// 块级图片项（来自 `[img]` 与 `[photo]`；当位于 `[mask]` 内时携带所属遮罩序号 `maskIndex`）。
public struct BBCodeImageItem: Sendable, Equatable, Hashable {
    public let rawSource: String
    public let declaredWidth: Double?
    public let declaredHeight: Double?
    public let linkURL: URL?
    public let galleryIndex: Int?
    public let maskIndex: Int?

    public init(
        rawSource: String,
        declaredWidth: Double? = nil,
        declaredHeight: Double? = nil,
        linkURL: URL? = nil,
        galleryIndex: Int? = nil,
        maskIndex: Int? = nil
    ) {
        self.rawSource = rawSource
        self.declaredWidth = declaredWidth
        self.declaredHeight = declaredHeight
        self.linkURL = linkURL
        self.galleryIndex = galleryIndex
        self.maskIndex = maskIndex
    }

    /// 该图片当前是否仍处于未揭开的 `[mask]` 剧透遮罩之下。
    public nonisolated func isHiddenByMask(
        revealSpoilers: Bool,
        revealedIndices: Set<Int>
    ) -> Bool {
        guard let maskIndex else { return false }
        return !revealSpoilers && !revealedIndices.contains(maskIndex)
    }
}

/// BBCode 渲染块树（纯值类型，脱离视图层级独立可测）。
public indirect enum BBCodeRenderBlock: Sendable, Equatable, Hashable {
    case paragraph([BBCodeInlineSegment])
    case quote([BBCodeRenderBlock])
    case codeBlock(String)
    case list([[BBCodeRenderBlock]])
    case image(BBCodeImageItem)
    case section(BBCodeSectionLayout, [BBCodeRenderBlock])
    case plugin(BBCodePluginBlock)

    public var isRichBlock: Bool {
        switch self {
        case .paragraph:
            false
        case .quote, .codeBlock, .list, .image, .section, .plugin:
            true
        }
    }
}

/// BBCode AST 转换后的完整渲染文档模型。
public struct BBCodeRenderDocument: Sendable, Equatable, Hashable {
    public let blocks: [BBCodeRenderBlock]
    public let maskCount: Int
    public let galleryImageItems: [BBCodeImageItem]

    public init(
        blocks: [BBCodeRenderBlock],
        maskCount: Int,
        galleryImageItems: [BBCodeImageItem] = []
    ) {
        self.blocks = blocks
        self.maskCount = maskCount
        self.galleryImageItems = galleryImageItems
    }

    /// 将 `BBCodeAst` 完整映射为可渲染块树，保留所有节点类型、叠加样式、唯一遮罩序号、可选块级插件认领与外层块上浮。
    public static func build(
        from ast: BBCodeAst,
        plugin: AnyBBCodeBlockPlugin? = nil
    ) -> BBCodeRenderDocument {
        var compiler = Compiler(plugin: plugin)
        let blocks = compiler.compileBlocks(ast.nodes, inherited: BBCodeInlineStyle(), allowPlugins: true)
        return BBCodeRenderDocument(
            blocks: blocks,
            maskCount: compiler.nextMaskIndex,
            galleryImageItems: compiler.galleryImageItems
        )
    }

    public static func build(
        from source: String,
        plugin: AnyBBCodeBlockPlugin? = nil
    ) -> BBCodeRenderDocument {
        build(from: BBCodeParser.parse(source), plugin: plugin)
    }

    /// 当前可进入全屏大图画廊的可见图片列表：自动剔除仍处于未揭开 `[mask]` 下的剧透图，防止左右划页剧透。
    public func visibleGalleryItems(
        revealSpoilers: Bool,
        revealedIndices: Set<Int>
    ) -> [BBCodeImageItem] {
        galleryImageItems.filter { item in
            !item.isHiddenByMask(revealSpoilers: revealSpoilers, revealedIndices: revealedIndices)
        }
    }

    private struct Compiler {
        let plugin: AnyBBCodeBlockPlugin?
        var nextMaskIndex = 0
        var galleryImageItems: [BBCodeImageItem] = []

        mutating func compileBlocks(
            _ nodes: [BBCodeNode],
            inherited: BBCodeInlineStyle,
            allowPlugins: Bool
        ) -> [BBCodeRenderBlock] {
            var blocks: [BBCodeRenderBlock] = []
            var inlineSegments: [BBCodeInlineSegment] = []
            var stripLeadingNewlinesAfterBlock = false

            func flushInline(stripTrailingNewlineBeforeBlock: Bool = false) {
                guard !inlineSegments.isEmpty else { return }
                if stripTrailingNewlineBeforeBlock {
                    trimTrailingSingleNewline(&inlineSegments)
                }
                if !inlineSegments.isEmpty, !isSpacesOnly(inlineSegments) {
                    blocks.append(.paragraph(inlineSegments))
                }
                inlineSegments.removeAll(keepingCapacity: true)
            }

            func emit(_ list: [BBCodeNode], style: BBCodeInlineStyle) {
                for node in list {
                    switch node {
                    case .text(let raw):
                        emitTextSplittingParagraphs(raw, style: style)
                    case .bold(let children):
                        var next = style
                        next.isBold = true
                        emit(children, style: next)
                    case .italic(let children):
                        var next = style
                        next.isItalic = true
                        emit(children, style: next)
                    case .underline(let children):
                        var next = style
                        next.isUnderline = true
                        emit(children, style: next)
                    case .strike(let children):
                        var next = style
                        next.isStrikethrough = true
                        emit(children, style: next)
                    case .size(let rawSize, let children):
                        var next = style
                        next.sizeScale = BBCodeSizeScale.clampedScale(for: rawSize)
                        emit(children, style: next)
                    case .color(let rawColor, let children):
                        var next = style
                        if let parsed = BBCodeColorValue.parse(rawColor) {
                            next.color = parsed
                        }
                        emit(children, style: next)
                    case .mask(let children):
                        let maskIndex = nextMaskIndex
                        nextMaskIndex += 1
                        if containsValidImage(children) {
                            emitMaskedWithImages(children, maskIndex: maskIndex, style: style)
                        } else {
                            var maskItems: [BBCodeMaskItem] = []
                            collectInlineMaskItems(children, style: style, into: &maskItems)
                            if !maskItems.isEmpty {
                                stripLeadingNewlinesAfterBlock = false
                                inlineSegments.append(.mask(BBCodeMaskRun(maskIndex: maskIndex, items: maskItems)))
                            }
                        }
                    case .quote(let children):
                        // 引用块内的列表不交给社区组件插件处理，防止误把引用里的投票变成可点击投票卡。
                        let childBlocks = compileBlocks(children, inherited: style, allowPlugins: false)
                        if !childBlocks.isEmpty {
                            flushInline(stripTrailingNewlineBeforeBlock: true)
                            blocks.append(.quote(childBlocks))
                            stripLeadingNewlinesAfterBlock = true
                        }
                    case .codeBlock(let text):
                        flushInline(stripTrailingNewlineBeforeBlock: true)
                        blocks.append(.codeBlock(text))
                        stripLeadingNewlinesAfterBlock = true
                    case .listBlock(let items):
                        if allowPlugins, let claimed = plugin?.claim(listItems: items) {
                            flushInline(stripTrailingNewlineBeforeBlock: true)
                            blocks.append(.plugin(claimed))
                            stripLeadingNewlinesAfterBlock = true
                        } else {
                            let compiledItems = items.map { compileBlocks($0, inherited: style, allowPlugins: false) }
                                .filter { !$0.isEmpty }
                            if !compiledItems.isEmpty {
                                flushInline(stripTrailingNewlineBeforeBlock: true)
                                blocks.append(.list(compiledItems))
                                stripLeadingNewlinesAfterBlock = true
                            }
                        }
                    case .url(let rawURL, let children):
                        let validURL = validatedHTTPURL(rawURL)
                        var next = style
                        if let validURL {
                            next.link = .url(validURL)
                            next.color = nil
                        }
                        if children.isEmpty {
                            if let rawURL, !rawURL.isEmpty {
                                emitTextSplittingParagraphs(rawURL, style: next)
                            }
                        } else {
                            emit(children, style: next)
                        }
                    case .subjectLink(let id, let children):
                        var next = style
                        next.link = .route(.subject(id: id))
                        next.color = nil
                        if children.isEmpty {
                            emitTextSplittingParagraphs("条目 #\(String(id))", style: next)
                        } else {
                            emit(children, style: next)
                        }
                    case .user(let username, let children):
                        let trimmed = username.trimmingCharacters(in: .whitespacesAndNewlines)
                        var next = style
                        if !trimmed.isEmpty {
                            next.link = .route(.user(userKey: trimmed))
                            next.color = nil
                        }
                        let startBlockCount = blocks.count
                        let startInlineCount = inlineSegments.count
                        emit(children, style: next)
                        if blocks.count == startBlockCount,
                           inlineSegments.count == startInlineCount,
                           !trimmed.isEmpty {
                            emitTextSplittingParagraphs("@\(trimmed)", style: next)
                        }
                    case .smiley(let code):
                        stripLeadingNewlinesAfterBlock = false
                        inlineSegments.append(.smiley(BBCodeSmileyRun(rawCode: code, link: style.link)))
                    case .image(let source, let width, let height, let link):
                        emitImageBlock(
                            source: source,
                            width: width,
                            height: height,
                            link: link,
                            inheritedStyle: style,
                            maskIndex: nil
                        )
                    case .section(let layout, let children):
                        let childBlocks = compileBlocks(children, inherited: style, allowPlugins: allowPlugins)
                        if !childBlocks.isEmpty {
                            flushInline(stripTrailingNewlineBeforeBlock: true)
                            blocks.append(.section(layout, childBlocks))
                            stripLeadingNewlinesAfterBlock = true
                        }
                    case .unknown(_, _, let children, _):
                        let opening = node.openingLiteral
                        if !opening.isEmpty {
                            emitTextSplittingParagraphs(opening, style: style)
                        }
                        emit(children, style: style)
                        let closing = node.closingLiteral
                        if !closing.isEmpty {
                            emitTextSplittingParagraphs(closing, style: style)
                        }
                    }
                }
            }

            func isNewlineCluster(_ ch: Character) -> Bool {
                ch == "\n" || ch == "\r\n" || ch == "\r"
            }

            func emitTextSplittingParagraphs(_ raw: String, style: BBCodeInlineStyle) {
                guard !raw.isEmpty else { return }
                var source = raw
                if stripLeadingNewlinesAfterBlock {
                    while let first = source.first, isNewlineCluster(first) {
                        source.removeFirst()
                    }
                    if source.isEmpty {
                        return
                    }
                    stripLeadingNewlinesAfterBlock = false
                }
                let characters = Array(source)
                var buffer = ""
                var index = 0

                while index < characters.count {
                    if isNewlineCluster(characters[index]) {
                        var newlineCount = 0
                        while index < characters.count, isNewlineCluster(characters[index]) {
                            newlineCount += 1
                            index += 1
                        }
                        if newlineCount >= 2 {
                            if !buffer.isEmpty {
                                inlineSegments.append(.text(BBCodeTextRun(text: buffer, style: style)))
                                buffer.removeAll(keepingCapacity: true)
                            }
                            flushInline()
                        } else {
                            buffer.append("\n")
                        }
                    } else {
                        buffer.append(characters[index])
                        index += 1
                    }
                }

                if !buffer.isEmpty {
                    inlineSegments.append(.text(BBCodeTextRun(text: buffer, style: style)))
                }
            }

            func trimTrailingSingleNewline(_ segments: inout [BBCodeInlineSegment]) {
                switch segments.last {
                case .text(let lastRun):
                    var text = lastRun.text
                    guard let last = text.last, isNewlineCluster(last) else { return }
                    text.removeLast()
                    if text.isEmpty {
                        segments.removeLast()
                    } else {
                        segments[segments.count - 1] = .text(BBCodeTextRun(text: text, style: lastRun.style))
                    }
                case .mask(let maskRun):
                    var items = maskRun.items
                    guard case .text(let lastRun) = items.last else { return }
                    var text = lastRun.text
                    guard let last = text.last, isNewlineCluster(last) else { return }
                    text.removeLast()
                    if text.isEmpty {
                        items.removeLast()
                    } else {
                        items[items.count - 1] = .text(BBCodeTextRun(text: text, style: lastRun.style))
                    }
                    if items.isEmpty {
                        segments.removeLast()
                    } else {
                        segments[segments.count - 1] = .mask(BBCodeMaskRun(maskIndex: maskRun.maskIndex, items: items))
                    }
                default:
                    return
                }
            }

            func emitImageBlock(
                source: String?,
                width: Double?,
                height: Double?,
                link: String?,
                inheritedStyle: BBCodeInlineStyle,
                maskIndex: Int?
            ) {
                guard let source else { return }
                let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return }
                flushInline(stripTrailingNewlineBeforeBlock: true)
                let validW = width.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
                let validH = height.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
                let resolvedLink: URL? = if let explicit = validatedHTTPURL(link) {
                    explicit
                } else if case .url(let inheritedURL) = inheritedStyle.link {
                    inheritedURL
                } else {
                    nil
                }
                let galleryIndex: Int? = resolvedLink == nil ? galleryImageItems.count : nil
                let imageItem = BBCodeImageItem(
                    rawSource: trimmed,
                    declaredWidth: validW,
                    declaredHeight: validH,
                    linkURL: resolvedLink,
                    galleryIndex: galleryIndex,
                    maskIndex: maskIndex
                )
                if resolvedLink == nil {
                    galleryImageItems.append(imageItem)
                }
                blocks.append(.image(imageItem))
                stripLeadingNewlinesAfterBlock = true
            }

            func appendMaskItemsSplittingParagraphs(_ items: [BBCodeMaskItem], maskIndex: Int) {
                var currentRunItems: [BBCodeMaskItem] = []

                func flushMaskRun() {
                    guard !currentRunItems.isEmpty else { return }
                    if hasVisibleMaskItems(currentRunItems) {
                        inlineSegments.append(.mask(BBCodeMaskRun(maskIndex: maskIndex, items: currentRunItems)))
                    } else if !inlineSegments.isEmpty {
                        // 仅含单换行的遮罩片段跟在同段可见正文之后时保留换行，不画出空白遮罩灰块。
                        let rawNewlines = currentRunItems.reduce(0) { sum, item in
                            guard case .text(let r) = item else { return sum }
                            return sum + r.text.reduce(0) { $0 + (isNewlineCluster($1) ? 1 : 0) }
                        }
                        if rawNewlines >= 1 {
                            inlineSegments.append(.text(BBCodeTextRun(text: "\n", style: BBCodeInlineStyle())))
                        }
                    }
                    currentRunItems.removeAll(keepingCapacity: true)
                }

                for item in items {
                    switch item {
                    case .smiley:
                        currentRunItems.append(item)
                    case .text(let run):
                        let chars = Array(run.text)
                        var buffer = ""
                        var idx = 0
                        while idx < chars.count {
                            if isNewlineCluster(chars[idx]) {
                                var nlCount = 0
                                while idx < chars.count, isNewlineCluster(chars[idx]) {
                                    nlCount += 1
                                    idx += 1
                                }
                                if nlCount >= 2 {
                                    if !buffer.isEmpty {
                                        currentRunItems.append(.text(BBCodeTextRun(text: buffer, style: run.style)))
                                        buffer.removeAll(keepingCapacity: true)
                                    }
                                    flushMaskRun()
                                    flushInline()
                                } else {
                                    buffer.append("\n")
                                }
                            } else {
                                buffer.append(chars[idx])
                                idx += 1
                            }
                        }
                        if !buffer.isEmpty {
                            currentRunItems.append(.text(BBCodeTextRun(text: buffer, style: run.style)))
                        }
                    }
                }
                flushMaskRun()
            }

            func emitMaskedWithImages(
                _ maskedChildren: [BBCodeNode],
                maskIndex: Int,
                style: BBCodeInlineStyle
            ) {
                var pendingMaskItems: [BBCodeMaskItem] = []

                func flushPendingMask(beforeImage: Bool) {
                    guard !pendingMaskItems.isEmpty else { return }
                    let wasAfterBlock = stripLeadingNewlinesAfterBlock
                    if !hasVisibleMaskItems(pendingMaskItems) {
                        if !wasAfterBlock, !beforeImage, !inlineSegments.isEmpty {
                            let nlCount = countMaskItemNewlines(pendingMaskItems)
                            if nlCount >= 2 {
                                flushInline()
                            } else if nlCount == 1 {
                                inlineSegments.append(.text(BBCodeTextRun(text: "\n", style: BBCodeInlineStyle())))
                            }
                        } else if !wasAfterBlock, beforeImage, !inlineSegments.isEmpty {
                            let nlCount = countMaskItemNewlines(pendingMaskItems)
                            if nlCount >= 1 {
                                flushInline(stripTrailingNewlineBeforeBlock: true)
                            }
                        }
                        pendingMaskItems.removeAll(keepingCapacity: true)
                        return
                    }

                    var leadingNewlines = 0
                    if wasAfterBlock {
                        _ = trimMaskBoundaryNewlines(&pendingMaskItems, fromStart: true)
                    } else if !inlineSegments.isEmpty {
                        var probe = pendingMaskItems
                        leadingNewlines = trimMaskBoundaryNewlines(&probe, fromStart: true)
                        if leadingNewlines > 0 {
                            pendingMaskItems = probe
                        }
                    }

                    if beforeImage {
                        _ = trimMaskBoundaryNewlines(&pendingMaskItems, fromStart: false)
                    }

                    if leadingNewlines >= 2 {
                        flushInline()
                    } else if leadingNewlines == 1, !inlineSegments.isEmpty {
                        inlineSegments.append(.text(BBCodeTextRun(text: "\n", style: BBCodeInlineStyle())))
                    }

                    if hasVisibleMaskItems(pendingMaskItems) {
                        stripLeadingNewlinesAfterBlock = false
                        appendMaskItemsSplittingParagraphs(pendingMaskItems, maskIndex: maskIndex)
                    }
                    pendingMaskItems.removeAll(keepingCapacity: true)
                }

                func walkMasked(_ list: [BBCodeNode], currentStyle: BBCodeInlineStyle) {
                    for node in list {
                        switch node {
                        case .text(let value):
                            if !value.isEmpty {
                                pendingMaskItems.append(.text(BBCodeTextRun(text: value, style: currentStyle)))
                            }
                        case .bold(let c):
                            var next = currentStyle
                            next.isBold = true
                            walkMasked(c, currentStyle: next)
                        case .italic(let c):
                            var next = currentStyle
                            next.isItalic = true
                            walkMasked(c, currentStyle: next)
                        case .underline(let c):
                            var next = currentStyle
                            next.isUnderline = true
                            walkMasked(c, currentStyle: next)
                        case .strike(let c):
                            var next = currentStyle
                            next.isStrikethrough = true
                            walkMasked(c, currentStyle: next)
                        case .size(let rawSize, let c):
                            var next = currentStyle
                            next.sizeScale = BBCodeSizeScale.clampedScale(for: rawSize)
                            walkMasked(c, currentStyle: next)
                        case .color(let rawColor, let c):
                            var next = currentStyle
                            if let parsed = BBCodeColorValue.parse(rawColor) {
                                next.color = parsed
                            }
                            walkMasked(c, currentStyle: next)
                        case .mask(let c), .quote(let c), .section(_, let c):
                            walkMasked(c, currentStyle: currentStyle)
                        case .codeBlock(let text):
                            if !text.isEmpty {
                                var next = currentStyle
                                next.isMonospaced = true
                                pendingMaskItems.append(.text(BBCodeTextRun(text: text, style: next)))
                            }
                        case .listBlock(let items):
                            for (offset, item) in items.enumerated() {
                                if offset > 0 {
                                    pendingMaskItems.append(.text(BBCodeTextRun(text: "\n", style: currentStyle)))
                                }
                                walkMasked(item, currentStyle: currentStyle)
                            }
                        case .url(let rawURL, let c):
                            var next = currentStyle
                            if let validURL = validatedHTTPURL(rawURL) {
                                next.link = .url(validURL)
                                next.color = nil
                            }
                            if c.isEmpty {
                                if let rawURL, !rawURL.isEmpty {
                                    pendingMaskItems.append(.text(BBCodeTextRun(text: rawURL, style: next)))
                                }
                            } else {
                                walkMasked(c, currentStyle: next)
                            }
                        case .subjectLink(let id, let c):
                            var next = currentStyle
                            next.link = .route(.subject(id: id))
                            next.color = nil
                            if c.isEmpty {
                                pendingMaskItems.append(.text(BBCodeTextRun(text: "条目 #\(String(id))", style: next)))
                            } else {
                                walkMasked(c, currentStyle: next)
                            }
                        case .user(let username, let c):
                            let trimmed = username.trimmingCharacters(in: .whitespacesAndNewlines)
                            var next = currentStyle
                            if !trimmed.isEmpty {
                                next.link = .route(.user(userKey: trimmed))
                                next.color = nil
                            }
                            let beforeBlocks = blocks.count
                            let beforeInline = inlineSegments.count
                            let beforePending = pendingMaskItems.count
                            walkMasked(c, currentStyle: next)
                            if blocks.count == beforeBlocks,
                               inlineSegments.count == beforeInline,
                               pendingMaskItems.count == beforePending,
                               !trimmed.isEmpty {
                                pendingMaskItems.append(.text(BBCodeTextRun(text: "@\(trimmed)", style: next)))
                            }
                        case .smiley(let code):
                            pendingMaskItems.append(.smiley(BBCodeSmileyRun(rawCode: code, link: currentStyle.link)))
                        case .image(let source, let width, let height, let link):
                            if let source, !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                flushPendingMask(beforeImage: true)
                                emitImageBlock(
                                    source: source,
                                    width: width,
                                    height: height,
                                    link: link,
                                    inheritedStyle: currentStyle,
                                    maskIndex: maskIndex
                                )
                            }
                        case .unknown(_, _, let c, _):
                            let opening = node.openingLiteral
                            if !opening.isEmpty {
                                pendingMaskItems.append(.text(BBCodeTextRun(text: opening, style: currentStyle)))
                            }
                            walkMasked(c, currentStyle: currentStyle)
                            let closing = node.closingLiteral
                            if !closing.isEmpty {
                                pendingMaskItems.append(.text(BBCodeTextRun(text: closing, style: currentStyle)))
                            }
                        }
                    }
                }

                walkMasked(maskedChildren, currentStyle: style)
                flushPendingMask(beforeImage: false)
            }

            emit(nodes, style: inherited)
            flushInline(stripTrailingNewlineBeforeBlock: true)
            return blocks
        }

        private func collectInlineMaskItems(
            _ nodes: [BBCodeNode],
            style: BBCodeInlineStyle,
            into output: inout [BBCodeMaskItem]
        ) {
            for node in nodes {
                switch node {
                case .text(let value):
                    if !value.isEmpty {
                        output.append(.text(BBCodeTextRun(text: value, style: style)))
                    }
                case .bold(let children):
                    var next = style
                    next.isBold = true
                    collectInlineMaskItems(children, style: next, into: &output)
                case .italic(let children):
                    var next = style
                    next.isItalic = true
                    collectInlineMaskItems(children, style: next, into: &output)
                case .underline(let children):
                    var next = style
                    next.isUnderline = true
                    collectInlineMaskItems(children, style: next, into: &output)
                case .strike(let children):
                    var next = style
                    next.isStrikethrough = true
                    collectInlineMaskItems(children, style: next, into: &output)
                case .size(let rawSize, let children):
                    var next = style
                    next.sizeScale = BBCodeSizeScale.clampedScale(for: rawSize)
                    collectInlineMaskItems(children, style: next, into: &output)
                case .color(let rawColor, let children):
                    var next = style
                    if let parsed = BBCodeColorValue.parse(rawColor) {
                        next.color = parsed
                    }
                    collectInlineMaskItems(children, style: next, into: &output)
                case .mask(let children), .quote(let children), .section(_, let children):
                    collectInlineMaskItems(children, style: style, into: &output)
                case .codeBlock(let text):
                    if !text.isEmpty {
                        var next = style
                        next.isMonospaced = true
                        output.append(.text(BBCodeTextRun(text: text, style: next)))
                    }
                case .listBlock(let items):
                    for (offset, item) in items.enumerated() {
                        if offset > 0 {
                            output.append(.text(BBCodeTextRun(text: "\n", style: style)))
                        }
                        collectInlineMaskItems(item, style: style, into: &output)
                    }
                case .url(let rawURL, let children):
                    var next = style
                    if let validURL = validatedHTTPURL(rawURL) {
                        next.link = .url(validURL)
                        next.color = nil
                    }
                    if children.isEmpty {
                        if let rawURL, !rawURL.isEmpty {
                            output.append(.text(BBCodeTextRun(text: rawURL, style: next)))
                        }
                    } else {
                        collectInlineMaskItems(children, style: next, into: &output)
                    }
                case .subjectLink(let id, let children):
                    var next = style
                    next.link = .route(.subject(id: id))
                    next.color = nil
                    if children.isEmpty {
                        output.append(.text(BBCodeTextRun(text: "条目 #\(String(id))", style: next)))
                    } else {
                        collectInlineMaskItems(children, style: next, into: &output)
                    }
                case .user(let username, let children):
                    let trimmed = username.trimmingCharacters(in: .whitespacesAndNewlines)
                    var next = style
                    if !trimmed.isEmpty {
                        next.link = .route(.user(userKey: trimmed))
                        next.color = nil
                    }
                    let beforeCount = output.count
                    collectInlineMaskItems(children, style: next, into: &output)
                    if output.count == beforeCount, !trimmed.isEmpty {
                        output.append(.text(BBCodeTextRun(text: "@\(trimmed)", style: next)))
                    }
                case .smiley(let code):
                    output.append(.smiley(BBCodeSmileyRun(rawCode: code, link: style.link)))
                case .image:
                    break
                case .unknown(_, _, let children, _):
                    let opening = node.openingLiteral
                    if !opening.isEmpty {
                        output.append(.text(BBCodeTextRun(text: opening, style: style)))
                    }
                    collectInlineMaskItems(children, style: style, into: &output)
                    let closing = node.closingLiteral
                    if !closing.isEmpty {
                        output.append(.text(BBCodeTextRun(text: closing, style: style)))
                    }
                }
            }
        }

        private func validatedHTTPURL(_ raw: String?) -> URL? {
            guard let raw else { return nil }
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let url = URL(string: trimmed),
                  let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https" else {
                return nil
            }
            return url
        }

        private func isSpacesOnly(_ segments: [BBCodeInlineSegment]) -> Bool {
            segments.allSatisfy { segment in
                guard case .text(let run) = segment else { return false }
                return run.text.allSatisfy { isIgnorableInlineSpace($0) || isAnyNewline($0) }
            }
        }

        private func isIgnorableInlineSpace(_ ch: Character) -> Bool {
            ch == " " || ch == "\t" || ch == "\u{00A0}"
        }

        private func isAnyNewline(_ ch: Character) -> Bool {
            ch == "\n" || ch == "\r\n" || ch == "\r"
        }

        private func containsValidImage(_ nodes: [BBCodeNode]) -> Bool {
            nodes.contains(where: containsValidImage(_:))
        }

        private func containsValidImage(_ node: BBCodeNode) -> Bool {
            switch node {
            case .image(let source, _, _, _):
                guard let source else { return false }
                return !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            case .bold(let children),
                 .italic(let children),
                 .underline(let children),
                 .strike(let children),
                 .size(_, let children),
                 .color(_, let children),
                 .mask(let children),
                 .quote(let children),
                 .section(_, let children),
                 .url(_, let children),
                 .subjectLink(_, let children),
                 .user(_, let children),
                 .unknown(_, _, let children, _):
                return containsValidImage(children)
            case .listBlock(let items):
                return items.contains { containsValidImage($0) }
            case .text, .smiley, .codeBlock:
                return false
            }
        }

        private func hasVisibleMaskItems(_ items: [BBCodeMaskItem]) -> Bool {
            items.contains { item in
                switch item {
                case .smiley:
                    return true
                case .text(let run):
                    return run.text.contains { !isIgnorableInlineSpace($0) && !isAnyNewline($0) }
                }
            }
        }

        private func countMaskItemNewlines(_ items: [BBCodeMaskItem]) -> Int {
            items.reduce(0) { sum, item in
                guard case .text(let run) = item else { return sum }
                return sum + run.text.reduce(0) { $0 + (isAnyNewline($1) ? 1 : 0) }
            }
        }

        @discardableResult
        private func trimMaskBoundaryNewlines(_ items: inout [BBCodeMaskItem], fromStart: Bool) -> Int {
            var totalNewlines = 0
            while !items.isEmpty {
                let targetIndex = fromStart ? 0 : (items.count - 1)
                guard case .text(let run) = items[targetIndex] else { break }
                let (trimmed, removedNewlines, consumedAll) = trimBoundaryNewlinesInString(
                    run.text,
                    fromStart: fromStart
                )
                totalNewlines += removedNewlines
                if trimmed.isEmpty {
                    items.remove(at: targetIndex)
                } else {
                    items[targetIndex] = .text(BBCodeTextRun(text: trimmed, style: run.style))
                }
                if !consumedAll {
                    break
                }
            }
            return totalNewlines
        }

        private func trimBoundaryNewlinesInString(
            _ text: String,
            fromStart: Bool
        ) -> (remaining: String, newlines: Int, consumedAll: Bool) {
            let chars = Array(text)
            if fromStart {
                var cursor = 0
                var count = 0
                while cursor < chars.count {
                    var scan = cursor
                    while scan < chars.count, isIgnorableInlineSpace(chars[scan]) {
                        scan += 1
                    }
                    guard scan < chars.count, isAnyNewline(chars[scan]) else { break }
                    count += 1
                    cursor = scan + 1
                }
                if cursor >= chars.count {
                    return ("", count, true)
                }
                return (String(chars[cursor...]), count, false)
            } else {
                var end = chars.count
                var count = 0
                while end > 0 {
                    var scan = end
                    while scan > 0, isIgnorableInlineSpace(chars[scan - 1]) {
                        scan -= 1
                    }
                    guard scan > 0, isAnyNewline(chars[scan - 1]) else { break }
                    count += 1
                    end = scan - 1
                }
                if end <= 0 {
                    return ("", count, true)
                }
                return (String(chars[..<end]), count, false)
            }
        }
    }
}

// MARK: - 整行与完整首图折叠投影

/// BBCode 折叠策略：按整行视觉行数与完整图片数量裁剪，绝不使用固定像素高度腰斩文字或裁半张图。
public struct BBCodeCollapsePolicy: Sendable, Equatable, Hashable {
    public let maxLines: Int
    public let maxImages: Int
    public let imageLineCost: Int
    public let richBlockLineCost: Int

    public nonisolated init(
        maxLines: Int = CommentFloorMetrics.collapsedBodyLineLimit,
        maxImages: Int = CommentFloorMetrics.collapsedBodyMaxImages,
        imageLineCost: Int = CommentFloorMetrics.collapsedImageLineCost,
        richBlockLineCost: Int = CommentFloorMetrics.collapsedRichBlockLineCost
    ) {
        self.maxLines = max(1, maxLines)
        self.maxImages = max(0, maxImages)
        self.imageLineCost = max(1, imageLineCost)
        self.richBlockLineCost = max(1, richBlockLineCost)
    }

    /// 评论楼层默认折叠策略：最多 6 整行文本、最多完整展示首张图片，后续图片隐藏至「展开全文」。
    public nonisolated static let commentFloor = BBCodeCollapsePolicy()
}

/// BBCode 折叠投影摘要（供「展开全文 / 收起」及隐藏图片计数提示共享）。
public struct BBCodeCollapseSummary: Sendable, Equatable, Hashable {
    public let isTruncated: Bool
    public let visibleImageCount: Int
    public let hiddenImageCount: Int

    public nonisolated init(
        isTruncated: Bool = false,
        visibleImageCount: Int = 0,
        hiddenImageCount: Int = 0
    ) {
        self.isTruncated = isTruncated
        self.visibleImageCount = max(0, visibleImageCount)
        self.hiddenImageCount = max(0, hiddenImageCount)
    }

    public nonisolated static let expanded = BBCodeCollapseSummary()
}

/// 经折叠策略投影后的可渲染块树：段落与代码块携带整行上限 `maxLines`，图片与插件块始终保持完整不被截断。
public indirect enum BBCodeProjectedBlock: Sendable, Equatable, Hashable {
    case paragraph([BBCodeInlineSegment], maxLines: Int?)
    case quote([BBCodeProjectedBlock])
    case codeBlock(String, maxLines: Int?)
    case list([[BBCodeProjectedBlock]])
    case image(BBCodeImageItem)
    case section(BBCodeSectionLayout, [BBCodeProjectedBlock])
    case plugin(BBCodePluginBlock)

    public var isRichBlock: Bool {
        switch self {
        case .paragraph:
            false
        case .quote, .codeBlock, .list, .image, .section, .plugin:
            true
        }
    }

    internal var leadingMaskIndex: Int? {
        switch self {
        case .paragraph(let segments, _):
            segments.first?.maskIndex
        case .image(let item):
            item.maskIndex
        case .section(_, let children):
            children.first?.leadingMaskIndex
        case .quote, .codeBlock, .list, .plugin:
            nil
        }
    }

    internal var trailingMaskIndex: Int? {
        switch self {
        case .paragraph(let segments, _):
            segments.last?.maskIndex
        case .image(let item):
            item.maskIndex
        case .section(_, let children):
            children.last?.trailingMaskIndex
        case .quote, .codeBlock, .list, .plugin:
            nil
        }
    }

    public static func uncollapsed(_ block: BBCodeRenderBlock) -> BBCodeProjectedBlock {
        switch block {
        case .paragraph(let segments):
            .paragraph(segments, maxLines: nil)
        case .quote(let children):
            .quote(children.map(uncollapsed))
        case .codeBlock(let code):
            .codeBlock(code, maxLines: nil)
        case .list(let items):
            .list(items.map { $0.map(uncollapsed) })
        case .image(let item):
            .image(item)
        case .section(let layout, let children):
            .section(layout, children.map(uncollapsed))
        case .plugin(let plugin):
            .plugin(plugin)
        }
    }
}

/// BBCode 折叠投影结果：包含折叠态块树与是否截断/图片隐藏摘要。
public struct BBCodeCollapsedProjection: Sendable, Equatable, Hashable {
    public let blocks: [BBCodeProjectedBlock]
    public let summary: BBCodeCollapseSummary

    public init(blocks: [BBCodeProjectedBlock], summary: BBCodeCollapseSummary) {
        self.blocks = blocks
        self.summary = summary
    }
}

/// 基于 AST 与 CoreText 视觉行度量的 BBCode 折叠投影器：
/// - 文本段落与代码块按整行预算截断（配合原生 `.lineLimit(...)` 与行内表情整行裁剪），杜绝半行裁切；
/// - 图片块在折叠态至多完整保留前 `policy.maxImages` 张（默认 1 张），后续图片全部收拢并计入 `hiddenImageCount`；
/// - 社区插件块按不可拆分富媒体块预算处理，不出现半截卡片。
public enum BBCodeCollapseProjector {
    private struct BudgetState {
        var remainingLines: Int
        var remainingImages: Int
        var visibleImageCount: Int = 0
        var hiddenImageCount: Int = 0
        var isTruncated: Bool = false
        var stopped: Bool = false
    }

    public static func project(
        document: BBCodeRenderDocument,
        policy: BBCodeCollapsePolicy,
        maxWidth: CGFloat,
        textSize: ReadingTextSize = .standard,
        readingRole: ChogumiReadingRole = .comment,
        fontContext: Font.Context,
        isRenderableSmiley: (BBCodeSmileyRun) -> Bool = { $0.normalizedCode != nil }
    ) -> BBCodeCollapsedProjection {
        var budget = BudgetState(
            remainingLines: policy.maxLines,
            remainingImages: policy.maxImages
        )
        let projectedBlocks = projectBlocks(
            document.blocks,
            policy: policy,
            maxWidth: maxWidth,
            textSize: textSize,
            readingRole: readingRole,
            fontContext: fontContext,
            isRenderableSmiley: isRenderableSmiley,
            budget: &budget
        )
        return BBCodeCollapsedProjection(
            blocks: projectedBlocks,
            summary: BBCodeCollapseSummary(
                isTruncated: budget.isTruncated,
                visibleImageCount: budget.visibleImageCount,
                hiddenImageCount: budget.hiddenImageCount
            )
        )
    }

    private static func projectBlocks(
        _ blocks: [BBCodeRenderBlock],
        policy: BBCodeCollapsePolicy,
        maxWidth: CGFloat,
        textSize: ReadingTextSize,
        readingRole: ChogumiReadingRole,
        fontContext: Font.Context,
        isRenderableSmiley: (BBCodeSmileyRun) -> Bool,
        budget: inout BudgetState
    ) -> [BBCodeProjectedBlock] {
        var result: [BBCodeProjectedBlock] = []

        for block in blocks {
            if budget.stopped {
                budget.isTruncated = true
                budget.hiddenImageCount += countImages(in: block)
                continue
            }

            switch block {
            case .paragraph(let segments):
                guard budget.remainingLines > 0 else {
                    budget.stopped = true
                    budget.isTruncated = true
                    continue
                }
                let tracking = ChogumiReadingMetrics.bodyTracking(for: readingRole)
                let isUnmeasuredWidth = maxWidth.isFinite && maxWidth <= 0
                let effectiveInlineWidth = BBCodeInlineLineBreaker.effectiveInlineMaxWidth(maxWidth)
                let lineCount = BBCodeInlineLineBreaker.visualLineCount(
                    segments: segments,
                    maxWidth: effectiveInlineWidth,
                    textSize: textSize,
                    tracking: tracking,
                    fontContext: fontContext,
                    isRenderableSmiley: isRenderableSmiley
                )
                let safeLines = max(1, lineCount)
                if safeLines > budget.remainingLines {
                    result.append(.paragraph(segments, maxLines: budget.remainingLines))
                    budget.remainingLines = 0
                    budget.isTruncated = true
                    budget.stopped = true
                } else {
                    // 容器宽度尚未测得的首帧施加剩余行数上限，避免长段落在首帧展开全高再收折。
                    let cap: Int? = isUnmeasuredWidth ? budget.remainingLines : nil
                    result.append(.paragraph(segments, maxLines: cap))
                    budget.remainingLines -= safeLines
                }

            case .image(let item):
                if budget.remainingLines > 0, budget.remainingImages > 0 {
                    result.append(.image(item))
                    budget.remainingImages -= 1
                    budget.visibleImageCount += 1
                    budget.remainingLines = max(0, budget.remainingLines - policy.imageLineCost)
                } else {
                    budget.stopped = true
                    budget.isTruncated = true
                    budget.hiddenImageCount += 1
                }

            case .codeBlock(let code):
                guard budget.remainingLines > 0 else {
                    budget.stopped = true
                    budget.isTruncated = true
                    continue
                }
                let normalized = code
                    .replacingOccurrences(of: "\r\n", with: "\n")
                    .replacingOccurrences(of: "\r", with: "\n")
                let codeLines = normalized.split(separator: "\n", omittingEmptySubsequences: false)
                let lineCount = max(1, codeLines.count)
                if lineCount > budget.remainingLines {
                    let sliced = codeLines.prefix(budget.remainingLines).joined(separator: "\n")
                    result.append(.codeBlock(sliced, maxLines: budget.remainingLines))
                    budget.remainingLines = 0
                    budget.isTruncated = true
                    budget.stopped = true
                } else {
                    result.append(.codeBlock(code, maxLines: nil))
                    budget.remainingLines -= lineCount
                }

            case .quote(let children):
                guard budget.remainingLines > 0 else {
                    budget.stopped = true
                    budget.isTruncated = true
                    budget.hiddenImageCount += countImages(in: children)
                    continue
                }
                let inset = ChogumiReadingMetrics.quoteHorizontalPadding * 2
                    + ChogumiReadingMetrics.quoteBarWidth
                    + ChogumiReadingMetrics.quoteBarGap
                let innerWidth = insetWidth(maxWidth, by: inset)
                let projectedChildren = projectBlocks(
                    children,
                    policy: policy,
                    maxWidth: innerWidth,
                    textSize: textSize,
                    readingRole: .compact,
                    fontContext: fontContext,
                    isRenderableSmiley: isRenderableSmiley,
                    budget: &budget
                )
                if !projectedChildren.isEmpty {
                    result.append(.quote(projectedChildren))
                }

            case .section(let layout, let children):
                guard budget.remainingLines > 0 else {
                    budget.stopped = true
                    budget.isTruncated = true
                    budget.hiddenImageCount += countImages(in: children)
                    continue
                }
                let innerWidth = layout == .indent
                    ? insetWidth(maxWidth, by: ChogumiReadingMetrics.indentWidth)
                    : maxWidth
                let projectedChildren = projectBlocks(
                    children,
                    policy: policy,
                    maxWidth: innerWidth,
                    textSize: textSize,
                    readingRole: readingRole,
                    fontContext: fontContext,
                    isRenderableSmiley: isRenderableSmiley,
                    budget: &budget
                )
                if !projectedChildren.isEmpty {
                    result.append(.section(layout, projectedChildren))
                }

            case .list(let items):
                guard budget.remainingLines > 0 else {
                    budget.stopped = true
                    budget.isTruncated = true
                    for itemBlocks in items {
                        budget.hiddenImageCount += countImages(in: itemBlocks)
                    }
                    continue
                }
                let inset = ChogumiReadingMetrics.listLeadingPadding
                    + 3
                    + ChogumiReadingMetrics.listBulletGap
                let innerWidth = insetWidth(maxWidth, by: inset)
                var projectedItems: [[BBCodeProjectedBlock]] = []
                for itemBlocks in items {
                    if budget.stopped || budget.remainingLines <= 0 {
                        budget.stopped = true
                        budget.isTruncated = true
                        budget.hiddenImageCount += countImages(in: itemBlocks)
                        continue
                    }
                    let projectedItem = projectBlocks(
                        itemBlocks,
                        policy: policy,
                        maxWidth: innerWidth,
                        textSize: textSize,
                        readingRole: readingRole,
                        fontContext: fontContext,
                        isRenderableSmiley: isRenderableSmiley,
                        budget: &budget
                    )
                    if !projectedItem.isEmpty {
                        projectedItems.append(projectedItem)
                    }
                }
                if !projectedItems.isEmpty {
                    result.append(.list(projectedItems))
                }

            case .plugin(let pluginBlock):
                guard budget.remainingLines > 0 else {
                    budget.stopped = true
                    budget.isTruncated = true
                    continue
                }
                result.append(.plugin(pluginBlock))
                budget.remainingLines = max(0, budget.remainingLines - policy.richBlockLineCost)
            }
        }

        return result
    }

    private static func insetWidth(_ maxWidth: CGFloat, by inset: CGFloat) -> CGFloat {
        guard maxWidth.isFinite, maxWidth > 0 else { return maxWidth }
        return max(1, maxWidth - inset)
    }

    private static func countImages(in blocks: [BBCodeRenderBlock]) -> Int {
        blocks.reduce(0) { $0 + countImages(in: $1) }
    }

    private static func countImages(in block: BBCodeRenderBlock) -> Int {
        switch block {
        case .image:
            1
        case .quote(let children), .section(_, let children):
            countImages(in: children)
        case .list(let items):
            items.reduce(0) { $0 + countImages(in: $1) }
        case .paragraph, .codeBlock, .plugin:
            0
        }
    }
}

// MARK: - 内部链接编码与表情尺寸工具

internal enum BBCodeLinkAction: Equatable, Sendable {
    case toggleMask(Int)
    case route(InAppRoute)
    case externalURL(URL)

    private static let maskScheme = "chogumi-bbcode-mask"
    private static let routeScheme = "chogumi-bbcode-route"

    static func maskToggleURL(maskIndex: Int) -> URL? {
        var components = URLComponents()
        components.scheme = maskScheme
        components.host = "toggle"
        components.path = "/\(maskIndex)"
        return components.url
    }

    static func url(for target: BBCodeLinkTarget) -> URL? {
        switch target {
        case .url(let url):
            return url
        case .route(let route):
            switch route {
            case .subject(let id):
                var components = URLComponents()
                components.scheme = routeScheme
                components.host = "subject"
                components.path = "/\(id)"
                return components.url
            case .user(let userKey):
                var components = URLComponents()
                components.scheme = routeScheme
                components.host = "user"
                components.queryItems = [URLQueryItem(name: "key", value: userKey)]
                return components.url
            default:
                return nil
            }
        }
    }

    static func decode(_ url: URL) -> BBCodeLinkAction? {
        guard let scheme = url.scheme?.lowercased() else { return nil }
        if scheme == maskScheme {
            let trimmed = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            guard url.host == "toggle", let index = Int(trimmed), index >= 0 else { return nil }
            return .toggleMask(index)
        }
        if scheme == routeScheme {
            if url.host == "subject" {
                let trimmed = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                guard let id = Int(trimmed), id > 0 else { return nil }
                return .route(.subject(id: id))
            }
            if url.host == "user",
               let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
               let key = components.queryItems?.first(where: { $0.name == "key" })?.value,
               !key.isEmpty {
                return .route(.user(userKey: key))
            }
            return nil
        }
        if scheme == "http" || scheme == "https" {
            return .externalURL(url)
        }
        return nil
    }
}

internal enum BBCodeSmileyMetrics {
    static let smallScaleMultiplier: CGFloat = 1.45
    static let largeScaleMultiplier: CGFloat = 3.0

    static func size(
        for scale: SmileyCatalog.Scale,
        widthRatio: Double,
        baseFontSize: CGFloat
    ) -> CGSize {
        let clampedBase = max(12, baseFontSize)
        let height = clampedBase * (scale == .large ? largeScaleMultiplier : smallScaleMultiplier)
        let safeRatio = widthRatio.isFinite && widthRatio > 1.0 ? CGFloat(widthRatio) : 1.0
        return CGSize(width: height * safeRatio, height: height)
    }
}

internal enum BBCodeMaskMetrics {
    /// 行内连续 `[mask]` 片段首尾外侧连续圆角半径（内部相邻片段 0pt 直通融合，无圆角凹陷或间距）。
    nonisolated static let inlineCornerRadius: CGFloat = 2
    /// 同一 `[mask]` 内被块级 `[img]` / `[photo]` 切分的相邻片段之间的紧凑纵向衔接间距（4pt 网格，隐藏与揭示恒等）。
    nonisolated static let intraMaskBlockSpacing: CGFloat = ChogumiSpacing.xxs
}

// MARK: - SwiftUI 渲染组件

/// 统一 BBCode 富文本渲染视图：
/// - 解析唯一走 `BBCodeParser`，所有图片与表情经环境 `chogumiMediaURLResolver` 与 `CachedAsyncImage` 加载；
/// - 剧透揭示与图片宽高比状态可提升至列表之上，避免滚出重建丢失状态或引发高度跳动；
/// - 行内 `[mask]` 随正文逐字自然折行且保持原始行高，绝不外扩至 44pt 触控热区；
/// - 可选按 `BBCodeCollapsePolicy` 以整行与完整首图投影折叠，杜绝固定像素高度裁切。
public struct BBCodeView: View {
    private let ast: BBCodeAst
    let contentKey: String
    private let textSize: ReadingTextSize
    private let readingRole: ChogumiReadingRole
    private let revealSpoilers: Bool
    private let foregroundColor: Color?
    private let linkColor: Color?
    private let expandsToFullWidth: Bool
    private let collapsePolicy: BBCodeCollapsePolicy?
    private let isExpanded: Bool
    private let measuredWidth: CGFloat?
    private let explicitMaskStore: BBCodeMaskRevealStore?
    private let explicitAspectCache: BBCodeImageAspectRatioCache?
    private let explicitBlockPlugin: AnyBBCodeBlockPlugin?
    private let onRoute: (@MainActor @Sendable (InAppRoute) -> Void)?
    private let onResolveURLRoute: (@MainActor @Sendable (URL) -> InAppRoute?)?
    private let onOpenExternalURL: (@MainActor @Sendable (URL) -> Void)?
    private let onImageTap: (@MainActor @Sendable (URL) -> Void)?

    public init(
        source: String,
        contentKey: String? = nil,
        textSize: ReadingTextSize = .standard,
        readingRole: ChogumiReadingRole = .comment,
        revealSpoilers: Bool = false,
        foregroundColor: Color? = nil,
        linkColor: Color? = nil,
        expandsToFullWidth: Bool = true,
        collapsePolicy: BBCodeCollapsePolicy? = nil,
        isExpanded: Bool = true,
        measuredWidth: CGFloat? = nil,
        maskStore: BBCodeMaskRevealStore? = nil,
        imageAspectCache: BBCodeImageAspectRatioCache? = nil,
        blockPlugin: AnyBBCodeBlockPlugin? = nil,
        onRoute: (@MainActor @Sendable (InAppRoute) -> Void)? = nil,
        onResolveURLRoute: (@MainActor @Sendable (URL) -> InAppRoute?)? = nil,
        onOpenExternalURL: (@MainActor @Sendable (URL) -> Void)? = nil,
        onImageTap: (@MainActor @Sendable (URL) -> Void)? = nil
    ) {
        self.ast = BBCodeParser.parse(source)
        self.contentKey = BBCodeMaskRevealStore.resolvedContentKey(explicitKey: contentKey, source: source)
        self.textSize = textSize
        self.readingRole = readingRole
        self.revealSpoilers = revealSpoilers
        self.foregroundColor = foregroundColor
        self.linkColor = linkColor
        self.expandsToFullWidth = expandsToFullWidth
        self.collapsePolicy = collapsePolicy
        self.isExpanded = isExpanded
        self.measuredWidth = measuredWidth
        self.explicitMaskStore = maskStore
        self.explicitAspectCache = imageAspectCache
        self.explicitBlockPlugin = blockPlugin
        self.onRoute = onRoute
        self.onResolveURLRoute = onResolveURLRoute
        self.onOpenExternalURL = onOpenExternalURL
        self.onImageTap = onImageTap
    }

    public init(
        ast: BBCodeAst,
        contentKey: String? = nil,
        textSize: ReadingTextSize = .standard,
        readingRole: ChogumiReadingRole = .comment,
        revealSpoilers: Bool = false,
        foregroundColor: Color? = nil,
        linkColor: Color? = nil,
        expandsToFullWidth: Bool = true,
        collapsePolicy: BBCodeCollapsePolicy? = nil,
        isExpanded: Bool = true,
        measuredWidth: CGFloat? = nil,
        maskStore: BBCodeMaskRevealStore? = nil,
        imageAspectCache: BBCodeImageAspectRatioCache? = nil,
        blockPlugin: AnyBBCodeBlockPlugin? = nil,
        onRoute: (@MainActor @Sendable (InAppRoute) -> Void)? = nil,
        onResolveURLRoute: (@MainActor @Sendable (URL) -> InAppRoute?)? = nil,
        onOpenExternalURL: (@MainActor @Sendable (URL) -> Void)? = nil,
        onImageTap: (@MainActor @Sendable (URL) -> Void)? = nil
    ) {
        self.ast = ast
        self.contentKey = BBCodeMaskRevealStore.resolvedContentKey(
            explicitKey: contentKey,
            ast: ast
        )
        self.textSize = textSize
        self.readingRole = readingRole
        self.revealSpoilers = revealSpoilers
        self.foregroundColor = foregroundColor
        self.linkColor = linkColor
        self.expandsToFullWidth = expandsToFullWidth
        self.collapsePolicy = collapsePolicy
        self.isExpanded = isExpanded
        self.measuredWidth = measuredWidth
        self.explicitMaskStore = maskStore
        self.explicitAspectCache = imageAspectCache
        self.explicitBlockPlugin = blockPlugin
        self.onRoute = onRoute
        self.onResolveURLRoute = onResolveURLRoute
        self.onOpenExternalURL = onOpenExternalURL
        self.onImageTap = onImageTap
    }

    public var body: some View {
        CollapsibleBBCodeView(
            ast: ast,
            resolvedContentKey: contentKey,
            textSize: textSize,
            readingRole: readingRole,
            revealSpoilers: revealSpoilers,
            foregroundColor: foregroundColor,
            linkColor: linkColor,
            expandsToFullWidth: expandsToFullWidth,
            collapsePolicy: collapsePolicy,
            isExpanded: isExpanded,
            measuredWidth: measuredWidth,
            maskStore: explicitMaskStore,
            imageAspectCache: explicitAspectCache,
            blockPlugin: explicitBlockPlugin,
            onRoute: onRoute,
            onResolveURLRoute: onResolveURLRoute,
            onOpenExternalURL: onOpenExternalURL,
            onImageTap: onImageTap
        ) { _ in
            EmptyView()
        }
    }
}

/// 支持按整行与完整首图折叠的 BBCode 视图容器：
/// 折叠投影与底部展开/收起触发器在同一渲染轮次共享唯一 `BBCodeCollapsedProjection`，避免列表复用产生陈旧折叠状态。
public struct CollapsibleBBCodeView<Footer: View>: View {
    private let ast: BBCodeAst
    let contentKey: String
    private let textSize: ReadingTextSize
    private let readingRole: ChogumiReadingRole
    private let revealSpoilers: Bool
    private let foregroundColor: Color?
    private let linkColor: Color?
    private let expandsToFullWidth: Bool
    private let collapsePolicy: BBCodeCollapsePolicy?
    private let isExpanded: Bool
    private let measuredWidthOverride: CGFloat?
    private let explicitMaskStore: BBCodeMaskRevealStore?
    private let explicitAspectCache: BBCodeImageAspectRatioCache?
    private let explicitBlockPlugin: AnyBBCodeBlockPlugin?
    private let onRoute: (@MainActor @Sendable (InAppRoute) -> Void)?
    private let onResolveURLRoute: (@MainActor @Sendable (URL) -> InAppRoute?)?
    private let onOpenExternalURL: (@MainActor @Sendable (URL) -> Void)?
    private let onImageTap: (@MainActor @Sendable (URL) -> Void)?
    private let footer: (BBCodeCollapseSummary) -> Footer

    @Environment(\.chogumiBBCodeMaskStore) private var envMaskStore
    @Environment(\.chogumiBBCodeImageAspectCache) private var envAspectCache
    @Environment(\.chogumiBBCodeBlockPlugin) private var envBlockPlugin
    @Environment(\.chogumiMediaURLResolver) private var mediaURLResolver
    @Environment(\.chogumiRouteHandler) private var envRouteHandler
    @Environment(\.chogumiImageViewer) private var envImageViewer
    @Environment(\.fontResolutionContext) private var fontResolutionContext
    @Environment(\.openURL) private var parentOpenURL

    @State private var fallbackMaskStore = BBCodeMaskRevealStore()
    @State private var fallbackAspectCache = BBCodeImageAspectRatioCache()
    @State private var measuredWidth: CGFloat = 0

    public init(
        source: String,
        contentKey: String? = nil,
        textSize: ReadingTextSize = .standard,
        readingRole: ChogumiReadingRole = .comment,
        revealSpoilers: Bool = false,
        foregroundColor: Color? = nil,
        linkColor: Color? = nil,
        expandsToFullWidth: Bool = true,
        collapsePolicy: BBCodeCollapsePolicy? = nil,
        isExpanded: Bool = true,
        measuredWidth: CGFloat? = nil,
        maskStore: BBCodeMaskRevealStore? = nil,
        imageAspectCache: BBCodeImageAspectRatioCache? = nil,
        blockPlugin: AnyBBCodeBlockPlugin? = nil,
        onRoute: (@MainActor @Sendable (InAppRoute) -> Void)? = nil,
        onResolveURLRoute: (@MainActor @Sendable (URL) -> InAppRoute?)? = nil,
        onOpenExternalURL: (@MainActor @Sendable (URL) -> Void)? = nil,
        onImageTap: (@MainActor @Sendable (URL) -> Void)? = nil,
        @ViewBuilder footer: @escaping (BBCodeCollapseSummary) -> Footer
    ) {
        self.ast = BBCodeParser.parse(source)
        self.contentKey = BBCodeMaskRevealStore.resolvedContentKey(explicitKey: contentKey, source: source)
        self.textSize = textSize
        self.readingRole = readingRole
        self.revealSpoilers = revealSpoilers
        self.foregroundColor = foregroundColor
        self.linkColor = linkColor
        self.expandsToFullWidth = expandsToFullWidth
        self.collapsePolicy = collapsePolicy
        self.isExpanded = isExpanded
        self.measuredWidthOverride = measuredWidth
        self.explicitMaskStore = maskStore
        self.explicitAspectCache = imageAspectCache
        self.explicitBlockPlugin = blockPlugin
        self.onRoute = onRoute
        self.onResolveURLRoute = onResolveURLRoute
        self.onOpenExternalURL = onOpenExternalURL
        self.onImageTap = onImageTap
        self.footer = footer
    }

    public init(
        ast: BBCodeAst,
        contentKey: String? = nil,
        textSize: ReadingTextSize = .standard,
        readingRole: ChogumiReadingRole = .comment,
        revealSpoilers: Bool = false,
        foregroundColor: Color? = nil,
        linkColor: Color? = nil,
        expandsToFullWidth: Bool = true,
        collapsePolicy: BBCodeCollapsePolicy? = nil,
        isExpanded: Bool = true,
        measuredWidth: CGFloat? = nil,
        maskStore: BBCodeMaskRevealStore? = nil,
        imageAspectCache: BBCodeImageAspectRatioCache? = nil,
        blockPlugin: AnyBBCodeBlockPlugin? = nil,
        onRoute: (@MainActor @Sendable (InAppRoute) -> Void)? = nil,
        onResolveURLRoute: (@MainActor @Sendable (URL) -> InAppRoute?)? = nil,
        onOpenExternalURL: (@MainActor @Sendable (URL) -> Void)? = nil,
        onImageTap: (@MainActor @Sendable (URL) -> Void)? = nil,
        @ViewBuilder footer: @escaping (BBCodeCollapseSummary) -> Footer
    ) {
        self.init(
            ast: ast,
            resolvedContentKey: BBCodeMaskRevealStore.resolvedContentKey(explicitKey: contentKey, ast: ast),
            textSize: textSize,
            readingRole: readingRole,
            revealSpoilers: revealSpoilers,
            foregroundColor: foregroundColor,
            linkColor: linkColor,
            expandsToFullWidth: expandsToFullWidth,
            collapsePolicy: collapsePolicy,
            isExpanded: isExpanded,
            measuredWidth: measuredWidth,
            maskStore: maskStore,
            imageAspectCache: imageAspectCache,
            blockPlugin: blockPlugin,
            onRoute: onRoute,
            onResolveURLRoute: onResolveURLRoute,
            onOpenExternalURL: onOpenExternalURL,
            onImageTap: onImageTap,
            footer: footer
        )
    }

    fileprivate init(
        ast: BBCodeAst,
        resolvedContentKey: String,
        textSize: ReadingTextSize,
        readingRole: ChogumiReadingRole,
        revealSpoilers: Bool,
        foregroundColor: Color?,
        linkColor: Color?,
        expandsToFullWidth: Bool,
        collapsePolicy: BBCodeCollapsePolicy?,
        isExpanded: Bool,
        measuredWidth: CGFloat?,
        maskStore: BBCodeMaskRevealStore?,
        imageAspectCache: BBCodeImageAspectRatioCache?,
        blockPlugin: AnyBBCodeBlockPlugin?,
        onRoute: (@MainActor @Sendable (InAppRoute) -> Void)?,
        onResolveURLRoute: (@MainActor @Sendable (URL) -> InAppRoute?)?,
        onOpenExternalURL: (@MainActor @Sendable (URL) -> Void)?,
        onImageTap: (@MainActor @Sendable (URL) -> Void)?,
        @ViewBuilder footer: @escaping (BBCodeCollapseSummary) -> Footer
    ) {
        self.ast = ast
        self.contentKey = resolvedContentKey
        self.textSize = textSize
        self.readingRole = readingRole
        self.revealSpoilers = revealSpoilers
        self.foregroundColor = foregroundColor
        self.linkColor = linkColor
        self.expandsToFullWidth = expandsToFullWidth
        self.collapsePolicy = collapsePolicy
        self.isExpanded = isExpanded
        self.measuredWidthOverride = measuredWidth
        self.explicitMaskStore = maskStore
        self.explicitAspectCache = imageAspectCache
        self.explicitBlockPlugin = blockPlugin
        self.onRoute = onRoute
        self.onResolveURLRoute = onResolveURLRoute
        self.onOpenExternalURL = onOpenExternalURL
        self.onImageTap = onImageTap
        self.footer = footer
    }

    private var activeMaskStore: BBCodeMaskRevealStore {
        explicitMaskStore ?? envMaskStore ?? fallbackMaskStore
    }

    private var activeAspectCache: BBCodeImageAspectRatioCache {
        explicitAspectCache ?? envAspectCache ?? fallbackAspectCache
    }

    private var activeBlockPlugin: AnyBBCodeBlockPlugin? {
        explicitBlockPlugin ?? envBlockPlugin
    }

    private var effectiveContainerWidth: CGFloat? {
        if let measuredWidthOverride, measuredWidthOverride.isFinite, measuredWidthOverride > 0 {
            return measuredWidthOverride
        }
        return measuredWidth > 1 ? measuredWidth : nil
    }

    private var resolvedProjectionWidth: CGFloat {
        effectiveContainerWidth ?? 0
    }

    private func isRenderableSmiley(_ run: BBCodeSmileyRun) -> Bool {
        guard let normalized = run.normalizedCode else { return false }
        return mediaURLResolver.smileyURL(code: normalized) != nil
    }

    @MainActor
    private func updateMeasuredWidth(_ newWidth: CGFloat) {
        guard measuredWidthOverride == nil, expandsToFullWidth else { return }
        guard newWidth.isFinite, newWidth > 0, abs(newWidth - measuredWidth) > 0.5 else { return }
        var tx = Transaction()
        tx.disablesAnimations = true
        withTransaction(tx) {
            measuredWidth = newWidth
        }
    }

    public var body: some View {
        let document = BBCodeRenderDocument.build(from: ast, plugin: activeBlockPlugin)
        let projection: BBCodeCollapsedProjection? = if let collapsePolicy {
            BBCodeCollapseProjector.project(
                document: document,
                policy: collapsePolicy,
                maxWidth: resolvedProjectionWidth,
                textSize: textSize,
                readingRole: readingRole,
                fontContext: fontResolutionContext,
                isRenderableSmiley: isRenderableSmiley
            )
        } else {
            nil
        }
        let renderedBlocks: [BBCodeProjectedBlock] = if let projection, !isExpanded {
            projection.blocks
        } else {
            document.blocks.map(BBCodeProjectedBlock.uncollapsed)
        }
        let summary = projection?.summary ?? .expanded

        let blocksView = BBCodeBlocksStackView(
            blocks: renderedBlocks,
            alignment: .start,
            contentKey: contentKey,
            textSize: textSize,
            readingRole: readingRole,
            revealSpoilers: revealSpoilers,
            foregroundColor: foregroundColor,
            linkColor: linkColor,
            expandsToFullWidth: expandsToFullWidth,
            availableWidth: effectiveContainerWidth,
            maskStore: activeMaskStore,
            aspectCache: activeAspectCache,
            mediaURLResolver: mediaURLResolver,
            onHandleURL: handleLinkURL,
            onOpenImage: { item, resolvedURL in
                handleImageTap(item, resolvedURL: resolvedURL, document: document)
            }
        )

        Group {
            if collapsePolicy == nil && Footer.self == EmptyView.self {
                blocksView
            } else {
                VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                    blocksView
                    footer(summary)
                }
            }
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            updateMeasuredWidth(newWidth)
        }
        .environment(\.openURL, OpenURLAction { url in
            handleLinkURL(url)
            return .handled
        })
    }

    @MainActor
    private func handleLinkURL(_ url: URL) {
        guard let action = BBCodeLinkAction.decode(url) else { return }
        switch action {
        case .toggleMask(let maskIndex):
            activeMaskStore.toggle(contentKey: contentKey, maskIndex: maskIndex)
        case .route(let route):
            dispatchRoute(route)
        case .externalURL(let targetURL):
            if let route = onResolveURLRoute?(targetURL) {
                dispatchRoute(route)
            } else if let onOpenExternalURL {
                onOpenExternalURL(targetURL)
            } else {
                parentOpenURL(targetURL)
            }
        }
    }

    @MainActor
    private func handleImageTap(
        _ item: BBCodeImageItem,
        resolvedURL: URL?,
        document: BBCodeRenderDocument
    ) {
        if let linkURL = item.linkURL {
            handleLinkURL(linkURL)
        } else if let resolvedURL {
            if let onImageTap {
                onImageTap(resolvedURL)
            } else {
                let visibleGallery = document.visibleGalleryItems(
                    revealSpoilers: revealSpoilers,
                    revealedIndices: activeMaskStore.revealedIndices(for: contentKey)
                )
                if let request = ImageViewerRequest.bbCodeGallery(
                    items: visibleGallery,
                    tappedGalleryIndex: item.galleryIndex,
                    tappedURL: resolvedURL,
                    resolver: mediaURLResolver,
                    sourceScope: contentKey
                ) {
                    envImageViewer(request)
                }
            }
        }
    }

    @MainActor
    private func dispatchRoute(_ route: InAppRoute) {
        if let onRoute {
            onRoute(route)
        } else {
            envRouteHandler(route)
        }
    }
}

/// 富文本排版字阶唯一真源：渲染与 `CoreText` 行片段测量共用同一 `Font.TextStyle` 与 `Font.resolve(in:)`，
/// 彻底消除 `ReadingTextSize`（尤其 `.large` 对应 `.title3`）在动态字号下渲染与测量的点号偏差。
internal enum BBCodeTypography {
    static func textStyle(for textSize: ReadingTextSize) -> Font.TextStyle {
        switch textSize {
        case .small: .subheadline
        case .standard: .body
        case .large: .title3
        }
    }

    static func baseFont(for textSize: ReadingTextSize) -> Font {
        .system(textStyle(for: textSize), design: .default)
    }

    static func resolvedBasePointSize(
        for textSize: ReadingTextSize,
        in context: Font.Context
    ) -> CGFloat {
        baseFont(for: textSize).resolve(in: context).pointSize
    }

    static func renderedFont(
        for style: BBCodeInlineStyle,
        textSize: ReadingTextSize,
        basePointSize: CGFloat
    ) -> Font {
        let design: Font.Design = style.isMonospaced ? .monospaced : .default
        let weight: Font.Weight = style.isBold ? .semibold : .regular
        var font: Font
        if abs(style.sizeScale - 1.0) > 1e-6 {
            let scaledSize = max(1, basePointSize * CGFloat(style.sizeScale))
            font = .system(size: scaledSize, weight: weight, design: design)
        } else {
            font = .system(textStyle(for: textSize), design: design, weight: weight)
        }
        if style.isItalic {
            font = font.italic()
        }
        return font
    }

    static func optionalRunFont(
        for style: BBCodeInlineStyle,
        textSize: ReadingTextSize,
        basePointSize: CGFloat
    ) -> Font? {
        let needsCustomFont = style.isBold
            || style.isItalic
            || style.isMonospaced
            || abs(style.sizeScale - 1.0) > 1e-6
        guard needsCustomFont else { return nil }
        return renderedFont(for: style, textSize: textSize, basePointSize: basePointSize)
    }

    static func measurementCTFont(
        for style: BBCodeInlineStyle,
        textSize: ReadingTextSize,
        in context: Font.Context
    ) -> CTFont {
        let basePointSize = resolvedBasePointSize(for: textSize, in: context)
        return renderedFont(
            for: style,
            textSize: textSize,
            basePointSize: basePointSize
        ).resolve(in: context).ctFont
    }
}

// MARK: - 块级与行内视图渲染

private struct BBCodeBlocksStackView: View {
    let blocks: [BBCodeProjectedBlock]
    let alignment: BBCodeAlign
    let contentKey: String
    let textSize: ReadingTextSize
    let readingRole: ChogumiReadingRole
    let revealSpoilers: Bool
    let foregroundColor: Color?
    let linkColor: Color?
    let expandsToFullWidth: Bool
    var availableWidth: CGFloat? = nil
    let maskStore: BBCodeMaskRevealStore
    let aspectCache: BBCodeImageAspectRatioCache
    let mediaURLResolver: any MediaURLResolving
    let onHandleURL: @MainActor (URL) -> Void
    let onOpenImage: @MainActor (BBCodeImageItem, URL?) -> Void

    private var renderableBlocks: [BBCodeRenderableBlock] {
        BBCodeImageBlockGrouping.group(blocks)
    }

    private func spacingBeforeBlock(at index: Int, in items: [BBCodeRenderableBlock]) -> CGFloat {
        guard index > 0 else { return 0 }
        let prev = items[index - 1]
        let curr = items[index]
        if (prev.isImageGroup || curr.isImageGroup),
           let sharedMask = prev.trailingMaskIndex,
           sharedMask == curr.leadingMaskIndex {
            return BBCodeMaskMetrics.intraMaskBlockSpacing
        }
        if prev.isRichBlock || curr.isRichBlock {
            return max(
                ChogumiReadingMetrics.richBlockSpacing,
                ChogumiReadingMetrics.paragraphSpacing(for: readingRole)
            )
        }
        return ChogumiReadingMetrics.paragraphSpacing(for: readingRole)
    }

    private func insetAvailableWidth(by inset: CGFloat) -> CGFloat? {
        guard let availableWidth else { return nil }
        guard availableWidth.isFinite, availableWidth > 0 else { return availableWidth }
        return max(1, availableWidth - inset)
    }

    var body: some View {
        let grouped = renderableBlocks
        let stack = VStack(alignment: horizontalAlignment(for: alignment), spacing: 0) {
            ForEach(Array(grouped.enumerated()), id: \.offset) { index, item in
                renderItem(item)
                    .padding(.top, spacingBeforeBlock(at: index, in: grouped))
            }
        }
        if expandsToFullWidth {
            stack.frame(maxWidth: .infinity, alignment: frameAlignment(for: alignment))
        } else {
            stack
        }
    }

    @ViewBuilder
    private func renderItem(_ item: BBCodeRenderableBlock) -> some View {
        switch item {
        case .imageGroup(let images):
            BBCodeImageGroupView(
                items: images,
                contentKey: contentKey,
                alignment: alignment,
                revealSpoilers: revealSpoilers,
                expandsToFullWidth: expandsToFullWidth,
                availableWidth: availableWidth,
                maskStore: maskStore,
                aspectCache: aspectCache,
                mediaURLResolver: mediaURLResolver,
                onHandleURL: onHandleURL,
                onOpenImage: onOpenImage
            )
        case .block(let block):
            renderBlock(block)
        }
    }

    @ViewBuilder
    private func renderBlock(_ block: BBCodeProjectedBlock) -> some View {
        switch block {
        case .paragraph(let segments, let maxLines):
            BBCodeParagraphView(
                segments: segments,
                alignment: alignment,
                contentKey: contentKey,
                textSize: textSize,
                readingRole: readingRole,
                revealSpoilers: revealSpoilers,
                foregroundColor: foregroundColor,
                linkColor: linkColor,
                expandsToFullWidth: expandsToFullWidth,
                maxLines: maxLines,
                availableWidth: availableWidth,
                maskStore: maskStore,
                mediaURLResolver: mediaURLResolver,
                onHandleURL: onHandleURL
            )

        case .quote(let childBlocks):
            let quoteInset = ChogumiReadingMetrics.quoteHorizontalPadding * 2
                + ChogumiReadingMetrics.quoteBarWidth
                + ChogumiReadingMetrics.quoteBarGap
            HStack(alignment: .top, spacing: ChogumiReadingMetrics.quoteBarGap) {
                Capsule()
                    .fill(ChogumiColors.accent.opacity(0.55))
                    .frame(width: ChogumiReadingMetrics.quoteBarWidth)
                    .padding(.vertical, 2)

                BBCodeBlocksStackView(
                    blocks: childBlocks,
                    alignment: .start,
                    contentKey: contentKey,
                    textSize: textSize,
                    readingRole: .compact,
                    revealSpoilers: revealSpoilers,
                    foregroundColor: ChogumiColors.inkSecondary,
                    linkColor: nil,
                    expandsToFullWidth: expandsToFullWidth,
                    availableWidth: insetAvailableWidth(by: quoteInset),
                    maskStore: maskStore,
                    aspectCache: aspectCache,
                    mediaURLResolver: mediaURLResolver,
                    onHandleURL: onHandleURL,
                    onOpenImage: onOpenImage
                )
            }
            .padding(.horizontal, ChogumiReadingMetrics.quoteHorizontalPadding)
            .padding(.vertical, ChogumiReadingMetrics.quoteVerticalPadding)
            .background(
                ChogumiCornerShape(radius: ChogumiRadius.sm)
                    .fill(ChogumiColors.surface)
            )
            .fixedSize(horizontal: false, vertical: true)

        case .codeBlock(let code, let maxLines):
            ScrollView(.horizontal) {
                Text(verbatim: code)
                    .font(.system(.callout, design: .monospaced))
                    .lineSpacing(ChogumiReadingMetrics.lineSpacing(for: .small, role: .compact))
                    .lineLimit(maxLines)
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(ChogumiReadingMetrics.codeBlockPadding)
            }
            .scrollIndicators(.hidden)
            .background(
                ChogumiCornerShape(radius: ChogumiRadius.sm)
                    .fill(ChogumiColors.surface)
            )
            .overlay(
                ChogumiCornerShape(radius: ChogumiRadius.sm)
                    .strokeBorder(ChogumiColors.strokeSubtle, lineWidth: ChogumiControlMetrics.strokeBorderWidth)
            )

        case .list(let items):
            let listInset = ChogumiReadingMetrics.listLeadingPadding + 3 + ChogumiReadingMetrics.listBulletGap
            VStack(alignment: .leading, spacing: ChogumiReadingMetrics.listItemSpacing) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, itemBlocks in
                    HStack(alignment: .top, spacing: ChogumiReadingMetrics.listBulletGap) {
                        Capsule()
                            .fill(foregroundColor?.opacity(0.65) ?? ChogumiColors.inkTertiary)
                            .frame(width: 3, height: 12)
                            .padding(.top, 6)
                            .accessibilityHidden(true)

                        BBCodeBlocksStackView(
                            blocks: itemBlocks,
                            alignment: alignment,
                            contentKey: contentKey,
                            textSize: textSize,
                            readingRole: readingRole,
                            revealSpoilers: revealSpoilers,
                            foregroundColor: foregroundColor,
                            linkColor: linkColor,
                            expandsToFullWidth: expandsToFullWidth,
                            availableWidth: insetAvailableWidth(by: listInset),
                            maskStore: maskStore,
                            aspectCache: aspectCache,
                            mediaURLResolver: mediaURLResolver,
                            onHandleURL: onHandleURL,
                            onOpenImage: onOpenImage
                        )
                    }
                }
            }
            .padding(.leading, ChogumiReadingMetrics.listLeadingPadding)

        case .image(let item):
            BBCodeImageGroupView(
                items: [item],
                contentKey: contentKey,
                alignment: alignment,
                revealSpoilers: revealSpoilers,
                expandsToFullWidth: expandsToFullWidth,
                availableWidth: availableWidth,
                maskStore: maskStore,
                aspectCache: aspectCache,
                mediaURLResolver: mediaURLResolver,
                onHandleURL: onHandleURL,
                onOpenImage: onOpenImage
            )

        case .section(let layout, let childBlocks):
            let childAlign: BBCodeAlign = switch layout {
            case .aligned(let align): align
            case .indent: alignment
            case .floating(let side): side
            }
            let sectionWidth = layout == .indent
                ? insetAvailableWidth(by: ChogumiReadingMetrics.indentWidth)
                : availableWidth
            BBCodeBlocksStackView(
                blocks: childBlocks,
                alignment: childAlign,
                contentKey: contentKey,
                textSize: textSize,
                readingRole: readingRole,
                revealSpoilers: revealSpoilers,
                foregroundColor: foregroundColor,
                linkColor: linkColor,
                expandsToFullWidth: expandsToFullWidth,
                availableWidth: sectionWidth,
                maskStore: maskStore,
                aspectCache: aspectCache,
                mediaURLResolver: mediaURLResolver,
                onHandleURL: onHandleURL,
                onOpenImage: onOpenImage
            )
            .padding(.leading, layout == .indent ? ChogumiReadingMetrics.indentWidth : 0)

        case .plugin(let pluginBlock):
            pluginBlock.makeView()
                .frame(maxWidth: .infinity, alignment: frameAlignment(for: alignment))
        }
    }

    private func horizontalAlignment(for align: BBCodeAlign) -> HorizontalAlignment {
        switch align {
        case .start: .leading
        case .center: .center
        case .end: .trailing
        }
    }

    private func frameAlignment(for align: BBCodeAlign) -> Alignment {
        switch align {
        case .start: .leading
        case .center: .center
        case .end: .trailing
        }
    }
}

struct BBCodeParagraphView: View {
    let segments: [BBCodeInlineSegment]
    let alignment: BBCodeAlign
    let contentKey: String
    let textSize: ReadingTextSize
    let readingRole: ChogumiReadingRole
    let revealSpoilers: Bool
    let foregroundColor: Color?
    let linkColor: Color?
    let expandsToFullWidth: Bool
    var maxLines: Int? = nil
    var availableWidth: CGFloat? = nil
    let maskStore: BBCodeMaskRevealStore
    let mediaURLResolver: any MediaURLResolving
    let onHandleURL: @MainActor (URL) -> Void

    @Environment(\.fontResolutionContext) private var fontResolutionContext
    @State private var measuredWidth: CGFloat = 0

    private var effectiveLineSpacing: CGFloat {
        ChogumiReadingMetrics.lineSpacing(for: textSize, role: readingRole)
    }

    private var effectiveTracking: CGFloat {
        ChogumiReadingMetrics.bodyTracking(for: readingRole)
    }

    private var effectiveForegroundColor: Color {
        foregroundColor ?? ChogumiColors.inkPrimary
    }

    private var effectiveLinkColor: Color {
        linkColor ?? ChogumiColors.accent
    }

    private var underlineCustomLinks: Bool {
        linkColor != nil
    }

    private static let maskRevealedBackground = ChogumiColors.dynamic(
        light: Color.Resolved(colorSpace: .sRGB, red: 0.33, green: 0.33, blue: 0.33, opacity: 0.14),
        dark: Color.Resolved(colorSpace: .sRGB, red: 0.85, green: 0.88, blue: 0.94, opacity: 0.16)
    )

    private var resolvedMaskHiddenColor: Color {
        ChogumiColors.bbCodeMaskFill
    }

    private var resolvedBaseFontSize: CGFloat {
        BBCodeTypography.resolvedBasePointSize(for: textSize, in: fontResolutionContext)
    }

    private var hasRenderableSmiley: Bool {
        segments.contains { segment in
            switch segment {
            case .smiley(let run):
                isRenderableSmiley(run)
            case .mask(let mask):
                mask.items.contains { item in
                    if case .smiley(let run) = item {
                        return isRenderableSmiley(run)
                    }
                    return false
                }
            case .text:
                false
            }
        }
    }

    private var paragraphHasAnyMask: Bool {
        segments.contains {
            if case .mask = $0 { return true }
            return false
        }
    }

    private var resolvedSmileyLineWidth: CGFloat {
        if let availableWidth, availableWidth.isFinite, availableWidth > 1 {
            return BBCodeInlineLineBreaker.effectiveInlineMaxWidth(availableWidth)
        }
        guard expandsToFullWidth else {
            return .infinity
        }
        return measuredWidth > 1 ? BBCodeInlineLineBreaker.effectiveInlineMaxWidth(measuredWidth) : .infinity
    }

    private var resolvedPureTextWidth: CGFloat {
        if let availableWidth, availableWidth.isFinite, availableWidth > 1 {
            return BBCodeInlineLineBreaker.effectiveInlineMaxWidth(availableWidth)
        }
        guard expandsToFullWidth else {
            return .infinity
        }
        return measuredWidth > 1 ? BBCodeInlineLineBreaker.effectiveInlineMaxWidth(measuredWidth) : 0
    }

    @MainActor
    private func updateMeasuredWidth(_ newWidth: CGFloat) {
        guard expandsToFullWidth, availableWidth == nil else { return }
        guard newWidth.isFinite, newWidth > 0, abs(newWidth - measuredWidth) > 0.5 else { return }
        var tx = Transaction()
        tx.disablesAnimations = true
        withTransaction(tx) {
            measuredWidth = newWidth
        }
    }

    var body: some View {
        let revealed = maskStore.revealedIndices(for: contentKey)
        if !hasRenderableSmiley {
            let effectiveSegments: [BBCodeInlineSegment] = if let maxLines, maxLines > 0 {
                BBCodeInlineLineBreaker.segmentsForCollapsedPureText(
                    segments: segments,
                    maxLines: maxLines,
                    maxWidth: resolvedPureTextWidth,
                    textSize: textSize,
                    tracking: effectiveTracking,
                    fontContext: fontResolutionContext
                )
            } else {
                segments
            }
            let built = buildAttributedText(from: effectiveSegments, revealedIndices: revealed)
            let textView = renderedParagraphText(from: built, attachMaskRenderer: paragraphHasAnyMask)
            Group {
                if expandsToFullWidth {
                    applyMaskAccessibility(
                        to: textView.frame(maxWidth: .infinity, alignment: frameAlignment),
                        summary: built
                    )
                } else {
                    applyMaskAccessibility(
                        to: textView,
                        summary: built
                    )
                }
            }
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { newWidth in
                updateMeasuredWidth(newWidth)
            }
        } else {
            let lineMaxWidth = resolvedSmileyLineWidth
            let layoutBlocks = BBCodeInlineLineBreaker.layoutBlocks(
                segments: segments,
                maxWidth: lineMaxWidth,
                textSize: textSize,
                tracking: effectiveTracking,
                maxLines: maxLines,
                fontContext: fontResolutionContext,
                isRenderableSmiley: isRenderableSmiley
            )
            let stack = VStack(alignment: horizontalAlignment, spacing: effectiveLineSpacing) {
                ForEach(Array(layoutBlocks.enumerated()), id: \.offset) { _, block in
                    renderLayoutBlock(block, revealedIndices: revealed)
                }
            }
            Group {
                if expandsToFullWidth {
                    stack.frame(maxWidth: .infinity, alignment: frameAlignment)
                } else {
                    stack
                }
            }
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { newWidth in
                updateMeasuredWidth(newWidth)
            }
        }
    }

    @ViewBuilder
    private func renderLayoutBlock(
        _ block: BBCodeInlineLineBreaker.LayoutBlock,
        revealedIndices: Set<Int>
    ) -> some View {
        switch block {
        case .blankLine:
            Text(verbatim: " ")
                .font(baseDynamicFont)
                .accessibilityHidden(true)

        case .pureText(let blockSegments, let blockMaxLines):
            let hasAnyMask = blockSegments.contains {
                if case .mask = $0 { return true }
                return false
            }
            let built = buildAttributedText(from: blockSegments, revealedIndices: revealedIndices)
            let textView = renderedText(from: built, attachMaskRenderer: hasAnyMask)
                .lineLimit(blockMaxLines.flatMap { $0 > 0 ? $0 : nil })
                .truncationMode(.tail)
            if expandsToFullWidth {
                applyMaskAccessibility(
                    to: textView.frame(maxWidth: .infinity, alignment: frameAlignment),
                    summary: built
                )
            } else {
                applyMaskAccessibility(
                    to: textView,
                    summary: built
                )
            }

        case .smileyLine(let lineTokens):
            let backdropSlots = Self.maskBackdropSlots(for: lineTokens)
            BBCodeInlineFlowLayout(
                horizontalSpacing: 0,
                lineSpacing: effectiveLineSpacing,
                alignment: horizontalAlignment,
                expandsToFullWidth: expandsToFullWidth
            ) {
                ForEach(Array(backdropSlots.enumerated()), id: \.offset) { _, slot in
                    renderMaskBackdrop(slot: slot, revealedIndices: revealedIndices)
                        .layoutValue(
                            key: BBCodeInlineFlowRoleKey.self,
                            value: .maskBackdrop(maskIndex: slot.maskIndex)
                        )
                }
                ForEach(Array(lineTokens.enumerated()), id: \.offset) { _, token in
                    renderFlowToken(token, revealedIndices: revealedIndices)
                        .layoutValue(
                            key: BBCodeInlineFlowRoleKey.self,
                            value: .content(maskIndex: token.maskIndex)
                        )
                }
            }
        }
    }

    private func renderedParagraphText(from summary: BuiltAttributedSummary, attachMaskRenderer: Bool) -> some View {
        renderedText(from: summary, attachMaskRenderer: attachMaskRenderer)
            .lineLimit(maxLines.flatMap { $0 > 0 ? $0 : nil })
            .truncationMode(.tail)
    }

    private var baseDynamicFont: Font {
        BBCodeTypography.baseFont(for: textSize)
    }

    private var textAlignment: TextAlignment {
        switch alignment {
        case .start: .leading
        case .center: .center
        case .end: .trailing
        }
    }

    private var horizontalAlignment: HorizontalAlignment {
        switch alignment {
        case .start: .leading
        case .center: .center
        case .end: .trailing
        }
    }

    private var frameAlignment: Alignment {
        switch alignment {
        case .start: .leading
        case .center: .center
        case .end: .trailing
        }
    }

    private func isRenderableSmiley(_ run: BBCodeSmileyRun) -> Bool {
        guard let normalized = run.normalizedCode else { return false }
        return mediaURLResolver.smileyURL(code: normalized) != nil
    }

    enum StyledTextChunk: Equatable {
        case visible(AttributedString)
        case hiddenMask(maskIndex: Int, AttributedString)
    }

    struct BuiltAttributedSummary: Equatable {
        let chunks: [StyledTextChunk]
        let hasHiddenMask: Bool
        let accessibleText: String
        let maskIndices: [Int]
    }

    @ViewBuilder
    private func renderedText(
        from summary: BuiltAttributedSummary,
        attachMaskRenderer: Bool,
        drawsMaskFill: Bool = true
    ) -> some View {
        let combined = summary.chunks.reduce(Text(verbatim: "")) { partial, chunk in
            let piece: Text = switch chunk {
            case .visible(let attr):
                Text(attr)
            case .hiddenMask(let maskIndex, let attr):
                Text(attr).customAttribute(BBCodeHiddenMaskAttribute(maskIndex: maskIndex))
            }
            return Text("\(partial)\(piece)")
        }
        let styled = combined
            .font(baseDynamicFont)
            .lineSpacing(effectiveLineSpacing)
            .tracking(effectiveTracking)
            .foregroundStyle(effectiveForegroundColor)
            .tint(effectiveLinkColor)
            .multilineTextAlignment(textAlignment)
        if attachMaskRenderer || summary.hasHiddenMask {
            styled.textRenderer(
                BBCodeMaskTextRenderer(
                    hiddenMaskColor: resolvedMaskHiddenColor,
                    drawsMaskFill: drawsMaskFill
                )
            )
        } else {
            styled
        }
    }

    @ViewBuilder
    private func applyMaskAccessibility<V: View>(to view: V, summary: BuiltAttributedSummary) -> some View {
        if summary.maskIndices.isEmpty {
            view
        } else {
            view
                .accessibilityLabel(Text(verbatim: summary.accessibleText))
                .accessibilityAction(named: Text(verbatim: "切换剧透显示")) {
                    for maskIndex in summary.maskIndices {
                        maskStore.toggle(contentKey: contentKey, maskIndex: maskIndex)
                    }
                }
        }
    }

    private func buildAttributedText(
        from segments: [BBCodeInlineSegment],
        revealedIndices: Set<Int>,
        appliesInlineMaskBackground: Bool = true
    ) -> BuiltAttributedSummary {
        Self.buildStyledText(
            from: segments,
            revealedIndices: revealedIndices,
            revealSpoilers: revealSpoilers,
            textSize: textSize,
            basePointSize: resolvedBaseFontSize,
            foregroundColor: effectiveForegroundColor,
            linkColor: effectiveLinkColor,
            underlineLinks: underlineCustomLinks,
            appliesInlineMaskBackground: appliesInlineMaskBackground
        )
    }

    static func buildStyledText(
        from segments: [BBCodeInlineSegment],
        revealedIndices: Set<Int>,
        revealSpoilers: Bool,
        textSize: ReadingTextSize,
        basePointSize: CGFloat,
        foregroundColor: Color = ChogumiColors.inkPrimary,
        linkColor: Color = ChogumiColors.accent,
        underlineLinks: Bool = false,
        appliesInlineMaskBackground: Bool = true
    ) -> BuiltAttributedSummary {
        var chunks: [StyledTextChunk] = []
        var hasHiddenMask = false
        var accessibleParts: [String] = []
        var maskIndices: [Int] = []

        func appendVisible(_ fragment: AttributedString) {
            if case .visible(var existing) = chunks.last {
                existing.append(fragment)
                chunks[chunks.count - 1] = .visible(existing)
            } else {
                chunks.append(.visible(fragment))
            }
        }

        func appendHiddenMask(_ fragment: AttributedString, maskIndex: Int) {
            if case .hiddenMask(let existingMaskIndex, var existing) = chunks.last,
               existingMaskIndex == maskIndex {
                existing.append(fragment)
                chunks[chunks.count - 1] = .hiddenMask(maskIndex: maskIndex, existing)
            } else {
                chunks.append(.hiddenMask(maskIndex: maskIndex, fragment))
            }
        }

        for segment in segments {
            switch segment {
            case .text(let run):
                appendVisible(
                    styledAttributedRun(
                        text: run.text,
                        style: run.style,
                        textSize: textSize,
                        basePointSize: basePointSize,
                        linkColor: linkColor,
                        underlineLinks: underlineLinks
                    )
                )
                accessibleParts.append(run.text)

            case .smiley(let run):
                let fallback = run.fallbackText
                appendVisible(
                    styledAttributedRun(
                        text: fallback,
                        style: BBCodeInlineStyle(link: run.link),
                        textSize: textSize,
                        basePointSize: basePointSize,
                        linkColor: linkColor,
                        underlineLinks: underlineLinks
                    )
                )
                accessibleParts.append(run.accessibilityLabel)

            case .mask(let mask):
                maskIndices.append(mask.maskIndex)
                let isRevealed = revealSpoilers || revealedIndices.contains(mask.maskIndex)
                let toggleURL = BBCodeLinkAction.maskToggleURL(maskIndex: mask.maskIndex)

                if !isRevealed {
                    hasHiddenMask = true
                    accessibleParts.append("剧透内容")
                }

                for item in mask.items {
                    switch item {
                    case .text(let run):
                        if isRevealed {
                            var fragment = styledAttributedRun(
                                text: run.text,
                                style: run.style,
                                textSize: textSize,
                                basePointSize: basePointSize,
                                linkColor: linkColor,
                                underlineLinks: underlineLinks
                            )
                            if appliesInlineMaskBackground {
                                fragment.backgroundColor = Self.maskRevealedBackground
                            }
                            if run.style.link == nil {
                                if run.style.color == nil {
                                    fragment.foregroundColor = foregroundColor
                                }
                                fragment.link = toggleURL
                            }
                            appendVisible(fragment)
                            accessibleParts.append(run.text)
                        } else {
                            // 保留原文字符与字形排版几何，交由 TextRenderer 隐去字形（纯文本行填充连续遮罩块，混排表情行由行级统一遮罩带绘制），
                            // 确保隐藏与揭示两态字宽、折行与行高 0.0pt 恒等且不透字或透彩绘表情。
                            var fragment = AttributedString(run.text)
                            if let font = BBCodeTypography.optionalRunFont(
                                for: run.style,
                                textSize: textSize,
                                basePointSize: basePointSize
                            ) {
                                fragment.font = font
                            }
                            fragment.link = toggleURL
                            appendHiddenMask(fragment, maskIndex: mask.maskIndex)
                        }
                    case .smiley(let smiley):
                        let fallback = smiley.fallbackText
                        if isRevealed {
                            var fragment = styledAttributedRun(
                                text: fallback,
                                style: BBCodeInlineStyle(link: smiley.link),
                                textSize: textSize,
                                basePointSize: basePointSize,
                                linkColor: linkColor,
                                underlineLinks: underlineLinks
                            )
                            if appliesInlineMaskBackground {
                                fragment.backgroundColor = Self.maskRevealedBackground
                            }
                            if smiley.link == nil {
                                fragment.foregroundColor = foregroundColor
                                fragment.link = toggleURL
                            }
                            appendVisible(fragment)
                            accessibleParts.append(smiley.accessibilityLabel)
                        } else {
                            var fragment = AttributedString(fallback)
                            fragment.link = toggleURL
                            appendHiddenMask(fragment, maskIndex: mask.maskIndex)
                        }
                    }
                }
            }
        }

        return BuiltAttributedSummary(
            chunks: chunks,
            hasHiddenMask: hasHiddenMask,
            accessibleText: accessibleParts.joined(),
            maskIndices: maskIndices
        )
    }

    private static func styledAttributedRun(
        text: String,
        style: BBCodeInlineStyle,
        textSize: ReadingTextSize,
        basePointSize: CGFloat,
        linkColor: Color = ChogumiColors.accent,
        underlineLinks: Bool = false
    ) -> AttributedString {
        var fragment = AttributedString(text)
        if let font = BBCodeTypography.optionalRunFont(
            for: style,
            textSize: textSize,
            basePointSize: basePointSize
        ) {
            fragment.font = font
        }
        if style.isUnderline || (underlineLinks && style.link != nil) {
            fragment.underlineStyle = .single
        }
        if style.isStrikethrough {
            fragment.strikethroughStyle = .single
        }
        if let color = style.color {
            fragment.foregroundColor = color.swiftUIColor
        } else if style.link != nil {
            fragment.foregroundColor = linkColor
        }
        if let link = style.link, let encodedURL = BBCodeLinkAction.url(for: link) {
            fragment.link = encodedURL
        }
        return fragment
    }

    struct MaskBackdropSlot: Equatable {
        let maskIndex: Int
    }

    static func maskBackdropSlots(for lineTokens: [FlowToken]) -> [MaskBackdropSlot] {
        lineTokens.compactMap { token in
            token.maskIndex.map(MaskBackdropSlot.init(maskIndex:))
        }
    }

    enum FlowToken: Equatable {
        case inlineSegments([BBCodeInlineSegment])
        case smiley(BBCodeSmileyRun, maskIndex: Int?)

        var maskIndex: Int? {
            switch self {
            case .smiley(_, let maskIndex):
                return maskIndex
            case .inlineSegments(let segments):
                guard let firstMask = segments.first?.maskIndex,
                      segments.allSatisfy({ $0.maskIndex == firstMask }) else {
                    return nil
                }
                return firstMask
            }
        }
    }

    private func renderMaskBackdrop(slot: MaskBackdropSlot, revealedIndices: Set<Int>) -> some View {
        let isHidden = !(revealSpoilers || revealedIndices.contains(slot.maskIndex))
        return ChogumiCornerShape(radius: BBCodeMaskMetrics.inlineCornerRadius)
            .fill(isHidden ? resolvedMaskHiddenColor : Self.maskRevealedBackground)
            .contentShape(.rect)
            .onTapGesture {
                maskStore.toggle(contentKey: contentKey, maskIndex: slot.maskIndex)
            }
            .allowsHitTesting(isHidden)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private func renderFlowToken(_ token: FlowToken, revealedIndices: Set<Int>) -> some View {
        switch token {
        case .inlineSegments(let inlineSegments):
            let hasAnyTokenMask = inlineSegments.contains {
                if case .mask = $0 { return true }
                return false
            }
            let built = buildAttributedText(
                from: inlineSegments,
                revealedIndices: revealedIndices,
                appliesInlineMaskBackground: false
            )
            applyMaskAccessibility(
                to: renderedText(
                    from: built,
                    attachMaskRenderer: hasAnyTokenMask,
                    drawsMaskFill: false
                ),
                summary: built
            )

        case .smiley(let smiley, let maskIndex):
            let isHidden = maskIndex.map { !(revealSpoilers || revealedIndices.contains($0)) } ?? false
            BBCodeSmileyView(
                smiley: smiley,
                baseFontSize: resolvedBaseFontSize,
                baseFont: baseDynamicFont,
                foregroundColor: effectiveForegroundColor,
                isHiddenByMask: isHidden,
                isRevealedMask: maskIndex != nil && !isHidden,
                mediaURLResolver: mediaURLResolver,
                onTap: {
                    if let maskIndex {
                        if isHidden {
                            maskStore.toggle(contentKey: contentKey, maskIndex: maskIndex)
                        } else if let link = smiley.link, let url = BBCodeLinkAction.url(for: link) {
                            onHandleURL(url)
                        } else {
                            maskStore.toggle(contentKey: contentKey, maskIndex: maskIndex)
                        }
                    } else if let link = smiley.link, let url = BBCodeLinkAction.url(for: link) {
                        onHandleURL(url)
                    }
                }
            )
        }
    }
}

private struct BBCodeSmileyView: View {
    nonisolated static let horizontalPadding: CGFloat = 1.5

    let smiley: BBCodeSmileyRun
    let baseFontSize: CGFloat
    let baseFont: Font
    let foregroundColor: Color
    let isHiddenByMask: Bool
    let isRevealedMask: Bool
    let mediaURLResolver: any MediaURLResolving
    let onTap: @MainActor () -> Void

    var body: some View {
        let box = BBCodeSmileyMetrics.size(
            for: smiley.scale,
            widthRatio: smiley.widthRatio,
            baseFontSize: baseFontSize
        )
        let resolvedURL = smiley.normalizedCode.flatMap { mediaURLResolver.smileyURL(code: $0) }

        Group {
            if isHiddenByMask {
                Color.clear
                    .frame(width: box.width, height: box.height)
                    .accessibilityLabel(Text(verbatim: "剧透表情"))
                    .accessibilityAddTraits(.isButton)
            } else if let resolvedURL {
                let maxPx = Int(ceil(max(box.width, box.height) * 3))
                CachedAsyncImage(url: resolvedURL, maxPixelSize: maxPx) { image in
                    image
                        .resizable()
                        .interpolation(smiley.scale == .small ? .none : .high)
                        .scaledToFit()
                } placeholder: {
                    Color.clear
                }
                .frame(width: box.width, height: box.height)
                .clipShape(ChogumiCornerShape(radius: ChogumiRadius.xs))
                .accessibilityLabel(Text(verbatim: smiley.accessibilityLabel))
            } else {
                Text(verbatim: smiley.fallbackText)
                    .font(baseFont)
                    .foregroundStyle(foregroundColor)
            }
        }
        .padding(.horizontal, Self.horizontalPadding)
        .contentShape(.rect)
        .onTapGesture {
            if isHiddenByMask || isRevealedMask || smiley.link != nil {
                onTap()
            }
        }
    }
}

private struct BBCodeHiddenMaskAttribute: TextAttribute, Hashable {
    let maskIndex: Int
}

/// 原生 SwiftUI `TextRenderer`：对携带 `BBCodeHiddenMaskAttribute` 的文字 run 不绘制字形；
/// 纯文本行按相同 `maskIndex` 合并连续 `typographicBounds.rect` 填充圆角遮罩块，混排表情行则交由行级统一连续遮罩层绘制。
private struct BBCodeMaskTextRenderer: TextRenderer {
    let hiddenMaskColor: Color
    var drawsMaskFill: Bool = true

    func draw(layout: Text.Layout, in ctx: inout GraphicsContext) {
        for line in layout {
            var pendingMaskIndex: Int?
            var pendingMaskRect: CGRect?
            func flushPendingMask() {
                defer {
                    pendingMaskIndex = nil
                    pendingMaskRect = nil
                }
                guard drawsMaskFill,
                      let rect = pendingMaskRect,
                      rect.width > 0,
                      rect.height > 0 else {
                    return
                }
                ctx.fill(
                    Path(
                        roundedRect: rect,
                        cornerRadius: BBCodeMaskMetrics.inlineCornerRadius,
                        style: .continuous
                    ),
                    with: .color(hiddenMaskColor)
                )
            }

            for run in line {
                if let attr = run[BBCodeHiddenMaskAttribute.self] {
                    guard drawsMaskFill else { continue }
                    if pendingMaskIndex != attr.maskIndex {
                        flushPendingMask()
                        pendingMaskIndex = attr.maskIndex
                    }
                    let rect = run.typographicBounds.rect
                    if rect.width > 0, rect.height > 0 {
                        if let existing = pendingMaskRect {
                            pendingMaskRect = existing.union(rect)
                        } else {
                            pendingMaskRect = rect
                        }
                    }
                } else {
                    flushPendingMask()
                    ctx.draw(run)
                }
            }
            flushPendingMask()
        }
    }
}

/// 基于 `CoreText`（`CTTypesetter` + `CTRunDelegate`）的行内表情与文字行片段折行器：
/// 让表情前后文本在同一视觉行内自然占满剩余宽度并顺畅延续到后续行，而非把整段文本视为不可拆分的整块；
/// 无论 `[mask]` 处于隐藏态还是揭示态，一律按原文字形度量，保证切换揭示不引起任何折行跳动。
enum BBCodeInlineLineBreaker {
    enum LayoutBlock: Equatable {
        case pureText(segments: [BBCodeInlineSegment], maxLines: Int?)
        case smileyLine([BBCodeParagraphView.FlowToken])
        case blankLine
    }

    private enum InlineAtom {
        case text(BBCodeTextRun, maskIndex: Int?)
        case fallbackSmiley(BBCodeSmileyRun, maskIndex: Int?)
        case renderableSmiley(BBCodeSmileyRun, maskIndex: Int?)
    }

    private enum LogicalLinePiece {
        case pureText([BBCodeInlineSegment])
        case smileyLine([BBCodeParagraphView.FlowToken])
    }

    private struct MeasuredSpan {
        let utf16Start: Int
        let utf16End: Int
        let atom: InlineAtom
    }

    private final class SmileyRunMetricsBox {
        let width: CGFloat
        let ascent: CGFloat
        let descent: CGFloat

        init(width: CGFloat, ascent: CGFloat, descent: CGFloat) {
            self.width = width
            self.ascent = ascent
            self.descent = descent
        }
    }

    private static let displayOpticalThreshold: CGFloat = 19.5
    private static let cjkDisplayFallbackWidthRatio: CGFloat = 0.045
    private static let cjkTextFallbackWidthRatio: CGFloat = 0.015
    private static let cjkLatinSpacingRatio: CGFloat = 0.20

    static func layoutBlocks(
        segments: [BBCodeInlineSegment],
        maxWidth: CGFloat,
        textSize: ReadingTextSize,
        tracking: CGFloat = 0,
        maxLines: Int? = nil,
        fontContext: Font.Context,
        isRenderableSmiley: (BBCodeSmileyRun) -> Bool
    ) -> [LayoutBlock] {
        let logicalLines = splitIntoLogicalLines(
            segments: segments,
            isRenderableSmiley: isRenderableSmiley
        )
        guard !logicalLines.isEmpty else { return [] }

        var rawBlocks: [LayoutBlock] = []
        var pendingPureTextLines: [[BBCodeInlineSegment]] = []
        var pendingTrailingBlanks = 0

        func appendPureTextLogicalLine(_ lineSegments: [BBCodeInlineSegment]) {
            guard !lineSegments.isEmpty else {
                if pendingPureTextLines.isEmpty {
                    rawBlocks.append(.blankLine)
                } else {
                    pendingTrailingBlanks += 1
                }
                return
            }
            if pendingTrailingBlanks > 0 {
                for _ in 0..<pendingTrailingBlanks {
                    pendingPureTextLines.append([])
                }
                pendingTrailingBlanks = 0
            }
            pendingPureTextLines.append(lineSegments)
        }

        func flushPendingPureText() {
            if !pendingPureTextLines.isEmpty {
                rawBlocks.append(
                    .pureText(
                        segments: joinLogicalSegmentLines(pendingPureTextLines),
                        maxLines: nil
                    )
                )
                pendingPureTextLines.removeAll(keepingCapacity: true)
            }
            if pendingTrailingBlanks > 0 {
                for _ in 0..<pendingTrailingBlanks {
                    rawBlocks.append(.blankLine)
                }
                pendingTrailingBlanks = 0
            }
        }

        for atoms in logicalLines {
            if atoms.isEmpty {
                appendPureTextLogicalLine([])
                continue
            }

            let hasRenderableSmileyInLine = atoms.contains {
                if case .renderableSmiley = $0 { return true }
                return false
            }

            if !hasRenderableSmileyInLine {
                appendPureTextLogicalLine(packAtomsIntoSegments(atoms))
                continue
            }

            if !maxWidth.isFinite || maxWidth <= 0 {
                flushPendingPureText()
                let tokens = packAtomsIntoTokens(atoms)
                if !tokens.isEmpty {
                    rawBlocks.append(.smileyLine(tokens))
                }
                continue
            }

            let linePieces = wrapSmileyLogicalLineIntoPieces(
                atoms: atoms,
                maxWidth: maxWidth,
                textSize: textSize,
                tracking: tracking,
                fontContext: fontContext
            )
            for piece in linePieces {
                switch piece {
                case .pureText(let segs):
                    appendPureTextLogicalLine(segs)
                case .smileyLine(let tokens):
                    flushPendingPureText()
                    rawBlocks.append(.smileyLine(tokens))
                }
            }
        }

        flushPendingPureText()

        guard let maxLines, maxLines > 0 else {
            return rawBlocks
        }
        return truncateLayoutBlocks(
            rawBlocks,
            maxLines: maxLines,
            maxWidth: maxWidth,
            textSize: textSize,
            tracking: tracking,
            fontContext: fontContext
        )
    }

    /// 按 CoreText 视觉折行度量段落占用的整行数（与 `layoutBlocks` 共享完全相同的字体、字距与表情尺寸度量）。
    static func visualLineCount(
        segments: [BBCodeInlineSegment],
        maxWidth: CGFloat,
        textSize: ReadingTextSize,
        tracking: CGFloat = 0,
        fontContext: Font.Context,
        isRenderableSmiley: (BBCodeSmileyRun) -> Bool
    ) -> Int {
        let logicalLines = splitIntoLogicalLines(
            segments: segments,
            isRenderableSmiley: isRenderableSmiley
        )
        guard !logicalLines.isEmpty else { return 0 }

        var totalLines = 0
        for atoms in logicalLines {
            if atoms.isEmpty || !maxWidth.isFinite || maxWidth <= 0 {
                totalLines += 1
                continue
            }
            totalLines += countWrappedLines(
                atoms: atoms,
                maxWidth: maxWidth,
                textSize: textSize,
                tracking: tracking,
                fontContext: fontContext
            )
        }
        return totalLines
    }

    static func effectiveInlineMaxWidth(_ rawWidth: CGFloat) -> CGFloat {
        guard rawWidth.isFinite, rawWidth > 1 else { return rawWidth }
        return max(1, rawWidth - 2)
    }

    /// 折叠态纯文本段落（不含可渲染图片表情）的显式换行预裁剪：
    /// CoreText 在 `.lineLimit(N)` 恰好落于显式 `\n` 断行处时，会对该短行内的中文标点（如「、」「，」）施加行尾挤压，
    /// 导致展开解除 `lineLimit` 后整行字形向右跳动约 `5.5pt`。
    /// 按与渲染完全一致的字体与字距逐逻辑行累计视觉行数：当第 `i` 逻辑行恰好耗尽 `maxLines` 且后续仍有文本时，
    /// 预裁后续逻辑行并在该行末尾合入省略号且保持行数不溢出，使展开前后既有字形像素坐标 `0.0pt` 恒等。
    static func segmentsForCollapsedPureText(
        segments: [BBCodeInlineSegment],
        maxLines: Int,
        maxWidth: CGFloat,
        textSize: ReadingTextSize,
        tracking: CGFloat = 0,
        fontContext: Font.Context
    ) -> [BBCodeInlineSegment] {
        let safeLimit = max(1, maxLines)
        let logicalLines = splitSegmentsIntoLogicalLines(segments)
        guard logicalLines.count > 1 else { return segments }

        if !maxWidth.isFinite || maxWidth <= 0 {
            guard logicalLines.count > safeLimit else { return segments }
            var kept = Array(logicalLines.prefix(safeLimit))
            kept[safeLimit - 1] = appendEllipsisToSegmentLine(kept[safeLimit - 1])
            return joinLogicalSegmentLines(kept)
        }

        var consumed = 0
        for (index, lineSegments) in logicalLines.enumerated() {
            let lineVisualCount = max(
                1,
                visualLineCount(
                    segments: lineSegments,
                    maxWidth: maxWidth,
                    textSize: textSize,
                    tracking: tracking,
                    fontContext: fontContext,
                    isRenderableSmiley: { _ in false }
                )
            )
            if consumed + lineVisualCount > safeLimit {
                if index == logicalLines.count - 1 {
                    return segments
                }
                return joinLogicalSegmentLines(Array(logicalLines[0...index]))
            }
            if consumed + lineVisualCount == safeLimit {
                guard index < logicalLines.count - 1 else {
                    return segments
                }
                var kept = Array(logicalLines[0...index])
                kept[index] = fitSegmentLineWithEllipsis(
                    lineSegments,
                    maxVisualLines: lineVisualCount,
                    maxWidth: maxWidth,
                    textSize: textSize,
                    tracking: tracking,
                    fontContext: fontContext
                )
                return joinLogicalSegmentLines(kept)
            }
            consumed += lineVisualCount
        }
        return segments
    }

    private static func truncatedLastLineUnbounded(
        _ rawLastLine: [BBCodeParagraphView.FlowToken]
    ) -> [BBCodeParagraphView.FlowToken] {
        var lastLine = rawLastLine
        if case .inlineSegments(var segs) = lastLine.last,
           case .text(let run) = segs.last,
           !run.text.isEmpty {
            var trimmed = run.text
            while let tail = trimmed.last, tail == " " || tail == "\t" {
                trimmed.removeLast()
            }
            if trimmed.count > 1 {
                let dropCount = (trimmed.last?.isASCII == true && trimmed.count > 2) ? 2 : 1
                trimmed.removeLast(dropCount)
            }
            segs[segs.count - 1] = .text(BBCodeTextRun(text: trimmed + "…", style: run.style))
            lastLine[lastLine.count - 1] = .inlineSegments(segs)
        }
        return lastLine
    }

    /// 按实测行宽裁剪单条末尾含表情的视觉行：若追加 `"…"` 后仍不超宽则零删字保留原行字形与表情坐标；
    /// 仅在超宽时从尾部文本逐字退让，确保末行不因追加省略号二次折行或改变行高。
    private static func truncatedSmileyLine(
        _ rawLastLine: [BBCodeParagraphView.FlowToken],
        maxWidth: CGFloat,
        textSize: ReadingTextSize,
        tracking: CGFloat,
        fontContext: Font.Context
    ) -> [BBCodeParagraphView.FlowToken] {
        guard !rawLastLine.isEmpty else { return rawLastLine }
        guard maxWidth.isFinite, maxWidth > 0 else {
            return truncatedLastLineUnbounded(rawLastLine)
        }

        let fitBudget = max(1, maxWidth - 1)
        var working = trimTrailingInlineWhitespace(in: rawLastLine)

        while true {
            let candidate = appendEllipsis(to: working)
            let width = flowLineTypographicWidth(
                candidate,
                textSize: textSize,
                tracking: tracking,
                fontContext: fontContext
            )
            if width <= fitBudget {
                return candidate
            }
            if !dropLastInlineGrapheme(from: &working) {
                // 末元素是行内表情且剩余空间不足以容纳省略号：保留原末行不追加省略号，确保表情位置与行高零跳动。
                return working.isEmpty ? rawLastLine : working
            }
        }
    }

    private static func truncateLayoutBlocks(
        _ blocks: [LayoutBlock],
        maxLines: Int,
        maxWidth: CGFloat,
        textSize: ReadingTextSize,
        tracking: CGFloat,
        fontContext: Font.Context
    ) -> [LayoutBlock] {
        let safeLimit = max(1, maxLines)
        var result: [LayoutBlock] = []
        var remaining = safeLimit

        for (index, block) in blocks.enumerated() {
            guard remaining > 0 else { break }
            let hasFollowingBlocks = index < blocks.count - 1

            switch block {
            case .blankLine:
                result.append(.blankLine)
                remaining -= 1

            case .smileyLine(let tokens):
                if remaining == 1, hasFollowingBlocks {
                    let truncated = truncatedSmileyLine(
                        tokens,
                        maxWidth: maxWidth,
                        textSize: textSize,
                        tracking: tracking,
                        fontContext: fontContext
                    )
                    result.append(.smileyLine(truncated))
                    remaining = 0
                } else {
                    result.append(.smileyLine(tokens))
                    remaining -= 1
                }

            case .pureText(let segs, _):
                let lineCount = max(
                    1,
                    visualLineCount(
                        segments: segs,
                        maxWidth: maxWidth,
                        textSize: textSize,
                        tracking: tracking,
                        fontContext: fontContext,
                        isRenderableSmiley: { _ in false }
                    )
                )
                if lineCount > remaining {
                    let trimmed = segmentsForCollapsedPureText(
                        segments: segs,
                        maxLines: remaining,
                        maxWidth: maxWidth,
                        textSize: textSize,
                        tracking: tracking,
                        fontContext: fontContext
                    )
                    result.append(.pureText(segments: trimmed, maxLines: remaining))
                    remaining = 0
                } else if lineCount == remaining {
                    if hasFollowingBlocks {
                        let withEllipsis = appendEllipsisToLastPureTextLine(
                            segments: segs,
                            maxWidth: maxWidth,
                            textSize: textSize,
                            tracking: tracking,
                            fontContext: fontContext
                        )
                        result.append(.pureText(segments: withEllipsis, maxLines: remaining))
                    } else {
                        result.append(.pureText(segments: segs, maxLines: remaining))
                    }
                    remaining = 0
                } else {
                    let cap: Int? = (!hasFollowingBlocks || !maxWidth.isFinite || maxWidth <= 0) ? remaining : nil
                    result.append(.pureText(segments: segs, maxLines: cap))
                    remaining -= lineCount
                }
            }
        }

        return result
    }

    private static func appendEllipsisToLastPureTextLine(
        segments: [BBCodeInlineSegment],
        maxWidth: CGFloat,
        textSize: ReadingTextSize,
        tracking: CGFloat,
        fontContext: Font.Context
    ) -> [BBCodeInlineSegment] {
        var logicalLines = splitSegmentsIntoLogicalLines(segments)
        guard let lastIndex = logicalLines.indices.last else {
            return appendEllipsisToSegmentLine(segments)
        }
        let lastLine = logicalLines[lastIndex]
        if !maxWidth.isFinite || maxWidth <= 0 {
            logicalLines[lastIndex] = appendEllipsisToSegmentLine(lastLine)
            return joinLogicalSegmentLines(logicalLines)
        }
        let lastLineVisualCount = max(
            1,
            visualLineCount(
                segments: lastLine,
                maxWidth: maxWidth,
                textSize: textSize,
                tracking: tracking,
                fontContext: fontContext,
                isRenderableSmiley: { _ in false }
            )
        )
        logicalLines[lastIndex] = fitSegmentLineWithEllipsis(
            lastLine,
            maxVisualLines: lastLineVisualCount,
            maxWidth: maxWidth,
            textSize: textSize,
            tracking: tracking,
            fontContext: fontContext
        )
        return joinLogicalSegmentLines(logicalLines)
    }

    private static func splitSegmentsIntoLogicalLines(
        _ segments: [BBCodeInlineSegment]
    ) -> [[BBCodeInlineSegment]] {
        guard !segments.isEmpty else { return [] }
        var lines: [[BBCodeInlineSegment]] = []
        var current: [BBCodeInlineSegment] = []
        var sawExplicitNewline = false

        func splitTextPieces(_ text: String) -> [Substring] {
            let normalized = text.contains("\r")
                ? text
                    .replacingOccurrences(of: "\r\n", with: "\n")
                    .replacingOccurrences(of: "\r", with: "\n")
                : text
            return normalized.split(separator: "\n", omittingEmptySubsequences: false)
        }

        for segment in segments {
            switch segment {
            case .text(let run):
                let pieces = splitTextPieces(run.text)
                for (offset, piece) in pieces.enumerated() {
                    if offset > 0 {
                        lines.append(current)
                        current.removeAll(keepingCapacity: true)
                        sawExplicitNewline = true
                    }
                    if !piece.isEmpty {
                        current.append(.text(BBCodeTextRun(text: String(piece), style: run.style)))
                    }
                }

            case .smiley(let smiley):
                current.append(.smiley(smiley))

            case .mask(let mask):
                var maskItems: [BBCodeMaskItem] = []
                func flushMaskItems() {
                    guard !maskItems.isEmpty else { return }
                    current.append(.mask(BBCodeMaskRun(maskIndex: mask.maskIndex, items: maskItems)))
                    maskItems.removeAll(keepingCapacity: true)
                }
                for item in mask.items {
                    switch item {
                    case .text(let run):
                        let pieces = splitTextPieces(run.text)
                        for (offset, piece) in pieces.enumerated() {
                            if offset > 0 {
                                flushMaskItems()
                                lines.append(current)
                                current.removeAll(keepingCapacity: true)
                                sawExplicitNewline = true
                            }
                            if !piece.isEmpty {
                                maskItems.append(.text(BBCodeTextRun(text: String(piece), style: run.style)))
                            }
                        }
                    case .smiley(let smiley):
                        maskItems.append(.smiley(smiley))
                    }
                }
                flushMaskItems()
            }
        }

        if !current.isEmpty || sawExplicitNewline {
            lines.append(current)
        }
        return lines
    }

    private static func joinLogicalSegmentLines(
        _ lines: [[BBCodeInlineSegment]]
    ) -> [BBCodeInlineSegment] {
        guard !lines.isEmpty else { return [] }
        var joined: [BBCodeInlineSegment] = []
        for (index, line) in lines.enumerated() {
            if index > 0 {
                joined.append(.text(BBCodeTextRun(text: "\n", style: BBCodeInlineStyle())))
            }
            joined.append(contentsOf: line)
        }
        return joined
    }

    private static func ellipsisTrailingStyle(for segments: [BBCodeInlineSegment]) -> BBCodeInlineStyle {
        guard let last = segments.last else { return BBCodeInlineStyle() }
        switch last {
        case .text(let run):
            var style = run.style
            style.link = nil
            return style
        case .smiley, .mask:
            return BBCodeInlineStyle()
        }
    }

    private static func trimTrailingWhitespaceInSegments(
        _ segments: [BBCodeInlineSegment]
    ) -> [BBCodeInlineSegment] {
        var result = segments
        while let last = result.last {
            switch last {
            case .text(let run):
                var trimmed = run.text
                while let ch = trimmed.last, ch == " " || ch == "\t" {
                    trimmed.removeLast()
                }
                if trimmed.isEmpty {
                    result.removeLast()
                } else {
                    result[result.count - 1] = .text(BBCodeTextRun(text: trimmed, style: run.style))
                    return result
                }
            case .smiley, .mask:
                return result
            }
        }
        return result
    }

    private static func appendEllipsisToSegmentLine(
        _ segments: [BBCodeInlineSegment]
    ) -> [BBCodeInlineSegment] {
        var trimmed = trimTrailingWhitespaceInSegments(segments)
        let style = ellipsisTrailingStyle(for: trimmed)
        if case .text(let run) = trimmed.last, run.style == style {
            trimmed[trimmed.count - 1] = .text(BBCodeTextRun(text: run.text + "…", style: style))
        } else {
            trimmed.append(.text(BBCodeTextRun(text: "…", style: style)))
        }
        return trimmed
    }

    private static func dropLastGraphemeInSegments(
        _ segments: inout [BBCodeInlineSegment]
    ) -> Bool {
        while let last = segments.last {
            switch last {
            case .text(let run):
                var text = run.text
                guard !text.isEmpty else {
                    segments.removeLast()
                    continue
                }
                text.removeLast()
                if text.isEmpty {
                    segments.removeLast()
                } else {
                    segments[segments.count - 1] = .text(BBCodeTextRun(text: text, style: run.style))
                }
                return true

            case .smiley:
                segments.removeLast()
                return true

            case .mask(let mask):
                var items = mask.items
                while let tailItem = items.last {
                    switch tailItem {
                    case .text(let run):
                        var text = run.text
                        guard !text.isEmpty else {
                            items.removeLast()
                            continue
                        }
                        text.removeLast()
                        if text.isEmpty {
                            items.removeLast()
                        } else {
                            items[items.count - 1] = .text(BBCodeTextRun(text: text, style: run.style))
                        }
                        if items.isEmpty {
                            segments.removeLast()
                        } else {
                            segments[segments.count - 1] = .mask(
                                BBCodeMaskRun(maskIndex: mask.maskIndex, items: items)
                            )
                        }
                        return true
                    case .smiley:
                        items.removeLast()
                        if items.isEmpty {
                            segments.removeLast()
                        } else {
                            segments[segments.count - 1] = .mask(
                                BBCodeMaskRun(maskIndex: mask.maskIndex, items: items)
                            )
                        }
                        return true
                    }
                }
                segments.removeLast()
            }
        }
        return false
    }

    private static func fitSegmentLineWithEllipsis(
        _ lineSegments: [BBCodeInlineSegment],
        maxVisualLines: Int,
        maxWidth: CGFloat,
        textSize: ReadingTextSize,
        tracking: CGFloat,
        fontContext: Font.Context
    ) -> [BBCodeInlineSegment] {
        var working = trimTrailingWhitespaceInSegments(lineSegments)
        let fitWidth = max(1, maxWidth - 1)
        while true {
            let candidate = appendEllipsisToSegmentLine(working)
            let count = max(
                1,
                visualLineCount(
                    segments: candidate,
                    maxWidth: fitWidth,
                    textSize: textSize,
                    tracking: tracking,
                    fontContext: fontContext,
                    isRenderableSmiley: { _ in false }
                )
            )
            if count <= maxVisualLines {
                return candidate
            }
            if !dropLastGraphemeInSegments(&working) {
                return appendEllipsisToSegmentLine([])
            }
        }
    }

    private static func trimTrailingInlineWhitespace(
        in tokens: [BBCodeParagraphView.FlowToken]
    ) -> [BBCodeParagraphView.FlowToken] {
        var result = tokens
        if case .inlineSegments(let segs) = result.last {
            let trimmed = trimTrailingWhitespaceInSegments(segs)
            if trimmed.isEmpty {
                result.removeLast()
            } else {
                result[result.count - 1] = .inlineSegments(trimmed)
            }
        }
        return result
    }

    private static func appendEllipsis(
        to tokens: [BBCodeParagraphView.FlowToken]
    ) -> [BBCodeParagraphView.FlowToken] {
        var result = tokens
        if case .inlineSegments(let segs) = result.last, result.last?.maskIndex == nil {
            result[result.count - 1] = .inlineSegments(appendEllipsisToSegmentLine(segs))
        } else {
            result.append(.inlineSegments([.text(BBCodeTextRun(text: "…", style: BBCodeInlineStyle()))]))
        }
        return result
    }

    private static func dropLastInlineGrapheme(
        from tokens: inout [BBCodeParagraphView.FlowToken]
    ) -> Bool {
        guard case .inlineSegments(var segs) = tokens.last else {
            return false
        }
        guard dropLastGraphemeInSegments(&segs) else {
            tokens.removeLast()
            return false
        }
        if segs.isEmpty {
            tokens.removeLast()
        } else {
            tokens[tokens.count - 1] = .inlineSegments(segs)
        }
        return true
    }

    private static func flowLineTypographicWidth(
        _ tokens: [BBCodeParagraphView.FlowToken],
        textSize: ReadingTextSize,
        tracking: CGFloat,
        fontContext: Font.Context
    ) -> CGFloat {
        var atoms: [InlineAtom] = []
        for token in tokens {
            switch token {
            case .smiley(let smiley, let maskIndex):
                atoms.append(.renderableSmiley(smiley, maskIndex: maskIndex))
            case .inlineSegments(let segs):
                for seg in segs {
                    switch seg {
                    case .text(let run):
                        atoms.append(.text(run, maskIndex: nil))
                    case .smiley(let smiley):
                        atoms.append(.fallbackSmiley(smiley, maskIndex: nil))
                    case .mask(let mask):
                        for item in mask.items {
                            switch item {
                            case .text(let run):
                                atoms.append(.text(run, maskIndex: mask.maskIndex))
                            case .smiley(let smiley):
                                atoms.append(.fallbackSmiley(smiley, maskIndex: mask.maskIndex))
                            }
                        }
                    }
                }
            }
        }
        guard !atoms.isEmpty else { return 0 }
        let (attributed, spans, delegateBoxes) = buildMeasuredAttributedString(
            atoms: atoms,
            textSize: textSize,
            tracking: tracking,
            fontContext: fontContext
        )
        guard attributed.length > 0 else { return 0 }
        let baseFontSize = BBCodeTypography.resolvedBasePointSize(for: textSize, in: fontContext)
        let reserve = shapingWidthReserve(
            from: 0,
            to: attributed.length,
            spans: spans,
            baseFontSize: baseFontSize
        )
        return withExtendedLifetime(delegateBoxes) {
            let line = CTLineCreateWithAttributedString(attributed)
            return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)) + reserve
        }
    }

    private static func splitIntoLogicalLines(
        segments: [BBCodeInlineSegment],
        isRenderableSmiley: (BBCodeSmileyRun) -> Bool
    ) -> [[InlineAtom]] {
        guard !segments.isEmpty else { return [] }
        var lines: [[InlineAtom]] = []
        var current: [InlineAtom] = []
        var sawExplicitNewline = false

        func appendTextRun(_ run: BBCodeTextRun, maskIndex: Int?) {
            let normalized = run.text.contains("\r")
                ? run.text
                    .replacingOccurrences(of: "\r\n", with: "\n")
                    .replacingOccurrences(of: "\r", with: "\n")
                : run.text
            let pieces = normalized.split(separator: "\n", omittingEmptySubsequences: false)
            for (offset, piece) in pieces.enumerated() {
                if offset > 0 {
                    lines.append(current)
                    current.removeAll(keepingCapacity: true)
                    sawExplicitNewline = true
                }
                if !piece.isEmpty {
                    current.append(
                        .text(
                            BBCodeTextRun(text: String(piece), style: run.style),
                            maskIndex: maskIndex
                        )
                    )
                }
            }
        }

        for segment in segments {
            switch segment {
            case .text(let run):
                appendTextRun(run, maskIndex: nil)

            case .smiley(let smiley):
                if isRenderableSmiley(smiley) {
                    current.append(.renderableSmiley(smiley, maskIndex: nil))
                } else {
                    current.append(.fallbackSmiley(smiley, maskIndex: nil))
                }

            case .mask(let mask):
                for item in mask.items {
                    switch item {
                    case .text(let run):
                        appendTextRun(run, maskIndex: mask.maskIndex)
                    case .smiley(let smiley):
                        if isRenderableSmiley(smiley) {
                            current.append(.renderableSmiley(smiley, maskIndex: mask.maskIndex))
                        } else {
                            current.append(.fallbackSmiley(smiley, maskIndex: mask.maskIndex))
                        }
                    }
                }
            }
        }

        if !current.isEmpty || sawExplicitNewline {
            lines.append(current)
        }
        return lines
    }

    static func measuredTextAttributes(
        font: CTFont,
        tracking: CGFloat
    ) -> [NSAttributedString.Key: Any] {
        var attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
        ]
        if abs(tracking) > 1e-6 {
            attrs[NSAttributedString.Key(kCTTrackingAttributeName as String)] = NSNumber(value: Double(tracking))
        }
        return attrs
    }

    private static func buildMeasuredAttributedString(
        atoms: [InlineAtom],
        textSize: ReadingTextSize,
        tracking: CGFloat,
        fontContext: Font.Context
    ) -> (attributed: NSMutableAttributedString, spans: [MeasuredSpan], delegateBoxes: [SmileyRunMetricsBox]) {
        let baseFontSize = BBCodeTypography.resolvedBasePointSize(for: textSize, in: fontContext)
        let attributed = NSMutableAttributedString()
        var spans: [MeasuredSpan] = []
        var delegateBoxes: [SmileyRunMetricsBox] = []
        spans.reserveCapacity(atoms.count)

        for atom in atoms {
            let start = attributed.length
            switch atom {
            case .text(let run, _):
                let font = BBCodeTypography.measurementCTFont(
                    for: run.style,
                    textSize: textSize,
                    in: fontContext
                )
                let attrs = measuredTextAttributes(font: font, tracking: tracking)
                attributed.append(NSAttributedString(string: run.text, attributes: attrs))

            case .fallbackSmiley(let smiley, _):
                let font = BBCodeTypography.measurementCTFont(
                    for: BBCodeInlineStyle(),
                    textSize: textSize,
                    in: fontContext
                )
                let attrs = measuredTextAttributes(font: font, tracking: tracking)
                attributed.append(NSAttributedString(string: smiley.fallbackText, attributes: attrs))

            case .renderableSmiley(let smiley, _):
                let box = BBCodeSmileyMetrics.size(
                    for: smiley.scale,
                    widthRatio: smiley.widthRatio,
                    baseFontSize: baseFontSize
                )
                let metricsBox = SmileyRunMetricsBox(
                    width: box.width + BBCodeSmileyView.horizontalPadding * 2,
                    ascent: box.height * 0.85,
                    descent: box.height * 0.15
                )
                delegateBoxes.append(metricsBox)
                var attrs: [NSAttributedString.Key: Any] = [:]
                if let delegate = makeRunDelegate(for: metricsBox) {
                    attrs[NSAttributedString.Key(kCTRunDelegateAttributeName as String)] = delegate
                }
                attributed.append(NSAttributedString(string: "\u{FFFC}", attributes: attrs))
            }
            let end = attributed.length
            if end > start {
                spans.append(MeasuredSpan(utf16Start: start, utf16End: end, atom: atom))
            }
        }

        return (attributed, spans, delegateBoxes)
    }

    private static func isCJKScriptScalar(_ scalar: UnicodeScalar) -> Bool {
        switch scalar.value {
        case 0x3040...0x30FF,
             0x3400...0x4DBF,
             0x4E00...0x9FFF,
             0xAC00...0xD7AF,
             0xF900...0xFAFF,
             0x20000...0x2FA1F:
            return true
        default:
            return false
        }
    }

    private static func isCJKWideScalar(_ scalar: UnicodeScalar) -> Bool {
        if isCJKScriptScalar(scalar) {
            return true
        }
        switch scalar.value {
        case 0x3000...0x303F,
             0xFF01...0xFF60,
             0xFFE0...0xFFE6:
            return true
        default:
            return false
        }
    }

    private static func isASCIIAlnumScalar(_ scalar: UnicodeScalar) -> Bool {
        switch scalar.value {
        case 0x30...0x39, 0x41...0x5A, 0x61...0x7A:
            return true
        default:
            return false
        }
    }

    private static func cjkFallbackReservePerChar(fontPointSize: CGFloat) -> CGFloat {
        guard fontPointSize.isFinite, fontPointSize > 0 else { return 0 }
        let ratio = fontPointSize >= displayOpticalThreshold
            ? cjkDisplayFallbackWidthRatio
            : cjkTextFallbackWidthRatio
        return fontPointSize * ratio
    }

    private static func accumulateShapingReserve(
        for text: Substring,
        fontPointSize: CGFloat,
        previousScalar: inout UnicodeScalar?,
        previousFontPointSize: inout CGFloat,
        reserve: inout CGFloat
    ) {
        let perCJKChar = cjkFallbackReservePerChar(fontPointSize: fontPointSize)
        for scalar in text.unicodeScalars {
            if isCJKWideScalar(scalar) {
                reserve += perCJKChar
            }
            if let prev = previousScalar {
                let isTransition = (isCJKScriptScalar(prev) && isASCIIAlnumScalar(scalar))
                    || (isASCIIAlnumScalar(prev) && isCJKScriptScalar(scalar))
                if isTransition {
                    reserve += max(previousFontPointSize, fontPointSize) * cjkLatinSpacingRatio
                }
            }
            previousScalar = scalar
            previousFontPointSize = fontPointSize
        }
    }

    /// 补偿 CoreText 与 SwiftUI TextKit 2 之间的字体回退宽度差与中英自动间距，避免行内表情行过度塞满导致右缘裁切。
    private static func shapingWidthReserve(
        from start: Int,
        to end: Int,
        spans: [MeasuredSpan],
        baseFontSize: CGFloat
    ) -> CGFloat {
        guard end > start, baseFontSize.isFinite, baseFontSize > 0 else { return 0 }
        var reserve: CGFloat = 0
        var previousScalar: UnicodeScalar?
        var previousFontPointSize = baseFontSize

        for span in spans {
            guard span.utf16End > start else { continue }
            guard span.utf16Start < end else { break }

            let overlapStart = max(start, span.utf16Start)
            let overlapEnd = min(end, span.utf16End)
            guard overlapEnd > overlapStart else { continue }

            switch span.atom {
            case .renderableSmiley:
                previousScalar = nil

            case .fallbackSmiley(let smiley, _):
                accumulateShapingReserve(
                    for: smiley.fallbackText[...],
                    fontPointSize: baseFontSize,
                    previousScalar: &previousScalar,
                    previousFontPointSize: &previousFontPointSize,
                    reserve: &reserve
                )

            case .text(let run, _):
                let runPointSize: CGFloat = abs(run.style.sizeScale - 1.0) > 1e-6
                    ? max(1, baseFontSize * CGFloat(run.style.sizeScale))
                    : baseFontSize
                let slice: Substring
                if overlapStart == span.utf16Start && overlapEnd == span.utf16End {
                    slice = run.text[...]
                } else {
                    let localStart = overlapStart - span.utf16Start
                    let localEnd = overlapEnd - span.utf16Start
                    let startIdx = characterIndex(atUTF16Offset: localStart, in: run.text)
                    let endIdx = characterIndex(atUTF16Offset: localEnd, in: run.text)
                    guard endIdx > startIdx else { continue }
                    slice = run.text[startIdx..<endIdx]
                }
                accumulateShapingReserve(
                    for: slice,
                    fontPointSize: runPointSize,
                    previousScalar: &previousScalar,
                    previousFontPointSize: &previousFontPointSize,
                    reserve: &reserve
                )
            }
        }

        return reserve
    }

    private static func nextVisualLineEnd(
        typesetter: CTTypesetter,
        lineStart: Int,
        totalUTF16: Int,
        maxWidth: CGFloat,
        spans: [MeasuredSpan],
        baseFontSize: CGFloat
    ) -> Int {
        var count = CTTypesetterSuggestLineBreak(typesetter, lineStart, Double(maxWidth))
        if count <= 0 {
            count = CTTypesetterSuggestClusterBreak(typesetter, lineStart, Double(maxWidth))
        }
        if count <= 0 {
            count = 1
        }
        let rawEnd = min(totalUTF16, lineStart + count)
        var safeEnd = snapLineEnd(
            rawEnd,
            lineStart: lineStart,
            spans: spans,
            totalUTF16: totalUTF16
        )

        let reserve = shapingWidthReserve(
            from: lineStart,
            to: safeEnd,
            spans: spans,
            baseFontSize: baseFontSize
        )
        if reserve > 0, safeEnd > lineStart {
            let ctLine = CTTypesetterCreateLine(
                typesetter,
                CFRange(location: lineStart, length: safeEnd - lineStart)
            )
            let ctWidth = CGFloat(CTLineGetTypographicBounds(ctLine, nil, nil, nil))
            if ctWidth + reserve > maxWidth {
                let tightenedBudget = max(1, maxWidth - reserve)
                var tighterCount = CTTypesetterSuggestLineBreak(
                    typesetter,
                    lineStart,
                    Double(tightenedBudget)
                )
                if tighterCount <= 0 {
                    tighterCount = CTTypesetterSuggestClusterBreak(
                        typesetter,
                        lineStart,
                        Double(tightenedBudget)
                    )
                }
                if tighterCount > 0 {
                    let tighterRawEnd = min(totalUTF16, lineStart + tighterCount)
                    let tighterSafeEnd = snapLineEnd(
                        tighterRawEnd,
                        lineStart: lineStart,
                        spans: spans,
                        totalUTF16: totalUTF16
                    )
                    if tighterSafeEnd > lineStart, tighterSafeEnd < safeEnd {
                        safeEnd = tighterSafeEnd
                    }
                }
            }
        }

        return safeEnd
    }

    private static func wrapSmileyLogicalLineIntoPieces(
        atoms: [InlineAtom],
        maxWidth: CGFloat,
        textSize: ReadingTextSize,
        tracking: CGFloat,
        fontContext: Font.Context
    ) -> [LogicalLinePiece] {
        let baseFontSize = BBCodeTypography.resolvedBasePointSize(for: textSize, in: fontContext)
        let (attributed, spans, delegateBoxes) = buildMeasuredAttributedString(
            atoms: atoms,
            textSize: textSize,
            tracking: tracking,
            fontContext: fontContext
        )

        let totalUTF16 = attributed.length
        guard totalUTF16 > 0 else { return [] }

        let lastSmileyUTF16End = spans.last {
            if case .renderableSmiley = $0.atom { return true }
            return false
        }?.utf16End ?? 0

        return withExtendedLifetime(delegateBoxes) {
            let typesetter = CTTypesetterCreateWithAttributedString(attributed)
            var pieces: [LogicalLinePiece] = []
            var pendingPureAtoms: [InlineAtom] = []
            var lineStart = 0

            func flushPendingPureAtoms() {
                guard !pendingPureAtoms.isEmpty else { return }
                let segs = packAtomsIntoSegments(pendingPureAtoms)
                if !segs.isEmpty {
                    pieces.append(.pureText(segs))
                }
                pendingPureAtoms.removeAll(keepingCapacity: true)
            }

            while lineStart < totalUTF16 {
                if lineStart >= lastSmileyUTF16End {
                    let tailAtoms = sliceAtoms(from: lineStart, to: totalUTF16, spans: spans)
                    pendingPureAtoms.append(contentsOf: tailAtoms)
                    break
                }

                let safeEnd = nextVisualLineEnd(
                    typesetter: typesetter,
                    lineStart: lineStart,
                    totalUTF16: totalUTF16,
                    maxWidth: maxWidth,
                    spans: spans,
                    baseFontSize: baseFontSize
                )
                let sliced = sliceAtoms(from: lineStart, to: safeEnd, spans: spans)
                let containsSmiley = sliced.contains {
                    if case .renderableSmiley = $0 { return true }
                    return false
                }
                if containsSmiley {
                    flushPendingPureAtoms()
                    let tokens = packAtomsIntoTokens(sliced)
                    if !tokens.isEmpty {
                        pieces.append(.smileyLine(tokens))
                    }
                } else {
                    pendingPureAtoms.append(contentsOf: sliced)
                }
                lineStart = safeEnd
            }

            flushPendingPureAtoms()
            return pieces
        }
    }

    private static func countWrappedLines(
        atoms: [InlineAtom],
        maxWidth: CGFloat,
        textSize: ReadingTextSize,
        tracking: CGFloat,
        fontContext: Font.Context
    ) -> Int {
        let baseFontSize = BBCodeTypography.resolvedBasePointSize(for: textSize, in: fontContext)
        let (attributed, spans, delegateBoxes) = buildMeasuredAttributedString(
            atoms: atoms,
            textSize: textSize,
            tracking: tracking,
            fontContext: fontContext
        )

        let totalUTF16 = attributed.length
        guard totalUTF16 > 0 else { return 0 }

        return withExtendedLifetime(delegateBoxes) {
            let typesetter = CTTypesetterCreateWithAttributedString(attributed)
            var lineCount = 0
            var lineStart = 0

            while lineStart < totalUTF16 {
                let safeEnd = nextVisualLineEnd(
                    typesetter: typesetter,
                    lineStart: lineStart,
                    totalUTF16: totalUTF16,
                    maxWidth: maxWidth,
                    spans: spans,
                    baseFontSize: baseFontSize
                )
                lineCount += 1
                lineStart = safeEnd
            }

            return max(1, lineCount)
        }
    }

    private static func snapLineEnd(
        _ rawEnd: Int,
        lineStart: Int,
        spans: [MeasuredSpan],
        totalUTF16: Int
    ) -> Int {
        guard rawEnd < totalUTF16 else { return totalUTF16 }
        let clampedEnd = max(lineStart + 1, rawEnd)
        guard let span = spans.first(where: { clampedEnd > $0.utf16Start && clampedEnd < $0.utf16End }) else {
            return clampedEnd
        }

        switch span.atom {
        case .renderableSmiley:
            return span.utf16End

        case .fallbackSmiley:
            if span.utf16Start > lineStart {
                return span.utf16Start
            }
            return span.utf16End

        case .text(let run, _):
            let localTarget = clampedEnd - span.utf16Start
            let floorUTF16 = span.utf16Start + nearestCharacterBoundaryUTF16(
                atOrBefore: localTarget,
                in: run.text
            )
            if floorUTF16 > lineStart {
                return floorUTF16
            }
            let minLocal = max(1, (lineStart - span.utf16Start) + 1)
            let ceilUTF16 = span.utf16Start + nearestCharacterBoundaryUTF16(
                atOrAfter: minLocal,
                in: run.text
            )
            return min(totalUTF16, max(lineStart + 1, ceilUTF16))
        }
    }

    private static func sliceAtoms(
        from start: Int,
        to end: Int,
        spans: [MeasuredSpan]
    ) -> [InlineAtom] {
        guard end > start else { return [] }
        var output: [InlineAtom] = []

        for span in spans {
            guard span.utf16End > start else { continue }
            guard span.utf16Start < end else { break }

            let overlapStart = max(start, span.utf16Start)
            let overlapEnd = min(end, span.utf16End)
            guard overlapEnd > overlapStart else { continue }

            switch span.atom {
            case .renderableSmiley, .fallbackSmiley:
                output.append(span.atom)

            case .text(let run, let maskIndex):
                if overlapStart == span.utf16Start && overlapEnd == span.utf16End {
                    output.append(span.atom)
                } else {
                    let localStart = overlapStart - span.utf16Start
                    let localEnd = overlapEnd - span.utf16Start
                    let startIdx = characterIndex(atUTF16Offset: localStart, in: run.text)
                    let endIdx = characterIndex(atUTF16Offset: localEnd, in: run.text)
                    if endIdx > startIdx {
                        output.append(
                            .text(
                                BBCodeTextRun(text: String(run.text[startIdx..<endIdx]), style: run.style),
                                maskIndex: maskIndex
                            )
                        )
                    }
                }
            }
        }

        return output
    }

    private static func packAtomsIntoTokens(_ atoms: [InlineAtom]) -> [BBCodeParagraphView.FlowToken] {
        var tokens: [BBCodeParagraphView.FlowToken] = []
        var bufferedUnmaskedSegments: [BBCodeInlineSegment] = []
        var openMaskIndex: Int?
        var openMaskItems: [BBCodeMaskItem] = []

        func flushUnmasked() {
            guard !bufferedUnmaskedSegments.isEmpty else { return }
            tokens.append(.inlineSegments(bufferedUnmaskedSegments))
            bufferedUnmaskedSegments.removeAll(keepingCapacity: true)
        }

        func flushMask() {
            guard let maskIndex = openMaskIndex, !openMaskItems.isEmpty else {
                openMaskIndex = nil
                openMaskItems.removeAll(keepingCapacity: true)
                return
            }
            tokens.append(.inlineSegments([.mask(BBCodeMaskRun(maskIndex: maskIndex, items: openMaskItems))]))
            openMaskIndex = nil
            openMaskItems.removeAll(keepingCapacity: true)
        }

        for atom in atoms {
            switch atom {
            case .renderableSmiley(let smiley, let maskIndex):
                flushUnmasked()
                flushMask()
                tokens.append(.smiley(smiley, maskIndex: maskIndex))

            case .text(let run, let maskIndex):
                if let maskIndex {
                    flushUnmasked()
                    if openMaskIndex != maskIndex {
                        flushMask()
                        openMaskIndex = maskIndex
                    }
                    openMaskItems.append(.text(run))
                } else {
                    flushMask()
                    bufferedUnmaskedSegments.append(.text(run))
                }

            case .fallbackSmiley(let smiley, let maskIndex):
                if let maskIndex {
                    flushUnmasked()
                    if openMaskIndex != maskIndex {
                        flushMask()
                        openMaskIndex = maskIndex
                    }
                    openMaskItems.append(.smiley(smiley))
                } else {
                    flushMask()
                    bufferedUnmaskedSegments.append(.smiley(smiley))
                }
            }
        }

        flushUnmasked()
        flushMask()
        return tokens
    }

    private static func packAtomsIntoSegments(_ atoms: [InlineAtom]) -> [BBCodeInlineSegment] {
        var segments: [BBCodeInlineSegment] = []
        var openMaskIndex: Int?
        var openMaskItems: [BBCodeMaskItem] = []

        func flushMask() {
            guard let maskIndex = openMaskIndex, !openMaskItems.isEmpty else {
                openMaskIndex = nil
                openMaskItems.removeAll(keepingCapacity: true)
                return
            }
            segments.append(.mask(BBCodeMaskRun(maskIndex: maskIndex, items: openMaskItems)))
            openMaskIndex = nil
            openMaskItems.removeAll(keepingCapacity: true)
        }

        func appendUnmaskedText(_ run: BBCodeTextRun) {
            if case .text(let prev) = segments.last, prev.style == run.style {
                segments[segments.count - 1] = .text(
                    BBCodeTextRun(text: prev.text + run.text, style: run.style)
                )
            } else {
                segments.append(.text(run))
            }
        }

        func appendMaskText(_ run: BBCodeTextRun) {
            if case .text(let prev) = openMaskItems.last, prev.style == run.style {
                openMaskItems[openMaskItems.count - 1] = .text(
                    BBCodeTextRun(text: prev.text + run.text, style: run.style)
                )
            } else {
                openMaskItems.append(.text(run))
            }
        }

        for atom in atoms {
            switch atom {
            case .text(let run, let maskIndex):
                if let maskIndex {
                    if openMaskIndex != maskIndex {
                        flushMask()
                        openMaskIndex = maskIndex
                    }
                    appendMaskText(run)
                } else {
                    flushMask()
                    appendUnmaskedText(run)
                }

            case .fallbackSmiley(let smiley, let maskIndex),
                 .renderableSmiley(let smiley, let maskIndex):
                if let maskIndex {
                    if openMaskIndex != maskIndex {
                        flushMask()
                        openMaskIndex = maskIndex
                    }
                    openMaskItems.append(.smiley(smiley))
                } else {
                    flushMask()
                    segments.append(.smiley(smiley))
                }
            }
        }

        flushMask()
        return segments
    }

    private static func makeRunDelegate(for box: SmileyRunMetricsBox) -> CTRunDelegate? {
        var callbacks = CTRunDelegateCallbacks(
            version: kCTRunDelegateVersion1,
            dealloc: { _ in },
            getAscent: { refCon in
                Unmanaged<SmileyRunMetricsBox>.fromOpaque(refCon).takeUnretainedValue().ascent
            },
            getDescent: { refCon in
                Unmanaged<SmileyRunMetricsBox>.fromOpaque(refCon).takeUnretainedValue().descent
            },
            getWidth: { refCon in
                Unmanaged<SmileyRunMetricsBox>.fromOpaque(refCon).takeUnretainedValue().width
            }
        )
        return CTRunDelegateCreate(&callbacks, Unmanaged.passUnretained(box).toOpaque())
    }

    private static func nearestCharacterBoundaryUTF16(atOrBefore target: Int, in string: String) -> Int {
        let clamped = min(max(target, 0), string.utf16.count)
        var index = string.startIndex
        var consumed = 0
        while index < string.endIndex && consumed < clamped {
            let next = string.index(after: index)
            let step = string.utf16.distance(from: index, to: next)
            if consumed + step > clamped {
                break
            }
            consumed += step
            index = next
        }
        return consumed
    }

    private static func nearestCharacterBoundaryUTF16(atOrAfter target: Int, in string: String) -> Int {
        let clamped = min(max(target, 0), string.utf16.count)
        var index = string.startIndex
        var consumed = 0
        while index < string.endIndex && consumed < clamped {
            let next = string.index(after: index)
            consumed += string.utf16.distance(from: index, to: next)
            index = next
        }
        return consumed
    }

    private static func characterIndex(atUTF16Offset target: Int, in string: String) -> String.Index {
        let clamped = min(max(target, 0), string.utf16.count)
        var index = string.startIndex
        var consumed = 0
        while index < string.endIndex && consumed < clamped {
            let next = string.index(after: index)
            let step = string.utf16.distance(from: index, to: next)
            if consumed + step > clamped {
                break
            }
            consumed += step
            index = next
        }
        return index
    }
}

// MARK: - BBCode 图片排版几何与连续多图归组（对齐 Android BBCodeImages.kt 成熟规则）

/// 单格图片在当前栏宽下的最终排版几何；`isLong` 表示高被 `4/3` 上限截断并顶对齐裁切。
public struct BBCodeImageCell: Sendable, Equatable, Hashable {
    public let width: CGFloat
    public let height: CGFloat
    public let isLong: Bool

    public nonisolated init(width: CGFloat, height: CGFloat, isLong: Bool) {
        self.width = width
        self.height = height
        self.isLong = isLong
    }
}

/// 连续图片组排出的单行结果（同组内起止下标 `startIndex` + 各格尺寸）。
public struct BBCodeImageRow: Sendable, Equatable, Hashable {
    public let startIndex: Int
    public let cells: [BBCodeImageCell]

    public nonisolated init(startIndex: Int, cells: [BBCodeImageCell]) {
        self.startIndex = startIndex
        self.cells = cells
    }
}

/// BBCode 图片组排版纯算法：
/// - 绝不放大原图与小徽章（按自然逻辑尺寸绘制，超栏宽时等比收缩）；
/// - 连续紧凑徽章（如 GitHub / 应用商店徽章，高度 `<= badgeRowHeightCeiling`）按自然宽度同行并排、超出栏宽自然折行，绝不误裁超宽徽章；
/// - 常规多图按与栏宽一半最接近的行高等高排行；单行高度超过该行总宽 `4/3` 时顶对齐裁切并标记「长图」。
public enum BBCodeImageLayout {
    public nonisolated static let defaultUnknownRatio: CGFloat = 16.0 / 9.0
    public nonisolated static let targetRowHeightRatio: CGFloat = 0.5
    public nonisolated static let longImageMaxRatio: CGFloat = 4.0 / 3.0
    public nonisolated static let badgeRowHeightCeiling: CGFloat = 80
    public nonisolated static let defaultGap: CGFloat = 6

    public nonisolated static func rows(
        naturalSizes: [CGSize?],
        columnWidth: CGFloat,
        gap: CGFloat = defaultGap
    ) -> [BBCodeImageRow] {
        guard !naturalSizes.isEmpty, columnWidth.isFinite, columnWidth > 0 else {
            return []
        }

        let safeGap = max(0, gap.isFinite ? gap : defaultGap)
        let sizes: [CGSize?] = naturalSizes.map { raw in
            guard let raw,
                  raw.width.isFinite,
                  raw.height.isFinite,
                  raw.width > 0,
                  raw.height > 0 else {
                return nil
            }
            let ratio = raw.width / raw.height
            return ratio.isFinite && ratio > 0 ? raw : nil
        }
        let ratios: [CGFloat] = sizes.map { size in
            size.map { $0.width / $0.height } ?? defaultUnknownRatio
        }
        let targetHeight = max(1, columnWidth * targetRowHeightRatio)

        func isCompactNaturalBadge(_ size: CGSize?) -> Bool {
            guard let size else { return false }
            return size.height <= badgeRowHeightCeiling && size.width <= columnWidth
        }

        func justifiedHeight(_ first: Int, _ end: Int) -> CGFloat {
            let ratioSum = ratios[first..<end].reduce(CGFloat(0), +)
            let available = max(1, columnWidth - safeGap * CGFloat(max(0, end - first - 1)))
            return available / max(ratioSum, 1e-6)
        }

        func distance(_ first: Int, _ end: Int) -> CGFloat {
            let h = justifiedHeight(first, end)
            return abs(log(max(h, 1e-6) / targetHeight))
        }

        var rows: [BBCodeImageRow] = []
        var first = 0
        while first < sizes.count {
            if let firstSize = sizes[first], isCompactNaturalBadge(firstSize) {
                var end = first + 1
                var rowWidth = firstSize.width
                while end < sizes.count,
                      let candidate = sizes[end],
                      isCompactNaturalBadge(candidate),
                      rowWidth + safeGap + candidate.width <= columnWidth + 0.5 {
                    rowWidth += safeGap + candidate.width
                    end += 1
                }
                let cells = (first..<end).compactMap { idx -> BBCodeImageCell? in
                    guard let s = sizes[idx] else { return nil }
                    return BBCodeImageCell(width: s.width, height: s.height, isLong: false)
                }
                rows.append(BBCodeImageRow(startIndex: first, cells: cells))
                first = end
                continue
            }

            var end = first + 1
            while end < sizes.count,
                  !isCompactNaturalBadge(sizes[end]),
                  distance(first, end + 1) < distance(first, end) {
                end += 1
            }

            let naturalMinHeight = sizes[first..<end].compactMap { $0?.height }.min()
            let rawJustified = justifiedHeight(first, end)
            let drawn = naturalMinHeight.map { min(rawJustified, $0) } ?? rawJustified
            let widths = ratios[first..<end].map { drawn * $0 }
            let rowTotalWidth = widths.reduce(CGFloat(0), +) + safeGap * CGFloat(max(0, widths.count - 1))
            let cap = rowTotalWidth * longImageMaxRatio
            let isLong = drawn > cap
            let clampedHeight = min(drawn, cap)
            let cells = widths.map { width in
                BBCodeImageCell(width: width, height: clampedHeight, isLong: isLong)
            }
            rows.append(BBCodeImageRow(startIndex: first, cells: cells))
            first = end
        }
        return rows
    }
}

internal enum BBCodeRenderableBlock: Equatable {
    case block(BBCodeProjectedBlock)
    case imageGroup([BBCodeImageItem])

    var isRichBlock: Bool {
        switch self {
        case .block(let block):
            block.isRichBlock
        case .imageGroup:
            true
        }
    }

    var isImageGroup: Bool {
        if case .imageGroup = self {
            return true
        }
        return false
    }

    var leadingMaskIndex: Int? {
        switch self {
        case .block(let block):
            block.leadingMaskIndex
        case .imageGroup(let items):
            items.first?.maskIndex
        }
    }

    var trailingMaskIndex: Int? {
        switch self {
        case .block(let block):
            block.trailingMaskIndex
        case .imageGroup(let items):
            items.last?.maskIndex
        }
    }
}

internal enum BBCodeImageBlockGrouping {
    static func group(_ blocks: [BBCodeProjectedBlock]) -> [BBCodeRenderableBlock] {
        var result: [BBCodeRenderableBlock] = []
        var pendingImages: [BBCodeImageItem] = []

        func flushImages() {
            guard !pendingImages.isEmpty else { return }
            result.append(.imageGroup(pendingImages))
            pendingImages.removeAll(keepingCapacity: true)
        }

        for block in blocks {
            if case .image(let item) = block {
                pendingImages.append(item)
            } else {
                flushImages()
                result.append(.block(block))
            }
        }
        flushImages()
        return result
    }
}

/// 剧透图片遮罩叠层按格子尺寸与动态字号实测自适应降级的三档形态，杜绝窄小图或小徽章上裁字。
public enum BBCodeMaskedImageOverlayTier: Sendable, Equatable {
    case full
    case compact
    case iconOnly
}

internal enum BBCodeMaskedImageMetrics {
    static let titleText = "剧透图片"
    static let hintText = "点击查看"
    static let fullPadding: CGFloat = ChogumiSpacing.sm
    static let compactPadding: CGFloat = ChogumiSpacing.xs
    static let fullIconSide: CGFloat = 22
    static let compactIconSide: CGFloat = 18
    static let iconTitleGap: CGFloat = 6
    static let compactIconTitleGap: CGFloat = 4
    static let titleHintGap: CGFloat = 2

    static func iconOnlySide(cellWidth: CGFloat, cellHeight: CGFloat) -> CGFloat {
        let minDim = max(0, min(cellWidth, cellHeight))
        return min(compactIconSide, max(8, minDim * 0.55))
    }

    static func resolveTier(
        cellWidth: CGFloat,
        cellHeight: CGFloat,
        in fontContext: Font.Context
    ) -> BBCodeMaskedImageOverlayTier {
        guard cellWidth.isFinite, cellHeight.isFinite, cellWidth > 0, cellHeight > 0 else {
            return .iconOnly
        }
        let titleBounds = measuredTextSize(
            titleText,
            font: ChogumiTypography.meta.weight(.semibold),
            in: fontContext
        )
        let hintBounds = measuredTextSize(
            hintText,
            font: ChogumiTypography.badge,
            in: fontContext
        )

        let fullAvailWidth = cellWidth - fullPadding * 2
        let fullAvailHeight = cellHeight - fullPadding * 2
        let fullRequiredWidth = max(fullIconSide, max(titleBounds.width, hintBounds.width))
        let fullRequiredHeight = fullIconSide + iconTitleGap + titleBounds.height + titleHintGap + hintBounds.height
        if fullAvailWidth >= fullRequiredWidth && fullAvailHeight >= fullRequiredHeight {
            return .full
        }

        let compactAvailWidth = cellWidth - compactPadding * 2
        let compactAvailHeight = cellHeight - compactPadding * 2
        let compactRequiredWidth = max(compactIconSide, titleBounds.width)
        let compactRequiredHeight = compactIconSide + compactIconTitleGap + titleBounds.height
        if compactAvailWidth >= compactRequiredWidth && compactAvailHeight >= compactRequiredHeight {
            return .compact
        }

        return .iconOnly
    }

    private static func measuredTextSize(
        _ string: String,
        font: Font,
        in context: Font.Context
    ) -> CGSize {
        let ctFont = font.resolve(in: context).ctFont
        let attributed = NSAttributedString(
            string: string,
            attributes: [NSAttributedString.Key(kCTFontAttributeName as String): ctFont]
        )
        let line = CTLineCreateWithAttributedString(attributed)
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        var leading: CGFloat = 0
        let width = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, &leading))
        let height = ceil(ascent + descent + max(0, leading))
        return CGSize(width: ceil(width) + 2, height: max(1, height))
    }
}

private struct BBCodeImageGroupView: View {
    let items: [BBCodeImageItem]
    let contentKey: String
    let alignment: BBCodeAlign
    let revealSpoilers: Bool
    let expandsToFullWidth: Bool
    let availableWidth: CGFloat?
    let maskStore: BBCodeMaskRevealStore
    let aspectCache: BBCodeImageAspectRatioCache
    let mediaURLResolver: any MediaURLResolving
    let onHandleURL: @MainActor (URL) -> Void
    let onOpenImage: @MainActor (BBCodeImageItem, URL?) -> Void

    /// 限制贴内大图解码边长（覆盖 3× 视网膜屏宽），避免原图/大图动图无界解码撑爆内存。
    private static let maxDecodedPixelSize: Int = 1600
    private static let fallbackColumnWidth: CGFloat = 350

    @State private var measuredColumnWidth: CGFloat = 0
    @State private var retryAttemptsByKey: [String: Int] = [:]

    private var effectiveColumnWidth: CGFloat {
        if let availableWidth, availableWidth.isFinite, availableWidth > 1 {
            return availableWidth
        }
        if measuredColumnWidth.isFinite, measuredColumnWidth > 1 {
            return measuredColumnWidth
        }
        return Self.fallbackColumnWidth
    }

    var body: some View {
        let revealedIndices = maskStore.revealedIndices(for: contentKey)
        let resolvedItems: [(item: BBCodeImageItem, url: URL?, cacheKey: String)] = items.map { item in
            let url = mediaURLResolver.resolveBBCodeImageURL(raw: item.rawSource)
            let key = url?.absoluteString ?? item.rawSource
            return (item, url, key)
        }

        Group {
            if resolvedItems.count == 1,
               let only = resolvedItems.first,
               !only.item.isHiddenByMask(revealSpoilers: revealSpoilers, revealedIndices: revealedIndices),
               only.url == nil || aspectCache.isFailed(forKey: only.cacheKey) {
                BBCodeFailedImageBar(
                    canRetry: only.url != nil,
                    canOpenInBrowser: (only.item.linkURL ?? only.url) != nil,
                    onRetry: {
                        retryImage(forKey: only.cacheKey)
                    },
                    onOpenInBrowser: {
                        openFailedImage(only.item, resolvedURL: only.url)
                    }
                )
            } else {
                let naturalSizes: [CGSize?] = resolvedItems.map { entry in
                    if let cached = aspectCache.resolvedNaturalSize(
                        forKey: entry.cacheKey,
                        declaredWidth: entry.item.declaredWidth,
                        declaredHeight: entry.item.declaredHeight
                    ) {
                        return cached
                    }
                    if let url = entry.url,
                       let memImage = DecodedImageMemoryCache.shared.image(
                           for: url,
                           maxPixelSize: Self.maxDecodedPixelSize
                       ) {
                        return memImage.naturalPointSize
                    }
                    return nil
                }
                let rows = BBCodeImageLayout.rows(
                    naturalSizes: naturalSizes,
                    columnWidth: effectiveColumnWidth,
                    gap: BBCodeImageLayout.defaultGap
                )

                VStack(alignment: horizontalAlignment, spacing: BBCodeImageLayout.defaultGap) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                        HStack(alignment: .center, spacing: BBCodeImageLayout.defaultGap) {
                            ForEach(Array(row.cells.enumerated()), id: \.offset) { offset, cell in
                                let itemIndex = row.startIndex + offset
                                let entry = resolvedItems[itemIndex]
                                let isVector: Bool = aspectCache.isVector(forKey: entry.cacheKey) || (
                                    entry.url.flatMap {
                                        DecodedImageMemoryCache.shared.image(
                                            for: $0,
                                            maxPixelSize: Self.maxDecodedPixelSize
                                        )?.isVector
                                    } ?? false
                                )
                                let isHiddenByMask = entry.item.isHiddenByMask(
                                    revealSpoilers: revealSpoilers,
                                    revealedIndices: revealedIndices
                                )
                                BBCodeImageTileView(
                                    item: entry.item,
                                    contentKey: contentKey,
                                    resolvedURL: entry.url,
                                    cacheKey: entry.cacheKey,
                                    retryAttempt: retryAttemptsByKey[entry.cacheKey, default: 0],
                                    cell: cell,
                                    isVector: isVector,
                                    isHiddenByMask: isHiddenByMask,
                                    maxDecodedPixelSize: Self.maxDecodedPixelSize,
                                    aspectCache: aspectCache,
                                    onRevealMask: {
                                        if let maskIndex = entry.item.maskIndex {
                                            maskStore.setRevealed(
                                                true,
                                                contentKey: contentKey,
                                                maskIndex: maskIndex
                                            )
                                        }
                                    },
                                    onOpenImage: onOpenImage,
                                    onRetry: {
                                        retryImage(forKey: entry.cacheKey)
                                    },
                                    onOpenFailed: openFailedImage
                                )
                            }
                        }
                    }
                }
            }
        }
        .modifier(BBCodeImageWidthMeasurementModifier(
            expandsToFullWidth: expandsToFullWidth,
            alignment: frameAlignment,
            shouldMeasure: availableWidth == nil,
            onWidthChanged: { newWidth in
                if newWidth.isFinite, newWidth > 1, abs(newWidth - measuredColumnWidth) > 0.5 {
                    var tx = Transaction()
                    tx.disablesAnimations = true
                    withTransaction(tx) {
                        measuredColumnWidth = newWidth
                    }
                }
            }
        ))
    }

    @MainActor
    private func retryImage(forKey key: String) {
        retryAttemptsByKey[key, default: 0] &+= 1
        aspectCache.clearFailure(forKey: key)
    }

    @MainActor
    private func openFailedImage(_ item: BBCodeImageItem, resolvedURL: URL?) {
        if let target = item.linkURL ?? resolvedURL {
            onHandleURL(target)
        } else {
            onOpenImage(item, nil)
        }
    }

    private var horizontalAlignment: HorizontalAlignment {
        switch alignment {
        case .start: .leading
        case .center: .center
        case .end: .trailing
        }
    }

    private var frameAlignment: Alignment {
        switch alignment {
        case .start: .leading
        case .center: .center
        case .end: .trailing
        }
    }
}

private struct BBCodeImageWidthMeasurementModifier: ViewModifier {
    let expandsToFullWidth: Bool
    let alignment: Alignment
    let shouldMeasure: Bool
    let onWidthChanged: @MainActor (CGFloat) -> Void

    func body(content: Content) -> some View {
        let framed = Group {
            if expandsToFullWidth {
                content.frame(maxWidth: .infinity, alignment: alignment)
            } else {
                content
            }
        }
        if shouldMeasure {
            framed.onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { newWidth in
                onWidthChanged(newWidth)
            }
        } else {
            framed
        }
    }
}

private struct BBCodeImageTileView: View {
    let item: BBCodeImageItem
    let contentKey: String
    let resolvedURL: URL?
    let cacheKey: String
    let retryAttempt: Int
    let cell: BBCodeImageCell
    let isVector: Bool
    let isHiddenByMask: Bool
    let maxDecodedPixelSize: Int
    let aspectCache: BBCodeImageAspectRatioCache
    let onRevealMask: @MainActor () -> Void
    let onOpenImage: @MainActor (BBCodeImageItem, URL?) -> Void
    let onRetry: @MainActor () -> Void
    let onOpenFailed: @MainActor (BBCodeImageItem, URL?) -> Void

    @Environment(\.fontResolutionContext) private var fontResolutionContext

    private static let compactBadgeDimensionCeiling: CGFloat = 48

    private var isCompactOrVector: Bool {
        isVector || min(cell.width, cell.height) <= Self.compactBadgeDimensionCeiling
    }

    private var viewerSourceID: ChogumiTransitionSourceID? {
        guard !isHiddenByMask, item.linkURL == nil, let galleryIndex = item.galleryIndex else {
            return nil
        }
        return .imageViewer(
            surface: "bbcode",
            section: contentKey,
            itemID: "gallery:\(galleryIndex)"
        )
    }

    var body: some View {
        let photoShape = ChogumiCornerShape(radius: ChogumiRadius.sm)
        let maskShape = ChogumiCornerShape(
            radius: min(cell.width, cell.height) <= 32 ? ChogumiRadius.xs : ChogumiRadius.sm
        )
        let isFailed = resolvedURL == nil || aspectCache.isFailed(forKey: cacheKey)

        Group {
            if let resolvedURL, !isFailed {
                CachedAsyncImage(
                    url: resolvedURL,
                    maxPixelSize: maxDecodedPixelSize,
                    onImageResolved: { decoded in
                        aspectCache.record(
                            naturalSize: decoded.naturalPointSize,
                            isVector: decoded.isVector,
                            forKey: cacheKey
                        )
                    },
                    onLoadFailed: {
                        aspectCache.recordFailure(forKey: cacheKey)
                    }
                ) { image in
                    if isHiddenByMask {
                        maskedTileView(shape: maskShape)
                    } else {
                        Group {
                            if isCompactOrVector {
                                image
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: cell.width, height: cell.height)
                            } else if cell.isLong {
                                image
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: cell.width, height: cell.height, alignment: .top)
                                    .clipShape(photoShape)
                                    .overlay(
                                        photoShape.strokeBorder(
                                            ChogumiColors.strokeSubtle,
                                            lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                                        )
                                    )
                                    .overlay(alignment: .bottomTrailing) {
                                        Text(verbatim: "长图")
                                            .font(ChogumiTypography.badge.weight(.semibold))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, ChogumiSpacing.xs)
                                            .padding(.vertical, 3)
                                            .background(Color.black.opacity(0.62), in: .capsule)
                                            .padding(6)
                                            .accessibilityHidden(true)
                                    }
                            } else {
                                image
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: cell.width, height: cell.height)
                                    .clipShape(photoShape)
                                    .overlay(
                                        photoShape.strokeBorder(
                                            ChogumiColors.strokeSubtle,
                                            lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                                        )
                                    )
                            }
                        }
                        .chogumiImageViewerSource(
                            id: viewerSourceID,
                            cornerRadius: isCompactOrVector ? 0 : ChogumiRadius.sm,
                            isCircular: false,
                            contentMode: (!isCompactOrVector && cell.isLong) ? .aspectFill(verticalAlignment: .top) : .aspectFit,
                            hidesSourceDuringFlight: true
                        )
                    }
                } phasePlaceholder: { phase in
                    if isHiddenByMask {
                        maskedTileView(shape: maskShape)
                    } else {
                        switch phase {
                        case .loading:
                            photoShape
                                .fill(ChogumiColors.surface)
                                .overlay(
                                    photoShape.strokeBorder(
                                        ChogumiColors.strokeSubtle,
                                        lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                                    )
                                )
                                .frame(width: cell.width, height: cell.height)
                        case .failed:
                            failedTileView(shape: photoShape)
                        }
                    }
                }
                .id("\(cacheKey)#\(retryAttempt)")
                .contentShape(.rect)
                .onTapGesture {
                    if isHiddenByMask {
                        onRevealMask()
                    } else {
                        onOpenImage(item, resolvedURL)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(
                    Text(
                        verbatim: isHiddenByMask
                            ? "剧透图片，点击查看"
                            : (item.linkURL != nil ? "打开链接图片" : (cell.isLong ? "查看长图" : "查看图片"))
                    )
                )
                .accessibilityAddTraits(.isButton)
            } else if isHiddenByMask {
                maskedTileView(shape: maskShape)
                    .contentShape(maskShape)
                    .onTapGesture {
                        onRevealMask()
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: "剧透图片，点击查看"))
                    .accessibilityAddTraits(.isButton)
            } else {
                failedTileView(shape: photoShape)
                    .contentShape(photoShape)
                    .onTapGesture {
                        if resolvedURL != nil {
                            onRetry()
                        } else {
                            onOpenFailed(item, nil)
                        }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(
                        Text(verbatim: resolvedURL != nil ? "图片加载失败，轻点重试" : "图片链接无效，点击在浏览器打开")
                    )
                    .accessibilityAddTraits(.isButton)
            }
        }
    }

    private func maskedTileView(shape: ChogumiCornerShape) -> some View {
        let tier = BBCodeMaskedImageMetrics.resolveTier(
            cellWidth: cell.width,
            cellHeight: cell.height,
            in: fontResolutionContext
        )
        return shape
            .fill(ChogumiColors.bbCodeMaskFill)
            .overlay(
                shape.strokeBorder(
                    ChogumiColors.strokeSubtle,
                    lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                )
            )
            .overlay {
                switch tier {
                case .full:
                    VStack(spacing: 0) {
                        Image(systemName: "eye.slash")
                            .resizable()
                            .scaledToFit()
                            .fontWeight(.semibold)
                            .frame(
                                width: BBCodeMaskedImageMetrics.fullIconSide,
                                height: BBCodeMaskedImageMetrics.fullIconSide
                            )
                            .foregroundStyle(Color.white.opacity(0.92))
                            .padding(.bottom, BBCodeMaskedImageMetrics.iconTitleGap)

                        Text(verbatim: BBCodeMaskedImageMetrics.titleText)
                            .font(ChogumiTypography.meta.weight(.semibold))
                            .foregroundStyle(Color.white.opacity(0.95))
                            .lineLimit(1)
                            .padding(.bottom, BBCodeMaskedImageMetrics.titleHintGap)

                        Text(verbatim: BBCodeMaskedImageMetrics.hintText)
                            .font(ChogumiTypography.badge)
                            .foregroundStyle(Color.white.opacity(0.80))
                            .lineLimit(1)
                    }
                    .padding(BBCodeMaskedImageMetrics.fullPadding)
                    .accessibilityHidden(true)

                case .compact:
                    VStack(spacing: BBCodeMaskedImageMetrics.compactIconTitleGap) {
                        Image(systemName: "eye.slash")
                            .resizable()
                            .scaledToFit()
                            .fontWeight(.semibold)
                            .frame(
                                width: BBCodeMaskedImageMetrics.compactIconSide,
                                height: BBCodeMaskedImageMetrics.compactIconSide
                            )
                            .foregroundStyle(Color.white.opacity(0.92))

                        Text(verbatim: BBCodeMaskedImageMetrics.titleText)
                            .font(ChogumiTypography.meta.weight(.semibold))
                            .foregroundStyle(Color.white.opacity(0.95))
                            .lineLimit(1)
                    }
                    .padding(BBCodeMaskedImageMetrics.compactPadding)
                    .accessibilityHidden(true)

                case .iconOnly:
                    let side = BBCodeMaskedImageMetrics.iconOnlySide(
                        cellWidth: cell.width,
                        cellHeight: cell.height
                    )
                    Image(systemName: "eye.slash")
                        .resizable()
                        .scaledToFit()
                        .fontWeight(.semibold)
                        .frame(width: side, height: side)
                        .foregroundStyle(Color.white.opacity(0.92))
                        .accessibilityHidden(true)
                }
            }
            .frame(width: cell.width, height: cell.height)
            .clipShape(shape)
    }

    private func failedTileView(shape: ChogumiCornerShape) -> some View {
        shape
            .fill(ChogumiColors.surface)
            .overlay(
                shape.strokeBorder(
                    ChogumiColors.strokeSubtle,
                    lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                )
            )
            .overlay {
                Image(systemName: "photo.badge.exclamationmark")
                    .font(ChogumiTypography.body)
                    .foregroundStyle(ChogumiColors.inkTertiary)
                    .accessibilityHidden(true)
            }
            .frame(width: cell.width, height: cell.height)
    }
}

/// 单张图片加载失败时的紧凑小条（替代 16:9 巨型空灰框，支持原地点击重试与在浏览器打开原链接）。
private struct BBCodeFailedImageBar: View {
    let canRetry: Bool
    let canOpenInBrowser: Bool
    let onRetry: @MainActor () -> Void
    let onOpenInBrowser: @MainActor () -> Void

    var body: some View {
        let shape = ChogumiCornerShape(radius: ChogumiRadius.sm)
        HStack(spacing: 0) {
            Button {
                if canRetry {
                    onRetry()
                } else {
                    onOpenInBrowser()
                }
            } label: {
                HStack(spacing: ChogumiSpacing.xs) {
                    Image(systemName: "photo.badge.exclamationmark")
                        .font(ChogumiTypography.meta)
                        .foregroundStyle(ChogumiColors.inkSecondary)
                        .accessibilityHidden(true)

                    Text(verbatim: "图片加载失败")
                        .font(ChogumiTypography.meta.weight(.medium))
                        .foregroundStyle(ChogumiColors.inkSecondary)
                        .lineLimit(1)

                    if canRetry {
                        Text(verbatim: "重试")
                            .font(ChogumiTypography.meta.weight(.semibold))
                            .foregroundStyle(ChogumiColors.accent)
                            .lineLimit(1)
                    }
                }
                .padding(.leading, ChogumiSpacing.sm)
                .padding(.trailing, canOpenInBrowser && canRetry ? ChogumiSpacing.xs : ChogumiSpacing.sm)
                .frame(minHeight: ChogumiControlMetrics.secondaryButtonMinHeight)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: canRetry ? "图片加载失败，轻点重试" : "图片加载失败，点击在浏览器打开"))

            if canRetry, canOpenInBrowser {
                Divider()
                    .frame(height: 16)
                    .overlay(ChogumiColors.strokeSubtle)

                Button(action: onOpenInBrowser) {
                    Image(systemName: "safari")
                        .font(ChogumiTypography.meta)
                        .foregroundStyle(ChogumiColors.inkSecondary)
                        .frame(
                            minWidth: ChogumiControlMetrics.secondaryButtonMinHeight,
                            minHeight: ChogumiControlMetrics.secondaryButtonMinHeight
                        )
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: "在浏览器打开图片链接"))
            }
        }
        .background(shape.fill(ChogumiColors.surface))
        .overlay(
            shape.strokeBorder(
                ChogumiColors.strokeSubtle,
                lineWidth: ChogumiControlMetrics.strokeHairlineWidth
            )
        )
        .clipShape(shape)
    }
}

private enum BBCodeInlineFlowRole: Equatable, Sendable {
    case content(maskIndex: Int?)
    case maskBackdrop(maskIndex: Int)
}

private struct BBCodeInlineFlowRoleKey: LayoutValueKey {
    static let defaultValue: BBCodeInlineFlowRole = .content(maskIndex: nil)
}

internal enum BBCodeInlineFlowPlanner {
    struct ItemInput: Equatable, Sendable {
        let size: CGSize
        let maskIndex: Int?
    }

    struct PlacedItem: Equatable, Sendable {
        let index: Int
        let maskIndex: Int?
        let frame: CGRect
    }

    struct Result: Equatable, Sendable {
        let totalSize: CGSize
        let rowCount: Int
        let placedItems: [PlacedItem]
        let maskSpans: [Int: [CGRect]]
    }

    static let wrapTolerance: CGFloat = 0.01

    static func layout(
        items: [ItemInput],
        maxWidth: CGFloat,
        horizontalSpacing: CGFloat,
        lineSpacing: CGFloat,
        alignment: HorizontalAlignment,
        expandsToFullWidth: Bool,
        boundsOrigin: CGPoint = .zero,
        proposedWidth: CGFloat? = nil
    ) -> Result {
        struct RowEntry {
            let index: Int
            let maskIndex: Int?
            let size: CGSize
        }
        struct Row {
            var entries: [RowEntry] = []
            var width: CGFloat = 0
            var height: CGFloat = 0
        }

        var rows: [Row] = []
        var current = Row()

        for (index, item) in items.enumerated() {
            let clampedWidth = maxWidth.isFinite ? min(item.size.width, maxWidth) : item.size.width
            let size = CGSize(width: max(0, clampedWidth), height: max(0, item.size.height))
            let neededWidth = current.entries.isEmpty
                ? size.width
                : current.width + horizontalSpacing + size.width

            if !current.entries.isEmpty, maxWidth.isFinite, neededWidth > maxWidth + wrapTolerance {
                rows.append(current)
                current = Row(
                    entries: [RowEntry(index: index, maskIndex: item.maskIndex, size: size)],
                    width: size.width,
                    height: size.height
                )
            } else {
                current.entries.append(RowEntry(index: index, maskIndex: item.maskIndex, size: size))
                current.width = neededWidth
                current.height = max(current.height, size.height)
            }
        }

        if !current.entries.isEmpty {
            rows.append(current)
        }

        let totalHeight = rows.enumerated().reduce(CGFloat(0)) { sum, pair in
            sum + pair.element.height + (pair.offset > 0 ? lineSpacing : 0)
        }
        let maxRowWidth = rows.map(\.width).max() ?? 0
        let containerWidth: CGFloat = if expandsToFullWidth {
            if let proposedWidth, proposedWidth.isFinite {
                max(0, proposedWidth)
            } else if maxWidth.isFinite {
                max(0, maxWidth)
            } else {
                maxRowWidth
            }
        } else {
            maxWidth.isFinite ? min(maxRowWidth, maxWidth) : maxRowWidth
        }

        let placementWidth = maxWidth.isFinite ? maxWidth : containerWidth
        var placedItems: [PlacedItem] = []
        placedItems.reserveCapacity(items.count)
        var maskSpans: [Int: [CGRect]] = [:]
        var y = boundsOrigin.y

        for (rowIndex, row) in rows.enumerated() {
            if rowIndex > 0 {
                y += lineSpacing
            }
            let startX: CGFloat
            switch alignment {
            case .center:
                startX = boundsOrigin.x + max(0, (placementWidth - row.width) / 2)
            case .trailing:
                startX = boundsOrigin.x + max(0, placementWidth - row.width)
            default:
                startX = boundsOrigin.x
            }

            var x = startX
            var activeMaskIndex: Int?
            var activeMaskRect: CGRect?

            func flushActiveMaskSpan() {
                defer {
                    activeMaskIndex = nil
                    activeMaskRect = nil
                }
                guard let maskIndex = activeMaskIndex,
                      let rect = activeMaskRect,
                      rect.width > 0,
                      rect.height > 0 else {
                    return
                }
                maskSpans[maskIndex, default: []].append(rect)
            }

            for entry in row.entries {
                let itemY = y + (row.height - entry.size.height)
                let itemRect = CGRect(
                    x: x,
                    y: itemY,
                    width: entry.size.width,
                    height: entry.size.height
                )
                placedItems.append(
                    PlacedItem(index: entry.index, maskIndex: entry.maskIndex, frame: itemRect)
                )
                if let itemMask = entry.maskIndex {
                    if activeMaskIndex != itemMask {
                        flushActiveMaskSpan()
                        activeMaskIndex = itemMask
                    }
                    if itemRect.width > 0, itemRect.height > 0 {
                        activeMaskRect = activeMaskRect.map { $0.union(itemRect) } ?? itemRect
                    }
                } else {
                    flushActiveMaskSpan()
                }
                x += entry.size.width + horizontalSpacing
            }
            flushActiveMaskSpan()
            y += row.height
        }

        return Result(
            totalSize: CGSize(width: containerWidth, height: totalHeight),
            rowCount: rows.count,
            placedItems: placedItems,
            maskSpans: maskSpans
        )
    }
}

private struct BBCodeInlineFlowLayout: Layout {
    let horizontalSpacing: CGFloat
    let lineSpacing: CGFloat
    let alignment: HorizontalAlignment
    let expandsToFullWidth: Bool

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        let maxWidth = resolvedMaxWidth(proposal.width)
        let (inputs, _) = measureContentItems(subviews: subviews, maxWidth: maxWidth)
        let plan = BBCodeInlineFlowPlanner.layout(
            items: inputs,
            maxWidth: maxWidth,
            horizontalSpacing: horizontalSpacing,
            lineSpacing: lineSpacing,
            alignment: alignment,
            expandsToFullWidth: expandsToFullWidth,
            proposedWidth: proposal.width
        )
        return plan.totalSize
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        let maxWidth = bounds.width > 0 ? bounds.width : resolvedMaxWidth(proposal.width)
        let (inputs, contentSubviewIndices) = measureContentItems(subviews: subviews, maxWidth: maxWidth)
        let plan = BBCodeInlineFlowPlanner.layout(
            items: inputs,
            maxWidth: maxWidth,
            horizontalSpacing: horizontalSpacing,
            lineSpacing: lineSpacing,
            alignment: alignment,
            expandsToFullWidth: expandsToFullWidth,
            boundsOrigin: bounds.origin,
            proposedWidth: bounds.width > 0 ? bounds.width : proposal.width
        )

        for placed in plan.placedItems {
            let subviewIndex = contentSubviewIndices[placed.index]
            subviews[subviewIndex].place(
                at: placed.frame.origin,
                anchor: .topLeading,
                proposal: ProposedViewSize(placed.frame.size)
            )
        }

        var nextCursorByMask: [Int: Int] = [:]
        for subview in subviews {
            guard case .maskBackdrop(let maskIndex) = subview[BBCodeInlineFlowRoleKey.self] else {
                continue
            }
            let cursor = nextCursorByMask[maskIndex, default: 0]
            if let rects = plan.maskSpans[maskIndex], cursor < rects.count {
                let spanRect = rects[cursor]
                nextCursorByMask[maskIndex] = cursor + 1
                subview.place(
                    at: spanRect.origin,
                    anchor: .topLeading,
                    proposal: ProposedViewSize(spanRect.size)
                )
            } else {
                subview.place(
                    at: bounds.origin,
                    anchor: .topLeading,
                    proposal: .zero
                )
            }
        }
    }

    private func resolvedMaxWidth(_ proposedWidth: CGFloat?) -> CGFloat {
        guard let proposedWidth, proposedWidth.isFinite, proposedWidth > 0 else {
            return .infinity
        }
        return proposedWidth
    }

    private func measureContentItems(
        subviews: Subviews,
        maxWidth: CGFloat
    ) -> (inputs: [BBCodeInlineFlowPlanner.ItemInput], subviewIndices: [Int]) {
        var inputs: [BBCodeInlineFlowPlanner.ItemInput] = []
        var subviewIndices: [Int] = []
        let itemProposal = ProposedViewSize(width: maxWidth.isFinite ? maxWidth : nil, height: nil)

        for (index, subview) in subviews.enumerated() {
            guard case .content(let maskIndex) = subview[BBCodeInlineFlowRoleKey.self] else {
                continue
            }
            let measured = subview.sizeThatFits(itemProposal)
            inputs.append(BBCodeInlineFlowPlanner.ItemInput(size: measured, maskIndex: maskIndex))
            subviewIndices.append(index)
        }
        return (inputs, subviewIndices)
    }
}
