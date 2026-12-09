import Foundation

/// 一类本地缓存行的淘汰阈值（过期时长 + 非受保护行上限）。
public struct CacheEvictionPolicy: Sendable, Equatable, Hashable {
    public let maxAgeMillis: Int64
    public let maxRows: Int

    public init(maxAgeMillis: Int64, maxRows: Int) {
        self.maxAgeMillis = maxAgeMillis
        self.maxRows = maxRows
    }
}

/// 参与淘汰判断的一行（主键 + 最近一次写入/触碰时刻；`0` 视为未知并立即按过期处理）。
public struct CachedRowAge<Key: Sendable & Hashable>: Sendable, Equatable {
    public let key: Key
    public let touchedAtMillis: Int64

    public init(key: Key, touchedAtMillis: Int64) {
        self.key = key
        self.touchedAtMillis = touchedAtMillis
    }
}

/// 本地缓存淘汰唯一纯函数判定：
/// 1. 受保护行永远不删且不占 `maxRows` 配额；
/// 2. 其余行超过 `maxAgeMillis` 或时刻 `<= 0` 的删除；
/// 3. 剩余新鲜行若超 `maxRows`，从最久未触碰的开始删至上限。
public func cacheEvictionVictims<Key: Sendable & Hashable>(
    rows: [CachedRowAge<Key>],
    isProtected: (Key) -> Bool,
    nowMillis: Int64,
    policy: CacheEvictionPolicy
) -> Set<Key> {
    var victims = Set<Key>()
    var fresh: [CachedRowAge<Key>] = []
    for row in rows where !isProtected(row.key) {
        if row.touchedAtMillis <= 0 || nowMillis - row.touchedAtMillis >= policy.maxAgeMillis {
            victims.insert(row.key)
        } else {
            fresh.append(row)
        }
    }
    if fresh.count > policy.maxRows {
        let sorted = fresh.sorted { $0.touchedAtMillis > $1.touchedAtMillis }
        for row in sorted.dropFirst(max(0, policy.maxRows)) {
            victims.insert(row.key)
        }
    }
    return victims
}

/// 闲置旧账号判定：当前登录账号永远不清；活跃时刻未知（`<= 0`）保守保留；其余超过 `maxIdleMillis` 清理。
public func inactiveAccounts(
    lastActiveAtMillis: [Int: Int64],
    currentAccountId: Int?,
    nowMillis: Int64,
    maxIdleMillis: Int64
) -> Set<Int> {
    var result = Set<Int>()
    for (accountId, activeAt) in lastActiveAtMillis {
        guard accountId != currentAccountId,
              activeAt > 0,
              nowMillis - activeAt >= maxIdleMillis else {
            continue
        }
        result.insert(accountId)
    }
    return result
}
