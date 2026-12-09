import ChogumiModel
import SwiftUI
import UIKit

/// 生涯卡片离屏导出器（规格 §5：复用 13 生涯画像同版式、去掉操作按钮，经 `ImageRenderer` 导出 1080 × 1920 竖图）。
@MainActor
enum CareerStoryShareCard {
    /// 目标逻辑画布（405 × 720pt，9:16 比例；配合 scale 8/3 精确输出 1080 × 1920 像素）。
    private static let logicalSize = CGSize(width: 405, height: 720)
    private static let exportScale: CGFloat = 1080.0 / 405.0

    static func renderImage(
        domain: CareerStoryDomain,
        statistics: CareerStatistics,
        displayName: String,
        handleText: String,
        isSelf: Bool,
        publicRatings: Bool,
        preloadedCovers: [String: UIImage]
    ) -> UIImage? {
        let exportContext = CareerStoryChapterContext(
            domain: domain,
            statistics: statistics,
            displayName: displayName,
            handleText: handleText,
            isSelf: isSelf,
            publicRatings: publicRatings,
            phase: .settled,
            elapsed: 60.0,
            reduceMotion: true,
            isShareExport: true,
            selectedRingYear: nil,
            preloadedCovers: preloadedCovers,
            onSelectDomain: { _ in },
            onStepRingYear: { _ in },
            onShare: {},
            onReplay: {}
        )

        let cardView = PersonaChapter(context: exportContext)
            .frame(width: logicalSize.width, height: logicalSize.height)
            .environment(\.colorScheme, .light)

        let renderer = ImageRenderer(content: cardView)
        renderer.proposedSize = ProposedViewSize(logicalSize)
        renderer.scale = exportScale
        renderer.isOpaque = true
        return renderer.uiImage
    }
}

/// 包装生成的生涯分享图，供 SwiftUI `.sheet(item:)` 直接拉起系统分享面板。
struct CareerStorySharePayload: Identifiable {
    let id = UUID()
    let image: UIImage
}

/// 原生系统分享表桥接（导出离线渲染好的 1080 × 1920 PNG 生涯卡片）。
struct CareerStoryActivitySheet: UIViewControllerRepresentable {
    let image: UIImage

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [image], applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
