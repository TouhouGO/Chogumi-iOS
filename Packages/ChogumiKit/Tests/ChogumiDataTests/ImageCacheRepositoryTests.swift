@testable import ChogumiData
import ChogumiModel
import ChogumiNetwork
import Foundation
import Synchronization
import XCTest

private final class MutableImageTestClock: AppClock {
    private let current: Mutex<Int64>

    init(initialMillis: Int64) {
        self.current = Mutex(initialMillis)
    }

    func nowMillis() -> Int64 {
        current.withLock { $0 }
    }

    func set(_ millis: Int64) {
        current.withLock { $0 = millis }
    }
}

private struct RecordedImageRequest: Sendable {
    let urlRequest: URLRequest
    let followRedirects: Bool
}

private final class ImageStubTransport: HTTPTransport {
    typealias Handler = @Sendable (URLRequest, Bool, Int) async throws -> (Data, HTTPURLResponse)

    private struct State: Sendable {
        var requests: [RecordedImageRequest] = []
    }

    private let state = Mutex(State())
    private let handler: Handler

    init(handler: @escaping Handler) {
        self.handler = handler
    }

    var recordedRequests: [RecordedImageRequest] {
        state.withLock { $0.requests }
    }

    func perform(_ request: URLRequest, followRedirects: Bool) async throws -> (Data, HTTPURLResponse) {
        let index = state.withLock { state in
            let current = state.requests.count
            state.requests.append(RecordedImageRequest(urlRequest: request, followRedirects: followRedirects))
            return current
        }
        return try await handler(request, followRedirects, index)
    }

    static func response(url: URL, status: Int) -> HTTPURLResponse {
        HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!
    }
}

final class ImageCacheRepositoryTests: XCTestCase {
    private func makeTempDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appending(path: "chogumi-image-cache-\(UUID().uuidString)", directoryHint: .isDirectory)
    }

    func testApiBgmTVRequestsAttachUserAgentWhileOtherHostsDoNot() async throws {
        let dir = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let userAgent = NetworkConstants.apiUserAgent(appVersion: "1.2.3")
        let transport = ImageStubTransport { request, _, _ in
            (Data([0x89, 0x50, 0x4E, 0x47]), ImageStubTransport.response(url: request.url!, status: 200))
        }
        let repo = ImageCacheRepository(
            transport: transport,
            apiUserAgent: userAgent,
            diskDirectoryURL: dir
        )

        let avatarURL = URL(string: "https://api.bgm.tv/v0/users/sai/avatar?type=large")!
        let upperHostAvatarURL = URL(string: "https://API.BGM.TV/v0/users/foo/avatar?type=small")!
        let coverURL = URL(string: "https://lain.bgm.tv/pic/cover/l/01/02/345.jpg")!
        let smileyURL = URL(string: "https://bgm.tv/img/smiles/tv/01.gif")!
        let spoofedHostURL = URL(string: "https://api.bgm.tv.example.com/pic.jpg")!
        let plainHTTPURL = URL(string: "http://api.bgm.tv/v0/users/sai/avatar?type=large")!

        for url in [avatarURL, upperHostAvatarURL, coverURL, smileyURL, spoofedHostURL, plainHTTPURL] {
            let outcome = try await repo.load(url: url)
            XCTAssertEqual(outcome, .success(Data([0x89, 0x50, 0x4E, 0x47])))
        }

        let requests = transport.recordedRequests
        XCTAssertEqual(requests.count, 6)
        XCTAssertTrue(requests.allSatisfy(\.followRedirects))
        XCTAssertTrue(requests.allSatisfy { $0.urlRequest.value(forHTTPHeaderField: "Authorization") == nil })

        XCTAssertEqual(requests[0].urlRequest.value(forHTTPHeaderField: "User-Agent"), userAgent)
        XCTAssertEqual(requests[1].urlRequest.value(forHTTPHeaderField: "User-Agent"), userAgent)
        XCTAssertNil(requests[2].urlRequest.value(forHTTPHeaderField: "User-Agent"))
        XCTAssertNil(requests[3].urlRequest.value(forHTTPHeaderField: "User-Agent"))
        XCTAssertNil(requests[4].urlRequest.value(forHTTPHeaderField: "User-Agent"))
        XCTAssertNil(requests[5].urlRequest.value(forHTTPHeaderField: "User-Agent"))
    }

    func testTwoTierCacheHitsBackupExclusionAndSHA256Filenames() async throws {
        let defaultDir = try ImageCacheRepository.defaultDiskDirectoryURL()
        XCTAssertEqual(defaultDir.lastPathComponent, ImageCacheRepository.defaultCacheDirectoryName)
        XCTAssertEqual(defaultDir.deletingLastPathComponent().lastPathComponent, "Caches")

        let dir = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let imageURL = URL(string: "https://lain.bgm.tv/pic/cover/l/aa/bb/12345.jpg?size=large")!
        let payload = Data("fake-jpeg-bytes-0123456789".utf8)
        let transport = ImageStubTransport { request, _, _ in
            (payload, ImageStubTransport.response(url: request.url!, status: 200))
        }
        let repo = ImageCacheRepository(
            transport: transport,
            apiUserAgent: NetworkConstants.apiUserAgent(appVersion: "1.0.0"),
            diskDirectoryURL: dir
        )

        XCTAssertNil(repo.cachedMemoryData(for: imageURL))
        let first = try await repo.load(url: imageURL)
        XCTAssertEqual(first, .success(payload))
        XCTAssertEqual(transport.recordedRequests.count, 1)
        XCTAssertEqual(repo.cachedMemoryData(for: imageURL), payload)
        XCTAssertEqual(repo.memoryCacheBytes(), payload.count)

        // 命中内存缓存时不发网络请求。
        let memoryHit = try await repo.load(url: imageURL)
        XCTAssertEqual(memoryHit, .success(payload))
        XCTAssertEqual(transport.recordedRequests.count, 1)

        // 验证磁盘文件名为 64 位小写十六进制 SHA-256，且目录与文件均排除云备份。
        let expectedFileName = ImageCacheRepository.cacheFileName(for: imageURL)
        XCTAssertEqual(expectedFileName.count, 64)
        XCTAssertTrue(expectedFileName.allSatisfy { ("0"..."9").contains($0) || ("a"..."f").contains($0) })
        let fileURL = dir.appending(path: expectedFileName, directoryHint: .notDirectory)
        XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.path(percentEncoded: false)))

        let dirValues = try dir.resourceValues(forKeys: [.isExcludedFromBackupKey])
        XCTAssertEqual(dirValues.isExcludedFromBackup, true)
        let fileValues = try fileURL.resourceValues(forKeys: [.isExcludedFromBackupKey])
        XCTAssertEqual(fileValues.isExcludedFromBackup, true)
        let diskBytes = await repo.diskCacheBytes()
        XCTAssertEqual(diskBytes, payload.count)

        // 清空内存后应命中磁盘并回填内存，依然零网络请求。
        repo.clearMemoryCache()
        XCTAssertNil(repo.cachedMemoryData(for: imageURL))
        XCTAssertEqual(repo.memoryCacheBytes(), 0)

        let diskHit = try await repo.load(url: imageURL)
        XCTAssertEqual(diskHit, .success(payload))
        XCTAssertEqual(transport.recordedRequests.count, 1)
        XCTAssertEqual(repo.cachedMemoryData(for: imageURL), payload)

        // 模拟重启：全新仓库实例指向同一目录仍可直接命中磁盘。
        let coldTransport = ImageStubTransport { _, _, _ in
            XCTFail("Cold restart should hit disk cache without touching network")
            throw URLError(.notConnectedToInternet)
        }
        let restartedRepo = ImageCacheRepository(
            transport: coldTransport,
            apiUserAgent: NetworkConstants.apiUserAgent(appVersion: "1.0.0"),
            diskDirectoryURL: dir
        )
        let coldDiskHit = try await restartedRepo.load(url: imageURL)
        XCTAssertEqual(coldDiskHit, .success(payload))
    }

    func testMemoryCacheBoundedByteBudgetAndLRUEviction() async throws {
        let dir = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let urlA = URL(string: "https://lain.bgm.tv/a.jpg")!
        let urlB = URL(string: "https://lain.bgm.tv/b.jpg")!
        let urlC = URL(string: "https://lain.bgm.tv/c.jpg")!
        let urlOversized = URL(string: "https://lain.bgm.tv/huge.jpg")!

        let payloads: [URL: Data] = [
            urlA: Data(repeating: 0x0A, count: 4),
            urlB: Data(repeating: 0x0B, count: 4),
            urlC: Data(repeating: 0x0C, count: 4),
            urlOversized: Data(repeating: 0xFF, count: 12),
        ]

        let transport = ImageStubTransport { request, _, _ in
            let url = request.url!
            return (payloads[url]!, ImageStubTransport.response(url: url, status: 200))
        }
        let repo = ImageCacheRepository(
            transport: transport,
            apiUserAgent: "Chogumi/1.0",
            diskDirectoryURL: dir,
            memoryCapacityBytes: 10,
            diskCapacityBytes: 0
        )

        _ = try await repo.load(url: urlA)
        _ = try await repo.load(url: urlB)
        XCTAssertEqual(repo.memoryCacheBytes(), 8)

        // 访问 A 刷新活跃顺序，使 B 成为最久未用。
        XCTAssertEqual(repo.cachedMemoryData(for: urlA), payloads[urlA])

        // 写入 C（4B）超过 10B 上限，应淘汰 B、保留 A 与 C。
        _ = try await repo.load(url: urlC)
        XCTAssertEqual(repo.memoryCacheBytes(), 8)
        XCTAssertNil(repo.cachedMemoryData(for: urlB))
        XCTAssertEqual(repo.cachedMemoryData(for: urlA), payloads[urlA])
        XCTAssertEqual(repo.cachedMemoryData(for: urlC), payloads[urlC])

        // 超过总预算的单张大图直接返回但不冲掉已缓存的 A 与 C。
        let hugeOutcome = try await repo.load(url: urlOversized)
        XCTAssertEqual(hugeOutcome, .success(payloads[urlOversized]!))
        XCTAssertNil(repo.cachedMemoryData(for: urlOversized))
        XCTAssertEqual(repo.memoryCacheBytes(), 8)
        XCTAssertEqual(repo.cachedMemoryData(for: urlA), payloads[urlA])
        XCTAssertEqual(repo.cachedMemoryData(for: urlC), payloads[urlC])
    }

    func testDiskCacheBoundedByteBudgetAndDeterministicLRUEviction() async throws {
        let dir = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let clock = MutableImageTestClock(initialMillis: 10_000)
        let urlA = URL(string: "https://lain.bgm.tv/disk-a.jpg")!
        let urlB = URL(string: "https://lain.bgm.tv/disk-b.jpg")!
        let urlC = URL(string: "https://lain.bgm.tv/disk-c.jpg")!
        let urlOversized = URL(string: "https://lain.bgm.tv/disk-huge.jpg")!

        let payloads: [URL: Data] = [
            urlA: Data(repeating: 0x11, count: 4),
            urlB: Data(repeating: 0x22, count: 4),
            urlC: Data(repeating: 0x33, count: 4),
            urlOversized: Data(repeating: 0x44, count: 16),
        ]

        let transport = ImageStubTransport { request, _, _ in
            let url = request.url!
            return (payloads[url]!, ImageStubTransport.response(url: url, status: 200))
        }
        let repo = ImageCacheRepository(
            transport: transport,
            apiUserAgent: "Chogumi/1.0",
            diskDirectoryURL: dir,
            memoryCapacityBytes: 100,
            diskCapacityBytes: 10,
            clock: clock
        )

        clock.set(10_000)
        _ = try await repo.load(url: urlA)
        clock.set(20_000)
        _ = try await repo.load(url: urlB)
        let bytesBeforeEvict = await repo.diskCacheBytes()
        XCTAssertEqual(bytesBeforeEvict, 8)

        // 清空内存并通过磁盘命中刷新 A 的修改时间至 30_000，使 B（20_000）成为最旧项。
        repo.clearMemoryCache()
        clock.set(30_000)
        let refreshedA = try await repo.load(url: urlA)
        XCTAssertEqual(refreshedA, .success(payloads[urlA]!))
        XCTAssertEqual(transport.recordedRequests.count, 2)

        // 写入 C（40_000）触发磁盘淘汰：应淘汰 B，保留 A 与 C。
        clock.set(40_000)
        _ = try await repo.load(url: urlC)
        let bytesAfterEvict = await repo.diskCacheBytes()
        XCTAssertEqual(bytesAfterEvict, 8)

        // 写入超预算大图不写入磁盘，也不清空 A 与 C。
        clock.set(50_000)
        let hugeOutcome = try await repo.load(url: urlOversized)
        XCTAssertEqual(hugeOutcome, .success(payloads[urlOversized]!))
        let bytesAfterHuge = await repo.diskCacheBytes()
        XCTAssertEqual(bytesAfterHuge, 8)

        // 验证磁盘上的真实留存：A、C 存在，B 与 oversized 不存在。
        let pathA = dir.appending(path: ImageCacheRepository.cacheFileName(for: urlA)).path(percentEncoded: false)
        let pathB = dir.appending(path: ImageCacheRepository.cacheFileName(for: urlB)).path(percentEncoded: false)
        let pathC = dir.appending(path: ImageCacheRepository.cacheFileName(for: urlC)).path(percentEncoded: false)
        let pathHuge = dir.appending(path: ImageCacheRepository.cacheFileName(for: urlOversized)).path(percentEncoded: false)
        XCTAssertTrue(FileManager.default.fileExists(atPath: pathA))
        XCTAssertFalse(FileManager.default.fileExists(atPath: pathB))
        XCTAssertTrue(FileManager.default.fileExists(atPath: pathC))
        XCTAssertFalse(FileManager.default.fileExists(atPath: pathHuge))
    }

    func testConcurrentLoadsDeduplicateViaSharedFetchAndRecoverOnLeaderCancellation() async throws {
        let dir = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let targetURL = URL(string: "https://lain.bgm.tv/shared.jpg")!
        let payload = Data("coalesced-image".utf8)

        // 1. 三个并发请求合并为一次网络往返。
        let gate = Mutex<CheckedContinuation<Void, Never>?>(nil)
        let requestStarted = Mutex(false)
        let dedupTransport = ImageStubTransport { request, _, _ in
            await withCheckedContinuation { cont in
                gate.withLock { $0 = cont }
                requestStarted.withLock { $0 = true }
            }
            return (payload, ImageStubTransport.response(url: request.url!, status: 200))
        }
        let dedupRepo = ImageCacheRepository(
            transport: dedupTransport,
            apiUserAgent: "Chogumi/1.0",
            diskDirectoryURL: dir
        )

        let t1 = Task { try await dedupRepo.load(url: targetURL) }
        while !requestStarted.withLock({ $0 }) {
            await Task.yield()
        }
        let t2 = Task { try await dedupRepo.load(url: targetURL) }
        let t3 = Task { try await dedupRepo.load(url: targetURL) }
        while await dedupRepo.inFlightWaiterCount(for: targetURL) < 3 {
            await Task.yield()
        }

        gate.withLock { cont in
            let pending = cont
            cont = nil
            return pending
        }?.resume()

        let results = try await [t1.value, t2.value, t3.value]
        XCTAssertEqual(results, [.success(payload), .success(payload), .success(payload)])
        XCTAssertEqual(dedupTransport.recordedRequests.count, 1)

        // 2. 发起方取消时仅取消发起方，等待中的跟随方自动重发并成功。
        let cancelURL = URL(string: "https://lain.bgm.tv/cancel-recover.jpg")!
        let firstCont = Mutex<CheckedContinuation<(Data, HTTPURLResponse), any Error>?>(nil)
        let firstCancelled = Mutex(false)
        let firstBlocked = Mutex(false)

        let recoverTransport = ImageStubTransport { request, _, index in
            if index == 0 {
                return try await withTaskCancellationHandler {
                    try await withCheckedThrowingContinuation { cont in
                        let alreadyCancelled = firstCancelled.withLock { cancelled in
                            if cancelled { return true }
                            firstCont.withLock { $0 = cont }
                            return false
                        }
                        if alreadyCancelled {
                            cont.resume(throwing: CancellationError())
                        } else {
                            firstBlocked.withLock { $0 = true }
                        }
                    }
                } onCancel: {
                    let pending = firstCancelled.withLock { cancelled -> CheckedContinuation<(Data, HTTPURLResponse), any Error>? in
                        cancelled = true
                        return firstCont.withLock { c in
                            let existing = c
                            c = nil
                            return existing
                        }
                    }
                    pending?.resume(throwing: CancellationError())
                }
            }
            return (Data("recovered".utf8), ImageStubTransport.response(url: request.url!, status: 200))
        }
        let recoverRepo = ImageCacheRepository(
            transport: recoverTransport,
            apiUserAgent: "Chogumi/1.0",
            diskDirectoryURL: dir
        )

        let leader = Task { try await recoverRepo.load(url: cancelURL) }
        while !firstBlocked.withLock({ $0 }) {
            await Task.yield()
        }
        let follower = Task { try await recoverRepo.load(url: cancelURL) }
        while await recoverRepo.inFlightWaiterCount(for: cancelURL) < 2 {
            await Task.yield()
        }

        leader.cancel()
        do {
            _ = try await leader.value
            XCTFail("Cancelled leader must throw CancellationError")
        } catch is CancellationError {}

        let followerOutcome = try await follower.value
        XCTAssertEqual(followerOutcome, .success(Data("recovered".utf8)))
        XCTAssertEqual(recoverTransport.recordedRequests.count, 2)
    }

    func testFirstCachedMemoryDataAndLoadFirstAvailableFallbackList() async throws {
        let dir = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let highURL = URL(string: "https://lain.bgm.tv/pic/cover/l/1.jpg")!
        let mediumURL = URL(string: "https://lain.bgm.tv/pic/cover/m/1.jpg")!
        let smallURL = URL(string: "https://lain.bgm.tv/pic/cover/s/1.jpg")!
        let emptyURL = URL(string: "https://lain.bgm.tv/pic/cover/c/1.jpg")!

        let mediumData = Data("medium-thumb".utf8)
        let smallData = Data("small-thumb".utf8)

        let transport = ImageStubTransport { request, _, _ in
            switch request.url! {
            case highURL:
                return (Data(), ImageStubTransport.response(url: highURL, status: 404))
            case emptyURL:
                return (Data(), ImageStubTransport.response(url: emptyURL, status: 200))
            case mediumURL:
                return (mediumData, ImageStubTransport.response(url: mediumURL, status: 200))
            case smallURL:
                return (smallData, ImageStubTransport.response(url: smallURL, status: 200))
            default:
                throw URLError(.notConnectedToInternet)
            }
        }
        let repo = ImageCacheRepository(
            transport: transport,
            apiUserAgent: "Chogumi/1.0",
            diskDirectoryURL: dir
        )

        // 先缓存小图与中图，验证同步候选命中按列表顺序返回首个缓存字节。
        _ = try await repo.load(url: smallURL)
        XCTAssertEqual(repo.firstCachedMemoryData(in: [highURL, mediumURL, smallURL]), smallData)
        XCTAssertNil(repo.firstCachedMemoryData(in: [highURL, mediumURL]))
        XCTAssertNil(repo.firstCachedMemoryData(in: []))

        // 跳过 404 与空响应 200，命中 mediumURL（且去重重复候选）。
        let fallback = try await repo.loadFirstAvailable(in: [highURL, highURL, emptyURL, mediumURL, smallURL])
        XCTAssertEqual(fallback, .success(CachedImage(url: mediumURL, data: mediumData)))
        XCTAssertEqual(repo.firstCachedMemoryData(in: [highURL, mediumURL, smallURL]), mediumData)

        // 离线时首候选失败仍继续尝试后续已落盘候选。
        let offlineURL = URL(string: "https://lain.bgm.tv/offline.jpg")!
        repo.clearMemoryCache()
        let offlineFallback = try await repo.loadFirstAvailable(in: [offlineURL, mediumURL])
        XCTAssertEqual(offlineFallback, .success(CachedImage(url: mediumURL, data: mediumData)))

        // 空候选列表返回 badResponse。
        let emptyList = try await repo.loadFirstAvailable(in: [])
        XCTAssertEqual(emptyList, .failed(.badResponse))
    }

    func testTransientErrorRetriesOnceWhileOfflineHttpAndEmptyResponsesDoNot() async throws {
        let dir = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let transientURL = URL(string: "https://lain.bgm.tv/flaky.jpg")!
        let offlineURL = URL(string: "https://lain.bgm.tv/offline.jpg")!
        let notFoundURL = URL(string: "https://lain.bgm.tv/missing.jpg")!
        let emptyURL = URL(string: "https://lain.bgm.tv/empty.jpg")!

        let attempts = Mutex<[URL: Int]>([:])
        let transport = ImageStubTransport { request, _, _ in
            let url = request.url!
            let count = attempts.withLock { map -> Int in
                let next = (map[url] ?? 0) + 1
                map[url] = next
                return next
            }
            switch url {
            case transientURL:
                if count == 1 {
                    throw URLError(.networkConnectionLost)
                }
                return (Data("recovered-img".utf8), ImageStubTransport.response(url: url, status: 200))
            case offlineURL:
                throw URLError(.notConnectedToInternet)
            case notFoundURL:
                return (Data("not found".utf8), ImageStubTransport.response(url: url, status: 404))
            case emptyURL:
                return (Data(), ImageStubTransport.response(url: url, status: 200))
            default:
                throw URLError(.unknown)
            }
        }
        let repo = ImageCacheRepository(
            transport: transport,
            apiUserAgent: "Chogumi/1.0",
            diskDirectoryURL: dir
        )

        let transientOutcome = try await repo.load(url: transientURL)
        XCTAssertEqual(transientOutcome, .success(Data("recovered-img".utf8)))
        XCTAssertEqual(attempts.withLock { $0[transientURL] }, 2)

        let offlineOutcome = try await repo.load(url: offlineURL)
        XCTAssertEqual(offlineOutcome, .failed(.offline))
        XCTAssertEqual(attempts.withLock { $0[offlineURL] }, 1)

        let notFoundOutcome = try await repo.load(url: notFoundURL)
        XCTAssertEqual(notFoundOutcome, .failed(.http(status: 404)))
        XCTAssertEqual(attempts.withLock { $0[notFoundURL] }, 1)

        let emptyOutcome = try await repo.load(url: emptyURL)
        XCTAssertEqual(emptyOutcome, .failed(.badResponse))
        XCTAssertEqual(attempts.withLock { $0[emptyURL] }, 1)
        XCTAssertNil(repo.cachedMemoryData(for: emptyURL))
    }

    func testClearDiskCacheIsGracefulAndPreventsStaleInFlightWriteBack() async throws {
        let dir = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let targetURL = URL(string: "https://lain.bgm.tv/in-flight.jpg")!
        let payload = Data("in-flight-bytes".utf8)
        let gate = Mutex<CheckedContinuation<Void, Never>?>(nil)
        let started = Mutex(false)
        let holdNext = Mutex(true)

        let transport = ImageStubTransport { request, _, _ in
            let shouldHold = holdNext.withLock { flag in
                guard flag else { return false }
                flag = false
                return true
            }
            if shouldHold {
                await withCheckedContinuation { cont in
                    gate.withLock { $0 = cont }
                    started.withLock { $0 = true }
                }
            }
            return (payload, ImageStubTransport.response(url: request.url!, status: 200))
        }
        let repo = ImageCacheRepository(
            transport: transport,
            apiUserAgent: "Chogumi/1.0",
            diskDirectoryURL: dir
        )

        // 目录尚不存在时查询与清理均静默成功。
        let initialBytes = await repo.diskCacheBytes()
        XCTAssertEqual(initialBytes, 0)
        await repo.clearDiskCache()

        // 拉取在途期间清空缓存：调用方仍收到正常图片，但不回写污染刚清空的缓存。
        let inFlightTask = Task { try await repo.load(url: targetURL) }
        while !started.withLock({ $0 }) {
            await Task.yield()
        }

        repo.clearMemoryCache()
        await repo.clearDiskCache()

        gate.withLock { cont in
            let pending = cont
            cont = nil
            return pending
        }?.resume()

        let outcome = try await inFlightTask.value
        XCTAssertEqual(outcome, .success(payload))
        XCTAssertEqual(repo.memoryCacheBytes(), 0)
        let bytesAfterStaleFetch = await repo.diskCacheBytes()
        XCTAssertEqual(bytesAfterStaleFetch, 0)

        // 清理之后的新加载正常写入并可再次清空。
        let freshOutcome = try await repo.load(url: targetURL)
        XCTAssertEqual(freshOutcome, .success(payload))
        XCTAssertEqual(repo.memoryCacheBytes(), payload.count)
        let cachedDiskBytes = await repo.diskCacheBytes()
        XCTAssertEqual(cachedDiskBytes, payload.count)

        await repo.clearDiskCache()
        let clearedDiskBytes = await repo.diskCacheBytes()
        XCTAssertEqual(clearedDiskBytes, 0)
    }

    func testMutableApiImageURLsBypassDiskCacheExpireInMemoryAndRespectCacheControl() async throws {
        let dir = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let clock = MutableImageTestClock(initialMillis: 1_000_000)
        let avatarURL = try XCTUnwrap(BgmWeb.userAvatarURL(username: "sai"))
        let shortTTLURL = URL(string: "https://api.bgm.tv/v0/users/short/avatar?type=large")!
        let noStoreURL = URL(string: "https://lain.bgm.tv/pic/user/no-store.jpg")!

        let avatarVersion = Mutex(0)
        let shortTTLVersion = Mutex(0)
        let noStoreVersion = Mutex(0)

        let transport = ImageStubTransport { request, _, _ in
            let url = request.url!
            switch url {
            case avatarURL:
                let v = avatarVersion.withLock { c -> Int in
                    c += 1
                    return c
                }
                return (Data("avatar-v\(v)".utf8), ImageStubTransport.response(url: url, status: 200))
            case shortTTLURL:
                let v = shortTTLVersion.withLock { c -> Int in
                    c += 1
                    return c
                }
                let resp = HTTPURLResponse(
                    url: url,
                    statusCode: 200,
                    httpVersion: "HTTP/1.1",
                    headerFields: ["Cache-Control": "public, max-age=30"]
                )!
                return (Data("short-v\(v)".utf8), resp)
            case noStoreURL:
                let v = noStoreVersion.withLock { c -> Int in
                    c += 1
                    return c
                }
                let resp = HTTPURLResponse(
                    url: url,
                    statusCode: 200,
                    httpVersion: "HTTP/1.1",
                    headerFields: ["Cache-Control": "no-store"]
                )!
                return (Data("nostore-v\(v)".utf8), resp)
            default:
                throw URLError(.unknown)
            }
        }

        let repo = ImageCacheRepository(
            transport: transport,
            apiUserAgent: NetworkConstants.apiUserAgent(appVersion: "1.0.0"),
            diskDirectoryURL: dir,
            clock: clock
        )

        // 1. 可变头像地址首次加载仅写入有 TTL 的内存缓存，不写入持久化磁盘缓存。
        let first = try await repo.load(url: avatarURL)
        XCTAssertEqual(first, .success(Data("avatar-v1".utf8)))
        XCTAssertEqual(repo.cachedMemoryData(for: avatarURL), Data("avatar-v1".utf8))
        let diskBytesAfterAvatar = await repo.diskCacheBytes()
        XCTAssertEqual(diskBytesAfterAvatar, 0)

        // 未过 TTL 期间命中内存，不重复发网。
        clock.set(1_000_000 + 60_000)
        let warmHit = try await repo.load(url: avatarURL)
        XCTAssertEqual(warmHit, .success(Data("avatar-v1".utf8)))
        XCTAssertEqual(avatarVersion.withLock { $0 }, 1)

        // 2. 清空内存（模拟重启或内存回收）后必须重新向服务端拉取最新头像，绝不被旧磁盘文件锁死。
        repo.clearMemoryCache()
        let afterMemoryClear = try await repo.load(url: avatarURL)
        XCTAssertEqual(afterMemoryClear, .success(Data("avatar-v2".utf8)))
        XCTAssertEqual(avatarVersion.withLock { $0 }, 2)
        let diskBytesAfterSecond = await repo.diskCacheBytes()
        XCTAssertEqual(diskBytesAfterSecond, 0)

        // 3. 超过默认可变图 TTL（10 分钟）后内存缓存自动过期，同步查询返回 nil，加载重新拉取最新版本。
        clock.set(1_000_000 + 60_000 + CacheTTL.userProfileMillis)
        XCTAssertNil(repo.cachedMemoryData(for: avatarURL))
        XCTAssertNil(repo.firstCachedMemoryData(in: [avatarURL]))
        let afterExpiry = try await repo.load(url: avatarURL)
        XCTAssertEqual(afterExpiry, .success(Data("avatar-v3".utf8)))
        XCTAssertEqual(avatarVersion.withLock { $0 }, 3)

        // 4. 服务端返回更短 max-age=30 时按更短窗口过期。
        let short1 = try await repo.load(url: shortTTLURL)
        XCTAssertEqual(short1, .success(Data("short-v1".utf8)))
        clock.set(clock.nowMillis() + 30_000)
        XCTAssertNil(repo.cachedMemoryData(for: shortTTLURL))
        let short2 = try await repo.load(url: shortTTLURL)
        XCTAssertEqual(short2, .success(Data("short-v2".utf8)))

        // 5. 响应携带 Cache-Control: no-store 时跳过内存与磁盘缓存。
        let ns1 = try await repo.load(url: noStoreURL)
        XCTAssertEqual(ns1, .success(Data("nostore-v1".utf8)))
        XCTAssertNil(repo.cachedMemoryData(for: noStoreURL))
        let diskBytesAfterNoStore = await repo.diskCacheBytes()
        XCTAssertEqual(diskBytesAfterNoStore, 0)
        let ns2 = try await repo.load(url: noStoreURL)
        XCTAssertEqual(ns2, .success(Data("nostore-v2".utf8)))
    }

    func testLongMaxAgePreservesExpirationAcrossMemoryClearAndRestart() async throws {
        let dir = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let clock = MutableImageTestClock(initialMillis: 1_000_000)
        let imageURL = URL(string: "https://lain.bgm.tv/pic/cover/l/finite-86400.jpg")!
        let version = Mutex(0)

        let transport = ImageStubTransport { request, _, _ in
            let v = version.withLock { c -> Int in
                c += 1
                return c
            }
            let resp = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: ["Cache-Control": "public, max-age=86400"]
            )!
            return (Data("finite-v\(v)".utf8), resp)
        }

        let repo = ImageCacheRepository(
            transport: transport,
            apiUserAgent: NetworkConstants.apiUserAgent(appVersion: "1.0.0"),
            diskDirectoryURL: dir,
            clock: clock
        )

        // 1. 首次加载应同时落内存与磁盘，且保留 86400s 过期时间。
        let first = try await repo.load(url: imageURL)
        XCTAssertEqual(first, .success(Data("finite-v1".utf8)))
        let initialDiskBytes = await repo.diskCacheBytes()
        XCTAssertEqual(initialDiskBytes, Data("finite-v1".utf8).count)

        // 2. 12 小时后清内存仍命中磁盘并回填内存（未过期，不发网），且回填后的内存条目仍受原始过期时刻约束。
        clock.set(1_000_000 + 43_200_000)
        repo.clearMemoryCache()
        let diskHit = try await repo.load(url: imageURL)
        XCTAssertEqual(diskHit, .success(Data("finite-v1".utf8)))
        XCTAssertEqual(version.withLock { $0 }, 1)

        // 3. 到达 24 小时后内存条目自动过期。
        clock.set(1_000_000 + 86_400_000)
        XCTAssertNil(repo.cachedMemoryData(for: imageURL))

        // 4. 模拟冷重启（全新仓库指向同一磁盘目录）：过期磁盘文件不得命中，必须重新拉取 v2。
        let restartedRepo = ImageCacheRepository(
            transport: transport,
            apiUserAgent: NetworkConstants.apiUserAgent(appVersion: "1.0.0"),
            diskDirectoryURL: dir,
            clock: clock
        )
        let refreshed = try await restartedRepo.load(url: imageURL)
        XCTAssertEqual(refreshed, .success(Data("finite-v2".utf8)))
        XCTAssertEqual(version.withLock { $0 }, 2)
    }

    func testFirstCachedDataFallsBackToDiskForLowResPortraitCandidatesWithoutNetwork() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appending(path: "chogumi_img_disk_placeholder_\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: dir) }

        let hdURL = URL(string: "https://lain.bgm.tv/pic/crt/l/ab/cd/12345.jpg")!
        let listURL = URL(string: "https://lain.bgm.tv/r/200/pic/crt/l/ab/cd/12345.jpg")!
        let requestCount = Mutex(0)
        let transport = ImageStubTransport { request, _, _ in
            requestCount.withLock { $0 += 1 }
            let resp = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: ["Cache-Control": "public, max-age=86400"]
            )!
            return (Data("list-thumb-bytes".utf8), resp)
        }

        let repo = ImageCacheRepository(
            transport: transport,
            apiUserAgent: NetworkConstants.apiUserAgent(appVersion: "1.0.0"),
            diskDirectoryURL: dir
        )

        // 先在列表页缓存低清缩略图，然后清空内存缓存模拟内存淘汰。
        let loaded = try await repo.load(url: listURL)
        XCTAssertEqual(loaded, .success(Data("list-thumb-bytes".utf8)))
        XCTAssertEqual(requestCount.withLock { $0 }, 1)

        repo.clearMemoryCache()
        XCTAssertNil(repo.firstCachedMemoryData(in: [hdURL, listURL]))

        // firstCachedData 必须命中磁盘里的低清候选图，且绝不触发新的网络请求。
        let diskFallback = await repo.firstCachedData(in: [hdURL, listURL])
        XCTAssertEqual(diskFallback, Data("list-thumb-bytes".utf8))
        XCTAssertEqual(requestCount.withLock { $0 }, 1)
    }
}
