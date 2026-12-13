import ChogumiModel
import ChogumiUI
import SwiftUI

nonisolated private enum ScheduleMetrics {
    static let headerTextSpacing: CGFloat = 2
    static let axisVerticalSpacing: CGFloat = ChogumiSpacing.xxs
    static let dotStrokeWidth: CGFloat = 2
    static let titleTopSpacing: CGFloat = 6
}

/// 今日区块 ②：追更时间表（双行天头 + 100% 跨列连续轴线与节点圆点 + 100×133pt 竖版封面行）。
struct TodayScheduleTimelineView: View {
    let groups: [TodayScheduleDayGroup]
    let coverQuality: CoverQuality
    let markOrigin: MarkOrigin
    let container: AppContainer
    let router: AppRouter
    let collectionTypeProvider: (Int) -> CollectionType?
    let onOpenSubject: (Int) -> Void
    let onEditSubject: (SubjectBo) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
            TodaySectionHeader(title: "追更时间表")

            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(groups.enumerated(), id: \.element.id) { index, group in
                        ScheduleDayColumnView(
                            group: group,
                            isLast: index == groups.count - 1,
                            coverQuality: coverQuality,
                            markOrigin: markOrigin,
                            container: container,
                            router: router,
                            collectionTypeProvider: collectionTypeProvider,
                            onOpenSubject: onOpenSubject,
                            onEditSubject: onEditSubject
                        )
                    }
                }
                .padding(.horizontal, ChogumiSpacing.md)
                .padding(.vertical, ChogumiSpacing.xxs)
            }
            .scrollIndicators(.hidden)
        }
    }
}

/// 单日时间轴列布局器：与真实内容及骨架共用同一份固有宽度测量，
/// 确保横向 `2pt` 轴线 100% 铺满本列（含列尾 `16pt` 天间距）无缝直连下一天圆点，末列精准收尾。
struct ScheduleDayColumnLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 3 else { return .zero }
        let headerSize = subviews[0].sizeThatFits(.unspecified)
        let postersSize = subviews[2].sizeThatFits(.unspecified)
        let columnWidth = max(headerSize.width, postersSize.width)
        let axisSize = subviews[1].sizeThatFits(
            ProposedViewSize(width: columnWidth, height: ChogumiControlMetrics.scheduleAxisRowHeight)
        )
        let totalHeight = headerSize.height
            + ScheduleMetrics.axisVerticalSpacing
            + axisSize.height
            + ScheduleMetrics.axisVerticalSpacing
            + postersSize.height
        return CGSize(width: columnWidth, height: totalHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 3 else { return }
        let headerSize = subviews[0].sizeThatFits(.unspecified)
        let postersSize = subviews[2].sizeThatFits(.unspecified)
        let columnWidth = bounds.width
        let axisSize = subviews[1].sizeThatFits(
            ProposedViewSize(width: columnWidth, height: ChogumiControlMetrics.scheduleAxisRowHeight)
        )

        var currentY = bounds.minY
        subviews[0].place(
            at: CGPoint(x: bounds.minX, y: currentY),
            anchor: .topLeading,
            proposal: ProposedViewSize(width: headerSize.width, height: headerSize.height)
        )
        currentY += headerSize.height + ScheduleMetrics.axisVerticalSpacing

        subviews[1].place(
            at: CGPoint(x: bounds.minX, y: currentY),
            anchor: .topLeading,
            proposal: ProposedViewSize(width: columnWidth, height: axisSize.height)
        )
        currentY += axisSize.height + ScheduleMetrics.axisVerticalSpacing

        subviews[2].place(
            at: CGPoint(x: bounds.minX, y: currentY),
            anchor: .topLeading,
            proposal: ProposedViewSize(width: postersSize.width, height: postersSize.height)
        )
    }
}

/// 追更时间表轴线与圆点条（真实天列与骨架列共用）。
struct ScheduleAxisBarView: View {
    let isToday: Bool

    var body: some View {
        ZStack(alignment: .leading) {
            Rectangle()
                .fill(ChogumiColors.strokeSubtle)
                .frame(maxWidth: .infinity)
                .frame(height: ChogumiControlMetrics.scheduleAxisHeight)

            if isToday {
                Circle()
                    .fill(ChogumiColors.accent)
                    .frame(
                        width: ChogumiControlMetrics.scheduleDotSize,
                        height: ChogumiControlMetrics.scheduleDotSize
                    )
            } else {
                Circle()
                    .fill(ChogumiColors.canvas)
                    .strokeBorder(
                        ChogumiColors.inkTertiary,
                        lineWidth: ScheduleMetrics.dotStrokeWidth
                    )
                    .frame(
                        width: ChogumiControlMetrics.scheduleDotSize,
                        height: ChogumiControlMetrics.scheduleDotSize
                    )
            }
        }
        .frame(height: ChogumiControlMetrics.scheduleAxisRowHeight)
        .accessibilityHidden(true)
    }
}

private struct ScheduleDayColumnView: View {
    let group: TodayScheduleDayGroup
    let isLast: Bool
    let coverQuality: CoverQuality
    let markOrigin: MarkOrigin
    let container: AppContainer
    let router: AppRouter
    let collectionTypeProvider: (Int) -> CollectionType?
    let onOpenSubject: (Int) -> Void
    let onEditSubject: (SubjectBo) -> Void

    private var trailingGap: CGFloat {
        isLast ? 0 : ChogumiSpacing.md
    }

    var body: some View {
        ScheduleDayColumnLayout {
            VStack(alignment: .leading, spacing: ScheduleMetrics.headerTextSpacing) {
                Text(verbatim: group.dayWord)
                    .font(ChogumiTypography.cardTitle)
                    .foregroundStyle(group.isToday ? ChogumiColors.accent : ChogumiColors.inkPrimary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)

                Text(verbatim: group.dateText)
                    .font(ChogumiTypography.meta.monospacedDigit())
                    .foregroundStyle(ChogumiColors.inkSecondary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.trailing, trailingGap)
            .accessibilityElement(children: .combine)

            ScheduleAxisBarView(isToday: group.isToday)

            HStack(alignment: .top, spacing: ChogumiSpacing.xs) {
                ForEach(group.items) { item in
                    SchedulePosterCardView(
                        item: item,
                        dayWord: group.dayWord,
                        coverQuality: coverQuality,
                        currentCollectionType: collectionTypeProvider(item.id),
                        markOrigin: markOrigin,
                        container: container,
                        router: router,
                        onOpenSubject: onOpenSubject,
                        onEditSubject: onEditSubject
                    )
                }
            }
            .padding(.trailing, trailingGap)
        }
    }
}

private struct SchedulePosterCardView: View {
    let item: TodayScheduleItem
    let dayWord: String
    let coverQuality: CoverQuality
    let currentCollectionType: CollectionType?
    let markOrigin: MarkOrigin
    let container: AppContainer
    let router: AppRouter
    let onOpenSubject: (Int) -> Void
    let onEditSubject: (SubjectBo) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: openSubject) {
                SubjectPoster(
                    rawURL: item.subject.coverURL,
                    quality: coverQuality,
                    cornerRadius: ChogumiRadius.md
                ) {
                    ChogumiCoverBadgeOverlay(
                        posterCornerRadius: ChogumiRadius.md,
                        topRowOverflow: item.unwatchedBadgeText != nil ? .hideLeadingWhenTight : .truncateLeading,
                        topLeading: {
                            if let timeText = item.timeBadgeText {
                                ChogumiCoverTagBadge(text: timeText)
                            }
                        },
                        topTrailing: {
                            if let unwatchedText = item.unwatchedBadgeText {
                                ChogumiCoverUnwatchedBadge(text: unwatchedText)
                            }
                        },
                        bottomLeading: {
                            SchedulePosterEpisodeBadgeView(
                                fullText: item.episodeBadgeText,
                                compactText: item.compactEpisodeBadgeText
                            )
                        }
                    )
                }
                .frame(
                    width: ChogumiControlMetrics.schedulePosterWidth,
                    height: ChogumiControlMetrics.schedulePosterHeight
                )
                .chogumiCardZoomPosterAnchor(cornerRadius: ChogumiRadius.md)
                .contentShape(ChogumiCornerShape(radius: ChogumiRadius.md))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: accessibilitySummary))
            .subjectCollectionContextMenu(
                subjectId: item.subject.id,
                subjectType: item.subject.type,
                currentCollectionType: currentCollectionType,
                origin: markOrigin,
                cornerRadius: ChogumiRadius.md,
                container: container,
                router: router,
                onOpenDetail: openSubject,
                onEditCollection: editCollection
            )

            Button(action: openSubject) {
                Text(verbatim: item.subject.displayName)
                    .font(ChogumiTypography.meta)
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, ScheduleMetrics.titleTopSpacing)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHidden(true)
        }
        .frame(width: ChogumiControlMetrics.schedulePosterWidth, alignment: .leading)
        .chogumiCardZoomTouchScope(
            target: .subject(id: item.subject.id),
            surface: "today.schedule.\(dayWord)"
        )
    }

    private var accessibilitySummary: String {
        var parts = [item.subject.displayName, dayWord]
        if let time = item.timeBadgeText {
            parts.append(time)
        }
        if !item.episodeBadgeText.isEmpty {
            parts.append(item.episodeBadgeText)
        }
        if item.airedUnwatchedCount > 0 {
            parts.append("未看 \(String(item.airedUnwatchedCount)) 集")
        }
        return parts.joined(separator: "，")
    }

    private func openSubject() {
        SubjectCoverHintCache.shared.record(
            subjectId: item.subject.id,
            coverURL: item.subject.coverURL,
            displayName: item.subject.displayName
        )
        onOpenSubject(item.subject.id)
    }

    private func editCollection() {
        onEditSubject(item.subject)
    }
}

/// 封面左下角下一集角标：常规展示 `"第 N 集"`，超大字号放不下时自动回退为纯数字 `"N"`。
private struct SchedulePosterEpisodeBadgeView: View {
    let fullText: String
    let compactText: String

    var body: some View {
        if !fullText.isEmpty {
            ViewThatFits(in: .horizontal) {
                ChogumiCoverTagBadge(text: fullText)
                    .fixedSize(horizontal: true, vertical: false)

                ChogumiCoverTagBadge(text: compactText)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityHidden(true)
        }
    }
}
