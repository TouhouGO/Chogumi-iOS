import ChogumiModel
import ChogumiNetwork
import ChogumiUI
import Foundation
import SwiftUI

/// 壳层导航目标注册表：将顶层 `AppTab` 根页面与全部 `AppRouteDestination` 二级子页映射解耦于 `MainShellView` 之外，
/// 并为后续 B3 业务页面留出按标签与目标注入的扩展插槽。
@MainActor
struct AppDestinationRegistry {
    typealias TabRootBuilder = @MainActor (AppTab, AppContainer, AppRouter) -> AnyView
    typealias DestinationBuilder = @MainActor (AppRouteDestination, AppContainer, AppRouter) -> AnyView

    private let customTabRoot: TabRootBuilder?
    private let customDestination: DestinationBuilder?
    /// 默认生产注册表恒为 `nil`，仅当测试或预览注入自定义构造闭包时生成唯一标识，避免每次父视图重绘误触发根宿主替换。
    let customIdentity: UUID?

    init(
        customTabRoot: TabRootBuilder? = nil,
        customDestination: DestinationBuilder? = nil
    ) {
        self.customTabRoot = customTabRoot
        self.customDestination = customDestination
        self.customIdentity = (customTabRoot != nil || customDestination != nil) ? UUID() : nil
    }

    @ViewBuilder
    func rootView(for tab: AppTab, container: AppContainer, router: AppRouter) -> some View {
        if let customTabRoot {
            customTabRoot(tab, container, router)
        } else {
            defaultRootView(for: tab, container: container, router: router)
        }
    }

    @ViewBuilder
    func destinationView(
        for destination: AppRouteDestination,
        on tab: AppTab? = nil,
        container: AppContainer,
        router: AppRouter
    ) -> some View {
        if let customDestination {
            customDestination(destination, container, router)
        } else {
            DestinationPushZoomHost(
                destination: destination,
                tab: tab ?? router.selectedTab,
                router: router
            ) {
                defaultDestinationView(for: destination, container: container, router: router)
            }
        }
    }

    @ViewBuilder
    private func defaultRootView(for tab: AppTab, container: AppContainer, router: AppRouter) -> some View {
        switch tab {
        case .today:
            TodayScreen(container: container, router: router)
        case .explore:
            ExploreScreen(container: container, router: router)
        case .progress:
            ProgressScreen(container: container, router: router)
        case .circle:
            CircleScreen(
                container: container,
                router: router,
                navigation: Self.makeCircleNavigationActions(router: router)
            )
        }
    }

    @ViewBuilder
    private func defaultDestinationView(
        for destination: AppRouteDestination,
        container: AppContainer,
        router: AppRouter
    ) -> some View {
        switch destination {
        case .subject(let id):
            DestinationIndexCollectHost(container: container) { openCollectIndex in
                SubjectDetailScreen(
                    subjectId: id,
                    container: container,
                    navigation: Self.makeSubjectNavigationActions(
                        container: container,
                        router: router,
                        onOpenCollectIndex: openCollectIndex
                    )
                )
            }

        case .subjectEpisodes(let subjectId):
            DestinationIndexCollectHost(container: container) { openCollectIndex in
                SubjectEpisodesScreen(
                    subjectId: subjectId,
                    container: container,
                    navigation: Self.makeSubjectNavigationActions(
                        container: container,
                        router: router,
                        onOpenCollectIndex: openCollectIndex
                    )
                )
            }

        case .subjectPeople(let subjectId, let initialGroup):
            DestinationIndexCollectHost(container: container) { openCollectIndex in
                SubjectPeopleScreen(
                    subjectId: subjectId,
                    initialGroup: initialGroup,
                    container: container,
                    navigation: Self.makeSubjectNavigationActions(
                        container: container,
                        router: router,
                        onOpenCollectIndex: openCollectIndex
                    )
                )
            }

        case .subjectRelations(let subjectId):
            DestinationIndexCollectHost(container: container) { openCollectIndex in
                SubjectRelationsScreen(
                    subjectId: subjectId,
                    container: container,
                    navigation: Self.makeSubjectNavigationActions(
                        container: container,
                        router: router,
                        onOpenCollectIndex: openCollectIndex
                    )
                )
            }

        case .subjectStats(let subjectId):
            DestinationIndexCollectHost(container: container) { openCollectIndex in
                SubjectStatsScreen(
                    subjectId: subjectId,
                    container: container,
                    navigation: Self.makeSubjectNavigationActions(
                        container: container,
                        router: router,
                        onOpenCollectIndex: openCollectIndex
                    )
                )
            }

        case .subjectReviews(let subjectId):
            DestinationIndexCollectHost(container: container) { openCollectIndex in
                SubjectReviewsScreen(
                    subjectId: subjectId,
                    container: container,
                    navigation: Self.makeSubjectNavigationActions(
                        container: container,
                        router: router,
                        onOpenCollectIndex: openCollectIndex
                    )
                )
            }

        case .subjectTopics(let subjectId):
            DestinationIndexCollectHost(container: container) { openCollectIndex in
                SubjectTopicsScreen(
                    subjectId: subjectId,
                    container: container,
                    navigation: Self.makeSubjectNavigationActions(
                        container: container,
                        router: router,
                        onOpenCollectIndex: openCollectIndex
                    )
                )
            }

        case .subjectIndexes(let subjectId):
            DestinationIndexCollectHost(container: container) { openCollectIndex in
                SubjectIndexesScreen(
                    subjectId: subjectId,
                    container: container,
                    navigation: Self.makeSubjectNavigationActions(
                        container: container,
                        router: router,
                        onOpenCollectIndex: openCollectIndex
                    )
                )
            }

        case .episode(let id, let focusPostId):
            DestinationIndexCollectHost(container: container) { openCollectIndex in
                EpisodeDiscussionScreen(
                    episodeId: id,
                    focusPostId: focusPostId,
                    container: container,
                    navigation: Self.makeSubjectNavigationActions(
                        container: container,
                        router: router,
                        onOpenCollectIndex: openCollectIndex
                    )
                )
            }

        case .mono(let type, let id, let sourceSubjectId):
            DestinationIndexCollectHost(container: container) { openCollectIndex in
                MonoScreen(
                    monoType: type,
                    id: id,
                    sourceSubjectId: sourceSubjectId,
                    container: container,
                    router: router,
                    onOpenCollectIndex: openCollectIndex
                )
            }

        case .calendar, .fullSchedule:
            CalendarScreen(container: container, router: router)

        case .searchBrowse(let context):
            SearchBrowseDestinationHost(
                context: context,
                container: container,
                router: router
            )
            .id(context.id)

        case .topic(let type, let id, let focusPostId):
            DestinationIndexCollectHost(container: container) { openCollectIndex in
                TopicScreen(
                    topicType: type,
                    topicId: id,
                    focusPostId: focusPostId,
                    container: container,
                    navigation: Self.makeReaderNavigationActions(
                        container: container,
                        router: router,
                        onOpenCollectIndex: openCollectIndex
                    )
                )
            }

        case .blog(let id, let focusPostId):
            DestinationIndexCollectHost(container: container) { openCollectIndex in
                BlogScreen(
                    blogId: id,
                    focusPostId: focusPostId,
                    container: container,
                    navigation: Self.makeReaderNavigationActions(
                        container: container,
                        router: router,
                        onOpenCollectIndex: openCollectIndex
                    )
                )
            }

        case .index(let id):
            DestinationIndexCollectHost(container: container) { openCollectIndex in
                IndexScreen(
                    indexId: id,
                    container: container,
                    navigation: Self.makeReaderNavigationActions(
                        container: container,
                        router: router,
                        onOpenCollectIndex: openCollectIndex
                    ),
                    onDeleted: {
                        router.pop()
                    }
                )
            }

        case .group(let name):
            GroupDetailScreen(
                groupName: name,
                container: container,
                navigation: Self.makeCircleNavigationActions(router: router)
            )

        case .allGroups:
            AllGroupsScreen(
                container: container,
                navigation: Self.makeCircleNavigationActions(router: router)
            )

        case .myTopics:
            MyTopicsScreen(
                container: container,
                navigation: Self.makeCircleNavigationActions(router: router)
            )

        case .user(let userKey):
            UserProfileScreen(
                userKey: userKey,
                container: container,
                router: router,
                navigation: Self.makeProfileNavigationActions(router: router)
            )

        case .userCollections(let userKey, let displayName, let initialDomain):
            UserCollectionsScreen(
                userKey: userKey,
                displayName: displayName,
                initialDomain: initialDomain,
                container: container,
                navigation: Self.makeProfileNavigationActions(router: router)
            )

        case .userTimeline(let userKey, let displayName):
            UserTimelineScreen(
                userKey: userKey,
                displayName: displayName,
                container: container,
                navigation: Self.makeProfileNavigationActions(router: router)
            )

        case .userFriends(let userKey, let displayName):
            UserFriendsScreen(
                userKey: userKey,
                displayName: displayName,
                container: container,
                navigation: Self.makeProfileNavigationActions(router: router)
            )

        case .userBlogs(let userKey, let displayName):
            UserBlogsScreen(
                userKey: userKey,
                displayName: displayName,
                container: container,
                navigation: Self.makeProfileNavigationActions(router: router)
            )

        case .userIndexes(let userKey, let displayName):
            UserIndexesScreen(
                userKey: userKey,
                displayName: displayName,
                container: container,
                navigation: Self.makeProfileNavigationActions(router: router)
            )

        case .userMonoCollections(let userKey, let displayName):
            UserMonoCollectionsScreen(
                userKey: userKey,
                displayName: displayName,
                container: container,
                navigation: Self.makeProfileNavigationActions(router: router)
            )

        case .userArchives(let kind):
            Self.archiveDestinationView(kind: kind, container: container, router: router)

        case .notifications:
            InboxScreen(
                initialTab: .notices,
                container: container,
                navigation: Self.makeMessagesNavigationActions(router: router)
            )
            .id(Self.sessionScopedViewId("notifications", container: container))

        case .dollars:
            DollarsScreen(container: container, navigation: Self.makeMessagesNavigationActions(router: router))
                .id(container.accountSession)

        case .pmInbox:
            InboxScreen(
                initialTab: .messages,
                container: container,
                navigation: Self.makeMessagesNavigationActions(router: router)
            )
            .id(Self.sessionScopedViewId("pmInbox", container: container))

        case .pmConversation(let id):
            PmConversationScreen(
                target: .conversation(id: id),
                container: container,
                navigation: Self.makeMessagesNavigationActions(router: router)
            )
            .id(Self.sessionScopedViewId("pmConversation:\(id)", container: container))

        case .pmPeerConversation(let username, let displayName):
            PmConversationScreen(
                target: .peer(username: username, displayName: displayName),
                container: container,
                navigation: Self.makeMessagesNavigationActions(router: router)
            )
            .id(Self.sessionScopedViewId("pmPeer:\(username)", container: container))

        case .settings:
            SettingsScreen(container: container, router: router)

        case .settingsSection(let section):
            switch section {
            case .appearance:
                SettingsAppearanceView(container: container)
            case .homeAndProgress:
                SettingsHomeProgressView(container: container)
            case .ratingsAndCommunity:
                SettingsRatingsCommunityView(container: container)
            case .contentFilter:
                SettingsContentFilterView(container: container)
            case .notifications:
                SettingsNotificationsView(container: container)
            }

        case .settingsNetwork:
            SettingsNetworkView(container: container)

        case .settingsUpdate:
            SettingsUpdateView(container: container)

        case .settingsAbout:
            SettingsAboutView(container: container)

        case .settingsMutedGroups:
            MutedGroupsSettingsView(
                container: container,
                onOpenGroup: { groupName in
                    router.openInAppRoute(.group(name: groupName))
                }
            )

        case .settingsBlockedUsers:
            BlockedUsersSettingsView(
                container: container,
                onOpenUser: { userKey in
                    router.openInAppRoute(.user(userKey: userKey))
                }
            )
        }
    }

    private static func sessionScopedViewId(_ prefix: String, container: AppContainer) -> String {
        switch container.sessionState {
        case .authenticated(let account):
            "\(prefix):user:\(account.userId)"
        case .unauthenticated:
            "\(prefix):guest"
        case .initializing:
            "\(prefix):init"
        case .initializationError:
            "\(prefix):error"
        }
    }

    @ViewBuilder
    private static func archiveDestinationView(
        kind: ArchiveSectionKind,
        container: AppContainer,
        router: AppRouter
    ) -> some View {
        switch container.sessionState {
        case .authenticated(let account):
            let userKey = container.currentUserProfile.valueOrNil.map {
                userKeyOf(username: $0.username, uid: $0.id)
            } ?? userKeyOf(username: account.username, uid: account.userId)
            let displayName = container.currentUserProfile.valueOrNil?.displayName ?? account.username
            let nav = makeProfileNavigationActions(router: router)
            let archiveViewId = "\(kind.rawValue):\(account.userId):\(userKey)"
            switch kind {
            case .collections:
                let initialDomain: ProfileShelfDomain = if let stats = container.currentUserProfile.valueOrNil?.subjectStats,
                                                           let mainType = CareerCardPresentation.mainType(from: stats) {
                    .subject(mainType)
                } else {
                    .subject(.anime)
                }
                UserCollectionsScreen(
                    userKey: userKey,
                    displayName: displayName,
                    initialDomain: initialDomain,
                    container: container,
                    navigation: nav
                )
                .id(archiveViewId)
            case .catalogs:
                UserIndexesScreen(userKey: userKey, displayName: displayName, container: container, navigation: nav)
                    .id(archiveViewId)
            case .characters:
                UserMonoCollectionsScreen(userKey: userKey, displayName: displayName, container: container, navigation: nav)
                    .id(archiveViewId)
            case .blogs:
                UserBlogsScreen(userKey: userKey, displayName: displayName, container: container, navigation: nav)
                    .id(archiveViewId)
            }

        case .initializing:
            PageStateScrollStage(canvasColor: ChogumiColors.canvas) {
                ProgressView()
            }
            .navigationTitle(Text(verbatim: kind.title))
            .navigationBarTitleDisplayMode(.inline)

        case .unauthenticated:
            PageStateScrollStage(canvasColor: ChogumiColors.canvas) {
                PageStatusView(
                    state: PageState<Never>.unauthenticated(
                        PageStateCopy(
                            title: "查看个人\(kind.title)",
                            message: "登录 bgm.tv 账号后即可管理你的\(kind.title)归档。",
                            primaryActionTitle: SignInPrompt.defaultActionTitle
                        )
                    ),
                    onPrimaryAction: { container.requestLogin() }
                )
            }
            .navigationTitle(Text(verbatim: kind.title))
            .navigationBarTitleDisplayMode(.inline)

        case .initializationError:
            PageStateScrollStage(canvasColor: ChogumiColors.canvas) {
                PageStatusView(
                    state: resolvePageFailure(from: .storage) as PageState<Never>,
                    onPrimaryAction: {
                        Task { await container.retrySessionInitialization() }
                    }
                )
            }
            .navigationTitle(Text(verbatim: kind.title))
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private static func makeProfileNavigationActions(router: AppRouter) -> ProfileNavigationActions {
        ProfileNavigationActions(
            onOpenSubject: { subjectId in
                router.openSubject(id: subjectId)
            },
            onOpenEpisode: { episodeId, focusPostId in
                router.openInAppRoute(.episode(id: episodeId, focusPostId: focusPostId))
            },
            onOpenGroup: { groupName in
                router.openInAppRoute(.group(name: groupName))
            },
            onOpenMono: { type, id in
                router.openMono(type: type, id: id)
            },
            onOpenUser: { userKey in
                router.openInAppRoute(.user(userKey: userKey))
            },
            onOpenTopic: { type, id, focusPostId in
                router.openInAppRoute(.topic(type: type, id: id, focusPostId: focusPostId))
            },
            onOpenBlog: { id, focusPostId in
                router.openInAppRoute(.blog(id: id, focusPostId: focusPostId))
            },
            onOpenIndex: { indexId in
                router.openInAppRoute(.index(id: indexId))
            },
            onOpenUserCollections: { userKey, displayName, initialDomain in
                router.push(.userCollections(userKey: userKey, displayName: displayName, initialDomain: initialDomain))
            },
            onOpenUserTimeline: { userKey, displayName in
                router.push(.userTimeline(userKey: userKey, displayName: displayName))
            },
            onOpenUserFriends: { userKey, displayName in
                router.push(.userFriends(userKey: userKey, displayName: displayName))
            },
            onOpenUserBlogs: { userKey, displayName in
                router.push(.userBlogs(userKey: userKey, displayName: displayName))
            },
            onOpenUserIndexes: { userKey, displayName in
                router.push(.userIndexes(userKey: userKey, displayName: displayName))
            },
            onOpenUserMono: { userKey, displayName in
                router.push(.userMonoCollections(userKey: userKey, displayName: displayName))
            },
            onOpenDirectMessage: { username, displayName in
                router.push(.pmPeerConversation(username: username, displayName: displayName))
            },
            onOpenSettings: {
                router.openSettings()
            },
            onOpenRoute: { route in
                router.openInAppRoute(route)
            }
        )
    }

    private static func makeMessagesNavigationActions(router: AppRouter) -> MessagesNavigationActions {
        MessagesNavigationActions(
            onOpenRoute: { route in
                router.openInAppRoute(route)
            },
            onOpenUser: { userKey in
                router.openInAppRoute(.user(userKey: userKey))
            },
            onOpenPmConversation: { id in
                router.push(.pmConversation(id: id))
            },
            onOpenPmPeer: { username, displayName in
                router.push(.pmPeerConversation(username: username, displayName: displayName))
            },
            onPop: {
                router.pop()
            }
        )
    }

    private static func makeCircleNavigationActions(router: AppRouter) -> CircleNavigationActions {
        CircleNavigationActions(
            onOpenSubject: { subjectId in
                router.openSubject(id: subjectId)
            },
            onOpenEpisode: { episodeId, focusPostId in
                router.openInAppRoute(.episode(id: episodeId, focusPostId: focusPostId))
            },
            onOpenGroup: { groupName in
                router.openInAppRoute(.group(name: groupName))
            },
            onOpenAllGroups: {
                router.openInAppRoute(.allGroups)
            },
            onOpenMyTopics: {
                router.push(.myTopics)
            },
            onOpenMono: { type, id in
                router.openMono(type: type, id: id)
            },
            onOpenUser: { userKey in
                router.openInAppRoute(.user(userKey: userKey))
            },
            onOpenTopic: { type, id, focusPostId in
                router.openInAppRoute(.topic(type: type, id: id, focusPostId: focusPostId))
            },
            onOpenBlog: { id, focusPostId in
                router.openInAppRoute(.blog(id: id, focusPostId: focusPostId))
            },
            onOpenIndex: { indexId in
                router.openInAppRoute(.index(id: indexId))
            },
            onOpenRoute: { route in
                router.openInAppRoute(route)
            }
        )
    }

    private static func makeReaderNavigationActions(
        container: AppContainer,
        router: AppRouter,
        onOpenCollectIndex: @escaping @MainActor @Sendable (IndexTarget) -> Void
    ) -> ReaderNavigationActions {
        ReaderNavigationActions(
            onOpenSubject: { subjectId in
                router.openSubject(id: subjectId)
            },
            onOpenEpisode: { episodeId, focusPostId in
                router.openInAppRoute(.episode(id: episodeId, focusPostId: focusPostId))
            },
            onOpenGroup: { groupName in
                router.openInAppRoute(.group(name: groupName))
            },
            onOpenMono: { type, id in
                router.openMono(type: type, id: id)
            },
            onOpenUser: { userKey in
                router.openInAppRoute(.user(userKey: userKey))
            },
            onOpenTopic: { type, id, focusPostId in
                router.openInAppRoute(.topic(type: type, id: id, focusPostId: focusPostId))
            },
            onOpenBlog: { id, focusPostId in
                router.openInAppRoute(.blog(id: id, focusPostId: focusPostId))
            },
            onOpenIndex: { indexId in
                router.openInAppRoute(.index(id: indexId))
            },
            onOpenCollectIndex: { target in
                container.makeLoginGate().run {
                    onOpenCollectIndex(target)
                }
            },
            onOpenRoute: { route in
                router.openInAppRoute(route)
            }
        )
    }

    private static func makeSubjectNavigationActions(
        container: AppContainer,
        router: AppRouter,
        onOpenCollectIndex: @escaping @MainActor @Sendable (IndexTarget) -> Void
    ) -> SubjectNavigationActions {
        SubjectNavigationActions(
            onOpenSubject: { subjectId in
                router.openSubject(id: subjectId)
            },
            onOpenEpisode: { episodeId, focusPostId in
                router.openInAppRoute(.episode(id: episodeId, focusPostId: focusPostId))
            },
            onOpenEpisodes: { subjectId in
                router.push(.subjectEpisodes(subjectId: subjectId))
            },
            onOpenPeople: { subjectId, initialGroup in
                router.push(.subjectPeople(subjectId: subjectId, initialGroup: initialGroup))
            },
            onOpenRelations: { subjectId in
                router.push(.subjectRelations(subjectId: subjectId))
            },
            onOpenStats: { subjectId in
                router.push(.subjectStats(subjectId: subjectId))
            },
            onOpenReviews: { subjectId in
                router.push(.subjectReviews(subjectId: subjectId))
            },
            onOpenTopics: { subjectId in
                router.push(.subjectTopics(subjectId: subjectId))
            },
            onOpenIndexes: { subjectId in
                router.push(.subjectIndexes(subjectId: subjectId))
            },
            onOpenMono: { type, id, sourceSubjectId in
                router.openMono(type: type, id: id, sourceSubjectId: sourceSubjectId)
            },
            onOpenUser: { userKey in
                router.openInAppRoute(.user(userKey: userKey))
            },
            onOpenTopic: { type, id, focusPostId in
                router.openInAppRoute(.topic(type: type, id: id, focusPostId: focusPostId))
            },
            onOpenBlog: { id, focusPostId in
                router.openInAppRoute(.blog(id: id, focusPostId: focusPostId))
            },
            onOpenIndex: { indexId in
                router.openInAppRoute(.index(id: indexId))
            },
            onOpenCollectIndex: { target in
                container.makeLoginGate().run {
                    onOpenCollectIndex(target)
                }
            },
            onOpenTagSearch: { criteria in
                router.openBrowseSearch(
                    initialCriteria: criteria,
                    initialTitle: criteria.defaultPinnedShelfTitle
                )
            },
            onOpenRoute: { route in
                router.openInAppRoute(route)
            }
        )
    }
}

private struct DestinationPushZoomHost<Content: View>: View {
    private let supportsCardZoom: Bool
    private let content: Content

    @State private var capturedStackDepth: Int
    @State private var capturedZoomSourceID: ChogumiTransitionSourceID?
    @Environment(\.chogumiTabZoomNamespace) private var tabZoomNamespace

    init(
        destination: AppRouteDestination,
        tab: AppTab,
        router: AppRouter,
        @ViewBuilder content: () -> Content
    ) {
        let resolvedDepth = router.resolvedStackDepth(for: destination, on: tab)
        self._capturedStackDepth = State(initialValue: resolvedDepth)
        self._capturedZoomSourceID = State(
            initialValue: router.pushZoomSource(
                for: destination,
                stackDepth: resolvedDepth,
                on: tab
            )
        )
        self.supportsCardZoom = switch destination {
        case .subject, .mono:
            true
        default:
            false
        }
        self.content = content()
    }

    var body: some View {
        let scopedContent = content.environment(\.chogumiZoomStackDepth, capturedStackDepth + 1)
        if supportsCardZoom {
            scopedContent.chogumiPushZoomDestination(
                sourceID: capturedZoomSourceID,
                in: tabZoomNamespace
            )
        } else {
            scopedContent
        }
    }
}

private struct SearchBrowseDestinationHost: View {
    let context: SearchLaunchContext
    let container: AppContainer
    let router: AppRouter

    @State private var queryText: String

    init(
        context: SearchLaunchContext,
        container: AppContainer,
        router: AppRouter
    ) {
        self.context = context
        self.container = container
        self.router = router
        self._queryText = State(initialValue: context.initialQuery)
    }

    var body: some View {
        SearchScreen(
            context: context,
            hostMode: .pushedBrowse,
            query: $queryText,
            container: container,
            router: router
        )
    }
}

private struct DestinationIndexCollectHost<Content: View>: View {
    let container: AppContainer
    @ViewBuilder let content: (@escaping @MainActor @Sendable (IndexTarget) -> Void) -> Content

    @State private var activeIndexTarget: IndexTarget?

    var body: some View {
        content { target in
            activeIndexTarget = target
        }
        .indexCollectSheet(target: $activeIndexTarget, container: container)
    }
}

// MARK: - 壳层头像原语与待接入标签占位页（遵循 iOS 26 顶栏与整页垂直居中状态机规范）

private enum RegistryAvatarMetrics {
    static let avatarPixelScale: CGFloat = 3
}

/// 跨壳层统一圆形头像视图：经 `@Environment(\.chogumiMediaURLResolver)` 解析头像地址（未注入时安全回退至 `BgmWeb.normalizeMediaURL`）并走 `CachedAsyncImage` 缓存加载。
struct ShellAvatarView: View {
    let rawURL: String?
    let size: CGFloat
    let placeholderSymbolFont: Font

    @Environment(\.chogumiMediaURLResolver) private var urlResolver

    init(
        rawURL: String?,
        size: CGFloat,
        placeholderSymbolFont: Font = ChogumiTypography.body
    ) {
        self.rawURL = rawURL
        self.size = size
        self.placeholderSymbolFont = placeholderSymbolFont
    }

    var body: some View {
        let maxPixelSize = max(48, Int(ceil(size * RegistryAvatarMetrics.avatarPixelScale)))
        let resolvedURL = urlResolver.portraitURL(raw: rawURL, quality: .default)
            ?? rawURL.flatMap(BgmWeb.normalizeMediaURL).flatMap(URL.init(string:))
        let placeholders = urlResolver.thumbnailURLs(for: rawURL)

        CachedAsyncImage(
            url: resolvedURL,
            placeholderCandidates: placeholders,
            maxPixelSize: maxPixelSize
        ) { image in
            image
                .resizable()
                .scaledToFill()
        } placeholder: {
            ZStack {
                ChogumiColors.surface
                Image(systemName: "person")
                    .font(placeholderSymbolFont)
                    .foregroundStyle(ChogumiColors.inkSecondary)
                    .accessibilityHidden(true)
            }
        }
        .frame(width: size, height: size)
        .clipShape(.circle)
        .overlay {
            Circle().strokeBorder(
                ChogumiColors.strokeSubtle,
                lineWidth: ChogumiControlMetrics.strokeBorderWidth
            )
        }
    }
}
