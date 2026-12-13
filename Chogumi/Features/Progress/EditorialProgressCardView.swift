import ChogumiModel
import ChogumiUI
import SwiftUI

/// 列表模式编辑态进度卡片：
/// - `16pt` 连续曲率圆角表面（`ChogumiColors.elevated` + 发丝描边，`12pt` 内边距，`72×102pt` 同心圆角 `8pt` 海报）；
/// - 顶行：作品标题 + 右侧个人评分徽标（不展示类型、年份、已播未看眉栏）；
/// - 中段：共享六档 `EpisodeProgressGauge` 或书籍双轨 `BookDualProgressGauge`；
/// - 底栏：左侧无逗号 `collectionProgressLabel` + 右侧恒定 `90×28pt` 动作槽位，外层解耦挂载长按收藏上下文菜单；
/// - 底部可选：当共享 `showListComments` 开启且条目存在短评时，在卡片底部无框呈现 1 行静默短评摘录，零位移影响主内容与打卡控件。
struct EditorialProgressCardView: View {
    let item: UserCollectionBo
    let presentation: ProgressCardPresentation
    let currentCollectionType: CollectionType
    let coverQuality: CoverQuality
    let markOrigin: MarkOrigin
    let container: AppContainer
    let router: AppRouter
    let onOpenSubject: @MainActor () -> Void
    let onAdvance: @MainActor () -> Void
    let onMarkFinished: @MainActor () -> Void
    let onStartDoing: @MainActor () -> Void
    let onEditCollection: @MainActor () -> Void

    var body: some View {
        let cardShape = ChogumiCornerShape(radius: ProgressLayoutMetrics.listCardCornerRadius)
        let commentPreview = SubjectCollectionCommentPreview.make(
            for: item,
            coverQuality: coverQuality,
            nowMillis: container.appTime.nowMillis
        )

        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .bottomTrailing) {
                Button(action: onOpenSubject) {
                    EditorialProgressCardMainContent(
                        coverURL: item.subject?.coverURL,
                        coverQuality: coverQuality,
                        presentation: presentation
                    )
                }
                .buttonStyle(.plain)

                EditorialProgressCardInteractiveSlot(
                    presentation: presentation,
                    onAdvance: {
                        ChogumiPushZoomRegistry.shared.clearTouchDown()
                        onAdvance()
                    },
                    onMarkFinished: {
                        ChogumiPushZoomRegistry.shared.clearTouchDown()
                        onMarkFinished()
                    },
                    onStartDoing: {
                        ChogumiPushZoomRegistry.shared.clearTouchDown()
                        onStartDoing()
                    }
                )
            }

            if let commentExcerpt = presentation.commentExcerpt {
                Button(action: onOpenSubject) {
                    VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                        Rectangle()
                            .fill(ChogumiColors.strokeSubtle)
                            .frame(height: ChogumiControlMetrics.strokeHairlineWidth)
                            .accessibilityHidden(true)

                        Text(verbatim: commentExcerpt)
                            .font(ChogumiTypography.badge)
                            .foregroundStyle(ChogumiColors.inkTertiary)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, ProgressLayoutMetrics.listCardPadding)
                    .padding(.bottom, ProgressLayoutMetrics.listCardPadding)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        .background {
            cardShape
                .fill(ChogumiColors.elevated)
                .strokeBorder(
                    ChogumiColors.strokeSubtle,
                    lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                )
        }
        .clipShape(cardShape)
        .accessibilityElement(children: .contain)
        .chogumiCardZoomSource(
            target: .subject(id: presentation.subjectId),
            surface: "progress.list.\(currentCollectionType.rawValue)",
            cornerRadius: ProgressLayoutMetrics.listCardCornerRadius,
            background: ChogumiColors.elevated
        )
        .subjectCollectionContextMenu(
            subjectId: presentation.subjectId,
            subjectType: presentation.resolvedSubjectType,
            currentCollectionType: currentCollectionType,
            origin: markOrigin,
            cornerRadius: ProgressLayoutMetrics.listCardCornerRadius,
            commentPreview: commentPreview,
            container: container,
            router: router,
            onOpenDetail: onOpenSubject,
            onEditCollection: onEditCollection
        )
    }
}

private struct EditorialProgressCardMainContent: View {
    let coverURL: String?
    let coverQuality: CoverQuality
    let presentation: ProgressCardPresentation

    var body: some View {
        HStack(alignment: .top, spacing: ProgressLayoutMetrics.listColumnSpacing) {
            SubjectPoster(
                rawURL: coverURL,
                quality: coverQuality,
                cornerRadius: ProgressLayoutMetrics.listPosterCornerRadius
            )
            .frame(
                width: ProgressLayoutMetrics.listPosterSize.width,
                height: ProgressLayoutMetrics.listPosterSize.height
            )

            VStack(alignment: .leading, spacing: ProgressLayoutMetrics.listRowSpacing) {
                HStack(alignment: .firstTextBaseline, spacing: ChogumiSpacing.xs) {
                    Text(verbatim: presentation.title)
                        .font(ChogumiTypography.cardTitle)
                        .foregroundStyle(ChogumiColors.inkPrimary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    if let rating = presentation.ratingBadgeText {
                        Text(verbatim: rating)
                            .font(ChogumiTypography.numericBadge)
                            .foregroundStyle(ChogumiColors.warning)
                            .lineLimit(1)
                            .fixedSize()
                    }
                }

                EditorialCardGaugeRow(presentation: presentation)

                Spacer(minLength: 0)

                EditorialCardBottomRow(presentation: presentation)
            }
            .frame(
                minHeight: ProgressLayoutMetrics.listPosterSize.height,
                alignment: .topLeading
            )
        }
        .padding(ProgressLayoutMetrics.listCardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
    }
}

private struct EditorialCardGaugeRow: View {
    let presentation: ProgressCardPresentation

    var body: some View {
        switch presentation.gauge {
        case .episodes(let watched, let aired, let total):
            EpisodeProgressGauge(watched: watched, aired: aired, total: total)

        case .book(let bookModel):
            BookDualProgressGauge(model: bookModel)

        case .loading:
            Capsule()
                .fill(ChogumiColors.skeletonFill)
                .frame(height: ProgressLayoutMetrics.gaugeSkeletonHeight)
                .frame(maxWidth: .infinity)
                .accessibilityHidden(true)

        case .none:
            if !presentation.secondaryTagsPreview.isEmpty {
                MetaText(presentation.secondaryTagsPreview)
            }
        }
    }
}

private struct EditorialCardBottomRow: View {
    let presentation: ProgressCardPresentation

    var body: some View {
        HStack(alignment: .center, spacing: ChogumiSpacing.xs) {
            if let progressLabel = presentation.progressLabel {
                Text(verbatim: progressLabel)
                    .font(ChogumiTypography.meta.monospacedDigit())
                    .foregroundStyle(ChogumiColors.inkSecondary)
                    .lineLimit(1)
            } else if presentation.gauge == .loading {
                Capsule()
                    .fill(ChogumiColors.skeletonFill)
                    .frame(
                        width: ProgressLayoutMetrics.skeletonProgressLabelWidth,
                        height: ProgressLayoutMetrics.skeletonMetaHeight
                    )
                    .accessibilityHidden(true)
            }

            Spacer(minLength: 0)

            switch presentation.trailingSlot {
            case .statusBadge(let title):
                EditorialStatusPillView(title: title)

            case .actionPill, .wishStartButton:
                Color.clear
                    .frame(
                        width: ProgressLayoutMetrics.listActionSlotSize.width,
                        height: ProgressLayoutMetrics.listActionSlotSize.height
                    )
                    .accessibilityHidden(true)
            }
        }
    }
}

private struct EditorialProgressCardInteractiveSlot: View {
    let presentation: ProgressCardPresentation
    let onAdvance: @MainActor () -> Void
    let onMarkFinished: @MainActor () -> Void
    let onStartDoing: @MainActor () -> Void

    var body: some View {
        switch presentation.trailingSlot {
        case .actionPill(let epState):
            ProgressActionPill(
                state: epState,
                pending: presentation.pending,
                subjectType: presentation.resolvedSubjectType,
                variant: .progressList,
                hitAlignment: .bottomTrailing,
                onAdvance: onAdvance,
                onMarkFinished: onMarkFinished
            )
            .padding(.trailing, ProgressLayoutMetrics.listCardPadding)
            .padding(.bottom, ProgressLayoutMetrics.listCardPadding)

        case .wishStartButton(let title):
            WishStartActionButton(title: title, action: onStartDoing)
                .padding(.trailing, ProgressLayoutMetrics.listCardPadding)
                .padding(.bottom, ProgressLayoutMetrics.listCardPadding)

        case .statusBadge:
            EmptyView()
        }
    }
}

private struct WishStartActionButton: View {
    let title: String
    let action: @MainActor () -> Void

    var body: some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(ChogumiTypography.actionCompact)
                .foregroundStyle(ChogumiColors.accent)
                .lineLimit(1)
                .frame(
                    width: ProgressLayoutMetrics.listActionSlotSize.width,
                    height: ProgressLayoutMetrics.listActionSlotSize.height
                )
                .background {
                    Capsule()
                        .fill(ChogumiColors.accentSoft)
                        .strokeBorder(
                            ChogumiColors.strokeSubtle,
                            lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                        )
                }
                .frame(
                    minWidth: ChogumiControlMetrics.circularIconSide,
                    minHeight: ChogumiControlMetrics.circularIconSide,
                    alignment: .bottomTrailing
                )
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: title))
    }
}

private struct EditorialStatusPillView: View {
    let title: String

    var body: some View {
        Text(verbatim: title)
            .font(ChogumiTypography.actionCompact)
            .foregroundStyle(ChogumiColors.inkSecondary)
            .lineLimit(1)
            .frame(
                width: ProgressLayoutMetrics.listActionSlotSize.width,
                height: ProgressLayoutMetrics.listActionSlotSize.height
            )
            .background {
                Capsule()
                    .fill(ChogumiColors.surface)
                    .strokeBorder(
                        ChogumiColors.strokeSubtle,
                        lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                    )
            }
    }
}
