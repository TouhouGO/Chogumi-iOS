import ChogumiModel
import ChogumiNetwork
import Foundation
import Synchronization

/// 放送时刻表（bangumi-data）仓库：
/// - 6 小时 TTL + ETag / 304 协商，减少重复下载；
/// - 拉取失败保留旧表并进入 15 分钟退避，不打扰主流程；
/// - 同一 `subjectId` 重复录入时取 `begin` 更晚的一条（修正记录）。
public final class AiringTimeRepository: Sendable {
    public static let refreshTTLMillis: Int64 = 6 * 60 * 60 * 1000
    public static let failureBackoffMillis: Int64 = 15 * 60 * 1000
    private static let bangumiSiteKey = "bangumi"

    private let api: BangumiDataAPI
    private let database: CacheDatabase
    private let clock: any AppClock
    private let refreshLock = AsyncSerialLock()
    private let changeSubscribers = Mutex<[UUID: AsyncStream<Void>.Continuation]>([:])

    public init(
        api: BangumiDataAPI,
        database: CacheDatabase,
        clock: any AppClock = SystemClock()
    ) {
        self.api = api
        self.database = database
        self.clock = clock
    }

    /// 订阅放送时刻表更新事件（每次拉取到新时刻表落库后广播一次）。
    public func observeLocalChanges() -> AsyncStream<Void> {
        AsyncStream { continuation in
            let id = UUID()
            self.changeSubscribers.withLock { $0[id] = continuation }
            continuation.onTermination = { [weak self] _ in
                self?.changeSubscribers.withLock { _ = $0.removeValue(forKey: id) }
            }
        }
    }

    public func cachedBroadcastStarts() async throws(CancellationError) -> Outcome<[Int: Int64]> {
        try await storageOutcomeOf {
            try await self.database.airingBroadcastStarts()
        }
    }

    /// 若距离上次成功超过 6 小时且距离上次尝试超过 15 分钟则刷新；并发调用在锁内二次检查只发一轮。
    @discardableResult
    public func refreshIfStale() async throws(CancellationError) -> Outcome<Void> {
        try await outcomeOf {
            try await self.refreshLock.withLock {
                let meta = try await self.database.airingTimeMeta() ?? AiringTimeMetaRecord()
                let now = self.clock.nowMillis()
                guard Self.isDue(meta: meta, nowMillis: now) else { return }

                let fetched = try await outcomeOf {
                    try await self.api.getData(etag: meta.etag)
                }
                switch fetched {
                case .failed(let failure):
                    try await self.database.upsertAiringTimeMeta(
                        AiringTimeMetaRecord(
                            refreshedAtMillis: meta.refreshedAtMillis,
                            attemptedAtMillis: now,
                            etag: meta.etag
                        )
                    )
                    throw failure
                case .success(let result):
                    switch result {
                    case .notModified:
                        try await self.database.upsertAiringTimeMeta(
                            AiringTimeMetaRecord(
                                refreshedAtMillis: now,
                                attemptedAtMillis: now,
                                etag: meta.etag
                            )
                        )
                    case .fresh(let items, let etag):
                        let starts = Self.extractBroadcastStarts(from: items)
                        try await self.database.replaceAiringTimes(
                            starts,
                            meta: AiringTimeMetaRecord(
                                refreshedAtMillis: now,
                                attemptedAtMillis: now,
                                etag: etag
                            )
                        )
                        self.broadcastLocalChange()
                    }
                }
            }
        }
    }

    private func broadcastLocalChange() {
        let continuations = changeSubscribers.withLock { Array($0.values) }
        for continuation in continuations {
            continuation.yield(())
        }
    }

    public static func isDue(meta: AiringTimeMetaRecord, nowMillis: Int64) -> Bool {
        CacheTTL.isCacheStale(cachedAtMillis: meta.refreshedAtMillis, ttlMillis: refreshTTLMillis, nowMillis: nowMillis) &&
            CacheTTL.isCacheStale(cachedAtMillis: meta.attemptedAtMillis, ttlMillis: failureBackoffMillis, nowMillis: nowMillis)
    }

    /// 过滤出有 bgm.tv 条目 id 且按周播出（`P7D`）的条目；同条目多次出现时保留 `begin` 较晚者。
    public static func extractBroadcastStarts(from items: [BangumiDataItemDTO]) -> [Int: Int64] {
        var latestBegin: [Int: String] = [:]
        var starts: [Int: Int64] = [:]
        for item in items {
            guard let idString = item.sites.first(where: { $0.site == bangumiSiteKey })?.id,
                  let subjectId = Int(idString),
                  let startMillis = weeklyBroadcastStart(of: item.broadcast) else {
                continue
            }
            if let previous = latestBegin[subjectId], item.begin <= previous {
                continue
            }
            latestBegin[subjectId] = item.begin
            starts[subjectId] = startMillis
        }
        return starts
    }
}
