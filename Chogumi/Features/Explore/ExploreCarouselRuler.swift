import ChogumiModel
import ChogumiUI
import SwiftUI

/// 刻度区与海报翻页区分开命中。按住流幕刻度时临时展开缩略图，松开或取消后收起。
struct ExploreCarouselRuler: View {
    let items: [SubjectBo]
    let selection: Int
    let style: ExploreCarouselStyle
    let quality: CoverQuality
    let onSelect: (Int) -> Void

    let touchState: GestureState<Bool>
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width * (style == .curtain ? 0.72 : 0.48)
            let count = ExploreMetrics.carouselTickCount
            let current = Int((CGFloat(selection * (count - 1)) / CGFloat(max(1, items.count - 1))).rounded())
            HStack(spacing: ChogumiSpacing.sm) {
                Text(verbatim: (selection + 1).formatted(.number.precision(.integerLength(2))))
                HStack(spacing: 0) {
                    ForEach(0..<count, id: \.self) { tick in
                        let selected = tick == current
                        Capsule()
                            .fill(selected ? ChogumiColors.accent : ChogumiColors.inkSecondary.opacity(0.45))
                            .frame(
                                width: ChogumiControlMetrics.strokeBorderWidth * (selected ? 2 : 1),
                                height: selected ? ChogumiSpacing.lg : tick.isMultiple(of: 4) ? ChogumiSpacing.sm : ChogumiSpacing.xs
                            )
                            .frame(maxWidth: .infinity)
                    }
                }
                .frame(width: width, height: ExploreMetrics.carouselRulerHeight)
                .contentShape(.rect)
                .simultaneousGesture(
                    DragGesture(minimumDistance: 0)
                        .updating(touchState) { _, value, _ in value = true }
                        .onChanged { value in
                            guard abs(value.translation.width) > abs(value.translation.height) else { return }
                            select(at: value.location.x, width: width)
                        }
                        .onEnded { value in
                            guard abs(value.translation.height) < ChogumiSpacing.sm else { return }
                            select(at: value.location.x, width: width)
                        }
                )
                Text(verbatim: items.count.formatted(.number.precision(.integerLength(2))))
                    .foregroundStyle(ChogumiColors.inkSecondary)
            }
            .font(ChogumiTypography.numericBadge)
            .frame(maxWidth: .infinity)
            .overlay(alignment: .bottom) {
                if touchState.wrappedValue && style == .curtain {
                    thumbnails(width: proxy.size.width)
                        .padding(.bottom, ExploreMetrics.carouselRulerHeight)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .animation(ChogumiMotion.resolved(ChogumiMotion.keycapPress, reducedMotion: reduceMotion), value: touchState.wrappedValue)
        }
        .frame(height: ExploreMetrics.carouselRulerHeight)
        .chogumiWheelSwipeExcluded()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "近期热门"))
        .accessibilityValue(Text(verbatim: "第\(selection + 1)部，共\(items.count)部"))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onSelect(min(items.count - 1, selection + 1))
            case .decrement: onSelect(max(0, selection - 1))
            @unknown default: break
            }
        }
    }

    private func select(at position: CGFloat, width: CGFloat) {
        let index = ExploreCarouselStyle.index(at: position / max(1, width), count: items.count)
        if index != selection { onSelect(index) }
    }

    private func thumbnails(width: CGFloat) -> some View {
        let cardWidth = min(ExploreMetrics.rankingThumbWidth, width * 0.78 / CGFloat(items.count))
        return HStack(spacing: ChogumiSpacing.xxs) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                SubjectPoster(
                    rawURL: item.coverURL, quality: quality, cornerRadius: ChogumiRadius.xs,
                    showsBorder: false, maxPixelSize: ExploreMetrics.logoMaxPixelSize
                )
                .frame(width: cardWidth, height: cardWidth / ExploreMetrics.posterAspectRatio)
                .opacity(selection == index ? 1 : 0.68)
                .scaleEffect(selection == index && !reduceMotion ? 1.2 : 1)
                .offset(y: selection == index && !reduceMotion ? -ChogumiSpacing.sm : 0)
                .zIndex(selection == index ? 1 : 0)
            }
        }
        .padding(ChogumiSpacing.sm)
        .background(.regularMaterial, in: ChogumiCornerShape(radius: ChogumiRadius.lg))
    }
}
