import ChogumiModel
import ChogumiUI
import SwiftUI

/// 今日区块 ①：待看（置顶标准 3:4 竖版海报卡横滑，原位递增不跳位）。
struct TodayToWatchSectionView: View {
    let items: [TodayToWatchItem]
    let pendingVisuals: [Int: EpPendingVisual]
    let coverQuality: CoverQuality
    let markOrigin: MarkOrigin
    let container: AppContainer
    let router: AppRouter
    let collectionTypeProvider: (Int) -> CollectionType?
    let onOpenSubject: (Int) -> Void
    let onEditSubject: (SubjectBo) -> Void
    let onAdvance: (TodayProgressCard) -> Void
    let onMarkFinished: (TodayProgressCard) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
            TodaySectionHeader(title: "待看")

            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: ChogumiSpacing.sm) {
                    ForEach(items) { item in
                        TodayToWatchCardView(
                            item: item,
                            pending: pendingVisuals[item.id],
                            coverQuality: coverQuality,
                            currentCollectionType: collectionTypeProvider(item.id),
                            markOrigin: markOrigin,
                            container: container,
                            router: router,
                            onOpenSubject: onOpenSubject,
                            onEditSubject: onEditSubject,
                            onAdvance: onAdvance,
                            onMarkFinished: onMarkFinished
                        )
                    }
                }
                .padding(.horizontal, ChogumiSpacing.md)
            }
            .scrollIndicators(.hidden)
        }
    }
}

/// 单张「待看」竖版海报卡（`138×184pt` 连续圆角封面 + 右上未看数角标 + 单行标题 + 左对齐进度胶囊）。
private struct TodayToWatchCardView: View {
    let item: TodayToWatchItem
    let pending: EpPendingVisual?
    let coverQuality: CoverQuality
    let currentCollectionType: CollectionType?
    let markOrigin: MarkOrigin
    let container: AppContainer
    let router: AppRouter
    let onOpenSubject: (Int) -> Void
    let onEditSubject: (SubjectBo) -> Void
    let onAdvance: (TodayProgressCard) -> Void
    let onMarkFinished: (TodayProgressCard) -> Void

    var body: some View {
        let subject = item.card.subject

        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Button(action: openSubject) {
                    SubjectPoster(
                        rawURL: subject.coverURL,
                        quality: coverQuality,
                        cornerRadius: ChogumiRadius.lg
                    ) {
                        ChogumiCoverBadgeOverlay(
                            posterCornerRadius: ChogumiRadius.lg,
                            topTrailing: {
                                if let badgeText = item.unwatchedBadgeText {
                                    ChogumiCoverUnwatchedBadge(text: badgeText)
                                }
                            }
                        )
                    }
                    .frame(
                        width: ChogumiControlMetrics.toWatchPosterWidth,
                        height: ChogumiControlMetrics.toWatchPosterHeight
                    )
                    .chogumiCardZoomPosterAnchor(cornerRadius: ChogumiRadius.lg)
                    .contentShape(ChogumiCornerShape(radius: ChogumiRadius.lg))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: posterAccessibilityLabel))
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

                Button(action: openSubject) {
                    Text(verbatim: subject.displayName)
                        .font(ChogumiTypography.cardTitle)
                        .foregroundStyle(ChogumiColors.inkPrimary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, ChogumiSpacing.xs)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHidden(true)
            }
            .chogumiCardZoomTouchScope(
                target: .subject(id: subject.id),
                surface: "today.toWatch"
            )

            ProgressActionPill(
                state: item.card.epButtonState,
                pending: pending,
                subjectType: subject.type,
                variant: .toWatch,
                hitAlignment: .leading,
                onAdvance: advanceEpisode,
                onMarkFinished: markFinished
            )
        }
        .frame(width: ChogumiControlMetrics.toWatchPosterWidth, alignment: .leading)
    }

    private var posterAccessibilityLabel: String {
        let name = item.card.subject.displayName
        if item.airedUnwatchedCount > 0 {
            return "\(name)，\(String(item.airedUnwatchedCount)) 集已播待看"
        }
        return name
    }

    private func openSubject() {
        let subject = item.card.subject
        SubjectCoverHintCache.shared.record(
            subjectId: subject.id,
            coverURL: subject.coverURL,
            displayName: subject.displayName
        )
        onOpenSubject(subject.id)
    }

    private func editCollection() {
        onEditSubject(item.card.subject)
    }

    private func advanceEpisode() {
        onAdvance(item.card)
    }

    private func markFinished() {
        onMarkFinished(item.card)
    }
}
