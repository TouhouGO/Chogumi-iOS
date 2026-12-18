import ChogumiData
import ChogumiModel
import ChogumiNetwork
import ChogumiUI
import SwiftUI

// MARK: - 日志长评详情页（杂志级长文排版 + 2pt 进度条 + 关联条目横向书签 + 无贴贴留言流）

private struct BlogScrollMetrics: Equatable {
    let offsetY: CGFloat
    let readingProgress: Double
    let contentHeightRounded: Int
}

struct BlogScreen: View {
    let blogId: Int
    let focusPostId: Int?
    let container: AppContainer
    let navigation: ReaderNavigationActions

    @State private var model: BlogViewModel
    @State private var moderationController: CommentModerationController
    @State private var reactionUsersState = ReactionUsersState()
    @State private var floorExpansionStore = CommentFloorExpansionStore()
    @State private var titleTuck = ChogumiScrollTuckModel()
    @State private var mastheadCollapseThreshold: CGFloat = ReaderLayoutMetrics.indexMastheadCollapseThreshold
    @State private var lastScrollOffsetY: CGFloat = 0
    @State private var readingProgress: Double = 0
    @State private var floorAnchorController = ReaderFloorAnchorController()
    @Namespace private var replyDockNamespace

    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        blogId: Int,
        focusPostId: Int? = nil,
        container: AppContainer,
        navigation: ReaderNavigationActions = .noop
    ) {
        self.blogId = blogId
        self.focusPostId = focusPostId
        self.container = container
        self.navigation = navigation
        self._model = State(
            initialValue: BlogViewModel(blogId: blogId, container: container)
        )
        self._moderationController = State(initialValue: CommentModerationController(container: container))
    }

    #if DEBUG
    init(
        previewModel: BlogViewModel,
        focusPostId: Int? = nil,
        navigation: ReaderNavigationActions = .noop
    ) {
        self.blogId = previewModel.blogId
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

        ZStack {
            switch model.detailsLoad {
            case .pending where model.details == nil:
                loadingSkeletonStage

            case .failed(let failure) where model.details == nil:
                PageStateScrollStage(
                    canvasColor: ChogumiColors.canvas,
                    onRefresh: { await model.reload() }
                ) {
                    PageStatusView(
                        state: resolvePageFailure(from: failure) as PageState<Never>,
                        onPrimaryAction: { model.triggerLoadAll(isRefresh: false) }
                    )
                }

            default:
                if let details = model.details {
                    blogScrollStage(
                        details: details,
                        reading: reading,
                        activeHighlightPostId: activeHighlightPostId
                    )
                } else {
                    loadingSkeletonStage
                }
            }
        }
        .navigationTitle(
            Text(verbatim: ChogumiNavigationTitlePolicy.resolve(model.details?.title, fallback: "日志"))
        )
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                if let title = model.details?.title,
                   !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(verbatim: title)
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

            ToolbarItem(placement: .topBarTrailing) {
                blogSortFilterMenu
            }

            ToolbarItem(placement: .topBarTrailing) {
                blogMoreMenu
            }
        }
        .commentModerationHost(controller: moderationController, container: container)
        .commentReactionUsersHost(
            state: reactionUsersState,
            threads: model.commentsLoad.valueOrNil ?? [],
            container: container,
            onOpenUser: navigation.onOpenUser
        )
        .onChange(of: blogId) { _, _ in
            lastScrollOffsetY = 0
            titleTuck.update(progress: 0)
            mastheadCollapseThreshold = ReaderLayoutMetrics.indexMastheadCollapseThreshold
        }
        .onChange(of: container.sessionState) { _, _ in
            model.handleSessionChange()
        }
        .task(id: blogId) {
            model.startIfNeeded()
        }
        .onDisappear {
            floorAnchorController.cancel()
            model.flushDraftsOnDisappear()
        }
    }

    // MARK: - 骨架与长文流

    private var loadingSkeletonStage: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: ChogumiSpacing.md) {
                VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                    Capsule()
                        .fill(ChogumiColors.skeletonFill)
                        .frame(maxWidth: .infinity)
                        .frame(height: 24)
                    Capsule()
                        .fill(ChogumiColors.skeletonFill.opacity(0.8))
                        .frame(width: 220, height: 24)
                }

                HStack(spacing: ChogumiSpacing.sm) {
                    Circle()
                        .fill(ChogumiColors.skeletonFill)
                        .frame(width: CommentFloorMetrics.mainAvatarSize, height: CommentFloorMetrics.mainAvatarSize)
                    VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                        Capsule().fill(ChogumiColors.skeletonFill).frame(width: 96, height: 12)
                        Capsule().fill(ChogumiColors.skeletonFill.opacity(0.7)).frame(width: 148, height: 10)
                    }
                }

                VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                    ForEach(0..<6, id: \.self) { index in
                        Capsule()
                            .fill(ChogumiColors.skeletonFill.opacity(index % 2 == 0 ? 0.9 : 0.72))
                            .frame(maxWidth: index == 5 ? 180 : .infinity)
                            .frame(height: 14)
                    }
                }
            }
            .padding(.horizontal, ChogumiReadingMetrics.horizontalMargin)
            .padding(.top, ChogumiSpacing.md)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .chogumiCanvasBackground()
        .accessibilityHidden(true)
    }

    private func blogScrollStage(
        details: BlogDetailsBo,
        reading: FloorReading,
        activeHighlightPostId: Int?
    ) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 0) {
                    articleMasthead(details)

                    if !model.relatedSubjects.isEmpty {
                        relatedSubjectsRail(model.relatedSubjects)
                    }

                    BBCodeView(
                        source: details.content,
                        contentKey: "blog-body-\(String(details.id))",
                        textSize: model.readingTextSize,
                        readingRole: .article,
                        maskStore: container.bbCodeMaskStore,
                        imageAspectCache: container.bbCodeImageAspectCache,
                        onRoute: { route in
                            navigation.dispatch(route)
                        },
                        onResolveURLRoute: { url in
                            BgmWeb.parseInAppRoute(url.absoluteString)
                        },
                        onOpenExternalURL: navigation.onOpenExternalURL
                    )
                    .padding(.horizontal, ChogumiReadingMetrics.horizontalMargin)
                    .padding(.top, ChogumiSpacing.md)
                    .padding(.bottom, ChogumiSpacing.xl)

                    commentsSection(
                        details: details,
                        reading: reading,
                        activeHighlightPostId: activeHighlightPostId,
                        proxy: proxy
                    )
                }
                .padding(.bottom, ChogumiSpacing.xxl)
                .coordinateSpace(.named("blog-scroll-content"))
            }
            .environment(\.readerFloorAnchorController, floorAnchorController)
            .onScrollPhaseChange { _, newPhase, _ in
                floorAnchorController.handleScrollPhaseChanged(newPhase)
            }
            .onScrollGeometryChange(for: BlogScrollMetrics.self) { geometry in
                let offsetY = geometry.contentOffset.y + geometry.contentInsets.top
                let progress = BlogReadingPresentation.readingProgress(
                    scrollOffsetY: offsetY,
                    contentHeight: geometry.contentSize.height,
                    viewportHeight: geometry.containerSize.height
                )
                let height = geometry.contentSize.height
                let roundedHeight = height.isFinite ? Int(height.rounded()) : 0
                return BlogScrollMetrics(
                    offsetY: offsetY,
                    readingProgress: progress,
                    contentHeightRounded: roundedHeight
                )
            } action: { previousMetrics, nextMetrics in
                lastScrollOffsetY = nextMetrics.offsetY
                let nextProgress = nextMetrics.readingProgress
                if abs(nextProgress - readingProgress) >= 0.005 || nextProgress == 0 || nextProgress == 1 {
                    readingProgress = nextProgress
                }
                titleTuck.update(
                    progress: ChogumiScrollTuckTitleMetrics.progress(
                        scrollOffsetY: nextMetrics.offsetY,
                        threshold: mastheadCollapseThreshold
                    )
                )
                if previousMetrics.contentHeightRounded != nextMetrics.contentHeightRounded {
                    floorAnchorController.handleContentHeightChanged(
                        CGFloat(nextMetrics.contentHeightRounded),
                        previousHeight: CGFloat(previousMetrics.contentHeightRounded),
                        proxy: proxy
                    )
                }
            }
            .overlay(alignment: .top) {
                readingProgressRail
            }
            .scrollEdgeEffectStyle(.soft, for: .top)
            .scrollEdgeEffectHidden(true, for: .bottom)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                ChogumiReplyThumbDock(
                    composer: model.composerStore,
                    jumpReturnTitle: model.quoteJumpState.returnPillTitle,
                    zoomNamespace: replyDockNamespace,
                    container: container,
                    onOpenComposer: {
                        floorAnchorController.cancel()
                    },
                    onJumpReturn: {
                        guard let originId = model.quoteJumpState.consumeReturn() else { return }
                        scrollToPost(originId, proxy: proxy, reading: reading)
                    }
                )
            }
            .ignoresSafeArea(.keyboard, edges: .bottom)
            .chogumiNoticeBottomInset(ReaderLayoutMetrics.replyDockNoticeExtraInset)
            .chogumiCanvasBackground()
            .refreshable {
                await model.reload()
            }
            .onChange(of: focusPostId.flatMap { reading.floorIndexByPostMap[$0] }) { _, _ in
                scrollToFocusedFloorIfNeeded(proxy: proxy, reading: reading)
            }
            .onChange(of: focusPostId) { _, nextFocusPostId in
                floorAnchorController.handleFocusPostIdChanged(nextFocusPostId)
                model.quoteJumpState.clear()
                scrollToFocusedFloorIfNeeded(proxy: proxy, reading: reading)
            }
            .onAppear {
                scrollToFocusedFloorIfNeeded(proxy: proxy, reading: reading)
            }
        }
        .chogumiReplyComposerSheet(
            composer: model.composerStore,
            placeholder: "写下读后感或留言…支持 BBCode 与表情",
            navigationTitle: "发表留言",
            zoomNamespace: replyDockNamespace,
            container: container,
            onDraftTextChanged: { text in
                model.handleDraftTextChanged(text)
            },
            onClearReplyTarget: {
                model.selectReplyTarget(nil)
            },
            onSubmit: {
                model.requestSubmitReply()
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

    private var readingProgressRail: some View {
        GeometryReader { proxy in
            Rectangle()
                .fill(ChogumiColors.accent)
                .frame(
                    width: max(0, proxy.size.width * readingProgress),
                    height: ReaderLayoutMetrics.readingProgressRailHeight
                )
        }
        .frame(height: ReaderLayoutMetrics.readingProgressRailHeight)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: - 社论抬头与关联作品书签

    private func articleMasthead(_ details: BlogDetailsBo) -> some View {
        let metaParts = BlogReadingPresentation.headerMetaParts(
            createdAtMillis: details.createdAtMillis,
            rawContent: details.content,
            nowMillis: container.appTime.nowMillis,
            timeZone: BangumiSite.displayTimeZone
        )

        return VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
            Text(verbatim: details.title)
                .font(ChogumiTypography.pageTitle)
                .lineSpacing(ChogumiReadingMetrics.articleTitleLineSpacing)
                .foregroundStyle(ChogumiColors.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { geometry in
                    geometry.frame(in: .named("blog-scroll-content")).maxY
                } action: { _, titleBottomY in
                    if titleBottomY > ChogumiScrollTuckTitleMetrics.bandHeight {
                        mastheadCollapseThreshold = titleBottomY
                        titleTuck.update(
                            progress: ChogumiScrollTuckTitleMetrics.progress(
                                scrollOffsetY: lastScrollOffsetY,
                                threshold: titleBottomY
                            )
                        )
                    }
                }

            if let author = details.author {
                let userKey = userKeyOf(username: author.username, uid: author.id)
                Button {
                    navigation.onOpenUser(userKey)
                } label: {
                    HStack(spacing: CommentFloorMetrics.avatarGap) {
                        MonoCircularAvatarView(
                            rawURL: author.avatarURL,
                            name: author.displayName,
                            seed: author.id,
                            size: CommentFloorMetrics.mainAvatarSize
                        )

                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: author.displayName)
                                .font(ChogumiReadingMetrics.floorAuthorFont)
                                .foregroundStyle(ChogumiColors.inkPrimary)
                                .lineLimit(1)

                            MetaText(
                                metaParts,
                                font: ChogumiTypography.meta.monospacedDigit(),
                                color: ChogumiColors.inkSecondary,
                                lineLimit: 1
                            )
                        }

                        Spacer(minLength: 0)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            } else if !metaParts.isEmpty {
                MetaText(
                    metaParts,
                    font: ChogumiTypography.meta.monospacedDigit(),
                    color: ChogumiColors.inkSecondary,
                    lineLimit: 1
                )
            }
        }
        .padding(.horizontal, ChogumiReadingMetrics.horizontalMargin)
        .padding(.top, ChogumiSpacing.md)
        .padding(.bottom, ChogumiReadingMetrics.articleTitleBottomPadding)
    }

    @ViewBuilder
    private func relatedSubjectsRail(_ subjects: [TopicSubjectBo]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ChogumiCommentFloorDivider()

            if subjects.count == 1, let subject = subjects.first {
                Button {
                    navigation.onOpenSubject(subject.id)
                } label: {
                    HStack(spacing: ChogumiSpacing.sm) {
                        SubjectPoster(
                            rawURL: subject.cover,
                            quality: container.preferences?.coverQuality ?? .default,
                            cornerRadius: ChogumiRadius.xs,
                            aspectRatio: ReaderLayoutMetrics.blogBookmarkPosterSize.width
                                / ReaderLayoutMetrics.blogBookmarkPosterSize.height,
                            maxPixelSize: 120
                        )
                        .frame(
                            width: ReaderLayoutMetrics.blogBookmarkPosterSize.width,
                            height: ReaderLayoutMetrics.blogBookmarkPosterSize.height
                        )

                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: subject.displayName)
                                .font(ChogumiTypography.body.weight(.semibold))
                                .foregroundStyle(ChogumiColors.inkPrimary)
                                .lineLimit(1)

                            Text(verbatim: "关联\(subject.type.displayName)")
                                .font(ChogumiTypography.meta)
                                .foregroundStyle(ChogumiColors.inkSecondary)
                                .lineLimit(1)
                        }

                        Spacer(minLength: ChogumiSpacing.xs)

                        Image(systemName: "chevron.right")
                            .font(ChogumiTypography.badge.weight(.semibold))
                            .foregroundStyle(ChogumiColors.inkTertiary)
                            .accessibilityHidden(true)
                    }
                    .padding(.horizontal, ChogumiReadingMetrics.horizontalMargin)
                    .padding(.vertical, ChogumiSpacing.sm)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: "查看关联\(subject.type.displayName) \(subject.displayName)"))
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: ChogumiSpacing.md) {
                        ForEach(Array(subjects.enumerated()), id: \.element.id) { index, subject in
                            if index > 0 {
                                Rectangle()
                                    .fill(ChogumiColors.strokeSubtle)
                                    .frame(
                                        width: ChogumiControlMetrics.strokeHairlineWidth,
                                        height: ReaderLayoutMetrics.blogReferenceDividerHeight
                                    )
                                    .accessibilityHidden(true)
                            }

                            Button {
                                navigation.onOpenSubject(subject.id)
                            } label: {
                                HStack(spacing: ChogumiSpacing.xs) {
                                    SubjectPoster(
                                        rawURL: subject.cover,
                                        quality: container.preferences?.coverQuality ?? .default,
                                        cornerRadius: ChogumiRadius.xs,
                                        aspectRatio: ReaderLayoutMetrics.blogBookmarkPosterSize.width
                                            / ReaderLayoutMetrics.blogBookmarkPosterSize.height,
                                        maxPixelSize: 120
                                    )
                                    .frame(
                                        width: ReaderLayoutMetrics.blogBookmarkPosterSize.width,
                                        height: ReaderLayoutMetrics.blogBookmarkPosterSize.height
                                    )

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(verbatim: subject.displayName)
                                            .font(ChogumiTypography.body.weight(.semibold))
                                            .foregroundStyle(ChogumiColors.inkPrimary)
                                            .lineLimit(1)

                                        Text(verbatim: "关联\(subject.type.displayName)")
                                            .font(ChogumiTypography.meta)
                                            .foregroundStyle(ChogumiColors.inkSecondary)
                                            .lineLimit(1)
                                    }

                                    Image(systemName: "chevron.right")
                                        .font(ChogumiTypography.badge.weight(.semibold))
                                        .foregroundStyle(ChogumiColors.inkTertiary)
                                        .accessibilityHidden(true)
                                }
                                .frame(maxWidth: ReaderLayoutMetrics.blogBookmarkMaxWidth, alignment: .leading)
                                .padding(.vertical, ChogumiSpacing.sm)
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text(verbatim: "查看关联\(subject.type.displayName) \(subject.displayName)"))
                        }
                    }
                    .padding(.horizontal, ChogumiReadingMetrics.horizontalMargin)
                }
                .scrollIndicators(.hidden)
                .scrollClipDisabled()
            }

            ChogumiCommentFloorDivider()
        }
        .padding(.vertical, ChogumiSpacing.xs)
    }

    // MARK: - 留言区（严格无贴贴，allowedReactions 恒为空）

    @ViewBuilder
    private func commentsSection(
        details: BlogDetailsBo,
        reading: FloorReading,
        activeHighlightPostId: Int?,
        proxy: ScrollViewProxy
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Rectangle()
                .fill(ChogumiColors.surface)
                .frame(height: ChogumiSpacing.xs)
                .accessibilityHidden(true)

            HStack(alignment: .center, spacing: ChogumiSpacing.xs) {
                Text(verbatim: "全部留言")
                    .font(ChogumiTypography.sectionTitle)
                    .foregroundStyle(ChogumiColors.inkPrimary)

                Text(verbatim: String(max(details.replies, reading.floors.count)))
                    .font(ChogumiTypography.numericBadge)
                    .foregroundStyle(ChogumiColors.inkSecondary)

                Spacer(minLength: 0)

                if model.authorOnly {
                    Button {
                        withAnimation(ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion, allowCrossFade: false)) {
                            model.authorOnly = false
                        }
                    } label: {
                        HStack(spacing: ChogumiSpacing.xxs) {
                            Text(verbatim: "只看作者")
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

            switch model.commentsLoad {
            case .pending:
                ChogumiCommentFloorSkeletonListView(count: 3)

            case .failed(let failure):
                SectionFailureView(failure: failure) {
                    Task { await model.refreshCommentsOnly() }
                }

            case .ready:
                if model.blockedUsers == nil {
                    ChogumiCommentFloorSkeletonListView(count: 3)
                } else if reading.floors.isEmpty {
                    EmptyWireframeView(
                        style: .list,
                        title: model.authorOnly ? "作者暂未在留言区回复" : "还没有人留言",
                        message: model.authorOnly
                            ? "关闭「只看作者」即可浏览全部读者留言。"
                            : "轻点右下角按钮，写下对这篇日志的想法。"
                    )
                    .padding(.horizontal, ChogumiReadingMetrics.horizontalMargin)
                    .padding(.vertical, ChogumiSpacing.lg)
                } else {
                    let firstFloorAnchorId = reading.floors.first?.thread.anchor.id
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(reading.floors, id: \.thread.anchor.id) { floor in
                            VStack(alignment: .leading, spacing: 0) {
                                if floor.thread.anchor.id != firstFloorAnchorId {
                                    ChogumiCommentFloorDivider()
                                }

                                ChogumiCommentFloorView(
                                    thread: floor.thread,
                                    contentKeyPrefix: "blog-comment-\(String(blogId))",
                                    opCreatorId: (details.author?.id ?? 0) > 0 ? details.author?.id : nil,
                                    opBadgeTitle: "作者",
                                    floorNumber: floor.number,
                                    highlightedPostId: activeHighlightPostId,
                                    allowedReactions: reactionsOf(surface: model.surface),
                                    isReplyDisabled: model.composerStore.isSending,
                                    quoteTargets: reading.quoteTargets,
                                    onQuoteTapWithOrigin: { targetPostId, originPostId, originFloor in
                                        model.quoteJumpState.jump(
                                            from: originPostId,
                                            originFloorLabel: originFloor,
                                            to: targetPostId
                                        )
                                        scrollToPost(targetPostId, proxy: proxy, reading: reading)
                                    },
                                    expansionStore: floorExpansionStore,
                                    container: container,
                                    onOpenUser: navigation.onOpenUser,
                                    onRoute: { route in
                                        navigation.dispatch(route)
                                    },
                                    onOpenExternalURL: navigation.onOpenExternalURL,
                                    onReply: { item in
                                        floorAnchorController.cancel()
                                        let author = userDisplayNameOf(
                                            username: item.creatorUsername,
                                            nickname: item.creatorNickname,
                                            uid: item.creatorId
                                        )
                                        model.selectReplyTarget(
                                            ReaderReplyTarget(
                                                postId: item.id,
                                                replyToId: floor.thread.anchor.id,
                                                floorLabel: "#\(String(floor.number))",
                                                authorName: author,
                                                rawQuoteContent: item.content
                                            )
                                        )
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
                            }
                            .id(floor.thread.anchor.id)
                        }
                    }
                }
            }
        }
    }

    // MARK: - 顶栏菜单

    private var blogSortFilterMenu: some View {
        Menu {
            Section("留言排序") {
                ForEach(TopicSort.allCases, id: \.self) { option in
                    Button {
                        floorAnchorController.cancel()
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
                floorAnchorController.cancel()
                withAnimation(ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion, allowCrossFade: false)) {
                    model.authorOnly.toggle()
                }
            } label: {
                if model.authorOnly {
                    SwiftUI.Label {
                        Text(verbatim: "只看作者")
                    } icon: {
                        Image(systemName: "checkmark")
                    }
                } else {
                    Text(verbatim: "只看作者")
                }
            }
        } label: {
            Image(systemName: "arrow.up.arrow.down")
        }
        .accessibilityLabel(Text(verbatim: "排序与筛选"))
    }

    private var blogMoreMenu: some View {
        Menu {
            Menu {
                ForEach(ReadingTextSize.allCases, id: \.self) { size in
                    Button {
                        model.selectReadingTextSize(size)
                    } label: {
                        if model.readingTextSize == size {
                            SwiftUI.Label {
                                Text(verbatim: PreferencesAndStatsDisplayText.label(for: size))
                            } icon: {
                                Image(systemName: "checkmark")
                            }
                        } else {
                            Text(verbatim: PreferencesAndStatsDisplayText.label(for: size))
                        }
                    }
                }
            } label: {
                SwiftUI.Label {
                    Text(
                        verbatim: "正文字号（\(PreferencesAndStatsDisplayText.label(for: model.readingTextSize))）"
                    )
                } icon: {
                    Image(systemName: "textformat.size")
                }
            }

            Divider()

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

    // MARK: - 楼层定位

    private func scrollToPost(_ targetPostId: Int, proxy: ScrollViewProxy, reading: FloorReading) {
        floorAnchorController.jump(
            to: targetPostId,
            reading: reading,
            proxy: proxy,
            expansionStore: floorExpansionStore
        )
    }

    private func scrollToFocusedFloorIfNeeded(proxy: ScrollViewProxy, reading: FloorReading) {
        floorAnchorController.consumeInitialFocusIfNeeded(
            focusPostId: focusPostId,
            reading: reading,
            proxy: proxy,
            expansionStore: floorExpansionStore
        ) { focusedId in
            model.quoteJumpState.focusDeepLink(postId: focusedId)
        }
    }
}

#if DEBUG
#Preview("Blog Screen") {
    let container = AppContainer()
    let now = container.appTime.nowMillis
    let author = UserBo(id: 201, username: "linhai", nickname: "林海听风")
    let details = BlogDetailsBo(
        id: 35012,
        title: "在沉默与留白之间：重看《水星领航员》的节奏美学",
        content: """
        空气系动画最难把握的从不是缓慢本身，而是在看似毫无波澜的日常切片中，让观众自然感知到时间的流逝与季节的更替。

        [quote]真正留在记忆里的，往往不是宏大转折，而是午后阳光斜穿过贡多拉船桨时的那一声轻响。[/quote]

        当我们今天在快节奏的短剪辑里习惯了密集刺激，回头再看新威尼斯的石板路与风铃，才会明白留白本身就是最有力的叙事节奏。
        """,
        replies: 6,
        createdAtMillis: now - 86_400_000 * 3,
        author: author
    )
    let subjects = [
        TopicSubjectBo(id: 531, type: .anime, name: "ARIA The ORIGINATION", nameCn: "水星领航员 第三季", cover: nil),
        TopicSubjectBo(id: 2088, type: .book, name: "Yokohama Kaidashi Kikou", nameCn: "横滨购物纪行", cover: nil),
    ]
    let comments = [
        CommentThreadBo(
            anchor: CommentItemBo(
                id: 70001,
                mainId: 35012,
                relatedId: 0,
                creatorId: 301,
                creatorNickname: "青叶",
                creatorUsername: "aoba",
                creatorAvatar: nil,
                content: "写得非常温柔！水星领航员第三季第九话每次重看还是会被打动。",
                createdAtMillis: now - 5 * 3_600_000,
                state: .normal
            ),
            replies: [
                CommentItemBo(
                    id: 70002,
                    mainId: 35012,
                    relatedId: 70001,
                    creatorId: 201,
                    creatorNickname: "林海听风",
                    creatorUsername: "linhai",
                    creatorAvatar: nil,
                    content: "谢谢阅读，那一话的配乐与氛围确实无可替代。",
                    createdAtMillis: now - 4 * 3_600_000,
                    state: .normal
                ),
            ]
        ),
    ]
    let vm = BlogViewModel(
        previewBlogId: 35012,
        details: details,
        subjects: subjects,
        comments: comments,
        container: container
    )
    NavigationStack {
        BlogScreen(previewModel: vm)
    }
    .environment(\.chogumiImageProvider, container.imageDataProvider)
    .environment(\.chogumiMediaURLResolver, container.mediaURLResolver)
}
#endif
