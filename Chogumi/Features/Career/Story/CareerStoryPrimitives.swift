import ChogumiModel
import ChogumiUI
import CoreGraphics
import SwiftUI
import UIKit

/// 章节内触感事件（由外壳统一挂载 `.sensoryFeedback` 派发）。
enum CareerStoryHapticKind: Equatable, Sendable {
    case postmarkLight
    case sealHeavy
}

/// 传入每个章节视图的只读上下文。
struct CareerStoryChapterContext {
    let domain: CareerStoryDomain
    let statistics: CareerStatistics
    let displayName: String
    let handleText: String
    let isSelf: Bool
    let publicRatings: Bool
    let phase: CareerStoryPhase
    /// 当前章累计播放时长（秒）：`.idle` 为 0，`.entering` 随帧推进，`.paused` 冻结，`.settled` / 减弱动态为 60.0。
    let elapsed: Double
    let reduceMotion: Bool
    let isShareExport: Bool
    let selectedRingYear: Int?
    let preloadedCovers: [String: UIImage]
    let onSelectDomain: @MainActor (CareerStoryDomain) -> Void
    let onStepRingYear: @MainActor (Int) -> Void
    let onShare: @MainActor () -> Void
    let onReplay: @MainActor () -> Void

    var stats: CollectionStatistics {
        statistics.collection(for: domain)
    }

    var domainCopy: CareerStoryDomainCopy {
        CareerStoryDomainCopy.of(domain)
    }

    var isSettledOrReduced: Bool {
        phase == .settled || reduceMotion || isShareExport
    }

    /// 供进场曲线求值使用的有效时间（秒）。
    var effectiveElapsed: Double {
        if isSettledOrReduced { return 60.0 }
        return max(0, elapsed)
    }

    /// 常驻循环是否应按当前 `elapsed` 渲染位姿（暂停与视差离场期间冻结于当前帧而不回弹）。
    var shouldAnimateLoops: Bool {
        CareerStoryPresentation.shouldRenderLoops(
            phase: phase,
            reduceMotion: reduceMotion,
            isShareExport: isShareExport
        )
    }
}

// MARK: - CSS 缓动曲线与时间轴求值原语

struct StoryCubicBezier: Sendable {
    let x1: Double
    let y1: Double
    let x2: Double
    let y2: Double

    static let easeOutSmooth = StoryCubicBezier(x1: 0.2, y1: 0.8, x2: 0.2, y2: 1.0)
    static let easeOutStrong = StoryCubicBezier(x1: 0.2, y1: 0.9, x2: 0.3, y2: 1.0)
    static let easeOutSheet = StoryCubicBezier(x1: 0.2, y1: 0.9, x2: 0.25, y2: 1.0)
    static let springBlob = StoryCubicBezier(x1: 0.34, y1: 1.56, x2: 0.64, y2: 1.0)
    static let springRoll = StoryCubicBezier(x1: 0.34, y1: 1.4, x2: 0.64, y2: 1.0)
    static let springTick = StoryCubicBezier(x1: 0.3, y1: 1.6, x2: 0.5, y2: 1.0)
    static let springStamp = StoryCubicBezier(x1: 0.3, y1: 1.5, x2: 0.5, y2: 1.0)
    static let springHang = StoryCubicBezier(x1: 0.3, y1: 1.4, x2: 0.5, y2: 1.0)
    static let springBar = StoryCubicBezier(x1: 0.2, y1: 0.9, x2: 0.3, y2: 1.2)
    static let springHist = StoryCubicBezier(x1: 0.2, y1: 0.9, x2: 0.3, y2: 1.15)
    static let wipeSlant = StoryCubicBezier(x1: 0.7, y1: 0.0, x2: 0.2, y2: 1.0)
    static let stampDrop = StoryCubicBezier(x1: 0.5, y1: 0.0, x2: 0.75, y2: 0.0)
    static let moonPhase = StoryCubicBezier(x1: 0.3, y1: 0.7, x2: 0.2, y2: 1.0)
    static let playheadSweep = StoryCubicBezier(x1: 0.45, y1: 0.05, x2: 0.3, y2: 1.0)
    static let odometer = StoryCubicBezier(x1: 0.12, y1: 0.8, x2: 0.18, y2: 1.0)
    static let easeInOut = StoryCubicBezier(x1: 0.42, y1: 0.0, x2: 0.58, y2: 1.0)
    static let easeOut = StoryCubicBezier(x1: 0.0, y1: 0.0, x2: 0.58, y2: 1.0)
    static let linear = StoryCubicBezier(x1: 0.0, y1: 0.0, x2: 1.0, y2: 1.0)

    func value(at t: Double) -> Double {
        if t <= 0 { return 0 }
        if t >= 1 { return 1 }
        // 牛顿迭代求解 B_x(u) = t
        var u = t
        for _ in 0..<6 {
            let x = sample(u, p1: x1, p2: x2) - t
            let dx = derivative(u, p1: x1, p2: x2)
            if abs(dx) < 1e-6 { break }
            u = min(max(u - x / dx, 0), 1)
        }
        return sample(u, p1: y1, p2: y2)
    }

    private func sample(_ u: Double, p1: Double, p2: Double) -> Double {
        let inv = 1.0 - u
        return 3.0 * inv * inv * u * p1 + 3.0 * inv * u * u * p2 + u * u * u
    }

    private func derivative(_ u: Double, p1: Double, p2: Double) -> Double {
        let inv = 1.0 - u
        return 3.0 * inv * inv * p1 + 6.0 * inv * u * (p2 - p1) + 3.0 * u * u * (1.0 - p2)
    }
}

enum StoryMotionMath {
    /// 线性归一化进度 `[0, 1]`。
    static func linearProgress(elapsed: Double, delay: Double, duration: Double) -> Double {
        guard duration > 0 else { return elapsed >= delay ? 1.0 : 0.0 }
        return min(max((elapsed - delay) / duration, 0.0), 1.0)
    }

    /// 经指定贝塞尔曲线求值（可超过 1.0 实现弹性过冲）。
    static func eased(
        elapsed: Double,
        delay: Double,
        duration: Double,
        curve: StoryCubicBezier = .easeOutSmooth
    ) -> Double {
        let raw = linearProgress(elapsed: elapsed, delay: delay, duration: duration)
        return curve.value(at: raw)
    }

    /// 原型 `ease(t) = 1 - 2^(-10t)` 指数缓出计数曲线（t >= 1 精确落定目标值）。
    static func countOutValue(
        target: Double,
        elapsed: Double,
        delay: Double = 0.3,
        duration: Double = 1.3
    ) -> Double {
        let raw = linearProgress(elapsed: elapsed, delay: delay, duration: duration)
        if raw >= 1.0 { return target }
        if raw <= 0.0 { return 0 }
        let eased = 1.0 - pow(2.0, -10.0 * raw)
        return target * eased
    }

    static func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double {
        a + (b - a) * t
    }

    static func lerpCG(_ a: CGFloat, _ b: CGFloat, _ t: Double) -> CGFloat {
        a + (b - a) * CGFloat(t)
    }
}

// MARK: - 共享动效修饰器与图形原语

/// 遮罩升起单行文字（规格 §4：矩形裁切内从 +105% 位移至 0）。
struct StoryRevealLine<Content: View>: View {
    let elapsed: Double
    let delay: Double
    let duration: Double
    let content: Content

    init(
        elapsed: Double,
        delay: Double,
        duration: Double = 1.0,
        @ViewBuilder content: () -> Content
    ) {
        self.elapsed = elapsed
        self.delay = delay
        self.duration = duration
        self.content = content()
    }

    var body: some View {
        let p = StoryMotionMath.eased(elapsed: elapsed, delay: delay, duration: duration, curve: .easeOutSmooth)
        content
            .visualEffect { effect, proxy in
                effect.offset(y: proxy.size.height * 1.05 * CGFloat(1.0 - p))
            }
            .clipped()
    }
}

/// 常规淡入上浮（opacity 0→1，y 14→0）。
struct StoryFadeUpModifier: ViewModifier {
    let elapsed: Double
    let delay: Double
    let duration: Double
    let distance: CGFloat

    func body(content: Content) -> some View {
        let raw = StoryMotionMath.linearProgress(elapsed: elapsed, delay: delay, duration: duration)
        let p = StoryCubicBezier.easeOutSmooth.value(at: raw)
        content
            .opacity(raw)
            .offset(y: distance * CGFloat(1.0 - p))
    }
}

extension View {
    func storyFadeUp(
        elapsed: Double,
        delay: Double,
        duration: Double = 0.7,
        distance: CGFloat = 14
    ) -> some View {
        modifier(StoryFadeUpModifier(elapsed: elapsed, delay: delay, duration: duration, distance: distance))
    }

    /// 水平斜切仿射变换（对齐 CSS `skewX(degrees)`：负角度令顶部向右倾斜，用于 07 打分性格）。
    func storySkewX(_ degrees: Double) -> some View {
        let shear = CGFloat(tan(degrees * .pi / 180.0))
        return transformEffect(CGAffineTransform(a: 1, b: 0, c: shear, d: 1, tx: 0, ty: 0))
    }
}

/// 沿圆形轨迹排布文字（用于 09.5 邮戳与 13 火漆印章环形小字）。
struct StoryCircularText: View {
    let text: String
    let radius: CGFloat
    let font: Font
    let color: Color
    let startAngleDegrees: Double
    let trackingDegrees: Double

    init(
        text: String,
        radius: CGFloat,
        font: Font,
        color: Color,
        startAngleDegrees: Double = -90,
        trackingDegrees: Double = 7.5
    ) {
        self.text = text
        self.radius = radius
        self.font = font
        self.color = color
        self.startAngleDegrees = startAngleDegrees
        self.trackingDegrees = trackingDegrees
    }

    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let chars = Array(text)
            guard !chars.isEmpty else { return }

            let step = trackingDegrees
            for (index, ch) in chars.enumerated() {
                let angleDeg = startAngleDegrees + Double(index) * step
                let angleRad = angleDeg * .pi / 180.0
                let px = center.x + radius * CGFloat(cos(angleRad))
                let py = center.y + radius * CGFloat(sin(angleRad))

                var subContext = context
                subContext.translateBy(x: px, y: py)
                subContext.rotate(by: .degrees(angleDeg + 90))
                let resolved = subContext.resolve(
                    Text(String(ch))
                        .font(font)
                        .foregroundStyle(color)
                )
                subContext.draw(resolved, at: .zero, anchor: .center)
            }
        }
        .accessibilityHidden(true)
    }
}

/// 预渲染 256×256 可平铺噪点图缓存（09 暖纸纹与 11 黑白胶片颗粒，避免每帧生成）。
enum StoryNoiseTexture {
    static let paperGrainImage: UIImage = makeNoiseImage(
        size: 200,
        seed: 0x5A17_93E1,
        tintRed: 0.40,
        tintGreen: 0.30,
        tintBlue: 0.20,
        alphaScale: 0.48
    )

    static let filmGrainImage: UIImage = makeNoiseImage(
        size: 200,
        seed: 0x11F1_7A3B,
        tintRed: 0.50,
        tintGreen: 0.50,
        tintBlue: 0.50,
        alphaScale: 0.55
    )

    private static func makeNoiseImage(
        size: Int,
        seed: UInt64,
        tintRed: Double,
        tintGreen: Double,
        tintBlue: Double,
        alphaScale: Double
    ) -> UIImage {
        var bytes = [UInt8](repeating: 0, count: size * size * 4)
        var state = seed
        let rByte = UInt8(clamping: Int((tintRed * 255.0).rounded()))
        let gByte = UInt8(clamping: Int((tintGreen * 255.0).rounded()))
        let bByte = UInt8(clamping: Int((tintBlue * 255.0).rounded()))

        for idx in 0..<(size * size) {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            let noise = Double((state >> 33) & 0xFF) / 255.0
            let alpha = UInt8(clamping: Int((noise * alphaScale * 255.0).rounded()))
            let offset = idx * 4
            bytes[offset] = UInt8((UInt16(rByte) * UInt16(alpha)) / 255)
            bytes[offset + 1] = UInt8((UInt16(gByte) * UInt16(alpha)) / 255)
            bytes[offset + 2] = UInt8((UInt16(bByte) * UInt16(alpha)) / 255)
            bytes[offset + 3] = alpha
        }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let cgImage = CGImage(
                width: size,
                height: size,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: size * 4,
                space: colorSpace,
                bitmapInfo: bitmapInfo,
                provider: provider,
                decode: nil,
                shouldInterpolate: false,
                intent: .defaultIntent
              ) else {
            return UIImage()
        }
        return UIImage(cgImage: cgImage)
    }
}

/// 燕尾锦旗形状（用于 12 阵容锦旗与 13 印章青色小旗）。
nonisolated struct StoryPennantShape: Shape {
    var notchRatio: CGFloat = 0.88

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * notchRatio, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
