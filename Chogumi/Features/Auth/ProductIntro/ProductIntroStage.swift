import ChogumiModel
import ChogumiUI
import SwiftUI

/// 首次打开产品介绍舞台：承载 6 页视觉演出、唯一主角封面、两行标语、底部分段进度以及 1:1 跟手滑动与按住暂停手势。
struct ProductIntroStage: View {
    let model: ProductIntroModel
    let coverRawURLs: [String]
    let coverQuality: CoverQuality
    let wordmarkCenterY: CGFloat
    let bottomReservedHeight: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @Environment(\.colorScheme) private var colorScheme

    private let wallEngine = CoverWallLayoutEngine(
        columnCount: 3,
        columnSpacing: ChogumiSpacing.sm,
        tileSpacing: ChogumiSpacing.sm,
        tileAspectRatio: 1.42,
        tiltDegrees: -8
    )

    private var stageTopOffset: CGFloat {
        0
    }

    private var copyReserveHeight: CGFloat {
        118
    }

    private func stageHeight(for viewportSize: CGSize) -> CGFloat {
        max(
            260,
            viewportSize.height - bottomReservedHeight - copyReserveHeight - ChogumiSpacing.lg
        )
    }

    private func coordinateSpace(for viewportSize: CGSize) -> ProductIntroStageCoordinateSpace {
        ProductIntroStageCoordinateSpace(
            stageSize: CGSize(
                width: max(1, viewportSize.width),
                height: stageHeight(for: viewportSize)
            )
        )
    }

    private var heroRawURL: String? {
        coverRawURLs.first
    }

    var body: some View {
        GeometryReader { proxy in
            let viewportSize = proxy.size
            let space = coordinateSpace(for: viewportSize)

            TimelineView(.animation(paused: !model.needsContinuousClock)) { context in
                let now = context.date
                let pageElapsed = model.livePageElapsed(at: now)
                let landingElapsed = model.liveLandingElapsed(at: now)
                let dragX = model.dragTranslationX
                let dragOpacity = max(0, 1.0 - Double(abs(dragX) / ProductIntroPolicy.swipeOpacityFadeDistance))

                let currentPage = model.currentPageIndex
                let heroKeyframe = model.liveHeroKeyframe(at: now)
                let heroOpacity = model.liveHeroOpacity(at: now)
                let isPage0 = currentPage == 0
                let genesisReveal = ProductIntroGenesis.heroRevealState(
                    elapsed: isPage0 ? pageElapsed : 10,
                    isPlayingGenesis: isPage0 && model.shouldPlayGenesis,
                    reducedMotion: reduceMotion
                )

                ZStack(alignment: .topLeading) {
                    // 离场页平滑动效
                    if let outgoing = model.outgoingPage, let outStart = model.outgoingStartedAt {
                        let outLocal = max(0, now.timeIntervalSince(outStart))
                        let outT = min(max(outLocal / ProductIntroMotion.sceneExitDuration, 0), 1)
                        let outEase = ProductIntroMotion.enterEase(outT)
                        let isStarBurst = model.isLanding && outgoing == 5

                        sceneView(
                            page: outgoing,
                            elapsed: model.outgoingFrozenElapsed,
                            space: space,
                            starBurstProgress: isStarBurst ? min(max(landingElapsed / 1.0, 0), 1) : 0
                        )
                        .offset(x: isStarBurst ? 0 : CGFloat(-model.outgoingDirection) * 40 * CGFloat(outEase))
                        .opacity(max(0, 1.0 - outEase))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }

                    // 当前在场页
                    if let page = currentPage {
                        sceneView(
                            page: page,
                            elapsed: pageElapsed,
                            space: space,
                            starBurstProgress: 0
                        )
                        .offset(x: dragX * 0.7)
                        .opacity(dragOpacity)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    } else if model.isLanding, model.landingFromPage == 5, model.outgoingPage == nil {
                        let burstT = min(max(landingElapsed / 1.0, 0), 1)
                        if burstT < 1 {
                            sceneView(page: 5, elapsed: 10, space: space, starBurstProgress: burstT)
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                    }

                    // 00 开场字标与 i 上飞点（不绑硬件形状）
                    if isPage0, model.shouldPlayGenesis, !reduceMotion {
                        ProductIntroWordmarkDot(
                            elapsed: pageElapsed,
                            wordmarkSize: wordmarkBaseScaledSize,
                            wordmarkCenterY: wordmarkCenterY,
                            containerSize: viewportSize,
                            stageCoordinateSpace: space,
                            stageTopOffset: stageTopOffset
                        )
                    }

                    // 贯穿全程的唯一主角封面
                    ProductIntroHero(
                        rawURL: heroRawURL,
                        coverQuality: coverQuality,
                        placeholderColor: wallEngine.placeholderColor(column: 0, row: 0),
                        ambientPalette: model.heroAmbientPalette,
                        keyframe: heroKeyframe,
                        stageCoordinateSpace: space,
                        stageTopOffset: stageTopOffset,
                        horizontalDragOffset: model.isInIntro ? dragX * 0.5 : 0,
                        opacity: heroOpacity,
                        isPage0: isPage0,
                        genesisReveal: genesisReveal
                    ) { palette in
                        model.updateHeroPalette(palette)
                    }

                    // 03 榜单策展卡浮雕位次 1 / 2 / 3（置于主角封面之上，避免被领头格遮挡）
                    if currentPage == 3 {
                        exploreRankNumbersLayer(space: space, template: model.currentExploreTemplate)
                            .offset(x: dragX * 0.7)
                            .opacity(dragOpacity)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }

                    // 文案与底部分段进度条
                    VStack(alignment: .leading, spacing: 0) {
                        Spacer(minLength: 0)

                        if let page = currentPage {
                            headlineBlock(
                                page: page,
                                elapsed: pageElapsed,
                                isPlayingGenesis: page == 0 && model.shouldPlayGenesis
                            )
                            .offset(x: dragX)
                            .opacity(dragOpacity)
                            .padding(.horizontal, ChogumiSpacing.xl + ChogumiSpacing.xxs)
                            .padding(.bottom, ChogumiSpacing.lg)
                        }

                        segmentedProgressBar(at: now)
                            .frame(maxWidth: .infinity)
                            .padding(.bottom, bottomReservedHeight + ChogumiSpacing.sm)
                            .opacity(model.isInIntro && model.isChromeRevealed ? 1 : 0)
                            .animation(
                                ProductIntroMotion.enterAnimation(reducedMotion: reduceMotion),
                                value: model.isChromeRevealed
                            )
                            .animation(
                                ProductIntroMotion.exitAnimation(reducedMotion: reduceMotion),
                                value: model.isInIntro
                            )
                    }
                    .frame(width: viewportSize.width, height: viewportSize.height)
                }
            }
            .frame(width: viewportSize.width, height: viewportSize.height)
        }
        .contentShape(Rectangle())
        .gesture(stageInteractionGesture)
        .sensoryFeedback(.selection, trigger: model.keycapLitCount)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityPageDescription)
        .accessibilityAction(named: Text(verbatim: ProductIntroCopy.nextPageAccessibilityAction)) {
            model.advanceNext()
        }
        .accessibilityAction(named: Text(verbatim: ProductIntroCopy.skipTitle)) {
            model.skipToLanding()
        }
        .accessibilityHidden(!model.isInIntro)
    }

    @ScaledMetric(relativeTo: .largeTitle) private var wordmarkBaseScaledSize: CGFloat = 44

    private var accessibilityPageDescription: Text {
        guard let page = model.currentPageIndex else {
            return Text(verbatim: ProductIntroCopy.wordmarkFull)
        }
        return Text(verbatim: ProductIntroCopy.headline(forPage: page).spokenText)
    }

    // MARK: - 按住暂停 + 1:1 水平滑动手势

    private var stageInteractionGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                guard model.isInIntro else { return }
                let dx = value.translation.width
                let dy = value.translation.height
                if abs(dx) > 6, abs(dx) >= abs(dy) {
                    model.handleDragChanged(rawTranslationX: dx)
                } else if !model.stateMachine.isDragging {
                    model.setHoldPaused(true)
                }
            }
            .onEnded { value in
                guard model.isInIntro else { return }
                if model.stateMachine.isDragging {
                    let predictedDelta = value.predictedEndTranslation.width - value.translation.width
                    let approxVelocity = predictedDelta * 4.5
                    model.handleDragEnded(
                        rawTranslationX: value.translation.width,
                        velocityX: approxVelocity
                    )
                } else {
                    model.setHoldPaused(false)
                }
            }
    }

    // MARK: - 文案逐行遮罩升起

    private func headlineBlock(
        page: Int,
        elapsed: TimeInterval,
        isPlayingGenesis: Bool
    ) -> some View {
        let copy = ProductIntroCopy.headline(forPage: page)
        let baseDelay = isPlayingGenesis
            ? ProductIntroMotion.copyOpeningDelay
            : ProductIntroMotion.copyDefaultDelay

        return VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
            risingHeadlineLine(
                text: copy.line1,
                elapsed: elapsed,
                delay: baseDelay
            )
            risingHeadlineLine(
                text: copy.line2,
                elapsed: elapsed,
                delay: baseDelay + ProductIntroMotion.copyLine2Delay
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func risingHeadlineLine(
        text: String,
        elapsed: TimeInterval,
        delay: TimeInterval
    ) -> some View {
        let progress: Double = if reduceMotion {
            1.0
        } else {
            ProductIntroMotion.enterEase(
                min(max((elapsed - delay) / ProductIntroMotion.copyRiseDuration, 0), 1)
            )
        }

        return Text(verbatim: text)
            .font(.system(.title, design: .default, weight: .semibold))
            .tracking(-0.5)
            .foregroundStyle(ChogumiColors.inkPrimary)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .offset(y: CGFloat(1.0 - progress) * 42)
            .opacity(reduceMotion ? 1.0 : (progress > 0.01 ? 1.0 : 0.0))
            .clipped()
    }

    // MARK: - 6 段式进度指示条

    private func segmentedProgressBar(at date: Date) -> some View {
        HStack(spacing: 5) {
            ForEach(0..<ProductIntroPolicy.pageCount, id: \.self) { index in
                let fill = model.segmentFillFraction(for: index, at: date)
                ChogumiHorizontalProportionBar(
                    fraction: fill,
                    trackColor: ChogumiColors.inkPrimary.opacity(0.14),
                    fillColor: ChogumiColors.inkPrimary,
                    trackHeight: 3,
                    containerHeight: 3
                )
            }
        }
        .frame(width: 156, height: 3)
        .accessibilityHidden(true)
    }

    // MARK: - 6 页舞台分派

    @ViewBuilder
    private func sceneView(
        page: Int,
        elapsed: TimeInterval,
        space: ProductIntroStageCoordinateSpace,
        starBurstProgress: Double
    ) -> some View {
        switch page {
        case 0:
            Color.clear
                .frame(width: space.stageSize.width, height: space.stageSize.height)
        case 1:
            keycapsScene(elapsed: elapsed, space: space)
        case 2:
            weekSkylineScene(elapsed: elapsed, space: space)
        case 3:
            exploreTemplatesScene(elapsed: elapsed, space: space)
        case 4:
            orbitEpisodeScene(elapsed: elapsed, space: space)
        default:
            phyllotaxisScene(elapsed: elapsed, space: space, burstProgress: starBurstProgress)
        }
    }

    // MARK: 01 键帽（复用 EpisodeKeycapSurface）

    private func keycapsScene(
        elapsed: TimeInterval,
        space: ProductIntroStageCoordinateSpace
    ) -> some View {
        let gridOrigin = space.point(x: 180, y: 212)
        let gridWidth = space.length(236)
        let gap = space.length(10)
        let keyWidth = (gridWidth - gap * 2) / 3
        let keyHeight = space.length(56)
        let keyRadius = space.length(14)

        return ZStack(alignment: .topLeading) {
            ForEach(0..<ProductIntroKeycaps.keyCount, id: \.self) { index in
                let col = index % ProductIntroKeycaps.columns
                let row = index / ProductIntroKeycaps.columns
                let state = ProductIntroKeycaps.state(
                    forIndex: index,
                    elapsed: elapsed,
                    reducedMotion: reduceMotion
                )
                let keyX = gridOrigin.x + CGFloat(col) * (keyWidth + gap)
                let keyY = gridOrigin.y + CGFloat(row) * (keyHeight + gap)
                let palette = EpisodeTileVisualPalette.resolve(for: state.category, colorScheme: colorScheme)
                let label = index < 9 ? "0\(index + 1)" : "\(index + 1)"

                ZStack(alignment: .bottomLeading) {
                    if let ripple = state.rippleProgress {
                        ChogumiCornerShape(radius: keyRadius)
                            .strokeBorder(
                                ChogumiColors.accent.opacity(max(0, 0.50 * (1.0 - ripple))),
                                lineWidth: 2
                            )
                            .padding(-CGFloat(ripple) * space.length(12))
                    }

                    EpisodeKeycapSurface(
                        category: state.category,
                        cornerRadius: keyRadius
                    )

                    Text(verbatim: label)
                        .font(ChogumiTypography.numericBadge)
                        .foregroundStyle(palette.codeColor)
                        .padding(.leading, space.length(10))
                        .padding(.bottom, space.length(8))
                }
                .frame(width: keyWidth, height: keyHeight)
                .offset(
                    x: keyX,
                    y: keyY + (state.isPressed ? space.length(3) : 0) + space.length(state.appearOffsetY)
                )
                .opacity(state.appearOpacity)
            }
        }
        .frame(width: space.stageSize.width, height: space.stageSize.height, alignment: .topLeading)
    }

    // MARK: 02 一周天际线（复用 SubjectPoster）

    private func weekSkylineScene(
        elapsed: TimeInterval,
        space: ProductIntroStageCoordinateSpace
    ) -> some View {
        let baseDrawT = reduceMotion ? 1.0 : ProductIntroMotion.enterEase(min(max((elapsed - 0.10) / 1.0, 0), 1))
        let labelT = reduceMotion ? 1.0 : ProductIntroMotion.enterEase(min(max((elapsed - 0.50) / 0.60, 0), 1))
        let baseLineOrigin = space.point(x: ProductIntroWeekSkyline.stageLeadingX, y: ProductIntroPolicy.referenceStageHeight - 70)
        let baseLineWidth = space.length(392)
        let tileW = space.length(ProductIntroWeekSkyline.posterWidth)
        let tileH = space.length(ProductIntroWeekSkyline.posterHeight)
        let tileRadius = space.length(ChogumiRadius.sm)
        let colW = space.length(ProductIntroWeekSkyline.columnWidth)
        let todayCol = model.todayColumnIndex

        return ZStack(alignment: .topLeading) {
            Rectangle()
                .fill(ChogumiColors.strokeStrong)
                .frame(width: baseLineWidth * CGFloat(baseDrawT), height: 1)
                .offset(x: baseLineOrigin.x, y: baseLineOrigin.y)

            ForEach(0..<ProductIntroWeekSkyline.columnCounts.count, id: \.self) { col in
                let count = ProductIntroWeekSkyline.columnCounts[col]
                let colCenterX = space.point(x: ProductIntroWeekSkyline.columnCenterX(col), y: 0).x

                ForEach(0..<count, id: \.self) { row in
                    let isHeroSlot = (col == todayCol && row == count - 1)
                    if !isHeroSlot {
                        let delay = ProductIntroWeekSkyline.tileAppearDelay(column: col, rowFromBottom: row)
                        let riseT = reduceMotion
                            ? 1.0
                            : ProductIntroMotion.enterEase(min(max((elapsed - delay) / 0.90, 0), 1))
                        let centerY = space.point(x: 0, y: ProductIntroWeekSkyline.posterCenterY(rowFromBottom: row)).y
                        let flatIndex = col * 5 + row
                        let coverURL = coverURLAt(index: (flatIndex * 5) % max(1, coverRawURLs.count))

                        EquatableIntroPosterTile(
                            rawURL: coverURL,
                            quality: coverQuality,
                            cornerRadius: tileRadius,
                            showsBorder: true,
                            maxPixelSize: 160,
                            size: CGSize(width: tileW, height: tileH),
                            placeholderColumn: col,
                            placeholderRow: row,
                            engine: wallEngine
                        )
                        .equatable()
                        .shadow(color: Color.black.opacity(0.12), radius: 7, x: 0, y: 4)
                        .position(x: colCenterX, y: centerY + space.length(40) * CGFloat(1.0 - riseT))
                        .opacity(riseT)
                    }
                }

                let isToday = col == todayCol
                let labelPos = space.point(
                    x: ProductIntroWeekSkyline.columnCenterX(col),
                    y: ProductIntroPolicy.referenceStageHeight - 40
                )
                VStack(spacing: ChogumiSpacing.xxs) {
                    Text(verbatim: isToday ? ProductIntroCopy.todayLabel : ProductIntroCopy.weekdayLabels[col])
                        .font(ChogumiTypography.badge.weight(.semibold))
                        .foregroundStyle(isToday ? ChogumiColors.accent : ChogumiColors.inkTertiary)
                    if isToday {
                        Circle()
                            .fill(ChogumiColors.accent)
                            .frame(width: 4, height: 4)
                    }
                }
                .frame(width: colW)
                .position(x: labelPos.x, y: labelPos.y + space.length(12) * CGFloat(1.0 - labelT))
                .opacity(labelT)
            }
        }
        .frame(width: space.stageSize.width, height: space.stageSize.height, alignment: .topLeading)
    }

    // MARK: 03 探索：6 种真实模块模板变形

    private func exploreTemplatesScene(
        elapsed: TimeInterval,
        space: ProductIntroStageCoordinateSpace
    ) -> some View {
        let template = reduceMotion ? .cascadeWide : model.currentExploreTemplate
        let activeCards = ProductIntroExploreTemplates.activeCardIDs(for: template)
        let headerT = reduceMotion ? 1.0 : ProductIntroMotion.enterEase(min(max((elapsed - 0.20) / 0.60, 0), 1))
        let headerPos = space.point(x: ProductIntroExploreTemplates.originX, y: ProductIntroExploreTemplates.headerTopY)
        let headerWidth = space.length(392)
        let morphAnim = ProductIntroMotion.enterAnimation(
            duration: ProductIntroMotion.exploreTemplateMorphDuration,
            reducedMotion: reduceMotion
        )

        return ZStack(alignment: .topLeading) {
            // 模块标题栏（对齐 ExploreShelfHeaderView 版式）
            HStack(alignment: .firstTextBaseline, spacing: ChogumiSpacing.xs) {
                Text(verbatim: ProductIntroCopy.exploreModuleTitle)
                    .font(ChogumiTypography.sectionTitle)
                    .foregroundStyle(ChogumiColors.inkPrimary)

                Text(verbatim: template.displayName)
                    .id(template.rawValue)
                    .font(ChogumiTypography.meta)
                    .foregroundStyle(ChogumiColors.inkSecondary)
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .asymmetric(
                                insertion: .move(edge: .bottom).combined(with: .opacity),
                                removal: .move(edge: .top).combined(with: .opacity)
                            )
                    )

                Spacer(minLength: ChogumiSpacing.xs)

                HStack(spacing: ChogumiSpacing.xxs) {
                    Text(verbatim: ProductIntroCopy.exploreAllTitle)
                        .font(ChogumiTypography.actionSecondary)
                        .foregroundStyle(ChogumiColors.inkSecondary)
                    Image(systemName: "chevron.right")
                        .font(ChogumiTypography.actionCompact)
                        .foregroundStyle(ChogumiColors.inkSecondary)
                        .accessibilityHidden(true)
                }
            }
            .frame(width: headerWidth)
            .offset(x: headerPos.x, y: headerPos.y + space.length(12) * CGFloat(1.0 - headerT))
            .opacity(headerT)
            .animation(morphAnim, value: template)

            // 浅彩衬底卡（斜瀑宽卡 / 叠层方卡 / 榜单策展卡）
            ForEach(ProductIntroExploreTemplates.backingCards, id: \.id) { card in
                let isActive = activeCards.contains(card.id)
                let cardCenter = space.point(x: card.x + card.width * 0.5, y: card.y + card.height * 0.5)
                let cardSize = space.size(width: card.width, height: card.height)
                let cardShape = ChogumiCornerShape(radius: space.length(ChogumiRadius.xxl))

                ZStack(alignment: .topLeading) {
                    cardShape
                        .fill(ChogumiExploreColors.mediaCardTintGradient(at: card.tintSlot))
                        .overlay {
                            cardShape.strokeBorder(
                                ChogumiColors.strokeSubtle,
                                lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                            )
                        }

                    if let label = card.label {
                        Text(verbatim: label)
                            .font(ChogumiTypography.pageTitle.weight(.bold))
                            .foregroundStyle(ChogumiColors.inkPrimary)
                            .padding(.leading, space.length(ChogumiSpacing.lg))
                            .padding(.top, space.length(ChogumiSpacing.lg))
                    }

                    if let laurelTitle = card.laurelTitle {
                        HStack(spacing: ChogumiSpacing.xs) {
                            Image(systemName: "laurel.leading")
                                .font(ChogumiTypography.body)
                                .foregroundStyle(ChogumiColors.inkSecondary)
                            Text(verbatim: laurelTitle)
                                .font(ChogumiTypography.actionSecondary.weight(.bold))
                                .foregroundStyle(ChogumiColors.inkPrimary)
                            Image(systemName: "laurel.trailing")
                                .font(ChogumiTypography.body)
                                .foregroundStyle(ChogumiColors.inkSecondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, space.length(18))
                    }
                }
                .frame(width: cardSize.width, height: cardSize.height)
                .scaleEffect(isActive ? 1.0 : 0.96)
                .opacity(isActive ? 1.0 : 0.0)
                .position(cardCenter)
                .animation(morphAnim, value: template)
            }

            // 12 张封面变形（slot 0 为主角领头格，由 ProductIntroHero 连续渲染）
            ForEach(1..<ProductIntroExploreTemplates.itemCount, id: \.self) { slot in
                let layout = ProductIntroExploreTemplates.itemLayout(slot: slot, in: template)
                let center = space.point(x: layout.centerX, y: layout.centerY)
                let size = space.size(width: layout.width, height: layout.height)
                let coverIdx = ProductIntroExploreTemplates.coverIndex(forSlot: slot, coverCount: coverRawURLs.count)
                let rawURL = coverIdx.map { coverRawURLs[$0] }

                EquatableIntroPosterTile(
                    rawURL: rawURL,
                    quality: coverQuality,
                    cornerRadius: space.length(layout.cornerRadius),
                    showsBorder: true,
                    maxPixelSize: 280,
                    size: size,
                    placeholderColumn: slot % 3,
                    placeholderRow: slot / 3,
                    engine: wallEngine
                )
                .equatable()
                .shadow(color: Color.black.opacity(0.14), radius: 9, x: 0, y: 6)
                .rotationEffect(.degrees(layout.rotationDegrees))
                .position(center)
                .opacity(layout.opacity)
                .zIndex(layout.zIndex)
                .animation(morphAnim, value: template)
            }
        }
        .frame(width: space.stageSize.width, height: space.stageSize.height, alignment: .topLeading)
    }

    private func exploreRankNumbersLayer(
        space: ProductIntroStageCoordinateSpace,
        template: ProductIntroExploreTemplates.Template
    ) -> some View {
        let isVisible = template.showsRanks
        let morphAnim = ProductIntroMotion.enterAnimation(
            duration: ProductIntroMotion.exploreTemplateMorphDuration,
            reducedMotion: reduceMotion
        )
        return ZStack(alignment: .topLeading) {
            ForEach(0..<3, id: \.self) { index in
                let layout = ProductIntroExploreTemplates.itemLayout(slot: index, in: .rankingCard)
                let pos = space.point(x: layout.x + 8, y: layout.y + 6)
                Text(verbatim: "\(index + 1)")
                    .font(.system(size: space.length(44), weight: .heavy, design: .default).italic())
                    .foregroundStyle(Color.white)
                    .shadow(color: ChogumiExploreColors.embossedRankShadow, radius: 9, x: 0, y: 2)
                    .offset(x: pos.x, y: pos.y + (isVisible ? 0 : 6))
                    .opacity(isVisible ? 1 : 0)
            }
        }
        .frame(width: space.stageSize.width, height: space.stageSize.height, alignment: .topLeading)
        .animation(morphAnim, value: isVisible)
    }

    // MARK: 04 同一集（复用 ChogumiPortraitCrestPalette 与 CommentSmileyGraphicView）

    private func orbitEpisodeScene(
        elapsed: TimeInterval,
        space: ProductIntroStageCoordinateSpace
    ) -> some View {
        let center = space.point(x: ProductIntroOrbit.center.x, y: ProductIntroOrbit.center.y)
        let innerAngle = reduceMotion ? 0 : (elapsed / ProductIntroOrbit.innerRingPeriodSeconds) * 360.0
        let outerAngle = reduceMotion ? 0 : -(elapsed / ProductIntroOrbit.outerRingPeriodSeconds) * 360.0
        let epT = reduceMotion ? 1.0 : ProductIntroMotion.enterEase(min(max((elapsed - 0.70) / 0.60, 0), 1))
        let epPos = space.point(x: ProductIntroOrbit.center.x, y: ProductIntroOrbit.episodeBadgeY)
        let particles = ProductIntroOrbit.activeSmileyParticles(atElapsed: elapsed, reducedMotion: reduceMotion)

        return ZStack(alignment: .topLeading) {
            // 内外两圈抽象渐变头像
            orbitRing(orbs: ProductIntroOrbit.innerOrbs, elapsed: elapsed, space: space)
                .rotationEffect(.degrees(innerAngle))
                .position(center)

            orbitRing(orbs: ProductIntroOrbit.outerOrbs, elapsed: elapsed, space: space)
                .rotationEffect(.degrees(outerAngle))
                .position(center)

            // EP 07 标签
            Text(verbatim: ProductIntroCopy.episodeBadgeText)
                .font(ChogumiTypography.numericBadge)
                .foregroundStyle(ChogumiColors.accent)
                .padding(.horizontal, ChogumiSpacing.xs + 2)
                .padding(.vertical, ChogumiSpacing.xxs)
                .background(
                    ChogumiColors.accentSoft,
                    in: ChogumiCornerShape(radius: ChogumiRadius.sm + 2)
                )
                .position(x: epPos.x, y: epPos.y + space.length(12) * CGFloat(1.0 - epT))
                .opacity(epT)

            // 玻璃短评气泡
            ForEach(ProductIntroOrbit.commentBubbles, id: \.index) { bubble in
                let isShowing: Bool = if reduceMotion {
                    true
                } else {
                    elapsed >= bubble.appearTime && elapsed < bubble.appearTime + bubble.visibleDuration
                }
                let bubblePos = space.point(x: bubble.x, y: bubble.y)
                Text(verbatim: bubble.text)
                    .font(ChogumiTypography.meta.weight(.medium))
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .padding(.horizontal, ChogumiSpacing.sm)
                    .padding(.vertical, ChogumiSpacing.xs)
                    .glassEffect(
                        .regular,
                        in: UnevenRoundedRectangle(
                            topLeadingRadius: ChogumiRadius.lg,
                            bottomLeadingRadius: ChogumiRadius.xs,
                            bottomTrailingRadius: ChogumiRadius.lg,
                            topTrailingRadius: ChogumiRadius.lg,
                            style: .continuous
                        )
                    )
                    .scaleEffect(isShowing ? 1.0 : 0.90, anchor: .bottomLeading)
                    .offset(x: bubblePos.x, y: bubblePos.y + (isShowing ? 0 : 6))
                    .opacity(isShowing ? 1 : 0)
                    .animation(
                        ProductIntroMotion.badgePopAnimation(reducedMotion: reduceMotion),
                        value: isShowing
                    )
            }

            // 飘散 bgm 贴贴表情（唯一复用 CommentSmileyGraphicView）
            ForEach(particles, id: \.id) { particle in
                let startPos = space.point(x: particle.startX, y: particle.startY)
                let dx = space.length(particle.driftX) * CGFloat(particle.progress)
                let dy = -space.length(110) * CGFloat(particle.progress)
                CommentSmileyGraphicView(
                    reactionValue: particle.reactionValue,
                    size: space.length(24)
                )
                .scaleEffect(particle.scale)
                .opacity(particle.opacity)
                .position(x: startPos.x + dx, y: startPos.y + dy)
            }
        }
        .frame(width: space.stageSize.width, height: space.stageSize.height, alignment: .topLeading)
    }

    private func orbitRing(
        orbs: [ProductIntroOrbit.OrbSpec],
        elapsed: TimeInterval,
        space: ProductIntroStageCoordinateSpace
    ) -> some View {
        ZStack {
            ForEach(orbs, id: \.id) { orb in
                let popT = reduceMotion
                    ? 1.0
                    : ProductIntroMotion.badgePopEase(min(max((elapsed - orb.appearDelay) / 0.60, 0), 1))
                let pair = ChogumiPortraitCrestPalette.tonePair(seed: orb.seed)
                let size = space.length(orb.diameter)

                Circle()
                    .fill(
                        LinearGradient(
                            colors: [pair.secondary.color, pair.primary.color],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: size, height: size)
                    .shadow(color: Color.black.opacity(0.12), radius: 5, x: 0, y: 3)
                    .scaleEffect(reduceMotion ? 1.0 : CGFloat(0.5 + 0.5 * popT))
                    .opacity(reduceMotion ? 1.0 : min(1.0, max(0.0, popT)))
                    .offset(x: space.length(orb.x), y: space.length(orb.y))
            }
        }
        .frame(width: 1, height: 1)
    }

    // MARK: 05 叶序星图（93 张降采样小图）

    private func phyllotaxisScene(
        elapsed: TimeInterval,
        space: ProductIntroStageCoordinateSpace,
        burstProgress: Double
    ) -> some View {
        let center = space.point(x: ProductIntroPhyllotaxis.center.x, y: ProductIntroPhyllotaxis.center.y)
        let angle = reduceMotion ? 0 : (elapsed / ProductIntroPhyllotaxis.rotationPeriodSeconds) * 360.0
        let burstEase = ProductIntroMotion.enterEase(burstProgress)
        let burstFade = burstProgress > 0 ? max(0, 1.0 - min(1.0, burstProgress / 0.70)) : 1.0

        return ZStack {
            ForEach(ProductIntroPhyllotaxis.seeds, id: \.index) { seed in
                let popT = reduceMotion
                    ? 1.0
                    : ProductIntroMotion.badgePopEase(min(max((elapsed - seed.appearDelay) / 0.60, 0), 1))
                let w = space.length(seed.width)
                let h = space.length(seed.height)
                let baseX = space.length(seed.x)
                let baseY = space.length(seed.y)
                let offsetX = baseX + (space.length(seed.burstX) - baseX) * CGFloat(burstEase)
                let offsetY = baseY + (space.length(seed.burstY) - baseY) * CGFloat(burstEase)
                let scale = burstProgress > 0
                    ? CGFloat(1.0 + (ProductIntroPhyllotaxis.burstScale - 1.0) * burstEase)
                    : CGFloat(reduceMotion ? 1.0 : (0.5 + 0.5 * popT))
                let coverIdx = ProductIntroPhyllotaxis.coverIndex(forSeedIndex: seed.index, coverCount: coverRawURLs.count)

                EquatableIntroPosterTile(
                    rawURL: coverIdx.map { coverRawURLs[$0] },
                    quality: .auto,
                    cornerRadius: space.length(ProductIntroPhyllotaxis.seedCornerRadius),
                    showsBorder: false,
                    maxPixelSize: 120,
                    size: CGSize(width: w, height: h),
                    placeholderColumn: seed.index % 3,
                    placeholderRow: seed.index / 3,
                    engine: wallEngine
                )
                .equatable()
                .shadow(color: Color.black.opacity(0.12), radius: 4, x: 0, y: 2)
                .scaleEffect(scale)
                .opacity((reduceMotion ? 1.0 : min(1.0, max(0.0, popT))) * burstFade)
                .offset(x: offsetX, y: offsetY)
            }
        }
        .frame(width: 1, height: 1)
        .rotationEffect(.degrees(angle))
        .position(center)
        .frame(width: space.stageSize.width, height: space.stageSize.height, alignment: .topLeading)
    }

    private func coverURLAt(index: Int) -> String? {
        guard coverRawURLs.indices.contains(index) else { return nil }
        return coverRawURLs[index]
    }
}

/// 静态封面子视图包装：经 `Equatable` 截断 120Hz `TimelineView` 对叶序星图与天际线中上百个 `SubjectPoster` 的重复 diff，
/// 每帧仅更新外层平移、缩放与透明度变换。
private struct EquatableIntroPosterTile: View, Equatable {
    let rawURL: String?
    let quality: CoverQuality
    let cornerRadius: CGFloat
    let showsBorder: Bool
    let maxPixelSize: Int
    let size: CGSize
    let placeholderColumn: Int
    let placeholderRow: Int
    let engine: CoverWallLayoutEngine

    var body: some View {
        SubjectPoster(
            rawURL: rawURL,
            quality: quality,
            cornerRadius: cornerRadius,
            showsBorder: showsBorder,
            maxPixelSize: maxPixelSize,
            placeholderColor: engine.placeholderColor(column: placeholderColumn, row: placeholderRow)
        )
        .frame(width: size.width, height: size.height)
    }
}
