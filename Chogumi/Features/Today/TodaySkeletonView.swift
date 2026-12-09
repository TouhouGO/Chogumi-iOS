import ChogumiModel
import ChogumiUI
import SwiftUI

private enum SkeletonMetrics {
    static let toWatchCardCount = 3
    static let scheduleDayCount = 3
    static let continueRowCount = 2

    static let headerTitleWidth: CGFloat = 84
    static let headerActionWidth: CGFloat = 44
    static let toWatchTitleWidth: CGFloat = 108
    static let scheduleDayWordWidth: CGFloat = 44
    static let scheduleDateWidth: CGFloat = 84
    static let schedulePosterTitleWidth: CGFloat = 88
    static let schedulePosterSubWidth: CGFloat = 60
    static let continueTitleWidth: CGFloat = 136
    static let gaugeHeight: CGFloat = ChogumiSpacing.xs
    static let smallLineHeight: CGFloat = ChogumiSpacing.sm
}

/// 首页同框架首屏加载骨架（3 张竖版待看卡 + 3 列追更时间轴 + 2 行继续进度）：
/// 与真实分区共用相同的卡片宽、海报高、时间轴 `ScheduleDayColumnLayout` 与 `ProgressActionPill` 尺寸，
/// 确保 `/p1/home` 数据到达替换时页面各区块不会向下跳动。
struct TodaySkeletonView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: ChogumiSpacing.xl) {
            toWatchSkeletonSection
            scheduleSkeletonSection
            continueSkeletonSection
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "正在加载今日追番进度"))
    }

    private var toWatchSkeletonSection: some View {
        let posterShape = ChogumiCornerShape(radius: ChogumiRadius.lg)

        return VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
            skeletonSectionHeader(showsTrailing: false)

            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: ChogumiSpacing.sm) {
                    ForEach(0..<SkeletonMetrics.toWatchCardCount, id: \.self) { _ in
                        VStack(alignment: .leading, spacing: 0) {
                            VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                                posterShape
                                    .fill(ChogumiColors.skeletonFill)
                                    .frame(
                                        width: ChogumiControlMetrics.toWatchPosterWidth,
                                        height: ChogumiControlMetrics.toWatchPosterHeight
                                    )

                                Capsule()
                                    .fill(ChogumiColors.skeletonFill)
                                    .frame(
                                        width: SkeletonMetrics.toWatchTitleWidth,
                                        height: ChogumiControlMetrics.skeletonBodyHeight
                                    )
                            }

                            ProgressActionPill(
                                state: .loading,
                                subjectType: .anime,
                                variant: .toWatch,
                                hitAlignment: .leading,
                                onAdvance: {},
                                onMarkFinished: {}
                            )
                        }
                        .frame(width: ChogumiControlMetrics.toWatchPosterWidth, alignment: .leading)
                    }
                }
                .padding(.horizontal, ChogumiSpacing.md)
            }
            .scrollIndicators(.hidden)
            .scrollDisabled(true)
        }
    }

    private var scheduleSkeletonSection: some View {
        let posterShape = ChogumiCornerShape(radius: ChogumiRadius.md)

        return VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
            skeletonSectionHeader(showsTrailing: false)

            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(0..<SkeletonMetrics.scheduleDayCount, id: \.self) { index in
                        let isLast = index == SkeletonMetrics.scheduleDayCount - 1
                        let trailingGap: CGFloat = isLast ? 0 : ChogumiSpacing.md

                        ScheduleDayColumnLayout {
                            VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                                Capsule()
                                    .fill(ChogumiColors.skeletonFill)
                                    .frame(
                                        width: SkeletonMetrics.scheduleDayWordWidth,
                                        height: ChogumiControlMetrics.skeletonBodyHeight
                                    )

                                Capsule()
                                    .fill(ChogumiColors.skeletonFill)
                                    .frame(
                                        width: SkeletonMetrics.scheduleDateWidth,
                                        height: SkeletonMetrics.smallLineHeight
                                    )
                            }
                            .padding(.trailing, trailingGap)

                            ScheduleAxisBarView(isToday: false)

                            VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                                posterShape
                                    .fill(ChogumiColors.skeletonFill)
                                    .frame(
                                        width: ChogumiControlMetrics.schedulePosterWidth,
                                        height: ChogumiControlMetrics.schedulePosterHeight
                                    )

                                Capsule()
                                    .fill(ChogumiColors.skeletonFill)
                                    .frame(
                                        width: SkeletonMetrics.schedulePosterTitleWidth,
                                        height: SkeletonMetrics.smallLineHeight
                                    )

                                Capsule()
                                    .fill(ChogumiColors.skeletonFill)
                                    .frame(
                                        width: SkeletonMetrics.schedulePosterSubWidth,
                                        height: SkeletonMetrics.smallLineHeight
                                    )
                            }
                            .frame(width: ChogumiControlMetrics.schedulePosterWidth, alignment: .leading)
                            .padding(.trailing, trailingGap)
                        }
                    }
                }
                .padding(.horizontal, ChogumiSpacing.md)
                .padding(.vertical, ChogumiSpacing.xxs)
            }
            .scrollIndicators(.hidden)
            .scrollDisabled(true)
        }
    }

    private var continueSkeletonSection: some View {
        let rowShape = ChogumiCornerShape(radius: ChogumiRadius.lg)
        let posterShape = ChogumiCornerShape(radius: ChogumiRadius.sm)

        return VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
            skeletonSectionHeader(showsTrailing: true)

            VStack(spacing: ChogumiSpacing.xs) {
                ForEach(0..<SkeletonMetrics.continueRowCount, id: \.self) { _ in
                    HStack(alignment: .center, spacing: ChogumiSpacing.sm) {
                        posterShape
                            .fill(ChogumiColors.skeletonFill)
                            .frame(
                                width: ChogumiControlMetrics.continueRowPosterSize.width,
                                height: ChogumiControlMetrics.continueRowPosterSize.height
                            )

                        VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                            Capsule()
                                .fill(ChogumiColors.skeletonFill)
                                .frame(
                                    width: SkeletonMetrics.continueTitleWidth,
                                    height: ChogumiControlMetrics.skeletonBodyHeight
                                )

                            Capsule()
                                .fill(ChogumiColors.skeletonFill)
                                .frame(maxWidth: .infinity)
                                .frame(height: SkeletonMetrics.gaugeHeight)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        ProgressActionPill(
                            state: .loading,
                            subjectType: .anime,
                            variant: .todayCompact,
                            hitAlignment: .trailing,
                            onAdvance: {},
                            onMarkFinished: {}
                        )
                    }
                    .padding(.horizontal, ChogumiSpacing.sm)
                    .padding(.vertical, ChogumiSpacing.xs)
                    .background {
                        rowShape
                            .fill(ChogumiColors.elevated)
                            .strokeBorder(
                                ChogumiColors.strokeSubtle,
                                lineWidth: ChogumiControlMetrics.strokeBorderWidth
                            )
                    }
                }
            }
            .padding(.horizontal, ChogumiSpacing.md)
        }
    }

    private func skeletonSectionHeader(showsTrailing: Bool) -> some View {
        HStack(alignment: .center) {
            Capsule()
                .fill(ChogumiColors.skeletonFill)
                .frame(
                    width: SkeletonMetrics.headerTitleWidth,
                    height: ChogumiControlMetrics.skeletonHeadingHeight
                )

            Spacer(minLength: ChogumiSpacing.xs)

            if showsTrailing {
                Capsule()
                    .fill(ChogumiColors.skeletonFill)
                    .frame(
                        width: SkeletonMetrics.headerActionWidth,
                        height: ChogumiControlMetrics.skeletonBodyHeight
                    )
            }
        }
        .frame(minHeight: ChogumiControlMetrics.circularIconSide)
        .padding(.horizontal, ChogumiSpacing.md)
    }
}
