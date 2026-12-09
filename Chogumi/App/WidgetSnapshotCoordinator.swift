import BackgroundTasks
import ChogumiData
import ChogumiModel
import ChogumiNetwork
import ChogumiUI
import Foundation
import ImageIO
import Synchronization
import UIKit
import WidgetKit

/// 主 App 侧桌面小组件快照协调器（`@MainActor` 单一真源）：
/// - 订阅会话、首页进度、收藏、逐集状态、在途勾选、放送表、时刻表、NSFW 与主题配色变化；
/// - 采用单飞 + 脏标记合并高频触发（不用 `Task.sleep` 防抖），仅在语义内容变化时写盘并通知对应 `kind` 刷新；
/// - 负责在主 App 内按 3x 像素上限导出 JPEG 缩略图至 App Group 容器并清理孤立封面文件；
/// - 若无 App Group 权限（例如免费账号侧载被剥离权限）静默跳过写盘，不抛错、不影响主 App 任何功能。
@MainActor
final class WidgetSnapshotCoordinator {
    private static let coverFetchTimeoutSeconds: TimeInterval = 3.0
    private static let posterUpgradeTotalBudgetSeconds: TimeInterval = 8.0
    private static let coverExportLimit = 10
    private static let posterExportLimit = 24
    private static let coverJpegQuality: CGFloat = 0.8

    struct InstalledContinueWidgetsState: Sendable, Equatable {
        let hasAnyInstalledWidget: Bool
        let hasInstalledContinueWidget: Bool
        let pinnedSubjectIds: [Int]

        nonisolated init(
            hasAnyInstalledWidget: Bool = false,
            hasInstalledContinueWidget: Bool,
            pinnedSubjectIds: [Int]
        ) {
            self.hasAnyInstalledWidget = hasAnyInstalledWidget || hasInstalledContinueWidget
            self.hasInstalledContinueWidget = hasInstalledContinueWidget
            self.pinnedSubjectIds = pinnedSubjectIds
        }
    }

    private struct CoverExportResult {
        let coverFilesBySubject: [Int: String]
        let missingUpgradeURLs: [URL]
    }

    private let source: WidgetSnapshotSource
    private let airingReminderSource: AiringReminderSource
    private let authRepository: AuthRepository
    private let tokenStore: TokenStore
    private let homeRepository: HomeRepository
    private let collectionStore: CollectionStore
    private let watchStateStore: WatchStateStore
    private let calendarRepository: CalendarRepository
    private let airingTimeRepository: AiringTimeRepository
    private let nsfwPreferenceRepository: NsfwPreferenceRepository
    private let preferencesRepository: PreferencesRepository
    private let epTapCoordinator: EpTapCoordinator
    private let imageCacheRepository: ImageCacheRepository
    private let clock: any AppClock
    private let widgetsDirectoryProvider: () -> URL?
    private let reloadTimelines: (String) -> Void
    private let installedContinueWidgetsProvider: () async -> InstalledContinueWidgetsState
    private let beginBackgroundTask: WidgetMarkWatchedExecutor.BeginBackgroundTask

    private var isStarted = false
    private var isRebuilding = false
    private var needsAnotherRebuild = false
    private var pendingForceReloadKinds: Set<String> = []
    private var pendingNeedsReload = false
    private var pendingNeedsFreshInstalledWidgets = false
    private var rebuildWaiters: [CheckedContinuation<[String], Never>] = []
    private var lastWrittenSnapshot: WidgetSnapshot?
    private var lastKnownHasInstalledWidgets: Bool?
    private var lastKnownInstalledWidgetsState: InstalledContinueWidgetsState?
    private var overlayStore = WidgetAccountOverlayStore()
    private var markWatchedExecutorStorage: WidgetMarkWatchedExecutor?
    private var deferredWatchChangeSubjects: Set<Int> = []
    private var observerTasks: [Task<Void, Never>] = []
    private var backgroundRefreshScheduleTask: Task<Void, Never>?
    private var coverUpgradeTask: Task<Void, Never>?
    private var attemptedCoverUpgradeAccount: WidgetSnapshotAccount?
    private var attemptedCoverUpgradeURLs: Set<String> = []
    private var latestPendingCoverUpgrades: (account: WidgetSnapshotAccount, session: AccountSession, urls: [URL])?

    init(
        source: WidgetSnapshotSource,
        airingReminderSource: AiringReminderSource,
        authRepository: AuthRepository,
        tokenStore: TokenStore,
        homeRepository: HomeRepository,
        collectionStore: CollectionStore,
        watchStateStore: WatchStateStore,
        calendarRepository: CalendarRepository,
        airingTimeRepository: AiringTimeRepository,
        nsfwPreferenceRepository: NsfwPreferenceRepository,
        preferencesRepository: PreferencesRepository,
        epTapCoordinator: EpTapCoordinator,
        imageCacheRepository: ImageCacheRepository,
        clock: any AppClock = SystemClock(),
        widgetsDirectoryProvider: @escaping () -> URL? = {
            WidgetAppGroupResolver.resolveWidgetsDirectoryURL(createIfMissing: true)
        },
        reloadTimelines: @escaping (String) -> Void = { kind in
            WidgetCenter.shared.reloadTimelines(ofKind: kind)
        },
        installedContinueWidgetsProvider: (() async -> InstalledContinueWidgetsState)? = nil,
        beginBackgroundTask: WidgetMarkWatchedExecutor.BeginBackgroundTask? = nil
    ) {
        self.source = source
        self.airingReminderSource = airingReminderSource
        self.authRepository = authRepository
        self.tokenStore = tokenStore
        self.homeRepository = homeRepository
        self.collectionStore = collectionStore
        self.watchStateStore = watchStateStore
        self.calendarRepository = calendarRepository
        self.airingTimeRepository = airingTimeRepository
        self.nsfwPreferenceRepository = nsfwPreferenceRepository
        self.preferencesRepository = preferencesRepository
        self.epTapCoordinator = epTapCoordinator
        self.imageCacheRepository = imageCacheRepository
        self.clock = clock
        self.widgetsDirectoryProvider = widgetsDirectoryProvider
        self.reloadTimelines = reloadTimelines
        self.installedContinueWidgetsProvider = installedContinueWidgetsProvider ?? Self.fetchInstalledContinueWidgetsState
        self.beginBackgroundTask = beginBackgroundTask ?? Self.beginSystemBackgroundTask
    }

    isolated deinit {
        stop()
    }

    /// 注册 `WidgetIntentActionBridge` 处理主 App 进程内执行的交互小组件勾选意图。
    func registerIntentBridge() {
        let bridgeAdapter = MainAppWidgetIntentHandler(coordinator: self)
        WidgetIntentActionBridge.shared.register(bridgeAdapter)
    }

    /// 启动长期响应式订阅（仅在前台主 App 启动流程调用一次）。
    func start() {
        guard !isStarted else { return }
        isStarted = true
        registerIntentBridge()

        let authRepository = self.authRepository
        let homeRepository = self.homeRepository
        let collectionStore = self.collectionStore
        let watchStateStore = self.watchStateStore
        let calendarRepository = self.calendarRepository
        let airingTimeRepository = self.airingTimeRepository
        let nsfwPreferenceRepository = self.nsfwPreferenceRepository
        let preferencesRepository = self.preferencesRepository
        let epTapCoordinator = self.epTapCoordinator

        observerTasks = [
            Task { [weak self] in
                let stream = await authRepository.sessionSnapshots()
                for await _ in stream {
                    guard !Task.isCancelled else { break }
                    self?.scheduleRebuild()
                }
            },
            Task { [weak self] in
                for await _ in homeRepository.observeLocalChanges() {
                    guard !Task.isCancelled else { break }
                    self?.scheduleRebuild()
                }
            },
            Task { [weak self] in
                for await _ in collectionStore.observeLocalChanges() {
                    guard !Task.isCancelled else { break }
                    self?.scheduleRebuild()
                }
            },
            Task { [weak self] in
                for await changedIds in watchStateStore.observeLocalChanges() {
                    guard !Task.isCancelled else { break }
                    self?.handleWatchStatesChanged(changedIds)
                }
            },
            Task { [weak self] in
                for await _ in calendarRepository.observeLocalChanges() {
                    guard !Task.isCancelled else { break }
                    self?.scheduleRebuild()
                }
            },
            Task { [weak self] in
                for await _ in airingTimeRepository.observeLocalChanges() {
                    guard !Task.isCancelled else { break }
                    self?.scheduleRebuild()
                }
            },
            Task { [weak self] in
                for await _ in nsfwPreferenceRepository.observeChanges() {
                    guard !Task.isCancelled else { break }
                    self?.scheduleRebuild()
                }
            },
            Task { [weak self] in
                for await _ in preferencesRepository.observeSnapshot() {
                    guard !Task.isCancelled else { break }
                    self?.scheduleRebuild()
                }
            },
            Task { [weak self] in
                for await writeError in epTapCoordinator.observeErrors() {
                    guard !Task.isCancelled else { break }
                    guard writeError.origin == .widget else { continue }
                    self?.recordErrorFromStream(writeError)
                }
            },
        ]

        scheduleRebuild()
        scheduleBackgroundRefresh()
    }

    func stop() {
        isStarted = false
        for task in observerTasks {
            task.cancel()
        }
        observerTasks.removeAll()
        markWatchedExecutorStorage?.stop()
        deferredWatchChangeSubjects.removeAll()
        backgroundRefreshScheduleTask?.cancel()
        backgroundRefreshScheduleTask = nil
        coverUpgradeTask?.cancel()
        coverUpgradeTask = nil
        latestPendingCoverUpgrades = nil
    }

    /// 回到前台时重置本轮失败的封面预取重试记录并触发一次轻量重建（读取最新已固定配置并按需后台升清）。
    func handleAppDidBecomeActive() {
        attemptedCoverUpgradeURLs.removeAll()
        scheduleRebuild()
    }

    /// 异步调度独立于系统通知权限的小组件后台续期任务（仅在用户已安装至少一个小组件时向系统登记）。
    func scheduleBackgroundRefresh(knownHasInstalledWidgets: Bool? = nil) {
        backgroundRefreshScheduleTask?.cancel()
        backgroundRefreshScheduleTask = Task { [weak self] in
            await self?.scheduleBackgroundRefreshIfNeeded(knownHasInstalledWidgets: knownHasInstalledWidgets)
        }
    }

    /// 响应独立小组件 `BGAppRefreshTask`：先立刻用本地缓存续期未来 24 小时帧并前置登记下一轮续期，
    /// 再尽力网络续鲜过期数据源并视变化二次落盘校准，最后在严格总预算内顺带补齐缺失缩略图与 510px 海报，确保离线或超时被取消也不中断续期链。
    func handleBackgroundRefreshTask() async {
        try? await authRepository.ensureInitialized()
        await rebuildNow(forceReload: false)
        await scheduleBackgroundRefreshIfNeeded(knownHasInstalledWidgets: lastKnownHasInstalledWidgets)
        guard !Task.isCancelled else { return }
        await airingReminderSource.refreshStaleSources()
        guard !Task.isCancelled else { return }
        await rebuildNow(forceReload: false)
        await scheduleBackgroundRefreshIfNeeded(knownHasInstalledWidgets: lastKnownHasInstalledWidgets)
        guard !Task.isCancelled else { return }
        if await prefetchPendingCoverUpgrades(budgetSeconds: Self.posterUpgradeTotalBudgetSeconds / 2.0) {
            await rebuildNow(forceReload: false)
        }
    }

    private func scheduleBackgroundRefreshIfNeeded(knownHasInstalledWidgets: Bool? = nil) async {
        let taskId = WidgetShared.backgroundRefreshTaskId
        let hasInstalled: Bool
        if let knownHasInstalledWidgets {
            hasInstalled = knownHasInstalledWidgets
        } else {
            hasInstalled = await hasInstalledWidgets()
        }
        guard hasInstalled else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: taskId)
            return
        }
        guard !Task.isCancelled else { return }
        let snapshot: WidgetSnapshot?
        if let cached = lastWrittenSnapshot {
            snapshot = cached
        } else if let widgetsDir = widgetsDirectoryProvider(),
                  case .loaded(let persisted) = WidgetSnapshotCodec.read(from: widgetsDir) {
            lastWrittenSnapshot = persisted
            snapshot = persisted
        } else {
            snapshot = nil
        }
        let nowMillis = clock.nowMillis()
        let delaySeconds = snapshot?.nextBackgroundRefreshDelaySeconds(nowMillis: nowMillis)
            ?? (6 * 3600)
        let request = BGAppRefreshTaskRequest(identifier: taskId)
        request.earliestBeginDate = Date().addingTimeInterval(delaySeconds)
        if #available(iOS 27.0, *) {
            try? await BGTaskScheduler.shared.submitTaskRequest(request)
        } else {
            try? BGTaskScheduler.shared.submit(request)
        }
    }

    private func hasInstalledWidgets() async -> Bool {
        await withCheckedContinuation { continuation in
            WidgetCenter.shared.getCurrentConfigurations { result in
                switch result {
                case .success(let widgets):
                    continuation.resume(returning: !widgets.isEmpty)
                case .failure:
                    continuation.resume(returning: true)
                }
            }
        }
    }

    private static func fetchInstalledContinueWidgetsState() async -> InstalledContinueWidgetsState {
        await withCheckedContinuation { continuation in
            WidgetCenter.shared.getCurrentConfigurations { result in
                switch result {
                case .success(let infos):
                    var hasContinue = false
                    var seen = Set<Int>()
                    var ids: [Int] = []
                    for info in infos where info.kind == WidgetShared.continueKind {
                        hasContinue = true
                        if let intent = info.widgetConfigurationIntent(of: ContinueWatchingConfigurationIntent.self),
                           let subjectId = intent.subject?.id,
                           subjectId > 0,
                           seen.insert(subjectId).inserted {
                            ids.append(subjectId)
                        }
                    }
                    continuation.resume(
                        returning: InstalledContinueWidgetsState(
                            hasAnyInstalledWidget: !infos.isEmpty,
                            hasInstalledContinueWidget: hasContinue,
                            pinnedSubjectIds: ids
                        )
                    )
                case .failure:
                    continuation.resume(
                        returning: InstalledContinueWidgetsState(
                            hasAnyInstalledWidget: true,
                            hasInstalledContinueWidget: false,
                            pinnedSubjectIds: []
                        )
                    )
                }
            }
        }
    }

    /// 安排一次单飞合并重建（多次连续触发只合并成最多当前轮 + 紧随一轮）。
    func scheduleRebuild(forceReload: Bool = false) {
        let kinds: Set<String> = forceReload ? Set(WidgetShared.allKinds) : []
        if isRebuilding {
            needsAnotherRebuild = true
            pendingForceReloadKinds.formUnion(kinds)
            pendingNeedsReload = true
            pendingNeedsFreshInstalledWidgets = true
            return
        }
        Task { [weak self] in
            _ = await self?.rebuildNow(forceReloadKinds: kinds)
        }
    }

    /// 立即执行一次重建并挂起至落盘完成（供后台刷新任务与 `MarkEpisodeWatchedIntent` 调用）。
    func rebuildNow(forceReload: Bool) async {
        _ = await rebuildNow(forceReloadKinds: forceReload ? Set(WidgetShared.allKinds) : [])
    }

    /// 立即执行一次重建并按需强制重载指定 `kind` 集合（避免勾选剧集误触发未变化的「放送」小组件重载）。
    /// - Parameters:
    ///   - forceReloadKinds: 无论语义是否变化均强制重载的小组件 `kind` 集合。
    ///   - usesCachedInstalledWidgetsState: 交互意图乐观写盘路径复用已知已安装小组件状态，跳过 `WidgetCenter.getCurrentConfigurations` XPC。
    ///   - suppressTimelineReloads: 交互意图 `perform()` 返回前仅落盘不主动调用 `reloadTimelines`，交由 `chronod` 结束交互时自动重载。
    /// - Returns: 本轮尚未调用 `reloadTimelines` 且语义发生变化的 `kind` 列表。
    @discardableResult
    func rebuildNow(
        forceReloadKinds: Set<String>,
        usesCachedInstalledWidgetsState: Bool = false,
        suppressTimelineReloads: Bool = false
    ) async -> [String] {
        if isRebuilding {
            needsAnotherRebuild = true
            pendingForceReloadKinds.formUnion(forceReloadKinds)
            if !suppressTimelineReloads {
                pendingNeedsReload = true
            }
            if !usesCachedInstalledWidgetsState {
                pendingNeedsFreshInstalledWidgets = true
            }
            return await withCheckedContinuation { continuation in
                rebuildWaiters.append(continuation)
            }
        }
        isRebuilding = true
        var currentForceReloadKinds = forceReloadKinds
        var currentUsesCachedState = usesCachedInstalledWidgetsState
        var currentSuppressReloads = suppressTimelineReloads
        var unreloadedChangedKinds: Set<String> = []
        repeat {
            needsAnotherRebuild = false
            pendingForceReloadKinds.removeAll()
            pendingNeedsReload = false
            pendingNeedsFreshInstalledWidgets = false
            let passChangedKinds = await performSingleRebuildPass(
                forceReloadKinds: currentForceReloadKinds,
                usesCachedInstalledWidgetsState: currentUsesCachedState,
                suppressTimelineReloads: currentSuppressReloads
            )
            if currentSuppressReloads {
                unreloadedChangedKinds.formUnion(passChangedKinds)
            } else {
                unreloadedChangedKinds.subtract(passChangedKinds)
                unreloadedChangedKinds.subtract(currentForceReloadKinds)
            }
            currentForceReloadKinds = pendingForceReloadKinds
            currentUsesCachedState = !pendingNeedsFreshInstalledWidgets
            currentSuppressReloads = !pendingNeedsReload
        } while needsAnotherRebuild
        isRebuilding = false
        let orderedUnreloaded = WidgetShared.allKinds.filter { unreloadedChangedKinds.contains($0) }
        let waiters = rebuildWaiters
        rebuildWaiters.removeAll()
        for waiter in waiters {
            waiter.resume(returning: orderedUnreloaded)
        }
        return orderedUnreloaded
    }

    /// 处理小组件勾选圈交互意图（运行于主 App 进程，不拉起前台）：
    /// 经 `WidgetMarkWatchedExecutor` 仅等待本地 SQLite 乐观写入 + 纯本地单次快照落盘即返回，
    /// 远端批量 `PATCH` 与失败回滚由带 `beginBackgroundTask` 保护的后台结案任务完成。
    func handleMarkWatchedIntent(
        subjectId: Int,
        episodeId: Int,
        userId: Int,
        sourceKind: String? = nil
    ) async {
        await makeOrGetMarkWatchedExecutor().execute(
            subjectId: subjectId,
            episodeId: episodeId,
            userId: userId,
            sourceKind: sourceKind
        )
    }

    private func makeOrGetMarkWatchedExecutor() -> WidgetMarkWatchedExecutor {
        if let existing = markWatchedExecutorStorage {
            return existing
        }
        let executor = WidgetMarkWatchedExecutor(
            authRepository: authRepository,
            tokenStore: tokenStore,
            epTapCoordinator: epTapCoordinator,
            airingReminderSource: airingReminderSource,
            clock: clock,
            beginBackgroundTask: beginBackgroundTask,
            callbacks: WidgetMarkWatchedExecutor.Callbacks(
                clearFailure: { [weak self] subjectId, account in
                    self?.overlayStore.clearFailure(subjectId: subjectId, for: account)
                },
                recordFailure: { [weak self] failure, account in
                    self?.overlayStore.recordFailure(failure, for: account)
                },
                rebuildOptimistic: { [weak self] _ in
                    guard let self else { return [] }
                    return await self.rebuildNow(
                        forceReloadKinds: [],
                        usesCachedInstalledWidgetsState: true,
                        suppressTimelineReloads: true
                    )
                },
                reloadCompanionKind: { [weak self] kind in
                    self?.reloadTimelines(kind)
                },
                rebuildAndReloadAfterRollback: { [weak self] in
                    guard let self else { return }
                    _ = await self.rebuildNow(
                        forceReloadKinds: [WidgetShared.toWatchKind, WidgetShared.continueKind]
                    )
                },
                rebuildOnly: { [weak self] forceReload in
                    guard let self else { return }
                    await self.rebuildNow(forceReload: forceReload)
                },
                onSettlementCompleted: { [weak self] subjectId, outcome in
                    guard let self else { return }
                    await self.handleSettlementCompleted(subjectId: subjectId, outcome: outcome)
                }
            )
        )
        markWatchedExecutorStorage = executor
        return executor
    }

    private func handleSettlementCompleted(
        subjectId: Int,
        outcome: ProgressSettlementOutcome
    ) async {
        switch outcome {
        case .succeeded:
            deferredWatchChangeSubjects.remove(subjectId)
        case .superseded, .cancelled, .rollbackFailed:
            if deferredWatchChangeSubjects.remove(subjectId) != nil,
               markWatchedExecutorStorage?.hasActiveSettlement(for: subjectId) != true {
                scheduleRebuild()
            }
        case .failed:
            deferredWatchChangeSubjects.remove(subjectId)
        }
        if !isStarted, (markWatchedExecutorStorage?.activeSettlementCount ?? 0) <= 1 {
            await scheduleBackgroundRefreshIfNeeded(
                knownHasInstalledWidgets: lastKnownHasInstalledWidgets
            )
        }
    }

    private static func beginSystemBackgroundTask(
        name: String,
        onExpiration: @escaping @MainActor @Sendable () -> Void
    ) -> WidgetBackgroundTaskToken {
        let identifierBox = Mutex<UIBackgroundTaskIdentifier>(.invalid)
        let rawId = UIApplication.shared.beginBackgroundTask(withName: name) {
            onExpiration()
            let idToEnd = identifierBox.withLock { current -> UIBackgroundTaskIdentifier in
                let captured = current
                current = .invalid
                return captured
            }
            Self.endSystemBackgroundTask(idToEnd)
        }
        identifierBox.withLock { $0 = rawId }
        return WidgetBackgroundTaskToken {
            let idToEnd = identifierBox.withLock { current -> UIBackgroundTaskIdentifier in
                let captured = current
                current = .invalid
                return captured
            }
            Self.endSystemBackgroundTask(idToEnd)
        }
    }

    private nonisolated static func endSystemBackgroundTask(_ identifier: UIBackgroundTaskIdentifier) {
        guard identifier != .invalid else { return }
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                UIApplication.shared.endBackgroundTask(identifier)
            }
        } else {
            Task { @MainActor in
                UIApplication.shared.endBackgroundTask(identifier)
            }
        }
    }

    // MARK: - 私有重建与缩略图导出

    private func handleWatchStatesChanged(_ changedSubjectIds: Set<Int>) {
        // 小组件乐观写盘窗口内的本地写入由 `rebuildOptimistic` 直接落盘，跳过冗余排队；
        // 后台远端结案进行中时延后处理该条目的 watchState 变更，避免 `PATCH` 确认触发无谓重建，
        // 或失败回滚先于失败标记写盘引发闪跳。
        if let executor = markWatchedExecutorStorage {
            if executor.isOptimisticWriteActive(for: changedSubjectIds) {
                return
            }
            if !changedSubjectIds.isEmpty,
               changedSubjectIds.allSatisfy({ executor.hasActiveSettlement(for: $0) }) {
                deferredWatchChangeSubjects.formUnion(changedSubjectIds)
                return
            }
        }
        if let currentAccount = overlayStore.currentAccount, currentAccount.isSignedIn {
            for subjectId in changedSubjectIds
            where markWatchedExecutorStorage?.hasActiveSettlement(for: subjectId) != true {
                overlayStore.clearFailure(subjectId: subjectId, for: currentAccount)
            }
        }
        scheduleRebuild()
    }

    private func recordErrorFromStream(_ writeError: ProgressWriteError) {
        guard let currentAccount = overlayStore.currentAccount,
              currentAccount.isSignedIn,
              let snapshot = lastWrittenSnapshot,
              snapshot.account == currentAccount else {
            return
        }
        guard markWatchedExecutorStorage?.hasActiveSettlement(for: writeError.subjectId) != true else {
            return
        }
        let nowMillis = clock.nowMillis()
        let activeEpisodeId: Int?
        if let existing = snapshot.activeToWatchFrame(atMillis: nowMillis)?
            .items.first(where: { $0.subjectId == writeError.subjectId }) {
            activeEpisodeId = existing.episodeId
        } else if let candidate = snapshot.continueCandidates.first(where: {
            $0.subjectId == writeError.subjectId && $0.isActionable
        }) {
            activeEpisodeId = candidate.episodeId
        } else {
            activeEpisodeId = nil
        }

        if let activeEpisodeId {
            overlayStore.recordFailure(
                WidgetWriteFailure(
                    subjectId: writeError.subjectId,
                    episodeId: activeEpisodeId,
                    kind: WidgetWriteFailureKind.from(writeError.failure),
                    recordedAtMillis: nowMillis
                ),
                for: currentAccount
            )
            scheduleRebuild()
        }
    }

    @concurrent
    private static func buildDraftSnapshot(input: WidgetSnapshotBuilder.Input) async -> WidgetSnapshot {
        let formatters = WidgetSnapshotBuilder.Formatters(
            subjectURL: { BgmWeb.subjectURL(id: $0) },
            titleOf: { subject in
                let trimmed = subject.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
                return trimmed.isEmpty ? "作品 #\(String(subject.id))" : trimmed
            },
            episodeLabel: { ChogumiTextFormatting.episodeProgressLabel($0) },
            weekdayLabel: { EpisodeDisplayText.weekdayLabel($0) },
            watchersLabel: { CalendarPresentation.formatCompactWatchers($0) }
        )
        return WidgetSnapshotBuilder.build(input: input, formatters: formatters)
    }

    private func performSingleRebuildPass(
        forceReloadKinds: Set<String>,
        usesCachedInstalledWidgetsState: Bool,
        suppressTimelineReloads: Bool
    ) async -> [String] {
        guard let widgetsDir = widgetsDirectoryProvider() else {
            return []
        }

        deferredWatchChangeSubjects.removeAll()

        let previousOnDisk: WidgetSnapshot? = if let cached = lastWrittenSnapshot {
            cached
        } else if case .loaded(let persisted) = WidgetSnapshotCodec.read(from: widgetsDir) {
            persisted
        } else {
            nil
        }

        let nowMillis = clock.nowMillis()
        let localData: WidgetLocalDataSnapshot
        do {
            localData = try await source.loadLocalData(nowMillis: nowMillis)
        } catch is SessionChangedError {
            needsAnotherRebuild = true
            return []
        } catch let failure as Failure where failure == .sessionChanged {
            needsAnotherRebuild = true
            return []
        } catch {
            return []
        }

        let account: WidgetSnapshotAccount = if localData.session.isAuthenticated,
                                                let userId = localData.session.userId {
            .signedIn(userId: userId, generation: localData.session.generation)
        } else {
            .signedOut
        }

        overlayStore.syncActiveAccount(account, persistedSnapshot: previousOnDisk)

        let palette = ChogumiThemePalette.preset(localData.themePreset)
        let accentPair = WidgetLayoutMetrics.accentPair(from: palette)
        let pendingEpisodes = overlayStore.pendingEpisodes(for: account)
        let accountFailures = overlayStore.failures(for: account)

        // 在后台并发执行器中单次构建基础快照，封面导出完成后直接通过 `applyingCoverFiles` 注入文件名，
        // 彻底避免在同一帧内重复构建多帧时间线或阻塞主线程。
        let draftInput = WidgetSnapshotBuilder.Input(
            nowMillis: nowMillis,
            account: account,
            allowNsfw: localData.allowNsfw,
            accent: accentPair,
            homeURL: BgmWeb.homeURL.absoluteString,
            calendarURL: BgmWeb.calendarURL.absoluteString,
            homeItems: localData.homeItems,
            collections: localData.collections,
            cachedEpisodesBySubject: localData.cachedEpisodesBySubject,
            watchStates: localData.watchStates,
            latestWatchedAt: localData.latestWatchedAt,
            watchedTodayCount: localData.watchedTodayCount,
            calendar: localData.calendar,
            broadcastStarts: localData.broadcastStarts,
            coverFilesBySubject: [:],
            pendingEpisodes: pendingEpisodes,
            failures: accountFailures
        )
        let draftSnapshot = await Self.buildDraftSnapshot(input: draftInput)

        let thumbExport: CoverExportResult
        let posterExport: CoverExportResult
        let continueWidgetsState: InstalledContinueWidgetsState
        if account.isSignedIn {
            var thumbTargetIds: [Int] = []
            var seenThumbs = Set<Int>()
            for item in draftSnapshot.toWatchFrames.first?.items.prefix(Self.coverExportLimit) ?? [] {
                if seenThumbs.insert(item.subjectId).inserted {
                    thumbTargetIds.append(item.subjectId)
                }
            }
            if usesCachedInstalledWidgetsState {
                if let cachedState = lastKnownInstalledWidgetsState {
                    continueWidgetsState = cachedState
                } else {
                    let existingPosterIds = previousOnDisk?.continueCandidates
                        .filter { $0.coverFile != nil }
                        .map(\.subjectId) ?? []
                    continueWidgetsState = InstalledContinueWidgetsState(
                        hasAnyInstalledWidget: true,
                        hasInstalledContinueWidget: !existingPosterIds.isEmpty,
                        pinnedSubjectIds: existingPosterIds
                    )
                }
            } else {
                let freshState = await installedContinueWidgetsProvider()
                lastKnownInstalledWidgetsState = freshState
                continueWidgetsState = freshState
            }
            lastKnownHasInstalledWidgets = continueWidgetsState.hasAnyInstalledWidget
            let posterTargetIds = WidgetContinueResolver.posterExportSubjectIds(
                pinnedSubjectIds: continueWidgetsState.pinnedSubjectIds,
                toWatchFrames: draftSnapshot.toWatchFrames,
                continueCandidates: draftSnapshot.continueCandidates,
                toWatchLimit: Self.coverExportLimit,
                candidateLimit: Self.posterExportLimit
            )
            thumbExport = await exportCoverThumbnails(
                subjectIds: thumbTargetIds,
                rawURLBySubject: localData.coverURLBySubject,
                widgetsDir: widgetsDir
            )
            posterExport = await exportPosterCovers(
                subjectIds: posterTargetIds,
                rawURLBySubject: localData.coverURLBySubject,
                widgetsDir: widgetsDir
            )
        } else {
            lastKnownHasInstalledWidgets = nil
            lastKnownInstalledWidgetsState = nil
            thumbExport = CoverExportResult(coverFilesBySubject: [:], missingUpgradeURLs: [])
            posterExport = CoverExportResult(coverFilesBySubject: [:], missingUpgradeURLs: [])
            continueWidgetsState = InstalledContinueWidgetsState(
                hasAnyInstalledWidget: false,
                hasInstalledContinueWidget: false,
                pinnedSubjectIds: []
            )
        }

        // 写盘前再次核验会话未变化（跨本地缓存异步读取可能换号，严格遵循单帧钉死同一会话规则）。
        do {
            try await tokenStore.requireCurrent(localData.session)
        } catch {
            needsAnotherRebuild = true
            return []
        }

        let finalSnapshot = draftSnapshot.applyingCoverFiles(
            thumbnails: thumbExport.coverFilesBySubject,
            posters: posterExport.coverFilesBySubject
        )

        // 同步裁剪后的失败表回当前账号状态。
        overlayStore.replaceFailures(finalSnapshot.failures, for: account)

        var combinedUpgradeURLs: [URL] = []
        var seenUpgradeStrings = Set<String>()
        if continueWidgetsState.hasAnyInstalledWidget {
            for url in thumbExport.missingUpgradeURLs where seenUpgradeStrings.insert(url.absoluteString).inserted {
                combinedUpgradeURLs.append(url)
            }
        }
        if continueWidgetsState.hasInstalledContinueWidget {
            for url in posterExport.missingUpgradeURLs where seenUpgradeStrings.insert(url.absoluteString).inserted {
                combinedUpgradeURLs.append(url)
            }
        }
        if !combinedUpgradeURLs.isEmpty {
            latestPendingCoverUpgrades = (
                account: account,
                session: localData.session,
                urls: combinedUpgradeURLs
            )
        } else {
            latestPendingCoverUpgrades = nil
            coverUpgradeTask?.cancel()
            coverUpgradeTask = nil
        }

        let changedKinds = finalSnapshot.changedReloadKinds(comparedTo: previousOnDisk)
        if forceReloadKinds.isEmpty, let previousOnDisk, finalSnapshot.hasSameSemanticContent(as: previousOnDisk) {
            lastWrittenSnapshot = previousOnDisk
            pruneUnusedCovers(keeping: finalSnapshot.referencedCoverFiles(), in: widgetsDir)
            if isStarted && !suppressTimelineReloads {
                scheduleCoverUpgradePrefetchIfNeeded()
            }
            return []
        }

        do {
            _ = try WidgetSnapshotCodec.writeIfChanged(finalSnapshot, to: widgetsDir)
            lastWrittenSnapshot = finalSnapshot
            pruneUnusedCovers(keeping: finalSnapshot.referencedCoverFiles(), in: widgetsDir)
            if !suppressTimelineReloads {
                let kindsToReload = WidgetShared.allKinds.filter { kind in
                    forceReloadKinds.contains(kind) || changedKinds.contains(kind)
                }
                for kind in kindsToReload {
                    reloadTimelines(kind)
                }
                if isStarted {
                    scheduleBackgroundRefresh(knownHasInstalledWidgets: lastKnownHasInstalledWidgets)
                    scheduleCoverUpgradePrefetchIfNeeded()
                }
            }
            return changedKinds
        } catch {
            // 写盘异常静默忽略，不影响主 App 运行。
            return []
        }
    }

    /// 纯本地缓存导出大尺寸列表缩略图（严禁在快照发布主路径发网络下载，缺失缩略图交由后台异步预取补齐）。
    private func exportCoverThumbnails(
        subjectIds: [Int],
        rawURLBySubject: [Int: String],
        widgetsDir: URL
    ) async -> CoverExportResult {
        guard !subjectIds.isEmpty else {
            return CoverExportResult(coverFilesBySubject: [:], missingUpgradeURLs: [])
        }
        let coversDir = widgetsDir.appending(path: WidgetShared.coversDirectoryName, directoryHint: .isDirectory)
        let fm = FileManager.default
        if !fm.fileExists(atPath: coversDir.path(percentEncoded: false)) {
            try? fm.createDirectory(at: coversDir, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var mutableDir = coversDir
            try? mutableDir.setResourceValues(values)
        }

        var result: [Int: String] = [:]
        var missingUpgradeURLs: [URL] = []
        var seenUpgradeURLs = Set<String>()
        for subjectId in subjectIds {
            guard let rawURL = rawURLBySubject[subjectId], !rawURL.isEmpty else {
                continue
            }
            let preferredURLString = BgmWeb.coverURL(for: rawURL, widthPx: 200, quality: .auto)
            let preferredFileName = WidgetCoverThumbnailKey.fileName(
                subjectId: subjectId,
                sourceURL: preferredURLString
            )
            let preferredDestURL = coversDir.appending(path: preferredFileName, directoryHint: .notDirectory)
            if fm.fileExists(atPath: preferredDestURL.path(percentEncoded: false)) {
                result[subjectId] = preferredFileName
                continue
            }

            var resolvedData: Data?
            var resolvedFileName = preferredFileName
            var resolvedDestURL = preferredDestURL

            if let preferredURL = URL(string: preferredURLString) {
                if let cached = await imageCacheRepository.firstCachedData(in: [preferredURL]) {
                    resolvedData = cached
                } else if seenUpgradeURLs.insert(preferredURLString).inserted {
                    missingUpgradeURLs.append(preferredURL)
                }
            }

            if resolvedData == nil {
                for fallbackURLString in BgmWeb.thumbnailURLs(for: rawURL) where fallbackURLString != preferredURLString {
                    let fallbackFileName = WidgetCoverThumbnailKey.fileName(
                        subjectId: subjectId,
                        sourceURL: fallbackURLString
                    )
                    let fallbackDestURL = coversDir.appending(path: fallbackFileName, directoryHint: .notDirectory)
                    if fm.fileExists(atPath: fallbackDestURL.path(percentEncoded: false)) {
                        result[subjectId] = fallbackFileName
                        resolvedData = nil
                        break
                    }
                    guard let fallbackURL = URL(string: fallbackURLString),
                          let cached = await imageCacheRepository.firstCachedData(in: [fallbackURL]) else {
                        continue
                    }
                    resolvedData = cached
                    resolvedFileName = fallbackFileName
                    resolvedDestURL = fallbackDestURL
                    break
                }
            }

            guard let rawData = resolvedData,
                  let jpeg = Self.downsampleToJPEG(
                      data: rawData,
                      maxPixelDimension: WidgetLayoutMetrics.thumbnailMaxPixelSize,
                      quality: Self.coverJpegQuality
                  ) else {
                continue
            }
            do {
                try jpeg.write(to: resolvedDestURL, options: [.atomic])
                var fileValues = URLResourceValues()
                fileValues.isExcludedFromBackup = true
                var mutableDest = resolvedDestURL
                try? mutableDest.setResourceValues(fileValues)
                result[subjectId] = resolvedFileName
            } catch {
                continue
            }
        }
        return CoverExportResult(
            coverFilesBySubject: result,
            missingUpgradeURLs: missingUpgradeURLs
        )
    }

    /// 纯本地缓存导出 510px 海报（严禁在快照发布主路径发网络下载，避免阻塞勾选提交或后台刷新）。
    /// 未命中高清缓存时立即回退已缓存的较低规格封面并记录待后台升清 URL，供 `scheduleCoverUpgradePrefetchIfNeeded` 异步预取。
    private func exportPosterCovers(
        subjectIds: [Int],
        rawURLBySubject: [Int: String],
        widgetsDir: URL
    ) async -> CoverExportResult {
        guard !subjectIds.isEmpty else {
            return CoverExportResult(coverFilesBySubject: [:], missingUpgradeURLs: [])
        }
        let coversDir = widgetsDir.appending(path: WidgetShared.coversDirectoryName, directoryHint: .isDirectory)
        let fm = FileManager.default
        if !fm.fileExists(atPath: coversDir.path(percentEncoded: false)) {
            try? fm.createDirectory(at: coversDir, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var mutableDir = coversDir
            try? mutableDir.setResourceValues(values)
        }

        let posterPixelCap = WidgetLayoutMetrics.posterMaxPixelSize
        let requestWidthPx = Int(posterPixelCap.rounded(.up))
        var result: [Int: String] = [:]
        var missingUpgradeURLs: [URL] = []
        var seenUpgradeURLs = Set<String>()

        for subjectId in subjectIds {
            guard let rawURL = rawURLBySubject[subjectId], !rawURL.isEmpty else {
                continue
            }
            let preferredURLString = BgmWeb.coverURL(
                for: rawURL,
                widthPx: requestWidthPx,
                quality: .auto
            )
            let preferredFileName = WidgetCoverThumbnailKey.posterFileName(
                subjectId: subjectId,
                sourceURL: preferredURLString
            )
            let preferredDestURL = coversDir.appending(path: preferredFileName, directoryHint: .notDirectory)
            if fm.fileExists(atPath: preferredDestURL.path(percentEncoded: false)) {
                result[subjectId] = preferredFileName
                continue
            }

            var resolvedData: Data?
            var resolvedFileName = preferredFileName
            var resolvedDestURL = preferredDestURL

            if let preferredURL = URL(string: preferredURLString) {
                var highResCandidates: [URL] = [preferredURL]
                let originalURLString = BgmWeb.coverURL(
                    for: rawURL,
                    widthPx: requestWidthPx,
                    quality: .original
                )
                if originalURLString != preferredURLString,
                   let originalURL = URL(string: originalURLString) {
                    highResCandidates.append(originalURL)
                }
                if let cached = await imageCacheRepository.firstCachedData(in: highResCandidates) {
                    resolvedData = cached
                } else if seenUpgradeURLs.insert(preferredURLString).inserted {
                    missingUpgradeURLs.append(preferredURL)
                }
            }

            // 未命中高清缓存时立即回退已缓存的较低规格封面，并按实际来源 URL 命名以便后台升清完成后自动切换高清海报。
            if resolvedData == nil {
                for fallbackURLString in BgmWeb.thumbnailURLs(for: rawURL) {
                    let fallbackFileName = WidgetCoverThumbnailKey.posterFileName(
                        subjectId: subjectId,
                        sourceURL: fallbackURLString
                    )
                    let fallbackDestURL = coversDir.appending(path: fallbackFileName, directoryHint: .notDirectory)
                    if fm.fileExists(atPath: fallbackDestURL.path(percentEncoded: false)) {
                        result[subjectId] = fallbackFileName
                        resolvedData = nil
                        break
                    }
                    guard let fallbackURL = URL(string: fallbackURLString),
                          let cached = await imageCacheRepository.firstCachedData(in: [fallbackURL]) else {
                        continue
                    }
                    resolvedData = cached
                    resolvedFileName = fallbackFileName
                    resolvedDestURL = fallbackDestURL
                    break
                }
            }

            guard let rawData = resolvedData,
                  let jpeg = Self.downsampleToJPEG(
                      data: rawData,
                      maxPixelDimension: posterPixelCap,
                      quality: Self.coverJpegQuality
                  ) else {
                continue
            }
            do {
                try jpeg.write(to: resolvedDestURL, options: [.atomic])
                var fileValues = URLResourceValues()
                fileValues.isExcludedFromBackup = true
                var mutableDest = resolvedDestURL
                try? mutableDest.setResourceValues(fileValues)
                result[subjectId] = resolvedFileName
            } catch {
                continue
            }
        }
        return CoverExportResult(
            coverFilesBySubject: result,
            missingUpgradeURLs: missingUpgradeURLs
        )
    }

    private func scheduleCoverUpgradePrefetchIfNeeded() {
        guard coverUpgradeTask == nil else { return }
        guard let pending = latestPendingCoverUpgrades, !pending.urls.isEmpty else { return }
        if attemptedCoverUpgradeAccount != pending.account {
            attemptedCoverUpgradeAccount = pending.account
            attemptedCoverUpgradeURLs.removeAll()
        }
        let hasUnattempted = pending.urls.contains { !attemptedCoverUpgradeURLs.contains($0.absoluteString) }
        guard hasUnattempted else { return }

        coverUpgradeTask = Task { [weak self] in
            guard let self else { return }
            let upgraded = await self.prefetchPendingCoverUpgrades(
                budgetSeconds: Self.posterUpgradeTotalBudgetSeconds
            )
            self.coverUpgradeTask = nil
            guard !Task.isCancelled else { return }
            if upgraded {
                self.scheduleRebuild(forceReload: false)
            }
        }
    }

    /// 在严格总时间预算内异步预取缺失缩略图与 510px 海报到 `imageCacheRepository`（不阻塞快照发布路径）。
    private func prefetchPendingCoverUpgrades(budgetSeconds: TimeInterval) async -> Bool {
        guard budgetSeconds > 0,
              let pending = latestPendingCoverUpgrades,
              !pending.urls.isEmpty else {
            return false
        }
        if attemptedCoverUpgradeAccount != pending.account {
            attemptedCoverUpgradeAccount = pending.account
            attemptedCoverUpgradeURLs.removeAll()
        }
        let urlsToFetch = pending.urls.filter { !attemptedCoverUpgradeURLs.contains($0.absoluteString) }
        guard !urlsToFetch.isEmpty else { return false }

        let deadlineMillis = clock.nowMillis() + Int64(budgetSeconds * 1000)
        var fetchedAny = false

        for url in urlsToFetch {
            guard !Task.isCancelled else { break }
            guard (try? await tokenStore.requireCurrent(pending.session)) != nil else { break }
            let remainingMillis = deadlineMillis - clock.nowMillis()
            guard remainingMillis > 0 else { break }
            let perRequestTimeout = min(Self.coverFetchTimeoutSeconds, Double(remainingMillis) / 1000.0)
            attemptedCoverUpgradeURLs.insert(url.absoluteString)
            if await fetchImageWithTimeout(url: url, timeoutSeconds: perRequestTimeout) != nil {
                fetchedAny = true
            }
        }
        return fetchedAny
    }

    private func fetchImageWithTimeout(
        url: URL,
        timeoutSeconds: TimeInterval = WidgetSnapshotCoordinator.coverFetchTimeoutSeconds
    ) async -> Data? {
        let imageCacheRepository = self.imageCacheRepository
        let timeout = max(0.05, timeoutSeconds)
        return await withTaskGroup(of: Data?.self) { group in
            group.addTask {
                (try? await imageCacheRepository.load(url: url))?.valueOrNil
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(timeout))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    private func pruneUnusedCovers(keeping referenced: Set<String>, in widgetsDir: URL) {
        let coversDir = widgetsDir.appending(path: WidgetShared.coversDirectoryName, directoryHint: .isDirectory)
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(
            at: coversDir,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return
        }
        for url in entries where !referenced.contains(url.lastPathComponent) {
            try? fm.removeItem(at: url)
        }
    }

    private nonisolated static func downsampleToJPEG(
        data: Data,
        maxPixelDimension: CGFloat,
        quality: CGFloat
    ) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(maxPixelDimension.rounded(.up)),
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: cgImage).jpegData(compressionQuality: quality)
    }
}

/// 跨并发边界转发至 `@MainActor WidgetSnapshotCoordinator` 的轻量桥接适配器。
private nonisolated struct MainAppWidgetIntentHandler: WidgetIntentActionHandler {
    private let resolveCoordinator: @MainActor @Sendable () -> WidgetSnapshotCoordinator

    @MainActor
    init(coordinator: WidgetSnapshotCoordinator) {
        self.resolveCoordinator = { [weak coordinator] in
            coordinator ?? AppContainer.shared.widgetSnapshotCoordinator
        }
    }

    func markEpisodeWatched(
        subjectId: Int,
        episodeId: Int,
        userId: Int,
        sourceKind: String?
    ) async {
        let resolved = await MainActor.run {
            resolveCoordinator()
        }
        await resolved.handleMarkWatchedIntent(
            subjectId: subjectId,
            episodeId: episodeId,
            userId: userId,
            sourceKind: sourceKind
        )
    }
}
