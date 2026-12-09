import ChogumiModel
import ChogumiNetwork
import ChogumiUI
import SwiftUI

// MARK: - 小组详情页（图标真实取色 y=0 氛围顶浴 + 纯图标顶栏加入钮 + 可折叠简介 + 通栏小组帖子 + 共享发帖弹窗）

struct GroupDetailScreen: View {
    let groupName: String
    let container: AppContainer
    let navigation: CircleNavigationActions

    @State private var model: GroupViewModel
    @State private var topicComposer: GroupTopicComposerModel
    @State private var titleTuck = ChogumiScrollTuckModel()
    @State private var washScroll = ChogumiAmbientWashScrollModel()
    @State private var ambientPalette: CoverAmbientPalette?
    @State private var isLeaveConfirmPresented = false
    @Namespace private var sheetTransitionNamespace
    @Environment(\.openURL) private var openURL
    @Environment(\.chogumiImageViewer) private var imageViewer

    private var composeSourceID: ChogumiTransitionSourceID {
        .sheetTrigger(surface: "groupDetail", id: "compose")
    }

    init(
        groupName: String,
        container: AppContainer,
        navigation: CircleNavigationActions = .noop
    ) {
        self.groupName = groupName
        self.container = container
        self.navigation = navigation
        self._model = State(initialValue: GroupViewModel(groupName: groupName, container: container))
        self._topicComposer = State(initialValue: GroupTopicComposerModel(container: container))
    }

    #if DEBUG
    init(
        previewModel: GroupViewModel,
        navigation: CircleNavigationActions = .noop
    ) {
        self.groupName = previewModel.groupName
        self.container = previewModel.container
        self.navigation = navigation
        self._model = State(initialValue: previewModel)
        self._topicComposer = State(initialValue: GroupTopicComposerModel(container: previewModel.container))
    }
    #endif

    private var effectivePalette: CoverAmbientPalette {
        if let ambientPalette {
            return ambientPalette
        }
        if let immediate = ChogumiGroupIconView.resolveImmediatePalette(
            rawURL: model.group?.summary.icon,
            resolver: container.mediaURLResolver
        ) {
            return immediate
        }
        return ChogumiGroupIconView.fallbackAmbientPalette(seedKey: groupName)
    }

    var body: some View {
        Group {
            if case .failed(let failure) = model.groupLoad,
               model.group == nil,
               model.topics.items.isEmpty {
                PageStateScrollStage(
                    canvasColor: ChogumiColors.canvas,
                    onRefresh: { await model.refreshAll() }
                ) {
                    PageStatusView(
                        state: resolvePageFailure(from: failure) as PageState<Never>,
                        onPrimaryAction: { model.retryAll() }
                    )
                }
            } else {
                contentScrollView
            }
        }
        .navigationTitle(
            Text(verbatim: ChogumiNavigationTitlePolicy.resolve(model.group?.summary.title ?? groupName, fallback: "小组详情"))
        )
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                if let group = model.group {
                    Text(
                        verbatim: ChogumiNavigationTitlePolicy.resolve(
                            group.summary.title,
                            fallback: ChogumiNavigationTitlePolicy.resolve(groupName, fallback: "小组详情")
                        )
                    )
                    .font(ChogumiTypography.navigationTitle)
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .lineLimit(1)
                    .chogumiScrollTuckTitle(model: titleTuck)
                } else {
                    Color.clear
                        .frame(width: 1, height: 1)
                        .accessibilityHidden(true)
                }
            }

            if let group = model.group {
                ToolbarItem(placement: .topBarTrailing) {
                    membershipToolbarButton(group: group)
                }

                ToolbarItem(placement: .topBarTrailing) {
                    moreToolbarMenu(group: group)
                }
            }
        }
        .alert(
            model.webFallbackPrompt?.title ?? "",
            isPresented: Binding(
                get: { model.webFallbackPrompt != nil },
                set: { if !$0 { model.webFallbackPrompt = nil } }
            ),
            presenting: model.webFallbackPrompt
        ) { prompt in
            Button("前往网页") {
                model.webFallbackPrompt = nil
                if let external = navigation.onOpenExternalURL {
                    external(prompt.url)
                } else {
                    openURL(prompt.url)
                }
            }
            Button("取消", role: .cancel) {
                model.webFallbackPrompt = nil
            }
        } message: { prompt in
            Text(verbatim: prompt.message)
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
                onTopicCreated: { _, _ in
                    model.reloadTopicsAfterPublish()
                },
                onTopicMaybeCreated: { _ in
                    model.reloadTopicsAfterPublish()
                }
            )
            .chogumiAnchoredSheetTransition(
                sourceID: composeSourceID,
                in: sheetTransitionNamespace
            )
        }
        .onChange(of: groupName) { _, _ in
            titleTuck.update(progress: 0)
            washScroll.update(scrollOffsetY: 0, maxTrackedOffset: 210)
        }
        .task(id: groupName) {
            model.startIfNeeded()
            topicComposer.refreshSavedDraftPresence(groupName: groupName)
        }
        .onChange(of: model.group?.summary.icon, initial: true) { _, nextIcon in
            if let hit = ChogumiGroupIconView.resolveImmediatePalette(
                rawURL: nextIcon,
                resolver: container.mediaURLResolver
            ) {
                ambientPalette = hit
            }
        }
        .onAppear {
            model.refreshGroupQuietly()
        }
        .onChange(of: container.accountSession) { previous, current in
            isLeaveConfirmPresented = false
            if let current, previous?.userId == current.userId { model.renewSession() }
        }
        .onChange(of: container.sessionState) { _, _ in
            topicComposer.handleSessionChange()
            topicComposer.refreshSavedDraftPresence(groupName: groupName)
        }
        .onDisappear {
            topicComposer.flushCurrentDraft()
        }
    }

    // MARK: - 主滚动区（外层视口 y=0 图标取色溶底 + 讨论列表 + 右下角发新帖液态玻璃钮）

    private var contentScrollView: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 0) {
                groupHeaderBlock

                if model.isMuted {
                    mutedRestoreBar
                        .padding(.horizontal, CommunityLayoutMetrics.horizontalMargin)
                        .padding(.bottom, ChogumiSpacing.sm)
                }

                CommunityHairlineDivider(leadingInset: 0, trailingInset: 0)

                topicsListSection
            }
            .padding(.bottom, CommunityLayoutMetrics.groupComposeNoticeInset)
        }
        .background {
            GroupAmbientWashHost(
                palette: effectivePalette,
                scrollModel: washScroll
            )
        }
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top
        } action: { _, nextY in
            washScroll.update(scrollOffsetY: nextY, maxTrackedOffset: 210)
            titleTuck.update(
                progress: ChogumiScrollTuckTitleMetrics.progress(
                    scrollOffsetY: nextY,
                    threshold: CommunityLayoutMetrics.groupHeroCollapseThreshold
                )
            )
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .scrollEdgeEffectHidden(true, for: .bottom)
        .refreshable {
            await model.refreshAll()
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack {
                Spacer(minLength: 0)
                composeTopicOrbButton
            }
            .padding(.horizontal, CommunityLayoutMetrics.horizontalMargin)
            .padding(.vertical, ChogumiSpacing.xs)
        }
        .chogumiNoticeBottomInset(CommunityLayoutMetrics.groupComposeNoticeInset)
    }

    @ViewBuilder
    private var groupHeaderBlock: some View {
        switch model.groupLoad {
        case .pending where model.group == nil:
            groupHeaderSkeleton

        case .failed(let failure) where model.group == nil:
            SectionFailureView(failure: failure) {
                model.retryAll()
            }

        default:
            if let group = model.group {
                let metaParts = CommunityPresentation.groupHeaderMetaParts(
                    group: group,
                    timeZone: BangumiSite.displayTimeZone
                )
                let trimmedIntro = group.description.trimmingCharacters(in: .whitespacesAndNewlines)

                VStack(alignment: .leading, spacing: ChogumiSpacing.md) {
                    HStack(alignment: .center, spacing: ChogumiSpacing.md) {
                        let iconSourceID = ChogumiTransitionSourceID.imageViewer(
                            surface: "groupDetail",
                            section: "heroIcon",
                            itemID: group.summary.name
                        )
                        let groupIcon = ChogumiGroupIconView(
                            rawURL: group.summary.icon,
                            title: group.summary.title,
                            seedKey: group.summary.name,
                            size: CommunityLayoutMetrics.groupHeroIconSize,
                            cornerRadius: CommunityLayoutMetrics.groupHeroIconRadius,
                            isPinned: model.isPinned,
                            onPaletteResolved: { palette in
                                ambientPalette = palette
                            }
                        )
                        .chogumiImageViewerSource(
                            id: iconSourceID,
                            cornerRadius: CommunityLayoutMetrics.groupHeroIconRadius,
                            isCircular: false,
                            contentMode: .aspectFill(verticalAlignment: .center),
                            hidesSourceDuringFlight: true
                        )
                        if let iconRequest = ImageViewerRequest.portrait(
                            rawURL: group.summary.icon,
                            resolver: container.mediaURLResolver,
                            sourceID: iconSourceID
                        ) {
                            Button {
                                imageViewer(iconRequest)
                            } label: {
                                groupIcon
                            }
                            .buttonStyle(ChogumiTactileKeyButtonStyle())
                            .accessibilityLabel(Text(verbatim: "查看 \(group.summary.title) 图标大图"))
                        } else {
                            groupIcon
                        }

                        VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                            Text(verbatim: group.summary.title)
                                .font(ChogumiTypography.pageTitle)
                                .foregroundStyle(ChogumiColors.inkPrimary)
                                .lineLimit(2)

                            MetaText(metaParts, font: ChogumiTypography.meta, color: ChogumiColors.inkSecondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if !trimmedIntro.isEmpty {
                        CollapsibleTextBlock(
                            text: trimmedIntro,
                            collapsedLineLimit: CommunityLayoutMetrics.groupIntroCollapsedLines,
                            font: ChogumiTypography.body,
                            foregroundColor: ChogumiColors.inkSecondary,
                            rendersBBCode: true,
                            onResolveURLRoute: { url in
                                BgmWeb.parseInAppRoute(url.absoluteString)
                            }
                        )
                    }
                }
                .padding(.horizontal, CommunityLayoutMetrics.horizontalMargin)
                .padding(.top, ChogumiSpacing.sm)
                .padding(.bottom, ChogumiSpacing.md)
            } else {
                groupHeaderSkeleton
            }
        }
    }

    private var groupHeaderSkeleton: some View {
        HStack(alignment: .center, spacing: ChogumiSpacing.md) {
            ChogumiCornerShape(radius: CommunityLayoutMetrics.groupHeroIconRadius)
                .fill(ChogumiColors.skeletonFill)
                .frame(
                    width: CommunityLayoutMetrics.groupHeroIconSize,
                    height: CommunityLayoutMetrics.groupHeroIconSize
                )

            VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                Capsule()
                    .fill(ChogumiColors.skeletonFill)
                    .frame(width: 170, height: 20)
                Capsule()
                    .fill(ChogumiColors.skeletonFill.opacity(0.75))
                    .frame(width: 132, height: 12)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, CommunityLayoutMetrics.horizontalMargin)
        .padding(.vertical, ChogumiSpacing.md)
        .accessibilityHidden(true)
    }

    private var mutedRestoreBar: some View {
        let shape = ChogumiCornerShape(radius: ChogumiRadius.md)
        return HStack(spacing: ChogumiSpacing.sm) {
            Image(systemName: "eye.slash")
                .font(ChogumiTypography.meta.weight(.semibold))
                .foregroundStyle(ChogumiColors.inkSecondary)
                .accessibilityHidden(true)

            Text(verbatim: "已屏蔽此小组的社区动态")
                .font(ChogumiTypography.meta)
                .foregroundStyle(ChogumiColors.inkSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                model.setMuted(false)
            } label: {
                SwiftUI.Label {
                    Text(verbatim: "取消屏蔽")
                } icon: {
                    Image(systemName: "eye")
                }
                .font(ChogumiTypography.badge.weight(.semibold))
                .foregroundStyle(ChogumiColors.accent)
                .padding(.horizontal, ChogumiSpacing.sm)
                .padding(.vertical, ChogumiSpacing.xxs)
                .background(ChogumiColors.accentSoft, in: .capsule)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, ChogumiSpacing.sm)
        .padding(.vertical, ChogumiSpacing.xs)
        .background(ChogumiColors.surface, in: shape)
        .overlay {
            shape.strokeBorder(
                ChogumiColors.strokeSubtle,
                lineWidth: ChogumiControlMetrics.strokeHairlineWidth
            )
        }
    }

    @ViewBuilder
    private var topicsListSection: some View {
        let feed = model.topics
        if feed.isLoading && feed.items.isEmpty {
            CommunityTopicSkeletonListView()
        } else if let failure = feed.error, feed.items.isEmpty {
            SectionFailureView(failure: failure) {
                model.retryTopicsOnly()
            }
        } else if feed.isConfirmedEmpty {
            EmptyWireframeView(
                style: .list,
                title: "还没有人发帖",
                message: "轻点右下角按钮，发起第一篇小组讨论。"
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
                        kind: .inGroup,
                        container: container,
                        onOpenTopic: {
                            navigation.openRawURL(topic.webURL) { openURL($0) }
                        },
                        onOpenAuthor: navigation.onOpenUser,
                        onOpenExternalURL: navigation.onOpenExternalURL
                    )
                }

                ChogumiPaginationFooter(
                    list: feed,
                    endText: "已经到底了",
                    onLoadMore: { model.loadMoreTopics() }
                )
            }
        }
    }

    // MARK: - 顶栏纯语义图标按钮与右下角发帖浮钮

    private func membershipToolbarButton(group: GroupBo) -> some View {
        Button {
            if group.joined {
                isLeaveConfirmPresented = true
            } else {
                model.setJoined(true)
            }
        } label: {
            if model.isMembershipPending {
                ProgressView()
                    .controlSize(.small)
            } else {
                Image(
                    systemName: group.joined
                        ? "person.crop.circle.badge.checkmark"
                        : "person.crop.circle.badge.plus"
                )
                .foregroundStyle(group.joined ? ChogumiColors.accent : ChogumiColors.inkPrimary)
            }
        }
        .accessibilityLabel(Text(verbatim: group.joined ? "已加入小组，轻点退出" : "加入小组"))
        .disabled(model.isMembershipPending)
        .confirmationDialog(
            "退出「\(group.summary.title)」？",
            isPresented: $isLeaveConfirmPresented,
            titleVisibility: .visible
        ) {
            Button("退出小组", role: .destructive) {
                model.setJoined(false)
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text(verbatim: "退出后该小组的新帖将不再出现在你的小组信息流中。")
        }
    }

    private func moreToolbarMenu(group: GroupBo) -> some View {
        Menu {
            if container.isAuthenticated && group.joined {
                Button {
                    model.setPinned(!model.isPinned)
                } label: {
                    SwiftUI.Label {
                        Text(verbatim: model.isPinned ? "取消置顶" : "置顶小组")
                    } icon: {
                        Image(systemName: model.isPinned ? "pin.slash" : "pin")
                    }
                }
            }

            Button(role: model.isMuted ? nil : .destructive) {
                model.setMuted(!model.isMuted)
            } label: {
                SwiftUI.Label {
                    Text(verbatim: model.isMuted ? "取消屏蔽小组动态" : "屏蔽小组动态")
                } icon: {
                    Image(systemName: model.isMuted ? "eye" : "eye.slash")
                }
            }

            if let url = model.groupWebURL {
                Divider()
                Button {
                    if let external = navigation.onOpenExternalURL {
                        external(url)
                    } else {
                        openURL(url)
                    }
                } label: {
                    SwiftUI.Label {
                        Text(verbatim: "在浏览器打开")
                    } icon: {
                        Image(systemName: "safari")
                    }
                }
            }
        } label: {
            Image(systemName: "ellipsis")
        }
        .accessibilityLabel(Text(verbatim: "小组更多操作"))
    }

    private var composeTopicOrbButton: some View {
        Button {
            topicComposer.openFixed(
                groupName: groupName,
                groupTitle: model.group?.summary.title ?? groupName
            )
        } label: {
            ZStack(alignment: .topTrailing) {
                Image(systemName: "square.and.pencil")
                    .font(ChogumiTypography.bodyReading.weight(.semibold))
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .frame(
                        width: CommunityLayoutMetrics.groupComposeOrbSide,
                        height: CommunityLayoutMetrics.groupComposeOrbSide
                    )
                    .glassEffect(.regular.interactive(), in: .circle)

                if topicComposer.hasSavedDraft {
                    Circle()
                        .fill(ChogumiColors.accent)
                        .frame(width: ChogumiSpacing.xs, height: ChogumiSpacing.xs)
                        .offset(x: -ChogumiSpacing.xxs, y: ChogumiSpacing.xxs)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: "发起新话题"))
        .chogumiZoomSource(
            id: composeSourceID,
            in: sheetTransitionNamespace,
            cornerRadius: CommunityLayoutMetrics.groupComposeOrbSide / 2
        )
    }
}

private struct GroupAmbientWashHost: View {
    let palette: CoverAmbientPalette
    let scrollModel: ChogumiAmbientWashScrollModel

    var body: some View {
        ChogumiAmbientTopWashView(
            palette: palette,
            scrollOffsetY: scrollModel.scrollOffsetY,
            baseHeight: 330,
            fadeDistance: 210
        )
    }
}

#if DEBUG
#Preview("Group Detail") {
    let container = AppContainer()
    let now = container.appTime.nowMillis
    let group = GroupBo(
        summary: GroupSummaryBo(name: "boring", title: "靠谱人生茶话会", members: 112_840),
        description: "讨论生活琐事、动画随想、读书笔记与一切靠谱或不靠谱的人生话题。",
        topics: 48_219,
        createdAtMillis: 1_230_768_000_000,
        joined: true
    )
    let topics = [
        CommunityTopicBo(
            key: "group-101",
            webURL: "https://bgm.tv/group/topic/101",
            title: "大家平时是如何整理自己看过的番剧笔记的？",
            source: .group(group.summary),
            author: UserBo(id: 1, username: "u1", nickname: "霜月"),
            replies: 57,
            updatedAtMillis: now - 30 * 60_000
        ),
    ]
    let model = GroupViewModel(
        previewGroup: group,
        topics: PagedList(items: topics, isLoading: false),
        isPinned: true,
        isMuted: false,
        container: container
    )
    NavigationStack {
        GroupDetailScreen(previewModel: model)
    }
}
#endif
