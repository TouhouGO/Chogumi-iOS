import ChogumiModel
import ChogumiUI
import SwiftUI

/// 贯穿首次产品介绍全程的唯一主角封面视图：
/// - 始终保持同一个 `SubjectPoster` 身份连续形变（中心、宽高、连续圆角、旋转角），全程不出现两张主角封面；
/// - 第 0 页首次显影时叠加 `inkPrimary` 显影遮罩、饱和度/对比度回正以及取自 `CoverAmbientPalette` 的柔和色晕；
/// - 落墙阶段一边插值至封面墙中心格尺寸与 −8° 倾角，一边平滑淡出化入墙中。
struct ProductIntroHero: View {
    let rawURL: String?
    let coverQuality: CoverQuality
    let placeholderColor: Color
    let ambientPalette: CoverAmbientPalette
    let keyframe: ProductIntroHeroKeyframe
    let stageCoordinateSpace: ProductIntroStageCoordinateSpace
    let stageTopOffset: CGFloat
    let horizontalDragOffset: CGFloat
    let opacity: Double
    let isPage0: Bool
    let genesisReveal: ProductIntroGenesis.HeroRevealState
    let onPaletteResolved: (CoverAmbientPalette) -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let mapped = keyframe.mapped(in: stageCoordinateSpace)
        let glowBaseOpacity = colorScheme == .dark ? 0.30 : 0.42
        let glowOpacity = isPage0 ? glowBaseOpacity * genesisReveal.glowOpacityFactor : 0
        let glowWidth = mapped.width * 1.36
        let glowHeight = mapped.height * 1.36
        let heroShape = ChogumiCornerShape(radius: mapped.cornerRadius)

        ZStack {
            if glowOpacity > 0.001 {
                RoundedRectangle(cornerRadius: mapped.cornerRadius * 1.2, style: .continuous)
                    .fill(
                        RadialGradient(
                            colors: [
                                ambientPalette.profileGlowPrimary(for: colorScheme),
                                ambientPalette.heroAccentWash(for: colorScheme),
                                Color.clear,
                            ],
                            center: .center,
                            startRadius: 0,
                            endRadius: max(glowWidth, glowHeight) * 0.52
                        )
                    )
                    .frame(width: glowWidth, height: glowHeight)
                    .blur(radius: 36)
                    .opacity(glowOpacity)
            }

            SubjectPoster(
                rawURL: rawURL,
                quality: coverQuality,
                cornerRadius: mapped.cornerRadius,
                showsBorder: true,
                maxPixelSize: CoverWallDataSource.tileCoverWidthPx,
                placeholderColor: placeholderColor,
                onPaletteResolved: onPaletteResolved
            ) {
                if genesisReveal.veilOpacity > 0.001 {
                    heroShape
                        .fill(ChogumiColors.inkPrimary)
                        .opacity(genesisReveal.veilOpacity)
                }
            }
            .saturation(genesisReveal.saturation)
            .contrast(genesisReveal.contrast)
            .frame(width: mapped.width, height: mapped.height)
            .shadow(
                color: colorScheme == .dark
                    ? Color.black.opacity(0.60)
                    : ChogumiColors.inkPrimary.opacity(0.16),
                radius: 18,
                x: 0,
                y: 12
            )
            .shadow(
                color: colorScheme == .dark
                    ? Color.black.opacity(0.32)
                    : ChogumiColors.inkPrimary.opacity(0.08),
                radius: 5,
                x: 0,
                y: 3
            )
        }
        .rotationEffect(.degrees(mapped.rotationDegrees))
        .position(
            x: mapped.centerX + horizontalDragOffset,
            y: stageTopOffset + mapped.centerY
        )
        .opacity(opacity)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
