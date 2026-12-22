import ChogumiModel
@testable import ChogumiUI
import CoreGraphics
import Foundation
import ImageIO
import QuartzCore
import SwiftUI
import Synchronization
import UniformTypeIdentifiers
import XCTest

final class MediaHeroAndGaugeTests: XCTestCase {
    // MARK: - Media Protocols

    func testEmptyMediaProtocolsAndDefaults() async {
        let provider = EmptyImageDataProvider()
        let sampleURL = URL(string: "https://example.com/poster.png")!
        XCTAssertNil(provider.cachedMemoryData(for: sampleURL))
        XCTAssertNil(provider.firstCachedMemoryData(in: [sampleURL]))

        do {
            _ = try await provider.loadImageData(from: sampleURL)
            XCTFail("EmptyImageDataProvider 应抛出 unavailable")
        } catch let error as ImageDataProviderError {
            XCTAssertEqual(error, .unavailable)
        } catch {
            XCTFail("未预期的错误类型: \(error)")
        }

        let resolver = EmptyMediaURLResolver()
        XCTAssertNil(resolver.coverURL(raw: "poster", quality: .auto))
        XCTAssertNil(resolver.coverURL(raw: "poster", quality: .large, widthPx: 400))
        XCTAssertTrue(resolver.thumbnailURLs(for: "poster").isEmpty)
        XCTAssertNil(resolver.smileyURL(code: "bgm38"))
        XCTAssertNil(resolver.resolveBBCodeImageURL(raw: "photo.jpg"))
    }

    func testImageDataProvidingDefaultFirstCachedMemoryLookup() {
        let u1 = URL(string: "https://example.com/a.png")!
        let u2 = URL(string: "https://example.com/b.png")!
        let u3 = URL(string: "https://example.com/c.png")!
        let payload = Data([0xAA, 0xBB])
        let stub = MemoryStubImageProvider(cache: [u2: payload, u3: Data([0xCC])])

        XCTAssertEqual(stub.firstCachedMemoryData(in: [u1, u2, u3]), payload)
        XCTAssertNil(stub.firstCachedMemoryData(in: [u1]))
    }

    @MainActor
    func testInAppRouteHandlerDispatchesRoute() {
        var received: [InAppRoute] = []
        let handler = InAppRouteHandler { route in
            received.append(route)
        }
        handler(.subject(id: 42))
        handler(.episode(id: 99, focusPostId: 7))

        XCTAssertEqual(received, [.subject(id: 42), .episode(id: 99, focusPostId: 7)])
    }

    // MARK: - ImageIO Decoding (PNG, EXIF Orientation, Animated GIF)

    func testDecodeStaticPNGViaImageIO() throws {
        let redImage = try makeSolidCGImage(width: 1, height: 1, r: 220, g: 40, b: 30)
        let pngData = try encodePNG(redImage)

        let decoded = try XCTUnwrap(DecodedImage.decode(data: pngData))
        guard case .staticImage(let cgImage, _) = decoded else {
            return XCTFail("单帧 PNG 应解码为 staticImage")
        }
        XCTAssertEqual(cgImage.width, 1)
        XCTAssertEqual(cgImage.height, 1)
        XCTAssertEqual(decoded.pixelSize, CGSize(width: 1, height: 1))
        XCTAssertEqual(decoded.sourcePixelSize, CGSize(width: 1, height: 1))
        XCTAssertEqual(decoded.naturalPointSize, CGSize(width: 1, height: 1))
        XCTAssertEqual(decoded.totalDuration, 0)
        XCTAssertNotNil(decoded.frame(at: 0))
    }

    func testDecodeEXIFRotatedTIFFNormalizesPixelDimensions() throws {
        let rawImage = try makeSolidCGImage(width: 4, height: 2, r: 40, g: 140, b: 220)
        let tiffData = try encodeTIFF(rawImage, exifOrientation: 6)

        let decoded = try XCTUnwrap(DecodedImage.decode(data: tiffData))
        XCTAssertEqual(decoded.pixelSize, CGSize(width: 2, height: 4))
        XCTAssertEqual(decoded.sourcePixelSize, CGSize(width: 2, height: 4))
        XCTAssertEqual(decoded.naturalPointSize, CGSize(width: 2, height: 4))
    }

    func testDecodeDownsampledStaticAndEXIFRotatedBitmapsPreserveSourceDimensions() throws {
        // 1. 竖向长图降采样：400×4000 限边 800 后像素为 80×800，但原图逻辑尺寸必须保留 400×4000
        let tallImage = try makeSolidCGImage(width: 400, height: 4000, r: 60, g: 150, b: 230)
        let tallPNG = try encodePNG(tallImage)
        let decodedTall = try XCTUnwrap(DecodedImage.decode(data: tallPNG, maxPixelSize: 800))
        XCTAssertEqual(decodedTall.pixelSize, CGSize(width: 80, height: 800))
        XCTAssertEqual(decodedTall.sourcePixelSize, CGSize(width: 400, height: 4000))
        XCTAssertEqual(decodedTall.naturalPointSize, CGSize(width: 400, height: 4000))

        // 2. EXIF 旋转 90° 的长图降采样：原像素 2400×600 + orientation=6 -> 朝向校正后原尺寸 600×2400
        let rotatedRaw = try makeSolidCGImage(width: 2400, height: 600, r: 220, g: 120, b: 40)
        let rotatedTIFF = try encodeTIFF(rotatedRaw, exifOrientation: 6)
        let decodedRotated = try XCTUnwrap(DecodedImage.decode(data: rotatedTIFF, maxPixelSize: 600))
        XCTAssertEqual(decodedRotated.pixelSize, CGSize(width: 150, height: 600))
        XCTAssertEqual(decodedRotated.sourcePixelSize, CGSize(width: 600, height: 2400))
        XCTAssertEqual(decodedRotated.naturalPointSize, CGSize(width: 600, height: 2400))
    }

    func testDecodeAnimatedGIFClampsShortFrameDurationAndSelectsFrames() async throws {
        let frame0 = try makeSolidCGImage(width: 2, height: 2, r: 255, g: 0, b: 0)
        let frame1 = try makeSolidCGImage(width: 2, height: 2, r: 0, g: 0, b: 255)
        let gifData = try encodeGIF(frames: [
            (image: frame0, delay: 0.005),
            (image: frame1, delay: 0.08)
        ])

        let decodedResult = await DecodedImage.decodeAsync(data: gifData)
        let decoded = try XCTUnwrap(decodedResult)
        guard case .animated(let frames, _) = decoded else {
            return XCTFail("两帧 GIF 应解码为 animated")
        }
        XCTAssertEqual(frames.count, 2)
        XCTAssertGreaterThanOrEqual(frames[0].duration, DecodedImageFrame.minimumFrameDuration)
        XCTAssertEqual(frames[0].duration, 0.02, accuracy: 0.001)
        XCTAssertEqual(frames[1].duration, 0.08, accuracy: 0.001)
        XCTAssertEqual(decoded.totalDuration, 0.10, accuracy: 0.002)

        let firstAtStart = try XCTUnwrap(decoded.frame(at: 0.01))
        let secondAtMid = try XCTUnwrap(decoded.frame(at: 0.05))
        let wrappedToFirst = try XCTUnwrap(decoded.frame(at: 0.105))

        XCTAssertTrue(firstAtStart === frames[0].cgImage)
        XCTAssertTrue(secondAtMid === frames[1].cgImage)
        XCTAssertTrue(wrappedToFirst === frames[0].cgImage)
    }

    @MainActor
    func testAnimatedSmileyPreservesFrameDurationsAndReusesDecodedImages() throws {
        let red = try makeSolidCGImage(width: 2, height: 2, r: 255, g: 0, b: 0)
        let blue = try makeSolidCGImage(width: 2, height: 2, r: 0, g: 0, b: 255)
        let frames = [
            DecodedImageFrame(cgImage: red, duration: 0.005),
            DecodedImageFrame(cgImage: blue, duration: 0.08)
        ]
        XCTAssertNil(InlineSmileyImage.animation(for: []))
        XCTAssertNil(InlineSmileyImage.animation(for: [frames[0]]))
        let animation = try XCTUnwrap(InlineSmileyImage.animation(for: frames))
        XCTAssertEqual(animation.calculationMode, .discrete)
        XCTAssertEqual(animation.repeatCount, .infinity)
        XCTAssertEqual(animation.duration, 0.10, accuracy: 0.0001)
        let keyTimes = try XCTUnwrap(animation.keyTimes)
        XCTAssertEqual(keyTimes.count, 3)
        XCTAssertEqual(keyTimes.first, 0)
        XCTAssertEqual(keyTimes[1].doubleValue, 0.2, accuracy: 0.0001)
        XCTAssertEqual(keyTimes.last, 1)
        let images = try XCTUnwrap(animation.values as? [CGImage])
        XCTAssertEqual(images.count, 2)
        XCTAssertTrue(images[0] === red)
        XCTAssertTrue(images[1] === blue)
    }

    func testDecodeInvalidOrEmptyDataReturnsNil() {
        XCTAssertNil(DecodedImage.decode(data: Data()))
        XCTAssertNil(DecodedImage.decode(data: Data("not-an-image".utf8)))
        XCTAssertEqual(DecodedImageFrame.clampDuration(0.001), 0.02, accuracy: 0.0001)
        XCTAssertEqual(DecodedImageFrame.clampDuration(0), 0.10, accuracy: 0.0001)
        XCTAssertEqual(DecodedImageFrame.clampDuration(nil), 0.10, accuracy: 0.0001)
        XCTAssertEqual(DecodedImageFrame.clampDuration(0.12), 0.12, accuracy: 0.0001)
    }

    func testDecodeLargeAnimatedGIFBoundsAggregateDecodedMemory() throws {
        // 80 帧 256×256 若按全帧全分辨率解码将占用约 20 MB（超 16 MB 动图预算）。
        let frameA = try makeSolidCGImage(width: 256, height: 256, r: 220, g: 40, b: 40)
        let frameB = try makeSolidCGImage(width: 256, height: 256, r: 40, g: 120, b: 220)
        let frames = (0..<80).map { index in
            (image: index.isMultiple(of: 2) ? frameA : frameB, delay: 0.05)
        }
        let gifData = try encodeGIF(frames: frames)

        let decoded = try XCTUnwrap(DecodedImage.decode(data: gifData))
        XCTAssertLessThanOrEqual(
            decoded.estimatedMemoryBytes,
            DecodedImage.defaultMaxAnimatedMemoryBytes,
            "多帧大图动图解码必须受聚合内存预算约束，防止 OOM"
        )
        // 抽帧后须合并被跳过帧的时长，保持总播放时长一致（80 × 0.05s = 4.0s）。
        XCTAssertEqual(decoded.totalDuration, 4.0, accuracy: 0.05)

        // 紧预算下进一步降采样/抽帧也须严格不越界，且保留原始画布尺寸不把排版压窄。
        let tightBudget = 128 * 1024
        let tightDecoded = try XCTUnwrap(
            DecodedImage.decode(data: gifData, maxAnimatedMemoryBytes: tightBudget)
        )
        XCTAssertLessThanOrEqual(tightDecoded.estimatedMemoryBytes, tightBudget)
        XCTAssertLessThan(tightDecoded.pixelSize.width, 256)
        XCTAssertEqual(tightDecoded.sourcePixelSize, CGSize(width: 256, height: 256))
        XCTAssertEqual(tightDecoded.naturalPointSize, CGSize(width: 256, height: 256))

        // 32×32 单帧占 4 KB，低于两帧最小动图下限（8 KB）时退回单静态帧，同样保留原图尺寸。
        let ultraTightBudget = 4 * 1024
        let singleFrameFallback = try XCTUnwrap(
            DecodedImage.decode(data: gifData, maxAnimatedMemoryBytes: ultraTightBudget)
        )
        XCTAssertLessThanOrEqual(singleFrameFallback.estimatedMemoryBytes, ultraTightBudget)
        XCTAssertEqual(singleFrameFallback.sourcePixelSize, CGSize(width: 256, height: 256))
        if case .animated = singleFrameFallback {
            XCTFail("预算不足容纳两帧时应降级为单静态帧")
        }
    }

    func testAnimatedDecodePlanBounds300Frame1000pxAndPreservesSmallGIFs() {
        let hugePlan = DecodedImage.AnimatedDecodePlan.make(
            frameCount: 300,
            rawWidth: 1000,
            rawHeight: 1000,
            requestedMaxPixelSize: nil,
            maxMemoryBytes: DecodedImage.defaultMaxAnimatedMemoryBytes
        )
        XCTAssertLessThanOrEqual(hugePlan.estimatedTotalBytes, DecodedImage.defaultMaxAnimatedMemoryBytes)
        XCTAssertNotNil(hugePlan.effectiveMaxPixelSize)
        XCTAssertGreaterThan(hugePlan.frameStride, 1)
        XCTAssertGreaterThanOrEqual(hugePlan.keptFrameCount, 2)

        let wideBannerPlan = DecodedImage.AnimatedDecodePlan.make(
            frameCount: 200,
            rawWidth: 2000,
            rawHeight: 200,
            requestedMaxPixelSize: 1600,
            maxMemoryBytes: DecodedImage.defaultMaxAnimatedMemoryBytes
        )
        XCTAssertLessThanOrEqual(wideBannerPlan.estimatedTotalBytes, DecodedImage.defaultMaxAnimatedMemoryBytes)

        let smallSmileyPlan = DecodedImage.AnimatedDecodePlan.make(
            frameCount: 12,
            rawWidth: 48,
            rawHeight: 48,
            requestedMaxPixelSize: nil,
            maxMemoryBytes: DecodedImage.defaultMaxAnimatedMemoryBytes
        )
        XCTAssertEqual(smallSmileyPlan.frameStride, 1)
        XCTAssertEqual(smallSmileyPlan.keptFrameCount, 12)
        XCTAssertNil(smallSmileyPlan.effectiveMaxPixelSize)
    }

    @MainActor
    func testCachedImageLoadRevalidatesWithProviderWhenMemoryCacheExpiresOrClears() async throws {
        let url = URL(string: "https://api.bgm.tv/v0/users/alice/avatar?type=large")!
        let v1Data = try encodePNG(try makeSolidCGImage(width: 2, height: 2, r: 220, g: 30, b: 30))
        let v2Data = try encodePNG(try makeSolidCGImage(width: 4, height: 4, r: 30, g: 90, b: 220))

        let provider = MutableStubImageProvider(memoryData: v1Data, networkData: v1Data)
        let cache = DecodedImageMemoryCache(maxBytes: 8 * 1024 * 1024, maxEntries: 16)

        // 首次加载：命中内存并写入解码缓存。
        let firstResult = await CachedImageLoadCoordinator.load(
            url: url,
            maxPixelSize: nil,
            imageProvider: provider,
            cache: cache
        )
        let first = try XCTUnwrap(firstResult)
        XCTAssertEqual(first.pixelSize, CGSize(width: 2, height: 2))

        // 内存缓存仍在有效期内且字节未变：零网络请求且零重解码直接复用同一 CGImage。
        let freshHitResult = await CachedImageLoadCoordinator.load(
            url: url,
            maxPixelSize: nil,
            imageProvider: provider,
            cache: cache
        )
        let freshHit = try XCTUnwrap(freshHitResult)
        XCTAssertEqual(provider.loadCallCount, 0)
        XCTAssertTrue(freshHit.primaryCGImage === first.primaryCGImage)

        // 模拟 TTL 过期或仓库清空内存缓存，但提供器返回未变更字节（如磁盘命中或未改头像）：
        // 必须向提供器校验，但确认指纹一致后零重解码复用已有位图。
        provider.expireMemoryAndSetNetworkResponse(v1Data, cacheInMemory: true)
        let unchangedResult = await CachedImageLoadCoordinator.load(
            url: url,
            maxPixelSize: nil,
            imageProvider: provider,
            cache: cache
        )
        let unchanged = try XCTUnwrap(unchangedResult)
        XCTAssertEqual(provider.loadCallCount, 1)
        XCTAssertTrue(unchanged.primaryCGImage === first.primaryCGImage)

        // 模拟 TTL 再次过期且服务端头像已更新为 4×4。
        provider.expireMemoryAndSetNetworkResponse(v2Data, cacheInMemory: true)

        var placeholderSizes: [CGSize] = []
        let refreshedResult = await CachedImageLoadCoordinator.load(
            url: url,
            maxPixelSize: nil,
            imageProvider: provider,
            cache: cache,
            onPlaceholder: { placeholderSizes.append($0.pixelSize) }
        )
        let refreshed = try XCTUnwrap(refreshedResult)

        XCTAssertEqual(provider.loadCallCount, 2, "提供器内存过期后必须向提供器重新校验，不得直接复用陈旧解码图")
        XCTAssertEqual(placeholderSizes, [CGSize(width: 2, height: 2)], "重新校验期间应以旧解码图作即时占位避免闪烁")
        XCTAssertEqual(refreshed.pixelSize, CGSize(width: 4, height: 4), "刷新完成后应替换为提供器返回的最新位图")
    }

    @MainActor
    func testCachedImageLoadDoesNotPersistNoCacheResponsesAndEvictsFailedStaleEntries() async throws {
        let url = URL(string: "https://lain.bgm.tv/pic/photo/ephemeral.png")!
        let v1Data = try encodePNG(try makeSolidCGImage(width: 3, height: 3, r: 100, g: 180, b: 80))
        let v2Data = try encodePNG(try makeSolidCGImage(width: 5, height: 5, r: 200, g: 80, b: 120))

        // 模拟 Cache-Control: no-cache / no-store：loadImageData 返回字节，但提供器不将其写入内存缓存。
        let noCacheProvider = MutableStubImageProvider(memoryData: nil, networkData: v1Data, cacheOnLoad: false)
        let cache = DecodedImageMemoryCache(maxBytes: 8 * 1024 * 1024, maxEntries: 16)

        let firstNoCache = await CachedImageLoadCoordinator.load(
            url: url,
            maxPixelSize: nil,
            imageProvider: noCacheProvider,
            cache: cache
        )
        XCTAssertEqual(firstNoCache?.pixelSize, CGSize(width: 3, height: 3))
        XCTAssertNil(cache.image(for: url, maxPixelSize: nil), "no-cache/no-store 响应不得滞留在全局解码缓存")

        noCacheProvider.expireMemoryAndSetNetworkResponse(v2Data, cacheInMemory: false)
        let secondNoCache = await CachedImageLoadCoordinator.load(
            url: url,
            maxPixelSize: nil,
            imageProvider: noCacheProvider,
            cache: cache
        )
        XCTAssertEqual(noCacheProvider.loadCallCount, 2)
        XCTAssertEqual(secondNoCache?.pixelSize, CGSize(width: 5, height: 5))

        // 若此前缓存过旧图，随后缓存被清空且刷新失败，须清除失效的解码缓存与占位。
        let staleProvider = MutableStubImageProvider(memoryData: v1Data, networkData: v1Data, cacheOnLoad: true)
        _ = await CachedImageLoadCoordinator.load(url: url, maxPixelSize: nil, imageProvider: staleProvider, cache: cache)
        XCTAssertNotNil(cache.image(for: url, maxPixelSize: nil))

        staleProvider.expireMemoryAndSetNetworkResponse(nil, cacheInMemory: false, shouldFail: true)
        var clearedStale = false
        let failedResult = await CachedImageLoadCoordinator.load(
            url: url,
            maxPixelSize: nil,
            imageProvider: staleProvider,
            cache: cache,
            onClearStalePlaceholder: { clearedStale = true }
        )
        XCTAssertNil(failedResult)
        XCTAssertTrue(clearedStale)
        XCTAssertNil(cache.image(for: url, maxPixelSize: nil))
    }

    func testDecodedImageCachePlaceholderLookupFallsBackAcrossMaxPixelSize() throws {
        let originalURL = URL(string: "https://lain.bgm.tv/pic/cover/l/ab/cd/12345.jpg")!
        let thumb400URL = URL(string: "https://lain.bgm.tv/r/400/pic/cover/l/ab/cd/12345.jpg")!
        let thumbData = try encodePNG(try makeSolidCGImage(width: 4, height: 6, r: 80, g: 130, b: 210))
        let thumbImage = try XCTUnwrap(DecodedImage.decode(data: thumbData))
        let fingerprint = SourceDataFingerprint.compute(thumbData)

        let cache = DecodedImageMemoryCache(maxBytes: 8 * 1024 * 1024, maxEntries: 16)
        cache.store(thumbImage, sourceFingerprint: fingerprint, for: thumb400URL, maxPixelSize: 400)

        let heroPlaceholder = cache.firstImage(in: [originalURL, thumb400URL], maxPixelSize: nil)
        XCTAssertNotNil(
            heroPlaceholder,
            "原图加载时应能跨 maxPixelSize 命中已解码的列表缩略图作为零闪烁垫图"
        )
        XCTAssertEqual(heroPlaceholder?.pixelSize, CGSize(width: 4, height: 6))
    }

    @MainActor
    func testDecodedImageCacheFirstAnySizeImagePriorityAndOriginalUpgrade() async throws {
        let primaryURL = URL(string: "https://lain.bgm.tv/pic/cover/l/ab/cd/98765.jpg")!
        let fallbackURL = URL(string: "https://lain.bgm.tv/r/400/pic/cover/l/ab/cd/98765.jpg")!
        let missingURL = URL(string: "https://lain.bgm.tv/pic/cover/l/ab/cd/00000.jpg")!

        let imgSmall = try makeSolidCGImage(width: 24, height: 32, r: 40, g: 80, b: 160)
        let imgMedium = try makeSolidCGImage(width: 48, height: 64, r: 80, g: 140, b: 220)
        let imgOriginal = try makeSolidCGImage(width: 36, height: 48, r: 220, g: 120, b: 40)
        let imgFallbackOriginal = try makeSolidCGImage(width: 96, height: 128, r: 60, g: 180, b: 90)
        let fp = SourceDataFingerprint.compute(Data([1, 2, 3, 4]))

        let cache = DecodedImageMemoryCache(maxBytes: 16 * 1024 * 1024, maxEntries: 16)
        XCTAssertNil(cache.firstAnySizeImage(matchingAnyOf: []))
        XCTAssertNil(cache.firstAnySizeImage(matchingAnyOf: [missingURL]))

        // 1. 仅存在 maxPixelSize: 360 时，精确原图查询未命中，但 firstAnySizeImage 同步命中 360 槽位
        cache.store(.staticImage(imgSmall), sourceFingerprint: fp, for: primaryURL, maxPixelSize: 360)
        XCTAssertNil(cache.image(for: primaryURL, maxPixelSize: nil))
        let hit360 = try XCTUnwrap(cache.firstAnySizeImage(matchingAnyOf: [primaryURL]))
        XCTAssertTrue(hit360.primaryCGImage === imgSmall)

        // 2. 同 URL 同时存在 360 与 800 时，优先更大的正 maxPixelSize（800 > 360）
        cache.store(.staticImage(imgMedium), sourceFingerprint: fp, for: primaryURL, maxPixelSize: 800)
        let hit800 = try XCTUnwrap(cache.firstAnySizeImage(matchingAnyOf: [primaryURL]))
        XCTAssertTrue(hit800.primaryCGImage === imgMedium)

        // 3. 候选 URL 严格按优先级顺序：即使 fallbackURL 已存原图，先命中的 primaryURL 仍优先返回
        cache.store(.staticImage(imgFallbackOriginal), sourceFingerprint: fp, for: fallbackURL, maxPixelSize: nil)
        let hitOrdered = try XCTUnwrap(cache.firstAnySizeImage(matchingAnyOf: [missingURL, primaryURL, fallbackURL]))
        XCTAssertTrue(hitOrdered.primaryCGImage === imgMedium)
        let hitFallbackFirst = try XCTUnwrap(cache.firstAnySizeImage(matchingAnyOf: [fallbackURL, primaryURL]))
        XCTAssertTrue(hitFallbackFirst.primaryCGImage === imgFallbackOriginal)

        // 4. 同 URL 同时存在原图（maxPixelSize: nil）与正 maxPixelSize（800 / 360）时，优先原图
        cache.store(.staticImage(imgOriginal), sourceFingerprint: fp, for: primaryURL, maxPixelSize: nil)
        let hitOriginal = try XCTUnwrap(cache.firstAnySizeImage(matchingAnyOf: [primaryURL]))
        XCTAssertTrue(hitOriginal.primaryCGImage === imgOriginal)
        XCTAssertTrue(cache.firstCachedCGImage(matchingAnyOf: [primaryURL]) === imgOriginal)

        // 5. 验证已有 360 缓存占位时，CachedImageLoadCoordinator 仍会拉取并升级至请求的原图（maxPixelSize: nil）
        let upgradeCache = DecodedImageMemoryCache(maxBytes: 16 * 1024 * 1024, maxEntries: 16)
        upgradeCache.store(.staticImage(imgSmall), sourceFingerprint: fp, for: primaryURL, maxPixelSize: 360)
        let fullPNG = try encodePNG(try makeSolidCGImage(width: 12, height: 16, r: 200, g: 50, b: 80))
        let provider = MutableStubImageProvider(memoryData: nil, networkData: fullPNG, cacheOnLoad: true)
        var capturedPlaceholders: [CGSize] = []

        let upgraded = await CachedImageLoadCoordinator.load(
            url: primaryURL,
            maxPixelSize: nil,
            placeholderCandidates: [],
            hasPlaceholderForCurrentURL: false,
            imageProvider: provider,
            cache: upgradeCache,
            onPlaceholder: { capturedPlaceholders.append($0.pixelSize) }
        )
        XCTAssertEqual(provider.loadCallCount, 1)
        XCTAssertEqual(capturedPlaceholders, [CGSize(width: 24, height: 32)])
        XCTAssertEqual(upgraded?.pixelSize, CGSize(width: 12, height: 16))
        XCTAssertEqual(upgradeCache.image(for: primaryURL, maxPixelSize: nil)?.pixelSize, CGSize(width: 12, height: 16))
    }

    func testDecodedImageCacheMaxEntryBytesProtectsExistingEntriesFromOversizedImage() throws {
        let smallURL = URL(string: "https://lain.bgm.tv/r/400/pic/cover/l/a6/66/326_D8wjw.jpg")!
        let giantURL = URL(string: "https://lain.bgm.tv/pic/cover/l/52/fe/418229_gcFij.jpg")!
        let smallImage = try makeSolidCGImage(width: 64, height: 64, r: 40, g: 120, b: 180)
        let giantImage = try makeSolidCGImage(width: 512, height: 512, r: 210, g: 80, b: 60)
        let fp = SourceDataFingerprint.compute(Data([7, 8, 9]))

        // 总容量 2MB、单条上限 256KB：smallImage (~16KB) 保留，giantImage (~1MB) 超过单条上限被拒绝且不驱逐已有条目。
        let cache = DecodedImageMemoryCache(
            maxBytes: 2 * 1024 * 1024,
            maxEntries: 16,
            maxEntryBytes: 256 * 1024
        )
        cache.store(.staticImage(smallImage), sourceFingerprint: fp, for: smallURL, maxPixelSize: nil)
        XCTAssertNotNil(cache.image(for: smallURL, maxPixelSize: nil))

        cache.store(.staticImage(giantImage), sourceFingerprint: fp, for: giantURL, maxPixelSize: nil)
        XCTAssertNil(
            cache.image(for: giantURL, maxPixelSize: nil),
            "超过 maxEntryBytes 的单张超大位图不应写入全局解码缓存"
        )
        XCTAssertTrue(
            cache.image(for: smallURL, maxPixelSize: nil)?.primaryCGImage === smallImage,
            "拒绝超大单条后必须保留既有列表封面缓存，避免首帧转场空白"
        )
    }

    @MainActor
    func testPlaceholderDecodeCapsOversizedDiskFallbackToDefaultMaxPixelSize() async throws {
        let targetURL = URL(string: "https://lain.bgm.tv/r/400/pic/cover/l/a6/66/326_D8wjw.jpg")!
        let oversizedOriginalURL = URL(string: "https://lain.bgm.tv/pic/cover/l/a6/66/326_D8wjw.jpg")!
        let oversizedPNG = try encodePNG(try makeSolidCGImage(width: 1200, height: 1600, r: 50, g: 100, b: 150))
        let targetPNG = try encodePNG(try makeSolidCGImage(width: 300, height: 400, r: 90, g: 140, b: 190))

        let provider = DiskFallbackStubImageProvider(
            diskDataByURL: [oversizedOriginalURL: oversizedPNG],
            networkDataByURL: [targetURL: targetPNG]
        )
        let cache = DecodedImageMemoryCache(maxBytes: 16 * 1024 * 1024, maxEntries: 16)
        var placeholderSizes: [CGSize] = []

        let result = await CachedImageLoadCoordinator.load(
            url: targetURL,
            maxPixelSize: nil,
            placeholderCandidates: [oversizedOriginalURL, targetURL],
            hasPlaceholderForCurrentURL: false,
            imageProvider: provider,
            cache: cache,
            onPlaceholder: { placeholderSizes.append($0.pixelSize) }
        )

        XCTAssertEqual(result?.pixelSize, CGSize(width: 300, height: 400))
        let placeholderSize = try XCTUnwrap(placeholderSizes.first)
        XCTAssertLessThanOrEqual(
            max(placeholderSize.width, placeholderSize.height),
            CGFloat(CachedImageLoadCoordinator.defaultPlaceholderMaxPixelSize),
            "冷启动回退磁盘原图作临时占位时必须按上限降采样，防止单张超大占位图挤空缓存"
        )
        XCTAssertEqual(
            CachedImageLoadCoordinator.resolvedPlaceholderMaxPixelSize(for: 200),
            200,
            "显式更小 maxPixelSize 时占位图不得超出请求像素上限"
        )
    }

    // MARK: - CoverAmbientPalette & LRU Cache

    func testCoverAmbientPaletteExtractsBottomWeightedSeamColorAndUsesLRUCache() throws {
        let blueImage = try makeSolidCGImage(width: 36, height: 54, r: 30, g: 110, b: 220)
        let splitImage = try makeVerticalSplitCGImage(
            width: 36,
            height: 54,
            topRGBA: (220, 45, 45, 255),
            bottomRGBA: (35, 110, 225, 255)
        )
        let brightLowerImage = try makeSolidCGImage(width: 36, height: 54, r: 235, g: 225, b: 195)
        let darkLowerImage = try makeSolidCGImage(width: 36, height: 54, r: 50, g: 55, b: 85)

        let bluePalette = CoverAmbientPalette.extract(from: blueImage)
        XCTAssertNotEqual(bluePalette, .fallback)
        XCTAssertGreaterThan(bluePalette.darkCrest.b, bluePalette.darkCrest.r)
        XCTAssertGreaterThan(bluePalette.darkSeam.b, bluePalette.darkSeam.r)

        // 上红下蓝图：下边缘接缝带应由底部蓝色主导。
        let splitPalette = CoverAmbientPalette.extract(from: splitImage)
        XCTAssertGreaterThan(splitPalette.darkSeam.b, splitPalette.darkSeam.r)

        // 亮下缘封面应获得更高的暗色顶/缝明度以平滑溶底。
        let brightPalette = CoverAmbientPalette.extract(from: brightLowerImage)
        let darkPalette = CoverAmbientPalette.extract(from: darkLowerImage)
        XCTAssertGreaterThan(brightPalette.darkSeam.r, darkPalette.darkSeam.r)

        // 验证有界 LRU 缓存命中与淘汰策略。
        let cache = CoverAmbientPaletteCache(capacity: 2)
        let first = CoverAmbientPalette.extract(from: blueImage, cacheKey: "k1", cache: cache)
        // 相同键传入不同图片，命中缓存应直接返回首次结果。
        let cachedHit = CoverAmbientPalette.extract(from: brightLowerImage, cacheKey: "k1", cache: cache)
        XCTAssertEqual(first, cachedHit)
        XCTAssertEqual(cache.count, 1)

        _ = CoverAmbientPalette.extract(from: brightLowerImage, cacheKey: "k2", cache: cache)
        // 访问 k1 刷新活跃度，随后插入 k3 应淘汰最久未使用的 k2。
        XCTAssertEqual(cache.palette(forKey: "k1"), first)
        _ = CoverAmbientPalette.extract(from: darkLowerImage, cacheKey: "k3", cache: cache)
        XCTAssertEqual(cache.count, 2)
        XCTAssertNotNil(cache.palette(forKey: "k1"))
        XCTAssertNil(cache.palette(forKey: "k2"))
        XCTAssertNotNil(cache.palette(forKey: "k3"))
    }

    func testCharacterPortraitCrestMonogramAndStableToneIndex() {
        XCTAssertEqual(CharacterPortraitCrest.monogram(for: "  千反田爱瑠 "), "千")
        XCTAssertEqual(CharacterPortraitCrest.monogram(for: "frieren"), "F")
        XCTAssertEqual(CharacterPortraitCrest.monogram(for: "   "), "")

        let idxA = CharacterPortraitCrest.toneIndex(seed: Int.min, count: 6)
        let idxB = CharacterPortraitCrest.toneIndex(seed: 1024, count: 6)
        XCTAssertTrue((0..<6).contains(idxA))
        XCTAssertEqual(idxB, 1024 % 6)
    }

    // MARK: - ImmersiveHeroScaffold Pure Geometry & Inset Rules

    func testHeroLayoutMetricsHeightAndSlotCalculations() {
        XCTAssertEqual(HeroLayoutMetrics.heroHeightAspectRatio, 1.50, accuracy: 0.0001)
        XCTAssertEqual(HeroLayoutMetrics.minimumHeroHeight, 580, accuracy: 0.001)
        XCTAssertEqual(HeroLayoutMetrics.maximumHeroHeight, 668, accuracy: 0.001)

        XCTAssertEqual(HeroLayoutMetrics.heroHeight(forScreenWidth: 375), 580, accuracy: 0.001)
        XCTAssertEqual(HeroLayoutMetrics.heroHeight(forScreenWidth: 410), 410 * 1.50, accuracy: 0.001)
        XCTAssertEqual(HeroLayoutMetrics.heroHeight(forScreenWidth: 460), 668, accuracy: 0.001)

        XCTAssertEqual(HeroLayoutMetrics.slotHeight(heroHeight: 610, restingTopInset: 116), 494, accuracy: 0.001)
        XCTAssertEqual(HeroLayoutMetrics.slotHeight(heroHeight: 400, restingTopInset: 120), 320, accuracy: 0.001)
    }

    func testHeroInsetStateNeverAbsorbsRefreshControlExtraInset() {
        var state = HeroInsetState()
        XCTAssertEqual(state.effectiveRestingTopInset, 116)

        // 首帧仅状态栏高度 59pt（< 90pt 临时值），导航栏就位后稳定到 116pt。
        state.update(metrics: HeroScrollMetrics(offsetY: -59, topInset: 59), isRefreshing: false)
        XCTAssertEqual(state.restingTopInset, 59)
        state.update(metrics: HeroScrollMetrics(offsetY: -116, topInset: 116), isRefreshing: false)
        XCTAssertEqual(state.restingTopInset, 116)
        XCTAssertEqual(state.refreshExtraInset, 0)

        // UIRefreshControl 展开叠加 +60pt（无论 isRefreshing 是否已置位），绝不能污染 restingTopInset。
        state.update(metrics: HeroScrollMetrics(offsetY: -176, topInset: 176), isRefreshing: false)
        XCTAssertEqual(state.restingTopInset, 116)
        XCTAssertEqual(state.refreshExtraInset, 60, accuracy: 0.001)

        state.update(metrics: HeroScrollMetrics(offsetY: -176, topInset: 176), isRefreshing: true)
        XCTAssertEqual(state.restingTopInset, 116)
        XCTAssertEqual(state.refreshExtraInset, 60, accuracy: 0.001)

        // 刷新结束后恢复 116pt，extra 归零。
        state.update(metrics: HeroScrollMetrics(offsetY: -116, topInset: 116), isRefreshing: false)
        XCTAssertEqual(state.restingTopInset, 116)
        XCTAssertEqual(state.refreshExtraInset, 0, accuracy: 0.001)

        // 若顶栏真实变矮（如横屏/形态变化到 98pt），允许向下修正基线。
        state.update(metrics: HeroScrollMetrics(offsetY: -98, topInset: 98), isRefreshing: false)
        XCTAssertEqual(state.restingTopInset, 98)

        // 若尚处于 < 90pt 临时值时即触发刷新，刷新态的 +60pt 同样不可被吸收。
        var earlyRefreshState = HeroInsetState(restingTopInset: 59)
        earlyRefreshState.update(metrics: HeroScrollMetrics(offsetY: -119, topInset: 119), isRefreshing: true)
        XCTAssertEqual(earlyRefreshState.restingTopInset, 59)
        XCTAssertEqual(earlyRefreshState.refreshExtraInset, 60, accuracy: 0.001)

        // 即使先前残留 <= 0.5pt，回落到静止基线时 refreshExtraInset 必须干净归零。
        var residualState = HeroInsetState(restingTopInset: 116, refreshExtraInset: 0.4)
        residualState.update(metrics: HeroScrollMetrics(offsetY: -116, topInset: 116), isRefreshing: false)
        XCTAssertEqual(residualState.refreshExtraInset, 0)
    }

    func testHeroCurtainOffsetAndClipShape() {
        // 外层居中缩放时，horizontalMidX 仍停在 width/2，反算横滑偏移应严格为 0。
        XCTAssertEqual(
            HeroLayoutMetrics.curtainHorizontalOffset(horizontalMidX: 200, width: 400),
            0,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            HeroLayoutMetrics.curtainHorizontalOffset(horizontalMidX: 100, width: 400),
            -100,
            accuracy: 0.0001
        )

        let clip = HorizontalPageClipShape(topBleed: 800)
        let bounds = clip.path(in: CGRect(x: 0, y: 0, width: 400, height: 600)).boundingRect
        XCTAssertEqual(bounds, CGRect(x: 0, y: -800, width: 400, height: 1400))

        let p0 = CoverAmbientPalette.fallback
        let p1 = CoverAmbientPalette(
            darkCrest: AmbientRGB(r: 0.40, g: 0.20, b: 0.10),
            darkSeam: AmbientRGB(r: 0.30, g: 0.15, b: 0.10),
            darkAfterglow: AmbientRGB(r: 0.15, g: 0.08, b: 0.06),
            lightCrest: AmbientRGB(r: 0.90, g: 0.80, b: 0.70),
            lightSeam: AmbientRGB(r: 0.92, g: 0.85, b: 0.80),
            lightAfterglow: AmbientRGB(r: 0.96, g: 0.94, b: 0.92)
        )
        let midState = HeroBackdropTransitionState.resolved(palettes: [p0, p1], progress: 0.5)
        XCTAssertEqual(midState.leadingPalette, p0)
        XCTAssertEqual(midState.trailingPalette, p1)
        XCTAssertEqual(midState.fraction, 0.5, accuracy: 0.0001)
    }

    @MainActor
    func testImmersiveHeroDissolvePaletteAndContinuousTailBounds() throws {
        let vividPurple = try makeSolidCGImage(width: 36, height: 54, r: 180, g: 40, b: 220)
        let vividGreen = try makeSolidCGImage(width: 36, height: 54, r: 30, g: 200, b: 90)

        for image in [vividPurple, vividGreen] {
            let palette = CoverAmbientPalette.extract(from: image)
            let darkCrestHSB = AmbientRGB.toHSB(
                r: palette.darkCrest.r,
                g: palette.darkCrest.g,
                b: palette.darkCrest.b
            )
            let darkSeamHSB = AmbientRGB.toHSB(
                r: palette.darkSeam.r,
                g: palette.darkSeam.g,
                b: palette.darkSeam.b
            )
            let darkAfterglowHSB = AmbientRGB.toHSB(
                r: palette.darkAfterglow.r,
                g: palette.darkAfterglow.g,
                b: palette.darkAfterglow.b
            )
            let lightCrestHSB = AmbientRGB.toHSB(
                r: palette.lightCrest.r,
                g: palette.lightCrest.g,
                b: palette.lightCrest.b
            )
            let lightSeamHSB = AmbientRGB.toHSB(
                r: palette.lightSeam.r,
                g: palette.lightSeam.g,
                b: palette.lightSeam.b
            )
            let lightAfterglowHSB = AmbientRGB.toHSB(
                r: palette.lightAfterglow.r,
                g: palette.lightAfterglow.g,
                b: palette.lightAfterglow.b
            )

            let eps = 1e-6
            XCTAssertGreaterThanOrEqual(darkCrestHSB.s, 0.24 - eps)
            XCTAssertLessThanOrEqual(darkCrestHSB.s, 0.50 + eps)
            XCTAssertGreaterThanOrEqual(darkCrestHSB.b, 0.24 - eps)
            XCTAssertLessThanOrEqual(darkCrestHSB.b, 0.36 + eps)

            XCTAssertGreaterThanOrEqual(darkSeamHSB.s, 0.24 - eps)
            XCTAssertLessThanOrEqual(darkSeamHSB.s, 0.46 + eps)
            XCTAssertGreaterThanOrEqual(darkSeamHSB.b, 0.14 - eps)
            XCTAssertLessThanOrEqual(darkSeamHSB.b, 0.20 + eps)

            XCTAssertGreaterThanOrEqual(darkAfterglowHSB.s, 0.20 - eps)
            XCTAssertLessThanOrEqual(darkAfterglowHSB.s, 0.36 + eps)
            XCTAssertEqual(darkAfterglowHSB.b, 0.085, accuracy: 0.005)

            XCTAssertGreaterThanOrEqual(lightCrestHSB.s, 0.14 - eps)
            XCTAssertLessThanOrEqual(lightCrestHSB.s, 0.28 + eps)
            XCTAssertEqual(lightCrestHSB.b, 0.91, accuracy: 0.005)

            XCTAssertGreaterThanOrEqual(lightSeamHSB.s, 0.12 - eps)
            XCTAssertLessThanOrEqual(lightSeamHSB.s, 0.24 + eps)
            XCTAssertEqual(lightSeamHSB.b, 0.94, accuracy: 0.005)

            XCTAssertGreaterThanOrEqual(lightAfterglowHSB.s, 0.06 - eps)
            XCTAssertLessThanOrEqual(lightAfterglowHSB.s, 0.14 + eps)
            XCTAssertEqual(lightAfterglowHSB.b, 0.96, accuracy: 0.005)
        }

        XCTAssertGreaterThanOrEqual(HeroLayoutMetrics.defaultBackdropTailHeight, 480)
        let backdrop = ImmersiveHeroBackdrop(state: .single(.fallback), heroHeight: 600)
        XCTAssertEqual(backdrop.tailHeight, 560, accuracy: 0.001)
    }

    @MainActor
    func testImmersiveHeroScrollViewPreservesPureBlackLowerCanvasInDarkMode() throws {
        let vividBlue = try makeSolidCGImage(width: 36, height: 54, r: 28, g: 88, b: 235)
        let bluePalette = CoverAmbientPalette.extract(from: vividBlue)

        let view = ImmersiveHeroScrollView(
            backdropState: .single(bluePalette),
            canvasColor: ChogumiColors.canvas
        ) { _ in
            Color.clear
        } body: {
            Color.clear.frame(height: 1200)
        }
        .frame(width: 200, height: 1500)
        .environment(\.colorScheme, .dark)

        let renderer = ImageRenderer(content: view)
        renderer.scale = 1.0
        let cgImage = try XCTUnwrap(renderer.cgImage)
        let lowerPixel = try sampleRGB(in: cgImage, yRatio: 0.92)
        XCTAssertEqual(lowerPixel.r, 0, "深色模式滚过头图过渡区后，下半屏画布必须保持纯黑 #000000")
        XCTAssertEqual(lowerPixel.g, 0, "深色模式滚过头图过渡区后，下半屏画布必须保持纯黑 #000000")
        XCTAssertEqual(lowerPixel.b, 0, "深色模式滚过头图过渡区后，下半屏画布必须保持纯黑 #000000（不得残留蓝黑底色）")
    }

    private func sampleRGB(in image: CGImage, yRatio: CGFloat) throws -> (r: UInt8, g: UInt8, b: UInt8) {
        let width = image.width
        let height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let context = try XCTUnwrap(CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let row = min(max(0, Int((CGFloat(height - 1) * yRatio).rounded())), height - 1)
        let col = width / 2
        let offset = (row * width + col) * 4
        return (pixels[offset], pixels[offset + 1], pixels[offset + 2])
    }

    private func sampleAlpha(in image: CGImage, yRatio: CGFloat) throws -> Double {
        let width = image.width
        let height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let context = try XCTUnwrap(CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let row = min(max(0, Int((CGFloat(height - 1) * yRatio).rounded())), height - 1)
        let col = width / 2
        let offset = (row * width + col) * 4
        return Double(pixels[offset + 3]) / 255.0
    }

    @MainActor
    func testImmersiveHeroScrollViewRendersPinnedHeroBackdropFromTopAndPreservesPureBlackLowerCanvas() throws {
        let vividBlue = try makeSolidCGImage(width: 36, height: 54, r: 28, g: 88, b: 235)
        let bluePalette = CoverAmbientPalette.extract(from: vividBlue)

        let view = ImmersiveHeroScrollView(
            backdropState: .single(bluePalette),
            canvasColor: ChogumiColors.canvas
        ) { context in
            Color(red: 0.90, green: 0.18, blue: 0.18)
                .frame(width: context.screenWidth, height: context.effectiveHeight)
        } hero: { _ in
            Color.clear
        } body: {
            Color.clear.frame(height: 1200)
        }
        .frame(width: 200, height: 1500)
        .environment(\.colorScheme, .dark)

        let renderer = ImageRenderer(content: view)
        renderer.scale = 1.0
        let cgImage = try XCTUnwrap(renderer.cgImage)

        let topPixel = try sampleRGB(in: cgImage, yRatio: 0.02)
        XCTAssertGreaterThan(topPixel.r, 180, "物理贴顶头图必须从屏幕 y = 0 开始铺满")
        XCTAssertLessThan(topPixel.b, 80, "物理贴顶头图顶边必须呈现封面主色而非底层蓝调氛围")

        let lowerPixel = try sampleRGB(in: cgImage, yRatio: 0.92)
        XCTAssertEqual(lowerPixel.r, 0, "深色模式滚过头图过渡区后，下半屏画布必须保持纯黑 #000000")
        XCTAssertEqual(lowerPixel.g, 0, "深色模式滚过头图过渡区后，下半屏画布必须保持纯黑 #000000")
        XCTAssertEqual(lowerPixel.b, 0, "深色模式滚过头图过渡区后，下半屏画布必须保持纯黑 #000000（不得残留蓝黑底色）")
    }

    func testPinnedArtworkLayoutPinsTopToZeroAcrossArbitraryPullDownAndTracksScrollUp() {
        let heroHeight: CGFloat = 600

        // 可交互的全幅封面在滚动层内，以底边为锚点等比放大，抵消向下位移。
        for inset: CGFloat in [0, 96, 116, 134] {
            for top: CGFloat in [-120, 0, 60, 210, 500] {
                let context = HeroLayoutContext(
                    screenWidth: 390, heroHeight: heroHeight, restingTopInset: inset,
                    slotHeight: heroHeight - inset, refreshExtraInset: top == 60 ? 60 : 0
                )
                let scale = HeroLayoutMetrics.pinnedArtworkScale(context: context, viewportMinY: top - inset)
                XCTAssertEqual(top - heroHeight * (scale - 1), min(top, 0), accuracy: 0.001)
            }
        }

        // 静止态：顶边贴合 y = 0，无拉长。
        let rest = HeroLayoutMetrics.pinnedArtworkLayout(heroHeight: heroHeight, scrolledY: 0)
        XCTAssertEqual(rest.offsetY, 0, accuracy: 0.0001)
        XCTAssertEqual(rest.effectiveHeight, heroHeight, accuracy: 0.0001)
        XCTAssertEqual(rest.pullDown, 0, accuracy: 0.0001)

        // 任意幅度下拉（轻拉、刷新悬停 +60pt、大跨度 +240pt 与 +500pt）：
        // 顶边恒锁死于 y = 0，底边无上限 1:1 跟随下移前景。
        for pullDown: CGFloat in [1, 60, 240, 500] {
            let layout = HeroLayoutMetrics.pinnedArtworkLayout(heroHeight: heroHeight, scrolledY: -pullDown)
            XCTAssertEqual(layout.offsetY, 0, accuracy: 0.0001)
            XCTAssertEqual(layout.pullDown, pullDown, accuracy: 0.0001)
            XCTAssertEqual(layout.effectiveHeight, heroHeight + pullDown, accuracy: 0.0001)
            XCTAssertEqual(layout.offsetY + layout.effectiveHeight, heroHeight + pullDown, accuracy: 0.0001)
        }

        // 上滑浏览正文：保持基础高度并 1:1 平移上移 -scrolledY。
        let scrolledUp = HeroLayoutMetrics.pinnedArtworkLayout(heroHeight: heroHeight, scrolledY: 180)
        XCTAssertEqual(scrolledUp.offsetY, -180, accuracy: 0.0001)
        XCTAssertEqual(scrolledUp.effectiveHeight, heroHeight, accuracy: 0.0001)
        XCTAssertEqual(scrolledUp.pullDown, 0, accuracy: 0.0001)

        // 非有限数值与非正基础高度安全兜底。
        for nonFinite: CGFloat in [.nan, .infinity, -.infinity] {
            let fallback = HeroLayoutMetrics.pinnedArtworkLayout(heroHeight: heroHeight, scrolledY: nonFinite)
            XCTAssertEqual(fallback.offsetY, 0, accuracy: 0.0001)
            XCTAssertEqual(fallback.effectiveHeight, heroHeight, accuracy: 0.0001)
            XCTAssertEqual(fallback.pullDown, 0, accuracy: 0.0001)
        }
        let clampedHeight = HeroLayoutMetrics.pinnedArtworkLayout(heroHeight: 0, scrolledY: -40)
        XCTAssertEqual(clampedHeight.offsetY, 0, accuracy: 0.0001)
        XCTAssertEqual(clampedHeight.pullDown, 40, accuracy: 0.0001)
        XCTAssertEqual(clampedHeight.effectiveHeight, 41, accuracy: 0.0001)
    }

    // MARK: - EpisodeProgressGauge 6 Tiers & Zero-Comma Formatting

    func testEpisodeGaugeTierResolvesAllSixTiersAndBoundaries() {
        XCTAssertEqual(EpisodeGaugeTier.resolve(total: -1), .unknown)
        XCTAssertEqual(EpisodeGaugeTier.resolve(total: 0), .unknown)
        XCTAssertEqual(EpisodeGaugeTier.resolve(total: 1), .single)
        XCTAssertEqual(EpisodeGaugeTier.resolve(total: 2), .short)
        XCTAssertEqual(EpisodeGaugeTier.resolve(total: 3), .short)
        XCTAssertEqual(EpisodeGaugeTier.resolve(total: 5), .short)
        XCTAssertEqual(EpisodeGaugeTier.resolve(total: 6), .season)
        XCTAssertEqual(EpisodeGaugeTier.resolve(total: 12), .season)
        XCTAssertEqual(EpisodeGaugeTier.resolve(total: 16), .season)
        XCTAssertEqual(EpisodeGaugeTier.resolve(total: 17), .doubleSeason)
        XCTAssertEqual(EpisodeGaugeTier.resolve(total: 24), .doubleSeason)
        XCTAssertEqual(EpisodeGaugeTier.resolve(total: 30), .doubleSeason)
        XCTAssertEqual(EpisodeGaugeTier.resolve(total: 31), .yearly)
        XCTAssertEqual(EpisodeGaugeTier.resolve(total: 50), .yearly)
        XCTAssertEqual(EpisodeGaugeTier.resolve(total: 100), .yearly)
        XCTAssertEqual(EpisodeGaugeTier.resolve(total: 101), .longRunning)
        XCTAssertEqual(EpisodeGaugeTier.resolve(total: 1500), .longRunning)
    }

    func testEpisodeProgressGaugeZeroCommaFormattingAndCapsuleMetrics() {
        let count = EpisodeProgressGauge.countText(watched: 1124, total: 1500)
        XCTAssertEqual(count, "1124/1500")
        XCTAssertFalse(count.contains(","))

        let window = EpisodeProgressGauge.vernierWindow(watched: 1124, total: 1500, windowSize: 20)
        XCTAssertEqual(window, 1121...1140)
        let rangeText = EpisodeProgressGauge.windowRangeText(start: window.lowerBound, end: window.upperBound)
        XCTAssertEqual(rangeText, "1121–1140")
        XCTAssertFalse(rangeText.contains(","))

        let summary = EpisodeProgressGauge.accessibilitySummary(watched: 1124, aired: 1128, total: 1500)
        XCTAssertTrue(summary.contains("1124/1500"))
        XCTAssertTrue(summary.contains("4"))
        XCTAssertFalse(summary.contains(","))
        XCTAssertFalse(summary.contains("·"))
        XCTAssertFalse(summary.contains("•"))

        XCTAssertEqual(ActionCapsuleMetrics.todayQuick, CGSize(width: 74, height: 26))
        XCTAssertEqual(ActionCapsuleMetrics.progressAction, CGSize(width: 90, height: 28))
        XCTAssertEqual(ActionCapsuleMetrics.gridPlusOne, CGSize(width: 42, height: 24))
    }

    func testYearlyRulerShrinksTicksAndGapsWithinNarrowWidthBudget() {
        let narrow = EpisodeProgressGauge.YearlyRulerLayout.resolve(count: 100, width: 140, compact: true)
        XCTAssertGreaterThan(narrow.tickWidth, 0)
        XCTAssertGreaterThan(narrow.interGap, 0)
        XCTAssertEqual(narrow.extraGroupGap, 0)
        XCTAssertLessThanOrEqual(
            narrow.totalSpan,
            140.0 + 1e-3,
            "100 ticks in 140pt width must shrink proportionally instead of overflowing bounds"
        )

        let ultraNarrow = EpisodeProgressGauge.YearlyRulerLayout.resolve(count: 100, width: 80, compact: true)
        XCTAssertGreaterThan(ultraNarrow.tickWidth, 0)
        XCTAssertEqual(ultraNarrow.extraGroupGap, 0)
        XCTAssertLessThanOrEqual(ultraNarrow.totalSpan, 80.0 + 1e-3)

        let wide = EpisodeProgressGauge.YearlyRulerLayout.resolve(count: 50, width: 320, compact: false)
        XCTAssertGreaterThanOrEqual(wide.tickWidth, 0.8)
        XCTAssertEqual(wide.extraGroupGap, 0)
        XCTAssertLessThanOrEqual(wide.totalSpan, 320.0 + 1e-3)
    }

    @MainActor
    func testEpisodeProgressGaugeMaintainsStrictlyEqualSegmentWidthsAndGaps() throws {
        let cases: [(total: Int, compact: Bool, width: CGFloat, height: CGFloat, sampleYRatio: CGFloat, expectedSegments: Int)] = [
            (total: 12, compact: false, width: 240, height: 16, sampleYRatio: 0.5, expectedSegments: 12),
            (total: 24, compact: false, width: 280, height: 16, sampleYRatio: 0.5, expectedSegments: 24),
            (total: 160, compact: true, width: 240, height: 20, sampleYRatio: 0.82, expectedSegments: 16),
        ]

        for entry in cases {
            let view = EpisodeProgressGauge(
                watched: entry.total,
                aired: entry.total,
                total: entry.total,
                compact: entry.compact
            )
            .frame(width: entry.width, height: entry.height)
            .background(Color.white)
            .environment(\.colorScheme, .light)

            let renderer = ImageRenderer(content: view)
            renderer.scale = 4.0
            let cgImage = try XCTUnwrap(renderer.cgImage)
            let runs = try scanHorizontalDarkRuns(in: cgImage, yRatio: entry.sampleYRatio)

            XCTAssertEqual(
                runs.segments.count,
                entry.expectedSegments,
                "total=\(entry.total) 应渲染出 \(entry.expectedSegments) 格等宽刻度"
            )
            let segSpread = (runs.segments.max() ?? 0) - (runs.segments.min() ?? 0)
            let gapSpread = (runs.gaps.max() ?? 0) - (runs.gaps.min() ?? 0)
            XCTAssertLessThanOrEqual(
                segSpread,
                2,
                "total=\(entry.total) 各集刻度宽度必须严格相等（实测像素宽度: \(runs.segments)）"
            )
            XCTAssertLessThanOrEqual(
                gapSpread,
                2,
                "total=\(entry.total) 相邻集间距必须严格相等、无分节宽缝（实测像素间距: \(runs.gaps)）"
            )
        }

        // 验证已播未看区段在纯黑画布下渲染温暖琥珀高光与环境泛光像素。
        let backlogRenderer = ImageRenderer(
            content: EpisodeProgressGauge(watched: 8, aired: 10, total: 10)
                .padding(.vertical, 6)
                .frame(width: 240, height: 24)
                .background(Color.black)
                .environment(\.colorScheme, .dark)
        )
        backlogRenderer.scale = 2.0
        let backlogImage = try XCTUnwrap(backlogRenderer.cgImage)
        XCTAssertGreaterThan(
            try countWarmAmberPixels(in: backlogImage),
            40,
            "已播未看刻度必须渲染琥珀高光与泛光像素"
        )
    }

    private func countWarmAmberPixels(in image: CGImage) throws -> Int {
        let width = image.width
        let height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let context = try XCTUnwrap(CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

        var count = 0
        for idx in stride(from: 0, to: pixels.count, by: 4) {
            let r = Int(pixels[idx])
            let g = Int(pixels[idx + 1])
            let b = Int(pixels[idx + 2])
            if r > 60 && g > 30 && r > b + 50 {
                count += 1
            }
        }
        return count
    }

    private func scanHorizontalDarkRuns(
        in image: CGImage,
        yRatio: CGFloat
    ) throws -> (segments: [Int], gaps: [Int]) {
        let width = image.width
        let height = image.height
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let context = try XCTUnwrap(CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

        let row = min(max(0, Int((CGFloat(height) * yRatio).rounded())), height - 1)
        var segments: [Int] = []
        var gaps: [Int] = []
        var currentDark = 0
        var currentGap = 0
        var seenFirstSegment = false

        for x in 0..<width {
            let offset = (row * width + x) * 4
            let lum = (Int(pixels[offset]) + Int(pixels[offset + 1]) + Int(pixels[offset + 2])) / 3
            let isDark = lum < 160
            if isDark {
                if seenFirstSegment && currentGap > 0 {
                    gaps.append(currentGap)
                    currentGap = 0
                }
                seenFirstSegment = true
                currentDark += 1
            } else if seenFirstSegment {
                if currentDark > 0 {
                    segments.append(currentDark)
                    currentDark = 0
                }
                currentGap += 1
            }
        }
        if currentDark > 0 {
            segments.append(currentDark)
        }
        return (segments, gaps)
    }

    // MARK: - Synthetic Image Generators

    private func makeSolidCGImage(
        width: Int,
        height: Int,
        r: UInt8,
        g: UInt8,
        b: UInt8,
        a: UInt8 = 255
    ) throws -> CGImage {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        for index in stride(from: 0, to: bytes.count, by: 4) {
            bytes[index] = r
            bytes[index + 1] = g
            bytes[index + 2] = b
            bytes[index + 3] = a
        }
        return try makeCGImage(from: &bytes, width: width, height: height)
    }

    private func makeVerticalSplitCGImage(
        width: Int,
        height: Int,
        topRGBA: (UInt8, UInt8, UInt8, UInt8),
        bottomRGBA: (UInt8, UInt8, UInt8, UInt8)
    ) throws -> CGImage {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let splitRow = height / 2
        for y in 0..<height {
            let color = y < splitRow ? topRGBA : bottomRGBA
            for x in 0..<width {
                let offset = (y * width + x) * 4
                bytes[offset] = color.0
                bytes[offset + 1] = color.1
                bytes[offset + 2] = color.2
                bytes[offset + 3] = color.3
            }
        }
        return try makeCGImage(from: &bytes, width: width, height: height)
    }

    private func makeCGImage(from bytes: inout [UInt8], width: Int, height: Int) throws -> CGImage {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let context = try XCTUnwrap(CGContext(
            data: &bytes,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        return try XCTUnwrap(context.makeImage())
    }

    private func encodePNG(_ image: CGImage) throws -> Data {
        let data = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(
            data,
            UTType.png.identifier as CFString,
            1,
            nil
        ))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return data as Data
    }

    private func encodeTIFF(_ image: CGImage, exifOrientation: Int) throws -> Data {
        let data = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(
            data,
            UTType.tiff.identifier as CFString,
            1,
            nil
        ))
        let props: [CFString: Any] = [
            kCGImagePropertyOrientation: exifOrientation
        ]
        CGImageDestinationAddImage(destination, image, props as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return data as Data
    }

    private func encodeGIF(frames: [(image: CGImage, delay: Double)]) throws -> Data {
        let data = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(
            data,
            UTType.gif.identifier as CFString,
            frames.count,
            nil
        ))
        let containerProperties: [CFString: Any] = [
            kCGImagePropertyGIFDictionary: [
                kCGImagePropertyGIFLoopCount: 0
            ]
        ]
        CGImageDestinationSetProperties(destination, containerProperties as CFDictionary)
        for frame in frames {
            let frameProperties: [CFString: Any] = [
                kCGImagePropertyGIFDictionary: [
                    kCGImagePropertyGIFUnclampedDelayTime: frame.delay,
                    kCGImagePropertyGIFDelayTime: frame.delay
                ]
            ]
            CGImageDestinationAddImage(destination, frame.image, frameProperties as CFDictionary)
        }
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return data as Data
    }
}

private struct MemoryStubImageProvider: ImageDataProviding {
    let cache: [URL: Data]

    func cachedMemoryData(for url: URL) -> Data? {
        cache[url]
    }

    func loadImageData(from url: URL) async throws -> Data {
        if let hit = cache[url] {
            return hit
        }
        throw ImageDataProviderError.unavailable
    }
}

private final class MutableStubImageProvider: ImageDataProviding {
    private struct State: Sendable {
        var memoryData: Data?
        var networkData: Data?
        var cacheOnLoad: Bool
        var loadCallCount = 0
        var shouldFail = false
    }

    private let state: Mutex<State>

    init(memoryData: Data?, networkData: Data?, cacheOnLoad: Bool = true) {
        self.state = Mutex(State(memoryData: memoryData, networkData: networkData, cacheOnLoad: cacheOnLoad))
    }

    var loadCallCount: Int {
        state.withLock { $0.loadCallCount }
    }

    func expireMemoryAndSetNetworkResponse(_ data: Data?, cacheInMemory: Bool, shouldFail: Bool = false) {
        state.withLock {
            $0.memoryData = nil
            $0.networkData = data
            $0.cacheOnLoad = cacheInMemory
            $0.shouldFail = shouldFail
        }
    }

    func replaceMemoryData(_ data: Data?) {
        state.withLock {
            $0.memoryData = data
        }
    }

    func cachedMemoryData(for url: URL) -> Data? {
        state.withLock { $0.memoryData }
    }

    func loadImageData(from url: URL) async throws -> Data {
        let result: Result<Data, ImageDataProviderError> = state.withLock { state in
            state.loadCallCount += 1
            if state.shouldFail {
                return .failure(.unavailable)
            }
            guard let data = state.networkData else {
                return .failure(.unavailable)
            }
            if state.cacheOnLoad {
                state.memoryData = data
            }
            return .success(data)
        }
        return try result.get()
    }
}

private final class DiskFallbackStubImageProvider: ImageDataProviding {
    private let diskDataByURL: [URL: Data]
    private let networkDataByURL: [URL: Data]
    private let memoryState = Mutex<[URL: Data]>([:])

    init(diskDataByURL: [URL: Data], networkDataByURL: [URL: Data]) {
        self.diskDataByURL = diskDataByURL
        self.networkDataByURL = networkDataByURL
    }

    func cachedMemoryData(for url: URL) -> Data? {
        memoryState.withLock { $0[url] }
    }

    func firstCachedData(in candidates: [URL]) async -> Data? {
        for url in candidates {
            if let hit = diskDataByURL[url] {
                return hit
            }
        }
        return nil
    }

    func loadImageData(from url: URL) async throws -> Data {
        guard let data = networkDataByURL[url] else {
            throw ImageDataProviderError.unavailable
        }
        memoryState.withLock { $0[url] = data }
        return data
    }
}
