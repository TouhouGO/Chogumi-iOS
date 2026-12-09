import ChogumiData
import ChogumiModel
import ChogumiNetwork
import ChogumiUI
import SwiftUI

// MARK: - 作品评分透视主页面（光学无框评分舞台 + 12 维度 26 画法模块化卡片）

struct SubjectStatsScreen: View {
    let subjectId: Int
    let container: AppContainer
    let navigation: SubjectNavigationActions

    @State private var model: SubjectStatsViewModel
    @State private var titleTuck = ChogumiScrollTuckModel()
    @State private var washScroll = ChogumiAmbientWashScrollModel()
    @State private var primaryEntranceProgress: Double
    @State private var isAddSheetPresented = false
    @State private var addSheetSourceID: ChogumiTransitionSourceID?
    @State private var editingModule: StatsModule?
    @State private var collectionEditTarget: CollectionEditTarget?
    @Namespace private var sheetTransitionNamespace

    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        subjectId: Int,
        container: AppContainer,
        navigation: SubjectNavigationActions = .noop
    ) {
        self.subjectId = subjectId
        self.container = container
        self.navigation = navigation
        let vm = SubjectStatsViewModel(subjectId: subjectId, container: container)
        self._model = State(initialValue: vm)
        self._primaryEntranceProgress = State(initialValue: vm.hasPlayedPrimaryEntrance ? 1.0 : 0.0)
    }

    #if DEBUG
    init(
        previewModel: SubjectStatsViewModel,
        container: AppContainer,
        navigation: SubjectNavigationActions = .noop
    ) {
        self.subjectId = previewModel.subjectId
        self.container = container
        self.navigation = navigation
        self._model = State(initialValue: previewModel)
        self._primaryEntranceProgress = State(initialValue: previewModel.hasPlayedPrimaryEntrance ? 1.0 : 0.0)
    }
    #endif

    private var addModuleSourceID: ChogumiTransitionSourceID {
        .sheetTrigger(surface: "subjectStats-\(subjectId)", id: "addModule")
    }

    private var arrangeSwitchAnimation: Animation? {
        ChogumiMotion.resolved(ChogumiMotion.stageCrossfade, reducedMotion: reduceMotion)
    }

    var body: some View {
        let resolvedFeatures = model.resolvedEffectiveFeatures
        let features = resolvedFeatures ?? container.resolvedFeatures
        let isArrangingStage = resolvedFeatures?.publicRatings == true && model.isArranging && model.subject != nil

        ZStack {
            if resolvedFeatures == nil {
                pendingLoadingStage()
            } else if !features.publicRatings {
                PageStateScrollStage(canvasColor: ChogumiColors.canvas) {
                    PageStatusView(
                        state: PageState<Never>.empty(
                            PageStateCopy(
                                title: "评分透视已隐藏",
                                message: "已开启隐藏公共评分，作品评分与人群统计透视暂不展示。",
                                wireframeStyle: .card
                            )
                        )
                    )
                }
            } else {
                contentBody(features: features)
                    .allowsHitTesting(!isArrangingStage)
                    .accessibilityHidden(isArrangingStage)

                if model.isArranging, let subject = model.subject {
                    SubjectStatsArrangeListView(
                        model: model,
                        subject: subject,
                        onEditModule: { module in
                            editingModule = module
                        }
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .chogumiCanvasBackground()
                    .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
                    .zIndex(1)
                }
            }
        }
        .animation(arrangeSwitchAnimation, value: isArrangingStage)
        .chogumiCanvasBackground()
        .navigationTitle(Text(verbatim: resolvedNavigationTitle))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text(verbatim: resolvedNavigationTitle)
                    .font(ChogumiTypography.navigationTitle)
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .lineLimit(1)
                    .chogumiScrollTuckTitle(
                        model: titleTuck,
                        forceVisible: model.isArranging || model.subject == nil || resolvedFeatures?.publicRatings != true
                    )
            }

            if let resolvedFeatures,
               resolvedFeatures.publicRatings,
               model.subject != nil,
               model.layoutLoad.valueOrNil != nil {
                if model.isArranging {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            addSheetSourceID = addModuleSourceID
                            isAddSheetPresented = true
                        } label: {
                            Image(systemName: "plus")
                                .foregroundStyle(ChogumiColors.inkPrimary)
                        }
                        .accessibilityLabel(Text(verbatim: "添加透视模块"))
                    }
                    .chogumiSheetZoomSource(id: addModuleSourceID, in: sheetTransitionNamespace)
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        withAnimation(arrangeSwitchAnimation) {
                            model.isArranging.toggle()
                        }
                    } label: {
                        Image(systemName: model.isArranging ? "checkmark" : "slider.horizontal.3")
                            .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                            .foregroundStyle(model.isArranging ? ChogumiColors.accent : ChogumiColors.inkPrimary)
                    }
                    .accessibilityLabel(Text(verbatim: model.isArranging ? "完成整理" : "整理透视模块"))
                }
            }
        }
        .overlay(alignment: .bottom) {
            if let hiddenModule = model.lastHiddenModule, let subject = model.subject {
                SubjectStatsUndoPill(
                    moduleTitle: PreferencesAndStatsDisplayText.moduleTitle(
                        for: hiddenModule,
                        subjectType: subject.type
                    ),
                    onUndo: { model.undoLastHide() },
                    onDismiss: { model.dismissUndo() }
                )
                .padding(.horizontal, SubjectStatsMetrics.horizontalMargin)
                .padding(.bottom, ChogumiSpacing.lg)
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(
            ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion),
            value: model.lastHiddenModule?.id
        )
        .collectionEditSheet(target: $collectionEditTarget, container: container)
        .sheet(
            isPresented: $isAddSheetPresented,
            onDismiss: {
                addSheetSourceID = nil
            }
        ) {
            if let subject = model.subject {
                StatsModuleAddSheet(
                    model: model,
                    subjectType: subject.type
                )
                .preferredColorScheme(container.preferredColorScheme)
                .tint(ChogumiColors.accent)
                .chogumiAnchoredSheetTransition(
                    sourceID: addSheetSourceID,
                    in: sheetTransitionNamespace
                )
            }
        }
        .sheet(item: $editingModule) { module in
            if let subject = model.subject, let stats = model.computedStats {
                StatsModuleEditorSheet(
                    module: module,
                    subject: subject,
                    stats: stats,
                    series: model.seriesLoad.valueOrNil,
                    recs: model.recsLoad.valueOrNil ?? [],
                    hasPreviewData: model.dependencyState(for: module.data) == .ready
                        && model.availableData.contains(module.data),
                    coverQuality: container.preferences?.coverQuality ?? .default,
                    features: features,
                    marks: model.collectionMarks,
                    markOrigin: model.markOrigin,
                    container: container,
                    onSave: { newName, newDrawing in
                        await model.saveModuleEdit(moduleId: module.id, name: newName, drawing: newDrawing)
                    },
                    onRemove: {
                        await model.hideModule(module)
                    }
                )
                .preferredColorScheme(container.preferredColorScheme)
                .tint(ChogumiColors.accent)
            }
        }
        .onChange(of: subjectId) { _, _ in
            titleTuck.update(progress: 0)
            washScroll.update(
                scrollOffsetY: 0,
                maxTrackedOffset: SubjectStatsMetrics.ambientWashFadeDistance
            )
            primaryEntranceProgress = model.hasPlayedPrimaryEntrance ? 1.0 : 0.0
        }
        .onChange(of: container.sessionState) { _, _ in
            model.handleSessionChange()
        }
        .task(id: subjectId) {
            model.startIfNeeded()
        }
    }

    private var resolvedNavigationTitle: String {
        if model.isArranging {
            return "整理透视模块"
        }
        return ChogumiNavigationTitlePolicy.resolve(
            model.subject?.displayName ?? model.coverHint?.displayName,
            fallback: "评分透视"
        )
    }

    @ViewBuilder
    private func pendingLoadingStage(onRefresh: (@Sendable () async -> Void)? = nil) -> some View {
        if model.hasResolvedAmbientPalette {
            ZStack(alignment: .top) {
                ChogumiAmbientTopWashView(
                    palette: model.ambientPalette,
                    scrollOffsetY: 0,
                    baseHeight: SubjectStatsMetrics.ambientWashBaseHeight,
                    fadeDistance: SubjectStatsMetrics.ambientWashFadeDistance
                )
                PageStateScrollStage(canvasColor: nil, onRefresh: onRefresh) {
                    ProgressView()
                }
            }
        } else {
            PageStateScrollStage(canvasColor: ChogumiColors.canvas, onRefresh: onRefresh) {
                ProgressView()
            }
        }
    }

    @ViewBuilder
    private func contentBody(features: AppFeatures) -> some View {
        switch model.subjectLoad {
        case .pending where model.subject == nil:
            pendingLoadingStage(onRefresh: { await model.reloadAll(refresh: true) })

        case .failed(let failure) where model.subject == nil:
            PageStateScrollStage(
                canvasColor: ChogumiColors.canvas,
                onRefresh: { await model.reloadAll(refresh: true) }
            ) {
                PageStatusView(
                    state: resolvePageFailure(from: failure) as PageState<Never>,
                    onPrimaryAction: { model.triggerReload(refresh: true) }
                )
            }

        case .ready(let subject, _):
            if let stats = model.computedStats {
                statsScrollStage(subject: subject, stats: stats, features: features)
            }

        default:
            EmptyView()
        }
    }

    private func statsScrollStage(
        subject: SubjectBo,
        stats: SubjectStats,
        features: AppFeatures
    ) -> some View {
        let hero = SubjectStatsHeroPresentation.derive(subject: subject, myRate: model.myRate)
        let visibleModules = model.visibleModules
        let firstFramelessID = visibleModules.first {
            SubjectStatsModulePolicy.isFramelessMediaModule($0.data)
        }?.id

        return ZStack(alignment: .top) {
            SubjectStatsAmbientWashHost(
                palette: model.ambientPalette,
                scrollModel: washScroll
            )

            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: SubjectStatsMetrics.moduleSpacing) {
                    SubjectStatsOpticalHeroView(
                        hero: hero,
                        coverURL: subject.coverURL,
                        coverQuality: container.preferences?.coverQuality ?? .default,
                        entranceProgress: primaryEntranceProgress,
                        onPaletteResolved: { palette in
                            model.updateAmbientPalette(palette)
                        }
                    )
                    .padding(.horizontal, SubjectStatsMetrics.horizontalMargin)

                    if model.layoutLoad == .pending {
                        SubjectStatsLayoutPendingSkeleton()
                            .padding(.horizontal, SubjectStatsMetrics.horizontalMargin)
                    } else if visibleModules.isEmpty {
                        SubjectStatsEmptyModulesCard {
                            withAnimation(arrangeSwitchAnimation) {
                                model.isArranging = true
                            }
                        }
                        .padding(.horizontal, SubjectStatsMetrics.horizontalMargin)
                    } else {
                        ForEach(visibleModules) { module in
                            if module.id == firstFramelessID {
                                ChogumiFeatheredDivider()
                                    .padding(.horizontal, SubjectStatsMetrics.horizontalMargin)
                            }

                            SubjectStatsModuleHostView(
                                module: module,
                                subject: subject,
                                stats: stats,
                                series: model.seriesLoad.valueOrNil,
                                recs: model.recsLoad.valueOrNil ?? [],
                                dependencyState: model.dependencyState(for: module.data),
                                recentCollectsFailure: model.recentCollectsLoad.failureOrNil,
                                activeReadout: model.activeReadouts[module.id],
                                entranceProgress: primaryEntranceProgress,
                                coverQuality: container.preferences?.coverQuality ?? .default,
                                features: features,
                                marks: model.collectionMarks,
                                markOrigin: model.markOrigin,
                                container: container,
                                onSelectDrawing: { drawing in
                                    model.setDrawing(moduleId: module.id, drawing: drawing)
                                },
                                onReadoutChanged: { text in
                                    model.updateReadout(for: module.id, text: text)
                                },
                                onEnterArrange: {
                                    withAnimation(arrangeSwitchAnimation) {
                                        model.isArranging = true
                                    }
                                },
                                onRetryDependency: {
                                    retryDependency(for: module.data)
                                },
                                onRetryRecentCollects: {
                                    model.retryRecentCollectTimes()
                                },
                                onOpenSubject: { id in
                                    navigation.openSubject(id: id)
                                },
                                onEditCollection: { targetSubject in
                                    collectionEditTarget = CollectionEditTarget(
                                        id: targetSubject.id,
                                        fallbackSubject: targetSubject
                                    )
                                },
                                onSelectTag: { tagName in
                                    let source: TagSource = subject.metaTags.contains(tagName) ? .publicTag : .user
                                    if let criteria = tagSearchCriteria(
                                        type: subject.type,
                                        value: tagName,
                                        source: source
                                    ) {
                                        navigation.onOpenTagSearch(criteria)
                                    }
                                }
                            )
                        }
                    }

                    ChogumiFeatheredDivider()
                        .padding(.horizontal, SubjectStatsMetrics.horizontalMargin)
                        .padding(.top, ChogumiSpacing.xs)

                    webStatsFooterButton(subjectId: subject.id)
                }
                .padding(.top, ChogumiSpacing.xs)
                .padding(.bottom, ChogumiSpacing.xxl)
            }
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top
            } action: { _, nextOffset in
                washScroll.update(
                    scrollOffsetY: nextOffset,
                    maxTrackedOffset: SubjectStatsMetrics.ambientWashFadeDistance
                )
                titleTuck.update(
                    progress: ChogumiScrollTuckTitleMetrics.progress(
                        scrollOffsetY: nextOffset,
                        threshold: SubjectStatsMetrics.collapsedTitleScrollThreshold
                    )
                )
            }
            .scrollEdgeEffectStyle(.soft, for: .top)
            .onAppear {
                triggerPrimaryEntranceIfNeeded(isLayoutReady: model.layoutLoad != .pending)
            }
            .onChange(of: model.layoutLoad != .pending) { _, isReady in
                triggerPrimaryEntranceIfNeeded(isLayoutReady: isReady)
            }
            .refreshable {
                await model.reloadAll(refresh: true)
            }
        }
    }

    private func triggerPrimaryEntranceIfNeeded(isLayoutReady: Bool) {
        guard isLayoutReady else { return }
        guard !model.hasPlayedPrimaryEntrance else {
            if primaryEntranceProgress < 1.0 {
                primaryEntranceProgress = 1.0
            }
            return
        }
        model.markPrimaryEntrancePlayed()
        let anim = ChogumiMotion.resolved(ChogumiMotion.enter, reducedMotion: reduceMotion)
        withAnimation(anim) {
            primaryEntranceProgress = 1.0
        }
    }

    private func retryDependency(for data: StatsData) {
        switch data {
        case .statusRating, .airPhase, .totalCollects, .regdate:
            model.retryRatingSplit()
        case .episodeDiscussion, .lifeline:
            model.retryEpisodes()
        case .recommendations:
            model.retryRecs()
        case .rating, .collection, .series, .controversy, .tags:
            model.triggerReload(refresh: true)
        }
    }

    private func webStatsFooterButton(subjectId: Int) -> some View {
        let url = BgmWeb.subjectStatsURL(id: subjectId)
        return Button {
            if let customOpen = navigation.onOpenExternalURL {
                customOpen(url)
            } else {
                openURL(url)
            }
        } label: {
            HStack(spacing: ChogumiSpacing.xs) {
                Image(systemName: "safari")
                    .font(ChogumiTypography.body)
                Text(verbatim: "在 Bangumi 网页端查看透视")
                    .font(ChogumiTypography.body)
                Image(systemName: "arrow.up.right")
                    .font(ChogumiTypography.badge)
            }
            .foregroundStyle(ChogumiColors.inkTertiary)
            .frame(maxWidth: .infinity, minHeight: ChogumiControlMetrics.primaryButtonMinHeight)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, SubjectStatsMetrics.horizontalMargin)
    }
}

private struct SubjectStatsAmbientWashHost: View {
    let palette: CoverAmbientPalette
    let scrollModel: ChogumiAmbientWashScrollModel

    var body: some View {
        ChogumiAmbientTopWashView(
            palette: palette,
            scrollOffsetY: scrollModel.scrollOffsetY,
            baseHeight: SubjectStatsMetrics.ambientWashBaseHeight,
            fadeDistance: SubjectStatsMetrics.ambientWashFadeDistance
        )
    }
}

// MARK: - 首屏光学无框评分舞台（大字评分与右列下缘锁死同一 .lastTextBaseline）

struct SubjectStatsOpticalHeroView: View {
    let hero: SubjectStatsHeroPresentation
    let coverURL: String?
    let coverQuality: CoverQuality
    var entranceProgress: Double = 1.0
    let onPaletteResolved: (CoverAmbientPalette) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle)
    private var heroScoreFontSize: CGFloat = SubjectStatsMetrics.heroScoreBaseFontSize
    @ScaledMetric(relativeTo: .title3)
    private var heroPersonalScoreSize: CGFloat = SubjectStatsMetrics.heroPersonalScoreFontSize

    var body: some View {
        let clampedProgress = min(max(entranceProgress, 0), 1)
        let scoreOpacity = reduceMotion ? clampedProgress : (0.35 + 0.65 * clampedProgress)
        let scoreOffsetY: CGFloat = reduceMotion ? 0 : CGFloat(1.0 - clampedProgress) * 6

        VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
            HStack(alignment: .center, spacing: ChogumiSpacing.sm) {
                SubjectPoster(
                    rawURL: coverURL,
                    quality: coverQuality,
                    cornerRadius: SubjectStatsMetrics.heroMiniPosterRadius,
                    showsBorder: true,
                    maxPixelSize: SubjectStatsMetrics.posterMaxPixelSize,
                    onPaletteResolved: onPaletteResolved
                )
                .frame(
                    width: SubjectStatsMetrics.heroMiniPosterWidth,
                    height: SubjectStatsMetrics.heroMiniPosterHeight
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: hero.displayTitle)
                        .font(ChogumiTypography.cardTitle)
                        .foregroundStyle(ChogumiColors.inkPrimary)
                        .lineLimit(1)

                    if !hero.subtitleParts.isEmpty {
                        MetaText(
                            hero.subtitleParts,
                            font: ChogumiTypography.meta,
                            color: ChogumiColors.inkSecondary,
                            lineLimit: 1
                        )
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            // 负责人拍板契约：大字评分下部基线与右侧「评分人数」「我的评分 + 差值」严格齐平
            HStack(alignment: .lastTextBaseline, spacing: ChogumiSpacing.sm) {
                Text(verbatim: hero.scoreText)
                    .font(.system(size: min(heroScoreFontSize, 62), weight: .bold, design: .default).monospacedDigit())
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)

                if hero.rankText != nil || hero.votesText != nil {
                    VStack(alignment: .leading, spacing: 3) {
                        if let rankText = hero.rankText {
                            HStack(alignment: .firstTextBaseline, spacing: ChogumiSpacing.xxs) {
                                Image(systemName: "trophy.fill")
                                    .font(ChogumiTypography.badge)
                                    .accessibilityHidden(true)
                                Text(verbatim: rankText)
                                    .font(ChogumiTypography.meta.weight(.semibold).monospacedDigit())
                            }
                            .foregroundStyle(ChogumiColors.warning)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                        }

                        if let votesText = hero.votesText {
                            Text(verbatim: votesText)
                                .font(ChogumiTypography.meta.monospacedDigit())
                                .foregroundStyle(ChogumiColors.inkSecondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.82)
                        }
                    }
                }

                Spacer(minLength: ChogumiSpacing.xs)

                if let myRate = hero.myRate {
                    VStack(alignment: .trailing, spacing: 3) {
                        Text(verbatim: "我的评分")
                            .font(ChogumiTypography.badge)
                            .foregroundStyle(ChogumiColors.inkTertiary)
                            .lineLimit(1)

                        HStack(alignment: .lastTextBaseline, spacing: 6) {
                            Text(verbatim: String(myRate))
                                .font(.system(size: min(heroPersonalScoreSize, 26), weight: .bold, design: .default).monospacedDigit())
                                .foregroundStyle(ChogumiColors.inkPrimary)

                            if let deltaText = hero.personalDeltaText {
                                Text(verbatim: deltaText)
                                    .font(ChogumiTypography.meta.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(
                                        hero.isDeltaNonNegative
                                            ? ChogumiColors.positive
                                            : ChogumiStatsColors.controversyPolarized
                                    )
                            }
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                    }
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            .opacity(scoreOpacity)
            .offset(y: scoreOffsetY)
        }
        .padding(.bottom, ChogumiSpacing.xxs)
    }
}

// MARK: - 模块容器宿主（单一 44pt 图标菜单切画法 + 无遮挡顶栏实时读数 + 独立局部 502 容错）

struct SubjectStatsModuleHostView: View {
    let module: StatsModule
    let subject: SubjectBo
    let stats: SubjectStats
    let series: SubjectSeries?
    let recs: [SubjectBo]
    let dependencyState: StatsModuleLoadState
    let recentCollectsFailure: Failure?
    let activeReadout: String?
    var entranceProgress: Double = 1.0
    let coverQuality: CoverQuality
    let features: AppFeatures
    let marks: CollectionMarks
    let markOrigin: MarkOrigin
    let container: AppContainer
    let onSelectDrawing: @MainActor (StatsDrawing) -> Void
    let onReadoutChanged: @MainActor (String?) -> Void
    let onEnterArrange: @MainActor () -> Void
    let onRetryDependency: @MainActor () -> Void
    let onRetryRecentCollects: @MainActor () -> Void
    let onOpenSubject: @MainActor (Int) -> Void
    let onEditCollection: @MainActor (SubjectBo) -> Void
    let onSelectTag: @MainActor (String) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isFrameless = SubjectStatsModulePolicy.isFramelessMediaModule(module.data)
        let title = PreferencesAndStatsDisplayText.moduleTitle(for: module, subjectType: subject.type)
        let defaultInsight = SubjectStatsReadout.defaultInsight(
            for: module.data,
            subject: subject,
            stats: stats,
            series: series,
            recs: recs
        )

        if isFrameless {
            VStack(alignment: .leading, spacing: SubjectStatsMetrics.cardHeaderContentSpacing) {
                headerRow(title: title, defaultInsight: defaultInsight)
                    .padding(.horizontal, SubjectStatsMetrics.horizontalMargin)

                moduleBodyContent
            }
        } else {
            let cardShape = ChogumiCornerShape(radius: SubjectStatsMetrics.cardRadius)
            VStack(alignment: .leading, spacing: SubjectStatsMetrics.cardHeaderContentSpacing) {
                headerRow(title: title, defaultInsight: defaultInsight)

                moduleBodyContent

                if module.data == .lifeline, let failure = recentCollectsFailure {
                    StatsInlineFailureView(
                        title: "近期收藏速度暂未返回",
                        failure: failure,
                        onRetry: onRetryRecentCollects
                    )
                }
            }
            .padding(SubjectStatsMetrics.cardPadding)
            .background(cardShape.fill(ChogumiColors.elevated))
            .overlay {
                cardShape.strokeBorder(
                    ChogumiColors.strokeSubtle,
                    lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                )
            }
            .padding(.horizontal, SubjectStatsMetrics.horizontalMargin)
            .animation(
                ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion),
                value: module.drawing
            )
        }
    }

    private func headerRow(title: String, defaultInsight: String?) -> some View {
        HStack(alignment: .top, spacing: ChogumiSpacing.xs) {
            VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                Text(verbatim: title)
                    .font(ChogumiTypography.cardTitle)
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .lineLimit(2)

                if let displayedReadout = activeReadout ?? defaultInsight {
                    HStack(spacing: 6) {
                        if activeReadout != nil {
                            Circle()
                                .fill(ChogumiColors.accent)
                                .frame(
                                    width: SubjectStatsMetrics.readoutDotSize,
                                    height: SubjectStatsMetrics.readoutDotSize
                                )
                                .accessibilityHidden(true)
                        }
                        Text(verbatim: displayedReadout)
                            .font(ChogumiTypography.meta.monospacedDigit())
                            .fontWeight(activeReadout != nil ? .semibold : .regular)
                            .foregroundStyle(
                                activeReadout != nil ? ChogumiColors.accent : ChogumiColors.inkSecondary
                            )
                            .lineLimit(2)
                    }
                    .animation(.easeInOut(duration: 0.14), value: activeReadout)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
            .chogumiScrollSafeLongPress {
                onEnterArrange()
            }

            if module.data.drawings.count > 1, dependencyState == .ready {
                Menu {
                    ForEach(module.data.drawings, id: \.self) { drawing in
                        Button {
                            onSelectDrawing(drawing)
                        } label: {
                            HStack {
                                SwiftUI.Label(
                                    PreferencesAndStatsDisplayText.label(for: drawing),
                                    systemImage: PreferencesAndStatsDisplayText.symbolName(for: drawing)
                                )
                                if drawing == module.drawing {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: PreferencesAndStatsDisplayText.symbolName(for: module.drawing))
                            .font(ChogumiTypography.body)
                        Image(systemName: "chevron.down")
                            .font(.system(size: SubjectStatsMetrics.styleMenuChevronSize, weight: .semibold, design: .default))
                    }
                    .foregroundStyle(ChogumiColors.inkSecondary)
                    .frame(
                        width: SubjectStatsMetrics.styleMenuHitSize,
                        height: SubjectStatsMetrics.styleMenuHitSize
                    )
                    .contentShape(.circle)
                }
                .accessibilityLabel(Text(verbatim: "切换\(title)图表样式"))
                .padding(.top, -ChogumiSpacing.xs)
                .padding(.trailing, -ChogumiSpacing.xs)
            }
        }
    }

    @ViewBuilder
    private var moduleBodyContent: some View {
        switch dependencyState {
        case .pending:
            StatsModuleSkeletonView(data: module.data, drawing: module.drawing)
        case .failed(let failure):
            StatsInlineFailureView(
                title: failureTitle(for: module.data),
                failure: failure,
                onRetry: onRetryDependency
            )
            .padding(
                .horizontal,
                SubjectStatsModulePolicy.isFramelessMediaModule(module.data)
                    ? SubjectStatsMetrics.horizontalMargin
                    : 0
            )
        case .ready:
            ZStack(alignment: .topLeading) {
                StatsDrawingDispatcherView(
                    module: module,
                    subject: subject,
                    stats: stats,
                    series: series,
                    recs: recs,
                    coverQuality: coverQuality,
                    features: features,
                    marks: marks,
                    markOrigin: markOrigin,
                    container: container,
                    entranceProgress: entranceProgress,
                    onReadoutChanged: onReadoutChanged,
                    onOpenSubject: onOpenSubject,
                    onEditCollection: onEditCollection,
                    onSelectTag: onSelectTag
                )
                .id(module.drawing)
                .transition(.opacity)
            }
            .animation(
                ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion),
                value: module.drawing
            )
        }
    }

    private func failureTitle(for data: StatsData) -> String {
        switch data {
        case .statusRating, .airPhase, .totalCollects, .regdate:
            "人群透视统计暂未返回"
        case .episodeDiscussion, .lifeline:
            "章节统计暂未返回"
        case .recommendations:
            "关联推荐暂未返回"
        default:
            "统计数据暂未返回"
        }
    }
}

// MARK: - 独立局部容错条、骨架与空态

struct StatsInlineFailureView: View {
    let title: String
    let failure: Failure
    let onRetry: @MainActor () -> Void

    var body: some View {
        let shape = ChogumiCornerShape(radius: SubjectStatsMetrics.innerBlockRadius)
        HStack(spacing: ChogumiSpacing.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title)
                    .font(ChogumiTypography.body.weight(.semibold))
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .lineLimit(1)
                Text(verbatim: failure.userMessage)
                    .font(ChogumiTypography.meta)
                    .foregroundStyle(ChogumiColors.inkTertiary)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button(action: onRetry) {
                Image(systemName: "arrow.clockwise")
                    .font(ChogumiTypography.body.weight(.semibold))
                    .foregroundStyle(ChogumiColors.accent)
                    .frame(
                        width: SubjectStatsMetrics.retryCircleInnerSide,
                        height: SubjectStatsMetrics.retryCircleInnerSide
                    )
                    .background(ChogumiColors.elevated, in: .circle)
                    .overlay {
                        Circle().strokeBorder(
                            ChogumiColors.strokeSubtle,
                            lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                        )
                    }
                    .frame(
                        width: ChogumiControlMetrics.circularIconSide,
                        height: ChogumiControlMetrics.circularIconSide
                    )
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: "重试加载"))
        }
        .padding(.leading, ChogumiSpacing.sm)
        .padding(.trailing, ChogumiSpacing.xxs)
        .padding(.vertical, ChogumiSpacing.xs)
        .background(shape.fill(ChogumiColors.surface))
        .overlay {
            shape.strokeBorder(
                ChogumiColors.strokeSubtle,
                lineWidth: ChogumiControlMetrics.strokeHairlineWidth
            )
        }
    }
}

struct StatsModuleSkeletonView: View {
    let data: StatsData
    let drawing: StatsDrawing

    var body: some View {
        if SubjectStatsModulePolicy.isFramelessMediaModule(data) {
            ScrollView(.horizontal) {
                HStack(spacing: SubjectStatsMetrics.shelfPosterSpacing) {
                    ForEach(0..<4, id: \.self) { _ in
                        VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                            ChogumiCornerShape(radius: SubjectStatsMetrics.shelfPosterRadius)
                                .fill(ChogumiColors.skeletonFill)
                                .frame(
                                    width: SubjectStatsMetrics.shelfPosterWidth,
                                    height: SubjectStatsMetrics.shelfPosterHeight
                                )
                            ChogumiCornerShape(radius: ChogumiRadius.xs)
                                .fill(ChogumiColors.skeletonFill)
                                .frame(width: 72, height: 12)
                        }
                    }
                }
                .padding(.horizontal, SubjectStatsMetrics.horizontalMargin)
            }
            .scrollIndicators(.hidden)
            .scrollDisabled(true)
            .accessibilityHidden(true)
        } else {
            ChogumiCornerShape(radius: SubjectStatsMetrics.innerBlockRadius)
                .fill(ChogumiColors.skeletonFill)
                .frame(maxWidth: .infinity)
                .frame(height: skeletonHeight)
                .accessibilityHidden(true)
        }
    }

    private var skeletonHeight: CGFloat {
        switch drawing {
        case .statusRuler: SubjectStatsMetrics.statusRulerHeight
        case .lifeline: SubjectStatsMetrics.lifelineHeight
        case .episodeBars: SubjectStatsMetrics.episodeBarsHeight
        case .episodeLine, .phaseSlope, .collectLine, .regdateLine: SubjectStatsMetrics.lineChartHeight
        case .phaseDistributions: SubjectStatsMetrics.phaseDistributionsHeight
        case .collectStrip: SubjectStatsMetrics.collectStripMinTileHeight
        default: 112
        }
    }
}

private struct SubjectStatsLayoutPendingSkeleton: View {
    var body: some View {
        let shape = ChogumiCornerShape(radius: SubjectStatsMetrics.cardRadius)
        VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
            ChogumiCornerShape(radius: ChogumiRadius.xs)
                .fill(ChogumiColors.skeletonFill)
                .frame(width: 96, height: ChogumiSpacing.md)
            ChogumiCornerShape(radius: ChogumiRadius.xs)
                .fill(ChogumiColors.skeletonFill)
                .frame(width: 180, height: ChogumiSpacing.sm)
            ChogumiCornerShape(radius: SubjectStatsMetrics.innerBlockRadius)
                .fill(ChogumiColors.skeletonFill)
                .frame(maxWidth: .infinity)
                .frame(height: SubjectStatsMetrics.ratingBarsHeight)
        }
        .padding(SubjectStatsMetrics.cardPadding)
        .background(shape.fill(ChogumiColors.elevated))
        .overlay {
            shape.strokeBorder(
                ChogumiColors.strokeSubtle,
                lineWidth: ChogumiControlMetrics.strokeHairlineWidth
            )
        }
        .accessibilityHidden(true)
    }
}

private struct SubjectStatsEmptyModulesCard: View {
    let onEnterArrange: @MainActor () -> Void

    var body: some View {
        let shape = ChogumiCornerShape(radius: SubjectStatsMetrics.cardRadius)
        VStack(spacing: ChogumiSpacing.md) {
            Text(verbatim: "当前没有可展示的透视模块")
                .font(ChogumiTypography.cardTitle)
                .foregroundStyle(ChogumiColors.inkPrimary)

            Text(verbatim: "可以在整理面板中重新启用或添加统计维度。")
                .font(ChogumiTypography.body)
                .foregroundStyle(ChogumiColors.inkSecondary)
                .multilineTextAlignment(.center)

            ChogumiSecondaryButton(
                "整理透视模块",
                systemImage: "slider.horizontal.3",
                variant: .surfacePill,
                action: onEnterArrange
            )
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, ChogumiSpacing.xl)
        .padding(.horizontal, SubjectStatsMetrics.cardPadding)
        .background(shape.fill(ChogumiColors.elevated))
        .overlay {
            shape.strokeBorder(
                ChogumiColors.strokeSubtle,
                lineWidth: ChogumiControlMetrics.strokeHairlineWidth
            )
        }
    }
}

private struct SubjectStatsUndoPill: View {
    let moduleTitle: String
    let onUndo: @MainActor () -> Void
    let onDismiss: @MainActor () -> Void

    var body: some View {
        HStack(spacing: ChogumiSpacing.sm) {
            Text(verbatim: "已移出「\(moduleTitle)」")
                .font(ChogumiTypography.body)
                .foregroundStyle(ChogumiColors.inkPrimary)
                .lineLimit(1)

            Spacer(minLength: ChogumiSpacing.xs)

            Button(action: onUndo) {
                HStack(spacing: ChogumiSpacing.xxs) {
                    Image(systemName: "arrow.uturn.backward")
                        .font(ChogumiTypography.badge)
                        .accessibilityHidden(true)
                    Text(verbatim: "撤销")
                        .font(ChogumiTypography.actionSecondary.weight(.semibold))
                }
                .foregroundStyle(ChogumiColors.accent)
                .padding(.horizontal, ChogumiSpacing.xs)
                .frame(minHeight: ChogumiControlMetrics.secondaryButtonMinHeight)
                .contentShape(.capsule)
            }
            .buttonStyle(.plain)

            Button(action: onDismiss) {
                SwiftUI.Label {
                    Text(verbatim: "关闭提示")
                } icon: {
                    Image(systemName: "xmark")
                        .font(ChogumiTypography.actionCompact)
                }
                .labelStyle(.iconOnly)
                .foregroundStyle(ChogumiColors.inkSecondary)
                .frame(
                    width: ChogumiControlMetrics.noticeBannerDismissSide,
                    height: ChogumiControlMetrics.noticeBannerDismissSide
                )
                .contentShape(.circle)
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, ChogumiSpacing.md)
        .padding(.trailing, ChogumiSpacing.xs)
        .padding(.vertical, ChogumiSpacing.xxs)
        .glassEffect(.regular.interactive(), in: .capsule)
    }
}

// MARK: - Previews

#if DEBUG
#Preview("Stats - Consensual Light") {
    let container = AppContainer()
    NavigationStack {
        SubjectStatsScreen(
            previewModel: .makePreview(container: container, style: .consensual),
            container: container
        )
    }
    .preferredColorScheme(.light)
}

#Preview("Stats - Polarized Dark + Partial 502") {
    let container = AppContainer()
    NavigationStack {
        SubjectStatsScreen(
            previewModel: .makePreview(container: container, style: .polarizedWithPartialFailure),
            container: container
        )
    }
    .preferredColorScheme(.dark)
}

#Preview("Stats - Arrange Mode") {
    let container = AppContainer()
    NavigationStack {
        SubjectStatsScreen(
            previewModel: .makePreview(container: container, style: .consensual, arranging: true),
            container: container
        )
    }
    .preferredColorScheme(.light)
}
#endif
