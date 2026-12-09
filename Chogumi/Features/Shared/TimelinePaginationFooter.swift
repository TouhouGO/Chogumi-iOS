import ChogumiModel
import ChogumiUI
import SwiftUI

/// 好友动态与个人动态共用续取、扫描暂停和重试反馈。
struct TimelinePaginationFooter: View {
    let model: TimelineViewModel
    let feed: PagedList<TimelineItemBo>
    let hasVisibleItems: Bool
    let automaticallyLoads: Bool
    let endText: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isScanning = model.isScanningActive
        if !isScanning && !feed.isLoadingMore && feed.loadMoreError == nil && feed.hasMore && model.isScanPausedForActive {
            VStack(spacing: ChogumiSpacing.xs) {
                if hasVisibleItems {
                    Text(verbatim: TimelineScanBudget.pausedMessage(scannedCount: TimelineScanBudget.defaultBudget, filter: model.filter))
                        .font(ChogumiTypography.meta)
                        .foregroundStyle(ChogumiColors.inkTertiary)
                        .multilineTextAlignment(.center)
                    ChogumiSecondaryButton("继续往前找", systemImage: "magnifyingglass", action: model.loadMoreActive)
                } else {
                    EmptyWireframeView(
                        style: .card,
                        title: "最近 \(String(TimelineScanBudget.defaultBudget)) 条里没有「\(model.filter.displayLabel)」",
                        message: "可以继续往前翻找更早的动态，或切换回全部动态。",
                        actionTitle: "继续往前找",
                        action: model.loadMoreActive
                    )
                    ChogumiSecondaryButton("查看全部动态", systemImage: "arrow.uturn.backward") {
                        withAnimation(ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion, allowCrossFade: false)) {
                            model.selectFilter(.all)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(ChogumiSpacing.lg)
        } else {
            let pendingMessage = isScanning
                ? (model.filter == .all ? "正在加载更多…" : "正在筛选「\(model.filter.displayLabel)」…")
                : nil
            ChogumiPaginationFooter(
                list: feed,
                endText: endText,
                automaticallyLoads: automaticallyLoads,
                hasVisibleItems: hasVisibleItems,
                pendingMessage: pendingMessage,
                onLoadMore: model.loadMoreActive
            )
        }
    }
}
