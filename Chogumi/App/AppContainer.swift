import ChogumiData
import ChogumiModel
import ChogumiNetRoute
import ChogumiNetwork
import ChogumiUI
import Foundation
import Observation
import SwiftUI
import UIKit

/// 应用级运行时依赖装配容器（`@Observable @MainActor` 单一真源）。
///
/// 所有开放接口、网页会话与图片缓存共用同一个 `NetworkTransportFactory` 产出的传输通道，
/// 所有网页视图共用同一个 `WebSessionBridge`，全工程不触碰 `URLSession.shared`。
@Observable
@MainActor
final class AppContainer {
    /// 全进程共享的唯一运行时容器（供 `ChogumiApp` 与后台无界面启动的交互小组件 `AppIntent` 共用）。
    static let shared = AppContainer()

    // MARK: - 网络与认证外壳

    let netRouteController: NetRouteController
    let networkTransportFactory: any NetworkTransportFactory
    let httpTransport: any HTTPTransport
    let appVersion: String
    let appBuildNumber: String
    let installedVersionCode: Int
    let apiUserAgent: String
    let oauthConfigLoader: OAuthConfigLoader
    let authConfig: AuthConfig
    let webSessionBridge: WebSessionBridge

    // MARK: - 底层网络客户端与接口

    let tokenClient: APIClient
    let authAPI: AuthAPI
    let tokenStore: TokenStore
    let tokenRefresher: DefaultTokenRefresher
    let apiClient: APIClient

    let userAPI: UserAPI
    let privacyAPI: PrivacyAPI
    let timelineAPI: TimelineAPI
    let subjectAPI: SubjectAPI
    let nextAPI: NextAPI
    let collectionAPI: CollectionAPI
    let bangumiDataAPI: BangumiDataAPI
    let communityAPI: CommunityAPI
    let monoAPI: MonoAPI
    let indexAPI: IndexAPI
    let webLoginAPI: WebLoginAPI
    let webSessionAPI: WebSessionAPI
    let webPageAPI: WebPageAPI

    // MARK: - 存储底座与偏好/图片缓存

    let cookieCipher: any CookieCipher
    let cacheDatabase: CacheDatabase
    let progressHolds: LocalProgressHolds
    let preferencesRepository: PreferencesRepository
    let nsfwPreferenceRepository: NsfwPreferenceRepository
    let imageCacheRepository: ImageCacheRepository

    // MARK: - 业务仓库

    let webSessionRepository: WebSessionRepository
    let authRepository: AuthRepository
    let accountMe: AccountMe
    let friendsRepository: FriendsRepository
    let blocklistRepository: BlocklistRepository
    let userRepository: UserRepository
    let timelineRepository: TimelineRepository
    let subjectEpisodesRepository: SubjectEpisodesRepository
    let collectionStore: CollectionStore
    let watchStateStore: WatchStateStore
    let progressOrchestrator: ProgressOrchestrator
    let subjectRepository: SubjectRepository
    let subjectCommunityRepository: SubjectCommunityRepository
    let homeRepository: HomeRepository
    let calendarRepository: CalendarRepository
    let airingTimeRepository: AiringTimeRepository
    let searchRepository: SearchRepository
    let tagCatalogRepository: TagCatalogRepository
    let exploreLayoutRepository: ExploreLayoutRepository
    let groupMuteRepository: GroupMuteRepository
    let draftRepository: DraftRepository
    let groupRepository: GroupRepository
    let communityRepository: CommunityRepository
    let topicRepository: TopicRepository
    let commentRepository: CommentRepository
    let monoRepository: MonoRepository
    let indexRepository: IndexRepository
    let notificationRepository: NotificationRepository
    // 只在页面或发言任务仍持有这次会话时复用，不常驻聊天室记录。
    @ObservationIgnored weak var dollarsRoom: DollarsRoomState?
    let dollarsRepository: DollarsRepository
    var dollarsPresence: DollarsPresence {
        let proxy = netRouteController.activeProxyConfiguration
        return DollarsPresence(configurer: NetworkSessionCustomizer { configuration in
            configuration.proxyConfigurations = proxy.map { [$0] } ?? []
        })
    }
    let pmRepository: PmRepository
    let statsLayoutRepository: StatsLayoutRepository
    let localCareerStatistics: LocalCareerStatistics
    let otherUserCollectionsCache: OtherUserCollectionsCache
    let localCacheJanitor: LocalCacheJanitor

    // MARK: - 跨页操作协调器与浏览器认证桥接

    let collectionMarkCoordinator: CollectionMarkCoordinator
    let epTapCoordinator: EpTapCoordinator
    let webAuthenticationBroker: WebAuthenticationBroker
    let systemNoticeLedger: SystemNoticeLedger
    let airingReminderSource: AiringReminderSource
    let systemNotificationCoordinator: SystemNotificationCoordinator
    let widgetSnapshotSource: WidgetSnapshotSource
    let widgetSnapshotCoordinator: WidgetSnapshotCoordinator
    private(set) var appUpdates: AppUpdates!
    let sourceRepositoryURL: URL?

    // MARK: - ChogumiUI 壳层绑定与单源运行态

    let imageDataProvider: AppImageDataProvider
    let mediaURLResolver: AppMediaURLResolver
    let appTime: AppTime
    let failureNotices: FailureNoticeCenter
    let bbCodeMaskStore: BBCodeMaskRevealStore
    let bbCodeImageAspectCache: BBCodeImageAspectRatioCache
    let imageViewerPresenter: ChogumiImageViewerPresenter
    let appIconCoordinator: AppIconSwitchCoordinator

    // MARK: - 可观察运行态

    private var sessionSnapshot: Load<AccountSession> = .pending
    var sessionState: SessionState { sessionSnapshot.sessionState }
    private(set) var preferencesState: Load<AppPreferencesSnapshot> = .pending
    private(set) var currentUserProfile: Load<UserBo> = .pending
    private(set) var unreadNoticeCount = 0
    private(set) var unreadMessageCount = 0
    private(set) var unreadCount = 0
    private(set) var isStarted = false
    var isLoginPresentationRequested: Bool { loginPresentationState.isPresented }
    var allowsAuthenticatedLoginPresentation: Bool { loginPresentationState.allowsAuthenticatedPresentation }
    private(set) var loginStartsWithProductIntro = false
    private(set) var contentVisibilityGeneration: UInt64 = 0
    var accountSession: AccountSession? { sessionSnapshot.valueOrNil }
    private(set) var nsfwSynchronizer: NsfwPreferenceSynchronizer?
    private(set) var notificationPermissionState: SystemNotificationPermissionState = .notDetermined
    private(set) var backgroundRefreshState: SystemBackgroundRefreshState = .available
    private(set) var pendingNotificationRouteToken: UUID?

    @ObservationIgnored private var pendingNotificationRoutes: [SystemNotificationRouteIntent] = []
    private var loginPresentationState = LoginPresentationState()

    @ObservationIgnored private var startupTask: Task<Void, Never>?
    @ObservationIgnored private var sessionObserverTask: Task<Void, Never>?
    @ObservationIgnored private var nsfwVisibilityObserverTask: Task<Void, Never>?
    @ObservationIgnored private var webViewResetTask: Task<Void, Never>?
    @ObservationIgnored private var preferencesObserverTask: Task<Void, Never>?
    @ObservationIgnored private var unreadNoticeObserverTask: Task<Void, Never>?
    @ObservationIgnored private var unreadMessageObserverTask: Task<Void, Never>?
    @ObservationIgnored private var unreadRefreshTask: Task<Void, Never>?
    @ObservationIgnored private var currentUserProfileTask: Task<Void, Never>?
    @ObservationIgnored private var profileEditsObserverTask: Task<Void, Never>?
    @ObservationIgnored private var markFailuresObserverTask: Task<Void, Never>?
    @ObservationIgnored private var epErrorsObserverTask: Task<Void, Never>?
    @ObservationIgnored private var activeProfileAccount: SignedInAccount?
    @ObservationIgnored private var profileLoadGeneration: UInt64 = 0
    @ObservationIgnored private var unreadRefreshGeneration: UInt64 = 0
    @ObservationIgnored private var isSceneActive = false
    @ObservationIgnored private var pendingForegroundUpdateCheck = false
    @ObservationIgnored private var foregroundUpdateCheckTask: Task<Void, Never>?
    @ObservationIgnored private var preferencesMutationCoordinator: PreferencesMutationCoordinator!
    @ObservationIgnored private var productIntroLaunchGate = ProductIntroLaunchGate()

    var isOAuthConfigured: Bool {
        oauthConfigLoader.isConfigured
    }

    var isAuthenticated: Bool {
        if case .authenticated = sessionState {
            return true
        }
        return false
    }

    /// 持久化偏好已就绪时返回快照；冷启动尚未读盘完成前为 `nil`，绝不以默认值顶替。
    var preferences: AppPreferencesSnapshot? {
        preferencesState.valueOrNil
    }

    var features: AppFeatures? {
        preferences?.features
    }

    /// 读取已持久化的功能可见性快照；冷启动尚未读盘完成时保守回退至零社区、零公共评分、零封面分与零好友标记的专注快照，防止首帧泄露。
    var resolvedFeatures: AppFeatures {
        features ?? appFeatures(
            mode: .focus,
            showPublicRatings: false,
            showCoverScores: false,
            showFriendMarks: false
        )
    }

    var isCommunityEnabled: Bool {
        resolvedFeatures.community
    }

    var preferredColorScheme: ColorScheme? {
        preferences?.themeMode.fixedDark.map { $0 ? .dark : .light }
    }

    /// 当前持久化主题配色对应的浅深双色板（冷启动读盘完成前回退默认钴蓝）。
    var themePalette: ChogumiThemePalette {
        ChogumiThemePalette.preset(preferences?.themePreset ?? .default)
    }

    init(
        bundle: Bundle = .main,
        netRouteController: NetRouteController? = nil,
        networkTransportFactory: (any NetworkTransportFactory)? = nil,
        webViewDataStoreCustomizers: [WebViewDataStoreCustomizer] = []
    ) {
        let infoDictionary = bundle.infoDictionary ?? [:]
        let appVersion = Self.resolveAppVersion(from: infoDictionary)
        let appBuildNumber = Self.resolveAppBuildNumber(from: infoDictionary)
        let installedVersionCode = Self.resolveInstalledVersionCode(from: appBuildNumber)
        let apiUserAgent = NetworkConstants.apiUserAgent(appVersion: appVersion)
        let oauthConfigLoader = OAuthConfigLoader(infoDictionary: infoDictionary)
        let authConfig = oauthConfigLoader.config

        // 先构造并引导设备级网络路由，再构建 HTTP 传输与 WebView 桥接，保证冷启动首条请求即生效。
        let resolvedNetRouteController = netRouteController ?? NetRouteController(
            prober: DefaultNetRouteProber(userAgent: apiUserAgent),
            autoBootstrap: false
        )
        resolvedNetRouteController.bootstrap()

        let resolvedTransportFactory = networkTransportFactory ?? resolvedNetRouteController.transportFactory
        let httpTransport = resolvedTransportFactory.makeTransport()
        let fileDownloadTransport = networkTransportFactory?.makeFileDownloadTransport()
            ?? resolvedNetRouteController.fileDownloadTransport
        self.sourceRepositoryURL = (infoDictionary[ReleaseEndpoints.sourceRepositoryInfoPlistKey] as? String)
            .flatMap { ReleaseEndpoints(repository: $0)?.repositoryURL }
        let releaseAPI = ReleaseEndpoints.fromBundleInfoDictionary(infoDictionary).map { endpoints in
            ReleaseAPI(
                transport: httpTransport,
                downloadTransport: fileDownloadTransport,
                endpoints: endpoints,
                userAgent: apiUserAgent
            )
        }
        let webSessionBridge = WebSessionBridge(
            initialProxyConfiguration: resolvedNetRouteController.activeProxyConfiguration,
            dataStoreCustomizers: webViewDataStoreCustomizers
        )
        resolvedNetRouteController.onProxyConfigurationChanged = { [weak webSessionBridge] configuration in
            webSessionBridge?.updateProxyConfiguration(configuration)
        }

        let tokenBackend = Self.makeTokenStorageBackend()
        let tokenStore = TokenStore(backend: tokenBackend)
        let tokenClient = APIClient.tokenClient(transport: httpTransport, appVersion: appVersion)
        let authAPI = AuthAPI(client: tokenClient, config: authConfig)
        let tokenRefresher = DefaultTokenRefresher(authAPI: authAPI, tokenStore: tokenStore)
        let apiClient = APIClient.sharedAPI(
            transport: httpTransport,
            appVersion: appVersion,
            tokenRefresher: tokenRefresher
        )

        let userAPI = UserAPI(client: apiClient)
        let privacyAPI = PrivacyAPI(client: apiClient)
        let timelineAPI = TimelineAPI(client: apiClient)
        let subjectAPI = SubjectAPI(client: apiClient)
        let nextAPI = NextAPI(client: apiClient)
        let collectionAPI = CollectionAPI(client: apiClient)
        let bangumiDataAPI = BangumiDataAPI(client: apiClient)
        let communityAPI = CommunityAPI(client: apiClient)
        let monoAPI = MonoAPI(client: apiClient)
        let indexAPI = IndexAPI(client: apiClient)
        let webLoginAPI = WebLoginAPI(transport: httpTransport, config: authConfig)
        let webSessionAPI = WebSessionAPI(transport: httpTransport)
        let webPageAPI = WebPageAPI(client: apiClient)

        let cookieCipher = KeychainCookieCipher(
            fallbackKeyURL: Self.makeCookieCipherFallbackKeyURL()
        )
        let cacheDatabase = Self.makeCacheDatabase()
        let progressHolds = LocalProgressHolds()

        let preferencesRepository = PreferencesRepository(
            backend: Self.makePreferencesStorageBackend()
        )
        let webSessionRepository = WebSessionRepository(
            tokenStore: tokenStore,
            cipher: cookieCipher,
            api: webSessionAPI
        )
        if netRouteController == nil {
            resolvedNetRouteController.setDiagnosticAuthReader(
                AppDiagnosticAuthReader(webSessionRepository: webSessionRepository)
            )
        }
        let nsfwPreferenceRepository = NsfwPreferenceRepository(
            backend: Self.makeNsfwPreferenceBackend(),
            privacyAPI: privacyAPI,
            tokenStore: tokenStore,
            webSessions: webSessionRepository
        )
        let imageCacheRepository = ImageCacheRepository(
            transport: httpTransport,
            apiUserAgent: apiUserAgent,
            diskDirectoryURL: try? ImageCacheRepository.defaultDiskDirectoryURL()
        )

        let authRepository = AuthRepository(
            authAPI: authAPI,
            userAPI: UserAPI(client: tokenClient),
            webLoginAPI: webLoginAPI,
            webSessions: webSessionRepository,
            tokenStore: tokenStore
        )
        let accountMe = AccountMe(userAPI: userAPI, tokenStore: tokenStore)
        let friendsRepository = FriendsRepository(
            backend: Self.makeSocialListBackend(filename: "chogumi_friends.json"),
            userAPI: userAPI,
            tokenStore: tokenStore
        )
        let blocklistRepository = BlocklistRepository(
            backend: Self.makeSocialListBackend(filename: "chogumi_blocklist.json"),
            userAPI: userAPI,
            tokenStore: tokenStore,
            webSessions: webSessionRepository
        )
        let userRepository = UserRepository(
            userAPI: userAPI,
            tokenStore: tokenStore,
            database: cacheDatabase,
            webSessions: webSessionRepository,
            friends: friendsRepository,
            blocked: blocklistRepository,
            accountMe: accountMe
        )
        let timelineRepository = TimelineRepository(
            timelineAPI: timelineAPI,
            nextAPI: nextAPI,
            userAPI: userAPI,
            tokenStore: tokenStore,
            webSessions: webSessionRepository,
            blockedUsers: blocklistRepository
        )
        let subjectEpisodesRepository = SubjectEpisodesRepository(
            subjectAPI: subjectAPI,
            database: cacheDatabase,
            tokenStore: tokenStore
        )
        let collectionStore = CollectionStore(
            collectionAPI: collectionAPI,
            subjectAPI: subjectAPI,
            database: cacheDatabase,
            tokenStore: tokenStore,
            holds: progressHolds,
            webSessions: webSessionRepository
        )
        let watchStateStore = WatchStateStore(
            collectionAPI: collectionAPI,
            database: cacheDatabase,
            tokenStore: tokenStore,
            holds: progressHolds
        )
        let progressOrchestrator = ProgressOrchestrator(
            episodesRepository: subjectEpisodesRepository,
            watchStateStore: watchStateStore
        )
        let subjectRepository = SubjectRepository(
            subjectAPI: subjectAPI,
            nextAPI: nextAPI,
            webPageAPI: webPageAPI,
            database: cacheDatabase,
            nsfwFilter: nsfwPreferenceRepository,
            tokenStore: tokenStore
        )
        let subjectCommunityRepository = SubjectCommunityRepository(
            nextAPI: nextAPI,
            tokenStore: tokenStore
        )
        let homeRepository = HomeRepository(
            nextAPI: nextAPI,
            database: cacheDatabase,
            tokenStore: tokenStore,
            watchStateStore: watchStateStore,
            holds: progressHolds
        )
        let calendarRepository = CalendarRepository(
            nextAPI: nextAPI,
            database: cacheDatabase,
            nsfwControl: nsfwPreferenceRepository,
            tokenStore: tokenStore,
            collectionStore: collectionStore
        )
        let airingTimeRepository = AiringTimeRepository(
            api: bangumiDataAPI,
            database: cacheDatabase
        )
        let searchRepository = SearchRepository(
            subjectAPI: subjectAPI,
            nextAPI: nextAPI,
            database: cacheDatabase,
            nsfwFilter: nsfwPreferenceRepository,
            tokenStore: tokenStore
        )
        let tagCatalogRepository = TagCatalogRepository(
            nextAPI: nextAPI,
            database: cacheDatabase,
            nsfwFilter: nsfwPreferenceRepository,
            tokenStore: tokenStore
        )
        let exploreLayoutRepository = ExploreLayoutRepository(database: cacheDatabase)
        let groupMuteRepository = GroupMuteRepository(
            database: cacheDatabase,
            tokenStore: tokenStore
        )
        let draftRepository = DraftRepository(
            database: cacheDatabase,
            tokenStore: tokenStore
        )
        let groupRepository = GroupRepository(
            communityAPI: communityAPI,
            tokenStore: tokenStore,
            database: cacheDatabase,
            webSessions: webSessionRepository
        )
        let communityRepository = CommunityRepository(
            communityAPI: communityAPI,
            tokenStore: tokenStore,
            groupRepository: groupRepository
        )
        let topicRepository = TopicRepository(
            nextAPI: nextAPI,
            tokenStore: tokenStore,
            webSessions: webSessionRepository
        )
        let commentRepository = CommentRepository(
            nextAPI: nextAPI,
            tokenStore: tokenStore,
            webSessions: webSessionRepository
        )
        let monoRepository = MonoRepository(
            monoAPI: monoAPI,
            tokenStore: tokenStore,
            nsfwFilter: nsfwPreferenceRepository,
            webSessions: webSessionRepository,
            database: cacheDatabase
        )
        let indexRepository = IndexRepository(
            indexAPI: indexAPI,
            userAPI: userAPI,
            tokenStore: tokenStore,
            webSessions: webSessionRepository
        )
        let notificationRepository = NotificationRepository(
            nextAPI: nextAPI,
            tokenStore: tokenStore,
            webSessions: webSessionRepository,
            featureGate: preferencesRepository
        )
        let pmRepository = PmRepository(
            tokenStore: tokenStore,
            webSessions: webSessionRepository,
            notifications: notificationRepository,
            accountMe: accountMe
        )
        let statsLayoutRepository = StatsLayoutRepository(database: cacheDatabase)
        let localCareerStatistics = LocalCareerStatistics(
            database: cacheDatabase,
            tokenStore: tokenStore,
            subjectRepository: subjectRepository
        )
        let otherUserCollectionsCache = OtherUserCollectionsCache(
            collectionAPI: collectionAPI,
            database: cacheDatabase,
            tokenStore: tokenStore
        )
        let localCacheJanitor = LocalCacheJanitor(
            database: cacheDatabase,
            tokenStore: tokenStore
        )

        let collectionMarkCoordinator = CollectionMarkCoordinator(
            collectionStore: collectionStore,
            tokenStore: tokenStore,
            progressOrchestrator: progressOrchestrator
        )
        let epTapCoordinator = EpTapCoordinator(
            progressOrchestrator: progressOrchestrator,
            collectionStore: collectionStore,
            watchStateStore: watchStateStore,
            progressHolds: progressHolds,
            tokenStore: tokenStore
        )
        let webAuthenticationBroker = WebAuthenticationBroker(
            authRepository: authRepository,
            authConfig: authConfig
        )
        let systemNoticeLedger = SystemNoticeLedger(
            backend: Self.makeSystemNoticeLedgerBackend()
        )
        let airingReminderSource = AiringReminderSource(
            calendarRepository: calendarRepository,
            airingTimeRepository: airingTimeRepository,
            homeRepository: homeRepository,
            collectionStore: collectionStore,
            watchStateStore: watchStateStore,
            subjectEpisodesRepository: subjectEpisodesRepository,
            nsfwControl: nsfwPreferenceRepository,
            tokenStore: tokenStore
        )
        let systemNotificationCoordinator = SystemNotificationCoordinator(
            preferencesRepository: preferencesRepository,
            notificationRepository: notificationRepository,
            airingReminderSource: airingReminderSource,
            ledger: systemNoticeLedger,
            authRepository: authRepository,
            tokenStore: tokenStore,
            watchStateStore: watchStateStore,
            collectionStore: collectionStore,
            nsfwPreferenceRepository: nsfwPreferenceRepository,
            epTapCoordinator: epTapCoordinator,
            imageCacheRepository: imageCacheRepository
        )
        let widgetSnapshotSource = WidgetSnapshotSource(
            database: cacheDatabase,
            homeRepository: homeRepository,
            collectionStore: collectionStore,
            calendarRepository: calendarRepository,
            airingTimeRepository: airingTimeRepository,
            preferencesRepository: preferencesRepository,
            nsfwControl: nsfwPreferenceRepository,
            tokenStore: tokenStore
        )
        let widgetSnapshotCoordinator = WidgetSnapshotCoordinator(
            source: widgetSnapshotSource,
            airingReminderSource: airingReminderSource,
            authRepository: authRepository,
            tokenStore: tokenStore,
            homeRepository: homeRepository,
            collectionStore: collectionStore,
            watchStateStore: watchStateStore,
            calendarRepository: calendarRepository,
            airingTimeRepository: airingTimeRepository,
            nsfwPreferenceRepository: nsfwPreferenceRepository,
            preferencesRepository: preferencesRepository,
            epTapCoordinator: epTapCoordinator,
            imageCacheRepository: imageCacheRepository
        )

        self.netRouteController = resolvedNetRouteController
        self.networkTransportFactory = resolvedTransportFactory
        self.httpTransport = httpTransport
        self.appVersion = appVersion
        self.appBuildNumber = appBuildNumber
        self.installedVersionCode = installedVersionCode
        self.apiUserAgent = apiUserAgent
        self.oauthConfigLoader = oauthConfigLoader
        self.authConfig = authConfig
        self.webSessionBridge = webSessionBridge

        self.tokenClient = tokenClient
        self.authAPI = authAPI
        self.tokenStore = tokenStore
        self.tokenRefresher = tokenRefresher
        self.apiClient = apiClient

        self.userAPI = userAPI
        self.privacyAPI = privacyAPI
        self.timelineAPI = timelineAPI
        self.subjectAPI = subjectAPI
        self.nextAPI = nextAPI
        self.collectionAPI = collectionAPI
        self.bangumiDataAPI = bangumiDataAPI
        self.communityAPI = communityAPI
        self.monoAPI = monoAPI
        self.indexAPI = indexAPI
        self.webLoginAPI = webLoginAPI
        self.webSessionAPI = webSessionAPI
        self.webPageAPI = webPageAPI

        self.cookieCipher = cookieCipher
        self.cacheDatabase = cacheDatabase
        self.progressHolds = progressHolds
        self.preferencesRepository = preferencesRepository
        self.nsfwPreferenceRepository = nsfwPreferenceRepository
        self.imageCacheRepository = imageCacheRepository

        self.webSessionRepository = webSessionRepository
        self.authRepository = authRepository
        self.accountMe = accountMe
        self.friendsRepository = friendsRepository
        self.blocklistRepository = blocklistRepository
        self.userRepository = userRepository
        self.timelineRepository = timelineRepository
        self.subjectEpisodesRepository = subjectEpisodesRepository
        self.collectionStore = collectionStore
        self.watchStateStore = watchStateStore
        self.progressOrchestrator = progressOrchestrator
        self.subjectRepository = subjectRepository
        self.subjectCommunityRepository = subjectCommunityRepository
        self.homeRepository = homeRepository
        self.calendarRepository = calendarRepository
        self.airingTimeRepository = airingTimeRepository
        self.searchRepository = searchRepository
        self.tagCatalogRepository = tagCatalogRepository
        self.exploreLayoutRepository = exploreLayoutRepository
        self.groupMuteRepository = groupMuteRepository
        self.draftRepository = draftRepository
        self.groupRepository = groupRepository
        self.communityRepository = communityRepository
        self.topicRepository = topicRepository
        self.commentRepository = commentRepository
        self.monoRepository = monoRepository
        self.indexRepository = indexRepository
        self.notificationRepository = notificationRepository
        self.dollarsRepository = DollarsRepository(tokenStore: tokenStore, webSessions: webSessionRepository, api: ReDollarsAPI(transport: httpTransport, download: fileDownloadTransport))
        self.pmRepository = pmRepository
        self.statsLayoutRepository = statsLayoutRepository
        self.localCareerStatistics = localCareerStatistics
        self.otherUserCollectionsCache = otherUserCollectionsCache
        self.localCacheJanitor = localCacheJanitor

        self.collectionMarkCoordinator = collectionMarkCoordinator
        self.epTapCoordinator = epTapCoordinator
        self.webAuthenticationBroker = webAuthenticationBroker
        self.systemNoticeLedger = systemNoticeLedger
        self.airingReminderSource = airingReminderSource
        self.systemNotificationCoordinator = systemNotificationCoordinator
        self.widgetSnapshotSource = widgetSnapshotSource
        self.widgetSnapshotCoordinator = widgetSnapshotCoordinator

        let resolvedImageProvider = AppImageDataProvider(repository: imageCacheRepository)
        self.imageDataProvider = resolvedImageProvider
        self.mediaURLResolver = AppMediaURLResolver()
        self.appTime = AppTime()
        self.failureNotices = FailureNoticeCenter()
        self.bbCodeMaskStore = BBCodeMaskRevealStore()
        self.bbCodeImageAspectCache = BBCodeImageAspectRatioCache()
        self.imageViewerPresenter = ChogumiImageViewerPresenter(
            imageProvider: resolvedImageProvider,
            onOpenExternalURL: { url in
                guard let scheme = url.scheme?.lowercased(),
                      scheme == "https" || scheme == "http" else {
                    return
                }
                UIApplication.shared.open(url)
            }
        )
        self.appIconCoordinator = AppIconSwitchCoordinator(client: UIKitAppIconPlatformClient())
        self.preferencesMutationCoordinator = PreferencesMutationCoordinator(
            repository: preferencesRepository,
            onApplySnapshot: { [weak self] snapshot in
                self?.applyPreferencesSnapshot(snapshot)
            },
            onFailure: { [weak self] failure, retry in
                self?.failureNotices.post(failure: failure, retry: retry)
            }
        )
        self.appUpdates = AppUpdates(
            releaseAPI: releaseAPI,
            preferencesRepository: preferencesRepository,
            installedVersionCode: installedVersionCode,
            currentPreferencesProvider: { [weak self] in
                self?.preferences
            },
            onSelectAutoCheckUpdates: { [weak self] value in
                self?.selectAutoCheckUpdates(value)
            },
            onSelectIgnoredVersionCode: { [weak self] versionCode in
                self?.selectIgnoredUpdateVersionCode(versionCode)
            }
        )

        systemNotificationCoordinator.bindCallbacks(
            onStatusChanged: { [weak self] permission, backgroundRefresh in
                self?.notificationPermissionState = permission
                self?.backgroundRefreshState = backgroundRefresh
            },
            onRouteIntent: { [weak self] intent in
                self?.enqueueNotificationRouteIntent(intent)
            }
        )
        widgetSnapshotCoordinator.registerIntentBridge()
    }

    isolated deinit {
        cancelRuntimeTasks()
        nsfwSynchronizer?.stop()
        notificationRepository.stop()
        widgetSnapshotCoordinator.stop()
        netRouteController.shutdown()
        appTime.stopForegroundTicks()
    }

    /// 将交互小组件勾选意图桥接至当前容器的快照协调器（供应用冷启动最早时机调用）。
    func registerWidgetIntentBridge() {
        widgetSnapshotCoordinator.registerIntentBridge()
    }

    /// 构造与当前登录会话绑定的全应用唯一写操作登录门。
    func makeLoginGate() -> LoginGate {
        LoginGate(isLoggedIn: isAuthenticated) { [weak self] in
            self?.requestLogin()
        }
    }

    /// 发送时固定当前凭据。已编辑的草稿仍归开始编辑的账号。
    func submissionSession(for editingSession: SessionState?) -> AccountSession? {
        guard let current = accountSession, current.isAuthenticated else { return nil }
        if let editingSession {
            guard case .authenticated(let editor) = editingSession, editor.userId == current.userId else { return nil }
        }
        return current
    }

    /// 构造全应用唯一的全局图片查看器环境回调。
    func makeImageViewerHandler() -> ImageViewerHandler {
        imageViewerPresenter.makeHandler()
    }

    /// 请求展示登录界面（`allowWhenAuthenticated == true` 时允许在本地仍有已登录会话的前提下进行重认证）。
    func requestLogin(allowWhenAuthenticated: Bool = false) {
        loginStartsWithProductIntro = false
        loginPresentationState.request(allowWhenAuthenticated: allowWhenAuthenticated)
    }

    /// 关闭登录界面展示请求。
    func dismissLogin() {
        loginStartsWithProductIntro = false
        loginPresentationState.dismiss()
    }

    /// 标记当前版本首次打开产品介绍已看过（仅在落墙停稳或登录成功后调用，中途杀进程不写）。
    func markProductIntroSeen() {
        loginStartsWithProductIntro = false
        productIntroLaunchGate.recordExplicitMarkAttempt()
        guard let current = preferences,
              current.productIntroSeenVersion < ProductIntroPolicy.currentVersion else {
            return
        }
        preferencesMutationCoordinator.selectProductIntroSeenVersion(
            ProductIntroPolicy.currentVersion,
            currentSnapshot: current
        )
    }

    /// 偏好与会话首次同时落定后同步评估是否呈现首次打开产品介绍，确保首帧零闪烁主壳；
    /// 已登录自动标记经 `ProductIntroLaunchGate` 单次封锁，防止偏好落盘失败回滚引发无限重试循环。
    private func evaluateInitialProductIntroIfNeeded() {
        guard let current = preferences else { return }
        switch productIntroLaunchGate.evaluate(
            sessionState: sessionState,
            seenVersion: current.productIntroSeenVersion
        ) {
        case .none:
            return
        case .markSeen:
            markProductIntroSeen()
        case .showIntro:
            loginStartsWithProductIntro = true
            loginPresentationState.request(allowWhenAuthenticated: false)
        }
    }

    /// 主动刷新当前已登录用户资料（游客态维持 `.failed(.notLoggedIn)`）。
    func refreshCurrentUser() async {
        guard case .authenticated(let account) = sessionState else {
            if case .unauthenticated = sessionState, currentUserProfile != .failed(.notLoggedIn) {
                currentUserProfile = .failed(.notLoggedIn)
            }
            return
        }
        let task = startCurrentUserProfileLoad(for: account, refresh: true, resetToPending: false)
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    /// 主动刷新未读通知与站内短信总数（未登录、偏好未就绪或专注模式下跳过）。
    func refreshUnreadCount() async {
        guard isAuthenticated, isCommunityEnabled else { return }
        let task = startUnreadRefreshTask()
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    /// 按需在后台触发一次未读数刷新（供侧栏展开或从后台回前台时轻量对账）。
    func refreshUnreadCountsIfEligible() {
        guard isStarted, isAuthenticated, isCommunityEnabled else { return }
        startUnreadRefreshTask()
    }

    /// 重新读取持久化偏好快照（供首帧读盘失败时内联重试）。
    func reloadPreferences() async {
        let nextInitial = preferencesState.advance(to: .pending)
        if preferencesState != nextInitial {
            preferencesState = nextInitial
        }
        do {
            let loaded = try await preferencesRepository.snapshot()
            preferencesMutationCoordinator.recordConfirmedSnapshot(loaded)
            applyPreferencesSnapshot(loaded)
        } catch {
            guard let failure = try? classifyStorageFailure(error) else { return }
            applyPreferencesLoadFailure(failure)
        }
    }

    /// 重试恢复本地持久化登录会话（仅在 `.initializationError` 时重试，绝不将读取失败视作游客态）。
    func retrySessionInitialization() async {
        guard sessionState == .initializationError else { return }
        do {
            try await authRepository.retryInitialization()
            if await authRepository.currentSessionState != .initializationError {
                _ = try? await localCacheJanitor.runOnce()
            }
        } catch {
            return
        }
    }

    /// 同步乐观更新外观主题模式，并串行落盘；失败时自动回滚并经全局唯一失败通道提示。
    func selectThemeMode(_ mode: ThemeMode) {
        preferencesMutationCoordinator.submit(
            currentSnapshot: preferences,
            optimistic: { snapshot in
                guard snapshot.themeMode != mode else { return false }
                snapshot.themeMode = mode
                return true
            },
            persist: { try await $0.setThemeMode(mode) },
            retry: { [weak self] in
                self?.selectThemeMode(mode)
            }
        )
    }

    /// 同步乐观更新主题配色方案，并串行落盘；失败时自动回滚并经全局唯一失败通道提示。
    func selectThemePreset(_ preset: ThemePreset) {
        preferencesMutationCoordinator.submit(
            currentSnapshot: preferences,
            optimistic: { snapshot in
                guard snapshot.themePreset != preset else { return false }
                snapshot.themePreset = preset
                return true
            },
            persist: { try await $0.setThemePreset(preset) },
            retry: { [weak self] in
                self?.selectThemePreset(preset)
            }
        )
    }

    var currentAppIcon: AppIcon {
        appIconCoordinator.currentIcon
    }

    var supportsAlternateAppIcons: Bool {
        appIconCoordinator.supportsAlternateIcons
    }

    /// 切换桌面应用图标；系统拒绝或发生错误时自动回滚选中态并经全局失败通道提示。
    func selectAppIcon(_ icon: AppIcon) async {
        let outcome = await appIconCoordinator.select(icon)
        switch outcome {
        case .applied, .unchanged:
            break
        case .unsupported:
            failureNotices.post(failure: .unknown, message: "当前设备环境不支持更换应用图标。")
        case .failed(let attempted, _, let message):
            failureNotices.post(failure: .unknown, message: message) { [weak self] in
                Task { await self?.selectAppIcon(attempted) }
            }
        }
    }

    /// 同步乐观更新今日「待看」展示条数，并串行落盘；失败时自动回滚并经全局唯一失败通道提示。
    func selectToWatchLimit(_ limit: Int) {
        guard ToWatchLimit.options.contains(limit) else { return }
        preferencesMutationCoordinator.submit(
            currentSnapshot: preferences,
            optimistic: { snapshot in
                guard snapshot.toWatchLimit != limit else { return false }
                snapshot.toWatchLimit = limit
                return true
            },
            persist: { try await $0.setToWatchLimit(limit) },
            retry: { [weak self] in
                self?.selectToWatchLimit(limit)
            }
        )
    }

    /// 同步乐观更新进度页默认作品分类（`nil` 表示全部），并串行落盘；失败时自动回滚并经全局唯一失败通道提示。
    func selectProgressDefaultType(_ type: SubjectType?) {
        if let type, !SubjectType.contentDomains.contains(type) {
            return
        }
        preferencesMutationCoordinator.submit(
            currentSnapshot: preferences,
            optimistic: { snapshot in
                guard snapshot.progressDefaultType != type else { return false }
                snapshot.progressDefaultType = type
                return true
            },
            persist: { try await $0.setProgressDefaultType(type) },
            retry: { [weak self] in
                self?.selectProgressDefaultType(type)
            }
        )
    }

    /// 同步乐观更新探索页搜索按钮默认行为（`false` 进入当前分类搜索，`true` 进入「全部」空闲搜索），并串行落盘；失败时自动回滚并经全局唯一失败通道提示。
    func selectExploreSearchAll(_ value: Bool) {
        preferencesMutationCoordinator.submit(
            currentSnapshot: preferences,
            optimistic: { snapshot in
                guard snapshot.exploreSearchAll != value else { return false }
                snapshot.exploreSearchAll = value
                return true
            },
            persist: { try await $0.setExploreSearchAll(value) },
            retry: { [weak self] in
                self?.selectExploreSearchAll(value)
            }
        )
    }

    /// 同步乐观更新进度页与收藏页列表模式的短评显示开关，并串行落盘；失败时自动回滚并经全局唯一失败通道提示。
    func selectShowListComments(_ value: Bool) {
        preferencesMutationCoordinator.selectShowListComments(value, currentSnapshot: preferences)
    }

    /// 同步乐观更新作品列表封面画质档位，并串行落盘；失败时自动回滚并经全局唯一失败通道提示。
    func selectCoverQuality(_ quality: CoverQuality) {
        preferencesMutationCoordinator.submit(
            currentSnapshot: preferences,
            optimistic: { snapshot in
                guard snapshot.coverQuality != quality else { return false }
                snapshot.coverQuality = quality
                return true
            },
            persist: { try await $0.setCoverQuality(quality) },
            retry: { [weak self] in
                self?.selectCoverQuality(quality)
            }
        )
    }

    /// 统计图片磁盘缓存、原始内存缓存与已解码位图缓存的总占用字节数。
    func totalImageCacheBytes() async -> Int {
        let diskBytes = await imageCacheRepository.diskCacheBytes()
        let encodedMemoryBytes = imageCacheRepository.memoryCacheBytes()
        let decodedMemoryBytes = DecodedImageMemoryCache.shared.totalMemoryBytes
        return diskBytes + encodedMemoryBytes + decodedMemoryBytes
    }

    /// 清空全部三级图片缓存（已解码位图、原始内存缓存与磁盘图片文件），不影响收藏、进度与草稿。
    func clearAllImageCaches() async {
        DecodedImageMemoryCache.shared.clearAll()
        imageCacheRepository.clearMemoryCache()
        await imageCacheRepository.clearDiskCache()
    }

    /// 同步乐观更新体验模式（完整 / 专注），并串行落盘；失败时自动回滚并经全局唯一失败通道提示。
    func selectExperienceMode(_ mode: ExperienceMode) {
        preferencesMutationCoordinator.submit(
            currentSnapshot: preferences,
            optimistic: { snapshot in
                guard snapshot.experienceMode != mode else { return false }
                snapshot.experienceMode = mode
                return true
            },
            persist: { try await $0.setExperienceMode(mode) },
            retry: { [weak self] in
                self?.selectExperienceMode(mode)
            }
        )
    }

    /// 同步乐观更新是否展示公共评分与全站排名，并串行落盘；失败时自动回滚并经全局唯一失败通道提示。
    func selectShowPublicRatings(_ value: Bool) {
        preferencesMutationCoordinator.submit(
            currentSnapshot: preferences,
            optimistic: { snapshot in
                guard snapshot.showPublicRatings != value else { return false }
                snapshot.showPublicRatings = value
                return true
            },
            persist: { try await $0.setShowPublicRatings(value) },
            retry: { [weak self] in
                self?.selectShowPublicRatings(value)
            }
        )
    }

    /// 同步乐观更新是否在作品封面上展示评分角标，并串行落盘；失败时自动回滚并经全局唯一失败通道提示。
    func selectShowCoverScores(_ value: Bool) {
        preferencesMutationCoordinator.submit(
            currentSnapshot: preferences,
            optimistic: { snapshot in
                guard snapshot.showCoverScores != value else { return false }
                snapshot.showCoverScores = value
                return true
            },
            persist: { try await $0.setShowCoverScores(value) },
            retry: { [weak self] in
                self?.selectShowCoverScores(value)
            }
        )
    }

    /// 同步乐观更新是否展示好友在看等社交标记，并串行落盘；失败时自动回滚并经全局唯一失败通道提示。
    func selectShowFriendMarks(_ value: Bool) {
        preferencesMutationCoordinator.submit(
            currentSnapshot: preferences,
            optimistic: { snapshot in
                guard snapshot.showFriendMarks != value else { return false }
                snapshot.showFriendMarks = value
                return true
            },
            persist: { try await $0.setShowFriendMarks(value) },
            retry: { [weak self] in
                self?.selectShowFriendMarks(value)
            }
        )
    }

    func selectShowDollars(_ value: Bool) {
        preferencesMutationCoordinator.submit(
            currentSnapshot: preferences,
            optimistic: { snapshot in
                guard snapshot.showDollars != value else { return false }
                snapshot.showDollars = value
                return true
            },
            persist: { try await $0.setShowDollars(value) },
            retry: { [weak self] in
                self?.selectShowDollars(value)
            }
        )
    }

    /// 同步乐观更新正文与楼层阅读字号档位，并串行落盘；失败时自动回滚并经全局唯一失败通道提示。
    func selectReadingTextSize(_ size: ReadingTextSize) {
        preferencesMutationCoordinator.submit(
            currentSnapshot: preferences,
            optimistic: { snapshot in
                guard snapshot.readingTextSize != size else { return false }
                snapshot.readingTextSize = size
                return true
            },
            persist: { try await $0.setReadingTextSize(size) },
            retry: { [weak self] in
                self?.selectReadingTextSize(size)
            }
        )
    }

    /// 同步乐观更新社区提醒开关，并串行落盘；失败时自动回滚并经全局唯一失败通道提示。
    func selectCommunityNotifications(_ value: Bool) {
        preferencesMutationCoordinator.submit(
            currentSnapshot: preferences,
            optimistic: { snapshot in
                guard snapshot.notifications.community != value else { return false }
                snapshot.notifications.community = value
                return true
            },
            persist: { try await $0.setCommunityNotifications(value) },
            retry: { [weak self] in
                self?.selectCommunityNotifications(value)
            }
        )
    }

    /// 同步乐观更新社区提醒后台检查最短间隔，并串行落盘；失败时自动回滚并经全局唯一失败通道提示。
    func selectCommunityCheckInterval(_ interval: CommunityCheckInterval) {
        preferencesMutationCoordinator.submit(
            currentSnapshot: preferences,
            optimistic: { snapshot in
                guard snapshot.notifications.interval != interval else { return false }
                snapshot.notifications.interval = interval
                return true
            },
            persist: { try await $0.setCommunityCheckInterval(interval) },
            retry: { [weak self] in
                self?.selectCommunityCheckInterval(interval)
            }
        )
    }

    /// 同步乐观更新放送提醒开关，并串行落盘；失败时自动回滚并经全局唯一失败通道提示。
    func selectAiringNotifications(_ value: Bool) {
        preferencesMutationCoordinator.submit(
            currentSnapshot: preferences,
            optimistic: { snapshot in
                guard snapshot.notifications.airing != value else { return false }
                snapshot.notifications.airing = value
                return true
            },
            persist: { try await $0.setAiringNotifications(value) },
            retry: { [weak self] in
                self?.selectAiringNotifications(value)
            }
        )
    }

    /// 同步乐观更新放送提醒触发方式（开播时 / 每天定时），并串行落盘；失败时自动回滚并经全局唯一失败通道提示。
    func selectAiringReminderMode(_ mode: AiringReminderMode) {
        preferencesMutationCoordinator.submit(
            currentSnapshot: preferences,
            optimistic: { snapshot in
                guard snapshot.notifications.airingMode != mode else { return false }
                snapshot.notifications.airingMode = mode
                return true
            },
            persist: { try await $0.setAiringReminderMode(mode) },
            retry: { [weak self] in
                self?.selectAiringReminderMode(mode)
            }
        )
    }

    /// 同步乐观更新每天定时汇总的本地时刻（0..1439 分钟），并串行落盘；失败时自动回滚并经全局唯一失败通道提示。
    func selectAiringDailyMinute(_ minute: Int) {
        let clamped = NotificationSettings.dailyMinuteOf(minute)
        preferencesMutationCoordinator.submit(
            currentSnapshot: preferences,
            optimistic: { snapshot in
                guard snapshot.notifications.dailyMinute != clamped else { return false }
                snapshot.notifications.dailyMinute = clamped
                return true
            },
            persist: { try await $0.setAiringDailyMinute(clamped) },
            retry: { [weak self] in
                self?.selectAiringDailyMinute(clamped)
            }
        )
    }

    /// 同步乐观更新「自动检查更新」开关，并串行落盘；失败时自动回滚并经全局唯一失败通道提示。
    func selectAutoCheckUpdates(_ value: Bool) {
        preferencesMutationCoordinator.selectAutoCheckUpdates(value, currentSnapshot: preferences)
    }

    /// 同步乐观更新「自动检查间隔」，并串行落盘；失败时自动回滚并经全局唯一失败通道提示。
    func selectUpdateCheckInterval(_ interval: UpdateCheckInterval) {
        preferencesMutationCoordinator.selectUpdateCheckInterval(interval, currentSnapshot: preferences)
    }

    /// 同步乐观更新「接收预发布版」开关，并串行落盘；失败时自动回滚并经全局唯一失败通道提示。
    func selectUpdatePrerelease(_ value: Bool) {
        preferencesMutationCoordinator.selectUpdatePrerelease(value, currentSnapshot: preferences)
    }

    /// 同步乐观更新「已忽略自动提示的构建号」，并串行落盘；失败时自动回滚并经全局唯一失败通道提示。
    func selectIgnoredUpdateVersionCode(_ versionCode: Int?) {
        preferencesMutationCoordinator.selectIgnoredUpdateVersionCode(versionCode, currentSnapshot: preferences)
    }

    @discardableResult
    func refreshNotificationSystemStatus() async -> SystemNotificationPermissionState {
        await systemNotificationCoordinator.refreshSystemStatus()
    }

    func requestNotificationAuthorization() async -> SystemNotificationPermissionState {
        await systemNotificationCoordinator.requestAuthorization()
    }

    func openSystemNotificationSettings() {
        systemNotificationCoordinator.openSystemNotificationSettings()
    }

    func openSystemAppSettings() {
        systemNotificationCoordinator.openSystemAppSettings()
    }

    func handleScenePhaseChange(isActive: Bool) {
        isSceneActive = isActive
        systemNotificationCoordinator.setForeground(isActive)
        if isActive {
            appIconCoordinator.syncFromSystem()
            widgetSnapshotCoordinator.handleAppDidBecomeActive()
            if preferences != nil {
                pendingForegroundUpdateCheck = false
                scheduleForegroundUpdateCheck()
            } else {
                pendingForegroundUpdateCheck = true
            }
        } else {
            pendingForegroundUpdateCheck = false
            widgetSnapshotCoordinator.scheduleRebuild()
            widgetSnapshotCoordinator.scheduleBackgroundRefresh()
        }
    }

    private func scheduleForegroundUpdateCheck() {
        foregroundUpdateCheckTask?.cancel()
        foregroundUpdateCheckTask = Task { [weak self] in
            guard let self else { return }
            await self.appUpdates.checkOnForegroundIfNeeded()
        }
    }

    func handleBackgroundRefreshTask() async {
        await systemNotificationCoordinator.handleBackgroundRefreshTask()
        await widgetSnapshotCoordinator.rebuildNow(forceReload: false)
    }

    /// 独立于系统通知权限的小组件后台续期任务入口（无通知权限或关闭通知时仍可按期续期未来时间线帧）。
    func handleWidgetBackgroundRefreshTask() async {
        await widgetSnapshotCoordinator.handleBackgroundRefreshTask()
    }

    func consumeNotificationRouteIntents() -> [SystemNotificationRouteIntent] {
        let intents = pendingNotificationRoutes
        pendingNotificationRoutes.removeAll()
        pendingNotificationRouteToken = nil
        return intents
    }

    private func enqueueNotificationRouteIntent(_ intent: SystemNotificationRouteIntent) {
        pendingNotificationRoutes.append(intent)
        pendingNotificationRouteToken = UUID()
    }

    /// 退出当前登录账号并重置本地认证态，失败时经全局唯一失败通道提示。
    func signOut() async {
        do {
            try await authRepository.logout()
        } catch {
            guard let failure = try? classifyStorageFailure(error) else { return }
            failureNotices.post(failure: failure) { [weak self] in
                Task { await self?.signOut() }
            }
        }
    }

    /// 启动应用级后台任务：监听偏好、未读计数、登录会话与资料编辑通知，恢复登录会话、同步 NSFW 偏好、
    /// 监听账号离开以清理 WebKit 存储，并在会话就绪后执行一次本地缓存淘汰。
    func start() {
        guard !isStarted else { return }
        isStarted = true

        let visibilityChanges = nsfwPreferenceRepository.observeChanges()
        nsfwVisibilityObserverTask = Task { [weak self] in
            for await _ in visibilityChanges {
                guard !Task.isCancelled, let self else { break }
                self.contentVisibilityGeneration &+= 1
            }
        }
        if nsfwSynchronizer == nil {
            nsfwSynchronizer = NsfwPreferenceSynchronizer(
                tokenStore: tokenStore,
                nsfwRepository: nsfwPreferenceRepository
            )
        }

        let authRepository = self.authRepository
        let collectionMarkCoordinator = self.collectionMarkCoordinator
        let epTapCoordinator = self.epTapCoordinator
        let localCacheJanitor = self.localCacheJanitor
        let notificationRepository = self.notificationRepository
        let preferencesRepository = self.preferencesRepository
        let userRepository = self.userRepository
        let webSessionBridge = self.webSessionBridge

        preferencesObserverTask = Task { [weak self] in
            let stream = preferencesRepository.observeSnapshot()
            for await _ in stream {
                guard !Task.isCancelled else { break }
                guard let self else { break }
                if self.preferencesMutationCoordinator.hasPendingMutations {
                    continue
                }
                do {
                    let latest = try await preferencesRepository.snapshot()
                    guard !Task.isCancelled else { break }
                    guard !self.preferencesMutationCoordinator.hasPendingMutations else { continue }
                    self.preferencesMutationCoordinator.recordConfirmedSnapshot(latest)
                    self.applyPreferencesSnapshot(latest)
                } catch {
                    guard !Task.isCancelled else { break }
                    if let failure = try? classifyStorageFailure(error) {
                        self.applyPreferencesLoadFailure(failure)
                    }
                }
            }
        }

        unreadNoticeObserverTask = Task { [weak self] in
            let stream = await notificationRepository.unreadCountStream()
            for await _ in stream {
                guard !Task.isCancelled else { break }
                let latest = await notificationRepository.unreadCount()
                guard !Task.isCancelled else { break }
                self?.setUnreadNoticeCount(latest)
            }
        }

        unreadMessageObserverTask = Task { [weak self] in
            let stream = await notificationRepository.unreadMessagesStream()
            for await _ in stream {
                guard !Task.isCancelled else { break }
                let latest = await notificationRepository.unreadMessagesCount()
                guard !Task.isCancelled else { break }
                self?.setUnreadMessageCount(latest)
            }
        }

        profileEditsObserverTask = Task { [weak self] in
            var lastCount: Int?
            let stream = await userRepository.profileEdits()
            for await count in stream {
                guard !Task.isCancelled else { break }
                if let previous = lastCount, count > previous {
                    self?.handleProfileEdited()
                }
                lastCount = count
            }
        }

        markFailuresObserverTask = Task { [weak self] in
            let stream = collectionMarkCoordinator.observeFailures()
            for await event in stream {
                guard !Task.isCancelled else { break }
                guard event.failure != .sessionChanged,
                      event.failure != .notLoggedIn else { continue }
                self?.failureNotices.post(failure: event.failure)
            }
        }

        epErrorsObserverTask = Task { [weak self] in
            let stream = epTapCoordinator.observeErrors()
            for await error in stream {
                guard !Task.isCancelled else { break }
                guard error.origin != .widget,
                      error.origin != .notification else { continue }
                guard error.failure != .sessionChanged,
                      error.failure != .notLoggedIn else { continue }
                self?.failureNotices.post(failure: error.failure)
            }
        }

        sessionObserverTask = Task { [weak self] in
            let stream = await authRepository.sessionSnapshots()
            for await snapshot in stream {
                guard !Task.isCancelled else { break }
                self?.applySessionSnapshot(snapshot)
            }
        }

        webViewResetTask = Task {
            await webSessionBridge.observeAccountDepartures(from: authRepository)
        }

        startupTask = Task {
            do {
                try await authRepository.ensureInitialized()
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            _ = try? await localCacheJanitor.runOnce()
        }

        systemNotificationCoordinator.start()
        widgetSnapshotCoordinator.start()
    }

    private func cancelRuntimeTasks() {
        startupTask?.cancel()
        startupTask = nil
        sessionObserverTask?.cancel()
        sessionObserverTask = nil
        nsfwVisibilityObserverTask?.cancel()
        nsfwVisibilityObserverTask = nil
        webViewResetTask?.cancel()
        webViewResetTask = nil
        preferencesObserverTask?.cancel()
        preferencesObserverTask = nil
        preferencesMutationCoordinator?.cancel()
        unreadNoticeObserverTask?.cancel()
        unreadNoticeObserverTask = nil
        unreadMessageObserverTask?.cancel()
        unreadMessageObserverTask = nil
        profileEditsObserverTask?.cancel()
        profileEditsObserverTask = nil
        markFailuresObserverTask?.cancel()
        markFailuresObserverTask = nil
        epErrorsObserverTask?.cancel()
        epErrorsObserverTask = nil
        foregroundUpdateCheckTask?.cancel()
        foregroundUpdateCheckTask = nil
        cancelUnreadRefresh()
        cancelCurrentUserProfileLoad()
    }

    private func cancelUnreadRefresh() {
        unreadRefreshGeneration &+= 1
        unreadRefreshTask?.cancel()
        unreadRefreshTask = nil
    }

    private func cancelCurrentUserProfileLoad() {
        profileLoadGeneration &+= 1
        currentUserProfileTask?.cancel()
        currentUserProfileTask = nil
    }

    private func applyPreferencesSnapshot(_ snapshot: AppPreferencesSnapshot) {
        let wasReady = preferences != nil
        let previousCommunity = features?.community
        let nextState: Load<AppPreferencesSnapshot> = .ready(snapshot, fromCache: true)
        if nextState != preferencesState {
            preferencesState = nextState
        }
        if !wasReady, isSceneActive, pendingForegroundUpdateCheck {
            pendingForegroundUpdateCheck = false
            scheduleForegroundUpdateCheck()
        }
        evaluateInitialProductIntroIfNeeded()
        let nextCommunity = snapshot.features.community
        guard previousCommunity != nextCommunity else { return }
        if !nextCommunity {
            cancelUnreadRefresh()
            setUnreadCount(0)
        } else if isStarted, isAuthenticated {
            startUnreadRefreshTask()
        }
    }

    private func applyPreferencesLoadFailure(_ failure: Failure) {
        let failed: Load<AppPreferencesSnapshot> = .failed(failure)
        if let hidden = preferencesState.hiddenFailure(of: failed) {
            failureNotices.post(failure: hidden) { [weak self] in
                Task { await self?.reloadPreferences() }
            }
        }
        let next = preferencesState.advance(to: failed)
        if preferencesState != next {
            preferencesState = next
        }
    }

    private func setUnreadNoticeCount(_ count: Int) {
        let effective = (isAuthenticated && isCommunityEnabled) ? max(0, count) : 0
        if unreadNoticeCount != effective {
            unreadNoticeCount = effective
        }
        syncUnreadTotal()
    }

    private func setUnreadMessageCount(_ count: Int) {
        let effective = (isAuthenticated && isCommunityEnabled) ? max(0, count) : 0
        if unreadMessageCount != effective {
            unreadMessageCount = effective
        }
        syncUnreadTotal()
    }

    private func setUnreadCount(_ count: Int) {
        if count <= 0 || !isAuthenticated || !isCommunityEnabled {
            if unreadNoticeCount != 0 {
                unreadNoticeCount = 0
            }
            if unreadMessageCount != 0 {
                unreadMessageCount = 0
            }
            if unreadCount != 0 {
                unreadCount = 0
            }
            return
        }
        syncUnreadTotal()
    }

    private func syncUnreadTotal() {
        let effective = (isAuthenticated && isCommunityEnabled)
            ? max(0, unreadNoticeCount) + max(0, unreadMessageCount)
            : 0
        if unreadCount != effective {
            unreadCount = effective
        }
    }

    private func handleProfileEdited() {
        guard case .authenticated(let account) = sessionState else { return }
        startCurrentUserProfileLoad(for: account, refresh: false, resetToPending: false)
    }

    private func applySessionSnapshot(_ snapshot: Load<AccountSession>) {
        guard sessionSnapshot != snapshot else { return }
        let previous = accountSession
        sessionSnapshot = snapshot
        let session = snapshot.valueOrNil
        let userChanged = previous?.userId != session?.userId
        if let session {
            if let previous, previous != session {
                netRouteController.handleAccountSessionChanged()
                contentVisibilityGeneration &+= 1
            }
            loginPresentationState.applyTokenSession(session)
        }
        loginPresentationState.applySessionState(sessionState)
        if userChanged {
            if previous?.isAuthenticated == true { failureNotices.clearAll() }
            setUnreadCount(0)
        }
        switch sessionState {
        case .authenticated(let account):
            let needsProfileLoad = activeProfileAccount != account
                || (currentUserProfileTask == nil && currentUserProfile.valueOrNil == nil)
            if needsProfileLoad {
                startCurrentUserProfileLoad(for: account, refresh: false, resetToPending: userChanged)
            }
            if previous != session, isStarted, isCommunityEnabled {
                startUnreadRefreshTask()
            }
        case .unauthenticated:
            activeProfileAccount = nil
            cancelCurrentUserProfileLoad()
            if currentUserProfile != .failed(.notLoggedIn) {
                currentUserProfile = .failed(.notLoggedIn)
            }
            cancelUnreadRefresh()
            setUnreadCount(0)
        case .initializing:
            break
        case .initializationError:
            activeProfileAccount = nil
            cancelCurrentUserProfileLoad()
            if currentUserProfile != .failed(.storage) {
                currentUserProfile = .failed(.storage)
            }
            cancelUnreadRefresh()
            setUnreadCount(0)
        }
        evaluateInitialProductIntroIfNeeded()
    }

    @discardableResult
    private func startCurrentUserProfileLoad(
        for account: SignedInAccount,
        refresh: Bool,
        resetToPending: Bool
    ) -> Task<Void, Never> {
        cancelCurrentUserProfileLoad()
        let loadGeneration = profileLoadGeneration
        activeProfileAccount = account
        let nextInitial = resetToPending ? Load<UserBo>.pending : currentUserProfile.advance(to: .pending)
        if currentUserProfile != nextInitial {
            currentUserProfile = nextInitial
        }

        let userRepository = self.userRepository
        let task = Task { [weak self] in
            let stream = await userRepository.getMe(refresh: refresh)
            for await load in stream {
                guard !Task.isCancelled, let self else { break }
                guard self.profileLoadGeneration == loadGeneration,
                      case .authenticated(let currentAccount) = self.sessionState,
                      currentAccount == account else {
                    break
                }
                self.applyUserProfileLoad(load)
            }
            if let self, self.profileLoadGeneration == loadGeneration {
                self.currentUserProfileTask = nil
            }
        }
        currentUserProfileTask = task
        return task
    }

    private func applyUserProfileLoad(_ load: Load<UserBo>) {
        if case .failed(let failure) = load,
           failure == .sessionChanged || failure == .notLoggedIn {
            return
        }
        if let hidden = currentUserProfile.hiddenFailure(of: load) {
            failureNotices.post(failure: hidden) { [weak self] in
                Task { await self?.refreshCurrentUser() }
            }
        }
        let next = currentUserProfile.advance(to: load)
        if currentUserProfile != next {
            currentUserProfile = next
        }
    }

    @discardableResult
    private func startUnreadRefreshTask() -> Task<Void, Never> {
        unreadRefreshTask?.cancel()
        unreadRefreshGeneration &+= 1
        let generation = unreadRefreshGeneration
        let session = accountSession
        let notificationRepository = self.notificationRepository
        let task = Task { [weak self] in
            if let session {
                await notificationRepository.refreshUnreadCount(expectedSession: session)
            }
            if let self, self.unreadRefreshGeneration == generation {
                self.unreadRefreshTask = nil
            }
        }
        unreadRefreshTask = task
        return task
    }

    /// 处理由系统或桌面小组件拉起的外部 URL（优先校验 OAuth 回调，再分发登录、首页与站内路由）。
    func handleIncomingURL(_ url: URL) {
        if AuthAPI.parseOAuthCallbackURL(url, expectedRedirectURI: authConfig.redirectURI) != .notRedirectEndpoint {
            let broker = webAuthenticationBroker
            Task {
                _ = try? await broker.handleCallbackURL(url)
            }
            return
        }

        let normalized = url.absoluteString.trimmingCharacters(in: .whitespacesAndNewlines)
        if normalized == WidgetShared.openAppLoginURLString {
            requestLogin(allowWhenAuthenticated: true)
            return
        }
        if normalized == WidgetShared.openAppURLString || url == BgmWeb.homeURL {
            enqueueNotificationRouteIntent(.todayHome)
            return
        }
        if let route = BgmWeb.parseInAppRoute(normalized) {
            enqueueNotificationRouteIntent(.inAppRoute(route))
        }
    }

    // MARK: - 持久化路径装配

    private static func resolveAppVersion(from infoDictionary: [String: Any]) -> String {
        if let raw = infoDictionary["CFBundleShortVersionString"] as? String {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }
        return "0.1"
    }

    private static func resolveAppBuildNumber(from infoDictionary: [String: Any]) -> String {
        if let raw = infoDictionary["CFBundleVersion"] as? String {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }
        return "1"
    }

    private static func resolveInstalledVersionCode(from buildNumber: String) -> Int {
        if let parsed = Int(buildNumber), parsed > 0 {
            return parsed
        }
        return 1
    }

    /// SQLite 本地缓存与草稿库存放在 `Application Support/ChogumiCache/chogumi_cache.sqlite` 并排除系统云备份。
    private static func persistentCacheDatabaseURL() throws -> URL {
        let appSupportDir = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let cacheDir = appSupportDir.appending(path: "ChogumiCache", directoryHint: .isDirectory)
        if !FileManager.default.fileExists(atPath: cacheDir.path(percentEncoded: false)) {
            try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        }
        var dirValues = URLResourceValues()
        dirValues.isExcludedFromBackup = true
        var mutableDir = cacheDir
        try mutableDir.setResourceValues(dirValues)
        return cacheDir.appending(path: "chogumi_cache.sqlite", directoryHint: .notDirectory)
    }

    private static func makeCacheDatabase() -> CacheDatabase {
        if let dbURL = try? persistentCacheDatabaseURL(),
           let persistent = try? CacheDatabase(location: .file(dbURL)) {
            return persistent
        }
        do {
            return try CacheDatabase(location: .inMemory)
        } catch {
            preconditionFailure("无法初始化本地 SQLite 内存缓存库：\(error)")
        }
    }

    private static func makeTokenStorageBackend() -> any TokenStorageBackend {
        if let url = try? FileTokenStorageBackend.defaultFileURL() {
            return FileTokenStorageBackend(fileURL: url)
        }
        return InMemoryTokenStorageBackend()
    }

    private static func makeCookieCipherFallbackKeyURL() -> URL? {
        guard let tokenURL = try? FileTokenStorageBackend.defaultFileURL() else {
            return nil
        }
        return tokenURL
            .deletingLastPathComponent()
            .appending(path: "chogumi_webcookie.key", directoryHint: .notDirectory)
    }

    private static func makePreferencesStorageBackend() -> any PreferencesStorageBackend {
        if let url = try? FilePreferencesStorageBackend.defaultFileURL() {
            return FilePreferencesStorageBackend(fileURL: url)
        }
        return InMemoryPreferencesStorageBackend()
    }

    private static func makeNsfwPreferenceBackend() -> any NsfwPreferenceStorageBackend {
        if let url = try? FileNsfwPreferenceBackend.defaultFileURL() {
            return FileNsfwPreferenceBackend(fileURL: url)
        }
        return InMemoryNsfwPreferenceBackend()
    }

    private static func makeSocialListBackend(filename: String) -> any SocialListStorageBackend {
        if let url = try? FileSocialListBackend.defaultFileURL(filename: filename) {
            return FileSocialListBackend(fileURL: url)
        }
        return InMemorySocialListBackend()
    }

    private static func makeSystemNoticeLedgerBackend() -> any SystemNoticeLedgerStorageBackend {
        if let url = try? FileSystemNoticeLedgerBackend.defaultFileURL() {
            return FileSystemNoticeLedgerBackend(fileURL: url)
        }
        return InMemorySystemNoticeLedgerBackend()
    }
}

private nonisolated struct AppDiagnosticAuthReader: DiagnosticAuthReading {
    let webSessionRepository: WebSessionRepository

    func readLocalSnapshot() async -> DiagnosticLocalSessionSnapshot {
        switch await webSessionRepository.readLocalAuthDiagnosticSnapshot() {
        case .guest:
            .guest
        case .storageError:
            .storageError
        case .loggedIn(let session, let accessToken, let webSession):
            .loggedIn(session: session, accessToken: accessToken, webSession: webSession)
        }
    }
}
