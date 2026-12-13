import ChogumiData
import ChogumiModel
import ChogumiNetwork
import ChogumiUI
import SwiftUI

// MARK: - 个人时间线二级页（复用 TimelineViewModel + PR #43 无框按日高密度编辑流 + 共享 TimelineDetailSheetView）

struct UserTimelineScreen: View {
    let userKey: String
    let displayName: String
    let container: AppContainer
    let navigation: ProfileNavigationActions

    @State private var model: TimelineViewModel
    @State private var detailSheetSourceID: ChogumiTransitionSourceID?
    @State private var statusComposerSourceID: ChogumiTransitionSourceID?
    @Namespace private var sheetTransitionNamespace
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var toolbarComposeSourceID: ChogumiTransitionSourceID {
        .sheetTrigger(surface: "userTimeline", id: "compose")
    }

    private func detailRowSourceID(for itemId: Int64) -> ChogumiTransitionSourceID {
        .sheetTrigger(surface: "userTimeline", id: "item-\(String(itemId))")
    }

    init(
        userKey: String,
        displayName: String,
        container: AppContainer,
        navigation: ProfileNavigationActions = .noop
    ) {
        self.userKey = userKey
        self.displayName = displayName
        self.container = container
        self.navigation = navigation
        self._model = State(initialValue: TimelineViewModel(container: container, userScopeUsername: userKey))
    }

    private var isSelf: Bool {
        guard case .authenticated(let account) = container.sessionState else { return false }
        return userKey.caseInsensitiveCompare(account.username) == .orderedSame
            || Int(userKey) == account.userId
    }

    private var navigationTitleText: String {
        if isSelf {
            return "我的动态"
        }
        return displayName.isEmpty ? "动态" : "\(displayName) 的动态"
    }

    var body: some View {
        let feed = model.activeFeed
        let dayGroups = groupUserTimelineByDay(
            model.filteredActiveItems,
            nowMillis: container.appTime.nowMillis,
            timeZone: BangumiSite.displayTimeZone
        )
        let isScanning = model.isScanningActive

        ZStack {
            timelineBody(
                feed: feed,
                dayGroups: dayGroups,
                isScanning: isScanning
            )
        }
        .animation(
            ChogumiMotion.resolved(ChogumiMotion.stageCrossfade, reducedMotion: reduceMotion),
            value: dayGroups.isEmpty
        )
        .navigationTitle(Text(verbatim: navigationTitleText))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isSelf {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        statusComposerSourceID = toolbarComposeSourceID
                        model.openStatusComposer()
                    } label: {
                        Image(systemName: "square.and.pencil")
                    }
                    .accessibilityLabel(Text(verbatim: "发动态"))
                }
                .chogumiSheetZoomSource(id: toolbarComposeSourceID, in: sheetTransitionNamespace)
            }

            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("筛选动态类型", selection: Binding(
                        get: { model.filter },
                        set: { nextFilter in
                            if reduceMotion {
                                model.selectFilter(nextFilter)
                            } else {
                                withAnimation(ChogumiMotion.tapPlace) {
                                    model.selectFilter(nextFilter)
                                }
                            }
                        }
                    )) {
                        ForEach(TimelineFilter.allCases, id: \.self) { filter in
                            Text(verbatim: filter.displayLabel).tag(filter)
                        }
                    }
                } label: {
                    Image(systemName: "line.3.horizontal.decrease")
                        .foregroundStyle(model.filter == .all ? ChogumiColors.inkPrimary : ChogumiColors.accent)
                }
                .accessibilityLabel(Text(verbatim: "筛选动态：\(model.filter.displayLabel)"))
            }
        }
        .sheet(
            item: Binding(
                get: { model.activeDetailItem },
                set: { if $0 == nil, model.isDetailPresented { model.closeDetail() } }
            ),
            onDismiss: {
                detailSheetSourceID = nil
            }
        ) { item in
            TimelineDetailSheetView(
                model: model,
                item: model.activeDetailItem ?? item,
                container: container,
                navigation: navigation.asCircleNavigation
            )
            .chogumiAnchoredSheetTransition(
                sourceID: detailSheetSourceID,
                in: sheetTransitionNamespace
            )
        }
        .sheet(
            isPresented: $model.isStatusComposerPresented,
            onDismiss: {
                statusComposerSourceID = nil
                model.handleStatusComposerDismissed()
            }
        ) {
            TimelineStatusComposerSheet(model: model, container: container)
                .chogumiAnchoredSheetTransition(
                    sourceID: statusComposerSourceID,
                    in: sheetTransitionNamespace
                )
        }
        .onChange(of: model.lastDeletedItemId) { _, deletedId in
            guard let deletedId else { return }
            if detailSheetSourceID == detailRowSourceID(for: deletedId) {
                detailSheetSourceID = nil
            }
        }
        .task(id: userKey) {
            model.startIfNeeded()
        }
        .onChange(of: container.isLoginPresentationRequested) { _, isRequested in
            guard isRequested else { return }
            if model.isDetailPresented {
                model.closeDetail()
            }
            if model.isStatusComposerPresented {
                model.dismissStatusComposer()
            }
        }
        .onChange(of: container.sessionState) { _, _ in
            detailSheetSourceID = nil
            statusComposerSourceID = nil
            model.handleSessionChange()
        }
        .onDisappear {
            model.flushDraftsOnDisappear()
        }
    }

    @ViewBuilder
    private func timelineBody(
        feed: PagedList<TimelineItemBo>,
        dayGroups: [UserTimelineDayGroup],
        isScanning: Bool
    ) -> some View {
        if feed.isLoading && feed.items.isEmpty {
            ScrollView(.vertical) {
                TimelineSkeletonListView()
                    .padding(.bottom, ChogumiSpacing.xxl)
            }
            .scrollEdgeEffectStyle(.soft, for: .top)
            .chogumiCanvasBackground()
        } else if let failure = feed.error, feed.items.isEmpty {
            PageStateScrollStage(
                canvasColor: ChogumiColors.canvas,
                onRefresh: { await model.refreshActive() }
            ) {
                PageStatusView(
                    state: resolvePageFailure(from: failure) as PageState<Never>,
                    onPrimaryAction: { model.retryActive() }
                )
            }
        } else if dayGroups.isEmpty {
            if isScanning || feed.isLoadingMore {
                ScrollView(.vertical) {
                    TimelineSkeletonListView(count: 3)
                        .padding(.bottom, ChogumiSpacing.xxl)
                }
                .scrollEdgeEffectStyle(.soft, for: .top)
                .chogumiCanvasBackground()
            } else if feed.hasMore || feed.loadMoreError != nil {
                PageStateScrollStage(
                    canvasColor: ChogumiColors.canvas,
                    onRefresh: { await model.refreshActive() }
                ) {
                    TimelinePaginationFooter(
                        model: model, feed: feed, hasVisibleItems: false,
                        automaticallyLoads: false, endText: "已到底部"
                    )
                }
            } else {
                let resetAction: (@MainActor () -> Void)? = model.filter == .all
                    ? nil
                    : { @MainActor in
                        if reduceMotion {
                            model.selectFilter(.all)
                        } else {
                            withAnimation(ChogumiMotion.tapPlace) {
                                model.selectFilter(.all)
                            }
                        }
                    }
                PageStateScrollStage(
                    canvasColor: ChogumiColors.canvas,
                    onRefresh: { await model.refreshActive() }
                ) {
                    EmptyWireframeView(
                        style: .card,
                        title: model.filter == .all ? "还没有动态记录" : "暂无「\(model.filter.displayLabel)」动态",
                        message: model.filter == .all ? "收藏作品、推进进度或发表吐槽后会出现在这里。" : "切换到其他分类可查看其余记录。",
                        actionTitle: model.filter == .all ? nil : "查看全部动态",
                        action: resetAction
                    )
                }
                .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
            }
        } else {
            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(dayGroups) { group in
                        Text(verbatim: group.headerTitle)
                            .font(ChogumiTypography.badge.weight(.semibold))
                            .foregroundStyle(ChogumiColors.inkTertiary)
                            .padding(.horizontal, ChogumiSpacing.md)
                            .padding(.top, ChogumiSpacing.md)
                            .padding(.bottom, ChogumiSpacing.xxs)

                        ForEach(Array(group.entries.enumerated()), id: \.element.id) { index, entry in
                            if index > 0 {
                                ChogumiFeatheredDivider(
                                    leadingInset: ChogumiSpacing.md,
                                    trailingInset: ChogumiSpacing.md
                                )
                            }
                            let rowSourceID = detailRowSourceID(for: entry.anchor.id)
                            UserTimelineEntryRow(
                                entry: entry,
                                container: container,
                                navigation: navigation.asCircleNavigation,
                                zoomSourceID: rowSourceID,
                                zoomNamespace: sheetTransitionNamespace,
                                onOpenDetail: {
                                    detailSheetSourceID = rowSourceID
                                    model.openDetail(item: entry.anchor)
                                },
                                onOpenDetailFromMenu: {
                                    detailSheetSourceID = nil
                                    model.openDetail(item: entry.anchor)
                                },
                                onRequestDelete: { model.pendingDeleteItem = entry.anchor },
                                isDeleteConfirmationPresented: Binding(
                                    get: { !model.isDetailPresented && model.pendingDeleteItem?.id == entry.anchor.id },
                                    set: { presented in
                                        if !presented, model.pendingDeleteItem?.id == entry.anchor.id {
                                            model.pendingDeleteItem = nil
                                        }
                                    }
                                ),
                                onConfirmDelete: { model.confirmDeleteOwnItem() },
                                fallbackOpenURL: { openURL($0) }
                            )
                        }

                        ChogumiFeatheredDivider(
                            leadingInset: ChogumiSpacing.md,
                            trailingInset: ChogumiSpacing.md
                        )
                    }

                    TimelinePaginationFooter(
                        model: model, feed: feed, hasVisibleItems: true,
                        automaticallyLoads: true, endText: "已到底部"
                    )
                }
                .animation(
                    reduceMotion ? nil : ChogumiMotion.tapPlace,
                    value: model.deleteCommitVersion
                )
                .padding(.bottom, ChogumiSpacing.xxl)
            }
            .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
            .scrollEdgeEffectStyle(.soft, for: .top)
            .chogumiCanvasBackground()
            .refreshable {
                await model.refreshActive()
            }
        }
    }

}

/// 个人时间线无作者头精简行：省略重复头像与用户名，保留动作词 + 右对齐相对时间与完整 PR #43 `TimelineEntryBodyView`。
private struct UserTimelineEntryRow: View {
    let entry: TimelineDisplayGroup
    let container: AppContainer
    let navigation: CircleNavigationActions
    let zoomSourceID: ChogumiTransitionSourceID
    let zoomNamespace: Namespace.ID
    let onOpenDetail: @MainActor () -> Void
    let onOpenDetailFromMenu: @MainActor () -> Void
    let onRequestDelete: @MainActor () -> Void
    let isDeleteConfirmationPresented: Binding<Bool>
    let onConfirmDelete: @MainActor () -> Void
    let fallbackOpenURL: @MainActor (URL) -> Void

    var body: some View {
        let item = entry.anchor
        let presentation = TimelineItemPresentation.resolve(item)
        let timeText = ChogumiTextFormatting.relativeTimeText(
            millis: item.createdAtMillis,
            nowMillis: container.appTime.nowMillis,
            timeZone: BangumiSite.displayTimeZone
        )
        let leadingVerb: String = {
            if presentation.shape == .text {
                return ""
            }
            if presentation.shape == .strip,
               let batchCount = presentation.batchCountText(count: item.targets.count) {
                return "\(presentation.verbLabel) \(batchCount)"
            }
            return presentation.verbLabel
        }()

        VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
            HStack(alignment: .firstTextBaseline, spacing: ChogumiSpacing.xs) {
                if !leadingVerb.isEmpty {
                    Text(verbatim: leadingVerb)
                        .font(ChogumiTypography.meta.weight(.semibold))
                        .foregroundStyle(presentation.tone.foregroundColor)
                        .lineLimit(1)
                }

                Spacer(minLength: ChogumiSpacing.xs)

                if !timeText.isEmpty {
                    Text(verbatim: timeText)
                        .font(ChogumiTypography.badge.monospacedDigit())
                        .foregroundStyle(ChogumiColors.inkTertiary)
                        .lineLimit(1)
                }
            }

            TimelineEntryBodyView(
                entry: entry,
                showsInlineVerb: false,
                showsItemTime: false,
                groupLeadTimeText: timeText,
                container: container,
                navigation: navigation,
                zoomSourceID: zoomSourceID,
                zoomNamespace: zoomNamespace,
                onOpenDetail: onOpenDetail,
                onOpenDetailFromMenu: onOpenDetailFromMenu,
                onRequestDelete: onRequestDelete,
                isDeleteConfirmationPresented: isDeleteConfirmationPresented,
                onConfirmDelete: onConfirmDelete,
                fallbackOpenURL: fallbackOpenURL
            )
        }
        .padding(.horizontal, ChogumiSpacing.md)
        .padding(.vertical, ChogumiSpacing.sm)
    }
}
