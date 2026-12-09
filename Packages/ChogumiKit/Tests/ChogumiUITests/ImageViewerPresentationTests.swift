import ChogumiModel
@testable import ChogumiUI
import CoreGraphics
import Foundation
import SwiftUI
import XCTest

final class ImageViewerPresentationTests: XCTestCase {
    private struct StubMediaURLResolver: MediaURLResolving {
        func coverURL(raw: String?, quality: CoverQuality) -> URL? {
            guard let raw, !raw.isEmpty else { return nil }
            let suffix = quality == .original ? "original" : "scaled"
            return URL(string: "https://lain.bgm.tv/\(suffix)/\(raw)")
        }

        func portraitURL(raw: String?, quality: CoverQuality) -> URL? {
            guard let raw, !raw.isEmpty else { return nil }
            if raw.hasPrefix("https://") {
                return URL(string: raw.replacingOccurrences(of: "/m/", with: "/l/"))
            }
            return URL(string: "https://lain.bgm.tv/pic/crt/l/\(raw)")
        }

        func thumbnailURLs(for raw: String?) -> [URL] {
            guard let raw, !raw.isEmpty else { return [] }
            if raw.hasPrefix("https://") {
                return [
                    URL(string: raw.replacingOccurrences(of: "/m/", with: "/l/"))!,
                    URL(string: raw)!,
                ]
            }
            return [
                URL(string: "https://lain.bgm.tv/original/\(raw)")!,
                URL(string: "https://lain.bgm.tv/r/400/\(raw)")!,
                URL(string: "https://lain.bgm.tv/r/200/\(raw)")!,
                URL(string: "https://lain.bgm.tv/r/400/\(raw)")!,
            ]
        }

        func smileyURL(code: String) -> URL? { nil }

        func resolveBBCodeImageURL(raw: String?) -> URL? {
            guard let raw else { return nil }
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("bad://") else { return nil }
            if trimmed.hasPrefix("https://") {
                return URL(string: trimmed)
            }
            return URL(string: "https://lain.bgm.tv/pic/photo/l/\(trimmed)")
        }

        func originalImageURL(for url: URL) -> URL {
            let s = url.absoluteString
            if s.hasPrefix("https://lain.bgm.tv/r/200/") {
                return URL(string: s.replacingOccurrences(of: "https://lain.bgm.tv/r/200/", with: "https://lain.bgm.tv/"))!
            }
            if s.hasPrefix("https://lain.bgm.tv/pic/photo/m/") {
                return URL(string: s.replacingOccurrences(of: "/pic/photo/m/", with: "/pic/photo/l/"))!
            }
            return url
        }

        func isDefaultAvatarURL(_ raw: String?) -> Bool {
            guard let raw else { return false }
            return raw.contains("no_icon") || raw.contains("icon.jpg")
        }
    }

    // MARK: - ImageViewerRequest Factories

    func testRequestRejectsEmptyItemsAndClampsStartIndex() {
        XCTAssertNil(ImageViewerRequest(items: [], startIndex: 0))

        let itemA = ImageViewerItem(originalURL: URL(string: "https://example.com/a.jpg")!)
        let itemB = ImageViewerItem(originalURL: URL(string: "https://example.com/b.jpg")!)

        let clampedLow = ImageViewerRequest(items: [itemA, itemB], startIndex: -5)
        XCTAssertEqual(clampedLow?.startIndex, 0)

        let clampedHigh = ImageViewerRequest(items: [itemA, itemB], startIndex: 99)
        XCTAssertEqual(clampedHigh?.startIndex, 1)
    }

    func testSubjectCoverRequestUpgradesToOriginalAndDeduplicatesPlaceholders() {
        let resolver = StubMediaURLResolver()
        XCTAssertNil(ImageViewerRequest.subjectCover(rawURL: nil, resolver: resolver))
        XCTAssertNil(ImageViewerRequest.subjectCover(rawURL: "   ", resolver: resolver))
        XCTAssertNil(ImageViewerRequest.subjectCover(rawURL: "/img/no_icon_subject.png", resolver: resolver))

        let request = ImageViewerRequest.subjectCover(rawURL: "cover42.jpg", resolver: resolver)
        XCTAssertEqual(request?.items.count, 1)
        XCTAssertEqual(request?.items.first?.originalURL.absoluteString, "https://lain.bgm.tv/original/cover42.jpg")
        XCTAssertEqual(
            request?.items.first?.placeholderCandidates.map(\.absoluteString),
            [
                "https://lain.bgm.tv/r/400/cover42.jpg",
                "https://lain.bgm.tv/r/200/cover42.jpg",
            ]
        )
    }

    func testPortraitRequestUpgradesToLargeAndSkipsDefaultAvatar() {
        let resolver = StubMediaURLResolver()
        XCTAssertNil(ImageViewerRequest.portrait(rawURL: "https://lain.bgm.tv/pic/user/l/icon.jpg", resolver: resolver))

        let request = ImageViewerRequest.portrait(
            rawURL: "https://lain.bgm.tv/pic/user/m/000/01/18/1183252.jpg",
            resolver: resolver
        )
        XCTAssertEqual(
            request?.items.first?.originalURL.absoluteString,
            "https://lain.bgm.tv/pic/user/l/000/01/18/1183252.jpg"
        )
        XCTAssertEqual(
            request?.items.first?.placeholderCandidates.map(\.absoluteString),
            ["https://lain.bgm.tv/pic/user/m/000/01/18/1183252.jpg"]
        )
    }

    func testBBCodeDocumentAndGalleryPreserveOrderExcludeLinkedAndDisambiguateDuplicates() {
        let resolver = StubMediaURLResolver()
        let source = """
        第一张：
        [img]https://cdn.example.com/one.jpg[/img]
        带链接的不入画廊：
        [url=https://example.com/go][img]https://cdn.example.com/linked.jpg[/img][/url]
        [quote]
        引用里的第二张：
        [img]https://cdn.example.com/two.png[/img]
        [/quote]
        重复出现的同一张（应为第 3 张）：
        [img]https://cdn.example.com/one.jpg[/img]
        """

        let document = BBCodeRenderDocument.build(from: source)
        XCTAssertEqual(document.galleryImageItems.count, 3)
        XCTAssertEqual(document.galleryImageItems.map(\.galleryIndex), [0, 1, 2])
        XCTAssertEqual(
            document.galleryImageItems.map(\.rawSource),
            [
                "https://cdn.example.com/one.jpg",
                "https://cdn.example.com/two.png",
                "https://cdn.example.com/one.jpg",
            ]
        )

        // Tapping the 3rd image (duplicate URL of index 0) must open at startIndex 2.
        let tappedThird = document.galleryImageItems[2]
        let request = ImageViewerRequest.bbCodeGallery(
            items: document.galleryImageItems,
            tappedGalleryIndex: tappedThird.galleryIndex,
            tappedURL: URL(string: "https://cdn.example.com/one.jpg"),
            resolver: resolver
        )
        XCTAssertEqual(request?.items.count, 3)
        XCTAssertEqual(request?.startIndex, 2)
        XCTAssertEqual(
            request?.items.map(\.originalURL.absoluteString),
            [
                "https://cdn.example.com/one.jpg",
                "https://cdn.example.com/two.png",
                "https://cdn.example.com/one.jpg",
            ]
        )
    }

    func testBBCodeGalleryUpgradesResizedBangumiURLsAndRetainsEmbeddedPlaceholder() {
        let resolver = StubMediaURLResolver()
        let source = """
        [img]https://lain.bgm.tv/r/200/pic/cover/l/example.jpg[/img]
        [img]https://lain.bgm.tv/pic/photo/m/ab/cd.jpg[/img]
        [img]https://external.example.com/r/200/keep-me.png[/img]
        """
        let document = BBCodeRenderDocument.build(from: source)
        let request = ImageViewerRequest.bbCodeGallery(
            items: document.galleryImageItems,
            tappedGalleryIndex: 0,
            tappedURL: URL(string: "https://lain.bgm.tv/r/200/pic/cover/l/example.jpg"),
            resolver: resolver
        )
        XCTAssertEqual(request?.items.count, 3)
        XCTAssertEqual(request?.startIndex, 0)
        XCTAssertEqual(
            request?.items[0].originalURL.absoluteString,
            "https://lain.bgm.tv/pic/cover/l/example.jpg"
        )
        XCTAssertEqual(
            request?.items[0].placeholderCandidates.first?.absoluteString,
            "https://lain.bgm.tv/r/200/pic/cover/l/example.jpg"
        )
        XCTAssertEqual(
            request?.items[1].originalURL.absoluteString,
            "https://lain.bgm.tv/pic/photo/l/ab/cd.jpg"
        )
        XCTAssertEqual(
            request?.items[1].placeholderCandidates.first?.absoluteString,
            "https://lain.bgm.tv/pic/photo/m/ab/cd.jpg"
        )
        XCTAssertEqual(
            request?.items[2].originalURL.absoluteString,
            "https://external.example.com/r/200/keep-me.png"
        )
    }

    // MARK: - ImageViewerPhysics

    func testShouldDismissHonorsDistanceVelocityAndOppositeDirectionCancel() {
        // Distance threshold (down and up)
        XCTAssertTrue(ImageViewerPhysics.shouldDismiss(draggedY: 120, velocityY: 0))
        XCTAssertTrue(ImageViewerPhysics.shouldDismiss(draggedY: -125, velocityY: 10))
        XCTAssertFalse(ImageViewerPhysics.shouldDismiss(draggedY: 119, velocityY: 500))

        // Same-direction flick passes velocity threshold
        XCTAssertTrue(ImageViewerPhysics.shouldDismiss(draggedY: 30, velocityY: 1200))
        XCTAssertTrue(ImageViewerPhysics.shouldDismiss(draggedY: -25, velocityY: -1500))

        // Opposite-direction flick (dragged down, then flicked back up) must NOT dismiss
        XCTAssertFalse(ImageViewerPhysics.shouldDismiss(draggedY: 40, velocityY: -2000))
        XCTAssertFalse(ImageViewerPhysics.shouldDismiss(draggedY: -40, velocityY: 2000))

        // Zero displacement and non-finite inputs never dismiss
        XCTAssertFalse(ImageViewerPhysics.shouldDismiss(draggedY: 0, velocityY: 2400))
        XCTAssertFalse(ImageViewerPhysics.shouldDismiss(draggedY: .nan, velocityY: 2400))
        XCTAssertFalse(ImageViewerPhysics.shouldDismiss(draggedY: 100, velocityY: .infinity))
    }

    func testBackdropOpacityAndDragScaleBounds() {
        XCTAssertEqual(ImageViewerPhysics.backdropOpacity(forDraggedY: 0), 1.0, accuracy: 1e-6)
        XCTAssertEqual(ImageViewerPhysics.backdropOpacity(forDraggedY: 160), 0.5, accuracy: 1e-6)
        XCTAssertEqual(ImageViewerPhysics.backdropOpacity(forDraggedY: -320), 0.0, accuracy: 1e-6)
        XCTAssertEqual(ImageViewerPhysics.backdropOpacity(forDraggedY: 640), 0.0, accuracy: 1e-6)

        XCTAssertEqual(ImageViewerPhysics.dragScale(forDraggedY: 200, reduceMotion: true), 1.0, accuracy: 1e-6)
        XCTAssertEqual(ImageViewerPhysics.dragScale(forDraggedY: 200, reduceMotion: false), 0.9, accuracy: 1e-6)
        XCTAssertEqual(
            ImageViewerPhysics.dragScale(forDraggedY: 5000, reduceMotion: false),
            ImageViewerPhysics.dragScaleFloor,
            accuracy: 1e-6
        )
    }

    func testAspectFitRectAndDoubleTapTargetRect() {
        let fitted = ImageViewerPhysics.aspectFitRect(
            imagePixelSize: CGSize(width: 2000, height: 1000),
            in: CGSize(width: 400, height: 800)
        )
        XCTAssertEqual(fitted.width, 400, accuracy: 0.01)
        XCTAssertEqual(fitted.height, 200, accuracy: 0.01)
        XCTAssertEqual(fitted.minX, 0, accuracy: 0.01)
        XCTAssertEqual(fitted.minY, 300, accuracy: 0.01)

        let zoomRect = ImageViewerPhysics.doubleTapTargetRect(
            at: CGPoint(x: 390, y: 10),
            contentSize: CGSize(width: 400, height: 600),
            boundsSize: CGSize(width: 400, height: 800),
            targetScale: 2.5
        )
        XCTAssertEqual(zoomRect.width, 160, accuracy: 0.01)
        XCTAssertEqual(zoomRect.height, 320, accuracy: 0.01)
        XCTAssertEqual(zoomRect.maxX, 400, accuracy: 0.01)
        XCTAssertEqual(zoomRect.minY, 0, accuracy: 0.01)
    }

    // MARK: - ImageExportFormat Magic Bytes & Filename Sanitization

    func testImageExportFormatDetectsMagicHeadersAndRejectsInvalidData() {
        XCTAssertEqual(ImageExportFormat.detect(from: Data([0xFF, 0xD8, 0xFF, 0xE0])), .jpeg)
        XCTAssertEqual(
            ImageExportFormat.detect(from: Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])),
            .png
        )
        XCTAssertEqual(ImageExportFormat.detect(from: Data("GIF89a0000".utf8)), .gif)
        XCTAssertEqual(
            ImageExportFormat.detect(from: Data([0x52, 0x49, 0x46, 0x46, 0, 0, 0, 0, 0x57, 0x45, 0x42, 0x50])),
            .webp
        )
        XCTAssertEqual(
            ImageExportFormat.detect(from: Data([0, 0, 0, 0x18, 0x66, 0x74, 0x79, 0x70, 0x68, 0x65, 0x69, 0x63])),
            .heic
        )
        XCTAssertEqual(ImageExportFormat.detect(from: Data([0x42, 0x4D, 0x00, 0x00])), .bmp)

        XCTAssertNil(ImageExportFormat.detect(from: Data()))
        XCTAssertNil(ImageExportFormat.detect(from: Data("<html>403</html>".utf8)))
        XCTAssertNil(ImageExportFormat.detect(from: Data("<svg></svg>".utf8)))
    }

    func testExportFileNameUsesDetectedExtensionAndSanitizesStem() {
        let pngServedAsJpg = URL(string: "https://lain.bgm.tv/pic/cover/l/ab/cd/12345_hash.jpg?v=2#top")!
        XCTAssertEqual(
            ImageExportFormat.exportFileName(for: pngServedAsJpg, format: .png),
            "12345_hash.png"
        )

        let nonAscii = URL(string: "https://example.com/%E5%B0%81%E9%9D%A2.jpeg")!
        XCTAssertEqual(
            ImageExportFormat.exportFileName(for: nonAscii, format: .jpeg),
            "image.jpg"
        )

        let longStem = String(repeating: "a", count: 90)
        let longURL = URL(string: "https://example.com/\(longStem).gif")!
        let exported = ImageExportFormat.exportFileName(for: longURL, format: .gif)
        XCTAssertEqual(exported, "\(String(repeating: "a", count: 64)).gif")
    }

    // MARK: - ImageViewerChromeState

    @MainActor
    func testChromeStatePageCounterAndSavedFeedbackScope() {
        let single = ImageViewerChromeState(currentIndex: 0, totalCount: 1)
        XCTAssertNil(single.pageCounterText)

        let multi = ImageViewerChromeState(currentIndex: 1, totalCount: 5)
        XCTAssertEqual(multi.pageCounterText, "2 / 5")
        XCTAssertFalse(multi.showsSavedCheckmark)

        multi.savedFeedbackPageIndex = 1
        XCTAssertTrue(multi.showsSavedCheckmark)

        multi.currentIndex = 2
        XCTAssertEqual(multi.pageCounterText, "3 / 5")
        XCTAssertFalse(multi.showsSavedCheckmark)
    }

    // MARK: - Hero Source Scoping, Geometry Math, Registry & Sync Cache

    func testFactoriesAttachScopedSourceIDsAndIsolateIdenticalBBCodeURLsAcrossPosts() {
        let resolver = StubMediaURLResolver()

        let coverSource = ChogumiTransitionSourceID.imageViewer(
            surface: "subjectDetail",
            section: "heroCover",
            itemID: "42"
        )
        let coverRequest = ImageViewerRequest.subjectCover(
            rawURL: "cover42.jpg",
            resolver: resolver,
            sourceID: coverSource
        )
        XCTAssertEqual(coverRequest?.items.first?.sourceID, coverSource)

        let portraitSource = ChogumiTransitionSourceID.imageViewer(
            surface: "userProfile",
            section: "heroAvatar",
            itemID: "sai"
        )
        let portraitRequest = ImageViewerRequest.portrait(
            rawURL: "https://lain.bgm.tv/pic/user/m/000/01/18/1183252.jpg",
            resolver: resolver,
            sourceID: portraitSource
        )
        XCTAssertEqual(portraitRequest?.items.first?.sourceID, portraitSource)

        let sharedBBCode = """
        [img]https://cdn.example.com/same.jpg[/img]
        [img]https://cdn.example.com/same.jpg[/img]
        """
        let doc = BBCodeRenderDocument.build(from: sharedBBCode)

        let postARequest = ImageViewerRequest.bbCodeGallery(
            items: doc.galleryImageItems,
            tappedGalleryIndex: 0,
            tappedURL: URL(string: "https://cdn.example.com/same.jpg"),
            resolver: resolver,
            sourceScope: "post-101"
        )
        let postBRequest = ImageViewerRequest.bbCodeGallery(
            items: doc.galleryImageItems,
            tappedGalleryIndex: 0,
            tappedURL: URL(string: "https://cdn.example.com/same.jpg"),
            resolver: resolver,
            sourceScope: "post-202"
        )
        let unscopedRequest = ImageViewerRequest.bbCodeGallery(
            items: doc.galleryImageItems,
            tappedGalleryIndex: 0,
            tappedURL: URL(string: "https://cdn.example.com/same.jpg"),
            resolver: resolver,
            sourceScope: "   "
        )

        XCTAssertEqual(
            postARequest?.items.map(\.sourceID),
            [
                ChogumiTransitionSourceID.imageViewer(surface: "bbcode", section: "post-101", itemID: "gallery:0"),
                ChogumiTransitionSourceID.imageViewer(surface: "bbcode", section: "post-101", itemID: "gallery:1"),
            ]
        )
        XCTAssertEqual(
            postBRequest?.items.map(\.sourceID),
            [
                ChogumiTransitionSourceID.imageViewer(surface: "bbcode", section: "post-202", itemID: "gallery:0"),
                ChogumiTransitionSourceID.imageViewer(surface: "bbcode", section: "post-202", itemID: "gallery:1"),
            ]
        )
        XCTAssertNotEqual(postARequest?.items[0].sourceID, postBRequest?.items[0].sourceID)
        XCTAssertNotEqual(postARequest?.items[0].sourceID, postARequest?.items[1].sourceID)
        XCTAssertEqual(unscopedRequest?.items.map(\.sourceID), [nil, nil])
    }

    func testSourceImageFrameMatchesAspectFitAndFillWithoutDistortion() {
        // AspectFit: 2:1 landscape in square 100x100 clip -> 100x50 centered vertically
        let fitLandscape = ImageViewerPhysics.sourceImageFrame(
            imagePixelSize: CGSize(width: 2000, height: 1000),
            in: CGSize(width: 100, height: 100),
            contentMode: .aspectFit
        )
        XCTAssertEqual(fitLandscape.minX, 0, accuracy: 0.01)
        XCTAssertEqual(fitLandscape.minY, 25, accuracy: 0.01)
        XCTAssertEqual(fitLandscape.width, 100, accuracy: 0.01)
        XCTAssertEqual(fitLandscape.height, 50, accuracy: 0.01)

        // AspectFill(.top): 1:2 portrait in 112x112 circular clip -> 112x224 anchored at y = 0
        let fillTopPortrait = ImageViewerPhysics.sourceImageFrame(
            imagePixelSize: CGSize(width: 300, height: 600),
            in: CGSize(width: 112, height: 112),
            contentMode: .aspectFill(verticalAlignment: .top)
        )
        XCTAssertEqual(fillTopPortrait.minX, 0, accuracy: 0.01)
        XCTAssertEqual(fillTopPortrait.minY, 0, accuracy: 0.01)
        XCTAssertEqual(fillTopPortrait.width, 112, accuracy: 0.01)
        XCTAssertEqual(fillTopPortrait.height, 224, accuracy: 0.01)

        // AspectFill(.center): 1:2 portrait in 112x112 clip -> 112x224 centered vertically at y = -56
        let fillCenterPortrait = ImageViewerPhysics.sourceImageFrame(
            imagePixelSize: CGSize(width: 300, height: 600),
            in: CGSize(width: 112, height: 112),
            contentMode: .aspectFill(verticalAlignment: .center)
        )
        XCTAssertEqual(fillCenterPortrait.minX, 0, accuracy: 0.01)
        XCTAssertEqual(fillCenterPortrait.minY, -56, accuracy: 0.01)
        XCTAssertEqual(fillCenterPortrait.width, 112, accuracy: 0.01)
        XCTAssertEqual(fillCenterPortrait.height, 224, accuracy: 0.01)

        // AspectFill(.center): 2:1 landscape in 100x100 clip -> 200x100 centered horizontally at x = -50
        let fillCenterLandscape = ImageViewerPhysics.sourceImageFrame(
            imagePixelSize: CGSize(width: 1200, height: 600),
            in: CGSize(width: 100, height: 100),
            contentMode: .aspectFill(verticalAlignment: .center)
        )
        XCTAssertEqual(fillCenterLandscape.minX, -50, accuracy: 0.01)
        XCTAssertEqual(fillCenterLandscape.minY, 0, accuracy: 0.01)
        XCTAssertEqual(fillCenterLandscape.width, 200, accuracy: 0.01)
        XCTAssertEqual(fillCenterLandscape.height, 100, accuracy: 0.01)

        // Square image in square clip matches clip bounds under both alignments
        let squareFill = ImageViewerPhysics.sourceImageFrame(
            imagePixelSize: CGSize(width: 512, height: 512),
            in: CGSize(width: 92, height: 92),
            contentMode: .aspectFill(verticalAlignment: .top)
        )
        XCTAssertEqual(squareFill, CGRect(x: 0, y: 0, width: 92, height: 92))

        // Zero-size & non-finite guards
        XCTAssertEqual(
            ImageViewerPhysics.sourceImageFrame(
                imagePixelSize: CGSize(width: 100, height: 100),
                in: .zero,
                contentMode: .aspectFill(verticalAlignment: .center)
            ),
            .zero
        )
        XCTAssertEqual(
            ImageViewerPhysics.sourceImageFrame(
                imagePixelSize: .zero,
                in: CGSize(width: 80, height: 60),
                contentMode: .aspectFill(verticalAlignment: .top)
            ),
            CGRect(x: 0, y: 0, width: 80, height: 60)
        )
    }

    func testEffectiveCornerRadiusClampsCircularRoundedAndInvalidValues() {
        let circular = ImageViewerSourceGeometry(
            frameInContainer: CGRect(x: 20, y: 40, width: 112, height: 92),
            cornerRadius: 4,
            isCircular: true,
            contentMode: .aspectFill(verticalAlignment: .top),
            hidesSourceDuringFlight: true
        )
        XCTAssertEqual(ImageViewerPhysics.effectiveCornerRadius(for: circular), 46, accuracy: 1e-6)

        let rounded = ImageViewerSourceGeometry(
            frameInContainer: CGRect(x: 0, y: 0, width: 80, height: 80),
            cornerRadius: 12,
            isCircular: false,
            contentMode: .aspectFit,
            hidesSourceDuringFlight: true
        )
        XCTAssertEqual(ImageViewerPhysics.effectiveCornerRadius(for: rounded), 12, accuracy: 1e-6)

        let oversizedRadius = ImageViewerSourceGeometry(
            frameInContainer: CGRect(x: 0, y: 0, width: 40, height: 60),
            cornerRadius: 99,
            isCircular: false,
            contentMode: .aspectFit,
            hidesSourceDuringFlight: true
        )
        XCTAssertEqual(ImageViewerPhysics.effectiveCornerRadius(for: oversizedRadius), 20, accuracy: 1e-6)

        for invalidRadius in [CGFloat(-8), CGFloat(0), CGFloat.nan, CGFloat.infinity, -CGFloat.infinity] {
            let geom = ImageViewerSourceGeometry(
                frameInContainer: CGRect(x: 0, y: 0, width: 80, height: 80),
                cornerRadius: invalidRadius,
                isCircular: false,
                contentMode: .aspectFit,
                hidesSourceDuringFlight: true
            )
            XCTAssertEqual(ImageViewerPhysics.effectiveCornerRadius(for: geom), 0, accuracy: 1e-6)
        }

        let degenerateFrame = ImageViewerSourceGeometry(
            frameInContainer: CGRect(x: 0, y: 0, width: 0, height: 80),
            cornerRadius: 12,
            isCircular: true,
            contentMode: .aspectFit,
            hidesSourceDuringFlight: true
        )
        XCTAssertEqual(ImageViewerPhysics.effectiveCornerRadius(for: degenerateFrame), 0, accuracy: 1e-6)
    }

    func testIsAnchorRectVisibleEnforcesOverlapThresholdAndDegenerateGuards() {
        let viewport = CGRect(x: 0, y: 0, width: 393, height: 852)

        // Fully visible
        XCTAssertTrue(
            ImageViewerPhysics.isAnchorRectVisible(
                CGRect(x: 20, y: 120, width: 100, height: 100),
                in: viewport
            )
        )

        // Partially visible above threshold (20% >= 15%)
        XCTAssertTrue(
            ImageViewerPhysics.isAnchorRectVisible(
                CGRect(x: 20, y: -80, width: 100, height: 100),
                in: viewport
            )
        )

        // Partially visible below threshold (10% < 15%)
        XCTAssertFalse(
            ImageViewerPhysics.isAnchorRectVisible(
                CGRect(x: 20, y: -90, width: 100, height: 100),
                in: viewport
            )
        )

        // Completely off-screen
        XCTAssertFalse(
            ImageViewerPhysics.isAnchorRectVisible(
                CGRect(x: 20, y: 900, width: 100, height: 100),
                in: viewport
            )
        )

        // Degenerate tiny size below minimumAnchorDimension (4pt)
        XCTAssertFalse(
            ImageViewerPhysics.isAnchorRectVisible(
                CGRect(x: 20, y: 100, width: 3, height: 100),
                in: viewport
            )
        )

        // Null, infinite, and non-finite inputs
        XCTAssertFalse(ImageViewerPhysics.isAnchorRectVisible(.null, in: viewport))
        XCTAssertFalse(ImageViewerPhysics.isAnchorRectVisible(.infinite, in: viewport))
        XCTAssertFalse(
            ImageViewerPhysics.isAnchorRectVisible(
                CGRect(x: CGFloat.nan, y: 10, width: 50, height: 50),
                in: viewport
            )
        )
        XCTAssertFalse(
            ImageViewerPhysics.isAnchorRectVisible(
                CGRect(x: 20, y: 100, width: 50, height: 50),
                in: .zero
            )
        )
    }

    func testDecodedImageMemoryCacheFirstCachedCGImageForURLs() throws {
        let cache = DecodedImageMemoryCache(maxBytes: 16 * 1024 * 1024, maxEntries: 8)
        let highURL = URL(string: "https://lain.bgm.tv/pic/cover/l/demo.jpg")!
        let thumbURL = URL(string: "https://lain.bgm.tv/r/400/pic/cover/l/demo.jpg")!
        let missingURL = URL(string: "https://lain.bgm.tv/pic/cover/l/missing.jpg")!

        func makeSolidCGImage(width: Int, height: Int) throws -> CGImage {
            let colorSpace = CGColorSpaceCreateDeviceRGB()
            let ctx = try XCTUnwrap(
                CGContext(
                    data: nil,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: width * 4,
                    space: colorSpace,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                )
            )
            return try XCTUnwrap(ctx.makeImage())
        }

        let smallThumb = try makeSolidCGImage(width: 40, height: 40)
        let largeThumb = try makeSolidCGImage(width: 120, height: 120)
        let fp = SourceDataFingerprint.compute(Data([1, 2, 3, 4]))

        cache.store(.staticImage(smallThumb), sourceFingerprint: fp, for: thumbURL, maxPixelSize: 200)
        cache.store(.staticImage(largeThumb), sourceFingerprint: fp, for: thumbURL, maxPixelSize: 800)

        XCTAssertNil(cache.firstCachedCGImage(matchingAnyOf: []))
        XCTAssertNil(cache.firstCachedCGImage(matchingAnyOf: [missingURL]))

        // Priority order falls through highURL (uncached) to thumbURL and picks largest stored pixel entry.
        let resolved = try XCTUnwrap(cache.firstCachedCGImage(matchingAnyOf: [highURL, thumbURL]))
        XCTAssertEqual(resolved.width, 120)
        XCTAssertEqual(resolved.height, 120)
    }

    @MainActor
    func testImageViewerSourceRegistryOwnerTokenIsolationAndModifierRenderSmoke() {
        let registry = ImageViewerSourceRegistry()
        let idA = ChogumiTransitionSourceID.imageViewer(surface: "bbcode", section: "post-1", itemID: "gallery:0")
        let idB = ChogumiTransitionSourceID.imageViewer(surface: "bbcode", section: "post-2", itemID: "gallery:0")
        let viewerAToken = UUID()
        let viewerBToken = UUID()

        // Viewer A sets hidden source; unrelated token cannot clear it.
        registry.setHiddenSource(idA, ownerToken: viewerAToken)
        XCTAssertEqual(registry.hiddenSourceID, idA)

        registry.clearHiddenSource(ownerToken: viewerBToken)
        XCTAssertEqual(registry.hiddenSourceID, idA)

        // Viewer B takes ownership (even for the same sourceID); Viewer A's delayed deinit/viewDidDisappear cannot clear Viewer B's flight.
        registry.setHiddenSource(idA, ownerToken: viewerBToken)
        XCTAssertEqual(registry.hiddenSourceID, idA)

        registry.clearHiddenSource(ownerToken: viewerAToken)
        XCTAssertEqual(registry.hiddenSourceID, idA)

        // Viewer B updates to another source and clears with its own token.
        registry.setHiddenSource(idB, ownerToken: viewerBToken)
        XCTAssertEqual(registry.hiddenSourceID, idB)

        registry.clearHiddenSource(ownerToken: viewerBToken)
        XCTAssertNil(registry.hiddenSourceID)

        let probe = VStack {
            Color.clear
                .frame(width: 48, height: 48)
                .chogumiImageViewerSource(
                    id: idA,
                    cornerRadius: 8,
                    isCircular: false,
                    contentMode: .aspectFill(verticalAlignment: .top),
                    hidesSourceDuringFlight: true
                )
            Color.clear
                .frame(width: 48, height: 48)
                .chogumiImageViewerSource(
                    id: idB,
                    cornerRadius: 0,
                    isCircular: false,
                    contentMode: .aspectFit,
                    hidesSourceDuringFlight: false
                )
            Color.clear
                .frame(width: 48, height: 48)
                .chogumiImageViewerSource(id: nil)
        }
        let renderer = ImageRenderer(content: probe.frame(width: 60, height: 180))
        renderer.scale = 1.0
        XCTAssertNotNil(renderer.cgImage)
    }
}
