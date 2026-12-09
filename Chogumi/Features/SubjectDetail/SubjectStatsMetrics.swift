import ChogumiUI
import CoreGraphics

/// 评分透视页统一几何与视觉度量常量（严禁在子视图内散落魔法数字）。
enum SubjectStatsMetrics {
    /// 页面外侧水平安全边距（对齐阅读与社区规范 `20pt`）。
    static let horizontalMargin: CGFloat = ChogumiReadingMetrics.horizontalMargin
    /// 模块卡片间距。
    static let moduleSpacing: CGFloat = ChogumiSpacing.md
    /// 卡片内边距与连续圆角。
    static let cardPadding: CGFloat = ChogumiSpacing.md
    static let cardRadius: CGFloat = ChogumiRadius.xl
    static let innerBlockRadius: CGFloat = ChogumiRadius.md
    static let cardHeaderContentSpacing: CGFloat = ChogumiSpacing.sm

    /// 顶部氛围光晕参数。
    static let ambientWashBaseHeight: CGFloat = 310
    static let ambientWashFadeDistance: CGFloat = 210
    static let collapsedTitleScrollThreshold: CGFloat = 48

    /// 首屏光学评分舞台度量。
    static let heroMiniPosterWidth: CGFloat = 36
    static let heroMiniPosterHeight: CGFloat = 48
    static let heroMiniPosterRadius: CGFloat = ChogumiRadius.xs
    static let heroScoreBaseFontSize: CGFloat = 50
    static let heroPersonalScoreFontSize: CGFloat = 20

    /// 卡片右上角单一 `44×44pt` 画法切换菜单热区。
    static let styleMenuHitSize: CGFloat = ChogumiControlMetrics.circularIconSide
    static let styleMenuChevronSize: CGFloat = 9
    static let readoutDotSize: CGFloat = 6

    /// 图表高度、坐标列宽与圆角度量。
    static let gridTickTrailingWidth: CGFloat = 36
    static let gridLineWidth: CGFloat = 0.75
    static let ratingBarsHeight: CGFloat = 160
    static let ratingBarsTopInset: CGFloat = 24
    static let ratingBarsBottomAxisHeight: CGFloat = 24
    static let ratingBarCornerRadius: CGFloat = 6
    static let ratingMinePillWidth: CGFloat = 20
    static let ratingMinePillHeight: CGFloat = 15
    static let ratingMinePillTopSpacing: CGFloat = 5
    static let ratingRowHeight: CGFloat = 24
    static let ratingRowSpacing: CGFloat = 6
    static let ratingRowHorizontalPadding: CGFloat = 4
    static let ratingRowMinFillWidth: CGFloat = 4
    static let ratingWaffleColumns: Int = 20
    static let ratingWaffleSpacing: CGFloat = 4
    static let ratingWaffleSelectedExpand: CGFloat = 0.8

    static let segmentBarGap: CGFloat = 3
    static let segmentBarMinWidth: CGFloat = 6
    static let segmentBarCornerRadius: CGFloat = 6

    static let controversySpectrumHeight: CGFloat = 62
    static let controversyCampsBarHeight: CGFloat = 16
    static let controversyCampsStripHitHeight: CGFloat = 28
    static let controversyRidgeHeight: CGFloat = 138
    static let controversyDialHeight: CGFloat = 156
    static let dialHorizontalInset: CGFloat = 28
    static let dialMaxRadius: CGFloat = 92
    static let dialMinRadius: CGFloat = 12
    static let dialBottomInset: CGFloat = 26
    static let dialArcLineWidth: CGFloat = 13
    static let dialTickInnerOffset: CGFloat = 14
    static let dialTickOuterOffset: CGFloat = 9
    static let dialTickLineWidth: CGFloat = 3.5
    static let dialDotRadius: CGFloat = 5.5
    static let dialSigmaOffsetY: CGFloat = 36
    static let dialTierOffsetY: CGFloat = 14
    static let dialEndLabelBottomInset: CGFloat = 8

    static let statusRulerHeight: CGFloat = 104
    static let statusRulerAxisY: CGFloat = 44
    static let statusRulerAxisLineWidth: CGFloat = 2
    static let statusRulerTickHalfHeight: CGFloat = 4
    static let statusRulerHorizontalInset: CGFloat = 20
    static let statusRulerBelowGap: CGFloat = 14
    static let statusRulerRowHeight: CGFloat = 18
    static let statusRulerLabelGap: CGFloat = 8
    static let statusRulerDotHaloRadius: CGFloat = 8
    static let statusRulerDotRadius: CGFloat = 5.5
    static let statusRulerDotSelectedRadius: CGFloat = 6.8
    static let statusRulerDotHitHalfWidth: CGFloat = 16
    static let statusRulerDotHitHalfHeight: CGFloat = 12
    static let statusRulerLabelHighlightPaddingX: CGFloat = 4
    static let statusRulerLabelHighlightPaddingY: CGFloat = 1
    static let statusRulerMinePillWidth: CGFloat = 46
    static let statusRulerMinePillHeight: CGFloat = 20
    static let statusRulerMinePillTopY: CGFloat = 6
    static let statusRulerMineHitHalfWidth: CGFloat = 26
    static let statusRulerMineHitBottomPadding: CGFloat = 10

    static let horizontalRowTrackHeight: CGFloat = 10
    static let divergingRowHeight: CGFloat = 26
    static let divergingRowSpacing: CGFloat = 6
    static let divergingRowHorizontalPadding: CGFloat = 4
    static let divergingRowTrackHeight: CGFloat = 18
    static let divergingBarHeight: CGFloat = 9
    static let divergingMinBarWidth: CGFloat = 3
    static let divergingAxisWidth: CGFloat = 1
    static let divergingAxisVerticalInset: CGFloat = 2
    static let divergingLabelGlyphSpacing: CGFloat = 5
    static let narrowLabelWidth: CGFloat = 38
    static let statusLabelWidth: CGFloat = 76
    static let tagLabelWidth: CGFloat = 84
    static let trailingValueWidth: CGFloat = 50

    static let flowTrunkWidth: CGFloat = 12
    static let flowNodeWidth: CGFloat = 7
    static let flowNodeRatioX: CGFloat = 0.40
    static let flowNodeBudget: CGFloat = 88
    static let flowMinNodeHeight: CGFloat = 7
    static let flowMinLineHeight: CGFloat = 24
    static let flowRowGap: CGFloat = 8
    static let flowFooterGap: CGFloat = 14
    static let flowRibbonOpacity: Double = 0.30

    static let collectionSegmentBarHeight: CGFloat = 18
    static let collectionSegmentStripHitHeight: CGFloat = 30
    static let collectionRingSize: CGFloat = 122
    static let collectionRingLineWidth: CGFloat = 15
    static let collectionRingGapDegrees: Double = 2.5
    static let collectionRingSampleDegrees: Double = 10.0
    static let collectionRingHitPadding: CGFloat = 4
    static let collectionRingTapSlop: CGFloat = 4
    static let statusIconBadgeSize: CGFloat = 18
    static let statusIconSmallSize: CGFloat = 15

    static let lifelineHeight: CGFloat = 144
    static let lifelineBaseY: CGFloat = 118
    static let lifelineChamberGap: CGFloat = 5
    static let lifelineBeforeRatio: CGFloat = 0.22
    static let lifelineBeforeMinWidth: CGFloat = 68
    static let lifelineAiringRatio: CGFloat = 0.72
    static let lifelineAiringMinWidth: CGFloat = 90
    static let lifelineBarAreaHeight: CGFloat = 52
    static let lifelineBarAreaHorizontalInset: CGFloat = 8
    static let lifelineHitTopY: CGFloat = 38
    static let lifelineBeaconHaloRadius: CGFloat = 8
    static let lifelineBeaconCoreRadius: CGFloat = 4
    static let lifelineSequelWidth: CGFloat = 22
    static let lifelineSequelHeight: CGFloat = 30
    static let lifelineSequelSpacing: CGFloat = 4
    static let lifelineSequelCornerRadius: CGFloat = 4

    static let episodeGridMaxColumns: Int = 10
    static let episodeGridSpacing: CGFloat = 5
    static let episodeGridCellMaxSide: CGFloat = 32
    static let episodeGridWatchedBarWidth: CGFloat = 10
    static let episodeGridWatchedBarHeight: CGFloat = 2
    static let episodeGridWatchedBarBottomInset: CGFloat = 3
    static let episodeGridSelectionStrokeWidth: CGFloat = 1.5
    static let episodeBarsHeight: CGFloat = 124
    static let episodeBarsTopInset: CGFloat = 14
    static let episodeBarsBottomInset: CGFloat = 24

    static let lineChartHeight: CGFloat = 140
    static let lineChartTopInset: CGFloat = 16
    static let lineChartBottomInset: CGFloat = 26
    static let lineChartHorizontalInset: CGFloat = 12
    static let lineChartStrokeWidth: CGFloat = 2.4
    static let lineChartDotRadius: CGFloat = 4.0
    static let lineChartSelectedDotRadius: CGFloat = 5.6
    static let lineChartAxisLabelMinWidth: CGFloat = 46

    static let phaseDistributionsHeight: CGFloat = 146
    static let phaseDistributionsTopInset: CGFloat = 12
    static let phaseDistributionsBottomInset: CGFloat = 44
    static let phaseDistributionsHorizontalInset: CGFloat = 10

    static let collectStripMinTileHeight: CGFloat = 58
    static let collectStripMaxColumns: Int = 4
    static let collectStripSpacing: CGFloat = 6
    static let collectStripSelectionStrokeWidth: CGFloat = 1.5
    static let collectStripLabelOffsetY: CGFloat = 9

    static let tagCloudHorizontalSpacing: CGFloat = 12
    static let tagCloudVerticalSpacing: CGFloat = 8

    /// 无框海报长轴（系列作品与关联推荐）度量，与探索页 3:4 竖版海报语言一致。
    static let shelfPosterWidth: CGFloat = 96
    static let shelfPosterHeight: CGFloat = 128
    static let shelfPosterRadius: CGFloat = ChogumiRadius.md
    static let shelfPosterSpacing: CGFloat = ChogumiSpacing.sm
    static let seriesSlopeHeight: CGFloat = 56
    static let seriesSlopeTopInset: CGFloat = 22
    static let seriesSlopeBottomInset: CGFloat = 8
    static let seriesSlopeCurrentDotRadius: CGFloat = 5.5
    static let seriesSlopePeerDotRadius: CGFloat = 4.2
    static let posterMaxPixelSize: Int = 360

    /// 整理列表与编辑面板图标槽位度量。
    static let arrangeLeadingIconSide: CGFloat = 36
    static let addSheetLeadingIconSide: CGFloat = 34
    static let editorDrawingIconWidth: CGFloat = 22

    /// 局部失败与撤销浮条度量。
    static let retryCircleInnerSide: CGFloat = 34
    static let undoDismissNanoseconds: UInt64 = 4_200_000_000
}
