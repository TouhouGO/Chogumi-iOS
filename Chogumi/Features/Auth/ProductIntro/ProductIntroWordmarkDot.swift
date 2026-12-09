import ChogumiUI
import SwiftUI

/// 第 0 页开场字标与 `i` 上飞点：
/// - 排版 `"Chogum" + "ı"`（U+0131），由 `ProductIntroWordmarkDotMetrics` 经 Core Text 测量 `i` 与 `ı` 的字形差，
///   在任意 Dynamic Type 档位下使静止拼合字形与完整 `Chogumi` 字标逐像素一致；
/// - 点的位置与起飞完全不依赖灵动岛、刘海或任何硬件形状，落定在舞台中央并无缝交棒给 `ProductIntroHero`。
struct ProductIntroWordmarkDot: View {
    let elapsed: TimeInterval
    let wordmarkSize: CGFloat
    let wordmarkCenterY: CGFloat
    let containerSize: CGSize
    let stageCoordinateSpace: ProductIntroStageCoordinateSpace
    let stageTopOffset: CGFloat

    private static let tracking: CGFloat = 0

    var body: some View {
        let metrics = ProductIntroWordmarkDotMetrics.measure(
            fontSize: wordmarkSize,
            tracking: Self.tracking
        )
        let wordOriginX = (containerSize.width - metrics.totalWidth) * 0.5
        let wordOriginY = wordmarkCenterY - metrics.totalHeight * 0.5

        let startDotCenter = CGPoint(
            x: wordOriginX + metrics.dotCenterX,
            y: wordOriginY + metrics.dotCenterY
        )
        let targetSeedCenterInStage = stageCoordinateSpace.point(
            x: ProductIntroHeroKeyframe.genesisSeed.centerX,
            y: ProductIntroHeroKeyframe.genesisSeed.centerY
        )
        let targetDotCenter = CGPoint(
            x: targetSeedCenterInStage.x,
            y: stageTopOffset + targetSeedCenterInStage.y
        )
        let targetDotDiameter = stageCoordinateSpace.length(ProductIntroHeroKeyframe.genesisSeed.width)

        let dotState = ProductIntroGenesis.dotState(
            elapsed: elapsed,
            startCenter: startDotCenter,
            startDiameter: metrics.dotDiameter,
            targetCenter: targetDotCenter,
            targetDiameter: targetDotDiameter
        )

        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                ForEach(metrics.letters, id: \.index) { letter in
                    let letterState = ProductIntroGenesis.letterState(
                        index: letter.index,
                        elapsed: elapsed
                    )
                    Text(verbatim: letter.character)
                        .font(.system(size: wordmarkSize, weight: .semibold, design: .default))
                        .foregroundStyle(ChogumiColors.inkPrimary)
                        .fixedSize()
                        .opacity(letterState.opacity)
                        .blur(radius: letterState.blurRadius)
                        .offset(x: letter.originX, y: letterState.offsetY)
                }
            }
            .frame(width: metrics.totalWidth, height: metrics.totalHeight, alignment: .topLeading)
            .offset(x: wordOriginX, y: wordOriginY)

            if dotState.isVisible {
                Capsule()
                    .fill(ChogumiColors.inkPrimary)
                    .frame(width: dotState.size.width, height: dotState.size.height)
                    .opacity(dotState.opacity)
                    .position(dotState.center)
            }
        }
        .frame(width: containerSize.width, height: containerSize.height, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
