import ChogumiUI
import CoreGraphics
import SwiftUI

/// 探索页媒体库专属几何、间距、缩放与动效常量表（竖版 3:4 封面导向，严禁在业务视图散落魔法数字）。
enum ExploreMetrics {
    // MARK: - 页面级节奏

    static let sectionSpacing: CGFloat = ChogumiSpacing.xl + ChogumiSpacing.xxs
    static let shelfHeaderBottomSpacing: CGFloat = ChogumiSpacing.sm
    static let pageBottomInset: CGFloat = 108
    static let posterMaxPixelSize: Int = 420
    static let featurePosterMaxPixelSize: Int = 640
    static let heroPosterMaxPixelSize: Int = 840
    static let logoMaxPixelSize: Int = 240
    static let posterAspectRatio: CGFloat = 0.75

    // MARK: - 近期热门：方案 A 影院浮雕画廊

    static let heroMaxItems: Int = 8
    static let heroTopContentOffset: CGFloat = 96
    static let heroStageHeight: CGFloat = 292
    static let heroCaptionBaseHeight: CGFloat = 76
    static let heroPosterWidth: CGFloat = 207
    static let heroPosterHeight: CGFloat = 276
    static let heroSlideStepOffset: CGFloat = 168
    static let heroSlidePerspective: CGFloat = 0.42
    static let heroDragCommitDistance: CGFloat = 48
    static let heroDragCommitVelocity: CGFloat = 300
    static let heroPosterShadowRadius: CGFloat = 24
    static let heroPosterShadowY: CGFloat = 14

    static let stylePreviewHeight: CGFloat = 76
    static let stylePanelHeight: CGFloat = 210
    static let folioHeightRatio: CGFloat = 0.716
    static let folioAspectRatio: CGFloat = 0.70
    static let curtainMaxPixelSize = 1600
    static let carouselTickCount = 29
    static let carouselRulerHeight: CGFloat = 44

    // MARK: - 顶部单排玻璃控制台

    static let consoleStripHeight: CGFloat = 46
    static let consoleDividerHeight: CGFloat = 20
    static let consoleTopOverlapSpacing: CGFloat = ChogumiSpacing.sm

    // MARK: - 作品模块 1：海报行（纯竖版 3:4 海报直出画布）

    static let posterRowCardWidth: CGFloat = 114
    static let posterRowSkeletonCount: Int = 5

    // MARK: - 作品模块 2：双排海报墙（高密度纯竖版 3:4 封面墙）

    static let posterWallCardWidth: CGFloat = 94
    static let posterWallCardHeight: CGFloat = 126
    static let posterWallSpacing: CGFloat = 10
    static let posterWallMaxItems: Int = 16
    static let posterWallSkeletonColumns: Int = 5

    // MARK: - 作品模块 3：大海报焦点（3:4 竖版海报 + 底部光学护读暗幕）

    static let featurePosterWidth: CGFloat = 224
    static let featurePosterHeight: CGFloat = 298
    static let featurePosterMaxTags: Int = 2
    static let featurePosterSkeletonCount: Int = 2

    // MARK: - 作品模块 4：榜单策展卡（桂冠分页卡 + 封面左上浮雕位次）

    static let rankingCardWidth: CGFloat = 312
    static let rankingPageSize: Int = 3
    static let rankingMaxItems: Int = 9
    static let rankingThumbWidth: CGFloat = 60
    static let rankingThumbHeight: CGFloat = 80
    static let rankingRowSpacing: CGFloat = 12

    // MARK: - 作品模块 5：桂冠合集卡（纵深三连竖版封面 + 编号精选名录）

    static let laureateCardWidth: CGFloat = 286
    static let laureateGroupSize: Int = 3
    static let laureateMaxGroups: Int = 3
    static let laureateStageHeight: CGFloat = 138
    static let laureatePoster1Size = CGSize(width: 96, height: 128)
    static let laureatePoster2Size = CGSize(width: 88, height: 118)
    static let laureatePoster3Size = CGSize(width: 80, height: 106)
    static let laureatePoster1OffsetX: CGFloat = -64
    static let laureatePoster2OffsetX: CGFloat = 8
    static let laureatePoster3OffsetX: CGFloat = 74
    static let laureateRankColumnWidth: CGFloat = 18

    // MARK: - 作品模块 6：策展大卡（氛围顶图 + 竖版主封面 + 无缝海报抽屉）

    static let curatedHeroTopHeight: CGFloat = 184
    static let curatedLeadPosterWidth: CGFloat = 104
    static let curatedLeadPosterHeight: CGFloat = 138
    static let curatedBackdropBlurRadius: CGFloat = 28
    static let curatedBackdropOverscan: CGFloat = 1.18
    static let curatedDrawerPosterWidth: CGFloat = 92
    static let curatedDrawerPosterHeight: CGFloat = 122
    static let curatedDrawerSpacing: CGFloat = 10
    static let curatedDrawerMaxItems: Int = 10

    // MARK: - 作品模块 7：海报拼贴墙（三行错落竖版 3:4 封面展示卡）

    static let collageRowCount: Int = 3
    static let collageItemsPerRow: Int = 6
    static let collageTileWidth: CGFloat = 72
    static let collageTileHeight: CGFloat = 96
    static let collageTileGap: CGFloat = 9
    static let collageRowShiftLeft: CGFloat = -16
    static let collageRowShiftRight: CGFloat = 14

    // MARK: - 入口模块（斜瀑宽卡 / 叠层方卡 / 纯封面卡 / 年代海报行 / 厂牌铭牌）

    static let cascadeCardWidth: CGFloat = 248
    static let cascadeCardHeight: CGFloat = 124
    static let cascadeTextMaxWidth: CGFloat = 98
    static let cascadeMiniWidth: CGFloat = 64
    static let cascadeMiniHeight: CGFloat = 85
    static let cascadeMiniGap: CGFloat = 7
    static let cascadeWallRotationDegrees: Double = -14
    static let cascadeWallOffsetX: CGFloat = 12
    static let cascadeWallOffsetY: CGFloat = -12

    static let stackedTileWidth: CGFloat = 144
    static let stackedTileHeight: CGFloat = 174
    static let stackedDeckWidth: CGFloat = 98
    static let stackedDeckHeight: CGFloat = 114
    static let stackedCoverWidth: CGFloat = 84
    static let stackedCoverHeight: CGFloat = 112
    static let stackedLayer2OffsetX: CGFloat = 7
    static let stackedLayer3OffsetX: CGFloat = 13
    static let stackedLayer2Scale: CGFloat = 0.92
    static let stackedLayer3Scale: CGFloat = 0.84

    static let coverTileWidth: CGFloat = 126
    static let coverTileHeight: CGFloat = 168

    static let logoTileWidth: CGFloat = 128
    static let logoBoxWidth: CGFloat = 128
    static let logoBoxHeight: CGFloat = 74

    static let inlineFailureCardMinHeight: CGFloat = 56

    // MARK: - 零按钮整理页与媒体库模板选择器

    static let arrangeRowThumbWidth: CGFloat = 46
    static let arrangeRowThumbHeight: CGFloat = 46
    static let undoToastBottomPadding: CGFloat = ChogumiSpacing.lg
    static let editorSketchColumns: Int = 2
}
