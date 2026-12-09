import ChogumiModel
import ChogumiUI
import SwiftUI

// MARK: - 好友动态时间线视图（圈子「动态」频道唯一实现，直铺根滚动视图享 iOS 26 顶部羽化出血）

struct TimelineFeedView: View {
    @Bindable var model: TimelineViewModel
    let container: AppContainer
    let navigation: CircleNavigationActions
    var wheelScrollStore: ChogumiWheelPagerScrollStore<CircleChannel>? = nil
    var isActiveChannel = true
    var extraBottomPadding: CGFloat = ChogumiSpacing.xxl

    @State private var detailSheetSourceID: ChogumiTransitionSourceID?
    @Namespace private var detailTransitionNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func detailRowSourceID(for itemId: Int64) -> ChogumiTransitionSourceID {
        .sheetTrigger(surface: "circleTimeline", id: "item-\(String(itemId))")
    }

    var body: some View {
        let feed = model.activeFeed
        let userGroups = model.groupedActiveUsers
        let isScanning = model.isScanningActive

        Group {
            if !container.isAuthenticated {
                PageStateScrollStage(canvasColor: nil) {
                    PageStatusView(
                        state: PageState<Never>.unauthenticated(
                            PageStateCopy(
                                title: "查看好友最新动态",
                                message: "登录 bgm.tv 账号后即可浏览好友的收藏、追番进度与吐槽动态。",
                                primaryActionTitle: SignInPrompt.defaultActionTitle
                            )
                        ),
                        onPrimaryAction: {
                            container.requestLogin()
                        }
                    )
                }
            } else {
                feedScrollContainer(
                    feed: feed,
                    userGroups: userGroups,
                    isScanning: isScanning
                )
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
                navigation: navigation
            )
            .chogumiAnchoredSheetTransition(
                sourceID: detailSheetSourceID,
                in: detailTransitionNamespace
            )
        }
        .sheet(
            isPresented: $model.isStatusComposerPresented,
            onDismiss: {
                model.handleStatusComposerDismissed()
            }
        ) {
            TimelineStatusComposerSheet(model: model, container: container)
        }
        .onChange(of: model.lastDeletedItemId) { _, deletedId in
            guard let deletedId else { return }
            if detailSheetSourceID == detailRowSourceID(for: deletedId) {
                detailSheetSourceID = nil
            }
        }
        .onChange(of: container.sessionState) { _, _ in
            detailSheetSourceID = nil
        }
    }

    @ViewBuilder
    private func feedScrollContainer(
        feed: PagedList<TimelineItemBo>,
        userGroups: [TimelineUserGroup],
        isScanning: Bool
    ) -> some View {
        let baseScroll = ScrollView(.vertical) {
            ZStack {
                feedBody(
                    feed: feed,
                    userGroups: userGroups,
                    isScanning: isScanning
                )
            }
            .animation(
                ChogumiMotion.resolved(ChogumiMotion.stageCrossfade, reducedMotion: reduceMotion),
                value: userGroups.isEmpty
            )
            .padding(.bottom, extraBottomPadding)
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .refreshable {
            await model.refreshActive()
        }

        if let wheelScrollStore {
            baseScroll.chogumiWheelPagerScrollPosition(store: wheelScrollStore, item: .timeline)
        } else {
            baseScroll
        }
    }

    @ViewBuilder
    private func feedBody(
        feed: PagedList<TimelineItemBo>,
        userGroups: [TimelineUserGroup],
        isScanning: Bool
    ) -> some View {
        if feed.isLoading && feed.items.isEmpty {
            TimelineSkeletonListView()
        } else if let failure = feed.error, feed.items.isEmpty {
            PageStatusView(
                state: resolvePageFailure(from: failure) as PageState<Never>,
                onPrimaryAction: { model.retryActive() }
            )
            .padding(.top, ChogumiSpacing.xxl)
        } else if userGroups.isEmpty {
            if isScanning || feed.isLoadingMore {
                TimelineSkeletonListView(count: 3)
            } else if feed.hasMore || feed.loadMoreError != nil {
                TimelinePaginationFooter(
                    model: model, feed: feed, hasVisibleItems: false,
                    automaticallyLoads: false, endText: "已经到底了"
                )
                .padding(.top, ChogumiSpacing.xl)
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
                EmptyWireframeView(
                    style: .card,
                    title: model.filter == .all
                        ? "好友还没有新动态"
                        : "暂无「\(model.filter.displayLabel)」动态",
                    message: model.filter == .all
                        ? "好友最近还没有新动态。"
                        : "好友动态里暂无「\(model.filter.displayLabel)」记录。",
                    actionTitle: model.filter == .all ? nil : "查看全部动态",
                    action: resetAction
                )
                .padding(.top, ChogumiSpacing.xxl)
                .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
            }
        } else {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Array(userGroups.enumerated()), id: \.element.id) { index, group in
                    if index > 0 {
                        ChogumiFeatheredDivider(
                            leadingInset: TimelineLayoutMetrics.contentLeadingInset,
                            trailingInset: TimelineLayoutMetrics.horizontalMargin
                        )
                    }
                    TimelineAuthorGroupCardView(
                        group: group,
                        showsFriendBadge: false,
                        container: container,
                        navigation: navigation,
                        detailZoomNamespace: detailTransitionNamespace,
                        detailZoomSourceID: { itemId in detailRowSourceID(for: itemId) },
                        onOpenDetail: { item in
                            detailSheetSourceID = detailRowSourceID(for: item.id)
                            model.openDetail(item: item)
                        },
                        onOpenDetailFromMenu: { item in
                            detailSheetSourceID = nil
                            model.openDetail(item: item)
                        },
                        onRequestDelete: { item in model.pendingDeleteItem = item },
                        pendingDeleteItemId: model.isDetailPresented ? nil : model.pendingDeleteItem?.id,
                        onConfirmDelete: { model.confirmDeleteOwnItem() },
                        onCancelDelete: { model.pendingDeleteItem = nil }
                    )
                }

                TimelinePaginationFooter(
                    model: model, feed: feed, hasVisibleItems: true,
                    automaticallyLoads: isActiveChannel,
                    endText: "已经到底了"
                )
            }
            .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
            .animation(
                reduceMotion ? nil : ChogumiMotion.tapPlace,
                value: model.deleteCommitVersion
            )
        }
    }
}
