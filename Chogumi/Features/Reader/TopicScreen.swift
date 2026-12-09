import ChogumiData
import ChogumiModel
import ChogumiNetwork
import ChogumiUI
import SwiftUI

// MARK: - 话题详情页（作品讨论版与小组话题共用唯一实现）

struct TopicScreen: View {
    let topicType: TopicType
    let topicId: Int
    let focusPostId: Int?
    let container: AppContainer
    let navigation: ReaderNavigationActions

    @State private var model: TopicViewModel
    @State private var moderationController: CommentModerationController
    @State private var reactionUsersState = ReactionUsersState()
    @State private var floorExpansionStore = CommentFloorExpansionStore()
    @State private var didScrollToFocusPost = false

    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        topicType: TopicType,
        topicId: Int,
        focusPostId: Int? = nil,
        container: AppContainer,
        navigation: ReaderNavigationActions = .noop
    ) {
        self.topicType = topicType
        self.topicId = topicId
        self.focusPostId = focusPostId
        self.container = container
        self.navigation = navigation
        self._model = State(
            initialValue: TopicViewModel(
                topicType: topicType,
                topicId: topicId,
                container: container
            )
        )
        self._moderationController = State(initialValue: CommentModerationController(container: container))
    }

    #if DEBUG
    init(
        previewModel: TopicViewModel,
        focusPostId: Int? = nil,
        navigation: ReaderNavigationActions = .noop
    ) {
        self.topicType = previewModel.topicType
        self.topicId = previewModel.topicId
        self.focusPostId = focusPostId
        self.container = previewModel.container
        self.navigation = navigation
        self._model = State(initialValue: previewModel)
        self._moderationController = State(initialValue: CommentModerationController(container: previewModel.container))
    }
    #endif

    var body: some View {
        let reading = model.reading
        let activeHighlightPostId = model.quoteJumpState.highlightedPostId ?? focusPostId

        Group {
            switch model.topicLoad {
            case .pending where model.topic == nil:
                loadingSkeletonStage

            case .failed(let failure) where model.topic == nil:
                PageStateScrollStage(
                    canvasColor: ChogumiColors.canvas,
                    onRefresh: { await model.reload() }
                ) {
                    PageStatusView(
                        state: resolvePageFailure(from: failure) as PageState<Never>,
                        onPrimaryAction: { model.triggerLoad(isRefresh: false) }
                    )
                }

            default:
                if let topic = model.topic {
                    topicScrollStage(
                        topic: topic,
                        reading: reading,
                        activeHighlightPostId: activeHighlightPostId
                    )
                } else {
                    loadingSkeletonStage
                }
            }
        }
        .navigationTitle(
            Text(verbatim: ChogumiNavigationTitlePolicy.resolve(model.topic?.title, fallback: "话题"))
        )
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                if let parent = model.topic?.parent {
                    topicParentPill(parent)
                } else {
                    Color.clear
                        .frame(width: 1, height: 1)
                        .accessibilityHidden(true)
                }
            }
            .sharedBackgroundVisibility(.hidden)

            ToolbarItem(placement: .topBarTrailing) {
                topicSortFilterMenu
            }

            ToolbarItem(placement: .topBarTrailing) {
                topicMoreMenu
            }
        }
        .sheet(
            item: $model.editingPost,
            onDismiss: { model.cancelEditingOwnPost() }
        ) { _ in
            ChogumiComposerSheet(
                navigationTitle: "编辑回复",
                sourceText: $model.editPostText,
                placeholder: "编辑楼层正文…",
                submitSymbolName: "checkmark",
                submitAccessibilityLabel: "保存",
                pollPalette: model.allowedReactions,
                readingTextSize: container.preferences?.readingTextSize ?? .standard,
                isSending: model.isSavingEdit,
                failureNotices: container.failureNotices,
                onCancel: {
                    model.cancelEditingOwnPost()
                },
                onSubmit: {
                    model.commitEditOwnPost()
                }
            )
            .chogumiComposerSheetPresentation()
            .environment(\.chogumiImageProvider, container.imageDataProvider)
            .environment(\.chogumiMediaURLResolver, container.mediaURLResolver)
            .preferredColorScheme(container.preferredColorScheme)
            .tint(ChogumiColors.accent)
        }
        .commentModerationHost(controller: moderationController, container: container)
        .commentReactionUsersHost(
            state: reactionUsersState,
            threads: model.topic?.threads ?? [],
            container: container,
            onOpenUser: navigation.onOpenUser
        )
        .onChange(of: container.sessionState) { _, _ in
            model.handleSessionChange()
        }
        .task(id: "\(topicType.rawValue)-\(topicId)") {
            model.startIfNeeded()
        }
        .onDisappear {
            model.flushDraftsOnDisappear()
        }
    }

    // MARK: - 骨架与正文楼层滚动区

    private var loadingSkeletonStage: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: ChogumiSpacing.md) {
                VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                    Capsule()
                        .fill(ChogumiColors.skeletonFill)
                        .frame(maxWidth: .infinity)
                        .frame(height: 22)
                    Capsule()
                        .fill(ChogumiColors.skeletonFill.opacity(0.8))
                        .frame(width: 200, height: 22)
                }
                .padding(.horizontal, ChogumiReadingMetrics.horizontalMargin)
                .padding(.top, ChogumiSpacing.sm)

                ChogumiCommentFloorSkeletonListView(count: 4)
            }
            .padding(.bottom, ChogumiSpacing.xxl)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .chogumiCanvasBackground()
        .accessibilityHidden(true)
    }

    private func topicScrollStage(
        topic: TopicDetailBo,
        reading: FloorReading,
        activeHighlightPostId: Int?
    ) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 0) {
                    topicHeaderBlock(topic)

                    if model.blockedUsers == nil {
                        ChogumiCommentFloorSkeletonListView(count: 4)
                    } else {
                        if let opening = reading.post {
                            ChogumiCommentFloorView(
                                thread: opening.thread,
                                contentKeyPrefix: "topic-\(topicType.rawValue)-\(topicId)",
                                opCreatorId: topic.creatorId > 0 ? topic.creatorId : nil,
                                opBadgeTitle: "楼主",
                                isOpeningPost: true,
                                neverCollapseBody: true,
                                floorNumber: opening.number,
                                highlightedPostId: activeHighlightPostId,
                                allowedReactions: model.allowedReactions,
                                mutatingReactionIds: model.mutatingReactionIds,
                                isReplyDisabled: model.composerState.isSending,
                                quoteTargets: reading.quoteTargets,
                                onQuoteTapWithOrigin: { targetPostId, originPostId, originFloor in
                                    jumpToPost(
                                        targetPostId,
                                        originPostId: originPostId,
                                        originFloorLabel: originFloor,
                                        proxy: proxy,
                                        reading: reading
                                    )
                                },
                                ownFloorActions: { item, repliesBelow, isPost in
                                    ownFloorActionsOf(
                                        surface: model.surface,
                                        item: item,
                                        repliesBelow: repliesBelow,
                                        isPost: isPost
                                    )
                                },
                                onEditOwnPost: { item in
                                    model.beginEditingOwnPost(item)
                                },
                                onDeleteOwnPost: { item in
                                    model.pendingDeletePost = item
                                },
                                pendingDeletePostId: model.pendingDeletePost?.id,
                                onConfirmDeleteOwnPost: {
                                    model.confirmDeleteOwnPost()
                                },
                                onCancelDeleteOwnPost: {
                                    model.pendingDeletePost = nil
                                },
                                expansionStore: floorExpansionStore,
                                container: container,
                                onOpenUser: navigation.onOpenUser,
                                onRoute: { route in
                                    navigation.dispatch(route)
                                },
                                onOpenExternalURL: navigation.onOpenExternalURL,
                                onReply: { item in
                                    selectReply(item: item, floorNumber: opening.number, anchorId: opening.thread.anchor.id)
                                },
                                onToggleReaction: { itemId, value in
                                    model.toggleReaction(postId: itemId, value: value)
                                },
                                onShowReactionUsers: { commentId, value in
                                    reactionUsersState.open(commentId: commentId, value: value)
                                },
                                webURL: { item in
                                    BgmWeb.floorURL(
                                        surface: model.surface,
                                        postId: item.id,
                                        isPost: item.id == opening.thread.anchor.id
                                    ).flatMap(URL.init(string:))
                                },
                                surface: model.surface,
                                onModerate: { action in
                                    moderationController.perform(action)
                                }
                            )
                            .id(opening.thread.anchor.id)
                        }

                        repliesSectionDivider(topic: topic, visibleCount: reading.replies.count)

                        if reading.replies.isEmpty {
                            EmptyWireframeView(
                                style: .list,
                                title: model.opOnly ? "楼主暂未补充回复" : "还没有人回复",
                                message: model.opOnly
                                    ? "关闭「只看楼主」即可浏览全部楼层讨论。"
                                    : "轻点右下角回复按钮，写下你的第一条看法。"
                            )
                            .padding(.horizontal, ChogumiReadingMetrics.horizontalMargin)
                            .padding(.vertical, ChogumiSpacing.lg)
                        } else {
                            LazyVStack(alignment: .leading, spacing: 0) {
                                ForEach(Array(reading.replies.enumerated()), id: \.element.thread.anchor.id) { index, floor in
                                    if index > 0 {
                                        ChogumiCommentFloorDivider()
                                    }

                                    ChogumiCommentFloorView(
                                        thread: floor.thread,
                                        contentKeyPrefix: "topic-\(topicType.rawValue)-\(topicId)",
                                        opCreatorId: topic.creatorId > 0 ? topic.creatorId : nil,
                                        opBadgeTitle: "楼主",
                                        floorNumber: floor.number,
                                        highlightedPostId: activeHighlightPostId,
                                        allowedReactions: model.allowedReactions,
                                        mutatingReactionIds: model.mutatingReactionIds,
                                        isReplyDisabled: model.composerState.isSending,
                                        quoteTargets: reading.quoteTargets,
                                        onQuoteTapWithOrigin: { targetPostId, originPostId, originFloor in
                                            jumpToPost(
                                                targetPostId,
                                                originPostId: originPostId,
                                                originFloorLabel: originFloor,
                                                proxy: proxy,
                                                reading: reading
                                            )
                                        },
                                        ownFloorActions: { item, repliesBelow, isPost in
                                            ownFloorActionsOf(
                                                surface: model.surface,
                                                item: item,
                                                repliesBelow: repliesBelow,
                                                isPost: isPost
                                            )
                                        },
                                        onEditOwnPost: { item in
                                            model.beginEditingOwnPost(item)
                                        },
                                        onDeleteOwnPost: { item in
                                            model.pendingDeletePost = item
                                        },
                                        pendingDeletePostId: model.pendingDeletePost?.id,
                                        onConfirmDeleteOwnPost: {
                                            model.confirmDeleteOwnPost()
                                        },
                                        onCancelDeleteOwnPost: {
                                            model.pendingDeletePost = nil
                                        },
                                        expansionStore: floorExpansionStore,
                                        container: container,
                                        onOpenUser: navigation.onOpenUser,
                                        onRoute: { route in
                                            navigation.dispatch(route)
                                        },
                                        onOpenExternalURL: navigation.onOpenExternalURL,
                                        onReply: { item in
                                            selectReply(item: item, floorNumber: floor.number, anchorId: floor.thread.anchor.id)
                                        },
                                        onToggleReaction: { itemId, value in
                                            model.toggleReaction(postId: itemId, value: value)
                                        },
                                        onShowReactionUsers: { commentId, value in
                                            reactionUsersState.open(commentId: commentId, value: value)
                                        },
                                        webURL: { item in
                                            BgmWeb.floorURL(
                                                surface: model.surface,
                                                postId: item.id,
                                                isPost: false
                                            ).flatMap(URL.init(string:))
                                        },
                                        surface: model.surface,
                                        onModerate: { action in
                                            moderationController.perform(action)
                                        }
                                    )
                                    .id(floor.thread.anchor.id)
                                }
                            }
                        }
                    }
                }
                .padding(.bottom, ChogumiSpacing.xxl)
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollEdgeEffectStyle(.soft, for: .top)
            .scrollEdgeEffectHidden(true, for: .bottom)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                ChogumiReplyThumbDock(
                    isExpanded: $model.composerState.isExpanded,
                    text: Binding(
                        get: { model.composerState.text },
                        set: { model.handleDraftTextChanged($0) }
                    ),
                    replyTarget: model.composerState.replyTarget,
                    placeholder: "参与讨论…支持 BBCode 与 Bangumi 表情",
                    navigationTitle: "回复话题",
                    pollPalette: model.allowedReactions,
                    isSending: model.composerState.isSending,
                    jumpReturnTitle: model.quoteJumpState.returnPillTitle,
                    container: container,
                    onClearReplyTarget: {
                        model.selectReplyTarget(nil)
                    },
                    onSubmit: {
                        model.requestSubmitReply()
                    },
                    onJumpReturn: {
                        guard let originId = model.quoteJumpState.consumeReturn() else { return }
                        scrollToPost(originId, proxy: proxy, reading: reading)
                    },
                    isTurnstilePresented: $model.isTurnstilePresented,
                    onTurnstileVerified: { token in
                        model.completeTurnstile(token: token)
                    },
                    onTurnstileCancel: {
                        model.cancelTurnstile()
                    }
                )
            }
            .chogumiNoticeBottomInset(ReaderLayoutMetrics.replyDockNoticeExtraInset)
            .chogumiCanvasBackground()
            .refreshable {
                await model.reload()
            }
            .onChange(of: reading.floors.count) { _, _ in
                scrollToFocusedFloorIfNeeded(proxy: proxy, reading: reading)
            }
            .onChange(of: focusPostId) { _, _ in
                didScrollToFocusPost = false
                model.quoteJumpState.clear()
                scrollToFocusedFloorIfNeeded(proxy: proxy, reading: reading)
            }
            .onAppear {
                scrollToFocusedFloorIfNeeded(proxy: proxy, reading: reading)
            }
        }
    }

    // MARK: - 话题标题头与分段栏

    private func topicHeaderBlock(_ topic: TopicDetailBo) -> some View {
        Text(verbatim: topic.title)
            .font(ChogumiTypography.pageTitle)
            .lineSpacing(ChogumiReadingMetrics.articleTitleLineSpacing)
            .foregroundStyle(ChogumiColors.inkPrimary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, ChogumiReadingMetrics.horizontalMargin)
            .padding(.top, ChogumiSpacing.sm)
            .padding(.bottom, ChogumiReadingMetrics.articleTitleBottomPadding)
    }

    private func repliesSectionDivider(topic: TopicDetailBo, visibleCount: Int) -> some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(ChogumiColors.surface)
                .frame(height: ChogumiSpacing.xs)
                .accessibilityHidden(true)

            HStack(alignment: .center, spacing: ChogumiSpacing.xs) {
                Text(verbatim: "全部回复")
                    .font(ChogumiTypography.sectionTitle)
                    .foregroundStyle(ChogumiColors.inkPrimary)

                Text(verbatim: String(max(topic.replyCount, visibleCount)))
                    .font(ChogumiTypography.numericBadge)
                    .foregroundStyle(ChogumiColors.inkSecondary)

                Spacer(minLength: 0)

                if model.opOnly {
                    Button {
                        withAnimation(ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion, allowCrossFade: false)) {
                            model.opOnly = false
                        }
                    } label: {
                        HStack(spacing: ChogumiSpacing.xxs) {
                            Text(verbatim: "只看楼主")
                                .font(ChogumiTypography.badge)
                            Image(systemName: "xmark")
                                .font(ChogumiTypography.badge)
                                .accessibilityHidden(true)
                        }
                        .foregroundStyle(ChogumiColors.accent)
                        .padding(.horizontal, ChogumiSpacing.xs)
                        .padding(.vertical, ChogumiSpacing.xxs)
                        .background(ChogumiColors.accentSoft, in: .capsule)
                    }
                    .buttonStyle(.plain)
                }

                Text(verbatim: CommunityDisplayText.label(for: model.sort))
                    .font(ChogumiTypography.meta)
                    .foregroundStyle(ChogumiColors.inkTertiary)
            }
            .padding(.horizontal, ChogumiReadingMetrics.horizontalMargin)
            .padding(.top, ChogumiReadingMetrics.sectionHeaderTopPadding)
            .padding(.bottom, ChogumiReadingMetrics.sectionHeaderBottomPadding)

            ChogumiCommentFloorDivider()
        }
    }

    // MARK: - 顶栏导航胶囊与菜单

    @ViewBuilder
    private func topicParentPill(_ parent: TopicParent) -> some View {
        switch parent {
        case .subject(let subject):
            Button {
                navigation.onOpenSubject(subject.id)
            } label: {
                HStack(spacing: ChogumiSpacing.xs) {
                    SubjectPoster(
                        rawURL: subject.cover,
                        quality: container.preferences?.coverQuality ?? .default,
                        cornerRadius: ChogumiRadius.xs,
                        aspectRatio: ReaderLayoutMetrics.parentPillPosterSize.width
                            / ReaderLayoutMetrics.parentPillPosterSize.height,
                        maxPixelSize: 80
                    )
                    .frame(
                        width: ReaderLayoutMetrics.parentPillPosterSize.width,
                        height: ReaderLayoutMetrics.parentPillPosterSize.height
                    )

                    Text(verbatim: subject.displayName)
                        .font(ChogumiTypography.navigationTitle)
                        .foregroundStyle(ChogumiColors.inkPrimary)
                        .lineLimit(1)
                }
                .padding(.horizontal, ChogumiSpacing.xs)
                .padding(.vertical, ChogumiSpacing.xxs)
                .frame(maxWidth: ReaderLayoutMetrics.parentPillMaxWidth)
                .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: "查看所属作品 \(subject.displayName)"))

        case .group(let group):
            Button {
                navigation.onOpenGroup(group.name)
            } label: {
                HStack(spacing: ChogumiSpacing.xs) {
                    MonoCircularAvatarView(
                        rawURL: group.icon,
                        name: group.title.isEmpty ? group.name : group.title,
                        seed: group.name.hashValue,
                        size: ReaderLayoutMetrics.parentPillAvatarSize
                    )

                    Text(verbatim: group.title.isEmpty ? group.name : group.title)
                        .font(ChogumiTypography.navigationTitle)
                        .foregroundStyle(ChogumiColors.inkPrimary)
                        .lineLimit(1)
                }
                .padding(.horizontal, ChogumiSpacing.xs)
                .padding(.vertical, ChogumiSpacing.xxs)
                .frame(maxWidth: ReaderLayoutMetrics.parentPillMaxWidth)
                .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: "查看所属小组 \(group.title.isEmpty ? group.name : group.title)"))
        }
    }

    private var topicSortFilterMenu: some View {
        Menu {
            Section("回复排序") {
                ForEach(TopicSort.allCases, id: \.self) { option in
                    Button {
                        withAnimation(ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion, allowCrossFade: false)) {
                            model.sort = option
                        }
                    } label: {
                        if model.sort == option {
                            SwiftUI.Label {
                                Text(verbatim: CommunityDisplayText.label(for: option))
                            } icon: {
                                Image(systemName: "checkmark")
                            }
                        } else {
                            Text(verbatim: CommunityDisplayText.label(for: option))
                        }
                    }
                }
            }

            Divider()

            Button {
                withAnimation(ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion, allowCrossFade: false)) {
                    model.opOnly.toggle()
                }
            } label: {
                if model.opOnly {
                    SwiftUI.Label {
                        Text(verbatim: "只看楼主")
                    } icon: {
                        Image(systemName: "checkmark")
                    }
                } else {
                    Text(verbatim: "只看楼主")
                }
            }
        } label: {
            Image(systemName: "arrow.up.arrow.down")
        }
        .accessibilityLabel(Text(verbatim: "排序与筛选"))
    }

    private var topicMoreMenu: some View {
        Menu {
            Button {
                container.makeLoginGate().run {
                    navigation.onOpenCollectIndex(model.indexTarget)
                }
            } label: {
                SwiftUI.Label {
                    Text(verbatim: "收入目录")
                } icon: {
                    Image(systemName: "folder.badge.plus")
                }
            }

            if let webURL = model.webURL {
                ShareLink(item: webURL) {
                    SwiftUI.Label {
                        Text(verbatim: "分享链接")
                    } icon: {
                        Image(systemName: "square.and.arrow.up")
                    }
                }

                Button {
                    if let customOpen = navigation.onOpenExternalURL {
                        customOpen(webURL)
                    } else {
                        openURL(webURL)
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
        .accessibilityLabel(Text(verbatim: "更多操作"))
    }

    // MARK: - 交互辅助

    private func selectReply(item: CommentItemBo, floorNumber: Int, anchorId: Int) {
        let author = userDisplayNameOf(
            username: item.creatorUsername,
            nickname: item.creatorNickname,
            uid: item.creatorId
        )
        model.selectReplyTarget(
            ReaderReplyTarget(
                postId: item.id,
                replyToId: anchorId,
                floorLabel: "#\(String(floorNumber))",
                authorName: author,
                rawQuoteContent: item.content
            )
        )
    }

    private func jumpToPost(
        _ targetPostId: Int,
        originPostId: Int,
        originFloorLabel: String,
        proxy: ScrollViewProxy,
        reading: FloorReading
    ) {
        model.quoteJumpState.jump(
            from: originPostId,
            originFloorLabel: originFloorLabel,
            to: targetPostId
        )
        scrollToPost(targetPostId, proxy: proxy, reading: reading)
    }

    private func scrollToPost(_ targetPostId: Int, proxy: ScrollViewProxy, reading: FloorReading) {
        guard let floorIndex = reading.floorIndexByPostMap[targetPostId],
              reading.floors.indices.contains(floorIndex) else {
            return
        }
        let thread = reading.floors[floorIndex].thread
        let anchorId = thread.anchor.id
        floorExpansionStore.expandRepliesIfNeededForTarget(
            postId: targetPostId,
            anchorId: anchorId,
            replies: thread.replies
        )
        proxy.scrollTo(anchorId, anchor: .top)
        if targetPostId != anchorId {
            Task { @MainActor in
                proxy.scrollTo(targetPostId, anchor: .center)
            }
        }
    }

    private func scrollToFocusedFloorIfNeeded(proxy: ScrollViewProxy, reading: FloorReading) {
        guard !didScrollToFocusPost,
              let focusPostId,
              reading.floorIndexByPostMap[focusPostId] != nil else {
            return
        }
        didScrollToFocusPost = true
        model.quoteJumpState.focusDeepLink(postId: focusPostId)
        scrollToPost(focusPostId, proxy: proxy, reading: reading)
    }
}

#if DEBUG
#Preview("Topic Screen") {
    let container = AppContainer()
    let now = container.appTime.nowMillis
    let detail = TopicDetailBo(
        id: 41001,
        title: "第 10 话结尾配乐与长镜头的节奏控制太惊艳了",
        parent: .subject(
            TopicSubjectBo(
                id: 400_602,
                type: .anime,
                name: "Sousou no Frieren",
                nameCn: "葬送的芙莉莲",
                cover: nil
            )
        ),
        creatorId: 1001,
        replyCount: 12,
        createdAtMillis: now - 3 * 3_600_000,
        threads: [
            CommentThreadBo(
                anchor: CommentItemBo(
                    id: 50001,
                    mainId: 41001,
                    relatedId: 0,
                    creatorId: 1001,
                    creatorNickname: "北方藏书馆",
                    creatorUsername: "northlib",
                    creatorAvatar: nil,
                    content: "把战斗高潮完全留给沉默与呼吸声，再让钢琴单音切入，这种克制的叙事质感非常罕见。[mask]阿乌拉魔力反转那一幕的停顿堪称教科书[/mask]。",
                    createdAtMillis: now - 3 * 3_600_000,
                    state: .normal,
                    reactions: [
                        CommentReactionBo(value: 79, others: [ReactionUserBo(id: 2, username: "b", nickname: "B")], selected: true),
                        CommentReactionBo(value: 140, others: [ReactionUserBo(id: 3, username: "c", nickname: "C")], selected: false),
                    ],
                    isOwn: true
                )
            ),
            CommentThreadBo(
                anchor: CommentItemBo(
                    id: 50002,
                    mainId: 41001,
                    relatedId: 0,
                    creatorId: 1002,
                    creatorNickname: "雨后晴空",
                    creatorUsername: "afterrain",
                    creatorAvatar: nil,
                    content: "同感！分镜在人物眼神停留的那两秒比任何台词都有说服力。",
                    createdAtMillis: now - 2 * 3_600_000,
                    state: .normal,
                    reactions: [
                        CommentReactionBo(value: 54, others: [ReactionUserBo(id: 4, username: "d", nickname: "D")], selected: false),
                    ]
                ),
                replies: [
                    CommentItemBo(
                        id: 50003,
                        mainId: 41001,
                        relatedId: 50002,
                        creatorId: 1001,
                        creatorNickname: "北方藏书馆",
                        creatorUsername: "northlib",
                        creatorAvatar: nil,
                        content: "是的，而且背景音还故意抽掉了弦乐层。",
                        createdAtMillis: now - 90 * 60_000,
                        state: .normal
                    ),
                ]
            ),
        ]
    )
    let vm = TopicViewModel(previewTopicType: .subject, topicId: 41001, detail: detail, container: container)
    NavigationStack {
        TopicScreen(previewModel: vm)
    }
    .environment(\.chogumiImageProvider, container.imageDataProvider)
    .environment(\.chogumiMediaURLResolver, container.mediaURLResolver)
}
#endif
