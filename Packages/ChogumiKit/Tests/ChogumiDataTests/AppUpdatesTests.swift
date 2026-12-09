@testable import ChogumiData
import ChogumiModel
import ChogumiNetwork
import CryptoKit
import Foundation
import Observation
import Synchronization
import XCTest

@MainActor
private final class PreferencesSnapshotBox {
    var value: AppPreferencesSnapshot

    init(_ value: AppPreferencesSnapshot = AppPreferencesSnapshot()) {
        self.value = value
    }
}

private final class MutableUpdateTestClock: AppClock, @unchecked Sendable {
    private let currentMillis: Mutex<Int64>

    init(nowMillis: Int64) {
        self.currentMillis = Mutex(nowMillis)
    }

    func nowMillis() -> Int64 {
        currentMillis.withLock { $0 }
    }

    func advance(by deltaMillis: Int64) {
        currentMillis.withLock { $0 += deltaMillis }
    }
}

private final class UpdateAsyncGate: Sendable {
    private struct State {
        var enteredContinuation: CheckedContinuation<Void, Never>?
        var releaseContinuation: CheckedContinuation<Void, Never>?
        var didEnter = false
        var didRelease = false
    }

    private let state = Mutex(State())

    func enterAndWait() async {
        let entered = state.withLock { current -> CheckedContinuation<Void, Never>? in
            current.didEnter = true
            let cont = current.enteredContinuation
            current.enteredContinuation = nil
            return cont
        }
        entered?.resume()

        await withCheckedContinuation { continuation in
            let released = state.withLock { current -> Bool in
                if current.didRelease { return true }
                current.releaseContinuation = continuation
                return false
            }
            if released {
                continuation.resume()
            }
        }
    }

    func waitUntilEntered() async {
        await withCheckedContinuation { continuation in
            let entered = state.withLock { current -> Bool in
                if current.didEnter { return true }
                current.enteredContinuation = continuation
                return false
            }
            if entered {
                continuation.resume()
            }
        }
    }

    func release() {
        let cont = state.withLock { current -> CheckedContinuation<Void, Never>? in
            current.didRelease = true
            let saved = current.releaseContinuation
            current.releaseContinuation = nil
            return saved
        }
        cont?.resume()
    }
}

private final class FailingPreferencesStorageBackend: PreferencesStorageBackend {
    private struct State {
        var snapshot: AppPreferencesSnapshot?
        var shouldFailWrite: Bool
        var saveCount = 0
        var targetCountWaiters: [(target: Int, continuation: CheckedContinuation<Void, Never>)] = []
    }

    private let state: Mutex<State>

    init(initialSnapshot: AppPreferencesSnapshot? = nil, shouldFailWrite: Bool = false) {
        self.state = Mutex(State(snapshot: initialSnapshot, shouldFailWrite: shouldFailWrite))
    }

    func setShouldFailWrite(_ flag: Bool) {
        state.withLock { $0.shouldFailWrite = flag }
    }

    func load() throws -> AppPreferencesSnapshot? {
        state.withLock { $0.snapshot }
    }

    func save(_ snapshot: AppPreferencesSnapshot) throws {
        let readyContinuations = try state.withLock { current -> [CheckedContinuation<Void, Never>] in
            if current.shouldFailWrite {
                throw Failure.storage
            }
            current.snapshot = snapshot
            current.saveCount += 1
            let ready = current.targetCountWaiters.filter { current.saveCount >= $0.target }.map(\.continuation)
            current.targetCountWaiters.removeAll { current.saveCount >= $0.target }
            return ready
        }
        for cont in readyContinuations {
            cont.resume()
        }
    }

    func waitForSaveCount(_ target: Int) async {
        await withCheckedContinuation { continuation in
            let alreadyMet = state.withLock { current -> Bool in
                if current.saveCount >= target {
                    return true
                }
                current.targetCountWaiters.append((target, continuation))
                return false
            }
            if alreadyMet {
                continuation.resume()
            }
        }
    }
}

private final class ScriptedUpdateHTTPTransport: HTTPTransport {
    typealias Handler = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)

    private let requests = Mutex<[URLRequest]>([])
    private let handler: Handler

    init(handler: @escaping Handler) {
        self.handler = handler
    }

    var recordedRequests: [URLRequest] {
        requests.withLock { $0 }
    }

    func perform(_ request: URLRequest, followRedirects: Bool) async throws -> (Data, HTTPURLResponse) {
        requests.withLock { $0.append(request) }
        return try await handler(request)
    }

    static func response(url: URL, status: Int, headers: [String: String] = [:]) -> HTTPURLResponse {
        HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
    }
}

private final class ScriptedFileDownloadTransport: HTTPFileDownloadTransport {
    typealias Handler = @Sendable (
        URLRequest,
        HTTPFileDownloadOptions,
        @escaping @Sendable (HTTPURLResponse, Int64?) -> Void,
        @escaping @Sendable (Data) throws -> Void
    ) async throws -> HTTPURLResponse

    private let callCountMutex = Mutex(0)
    private let handler: Handler

    init(handler: @escaping Handler) {
        self.handler = handler
    }

    var callCount: Int {
        callCountMutex.withLock { $0 }
    }

    func download(
        _ request: URLRequest,
        options: HTTPFileDownloadOptions,
        onResponse: @escaping @Sendable (HTTPURLResponse, Int64?) -> Void,
        onChunk: @escaping @Sendable (Data) throws -> Void
    ) async throws -> HTTPURLResponse {
        callCountMutex.withLock { $0 += 1 }
        return try await handler(request, options, onResponse, onChunk)
    }
}

final class AppUpdatesTests: XCTestCase {
    private static let releaseEndpoints = ReleaseEndpoints(repository: "project-owner/ios-releases")!

    private static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    @MainActor
    private static func waitUntilDownloadState(
        of updates: AppUpdates,
        matches predicate: @escaping @MainActor (UpdateDownloadState) -> Bool
    ) async {
        while !predicate(updates.downloadState) {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                let resumed = Mutex(false)
                withObservationTracking {
                    _ = updates.downloadState
                } onChange: {
                    let shouldResume = resumed.withLock { flag -> Bool in
                        guard !flag else { return false }
                        flag = true
                        return true
                    }
                    if shouldResume {
                        continuation.resume()
                    }
                }
                if predicate(updates.downloadState) {
                    let shouldResume = resumed.withLock { flag -> Bool in
                        guard !flag else { return false }
                        flag = true
                        return true
                    }
                    if shouldResume {
                        continuation.resume()
                    }
                }
            }
        }
    }

    @MainActor
    private static func waitUntilKnownRelease(
        of updates: AppUpdates,
        matches predicate: @escaping @MainActor (AppRelease?) -> Bool
    ) async {
        while !predicate(updates.knownAvailableRelease) {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                let resumed = Mutex(false)
                withObservationTracking {
                    _ = updates.knownAvailableRelease
                } onChange: {
                    let shouldResume = resumed.withLock { flag -> Bool in
                        guard !flag else { return false }
                        flag = true
                        return true
                    }
                    if shouldResume {
                        continuation.resume()
                    }
                }
                if predicate(updates.knownAvailableRelease) {
                    let shouldResume = resumed.withLock { flag -> Bool in
                        guard !flag else { return false }
                        flag = true
                        return true
                    }
                    if shouldResume {
                        continuation.resume()
                    }
                }
            }
        }
    }

    // MARK: - PreferencesSnapshot 向后兼容与同步乐观写协调器

    @MainActor
    func testPreferencesUpdateFieldsBackwardCompatibilityAndOptimisticCoordinatorRollback() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appending(path: "ChogumiUpdatePrefs-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let fileURL = tempDir.appending(path: "prefs.json", directoryHint: .notDirectory)

        // 1. 旧版缺字段 JSON 解码默认开启自动检查、每天一次、关闭预发布、忽略版本与检查时间为空。
        try Data(#"{"themeMode":"LIGHT","toWatchLimit":12}"#.utf8).write(to: fileURL)
        let legacyRepo = PreferencesRepository(backend: FilePreferencesStorageBackend(fileURL: fileURL))
        let legacySnap = try await legacyRepo.snapshot()
        XCTAssertEqual(legacySnap.themeMode, .light)
        XCTAssertEqual(legacySnap.toWatchLimit, 12)
        XCTAssertTrue(legacySnap.autoCheckUpdates)
        XCTAssertEqual(legacySnap.updateCheckInterval, .daily)
        XCTAssertFalse(legacySnap.updatePrerelease)
        XCTAssertNil(legacySnap.ignoredUpdateVersionCode)
        XCTAssertNil(legacySnap.updateCheckedAtMillis)

        // 2. 未知间隔枚举与非正忽略版本号容错降级。
        try Data(#"{"autoCheckUpdates":false,"updateCheckInterval":"HOURLY","updatePrerelease":true,"ignoredUpdateVersionCode":-5,"updateCheckedAtMillis":123456}"#.utf8)
            .write(to: fileURL)
        let fallbackRepo = PreferencesRepository(backend: FilePreferencesStorageBackend(fileURL: fileURL))
        let fallbackSnap = try await fallbackRepo.snapshot()
        XCTAssertFalse(fallbackSnap.autoCheckUpdates)
        XCTAssertEqual(fallbackSnap.updateCheckInterval, .daily)
        XCTAssertTrue(fallbackSnap.updatePrerelease)
        XCTAssertNil(fallbackSnap.ignoredUpdateVersionCode)
        XCTAssertEqual(fallbackSnap.updateCheckedAtMillis, 123_456)

        // 3. PreferencesMutationCoordinator 同步乐观更新与写盘失败自动回滚。
        let failingBackend = FailingPreferencesStorageBackend()
        let coordRepo = PreferencesRepository(backend: failingBackend)
        let observedBox = PreferencesSnapshotBox()
        let failureReported = Mutex<CheckedContinuation<Failure, Never>?>(nil)
        let capturedFailureBox = Mutex<Failure?>(nil)

        let coordinator = PreferencesMutationCoordinator(
            repository: coordRepo,
            onApplySnapshot: { observedBox.value = $0 },
            onFailure: { failure, _ in
                let cont = failureReported.withLock { waiter -> CheckedContinuation<Failure, Never>? in
                    capturedFailureBox.withLock { $0 = failure }
                    let saved = waiter
                    waiter = nil
                    return saved
                }
                cont?.resume(returning: failure)
            }
        )

        XCTAssertTrue(coordinator.selectUpdateCheckInterval(.weekly, currentSnapshot: observedBox.value))
        XCTAssertEqual(observedBox.value.updateCheckInterval, .weekly)

        XCTAssertTrue(coordinator.selectUpdatePrerelease(true, currentSnapshot: observedBox.value))
        XCTAssertTrue(observedBox.value.updatePrerelease)

        XCTAssertTrue(coordinator.selectIgnoredUpdateVersionCode(205, currentSnapshot: observedBox.value))
        XCTAssertEqual(observedBox.value.ignoredUpdateVersionCode, 205)

        // 等待前三笔乐观写全部排空落盘，再切换后端为写失败验证回滚。
        await failingBackend.waitForSaveCount(3)
        let persistedBeforeFail = try await coordRepo.snapshot()
        XCTAssertEqual(persistedBeforeFail.ignoredUpdateVersionCode, 205)
        XCTAssertEqual(persistedBeforeFail.updateCheckInterval, .weekly)
        XCTAssertTrue(persistedBeforeFail.updatePrerelease)

        failingBackend.setShouldFailWrite(true)
        XCTAssertTrue(coordinator.selectAutoCheckUpdates(false, currentSnapshot: observedBox.value))
        XCTAssertFalse(observedBox.value.autoCheckUpdates)

        let capturedFailure = await withCheckedContinuation { (continuation: CheckedContinuation<Failure, Never>) in
            let existing = failureReported.withLock { waiter -> Failure? in
                if let already = capturedFailureBox.withLock({ $0 }) {
                    return already
                }
                waiter = continuation
                return nil
            }
            if let existing {
                continuation.resume(returning: existing)
            }
        }
        XCTAssertEqual(capturedFailure, .storage)
        XCTAssertTrue(observedBox.value.autoCheckUpdates)
    }

    // MARK: - 自动检查静默策略、间隔调度与弹窗三动作

    @MainActor
    func testAutoCheckIntervalSilentFailureAndOfferThreeActions() async throws {
        let dayMs: Int64 = 24 * 60 * 60 * 1_000
        let clock = MutableUpdateTestClock(nowMillis: 10 * dayMs)
        let tempDir = FileManager.default.temporaryDirectory
            .appending(path: "ChogumiAutoUpdate-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let prefsRepo = PreferencesRepository(
            backend: FilePreferencesStorageBackend(fileURL: tempDir.appending(path: "prefs.json"))
        )

        let sha = Self.sha256Hex(Data("ipa".utf8))
        let remoteState = Mutex<(shouldFail: Bool, versionName: String, versionCode: Int)>((true, "0.2.0", 200))

        let transport = ScriptedUpdateHTTPTransport { request in
            let url = request.url!
            let current = remoteState.withLock { $0 }
            if current.shouldFail {
                return (Data(), ScriptedUpdateHTTPTransport.response(url: url, status: 504))
            }
            if url.path.hasSuffix("/release.json") {
                let json = #"{"versionName":"\#(current.versionName)","versionCode":\#(current.versionCode),"sha256":{"Chogumi-\#(current.versionName)-Release-unsigned.ipa":"\#(sha)"}}"#
                return (Data(json.utf8), ScriptedUpdateHTTPTransport.response(url: url, status: 200))
            }
            let notesJSON = ###"{"body":"## 更新内容\r\n* 新增离线缓存\r\n* 修复崩溃"}"###
            return (Data(notesJSON.utf8), ScriptedUpdateHTTPTransport.response(url: url, status: 200))
        }

        let releaseAPI = ReleaseAPI(transport: transport, endpoints: Self.releaseEndpoints, sleepMillis: { _ in }, jitterMillis: { 0 })
        let updates = AppUpdates(
            releaseAPI: releaseAPI,
            preferencesRepository: prefsRepo,
            installedVersionCode: 100,
            updatesDirectoryURL: tempDir.appending(path: "updates", directoryHint: .isDirectory),
            clock: clock
        )

        // 1. 自动检查遇到 504 完全静默，且不写入 updateCheckedAtMillis。
        await updates.checkOnForegroundIfNeeded()
        XCTAssertNil(updates.activeOffer)
        XCTAssertNil(updates.knownAvailableRelease)
        let snapAfterFail = try await prefsRepo.snapshot()
        XCTAssertNil(snapAfterFail.updateCheckedAtMillis)

        // 2. 下次回到前台（因上次失败未记录检查时间）立即重试成功，拉取清理后的更新说明并记录时间。
        remoteState.withLock { $0.shouldFail = false }
        await updates.checkOnForegroundIfNeeded()
        let firstOffer = try XCTUnwrap(updates.activeOffer)
        XCTAssertEqual(firstOffer.versionName, "0.2.0")
        XCTAssertEqual(firstOffer.versionCode, 200)
        XCTAssertEqual(firstOffer.notes, "更新内容\n- 新增离线缓存\n- 修复崩溃")
        let snapAfterSuccess = try await prefsRepo.snapshot()
        XCTAssertEqual(snapAfterSuccess.updateCheckedAtMillis, 10 * dayMs)

        // 3. 暂关（dismissOffer）仅收起当前弹窗，保留 knownAvailableRelease 供设置页徽标展示；未满 24h 热恢复不重复请求。
        let reqCountBeforeWarm = transport.recordedRequests.count
        updates.dismissOffer()
        XCTAssertNil(updates.activeOffer)
        XCTAssertEqual(updates.unignoredAvailableRelease(ignoredVersionCode: nil)?.versionCode, 200)
        clock.advance(by: 2 * 60 * 60 * 1_000)
        await updates.checkOnForegroundIfNeeded()
        XCTAssertEqual(transport.recordedRequests.count, reqCountBeforeWarm)

        // 4. 忽略此版（ignoreOffer）：同版本 200 及更低版本不再自动弹窗，但更高版本 210 满间隔后照常提示。
        let syncedBox = PreferencesSnapshotBox(try await prefsRepo.snapshot())
        let coordinator = PreferencesMutationCoordinator(
            repository: prefsRepo,
            onApplySnapshot: { syncedBox.value = $0 },
            onFailure: { _, _ in }
        )
        let coordinatedUpdates = AppUpdates(
            releaseAPI: releaseAPI,
            preferencesRepository: prefsRepo,
            installedVersionCode: 100,
            updatesDirectoryURL: tempDir.appending(path: "updates2", directoryHint: .isDirectory),
            clock: clock,
            currentPreferencesProvider: { syncedBox.value },
            onSelectAutoCheckUpdates: { _ = coordinator.selectAutoCheckUpdates($0, currentSnapshot: syncedBox.value) },
            onSelectIgnoredVersionCode: { _ = coordinator.selectIgnoredUpdateVersionCode($0, currentSnapshot: syncedBox.value) }
        )

        clock.advance(by: dayMs)
        await coordinatedUpdates.checkIfDue(isColdLaunch: false)
        XCTAssertEqual(coordinatedUpdates.activeOffer?.versionCode, 200)

        coordinatedUpdates.ignoreOffer(firstOffer)
        XCTAssertNil(coordinatedUpdates.activeOffer)
        XCTAssertEqual(syncedBox.value.ignoredUpdateVersionCode, 200)
        XCTAssertNil(coordinatedUpdates.unignoredAvailableRelease(ignoredVersionCode: syncedBox.value.ignoredUpdateVersionCode))

        clock.advance(by: dayMs)
        await coordinatedUpdates.checkIfDue(isColdLaunch: false)
        XCTAssertNil(coordinatedUpdates.activeOffer)

        remoteState.withLock { $0 = (false, "0.2.1", 210) }
        clock.advance(by: dayMs)
        await coordinatedUpdates.checkIfDue(isColdLaunch: false)
        XCTAssertEqual(coordinatedUpdates.activeOffer?.versionCode, 210)

        // 5. 不再提示（stopCheckingUpdates）：关闭 autoCheckUpdates，后续即使有新版本也不再自动检查。
        coordinatedUpdates.stopCheckingUpdates()
        XCTAssertNil(coordinatedUpdates.activeOffer)
        XCTAssertFalse(syncedBox.value.autoCheckUpdates)

        remoteState.withLock { $0 = (false, "0.3.0", 300) }
        clock.advance(by: 8 * dayMs)
        await coordinatedUpdates.checkIfDue(isColdLaunch: true)
        XCTAssertNil(coordinatedUpdates.activeOffer)
    }

    // MARK: - 手动检查无视忽略与自动开关 + 预发布通道双层竞态守卫

    @MainActor
    func testManualCheckOverridesIgnoredAndDoubleLayerPrereleaseChannelGuard() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appending(path: "ChogumiManualUpdate-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let backend = FailingPreferencesStorageBackend()
        let prefsRepo = PreferencesRepository(backend: backend)

        let optimisticBox = PreferencesSnapshotBox(
            AppPreferencesSnapshot(
                autoCheckUpdates: false,
                updateCheckInterval: .weekly,
                updatePrerelease: false,
                ignoredUpdateVersionCode: 200
            )
        )

        let sha = Self.sha256Hex(Data("ipa".utf8))
        let stableGate = UpdateAsyncGate()
        let pauseStableFetch = Mutex(false)

        let transport = ScriptedUpdateHTTPTransport { request in
            let url = request.url!
            if url.absoluteString.contains("/releases/latest/download/release.json") {
                if pauseStableFetch.withLock({ $0 }) {
                    await stableGate.enterAndWait()
                }
                let body = #"{"versionName":"0.2.0","versionCode":200,"sha256":{"Chogumi-0.2.0-Release-unsigned.ipa":"\#(sha)"}}"#
                return (Data(body.utf8), ScriptedUpdateHTTPTransport.response(url: url, status: 200))
            }
            if url.absoluteString.contains("/releases/tags/v0.2.0") {
                return (Data(#"{"body":"正式版说明"}"#.utf8), ScriptedUpdateHTTPTransport.response(url: url, status: 200))
            }
            if url.absoluteString.contains("/releases?per_page=10") {
                let list = """
                [
                  {
                    "tag_name": "v0.3.0-beta.1",
                    "draft": false,
                    "prerelease": true,
                    "body": "抢先体验说明",
                    "assets": [
                      {"name": "release.json", "browser_download_url": "https://github.com/project-owner/ios-releases/releases/download/v0.3.0-beta.1/release.json"}
                    ]
                  }
                ]
                """
                return (Data(list.utf8), ScriptedUpdateHTTPTransport.response(url: url, status: 200))
            }
            let preManifest = #"{"versionName":"0.3.0-beta.1","versionCode":300,"sha256":{"Chogumi-0.3.0-beta.1-Release-unsigned.ipa":"\#(sha)"}}"#
            return (Data(preManifest.utf8), ScriptedUpdateHTTPTransport.response(url: url, status: 200))
        }

        let releaseAPI = ReleaseAPI(transport: transport, endpoints: Self.releaseEndpoints, sleepMillis: { _ in }, jitterMillis: { 0 })
        let updates = AppUpdates(
            releaseAPI: releaseAPI,
            preferencesRepository: prefsRepo,
            installedVersionCode: 100,
            updatesDirectoryURL: tempDir.appending(path: "updates", directoryHint: .isDirectory),
            clock: MutableUpdateTestClock(nowMillis: 50_000),
            currentPreferencesProvider: { optimisticBox.value }
        )

        // 1. 手动检查无视 autoCheckUpdates == false 与 ignoredUpdateVersionCode == 200，照常弹出 200。
        let manualOutcome = await updates.checkNow()
        XCTAssertEqual(manualOutcome.valueOrNil??.versionCode, 200)
        XCTAssertEqual(updates.activeOffer?.versionCode, 200)
        XCTAssertEqual(updates.manualCheck, .idle)
        updates.dismissOffer()

        // 2. 当前版本已不低于远端版本时，manualCheck 落定为 .upToDate。
        let upToDateUpdates = AppUpdates(
            releaseAPI: releaseAPI,
            preferencesRepository: prefsRepo,
            installedVersionCode: 200,
            updatesDirectoryURL: tempDir.appending(path: "updates-uptodate", directoryHint: .isDirectory),
            clock: MutableUpdateTestClock(nowMillis: 50_000),
            currentPreferencesProvider: { optimisticBox.value }
        )
        let upToDateOutcome = await upToDateUpdates.checkNow()
        XCTAssertEqual(upToDateOutcome, .success(nil))
        XCTAssertEqual(upToDateUpdates.manualCheck, .upToDate)

        // 3a. 视图层 recheck + 同步乐观快照：磁盘快照仍为 updatePrerelease == false 时，
        //     在途乐观切换为 true 并触发 handlePrereleasePreferenceChanged(true)，无缝续查预发布版并落定 300。
        pauseStableFetch.withLock { $0 = true }
        let inFlightCheck = Task { @MainActor in
            await updates.checkNow()
        }

        await stableGate.waitUntilEntered()
        XCTAssertEqual(updates.manualCheck, .checking)

        let diskSnapDuringRace = try await prefsRepo.snapshot()
        XCTAssertFalse(diskSnapDuringRace.updatePrerelease)

        optimisticBox.value.updatePrerelease = true
        updates.handlePrereleasePreferenceChanged(true)
        XCTAssertTrue(updates.isRecheckScheduled)

        pauseStableFetch.withLock { $0 = false }
        stableGate.release()

        let racedOutcome = await inFlightCheck.value
        let racedRelease = try XCTUnwrap(racedOutcome.valueOrNil ?? nil)
        XCTAssertEqual(racedRelease.versionName, "0.3.0-beta.1")
        XCTAssertEqual(racedRelease.versionCode, 300)
        XCTAssertTrue(racedRelease.isPrerelease)
        XCTAssertEqual(updates.activeOffer?.versionCode, 300)
        XCTAssertFalse(updates.isRecheckScheduled)

        // 3b. 数据层 prereleaseMatches 兜底守卫：即使未显式置 recheck，请求在途期间乐观通道翻转也会自动重拉新通道。
        optimisticBox.value.updatePrerelease = false
        updates.handlePrereleasePreferenceChanged(false)
        XCTAssertNil(updates.activeOffer)
        XCTAssertNil(updates.knownAvailableRelease)

        let secondRaceGate = UpdateAsyncGate()
        let pauseSecondFetch = Mutex(true)
        let raceTransport = ScriptedUpdateHTTPTransport { request in
            let url = request.url!
            if url.absoluteString.contains("/releases/latest/download/release.json") {
                if pauseSecondFetch.withLock({ $0 }) {
                    await secondRaceGate.enterAndWait()
                }
                let body = #"{"versionName":"0.2.0","versionCode":200,"sha256":{"Chogumi-0.2.0-Release-unsigned.ipa":"\#(sha)"}}"#
                return (Data(body.utf8), ScriptedUpdateHTTPTransport.response(url: url, status: 200))
            }
            if url.absoluteString.contains("/releases?per_page=10") {
                let list = """
                [{"tag_name":"v0.3.0-beta.1","draft":false,"prerelease":true,"body":"抢先","assets":[{"name":"release.json","browser_download_url":"https://github.com/project-owner/ios-releases/releases/download/v0.3.0-beta.1/release.json"}]}]
                """
                return (Data(list.utf8), ScriptedUpdateHTTPTransport.response(url: url, status: 200))
            }
            let preManifest = #"{"versionName":"0.3.0-beta.1","versionCode":300,"sha256":{"Chogumi-0.3.0-beta.1-Release-unsigned.ipa":"\#(sha)"}}"#
            return (Data(preManifest.utf8), ScriptedUpdateHTTPTransport.response(url: url, status: 200))
        }
        let dataGuardUpdates = AppUpdates(
            releaseAPI: ReleaseAPI(transport: raceTransport, endpoints: Self.releaseEndpoints, sleepMillis: { _ in }, jitterMillis: { 0 }),
            preferencesRepository: prefsRepo,
            installedVersionCode: 100,
            updatesDirectoryURL: tempDir.appending(path: "updates-dataguard", directoryHint: .isDirectory),
            clock: MutableUpdateTestClock(nowMillis: 60_000),
            currentPreferencesProvider: { optimisticBox.value }
        )

        let silentFlipCheck = Task { @MainActor in
            await dataGuardUpdates.checkNow()
        }
        await secondRaceGate.waitUntilEntered()
        optimisticBox.value.updatePrerelease = true
        pauseSecondFetch.withLock { $0 = false }
        secondRaceGate.release()

        let dataGuardOutcome = await silentFlipCheck.value
        XCTAssertEqual(dataGuardOutcome.valueOrNil??.versionCode, 300)
    }

    // MARK: - 流式下载 .part 暂存、SHA-256 强校验、缓存复用、摘要不匹配清理与取消安全

    @MainActor
    func testStreamingDownloadSha256VerifyCacheReuseMismatchCleanupAndCancelSafety() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appending(path: "ChogumiDownloadTest-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let updatesDir = tempDir.appending(path: "updates", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: updatesDir, withIntermediateDirectories: true)

        // 预置旧版本残留文件，验证下载准备与转正时自动清理旧残留。
        let staleOldIpa = updatesDir.appending(path: "Chogumi-0.1.0-Release-unsigned.ipa", directoryHint: .notDirectory)
        try Data("old-ipa".utf8).write(to: staleOldIpa)

        let validPayload = Data((0..<90_000).map { UInt8(($0 * 7 + 3) & 0xFF) })
        let validSha = Self.sha256Hex(validPayload)
        let ipaFileName = "Chogumi-0.2.0-Release-unsigned.ipa"
        let ipaURL = URL(string: "https://github.com/project-owner/ios-releases/releases/download/v0.2.0/\(ipaFileName)")!

        let validRelease = AppRelease(
            versionName: "0.2.0",
            versionCode: 200,
            ipaFileName: ipaFileName,
            ipaURL: ipaURL,
            sha256: validSha,
            isPrerelease: false,
            notes: "正式发布",
            notesKnown: true
        )

        let prefsRepo = PreferencesRepository(
            backend: FilePreferencesStorageBackend(fileURL: tempDir.appending(path: "prefs.json"))
        )
        let noopHTTP = ScriptedUpdateHTTPTransport { req in
            (Data(), ScriptedUpdateHTTPTransport.response(url: req.url!, status: 200))
        }

        let downloadMode = Mutex<String>("valid")
        let cancelStreamGate = UpdateAsyncGate()

        let fileDownload = ScriptedFileDownloadTransport { request, options, onResponse, onChunk in
            let mode = downloadMode.withLock { $0 }
            let response = ScriptedUpdateHTTPTransport.response(
                url: request.url!,
                status: 200,
                headers: ["Content-Length": "\(validPayload.count)"]
            )
            onResponse(response, Int64(validPayload.count))

            switch mode {
            case "valid":
                var offset = 0
                while offset < validPayload.count {
                    let end = min(offset + options.chunkSizeBytes, validPayload.count)
                    try onChunk(validPayload.subdata(in: offset..<end))
                    offset = end
                }
            case "corrupt":
                var tampered = validPayload
                tampered[0] ^= 0xFF
                try onChunk(tampered)
            case "cancelMidStream":
                try onChunk(validPayload.prefix(16 * 1024))
                await cancelStreamGate.enterAndWait()
                try onChunk(validPayload.suffix(from: 16 * 1024))
            default:
                break
            }
            return response
        }

        let releaseAPI = ReleaseAPI(
            transport: noopHTTP,
            downloadTransport: fileDownload,
            endpoints: Self.releaseEndpoints,
            sleepMillis: { _ in },
            jitterMillis: { 0 }
        )
        let updates = AppUpdates(
            releaseAPI: releaseAPI,
            preferencesRepository: prefsRepo,
            installedVersionCode: 100,
            updatesDirectoryURL: updatesDir,
            downloadOptions: HTTPFileDownloadOptions(chunkSizeBytes: 32 * 1024)
        )

        // 1. 正常流式下载 -> SHA-256 核验通过 -> 原子转正为 .ipa 并清理旧版残留。
        updates.startDownload(validRelease)
        await Self.waitUntilDownloadState(of: updates) { state in
            if case .ready = state { return true }
            if case .failed = state { return true }
            return false
        }

        let targetFileURL = updatesDir.appending(path: ipaFileName, directoryHint: .notDirectory)
        XCTAssertEqual(
            updates.downloadState,
            .ready(release: validRelease, fileURL: targetFileURL, fileSizeBytes: Int64(validPayload.count))
        )
        XCTAssertEqual(fileDownload.callCount, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: targetFileURL.path(percentEncoded: false)))
        let afterReadyEntries = try FileManager.default.contentsOfDirectory(atPath: updatesDir.path(percentEncoded: false))
        XCTAssertFalse(afterReadyEntries.contains { $0.hasSuffix(".part") })
        XCTAssertFalse(FileManager.default.fileExists(atPath: staleOldIpa.path(percentEncoded: false)))

        // 2. 同名已校验通过的 .ipa 再次触发下载时，0 网络请求直达 .ready！
        updates.closeDownload()
        XCTAssertEqual(updates.downloadState, .idle)
        updates.startDownload(validRelease)
        await Self.waitUntilDownloadState(of: updates) { state in
            if case .ready = state { return true }
            return false
        }
        XCTAssertEqual(fileDownload.callCount, 1, "已通过 SHA-256 校验的本地缓存应零网络请求复用")

        // 3. SHA-256 校验不匹配时立即删除损坏 .part 文件并落定 .rejected(.updatePackageMismatch)。
        let corruptRelease = AppRelease(
            versionName: "0.2.1",
            versionCode: 201,
            ipaFileName: "Chogumi-0.2.1-Release-unsigned.ipa",
            ipaURL: URL(string: "https://github.com/project-owner/ios-releases/releases/download/v0.2.1/Chogumi-0.2.1-Release-unsigned.ipa")!,
            sha256: validSha,
            isPrerelease: false,
            notes: nil,
            notesKnown: true
        )
        downloadMode.withLock { $0 = "corrupt" }
        updates.startDownload(corruptRelease)
        await Self.waitUntilDownloadState(of: updates) { state in
            if case .failed = state { return true }
            return false
        }
        XCTAssertEqual(
            updates.downloadState,
            .failed(release: corruptRelease, failure: .rejected(.updatePackageMismatch))
        )
        let corruptTarget = updatesDir.appending(path: corruptRelease.ipaFileName, directoryHint: .notDirectory)
        XCTAssertFalse(FileManager.default.fileExists(atPath: corruptTarget.path(percentEncoded: false)))
        let afterCorruptEntries = try FileManager.default.contentsOfDirectory(atPath: updatesDir.path(percentEncoded: false))
        XCTAssertFalse(afterCorruptEntries.contains { $0.hasSuffix(".part") })

        // 4. 在途下载取消安全：分块中途挂起时调用 closeDownload()，状态立即回 .idle，且放行残余分块后绝不覆盖 .idle。
        let cancelRelease = AppRelease(
            versionName: "0.2.2",
            versionCode: 202,
            ipaFileName: "Chogumi-0.2.2-Release-unsigned.ipa",
            ipaURL: URL(string: "https://github.com/project-owner/ios-releases/releases/download/v0.2.2/Chogumi-0.2.2-Release-unsigned.ipa")!,
            sha256: validSha,
            isPrerelease: false,
            notes: nil,
            notesKnown: true
        )
        downloadMode.withLock { $0 = "cancelMidStream" }
        updates.startDownload(cancelRelease)
        await cancelStreamGate.waitUntilEntered()

        updates.closeDownload()
        XCTAssertEqual(updates.downloadState, .idle)

        cancelStreamGate.release()
        await updates.waitForInactiveDownloadWorkers()
        XCTAssertEqual(updates.downloadState, .idle)
        let remainingAfterCancel = (try? FileManager.default.contentsOfDirectory(atPath: updatesDir.path(percentEncoded: false))) ?? []
        XCTAssertFalse(remainingAfterCancel.contains { $0.hasSuffix(".part") })
    }

    // MARK: - 取消后立即重下同一版本的 .part 轮次路径隔离回归测试

    @MainActor
    func testCancelAndImmediateRedownloadSameReleaseDoesNotDeleteActivePartFile() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appending(path: "ChogumiRedownloadRace-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let updatesDir = tempDir.appending(path: "updates", directoryHint: .isDirectory)
        let payload = Data((0..<48_000).map { UInt8(($0 * 11 + 5) & 0xFF) })
        let validSha = Self.sha256Hex(payload)
        let ipaFileName = "Chogumi-0.3.0-Release-unsigned.ipa"
        let release = AppRelease(
            versionName: "0.3.0",
            versionCode: 300,
            ipaFileName: ipaFileName,
            ipaURL: URL(string: "https://github.com/project-owner/ios-releases/releases/download/v0.3.0/\(ipaFileName)")!,
            sha256: validSha,
            isPrerelease: false,
            notes: nil,
            notesKnown: true
        )

        let prefsRepo = PreferencesRepository(backend: FailingPreferencesStorageBackend())
        let noopHTTP = ScriptedUpdateHTTPTransport { req in
            (Data(), ScriptedUpdateHTTPTransport.response(url: req.url!, status: 200))
        }

        let attemptCounter = Mutex(0)
        let attempt1UnwindGate = UpdateAsyncGate()
        let attempt2MidWriteGate = UpdateAsyncGate()

        let fileDownload = ScriptedFileDownloadTransport { request, _, onResponse, onChunk in
            let attemptNumber = attemptCounter.withLock { count -> Int in
                count += 1
                return count
            }
            let response = ScriptedUpdateHTTPTransport.response(
                url: request.url!,
                status: 200,
                headers: ["Content-Length": "\(payload.count)"]
            )
            onResponse(response, Int64(payload.count))

            if attemptNumber == 1 {
                try onChunk(payload.prefix(16 * 1024))
                await attempt1UnwindGate.enterAndWait()
                try onChunk(payload.suffix(from: 16 * 1024))
            } else {
                try onChunk(payload.prefix(16 * 1024))
                await attempt2MidWriteGate.enterAndWait()
                try onChunk(payload.suffix(from: 16 * 1024))
            }
            return response
        }

        let updates = AppUpdates(
            releaseAPI: ReleaseAPI(
                transport: noopHTTP,
                downloadTransport: fileDownload,
                endpoints: Self.releaseEndpoints,
                sleepMillis: { _ in },
                jitterMillis: { 0 }
            ),
            preferencesRepository: prefsRepo,
            installedVersionCode: 100,
            updatesDirectoryURL: updatesDir,
            downloadOptions: HTTPFileDownloadOptions(chunkSizeBytes: 16 * 1024)
        )

        // 1. 启动第 1 轮下载并挂起在首块写盘之后。
        updates.startDownload(release)
        await attempt1UnwindGate.waitUntilEntered()

        // 2. 用户取消下载后立即对同一版本再次点击下载（第 2 轮已建文件并写入首块）。
        updates.closeDownload()
        updates.startDownload(release)
        await attempt2MidWriteGate.waitUntilEntered()

        // 3. 此时放行第 1 轮使其进入 catch 退栈清理自身 .part，不得误删第 2 轮在途 .part。
        attempt1UnwindGate.release()
        await updates.waitForInactiveDownloadWorkers()

        // 4. 放行第 2 轮写完剩余分块并完成 SHA-256 校验，必须成功转正为 .ready。
        attempt2MidWriteGate.release()
        await Self.waitUntilDownloadState(of: updates) { state in
            if case .ready = state { return true }
            if case .failed = state { return true }
            return false
        }

        let targetURL = updatesDir.appending(path: ipaFileName, directoryHint: .notDirectory)
        XCTAssertEqual(
            updates.downloadState,
            .ready(release: release, fileURL: targetURL, fileSizeBytes: Int64(payload.count))
        )
        let dirEntries = try FileManager.default.contentsOfDirectory(atPath: updatesDir.path(percentEncoded: false))
        XCTAssertEqual(dirEntries, [ipaFileName])
    }

    // MARK: - 在途 recheck 保留最新手动失败回调回归测试

    @MainActor
    func testInFlightRecheckPreservesFailureCallbackFromTriggerManualCheckAndPrereleaseToggle() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appending(path: "ChogumiRecheckFailure-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let prefsRepo = PreferencesRepository(backend: FailingPreferencesStorageBackend())
        let optimisticBox = PreferencesSnapshotBox(
            AppPreferencesSnapshot(autoCheckUpdates: true, updatePrerelease: false)
        )
        let sha = Self.sha256Hex(Data("ipa".utf8))
        let stableGate = UpdateAsyncGate()

        let transport = ScriptedUpdateHTTPTransport { request in
            let url = request.url!
            if url.absoluteString.contains("/releases/latest/download/release.json") {
                await stableGate.enterAndWait()
                let body = #"{"versionName":"0.1.0","versionCode":100,"sha256":{"Chogumi-0.1.0-Release-unsigned.ipa":"\#(sha)"}}"#
                return (Data(body.utf8), ScriptedUpdateHTTPTransport.response(url: url, status: 200))
            }
            // 预发布通道返回 HTTP 504 网关超时
            return (Data(), ScriptedUpdateHTTPTransport.response(url: url, status: 504))
        }

        let updates = AppUpdates(
            releaseAPI: ReleaseAPI(transport: transport, endpoints: Self.releaseEndpoints, sleepMillis: { _ in }, jitterMillis: { 0 }),
            preferencesRepository: prefsRepo,
            installedVersionCode: 100,
            updatesDirectoryURL: tempDir.appending(path: "updates", directoryHint: .isDirectory),
            clock: MutableUpdateTestClock(nowMillis: 10_000),
            currentPreferencesProvider: { optimisticBox.value }
        )

        // 首轮由无回调的 checkNow() 启动并处于 .checking 在途状态
        let firstTask = Task { @MainActor in
            await updates.checkNow()
        }
        await stableGate.waitUntilEntered()
        XCTAssertEqual(updates.manualCheck, .checking)

        // 在途切换开启预发布版并传入 onFailure（随后又调用 triggerManualCheck 覆盖为最新回调）
        let staleCallbackCount = Mutex(0)
        let latestFailures = Mutex<[Failure]>([])
        optimisticBox.value.updatePrerelease = true
        updates.handlePrereleasePreferenceChanged(true) { _ in
            staleCallbackCount.withLock { $0 += 1 }
        }
        updates.triggerManualCheck { failure in
            latestFailures.withLock { $0.append(failure) }
        }
        XCTAssertTrue(updates.isRecheckScheduled)

        stableGate.release()
        let finalOutcome = await firstTask.value

        XCTAssertEqual(finalOutcome, .failed(.http(status: 504)))
        XCTAssertEqual(staleCallbackCount.withLock { $0 }, 0)
        XCTAssertEqual(latestFailures.withLock { $0 }, [.http(status: 504)])
        XCTAssertEqual(updates.manualCheck, .idle)
    }

    // MARK: - presentReleaseOffer 同步 0ms 展开与未水合说明后台补拉回归测试

    @MainActor
    func testPresentReleaseOfferPresentsSynchronouslyAndHydratesUnknownReleaseNotes() async throws {
        continueAfterFailure = false
        let tempDir = FileManager.default.temporaryDirectory
            .appending(path: "ChogumiPresentHydrate-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let prefsRepo = PreferencesRepository(backend: FailingPreferencesStorageBackend())
        let sha = Self.sha256Hex(Data("ipa".utf8))
        let holdNotesGate = Mutex(false)
        let notesGate = UpdateAsyncGate()

        let transport = ScriptedUpdateHTTPTransport { request in
            let url = request.url!
            if holdNotesGate.withLock({ $0 }) {
                await notesGate.enterAndWait()
            }
            let body = ###"{"tag_name":"v0.2.0","prerelease":false,"draft":false,"body":"## 更新内容\r\n- 补拉说明成功","assets":[]}"###
            return (Data(body.utf8), ScriptedUpdateHTTPTransport.response(url: url, status: 200))
        }

        let updates = AppUpdates(
            releaseAPI: ReleaseAPI(transport: transport, endpoints: Self.releaseEndpoints, sleepMillis: { _ in }, jitterMillis: { 0 }),
            preferencesRepository: prefsRepo,
            installedVersionCode: 100,
            updatesDirectoryURL: tempDir.appending(path: "updates", directoryHint: .isDirectory),
            clock: MutableUpdateTestClock(nowMillis: 10_000)
        )

        let unhydrated = AppRelease(
            versionName: "0.2.0",
            versionCode: 200,
            ipaFileName: "Chogumi-0.2.0-Release-unsigned.ipa",
            ipaURL: URL(string: "https://github.com/project-owner/ios-releases/releases/download/v0.2.0/Chogumi-0.2.0-Release-unsigned.ipa")!,
            sha256: sha,
            isPrerelease: false,
            notes: nil,
            notesKnown: false
        )

        // 1. 同步 0ms 立即展开面板，随后后台异步补拉 tags/v0.2.0 更新说明并回填 activeOffer 与 knownAvailableRelease。
        updates.presentReleaseOffer(unhydrated)
        XCTAssertEqual(updates.activeOffer?.versionCode, 200)
        XCTAssertEqual(updates.activeOffer?.notesKnown, false)

        await Self.waitUntilKnownRelease(of: updates) {
            $0?.versionCode == 200 && $0?.notesKnown == true
        }

        XCTAssertEqual(updates.knownAvailableRelease?.notesKnown, true)
        XCTAssertEqual(updates.knownAvailableRelease?.notes, "更新内容\n- 补拉说明成功")
        XCTAssertEqual(updates.activeOffer?.notesKnown, true)
        XCTAssertEqual(updates.activeOffer?.notes, "更新内容\n- 补拉说明成功")
        XCTAssertEqual(transport.recordedRequests.count, 1)

        // 2. 若补拉在途期间用户已点关闭（dismissOffer），回填仅更新 knownAvailableRelease，绝不复活已关闭的 activeOffer。
        let unhydratedNext = AppRelease(
            versionName: "0.3.0",
            versionCode: 300,
            ipaFileName: "Chogumi-0.3.0-Release-unsigned.ipa",
            ipaURL: URL(string: "https://github.com/project-owner/ios-releases/releases/download/v0.3.0/Chogumi-0.3.0-Release-unsigned.ipa")!,
            sha256: sha,
            isPrerelease: false,
            notes: nil,
            notesKnown: false
        )
        holdNotesGate.withLock { $0 = true }
        updates.presentReleaseOffer(unhydratedNext)
        await notesGate.waitUntilEntered()
        updates.dismissOffer()
        XCTAssertNil(updates.activeOffer)

        notesGate.release()
        await Self.waitUntilKnownRelease(of: updates) {
            $0?.versionCode == 300 && $0?.notesKnown == true
        }

        XCTAssertEqual(updates.knownAvailableRelease?.versionCode, 300)
        XCTAssertEqual(updates.knownAvailableRelease?.notesKnown, true)
        XCTAssertNil(updates.activeOffer)
    }

    // MARK: - 存储挂起期间主线程同步乐观变更不被挂起前旧快照覆盖回归测试

    @MainActor
    func testReadEffectivePreferencesObservesOptimisticMutationDuringStorageSuspension() async throws {
        final class BlockingSaveBackend: PreferencesStorageBackend, @unchecked Sendable {
            private let snapshotMutex = Mutex<AppPreferencesSnapshot?>(
                AppPreferencesSnapshot(autoCheckUpdates: true, updatePrerelease: false)
            )
            private let enteredState = Mutex<(entered: Bool, waiter: CheckedContinuation<Void, Never>?)>((false, nil))
            let shouldBlockNextSave = Mutex(false)
            let releaseSave = DispatchSemaphore(value: 0)

            func waitUntilEnteredSave() async {
                await withCheckedContinuation { continuation in
                    let alreadyEntered = enteredState.withLock { state -> Bool in
                        if state.entered { return true }
                        state.waiter = continuation
                        return false
                    }
                    if alreadyEntered {
                        continuation.resume()
                    }
                }
            }

            func load() throws -> AppPreferencesSnapshot? {
                snapshotMutex.withLock { $0 }
            }

            func save(_ snapshot: AppPreferencesSnapshot) throws {
                let block = shouldBlockNextSave.withLock { flag -> Bool in
                    if flag {
                        flag = false
                        return true
                    }
                    return false
                }
                if block {
                    let waiter = enteredState.withLock { state -> CheckedContinuation<Void, Never>? in
                        state.entered = true
                        let cont = state.waiter
                        state.waiter = nil
                        return cont
                    }
                    waiter?.resume()
                    releaseSave.wait()
                }
                snapshotMutex.withLock { $0 = snapshot }
            }
        }

        let tempDir = FileManager.default.temporaryDirectory
            .appending(path: "ChogumiPostAwaitOptimistic-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let backend = BlockingSaveBackend()
        let prefsRepo = PreferencesRepository(backend: backend)
        let optimisticBox = PreferencesSnapshotBox(
            AppPreferencesSnapshot(autoCheckUpdates: true, updatePrerelease: false)
        )
        let sha = Self.sha256Hex(Data("ipa".utf8))
        let notesGate = UpdateAsyncGate()

        let transport = ScriptedUpdateHTTPTransport { request in
            let url = request.url!
            if url.absoluteString.contains("/releases/latest/download/release.json") {
                let manifest = #"{"versionName":"0.2.0","versionCode":200,"sha256":{"Chogumi-0.2.0-Release-unsigned.ipa":"\#(sha)"}}"#
                return (Data(manifest.utf8), ScriptedUpdateHTTPTransport.response(url: url, status: 200))
            }
            await notesGate.enterAndWait()
            let tagBody = #"{"tag_name":"v0.2.0","prerelease":false,"draft":false,"body":"更新说明","assets":[]}"#
            return (Data(tagBody.utf8), ScriptedUpdateHTTPTransport.response(url: url, status: 200))
        }

        let updates = AppUpdates(
            releaseAPI: ReleaseAPI(transport: transport, endpoints: Self.releaseEndpoints, sleepMillis: { _ in }, jitterMillis: { 0 }),
            preferencesRepository: prefsRepo,
            installedVersionCode: 100,
            updatesDirectoryURL: tempDir.appending(path: "updates", directoryHint: .isDirectory),
            clock: MutableUpdateTestClock(nowMillis: 50_000),
            currentPreferencesProvider: { optimisticBox.value },
            onSelectAutoCheckUpdates: { optimisticBox.value.autoCheckUpdates = $0 }
        )

        let autoTask = Task { @MainActor in
            await updates.checkIfDue(isColdLaunch: true)
        }
        await notesGate.waitUntilEntered()

        // 占住 PreferencesRepository.Store 串行执行器，使紧随 resolveReleaseNotes 之后的 finalPrefs readEffectivePreferences() 必在 snapshot() 处挂起。
        backend.shouldBlockNextSave.withLock { $0 = true }
        let pendingStoreWrite = Task.detached {
            try await prefsRepo.setThemePreset(.pine)
        }
        await backend.waitUntilEnteredSave()

        // 放行说明请求，让 performAutoCheckLocked 进入 finalPrefs 的 readEffectivePreferences() 并挂起在 await snapshot()。
        notesGate.release()
        for _ in 0..<25 {
            await Task.yield()
        }

        // 在 snapshot() 挂起期间，用户在主线程关闭自动检查（stopCheckingUpdates 同步将 optimisticBox.autoCheckUpdates 置为 false）。
        updates.stopCheckingUpdates()
        XCTAssertFalse(optimisticBox.value.autoCheckUpdates)

        // 释放 Store 挂起，等待整轮自动检查结束：绝不得拿挂起前的旧乐观快照弹出 activeOffer。
        backend.releaseSave.signal()
        _ = try await pendingStoreWrite.value
        await autoTask.value

        XCTAssertNil(updates.activeOffer)
    }

    // MARK: - 最终文件提升与轮次作废原子互斥回归测试

    func testConcurrentAttemptInvalidationNeverDeletesReplacementPromotedPackage() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appending(path: "ChogumiAtomicPromote-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let targetURL = tempDir.appending(path: "Chogumi-0.2.0-Release-unsigned.ipa", directoryHint: .notDirectory)
        let payloadA1 = Data("attempt-1-payload".utf8)
        let payloadA2 = Data("attempt-2-verified-payload".utf8)
        let gate = DownloadAttemptGate()

        var corruptedIteration: Int?
        for iteration in 0..<400 {
            let attempt1 = UUID()
            let attempt2 = UUID()
            let part1 = tempDir.appending(path: "Chogumi-0.2.0-Release-unsigned.ipa.\(attempt1.uuidString).part")
            let part2 = tempDir.appending(path: "Chogumi-0.2.0-Release-unsigned.ipa.\(attempt2.uuidString).part")
            try payloadA1.write(to: part1)
            try? FileManager.default.removeItem(at: targetURL)

            gate.beginAttempt(attempt1)
            let promoted2Box = Mutex<Int64?>(nil)

            DispatchQueue.concurrentPerform(iterations: 2) { index in
                if index == 0 {
                    _ = try? AppUpdates.promoteStagedPackage(
                        partialURL: part1,
                        targetURL: targetURL,
                        updatesDirectoryURL: tempDir,
                        fallbackSizeBytes: Int64(payloadA1.count),
                        for: attempt1,
                        gate: gate
                    )
                    try? FileManager.default.removeItem(at: part1)
                } else {
                    gate.beginAttempt(attempt2)
                    try? payloadA2.write(to: part2)
                    let size = try? AppUpdates.promoteStagedPackage(
                        partialURL: part2,
                        targetURL: targetURL,
                        updatesDirectoryURL: tempDir,
                        fallbackSizeBytes: Int64(payloadA2.count),
                        for: attempt2,
                        gate: gate
                    )
                    promoted2Box.withLock { $0 = size }
                }
            }

            let promoted2 = promoted2Box.withLock { $0 }
            let finalData = try? Data(contentsOf: targetURL)
            if promoted2 != Int64(payloadA2.count) || finalData != payloadA2 {
                corruptedIteration = iteration
                break
            }
        }

        XCTAssertNil(corruptedIteration, "Replacement attempt's promoted IPA was corrupted/deleted at iteration \(corruptedIteration ?? -1)")
    }
}
