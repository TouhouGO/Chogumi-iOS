import ChogumiModel
import Foundation

/// 提供账号最近一次全量同步时刻（供缓存清理识别闲置旧账号）。
public protocol SyncActivityProviding: Sendable {
    func lastSyncedAtMillis(accountId: Int) async -> Int64?
}

/// 启动后后台执行一次本地缓存淘汰：旧账号进度、未受保护条目及从属章节/子模块、过期子模块（收藏作品阵容受保护）、搜索第一页与用户资料。
public final class LocalCacheJanitor: Sendable {
    private static let dayMillis: Int64 = 86_400_000

    public static let subjectsPolicy = CacheEvictionPolicy(maxAgeMillis: 30 * dayMillis, maxRows: 3_000)
    public static let sectionsPolicy = CacheEvictionPolicy(
        maxAgeMillis: 30 * dayMillis,
        maxRows: SubjectSectionKey.allCases.count * 3_000
    )
    public static let searchFirstPagesPolicy = CacheEvictionPolicy(maxAgeMillis: 7 * dayMillis, maxRows: 200)
    public static let usersPolicy = CacheEvictionPolicy(maxAgeMillis: 30 * dayMillis, maxRows: 1_000)
    public static let accountMaxIdleMillis: Int64 = 90 * dayMillis

    private let database: CacheDatabase
    private let tokenStore: TokenStore
    private let syncActivity: (any SyncActivityProviding)?
    private let clock: any AppClock

    public init(
        database: CacheDatabase,
        tokenStore: TokenStore,
        syncActivity: (any SyncActivityProviding)? = nil,
        clock: any AppClock = SystemClock()
    ) {
        self.database = database
        self.tokenStore = tokenStore
        self.syncActivity = syncActivity
        self.clock = clock
    }

    /// 尽力而为地执行一轮缓存清理；出错返回 `.failed` 而不向上抛。
    @discardableResult
    public func runOnce() async throws(CancellationError) -> Outcome<Void> {
        try await outcomeOf {
            try await self.evict()
        }
    }

    /// 执行一次原子事务淘汰。
    public func evict() async throws {
        let now = clock.nowMillis()
        let session = try await tokenStore.session()
        let currentAccountId = session.isAuthenticated ? session.userId : nil
        let accounts = try await database.accountsWithProgressData()
        var extraActivity: [Int: Int64] = [:]
        if let syncActivity {
            for accountId in accounts {
                extraActivity[accountId] = await syncActivity.lastSyncedAtMillis(accountId: accountId)
            }
        }

        // 与身份替换共用锁，收集活动期间若已换号则整轮放弃。
        try await tokenStore.commitForSession(session) { [extraActivity] in
            try await self.database.runEvictionTransaction(
                currentAccountId: currentAccountId,
                accounts: accounts,
                syncedAtByAccount: extraActivity,
                nowMillis: now,
                accountMaxIdleMillis: Self.accountMaxIdleMillis,
                subjectsPolicy: Self.subjectsPolicy,
                sectionsPolicy: Self.sectionsPolicy,
                searchFirstPagesPolicy: Self.searchFirstPagesPolicy,
                usersPolicy: Self.usersPolicy
            )
        }
    }
}
