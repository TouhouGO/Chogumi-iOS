import Foundation

/// 有上限的内存缓存（LRU）：访问与写入均把键移到最近使用端，超出容量时淘汰最久未用的键。
public struct LRUCache<Key: Hashable & Sendable, Value: Sendable>: Sendable {
    public let maxCount: Int

    private var storage: [Key: Value] = [:]
    /// 按从旧到新排列的访问顺序（头部最久未用，尾部最近使用）。
    private var accessOrder: [Key] = []

    public init(maxCount: Int) {
        self.maxCount = max(0, maxCount)
    }

    public var count: Int {
        storage.count
    }

    public func peekValue(forKey key: Key) -> Value? {
        storage[key]
    }

    public mutating func value(forKey key: Key) -> Value? {
        guard let value = storage[key] else {
            return nil
        }
        touch(key)
        return value
    }

    public mutating func setValue(_ value: Value, forKey key: Key) {
        guard maxCount > 0 else { return }
        if storage[key] != nil {
            storage[key] = value
            touch(key)
            return
        }
        storage[key] = value
        accessOrder.append(key)
        while storage.count > maxCount, let oldest = accessOrder.first {
            accessOrder.removeFirst()
            storage.removeValue(forKey: oldest)
        }
    }

    public mutating func removeValue(forKey key: Key) {
        storage.removeValue(forKey: key)
        if let index = accessOrder.firstIndex(of: key) {
            accessOrder.remove(at: index)
        }
    }

    public mutating func removeAll() {
        storage.removeAll()
        accessOrder.removeAll()
    }

    public mutating func removeAll(where predicate: (Key, Value) -> Bool) {
        let keysToRemove = storage.compactMap { key, value in
            predicate(key, value) ? key : nil
        }
        for key in keysToRemove {
            removeValue(forKey: key)
        }
    }

    private mutating func touch(_ key: Key) {
        if let index = accessOrder.firstIndex(of: key) {
            accessOrder.remove(at: index)
        }
        accessOrder.append(key)
    }
}
