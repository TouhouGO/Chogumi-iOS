import ChogumiModel
import SwiftUI

/// 普通分页列表共用的首载、失败、空态、内容与续取。行的布局及导航由页面提供。
public struct ChogumiPagedListPage<Item: Sendable, Skeleton: View, Empty: View, Rows: View>: View {
    private let list: PagedList<Item>
    private let endText: String?
    private let onRefresh: @Sendable () async -> Void
    private let onRetry: @MainActor () -> Void
    private let onLoadMore: @MainActor () -> Void
    private let skeleton: () -> Skeleton
    private let empty: () -> Empty
    private let rows: ([Item]) -> Rows

    public init(
        list: PagedList<Item>, endText: String? = nil,
        onRefresh: @escaping @Sendable () async -> Void,
        onRetry: @escaping @MainActor () -> Void,
        onLoadMore: @escaping @MainActor () -> Void,
        @ViewBuilder skeleton: @escaping () -> Skeleton,
        @ViewBuilder empty: @escaping () -> Empty,
        @ViewBuilder rows: @escaping ([Item]) -> Rows
    ) {
        self.list = list
        self.endText = endText
        self.onRefresh = onRefresh
        self.onRetry = onRetry
        self.onLoadMore = onLoadMore
        self.skeleton = skeleton
        self.empty = empty
        self.rows = rows
    }

    public var body: some View {
        let state = resolvePageState(from: list)
        switch state {
        case .loading:
            ScrollView { skeleton().padding(.bottom, ChogumiSpacing.xxl) }
                .modifier(ScrollSoftTopEdgeModifier())
                .chogumiCanvasBackground()
                .refreshable(action: onRefresh)
        case .content:
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    rows(list.items)
                    ChogumiPaginationFooter(list: list, endText: endText, onLoadMore: onLoadMore)
                }
                .padding(.bottom, ChogumiSpacing.xxl)
            }
            .modifier(ScrollSoftTopEdgeModifier())
            .chogumiCanvasBackground()
            .refreshable(action: onRefresh)
        case .empty:
            PageStateScrollStage(canvasColor: ChogumiColors.canvas, onRefresh: onRefresh, content: empty)
        default:
            PageStateScrollStage(canvasColor: ChogumiColors.canvas, onRefresh: onRefresh) {
                PageStatusView(state: state, onPrimaryAction: onRetry)
            }
        }
    }
}

func resolvePageState<Item>(from list: PagedList<Item>) -> PageState<[Item]> {
    if list.items.isEmpty {
        if list.isLoading { return .loading }
        if let failure = list.error { return resolvePageFailure(from: failure) }
        if list.isConfirmedEmpty { return .empty(nil) }
    }
    return .content(list.items, fromCache: false, isRefreshing: list.isRefreshing)
}
