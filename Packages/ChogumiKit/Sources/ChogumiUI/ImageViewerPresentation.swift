import CoreGraphics
import Foundation
import Observation
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

// MARK: - 全局图片查看器请求模型

/// 单张待查看原图的加载与垫图描述：
/// - `originalURL` 恒指向原图（跳过列表封面画质缩档）；
/// - `placeholderCandidates` 按宽到窄列出缓存缩略图候选，保证开屏第 0 帧零闪烁承接；
/// - `fallbackRawURL` 在原图加载失败时供「在浏览器打开」兜底；
/// - `sourceID` 可选绑定源图锚点，驱动英雄浮层缩放与多图翻页后精准归位。
public struct ImageViewerItem: Hashable, Sendable, Identifiable {
    public let id: String
    public let originalURL: URL
    public let placeholderCandidates: [URL]
    public let fallbackRawURL: String?
    public let sourceID: ChogumiTransitionSourceID?

    public init(
        id: String? = nil,
        originalURL: URL,
        placeholderCandidates: [URL] = [],
        fallbackRawURL: String? = nil,
        sourceID: ChogumiTransitionSourceID? = nil
    ) {
        self.id = id ?? originalURL.absoluteString
        self.originalURL = originalURL
        self.placeholderCandidates = placeholderCandidates
        self.fallbackRawURL = fallbackRawURL ?? originalURL.absoluteString
        self.sourceID = sourceID
    }
}

/// 全局图片查看器打开请求：支持单图与多图翻页，自动将 `startIndex` 钳制在合法边界内。
public struct ImageViewerRequest: Equatable, Sendable, Identifiable {
    public let id: UUID
    public let items: [ImageViewerItem]
    public let startIndex: Int

    public init?(
        id: UUID = UUID(),
        items: [ImageViewerItem],
        startIndex: Int = 0
    ) {
        guard !items.isEmpty else { return nil }
        self.id = id
        self.items = items
        self.startIndex = min(max(startIndex, 0), items.count - 1)
    }

    /// 构造作品封面查看请求：恒取 `.original` 原图，附带 `thumbnailURLs(for:)` 缓存垫图链；空地址或默认占位图返回 `nil`。
    public static func subjectCover(
        rawURL: String?,
        resolver: any MediaURLResolving,
        sourceID: ChogumiTransitionSourceID? = nil
    ) -> ImageViewerRequest? {
        guard let raw = trimmedNonEmpty(rawURL),
              !resolver.isDefaultAvatarURL(raw),
              let originalURL = resolver.coverURL(raw: raw, quality: .original) else {
            return nil
        }
        let placeholders = uniquePlaceholders(
            resolver.thumbnailURLs(for: raw),
            excluding: originalURL
        )
        return ImageViewerRequest(
            items: [
                ImageViewerItem(
                    id: "subject-cover-\(originalURL.absoluteString)",
                    originalURL: originalURL,
                    placeholderCandidates: placeholders,
                    fallbackRawURL: originalURL.absoluteString,
                    sourceID: sourceID
                ),
            ],
            startIndex: 0
        )
    }

    /// 构造角色、人物、用户或小组高清肖像查看请求：恒取 `.original` 原图，忽略站点默认占位头像。
    public static func portrait(
        rawURL: String?,
        resolver: any MediaURLResolving,
        sourceID: ChogumiTransitionSourceID? = nil
    ) -> ImageViewerRequest? {
        guard let raw = trimmedNonEmpty(rawURL),
              !resolver.isDefaultAvatarURL(raw),
              let originalURL = resolver.portraitURL(raw: raw, quality: .original) else {
            return nil
        }
        let placeholders = uniquePlaceholders(
            resolver.thumbnailURLs(for: raw),
            excluding: originalURL
        )
        return ImageViewerRequest(
            items: [
                ImageViewerItem(
                    id: "portrait-\(originalURL.absoluteString)",
                    originalURL: originalURL,
                    placeholderCandidates: placeholders,
                    fallbackRawURL: originalURL.absoluteString,
                    sourceID: sourceID
                ),
            ],
            startIndex: 0
        )
    }

    /// 构造 BBCode 正文多图画廊请求：
    /// - 按正文阅读顺序收集全部无外链图片；
    /// - 优先按 `tappedGalleryIndex` 精准定位起止下标（同一 URL 在正文重复出现多次时不错位）；
    /// - 站点自托管图床同步注入缩略图垫图链，外链图直接以原地址加载；
    /// - 传入非空 `sourceScope` 时为每张具名画廊槽位生成隔离的 `ChogumiTransitionSourceID`，支持跨楼层防碰撞与多图滑动后拖拽归位。
    public static func bbCodeGallery(
        items rawItems: [BBCodeImageItem],
        tappedGalleryIndex: Int?,
        tappedURL: URL?,
        resolver: any MediaURLResolving,
        sourceScope: String? = nil
    ) -> ImageViewerRequest? {
        let normalizedScope = trimmedNonEmpty(sourceScope)
        var resolvedItems: [ImageViewerItem] = []
        resolvedItems.reserveCapacity(max(rawItems.count, 1))
        var resolvedStartIndex: Int?

        for (slotOffset, item) in rawItems.enumerated() {
            guard item.linkURL == nil,
                  let embeddedURL = resolver.resolveBBCodeImageURL(raw: item.rawSource) else {
                continue
            }
            let originalURL = resolver.originalImageURL(for: embeddedURL)
            let placeholders = uniquePlaceholders(
                [embeddedURL] + resolver.thumbnailURLs(for: embeddedURL.absoluteString),
                excluding: originalURL
            )
            let itemSourceID: ChogumiTransitionSourceID? = if let normalizedScope,
                let galleryIndex = item.galleryIndex {
                .imageViewer(
                    surface: "bbcode",
                    section: normalizedScope,
                    itemID: "gallery:\(galleryIndex)"
                )
            } else {
                nil
            }
            let viewerIndex = resolvedItems.count
            resolvedItems.append(
                ImageViewerItem(
                    id: "bbcode-\(slotOffset)-\(originalURL.absoluteString)",
                    originalURL: originalURL,
                    placeholderCandidates: placeholders,
                    fallbackRawURL: originalURL.absoluteString,
                    sourceID: itemSourceID
                )
            )
            if let tappedGalleryIndex, item.galleryIndex == tappedGalleryIndex {
                resolvedStartIndex = viewerIndex
            } else if resolvedStartIndex == nil,
                      let tappedURL,
                      embeddedURL == tappedURL || originalURL == tappedURL {
                resolvedStartIndex = viewerIndex
            }
        }

        if resolvedItems.isEmpty, let tappedURL {
            let originalURL = resolver.originalImageURL(for: tappedURL)
            let placeholders = uniquePlaceholders(
                [tappedURL] + resolver.thumbnailURLs(for: tappedURL.absoluteString),
                excluding: originalURL
            )
            let fallbackSourceID: ChogumiTransitionSourceID? = if let normalizedScope,
                let tappedGalleryIndex {
                .imageViewer(
                    surface: "bbcode",
                    section: normalizedScope,
                    itemID: "gallery:\(tappedGalleryIndex)"
                )
            } else {
                nil
            }
            resolvedItems.append(
                ImageViewerItem(
                    id: "bbcode-single-\(originalURL.absoluteString)",
                    originalURL: originalURL,
                    placeholderCandidates: placeholders,
                    fallbackRawURL: originalURL.absoluteString,
                    sourceID: fallbackSourceID
                )
            )
            resolvedStartIndex = 0
        }

        return ImageViewerRequest(
            items: resolvedItems,
            startIndex: resolvedStartIndex ?? 0
        )
    }

    private static func trimmedNonEmpty(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func uniquePlaceholders(_ candidates: [URL], excluding originalURL: URL) -> [URL] {
        var seen: Set<URL> = [originalURL]
        var result: [URL] = []
        result.reserveCapacity(candidates.count)
        for url in candidates where seen.insert(url).inserted {
            result.append(url)
        }
        return result
    }
}

/// 全局图片查看器回调包装：经 SwiftUI 环境向下注入，解耦共享组件与宿主弹出控制器。
public struct ImageViewerHandler: Sendable {
    private let handler: @MainActor @Sendable (ImageViewerRequest) -> Void

    public static let noop = ImageViewerHandler { _ in }

    public init(_ handler: @escaping @MainActor @Sendable (ImageViewerRequest) -> Void) {
        self.handler = handler
    }

    @MainActor
    public func callAsFunction(_ request: ImageViewerRequest) {
        handler(request)
    }
}

public extension EnvironmentValues {
    @Entry var chogumiImageViewer: ImageViewerHandler = .noop
}

// MARK: - 看图交互几何、阈值与手势判据（对齐 Android ImageViewer 已验证规则）

public enum ImageViewerPhysics {
    /// 最大缩放倍数。
    public static let maxZoomScale: CGFloat = 5.0
    /// 双击放大倍数。
    public static let doubleTapZoomScale: CGFloat = 2.5
    /// 认为已处于放大态的最小倍率容差。
    public static let zoomedScaleEpsilon: CGFloat = 0.01
    /// 上下拖动松手关闭的距离阈值（pt）。
    public static let dismissDistance: CGFloat = 120
    /// 上下拖动松手关闭的速度阈值（pt/s，须与拖动方向同向）。
    public static let dismissVelocityPerSecond: CGFloat = 1200
    /// 拖出该距离时黑底与悬浮工具栏淡至全透明（pt）。
    public static let dismissFadeDistance: CGFloat = 320
    /// 上下拖拽时的轻微缩小底限（减弱动态效果下恒为 `1.0`）。
    public static let dragScaleFloor: CGFloat = 0.86
    /// 多图横向翻页之间的黑色间距（pt）。
    public static let interPageSpacing: CGFloat = 24

    /// 上下拖动松手时是否关闭：
    /// 拖出 `dismissDistance` 以上，或位移非零且松手速度达到 `dismissVelocityPerSecond` 且与拖动方向一致
    ///（往下拖着往上甩代表想放回去，不误关）。
    public nonisolated static func shouldDismiss(
        draggedY: CGFloat,
        velocityY: CGFloat,
        distanceThreshold: CGFloat = dismissDistance,
        velocityThreshold: CGFloat = dismissVelocityPerSecond
    ) -> Bool {
        guard draggedY.isFinite, velocityY.isFinite else { return false }
        if abs(draggedY) >= distanceThreshold {
            return true
        }
        guard draggedY != 0 else { return false }
        let sameDirection = (draggedY > 0 && velocityY > 0) || (draggedY < 0 && velocityY < 0)
        return sameDirection && abs(velocityY) >= velocityThreshold
    }

    /// 黑底与顶部悬浮控件随垂直位移的透明度（`0...1`）。
    public nonisolated static func backdropOpacity(
        forDraggedY draggedY: CGFloat,
        fadeDistance: CGFloat = dismissFadeDistance
    ) -> Double {
        guard draggedY.isFinite, fadeDistance.isFinite, fadeDistance > 0 else {
            return 1.0
        }
        let progress = min(max(Double(abs(draggedY) / fadeDistance), 0.0), 1.0)
        return 1.0 - progress
    }

    /// 上下拖拽时的轻微视觉缩收系数（减弱动态效果关闭空间缩放，恒返 `1.0`）。
    public nonisolated static func dragScale(
        forDraggedY draggedY: CGFloat,
        reduceMotion: Bool
    ) -> CGFloat {
        guard !reduceMotion, draggedY.isFinite else { return 1.0 }
        let shrink = abs(draggedY) / 2000.0
        return max(dragScaleFloor, 1.0 - shrink)
    }

    /// 计算双击放大围绕落点的目标裁剪矩形（供 `UIScrollView.zoom(to:animated:)` 使用）。
    public nonisolated static func doubleTapTargetRect(
        at tapPoint: CGPoint,
        contentSize: CGSize,
        boundsSize: CGSize,
        targetScale: CGFloat = doubleTapZoomScale
    ) -> CGRect {
        let safeScale = max(targetScale, 1.0)
        let safeBoundsW = max(boundsSize.width, 1.0)
        let safeBoundsH = max(boundsSize.height, 1.0)
        let zoomWidth = safeBoundsW / safeScale
        let zoomHeight = safeBoundsH / safeScale

        let clampedTapX = min(max(tapPoint.x, 0), max(contentSize.width, 0))
        let clampedTapY = min(max(tapPoint.y, 0), max(contentSize.height, 0))

        let rawX = clampedTapX - zoomWidth * 0.5
        let rawY = clampedTapY - zoomHeight * 0.5
        let maxX = max(0, contentSize.width - zoomWidth)
        let maxY = max(0, contentSize.height - zoomHeight)

        return CGRect(
            x: min(max(rawX, 0), maxX),
            y: min(max(rawY, 0), maxY),
            width: zoomWidth,
            height: zoomHeight
        )
    }

    /// 计算图片在给定容器中的 AspectFit 显示矩形（居中对齐，尺寸未知时铺满容器）。
    public nonisolated static func aspectFitRect(
        imagePixelSize: CGSize,
        in containerSize: CGSize
    ) -> CGRect {
        guard containerSize.width.isFinite, containerSize.height.isFinite,
              containerSize.width > 0, containerSize.height > 0 else {
            return .zero
        }
        guard imagePixelSize.width.isFinite, imagePixelSize.height.isFinite,
              imagePixelSize.width > 0, imagePixelSize.height > 0 else {
            return CGRect(origin: .zero, size: containerSize)
        }
        let scale = min(
            containerSize.width / imagePixelSize.width,
            containerSize.height / imagePixelSize.height
        )
        let fittedWidth = imagePixelSize.width * scale
        let fittedHeight = imagePixelSize.height * scale
        return CGRect(
            x: (containerSize.width - fittedWidth) * 0.5,
            y: (containerSize.height - fittedHeight) * 0.5,
            width: fittedWidth,
            height: fittedHeight
        )
    }

    /// 计算英雄缩放裁切容器内的实际图片矩形（适配 `.aspectFit`、`.aspectFill(.top)` 与 `.aspectFill(.center)`），
    /// 使源图与全屏 AspectFit 之间在每一帧均严格保持原图纵横比、零拉伸畸变。
    public nonisolated static func sourceImageFrame(
        imagePixelSize: CGSize,
        in clipBoundsSize: CGSize,
        contentMode: ImageViewerSourceContentMode
    ) -> CGRect {
        guard clipBoundsSize.width.isFinite, clipBoundsSize.height.isFinite,
              clipBoundsSize.width > 0, clipBoundsSize.height > 0 else {
            return .zero
        }
        guard imagePixelSize.width.isFinite, imagePixelSize.height.isFinite,
              imagePixelSize.width > 0, imagePixelSize.height > 0 else {
            return CGRect(origin: .zero, size: clipBoundsSize)
        }

        switch contentMode {
        case .aspectFit:
            return aspectFitRect(imagePixelSize: imagePixelSize, in: clipBoundsSize)

        case .aspectFill(let verticalAlignment):
            let scale = max(
                clipBoundsSize.width / imagePixelSize.width,
                clipBoundsSize.height / imagePixelSize.height
            )
            let filledWidth = imagePixelSize.width * scale
            let filledHeight = imagePixelSize.height * scale
            let originX = (clipBoundsSize.width - filledWidth) * 0.5
            let originY: CGFloat = switch verticalAlignment {
            case .top:
                0
            case .center:
                (clipBoundsSize.height - filledHeight) * 0.5
            }
            return CGRect(
                x: originX,
                y: originY,
                width: filledWidth,
                height: filledHeight
            )
        }
    }

    /// 解析英雄浮层在源图侧的有效连续圆角半径：正圆恒取 `min(w, h) / 2`，圆角矩形按有限非负值钳制至 `min(w, h) / 2`。
    public nonisolated static func effectiveCornerRadius(
        for geometry: ImageViewerSourceGeometry
    ) -> CGFloat {
        let width = geometry.frameInContainer.width
        let height = geometry.frameInContainer.height
        guard width.isFinite, height.isFinite, width > 0, height > 0 else {
            return 0
        }
        let maxRadius = min(width, height) * 0.5
        if geometry.isCircular {
            return maxRadius
        }
        guard geometry.cornerRadius.isFinite, geometry.cornerRadius > 0 else {
            return 0
        }
        return min(geometry.cornerRadius, maxRadius)
    }

    /// 校验源图锚点矩形在目标容器可见范围内是否有效：
    /// 宽高须达到 `minimumAnchorDimension` 且与容器可见区的交集面积占比达到 `minimumVisibleOverlapRatio`，
    /// 使滚出屏幕的 BBCode 配图或头图在关闭时自然降级淡出，而不会飞向屏外。
    public nonisolated static func isAnchorRectVisible(
        _ rect: CGRect,
        in containerBounds: CGRect,
        minimumVisibleOverlapRatio: CGFloat = ChogumiHeroOverlayTransitionMetrics.minimumVisibleOverlapRatio
    ) -> Bool {
        guard !rect.isNull, !rect.isInfinite,
              !containerBounds.isNull, !containerBounds.isInfinite,
              rect.origin.x.isFinite, rect.origin.y.isFinite,
              rect.size.width.isFinite, rect.size.height.isFinite,
              containerBounds.origin.x.isFinite, containerBounds.origin.y.isFinite,
              containerBounds.size.width.isFinite, containerBounds.size.height.isFinite else {
            return false
        }
        let minDim = ChogumiHeroOverlayTransitionMetrics.minimumAnchorDimension
        guard rect.width >= minDim, rect.height >= minDim,
              containerBounds.width > 0, containerBounds.height > 0 else {
            return false
        }
        let intersection = rect.intersection(containerBounds)
        guard !intersection.isNull, !intersection.isEmpty,
              intersection.width > 0, intersection.height > 0 else {
            return false
        }
        let rectArea = rect.width * rect.height
        guard rectArea.isFinite, rectArea > 0 else { return false }
        let threshold = minimumVisibleOverlapRatio.isFinite
            ? min(max(minimumVisibleOverlapRatio, 0), 1)
            : ChogumiHeroOverlayTransitionMetrics.minimumVisibleOverlapRatio
        let overlapRatio = (intersection.width * intersection.height) / rectArea
        return overlapRatio >= threshold
    }
}

// MARK: - 英雄缩放源图几何描述符与窗口级弱引用注册表

/// 英雄缩放源图在 `.aspectFill` 裁切模式下的垂直对齐方式。
public enum ImageViewerVerticalAlignment: Equatable, Hashable, Sendable {
    case top
    case center
}

/// 英雄缩放源图的内容填充裁切模式。
public enum ImageViewerSourceContentMode: Equatable, Hashable, Sendable {
    case aspectFit
    case aspectFill(verticalAlignment: ImageViewerVerticalAlignment)
}

/// 源图锚点在目标容器坐标系中的实时几何与视觉属性快照（跨平台可单测）。
public struct ImageViewerSourceGeometry: Equatable, Sendable {
    public let frameInContainer: CGRect
    public let cornerRadius: CGFloat
    public let isCircular: Bool
    public let contentMode: ImageViewerSourceContentMode
    public let hidesSourceDuringFlight: Bool

    public nonisolated init(
        frameInContainer: CGRect,
        cornerRadius: CGFloat,
        isCircular: Bool,
        contentMode: ImageViewerSourceContentMode,
        hidesSourceDuringFlight: Bool
    ) {
        self.frameInContainer = frameInContainer
        self.cornerRadius = cornerRadius
        self.isCircular = isCircular
        self.contentMode = contentMode
        self.hidesSourceDuringFlight = hidesSourceDuringFlight
    }
}

/// 窗口级弱引用图片查看器源锚点注册表：
/// - 按 `ChogumiTransitionSourceID` 弱引用追踪屏幕上的真实源视图，避免内存泄漏；
/// - 通过唯一注册令牌隔离旧视图 `dismantleUIView` 与新视图重建，并支持导航栈同 ID 叠压弹出后的回溯恢复；
/// - 按查看器拥有者令牌隔离 `hiddenSourceID` 读写，防止前任查看器延迟清理冲掉新查看器的在途飞行。
@Observable
@MainActor
public final class ImageViewerSourceRegistry {
    public static let shared = ImageViewerSourceRegistry()

    /// 飞行期间需要暂时隐藏的底层源视图标识（仅在 `hidesSourceDuringFlight == true` 且正在飞行时非空）。
    public private(set) var hiddenSourceID: ChogumiTransitionSourceID?

    @ObservationIgnored
    private var hiddenSourceOwnerToken: UUID?

    #if canImport(UIKit)
    private struct AnchorEntry {
        let token: UUID
        weak var view: UIView?
        var cornerRadius: CGFloat
        var isCircular: Bool
        var contentMode: ImageViewerSourceContentMode
        var hidesSourceDuringFlight: Bool
    }

    @ObservationIgnored
    private var entriesByID: [ChogumiTransitionSourceID: [AnchorEntry]] = [:]
    #endif

    public init() {}

    /// 标记指定查看器拥有者当前飞行期需要隐藏的底层源视图标识。
    public func setHiddenSource(_ id: ChogumiTransitionSourceID, ownerToken: UUID) {
        hiddenSourceOwnerToken = ownerToken
        if hiddenSourceID != id {
            hiddenSourceID = id
        }
    }

    /// 仅当当前隐藏状态归属指定拥有者令牌时解除隐藏，隔离并发或延迟退场的旧查看器。
    public func clearHiddenSource(ownerToken: UUID) {
        guard hiddenSourceOwnerToken == ownerToken else {
            return
        }
        hiddenSourceOwnerToken = nil
        if hiddenSourceID != nil {
            hiddenSourceID = nil
        }
    }

    #if canImport(UIKit)
    public func register(
        id: ChogumiTransitionSourceID,
        token: UUID,
        view: UIView,
        cornerRadius: CGFloat,
        isCircular: Bool,
        contentMode: ImageViewerSourceContentMode,
        hidesSourceDuringFlight: Bool
    ) {
        var entries = entriesByID[id] ?? []
        entries.removeAll { $0.view == nil }
        if let existingIndex = entries.firstIndex(where: { $0.token == token }) {
            entries[existingIndex] = AnchorEntry(
                token: token,
                view: view,
                cornerRadius: cornerRadius,
                isCircular: isCircular,
                contentMode: contentMode,
                hidesSourceDuringFlight: hidesSourceDuringFlight
            )
        } else {
            entries.append(
                AnchorEntry(
                    token: token,
                    view: view,
                    cornerRadius: cornerRadius,
                    isCircular: isCircular,
                    contentMode: contentMode,
                    hidesSourceDuringFlight: hidesSourceDuringFlight
                )
            )
        }
        entriesByID[id] = entries
    }

    public func unregister(id: ChogumiTransitionSourceID, token: UUID) {
        guard var entries = entriesByID[id] else { return }
        entries.removeAll { $0.token == token || $0.view == nil }
        if entries.isEmpty {
            entriesByID.removeValue(forKey: id)
        } else {
            entriesByID[id] = entries
        }
    }

    /// 在目标容器坐标系内解析最新挂载且真实可见的源图锚点快照；跨窗口、隐藏、透明或滚出可视区时返回 `nil`。
    public func resolveSnapshot(
        for id: ChogumiTransitionSourceID,
        in containerView: UIView
    ) -> (geometry: ImageViewerSourceGeometry, anchorView: UIView)? {
        guard var entries = entriesByID[id] else { return nil }
        entries.removeAll { $0.view == nil }
        if entries.isEmpty {
            entriesByID.removeValue(forKey: id)
            return nil
        }
        entriesByID[id] = entries

        let targetWindow = containerView.window
        for entry in entries.reversed() {
            guard let anchorView = entry.view,
                  let anchorWindow = anchorView.window else {
                continue
            }
            if let targetWindow, anchorWindow !== targetWindow {
                continue
            }
            guard !anchorView.isHidden, anchorView.alpha > 0.01 else {
                continue
            }

            var isVisiblyAttached = true
            var visibleBounds = containerView.bounds
            var ancestor = anchorView.superview
            while let current = ancestor {
                if current.isHidden || current.alpha <= 0.01 {
                    isVisiblyAttached = false
                    break
                }
                if current.clipsToBounds {
                    let clipRect = current.convert(current.bounds, to: containerView)
                    visibleBounds = visibleBounds.intersection(clipRect)
                    if visibleBounds.isNull || visibleBounds.isEmpty {
                        isVisiblyAttached = false
                        break
                    }
                }
                if current === anchorWindow {
                    break
                }
                ancestor = current.superview
            }
            guard isVisiblyAttached else { continue }

            let frameInContainer = anchorView.convert(anchorView.bounds, to: containerView)
            guard ImageViewerPhysics.isAnchorRectVisible(frameInContainer, in: visibleBounds) else {
                continue
            }

            let geometry = ImageViewerSourceGeometry(
                frameInContainer: frameInContainer,
                cornerRadius: entry.cornerRadius,
                isCircular: entry.isCircular,
                contentMode: entry.contentMode,
                hidesSourceDuringFlight: entry.hidesSourceDuringFlight
            )
            return (geometry: geometry, anchorView: anchorView)
        }

        return nil
    }
    #endif
}

#if canImport(UIKit)
private final class ImageViewerSourceAnchorUIView: UIView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        nil
    }
}

private struct ImageViewerSourceAnchorRepresentable: UIViewRepresentable {
    let id: ChogumiTransitionSourceID
    let cornerRadius: CGFloat
    let isCircular: Bool
    let contentMode: ImageViewerSourceContentMode
    let hidesSourceDuringFlight: Bool

    struct RegistrationSignature: Equatable {
        let id: ChogumiTransitionSourceID
        let cornerRadius: CGFloat
        let isCircular: Bool
        let contentMode: ImageViewerSourceContentMode
        let hidesSourceDuringFlight: Bool
    }

    final class Coordinator {
        let token = UUID()
        var registeredID: ChogumiTransitionSourceID?
        var lastSignature: RegistrationSignature?
        weak var lastRegisteredView: UIView?
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> ImageViewerSourceAnchorUIView {
        let view = ImageViewerSourceAnchorUIView()
        view.backgroundColor = .clear
        view.isOpaque = false
        view.isUserInteractionEnabled = false
        view.accessibilityElementsHidden = true
        register(view: view, coordinator: context.coordinator)
        return view
    }

    func updateUIView(_ uiView: ImageViewerSourceAnchorUIView, context: Context) {
        register(view: uiView, coordinator: context.coordinator)
    }

    static func dismantleUIView(_ uiView: ImageViewerSourceAnchorUIView, coordinator: Coordinator) {
        if let previousID = coordinator.registeredID {
            ImageViewerSourceRegistry.shared.unregister(id: previousID, token: coordinator.token)
            coordinator.registeredID = nil
        }
        coordinator.lastSignature = nil
        coordinator.lastRegisteredView = nil
    }

    private func register(view: ImageViewerSourceAnchorUIView, coordinator: Coordinator) {
        let signature = RegistrationSignature(
            id: id,
            cornerRadius: cornerRadius,
            isCircular: isCircular,
            contentMode: contentMode,
            hidesSourceDuringFlight: hidesSourceDuringFlight
        )
        if coordinator.lastSignature == signature, coordinator.lastRegisteredView === view {
            return
        }
        if let previousID = coordinator.registeredID, previousID != id {
            ImageViewerSourceRegistry.shared.unregister(id: previousID, token: coordinator.token)
        }
        coordinator.registeredID = id
        coordinator.lastSignature = signature
        coordinator.lastRegisteredView = view
        ImageViewerSourceRegistry.shared.register(
            id: id,
            token: coordinator.token,
            view: view,
            cornerRadius: cornerRadius,
            isCircular: isCircular,
            contentMode: contentMode,
            hidesSourceDuringFlight: hidesSourceDuringFlight
        )
    }
}
#endif

private struct ChogumiImageViewerSourceOpacityModifier: ViewModifier {
    let id: ChogumiTransitionSourceID

    func body(content: Content) -> some View {
        let isHidden = ImageViewerSourceRegistry.shared.hiddenSourceID == id
        content.opacity(isHidden ? 0 : 1)
    }
}

private struct ChogumiImageViewerSourceModifier: ViewModifier {
    let id: ChogumiTransitionSourceID?
    let cornerRadius: CGFloat
    let isCircular: Bool
    let contentMode: ImageViewerSourceContentMode
    let hidesSourceDuringFlight: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if let id {
            if hidesSourceDuringFlight {
                attachAnchor(
                    to: content.modifier(ChogumiImageViewerSourceOpacityModifier(id: id)),
                    id: id
                )
            } else {
                attachAnchor(to: content, id: id)
            }
        } else {
            content
        }
    }

    @ViewBuilder
    private func attachAnchor<V: View>(to view: V, id: ChogumiTransitionSourceID) -> some View {
        #if canImport(UIKit)
        view.background {
            ImageViewerSourceAnchorRepresentable(
                id: id,
                cornerRadius: cornerRadius,
                isCircular: isCircular,
                contentMode: contentMode,
                hidesSourceDuringFlight: hidesSourceDuringFlight
            )
        }
        #else
        view
        #endif
    }
}

public extension View {
    /// 为源图视图登记全局图片查看器英雄缩放锚点；仅当 `id != nil && hidesSourceDuringFlight` 时在飞行期间隐藏底层视图。
    func chogumiImageViewerSource(
        id: ChogumiTransitionSourceID?,
        cornerRadius: CGFloat = 0,
        isCircular: Bool = false,
        contentMode: ImageViewerSourceContentMode = .aspectFit,
        hidesSourceDuringFlight: Bool = true
    ) -> some View {
        modifier(
            ChogumiImageViewerSourceModifier(
                id: id,
                cornerRadius: cornerRadius,
                isCircular: isCircular,
                contentMode: contentMode,
                hidesSourceDuringFlight: hidesSourceDuringFlight
            )
        )
    }
}

// MARK: - 原图导出格式嗅探与文件名归一化（对齐 Android ImageExport.kt）

/// 可保存与分享的原图格式：严格按魔数文件头识别，不轻信 URL 扩展名（图床常以 `.jpg` 返回 PNG / GIF / WebP）。
public enum ImageExportFormat: String, Sendable, Equatable, CaseIterable {
    case jpeg
    case png
    case gif
    case webp
    case heic
    case bmp

    public var fileExtension: String {
        switch self {
        case .jpeg: "jpg"
        case .png: "png"
        case .gif: "gif"
        case .webp: "webp"
        case .heic: "heic"
        case .bmp: "bmp"
        }
    }

    public var uniformTypeIdentifier: String {
        switch self {
        case .jpeg: "public.jpeg"
        case .png: "public.png"
        case .gif: "com.compuserve.gif"
        case .webp: "org.webmproject.webp"
        case .heic: "public.heic"
        case .bmp: "com.microsoft.bmp"
        }
    }

    private static let maxStemLength = 64
    private static let heicBrands: Set<String> = ["heic", "heix", "hevc", "hevx", "mif1", "msf1"]

    /// 按原始字节魔数头识别图片格式；无法识别（如残缺数据、HTML 或 SVG）返回 `nil`。
    public nonisolated static func detect(from data: Data) -> ImageExportFormat? {
        let bytes = [UInt8](data.prefix(16))
        func matches(_ offset: Int, _ expected: [UInt8]) -> Bool {
            guard bytes.count >= offset + expected.count else { return false }
            for i in expected.indices where bytes[offset + i] != expected[i] {
                return false
            }
            return true
        }

        if matches(0, [0xFF, 0xD8, 0xFF]) {
            return .jpeg
        }
        if matches(0, [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) {
            return .png
        }
        if matches(0, [0x47, 0x49, 0x46, 0x38]) {
            return .gif
        }
        if matches(0, [0x52, 0x49, 0x46, 0x46]), matches(8, [0x57, 0x45, 0x42, 0x50]) {
            return .webp
        }
        if bytes.count >= 12,
           matches(4, [0x66, 0x74, 0x79, 0x70]),
           let brand = String(bytes: bytes[8..<12], encoding: .ascii)?.lowercased(),
           heicBrands.contains(brand) {
            return .heic
        }
        if matches(0, [0x42, 0x4D]) {
            return .bmp
        }
        return nil
    }

    /// 归一化导出文件名：提取路径末段主体，仅保留 ASCII 字母/数字/`_`/`-`，限 64 字符，空时回退 `"image"`，扩展名取实际魔数格式。
    public nonisolated static func exportFileName(for url: URL, format: ImageExportFormat) -> String {
        let lastComponent = url.lastPathComponent
        let stemRaw: String
        if let dotIndex = lastComponent.lastIndex(of: ".") {
            stemRaw = String(lastComponent[..<dotIndex])
        } else {
            stemRaw = lastComponent
        }
        let filteredScalars = stemRaw.unicodeScalars.filter { scalar in
            (scalar.value >= 0x30 && scalar.value <= 0x39)
                || (scalar.value >= 0x41 && scalar.value <= 0x5A)
                || (scalar.value >= 0x61 && scalar.value <= 0x7A)
                || scalar == "_"
                || scalar == "-"
        }
        let sanitized = String(String.UnicodeScalarView(filteredScalars).prefix(maxStemLength))
        let stem = sanitized.isEmpty ? "image" : sanitized
        return "\(stem).\(format.fileExtension)"
    }
}

// MARK: - 顶部液态玻璃工具栏共享状态

/// 全屏图片查看器顶栏状态模型：由 UIKit 宿主控制器与 SwiftUI 液态玻璃浮层共享。
@Observable
@MainActor
public final class ImageViewerChromeState {
    public var currentIndex: Int
    public let totalCount: Int
    public var isChromeVisible: Bool = true
    public var isSaving: Bool = false
    public var isPreparingShare: Bool = false
    public var savedFeedbackPageIndex: Int?
    public var canExportCurrentImage: Bool = false

    public init(currentIndex: Int, totalCount: Int) {
        self.totalCount = max(1, totalCount)
        self.currentIndex = min(max(currentIndex, 0), max(0, totalCount - 1))
    }

    /// 多图页码文案（`1 / 5`）；单图不显示页码。
    public var pageCounterText: String? {
        guard totalCount > 1 else { return nil }
        return "\(currentIndex + 1) / \(totalCount)"
    }

    /// 当前页是否刚刚完成保存成功反馈。
    public var showsSavedCheckmark: Bool {
        savedFeedbackPageIndex == currentIndex
    }
}
