import ChogumiData
import ChogumiModel
import ChogumiNetwork
import ChogumiUI
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

// MARK: - 目录详情与管理页（纯粹详情顶栏 + 原生二元滑动开关 + 7 类真实形态 + 折叠式回复坞）

private struct IndexScrollMetrics: Equatable {
    let offsetY: CGFloat
    let contentHeightRounded: Int
}

struct IndexScreen: View {
    let indexId: Int
    let container: AppContainer
    let navigation: ReaderNavigationActions
    var onDeleted: (@MainActor () -> Void)? = nil

    @State private var model: IndexViewModel
    @State private var moderationController: CommentModerationController
    @State private var reactionUsersState = ReactionUsersState()
    @State private var floorExpansionStore = CommentFloorExpansionStore()
    @State private var floorAnchorController = ReaderFloorAnchorController()
    @State private var titleTuck = ChogumiScrollTuckModel()
    @State private var isConfirmingDelete = false
    @State private var linkSheetSourceID: ChogumiTransitionSourceID?
    @Namespace private var categoryUnderlineNamespace
    @Namespace private var sheetTransitionNamespace
    @Namespace private var replyDockNamespace

    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var linkSourceID: ChogumiTransitionSourceID {
        .sheetTrigger(surface: "index", id: "addLink")
    }

    private var reorderModeAnimation: Animation? {
        ChogumiMotion.resolved(ChogumiMotion.indicator, reducedMotion: reduceMotion)
    }

    private var stageCrossfadeAnimation: Animation? {
        ChogumiMotion.resolved(ChogumiMotion.stageCrossfade, reducedMotion: reduceMotion)
    }

    private var reorderBannerTransition: AnyTransition {
        reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity)
    }

    /// 目录拖拽重排会话激活态：在途写入（`model.isReordering`）期间保持 `.active` 与提示条稳定，不反复弹进弹出。
    private var isReorderSessionActive: Bool {
        model.isReorderMode
            && model.isOwn
            && model.activePane == .entries
            && model.displayedEntries.count > 1
    }

    init(
        indexId: Int,
        container: AppContainer,
        navigation: ReaderNavigationActions = .noop,
        onDeleted: (@MainActor () -> Void)? = nil
    ) {
        self.indexId = indexId
        self.container = container
        self.navigation = navigation
        self.onDeleted = onDeleted
        self._model = State(
            initialValue: IndexViewModel(indexId: indexId, container: container)
        )
        self._moderationController = State(initialValue: CommentModerationController(container: container))
    }

    #if DEBUG
    init(
        previewModel: IndexViewModel,
        navigation: ReaderNavigationActions = .noop,
        onDeleted: (@MainActor () -> Void)? = nil
    ) {
        self.indexId = previewModel.indexId
        self.container = previewModel.container
        self.navigation = navigation
        self.onDeleted = onDeleted
        self._model = State(initialValue: previewModel)
        self._moderationController = State(initialValue: CommentModerationController(container: previewModel.container))
    }
    #endif

    var body: some View {
        ZStack {
            switch model.detailsLoad {
            case .pending where model.details == nil:
                indexSkeletonStage

            case .failed(let failure) where model.details == nil:
                PageStateScrollStage(
                    canvasColor: ChogumiColors.canvas,
                    onRefresh: { await model.reloadAll() }
                ) {
                    PageStatusView(
                        state: resolvePageFailure(from: failure) as PageState<Never>,
                        onPrimaryAction: { model.triggerInitialLoad() }
                    )
                }

            default:
                if let details = model.details {
                    indexContentStage(details: details)
                } else {
                    indexSkeletonStage
                }
            }
        }
        .chogumiCanvasBackground()
        .navigationTitle(
            Text(verbatim: ChogumiNavigationTitlePolicy.resolve(model.details?.title, fallback: "目录详情"))
        )
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                if let title = model.details?.title {
                    Text(verbatim: title)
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

            if model.canToggleCollection {
                ToolbarItem(placement: .topBarTrailing) {
                    collectCountToolbarButton
                }
            }

            ToolbarItem(placement: .topBarTrailing) {
                indexMoreMenu
            }
        }
        .sheet(
            item: $model.editorDraft,
            onDismiss: {
                if model.editorDraft == nil {
                    model.closeEditor()
                }
            }
        ) { initialDraft in
            IndexEditorSheet(
                draft: Binding.chogumiUnwrapped($model.editorDraft, fallback: initialDraft),
                remainingQuota: model.remainingEditQuota,
                onSave: { model.saveEditor() },
                onCancel: { model.closeEditor() }
            )
            .interactiveDismissDisabled(model.editorDraft?.isSaving == true)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .sheet(
            item: $model.entryCommentDraft,
            onDismiss: {
                if model.entryCommentDraft == nil {
                    model.closeEntryComment()
                }
            }
        ) { initialDraft in
            IndexEntryCommentSheet(
                draft: Binding.chogumiUnwrapped($model.entryCommentDraft, fallback: initialDraft),
                onSave: { model.saveEntryComment() },
                onCancel: { model.closeEntryComment() }
            )
            .interactiveDismissDisabled(model.entryCommentDraft?.isSaving == true)
            .presentationDetents([.medium])
            .presentationDragIndicator(.visible)
        }
        .sheet(
            item: $model.linkDraft,
            onDismiss: {
                linkSheetSourceID = nil
                if model.linkDraft == nil {
                    model.closeLinkSheet()
                }
            }
        ) { initialDraft in
            IndexLinkSheet(
                draft: Binding.chogumiUnwrapped($model.linkDraft, fallback: initialDraft),
                remainingQuota: model.remainingEditQuota,
                onSubmit: { model.submitLink() },
                onCancel: { model.closeLinkSheet() }
            )
            .interactiveDismissDisabled(model.linkDraft?.isAdding == true)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            .chogumiAnchoredSheetTransition(
                sourceID: linkSheetSourceID,
                in: sheetTransitionNamespace
            )
        }
        .collectionEditSheet(
            target: $model.activeCollectionEditTarget,
            container: container
        )
        .commentModerationHost(controller: moderationController, container: container)
        .commentReactionUsersHost(
            state: reactionUsersState,
            threads: model.commentsLoad.valueOrNil ?? [],
            container: container,
            onOpenUser: navigation.onOpenUser
        )
        .onChange(of: container.sessionState) { _, _ in
            model.handleSessionChange()
        }
        .onChange(of: indexId) { _, _ in
            titleTuck.update(progress: 0)
        }
        .onChange(of: model.activePane) { _, nextPane in
            floorAnchorController.cancel()
            if nextPane != .entries, model.isReorderMode {
                withAnimation(reorderModeAnimation) {
                    model.isReorderMode = false
                }
            }
        }
        .onChange(of: model.commentSort) { _, _ in
            floorAnchorController.cancel()
        }
        .onChange(of: model.commentCreatorOnly) { _, _ in
            floorAnchorController.cancel()
        }
        .task(id: indexId) {
            model.startIfNeeded()
        }
        .onDisappear {
            floorAnchorController.cancel()
            model.flushDraftsOnDisappear()
        }
    }

    // MARK: - 顶栏收藏数与更多菜单

    private var collectCountToolbarButton: some View {
        Button {
            model.toggleCollect()
        } label: {
            HStack(spacing: ChogumiSpacing.xxs) {
                Image(systemName: model.isCollected ? "bookmark.fill" : "bookmark")
                    .font(ChogumiTypography.actionSecondary)
                    .foregroundStyle(model.isCollected ? ChogumiColors.accent : ChogumiColors.inkPrimary)

                if model.collectCount > 0 {
                    Text(verbatim: String(model.collectCount))
                        .font(ChogumiTypography.numericBadge)
                        .foregroundStyle(model.isCollected ? ChogumiColors.accent : ChogumiColors.inkSecondary)
                        .contentTransition(.numericText(value: Double(model.collectCount)))
                }
            }
            .padding(.horizontal, ChogumiSpacing.xxs)
            .frame(minHeight: ChogumiControlMetrics.circularIconSide)
            .contentShape(.capsule)
        }
        .disabled(model.isMutatingCollect)
        .accessibilityLabel(Text(verbatim: model.isCollected ? "取消收藏目录" : "收藏目录"))
        .sensoryFeedback(.selection, trigger: model.isCollected)
    }

    private var indexMoreMenu: some View {
        Menu {
            if model.isOwn {
                Button {
                    model.openEditor()
                } label: {
                    SwiftUI.Label {
                        Text(verbatim: "编辑目录")
                    } icon: {
                        Image(systemName: "pencil")
                    }
                }

                Button {
                    linkSheetSourceID = nil
                    openLinkSheetFromClipboard()
                } label: {
                    SwiftUI.Label {
                        Text(verbatim: "收录链接")
                    } icon: {
                        Image(systemName: "link.badge.plus")
                    }
                }

                if model.activePane == .entries,
                   model.displayedEntries.count > 1,
                   model.canReorder || model.isReorderMode {
                    Button {
                        withAnimation(reorderModeAnimation) {
                            model.isReorderMode.toggle()
                        }
                    } label: {
                        SwiftUI.Label {
                            Text(verbatim: model.isReorderMode ? "完成排序" : "调整顺序")
                        } icon: {
                            Image(systemName: "line.3.horizontal")
                        }
                    }
                }

                Divider()
            }

            if let webURL = model.webURL {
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

            if model.isOwn {
                Divider()

                Button(role: .destructive) {
                    isConfirmingDelete = true
                } label: {
                    SwiftUI.Label {
                        Text(verbatim: "删除目录")
                    } icon: {
                        Image(systemName: "trash")
                    }
                }
                .disabled(model.isDeletingIndex)
            }
        } label: {
            Image(systemName: "ellipsis")
        }
        .accessibilityLabel(Text(verbatim: "更多操作"))
        .confirmationDialog(
            "删除这个目录？",
            isPresented: $isConfirmingDelete,
            titleVisibility: .visible
        ) {
            Button("删除目录", role: .destructive) {
                model.deleteIndex {
                    onDeleted?()
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text(verbatim: "删除「\(model.details?.title ?? "此目录")」后无法恢复。")
        }
    }

    // MARK: - 主内容区（单一持久 List 承载抬头、二元滑块、收录流与留言流，零卸载零白闪）

    private func indexContentStage(details: IndexDetailsBo) -> some View {
        let displayed = model.displayedEntries
        let reading = model.commentReading
        let activeEditMode: EditMode = isReorderSessionActive ? .active : .inactive
        let hasBottomDock = (model.activePane == .entries && model.isOwn) || model.activePane == .comments

        return ScrollViewReader { proxy in
            List {
                sharedHeaderSection(details: details)

                switch model.activePane {
                case .entries:
                    entriesBodySection(displayed: displayed)
                        .id(model.selectedCategory)
                        .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
                case .comments:
                    commentsBodySection(details: details, reading: reading, proxy: proxy)
                        .id(IndexPane.comments)
                        .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.editMode, .constant(activeEditMode))
            .animation(reorderModeAnimation, value: activeEditMode)
            .animation(stageCrossfadeAnimation, value: model.activePane)
            .animation(stageCrossfadeAnimation, value: model.selectedCategory)
            .animation(stageCrossfadeAnimation, value: model.entriesList.isLoading)
            .environment(\.readerFloorAnchorController, floorAnchorController)
            .onScrollPhaseChange { _, newPhase, _ in
                floorAnchorController.handleScrollPhaseChanged(newPhase)
            }
            .onScrollGeometryChange(for: IndexScrollMetrics.self) { geometry in
                let offsetY = geometry.contentOffset.y + geometry.contentInsets.top
                let height = geometry.contentSize.height
                return IndexScrollMetrics(
                    offsetY: offsetY,
                    contentHeightRounded: height.isFinite ? Int(height.rounded()) : 0
                )
            } action: { previousMetrics, nextMetrics in
                titleTuck.update(
                    progress: ChogumiScrollTuckTitleMetrics.progress(
                        scrollOffsetY: nextMetrics.offsetY,
                        threshold: ReaderLayoutMetrics.indexMastheadCollapseThreshold
                    )
                )
                if previousMetrics.contentHeightRounded != nextMetrics.contentHeightRounded {
                    floorAnchorController.handleContentHeightChanged(
                        CGFloat(nextMetrics.contentHeightRounded),
                        previousHeight: CGFloat(previousMetrics.contentHeightRounded),
                        proxy: proxy
                    )
                }
            }
            .scrollEdgeEffectStyle(.soft, for: .top)
            .scrollEdgeEffectHidden(true, for: .bottom)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                ZStack(alignment: .bottomTrailing) {
                    switch model.activePane {
                    case .entries:
                        if model.isOwn {
                            ownIndexFloatingAddLinkDock
                                .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
                        }
                    case .comments:
                        ChogumiReplyThumbDock(
                            composer: model.composerStore,
                            jumpReturnTitle: model.quoteJumpState.returnPillTitle,
                            zoomNamespace: replyDockNamespace,
                            container: container,
                            onOpenComposer: {
                                floorAnchorController.cancel()
                            },
                            onJumpReturn: {
                                guard let originId = model.quoteJumpState.consumeReturn() else { return }
                                scrollToCommentPost(originId, proxy: proxy, reading: reading)
                            }
                        )
                        .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
                    }
                }
                .animation(stageCrossfadeAnimation, value: model.activePane)
            }
            .ignoresSafeArea(.keyboard, edges: .bottom)
            .chogumiNoticeBottomInset(
                hasBottomDock
                    ? ReaderLayoutMetrics.replyDockNoticeExtraInset
                    : ChogumiControlMetrics.noticeDefaultBottomInset
            )
            .chogumiCanvasBackground()
            .refreshable {
                await model.reloadAll()
            }
        }
        .chogumiReplyComposerSheet(
            composer: model.composerStore,
            placeholder: "写下目录留言或推荐建议…支持 BBCode 与表情",
            navigationTitle: "发表目录留言",
            zoomNamespace: replyDockNamespace,
            container: container,
            onDraftTextChanged: { text in
                model.handleDraftTextChanged(text)
            },
            onClearReplyTarget: {
                model.selectReplyTarget(nil)
            },
            onSubmit: {
                model.requestSubmitCommentReply()
            },
            isTurnstilePresented: $model.isTurnstilePresented,
            onTurnstileVerified: { token in
                model.completeTurnstile(token: token)
            },
            onTurnstileCancel: {
                model.cancelTurnstile()
            }
        )
    }

    @ViewBuilder
    private func sharedHeaderSection(details: IndexDetailsBo) -> some View {
        let showCategoryTabs = IndexDetailsPresentation.shouldShowCategoryTabs(for: details)
        let subtypeParts = model.selectedCategory == .subject
            ? IndexDetailsPresentation.subjectSubtypeParts(from: details)
            : []

        Section {
            indexMasthead(details: details)
                .listRowInsets(EdgeInsets(top: ChogumiSpacing.sm, leading: ChogumiReadingMetrics.horizontalMargin, bottom: ChogumiSpacing.sm, trailing: ChogumiReadingMetrics.horizontalMargin))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .moveDisabled(true)
                .deleteDisabled(true)

            paneControlRow(details: details)
                .listRowInsets(EdgeInsets(top: ChogumiSpacing.xs, leading: ChogumiReadingMetrics.horizontalMargin, bottom: ChogumiSpacing.xs, trailing: ChogumiReadingMetrics.horizontalMargin))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .moveDisabled(true)
                .deleteDisabled(true)

            switch model.activePane {
            case .entries:
                if showCategoryTabs || !subtypeParts.isEmpty {
                    VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                        if showCategoryTabs {
                            categoryTabsBar(details: details)
                        }

                        if !subtypeParts.isEmpty {
                            MetaText(
                                subtypeParts,
                                font: ChogumiTypography.meta.monospacedDigit(),
                                color: ChogumiColors.inkSecondary,
                                lineLimit: 1
                            )
                            .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
                        }
                    }
                    .listRowInsets(EdgeInsets(top: ChogumiSpacing.xxs, leading: ChogumiReadingMetrics.horizontalMargin, bottom: ChogumiSpacing.xs, trailing: ChogumiReadingMetrics.horizontalMargin))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .moveDisabled(true)
                    .deleteDisabled(true)
                    .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
                }

                if isReorderSessionActive {
                    HStack(spacing: ChogumiSpacing.xs) {
                        Text(verbatim: "拖动右侧手柄即可调整收录顺序")
                            .font(ChogumiTypography.meta)
                            .foregroundStyle(ChogumiColors.inkSecondary)
                        if model.isReordering {
                            ProgressView()
                                .controlSize(.small)
                                .accessibilityLabel(Text(verbatim: "正在保存排序"))
                        }
                        Spacer(minLength: 0)
                        Button {
                            withAnimation(reorderModeAnimation) {
                                model.isReorderMode = false
                            }
                        } label: {
                            Text(verbatim: "完成")
                                .font(ChogumiTypography.badge.weight(.semibold))
                                .foregroundStyle(ChogumiColors.onAccent)
                                .padding(.horizontal, ChogumiSpacing.sm)
                                .padding(.vertical, ChogumiSpacing.xxs)
                                .background(ChogumiColors.accent, in: .capsule)
                        }
                        .buttonStyle(.plain)
                    }
                    .listRowInsets(EdgeInsets(top: ChogumiSpacing.xxs, leading: ChogumiReadingMetrics.horizontalMargin, bottom: ChogumiSpacing.xs, trailing: ChogumiReadingMetrics.horizontalMargin))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .moveDisabled(true)
                    .deleteDisabled(true)
                    .transition(reorderBannerTransition)
                }

            case .comments:
                if model.commentCreatorOnly {
                    HStack {
                        Button {
                            withAnimation(stageCrossfadeAnimation) {
                                model.commentCreatorOnly = false
                            }
                        } label: {
                            HStack(spacing: ChogumiSpacing.xxs) {
                                Text(verbatim: "只看创建者")
                                    .font(ChogumiTypography.badge)
                                Image(systemName: "xmark")
                                    .font(ChogumiTypography.badge)
                                    .accessibilityHidden(true)
                            }
                            .foregroundStyle(ChogumiColors.accent)
                            .padding(.horizontal, ChogumiSpacing.xs)
                            .padding(.vertical, ChogumiSpacing.xxs)
                            .background(ChogumiColors.accentSoft, in: .capsule)
                        }
                        .buttonStyle(.plain)
                        Spacer(minLength: 0)
                    }
                    .listRowInsets(EdgeInsets(top: 0, leading: ChogumiReadingMetrics.horizontalMargin, bottom: ChogumiSpacing.xs, trailing: ChogumiReadingMetrics.horizontalMargin))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .moveDisabled(true)
                    .deleteDisabled(true)
                    .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
                }

                ChogumiCommentFloorDivider()
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .moveDisabled(true)
                    .deleteDisabled(true)
                    .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
            }
        }
    }

    @ViewBuilder
    private func entriesBodySection(displayed: [IndexEntryBo]) -> some View {
        Section {
            if model.isRatingPendingFullLoad, let loadAllError = model.entriesList.loadMoreError {
                SectionFailureView(failure: loadAllError) {
                    model.retryLoadAllEntries()
                }
                .listRowInsets(EdgeInsets(top: ChogumiSpacing.sm, leading: ChogumiReadingMetrics.horizontalMargin, bottom: ChogumiSpacing.sm, trailing: ChogumiReadingMetrics.horizontalMargin))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .moveDisabled(true)
                .deleteDisabled(true)
            } else if model.entriesList.isLoading || model.isRatingPendingFullLoad {
                ForEach(0..<ReaderLayoutMetrics.indexSkeletonCardCount, id: \.self) { _ in
                    indexEntrySkeletonCard
                        .listRowInsets(EdgeInsets(top: ChogumiSpacing.xxs, leading: ChogumiReadingMetrics.horizontalMargin, bottom: ChogumiSpacing.xxs, trailing: ChogumiReadingMetrics.horizontalMargin))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .moveDisabled(true)
                        .deleteDisabled(true)
                }
            } else if let error = model.entriesList.error {
                SectionFailureView(failure: error) {
                    model.retryEntries()
                }
                .listRowInsets(EdgeInsets(top: ChogumiSpacing.sm, leading: ChogumiReadingMetrics.horizontalMargin, bottom: ChogumiSpacing.sm, trailing: ChogumiReadingMetrics.horizontalMargin))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .moveDisabled(true)
                .deleteDisabled(true)
            } else if model.entriesList.isConfirmedEmpty {
                EmptyWireframeView(
                    style: .list,
                    title: "暂无收录条目",
                    message: model.isOwn
                        ? "轻点右下角「收录链接」，将作品、角色、人物、章节或帖子收进目录。"
                        : "这个分类下暂时还没有收录内容。"
                )
                .listRowInsets(EdgeInsets(top: ChogumiSpacing.lg, leading: ChogumiReadingMetrics.horizontalMargin, bottom: ChogumiSpacing.lg, trailing: ChogumiReadingMetrics.horizontalMargin))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .moveDisabled(true)
                .deleteDisabled(true)
            } else {
                entriesRows(displayed: displayed)
                let list = model.entriesList
                if list.isLoadingMore || list.loadMoreError != nil || (list.hasMore && displayed.isEmpty) {
                    ChogumiPaginationFooter(list: list, automaticallyLoads: false) {
                        if model.needsAllEntries {
                            model.retryLoadAllEntries()
                        } else {
                            model.loadMoreEntries()
                        }
                    }
                    .listRowInsets(EdgeInsets(top: ChogumiSpacing.xs, leading: ChogumiReadingMetrics.horizontalMargin, bottom: ChogumiSpacing.xs, trailing: ChogumiReadingMetrics.horizontalMargin))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .moveDisabled(true)
                    .deleteDisabled(true)
                }
            }
        }
    }

    @ViewBuilder
    private func entriesRows(displayed: [IndexEntryBo]) -> some View {
        let onMoveHandler: ((IndexSet, Int) -> Void)? = (model.isReorderMode && model.canReorder)
            ? { source, destination in
                model.moveEntries(from: source, to: destination)
            }
            : nil

        ForEach(Array(displayed.enumerated()), id: \.element.id) { index, entry in
            IndexEntryCardRow(
                entry: entry,
                rankLabel: IndexDetailsPresentation.rankLabel(for: index),
                isOwn: model.isOwn,
                isReorderMode: model.isReorderMode,
                marks: model.collectionMarks,
                features: model.features,
                origin: model.markOrigin,
                container: container,
                onTap: {
                    let displayName = entry.displayName
                    switch entry.category {
                    case .subject:
                        SubjectCoverHintCache.shared.record(
                            subjectId: entry.targetId,
                            coverURL: entry.cover,
                            displayName: displayName
                        )
                        navigation.openSubject(id: entry.targetId)
                    case .character:
                        MonoPortraitHintCache.shared.record(
                            type: .character,
                            id: entry.targetId,
                            portraitURL: entry.cover,
                            name: displayName
                        )
                        navigation.openMono(type: .character, id: entry.targetId)
                    case .person:
                        MonoPortraitHintCache.shared.record(
                            type: .person,
                            id: entry.targetId,
                            portraitURL: entry.cover,
                            name: displayName
                        )
                        navigation.openMono(type: .person, id: entry.targetId)
                    default:
                        navigation.dispatch(IndexDetailsPresentation.route(for: entry))
                    }
                },
                onEditCollection: {
                    model.activeCollectionEditTarget = CollectionEditTarget(id: entry.targetId)
                },
                onEditComment: {
                    model.openEntryComment(entry)
                },
                onRemove: {
                    model.removeEntry(entry)
                }
            )
            .listRowInsets(EdgeInsets(top: ChogumiSpacing.xxs, leading: ChogumiReadingMetrics.horizontalMargin, bottom: ChogumiSpacing.xxs, trailing: ChogumiReadingMetrics.horizontalMargin))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .deleteDisabled(true)
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                if model.isOwn, !model.isReorderMode {
                    Button(role: .destructive) {
                        model.removeEntry(entry)
                    } label: {
                        SwiftUI.Label {
                            Text(verbatim: "移出")
                        } icon: {
                            Image(systemName: "trash")
                        }
                    }

                    Button {
                        model.openEntryComment(entry)
                    } label: {
                        SwiftUI.Label {
                            Text(verbatim: "评语")
                        } icon: {
                            Image(systemName: "pencil")
                        }
                    }
                    .tint(ChogumiColors.accent)
                }
            }
            .onAppear {
                if index >= max(0, displayed.count - 4),
                   model.hasMoreEntries, !model.needsAllEntries, model.entriesList.loadMoreError == nil {
                    model.loadMoreEntries()
                }
            }
        }
        .onMove(perform: onMoveHandler)
    }

    @ViewBuilder
    private func commentsBodySection(
        details: IndexDetailsBo,
        reading: FloorReading,
        proxy: ScrollViewProxy
    ) -> some View {
        let activeHighlightPostId = model.quoteJumpState.highlightedPostId

        Section {
            switch model.commentsLoad {
            case .pending:
                ChogumiCommentFloorSkeletonListView(count: 4)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .moveDisabled(true)
                    .deleteDisabled(true)

            case .failed(let failure):
                SectionFailureView(failure: failure) {
                    model.triggerCommentsLoad()
                }
                .listRowInsets(EdgeInsets(top: ChogumiSpacing.sm, leading: ChogumiReadingMetrics.horizontalMargin, bottom: ChogumiSpacing.sm, trailing: ChogumiReadingMetrics.horizontalMargin))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .moveDisabled(true)
                .deleteDisabled(true)

            case .ready:
                if model.blockedUsers == nil {
                    ChogumiCommentFloorSkeletonListView(count: 4)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .moveDisabled(true)
                        .deleteDisabled(true)
                } else if reading.floors.isEmpty {
                    EmptyWireframeView(
                        style: .list,
                        title: model.commentCreatorOnly ? "创建者暂未留言" : "还没有人留言",
                        message: model.commentCreatorOnly
                            ? "关闭「只看创建者」即可浏览全部目录留言。"
                            : "轻点右下角按钮，向目录创建者留下第一条建议或感言。"
                    )
                    .listRowInsets(EdgeInsets(top: ChogumiSpacing.lg, leading: ChogumiReadingMetrics.horizontalMargin, bottom: ChogumiSpacing.lg, trailing: ChogumiReadingMetrics.horizontalMargin))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .moveDisabled(true)
                    .deleteDisabled(true)
                } else {
                    let firstFloorAnchorId = reading.floors.first?.thread.anchor.id
                    ForEach(reading.floors, id: \.thread.anchor.id) { floor in
                        VStack(alignment: .leading, spacing: 0) {
                            if floor.thread.anchor.id != firstFloorAnchorId {
                                ChogumiCommentFloorDivider()
                            }

                            ChogumiCommentFloorView(
                                thread: floor.thread,
                                contentKeyPrefix: "index-comment-\(String(indexId))",
                                opCreatorId: (details.creator?.id ?? 0) > 0 ? details.creator?.id : nil,
                                opBadgeTitle: "创建者",
                                floorNumber: floor.number,
                                highlightedPostId: activeHighlightPostId,
                                allowedReactions: reactionsOf(surface: model.surface),
                                isReplyDisabled: model.composerStore.isSending,
                                quoteTargets: reading.quoteTargets,
                                onQuoteTapWithOrigin: { targetPostId, originPostId, originFloor in
                                    model.quoteJumpState.jump(
                                        from: originPostId,
                                        originFloorLabel: originFloor,
                                        to: targetPostId
                                    )
                                    scrollToCommentPost(targetPostId, proxy: proxy, reading: reading)
                                },
                                expansionStore: floorExpansionStore,
                                container: container,
                                onOpenUser: navigation.onOpenUser,
                                onRoute: { route in
                                    navigation.dispatch(route)
                                },
                                onOpenExternalURL: navigation.onOpenExternalURL,
                                onReply: { item in
                                    floorAnchorController.cancel()
                                    let author = userDisplayNameOf(
                                        username: item.creatorUsername,
                                        nickname: item.creatorNickname,
                                        uid: item.creatorId
                                    )
                                    model.selectReplyTarget(
                                        ReaderReplyTarget(
                                            postId: item.id,
                                            replyToId: floor.thread.anchor.id,
                                            floorLabel: "#\(String(floor.number))",
                                            authorName: author,
                                            rawQuoteContent: item.content
                                        )
                                    )
                                },
                                onShowReactionUsers: { commentId, value in
                                    reactionUsersState.open(commentId: commentId, value: value)
                                },
                                webURL: { item in
                                    BgmWeb.floorURL(
                                        surface: model.surface,
                                        postId: item.id,
                                        isPost: false
                                    ).flatMap(URL.init(string:))
                                },
                                surface: model.surface,
                                onModerate: { action in
                                    moderationController.perform(action)
                                }
                            )
                        }
                        .id(floor.thread.anchor.id)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .moveDisabled(true)
                        .deleteDisabled(true)
                    }
                }
            }
        }
    }

    // MARK: - 头部、二元滑块与分类下划线标签栏

    private func indexMasthead(details: IndexDetailsBo) -> some View {
        let updatedText = ChogumiTextFormatting.relativeTimeText(
            millis: details.updatedAtMillis > 0 ? details.updatedAtMillis : details.createdAtMillis,
            nowMillis: container.appTime.nowMillis,
            timeZone: BangumiSite.displayTimeZone
        )

        return VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
            if details.isPrivate {
                HStack(spacing: ChogumiSpacing.xxs) {
                    Image(systemName: "lock.fill")
                        .font(.system(.caption2, design: .default, weight: .semibold))
                        .accessibilityHidden(true)
                    Text(verbatim: "仅自己可见")
                        .font(ChogumiTypography.badge)
                }
                .foregroundStyle(ChogumiColors.inkSecondary)
                .padding(.horizontal, ChogumiSpacing.xs)
                .padding(.vertical, ChogumiSpacing.xxs)
                .background(ChogumiColors.surface, in: .capsule)
            }

            Text(verbatim: details.title)
                .font(ChogumiTypography.pageTitle)
                .foregroundStyle(ChogumiColors.inkPrimary)
                .fixedSize(horizontal: false, vertical: true)

            if let creator = details.creator {
                let userKey = userKeyOf(username: creator.username, uid: creator.id)
                Button {
                    navigation.onOpenUser(userKey)
                } label: {
                    HStack(spacing: ChogumiSpacing.xs) {
                        MonoCircularAvatarView(
                            rawURL: creator.avatarURL,
                            name: creator.displayName,
                            seed: creator.id,
                            size: ReaderLayoutMetrics.indexCreatorAvatarSize
                        )

                        Text(verbatim: creator.displayName)
                            .font(ChogumiTypography.badge.weight(.semibold))
                            .foregroundStyle(ChogumiColors.inkPrimary)
                            .lineLimit(1)

                        if !updatedText.isEmpty {
                            Text(verbatim: "更新于 \(updatedText)")
                                .font(ChogumiTypography.meta)
                                .foregroundStyle(ChogumiColors.inkSecondary)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }

                        Spacer(minLength: 0)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            } else if !updatedText.isEmpty {
                Text(verbatim: "更新于 \(updatedText)")
                    .font(ChogumiTypography.meta)
                    .foregroundStyle(ChogumiColors.inkSecondary)
            }

            let trimmedDesc = details.description.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedDesc.isEmpty {
                CollapsibleTextBlock(
                    text: trimmedDesc,
                    collapsedLineLimit: 4,
                    rendersBBCode: true,
                    onResolveURLRoute: { url in
                        BgmWeb.parseInAppRoute(url.absoluteString)
                    }
                )
                .padding(.top, ChogumiSpacing.xxs)
            }
        }
    }

    private func paneControlRow(details: IndexDetailsBo) -> some View {
        let showsSort = IndexDetailsPresentation.showsSortControl(
            pane: model.activePane,
            category: model.selectedCategory,
            features: model.features
        )
        let showsTrailingControl = showsSort || (model.activePane == .entries && model.canReorder && model.displayedEntries.count > 1)

        return HStack(alignment: .center, spacing: ChogumiSpacing.sm) {
            ChogumiBinarySlidingSwitch(
                leading: IndexPane.entries,
                trailing: IndexPane.comments,
                selection: $model.activePane,
                title: \.title,
                count: { pane in
                    switch pane {
                    case .entries:
                        model.totalEntriesCount > 0 ? model.totalEntriesCount : nil
                    case .comments:
                        model.totalCommentsCount > 0 ? model.totalCommentsCount : nil
                    }
                }
            )
            .fixedSize(horizontal: true, vertical: false)

            Spacer(minLength: 0)

            ZStack {
                if showsTrailingControl {
                    contextualSortMenu
                        .id(model.activePane)
                        .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
                }
            }
            .animation(stageCrossfadeAnimation, value: model.activePane)
        }
    }

    @ViewBuilder
    private var contextualSortMenu: some View {
        switch model.activePane {
        case .entries:
            let options = indexEntrySortOptions(
                category: model.selectedCategory,
                publicRatings: model.features.publicRatings
            )
            Menu {
                if options.count > 1 {
                    Section("收录排序") {
                        ForEach(options, id: \.self) { option in
                            Button {
                                withAnimation(stageCrossfadeAnimation) {
                                    model.selectEntrySort(option)
                                }
                            } label: {
                                if model.entrySort == option {
                                    SwiftUI.Label {
                                        Text(verbatim: CommunityDisplayText.label(for: option))
                                    } icon: {
                                        Image(systemName: "checkmark")
                                    }
                                } else {
                                    Text(verbatim: CommunityDisplayText.label(for: option))
                                }
                            }
                        }
                    }
                }

                if model.canReorder, model.displayedEntries.count > 1 {
                    if options.count > 1 {
                        Divider()
                    }
                    Button {
                        withAnimation(reorderModeAnimation) {
                            model.isReorderMode.toggle()
                        }
                    } label: {
                        SwiftUI.Label {
                            Text(verbatim: model.isReorderMode ? "完成排序" : "拖拽调整顺序")
                        } icon: {
                            Image(systemName: "line.3.horizontal")
                        }
                    }
                }
            } label: {
                Image(systemName: "arrow.up.arrow.down")
                    .font(ChogumiTypography.actionSecondary)
                    .foregroundStyle(
                        (model.entrySort != .order || model.isReorderMode)
                            ? ChogumiColors.accent
                            : ChogumiColors.inkSecondary
                    )
                    .frame(
                        width: ReaderLayoutMetrics.indexBinarySegmentHeight,
                        height: ReaderLayoutMetrics.indexBinarySegmentHeight
                    )
                    .background(ChogumiColors.surface, in: .circle)
                    .overlay {
                        Circle()
                            .strokeBorder(
                                ChogumiColors.strokeSubtle,
                                lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                            )
                    }
            }
            .accessibilityLabel(Text(verbatim: "排序与调整顺序"))

        case .comments:
            Menu {
                Section("留言排序") {
                    ForEach(TopicSort.allCases, id: \.self) { option in
                        Button {
                            withAnimation(stageCrossfadeAnimation) {
                                model.commentSort = option
                            }
                        } label: {
                            if model.commentSort == option {
                                SwiftUI.Label {
                                    Text(verbatim: CommunityDisplayText.label(for: option))
                                } icon: {
                                    Image(systemName: "checkmark")
                                }
                            } else {
                                Text(verbatim: CommunityDisplayText.label(for: option))
                            }
                        }
                    }
                }

                Divider()

                Button {
                    withAnimation(stageCrossfadeAnimation) {
                        model.commentCreatorOnly.toggle()
                    }
                } label: {
                    if model.commentCreatorOnly {
                        SwiftUI.Label {
                            Text(verbatim: "只看创建者")
                        } icon: {
                            Image(systemName: "checkmark")
                        }
                    } else {
                        Text(verbatim: "只看创建者")
                    }
                }
            } label: {
                Image(systemName: "arrow.up.arrow.down")
                    .font(ChogumiTypography.actionSecondary)
                    .foregroundStyle(
                        (model.commentSort != .floor || model.commentCreatorOnly)
                            ? ChogumiColors.accent
                            : ChogumiColors.inkSecondary
                    )
                    .frame(
                        width: ReaderLayoutMetrics.indexBinarySegmentHeight,
                        height: ReaderLayoutMetrics.indexBinarySegmentHeight
                    )
                    .background(ChogumiColors.surface, in: .circle)
                    .overlay {
                        Circle()
                            .strokeBorder(
                                ChogumiColors.strokeSubtle,
                                lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                            )
                    }
            }
            .accessibilityLabel(Text(verbatim: "留言排序与筛选"))
        }
    }

    private func categoryTabsBar(details: IndexDetailsBo) -> some View {
        let visible = IndexDetailsPresentation.visibleCategories(from: details)

        return ScrollView(.horizontal) {
            HStack(spacing: ChogumiSpacing.md) {
                ForEach(visible, id: \.category) { entry in
                    let isSelected = model.selectedCategory == entry.category
                    let categoryLabel = CommunityDisplayText.label(for: entry.category)
                    Button {
                        model.selectCategory(entry.category)
                    } label: {
                        VStack(spacing: ChogumiSpacing.xxs) {
                            HStack(spacing: ChogumiSpacing.xxs) {
                                Text(verbatim: categoryLabel)
                                    .font(ChogumiTypography.actionSecondary)
                                    .fontWeight(.semibold)
                                    .lineLimit(1)
                                    .hidden()
                                    .overlay {
                                        Text(verbatim: categoryLabel)
                                            .font(ChogumiTypography.actionSecondary)
                                            .fontWeight(isSelected ? .semibold : .regular)
                                            .lineLimit(1)
                                    }

                                Text(verbatim: String(entry.count))
                                    .font(ChogumiTypography.numericBadge)
                                    .opacity(isSelected ? 0.85 : 0.65)
                                    .lineLimit(1)
                            }
                            .foregroundStyle(isSelected ? ChogumiColors.inkPrimary : ChogumiColors.inkSecondary)

                            Group {
                                if isSelected {
                                    if !reduceMotion {
                                        Capsule()
                                            .fill(ChogumiColors.accent)
                                            .matchedGeometryEffect(id: "index-cat-underline", in: categoryUnderlineNamespace)
                                    } else {
                                        Capsule()
                                            .fill(ChogumiColors.accent)
                                    }
                                } else {
                                    Color.clear
                                }
                            }
                            .frame(height: ReaderLayoutMetrics.indexCategoryUnderlineHeight)
                        }
                        .padding(.top, ChogumiSpacing.xxs)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .animation(
                ChogumiMotion.resolved(ChogumiMotion.indicatorSpring, reducedMotion: reduceMotion),
                value: model.selectedCategory
            )
        }
        .scrollIndicators(.hidden)
        .scrollEdgeEffectHidden(true, for: .all)
    }

    // MARK: - 自己的目录右下角液态玻璃「收录链接」浮动钮

    private var ownIndexFloatingAddLinkDock: some View {
        HStack {
            Spacer(minLength: 0)
            Button {
                linkSheetSourceID = linkSourceID
                openLinkSheetFromClipboard()
            } label: {
                HStack(spacing: ChogumiSpacing.xs) {
                    Image(systemName: "link.badge.plus")
                        .font(ChogumiTypography.actionSecondary.weight(.semibold))
                        .accessibilityHidden(true)
                    Text(verbatim: "收录链接")
                        .font(ChogumiTypography.actionSecondary.weight(.semibold))
                }
                .foregroundStyle(ChogumiColors.onAccent)
                .padding(.horizontal, ChogumiSpacing.md)
                .frame(minHeight: ReaderLayoutMetrics.indexFloatingActionHeight)
                .glassEffect(.regular.tint(ChogumiColors.accent).interactive(), in: .capsule)
                .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .chogumiZoomSource(
                id: linkSourceID,
                in: sheetTransitionNamespace,
                cornerRadius: ReaderLayoutMetrics.indexFloatingActionHeight / 2
            )
        }
        .padding(.horizontal, ChogumiReadingMetrics.horizontalMargin)
        .padding(.vertical, ChogumiSpacing.xs)
    }

    // MARK: - 整页与单行骨架

    private var indexSkeletonStage: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: ChogumiSpacing.md) {
                VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                    Capsule().fill(ChogumiColors.skeletonFill).frame(width: 240, height: 24)
                    HStack(spacing: ChogumiSpacing.xs) {
                        Circle()
                            .fill(ChogumiColors.skeletonFill)
                            .frame(
                                width: ReaderLayoutMetrics.indexCreatorAvatarSize,
                                height: ReaderLayoutMetrics.indexCreatorAvatarSize
                            )
                        Capsule().fill(ChogumiColors.skeletonFill.opacity(0.8)).frame(width: 140, height: 12)
                    }
                }

                Capsule()
                    .fill(ChogumiColors.skeletonFill.opacity(0.75))
                    .frame(
                        width: ReaderLayoutMetrics.indexBinarySegmentMinWidth,
                        height: ReaderLayoutMetrics.indexBinarySegmentHeight
                    )

                ForEach(0..<ReaderLayoutMetrics.indexSkeletonCardCount, id: \.self) { _ in
                    indexEntrySkeletonCard
                }
            }
            .padding(.horizontal, ChogumiReadingMetrics.horizontalMargin)
            .padding(.top, ChogumiSpacing.sm)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .chogumiCanvasBackground()
        .accessibilityHidden(true)
    }

    private var indexEntrySkeletonCard: some View {
        let shape = ChogumiCornerShape(radius: ReaderLayoutMetrics.indexCardOuterRadius)
        return HStack(alignment: .top, spacing: ChogumiSpacing.sm) {
            Capsule()
                .fill(ChogumiColors.skeletonFill.opacity(0.7))
                .frame(width: ReaderLayoutMetrics.indexRankMinWidth, height: 12)
                .padding(.top, ChogumiSpacing.xxs)

            RoundedRectangle(cornerRadius: ChogumiRadius.sm, style: .continuous)
                .fill(ChogumiColors.skeletonFill)
                .frame(
                    width: ReaderLayoutMetrics.indexPosterSize.width,
                    height: ReaderLayoutMetrics.indexPosterSize.height
                )

            VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                Capsule().fill(ChogumiColors.skeletonFill).frame(maxWidth: .infinity).frame(height: 14)
                Capsule().fill(ChogumiColors.skeletonFill.opacity(0.75)).frame(width: 160, height: 11)
                Capsule().fill(ChogumiColors.skeletonFill.opacity(0.6)).frame(width: 72, height: 11)
            }
        }
        .padding(ChogumiSpacing.sm)
        .background(ChogumiColors.elevated, in: shape)
        .overlay {
            shape.strokeBorder(
                ChogumiColors.strokeSubtle,
                lineWidth: ChogumiControlMetrics.strokeHairlineWidth
            )
        }
    }

    // MARK: - 交互辅助

    private func openLinkSheetFromClipboard() {
        #if canImport(UIKit)
        let clipText = UIPasteboard.general.string
        #else
        let clipText: String? = nil
        #endif
        model.openLinkSheet(prefillClipboardText: clipText)
    }

    private func scrollToCommentPost(_ targetPostId: Int, proxy: ScrollViewProxy, reading: FloorReading) {
        floorAnchorController.jump(
            to: targetPostId,
            reading: reading,
            proxy: proxy,
            expansionStore: floorExpansionStore
        )
    }
}

// MARK: - 目录收录卡片行（7 类 3 种真实形态 + 同心圆角评语井 + 作品收藏角标）

private struct IndexEntryCardRow: View {
    let entry: IndexEntryBo
    let rankLabel: String
    let isOwn: Bool
    let isReorderMode: Bool
    let marks: CollectionMarks
    let features: AppFeatures
    let origin: MarkOrigin
    let container: AppContainer
    let onTap: @MainActor () -> Void
    let onEditCollection: @MainActor () -> Void
    let onEditComment: @MainActor () -> Void
    let onRemove: @MainActor () -> Void

    var body: some View {
        let shape = ChogumiCornerShape(radius: ReaderLayoutMetrics.indexCardOuterRadius)
        let pictureMode = IndexDetailsPresentation.pictureMode(for: entry.category)
        let metadata = IndexDetailsPresentation.entryMetadata(for: entry)
        let ratingText = IndexDetailsPresentation.ratingText(for: entry, features: features)
        let trimmedComment = entry.comment.trimmingCharacters(in: .whitespacesAndNewlines)
        let pendingMark = entry.category == .subject ? marks.pending(for: entry.targetId) : nil
        let collectionType = entry.category == .subject ? (pendingMark?.type ?? marks.types[entry.targetId]) : nil

        let cardBody = VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
            HStack(
                alignment: pictureMode == .poster ? .top : .center,
                spacing: ChogumiSpacing.sm
            ) {
                Text(verbatim: rankLabel)
                    .font(ChogumiTypography.numericBadge)
                    .foregroundStyle(ChogumiColors.inkTertiary)
                    .frame(minWidth: ReaderLayoutMetrics.indexRankMinWidth, alignment: .leading)
                    .padding(.top, pictureMode == .poster ? 2 : 0)

                leadingPicture(
                    mode: pictureMode,
                    collectionType: collectionType,
                    hasPendingMark: pendingMark != nil
                )

                VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                    if let kindTag = metadata.kindTag {
                        HStack(spacing: ChogumiSpacing.xs) {
                            Text(verbatim: kindTag)
                                .font(ChogumiTypography.badge.monospacedDigit())
                                .foregroundStyle(ChogumiColors.accent)
                                .padding(.horizontal, ChogumiSpacing.xs)
                                .padding(.vertical, 2)
                                .background(ChogumiColors.accentSoft, in: .capsule)
                                .fixedSize(horizontal: true, vertical: false)

                            if !metadata.metaParts.isEmpty {
                                MetaText(
                                    metadata.metaParts,
                                    font: ChogumiTypography.meta,
                                    color: ChogumiColors.inkSecondary,
                                    lineLimit: 1
                                )
                            }
                        }
                    }

                    Text(verbatim: entry.displayName)
                        .font(ChogumiTypography.cardTitle)
                        .foregroundStyle(ChogumiColors.inkPrimary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    if metadata.kindTag == nil, !metadata.metaParts.isEmpty {
                        MetaText(
                            metadata.metaParts,
                            font: ChogumiTypography.meta,
                            color: ChogumiColors.inkSecondary,
                            lineLimit: 1
                        )
                    }

                    if let ratingText {
                        Text(verbatim: ratingText)
                            .font(ChogumiTypography.numericBadge)
                            .foregroundStyle(ChogumiColors.warning)
                            .padding(.top, 1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if isOwn, !isReorderMode {
                    Menu {
                        Button(action: onEditComment) {
                            SwiftUI.Label {
                                Text(verbatim: "编辑评语")
                            } icon: {
                                Image(systemName: "pencil")
                            }
                        }
                        Button(role: .destructive, action: onRemove) {
                            SwiftUI.Label {
                                Text(verbatim: "移出目录")
                            } icon: {
                                Image(systemName: "trash")
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(ChogumiTypography.badge)
                            .foregroundStyle(ChogumiColors.inkTertiary)
                            .frame(
                                width: ChogumiControlMetrics.secondaryButtonMinHeight,
                                height: ChogumiControlMetrics.secondaryButtonMinHeight
                            )
                            .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: "条目管理"))
                }
            }

            if !trimmedComment.isEmpty {
                curatorQuoteWell(trimmedComment)
            }
        }
        .padding(ChogumiSpacing.sm)
        .background(ChogumiColors.elevated, in: shape)
        .overlay {
            shape.strokeBorder(
                ChogumiColors.strokeSubtle,
                lineWidth: ChogumiControlMetrics.strokeHairlineWidth
            )
        }
        .contentShape(shape)

        let tappableCard = Button(action: onTap) {
            cardBody
        }
        .buttonStyle(.plain)

        if entry.category == .subject, !isReorderMode {
            tappableCard
                .subjectCollectionContextMenu(
                    subjectId: entry.targetId,
                    subjectType: entry.subjectType,
                    currentCollectionType: collectionType,
                    hasPendingMark: pendingMark != nil,
                    origin: origin,
                    cornerRadius: ReaderLayoutMetrics.indexCardOuterRadius,
                    showsOpenDetail: true,
                    container: container,
                    onOpenDetail: onTap,
                    onEditCollection: onEditCollection
                )
        } else {
            tappableCard
        }
    }

    @ViewBuilder
    private func leadingPicture(
        mode: IndexEntryPictureMode,
        collectionType: CollectionType?,
        hasPendingMark: Bool
    ) -> some View {
        switch mode {
        case .poster:
            SubjectPoster(
                rawURL: entry.cover,
                quality: container.preferences?.coverQuality ?? .default,
                cornerRadius: ChogumiRadius.sm,
                aspectRatio: ReaderLayoutMetrics.indexPosterSize.width
                    / ReaderLayoutMetrics.indexPosterSize.height,
                maxPixelSize: 200
            ) {
                ChogumiCoverBadgeOverlay(
                    posterCornerRadius: ChogumiRadius.sm,
                    topTrailing: {
                        if let collectionType, collectionType != .unknown {
                            ChogumiCoverCollectionOrb(
                                collectionType: collectionType,
                                subjectType: entry.subjectType,
                                isPending: hasPendingMark
                            )
                        }
                    }
                )
                .allowsHitTesting(false)
            }
            .frame(
                width: ReaderLayoutMetrics.indexPosterSize.width,
                height: ReaderLayoutMetrics.indexPosterSize.height
            )

        case .avatar:
            MonoCircularAvatarView(
                rawURL: entry.cover,
                name: entry.displayName,
                seed: entry.targetId,
                size: ReaderLayoutMetrics.indexAvatarSize
            )

        case .none:
            EmptyView()
        }
    }

    private func curatorQuoteWell(_ comment: String) -> some View {
        let wellShape = ChogumiCornerShape(radius: ReaderLayoutMetrics.indexQuoteInsetRadius)
        return HStack(alignment: .top, spacing: ChogumiSpacing.xs) {
            Capsule()
                .fill(ChogumiColors.accent.opacity(0.65))
                .frame(width: ReaderLayoutMetrics.indexQuoteRailWidth)
                .padding(.vertical, 2)
                .accessibilityHidden(true)

            Text(verbatim: comment)
                .font(ChogumiTypography.meta)
                .foregroundStyle(ChogumiColors.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, ChogumiSpacing.sm)
        .padding(.vertical, ChogumiSpacing.xs)
        .background(ChogumiColors.surface, in: wellShape)
    }
}

#if DEBUG
#Preview("Index Screen - Mixed Own Directory") {
    let container = AppContainer()
    let now = container.appTime.nowMillis
    let details = IndexDetailsBo(
        id: 88210,
        title: "安静的日常与时间感动画选集",
        description: "收集那些不靠强戏剧冲突，仅凭空气感、配乐与慢节奏镜头就能让人静下心来的作品与经典单集。",
        total: 14,
        collects: 128,
        replies: 4,
        typeCounts: [
            SubjectTypeCount(type: .anime, count: 8),
            SubjectTypeCount(type: .book, count: 2),
        ],
        categoryCounts: [
            IndexCategoryCount(category: .subject, count: 10),
            IndexCategoryCount(category: .character, count: 2),
            IndexCategoryCount(category: .episode, count: 2),
        ],
        createdAtMillis: now - 86_400_000 * 30,
        updatedAtMillis: now - 86_400_000 * 2,
        creator: UserBo(id: 201, username: "linhai", nickname: "林海听风"),
        isCollected: true,
        isPrivate: false,
        isOwn: true
    )
    let entries = [
        IndexEntryBo(
            id: 1001,
            targetId: 531,
            category: .subject,
            name: "ARIA The ORIGINATION",
            nameCn: "水星领航员 第三季",
            subjectType: .anime,
            info: "13话 / 2008年1月7日 / 佐藤顺一",
            comment: "空气系叙事的终点站，每一话都像一封慢递给未来的明信片。",
            order: 100,
            ratingScore: 9.0,
            ratingTotal: 4200
        ),
        IndexEntryBo(
            id: 1002,
            targetId: 2088,
            category: .subject,
            name: "Yokohama Kaidashi Kikou",
            nameCn: "横滨购物纪行",
            subjectType: .anime,
            info: "2话 / 1998年5月21日 / 望月智充",
            comment: "夕阳、海风与旧式相机胶片质感。",
            order: 200,
            ratingScore: 8.5,
            ratingTotal: 1900
        ),
        IndexEntryBo(
            id: 1003,
            targetId: 9012,
            category: .episode,
            name: "被温柔的风包围着…",
            parentName: "水星领航员 第三季",
            episodeSort: 9,
            comment: "全系列情感浓度最高的一话。",
            order: 300
        ),
    ]
    let vm = IndexViewModel(
        previewIndexId: 88210,
        details: details,
        entries: entries,
        container: container
    )
    NavigationStack {
        IndexScreen(previewModel: vm)
    }
    .environment(\.chogumiImageProvider, container.imageDataProvider)
    .environment(\.chogumiMediaURLResolver, container.mediaURLResolver)
}
#endif
