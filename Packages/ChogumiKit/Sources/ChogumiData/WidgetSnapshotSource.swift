import ChogumiModel
import CryptoKit
import Foundation

/// 小组件封面缩略图文件名生成器：将 `subjectId` 与归一化封面 URL 的 SHA-256 前缀共同编入文件名，
/// 确保作品更换封面时自动失效旧缩略图、触发快照语义变更并由孤立文件清理回收旧图。
public enum WidgetCoverThumbnailKey {
    public static func fileName(subjectId: Int, sourceURL: String) -> String {
        fileName(subjectId: subjectId, sourceURL: sourceURL, variant: "thumb")
    }

    public static func posterFileName(subjectId: Int, sourceURL: String) -> String {
        fileName(subjectId: subjectId, sourceURL: sourceURL, variant: "poster")
    }

    private static func fileName(subjectId: Int, sourceURL: String, variant: String) -> String {
        let normalized = sourceURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let digest = SHA256.hash(data: Data(normalized.utf8))
        let hexPrefix = digest.prefix(8).map { String(format: "%02x", $0) }.joined()
        return "\(String(subjectId))-\(hexPrefix)-\(variant).jpg"
    }
}

/// 按 `(userId, generation)` 严格隔离的小组件在途勾选与失败态存储（杜绝跨账号或退出重登后状态串写）。
public struct WidgetAccountOverlayStore: Sendable {
    private var pendingCountsByAccount: [WidgetSnapshotAccount: [WidgetPendingEpisode: Int]] = [:]
    private var failuresByAccount: [WidgetSnapshotAccount: [Int: WidgetWriteFailure]] = [:]
    private var activeAccount: WidgetSnapshotAccount?
    private var hydratedPersistedFailures = false

    public init() {}

    public var currentAccount: WidgetSnapshotAccount? {
        activeAccount
    }

    public mutating func beginPending(
        _ episode: WidgetPendingEpisode,
        for account: WidgetSnapshotAccount
    ) {
        guard account.isSignedIn else { return }
        pendingCountsByAccount[account, default: [:]][episode, default: 0] += 1
        failuresByAccount[account]?.removeValue(forKey: episode.subjectId)
    }

    public mutating func endPending(
        _ episode: WidgetPendingEpisode,
        for account: WidgetSnapshotAccount
    ) {
        guard var counts = pendingCountsByAccount[account] else { return }
        if let remaining = counts[episode], remaining > 1 {
            counts[episode] = remaining - 1
            pendingCountsByAccount[account] = counts
        } else {
            counts.removeValue(forKey: episode)
            if counts.isEmpty {
                pendingCountsByAccount.removeValue(forKey: account)
            } else {
                pendingCountsByAccount[account] = counts
            }
        }
    }

    public mutating func recordFailure(
        _ failure: WidgetWriteFailure,
        for account: WidgetSnapshotAccount
    ) {
        guard account.isSignedIn else { return }
        if let activeAccount, activeAccount != account {
            return
        }
        failuresByAccount[account, default: [:]][failure.subjectId] = failure
    }

    public mutating func clearFailure(
        subjectId: Int,
        for account: WidgetSnapshotAccount
    ) {
        failuresByAccount[account]?.removeValue(forKey: subjectId)
        if failuresByAccount[account]?.isEmpty == true {
            failuresByAccount.removeValue(forKey: account)
        }
    }

    public func pendingEpisodes(for account: WidgetSnapshotAccount) -> Set<WidgetPendingEpisode> {
        guard let counts = pendingCountsByAccount[account] else { return [] }
        return Set(counts.keys)
    }

    public func pendingSubjectIds(for account: WidgetSnapshotAccount) -> Set<Int> {
        guard let counts = pendingCountsByAccount[account] else { return [] }
        return Set(counts.keys.map(\.subjectId))
    }

    public func failures(for account: WidgetSnapshotAccount) -> [WidgetWriteFailure] {
        guard let map = failuresByAccount[account] else { return [] }
        return Array(map.values)
    }

    /// 重建快照时同步当前账号并按需从同账号磁盘快照恢复既有失败表，同时清理其他旧账号的残余失败记录。
    public mutating func syncActiveAccount(
        _ account: WidgetSnapshotAccount,
        persistedSnapshot: WidgetSnapshot?
    ) {
        if activeAccount != account {
            activeAccount = account
            failuresByAccount = failuresByAccount.filter { $0.key == account }
            hydratedPersistedFailures = false
        }
        if !hydratedPersistedFailures {
            hydratedPersistedFailures = true
            if let persistedSnapshot, persistedSnapshot.account == account {
                for failure in persistedSnapshot.failures where failuresByAccount[account]?[failure.subjectId] == nil {
                    failuresByAccount[account, default: [:]][failure.subjectId] = failure
                }
            }
        }
    }

    /// 用快照构建器裁剪后的有效失败集合回写当前账号失败表。
    public mutating func replaceFailures(
        _ failures: [WidgetWriteFailure],
        for account: WidgetSnapshotAccount
    ) {
        if failures.isEmpty {
            failuresByAccount.removeValue(forKey: account)
        } else {
            failuresByAccount[account] = Dictionary(
                uniqueKeysWithValues: failures.map { ($0.subjectId, $0) }
            )
        }
    }
}

/// 登录页展示与重认证自动收起状态机：
/// - 普通登录请求在任意 `.authenticated` 到达时自动关闭；
/// - 由 `chogumi://login` 等显式重认证入口发起的登录请求允许在已登录态打开，并锁定发起时的会话 `generation`，
///   仅当新的已登录会话 `generation` 推进后才自动关闭，避免冷启动会话恢复或密码错误回写误关登录页。
public struct LoginPresentationState: Sendable, Equatable {
    public private(set) var isPresented = false
    public private(set) var allowsAuthenticatedPresentation = false
    private var hasObservedTokenSession = false
    private var latestTokenSession: AccountSession?
    private var reauthBaselineGeneration: Int64?

    public init() {}

    public mutating func request(allowWhenAuthenticated: Bool) {
        let wasPresented = isPresented
        isPresented = true
        if allowWhenAuthenticated {
            if !wasPresented || !allowsAuthenticatedPresentation {
                allowsAuthenticatedPresentation = true
                if hasObservedTokenSession, let latestTokenSession, latestTokenSession.isAuthenticated {
                    reauthBaselineGeneration = latestTokenSession.generation
                } else {
                    reauthBaselineGeneration = nil
                }
            }
        } else if !wasPresented {
            allowsAuthenticatedPresentation = false
            reauthBaselineGeneration = nil
        }
    }

    public mutating func dismiss() {
        isPresented = false
        allowsAuthenticatedPresentation = false
        reauthBaselineGeneration = nil
    }

    public mutating func applyTokenSession(_ session: AccountSession) {
        let isInitialObservation = !hasObservedTokenSession
        hasObservedTokenSession = true
        latestTokenSession = session

        guard isPresented else { return }
        if allowsAuthenticatedPresentation {
            if isInitialObservation {
                if session.isAuthenticated {
                    reauthBaselineGeneration = session.generation
                }
                return
            }
            if session.isAuthenticated, session.generation != reauthBaselineGeneration {
                dismiss()
            }
        } else if session.isAuthenticated {
            dismiss()
        }
    }

    public mutating func applySessionState(_ state: SessionState) {
        if case .authenticated = state, isPresented, !allowsAuthenticatedPresentation {
            dismiss()
        }
    }
}

/// 小组件本地只读数据源产出的单一会话快照（整帧绑定同一 `AccountSession`，杜绝换号拼凑）。
public struct WidgetLocalDataSnapshot: Sendable {
    public let session: AccountSession
    public let allowNsfw: Bool
    public let themePreset: ThemePreset
    public let homeItems: [HomeProgressItemBo]
    public let collections: [UserCollectionBo]
    public let cachedEpisodesBySubject: [Int: [EpisodeBo]]
    public let watchStates: [Int: [Int: EpisodeStatus]]
    public let latestWatchedAt: [Int: Int64]
    public let watchedTodayCount: Int?
    public let calendar: [Int: [CalendarItemBo]]
    public let broadcastStarts: [Int: Int64]
    public let coverURLBySubject: [Int: String]

    public init(
        session: AccountSession,
        allowNsfw: Bool,
        themePreset: ThemePreset,
        homeItems: [HomeProgressItemBo],
        collections: [UserCollectionBo],
        cachedEpisodesBySubject: [Int: [EpisodeBo]],
        watchStates: [Int: [Int: EpisodeStatus]],
        latestWatchedAt: [Int: Int64],
        watchedTodayCount: Int?,
        calendar: [Int: [CalendarItemBo]],
        broadcastStarts: [Int: Int64],
        coverURLBySubject: [Int: String]
    ) {
        self.session = session
        self.allowNsfw = allowNsfw
        self.themePreset = themePreset
        self.homeItems = homeItems
        self.collections = collections
        self.cachedEpisodesBySubject = cachedEpisodesBySubject
        self.watchStates = watchStates
        self.latestWatchedAt = latestWatchedAt
        self.watchedTodayCount = watchedTodayCount
        self.calendar = calendar
        self.broadcastStarts = broadcastStarts
        self.coverURLBySubject = coverURLBySubject
    }
}

/// 小组件统一本地只读数据源：
/// - 全部读取全程零网络，起点读取一次 `AccountSession`，终点再次 `requireCurrent(session)` 校验，途中换号即抛 `.sessionChanged`；
/// - 与「今日」页共用全五类 `.doing` 收藏、本地最新章节合并及逐集状态真源，确保「待看」顺序 100% 对齐；
/// - 未登录时仍可读取公开放送表与时刻表，支撑「放送」小组件在游客态正常展示。
public final class WidgetSnapshotSource: Sendable {
    private let database: CacheDatabase
    private let homeRepository: HomeRepository
    private let collectionStore: CollectionStore
    private let calendarRepository: CalendarRepository
    private let airingTimeRepository: AiringTimeRepository
    private let preferencesRepository: PreferencesRepository
    private let nsfwControl: any NsfwControlling
    private let tokenStore: TokenStore

    public init(
        database: CacheDatabase,
        homeRepository: HomeRepository,
        collectionStore: CollectionStore,
        calendarRepository: CalendarRepository,
        airingTimeRepository: AiringTimeRepository,
        preferencesRepository: PreferencesRepository,
        nsfwControl: any NsfwControlling,
        tokenStore: TokenStore
    ) {
        self.database = database
        self.homeRepository = homeRepository
        self.collectionStore = collectionStore
        self.calendarRepository = calendarRepository
        self.airingTimeRepository = airingTimeRepository
        self.preferencesRepository = preferencesRepository
        self.nsfwControl = nsfwControl
        self.tokenStore = tokenStore
    }

    public func loadLocalData(nowMillis: Int64) async throws -> WidgetLocalDataSnapshot {
        let session = try await tokenStore.session()
        let themePreset = (try? await preferencesRepository.snapshot())?.themePreset ?? .default
        let allowNsfw = await nsfwControl.showNsfw(for: session)
        let calendar = try await calendarRepository.cachedCalendar(expectedSession: session)
        let broadcastStarts: [Int: Int64]
        switch try await airingTimeRepository.cachedBroadcastStarts() {
        case .success(let map):
            broadcastStarts = map
        case .failed(let failure):
            throw failure
        }

        guard session.isAuthenticated, let accountId = session.userId else {
            try await tokenStore.requireCurrent(session)
            return WidgetLocalDataSnapshot(
                session: session,
                allowNsfw: allowNsfw,
                themePreset: themePreset,
                homeItems: [],
                collections: [],
                cachedEpisodesBySubject: [:],
                watchStates: [:],
                latestWatchedAt: [:],
                watchedTodayCount: nil,
                calendar: calendar,
                broadcastStarts: broadcastStarts,
                coverURLBySubject: [:]
            )
        }

        let homeItems = try await homeRepository.cachedHomeProgress(expectedSession: session)

        var collections: [UserCollectionBo] = []
        for subjectType in SubjectType.contentDomains {
            let partition = try await collectionStore.cachedUserCollections(
                subjectType: subjectType,
                type: .doing,
                expectedSession: session
            )
            collections.append(contentsOf: partition)
        }

        let homeIds = Set(homeItems.map(\.subject.id))
        let doingIds = Set(collections.map(\.subjectId))
        let allTrackedIds = Array(homeIds.union(doingIds))

        var homeEpsBySubject: [Int: [EpisodeBo]] = [:]
        for item in homeItems where homeEpsBySubject[item.subject.id] == nil {
            homeEpsBySubject[item.subject.id] = item.eps
        }
        let homeSnapshotMillis = (try? await database.homeProgressMeta(accountId: accountId)) ?? 0

        var rawEpisodesBySubject: [Int: [EpisodeBo]] = [:]
        if !allTrackedIds.isEmpty {
            let rows = try await database.episodes(subjectIds: allTrackedIds)
            for ep in rows {
                rawEpisodesBySubject[ep.subjectId, default: []].append(ep)
            }
        }

        let homeIdsWithLocalEps = homeIds.filter { !(rawEpisodesBySubject[$0]?.isEmpty ?? true) }
        let fetchedAtBySubject = homeIdsWithLocalEps.isEmpty
            ? [:]
            : ((try? await database.episodesFetchedAt(subjectIds: Array(homeIdsWithLocalEps))) ?? [:])

        var cachedEpisodesBySubject: [Int: [EpisodeBo]] = [:]
        for subjectId in homeIds {
            guard let localEps = rawEpisodesBySubject[subjectId], !localEps.isEmpty else { continue }
            let fetchedAt = fetchedAtBySubject[subjectId] ?? 0
            cachedEpisodesBySubject[subjectId] = HomeRepository.mergeFreshEpisodes(
                localEpisodes: localEps,
                homeEpisodes: homeEpsBySubject[subjectId] ?? [],
                localFetchedAtMillis: fetchedAt,
                homeSnapshotMillis: homeSnapshotMillis
            )
        }
        for subjectId in doingIds where !homeIds.contains(subjectId) {
            if let localEps = rawEpisodesBySubject[subjectId] {
                cachedEpisodesBySubject[subjectId] = localEps
            }
        }

        var watchStates: [Int: [Int: EpisodeStatus]] = [:]
        var latestWatchedAt: [Int: Int64] = [:]
        if !allTrackedIds.isEmpty {
            let watchRows = try await database.episodeWatchStates(
                accountId: accountId,
                subjectIds: allTrackedIds
            )
            for row in watchRows {
                let status = EpisodeStatus.from(row.status) ?? .none
                watchStates[row.subjectId, default: [:]][row.episodeId] = status
                if status == .done, row.updatedAtMillis > (latestWatchedAt[row.subjectId] ?? 0) {
                    latestWatchedAt[row.subjectId] = row.updatedAtMillis
                }
            }
        }

        let todayStartMillis = BangumiSite.businessDate(atMillis: nowMillis).startOfDayMillis
        let watchedTodayCount = try? await database.watchedEpisodeCountSince(
            accountId: accountId,
            sinceMillis: todayStartMillis
        )

        var coverURLBySubject: [Int: String] = [:]
        for item in homeItems {
            if let url = item.subject.imageLarge, !url.isEmpty {
                coverURLBySubject[item.subject.id] = url
            }
        }
        for collection in collections {
            if let url = collection.subject?.imageLarge, !url.isEmpty {
                coverURLBySubject[collection.subjectId] = url
            }
        }

        try await tokenStore.requireCurrent(session)
        return WidgetLocalDataSnapshot(
            session: session,
            allowNsfw: allowNsfw,
            themePreset: themePreset,
            homeItems: homeItems,
            collections: collections,
            cachedEpisodesBySubject: cachedEpisodesBySubject,
            watchStates: watchStates,
            latestWatchedAt: latestWatchedAt,
            watchedTodayCount: watchedTodayCount,
            calendar: calendar,
            broadcastStarts: broadcastStarts,
            coverURLBySubject: coverURLBySubject
        )
    }
}
