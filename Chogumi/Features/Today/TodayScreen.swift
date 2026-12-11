import ChogumiModel
import ChogumiUI
import SwiftUI

/// 「今日」根标签页（无顶栏大标题，待看竖版卡片置顶 + 横向连续轴线追更时间表 + 继续 + 也在进行 + 好友在看）。
struct TodayScreen: View {
    let container: AppContainer
    let router: AppRouter

    @State private var viewModel: TodayViewModel
    @State private var scrollStore = ChogumiWheelPagerScrollStore<Int>()
    @State private var retapTracker = ChogumiRootTabRetapTracker()
    @State private var retapRefreshGeneration: UInt64 = 0
    @State private var retapRefreshFeedbackTick: UInt64 = 0
    #if DEBUG
    private let sessionOverride: SessionState?
    #endif

    init(container: AppContainer, router: AppRouter) {
        self.container = container
        self.router = router
        self._viewModel = State(initialValue: TodayViewModel(container: container))
        #if DEBUG
        self.sessionOverride = nil
        #endif
    }

    #if DEBUG
    /// 供 `#Preview` 注入确定性夹具状态与模拟登录态。
    init(
        previewModel: TodayViewModel,
        container: AppContainer,
        router: AppRouter,
        sessionOverride: SessionState? = nil
    ) {
        self.container = container
        self.router = router
        self._viewModel = State(initialValue: previewModel)
        self.sessionOverride = sessionOverride
    }
    #endif

    private var effectiveSessionState: SessionState {
        #if DEBUG
        sessionOverride ?? container.sessionState
        #else
        container.sessionState
        #endif
    }

    private var showFriendsSection: Bool {
        let features = container.resolvedFeatures
        return features.community && features.friendMarks
    }

    private var coverQuality: CoverQuality {
        container.preferences?.coverQuality ?? .default
    }

    var body: some View {
        @Bindable var bindableViewModel = viewModel

        stageContent
            .navigationTitle(Text(verbatim: "今日"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(removing: .title)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    TodayLeadingAvatarButton(
                        rawAvatarURL: container.currentUserProfile.valueOrNil?.avatarURL,
                        hasUnread: container.isCommunityEnabled && container.unreadCount > 0,
                        action: openSidebar
                    )
                }
                .sharedBackgroundVisibility(.hidden)

                ToolbarItem(placement: .topBarTrailing) {
                    TodayTrailingCalendarButton(action: openFullSchedule)
                }
            }
            .collectionEditSheet(
                target: $bindableViewModel.editTarget,
                container: container,
                onCommitted: handleCollectionSheetCommitted
            )
            .task {
                await viewModel.observeWhileVisible()
            }
            .onChange(of: effectiveSessionState, initial: true) { previousState, nextState in
                if previousState != nextState {
                    scrollStore.resetAll()
                    retapTracker.resetTapHistory()
                    retapTracker.finishRefreshing()
                }
                viewModel.syncSessionState(nextState, showFriends: showFriendsSection)
            }
            .onChange(of: router.rootTabRetapEvent) { _, event in
                guard event?.tab == .today else { return }
                handleTabRetap()
            }
            .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.55), trigger: retapRefreshFeedbackTick)
            .onChange(of: showFriendsSection, initial: true) { _, nextVisible in
                viewModel.syncFriendsVisibility(nextVisible)
            }
            .onChange(of: container.appTime.today) { _, _ in
                viewModel.recomputeFromLocalSnapshot()
            }
            .onChange(of: container.preferences?.toWatchLimit) { _, _ in
                viewModel.recomputeFromLocalSnapshot()
            }
    }

    @ViewBuilder
    private var stageContent: some View {
        switch effectiveSessionState {
        case .initializing:
            PageStateScrollStage(canvasColor: ChogumiColors.canvas) {
                PageStatusView(state: PageState<Never>.initializing)
            }

        case .unauthenticated:
            PageStateScrollStage(canvasColor: ChogumiColors.canvas) {
                PageStatusView(
                    state: PageState<Never>.unauthenticated(
                        PageStateCopy(
                            title: "记录今天的追番节奏",
                            message: SignInPrompt.defaultMessage,
                            primaryActionTitle: SignInPrompt.defaultActionTitle
                        )
                    ),
                    onPrimaryAction: requestLogin
                )
            }

        case .initializationError:
            PageStateScrollStage(canvasColor: ChogumiColors.canvas) {
                PageStatusView(
                    state: resolvePageFailure(from: .storage) as PageState<Never>,
                    onPrimaryAction: retrySessionInitialization
                )
            }

        case .authenticated:
            authenticatedContent
        }
    }

    @ViewBuilder
    private var authenticatedContent: some View {
        switch viewModel.progressLoad {
        case .pending:
            ScrollView(.vertical) {
                TodaySkeletonView()
                    .padding(.top, ChogumiSpacing.xs)
                    .padding(.bottom, ChogumiSpacing.xl)
            }
            .scrollEdgeEffectStyle(.soft, for: .top)
            .chogumiCanvasBackground()

        case .failed(let failure):
            PageStateScrollStage(
                canvasColor: ChogumiColors.canvas,
                onRefresh: refreshFromStage
            ) {
                PageStatusView(
                    state: resolvePageFailure(from: failure) as PageState<Never>,
                    onPrimaryAction: {
                        handleInitialFailureAction(for: failure)
                    }
                )
            }

        case .ready(let sections, _):
            if sections.isEmpty {
                PageStateScrollStage(
                    canvasColor: ChogumiColors.canvas,
                    onRefresh: refreshFromStage
                ) {
                    PageStatusView(
                        state: PageState<Never>.empty(
                            PageStateCopy(
                                title: "暂无在看记录",
                                message: "去探索发现感兴趣的作品，或通过全站搜索添加正在追的番剧与书籍。",
                                wireframeStyle: .card,
                                primaryActionTitle: "打开全站搜索"
                            )
                        ),
                        onPrimaryAction: openGlobalSearch
                    )
                }
            } else {
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: ChogumiSpacing.xl) {
                        if !sections.toWatch.isEmpty {
                            TodayToWatchSectionView(
                                items: sections.toWatch,
                                pendingVisuals: viewModel.pendingVisuals,
                                coverQuality: coverQuality,
                                markOrigin: viewModel.markOrigin,
                                container: container,
                                router: router,
                                collectionTypeProvider: { viewModel.resolvedCollectionType(for: $0) },
                                onOpenSubject: openSubject,
                                onEditSubject: viewModel.openCollectionSheet(for:),
                                onAdvance: viewModel.advanceProgress(for:),
                                onMarkFinished: viewModel.markFinished(for:)
                            )
                        }

                        if !sections.scheduleGroups.isEmpty {
                            TodayScheduleTimelineView(
                                groups: sections.scheduleGroups,
                                coverQuality: coverQuality,
                                markOrigin: viewModel.markOrigin,
                                container: container,
                                router: router,
                                collectionTypeProvider: { viewModel.resolvedCollectionType(for: $0) },
                                onOpenSubject: openSubject,
                                onEditSubject: viewModel.openCollectionSheet(for:)
                            )
                        }

                        if !sections.continueItems.isEmpty || sections.continueCollapsed {
                            TodayContinueSectionView(
                                items: sections.continueItems,
                                chips: sections.continueChips,
                                selectedFilter: sections.continueFilter,
                                isCollapsed: sections.continueCollapsed,
                                pendingVisuals: viewModel.pendingVisuals,
                                coverQuality: coverQuality,
                                markOrigin: viewModel.markOrigin,
                                container: container,
                                router: router,
                                collectionTypeProvider: { viewModel.resolvedCollectionType(for: $0) },
                                onSelectFilter: viewModel.selectContinueFilter(_:),
                                onOpenProgress: openContinueProgress(subjectType:),
                                onOpenSubject: openSubject,
                                onEditCollection: viewModel.openCollectionSheet(for:),
                                onAdvance: viewModel.advanceProgress(for:),
                                onMarkFinished: viewModel.markFinished(for:)
                            )
                        }

                        if !sections.doingItems.isEmpty {
                            TodayAlsoDoingSectionView(
                                items: sections.doingItems,
                                coverQuality: coverQuality,
                                markOrigin: viewModel.markOrigin,
                                container: container,
                                router: router,
                                collectionTypeProvider: { viewModel.resolvedCollectionType(for: $0) },
                                onOpenSubject: openSubject,
                                onEditCollection: viewModel.openCollectionSheet(for:)
                            )
                        }

                        if showFriendsSection {
                            TodayFriendsSectionView(
                                friendsLoad: viewModel.friendsLoad,
                                coverQuality: coverQuality,
                                markOrigin: viewModel.markOrigin,
                                container: container,
                                router: router,
                                collectionTypeProvider: {
                                    viewModel.resolvedCollectionType(for: $0, fallback: nil)
                                },
                                onOpenFriendsFeed: openFriendsFeed,
                                onOpenSubject: openSubject,
                                onEditSubject: viewModel.openCollectionSheet(for:),
                                onRetry: viewModel.retryFriends
                            )
                        }
                    }
                    .padding(.top, ChogumiSpacing.xs)
                    .padding(.bottom, ChogumiSpacing.xl)
                }
                .scrollEdgeEffectStyle(.soft, for: .top)
                .chogumiWheelPagerScrollPosition(store: scrollStore, item: 0)
                .refreshable {
                    await viewModel.refresh()
                }
                .chogumiCanvasBackground()
            }
        }
    }

    // MARK: - 路由与状态动作辅助

    private func openSidebar() {
        router.isSidebarOpen = true
    }

    private func openFullSchedule() {
        router.push(.calendar, on: .today)
    }

    private func openFriendsFeed() {
        router.openCircle(channel: .timeline)
    }

    private func openGlobalSearch() {
        router.openSearch()
    }

    private func openContinueProgress(subjectType: SubjectType?) {
        router.openProgress(subjectType: subjectType, collectionType: .doing)
    }

    private func openSubject(_ subjectId: Int) {
        router.openSubject(id: subjectId)
    }

    private func requestLogin() {
        container.requestLogin()
    }

    private func retrySessionInitialization() {
        Task {
            await container.retrySessionInitialization()
        }
    }

    private func handleInitialFailureAction(for failure: Failure) {
        if failure == .rejected(.webLoginRequired) || failure == .notLoggedIn {
            container.requestLogin()
        } else {
            viewModel.triggerReload(refresh: true)
        }
    }

    private func handleCollectionSheetCommitted() {
        viewModel.recomputeFromLocalSnapshot()
    }

    private func handleTabRetap() {
        guard !router.isSidebarOpen,
              viewModel.editTarget == nil,
              case .authenticated = effectiveSessionState else {
            return
        }
        let action = retapTracker.resolve(isScrolledDown: scrollStore.isScrolledDown(for: 0))
        switch action {
        case .ignore:
            return
        case .scrollToTop:
            scrollStore.scrollToTop(for: 0, animated: true)
        case .scrollToTopAndRefresh:
            scrollStore.scrollToTop(for: 0, animated: true)
            triggerTabRetapRefresh()
        case .refresh:
            triggerTabRetapRefresh()
        }
    }

    private func triggerTabRetapRefresh() {
        retapRefreshGeneration &+= 1
        let generation = retapRefreshGeneration
        retapRefreshFeedbackTick &+= 1
        Task {
            defer {
                if retapRefreshGeneration == generation {
                    retapTracker.finishRefreshing()
                }
            }
            await viewModel.refresh()
        }
    }

    private var refreshFromStage: @Sendable () async -> Void {
        let model = viewModel
        return { @MainActor in
            await model.refresh()
        }
    }
}

// MARK: - Previews

#if DEBUG
@MainActor
private enum TodayPreviewFixtures {
    static let signedInAccount = SignedInAccount(userId: 800001, username: "chogumi")
    static let today = BangumiSite.CalendarDay(year: 2026, month: 11, day: 25, isoWeekday: 3)

    static func makeFullPreviewModel(container: AppContainer) -> TodayViewModel {
        let frieren = SubjectBo(
            id: 425998,
            type: .anime,
            name: "Sousou no Frieren 2nd Season",
            nameCn: "葬送的芙莉莲 第二季",
            eps: 28
        )
        let meshi = SubjectBo(
            id: 490002,
            type: .anime,
            name: "Dungeon Meshi 2nd Season",
            nameCn: "迷宫饭 第二季",
            eps: 24
        )
        let dandadan = SubjectBo(
            id: 490003,
            type: .anime,
            name: "Dandadan 2nd Season",
            nameCn: "胆大党 第二季",
            eps: 12
        )
        let kusuriya = SubjectBo(
            id: 490004,
            type: .anime,
            name: "Kusuriya no Hitorigoto 2nd Season",
            nameCn: "药屋少女的呢喃 第二季",
            eps: 48
        )
        let bebop = SubjectBo(
            id: 253,
            type: .anime,
            name: "Cowboy Bebop",
            nameCn: "星际牛仔",
            eps: 26
        )
        let meshiManga = SubjectBo(
            id: 115792,
            type: .book,
            name: "Dungeon Meshi",
            nameCn: "迷宫饭 漫画原著",
            eps: 97,
            volumes: 14
        )
        let zelda = SubjectBo(
            id: 338785,
            type: .game,
            name: "The Legend of Zelda: Tears of the Kingdom",
            nameCn: "塞尔达传说 王国之泪"
        )
        let bocchiOST = SubjectBo(
            id: 410021,
            type: .music,
            name: "结束乐队 精选专辑",
            nameCn: "团结Band 原声集"
        )

        let frierenEps = (1...14).map { idx in
            EpisodeBo(
                id: 1000 + idx,
                subjectId: frieren.id,
                type: EpisodeType.normal,
                name: "EP \(idx)",
                sort: Double(idx),
                ep: Double(idx),
                airdate: idx <= 13 ? "2026-11-24" : "2026-11-25"
            )
        }
        let meshiEps = (1...9).map { idx in
            EpisodeBo(
                id: 2000 + idx,
                subjectId: meshi.id,
                type: EpisodeType.normal,
                name: "EP \(idx)",
                sort: Double(idx),
                ep: Double(idx),
                airdate: idx <= 8 ? "2026-11-23" : "2026-11-26"
            )
        }
        let dandadanEps = (1...9).map { idx in
            EpisodeBo(
                id: 3000 + idx,
                subjectId: dandadan.id,
                type: EpisodeType.normal,
                name: "EP \(idx)",
                sort: Double(idx),
                ep: Double(idx),
                airdate: idx <= 8 ? "2026-11-18" : "2026-11-25"
            )
        }
        let kusuriyaEps = (1...20).map { idx in
            EpisodeBo(
                id: 4000 + idx,
                subjectId: kusuriya.id,
                type: EpisodeType.normal,
                name: "EP \(idx)",
                sort: Double(idx),
                ep: Double(idx),
                airdate: idx <= 19 ? "2026-11-20" : "2026-11-27"
            )
        }
        let bebopEps = (1...26).map { idx in
            EpisodeBo(
                id: 5000 + idx,
                subjectId: bebop.id,
                type: EpisodeType.normal,
                name: "Session \(idx)",
                sort: Double(idx),
                ep: Double(idx),
                airdate: "1998-10-24"
            )
        }

        let dayStart = today.startOfDayMillis
        let homeItems = [
            HomeProgressItemBo(subject: frieren, eps: frierenEps, updatedAtMillis: dayStart - 3_600_000),
            HomeProgressItemBo(subject: meshi, eps: meshiEps, updatedAtMillis: dayStart - 7_200_000),
            HomeProgressItemBo(subject: dandadan, eps: dandadanEps, updatedAtMillis: dayStart - 10_800_000),
            HomeProgressItemBo(subject: kusuriya, eps: kusuriyaEps, updatedAtMillis: dayStart - 14_400_000),
            HomeProgressItemBo(subject: meshiManga, eps: [], updatedAtMillis: dayStart - 18_000_000),
            HomeProgressItemBo(subject: bebop, eps: bebopEps, updatedAtMillis: dayStart - 86_400_000 * 25),
        ]

        let collections = [
            UserCollectionBo(subjectId: frieren.id, subjectType: .anime, type: .doing, epStatus: 12, updatedAtMillis: dayStart, subject: frieren),
            UserCollectionBo(subjectId: meshi.id, subjectType: .anime, type: .doing, epStatus: 6, updatedAtMillis: dayStart, subject: meshi),
            UserCollectionBo(subjectId: dandadan.id, subjectType: .anime, type: .doing, epStatus: 9, updatedAtMillis: dayStart, subject: dandadan),
            UserCollectionBo(subjectId: kusuriya.id, subjectType: .anime, type: .doing, epStatus: 19, updatedAtMillis: dayStart, subject: kusuriya),
            UserCollectionBo(subjectId: meshiManga.id, subjectType: .book, type: .doing, epStatus: 68, volStatus: 10, updatedAtMillis: dayStart - 1_000, subject: meshiManga),
            UserCollectionBo(subjectId: bebop.id, subjectType: .anime, type: .doing, epStatus: 14, updatedAtMillis: dayStart - 86_400_000 * 25, subject: bebop),
            UserCollectionBo(subjectId: zelda.id, subjectType: .game, type: .doing, updatedAtMillis: dayStart - 2_000, subject: zelda),
            UserCollectionBo(subjectId: bocchiOST.id, subjectType: .music, type: .doing, updatedAtMillis: dayStart - 3_000, subject: bocchiOST),
        ]

        var watchStates: [Int: [Int: EpisodeStatus]] = [:]
        watchStates[frieren.id] = Dictionary(uniqueKeysWithValues: (1...12).map { (1000 + $0, EpisodeStatus.done) })
        watchStates[meshi.id] = Dictionary(uniqueKeysWithValues: (1...6).map { (2000 + $0, EpisodeStatus.done) })
        watchStates[dandadan.id] = Dictionary(uniqueKeysWithValues: (1...9).map { (3000 + $0, EpisodeStatus.done) })
        watchStates[kusuriya.id] = Dictionary(uniqueKeysWithValues: (1...19).map { (4000 + $0, EpisodeStatus.done) })
        watchStates[bebop.id] = Dictionary(uniqueKeysWithValues: (1...14).map { (5000 + $0, EpisodeStatus.done) })

        let broadcasts: [Int: Int64] = [
            frieren.id: weeklyBroadcastStart(of: "R/2026-11-18T15:00:00Z/P7D")!,
            dandadan.id: weeklyBroadcastStart(of: "R/2026-11-18T16:26:00Z/P7D")!,
            meshi.id: weeklyBroadcastStart(of: "R/2026-11-19T13:30:00Z/P7D")!,
            kusuriya.id: weeklyBroadcastStart(of: "R/2026-11-20T14:00:00Z/P7D")!,
        ]

        let candidates = prepareTodaySectionCandidates(
            items: homeItems,
            collections: collections,
            watchStates: watchStates,
            today: today,
            broadcastStarts: broadcasts
        )
        let sections = resolveTodaySections(candidates: candidates, continueFilter: nil)

        let friendGroups = [
            FriendSubjectGroupBo(
                subject: frieren,
                latestCollectionType: .doing,
                latestUpdatedAtMillis: dayStart,
                friends: [
                    FriendUserBo(userId: 1, username: "mitsuha", nickname: "三叶", avatarURL: nil),
                    FriendUserBo(userId: 2, username: "kazuha", nickname: "万叶", avatarURL: nil),
                    FriendUserBo(userId: 3, username: "shiori", nickname: "诗织", avatarURL: nil),
                ]
            ),
            FriendSubjectGroupBo(
                subject: meshiManga,
                latestCollectionType: .doing,
                latestUpdatedAtMillis: dayStart - 5_000,
                friends: [
                    FriendUserBo(userId: 4, username: "marcille", nickname: "玛露希尔", avatarURL: nil),
                    FriendUserBo(userId: 5, username: "laios", nickname: "莱欧斯", avatarURL: nil),
                ]
            ),
        ]

        return TodayViewModel(
            container: container,
            previewProgressLoad: .ready(sections, fromCache: true),
            previewCandidates: candidates,
            previewFriendsLoad: .ready(friendGroups, fromCache: false)
        )
    }
}

#Preview("Today - Full Content") {
    let container = AppContainer()
    let router = AppRouter(initialTab: .today, isAuthenticated: true)
    let model = TodayPreviewFixtures.makeFullPreviewModel(container: container)

    NavigationStack {
        TodayScreen(
            previewModel: model,
            container: container,
            router: router,
            sessionOverride: .authenticated(TodayPreviewFixtures.signedInAccount)
        )
    }
    .chogumiShellEnvironment(container: container, router: router)
}

#Preview("Today - First Load Skeleton") {
    let container = AppContainer()
    let router = AppRouter(initialTab: .today, isAuthenticated: true)
    let model = TodayViewModel(container: container, previewProgressLoad: .pending)

    NavigationStack {
        TodayScreen(
            previewModel: model,
            container: container,
            router: router,
            sessionOverride: .authenticated(TodayPreviewFixtures.signedInAccount)
        )
    }
    .chogumiShellEnvironment(container: container, router: router)
}

#Preview("Today - Empty State") {
    let container = AppContainer()
    let router = AppRouter(initialTab: .today, isAuthenticated: true)
    let model = TodayViewModel(container: container, previewProgressLoad: .ready(.empty, fromCache: false))

    NavigationStack {
        TodayScreen(
            previewModel: model,
            container: container,
            router: router,
            sessionOverride: .authenticated(TodayPreviewFixtures.signedInAccount)
        )
    }
    .chogumiShellEnvironment(container: container, router: router)
}

#Preview("Today - Guest State") {
    let container = AppContainer()
    let router = AppRouter(initialTab: .today, isAuthenticated: false)
    let model = TodayViewModel(container: container, previewProgressLoad: .pending)

    NavigationStack {
        TodayScreen(
            previewModel: model,
            container: container,
            router: router,
            sessionOverride: .unauthenticated
        )
    }
    .chogumiShellEnvironment(container: container, router: router)
}
#endif
