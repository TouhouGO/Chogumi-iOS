import ChogumiModel
import ChogumiUI
import SwiftUI

// MARK: - 我的帖子二级页（我发起的 / 我回复的 / 本机草稿，共享无框线底线分类条与通栏讨论行）

struct MyTopicsScreen: View {
    let container: AppContainer
    let navigation: CircleNavigationActions

    @State private var model: MyTopicsViewModel
    @State private var pendingDeleteDraft: TopicReplyDraft?
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        container: AppContainer,
        navigation: CircleNavigationActions = .noop
    ) {
        self.container = container
        self.navigation = navigation
        self._model = State(initialValue: MyTopicsViewModel(container: container))
    }

    #if DEBUG
    init(
        previewModel: MyTopicsViewModel,
        navigation: CircleNavigationActions = .noop
    ) {
        self.container = previewModel.container
        self.navigation = navigation
        self._model = State(initialValue: previewModel)
    }
    #endif

    var body: some View {
        VStack(spacing: 0) {
            ChogumiUnderlineTabStrip(
                items: MyTopicsTab.allCases,
                selection: model.selectedTab,
                label: \.displayLabel,
                onSelect: { tab in
                    model.selectTab(tab)
                }
            )

            ZStack {
                Group {
                    switch model.selectedTab {
                    case .created:
                        remoteTopicsList(scope: .created, tab: .created)
                    case .replied:
                        remoteTopicsList(scope: .replied, tab: .replied)
                    case .drafts:
                        draftsListSection
                    }
                }
                .id(model.selectedTab)
                .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(
                ChogumiMotion.resolved(ChogumiMotion.stageCrossfade, reducedMotion: reduceMotion),
                value: model.selectedTab
            )
            .chogumiCanvasBackground()
        }
        .chogumiCanvasBackground()
        .navigationTitle("我的帖子")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            model.startIfNeeded()
        }
        .onChange(of: container.accountSession) { previous, current in
            if let current, previous?.userId == current.userId { model.renewSession() }
        }
    }

    private func remoteTopicsList(scope: GroupTopicScope, tab: MyTopicsTab) -> some View {
        let feed = model.list(for: scope)

        return ChogumiPagedListPage(
            list: feed, endText: "已经到底了",
            onRefresh: { await model.refresh(scope: scope) },
            onRetry: { model.retry(scope: scope) }, onLoadMore: { model.loadMore(scope: scope) }
        ) {
            CommunityTopicSkeletonListView()
        } empty: {
            EmptyWireframeView(style: .list, title: tab.emptyTitle, message: tab.emptyMessage)
        } rows: { items in
            ForEach(items.enumerated(), id: \.element.id) { index, topic in
                if index > 0 {
                    CommunityHairlineDivider()
                }
                CommunityTopicRowView(
                    topic: topic,
                    kind: .posts,
                    hideAuthor: scope == .created,
                    container: container,
                    onOpenTopic: {
                        navigation.openRawURL(topic.webURL) { openURL($0) }
                    },
                    onOpenAuthor: navigation.onOpenUser,
                    onOpenGroup: navigation.onOpenGroup,
                    onOpenExternalURL: navigation.onOpenExternalURL
                )
            }
        }
    }

    private var draftsListSection: some View {
        let draftRowIDs = model.draftsLoad.valueOrNil?.map(\.rowIdentity) ?? []

        return ZStack {
            switch model.draftsLoad {
            case .pending:
                ScrollView(.vertical) {
                    CommunityTopicSkeletonListView(count: 4)
                }
                .scrollEdgeEffectStyle(.soft, for: .top)
                .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)

            case .failed(let failure):
                PageStateScrollStage(canvasColor: ChogumiColors.canvas) {
                    PageStatusView(
                        state: resolvePageFailure(from: failure) as PageState<Never>,
                        onPrimaryAction: { model.retryDrafts() }
                    )
                }
                .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)

            case .ready(let drafts, _):
                if drafts.isEmpty {
                    PageStateScrollStage(canvasColor: ChogumiColors.canvas) {
                        EmptyWireframeView(
                            style: .list,
                            title: MyTopicsTab.drafts.emptyTitle,
                            message: MyTopicsTab.drafts.emptyMessage
                        )
                    }
                    .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
                } else {
                    let firstRowID = drafts.first?.rowIdentity
                    List {
                        ForEach(drafts, id: \.rowIdentity) { draft in
                            VStack(alignment: .leading, spacing: 0) {
                                if draft.rowIdentity != firstRowID {
                                    CommunityHairlineDivider(leadingInset: CommunityLayoutMetrics.horizontalMargin)
                                }
                                draftRow(draft)
                            }
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    model.deleteDraft(draft)
                                } label: {
                                    SwiftUI.Label("删除", systemImage: "trash")
                                }
                            }
                            .contextMenu {
                                Button {
                                    openDraft(draft)
                                } label: {
                                    SwiftUI.Label {
                                        Text(verbatim: "继续编辑回复")
                                    } icon: {
                                        Image(systemName: "square.and.pencil")
                                    }
                                }
                                Button(role: .destructive) {
                                    pendingDeleteDraft = draft
                                } label: {
                                    SwiftUI.Label {
                                        Text(verbatim: "删除草稿")
                                    } icon: {
                                        Image(systemName: "trash")
                                    }
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .scrollEdgeEffectStyle(.soft, for: .top)
                    .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
                }
            }
        }
        .animation(
            ChogumiMotion.resolved(
                ChogumiMotion.tapPlace,
                reducedMotion: reduceMotion,
                allowCrossFade: false
            ),
            value: draftRowIDs
        )
        .animation(
            ChogumiMotion.resolved(ChogumiMotion.stageCrossfade, reducedMotion: reduceMotion),
            value: draftRowIDs.isEmpty
        )
    }

    private func draftRow(_ draft: TopicReplyDraft) -> some View {
        let targetLabel = CommunityPresentation.draftTargetLabel(for: draft)
        let dateText = ChogumiTextFormatting.relativeTimeText(
            millis: draft.updatedAtMillis,
            nowMillis: container.appTime.nowMillis,
            timeZone: BangumiSite.displayTimeZone
        )
        let topicTitle = draft.topicTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayTitle = topicTitle.isEmpty ? "话题 #\(String(draft.topicId))" : topicTitle

        return Button {
            openDraft(draft)
        } label: {
            ChogumiEditorialCornerRow(
                title: displayTitle,
                titleFont: ChogumiTypography.cardTitle,
                titleLineLimit: 2,
                excerpt: draft.text,
                excerptLineLimit: 2,
                subtitle: targetLabel,
                subtitleColor: ChogumiColors.accent,
                trailingDate: dateText,
                trailingDateColor: ChogumiColors.inkTertiary
            )
            .padding(.horizontal, CommunityLayoutMetrics.horizontalMargin)
            .padding(.vertical, CommunityLayoutMetrics.topicRowVerticalPadding)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .confirmationDialog(
            "删除这条草稿？",
            isPresented: Binding(
                get: { pendingDeleteDraft?.rowIdentity == draft.rowIdentity },
                set: { presented in
                    if !presented, pendingDeleteDraft?.rowIdentity == draft.rowIdentity {
                        pendingDeleteDraft = nil
                    }
                }
            ),
            titleVisibility: .visible
        ) {
            Button("删除草稿", role: .destructive) {
                pendingDeleteDraft = nil
                model.deleteDraft(draft)
            }
            Button("取消", role: .cancel) {
                pendingDeleteDraft = nil
            }
        } message: {
            Text(verbatim: "删除后本机保存的未发送回复内容将无法恢复。")
        }
    }

    private func openDraft(_ draft: TopicReplyDraft) {
        let focusId = draft.postId > 0 ? draft.postId : nil
        navigation.onOpenTopic(draft.topicType, draft.topicId, focusId)
    }
}

private struct TopicReplyDraftRowID: Hashable {
    let topicType: TopicType
    let topicId: Int
    let postId: Int
}

private extension TopicReplyDraft {
    var rowIdentity: TopicReplyDraftRowID {
        TopicReplyDraftRowID(topicType: topicType, topicId: topicId, postId: postId)
    }
}

#if DEBUG
#Preview("My Topics - Drafts") {
    let container = AppContainer()
    let now = container.appTime.nowMillis
    let sampleDraft = TopicReplyDraft(
        topicType: .group,
        topicId: 400_001,
        topicTitle: "十月新番完结讨论：今年最打动你的演出镜头是哪一段？",
        postId: 12_345,
        replyTo: 12_345,
        floor: "#12",
        quoteAuthor: "辛美尔",
        text: "我觉得第十话最后那段无台词留白特别有力量，配乐收得恰到好处。",
        updatedAtMillis: now - 10 * 60_000
    )
    let model = MyTopicsViewModel(
        previewDrafts: [sampleDraft],
        container: container
    )
    model.selectedTab = .drafts

    return NavigationStack {
        MyTopicsScreen(previewModel: model)
    }
}
#endif
