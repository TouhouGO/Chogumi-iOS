import ChogumiData
import ChogumiModel
import ChogumiUI
import Observation
import SwiftUI

// MARK: - 通用条目社区分页控制器（评论 / 讨论版 / 目录 / 谁在看 共用 Pager + 绝交过滤）

@Observable
@MainActor
private final class SubjectPagedCommunityModel<Item: Identifiable & Sendable> {
    let container: AppContainer
    private(set) var list = PagedList<Item>(isLoading: true)
    private(set) var blockedUsers: BlockedUsers?

    @ObservationIgnored private var pager: Pager<Item, Item>?
    @ObservationIgnored private var blocklistTask: Task<Void, Never>?
    @ObservationIgnored private var hasStarted = false

    init(
        container: AppContainer,
        isBlocked: @escaping (Item, BlockedUsers) -> Bool,
        fetchPage: @escaping @Sendable (Int) async throws -> Outcome<PagedResult<Item>>
    ) {
        self.container = container
        self.pager = Pager(
            read: { [weak self] in
                self?.list ?? PagedList(isLoading: false)
            },
            write: { [weak self] mutate in
                guard let self else { return }
                mutate(&self.list)
            },
            idOf: { $0.id },
            present: { [weak self] raw in
                guard let blocked = self?.blockedUsers else { return [] }
                return raw.filter { !isBlocked($0, blocked) }
            },
            fetchPage: fetchPage
        )
    }

    isolated deinit {
        blocklistTask?.cancel()
    }

    func startIfNeeded<Key: Hashable & Sendable>(initialKey: Key) {
        guard !hasStarted else { return }
        hasStarted = true
        let blocklistRepo = container.blocklistRepository
        blocklistTask = Task { [weak self] in
            let stream = blocklistRepo.current()
            for await blocked in stream {
                guard !Task.isCancelled, let self else { break }
                self.blockedUsers = blocked
                self.pager?.represent()
            }
        }
        pager?.show(initialKey)
    }

    func reload() async {
        pager?.reload(showIndicator: false) { [weak self] failure in
            self?.container.failureNotices.post(failure: failure)
        }
        await pager?.waitForIdle()
    }

    func retry() {
        pager?.refresh()
    }

    func loadMore() {
        pager?.loadMore()
    }
}

private enum SubjectSecondaryRowMetrics {
    static let reviewAvatarSize: CGFloat = 28
}

// MARK: - 1. 作品长评列表页（SubjectReviewsScreen）

struct SubjectReviewsScreen: View {
    let subjectId: Int
    let container: AppContainer
    let navigation: SubjectNavigationActions

    @State private var model: SubjectPagedCommunityModel<SlimBlogBo>
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(
        subjectId: Int,
        container: AppContainer,
        navigation: SubjectNavigationActions = .noop
    ) {
        self.subjectId = subjectId
        self.container = container
        self.navigation = navigation
        let repo = container.subjectCommunityRepository
        self._model = State(
            initialValue: SubjectPagedCommunityModel(
                container: container,
                isBlocked: { blog, blocked in
                    blocked.hides(blog.author?.id)
                },
                fetchPage: { offset in
                    try await outcomeOf {
                        try await repo.getReviews(subjectId: subjectId, limit: 20, offset: offset)
                    }
                }
            )
        )
    }

    var body: some View {
        SubjectPagedListScaffold(
            list: model.list,
            isHoldingForBlocklist: model.blockedUsers == nil,
            emptyTitle: "暂无长篇评论",
            emptyMessage: "还没有用户为这部作品撰写日志评论。",
            onRefresh: { await model.reload() },
            onRetry: { model.retry() },
            onLoadMore: { model.loadMore() }
        ) { blog in
            reviewRowCard(blog)
        }
        .navigationTitle(Text(verbatim: "评论"))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: subjectId) {
            model.startIfNeeded(initialKey: subjectId)
        }
    }

    private func reviewRowCard(_ blog: SlimBlogBo) -> some View {
        let shape = ChogumiCornerShape(radius: ChogumiRadius.lg)
        let authorName = blog.author?.displayName ?? "匿名用户"
        let dateText = ChogumiTextFormatting.relativeTimeText(
            millis: blog.createdAtMillis,
            nowMillis: container.appTime.nowMillis,
            timeZone: BangumiSite.displayTimeZone
        )

        return Button {
            navigation.onOpenBlog(blog.id, nil)
        } label: {
            VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
                HStack(spacing: ChogumiSpacing.xs) {
                    MonoCircularAvatarView(
                        rawURL: blog.author?.avatarURL,
                        name: authorName,
                        seed: blog.author?.id ?? blog.id,
                        size: SubjectSecondaryRowMetrics.reviewAvatarSize
                    )

                    ChogumiTabularMetaRow(
                        leadingText: authorName,
                        trailingText: dateText,
                        font: ChogumiTypography.meta,
                        leadingColor: ChogumiColors.inkSecondary,
                        trailingColor: ChogumiColors.inkTertiary,
                        trailingColumnMinWidth: 0
                    )
                }

                if dynamicTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                        Text(verbatim: blog.title)
                            .font(ChogumiTypography.cardTitle)
                            .foregroundStyle(ChogumiColors.inkPrimary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)

                        if blog.replies > 0 {
                            ChogumiReplyCountPill(count: blog.replies)
                        }
                    }
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: ChogumiSpacing.sm) {
                        Text(verbatim: blog.title)
                            .font(ChogumiTypography.cardTitle)
                            .foregroundStyle(ChogumiColors.inkPrimary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        if blog.replies > 0 {
                            ChogumiReplyCountPill(count: blog.replies)
                                .layoutPriority(1)
                        }
                    }
                }

                if !blog.summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(verbatim: blog.summary.trimmingCharacters(in: .whitespacesAndNewlines))
                        .font(ChogumiTypography.body)
                        .foregroundStyle(ChogumiColors.inkSecondary)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                }
            }
            .padding(ChogumiSpacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(shape.fill(ChogumiColors.elevated))
            .overlay {
                shape.strokeBorder(ChogumiColors.strokeSubtle, lineWidth: ChogumiControlMetrics.strokeHairlineWidth)
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 2. 作品讨论版话题列表页（SubjectTopicsScreen）

struct SubjectTopicsScreen: View {
    let subjectId: Int
    let container: AppContainer
    let navigation: SubjectNavigationActions

    @State private var model: SubjectPagedCommunityModel<SubjectTopicBo>

    init(
        subjectId: Int,
        container: AppContainer,
        navigation: SubjectNavigationActions = .noop
    ) {
        self.subjectId = subjectId
        self.container = container
        self.navigation = navigation
        let repo = container.subjectCommunityRepository
        self._model = State(
            initialValue: SubjectPagedCommunityModel(
                container: container,
                isBlocked: { topic, blocked in
                    blocked.hides(topic.creator?.id)
                },
                fetchPage: { offset in
                    try await outcomeOf {
                        try await repo.getTopics(subjectId: subjectId, limit: 20, offset: offset)
                    }
                }
            )
        )
    }

    var body: some View {
        SubjectPagedListScaffold(
            list: model.list,
            isHoldingForBlocklist: model.blockedUsers == nil,
            emptyTitle: "暂无讨论话题",
            emptyMessage: "讨论版目前还没有相关话题。",
            onRefresh: { await model.reload() },
            onRetry: { model.retry() },
            onLoadMore: { model.loadMore() }
        ) { topic in
            topicRowCard(topic)
        }
        .navigationTitle(Text(verbatim: "讨论版"))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: subjectId) {
            model.startIfNeeded(initialKey: subjectId)
        }
    }

    private func topicRowCard(_ topic: SubjectTopicBo) -> some View {
        SubjectTopicRowCardView(
            topic: topic,
            nowMillis: container.appTime.nowMillis
        ) {
            navigation.onOpenTopic(.subject, topic.id, nil)
        }
    }
}

private struct SubjectTopicRowCardView: View {
    let topic: SubjectTopicBo
    let nowMillis: Int64
    let onTap: @MainActor () -> Void

    var body: some View {
        let shape = ChogumiCornerShape(radius: ChogumiRadius.lg)
        let creatorName = topic.creator?.displayName ?? "用户"
        let activeMillis = topic.updatedAtMillis > 0 ? topic.updatedAtMillis : topic.createdAtMillis
        let timeText = ChogumiTextFormatting.relativeTimeText(
            millis: activeMillis,
            nowMillis: nowMillis,
            timeZone: BangumiSite.displayTimeZone
        )

        Button(action: onTap) {
            ChogumiEditorialCornerRow(
                title: topic.title,
                subtitle: creatorName,
                trailingDate: timeText,
                hasTopTrailing: topic.replyCount > 0
            ) {
                ChogumiReplyCountPill(count: topic.replyCount)
            }
            .padding(ChogumiSpacing.md)
            .background(shape.fill(ChogumiColors.elevated))
            .overlay {
                shape.strokeBorder(ChogumiColors.strokeSubtle, lineWidth: ChogumiControlMetrics.strokeHairlineWidth)
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 3. 收录该作品的目录列表页（SubjectIndexesScreen）

struct SubjectIndexesScreen: View {
    let subjectId: Int
    let container: AppContainer
    let navigation: SubjectNavigationActions

    @State private var model: SubjectPagedCommunityModel<IndexBo>

    init(
        subjectId: Int,
        container: AppContainer,
        navigation: SubjectNavigationActions = .noop
    ) {
        self.subjectId = subjectId
        self.container = container
        self.navigation = navigation
        let repo = container.subjectCommunityRepository
        self._model = State(
            initialValue: SubjectPagedCommunityModel(
                container: container,
                isBlocked: { indexItem, blocked in
                    blocked.hides(indexItem.creator?.id)
                },
                fetchPage: { offset in
                    try await outcomeOf {
                        try await repo.getIndexes(subjectId: subjectId, limit: 20, offset: offset)
                    }
                }
            )
        )
    }

    var body: some View {
        SubjectPagedListScaffold(
            list: model.list,
            isHoldingForBlocklist: model.blockedUsers == nil,
            emptyTitle: "暂未被收入目录",
            emptyMessage: "可点右上角将这部作品收入你的个人目录。",
            onRefresh: { await model.reload() },
            onRetry: { model.retry() },
            onLoadMore: { model.loadMore() }
        ) { indexItem in
            indexRowCard(indexItem)
        }
        .navigationTitle(Text(verbatim: "关联目录"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    container.makeLoginGate().run {
                        navigation.onOpenCollectIndex(IndexTarget(category: .subject, id: subjectId))
                    }
                } label: {
                    Image(systemName: "folder.badge.plus")
                }
                .accessibilityLabel(Text(verbatim: "收入我的目录"))
            }
        }
        .task(id: subjectId) {
            model.startIfNeeded(initialKey: subjectId)
            var lastCount: Int?
            for await count in await container.indexRepository.writes() {
                if Task.isCancelled { break }
                if let lastCount, count != lastCount {
                    await model.reload()
                }
                lastCount = count
            }
        }
    }

    private func indexRowCard(_ indexItem: IndexBo) -> some View {
        SubjectIndexRowCardView(
            indexItem: indexItem,
            nowMillis: container.appTime.nowMillis
        ) {
            navigation.onOpenIndex(indexItem.id)
        }
    }
}

private struct SubjectIndexRowCardView: View {
    let indexItem: IndexBo
    let nowMillis: Int64
    let onTap: @MainActor () -> Void

    var body: some View {
        let shape = ChogumiCornerShape(radius: ChogumiRadius.lg)
        let creator = indexItem.creator
        let creatorName = creator?.displayName ?? ""
        let avatarName = creatorName.isEmpty ? indexItem.title : creatorName
        let avatarSeed = creator?.id ?? indexItem.id
        let countText = indexItem.total > 0 ? "共 \(String(indexItem.total)) 项" : ""
        let dateText = ChogumiTextFormatting.relativeTimeText(
            millis: indexItem.createdAtMillis,
            nowMillis: nowMillis,
            timeZone: BangumiSite.displayTimeZone
        )

        Button(action: onTap) {
            HStack(alignment: .center, spacing: ChogumiSpacing.sm) {
                MonoCircularAvatarView(
                    rawURL: creator?.avatarURL,
                    name: avatarName,
                    seed: avatarSeed,
                    size: ChogumiReadingMetrics.floorMainAvatarSize
                )
                .accessibilityHidden(true)

                ChogumiEditorialCornerRow(
                    title: indexItem.title,
                    subtitle: creatorName,
                    trailingDate: dateText,
                    hasTopTrailing: !countText.isEmpty
                ) {
                    Text(verbatim: countText)
                        .font(ChogumiTypography.meta.monospacedDigit())
                        .foregroundStyle(ChogumiColors.inkSecondary)
                        .lineLimit(1)
                }

                Image(systemName: "chevron.right")
                    .font(ChogumiTypography.badge)
                    .foregroundStyle(ChogumiColors.inkTertiary)
                    .accessibilityHidden(true)
            }
            .padding(ChogumiSpacing.md)
            .background(shape.fill(ChogumiColors.elevated))
            .overlay {
                shape.strokeBorder(ChogumiColors.strokeSubtle, lineWidth: ChogumiControlMetrics.strokeHairlineWidth)
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 4. 「谁在看」收藏者半屏面板（五态状态机筛选 + 共享圆形头像网格）

@Observable
@MainActor
private final class SubjectCollectorsModel {
    let subjectId: Int
    let container: AppContainer

    private(set) var selectedType: CollectionType = .doing
    private(set) var list = PagedList<SubjectCollectorBo>(isLoading: true)
    private(set) var blockedUsers: BlockedUsers?
    private(set) var friends: Friends = .none

    @ObservationIgnored private var pager: Pager<SubjectCollectorBo, SubjectCollectorBo>?
    @ObservationIgnored private var blocklistTask: Task<Void, Never>?
    @ObservationIgnored private var friendsTask: Task<Void, Never>?
    @ObservationIgnored private var hasStarted = false
    #if DEBUG
    @ObservationIgnored private let isPreviewMode: Bool
    #endif

    private nonisolated struct FilterKey: Hashable, Sendable {
        let type: CollectionType
    }

    init(subjectId: Int, container: AppContainer) {
        self.subjectId = subjectId
        self.container = container
        #if DEBUG
        self.isPreviewMode = false
        #endif
        let repo = container.subjectCommunityRepository
        self.pager = Pager(
            read: { [weak self] in
                self?.list ?? PagedList(isLoading: false)
            },
            write: { [weak self] mutate in
                guard let self else { return }
                mutate(&self.list)
            },
            idOf: { $0.user.id },
            present: { [weak self] raw in
                guard let blocked = self?.blockedUsers else { return [] }
                return raw.filter { !blocked.hides($0.user.id) }
            },
            fetchPage: { [weak self] offset in
                let filter = await MainActor.run { self?.selectedType ?? .doing }
                return try await outcomeOf {
                    try await repo.getCollectors(
                        subjectId: subjectId,
                        type: filter,
                        limit: 20,
                        offset: offset
                    )
                }
            }
        )
    }

    #if DEBUG
    init(
        previewSubjectId: Int,
        previewItems: [SubjectCollectorBo],
        previewFriends: Friends = .none,
        previewSelectedType: CollectionType = .doing,
        container: AppContainer
    ) {
        self.subjectId = previewSubjectId
        self.container = container
        self.selectedType = previewSelectedType
        self.list = PagedList(items: previewItems, total: previewItems.count, isLoading: false)
        self.blockedUsers = BlockedUsers.none
        self.friends = previewFriends
        self.hasStarted = true
        self.isPreviewMode = true
    }
    #endif

    isolated deinit {
        blocklistTask?.cancel()
        friendsTask?.cancel()
    }

    func startIfNeeded() {
        #if DEBUG
        if isPreviewMode { return }
        #endif
        guard !hasStarted else { return }
        hasStarted = true
        let blocklistRepo = container.blocklistRepository
        blocklistTask = Task { [weak self] in
            let stream = blocklistRepo.current()
            for await blocked in stream {
                guard !Task.isCancelled, let self else { break }
                self.blockedUsers = blocked
                self.pager?.represent()
            }
        }
        let friendsRepo = container.friendsRepository
        friendsTask = Task { [weak self] in
            let stream = friendsRepo.changes()
            for await updatedFriends in stream {
                guard !Task.isCancelled, let self else { break }
                self.friends = updatedFriends
            }
        }
        pager?.show(FilterKey(type: selectedType))
    }

    func selectFilter(_ type: CollectionType) {
        guard selectedType != type else { return }
        selectedType = type
        #if DEBUG
        if isPreviewMode { return }
        #endif
        pager?.show(FilterKey(type: type))
    }

    func reload() async {
        #if DEBUG
        if isPreviewMode { return }
        #endif
        pager?.reload(showIndicator: false)
        await pager?.waitForIdle()
    }

    func retry() {
        #if DEBUG
        if isPreviewMode { return }
        #endif
        pager?.refresh()
    }

    func loadMore(for expectedType: CollectionType? = nil) {
        #if DEBUG
        if isPreviewMode { return }
        #endif
        if let expectedType, selectedType != expectedType { return }
        pager?.loadMore()
    }
}

struct SubjectCollectorsSheet: View {
    let subject: SubjectBo
    let container: AppContainer
    let navigation: SubjectNavigationActions

    @State private var model: SubjectCollectorsModel
    @State private var gridAvailableWidth: CGFloat = ChogumiPersonGridMetrics.defaultViewportWidth
    @Namespace private var collectorFilterNamespace
    #if DEBUG
    private let previewFeaturesOverride: AppFeatures?
    #endif
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        subject: SubjectBo,
        container: AppContainer,
        navigation: SubjectNavigationActions
    ) {
        self.subject = subject
        self.container = container
        self.navigation = navigation
        self._model = State(initialValue: SubjectCollectorsModel(subjectId: subject.id, container: container))
        #if DEBUG
        self.previewFeaturesOverride = nil
        #endif
    }

    #if DEBUG
    fileprivate init(
        previewSubject: SubjectBo,
        previewModel: SubjectCollectorsModel,
        previewFeatures: AppFeatures? = nil
    ) {
        self.subject = previewSubject
        self.container = previewModel.container
        self.navigation = .noop
        self._model = State(initialValue: previewModel)
        self.previewFeaturesOverride = previewFeatures
    }
    #endif

    private var effectiveFeatures: AppFeatures {
        #if DEBUG
        if let previewFeaturesOverride {
            return previewFeaturesOverride
        }
        #endif
        return container.resolvedFeatures
    }

    var body: some View {
        let features = effectiveFeatures
        let columnCount = ChogumiPersonGridLayout.columnCount(
            forAvailableWidth: gridAvailableWidth,
            isAccessibilitySize: dynamicTypeSize.isAccessibilitySize
        )
        let avatarSize = ChogumiPersonGridLayout.avatarDiameter(forColumnCount: columnCount)

        NavigationStack {
            VStack(spacing: 0) {
                filterBar
                    .padding(.vertical, ChogumiSpacing.xs)

                ZStack {
                    collectorsGridContent(
                        columnCount: columnCount,
                        avatarSize: avatarSize,
                        features: features
                    )
                    .id(model.selectedType)
                    .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .animation(
                    ChogumiMotion.resolved(ChogumiMotion.stageCrossfade, reducedMotion: reduceMotion),
                    value: model.selectedType
                )
            }
            .chogumiCanvasBackground()
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { newWidth in
                if newWidth > 0 {
                    gridAvailableWidth = newWidth
                }
            }
            .navigationTitle(Text(verbatim: "谁在\(subjectVerbTitle)"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "checkmark")
                            .fontWeight(.semibold)
                    }
                    .accessibilityLabel(Text(verbatim: "完成"))
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .task(id: subject.id) {
            model.startIfNeeded()
        }
    }

    private var subjectVerbTitle: String {
        switch subjectTypeSpec(subject.type).verb {
        case .watch: "看"
        case .read: "读"
        case .listen: "听"
        case .play: "玩"
        }
    }

    private var filterBar: some View {
        ScrollView(.horizontal) {
            HStack(spacing: ChogumiSpacing.xs) {
                ForEach(CollectionType.collectorFilterOrder, id: \.self) { choice in
                    filterPill(
                        title: choice.displayLabel(for: subject.type),
                        countText: ChogumiPersonGridLayout.compactCountText(subject.collectionCount(for: choice)),
                        type: choice
                    )
                }
            }
            .padding(.horizontal, ChogumiSpacing.md)
            .animation(
                ChogumiMotion.resolved(ChogumiMotion.indicatorSpring, reducedMotion: reduceMotion),
                value: model.selectedType
            )
        }
        .scrollIndicators(.hidden)
    }

    private func filterPill(title: String, countText: String?, type: CollectionType) -> some View {
        let isSelected = model.selectedType == type
        return Button {
            model.selectFilter(type)
        } label: {
            HStack(spacing: ChogumiSpacing.xxs) {
                Text(verbatim: title)
                    .font(ChogumiTypography.badge)
                    .foregroundStyle(isSelected ? ChogumiColors.onAccent : ChogumiColors.inkPrimary)

                if let countText {
                    Text(verbatim: countText)
                        .font(ChogumiTypography.badge.monospacedDigit())
                        .foregroundStyle(
                            isSelected
                                ? ChogumiColors.onAccent.opacity(ChogumiPersonGridMetrics.selectedChipCountOpacity)
                                : ChogumiColors.inkSecondary
                        )
                }
            }
            .padding(.horizontal, ChogumiSpacing.sm)
            .frame(minHeight: ChogumiControlMetrics.secondaryButtonMinHeight)
            .background {
                if isSelected {
                    if !reduceMotion {
                        Capsule()
                            .fill(ChogumiColors.accent)
                            .matchedGeometryEffect(
                                id: "collectors-active-status-pill",
                                in: collectorFilterNamespace
                            )
                    } else {
                        Capsule()
                            .fill(ChogumiColors.accent)
                    }
                } else {
                    Capsule()
                        .strokeBorder(
                            ChogumiColors.strokeStrong,
                            lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                        )
                }
            }
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .zIndex(isSelected ? 1 : 0)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private func collectorsGridContent(
        columnCount: Int,
        avatarSize: CGFloat,
        features: AppFeatures
    ) -> some View {
        let list = model.list
        let isHoldingForBlocklist = model.blockedUsers == nil
        let isAdvancingEmptyFilteredPage = list.items.isEmpty
            && (
                list.isLoading
                || list.isLoadingMore
                || (isHoldingForBlocklist && list.error == nil && list.loadMoreError == nil)
                || (!isHoldingForBlocklist && list.hasMore && list.error == nil && list.loadMoreError == nil)
            )
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: ChogumiPersonGridMetrics.horizontalSpacing, alignment: .top),
            count: columnCount
        )

        Group {
            if isAdvancingEmptyFilteredPage {
                ScrollView(.vertical) {
                    LazyVGrid(columns: columns, spacing: ChogumiPersonGridMetrics.verticalSpacing) {
                        ForEach(0..<ChogumiPersonGridMetrics.skeletonItemCount, id: \.self) { _ in
                            ChogumiPersonGridItemSkeleton(avatarSize: avatarSize)
                        }
                    }
                    .padding(.horizontal, ChogumiSpacing.md)
                    .padding(.top, ChogumiSpacing.md)
                    .padding(.bottom, ChogumiSpacing.xxl)
                }
                .scrollEdgeEffectStyle(.soft, for: .top)
                .chogumiCanvasBackground()
                .accessibilityHidden(true)
            } else if let error = list.error ?? list.loadMoreError, list.items.isEmpty {
                PageStateScrollStage(canvasColor: ChogumiColors.canvas, onRefresh: { await model.reload() }) {
                    PageStatusView(
                        state: resolvePageFailure(from: error) as PageState<Never>,
                        onPrimaryAction: {
                            if list.error != nil {
                                model.retry()
                            } else {
                                model.loadMore()
                            }
                        }
                    )
                }
            } else if list.isConfirmedEmpty {
                PageStateScrollStage(canvasColor: ChogumiColors.canvas, onRefresh: { await model.reload() }) {
                    EmptyWireframeView(
                        style: .grid,
                        title: "暂无\(model.selectedType.displayLabel(for: subject.type))记录",
                        message: "当前状态下还没有公开收藏用户。"
                    )
                }
            } else {
                let activeType = model.selectedType
                ScrollView(.vertical) {
                    VStack(spacing: ChogumiSpacing.md) {
                        LazyVGrid(columns: columns, spacing: ChogumiPersonGridMetrics.verticalSpacing) {
                            ForEach(list.items, id: \.user.id) { collector in
                                let userKey = userKeyOf(username: collector.user.username, uid: collector.user.id)
                                ChogumiPersonGridItem(
                                    avatarURL: collector.user.avatarURL,
                                    displayName: collector.user.displayName,
                                    seed: collector.user.id,
                                    avatarSize: avatarSize,
                                    ratingScore: collector.rate > 0 ? collector.rate : nil,
                                    isFriend: model.friends.includes(collector.user.id),
                                    features: features
                                ) {
                                    dismiss()
                                    navigation.onOpenUser(userKey)
                                }
                            }
                        }

                        ChogumiPaginationFooter(list: list) {
                            model.loadMore(for: activeType)
                        }
                    }
                    .padding(.horizontal, ChogumiSpacing.md)
                    .padding(.top, ChogumiSpacing.md)
                    .padding(.bottom, ChogumiSpacing.xxl)
                }
                .scrollEdgeEffectStyle(.soft, for: .top)
                .chogumiCanvasBackground()
                .refreshable {
                    await model.reload()
                }
            }
        }
        .task(id: [list.nextOffset ?? -1, isHoldingForBlocklist ? 1 : 0, list.items.isEmpty ? 1 : 0]) {
            if !isHoldingForBlocklist,
               list.items.isEmpty,
               list.hasMore,
               !list.isLoading,
               !list.isLoadingMore,
               list.error == nil,
               list.loadMoreError == nil {
                model.loadMore()
            }
        }
    }
}

// MARK: - 共享分页列表脚手架（首屏骨架 / 失败重试 / 微缩线框空态 / 触底续取）

private struct SubjectPagedListScaffold<Item: Sendable, ItemID: Hashable, RowContent: View>: View {
    let list: PagedList<Item>
    let itemId: KeyPath<Item, ItemID>
    let isHoldingForBlocklist: Bool
    let emptyTitle: String
    let emptyMessage: String
    let onRefresh: @Sendable () async -> Void
    let onRetry: @MainActor () -> Void
    let onLoadMore: @MainActor () -> Void
    let rowContent: (Item) -> RowContent

    init(
        list: PagedList<Item>,
        itemId: KeyPath<Item, ItemID>,
        isHoldingForBlocklist: Bool = false,
        emptyTitle: String,
        emptyMessage: String,
        onRefresh: @escaping @Sendable () async -> Void,
        onRetry: @escaping @MainActor () -> Void,
        onLoadMore: @escaping @MainActor () -> Void,
        @ViewBuilder rowContent: @escaping (Item) -> RowContent
    ) {
        self.list = list
        self.itemId = itemId
        self.isHoldingForBlocklist = isHoldingForBlocklist
        self.emptyTitle = emptyTitle
        self.emptyMessage = emptyMessage
        self.onRefresh = onRefresh
        self.onRetry = onRetry
        self.onLoadMore = onLoadMore
        self.rowContent = rowContent
    }

    init(
        list: PagedList<Item>,
        isHoldingForBlocklist: Bool = false,
        emptyTitle: String,
        emptyMessage: String,
        onRefresh: @escaping @Sendable () async -> Void,
        onRetry: @escaping @MainActor () -> Void,
        onLoadMore: @escaping @MainActor () -> Void,
        @ViewBuilder rowContent: @escaping (Item) -> RowContent
    ) where Item: Identifiable, Item.ID == ItemID {
        self.init(
            list: list,
            itemId: \.id,
            isHoldingForBlocklist: isHoldingForBlocklist,
            emptyTitle: emptyTitle,
            emptyMessage: emptyMessage,
            onRefresh: onRefresh,
            onRetry: onRetry,
            onLoadMore: onLoadMore,
            rowContent: rowContent
        )
    }

    var body: some View {
        let isAdvancingEmptyFilteredPage = list.items.isEmpty
            && (
                list.isLoading
                || list.isLoadingMore
                || (isHoldingForBlocklist && list.error == nil && list.loadMoreError == nil)
                || (!isHoldingForBlocklist && list.hasMore && list.error == nil && list.loadMoreError == nil)
            )

        Group {
            if isAdvancingEmptyFilteredPage {
                PageStateScrollStage(canvasColor: ChogumiColors.canvas, onRefresh: onRefresh) {
                    ProgressView()
                }
            } else if let error = list.error ?? list.loadMoreError, list.items.isEmpty {
                PageStateScrollStage(canvasColor: ChogumiColors.canvas, onRefresh: onRefresh) {
                    PageStatusView(
                        state: resolvePageFailure(from: error) as PageState<Never>,
                        onPrimaryAction: list.error != nil ? onRetry : onLoadMore
                    )
                }
            } else if list.isConfirmedEmpty {
                PageStateScrollStage(canvasColor: ChogumiColors.canvas, onRefresh: onRefresh) {
                    EmptyWireframeView(
                        style: .list,
                        title: emptyTitle,
                        message: emptyMessage
                    )
                }
            } else {
                ScrollView(.vertical) {
                    LazyVStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
                        ForEach(list.items, id: itemId, content: rowContent)

                        ChogumiPaginationFooter(list: list, onLoadMore: onLoadMore)
                    }
                    .padding(.horizontal, ChogumiSpacing.md)
                    .padding(.top, ChogumiSpacing.sm)
                    .padding(.bottom, ChogumiSpacing.xxl)
                }
                .scrollEdgeEffectStyle(.soft, for: .top)
                .chogumiCanvasBackground()
                .refreshable {
                    await onRefresh()
                }
            }
        }
        .task(id: [list.nextOffset ?? -1, isHoldingForBlocklist ? 1 : 0, list.items.isEmpty ? 1 : 0]) {
            if !isHoldingForBlocklist,
               list.items.isEmpty,
               list.hasMore,
               !list.isLoading,
               !list.isLoadingMore,
               list.error == nil,
               list.loadMoreError == nil {
                onLoadMore()
            }
        }
    }
}

#if DEBUG
private func subjectIndexesPreviewMillis(year: Int, month: Int, day: Int) -> Int64 {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = BangumiSite.displayTimeZone
    let components = DateComponents(year: year, month: month, day: day, hour: 12)
    return Int64((calendar.date(from: components)?.timeIntervalSince1970 ?? 0) * 1_000)
}

#Preview("Subject Indexes - Aligned") {
    let nowMillis = subjectIndexesPreviewMillis(year: 2026, month: 11, day: 27)
    let sampleIndexes = [
        IndexBo(
            id: 1,
            title: "静谧系奇幻与旅途动画精选清单",
            total: 12,
            creator: UserBo(id: 101, username: "kiri", nickname: "雾岛"),
            createdAtMillis: subjectIndexesPreviewMillis(year: 2026, month: 11, day: 14)
        ),
        IndexBo(
            id: 2,
            title: "二十一世纪高完成度漫画改编电视动画档案库",
            total: 84,
            creator: UserBo(id: 102, username: "northwind_curator", nickname: "北方藏书馆整理员"),
            createdAtMillis: subjectIndexesPreviewMillis(year: 2026, month: 10, day: 1)
        ),
        IndexBo(
            id: 3,
            title: "值得反复拉片的分镜与演出教科书回",
            total: 238,
            creator: UserBo(id: 103, username: "storyboard", nickname: "画格"),
            createdAtMillis: subjectIndexesPreviewMillis(year: 2025, month: 4, day: 2)
        ),
        IndexBo(
            id: 4,
            title: "历年必看动画全年代编年史总目录",
            total: 1111,
            creator: UserBo(id: 104, username: "chronicle_archive", nickname: "编年史漫游指南"),
            createdAtMillis: subjectIndexesPreviewMillis(year: 2026, month: 4, day: 20)
        ),
    ]

    NavigationStack {
        ScrollView(.vertical) {
            LazyVStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
                ForEach(sampleIndexes) { item in
                    SubjectIndexRowCardView(indexItem: item, nowMillis: nowMillis) {}
                }
            }
            .padding(.horizontal, ChogumiSpacing.md)
            .padding(.top, ChogumiSpacing.sm)
            .padding(.bottom, ChogumiSpacing.xxl)
        }
        .chogumiCanvasBackground()
        .navigationTitle(Text(verbatim: "关联目录"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview("Subject Topics - 2x2 Corner Aligned") {
    let nowMillis = subjectIndexesPreviewMillis(year: 2026, month: 11, day: 27)
    let sampleTopics = [
        SubjectTopicBo(
            id: 1,
            title: "bilibili",
            creator: UserBo(id: 201, username: "kedou", nickname: "蝌蚪兽"),
            replyCount: 0,
            createdAtMillis: subjectIndexesPreviewMillis(year: 2017, month: 11, day: 6),
            updatedAtMillis: subjectIndexesPreviewMillis(year: 2017, month: 11, day: 6)
        ),
        SubjectTopicBo(
            id: 2,
            title: "奶一口完结之后评分可以涨到 xxx(不可能的不存在的 b38)",
            creator: UserBo(id: 202, username: "rkun", nickname: "Rくん"),
            replyCount: 23,
            createdAtMillis: subjectIndexesPreviewMillis(year: 2017, month: 10, day: 12),
            updatedAtMillis: subjectIndexesPreviewMillis(year: 2017, month: 10, day: 12)
        ),
        SubjectTopicBo(
            id: 3,
            title: "1月的对比",
            creator: UserBo(id: 203, username: "jbsj", nickname: "酒吧斯基"),
            replyCount: 1,
            createdAtMillis: subjectIndexesPreviewMillis(year: 2017, month: 1, day: 31),
            updatedAtMillis: subjectIndexesPreviewMillis(year: 2017, month: 1, day: 31)
        ),
        SubjectTopicBo(
            id: 4,
            title: "第 6 话演出与分镜逐卡拉片讨论专楼（剧透注意）",
            creator: UserBo(id: 204, username: "northwind_curator", nickname: "北方藏书馆整理员"),
            replyCount: 1284,
            createdAtMillis: subjectIndexesPreviewMillis(year: 2026, month: 11, day: 26),
            updatedAtMillis: subjectIndexesPreviewMillis(year: 2026, month: 11, day: 26)
        ),
    ]

    NavigationStack {
        ScrollView(.vertical) {
            LazyVStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
                ForEach(sampleTopics) { topic in
                    SubjectTopicRowCardView(topic: topic, nowMillis: nowMillis) {}
                }
            }
            .padding(.horizontal, ChogumiSpacing.md)
            .padding(.top, ChogumiSpacing.sm)
            .padding(.bottom, ChogumiSpacing.xxl)
        }
        .chogumiCanvasBackground()
        .navigationTitle(Text(verbatim: "讨论版"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview("Subject Collectors - Avatar Grid") {
    let container = AppContainer()
    let subject = SubjectBo(
        id: 975,
        type: .anime,
        name: "ONE PIECE",
        nameCn: "海贼王",
        collectionWish: 4_167,
        collectionCollect: 683,
        collectionDoing: 19_235,
        collectionOnHold: 412,
        collectionDropped: 128,
        hasFullDetail: true
    )
    let sampleCollectors: [SubjectCollectorBo] = [
        SubjectCollectorBo(
            user: UserBo(id: 1, username: "xiaohan", nickname: "小寒"),
            type: .doing,
            rate: 9,
            updatedAtMillis: 0
        ),
        SubjectCollectorBo(
            user: UserBo(id: 2, username: "bing", nickname: "冰"),
            type: .doing,
            rate: 0,
            updatedAtMillis: 0
        ),
        SubjectCollectorBo(
            user: UserBo(id: 3, username: "qq153", nickname: "qq153"),
            type: .doing,
            rate: 8,
            updatedAtMillis: 0
        ),
        SubjectCollectorBo(
            user: UserBo(id: 4, username: "binghuochi", nickname: "冰火翅"),
            type: .doing,
            rate: 10,
            updatedAtMillis: 0
        ),
        SubjectCollectorBo(
            user: UserBo(id: 5, username: "lehdjf", nickname: "lehdjf"),
            type: .doing,
            rate: 7,
            updatedAtMillis: 0
        ),
        SubjectCollectorBo(
            user: UserBo(id: 6, username: "kirishima_aki", nickname: "雾岛秋山与漫长夏日"),
            type: .doing,
            rate: 8,
            updatedAtMillis: 0
        ),
        SubjectCollectorBo(
            user: UserBo(id: 7, username: "hoshino", nickname: "星野"),
            type: .doing,
            rate: 0,
            updatedAtMillis: 0
        ),
        SubjectCollectorBo(
            user: UserBo(id: 8, username: "kaze", nickname: "海风"),
            type: .doing,
            rate: 9,
            updatedAtMillis: 0
        ),
    ]
    let previewModel = SubjectCollectorsModel(
        previewSubjectId: subject.id,
        previewItems: sampleCollectors,
        previewFriends: Friends(ids: [1, 4]),
        previewSelectedType: .doing,
        container: container
    )
    let fullFeatures = appFeatures(
        mode: .full,
        showPublicRatings: true,
        showCoverScores: true,
        showFriendMarks: true
    )

    SubjectCollectorsSheet(
        previewSubject: subject,
        previewModel: previewModel,
        previewFeatures: fullFeatures
    )
}
#endif
