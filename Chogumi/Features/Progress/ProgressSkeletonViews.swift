import ChogumiUI
import SwiftUI

/// 与列表模式及三列网格模式严格同构的首载/初始化骨架屏，杜绝加载完成后布局高度跳变。
struct ProgressSkeletonScrollView: View {
    let viewMode: ProgressViewMode
    var drawsCanvasBackground: Bool = true
    var hidesBottomScrollEdgeEffect: Bool = false

    private static let gridColumns: [GridItem] = Array(
        repeating: GridItem(
            .flexible(),
            spacing: ProgressLayoutMetrics.gridHorizontalSpacing,
            alignment: .top
        ),
        count: ProgressLayoutMetrics.gridColumnCount
    )

    var body: some View {
        ScrollView(.vertical) {
            Group {
                switch viewMode {
                case .list:
                    LazyVStack(spacing: ProgressLayoutMetrics.listCardSpacing) {
                        ForEach(0..<ProgressLayoutMetrics.skeletonItemCountList, id: \.self) { _ in
                            ProgressListCardSkeletonItem()
                        }
                    }

                case .grid:
                    LazyVGrid(
                        columns: Self.gridColumns,
                        alignment: .leading,
                        spacing: ProgressLayoutMetrics.gridVerticalSpacing
                    ) {
                        ForEach(0..<ProgressLayoutMetrics.skeletonItemCountGrid, id: \.self) { _ in
                            ProgressGridCellSkeletonItem()
                        }
                    }
                }
            }
            .padding(.horizontal, ProgressLayoutMetrics.screenHorizontalPadding)
        }
        .contentMargins(.top, ProgressLayoutMetrics.screenTopPadding, for: .scrollContent)
        .contentMargins(.bottom, ProgressLayoutMetrics.screenBottomPadding, for: .scrollContent)
        .scrollDisabled(true)
        .scrollEdgeEffectStyle(.soft, for: .top)
        .scrollEdgeEffectHidden(hidesBottomScrollEdgeEffect, for: .bottom)
        .background {
            if drawsCanvasBackground {
                ChogumiCanvasBackdrop()
            }
        }
        .accessibilityHidden(true)
    }
}

private struct ProgressListCardSkeletonItem: View {
    var body: some View {
        let cardShape = ChogumiCornerShape(radius: ProgressLayoutMetrics.listCardCornerRadius)
        let posterShape = ChogumiCornerShape(radius: ProgressLayoutMetrics.listPosterCornerRadius)

        HStack(alignment: .top, spacing: ProgressLayoutMetrics.listColumnSpacing) {
            posterShape
                .fill(ChogumiColors.skeletonFill)
                .frame(
                    width: ProgressLayoutMetrics.listPosterSize.width,
                    height: ProgressLayoutMetrics.listPosterSize.height
                )

            VStack(alignment: .leading, spacing: ProgressLayoutMetrics.listRowSpacing) {
                Capsule()
                    .fill(ChogumiColors.skeletonFill)
                    .frame(maxWidth: .infinity)
                    .frame(height: ProgressLayoutMetrics.skeletonTitleHeight)

                Capsule()
                    .fill(ChogumiColors.skeletonFill)
                    .frame(maxWidth: .infinity)
                    .frame(height: ProgressLayoutMetrics.gaugeSkeletonHeight)

                Spacer(minLength: 0)

                HStack {
                    Capsule()
                        .fill(ChogumiColors.skeletonFill)
                        .frame(
                            width: ProgressLayoutMetrics.skeletonProgressLabelWidth,
                            height: ProgressLayoutMetrics.skeletonMetaHeight
                        )
                    Spacer(minLength: 0)
                    Capsule()
                        .fill(ChogumiColors.skeletonFill)
                        .frame(
                            width: ProgressLayoutMetrics.listActionSlotSize.width,
                            height: ProgressLayoutMetrics.listActionSlotSize.height
                        )
                }
            }
            .frame(minHeight: ProgressLayoutMetrics.listPosterSize.height)
        }
        .padding(ProgressLayoutMetrics.listCardPadding)
        .background {
            cardShape
                .fill(ChogumiColors.elevated)
                .strokeBorder(
                    ChogumiColors.strokeSubtle,
                    lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                )
        }
    }
}

private struct ProgressGridCellSkeletonItem: View {
    var body: some View {
        let posterShape = ChogumiCornerShape(radius: ProgressLayoutMetrics.gridPosterCornerRadius)

        VStack(alignment: .leading, spacing: ProgressLayoutMetrics.gridCellItemSpacing) {
            posterShape
                .fill(ChogumiColors.skeletonFill)
                .aspectRatio(ProgressLayoutMetrics.posterAspectRatio, contentMode: .fit)

            Capsule()
                .fill(ChogumiColors.skeletonFill)
                .frame(height: ProgressLayoutMetrics.gridSlimBarHeight)
                .padding(.top, ChogumiSpacing.xxs)

            Capsule()
                .fill(ChogumiColors.skeletonFill)
                .frame(maxWidth: .infinity)
                .frame(height: ProgressLayoutMetrics.skeletonGridTitleHeight)
                .padding(.top, ChogumiSpacing.xxs)

            HStack {
                Capsule()
                    .fill(ChogumiColors.skeletonFill)
                    .frame(
                        width: ProgressLayoutMetrics.skeletonGridMetaWidth,
                        height: ProgressLayoutMetrics.skeletonGridTitleHeight
                    )
                Spacer(minLength: 0)
                Capsule()
                    .fill(ChogumiColors.skeletonFill)
                    .frame(
                        width: ProgressLayoutMetrics.gridActionSlotSize.width,
                        height: ProgressLayoutMetrics.gridActionSlotSize.height
                    )
            }
            .frame(minHeight: ProgressLayoutMetrics.gridActionSlotSize.height)
        }
    }
}
