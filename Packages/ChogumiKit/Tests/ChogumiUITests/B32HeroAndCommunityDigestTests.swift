import ChogumiModel
@testable import ChogumiUI
import CoreGraphics
import Foundation
import SwiftUI
import XCTest

final class B32HeroAndCommunityDigestTests: XCTestCase {
    private static let forbiddenMiddleDots: [String] = ["·", "•", "・", "⋅", "∙", "‧", "･"]

    // MARK: - 1. CoverAmbientPaletteCache 规范键 + subjectId + DecodedImageMemoryCache 同步解析

    func testCoverAmbientPaletteCacheCanonicalKeyAndSubjectIdInstantLookup() throws {
        let blueImage = try makeSolidCGImage(width: 36, height: 54, r: 28, g: 98, b: 226)
        let greenImage = try makeSolidCGImage(width: 36, height: 54, r: 34, g: 186, b: 92)
        let redImage = try makeSolidCGImage(width: 36, height: 54, r: 215, g: 52, b: 48)

        let bluePalette = CoverAmbientPalette.extract(from: blueImage)
        let greenPalette = CoverAmbientPalette.extract(from: greenImage)
        let redPalette = CoverAmbientPalette.extract(from: redImage)

        let cache = CoverAmbientPaletteCache(capacity: 2)
        let keyA = "https://lain.bgm.tv/pic/cover/l/ab/cd/101.jpg"
        let keyB = "https://lain.bgm.tv/pic/cover/l/ab/cd/102.jpg"
        let keyC = "https://lain.bgm.tv/pic/cover/l/ab/cd/103.jpg"

        cache.store(bluePalette, forKey: keyA, subjectId: 101)
        XCTAssertEqual(cache.palette(forKey: keyA), bluePalette)
        XCTAssertEqual(cache.palette(forSubjectId: 101), bluePalette)

        // 通过 canonicalKey 命中时同步回填新的 subjectId 二级索引
        let resolvedViaKey = cache.resolveImmediate(canonicalKey: keyA, candidateURLs: [], subjectId: 999)
        XCTAssertEqual(resolvedViaKey, bluePalette)
        XCTAssertEqual(cache.palette(forSubjectId: 999), bluePalette)

        // 仅凭 subjectId 命中时亦即时返回
        let resolvedViaSubject = cache.resolveImmediate(canonicalKey: nil, candidateURLs: [], subjectId: 101)
        XCTAssertEqual(resolvedViaSubject, bluePalette)

        // 主键与 subjectId 二级索引均受容量上限有界淘汰
        cache.store(greenPalette, forKey: keyB, subjectId: 102)
        cache.store(redPalette, forKey: keyC, subjectId: 103)
        XCTAssertEqual(cache.count, 2)
        XCTAssertNil(cache.palette(forKey: keyA))
        XCTAssertEqual(cache.palette(forKey: keyB), greenPalette)
        XCTAssertEqual(cache.palette(forKey: keyC), redPalette)
        XCTAssertNil(cache.palette(forSubjectId: 101))
        XCTAssertEqual(cache.palette(forSubjectId: 103), redPalette)
    }

    func testResolveImmediateExtractsFromDecodedImageMemoryCacheAcrossMaxPixelSizes() throws {
        let urlFull = URL(string: "https://lain.bgm.tv/pic/cover/l/ab/cd/400602.jpg")!
        let url800 = URL(string: "https://lain.bgm.tv/r/800/pic/cover/l/ab/cd/400602.jpg")!
        let url400 = URL(string: "https://lain.bgm.tv/r/400/pic/cover/l/ab/cd/400602.jpg")!
        let unrelatedURL = URL(string: "https://lain.bgm.tv/pic/cover/l/ff/ee/999.jpg")!

        let decodedCache = DecodedImageMemoryCache(maxBytes: 8 * 1024 * 1024, maxEntries: 16)
        let blueImage = try makeSolidCGImage(width: 48, height: 64, r: 30, g: 108, b: 230)
        let fingerprint = SourceDataFingerprint.compute(Data([1, 2, 3, 4]))

        // 列表卡片以 r/400 + maxPixelSize: 360 写入解码内存缓存
        decodedCache.store(.staticImage(blueImage), sourceFingerprint: fingerprint, for: url400, maxPixelSize: 360)

        XCTAssertNil(decodedCache.firstCachedCGImage(matchingAnyOf: [unrelatedURL]))
        let matchedCG = try XCTUnwrap(decodedCache.firstCachedCGImage(matchingAnyOf: [urlFull, url800, url400]))
        XCTAssertTrue(matchedCG === blueImage)

        let paletteCache = CoverAmbientPaletteCache(capacity: 8)
        let canonical = urlFull.absoluteString
        let resolved = try XCTUnwrap(
            paletteCache.resolveImmediate(
                canonicalKey: canonical,
                candidateURLs: [urlFull, url800, url400],
                subjectId: 400_602,
                imageCache: decodedCache
            )
        )
        XCTAssertNotEqual(resolved, .fallback)
        XCTAssertGreaterThan(resolved.darkCrest.b, resolved.darkCrest.r)
        XCTAssertEqual(paletteCache.palette(forKey: canonical), resolved)
        XCTAssertEqual(paletteCache.palette(forSubjectId: 400_602), resolved)
    }

    func testResolveImmediateDoesNotReuseOrPoisonChangedCoverKeyForSameSubject() throws {
        let oldCoverImage = try makeSolidCGImage(width: 36, height: 54, r: 28, g: 98, b: 226)
        let newCoverImage = try makeSolidCGImage(width: 36, height: 54, r: 215, g: 52, b: 48)
        let oldPalette = CoverAmbientPalette.extract(from: oldCoverImage)

        let cache = CoverAmbientPaletteCache(capacity: 8)
        let oldKey = "https://lain.bgm.tv/pic/cover/l/ab/cd/500.jpg"
        let newKey = "https://lain.bgm.tv/pic/cover/l/ef/01/500_v2.jpg"
        let newURL = URL(string: newKey)!

        cache.store(oldPalette, forKey: oldKey, subjectId: 500)

        // 封面地址变更且新图尚未解码时，不得复用旧封面调色板，也不得污染新键缓存
        let staleLookup = cache.resolveImmediate(
            canonicalKey: newKey,
            candidateURLs: [newURL],
            subjectId: 500,
            imageCache: DecodedImageMemoryCache(maxBytes: 1024 * 1024, maxEntries: 4)
        )
        XCTAssertNil(staleLookup)
        XCTAssertNil(cache.palette(forKey: newKey))

        // 新图已解码时应提取新封面调色板并覆盖 subjectId 二级索引
        let decodedCache = DecodedImageMemoryCache(maxBytes: 4 * 1024 * 1024, maxEntries: 8)
        decodedCache.store(
            .staticImage(newCoverImage),
            sourceFingerprint: SourceDataFingerprint.compute(Data([9, 8, 7])),
            for: newURL,
            maxPixelSize: 400
        )
        let refreshed = try XCTUnwrap(
            cache.resolveImmediate(
                canonicalKey: newKey,
                candidateURLs: [newURL],
                subjectId: 500,
                imageCache: decodedCache
            )
        )
        XCTAssertNotEqual(refreshed, oldPalette)
        XCTAssertGreaterThan(refreshed.darkCrest.r, refreshed.darkCrest.b)
        XCTAssertEqual(cache.palette(forKey: newKey), refreshed)
        XCTAssertEqual(cache.palette(forSubjectId: 500), refreshed)
    }

    // MARK: - 2. 渐进模糊头图滚动沉降进度与像素验黑

    func testHeroLayoutMetricsScrollSinkProgressBoundsAndMonotonicRamp() {
        let heroHeight: CGFloat = 600

        XCTAssertEqual(HeroLayoutMetrics.scrollSinkProgress(scrolledY: -120, heroHeight: heroHeight), 0, accuracy: 0.0001)
        XCTAssertEqual(HeroLayoutMetrics.scrollSinkProgress(scrolledY: 0, heroHeight: heroHeight), 0, accuracy: 0.0001)
        XCTAssertEqual(HeroLayoutMetrics.scrollSinkProgress(scrolledY: 60, heroHeight: heroHeight), 0, accuracy: 0.0001)

        let mid = HeroLayoutMetrics.scrollSinkProgress(scrolledY: 225, heroHeight: heroHeight)
        XCTAssertEqual(mid, 0.5, accuracy: 0.0001)

        let quarter = HeroLayoutMetrics.scrollSinkProgress(scrolledY: 142.5, heroHeight: heroHeight)
        let threeQuarter = HeroLayoutMetrics.scrollSinkProgress(scrolledY: 307.5, heroHeight: heroHeight)
        XCTAssertGreaterThan(quarter, 0)
        XCTAssertLessThan(quarter, mid)
        XCTAssertGreaterThan(threeQuarter, mid)
        XCTAssertLessThan(threeQuarter, 1)

        XCTAssertEqual(HeroLayoutMetrics.scrollSinkProgress(scrolledY: 390, heroHeight: heroHeight), 1, accuracy: 0.0001)
        XCTAssertEqual(HeroLayoutMetrics.scrollSinkProgress(scrolledY: 900, heroHeight: heroHeight), 1, accuracy: 0.0001)

        // 非有限与非正高度安全回落 0
        XCTAssertEqual(HeroLayoutMetrics.scrollSinkProgress(scrolledY: .nan, heroHeight: heroHeight), 0, accuracy: 0.0001)
        XCTAssertEqual(HeroLayoutMetrics.scrollSinkProgress(scrolledY: 100, heroHeight: 0), 0, accuracy: 0.0001)
    }

    @MainActor
    func testHeroProgressiveBlurBackdropDissolveMaskAndPureCanvasMerge() throws {
        // 清晰层底缘羽化遮罩在 0.82 前保持 100% 清晰无雾，于 0.82...1.00 经 C2 曲线归零无硬切边
        let maskRenderer = ImageRenderer(
            content: HeroSharpArtworkDissolveMask()
                .frame(width: 16, height: 200)
        )
        maskRenderer.scale = 1.0
        let maskCG = try XCTUnwrap(maskRenderer.cgImage)
        let alphaAt80 = try sampleAlpha(in: maskCG, yRatio: 0.80)
        let alphaAt91 = try sampleAlpha(in: maskCG, yRatio: 0.91)
        let alphaAt995 = try sampleAlpha(in: maskCG, yRatio: 0.995)
        XCTAssertGreaterThanOrEqual(alphaAt80, 0.99)
        XCTAssertLessThan(alphaAt91, alphaAt80)
        XCTAssertLessThanOrEqual(alphaAt995, 0.02)

        // 深色模式：顶部呈现海报原色，延展过渡区之后严格回归底层画布色（无溢出接缝）
        let vividBlue = try makeSolidCGImage(width: 36, height: 54, r: 28, g: 88, b: 235)
        let bluePalette = CoverAmbientPalette.extract(from: vividBlue)
        let context = HeroBackdropContext(
            screenWidth: 200,
            heroHeight: 400,
            effectiveHeight: 400,
            pullDown: 0,
            offsetY: 0,
            scrollSinkProgress: 0
        )

        let darkStage = ZStack(alignment: .top) {
            Color.black
            HeroProgressiveBlurArtworkBackdrop(
                backdropContext: context,
                ambientPalette: bluePalette
            ) {
                Color(red: 0.88, green: 0.24, blue: 0.20)
            }
        }
        .frame(width: 200, height: 900)
        .environment(\.colorScheme, .dark)

        let darkRenderer = ImageRenderer(content: darkStage)
        darkRenderer.scale = 1.0
        let darkCG = try XCTUnwrap(darkRenderer.cgImage)
        let topPixel = try sampleRGB(in: darkCG, yRatio: 0.05)
        let tailEndPixel = try sampleRGB(in: darkCG, yRatio: 0.92)
        XCTAssertGreaterThan(topPixel.r, 170)
        XCTAssertEqual(tailEndPixel.r, 0)
        XCTAssertEqual(tailEndPixel.g, 0)
        XCTAssertEqual(tailEndPixel.b, 0)
    }

    // MARK: - 3. 方案 B「无框线滑轨摘要」Tab 文案与策划头像精选

    func testSubjectCommunityDigestTabTitlesFootersAndEmptyMessages() {
        XCTAssertEqual(SubjectCommunityDigestTab.allCases, [.reviews, .topics, .indexes])
        XCTAssertEqual(SubjectCommunityDigestTab.reviews.title, "长评")
        XCTAssertEqual(SubjectCommunityDigestTab.topics.title, "讨论版")
        XCTAssertEqual(SubjectCommunityDigestTab.indexes.title, "目录")

        XCTAssertEqual(SubjectCommunityDigestTab.reviews.footerTitle(count: 16), "查看全部 16 篇长评")
        XCTAssertEqual(SubjectCommunityDigestTab.topics.footerTitle(count: 12), "进入讨论版（12 个话题）")
        XCTAssertEqual(SubjectCommunityDigestTab.indexes.footerTitle(count: 1330), "浏览全部 1330 个收录目录")

        XCTAssertEqual(SubjectCommunityDigestTab.reviews.footerTitle(count: nil), "查看全部长评")
        XCTAssertEqual(SubjectCommunityDigestTab.topics.footerTitle(count: 0), "进入讨论版")
        XCTAssertEqual(SubjectCommunityDigestTab.indexes.footerTitle(count: nil), "浏览收录目录")

        XCTAssertEqual(SubjectCommunityDigestTab.reviews.emptyMessage, "暂无长评")
        XCTAssertEqual(SubjectCommunityDigestTab.topics.emptyMessage, "暂无讨论话题")
        XCTAssertEqual(SubjectCommunityDigestTab.indexes.emptyMessage, "暂未被目录收录")

        let allOutputs = SubjectCommunityDigestTab.allCases.flatMap { tab in
            [tab.title, tab.footerTitle(count: 1234), tab.footerTitle(count: nil), tab.emptyMessage]
        }
        for text in allOutputs {
            XCTAssertFalse(text.contains(","), "计数不得包含千分位逗号：\(text)")
            for dot in Self.forbiddenMiddleDots {
                XCTAssertFalse(text.contains(dot), "禁止中点分隔符：\(text)")
            }
        }
    }

    func testWatchingRowSelectCuratedAvatarsPrioritizesCustomAndMasksDefaultsToCrests() {
        let customA = URL(string: "https://lain.bgm.tv/pic/user/l/000/10/01/1001.jpg")!
        let customB = URL(string: "https://lain.bgm.tv/pic/user/l/000/10/02/1002.jpg")!
        let defaultIcon = URL(string: "https://lain.bgm.tv/pic/user/l/icon.jpg")!

        let candidates: [WatchingAvatarCandidate] = [
            WatchingAvatarCandidate(id: "1", avatarURL: defaultIcon, isDefaultAvatar: true, fallbackInitial: "林", seed: 1),
            WatchingAvatarCandidate(id: "2", avatarURL: customA, isDefaultAvatar: false, fallbackInitial: "夏", seed: 2),
            WatchingAvatarCandidate(id: "3", avatarURL: defaultIcon, isDefaultAvatar: true, fallbackInitial: "K", seed: 3),
            WatchingAvatarCandidate(id: "4", avatarURL: customB, isDefaultAvatar: false, fallbackInitial: "墨", seed: 4),
            WatchingAvatarCandidate(id: "2", avatarURL: customA, isDefaultAvatar: false, fallbackInitial: "夏", seed: 2),
        ]

        let curated = WatchingRowPresentation.selectCuratedAvatars(candidates, limit: 3)
        XCTAssertEqual(curated.map(\.id), ["2", "4", "1"])
        XCTAssertEqual(curated[0].url, customA)
        XCTAssertEqual(curated[1].url, customB)
        XCTAssertNil(curated[2].url, "默认 Bangumi 占位头像必须置空 url 以回退为首字纹章")
        XCTAssertEqual(curated[2].fallbackInitial, "林")

        // 全员默认头像时全部回退为首字纹章，绝不堆叠重复默认图标
        let allDefaults = WatchingRowPresentation.selectCuratedAvatars(
            [candidates[0], candidates[2]],
            limit: 3
        )
        XCTAssertEqual(allDefaults.count, 2)
        XCTAssertTrue(allDefaults.allSatisfy { $0.url == nil })
    }

    func testWatchingRowCompactHeaderLabelPriorityAndZeroMiddleDots() {
        let doingSubject = SubjectBo(
            id: 1,
            type: .anime,
            name: "A",
            nameCn: "甲",
            collectionWish: 4_167,
            collectionCollect: 683,
            collectionDoing: 19_235
        )
        XCTAssertEqual(WatchingRowPresentation(subject: doingSubject).compactHeaderLabel, "19235 在看")

        let collectOnlySubject = SubjectBo(
            id: 2,
            type: .anime,
            name: "B",
            nameCn: "乙",
            collectionWish: 4_167,
            collectionCollect: 683,
            collectionDoing: 0
        )
        XCTAssertEqual(WatchingRowPresentation(subject: collectOnlySubject).compactHeaderLabel, "683 看过")

        let wishOnlySubject = SubjectBo(
            id: 3,
            type: .anime,
            name: "C",
            nameCn: "丙",
            collectionWish: 4_167,
            collectionCollect: 0,
            collectionDoing: 0
        )
        XCTAssertEqual(WatchingRowPresentation(subject: wishOnlySubject).compactHeaderLabel, "4167 想看")

        let emptySubject = SubjectBo(id: 4, type: .anime, name: "D", nameCn: "丁")
        XCTAssertEqual(WatchingRowPresentation(subject: emptySubject).compactHeaderLabel, "查看动态")

        for subject in [doingSubject, collectOnlySubject, wishOnlySubject, emptySubject] {
            let label = WatchingRowPresentation(subject: subject).compactHeaderLabel
            XCTAssertFalse(label.contains(","))
            for dot in Self.forbiddenMiddleDots {
                XCTAssertFalse(label.contains(dot))
            }
        }
    }

    // MARK: - Helpers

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
}
