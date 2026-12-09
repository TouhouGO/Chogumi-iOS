import ChogumiModel
import ChogumiNetwork
import Foundation
import Synchronization

/// 按账号分区的社交名单（好友 / 绝交）本地快照。
public struct StoredSocialListEntry: Codable, Sendable, Equatable {
    public let ids: [Int]
    public let fetchedAtMillis: Int64

    public init(ids: [Int], fetchedAtMillis: Int64) {
        self.ids = ids
        self.fetchedAtMillis = fetchedAtMillis
    }
}

/// 社交名单持久化后端协议（物理独立于 SQLite 缓存，与令牌同目录并排除系统备份）。
public protocol SocialListStorageBackend: Sendable {
    func loadAll() throws -> [String: StoredSocialListEntry]
    func saveAll(_ map: [String: StoredSocialListEntry]) throws
}

public struct FileSocialListBackend: SocialListStorageBackend {
    private let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public static func defaultFileURL(filename: String) throws -> URL {
        let baseDir = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        return baseDir
            .appending(path: "ChogumiAuth", directoryHint: .isDirectory)
            .appending(path: filename)
    }

    public func loadAll() throws -> [String: StoredSocialListEntry] {
        guard FileManager.default.fileExists(atPath: fileURL.path(percentEncoded: false)) else {
            return [:]
        }
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch {
            throw Failure.storage
        }
        return (try? bangumiJSONDecoder().decode([String: StoredSocialListEntry].self, from: data)) ?? [:]
    }

    public func saveAll(_ map: [String: StoredSocialListEntry]) throws {
        do {
            let parent = fileURL.deletingLastPathComponent()
            if !FileManager.default.fileExists(atPath: parent.path(percentEncoded: false)) {
                try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
                var dirValues = URLResourceValues()
                dirValues.isExcludedFromBackup = true
                var mutableParent = parent
                try mutableParent.setResourceValues(dirValues)
            }
            let data = try bangumiJSONEncoder().encode(map)
            try data.write(to: fileURL, options: [.atomic])
            var fileValues = URLResourceValues()
            fileValues.isExcludedFromBackup = true
            var mutableURL = fileURL
            try mutableURL.setResourceValues(fileValues)
        } catch {
            throw Failure.storage
        }
    }
}

public final class InMemorySocialListBackend: SocialListStorageBackend {
    private struct State: Sendable {
        var map: [String: StoredSocialListEntry]
        var loadError: (any Error)?
        var saveError: (any Error)?
    }

    private let state: Mutex<State>

    public init(initial: [String: StoredSocialListEntry] = [:]) {
        self.state = Mutex(State(map: initial, loadError: nil, saveError: nil))
    }

    public func setLoadError(_ error: (any Error)?) {
        state.withLock { $0.loadError = error }
    }

    public func setSaveError(_ error: (any Error)?) {
        state.withLock { $0.saveError = error }
    }

    public func loadAll() throws -> [String: StoredSocialListEntry] {
        try state.withLock { state in
            if let error = state.loadError { throw error }
            return state.map
        }
    }

    public func saveAll(_ map: [String: StoredSocialListEntry]) throws {
        try state.withLock { state in
            if let error = state.saveError { throw error }
            state.map = map
        }
    }
}

/// 内部可观察按账号名单存储：变更时广播给订阅同一 `userId` 的流。
actor ObservableSocialListStore {
    private let backend: any SocialListStorageBackend
    private var cache: [String: StoredSocialListEntry]?
    private var continuations: [Int: [UUID: AsyncStream<StoredSocialListEntry>.Continuation]] = [:]

    init(backend: any SocialListStorageBackend) {
        self.backend = backend
    }

    func entry(for userId: Int) throws -> StoredSocialListEntry? {
        try ensureLoaded()[String(userId)]
    }

    func save(userId: Int, entry: StoredSocialListEntry) throws {
        var map = try ensureLoaded()
        map[String(userId)] = entry
        do {
            try backend.saveAll(map)
        } catch let failure as Failure {
            throw failure
        } catch {
            throw Failure.storage
        }
        cache = map
        if let subs = continuations[userId] {
            for continuation in subs.values {
                continuation.yield(entry)
            }
        }
    }

    func observe(userId: Int) throws -> AsyncStream<StoredSocialListEntry> {
        let initial = try entry(for: userId)
        let id = UUID()
        let (stream, continuation) = AsyncStream<StoredSocialListEntry>.makeStream()
        continuations[userId, default: [:]][id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeContinuation(userId: userId, id: id) }
        }
        if let initial {
            continuation.yield(initial)
        }
        return stream
    }

    private func removeContinuation(userId: Int, id: UUID) {
        continuations[userId]?.removeValue(forKey: id)
        if continuations[userId]?.isEmpty == true {
            continuations.removeValue(forKey: userId)
        }
    }

    private func ensureLoaded() throws -> [String: StoredSocialListEntry] {
        if let cache {
            return cache
        }
        let loaded: [String: StoredSocialListEntry]
        do {
            loaded = try backend.loadAll()
        } catch let failure as Failure {
            throw failure
        } catch {
            throw Failure.storage
        }
        cache = loaded
        return loaded
    }
}

/// 按会话令牌串行防乱序且相邻去重的流发射门控（供 `FriendsRepository` / `BlocklistRepository` / `UserRepository` 复用）。
internal final class SessionGatedEmitter<Value: Equatable & Sendable>: Sendable {
    private struct State: Sendable {
        var token: Int = 0
        var last: Value?
    }

    private let state = Mutex(State())
    private let continuation: AsyncStream<Value>.Continuation

    init(continuation: AsyncStream<Value>.Continuation) {
        self.continuation = continuation
    }

    func nextSessionToken() -> Int {
        state.withLock { state in
            state.token += 1
            return state.token
        }
    }

    func emit(_ value: Value, token: Int) {
        let shouldYield = state.withLock { state -> Bool in
            guard state.token == token, state.last != value else { return false }
            state.last = value
            return true
        }
        if shouldYield {
            continuation.yield(value)
        }
    }
}
