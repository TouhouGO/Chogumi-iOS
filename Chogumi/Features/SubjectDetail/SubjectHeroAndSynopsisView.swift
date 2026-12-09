import ChogumiModel
import ChogumiUI
import SwiftUI

// MARK: - 沉浸式首屏全幅海报背板与前景层（物理贴顶 y = 0、零中段 Tab 栏、零标签墙、零私人备注）

struct SubjectHeroArtworkBackdropView: View {
    let coverURL: String?
    let backdropContext: HeroBackdropContext
    let ambientPalette: CoverAmbientPalette
    let systemColorScheme: ColorScheme
    let onPaletteResolved: (CoverAmbientPalette) -> Void

    var body: some View {
        let placeholder = ambientPalette.subjectPageBackgroundColor(for: systemColorScheme)

        HeroProgressiveBlurArtworkBackdrop(
            backdropContext: backdropContext,
            ambientPalette: ambientPalette,
            systemColorScheme: systemColorScheme
        ) {
            SubjectPoster(
                rawURL: coverURL,
                quality: .original,
                cornerRadius: 0,
                alignment: .top,
                showsBorder: false,
                maxPixelSize: nil,
                placeholderColor: placeholder,
                paletteVisibleAspectRatio: backdropContext.visibleAspectRatio,
                onPaletteResolved: onPaletteResolved
            )
        } blurredArtwork: {
            SubjectPoster(
                rawURL: coverURL,
                quality: .auto,
                cornerRadius: 0,
                alignment: .bottom,
                showsBorder: false,
                maxPixelSize: SubjectDetailMetrics.heroBlurredBackdropWidthPx,
                placeholderColor: placeholder
            )
        }
    }
}

struct SubjectHeroForegroundView: View {
    let presentation: SubjectHeroPresentation
    var infoTransitionSourceID: ChogumiTransitionSourceID? = nil
    var transitionNamespace: Namespace.ID? = nil
    let onOpenStats: @MainActor () -> Void
    let onOpenInfoAndTags: @MainActor () -> Void

    var body: some View {
        VStack(spacing: ChogumiSpacing.sm) {
            Text(verbatim: presentation.displayTitle)
                .font(ChogumiTypography.heroTitle)
                .foregroundStyle(ChogumiColors.inkPrimary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .frame(maxWidth: SubjectDetailMetrics.heroTitleMaxWidth)

            if !presentation.metaParts.isEmpty {
                MetaText(
                    presentation.metaParts,
                    font: ChogumiTypography.meta,
                    color: ChogumiColors.inkSecondary,
                    lineLimit: 1
                )
            }

            SubjectHeroGlassPillsView(
                scorePill: presentation.scorePill,
                infoTitle: presentation.infoAndTagsPillTitle,
                infoTransitionSourceID: infoTransitionSourceID,
                transitionNamespace: transitionNamespace,
                onOpenStats: onOpenStats,
                onOpenInfoAndTags: onOpenInfoAndTags
            )
            .padding(.top, ChogumiSpacing.xxs)
        }
        .padding(.horizontal, ChogumiSpacing.md)
        .padding(.bottom, SubjectDetailMetrics.heroContentBottomPadding)
        .frame(maxWidth: .infinity)
    }
}

// MARK: - 3 行折叠简介（仅在 hasFullDetail 就绪后渲染，未就绪展示骨架行防跳高）

struct SubjectCollapsibleSynopsisView: View {
    let slot: SubjectSlotFill<String>

    var body: some View {
        switch slot {
        case .absent:
            EmptyView()

        case .placeholder:
            VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                ForEach(0..<SubjectDetailMetrics.synopsisSkeletonLineCount, id: \.self) { index in
                    ChogumiCornerShape(radius: ChogumiRadius.xs)
                        .fill(ChogumiColors.skeletonFill)
                        .frame(
                            maxWidth: index == SubjectDetailMetrics.synopsisSkeletonLineCount - 1
                                ? ChogumiControlMetrics.skeletonTrailingLineWidth
                                : .infinity
                        )
                        .frame(height: ChogumiControlMetrics.skeletonBodyHeight)
                }
            }
            .padding(.horizontal, ChogumiSpacing.md)
            .accessibilityHidden(true)

        case .real(let summary):
            CollapsibleTextBlock(
                text: summary,
                collapsedLineLimit: SubjectDetailMetrics.synopsisCollapsedLineLimit,
                font: ChogumiTypography.body,
                foregroundColor: ChogumiColors.inkSecondary,
                lineSpacing: ChogumiSpacing.xxs,
                buttonAlignment: .trailing
            )
            .padding(.horizontal, ChogumiSpacing.md)
        }
    }
}
