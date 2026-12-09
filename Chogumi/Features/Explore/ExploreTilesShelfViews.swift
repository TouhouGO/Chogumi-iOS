import ChogumiModel
import ChogumiUI
import SwiftUI

// MARK: - 入口模块总分发器（完整覆盖全部 5 种竖版封面媒体库 `TileDrawing`）

/// 探索页入口模块视图：支持斜瀑宽卡（`cascadeWide`）、叠层方卡（`stackedTile`）、纯封面卡（`coverTile`）、年代海报行（`eraStrip`）与厂牌铭牌（`logoPlate`）。
struct ExploreTilesShelfView: View {
    let type: SubjectType
    let shelfId: String
    let title: ExploreTitle
    let tiles: [ExploreTile]
    let drawing: TileDrawing
    let resetGeneration: UInt64
    let container: AppContainer
    let markOrigin: MarkOrigin
    let marks: CollectionMarks
    let tileWorksLoad: @MainActor (String) -> Load<[SubjectBo]>
    let personLogoLoad: @MainActor (Int) -> Load<String?>
    let onTilesShown: @MainActor ([ExploreTile]) -> Void
    let onRetryTile: @MainActor (ExploreTile) -> Void
    let onEnterArrange: @MainActor () -> Void
    let onOpenTile: @MainActor (ExploreTile) -> Void
    let onOpenSubject: @MainActor (Int) -> Void
    let onEditCollection: @MainActor (SubjectBo) -> Void

    private var tileSignature: String {
        "\(resetGeneration):\(type.rawValue):\(shelfId):\(drawing.rawValue):\(tiles.map(\.label.key).joined(separator: ","))"
    }

    var body: some View {
        if !tiles.isEmpty {
            Group {
                if drawing == .eraStrip {
                    ExploreEraStripView(
                        title: title.displayTitle,
                        tiles: tiles,
                        resetGeneration: resetGeneration,
                        container: container,
                        markOrigin: markOrigin,
                        marks: marks,
                        tileWorksLoad: tileWorksLoad,
                        onSettledTile: { tile in
                            onTilesShown([tile])
                        },
                        onRetryTile: onRetryTile,
                        onEnterArrange: onEnterArrange,
                        onOpenTile: onOpenTile,
                        onOpenSubject: onOpenSubject,
                        onEditCollection: onEditCollection
                    )
                } else {
                    VStack(alignment: .leading, spacing: ExploreMetrics.shelfHeaderBottomSpacing) {
                        ExploreShelfHeaderView(
                            title: title.displayTitle,
                            onOpenAll: nil,
                            onEnterArrange: onEnterArrange
                        )

                        switch drawing {
                        case .cascadeWide:
                            ExploreCascadeWideTilesRow(
                                tiles: tiles,
                                loads: ExplorePresentation.rowWorks(
                                    loads: tiles.map { tileWorksLoad($0.label.key) },
                                    take: 4
                                ),
                                coverQuality: container.preferences?.coverQuality ?? .default,
                                onOpenTile: onOpenTile
                            )

                        case .stackedTile:
                            ExploreStackedTilesRow(
                                tiles: tiles,
                                loads: ExplorePresentation.rowWorks(
                                    loads: tiles.map { tileWorksLoad($0.label.key) },
                                    take: 3
                                ),
                                coverQuality: container.preferences?.coverQuality ?? .default,
                                onOpenTile: onOpenTile
                            )

                        case .coverTile:
                            ExploreCoverTilesRow(
                                tiles: tiles,
                                loads: ExplorePresentation.rowWorks(
                                    loads: tiles.map { tileWorksLoad($0.label.key) },
                                    take: 1
                                ),
                                coverQuality: container.preferences?.coverQuality ?? .default,
                                onOpenTile: onOpenTile
                            )

                        case .logoPlate:
                            ExploreLogoTilesRow(
                                tiles: tiles,
                                personLogoLoad: personLogoLoad,
                                onOpenTile: onOpenTile
                            )

                        case .eraStrip:
                            EmptyView()
                        }
                    }
                }
            }
            .task(id: tileSignature) {
                if drawing != .eraStrip {
                    onTilesShown(tiles)
                }
            }
        }
    }
}

// MARK: - 1. 斜瀑宽卡（浅彩宽卡 + 右侧 -14° 斜瀑 2×2 竖版海报，行内作品严格去重）

private struct ExploreCascadeWideTilesRow: View {
    let tiles: [ExploreTile]
    let loads: [Load<[SubjectBo]>]
    let coverQuality: CoverQuality
    let onOpenTile: @MainActor (ExploreTile) -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: ChogumiSpacing.sm) {
                ForEach(Array(tiles.enumerated()), id: \.element.label.key) { index, tile in
                    let load = index < loads.count ? loads[index] : .pending
                    cascadeWideCard(tile: tile, index: index, load: load)
                }
            }
            .padding(.horizontal, ChogumiSpacing.md)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }

    private func cascadeWideCard(tile: ExploreTile, index: Int, load: Load<[SubjectBo]>) -> some View {
        let shape = ChogumiCornerShape(radius: ChogumiRadius.xl)
        let works = load.valueOrNil ?? []

        return Button {
            onOpenTile(tile)
        } label: {
            ZStack(alignment: .leading) {
                shape
                    .fill(ChogumiExploreColors.mediaCardTintGradient(at: index))

                cascadePosterWall(works: works, isPending: load == .pending)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                    .allowsHitTesting(false)

                VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                    Text(verbatim: tile.label.displayTitle)
                        .font(ChogumiTypography.sectionTitle)
                        .fontWeight(.bold)
                        .foregroundStyle(ChogumiColors.inkPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.80)

                    if let subtitle = tile.subtitle, !subtitle.isEmpty {
                        Text(verbatim: subtitle)
                            .font(ChogumiTypography.badge)
                            .foregroundStyle(ChogumiColors.inkSecondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: ExploreMetrics.cascadeTextMaxWidth, alignment: .leading)
                .padding(.leading, ChogumiSpacing.lg)
            }
            .frame(width: ExploreMetrics.cascadeCardWidth, height: ExploreMetrics.cascadeCardHeight)
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(
                    ChogumiColors.strokeSubtle,
                    lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                )
            }
            .shadow(
                color: Color.black.opacity(colorScheme == .dark ? 0.34 : 0.06),
                radius: 12,
                x: 0,
                y: 5
            )
            .contentShape(shape)
        }
        .buttonStyle(.plain)
    }

    private func cascadePosterWall(works: [SubjectBo], isPending: Bool) -> some View {
        let slots: [SubjectBo?] = (0..<4).map { idx in
            guard !isPending, !works.isEmpty else { return nil }
            return works[idx % works.count]
        }

        return HStack(spacing: ExploreMetrics.cascadeMiniGap) {
            VStack(spacing: ExploreMetrics.cascadeMiniGap) {
                cascadeMiniPoster(subject: slots[0], isPending: isPending)
                cascadeMiniPoster(subject: slots[2], isPending: isPending)
            }
            VStack(spacing: ExploreMetrics.cascadeMiniGap) {
                cascadeMiniPoster(subject: slots[1], isPending: isPending)
                cascadeMiniPoster(subject: slots[3], isPending: isPending)
            }
            .offset(y: ChogumiSpacing.xs)
        }
        .rotationEffect(.degrees(ExploreMetrics.cascadeWallRotationDegrees))
        .offset(x: ExploreMetrics.cascadeWallOffsetX, y: ExploreMetrics.cascadeWallOffsetY)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func cascadeMiniPoster(subject: SubjectBo?, isPending: Bool) -> some View {
        Group {
            if let subject {
                SubjectPoster(
                    rawURL: subject.coverURL,
                    quality: coverQuality,
                    cornerRadius: ChogumiRadius.sm,
                    maxPixelSize: 200
                )
            } else if isPending {
                ChogumiCornerShape(radius: ChogumiRadius.sm)
                    .fill(ChogumiColors.skeletonFill)
            } else {
                ChogumiCornerShape(radius: ChogumiRadius.sm)
                    .fill(ChogumiColors.posterFallbackSurface)
            }
        }
        .frame(width: ExploreMetrics.cascadeMiniWidth, height: ExploreMetrics.cascadeMiniHeight)
        .shadow(color: Color.black.opacity(0.20), radius: 6, x: 0, y: 3)
    }
}

// MARK: - 2. 叠层方卡（圆角浅彩方卡 + 三层纵深 3:4 竖版封面叠层）

private struct ExploreStackedTilesRow: View {
    let tiles: [ExploreTile]
    let loads: [Load<[SubjectBo]>]
    let coverQuality: CoverQuality
    let onOpenTile: @MainActor (ExploreTile) -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: ChogumiSpacing.sm) {
                ForEach(Array(tiles.enumerated()), id: \.element.label.key) { index, tile in
                    let load = index < loads.count ? loads[index] : .pending
                    stackedTileCard(tile: tile, index: index, load: load)
                }
            }
            .padding(.horizontal, ChogumiSpacing.md)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }

    private func stackedTileCard(tile: ExploreTile, index: Int, load: Load<[SubjectBo]>) -> some View {
        let shape = ChogumiCornerShape(radius: ChogumiRadius.xl)
        let works = load.valueOrNil ?? []

        return Button {
            onOpenTile(tile)
        } label: {
            VStack(spacing: ChogumiSpacing.sm) {
                stackedDeck(works: works, isPending: load == .pending)
                    .frame(width: ExploreMetrics.stackedDeckWidth, height: ExploreMetrics.stackedDeckHeight)
                    .allowsHitTesting(false)

                Text(verbatim: tile.label.displayTitle)
                    .font(ChogumiTypography.actionSecondary)
                    .fontWeight(.bold)
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }
            .padding(.horizontal, ChogumiSpacing.sm)
            .padding(.top, ChogumiSpacing.sm)
            .padding(.bottom, ChogumiSpacing.sm)
            .frame(width: ExploreMetrics.stackedTileWidth)
            .frame(minHeight: ExploreMetrics.stackedTileHeight)
            .background {
                shape
                    .fill(ChogumiExploreColors.mediaCardTintGradient(at: index + 2))
                    .overlay {
                        shape.strokeBorder(
                            ChogumiColors.strokeSubtle,
                            lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                        )
                    }
            }
            .clipShape(shape)
            .shadow(
                color: Color.black.opacity(colorScheme == .dark ? 0.34 : 0.06),
                radius: 12,
                x: 0,
                y: 5
            )
            .contentShape(shape)
        }
        .buttonStyle(.plain)
    }

    private func stackedDeck(works: [SubjectBo], isPending: Bool) -> some View {
        let displayCount = isPending ? 3 : min(max(works.count, 1), 3)

        return ZStack {
            ForEach(Array((0..<displayCount).reversed()), id: \.self) { depth in
                let offsetX: CGFloat = stackedLayerOffsetX(depth: depth, count: displayCount)
                let scale: CGFloat = switch depth {
                case 0: 1.0
                case 1: ExploreMetrics.stackedLayer2Scale
                default: ExploreMetrics.stackedLayer3Scale
                }
                let opacity: Double = switch depth {
                case 0: 1.0
                case 1: 0.86
                default: 0.65
                }

                Group {
                    if isPending {
                        ChogumiCornerShape(radius: ChogumiRadius.sm)
                            .fill(ChogumiColors.skeletonFill)
                    } else if works.indices.contains(depth) {
                        SubjectPoster(
                            rawURL: works[depth].coverURL,
                            quality: coverQuality,
                            cornerRadius: ChogumiRadius.sm,
                            maxPixelSize: 220
                        )
                    } else {
                        ChogumiCornerShape(radius: ChogumiRadius.sm)
                            .fill(ChogumiColors.posterFallbackSurface)
                    }
                }
                .frame(width: ExploreMetrics.stackedCoverWidth, height: ExploreMetrics.stackedCoverHeight)
                .scaleEffect(scale)
                .offset(x: offsetX)
                .opacity(opacity)
                .shadow(color: Color.black.opacity(0.22), radius: 6, x: 0, y: 3)
            }
        }
        .frame(width: ExploreMetrics.stackedDeckWidth, height: ExploreMetrics.stackedDeckHeight)
        .accessibilityHidden(true)
    }

    private func stackedLayerOffsetX(depth: Int, count: Int) -> CGFloat {
        switch count {
        case 1:
            return 0
        case 2:
            return depth == 0 ? -4 : 5
        default:
            switch depth {
            case 0: return -6
            case 1: return ExploreMetrics.stackedLayer2OffsetX - 4
            default: return ExploreMetrics.stackedLayer3OffsetX - 2
            }
        }
    }
}

// MARK: - 3. 纯封面卡（无框 3:4 竖版代表作大封面直出画布）

private struct ExploreCoverTilesRow: View {
    let tiles: [ExploreTile]
    let loads: [Load<[SubjectBo]>]
    let coverQuality: CoverQuality
    let onOpenTile: @MainActor (ExploreTile) -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: ChogumiSpacing.sm) {
                ForEach(Array(tiles.enumerated()), id: \.element.label.key) { index, tile in
                    let load = index < loads.count ? loads[index] : .pending
                    coverTileCard(tile: tile, index: index, load: load)
                }
            }
            .padding(.horizontal, ChogumiSpacing.md)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }

    private func coverTileCard(tile: ExploreTile, index: Int, load: Load<[SubjectBo]>) -> some View {
        let radius = ChogumiRadius.lg
        let shape = ChogumiCornerShape(radius: radius)
        let rep = load.valueOrNil?.first

        return Button {
            onOpenTile(tile)
        } label: {
            ZStack(alignment: .bottomLeading) {
                if let rep {
                    SubjectPoster(
                        rawURL: rep.coverURL,
                        quality: coverQuality,
                        cornerRadius: radius,
                        showsBorder: false,
                        maxPixelSize: ExploreMetrics.posterMaxPixelSize
                    )
                } else if load == .pending {
                    shape.fill(ChogumiColors.skeletonFill)
                } else {
                    shape.fill(ChogumiExploreColors.mediaCardTintGradient(at: index))
                }

                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.45),
                        .init(color: ChogumiExploreColors.darkShowcaseBacking.opacity(0.84), location: 1.0),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: tile.label.displayTitle)
                        .font(ChogumiTypography.cardTitle)
                        .fontWeight(.bold)
                        .foregroundStyle(Color.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)

                    if let subtitle = tile.subtitle, !subtitle.isEmpty {
                        Text(verbatim: subtitle)
                            .font(ChogumiTypography.badge)
                            .foregroundStyle(Color.white.opacity(0.78))
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, ChogumiSpacing.sm)
                .padding(.bottom, ChogumiSpacing.sm)
            }
            .frame(width: ExploreMetrics.coverTileWidth, height: ExploreMetrics.coverTileHeight)
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(
                    ChogumiColors.strokeSubtle,
                    lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                )
            }
            .shadow(
                color: Color.black.opacity(colorScheme == .dark ? 0.38 : 0.14),
                radius: 10,
                x: 0,
                y: 5
            )
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: tile.label.displayTitle))
    }
}

// MARK: - 4. 年代海报行（无外框媒体库年代药丸栏 + 纯 3:4 竖版海报行）

private struct ExploreEraStripView: View {
    let title: String
    let tiles: [ExploreTile]
    let resetGeneration: UInt64
    let container: AppContainer
    let markOrigin: MarkOrigin
    let marks: CollectionMarks
    let tileWorksLoad: @MainActor (String) -> Load<[SubjectBo]>
    let onSettledTile: @MainActor (ExploreTile) -> Void
    let onRetryTile: @MainActor (ExploreTile) -> Void
    let onEnterArrange: @MainActor () -> Void
    let onOpenTile: @MainActor (ExploreTile) -> Void
    let onOpenSubject: @MainActor (Int) -> Void
    let onEditCollection: @MainActor (SubjectBo) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selectedIndex: Int = 0

    var body: some View {
        let count = tiles.count
        if count > 0 {
            let safeIndex = min(max(0, selectedIndex), count - 1)
            let activeTile = tiles[safeIndex]
            let load = tileWorksLoad(activeTile.label.key)

            VStack(alignment: .leading, spacing: ExploreMetrics.shelfHeaderBottomSpacing) {
                ExploreShelfHeaderView(
                    title: title,
                    trailingActionTitle: activeTile.label.displayTitle,
                    onOpenAll: { onOpenTile(activeTile) },
                    onEnterArrange: onEnterArrange
                )

                eraPillStrip(activeIndex: safeIndex)

                settledWorksStrip(activeTile: activeTile, load: load)
            }
            .task(id: "\(resetGeneration):\(activeTile.label.key)") {
                onSettledTile(activeTile)
            }
        }
    }

    private func eraPillStrip(activeIndex: Int) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: ChogumiSpacing.xs) {
                ForEach(Array(tiles.enumerated()), id: \.element.label.key) { index, tile in
                    let isSelected = index == activeIndex
                    Button {
                        let anim = ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion)
                        withAnimation(anim) {
                            selectedIndex = index
                        }
                    } label: {
                        Text(verbatim: eraPillLabel(for: tile))
                            .font(ChogumiTypography.actionSecondary)
                            .fontWeight(isSelected ? .bold : .semibold)
                            .monospacedDigit()
                            .foregroundStyle(isSelected ? ChogumiColors.canvas : ChogumiColors.inkSecondary)
                            .padding(.horizontal, ChogumiSpacing.sm)
                            .padding(.vertical, 6)
                            .background {
                                if isSelected {
                                    Capsule().fill(ChogumiColors.inkPrimary)
                                }
                            }
                            .frame(minHeight: ChogumiControlMetrics.secondaryButtonHitHeight)
                            .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: tile.label.displayTitle))
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .padding(.horizontal, ChogumiSpacing.md)
        }
        .scrollIndicators(.hidden)
        .chogumiWheelSwipeExcluded()
        .sensoryFeedback(.selection, trigger: activeIndex)
    }

    private func eraPillLabel(for tile: ExploreTile) -> String {
        if case .decade(let startYear) = tile.label {
            return "\(startYear)s"
        }
        return tile.big
    }

    @ViewBuilder
    private func settledWorksStrip(activeTile: ExploreTile, load: Load<[SubjectBo]>) -> some View {
        Group {
            switch load {
            case .pending:
                ScrollView(.horizontal) {
                    HStack(spacing: ChogumiSpacing.sm) {
                        ForEach(0..<4, id: \.self) { _ in
                            VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                                ChogumiCornerShape(radius: ChogumiRadius.md)
                                    .fill(ChogumiColors.skeletonFill)
                                    .frame(
                                        width: ExploreMetrics.posterRowCardWidth,
                                        height: ExploreMetrics.posterRowCardWidth / ExploreMetrics.posterAspectRatio
                                    )
                                Capsule().fill(ChogumiColors.skeletonFill).frame(width: 78, height: 12)
                            }
                        }
                    }
                    .padding(.horizontal, ChogumiSpacing.md)
                }
                .scrollIndicators(.hidden)
                .scrollDisabled(true)
                .accessibilityHidden(true)

            case .ready(let subjects, _):
                if subjects.isEmpty {
                    Text(verbatim: "该年代暂无作品")
                        .font(ChogumiTypography.meta)
                        .foregroundStyle(ChogumiColors.inkSecondary)
                        .frame(maxWidth: .infinity, minHeight: ExploreMetrics.inlineFailureCardMinHeight, alignment: .leading)
                        .padding(.horizontal, ChogumiSpacing.md)
                } else {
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
                                    zoomSurface: "explore.eraStrip.\(activeTile.label.key)",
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

            case .failed(let failure):
                ExploreInlineShelfFailureView(
                    failure: failure,
                    onRetry: { onRetryTile(activeTile) }
                )
            }
        }
        .id(activeTile.label.key)
        .transition(.opacity)
        .animation(
            ChogumiMotion.resolved(ChogumiMotion.reducedCrossFade, reducedMotion: reduceMotion),
            value: activeTile.label.key
        )
    }
}

// MARK: - 5. 厂牌铭牌（官方 Simple Icons 平台矢量标 + 制作公司去白边纯白铭牌）

private struct ExploreLogoTilesRow: View {
    let tiles: [ExploreTile]
    let personLogoLoad: @MainActor (Int) -> Load<String?>
    let onOpenTile: @MainActor (ExploreTile) -> Void

    @Environment(\.chogumiMediaURLResolver) private var urlResolver
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: ChogumiSpacing.sm) {
                ForEach(tiles, id: \.label.key) { tile in
                    logoTileCard(tile: tile)
                }
            }
            .padding(.horizontal, ChogumiSpacing.md)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }

    private func logoTileCard(tile: ExploreTile) -> some View {
        let shape = ChogumiCornerShape(radius: ChogumiRadius.lg)

        return Button {
            onOpenTile(tile)
        } label: {
            VStack(spacing: ChogumiSpacing.xs) {
                logoVisual(tile: tile, shape: shape)
                    .shadow(
                        color: Color.black.opacity(colorScheme == .dark ? 0.34 : 0.06),
                        radius: 10,
                        x: 0,
                        y: 4
                    )

                Text(verbatim: tile.label.displayTitle)
                    .font(ChogumiTypography.badge)
                    .foregroundStyle(ChogumiColors.inkSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.84)
                    .frame(width: ExploreMetrics.logoTileWidth)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func logoVisual(tile: ExploreTile, shape: ChogumiCornerShape) -> some View {
        let plateSize = CGSize(width: ExploreMetrics.logoBoxWidth, height: ExploreMetrics.logoBoxHeight)

        switch tile.logo {
        case .platform(let platform):
            ZStack {
                shape
                    .fill(ChogumiColors.elevated)
                    .overlay {
                        shape.strokeBorder(
                            ChogumiColors.strokeSubtle,
                            lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                        )
                    }

                ExplorePlatformLogoView(
                    platform: platform,
                    maxSize: CGSize(width: 56, height: 34)
                )
            }
            .frame(width: plateSize.width, height: plateSize.height)

        case .company(let personId):
            let load = personLogoLoad(personId)
            let resolvedURL: URL? = if case .ready(let rawURL, _) = load,
                                       let rawURL,
                                       !rawURL.isEmpty {
                urlResolver.coverURL(
                    raw: rawURL,
                    quality: .default,
                    widthPx: ExploreMetrics.logoMaxPixelSize
                ) ?? URL(string: rawURL)
            } else {
                nil
            }
            ExploreCompanyLogoPlateView(
                loadState: load,
                resolvedURL: resolvedURL,
                maxPixelSize: ExploreMetrics.logoMaxPixelSize,
                size: plateSize,
                cornerRadius: ChogumiRadius.lg
            )

        case nil:
            ExploreCompanyLogoPlateView(
                loadState: .ready(nil, fromCache: true),
                resolvedURL: nil,
                maxPixelSize: ExploreMetrics.logoMaxPixelSize,
                size: plateSize,
                cornerRadius: ChogumiRadius.lg
            )
        }
    }
}

#if DEBUG
#Preview("Explore - Media Portals (Light)") {
    let container = AppContainer()
    let themeTiles = tilesOf(type: .anime, source: .fixed(.theme), keys: nil)
    let genreTiles = tilesOf(type: .game, source: .fixed(.genre), keys: nil)
    let formatTiles = tilesOf(type: .real, source: .fixed(.format), keys: nil)
    let decadeTiles = tilesOf(type: .anime, source: .fixed(.decade), keys: nil)
    let platformTiles = tilesOf(type: .game, source: .fixed(.platform), keys: nil)
    let samples: [SubjectBo] = [
        SubjectBo(id: 400602, type: .anime, name: "Frieren", nameCn: "葬送的芙莉莲", ratingScore: 8.8),
        SubjectBo(id: 424883, type: .anime, name: "Meshi", nameCn: "迷宫饭", ratingScore: 8.3),
        SubjectBo(id: 464376, type: .anime, name: "Makeine", nameCn: "败犬女主太多了！", ratingScore: 8.1),
        SubjectBo(id: 425998, type: .anime, name: "GBC", nameCn: "GIRLS BAND CRY", ratingScore: 8.0),
    ]

    ScrollView {
        VStack(alignment: .leading, spacing: ExploreMetrics.sectionSpacing) {
            ExploreTilesShelfView(
                type: .anime,
                shelfId: "tiles:THEME",
                title: .themeBrowse,
                tiles: themeTiles,
                drawing: .cascadeWide,
                resetGeneration: 0,
                container: container,
                markOrigin: MarkOrigin(),
                marks: CollectionMarks(),
                tileWorksLoad: { _ in .ready(samples, fromCache: true) },
                personLogoLoad: { _ in .pending },
                onTilesShown: { _ in },
                onRetryTile: { _ in },
                onEnterArrange: {},
                onOpenTile: { _ in },
                onOpenSubject: { _ in },
                onEditCollection: { _ in }
            )

            ExploreTilesShelfView(
                type: .game,
                shelfId: "tiles:GENRE",
                title: .genreBrowse,
                tiles: genreTiles,
                drawing: .stackedTile,
                resetGeneration: 0,
                container: container,
                markOrigin: MarkOrigin(),
                marks: CollectionMarks(),
                tileWorksLoad: { _ in .ready(samples, fromCache: true) },
                personLogoLoad: { _ in .pending },
                onTilesShown: { _ in },
                onRetryTile: { _ in },
                onEnterArrange: {},
                onOpenTile: { _ in },
                onOpenSubject: { _ in },
                onEditCollection: { _ in }
            )

            ExploreTilesShelfView(
                type: .real,
                shelfId: "tiles:FORMAT",
                title: .formatBrowse,
                tiles: formatTiles,
                drawing: .coverTile,
                resetGeneration: 0,
                container: container,
                markOrigin: MarkOrigin(),
                marks: CollectionMarks(),
                tileWorksLoad: { _ in .ready(samples, fromCache: true) },
                personLogoLoad: { _ in .pending },
                onTilesShown: { _ in },
                onRetryTile: { _ in },
                onEnterArrange: {},
                onOpenTile: { _ in },
                onOpenSubject: { _ in },
                onEditCollection: { _ in }
            )

            ExploreTilesShelfView(
                type: .anime,
                shelfId: "tiles:DECADE",
                title: .decadeBrowse,
                tiles: decadeTiles,
                drawing: .eraStrip,
                resetGeneration: 0,
                container: container,
                markOrigin: MarkOrigin(),
                marks: CollectionMarks(),
                tileWorksLoad: { _ in .ready(samples, fromCache: true) },
                personLogoLoad: { _ in .pending },
                onTilesShown: { _ in },
                onRetryTile: { _ in },
                onEnterArrange: {},
                onOpenTile: { _ in },
                onOpenSubject: { _ in },
                onEditCollection: { _ in }
            )

            ExploreTilesShelfView(
                type: .game,
                shelfId: "tiles:PLATFORM",
                title: .platformBrowse,
                tiles: platformTiles,
                drawing: .logoPlate,
                resetGeneration: 0,
                container: container,
                markOrigin: MarkOrigin(),
                marks: CollectionMarks(),
                tileWorksLoad: { _ in .pending },
                personLogoLoad: { _ in .pending },
                onTilesShown: { _ in },
                onRetryTile: { _ in },
                onEnterArrange: {},
                onOpenTile: { _ in },
                onOpenSubject: { _ in },
                onEditCollection: { _ in }
            )
        }
        .padding(.vertical, ChogumiSpacing.lg)
    }
    .chogumiCanvasBackground()
    .preferredColorScheme(.light)
}

#Preview("Explore - Media Portals (Dark)") {
    let container = AppContainer()
    let themeTiles = tilesOf(type: .anime, source: .fixed(.theme), keys: nil)
    let genreTiles = tilesOf(type: .game, source: .fixed(.genre), keys: nil)
    let decadeTiles = tilesOf(type: .anime, source: .fixed(.decade), keys: nil)
    let platformTiles = tilesOf(type: .game, source: .fixed(.platform), keys: nil)
    let samples: [SubjectBo] = [
        SubjectBo(id: 400602, type: .anime, name: "Frieren", nameCn: "葬送的芙莉莲", ratingScore: 8.8),
        SubjectBo(id: 424883, type: .anime, name: "Meshi", nameCn: "迷宫饭", ratingScore: 8.3),
        SubjectBo(id: 464376, type: .anime, name: "Makeine", nameCn: "败犬女主太多了！", ratingScore: 8.1),
        SubjectBo(id: 425998, type: .anime, name: "GBC", nameCn: "GIRLS BAND CRY", ratingScore: 8.0),
    ]

    ScrollView {
        VStack(alignment: .leading, spacing: ExploreMetrics.sectionSpacing) {
            ExploreTilesShelfView(
                type: .anime,
                shelfId: "tiles:THEME",
                title: .themeBrowse,
                tiles: themeTiles,
                drawing: .cascadeWide,
                resetGeneration: 0,
                container: container,
                markOrigin: MarkOrigin(),
                marks: CollectionMarks(),
                tileWorksLoad: { _ in .ready(samples, fromCache: true) },
                personLogoLoad: { _ in .pending },
                onTilesShown: { _ in },
                onRetryTile: { _ in },
                onEnterArrange: {},
                onOpenTile: { _ in },
                onOpenSubject: { _ in },
                onEditCollection: { _ in }
            )

            ExploreTilesShelfView(
                type: .game,
                shelfId: "tiles:GENRE",
                title: .genreBrowse,
                tiles: genreTiles,
                drawing: .stackedTile,
                resetGeneration: 0,
                container: container,
                markOrigin: MarkOrigin(),
                marks: CollectionMarks(),
                tileWorksLoad: { _ in .ready(samples, fromCache: true) },
                personLogoLoad: { _ in .pending },
                onTilesShown: { _ in },
                onRetryTile: { _ in },
                onEnterArrange: {},
                onOpenTile: { _ in },
                onOpenSubject: { _ in },
                onEditCollection: { _ in }
            )

            ExploreTilesShelfView(
                type: .game,
                shelfId: "tiles:PLATFORM",
                title: .platformBrowse,
                tiles: platformTiles,
                drawing: .logoPlate,
                resetGeneration: 0,
                container: container,
                markOrigin: MarkOrigin(),
                marks: CollectionMarks(),
                tileWorksLoad: { _ in .pending },
                personLogoLoad: { _ in .pending },
                onTilesShown: { _ in },
                onRetryTile: { _ in },
                onEnterArrange: {},
                onOpenTile: { _ in },
                onOpenSubject: { _ in },
                onEditCollection: { _ in }
            )

            ExploreTilesShelfView(
                type: .anime,
                shelfId: "tiles:DECADE",
                title: .decadeBrowse,
                tiles: decadeTiles,
                drawing: .eraStrip,
                resetGeneration: 0,
                container: container,
                markOrigin: MarkOrigin(),
                marks: CollectionMarks(),
                tileWorksLoad: { _ in .ready(samples, fromCache: true) },
                personLogoLoad: { _ in .pending },
                onTilesShown: { _ in },
                onRetryTile: { _ in },
                onEnterArrange: {},
                onOpenTile: { _ in },
                onOpenSubject: { _ in },
                onEditCollection: { _ in }
            )
        }
        .padding(.vertical, ChogumiSpacing.lg)
    }
    .chogumiCanvasBackground()
    .preferredColorScheme(.dark)
}
#endif
