import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import SwiftUI
import Synchronization

/// 单帧解码后的位图与显示时长（动图帧时长下限钳制至 0.02s，防止极短帧耗时拉满主线程）。
public struct DecodedImageFrame: Sendable {
    public static let minimumFrameDuration: TimeInterval = 0.02
    public static let defaultFrameDuration: TimeInterval = 0.10

    public let cgImage: CGImage
    public let duration: TimeInterval

    public init(cgImage: CGImage, duration: TimeInterval) {
        self.cgImage = cgImage
        self.duration = Self.clampDuration(duration)
    }

    /// 归一化单帧时长：无效或非正数回落默认值，正值下限钳制为 `0.02s`。
    public static func clampDuration(_ raw: TimeInterval?) -> TimeInterval {
        guard let raw, raw.isFinite, raw > 0 else {
            return defaultFrameDuration
        }
        return max(raw, minimumFrameDuration)
    }
}

/// 跨平台 `ImageIO` 解码结果：支持静态图（自动校正 EXIF 朝向）与多帧动图（如 GIF 表情）。
public enum DecodedImage: Sendable {
    /// 多帧动图默认聚合解码内存上限（16 MB），在分配位图前按预算降采样或抽帧，避免大尺寸长动图触发内存终止。
    public static let defaultMaxAnimatedMemoryBytes: Int = 16 * 1024 * 1024
    internal static let preferredMinAnimatedDimension: Int = 320
    internal static let minimumAnimatedDimension: Int = 32

    internal struct AnimatedDecodePlan: Equatable, Sendable {
        let effectiveMaxPixelSize: Int?
        let frameStride: Int
        let keptFrameCount: Int
        let estimatedTotalBytes: Int

        static func estimatedFrameBytes(width: Int, height: Int, bytesPerPixel: Int = 4) -> Int {
            guard width > 0, height > 0, bytesPerPixel > 0 else { return 0 }
            let rawRow = width.multipliedReportingOverflow(by: bytesPerPixel)
            guard !rawRow.overflow else { return Int.max }
            let alignedRow = rawRow.partialValue.addingReportingOverflow(63)
            let rowBytes = alignedRow.overflow ? Int.max : (alignedRow.partialValue / 64) * 64
            let total = rowBytes.multipliedReportingOverflow(by: height)
            return total.overflow ? Int.max : total.partialValue
        }

        static func scaledDimensionsConservative(
            width: Int,
            height: Int,
            maxPixelSize: Int
        ) -> (width: Int, height: Int) {
            let longest = max(width, height)
            guard longest > maxPixelSize, maxPixelSize > 0 else {
                return (max(1, width), max(1, height))
            }
            let scale = Double(maxPixelSize) / Double(longest)
            let scaledW = max(1, Int(ceil(Double(width) * scale)))
            let scaledH = max(1, Int(ceil(Double(height) * scale)))
            return (scaledW, scaledH)
        }

        static func largestSingleFrameDimension(
            width: Int,
            height: Int,
            bytesPerPixel: Int,
            maxMemoryBytes: Int
        ) -> Int? {
            guard width > 0, height > 0, maxMemoryBytes > 0 else { return nil }
            let longest = max(width, height)
            let minBytes = estimatedFrameBytes(width: 1, height: 1, bytesPerPixel: bytesPerPixel)
            guard minBytes <= maxMemoryBytes else { return nil }
            return largestFittingDimension(lo: 1, hi: longest) { dim in
                let scaled = scaledDimensionsConservative(width: width, height: height, maxPixelSize: dim)
                return estimatedFrameBytes(
                    width: scaled.width,
                    height: scaled.height,
                    bytesPerPixel: bytesPerPixel
                ) <= maxMemoryBytes
            }
        }

        static func make(
            frameCount: Int,
            rawWidth: Int,
            rawHeight: Int,
            requestedMaxPixelSize: Int?,
            maxMemoryBytes: Int,
            preferredMinDimension: Int = DecodedImage.preferredMinAnimatedDimension,
            minimumDimension: Int = DecodedImage.minimumAnimatedDimension
        ) -> AnimatedDecodePlan {
            guard frameCount > 1 else {
                let bytes = rawWidth > 0 && rawHeight > 0
                    ? estimatedFrameBytes(width: rawWidth, height: rawHeight)
                    : 0
                return AnimatedDecodePlan(
                    effectiveMaxPixelSize: requestedMaxPixelSize,
                    frameStride: 1,
                    keptFrameCount: max(0, frameCount),
                    estimatedTotalBytes: bytes
                )
            }

            let sanitizedRequested = requestedMaxPixelSize.flatMap { $0 > 0 ? $0 : nil }
            let budget = max(1, maxMemoryBytes)

            guard rawWidth > 0, rawHeight > 0 else {
                // 头部缺失尺寸信息时先保守封顶首帧尺寸，待首帧解码后按实际字节数再二次校准步幅。
                let conservativeSquare = max(1, Int(floor(sqrt(Double(budget) / 4.0))))
                let cap = min(sanitizedRequested ?? 512, min(512, conservativeSquare))
                return AnimatedDecodePlan(
                    effectiveMaxPixelSize: cap,
                    frameStride: 1,
                    keptFrameCount: frameCount,
                    estimatedTotalBytes: 0
                )
            }

            let rawLongest = max(rawWidth, rawHeight)
            let initialMaxDim = sanitizedRequested.map { min($0, rawLongest) } ?? rawLongest

            func bytesForMaxDim(_ dim: Int) -> Int {
                let scaled = scaledDimensionsConservative(width: rawWidth, height: rawHeight, maxPixelSize: dim)
                return estimatedFrameBytes(width: scaled.width, height: scaled.height)
            }

            func totalBytes(frames kept: Int, frameBytes: Int) -> Int {
                let product = kept.multipliedReportingOverflow(by: frameBytes)
                return product.overflow ? Int.max : product.partialValue
            }

            func resolvedMaxPixelSize(for dim: Int) -> Int? {
                dim < rawLongest ? dim : sanitizedRequested
            }

            let fullFrameBytes = bytesForMaxDim(initialMaxDim)
            let fullTotal = totalBytes(frames: frameCount, frameBytes: fullFrameBytes)
            if fullTotal <= budget {
                return AnimatedDecodePlan(
                    effectiveMaxPixelSize: resolvedMaxPixelSize(for: initialMaxDim),
                    frameStride: 1,
                    keptFrameCount: frameCount,
                    estimatedTotalBytes: fullTotal
                )
            }

            // 优先在清晰度下限内仅靠降采样保留全部帧，保持完整流畅度。
            let floorDim = min(initialMaxDim, max(1, preferredMinDimension))
            if totalBytes(frames: frameCount, frameBytes: bytesForMaxDim(floorDim)) <= budget {
                let bestDim = largestFittingDimension(lo: floorDim, hi: initialMaxDim) { dim in
                    totalBytes(frames: frameCount, frameBytes: bytesForMaxDim(dim)) <= budget
                }
                return AnimatedDecodePlan(
                    effectiveMaxPixelSize: resolvedMaxPixelSize(for: bestDim),
                    frameStride: 1,
                    keptFrameCount: frameCount,
                    estimatedTotalBytes: totalBytes(frames: frameCount, frameBytes: bytesForMaxDim(bestDim))
                )
            }

            // 保留全帧会过度模糊时，在可读尺寸与均匀抽帧之间平衡，并合并跳过帧时长保持原速播放。
            let chosenDim: Int
            if totalBytes(frames: 2, frameBytes: bytesForMaxDim(floorDim)) <= budget {
                chosenDim = floorDim
            } else {
                let minDim = min(floorDim, max(1, minimumDimension))
                if totalBytes(frames: 2, frameBytes: bytesForMaxDim(minDim)) <= budget {
                    chosenDim = largestFittingDimension(lo: minDim, hi: floorDim) { dim in
                        totalBytes(frames: 2, frameBytes: bytesForMaxDim(dim)) <= budget
                    }
                } else {
                    // 预算不足容纳两帧时降级为单静态首帧，确保严格满足内存上限。
                    let singleDim = largestFittingDimension(lo: 1, hi: minDim) { dim in
                        bytesForMaxDim(dim) <= budget
                    }
                    return AnimatedDecodePlan(
                        effectiveMaxPixelSize: resolvedMaxPixelSize(for: singleDim),
                        frameStride: frameCount,
                        keptFrameCount: 1,
                        estimatedTotalBytes: bytesForMaxDim(singleDim)
                    )
                }
            }

            let perFrameBytes = max(1, bytesForMaxDim(chosenDim))
            let maxKeepableFrames = max(2, budget / perFrameBytes)
            let stride = max(1, (frameCount + maxKeepableFrames - 1) / maxKeepableFrames)
            let keptCount = (frameCount + stride - 1) / stride

            // 确定抽帧后的保留帧数后，若仍有余量则适当回升分辨率以提升画质。
            let upgradedDim = largestFittingDimension(lo: chosenDim, hi: initialMaxDim) { dim in
                totalBytes(frames: keptCount, frameBytes: bytesForMaxDim(dim)) <= budget
            }

            return AnimatedDecodePlan(
                effectiveMaxPixelSize: resolvedMaxPixelSize(for: upgradedDim),
                frameStride: stride,
                keptFrameCount: keptCount,
                estimatedTotalBytes: totalBytes(frames: keptCount, frameBytes: bytesForMaxDim(upgradedDim))
            )
        }

        private static func largestFittingDimension(
            lo: Int,
            hi: Int,
            fits: (Int) -> Bool
        ) -> Int {
            var low = lo
            var high = hi
            var best = lo
            while low <= high {
                let mid = low + (high - low) / 2
                if fits(mid) {
                    best = mid
                    low = mid + 1
                } else {
                    high = mid - 1
                }
            }
            return best
        }
    }

    case staticImage(CGImage, sourcePixelSize: CGSize? = nil)
    case vectorImage(cgImage: CGImage, logicalSize: CGSize)
    case animated([DecodedImageFrame], sourcePixelSize: CGSize? = nil)

    /// 静态图或动图首帧的 `CGImage`。
    public var primaryCGImage: CGImage? {
        switch self {
        case .staticImage(let image, _), .vectorImage(let image, _):
            image
        case .animated(let frames, _):
            frames.first?.cgImage
        }
    }

    /// 是否由矢量 SVG 光栅化而来。
    public var isVector: Bool {
        if case .vectorImage = self { return true }
        return false
    }

    /// 实际解码后（校正朝向后）的位图像素尺寸。
    public var pixelSize: CGSize {
        guard let image = primaryCGImage else { return .zero }
        return CGSize(width: image.width, height: image.height)
    }

    /// 校正 EXIF 朝向后的原始位图像素尺寸（降采样后仍保留原图尺寸，缺省回落 `pixelSize`）。
    public var sourcePixelSize: CGSize {
        switch self {
        case .staticImage(let image, let sourceSize):
            if let sourceSize, Self.isValidDimensionSize(sourceSize) {
                return sourceSize
            }
            return CGSize(width: image.width, height: image.height)
        case .animated(let frames, let sourceSize):
            if let sourceSize, Self.isValidDimensionSize(sourceSize) {
                return sourceSize
            }
            guard let first = frames.first?.cgImage else { return .zero }
            return CGSize(width: first.width, height: first.height)
        case .vectorImage(let image, _):
            return CGSize(width: image.width, height: image.height)
        }
    }

    /// 布局自然逻辑尺寸（矢量 SVG 返回 CSS 逻辑点尺寸；位图按 `1px ≈ 1pt` 返回校正朝向后的原图像素尺寸，避免降采样把长图/动图排版压窄）。
    public var naturalPointSize: CGSize {
        switch self {
        case .vectorImage(_, let logicalSize):
            logicalSize
        case .staticImage, .animated:
            sourcePixelSize
        }
    }

    /// 用于 `SwiftUI.Image(decorative:scale:orientation:)` 的显示缩放倍率。
    public var displayScale: CGFloat {
        switch self {
        case .vectorImage(let cgImage, let logicalSize):
            guard logicalSize.width > 0 else { return 1 }
            return max(1, CGFloat(cgImage.width) / logicalSize.width)
        case .staticImage, .animated:
            return 1
        }
    }

    /// 动图总循环时长（静态图返回 `0`）。
    public var totalDuration: TimeInterval {
        switch self {
        case .staticImage, .vectorImage:
            0
        case .animated(let frames, _):
            frames.reduce(0) { $0 + $1.duration }
        }
    }

    /// 按累计播放秒数定位当前应显示的动图帧（循环取模）；静态图恒返回自身。
    public func frame(at elapsed: TimeInterval) -> CGImage? {
        switch self {
        case .staticImage(let image, _), .vectorImage(let image, _):
            return image
        case .animated(let frames, _):
            guard !frames.isEmpty else { return nil }
            let cycle = totalDuration
            guard cycle > 0 else { return frames[0].cgImage }
            let remainder = elapsed.truncatingRemainder(dividingBy: cycle)
            let normalized = remainder < 0 ? remainder + cycle : remainder
            var accumulated: TimeInterval = 0
            for frame in frames {
                accumulated += frame.duration
                if normalized < accumulated {
                    return frame.cgImage
                }
            }
            return frames[frames.count - 1].cgImage
        }
    }

    /// 估算解码位图内存占用（按 4 字节/像素近似，用于有界内存 LRU 预算）。
    internal var estimatedMemoryBytes: Int {
        switch self {
        case .staticImage(let image, _), .vectorImage(let image, _):
            max(1, image.bytesPerRow * image.height)
        case .animated(let frames, _):
            max(1, frames.reduce(0) { $0 + $1.cgImage.bytesPerRow * $1.cgImage.height })
        }
    }

    /// 经 `ImageIO` 解码原始图片字节；支持静态 PNG/JPEG/HEIC/WebP 与受聚合内存预算约束的多帧动图。
    public static func decode(
        data: Data,
        maxPixelSize: Int? = nil,
        maxAnimatedMemoryBytes: Int = DecodedImage.defaultMaxAnimatedMemoryBytes
    ) -> DecodedImage? {
        guard !data.isEmpty else { return nil }
        let sourceOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else {
            return nil
        }

        let frameCount = CGImageSourceGetCount(source)
        guard frameCount > 0 else { return nil }

        if frameCount == 1 {
            guard let decoded = decodeSingleFrame(
                from: source,
                at: 0,
                maxPixelSize: maxPixelSize
            ) else {
                return nil
            }
            return .staticImage(decoded.cgImage, sourcePixelSize: decoded.sourcePixelSize)
        }

        guard maxAnimatedMemoryBytes > 0 else { return nil }

        let firstProperties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let rawWidth = (firstProperties?[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue ?? 0
        let rawHeight = (firstProperties?[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue ?? 0

        let plan = AnimatedDecodePlan.make(
            frameCount: frameCount,
            rawWidth: rawWidth,
            rawHeight: rawHeight,
            requestedMaxPixelSize: maxPixelSize,
            maxMemoryBytes: maxAnimatedMemoryBytes
        )

        var effectiveMaxPixelSize = plan.effectiveMaxPixelSize
        var effectiveStride = max(1, plan.frameStride)
        var frames: [DecodedImageFrame] = []
        frames.reserveCapacity(min(frameCount, max(1, plan.keptFrameCount)))
        var accumulatedBytes = 0
        var firstDecodedIndex: Int?
        var animatedSourcePixelSize: CGSize?

        for index in 0..<frameCount {
            if Task.isCancelled { return nil }
            let duration = extractFrameDuration(from: source, at: index)

            if let baseIndex = firstDecodedIndex,
               effectiveStride > 1,
               !(index - baseIndex).isMultiple(of: effectiveStride) {
                if let last = frames.last {
                    frames[frames.count - 1] = DecodedImageFrame(
                        cgImage: last.cgImage,
                        duration: last.duration + duration
                    )
                }
                continue
            }

            guard let decodedFrame = decodeSingleFrame(
                from: source,
                at: index,
                maxPixelSize: effectiveMaxPixelSize
            ) else {
                continue
            }

            var cgImage = decodedFrame.cgImage
            var frameBytes = max(1, cgImage.bytesPerRow * cgImage.height)

            if firstDecodedIndex == nil {
                animatedSourcePixelSize = decodedFrame.sourcePixelSize
                if frameBytes > maxAnimatedMemoryBytes {
                    let bytesPerPixel = max(
                        4,
                        (cgImage.bytesPerRow + max(1, cgImage.width) - 1) / max(1, cgImage.width)
                    )
                    if let fallbackDim = AnimatedDecodePlan.largestSingleFrameDimension(
                        width: cgImage.width,
                        height: cgImage.height,
                        bytesPerPixel: bytesPerPixel,
                        maxMemoryBytes: maxAnimatedMemoryBytes
                    ),
                       let redecoded = decodeSingleFrame(
                           from: source,
                           at: index,
                           maxPixelSize: fallbackDim,
                           forceThumbnail: true
                       ) {
                        cgImage = redecoded.cgImage
                        if animatedSourcePixelSize == nil {
                            animatedSourcePixelSize = redecoded.sourcePixelSize
                        }
                        frameBytes = max(1, cgImage.bytesPerRow * cgImage.height)
                        effectiveMaxPixelSize = fallbackDim
                    }
                    guard frameBytes <= maxAnimatedMemoryBytes else {
                        return nil
                    }
                }

                firstDecodedIndex = index
                let remainingCount = frameCount - index
                let maxFramesByActual = max(1, maxAnimatedMemoryBytes / frameBytes)
                let actualStride = (remainingCount + maxFramesByActual - 1) / maxFramesByActual
                if actualStride > effectiveStride {
                    effectiveStride = actualStride
                }
            } else if accumulatedBytes + frameBytes > maxAnimatedMemoryBytes {
                // 实际行步长或后续帧尺寸异常超出硬预算时立即停止继续分配后续帧。
                break
            }

            frames.append(DecodedImageFrame(cgImage: cgImage, duration: duration))
            accumulatedBytes += frameBytes

            if effectiveStride >= frameCount {
                break
            }
        }

        guard !frames.isEmpty else { return nil }
        if frames.count == 1 {
            return .staticImage(frames[0].cgImage, sourcePixelSize: animatedSourcePixelSize)
        }
        return .animated(frames, sourcePixelSize: animatedSourcePixelSize)
    }

    /// 在全局并发执行器上异步解码图片，避免阻塞 `@MainActor`。
    @concurrent
    public static func decodeAsync(
        data: Data,
        maxPixelSize: Int? = nil,
        maxAnimatedMemoryBytes: Int = DecodedImage.defaultMaxAnimatedMemoryBytes
    ) async -> DecodedImage? {
        guard !Task.isCancelled else { return nil }
        if let raster = decode(
            data: data,
            maxPixelSize: maxPixelSize,
            maxAnimatedMemoryBytes: maxAnimatedMemoryBytes
        ) {
            return raster
        }
        guard !Task.isCancelled,
              let svgMetadata = SVGDocumentMetadata.inspect(data),
              SVGDocumentMetadata.isWellFormedXML(data) else {
            return nil
        }
        return await SVGRasterizer.shared.rasterize(
            data: data,
            metadata: svgMetadata,
            maxPixelSize: maxPixelSize
        )
    }

    /// 在同一后台并发执行器上完成解码与原始字节指纹计算，减少跨执行器切换。
    @concurrent
    internal static func decodeWithFingerprintAsync(
        data: Data,
        maxPixelSize: Int? = nil,
        maxAnimatedMemoryBytes: Int = DecodedImage.defaultMaxAnimatedMemoryBytes
    ) async -> (image: DecodedImage, fingerprint: SourceDataFingerprint)? {
        guard !Task.isCancelled else { return nil }
        guard let image = await decodeAsync(
            data: data,
            maxPixelSize: maxPixelSize,
            maxAnimatedMemoryBytes: maxAnimatedMemoryBytes
        ), !Task.isCancelled else {
            return nil
        }
        let fingerprint = SourceDataFingerprint.compute(data)
        return (image, fingerprint)
    }

    // MARK: - Private ImageIO Helpers

    private static func isValidDimensionSize(_ size: CGSize) -> Bool {
        size.width.isFinite && size.height.isFinite && size.width > 0 && size.height > 0
    }

    private static func extractOrientation(from properties: [CFString: Any]?) -> CGImagePropertyOrientation {
        guard let properties else { return .up }
        let rawValue: UInt32? = (properties[kCGImagePropertyOrientation] as? NSNumber)?.uint32Value
            ?? ((properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any])?[kCGImagePropertyTIFFOrientation] as? NSNumber)?.uint32Value
        return rawValue.flatMap(CGImagePropertyOrientation.init(rawValue:)) ?? .up
    }

    private static func orientedSourcePixelSize(
        rawWidth: Int,
        rawHeight: Int,
        orientation: CGImagePropertyOrientation
    ) -> CGSize? {
        guard rawWidth > 0, rawHeight > 0 else { return nil }
        let swapsAxes: Bool = switch orientation {
        case .left, .leftMirrored, .right, .rightMirrored: true
        default: false
        }
        return swapsAxes
            ? CGSize(width: rawHeight, height: rawWidth)
            : CGSize(width: rawWidth, height: rawHeight)
    }

    private static func resolvedSourcePixelSize(
        orientedHeaderSize: CGSize?,
        decodedImage: CGImage
    ) -> CGSize {
        let decodedSize = CGSize(width: decodedImage.width, height: decodedImage.height)
        guard let orientedHeaderSize,
              isValidDimensionSize(orientedHeaderSize),
              orientedHeaderSize.width >= decodedSize.width,
              orientedHeaderSize.height >= decodedSize.height else {
            return decodedSize
        }
        return orientedHeaderSize
    }

    private static func decodeSingleFrame(
        from source: CGImageSource,
        at index: Int,
        maxPixelSize: Int?,
        forceThumbnail: Bool = false
    ) -> (cgImage: CGImage, sourcePixelSize: CGSize)? {
        let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
        let rawWidth = (properties?[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue ?? 0
        let rawHeight = (properties?[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue ?? 0
        let orientation = extractOrientation(from: properties)
        let orientedHeaderSize = orientedSourcePixelSize(
            rawWidth: rawWidth,
            rawHeight: rawHeight,
            orientation: orientation
        )

        if let maxPixelSize,
           maxPixelSize > 0,
           (forceThumbnail || (rawWidth == 0 && rawHeight == 0) || max(rawWidth, rawHeight) > maxPixelSize) {
            let thumbnailOptions: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
            ]
            if let downsampled = CGImageSourceCreateThumbnailAtIndex(source, index, thumbnailOptions as CFDictionary) {
                let sourceSize = resolvedSourcePixelSize(
                    orientedHeaderSize: orientedHeaderSize,
                    decodedImage: downsampled
                )
                return (downsampled, sourceSize)
            }
        }

        let decodeOptions: [CFString: Any] = [
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let rawImage = CGImageSourceCreateImageAtIndex(source, index, decodeOptions as CFDictionary) else {
            return nil
        }

        let normalized: CGImage
        if orientation == .up {
            normalized = rawImage
        } else {
            normalized = normalizeOrientation(of: rawImage, orientation: orientation)
        }
        return (normalized, CGSize(width: normalized.width, height: normalized.height))
    }

    private static func extractFrameDuration(from source: CGImageSource, at index: Int) -> TimeInterval {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] else {
            return DecodedImageFrame.defaultFrameDuration
        }

        if let gif = properties[kCGImagePropertyGIFDictionary] as? [CFString: Any] {
            if let unclamped = gif[kCGImagePropertyGIFUnclampedDelayTime] as? Double, unclamped > 0 {
                return DecodedImageFrame.clampDuration(unclamped)
            }
            if let delay = gif[kCGImagePropertyGIFDelayTime] as? Double, delay > 0 {
                return DecodedImageFrame.clampDuration(delay)
            }
        }

        if let png = properties[kCGImagePropertyPNGDictionary] as? [CFString: Any] {
            if let unclamped = png[kCGImagePropertyAPNGUnclampedDelayTime] as? Double, unclamped > 0 {
                return DecodedImageFrame.clampDuration(unclamped)
            }
            if let delay = png[kCGImagePropertyAPNGDelayTime] as? Double, delay > 0 {
                return DecodedImageFrame.clampDuration(delay)
            }
        }

        if let webp = properties[kCGImagePropertyWebPDictionary] as? [CFString: Any] {
            if let unclamped = webp[kCGImagePropertyWebPUnclampedDelayTime] as? Double, unclamped > 0 {
                return DecodedImageFrame.clampDuration(unclamped)
            }
            if let delay = webp[kCGImagePropertyWebPDelayTime] as? Double, delay > 0 {
                return DecodedImageFrame.clampDuration(delay)
            }
        }

        return DecodedImageFrame.defaultFrameDuration
    }

    private static func normalizeOrientation(
        of image: CGImage,
        orientation: CGImagePropertyOrientation
    ) -> CGImage {
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)
        let swapsAxes: Bool = switch orientation {
        case .left, .leftMirrored, .right, .rightMirrored: true
        default: false
        }

        let targetWidth = Int(swapsAxes ? height : width)
        let targetHeight = Int(swapsAxes ? width : height)
        guard targetWidth > 0, targetHeight > 0 else { return image }

        var transform = CGAffineTransform.identity
        switch orientation {
        case .up:
            return image
        case .upMirrored:
            transform = transform.translatedBy(x: width, y: 0).scaledBy(x: -1, y: 1)
        case .down:
            transform = transform.translatedBy(x: width, y: height).rotated(by: .pi)
        case .downMirrored:
            transform = transform.translatedBy(x: 0, y: height).scaledBy(x: 1, y: -1)
        case .right:
            transform = transform.translatedBy(x: 0, y: width).rotated(by: -.pi / 2)
        case .rightMirrored:
            transform = transform.rotated(by: .pi / 2).scaledBy(x: 1, y: -1)
        case .left:
            transform = transform.translatedBy(x: height, y: 0).rotated(by: .pi / 2)
        case .leftMirrored:
            transform = transform.translatedBy(x: height, y: width).rotated(by: .pi / 2).scaledBy(x: -1, y: 1)
        }

        let colorSpace = image.colorSpace ?? CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil,
            width: targetWidth,
            height: targetHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) ?? CGContext(
            data: nil,
            width: targetWidth,
            height: targetHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return image
        }

        context.concatenate(transform)
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage() ?? image
    }
}

/// 原始图片字节指纹：用于在提供器校验新鲜度后零重解码复用已有位图。
internal struct SourceDataFingerprint: Equatable, Sendable {
    let byteCount: Int
    let sha256: Data

    static func compute(_ data: Data) -> SourceDataFingerprint {
        let digest = SHA256.hash(data: data)
        return SourceDataFingerprint(byteCount: data.count, sha256: Data(digest))
    }

    @concurrent
    static func computeAsync(_ data: Data) async -> SourceDataFingerprint {
        compute(data)
    }
}

/// 解码后位图的有界内存 LRU 缓存，消除列表滚动与路由转场中的重复解码闪烁。
/// - 单条上限 `maxEntryBytes` 防止单张超大原图（如 4K 海报）挤出其余全部已缓存缩略图与封面；
/// - 超限单条不入全局缓存（仍由当前视图持有展示），保留列表与详情首帧转场命中率。
public final class DecodedImageMemoryCache: Sendable {
    public static let shared = DecodedImageMemoryCache(
        maxBytes: 64 * 1024 * 1024,
        maxEntries: 160,
        maxEntryBytes: 12 * 1024 * 1024
    )

    struct CacheKey: Hashable, Sendable {
        let urlString: String
        let maxPixelSize: Int
    }

    struct Entry: Sendable {
        let image: DecodedImage
        let sourceFingerprint: SourceDataFingerprint
    }

    private struct Node: Sendable {
        var image: DecodedImage
        var sourceFingerprint: SourceDataFingerprint?
        var bytes: Int
        var prev: CacheKey?
        var next: CacheKey?
    }

    private struct State: Sendable {
        let maxBytes: Int
        let maxEntries: Int
        let maxEntryBytes: Int
        var totalBytes = 0
        var nodes: [CacheKey: Node] = [:]
        var head: CacheKey?
        var tail: CacheKey?

        mutating func getNode(_ key: CacheKey) -> Node? {
            guard let node = nodes[key] else { return nil }
            moveToTail(key)
            return node
        }

        mutating func get(_ key: CacheKey) -> DecodedImage? {
            getNode(key)?.image
        }

        mutating func set(_ image: DecodedImage, sourceFingerprint: SourceDataFingerprint?, for key: CacheKey) {
            let cost = image.estimatedMemoryBytes
            guard maxBytes > 0, maxEntries > 0, maxEntryBytes > 0, cost <= maxEntryBytes else {
                remove(key)
                return
            }

            if var existing = nodes[key] {
                totalBytes -= existing.bytes
                existing.image = image
                existing.sourceFingerprint = sourceFingerprint
                existing.bytes = cost
                nodes[key] = existing
                totalBytes += cost
                moveToTail(key)
            } else {
                let node = Node(
                    image: image,
                    sourceFingerprint: sourceFingerprint,
                    bytes: cost,
                    prev: tail,
                    next: nil
                )
                if let currentTail = tail {
                    nodes[currentTail]?.next = key
                } else {
                    head = key
                }
                tail = key
                nodes[key] = node
                totalBytes += cost
            }

            while (totalBytes > maxBytes || nodes.count > maxEntries), let oldest = head {
                remove(oldest)
            }
        }

        mutating func removeAll() {
            nodes.removeAll()
            head = nil
            tail = nil
            totalBytes = 0
        }

        private mutating func moveToTail(_ key: CacheKey) {
            guard key != tail, let node = nodes[key] else { return }
            if let prev = node.prev {
                nodes[prev]?.next = node.next
            } else {
                head = node.next
            }
            if let next = node.next {
                nodes[next]?.prev = node.prev
            }
            nodes[key]?.prev = tail
            nodes[key]?.next = nil
            if let currentTail = tail {
                nodes[currentTail]?.next = key
            } else {
                head = key
            }
            tail = key
        }

        mutating func removeIfPresent(_ key: CacheKey) {
            remove(key)
        }

        mutating func bestAnySizeImage(
            matchingAnyOf urls: [URL],
            requirePrimaryCGImage: Bool = false
        ) -> DecodedImage? {
            guard !nodes.isEmpty else { return nil }
            for url in urls {
                let target = url.absoluteString
                var bestKey: CacheKey?
                var bestIsOriginal = false
                var bestMaxPixelSize = -1
                var bestPixels = -1
                for (key, node) in nodes where key.urlString == target {
                    if requirePrimaryCGImage, node.image.primaryCGImage == nil {
                        continue
                    }
                    let isOriginal = key.maxPixelSize == 0
                    let size = node.image.pixelSize
                    let pixels = Int(size.width) * Int(size.height)
                    let isBetter: Bool
                    if bestKey == nil {
                        isBetter = true
                    } else if isOriginal != bestIsOriginal {
                        isBetter = isOriginal
                    } else if key.maxPixelSize != bestMaxPixelSize {
                        isBetter = key.maxPixelSize > bestMaxPixelSize
                    } else {
                        isBetter = pixels > bestPixels
                    }
                    if isBetter {
                        bestKey = key
                        bestIsOriginal = isOriginal
                        bestMaxPixelSize = key.maxPixelSize
                        bestPixels = pixels
                    }
                }
                if let bestKey, let hit = get(bestKey) {
                    return hit
                }
            }
            return nil
        }

        private mutating func remove(_ key: CacheKey) {
            guard let node = nodes.removeValue(forKey: key) else { return }
            totalBytes -= node.bytes
            if let prev = node.prev {
                nodes[prev]?.next = node.next
            } else {
                head = node.next
            }
            if let next = node.next {
                nodes[next]?.prev = node.prev
            } else {
                tail = node.prev
            }
        }
    }

    private let state: Mutex<State>

    init(maxBytes: Int, maxEntries: Int, maxEntryBytes: Int? = nil) {
        let clampedMaxBytes = max(0, maxBytes)
        let clampedMaxEntries = max(0, maxEntries)
        let resolvedMaxEntryBytes = min(clampedMaxBytes, max(0, maxEntryBytes ?? clampedMaxBytes))
        self.state = Mutex(
            State(
                maxBytes: clampedMaxBytes,
                maxEntries: clampedMaxEntries,
                maxEntryBytes: resolvedMaxEntryBytes
            )
        )
    }

    func entry(for url: URL, maxPixelSize: Int?) -> Entry? {
        let key = CacheKey(urlString: url.absoluteString, maxPixelSize: maxPixelSize ?? 0)
        return state.withLock { state in
            guard let node = state.getNode(key), let fingerprint = node.sourceFingerprint else {
                return nil
            }
            return Entry(image: node.image, sourceFingerprint: fingerprint)
        }
    }

    func image(for url: URL, maxPixelSize: Int?) -> DecodedImage? {
        let key = CacheKey(urlString: url.absoluteString, maxPixelSize: maxPixelSize ?? 0)
        return state.withLock { $0.get(key) }
    }

    func firstImage(in candidates: [URL], maxPixelSize: Int?) -> DecodedImage? {
        guard !candidates.isEmpty else { return nil }
        let pixelKey = maxPixelSize ?? 0
        return state.withLock { state in
            for url in candidates {
                let key = CacheKey(urlString: url.absoluteString, maxPixelSize: pixelKey)
                if let hit = state.get(key) {
                    return hit
                }
            }
            // 跨 maxPixelSize 回退：按候选地址优先级命中，同一 URL 优先原图（maxPixelSize == 0），其次最大正像素上限。
            return state.bestAnySizeImage(matchingAnyOf: candidates)
        }
    }

    /// 按候选地址优先级同步查找内存中任意已解码位图（跨任意 `maxPixelSize` 匹配；同一 URL 优先原图，其次最大正 `maxPixelSize`）。
    public func firstAnySizeImage(matchingAnyOf urls: [URL]) -> DecodedImage? {
        guard !urls.isEmpty else { return nil }
        return state.withLock { state in
            state.bestAnySizeImage(matchingAnyOf: urls)
        }
    }

    /// 按候选地址优先级同步查找内存中已解码的 `CGImage`（跨任意 `maxPixelSize` 匹配，零磁盘 I/O 与零主线程解码）。
    public func firstCachedCGImage(matchingAnyOf urls: [URL]) -> CGImage? {
        guard !urls.isEmpty else { return nil }
        return state.withLock { state in
            state.bestAnySizeImage(matchingAnyOf: urls, requirePrimaryCGImage: true)?.primaryCGImage
        }
    }

    func store(
        _ image: DecodedImage,
        sourceFingerprint: SourceDataFingerprint,
        for url: URL,
        maxPixelSize: Int?
    ) {
        let pixelKey = maxPixelSize ?? 0
        let key = CacheKey(urlString: url.absoluteString, maxPixelSize: pixelKey)
        let placeholderKey = CacheKey(urlString: Self.placeholderKeyString(for: url), maxPixelSize: pixelKey)
        state.withLock {
            $0.set(image, sourceFingerprint: sourceFingerprint, for: key)
            $0.removeIfPresent(placeholderKey)
        }
    }

    func remove(for url: URL, maxPixelSize: Int?) {
        let pixelKey = maxPixelSize ?? 0
        let key = CacheKey(urlString: url.absoluteString, maxPixelSize: pixelKey)
        let placeholderKey = CacheKey(urlString: Self.placeholderKeyString(for: url), maxPixelSize: pixelKey)
        state.withLock {
            $0.removeIfPresent(key)
            $0.removeIfPresent(placeholderKey)
        }
    }

    /// 当前内存中已解码位图缓存的估算总字节数。
    public var totalMemoryBytes: Int {
        state.withLock { $0.totalBytes }
    }

    /// 清空全部已解码位图缓存（配合设置页「清理图片缓存」同步作废首帧占位图）。
    /// 使用屏上图片相同的源数据验证、缩放解码和内存淘汰策略预取图片。
    @MainActor
    public func preload(
        url: URL,
        maxPixelSize: Int,
        imageProvider: any ImageDataProviding
    ) async -> DecodedImage? {
        await CachedImageLoadCoordinator.load(
            url: url, maxPixelSize: maxPixelSize, imageProvider: imageProvider, cache: self
        )
    }

    public func clearAll() {
        removeAll()
    }

    func removeAll() {
        state.withLock { $0.removeAll() }
    }

    func placeholderImage(for ownerURL: URL, maxPixelSize: Int?) -> DecodedImage? {
        let key = CacheKey(urlString: Self.placeholderKeyString(for: ownerURL), maxPixelSize: maxPixelSize ?? 0)
        return state.withLock { $0.get(key) }
    }

    func storePlaceholder(_ image: DecodedImage, for ownerURL: URL, maxPixelSize: Int?) {
        let key = CacheKey(urlString: Self.placeholderKeyString(for: ownerURL), maxPixelSize: maxPixelSize ?? 0)
        state.withLock { $0.set(image, sourceFingerprint: nil, for: key) }
    }

    private static func placeholderKeyString(for ownerURL: URL) -> String {
        "placeholder|\(ownerURL.absoluteString)"
    }
}

/// `CachedAsyncImage` 在尚无已解码图像可展示时的占位阶段：
/// 区分仍在拉取/解码中的 `.loading` 与无地址或实际加载失败的 `.failed`，避免加载期间闪现缺图纹章。
public enum CachedImagePlaceholderPhase: Sendable, Equatable {
    case loading
    case failed
}

/// 统一异步图片视图：
/// - 从环境读取 `chogumiImageProvider`，不直连系统默认网络会话；
/// - 首次渲染仅同步读取已解码内存缓存作即时占位（零主线程解码），避免列表复用与转场闪烁；
/// - `.task(id:)` 中始终经 `imageProvider` 校验新鲜度（覆盖可变地址 TTL、HTTP `Cache-Control` 与缓存清理），原始字节未变时零重解码复用已有位图；
/// - 所有 `ImageIO` 解码均在后台并发执行器完成并受动图聚合内存预算约束，滚出屏幕自动取消；
/// - 支持通过 `onSizeResolved` 向列表外状态回传像素尺寸，避免滚回时高度跳动。
public struct CachedAsyncImage<Content: View, Placeholder: View>: View {
    private struct LoadIdentity: Hashable {
        let url: URL?
        let maxPixelSize: Int?
    }

    private let url: URL?
    private let placeholderCandidates: [URL]
    private let maxPixelSize: Int?
    private let onSizeResolved: ((CGSize) -> Void)?
    private let onImageResolved: ((DecodedImage) -> Void)?
    private let onLoadFailed: (@MainActor () -> Void)?
    /// 普通调用逐帧提供 Image，固定尺寸的渲染器也可以直接接收解码结果，自行播放。
    enum Renderer {
        case image((Image) -> Content)
        case decoded((DecodedImage) -> Content)
    }

    private let renderer: Renderer
    private let phasePlaceholder: (CachedImagePlaceholderPhase) -> Placeholder

    @Environment(\.chogumiImageProvider) private var imageProvider

    @State private var loadedIdentity: LoadIdentity?
    @State private var loadedImage: DecodedImage?
    @State private var loadedPlaceholder: DecodedImage?
    @State private var placeholderOwnerURL: URL?
    @State private var failedIdentity: LoadIdentity?

    public init(
        url: URL?,
        placeholderCandidates: [URL] = [],
        maxPixelSize: Int? = nil,
        onSizeResolved: ((CGSize) -> Void)? = nil,
        onImageResolved: ((DecodedImage) -> Void)? = nil,
        onLoadFailed: (@MainActor () -> Void)? = nil,
        @ViewBuilder content: @escaping (Image) -> Content,
        @ViewBuilder placeholder: @escaping () -> Placeholder
    ) {
        self.init(
            url: url,
            placeholderCandidates: placeholderCandidates,
            maxPixelSize: maxPixelSize,
            onSizeResolved: onSizeResolved,
            onImageResolved: onImageResolved,
            onLoadFailed: onLoadFailed,
            renderer: .image(content),
            phasePlaceholder: { _ in placeholder() }
        )
    }

    public init(
        url: URL?,
        placeholderCandidates: [URL] = [],
        maxPixelSize: Int? = nil,
        onSizeResolved: ((CGSize) -> Void)? = nil,
        onImageResolved: ((DecodedImage) -> Void)? = nil,
        onLoadFailed: (@MainActor () -> Void)? = nil,
        @ViewBuilder content: @escaping (Image) -> Content,
        @ViewBuilder phasePlaceholder: @escaping (CachedImagePlaceholderPhase) -> Placeholder
    ) {
        self.init(
            url: url,
            placeholderCandidates: placeholderCandidates,
            maxPixelSize: maxPixelSize,
            onSizeResolved: onSizeResolved,
            onImageResolved: onImageResolved,
            onLoadFailed: onLoadFailed,
            renderer: .image(content),
            phasePlaceholder: phasePlaceholder
        )
    }

    init(
        url: URL?,
        placeholderCandidates: [URL] = [],
        maxPixelSize: Int? = nil,
        onSizeResolved: ((CGSize) -> Void)? = nil,
        onImageResolved: ((DecodedImage) -> Void)? = nil,
        onLoadFailed: (@MainActor () -> Void)? = nil,
        renderer: Renderer,
        @ViewBuilder phasePlaceholder: @escaping (CachedImagePlaceholderPhase) -> Placeholder
    ) {
        self.url = url
        self.placeholderCandidates = placeholderCandidates
        self.maxPixelSize = maxPixelSize
        self.onSizeResolved = onSizeResolved
        self.onImageResolved = onImageResolved
        self.onLoadFailed = onLoadFailed
        self.renderer = renderer
        self.phasePlaceholder = phasePlaceholder
    }

    public var body: some View {
        let currentIdentity = LoadIdentity(url: url, maxPixelSize: maxPixelSize)
        let displayed = resolveDisplayedImage()
        let placeholderPhase: CachedImagePlaceholderPhase = (url == nil || failedIdentity == currentIdentity)
            ? .failed
            : .loading

        Group {
            if let displayed {
                switch renderer {
                case .image(let content):
                    DecodedImageDisplayView(decoded: displayed, content: content)
                case .decoded(let content):
                    content(displayed)
                }
            } else {
                phasePlaceholder(placeholderPhase)
            }
        }
        .task(id: currentIdentity) {
            await loadIfNeeded()
        }
    }

    /// 仅同步读取已解码内存缓存作即时占位，不在 `body` 主线程上解码原始字节或写入缓存。
    private func resolveDisplayedImage() -> DecodedImage? {
        let currentIdentity = LoadIdentity(url: url, maxPixelSize: maxPixelSize)
        if url != nil, loadedIdentity == currentIdentity, let loadedImage {
            return loadedImage
        }
        if let url, let cached = DecodedImageMemoryCache.shared.image(for: url, maxPixelSize: maxPixelSize) {
            return cached
        }
        if placeholderOwnerURL == url, let loadedPlaceholder {
            return loadedPlaceholder
        }
        if let url,
           let cachedPlaceholder = DecodedImageMemoryCache.shared.placeholderImage(
               for: url,
               maxPixelSize: maxPixelSize
           ) {
            return cachedPlaceholder
        }
        if let cachedPlaceholder = DecodedImageMemoryCache.shared.firstImage(
            in: placeholderCandidates,
            maxPixelSize: maxPixelSize
        ) {
            return cachedPlaceholder
        }
        let anySizeCandidates = url.map { [$0] + placeholderCandidates } ?? placeholderCandidates
        if !anySizeCandidates.isEmpty,
           let cachedAnySize = DecodedImageMemoryCache.shared.firstAnySizeImage(matchingAnyOf: anySizeCandidates) {
            return cachedAnySize
        }
        return nil
    }

    @MainActor
    private func loadIfNeeded() async {
        guard let url else {
            loadedIdentity = nil
            loadedImage = nil
            loadedPlaceholder = nil
            placeholderOwnerURL = nil
            failedIdentity = nil
            return
        }

        let targetIdentity = LoadIdentity(url: url, maxPixelSize: maxPixelSize)
        let outcome = await CachedImageLoadCoordinator.loadOutcome(
            url: url,
            maxPixelSize: maxPixelSize,
            placeholderCandidates: placeholderCandidates,
            hasPlaceholderForCurrentURL: placeholderOwnerURL == url,
            imageProvider: imageProvider,
            cache: .shared,
            onPlaceholder: { placeholder in
                loadedPlaceholder = placeholder
                placeholderOwnerURL = url
            },
            onClearStalePlaceholder: {
                if loadedIdentity != targetIdentity {
                    loadedPlaceholder = nil
                    placeholderOwnerURL = nil
                }
            }
        )
        switch outcome {
        case .loaded(let resolved):
            failedIdentity = nil
            publishResolved(resolved, for: targetIdentity)
        case .failed:
            failedIdentity = targetIdentity
            onLoadFailed?()
        case .cancelled:
            break
        }
    }

    @MainActor
    private func publishResolved(_ decoded: DecodedImage, for identity: LoadIdentity) {
        loadedIdentity = identity
        loadedImage = decoded
        loadedPlaceholder = nil
        placeholderOwnerURL = identity.url
        let size = decoded.pixelSize
        if size.width > 0 && size.height > 0 {
            onSizeResolved?(size)
        }
        onImageResolved?(decoded)
    }
}

internal enum CachedImageLoadCoordinator {
    /// 临时占位图后台降采样像素上限：避免列表缩略图冷启动回退命中磁盘 4K 原图时整张解码并挤出全局解码缓存。
    static let defaultPlaceholderMaxPixelSize: Int = 800

    enum LoadOutcome: Sendable {
        case loaded(DecodedImage)
        case failed
        case cancelled
    }

    static func resolvedPlaceholderMaxPixelSize(for requestedMaxPixelSize: Int?) -> Int {
        if let requestedMaxPixelSize, requestedMaxPixelSize > 0 {
            return min(requestedMaxPixelSize, defaultPlaceholderMaxPixelSize)
        }
        return defaultPlaceholderMaxPixelSize
    }

    @MainActor
    static func load(
        url: URL,
        maxPixelSize: Int?,
        placeholderCandidates: [URL] = [],
        hasPlaceholderForCurrentURL: Bool = false,
        imageProvider: any ImageDataProviding,
        cache: DecodedImageMemoryCache,
        onPlaceholder: (@MainActor (DecodedImage) -> Void)? = nil,
        onClearStalePlaceholder: (@MainActor () -> Void)? = nil
    ) async -> DecodedImage? {
        switch await loadOutcome(
            url: url,
            maxPixelSize: maxPixelSize,
            placeholderCandidates: placeholderCandidates,
            hasPlaceholderForCurrentURL: hasPlaceholderForCurrentURL,
            imageProvider: imageProvider,
            cache: cache,
            onPlaceholder: onPlaceholder,
            onClearStalePlaceholder: onClearStalePlaceholder
        ) {
        case .loaded(let decoded):
            return decoded
        case .failed, .cancelled:
            return nil
        }
    }

    @MainActor
    static func loadOutcome(
        url: URL,
        maxPixelSize: Int?,
        placeholderCandidates: [URL] = [],
        hasPlaceholderForCurrentURL: Bool = false,
        imageProvider: any ImageDataProviding,
        cache: DecodedImageMemoryCache,
        onPlaceholder: (@MainActor (DecodedImage) -> Void)? = nil,
        onClearStalePlaceholder: (@MainActor () -> Void)? = nil
    ) async -> LoadOutcome {
        let cachedEntry = cache.entry(for: url, maxPixelSize: maxPixelSize)

        // 先通过提供器核验内存新鲜度，再决定是否复用已解码位图；严禁绕过提供器 TTL 与缓存清理语义。
        if let memoryData = imageProvider.cachedMemoryData(for: url) {
            if let cachedEntry, cachedEntry.sourceFingerprint.byteCount == memoryData.count {
                let memoryFingerprint = await SourceDataFingerprint.computeAsync(memoryData)
                guard !Task.isCancelled else { return .cancelled }
                if memoryFingerprint == cachedEntry.sourceFingerprint {
                    return .loaded(cachedEntry.image)
                }
            }

            if let decoded = await DecodedImage.decodeWithFingerprintAsync(
                data: memoryData,
                maxPixelSize: maxPixelSize
            ) {
                guard !Task.isCancelled else { return .cancelled }
                syncDecodedCache(
                    decoded.image,
                    fingerprint: decoded.fingerprint,
                    rawData: memoryData,
                    url: url,
                    maxPixelSize: maxPixelSize,
                    imageProvider: imageProvider,
                    cache: cache
                )
                return .loaded(decoded.image)
            } else {
                guard !Task.isCancelled else { return .cancelled }
                cache.remove(for: url, maxPixelSize: maxPixelSize)
            }
        }

        // 提供器内存未命中（过期、no-cache/no-store、被清空或冷缓存）：
        // 先保留旧解码图或缩略图作平滑占位（内存优先，其次磁盘候选），同时必须向提供器重新校验加载。
        var usedStaleTargetAsPlaceholder = false
        if let cachedEntry {
            onPlaceholder?(cachedEntry.image)
            usedStaleTargetAsPlaceholder = true
        } else if !hasPlaceholderForCurrentURL {
            let placeholderMaxPixelSize = resolvedPlaceholderMaxPixelSize(for: maxPixelSize)
            if let cachedPlaceholder = cache.placeholderImage(
                for: url,
                maxPixelSize: maxPixelSize
            ) ?? cache.firstImage(
                in: placeholderCandidates,
                maxPixelSize: maxPixelSize
            ) ?? cache.firstAnySizeImage(matchingAnyOf: [url]) {
                onPlaceholder?(cachedPlaceholder)
            } else if let placeholderData = imageProvider.firstCachedMemoryData(in: placeholderCandidates),
                      let decodedPlaceholder = await DecodedImage.decodeAsync(
                          data: placeholderData,
                          maxPixelSize: placeholderMaxPixelSize
                      ),
                      !Task.isCancelled {
                cache.storePlaceholder(
                    decodedPlaceholder,
                    for: url,
                    maxPixelSize: maxPixelSize
                )
                onPlaceholder?(decodedPlaceholder)
            } else {
                let fallbackCandidates = placeholderCandidates.filter { $0 != url }
                if !fallbackCandidates.isEmpty,
                   let diskPlaceholderData = await imageProvider.firstCachedData(in: fallbackCandidates),
                   let decodedPlaceholder = await DecodedImage.decodeAsync(
                       data: diskPlaceholderData,
                       maxPixelSize: placeholderMaxPixelSize
                   ),
                   !Task.isCancelled {
                    cache.storePlaceholder(
                        decodedPlaceholder,
                        for: url,
                        maxPixelSize: maxPixelSize
                    )
                    onPlaceholder?(decodedPlaceholder)
                }
            }
        }

        guard !Task.isCancelled else { return .cancelled }

        do {
            let data = try await imageProvider.loadImageData(from: url)
            guard !Task.isCancelled else { return .cancelled }

            if let cachedEntry, cachedEntry.sourceFingerprint.byteCount == data.count {
                let freshFingerprint = await SourceDataFingerprint.computeAsync(data)
                guard !Task.isCancelled else { return .cancelled }
                if freshFingerprint == cachedEntry.sourceFingerprint {
                    syncDecodedCache(
                        cachedEntry.image,
                        fingerprint: freshFingerprint,
                        rawData: data,
                        url: url,
                        maxPixelSize: maxPixelSize,
                        imageProvider: imageProvider,
                        cache: cache
                    )
                    return .loaded(cachedEntry.image)
                }
            }

            guard let decoded = await DecodedImage.decodeWithFingerprintAsync(
                data: data,
                maxPixelSize: maxPixelSize
            ) else {
                if Task.isCancelled { return .cancelled }
                cache.remove(for: url, maxPixelSize: maxPixelSize)
                if usedStaleTargetAsPlaceholder {
                    onClearStalePlaceholder?()
                }
                return .failed
            }
            guard !Task.isCancelled else { return .cancelled }

            syncDecodedCache(
                decoded.image,
                fingerprint: decoded.fingerprint,
                rawData: data,
                url: url,
                maxPixelSize: maxPixelSize,
                imageProvider: imageProvider,
                cache: cache
            )
            return .loaded(decoded.image)
        } catch {
            if error is CancellationError || Task.isCancelled {
                return .cancelled
            }
            if imageProvider.cachedMemoryData(for: url) == nil {
                cache.remove(for: url, maxPixelSize: maxPixelSize)
                if usedStaleTargetAsPlaceholder {
                    onClearStalePlaceholder?()
                }
            }
            return .failed
        }
    }

    private static func syncDecodedCache(
        _ image: DecodedImage,
        fingerprint: SourceDataFingerprint,
        rawData: Data,
        url: URL,
        maxPixelSize: Int?,
        imageProvider: any ImageDataProviding,
        cache: DecodedImageMemoryCache
    ) {
        if let currentMemoryData = imageProvider.cachedMemoryData(for: url) {
            if currentMemoryData == rawData {
                cache.store(
                    image,
                    sourceFingerprint: fingerprint,
                    for: url,
                    maxPixelSize: maxPixelSize
                )
            }
        } else {
            // 提供器未在内存中保留该条目（如 no-store / no-cache / max-age=0 或解码期间被清空），不写入全局解码缓存。
            cache.remove(for: url, maxPixelSize: maxPixelSize)
        }
    }
}

internal struct DecodedImageDisplayView<Content: View>: View {
    let decoded: DecodedImage
    @ViewBuilder let content: (Image) -> Content

    init(
        decoded: DecodedImage,
        @ViewBuilder content: @escaping (Image) -> Content
    ) {
        self.decoded = decoded
        self.content = content
    }

    var body: some View {
        switch decoded {
        case .staticImage(let cgImage, _):
            content(Image(decorative: cgImage, scale: 1, orientation: .up))
        case .vectorImage(let cgImage, _):
            content(Image(decorative: cgImage, scale: decoded.displayScale, orientation: .up))
        case .animated(let frames, _):
            AnimatedDecodedImageView(frames: frames, content: content)
        }
    }
}

private struct AnimatedDecodedImageView<Content: View>: View {
    let frames: [DecodedImageFrame]
    let content: (Image) -> Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var totalDuration: TimeInterval {
        frames.reduce(0) { $0 + $1.duration }
    }

    private var tickInterval: TimeInterval {
        let shortest = frames.map(\.duration).min() ?? DecodedImageFrame.defaultFrameDuration
        return max(DecodedImageFrame.minimumFrameDuration, shortest * 0.5)
    }

    var body: some View {
        let decoded = DecodedImage.animated(frames)
        TimelineView(.animation(minimumInterval: tickInterval, paused: reduceMotion || totalDuration <= 0)) { context in
            let elapsed = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate
            if let cgImage = decoded.frame(at: elapsed) {
                content(Image(decorative: cgImage, scale: 1, orientation: .up))
            }
        }
    }
}
