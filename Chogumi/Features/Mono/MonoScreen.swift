import ChogumiData
import ChogumiModel
import ChogumiNetwork
import ChogumiUI
import Observation
import SwiftUI

// MARK: - 角色与人物详情导航回调契约

/// 角色与人物详情页强类型出站动作表，供 `AppDestinationRegistry` 统一接线 `.mono(type:id:)`。
struct MonoNavigationActions: Sendable {
    let onOpenSubject: @MainActor @Sendable (Int) -> Void
    let onOpenMono: @MainActor @Sendable (MonoType, Int, Int?) -> Void
    let onOpenIndexDetail: @MainActor @Sendable (Int) -> Void
    let onOpenUser: @MainActor @Sendable (String) -> Void
    let onOpenCollectIndex: @MainActor @Sendable (IndexTarget) -> Void

    init(
        onOpenSubject: @escaping @MainActor @Sendable (Int) -> Void,
        onOpenMono: @escaping @MainActor @Sendable (MonoType, Int, Int?) -> Void,
        onOpenIndexDetail: @escaping @MainActor @Sendable (Int) -> Void,
        onOpenUser: @escaping @MainActor @Sendable (String) -> Void,
        onOpenCollectIndex: @escaping @MainActor @Sendable (IndexTarget) -> Void
    ) {
        self.onOpenSubject = onOpenSubject
        self.onOpenMono = onOpenMono
        self.onOpenIndexDetail = onOpenIndexDetail
        self.onOpenUser = onOpenUser
        self.onOpenCollectIndex = onOpenCollectIndex
    }

    static let noop = MonoNavigationActions(
        onOpenSubject: { _ in },
        onOpenMono: { _, _, _ in },
        onOpenIndexDetail: { _ in },
        onOpenUser: { _ in },
        onOpenCollectIndex: { _ in }
    )

    @MainActor
    func openSubject(id: Int) {
        onOpenSubject(id)
    }

    @MainActor
    func openMono(type: MonoType, id: Int, sourceSubjectId: Int? = nil) {
        onOpenMono(type, id, sourceSubjectId)
    }

    @MainActor
    static func using(
        router: AppRouter,
        onOpenCollectIndex: @escaping @MainActor @Sendable (IndexTarget) -> Void = { _ in }
    ) -> MonoNavigationActions {
        MonoNavigationActions(
            onOpenSubject: { subjectId in
                router.openSubject(id: subjectId)
            },
            onOpenMono: { type, id, sourceSubjectId in
                router.openMono(type: type, id: id, sourceSubjectId: sourceSubjectId)
            },
            onOpenIndexDetail: { indexId in
                router.openInAppRoute(.index(id: indexId))
            },
            onOpenUser: { userKey in
                router.openInAppRoute(.user(userKey: userKey))
            },
            onOpenCollectIndex: onOpenCollectIndex
        )
    }
}

// MARK: - 角色与人物详情主屏幕

/// 角色与人物统一详情屏幕（`.mono(type:id:)`）：
/// - 单一圆形肖像径向氛围舞台 + 顶栏静止全透明防重名（滚过头部标题后平滑淡入紧凑标题）；
/// - 右上角 `ellipsis` 菜单收口「资料详情」、「收入目录」（经 `LoginGate` 门控）、系统分享与浏览器打开；
/// - 底部 `.safeAreaInset(edge: .bottom, spacing: 0)` 右对齐悬浮拇指区收藏胶囊（`＋ 收藏` / `✓ 已收藏`），并上推失败横幅避让高度；
/// - 正文区块严格由 `monoTypeSpec(type)` 与 `AppFeatures` 驱动。
enum MonoSheetTriggerKind: String, Sendable {
    case voiceActors
    case allWorks
    case personCasts
    case relations
    case indexes
    case writeCommentHeader
    case writeFirstCommentEmpty
}

struct MonoScreen: View {
    @State private var model: MonoViewModel
    @State private var moderationController: CommentModerationController
    @State private var reactionUsersState = ReactionUsersState()
    private let navigation: MonoNavigationActions

    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var titleTuck = ChogumiScrollTuckModel()
    @State private var didDisappearOnce = false
    @State private var insetState = HeroInsetState()
    @State private var isRefreshing = false
    @State private var resolvedPortraitPalette: CoverAmbientPalette?
    @State private var backdropScrollOffset = MonoBackdropScrollOffsetModel()
    @State private var replyComposerSourceID: ChogumiTransitionSourceID?
    @Namespace private var sheetTransitionNamespace

    private func monoSheetSourceID(_ kind: MonoSheetTriggerKind) -> ChogumiTransitionSourceID {
        .sheetTrigger(
            surface: "mono-\(model.monoType.rawValue)-\(String(model.id))",
            id: kind.rawValue
        )
    }

    init(
        monoType: MonoType,
        id: Int,
        sourceSubjectId: Int? = nil,
        container: AppContainer,
        navigation: MonoNavigationActions
    ) {
        self._model = State(
            initialValue: MonoViewModel(
                monoType: monoType,
                id: id,
                sourceSubjectId: sourceSubjectId,
                container: container
            )
        )
        self._moderationController = State(initialValue: CommentModerationController(container: container))
        self.navigation = navigation
    }

    init(
        monoType: MonoType,
        id: Int,
        sourceSubjectId: Int? = nil,
        container: AppContainer,
        router: AppRouter,
        onOpenCollectIndex: (@MainActor @Sendable (IndexTarget) -> Void)? = nil
    ) {
        self.init(
            monoType: monoType,
            id: id,
            sourceSubjectId: sourceSubjectId,
            container: container,
            navigation: .using(
                router: router,
                onOpenCollectIndex: onOpenCollectIndex ?? { _ in }
            )
        )
    }

    #if DEBUG
    init(
        previewModel: MonoViewModel,
        navigation: MonoNavigationActions = .noop
    ) {
        self._model = State(initialValue: previewModel)
        self._moderationController = State(initialValue: CommentModerationController(container: previewModel.container))
        self.navigation = navigation
    }
    #endif

    private var webShareURL: URL? {
        URL(string: BgmWeb.monoURL(type: model.monoType, id: model.id))
    }

    private var navigationBarTitle: String {
        ChogumiNavigationTitlePolicy.resolve(
            model.heroPresentation?.title ?? model.previewName,
            fallback: model.monoType == .character ? "角色详情" : "人物详情"
        )
    }

    var body: some View {
        mainStage
            .containerBackground(ChogumiColors.canvas, for: .navigation)
            .navigationTitle(Text(verbatim: navigationBarTitle))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                principalToolbarItem
                trailingOverflowToolbarItem
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let hero = model.heroPresentation {
                    bottomCollectThumbBar(hero: hero)
                }
            }
            .ignoresSafeArea(.keyboard, edges: .bottom)
            .chogumiNoticeBottomInset(
                model.heroPresentation != nil
                    ? MonoLayoutMetrics.bottomThumbBarNoticeInset
                    : ChogumiControlMetrics.noticeDefaultBottomInset
            )
            .collectionEditSheet(
                target: $model.activeCollectionEditTarget,
                container: model.container
            )
            .sheet(isPresented: $model.isVoiceActorsSheetPresented) {
                if let hero = model.heroPresentation, !hero.voiceActors.isEmpty {
                    MonoVoiceActorsSheet(
                        characterTitle: hero.title,
                        voiceActors: hero.voiceActors,
                        onSelectVoiceActor: { actor in
                            navigation.openMono(type: .person, id: actor.id)
                        }
                    )
                    .environment(\.chogumiImageProvider, model.container.imageDataProvider)
                    .environment(\.chogumiMediaURLResolver, model.container.mediaURLResolver)
                    .preferredColorScheme(model.container.preferredColorScheme)
                    .tint(ChogumiColors.accent)
                    .chogumiAnchoredSheetTransition(
                        sourceID: monoSheetSourceID(.voiceActors),
                        in: sheetTransitionNamespace
                    )
                }
            }
            .sheet(isPresented: $model.isInfoboxSheetPresented) {
                if let hero = model.heroPresentation {
                    MonoInfoboxSheet(title: hero.title, rows: hero.infoRows)
                        .preferredColorScheme(model.container.preferredColorScheme)
                        .tint(ChogumiColors.accent)
                }
            }
            .sheet(isPresented: $model.isAllWorksSheetPresented) {
                MonoAllWorksSheet(model: model, navigation: navigation)
                    .environment(\.chogumiImageProvider, model.container.imageDataProvider)
                    .environment(\.chogumiMediaURLResolver, model.container.mediaURLResolver)
                    .preferredColorScheme(model.container.preferredColorScheme)
                    .tint(ChogumiColors.accent)
                    .chogumiAnchoredSheetTransition(
                        sourceID: monoSheetSourceID(.allWorks),
                        in: sheetTransitionNamespace
                    )
            }
            .sheet(isPresented: $model.isCastSheetPresented) {
                MonoPersonCastsSheet(model: model, navigation: navigation)
                    .environment(\.chogumiImageProvider, model.container.imageDataProvider)
                    .environment(\.chogumiMediaURLResolver, model.container.mediaURLResolver)
                    .preferredColorScheme(model.container.preferredColorScheme)
                    .tint(ChogumiColors.accent)
                    .chogumiAnchoredSheetTransition(
                        sourceID: monoSheetSourceID(.personCasts),
                        in: sheetTransitionNamespace
                    )
            }
            .sheet(isPresented: $model.isRelationsSheetPresented) {
                MonoRelationsSheet(model: model, navigation: navigation)
                    .environment(\.chogumiImageProvider, model.container.imageDataProvider)
                    .environment(\.chogumiMediaURLResolver, model.container.mediaURLResolver)
                    .preferredColorScheme(model.container.preferredColorScheme)
                    .tint(ChogumiColors.accent)
                    .chogumiAnchoredSheetTransition(
                        sourceID: monoSheetSourceID(.relations),
                        in: sheetTransitionNamespace
                    )
            }
            .sheet(isPresented: $model.isIndexesSheetPresented) {
                MonoIndexesSheet(model: model, navigation: navigation)
                    .preferredColorScheme(model.container.preferredColorScheme)
                    .tint(ChogumiColors.accent)
                    .chogumiAnchoredSheetTransition(
                        sourceID: monoSheetSourceID(.indexes),
                        in: sheetTransitionNamespace
                    )
            }
            .sheet(
                item: $model.activeReplyTarget,
                onDismiss: {
                    replyComposerSourceID = nil
                }
            ) { target in
                MonoReplyComposerSheet(
                    monoType: model.monoType,
                    monoId: model.id,
                    target: target,
                    container: model.container,
                    onSubmitted: {
                        model.reloadCommentsAfterReply()
                    }
                )
                .preferredColorScheme(model.container.preferredColorScheme)
                .tint(ChogumiColors.accent)
                .chogumiAnchoredSheetTransition(
                    sourceID: replyComposerSourceID,
                    in: sheetTransitionNamespace
                )
            }
            .onChange(of: model.commentReading.floors.isEmpty) { _, isEmpty in
                if !isEmpty, replyComposerSourceID == monoSheetSourceID(.writeFirstCommentEmpty) {
                    replyComposerSourceID = monoSheetSourceID(.writeCommentHeader)
                }
            }
            .commentModerationHost(controller: moderationController, container: model.container)
            .commentReactionUsersHost(
                state: reactionUsersState,
                threads: model.commentReading.floors.map(\.thread),
                container: model.container,
                onOpenUser: { userKey in
                    navigation.onOpenUser(userKey)
                }
            )
            .task(id: MonoTaskKey(type: model.monoType, id: model.id)) {
                model.startIfNeeded()
            }
            .onChange(of: MonoTaskKey(type: model.monoType, id: model.id)) { _, _ in
                titleTuck.update(progress: 0)
            }
            .onAppear {
                if didDisappearOnce {
                    didDisappearOnce = false
                    model.reconcileDetailsOnReappear()
                }
            }
            .onDisappear {
                didDisappearOnce = true
            }
            .onChange(of: model.container.sessionState) { oldState, newState in
                guard oldState != newState, newState != .initializing else { return }
                model.handleSessionChange()
            }
            .onChange(of: model.isCommunityEnabled) { _, enabled in
                model.syncCommunityVisibility(isEnabled: enabled)
            }
    }

    @ViewBuilder
    private var mainStage: some View {
        switch model.pageState {
        case .initializing, .loading:
            loadingSkeletonView

        case .content:
            if let hero = model.heroPresentation {
                contentScrollStage(hero: hero)
            } else {
                loadingSkeletonView
            }

        case .serverUnavailable(.webSessionRequired):
            PageStateScrollStage(
                canvasColor: ChogumiColors.canvas,
                onRefresh: { await model.refreshAll() }
            ) {
                PageStatusView(state: model.pageState) {
                    model.container.requestLogin()
                }
            }

        case .offline, .serverUnavailable, .failed, .unauthenticated, .empty, .placeholder:
            PageStateScrollStage(
                canvasColor: ChogumiColors.canvas,
                onRefresh: { await model.refreshAll() }
            ) {
                PageStatusView(state: model.pageState) {
                    model.retryDetails()
                }
            }
        }
    }

    private var loadingSkeletonView: some View {
        MonoPageSkeletonView(
            monoId: model.id,
            previewPortraitURL: model.previewPortraitURL,
            previewName: model.previewName,
            ambientPalette: resolvedPortraitPalette ?? model.initialAmbientPalette,
            onPaletteResolved: { palette in
                let anim = ChogumiMotion.resolved(ChogumiMotion.indicator, reducedMotion: reduceMotion)
                withAnimation(anim) {
                    resolvedPortraitPalette = palette
                }
            }
        )
    }

    private func activeAmbientPalette(for hero: MonoHeroPresentation) -> CoverAmbientPalette {
        if hero.usesPortraitCrestFallback {
            return MonoCircularCrestView.ambientPalette(seed: hero.id)
        }
        if let resolvedPortraitPalette {
            return resolvedPortraitPalette
        }
        if let rawURL = hero.portraitURL {
            let resolver = model.container.mediaURLResolver
            if let immediate = CoverAmbientPaletteCache.shared.resolveImmediate(
                canonicalKey: resolver.canonicalCoverKey(for: rawURL),
                candidateURLs: resolver.thumbnailURLs(for: rawURL)
            ) {
                return immediate
            }
        }
        return model.initialAmbientPalette ?? .fallback
    }

    private func contentScrollStage(hero: MonoHeroPresentation) -> some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: ChogumiSpacing.xl) {
                MonoHeroStageView(
                    hero: hero,
                    observedRestingTopInset: insetState.restingTopInset,
                    voiceActorsSheetSourceID: monoSheetSourceID(.voiceActors),
                    transitionNamespace: sheetTransitionNamespace,
                    onPaletteResolved: { palette in
                        let anim = ChogumiMotion.resolved(ChogumiMotion.indicator, reducedMotion: reduceMotion)
                        withAnimation(anim) {
                            resolvedPortraitPalette = palette
                        }
                    },
                    onOpenVoiceActor: { actor in
                        navigation.openMono(type: .person, id: actor.id)
                    },
                    onOpenVoiceActorsSheet: {
                        model.isVoiceActorsSheetPresented = true
                    }
                )

                MonoRelationsRailSectionView(
                    model: model,
                    navigation: navigation,
                    allRelationsSourceID: monoSheetSourceID(.relations),
                    transitionNamespace: sheetTransitionNamespace
                )

                MonoWorksSectionView(
                    model: model,
                    navigation: navigation,
                    allWorksSourceID: monoSheetSourceID(.allWorks),
                    transitionNamespace: sheetTransitionNamespace
                )

                MonoRepresentativeCharactersRailView(
                    model: model,
                    navigation: navigation,
                    allCastsSourceID: monoSheetSourceID(.personCasts),
                    transitionNamespace: sheetTransitionNamespace
                )

                MonoIndexesSectionView(
                    model: model,
                    indexesSourceID: monoSheetSourceID(.indexes),
                    transitionNamespace: sheetTransitionNamespace
                )

                MonoCommentsSectionView(
                    model: model,
                    navigation: navigation,
                    headerWriteSourceID: monoSheetSourceID(.writeCommentHeader),
                    emptyWriteSourceID: monoSheetSourceID(.writeFirstCommentEmpty),
                    transitionNamespace: sheetTransitionNamespace,
                    onSelectReplySource: { sourceID in
                        replyComposerSourceID = sourceID
                    },
                    onShowReactionUsers: { commentId, value in
                        reactionUsersState.open(commentId: commentId, value: value)
                    },
                    onModerate: { action in
                        moderationController.perform(action)
                    }
                )
            }
            .padding(.bottom, ChogumiSpacing.xxxl)
        }
        .scrollIndicators(.hidden)
        .scrollEdgeEffectStyle(.soft, for: .top)
        .scrollEdgeEffectHidden(true, for: .bottom)
        .onScrollGeometryChange(for: HeroScrollMetrics.self) { geo in
            HeroScrollMetrics(offsetY: geo.contentOffset.y, topInset: geo.contentInsets.top)
        } action: { _, metrics in
            insetState.update(metrics: metrics, isRefreshing: isRefreshing)
            let scrolledY = metrics.offsetY + insetState.effectiveRestingTopInset
            let clampedScrolledY = min(scrolledY, MonoLayoutMetrics.heroStageRadialHeight)
            let currentScrolledY = backdropScrollOffset.scrolledY
            if clampedScrolledY == 0
                ? (currentScrolledY != 0)
                : (abs(clampedScrolledY - currentScrolledY) > HeroLayoutMetrics.scrollOffsetUpdateThreshold) {
                backdropScrollOffset.scrolledY = clampedScrolledY
            }
            titleTuck.update(
                progress: ChogumiScrollTuckTitleMetrics.progress(
                    scrollOffsetY: scrolledY,
                    threshold: MonoLayoutMetrics.heroInlineTitleScrollThreshold
                )
            )
        }
        .refreshable {
            isRefreshing = true
            defer { isRefreshing = false }
            await model.refreshAll()
        }
        .onChange(of: hero.portraitURL) { _, _ in
            resolvedPortraitPalette = nil
        }
        .background {
            MonoPinnedBackdropHost(
                scrollOffset: backdropScrollOffset,
                palette: activeAmbientPalette(for: hero)
            )
        }
        .chogumiCanvasBackground()
    }

    @ToolbarContentBuilder
    private var principalToolbarItem: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            if let hero = model.heroPresentation {
                Text(verbatim: hero.title)
                    .font(ChogumiTypography.navigationTitle)
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .lineLimit(1)
                    .chogumiScrollTuckTitle(model: titleTuck)
            } else {
                Color.clear
                    .frame(width: 1, height: 1)
                    .accessibilityHidden(true)
            }
        }
    }

    @ToolbarContentBuilder
    private var trailingOverflowToolbarItem: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                if let hero = model.heroPresentation {
                    if hero.showsInfoMenuAction {
                        Button {
                            model.isInfoboxSheetPresented = true
                        } label: {
                            SwiftUI.Label("资料详情", systemImage: "list.bullet.rectangle")
                        }
                    }

                    Button {
                        model.container.makeLoginGate().run {
                            navigation.onOpenCollectIndex(hero.collectIndexTarget)
                        }
                    } label: {
                        SwiftUI.Label("收入目录", systemImage: "folder.badge.plus")
                    }

                    Divider()
                }

                if let webShareURL {
                    ShareLink(item: webShareURL) {
                        SwiftUI.Label("分享", systemImage: "square.and.arrow.up")
                    }

                    Button {
                        openURL(webShareURL)
                    } label: {
                        SwiftUI.Label("在浏览器打开", systemImage: "safari")
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(.body, design: .default, weight: .semibold))
                    .accessibilityLabel(Text(verbatim: "更多操作"))
            }
        }
    }

    private func bottomCollectThumbBar(hero: MonoHeroPresentation) -> some View {
        HStack {
            Spacer(minLength: 0)

            GlassEffectContainer(spacing: ChogumiSpacing.sm) {
                MonoCollectThumbPillButton(
                    title: hero.collectButtonTitle,
                    isCollected: hero.isCollected,
                    isBusy: model.isMutatingCollect
                ) {
                    model.container.makeLoginGate().run {
                        model.toggleCollected()
                    }
                }
            }
            .sensoryFeedback(.impact(flexibility: .solid, intensity: 0.7), trigger: hero.isCollected)
        }
        .padding(.horizontal, ChogumiSpacing.lg)
        .padding(.top, ChogumiSpacing.xxs)
        .padding(.bottom, ChogumiSpacing.xs)
    }
}

private struct MonoTaskKey: Equatable {
    let type: MonoType
    let id: Int
}

@Observable
@MainActor
private final class MonoBackdropScrollOffsetModel {
    var scrolledY: CGFloat = 0
}

private struct MonoPinnedBackdropHost: View {
    let scrollOffset: MonoBackdropScrollOffsetModel
    let palette: CoverAmbientPalette

    var body: some View {
        let layout = MonoPresentation.backdropLayout(
            stageHeight: MonoLayoutMetrics.heroStageRadialHeight,
            scrolledY: scrollOffset.scrolledY
        )
        MonoAmbientStageBackdrop(
            palette: palette,
            stageHeight: layout.effectiveHeight
        )
        .offset(y: layout.offsetY)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .clipped()
        .ignoresSafeArea(edges: .top)
    }
}

// MARK: - 底部右对齐拇指区收藏胶囊按钮

private struct MonoCollectThumbPillButton: View {
    let title: String
    let isCollected: Bool
    let isBusy: Bool
    let action: @MainActor () -> Void

    var body: some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(ChogumiTypography.actionPrimary)
                .foregroundStyle(isCollected ? ChogumiColors.inkPrimary : Color.white)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, ChogumiSpacing.xl)
                .padding(.vertical, ChogumiSpacing.xs)
                .frame(minHeight: SubjectDetailMetrics.thumbDockHeight)
                .contentShape(.capsule)
                .modifier(
                    MonoCollectGlassSurfaceModifier(
                        isCollected: isCollected,
                        isEnabled: !isBusy
                    )
                )
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
        .opacity(isBusy ? ChogumiControlMetrics.disabledButtonOpacity : 1)
    }
}

private struct MonoCollectGlassSurfaceModifier: ViewModifier {
    let isCollected: Bool
    let isEnabled: Bool

    func body(content: Content) -> some View {
        if isCollected {
            content
                .glassEffect(.regular.interactive(isEnabled), in: .capsule)
        } else {
            content
                .glassEffect(.regular.tint(ChogumiColors.accent).interactive(isEnabled), in: .capsule)
        }
    }
}

// MARK: - SwiftUI Previews

#if DEBUG
#Preview("Mono - Character Crest Fallback") {
    let container = AppContainer()
    let details = MonoDetailsBo(
        id: 109_876,
        name: "ハイター",
        nameCn: "海塔",
        summary: "曾与勇者辛美尔、精灵魔法使芙莉莲、矮人战士艾泽一同讨伐魔王的僧侣。晚年收养了战火孤儿菲伦并委托芙莉莲指导她魔法。",
        image: nil,
        infobox: [
            SubjectInfoboxBo(key: "简体中文名", values: ["海塔"]),
            SubjectInfoboxBo(key: "性别", values: ["男"]),
            SubjectInfoboxBo(key: "生日", values: ["3月12日"]),
        ],
        collectCount: 1_612,
        isCollected: false
    )
    let works = [
        MonoWorkBo(
            id: 400_602,
            name: "葬送のフリーレン",
            nameCn: "葬送的芙莉莲",
            subjectType: .anime,
            ratingScore: 8.7,
            ratingTotal: 28_410,
            date: SubjectYearMonth(year: 2023, month: 9),
            role: .supporting,
            actors: [MonoPersonRefBo(id: 4990, name: "东地宏树")]
        ),
        MonoWorkBo(
            id: 304_025,
            name: "葬送のフリーレン",
            nameCn: "葬送的芙莉莲",
            subjectType: .book,
            ratingScore: 8.5,
            ratingTotal: 5_200,
            date: SubjectYearMonth(year: 2020, month: 4),
            role: .supporting
        ),
    ]
    let relations = [
        MonoRelationBo(id: 109_874, name: "フリーレン", nameCn: "芙莉莲", relation: "同伴"),
        MonoRelationBo(id: 109_875, name: "フェルン", nameCn: "菲伦", relation: "养女"),
        MonoRelationBo(id: 109_877, name: "ヒンメル", nameCn: "辛美尔", relation: "挚友"),
    ]
    let comments = [
        CommentThreadBo(
            anchor: CommentItemBo(
                id: 9001,
                mainId: 109_876,
                relatedId: 0,
                creatorId: 12,
                creatorNickname: "北方旅人",
                creatorUsername: "north_traveler",
                creatorAvatar: nil,
                content: "海塔与芙莉莲道别那段 [mask]女神大人的赞美[/mask] 每次重温都很动容。",
                createdAtMillis: 1_710_000_000_000,
                state: .normal
            )
        ),
    ]
    let previewModel = MonoViewModel(
        previewMonoType: .character,
        id: details.id,
        container: container,
        details: details,
        works: works,
        relations: relations,
        comments: comments,
        collectionMarks: CollectionMarks(types: [400_602: .doing])
    )
    NavigationStack {
        MonoScreen(previewModel: previewModel)
    }
    .preferredColorScheme(.dark)
}

#Preview("Mono - Voice Actor Person") {
    let container = AppContainer()
    let details = MonoDetailsBo(
        id: 7575,
        name: "種﨑敦美",
        nameCn: "种崎敦美",
        careers: ["seiyu", "artist"],
        summary: "日本女性配音员，出身于大分县，现属东京俳优生活协同组合。声线跨度极广，既能演绎沉静内敛的千年精灵，也能驾驭活泼灵动的孩童角色。",
        image: nil,
        infobox: [
            SubjectInfoboxBo(key: "简体中文名", values: ["种崎敦美"]),
            SubjectInfoboxBo(key: "生日", values: ["9月27日"]),
            SubjectInfoboxBo(key: "出身地", values: ["大分县"]),
            SubjectInfoboxBo(key: "所属事务所", values: ["俳协"]),
        ],
        collectCount: 9_240,
        isCollected: true
    )
    let works = [
        MonoWorkBo(
            id: 400_602,
            name: "葬送のフリーレン",
            nameCn: "葬送的芙莉莲",
            subjectType: .anime,
            ratingScore: 8.7,
            ratingTotal: 28_410,
            date: SubjectYearMonth(year: 2023, month: 9),
            positions: ["声优"]
        ),
        MonoWorkBo(
            id: 326_895,
            name: "SPY×FAMILY",
            nameCn: "间谍过家家",
            subjectType: .anime,
            ratingScore: 7.7,
            ratingTotal: 24_100,
            date: SubjectYearMonth(year: 2022, month: 4),
            positions: ["声优", "主题歌演出"]
        ),
        MonoWorkBo(
            id: 500_001,
            name: "Bonus Drama",
            nameCn: "广播剧特典",
            subjectType: .music,
            ratingScore: 9.4,
            ratingTotal: 18,
            date: SubjectYearMonth(year: 2024, month: 2),
            positions: ["艺术家"]
        ),
    ]
    let casts = [
        MonoCharacterRefBo(id: 109_874, name: "フリーレン", nameCn: "芙莉莲", subjectName: "葬送的芙莉莲"),
        MonoCharacterRefBo(id: 88_102, name: "Anya Forger", nameCn: "阿尼亚", subjectName: "间谍过家家"),
    ]
    let indexes = [
        IndexBo(
            id: 40_100,
            title: "令人印象深刻的实力派声优",
            total: 46,
            creator: UserBo(id: 8, username: "curator", nickname: "目录整理员")
        ),
    ]
    let previewModel = MonoViewModel(
        previewMonoType: .person,
        id: details.id,
        container: container,
        details: details,
        works: works,
        castItems: casts,
        knownCastRoles: [109_874: .main, 88_102: .main],
        indexes: indexes,
        collectionMarks: CollectionMarks(types: [400_602: .done])
    )
    NavigationStack {
        MonoScreen(previewModel: previewModel)
    }
    .preferredColorScheme(.dark)
}
#endif
