import ChogumiModel
import Foundation

/// 作品统计透视自定义模块布局仓库（本机全局、读写串行、跳过未知行且不破坏用户布局）。
public final class StatsLayoutRepository: Sendable {
    private actor Store {
        private let database: CacheDatabase
        private var subscribers: [UUID: AsyncStream<[StatsModule]>.Continuation] = [:]

        init(database: CacheDatabase) {
            self.database = database
        }

        func loadLayout() async throws -> [StatsModule] {
            let rows = try await database.statsModuleJSONRows()
            return Self.decodeLayout(from: rows)
        }

        func editUnlocked(_ change: @Sendable ([StatsModule]) -> [StatsModule]) async throws -> [StatsModule] {
            let current = try await loadLayout()
            let next = change(current)
            guard next != current else { return current }
            let encoded = try next.map { module -> String in
                let data = try JSONEncoder().encode(module)
                guard let text = String(data: data, encoding: .utf8) else {
                    throw Failure.storage
                }
                return text
            }
            try await database.replaceStatsModuleJSONRows(encoded)
            for continuation in subscribers.values {
                continuation.yield(next)
            }
            return next
        }

        func addSubscriber(id: UUID, continuation: AsyncStream<[StatsModule]>.Continuation) async {
            subscribers[id] = continuation
            let initial = (try? await loadLayout()) ?? defaultStatsLayout()
            continuation.yield(initial)
        }

        func removeSubscriber(id: UUID) {
            subscribers.removeValue(forKey: id)
        }

        private static func decodeLayout(from rows: [String]) -> [StatsModule] {
            guard !rows.isEmpty else { return defaultStatsLayout() }
            let decoder = JSONDecoder()
            var seenIds = Set<String>()
            var result: [StatsModule] = []
            for json in rows {
                guard let data = json.data(using: .utf8),
                      let module = try? decoder.decode(StatsModule.self, from: data),
                      module.data.drawings.contains(module.drawing),
                      seenIds.insert(module.id).inserted else {
                    continue
                }
                result.append(module)
            }
            return result
        }
    }

    private let store: Store
    private let editLock = AsyncSerialLock()

    public init(database: CacheDatabase) {
        self.store = Store(database: database)
    }

    public func currentLayout() async throws -> [StatsModule] {
        try await store.loadLayout()
    }

    public func observe() -> AsyncStream<[StatsModule]> {
        AsyncStream { continuation in
            let id = UUID()
            let task = Task {
                await self.store.addSubscriber(id: id, continuation: continuation)
            }
            continuation.onTermination = { _ in
                task.cancel()
                Task { await self.store.removeSubscriber(id: id) }
            }
        }
    }

    @discardableResult
    public func edit(_ change: @escaping @Sendable ([StatsModule]) -> [StatsModule]) async throws -> [StatsModule] {
        try await editLock.withLock {
            try await self.store.editUnlocked(change)
        }
    }
}
