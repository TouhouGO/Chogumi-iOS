import ChogumiModel
import ChogumiUI
import Foundation
import Observation
import SwiftUI

/// 顶层底栏复点脉冲事件：当前标签已位于根页且用户再次轻点底栏图标时单调递增。
nonisolated struct RootTabRetapEvent: Equatable, Hashable, Sendable {
    let id: UInt64
    let tab: AppTab
}

/// 顶层标签页右下角独立分离浮钮的语义角色（与原生 `UITabBarController` 胶囊并排）。
nonisolated enum AppTabDetachedAction: Equatable, Hashable, Sendable {
    case none
    case search
    case circleCompose
}

/// 应用底部主导航标签（唯一四枚顶层入口）。
nonisolated enum AppTab: String, CaseIterable, Hashable, Identifiable, Sendable {
    case today
    case explore
    case progress
    case circle

    var id: Self { self }

    /// 当前标签的数据驱动配置描述。
    var descriptor: AppTabDescriptor {
        switch self {
        case .today:
            AppTabDescriptor(
                id: .today,
                title: "今日",
                systemImage: "house",
                detachedAction: .none,
                requiresCommunity: false
            )
        case .explore:
            AppTabDescriptor(
                id: .explore,
                title: "探索",
                systemImage: "safari",
                detachedAction: .search,
                requiresCommunity: false
            )
        case .progress:
            AppTabDescriptor(
                id: .progress,
                title: "进度",
                systemImage: "rectangle.stack",
                detachedAction: .search,
                requiresCommunity: false
            )
        case .circle:
            AppTabDescriptor(
                id: .circle,
                title: "圈子",
                systemImage: "bubble.left.and.bubble.right",
                detachedAction: .circleCompose,
                requiresCommunity: true
            )
        }
    }

    /// 按全部标签顺序排列的配置描述集合。
    static let descriptors: [AppTabDescriptor] = allCases.map(\.descriptor)
}

/// 顶层导航标签的数据驱动描述：供底层壳层与 UIKit TabBar 装配读取，避免分散硬编码分支。
nonisolated struct AppTabDescriptor: Identifiable, Hashable, Sendable {
    let id: AppTab
    let title: String
    let systemImage: String
    let detachedAction: AppTabDetachedAction
    let requiresCommunity: Bool

    var supportsSearchButton: Bool {
        detachedAction == .search
    }

    init(
        id: AppTab,
        title: String,
        systemImage: String,
        detachedAction: AppTabDetachedAction,
        requiresCommunity: Bool
    ) {
        self.id = id
        self.title = title
        self.systemImage = systemImage
        self.detachedAction = detachedAction
        self.requiresCommunity = requiresCommunity
    }
}

/// 唤起全屏故事式「我的生涯」播放器的上下文负载。
nonisolated struct CareerStoryLaunchContext: Identifiable, Hashable, Sendable {
    let id: UUID
    let hostID: UUID
    let userKey: String
    let displayName: String

    init(hostID: UUID, userKey: String, displayName: String) {
        self.id = UUID()
        self.hostID = hostID
        self.userKey = userKey
        self.displayName = displayName
    }
}

/// 唤起全站搜索浮层或推入分类筛选浏览页时的上下文负载（每次拉起分配独立 `id`；与进度页内搜索彻底解耦）。
nonisolated struct SearchLaunchContext: Identifiable, Hashable, Sendable {
    let id: UUID
    let initialQuery: String
    let initialCriteria: SearchCriteria?
    let initialTitle: String?
    let openFiltersInitially: Bool

    init(
        id: UUID = UUID(),
        initialQuery: String = "",
        initialCriteria: SearchCriteria? = nil,
        initialTitle: String? = nil,
        openFiltersInitially: Bool = false
    ) {
        self.id = id
        self.initialQuery = initialQuery
        self.initialCriteria = initialCriteria
        self.initialTitle = initialTitle
        self.openFiltersInitially = openFiltersInitially
    }
}

/// 外部入口跳转「进度」标签时携带的一次性预置筛选上下文。
nonisolated struct ProgressLaunchPreset: Identifiable, Equatable, Hashable, Sendable {
    let id: UUID
    let subjectType: SubjectType?
    let collectionType: CollectionType

    init(
        id: UUID = UUID(),
        subjectType: SubjectType? = nil,
        collectionType: CollectionType = .doing
    ) {
        self.id = id
        self.subjectType = subjectType
        self.collectionType = collectionType
    }
}


/// 个人归档子页分类。
nonisolated enum ArchiveSectionKind: String, CaseIterable, Hashable, Identifiable, Sendable {
    case collections
    case catalogs
    case characters
    case blogs

    var id: Self { self }

    var title: String {
        switch self {
        case .collections: "收藏"
        case .catalogs: "目录"
        case .characters: "角色与人物"
        case .blogs: "日志"
        }
    }

    /// 日志归档依赖社区功能，专注模式下需隐藏并清理。
    var requiresCommunity: Bool {
        self == .blogs
    }
}

/// 全应用统一强类型导航栈目标：覆盖全部 11 种 `InAppRoute` 与壳层专属子页。
nonisolated enum AppRouteDestination: Hashable, Sendable {
    case subject(id: Int)
    case episode(id: Int, focusPostId: Int? = nil)
    case topic(type: TopicType, id: Int, focusPostId: Int? = nil)
    case group(name: String)
    case allGroups
    case mono(type: MonoType, id: Int, sourceSubjectId: Int? = nil)
    case user(userKey: String)
    case index(id: Int)
    case blog(id: Int, focusPostId: Int? = nil)
    case calendar
    case searchBrowse(SearchLaunchContext)
    case pmConversation(id: Int)
    case pmPeerConversation(username: String, displayName: String = "")

    case myTopics
    case fullSchedule
    case notifications
    case pmInbox
    case dollars
    case userArchives(ArchiveSectionKind)
    case userCollections(userKey: String, displayName: String, initialDomain: ProfileShelfDomain = .subject(.anime))
    case userTimeline(userKey: String, displayName: String)
    case userFriends(userKey: String, displayName: String)
    case userBlogs(userKey: String, displayName: String)
    case userIndexes(userKey: String, displayName: String)
    case userMonoCollections(userKey: String, displayName: String)

    case subjectEpisodes(subjectId: Int)
    case subjectPeople(subjectId: Int, initialGroup: SubjectPeopleGroup = .characters)
    case subjectRelations(subjectId: Int)
    case subjectStats(subjectId: Int)
    case subjectReviews(subjectId: Int)
    case subjectTopics(subjectId: Int)
    case subjectIndexes(subjectId: Int)

    case settings
    case settingsSection(SettingsSection)
    case settingsNetwork
    case settingsUpdate
    case settingsAbout
    case settingsMutedGroups
    case settingsBlockedUsers

    /// 从领域层 `InAppRoute` 完整一对一构造导航目标。
    init(inAppRoute route: InAppRoute) {
        switch route {
        case .subject(let id):
            self = .subject(id: id)
        case .episode(let id, let focusPostId):
            self = .episode(id: id, focusPostId: focusPostId)
        case .topic(let type, let id, let focusPostId):
            self = .topic(type: type, id: id, focusPostId: focusPostId)
        case .group(let name):
            self = .group(name: name)
        case .allGroups:
            self = .allGroups
        case .mono(let type, let id):
            self = .mono(type: type, id: id, sourceSubjectId: nil)
        case .user(let userKey):
            self = .user(userKey: userKey)
        case .index(let id):
            self = .index(id: id)
        case .blog(let id, let focusPostId):
            self = .blog(id: id, focusPostId: focusPostId)
        case .calendar:
            self = .calendar
        case .pmConversation(let id):
            self = .pmConversation(id: id)
        }
    }

    /// 若本目标对应领域路由则返回原 `InAppRoute`，壳层独有页面返回 `nil`。
    var inAppRoute: InAppRoute? {
        switch self {
        case .subject(let id):
            .subject(id: id)
        case .episode(let id, let focusPostId):
            .episode(id: id, focusPostId: focusPostId)
        case .topic(let type, let id, let focusPostId):
            .topic(type: type, id: id, focusPostId: focusPostId)
        case .group(let name):
            .group(name: name)
        case .allGroups:
            .allGroups
        case .mono(let type, let id, _):
            .mono(type: type, id: id)
        case .user(let userKey):
            .user(userKey: userKey)
        case .index(let id):
            .index(id: id)
        case .blog(let id, let focusPostId):
            .blog(id: id, focusPostId: focusPostId)
        case .calendar:
            .calendar
        case .pmConversation(let id):
            .pmConversation(id: id)
        case .pmPeerConversation,
             .searchBrowse,
             .myTopics,
             .fullSchedule,
             .notifications,
             .pmInbox,
             .dollars,
             .userArchives,
             .userCollections,
             .userTimeline,
             .userFriends,
             .userBlogs,
             .userIndexes,
             .userMonoCollections,
             .subjectEpisodes,
             .subjectPeople,
             .subjectRelations,
             .subjectStats,
             .subjectReviews,
             .subjectTopics,
             .subjectIndexes,
             .settings,
             .settingsSection,
             .settingsNetwork,
             .settingsUpdate,
             .settingsAbout,
             .settingsMutedGroups,
             .settingsBlockedUsers:
            nil
        }
    }

    /// 侧栏与返回栈共用同一访问条件，避免关闭入口后从旧页面恢复轮询。
    func isAvailable(in features: AppFeatures) -> Bool {
        if case .dollars = self { return features.dollars }
        return features.community || !requiresCommunity
    }

    /// 是否属于社区功能路由；在专注模式（`AppFeatures.community == false`）下不可进入且会被清理。
    var requiresCommunity: Bool {
        switch self {
        case .topic,
             .group,
             .allGroups,
             .blog,
             .pmConversation,
             .pmPeerConversation,
             .myTopics,
             .notifications,
             .pmInbox,
             .dollars,
             .userFriends,
             .userBlogs,
             .subjectReviews,
             .subjectTopics,
             .subjectIndexes:
            true
        case .userArchives(let kind):
            kind.requiresCommunity
        case .subject,
             .episode,
             .mono,
             .user,
             .index,
             .calendar,
             .searchBrowse,
             .fullSchedule,
             .userCollections,
             .userTimeline,
             .userIndexes,
             .userMonoCollections,
             .subjectEpisodes,
             .subjectPeople,
             .subjectRelations,
             .subjectStats,
             .settings,
             .settingsSection,
             .settingsNetwork,
             .settingsUpdate,
             .settingsAbout,
             .settingsMutedGroups,
             .settingsBlockedUsers:
            false
        }
    }
}

/// App 壳层单一真源导航路由器：集中持有分标签页返回栈、搜索上下文、侧栏/设置开关、启动阶段及冷启动标签策略。
@Observable
@MainActor
final class AppRouter {
    static let defaultFeatures = AppFeatures(
        community: true,
        publicRatings: true,
        coverScores: true,
        friendMarks: true
    )

    /// 冷启动初始标签规则：已登录落入 `.today`，未登录落入 `.explore`。
    static func defaultInitialTab(isAuthenticated: Bool) -> AppTab {
        isAuthenticated ? .today : .explore
    }

    var selectedTab: AppTab {
        didSet {
            if selectedTab != oldValue {
                ChogumiPushZoomRegistry.shared.clearTouchDown()
            }
            if selectedTab != .progress && isProgressSearchActive {
                isProgressSearchActive = false
            }
            if selectedTab != .explore && isExploreArranging {
                isExploreArranging = false
            }
            guard !isApplyingProgrammaticTabChange else { return }
            if selectedTab.descriptor.requiresCommunity && !features.community {
                let fallback = oldValue.descriptor.requiresCommunity
                    ? Self.defaultInitialTab(isAuthenticated: isAuthenticated)
                    : oldValue
                setSelectedTabProgrammatically(fallback)
                return
            }
            hasUserInteractedDuringLaunch = true
        }
    }

    private struct PushZoomKey: Hashable {
        let tab: AppTab
        let stackDepth: Int
        let destination: AppRouteDestination
    }

    private(set) var paths: [AppTab: [AppRouteDestination]] {
        didSet {
            ChogumiPushZoomRegistry.shared.clearTouchDown()
            prunePushZoomSources()
        }
    }
    private(set) var pendingProgressPreset: ProgressLaunchPreset?
    /// 外部入口跳转「圈子」标签时携带的一次性频道定位请求（如「今日」底部好友动态直达圈子「动态」频道）。
    private(set) var pendingCircleChannel: CircleChannel?
    /// 圈子底栏右侧独立撰写浮钮点击脉冲令牌：由 `CircleScreen` 消费，按当前频道分别拉起发动态或选小组发帖。
    private(set) var circleComposeRequestToken: UUID?
    /// 顶层底栏已在根页时再次轻点当前标签的单调脉冲事件：驱动四个根标签平滑回顶或刷新。
    private(set) var rootTabRetapEvent: RootTabRetapEvent?
    @ObservationIgnored private var nextRootTabRetapId: UInt64 = 0
    /// 探索页当前选中的作品类型。
    var exploreSelectedType: SubjectType = .anime
    /// 探索页点击底栏搜索浮钮是否默认进入「全部」空闲搜索舞台（`false` 默认进入当前分类激活搜索）。
    var exploreSearchAll: Bool = false
    /// 探索页是否处于模块整理态（激活时隐藏原生底栏并屏蔽侧栏右滑）。
    var isExploreArranging: Bool = false {
        didSet {
            if isExploreArranging {
                hasUserInteractedDuringLaunch = true
            }
        }
    }
    /// 进度页原地底部搜索框是否展开（仅作用于「进度」标签，与全站搜索浮层彻底解耦）。
    var isProgressSearchActive: Bool = false {
        didSet {
            if isProgressSearchActive {
                hasUserInteractedDuringLaunch = true
            }
        }
    }
    /// 进度页原地搜索会话单调令牌：每次重新打开递增，避免旧收拢回调误清最新搜索会话。
    private(set) var progressSearchSessionToken: UInt64 = 0
    var activeSearchContext: SearchLaunchContext? {
        didSet {
            if activeSearchContext != nil {
                ChogumiPushZoomRegistry.shared.clearTouchDown()
                isProgressSearchActive = false
                isExploreArranging = false
                hasUserInteractedDuringLaunch = true
            }
        }
    }
    /// 全屏生涯由发起打开的主页负责呈现。壳层用同一上下文避让更新面板。
    private(set) var activeCareerStoryContext: CareerStoryLaunchContext?
    var isSidebarOpen: Bool = false {
        didSet {
            if isSidebarOpen {
                ChogumiPushZoomRegistry.shared.clearTouchDown()
                isProgressSearchActive = false
                isExploreArranging = false
                hasUserInteractedDuringLaunch = true
            }
        }
    }
    private(set) var features: AppFeatures
    private(set) var isAuthenticated: Bool
    private(set) var hasUserInteractedDuringLaunch: Bool = false

    @ObservationIgnored private var hasResolvedColdStartSession: Bool
    @ObservationIgnored private var isApplyingProgrammaticTabChange = false
    @ObservationIgnored private var lastAuthenticatedUserId: Int?
    @ObservationIgnored private var pushZoomSources: [PushZoomKey: ChogumiTransitionSourceID] = [:]
    @ObservationIgnored private var tabZoomNamespaces: [AppTab: Namespace.ID] = [:]
    /// 只读查询指定标签导航控制器当前是否正处于非交互收起尾段，若是则返回回归目标页的栈深度（`0` 表示根页）。
    /// 仅在用户主动触发新压栈时按需调用，退栈动画全程零监听、零主动改栈。
    @ObservationIgnored var activeDismissingTargetDepthProvider: (@MainActor (AppTab) -> Int?)?
    @ObservationIgnored private var pendingRePushTask: Task<Void, Never>?
    @ObservationIgnored private var pendingRePushGeneration: UInt64 = 0
    @ObservationIgnored private var pendingRePushTab: AppTab?

    init(
        initialTab: AppTab? = nil,
        isAuthenticated: Bool? = nil,
        features: AppFeatures = AppRouter.defaultFeatures
    ) {
        let resolvedAuth = isAuthenticated ?? false
        var candidateTab = initialTab ?? Self.defaultInitialTab(isAuthenticated: resolvedAuth)
        if candidateTab.descriptor.requiresCommunity && !features.community {
            candidateTab = Self.defaultInitialTab(isAuthenticated: resolvedAuth)
        }

        self.selectedTab = candidateTab
        self.paths = Dictionary(uniqueKeysWithValues: AppTab.allCases.map { ($0, []) })
        self.features = features
        self.isAuthenticated = resolvedAuth
        self.hasResolvedColdStartSession = (isAuthenticated != nil) || (initialTab != nil)
    }

    isolated deinit {
        pendingRePushTask?.cancel()
    }

    /// 当前激活标签页是否已推入任意二级页面。
    var hasPushedSubpage: Bool {
        !(paths[selectedTab]?.isEmpty ?? true)
    }

    /// 结合当前功能可见性的可用顶层标签列表。
    var availableTabs: [AppTabDescriptor] {
        availableTabs(communityEnabled: features.community)
    }

    /// 当前激活标签页是否应在底部栏右侧展示独立搜索入口。
    var showsBottomSearchButton: Bool {
        showsBottomSearchButton(communityEnabled: features.community)
    }

    /// 指定标签页当前导航返回栈只读快照。
    func path(for tab: AppTab) -> [AppRouteDestination] {
        paths[tab] ?? []
    }

    /// 为指定顶层标签登记其独立 `NavigationStack` 的 `@Namespace`，用于卡片缩放配对的同栈隔离校验。
    func registerTabZoomNamespace(_ namespace: Namespace.ID, for tab: AppTab) {
        tabZoomNamespaces[tab] = namespace
    }

    /// 解析目标页面在对应标签返回栈中的栈位深度（`0` 为首层推入页），供递归压栈隔离 `@Namespace` 源标识。
    func resolvedStackDepth(for destination: AppRouteDestination, on tab: AppTab) -> Int {
        let stack = paths[tab] ?? []
        if let matchIndex = stack.lastIndex(of: destination) {
            return matchIndex
        }
        return max(0, stack.count - 1)
    }

    /// 读取指定标签栈位深度上记录的瞬态卡片缩放源标识（非卡片入口或跨栈推入恒为 `nil`）。
    func pushZoomSource(
        for destination: AppRouteDestination,
        stackDepth: Int,
        on tab: AppTab
    ) -> ChogumiTransitionSourceID? {
        pushZoomSources[PushZoomKey(tab: tab, stackDepth: max(0, stackDepth), destination: destination)]
    }

    /// 当用户在 iOS 27 取消推入尾段（`tc=can`）开始拖动底层滚动视图时，按需将过期栈槽位收敛至目标深度，
    /// 立即释放固定在窗口坐标系的缩放门户，防止底层网格滚动时卡片悬停错位。
    func settleActiveDismissingPathIfNeeded(on tab: AppTab? = nil) {
        let targetTab = tab ?? selectedTab
        let currentStack = paths[targetTab] ?? []
        guard let dismissingTargetDepth = activeDismissingTargetDepthProvider?(targetTab),
              let trimDepth = ChogumiPushZoomPopPolicy.stalePathTrimCount(
                  currentPathCount: currentStack.count,
                  dismissingTargetStackIndex: dismissingTargetDepth
              ) else {
            return
        }
        cancelPendingRePush()
        paths[targetTab] = Array(currentStack.prefix(trimDepth))
    }

    /// 提供给 `NavigationStack(path:)` 的分标签绑定，专注模式下自动过滤社区目标。
    func pathBinding(for tab: AppTab) -> Binding<[AppRouteDestination]> {
        Binding(
            get: { self.paths[tab] ?? [] },
            set: { newValue in
                let sanitized = newValue.filter { $0.isAvailable(in: self.features) }
                if sanitized != (self.paths[tab] ?? []) {
                    self.hasUserInteractedDuringLaunch = true
                    if self.pendingRePushTab == tab {
                        self.cancelPendingRePush()
                    }
                }
                self.paths[tab] = sanitized
            }
        )
    }

    /// 主动切换顶层标签页，并记录用户启动期交互以避免冷启动登录就绪后抢切标签。
    func selectTab(_ tab: AppTab) {
        guard features.community || !tab.descriptor.requiresCommunity else { return }
        cancelPendingRePush()
        hasUserInteractedDuringLaunch = true
        if selectedTab != tab {
            dismissCareerStory()
            setSelectedTabProgrammatically(tab)
        }
    }

    /// 账号离开时清空各标签的返回栈和临时入口，当前标签保留。同账号续期沿用页面。
    func applySessionState(_ state: SessionState) {
        let previous = lastAuthenticatedUserId
        switch state {
        case .initializing:
            return
        case .initializationError:
            lastAuthenticatedUserId = nil
            isAuthenticated = false
        case .authenticated(let account):
            lastAuthenticatedUserId = account.userId
            applyResolvedAuthentication(isAuthenticated: true)
        case .unauthenticated:
            lastAuthenticatedUserId = nil
            applyResolvedAuthentication(isAuthenticated: false)
        }
        guard previous != lastAuthenticatedUserId else { return }
        // 生涯弹层依附发起它的主页。主壳重建后旧锚点已离屏。
        dismissCareerStory()
        guard previous != nil else { return }
        cancelPendingRePush()
        paths = Dictionary(uniqueKeysWithValues: AppTab.allCases.map { ($0, []) })
        pendingCircleChannel = nil
        circleComposeRequestToken = nil
        pendingProgressPreset = nil
        activeSearchContext = nil
        isProgressSearchActive = false
        isExploreArranging = false
        isSidebarOpen = false
    }

    /// 同步冷启动登录态布尔结果。
    func applyResolvedAuthentication(isAuthenticated: Bool) {
        self.isAuthenticated = isAuthenticated
        guard !hasResolvedColdStartSession else { return }
        hasResolvedColdStartSession = true
        guard !hasUserInteractedDuringLaunch else { return }
        let target = Self.defaultInitialTab(isAuthenticated: isAuthenticated)
        setSelectedTabProgrammatically(target)
    }

    /// 同步 `AppFeatures`：社区关闭时立即停用 `.circle`、回退安全标签并清理全部栈内社区目标。
    /// 若用户正在社区标签（如圈子）内推入的独立设置页中开启专注模式，经 `SettingsNavigationStackPolicy` 平滑迁移当前设置子栈至回退标签，避免把用户踢出设置页。
    func applyFeatures(_ features: AppFeatures) {
        self.features = features
        if features.community {
            if !features.dollars {
                for tab in AppTab.allCases {
                    guard let stack = paths[tab], stack.contains(.dollars) else { continue }
                    paths[tab] = stack.filter { $0.isAvailable(in: features) }
                }
            }
            return
        }
        cancelPendingRePush()

        let activeTabWasCommunity = selectedTab.descriptor.requiresCommunity
        let activeCommunityStack = activeTabWasCommunity ? (paths[selectedTab] ?? []) : []
        let hadCommunityTabRoutes = AppTab.allCases.contains { tab in
            let stack = paths[tab] ?? []
            return tab.descriptor.requiresCommunity
                ? !stack.isEmpty
                : stack.contains(where: \.requiresCommunity)
        }
        let fallbackTab = Self.defaultInitialTab(isAuthenticated: isAuthenticated)

        if activeTabWasCommunity || hadCommunityTabRoutes {
            dismissCareerStory()
        }

        if activeTabWasCommunity {
            setSelectedTabProgrammatically(fallbackTab)
        }

        for tab in AppTab.allCases {
            if tab.descriptor.requiresCommunity {
                paths[tab] = []
            } else if tab == fallbackTab, activeTabWasCommunity {
                paths[tab] = SettingsNavigationStackPolicy.migratingSettingsSubstackOnCommunityDisabled(
                    activeTabStack: activeCommunityStack,
                    activeTabRequiresCommunity: true,
                    fallbackTabStack: paths[tab] ?? [],
                    settingsRoot: .settings,
                    requiresCommunity: \.requiresCommunity
                )
            } else if let existing = paths[tab], existing.contains(where: \.requiresCommunity) {
                paths[tab] = existing.filter { !$0.requiresCommunity }
            }
        }
    }

    /// 按社区可见性过滤后的可用底栏标签描述。
    func availableTabs(communityEnabled: Bool) -> [AppTabDescriptor] {
        AppTab.descriptors.filter { !$0.requiresCommunity || communityEnabled }
    }

    /// 判断当前选中标签在给定社区可见性下应在底栏右侧挂载的独立分离浮钮角色。
    func detachedAction(communityEnabled: Bool) -> AppTabDetachedAction {
        availableTabs(communityEnabled: communityEnabled)
            .first(where: { $0.id == selectedTab })?
            .detachedAction ?? .none
    }

    /// 判断当前选中标签在给定社区可见性下是否应挂载独立底部搜索钮。
    func showsBottomSearchButton(communityEnabled: Bool) -> Bool {
        detachedAction(communityEnabled: communityEnabled) == .search
    }

    /// 响应圈子底栏右侧独立撰写浮钮点击。
    func requestCircleCompose() {
        guard features.community else { return }
        hasUserInteractedDuringLaunch = true
        isSidebarOpen = false
        activeSearchContext = nil
        circleComposeRequestToken = UUID()
    }

    /// 消费并清空待响应的圈子撰写脉冲令牌。
    @discardableResult
    func consumeCircleComposeRequest() -> UUID? {
        let token = circleComposeRequestToken
        circleComposeRequestToken = nil
        return token
    }

    /// 当前标签已处于根页时再次轻点底栏图标：派发单调复点脉冲给对应根标签回顶或刷新。
    func requestRootTabRetap(for tab: AppTab) {
        guard selectedTab == tab else { return }
        hasUserInteractedDuringLaunch = true
        nextRootTabRetapId &+= 1
        rootTabRetapEvent = RootTabRetapEvent(id: nextRootTabRetapId, tab: tab)
    }

    /// 切换至「圈子」标签、退回其根页并定位到指定频道（如由「今日」好友动态直达圈子「动态」频道）。
    func openCircle(channel: CircleChannel) {
        guard features.community else { return }
        cancelPendingRePush()
        hasUserInteractedDuringLaunch = true
        activeSearchContext = nil
        dismissCareerStory()
        isProgressSearchActive = false
        isExploreArranging = false
        isSidebarOpen = false
        pendingCircleChannel = channel
        paths[.circle] = []
        if selectedTab != .circle {
            setSelectedTabProgrammatically(.circle)
        }
    }

    /// 消费并清空待生效的「圈子」频道定位请求。
    @discardableResult
    func consumePendingCircleChannel() -> CircleChannel? {
        let channel = pendingCircleChannel
        pendingCircleChannel = nil
        return channel
    }

    /// 按当前选中标签分发底部搜索钮行为：
    /// - 「进度」标签原地弹出底部搜索框；
    /// - 「探索」标签按 `exploreSearchAll` 偏好进入当前选中分类搜索（默认，按标注数排序且收起键盘）或「全部」空闲搜索舞台；
    /// - 「今日」「圈子」标签打开全站默认空闲舞台搜索浮层并自动聚焦输入框。
    func openContextualSearch() {
        let tabKind: ExplorePresentation.ContextualSearchTab = switch selectedTab {
        case .today: .today
        case .explore: .explore
        case .progress: .progress
        case .circle: .circle
        }
        switch ExplorePresentation.resolveContextualSearch(
            tab: tabKind,
            exploreSelectedType: exploreSelectedType,
            exploreSearchAll: exploreSearchAll
        ) {
        case .progressInline:
            openProgressSearch()
        case .globalOverlay(let initialCriteria):
            if let initialCriteria {
                openSearch(initialCriteria: initialCriteria)
            } else {
                openSearch()
            }
        }
    }

    /// 在进度页原地弹出底部搜索框。
    func openProgressSearch() {
        hasUserInteractedDuringLaunch = true
        isSidebarOpen = false
        activeSearchContext = nil
        progressSearchSessionToken &+= 1
        isProgressSearchActive = true
    }

    /// 关闭进度页原地底部搜索框；传入 `matchingSessionToken` 时仅关闭匹配会话，防止过期收拢回调误关新搜索。
    func dismissProgressSearch(matchingSessionToken expectedToken: UInt64? = nil) {
        if let expectedToken, expectedToken != progressSearchSessionToken {
            return
        }
        isProgressSearchActive = false
    }

    /// 在当前选中标签的 `NavigationStack` 内原生推入结构化筛选浏览页（不改写 `activeSearchContext`，保留原生返回手势与筛选列表滚动位置）。
    func openBrowseSearch(
        initialCriteria: SearchCriteria,
        initialTitle: String? = nil,
        openFiltersInitially: Bool = false
    ) {
        var seeded = initialCriteria
        seeded.subjectType = initialCriteria.subjectType.concreteOrNil ?? .anime
        let context = SearchLaunchContext(
            initialCriteria: seeded,
            initialTitle: initialTitle,
            openFiltersInitially: openFiltersInitially
        )
        push(.searchBrowse(context))
    }

    /// 按可选关键词、预置筛选条件、来源模块标题或首开筛选开关唤起全站搜索浮层。
    func openSearch(
        initialQuery: String = "",
        initialCriteria: SearchCriteria? = nil,
        initialTitle: String? = nil,
        openFiltersInitially: Bool = false
    ) {
        isProgressSearchActive = false
        isExploreArranging = false
        activeSearchContext = SearchLaunchContext(
            initialQuery: initialQuery,
            initialCriteria: initialCriteria,
            initialTitle: initialTitle,
            openFiltersInitially: openFiltersInitially
        )
    }

    /// 关闭全站搜索浮层；传入 `matchingContextID` 时仅关闭对应搜索实例，防止过期收拢回调误关新会话。
    func dismissSearch(matchingContextID expectedID: UUID? = nil) {
        if let expectedID, activeSearchContext?.id != expectedID {
            return
        }
        activeSearchContext = nil
    }

    func presentCareerStory(hostID: UUID, userKey: String, displayName: String) {
        hasUserInteractedDuringLaunch = true
        isSidebarOpen = false
        activeSearchContext = nil
        isProgressSearchActive = false
        isExploreArranging = false
        activeCareerStoryContext = CareerStoryLaunchContext(
            hostID: hostID,
            userKey: userKey,
            displayName: displayName
        )
    }

    func dismissCareerStory(matching id: UUID? = nil) {
        if let id, activeCareerStoryContext?.id != id { return }
        activeCareerStoryContext = nil
    }

    /// 切换至「进度」标签、退回其根页并写入一次性预置筛选条件（供首页「待看全部」或外部快捷入口调用）。
    func openProgress(
        subjectType: SubjectType? = nil,
        collectionType: CollectionType = .doing
    ) {
        cancelPendingRePush()
        hasUserInteractedDuringLaunch = true
        activeSearchContext = nil
        dismissCareerStory()
        isProgressSearchActive = false
        isSidebarOpen = false
        pendingProgressPreset = ProgressLaunchPreset(
            subjectType: subjectType,
            collectionType: collectionType
        )
        paths[.progress] = []
        if selectedTab != .progress {
            setSelectedTabProgrammatically(.progress)
        }
    }

    /// 消费并清空待生效的「进度」标签预置筛选条件。
    @discardableResult
    func consumeProgressPreset() -> ProgressLaunchPreset? {
        let preset = pendingProgressPreset
        pendingProgressPreset = nil
        return preset
    }

    /// 向指定（默认当前）标签导航栈推入新页面，专注模式下自动屏蔽社区路由。
    func push(_ destination: AppRouteDestination, on tab: AppTab? = nil) {
        guard destination.isAvailable(in: features) else { return }
        let targetTab = tab ?? selectedTab
        guard features.community || !targetTab.descriptor.requiresCommunity else { return }
        let isCrossStack = activeSearchContext != nil || isSidebarOpen || targetTab != selectedTab
        hasUserInteractedDuringLaunch = true
        appendDestinationWithZoomTracking(
            destination,
            on: targetTab,
            allowSameStackZoom: !isCrossStack
        )
    }

    /// 从指定（默认当前）标签导航栈弹出栈顶页面。
    @discardableResult
    func pop(on tab: AppTab? = nil) -> AppRouteDestination? {
        cancelPendingRePush()
        let targetTab = tab ?? selectedTab
        guard var stack = paths[targetTab], !stack.isEmpty else { return nil }
        let removed = stack.removeLast()
        paths[targetTab] = stack
        return removed
    }

    /// 将指定（默认当前）标签导航栈清空回根页面，并同步收起全屏生涯封面。
    func popToRoot(tab: AppTab? = nil) {
        cancelPendingRePush()
        let targetTab = tab ?? selectedTab
        paths[targetTab] = []
        dismissCareerStory()
    }

    /// 推入独立全屏设置页：收起侧栏、搜索与整理态；经 `SettingsNavigationStackPolicy` 防止在设置根页重复入栈。
    func openSettings() {
        cancelPendingRePush()
        ChogumiPushZoomRegistry.shared.clearTouchDown()
        hasUserInteractedDuringLaunch = true
        isSidebarOpen = false
        activeSearchContext = nil
        dismissCareerStory()
        isProgressSearchActive = false
        isExploreArranging = false
        paths[selectedTab] = SettingsNavigationStackPolicy.pushingSettingsRoot(
            into: paths[selectedTab] ?? [],
            settingsRoot: .settings
        )
    }

    /// 推入作品详情页：收起搜索浮层与个人侧栏；同栈离散卡片入口自动绑定连续缩放源，跨栈或行内入口走原生 120Hz 侧推。
    func openSubject(id: Int, fromRootOf rootTab: AppTab? = nil) {
        let destination: AppRouteDestination = .subject(id: id)
        guard destination.isAvailable(in: features) else { return }
        let isCrossStack = activeSearchContext != nil || isSidebarOpen
        hasUserInteractedDuringLaunch = true
        activeSearchContext = nil
        isSidebarOpen = false
        appendDestinationWithZoomTracking(
            destination,
            on: selectedTab,
            allowSameStackZoom: !isCrossStack,
            fromTabRoot: !isCrossStack && rootTab == selectedTab
        )
    }

    /// 推入角色或人物详情页：收起搜索浮层与个人侧栏；同栈完整人物卡片入口自动绑定连续缩放源，跨栈或行内圆形小头像入口走原生 120Hz 侧推。
    func openMono(type: MonoType, id: Int, sourceSubjectId: Int? = nil) {
        let destination: AppRouteDestination = .mono(
            type: type,
            id: id,
            sourceSubjectId: type == .character ? sourceSubjectId : nil
        )
        guard destination.isAvailable(in: features) else { return }
        let isCrossStack = activeSearchContext != nil || isSidebarOpen
        hasUserInteractedDuringLaunch = true
        activeSearchContext = nil
        isSidebarOpen = false
        appendDestinationWithZoomTracking(
            destination,
            on: selectedTab,
            allowSameStackZoom: !isCrossStack
        )
    }

    /// 调度站内强类型 `InAppRoute`：收起侧栏/搜索浮层并推入当前选中标签返回栈。
    func openInAppRoute(_ route: InAppRoute) {
        let destination = AppRouteDestination(inAppRoute: route)
        guard destination.isAvailable(in: features) else { return }
        let isCrossStack = activeSearchContext != nil || isSidebarOpen
        hasUserInteractedDuringLaunch = true
        activeSearchContext = nil
        dismissCareerStory()
        isSidebarOpen = false
        appendDestinationWithZoomTracking(
            destination,
            on: selectedTab,
            allowSameStackZoom: !isCrossStack
        )
    }

    /// 响应系统通知点击或「在 Chogumi 中配置」直达请求：收起浮层并导航至对应业务页或消息/设置页。
    func handleNotificationRouteIntent(_ intent: SystemNotificationRouteIntent) {
        cancelPendingRePush()
        ChogumiPushZoomRegistry.shared.clearTouchDown()
        hasUserInteractedDuringLaunch = true
        isSidebarOpen = false
        activeSearchContext = nil
        dismissCareerStory()
        isProgressSearchActive = false
        isExploreArranging = false

        switch intent {
        case .todayHome:
            paths[.today] = []
            if selectedTab != .today {
                setSelectedTabProgrammatically(.today)
            }
        case .inAppRoute(let route):
            openInAppRoute(route)
        case .notificationsInbox:
            guard features.community else { return }
            if paths[selectedTab]?.last != .notifications {
                push(.notifications)
            }
        case .messagesInbox:
            guard features.community else { return }
            if paths[selectedTab]?.last != .pmInbox {
                push(.pmInbox)
            }
        case .notificationSettings:
            openSettings()
            let target: AppRouteDestination = .settingsSection(.notifications)
            if paths[selectedTab]?.last != target {
                push(target)
            }
        }
    }

    /// 构造绑定当前路由器生命周期的 `InAppRouteHandler`，供 SwiftUI 环境注入。
    func makeInAppRouteHandler() -> InAppRouteHandler {
        InAppRouteHandler { [weak self] route in
            self?.openInAppRoute(route)
        }
    }

    /// 集中解析搜索等全屏面板叠层的转场规格（统一经 `ChogumiTransitionPolicy` 处理减弱动态效果回退）。
    func overlayTransitionSpec(reducedMotion: Bool) -> ChogumiTransitionSpec {
        ChogumiTransitionPolicy.resolve(
            kind: .sheet,
            reducedMotion: reducedMotion
        )
    }

    private func setSelectedTabProgrammatically(_ tab: AppTab) {
        isApplyingProgrammaticTabChange = true
        defer { isApplyingProgrammaticTabChange = false }
        selectedTab = tab
    }

    private static func pushZoomTarget(for destination: AppRouteDestination) -> ChogumiPushZoomTarget? {
        switch destination {
        case .subject(let id):
            .subject(id: id)
        case .mono(let type, let id, _):
            .mono(type: type, id: id)
        default:
            nil
        }
    }

    private func cancelPendingRePush() {
        pendingRePushGeneration &+= 1
        pendingRePushTask?.cancel()
        pendingRePushTask = nil
        pendingRePushTab = nil
    }

    private func scheduleNextTurnRePush(
        destination: AppRouteDestination,
        updatedStack: [AppRouteDestination],
        stackDepth: Int,
        zoomSource: ChogumiTransitionSourceID?,
        on targetTab: AppTab
    ) {
        cancelPendingRePush()
        let generation = pendingRePushGeneration
        pendingRePushTab = targetTab
        pendingRePushTask = Task { @MainActor [weak self] in
            // 等待当前 CoreAnimation / SwiftUI 渲染周期提交截断后的空槽，避免同帧 `[A] -> [] -> [A]` 合并导致吞掉重推。
            await withCheckedContinuation { continuation in
                DispatchQueue.main.async {
                    DispatchQueue.main.async {
                        continuation.resume()
                    }
                }
            }
            guard !Task.isCancelled,
                  let self,
                  self.pendingRePushGeneration == generation else {
                return
            }
            self.pendingRePushTask = nil
            self.pendingRePushTab = nil
            let key = PushZoomKey(tab: targetTab, stackDepth: stackDepth, destination: destination)
            self.pushZoomSources[key] = zoomSource
            self.paths[targetTab] = updatedStack
        }
    }

    private func appendDestinationWithZoomTracking(
        _ destination: AppRouteDestination,
        on targetTab: AppTab,
        allowSameStackZoom: Bool,
        fromTabRoot: Bool = false
    ) {
        cancelPendingRePush()
        let currentStack = paths[targetTab] ?? []
        let trimDepth = ChogumiPushZoomPopPolicy.stalePathTrimCount(
            currentPathCount: currentStack.count,
            dismissingTargetStackIndex: activeDismissingTargetDepthProvider?(targetTab),
            fromTabRoot: fromTabRoot
        )
        let effectiveStackDepth = trimDepth ?? currentStack.count
        let zoomSource: ChogumiTransitionSourceID?
        if allowSameStackZoom,
           let expectedNamespace = tabZoomNamespaces[targetTab],
           let target = Self.pushZoomTarget(for: destination) {
            zoomSource = ChogumiPushZoomRegistry.shared.consumeSource(
                for: target,
                stackDepth: effectiveStackDepth,
                expectedNamespace: expectedNamespace
            )
        } else {
            ChogumiPushZoomRegistry.shared.clearTouchDown()
            zoomSource = nil
        }

        if let trimDepth {
            let trimmedStack = Array(currentStack.prefix(trimDepth))
            var updatedStack = trimmedStack
            updatedStack.append(destination)
            // 先提交截断后的栈前缀以彻底销毁处于取消推入尾段的旧页面宿主，再于后续主线程轮次推入新目标，
            // 防止 SwiftUI 原位复用同深度旧 `DestinationPushZoomHost` 的 `@State` 或因 `[A] == [A]` 吞掉重推。
            paths[targetTab] = trimmedStack
            scheduleNextTurnRePush(
                destination: destination,
                updatedStack: updatedStack,
                stackDepth: trimDepth,
                zoomSource: zoomSource,
                on: targetTab
            )
            return
        }

        let key = PushZoomKey(tab: targetTab, stackDepth: effectiveStackDepth, destination: destination)
        pushZoomSources[key] = zoomSource
        paths[targetTab, default: []].append(destination)
    }

    private func prunePushZoomSources() {
        guard !pushZoomSources.isEmpty else { return }
        pushZoomSources = pushZoomSources.filter { key, _ in
            guard let stack = paths[key.tab],
                  stack.indices.contains(key.stackDepth) else {
                return false
            }
            return stack[key.stackDepth] == key.destination
        }
    }
}

private struct ChogumiRouterKey: EnvironmentKey {
    static let defaultValue: AppRouter? = nil
}

extension EnvironmentValues {
    /// App 壳层共享的导航路由器；由应用壳层在根视图统一注入。
    var chogumiRouter: AppRouter? {
        get { self[ChogumiRouterKey.self] }
        set { self[ChogumiRouterKey.self] = newValue }
    }
}
