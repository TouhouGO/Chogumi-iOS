import ChogumiModel
import ChogumiUI
import SwiftUI

/// 三列海报网格视图：
/// - 三列等宽自适应网格（水平间距 `ChogumiSpacing.sm`，垂直间距 `ChogumiSpacing.lg`），所有状态（含「看过」）均平铺展示、绝不按年份分组；
/// - 海报外置细进度条（`watched` `accent` 叠于 `aired` `accentSoft` 叠于 `surfaceRaised`）；
/// - 单行标题 + 底栏（看过显示评分或年份，在看显示无逗号进度计数与恒定 `42×24pt` `+1` 胶囊）。
struct ProgressPosterGridView: View {
    let items: [UserCollectionBo]
    let coverQuality: CoverQuality
    let markOrigin: MarkOrigin
    let container: AppContainer
    let router: AppRouter
    let collectionTypeProvider: @MainActor (UserCollectionBo) -> CollectionType
    let presentationProvider: @MainActor (UserCollectionBo) -> ProgressGridCellPresentation
    let onOpenSubject: @MainActor (UserCollectionBo) -> Void
    let onAdvance: @MainActor (UserCollectionBo) -> Void
    let onMarkFinished: @MainActor (UserCollectionBo) -> Void
    let onEditCollection: @MainActor (UserCollectionBo) -> Void

    private static let columns: [GridItem] = Array(
        repeating: GridItem(
            .flexible(),
            spacing: ProgressLayoutMetrics.gridHorizontalSpacing,
            alignment: .top
        ),
        count: ProgressLayoutMetrics.gridColumnCount
    )

    var body: some View {
        LazyVGrid(
            columns: Self.columns,
            alignment: .leading,
            spacing: ProgressLayoutMetrics.gridVerticalSpacing
        ) {
            ForEach(items) { item in
                let presentation = presentationProvider(item)
                ProgressPosterGridCellView(
                    item: item,
                    presentation: presentation,
                    currentCollectionType: collectionTypeProvider(item),
                    coverQuality: coverQuality,
                    markOrigin: markOrigin,
                    container: container,
                    router: router,
                    onOpenSubject: {
                        SubjectCoverHintCache.shared.record(
                            subjectId: item.subjectId,
                            coverURL: item.subject?.coverURL,
                            displayName: presentation.title
                        )
                        onOpenSubject(item)
                    },
                    onAdvance: { onAdvance(item) },
                    onMarkFinished: { onMarkFinished(item) },
                    onEditCollection: { onEditCollection(item) }
                )
                .transition(ChogumiTransitionPolicy.inPlaceFadeTransition)
            }
        }
    }
}

private struct ProgressPosterGridCellView: View {
    let item: UserCollectionBo
    let presentation: ProgressGridCellPresentation
    let currentCollectionType: CollectionType
    let coverQuality: CoverQuality
    let markOrigin: MarkOrigin
    let container: AppContainer
    let router: AppRouter
    let onOpenSubject: @MainActor () -> Void
    let onAdvance: @MainActor () -> Void
    let onMarkFinished: @MainActor () -> Void
    let onEditCollection: @MainActor () -> Void

    var body: some View {
        let commentPreview = SubjectCollectionCommentPreview.make(
            for: item,
            coverQuality: coverQuality,
            nowMillis: container.appTime.nowMillis
        )

        ZStack(alignment: .bottomTrailing) {
            VStack(alignment: .leading, spacing: 0) {
                Button(action: onOpenSubject) {
                    SubjectPoster(
                        rawURL: item.subject?.coverURL,
                        quality: coverQuality,
                        cornerRadius: ProgressLayoutMetrics.gridPosterCornerRadius,
                        aspectRatio: ProgressLayoutMetrics.posterAspectRatio
                    )
                    .chogumiCardZoomPosterAnchor(cornerRadius: ProgressLayoutMetrics.gridPosterCornerRadius)
                    .contentShape(ChogumiCornerShape(radius: ProgressLayoutMetrics.gridPosterCornerRadius))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: posterAccessibilityLabel))
                .subjectCollectionContextMenu(
                    subjectId: presentation.subjectId,
                    subjectType: presentation.resolvedSubjectType,
                    currentCollectionType: currentCollectionType,
                    origin: markOrigin,
                    cornerRadius: ProgressLayoutMetrics.gridPosterCornerRadius,
                    commentPreview: commentPreview,
                    container: container,
                    router: router,
                    onOpenDetail: onOpenSubject,
                    onEditCollection: onEditCollection
                )

                Button(action: onOpenSubject) {
                    VStack(alignment: .leading, spacing: ProgressLayoutMetrics.gridCellItemSpacing) {
                        if let slimBar = presentation.slimBar {
                            ProgressGridSlimBarView(model: slimBar)
                                .padding(.top, ChogumiSpacing.xxs)
                        }

                        Text(verbatim: presentation.title)
                            .font(ChogumiTypography.badge)
                            .foregroundStyle(ChogumiColors.inkPrimary)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, ChogumiSpacing.xxs)

                        ProgressGridBottomLeadingView(presentation: presentation)
                    }
                    .padding(.top, ProgressLayoutMetrics.gridCellItemSpacing)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHidden(true)
            }
            .chogumiCardZoomTouchScope(
                target: .subject(id: presentation.subjectId),
                surface: "progress.grid.\(currentCollectionType.rawValue)"
            )

            if presentation.showsCompactActionPill {
                ProgressActionPill(
                    state: presentation.epButtonState,
                    pending: presentation.pending,
                    subjectType: presentation.resolvedSubjectType,
                    variant: .gridCompact,
                    hitAlignment: .bottomTrailing,
                    onAdvance: {
                        ChogumiPushZoomRegistry.shared.clearTouchDown()
                        onAdvance()
                    },
                    onMarkFinished: {
                        ChogumiPushZoomRegistry.shared.clearTouchDown()
                        onMarkFinished()
                    }
                )
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var posterAccessibilityLabel: String {
        if !presentation.isCountLoading,
           let leading = presentation.bottomLeading,
           !leading.text.isEmpty {
            return "\(presentation.title)，\(leading.text)"
        }
        return presentation.title
    }
}

private struct ProgressGridSlimBarView: View {
    let model: ProgressSlimBarModel

    var body: some View {
        if model.isLoading {
            Capsule()
                .fill(ChogumiColors.skeletonFill)
                .frame(height: ProgressLayoutMetrics.gridSlimBarHeight)
                .accessibilityHidden(true)
        } else {
            Canvas { context, size in
                let radius = size.height * 0.5
                let baseRect = CGRect(origin: .zero, size: size)
                context.fill(
                    Path(roundedRect: baseRect, cornerRadius: radius, style: .continuous),
                    with: .color(ChogumiColors.surfaceRaised)
                )

                let airedWidth = max(0, min(size.width, size.width * model.airedFraction))
                if airedWidth > 0 {
                    let airedRect = CGRect(x: 0, y: 0, width: airedWidth, height: size.height)
                    context.fill(
                        Path(roundedRect: airedRect, cornerRadius: radius, style: .continuous),
                        with: .color(ChogumiColors.accentSoft)
                    )
                }

                let watchedWidth = max(0, min(size.width, size.width * model.watchedFraction))
                if watchedWidth > 0 {
                    let watchedRect = CGRect(x: 0, y: 0, width: watchedWidth, height: size.height)
                    context.fill(
                        Path(roundedRect: watchedRect, cornerRadius: radius, style: .continuous),
                        with: .color(ChogumiColors.accent)
                    )
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: ProgressLayoutMetrics.gridSlimBarHeight)
            .clipShape(.capsule)
            .accessibilityHidden(true)
        }
    }
}

private struct ProgressGridBottomLeadingView: View {
    let presentation: ProgressGridCellPresentation

    var body: some View {
        HStack(alignment: .center, spacing: ChogumiSpacing.xxs) {
            if presentation.isCountLoading {
                Capsule()
                    .fill(ChogumiColors.skeletonFill)
                    .frame(
                        width: ProgressLayoutMetrics.skeletonGridMetaWidth,
                        height: ProgressLayoutMetrics.skeletonGridTitleHeight
                    )
                    .accessibilityHidden(true)
            } else if let leading = presentation.bottomLeading {
                Text(verbatim: leading.text)
                    .font(ChogumiTypography.numericBadge)
                    .foregroundStyle(
                        leading.tone == .warningRating
                            ? ChogumiColors.warning
                            : ChogumiColors.inkSecondary
                    )
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            if presentation.showsCompactActionPill {
                Color.clear
                    .frame(
                        width: ProgressLayoutMetrics.gridActionSlotSize.width,
                        height: ProgressLayoutMetrics.gridActionSlotSize.height
                    )
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: ProgressLayoutMetrics.gridActionSlotSize.height, alignment: .leading)
    }
}
