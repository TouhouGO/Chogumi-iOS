import ChogumiModel
import ChogumiUI
import SwiftUI

private enum ContinueMetrics {
    static let filterMenuPillHeight: CGFloat = 30
    static let bookBarHeight: CGFloat = 5
}

/// 今日区块 ③：继续（渐进披露分类 `Menu` + 最多 5 条紧凑列表行 / 顶部全覆盖时单行收合入口）。
struct TodayContinueSectionView: View {
    let items: [TodayContinueItem]
    let chips: [SubjectType]
    let selectedFilter: SubjectType?
    let isCollapsed: Bool
    let pendingVisuals: [Int: EpPendingVisual]
    let coverQuality: CoverQuality
    let markOrigin: MarkOrigin
    let container: AppContainer
    let router: AppRouter
    let collectionTypeProvider: (Int) -> CollectionType?
    let onSelectFilter: (SubjectType?) -> Void
    let onOpenProgress: (SubjectType?) -> Void
    let onOpenSubject: (Int) -> Void
    let onEditCollection: (UserCollectionBo) -> Void
    let onAdvance: (TodayProgressCard) -> Void
    let onMarkFinished: (TodayProgressCard) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                TodayContinueHeaderView(
                    chips: chips,
                    selectedFilter: selectedFilter,
                    onSelectFilter: onSelectFilter,
                    onOpenProgress: onOpenProgress
                )

                VStack(spacing: ChogumiSpacing.xs) {
                    ForEach(items) { item in
                        TodayContinueRowView(
                            item: item,
                            pending: pendingVisuals[item.id],
                            coverQuality: coverQuality,
                            currentCollectionType: collectionTypeProvider(item.id),
                            markOrigin: markOrigin,
                            container: container,
                            router: router,
                            onOpenSubject: onOpenSubject,
                            onEditCollection: onEditCollection,
                            onAdvance: onAdvance,
                            onMarkFinished: onMarkFinished
                        )
                        .transition(.opacity)
                    }
                }
                .padding(.horizontal, ChogumiSpacing.md)
            }
            .animation(
                ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion),
                value: selectedFilter
            )
        } else if isCollapsed {
            TodayContinueCollapsedRowView(onOpenAllProgress: openAllProgress)
                .padding(.horizontal, ChogumiSpacing.md)
        }
    }

    private func openAllProgress() {
        onOpenProgress(nil)
    }
}

private struct TodayContinueHeaderView: View {
    let chips: [SubjectType]
    let selectedFilter: SubjectType?
    let onSelectFilter: (SubjectType?) -> Void
    let onOpenProgress: (SubjectType?) -> Void

    var body: some View {
        HStack(alignment: .center, spacing: ChogumiSpacing.xs) {
            Text(verbatim: "继续")
                .font(ChogumiTypography.sectionTitle)
                .foregroundStyle(ChogumiColors.inkPrimary)

            if chips.count >= 2 {
                Menu {
                    filterOptionButton(for: nil)
                    ForEach(chips, id: \.self) { chip in
                        filterOptionButton(for: chip)
                    }
                } label: {
                    HStack(spacing: ChogumiSpacing.xxs) {
                        Text(verbatim: selectedFilter.displayNameOrAll)
                            .font(ChogumiTypography.badge)
                            .foregroundStyle(ChogumiColors.inkPrimary)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(ChogumiTypography.badge)
                            .foregroundStyle(ChogumiColors.inkSecondary)
                            .accessibilityHidden(true)
                    }
                    .padding(.horizontal, ChogumiSpacing.sm)
                    .frame(height: ContinueMetrics.filterMenuPillHeight)
                    .background {
                        Capsule()
                            .fill(ChogumiColors.surface)
                            .strokeBorder(
                                ChogumiColors.strokeSubtle,
                                lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                            )
                    }
                    .frame(
                        minWidth: ChogumiControlMetrics.circularIconSide,
                        minHeight: ChogumiControlMetrics.circularIconSide,
                        alignment: .leading
                    )
                    .contentShape(.rect)
                }
                .accessibilityLabel(Text(verbatim: "筛选继续分类，当前\(selectedFilter.displayNameOrAll)"))
            }

            Spacer(minLength: ChogumiSpacing.xs)

            Button(action: openFilteredProgress) {
                HStack(spacing: ChogumiSpacing.xxs) {
                    Text(verbatim: "全部")
                        .font(ChogumiTypography.actionSecondary)
                        .foregroundStyle(ChogumiColors.accent)
                    Image(systemName: "chevron.right")
                        .font(ChogumiTypography.actionCompact)
                        .foregroundStyle(ChogumiColors.accent)
                        .accessibilityHidden(true)
                }
                .frame(
                    minWidth: ChogumiControlMetrics.circularIconSide,
                    minHeight: ChogumiControlMetrics.circularIconSide,
                    alignment: .trailing
                )
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: "查看全部\(selectedFilter.displayNameOrAll)在看进度"))
        }
        .padding(.horizontal, ChogumiSpacing.md)
    }

    private func filterOptionButton(for option: SubjectType?) -> some View {
        Button {
            onSelectFilter(option)
        } label: {
            if selectedFilter == option {
                SwiftUI.Label {
                    Text(verbatim: option.displayNameOrAll)
                } icon: {
                    Image(systemName: "checkmark")
                }
            } else {
                Text(verbatim: option.displayNameOrAll)
            }
        }
    }

    private func openFilteredProgress() {
        onOpenProgress(selectedFilter)
    }
}

private struct TodayContinueCollapsedRowView: View {
    let onOpenAllProgress: () -> Void

    var body: some View {
        let shape = ChogumiCornerShape(radius: ChogumiRadius.lg)

        Button(action: onOpenAllProgress) {
            HStack(spacing: ChogumiSpacing.sm) {
                Text(verbatim: "查看全部在看进度")
                    .font(ChogumiTypography.actionSecondary)
                    .foregroundStyle(ChogumiColors.inkPrimary)

                Spacer(minLength: ChogumiSpacing.xs)

                Image(systemName: "chevron.right")
                    .font(ChogumiTypography.actionCompact)
                    .foregroundStyle(ChogumiColors.inkTertiary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, ChogumiSpacing.md)
            .frame(minHeight: ChogumiControlMetrics.primaryButtonMinHeight)
            .background {
                shape
                    .fill(ChogumiColors.elevated)
                    .strokeBorder(
                        ChogumiColors.strokeSubtle,
                        lineWidth: ChogumiControlMetrics.strokeBorderWidth
                    )
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
    }
}

private struct TodayContinueRowView: View {
    let item: TodayContinueItem
    let pending: EpPendingVisual?
    let coverQuality: CoverQuality
    let currentCollectionType: CollectionType?
    let markOrigin: MarkOrigin
    let container: AppContainer
    let router: AppRouter
    let onOpenSubject: (Int) -> Void
    let onEditCollection: (UserCollectionBo) -> Void
    let onAdvance: (TodayProgressCard) -> Void
    let onMarkFinished: (TodayProgressCard) -> Void

    var body: some View {
        let shape = ChogumiCornerShape(radius: ChogumiRadius.lg)
        let subject = item.card.subject

        HStack(alignment: .center, spacing: ChogumiSpacing.sm) {
            Button(action: openSubject) {
                HStack(alignment: .center, spacing: ChogumiSpacing.sm) {
                    SubjectPoster(
                        rawURL: subject.coverURL,
                        quality: coverQuality,
                        cornerRadius: ChogumiRadius.sm
                    )
                    .frame(
                        width: ChogumiControlMetrics.continueRowPosterSize.width,
                        height: ChogumiControlMetrics.continueRowPosterSize.height
                    )

                    VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                        Text(verbatim: subject.displayName)
                            .font(ChogumiTypography.cardTitle)
                            .foregroundStyle(ChogumiColors.inkPrimary)
                            .lineLimit(1)

                        if EpisodeTracking.tracksCounts(subject.type) {
                            TodayBookProgressSummaryView(card: item.card)
                        } else {
                            EpisodeProgressGauge(
                                watched: item.card.watchedCount,
                                aired: item.card.airedCount,
                                total: item.card.totalCount,
                                compact: true
                            )
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)

            ProgressActionPill(
                state: item.card.epButtonState,
                pending: pending,
                subjectType: subject.type,
                variant: .todayCompact,
                hitAlignment: .trailing,
                onAdvance: advanceEpisode,
                onMarkFinished: markFinished
            )
        }
        .padding(.leading, ChogumiSpacing.sm)
        .padding(.trailing, ChogumiSpacing.sm)
        .padding(.vertical, ChogumiSpacing.xs)
        .background {
            shape
                .fill(ChogumiColors.elevated)
                .strokeBorder(
                    ChogumiColors.strokeSubtle,
                    lineWidth: ChogumiControlMetrics.strokeBorderWidth
                )
        }
        .chogumiCardZoomSource(
            target: .subject(id: subject.id),
            surface: "today.continue",
            cornerRadius: ChogumiRadius.lg,
            background: ChogumiColors.elevated
        )
        .subjectCollectionContextMenu(
            subjectId: subject.id,
            subjectType: subject.type,
            currentCollectionType: currentCollectionType,
            origin: markOrigin,
            cornerRadius: ChogumiRadius.lg,
            container: container,
            router: router,
            onOpenDetail: openSubject,
            onEditCollection: editCollection
        )
    }

    private func openSubject() {
        let subject = item.card.subject
        SubjectCoverHintCache.shared.record(
            subjectId: item.collection.subjectId,
            coverURL: subject.coverURL,
            displayName: subject.displayName
        )
        onOpenSubject(item.collection.subjectId)
    }

    private func editCollection() {
        onEditCollection(item.collection)
    }

    private func advanceEpisode() {
        ChogumiPushZoomRegistry.shared.clearTouchDown()
        onAdvance(item.card)
    }

    private func markFinished() {
        ChogumiPushZoomRegistry.shared.clearTouchDown()
        onMarkFinished(item.card)
    }
}

/// 书籍条目在「继续」列表行内的紧凑阅读进度条（不混用动画「集」单位）。
private struct TodayBookProgressSummaryView: View {
    let card: TodayProgressCard

    var body: some View {
        let label = collectionProgressLabel(card.progressCount)
            ?? "读过 \(String(card.bookEpStatus)) 话"
        let fraction = resolvedFraction

        VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
            if let fraction {
                Canvas { context, size in
                    let trackRadius = size.height * 0.5
                    let trackRect = CGRect(origin: .zero, size: size)
                    let trackPath = Path(
                        roundedRect: trackRect,
                        cornerRadius: trackRadius,
                        style: .continuous
                    )
                    context.fill(trackPath, with: .color(ChogumiColors.surfaceRaised))

                    guard fraction > 0, size.width > 0 else { return }
                    let fillWidth = min(size.width, max(size.height, size.width * fraction))
                    let fillRadius = min(size.height, fillWidth) * 0.5
                    let fillRect = CGRect(x: 0, y: 0, width: fillWidth, height: size.height)
                    let fillPath = Path(
                        roundedRect: fillRect,
                        cornerRadius: fillRadius,
                        style: .continuous
                    )
                    context.fill(fillPath, with: .color(ChogumiColors.accent))
                }
                .frame(maxWidth: .infinity)
                .frame(height: ContinueMetrics.bookBarHeight)
                .accessibilityHidden(true)
            }

            Text(verbatim: label)
                .font(ChogumiTypography.meta.monospacedDigit())
                .foregroundStyle(ChogumiColors.inkSecondary)
                .lineLimit(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: label))
    }

    private var resolvedFraction: CGFloat? {
        guard case .known(_, let current, let total) = card.progressCount, total > 0 else {
            return nil
        }
        return min(max(CGFloat(current) / CGFloat(total), 0), 1)
    }
}
