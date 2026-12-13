import ChogumiData
import ChogumiModel
import ChogumiUI
import SwiftUI

// MARK: - 作品详情底部社区流（无框线滑轨摘要 + 吐槽流）

struct SubjectCommunitySectionView: View {
    let subject: SubjectBo
    let reviewsCount: Int?
    let topicsCount: Int?
    let indexesCount: Int?
    let reviewsPreviewLoad: Load<[SlimBlogBo]>
    let topicsPreviewLoad: Load<[SubjectTopicBo]>
    let indexesPreviewLoad: Load<[IndexBo]>
    let recentCollectors: [SubjectCollectorBo]
    let selectedCommentFilter: CollectionType?
    let commentsList: PagedList<CommentThreadBo>
    var isBlocklistReady: Bool = true
    var mutatingReactionCommentIds: Set<Int> = []
    var avatarRingColor: Color = ChogumiColors.canvas
    var collectorsTransitionSourceID: ChogumiTransitionSourceID? = nil
    var transitionNamespace: Namespace.ID? = nil
    let container: AppContainer
    let navigation: SubjectNavigationActions
    let onOpenCollectors: @MainActor () -> Void
    let onRetryCommunitySummary: @MainActor () -> Void
    let onSelectCommentFilter: @MainActor (CollectionType?) -> Void
    let onLoadMoreComments: @MainActor () -> Void
    let onRetryComments: @MainActor () -> Void
    let onToggleReaction: @MainActor (Int, Int?) -> Void
    var onShowReactionUsers: (@MainActor (Int, Int) -> Void)? = nil
    var onModerate: (@MainActor (CommentFloorModerationAction) -> Void)? = nil

    @Environment(\.chogumiMediaURLResolver) private var mediaResolver
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var digestTabNamespace
    @State private var selectedDigestTab: SubjectCommunityDigestTab = .reviews
    @State private var floorExpansionStore = CommentFloorExpansionStore()

    var body: some View {
        VStack(alignment: .leading, spacing: ChogumiSpacing.xl) {
            communityDigestSection

            commentsStreamSection
        }
    }

    // MARK: 1. 社区与解读（无框线滑轨摘要 + 精选「谁在看」头部入口）

    private var communityDigestSection: some View {
        VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
            communityHeaderRow

            digestTabStrip

            digestContentList
        }
    }

    private var communityHeaderRow: some View {
        let watching = WatchingRowPresentation(subject: subject)
        let curatedAvatars = curatedWatchingAvatars

        return HStack(alignment: .center, spacing: ChogumiSpacing.xs) {
            Text(verbatim: "社区与解读")
                .font(ChogumiTypography.sectionTitle)
                .foregroundStyle(ChogumiColors.inkPrimary)

            Spacer(minLength: ChogumiSpacing.xs)

            if !watching.metaParts.isEmpty || !recentCollectors.isEmpty {
                Button(action: onOpenCollectors) {
                    HStack(spacing: ChogumiSpacing.xs) {
                        if !curatedAvatars.isEmpty {
                            StackedAvatarCluster(
                                items: curatedAvatars,
                                avatarSize: SubjectDetailMetrics.communityDigestAvatarSize,
                                maxVisible: SubjectDetailMetrics.communityDigestAvatarLimit,
                                ringColor: avatarRingColor
                            )
                        }

                        Text(verbatim: watching.compactHeaderLabel)
                            .font(ChogumiTypography.actionSecondary.monospacedDigit())
                            .foregroundStyle(ChogumiColors.inkSecondary)
                            .lineLimit(1)

                        Image(systemName: "chevron.right")
                            .font(ChogumiTypography.badge)
                            .foregroundStyle(ChogumiColors.inkTertiary)
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: ChogumiControlMetrics.secondaryButtonHitHeight)
                    .chogumiZoomSource(
                        id: collectorsTransitionSourceID,
                        in: transitionNamespace,
                        cornerRadius: ChogumiRadius.md
                    )
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: "\(watching.compactHeaderLabel)，查看收藏动态"))
            }
        }
        .padding(.horizontal, ChogumiSpacing.md)
    }

    private var curatedWatchingAvatars: [StackedAvatarItem] {
        let candidates = recentCollectors.map { collector in
            let rawAvatar = collector.user.avatarURL
            let isDefault = mediaResolver.isDefaultAvatarURL(rawAvatar)
            let resolvedURL = isDefault
                ? nil
                : mediaResolver.coverURL(raw: rawAvatar, quality: .auto, widthPx: 96)
            return WatchingAvatarCandidate(
                id: String(collector.user.id),
                avatarURL: resolvedURL,
                isDefaultAvatar: isDefault,
                fallbackInitial: collector.user.displayName,
                seed: collector.user.id
            )
        }
        return WatchingRowPresentation.selectCuratedAvatars(
            candidates,
            limit: SubjectDetailMetrics.communityDigestAvatarLimit
        )
    }

    private var digestTabStrip: some View {
        HStack(spacing: ChogumiSpacing.lg) {
            ForEach(SubjectCommunityDigestTab.allCases) { tab in
                let isSelected = selectedDigestTab == tab
                let tabCount = count(for: tab)

                Button {
                    guard selectedDigestTab != tab else { return }
                    selectedDigestTab = tab
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: ChogumiSpacing.xxs) {
                        Text(verbatim: tab.title)
                            .font(ChogumiTypography.actionSecondary.weight(.semibold))
                            .lineLimit(1)
                            .hidden()
                            .overlay {
                                Text(verbatim: tab.title)
                                    .font(
                                        isSelected
                                            ? ChogumiTypography.actionSecondary.weight(.semibold)
                                            : ChogumiTypography.actionSecondary
                                    )
                                    .foregroundStyle(isSelected ? ChogumiColors.inkPrimary : ChogumiColors.inkTertiary)
                                    .lineLimit(1)
                            }

                        if let tabCount {
                            Text(verbatim: String(tabCount))
                                .font(ChogumiTypography.numericBadge)
                                .foregroundStyle(isSelected ? ChogumiColors.inkSecondary : ChogumiColors.inkTertiary)
                                .lineLimit(1)
                                .contentTransition(.numericText())
                        }
                    }
                    .padding(.top, ChogumiSpacing.xxs)
                    .padding(.bottom, ChogumiSpacing.sm)
                    .frame(minHeight: ChogumiControlMetrics.secondaryButtonHitHeight, alignment: .bottom)
                    .overlay(alignment: .bottom) {
                        if isSelected {
                            Capsule()
                                .fill(ChogumiColors.inkPrimary)
                                .frame(height: SubjectDetailMetrics.communityDigestTabIndicatorHeight)
                                .matchedGeometryEffect(
                                    id: reduceMotion
                                        ? "communityDigestTabIndicator-\(tab.rawValue)"
                                        : "communityDigestTabIndicator",
                                    in: digestTabNamespace
                                )
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }

            Spacer(minLength: 0)
        }
        .animation(
            ChogumiMotion.resolved(ChogumiMotion.indicatorSpring, reducedMotion: reduceMotion),
            value: selectedDigestTab
        )
        .padding(.horizontal, ChogumiSpacing.md)
        .background(alignment: .bottom) {
            digestHairline
                .padding(.horizontal, ChogumiSpacing.md)
        }
    }

    private var digestContentList: some View {
        ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 0) {
                switch selectedDigestTab {
                case .reviews:
                    digestTabBody(tab: .reviews, load: reviewsPreviewLoad) { items in
                        reviewsDigestRows(items)
                    }
                case .topics:
                    digestTabBody(tab: .topics, load: topicsPreviewLoad) { items in
                        topicsDigestRows(items)
                    }
                case .indexes:
                    digestTabBody(tab: .indexes, load: indexesPreviewLoad) { items in
                        indexesDigestRows(items)
                    }
                }
            }
            .id(selectedDigestTab)
            .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(.horizontal, ChogumiSpacing.md)
        .animation(
            ChogumiMotion.resolved(ChogumiMotion.stageCrossfade, reducedMotion: reduceMotion),
            value: selectedDigestTab
        )
    }

    @ViewBuilder
    private func digestTabBody<Item, Content: View>(
        tab: SubjectCommunityDigestTab,
        load: Load<[Item]>,
        @ViewBuilder content: ([Item]) -> Content
    ) -> some View {
        switch load {
        case .pending:
            digestSkeletonRows
        case .failed(let failure):
            SectionFailureView(failure: failure, onRetry: onRetryCommunitySummary)
                .padding(.vertical, ChogumiSpacing.sm)
            digestFooterActionRow(for: tab)
        case .ready(let items, _):
            if !isBlocklistReady {
                digestSkeletonRows
            } else {
                content(items)
                digestFooterActionRow(for: tab)
            }
        }
    }

    private var digestSkeletonRows: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(0..<SubjectDetailMetrics.communityDigestSkeletonRowCount, id: \.self) { index in
                if index > 0 {
                    digestHairline
                }

                VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                    ChogumiCornerShape(radius: ChogumiRadius.xs)
                        .fill(ChogumiColors.skeletonFill)
                        .frame(
                            maxWidth: index == 0 ? .infinity : SubjectDetailMetrics.communityDigestSkeletonTitleWidth
                        )
                        .frame(height: ChogumiControlMetrics.skeletonBodyHeight)

                    ChogumiCornerShape(radius: ChogumiRadius.xs)
                        .fill(ChogumiColors.skeletonFill)
                        .frame(maxWidth: .infinity)
                        .frame(height: ChogumiControlMetrics.skeletonBodyHeight)

                    ChogumiCornerShape(radius: ChogumiRadius.xs)
                        .fill(ChogumiColors.skeletonFill)
                        .frame(
                            width: SubjectDetailMetrics.communityDigestSkeletonMetaWidth,
                            height: ChogumiSpacing.sm
                        )
                }
                .padding(.vertical, ChogumiSpacing.sm)
            }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func reviewsDigestRows(_ previewReviews: [SlimBlogBo]) -> some View {
        let items = Array(previewReviews.prefix(SubjectDetailMetrics.communityDigestReviewPreviewLimit))
        if items.isEmpty {
            digestEmptyRow(SubjectCommunityDigestTab.reviews.emptyMessage)
        } else {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, review in
                if index > 0 {
                    digestHairline
                }
                reviewDigestRow(review)
            }
        }
    }

    private func reviewDigestRow(_ review: SlimBlogBo) -> some View {
        let authorName = review.author?.displayName ?? "匿名用户"
        let timeText = ChogumiTextFormatting.relativeTimeText(
            millis: review.createdAtMillis,
            nowMillis: container.appTime.nowMillis,
            timeZone: BangumiSite.displayTimeZone
        )
        let excerpt = review.summary.trimmingCharacters(in: .whitespacesAndNewlines)

        return Button {
            navigation.onOpenBlog(review.id, nil)
        } label: {
            ChogumiEditorialCornerRow(
                title: review.title,
                excerpt: excerpt.isEmpty ? nil : excerpt,
                subtitle: authorName,
                subtitleColor: ChogumiColors.inkTertiary,
                trailingDate: timeText,
                trailingDateColor: ChogumiColors.inkTertiary,
                rowSpacing: ChogumiSpacing.xxs,
                hasTopTrailing: review.replies > 0
            ) {
                ChogumiReplyCountPill(count: review.replies)
            }
            .padding(.vertical, ChogumiSpacing.sm)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func topicsDigestRows(_ previewTopics: [SubjectTopicBo]) -> some View {
        let items = Array(previewTopics.prefix(SubjectDetailMetrics.communityDigestRowPreviewLimit))
        if items.isEmpty {
            digestEmptyRow(SubjectCommunityDigestTab.topics.emptyMessage)
        } else {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, topic in
                if index > 0 {
                    digestHairline
                }
                topicDigestRow(topic)
            }
        }
    }

    private func topicDigestRow(_ topic: SubjectTopicBo) -> some View {
        let creatorName = topic.creator?.displayName ?? "用户"
        let activeMillis = topic.updatedAtMillis > 0 ? topic.updatedAtMillis : topic.createdAtMillis
        let timeText = ChogumiTextFormatting.relativeTimeText(
            millis: activeMillis,
            nowMillis: container.appTime.nowMillis,
            timeZone: BangumiSite.displayTimeZone
        )

        return Button {
            navigation.onOpenTopic(.subject, topic.id, nil)
        } label: {
            ChogumiEditorialCornerRow(
                title: topic.title,
                subtitle: creatorName,
                subtitleColor: ChogumiColors.inkTertiary,
                trailingDate: timeText,
                trailingDateColor: ChogumiColors.inkTertiary,
                rowSpacing: ChogumiSpacing.xxs,
                hasTopTrailing: topic.replyCount > 0
            ) {
                ChogumiReplyCountPill(count: topic.replyCount)
            }
            .padding(.vertical, ChogumiSpacing.sm)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func indexesDigestRows(_ previewIndexes: [IndexBo]) -> some View {
        let items = Array(previewIndexes.prefix(SubjectDetailMetrics.communityDigestRowPreviewLimit))
        if items.isEmpty {
            digestEmptyRow(SubjectCommunityDigestTab.indexes.emptyMessage)
        } else {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, indexItem in
                if index > 0 {
                    digestHairline
                }
                indexDigestRow(indexItem)
            }
        }
    }

    private func indexDigestRow(_ indexItem: IndexBo) -> some View {
        let creatorName = indexItem.creator?.displayName ?? ""
        let totalText = indexItem.total > 0 ? "共 \(String(indexItem.total)) 项" : ""
        let dateText = ChogumiTextFormatting.relativeTimeText(
            millis: indexItem.createdAtMillis,
            nowMillis: container.appTime.nowMillis,
            timeZone: BangumiSite.displayTimeZone
        )

        return Button {
            navigation.onOpenIndex(indexItem.id)
        } label: {
            ChogumiEditorialCornerRow(
                title: indexItem.title,
                subtitle: creatorName,
                subtitleColor: ChogumiColors.inkTertiary,
                trailingDate: dateText,
                trailingDateColor: ChogumiColors.inkTertiary,
                rowSpacing: ChogumiSpacing.xxs,
                hasTopTrailing: !totalText.isEmpty
            ) {
                Text(verbatim: totalText)
                    .font(ChogumiTypography.meta.monospacedDigit())
                    .foregroundStyle(ChogumiColors.inkSecondary)
                    .lineLimit(1)
            }
            .padding(.vertical, ChogumiSpacing.sm)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func digestEmptyRow(_ message: String) -> some View {
        Text(verbatim: message)
            .font(ChogumiTypography.body)
            .foregroundStyle(ChogumiColors.inkTertiary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, ChogumiSpacing.md)
    }

    private func digestFooterActionRow(for tab: SubjectCommunityDigestTab) -> some View {
        let label = tab.footerTitle(count: count(for: tab))
        return VStack(alignment: .leading, spacing: 0) {
            digestHairline

            Button {
                openSecondaryCommunityList(for: tab)
            } label: {
                HStack(spacing: ChogumiSpacing.xs) {
                    Text(verbatim: label)
                        .font(ChogumiTypography.actionSecondary.monospacedDigit())
                        .foregroundStyle(ChogumiColors.accent)
                        .lineLimit(1)

                    Spacer(minLength: ChogumiSpacing.xs)

                    Image(systemName: "chevron.right")
                        .font(ChogumiTypography.badge)
                        .foregroundStyle(ChogumiColors.accent)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: ChogumiControlMetrics.secondaryButtonHitHeight)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
    }

    private var digestHairline: some View {
        Rectangle()
            .fill(ChogumiColors.strokeSubtle)
            .frame(height: ChogumiControlMetrics.strokeHairlineWidth)
            .accessibilityHidden(true)
    }

    private func count(for tab: SubjectCommunityDigestTab) -> Int? {
        switch tab {
        case .reviews: reviewsCount
        case .topics: topicsCount
        case .indexes: indexesCount
        }
    }

    private func openSecondaryCommunityList(for tab: SubjectCommunityDigestTab) {
        switch tab {
        case .reviews:
            navigation.onOpenReviews(subject.id)
        case .topics:
            navigation.onOpenTopics(subject.id)
        case .indexes:
            navigation.onOpenIndexes(subject.id)
        }
    }

    // MARK: 2. 吐槽流（状态筛选菜单 + BBCode 正文 + 8 表情贴贴 + 触底续取）

    private var commentsStreamSection: some View {
        VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
            HStack(alignment: .firstTextBaseline, spacing: ChogumiSpacing.xs) {
                Text(verbatim: "吐槽")
                    .font(ChogumiTypography.sectionTitle)
                    .foregroundStyle(ChogumiColors.inkPrimary)

                if commentsList.total > 0 {
                    Text(verbatim: String(commentsList.total))
                        .font(ChogumiTypography.numericBadge)
                        .foregroundStyle(ChogumiColors.inkSecondary)
                }

                Spacer(minLength: ChogumiSpacing.xs)

                commentFilterMenu
            }
            .padding(.horizontal, ChogumiReadingMetrics.horizontalMargin)

            let isAdvancingEmptyFilteredPage = commentsList.items.isEmpty
                && (
                    commentsList.isLoading
                    || commentsList.isLoadingMore
                    || (!isBlocklistReady && commentsList.error == nil && commentsList.loadMoreError == nil)
                    || (commentsList.hasMore && commentsList.error == nil && commentsList.loadMoreError == nil)
                )

            ZStack(alignment: .topLeading) {
                Group {
                    if isAdvancingEmptyFilteredPage {
                        ChogumiCommentFloorSkeletonListView(count: 3)
                    } else if let error = commentsList.error ?? commentsList.loadMoreError, commentsList.items.isEmpty {
                        SectionFailureView(
                            failure: error,
                            onRetry: commentsList.error != nil ? onRetryComments : onLoadMoreComments
                        )
                    } else if commentsList.isConfirmedEmpty {
                        EmptyWireframeView(
                            style: .list,
                            title: "暂无吐槽",
                            message: selectedCommentFilter == nil
                                ? "还没有用户留下收藏短评。"
                                : "当前筛选状态下暂无收藏短评。"
                        )
                        .padding(.horizontal, ChogumiReadingMetrics.horizontalMargin)
                    } else {
                        let firstAnchorId = commentsList.items.first?.anchor.id
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(commentsList.items, id: \.anchor.id) { thread in
                                VStack(alignment: .leading, spacing: 0) {
                                    if thread.anchor.id != firstAnchorId {
                                        ChogumiCommentFloorDivider()
                                    }

                                    ChogumiCommentFloorView(
                                        thread: thread,
                                        contentKeyPrefix: "subject-collect",
                                        subjectType: subject.type,
                                        publicRatingsEnabled: container.resolvedFeatures.publicRatings,
                                        allowedReactions: subjectCollectReactions,
                                        mutatingReactionIds: mutatingReactionCommentIds,
                                        expansionStore: floorExpansionStore,
                                        container: container,
                                        onOpenUser: navigation.onOpenUser,
                                        onRoute: { route in
                                            navigation.dispatch(route)
                                        },
                                        onOpenExternalURL: navigation.onOpenExternalURL,
                                        onToggleReaction: { itemId, value in
                                            onToggleReaction(itemId, value)
                                        },
                                        onShowReactionUsers: onShowReactionUsers,
                                        surface: .subjectComments(subjectId: subject.id),
                                        onModerate: onModerate
                                    )
                                }
                                .id(thread.anchor.id)
                            }

                            ChogumiPaginationFooter(list: commentsList, onLoadMore: onLoadMoreComments)
                        }
                    }
                }
                .id(selectedCommentFilter)
                .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .animation(
                ChogumiMotion.resolved(ChogumiMotion.stageCrossfade, reducedMotion: reduceMotion),
                value: selectedCommentFilter
            )
        }
        .task(id: [commentsList.nextOffset ?? -1, isBlocklistReady ? 1 : 0, commentsList.items.isEmpty ? 1 : 0]) {
            if isBlocklistReady,
               commentsList.items.isEmpty,
               commentsList.hasMore,
               !commentsList.isLoading,
               !commentsList.isLoadingMore,
               commentsList.error == nil,
               commentsList.loadMoreError == nil {
                onLoadMoreComments()
            }
        }
    }

    private var commentFilterMenu: some View {
        let activeLabel = selectedCommentFilter.map { $0.displayLabel(for: subject.type) } ?? "全部状态"

        return Menu {
            Button {
                onSelectCommentFilter(nil)
            } label: {
                if selectedCommentFilter == nil {
                    SwiftUI.Label {
                        Text(verbatim: "全部状态")
                    } icon: {
                        Image(systemName: "checkmark")
                    }
                } else {
                    Text(verbatim: "全部状态")
                }
            }

            ForEach(CollectionType.progressDisplayOrder, id: \.self) { choice in
                Button {
                    onSelectCommentFilter(choice)
                } label: {
                    if selectedCommentFilter == choice {
                        SwiftUI.Label {
                            Text(verbatim: choice.displayLabel(for: subject.type))
                        } icon: {
                            Image(systemName: "checkmark")
                        }
                    } else {
                        Text(verbatim: choice.displayLabel(for: subject.type))
                    }
                }
            }
        } label: {
            HStack(spacing: ChogumiSpacing.xxs) {
                Text(verbatim: activeLabel)
                    .font(ChogumiTypography.badge)
                Image(systemName: "line.3.horizontal.decrease")
                    .font(ChogumiTypography.badge)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(selectedCommentFilter == nil ? ChogumiColors.inkSecondary : ChogumiColors.accent)
            .padding(.horizontal, ChogumiSpacing.sm)
            .padding(.vertical, ChogumiSpacing.xs)
            .background(.ultraThinMaterial, in: .capsule)
            .overlay {
                Capsule()
                    .strokeBorder(ChogumiColors.strokeSubtle, lineWidth: ChogumiControlMetrics.strokeHairlineWidth)
            }
            .frame(minHeight: ChogumiControlMetrics.secondaryButtonHitHeight)
            .contentShape(.capsule)
            .animation(
                ChogumiMotion.resolved(ChogumiMotion.stageCrossfade, reducedMotion: reduceMotion),
                value: selectedCommentFilter
            )
        }
    }
}

#if DEBUG
#Preview("Subject Community Digest - Light & Dark") {
    let container = AppContainer()
    let subject = SubjectBo(
        id: 400_602,
        type: .anime,
        name: "葬送のフリーレン",
        nameCn: "葬送的芙莉莲",
        collectionWish: 4_167,
        collectionCollect: 683,
        collectionDoing: 19_235
    )
    let reviews = [
        SlimBlogBo(
            id: 1,
            title: "从「失范的日常」到青春期的隐秘焦虑：第 6 话剧作结构拆解",
            summary: "表面是无厘头高频吐槽，实则每一场会议都在用反差节奏包裹角色对未来的不安与自我认同。",
            replies: 38,
            createdAtMillis: container.appTime.nowMillis - 3_600_000 * 5,
            author: UserBo(id: 101, username: "blue", nickname: "青空记录者")
        ),
        SlimBlogBo(
            id: 2,
            title: "为何这部作品的镜头留白反而比台词更有情绪张力",
            summary: "导演刻意放慢了关键对白后的 0.6 秒空镜，让观众在静默里自行补完情感余韵。",
            replies: 21,
            createdAtMillis: container.appTime.nowMillis - 3_600_000 * 48,
            author: UserBo(id: 102, username: "lens", nickname: "分镜观察员")
        ),
    ]
    let collectors = [
        SubjectCollectorBo(
            user: UserBo(id: 201, username: "lin", nickname: "林墨", avatarLarge: "https://lain.bgm.tv/pic/user/l/icon.jpg"),
            type: .doing,
            rate: 8,
            updatedAtMillis: container.appTime.nowMillis - 600_000
        ),
        SubjectCollectorBo(
            user: UserBo(id: 202, username: "xia", nickname: "夏树", avatarLarge: "https://lain.bgm.tv/pic/user/l/icon.jpg"),
            type: .doing,
            rate: 9,
            updatedAtMillis: container.appTime.nowMillis - 900_000
        ),
        SubjectCollectorBo(
            user: UserBo(id: 203, username: "k", nickname: "Kuroha"),
            type: .doing,
            rate: 8,
            updatedAtMillis: container.appTime.nowMillis - 1_200_000
        ),
    ]

    ScrollView(.vertical) {
        VStack(spacing: 0) {
            ForEach([ColorScheme.light, ColorScheme.dark], id: \.self) { scheme in
                SubjectCommunitySectionView(
                    subject: subject,
                    reviewsCount: 16,
                    topicsCount: 12,
                    indexesCount: 133,
                    reviewsPreviewLoad: .ready(reviews, fromCache: true),
                    topicsPreviewLoad: .ready([], fromCache: true),
                    indexesPreviewLoad: .ready([], fromCache: true),
                    recentCollectors: collectors,
                    selectedCommentFilter: nil,
                    commentsList: PagedList(items: [], total: 1155, nextOffset: nil, isLoading: false),
                    isBlocklistReady: true,
                    container: container,
                    navigation: .noop,
                    onOpenCollectors: {},
                    onRetryCommunitySummary: {},
                    onSelectCommentFilter: { _ in },
                    onLoadMoreComments: {},
                    onRetryComments: {},
                    onToggleReaction: { _, _ in }
                )
                .padding(.vertical, ChogumiSpacing.md)
                .background(ChogumiColors.canvas)
                .environment(\.colorScheme, scheme)
            }
        }
    }
    .environment(\.chogumiMediaURLResolver, container.mediaURLResolver)
}
#endif
