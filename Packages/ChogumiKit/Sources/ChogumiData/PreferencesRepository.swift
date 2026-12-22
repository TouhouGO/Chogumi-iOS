import ChogumiModel
import Foundation
import Synchronization

/// 应用偏好快照（与令牌快照 `ChogumiAuth` 物理隔离，保留系统备份能力）。
/// 不含 NSFW 开关：NSFW 归属账号级隐私设置，见 `NsfwPreferenceRepository`。
public struct AppPreferencesSnapshot: Codable, Sendable, Equatable {
    public var themeMode: ThemeMode
    public var themePreset: ThemePreset
    public var experienceMode: ExperienceMode
    public var showPublicRatings: Bool
    public var showCoverScores: Bool
    public var showFriendMarks: Bool
    public var showDollars: Bool
    public var toWatchLimit: Int
    public var readingTextSize: ReadingTextSize
    public var progressDefaultType: SubjectType?
    public var exploreSearchAll: Bool
    public var showListComments: Bool
    public var coverQuality: CoverQuality
    public var gestureTourShown: Bool
    public var productIntroSeenVersion: Int
    public var notifications: NotificationSettings
    public var autoCheckUpdates: Bool
    public var updateCheckInterval: UpdateCheckInterval
    public var updatePrerelease: Bool
    public var ignoredUpdateVersionCode: Int?
    public var updateCheckedAtMillis: Int64?

    public init(
        themeMode: ThemeMode = .followSystem,
        themePreset: ThemePreset = ThemePreset.default,
        experienceMode: ExperienceMode = .full,
        showPublicRatings: Bool = true,
        showCoverScores: Bool = true,
        showFriendMarks: Bool = true,
        showDollars: Bool = false,
        toWatchLimit: Int = ToWatchLimit.default,
        readingTextSize: ReadingTextSize = ReadingTextSize.default,
        progressDefaultType: SubjectType? = .anime,
        exploreSearchAll: Bool = false,
        showListComments: Bool = true,
        coverQuality: CoverQuality = CoverQuality.default,
        gestureTourShown: Bool = false,
        productIntroSeenVersion: Int = 0,
        notifications: NotificationSettings = NotificationSettings(),
        autoCheckUpdates: Bool = true,
        updateCheckInterval: UpdateCheckInterval = .daily,
        updatePrerelease: Bool = false,
        ignoredUpdateVersionCode: Int? = nil,
        updateCheckedAtMillis: Int64? = nil
    ) {
        self.themeMode = themeMode
        self.themePreset = themePreset
        self.experienceMode = experienceMode
        self.showPublicRatings = showPublicRatings
        self.showCoverScores = showCoverScores
        self.showFriendMarks = showFriendMarks
        self.showDollars = showDollars
        self.toWatchLimit = ToWatchLimit.coerceOr(toWatchLimit)
        self.readingTextSize = readingTextSize
        self.progressDefaultType = progressDefaultType.flatMap { SubjectType.contentDomains.contains($0) ? $0 : nil }
        self.exploreSearchAll = exploreSearchAll
        self.showListComments = showListComments
        self.coverQuality = coverQuality
        self.gestureTourShown = gestureTourShown
        self.productIntroSeenVersion = max(0, productIntroSeenVersion)
        self.notifications = notifications
        self.autoCheckUpdates = autoCheckUpdates
        self.updateCheckInterval = updateCheckInterval
        self.updatePrerelease = updatePrerelease
        self.ignoredUpdateVersionCode = ignoredUpdateVersionCode.flatMap { $0 > 0 ? $0 : nil }
        self.updateCheckedAtMillis = updateCheckedAtMillis
    }

    public var features: AppFeatures {
        appFeatures(
            mode: experienceMode,
            showPublicRatings: showPublicRatings,
            showCoverScores: showCoverScores,
            showFriendMarks: showFriendMarks,
            showDollars: showDollars
        )
    }

    private enum CodingKeys: String, CodingKey {
        case themeMode
        case themePreset
        case experienceMode
        case showPublicRatings
        case showCoverScores
        case showFriendMarks
        case showDollars
        case toWatchLimit
        case readingTextSize
        case progressDefaultType
        case exploreSearchAll
        case showListComments
        case coverQuality
        case gestureTourShown
        case productIntroSeenVersion
        case notifications
        case autoCheckUpdates
        case updateCheckInterval
        case updatePrerelease
        case ignoredUpdateVersionCode
        case updateCheckedAtMillis
    }

    /// 容错解码：缺字段或遇到版本降级留下的未知枚举值一律回落默认值，不丢其余偏好。
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.themeMode = (try? container.decodeIfPresent(String.self, forKey: .themeMode))
            .flatMap(ThemeMode.init(rawValue:)) ?? .followSystem
        self.themePreset = (try? container.decodeIfPresent(String.self, forKey: .themePreset))
            .flatMap(ThemePreset.init(rawValue:)) ?? ThemePreset.default
        self.experienceMode = (try? container.decodeIfPresent(String.self, forKey: .experienceMode))
            .flatMap(ExperienceMode.init(rawValue:)) ?? .full
        self.showPublicRatings = (try? container.decodeIfPresent(Bool.self, forKey: .showPublicRatings)) ?? true
        self.showCoverScores = (try? container.decodeIfPresent(Bool.self, forKey: .showCoverScores)) ?? true
        self.showFriendMarks = (try? container.decodeIfPresent(Bool.self, forKey: .showFriendMarks)) ?? true
        self.showDollars = (try? container.decodeIfPresent(Bool.self, forKey: .showDollars)) ?? false
        let rawLimit = try? container.decodeIfPresent(Int.self, forKey: .toWatchLimit)
        self.toWatchLimit = ToWatchLimit.coerceOr(rawLimit)
        self.readingTextSize = (try? container.decodeIfPresent(String.self, forKey: .readingTextSize))
            .flatMap(ReadingTextSize.init(rawValue:)) ?? ReadingTextSize.default
        if !container.contains(.progressDefaultType) {
            self.progressDefaultType = .anime
        } else if (try? container.decodeNil(forKey: .progressDefaultType)) == true {
            self.progressDefaultType = nil
        } else if let rawInt = try? container.decode(Int.self, forKey: .progressDefaultType),
                  let parsed = SubjectType.from(rawInt),
                  SubjectType.contentDomains.contains(parsed) {
            self.progressDefaultType = parsed
        } else if let rawString = try? container.decode(String.self, forKey: .progressDefaultType),
                  let parsed = SubjectType.contentDomains.first(where: {
                      $0.presetKeyName.caseInsensitiveCompare(rawString) == .orderedSame
                  }) {
            self.progressDefaultType = parsed
        } else {
            self.progressDefaultType = .anime
        }
        self.exploreSearchAll = (try? container.decodeIfPresent(Bool.self, forKey: .exploreSearchAll)) ?? false
        self.showListComments = (try? container.decodeIfPresent(Bool.self, forKey: .showListComments)) ?? true
        self.coverQuality = (try? container.decodeIfPresent(String.self, forKey: .coverQuality))
            .flatMap(CoverQuality.init(rawValue:)) ?? CoverQuality.default
        self.gestureTourShown = (try? container.decodeIfPresent(Bool.self, forKey: .gestureTourShown)) ?? false
        let rawIntroVersion = (try? container.decodeIfPresent(Int.self, forKey: .productIntroSeenVersion)) ?? 0
        self.productIntroSeenVersion = max(0, rawIntroVersion)
        self.notifications = (try? container.decodeIfPresent(NotificationSettings.self, forKey: .notifications))
            ?? NotificationSettings()
        self.autoCheckUpdates = (try? container.decodeIfPresent(Bool.self, forKey: .autoCheckUpdates)) ?? true
        self.updateCheckInterval = (try? container.decodeIfPresent(String.self, forKey: .updateCheckInterval))
            .flatMap(UpdateCheckInterval.init(rawValue:)) ?? .daily
        self.updatePrerelease = (try? container.decodeIfPresent(Bool.self, forKey: .updatePrerelease)) ?? false
        let rawIgnored = try? container.decodeIfPresent(Int.self, forKey: .ignoredUpdateVersionCode)
        self.ignoredUpdateVersionCode = rawIgnored.flatMap { $0 > 0 ? $0 : nil }
        self.updateCheckedAtMillis = try? container.decodeIfPresent(Int64.self, forKey: .updateCheckedAtMillis)
    }

    /// 显式序列化：当 `progressDefaultType == nil`（用户主动选择「全部作品」）时写入 JSON `null`，
    /// 与未设置该键（缺省回落默认 `.anime`）严格区分，确保「全部作品」跨重启持久生效。
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(themeMode, forKey: .themeMode)
        try container.encode(themePreset, forKey: .themePreset)
        try container.encode(experienceMode, forKey: .experienceMode)
        try container.encode(showPublicRatings, forKey: .showPublicRatings)
        try container.encode(showCoverScores, forKey: .showCoverScores)
        try container.encode(showFriendMarks, forKey: .showFriendMarks)
        try container.encode(showDollars, forKey: .showDollars)
        try container.encode(toWatchLimit, forKey: .toWatchLimit)
        try container.encode(readingTextSize, forKey: .readingTextSize)
        if let progressDefaultType, SubjectType.contentDomains.contains(progressDefaultType) {
            try container.encode(progressDefaultType, forKey: .progressDefaultType)
        } else {
            try container.encodeNil(forKey: .progressDefaultType)
        }
        try container.encode(exploreSearchAll, forKey: .exploreSearchAll)
        try container.encode(showListComments, forKey: .showListComments)
        try container.encode(coverQuality, forKey: .coverQuality)
        try container.encode(gestureTourShown, forKey: .gestureTourShown)
        try container.encode(productIntroSeenVersion, forKey: .productIntroSeenVersion)
        try container.encode(notifications, forKey: .notifications)
        try container.encode(autoCheckUpdates, forKey: .autoCheckUpdates)
        try container.encode(updateCheckInterval, forKey: .updateCheckInterval)
        try container.encode(updatePrerelease, forKey: .updatePrerelease)
        try container.encodeIfPresent(ignoredUpdateVersionCode, forKey: .ignoredUpdateVersionCode)
        try container.encodeIfPresent(updateCheckedAtMillis, forKey: .updateCheckedAtMillis)
    }
}

public protocol PreferencesStorageBackend: Sendable {
    func load() throws -> AppPreferencesSnapshot?
    func save(_ snapshot: AppPreferencesSnapshot) throws
}

/// 独立 JSON 文件偏好后端（存于 `Application Support/ChogumiPreferences/`，保留云备份能力）。
public struct FilePreferencesStorageBackend: PreferencesStorageBackend {
    private let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public static func defaultFileURL() throws -> URL {
        let baseDir = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        return baseDir
            .appending(path: "ChogumiPreferences", directoryHint: .isDirectory)
            .appending(path: "chogumi_preferences.json")
    }

    public func load() throws -> AppPreferencesSnapshot? {
        guard FileManager.default.fileExists(atPath: fileURL.path(percentEncoded: false)) else {
            return nil
        }
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch {
            throw Failure.storage
        }
        return (try? JSONDecoder().decode(AppPreferencesSnapshot.self, from: data)) ?? AppPreferencesSnapshot()
    }

    public func save(_ snapshot: AppPreferencesSnapshot) throws {
        do {
            let parent = fileURL.deletingLastPathComponent()
            if !FileManager.default.fileExists(atPath: parent.path(percentEncoded: false)) {
                try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
            }
            let data = try JSONEncoder().encode(snapshot)
            try data.write(to: fileURL, options: [.atomic])
        } catch {
            throw Failure.storage
        }
    }
}

public final class InMemoryPreferencesStorageBackend: PreferencesStorageBackend {
    private struct State: Sendable {
        var snapshot: AppPreferencesSnapshot?
        var loadError: (any Error)?
        var saveError: (any Error)?
    }

    private let state: Mutex<State>

    public init(initial: AppPreferencesSnapshot? = nil) {
        self.state = Mutex(State(snapshot: initial, loadError: nil, saveError: nil))
    }

    public func setErrors(loadError: (any Error)? = nil, saveError: (any Error)? = nil) {
        state.withLock {
            $0.loadError = loadError
            $0.saveError = saveError
        }
    }

    public func load() throws -> AppPreferencesSnapshot? {
        try state.withLock {
            if let error = $0.loadError { throw error }
            return $0.snapshot
        }
    }

    public func save(_ snapshot: AppPreferencesSnapshot) throws {
        try state.withLock {
            if let error = $0.saveError { throw error }
            $0.snapshot = snapshot
        }
    }
}

/// 应用偏好设置仓库（全应用唯一功能可见性流与偏好读写入口，同时实现 `CommunityFeatureGate`）。
public final class PreferencesRepository: CommunityFeatureGate, Sendable {
    private actor Store {
        private let backend: any PreferencesStorageBackend
        private var cached: AppPreferencesSnapshot?
        private var snapshotSubscribers: [UUID: AsyncStream<AppPreferencesSnapshot>.Continuation] = [:]
        private var featureSubscribers: [UUID: AsyncStream<AppFeatures>.Continuation] = [:]

        init(backend: any PreferencesStorageBackend) {
            self.backend = backend
        }

        func currentSnapshot() throws -> AppPreferencesSnapshot {
            if let cached {
                return cached
            }
            let loaded = try backend.load() ?? AppPreferencesSnapshot()
            cached = loaded
            return loaded
        }

        func currentSnapshotOrDefault() -> AppPreferencesSnapshot {
            (try? currentSnapshot()) ?? AppPreferencesSnapshot()
        }

        func update(_ mutate: (inout AppPreferencesSnapshot) throws -> Void) throws -> AppPreferencesSnapshot {
            let current = try currentSnapshot()
            var next = current
            try mutate(&next)
            guard next != current else { return current }
            try backend.save(next)
            cached = next
            for continuation in snapshotSubscribers.values {
                continuation.yield(next)
            }
            if next.features != current.features {
                for continuation in featureSubscribers.values {
                    continuation.yield(next.features)
                }
            }
            return next
        }

        func addSnapshotSubscriber(
            id: UUID,
            continuation: AsyncStream<AppPreferencesSnapshot>.Continuation
        ) {
            snapshotSubscribers[id] = continuation
            continuation.yield(currentSnapshotOrDefault())
        }

        func removeSnapshotSubscriber(id: UUID) {
            snapshotSubscribers.removeValue(forKey: id)
        }

        func addFeatureSubscriber(
            id: UUID,
            continuation: AsyncStream<AppFeatures>.Continuation
        ) {
            featureSubscribers[id] = continuation
            continuation.yield(currentSnapshotOrDefault().features)
        }

        func removeFeatureSubscriber(id: UUID) {
            featureSubscribers.removeValue(forKey: id)
        }
    }

    private let store: Store

    public init(backend: any PreferencesStorageBackend = InMemoryPreferencesStorageBackend()) {
        self.store = Store(backend: backend)
    }

    public func snapshot() async throws -> AppPreferencesSnapshot {
        try await store.currentSnapshot()
    }

    public func appFeatures() async -> AppFeatures {
        await store.currentSnapshotOrDefault().features
    }

    public func isCommunityEnabled() async -> Bool {
        await appFeatures().community
    }

    public func communityEnabledChanges() -> AsyncStream<Bool> {
        let featuresStream = observeAppFeatures()
        return AsyncStream { continuation in
            let task = Task {
                var lastValue: Bool?
                for await features in featuresStream {
                    if lastValue != features.community {
                        lastValue = features.community
                        continuation.yield(features.community)
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    public func observeSnapshot() -> AsyncStream<AppPreferencesSnapshot> {
        AsyncStream { continuation in
            let id = UUID()
            let task = Task {
                await self.store.addSnapshotSubscriber(id: id, continuation: continuation)
            }
            continuation.onTermination = { _ in
                task.cancel()
                Task { await self.store.removeSnapshotSubscriber(id: id) }
            }
        }
    }

    public func observeAppFeatures() -> AsyncStream<AppFeatures> {
        AsyncStream { continuation in
            let id = UUID()
            let task = Task {
                await self.store.addFeatureSubscriber(id: id, continuation: continuation)
            }
            continuation.onTermination = { _ in
                task.cancel()
                Task { await self.store.removeFeatureSubscriber(id: id) }
            }
        }
    }

    public func setThemeMode(_ value: ThemeMode) async throws {
        _ = try await store.update { $0.themeMode = value }
    }

    public func setThemePreset(_ value: ThemePreset) async throws {
        _ = try await store.update { $0.themePreset = value }
    }

    public func setExperienceMode(_ value: ExperienceMode) async throws {
        _ = try await store.update { $0.experienceMode = value }
    }

    public func setShowPublicRatings(_ value: Bool) async throws {
        _ = try await store.update { $0.showPublicRatings = value }
    }

    public func setShowCoverScores(_ value: Bool) async throws {
        _ = try await store.update { $0.showCoverScores = value }
    }

    public func setShowFriendMarks(_ value: Bool) async throws {
        _ = try await store.update { $0.showFriendMarks = value }
    }

    public func setShowDollars(_ value: Bool) async throws {
        _ = try await store.update { $0.showDollars = value }
    }

    public func setToWatchLimit(_ value: Int) async throws {
        guard ToWatchLimit.options.contains(value) else {
            throw Failure.badResponse
        }
        _ = try await store.update { $0.toWatchLimit = value }
    }

    public func setReadingTextSize(_ value: ReadingTextSize) async throws {
        _ = try await store.update { $0.readingTextSize = value }
    }

    public func setProgressDefaultType(_ value: SubjectType?) async throws {
        if let value, !SubjectType.contentDomains.contains(value) {
            throw Failure.badResponse
        }
        _ = try await store.update { $0.progressDefaultType = value }
    }

    public func setExploreSearchAll(_ value: Bool) async throws {
        _ = try await store.update { $0.exploreSearchAll = value }
    }

    public func setShowListComments(_ value: Bool) async throws {
        _ = try await store.update { $0.showListComments = value }
    }

    public func setCoverQuality(_ value: CoverQuality) async throws {
        _ = try await store.update { $0.coverQuality = value }
    }

    public func setGestureTourShown(_ value: Bool = true) async throws {
        _ = try await store.update { $0.gestureTourShown = value }
    }

    public func setProductIntroSeenVersion(_ value: Int) async throws {
        let normalized = max(0, value)
        _ = try await store.update { $0.productIntroSeenVersion = normalized }
    }

    public func setCommunityNotifications(_ value: Bool) async throws {
        _ = try await store.update { $0.notifications.community = value }
    }

    public func setCommunityCheckInterval(_ value: CommunityCheckInterval) async throws {
        _ = try await store.update { $0.notifications.interval = value }
    }

    public func setAiringNotifications(_ value: Bool) async throws {
        _ = try await store.update { $0.notifications.airing = value }
    }

    public func setAiringReminderMode(_ value: AiringReminderMode) async throws {
        _ = try await store.update { $0.notifications.airingMode = value }
    }

    public func setAiringDailyMinute(_ value: Int) async throws {
        let clamped = NotificationSettings.dailyMinuteOf(value)
        _ = try await store.update { $0.notifications.dailyMinute = clamped }
    }

    public func setAutoCheckUpdates(_ value: Bool) async throws {
        _ = try await store.update { $0.autoCheckUpdates = value }
    }

    public func setUpdateCheckInterval(_ value: UpdateCheckInterval) async throws {
        _ = try await store.update { $0.updateCheckInterval = value }
    }

    public func setUpdatePrerelease(_ value: Bool) async throws {
        _ = try await store.update { $0.updatePrerelease = value }
    }

    public func setIgnoredUpdateVersionCode(_ value: Int?) async throws {
        let normalized = value.flatMap { $0 > 0 ? $0 : nil }
        _ = try await store.update { $0.ignoredUpdateVersionCode = normalized }
    }

    public func setUpdateCheckedAtMillis(_ value: Int64?) async throws {
        _ = try await store.update { $0.updateCheckedAtMillis = value }
    }
}

/// 主线程同步乐观偏好变更协调器：
/// - 在 `Binding.set` 当前同步调用栈内即时产出乐观 `AppPreferencesSnapshot`，避免 `UISegmentedControl` / `UISwitch`
///   因 `get` 仍返回旧值而在松手帧被 SwiftUI 打回旧索引并引发 `_UILiquidLensView` 折射鬼影与卡顿；
/// - 将异步落盘请求在主线程按严格 FIFO 队列串行排入 `PreferencesRepository`，在途期间屏蔽旧的观察流快照回写，
///   落盘失败且无更新写入排队时自动回滚至真实持久化快照并回调错误提示。
@MainActor
public final class PreferencesMutationCoordinator {
    private struct QueuedWrite {
        let generation: UInt64
        let persist: @Sendable (PreferencesRepository) async throws -> Void
        let retry: @MainActor () -> Void
    }

    private let repository: PreferencesRepository
    private let onApplySnapshot: @MainActor (AppPreferencesSnapshot) -> Void
    private let onFailure: @MainActor (Failure, @escaping @MainActor () -> Void) -> Void

    private var queuedWrites: [QueuedWrite] = []
    private var drainTask: Task<Void, Never>?
    private var isDraining = false
    private var latestGeneration: UInt64 = 0
    private var lastConfirmedSnapshot: AppPreferencesSnapshot

    public init(
        repository: PreferencesRepository,
        initialConfirmedSnapshot: AppPreferencesSnapshot = AppPreferencesSnapshot(),
        onApplySnapshot: @escaping @MainActor (AppPreferencesSnapshot) -> Void,
        onFailure: @escaping @MainActor (Failure, @escaping @MainActor () -> Void) -> Void
    ) {
        self.repository = repository
        self.lastConfirmedSnapshot = initialConfirmedSnapshot
        self.onApplySnapshot = onApplySnapshot
        self.onFailure = onFailure
    }

    /// 是否存在尚未落盘结清的偏好写入（在途期间外部 `observeSnapshot()` 应跳过中间态回写）。
    public var hasPendingMutations: Bool {
        isDraining || !queuedWrites.isEmpty
    }

    /// 记录外部读取确认的持久化快照基线（仅在无在途写入时同步更新回滚基线）。
    public func recordConfirmedSnapshot(_ snapshot: AppPreferencesSnapshot) {
        guard !hasPendingMutations else { return }
        lastConfirmedSnapshot = snapshot
    }

    /// 在当前主线程调用栈内同步应用乐观变更，并将实际持久化操作排入串行 FIFO 队列。
    @discardableResult
    public func submit(
        currentSnapshot: AppPreferencesSnapshot?,
        optimistic: (inout AppPreferencesSnapshot) -> Bool,
        persist: @escaping @Sendable (PreferencesRepository) async throws -> Void,
        retry: @escaping @MainActor () -> Void
    ) -> Bool {
        let base = currentSnapshot ?? lastConfirmedSnapshot
        var next = base
        guard optimistic(&next), next != base else {
            return false
        }

        latestGeneration &+= 1
        let generation = latestGeneration
        queuedWrites.append(
            QueuedWrite(
                generation: generation,
                persist: persist,
                retry: retry
            )
        )
        onApplySnapshot(next)
        ensureDrainLoopRunning()
        return true
    }

    /// 供异步调用方或单元测试等待当前已排队的全部偏好写入落盘结清。
    public func flush() async {
        while let task = drainTask {
            await task.value
        }
    }

    public func cancel() {
        queuedWrites.removeAll()
        drainTask?.cancel()
        drainTask = nil
        isDraining = false
    }

    @discardableResult
    public func selectShowListComments(
        _ value: Bool,
        currentSnapshot: AppPreferencesSnapshot?
    ) -> Bool {
        submit(
            currentSnapshot: currentSnapshot,
            optimistic: { snapshot in
                guard snapshot.showListComments != value else { return false }
                snapshot.showListComments = value
                return true
            },
            persist: { try await $0.setShowListComments(value) },
            retry: { [weak self] in
                _ = self?.selectShowListComments(value, currentSnapshot: nil)
            }
        )
    }

    @discardableResult
    public func selectAutoCheckUpdates(
        _ value: Bool,
        currentSnapshot: AppPreferencesSnapshot?
    ) -> Bool {
        submit(
            currentSnapshot: currentSnapshot,
            optimistic: { snapshot in
                guard snapshot.autoCheckUpdates != value else { return false }
                snapshot.autoCheckUpdates = value
                return true
            },
            persist: { try await $0.setAutoCheckUpdates(value) },
            retry: { [weak self] in
                _ = self?.selectAutoCheckUpdates(value, currentSnapshot: nil)
            }
        )
    }

    @discardableResult
    public func selectUpdateCheckInterval(
        _ value: UpdateCheckInterval,
        currentSnapshot: AppPreferencesSnapshot?
    ) -> Bool {
        submit(
            currentSnapshot: currentSnapshot,
            optimistic: { snapshot in
                guard snapshot.updateCheckInterval != value else { return false }
                snapshot.updateCheckInterval = value
                return true
            },
            persist: { try await $0.setUpdateCheckInterval(value) },
            retry: { [weak self] in
                _ = self?.selectUpdateCheckInterval(value, currentSnapshot: nil)
            }
        )
    }

    @discardableResult
    public func selectUpdatePrerelease(
        _ value: Bool,
        currentSnapshot: AppPreferencesSnapshot?
    ) -> Bool {
        submit(
            currentSnapshot: currentSnapshot,
            optimistic: { snapshot in
                guard snapshot.updatePrerelease != value else { return false }
                snapshot.updatePrerelease = value
                return true
            },
            persist: { try await $0.setUpdatePrerelease(value) },
            retry: { [weak self] in
                _ = self?.selectUpdatePrerelease(value, currentSnapshot: nil)
            }
        )
    }

    @discardableResult
    public func selectIgnoredUpdateVersionCode(
        _ value: Int?,
        currentSnapshot: AppPreferencesSnapshot?
    ) -> Bool {
        let normalized = value.flatMap { $0 > 0 ? $0 : nil }
        return submit(
            currentSnapshot: currentSnapshot,
            optimistic: { snapshot in
                guard snapshot.ignoredUpdateVersionCode != normalized else { return false }
                snapshot.ignoredUpdateVersionCode = normalized
                return true
            },
            persist: { try await $0.setIgnoredUpdateVersionCode(normalized) },
            retry: { [weak self] in
                _ = self?.selectIgnoredUpdateVersionCode(normalized, currentSnapshot: nil)
            }
        )
    }

    @discardableResult
    public func selectProductIntroSeenVersion(
        _ value: Int,
        currentSnapshot: AppPreferencesSnapshot?
    ) -> Bool {
        let normalized = max(0, value)
        return submit(
            currentSnapshot: currentSnapshot,
            optimistic: { snapshot in
                guard snapshot.productIntroSeenVersion != normalized else { return false }
                snapshot.productIntroSeenVersion = normalized
                return true
            },
            persist: { try await $0.setProductIntroSeenVersion(normalized) },
            retry: { [weak self] in
                _ = self?.selectProductIntroSeenVersion(normalized, currentSnapshot: nil)
            }
        )
    }

    private func ensureDrainLoopRunning() {
        guard drainTask == nil else { return }
        isDraining = true
        drainTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.runDrainLoop()
        }
    }

    private func runDrainLoop() async {
        while !Task.isCancelled, !queuedWrites.isEmpty {
            let item = queuedWrites.removeFirst()
            do {
                try await item.persist(repository)
                let persisted = try await repository.snapshot()
                lastConfirmedSnapshot = persisted
                if queuedWrites.isEmpty, item.generation == latestGeneration {
                    onApplySnapshot(persisted)
                }
            } catch {
                guard !Task.isCancelled else { break }
                let failure: Failure
                if let known = error as? Failure {
                    failure = known
                } else if error is CancellationError {
                    break
                } else {
                    failure = .storage
                }
                if queuedWrites.isEmpty, item.generation == latestGeneration {
                    let restored = (try? await repository.snapshot()) ?? lastConfirmedSnapshot
                    lastConfirmedSnapshot = restored
                    onApplySnapshot(restored)
                }
                onFailure(failure, item.retry)
            }
        }
        isDraining = false
        drainTask = nil
        if !Task.isCancelled, !queuedWrites.isEmpty {
            ensureDrainLoopRunning()
        }
    }
}
