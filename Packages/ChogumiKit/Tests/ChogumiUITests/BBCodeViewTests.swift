import ChogumiModel
@testable import ChogumiUI
import CoreGraphics
import CoreText
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import XCTest

final class BBCodeViewTests: XCTestCase {

    func testTextBoundariesPreserveWholeGraphemesAtEveryUTF16Offset() {
        let text = "汉e\u{301}👩🏽‍💻𠮷🇯🇵A"
        let boundaries = BBCodeInlineLineBreaker.TextBoundaries(text)
        var start = 0
        for index in text.indices {
            let end = start + String(text[index]).utf16.count
            for offset in start..<end {
                XCTAssertEqual(boundaries.index(at: offset), index)
                XCTAssertEqual(boundaries.lineEnd(offset, after: start), end)
                if start > 0 {
                    XCTAssertEqual(boundaries.lineEnd(offset, after: 0), start)
                }
            }
            start = end
        }
        XCTAssertEqual(boundaries.index(at: start), text.endIndex)
    }

    @MainActor
    func testLongMixedParagraphLineCount() {
        let context = EnvironmentValues().fontResolutionContext
        let text = String(repeating: "中A文Ｂé👩🏽‍💻漢字１２", count: 600)
        let lines = BBCodeInlineLineBreaker.visualLineCount(
            segments: [.text(BBCodeTextRun(text: text, style: BBCodeInlineStyle()))],
            maxWidth: 310, textSize: .standard, fontContext: context, isRenderableSmiley: { _ in false }
        )
        XCTAssertGreaterThan(lines, 100)
    }

    // MARK: - Full AST Node Mapping & All 7 Smiley Families

    func testDocumentBuildMapsEveryBBCodeNodeType() {
        let source = """
        [b]粗[/b][i]斜[/i][u]下[/u][s]删[/s][size=25]大[/size][color=#36c]蓝[/color][color=red]红[/color][mask]剧透[b]加粗[/b][/mask]
        [url=https://example.com/a]外链[/url][subject=42]作品名[/subject][user=sai]Sai[/user][url=javascript:alert(1)]纯字[/url]

        [quote]外层[quote]内层[mask]二号[/mask][/quote][/quote]
        [code][b]raw[/b]\nlet x = 1[/code]
        [list][*]一[*]二[/list]
        [center]居中[/center]
        [indent]缩进[/indent]
        [float=right]右浮[/float]
        [img=400,200]https://example.com/pic.png[/img]
        [url=https://example.com/target][photo]photo/key.jpg[/photo][/url]
        [unknown=foo]保留[/unknown]
        """

        let document = BBCodeRenderDocument.build(from: source)
        XCTAssertEqual(document.maskCount, 2)

        // First paragraph carries inline styles, mask #0, links, and non-http fallback.
        guard case .paragraph(let firstSegments) = document.blocks.first else {
            return XCTFail("Expected leading paragraph block, got \(document.blocks)")
        }

        func textRun(matching text: String) -> BBCodeTextRun? {
            for segment in firstSegments {
                if case .text(let run) = segment, run.text.contains(text) {
                    return run
                }
            }
            return nil
        }

        XCTAssertEqual(textRun(matching: "粗")?.style.isBold, true)
        XCTAssertEqual(textRun(matching: "斜")?.style.isItalic, true)
        XCTAssertEqual(textRun(matching: "下")?.style.isUnderline, true)
        XCTAssertEqual(textRun(matching: "删")?.style.isStrikethrough, true)
        XCTAssertEqual(textRun(matching: "大")?.style.sizeScale ?? 0, 25.0 / 16.0, accuracy: 1e-6)
        XCTAssertEqual(
            textRun(matching: "蓝")?.style.color,
            .rgb(red: 51.0 / 255.0, green: 102.0 / 255.0, blue: 204.0 / 255.0)
        )
        XCTAssertEqual(textRun(matching: "红")?.style.color, .named(.red))
        XCTAssertEqual(
            textRun(matching: "外链")?.style.link,
            .url(URL(string: "https://example.com/a")!)
        )
        XCTAssertEqual(textRun(matching: "作品名")?.style.link, .route(.subject(id: 42)))
        XCTAssertEqual(textRun(matching: "Sai")?.style.link, .route(.user(userKey: "sai")))
        XCTAssertNil(textRun(matching: "纯字")?.style.link)

        let mask0 = firstSegments.compactMap { segment -> BBCodeMaskRun? in
            if case .mask(let run) = segment { return run }
            return nil
        }.first
        XCTAssertEqual(mask0?.maskIndex, 0)
        XCTAssertEqual(mask0?.items.count, 2)

        // Nested quote with mask #1.
        let quoteBlock = document.blocks.compactMap { block -> [BBCodeRenderBlock]? in
            if case .quote(let children) = block { return children }
            return nil
        }.first
        XCTAssertNotNil(quoteBlock)
        let innerQuote = quoteBlock?.compactMap { block -> [BBCodeRenderBlock]? in
            if case .quote(let children) = block { return children }
            return nil
        }.first
        XCTAssertNotNil(innerQuote)
        if case .paragraph(let innerSegments) = innerQuote?.first {
            let mask1 = innerSegments.compactMap { segment -> BBCodeMaskRun? in
                if case .mask(let run) = segment { return run }
                return nil
            }.first
            XCTAssertEqual(mask1?.maskIndex, 1)
        } else {
            XCTFail("Expected nested quote paragraph with mask #1")
        }

        // Code block keeps literal markup unparsed.
        XCTAssertTrue(document.blocks.contains(.codeBlock("[b]raw[/b]\nlet x = 1")))

        // List block carries both items.
        let listItems = document.blocks.compactMap { block -> [[BBCodeRenderBlock]]? in
            if case .list(let items) = block { return items }
            return nil
        }.first
        XCTAssertEqual(listItems?.count, 2)

        // Section blocks preserve aligned, indent, and floating layouts.
        XCTAssertTrue(document.blocks.contains { block in
            if case .section(.aligned(.center), _) = block { return true }
            return false
        })
        XCTAssertTrue(document.blocks.contains { block in
            if case .section(.indent, _) = block { return true }
            return false
        })
        XCTAssertTrue(document.blocks.contains { block in
            if case .section(.floating(.end), _) = block { return true }
            return false
        })

        // Images (both [img] with dimensions and linked [photo]).
        let images = document.blocks.compactMap { block -> BBCodeImageItem? in
            if case .image(let item) = block { return item }
            return nil
        }
        XCTAssertEqual(images.count, 2)
        XCTAssertEqual(images[0].rawSource, "https://example.com/pic.png")
        XCTAssertEqual(images[0].declaredWidth, 400)
        XCTAssertEqual(images[0].declaredHeight, 200)
        XCTAssertNil(images[0].linkURL)
        XCTAssertEqual(images[1].rawSource, "photo/key.jpg")
        XCTAssertEqual(images[1].linkURL, URL(string: "https://example.com/target")!)

        // Unknown tags preserve literal brackets and inner text.
        let lastParagraphText = document.blocks.compactMap { block -> String? in
            guard case .paragraph(let segs) = block else { return nil }
            return segs.compactMap {
                if case .text(let run) = $0 { return run.text }
                return nil
            }.joined()
        }.joined()
        XCTAssertTrue(lastParagraphText.contains("[unknown=foo]保留[/unknown]"))
    }

    func testAllSevenSmileyFamiliesMapWithAccurateScaleAndWidthRatio() {
        let samples: [(SmileyCatalog.Family, String, SmileyCatalog.Scale)] = [
            (.tv, "bgm38", .small),
            (.tvVS, "bgm200", .small),
            (.tv500, "bgm500", .small),
            (.classic, "bgm01", .small),
            (.musume, "musume_06", .large),
            (.blake, "blake_06", .large),
            (.kaomoji, "TAT", .small),
        ]
        XCTAssertEqual(Set(samples.map(\.0)), Set(SmileyCatalog.Family.allCases))

        let source = samples.map { "(\($0.1))" }.joined(separator: " ")
        let document = BBCodeRenderDocument.build(from: source)
        guard case .paragraph(let segments) = document.blocks.first else {
            return XCTFail("Expected paragraph with smileys")
        }

        let smileys = segments.compactMap { segment -> BBCodeSmileyRun? in
            if case .smiley(let run) = segment { return run }
            return nil
        }
        XCTAssertEqual(smileys.count, 7)

        for (index, expected) in samples.enumerated() {
            let run = smileys[index]
            XCTAssertEqual(run.family, expected.0)
            XCTAssertEqual(run.normalizedCode, expected.1)
            XCTAssertEqual(run.scale, expected.2)
            XCTAssertEqual(run.fallbackText, "(\(expected.1))")
        }

        // Kaomoji (TAT) is wider than 1:1 square; musume/blake get large scale.
        XCTAssertGreaterThan(smileys[6].widthRatio, 1.4)
        let smallSize = BBCodeSmileyMetrics.size(for: .small, widthRatio: 1.0, baseFontSize: 17)
        let largeSize = BBCodeSmileyMetrics.size(for: .large, widthRatio: 1.0, baseFontSize: 17)
        XCTAssertGreaterThan(largeSize.height, smallSize.height * 1.8)
    }

    // MARK: - Deterministic Digest & BBCodeMaskRevealStore

    @MainActor
    func testFallbackDigestIsDeterministicAndMaskStoreIsolatesKeys() {
        let source = "正文 [mask]一[/mask] 与 [mask]二[/mask]"
        let digestA = BBCodeContentDigest.sha256Hex(of: source)
        let digestB = BBCodeContentDigest.sha256Hex(of: source)
        let otherDigest = BBCodeContentDigest.sha256Hex(of: source + "!")

        XCTAssertEqual(digestA.count, 64)
        XCTAssertEqual(digestA, digestB)
        XCTAssertNotEqual(digestA, otherDigest)
        XCTAssertEqual(
            BBCodeMaskRevealStore.resolvedContentKey(explicitKey: nil, source: source),
            digestA
        )
        XCTAssertEqual(
            BBCodeMaskRevealStore.resolvedContentKey(explicitKey: "   ", source: source),
            digestA
        )
        XCTAssertEqual(
            BBCodeMaskRevealStore.resolvedContentKey(explicitKey: "post:1024", source: source),
            "post:1024"
        )

        // Independent store instances compute the exact same fallback key.
        let store1 = BBCodeMaskRevealStore(maxEntries: 2)
        let store2 = BBCodeMaskRevealStore(maxEntries: 2)
        let fallbackKey1 = BBCodeMaskRevealStore.resolvedContentKey(explicitKey: nil, source: source)
        let fallbackKey2 = BBCodeMaskRevealStore.resolvedContentKey(explicitKey: nil, source: source)
        XCTAssertEqual(fallbackKey1, fallbackKey2)

        XCTAssertFalse(store1.isRevealed(contentKey: fallbackKey1, maskIndex: 0))
        XCTAssertTrue(store1.toggle(contentKey: fallbackKey1, maskIndex: 0))
        XCTAssertTrue(store1.isRevealed(contentKey: fallbackKey1, maskIndex: 0))
        XCTAssertFalse(store1.isRevealed(contentKey: fallbackKey1, maskIndex: 1))
        XCTAssertFalse(store2.isRevealed(contentKey: fallbackKey2, maskIndex: 0))

        // Different contentKeys remain isolated.
        store1.setRevealed(true, contentKey: "post:2", maskIndex: 0)
        XCTAssertEqual(store1.revealedIndices(for: fallbackKey1), [0])
        XCTAssertEqual(store1.revealedIndices(for: "post:2"), [0])

        // Toggle back off cleans up state cleanly.
        XCTAssertFalse(store1.toggle(contentKey: fallbackKey1, maskIndex: 0))
        XCTAssertFalse(store1.isRevealed(contentKey: fallbackKey1, maskIndex: 0))

        // Bounded eviction drops oldest key when maxEntries is exceeded.
        store1.setRevealed(true, contentKey: "k1", maskIndex: 0)
        store1.setRevealed(true, contentKey: "k2", maskIndex: 0)
        store1.setRevealed(true, contentKey: "k3", maskIndex: 0)
        XCTAssertFalse(store1.isRevealed(contentKey: "k1", maskIndex: 0))
        XCTAssertTrue(store1.isRevealed(contentKey: "k2", maskIndex: 0))
        XCTAssertTrue(store1.isRevealed(contentKey: "k3", maskIndex: 0))

        store1.clear(contentKey: "k2")
        XCTAssertFalse(store1.isRevealed(contentKey: "k2", maskIndex: 0))
        store1.clearAll()
        XCTAssertFalse(store1.isRevealed(contentKey: "k3", maskIndex: 0))
    }

    // MARK: - BBCodeImageAspectRatioCache Clamp & LRU Eviction

    func testImageAspectRatioCacheClampsAndEvictsLRU() {
        let cache = BBCodeImageAspectRatioCache(capacity: 2)

        // Clamping extremes to 0.25...4.0 and rejecting invalid values.
        XCTAssertNil(BBCodeImageAspectRatioCache.clampedAspectRatio(width: 0, height: 100))
        XCTAssertNil(BBCodeImageAspectRatioCache.clampedAspectRatio(width: 100, height: -5))
        XCTAssertNil(BBCodeImageAspectRatioCache.clampedAspectRatio(width: .nan, height: 100))
        XCTAssertEqual(
            BBCodeImageAspectRatioCache.clampedAspectRatio(width: 100, height: 2000),
            BBCodeImageAspectRatioCache.minAspectRatio
        )
        XCTAssertEqual(
            BBCodeImageAspectRatioCache.clampedAspectRatio(width: 4000, height: 100),
            BBCodeImageAspectRatioCache.maxAspectRatio
        )

        let tall = cache.record(size: CGSize(width: 50, height: 1000), forKey: "img1")
        XCTAssertEqual(tall, 0.25)
        let wide = cache.record(size: CGSize(width: 2000, height: 100), forKey: "img2")
        XCTAssertEqual(wide, 4.0)
        XCTAssertEqual(cache.count, 2)

        // Touch img1 so img2 becomes the least recently used entry.
        XCTAssertEqual(cache.aspectRatio(forKey: "img1"), 0.25)
        _ = cache.record(size: CGSize(width: 400, height: 200), forKey: "img3")

        XCTAssertEqual(cache.count, 2)
        XCTAssertEqual(cache.aspectRatio(forKey: "img1"), 0.25)
        XCTAssertNil(cache.aspectRatio(forKey: "img2"))
        XCTAssertEqual(cache.aspectRatio(forKey: "img3"), 2.0)

        // Resolved aspect ratio prefers cached > declared > default 16:9.
        XCTAssertEqual(
            cache.resolvedAspectRatio(forKey: "img3", declaredWidth: 100, declaredHeight: 100),
            2.0
        )
        XCTAssertEqual(
            cache.resolvedAspectRatio(forKey: "uncached", declaredWidth: 300, declaredHeight: 200),
            1.5
        )
        XCTAssertEqual(
            cache.resolvedAspectRatio(forKey: "uncached", declaredWidth: nil, declaredHeight: nil),
            BBCodeImageAspectRatioCache.defaultAspectRatio
        )

        cache.clear()
        XCTAssertEqual(cache.count, 0)
    }

    // MARK: - Clamped [size], Color Parsing & Link Encoding

    func testClampedSizeScaleColorParsingAndLinkActionRoundTrip() {
        XCTAssertEqual(BBCodeSizeScale.clampedScale(for: nil), 1.0)
        XCTAssertEqual(BBCodeSizeScale.clampedScale(for: 0), 1.0)
        XCTAssertEqual(BBCodeSizeScale.clampedScale(for: -12), 1.0)
        XCTAssertEqual(BBCodeSizeScale.clampedScale(for: .nan), 1.0)
        XCTAssertEqual(BBCodeSizeScale.clampedScale(for: 2), BBCodeSizeScale.minScale)
        XCTAssertEqual(BBCodeSizeScale.clampedScale(for: 16), 1.0)
        XCTAssertEqual(BBCodeSizeScale.clampedScale(for: 200), BBCodeSizeScale.maxScale)

        XCTAssertEqual(BBCodeColorValue.parse("  GREY "), .named(.gray))
        XCTAssertEqual(BBCodeColorValue.parse("#fff"), .rgb(red: 1, green: 1, blue: 1))
        XCTAssertEqual(BBCodeColorValue.parse("#00ff80"), .rgb(red: 0, green: 1, blue: 128.0 / 255.0))
        XCTAssertNil(BBCodeColorValue.parse("not-a-color"))
        XCTAssertNil(BBCodeColorValue.parse("#12345"))

        let maskURL = BBCodeLinkAction.maskToggleURL(maskIndex: 7)!
        XCTAssertEqual(BBCodeLinkAction.decode(maskURL), .toggleMask(7))

        let subjectURL = BBCodeLinkAction.url(for: .route(.subject(id: 321)))!
        XCTAssertEqual(BBCodeLinkAction.decode(subjectURL), .route(.subject(id: 321)))

        let userURL = BBCodeLinkAction.url(for: .route(.user(userKey: "alice/bob?1=2")))!
        XCTAssertEqual(BBCodeLinkAction.decode(userURL), .route(.user(userKey: "alice/bob?1=2")))

        let externalURL = URL(string: "https://example.com/topic/99")!
        XCTAssertEqual(BBCodeLinkAction.decode(externalURL), .externalURL(externalURL))
        XCTAssertNil(BBCodeLinkAction.decode(URL(string: "javascript:void(0)")!))
    }

    // MARK: - Malformed & Empty Input Resilience

    func testMalformedAndEmptyInputsNeverCrashOrDropContent() {
        let emptyDoc = BBCodeRenderDocument.build(from: "")
        XCTAssertTrue(emptyDoc.blocks.isEmpty)
        XCTAssertEqual(emptyDoc.maskCount, 0)

        let whitespaceDoc = BBCodeRenderDocument.build(from: "   \n\n\t  ")
        XCTAssertTrue(whitespaceDoc.blocks.isEmpty)

        // Unclosed tags, empty media tags, invalid size/color, and block inside inline wrapper.
        let malformed = "[b]未闭合[color=???][size=9999]文字[img]   [/img][url=][/url][user=][/user](bgm999)"
        let doc = BBCodeRenderDocument.build(from: malformed)
        XCTAssertFalse(doc.blocks.isEmpty)

        guard case .paragraph(let segments) = doc.blocks.first else {
            return XCTFail("Expected resilient paragraph for malformed BBCode")
        }
        let plain = segments.map { segment -> String in
            switch segment {
            case .text(let run): run.text
            case .smiley(let run): run.fallbackText
            case .mask: ""
            }
        }.joined()
        XCTAssertTrue(plain.contains("未闭合"))
        XCTAssertTrue(plain.contains("文字"))
        XCTAssertTrue(plain.contains("(bgm999)"))

        // Block element nested inside [b] is hoisted without losing image or bold styling.
        let hoisted = BBCodeRenderDocument.build(from: "[b]前[img]https://example.com/1.png[/img]后[/b]")
        XCTAssertEqual(hoisted.blocks.count, 3)
        if case .image(let item) = hoisted.blocks[1] {
            XCTAssertEqual(item.rawSource, "https://example.com/1.png")
        } else {
            XCTFail("Expected hoisted image between bold paragraphs")
        }
    }

    // MARK: - SwiftUI Smoke Initialization & Environment Values

    @MainActor
    func testBBCodeViewInitializersAndEnvironmentKeysCompileCleanly() {
        var env = EnvironmentValues()
        XCTAssertNil(env.chogumiBBCodeMaskStore)
        XCTAssertNil(env.chogumiBBCodeImageAspectCache)

        let maskStore = BBCodeMaskRevealStore()
        let aspectCache = BBCodeImageAspectRatioCache()
        env.chogumiBBCodeMaskStore = maskStore
        env.chogumiBBCodeImageAspectCache = aspectCache
        XCTAssertTrue(env.chogumiBBCodeMaskStore === maskStore)
        XCTAssertTrue(env.chogumiBBCodeImageAspectCache === aspectCache)

        _ = BBCodeView(
            source: "测试 [b]粗体[/b] [mask]剧透[/mask] (bgm38) [subject=1]作品[/subject]",
            contentKey: "smoke:1",
            textSize: .standard,
            maskStore: maskStore,
            imageAspectCache: aspectCache,
            onRoute: { _ in },
            onResolveURLRoute: { _ in nil },
            onOpenExternalURL: { _ in },
            onImageTap: { _ in }
        )

        let ast = BBCodeParser.parse("[quote]引用[/quote][code]let a = 1[/code][img]photo.png[/img]")
        _ = BBCodeView(ast: ast, textSize: .large, revealSpoilers: true)
            .environment(\.chogumiBBCodeMaskStore, maskStore)
            .environment(\.chogumiBBCodeImageAspectCache, aspectCache)
    }

    @MainActor
    func testASTInitializerFallbackContentKeyPreservesMaskStructure() {
        let astA = BBCodeParser.parse("[mask]A[/mask]B")
        let astB = BBCodeParser.parse("A[mask]B[/mask]")
        let viewA = BBCodeView(ast: astA)
        let viewB = BBCodeView(ast: astB)
        let viewARepeat = BBCodeView(ast: BBCodeParser.parse("[mask]A[/mask]B"))

        XCTAssertEqual(viewA.contentKey, viewARepeat.contentKey)
        XCTAssertNotEqual(
            viewA.contentKey,
            viewB.contentKey,
            "AST fallback contentKey must distinguish [mask]A[/mask]B from A[mask]B[/mask]"
        )
    }

    @MainActor
    func testSmileyParagraphWrapsTextBesideSmileyAcrossVisualLines() {
        func flattenSegments(_ segments: [BBCodeInlineSegment]) -> String {
            segments.map { seg -> String in
                switch seg {
                case .text(let run): return run.text
                case .smiley(let run): return run.fallbackText
                case .mask(let mask):
                    return mask.items.map { item -> String in
                        switch item {
                        case .text(let run): return run.text
                        case .smiley(let run): return run.fallbackText
                        }
                    }.joined()
                }
            }.joined()
        }

        func flattenText(from blocks: [BBCodeInlineLineBreaker.LayoutBlock]) -> String {
            blocks.map { block -> String in
                switch block {
                case .blankLine:
                    return "\n"
                case .pureText(let segs, _):
                    return flattenSegments(segs)
                case .smileyLine(let tokens):
                    return tokens.map { token -> String in
                        switch token {
                        case .smiley(let run, _):
                            return run.fallbackText
                        case .inlineSegments(let segs):
                            return flattenSegments(segs)
                        }
                    }.joined()
                }
            }.joined()
        }

        let fontContext = EnvironmentValues().fontResolutionContext

        // 1. Smiley followed by a long sentence must fill remaining width beside the smiley and coalesce trailing pure text.
        let leadingSource = "(bgm38) 这是一段非常非常长的中文句子用来验证表情之后紧跟长文本时能继续排满当前行再自然折到下一行。"
        let leadingSmileyDoc = BBCodeRenderDocument.build(from: leadingSource)
        guard case .paragraph(let leadingSegments) = leadingSmileyDoc.blocks.first else {
            return XCTFail("Expected paragraph block")
        }
        let leadingBlocks = BBCodeInlineLineBreaker.layoutBlocks(
            segments: leadingSegments,
            maxWidth: 180,
            textSize: .standard,
            fontContext: fontContext,
            isRenderableSmiley: { $0.normalizedCode != nil }
        )
        XCTAssertEqual(leadingBlocks.count, 2, "Smiley line plus coalesced pure-text tail should yield 2 layout blocks")
        if case .smileyLine(let firstTokens) = leadingBlocks.first {
            XCTAssertGreaterThanOrEqual(firstTokens.count, 2, "First line must contain both the smiley and trailing text fragment")
        } else {
            XCTFail("Expected leading .smileyLine block, got \(leadingBlocks)")
        }
        if case .pureText = leadingBlocks.last {
        } else {
            XCTFail("Expected trailing coalesced .pureText block, got \(leadingBlocks)")
        }
        XCTAssertEqual(flattenText(from: leadingBlocks), leadingSource)

        // 2. Multiline prefix followed by a trailing smiley must coalesce prefix text and keep the smiley on the last line beside the prefix tail.
        let trailingSource = "这是一段足够折成多行的前置中文正文内容用来验证结尾表情不会单独被推到新行而是跟在末尾文字后面(bgm38)"
        let trailingSmileyDoc = BBCodeRenderDocument.build(from: trailingSource)
        guard case .paragraph(let trailingSegments) = trailingSmileyDoc.blocks.first else {
            return XCTFail("Expected paragraph block")
        }
        let trailingBlocks = BBCodeInlineLineBreaker.layoutBlocks(
            segments: trailingSegments,
            maxWidth: 180,
            textSize: .standard,
            fontContext: fontContext,
            isRenderableSmiley: { $0.normalizedCode != nil }
        )
        XCTAssertEqual(trailingBlocks.count, 2, "Multiline pure-text prefix before trailing smiley should coalesce before smiley line")
        if case .smileyLine(let lastTokens) = trailingBlocks.last {
            XCTAssertGreaterThanOrEqual(lastTokens.count, 2, "Last line must contain both prefix tail and trailing smiley")
        } else {
            XCTFail("Expected trailing .smileyLine block, got \(trailingBlocks)")
        }
        XCTAssertEqual(flattenText(from: trailingBlocks), trailingSource)

        // 3. Emoji surrogate pairs & hidden [mask] containing a smiley wrap without dropping or corrupting characters.
        let maskedEmojiSource = "前缀😀🎉[mask]这是一段被遮罩且含表情的长剧透(bgm38)后续依然被遮罩的文字内容[/mask]尾巴🚀"
        let maskedDoc = BBCodeRenderDocument.build(from: maskedEmojiSource)
        guard case .paragraph(let maskedSegments) = maskedDoc.blocks.first else {
            return XCTFail("Expected masked paragraph block")
        }
        let maskedBlocks = BBCodeInlineLineBreaker.layoutBlocks(
            segments: maskedSegments,
            maxWidth: 160,
            textSize: .standard,
            fontContext: fontContext,
            isRenderableSmiley: { $0.normalizedCode != nil }
        )
        XCTAssertGreaterThanOrEqual(maskedBlocks.count, 2)
        XCTAssertEqual(
            flattenText(from: maskedBlocks),
            "前缀😀🎉这是一段被遮罩且含表情的长剧透(bgm38)后续依然被遮罩的文字内容尾巴🚀"
        )
    }

    @MainActor
    func testHiddenMaskPreservesExactTextAndLineWrappingGeometry() {
        func flattenSegments(_ segments: [BBCodeInlineSegment]) -> String {
            segments.map { seg -> String in
                switch seg {
                case .text(let run): return run.text
                case .smiley(let run): return run.fallbackText
                case .mask(let mask):
                    return mask.items.map { item -> String in
                        switch item {
                        case .text(let run): return run.text
                        case .smiley(let run): return run.fallbackText
                        }
                    }.joined()
                }
            }.joined()
        }

        func blockStrings(_ blocks: [BBCodeInlineLineBreaker.LayoutBlock]) -> [String] {
            blocks.map { block in
                switch block {
                case .blankLine:
                    return "blank"
                case .pureText(let segs, _):
                    return "pure:\(flattenSegments(segs))"
                case .smileyLine(let tokens):
                    let content = tokens.map { token -> String in
                        switch token {
                        case .smiley(let run, _):
                            return run.fallbackText
                        case .inlineSegments(let segs):
                            return flattenSegments(segs)
                        }
                    }.joined()
                    return "smiley:\(content)"
                }
            }
        }

        let fontContext = EnvironmentValues().fontResolutionContext
        let standardPointSize = BBCodeTypography.resolvedBasePointSize(for: .standard, in: fontContext)

        // 1. Narrow proportional Latin & wide Latin inside [mask] must produce the exact same line breaks as unmasked text.
        for sample in [
            ("iiiiiiiiiiiiiiiiiiiiiiiiiiii", "tail"),
            ("WWWWWWWWWWWW", "end"),
            ("😀🎉😀🎉😀🎉", "after"),
        ] {
            let maskedDoc = BBCodeRenderDocument.build(from: "[mask]\(sample.0)[/mask] \(sample.1) (bgm38)")
            let plainDoc = BBCodeRenderDocument.build(from: "\(sample.0) \(sample.1) (bgm38)")
            guard case .paragraph(let maskedSegments) = maskedDoc.blocks.first,
                  case .paragraph(let plainSegments) = plainDoc.blocks.first else {
                return XCTFail("Expected paragraph blocks")
            }

            let maskedBlocks = BBCodeInlineLineBreaker.layoutBlocks(
                segments: maskedSegments,
                maxWidth: 150,
                textSize: .standard,
                fontContext: fontContext,
                isRenderableSmiley: { $0.normalizedCode != nil }
            )
            let plainBlocks = BBCodeInlineLineBreaker.layoutBlocks(
                segments: plainSegments,
                maxWidth: 150,
                textSize: .standard,
                fontContext: fontContext,
                isRenderableSmiley: { $0.normalizedCode != nil }
            )
            XCTAssertEqual(
                blockStrings(maskedBlocks),
                blockStrings(plainBlocks),
                "Masked and unmasked text geometry must match identically for \(sample.0)"
            )

            // 2. Hidden styled text chunks must keep original glyphs intact (zero en/ideographic space substitution)
            //    and tag them as .hiddenMask for TextRenderer concealment while keeping accessibleText masked.
            let hiddenBuilt = BBCodeParagraphView.buildStyledText(
                from: maskedSegments,
                revealedIndices: [],
                revealSpoilers: false,
                textSize: .standard,
                basePointSize: standardPointSize
            )
            XCTAssertTrue(hiddenBuilt.hasHiddenMask)
            XCTAssertTrue(hiddenBuilt.accessibleText.contains("剧透内容"))
            XCTAssertFalse(hiddenBuilt.accessibleText.contains(sample.0))

            let hiddenText = hiddenBuilt.chunks.compactMap { chunk -> String? in
                if case .hiddenMask(_, let attr) = chunk {
                    return String(attr.characters)
                }
                return nil
            }.joined()
            XCTAssertEqual(
                hiddenText,
                sample.0,
                "Hidden mask chunk must retain exact original characters so glyph advances never shift on reveal"
            )
            XCTAssertFalse(hiddenText.contains("\u{2002}"))
            XCTAssertFalse(hiddenText.contains("\u{3000}"))

            let revealedBuilt = BBCodeParagraphView.buildStyledText(
                from: maskedSegments,
                revealedIndices: [0],
                revealSpoilers: false,
                textSize: .standard,
                basePointSize: standardPointSize
            )
            XCTAssertFalse(revealedBuilt.hasHiddenMask)
            let revealedText = revealedBuilt.chunks.compactMap { chunk -> String? in
                if case .visible(let attr) = chunk {
                    return String(attr.characters)
                }
                return nil
            }.joined()
            XCTAssertTrue(revealedText.contains(sample.0))
        }
    }

    @MainActor
    func testLargeTextMeasurementMatchesRenderedDynamicTextStyleFont() {
        let styles: [(ReadingTextSize, Font.TextStyle)] = [
            (.small, .subheadline),
            (.standard, .body),
            (.large, .title3),
        ]

        for dynamicSize in [DynamicTypeSize.medium, .large, .xxxLarge, .accessibility2] {
            var env = EnvironmentValues()
            env.dynamicTypeSize = dynamicSize
            let context = env.fontResolutionContext

            for (readingSize, expectedTextStyle) in styles {
                let expectedBase = Font.system(expectedTextStyle, design: .default).resolve(in: context)
                let resolvedSize = BBCodeTypography.resolvedBasePointSize(for: readingSize, in: context)
                XCTAssertEqual(resolvedSize, expectedBase.pointSize, accuracy: 0.001)

                let plainCT = BBCodeTypography.measurementCTFont(
                    for: BBCodeInlineStyle(),
                    textSize: readingSize,
                    in: context
                )
                XCTAssertEqual(CTFontGetSize(plainCT), expectedBase.pointSize, accuracy: 0.001)

                let boldStyle = BBCodeInlineStyle(isBold: true, isItalic: true)
                let expectedBold = Font.system(expectedTextStyle, design: .default, weight: .semibold)
                    .italic()
                    .resolve(in: context)
                let boldCT = BBCodeTypography.measurementCTFont(
                    for: boldStyle,
                    textSize: readingSize,
                    in: context
                )
                XCTAssertEqual(CTFontGetSize(boldCT), expectedBold.pointSize, accuracy: 0.001)
                XCTAssertEqual(
                    CTFontGetSymbolicTraits(boldCT),
                    CTFontGetSymbolicTraits(expectedBold.ctFont)
                )
            }
        }

        // 端到端折行验证：同一段含表情正文在 `.standard`（.body）与 `.large`（.title3）渲染宽度之间取容器宽，
        // `.standard` 应单行放下，`.large` 必须按 `.title3` 实际度量折成两行，不出现漏折溢出。
        let context = EnvironmentValues().fontResolutionContext
        let sampleText = "大号字体折行测量校验文本"
        let doc = BBCodeRenderDocument.build(from: "\(sampleText)(bgm38)")
        guard case .paragraph(let segments) = doc.blocks.first else {
            return XCTFail("Expected paragraph block")
        }

        func singleLineWidth(textSize: ReadingTextSize) -> CGFloat {
            let font = BBCodeTypography.measurementCTFont(
                for: BBCodeInlineStyle(),
                textSize: textSize,
                in: context
            )
            let attr = NSAttributedString(
                string: sampleText,
                attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font]
            )
            let textWidth = CGFloat(CTLineGetTypographicBounds(CTLineCreateWithAttributedString(attr), nil, nil, nil))
            let basePointSize = BBCodeTypography.resolvedBasePointSize(for: textSize, in: context)
            let smileyBox = BBCodeSmileyMetrics.size(for: .small, widthRatio: 1.0, baseFontSize: basePointSize)
            return textWidth + smileyBox.width + 3.0
        }

        let standardWidth = singleLineWidth(textSize: .standard)
        let largeWidth = singleLineWidth(textSize: .large)
        XCTAssertGreaterThan(largeWidth, standardWidth + 4.0)

        let betweenWidth = (standardWidth + largeWidth) * 0.5
        let standardBlocks = BBCodeInlineLineBreaker.layoutBlocks(
            segments: segments,
            maxWidth: betweenWidth,
            textSize: .standard,
            fontContext: context,
            isRenderableSmiley: { $0.normalizedCode != nil }
        )
        let largeBlocks = BBCodeInlineLineBreaker.layoutBlocks(
            segments: segments,
            maxWidth: betweenWidth,
            textSize: .large,
            fontContext: context,
            isRenderableSmiley: { $0.normalizedCode != nil }
        )
        XCTAssertEqual(standardBlocks.count, 1)
        XCTAssertGreaterThanOrEqual(largeBlocks.count, 2)
    }

    @MainActor
    func testSmileyParagraphPreservesExplicitBlankLines() {
        let context = EnvironmentValues().fontResolutionContext

        // 1. 剧透块内的显式空行与表情同行时必须保留空行（A / 空行 / B(bgm38)）。
        let maskedDoc = BBCodeRenderDocument.build(from: "[mask]A\n\nB[/mask](bgm38)")
        guard case .paragraph(let maskedSegments) = maskedDoc.blocks.first else {
            return XCTFail("Expected paragraph block")
        }
        let maskedBlocks = BBCodeInlineLineBreaker.layoutBlocks(
            segments: maskedSegments,
            maxWidth: 240,
            textSize: .standard,
            fontContext: context,
            isRenderableSmiley: { $0.normalizedCode != nil }
        )
        XCTAssertEqual(
            maskedBlocks.count,
            3,
            "Explicit blank line inside [mask]A\\n\\nB[/mask](bgm38) must be preserved"
        )
        XCTAssertTrue(maskedBlocks.indices.contains(1) && maskedBlocks[1] == .blankLine)

        // 2. 跨样式 run 的连续换行（[b]A\n[/b]\nB(bgm38)）及无界宽度路径同样保留空行。
        let crossRunDoc = BBCodeRenderDocument.build(from: "[b]A\n[/b]\nB(bgm38)")
        guard case .paragraph(let crossRunSegments) = crossRunDoc.blocks.first else {
            return XCTFail("Expected paragraph block")
        }
        let crossRunBounded = BBCodeInlineLineBreaker.layoutBlocks(
            segments: crossRunSegments,
            maxWidth: 240,
            textSize: .standard,
            fontContext: context,
            isRenderableSmiley: { $0.normalizedCode != nil }
        )
        XCTAssertEqual(crossRunBounded.count, 3)
        XCTAssertTrue(crossRunBounded.indices.contains(1) && crossRunBounded[1] == .blankLine)

        let crossRunUnbounded = BBCodeInlineLineBreaker.layoutBlocks(
            segments: crossRunSegments,
            maxWidth: .infinity,
            textSize: .standard,
            fontContext: context,
            isRenderableSmiley: { $0.normalizedCode != nil }
        )
        XCTAssertEqual(crossRunUnbounded.count, 3)
        XCTAssertTrue(crossRunUnbounded.indices.contains(1) && crossRunUnbounded[1] == .blankLine)
    }

    @MainActor
    func testTopLevelNewlineRunsPreserveEveryExplicitLineBreak() {
        let context = EnvironmentValues().fontResolutionContext
        let source = "第一段\n\n\n第二段"
        let document = BBCodeRenderDocument.build(from: source)

        guard document.blocks.count == 1,
              case .paragraph(let segments) = document.blocks.first else {
            return XCTFail("Expected one paragraph retaining the explicit newline run, got \(document.blocks)")
        }
        let renderedText = segments.compactMap { segment -> String? in
            if case .text(let run) = segment { return run.text }
            return nil
        }.joined()
        XCTAssertEqual(renderedText, source)

        let visualLineCount = BBCodeInlineLineBreaker.visualLineCount(
            segments: segments,
            maxWidth: .infinity,
            textSize: .standard,
            fontContext: context,
            isRenderableSmiley: { $0.normalizedCode != nil }
        )
        XCTAssertEqual(visualLineCount, 4, "Three explicit newlines must produce two blank rows")

        let crlfDocument = BBCodeRenderDocument.build(from: "第一段\r\n\r\n第二段")
        guard case .paragraph(let crlfSegments) = crlfDocument.blocks.first else {
            return XCTFail("Expected CRLF source to remain a paragraph")
        }
        let normalizedCRLF = crlfSegments.compactMap { segment -> String? in
            if case .text(let run) = segment { return run.text }
            return nil
        }.joined()
        XCTAssertEqual(normalizedCRLF, "第一段\n\n第二段")
    }

    // MARK: - Whole-Line & Single-Intact-Image Collapse Projection

    @MainActor
    func testCollapseProjectorKeepsShortTextAndSingleImageIntactWithoutTruncation() {
        let context = EnvironmentValues().fontResolutionContext

        // 1. 短文本（<= 6 行）不触发折叠。
        let shortDoc = BBCodeRenderDocument.build(from: "第一行\n第二行\n第三行")
        let shortProjection = BBCodeCollapseProjector.project(
            document: shortDoc,
            policy: .commentFloor,
            maxWidth: 320,
            textSize: .standard,
            readingRole: .comment,
            fontContext: context
        )
        XCTAssertFalse(shortProjection.summary.isTruncated)
        XCTAssertEqual(shortProjection.summary.visibleImageCount, 0)
        XCTAssertEqual(shortProjection.summary.hiddenImageCount, 0)
        if case .paragraph(_, let maxLines) = shortProjection.blocks.first {
            XCTAssertNil(maxLines)
        } else {
            XCTFail("Expected uncollapsed paragraph block")
        }

        // 2. 单图加 2 行说明：总预算 3 + 2 <= 6，完整展示首图且不显示多余展开按钮。
        let singleImageDoc = BBCodeRenderDocument.build(
            from: "图前说明\n[img]https://example.com/only.png[/img]\n图后一句话"
        )
        let singleImageProjection = BBCodeCollapseProjector.project(
            document: singleImageDoc,
            policy: .commentFloor,
            maxWidth: 320,
            textSize: .standard,
            readingRole: .comment,
            fontContext: context
        )
        XCTAssertFalse(singleImageProjection.summary.isTruncated)
        XCTAssertEqual(singleImageProjection.summary.visibleImageCount, 1)
        XCTAssertEqual(singleImageProjection.summary.hiddenImageCount, 0)
        XCTAssertEqual(singleImageProjection.blocks.count, 3)
    }

    @MainActor
    func testCollapseProjectorTruncatesLongTextOnWholeVisualLineBoundaries() {
        let context = EnvironmentValues().fontResolutionContext

        // 1. 单段长文超过 6 视觉行：按整行施加 maxLines = 6，绝不按固定像素裁切半行。
        let longSentence = String(repeating: "这是一段用来验证整行折叠边界的长评论正文内容，", count: 14)
        let longDoc = BBCodeRenderDocument.build(from: longSentence)
        let longProjection = BBCodeCollapseProjector.project(
            document: longDoc,
            policy: .commentFloor,
            maxWidth: 300,
            textSize: .standard,
            readingRole: .comment,
            fontContext: context
        )
        XCTAssertTrue(longProjection.summary.isTruncated)
        XCTAssertEqual(longProjection.summary.hiddenImageCount, 0)
        XCTAssertEqual(longProjection.blocks.count, 1)
        if case .paragraph(_, let maxLines) = longProjection.blocks[0] {
            XCTAssertEqual(maxLines, CommentFloorMetrics.collapsedBodyLineLimit)
        } else {
            XCTFail("Expected truncated paragraph with whole-line maxLines")
        }

        // 2. 含显式空行的长文按真实视觉行数跨过 6 行边界，末尾整行截断。
        let multiPara = """
        第一段第一行
        第一段第二行

        第二段第一行
        第二段第二行
        第二段第三行
        第二段第四行
        第二段第五行
        第二段第六行

        第三段隐藏内容
        """
        let multiDoc = BBCodeRenderDocument.build(from: multiPara)
        let multiProjection = BBCodeCollapseProjector.project(
            document: multiDoc,
            policy: .commentFloor,
            maxWidth: 320,
            textSize: .standard,
            readingRole: .comment,
            fontContext: context
        )
        XCTAssertTrue(multiProjection.summary.isTruncated)
        XCTAssertEqual(multiProjection.blocks.count, 1)
        if case .paragraph(_, let maxLines) = multiProjection.blocks[0] {
            XCTAssertEqual(maxLines, CommentFloorMetrics.collapsedBodyLineLimit)
        } else {
            XCTFail("Expected one newline-preserving paragraph capped to the whole-line budget")
        }

        // 3. 含行内表情长段落按视觉整行裁剪，且末尾不拆分表情与剧透遮罩。
        let smileyPara = (1...10).map { "第 \($0) 行长评内容验证表情同行折行效果 (bgm38)" }.joined(separator: "\n")
        let smileyDoc = BBCodeRenderDocument.build(from: smileyPara)
        guard case .paragraph(let smileySegments) = smileyDoc.blocks.first else {
            return XCTFail("Expected smiley paragraph")
        }
        let commentTracking = ChogumiReadingMetrics.bodyTracking(for: .comment)
        let allSmileyBlocks = BBCodeInlineLineBreaker.layoutBlocks(
            segments: smileySegments,
            maxWidth: 320,
            textSize: .standard,
            tracking: commentTracking,
            fontContext: context,
            isRenderableSmiley: { $0.normalizedCode != nil }
        )
        XCTAssertGreaterThan(allSmileyBlocks.count, 6)
        let cappedSmileyBlocks = BBCodeInlineLineBreaker.layoutBlocks(
            segments: smileySegments,
            maxWidth: 320,
            textSize: .standard,
            tracking: commentTracking,
            maxLines: 6,
            fontContext: context,
            isRenderableSmiley: { $0.normalizedCode != nil }
        )
        let cappedLineBudget = cappedSmileyBlocks.reduce(0) { sum, block in
            switch block {
            case .blankLine, .smileyLine:
                return sum + 1
            case .pureText(let segs, let lineCap):
                let measured = max(
                    1,
                    BBCodeInlineLineBreaker.visualLineCount(
                        segments: segs,
                        maxWidth: 320,
                        textSize: .standard,
                        tracking: commentTracking,
                        fontContext: context,
                        isRenderableSmiley: { _ in false }
                    )
                )
                return sum + min(measured, lineCap ?? measured)
            }
        }
        XCTAssertEqual(cappedLineBudget, 6)

        let smileyProjection = BBCodeCollapseProjector.project(
            document: smileyDoc,
            policy: .commentFloor,
            maxWidth: 320,
            textSize: .standard,
            readingRole: .comment,
            fontContext: context,
            isRenderableSmiley: { $0.normalizedCode != nil }
        )
        XCTAssertTrue(smileyProjection.summary.isTruncated)
        if case .paragraph(_, let maxLines) = smileyProjection.blocks.first {
            XCTAssertEqual(maxLines, 6)
        } else {
            XCTFail("Expected smiley paragraph capped at 6 visual lines")
        }
    }

    @MainActor
    func testCollapseProjectorKeepsFirstImageCompletelyIntactAndHidesSubsequentImages() {
        let context = EnvironmentValues().fontResolutionContext

        // 1. 多图楼层：折叠态完整保留第 1 张图，隐藏第 2、3 张图，隐藏数准确为 2。
        let multiImageSource = """
        配图对比：
        [img]https://example.com/1.png[/img]
        [img]https://example.com/2.png[/img]
        [img]https://example.com/3.png[/img]
        """
        let multiImageDoc = BBCodeRenderDocument.build(from: multiImageSource)
        let collapsed = BBCodeCollapseProjector.project(
            document: multiImageDoc,
            policy: .commentFloor,
            maxWidth: 320,
            textSize: .standard,
            readingRole: .comment,
            fontContext: context
        )
        XCTAssertTrue(collapsed.summary.isTruncated)
        XCTAssertEqual(collapsed.summary.visibleImageCount, 1)
        XCTAssertEqual(collapsed.summary.hiddenImageCount, 2)
        let visibleImages = collapsed.blocks.compactMap { block -> String? in
            if case .image(let item) = block { return item.rawSource }
            return nil
        }
        XCTAssertEqual(visibleImages, ["https://example.com/1.png"])

        // 展开态恢复全部 3 张图片。
        let expandedBlocks = multiImageDoc.blocks.map(BBCodeProjectedBlock.uncollapsed)
        let expandedImages = expandedBlocks.compactMap { block -> String? in
            if case .image(let item) = block { return item.rawSource }
            return nil
        }
        XCTAssertEqual(
            expandedImages,
            [
                "https://example.com/1.png",
                "https://example.com/2.png",
                "https://example.com/3.png",
            ]
        )

        // 2. 嵌套在 [center] 容器中的多图同样遵守全楼层仅展示首张完整图的约束。
        let centeredSource = "[center][img]https://example.com/c1.png[/img]\n[img]https://example.com/c2.png[/img][/center]"
        let centeredDoc = BBCodeRenderDocument.build(from: centeredSource)
        let centeredCollapsed = BBCodeCollapseProjector.project(
            document: centeredDoc,
            policy: .commentFloor,
            maxWidth: 320,
            textSize: .standard,
            readingRole: .comment,
            fontContext: context
        )
        XCTAssertTrue(centeredCollapsed.summary.isTruncated)
        XCTAssertEqual(centeredCollapsed.summary.visibleImageCount, 1)
        XCTAssertEqual(centeredCollapsed.summary.hiddenImageCount, 1)
        if case .section(.aligned(.center), let children) = centeredCollapsed.blocks.first {
            XCTAssertEqual(children.count, 1)
            if case .image(let first) = children[0] {
                XCTAssertEqual(first.rawSource, "https://example.com/c1.png")
            } else {
                XCTFail("Expected first centered image intact")
            }
        } else {
            XCTFail("Expected centered section with only first image")
        }

        // 3. 长文本占满 6 行后再跟图片：按正文顺序在 6 行处截断，并把后续图片全部记入 hiddenImageCount。
        let textBeforeImages = (1...8).map { "第 \($0) 行正文" }.joined(separator: "\n")
            + "\n[img]https://example.com/after1.png[/img]\n[img]https://example.com/after2.png[/img]"
        let textThenImgDoc = BBCodeRenderDocument.build(from: textBeforeImages)
        let textThenImgCollapsed = BBCodeCollapseProjector.project(
            document: textThenImgDoc,
            policy: .commentFloor,
            maxWidth: 320,
            textSize: .standard,
            readingRole: .comment,
            fontContext: context
        )
        XCTAssertTrue(textThenImgCollapsed.summary.isTruncated)
        XCTAssertEqual(textThenImgCollapsed.summary.visibleImageCount, 0)
        XCTAssertEqual(textThenImgCollapsed.summary.hiddenImageCount, 2)
    }

    @MainActor
    func testCollapseProjectorPreservesMaskIndicesCodeWholeLinesAndUncuttablePlugin() {
        let context = EnvironmentValues().fontResolutionContext

        // 1. 剧透序号在折叠与展开两态完全一致。
        let maskSource = "第一行 [mask]首条剧透[/mask]\n第二行\n第三行\n第四行\n第五行\n第六行\n第七行 [mask]次条剧透[/mask]"
        let maskDoc = BBCodeRenderDocument.build(from: maskSource)
        let maskCollapsed = BBCodeCollapseProjector.project(
            document: maskDoc,
            policy: .commentFloor,
            maxWidth: 320,
            textSize: .standard,
            readingRole: .comment,
            fontContext: context
        )
        XCTAssertTrue(maskCollapsed.summary.isTruncated)
        if case .paragraph(let segs, let maxLines) = maskCollapsed.blocks.first {
            XCTAssertEqual(maxLines, 6)
            let mask0 = segs.compactMap { seg -> Int? in
                if case .mask(let run) = seg { return run.maskIndex }
                return nil
            }.first
            XCTAssertEqual(mask0, 0)
        } else {
            XCTFail("Expected collapsed paragraph preserving mask index 0")
        }

        // 2. 代码块按完整换行行截断，绝不腰斩字符行。
        let codeSource = "[code]" + (1...10).map { "let line\($0) = \($0)" }.joined(separator: "\n") + "[/code]"
        let codeDoc = BBCodeRenderDocument.build(from: codeSource)
        let codeCollapsed = BBCodeCollapseProjector.project(
            document: codeDoc,
            policy: .commentFloor,
            maxWidth: 320,
            textSize: .standard,
            readingRole: .comment,
            fontContext: context
        )
        XCTAssertTrue(codeCollapsed.summary.isTruncated)
        if case .codeBlock(let sliced, let maxLines) = codeCollapsed.blocks.first {
            XCTAssertEqual(maxLines, 6)
            XCTAssertEqual(sliced.split(separator: "\n").count, 6)
            XCTAssertTrue(sliced.hasSuffix("let line6 = 6"))
        } else {
            XCTFail("Expected code block truncated on 6 whole lines")
        }

        // 3. 折叠态多图渲染高度显著小于展开态（完整首图 vs 全部三图）。
        let multiImage = "[img]https://example.com/1.png[/img][img]https://example.com/2.png[/img][img]https://example.com/3.png[/img]"
        let collapsedView = BBCodeView(
            source: multiImage,
            collapsePolicy: .commentFloor,
            isExpanded: false,
            measuredWidth: 320
        )
        .frame(width: 320)
        let expandedView = BBCodeView(
            source: multiImage,
            collapsePolicy: .commentFloor,
            isExpanded: true,
            measuredWidth: 320
        )
        .frame(width: 320)

        let collapsedRenderer = ImageRenderer(content: collapsedView)
        collapsedRenderer.scale = 1
        let expandedRenderer = ImageRenderer(content: expandedView)
        expandedRenderer.scale = 1
        let collapsedHeight = collapsedRenderer.cgImage?.height ?? 0
        let expandedHeight = expandedRenderer.cgImage?.height ?? 0
        XCTAssertGreaterThan(collapsedHeight, 0)
        XCTAssertGreaterThan(expandedHeight, collapsedHeight * 2)
    }

    // MARK: - Intrinsic Width Mode (PM Message Bubbles)

    private struct StubSmileyMediaResolver: MediaURLResolving {
        func coverURL(raw: String?, quality: CoverQuality) -> URL? { nil }
        func thumbnailURLs(for raw: String?) -> [URL] { [] }
        func smileyURL(code: String) -> URL? {
            URL(string: "https://bgm.tv/img/smiles/tv/\(code).gif")
        }
        func resolveBBCodeImageURL(raw: String?) -> URL? {
            raw.flatMap(URL.init(string:))
        }
    }

    @MainActor
    private func renderedContentWidth<V: View>(of view: V, proposedWidth: CGFloat) -> Int {
        let host = HStack(spacing: 0) {
            view
                .background(Color.red)
            Spacer(minLength: 0)
        }
        .frame(width: proposedWidth)
        let renderer = ImageRenderer(content: host)
        renderer.scale = 1
        guard let cgImage = renderer.cgImage,
              let data = cgImage.dataProvider?.data,
              let bytes = CFDataGetBytePtr(data) else {
            return 0
        }
        let bpr = cgImage.bytesPerRow
        let width = cgImage.width
        let height = cgImage.height
        var minX = width
        var maxX = -1
        for y in 0..<height {
            for x in 0..<width {
                let off = y * bpr + x * 4
                let r = bytes[off]
                let g = bytes[off + 1]
                let b = bytes[off + 2]
                let a = bytes[off + 3]
                if a > 128 && r > 180 && g < 80 && b < 80 {
                    if x < minX { minX = x }
                    if x > maxX { maxX = x }
                }
            }
        }
        return maxX >= minX ? (maxX - minX + 1) : 0
    }

    @MainActor
    func testIntrinsicWidthModeShrinksShortTextAndSmileysAndCapsLongContent() {
        let maxBubbleWidth: CGFloat = 280
        let resolver = StubSmileyMediaResolver()

        // 1. Default expandsToFullWidth: true still fills full proposed width for floors/articles.
        let fullWidthHi = renderedContentWidth(
            of: BBCodeView(source: "hi", readingRole: .compact),
            proposedWidth: maxBubbleWidth
        )
        XCTAssertGreaterThanOrEqual(fullWidthHi, Int(maxBubbleWidth) - 2)

        // 2. Short plain text with expandsToFullWidth: false stays tightly sized well below maxBubbleWidth.
        for shortText in ["hi", "你是", "hihihi"] {
            let width = renderedContentWidth(
                of: BBCodeView(source: shortText, readingRole: .compact, expandsToFullWidth: false),
                proposedWidth: maxBubbleWidth
            )
            XCTAssertGreaterThan(width, 8, "Short PM '\(shortText)' must have non-zero width")
            XCTAssertLessThan(width, 100, "Short PM '\(shortText)' must shrink to intrinsic width, got \(width)")
        }

        // 3. Short text with renderable inline smiley must ALSO shrink tightly instead of expanding to full proposal width.
        let shortSmileyWidth = renderedContentWidth(
            of: BBCodeView(
                source: "hi (bgm38)",
                readingRole: .compact,
                expandsToFullWidth: false,
                measuredWidth: maxBubbleWidth
            )
            .environment(\.chogumiMediaURLResolver, resolver),
            proposedWidth: maxBubbleWidth
        )
        XCTAssertGreaterThan(shortSmileyWidth, 20)
        XCTAssertLessThan(
            shortSmileyWidth,
            120,
            "Short PM with inline smiley 'hi (bgm38)' must shrink to intrinsic width, got \(shortSmileyWidth)"
        )

        // 4. Short quote shrinks tightly; long text & long smiley wrap and cap cleanly at maxBubbleWidth.
        let shortQuoteWidth = renderedContentWidth(
            of: BBCodeView(source: "[quote]hi[/quote]", readingRole: .compact, expandsToFullWidth: false),
            proposedWidth: maxBubbleWidth
        )
        XCTAssertGreaterThan(shortQuoteWidth, 20)
        XCTAssertLessThan(shortQuoteWidth, 120)

        let longTextWidth = renderedContentWidth(
            of: BBCodeView(
                source: "这是一段非常非常长的私信回复内容用来验证多行正文在气泡最大宽度处自然折行并且不会超出气泡边界",
                readingRole: .compact,
                expandsToFullWidth: false,
                measuredWidth: maxBubbleWidth
            ),
            proposedWidth: maxBubbleWidth
        )
        XCTAssertGreaterThan(longTextWidth, 200)
        XCTAssertLessThanOrEqual(longTextWidth, Int(maxBubbleWidth))

        let longSmileyWidth = renderedContentWidth(
            of: BBCodeView(
                source: "这是一段带表情的超长私信内容用来验证折行和封顶宽度 (bgm38) 后面继续补充更多说明文字",
                readingRole: .compact,
                expandsToFullWidth: false,
                measuredWidth: maxBubbleWidth
            )
            .environment(\.chogumiMediaURLResolver, resolver),
            proposedWidth: maxBubbleWidth
        )
        XCTAssertGreaterThan(longSmileyWidth, 200)
        XCTAssertLessThanOrEqual(longSmileyWidth, Int(maxBubbleWidth))
    }

    func testCRLFBeforeBlockElementDoesNotTrapOrDeleteAdjacentCharacter() {
        // Swift 中 "\r\n" 是单个 Character（Extended Grapheme Cluster，count == 1）；
        // 块级节点（[img] / [quote] / [code]）前的 "\r\n" 与 "abc\r\n" 不得触发 removeLast(2) SIGTRAP 闪退或误删前字。
        let onlyCRLFBeforeImg = BBCodeAst(nodes: [
            .text("\r\n"),
            .image(source: "https://lain.bgm.tv/pic/cover/l/00/00/1.jpg", width: nil, height: nil, link: nil),
        ])
        let imgDoc = BBCodeRenderDocument.build(from: onlyCRLFBeforeImg)
        XCTAssertEqual(imgDoc.blocks.count, 1)
        if case .image(let item) = imgDoc.blocks.first {
            XCTAssertEqual(item.rawSource, "https://lain.bgm.tv/pic/cover/l/00/00/1.jpg")
        } else {
            XCTFail("Expected single image block after standalone CRLF, got \(imgDoc.blocks)")
        }

        let textCRLFBeforeQuote = BBCodeAst(nodes: [
            .text("abc\r\n"),
            .quote([.text("引用正文")]),
            .text("\r\n\r\n后文"),
        ])
        let quoteDoc = BBCodeRenderDocument.build(from: textCRLFBeforeQuote)
        XCTAssertEqual(quoteDoc.blocks.count, 3)
        if case .paragraph(let leadingSegments) = quoteDoc.blocks[0],
           case .text(let run) = leadingSegments.first {
            XCTAssertEqual(run.text, "abc", "去除尾随单个 CRLF 不得误删字符 'c'")
        } else {
            XCTFail("Expected intact leading paragraph 'abc', got \(quoteDoc.blocks[0])")
        }
        if case .paragraph(let trailingSegments) = quoteDoc.blocks[2],
           case .text(let trailingRun) = trailingSegments.first {
            XCTAssertEqual(trailingRun.text, "后文", "块级节点后的前导 CRLF 必须被完整剥离")
        } else {
            XCTFail("Expected clean trailing paragraph '后文', got \(quoteDoc.blocks[2])")
        }
    }

    // MARK: - SVG 嗅探、尺寸解析、安全沙盒与端到端光栅化

    func testSVGMetadataInspectsBadgesViewBoxUnitsAndRejectsHTMLOrEntities() {
        // 1. 标准商店徽章（小数 width + height + viewBox）
        let storeBadgeSVG = Data("""
        <svg id="badge" xmlns="http://www.w3.org/2000/svg" width="119.66407" height="40" viewBox="0 0 119.66407 40">
          <rect width="119.66407" height="40" rx="6" fill="#000"/>
        </svg>
        """.utf8)
        let storeMeta = SVGDocumentMetadata.inspect(storeBadgeSVG)
        XCTAssertNotNil(storeMeta)
        XCTAssertEqual(storeMeta?.intrinsicSize.width ?? 0, 119.66407, accuracy: 0.001)
        XCTAssertEqual(storeMeta?.intrinsicSize.height ?? 0, 40, accuracy: 0.001)
        XCTAssertEqual(storeMeta?.hasExplicitViewBox, true)
        XCTAssertEqual(storeMeta?.hasXMLNamespace, true)
        XCTAssertTrue(SVGDocumentMetadata.isWellFormedXML(storeBadgeSVG))

        // 2. shields.io 风格 GitHub 徽章（仅 width/height，无 viewBox，内嵌 data: 图标）
        let shieldSVG = Data("""
        <svg xmlns="http://www.w3.org/2000/svg" width="123" height="20" role="img">
          <rect width="123" height="20" rx="3" fill="#007ec6"/>
        </svg>
        """.utf8)
        let shieldMeta = SVGDocumentMetadata.inspect(shieldSVG)
        XCTAssertEqual(shieldMeta?.intrinsicSize, CGSize(width: 123, height: 20))
        XCTAssertEqual(shieldMeta?.hasExplicitViewBox, false)

        // 3. 仅 viewBox 的图标 + 百分比宽回落 viewBox + XML 序言/注释跳过 + pt 单位换算
        let iconOnlyViewBox = Data("""
        \u{FEFF}<?xml version="1.0" encoding="UTF-8"?>
        <!-- vector icon -->
        <svg viewBox="0 0 24 24"><circle cx="12" cy="12" r="10"/></svg>
        """.utf8)
        let iconMeta = SVGDocumentMetadata.inspect(iconOnlyViewBox)
        XCTAssertEqual(iconMeta?.intrinsicSize, CGSize(width: 24, height: 24))
        XCTAssertEqual(iconMeta?.hasXMLNamespace, false)
        if let iconMeta {
            let normalized = String(
                decoding: SVGDocumentMetadata.normalizedSVGData(iconOnlyViewBox, metadata: iconMeta),
                as: UTF8.self
            )
            XCTAssertTrue(normalized.contains("xmlns=\"http://www.w3.org/2000/svg\""))
        }

        let percentAndPt = Data("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"100%\" height=\"30pt\" viewBox=\"0,0,120,40\"></svg>".utf8)
        let percentMeta = SVGDocumentMetadata.inspect(percentAndPt)
        XCTAssertEqual(percentMeta?.intrinsicSize.height ?? 0, 40, accuracy: 0.01)
        XCTAssertEqual(percentMeta?.intrinsicSize.width ?? 0, 120, accuracy: 0.01)

        // 4. 严格拒绝 HTML 页面、实体炸弹、空数据、PNG 字节与残缺 XML
        XCTAssertNil(SVGDocumentMetadata.inspect(Data("<!DOCTYPE html><html><body><svg></svg></body></html>".utf8)))
        XCTAssertNil(SVGDocumentMetadata.inspect(Data("<html><svg/></html>".utf8)))
        XCTAssertNil(SVGDocumentMetadata.inspect(Data("<!DOCTYPE svg [<!ENTITY lol \"lol\">]><svg>&lol;</svg>".utf8)))
        XCTAssertNil(SVGDocumentMetadata.inspect(Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])))
        XCTAssertNil(SVGDocumentMetadata.inspect(Data()))
        XCTAssertFalse(SVGDocumentMetadata.isWellFormedXML(Data("<svg xmlns=\"http://www.w3.org/2000/svg\"><rect></svg>".utf8)))

        // 5. 渲染计划保留逻辑点尺寸并按 @3x / maxPixelSize 规划像素尺寸；沙盒 HTML 含严格 CSP
        let badgePlan = SVGRenderPlan.make(intrinsicSize: CGSize(width: 123, height: 20), maxPixelSize: 1600)
        XCTAssertEqual(badgePlan.logicalSize, CGSize(width: 123, height: 20))
        XCTAssertEqual(badgePlan.targetPixelSize, CGSize(width: 369, height: 60))

        let cappedPlan = SVGRenderPlan.make(intrinsicSize: CGSize(width: 2000, height: 1000), maxPixelSize: 1000)
        XCTAssertEqual(cappedPlan.targetPixelSize, CGSize(width: 1000, height: 500))

        let html = SVGRenderPlan.sandboxedHTML(base64SVG: "AAAA", viewportSize: CGSize(width: 123, height: 20))
        XCTAssertTrue(html.contains("default-src 'none'"))
        XCTAssertTrue(html.contains("img-src data:"))
        XCTAssertTrue(html.contains("data:image/svg+xml;base64,AAAA"))
    }

    func testDecodedImageAsyncRasterizesBadgeAndShieldSVGEndToEnd() async throws {
        let embeddedIconBase64 = Data(
            "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 14 14\"><circle cx=\"7\" cy=\"7\" r=\"6\" fill=\"#fff\"/></svg>".utf8
        ).base64EncodedString()

        let shieldSVG = Data("""
        <svg xmlns="http://www.w3.org/2000/svg" width="123" height="20">
          <rect width="64" height="20" fill="#555555"/>
          <rect x="64" width="59" height="20" fill="#007ec6"/>
          <image x="5" y="3" width="14" height="14" href="data:image/svg+xml;base64,\(embeddedIconBase64)"/>
        </svg>
        """.utf8)

        let decodedOptional = await DecodedImage.decodeAsync(data: shieldSVG, maxPixelSize: 1600)
        let decoded = try XCTUnwrap(decodedOptional)
        XCTAssertTrue(decoded.isVector)
        XCTAssertEqual(decoded.naturalPointSize, CGSize(width: 123, height: 20))
        XCTAssertGreaterThanOrEqual(decoded.pixelSize.width, 360)
        XCTAssertGreaterThanOrEqual(decoded.pixelSize.height, 58)
        XCTAssertGreaterThan(decoded.displayScale, 2.5)

        // 验证离屏光栅化确实绘制了非空白像素（非空透明图）
        let cgImage = try XCTUnwrap(decoded.primaryCGImage)
        XCTAssertTrue(hasOpaquePaintedPixels(in: cgImage), "Rasterized SVG must contain painted non-transparent pixels")

        // 残缺 SVG 必须返回 nil
        let brokenSVG = Data("<svg xmlns=\"http://www.w3.org/2000/svg\"><rect".utf8)
        let brokenDecoded = await DecodedImage.decodeAsync(data: brokenSVG, maxPixelSize: 1600)
        XCTAssertNil(brokenDecoded)
    }

    // MARK: - BBCode 图片自然排版、徽章并排、长图裁切与失败态缓存

    @MainActor
    func testFullWidthImageGroupRespectsProposedColumnBeforeAndAfterLoading() throws {
        let cache = BBCodeImageAspectRatioCache()
        let url = "https://example.invalid/timeline.jpg"
        let image = "[img]\(url)[/img]"
        let column: CGFloat = 314

        func renderedWidth(_ source: String) throws -> Int {
            let view = BBCodeView(source: source, imageAspectCache: cache)
                .environment(\.chogumiMediaURLResolver, StubSmileyMediaResolver())
            let renderer = ImageRenderer(content: view)
            renderer.scale = 1
            // 只提议可用宽度，外层固定 frame 会掩盖子视图撑宽整行的问题。
            renderer.proposedSize = ProposedViewSize(width: column, height: nil)
            return try XCTUnwrap(renderer.cgImage).width
        }

        let status = "今年的年鉴\n" + image
        XCTAssertEqual(try renderedWidth(status), Int(column), "加载占位应服从正文栏宽")
        cache.record(naturalSize: CGSize(width: 1206, height: 2622), isVector: false, forKey: url)
        XCTAssertEqual(try renderedWidth(status), Int(column), "缓存长图不能撑宽动态")
        XCTAssertEqual(try renderedWidth("[quote]\(image)[/quote]"), Int(column), "引用内的图片还要扣除引用缩进")
        XCTAssertEqual(try renderedWidth(image + image), Int(column), "多图共用同一栏宽")
    }

    func testBBCodeImageLayoutPreservesNaturalBadgeSizeGroupsBadgesAndMarksLongImages() {
        // 1. 单枚商店徽章（119.66×40）保持自然尺寸，绝不拉满 390pt 栏宽
        let badgeRows = BBCodeImageLayout.rows(
            naturalSizes: [CGSize(width: 119.66, height: 40)],
            columnWidth: 390
        )
        XCTAssertEqual(badgeRows.count, 1)
        XCTAssertEqual(badgeRows[0].cells.count, 1)
        XCTAssertEqual(badgeRows[0].cells[0].width, 119.66, accuracy: 0.01)
        XCTAssertEqual(badgeRows[0].cells[0].height, 40, accuracy: 0.01)
        XCTAssertFalse(badgeRows[0].cells[0].isLong)

        // 2. 超宽 GitHub 徽章（180×20，宽高比 9:1 > 4:1）保持原比例不裁左右边
        let wideBadgeRows = BBCodeImageLayout.rows(
            naturalSizes: [CGSize(width: 180, height: 20)],
            columnWidth: 390
        )
        XCTAssertEqual(wideBadgeRows[0].cells[0].width, 180, accuracy: 0.01)
        XCTAssertEqual(wideBadgeRows[0].cells[0].height, 20, accuracy: 0.01)

        // 3. 超出栏宽的超宽横幅等比缩放至栏宽，不裁切
        let oversizedBanner = BBCodeImageLayout.rows(
            naturalSizes: [CGSize(width: 600, height: 20)],
            columnWidth: 350
        )
        XCTAssertEqual(oversizedBanner[0].cells[0].width, 350, accuracy: 0.1)
        XCTAssertEqual(oversizedBanner[0].cells[0].height, 350.0 / 30.0, accuracy: 0.1)
        XCTAssertFalse(oversizedBanner[0].cells[0].isLong)

        // 4. 连续 4 枚 GitHub 徽章在 390pt 栏宽下前 3 枚同行并排、第 4 枚自然折至下一行
        let multiBadges = BBCodeImageLayout.rows(
            naturalSizes: [
                CGSize(width: 100, height: 20),
                CGSize(width: 90, height: 20),
                CGSize(width: 110, height: 20),
                CGSize(width: 120, height: 20),
            ],
            columnWidth: 390,
            gap: 6
        )
        XCTAssertEqual(multiBadges.count, 2)
        XCTAssertEqual(multiBadges[0].startIndex, 0)
        XCTAssertEqual(multiBadges[0].cells.count, 3)
        XCTAssertEqual(multiBadges[1].startIndex, 3)
        XCTAssertEqual(multiBadges[1].cells.count, 1)

        // 5. 连续 3 张竖屏手机截图（1170×2532）自动并排一行等高展示
        let screenshots = BBCodeImageLayout.rows(
            naturalSizes: Array(repeating: CGSize(width: 1170, height: 2532), count: 3),
            columnWidth: 390,
            gap: 6
        )
        XCTAssertEqual(screenshots.count, 1)
        XCTAssertEqual(screenshots[0].cells.count, 3)
        XCTAssertFalse(screenshots[0].cells[0].isLong)

        // 6. 超长竖图（800×4000）高度截断至栏宽 × 4/3 并标记 isLong
        let longStrip = BBCodeImageLayout.rows(
            naturalSizes: [CGSize(width: 800, height: 4000)],
            columnWidth: 390
        )
        XCTAssertEqual(longStrip.count, 1)
        XCTAssertEqual(longStrip[0].cells[0].width, 390, accuracy: 0.1)
        XCTAssertEqual(longStrip[0].cells[0].height, 390 * 4.0 / 3.0, accuracy: 0.1)
        XCTAssertTrue(longStrip[0].cells[0].isLong)

        // 7. 未知尺寸按 16:9 占位
        let unknown = BBCodeImageLayout.rows(naturalSizes: [nil], columnWidth: 360)
        XCTAssertEqual(unknown[0].cells[0].width, 360, accuracy: 0.1)
        XCTAssertEqual(unknown[0].cells[0].height, 360 / (16.0 / 9.0), accuracy: 0.1)
        XCTAssertFalse(unknown[0].cells[0].isLong)
    }

    func testDownsampledTallBitmapUsesSourceDimensionsInBBCodeLayout() throws {
        // 模拟 400×4000 超长截图按 maxPixelSize=800 降采样为 80×800：
        // 排版必须使用朝向校正后的原图尺寸（400×4000）占满 390pt 栏宽，而非按 80×800 压成 80pt 窄条。
        let tallPNG = try makeTestPNGData(width: 400, height: 4000)
        let decoded = try XCTUnwrap(DecodedImage.decode(data: tallPNG, maxPixelSize: 800))
        XCTAssertEqual(decoded.pixelSize, CGSize(width: 80, height: 800))
        XCTAssertEqual(decoded.sourcePixelSize, CGSize(width: 400, height: 4000))
        XCTAssertEqual(decoded.naturalPointSize, CGSize(width: 400, height: 4000))

        let rows = BBCodeImageLayout.rows(
            naturalSizes: [decoded.naturalPointSize],
            columnWidth: 390
        )
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows[0].cells.count, 1)
        XCTAssertEqual(rows[0].cells[0].width, 390, accuracy: 0.1)
        XCTAssertEqual(rows[0].cells[0].height, 520, accuracy: 0.1)
        XCTAssertTrue(rows[0].cells[0].isLong)
    }

    private func makeTestPNGData(width: Int, height: Int) throws -> Data {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let cgImage = context.makeImage() else {
            throw NSError(domain: "BBCodeViewTests", code: 1)
        }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            throw NSError(domain: "BBCodeViewTests", code: 2)
        }
        CGImageDestinationAddImage(destination, cgImage, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw NSError(domain: "BBCodeViewTests", code: 3)
        }
        return data as Data
    }

    func testImageCacheStoresNaturalSizeVectorFlagAndBoundedFailureState() {
        final class MutableClock: @unchecked Sendable {
            var now: TimeInterval = 100
        }
        let clock = MutableClock()
        let cache = BBCodeImageAspectRatioCache(
            capacity: 2,
            failureRetentionInterval: 30,
            clock: { clock.now }
        )
        let keyA = "https://example.com/badge-a.svg"
        let keyB = "https://example.com/badge-b.svg"
        let keyC = "https://example.com/badge-c.svg"

        cache.recordFailure(forKey: keyA)
        XCTAssertTrue(cache.isFailed(forKey: keyA))

        // 显式 clearFailure 立即解除失败锁定，供点击「重试」原地重新加载
        cache.clearFailure(forKey: keyA)
        XCTAssertFalse(cache.isFailed(forKey: keyA))

        // 短 TTL 过期后自动失效，保证断网恢复或重进帖子时可自动恢复加载
        cache.recordFailure(forKey: keyA)
        clock.now += 29
        XCTAssertTrue(cache.isFailed(forKey: keyA))
        clock.now += 1.5
        XCTAssertFalse(cache.isFailed(forKey: keyA))

        // 成功记录尺寸后自动清除失败标记并保留完整自然尺寸与矢量标识
        cache.recordFailure(forKey: keyA)
        cache.record(naturalSize: CGSize(width: 180, height: 20), isVector: true, forKey: keyA)
        XCTAssertFalse(cache.isFailed(forKey: keyA))
        XCTAssertEqual(cache.naturalSize(forKey: keyA), CGSize(width: 180, height: 20))
        XCTAssertTrue(cache.isVector(forKey: keyA))
        XCTAssertEqual(cache.aspectRatio(forKey: keyA), BBCodeImageAspectRatioCache.maxAspectRatio)

        // 失败表受有界容量约束，淘汰最旧失败项
        cache.recordFailure(forKey: keyA)
        cache.recordFailure(forKey: keyB)
        cache.recordFailure(forKey: keyC)
        XCTAssertFalse(cache.isFailed(forKey: keyA))
        XCTAssertTrue(cache.isFailed(forKey: keyB))
        XCTAssertTrue(cache.isFailed(forKey: keyC))

        cache.clear()
        XCTAssertFalse(cache.isFailed(forKey: keyB))
        XCTAssertNil(cache.naturalSize(forKey: keyA))
    }

    func testBBCodeCompilerInheritsNestedImageLinksTrimsTrailingBlockNewlineAndGroupsConsecutiveImages() {
        // 1. 多层容器嵌套在 [url] 内的 [img] 继承外层链接地址
        let nestedLinkDoc = BBCodeRenderDocument.build(
            from: "[url=https://example.com/download][center][img]https://example.com/badge.svg[/img][/center][/url]"
        )
        if case .section(.aligned(.center), let children) = nestedLinkDoc.blocks.first,
           case .image(let img) = children.first {
            XCTAssertEqual(img.linkURL, URL(string: "https://example.com/download"))
            XCTAssertNil(img.galleryIndex)
        } else {
            XCTFail("Expected centered linked image, got \(nestedLinkDoc.blocks)")
        }

        // 2. 块尾残留单个换行（如 [center][b]iOS17+\r\n[/b][/center]）被干净剥离，不再撑出多余空行
        let trailingNewlineDoc = BBCodeRenderDocument.build(
            from: "[center][size=10][color=grey]需要 [b]iOS17+\r\n[/b][/color][/size][/center]"
        )
        if case .section(.aligned(.center), let children) = trailingNewlineDoc.blocks.first,
           case .paragraph(let segments) = children.first {
            let joined = segments.compactMap { segment -> String? in
                if case .text(let run) = segment { return run.text }
                return nil
            }.joined()
            XCTAssertEqual(joined, "需要 iOS17+")
        } else {
            XCTFail("Expected single trimmed centered paragraph, got \(trailingNewlineDoc.blocks)")
        }

        // 3. [url] 内层 [color] 保留自定义色，外层 [color] 让位于链接色
        let linkColorDoc = BBCodeRenderDocument.build(
            from: "[color=blue][url=https://example.com/a]外色[/url][/color] [url=https://example.com/b][color=red]内色[/color][/url]"
        )
        if case .paragraph(let segments) = linkColorDoc.blocks.first {
            let outerRun = segments.compactMap { if case .text(let r) = $0, r.text == "外色" { return r }; return nil }.first
            let innerRun = segments.compactMap { if case .text(let r) = $0, r.text == "内色" { return r }; return nil }.first
            XCTAssertNil(outerRun?.style.color)
            XCTAssertEqual(innerRun?.style.color, .named(.red))
        } else {
            XCTFail("Expected paragraph with colored links")
        }

        // 4. 连续图片归为同一图片组，跨段落图片独立分组
        let img1 = BBCodeImageItem(rawSource: "https://example.com/1.svg")
        let img2 = BBCodeImageItem(rawSource: "https://example.com/2.svg")
        let img3 = BBCodeImageItem(rawSource: "https://example.com/3.png")
        let grouped = BBCodeImageBlockGrouping.group([
            .image(img1),
            .image(img2),
            .paragraph([.text(BBCodeTextRun(text: "分隔", style: BBCodeInlineStyle()))], maxLines: nil),
            .image(img3),
        ])
        XCTAssertEqual(grouped.count, 3)
        if case .imageGroup(let firstGroup) = grouped[0] {
            XCTAssertEqual(firstGroup, [img1, img2])
        } else {
            XCTFail("Expected merged image group for consecutive images")
        }
        if case .imageGroup(let lastGroup) = grouped[2] {
            XCTAssertEqual(lastGroup, [img3])
        } else {
            XCTFail("Expected separate image group after paragraph")
        }
    }

    @MainActor
    func testCollapsedAndExpandedBBCodeKeepPrefixGlyphAndSmileyPositionsIdentical() throws {
        // 1. 视频 2 真实复现样本：显式空行后的正文行在折叠与展开之间不得发生水平压缩位移。
        let groupIntro = """
        本小组欢迎对各种技术有一定了解的人，
        比如像橘花热衷杀人技术......

        不过、本组主要谈论ＰＣ软硬件方面，
        想了解相关知识，结识可怕的技术宅，请进。
        """
        let policy = BBCodeCollapsePolicy(maxLines: 4, maxImages: 1)
        let width: CGFloat = 353

        func renderIntro(isExpanded: Bool) throws -> CGImage {
            let view = BBCodeView(
                source: groupIntro,
                textSize: .small,
                readingRole: .compact,
                foregroundColor: .black,
                collapsePolicy: policy,
                isExpanded: isExpanded,
                measuredWidth: width
            )
            .frame(width: width, alignment: .leading)
            .background(Color.white)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            return try XCTUnwrap(renderer.cgImage)
        }

        func darkColumnRuns(in image: CGImage, yRange: Range<Int>, maxX: Int) -> [Int] {
            guard let data = image.dataProvider?.data,
                  let ptr = CFDataGetBytePtr(data) else {
                return []
            }
            let bpr = image.bytesPerRow
            var runs: [Int] = []
            var inDark = false
            for x in 0..<min(maxX, image.width) {
                var minLum = 255
                for y in yRange where y >= 0 && y < image.height {
                    let off = y * bpr + x * 4
                    let lum = (Int(ptr[off]) + Int(ptr[off + 1]) + Int(ptr[off + 2])) / 3
                    if lum < minLum { minLum = lum }
                }
                let dark = minLum < 180
                if dark != inDark {
                    runs.append(x)
                    inDark = dark
                }
            }
            return runs
        }

        func bluePixelBounds(in image: CGImage) -> CGRect? {
            guard let data = image.dataProvider?.data,
                  let ptr = CFDataGetBytePtr(data) else {
                return nil
            }
            let bpr = image.bytesPerRow
            var minX = image.width
            var maxX = -1
            var minY = image.height
            var maxY = -1
            for y in 0..<image.height {
                for x in 0..<image.width {
                    let off = y * bpr + x * 4
                    let r = Int(ptr[off])
                    let g = Int(ptr[off + 1])
                    let b = Int(ptr[off + 2])
                    let a = Int(ptr[off + 3])
                    if a > 200 && b > 200 && r < 60 && g < 120 {
                        if x < minX { minX = x }
                        if x > maxX { maxX = x }
                        if y < minY { minY = y }
                        if y > maxY { maxY = y }
                    }
                }
            }
            guard maxX >= minX, maxY >= minY else { return nil }
            return CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
        }

        let collapsedImg = try renderIntro(isExpanded: false)
        let expandedImg = try renderIntro(isExpanded: true)
        XCTAssertGreaterThan(expandedImg.height, collapsedImg.height)

        let lastVisibleLineY = max(0, collapsedImg.height - 36)..<max(1, collapsedImg.height - 4)
        let collapsedLastLineRuns = Array(darkColumnRuns(in: collapsedImg, yRange: lastVisibleLineY, maxX: 360).prefix(12))
        let expandedLastLineRuns = Array(darkColumnRuns(in: expandedImg, yRange: lastVisibleLineY, maxX: 360).prefix(12))
        XCTAssertGreaterThanOrEqual(collapsedLastLineRuns.count, 8)
        XCTAssertEqual(
            collapsedLastLineRuns,
            expandedLastLineRuns,
            "点击展开前后既有正文行的字形水平坐标必须 0px 零跳动"
        )

        // 2. 含行内 Bangumi 表情与中文标点的段落：点击「展开」前后，既有行的字形边沿与表情包围盒均 0px 恒等。
        let resolver = StubSmileyMediaResolver()
        let smileyRun = BBCodeSmileyRun(rawCode: "bgm38")
        let smileyURL = try XCTUnwrap(smileyRun.normalizedCode.flatMap { resolver.smileyURL(code: $0) })
        let bluePNG = try makeSolidColorPNGData(width: 48, height: 48, red: 0, green: 80, blue: 255)
        let decodedSmiley = try XCTUnwrap(DecodedImage.decode(data: bluePNG, maxPixelSize: nil))
        DecodedImageMemoryCache.shared.store(
            decodedSmiley,
            sourceFingerprint: SourceDataFingerprint.compute(bluePNG),
            for: smileyURL,
            maxPixelSize: nil
        )
        defer {
            DecodedImageMemoryCache.shared.remove(for: smileyURL, maxPixelSize: nil)
        }

        let smileyPost = """
        第一行介绍文字
        不过、本组 (bgm38) 欢迎你，
        第三行折叠后才展开的补充说明
        第四行更多内容
        """
        let smileyPolicy = BBCodeCollapsePolicy(maxLines: 2, maxImages: 1)
        func renderSmileyPost(isExpanded: Bool) throws -> CGImage {
            let view = BBCodeView(
                source: smileyPost,
                textSize: .standard,
                readingRole: .comment,
                foregroundColor: .black,
                collapsePolicy: smileyPolicy,
                isExpanded: isExpanded,
                measuredWidth: width
            )
            .environment(\.chogumiMediaURLResolver, resolver)
            .frame(width: width, alignment: .leading)
            .background(Color.white)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            return try XCTUnwrap(renderer.cgImage)
        }

        let smileyCollapsed = try renderSmileyPost(isExpanded: false)
        let smileyExpanded = try renderSmileyPost(isExpanded: true)
        XCTAssertGreaterThan(smileyExpanded.height, smileyCollapsed.height)
        let collapsedSmileyBox = try XCTUnwrap(bluePixelBounds(in: smileyCollapsed))
        let expandedSmileyBox = try XCTUnwrap(bluePixelBounds(in: smileyExpanded))
        XCTAssertEqual(
            collapsedSmileyBox,
            expandedSmileyBox,
            "点击展开前后第 2 行行内 Bangumi 表情像素坐标与尺寸必须 0px 零跳动"
        )

        // 3. 点击切换 `[mask]` 剧透前后，同行后续文字与 Bangumi 表情位置同样保持 0px 恒等。
        let maskStore = BBCodeMaskRevealStore()
        let maskSource = "前缀 [mask]剧透、测试[/mask] 后缀 (bgm38) 结尾"
        func renderMaskLine() throws -> CGImage {
            let view = BBCodeView(
                source: maskSource,
                contentKey: "mask-zero-shift",
                textSize: .standard,
                readingRole: .comment,
                foregroundColor: .black,
                measuredWidth: width,
                maskStore: maskStore
            )
            .environment(\.chogumiMediaURLResolver, resolver)
            .frame(width: width, alignment: .leading)
            .background(Color.white)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            return try XCTUnwrap(renderer.cgImage)
        }

        let maskHiddenImg = try renderMaskLine()
        maskStore.toggle(contentKey: "mask-zero-shift", maskIndex: 0)
        let maskRevealedImg = try renderMaskLine()
        XCTAssertEqual(maskHiddenImg.height, maskRevealedImg.height)
        XCTAssertEqual(
            try XCTUnwrap(bluePixelBounds(in: maskHiddenImg)),
            try XCTUnwrap(bluePixelBounds(in: maskRevealedImg)),
            "点开 [mask] 剧透前后同行后续 Bangumi 表情像素坐标必须 0px 零跳动"
        )
    }

    func testMaskWithValidImageSplitsIntoSharedMaskBlocksPreservesLinksAndIsolatesListGroups() {
        // 1. [mask]前[img]...[/img]后[/mask]：前后文字与图片共享同一 maskIndex，且不产生 [图片] 字面标记。
        let doc = BBCodeRenderDocument.build(from: "[mask]前[img]https://example.com/a.png[/img]后[/mask]")
        XCTAssertEqual(doc.blocks.count, 3)
        if case .paragraph(let beforeSegs) = doc.blocks[0],
           case .mask(let beforeMask) = beforeSegs.first,
           case .image(let imgItem) = doc.blocks[1],
           case .paragraph(let afterSegs) = doc.blocks[2],
           case .mask(let afterMask) = afterSegs.first {
            XCTAssertEqual(beforeMask.maskIndex, 0)
            XCTAssertEqual(imgItem.maskIndex, 0)
            XCTAssertEqual(afterMask.maskIndex, 0)
            XCTAssertEqual(imgItem.rawSource, "https://example.com/a.png")
            XCTAssertEqual(imgItem.galleryIndex, 0)
        } else {
            XCTFail("Expected [mask(0), image(maskIndex: 0), mask(0)], got \(doc.blocks)")
        }

        // 2. [mask][photo]00/01.jpg[/photo][/mask] 同样走遮罩图片块管线。
        let photoDoc = BBCodeRenderDocument.build(from: "[mask][photo]00/01.jpg[/photo][/mask]")
        if case .image(let photoItem) = photoDoc.blocks.first {
            XCTAssertEqual(photoItem.rawSource, "00/01.jpg")
            XCTAssertEqual(photoItem.maskIndex, 0)
        } else {
            XCTFail("Expected masked [photo] image block, got \(photoDoc.blocks)")
        }

        // 3. 多层行内样式与用户链接内嵌图片：[b][mask][user=alice][i][img]...[/img][/i]说明[/user][/mask][/b]
        let nestedDoc = BBCodeRenderDocument.build(
            from: "[b][mask][user=alice][i][img]https://example.com/nested.png[/img][/i]说明[/user][/mask][/b]"
        )
        XCTAssertEqual(nestedDoc.blocks.count, 2)
        if case .image(let nestedImg) = nestedDoc.blocks[0],
           case .paragraph(let nestedSegs) = nestedDoc.blocks[1],
           case .mask(let nestedMask) = nestedSegs.first,
           case .text(let nestedRun) = nestedMask.items.first {
            XCTAssertEqual(nestedImg.maskIndex, 0)
            XCTAssertEqual(nestedMask.maskIndex, 0)
            XCTAssertTrue(nestedRun.style.isBold)
            XCTAssertEqual(nestedRun.style.link, .route(.user(userKey: "alice")))
            XCTAssertEqual(nestedRun.text, "说明")
        } else {
            XCTFail("Expected nested masked image + styled trailing text, got \(nestedDoc.blocks)")
        }

        // 4. [mask][url=...][img] 与 [url=...][mask][img] 均保留外层跳转链接且不进全屏画廊。
        for source in [
            "[mask][url=https://example.com/jump][img]https://example.com/a.png[/img][/url][/mask]",
            "[url=https://example.com/jump][mask][img]https://example.com/a.png[/img][/mask][/url]",
        ] {
            let linkedDoc = BBCodeRenderDocument.build(from: source)
            if case .image(let item) = linkedDoc.blocks.first {
                XCTAssertEqual(item.maskIndex, 0)
                XCTAssertEqual(item.linkURL, URL(string: "https://example.com/jump"))
                XCTAssertNil(item.galleryIndex)
            } else {
                XCTFail("Expected linked masked image for \(source)")
            }
            XCTAssertTrue(linkedDoc.galleryImageItems.isEmpty)
        }

        // 5. 同一 [mask] 内多张图共享同一 maskIndex；两个独立 [mask] 分配不同 maskIndex。
        let multiDoc = BBCodeRenderDocument.build(
            from: "[mask][img]https://example.com/1.png[/img][img]https://example.com/2.png[/img][/mask][mask][img]https://example.com/3.png[/img][/mask]"
        )
        let multiImages = multiDoc.blocks.compactMap { block -> BBCodeImageItem? in
            if case .image(let item) = block { return item }
            return nil
        }
        XCTAssertEqual(multiImages.map(\.maskIndex), [0, 0, 1])

        // 6. 列表内外的 [mask][img] 共享全局递增分配器，绝不撞号串揭。
        let listAndOuterDoc = BBCodeRenderDocument.build(
            from: "[list][*][mask][img]https://example.com/in-list.png[/img][/mask][/list][mask][img]https://example.com/outer.png[/img][/mask]"
        )
        guard case .list(let listItems) = listAndOuterDoc.blocks.first,
              case .image(let listImg) = listItems.first?.first,
              case .image(let outerImg) = listAndOuterDoc.blocks.dropFirst().first else {
            return XCTFail("Expected list masked image followed by outer masked image, got \(listAndOuterDoc.blocks)")
        }
        XCTAssertNotEqual(listImg.maskIndex, outerImg.maskIndex)
        XCTAssertEqual(listImg.maskIndex, 0)
        XCTAssertEqual(outerImg.maskIndex, 1)

        // 7. 空白图片地址不拆出空图，文字照常保留遮罩。
        let emptyImgDoc = BBCodeRenderDocument.build(from: "[mask][img]   [/img]保留文字[/mask]")
        XCTAssertEqual(emptyImgDoc.blocks.count, 1)
        if case .paragraph(let segs) = emptyImgDoc.blocks[0],
           case .mask(let maskRun) = segs.first {
            XCTAssertEqual(maskRun.items.count, 1)
        } else {
            XCTFail("Expected single masked text paragraph when [img] URL is blank")
        }
    }

    @MainActor
    func testSpoilerImageGalleryFilteringPixelConcealmentFailedBarAndAdaptiveTiers() throws {
        let resolver = StubSmileyMediaResolver()

        // 1. 全屏看图画廊：未揭开的剧透图不进入画廊，打开普通图不会滑入剧透图；揭开或开启全局显示剧透后正常入列。
        let mixedSource = """
        [img]https://example.com/1.png[/img]
        [mask][img]https://example.com/2-spoiler.png[/img][/mask]
        [img]https://example.com/3.png[/img]
        """
        let mixedDoc = BBCodeRenderDocument.build(from: mixedSource)
        XCTAssertEqual(mixedDoc.galleryImageItems.count, 3)

        let hiddenVisible = mixedDoc.visibleGalleryItems(revealSpoilers: false, revealedIndices: [])
        XCTAssertEqual(hiddenVisible.map(\.rawSource), ["https://example.com/1.png", "https://example.com/3.png"])

        let reqFirstWhileHidden = try XCTUnwrap(
            ImageViewerRequest.bbCodeGallery(
                items: hiddenVisible,
                tappedGalleryIndex: 0,
                tappedURL: try XCTUnwrap(URL(string: "https://example.com/1.png")),
                resolver: resolver,
                sourceScope: "post-1"
            )
        )
        XCTAssertEqual(reqFirstWhileHidden.items.count, 2)
        XCTAssertEqual(reqFirstWhileHidden.startIndex, 0)

        let reqThirdWhileHidden = try XCTUnwrap(
            ImageViewerRequest.bbCodeGallery(
                items: hiddenVisible,
                tappedGalleryIndex: 2,
                tappedURL: try XCTUnwrap(URL(string: "https://example.com/3.png")),
                resolver: resolver,
                sourceScope: "post-1"
            )
        )
        XCTAssertEqual(reqThirdWhileHidden.items.count, 2)
        XCTAssertEqual(reqThirdWhileHidden.startIndex, 1)

        let revealedVisible = mixedDoc.visibleGalleryItems(revealSpoilers: false, revealedIndices: [0])
        XCTAssertEqual(revealedVisible.count, 3)
        let reqSpoilerAfterReveal = try XCTUnwrap(
            ImageViewerRequest.bbCodeGallery(
                items: revealedVisible,
                tappedGalleryIndex: 1,
                tappedURL: try XCTUnwrap(URL(string: "https://example.com/2-spoiler.png")),
                resolver: resolver,
                sourceScope: "post-1"
            )
        )
        XCTAssertEqual(reqSpoilerAfterReveal.items.count, 3)
        XCTAssertEqual(reqSpoilerAfterReveal.startIndex, 1)

        // 2. 像素级零泄露：内存中已有纯红原图时，未揭开态红像素必须为 0；揭开后绘出红像素；再次收起后归零。
        let spoilerURL = try XCTUnwrap(URL(string: "https://example.com/vivid-red-spoiler.png"))
        let redPNG = try makeSolidColorPNGData(width: 240, height: 160, red: 255, green: 0, blue: 0)
        let decodedRed = try XCTUnwrap(DecodedImage.decode(data: redPNG, maxPixelSize: 1600))
        DecodedImageMemoryCache.shared.storePlaceholder(decodedRed, for: spoilerURL, maxPixelSize: 1600)
        defer {
            DecodedImageMemoryCache.shared.remove(for: spoilerURL, maxPixelSize: 1600)
        }

        let maskStore = BBCodeMaskRevealStore()
        let aspectCache = BBCodeImageAspectRatioCache()
        aspectCache.record(naturalSize: CGSize(width: 240, height: 160), isVector: false, forKey: spoilerURL.absoluteString)

        func countVividRedPixels(in image: CGImage) -> Int {
            guard let data = image.dataProvider?.data,
                  let ptr = CFDataGetBytePtr(data) else {
                return 0
            }
            let bpr = image.bytesPerRow
            var redCount = 0
            for y in 0..<image.height {
                for x in 0..<image.width {
                    let off = y * bpr + x * 4
                    if ptr[off + 3] > 200 && ptr[off] > 200 && ptr[off + 1] < 50 && ptr[off + 2] < 50 {
                        redCount += 1
                    }
                }
            }
            return redCount
        }

        func renderSpoilerImage() throws -> CGImage {
            let view = BBCodeView(
                source: "[mask][img]\(spoilerURL.absoluteString)[/img][/mask]",
                contentKey: "spoiler-pixel-test",
                measuredWidth: 300,
                maskStore: maskStore,
                imageAspectCache: aspectCache
            )
            .environment(\.chogumiMediaURLResolver, resolver)
            .frame(width: 300)
            .background(Color.white)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 1
            return try XCTUnwrap(renderer.cgImage)
        }

        let hiddenCG = try renderSpoilerImage()
        XCTAssertEqual(countVividRedPixels(in: hiddenCG), 0, "未揭开的剧透图不得泄露任何原图红色像素")

        maskStore.setRevealed(true, contentKey: "spoiler-pixel-test", maskIndex: 0)
        let revealedCG = try renderSpoilerImage()
        XCTAssertGreaterThan(countVividRedPixels(in: revealedCG), 5000, "揭开剧透后必须正常绘出原图内容")

        maskStore.toggle(contentKey: "spoiler-pixel-test", maskIndex: 0)
        let rehiddenCG = try renderSpoilerImage()
        XCTAssertEqual(countVividRedPixels(in: rehiddenCG), 0, "从同组文字重新收起遮罩后图片必须同步重新遮蔽")

        // 3. 单张加载失败的剧透图：未揭开前保持遮罩块（不暴露紧凑失败条），揭开后才转为 BBCodeFailedImageBar。
        let failedKey = "https://example.com/failed-spoiler.png"
        let failedCache = BBCodeImageAspectRatioCache()
        failedCache.recordFailure(forKey: failedKey)
        let failedMaskStore = BBCodeMaskRevealStore()

        func renderFailedSpoiler() throws -> CGImage {
            let view = BBCodeView(
                source: "[mask][img]\(failedKey)[/img][/mask]",
                contentKey: "failed-spoiler",
                measuredWidth: 320,
                maskStore: failedMaskStore,
                imageAspectCache: failedCache
            )
            .environment(\.chogumiMediaURLResolver, resolver)
            .frame(width: 320)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 1
            return try XCTUnwrap(renderer.cgImage)
        }

        let hiddenFailedHeight = try renderFailedSpoiler().height
        failedMaskStore.setRevealed(true, contentKey: "failed-spoiler", maskIndex: 0)
        let revealedFailedHeight = try renderFailedSpoiler().height
        XCTAssertGreaterThan(hiddenFailedHeight, 150, "未揭开的失败剧透图必须渲染为遮罩格而非失败小条")
        XCTAssertLessThan(revealedFailedHeight, 64, "揭开后单张失败图应收拢为紧凑 BBCodeFailedImageBar")

        // 4. 三档遮罩叠层自适应降级（.full -> .compact -> .iconOnly）与系统符号有效性。
        #if canImport(UIKit)
        XCTAssertNotNil(UIImage(systemName: "eye.slash"))
        #endif
        let stdContext = EnvironmentValues().fontResolutionContext
        XCTAssertEqual(BBCodeMaskedImageMetrics.resolveTier(cellWidth: 300, cellHeight: 200, in: stdContext), .full)
        XCTAssertEqual(BBCodeMaskedImageMetrics.resolveTier(cellWidth: 90, cellHeight: 68, in: stdContext), .compact)
        XCTAssertEqual(BBCodeMaskedImageMetrics.resolveTier(cellWidth: 56, cellHeight: 56, in: stdContext), .iconOnly)
        XCTAssertEqual(BBCodeMaskedImageMetrics.resolveTier(cellWidth: 120, cellHeight: 20, in: stdContext), .iconOnly)
        XCTAssertEqual(BBCodeMaskedImageMetrics.resolveTier(cellWidth: 54, cellHeight: 160, in: stdContext), .iconOnly)
        XCTAssertEqual(BBCodeMaskedImageMetrics.resolveTier(cellWidth: 0, cellHeight: 100, in: stdContext), .iconOnly)
        #if os(iOS)
        var axEnv = EnvironmentValues()
        axEnv.dynamicTypeSize = .accessibility3
        XCTAssertEqual(
            BBCodeMaskedImageMetrics.resolveTier(cellWidth: 90, cellHeight: 68, in: axEnv.fontResolutionContext),
            .iconOnly,
            "大号无障碍字阶下窄格自动降级为纯图标，杜绝两行提示裁切溢出"
        )
        #endif
    }

    // MARK: - 连续混合剧透遮罩（文字 + 小表情 + 大表情 + BMO + 图片零缝隙连续性与零位移揭示）

    @MainActor
    func testMixedTextSmallLargeSmileysAndImagesInsideSingleMaskShareMaskIndexAndCohesiveSpacing() throws {
        let resolver = StubSmileyMediaResolver()
        let imgURL = "https://bgm.tv/pic/cover/l/01.jpg"
        let source = "[mask]文字(bgm38)(bgm101)(musume_06)(bmoCAIAlgEQ)[img]\(imgURL)[/img]后文[/mask]"

        let doc = BBCodeRenderDocument.build(from: source)
        XCTAssertEqual(doc.maskCount, 1, "同一对 [mask]...[/mask] 包裹的图文表情必须分配唯一共享 maskIndex")
        XCTAssertEqual(doc.blocks.count, 3)

        guard case .paragraph(let leadingSegments) = doc.blocks[0],
              leadingSegments.count == 1,
              case .mask(let leadingMask) = leadingSegments.first,
              case .image(let imageItem) = doc.blocks[1],
              case .paragraph(let trailingSegments) = doc.blocks[2],
              trailingSegments.count == 1,
              case .mask(let trailingMask) = trailingSegments.first else {
            return XCTFail("Expected [maskedParagraph, maskedImage, maskedParagraph], got \(doc.blocks)")
        }

        XCTAssertEqual(leadingMask.maskIndex, 0)
        XCTAssertEqual(imageItem.maskIndex, 0)
        XCTAssertEqual(trailingMask.maskIndex, 0)
        XCTAssertEqual(leadingMask.items.count, 5)
        if case .smiley(let smallA) = leadingMask.items[1],
           case .smiley(let smallB) = leadingMask.items[2],
           case .smiley(let largeC) = leadingMask.items[3] {
            XCTAssertEqual(smallA.normalizedCode, "bgm38")
            XCTAssertEqual(smallA.scale, .small)
            XCTAssertEqual(smallB.normalizedCode, "bgm101")
            XCTAssertEqual(smallB.scale, .small)
            XCTAssertEqual(largeC.normalizedCode, "musume_06")
            XCTAssertEqual(largeC.scale, .large)
        } else {
            XCTFail("Expected bgm38, bgm101, musume_06 smileys inside leading mask, got \(leadingMask.items)")
        }

        let aspectCache = BBCodeImageAspectRatioCache()
        aspectCache.record(naturalSize: CGSize(width: 240, height: 120), isVector: false, forKey: imgURL)
        let maskStore = BBCodeMaskRevealStore()

        func renderMixed(source text: String, key: String) throws -> CGImage {
            let view = BBCodeView(
                source: text,
                contentKey: key,
                readingRole: .article,
                measuredWidth: 320,
                maskStore: maskStore,
                imageAspectCache: aspectCache
            )
            .environment(\.chogumiMediaURLResolver, resolver)
            .environment(\.colorScheme, .light)
            .frame(width: 320, alignment: .leading)
            .background(Color.white)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            return try XCTUnwrap(renderer.cgImage)
        }

        let hiddenMixed = try renderMixed(source: source, key: "mixed-mask-img")
        maskStore.toggle(contentKey: "mixed-mask-img", maskIndex: 0)
        XCTAssertTrue(maskStore.isRevealed(contentKey: "mixed-mask-img", maskIndex: 0))
        XCTAssertFalse(
            imageItem.isHiddenByMask(
                revealSpoilers: false,
                revealedIndices: maskStore.revealedIndices(for: "mixed-mask-img")
            )
        )
        let revealedMixed = try renderMixed(source: source, key: "mixed-mask-img")

        XCTAssertEqual(hiddenMixed.width, revealedMixed.width, "点开混合图文遮罩前后宽度必须 0px 零变化")
        XCTAssertEqual(hiddenMixed.height, revealedMixed.height, "点开混合图文遮罩前后高度必须 0px 零变化")

        // 同一 [mask] 内拆分出的图文块间距必须紧凑衔接（4pt），显著小于独立段落与普通图片块的 16pt 富块间距
        let separateMasksSource = "[mask]文字(bgm38)(bgm101)(musume_06)(bmoCAIAlgEQ)[/mask][img]\(imgURL)[/img][mask]后文[/mask]"
        let separateRendered = try renderMixed(source: separateMasksSource, key: "separate-mask-img")
        XCTAssertLessThanOrEqual(
            hiddenMixed.height,
            separateRendered.height - 40,
            "同一 [mask] 内连续图文块必须采用紧凑衔接间距而非 16pt 独立富块大留白（hiddenMixed=\(hiddenMixed.height)px vs separate=\(separateRendered.height)px）"
        )
    }

    @MainActor
    func testHiddenMixedMaskRendersContinuousZeroGapStripAcrossTextSmallAndLargeSmileysWithZeroRevealShift() throws {
        let resolver = StubSmileyMediaResolver()
        let greenPNG = try makeSolidColorPNGData(width: 48, height: 48, red: 0, green: 220, blue: 40)
        let bluePNG = try makeSolidColorPNGData(width: 96, height: 96, red: 0, green: 80, blue: 255)
        let decodedGreen = try XCTUnwrap(DecodedImage.decode(data: greenPNG, maxPixelSize: nil))
        let decodedBlue = try XCTUnwrap(DecodedImage.decode(data: bluePNG, maxPixelSize: nil))

        let cachedCodes: [(String, DecodedImage, Data)] = [
            ("bgm38", decodedGreen, greenPNG),
            ("bgm101", decodedGreen, greenPNG),
            ("bgm124", decodedGreen, greenPNG),
            ("musume_06", decodedBlue, bluePNG),
            ("blake_06", decodedBlue, bluePNG),
        ]
        var cachedURLs: [(URL, Int?)] = []
        for (code, decoded, rawData) in cachedCodes {
            let run = BBCodeSmileyRun(rawCode: code)
            let url = try XCTUnwrap(run.normalizedCode.flatMap { resolver.smileyURL(code: $0) })
            let box = BBCodeSmileyMetrics.size(for: run.scale, widthRatio: run.widthRatio, baseFontSize: 17)
            let maxPx = Int(ceil(max(box.width, box.height) * 3))
            let fp = SourceDataFingerprint.compute(rawData)
            DecodedImageMemoryCache.shared.store(decoded, sourceFingerprint: fp, for: url, maxPixelSize: nil)
            DecodedImageMemoryCache.shared.store(decoded, sourceFingerprint: fp, for: url, maxPixelSize: maxPx)
            cachedURLs.append((url, nil))
            cachedURLs.append((url, maxPx))
        }
        defer {
            for (url, maxPx) in cachedURLs {
                DecodedImageMemoryCache.shared.remove(for: url, maxPixelSize: maxPx)
            }
        }

        func rgbaBuffer(of image: CGImage) throws -> [UInt8] {
            var buffer = [UInt8](repeating: 255, count: image.width * image.height * 4)
            guard let ctx = CGContext(
                data: &buffer,
                width: image.width,
                height: image.height,
                bitsPerComponent: 8,
                bytesPerRow: image.width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else {
                throw NSError(domain: "BBCodeViewTests", code: 20)
            }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return buffer
        }

        func countVividGreenPixels(in buffer: [UInt8]) -> Int {
            var count = 0
            for off in stride(from: 0, to: buffer.count, by: 4) {
                if Int(buffer[off + 1]) > 170 && Int(buffer[off]) < 60 && Int(buffer[off + 2]) < 90 {
                    count += 1
                }
            }
            return count
        }

        func countVividBluePixels(in buffer: [UInt8]) -> Int {
            var count = 0
            for off in stride(from: 0, to: buffer.count, by: 4) {
                if Int(buffer[off + 2]) > 190 && Int(buffer[off]) < 60 && Int(buffer[off + 1]) < 130 {
                    count += 1
                }
            }
            return count
        }

        func maskBounds(in buffer: [UInt8], width: Int, height: Int) -> (minX: Int, maxX: Int, minY: Int, maxY: Int)? {
            var minX = width
            var maxX = -1
            var minY = height
            var maxY = -1
            for y in 0..<height {
                for x in 0..<width {
                    let off = (y * width + x) * 4
                    let lum = (Int(buffer[off]) + Int(buffer[off + 1]) + Int(buffer[off + 2])) / 3
                    if lum < 235 {
                        if x < minX { minX = x }
                        if x > maxX { maxX = x }
                        if y < minY { minY = y }
                        if y > maxY { maxY = y }
                    }
                }
            }
            guard maxX >= minX, maxY >= minY else { return nil }
            return (minX, maxX, minY, maxY)
        }

        func gapColumnsInBand(
            buffer: [UInt8],
            width: Int,
            xRange: Range<Int>,
            y: Int
        ) -> [Int] {
            var gaps: [Int] = []
            for x in xRange {
                let off = (y * width + x) * 4
                let lum = (Int(buffer[off]) + Int(buffer[off + 1]) + Int(buffer[off + 2])) / 3
                // 浅色画布下 bbCodeMaskFill 亮度约 84（0.33 * 255）；任何 > 110 的像素即代表漏出白底间隙或半透明接缝
                if lum > 110 {
                    gaps.append(x)
                }
            }
            return gaps
        }

        let singleLineCases: [(id: String, source: String)] = [
            ("text-small-small-text", "[mask]测试(bgm38)(bgm101)结尾[/mask]"),
            ("text-small-large-bmo-text", "[mask]前文(bgm38)(bgm124)(musume_06)(bmoCAIAlgEQ)后文[/mask]"),
            ("consecutive-small-smileys", "[mask](bgm38)(bgm38)(bgm38)[/mask]"),
            ("spaced-mixed-smileys", "[mask](bgm38) (musume_06) (blake_06)[/mask]"),
        ]

        for scale in [CGFloat(2), CGFloat(3)] {
            for sample in singleLineCases {
                let maskStore = BBCodeMaskRevealStore()
                let contentKey = "cont-\(sample.id)-\(Int(scale))x"
                let containerWidth: CGFloat = 360

                func renderCurrent() throws -> CGImage {
                    let view = BBCodeView(
                        source: sample.source,
                        contentKey: contentKey,
                        textSize: .standard,
                        readingRole: .comment,
                        foregroundColor: .black,
                        measuredWidth: containerWidth,
                        maskStore: maskStore
                    )
                    .environment(\.chogumiMediaURLResolver, resolver)
                    .environment(\.colorScheme, .light)
                    .frame(width: containerWidth, alignment: .leading)
                    .background(Color.white)
                    let renderer = ImageRenderer(content: view)
                    renderer.scale = scale
                    return try XCTUnwrap(renderer.cgImage)
                }

                let hiddenImage = try renderCurrent()
                let hiddenBuf = try rgbaBuffer(of: hiddenImage)
                XCTAssertEqual(
                    countVividGreenPixels(in: hiddenBuf) + countVividBluePixels(in: hiddenBuf),
                    0,
                    "[\(sample.id) @\(Int(scale))x] 未揭开剧透不得泄露任何彩绘表情像素"
                )

                let bounds = try XCTUnwrap(maskBounds(in: hiddenBuf, width: hiddenImage.width, height: hiddenImage.height))
                let cornerInset = Int(ceil(4 * scale))
                let scanRange = (bounds.minX + cornerInset)..<max(bounds.minX + cornerInset + 1, bounds.maxX - cornerInset)
                XCTAssertGreaterThan(scanRange.count, Int(20 * scale), "[\(sample.id) @\(Int(scale))x] 遮罩扫描带宽度异常偏小")

                let midY = (bounds.minY + bounds.maxY) / 2
                let lowerBandY = max(bounds.minY + cornerInset, bounds.maxY - Int(round(8 * scale)))
                let midGaps = gapColumnsInBand(buffer: hiddenBuf, width: hiddenImage.width, xRange: scanRange, y: midY)
                let lowerGaps = gapColumnsInBand(buffer: hiddenBuf, width: hiddenImage.width, xRange: scanRange, y: lowerBandY)

                XCTAssertEqual(
                    midGaps,
                    [],
                    "[\(sample.id) @\(Int(scale))x] 遮罩中轴扫描线 y=\(midY) 存在断裂/白底空格列：\(midGaps)"
                )
                XCTAssertEqual(
                    lowerGaps,
                    [],
                    "[\(sample.id) @\(Int(scale))x] 遮罩基线扫描线 y=\(lowerBandY) 存在断裂/白底空格列：\(lowerGaps)"
                )

                // 点击揭示后：表情像素正常绘出，且整段宽高 0.0pt（0px）零跳动
                maskStore.toggle(contentKey: contentKey, maskIndex: 0)
                let revealedImage = try renderCurrent()
                let revealedBuf = try rgbaBuffer(of: revealedImage)
                XCTAssertGreaterThan(
                    countVividGreenPixels(in: revealedBuf) + countVividBluePixels(in: revealedBuf),
                    Int(40 * scale * scale),
                    "[\(sample.id) @\(Int(scale))x] 揭开后必须正常绘出大小表情像素"
                )
                XCTAssertEqual(
                    hiddenImage.width,
                    revealedImage.width,
                    "[\(sample.id) @\(Int(scale))x] 揭开前后渲染宽度必须 0px 恒等"
                )
                XCTAssertEqual(
                    hiddenImage.height,
                    revealedImage.height,
                    "[\(sample.id) @\(Int(scale))x] 揭开前后渲染高度必须 0px 恒等"
                )
            }
        }

        // 相邻独立遮罩 [mask]甲(bgm38)[/mask][mask](musume_06)乙[/mask]：仅揭开第 0 组时，第 1 组大表情必须保持零泄露
        let pairStore = BBCodeMaskRevealStore()
        func renderPair() throws -> CGImage {
            let view = BBCodeView(
                source: "[mask]甲(bgm38)[/mask][mask](musume_06)乙[/mask]",
                contentKey: "adjacent-masks",
                measuredWidth: 320,
                maskStore: pairStore
            )
            .environment(\.chogumiMediaURLResolver, resolver)
            .environment(\.colorScheme, .light)
            .frame(width: 320, alignment: .leading)
            .background(Color.white)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            return try XCTUnwrap(renderer.cgImage)
        }
        let pairBothHidden = try renderPair()
        pairStore.setRevealed(true, contentKey: "adjacent-masks", maskIndex: 0)
        let pairFirstRevealed = try renderPair()
        let pairFirstBuf = try rgbaBuffer(of: pairFirstRevealed)
        XCTAssertGreaterThan(countVividGreenPixels(in: pairFirstBuf), 50, "揭开第 0 组后应显示小表情绿像素")
        XCTAssertEqual(countVividBluePixels(in: pairFirstBuf), 0, "未揭开的第 1 组大表情蓝像素必须 0px 零泄露")
        XCTAssertEqual(pairBothHidden.width, pairFirstRevealed.width)
        XCTAssertEqual(pairBothHidden.height, pairFirstRevealed.height)

        // 跨行折行的混合剧透 + 私信自适应宽度气泡（expandsToFullWidth: false）：逐行连续无断裂且揭开前后 0px 恒等
        let multilineStore = BBCodeMaskRevealStore()
        let multilineSource = "[mask]这是一段跨行剧透前文(bgm38)继续延伸到第二行的剧透正文(musume_06)第二行结尾文字[/mask]"
        func renderMultiline() throws -> CGImage {
            let view = BBCodeView(
                source: multilineSource,
                contentKey: "multiline-mixed-mask",
                measuredWidth: 230,
                maskStore: multilineStore
            )
            .environment(\.chogumiMediaURLResolver, resolver)
            .environment(\.colorScheme, .light)
            .frame(width: 230, alignment: .leading)
            .background(Color.white)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            return try XCTUnwrap(renderer.cgImage)
        }
        let multiHidden = try renderMultiline()
        let multiHiddenBuf = try rgbaBuffer(of: multiHidden)
        XCTAssertEqual(countVividGreenPixels(in: multiHiddenBuf) + countVividBluePixels(in: multiHiddenBuf), 0)
        // 自动识别每一条折行后的遮罩行纵向区间，逐行扫描其中轴带确认零白底空格
        var rowYSpans: [Range<Int>] = []
        var activeRowStart: Int?
        for y in 0..<multiHidden.height {
            var hasMaskPixelOnRow = false
            for x in 0..<multiHidden.width {
                let off = (y * multiHidden.width + x) * 4
                let lum = (Int(multiHiddenBuf[off]) + Int(multiHiddenBuf[off + 1]) + Int(multiHiddenBuf[off + 2])) / 3
                if lum < 200 {
                    hasMaskPixelOnRow = true
                    break
                }
            }
            if hasMaskPixelOnRow {
                if activeRowStart == nil { activeRowStart = y }
            } else if let start = activeRowStart {
                if y - start >= 16 {
                    rowYSpans.append(start..<y)
                }
                activeRowStart = nil
            }
        }
        if let start = activeRowStart, multiHidden.height - start >= 16 {
            rowYSpans.append(start..<multiHidden.height)
        }
        XCTAssertGreaterThanOrEqual(rowYSpans.count, 2, "跨行混合剧透应自然折为至少 2 条独立视觉遮罩行")
        for rowSpan in rowYSpans {
            let rowSampleY = (rowSpan.lowerBound + rowSpan.upperBound) / 2
            var rowMinX = multiHidden.width
            var rowMaxX = -1
            for x in 0..<multiHidden.width {
                let off = (rowSampleY * multiHidden.width + x) * 4
                let lum = (Int(multiHiddenBuf[off]) + Int(multiHiddenBuf[off + 1]) + Int(multiHiddenBuf[off + 2])) / 3
                if lum < 120 {
                    if x < rowMinX { rowMinX = x }
                    if x > rowMaxX { rowMaxX = x }
                }
            }
            XCTAssertGreaterThan(rowMaxX - rowMinX, 20, "跨行剧透扫描行 y=\(rowSampleY) 应命中遮罩带")
            if rowMaxX - rowMinX > 16 {
                let rowGaps = gapColumnsInBand(
                    buffer: multiHiddenBuf,
                    width: multiHidden.width,
                    xRange: (rowMinX + 6)..<max(rowMinX + 7, rowMaxX - 6),
                    y: rowSampleY
                )
                XCTAssertEqual(rowGaps, [], "跨行混合剧透在 y=\(rowSampleY) 不得存在白底空格列：\(rowGaps)")
            }
        }
        multilineStore.toggle(contentKey: "multiline-mixed-mask", maskIndex: 0)
        let multiRevealed = try renderMultiline()
        XCTAssertEqual(multiHidden.width, multiRevealed.width)
        XCTAssertEqual(multiHidden.height, multiRevealed.height)

        // 私信紧凑气泡（expandsToFullWidth: false，无预设 measuredWidth）：连续无空格且揭开前后 0px 恒等
        let bubbleStore = BBCodeMaskRevealStore()
        func renderBubble() throws -> CGImage {
            let view = BBCodeView(
                source: "[mask]私信(bgm38)(bgm101)剧透[/mask]",
                contentKey: "bubble-mixed-mask",
                readingRole: .compact,
                expandsToFullWidth: false,
                maskStore: bubbleStore
            )
            .environment(\.chogumiMediaURLResolver, resolver)
            .environment(\.colorScheme, .light)
            .background(Color.white)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            return try XCTUnwrap(renderer.cgImage)
        }
        let bubbleHidden = try renderBubble()
        let bubbleHiddenBuf = try rgbaBuffer(of: bubbleHidden)
        let bubbleBounds = try XCTUnwrap(
            maskBounds(in: bubbleHiddenBuf, width: bubbleHidden.width, height: bubbleHidden.height)
        )
        let bubbleGaps = gapColumnsInBand(
            buffer: bubbleHiddenBuf,
            width: bubbleHidden.width,
            xRange: (bubbleBounds.minX + 8)..<max(bubbleBounds.minX + 9, bubbleBounds.maxX - 8),
            y: (bubbleBounds.minY + bubbleBounds.maxY) / 2
        )
        XCTAssertEqual(bubbleGaps, [], "自适应气泡内混合剧透不得有白底间隙")
        bubbleStore.toggle(contentKey: "bubble-mixed-mask", maskIndex: 0)
        let bubbleRevealed = try renderBubble()
        XCTAssertEqual(bubbleHidden.width, bubbleRevealed.width)
        XCTAssertEqual(bubbleHidden.height, bubbleRevealed.height)
    }

    // MARK: - 混排表情纯文本尾段合并、CoreText Tracking 度量与防右缘溢出折行

    @MainActor
    func testMixedSmileyParagraphCoalescesPureTextTailUsesTrackingAndRespectsHardNewlines() throws {
        func flattenSegments(_ segments: [BBCodeInlineSegment]) -> String {
            segments.map { segment -> String in
                switch segment {
                case .text(let run):
                    return run.text
                case .smiley(let run):
                    return run.fallbackText
                case .mask(let mask):
                    return mask.items.map { item -> String in
                        switch item {
                        case .text(let run): return run.text
                        case .smiley(let run): return run.fallbackText
                        }
                    }.joined()
                }
            }.joined()
        }

        func flattenBlocks(_ blocks: [BBCodeInlineLineBreaker.LayoutBlock]) -> String {
            blocks.map { block -> String in
                switch block {
                case .blankLine:
                    return "\n"
                case .pureText(let segs, _):
                    return flattenSegments(segs)
                case .smileyLine(let tokens):
                    return tokens.map { token -> String in
                        switch token {
                        case .smiley(let run, _):
                            return run.fallbackText
                        case .inlineSegments(let segs):
                            return flattenSegments(segs)
                        }
                    }.joined()
                }
            }.joined()
        }

        let context = EnvironmentValues().fontResolutionContext
        let tracking = ChogumiReadingMetrics.bodyTracking(for: .comment)

        // 1. CoreText 测量必须使用 kCTTrackingAttributeName（而非覆写字偶距表的 kCTKernAttributeName）。
        let ctFont = BBCodeTypography.measurementCTFont(
            for: BBCodeInlineStyle(),
            textSize: .large,
            in: context
        )
        let trackedAttrs = BBCodeInlineLineBreaker.measuredTextAttributes(font: ctFont, tracking: tracking)
        let trackingValue = try XCTUnwrap(
            trackedAttrs[NSAttributedString.Key(kCTTrackingAttributeName as String)] as? NSNumber
        )
        XCTAssertEqual(trackingValue.doubleValue, Double(tracking), accuracy: 1e-6)
        XCTAssertNil(trackedAttrs[NSAttributedString.Key(kCTKernAttributeName as String)])

        let zeroTrackedAttrs = BBCodeInlineLineBreaker.measuredTextAttributes(font: ctFont, tracking: 0)
        XCTAssertNil(zeroTrackedAttrs[NSAttributedString.Key(kCTTrackingAttributeName as String)])
        XCTAssertNil(zeroTrackedAttrs[NSAttributedString.Key(kCTKernAttributeName as String)])

        // 2. 真实中英 + 大/小表情长段：表情所在行之后的长纯文本必须合并为单个 .pureText 块交由 TextKit 2 原生折行。
        let floorText = "效率好高(musume_06)目前修改的地方用的挺顺手的，但是好像又有新bug了(bgm38)不知道为什么有时候回复话题页面打开后点击叉号退出后会不停留在点击回复的楼层，而是会跳到其他楼层。而且在这个帖子里面打字的时候会卡卡的顿顿的，不知道是不是字数太多的原因，弄了半天在别的帖子里面也没法复现。最后就是从通知里跳转的楼层不是回复的楼层而是不相关的楼层"
        let floorDoc = BBCodeRenderDocument.build(from: floorText)
        guard case .paragraph(let floorSegments) = floorDoc.blocks.first else {
            return XCTFail("Expected single paragraph block for mixed smiley floor")
        }

        for textSize in [ReadingTextSize.small, .standard, .large] {
            let blocks = BBCodeInlineLineBreaker.layoutBlocks(
                segments: floorSegments,
                maxWidth: 324,
                textSize: textSize,
                tracking: tracking,
                fontContext: context,
                isRenderableSmiley: { $0.normalizedCode != nil }
            )

            let smileyLineIndices = blocks.indices.filter { index in
                if case .smileyLine(let tokens) = blocks[index] {
                    XCTAssertTrue(
                        tokens.contains {
                            if case .smiley = $0 { return true }
                            return false
                        },
                        "Every .smileyLine must contain at least one renderable smiley"
                    )
                    return true
                }
                return false
            }
            XCTAssertFalse(smileyLineIndices.isEmpty)
            let lastSmileyIndex = try XCTUnwrap(smileyLineIndices.last)
            let trailingBlocks = Array(blocks[(lastSmileyIndex + 1)...])
            XCTAssertEqual(
                trailingBlocks.count,
                1,
                "[\(textSize)] 表情行后的多行纯文本必须合并为单个原生 Text 块，禁止逐行硬切"
            )
            if case .pureText(let tailSegments, let tailMaxLines) = trailingBlocks.first {
                XCTAssertNil(tailMaxLines)
                let tailText = flattenSegments(tailSegments)
                XCTAssertTrue(
                    tailText.contains("不停留在点击回复的楼层，而是会跳到其他楼层。而且在这个帖子里面打字的时候会卡卡的顿顿的")
                )
                XCTAssertTrue(tailText.hasSuffix("而是不相关的楼层"))
                XCTAssertFalse(tailText.contains("\n"))
            } else {
                XCTFail("[\(textSize)] Expected trailing .pureText block, got \(trailingBlocks)")
            }
            XCTAssertEqual(flattenBlocks(blocks), floorText)

            // 折叠至 6 行时，表情行后同样保持单个携带剩余 lineLimit 的 .pureText 块。
            let collapsedBlocks = BBCodeInlineLineBreaker.layoutBlocks(
                segments: floorSegments,
                maxWidth: 324,
                textSize: textSize,
                tracking: tracking,
                maxLines: 6,
                fontContext: context,
                isRenderableSmiley: { $0.normalizedCode != nil }
            )
            let collapsedSmileyCount = collapsedBlocks.filter {
                if case .smileyLine = $0 { return true }
                return false
            }.count
            XCTAssertGreaterThanOrEqual(collapsedSmileyCount, 1)
            XCTAssertLessThan(collapsedSmileyCount, 6)
            if case .pureText(_, let tailCap) = collapsedBlocks.last {
                XCTAssertEqual(tailCap, 6 - collapsedSmileyCount)
            } else {
                XCTFail("[\(textSize)] Expected collapsed trailing .pureText with remaining line cap")
            }
        }

        // 3. 显式硬换行与空行在纯文本合并时必须完整保留。
        let singleNewlineSource = "首行纯文本\n(bgm38) 后文很长很长很长很长很长很长用来验证尾段纯文本合并\n下一硬换行\n末行"
        let singleNewlineDoc = BBCodeRenderDocument.build(from: singleNewlineSource)
        guard case .paragraph(let singleNewlineSegments) = singleNewlineDoc.blocks.first else {
            return XCTFail("Expected paragraph block")
        }
        let singleNewlineBlocks = BBCodeInlineLineBreaker.layoutBlocks(
            segments: singleNewlineSegments,
            maxWidth: 180,
            textSize: .standard,
            tracking: tracking,
            fontContext: context,
            isRenderableSmiley: { $0.normalizedCode != nil }
        )
        XCTAssertEqual(singleNewlineBlocks.count, 3)
        if case .pureText(let leadSegs, _) = singleNewlineBlocks[0],
           case .smileyLine = singleNewlineBlocks[1],
           case .pureText(let tailSegs, _) = singleNewlineBlocks[2] {
            XCTAssertEqual(flattenSegments(leadSegs), "首行纯文本")
            XCTAssertTrue(flattenSegments(tailSegs).hasSuffix("\n下一硬换行\n末行"))
        } else {
            XCTFail("Expected [.pureText, .smileyLine, .pureText], got \(singleNewlineBlocks)")
        }

        let explicitBlankSegments: [BBCodeInlineSegment] = [
            .text(BBCodeTextRun(text: "首行纯文本\n\n", style: BBCodeInlineStyle())),
            .smiley(BBCodeSmileyRun(rawCode: "bgm38")),
            .text(BBCodeTextRun(text: " 后文很长很长很长很长很长很长用来验证尾段纯文本合并\n下一硬换行\n\n末行", style: BBCodeInlineStyle())),
        ]
        let explicitBlankBlocks = BBCodeInlineLineBreaker.layoutBlocks(
            segments: explicitBlankSegments,
            maxWidth: 180,
            textSize: .standard,
            tracking: tracking,
            fontContext: context,
            isRenderableSmiley: { $0.normalizedCode != nil }
        )
        XCTAssertEqual(explicitBlankBlocks.count, 4)
        if case .pureText(let leadSegs, _) = explicitBlankBlocks[0],
           case .blankLine = explicitBlankBlocks[1],
           case .smileyLine = explicitBlankBlocks[2],
           case .pureText(let tailSegs, _) = explicitBlankBlocks[3] {
            XCTAssertEqual(flattenSegments(leadSegs), "首行纯文本")
            XCTAssertTrue(flattenSegments(tailSegs).hasSuffix("\n下一硬换行\n\n末行"))
        } else {
            XCTFail("Expected [.pureText, .blankLine, .smileyLine, .pureText], got \(explicitBlankBlocks)")
        }

        // 4. 表情前的多行纯文本前缀同样合并为单个 .pureText 块且字符零丢失。
        let prefixSource = "这是一段足够折成多行的前置中文正文内容用来验证表情之前的多行纯文本也会合并为一个连续原生文本块再衔接结尾表情(bgm38)"
        let prefixDoc = BBCodeRenderDocument.build(from: prefixSource)
        guard case .paragraph(let prefixSegments) = prefixDoc.blocks.first else {
            return XCTFail("Expected paragraph block")
        }
        let prefixBlocks = BBCodeInlineLineBreaker.layoutBlocks(
            segments: prefixSegments,
            maxWidth: 150,
            textSize: .standard,
            tracking: tracking,
            fontContext: context,
            isRenderableSmiley: { $0.normalizedCode != nil }
        )
        XCTAssertEqual(prefixBlocks.count, 2)
        if case .pureText = prefixBlocks[0], case .smileyLine = prefixBlocks[1] {
            XCTAssertEqual(flattenBlocks(prefixBlocks), prefixSource)
        } else {
            XCTFail("Expected coalesced [.pureText, .smileyLine], got \(prefixBlocks)")
        }

        // 5. 行内 [mask] 包裹混排表情与纯文本尾段时，分块结构与未遮罩正文完全一致。
        let plainMaskSample = "效率好高(musume_06)目前修改的地方用的挺顺手的，但是好像又有新bug了(bgm38)不知道为什么有时候回复话题页面打开后点击叉号退出后会不停留在点击回复的楼层"
        let maskedSample = "[mask]\(plainMaskSample)[/mask]"
        let plainMaskDoc = BBCodeRenderDocument.build(from: plainMaskSample)
        let maskedSampleDoc = BBCodeRenderDocument.build(from: maskedSample)
        guard case .paragraph(let plainMaskSegs) = plainMaskDoc.blocks.first,
              case .paragraph(let maskedSampleSegs) = maskedSampleDoc.blocks.first else {
            return XCTFail("Expected paragraph blocks")
        }
        let plainBlocks = BBCodeInlineLineBreaker.layoutBlocks(
            segments: plainMaskSegs,
            maxWidth: 324,
            textSize: .large,
            tracking: tracking,
            fontContext: context,
            isRenderableSmiley: { $0.normalizedCode != nil }
        )
        let maskedBlocks = BBCodeInlineLineBreaker.layoutBlocks(
            segments: maskedSampleSegs,
            maxWidth: 324,
            textSize: .large,
            tracking: tracking,
            fontContext: context,
            isRenderableSmiley: { $0.normalizedCode != nil }
        )
        XCTAssertEqual(maskedBlocks.count, plainBlocks.count)
        XCTAssertEqual(flattenBlocks(maskedBlocks), flattenBlocks(plainBlocks))
    }

    @MainActor
    func testInlineFlowOverflowWrappingPreventsRightEdgeClippingAndAlignsMaskBackdropSlots() throws {
        // 1. 确定性几何校验：超出剩余行宽的尾随文本 token 必须折至次子行，零右缘溢出，且每个遮罩子行都获得独立且精确对齐的遮罩带。
        let maxWidth: CGFloat = 320
        let overflowInputs: [BBCodeInlineFlowPlanner.ItemInput] = [
            BBCodeInlineFlowPlanner.ItemInput(size: CGSize(width: 266, height: 24), maskIndex: 0),
            BBCodeInlineFlowPlanner.ItemInput(size: CGSize(width: 30, height: 28), maskIndex: 0),
            BBCodeInlineFlowPlanner.ItemInput(size: CGSize(width: 42, height: 24), maskIndex: 0),
        ]
        for alignment in [HorizontalAlignment.leading, .center, .trailing] {
            let plan = BBCodeInlineFlowPlanner.layout(
                items: overflowInputs,
                maxWidth: maxWidth,
                horizontalSpacing: 0,
                lineSpacing: 6,
                alignment: alignment,
                expandsToFullWidth: true
            )
            XCTAssertEqual(plan.rowCount, 2, "Overflowing trailing token must wrap onto a second sub-row")
            XCTAssertEqual(plan.placedItems.count, 3)
            for placed in plan.placedItems {
                XCTAssertGreaterThanOrEqual(placed.frame.minX, 0)
                XCTAssertLessThanOrEqual(
                    placed.frame.maxX,
                    maxWidth + BBCodeInlineFlowPlanner.wrapTolerance,
                    "No wrapped token may overflow past maxWidth"
                )
            }
            let spans = try XCTUnwrap(plan.maskSpans[0])
            XCTAssertEqual(spans.count, 2, "Wrapped masked line must emit one unified backdrop rect per sub-row")
            XCTAssertEqual(spans[0], plan.placedItems[0].frame.union(plan.placedItems[1].frame))
            XCTAssertEqual(spans[1], plan.placedItems[2].frame)
            if alignment == .leading {
                XCTAssertEqual(plan.placedItems[2].frame.minX, 0, accuracy: 0.01)
                XCTAssertEqual(plan.placedItems[2].frame.minY, 34, accuracy: 0.01)
            }
        }

        let maskedTokens: [BBCodeParagraphView.FlowToken] = [
            .inlineSegments([.mask(BBCodeMaskRun(maskIndex: 0, items: [.text(BBCodeTextRun(text: "顺手的，但是好像又有新bug了", style: BBCodeInlineStyle()))]))]),
            .smiley(BBCodeSmileyRun(rawCode: "bgm38"), maskIndex: 0),
            .inlineSegments([.mask(BBCodeMaskRun(maskIndex: 0, items: [.text(BBCodeTextRun(text: "不知", style: BBCodeInlineStyle()))]))]),
        ]
        let backdropSlots = BBCodeParagraphView.maskBackdropSlots(for: maskedTokens)
        XCTAssertEqual(
            backdropSlots.filter { $0.maskIndex == 0 }.count,
            3,
            "maskBackdropSlots must reserve wrap-aware slots so every wrapped masked sub-row renders its backdrop"
        )

        // 2. 端到端像素校验：真实中英 + 大小表情长楼层与遮罩长段在未裁切宽画布内渲染，列宽右缘外必须 0px 零溢出，且剧透揭开前后 0px 零跳动。
        let resolver = StubSmileyMediaResolver()
        let greenPNG = try makeSolidColorPNGData(width: 48, height: 48, red: 0, green: 210, blue: 40)
        let bluePNG = try makeSolidColorPNGData(width: 96, height: 96, red: 0, green: 80, blue: 255)
        let decodedGreen = try XCTUnwrap(DecodedImage.decode(data: greenPNG, maxPixelSize: nil))
        let decodedBlue = try XCTUnwrap(DecodedImage.decode(data: bluePNG, maxPixelSize: nil))
        let largeBaseFont = BBCodeTypography.resolvedBasePointSize(
            for: .large,
            in: EnvironmentValues().fontResolutionContext
        )

        var cachedEntries: [(URL, Int?)] = []
        for (code, decoded, rawData) in [
            ("bgm38", decodedGreen, greenPNG),
            ("musume_06", decodedBlue, bluePNG),
        ] {
            let run = BBCodeSmileyRun(rawCode: code)
            let url = try XCTUnwrap(run.normalizedCode.flatMap { resolver.smileyURL(code: $0) })
            let box = BBCodeSmileyMetrics.size(for: run.scale, widthRatio: run.widthRatio, baseFontSize: largeBaseFont)
            let maxPx = Int(ceil(max(box.width, box.height) * 3))
            let fp = SourceDataFingerprint.compute(rawData)
            DecodedImageMemoryCache.shared.store(decoded, sourceFingerprint: fp, for: url, maxPixelSize: nil)
            DecodedImageMemoryCache.shared.store(decoded, sourceFingerprint: fp, for: url, maxPixelSize: maxPx)
            cachedEntries.append((url, nil))
            cachedEntries.append((url, maxPx))
        }
        defer {
            for (url, maxPx) in cachedEntries {
                DecodedImageMemoryCache.shared.remove(for: url, maxPixelSize: maxPx)
            }
        }

        func rgbaPixels(of image: CGImage) throws -> [UInt8] {
            var buffer = [UInt8](repeating: 255, count: image.width * image.height * 4)
            guard let ctx = CGContext(
                data: &buffer,
                width: image.width,
                height: image.height,
                bitsPerComponent: 8,
                bytesPerRow: image.width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else {
                throw NSError(domain: "BBCodeViewTests", code: 31)
            }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return buffer
        }

        func countOverflowPixels(in image: CGImage, columnWidth: CGFloat, scale: CGFloat) throws -> Int {
            let buffer = try rgbaPixels(of: image)
            let gutterStartX = Int(ceil(columnWidth * scale)) + 2
            guard gutterStartX < image.width else { return 0 }
            var overflow = 0
            for y in 0..<image.height {
                for x in gutterStartX..<image.width {
                    let off = (y * image.width + x) * 4
                    let r = Int(buffer[off])
                    let g = Int(buffer[off + 1])
                    let b = Int(buffer[off + 2])
                    if r < 245 || g < 245 || b < 245 {
                        overflow += 1
                    }
                }
            }
            return overflow
        }

        let columnWidth: CGFloat = 326
        let canvasWidth: CGFloat = columnWidth + 60
        let scale: CGFloat = 2
        let floorSource = "效率好高(musume_06)目前修改的地方用的挺顺手的，但是好像又有新bug了(bgm38)不知道为什么有时候回复话题页面打开后点击叉号退出后会不停留在点击回复的楼层，而是会跳到其他楼层。而且在这个帖子里面打字的时候会卡卡的顿顿的，不知道是不是字数太多的原因，弄了半天在别的帖子里面也没法复现。最后就是从通知里跳转的楼层不是回复的楼层而是不相关的楼层"

        func renderUnclipped(source: String, key: String, maskStore: BBCodeMaskRevealStore) throws -> CGImage {
            let host = HStack(alignment: .top, spacing: 0) {
                BBCodeView(
                    source: source,
                    contentKey: key,
                    textSize: .large,
                    readingRole: .comment,
                    foregroundColor: .black,
                    measuredWidth: columnWidth,
                    maskStore: maskStore
                )
                .environment(\.chogumiMediaURLResolver, resolver)
                .environment(\.colorScheme, .light)
                .frame(width: columnWidth, alignment: .leading)
                Spacer(minLength: 0)
            }
            .frame(width: canvasWidth, alignment: .leading)
            .background(Color.white)
            let renderer = ImageRenderer(content: host)
            renderer.scale = scale
            return try XCTUnwrap(renderer.cgImage)
        }

        let floorImg = try renderUnclipped(source: floorSource, key: "mixed-wrap-floor", maskStore: BBCodeMaskRevealStore())
        XCTAssertEqual(
            try countOverflowPixels(in: floorImg, columnWidth: columnWidth, scale: scale),
            0,
            "混排大小表情与中英正文不得有任何像素溢出列宽右缘"
        )

        let maskedSource = "[mask]顺手的，但是好像又有新bug了(bgm38)不知道为什么有时候回复话题页面打开后点击叉号退出后会不停留在点击回复的楼层，而是会跳到其他楼层。[/mask]"
        let maskStore = BBCodeMaskRevealStore()
        let hiddenImg = try renderUnclipped(source: maskedSource, key: "mixed-wrap-mask", maskStore: maskStore)
        XCTAssertEqual(
            try countOverflowPixels(in: hiddenImg, columnWidth: columnWidth, scale: scale),
            0,
            "隐藏剧透态混排段落不得有任何像素溢出列宽右缘"
        )
        let hiddenBuf = try rgbaPixels(of: hiddenImg)
        let hiddenGreenCount = stride(from: 0, to: hiddenBuf.count, by: 4).reduce(0) { count, off in
            count + ((Int(hiddenBuf[off + 1]) > 170 && Int(hiddenBuf[off]) < 60 && Int(hiddenBuf[off + 2]) < 90) ? 1 : 0)
        }
        XCTAssertEqual(hiddenGreenCount, 0, "隐藏剧透态不得泄露表情像素")

        maskStore.toggle(contentKey: "mixed-wrap-mask", maskIndex: 0)
        let revealedImg = try renderUnclipped(source: maskedSource, key: "mixed-wrap-mask", maskStore: maskStore)
        XCTAssertEqual(
            try countOverflowPixels(in: revealedImg, columnWidth: columnWidth, scale: scale),
            0,
            "揭开剧透态混排段落不得有任何像素溢出列宽右缘"
        )
        let revealedBuf = try rgbaPixels(of: revealedImg)
        let revealedGreenCount = stride(from: 0, to: revealedBuf.count, by: 4).reduce(0) { count, off in
            count + ((Int(revealedBuf[off + 1]) > 170 && Int(revealedBuf[off]) < 60 && Int(revealedBuf[off + 2]) < 90) ? 1 : 0)
        }
        XCTAssertGreaterThan(revealedGreenCount, 80, "揭开剧透后应正常绘出表情像素")
        XCTAssertEqual(hiddenImg.width, revealedImg.width, "揭开前后混排剧透宽度必须 0px 恒等")
        XCTAssertEqual(hiddenImg.height, revealedImg.height, "揭开前后混排剧透高度必须 0px 恒等")
    }

    private func makeSolidColorPNGData(
        width: Int,
        height: Int,
        red: UInt8,
        green: UInt8,
        blue: UInt8
    ) throws -> Data {
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        for idx in stride(from: 0, to: pixels.count, by: 4) {
            pixels[idx] = red
            pixels[idx + 1] = green
            pixels[idx + 2] = blue
            pixels[idx + 3] = 255
        }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let cgImage = context.makeImage() else {
            throw NSError(domain: "BBCodeViewTests", code: 10)
        }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            throw NSError(domain: "BBCodeViewTests", code: 11)
        }
        CGImageDestinationAddImage(destination, cgImage, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw NSError(domain: "BBCodeViewTests", code: 12)
        }
        return data as Data
    }

    private func hasOpaquePaintedPixels(in image: CGImage) -> Bool {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return false }
        var buffer = [UInt8](repeating: 0, count: width * height * 4)
        guard let context = CGContext(
            data: &buffer,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return false
        }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        for offset in stride(from: 3, to: buffer.count, by: 4) where buffer[offset] > 16 {
            return true
        }
        return false
    }
}
