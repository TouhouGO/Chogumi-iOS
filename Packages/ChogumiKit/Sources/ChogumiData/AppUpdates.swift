import ChogumiModel
import ChogumiNetwork
import CryptoKit
import Foundation
import Observation
import Synchronization

/// 下载轮次并发守卫：保证取消或新起一轮下载后，旧轮次残余分块写盘与摘要核验回调绝不覆盖当前状态。
final class DownloadAttemptGate: Sendable {
    private struct State {
        var activeAttemptID: UUID?
        var activeTask: Task<Void, Never>?
        var pendingAttachIDs: Set<UUID> = []
        var inFlightTasks: [UUID: Task<Void, Never>] = [:]
    }

    private let state = Mutex(State())

    func beginAttempt(_ id: UUID) {
        let previousTask = state.withLock { current -> Task<Void, Never>? in
            let old = current.activeTask
            current.activeAttemptID = id
            current.activeTask = nil
            return old
        }
        previousTask?.cancel()
    }

    func startWorker(
        for id: UUID,
        operation: @Sendable @escaping () async -> Void
    ) {
        state.withLock { current in
            _ = current.pendingAttachIDs.insert(id)
        }
        let worker = Task.detached(priority: .userInitiated) { [self] in
            defer { self.completeTask(for: id) }
            await operation()
        }
        attachTask(worker, for: id)
    }

    func attachTask(_ task: Task<Void, Never>, for id: UUID) {
        let shouldCancel = state.withLock { current -> Bool in
            let stillRunning = current.pendingAttachIDs.remove(id) != nil
            if stillRunning {
                current.inFlightTasks[id] = task
            }
            guard current.activeAttemptID == id else {
                return true
            }
            if stillRunning {
                current.activeTask = task
            }
            return false
        }
        if shouldCancel {
            task.cancel()
        }
    }

    private func completeTask(for id: UUID) {
        state.withLock { current in
            current.pendingAttachIDs.remove(id)
            current.inFlightTasks.removeValue(forKey: id)
            if current.activeAttemptID == id {
                current.activeTask = nil
            }
        }
    }

    func waitForInactiveTasks() async {
        while true {
            let tasks = state.withLock { current in
                current.inFlightTasks
                    .filter { $0.key != current.activeAttemptID }
                    .map(\.value)
            }
            guard !tasks.isEmpty else { return }
            for task in tasks {
                await task.value
            }
        }
    }

    func isCurrent(_ id: UUID) -> Bool {
        state.withLock { $0.activeAttemptID == id }
    }

    func cancelActive() {
        let previousTask = state.withLock { current -> Task<Void, Never>? in
            let old = current.activeTask
            current.activeAttemptID = nil
            current.activeTask = nil
            return old
        }
        previousTask?.cancel()
    }

    /// 在持有轮次互斥锁期间原子校验 `id` 仍为活跃轮次并执行共享目录或目标文件临界区操作；
    /// 与 `beginAttempt` / `cancelActive` 严格互斥，根除独立 `isCurrent` 检查后被线程抢占引发的误删竞态。
    func withActiveAttempt<R>(
        _ id: UUID,
        body: () throws -> R
    ) rethrows -> R? {
        try state.withLock { current in
            guard current.activeAttemptID == id else {
                return nil
            }
            return try body()
        }
    }
}

/// 应用内检查更新与 `.ipa` 安装包下载校验协调器（应用级单一真源）：
/// - 自动检查与手动检查共用 `AsyncSerialLock` 串行化；
/// - 自动检查任何异常 100% 静默且不记录 `updateCheckedAtMillis`，仅远端检查成功后记录时刻；
/// - 手动检查无视自动开关与已忽略版本，具备视图层 `recheck` 与数据层同步偏好通道复核双层防串台守卫；
/// - 下载在独立轮次锁下流式写入 `.part` 临时文件并经 `CryptoKit.SHA256` 流式校验，通过后原子转正并清理旧版残留，
///   同名已校验通过的 `.ipa` 再次触发下载时零网络请求直达 `.ready`。
@Observable
@MainActor
public final class AppUpdates {
    nonisolated private static let partialFileSuffix = ".part"
    nonisolated private static let hashReadChunkBytes = 64 * 1024

    // MARK: - 供界面直接观察的状态

    public private(set) var manualCheck: ManualUpdateCheck = .idle
    public private(set) var activeOffer: AppRelease?
    public private(set) var knownAvailableRelease: AppRelease?
    public private(set) var downloadState: UpdateDownloadState = .idle
    public private(set) var isRecheckScheduled = false

    // MARK: - 依赖与内部状态

    @ObservationIgnored public let installedVersionCode: Int
    @ObservationIgnored public let updatesDirectoryURL: URL

    @ObservationIgnored private let releaseAPI: ReleaseAPI?

    public var isConfigured: Bool { releaseAPI != nil }
    @ObservationIgnored private let preferencesRepository: PreferencesRepository
    @ObservationIgnored private let clock: any AppClock
    @ObservationIgnored private let downloadOptions: HTTPFileDownloadOptions
    @ObservationIgnored private let currentPreferencesProvider: (@MainActor () -> AppPreferencesSnapshot?)?
    @ObservationIgnored private let onSelectAutoCheckUpdates: (@MainActor (Bool) -> Void)?
    @ObservationIgnored private let onSelectIgnoredVersionCode: (@MainActor (Int?) -> Void)?

    @ObservationIgnored private let checkLock = AsyncSerialLock()
    @ObservationIgnored private let attemptGate = DownloadAttemptGate()
    @ObservationIgnored private var isManualCheckRunning = false
    @ObservationIgnored private var recheck = false
    @ObservationIgnored private var activeManualCheckTask: Task<Outcome<AppRelease?>, Never>?
    @ObservationIgnored private var activeNotesHydrationTask: Task<Void, Never>?
    @ObservationIgnored private var pendingManualFailureHandler: (@MainActor (Failure) -> Void)?
    @ObservationIgnored private var hasPerformedColdLaunchCheck = false

    public init(
        releaseAPI: ReleaseAPI?,
        preferencesRepository: PreferencesRepository,
        installedVersionCode: Int,
        updatesDirectoryURL: URL? = nil,
        clock: any AppClock = SystemClock(),
        downloadOptions: HTTPFileDownloadOptions = HTTPFileDownloadOptions(),
        currentPreferencesProvider: (@MainActor () -> AppPreferencesSnapshot?)? = nil,
        onSelectAutoCheckUpdates: (@MainActor (Bool) -> Void)? = nil,
        onSelectIgnoredVersionCode: (@MainActor (Int?) -> Void)? = nil
    ) {
        self.releaseAPI = releaseAPI
        self.preferencesRepository = preferencesRepository
        self.installedVersionCode = installedVersionCode
        self.updatesDirectoryURL = updatesDirectoryURL ?? Self.defaultUpdatesDirectoryURL()
        self.clock = clock
        self.downloadOptions = downloadOptions
        self.currentPreferencesProvider = currentPreferencesProvider
        self.onSelectAutoCheckUpdates = onSelectAutoCheckUpdates
        self.onSelectIgnoredVersionCode = onSelectIgnoredVersionCode
    }

    isolated deinit {
        activeManualCheckTask?.cancel()
        activeNotesHydrationTask?.cancel()
        attemptGate.cancelActive()
    }

    public static func defaultUpdatesDirectoryURL() -> URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return caches.appending(path: "updates", directoryHint: .isDirectory)
    }

    /// 返回当前已知但未被用户忽略的待更新版本（供设置一级页入口徽标与二级页提示行派生展示）。
    public func unignoredAvailableRelease(ignoredVersionCode: Int?) -> AppRelease? {
        updateOfferOf(
            enabled: true,
            latest: knownAvailableRelease,
            installedVersionCode: installedVersionCode,
            ignoredVersionCode: ignoredVersionCode
        )
    }

    // MARK: - 自动检查（前台时机驱动，失败静默）

    /// 由应用壳层在每次进入前台（`scenePhase == .active`）时调用：
    /// 进程内首次调用按冷启动处理，后续回前台按热恢复处理。
    public func checkOnForegroundIfNeeded() async {
        let coldLaunch = !hasPerformedColdLaunchCheck
        hasPerformedColdLaunchCheck = true
        await checkIfDue(isColdLaunch: coldLaunch)
    }

    /// 执行一次自动检查判定：仅在开关开启且满足间隔时发起请求；
    /// 任何存储或网络失败均静默退出且不更新 `updateCheckedAtMillis`。
    public func checkIfDue(isColdLaunch: Bool) async {
        do {
            try await checkLock.withCancellationLock { [weak self] in
                guard let self else { return }
                await self.performAutoCheckLocked(isColdLaunch: isColdLaunch)
            }
        } catch {
            // 任务取消静默退出
        }
    }

    private func performAutoCheckLocked(isColdLaunch: Bool) async {
        guard let releaseAPI, let initialPrefs = await readEffectivePreferences().valueOrNil else {
            return
        }
        let now = clock.nowMillis()
        let due = updateCheckDue(
            enabled: initialPrefs.autoCheckUpdates,
            interval: initialPrefs.updateCheckInterval,
            isColdLaunch: isColdLaunch,
            lastCheckedAtMillis: initialPrefs.updateCheckedAtMillis,
            nowMillis: now
        )
        guard due else { return }

        let requestedPrerelease = initialPrefs.updatePrerelease
        let fetchedOutcome: Outcome<AppRelease>
        do {
            fetchedOutcome = try await outcomeOf { [releaseAPI] in
                try await releaseAPI.fetchLatestRelease(includePrerelease: requestedPrerelease)
            }
        } catch {
            return
        }

        guard case .success(let latestRelease) = fetchedOutcome else {
            return
        }

        // 远端版本成功读取后才记录检查时刻；失败不记录以便下次进前台自动重试。
        _ = try? await storageOutcomeOf { [preferencesRepository, clock] in
            try await preferencesRepository.setUpdateCheckedAtMillis(clock.nowMillis())
        }

        guard let postFetchPrefs = await readEffectivePreferences().valueOrNil,
              postFetchPrefs.updatePrerelease == requestedPrerelease else {
            // 请求期间用户切换了预发布通道：丢弃旧通道结果，等下一时机按新通道检查。
            return
        }

        let available = updateOfferOf(
            enabled: true,
            latest: latestRelease,
            installedVersionCode: installedVersionCode,
            ignoredVersionCode: nil
        )
        knownAvailableRelease = available

        guard let offerCandidate = updateOfferOf(
            enabled: postFetchPrefs.autoCheckUpdates,
            latest: latestRelease,
            installedVersionCode: installedVersionCode,
            ignoredVersionCode: postFetchPrefs.ignoredUpdateVersionCode
        ) else {
            return
        }

        let resolvedOffer: AppRelease
        do {
            resolvedOffer = try await releaseAPI.resolveReleaseNotes(for: offerCandidate)
        } catch {
            return
        }

        guard let finalPrefs = await readEffectivePreferences().valueOrNil,
              finalPrefs.updatePrerelease == requestedPrerelease,
              updateOfferOf(
                enabled: finalPrefs.autoCheckUpdates,
                latest: resolvedOffer,
                installedVersionCode: installedVersionCode,
                ignoredVersionCode: finalPrefs.ignoredUpdateVersionCode
              ) != nil else {
            return
        }

        knownAvailableRelease = resolvedOffer
        if case .idle = downloadState {
            activeOffer = resolvedOffer
        }
    }

    // MARK: - 手动检查与通道切换联动

    /// 供「接收预发布版」开关变更后调用：
    /// - 开启时：立即发起手动检查（若已在 `.checking` 则自动记下 `recheck = true` 续查）；
    /// - 关闭时：清理缓存的预发布候选，若当前正在 `.checking` 同样标记 `recheck = true` 使落定结果严格对齐正式通道。
    public func handlePrereleasePreferenceChanged(_ isEnabled: Bool, onFailure: (@MainActor (Failure) -> Void)? = nil) {
        if !isEnabled {
            if knownAvailableRelease?.isPrerelease == true {
                knownAvailableRelease = nil
            }
            if activeOffer?.isPrerelease == true {
                activeOffer = nil
            }
            if isManualCheckRunning {
                if let onFailure {
                    pendingManualFailureHandler = onFailure
                }
                recheck = true
                isRecheckScheduled = true
            }
            return
        }

        triggerManualCheck(onFailure: onFailure)
    }

    /// 供界面按钮触发手动检查（非阻塞启动，失败时回调 `onFailure`；若已在检查中则更新回调并排入 `recheck`）。
    public func triggerManualCheck(onFailure: (@MainActor (Failure) -> Void)? = nil) {
        guard isConfigured else {
            onFailure?(.rejected(.updateSourceUnavailable))
            return
        }
        if let onFailure {
            pendingManualFailureHandler = onFailure
        }
        if isManualCheckRunning {
            recheck = true
            isRecheckScheduled = true
            return
        }
        Task { @MainActor [weak self] in
            guard let self else { return }
            _ = await self.checkNow()
        }
    }

    /// 立即检查更新：无视自动检查开关与已忽略版本；
    /// 若已在 `.checking` 状态被再次调用，自动记录 `recheck = true` 并在本轮结束后无缝再查一次；
    /// 若请求在途期间预发布通道偏好发生变化，自动按最新通道重查后再落定。
    @discardableResult
    public func checkNow() async -> Outcome<AppRelease?> {
        guard isConfigured else { return .failed(.rejected(.updateSourceUnavailable)) }
        if isManualCheckRunning, let existingTask = activeManualCheckTask {
            recheck = true
            isRecheckScheduled = true
            return await existingTask.value
        }

        isManualCheckRunning = true
        recheck = false
        isRecheckScheduled = false
        manualCheck = .checking

        let task = Task<Outcome<AppRelease?>, Never> { @MainActor [weak self] in
            guard let self else {
                return .failed(.interrupted)
            }
            return await self.executeManualCheckCycle()
        }
        activeManualCheckTask = task
        return await task.value
    }

    private func executeManualCheckCycle() async -> Outcome<AppRelease?> {
        var settledOutcome: Outcome<AppRelease?> = .failed(.interrupted)

        do {
            settledOutcome = try await checkLock.withCancellationLock { [weak self] in
                guard let self else { return .failed(.interrupted) }
                return await self.runManualCheckLockedLoop()
            }
        } catch {
            settledOutcome = .failed(.interrupted)
        }

        let failureHandler = pendingManualFailureHandler
        pendingManualFailureHandler = nil
        isManualCheckRunning = false
        activeManualCheckTask = nil
        recheck = false
        isRecheckScheduled = false

        switch settledOutcome {
        case .success(nil):
            knownAvailableRelease = nil
            manualCheck = .upToDate
        case .success(let release?):
            knownAvailableRelease = release
            manualCheck = .idle
            if case .idle = downloadState {
                activeOffer = release
            }
        case .failed(let failure):
            manualCheck = .idle
            failureHandler?(failure)
        }

        return settledOutcome
    }

    private func runManualCheckLockedLoop() async -> Outcome<AppRelease?> {
        guard let releaseAPI else { return .failed(.rejected(.updateSourceUnavailable)) }
        while true {
            if Task.isCancelled {
                return .failed(.interrupted)
            }

            let prefsOutcome = await readEffectivePreferences()
            let requestedPrerelease: Bool
            switch prefsOutcome {
            case .failed(let failure):
                if consumeRecheckIfScheduled() {
                    continue
                }
                return .failed(failure)
            case .success(let prefs):
                requestedPrerelease = prefs.updatePrerelease
            }

            let fetchedOutcome: Outcome<AppRelease>
            do {
                fetchedOutcome = try await outcomeOf { [releaseAPI] in
                    try await releaseAPI.fetchLatestRelease(includePrerelease: requestedPrerelease)
                }
            } catch {
                return .failed(.interrupted)
            }

            if consumeRecheckIfScheduled() {
                continue
            }

            switch fetchedOutcome {
            case .failed(let failure):
                if !(await prereleaseMatches(requestedPrerelease)) {
                    continue
                }
                return .failed(failure)

            case .success(let latestRelease):
                _ = try? await storageOutcomeOf { [preferencesRepository, clock] in
                    try await preferencesRepository.setUpdateCheckedAtMillis(clock.nowMillis())
                }

                if !(await prereleaseMatches(requestedPrerelease)) || consumeRecheckIfScheduled() {
                    continue
                }

                let offerCandidate = updateOfferOf(
                    enabled: true,
                    latest: latestRelease,
                    installedVersionCode: installedVersionCode,
                    ignoredVersionCode: nil
                )
                guard let offerCandidate else {
                    return .success(nil)
                }

                let resolvedOffer: AppRelease
                do {
                    resolvedOffer = try await releaseAPI.resolveReleaseNotes(for: offerCandidate)
                } catch {
                    return .failed(.interrupted)
                }

                if !(await prereleaseMatches(requestedPrerelease)) || consumeRecheckIfScheduled() {
                    continue
                }

                return .success(resolvedOffer)
            }
        }
    }

    private func consumeRecheckIfScheduled() -> Bool {
        guard recheck else { return false }
        recheck = false
        isRecheckScheduled = false
        return true
    }

    private func prereleaseMatches(_ expected: Bool) async -> Bool {
        guard let prefs = await readEffectivePreferences().valueOrNil else {
            return false
        }
        return prefs.updatePrerelease == expected
    }

    private func readEffectivePreferences() async -> Outcome<AppPreferencesSnapshot> {
        let storedOutcome: Outcome<AppPreferencesSnapshot>
        do {
            storedOutcome = try await storageOutcomeOf { [preferencesRepository] in
                try await preferencesRepository.snapshot()
            }
        } catch {
            return .failed(.interrupted)
        }

        // 必须在存储挂起恢复回主线程之后再读取实时同步乐观快照，避免挂起期间的主线程开关变更被旧值覆盖。
        let optimistic = currentPreferencesProvider?()
        switch (optimistic, storedOutcome) {
        case (let opt?, .success(let stored)):
            var merged = opt
            if merged.updateCheckedAtMillis == nil {
                merged.updateCheckedAtMillis = stored.updateCheckedAtMillis
            } else if let storedChecked = stored.updateCheckedAtMillis,
                      let optChecked = merged.updateCheckedAtMillis,
                      storedChecked > optChecked {
                merged.updateCheckedAtMillis = storedChecked
            }
            return .success(merged)
        case (let opt?, .failed):
            return .success(opt)
        case (nil, let outcome):
            return outcome
        }
    }

    // MARK: - 提示弹窗三动作（暂关 / 忽略此版 / 不再提示）

    /// 主动展开已知待装版本的更新面板（供设置「版本更新」页对已发现新版 0ms 直接重开；若更新说明尚未水合则在后台异步补拉并按版本号回填，下载进行中时不覆盖进度态）。
    public func presentReleaseOffer(_ release: AppRelease) {
        guard case .idle = downloadState else { return }
        let effectiveRelease: AppRelease
        if let existing = knownAvailableRelease,
           existing.versionCode == release.versionCode,
           existing.notesKnown,
           !release.notesKnown {
            effectiveRelease = existing
        } else {
            effectiveRelease = release
        }
        knownAvailableRelease = effectiveRelease
        activeOffer = effectiveRelease

        guard !effectiveRelease.notesKnown else { return }
        activeNotesHydrationTask?.cancel()
        activeNotesHydrationTask = Task { @MainActor [weak self] in
            guard let self else { return }
            guard let api = self.releaseAPI,
                  let resolved = try? await api.resolveReleaseNotes(for: effectiveRelease),
                  !Task.isCancelled else {
                return
            }
            if self.knownAvailableRelease?.versionCode == resolved.versionCode {
                self.knownAvailableRelease = resolved
            }
            if case .idle = self.downloadState,
               self.activeOffer?.versionCode == resolved.versionCode {
                self.activeOffer = resolved
            }
        }
    }

    /// 仅关闭当前更新提示面板（保留 `knownAvailableRelease`，下次满足自动检查条件时仍会提示）。
    public func dismissOffer() {
        activeOffer = nil
    }

    /// 忽略指定版本：该 `versionCode` 及更早版本不再自动弹窗，后续更高版本照常提示，手动「立即检查」不受影响。
    public func ignoreOffer(_ release: AppRelease) {
        activeOffer = nil
        let versionCode = release.versionCode
        if let onSelectIgnoredVersionCode {
            onSelectIgnoredVersionCode(versionCode)
        } else {
            let repo = preferencesRepository
            Task {
                _ = try? await storageOutcomeOf {
                    try await repo.setIgnoredUpdateVersionCode(versionCode)
                }
            }
        }
    }

    /// 不再提示：关闭「自动检查更新」开关并收起当前面板（用户随时可在「设置 › 版本更新」中重新开启）。
    public func stopCheckingUpdates() {
        activeOffer = nil
        if let onSelectAutoCheckUpdates {
            onSelectAutoCheckUpdates(false)
        } else {
            let repo = preferencesRepository
            Task {
                _ = try? await storageOutcomeOf {
                    try await repo.setAutoCheckUpdates(false)
                }
            }
        }
    }

    // MARK: - 应用内流式下载与 CryptoKit.SHA256 强校验

    /// 启动（或重试）下载指定版本的 `.ipa` 安装包；若存在上一轮在途下载则先取消并作废其回调令牌。
    public func startDownload(_ release: AppRelease) {
        guard let releaseAPI else { return }
        activeOffer = nil
        let attemptID = UUID()
        attemptGate.beginAttempt(attemptID)
        downloadState = .downloading(
            release: release,
            receivedBytes: 0,
            totalBytes: nil,
            isVerifying: false
        )

        let api = releaseAPI
        let directoryURL = updatesDirectoryURL
        let options = downloadOptions
        let gate = attemptGate

        attemptGate.startWorker(for: attemptID) { [weak self] in
            await Self.performDownloadAttempt(
                attemptID: attemptID,
                release: release,
                releaseAPI: api,
                updatesDirectoryURL: directoryURL,
                options: options,
                gate: gate,
                owner: self
            )
        }
    }

    /// 取消当前下载，或在下载完成/失败后关闭下载面板（已通过 SHA-256 校验的正式 `.ipa` 保留在缓存目录供免重下复用）。
    public func closeDownload() {
        attemptGate.cancelActive()
        downloadState = .idle
    }

    /// 供测试确定性等待所有已取消或已被新轮次取代的后台下载任务完成退栈与 `.part` 临时文件清理。
    func waitForInactiveDownloadWorkers() async {
        await attemptGate.waitForInactiveTasks()
    }

    // MARK: - 后台文件读写与流式 SHA-256 核验

    nonisolated private static func performDownloadAttempt(
        attemptID: UUID,
        release: AppRelease,
        releaseAPI: ReleaseAPI,
        updatesDirectoryURL: URL,
        options: HTTPFileDownloadOptions,
        gate: DownloadAttemptGate,
        owner: AppUpdates?
    ) async {
        guard isSafeSingleFileName(release.ipaFileName) else {
            await publishDownloadState(
                .failed(release: release, failure: .badResponse),
                for: attemptID,
                gate: gate,
                owner: owner
            )
            return
        }

        let fm = FileManager.default
        let targetURL = updatesDirectoryURL.appending(path: release.ipaFileName, directoryHint: .notDirectory)
        let partialURL = updatesDirectoryURL.appending(
            path: "\(release.ipaFileName).\(attemptID.uuidString)\(partialFileSuffix)",
            directoryHint: .notDirectory
        )

        do {
            try Task.checkCancellation()
            guard gate.isCurrent(attemptID) else { return }

            let didPrepareDirectory: Bool
            do {
                didPrepareDirectory = try gate.withActiveAttempt(attemptID) {
                    if !fm.fileExists(atPath: updatesDirectoryURL.path(percentEncoded: false)) {
                        try fm.createDirectory(at: updatesDirectoryURL, withIntermediateDirectories: true)
                    }
                    cleanupDirectoryLocked(
                        directoryURL: updatesDirectoryURL,
                        keeping: [targetURL, partialURL],
                        activeAttemptID: attemptID
                    )
                    return true
                } ?? false
            } catch {
                throw Failure.storage
            }
            guard didPrepareDirectory else { return }

            // 缓存直出快路径：若同名 .ipa 已存在且流式 SHA-256 完全匹配，0 网络请求直接进入 .ready。
            if let verifiedSize = try verifyExistingTargetIfPresent(
                at: targetURL,
                expectedSha256: release.sha256,
                for: attemptID,
                gate: gate
            ) {
                await publishDownloadState(
                    .ready(release: release, fileURL: targetURL, fileSizeBytes: verifiedSize),
                    for: attemptID,
                    gate: gate,
                    owner: owner
                )
                return
            }

            try Task.checkCancellation()
            guard gate.isCurrent(attemptID) else { return }

            do {
                if fm.fileExists(atPath: partialURL.path(percentEncoded: false)) {
                    try fm.removeItem(at: partialURL)
                }
                guard fm.createFile(atPath: partialURL.path(percentEncoded: false), contents: nil) else {
                    throw Failure.storage
                }
            } catch let failure as Failure {
                throw failure
            } catch {
                throw Failure.storage
            }

            let writeHandle: FileHandle
            do {
                writeHandle = try FileHandle(forWritingTo: partialURL)
            } catch {
                try? fm.removeItem(at: partialURL)
                throw Failure.storage
            }

            final class StreamProgressTracker: Sendable {
                private struct Inner {
                    var receivedBytes: Int64 = 0
                    var totalBytes: Int64?
                }
                private let mutex = Mutex(Inner())

                func recordTotal(_ total: Int64?) -> (Int64, Int64?) {
                    mutex.withLock {
                        $0.totalBytes = total
                        return ($0.receivedBytes, $0.totalBytes)
                    }
                }

                func addChunk(_ count: Int) -> (Int64, Int64?) {
                    mutex.withLock {
                        $0.receivedBytes += Int64(count)
                        return ($0.receivedBytes, $0.totalBytes)
                    }
                }

                var snapshot: (Int64, Int64?) {
                    mutex.withLock { ($0.receivedBytes, $0.totalBytes) }
                }
            }

            let tracker = StreamProgressTracker()

            do {
                _ = try await releaseAPI.downloadPackage(
                    for: release,
                    options: options,
                    onResponse: { [weak owner] _, totalBytes in
                        guard gate.isCurrent(attemptID) else { return }
                        let (received, total) = tracker.recordTotal(totalBytes)
                        Task { @MainActor [weak owner] in
                            guard let owner, gate.isCurrent(attemptID) else { return }
                            owner.downloadState = .downloading(
                                release: release,
                                receivedBytes: received,
                                totalBytes: total,
                                isVerifying: false
                            )
                        }
                    },
                    onChunk: { [weak owner] chunk in
                        if Task.isCancelled || !gate.isCurrent(attemptID) {
                            throw CancellationError()
                        }
                        guard !chunk.isEmpty else { return }
                        do {
                            try writeHandle.write(contentsOf: chunk)
                        } catch {
                            throw Failure.storage
                        }
                        let (received, total) = tracker.addChunk(chunk.count)
                        guard gate.isCurrent(attemptID) else {
                            throw CancellationError()
                        }
                        Task { @MainActor [weak owner] in
                            guard let owner, gate.isCurrent(attemptID) else { return }
                            owner.downloadState = .downloading(
                                release: release,
                                receivedBytes: received,
                                totalBytes: total,
                                isVerifying: false
                            )
                        }
                    }
                )
                do {
                    try writeHandle.close()
                } catch {
                    throw Failure.storage
                }
            } catch {
                try? writeHandle.close()
                try? fm.removeItem(at: partialURL)
                throw error
            }

            try Task.checkCancellation()
            guard gate.isCurrent(attemptID) else {
                try? fm.removeItem(at: partialURL)
                return
            }

            let (writtenBytes, knownTotal) = tracker.snapshot
            await publishDownloadState(
                .downloading(
                    release: release,
                    receivedBytes: writtenBytes,
                    totalBytes: knownTotal ?? writtenBytes,
                    isVerifying: true
                ),
                for: attemptID,
                gate: gate,
                owner: owner
            )

            let actualDigest: String
            do {
                actualDigest = try sha256HexOfFile(at: partialURL)
            } catch let cancel as CancellationError {
                try? fm.removeItem(at: partialURL)
                throw cancel
            } catch {
                try? fm.removeItem(at: partialURL)
                throw Failure.storage
            }

            guard actualDigest == release.sha256.lowercased() else {
                try? fm.removeItem(at: partialURL)
                throw Failure.rejected(.updatePackageMismatch)
            }

            let promotedSizeBytes: Int64?
            do {
                promotedSizeBytes = try promoteStagedPackage(
                    partialURL: partialURL,
                    targetURL: targetURL,
                    updatesDirectoryURL: updatesDirectoryURL,
                    fallbackSizeBytes: writtenBytes,
                    for: attemptID,
                    gate: gate
                )
            } catch {
                try? fm.removeItem(at: partialURL)
                throw Failure.storage
            }

            guard let finalSizeBytes = promotedSizeBytes else {
                try? fm.removeItem(at: partialURL)
                return
            }

            await publishDownloadState(
                .ready(release: release, fileURL: targetURL, fileSizeBytes: finalSizeBytes),
                for: attemptID,
                gate: gate,
                owner: owner
            )
        } catch is CancellationError {
            try? fm.removeItem(at: partialURL)
        } catch {
            try? fm.removeItem(at: partialURL)
            guard gate.isCurrent(attemptID), !Task.isCancelled else { return }
            let mapped: Failure
            do {
                mapped = try classifyFailure(error)
            } catch {
                return
            }
            await publishDownloadState(
                .failed(release: release, failure: mapped),
                for: attemptID,
                gate: gate,
                owner: owner
            )
        }
    }

    nonisolated static func promoteStagedPackage(
        partialURL: URL,
        targetURL: URL,
        updatesDirectoryURL: URL,
        fallbackSizeBytes: Int64,
        for attemptID: UUID,
        gate: DownloadAttemptGate
    ) throws -> Int64? {
        let fm = FileManager.default
        return try gate.withActiveAttempt(attemptID) {
            if fm.fileExists(atPath: targetURL.path(percentEncoded: false)) {
                try fm.removeItem(at: targetURL)
            }
            try fm.moveItem(at: partialURL, to: targetURL)
            cleanupDirectoryLocked(
                directoryURL: updatesDirectoryURL,
                keeping: [targetURL],
                activeAttemptID: attemptID
            )
            let attrs = try fm.attributesOfItem(atPath: targetURL.path(percentEncoded: false))
            return (attrs[.size] as? NSNumber)?.int64Value ?? fallbackSizeBytes
        }
    }

    nonisolated private static func publishDownloadState(
        _ nextState: UpdateDownloadState,
        for attemptID: UUID,
        gate: DownloadAttemptGate,
        owner: AppUpdates?
    ) async {
        guard gate.isCurrent(attemptID) else { return }
        await MainActor.run {
            guard let owner, gate.isCurrent(attemptID) else { return }
            owner.downloadState = nextState
        }
    }

    /// 流式计算本地文件的 64 位小写十六进制 SHA-256 摘要，每次最多读取 64 KB。
    nonisolated public static func sha256HexOfFile(at fileURL: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer {
            try? handle.close()
        }

        var hasher = SHA256()
        while true {
            try Task.checkCancellation()
            guard let chunk = try handle.read(upToCount: hashReadChunkBytes),
                  !chunk.isEmpty else {
                break
            }
            hasher.update(data: chunk)
        }
        let digest = hasher.finalize()
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    nonisolated private static func verifyExistingTargetIfPresent(
        at targetURL: URL,
        expectedSha256: String,
        for attemptID: UUID,
        gate: DownloadAttemptGate
    ) throws -> Int64? {
        let fm = FileManager.default
        let path = targetURL.path(percentEncoded: false)
        guard gate.isCurrent(attemptID), fm.fileExists(atPath: path) else {
            return nil
        }
        let removeCorruptTargetIfStillActive = {
            _ = gate.withActiveAttempt(attemptID) {
                try? fm.removeItem(at: targetURL)
            }
        }
        do {
            let attrs = try fm.attributesOfItem(atPath: path)
            let fileType = attrs[.type] as? FileAttributeType
            guard fileType == .typeRegular else {
                removeCorruptTargetIfStillActive()
                return nil
            }
            let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
            guard size > 0 else {
                removeCorruptTargetIfStillActive()
                return nil
            }
            let digest = try sha256HexOfFile(at: targetURL)
            if digest == expectedSha256.lowercased() {
                return gate.withActiveAttempt(attemptID) {
                    fm.fileExists(atPath: path) ? size : nil
                } ?? nil
            }
            removeCorruptTargetIfStillActive()
            return nil
        } catch let cancel as CancellationError {
            throw cancel
        } catch {
            removeCorruptTargetIfStillActive()
            return nil
        }
    }

    nonisolated private static func cleanupDirectoryLocked(
        directoryURL: URL,
        keeping keptURLs: [URL],
        activeAttemptID: UUID
    ) {
        let fm = FileManager.default
        let keptSet = Set(keptURLs.map(\.standardizedFileURL))
        guard let entries = try? fm.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: nil
        ) else {
            return
        }
        for entry in entries {
            if keptSet.contains(entry.standardizedFileURL) {
                continue
            }
            if entry.lastPathComponent.contains(activeAttemptID.uuidString) {
                continue
            }
            try? fm.removeItem(at: entry)
        }
    }

    nonisolated private static func isSafeSingleFileName(_ name: String) -> Bool {
        guard name.count > 4,
              name.hasSuffix(".ipa"),
              name.trimmingCharacters(in: .whitespacesAndNewlines) == name,
              !name.contains("/"),
              !name.contains("\\"),
              !name.contains(".."),
              (name as NSString).lastPathComponent == name else {
            return false
        }
        return true
    }
}
