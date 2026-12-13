import ChogumiData
import ChogumiModel
import ChogumiNetwork
import ChogumiUI
import SwiftUI

// MARK: - 沉浸式作品详情主页面（物理顶边出血海报 + 三大高密度横轨 + 社区流 + 底部液态玻璃拇指坞）

struct SubjectDetailScreen: View {
    let subjectId: Int
    let container: AppContainer
    let navigation: SubjectNavigationActions

    @State private var viewModel: SubjectDetailViewModel
    @State private var moderationController: CommentModerationController
    @State private var reactionUsersState = ReactionUsersState()
    @State private var titleTuck = ChogumiScrollTuckModel()
    @State private var collectionEditTarget: CollectionEditTarget?
    @State private var isInfoAndTagsPresented = false
    @State private var isCollectorsSheetPresented = false
    @State private var isDisappearingFromNavigation = false
    @Namespace private var sheetTransitionNamespace

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var dockSourceID: ChogumiTransitionSourceID {
        .sheetTrigger(surface: "subjectDetail", id: "collectionDock")
    }

    private var infoPillSourceID: ChogumiTransitionSourceID {
        .sheetTrigger(surface: "subjectDetail", id: "infoPill")
    }

    private var collectorsSourceID: ChogumiTransitionSourceID {
        .sheetTrigger(surface: "subjectDetail", id: "collectors")
    }

    init(
        subjectId: Int,
        container: AppContainer,
        navigation: SubjectNavigationActions = .noop
    ) {
        self.subjectId = subjectId
        self.container = container
        self.navigation = navigation
        self._viewModel = State(initialValue: SubjectDetailViewModel(subjectId: subjectId, container: container))
        self._moderationController = State(initialValue: CommentModerationController(container: container))
    }

    #if DEBUG
    init(
        previewViewModel: SubjectDetailViewModel,
        navigation: SubjectNavigationActions = .noop
    ) {
        self.subjectId = previewViewModel.subjectId
        self.container = previewViewModel.container
        self.navigation = navigation
        self._viewModel = State(initialValue: previewViewModel)
        self._moderationController = State(initialValue: CommentModerationController(container: previewViewModel.container))
    }
    #endif

    private var resolvedPageBackground: Color {
        viewModel.hasResolvedPalette
            ? viewModel.ambientPalette.subjectPageBackgroundColor(for: colorScheme)
            : ChogumiColors.canvas
    }

    private var effectivePageColorScheme: ColorScheme {
        viewModel.hasResolvedPalette
            ? viewModel.ambientPalette.subjectEffectiveColorScheme(for: colorScheme)
            : colorScheme
    }

    var body: some View {
        ZStack {
            switch viewModel.subjectLoad {
            case .pending:
                SubjectDetailSkeletonView(
                    hintedCoverURL: viewModel.coverHint?.coverURL,
                    hintedTitle: viewModel.coverHint?.displayName,
                    ambientPalette: viewModel.hasResolvedPalette ? viewModel.ambientPalette : nil,
                    systemColorScheme: colorScheme,
                    onPaletteResolved: { palette, visibleAspectRatio in
                        viewModel.applyResolvedPalette(
                            palette,
                            visibleAspectRatio: visibleAspectRatio,
                            reducedMotion: reduceMotion
                        )
                    }
                )

            case .failed(let failure):
                PageStateScrollStage(onRefresh: { await viewModel.refreshAll() }) {
                    PageStatusView(
                        state: resolvePageFailure(from: failure) as PageState<Never>,
                        onPrimaryAction: { viewModel.retrySubject() }
                    )
                }

            case .ready(let subject, _):
                loadedBody(subject: subject)
            }
        }
        .containerBackground(resolvedPageBackground, for: .navigation)
        .environment(\.colorScheme, effectivePageColorScheme)
        .toolbarColorScheme(
            ChogumiPushZoomPopPolicy.resolvedDetailNavigationBarColorScheme(
                hasResolvedPalette: viewModel.hasResolvedPalette,
                titleTuckProgress: titleTuck.progress,
                isDisappearing: isDisappearingFromNavigation,
                effectiveColorScheme: effectivePageColorScheme
            ),
            for: .navigationBar
        )
        .onAppear {
            isDisappearingFromNavigation = false
        }
        .onDisappear {
            isDisappearingFromNavigation = true
        }
        .navigationTitle(
            Text(
                verbatim: ChogumiNavigationTitlePolicy.resolve(
                    viewModel.subject?.displayName ?? viewModel.coverHint?.displayName,
                    fallback: "作品详情"
                )
            )
        )
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                if let subject = viewModel.subject {
                    Text(verbatim: subject.displayName)
                        .font(ChogumiTypography.navigationTitle)
                        .foregroundStyle(ChogumiColors.inkPrimary)
                        .environment(\.colorScheme, effectivePageColorScheme)
                        .lineLimit(1)
                        .chogumiScrollTuckTitle(model: titleTuck)
                } else {
                    Color.clear
                        .frame(width: 1, height: 1)
                        .accessibilityHidden(true)
                }
            }

            ToolbarItem(placement: .topBarTrailing) {
                trailingMoreMenu
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if viewModel.subject != nil {
                SubjectBottomThumbDockView(
                    presentation: viewModel.thumbDockPresentation,
                    transitionSourceID: dockSourceID,
                    transitionNamespace: sheetTransitionNamespace,
                    onTapCollection: {
                        container.makeLoginGate().run {
                            collectionEditTarget = CollectionEditTarget(
                                id: subjectId,
                                fallbackSubject: viewModel.subject,
                                transitionSourceID: dockSourceID
                            )
                        }
                    }
                )
                .environment(\.colorScheme, effectivePageColorScheme)
            }
        }
        .chogumiNoticeBottomInset(
            viewModel.subject != nil
                ? SubjectDetailMetrics.thumbDockNoticeExtraInset
                : ChogumiControlMetrics.noticeDefaultBottomInset
        )
        .collectionEditSheet(
            target: $collectionEditTarget,
            container: container,
            transitionNamespace: sheetTransitionNamespace,
            onCommitted: {
                viewModel.reloadLocalCollectionAndWatchStates()
            }
        )
        .sheet(isPresented: $isInfoAndTagsPresented) {
            if let subject = viewModel.subject {
                SubjectInfoAndTagsSheet(
                    subject: subject,
                    onSelectTag: { criteria in
                        navigation.onOpenTagSearch(criteria)
                    }
                )
                .preferredColorScheme(container.preferredColorScheme)
                .tint(ChogumiColors.accent)
                .chogumiAnchoredSheetTransition(
                    sourceID: infoPillSourceID,
                    in: sheetTransitionNamespace
                )
            }
        }
        .sheet(isPresented: $isCollectorsSheetPresented) {
            if let subject = viewModel.subject {
                SubjectCollectorsSheet(
                    subject: subject,
                    container: container,
                    navigation: navigation
                )
                .environment(\.chogumiImageProvider, container.imageDataProvider)
                .environment(\.chogumiMediaURLResolver, container.mediaURLResolver)
                .preferredColorScheme(container.preferredColorScheme)
                .tint(ChogumiColors.accent)
                .chogumiAnchoredSheetTransition(
                    sourceID: collectorsSourceID,
                    in: sheetTransitionNamespace
                )
            }
        }
        .alert(
            viewModel.mainEpisodeTap.pending?.title ?? "",
            isPresented: Binding(
                get: { viewModel.mainEpisodeTap.pending != nil },
                set: { if !$0 { viewModel.mainEpisodeTap.pending = nil } }
            ),
            presenting: viewModel.mainEpisodeTap.pending
        ) { _ in
            Button("确认更新") {
                viewModel.confirmPendingEpisodeJump()
            }
            Button("取消", role: .cancel) {
                viewModel.mainEpisodeTap.pending = nil
            }
        } message: { pending in
            Text(verbatim: pending.message)
        }
        .commentModerationHost(controller: moderationController, container: container)
        .commentReactionUsersHost(
            state: reactionUsersState,
            threads: viewModel.commentsList.items,
            container: container,
            onOpenUser: navigation.onOpenUser
        )
        .onChange(of: container.sessionState) { _, _ in
            viewModel.handleSessionChange()
        }
        .onChange(of: viewModel.effectiveFeatures.community) { _, isEnabled in
            if !isEnabled {
                isCollectorsSheetPresented = false
                reactionUsersState.close()
            }
            viewModel.syncCommunityVisibility(isEnabled: isEnabled)
        }
        .onChange(of: subjectId) { _, _ in
            titleTuck.update(progress: 0)
        }
        .task(id: subjectId) {
            viewModel.startIfNeeded()
        }
    }

    private func loadedBody(subject: SubjectBo) -> some View {
        let features = viewModel.effectiveFeatures
        let heroPresentation = SubjectHeroPresentation(subject: subject, features: features)
        let pageBackground = resolvedPageBackground

        return ImmersiveHeroScrollView(
            backdropState: nil,
            canvasColor: pageBackground,
            usesUniformFullPageCanvas: true,
            sectionSpacing: 0,
            heroHeightProvider: HeroLayoutMetrics.subjectCoverHeight(forScreenWidth:),
            onRefresh: {
                await viewModel.refreshAll()
            }
        ) { backdropContext in
            SubjectHeroArtworkBackdropView(
                coverURL: subject.coverURL,
                backdropContext: backdropContext,
                ambientPalette: viewModel.ambientPalette,
                systemColorScheme: colorScheme,
                onPaletteResolved: { palette in
                    viewModel.applyResolvedPalette(
                        palette,
                        visibleAspectRatio: backdropContext.visibleAspectRatio,
                        reducedMotion: reduceMotion
                    )
                }
            )
        } hero: { _ in
            Color.clear
        } body: {
            VStack(alignment: .leading, spacing: ChogumiSpacing.xl) {
                VStack(alignment: .leading, spacing: ChogumiSpacing.lg) {
                    SubjectHeroForegroundView(
                        presentation: heroPresentation,
                        infoTransitionSourceID: infoPillSourceID,
                        transitionNamespace: sheetTransitionNamespace,
                        onOpenStats: {
                            SubjectCoverHintCache.shared.record(
                                subjectId: subject.id,
                                coverURL: subject.coverURL,
                                displayName: subject.displayName
                            )
                            if viewModel.hasResolvedPalette {
                                CoverAmbientPaletteCache.shared.store(
                                    viewModel.ambientPalette,
                                    forKey: nil,
                                    subjectId: subject.id
                                )
                            }
                            navigation.onOpenStats(subject.id)
                        },
                        onOpenInfoAndTags: {
                            isInfoAndTagsPresented = true
                        }
                    )
                    .padding(.top, -SubjectDetailMetrics.heroTitleFeatherOverlap)
                    .onGeometryChange(
                        for: Double.self,
                        of: { proxy in
                            let frame = proxy.frame(in: .named(HeroViewportSpace.name))
                            return ChogumiScrollTuckTitleMetrics.progressFromRemainingDistance(
                                frame.maxY - (HeroLayoutMetrics.defaultRestingTopInset + 24)
                            )
                        }
                    ) { _, progress in
                        titleTuck.update(progress: progress)
                    }

                    SubjectCollapsibleSynopsisView(slot: synopsisSlot(for: subject))
                }

                if subjectTypeSpec(subject.type).secondTab != nil {
                    SubjectLuminousEpisodesRailView(
                        subject: subject,
                        episodesLoad: viewModel.episodesLoad,
                        relationsLoad: viewModel.relationsLoad,
                        watchStates: viewModel.watchStates,
                        watchStatesLoaded: viewModel.watchStatesLoaded,
                        watchStatesFailure: viewModel.watchStatesFailure,
                        lastCommittedEpisodeTap: viewModel.mainEpisodeTap.committed,
                        features: features,
                        today: container.appTime.today,
                        marks: viewModel.collectionMarks,
                        origin: viewModel.markOrigin,
                        container: container,
                        onShortTapEpisode: { episode in
                            viewModel.handleMainEpisodeTap(episode)
                        },
                        onOpenEpisodeDiscussion: { episode in
                            guard viewModel.effectiveFeatures.community else { return }
                            navigation.onOpenEpisode(episode.id, nil)
                        },
                        onOpenAllEpisodes: {
                            navigation.onOpenEpisodes(subject.id)
                        },
                        onSelectVolumeSubject: { relatedId in
                            navigation.openSubject(id: relatedId)
                        },
                        onEditVolumeCollection: { editTarget in
                            collectionEditTarget = editTarget
                        },
                        onRetryEpisodes: {
                            viewModel.retryEpisodes()
                        },
                        onRetryWatchStates: {
                            viewModel.retryWatchStates()
                        },
                        onRetryRelations: {
                            viewModel.retryRelations()
                        }
                    )
                }

                SubjectCastOverviewRailView(
                    charactersLoad: viewModel.charactersLoad,
                    personsLoad: viewModel.personsLoad,
                    onSelectCharacter: { characterId in
                        navigation.openMono(type: .character, id: characterId, sourceSubjectId: subject.id)
                    },
                    onOpenPeople: {
                        let chars = viewModel.charactersLoad.valueOrNil ?? []
                        let initialGroup: SubjectPeopleGroup = chars.isEmpty ? .staff : .characters
                        navigation.onOpenPeople(subject.id, initialGroup)
                    },
                    onRetry: {
                        viewModel.retryCharactersAndPersons()
                    }
                )

                SubjectRelationsOverviewRailView(
                    currentSubject: subject,
                    relationsLoad: viewModel.relationsLoad,
                    series: viewModel.series,
                    features: features,
                    marks: viewModel.collectionMarks,
                    origin: viewModel.markOrigin,
                    container: container,
                    onSelectSubject: { relatedId in
                        navigation.openSubject(id: relatedId)
                    },
                    onOpenAllRelations: {
                        navigation.onOpenRelations(subject.id)
                    },
                    onEditCollection: { editTarget in
                        collectionEditTarget = editTarget
                    },
                    onRetry: {
                        viewModel.retryRelations()
                    }
                )

                if features.community {
                    SubjectCommunitySectionView(
                        subject: subject,
                        reviewsCount: viewModel.reviewsCount,
                        topicsCount: viewModel.topicsCount,
                        indexesCount: viewModel.indexesCount,
                        reviewsPreviewLoad: viewModel.reviewsPreviewLoad,
                        topicsPreviewLoad: viewModel.topicsPreviewLoad,
                        indexesPreviewLoad: viewModel.indexesPreviewLoad,
                        recentCollectors: viewModel.recentCollectors,
                        selectedCommentFilter: viewModel.commentFilterType,
                        commentsList: viewModel.commentsList,
                        isBlocklistReady: viewModel.blockedUsers != nil,
                        mutatingReactionCommentIds: viewModel.mutatingReactionIds,
                        avatarRingColor: pageBackground,
                        collectorsTransitionSourceID: collectorsSourceID,
                        transitionNamespace: sheetTransitionNamespace,
                        container: container,
                        navigation: navigation,
                        onOpenCollectors: {
                            isCollectorsSheetPresented = true
                        },
                        onRetryCommunitySummary: {
                            viewModel.retryCommunitySummary()
                        },
                        onSelectCommentFilter: { filter in
                            viewModel.selectCommentFilter(filter)
                        },
                        onLoadMoreComments: {
                            viewModel.loadMoreComments()
                        },
                        onRetryComments: {
                            viewModel.retryComments()
                        },
                        onToggleReaction: { commentId, reactionValue in
                            viewModel.toggleSubjectCommentReaction(commentId: commentId, value: reactionValue)
                        },
                        onShowReactionUsers: { commentId, reactionValue in
                            reactionUsersState.open(commentId: commentId, value: reactionValue)
                        },
                        onModerate: { action in
                            moderationController.perform(action)
                        }
                    )
                }
            }
            .padding(.bottom, ChogumiSpacing.xxl)
        }
    }

    private var trailingMoreMenu: some View {
        let webString = BgmWeb.subjectURL(id: subjectId)
        let webURL = URL(string: webString)

        return Menu {
            Button {
                container.makeLoginGate().run {
                    navigation.onOpenCollectIndex(IndexTarget(category: .subject, id: subjectId))
                }
            } label: {
                SwiftUI.Label {
                    Text(verbatim: "收入目录")
                } icon: {
                    Image(systemName: "folder.badge.plus")
                }
            }

            if let webURL {
                ShareLink(item: webURL) {
                    SwiftUI.Label {
                        Text(verbatim: "分享链接")
                    } icon: {
                        Image(systemName: "square.and.arrow.up")
                    }
                }

                Button {
                    if let customOpen = navigation.onOpenExternalURL {
                        customOpen(webURL)
                    } else {
                        openURL(webURL)
                    }
                } label: {
                    SwiftUI.Label {
                        Text(verbatim: "在浏览器打开")
                    } icon: {
                        Image(systemName: "safari")
                    }
                }
            }
        } label: {
            Image(systemName: "ellipsis")
        }
        .accessibilityLabel(Text(verbatim: "更多操作"))
    }
}

// MARK: - 首帧整页骨架占位

private struct SubjectDetailSkeletonView: View {
    let hintedCoverURL: String?
    let hintedTitle: String?
    let ambientPalette: CoverAmbientPalette?
    let systemColorScheme: ColorScheme
    let onPaletteResolved: (CoverAmbientPalette, Double) -> Void

    private var effectivePalette: CoverAmbientPalette {
        ambientPalette ?? .fallback
    }

    private var pageBackground: Color {
        effectivePalette.subjectPageBackgroundColor(for: systemColorScheme)
    }

    var body: some View {
        if let hintedCoverURL {
            ImmersiveHeroScrollView(
                backdropState: nil,
                canvasColor: pageBackground,
                usesUniformFullPageCanvas: true,
                sectionSpacing: 0,
                heroHeightProvider: HeroLayoutMetrics.subjectCoverHeight(forScreenWidth:)
            ) { backdropContext in
                SubjectHeroArtworkBackdropView(
                    coverURL: hintedCoverURL,
                    backdropContext: backdropContext,
                    ambientPalette: effectivePalette,
                    systemColorScheme: systemColorScheme,
                    onPaletteResolved: { palette in
                        onPaletteResolved(palette, backdropContext.visibleAspectRatio)
                    }
                )
            } hero: { _ in
                Color.clear
            } body: {
                VStack(alignment: .leading, spacing: ChogumiSpacing.xl) {
                    VStack(alignment: .leading, spacing: ChogumiSpacing.lg) {
                        VStack(spacing: ChogumiSpacing.sm) {
                            skeletonHeroTitleSlot
                            skeletonHeroMetaAndPills
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, -SubjectDetailMetrics.heroTitleFeatherOverlap)
                        .padding(.bottom, SubjectDetailMetrics.heroContentBottomPadding)

                        skeletonSynopsisSection
                    }

                    skeletonEpisodesRailSection
                }
            }
            .scrollDisabled(true)
            .accessibilityHidden(true)
        } else {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: ChogumiSpacing.xl) {
                    VStack(alignment: .leading, spacing: ChogumiSpacing.lg) {
                        VStack(spacing: ChogumiSpacing.sm) {
                            Spacer(minLength: 260)
                            skeletonHeroTitleSlot
                            skeletonHeroMetaAndPills
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.bottom, SubjectDetailMetrics.heroContentBottomPadding)

                        skeletonSynopsisSection
                    }

                    skeletonEpisodesRailSection
                }
            }
            .scrollDisabled(true)
            .background {
                Group {
                    if let ambientPalette {
                        ambientPalette.subjectPageBackgroundColor(for: systemColorScheme)
                            .ignoresSafeArea()
                    } else {
                        ChogumiCanvasBackdrop()
                    }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private var skeletonHeroTitleSlot: some View {
        if let hintedTitle {
            Text(verbatim: hintedTitle)
                .font(ChogumiTypography.heroTitle)
                .foregroundStyle(ChogumiColors.inkPrimary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .frame(maxWidth: SubjectDetailMetrics.heroTitleMaxWidth)
                .padding(.horizontal, ChogumiSpacing.md)
        } else {
            ChogumiCornerShape(radius: ChogumiRadius.sm)
                .fill(ChogumiColors.skeletonFill)
                .frame(width: 220, height: 28)
        }
    }

    private var skeletonHeroMetaAndPills: some View {
        Group {
            ChogumiCornerShape(radius: ChogumiRadius.xs)
                .fill(ChogumiColors.skeletonFill)
                .frame(width: 180, height: 14)

            HStack(spacing: ChogumiSpacing.xs) {
                Capsule()
                    .fill(ChogumiColors.skeletonFill)
                    .frame(width: 136, height: SubjectDetailMetrics.heroPillHeight)

                Capsule()
                    .fill(ChogumiColors.skeletonFill)
                    .frame(width: 124, height: SubjectDetailMetrics.heroPillHeight)
            }
            .padding(.top, ChogumiSpacing.xxs)
        }
    }

    private var skeletonSynopsisSection: some View {
        VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
            ForEach(0..<3, id: \.self) { idx in
                ChogumiCornerShape(radius: ChogumiRadius.xs)
                    .fill(ChogumiColors.skeletonFill)
                    .frame(maxWidth: idx == 2 ? 210 : .infinity)
                    .frame(height: ChogumiControlMetrics.skeletonBodyHeight)
            }
        }
        .padding(.horizontal, ChogumiSpacing.md)
    }

    private var skeletonEpisodesRailSection: some View {
        VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
            ChogumiCornerShape(radius: ChogumiRadius.xs)
                .fill(ChogumiColors.skeletonFill)
                .frame(width: 96, height: 20)
                .padding(.horizontal, ChogumiSpacing.md)

            ScrollView(.horizontal) {
                HStack(spacing: ChogumiSpacing.xs) {
                    ForEach(0..<3, id: \.self) { _ in
                        ChogumiCornerShape(radius: ChogumiRadius.md)
                            .fill(ChogumiColors.skeletonFill)
                            .frame(
                                width: SubjectDetailMetrics.luminousTileWidth,
                                height: SubjectDetailMetrics.luminousTileHeight
                            )
                    }
                }
                .padding(.horizontal, ChogumiSpacing.md)
            }
            .scrollIndicators(.hidden)
            .scrollDisabled(true)
        }
    }
}

#if DEBUG
@MainActor
private func makeSubjectDetailPreviewViewModel(container: AppContainer) -> SubjectDetailViewModel {
    let sampleSubject = SubjectBo(
        id: 400_602,
        type: .anime,
        name: "葬送のフリーレン",
        nameCn: "葬送的芙莉莲",
        summary: "打倒魔王「之后」的物语。身为精灵魔法使的芙莉莲，在勇者辛美尔逝世后，为了更加了解人类而与菲伦、休塔尔克重新踏上昔日冒险的旅途。",
        date: "2023-09-29",
        ratingScore: 8.7,
        ratingRank: 12,
        ratingTotal: 28_450,
        ratingCounts: [40, 25, 35, 80, 260, 1100, 4200, 9800, 8900, 4010],
        eps: 28,
        collectionWish: 6_420,
        collectionCollect: 31_200,
        collectionDoing: 8_910,
        metaTags: ["TV", "奇幻", "漫画改"],
        tags: [
            TagBo(name: "MADHOUSE", count: 9_800),
            TagBo(name: "斋藤圭一郎", count: 4_520),
            TagBo(name: "公路片", count: 3_410),
        ],
        platform: "TV",
        infobox: [
            SubjectInfoboxBo(key: "动画制作", values: ["MADHOUSE"]),
            SubjectInfoboxBo(key: "导演", values: ["斋藤圭一郎"]),
            SubjectInfoboxBo(key: "放送开始", values: ["2023年9月29日"]),
        ],
        hasFullDetail: true
    )
    let episodes = (1...28).map { idx in
        EpisodeBo(
            id: 2000 + idx,
            subjectId: sampleSubject.id,
            type: EpisodeType.normal,
            name: "Episode \(idx)",
            nameCn: idx == 19 ? "精心准备的伏击" : "旅途的第 \(idx) 站",
            sort: Double(idx),
            airdate: "2023-10-01",
            comment: 80 + idx * 7
        )
    }
    var watchStates: [Int: EpisodeStatus] = [:]
    for idx in 1...18 {
        watchStates[2000 + idx] = .done
    }
    let collection = UserCollectionBo(
        subjectId: sampleSubject.id,
        subjectType: .anime,
        type: .doing,
        rate: 9,
        epStatus: 18
    )
    let characters = [
        RelatedCharacterBo(id: 1, name: "フリーレン", summary: "", type: 1, role: .main, nameCn: "芙莉莲"),
        RelatedCharacterBo(id: 2, name: "フェルン", summary: "", type: 1, role: .main, nameCn: "菲伦"),
        RelatedCharacterBo(id: 3, name: "シュタルク", summary: "", type: 1, role: .main, nameCn: "休塔尔克"),
        RelatedCharacterBo(id: 4, name: "ヒンメル", summary: "", type: 1, role: .supporting, nameCn: "辛美尔"),
    ]
    let relations = [
        SubjectRelationBo(id: 301, type: .book, name: "葬送のフリーレン", nameCn: "葬送的芙莉莲", relationId: 1, score: 8.8),
        SubjectRelationBo(id: 302, type: .anime, name: "葬送のフリーレン 第2期", nameCn: "葬送的芙莉莲 第二季", relationId: 3, score: 8.6),
        SubjectRelationBo(id: 303, type: .music, name: "勇者", nameCn: "勇者", relationId: 3003, score: 8.1),
    ]
    let nowMillis = container.appTime.nowMillis
    let reviews = [
        SlimBlogBo(
            id: 901,
            title: "用漫长的告别重写冒险故事：第 19 话分镜与留白解析",
            summary: "当大多数奇幻作品忙着把高潮堆叠到最后，这部作品却选择把视线停留在旅途结束后的寻常黄昏。",
            replies: 38,
            createdAtMillis: nowMillis - 2 * 86_400_000,
            author: UserBo(id: 101, username: "observer", nickname: "青空记录者")
        ),
        SlimBlogBo(
            id: 902,
            title: "配乐与沉默的呼吸感：Evan Call 弦乐动机梳理",
            summary: "主旋律在回忆片段与当下重逢之间只变换了和声色彩，让时间流逝本身成为叙事主角。",
            replies: 21,
            createdAtMillis: nowMillis - 5 * 86_400_000,
            author: UserBo(id: 102, username: "composer", nickname: "分镜观察员")
        ),
    ]
    let topics = [
        SubjectTopicBo(
            id: 701,
            title: "一级魔法使测验篇里最打动你的演出镜头是哪一段？",
            creator: UserBo(id: 201, username: "kiri", nickname: "雾岛"),
            replyCount: 47,
            createdAtMillis: nowMillis - 7_200_000,
            updatedAtMillis: nowMillis - 1_920_000
        ),
        SubjectTopicBo(
            id: 702,
            title: "动画与漫画原作细节补充对照整理帖",
            creator: UserBo(id: 202, username: "ink", nickname: "白纸黑字"),
            replyCount: 29,
            createdAtMillis: nowMillis - 28_800_000,
            updatedAtMillis: nowMillis - 10_800_000
        ),
    ]
    let indexes = [
        IndexBo(
            id: 801,
            title: "近年来演出与叙事节奏最克制的奇幻公路片清单",
            total: 18,
            creator: UserBo(id: 301, username: "southwind", nickname: "南风知意"),
            createdAtMillis: nowMillis - 10 * 86_400_000
        ),
        IndexBo(
            id: 802,
            title: "高完成度漫改电视动画归档",
            total: 42,
            creator: UserBo(id: 302, username: "bookshop", nickname: "旧书店老板"),
            createdAtMillis: nowMillis - 20 * 86_400_000
        ),
    ]
    let collectors = [
        SubjectCollectorBo(
            user: UserBo(id: 401, username: "lin", nickname: "林深"),
            type: .doing,
            rate: 9,
            updatedAtMillis: nowMillis - 600_000
        ),
        SubjectCollectorBo(
            user: UserBo(id: 402, username: "xia", nickname: "夏岚"),
            type: .doing,
            rate: 8,
            updatedAtMillis: nowMillis - 1_200_000
        ),
        SubjectCollectorBo(
            user: UserBo(id: 403, username: "kuro", nickname: "Kuroha"),
            type: .done,
            rate: 10,
            updatedAtMillis: nowMillis - 3_600_000
        ),
    ]
    let fantasyPalette = CoverAmbientPalette(
        darkCrest: AmbientRGB(r: 0.16, g: 0.21, b: 0.35),
        darkSeam: AmbientRGB(r: 0.10, g: 0.13, b: 0.22),
        darkAfterglow: AmbientRGB(r: 0.05, g: 0.07, b: 0.12),
        lightCrest: AmbientRGB(r: 0.84, g: 0.87, b: 0.94),
        lightSeam: AmbientRGB(r: 0.88, g: 0.90, b: 0.96),
        lightAfterglow: AmbientRGB(r: 0.94, g: 0.95, b: 0.97)
    )
    return SubjectDetailViewModel(
        previewSubject: sampleSubject,
        previewCollection: collection,
        previewEpisodes: episodes,
        previewWatchStates: watchStates,
        previewCharacters: characters,
        previewRelations: relations,
        previewReviews: reviews,
        previewTopics: topics,
        previewIndexes: indexes,
        previewCollectors: collectors,
        previewAmbientPalette: fantasyPalette,
        container: container
    )
}

#Preview("Subject Detail - Dark Hero & Community Digest") {
    let container = AppContainer()
    return NavigationStack {
        SubjectDetailScreen(previewViewModel: makeSubjectDetailPreviewViewModel(container: container))
    }
    .preferredColorScheme(.dark)
}

#Preview("Subject Detail - Light Hero & Community Digest") {
    let container = AppContainer()
    return NavigationStack {
        SubjectDetailScreen(previewViewModel: makeSubjectDetailPreviewViewModel(container: container))
    }
    .preferredColorScheme(.light)
}
#endif
