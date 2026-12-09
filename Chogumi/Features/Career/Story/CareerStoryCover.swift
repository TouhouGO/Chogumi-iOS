import ChogumiModel
import ChogumiUI
import SwiftUI
import UIKit

/// 生涯故事统一封面组件（规格 §5.5）：
/// - 封面位默认固定 3:4 竖版；
/// - 竖版图（宽高比 < 0.8）等比填满裁切；
/// - 方形与横版图（宽高比 >= 0.8）原图完整居中铺满宽，上下留白以同一张图放大、模糊 30pt、亮度 -20%、饱和度 1.2 垫底；
/// - 全程复用 `CachedAsyncImage` 与注入的 `chogumiImageProvider` / `chogumiMediaURLResolver`，绝不直连 `URLSession.shared`。
struct CareerStoryCover: View {
    static let preloadMaxPixelSize = 600

    let rawURL: String?
    var aspectRatio: CGFloat? = 3.0 / 4.0
    var cornerRadius: CGFloat = 0
    var forceFill: Bool = false
    var showsInnerHairline: Bool = true
    var maxPixelSize: Int? = Self.preloadMaxPixelSize
    var preloadedCovers: [String: UIImage] = [:]

    @Environment(\.chogumiMediaURLResolver) private var urlResolver
    @State private var measuredAspectRatio: CGFloat?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let content = Group {
            if let rawURL, let preloaded = preloadedCovers[rawURL] {
                renderedPair(
                    image: Image(uiImage: preloaded),
                    isPortrait: isPortrait(width: preloaded.size.width, height: preloaded.size.height)
                )
            } else {
                let targetURL = resolvedTargetURL
                let placeholders = urlResolver.thumbnailURLs(for: rawURL)
                CachedAsyncImage(
                    url: targetURL,
                    placeholderCandidates: placeholders,
                    maxPixelSize: maxPixelSize,
                    onImageResolved: { decoded in
                        if let cg = decoded.primaryCGImage, cg.height > 0 {
                            measuredAspectRatio = CGFloat(cg.width) / CGFloat(cg.height)
                        }
                    }
                ) { image in
                    let portrait = forceFill || (measuredAspectRatio.map { $0 < 0.8 } ?? true)
                    renderedPair(image: image, isPortrait: portrait)
                } placeholder: {
                    CareerStoryTheme.coverFallbackDark
                }
            }
        }
        .background(CareerStoryTheme.coverFallbackDark)
        .clipShape(shape)
        .overlay {
            if showsInnerHairline {
                shape.strokeBorder(CareerStoryTheme.coverHairlineBorder, lineWidth: 0.5)
            }
        }

        if let aspectRatio {
            Color.clear
                .aspectRatio(aspectRatio, contentMode: .fit)
                .overlay { content }
                .clipShape(shape)
                .onChange(of: rawURL) { _, _ in
                    measuredAspectRatio = nil
                }
        } else {
            Color.clear
                .overlay { content }
                .clipShape(shape)
                .onChange(of: rawURL) { _, _ in
                    measuredAspectRatio = nil
                }
        }
    }

    @ViewBuilder
    private func renderedPair(image: Image, isPortrait: Bool) -> some View {
        if forceFill || isPortrait {
            image
                .resizable()
                .scaledToFill()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
        } else {
            ZStack {
                image
                    .resizable()
                    .scaledToFill()
                    .scaleEffect(1.5)
                    .blur(radius: 30)
                    .brightness(-0.2)
                    .saturation(1.2)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()

                image
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func isPortrait(width: CGFloat, height: CGFloat) -> Bool {
        guard height > 0 else { return true }
        return (width / height) < 0.8
    }

    private var resolvedTargetURL: URL? {
        if let maxPixelSize, maxPixelSize > 0 {
            return urlResolver.coverURL(raw: rawURL, quality: .default, widthPx: maxPixelSize)
        }
        return urlResolver.coverURL(raw: rawURL, quality: .default)
    }
}
