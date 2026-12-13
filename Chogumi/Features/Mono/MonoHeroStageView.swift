import ChogumiModel
import ChogumiUI
import SwiftUI

// MARK: - 统一单肖像径向氛围舞台（角色与人物共用，严禁海报墙拼贴背板）

/// 角色与人物详情顶部单肖像舞台：
/// - 居中 `112×112pt` 正圆肖像（有图异步提取 `CoverAmbientPalette` 生成柔和顶部径向氛围光晕；无图回退 `MonoCircularCrestView` 双色圆形纹章，绝不借用作品封面）；
/// - 居中主标题、原名（异于主标题时）、无圆点 `MetaText`（职业 + `monoFacts` + 收藏人数）、角色代表声优胶囊与 3 行可折叠简介。
struct MonoHeroStageView: View {
    let hero: MonoHeroPresentation
    var observedRestingTopInset: CGFloat? = nil
    var voiceActorsSheetSourceID: ChogumiTransitionSourceID? = nil
    var transitionNamespace: Namespace.ID? = nil
    let onPaletteResolved: (CoverAmbientPalette) -> Void
    let onOpenVoiceActor: @MainActor (MonoVoiceActorItem) -> Void
    let onOpenVoiceActorsSheet: @MainActor () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.chogumiMediaURLResolver) private var mediaURLResolver
    @Environment(\.chogumiImageViewer) private var imageViewer

    var body: some View {
        VStack(spacing: ChogumiSpacing.md) {
            portraitStage

            identityBlock

            if let primaryVoiceActor = hero.primaryVoiceActor {
                voiceActorPill(primaryVoiceActor)
            }

            if !hero.summary.isEmpty {
                CollapsibleTextBlock(
                    text: hero.summary,
                    collapsedLineLimit: MonoLayoutMetrics.summaryCollapsedLineLimit
                )
                .padding(.top, ChogumiSpacing.xxs)
            }
        }
        .padding(.horizontal, ChogumiSpacing.lg)
        .padding(.top, ChogumiSpacing.sm)
        .padding(.bottom, ChogumiSpacing.xs)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var portraitStage: some View {
        let restingTop = observedRestingTopInset
        let isReducedMotion = reduceMotion
        let portraitSourceID = ChogumiTransitionSourceID.imageViewer(
            surface: "monoDetail",
            section: "heroPortrait",
            itemID: "\(hero.monoType.rawValue):\(hero.id)"
        )
        let avatar = MonoCircularAvatarView(
            rawURL: hero.portraitURL,
            name: hero.title,
            seed: hero.id,
            size: MonoLayoutMetrics.heroPortraitSize,
            quality: .large,
            onPaletteResolved: onPaletteResolved
        )
        .visualEffect { content, proxy in
            let pullDown: CGFloat = if let restingTop {
                max(0, proxy.frame(in: .global).minY - (restingTop + ChogumiSpacing.sm))
            } else {
                0
            }
            let scale = MonoPresentation.portraitPullDownScale(
                pullDown: pullDown,
                reduceMotion: isReducedMotion
            )
            return content.scaleEffect(scale, anchor: .bottom)
        }
        .chogumiImageViewerSource(
            id: portraitSourceID,
            cornerRadius: MonoLayoutMetrics.heroPortraitSize / 2,
            isCircular: true,
            contentMode: .aspectFill(verticalAlignment: .top),
            hidesSourceDuringFlight: true
        )

        if let portraitRequest = ImageViewerRequest.portrait(
            rawURL: hero.portraitURL,
            resolver: mediaURLResolver,
            sourceID: portraitSourceID
        ) {
            Button {
                imageViewer(portraitRequest)
            } label: {
                avatar
            }
            .buttonStyle(ChogumiTactileKeyButtonStyle())
            .accessibilityLabel(Text(verbatim: "查看 \(hero.title) 肖像大图"))
        } else {
            avatar
                .accessibilityLabel(Text(verbatim: "\(hero.title)肖像"))
        }
    }

    private var identityBlock: some View {
        VStack(spacing: ChogumiSpacing.xs) {
            Text(verbatim: hero.title)
                .font(ChogumiTypography.heroTitle)
                .foregroundStyle(ChogumiColors.inkPrimary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            if let originalName = hero.originalName {
                Text(verbatim: originalName)
                    .font(ChogumiTypography.meta)
                    .foregroundStyle(ChogumiColors.inkSecondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }

            if !hero.metaParts.isEmpty {
                MetaText(
                    hero.metaParts,
                    font: ChogumiTypography.meta,
                    color: ChogumiColors.inkSecondary,
                    lineLimit: 2
                )
                .multilineTextAlignment(.center)
                .padding(.top, ChogumiSpacing.xxs)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func voiceActorPill(_ actor: MonoVoiceActorItem) -> some View {
        let isMultiple = hero.hasMultipleVoiceActors
        let accessibilityLabel = hero.voiceActorPillAccessibilityLabel ?? "配音 \(actor.name)"

        return Button {
            if isMultiple {
                onOpenVoiceActorsSheet()
            } else {
                MonoPortraitHintCache.shared.record(
                    type: .person,
                    id: actor.id,
                    portraitURL: actor.avatarURL,
                    name: actor.name
                )
                onOpenVoiceActor(actor)
            }
        } label: {
            HStack(spacing: ChogumiSpacing.xs) {
                MonoCircularAvatarView(
                    rawURL: actor.avatarURL,
                    name: actor.name,
                    seed: actor.id,
                    size: MonoLayoutMetrics.heroVoiceActorAvatarSize
                )

                HStack(spacing: ChogumiSpacing.xxs) {
                    Text(verbatim: "CV \(actor.name)")
                        .font(ChogumiTypography.badge)
                        .foregroundStyle(ChogumiColors.inkPrimary)
                        .lineLimit(1)

                    if let countSuffix = hero.voiceActorPillCountSuffix {
                        Text(verbatim: countSuffix)
                            .font(ChogumiTypography.badge.monospacedDigit())
                            .foregroundStyle(ChogumiColors.inkSecondary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }

                Image(systemName: isMultiple ? "chevron.down" : "chevron.right")
                    .font(.system(.caption2, design: .default, weight: .semibold))
                    .foregroundStyle(ChogumiColors.inkTertiary)
                    .accessibilityHidden(true)
            }
            .padding(.leading, ChogumiSpacing.xs)
            .padding(.trailing, ChogumiSpacing.sm)
            .padding(.vertical, ChogumiSpacing.xs)
            .frame(minHeight: ChogumiControlMetrics.secondaryButtonMinHeight)
            .background {
                Capsule()
                    .fill(ChogumiColors.elevated)
                    .strokeBorder(
                        ChogumiColors.strokeSubtle,
                        lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                    )
            }
            .frame(minHeight: ChogumiControlMetrics.secondaryButtonHitHeight)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: accessibilityLabel))
        .chogumiZoomSource(
            id: isMultiple ? voiceActorsSheetSourceID : nil,
            in: transitionNamespace,
            cornerRadius: ChogumiControlMetrics.secondaryButtonMinHeight / 2
        )
    }
}

// MARK: - 同构首屏加载骨架

/// 角色与人物详情同构骨架：保持 `112×112pt` 正圆肖像与横向 `3:4` 作品海报轨占位几何一致，避免内容落定跳动；
/// 若从列表已带入已知肖像提示，则在详情接口尚在途时首帧即刻呈现已缓存头像与氛围光晕并同步预热高清原图，杜绝首字纹章或灰圆闪屏。
struct MonoPageSkeletonView: View {
    var monoId: Int = 0
    var previewPortraitURL: String? = nil
    var previewName: String? = nil
    var ambientPalette: CoverAmbientPalette? = nil
    var onPaletteResolved: ((CoverAmbientPalette) -> Void)? = nil

    var body: some View {
        let trimmedPreviewURL = previewPortraitURL?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        ScrollView(.vertical) {
            VStack(spacing: ChogumiSpacing.xl) {
                VStack(spacing: ChogumiSpacing.md) {
                    if !trimmedPreviewURL.isEmpty {
                        MonoCircularAvatarView(
                            rawURL: trimmedPreviewURL,
                            name: previewName ?? "",
                            seed: monoId,
                            size: MonoLayoutMetrics.heroPortraitSize,
                            quality: .large,
                            onPaletteResolved: onPaletteResolved
                        )
                    } else {
                        Circle()
                            .fill(ChogumiColors.skeletonFill)
                            .frame(
                                width: MonoLayoutMetrics.heroPortraitSize,
                                height: MonoLayoutMetrics.heroPortraitSize
                            )
                    }

                    VStack(spacing: ChogumiSpacing.xs) {
                        Capsule()
                            .fill(ChogumiColors.skeletonFill)
                            .frame(width: 148, height: ChogumiControlMetrics.skeletonHeadingHeight)

                        Capsule()
                            .fill(ChogumiColors.skeletonFill.opacity(0.7))
                            .frame(width: 196, height: ChogumiSpacing.sm)
                    }

                    VStack(spacing: ChogumiSpacing.xs) {
                        Capsule()
                            .fill(ChogumiColors.skeletonFill)
                            .frame(maxWidth: .infinity)
                            .frame(height: ChogumiSpacing.sm)
                        Capsule()
                            .fill(ChogumiColors.skeletonFill.opacity(0.75))
                            .frame(maxWidth: .infinity)
                            .frame(height: ChogumiSpacing.sm)
                    }
                    .padding(.top, ChogumiSpacing.xs)
                }
                .padding(.horizontal, ChogumiSpacing.lg)
                .padding(.top, ChogumiSpacing.sm)

                VStack(alignment: .leading, spacing: ChogumiSpacing.md) {
                    Capsule()
                        .fill(ChogumiColors.skeletonFill)
                        .frame(
                            width: ChogumiControlMetrics.skeletonHeadingWidth,
                            height: ChogumiControlMetrics.skeletonHeadingHeight
                        )
                        .padding(.horizontal, ChogumiSpacing.lg)

                    ScrollView(.horizontal) {
                        HStack(alignment: .top, spacing: ChogumiSpacing.sm) {
                            ForEach(0..<MonoLayoutMetrics.worksRailSkeletonCount, id: \.self) { _ in
                                VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                                    ChogumiCornerShape(radius: ChogumiRadius.md)
                                        .fill(ChogumiColors.skeletonFill)
                                        .aspectRatio(MonoLayoutMetrics.worksPosterAspectRatio, contentMode: .fit)

                                    Capsule()
                                        .fill(ChogumiColors.skeletonFill.opacity(0.75))
                                        .frame(height: ChogumiSpacing.sm)
                                }
                                .frame(width: MonoLayoutMetrics.worksRailCardWidth)
                            }
                        }
                        .padding(.horizontal, ChogumiSpacing.lg)
                    }
                    .scrollIndicators(.hidden)
                    .scrollDisabled(true)
                }
            }
            .padding(.bottom, ChogumiSpacing.xxxl)
        }
        .scrollIndicators(.hidden)
        .scrollEdgeEffectStyle(.soft, for: .top)
        .background {
            if let ambientPalette {
                MonoAmbientStageBackdrop(
                    palette: ambientPalette,
                    stageHeight: MonoLayoutMetrics.heroStageRadialHeight
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .clipped()
                .ignoresSafeArea(edges: .top)
            }
        }
        .chogumiCanvasBackground()
        .accessibilityHidden(true)
    }
}
