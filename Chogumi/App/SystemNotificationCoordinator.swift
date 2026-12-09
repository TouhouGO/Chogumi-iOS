import BackgroundTasks
import ChogumiData
import ChogumiModel
import ChogumiNetwork
import ChogumiUI
import Foundation
import Synchronization
import UIKit
@preconcurrency import UserNotifications

/// 系统通知与放送提醒运行时总控（社区提醒后台轮询 + 放送提醒 7 日滚动本地排程 + 快捷动作与角标同步）。
///
/// 核心并发与一致性保障：
/// - 社区提醒与放送提醒各自拥有独立 `AsyncSerialLock`，互不阻塞，且一次检查/排程与一次撤回/换号严格串行；
/// - 首次开启、切换账号或应用前台仅推进社区基线不爆弹旧未读；未读页被 40 条截断时不以缺席误撤旧通知；
/// - 仅在 `UNUserNotificationCenter.add(_:)` 成功交付后才推进账本，发送失败项记入 `deferred` 供下一轮补发；
/// - 每条通知负载显式绑定 `(accountId, sessionGeneration)`，「标为已读」与「看过了」执行前强制核对当前活跃会话；
/// - 「看过了」经 `EpTapCoordinator.advanceResolvedAndWait` 等待提交落定后再释放系统后台回调。
nonisolated final class SystemNotificationCoordinator: Sendable {
    private static let airingBackgroundRefreshInterval: TimeInterval = 6 * 3600

    private struct CommunityPlan: Equatable, Sendable {
        let enabled: Bool
        let interval: CommunityCheckInterval
        let accountId: Int?
        let sessionGeneration: Int64
    }

    private struct AiringPlan: Equatable, Sendable {
        let enabled: Bool
        let mode: AiringReminderMode
        let dailyMinute: Int
        let accountId: Int?
        let sessionGeneration: Int64
    }

    private struct RuntimeState: Sendable {
        var isStarted = false
        var isForeground = false
        var permissionState: SystemNotificationPermissionState = .notDetermined
        var backgroundRefreshState: SystemBackgroundRefreshState = .available
        var lastCommunityPlan: CommunityPlan?
        var lastAiringPlan: AiringPlan?
        var statusObserver: (@MainActor @Sendable (SystemNotificationPermissionState, SystemBackgroundRefreshState) -> Void)?
        var routeHandler: (@MainActor @Sendable (SystemNotificationRouteIntent) -> Void)?
        var pendingRoutes: [SystemNotificationRouteIntent] = []
        var watchTasks: [Task<Void, Never>] = []
    }

    private let preferencesRepository: PreferencesRepository
    private let notificationRepository: NotificationRepository
    private let airingReminderSource: AiringReminderSource
    private let ledger: SystemNoticeLedger
    private let authRepository: AuthRepository
    private let tokenStore: TokenStore
    private let watchStateStore: WatchStateStore
    private let collectionStore: CollectionStore
    private let nsfwPreferenceRepository: NsfwPreferenceRepository
    private let epTapCoordinator: EpTapCoordinator
    private let imageCacheRepository: ImageCacheRepository
    private let clock: any AppClock

    private let communityLock = AsyncSerialLock()
    private let airingLock = AsyncSerialLock()
    private let runtime = Mutex<RuntimeState>(RuntimeState())

    init(
        preferencesRepository: PreferencesRepository,
        notificationRepository: NotificationRepository,
        airingReminderSource: AiringReminderSource,
        ledger: SystemNoticeLedger,
        authRepository: AuthRepository,
        tokenStore: TokenStore,
        watchStateStore: WatchStateStore,
        collectionStore: CollectionStore,
        nsfwPreferenceRepository: NsfwPreferenceRepository,
        epTapCoordinator: EpTapCoordinator,
        imageCacheRepository: ImageCacheRepository,
        clock: any AppClock = SystemClock()
    ) {
        self.preferencesRepository = preferencesRepository
        self.notificationRepository = notificationRepository
        self.airingReminderSource = airingReminderSource
        self.ledger = ledger
        self.authRepository = authRepository
        self.tokenStore = tokenStore
        self.watchStateStore = watchStateStore
        self.collectionStore = collectionStore
        self.nsfwPreferenceRepository = nsfwPreferenceRepository
        self.epTapCoordinator = epTapCoordinator
        self.imageCacheRepository = imageCacheRepository
        self.clock = clock
    }

    /// 绑定状态回传（供 `AppContainer` 投影到 `@Observable`）并挂接系统通知中心代理。
    func bindCallbacks(
        onStatusChanged: @escaping @MainActor @Sendable (SystemNotificationPermissionState, SystemBackgroundRefreshState) -> Void,
        onRouteIntent: @escaping @MainActor @Sendable (SystemNotificationRouteIntent) -> Void
    ) {
        let flushed = runtime.withLock { state -> [SystemNotificationRouteIntent] in
            state.statusObserver = onStatusChanged
            state.routeHandler = onRouteIntent
            let routes = state.pendingRoutes
            state.pendingRoutes.removeAll()
            return routes
        }

        ChogumiNotificationDelegate.shared.attach(
            onResponse: { [weak self] event in
                await self?.handleNotificationResponse(event)
            },
            onOpenSettings: { [weak self] in
                self?.dispatchRoute(.notificationSettings)
            }
        )

        for intent in flushed {
            Task { @MainActor in
                onRouteIntent(intent)
            }
        }
    }

    /// 启动应用级观察：跟随偏好、登录会话、本地进度变更、收藏变更与系统后台刷新状态。
    func start() {
        let shouldStart = runtime.withLock { state -> Bool in
            guard !state.isStarted else { return false }
            state.isStarted = true
            return true
        }
        guard shouldStart else { return }

        let initialTask = Task { [weak self] in
            guard let self else { return }
            _ = try? await self.authRepository.ensureInitialized()
            await self.refreshSystemStatus()
            await self.reconcileAllPlans(reason: .startup)
        }

        let prefsTask = Task { [weak self] in
            guard let self else { return }
            for await _ in self.preferencesRepository.observeSnapshot() {
                if Task.isCancelled { break }
                await self.reconcileAllPlans(reason: .preferencesChanged)
            }
        }

        let sessionTask = Task { [weak self] in
            guard let self else { return }
            _ = try? await self.authRepository.ensureInitialized()
            let stream = await self.tokenStore.sessionsWhenAvailable()
            for await _ in stream {
                if Task.isCancelled { break }
                await self.reconcileAllPlans(reason: .sessionChanged)
            }
        }

        let watchTask = Task { [weak self] in
            guard let self else { return }
            for await changedSubjectIds in self.watchStateStore.observeLocalChanges() {
                if Task.isCancelled { break }
                await self.reconcileAiringReminders(
                    deliverDueWithinGrace: false,
                    changedSubjectIds: changedSubjectIds
                )
            }
        }

        let collectionTask = Task { [weak self] in
            guard let self else { return }
            for await _ in self.collectionStore.observeLocalChanges() {
                if Task.isCancelled { break }
                await self.reconcileAiringReminders(deliverDueWithinGrace: false)
            }
        }

        let nsfwTask = Task { [weak self] in
            guard let self else { return }
            for await _ in self.nsfwPreferenceRepository.observeChanges() {
                if Task.isCancelled { break }
                await self.reconcileAiringReminders(
                    deliverDueWithinGrace: false,
                    pruneHiddenDelivered: true
                )
            }
        }

        let badgeTask = Task { [weak self] in
            guard let self else { return }
            let stream = await self.notificationRepository.unreadTotalStream()
            for await total in stream {
                if Task.isCancelled { break }
                await self.syncAppBadgeCount(unreadTotal: total)
            }
        }

        let bgStatusTask = Task { [weak self] in
            guard let self else { return }
            let stream = NotificationCenter.default.notifications(
                named: UIApplication.backgroundRefreshStatusDidChangeNotification
            )
            for await _ in stream {
                if Task.isCancelled { break }
                await self.refreshSystemStatus()
            }
        }

        runtime.withLock { state in
            state.watchTasks = [
                initialTask,
                prefsTask,
                sessionTask,
                watchTask,
                collectionTask,
                nsfwTask,
                badgeTask,
                bgStatusTask,
            ]
        }
    }

    func stop() {
        let tasks = runtime.withLock { state -> [Task<Void, Never>] in
            state.isStarted = false
            let existing = state.watchTasks
            state.watchTasks.removeAll()
            return existing
        }
        for task in tasks {
            task.cancel()
        }
    }

    /// 跟随 SwiftUI `scenePhase`：回到前台重读系统权限与基线并清理已读通知；退入后台排定下一次 `BGAppRefreshTask`。
    func setForeground(_ isForeground: Bool) {
        let changed = runtime.withLock { state -> Bool in
            let prev = state.isForeground
            state.isForeground = isForeground
            return prev != isForeground
        }
        ChogumiNotificationDelegate.shared.setForeground(isForeground)
        guard changed else { return }

        if isForeground {
            Task { [weak self] in
                guard let self else { return }
                await self.refreshSystemStatus()
                await self.checkCommunity(isForeground: true)
                await self.reconcileAiringReminders(deliverDueWithinGrace: false)
            }
        } else {
            Task { [weak self] in
                await self?.scheduleBackgroundRefreshIfNeeded()
            }
        }
    }

    /// 从系统读取当前通知权限与后台 App 刷新状态；权限从关闭恢复为允许时自动补齐排程。
    @discardableResult
    func refreshSystemStatus() async -> SystemNotificationPermissionState {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        let nextPermission = Self.mapAuthorizationStatus(settings.authorizationStatus)
        let nextBackground = await MainActor.run {
            Self.mapBackgroundRefreshStatus(UIApplication.shared.backgroundRefreshStatus)
        }

        let transition = runtime.withLock { state -> (
            changed: Bool,
            becameAllowed: Bool,
            observer: (@MainActor @Sendable (SystemNotificationPermissionState, SystemBackgroundRefreshState) -> Void)?
        ) in
            let prevPermission = state.permissionState
            let prevBackground = state.backgroundRefreshState
            state.permissionState = nextPermission
            state.backgroundRefreshState = nextBackground
            let changed = prevPermission != nextPermission || prevBackground != nextBackground
            let becameAllowed = !prevPermission.isAllowed && nextPermission.isAllowed
            return (changed, becameAllowed, state.statusObserver)
        }

        if let observer = transition.observer {
            await observer(nextPermission, nextBackground)
        }
        if transition.changed {
            await reconcileAllPlans(reason: transition.becameAllowed ? .permissionRestored : .permissionChanged)
        }
        return nextPermission
    }

    /// 向系统申请通知权限（含 `.providesAppNotificationSettings`，使系统通知设置页出现「在 Chogumi 中配置」直达入口）。
    func requestAuthorization() async -> SystemNotificationPermissionState {
        let options: UNAuthorizationOptions = [.alert, .sound, .badge, .providesAppNotificationSettings]
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: options)
        return await refreshSystemStatus()
    }

    @MainActor
    func openSystemNotificationSettings() {
        let urlString = UIApplication.openNotificationSettingsURLString
        if let url = URL(string: urlString) {
            UIApplication.shared.open(url)
        }
    }

    @MainActor
    func openSystemAppSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
    }

    // MARK: - 后台刷新任务入口（SwiftUI `.backgroundTask(.appRefresh(...))`）

    func handleBackgroundRefreshTask() async {
        _ = try? await authRepository.ensureInitialized()
        await refreshSystemStatus()
        await scheduleBackgroundRefreshIfNeeded()

        guard !Task.isCancelled else { return }
        guard let snapshot = try? await preferencesRepository.snapshot() else { return }
        let permission = currentPermissionState()
        guard permission.isAllowed else { return }

        if snapshot.notifications.community && snapshot.features.community {
            await checkCommunity(isForeground: false)
        }

        guard !Task.isCancelled else { return }
        if snapshot.notifications.airing {
            await airingReminderSource.refreshStaleSources()
            guard !Task.isCancelled else { return }
            await reconcileAiringReminders(deliverDueWithinGrace: true)
        }
    }

    // MARK: - 计划对账

    private enum ReconcileReason {
        case startup
        case preferencesChanged
        case sessionChanged
        case permissionChanged
        case permissionRestored
    }

    private func reconcileAllPlans(reason: ReconcileReason) async {
        guard let prefs = try? await preferencesRepository.snapshot(),
              let session = try? await tokenStore.session() else {
            return
        }
        let permission = currentPermissionState()
        let accountId = session.isAuthenticated ? session.userId : nil

        let nextCommunity = CommunityPlan(
            enabled: prefs.notifications.community && prefs.features.community && accountId != nil && permission.isAllowed,
            interval: prefs.notifications.interval,
            accountId: accountId,
            sessionGeneration: session.generation
        )
        let nextAiring = AiringPlan(
            enabled: prefs.notifications.airing && accountId != nil && permission.isAllowed,
            mode: prefs.notifications.airingMode,
            dailyMinute: prefs.notifications.dailyMinute,
            accountId: accountId,
            sessionGeneration: session.generation
        )

        let prev = runtime.withLock { state -> (community: CommunityPlan?, airing: AiringPlan?) in
            let old = (state.lastCommunityPlan, state.lastAiringPlan)
            state.lastCommunityPlan = nextCommunity
            state.lastAiringPlan = nextAiring
            return old
        }

        // 1. 社区提醒状态变更处理
        let communityAccountSwitched: Bool = if let prevPlan = prev.community,
            prevPlan.accountId != nil,
            prevPlan.accountId != nextCommunity.accountId || prevPlan.sessionGeneration != nextCommunity.sessionGeneration {
            true
        } else {
            false
        }
        let communityTurnedOff = !nextCommunity.enabled
        if communityTurnedOff || communityAccountSwitched {
            await stopCommunity(clearLedger: !prefs.notifications.community || !prefs.features.community || accountId == nil || communityAccountSwitched)
        }
        if nextCommunity.enabled,
           prev.community != nextCommunity || reason == .startup || reason == .permissionRestored {
            let isForeground = runtime.withLock { $0.isForeground }
            await checkCommunity(isForeground: isForeground)
        }

        // 2. 放送提醒状态变更处理
        let airingAccountSwitched: Bool = if let prevPlan = prev.airing,
            prevPlan.accountId != nil,
            prevPlan.accountId != nextAiring.accountId || prevPlan.sessionGeneration != nextAiring.sessionGeneration {
            true
        } else {
            false
        }
        if !nextAiring.enabled || airingAccountSwitched {
            await stopAiring(clearLedger: !prefs.notifications.airing || accountId == nil || airingAccountSwitched)
        }
        if nextAiring.enabled,
           prev.airing != nextAiring || reason == .startup || reason == .permissionRestored {
            await reconcileAiringReminders(deliverDueWithinGrace: false)
        }

        // 3. 同步后台刷新任务与 App 角标
        await scheduleBackgroundRefreshIfNeeded()
        let total = await notificationRepository.unreadTotalCount()
        await syncAppBadgeCount(unreadTotal: total)
    }

    // MARK: - 社区提醒单轮检查

    func checkCommunity(isForeground: Bool) async {
        await communityLock.withUninterruptibleLock {
            guard let prefs = try? await self.preferencesRepository.snapshot(),
                  prefs.notifications.community,
                  prefs.features.community else {
                return
            }
            let permission = self.currentPermissionState()
            guard permission.isAllowed else { return }

            let outcome: Outcome<UnreadSnapshot?>
            do {
                outcome = try await self.notificationRepository.unreadSnapshot()
            } catch {
                return
            }
            guard case .success(let snapshot) = outcome else { return }
            guard let snapshot else {
                await self.removeDeliveredCommunityNotifications()
                await self.syncAppBadgeCount(unreadTotal: 0)
                return
            }

            await self.postCommunitySnapshot(snapshot, isForeground: isForeground)
        }
    }

    private func postCommunitySnapshot(_ snapshot: UnreadSnapshot, isForeground: Bool) async {
        do {
            let baseline = try await ledger.noticeBaseline(accountId: snapshot.accountId)
            let deferred = try await ledger.deferredNotices(accountId: snapshot.accountId)
            let notifiedMessages = try await ledger.notifiedMessages(accountId: snapshot.accountId)
            await postCommunitySnapshot(
                snapshot,
                baseline: baseline,
                deferred: deferred,
                notifiedMessages: notifiedMessages,
                isForeground: isForeground
            )
        } catch {
            // 账本读失败时不投递，留给下一轮。
        }
    }

    private func postCommunitySnapshot(
        _ snapshot: UnreadSnapshot,
        baseline: Int?,
        deferred: Set<Int>,
        notifiedMessages: Int?,
        isForeground: Bool
    ) async {
        let center = UNUserNotificationCenter.current()
        let delivered = await center.deliveredNotifications()
        let shownIds = Set(
            delivered.compactMap { SystemNotificationIdentifiers.noticeId(fromIdentifier: $0.request.identifier) }
        )

        let round = noticeRoundOf(
            unread: snapshot.notices,
            baseline: baseline,
            shown: shownIds,
            suppress: isForeground,
            isComplete: snapshot.isComplete,
            deferred: deferred
        )

        if !round.cancel.isEmpty {
            _ = try? await notificationRepository.withUnreadSnapshot(snapshot) {
                let ids = round.cancel.map { SystemNotificationIdentifiers.noticeIdentifier(id: $0) }
                center.removeDeliveredNotifications(withIdentifiers: ids)
            }
        }

        var pendingDeferred = round.deferred
        for notice in round.post {
            let request = await buildCommunityNoticeRequest(notice: notice, session: snapshot.session)
            let posted: Bool = (try? await notificationRepository.withUnreadSnapshot(snapshot) {
                do {
                    try await center.add(request)
                    return true
                } catch {
                    return false
                }
            }) ?? false
            if posted {
                pendingDeferred.remove(notice.id)
            } else {
                pendingDeferred.insert(notice.id)
            }
        }

        var messageCountToRecord = snapshot.messages
        if let unreadMessages = snapshot.messages {
            switch messageRoundOf(count: unreadMessages, notified: notifiedMessages, suppress: isForeground) {
            case .post(let count):
                let request = buildUnreadMessagesRequest(count: count, session: snapshot.session)
                let posted: Bool = (try? await notificationRepository.withUnreadSnapshot(snapshot) {
                    do {
                        try await center.add(request)
                        return true
                    } catch {
                        return false
                    }
                }) ?? false
                if !posted {
                    messageCountToRecord = nil
                }
            case .cancel:
                _ = try? await notificationRepository.withUnreadSnapshot(snapshot) {
                    center.removeDeliveredNotifications(withIdentifiers: [SystemNotificationIdentifiers.messageIdentifier])
                }
            case .keep:
                break
            }
        }

        let finalMessageCount = messageCountToRecord
        let finalDeferred = pendingDeferred
        _ = try? await notificationRepository.withUnreadSnapshot(snapshot) {
            try await self.ledger.recordRound(
                accountId: snapshot.accountId,
                baseline: round.baseline,
                messages: finalMessageCount,
                deferred: finalDeferred
            )
        }

        let unreadTotal = snapshot.total + (snapshot.messages ?? 0)
        await syncAppBadgeCount(unreadTotal: unreadTotal)
    }

    private func buildCommunityNoticeRequest(
        notice: NoticeBo,
        session: AccountSession
    ) async -> UNNotificationRequest {
        let copy = SystemNotificationCopy.communityNotice(notice)
        let channel = noticeChannelOf(notice.kind)
        let payload = SystemNotificationPayload.notice(
            accountId: session.viewerId,
            sessionGeneration: session.generation,
            noticeId: notice.id,
            routeURL: BgmWeb.noticeURL(for: notice)
        )

        let content = UNMutableNotificationContent()
        content.title = copy.title
        content.body = copy.body
        content.sound = .default
        content.categoryIdentifier = SystemNotificationIdentifiers.noticeCategoryId
        content.threadIdentifier = SystemNotificationIdentifiers.threadIdentifier(for: channel)
        content.userInfo = payload.toUserInfo()
        if let attachment = await NotificationAttachmentBuilder.makeAttachment(
            rawURL: notice.sender.avatar,
            isAvatar: true,
            imageCacheRepository: imageCacheRepository
        ) {
            content.attachments = [attachment]
        }

        return UNNotificationRequest(
            identifier: SystemNotificationIdentifiers.noticeIdentifier(id: notice.id),
            content: content,
            trigger: nil
        )
    }

    private func buildUnreadMessagesRequest(
        count: Int,
        session: AccountSession
    ) -> UNNotificationRequest {
        let copy = SystemNotificationCopy.unreadMessages(count: count)
        let payload = SystemNotificationPayload.message(
            accountId: session.viewerId,
            sessionGeneration: session.generation
        )

        let content = UNMutableNotificationContent()
        content.title = copy.title
        content.body = copy.body
        content.sound = .default
        content.categoryIdentifier = SystemNotificationIdentifiers.messageCategoryId
        content.threadIdentifier = SystemNotificationIdentifiers.threadIdentifier(for: .message)
        content.userInfo = payload.toUserInfo()

        return UNNotificationRequest(
            identifier: SystemNotificationIdentifiers.messageIdentifier,
            content: content,
            trigger: nil
        )
    }

    private func stopCommunity(clearLedger: Bool) async {
        await communityLock.withUninterruptibleLock {
            await self.removeDeliveredCommunityNotifications()
            if clearLedger {
                try? await self.ledger.forgetCommunity()
            }
            await self.syncAppBadgeCount(unreadTotal: 0)
        }
    }

    private func removeDeliveredCommunityNotifications() async {
        let center = UNUserNotificationCenter.current()
        let delivered = await center.deliveredNotifications()
        let deliveredIds = delivered
            .map(\.request.identifier)
            .filter(SystemNotificationIdentifiers.isCommunityIdentifier)
        if !deliveredIds.isEmpty {
            center.removeDeliveredNotifications(withIdentifiers: deliveredIds)
        }
    }

    // MARK: - 放送提醒 7 日滚动本地排程

    private enum DesiredAiringPlan {
        case atAiring(
            item: PlannedAiringNotification,
            identifier: String,
            fingerprint: AiringScheduledNotificationFingerprint,
            requiresAttachment: Bool,
            entry: ScheduledAiringEntry
        )
        case daily(
            digest: PlannedDailyDigest,
            identifier: String,
            fingerprint: AiringScheduledNotificationFingerprint,
            entry: ScheduledAiringEntry
        )

        var identifier: String {
            switch self {
            case .atAiring(_, let identifier, _, _, _),
                 .daily(_, let identifier, _, _):
                identifier
            }
        }

        var fingerprint: AiringScheduledNotificationFingerprint {
            switch self {
            case .atAiring(_, _, let fingerprint, _, _),
                 .daily(_, _, let fingerprint, _):
                fingerprint
            }
        }

        var requiresAttachment: Bool {
            switch self {
            case .atAiring(_, _, _, let requiresAttachment, _):
                requiresAttachment
            case .daily:
                false
            }
        }

        var entry: ScheduledAiringEntry {
            switch self {
            case .atAiring(_, _, _, _, let entry),
                 .daily(_, _, _, let entry):
                entry
            }
        }
    }

    func reconcileAiringReminders(
        deliverDueWithinGrace: Bool,
        pruneHiddenDelivered: Bool = false,
        changedSubjectIds: Set<Int>? = nil
    ) async {
        await airingLock.withUninterruptibleLock {
            guard let prefs = try? await self.preferencesRepository.snapshot(),
                  prefs.notifications.airing else {
                return
            }
            let permission = self.currentPermissionState()
            guard permission.isAllowed else { return }

            guard let snapshot = try? await self.airingReminderSource.loadLocalSnapshot(),
                  let accountId = snapshot.accountId else {
                return
            }

            // 本地逐集状态变动若与本周在追放送列表完全无关，直接短路，零系统通知 IPC 与附件磁盘写入。
            if let changedSubjectIds, !deliverDueWithinGrace, !pruneHiddenDelivered {
                guard airingWatchChangeAffectsFollowed(
                    changedSubjectIds: changedSubjectIds,
                    followed: snapshot.followed
                ) else {
                    return
                }
            }

            let nowMillis = self.clock.nowMillis()
            let center = UNUserNotificationCenter.current()

            // 先于任何清理或重建读取系统待发与已送达队列，用于识别已被系统按时触发并划掉的定时提醒。
            let initialPending = await center.pendingNotificationRequests()
            let delivered = await center.deliveredNotifications()
            let todayISO = snapshot.today.isoDateString

            let pendingSubjectIds = Set(
                initialPending.compactMap { request -> Int? in
                    guard let entry = SystemNotificationIdentifiers.airingEntry(fromIdentifier: request.identifier),
                          entry.accountId == accountId,
                          entry.dateISO == todayISO else {
                        return nil
                    }
                    return entry.subjectId
                }
            )
            let deliveredSubjectIds = Set(
                delivered.compactMap { notification -> Int? in
                    guard let entry = SystemNotificationIdentifiers.airingEntry(fromIdentifier: notification.request.identifier),
                          entry.accountId == accountId,
                          entry.dateISO == todayISO else {
                        return nil
                    }
                    return entry.subjectId
                }
            )

            let recordedPosted = (try? await self.ledger.airingPosted(accountId: accountId, date: snapshot.today)) ?? []
            let scheduledEntries = (try? await self.ledger.airingScheduledEntries()) ?? []
            let reconciled = reconcileAiringPostedIds(
                accountId: accountId,
                date: snapshot.today,
                nowMillis: nowMillis,
                recordedPosted: recordedPosted,
                deliveredSubjectIds: deliveredSubjectIds,
                pendingSubjectIds: pendingSubjectIds,
                scheduledEntries: scheduledEntries
            )

            // 在重写待发排程账本前，先把已确认按时触发的条目持久化到当日已发账本。
            for subjectId in reconciled.newlyFired.sorted() {
                try? await self.ledger.markAiringPosted(
                    accountId: accountId,
                    date: snapshot.today,
                    subjectId: subjectId
                )
            }

            if pruneHiddenDelivered && !snapshot.allowNsfw {
                let visibleSubjectIds = Set(snapshot.followed.map(\.subject.id))
                let hiddenDeliveredIds = delivered.compactMap { notification -> String? in
                    let id = notification.request.identifier
                    guard let entry = SystemNotificationIdentifiers.airingEntry(fromIdentifier: id) else {
                        return nil
                    }
                    if entry.accountId != accountId {
                        return id
                    }
                    if entry.subjectId == SystemNoticeLedger.digestSubjectId {
                        return id
                    }
                    return visibleSubjectIds.contains(entry.subjectId) ? nil : id
                }
                if !hiddenDeliveredIds.isEmpty {
                    center.removeDeliveredNotifications(withIdentifiers: hiddenDeliveredIds)
                }
            }

            // 再检查本轮是否有已落入 1 小时宽限窗口且尚未发出的条目（仅在后台刷新或补检时触发）。
            let immediatePosted: Set<Int>
            if deliverDueWithinGrace {
                immediatePosted = await self.deliverDueAiringItemsIfNeeded(
                    snapshot: snapshot,
                    accountId: accountId,
                    settings: prefs.notifications,
                    postedToday: reconciled.effectivePosted,
                    nowMillis: nowMillis,
                    center: center
                )
            } else {
                immediatePosted = []
            }

            let finalPosted = reconciled.effectivePosted.union(immediatePosted)
            let isWatchStateDelta = changedSubjectIds != nil
            var desiredPlans: [DesiredAiringPlan] = []

            switch prefs.notifications.airingMode {
            case .atAiring:
                let items = plannedAiringNotifications(
                    accountId: accountId,
                    week: snapshot.week,
                    followed: snapshot.followed,
                    today: snapshot.today,
                    nowMillis: nowMillis,
                    postedToday: finalPosted,
                    watchStatesBySubject: snapshot.watchStatesBySubject,
                    nextEpisodeIdBySubject: snapshot.nextEpisodeIdBySubject
                )
                desiredPlans.reserveCapacity(items.count)
                for item in items {
                    let identifier = SystemNotificationIdentifiers.airingIdentifier(
                        accountId: snapshot.session.viewerId,
                        date: item.date,
                        subjectId: item.reminder.subject.id
                    )
                    let fingerprint = Self.desiredAiringFingerprint(
                        identifier: identifier,
                        reminder: item.reminder,
                        fireAtMillis: item.fireAtMillis,
                        canMarkWatched: item.canMarkWatched,
                        session: snapshot.session
                    )
                    let hasCoverURL = !(item.reminder.subject.coverURL?
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                        .isEmpty ?? true)
                    let entry = ScheduledAiringEntry(
                        accountId: accountId,
                        dateISO: item.date.isoDateString,
                        subjectId: item.reminder.subject.id,
                        fireAtMillis: item.fireAtMillis
                    )
                    desiredPlans.append(
                        .atAiring(
                            item: item,
                            identifier: identifier,
                            fingerprint: fingerprint,
                            requiresAttachment: !isWatchStateDelta && hasCoverURL,
                            entry: entry
                        )
                    )
                }

            case .daily:
                let digests = plannedDailyDigestNotifications(
                    accountId: accountId,
                    week: snapshot.week,
                    followed: snapshot.followed,
                    minuteOfDay: prefs.notifications.dailyMinute,
                    nowMillis: nowMillis,
                    timeZone: BangumiSite.displayTimeZone,
                    postedTodayDate: snapshot.today,
                    postedToday: finalPosted,
                    digestSubjectId: SystemNoticeLedger.digestSubjectId
                )
                desiredPlans.reserveCapacity(digests.count)
                for digest in digests {
                    let identifier = SystemNotificationIdentifiers.airingDigestIdentifier(
                        accountId: snapshot.session.viewerId,
                        date: digest.date
                    )
                    let fingerprint = Self.desiredDailyDigestFingerprint(
                        identifier: identifier,
                        reminders: digest.reminders,
                        fireAtMillis: digest.fireAtMillis,
                        session: snapshot.session
                    )
                    let entry = ScheduledAiringEntry(
                        accountId: accountId,
                        dateISO: digest.date.isoDateString,
                        subjectId: SystemNoticeLedger.digestSubjectId,
                        fireAtMillis: digest.fireAtMillis
                    )
                    desiredPlans.append(
                        .daily(
                            digest: digest,
                            identifier: identifier,
                            fingerprint: fingerprint,
                            entry: entry
                        )
                    )
                }
            }

            // 写入系统通知中心前再次校验会话未变更，防止换号后写入旧账号排程。
            guard (try? await self.tokenStore.requireCurrent(snapshot.session)) != nil else {
                return
            }

            let commitNowMillis = self.clock.nowMillis()
            let activePlans = desiredPlans.filter { $0.entry.fireAtMillis > commitNowMillis }

            let currentPending: [UNNotificationRequest]
            if immediatePosted.isEmpty {
                currentPending = initialPending
            } else {
                currentPending = await center.pendingNotificationRequests()
            }

            var existingById: [String: AiringScheduledNotificationFingerprint] = [:]
            for request in currentPending where SystemNotificationIdentifiers.isAiringIdentifier(request.identifier) {
                existingById[request.identifier] = Self.fingerprint(from: request)
            }
            var requiresAttachmentById: [String: Bool] = [:]
            for plan in activePlans where plan.requiresAttachment {
                requiresAttachmentById[plan.identifier] = true
            }

            let diff = diffAiringScheduledNotifications(
                existing: existingById,
                desired: activePlans.map(\.fingerprint),
                requiresAttachmentByIdentifier: requiresAttachmentById
            )

            if !diff.staleIdentifiers.isEmpty {
                center.removePendingNotificationRequests(withIdentifiers: diff.staleIdentifiers)
            }

            var actuallyScheduled: [ScheduledAiringEntry] = []
            actuallyScheduled.reserveCapacity(activePlans.count)
            for plan in activePlans {
                guard diff.identifiersToAdd.contains(plan.identifier) else {
                    actuallyScheduled.append(plan.entry)
                    continue
                }
                let request: UNNotificationRequest
                switch plan {
                case .atAiring(let item, _, _, _, _):
                    request = await self.buildAiringRequest(
                        reminder: item.reminder,
                        date: item.date,
                        fireAtMillis: item.fireAtMillis,
                        canMarkWatched: item.canMarkWatched,
                        session: snapshot.session,
                        immediate: false
                    )
                case .daily(let digest, _, _, _):
                    request = self.buildDailyDigestRequest(
                        reminders: digest.reminders,
                        date: digest.date,
                        fireAtMillis: digest.fireAtMillis,
                        session: snapshot.session,
                        immediate: false
                    )
                }
                if (try? await center.add(request)) != nil {
                    actuallyScheduled.append(plan.entry)
                }
            }
            if actuallyScheduled != scheduledEntries {
                try? await self.ledger.replaceAiringScheduled(actuallyScheduled)
            }
        }
    }

    private func deliverDueAiringItemsIfNeeded(
        snapshot: AiringReminderLocalSnapshot,
        accountId: Int,
        settings: NotificationSettings,
        postedToday: Set<Int>,
        nowMillis: Int64,
        center: UNUserNotificationCenter
    ) async -> Set<Int> {
        var postedNow: Set<Int> = []
        switch settings.airingMode {
        case .atAiring:
            let todayDay = snapshot.week[snapshot.today.isoWeekday] ?? .empty
            let reminders = airingRemindersOf(day: todayDay, followed: snapshot.followed, date: snapshot.today)
            let schedule = airingScheduleOf(
                reminders: reminders,
                date: snapshot.today,
                posted: postedToday,
                nowMillis: nowMillis
            )
            for reminder in schedule.due {
                if let episode = reminder.episode,
                   snapshot.watchStatesBySubject[reminder.subject.id]?[episode.id] == .done {
                    continue
                }
                let canMarkWatched = reminder.episode.map {
                    snapshot.nextEpisodeIdBySubject[reminder.subject.id] == $0.id
                } ?? false
                let request = await buildAiringRequest(
                    reminder: reminder,
                    date: snapshot.today,
                    fireAtMillis: nowMillis,
                    canMarkWatched: canMarkWatched,
                    session: snapshot.session,
                    immediate: true
                )
                guard (try? await tokenStore.requireCurrent(snapshot.session)) != nil else { return postedNow }
                if (try? await center.add(request)) != nil {
                    postedNow.insert(reminder.subject.id)
                    try? await ledger.markAiringPosted(
                        accountId: accountId,
                        date: snapshot.today,
                        subjectId: reminder.subject.id
                    )
                }
            }

        case .daily:
            let lastMillis = lastDailyMillisOf(
                nowMillis: nowMillis,
                minuteOfDay: settings.dailyMinute,
                timeZone: BangumiSite.displayTimeZone
            )
            let lastBroadcastDate = airingDate(atMillis: lastMillis)
            guard nowMillis - lastMillis <= airingReminderGraceMillis,
                  lastBroadcastDate == snapshot.today,
                  !postedToday.contains(SystemNoticeLedger.digestSubjectId) else {
                return postedNow
            }
            let todayDay = snapshot.week[snapshot.today.isoWeekday] ?? .empty
            let reminders = airingRemindersOf(day: todayDay, followed: snapshot.followed, date: snapshot.today)
            guard !reminders.isEmpty else { return postedNow }
            let request = buildDailyDigestRequest(
                reminders: reminders,
                date: snapshot.today,
                fireAtMillis: nowMillis,
                session: snapshot.session,
                immediate: true
            )
            guard (try? await tokenStore.requireCurrent(snapshot.session)) != nil else { return postedNow }
            if (try? await center.add(request)) != nil {
                postedNow.insert(SystemNoticeLedger.digestSubjectId)
                try? await ledger.markAiringPosted(
                    accountId: accountId,
                    date: snapshot.today,
                    subjectId: SystemNoticeLedger.digestSubjectId
                )
            }
        }
        return postedNow
    }

    private func buildAiringRequest(
        reminder: AiringReminder,
        date: BangumiSite.CalendarDay,
        fireAtMillis: Int64,
        canMarkWatched: Bool,
        session: AccountSession,
        immediate: Bool
    ) async -> UNNotificationRequest {
        let copy = SystemNotificationCopy.airingReminder(reminder)
        let payload = SystemNotificationPayload.airing(
            accountId: session.viewerId,
            sessionGeneration: session.generation,
            subjectId: reminder.subject.id,
            episodeId: canMarkWatched ? reminder.episode?.id : nil
        )

        let content = UNMutableNotificationContent()
        content.title = copy.title
        content.body = copy.body
        content.sound = .default
        content.categoryIdentifier = canMarkWatched
            ? SystemNotificationIdentifiers.airingWatchedCategoryId
            : SystemNotificationIdentifiers.airingCategoryId
        content.threadIdentifier = SystemNotificationIdentifiers.threadIdentifier(for: .airing)
        content.userInfo = payload.toUserInfo()
        if let attachment = await NotificationAttachmentBuilder.makeAttachment(
            rawURL: reminder.subject.coverURL,
            isAvatar: false,
            imageCacheRepository: imageCacheRepository
        ) {
            content.attachments = [attachment]
        }

        let trigger: UNNotificationTrigger? = immediate
            ? nil
            : makeCalendarTrigger(forMillis: fireAtMillis, fixedTimeZone: BangumiSite.bangumiTimeZone)
        return UNNotificationRequest(
            identifier: SystemNotificationIdentifiers.airingIdentifier(
                accountId: session.viewerId,
                date: date,
                subjectId: reminder.subject.id
            ),
            content: content,
            trigger: trigger
        )
    }

    private func buildDailyDigestRequest(
        reminders: [AiringReminder],
        date: BangumiSite.CalendarDay,
        fireAtMillis: Int64,
        session: AccountSession,
        immediate: Bool
    ) -> UNNotificationRequest {
        let copy = SystemNotificationCopy.airingDigest(reminders)
        let payload = SystemNotificationPayload.airingDigest(
            accountId: session.viewerId,
            sessionGeneration: session.generation
        )

        let content = UNMutableNotificationContent()
        content.title = copy.title
        content.body = copy.body
        content.sound = .default
        content.categoryIdentifier = SystemNotificationIdentifiers.airingDigestCategoryId
        content.threadIdentifier = SystemNotificationIdentifiers.threadIdentifier(for: .airing)
        content.userInfo = payload.toUserInfo()

        let trigger: UNNotificationTrigger? = immediate
            ? nil
            : makeCalendarTrigger(forMillis: fireAtMillis, fixedTimeZone: nil)
        return UNNotificationRequest(
            identifier: SystemNotificationIdentifiers.airingDigestIdentifier(
                accountId: session.viewerId,
                date: date
            ),
            content: content,
            trigger: trigger
        )
    }

    private func makeCalendarTrigger(
        forMillis fireAtMillis: Int64,
        fixedTimeZone: TimeZone?
    ) -> UNCalendarNotificationTrigger {
        let comps = Self.triggerDateComponents(forMillis: fireAtMillis, fixedTimeZone: fixedTimeZone)
        return UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
    }

    private static func triggerDateComponents(
        forMillis fireAtMillis: Int64,
        fixedTimeZone: TimeZone?
    ) -> DateComponents {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = fixedTimeZone ?? BangumiSite.displayTimeZone
        let date = Date(timeIntervalSince1970: TimeInterval(fireAtMillis) / 1000.0)
        var comps = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        if let fixedTimeZone {
            comps.timeZone = fixedTimeZone
        }
        return comps
    }

    private static func triggerKey(from dateComponents: DateComponents) -> AiringScheduledTriggerKey {
        AiringScheduledTriggerKey(
            year: dateComponents.year,
            month: dateComponents.month,
            day: dateComponents.day,
            hour: dateComponents.hour,
            minute: dateComponents.minute,
            second: dateComponents.second,
            timeZoneSecondsFromGMT: (dateComponents.timeZone ?? BangumiSite.displayTimeZone).secondsFromGMT()
        )
    }

    private static func triggerKey(from trigger: UNNotificationTrigger?) -> AiringScheduledTriggerKey {
        guard let calendarTrigger = trigger as? UNCalendarNotificationTrigger else {
            return AiringScheduledTriggerKey(
                year: nil,
                month: nil,
                day: nil,
                hour: nil,
                minute: nil,
                second: nil,
                timeZoneSecondsFromGMT: nil
            )
        }
        return triggerKey(from: calendarTrigger.dateComponents)
    }

    private static func desiredAiringFingerprint(
        identifier: String,
        reminder: AiringReminder,
        fireAtMillis: Int64,
        canMarkWatched: Bool,
        session: AccountSession
    ) -> AiringScheduledNotificationFingerprint {
        let copy = SystemNotificationCopy.airingReminder(reminder)
        let payload = SystemNotificationPayload.airing(
            accountId: session.viewerId,
            sessionGeneration: session.generation,
            subjectId: reminder.subject.id,
            episodeId: canMarkWatched ? reminder.episode?.id : nil
        )
        let categoryIdentifier = canMarkWatched
            ? SystemNotificationIdentifiers.airingWatchedCategoryId
            : SystemNotificationIdentifiers.airingCategoryId
        let comps = triggerDateComponents(forMillis: fireAtMillis, fixedTimeZone: BangumiSite.bangumiTimeZone)
        return AiringScheduledNotificationFingerprint(
            identifier: identifier,
            title: copy.title,
            body: copy.body,
            categoryIdentifier: categoryIdentifier,
            threadIdentifier: SystemNotificationIdentifiers.threadIdentifier(for: .airing),
            payloadKey: payload.canonicalKey,
            trigger: triggerKey(from: comps),
            hasAttachment: false
        )
    }

    private static func desiredDailyDigestFingerprint(
        identifier: String,
        reminders: [AiringReminder],
        fireAtMillis: Int64,
        session: AccountSession
    ) -> AiringScheduledNotificationFingerprint {
        let copy = SystemNotificationCopy.airingDigest(reminders)
        let payload = SystemNotificationPayload.airingDigest(
            accountId: session.viewerId,
            sessionGeneration: session.generation
        )
        let comps = triggerDateComponents(forMillis: fireAtMillis, fixedTimeZone: nil)
        return AiringScheduledNotificationFingerprint(
            identifier: identifier,
            title: copy.title,
            body: copy.body,
            categoryIdentifier: SystemNotificationIdentifiers.airingDigestCategoryId,
            threadIdentifier: SystemNotificationIdentifiers.threadIdentifier(for: .airing),
            payloadKey: payload.canonicalKey,
            trigger: triggerKey(from: comps),
            hasAttachment: false
        )
    }

    private static func fingerprint(
        from request: UNNotificationRequest
    ) -> AiringScheduledNotificationFingerprint {
        let payloadKey = SystemNotificationPayload.from(userInfo: request.content.userInfo)?.canonicalKey ?? ""
        return AiringScheduledNotificationFingerprint(
            identifier: request.identifier,
            title: request.content.title,
            body: request.content.body,
            categoryIdentifier: request.content.categoryIdentifier,
            threadIdentifier: request.content.threadIdentifier,
            payloadKey: payloadKey,
            trigger: triggerKey(from: request.trigger),
            hasAttachment: !request.content.attachments.isEmpty
        )
    }

    private func stopAiring(clearLedger: Bool) async {
        await airingLock.withUninterruptibleLock {
            let center = UNUserNotificationCenter.current()
            let pending = await center.pendingNotificationRequests()
            let pendingIds = pending
                .map(\.identifier)
                .filter(SystemNotificationIdentifiers.isAiringIdentifier)
            if !pendingIds.isEmpty {
                center.removePendingNotificationRequests(withIdentifiers: pendingIds)
            }
            let delivered = await center.deliveredNotifications()
            let deliveredIds = delivered
                .map(\.request.identifier)
                .filter(SystemNotificationIdentifiers.isAiringIdentifier)
            if !deliveredIds.isEmpty {
                center.removeDeliveredNotifications(withIdentifiers: deliveredIds)
            }
            if clearLedger {
                try? await self.ledger.forgetAiring()
            } else {
                try? await self.ledger.replaceAiringScheduled([])
            }
        }
    }

    // MARK: - 通知点击与快捷动作处理

    private func handleNotificationResponse(_ event: ChogumiNotificationResponseEvent) async {
        _ = try? await authRepository.ensureInitialized()
        guard let payload = event.payload else { return }

        let currentSession = try? await tokenStore.session()
        let sessionMatches: Bool = if let currentSession {
            currentSession.isAuthenticated
                && currentSession.userId == payload.accountId
                && currentSession.generation == payload.sessionGeneration
        } else {
            false
        }

        let center = UNUserNotificationCenter.current()

        switch event.actionIdentifier {
        case SystemNotificationIdentifiers.markReadActionId:
            center.removeDeliveredNotifications(withIdentifiers: [event.identifier])
            guard sessionMatches,
                  let currentSession,
                  case .notice(_, _, let noticeId, _) = payload else {
                return
            }
            _ = try? await notificationRepository.markRead(id: noticeId, expectedSession: currentSession)
            let total = await notificationRepository.unreadTotalCount()
            await syncAppBadgeCount(unreadTotal: total)

        case SystemNotificationIdentifiers.markWatchedActionId:
            center.removeDeliveredNotifications(withIdentifiers: [event.identifier])
            guard sessionMatches,
                  let currentSession,
                  case .airing(_, _, let subjectId, let episodeId?) = payload else {
                return
            }
            await runWatchedActionWithTimeout(
                subjectId: subjectId,
                episodeId: episodeId,
                session: currentSession
            )
            await reconcileAiringReminders(deliverDueWithinGrace: false)

        case UNNotificationDefaultActionIdentifier:
            switch payload {
            case .notice(_, _, let noticeId, let routeURL):
                if sessionMatches, let currentSession {
                    Task { [notificationRepository] in
                        _ = try? await notificationRepository.markRead(id: noticeId, expectedSession: currentSession)
                    }
                }
                if let routeURL, let route = BgmWeb.parseInAppRoute(routeURL) {
                    dispatchRoute(.inAppRoute(route))
                } else {
                    dispatchRoute(.notificationsInbox)
                }

            case .message:
                dispatchRoute(.messagesInbox)

            case .airing(_, _, let subjectId, _):
                dispatchRoute(.inAppRoute(.subject(id: subjectId)))

            case .airingDigest:
                dispatchRoute(.inAppRoute(.calendar))
            }

        default:
            break
        }
    }

    private func runWatchedActionWithTimeout(
        subjectId: Int,
        episodeId: Int,
        session: AccountSession
    ) async {
        _ = await WatchedActionRunner.runWithTimeout(
            origin: .notification,
            subjectId: subjectId,
            episodeId: episodeId,
            expectedSession: session,
            coordinator: epTapCoordinator,
            source: airingReminderSource
        )
    }

    // MARK: - BGAppRefreshTask 调度与角标同步

    func scheduleBackgroundRefreshIfNeeded() async {
        let taskId = SystemNotificationIdentifiers.backgroundRefreshTaskId
        guard let prefs = try? await preferencesRepository.snapshot(),
              let session = try? await tokenStore.session(),
              session.isAuthenticated,
              currentPermissionState().isAllowed else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: taskId)
            return
        }

        let intervalSeconds: TimeInterval?
        if prefs.notifications.community && prefs.features.community {
            intervalSeconds = prefs.notifications.interval.seconds
        } else if prefs.notifications.airing {
            intervalSeconds = Self.airingBackgroundRefreshInterval
        } else {
            intervalSeconds = nil
        }

        guard let intervalSeconds else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: taskId)
            return
        }

        let request = BGAppRefreshTaskRequest(identifier: taskId)
        request.earliestBeginDate = Date().addingTimeInterval(intervalSeconds)
        if #available(iOS 27.0, *) {
            try? await BGTaskScheduler.shared.submitTaskRequest(request)
        } else {
            try? BGTaskScheduler.shared.submit(request)
        }
    }

    private func syncAppBadgeCount(unreadTotal: Int) async {
        guard currentPermissionState().isAllowed,
              let prefs = try? await preferencesRepository.snapshot(),
              prefs.notifications.community,
              prefs.features.community,
              let session = try? await tokenStore.session(),
              session.isAuthenticated else {
            try? await UNUserNotificationCenter.current().setBadgeCount(0)
            return
        }
        try? await UNUserNotificationCenter.current().setBadgeCount(max(0, unreadTotal))
    }

    // MARK: - Helpers

    private func currentPermissionState() -> SystemNotificationPermissionState {
        runtime.withLock { $0.permissionState }
    }

    private func dispatchRoute(_ intent: SystemNotificationRouteIntent) {
        let handler = runtime.withLock { state -> (@MainActor @Sendable (SystemNotificationRouteIntent) -> Void)? in
            if let existing = state.routeHandler {
                return existing
            }
            state.pendingRoutes.append(intent)
            return nil
        }
        if let handler {
            Task { @MainActor in
                handler(intent)
            }
        }
    }

    private static func mapAuthorizationStatus(
        _ status: UNAuthorizationStatus
    ) -> SystemNotificationPermissionState {
        switch status {
        case .notDetermined: .notDetermined
        case .denied: .denied
        case .authorized: .authorized
        case .provisional: .provisional
        case .ephemeral: .ephemeral
        @unknown default: .denied
        }
    }

    private static func mapBackgroundRefreshStatus(
        _ status: UIBackgroundRefreshStatus
    ) -> SystemBackgroundRefreshState {
        switch status {
        case .available: .available
        case .denied: .denied
        case .restricted: .restricted
        @unknown default: .restricted
        }
    }

    // MARK: - Debug 测试通知（仅 Debug 构建可见）

    #if DEBUG
    func postDebugAiringSample(digest: Bool) async -> Int {
        guard let snapshot = try? await airingReminderSource.loadLocalSnapshot() else {
            return 0
        }
        var sampleDate = snapshot.today
        var reminders: [AiringReminder] = []
        for offset in 0..<7 {
            let candidate = snapshot.today.addingDays(offset)
            let day = snapshot.week[candidate.isoWeekday] ?? .empty
            let found = airingRemindersOf(day: day, followed: snapshot.followed, date: candidate)
            if !found.isEmpty {
                sampleDate = candidate
                reminders = found
                break
            }
        }
        guard !reminders.isEmpty else { return 0 }
        let center = UNUserNotificationCenter.current()
        if digest {
            let base = buildDailyDigestRequest(
                reminders: reminders,
                date: sampleDate,
                fireAtMillis: clock.nowMillis(),
                session: snapshot.session,
                immediate: true
            )
            let request = UNNotificationRequest(
                identifier: "debug.sample.\(base.identifier)",
                content: base.content,
                trigger: nil
            )
            try? await center.add(request)
            return reminders.count
        }
        for reminder in reminders.prefix(3) {
            let canMarkWatched = reminder.episode.map {
                snapshot.nextEpisodeIdBySubject[reminder.subject.id] == $0.id
            } ?? false
            let base = await buildAiringRequest(
                reminder: reminder,
                date: sampleDate,
                fireAtMillis: clock.nowMillis(),
                canMarkWatched: canMarkWatched,
                session: snapshot.session,
                immediate: true
            )
            let request = UNNotificationRequest(
                identifier: "debug.sample.\(base.identifier)",
                content: base.content,
                trigger: nil
            )
            try? await center.add(request)
        }
        return min(3, reminders.count)
    }

    func postDebugCommunitySample() async -> Int {
        guard let session = try? await tokenStore.session(), session.isAuthenticated else {
            return 0
        }
        let notices: [NoticeBo]
        if let outcome = try? await notificationRepository.getNotifications(limit: 3),
           case .success(let fetched) = outcome {
            notices = fetched
        } else {
            notices = []
        }
        guard !notices.isEmpty else { return 0 }
        let center = UNUserNotificationCenter.current()
        for notice in notices {
            let base = await buildCommunityNoticeRequest(notice: notice, session: session)
            let request = UNNotificationRequest(
                identifier: "debug.sample.\(base.identifier)",
                content: base.content,
                trigger: nil
            )
            try? await center.add(request)
        }
        return notices.count
    }

    func postDebugMessageSample(count: Int = 2) async {
        guard let session = try? await tokenStore.session(), session.isAuthenticated else {
            return
        }
        let base = buildUnreadMessagesRequest(count: count, session: session)
        let request = UNNotificationRequest(
            identifier: "debug.sample.\(base.identifier)",
            content: base.content,
            trigger: nil
        )
        try? await UNUserNotificationCenter.current().add(request)
    }
    #endif
}
