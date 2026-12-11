import ChogumiModel
import ChogumiNetwork
import ChogumiUI
import SwiftUI

// MARK: - 「圈子」主标签根视图（居中三槽循环滚轮 动态 / 小组 / 超展开 + 三频道全直铺顶部羽化出血 + 左上筛选菜单 + 底栏右侧独立撰写浮钮）

struct CircleScreen: View {
    let container: AppContainer
    let router: AppRouter
    let navigation: CircleNavigationActions

    @State private var circleModel: CircleViewModel
    @State private var timelineModel: TimelineViewModel
    @State private var topicComposer: GroupTopicComposerModel
    @State private var wheelController: ChogumiWheelSwipeController<CircleChannel>
    @State private var scrollStore = ChogumiWheelPagerScrollStore<CircleChannel>()
    @State private var retapTracker = ChogumiRootTabRetapTracker()
    @State private var retapRefreshGeneration: UInt64 = 0
    @State private var retapRefreshFeedbackTick: UInt64 = 0
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        container: AppContainer,
        router: AppRouter,
        navigation: CircleNavigationActions
    ) {
        self.container = container
        self.router = router
        self.navigation = navigation
        let initialCircle = CircleViewModel(container: container)
        let initialTimeline = TimelineViewModel(container: container)
        self._circleModel = State(initialValue: initialCircle)
        self._timelineModel = State(initialValue: initialTimeline)
        self._topicComposer = State(initialValue: GroupTopicComposerModel(container: container))
        self._wheelController = State(
            initialValue: ChogumiWheelSwipeController(initialSelection: initialCircle.activeChannel)
        )
    }

    #if DEBUG
    init(
        previewCircleModel: CircleViewModel,
        previewTimelineModel: TimelineViewModel,
        router: AppRouter,
        navigation: CircleNavigationActions = .noop
    ) {
        self.container = previewCircleModel.container
        self.router = router
        self.navigation = navigation
        self._circleModel = State(initialValue: previewCircleModel)
        self._timelineModel = State(initialValue: previewTimelineModel)
        self._topicComposer = State(initialValue: GroupTopicComposerModel(container: previewCircleModel.container))
        self._wheelController = State(
            initialValue: ChogumiWheelSwipeController(initialSelection: previewCircleModel.activeChannel)
        )
    }
    #endif

    private var isSwipeEnabled: Bool {
        !router.isSidebarOpen
            && !timelineModel.isDetailPresented
            && !timelineModel.isStatusComposerPresented
            && !topicComposer.isPresented
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            ChogumiWheelPagerStage(
                items: CircleChannel.allCases,
                currentItem: circleModel.activeChannel,
                controller: wheelController,
                wrapsAround: true,
                isSwipeEnabled: isSwipeEnabled,
                drawsCanvasBackground: true,
                onCommitSelection: { nextChannel in
                    circleModel.activeChannel = nextChannel
                }
            ) { channel in
                channelPage(for: channel)
            }

            if let mutedGroup = circleModel.undoMutedGroup {
                undoMuteBanner(for: mutedGroup)
                    .padding(.horizontal, CommunityLayoutMetrics.horizontalMargin)
                    .padding(.bottom, ChogumiControlMetrics.noticeDefaultBottomInset)
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .move(edge: .bottom).combined(with: .opacity)
                    )
            }
        }
        .animation(
            ChogumiMotion.resolved(
                circleModel.undoMutedGroup == nil ? ChogumiMotion.exit : ChogumiMotion.enter,
                reducedMotion: reduceMotion
            ),
            value: circleModel.undoMutedGroup?.name
        )
        .navigationTitle(Text(verbatim: "圈子"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                leadingFilterButton
            }

            ToolbarItem(placement: .principal) {
                WheelCapsulePicker(
                    items: CircleChannel.allCases,
                    selection: wheelController.wheelSelectionBinding { nextChannel in
                        circleModel.activeChannel = nextChannel
                    },
                    externalStepProgress: wheelController.wheelSwipeProgress,
                    accessibilityTitle: "圈子频道",
                    onReselectCurrent: handleActiveChannelRetap
                ) { channel in
                    channel.displayLabel
                }
            }
            .sharedBackgroundVisibility(.hidden)

            ToolbarItem(placement: .topBarTrailing) {
                trailingActionButton
            }
        }
        .sheet(
            isPresented: $topicComposer.isPresented,
            onDismiss: {
                topicComposer.handleSheetDismissed()
                if let createdId = topicComposer.consumeCreatedTopicId() {
                    navigation.onOpenTopic(.group, createdId, nil)
                }
            }
        ) {
            GroupTopicComposerSheet(
                model: topicComposer,
                container: container,
                onOpenAllGroups: navigation.onOpenAllGroups,
                onRetryJoinedGroups: {
                    circleModel.retryJoinedGroups()
                },
                onTopicCreated: { _, _ in
                    circleModel.reloadFeedsAfterPublish()
                },
                onTopicMaybeCreated: { _ in
                    circleModel.reloadFeedsAfterPublish()
                }
            )
        }
        .task {
            applyPendingChannelIfNeeded()
            activateChannel(circleModel.activeChannel)
        }
        .onAppear {
            applyPendingChannelIfNeeded()
            circleModel.refreshJoinedGroupsQuietly()
        }
        .onChange(of: router.pendingCircleChannel) { _, _ in
            applyPendingChannelIfNeeded()
        }
        .onChange(of: router.circleComposeRequestToken) { _, newToken in
            guard newToken != nil else { return }
            router.consumeCircleComposeRequest()
            handleDetachedComposeRequest()
        }
        .onChange(of: circleModel.activeChannel) { _, nextChannel in
            retapTracker.resetTapHistory()
            retapTracker.finishRefreshing()
            activateChannel(nextChannel)
        }
        .onChange(of: router.rootTabRetapEvent) { _, event in
            guard event?.tab == .circle else { return }
            handleActiveChannelRetap()
        }
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.55), trigger: retapRefreshFeedbackTick)
        .onChange(of: circleModel.orderedMyGroups) { _, _ in
            syncAvailableGroupsToComposer()
        }
        .onChange(of: circleModel.joinedGroupsLoad) { _, _ in
            syncAvailableGroupsToComposer()
        }
        .onChange(of: container.accountSession) { previous, current in
            // 换号由应用壳重建页面。即将离屏的旧实例不替新账号请求首屏。
            guard let current, previous?.userId == current.userId else { return }
            circleModel.openChannel(circleModel.activeChannel)
        }
        .onChange(of: container.sessionState) { _, _ in
            timelineModel.handleSessionChange()
            topicComposer.handleSessionChange()
        }
        .onDisappear {
            timelineModel.flushDraftsOnDisappear()
            topicComposer.flushCurrentDraft()
        }
    }

    // MARK: - 顶栏左上筛选菜单（纯语义图标）与右上我的帖子

    @ViewBuilder
    private var leadingFilterButton: some View {
        switch circleModel.activeChannel {
        case .timeline:
            let effectiveScope = timelineModel.effectiveFeedScope
            let isFiltered = TimelineFeedScope.shouldHighlightFilterIcon(
                effectiveScope: effectiveScope,
                filter: timelineModel.filter,
                isAuthenticated: container.isAuthenticated
            )
            Menu {
                Section {
                    Picker("动态范围", selection: Binding(
                        get: { timelineModel.effectiveFeedScope },
                        set: { nextScope in
                            let willSwitchImmediately = nextScope == .all || container.isAuthenticated
                            withAnimation(ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion, allowCrossFade: false)) {
                                timelineModel.selectFeedScope(nextScope)
                            }
                            if willSwitchImmediately {
                                scrollStore.scrollToTop(for: .timeline, animated: false)
                                retapTracker.resetTapHistory()
                            }
                        }
                    )) {
                        ForEach(TimelineFeedScope.allCases, id: \.self) { scope in
                            Text(verbatim: scope.displayLabel).tag(scope)
                        }
                    }
                } header: {
                    Text(verbatim: "动态范围")
                }

                Section {
                    Picker("动态分类", selection: Binding(
                        get: { timelineModel.filter },
                        set: { nextFilter in
                            withAnimation(ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion, allowCrossFade: false)) {
                                timelineModel.selectFilter(nextFilter)
                            }
                            scrollStore.scrollToTop(for: .timeline, animated: false)
                            retapTracker.resetTapHistory()
                        }
                    )) {
                        ForEach(TimelineFilter.allCases, id: \.self) { category in
                            Text(verbatim: category.displayLabel).tag(category)
                        }
                    }
                } header: {
                    Text(verbatim: "动态分类")
                }
            } label: {
                Image(systemName: "line.3.horizontal.decrease")
                    .foregroundStyle(isFiltered ? ChogumiColors.accent : ChogumiColors.inkPrimary)
            }
            .accessibilityLabel(Text(verbatim: "筛选动态：\(effectiveScope.displayLabel)，\(timelineModel.filter.displayLabel)"))

        case .rakuen:
            let isFiltered = circleModel.rakuenFilter != .all
            Menu {
                Picker("超展开分类", selection: Binding(
                    get: { circleModel.rakuenFilter },
                    set: { nextFilter in
                        withAnimation(ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion, allowCrossFade: false)) {
                            circleModel.selectRakuenFilter(nextFilter)
                        }
                    }
                )) {
                    ForEach(RakuenFilter.allCases, id: \.self) { filter in
                        Text(verbatim: CommunityDisplayText.label(for: filter)).tag(filter)
                    }
                }
            } label: {
                Image(systemName: "line.3.horizontal.decrease")
                    .foregroundStyle(isFiltered ? ChogumiColors.accent : ChogumiColors.inkPrimary)
            }
            .accessibilityLabel(Text(verbatim: "筛选超展开：\(CommunityDisplayText.label(for: circleModel.rakuenFilter))"))

        case .groups:
            EmptyView()
        }
    }

    @ViewBuilder
    private var trailingActionButton: some View {
        if container.isAuthenticated {
            Button {
                navigation.onOpenMyTopics()
            } label: {
                Image(systemName: "doc.plaintext")
            }
            .accessibilityLabel(Text(verbatim: "我的帖子"))
        }
    }

    // MARK: - 三频道主体页面（均以根 ScrollView 直铺顶部实现羽化出血）

    @ViewBuilder
    private func channelPage(for channel: CircleChannel) -> some View {
        switch channel {
        case .timeline:
            TimelineFeedView(
                model: timelineModel,
                container: container,
                navigation: navigation,
                wheelScrollStore: scrollStore,
                isActiveChannel: circleModel.activeChannel == .timeline
            )

        case .groups:
            CircleGroupsChannelView(
                model: circleModel,
                container: container,
                navigation: navigation,
                scrollStore: scrollStore,
                fallbackOpenURL: { openURL($0) }
            )

        case .rakuen:
            CircleRakuenChannelView(
                model: circleModel,
                container: container,
                navigation: navigation,
                scrollStore: scrollStore,
                fallbackOpenURL: { openURL($0) }
            )
        }
    }

    private func activateChannel(_ channel: CircleChannel) {
        circleModel.openChannel(channel)
        if channel == .timeline {
            timelineModel.startIfNeeded()
        }
    }

    private func applyPendingChannelIfNeeded() {
        guard let target = router.consumePendingCircleChannel() else { return }
        if target == .timeline, container.isAuthenticated {
            timelineModel.selectFeedScope(.friends)
        }
        wheelController.syncExternalSelection(target)
        circleModel.activeChannel = target
        activateChannel(target)
    }

    private func handleActiveChannelRetap() {
        guard !router.isSidebarOpen,
              !timelineModel.isDetailPresented,
              !timelineModel.isStatusComposerPresented,
              !topicComposer.isPresented else {
            return
        }
        let activeChannel = circleModel.activeChannel
        let action = retapTracker.resolve(isScrolledDown: scrollStore.isScrolledDown(for: activeChannel))
        switch action {
        case .ignore:
            return
        case .scrollToTop:
            scrollStore.scrollToTop(for: activeChannel, animated: true)
        case .scrollToTopAndRefresh:
            scrollStore.scrollToTop(for: activeChannel, animated: true)
            triggerActiveChannelRefresh(for: activeChannel)
        case .refresh:
            triggerActiveChannelRefresh(for: activeChannel)
        }
    }

    private func triggerActiveChannelRefresh(for channel: CircleChannel) {
        retapRefreshGeneration &+= 1
        let generation = retapRefreshGeneration
        retapRefreshFeedbackTick &+= 1
        let activeRakuenFilter = circleModel.rakuenFilter
        Task {
            defer {
                if retapRefreshGeneration == generation {
                    retapTracker.finishRefreshing()
                }
            }
            switch channel {
            case .timeline:
                await timelineModel.refreshActive()
            case .groups:
                await circleModel.refreshGroups()
            case .rakuen:
                await circleModel.refreshRakuen(filter: activeRakuenFilter)
            }
        }
    }

    private func syncAvailableGroupsToComposer() {
        let (isLoading, failure): (Bool, Failure?) = switch circleModel.joinedGroupsLoad {
        case .pending:
            (true, nil)
        case .failed(let loadFailure):
            (false, loadFailure)
        case .ready:
            (false, nil)
        }
        topicComposer.updateAvailableGroups(
            circleModel.orderedMyGroups ?? [],
            isLoading: isLoading,
            failure: failure
        )
    }

    private func handleDetachedComposeRequest() {
        switch circleModel.activeChannel {
        case .timeline:
            timelineModel.openStatusComposer()

        case .groups, .rakuen:
            openSelectableTopicComposer()
        }
    }

    private func openSelectableTopicComposer() {
        if case .failed = circleModel.joinedGroupsLoad {
            circleModel.retryJoinedGroups()
        } else if circleModel.orderedMyGroups == nil {
            circleModel.openChannel(.groups)
            if case .failed = circleModel.joinedGroupsLoad {
                circleModel.retryJoinedGroups()
            }
        }
        let (isLoading, failure): (Bool, Failure?) = switch circleModel.joinedGroupsLoad {
        case .pending:
            (true, nil)
        case .failed(let loadFailure):
            (false, loadFailure)
        case .ready:
            (false, nil)
        }
        topicComposer.openSelectable(
            availableGroups: circleModel.orderedMyGroups ?? [],
            isLoadingGroups: isLoading,
            groupsFailure: failure
        )
    }

    private func undoMuteBanner(for group: GroupSummaryBo) -> some View {
        let shape = ChogumiCornerShape(radius: ChogumiRadius.lg)
        return HStack(spacing: ChogumiSpacing.sm) {
            Image(systemName: "eye.slash")
                .font(ChogumiTypography.body.weight(.semibold))
                .foregroundStyle(ChogumiColors.inkSecondary)
                .accessibilityHidden(true)

            Text(verbatim: "已屏蔽「\(group.title)」的社区动态")
                .font(ChogumiTypography.meta)
                .foregroundStyle(ChogumiColors.inkPrimary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                circleModel.undoLastMute()
            } label: {
                SwiftUI.Label {
                    Text(verbatim: "撤销")
                } icon: {
                    Image(systemName: "arrow.uturn.backward")
                }
                .font(ChogumiTypography.actionCompact)
                .foregroundStyle(ChogumiColors.accent)
                .padding(.horizontal, ChogumiSpacing.sm)
                .frame(minHeight: ChogumiControlMetrics.noticeBannerMinRetryHeight)
                .background(ChogumiColors.accentSoft, in: .capsule)
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, ChogumiSpacing.md)
        .padding(.trailing, ChogumiSpacing.xs)
        .padding(.vertical, ChogumiSpacing.sm)
        .glassEffect(.regular, in: shape)
        .overlay {
            shape.strokeBorder(
                ChogumiColors.strokeSubtle,
                lineWidth: ChogumiControlMetrics.strokeHairlineWidth
            )
        }
    }
}

// MARK: - 小组频道（我加入的小组精简横轨 + 全站/已加入小组通栏新帖流）

private struct CircleGroupsChannelView: View {
    let model: CircleViewModel
    let container: AppContainer
    let navigation: CircleNavigationActions
    let scrollStore: ChogumiWheelPagerScrollStore<CircleChannel>
    let fallbackOpenURL: @MainActor (URL) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let feed = model.groupFeed

        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 0) {
                myGroupsDockSection

                CommunityHairlineDivider(
                    leadingInset: CommunityLayoutMetrics.horizontalMargin,
                    trailingInset: CommunityLayoutMetrics.horizontalMargin
                )

                if feed.isLoading && feed.items.isEmpty {
                    CommunityTopicSkeletonListView()
                } else if let failure = feed.error, feed.items.isEmpty {
                    PageStatusView(
                        state: resolvePageFailure(from: failure) as PageState<Never>,
                        onPrimaryAction: { model.retryGroups() }
                    )
                    .padding(.top, ChogumiSpacing.xl)
                } else if feed.isConfirmedEmpty {
                    EmptyWireframeView(
                        style: .list,
                        title: "暂无小组讨论",
                        message: "去全部小组逛逛，加入感兴趣的小组吧。",
                        actionTitle: "浏览全部小组",
                        action: navigation.onOpenAllGroups
                    )
                    .padding(.top, ChogumiSpacing.xl)
                } else {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(feed.items.enumerated()), id: \.element.id) { index, topic in
                            if index > 0 {
                                CommunityHairlineDivider()
                            }
                            CommunityTopicRowView(
                                topic: topic,
                                kind: .posts,
                                container: container,
                                onOpenTopic: {
                                    navigation.openRawURL(topic.webURL, fallbackOpenURL: fallbackOpenURL)
                                },
                                onOpenAuthor: navigation.onOpenUser,
                                onOpenGroup: navigation.onOpenGroup,
                                onMuteGroup: { group in
                                    model.muteGroup(group)
                                },
                                onOpenExternalURL: navigation.onOpenExternalURL
                            )
                        }

                        ChogumiPaginationFooter(
                            list: feed,
                            endText: "已经到底了",
                            automaticallyLoads: model.activeChannel == .groups,
                            onLoadMore: { model.loadMoreGroups() }
                        )
                    }
                }
            }
            .animation(
                ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion, allowCrossFade: false),
                value: model.mutedGroupNames
            )
            .padding(.bottom, ChogumiSpacing.xxl)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .chogumiWheelPagerScrollPosition(store: scrollStore, item: .groups)
        .refreshable {
            await model.refreshGroups()
        }
    }

    @ViewBuilder
    private var myGroupsDockSection: some View {
        if container.isAuthenticated {
            switch model.joinedGroupsLoad {
            case .pending:
                myGroupsDockSkeleton

            case .ready:
                if let groups = model.orderedMyGroups, !groups.isEmpty {
                    myGroupsHorizontalRail(groups: groups)
                } else {
                    quietAllGroupsEntryStrip
                }

            case .failed:
                quietAllGroupsEntryStrip
            }
        } else {
            quietAllGroupsEntryStrip
        }
    }

    private func myGroupsHorizontalRail(groups: [GroupSummaryBo]) -> some View {
        let pinnedSet = model.pinnedGroupNameSet

        return ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: ChogumiSpacing.sm) {
                ForEach(groups) { group in
                    let isPinned = pinnedSet.contains(group.name)
                    Button {
                        navigation.onOpenGroup(group.name)
                    } label: {
                        VStack(spacing: ChogumiSpacing.xs) {
                            ChogumiGroupIconView(
                                rawURL: group.icon,
                                title: group.title,
                                seedKey: group.name,
                                size: CommunityLayoutMetrics.dockIconSize,
                                cornerRadius: CommunityLayoutMetrics.dockIconRadius,
                                isPinned: isPinned
                            )

                            Text(verbatim: group.title)
                                .font(ChogumiTypography.badge)
                                .foregroundStyle(ChogumiColors.inkSecondary)
                                .lineLimit(1)
                                .frame(width: CommunityLayoutMetrics.dockTileWidth)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button {
                            model.togglePin(group: group)
                        } label: {
                            SwiftUI.Label {
                                Text(verbatim: isPinned ? "取消置顶" : "置顶小组")
                            } icon: {
                                Image(systemName: isPinned ? "pin.slash" : "pin")
                            }
                        }

                        Button {
                            navigation.onOpenGroup(group.name)
                        } label: {
                            SwiftUI.Label {
                                Text(verbatim: "进入小组")
                            } icon: {
                                Image(systemName: "arrow.right.circle")
                            }
                        }
                    }
                }

                // 尾随「全部小组」入口磁贴
                Button(action: navigation.onOpenAllGroups) {
                    VStack(spacing: ChogumiSpacing.xs) {
                        let shape = ChogumiCornerShape(radius: CommunityLayoutMetrics.dockIconRadius)
                        ZStack {
                            shape.fill(ChogumiColors.surface)
                            Image(systemName: "square.grid.2x2")
                                .font(ChogumiTypography.sectionTitle)
                                .foregroundStyle(ChogumiColors.inkSecondary)
                        }
                        .frame(
                            width: CommunityLayoutMetrics.dockIconSize,
                            height: CommunityLayoutMetrics.dockIconSize
                        )
                        .overlay {
                            shape.strokeBorder(
                                ChogumiColors.strokeSubtle,
                                lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                            )
                        }

                        Text(verbatim: "全部小组")
                            .font(ChogumiTypography.badge)
                            .foregroundStyle(ChogumiColors.inkSecondary)
                            .lineLimit(1)
                            .frame(width: CommunityLayoutMetrics.dockTileWidth)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, CommunityLayoutMetrics.horizontalMargin)
            .padding(.top, ChogumiSpacing.sm)
            .padding(.bottom, ChogumiSpacing.sm)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        .scrollEdgeEffectHidden(true, for: .all)
        .chogumiWheelSwipeExcluded()
    }

    private var myGroupsDockSkeleton: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: ChogumiSpacing.sm) {
                ForEach(0..<CommunityLayoutMetrics.dockSkeletonCount, id: \.self) { _ in
                    VStack(spacing: ChogumiSpacing.xs) {
                        ChogumiCornerShape(radius: CommunityLayoutMetrics.dockIconRadius)
                            .fill(ChogumiColors.skeletonFill)
                            .frame(
                                width: CommunityLayoutMetrics.dockIconSize,
                                height: CommunityLayoutMetrics.dockIconSize
                            )
                        Capsule()
                            .fill(ChogumiColors.skeletonFill.opacity(0.75))
                            .frame(width: 48, height: 10)
                    }
                    .frame(width: CommunityLayoutMetrics.dockTileWidth)
                }
            }
            .padding(.horizontal, CommunityLayoutMetrics.horizontalMargin)
            .padding(.vertical, ChogumiSpacing.sm)
        }
        .scrollIndicators(.hidden)
        .scrollDisabled(true)
        .scrollEdgeEffectHidden(true, for: .all)
        .accessibilityHidden(true)
    }

    private var quietAllGroupsEntryStrip: some View {
        Button(action: navigation.onOpenAllGroups) {
            HStack(spacing: ChogumiSpacing.sm) {
                Image(systemName: "square.grid.2x2")
                    .font(ChogumiTypography.body.weight(.medium))
                    .foregroundStyle(ChogumiColors.accent)
                    .accessibilityHidden(true)

                Text(verbatim: "浏览全部小组")
                    .font(ChogumiTypography.body.weight(.medium))
                    .foregroundStyle(ChogumiColors.inkPrimary)

                Spacer(minLength: 0)

                Image(systemName: "chevron.right")
                    .font(ChogumiTypography.badge.weight(.semibold))
                    .foregroundStyle(ChogumiColors.inkTertiary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, ChogumiSpacing.md)
            .padding(.vertical, ChogumiSpacing.sm)
            .background(ChogumiColors.surface, in: ChogumiCornerShape(radius: ChogumiRadius.md))
            .overlay {
                ChogumiCornerShape(radius: ChogumiRadius.md)
                    .strokeBorder(
                        ChogumiColors.strokeSubtle,
                        lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                    )
            }
            .padding(.horizontal, CommunityLayoutMetrics.horizontalMargin)
            .padding(.top, ChogumiSpacing.sm)
            .padding(.bottom, ChogumiSpacing.sm)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 超展开频道（左上顶栏 6 类筛选菜单 + 直铺通栏讨论流享顶部羽化出血）

private struct CircleRakuenChannelView: View {
    let model: CircleViewModel
    let container: AppContainer
    let navigation: CircleNavigationActions
    let scrollStore: ChogumiWheelPagerScrollStore<CircleChannel>
    let fallbackOpenURL: @MainActor (URL) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let activeFilter = model.rakuenFilter
        let feed = model.currentRakuenFeed
        let listKind = CommunityPresentation.topicListKind(for: activeFilter)

        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 0) {
                if feed.isLoading && feed.items.isEmpty {
                    CommunityTopicSkeletonListView(kind: listKind)
                } else if let failure = feed.error, feed.items.isEmpty {
                    PageStatusView(
                        state: resolvePageFailure(from: failure) as PageState<Never>,
                        onPrimaryAction: { model.retryRakuen(filter: activeFilter) }
                    )
                    .padding(.top, ChogumiSpacing.xl)
                } else if feed.isConfirmedEmpty {
                    EmptyWireframeView(
                        style: .list,
                        title: "暂无超展开讨论",
                        message: "下拉刷新或切换其他分类看看吧。",
                        actionTitle: activeFilter == .all ? nil : "查看全部超展开",
                        action: activeFilter == .all ? nil : { @MainActor in
                            if reduceMotion {
                                model.selectRakuenFilter(.all)
                            } else {
                                withAnimation(ChogumiMotion.tapPlace) {
                                    model.selectRakuenFilter(.all)
                                }
                            }
                        }
                    )
                    .padding(.top, ChogumiSpacing.xl)
                } else {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(feed.items.enumerated()), id: \.element.id) { index, topic in
                            if index > 0 {
                                CommunityHairlineDivider()
                            }
                            CommunityTopicRowView(
                                topic: topic,
                                kind: listKind,
                                rakuenFilter: activeFilter,
                                container: container,
                                onOpenTopic: {
                                    navigation.openRawURL(topic.webURL, fallbackOpenURL: fallbackOpenURL)
                                },
                                onOpenAuthor: navigation.onOpenUser,
                                onOpenGroup: navigation.onOpenGroup,
                                onMuteGroup: { group in
                                    model.muteGroup(group)
                                },
                                onOpenExternalURL: navigation.onOpenExternalURL
                            )
                        }

                        ChogumiPaginationFooter(
                            list: feed,
                            endText: CommunityPresentation.rakuenEndText(for: activeFilter),
                            automaticallyLoads: model.activeChannel == .rakuen,
                            onLoadMore: { model.loadMoreRakuen(filter: activeFilter) }
                        )
                    }
                }
            }
            .animation(
                ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion, allowCrossFade: false),
                value: model.mutedGroupNames
            )
            .animation(
                ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion, allowCrossFade: false),
                value: activeFilter
            )
            .padding(.bottom, ChogumiSpacing.xxl)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .chogumiWheelPagerScrollPosition(store: scrollStore, item: .rakuen)
        .refreshable {
            await model.refreshRakuen(filter: activeFilter)
        }
    }
}

#if DEBUG
#Preview("Circle - Groups Channel") {
    let container = AppContainer()
    let router = AppRouter(initialTab: .circle, isAuthenticated: true)
    let now = container.appTime.nowMillis
    let group1 = GroupSummaryBo(name: "boring", title: "靠谱人生茶话会", members: 112_840)
    let group2 = GroupSummaryBo(name: "anime", title: "动画讨论", members: 43_200)
    let sampleTopics = [
        CommunityTopicBo(
            key: "group-1",
            webURL: "https://bgm.tv/group/topic/1",
            title: "十月新番完结讨论：今年最打动你的演出镜头是哪一段？",
            source: .group(group1),
            author: UserBo(id: 101, username: "himmel", nickname: "辛美尔"),
            replies: 128,
            updatedAtMillis: now - 15 * 60_000
        ),
        CommunityTopicBo(
            key: "group-2",
            webURL: "https://bgm.tv/group/topic/2",
            title: "分享几本近期读完后劲很足的短篇漫画",
            source: .group(group2),
            author: UserBo(id: 102, username: "fern", nickname: "菲伦"),
            replies: 34,
            updatedAtMillis: now - 2 * 3_600_000
        ),
    ]
    let circleModel = CircleViewModel(
        previewContainer: container,
        activeChannel: .groups,
        joinedGroups: [group1, group2],
        pinnedGroupNames: ["boring"],
        groupFeed: PagedList(items: sampleTopics, isLoading: false)
    )
    let timelineModel = TimelineViewModel(previewContainer: container)

    NavigationStack {
        CircleScreen(
            previewCircleModel: circleModel,
            previewTimelineModel: timelineModel,
            router: router
        )
    }
}
#endif
