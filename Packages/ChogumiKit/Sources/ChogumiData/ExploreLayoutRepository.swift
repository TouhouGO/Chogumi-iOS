import ChogumiModel
import ChogumiNetwork
import Foundation

/// 探索页货架布局仓库：按分类持久保存与编辑，未保存过时返回默认布局（`defaultShelfLayout`）。
public actor ExploreLayoutRepository {
    private let database: CacheDatabase
    private var observers: [Int: [UUID: AsyncStream<[ShelfEntry]>.Continuation]] = [:]

    public init(database: CacheDatabase) {
        self.database = database
    }

    public func layout(for type: SubjectType) async throws -> [ShelfEntry] {
        guard let concrete = type.concreteOrNil else { return [] }
        return try await loadLayoutLocked(for: concrete)
    }

    public func layouts(for type: SubjectType) -> AsyncStream<[ShelfEntry]> {
        guard let concrete = type.concreteOrNil else {
            return AsyncStream { continuation in
                continuation.yield([])
                continuation.finish()
            }
        }
        let rawType = concrete.rawValue
        let id = UUID()
        let (stream, continuation) = AsyncStream<[ShelfEntry]>.makeStream()
        observers[rawType, default: [:]][id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeObserver(id: id, rawType: rawType) }
        }
        Task {
            if let initial = try? await self.loadLayoutLocked(for: concrete) {
                continuation.yield(initial)
            }
        }
        return stream
    }

    public func edit(
        type: SubjectType,
        _ change: @Sendable ([ShelfEntry]) -> [ShelfEntry]
    ) async throws {
        guard let concrete = type.concreteOrNil else { return }
        let current = try await loadLayoutLocked(for: concrete)
        let next = change(current)
        guard next != current else { return }
        let encoded = try encodeLayout(next)
        try await database.replaceExploreShelfRows(type: concrete.rawValue, entriesJSON: encoded)
        notify(rawType: concrete.rawValue, layout: next)
    }

    public func reset(type: SubjectType) async throws {
        guard let concrete = type.concreteOrNil else { return }
        try await database.deleteExploreShelfRows(type: concrete.rawValue)
        notify(rawType: concrete.rawValue, layout: defaultShelfLayout(for: concrete))
    }

    public func pin(criteria: SearchCriteria, name: String) async throws {
        guard let concrete = criteria.subjectType.concreteOrNil else {
            throw Failure.unknown
        }
        try await edit(type: concrete) { layout in
            layout.pinned(type: concrete, criteria: criteria, name: name)
        }
    }

    public func hide(type: SubjectType, id: String) async throws {
        try await edit(type: type) { $0.withHidden(id) }
    }

    public func rename(type: SubjectType, id: String, name: String) async throws {
        try await edit(type: type) { $0.withShelfName(id: id, name: name) }
    }

    private func loadLayoutLocked(for type: SubjectType) async throws -> [ShelfEntry] {
        let rows = try await database.readExploreShelfRows(type: type.rawValue)
        guard !rows.isEmpty else {
            return defaultShelfLayout(for: type)
        }
        let decoder = bangumiJSONDecoder()
        return rows.compactMap { raw in
            guard let data = raw.data(using: .utf8) else { return nil }
            return try? decoder.decode(ShelfEntry.self, from: data)
        }
    }

    private func encodeLayout(_ layout: [ShelfEntry]) throws -> [String] {
        let encoder = bangumiJSONEncoder()
        return try layout.map { entry in
            let data = try encoder.encode(entry)
            guard let text = String(data: data, encoding: .utf8) else {
                throw Failure.storage
            }
            return text
        }
    }

    private func notify(rawType: Int, layout: [ShelfEntry]) {
        guard let map = observers[rawType] else { return }
        for continuation in map.values {
            continuation.yield(layout)
        }
    }

    private func removeObserver(id: UUID, rawType: Int) {
        observers[rawType]?.removeValue(forKey: id)
        if observers[rawType]?.isEmpty == true {
            observers.removeValue(forKey: rawType)
        }
    }
}
