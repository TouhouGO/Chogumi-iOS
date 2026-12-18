import ChogumiModel
import ChogumiNetwork
import ChogumiUI
import SwiftUI

// MARK: - 动态详情面板（展开动态本体 + reactionTarget 门控贴贴 + 扁平回复楼层 + 折叠式回复拇指坞）

struct TimelineDetailSheetView: View {
    @Bindable var model: TimelineViewModel
    let item: TimelineItemBo
    let container: AppContainer
    let navigation: CircleNavigationActions

    @State private var moderationController: CommentModerationController
    @State private var reactionUsersState = ReactionUsersState()
    @State private var isReactionPopoverPresented = false
    @State private var floorExpansionStore = CommentFloorExpansionStore()
    @State private var floorAnchorController = ReaderFloorAnchorController()
    @Namespace private var replyDockNamespace
    @Environment(\.openURL) private var openURL

    init(
        model: TimelineViewModel,
        item: TimelineItemBo,
        container: AppContainer,
        navigation: CircleNavigationActions
    ) {
        self.model = model
        self.item = item
        self.container = container
        self.navigation = navigation
        self._moderationController = State(initialValue: CommentModerationController(container: container))
    }

    var body: some View {
        let reading = model.detailReading
        let shownReactions = model.detailState.shownReactions(for: item)
        let allowedPalette = item.reactionTarget?.palette ?? []
        let mySelectedReaction = shownReactions.first(where: \.selected)?.value

        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 0) {
                        expandedItemBlock(
                            shownReactions: shownReactions,
                            allowedPalette: allowedPalette,
                            mySelectedReaction: mySelectedReaction
                        )

                        repliesHeaderRow(count: reading.floors.count)

                        repliesBody(reading: reading, proxy: proxy)
                    }
                    .padding(.bottom, ChogumiSpacing.xxl)
                }
                .environment(\.readerFloorAnchorController, floorAnchorController)
                .onScrollPhaseChange { _, newPhase, _ in
                    floorAnchorController.handleScrollPhaseChanged(newPhase)
                }
                .onScrollGeometryChange(for: Int.self) { geometry in
                    let height = geometry.contentSize.height
                    return height.isFinite ? Int(height.rounded()) : 0
                } action: { oldHeight, nextHeight in
                    floorAnchorController.handleContentHeightChanged(
                        CGFloat(nextHeight),
                        previousHeight: CGFloat(oldHeight),
                        proxy: proxy
                    )
                }
                .scrollEdgeEffectStyle(.soft, for: .top)
                .scrollEdgeEffectHidden(true, for: .bottom)
                .refreshable {
                    await model.reloadDetailReplies()
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    ChogumiReplyThumbDock(
                        composer: model.detailReplyComposer,
                        jumpReturnTitle: model.detailQuoteJumpState.returnPillTitle,
                        zoomNamespace: replyDockNamespace,
                        container: container,
                        onOpenComposer: {
                            floorAnchorController.cancel()
                        },
                        onJumpReturn: {
                            if let originId = model.detailQuoteJumpState.consumeReturn() {
                                floorAnchorController.jump(
                                    to: originId,
                                    reading: reading,
                                    proxy: proxy,
                                    expansionStore: floorExpansionStore
                                )
                            }
                        }
                    )
                }
                .ignoresSafeArea(.keyboard, edges: .bottom)
            }
            .chogumiReplyComposerSheet(
                composer: model.detailReplyComposer,
                placeholder: "回复这条动态…支持 BBCode 与表情",
                navigationTitle: "回复动态",
                zoomNamespace: replyDockNamespace,
                container: container,
                onDraftTextChanged: { next in
                    model.handleDetailReplyTextChanged(next)
                },
                onClearReplyTarget: {
                    model.selectDetailReplyTarget(nil)
                },
                onSubmit: {
                    model.requestSubmitDetailReply()
                },
                isTurnstilePresented: $model.isDetailReplyTurnstilePresented,
                onTurnstileVerified: { token in
                    model.completeDetailReplyTurnstile(token: token)
                },
                onTurnstileCancel: {
                    model.cancelDetailReplyTurnstile()
                }
            )
            .onChange(of: model.detailReplySort) { _, _ in
                floorAnchorController.cancel()
            }
            .onChange(of: model.detailReplyOpOnly) { _, _ in
                floorAnchorController.cancel()
            }
            .onDisappear {
                floorAnchorController.cancel()
            }
            .chogumiNoticeBottomInset(ReaderLayoutMetrics.replyDockNoticeExtraInset)
            .chogumiCanvasBackground()
            .navigationTitle("动态详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        model.closeDetail()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel(Text(verbatim: "关闭"))
                    .disabled(model.detailReplyComposer.isSending)
                }

                ToolbarItem(placement: .topBarTrailing) {
                    detailMoreToolbarMenu
                }
            }
            .commentModerationHost(controller: moderationController, container: container)
            .commentReactionUsersHost(
                state: reactionUsersState,
                threads: reading.floors.map(\.thread),
                timelineId: item.id,
                timelineReactions: shownReactions,
                container: container,
                onOpenUser: { userKey in
                    model.closeDetail()
                    navigation.onOpenUser(userKey)
                }
            )
        }
        .interactiveDismissDisabled(model.detailReplyComposer.isSending)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(container.preferredColorScheme)
        .tint(ChogumiColors.accent)
    }

    private var detailMoreToolbarMenu: some View {
        Menu {
            Picker("排序", selection: $model.detailReplySort) {
                ForEach(TopicSort.allCases, id: \.self) { sort in
                    Text(verbatim: CommunityDisplayText.label(for: sort)).tag(sort)
                }
            }

            Divider()

            Toggle(isOn: $model.detailReplyOpOnly) {
                SwiftUI.Label {
                    Text(verbatim: "只看动态作者")
                } icon: {
                    Image(systemName: "person.crop.circle")
                }
            }

            if item.isOwn {
                Divider()
                Button(role: .destructive) {
                    model.pendingDeleteItem = item
                } label: {
                    SwiftUI.Label {
                        Text(verbatim: "删除动态")
                    } icon: {
                        Image(systemName: "trash")
                    }
                }
            }
        } label: {
            Image(systemName: "ellipsis")
        }
        .accessibilityLabel(Text(verbatim: "排序与更多操作"))
        .confirmationDialog(
            "删除这条动态？",
            isPresented: Binding(
                get: { model.isDetailPresented && model.pendingDeleteItem?.id == item.id },
                set: { presented in
                    if !presented, model.pendingDeleteItem?.id == item.id {
                        model.pendingDeleteItem = nil
                    }
                }
            ),
            titleVisibility: .visible
        ) {
            Button("删除动态", role: .destructive) {
                model.confirmDeleteOwnItem()
            }
            Button("取消", role: .cancel) {
                model.pendingDeleteItem = nil
            }
        } message: {
            Text(verbatim: "删除后将无法恢复。")
        }
    }

    // MARK: - 动态本体与贴贴栏

    private func expandedItemBlock(
        shownReactions: [CommentReactionBo],
        allowedPalette: [Int],
        mySelectedReaction: Int?
    ) -> some View {
        let displayName = userDisplayNameOf(
            username: item.user?.username ?? "",
            nickname: item.user?.nickname ?? "",
            uid: item.uid
        )
        let userKey = userKeyOf(username: item.user?.username ?? "", uid: item.uid)
        let timeText = ChogumiTextFormatting.relativeTimeText(
            millis: item.createdAtMillis,
            nowMillis: container.appTime.nowMillis,
            timeZone: BangumiSite.displayTimeZone
        )
        let detailContent = TimelineDetailContentPresentation.resolve(item)

        return VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
            HStack(alignment: .center, spacing: ChogumiSpacing.sm) {
                Button {
                    model.closeDetail()
                    navigation.onOpenUser(userKey)
                } label: {
                    HStack(spacing: ChogumiSpacing.sm) {
                        MonoCircularAvatarView(
                            rawURL: item.user?.avatarURL,
                            name: displayName,
                            seed: item.uid,
                            size: CommentFloorMetrics.mainAvatarSize
                        )

                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: displayName)
                                .font(ChogumiTypography.cardTitle)
                                .foregroundStyle(ChogumiColors.inkPrimary)
                                .lineLimit(1)
                            MetaText(
                                [detailContent.headerVerbText, timeText],
                                font: ChogumiTypography.meta,
                                color: ChogumiColors.inkTertiary
                            )
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)

                Spacer(minLength: 0)
            }

            if detailContent.showsBodyBeforeTargets {
                detailBodySection(detailContent.bodyBBCode)
                detailTargetsSection(detailContent)
            } else {
                detailTargetsSection(detailContent)
                detailBodySection(detailContent.bodyBBCode)
            }

            if !shownReactions.isEmpty || !allowedPalette.isEmpty {
                detailReactionsBar(
                    shownReactions: shownReactions,
                    allowedPalette: allowedPalette,
                    mySelectedReaction: mySelectedReaction
                )
                .padding(.top, ChogumiSpacing.xxs)
            }
        }
        .padding(.horizontal, ChogumiReadingMetrics.horizontalMargin)
        .padding(.vertical, ChogumiSpacing.md)
    }

    @ViewBuilder
    private func detailBodySection(
        _ bodyBBCode: String,
        contentKey: String? = nil
    ) -> some View {
        if !bodyBBCode.isEmpty {
            BBCodeView(
                source: bodyBBCode,
                contentKey: contentKey ?? "tl-detail-\(String(item.id))",
                textSize: container.preferences?.readingTextSize ?? .standard,
                maskStore: container.bbCodeMaskStore,
                imageAspectCache: container.bbCodeImageAspectCache,
                onRoute: { route in
                    model.closeDetail()
                    navigation.dispatch(route)
                },
                onResolveURLRoute: { url in BgmWeb.parseInAppRoute(url.absoluteString) },
                onOpenExternalURL: { url in
                    if let external = navigation.onOpenExternalURL {
                        external(url)
                    } else {
                        openURL(url)
                    }
                }
            )
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private func detailTargetsSection(_ detailContent: TimelineDetailContentPresentation) -> some View {
        if !detailContent.targets.isEmpty {
            VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                ForEach(Array(detailContent.targets.enumerated()), id: \.offset) { index, target in
                    VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                        detailTargetJumpCard(target, shape: detailContent.shape)

                        let perTargetComment = TimelineDetailContentPresentation.targetCommentBBCode(
                            for: target,
                            shape: detailContent.shape
                        )
                        if !perTargetComment.isEmpty {
                            detailBodySection(
                                perTargetComment,
                                contentKey: "tl-detail-\(String(item.id))-target-\(String(index))"
                            )
                        }
                    }
                }
            }
        }
    }

    private func detailReactionsBar(
        shownReactions: [CommentReactionBo],
        allowedPalette: [Int],
        mySelectedReaction: Int?
    ) -> some View {
        let toggleAction: (@MainActor (Int?) -> Void)? = if allowedPalette.isEmpty {
            nil
        } else {
            { targetValue in
                model.toggleDetailReaction(value: targetValue)
            }
        }

        return HStack(alignment: .center, spacing: ChogumiSpacing.xs) {
            if !shownReactions.isEmpty {
                CommentFloorReactionsRowView(
                    activeReactions: shownReactions,
                    allowedReactions: allowedPalette,
                    isDisabled: model.detailState.hasPendingReaction,
                    reactionTarget: .timeline(item.id),
                    onToggleReaction: toggleAction,
                    onShowReactionUsers: { value in
                        reactionUsersState.openTimeline(id: item.id, value: value)
                    }
                )
            }

            if !allowedPalette.isEmpty {
                Button {
                    container.makeLoginGate().run {
                        isReactionPopoverPresented = true
                    }
                } label: {
                    Image(systemName: "plus")
                        .font(ChogumiTypography.badge.weight(.semibold))
                        .foregroundStyle(ChogumiColors.inkSecondary)
                        .frame(
                            width: CommentFloorMetrics.reactionChipMinHeight,
                            height: CommentFloorMetrics.reactionChipMinHeight
                        )
                        .background(ChogumiColors.surface, in: .circle)
                        .overlay {
                            Circle().strokeBorder(
                                ChogumiColors.strokeSubtle,
                                lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                            )
                        }
                }
                .buttonStyle(.plain)
                .disabled(model.detailState.hasPendingReaction)
                .accessibilityLabel(Text(verbatim: "添加贴贴表情"))
                .popover(isPresented: $isReactionPopoverPresented) {
                    ChogumiReactionPickerGridView(
                        allowedReactions: allowedPalette,
                        selectedValue: mySelectedReaction,
                        isDisabled: model.detailState.hasPendingReaction,
                        onSelect: { chosen in
                            isReactionPopoverPresented = false
                            model.toggleDetailReaction(value: chosen)
                        }
                    )
                    .frame(width: ReactionGridLayout.gridWidth(for: allowedPalette.count))
                    .presentationCompactAdaptation(.popover)
                    .environment(\.chogumiImageProvider, container.imageDataProvider)
                    .environment(\.chogumiMediaURLResolver, container.mediaURLResolver)
                    .preferredColorScheme(container.preferredColorScheme)
                    .tint(ChogumiColors.accent)
                }
            }
        }
    }

    private func detailTargetJumpCard(_ target: TimelineTargetBo, shape: TimelineShape) -> some View {
        let cardShape = ChogumiCornerShape(radius: ChogumiRadius.md)
        let subjectTitle = target.subject?.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedTitle = (subjectTitle?.isEmpty == false ? subjectTitle! : target.title)
        let subtitle = TimelineDetailContentPresentation.targetSubtitle(for: target, shape: shape)
        let ratingValue: Double? = if shape == .subject || shape == .strip,
                                      item.isOwn || container.resolvedFeatures.publicRatings,
                                      let rating = target.rating, rating > 0 {
            rating
        } else {
            nil
        }
        let parsedRoute = BgmWeb.parseInAppRoute(target.url)
        let groupSeedKey: String? = if case .group(let name) = parsedRoute { name } else { nil }

        return Button {
            model.closeDetail()
            if let subject = target.subject {
                navigation.onOpenSubject(subject.id)
            } else {
                navigation.openRawURL(target.url) { openURL($0) }
            }
        } label: {
            HStack(alignment: .center, spacing: ChogumiSpacing.sm) {
                detailTargetLeadingVisual(
                    target: target,
                    shape: shape,
                    resolvedTitle: resolvedTitle,
                    groupSeedKey: groupSeedKey
                )

                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: resolvedTitle)
                        .font(ChogumiTypography.body.weight(.semibold))
                        .foregroundStyle(ChogumiColors.inkPrimary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    if !subtitle.isEmpty || ratingValue != nil {
                        HStack(alignment: .center, spacing: ChogumiSpacing.xs) {
                            if !subtitle.isEmpty {
                                Text(verbatim: subtitle)
                                    .font(ChogumiTypography.meta)
                                    .foregroundStyle(ChogumiColors.inkSecondary)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                            }

                            if let ratingValue {
                                HStack(spacing: 2) {
                                    Image(systemName: "star.fill")
                                        .font(ChogumiTypography.badge)
                                        .foregroundStyle(ChogumiColors.ratingStar)
                                        .accessibilityHidden(true)
                                    Text(verbatim: String(format: "%.0f", ratingValue))
                                        .font(ChogumiTypography.badge.weight(.semibold).monospacedDigit())
                                        .foregroundStyle(ChogumiColors.warning)
                                }
                                .fixedSize(horizontal: true, vertical: false)
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel(Text(verbatim: "评分 \(String(format: "%.0f", ratingValue)) 分"))
                            }
                        }
                    }
                }

                Spacer(minLength: 0)

                Image(systemName: "chevron.right")
                    .font(ChogumiTypography.badge.weight(.semibold))
                    .foregroundStyle(ChogumiColors.inkTertiary)
                    .accessibilityHidden(true)
            }
            .padding(ChogumiSpacing.sm)
            .background(ChogumiColors.surface, in: cardShape)
            .overlay {
                cardShape.strokeBorder(
                    ChogumiColors.strokeSubtle,
                    lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                )
            }
            .contentShape(cardShape)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func detailTargetLeadingVisual(
        target: TimelineTargetBo,
        shape: TimelineShape,
        resolvedTitle: String,
        groupSeedKey: String?
    ) -> some View {
        if let subject = target.subject {
            SubjectPoster(
                rawURL: subject.coverURL ?? target.imageURL,
                quality: container.preferences?.coverQuality ?? .default,
                cornerRadius: ChogumiRadius.sm,
                aspectRatio: 3.0 / 4.0,
                showsBorder: true,
                maxPixelSize: 140
            ) {
                EmptyView()
            }
            .frame(width: 36, height: 48)
        } else if shape == .avatars || shape == .mono {
            MonoCircularAvatarView(
                rawURL: target.imageURL,
                name: resolvedTitle,
                seed: target.url.hashValue,
                size: TimelineLayoutMetrics.leadingBlockSize
            )
        } else if let groupSeedKey {
            ChogumiGroupIconView(
                rawURL: target.imageURL,
                title: resolvedTitle,
                seedKey: groupSeedKey,
                size: TimelineLayoutMetrics.leadingBlockSize,
                cornerRadius: TimelineLayoutMetrics.leadingBlockRadius
            )
        }
    }

    private func repliesHeaderRow(count: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ChogumiCommentFloorDivider(horizontalInset: 0)
            HStack {
                Text(verbatim: count > 0 ? "回复 \(String(count))" : "回复")
                    .font(ChogumiTypography.sectionTitle)
                    .foregroundStyle(ChogumiColors.inkPrimary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, ChogumiReadingMetrics.horizontalMargin)
            .padding(.top, ChogumiReadingMetrics.sectionHeaderTopPadding)
            .padding(.bottom, ChogumiReadingMetrics.sectionHeaderBottomPadding)
        }
    }

    @ViewBuilder
    private func repliesBody(reading: FloorReading, proxy: ScrollViewProxy) -> some View {
        switch model.detailRepliesLoad {
        case .pending:
            ChogumiCommentFloorSkeletonListView(count: 3)

        case .failed(let failure):
            SectionFailureView(failure: failure) {
                Task { await model.reloadDetailReplies() }
            }

        case .ready:
            if model.blockedUsers == nil {
                ChogumiCommentFloorSkeletonListView(count: 3)
            } else if reading.floors.isEmpty {
                EmptyWireframeView(
                    style: .list,
                    title: model.detailReplyOpOnly ? "动态作者暂未补充回复" : "还没有人回复",
                    message: model.detailReplyOpOnly
                        ? "关闭「只看动态作者」即可查看全部回复。"
                        : "轻点右下角按钮，写下第一条回复。"
                )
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
                                contentKeyPrefix: "tl-reply-\(String(item.id))",
                                opCreatorId: item.uid,
                                opBadgeTitle: "作者",
                                floorNumber: floor.number,
                                highlightedPostId: model.detailQuoteJumpState.highlightedPostId,
                                allowedReactions: reactionsOf(surface: .timeline(timelineId: item.id)),
                                isReplyDisabled: model.detailReplyComposer.isSending,
                                quoteTargets: reading.quoteTargets,
                                onQuoteTapWithOrigin: { targetPostId, originPostId, originFloor in
                                    model.detailQuoteJumpState.jump(
                                        from: originPostId,
                                        originFloorLabel: originFloor,
                                        to: targetPostId
                                    )
                                    floorAnchorController.jump(
                                        to: targetPostId,
                                        reading: reading,
                                        proxy: proxy,
                                        expansionStore: floorExpansionStore
                                    )
                                },
                                expansionStore: floorExpansionStore,
                                container: container,
                                onOpenUser: { userKey in
                                    model.closeDetail()
                                    navigation.onOpenUser(userKey)
                                },
                                onRoute: { route in
                                    model.closeDetail()
                                    navigation.dispatch(route)
                                },
                                onOpenExternalURL: { url in
                                    if let external = navigation.onOpenExternalURL {
                                        external(url)
                                    } else {
                                        openURL(url)
                                    }
                                },
                                onReply: { comment in
                                    floorAnchorController.cancel()
                                    let authorName = userDisplayNameOf(
                                        username: comment.creatorUsername,
                                        nickname: comment.creatorNickname,
                                        uid: comment.creatorId
                                    )
                                    model.selectDetailReplyTarget(
                                        ReaderReplyTarget(
                                            postId: comment.id,
                                            replyToId: floor.thread.anchor.id,
                                            floorLabel: "#\(String(floor.number))",
                                            authorName: authorName,
                                            rawQuoteContent: comment.content
                                        )
                                    )
                                },
                                onShowReactionUsers: { commentId, value in
                                    reactionUsersState.open(commentId: commentId, value: value)
                                },
                                surface: .timeline(timelineId: item.id),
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
