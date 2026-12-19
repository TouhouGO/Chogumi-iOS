@testable import ChogumiData
import ChogumiModel
import Foundation
import Synchronization
import XCTest

private struct MockClock: AppClock {
    let millis: Int64
    func nowMillis() -> Int64 { millis }
}

final class PagingAndCacheTests: XCTestCase {
    func testFetchAllPagesConcurrentFanOutAndStuckPageDetection() async throws {
        let items = try await fetchAllPages(limit: 25, maxConcurrentPages: 2) { offset, limit in
            XCTAssertEqual(limit, 25)
            // Returns valid distinct slices with total=100
            let pageData = Array(offset..<(offset + 25))
            return PageSlice(data: pageData, total: 100)
        }
        XCTAssertEqual(items, Array(0..<100))

        // Identical non-empty adjacent pages fail with BadResponse
        do {
            _ = try await fetchAllPages(limit: 10) { _, _ in
                PageSlice(data: [1, 2, 3], total: 30)
            }
            XCTFail("Expected badResponse for stuck pagination")
        } catch let failure as Failure {
            XCTAssertEqual(failure, .badResponse)
        }

        // Unknown total advances sequentially and honors maxRows
        let seqItems = try await fetchAllPages(limit: 2, maxRows: 3) { offset, _ in
            offset < 4 ? PageSlice(data: [offset, offset + 1], total: 0) : PageSlice(data: [], total: 0)
        }
        XCTAssertEqual(seqItems, [0, 1, 2])
    }

    @MainActor
    func testPagerRefreshLoadMoreReloadAndRepresent() async throws {
        final class Box: @unchecked Sendable {
            var state = PagedList<String>()
        }
        let box = Box()
        let firstPageGate = Mutex<CheckedContinuation<Void, Never>?>(nil)
        let holdReload = Mutex(false)
        let minItem = Mutex(0)

        let pager = Pager<Int, String>(
            read: { box.state },
            write: { $0(&box.state) },
            present: { nums in
                let threshold = minItem.withLock { $0 }
                return nums.filter { $0 >= threshold }.map { "#\($0)" }
            },
            fetchPage: { offset in
                let shouldHold = holdReload.withLock { flag in
                    guard flag && offset == 0 else { return false }
                    flag = false
                    return true
                }
                if shouldHold {
                    await withCheckedContinuation { cont in
                        firstPageGate.withLock { $0 = cont }
                    }
                }
                let next = offset == 0 ? 2 : nil
                return .success(PagedResult(items: [offset + 1, offset + 2], total: 4, nextOffset: next))
            }
        )

        pager.refresh()
        while box.state.isLoading { await Task.yield() }
        XCTAssertEqual(box.state.items, ["#1", "#2"])
        XCTAssertEqual(box.state.nextOffset, 2)

        pager.loadMore()
        while box.state.isLoadingMore { await Task.yield() }
        XCTAssertEqual(box.state.items, ["#1", "#2", "#3", "#4"])
        XCTAssertNil(box.state.nextOffset)

        // Reset to page 0 then reload while triggering loadMore mid-reload
        pager.refresh()
        while box.state.isLoading { await Task.yield() }
        holdReload.withLock { $0 = true }
        pager.reload()
        XCTAssertTrue(box.state.isRefreshing)
        XCTAssertEqual(box.state.items, ["#1", "#2"])

        pager.loadMore() // Queued behind reload
        while firstPageGate.withLock({ $0 == nil }) { await Task.yield() }
        // 同账号续期恰好发生在刷新与排队续取之间，两者都要接续，旧刷新返回后也不能覆写。
        pager.resumeAfterSessionChange()
        firstPageGate.withLock {
            let cont = $0
            $0 = nil
            return cont
        }?.resume()

        while box.state.isRefreshing || box.state.isLoadingMore || box.state.nextOffset != nil {
            await Task.yield()
        }
        XCTAssertEqual(box.state.items, ["#1", "#2", "#3", "#4"])

        minItem.withLock { $0 = 3 }
        pager.represent()
        XCTAssertEqual(box.state.items, ["#3", "#4"])
    }

    @MainActor
    func testPagerKeepsFirstIdentityAndAdvancesOverlappingPagesAfterRestoringPartition() async {
        var state = PagedList<Int>()
        let pager = Pager<Int, Int>(
            read: { state },
            write: { $0(&state) },
            idOf: { $0 },
            fetchPage: { offset in
                let page: PagedResult<Int> = switch offset {
                case 0: PagedResult(items: [1, 2], total: 4, nextOffset: 2)
                case 2: PagedResult(items: [2, 3], total: 4, nextOffset: 4)
                case 4: PagedResult(items: [1, 3], total: 4, nextOffset: 6)
                default: PagedResult(items: [3, 4], total: 4, nextOffset: nil)
                }
                return .success(page)
            }
        )

        pager.show("first")
        await pager.waitForIdle()
        pager.loadMore()
        await pager.waitForIdle()
        XCTAssertEqual(state.items, [1, 2, 3])
        XCTAssertEqual(state.nextOffset, 4)
        XCTAssertFalse(state.requiresManualContinuation)

        pager.show("second")
        await pager.waitForIdle()
        pager.show("first")
        XCTAssertEqual(state.items, [1, 2, 3])
        pager.loadMore()
        await pager.waitForIdle()
        XCTAssertEqual(state.items, [1, 2, 3])
        XCTAssertEqual(state.nextOffset, 6, "纯重复页也必须推进上游游标")
        XCTAssertTrue(state.requiresManualContinuation, "没有可见增量的续页应暂停自动加载")

        pager.loadMore()
        await pager.waitForIdle()
        XCTAssertEqual(state.items, [1, 2, 3, 4])
        XCTAssertNil(state.nextOffset)
        XCTAssertFalse(state.requiresManualContinuation)
    }

    @MainActor
    func testPagerCustomRememberedCapacityRetainsMoreThanDefaultEightPartitions() async throws {
        final class Box: @unchecked Sendable {
            var state = PagedList<Int>()
            var activeKey = 0
        }
        let box = Box()
        let fetchCount = Mutex(0)

        let pager = Pager<Int, Int>(
            rememberedCapacity: 30,
            read: { box.state },
            write: { $0(&box.state) },
            fetchPage: { _ in
                fetchCount.withLock { $0 += 1 }
                let key = await MainActor.run { box.activeKey }
                return .success(PagedResult(items: [key], total: 1, nextOffset: nil))
            }
        )

        for key in 1...12 {
            box.activeKey = key
            pager.show(key)
            await pager.waitForIdle()
            XCTAssertEqual(box.state.items, [key])
        }
        XCTAssertEqual(fetchCount.withLock { $0 }, 12)

        // Key 1 would have been evicted under default capacity 8, but stays warm under capacity 30.
        box.activeKey = 1
        pager.show(1)
        XCTAssertFalse(box.state.isLoading)
        XCTAssertEqual(box.state.items, [1])
        XCTAssertEqual(fetchCount.withLock { $0 }, 12)
    }

    func testCachedNetworkStreamFreshHitAndSettledSkipsStaleNetworkFetch() async throws {
        let networkCalls = Mutex(0)
        let writtenValue = Mutex<String?>(nil)

        // Fresh cache emits cached value only, 0 network calls
        let freshStream = cachedNetworkStream(
            refresh: false,
            ttlMillis: 10_000,
            clock: MockClock(millis: 5_000),
            readCache: { ("cached-ok", Int64(1_000)) },
            mapCache: { $0.0 },
            cachedAtMillis: { $0.1 },
            fetchNetwork: {
                networkCalls.withLock { $0 += 1 }
                return "network-val"
            },
            writeCache: { (val: String) in writtenValue.withLock { $0 = val } }
        )

        var collected: [Load<String>] = []
        for await item in freshStream {
            collected.append(item)
        }
        XCTAssertEqual(collected, [.ready("cached-ok", fromCache: true)])
        XCTAssertEqual(networkCalls.withLock { $0 }, 0)

        // settled() stops at first cached emission even when cache is stale
        let staleSettledStream = cachedNetworkStream(
            refresh: false,
            ttlMillis: 1_000,
            clock: MockClock(millis: 10_000),
            readCache: { ("stale-cache", Int64(100)) },
            mapCache: { $0.0 },
            cachedAtMillis: { $0.1 },
            fetchNetwork: {
                networkCalls.withLock { $0 += 1 }
                return "network-val"
            },
            writeCache: { (val: String) in writtenValue.withLock { $0 = val } }
        )
        let settledOutcome = try await settled(staleSettledStream)
        XCTAssertEqual(settledOutcome, .success("stale-cache"))
        XCTAssertEqual(networkCalls.withLock { $0 }, 0)

        // Full collection of stale cache emits cache then network and writes cache
        let fullStaleStream = cachedNetworkStream(
            refresh: false,
            ttlMillis: 1_000,
            clock: MockClock(millis: 10_000),
            readCache: { ("stale-cache", Int64(100)) },
            mapCache: { $0.0 },
            cachedAtMillis: { $0.1 },
            fetchNetwork: {
                networkCalls.withLock { $0 += 1 }
                return "fresh-from-net"
            },
            writeCache: { (val: String) in writtenValue.withLock { $0 = val } }
        )
        var staleEmissions: [Load<String>] = []
        for await item in fullStaleStream {
            staleEmissions.append(item)
        }
        XCTAssertEqual(staleEmissions, [
            .ready("stale-cache", fromCache: true),
            .ready("fresh-from-net", fromCache: false),
        ])
        XCTAssertEqual(networkCalls.withLock { $0 }, 1)
        XCTAssertEqual(writtenValue.withLock { $0 }, "fresh-from-net")
    }

    func testSharedFetchCoalescesAndRecoversFollowerOnLeaderCancellation() async throws {
        let shared = SharedFetch<String, String>()
        let attempts = Mutex(0)
        let firstCont = Mutex<CheckedContinuation<String, any Error>?>(nil)
        let firstCancelled = Mutex(false)
        let firstBlocked = Mutex(false)

        let leaderTask = Task {
            try await shared.fetch(for: "key") {
                let attempt = attempts.withLock { n in n += 1; return n }
                if attempt == 1 {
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
                        let cont = firstCancelled.withLock { cancelled -> CheckedContinuation<String, any Error>? in
                            cancelled = true
                            return firstCont.withLock { c in
                                let existing = c
                                c = nil
                                return existing
                            }
                        }
                        cont?.resume(throwing: CancellationError())
                    }
                }
                return "recovered-\(attempt)"
            }
        }

        // Wait until attempt 1 is definitely waiting inside SharedFetch
        while !firstBlocked.withLock({ $0 }) {
            await Task.yield()
        }

        let followerTask = Task {
            try await shared.fetch(for: "key") {
                let attempt = attempts.withLock { n in n += 1; return n }
                return "recovered-\(attempt)"
            }
        }

        // Ensure follower has attached as second waiter before cancelling leader
        while await shared.activeWaiterCount(for: "key") < 2 {
            await Task.yield()
        }

        leaderTask.cancel()
        do {
            _ = try await leaderTask.value
            XCTFail("Cancelled leader should fail with CancellationError")
        } catch is CancellationError {}

        let followerResult = try await followerTask.value
        XCTAssertEqual(followerResult, "recovered-2")
        XCTAssertEqual(attempts.withLock { $0 }, 2)
    }

    func testSharedFetchPropagatesOperationCancellationWithoutRetry() async throws {
        let fetch = SharedFetch<Int, Int>()
        let calls = Mutex(0)
        do {
            _ = try await fetch.fetch(for: 1) {
                let count = calls.withLock { $0 += 1; return $0 }
                if count == 1 { throw CancellationError() }
                return count
            }
            XCTFail("底层取消不应自动重发")
        } catch is CancellationError {}
        XCTAssertEqual(calls.withLock { $0 }, 1)
        let next = try await fetch.fetch(for: 1) { 42 }
        XCTAssertEqual(next, 42)
    }

    @MainActor
    func testPagerRestoresWithCurrentFilterAndPreservesRefreshSnapshot() async {
        var list = PagedList<Int>()
        var blocked = false
        let pager = Pager<Int, Int>(
            read: { list }, write: { $0(&list) },
            idOf: { $0 }, present: { items in items.filter { !blocked || $0 != 2 } },
            fetchPage: { offset in
                .success(PagedResult(items: offset == 0 ? [1, 2] : [2, 3], total: 3, nextOffset: offset == 0 ? 2 : nil))
            }
        )
        pager.show("A")
        await pager.waitForIdle()
        pager.show("B")
        await pager.waitForIdle()
        blocked = true
        pager.represent()
        pager.show("A")
        XCTAssertEqual(list.items, [1])
        pager.refresh(keepItems: true)
        pager.show("B")
        blocked = false
        pager.show("A")
        XCTAssertEqual(list.items, [1, 2])
        XCTAssertEqual(list.nextOffset, 2)
        pager.edit { $0.filter { $0 != 1 } }
        XCTAssertEqual(list.items, [2])
        pager.loadMore()
        await pager.waitForIdle()
        XCTAssertEqual(list.items, [2, 3])
    }

    @MainActor
    func testFailedRefreshRetainsFilteredRawItemsAndCursor() async {
        var list = PagedList<Int>()
        var hidden = true
        let first = Mutex(true)
        let pager = Pager<Int, Int>(
            read: { list }, write: { $0(&list) },
            present: { hidden ? [] : $0 },
            fetchPage: { _ in
                if first.withLock({ flag in defer { flag = false }; return flag }) {
                    return .success(PagedResult(items: [1], total: 2, nextOffset: 1))
                }
                return .failed(.badResponse)
            }
        )
        pager.show("A")
        await pager.waitForIdle()
        XCTAssertTrue(list.items.isEmpty)
        pager.refresh(keepItems: true)
        await pager.waitForIdle()
        hidden = false
        pager.represent()
        XCTAssertEqual(list.items, [1])
        XCTAssertEqual(list.nextOffset, 1)
        XCTAssertFalse(list.isRefreshing)
    }

    func testWriteFenceDiscardsPreWriteReadResults() async throws {
        let fence = WriteFence<String>()
        let session = AccountSession(generation: 1, userId: 42, username: "albert", hasToken: true)
        let published = Mutex<[String]>([])
        let releaseFirstRead = Mutex<CheckedContinuation<Void, Never>?>(nil)
        let firstReadPaused = Mutex(false)
        let readAttempt = Mutex(0)

        let readTask = Task {
            try await fence.read(
                for: session,
                fetch: {
                    let count = readAttempt.withLock { n in n += 1; return n }
                    if count == 1 {
                        await withCheckedContinuation { cont in
                            releaseFirstRead.withLock { $0 = cont }
                            firstReadPaused.withLock { $0 = true }
                        }
                        return "stale-read"
                    }
                    return "fresh-read"
                },
                publish: { value in
                    published.withLock { $0.append(value) }
                }
            )
        }

        while !firstReadPaused.withLock({ $0 }) {
            await Task.yield()
        }

        try await fence.write(for: session)
        releaseFirstRead.withLock {
            let cont = $0
            $0 = nil
            return cont
        }?.resume()

        let finalValue = try await readTask.value
        XCTAssertEqual(finalValue, "fresh-read")
        XCTAssertEqual(published.withLock { $0 }, ["fresh-read"])
    }

    func testLRUCacheEvictionAndAccessRefresh() {
        var cache = LRUCache<String, Int>(maxCount: 2)
        cache.setValue(1, forKey: "a")
        cache.setValue(2, forKey: "b")
        XCTAssertEqual(cache.value(forKey: "a"), 1) // "a" becomes most recently used
        cache.setValue(3, forKey: "c") // evicts "b"

        XCTAssertNil(cache.value(forKey: "b"))
        XCTAssertEqual(cache.value(forKey: "a"), 1)
        XCTAssertEqual(cache.value(forKey: "c"), 3)
    }

    func testCacheDatabaseRoundTripEmptyBlobMigrationDowngradeAndBackupExclusion() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appending(path: "chogumi-db-test-\(UUID().uuidString)", directoryHint: .isDirectory)
        let dbURL = dir.appending(path: "cache.sqlite")
        defer { try? FileManager.default.removeItem(at: dir) }

        do {
            let db = try CacheDatabase(location: .file(dbURL), targetSchemaVersion: 1)
            let version = try await db.schemaVersion()
            XCTAssertEqual(version, 1)

            // Verify backup exclusion on DB file
            let resourceValues = try dbURL.resourceValues(forKeys: [.isExcludedFromBackupKey])
            XCTAssertEqual(resourceValues.isExcludedFromBackup, true)

            // Round-trip stamp & JSON
            try await db.upsertStamp(viewerId: 42, key: "home", fetchedAtMillis: 123_456, etag: "W/\"abc\"")
            let stamp = try await db.stamp(viewerId: 42, key: "home")
            XCTAssertEqual(stamp?.fetchedAtMillis, 123_456)
            XCTAssertEqual(stamp?.etag, "W/\"abc\"")

            // Round-trip empty Data() payload
            try await db.writePayload(Data(), forKey: "empty", viewerId: 42, updatedAtMillis: 999)
            let emptyRecord = try await db.readPayload(forKey: "empty", viewerId: 42)
            XCTAssertEqual(emptyRecord?.payload, Data())

            struct Entry: Codable, Equatable, Sendable { let title: String }
            try await db.writeJSON(Entry(title: "芙莉莲"), forKey: "subject:1", viewerId: 42, updatedAtMillis: 555)
            let decoded = try await db.readJSON(Entry.self, forKey: "subject:1", viewerId: 42)
            XCTAssertEqual(decoded?.value, Entry(title: "芙莉莲"))
            XCTAssertEqual(decoded?.updatedAtMillis, 555)
        }

        // Upgrade v1 -> v2 preserves v1 rows
        let migrationV2 = SchemaMigration(
            fromVersion: 1,
            toVersion: 2,
            statements: ["ALTER TABLE fetch_stamps ADD COLUMN note TEXT;"]
        )
        do {
            let upgraded = try CacheDatabase(
                location: .file(dbURL),
                targetSchemaVersion: 2,
                migrations: [migrationV2]
            )
            let version = try await upgraded.schemaVersion()
            XCTAssertEqual(version, 2)
            let keptStamp = try await upgraded.stamp(viewerId: 42, key: "home")
            XCTAssertEqual(keptStamp?.fetchedAtMillis, 123_456)
        }

        // Downgrade v2 -> v1 wipes and cleanly recreates DB
        let downgraded = try CacheDatabase(location: .file(dbURL), targetSchemaVersion: 1)
        let downgradedVersion = try await downgraded.schemaVersion()
        XCTAssertEqual(downgradedVersion, 1)
        let wipedStamp = try await downgraded.stamp(viewerId: 42, key: "home")
        XCTAssertNil(wipedStamp)
    }
}
