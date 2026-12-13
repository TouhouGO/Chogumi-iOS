import ChogumiModel
import ChogumiUI
import SwiftUI

// MARK: - 模块共用标题栏（支持长按进入整理态与「全部」跳转）

/// 探索页模块统一标题栏：左主标题与可选 `MetaText` 副信息，右可选跳转文字（默认「全部 ›」，年代行传当前年代名），支持长按直入整理态。
struct ExploreShelfHeaderView: View {
    let title: String
    let subtitleParts: [String]
    let trailingActionTitle: String
    let onOpenAll: (@MainActor () -> Void)?
    let onEnterArrange: @MainActor () -> Void

    init(
        title: String,
        subtitleParts: [String] = [],
        trailingActionTitle: String = "全部",
        onOpenAll: (@MainActor () -> Void)? = nil,
        onEnterArrange: @escaping @MainActor () -> Void
    ) {
        self.title = title
        self.subtitleParts = subtitleParts
        self.trailingActionTitle = trailingActionTitle
        self.onOpenAll = onOpenAll
        self.onEnterArrange = onEnterArrange
    }

    var body: some View {
        HStack(alignment: .center, spacing: ChogumiSpacing.xs) {
            HStack(alignment: .firstTextBaseline, spacing: ChogumiSpacing.xs) {
                Text(verbatim: title)
                    .font(ChogumiTypography.sectionTitle)
                    .fontWeight(.bold)
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .lineLimit(1)

                if !subtitleParts.isEmpty {
                    MetaText(subtitleParts, font: ChogumiTypography.meta, color: ChogumiColors.inkSecondary)
                }
            }
            .contentShape(.rect)
            .chogumiScrollSafeLongPress {
                onEnterArrange()
            }
            .accessibilityAction(named: Text(verbatim: "整理模块"), onEnterArrange)

            Spacer(minLength: ChogumiSpacing.xs)

            if let onOpenAll {
                Button(action: onOpenAll) {
                    HStack(spacing: ChogumiSpacing.xxs) {
                        Text(verbatim: trailingActionTitle)
                            .font(ChogumiTypography.actionSecondary)
                            .foregroundStyle(ChogumiColors.accent)
                            .lineLimit(1)
                        Image(systemName: "chevron.right")
                            .font(ChogumiTypography.actionCompact)
                            .foregroundStyle(ChogumiColors.accent)
                            .accessibilityHidden(true)
                    }
                    .frame(
                        minWidth: ChogumiControlMetrics.circularIconSide,
                        minHeight: ChogumiControlMetrics.circularIconSide,
                        alignment: .trailing
                    )
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    Text(verbatim: trailingActionTitle == "全部" ? "查看全部\(title)" : "查看\(trailingActionTitle)")
                )
            }
        }
        .padding(.horizontal, ChogumiSpacing.md)
    }
}

/// 探索页单条模块无缓存加载失败时的克制内联提示条（保留模块在整理列表中的完整排位，整条可点按重试，零多余按钮堆叠）。
struct ExploreInlineShelfFailureView: View {
    let failure: Failure
    let onRetry: @MainActor () -> Void

    private var symbolName: String {
        switch failure {
        case .offline:
            "wifi.slash"
        default:
            "exclamationmark.icloud"
        }
    }

    var body: some View {
        let shape = ChogumiCornerShape(radius: ChogumiRadius.lg)

        Button(action: onRetry) {
            HStack(spacing: ChogumiSpacing.sm) {
                Image(systemName: symbolName)
                    .font(ChogumiTypography.body)
                    .foregroundStyle(ChogumiColors.inkSecondary)
                    .accessibilityHidden(true)

                Text(verbatim: failure.userMessage)
                    .font(ChogumiTypography.meta)
                    .foregroundStyle(ChogumiColors.inkSecondary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: ChogumiSpacing.xxs) {
                    Text(verbatim: "重试")
                        .font(ChogumiTypography.actionCompact)
                    Image(systemName: "arrow.clockwise")
                        .font(ChogumiTypography.numericBadge)
                        .accessibilityHidden(true)
                }
                .foregroundStyle(ChogumiColors.accent)
            }
            .padding(.horizontal, ChogumiSpacing.md)
            .frame(minHeight: ExploreMetrics.inlineFailureCardMinHeight)
            .background {
                shape
                    .fill(ChogumiColors.surface)
                    .overlay {
                        shape.strokeBorder(
                            ChogumiColors.strokeSubtle,
                            lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                        )
                    }
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, ChogumiSpacing.md)
    }
}

/// 媒体库榜单与合集卡片顶部的居中桂冠标题行（原生 SF Symbols `laurel.leading` + `laurel.trailing`）。
private struct ExploreLaurelHeaderView: View {
    let title: String
    let foreground: Color
    let laurelColor: Color

    init(
        title: String,
        foreground: Color = ChogumiColors.inkPrimary,
        laurelColor: Color = ChogumiColors.inkSecondary
    ) {
        self.title = title
        self.foreground = foreground
        self.laurelColor = laurelColor
    }

    var body: some View {
        HStack(spacing: ChogumiSpacing.xs) {
            Image(systemName: "laurel.leading")
                .font(ChogumiTypography.body)
                .foregroundStyle(laurelColor)
                .accessibilityHidden(true)

            Text(verbatim: title)
                .font(ChogumiTypography.actionSecondary)
                .fontWeight(.bold)
                .foregroundStyle(foreground)
                .lineLimit(1)

            Image(systemName: "laurel.trailing")
                .font(ChogumiTypography.body)
                .foregroundStyle(laurelColor)
                .accessibilityHidden(true)
        }
    }
}

// MARK: - 作品模块总分发器（完整覆盖全部 7 种竖版封面媒体库 `WorkShelfStyle`）

/// 探索页作品模块视图：遵循 `ExplorePresentation.shouldShowShelf` 显示裁决并分发全部 7 种竖版 3:4 媒体库展示模板。
struct ExploreWorksShelfView: View {
    let title: ExploreTitle
    let contentKind: WorkShelfContent
    let style: WorkShelfStyle
    let today: BangumiSite.CalendarDay
    let load: Load<[SubjectBo]>
    let container: AppContainer
    let markOrigin: MarkOrigin
    let marks: CollectionMarks
    let onPaletteResolved: @MainActor (Int, CoverAmbientPalette) -> Void
    let onOpenAll: @MainActor () -> Void
    let onRetryShelf: @MainActor () -> Void
    let onEnterArrange: @MainActor () -> Void
    let onOpenSubject: @MainActor (Int) -> Void
    let onEditCollection: @MainActor (SubjectBo) -> Void

    private var subtitleParts: [String] {
        guard case .todayOnAir = contentKind else { return [] }
        let count = load.valueOrNil?.count ?? 0
        return ExplorePresentation.todayOnAirMetaParts(today: today, count: count)
    }

    var body: some View {
        if ExplorePresentation.shouldShowShelf(load) {
            VStack(alignment: .leading, spacing: ExploreMetrics.shelfHeaderBottomSpacing) {
                ExploreShelfHeaderView(
                    title: title.displayTitle,
                    subtitleParts: subtitleParts,
                    onOpenAll: onOpenAll,
                    onEnterArrange: onEnterArrange
                )

                switch load {
                case .pending:
                    skeletonBody

                case .ready(let subjects, _):
                    readyBody(subjects: subjects)

                case .failed(let failure):
                    ExploreInlineShelfFailureView(failure: failure, onRetry: onRetryShelf)
                }
            }
        }
    }

    @ViewBuilder
    private func readyBody(subjects: [SubjectBo]) -> some View {
        switch style {
        case .posterRow:
            ExplorePosterRowView(
                subjects: subjects,
                container: container,
                markOrigin: markOrigin,
                marks: marks,
                onOpenSubject: onOpenSubject,
                onEditCollection: onEditCollection
            )

        case .posterWall:
            ExplorePosterWallView(
                subjects: subjects,
                container: container,
                markOrigin: markOrigin,
                marks: marks,
                onOpenSubject: onOpenSubject,
                onEditCollection: onEditCollection
            )

        case .featurePoster:
            ExploreFeaturePosterShelfView(
                subjects: subjects,
                container: container,
                markOrigin: markOrigin,
                marks: marks,
                onOpenSubject: onOpenSubject,
                onEditCollection: onEditCollection
            )

        case .rankingCard:
            ExploreRankingCardShelfView(
                moduleTitle: title.displayTitle,
                subjects: subjects,
                container: container,
                markOrigin: markOrigin,
                marks: marks,
                onOpenSubject: onOpenSubject,
                onEditCollection: onEditCollection
            )

        case .laureateCard:
            ExploreLaureateCardShelfView(
                moduleTitle: title.displayTitle,
                subjects: subjects,
                container: container,
                markOrigin: markOrigin,
                marks: marks,
                onOpenSubject: onOpenSubject,
                onEditCollection: onEditCollection
            )

        case .curatedHero:
            ExploreCuratedHeroShelfView(
                moduleTitle: title.displayTitle,
                subjects: subjects,
                container: container,
                markOrigin: markOrigin,
                marks: marks,
                onPaletteResolved: onPaletteResolved,
                onOpenSubject: onOpenSubject,
                onEditCollection: onEditCollection
            )

        case .posterCollage:
            ExplorePosterCollageShelfView(
                moduleTitle: title.displayTitle,
                subjects: subjects,
                container: container,
                onOpenAll: onOpenAll
            )
        }
    }

    // MARK: - 按媒体库模板匹配骨架占位（零布局跳变）

    @ViewBuilder
    private var skeletonBody: some View {
        switch style {
        case .posterRow:
            ScrollView(.horizontal) {
                HStack(spacing: ChogumiSpacing.sm) {
                    ForEach(0..<ExploreMetrics.posterRowSkeletonCount, id: \.self) { _ in
                        VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                            ChogumiCornerShape(radius: ChogumiRadius.md)
                                .fill(ChogumiColors.skeletonFill)
                                .frame(
                                    width: ExploreMetrics.posterRowCardWidth,
                                    height: ExploreMetrics.posterRowCardWidth / ExploreMetrics.posterAspectRatio
                                )
                            Capsule()
                                .fill(ChogumiColors.skeletonFill)
                                .frame(width: 82, height: 12)
                        }
                    }
                }
                .padding(.horizontal, ChogumiSpacing.md)
            }
            .scrollIndicators(.hidden)
            .scrollDisabled(true)
            .accessibilityHidden(true)

        case .posterWall:
            ScrollView(.horizontal) {
                HStack(spacing: ExploreMetrics.posterWallSpacing) {
                    ForEach(0..<ExploreMetrics.posterWallSkeletonColumns, id: \.self) { _ in
                        VStack(spacing: ExploreMetrics.posterWallSpacing) {
                            ChogumiCornerShape(radius: ChogumiRadius.md)
                                .fill(ChogumiColors.skeletonFill)
                                .frame(
                                    width: ExploreMetrics.posterWallCardWidth,
                                    height: ExploreMetrics.posterWallCardHeight
                                )
                            ChogumiCornerShape(radius: ChogumiRadius.md)
                                .fill(ChogumiColors.skeletonFill)
                                .frame(
                                    width: ExploreMetrics.posterWallCardWidth,
                                    height: ExploreMetrics.posterWallCardHeight
                                )
                        }
                    }
                }
                .padding(.horizontal, ChogumiSpacing.md)
            }
            .scrollIndicators(.hidden)
            .scrollDisabled(true)
            .accessibilityHidden(true)

        case .featurePoster:
            ScrollView(.horizontal) {
                HStack(spacing: ChogumiSpacing.sm) {
                    ForEach(0..<ExploreMetrics.featurePosterSkeletonCount, id: \.self) { _ in
                        ChogumiCornerShape(radius: ChogumiRadius.xl)
                            .fill(ChogumiColors.skeletonFill)
                            .frame(
                                width: ExploreMetrics.featurePosterWidth,
                                height: ExploreMetrics.featurePosterHeight
                            )
                    }
                }
                .padding(.horizontal, ChogumiSpacing.md)
            }
            .scrollIndicators(.hidden)
            .scrollDisabled(true)
            .accessibilityHidden(true)

        case .rankingCard:
            ScrollView(.horizontal) {
                HStack(spacing: ChogumiSpacing.sm) {
                    ForEach(0..<2, id: \.self) { _ in
                        ChogumiCornerShape(radius: ChogumiRadius.xxl)
                            .fill(ChogumiColors.skeletonFill)
                            .frame(
                                width: ExploreMetrics.rankingCardWidth,
                                height: ExploreMetrics.rankingThumbHeight * 3 + ExploreMetrics.rankingRowSpacing * 2 + 72
                            )
                    }
                }
                .padding(.horizontal, ChogumiSpacing.md)
            }
            .scrollIndicators(.hidden)
            .scrollDisabled(true)
            .accessibilityHidden(true)

        case .laureateCard:
            ScrollView(.horizontal) {
                HStack(spacing: ChogumiSpacing.sm) {
                    ForEach(0..<2, id: \.self) { _ in
                        ChogumiCornerShape(radius: ChogumiRadius.xxl)
                            .fill(ChogumiColors.skeletonFill)
                            .frame(
                                width: ExploreMetrics.laureateCardWidth,
                                height: ExploreMetrics.laureateStageHeight + 136
                            )
                    }
                }
                .padding(.horizontal, ChogumiSpacing.md)
            }
            .scrollIndicators(.hidden)
            .scrollDisabled(true)
            .accessibilityHidden(true)

        case .curatedHero:
            ChogumiCornerShape(radius: ChogumiRadius.xxl)
                .fill(ChogumiColors.skeletonFill)
                .frame(height: ExploreMetrics.curatedHeroTopHeight + ExploreMetrics.curatedDrawerPosterHeight + 62)
                .padding(.horizontal, ChogumiSpacing.md)
                .accessibilityHidden(true)

        case .posterCollage:
            ChogumiCornerShape(radius: ChogumiRadius.xxl)
                .fill(ChogumiColors.skeletonFill)
                .frame(
                    height: ExploreMetrics.collageTileHeight * CGFloat(ExploreMetrics.collageRowCount)
                        + ExploreMetrics.collageTileGap * CGFloat(ExploreMetrics.collageRowCount - 1)
                        + 72
                )
                .padding(.horizontal, ChogumiSpacing.md)
                .accessibilityHidden(true)
        }
    }
}

// MARK: - 1. 海报行（纯 3:4 竖版海报直出画布，零卡片外框）

private struct ExplorePosterRowView: View {
    let subjects: [SubjectBo]
    let container: AppContainer
    let markOrigin: MarkOrigin
    let marks: CollectionMarks
    let onOpenSubject: @MainActor (Int) -> Void
    let onEditCollection: @MainActor (SubjectBo) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: ChogumiSpacing.sm) {
                ForEach(subjects) { subject in
                    SubjectPosterBadgeCard(
                        subjectId: subject.id,
                        subjectType: subject.type,
                        title: subject.displayName,
                        rawCoverURL: subject.coverURL,
                        ratingScore: subject.ratingScore,
                        ratingRank: subject.ratingRank,
                        cardWidth: ExploreMetrics.posterRowCardWidth,
                        aspectRatio: ExploreMetrics.posterAspectRatio,
                        marks: marks,
                        origin: markOrigin,
                        container: container,
                        zoomSurface: "explore.posterRow",
                        onTap: {
                            SubjectCoverHintCache.shared.record(
                                subjectId: subject.id,
                                coverURL: subject.coverURL,
                                displayName: subject.displayName
                            )
                            onOpenSubject(subject.id)
                        },
                        onEditCollection: { onEditCollection(subject) }
                    )
                }
            }
            .padding(.horizontal, ChogumiSpacing.md)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }
}

// MARK: - 2. 双排海报墙（高密度纯竖版 3:4 封面，无文字噪点）

private struct ExplorePosterWallView: View {
    let subjects: [SubjectBo]
    let container: AppContainer
    let markOrigin: MarkOrigin
    let marks: CollectionMarks
    let onOpenSubject: @MainActor (Int) -> Void
    let onEditCollection: @MainActor (SubjectBo) -> Void

    @Environment(\.colorScheme) private var colorScheme

    private var coverQuality: CoverQuality {
        container.preferences?.coverQuality ?? .default
    }

    private var features: AppFeatures {
        container.resolvedFeatures
    }

    private var columns: [ExplorePosterWallColumn] {
        ExplorePresentation.posterWallColumns(
            from: subjects,
            maxItems: ExploreMetrics.posterWallMaxItems
        )
    }

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: ExploreMetrics.posterWallSpacing) {
                ForEach(columns) { column in
                    VStack(spacing: ExploreMetrics.posterWallSpacing) {
                        wallPosterTile(subject: column.top)
                        if let bottom = column.bottom {
                            wallPosterTile(subject: bottom)
                        }
                    }
                }
            }
            .padding(.horizontal, ChogumiSpacing.md)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }

    private func wallPosterTile(subject: SubjectBo) -> some View {
        let pendingMark = marks.pending(for: subject.id)
        let collectionType = pendingMark?.type ?? marks.types[subject.id]
        let radius = ChogumiRadius.md

        return Button {
            openSubject(subject)
        } label: {
            SubjectPoster(
                rawURL: subject.coverURL,
                quality: coverQuality,
                cornerRadius: radius,
                maxPixelSize: ExploreMetrics.posterMaxPixelSize
            ) {
                ChogumiCoverBadgeOverlay(
                    posterCornerRadius: radius,
                    topTrailing: {
                        if let collectionType, collectionType != .unknown {
                            ChogumiCoverCollectionOrb(
                                collectionType: collectionType,
                                subjectType: subject.type,
                                isPending: pendingMark != nil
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
                .allowsHitTesting(false)
            }
            .frame(width: ExploreMetrics.posterWallCardWidth, height: ExploreMetrics.posterWallCardHeight)
            .shadow(
                color: Color.black.opacity(colorScheme == .dark ? 0.36 : 0.12),
                radius: 8,
                x: 0,
                y: 4
            )
            .contentShape(ChogumiCornerShape(radius: radius))
        }
        .buttonStyle(.plain)
        .chogumiCardZoomSource(
            target: .subject(id: subject.id),
            surface: "explore.posterWall",
            cornerRadius: radius
        )
        .subjectCollectionContextMenu(
            subjectId: subject.id,
            subjectType: subject.type,
            currentCollectionType: collectionType,
            hasPendingMark: pendingMark != nil,
            origin: markOrigin,
            cornerRadius: radius,
            showsOpenDetail: true,
            container: container,
            onOpenDetail: { openSubject(subject) },
            onEditCollection: { onEditCollection(subject) }
        )
        .accessibilityLabel(Text(verbatim: subject.displayName))
    }

    private func openSubject(_ subject: SubjectBo) {
        SubjectCoverHintCache.shared.record(
            subjectId: subject.id,
            coverURL: subject.coverURL,
            displayName: subject.displayName
        )
        onOpenSubject(subject.id)
    }
}

// MARK: - 3. 大海报焦点（高耸 3:4 竖版封面 + 底部光学护读暗幕）

private struct ExploreFeaturePosterShelfView: View {
    let subjects: [SubjectBo]
    let container: AppContainer
    let markOrigin: MarkOrigin
    let marks: CollectionMarks
    let onOpenSubject: @MainActor (Int) -> Void
    let onEditCollection: @MainActor (SubjectBo) -> Void

    @Environment(\.colorScheme) private var colorScheme

    private var coverQuality: CoverQuality {
        container.preferences?.coverQuality ?? .default
    }

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: ChogumiSpacing.sm) {
                ForEach(subjects) { subject in
                    featurePosterCard(subject: subject)
                }
            }
            .padding(.horizontal, ChogumiSpacing.md)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }

    private func featurePosterCard(subject: SubjectBo) -> some View {
        let pendingMark = marks.pending(for: subject.id)
        let collectionType = pendingMark?.type ?? marks.types[subject.id]
        let radius = ChogumiRadius.xl
        let cardShape = ChogumiCornerShape(radius: radius)
        let metaParts = ExplorePresentation.heroMetaParts(subject, maxTags: ExploreMetrics.featurePosterMaxTags)
        let blurb = ExplorePresentation.singleLineTitle(subject.summary)

        return Button {
            openSubject(subject)
        } label: {
            SubjectPoster(
                rawURL: subject.coverURL,
                quality: coverQuality,
                cornerRadius: radius,
                showsBorder: false,
                maxPixelSize: ExploreMetrics.featurePosterMaxPixelSize
            ) {
                ZStack(alignment: .bottomLeading) {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.40),
                            .init(color: ChogumiExploreColors.darkShowcaseBacking.opacity(0.54), location: 0.70),
                            .init(color: ChogumiExploreColors.darkShowcaseBacking.opacity(0.92), location: 1.0),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )

                    VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                        if let rating = ChogumiCoverScoreBadge.resolvedBadge(
                            score: subject.ratingScore,
                            rank: subject.ratingRank,
                            features: container.resolvedFeatures
                        ) {
                            switch rating {
                            case .score(let value):
                                HStack(spacing: ChogumiSpacing.xxs) {
                                    Image(systemName: "star.fill")
                                        .font(ChogumiTypography.badge)
                                        .accessibilityHidden(true)
                                    Text(verbatim: value)
                                        .font(ChogumiTypography.actionCompact)
                                }
                                .foregroundStyle(ChogumiColors.ratingStar)
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel(Text(verbatim: "评分 \(value)"))
                            case .rank(let value):
                                Text(verbatim: value)
                                    .font(ChogumiTypography.numericBadge)
                                    .foregroundStyle(Color.white.opacity(0.76))
                                    .accessibilityLabel(Text(verbatim: "排名 \(value)"))
                            }
                        }

                        Text(verbatim: subject.displayName)
                            .font(ChogumiTypography.sectionTitle)
                            .fontWeight(.bold)
                            .foregroundStyle(Color.white)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)

                        if !metaParts.isEmpty {
                            MetaText(metaParts, font: ChogumiTypography.badge, color: Color.white.opacity(0.82))
                        }

                        if !blurb.isEmpty {
                            Text(verbatim: blurb)
                                .font(ChogumiTypography.badge)
                                .foregroundStyle(Color.white.opacity(0.72))
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }
                    .padding(ChogumiSpacing.md)

                    ChogumiCoverBadgeOverlay(
                        posterCornerRadius: radius,
                        topTrailing: {
                            if let collectionType, collectionType != .unknown {
                                ChogumiCoverCollectionOrb(
                                    collectionType: collectionType,
                                    subjectType: subject.type,
                                    isPending: pendingMark != nil
                                )
                            }
                        }
                    )
                }
                .allowsHitTesting(false)
            }
            .frame(width: ExploreMetrics.featurePosterWidth, height: ExploreMetrics.featurePosterHeight)
            .overlay {
                cardShape.strokeBorder(
                    ChogumiColors.strokeSubtle,
                    lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                )
            }
            .shadow(
                color: Color.black.opacity(colorScheme == .dark ? 0.46 : 0.16),
                radius: 14,
                x: 0,
                y: 7
            )
            .contentShape(cardShape)
        }
        .buttonStyle(.plain)
        .chogumiCardZoomSource(
            target: .subject(id: subject.id),
            surface: "explore.featurePoster",
            cornerRadius: radius
        )
        .subjectCollectionContextMenu(
            subjectId: subject.id,
            subjectType: subject.type,
            currentCollectionType: collectionType,
            hasPendingMark: pendingMark != nil,
            origin: markOrigin,
            cornerRadius: radius,
            showsOpenDetail: true,
            container: container,
            onOpenDetail: { openSubject(subject) },
            onEditCollection: { onEditCollection(subject) }
        )
    }

    private func openSubject(_ subject: SubjectBo) {
        SubjectCoverHintCache.shared.record(
            subjectId: subject.id,
            coverURL: subject.coverURL,
            displayName: subject.displayName
        )
        onOpenSubject(subject.id)
    }
}

// MARK: - 4. 榜单策展卡（桂冠分页卡 + 封面左上角浮雕位次）

private struct ExploreRankingCardShelfView: View {
    let moduleTitle: String
    let subjects: [SubjectBo]
    let container: AppContainer
    let markOrigin: MarkOrigin
    let marks: CollectionMarks
    let onOpenSubject: @MainActor (Int) -> Void
    let onEditCollection: @MainActor (SubjectBo) -> Void

    @Environment(\.colorScheme) private var colorScheme

    private var coverQuality: CoverQuality {
        container.preferences?.coverQuality ?? .default
    }

    private var showPublicRatings: Bool {
        container.resolvedFeatures.publicRatings
    }

    private var pages: [ExploreRankingCardPage] {
        ExplorePresentation.rankingCardPages(
            from: subjects,
            pageSize: ExploreMetrics.rankingPageSize,
            maxItems: ExploreMetrics.rankingMaxItems
        )
    }

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: ChogumiSpacing.sm) {
                ForEach(pages) { page in
                    rankingCard(page: page)
                }
            }
            .padding(.horizontal, ChogumiSpacing.md)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }

    private func rankingCard(page: ExploreRankingCardPage) -> some View {
        let shape = ChogumiCornerShape(radius: ChogumiRadius.xxl)
        let heading = showPublicRatings ? "\(moduleTitle) \(page.rangeLabel)" : moduleTitle

        return VStack(spacing: ChogumiSpacing.sm) {
            ExploreLaurelHeaderView(title: heading)
                .frame(maxWidth: .infinity)

            VStack(spacing: ExploreMetrics.rankingRowSpacing) {
                ForEach(page.items) { item in
                    rankingRow(item: item)
                }
            }
        }
        .padding(.horizontal, ChogumiSpacing.md)
        .padding(.vertical, ChogumiSpacing.md)
        .frame(width: ExploreMetrics.rankingCardWidth, alignment: .top)
        .background {
            shape
                .fill(ChogumiExploreColors.mediaCardTintGradient(at: ChogumiExploreColors.rankingCardTintSlot))
                .overlay {
                    shape.strokeBorder(
                        ChogumiColors.strokeSubtle,
                        lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                    )
                }
        }
        .shadow(
            color: Color.black.opacity(colorScheme == .dark ? 0.36 : 0.06),
            radius: 14,
            x: 0,
            y: 6
        )
    }

    private func rankingRow(item: ExploreRankingCardItem) -> some View {
        let subject = item.subject
        let pendingMark = marks.pending(for: subject.id)
        let collectionType = pendingMark?.type ?? marks.types[subject.id]
        let metaParts = ExplorePresentation.heroMetaParts(subject, maxTags: 1)
        let posterRadius = ChogumiRadius.sm

        var accessibilityParts: [String] = []
        if showPublicRatings {
            accessibilityParts.append("第 \(String(item.rank)) 名")
        }
        accessibilityParts.append(subject.displayName)
        if !metaParts.isEmpty {
            accessibilityParts.append(metaParts.joined(separator: "，"))
        }
        if showPublicRatings && subject.ratingScore > 0 {
            accessibilityParts.append("评分 \(String(format: "%.1f", subject.ratingScore))")
        }
        if let collectionType, collectionType != .unknown {
            let statusLabel = collectionType.displayLabel(for: subject.type)
            accessibilityParts.append(pendingMark != nil ? "\(statusLabel)，待提交" : statusLabel)
        }
        let rowAccessibilityLabel = accessibilityParts.joined(separator: "，")

        return HStack(spacing: 0) {
            Button {
                openSubject(subject)
            } label: {
                SubjectPoster(
                    rawURL: subject.coverURL,
                    quality: coverQuality,
                    cornerRadius: posterRadius,
                    maxPixelSize: ExploreMetrics.posterMaxPixelSize
                ) {
                    ZStack(alignment: .topLeading) {
                        if showPublicRatings {
                            LinearGradient(
                                colors: [
                                    ChogumiExploreColors.darkShowcaseBacking.opacity(0.62),
                                    .clear,
                                ],
                                startPoint: .topLeading,
                                endPoint: .center
                            )

                            Text(verbatim: String(item.rank))
                                .font(ChogumiTypography.sectionTitle)
                                .fontWeight(.heavy)
                                .monospacedDigit()
                                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                                .foregroundStyle(Color.white.opacity(0.95))
                                .shadow(
                                    color: ChogumiExploreColors.embossedRankShadow,
                                    radius: 4,
                                    x: 0,
                                    y: 2
                                )
                                .padding(.top, ChogumiSpacing.xxs)
                                .padding(.leading, 6)
                        }

                        ChogumiCoverBadgeOverlay(
                            posterCornerRadius: posterRadius,
                            topTrailing: {
                                if let collectionType, collectionType != .unknown {
                                    ChogumiCoverCollectionOrb(
                                        collectionType: collectionType,
                                        subjectType: subject.type,
                                        isPending: pendingMark != nil
                                    )
                                }
                            }
                        )
                    }
                    .allowsHitTesting(false)
                }
                .frame(width: ExploreMetrics.rankingThumbWidth, height: ExploreMetrics.rankingThumbHeight)
                .chogumiCardZoomPosterAnchor(cornerRadius: posterRadius)
                .contentShape(ChogumiCornerShape(radius: posterRadius))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: rowAccessibilityLabel))
            .subjectCollectionContextMenu(
                subjectId: subject.id,
                subjectType: subject.type,
                currentCollectionType: collectionType,
                hasPendingMark: pendingMark != nil,
                origin: markOrigin,
                cornerRadius: posterRadius,
                showsOpenDetail: true,
                container: container,
                onOpenDetail: { openSubject(subject) },
                onEditCollection: { onEditCollection(subject) }
            )

            Button {
                openSubject(subject)
            } label: {
                VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                    Text(verbatim: subject.displayName)
                        .font(ChogumiTypography.cardTitle)
                        .foregroundStyle(ChogumiColors.inkPrimary)
                        .lineLimit(1)

                    if !metaParts.isEmpty {
                        MetaText(metaParts, font: ChogumiTypography.meta, color: ChogumiColors.inkSecondary)
                    }

                    if showPublicRatings && subject.ratingScore > 0 {
                        HStack(spacing: ChogumiSpacing.xxs) {
                            Image(systemName: "star.fill")
                                .font(ChogumiTypography.badge)
                                .foregroundStyle(ChogumiColors.ratingStar)
                                .accessibilityHidden(true)

                            Text(verbatim: String(format: "%.1f", subject.ratingScore))
                                .font(ChogumiTypography.numericBadge)
                                .foregroundStyle(ChogumiColors.inkPrimary)

                            if subject.ratingRank > 0 {
                                Text(verbatim: "#\(String(subject.ratingRank))")
                                    .font(ChogumiTypography.badge)
                                    .monospacedDigit()
                                    .foregroundStyle(ChogumiColors.inkTertiary)
                            }
                        }
                    }
                }
                .padding(.leading, ChogumiSpacing.sm)
                .frame(maxWidth: .infinity, minHeight: ExploreMetrics.rankingThumbHeight, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHidden(true)
        }
        .chogumiCardZoomTouchScope(
            target: .subject(id: subject.id),
            surface: "explore.rankingRow"
        )
    }

    private func openSubject(_ subject: SubjectBo) {
        SubjectCoverHintCache.shared.record(
            subjectId: subject.id,
            coverURL: subject.coverURL,
            displayName: subject.displayName
        )
        onOpenSubject(subject.id)
    }
}

// MARK: - 5. 桂冠合集卡（浅彩衬底 + 纵深三连竖版海报 + 编号精选名录）

private struct ExploreLaureateCardShelfView: View {
    let moduleTitle: String
    let subjects: [SubjectBo]
    let container: AppContainer
    let markOrigin: MarkOrigin
    let marks: CollectionMarks
    let onOpenSubject: @MainActor (Int) -> Void
    let onEditCollection: @MainActor (SubjectBo) -> Void

    @Environment(\.colorScheme) private var colorScheme

    private var coverQuality: CoverQuality {
        container.preferences?.coverQuality ?? .default
    }

    private var showPublicRatings: Bool {
        container.resolvedFeatures.publicRatings
    }

    private var groups: [ExploreLaureateGroup] {
        ExplorePresentation.laureateGroups(
            from: subjects,
            groupSize: ExploreMetrics.laureateGroupSize,
            maxGroups: ExploreMetrics.laureateMaxGroups
        )
    }

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: ChogumiSpacing.sm) {
                ForEach(groups) { group in
                    laureateCard(group: group)
                }
            }
            .padding(.horizontal, ChogumiSpacing.md)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }

    private func laureateCard(group: ExploreLaureateGroup) -> some View {
        let shape = ChogumiCornerShape(radius: ChogumiRadius.xxl)
        let cardTitle = group.pageIndex == 0
            ? moduleTitle
            : "\(moduleTitle) \(group.pageIndex + 1)"

        return VStack(spacing: ChogumiSpacing.sm) {
            ExploreLaurelHeaderView(title: cardTitle)
                .frame(maxWidth: .infinity)

            laureateTrioStage(items: group.items)

            VStack(spacing: ChogumiSpacing.xs) {
                ForEach(group.items) { item in
                    laureateIndexRow(item: item)
                }
            }
        }
        .padding(.horizontal, ChogumiSpacing.md)
        .padding(.vertical, ChogumiSpacing.md)
        .frame(width: ExploreMetrics.laureateCardWidth, alignment: .top)
        .background {
            shape
                .fill(ChogumiExploreColors.mediaCardTintGradient(at: group.pageIndex + 1))
                .overlay {
                    shape.strokeBorder(
                        ChogumiColors.strokeSubtle,
                        lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                    )
                }
        }
        .shadow(
            color: Color.black.opacity(colorScheme == .dark ? 0.36 : 0.06),
            radius: 14,
            x: 0,
            y: 6
        )
    }

    private func laureateTrioStage(items: [ExploreRankingCardItem]) -> some View {
        let count = items.count
        let offset1: CGFloat = switch count {
        case 1: 0
        case 2: -34
        default: ExploreMetrics.laureatePoster1OffsetX
        }
        let offset2: CGFloat = count == 2 ? 34 : ExploreMetrics.laureatePoster2OffsetX

        return ZStack {
            if items.indices.contains(2) {
                laureatePosterButton(
                    subject: items[2].subject,
                    size: ExploreMetrics.laureatePoster3Size,
                    opacity: 0.92
                )
                .offset(x: ExploreMetrics.laureatePoster3OffsetX)
                .zIndex(1)
            }
            if items.indices.contains(1) {
                laureatePosterButton(
                    subject: items[1].subject,
                    size: ExploreMetrics.laureatePoster2Size,
                    opacity: 1.0
                )
                .offset(x: offset2)
                .zIndex(2)
            }
            if items.indices.contains(0) {
                laureatePosterButton(
                    subject: items[0].subject,
                    size: ExploreMetrics.laureatePoster1Size,
                    opacity: 1.0
                )
                .offset(x: offset1)
                .zIndex(3)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: ExploreMetrics.laureateStageHeight)
    }

    private func laureatePosterButton(subject: SubjectBo, size: CGSize, opacity: Double) -> some View {
        let pendingMark = marks.pending(for: subject.id)
        let collectionType = pendingMark?.type ?? marks.types[subject.id]
        let radius = ChogumiRadius.md

        return Button {
            openSubject(subject)
        } label: {
            SubjectPoster(
                rawURL: subject.coverURL,
                quality: coverQuality,
                cornerRadius: radius,
                maxPixelSize: ExploreMetrics.posterMaxPixelSize
            )
            .frame(width: size.width, height: size.height)
            .opacity(opacity)
            .shadow(color: Color.black.opacity(0.24), radius: 10, x: 0, y: 5)
            .contentShape(ChogumiCornerShape(radius: radius))
        }
        .buttonStyle(.plain)
        .chogumiCardZoomSource(
            target: .subject(id: subject.id),
            surface: "explore.laureatePoster",
            cornerRadius: radius
        )
        .subjectCollectionContextMenu(
            subjectId: subject.id,
            subjectType: subject.type,
            currentCollectionType: collectionType,
            hasPendingMark: pendingMark != nil,
            origin: markOrigin,
            cornerRadius: radius,
            showsOpenDetail: true,
            container: container,
            onOpenDetail: { openSubject(subject) },
            onEditCollection: { onEditCollection(subject) }
        )
        .accessibilityLabel(Text(verbatim: subject.displayName))
    }

    private func laureateIndexRow(item: ExploreRankingCardItem) -> some View {
        let subject = item.subject
        let pendingMark = marks.pending(for: subject.id)
        let collectionType = pendingMark?.type ?? marks.types[subject.id]

        return Button {
            openSubject(subject)
        } label: {
            HStack(spacing: ChogumiSpacing.xs) {
                if showPublicRatings {
                    Text(verbatim: String(item.rank))
                        .font(ChogumiTypography.actionCompact)
                        .fontWeight(.bold)
                        .foregroundStyle(ChogumiColors.inkTertiary)
                        .frame(minWidth: ExploreMetrics.laureateRankColumnWidth, alignment: .leading)
                }

                Text(verbatim: subject.displayName)
                    .font(ChogumiTypography.body)
                    .fontWeight(.semibold)
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if showPublicRatings && subject.ratingScore > 0 {
                    HStack(spacing: 3) {
                        Image(systemName: "star.fill")
                            .font(ChogumiTypography.badge)
                            .foregroundStyle(ChogumiColors.ratingStar)
                            .accessibilityHidden(true)
                        Text(verbatim: String(format: "%.1f", subject.ratingScore))
                            .font(ChogumiTypography.numericBadge)
                            .foregroundStyle(ChogumiColors.inkSecondary)
                    }
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .subjectCollectionContextMenu(
            subjectId: subject.id,
            subjectType: subject.type,
            currentCollectionType: collectionType,
            hasPendingMark: pendingMark != nil,
            origin: markOrigin,
            cornerRadius: ChogumiRadius.sm,
            showsOpenDetail: true,
            container: container,
            onOpenDetail: { openSubject(subject) },
            onEditCollection: { onEditCollection(subject) }
        )
    }

    private func openSubject(_ subject: SubjectBo) {
        SubjectCoverHintCache.shared.record(
            subjectId: subject.id,
            coverURL: subject.coverURL,
            displayName: subject.displayName
        )
        onOpenSubject(subject.id)
    }
}

// MARK: - 6. 策展大卡（封面氛围虚化顶图 + 清晰 3:4 主封面 + 无缝海报抽屉）

private struct ExploreCuratedHeroShelfView: View {
    let moduleTitle: String
    let subjects: [SubjectBo]
    let container: AppContainer
    let markOrigin: MarkOrigin
    let marks: CollectionMarks
    let onPaletteResolved: @MainActor (Int, CoverAmbientPalette) -> Void
    let onOpenSubject: @MainActor (Int) -> Void
    let onEditCollection: @MainActor (SubjectBo) -> Void

    @Environment(\.colorScheme) private var colorScheme

    private var coverQuality: CoverQuality {
        container.preferences?.coverQuality ?? .default
    }

    private var features: AppFeatures {
        container.resolvedFeatures
    }

    var body: some View {
        if let lead = subjects.first {
            let cardShape = ChogumiCornerShape(radius: ChogumiRadius.xxl)
            let drawerItems = Array(subjects.prefix(ExploreMetrics.curatedDrawerMaxItems))

            VStack(spacing: 0) {
                curatedLeadBanner(lead: lead, totalCount: subjects.count)

                curatedPosterDrawer(items: drawerItems)
            }
            .background(ChogumiColors.elevated)
            .clipShape(cardShape)
            .overlay {
                cardShape.strokeBorder(
                    ChogumiColors.strokeSubtle,
                    lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                )
            }
            .shadow(
                color: Color.black.opacity(colorScheme == .dark ? 0.42 : 0.08),
                radius: 16,
                x: 0,
                y: 8
            )
            .padding(.horizontal, ChogumiSpacing.md)
        }
    }

    private func curatedLeadBanner(lead: SubjectBo, totalCount: Int) -> some View {
        let pendingMark = marks.pending(for: lead.id)
        let collectionType = pendingMark?.type ?? marks.types[lead.id]
        let posterRadius = ChogumiRadius.md
        let metaParts = ExplorePresentation.heroMetaParts(lead, maxTags: 2)

        return Button {
            openSubject(lead)
        } label: {
            HStack(alignment: .center, spacing: ChogumiSpacing.md) {
                SubjectPoster(
                    rawURL: lead.coverURL,
                    quality: coverQuality,
                    cornerRadius: posterRadius,
                    maxPixelSize: ExploreMetrics.posterMaxPixelSize,
                    onPaletteResolved: { palette in
                        onPaletteResolved(lead.id, palette)
                    }
                ) {
                    ChogumiCoverBadgeOverlay(
                        posterCornerRadius: posterRadius,
                        topTrailing: {
                            if let collectionType, collectionType != .unknown {
                                ChogumiCoverCollectionOrb(
                                    collectionType: collectionType,
                                    subjectType: lead.type,
                                    isPending: pendingMark != nil
                                )
                            }
                        }
                    )
                    .allowsHitTesting(false)
                }
                .frame(
                    width: ExploreMetrics.curatedLeadPosterWidth,
                    height: ExploreMetrics.curatedLeadPosterHeight
                )
                .shadow(color: Color.black.opacity(0.42), radius: 14, x: 0, y: 7)

                VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                    ExploreLaurelHeaderView(
                        title: "\(moduleTitle)精选",
                        foreground: Color.white.opacity(0.90),
                        laurelColor: Color.white.opacity(0.72)
                    )

                    Text(verbatim: lead.displayName)
                        .font(ChogumiTypography.pageTitle)
                        .fontWeight(.bold)
                        .foregroundStyle(Color.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    if !metaParts.isEmpty {
                        MetaText(metaParts, font: ChogumiTypography.badge, color: Color.white.opacity(0.82))
                    }

                    Spacer(minLength: ChogumiSpacing.xs)

                    HStack(spacing: ChogumiSpacing.sm) {
                        if features.publicRatings && lead.ratingScore > 0 {
                            HStack(spacing: 3) {
                                Image(systemName: "star.fill")
                                    .font(ChogumiTypography.badge)
                                    .foregroundStyle(ChogumiColors.ratingStar)
                                    .accessibilityHidden(true)
                                Text(verbatim: String(format: "%.1f", lead.ratingScore))
                                    .font(ChogumiTypography.numericBadge)
                                    .foregroundStyle(Color.white)
                            }
                        }

                        Text(verbatim: "共 \(String(totalCount)) 部")
                            .font(ChogumiTypography.badge)
                            .monospacedDigit()
                            .foregroundStyle(Color.white.opacity(0.74))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, ChogumiSpacing.md)
            .padding(.vertical, ChogumiSpacing.md)
            .frame(maxWidth: .infinity, minHeight: ExploreMetrics.curatedHeroTopHeight, alignment: .leading)
            .background {
                SubjectPoster(
                    rawURL: lead.coverURL,
                    quality: .default,
                    cornerRadius: 0,
                    showsBorder: false,
                    maxPixelSize: 220
                )
                .scaleEffect(ExploreMetrics.curatedBackdropOverscan)
                .blur(radius: ExploreMetrics.curatedBackdropBlurRadius, opaque: true)
                .overlay {
                    LinearGradient(
                        stops: [
                            .init(color: ChogumiExploreColors.darkShowcaseBacking.opacity(0.42), location: 0.0),
                            .init(color: ChogumiExploreColors.darkShowcaseBacking.opacity(0.82), location: 1.0),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
                .accessibilityHidden(true)
            }
            .clipped()
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .chogumiCardZoomSource(
            target: .subject(id: lead.id),
            surface: "explore.curatedLead",
            cornerRadius: ChogumiRadius.lg
        )
        .subjectCollectionContextMenu(
            subjectId: lead.id,
            subjectType: lead.type,
            currentCollectionType: collectionType,
            hasPendingMark: pendingMark != nil,
            origin: markOrigin,
            cornerRadius: posterRadius,
            showsOpenDetail: true,
            container: container,
            onOpenDetail: { openSubject(lead) },
            onEditCollection: { onEditCollection(lead) }
        )
    }

    private func curatedPosterDrawer(items: [SubjectBo]) -> some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: ExploreMetrics.curatedDrawerSpacing) {
                ForEach(items) { subject in
                    curatedDrawerItem(subject: subject)
                }
            }
            .padding(.horizontal, ChogumiSpacing.sm)
            .padding(.vertical, ChogumiSpacing.sm)
        }
        .scrollIndicators(.hidden)
        .background(ChogumiExploreColors.curatedDrawerSurface)
    }

    private func curatedDrawerItem(subject: SubjectBo) -> some View {
        let pendingMark = marks.pending(for: subject.id)
        let collectionType = pendingMark?.type ?? marks.types[subject.id]
        let radius = ChogumiRadius.sm
        let yearText = subject.date.flatMap(parseSubjectYearMonth).map { String($0.year) }

        var accessibilityParts = [subject.displayName]
        if let yearText {
            accessibilityParts.append(yearText)
        }
        if let collectionType, collectionType != .unknown {
            let statusLabel = collectionType.displayLabel(for: subject.type)
            accessibilityParts.append(pendingMark != nil ? "\(statusLabel)，待提交" : statusLabel)
        }
        if let resolvedScore = ChogumiCoverScoreBadge.resolvedBadge(
            score: subject.ratingScore,
            rank: subject.ratingRank,
            features: features
        ) {
            switch resolvedScore {
            case .score(let value):
                accessibilityParts.append("评分 \(value)")
            case .rank(let value):
                accessibilityParts.append("排名 \(value)")
            }
        }
        let drawerAccessibilityLabel = accessibilityParts.joined(separator: "，")

        return VStack(alignment: .leading, spacing: 0) {
            Button {
                openSubject(subject)
            } label: {
                SubjectPoster(
                    rawURL: subject.coverURL,
                    quality: coverQuality,
                    cornerRadius: radius,
                    maxPixelSize: ExploreMetrics.posterMaxPixelSize
                ) {
                    ChogumiCoverBadgeOverlay(
                        posterCornerRadius: radius,
                        topTrailing: {
                            if let collectionType, collectionType != .unknown {
                                ChogumiCoverCollectionOrb(
                                    collectionType: collectionType,
                                    subjectType: subject.type,
                                    isPending: pendingMark != nil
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
                    .allowsHitTesting(false)
                }
                .frame(
                    width: ExploreMetrics.curatedDrawerPosterWidth,
                    height: ExploreMetrics.curatedDrawerPosterHeight
                )
                .chogumiCardZoomPosterAnchor(cornerRadius: radius)
                .contentShape(ChogumiCornerShape(radius: radius))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: drawerAccessibilityLabel))
            .subjectCollectionContextMenu(
                subjectId: subject.id,
                subjectType: subject.type,
                currentCollectionType: collectionType,
                hasPendingMark: pendingMark != nil,
                origin: markOrigin,
                cornerRadius: radius,
                showsOpenDetail: true,
                container: container,
                onOpenDetail: { openSubject(subject) },
                onEditCollection: { onEditCollection(subject) }
            )

            Button {
                openSubject(subject)
            } label: {
                VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                    Text(verbatim: subject.displayName)
                        .font(ChogumiTypography.badge)
                        .fontWeight(.semibold)
                        .foregroundStyle(ChogumiColors.inkPrimary)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    if let yearText {
                        Text(verbatim: yearText)
                            .font(ChogumiTypography.badge)
                            .monospacedDigit()
                            .foregroundStyle(ChogumiColors.inkSecondary)
                            .lineLimit(1)
                    }
                }
                .padding(.top, ChogumiSpacing.xxs)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHidden(true)
        }
        .frame(width: ExploreMetrics.curatedDrawerPosterWidth, alignment: .leading)
        .chogumiCardZoomTouchScope(
            target: .subject(id: subject.id),
            surface: "explore.curatedDrawer"
        )
    }

    private func openSubject(_ subject: SubjectBo) {
        SubjectCoverHintCache.shared.record(
            subjectId: subject.id,
            coverURL: subject.coverURL,
            displayName: subject.displayName
        )
        onOpenSubject(subject.id)
    }
}

// MARK: - 7. 海报拼贴墙（三行错落竖版 3:4 封面展示卡，边缘裁切绝不撑宽父滚动容器且整卡命中不外溢）

private struct ExplorePosterCollageShelfView: View {
    let moduleTitle: String
    let subjects: [SubjectBo]
    let container: AppContainer
    let onOpenAll: @MainActor () -> Void

    @Environment(\.colorScheme) private var colorScheme

    private var coverQuality: CoverQuality {
        container.preferences?.coverQuality ?? .default
    }

    private var collageRows: [[ExploreCollageCell]] {
        ExplorePresentation.collageRows(
            from: subjects,
            rowCount: ExploreMetrics.collageRowCount,
            itemsPerRow: ExploreMetrics.collageItemsPerRow
        )
    }

    private var stageHeight: CGFloat {
        let rows = CGFloat(max(1, collageRows.count))
        return rows * ExploreMetrics.collageTileHeight
            + CGFloat(max(0, collageRows.count - 1)) * ExploreMetrics.collageTileGap
    }

    var body: some View {
        if !collageRows.isEmpty {
            let cardShape = ChogumiCornerShape(radius: ChogumiRadius.xxl)

            Button(action: onOpenAll) {
                VStack(spacing: ChogumiSpacing.md) {
                    Color.clear
                        .frame(maxWidth: .infinity)
                        .frame(height: stageHeight)
                        .overlay(alignment: .center) {
                            VStack(spacing: ExploreMetrics.collageTileGap) {
                                ForEach(Array(collageRows.enumerated()), id: \.offset) { rowIndex, cells in
                                    HStack(spacing: ExploreMetrics.collageTileGap) {
                                        ForEach(cells) { cell in
                                            SubjectPoster(
                                                rawURL: cell.subject.coverURL,
                                                quality: coverQuality,
                                                cornerRadius: ChogumiRadius.sm,
                                                maxPixelSize: 220
                                            )
                                            .frame(
                                                width: ExploreMetrics.collageTileWidth,
                                                height: ExploreMetrics.collageTileHeight
                                            )
                                            .shadow(
                                                color: Color.black.opacity(colorScheme == .dark ? 0.36 : 0.16),
                                                radius: 6,
                                                x: 0,
                                                y: 3
                                            )
                                        }
                                    }
                                    .fixedSize(horizontal: true, vertical: false)
                                    .offset(x: rowShift(for: rowIndex))
                                }
                            }
                        }
                        .clipped()
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)

                    Text(verbatim: moduleTitle)
                        .font(ChogumiTypography.pageTitle)
                        .fontWeight(.heavy)
                        .foregroundStyle(ChogumiColors.inkPrimary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, ChogumiSpacing.md)
                }
                .padding(.top, ChogumiSpacing.sm)
                .padding(.bottom, ChogumiSpacing.md)
                .background {
                    cardShape
                        .fill(ChogumiColors.elevated)
                        .overlay {
                            cardShape.strokeBorder(
                                ChogumiColors.strokeSubtle,
                                lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                            )
                        }
                }
                .clipShape(cardShape)
                .shadow(
                    color: Color.black.opacity(colorScheme == .dark ? 0.42 : 0.08),
                    radius: 16,
                    x: 0,
                    y: 8
                )
                .contentShape(cardShape)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: moduleTitle))
            .padding(.horizontal, ChogumiSpacing.md)
        }
    }

    private func rowShift(for rowIndex: Int) -> CGFloat {
        switch rowIndex % 3 {
        case 0: ExploreMetrics.collageRowShiftLeft
        case 2: ExploreMetrics.collageRowShiftRight
        default: 0
        }
    }
}

#if DEBUG
private struct ExploreMediaLibraryPreviewShowcase: View {
    let part: Int
    let container = AppContainer()
    let today = BangumiSite.CalendarDay(year: 2026, month: 11, day: 30)
    let samples: [SubjectBo] = [
        SubjectBo(id: 400602, type: .anime, name: "Frieren", nameCn: "葬送的芙莉莲", summary: "勇者一行讨伐魔王之后，精灵魔法使踏上重新认识人类的漫长旅程。", date: "2023-09-29", ratingScore: 8.8, ratingRank: 22, eps: 28, metaTags: ["奇幻", "治愈", "漫画改"]),
        SubjectBo(id: 424883, type: .anime, name: "Meshi", nameCn: "迷宫饭", summary: "为了救回妹妹，冒险者小队决定在迷宫中就地取材料理魔物。", date: "2024-01-04", ratingScore: 8.3, ratingRank: 98, eps: 24, metaTags: ["奇幻", "美食", "冒险"]),
        SubjectBo(id: 464376, type: .anime, name: "Makeine", nameCn: "败犬女主太多了！", summary: "温水和彦与三位在恋爱中失利的少女度过的热闹青春日常。", date: "2024-07-13", ratingScore: 8.1, ratingRank: 186, eps: 12, metaTags: ["校园", "恋爱"]),
        SubjectBo(id: 425998, type: .anime, name: "GBC", nameCn: "GIRLS BAND CRY", summary: "在川崎相遇的五位少女用摇滚呐喊出内心的不甘与坚持。", date: "2024-04-05", ratingScore: 8.0, ratingRank: 228, eps: 13, metaTags: ["原创", "乐队"]),
        SubjectBo(id: 27364, type: .anime, name: "Hyouka", nameCn: "冰菓", date: "2012-04-22", ratingScore: 8.2, ratingRank: 152, eps: 22, metaTags: ["校园", "推理"]),
        SubjectBo(id: 1424, type: .anime, name: "K-ON!", nameCn: "轻音少女", date: "2009-04-02", ratingScore: 8.3, ratingRank: 101, eps: 13, metaTags: ["校园", "日常"]),
        SubjectBo(id: 9912, type: .anime, name: "Nichijou", nameCn: "日常", date: "2011-04-03", ratingScore: 8.5, ratingRank: 49, eps: 26, metaTags: ["日常", "搞笑"]),
        SubjectBo(id: 51, type: .anime, name: "CLANNAD", nameCn: "CLANNAD", date: "2007-10-04", ratingScore: 8.4, ratingRank: 74, eps: 23, metaTags: ["校园", "恋爱"]),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: ExploreMetrics.sectionSpacing) {
                if part == 0 {
                    shelf(title: .ranking, style: .rankingCard)
                    shelf(title: .named("奇幻"), style: .featurePoster)
                } else if part == 1 {
                    shelf(title: .named("日常"), style: .laureateCard)
                    shelf(title: .named("战斗"), style: .curatedHero)
                } else {
                    shelf(title: .named("恋爱"), style: .posterWall)
                    shelf(title: .named("剧场版"), style: .posterCollage)
                }
            }
            .padding(.vertical, ChogumiSpacing.md)
        }
        .chogumiCanvasBackground()
    }

    private func shelf(title: ExploreTitle, style: WorkShelfStyle) -> some View {
        ExploreWorksShelfView(
            title: title,
            contentKind: .search(SearchCriteria(subjectType: .anime, sort: .rank)),
            style: style,
            today: today,
            load: .ready(samples, fromCache: true),
            container: container,
            markOrigin: MarkOrigin(),
            marks: CollectionMarks(types: [400602: .done, 424883: .doing]),
            onPaletteResolved: { _, _ in },
            onOpenAll: {},
            onRetryShelf: {},
            onEnterArrange: {},
            onOpenSubject: { _ in },
            onEditCollection: { _ in }
        )
    }
}

#Preview("Explore - Media Works Part 1 (Light)") {
    ExploreMediaLibraryPreviewShowcase(part: 0)
        .preferredColorScheme(.light)
}

#Preview("Explore - Media Works Part 2 (Dark)") {
    ExploreMediaLibraryPreviewShowcase(part: 1)
        .preferredColorScheme(.dark)
}

#Preview("Explore - Media Works Part 3 (Light)") {
    ExploreMediaLibraryPreviewShowcase(part: 2)
        .preferredColorScheme(.light)
}
#endif
