import ChogumiModel
import ChogumiUI
import SwiftUI

/// 探索页顶部全幅沉浸式「近期热门」影院舞台（嵌入 `ImmersiveHeroScrollView` 头部插槽，与 `ImmersiveHeroBackdrop` 实时溶底联动）：
/// - 中央 3:4 抬升海报画廊支持 1:1 横向跟手滑动与轻点侧卡切焦，并经 `.chogumiWheelSwipeExcluded()` 与外层 5 分区切页手势和平隔离；
/// - 玻璃眉标展示 `近期热门 #N` 与受 `AppFeatures.publicRatings` 门控的评分，下方直落单行加粗标题与弹性胶囊指示点；
/// - 点击任意海报支持长按快捷收藏菜单与进入详情页。
struct ExploreCinemaHeroView: View {
    let type: SubjectType
    let heroContext: HeroLayoutContext
    let load: Load<[SubjectBo]>
    let currentIndex: Int
    let container: AppContainer
    let markOrigin: MarkOrigin
    let marks: CollectionMarks
    let onSelectIndex: @MainActor (Int) -> Void
    let onPaletteResolved: @MainActor (Int, CoverAmbientPalette) -> Void
    let onRetry: @MainActor () -> Void
    let onOpenSubject: @MainActor (Int) -> Void
    let onEditCollection: @MainActor (SubjectBo) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dragOffsetX: CGFloat = 0
    @State private var isHorizontalDragging = false
    @State private var pairLeadingIndex = 0

    private var coverQuality: CoverQuality {
        container.preferences?.coverQuality ?? .default
    }

    private var features: AppFeatures {
        container.resolvedFeatures
    }

    var body: some View {
        VStack(spacing: ChogumiSpacing.sm) {
            switch load {
            case .pending:
                heroSkeletonContent

            case .ready(let subjects, _):
                let items = Array(subjects.prefix(ExploreMetrics.heroMaxItems))
                if items.isEmpty {
                    heroEmptyPlaceholder
                } else {
                    let safeIndex = min(max(0, currentIndex), items.count - 1)
                    let activeSubject = items[safeIndex]
                    heroGalleryStage(items: items, activeIndex: safeIndex)
                    heroMetadataBlock(subject: activeSubject, rankIndex: safeIndex, count: items.count)
                }

            case .failed(let failure):
                SectionFailureView(failure: failure, onRetry: onRetry)
                    .frame(height: ExploreMetrics.heroStageHeight)
            }
        }
        .padding(.top, max(heroContext.restingTopInset + ChogumiSpacing.xs, ExploreMetrics.heroTopContentOffset))
        .padding(.bottom, ChogumiSpacing.md)
        .frame(width: heroContext.screenWidth, height: heroContext.heroHeight, alignment: .bottom)
    }

    // MARK: - 3:4 中央主海报与两侧景深画廊

    private func heroGalleryStage(items: [SubjectBo], activeIndex: Int) -> some View {
        let count = items.count
        let dragDelta = dragOffsetX / ExploreMetrics.heroSlideStepOffset

        return ZStack {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, subject in
                let effectiveDelta = ExplorePresentation.cinemaSlideDelta(
                    from: activeIndex, to: index, count: count, dragDelta: dragDelta,
                    pairLeadingIndex: pairLeadingIndex
                )
                if abs(effectiveDelta) <= ChogumiHorizontalCarouselSwipeMath.visibilityDeltaLimit {
                    let geo = ExplorePresentation.cinemaSlideGeometry(
                        delta: effectiveDelta,
                        stepOffset: ExploreMetrics.heroSlideStepOffset
                    )
                    let isActive = index == activeIndex
                    heroSlideCard(
                        subject: subject,
                        isActive: isActive,
                        dimOpacity: geo.dimOpacity,
                        onTap: {
                            guard !isHorizontalDragging else { return }
                            if isActive {
                                openSubject(subject)
                            } else {
                                let anim = ChogumiMotion.resolved(
                                    ChogumiMotion.tapPlace,
                                    reducedMotion: reduceMotion,
                                    allowCrossFade: false
                                )
                                withAnimation(anim) {
                                    onSelectIndex(index)
                                }
                            }
                        }
                    )
                    .scaleEffect(geo.scale)
                    .rotation3DEffect(
                        .degrees(geo.rotationDegrees),
                        axis: (x: 0, y: 1, z: 0),
                        perspective: ExploreMetrics.heroSlidePerspective
                    )
                    .offset(x: geo.offsetX)
                    .opacity(geo.opacity)
                    .zIndex(geo.zIndex)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: ExploreMetrics.heroStageHeight)
        .contentShape(.rect)
        .chogumiWheelSwipeExcluded()
        .chogumiHorizontalPanGesture(
            isEnabled: count > 1,
            onBegan: {
                handleHeroPanBegan(count: count)
            },
            onChanged: { translationX in
                handleHeroPanChanged(translationX, count: count)
            },
            onEnded: { translationX, velocityX, isCancelled in
                handleHeroPanEnded(
                    translationX: translationX,
                    velocityX: velocityX,
                    isCancelled: isCancelled,
                    activeIndex: activeIndex,
                    count: count
                )
            }
        )
        .onChange(of: reduceMotion) { _, isReduced in
            if isReduced, dragOffsetX != 0 || isHorizontalDragging {
                resetHeroDragImmediately()
            }
        }
        .onChange(of: count) { _, nextCount in
            pairLeadingIndex = 0
            if nextCount <= 1, dragOffsetX != 0 || isHorizontalDragging {
                resetHeroDragImmediately()
            }
        }
        .onDisappear {
            if dragOffsetX != 0 || isHorizontalDragging {
                resetHeroDragImmediately()
            }
        }
        .sensoryFeedback(.selection, trigger: activeIndex)
    }

    private func handleHeroPanBegan(count: Int) {
        guard count > 1 else { return }
        isHorizontalDragging = true
    }

    private func handleHeroPanChanged(_ translationX: CGFloat, count: Int) {
        let clamped = ChogumiHorizontalCarouselSwipeMath.clampedDragOffsetX(
            translationX,
            stepOffset: ExploreMetrics.heroSlideStepOffset,
            itemCount: count,
            reduceMotion: reduceMotion
        )
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            dragOffsetX = clamped
        }
    }

    private func handleHeroPanEnded(
        translationX: CGFloat,
        velocityX: CGFloat,
        isCancelled: Bool,
        activeIndex: Int,
        count: Int
    ) {
        isHorizontalDragging = false
        let step = ChogumiHorizontalCarouselSwipeMath.resolveStepDelta(
            translationX: translationX,
            velocityX: velocityX,
            commitDistance: ExploreMetrics.heroDragCommitDistance,
            commitVelocity: ExploreMetrics.heroDragCommitVelocity,
            itemCount: count,
            isCancelled: isCancelled
        )
        let anim = ChogumiMotion.resolved(
            ChogumiMotion.releaseSpring,
            reducedMotion: reduceMotion,
            allowCrossFade: false
        )
        if count == 2 {
            // 快甩可能在没有最后一帧 changed 的情况下直接提交。
            pairLeadingIndex = ExplorePresentation.cinemaPairLeadingIndex(
                active: activeIndex, dragDelta: step == 0 ? dragOffsetX : -CGFloat(step), resting: pairLeadingIndex
            )
        }
        withAnimation(anim) {
            dragOffsetX = 0
            if step != 0 {
                let nextIndex = ChogumiHorizontalCarouselSwipeMath.steppedIndex(
                    from: activeIndex,
                    by: step,
                    count: count
                )
                onSelectIndex(nextIndex)
            }
        }
    }

    private func resetHeroDragImmediately() {
        isHorizontalDragging = false
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            dragOffsetX = 0
        }
    }

    private func heroSlideCard(
        subject: SubjectBo,
        isActive: Bool,
        dimOpacity: Double,
        onTap: @escaping @MainActor () -> Void
    ) -> some View {
        let pendingMark = marks.pending(for: subject.id)
        let collectionType = pendingMark?.type ?? marks.types[subject.id]
        let radius = ChogumiRadius.xl

        return Button(action: onTap) {
            SubjectPoster(
                rawURL: subject.coverURL,
                quality: coverQuality,
                cornerRadius: radius,
                maxPixelSize: ExploreMetrics.heroPosterMaxPixelSize,
                onPaletteResolved: { palette in
                    onPaletteResolved(subject.id, palette)
                }
            ) {
                ZStack {
                    if dimOpacity > 0.01 {
                        ChogumiExploreColors.darkShowcaseBacking
                            .opacity(dimOpacity)
                    }
                    if isActive {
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
                }
                .allowsHitTesting(false)
            }
            .frame(width: ExploreMetrics.heroPosterWidth, height: ExploreMetrics.heroPosterHeight)
            .shadow(
                color: Color.black.opacity(isActive ? (colorScheme == .dark ? 0.56 : 0.24) : 0.14),
                radius: isActive ? ExploreMetrics.heroPosterShadowRadius : 10,
                x: 0,
                y: isActive ? ExploreMetrics.heroPosterShadowY : 6
            )
            .contentShape(ChogumiCornerShape(radius: radius))
        }
        .buttonStyle(.plain)
        .chogumiCardZoomSource(
            target: isActive ? .subject(id: subject.id) : nil,
            surface: "explore.cinemaHero.\(type.rawValue)",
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
            onOpenDetail: {
                openSubject(subject)
            },
            onEditCollection: {
                onEditCollection(subject)
            }
        )
        .accessibilityLabel(Text(verbatim: subject.displayName))
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    // MARK: - 玻璃眉标、标题与弹性指示点（恒定槽高零上下漂移）

    private func heroMetadataBlock(subject: SubjectBo, rankIndex: Int, count: Int) -> some View {
        let ratingValue = (features.publicRatings && subject.ratingScore > 0) ? subject.ratingScore : nil

        return ExploreHeroCaptionView(
            rankIndex: rankIndex,
            totalCount: count,
            title: subject.displayName,
            year: nil,
            ratingScore: ratingValue,
            isSkeleton: false,
            onTapTitle: {
                openSubject(subject)
            }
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

    // MARK: - 骨架与空回落（与就绪态共享完全一致的垂直几何高度）

    private var heroSkeletonContent: some View {
        Group {
            ZStack {
                ChogumiCornerShape(radius: ChogumiRadius.xl)
                    .fill(ChogumiColors.skeletonFill)
                    .frame(width: ExploreMetrics.heroPosterWidth * 0.82, height: ExploreMetrics.heroPosterHeight * 0.82)
                    .offset(x: -ExploreMetrics.heroSlideStepOffset)
                    .opacity(0.55)

                ChogumiCornerShape(radius: ChogumiRadius.xl)
                    .fill(ChogumiColors.skeletonFill)
                    .frame(width: ExploreMetrics.heroPosterWidth * 0.82, height: ExploreMetrics.heroPosterHeight * 0.82)
                    .offset(x: ExploreMetrics.heroSlideStepOffset)
                    .opacity(0.55)

                ChogumiCornerShape(radius: ChogumiRadius.xl)
                    .fill(ChogumiColors.skeletonFill)
                    .frame(width: ExploreMetrics.heroPosterWidth, height: ExploreMetrics.heroPosterHeight)
            }
            .frame(height: ExploreMetrics.heroStageHeight)
            .accessibilityHidden(true)

            ExploreHeroCaptionView(
                rankIndex: 0,
                totalCount: 0,
                title: "",
                year: nil,
                ratingScore: nil,
                isSkeleton: true
            )
        }
    }

    private var heroEmptyPlaceholder: some View {
        VStack(spacing: ChogumiSpacing.xs) {
            Image(systemName: type.symbolName)
                .font(ChogumiTypography.heroTitle)
                .foregroundStyle(ChogumiColors.inkTertiary)
            Text(verbatim: "探索\(type.displayName)")
                .font(ChogumiTypography.pageTitle)
                .foregroundStyle(ChogumiColors.inkPrimary)
        }
        .frame(height: ExploreMetrics.heroStageHeight)
    }
}

// MARK: - 顶部单排玻璃控制台（紧接影院头图下方，替代多块大磁贴）

/// 探索页单排融合玻璃控制台：动画呈 4 格（放送 / N 月新番 / 排行 / 筛选），其余类型呈 3 格（本月新作 / 排行 / 筛选）。
struct ExploreConsoleStripView: View {
    let entries: [ExploreEntry]
    let onTapEntry: @MainActor (ExploreEntry) -> Void

    var body: some View {
        if !entries.isEmpty {
            let shape = ChogumiCornerShape(radius: ChogumiRadius.xl)
            HStack(spacing: 0) {
                ForEach(Array(entries.enumerated()), id: \.offset) { index, entry in
                    Button {
                        onTapEntry(entry)
                    } label: {
                        HStack(spacing: ChogumiSpacing.xxs) {
                            Image(systemName: ExplorePresentation.entrySymbolName(for: entry.title))
                                .font(ChogumiTypography.actionCompact)
                                .foregroundStyle(ChogumiColors.accent)
                                .accessibilityHidden(true)

                            Text(verbatim: ExplorePresentation.entryCompactLabel(for: entry.title))
                                .font(ChogumiTypography.actionSecondary)
                                .fontWeight(.medium)
                                .foregroundStyle(ChogumiColors.inkPrimary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.84)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: ExploreMetrics.consoleStripHeight)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: entry.title.displayTitle))

                    if index < entries.count - 1 {
                        Rectangle()
                            .fill(ChogumiColors.strokeSubtle)
                            .frame(
                                width: ChogumiControlMetrics.strokeHairlineWidth,
                                height: ExploreMetrics.consoleDividerHeight
                            )
                            .accessibilityHidden(true)
                    }
                }
            }
            .background {
                shape
                    .fill(.regularMaterial)
                    .overlay {
                        shape.strokeBorder(
                            ChogumiColors.strokeSubtle,
                            lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                        )
                    }
            }
            .padding(.horizontal, ChogumiSpacing.md)
        }
    }
}

#if DEBUG
#Preview("Explore Hero - Vertical Stability") {
    VStack(spacing: ChogumiSpacing.lg) {
        ExploreHeroCaptionView(
            rankIndex: 6,
            totalCount: 8,
            title: "某暗部的少女共栖",
            year: 2026,
            ratingScore: 7.0
        )
        .background(ChogumiColors.surface, in: ChogumiCornerShape(radius: ChogumiRadius.lg))

        ExploreHeroCaptionView(
            rankIndex: 7,
            totalCount: 8,
            title: "乱世千金倪亚利斯顿转生为弑神武斗派的华丽无双录",
            year: nil,
            ratingScore: 6.8
        )
        .background(ChogumiColors.surface, in: ChogumiCornerShape(radius: ChogumiRadius.lg))

        ExploreHeroCaptionView(
            rankIndex: 0,
            totalCount: 0,
            title: "",
            year: nil,
            ratingScore: nil,
            isSkeleton: true
        )
        .background(ChogumiColors.surface, in: ChogumiCornerShape(radius: ChogumiRadius.lg))
    }
    .padding(ChogumiSpacing.md)
    .chogumiCanvasBackground()
}
#endif
