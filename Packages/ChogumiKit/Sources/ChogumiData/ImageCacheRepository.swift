import ChogumiModel
import ChogumiNetwork
import CryptoKit
import Foundation
import Synchronization

/// 候选列表图片加载的命中结果：携带实际命中的地址与原始图片字节。
public struct CachedImage: Sendable, Equatable {
    public let url: URL
    public let data: Data

    public init(url: URL, data: Data) {
        self.url = url
        self.data = data
    }
}

/// 两级图片缓存仓库（有界字节内存 LRU + `Library/Caches/ChogumiImages` 有界字节磁盘 LRU）。
///
/// - 全部网络请求经注入的 `HTTPTransport` 发出，不触碰 `URLSession.shared`；
/// - 发往 `https://api.bgm.tv` 的图片请求（如 `/v0/users/{username}/avatar`）附带开放接口 `User-Agent`，
///   防止被服务端返回 403 拒绝；跳转后的图床地址自动跟随；
/// - `api.bgm.tv` 等可变别名地址（如用户名头像跳转接口）不落持久化磁盘缓存，仅在内存缓存按 TTL（默认 10 分钟）暂存；
///   普通图床响应携带有限 `Cache-Control: max-age` 时在内存与磁盘两级持久化过期时刻（跨重启生效），
///   `no-store` / `no-cache` / `max-age=0` 跳过两级缓存，防止更换头像或有限期资源长期命中陈旧图片；
/// - 并发请求同一地址经 `SharedFetch` 合并为单次往返；
/// - 提供同步内存命中查询，便于界面在拉取高清图期间立即渲染已缓存的缩略图占位。
public final class ImageCacheRepository: Sendable {
    public static let defaultMemoryCapacityBytes: Int = 64 * 1024 * 1024
    public static let defaultDiskCapacityBytes: Int = 250 * 1024 * 1024
    public static let defaultMutableImageTTLMillis: Int64 = CacheTTL.userProfileMillis
    public static let defaultCacheDirectoryName = "ChogumiImages"

    private struct CacheDirective: Sendable, Equatable {
        let allowMemory: Bool
        let allowDisk: Bool
        let ttlMillis: Int64?
    }

    private let transport: any HTTPTransport
    private let apiUserAgent: String
    private let clock: any AppClock
    private let mutableImageTTLMillis: Int64
    private let maxTransientRetries: Int
    private let memoryCache: MemoryImageCache
    private let diskStore: DiskImageStore
    private let inFlight = SharedFetch<String, Data>()

    public init(
        transport: any HTTPTransport,
        apiUserAgent: String,
        diskDirectoryURL: URL? = nil,
        memoryCapacityBytes: Int = ImageCacheRepository.defaultMemoryCapacityBytes,
        diskCapacityBytes: Int = ImageCacheRepository.defaultDiskCapacityBytes,
        mutableImageTTLMillis: Int64 = ImageCacheRepository.defaultMutableImageTTLMillis,
        clock: any AppClock = SystemClock(),
        maxTransientRetries: Int = 1
    ) {
        self.transport = transport
        self.apiUserAgent = apiUserAgent.trimmingCharacters(in: .whitespacesAndNewlines)
        self.clock = clock
        self.mutableImageTTLMillis = max(0, mutableImageTTLMillis)
        self.maxTransientRetries = max(0, maxTransientRetries)
        self.memoryCache = MemoryImageCache(maxBytes: max(0, memoryCapacityBytes))
        self.diskStore = DiskImageStore(
            explicitDirectoryURL: diskDirectoryURL,
            maxBytes: max(0, diskCapacityBytes),
            clock: clock
        )
    }

    /// 默认磁盘缓存目录：`Library/Caches/ChogumiImages`。
    public static func defaultDiskDirectoryURL() throws -> URL {
        let cachesDir = try FileManager.default.url(
            for: .cachesDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        return cachesDir.appending(path: defaultCacheDirectoryName, directoryHint: .isDirectory)
    }

    /// 同步读取内存缓存并刷新 LRU 活跃顺序，供界面无闪烁展示已命中图片（自动剔除过期条目）。
    public func cachedMemoryData(for url: URL) -> Data? {
        memoryCache.value(forKey: url.absoluteString, nowMillis: clock.nowMillis())
    }

    /// 按候选顺序同步查找内存缓存中的首个未过期命中字节（如高/中/小画质封面与肖像占位回退）。
    public func firstCachedMemoryData(in candidates: [URL]) -> Data? {
        guard !candidates.isEmpty else { return nil }
        return memoryCache.firstValue(inKeys: candidates.map(\.absoluteString), nowMillis: clock.nowMillis())
    }

    /// 按候选顺序异步查找首个已缓存在内存或磁盘中的未过期图片字节（绝不发起网络请求），用于内存淘汰后的低清占位回退。
    public func firstCachedData(in candidates: [URL]) async -> Data? {
        guard !candidates.isEmpty else { return nil }
        if let memoryHit = firstCachedMemoryData(in: candidates) {
            return memoryHit
        }
        var seen: Set<String> = []
        for url in candidates {
            if Task.isCancelled { return nil }
            let key = url.absoluteString
            guard seen.insert(key).inserted, !Self.isMutableImageURL(url) else {
                continue
            }
            if let diskHit = await diskStore.read(forKey: key) {
                return diskHit.data
            }
        }
        return nil
    }

    /// 当前内存缓存已占用字节数（剔除已过期条目后统计）。
    public func memoryCacheBytes() -> Int {
        memoryCache.totalBytes(nowMillis: clock.nowMillis())
    }

    /// 立即清空内存缓存。
    public func clearMemoryCache() {
        memoryCache.clear()
    }

    /// 统计磁盘缓存当前占用字节数（目录尚不存在时返回 0）。
    public func diskCacheBytes() async -> Int {
        await diskStore.totalBytes()
    }

    /// 清空磁盘缓存文件（目录尚不存在时静默成功）。
    public func clearDiskCache() async {
        await diskStore.clear()
    }

    /// 加载单张图片：依次查内存、磁盘（可变地址跳过持久化磁盘），未命中则经 `SharedFetch` 单飞走网络拉取并按缓存策略回填。
    public func load(url: URL) async throws(CancellationError) -> Outcome<Data> {
        if Task.isCancelled {
            throw CancellationError()
        }
        let key = url.absoluteString
        let isMutable = Self.isMutableImageURL(url)
        if let hit = memoryCache.value(forKey: key, nowMillis: clock.nowMillis()) {
            return .success(hit)
        }

        return try await outcomeOf {
            try await self.inFlight.fetch(for: key) {
                try Task.checkCancellation()
                if let hit = self.memoryCache.value(forKey: key, nowMillis: self.clock.nowMillis()) {
                    return hit
                }

                if !isMutable {
                    let memoryGenBeforeDisk = self.memoryCache.currentGeneration()
                    if let diskHit = await self.diskStore.read(forKey: key) {
                        self.memoryCache.set(
                            diskHit.data,
                            forKey: key,
                            expiresAtMillis: diskHit.expiresAtMillis,
                            nowMillis: self.clock.nowMillis(),
                            expectedGeneration: memoryGenBeforeDisk
                        )
                        return diskHit.data
                    }
                }

                let memoryGenBeforeNetwork = self.memoryCache.currentGeneration()
                let diskGenBeforeNetwork = isMutable ? 0 : await self.diskStore.currentGeneration()
                let (fetchedData, response) = try await self.fetchFromNetwork(url: url)

                let directive = Self.resolveCacheDirective(
                    isMutableURL: isMutable,
                    response: response,
                    mutableTTLMillis: self.mutableImageTTLMillis
                )
                let completedAt = self.clock.nowMillis()
                let expiresAt = directive.ttlMillis.map { ttl -> Int64 in
                    let (sum, overflow) = completedAt.addingReportingOverflow(ttl)
                    return overflow ? Int64.max : sum
                }
                if directive.allowMemory {
                    self.memoryCache.set(
                        fetchedData,
                        forKey: key,
                        expiresAtMillis: expiresAt,
                        nowMillis: completedAt,
                        expectedGeneration: memoryGenBeforeNetwork
                    )
                }
                if directive.allowDisk {
                    await self.diskStore.write(
                        fetchedData,
                        forKey: key,
                        expiresAtMillis: expiresAt,
                        expectedGeneration: diskGenBeforeNetwork
                    )
                }
                return fetchedData
            }
        }
    }

    /// 按候选顺序依次尝试加载（如封面多画质或备用图床列表），命中首个有效图片即返回；
    /// 全部失败时返回最后一次失败原因，空列表返回 `.failed(.badResponse)`。
    public func loadFirstAvailable(
        in candidates: [URL]
    ) async throws(CancellationError) -> Outcome<CachedImage> {
        var seen: Set<String> = []
        var uniqueCandidates: [URL] = []
        uniqueCandidates.reserveCapacity(candidates.count)
        for url in candidates where seen.insert(url.absoluteString).inserted {
            uniqueCandidates.append(url)
        }
        guard !uniqueCandidates.isEmpty else {
            return .failed(.badResponse)
        }

        var lastFailure: Failure = .badResponse
        for candidate in uniqueCandidates {
            if Task.isCancelled {
                throw CancellationError()
            }
            switch try await load(url: candidate) {
            case .success(let data):
                return .success(CachedImage(url: candidate, data: data))
            case .failed(let failure):
                lastFailure = failure
            }
        }
        return .failed(lastFailure)
    }

    internal func inFlightWaiterCount(for url: URL) async -> Int {
        await inFlight.activeWaiterCount(for: url.absoluteString)
    }

    internal static func cacheFileName(for url: URL) -> String {
        cacheFileName(forKey: url.absoluteString)
    }

    internal static func cacheFileName(forKey key: String) -> String {
        let digest = SHA256.hash(data: Data(key.utf8))
        return digest.map { byte in
            let high = hexDigits[Int(byte >> 4)]
            let low = hexDigits[Int(byte & 0x0F)]
            return "\(high)\(low)"
        }.joined()
    }

    internal static func shouldAttachAPIUserAgent(for url: URL) -> Bool {
        guard url.scheme?.lowercased() == BangumiSite.apiV0BaseURL.scheme?.lowercased(),
              url.host?.lowercased() == BangumiSite.apiV0BaseURL.host?.lowercased() else {
            return false
        }
        if let port = url.port, port != 443 {
            return false
        }
        return true
    }

    /// `api.bgm.tv` 上的图片/头像端点属于服务端跳转别名（目标文件会随用户改头像或条目标图更新而变化）。
    internal static func isMutableImageURL(_ url: URL) -> Bool {
        url.host?.lowercased() == BangumiSite.apiV0BaseURL.host?.lowercased()
    }

    private static func resolveCacheDirective(
        isMutableURL: Bool,
        response: HTTPURLResponse,
        mutableTTLMillis: Int64
    ) -> CacheDirective {
        let header = parseCacheControl(response.value(forHTTPHeaderField: "Cache-Control"))
        if header.noStore || header.noCache || header.maxAgeMillis == 0 {
            return CacheDirective(allowMemory: false, allowDisk: false, ttlMillis: nil)
        }

        if isMutableURL {
            let effectiveTTL: Int64
            if let headerMaxAge = header.maxAgeMillis {
                effectiveTTL = min(mutableTTLMillis, headerMaxAge)
            } else {
                effectiveTTL = mutableTTLMillis
            }
            guard effectiveTTL > 0 else {
                return CacheDirective(allowMemory: false, allowDisk: false, ttlMillis: nil)
            }
            return CacheDirective(allowMemory: true, allowDisk: false, ttlMillis: effectiveTTL)
        }

        if let headerMaxAge = header.maxAgeMillis {
            return CacheDirective(allowMemory: true, allowDisk: true, ttlMillis: headerMaxAge)
        }

        return CacheDirective(allowMemory: true, allowDisk: true, ttlMillis: nil)
    }

    private static func parseCacheControl(_ raw: String?) -> (noStore: Bool, noCache: Bool, maxAgeMillis: Int64?) {
        guard let raw, !raw.isEmpty else {
            return (false, false, nil)
        }
        var noStore = false
        var noCache = false
        var maxAgeMillis: Int64?

        for part in raw.split(separator: ",") {
            let token = part.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if token == "no-store" {
                noStore = true
            } else if token == "no-cache" || token.hasPrefix("no-cache=") {
                noCache = true
            } else if token.hasPrefix("max-age=") {
                let rawValue = token
                    .dropFirst("max-age=".count)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
                if let seconds = Int64(rawValue) {
                    if seconds <= 0 {
                        maxAgeMillis = 0
                    } else if seconds > Int64.max / 1000 {
                        maxAgeMillis = Int64.max
                    } else {
                        maxAgeMillis = seconds * 1000
                    }
                }
            }
        }
        return (noStore, noCache, maxAgeMillis)
    }

    private func fetchFromNetwork(url: URL) async throws -> (data: Data, response: HTTPURLResponse) {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.cachePolicy = .reloadIgnoringLocalCacheData
        if Self.shouldAttachAPIUserAgent(for: url), !apiUserAgent.isEmpty {
            request.setValue(apiUserAgent, forHTTPHeaderField: "User-Agent")
        }

        var attempt = 0
        while true {
            try Task.checkCancellation()
            do {
                let (data, response) = try await transport.perform(request, followRedirects: true)
                guard (200...299).contains(response.statusCode) else {
                    throw HTTPStatusError(statusCode: response.statusCode, body: data)
                }
                guard !data.isEmpty else {
                    throw Failure.badResponse
                }
                return (data, response)
            } catch {
                if error is CancellationError {
                    throw error
                }
                if let urlError = error as? URLError, urlError.code == .cancelled, Task.isCancelled {
                    throw CancellationError()
                }
                guard attempt < maxTransientRetries,
                      FailureMapper.isRetryableNetworkError(error) else {
                    throw error
                }
                attempt += 1
            }
        }
    }

    private static let hexDigits: [Character] = Array("0123456789abcdef")
}

// MARK: - 内存有界字节 LRU 缓存

private final class MemoryImageCache: Sendable {
    private struct Node: Sendable {
        var value: Data
        var expiresAtMillis: Int64?
        var prev: String?
        var next: String?
    }

    private struct State: Sendable {
        let maxBytes: Int
        var totalBytes: Int = 0
        var generation: Int64 = 0
        var nodes: [String: Node] = [:]
        /// 双向链表头部：最久未使用；尾部：最近使用。
        var head: String?
        var tail: String?

        mutating func value(forKey key: String, nowMillis: Int64) -> Data? {
            guard let node = nodes[key] else {
                return nil
            }
            if let expiresAt = node.expiresAtMillis, nowMillis >= expiresAt {
                remove(key)
                return nil
            }
            moveToTail(key)
            return node.value
        }

        mutating func set(
            _ data: Data,
            forKey key: String,
            expiresAtMillis: Int64?,
            nowMillis: Int64,
            expectedGeneration: Int64
        ) {
            guard generation == expectedGeneration else { return }
            if let expiresAt = expiresAtMillis, nowMillis >= expiresAt {
                remove(key)
                return
            }
            guard maxBytes > 0, data.count <= maxBytes else {
                remove(key)
                return
            }

            if var existing = nodes[key] {
                totalBytes -= existing.value.count
                existing.value = data
                existing.expiresAtMillis = expiresAtMillis
                nodes[key] = existing
                totalBytes += data.count
                moveToTail(key)
            } else {
                let node = Node(value: data, expiresAtMillis: expiresAtMillis, prev: tail, next: nil)
                if let currentTail = tail {
                    nodes[currentTail]?.next = key
                } else {
                    head = key
                }
                tail = key
                nodes[key] = node
                totalBytes += data.count
            }

            if totalBytes > maxBytes {
                purgeExpired(nowMillis: nowMillis)
            }
            while totalBytes > maxBytes, let oldest = head {
                remove(oldest)
            }
        }

        mutating func purgeExpired(nowMillis: Int64) {
            let expiredKeys = nodes.compactMap { key, node -> String? in
                guard let expiresAt = node.expiresAtMillis, nowMillis >= expiresAt else { return nil }
                return key
            }
            for key in expiredKeys {
                remove(key)
            }
        }

        mutating func clear() {
            generation &+= 1
            nodes.removeAll()
            head = nil
            tail = nil
            totalBytes = 0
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
            totalBytes -= node.value.count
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

    init(maxBytes: Int) {
        self.state = Mutex(State(maxBytes: maxBytes))
    }

    func currentGeneration() -> Int64 {
        state.withLock { $0.generation }
    }

    func totalBytes(nowMillis: Int64) -> Int {
        state.withLock { state in
            state.purgeExpired(nowMillis: nowMillis)
            return state.totalBytes
        }
    }

    func value(forKey key: String, nowMillis: Int64) -> Data? {
        state.withLock { $0.value(forKey: key, nowMillis: nowMillis) }
    }

    func firstValue(inKeys keys: [String], nowMillis: Int64) -> Data? {
        state.withLock { state in
            for key in keys {
                if let data = state.value(forKey: key, nowMillis: nowMillis) {
                    return data
                }
            }
            return nil
        }
    }

    func set(
        _ data: Data,
        forKey key: String,
        expiresAtMillis: Int64?,
        nowMillis: Int64,
        expectedGeneration: Int64
    ) {
        state.withLock {
            $0.set(
                data,
                forKey: key,
                expiresAtMillis: expiresAtMillis,
                nowMillis: nowMillis,
                expectedGeneration: expectedGeneration
            )
        }
    }

    func clear() {
        state.withLock { $0.clear() }
    }
}

// MARK: - 磁盘有界字节 LRU 缓存

private actor DiskImageStore {
    private static let expirationIndexFileName = ".expires.json"

    private struct Entry {
        var size: Int
        var modifiedAtMillis: Int64
        var expiresAtMillis: Int64?
        var accessOrder: UInt64
    }

    private let explicitDirectoryURL: URL?
    private let maxBytes: Int
    private let clock: any AppClock

    private var resolvedDirectoryURL: URL?
    private var entries: [String: Entry] = [:]
    private var cachedTotalBytes: Int = 0
    private var indexLoaded = false
    private var generation: Int64 = 0
    private var sequenceCounter: UInt64 = 0

    init(explicitDirectoryURL: URL?, maxBytes: Int, clock: any AppClock) {
        self.explicitDirectoryURL = explicitDirectoryURL
        self.maxBytes = maxBytes
        self.clock = clock
    }

    func currentGeneration() -> Int64 {
        generation
    }

    func read(forKey key: String) -> (data: Data, expiresAtMillis: Int64?)? {
        guard maxBytes > 0, let dir = directoryURLIfAvailable() else {
            return nil
        }
        ensureIndexLoaded(in: dir)

        let fileName = ImageCacheRepository.cacheFileName(forKey: key)
        let fileURL = dir.appending(path: fileName, directoryHint: .notDirectory)
        let nowMillis = clock.nowMillis()

        if let expiresAt = entries[fileName]?.expiresAtMillis, nowMillis >= expiresAt {
            try? FileManager.default.removeItem(at: fileURL)
            removeIndexEntry(fileName: fileName)
            saveExpirations(in: dir)
            return nil
        }
        guard FileManager.default.fileExists(atPath: fileURL.path(percentEncoded: false)) else {
            let hadExpiration = entries[fileName]?.expiresAtMillis != nil
            removeIndexEntry(fileName: fileName)
            if hadExpiration {
                saveExpirations(in: dir)
            }
            return nil
        }
        guard let data = try? Data(contentsOf: fileURL), !data.isEmpty else {
            let hadExpiration = entries[fileName]?.expiresAtMillis != nil
            try? FileManager.default.removeItem(at: fileURL)
            removeIndexEntry(fileName: fileName)
            if hadExpiration {
                saveExpirations(in: dir)
            }
            return nil
        }

        let expiresAt = entries[fileName]?.expiresAtMillis
        let modifiedDate = Date(timeIntervalSince1970: Double(nowMillis) / 1000.0)
        var values = URLResourceValues()
        values.contentModificationDate = modifiedDate
        var mutableURL = fileURL
        try? mutableURL.setResourceValues(values)

        upsertIndexEntry(
            fileName: fileName,
            size: data.count,
            modifiedAtMillis: nowMillis,
            expiresAtMillis: expiresAt
        )
        return (data, expiresAt)
    }

    func write(_ data: Data, forKey key: String, expiresAtMillis: Int64?, expectedGeneration: Int64) {
        guard generation == expectedGeneration, maxBytes > 0, !data.isEmpty else {
            return
        }
        guard let dir = prepareDirectoryURL() else {
            return
        }
        ensureIndexLoaded(in: dir)

        let fileName = ImageCacheRepository.cacheFileName(forKey: key)
        let fileURL = dir.appending(path: fileName, directoryHint: .notDirectory)
        let nowMillis = clock.nowMillis()
        let previousExpiration = entries[fileName]?.expiresAtMillis

        if let expiresAtMillis, nowMillis >= expiresAtMillis {
            try? FileManager.default.removeItem(at: fileURL)
            removeIndexEntry(fileName: fileName)
            if previousExpiration != nil {
                saveExpirations(in: dir)
            }
            return
        }

        // 单张图片超过整个磁盘预算时，清理该键可能残留的旧文件，不清空其他有效缓存。
        guard data.count <= maxBytes else {
            try? FileManager.default.removeItem(at: fileURL)
            removeIndexEntry(fileName: fileName)
            if previousExpiration != nil {
                saveExpirations(in: dir)
            }
            return
        }

        do {
            try data.write(to: fileURL, options: [.atomic])
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            values.contentModificationDate = Date(timeIntervalSince1970: Double(nowMillis) / 1000.0)
            var mutableURL = fileURL
            try mutableURL.setResourceValues(values)

            upsertIndexEntry(
                fileName: fileName,
                size: data.count,
                modifiedAtMillis: nowMillis,
                expiresAtMillis: expiresAtMillis
            )
            let removedExpired = purgeExpired(in: dir, nowMillis: nowMillis, protecting: fileName)
            let evictedExpiring = evictIfNeeded(in: dir, protecting: fileName)
            if previousExpiration != expiresAtMillis || removedExpired || evictedExpiring {
                saveExpirations(in: dir)
            }
        } catch {
            // 磁盘写入为尽最大努力的本地缓存，失败不阻断本次已下载图片的返回。
        }
    }

    func totalBytes() -> Int {
        guard let dir = directoryURLIfAvailable() else {
            return 0
        }
        reloadIndex(in: dir)
        return cachedTotalBytes
    }

    func clear() {
        generation &+= 1
        entries.removeAll()
        cachedTotalBytes = 0
        indexLoaded = true

        guard let dir = directoryURLIfAvailable(),
              FileManager.default.fileExists(atPath: dir.path(percentEncoded: false)) else {
            return
        }
        let expirationFile = dir.appending(path: Self.expirationIndexFileName, directoryHint: .notDirectory)
        try? FileManager.default.removeItem(at: expirationFile)
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return
        }
        for item in items {
            try? FileManager.default.removeItem(at: item)
        }
    }

    private func directoryURLIfAvailable() -> URL? {
        if let resolvedDirectoryURL {
            return resolvedDirectoryURL
        }
        if let explicitDirectoryURL {
            resolvedDirectoryURL = explicitDirectoryURL
            return explicitDirectoryURL
        }
        guard let defaultDir = try? ImageCacheRepository.defaultDiskDirectoryURL() else {
            return nil
        }
        resolvedDirectoryURL = defaultDir
        return defaultDir
    }

    private func prepareDirectoryURL() -> URL? {
        guard let dir = directoryURLIfAvailable() else {
            return nil
        }
        do {
            if !FileManager.default.fileExists(atPath: dir.path(percentEncoded: false)) {
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            }
            var dirValues = URLResourceValues()
            dirValues.isExcludedFromBackup = true
            var mutableDir = dir
            try mutableDir.setResourceValues(dirValues)
            return dir
        } catch {
            return nil
        }
    }

    private func ensureIndexLoaded(in directory: URL) {
        guard !indexLoaded else { return }
        reloadIndex(in: directory)
    }

    private func reloadIndex(in directory: URL) {
        entries.removeAll()
        cachedTotalBytes = 0
        indexLoaded = true

        guard FileManager.default.fileExists(atPath: directory.path(percentEncoded: false)),
              let urls = try? FileManager.default.contentsOfDirectory(
                  at: directory,
                  includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey],
                  options: [.skipsHiddenFiles]
              ) else {
            return
        }

        let persistedExpirations = loadExpirations(in: directory)
        let nowMillis = clock.nowMillis()
        var discoveredNames = Set<String>()
        var expiredAny = false

        for url in urls {
            guard let values = try? url.resourceValues(
                forKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]
            ),
                  values.isRegularFile == true else {
                continue
            }
            let fileName = url.lastPathComponent
            let expiresAt = persistedExpirations[fileName]
            if let expiresAt, nowMillis >= expiresAt {
                try? FileManager.default.removeItem(at: url)
                expiredAny = true
                continue
            }
            let size = max(0, values.fileSize ?? 0)
            let modifiedMillis: Int64
            if let modifiedDate = values.contentModificationDate {
                modifiedMillis = Int64((modifiedDate.timeIntervalSince1970 * 1000.0).rounded(.towardZero))
            } else {
                modifiedMillis = 0
            }
            discoveredNames.insert(fileName)
            entries[fileName] = Entry(
                size: size,
                modifiedAtMillis: modifiedMillis,
                expiresAtMillis: expiresAt,
                accessOrder: 0
            )
            cachedTotalBytes += size
        }

        let hasOrphanedMetadata = persistedExpirations.keys.contains { !discoveredNames.contains($0) }
        if expiredAny || hasOrphanedMetadata {
            saveExpirations(in: directory)
        }
    }

    private func upsertIndexEntry(
        fileName: String,
        size: Int,
        modifiedAtMillis: Int64,
        expiresAtMillis: Int64?
    ) {
        if let existing = entries[fileName] {
            cachedTotalBytes -= existing.size
        }
        sequenceCounter &+= 1
        entries[fileName] = Entry(
            size: size,
            modifiedAtMillis: modifiedAtMillis,
            expiresAtMillis: expiresAtMillis,
            accessOrder: sequenceCounter
        )
        cachedTotalBytes += size
    }

    private func removeIndexEntry(fileName: String) {
        if let existing = entries.removeValue(forKey: fileName) {
            cachedTotalBytes -= existing.size
        }
    }

    @discardableResult
    private func purgeExpired(in directory: URL, nowMillis: Int64, protecting newestFileName: String) -> Bool {
        let expiredKeys = entries.compactMap { fileName, entry -> String? in
            guard fileName != newestFileName,
                  let expiresAt = entry.expiresAtMillis,
                  nowMillis >= expiresAt else {
                return nil
            }
            return fileName
        }
        var removedAny = false
        for fileName in expiredKeys {
            let fileURL = directory.appending(path: fileName, directoryHint: .notDirectory)
            do {
                try FileManager.default.removeItem(at: fileURL)
                removeIndexEntry(fileName: fileName)
                removedAny = true
            } catch CocoaError.fileNoSuchFile {
                removeIndexEntry(fileName: fileName)
                removedAny = true
            } catch {
                // 删除失败时保留索引记录，避免低估实际磁盘占用。
            }
        }
        return removedAny
    }

    @discardableResult
    private func evictIfNeeded(in directory: URL, protecting newestFileName: String) -> Bool {
        guard cachedTotalBytes > maxBytes else { return false }

        let candidates = entries
            .filter { $0.key != newestFileName }
            .sorted { lhs, rhs in
                if lhs.value.modifiedAtMillis != rhs.value.modifiedAtMillis {
                    return lhs.value.modifiedAtMillis < rhs.value.modifiedAtMillis
                }
                if lhs.value.accessOrder != rhs.value.accessOrder {
                    return lhs.value.accessOrder < rhs.value.accessOrder
                }
                return lhs.key < rhs.key
            }

        var removedExpiring = false
        for (fileName, entry) in candidates {
            guard cachedTotalBytes > maxBytes else { break }
            let fileURL = directory.appending(path: fileName, directoryHint: .notDirectory)
            do {
                try FileManager.default.removeItem(at: fileURL)
                entries.removeValue(forKey: fileName)
                cachedTotalBytes -= entry.size
                if entry.expiresAtMillis != nil {
                    removedExpiring = true
                }
            } catch CocoaError.fileNoSuchFile {
                entries.removeValue(forKey: fileName)
                cachedTotalBytes -= entry.size
                if entry.expiresAtMillis != nil {
                    removedExpiring = true
                }
            } catch {
                // 删除失败时保留索引记录，避免低估实际磁盘占用。
            }
        }
        return removedExpiring
    }

    private func loadExpirations(in directory: URL) -> [String: Int64] {
        let metaURL = directory.appending(path: Self.expirationIndexFileName, directoryHint: .notDirectory)
        guard let data = try? Data(contentsOf: metaURL),
              let decoded = try? JSONDecoder().decode([String: Int64].self, from: data) else {
            return [:]
        }
        return decoded
    }

    private func saveExpirations(in directory: URL) {
        let metaURL = directory.appending(path: Self.expirationIndexFileName, directoryHint: .notDirectory)
        var map: [String: Int64] = [:]
        for (fileName, entry) in entries {
            if let expiresAt = entry.expiresAtMillis {
                map[fileName] = expiresAt
            }
        }
        if map.isEmpty {
            try? FileManager.default.removeItem(at: metaURL)
            return
        }
        do {
            let data = try JSONEncoder().encode(map)
            try data.write(to: metaURL, options: [.atomic])
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var mutableURL = metaURL
            try mutableURL.setResourceValues(values)
        } catch {
            // 元数据写入为尽最大努力操作。
        }
    }
}
