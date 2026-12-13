import ChogumiModel
import CoreGraphics
import Foundation
import SwiftUI

/// 全应用唯一作品封面组件：
/// - 经 `MediaURLResolving` 解析画质与占位链，交由 `CachedAsyncImage` 无闪烁加载；
/// - 封面图与全部角标/渐变叠层裁进同一 `.continuous` 连续圆角，杜绝圆角漏边；
/// - 任意列表/网格/详情封面完成解码后均以规范封面键预热 `CoverAmbientPaletteCache.shared`，保障跳转详情首帧零白闪；
/// - 自身不挂载 `.contextMenu`，调用方将 `.matchedTransitionSource`（如 `.chogumiCardZoomPosterAnchor`）挂在内层
///   不透明 `SubjectPoster` 上、再在外层仅包裹不透明表面（海报按钮或自带实底的卡片容器）处使用
///   `.subjectPosterContextMenu(cornerRadius:menu:)`，避免透明外置标题区卷入长按浮起阴影与落位跳变。
public struct SubjectPoster<Overlay: View>: View {
    private struct PendingPaletteImage {
        let token: UUID
        let url: URL?
        let canonicalKey: String?
        let cgImage: CGImage
    }

    private struct PaletteTaskKey: Hashable {
        let targetURL: URL?
        let requestToken: UUID?
        let aspectBucket: Int
    }

    public let rawURL: String?
    public let quality: CoverQuality
    public let cornerRadius: CGFloat
    public let aspectRatio: CGFloat?
    public let alignment: Alignment
    public let showsBorder: Bool
    public let maxPixelSize: Int?
    public let placeholderColor: Color?
    public let paletteVisibleAspectRatio: Double?
    public let onPaletteResolved: ((CoverAmbientPalette) -> Void)?
    private let overlay: Overlay

    @Environment(\.chogumiMediaURLResolver) private var urlResolver
    @State private var pendingPaletteImage: PendingPaletteImage?

    public init(
        rawURL: String?,
        quality: CoverQuality = .default,
        cornerRadius: CGFloat = 12,
        aspectRatio: CGFloat? = nil,
        alignment: Alignment = .center,
        showsBorder: Bool = true,
        maxPixelSize: Int? = nil,
        placeholderColor: Color? = nil,
        paletteVisibleAspectRatio: Double? = nil,
        onPaletteResolved: ((CoverAmbientPalette) -> Void)? = nil,
        @ViewBuilder overlay: () -> Overlay
    ) {
        self.rawURL = rawURL
        self.quality = quality
        self.cornerRadius = cornerRadius
        self.aspectRatio = aspectRatio
        self.alignment = alignment
        self.showsBorder = showsBorder
        self.maxPixelSize = maxPixelSize
        self.placeholderColor = placeholderColor
        self.paletteVisibleAspectRatio = paletteVisibleAspectRatio
        self.onPaletteResolved = onPaletteResolved
        self.overlay = overlay()
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let targetURL = resolvedTargetURL
        let canonicalKey = resolvedCanonicalKey(targetURL: targetURL)
        let placeholders = urlResolver.thumbnailURLs(for: rawURL)
        let placeholderFill = placeholderColor ?? ChogumiColors.posterFallbackSurface
        let aspectBucket = Int(
            (CoverAmbientPalette.normalizedVisibleAspectRatio(paletteVisibleAspectRatio) * 100.0).rounded()
        )

        let poster = Color.clear
            .overlay(alignment: alignment) {
                CachedAsyncImage(
                    url: targetURL,
                    placeholderCandidates: placeholders,
                    maxPixelSize: maxPixelSize,
                    onImageResolved: { decoded in
                        schedulePaletteExtraction(
                            from: decoded,
                            for: targetURL,
                            canonicalKey: canonicalKey
                        )
                    }
                ) { image in
                    image
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
                } placeholder: {
                    placeholderFill
                }
            }
            .overlay {
                overlay
            }
            .clipShape(shape)
            .overlay {
                if showsBorder {
                    shape.strokeBorder(ChogumiColors.strokeSubtle, lineWidth: 0.5)
                }
            }
            .task(
                id: PaletteTaskKey(
                    targetURL: targetURL,
                    requestToken: pendingPaletteImage?.token,
                    aspectBucket: aspectBucket
                )
            ) {
                guard let pending = pendingPaletteImage,
                      pending.url == targetURL else {
                    return
                }
                let palette = await CoverAmbientPalette.extractAsync(
                    from: pending.cgImage,
                    cacheKey: pending.canonicalKey,
                    visibleAspectRatio: paletteVisibleAspectRatio
                )
                guard !Task.isCancelled, pending.url == resolvedTargetURL else { return }
                if paletteVisibleAspectRatio == nil {
                    pendingPaletteImage = nil
                }
                onPaletteResolved?(palette)
            }

        if let aspectRatio {
            poster.aspectRatio(aspectRatio, contentMode: .fit)
        } else {
            poster
        }
    }

    private var resolvedTargetURL: URL? {
        if let maxPixelSize, maxPixelSize > 0 {
            return urlResolver.coverURL(raw: rawURL, quality: quality, widthPx: maxPixelSize)
        }
        return urlResolver.coverURL(raw: rawURL, quality: quality)
    }

    private func resolvedCanonicalKey(targetURL: URL?) -> String? {
        if let canonical = urlResolver.canonicalCoverKey(for: rawURL), !canonical.isEmpty {
            return canonical
        }
        return targetURL?.absoluteString
    }

    private func schedulePaletteExtraction(
        from decoded: DecodedImage,
        for targetURL: URL?,
        canonicalKey: String?
    ) {
        guard let cgImage = decoded.primaryCGImage else { return }
        let scopedKey = CoverAmbientPalette.aspectScopedCacheKey(
            canonicalKey: canonicalKey,
            visibleAspectRatio: paletteVisibleAspectRatio
        )
        if let scopedKey, !scopedKey.isEmpty,
           let hit = CoverAmbientPaletteCache.shared.palette(forKey: scopedKey) {
            if paletteVisibleAspectRatio != nil {
                pendingPaletteImage = PendingPaletteImage(
                    token: pendingPaletteImage?.url == targetURL ? (pendingPaletteImage?.token ?? UUID()) : UUID(),
                    url: targetURL,
                    canonicalKey: canonicalKey,
                    cgImage: cgImage
                )
            } else {
                pendingPaletteImage = nil
            }
            onPaletteResolved?(hit)
            return
        }
        guard onPaletteResolved != nil || (canonicalKey != nil && !(canonicalKey?.isEmpty ?? true)) else {
            return
        }
        pendingPaletteImage = PendingPaletteImage(
            token: UUID(),
            url: targetURL,
            canonicalKey: canonicalKey,
            cgImage: cgImage
        )
    }
}

public extension SubjectPoster where Overlay == EmptyView {
    init(
        rawURL: String?,
        quality: CoverQuality = .default,
        cornerRadius: CGFloat = 12,
        aspectRatio: CGFloat? = nil,
        alignment: Alignment = .center,
        showsBorder: Bool = true,
        maxPixelSize: Int? = nil,
        placeholderColor: Color? = nil,
        paletteVisibleAspectRatio: Double? = nil,
        onPaletteResolved: ((CoverAmbientPalette) -> Void)? = nil
    ) {
        self.init(
            rawURL: rawURL,
            quality: quality,
            cornerRadius: cornerRadius,
            aspectRatio: aspectRatio,
            alignment: alignment,
            showsBorder: showsBorder,
            maxPixelSize: maxPixelSize,
            placeholderColor: placeholderColor,
            paletteVisibleAspectRatio: paletteVisibleAspectRatio,
            onPaletteResolved: onPaletteResolved
        ) {
            EmptyView()
        }
    }
}

/// 长按封面短评预览卡几何与排版常量（4pt 网格）。
public enum SubjectCollectionPreviewMetrics {
    public nonisolated static let cardWidth: CGFloat = 318
    public nonisolated static let posterSize = CGSize(width: 50, height: 67)
    public nonisolated static let posterCornerRadius: CGFloat = ChogumiRadius.sm
    public nonisolated static let commentLineLimit: Int = 8
    public nonisolated static let maxTags: Int = 3
}

/// 长按作品封面时原生 `.contextMenu` 短评预览卡的纯值投影（短评为空或纯空白时返回 `nil`，回落纯封面浮起）。
public struct SubjectCollectionCommentPreview: Sendable, Equatable, Hashable {
    public let title: String
    public let originalTitle: String?
    public let coverURL: String?
    public let coverQuality: CoverQuality
    public let ratingText: String?
    public let dateText: String?
    public let tagsText: String?
    public let comment: String

    public nonisolated init(
        title: String,
        originalTitle: String? = nil,
        coverURL: String? = nil,
        coverQuality: CoverQuality = .default,
        ratingText: String? = nil,
        dateText: String? = nil,
        tagsText: String? = nil,
        comment: String
    ) {
        self.title = title
        self.originalTitle = originalTitle
        self.coverURL = coverURL
        self.coverQuality = coverQuality
        self.ratingText = ratingText
        self.dateText = dateText
        self.tagsText = tagsText
        self.comment = comment
    }

    public nonisolated static func make(
        for item: UserCollectionBo,
        coverQuality: CoverQuality = .default,
        nowMillis: Int64,
        timeZone: TimeZone = BangumiSite.displayTimeZone
    ) -> SubjectCollectionCommentPreview? {
        let trimmedComment = item.comment.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedComment.isEmpty else { return nil }

        let resolvedTitle: String = {
            if let display = item.subject?.displayName.trimmingCharacters(in: .whitespacesAndNewlines),
               !display.isEmpty {
                return display
            }
            return "作品 #\(String(item.subjectId))"
        }()

        let resolvedOriginal: String? = {
            guard let raw = item.subject?.name.trimmingCharacters(in: .whitespacesAndNewlines),
                  !raw.isEmpty,
                  raw != resolvedTitle else {
                return nil
            }
            return raw
        }()

        let ratingText: String? = item.rate > 0 ? "★ \(String(item.rate))" : nil
        let rawDate = item.updatedAtMillis > 0
            ? ChogumiTextFormatting.tabularRelativeTimeText(
                millis: item.updatedAtMillis,
                nowMillis: nowMillis,
                timeZone: timeZone
            )
            : ""
        let dateText = rawDate.isEmpty ? nil : rawDate

        let cleanTags = Array(
            item.tags
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .prefix(SubjectCollectionPreviewMetrics.maxTags)
        )
        let tagsText = cleanTags.isEmpty ? nil : cleanTags.joined(separator: " ")

        return SubjectCollectionCommentPreview(
            title: resolvedTitle,
            originalTitle: resolvedOriginal,
            coverURL: item.subject?.coverURL,
            coverQuality: coverQuality,
            ratingText: ratingText,
            dateText: dateText,
            tagsText: tagsText,
            comment: trimmedComment
        )
    }
}

/// 100% 不透明原生 `.contextMenu` 短评预览卡（无透明外边距与透明角落，适配浅色暖纸面与深色中性炭黑）。
public struct SubjectCollectionCommentPreviewCard: View {
    public let preview: SubjectCollectionCommentPreview

    public init(preview: SubjectCollectionCommentPreview) {
        self.preview = preview
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
            HStack(alignment: .top, spacing: ChogumiSpacing.sm) {
                SubjectPoster(
                    rawURL: preview.coverURL,
                    quality: preview.coverQuality,
                    cornerRadius: SubjectCollectionPreviewMetrics.posterCornerRadius
                )
                .frame(
                    width: SubjectCollectionPreviewMetrics.posterSize.width,
                    height: SubjectCollectionPreviewMetrics.posterSize.height
                )

                VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                    Text(verbatim: preview.title)
                        .font(ChogumiTypography.body.weight(.semibold))
                        .foregroundStyle(ChogumiColors.inkPrimary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    if let originalTitle = preview.originalTitle {
                        Text(verbatim: originalTitle)
                            .font(ChogumiTypography.badge)
                            .foregroundStyle(ChogumiColors.inkTertiary)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    Spacer(minLength: ChogumiSpacing.xxs)

                    if preview.ratingText != nil || preview.dateText != nil || preview.tagsText != nil {
                        HStack(alignment: .firstTextBaseline, spacing: ChogumiSpacing.xs) {
                            if let ratingText = preview.ratingText {
                                Text(verbatim: ratingText)
                                    .font(ChogumiTypography.numericBadge)
                                    .foregroundStyle(ChogumiColors.warning)
                                    .lineLimit(1)
                                    .fixedSize()
                            }

                            if let dateText = preview.dateText {
                                Text(verbatim: dateText)
                                    .font(ChogumiTypography.badge.monospacedDigit())
                                    .foregroundStyle(ChogumiColors.inkTertiary)
                                    .lineLimit(1)
                                    .fixedSize()
                            }

                            if let tagsText = preview.tagsText {
                                Text(verbatim: tagsText)
                                    .font(ChogumiTypography.badge)
                                    .foregroundStyle(ChogumiColors.inkTertiary)
                                    .lineLimit(1)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .frame(
                    minHeight: SubjectCollectionPreviewMetrics.posterSize.height,
                    alignment: .topLeading
                )
            }

            Rectangle()
                .fill(ChogumiColors.strokeSubtle)
                .frame(height: ChogumiControlMetrics.strokeHairlineWidth)
                .accessibilityHidden(true)

            Text(verbatim: preview.comment)
                .font(ChogumiTypography.body)
                .foregroundStyle(ChogumiColors.inkPrimary)
                .lineSpacing(ChogumiReadingMetrics.lineSpacing(for: .standard, role: .compact))
                .lineLimit(SubjectCollectionPreviewMetrics.commentLineLimit)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(ChogumiSpacing.md)
        .frame(width: SubjectCollectionPreviewMetrics.cardWidth, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .background(ChogumiColors.elevated)
    }
}

#if os(iOS)
private struct SubjectPosterContextMenuModifier<MenuContent: View>: ViewModifier {
    let cornerRadius: CGFloat
    let commentPreview: SubjectCollectionCommentPreview?
    let menu: MenuContent

    @Environment(\.chogumiThemePalette) private var themePalette
    @Environment(\.chogumiImageProvider) private var imageProvider
    @Environment(\.chogumiMediaURLResolver) private var mediaURLResolver

    func body(content: Content) -> some View {
        let previewShape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if let commentPreview {
            content
                .contentShape(.contextMenuPreview, previewShape)
                .contextMenu {
                    menu
                } preview: {
                    SubjectCollectionCommentPreviewCard(preview: commentPreview)
                        .environment(\.chogumiThemePalette, themePalette)
                        .environment(\.chogumiImageProvider, imageProvider)
                        .environment(\.chogumiMediaURLResolver, mediaURLResolver)
                }
        } else {
            content
                .contentShape(.contextMenuPreview, previewShape)
                .contextMenu {
                    menu
                }
        }
    }
}
#endif

public extension View {
    /// 将上下文菜单挂载于不透明表面（仅包裹 `SubjectPoster` 的按钮或自带实底卡片容器），与内层 `.matchedTransitionSource` 解耦，
    /// 防止长按预览将透明外置标题区卷入阴影底板或在形变落位时发生单帧跳变；
    /// 传入非空 `commentPreview` 时以 100% 不透明 `SubjectCollectionCommentPreviewCard` 呈递原生预览卡，为 `nil` 时保持原位纯封面浮起。
    @ViewBuilder
    func subjectPosterContextMenu<MenuContent: View>(
        cornerRadius: CGFloat = 12,
        commentPreview: SubjectCollectionCommentPreview? = nil,
        @ViewBuilder menu: () -> MenuContent
    ) -> some View {
        #if os(iOS)
        modifier(
            SubjectPosterContextMenuModifier(
                cornerRadius: cornerRadius,
                commentPreview: commentPreview,
                menu: menu()
            )
        )
        #else
        self.contextMenu {
            menu()
        }
        #endif
    }
}

/// 定制双色角色肖像纹章卡：无角色立绘素材时呈现，严禁借用其他作品海报冒充角色头像。
public struct CharacterPortraitCrest: View {
    public let name: String
    public let roleLabel: String?
    public let subtitle: String?
    public let seed: Int
    public let cornerRadius: CGFloat

    @Environment(\.colorScheme) private var colorScheme

    public init(
        name: String,
        roleLabel: String? = nil,
        subtitle: String? = nil,
        seed: Int = 0,
        cornerRadius: CGFloat = 16
    ) {
        self.name = name
        self.roleLabel = roleLabel
        self.subtitle = subtitle
        self.seed = seed
        self.cornerRadius = cornerRadius
    }

    /// 提取角色名首字作为纹章水印（保留首字符集群并统一大写）。
    public nonisolated static func monogram(for name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first else { return "" }
        return String(first).uppercased()
    }

    /// 跨启动稳定的双色调索引（避免 `Hashable.hashValue` 的进程随机种子抖动）。
    public nonisolated static func toneIndex(seed: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        return Int(seed.magnitude % UInt(count))
    }

    public var body: some View {
        let isDark = colorScheme == .dark
        let pair = ChogumiPortraitCrestPalette.tonePair(seed: seed)
        let accent = (isDark ? pair.secondary : pair.primary).color
        let baseSurface = ChogumiColors.surface
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let glyph = Self.monogram(for: name)

        ZStack(alignment: .topLeading) {
            LinearGradient(
                colors: [
                    pair.primary.color.opacity(isDark ? 0.34 : 0.20),
                    baseSurface
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Group {
                if glyph.isEmpty {
                    Image(systemName: "person.fill")
                        .font(.system(size: 40, weight: .semibold))
                        .foregroundStyle(accent.opacity(isDark ? 0.24 : 0.16))
                } else {
                    Text(verbatim: glyph)
                        .font(.system(size: 58, weight: .black))
                        .foregroundStyle(accent.opacity(isDark ? 0.22 : 0.15))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            .padding(.top, 2)
            .padding(.trailing, 8)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                if let roleLabel, !roleLabel.isEmpty {
                    Text(roleLabel)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(accent)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)

                Text(name)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(isDark ? Color.white : Color.black.opacity(0.90))
                    .lineLimit(1)

                if let subtitle, !subtitle.isEmpty {
                    Text(verbatim: subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(11)
        }
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(accent.opacity(isDark ? 0.28 : 0.22), lineWidth: 0.6)
        }
        .accessibilityElement(children: .combine)
    }
}
