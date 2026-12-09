import ChogumiUI
import CoreGraphics

/// 搜索模块统一几何尺度常量（严格对齐 4pt 网格与共享 `ChogumiControlMetrics`，杜绝散落魔数）。
nonisolated enum SearchMetrics {
    static let posterAspectRatio: CGFloat = 0.71
    static let posterMaxPixelSize: Int = 360
    static let subjectGridColumnCount: Int = 3
    static let subjectSkeletonCount: Int = 9
    static let monoSkeletonCount: Int = 6
    static let monoActorPreviewLimit: Int = 2

    static let facetGridColumnCount: Int = 2
    static let facetCardMinHeight: CGFloat = 88
    static let facetIconBadgeSide: CGFloat = 32

    static let monoAvatarWidth: CGFloat = 56
    static let monoAvatarHeight: CGFloat = 72
    static let monoAvatarMaxPixelSize: Int = 216

    static let segmentLabelMinScaleFactor: CGFloat = 0.85
    static let monthsPerYear: Int = 12
    static let monthGridColumnCount: Int = 6

    static let skeletonTitleHeight: CGFloat = 12
    static let skeletonMetaHeight: CGFloat = 10
    static let skeletonRowTitleWidth: CGFloat = 148
    static let skeletonRowMetaWidth: CGFloat = 96
}
