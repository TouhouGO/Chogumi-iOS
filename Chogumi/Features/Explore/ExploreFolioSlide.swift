import ChogumiUI
import CoreMotion
import SwiftUI

struct ExploreFolioSlide<Poster: View, Caption: View>: View {
    let index: Int
    let delta: CGFloat
    let width: CGFloat
    let motionEnabled: Bool
    let poster: Poster
    let caption: Caption

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let outgoing = min(0, delta)
        let incoming = max(0, delta)
        let rotation = index.isMultiple(of: 2) ? 4.5 : -3.5
        HStack(spacing: ChogumiSpacing.sm) {
            caption
                .frame(maxWidth: .infinity, alignment: .leading)
                .opacity(max(0, 1 - abs(delta) * 2))
                .offset(y: -delta * ChogumiSpacing.lg)
            poster
                .modifier(FolioFinish(enabled: motionEnabled && !reduceMotion))
                .rotationEffect(.degrees(reduceMotion ? 0 : rotation + outgoing * 29 + incoming * 9))
                .scaleEffect(1 - incoming * 0.19)
                .offset(
                    x: width * (outgoing * 0.93 + incoming * 0.23),
                    y: width * (sin(outgoing * .pi) * 0.08 + incoming * 0.04)
                )
                .opacity(1 - pow(abs(delta), 3))
        }
        .frame(height: width * ExploreMetrics.folioHeightRatio)
        .padding(.leading, width * 0.056)
        .padding(.trailing, width * 0.074)
    }
}

/// 高频姿态只刷新封面表面，避免重算探索页和邻卡。开始一次新交互后重新取得中性姿态。
private struct FolioFinish: ViewModifier {
    let enabled: Bool
    @Environment(\.scenePhase) private var phase
    @State private var visible = false
    @State private var tilt = CGSize.zero

    func body(content: Content) -> some View {
        let tracking = enabled && visible && phase == .active
        let angle = tracking ? tilt : .zero
        let highlight = 0.44 + angle.width * 0.085 + angle.height * 0.03
        let shape = ChogumiCornerShape(radius: ChogumiRadius.md)
        content
            .background {
                shape.fill(ChogumiColors.elevated.opacity(0.86))
                    .rotationEffect(.degrees(2.4))
                    .offset(x: ChogumiSpacing.xxs, y: ChogumiSpacing.xxs)
                    .shadow(
                        color: .black.opacity(0.26), radius: ExploreMetrics.heroPosterShadowRadius,
                        y: ExploreMetrics.heroPosterShadowY
                    )
            }
            .overlay {
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .white.opacity(0.18), location: 0.46),
                        .init(color: .white.opacity(0.035), location: 0.65),
                        .init(color: .clear, location: 1)
                    ],
                    startPoint: UnitPoint(x: highlight - 0.46, y: 0.36),
                    endPoint: UnitPoint(x: highlight + 0.46, y: 0.64)
                )
                .overlay(alignment: .leading) {
                    Rectangle().fill(.white.opacity(0.36))
                        .frame(width: ChogumiControlMetrics.strokeBorderWidth)
                        .padding(.leading, ChogumiSpacing.sm)
                }
                .clipShape(shape)
                .overlay { shape.strokeBorder(.white.opacity(0.28), lineWidth: ChogumiControlMetrics.strokeHairlineWidth) }
                .allowsHitTesting(false)
            }
            .rotation3DEffect(.degrees(angle.height), axis: (x: 1, y: 0, z: 0))
            .rotation3DEffect(.degrees(angle.width), axis: (x: 0, y: 1, z: 0))
            .onScrollVisibilityChange(threshold: 0.2) { visible = $0 }
            .task(id: tracking) {
                guard tracking else { return }
                await followDevice()
            }
    }

    private func followDevice() async {
        let manager = CMMotionManager()
        guard manager.isDeviceMotionAvailable else { return }
        manager.deviceMotionUpdateInterval = 1.0 / 30
        manager.startDeviceMotionUpdates()
        defer {
            manager.stopDeviceMotionUpdates()
            tilt = .zero
        }
        var reference: CMAttitude?
        while !Task.isCancelled {
            do { try await Task.sleep(for: .milliseconds(33)) } catch { return }
            guard let attitude = manager.deviceMotion?.attitude else { continue }
            guard let reference else {
                reference = attitude
                continue
            }
            attitude.multiply(byInverseOf: reference)
            let x = ExploreCarouselStyle.tilt(radians: attitude.roll)
            let y = ExploreCarouselStyle.tilt(radians: -attitude.pitch)
            let next = CGSize(width: tilt.width + (x - tilt.width) * 0.24, height: tilt.height + (y - tilt.height) * 0.24)
            if abs(next.width - tilt.width) + abs(next.height - tilt.height) > 0.015 {
                tilt = next
            }
        }
    }
}
