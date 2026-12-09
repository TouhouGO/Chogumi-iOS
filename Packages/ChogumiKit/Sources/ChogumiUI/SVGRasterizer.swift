import CoreGraphics
import Foundation
import WebKit

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// MARK: - SVG 嗅探、尺寸解析与渲染计划（纯函数，脱离 WebKit 独立可测）

/// SVG 文档基础元数据：严格按 XML/SVG 根标签头嗅探，拒绝 HTML 与恶意实体声明，提取逻辑 CSS 尺寸。
public struct SVGDocumentMetadata: Sendable, Equatable, Hashable {
    /// 单份 SVG 原始字节大小上限（2 MB），防止超大恶意 XML 拖垮主进程与 WebContent 进程。
    public nonisolated static let maxInputBytes: Int = 2 * 1024 * 1024
    /// W3C SVG 规范在缺省 `width`/`height`/`viewBox` 时的默认逻辑尺寸（300×150）。
    public nonisolated static let defaultIntrinsicSize = CGSize(width: 300, height: 150)
    /// 逻辑画布单边安全上限（pt），防止极端属性值导致巨幅离屏画布分配。
    public nonisolated static let maxLogicalDimension: CGFloat = 4096

    private nonisolated static let headerScanLimit: Int = 65_536

    public let intrinsicSize: CGSize
    public let hasExplicitViewBox: Bool
    public let hasXMLNamespace: Bool

    public nonisolated init(
        intrinsicSize: CGSize,
        hasExplicitViewBox: Bool,
        hasXMLNamespace: Bool
    ) {
        self.intrinsicSize = intrinsicSize
        self.hasExplicitViewBox = hasExplicitViewBox
        self.hasXMLNamespace = hasXMLNamespace
    }

    /// 快速判定原始字节是否为合法 SVG 文档（不匹配 HTML、PNG/JPEG 或含 `<!ENTITY` 声明的负载）。
    public nonisolated static func isSVGData(_ data: Data) -> Bool {
        inspect(data) != nil
    }

    /// 嗅探并解析 SVG 根标签元数据；非 SVG、超限、含 `<!ENTITY` 或根标签残缺时返回 `nil`。
    public nonisolated static func inspect(_ data: Data) -> SVGDocumentMetadata? {
        guard !data.isEmpty, data.count <= maxInputBytes else { return nil }
        guard !containsEntityDeclaration(in: data) else { return nil }

        let prefix = data.prefix(headerScanLimit)
        guard let rootTag = extractRootSVGOpeningTag(from: prefix) else {
            return nil
        }

        let attributes = parseAttributes(fromOpeningTag: rootTag)
        let declaredWidth = attributes["width"].flatMap(parseCSSLength)
        let declaredHeight = attributes["height"].flatMap(parseCSSLength)
        let viewBox = attributes["viewbox"].flatMap(parseViewBox)
        let hasNamespace = attributes["xmlns"] != nil

        let rawSize: CGSize
        if let w = declaredWidth, let h = declaredHeight {
            rawSize = CGSize(width: w, height: h)
        } else if let w = declaredWidth, let vb = viewBox {
            rawSize = CGSize(width: w, height: w * vb.height / vb.width)
        } else if let h = declaredHeight, let vb = viewBox {
            rawSize = CGSize(width: h * vb.width / vb.height, height: h)
        } else if let vb = viewBox {
            rawSize = CGSize(width: vb.width, height: vb.height)
        } else if let w = declaredWidth {
            rawSize = CGSize(width: w, height: defaultIntrinsicSize.height)
        } else if let h = declaredHeight {
            rawSize = CGSize(width: defaultIntrinsicSize.width, height: h)
        } else {
            rawSize = defaultIntrinsicSize
        }

        let clamped = clampLogicalSize(rawSize)
        return SVGDocumentMetadata(
            intrinsicSize: clamped,
            hasExplicitViewBox: viewBox != nil,
            hasXMLNamespace: hasNamespace
        )
    }

    /// 规范化 SVG 字节：若根 `<svg>` 标签缺少 `xmlns`，补入标准 SVG 命名空间以便 `<img>` XML 解析器渲染。
    public nonisolated static func normalizedSVGData(_ data: Data, metadata: SVGDocumentMetadata) -> Data {
        guard !metadata.hasXMLNamespace else { return data }
        guard var text = String(data: data, encoding: .utf8) else { return data }
        if let range = text.range(of: "<svg", options: [.caseInsensitive]) {
            text.insert(contentsOf: " xmlns=\"http://www.w3.org/2000/svg\"", at: range.upperBound)
            return Data(text.utf8)
        }
        return data
    }

    /// 离线无外部实体 XML 良构校验：在进入 WebKit 前秒拒残缺 XML 与伪装数据。
    public nonisolated static func isWellFormedXML(_ data: Data) -> Bool {
        guard !data.isEmpty, data.count <= maxInputBytes else { return false }
        guard !containsEntityDeclaration(in: data) else { return false }
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = false
        parser.shouldReportNamespacePrefixes = false
        parser.shouldResolveExternalEntities = false
        return parser.parse()
    }

    // MARK: - Private Parsing Helpers

    private nonisolated static func containsEntityDeclaration(in data: Data) -> Bool {
        // 以 ASCII 大小写无关方式扫描整份字节，彻底阻断内部/外部 XML 实体放大攻击。
        let needle: [UInt8] = Array("<!entity".utf8)
        let count = data.count
        let needleCount = needle.count
        guard count >= needleCount else { return false }
        return data.withUnsafeBytes { rawBuffer -> Bool in
            guard let bytes = rawBuffer.bindMemory(to: UInt8.self).baseAddress else { return false }
            let limit = count - needleCount
            var i = 0
            while i <= limit {
                if bytes[i] == 0x3C && bytes[i + 1] == 0x21 { // "<!"
                    var matched = true
                    for offset in 2..<needleCount {
                        let byte = bytes[i + offset]
                        let lowered = (byte >= 0x41 && byte <= 0x5A) ? (byte + 32) : byte
                        if lowered != needle[offset] {
                            matched = false
                            break
                        }
                    }
                    if matched { return true }
                }
                i += 1
            }
            return false
        }
    }

    private nonisolated static func extractRootSVGOpeningTag(from prefix: Data) -> String? {
        var text = String(decoding: prefix, as: UTF8.self)
        if text.hasPrefix("\u{FEFF}") {
            text.removeFirst()
        }

        let chars = Array(text)
        let count = chars.count
        var index = 0

        func skipWhitespace() {
            while index < count, isASCIIWhitespace(chars[index]) {
                index += 1
            }
        }

        func startsWithCaseInsensitive(_ literal: String, at pos: Int) -> Bool {
            let target = Array(literal)
            guard pos + target.count <= count else { return false }
            for offset in target.indices {
                if chars[pos + offset].lowercased() != String(target[offset]).lowercased() {
                    return false
                }
            }
            return true
        }

        while index < count {
            skipWhitespace()
            guard index < count else { return nil }
            guard chars[index] == "<" else { return nil }

            if startsWithCaseInsensitive("<?", at: index) {
                // XML 处理指令 <?xml ...?>
                var cursor = index + 2
                var closed = false
                while cursor + 1 < count {
                    if chars[cursor] == "?" && chars[cursor + 1] == ">" {
                        index = cursor + 2
                        closed = true
                        break
                    }
                    cursor += 1
                }
                guard closed else { return nil }
                continue
            }

            if startsWithCaseInsensitive("<!--", at: index) {
                // XML 注释 <!-- ... -->
                var cursor = index + 4
                var closed = false
                while cursor + 2 < count {
                    if chars[cursor] == "-" && chars[cursor + 1] == "-" && chars[cursor + 2] == ">" {
                        index = cursor + 3
                        closed = true
                        break
                    }
                    cursor += 1
                }
                guard closed else { return nil }
                continue
            }

            if startsWithCaseInsensitive("<!DOCTYPE", at: index) {
                // 跳过 DOCTYPE，直接拒绝 <!DOCTYPE html ...>
                var cursor = index + 9
                while cursor < count, isASCIIWhitespace(chars[cursor]) {
                    cursor += 1
                }
                if startsWithCaseInsensitive("html", at: cursor) {
                    return nil
                }
                var bracketDepth = 0
                var quote: Character?
                var closed = false
                while cursor < count {
                    let ch = chars[cursor]
                    if let activeQuote = quote {
                        if ch == activeQuote { quote = nil }
                    } else if ch == "\"" || ch == "'" {
                        quote = ch
                    } else if ch == "[" {
                        bracketDepth += 1
                    } else if ch == "]" {
                        bracketDepth = max(0, bracketDepth - 1)
                    } else if ch == ">" && bracketDepth == 0 {
                        index = cursor + 1
                        closed = true
                        break
                    }
                    cursor += 1
                }
                guard closed else { return nil }
                continue
            }

            // 根元素必须是 <svg 后接空白、'>' 或 '/'
            guard startsWithCaseInsensitive("<svg", at: index) else {
                return nil
            }
            let afterName = index + 4
            guard afterName < count else { return nil }
            let delimiter = chars[afterName]
            guard isASCIIWhitespace(delimiter) || delimiter == ">" || delimiter == "/" else {
                return nil
            }

            var cursor = afterName
            var quote: Character?
            while cursor < count {
                let ch = chars[cursor]
                if let activeQuote = quote {
                    if ch == activeQuote { quote = nil }
                } else if ch == "\"" || ch == "'" {
                    quote = ch
                } else if ch == ">" {
                    return String(chars[index...cursor])
                }
                cursor += 1
            }
            return nil
        }

        return nil
    }

    private nonisolated static func parseAttributes(fromOpeningTag tag: String) -> [String: String] {
        let chars = Array(tag)
        let count = chars.count
        var index = min(4, count) // 跳过 "<svg"
        var attributes: [String: String] = [:]

        while index < count {
            while index < count, isASCIIWhitespace(chars[index]) || chars[index] == "/" || chars[index] == ">" {
                index += 1
            }
            guard index < count else { break }

            let nameStart = index
            while index < count,
                  !isASCIIWhitespace(chars[index]),
                  chars[index] != "=",
                  chars[index] != ">",
                  chars[index] != "/" {
                index += 1
            }
            let name = String(chars[nameStart..<index]).lowercased()
            guard !name.isEmpty else { break }

            while index < count, isASCIIWhitespace(chars[index]) {
                index += 1
            }
            guard index < count, chars[index] == "=" else {
                continue
            }
            index += 1
            while index < count, isASCIIWhitespace(chars[index]) {
                index += 1
            }
            guard index < count else { break }

            let value: String
            if chars[index] == "\"" || chars[index] == "'" {
                let quote = chars[index]
                index += 1
                let valueStart = index
                while index < count, chars[index] != quote {
                    index += 1
                }
                value = String(chars[valueStart..<index])
                if index < count {
                    index += 1
                }
            } else {
                let valueStart = index
                while index < count,
                      !isASCIIWhitespace(chars[index]),
                      chars[index] != ">",
                      chars[index] != "/" {
                    index += 1
                }
                value = String(chars[valueStart..<index])
            }
            attributes[name] = value
        }
        return attributes
    }

    private nonisolated static func parseCSSLength(_ raw: String) -> CGFloat? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty, !trimmed.hasSuffix("%") else { return nil }

        let unitMultipliers: [(String, Double)] = [
            ("px", 1.0),
            ("pt", 4.0 / 3.0),
            ("pc", 16.0),
            ("cm", 96.0 / 2.54),
            ("mm", 96.0 / 25.4),
            ("in", 96.0),
            ("rem", 16.0),
            ("em", 16.0),
        ]

        var numberPart = trimmed
        var multiplier = 1.0
        for (suffix, scale) in unitMultipliers where trimmed.hasSuffix(suffix) {
            numberPart = String(trimmed.dropLast(suffix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            multiplier = scale
            break
        }

        guard let value = Double(numberPart), value.isFinite, value > 0 else {
            return nil
        }
        let pixels = value * multiplier
        guard pixels.isFinite, pixels > 0 else { return nil }
        return CGFloat(pixels)
    }

    private nonisolated static func parseViewBox(_ raw: String) -> CGSize? {
        let separators = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ","))
        let tokens = raw.components(separatedBy: separators).filter { !$0.isEmpty }
        guard tokens.count == 4,
              let minX = Double(tokens[0]), minX.isFinite,
              let minY = Double(tokens[1]), minY.isFinite,
              let width = Double(tokens[2]), width.isFinite, width > 0,
              let height = Double(tokens[3]), height.isFinite, height > 0 else {
            return nil
        }
        return CGSize(width: CGFloat(width), height: CGFloat(height))
    }

    private nonisolated static func clampLogicalSize(_ size: CGSize) -> CGSize {
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 else {
            return defaultIntrinsicSize
        }
        var width = size.width
        var height = size.height
        let longest = max(width, height)
        if longest > maxLogicalDimension {
            let scale = maxLogicalDimension / longest
            width *= scale
            height *= scale
        }
        return CGSize(width: max(1, width), height: max(1, height))
    }

    private nonisolated static func isASCIIWhitespace(_ ch: Character) -> Bool {
        ch == " " || ch == "\t" || ch == "\n" || ch == "\r"
    }
}

/// SVG 光栅化尺寸计划：分离布局逻辑尺寸（CSS pt）与清晰光栅像素尺寸（Retina `@3x` 且受 `maxPixelSize` 约束）。
public struct SVGRenderPlan: Sendable, Equatable, Hashable {
    public nonisolated static let defaultRetinaScale: CGFloat = 3.0
    public nonisolated static let defaultMaxPixelSize: Int = 1600

    public let logicalSize: CGSize
    public let viewportSize: CGSize
    public let targetPixelSize: CGSize

    public nonisolated static func make(
        intrinsicSize: CGSize,
        maxPixelSize: Int?,
        preferredScale: CGFloat = defaultRetinaScale
    ) -> SVGRenderPlan {
        let safeLogical = CGSize(
            width: max(1, intrinsicSize.width.isFinite ? intrinsicSize.width : SVGDocumentMetadata.defaultIntrinsicSize.width),
            height: max(1, intrinsicSize.height.isFinite ? intrinsicSize.height : SVGDocumentMetadata.defaultIntrinsicSize.height)
        )
        let capPixels = CGFloat(max(1, maxPixelSize ?? defaultMaxPixelSize))
        let safeScale = preferredScale.isFinite && preferredScale > 0 ? preferredScale : defaultRetinaScale
        let longestLogical = max(safeLogical.width, safeLogical.height)
        let effectiveScale = min(safeScale, capPixels / longestLogical)

        let targetW = max(1, (safeLogical.width * effectiveScale).rounded())
        let targetH = max(1, (safeLogical.height * effectiveScale).rounded())

        return SVGRenderPlan(
            logicalSize: safeLogical,
            viewportSize: safeLogical,
            targetPixelSize: CGSize(width: targetW, height: targetH)
        )
    }

    /// 构造完全沙盒化的离屏 HTML 容器：
    /// - 严格 CSP 禁绝一切外网请求、脚本与框架，仅允许内联样式与 `data:` 图像（兼容内嵌图标的 GitHub 徽章）；
    /// - SVG 经 Base64 装入 `<img>`，彻底隔离原始 XML 标签，不存在 HTML 逃逸或脚本注入通道。
    public nonisolated static func sandboxedHTML(base64SVG: String, viewportSize: CGSize) -> String {
        let widthCSS = String(format: "%.3f", Double(viewportSize.width))
        let heightCSS = String(format: "%.3f", Double(viewportSize.height))
        return """
        <!DOCTYPE html>
        <html>
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data:; style-src 'unsafe-inline'; font-src data:;">
        <style>
        html, body {
            margin: 0;
            padding: 0;
            width: \(widthCSS)px;
            height: \(heightCSS)px;
            overflow: hidden;
            background: transparent !important;
        }
        img {
            display: block;
            width: \(widthCSS)px;
            height: \(heightCSS)px;
            object-fit: contain;
        }
        </style>
        </head>
        <body><img src="data:image/svg+xml;base64,\(base64SVG)"></body>
        </html>
        """
    }
}

// MARK: - 沙盒离屏 WebKit SVG 光栅化器

/// 零第三方依赖、完全沙盒化的离屏 SVG 光栅化器：
/// - 串行复用单一非持久 `WKWebView`，避免多枚 SVG 徽章并发拉起大量 WebContent 进程；
/// - 禁用页面 JavaScript、设置严格 CSP 并拦截所有非 `about:blank` 导航，确保不可信帖子里的 SVG 零外联零脚本；
/// - 排队等待与导航快照均响应结构化并发取消并带超时上限，绝不卡死渲染管线。
@MainActor
internal final class SVGRasterizer {
    static let shared = SVGRasterizer()

    private static let navigationTimeout: Duration = .seconds(5)

    private struct Waiter {
        let id: UUID
        let continuation: CheckedContinuation<Bool, Never>
    }

    private var isBusy = false
    private var waiters: [Waiter] = []
    private var webView: WKWebView?
    private var activeDelegate: NavigationGate?

    private init() {}

    func rasterize(
        data: Data,
        metadata: SVGDocumentMetadata,
        maxPixelSize: Int?
    ) async -> DecodedImage? {
        guard !Task.isCancelled else { return nil }
        guard await acquireSlot() else { return nil }
        defer { releaseSlot() }
        guard !Task.isCancelled else { return nil }

        let plan = SVGRenderPlan.make(
            intrinsicSize: metadata.intrinsicSize,
            maxPixelSize: maxPixelSize
        )
        let normalizedData = SVGDocumentMetadata.normalizedSVGData(data, metadata: metadata)
        let base64 = normalizedData.base64EncodedString()
        let html = SVGRenderPlan.sandboxedHTML(base64SVG: base64, viewportSize: plan.viewportSize)

        let webView = ensureWebView(viewportSize: plan.viewportSize)
        let loaded = await loadSandboxedHTML(html, in: webView)
        guard loaded, !Task.isCancelled else {
            return nil
        }

        let displayScale = resolveDisplayScale(for: webView)
        let config = WKSnapshotConfiguration()
        config.rect = CGRect(origin: .zero, size: plan.viewportSize)
        config.afterScreenUpdates = true
        let snapshotPointsWidth = max(1.0, Double(plan.targetPixelSize.width) / Double(displayScale))
        config.snapshotWidth = NSNumber(value: snapshotPointsWidth)

        do {
            let platformImage = try await webView.takeSnapshot(configuration: config)
            guard !Task.isCancelled else { return nil }
            guard let cgImage = extractCGImage(from: platformImage),
                  cgImage.width > 0,
                  cgImage.height > 0 else {
                return nil
            }
            return .vectorImage(cgImage: cgImage, logicalSize: plan.logicalSize)
        } catch {
            return nil
        }
    }

    // MARK: - 取消安全串行排队

    private func acquireSlot() async -> Bool {
        if !isBusy {
            isBusy = true
            return true
        }
        guard !Task.isCancelled else { return false }

        let waiterID = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if !self.isBusy {
                    self.isBusy = true
                    continuation.resume(returning: true)
                    return
                }
                if Task.isCancelled {
                    continuation.resume(returning: false)
                    return
                }
                self.waiters.append(Waiter(id: waiterID, continuation: continuation))
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.cancelWaiter(id: waiterID)
            }
        }
    }

    private func cancelWaiter(id: UUID) {
        guard let index = waiters.firstIndex(where: { $0.id == id }) else { return }
        let removed = waiters.remove(at: index)
        removed.continuation.resume(returning: false)
    }

    private func releaseSlot() {
        while !waiters.isEmpty {
            let next = waiters.removeFirst()
            isBusy = true
            next.continuation.resume(returning: true)
            return
        }
        isBusy = false
    }

    // MARK: - 离屏 WKWebView 管理与导航沙盒

    private func ensureWebView(viewportSize: CGSize) -> WKWebView {
        let targetFrame = CGRect(origin: .zero, size: viewportSize)
        if let existing = webView {
            existing.frame = targetFrame
            return existing
        }

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let prefs = WKWebpagePreferences()
        prefs.allowsContentJavaScript = false
        configuration.defaultWebpagePreferences = prefs
        #if os(iOS)
        configuration.allowsInlineMediaPlayback = false
        configuration.dataDetectorTypes = []
        #endif

        let created = WKWebView(frame: targetFrame, configuration: configuration)
        created.underPageBackgroundColor = .clear
        #if canImport(UIKit)
        created.isOpaque = false
        created.backgroundColor = .clear
        created.scrollView.backgroundColor = .clear
        created.scrollView.isScrollEnabled = false
        created.scrollView.contentInsetAdjustmentBehavior = .never
        #endif
        webView = created
        return created
    }

    private func loadSandboxedHTML(_ html: String, in webView: WKWebView) async -> Bool {
        let gate = NavigationGate()
        activeDelegate = gate
        webView.navigationDelegate = gate

        let timeoutTask = Task { @MainActor [weak gate, weak webView] in
            try? await Task.sleep(for: Self.navigationTimeout)
            guard !Task.isCancelled else { return }
            webView?.stopLoading()
            gate?.finish(false)
        }
        defer {
            timeoutTask.cancel()
            if activeDelegate === gate {
                webView.navigationDelegate = nil
                activeDelegate = nil
            }
        }

        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                gate.install(continuation: continuation)
                webView.loadHTMLString(html, baseURL: nil)
            }
        } onCancel: {
            Task { @MainActor [weak gate, weak webView] in
                webView?.stopLoading()
                gate?.finish(false)
            }
        }
    }

    private func resolveDisplayScale(for webView: WKWebView) -> CGFloat {
        #if canImport(UIKit)
        let scale = webView.traitCollection.displayScale
        return scale > 0 ? scale : SVGRenderPlan.defaultRetinaScale
        #elseif canImport(AppKit)
        let scale = webView.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        return scale > 0 ? scale : 2.0
        #else
        return 2.0
        #endif
    }

    #if canImport(UIKit)
    private func extractCGImage(from image: UIImage) -> CGImage? {
        image.cgImage
    }
    #elseif canImport(AppKit)
    private func extractCGImage(from image: NSImage) -> CGImage? {
        var proposedRect = NSRect(origin: .zero, size: image.size)
        return image.cgImage(forProposedRect: &proposedRect, context: nil, hints: nil)
    }
    #endif

    @MainActor
    private final class NavigationGate: NSObject, WKNavigationDelegate {
        private var continuation: CheckedContinuation<Bool, Never>?
        private var isFinished = false

        func install(continuation: CheckedContinuation<Bool, Never>) {
            if isFinished {
                continuation.resume(returning: false)
            } else {
                self.continuation = continuation
            }
        }

        func finish(_ success: Bool) {
            guard !isFinished else { return }
            isFinished = true
            let pending = continuation
            continuation = nil
            pending?.resume(returning: success)
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
        ) {
            let isInitialBlank = navigationAction.navigationType == .other
                && navigationAction.request.url?.absoluteString == "about:blank"
            decisionHandler(isInitialBlank ? .allow : .cancel)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            finish(true)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
            finish(false)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
            finish(false)
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            finish(false)
        }
    }
}
