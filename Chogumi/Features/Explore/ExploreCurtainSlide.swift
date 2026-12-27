import ChogumiUI
import SwiftUI

/// 左侧画面始终在上层，遮罩随位移连续往返，反向拖动时无需交换两张画的身份。
struct ExploreCurtainSlide<Poster: View, Caption: View>: View {
    let delta: CGFloat
    let context: HeroLayoutContext
    let poster: Poster
    let caption: Caption

    var body: some View {
        let edge = 1 + min(delta, 0) * 1.4
        poster
            .offset(x: context.screenWidth * delta * 0.09)
            .overlay {
                LinearGradient(
                    stops: [
                        .init(color: .black.opacity(0.2), location: 0),
                        .init(color: .clear, location: 0.26),
                        .init(color: .clear, location: 0.51),
                        .init(color: ChogumiColors.canvas.opacity(0.94), location: 0.84),
                        .init(color: ChogumiColors.canvas, location: 1)
                    ],
                    startPoint: .top, endPoint: .bottom
                )
                .allowsHitTesting(false)
            }
            .mask {
                LinearGradient(
                    colors: [.white, .clear],
                    startPoint: UnitPoint(x: edge, y: 0.5),
                    endPoint: UnitPoint(x: edge + 0.4, y: 0.5)
                )
            }
            .mask {
                // 画面下缘露出当前作品原有的氛围背板，让刻度和下方控制台共用同一底色。
                LinearGradient(
                    colors: [.white, .clear],
                    startPoint: UnitPoint(x: 0.5, y: 0.75),
                    endPoint: UnitPoint(x: 0.5, y: 0.98)
                )
            }
            // 转场期间系统会隐藏当前源，静止的邻页不能从下层透出。
            .opacity(min(1, max(0, (1 - abs(delta)) * 10)))
            .visualEffect { [context] artwork, proxy in
                let scale = HeroLayoutMetrics.pinnedArtworkScale(
                    context: context,
                    viewportMinY: proxy.frame(in: .named(HeroViewportSpace.name)).minY
                )
                return artwork.scaleEffect(scale, anchor: .bottom)
            }
            .overlay(alignment: .bottom) {
                caption
                    .padding(.horizontal, ChogumiSpacing.lg)
                    .padding(.bottom, ExploreMetrics.carouselRulerHeight + ChogumiSpacing.xs)
                    .offset(x: delta * ChogumiSpacing.xxxl)
                    .opacity(max(0, 1 - abs(delta) * 2))
                    .allowsHitTesting(false)
            }
    }
}
