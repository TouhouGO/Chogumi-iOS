import ChogumiModel
import ChogumiNetwork
import ChogumiUI
import SwiftUI

/// 全站搜索结果舞台（`form.isActive`）：
/// - 作品范围：复用与进度页完全一致的 `ChogumiWheelPagerStage` 实现 1:1 左右跟手滑切排序，每个排序槽独立持有 3 列 `SubjectPoster` 海报墙（海报下方仅显示作品标题，无年份/排行副文、无重复筛选横幅）；
/// - 角色 / 人物范围：列表行展示 `CachedAsyncImage` 头像，缺图时回落 `CharacterPortraitCrest` 双色纹章。
struct SearchGlobalResultsStageView: View {
    let viewModel: SearchViewModel
    let sortWheelController: ChogumiWheelSwipeController<SearchSort>
    let isSortSwipeEnabled: Bool
    let container: AppContainer
    let router: AppRouter
    let onEditSubjectCollection: @MainActor (SubjectBo) -> Void

    @State private var sortScrollStore = ChogumiWheelPagerScrollStore<SearchSort>()

    var body: some View {
        VStack(spacing: 0) {
            if !viewModel.validationErrors.isEmpty {
                validationErrorsStrip
                    .padding(.horizontal, ChogumiSpacing.md)
                    .padding(.top, ProgressLayoutMetrics.screenTopPadding)
                    .padding(.bottom, ChogumiSpacing.xs)
            }

            resultsBody
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onChange(of: viewModel.searchGeneration) { _, _ in
            sortScrollStore.resetAll()
        }
    }

    private var validationErrorsStrip: some View {
        let shape = ChogumiCornerShape(radius: ChogumiRadius.md)
        return VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
            ForEach(viewModel.validationErrors, id: \.self) { item in
                Text(verbatim: item.reason.userMessage)
                    .font(ChogumiTypography.meta)
                    .foregroundStyle(ChogumiColors.danger)
            }
        }
        .padding(.horizontal, ChogumiSpacing.md)
        .padding(.vertical, ChogumiSpacing.xs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            shape
                .fill(ChogumiColors.danger.opacity(ChogumiControlMetrics.noticeBannerTintOpacity))
                .strokeBorder(ChogumiColors.strokeSubtle, lineWidth: ChogumiControlMetrics.strokeHairlineWidth)
        }
    }

    @ViewBuilder
    private var resultsBody: some View {
        switch viewModel.form.scope {
        case .subjects:
            subjectResultsStage
        case .character:
            characterResultsStage
        case .person:
            personResultsStage
        }
    }

    // MARK: - 作品 1:1 横向滚轮翻页舞台（按排序分槽）

    private var subjectResultsStage: some View {
        let available = viewModel.form.applied.orderedAvailableSorts
        let currentSort = viewModel.form.applied.effectiveSort
        let effectiveSorts = available.isEmpty ? [currentSort] : available

        return ChogumiWheelPagerStage(
            items: effectiveSorts,
            currentItem: currentSort,
            controller: sortWheelController,
            wrapsAround: true,
            isSwipeEnabled: isSortSwipeEnabled && effectiveSorts.count > 1,
            drawsCanvasBackground: false,
            onCommitSelection: { nextSort in
                viewModel.onSortChanged(nextSort)
            }
        ) { sort in
            SearchSubjectSortPageView(
                sort: sort,
                viewModel: viewModel,
                scrollStore: sortScrollStore,
                container: container,
                router: router,
                onEditSubjectCollection: onEditSubjectCollection
            )
        }
    }

    // MARK: - 角色与现实人物列表

    @ViewBuilder
    private var characterResultsStage: some View {
        let list = viewModel.characterResults
        monoListStage(
            list: list,
            emptyTitle: "未找到相关角色",
            rowBuilder: { character in
                let displayTitle = displayNameOf(name: character.name, nameCn: character.nameCn)
                var metaParts: [String] = []
                if let role = character.role {
                    metaParts.append(role.displayLabel)
                }
                if !character.nameCn.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                   character.name != displayTitle {
                    metaParts.append(character.name)
                }
                let actorsText = character.actors
                    .map(\.name)
                    .filter { !$0.isEmpty }
                    .prefix(SearchMetrics.monoActorPreviewLimit)
                    .joined(separator: "、")
                if !actorsText.isEmpty {
                    metaParts.append("CV \(actorsText)")
                }

                return SearchMonoListRow(
                    id: character.id,
                    title: displayTitle,
                    metadataParts: metaParts,
                    summarySnippet: character.summary,
                    rawAvatarURL: character.images?.avatarURL,
                    onOpen: {
                        MonoPortraitHintCache.shared.record(
                            type: .character,
                            id: character.id,
                            portraitURL: character.images?.avatarURL,
                            name: displayTitle
                        )
                        router.openMono(type: .character, id: character.id)
                    }
                )
            }
        )
    }

    @ViewBuilder
    private var personResultsStage: some View {
        let list = viewModel.personResults
        monoListStage(
            list: list,
            emptyTitle: "未找到相关人物",
            rowBuilder: { person in
                var metaParts: [String] = ["现实人物"]
                let trimmedRelation = person.relation.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmedRelation.isEmpty {
                    metaParts.append(trimmedRelation)
                }
                return SearchMonoListRow(
                    id: person.id,
                    title: person.name,
                    metadataParts: metaParts,
                    summarySnippet: "",
                    rawAvatarURL: person.images?.avatarURL,
                    onOpen: {
                        MonoPortraitHintCache.shared.record(
                            type: .person,
                            id: person.id,
                            portraitURL: person.images?.avatarURL,
                            name: person.name
                        )
                        router.openMono(type: .person, id: person.id)
                    }
                )
            }
        )
    }

    @ViewBuilder
    private func monoListStage<Item: Identifiable & Sendable>(
        list: PagedList<Item>,
        emptyTitle: String,
        @ViewBuilder rowBuilder: @escaping (Item) -> SearchMonoListRow
    ) -> some View where Item.ID == Int {
        if list.isLoading && list.items.isEmpty {
            ScrollView(.vertical) {
                VStack(spacing: ChogumiSpacing.sm) {
                    ForEach(0..<SearchMetrics.monoSkeletonCount, id: \.self) { _ in
                        MonoRowSkeletonView()
                    }
                }
                .padding(.horizontal, ChogumiSpacing.md)
            }
            .contentMargins(.top, ProgressLayoutMetrics.screenTopPadding, for: .scrollContent)
            .contentMargins(.bottom, ProgressLayoutMetrics.screenBottomPadding, for: .scrollContent)
            .scrollEdgeEffectStyle(.soft, for: .top)
            .scrollDismissesKeyboard(.interactively)
        } else if let error = list.error, list.items.isEmpty {
            PageStateScrollStage(canvasColor: nil, onRefresh: { await viewModel.refreshActiveSearch() }) {
                PageStatusView(
                    state: resolvePageFailure(from: error) as PageState<Never>,
                    onPrimaryAction: { viewModel.retryActiveSearch() }
                )
            }
            .scrollDismissesKeyboard(.interactively)
        } else if list.isConfirmedEmpty {
            PageStateScrollStage(canvasColor: nil, onRefresh: { await viewModel.refreshActiveSearch() }) {
                PageStatusView(
                    state: PageState<Never>.empty(
                        PageStateCopy(
                            title: emptyTitle,
                            message: "可尝试输入日文原名、罗马音或切换至作品搜索。",
                            wireframeStyle: .list,
                            primaryActionTitle: "清空关键词"
                        )
                    ),
                    onPrimaryAction: viewModel.onQueryCleared
                )
            }
            .scrollDismissesKeyboard(.interactively)
        } else {
            ScrollView(.vertical) {
                LazyVStack(spacing: ChogumiSpacing.sm) {
                    ForEach(list.items) { item in
                        rowBuilder(item)
                    }

                    ChogumiPaginationFooter(
                        list: list,
                        buttonVariant: .surfacePill,
                        onLoadMore: { viewModel.loadMoreActiveResults() }
                    )
                }
                .padding(.horizontal, ChogumiSpacing.md)
            }
            .id(viewModel.searchGeneration)
            .contentMargins(.top, ProgressLayoutMetrics.screenTopPadding, for: .scrollContent)
            .contentMargins(.bottom, ProgressLayoutMetrics.screenBottomPadding, for: .scrollContent)
            .scrollEdgeEffectStyle(.soft, for: .top)
            .scrollDismissesKeyboard(.interactively)
            .refreshable {
                await viewModel.refreshActiveSearch()
            }
        }
    }
}

// MARK: - 单个排序槽位的独立作品海报页（结构 1:1 对齐 ProgressStatusPageView）

private struct SearchSubjectSortPageView: View {
    let sort: SearchSort
    let viewModel: SearchViewModel
    let scrollStore: ChogumiWheelPagerScrollStore<SearchSort>
    let container: AppContainer
    let router: AppRouter
    let onEditSubjectCollection: @MainActor (SubjectBo) -> Void

    private static let subjectGridColumns: [GridItem] = Array(
        repeating: GridItem(.flexible(), spacing: ChogumiSpacing.sm, alignment: .top),
        count: SearchMetrics.subjectGridColumnCount
    )

    var body: some View {
        let list = viewModel.subjectResults(for: sort)

        if list.isLoading && list.items.isEmpty {
            ScrollView(.vertical) {
                LazyVGrid(columns: Self.subjectGridColumns, spacing: ChogumiSpacing.lg) {
                    ForEach(0..<SearchMetrics.subjectSkeletonCount, id: \.self) { _ in
                        SubjectGridSkeletonCell()
                    }
                }
                .padding(.horizontal, ChogumiSpacing.md)
            }
            .contentMargins(.top, ProgressLayoutMetrics.screenTopPadding, for: .scrollContent)
            .contentMargins(.bottom, ProgressLayoutMetrics.screenBottomPadding, for: .scrollContent)
            .scrollDisabled(true)
            .scrollEdgeEffectStyle(.soft, for: .top)
            .accessibilityHidden(true)
        } else if let failure = list.error, list.items.isEmpty {
            PageStateScrollStage(
                canvasColor: nil,
                onRefresh: { await viewModel.refreshActiveSearch(sort: sort) }
            ) {
                PageStatusView(
                    state: resolvePageFailure(from: failure) as PageState<Never>,
                    onPrimaryAction: { viewModel.retryActiveSearch(sort: sort) }
                )
            }
            .scrollDismissesKeyboard(.interactively)
        } else if list.isConfirmedEmpty {
            PageStateScrollStage(
                canvasColor: nil,
                onRefresh: { await viewModel.refreshActiveSearch(sort: sort) }
            ) {
                let hasFilters = viewModel.form.applied.activeConditionCount > 0
                PageStatusView(
                    state: PageState<Never>.empty(
                        PageStateCopy(
                            title: "未找到匹配作品",
                            message: hasFilters
                                ? "可尝试放宽筛选条件或更换搜索关键词。"
                                : "换个关键词或调整条目范围再试试。",
                            wireframeStyle: .grid,
                            primaryActionTitle: hasFilters ? "重置筛选条件" : "清空关键词"
                        )
                    ),
                    onPrimaryAction: hasFilters ? viewModel.onResetActiveFilters : viewModel.onQueryCleared
                )
            }
            .scrollDismissesKeyboard(.interactively)
        } else {
            let features = container.resolvedFeatures
            let coverQuality = container.preferences?.coverQuality ?? .default

            ScrollView(.vertical) {
                VStack(spacing: ChogumiSpacing.lg) {
                    LazyVGrid(columns: Self.subjectGridColumns, spacing: ChogumiSpacing.lg) {
                        ForEach(list.items) { subject in
                            let currentMark = viewModel.currentCollectionMark(for: subject.id)
                            let hasPendingMark = viewModel.hasPendingCollectionMark(for: subject.id)
                            SearchSubjectGridCell(
                                subject: subject,
                                collectionMark: currentMark,
                                hasPendingMark: hasPendingMark,
                                coverQuality: coverQuality,
                                features: features,
                                markOrigin: viewModel.markOrigin,
                                container: container,
                                router: router,
                                onOpenSubject: {
                                    SubjectCoverHintCache.shared.record(
                                        subjectId: subject.id,
                                        coverURL: subject.coverURL,
                                        displayName: subject.displayName
                                    )
                                    router.openSubject(id: subject.id)
                                },
                                onEditCollection: {
                                    onEditSubjectCollection(subject)
                                }
                            )
                        }
                    }

                    ChogumiPaginationFooter(
                        list: list,
                        automaticallyLoads: sort == viewModel.form.applied.effectiveSort,
                        buttonVariant: .surfacePill,
                        onLoadMore: { viewModel.loadMoreActiveResults(sort: sort) }
                    )
                }
                .padding(.horizontal, ChogumiSpacing.md)
            }
            .contentMargins(.top, ProgressLayoutMetrics.screenTopPadding, for: .scrollContent)
            .contentMargins(.bottom, ProgressLayoutMetrics.screenBottomPadding, for: .scrollContent)
            .chogumiWheelPagerScrollPosition(store: scrollStore, item: sort)
            .scrollEdgeEffectStyle(.soft, for: .top)
            .scrollDismissesKeyboard(.interactively)
            .refreshable {
                await viewModel.refreshActiveSearch(sort: sort)
            }
        }
    }
}

// MARK: - 作品三列海报卡片（海报 + 标题，无年份与排行副文）

private struct SearchSubjectGridCell: View {
    let subject: SubjectBo
    let collectionMark: CollectionType?
    let hasPendingMark: Bool
    let coverQuality: CoverQuality
    let features: AppFeatures
    let markOrigin: MarkOrigin
    let container: AppContainer
    let router: AppRouter
    let onOpenSubject: @MainActor () -> Void
    let onEditCollection: @MainActor () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: onOpenSubject) {
                SubjectPoster(
                    rawURL: subject.coverURL,
                    quality: coverQuality,
                    cornerRadius: ChogumiRadius.md,
                    aspectRatio: SearchMetrics.posterAspectRatio,
                    maxPixelSize: SearchMetrics.posterMaxPixelSize
                ) {
                    ChogumiCoverBadgeOverlay(
                        posterCornerRadius: ChogumiRadius.md,
                        topTrailing: {
                            if let collectionMark, collectionMark != .unknown {
                                ChogumiCoverCollectionOrb(
                                    collectionType: collectionMark,
                                    subjectType: subject.type,
                                    isPending: hasPendingMark
                                )
                            }
                        },
                        bottomTrailing: {
                            ChogumiCoverScoreBadge(
                                score: subject.ratingScore,
                                rank: subject.ratingRank,
                                features: features
                            )
                        }
                    )
                }
                .chogumiCardZoomPosterAnchor(cornerRadius: ChogumiRadius.md)
                .contentShape(ChogumiCornerShape(radius: ChogumiRadius.md))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: posterAccessibilityLabel))
            .subjectCollectionContextMenu(
                subjectId: subject.id,
                subjectType: subject.type,
                currentCollectionType: collectionMark,
                hasPendingMark: hasPendingMark,
                origin: markOrigin,
                cornerRadius: ChogumiRadius.md,
                container: container,
                router: router,
                onOpenDetail: onOpenSubject,
                onEditCollection: onEditCollection
            )

            Button(action: onOpenSubject) {
                Text(verbatim: subject.displayName)
                    .font(ChogumiTypography.badge)
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, ChogumiSpacing.xs)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .chogumiCardZoomTouchScope(
            target: .subject(id: subject.id),
            surface: "search.subjectGrid"
        )
    }

    private var posterAccessibilityLabel: String {
        var parts = [subject.displayName]
        if let collectionMark, collectionMark != .unknown {
            let statusLabel = collectionMark.displayLabel(for: subject.type)
            parts.append(hasPendingMark ? "\(statusLabel)，待提交" : statusLabel)
        }
        if let resolvedScore = ChogumiCoverScoreBadge.resolvedBadge(
            score: subject.ratingScore,
            rank: subject.ratingRank,
            features: features
        ) {
            switch resolvedScore {
            case .score(let value):
                parts.append("评分 \(value)")
            case .rank(let value):
                parts.append("排名 \(value)")
            }
        }
        return parts.joined(separator: "，")
    }
}

// MARK: - 角色 / 人物列表行

private struct SearchMonoListRow: View {
    let id: Int
    let title: String
    let metadataParts: [String]
    let summarySnippet: String
    let rawAvatarURL: String?
    let onOpen: @MainActor () -> Void

    @Environment(\.chogumiMediaURLResolver) private var urlResolver

    var body: some View {
        let cardShape = ChogumiCornerShape(radius: ChogumiRadius.lg)
        let avatarRadius = ChogumiRadius.concentric(outer: ChogumiRadius.lg, padding: ChogumiSpacing.sm)
        let avatarShape = ChogumiCornerShape(radius: avatarRadius)
        let resolvedURL = urlResolver.portraitURL(raw: rawAvatarURL, quality: .default)
            ?? rawAvatarURL
                .flatMap(BgmWeb.normalizeMediaURL)
                .flatMap(URL.init(string:))
        let placeholderCandidates = urlResolver.thumbnailURLs(for: rawAvatarURL)

        Button(action: onOpen) {
            HStack(spacing: ChogumiSpacing.sm) {
                Group {
                    if let resolvedURL {
                        CachedAsyncImage(
                            url: resolvedURL,
                            placeholderCandidates: placeholderCandidates,
                            maxPixelSize: SearchMetrics.monoAvatarMaxPixelSize
                        ) { image in
                            image
                                .resizable()
                                .scaledToFill()
                        } phasePlaceholder: { phase in
                            switch phase {
                            case .loading:
                                ChogumiColors.skeletonFill
                            case .failed:
                                portraitFallbackCrest(cornerRadius: avatarRadius)
                            }
                        }
                        .frame(
                            width: SearchMetrics.monoAvatarWidth,
                            height: SearchMetrics.monoAvatarHeight
                        )
                        .clipShape(avatarShape)
                        .overlay {
                            avatarShape.strokeBorder(
                                ChogumiColors.strokeSubtle,
                                lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                            )
                        }
                    } else {
                        portraitFallbackCrest(cornerRadius: avatarRadius)
                            .frame(
                                width: SearchMetrics.monoAvatarWidth,
                                height: SearchMetrics.monoAvatarHeight
                            )
                    }
                }

                VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                    Text(verbatim: title)
                        .font(ChogumiTypography.cardTitle)
                        .foregroundStyle(ChogumiColors.inkPrimary)
                        .lineLimit(1)

                    MetaText(metadataParts)

                    let cleanSummary = summarySnippet
                        .replacingOccurrences(of: "\n", with: " ")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if !cleanSummary.isEmpty {
                        Text(verbatim: cleanSummary)
                            .font(ChogumiTypography.meta)
                            .foregroundStyle(ChogumiColors.inkTertiary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: "chevron.right")
                    .font(ChogumiTypography.actionCompact)
                    .foregroundStyle(ChogumiColors.inkTertiary)
                    .accessibilityHidden(true)
            }
            .padding(ChogumiSpacing.sm)
            .background {
                cardShape
                    .fill(ChogumiColors.elevated)
                    .strokeBorder(ChogumiColors.strokeSubtle, lineWidth: ChogumiControlMetrics.strokeHairlineWidth)
            }
            .contentShape(cardShape)
        }
        .buttonStyle(.plain)
    }

    private func portraitFallbackCrest(cornerRadius: CGFloat) -> some View {
        CharacterPortraitCrest(
            name: CharacterPortraitCrest.monogram(for: title),
            seed: id,
            cornerRadius: cornerRadius
        )
    }
}

// MARK: - 骨架占位与触底续取页脚

private struct SubjectGridSkeletonCell: View {
    var body: some View {
        VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
            ChogumiCornerShape(radius: ChogumiRadius.md)
                .fill(ChogumiColors.skeletonFill)
                .aspectRatio(SearchMetrics.posterAspectRatio, contentMode: .fit)

            Capsule()
                .fill(ChogumiColors.skeletonFill)
                .frame(maxWidth: .infinity)
                .frame(height: SearchMetrics.skeletonTitleHeight)
        }
        .accessibilityHidden(true)
    }
}

private struct MonoRowSkeletonView: View {
    var body: some View {
        let cardShape = ChogumiCornerShape(radius: ChogumiRadius.lg)
        let innerRadius = ChogumiRadius.concentric(outer: ChogumiRadius.lg, padding: ChogumiSpacing.sm)

        HStack(spacing: ChogumiSpacing.sm) {
            ChogumiCornerShape(radius: innerRadius)
                .fill(ChogumiColors.skeletonFill)
                .frame(
                    width: SearchMetrics.monoAvatarWidth,
                    height: SearchMetrics.monoAvatarHeight
                )

            VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                Capsule()
                    .fill(ChogumiColors.skeletonFill)
                    .frame(width: SearchMetrics.skeletonRowTitleWidth, height: SearchMetrics.skeletonTitleHeight)

                Capsule()
                    .fill(ChogumiColors.skeletonFill)
                    .frame(width: SearchMetrics.skeletonRowMetaWidth, height: SearchMetrics.skeletonMetaHeight)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(ChogumiSpacing.sm)
        .background {
            cardShape
                .fill(ChogumiColors.elevated)
                .strokeBorder(ChogumiColors.strokeSubtle, lineWidth: ChogumiControlMetrics.strokeHairlineWidth)
        }
        .accessibilityHidden(true)
    }
}
