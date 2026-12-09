import ChogumiModel
import SwiftUI

/// 分页的等待、重试与续取共用同一页尾。业务页面只提供列表和下一页动作。
public struct ChogumiPaginationFooter: View {
    enum State: Equatable {
        case loading
        case retry(Failure)
        case continueManually
        case loadWhenVisible(Int)
        case end(String)
        case hidden

        init<Item>(list: PagedList<Item>, endText: String?, automaticallyLoads: Bool, hasVisibleItems: Bool) {
            if list.isLoadingMore {
                self = .loading
            } else if let error = list.loadMoreError {
                self = .retry(error)
            } else if let offset = list.nextOffset {
                if !hasVisibleItems || (automaticallyLoads && list.requiresManualContinuation) {
                    self = .continueManually
                } else {
                    self = automaticallyLoads ? .loadWhenVisible(offset) : .hidden
                }
            } else if let endText, hasVisibleItems {
                self = .end(endText)
            } else {
                self = .hidden
            }
        }
    }

    private let state: State
    private let buttonVariant: ChogumiSecondaryButtonStyle.Variant
    private let pendingMessage: String?
    private let onLoadMore: @MainActor () -> Void

    public init<Item>(
        list: PagedList<Item>,
        endText: String? = nil,
        automaticallyLoads: Bool = true,
        hasVisibleItems: Bool? = nil,
        buttonVariant: ChogumiSecondaryButtonStyle.Variant = .glass,
        pendingMessage: String? = nil,
        onLoadMore: @escaping @MainActor () -> Void
    ) {
        state = pendingMessage != nil ? .loading : State(
            list: list,
            endText: endText,
            automaticallyLoads: automaticallyLoads,
            hasVisibleItems: hasVisibleItems ?? !list.items.isEmpty
        )
        self.buttonVariant = buttonVariant
        self.pendingMessage = pendingMessage
        self.onLoadMore = onLoadMore
    }

    public var body: some View {
        switch state {
        case .loading:
            ProgressView {
                Text(verbatim: pendingMessage ?? "正在加载更多…")
                    .font(ChogumiTypography.meta)
                    .foregroundStyle(ChogumiColors.inkTertiary)
            }
            .controlSize(.small)
            .frame(maxWidth: .infinity)
            .padding(.vertical, ChogumiSpacing.lg)
        case .retry(let error):
            VStack(spacing: ChogumiSpacing.xs) {
                Text(verbatim: error.userMessage)
                    .font(ChogumiTypography.meta)
                    .foregroundStyle(ChogumiColors.inkSecondary)
                    .multilineTextAlignment(.center)
                ChogumiSecondaryButton("重试加载更多", systemImage: "arrow.clockwise", variant: buttonVariant, action: onLoadMore)
            }
            .frame(maxWidth: .infinity)
            .padding(ChogumiSpacing.md)
        case .continueManually:
            ChogumiSecondaryButton("继续加载", systemImage: "arrow.down", variant: buttonVariant, action: onLoadMore)
                .frame(maxWidth: .infinity)
                .padding(.vertical, ChogumiSpacing.md)
        case .loadWhenVisible(let offset):
            Color.clear
                .frame(height: ChogumiSpacing.xl)
                .onScrollVisibilityChange { visible in
                    if visible { onLoadMore() }
                }
                .id(offset)
                .accessibilityHidden(true)
        case .end(let text):
            Text(verbatim: text)
                .font(ChogumiTypography.meta)
                .foregroundStyle(ChogumiColors.inkTertiary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, ChogumiSpacing.lg)
        case .hidden:
            EmptyView()
        }
    }
}
