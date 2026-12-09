import ChogumiData
import ChogumiModel
import ChogumiUI
import SwiftUI

// MARK: - 共享横向轨道标题栏与圆头像骨架

/// 角色/人物详情页横向轨道统一标题行（关联、作品、代表角色共用），保证字阶、计数与 `全部 ›` 44pt 触控热区一致。
struct MonoRailSectionHeader: View {
    let title: String
    var count: Int? = nil
    var trailingTitle: String? = nil
    var trailingZoomSourceID: ChogumiTransitionSourceID? = nil
    var trailingZoomNamespace: Namespace.ID? = nil
    var onTrailingTap: (@MainActor () -> Void)? = nil

    var body: some View {
        HStack(alignment: .center, spacing: ChogumiSpacing.xs) {
            HStack(alignment: .firstTextBaseline, spacing: ChogumiSpacing.xs) {
                Text(verbatim: title)
                    .font(ChogumiTypography.sectionTitle)
                    .foregroundStyle(ChogumiColors.inkPrimary)

                if let count, count > 0 {
                    Text(verbatim: String(count))
                        .font(ChogumiTypography.numericBadge)
                        .foregroundStyle(ChogumiColors.inkSecondary)
                }
            }

            Spacer(minLength: ChogumiSpacing.xs)

            if let trailingTitle, let onTrailingTap {
                Button(action: onTrailingTap) {
                    HStack(spacing: ChogumiSpacing.xxs) {
                        Text(verbatim: trailingTitle)
                            .font(ChogumiTypography.actionSecondary)
                        Image(systemName: "chevron.right")
                            .font(ChogumiTypography.badge)
                            .accessibilityHidden(true)
                    }
                    .foregroundStyle(ChogumiColors.accent)
                    .frame(minHeight: ChogumiControlMetrics.secondaryButtonHitHeight)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .chogumiZoomSource(
                    id: trailingZoomSourceID,
                    in: trailingZoomNamespace,
                    cornerRadius: ChogumiControlMetrics.secondaryButtonHitHeight / 2
                )
            }
        }
        .padding(.horizontal, ChogumiSpacing.lg)
    }
}

/// 横向 `58×58pt` 正圆头像轨加载骨架（关联人物/角色与代表角色共用）。
struct MonoAvatarRailSkeletonView: View {
    var body: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: ChogumiSpacing.md) {
                ForEach(0..<MonoLayoutMetrics.avatarRailSkeletonCount, id: \.self) { _ in
                    VStack(spacing: ChogumiSpacing.xxs) {
                        Circle()
                            .fill(ChogumiColors.skeletonFill)
                            .frame(
                                width: MonoLayoutMetrics.relationAvatarSize,
                                height: MonoLayoutMetrics.relationAvatarSize
                            )

                        Capsule()
                            .fill(ChogumiColors.skeletonFill)
                            .frame(width: 52, height: ChogumiSpacing.sm)

                        Capsule()
                            .fill(ChogumiColors.skeletonFill.opacity(0.7))
                            .frame(width: 40, height: ChogumiSpacing.xs)
                    }
                    .frame(width: MonoLayoutMetrics.relationItemWidth)
                }
            }
            .padding(.horizontal, ChogumiSpacing.lg)
        }
        .scrollIndicators(.hidden)
        .scrollDisabled(true)
        .accessibilityHidden(true)
    }
}

// MARK: - 出演作品（角色）/ 参与作品（人物）横向 3:4 海报轨

/// 出演/参与作品横向 `3:4` 封面海报轨：
/// - 预览顺序唯一走 `ChogumiModel.monoWorksPreview(owner:works:publicRatings:)`；
/// - 携带左上角定位/首职位磨砂徽标、右上角实时收藏标记、右下角公共评分（受 `publicRatings && coverScores` 门控）
///   与外层解耦长按快捷五态收藏菜单；
/// - 右上角 `全部 ›` 打开 `MonoAllWorksSheet` 承载完整两维筛选与排序。
struct MonoWorksSectionView: View {
    let model: MonoViewModel
    let navigation: MonoNavigationActions
    var allWorksSourceID: ChogumiTransitionSourceID? = nil
    var transitionNamespace: Namespace.ID? = nil

    var body: some View {
        let sectionTitle = MonoPresentation.worksSectionTitle(for: model.monoType)

        switch model.worksLoad {
        case .pending:
            VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
                MonoRailSectionHeader(title: sectionTitle)
                worksRailSkeleton
            }

        case .failed(let failure):
            VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
                MonoRailSectionHeader(title: sectionTitle)
                SectionFailureView(failure: failure) {
                    model.retryWorks()
                }
                .padding(.horizontal, ChogumiSpacing.lg)
            }

        case .ready(let works, _):
            if !works.isEmpty {
                let previewCards = model.previewWorkCards
                VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
                    MonoRailSectionHeader(
                        title: sectionTitle,
                        count: works.count,
                        trailingTitle: "全部",
                        trailingZoomSourceID: allWorksSourceID,
                        trailingZoomNamespace: transitionNamespace
                    ) {
                        model.isAllWorksSheetPresented = true
                    }

                    ScrollView(.horizontal) {
                        LazyHStack(alignment: .top, spacing: ChogumiSpacing.sm) {
                            ForEach(previewCards) { card in
                                SubjectPosterBadgeCard(
                                    subjectId: card.subjectId,
                                    subjectType: card.subjectType,
                                    title: card.title,
                                    rawCoverURL: card.coverURL,
                                    badgeText: card.primaryBadge,
                                    ratingScore: card.ratingScore,
                                    collectionType: card.collectionType,
                                    hasPendingMark: card.hasPendingMark,
                                    cardWidth: MonoLayoutMetrics.worksRailCardWidth,
                                    aspectRatio: MonoLayoutMetrics.worksPosterAspectRatio,
                                    features: model.effectiveFeatures,
                                    origin: model.markOrigin,
                                    container: model.container,
                                    onTap: {
                                        SubjectCoverHintCache.shared.record(
                                            subjectId: card.subjectId,
                                            coverURL: card.coverURL,
                                            displayName: card.title
                                        )
                                        navigation.openSubject(id: card.subjectId)
                                    },
                                    onEditCollection: { model.presentCollectionEdit(for: card) }
                                )
                            }
                        }
                        .padding(.horizontal, ChogumiSpacing.lg)
                    }
                    .scrollIndicators(.hidden)
                }
            }
        }
    }

    private var worksRailSkeleton: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: ChogumiSpacing.sm) {
                ForEach(0..<MonoLayoutMetrics.worksRailSkeletonCount, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                        ChogumiCornerShape(radius: ChogumiRadius.md)
                            .fill(ChogumiColors.skeletonFill)
                            .aspectRatio(MonoLayoutMetrics.worksPosterAspectRatio, contentMode: .fit)

                        Capsule()
                            .fill(ChogumiColors.skeletonFill.opacity(0.75))
                            .frame(height: ChogumiSpacing.sm)
                    }
                    .frame(width: MonoLayoutMetrics.worksRailCardWidth)
                }
            }
            .padding(.horizontal, ChogumiSpacing.lg)
        }
        .scrollIndicators(.hidden)
        .scrollDisabled(true)
        .accessibilityHidden(true)
    }
}

// MARK: - 全部出演 / 参与作品筛选与排序半屏面板

/// 全部出演/参与作品面板：保留完整两维交叉筛选（条目类型 × 角色定位/制作职位）、50 票评分/时间排序、
/// 三列 `3:4` 竖版海报网格与长按快捷收藏编辑能力。
struct MonoAllWorksSheet: View {
    let model: MonoViewModel
    let navigation: MonoNavigationActions

    @Environment(\.dismiss) private var dismiss
    @State private var sheetCollectionEditTarget: CollectionEditTarget?

    private let columns = Array(
        repeating: GridItem(.flexible(), spacing: ChogumiSpacing.sm, alignment: .top),
        count: MonoLayoutMetrics.worksGridColumnCount
    )

    var body: some View {
        let projection = model.worksProjection
        let totalLoaded = model.worksLoad.valueOrNil?.count ?? 0

        NavigationStack {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: ChogumiSpacing.md) {
                    if totalLoaded > 0 {
                        controlsHeader(projection: projection, totalLoaded: totalLoaded)
                    }

                    SectionLoadView(
                        load: model.worksLoad,
                        isEmpty: \.isEmpty,
                        onRetry: { model.retryWorks() }
                    ) { _ in
                        if projection.cards.isEmpty {
                            filteredEmptyCard
                        } else {
                            worksGridContent(projection: projection)
                        }
                    } skeleton: {
                        worksSkeletonGrid
                    } empty: {
                        EmptyWireframeView(
                            style: .grid,
                            title: "暂无作品记录",
                            message: "当前尚未收录关联的出演或参与作品。"
                        )
                    }
                }
                .padding(.horizontal, ChogumiSpacing.lg)
                .padding(.top, ChogumiSpacing.sm)
                .padding(.bottom, ChogumiSpacing.xxl)
            }
            .chogumiCanvasBackground()
            .navigationTitle(MonoPresentation.worksSectionTitle(for: model.monoType))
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
            .collectionEditSheet(
                target: $sheetCollectionEditTarget,
                container: model.container
            )
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func controlsHeader(projection: MonoWorksProjection, totalLoaded: Int) -> some View {
        let shownTotal = projection.cards.count
        let countLabel: String = if model.workFilter != MonoWorkFilter() {
            "\(String(shownTotal)) / \(String(totalLoaded)) 部"
        } else {
            "共 \(String(shownTotal)) 部"
        }

        return VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
            HStack(alignment: .center, spacing: ChogumiSpacing.xs) {
                Text(verbatim: countLabel)
                    .font(ChogumiTypography.meta.monospacedDigit())
                    .foregroundStyle(ChogumiColors.inkSecondary)

                Spacer(minLength: ChogumiSpacing.xs)

                if projection.filterOptions.types.count > 1 || !projection.filterOptions.facets.isEmpty {
                    worksFilterMenu(options: projection.filterOptions)
                }

                if projection.sortOptions.count > 1 {
                    worksSortMenu(
                        current: projection.effectiveSort,
                        options: projection.sortOptions
                    )
                }
            }

            if projection.showsMinVotesHint {
                Text(verbatim: MonoPresentation.minVotesHintText)
                    .font(ChogumiTypography.meta)
                    .foregroundStyle(ChogumiColors.inkTertiary)
            }
        }
    }

    private func worksSortMenu(current: MonoWorkSort, options: [MonoWorkSort]) -> some View {
        Menu {
            ForEach(options, id: \.self) { sort in
                Button {
                    model.requestedWorkSort = sort
                } label: {
                    if current == sort {
                        SwiftUI.Label {
                            Text(verbatim: CommunityDisplayText.label(for: sort))
                        } icon: {
                            Image(systemName: "checkmark")
                        }
                    } else {
                        Text(verbatim: CommunityDisplayText.label(for: sort))
                    }
                }
            }
        } label: {
            MonoHeaderPillLabel(
                title: CommunityDisplayText.label(for: current),
                systemImage: "arrow.up.arrow.down",
                isActive: false
            )
        }
    }

    private func worksFilterMenu(options: MonoWorkFilterOptions) -> some View {
        let current = model.workFilter
        let isFiltered = current != MonoWorkFilter()
        let facetSectionTitle = model.spec.facetBy == .role ? "角色定位" : "参与职位"

        let summary: String = switch (current.type, current.facet) {
        case (nil, nil):
            "筛选"
        case (.some(let type), nil):
            type.displayName
        case (nil, .some(let facet)):
            MonoPresentation.workFacetLabel(facet)
        case (.some(let type), .some(let facet)):
            "\(type.displayName) \(MonoPresentation.workFacetLabel(facet))"
        }

        return Menu {
            if options.types.count > 1 {
                Section("条目类型") {
                    Button {
                        model.workFilter = MonoWorkFilter(type: nil, facet: current.facet)
                    } label: {
                        filterMenuRow(title: "全部类型", count: nil, isSelected: current.type == nil)
                    }

                    ForEach(options.types, id: \.value) { option in
                        Button {
                            model.workFilter = MonoWorkFilter(type: option.value, facet: current.facet)
                        } label: {
                            filterMenuRow(
                                title: option.value.displayName,
                                count: option.count,
                                isSelected: current.type == option.value
                            )
                        }
                    }
                }
            }

            if !options.facets.isEmpty {
                Section(facetSectionTitle) {
                    Button {
                        model.workFilter = MonoWorkFilter(type: current.type, facet: nil)
                    } label: {
                        filterMenuRow(title: "全部\(facetSectionTitle)", count: nil, isSelected: current.facet == nil)
                    }

                    ForEach(options.facets, id: \.value) { option in
                        Button {
                            model.workFilter = MonoWorkFilter(type: current.type, facet: option.value)
                        } label: {
                            filterMenuRow(
                                title: MonoPresentation.workFacetLabel(option.value),
                                count: option.count,
                                isSelected: current.facet == option.value
                            )
                        }
                    }
                }
            }

            if isFiltered {
                Divider()
                Button {
                    model.workFilter = MonoWorkFilter()
                } label: {
                    SwiftUI.Label("清除筛选", systemImage: "arrow.counterclockwise")
                }
            }
        } label: {
            MonoHeaderPillLabel(
                title: summary,
                systemImage: "line.3.horizontal.decrease",
                isActive: isFiltered
            )
        }
    }

    @ViewBuilder
    private func filterMenuRow(title: String, count: Int?, isSelected: Bool) -> some View {
        let text = count.map { "\(title) (\(String($0)))" } ?? title
        if isSelected {
            SwiftUI.Label {
                Text(verbatim: text)
            } icon: {
                Image(systemName: "checkmark")
            }
        } else {
            Text(verbatim: text)
        }
    }

    private func worksGridContent(projection: MonoWorksProjection) -> some View {
        let displayedCards = Array(projection.cards.prefix(model.worksDisplayLimit))
        let remaining = max(0, projection.cards.count - displayedCards.count)

        return VStack(spacing: ChogumiSpacing.md) {
            LazyVGrid(columns: columns, spacing: ChogumiSpacing.md) {
                ForEach(displayedCards) { card in
                    SubjectPosterBadgeCard(
                        subjectId: card.subjectId,
                        subjectType: card.subjectType,
                        title: card.title,
                        rawCoverURL: card.coverURL,
                        badgeText: card.primaryBadge,
                        ratingScore: card.ratingScore,
                        collectionType: card.collectionType,
                        hasPendingMark: card.hasPendingMark,
                        cardWidth: nil,
                        aspectRatio: MonoLayoutMetrics.worksPosterAspectRatio,
                        features: model.effectiveFeatures,
                        origin: model.markOrigin,
                        container: model.container,
                        enablesCardZoom: false,
                        onTap: {
                            SubjectCoverHintCache.shared.record(
                                subjectId: card.subjectId,
                                coverURL: card.coverURL,
                                displayName: card.title
                            )
                            dismiss()
                            navigation.openSubject(id: card.subjectId)
                        },
                        onEditCollection: {
                            sheetCollectionEditTarget = makeCollectionEditTarget(for: card)
                        }
                    )
                }
            }

            if remaining > 0 {
                ChogumiSecondaryButton(
                    "展开更多（剩余 \(String(remaining)) 部）",
                    systemImage: "chevron.down",
                    variant: .surfacePill,
                    expands: true
                ) {
                    model.expandMoreWorks()
                }
            }
        }
    }

    private func makeCollectionEditTarget(for card: MonoWorkCardPresentation) -> CollectionEditTarget {
        let fallback = SubjectBo(
            id: card.subjectId,
            type: card.subjectType,
            name: card.title,
            nameCn: card.title,
            imageLarge: card.coverURL,
            imageCommon: card.coverURL
        )
        return CollectionEditTarget(id: card.subjectId, fallbackSubject: fallback)
    }

    private var filteredEmptyCard: some View {
        let shape = ChogumiCornerShape(radius: ChogumiRadius.lg)

        return VStack(spacing: ChogumiSpacing.sm) {
            Text(verbatim: "没有符合当前筛选条件的作品")
                .font(ChogumiTypography.body)
                .foregroundStyle(ChogumiColors.inkSecondary)

            ChogumiSecondaryButton("清除筛选", systemImage: "arrow.uturn.backward", variant: .surfacePill) {
                model.workFilter = MonoWorkFilter()
            }
        }
        .padding(.vertical, ChogumiSpacing.xl)
        .padding(.horizontal, ChogumiSpacing.lg)
        .frame(maxWidth: .infinity)
        .background {
            shape
                .fill(ChogumiColors.elevated)
                .strokeBorder(
                    ChogumiColors.strokeSubtle,
                    lineWidth: ChogumiControlMetrics.strokeBorderWidth
                )
        }
    }

    private var worksSkeletonGrid: some View {
        LazyVGrid(columns: columns, spacing: ChogumiSpacing.md) {
            ForEach(0..<6, id: \.self) { _ in
                VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                    ChogumiCornerShape(radius: ChogumiRadius.md)
                        .fill(ChogumiColors.skeletonFill)
                        .aspectRatio(MonoLayoutMetrics.worksPosterAspectRatio, contentMode: .fit)

                    Capsule()
                        .fill(ChogumiColors.skeletonFill.opacity(0.75))
                        .frame(height: ChogumiSpacing.sm)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - 人物「代表角色」横向正圆头像轨（位于参与作品下方）

/// 人物代表角色横向正圆头像轨（仅在 `monoTypeSpec(type).hasCastCharacters == true` 时展示）：
/// - `58×58pt` 正圆 `MonoCircularAvatarView` + 单行角色名 + 单行出处作品名，点击直达 `.mono(.character, id)`；
/// - 右上角 `全部 ›` 打开 `MonoPersonCastsSheet`（支持 `PersonCastFilter` 筛选与分页续取）。
struct MonoRepresentativeCharactersRailView: View {
    let model: MonoViewModel
    let navigation: MonoNavigationActions
    var allCastsSourceID: ChogumiTransitionSourceID? = nil
    var transitionNamespace: Namespace.ID? = nil

    var body: some View {
        if model.shouldShowRepresentativeCharactersSection {
            let list = model.representativeCastList
            let items = model.representativeCharacterItems
            let isAdvancingEmptyPage = items.isEmpty
                && (
                    list.isLoading
                    || list.isLoadingMore
                    || (list.hasMore && list.error == nil && list.loadMoreError == nil)
                )

            Group {
                if isAdvancingEmptyPage {
                    VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
                        MonoRailSectionHeader(title: MonoPresentation.representativeCharactersSectionTitle)
                        MonoAvatarRailSkeletonView()
                    }
                } else if let failure = list.error ?? list.loadMoreError, items.isEmpty {
                    VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
                        MonoRailSectionHeader(title: MonoPresentation.representativeCharactersSectionTitle)
                        SectionFailureView(failure: failure) {
                            if list.error != nil {
                                model.retryRepresentativeCharacters()
                            } else {
                                model.loadMoreRepresentativeCharacters()
                            }
                        }
                        .padding(.horizontal, ChogumiSpacing.lg)
                    }
                } else if !items.isEmpty {
                    let totalCount = max(list.total, list.items.count)
                    VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
                        MonoRailSectionHeader(
                            title: MonoPresentation.representativeCharactersSectionTitle,
                            count: totalCount,
                            trailingTitle: "全部",
                            trailingZoomSourceID: allCastsSourceID,
                            trailingZoomNamespace: transitionNamespace
                        ) {
                            model.isCastSheetPresented = true
                        }

                        ScrollView(.horizontal) {
                            LazyHStack(alignment: .top, spacing: ChogumiSpacing.md) {
                                ForEach(items) { item in
                                    Button {
                                        MonoPortraitHintCache.shared.record(
                                            type: .character,
                                            id: item.characterId,
                                            portraitURL: item.avatarURL,
                                            name: item.name
                                        )
                                        navigation.openMono(type: .character, id: item.characterId)
                                    } label: {
                                        VStack(spacing: ChogumiSpacing.xxs) {
                                            MonoCircularAvatarView(
                                                rawURL: item.avatarURL,
                                                name: item.name,
                                                seed: item.characterId,
                                                size: MonoLayoutMetrics.relationAvatarSize
                                            )

                                            Text(verbatim: item.name)
                                                .font(ChogumiTypography.badge)
                                                .foregroundStyle(ChogumiColors.inkPrimary)
                                                .lineLimit(1)
                                                .frame(width: MonoLayoutMetrics.relationItemWidth)

                                            if let subjectName = item.subjectName {
                                                Text(verbatim: subjectName)
                                                    .font(ChogumiTypography.meta)
                                                    .foregroundStyle(ChogumiColors.inkSecondary)
                                                    .lineLimit(1)
                                                    .frame(width: MonoLayoutMetrics.relationItemWidth)
                                            }
                                        }
                                        .contentShape(.rect)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(
                                        Text(
                                            verbatim: item.subjectName.map { "\(item.name)，\($0)" } ?? item.name
                                        )
                                    )
                                }
                            }
                            .padding(.horizontal, ChogumiSpacing.lg)
                        }
                        .scrollIndicators(.hidden)
                    }
                }
            }
            .task(id: [list.nextOffset ?? -1, items.isEmpty ? 1 : 0]) {
                if items.isEmpty,
                   list.hasMore,
                   !list.isLoading,
                   !list.isLoadingMore,
                   list.error == nil,
                   list.loadMoreError == nil {
                    model.loadMoreRepresentativeCharacters()
                }
            }
        }
    }
}

// MARK: - 双端配音行原语（供 MonoPersonCastsSheet 全部角色列表使用）

/// 单条双端配音行：左端点击跳转作品（若存在匹配条目 ID），右端点击跳转角色。
struct MonoDualEndCastRowView: View {
    let row: MonoCastRowPresentation
    let onTapWork: @MainActor (Int) -> Void
    let onTapCharacter: @MainActor (Int) -> Void

    var body: some View {
        HStack(alignment: .center, spacing: ChogumiSpacing.sm) {
            workSide
                .frame(maxWidth: .infinity, alignment: .leading)

            Rectangle()
                .fill(ChogumiColors.strokeSubtle)
                .frame(width: ChogumiControlMetrics.strokeHairlineWidth, height: 34)
                .accessibilityHidden(true)

            characterSide
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    @ViewBuilder
    private var workSide: some View {
        let label = HStack(alignment: .center, spacing: ChogumiSpacing.xs) {
            SubjectPoster(
                rawURL: row.workCoverURL,
                quality: .default,
                cornerRadius: ChogumiRadius.sm,
                maxPixelSize: Int(MonoLayoutMetrics.castWorkPosterSize.height * MonoLayoutMetrics.avatarPixelScale)
            )
            .frame(
                width: MonoLayoutMetrics.castWorkPosterSize.width,
                height: MonoLayoutMetrics.castWorkPosterSize.height
            )

            VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                Text(verbatim: row.workTitle.isEmpty ? "关联作品" : row.workTitle)
                    .font(ChogumiTypography.body.weight(.medium))
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                if !row.workMetaParts.isEmpty {
                    MetaText(
                        row.workMetaParts,
                        font: ChogumiTypography.badge,
                        color: ChogumiColors.inkSecondary,
                        lineLimit: 1
                    )
                }
            }
        }
        .contentShape(Rectangle())

        if let workId = row.workId {
            Button {
                onTapWork(workId)
            } label: {
                label
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: "作品 \(row.workTitle)"))
        } else {
            label
        }
    }

    private var characterSide: some View {
        Button {
            onTapCharacter(row.characterId)
        } label: {
            HStack(alignment: .center, spacing: ChogumiSpacing.xs) {
                VStack(alignment: .trailing, spacing: ChogumiSpacing.xxs) {
                    Text(verbatim: row.characterName)
                        .font(ChogumiTypography.body.weight(.semibold))
                        .foregroundStyle(ChogumiColors.inkPrimary)
                        .lineLimit(2)
                        .multilineTextAlignment(.trailing)

                    if let roleLabel = row.roleLabel {
                        Text(verbatim: roleLabel)
                            .font(ChogumiTypography.badge)
                            .foregroundStyle(row.role == .main ? ChogumiColors.accent : ChogumiColors.inkSecondary)
                            .padding(.horizontal, ChogumiSpacing.xs)
                            .padding(.vertical, 2)
                            .background(
                                row.role == .main ? ChogumiColors.accentSoft : ChogumiColors.surface,
                                in: .capsule
                            )
                    }
                }

                MonoCircularAvatarView(
                    rawURL: row.characterAvatarURL,
                    name: row.characterName,
                    seed: row.characterId,
                    size: MonoLayoutMetrics.castCharacterAvatarSize
                )
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            Text(
                verbatim: row.roleLabel.map { "角色 \(row.characterName) \($0)" } ?? "角色 \(row.characterName)"
            )
        )
    }
}

/// 配音角色筛选菜单（按作品类型与角色定位双维过滤，供 `MonoPersonCastsSheet` 使用）。
struct MonoCastFilterMenu: View {
    let currentFilter: PersonCastFilter
    let onSelect: @MainActor (PersonCastFilter) -> Void

    private var activeSummary: String {
        switch (currentFilter.type, currentFilter.role) {
        case (nil, nil):
            "筛选"
        case (.some(let type), nil):
            type.displayName
        case (nil, .some(let role)):
            role.displayLabel
        case (.some(let type), .some(let role)):
            "\(type.displayName) \(role.displayLabel)"
        }
    }

    private var isFiltered: Bool {
        currentFilter != PersonCastFilter()
    }

    var body: some View {
        Menu {
            Section("条目类型") {
                Button {
                    onSelect(PersonCastFilter(type: nil, role: currentFilter.role))
                } label: {
                    menuItemLabel(title: "全部类型", isSelected: currentFilter.type == nil)
                }

                ForEach(personCastTypeOptions, id: \.self) { type in
                    Button {
                        onSelect(PersonCastFilter(type: type, role: currentFilter.role))
                    } label: {
                        menuItemLabel(title: type.displayName, isSelected: currentFilter.type == type)
                    }
                }
            }

            Section("角色定位") {
                Button {
                    onSelect(PersonCastFilter(type: currentFilter.type, role: nil))
                } label: {
                    menuItemLabel(title: "全部定位", isSelected: currentFilter.role == nil)
                }

                ForEach(CastRole.allCases, id: \.self) { role in
                    Button {
                        onSelect(PersonCastFilter(type: currentFilter.type, role: role))
                    } label: {
                        menuItemLabel(title: role.displayLabel, isSelected: currentFilter.role == role)
                    }
                }
            }

            if isFiltered {
                Divider()
                Button {
                    onSelect(PersonCastFilter())
                } label: {
                    SwiftUI.Label("清除筛选", systemImage: "arrow.counterclockwise")
                }
            }
        } label: {
            MonoHeaderPillLabel(
                title: activeSummary,
                systemImage: "line.3.horizontal.decrease",
                isActive: isFiltered
            )
        }
    }

    @ViewBuilder
    private func menuItemLabel(title: String, isSelected: Bool) -> some View {
        if isSelected {
            SwiftUI.Label {
                Text(verbatim: title)
            } icon: {
                Image(systemName: "checkmark")
            }
        } else {
            Text(verbatim: title)
        }
    }
}

// MARK: - 共享胶囊标题

/// 分区头部紧凑筛选/排序触发胶囊。
struct MonoHeaderPillLabel: View {
    let title: String
    let systemImage: String
    let isActive: Bool

    var body: some View {
        HStack(spacing: ChogumiSpacing.xxs) {
            Image(systemName: systemImage)
                .font(.system(.caption, design: .default, weight: .medium))
            Text(verbatim: title)
                .font(ChogumiTypography.badge)
                .lineLimit(1)
        }
        .foregroundStyle(isActive ? ChogumiColors.accent : ChogumiColors.inkSecondary)
        .padding(.horizontal, ChogumiSpacing.sm)
        .padding(.vertical, ChogumiSpacing.xs)
        .frame(minHeight: ChogumiControlMetrics.secondaryButtonMinHeight)
        .background {
            Capsule()
                .fill(isActive ? ChogumiColors.accentSoft : ChogumiColors.surface)
                .strokeBorder(
                    isActive ? ChogumiColors.accent.opacity(0.35) : ChogumiColors.strokeSubtle,
                    lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                )
        }
        .frame(minHeight: ChogumiControlMetrics.secondaryButtonHitHeight)
        .contentShape(.capsule)
    }
}
