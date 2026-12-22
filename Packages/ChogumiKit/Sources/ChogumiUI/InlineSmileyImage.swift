import QuartzCore
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// 行内表情的尺寸由混排器预先确定。播放时只换图层内容，避免动图逐帧更新整串楼层的布局和文字。
struct InlineSmileyImage: View {
    let decoded: DecodedImage
    let pixelated: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        #if canImport(UIKit)
        if case .animated(let frames, _) = decoded, frames.count > 1, !reduceMotion {
            AnimatedSmileyLayer(frames: frames, pixelated: pixelated)
        } else if let image = decoded.primaryCGImage {
            fitted(Image(decorative: image, scale: decoded.displayScale, orientation: .up))
        }
        #else
        DecodedImageDisplayView(decoded: decoded, content: fitted)
        #endif
    }

    private func fitted(_ image: Image) -> some View {
        image.resizable().interpolation(pixelated ? .none : .high).scaledToFit()
    }

    /// 离散插值的 n 张位图需要 n + 1 个分界点，最后一帧一直显示到周期末。
    static func animation(for frames: [DecodedImageFrame]) -> CAKeyframeAnimation? {
        let duration = DecodedImage.animated(frames).totalDuration
        guard frames.count > 1, duration.isFinite, duration > 0 else { return nil }
        var elapsed: TimeInterval = 0
        var times: [NSNumber] = [0]
        for frame in frames {
            elapsed += frame.duration
            times.append(NSNumber(value: elapsed / duration))
        }
        let animation = CAKeyframeAnimation(keyPath: #keyPath(CALayer.contents))
        animation.calculationMode = .discrete
        animation.values = frames.map(\.cgImage)
        animation.keyTimes = times
        animation.duration = duration
        animation.repeatCount = .infinity
        return animation
    }
}

#if canImport(UIKit)
private struct AnimatedSmileyLayer: UIViewRepresentable {
    let frames: [DecodedImageFrame]
    let pixelated: Bool

    @Environment(\.scenePhase) private var scenePhase

    func makeUIView(context: Context) -> SmileyView {
        let view = SmileyView()
        view.isUserInteractionEnabled = false
        view.isOpaque = false
        view.layer.contentsGravity = .resizeAspect
        return view
    }

    func updateUIView(_ view: SmileyView, context: Context) {
        view.layer.magnificationFilter = pixelated ? .nearest : .linear
        view.layer.minificationFilter = pixelated ? .nearest : .trilinear
        view.update(frames: frames, active: scenePhase == .active)
    }

    final class SmileyView: UIView {
        private let playbackKey = "smileyFrames"
        private var frames: [DecodedImageFrame] = []
        private var active = false

        func update(frames: [DecodedImageFrame], active: Bool) {
            guard self.active != active || !self.frames.elementsEqual(frames, by: {
                $0.cgImage === $1.cgImage && $0.duration == $1.duration
            }) else { return }
            self.frames = frames
            self.active = active
            layer.contents = frames.first?.cgImage
            refreshPlayback()
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            refreshPlayback()
        }

        private func refreshPlayback() {
            layer.removeAnimation(forKey: playbackKey)
            guard active, window != nil, let animation = InlineSmileyImage.animation(for: frames) else { return }
            animation.timeOffset = Date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: animation.duration)
            layer.add(animation, forKey: playbackKey)
        }
    }
}
#endif
