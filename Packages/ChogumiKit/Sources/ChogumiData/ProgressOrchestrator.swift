import ChogumiModel
import Foundation

/// 逐集进度写入编排器（全应用唯一的正片进度写入口）。
///
/// 语义与服务端约束：
/// - 仅暴露状态式的「看到某一集 / 清空」（`markWatchedUpTo`），绝不用条目级 `epStatus` 推算区间；
/// - 按条目加可重入串行锁（`withSubjectLock`），保证同一作品的收藏改写与进度写严格串行；
/// - 仅对与服务端现状不同的正片按目标状态分组发批量 PATCH（固定顺序：看过 → 无记录 → 想看 → 抛弃），
///   遵守每用户 5 分钟 10 次限流；批量 PATCH 404 不回退创建收藏。
public final class ProgressOrchestrator: Sendable {
    private static let batchOrder: [EpisodeStatus] = [.done, .none, .wish, .dropped]

    @TaskLocal
    private static var heldSubjectIds: Set<Int> = []

    private actor LockTable {
        private var locks: [Int: AsyncSerialLock] = [:]

        func lock(for subjectId: Int) -> AsyncSerialLock {
            if let existing = locks[subjectId] {
                return existing
            }
            let created = AsyncSerialLock()
            locks[subjectId] = created
            return created
        }
    }

    private let episodesRepository: SubjectEpisodesRepository
    private let watchStateStore: WatchStateStore
    private let lockTable = LockTable()

    public init(
        episodesRepository: SubjectEpisodesRepository,
        watchStateStore: WatchStateStore
    ) {
        self.episodesRepository = episodesRepository
        self.watchStateStore = watchStateStore
    }

    /// 按 `subjectId` 互斥串行执行；同 Task 内可重入，防止嵌套锁死锁。
    public func withSubjectLock<T: Sendable>(
        subjectId: Int,
        action: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        if Self.heldSubjectIds.contains(subjectId) {
            return try await action()
        }
        let lock = await lockTable.lock(for: subjectId)
        return try await lock.withLock {
            var nextHeld = Self.heldSubjectIds
            nextHeld.insert(subjectId)
            return try await Self.$heldSubjectIds.withValue(nextHeld) {
                try await action()
            }
        }
    }

    /// 把逐集追踪型作品（动画、三次元）设为「看到 `target`」。
    public func markWatchedUpTo(
        subjectId: Int,
        target: EpisodeProgressTarget,
        localPublish: LocalPublish = .immediate,
        session: AccountSession
    ) async throws(CancellationError) -> Outcome<Void> {
        do {
            return try await withSubjectLock(subjectId: subjectId) {
                let episodes: [EpisodeBo]
                switch try await settled(self.episodesRepository.getEpisodes(subjectId: subjectId)) {
                case .success(let value):
                    episodes = value
                case .failed(let failure):
                    return .failed(failure)
                }

                let serverStates: [Int: EpisodeStatus]
                switch try await self.watchStateStore.fetchServerEpisodeWatchStates(
                    subjectId: subjectId,
                    expectedSession: session
                ) {
                case .success(let value):
                    serverStates = value
                case .failed(let failure):
                    return .failed(failure)
                }

                let wanted: [Int: EpisodeStatus]
                switch self.targetForWatchedUpTo(episodes: episodes, current: serverStates, target: target) {
                case .success(let value):
                    wanted = value
                case .failed(let failure):
                    return .failed(failure)
                }

                return try await self.applyWatchStates(
                    subjectId: subjectId,
                    episodes: episodes,
                    current: serverStates,
                    target: wanted,
                    localPublish: localPublish,
                    session: session
                )
            }
        } catch let cancel as CancellationError {
            throw cancel
        } catch {
            return .failed(try classifyFailure(error))
        }
    }

    /// 单次正向增量标为看过（供小组件勾选与通知「看过了」在本地已确认无退回/清空操作且条目已收藏时调用）：
    /// 直接在条目串行锁内发单次批量 `PATCH`（零全量逐集分页 `GET`），避免长篇作品单次打卡触发十几路分页拉取风暴，
    /// 也不覆盖用户在网页端已超前观看的后续剧集。
    public func markForwardEpisodesWatched(
        subjectId: Int,
        episodes: [EpisodeBo],
        episodeIds: [Int],
        target: [Int: EpisodeStatus],
        localPublish: LocalPublish = .immediate,
        session: AccountSession
    ) async throws(CancellationError) -> Outcome<Void> {
        guard !episodeIds.isEmpty else {
            return .success(())
        }
        do {
            return try await withSubjectLock(subjectId: subjectId) {
                let result = try await self.watchStateStore.updateEpisodeBatch(
                    subjectId: subjectId,
                    episodeIds: episodeIds,
                    status: .done,
                    expectedSession: session
                )
                if case .failed = result {
                    return result
                }

                let outcomeBox = WriteOutcomeBox()
                try await localPublish.publish {
                    let written = try await self.writeLocal(
                        subjectId: subjectId,
                        episodes: episodes,
                        target: target,
                        session: session
                    )
                    outcomeBox.set(written)
                }
                return outcomeBox.value
            }
        } catch let cancel as CancellationError {
            throw cancel
        } catch {
            return .failed(try classifyFailure(error))
        }
    }

    /// 状态式批量写入核心：仅对变化的正片按固定顺序分状态发批量请求，随后经 `localPublish` 写穿本地。
    public func applyWatchStates(
        subjectId: Int,
        episodes: [EpisodeBo],
        current: [Int: EpisodeStatus],
        target: [Int: EpisodeStatus],
        localPublish: LocalPublish = .immediate,
        session: AccountSession
    ) async throws(CancellationError) -> Outcome<Void> {
        do {
            return try await withSubjectLock(subjectId: subjectId) {
                let mains = EpisodeTracking.mainEpisodes(episodes)
                var groupedChanges: [EpisodeStatus: [Int]] = [:]
                for ep in mains {
                    let now = current[ep.id] ?? .none
                    let want = target[ep.id] ?? .none
                    if want != now {
                        groupedChanges[want, default: []].append(ep.id)
                    }
                }

                for status in Self.batchOrder {
                    guard let ids = groupedChanges[status], !ids.isEmpty else { continue }
                    let result = try await self.watchStateStore.updateEpisodeBatch(
                        subjectId: subjectId,
                        episodeIds: ids,
                        status: status,
                        expectedSession: session
                    )
                    if case .failed = result {
                        return result
                    }
                }

                let outcomeBox = WriteOutcomeBox()
                try await localPublish.publish {
                    let written = try await self.writeLocal(
                        subjectId: subjectId,
                        episodes: episodes,
                        target: target,
                        session: session
                    )
                    outcomeBox.set(written)
                }
                return outcomeBox.value
            }
        } catch let cancel as CancellationError {
            throw cancel
        } catch {
            return .failed(try classifyFailure(error))
        }
    }

    public func writeLocal(
        subjectId: Int,
        episodes: [EpisodeBo],
        target: [Int: EpisodeStatus],
        session: AccountSession
    ) async throws(CancellationError) -> Outcome<Void> {
        try await watchStateStore.syncEpisodeWatchStates(
            subjectId: subjectId,
            episodes: episodes,
            target: target,
            session: session
        )
    }

    /// 目标推导：目标集不在正片列表里时返回 `.failed(.badResponse)`，绝不当成清空。
    public func targetForWatchedUpTo(
        episodes: [EpisodeBo],
        current: [Int: EpisodeStatus],
        target: EpisodeProgressTarget
    ) -> Outcome<[Int: EpisodeStatus]> {
        guard let derived = EpisodeTracking.statesAfterWatchedUpTo(
            episodes: episodes,
            current: current,
            target: target
        ) else {
            return .failed(.badResponse)
        }
        return .success(derived)
    }
}

private final class WriteOutcomeBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Outcome<Void> = .success(())

    func set(_ value: Outcome<Void>) {
        lock.lock()
        stored = value
        lock.unlock()
    }

    var value: Outcome<Void> {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }
}
