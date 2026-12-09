import ChogumiModel
import ChogumiUI
import CoreText
import SwiftUI

// MARK: - 26 种统计画法唯一分派入口（主页面与编辑面板画法缩略图共用同一份绘制）

struct StatsDrawingDispatcherView: View {
    let module: StatsModule
    let subject: SubjectBo
    let stats: SubjectStats
    let series: SubjectSeries?
    let recs: [SubjectBo]
    let coverQuality: CoverQuality
    let features: AppFeatures
    let marks: CollectionMarks
    let markOrigin: MarkOrigin
    let container: AppContainer
    var entranceProgress: Double = 1.0
    let onReadoutChanged: @MainActor (String?) -> Void
    let onOpenSubject: @MainActor (Int) -> Void
    let onEditCollection: @MainActor (SubjectBo) -> Void
    let onSelectTag: @MainActor (String) -> Void

    var body: some View {
        switch module.drawing {
        case .ratingBars:
            if let score = stats.score {
                StatsRatingBarsView(
                    score: score,
                    entranceProgress: entranceProgress,
                    onReadoutChanged: onReadoutChanged
                )
            }
        case .ratingRows:
            if let score = stats.score {
                StatsRatingRowsView(
                    score: score,
                    entranceProgress: entranceProgress,
                    onReadoutChanged: onReadoutChanged
                )
            }
        case .ratingDots:
            if let score = stats.score {
                StatsRatingDotsView(score: score, onReadoutChanged: onReadoutChanged)
            }
        case .controversySpectrum:
            if let controversy = stats.controversy {
                StatsControversySpectrumView(controversy: controversy, onReadoutChanged: onReadoutChanged)
            }
        case .controversyCamps:
            if let controversy = stats.controversy {
                StatsControversyCampsView(controversy: controversy, onReadoutChanged: onReadoutChanged)
            }
        case .controversyRidge:
            if let controversy = stats.controversy {
                StatsControversyRidgeView(
                    counts: subject.ratingCounts,
                    controversy: controversy,
                    onReadoutChanged: onReadoutChanged
                )
            }
        case .controversyDial:
            if let controversy = stats.controversy {
                StatsControversyDialView(controversy: controversy, onReadoutChanged: onReadoutChanged)
            }
        case .statusRuler:
            if let score = stats.score, !score.byCollection.isEmpty {
                StatsStatusRulerView(
                    groups: score.byCollection,
                    myRate: score.mine,
                    siteMean: subject.ratingScore,
                    subjectType: subject.type,
                    onReadoutChanged: onReadoutChanged
                )
            }
        case .statusDelta:
            if let score = stats.score, !score.byCollection.isEmpty {
                let rows = score.byCollection.map { group in
                    StatsDivergingRowItem(
                        id: "status:\(group.group.rawValue)",
                        label: group.group.displayLabel(for: subject.type),
                        mean: group.mean,
                        count: group.count,
                        collectionType: group.group
                    )
                }
                let reference = SubjectStatsReadout.referenceScore(
                    subject: subject,
                    groupMeans: score.byCollection.map(\.mean)
                )
                StatsDivergingRowsView(
                    items: rows,
                    referenceMean: reference,
                    labelWidth: SubjectStatsMetrics.statusLabelWidth,
                    onReadoutChanged: onReadoutChanged
                )
            }
        case .collectionFlow:
            if let flow = stats.flow {
                StatsCollectionFlowView(
                    flow: flow,
                    subjectType: subject.type,
                    onReadoutChanged: onReadoutChanged
                )
            }
        case .collectionBar:
            if let flow = stats.flow {
                StatsCollectionBarView(
                    flow: flow,
                    subjectType: subject.type,
                    onReadoutChanged: onReadoutChanged
                )
            }
        case .collectionRing:
            if let flow = stats.flow {
                StatsCollectionRingView(
                    flow: flow,
                    subjectType: subject.type,
                    onReadoutChanged: onReadoutChanged
                )
            }
        case .lifeline:
            if let lifeline = stats.lifeline {
                StatsLifelineView(
                    lifeline: lifeline,
                    subjectType: subject.type,
                    coverQuality: coverQuality,
                    onReadoutChanged: onReadoutChanged,
                    onOpenSubject: onOpenSubject
                )
            }
        case .episodeGrid:
            if let heat = stats.episodeHeat {
                StatsEpisodeGridView(
                    heat: heat,
                    subjectType: subject.type,
                    onReadoutChanged: onReadoutChanged
                )
            }
        case .episodeBars:
            if let heat = stats.episodeHeat {
                StatsEpisodeBarsView(
                    heat: heat,
                    subjectType: subject.type,
                    onReadoutChanged: onReadoutChanged
                )
            }
        case .episodeLine:
            if let heat = stats.episodeHeat {
                let points = heat.cells.map { cell in
                    StatsLineDataPoint(
                        id: "ep:\(cell.episodeId)",
                        label: formatEpisodeSort(cell.sort),
                        value: Double(cell.comments),
                        readout: PreferencesAndStatsDisplayText.discussionUnitTip(
                            sort: cell.sort,
                            comments: cell.comments,
                            subjectType: subject.type
                        )
                    )
                }
                StatsLineChartView(
                    accessibilityLabel: PreferencesAndStatsDisplayText.title(
                        for: .episodeDiscussion,
                        subjectType: subject.type
                    ),
                    points: points,
                    reference: nil,
                    isScoreScale: false,
                    onReadoutChanged: onReadoutChanged
                )
            }
        case .phaseSlope:
            if !stats.airPhases.isEmpty {
                let points = stats.airPhases.map { group in
                    let label = PreferencesAndStatsDisplayText.label(for: group.group)
                    return StatsLineDataPoint(
                        id: "phase:\(group.group.rawValue)",
                        label: label,
                        value: group.mean,
                        readout: String(format: "%@  均分 %.2f  %d 人", label, group.mean, group.count)
                    )
                }
                StatsLineChartView(
                    accessibilityLabel: PreferencesAndStatsDisplayText.label(for: .airPhase),
                    points: points,
                    reference: subject.ratingScore > 0 ? subject.ratingScore : nil,
                    isScoreScale: true,
                    onReadoutChanged: onReadoutChanged
                )
            }
        case .phaseDistributions:
            if !stats.airPhases.isEmpty {
                StatsPhaseDistributionsView(
                    phases: stats.airPhases,
                    onReadoutChanged: onReadoutChanged
                )
            }
        case .collectLine:
            if !stats.totalCollects.isEmpty {
                let points = stats.totalCollects.map { group in
                    let label = PreferencesAndStatsDisplayText.collectGroupLabel(group.group)
                    let range = PreferencesAndStatsDisplayText.collectGroupRange(group.group)
                    return StatsLineDataPoint(
                        id: "collect:\(group.group)",
                        label: label,
                        value: group.mean,
                        readout: String(format: "阅片 %@  均分 %.2f  %d 人", range, group.mean, group.count)
                    )
                }
                StatsLineChartView(
                    accessibilityLabel: PreferencesAndStatsDisplayText.label(for: .totalCollects),
                    points: points,
                    reference: subject.ratingScore > 0 ? subject.ratingScore : nil,
                    isScoreScale: true,
                    onReadoutChanged: onReadoutChanged
                )
            }
        case .collectStrip:
            if !stats.totalCollects.isEmpty {
                let reference = SubjectStatsReadout.referenceScore(
                    subject: subject,
                    groupMeans: stats.totalCollects.map(\.mean)
                )
                StatsCollectStripView(
                    groups: stats.totalCollects,
                    referenceMean: reference,
                    onReadoutChanged: onReadoutChanged
                )
            }
        case .regdateLine:
            if !stats.regdate.isEmpty {
                let points = stats.regdate.map { group in
                    let label = PreferencesAndStatsDisplayText.regdateGroupLabel(group.group)
                    let span = PreferencesAndStatsDisplayText.regdateGroupSpan(group.group)
                    return StatsLineDataPoint(
                        id: "reg:\(group.group)",
                        label: label,
                        value: group.mean,
                        readout: String(format: "注册 %@  均分 %.2f  %d 人", span, group.mean, group.count)
                    )
                }
                StatsLineChartView(
                    accessibilityLabel: PreferencesAndStatsDisplayText.label(for: .regdate),
                    points: points,
                    reference: subject.ratingScore > 0 ? subject.ratingScore : nil,
                    isScoreScale: true,
                    onReadoutChanged: onReadoutChanged
                )
            }
        case .regdateDelta:
            if !stats.regdate.isEmpty {
                let rows = stats.regdate.map { group in
                    StatsDivergingRowItem(
                        id: "regd:\(group.group)",
                        label: PreferencesAndStatsDisplayText.regdateGroupLabel(group.group),
                        mean: group.mean,
                        count: group.count,
                        collectionType: nil
                    )
                }
                let reference = SubjectStatsReadout.referenceScore(
                    subject: subject,
                    groupMeans: stats.regdate.map(\.mean)
                )
                StatsDivergingRowsView(
                    items: rows,
                    referenceMean: reference,
                    labelWidth: SubjectStatsMetrics.statusLabelWidth,
                    onReadoutChanged: onReadoutChanged
                )
            }
        case .tagCloud:
            if !stats.tags.isEmpty {
                StatsTagCloudView(
                    tags: stats.tags,
                    onReadoutChanged: onReadoutChanged,
                    onSelectTag: onSelectTag
                )
            }
        case .tagRank:
            if !stats.tags.isEmpty {
                StatsTagRankView(
                    tags: stats.tags,
                    onReadoutChanged: onReadoutChanged,
                    onSelectTag: onSelectTag
                )
            }
        case .series:
            if let series, !series.isEmpty {
                StatsSeriesShelfView(
                    subject: subject,
                    series: series,
                    features: features,
                    marks: marks,
                    markOrigin: markOrigin,
                    container: container,
                    onOpenSubject: onOpenSubject,
                    onEditCollection: onEditCollection
                )
            }
        case .recommendations:
            if !recs.isEmpty {
                StatsRecommendationsShelfView(
                    recs: recs,
                    features: features,
                    marks: marks,
                    markOrigin: markOrigin,
                    container: container,
                    onOpenSubject: onOpenSubject,
                    onEditCollection: onEditCollection
                )
            }
        }
    }
}

// MARK: - 1. 评分分布（柱状 / 横条 / 百点矩阵）

private struct StatsEntranceProgressHost<Content: View>: View, Animatable {
    var progress: Double
    let content: (Double) -> Content

    init(
        progress: Double,
        @ViewBuilder content: @escaping (Double) -> Content
    ) {
        self.progress = progress
        self.content = content
    }

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let safeProgress = progress.isFinite ? min(max(progress, 0), 1) : 1
        content(safeProgress)
    }
}

struct StatsRatingBarsView: View {
    let score: ScoreCard
    var entranceProgress: Double = 1.0
    let onReadoutChanged: @MainActor (String?) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var activeScore: Int?

    var body: some View {
        let total = max(1, score.counts.reduce(0, +))
        let peak = max(1, score.counts.max() ?? 1)
        let ticks = SubjectStatsGridScale.countTicks(peak: peak)
        let isReducedMotion = reduceMotion

        StatsEntranceProgressHost(progress: entranceProgress) { interpolated in
            let growthScale = isReducedMotion ? 1.0 : interpolated
            let stageOpacity = isReducedMotion ? interpolated : 1.0

            TapChartView<Int, EmptyView>(
                accessibilityLabel: "评分柱状分布",
                onSelectionChanged: { mark in
                    activeScore = mark?.id
                    onReadoutChanged(mark?.accessibilityLabel)
                }
            ) { size in
                let plotRight = max(40, size.width - SubjectStatsMetrics.gridTickTrailingWidth)
                let topY = SubjectStatsMetrics.ratingBarsTopInset
                let baseY = max(topY + 20, size.height - SubjectStatsMetrics.ratingBarsBottomAxisHeight)
                let plotRect = CGRect(x: 0, y: topY, width: plotRight, height: baseY - topY)
                let bars = CountBarLayout.layout(
                    count: score.counts.count,
                    values: score.counts.map(Double.init),
                    in: plotRect,
                    preferredSpacing: 6,
                    minBarWidth: 6
                )

                let marks: [ChartMark<Int>] = bars.map { bar in
                    let value = bar.index + 1
                    let count = score.counts[bar.index]
                    let share = SubjectStatsReadout.formatPercentage(Double(count) / Double(total))
                    let mineSuffix = score.mine == value ? "  我的评分" : ""
                    let readout = "\(String(value)) 分  \(SubjectStatsReadout.formatGroupedCount(count)) 人  占 \(share)\(mineSuffix)"
                    let grownHeight = bar.drawnRect.height * CGFloat(growthScale)
                    let animatedRect = CGRect(
                        x: bar.drawnRect.minX,
                        y: bar.drawnRect.maxY - grownHeight,
                        width: bar.drawnRect.width,
                        height: grownHeight
                    )
                    return ChartMark(
                        id: value,
                        drawnRect: animatedRect,
                        hitRect: CGRect(x: bar.hitRect.minX, y: 0, width: bar.hitRect.width, height: size.height),
                        accessibilityLabel: readout
                    )
                }

                return TapChartLayout(
                    marks: marks,
                    drawBackdrop: { context, canvasSize in
                        for tick in ticks {
                            let y = plotRect.minY + tick.fractionFromTop * plotRect.height
                            var line = Path()
                            line.move(to: CGPoint(x: 0, y: y))
                            line.addLine(to: CGPoint(x: plotRect.maxX, y: y))
                            context.stroke(
                                line,
                                with: .color(ChogumiStatsColors.gridLine),
                                lineWidth: SubjectStatsMetrics.gridLineWidth
                            )
                            let label = context.resolve(
                                Text(verbatim: tick.label)
                                    .font(ChogumiTypography.badge.monospacedDigit())
                                    .foregroundStyle(ChogumiColors.inkTertiary)
                            )
                            context.draw(label, at: CGPoint(x: canvasSize.width, y: y), anchor: .trailing)
                        }
                    },
                    drawMark: { context, mark, isSelected in
                        let value = mark.id
                        let count = score.counts[value - 1]
                        let isMine = score.mine == value
                        let isPeak = count == peak
                        let hasSelection = activeScore != nil
                        let opacity: Double = if hasSelection {
                            isSelected ? 1.0 : 0.28
                        } else {
                            (isPeak || isMine) ? 1.0 : 0.82
                        }

                        let fillColor: Color = if isMine {
                            ChogumiColors.warning
                        } else if isPeak || value >= 8 {
                            ChogumiColors.accent
                        } else if value >= 6 {
                            ChogumiStatsColors.midBar
                        } else {
                            ChogumiStatsColors.mutedBar
                        }

                        let animatedRect = mark.drawnRect
                        if animatedRect.height > 0 {
                            let radius = min(SubjectStatsMetrics.ratingBarCornerRadius, animatedRect.width / 2)
                            let rectPath = Path(roundedRect: animatedRect, cornerRadius: radius, style: .continuous)
                            context.fill(rectPath, with: .color(fillColor.opacity(opacity)))
                        }

                        if isMine, growthScale > 0.02 {
                            let pillWidth = SubjectStatsMetrics.ratingMinePillWidth
                            let pillHeight = SubjectStatsMetrics.ratingMinePillHeight
                            let pillY = max(2, animatedRect.minY - pillHeight - SubjectStatsMetrics.ratingMinePillTopSpacing)
                            let pillRect = CGRect(
                                x: mark.drawnRect.midX - pillWidth / 2,
                                y: pillY,
                                width: pillWidth,
                                height: pillHeight
                            )
                            context.fill(
                                Path(roundedRect: pillRect, cornerRadius: pillHeight / 2, style: .continuous),
                                with: .color(ChogumiColors.warning.opacity(growthScale))
                            )
                            let badgeText = context.resolve(
                                Text(verbatim: "我")
                                    .font(ChogumiTypography.badge.weight(.bold))
                                    .foregroundStyle(ChogumiColors.onAccent.opacity(growthScale))
                            )
                            context.draw(badgeText, at: CGPoint(x: pillRect.midX, y: pillRect.midY), anchor: .center)
                        }

                        let axisColor: Color = if isSelected {
                            ChogumiColors.accent
                        } else if isMine {
                            ChogumiColors.warning
                        } else {
                            ChogumiColors.inkTertiary
                        }
                        let axisLabel = context.resolve(
                            Text(verbatim: String(value))
                                .font(ChogumiTypography.badge.weight((isSelected || isMine) ? .bold : .medium).monospacedDigit())
                                .foregroundStyle(axisColor)
                        )
                        context.draw(
                            axisLabel,
                            at: CGPoint(x: mark.drawnRect.midX, y: baseY + 12),
                            anchor: .center
                        )
                    }
                )
            }
            .opacity(stageOpacity)
        }
        .frame(height: SubjectStatsMetrics.ratingBarsHeight)
    }
}

struct StatsRatingRowsView: View {
    let score: ScoreCard
    var entranceProgress: Double = 1.0
    let onReadoutChanged: @MainActor (String?) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let total = max(1, score.counts.reduce(0, +))
        let peak = max(1, score.counts.max() ?? 1)
        let values = Array((1...10).reversed())
        let rowH = SubjectStatsMetrics.ratingRowHeight
        let gap = SubjectStatsMetrics.ratingRowSpacing
        let totalHeight = CGFloat(values.count) * rowH + CGFloat(max(0, values.count - 1)) * gap
        let isReducedMotion = reduceMotion

        StatsEntranceProgressHost(progress: entranceProgress) { interpolated in
            let growthScale = isReducedMotion ? 1.0 : interpolated
            let stageOpacity = isReducedMotion ? interpolated : 1.0

            TapChartView<Int, EmptyView>(
                accessibilityLabel: "评分横向占比",
                onSelectionChanged: { mark in
                    onReadoutChanged(mark?.accessibilityLabel)
                }
            ) { size in
                let marks: [ChartMark<Int>] = values.enumerated().map { rowIndex, value in
                    let count = score.counts[value - 1]
                    let share = Double(count) / Double(total)
                    let mineSuffix = score.mine == value ? "  我的评分" : ""
                    let readout = "\(String(value)) 分  \(SubjectStatsReadout.formatGroupedCount(count)) 人  占 \(SubjectStatsReadout.formatPercentage(share))\(mineSuffix)"
                    let rowRect = CGRect(
                        x: 0,
                        y: CGFloat(rowIndex) * (rowH + gap),
                        width: size.width,
                        height: rowH
                    )
                    return ChartMark(
                        id: value,
                        drawnRect: rowRect,
                        hitRect: rowRect,
                        accessibilityLabel: readout
                    )
                }

                return TapChartLayout(
                    marks: marks,
                    drawMark: { context, mark, isSelected in
                        let value = mark.id
                        let count = score.counts[value - 1]
                        let share = Double(count) / Double(total)
                        let fraction = Double(count) / Double(peak)
                        let isMine = score.mine == value
                        let isPeak = count == peak
                        let barColor: Color = isMine
                            ? ChogumiColors.warning
                            : (isPeak ? ChogumiColors.accent : ChogumiStatsColors.midBar)

                        let rowRect = mark.drawnRect
                        if isSelected {
                            context.fill(
                                Path(roundedRect: rowRect, cornerRadius: ChogumiRadius.xs, style: .continuous),
                                with: .color(ChogumiColors.surface)
                            )
                        }

                        let pad = SubjectStatsMetrics.ratingRowHorizontalPadding
                        let scoreLabel = context.resolve(
                            Text(verbatim: "\(String(value)) 分")
                                .font(ChogumiTypography.meta.weight(isMine ? .bold : .medium).monospacedDigit())
                                .foregroundStyle(isMine ? ChogumiColors.warning : ChogumiColors.inkSecondary)
                        )
                        context.draw(
                            scoreLabel,
                            at: CGPoint(x: rowRect.minX + pad, y: rowRect.midY),
                            anchor: .leading
                        )

                        let trackX = rowRect.minX + pad + SubjectStatsMetrics.narrowLabelWidth + ChogumiSpacing.xs
                        let trackMaxX = rowRect.maxX - pad - SubjectStatsMetrics.trailingValueWidth - ChogumiSpacing.xs
                        let trackW = max(0, trackMaxX - trackX)
                        let trackH = SubjectStatsMetrics.horizontalRowTrackHeight
                        if trackW > 0 {
                            let trackRect = CGRect(
                                x: trackX,
                                y: rowRect.midY - trackH / 2,
                                width: trackW,
                                height: trackH
                            )
                            context.fill(
                                Path(roundedRect: trackRect, cornerRadius: trackH / 2, style: .continuous),
                                with: .color(ChogumiColors.surfaceRaised)
                            )
                            if count > 0, growthScale > 0 {
                                let targetFillW = min(
                                    trackW,
                                    max(SubjectStatsMetrics.ratingRowMinFillWidth, trackW * CGFloat(fraction))
                                )
                                let fillW = targetFillW * CGFloat(growthScale)
                                if fillW > 0 {
                                    let fillRect = CGRect(x: trackX, y: trackRect.minY, width: fillW, height: trackH)
                                    context.fill(
                                        Path(roundedRect: fillRect, cornerRadius: trackH / 2, style: .continuous),
                                        with: .color(barColor)
                                    )
                                }
                            }
                        }

                        let shareLabel = context.resolve(
                            Text(verbatim: SubjectStatsReadout.formatPercentage(share))
                                .font(ChogumiTypography.meta.weight(.semibold).monospacedDigit())
                                .foregroundStyle(ChogumiColors.inkSecondary)
                        )
                        context.draw(
                            shareLabel,
                            at: CGPoint(x: rowRect.maxX - pad, y: rowRect.midY),
                            anchor: .trailing
                        )
                    }
                )
            }
            .opacity(stageOpacity)
        }
        .frame(height: totalHeight)
    }
}

struct StatsRatingDotsView: View {
    let score: ScoreCard
    let onReadoutChanged: @MainActor (String?) -> Void

    @State private var selectedScore: Int?

    var body: some View {
        if let allocation = SubjectStatsWaffleLayout.allocate(counts: score.counts) {
            VStack(spacing: ChogumiSpacing.xs) {
                TapChartView<Int, EmptyView>(
                    accessibilityLabel: "评分百点矩阵",
                    onSelectionChanged: { mark in
                        if let mark, allocation.expandedScores.indices.contains(mark.id) {
                            selectedScore = allocation.expandedScores[mark.id]
                            onReadoutChanged(mark.accessibilityLabel)
                        } else {
                            selectedScore = nil
                            onReadoutChanged(nil)
                        }
                    }
                ) { size in
                    let cols = SubjectStatsMetrics.ratingWaffleColumns
                    let spacing = SubjectStatsMetrics.ratingWaffleSpacing
                    let cellSide = max(4, (size.width - spacing * CGFloat(cols - 1)) / CGFloat(cols))
                    let step = cellSide + spacing

                    let marks: [ChartMark<Int>] = allocation.expandedScores.enumerated().map { index, dotScore in
                        let col = index % cols
                        let row = index / cols
                        let rect = CGRect(
                            x: CGFloat(col) * step,
                            y: CGFloat(row) * step,
                            width: cellSide,
                            height: cellSide
                        )
                        let pct = allocation.perScoreDots[dotScore - 1]
                        let count = score.counts[dotScore - 1]
                        let readout = "\(String(dotScore)) 分  约占 \(String(pct))%  \(SubjectStatsReadout.formatGroupedCount(count)) 人"
                        return ChartMark(
                            id: index,
                            drawnRect: rect,
                            hitRect: CGRect(
                                x: max(0, rect.minX - spacing / 2),
                                y: max(0, rect.minY - spacing / 2),
                                width: rect.width + spacing,
                                height: rect.height + spacing
                            ),
                            accessibilityLabel: readout,
                            groupKey: "score:\(dotScore)"
                        )
                    }

                    return TapChartLayout(
                        marks: marks,
                        drawMark: { context, mark, isSelected in
                            let dotScore = allocation.expandedScores[mark.id]
                            let isMine = score.mine == dotScore
                            let fraction = Double(dotScore - 1) / 9.0
                            let baseColor: Color = if isMine {
                                ChogumiColors.warning
                            } else if dotScore >= 7 {
                                ChogumiColors.accent
                            } else {
                                ChogumiStatsColors.mutedBar
                            }
                            let baseOpacity: Double = isMine ? 1.0 : (0.42 + fraction * 0.58)
                            let expand = SubjectStatsMetrics.ratingWaffleSelectedExpand
                            let opacity: Double
                            let drawRect: CGRect
                            if selectedScore != nil {
                                if isSelected {
                                    opacity = 1.0
                                    drawRect = mark.drawnRect.insetBy(dx: -expand, dy: -expand)
                                } else {
                                    opacity = 0.20
                                    drawRect = mark.drawnRect
                                }
                            } else {
                                opacity = baseOpacity
                                drawRect = mark.drawnRect
                            }
                            context.fill(Path(ellipseIn: drawRect), with: .color(baseColor.opacity(opacity)))
                        }
                    )
                }
                .aspectRatio(20.0 / 5.0, contentMode: .fit)

                HStack {
                    Text(verbatim: "10 分")
                    Spacer()
                    Text(verbatim: "每点约 1%")
                    Spacer()
                    Text(verbatim: "1 分")
                }
                .font(ChogumiTypography.badge.monospacedDigit())
                .foregroundStyle(ChogumiColors.inkTertiary)
            }
        }
    }
}

// MARK: - 2. 评分争议度（光谱 / 阵营 / 正态山脊 / 刻度表盘）

struct StatsControversySpectrumView: View {
    let controversy: RatingControversy
    let onReadoutChanged: @MainActor (String?) -> Void

    var body: some View {
        let tiers = ControversyTier.allCases
        TapChartView<Int, EmptyView>(
            accessibilityLabel: "评分争议度五档光谱",
            onSelectionChanged: { mark in
                onReadoutChanged(mark?.accessibilityLabel)
            }
        ) { size in
            let gap: CGFloat = 4
            let segWidth = max(12, (size.width - gap * 4) / 5)
            let barY: CGFloat = 18
            let barHeight: CGFloat = 10

            let marks: [ChartMark<Int>] = tiers.enumerated().map { idx, tier in
                let rect = CGRect(
                    x: CGFloat(idx) * (segWidth + gap),
                    y: barY,
                    width: segWidth,
                    height: barHeight
                )
                let label = PreferencesAndStatsDisplayText.label(for: tier)
                let range = PreferencesAndStatsDisplayText.sigmaRangeDescription(for: tier)
                let readout = "\(label)（\(range)）  当前 σ \(String(format: "%.2f", controversy.sigma))"
                return ChartMark(
                    id: idx,
                    drawnRect: rect,
                    hitRect: CGRect(x: rect.minX, y: 0, width: rect.width, height: size.height),
                    accessibilityLabel: readout
                )
            }

            return TapChartLayout(
                marks: marks,
                drawMark: { context, mark, _ in
                    let tier = tiers[mark.id]
                    let active = mark.id <= controversy.tier.rawValue
                    let color = active ? ChogumiStatsColors.tierColor(for: tier) : ChogumiColors.surfaceRaised
                    let path = Path(roundedRect: mark.drawnRect, cornerRadius: barHeight / 2, style: .continuous)
                    context.fill(path, with: .color(color))
                },
                drawForeground: { context, canvasSize in
                    let needleX = min(max(6, CGFloat(controversy.gaugePosition) * canvasSize.width), canvasSize.width - 6)
                    var needle = Path()
                    needle.move(to: CGPoint(x: needleX, y: 8))
                    needle.addLine(to: CGPoint(x: needleX, y: 38))
                    context.stroke(
                        needle,
                        with: .color(ChogumiColors.inkPrimary),
                        style: StrokeStyle(lineWidth: 3.2, lineCap: .round)
                    )
                    context.fill(
                        Path(ellipseIn: CGRect(x: needleX - 4.5, y: barY + barHeight / 2 - 4.5, width: 9, height: 9)),
                        with: .color(ChogumiColors.inkPrimary)
                    )

                    let lowText = context.resolve(
                        Text(verbatim: PreferencesAndStatsDisplayText.label(for: .unanimous))
                            .font(ChogumiTypography.badge)
                            .foregroundStyle(ChogumiColors.inkTertiary)
                    )
                    let midText = context.resolve(
                        Text(verbatim: String(format: "σ %.2f  %@", controversy.sigma, PreferencesAndStatsDisplayText.label(for: controversy.tier)))
                            .font(ChogumiTypography.badge.weight(.semibold).monospacedDigit())
                            .foregroundStyle(ChogumiStatsColors.tierColor(for: controversy.tier))
                    )
                    let highText = context.resolve(
                        Text(verbatim: PreferencesAndStatsDisplayText.label(for: .polarized))
                            .font(ChogumiTypography.badge)
                            .foregroundStyle(ChogumiColors.inkTertiary)
                    )
                    let textY = canvasSize.height - 8
                    context.draw(lowText, at: CGPoint(x: 0, y: textY), anchor: .leading)
                    context.draw(midText, at: CGPoint(x: canvasSize.width / 2, y: textY), anchor: .center)
                    context.draw(highText, at: CGPoint(x: canvasSize.width, y: textY), anchor: .trailing)
                }
            )
        }
        .frame(height: SubjectStatsMetrics.controversySpectrumHeight)
    }
}

struct StatsControversyCampsView: View {
    let controversy: RatingControversy
    let onReadoutChanged: @MainActor (String?) -> Void

    @State private var selectedCamp: Int?

    private struct CampSpec {
        let title: String
        let range: String
        let count: Int64
        let color: Color
        let alignment: HorizontalAlignment
    }

    var body: some View {
        let total = max(1.0, Double(controversy.count))
        let specs: [CampSpec] = [
            CampSpec(
                title: "低评阵营",
                range: "1–4 分",
                count: controversy.camps.indices.contains(0) ? controversy.camps[0] : 0,
                color: ChogumiStatsColors.controversyPolarized,
                alignment: .leading
            ),
            CampSpec(
                title: "中立阵营",
                range: "5–7 分",
                count: controversy.camps.indices.contains(1) ? controversy.camps[1] : 0,
                color: ChogumiColors.surfaceRaised,
                alignment: .center
            ),
            CampSpec(
                title: "高赞阵营",
                range: "8–10 分",
                count: controversy.camps.indices.contains(2) ? controversy.camps[2] : 0,
                color: ChogumiColors.accent,
                alignment: .trailing
            ),
        ]

        VStack(spacing: ChogumiSpacing.xs) {
            HStack(alignment: .lastTextBaseline, spacing: ChogumiSpacing.xs) {
                ForEach(Array(specs.enumerated()), id: \.offset) { index, camp in
                    let share = Double(camp.count) / total
                    let isSelected = selectedCamp == index
                    Button {
                        selectedCamp = isSelected ? nil : index
                    } label: {
                        VStack(alignment: camp.alignment, spacing: 2) {
                            Text(verbatim: SubjectStatsReadout.formatPercentage(share))
                                .font(
                                    index == 1
                                        ? ChogumiTypography.cardTitle.monospacedDigit()
                                        : ChogumiTypography.pageTitle.weight(.bold).monospacedDigit()
                                )
                                .foregroundStyle(index == 1 ? ChogumiColors.inkSecondary : camp.color)
                            Text(verbatim: camp.range)
                                .font(ChogumiTypography.badge.monospacedDigit())
                                .foregroundStyle(ChogumiColors.inkTertiary)
                        }
                        .frame(maxWidth: .infinity, alignment: Alignment(horizontal: camp.alignment, vertical: .bottom))
                        .padding(.vertical, 4)
                        .padding(.horizontal, 6)
                        .background(
                            ChogumiCornerShape(radius: ChogumiRadius.xs)
                                .fill(isSelected ? ChogumiColors.surface : .clear)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            TapChartView<Int, EmptyView>(
                accessibilityLabel: "评分三大阵营比例条",
                selection: $selectedCamp
            ) { size in
                let barHeight = SubjectStatsMetrics.controversyCampsBarHeight
                let barY = max(0, (size.height - barHeight) / 2)
                let stripRect = CGRect(x: 0, y: barY, width: size.width, height: barHeight)
                let segments = ProportionalStripLayout.layout(
                    weights: specs.map { Double($0.count) },
                    in: stripRect,
                    gap: SubjectStatsMetrics.segmentBarGap,
                    minSegmentWidth: SubjectStatsMetrics.segmentBarMinWidth
                )
                let marks: [ChartMark<Int>] = segments.map { seg in
                    ChartMark(
                        id: seg.index,
                        drawnRect: seg.drawnRect,
                        hitRect: CGRect(x: seg.drawnRect.minX, y: 0, width: seg.drawnRect.width, height: size.height),
                        accessibilityLabel: readout(for: seg.index, specs: specs, total: total)
                    )
                }
                return TapChartLayout(
                    marks: marks,
                    drawMark: { context, mark, isSelected in
                        let camp = specs[mark.id]
                        let dimmed = selectedCamp != nil && !isSelected
                        let path = Path(
                            roundedRect: mark.drawnRect,
                            cornerRadius: SubjectStatsMetrics.segmentBarCornerRadius,
                            style: .continuous
                        )
                        context.fill(path, with: .color(camp.color.opacity(dimmed ? 0.28 : 1.0)))
                    }
                )
            }
            .frame(height: SubjectStatsMetrics.controversyCampsStripHitHeight)
        }
        .onChange(of: selectedCamp) { _, next in
            if let next, specs.indices.contains(next) {
                onReadoutChanged(readout(for: next, specs: specs, total: total))
            } else {
                onReadoutChanged(nil)
            }
        }
        .onDisappear {
            selectedCamp = nil
            onReadoutChanged(nil)
        }
    }

    private func readout(for index: Int, specs: [CampSpec], total: Double) -> String {
        let camp = specs[index]
        let share = Double(camp.count) / total
        return "\(camp.title)（\(camp.range)）  \(SubjectStatsReadout.formatGroupedCount(Int(camp.count))) 人  占 \(SubjectStatsReadout.formatPercentage(share))"
    }
}

struct StatsControversyRidgeView: View {
    let counts: [Int]
    let controversy: RatingControversy
    let onReadoutChanged: @MainActor (String?) -> Void

    var body: some View {
        if let curves = SubjectStatsRidgeLayout.build(counts: counts, controversy: controversy) {
            let accentColor = ChogumiStatsColors.tierColor(for: controversy.tier)
            let readout = String(
                format: "均值 %.2f  ±1σ 覆盖 %@ 人群（%d–%d 分）",
                controversy.mean,
                SubjectStatsReadout.formatPercentage(controversy.insideShare),
                controversy.insideLow,
                controversy.insideHigh
            )

            TapChartView<Int, EmptyView>(
                accessibilityLabel: "评分争议度正态山脊对照",
                onSelectionChanged: { mark in
                    onReadoutChanged(mark?.accessibilityLabel)
                }
            ) { size in
                let baseY = size.height - 22
                let topY: CGFloat = 18
                let leftX: CGFloat = 10
                let rightX = max(leftX + 10, size.width - 10)
                func xOf(_ score: Double) -> CGFloat {
                    leftX + CGFloat((score - 1.0) / 9.0) * (rightX - leftX)
                }
                func yOf(_ density: Double) -> CGFloat {
                    baseY - CGFloat(density / curves.peak) * (baseY - topY)
                }

                let mark = ChartMark(
                    id: 0,
                    drawnRect: CGRect(origin: .zero, size: size),
                    accessibilityLabel: readout
                )

                return TapChartLayout(
                    marks: [mark],
                    drawMark: { context, _, _ in
                        var baseline = Path()
                        baseline.move(to: CGPoint(x: leftX, y: baseY))
                        baseline.addLine(to: CGPoint(x: rightX, y: baseY))
                        context.stroke(
                            baseline,
                            with: .color(ChogumiStatsColors.gridLine),
                            lineWidth: SubjectStatsMetrics.gridLineWidth
                        )

                        let bandL = xOf(curves.bandLowScore)
                        let bandR = xOf(curves.bandHighScore)
                        let bandRect = CGRect(x: bandL, y: topY, width: max(0, bandR - bandL), height: baseY - topY)
                        context.fill(
                            Path(roundedRect: bandRect, cornerRadius: 8, style: .continuous),
                            with: .color(accentColor.opacity(0.09))
                        )

                        var refPath = Path()
                        for (idx, density) in curves.reference.enumerated() {
                            let pt = CGPoint(x: xOf(1.0 + Double(idx) / 10.0), y: yOf(density))
                            if idx == 0 { refPath.move(to: pt) } else { refPath.addLine(to: pt) }
                        }
                        context.stroke(
                            refPath,
                            with: .color(ChogumiColors.inkTertiary.opacity(0.75)),
                            style: StrokeStyle(lineWidth: 1.5, dash: [4, 4])
                        )

                        let pts = curves.actual.enumerated().map { CGPoint(x: xOf(Double($0.offset + 1)), y: yOf($0.element)) }
                        var curvePath = Path()
                        if let first = pts.first {
                            curvePath.move(to: first)
                            for i in 1..<pts.count {
                                let p0 = pts[max(0, i - 2)]
                                let p1 = pts[i - 1]
                                let p2 = pts[i]
                                let p3 = pts[min(pts.count - 1, i + 1)]
                                let cp1 = CGPoint(
                                    x: p1.x + (p2.x - p0.x) / 6,
                                    y: min(baseY, max(topY, p1.y + (p2.y - p0.y) / 6))
                                )
                                let cp2 = CGPoint(
                                    x: p2.x - (p3.x - p1.x) / 6,
                                    y: min(baseY, max(topY, p2.y - (p3.y - p1.y) / 6))
                                )
                                curvePath.addCurve(to: p2, control1: cp1, control2: cp2)
                            }
                        }

                        var fillPath = curvePath
                        if let first = pts.first, let last = pts.last {
                            fillPath.addLine(to: CGPoint(x: last.x, y: baseY))
                            fillPath.addLine(to: CGPoint(x: first.x, y: baseY))
                            fillPath.closeSubpath()
                        }
                        context.fill(fillPath, with: .color(accentColor.opacity(0.16)))
                        context.stroke(
                            curvePath,
                            with: .color(accentColor),
                            style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round)
                        )

                        let refCaption = context.resolve(
                            Text(verbatim: "虚线 标准集中参考 σ 0.96")
                                .font(ChogumiTypography.badge)
                                .foregroundStyle(ChogumiColors.inkTertiary)
                        )
                        context.draw(refCaption, at: CGPoint(x: leftX, y: 8), anchor: .leading)

                        for s in 1...10 {
                            let label = context.resolve(
                                Text(verbatim: String(s))
                                    .font(ChogumiTypography.badge.monospacedDigit())
                                    .foregroundStyle(ChogumiColors.inkTertiary)
                            )
                            context.draw(label, at: CGPoint(x: xOf(Double(s)), y: size.height - 8), anchor: .center)
                        }
                    }
                )
            }
            .frame(height: SubjectStatsMetrics.controversyRidgeHeight)
        }
    }
}

struct StatsControversyDialView: View {
    let controversy: RatingControversy
    let onReadoutChanged: @MainActor (String?) -> Void

    var body: some View {
        let tiers = ControversyTier.allCases
        let tierLabel = PreferencesAndStatsDisplayText.label(for: controversy.tier)
        let range = PreferencesAndStatsDisplayText.sigmaRangeDescription(for: controversy.tier)
        let readout = "σ \(String(format: "%.2f", controversy.sigma))  \(tierLabel)（\(range)）  \(String(controversy.count)) 人评分"

        TapChartView<Int, EmptyView>(
            accessibilityLabel: "评分争议度表盘",
            onSelectionChanged: { mark in
                onReadoutChanged(mark?.accessibilityLabel)
            }
        ) { size in
            let mark = ChartMark(
                id: 0,
                drawnRect: CGRect(origin: .zero, size: size),
                accessibilityLabel: readout
            )

            return TapChartLayout(
                marks: [mark],
                drawMark: { context, _, _ in
                    guard size.width > 0 else { return }
                    let radius = max(
                        SubjectStatsMetrics.dialMinRadius,
                        min(size.width / 2 - SubjectStatsMetrics.dialHorizontalInset, SubjectStatsMetrics.dialMaxRadius)
                    )
                    let center = CGPoint(x: size.width / 2, y: size.height - SubjectStatsMetrics.dialBottomInset)

                    for (index, tier) in tiers.enumerated() {
                        let startDeg = 180.0 + Double(index) * 36.0 + 2.5
                        let endDeg = 180.0 + Double(index + 1) * 36.0 - 2.5
                        var arc = Path()
                        arc.addArc(
                            center: center,
                            radius: radius,
                            startAngle: .degrees(startDeg),
                            endAngle: .degrees(endDeg),
                            clockwise: false
                        )
                        let color = index <= controversy.tier.rawValue
                            ? ChogumiStatsColors.tierColor(for: tier)
                            : ChogumiColors.surfaceRaised
                        context.stroke(
                            arc,
                            with: .color(color),
                            style: StrokeStyle(lineWidth: SubjectStatsMetrics.dialArcLineWidth, lineCap: .round)
                        )
                    }

                    // 弧缘指针刻度 + 光点（不穿过中心 σ 数值，任意角度零遮挡）
                    let angle = Double.pi * (1.0 - controversy.gaugePosition)
                    let innerTickR = max(SubjectStatsMetrics.dialDotRadius, radius - SubjectStatsMetrics.dialTickInnerOffset)
                    let outerTickR = radius + SubjectStatsMetrics.dialTickOuterOffset
                    let tickStart = CGPoint(
                        x: center.x + CGFloat(cos(angle)) * innerTickR,
                        y: center.y - CGFloat(sin(angle)) * innerTickR
                    )
                    let tickEnd = CGPoint(
                        x: center.x + CGFloat(cos(angle)) * outerTickR,
                        y: center.y - CGFloat(sin(angle)) * outerTickR
                    )
                    var tickPath = Path()
                    tickPath.move(to: tickStart)
                    tickPath.addLine(to: tickEnd)
                    context.stroke(
                        tickPath,
                        with: .color(ChogumiColors.inkPrimary),
                        style: StrokeStyle(lineWidth: SubjectStatsMetrics.dialTickLineWidth, lineCap: .round)
                    )
                    let dotR = SubjectStatsMetrics.dialDotRadius
                    let dotPos = CGPoint(
                        x: center.x + CGFloat(cos(angle)) * radius,
                        y: center.y - CGFloat(sin(angle)) * radius
                    )
                    context.fill(
                        Path(ellipseIn: CGRect(x: dotPos.x - dotR, y: dotPos.y - dotR, width: dotR * 2, height: dotR * 2)),
                        with: .color(ChogumiColors.inkPrimary)
                    )

                    let sigmaText = context.resolve(
                        Text(verbatim: String(format: "%.2f", controversy.sigma))
                            .font(ChogumiTypography.pageTitle.weight(.bold).monospacedDigit())
                            .foregroundStyle(ChogumiColors.inkPrimary)
                    )
                    context.draw(sigmaText, at: CGPoint(x: center.x, y: center.y - SubjectStatsMetrics.dialSigmaOffsetY), anchor: .center)

                    let tierText = context.resolve(
                        Text(verbatim: tierLabel)
                            .font(ChogumiTypography.badge.weight(.semibold))
                            .foregroundStyle(ChogumiStatsColors.tierColor(for: controversy.tier))
                    )
                    context.draw(tierText, at: CGPoint(x: center.x, y: center.y - SubjectStatsMetrics.dialTierOffsetY), anchor: .center)

                    let leftEnd = context.resolve(
                        Text(verbatim: PreferencesAndStatsDisplayText.label(for: .unanimous))
                            .font(ChogumiTypography.badge)
                            .foregroundStyle(ChogumiColors.inkTertiary)
                    )
                    let rightEnd = context.resolve(
                        Text(verbatim: PreferencesAndStatsDisplayText.label(for: .polarized))
                            .font(ChogumiTypography.badge)
                            .foregroundStyle(ChogumiColors.inkTertiary)
                    )
                    let endY = size.height - SubjectStatsMetrics.dialEndLabelBottomInset
                    context.draw(leftEnd, at: CGPoint(x: max(ChogumiSpacing.xxs, center.x - radius - ChogumiSpacing.xs), y: endY), anchor: .leading)
                    context.draw(rightEnd, at: CGPoint(x: min(size.width - ChogumiSpacing.xxs, center.x + radius + ChogumiSpacing.xs), y: endY), anchor: .trailing)
                }
            )
        }
        .frame(height: SubjectStatsMetrics.controversyDialHeight)
    }
}

// MARK: - 3. 各状态评分（分数标尺 / 均分差值）

struct StatsStatusRulerView: View {
    let groups: [GroupMean<CollectionType>]
    let myRate: Int?
    let siteMean: Double
    let subjectType: SubjectType
    let onReadoutChanged: @MainActor (String?) -> Void

    @State private var selectedGroupKey: String?
    @Environment(\.fontResolutionContext) private var fontResolutionContext

    var body: some View {
        let labelFont = ChogumiTypography.badge.weight(.semibold).monospacedDigit()
        let ctFont = labelFont.resolve(in: fontResolutionContext).ctFont

        TapChartView<String, EmptyView>(
            accessibilityLabel: "各收藏状态均分标尺",
            onSelectionChanged: { mark in
                selectedGroupKey = mark?.groupKey
                onReadoutChanged(mark?.accessibilityLabel)
            }
        ) { size in
            let axisY = SubjectStatsMetrics.statusRulerAxisY
            let leftX = SubjectStatsMetrics.statusRulerHorizontalInset
            let rightX = max(leftX + 10, size.width - SubjectStatsMetrics.statusRulerHorizontalInset)
            func xOf(_ score: Double) -> CGFloat {
                let clamped = min(max(score, 1.0), 10.0)
                return leftX + CGFloat((clamped - 1.0) / 9.0) * (rightX - leftX)
            }

            let centers = groups.map { xOf($0.mean) }
            let labelStrings = groups.map { group in
                "\(group.group.displayLabel(for: subjectType)) \(String(format: "%.2f", group.mean))"
            }
            let measuredWidths = labelStrings.map { measureSingleLineWidth($0, font: ctFont) }
            let placements = SubjectStatsScoreRulerLayout.placeBelowLabels(
                centers: centers,
                widths: measuredWidths,
                canvasWidth: size.width,
                gap: SubjectStatsMetrics.statusRulerLabelGap,
                maxRows: 2
            )

            let haloR = SubjectStatsMetrics.statusRulerDotHaloRadius
            let dotHitHalfW = SubjectStatsMetrics.statusRulerDotHitHalfWidth
            let dotHitHalfH = SubjectStatsMetrics.statusRulerDotHitHalfHeight
            let groupIndexByRaw = Dictionary(
                uniqueKeysWithValues: groups.enumerated().map { (String($0.element.group.rawValue), $0.offset) }
            )

            var marks: [ChartMark<String>] = []
            marks.reserveCapacity(groups.count * 2 + 1)

            for (idx, group) in groups.enumerated() {
                let x = centers[idx]
                let name = group.group.displayLabel(for: subjectType)
                let readout = "\(name)均分 \(String(format: "%.2f", group.mean))  \(SubjectStatsReadout.formatGroupedCount(group.count)) 人评分"
                let groupKey = "g:\(group.group.rawValue)"

                marks.append(
                    ChartMark(
                        id: "dot:\(group.group.rawValue)",
                        drawnRect: CGRect(x: x - haloR, y: axisY - haloR, width: haloR * 2, height: haloR * 2),
                        hitRect: CGRect(x: x - dotHitHalfW, y: axisY - dotHitHalfH, width: dotHitHalfW * 2, height: dotHitHalfH * 2),
                        accessibilityLabel: readout,
                        groupKey: groupKey
                    )
                )

                if let placed = placements[idx] {
                    let labelRect = placed.drawnRect(
                        width: measuredWidths[idx],
                        axisY: axisY,
                        belowGap: SubjectStatsMetrics.statusRulerBelowGap,
                        rowHeight: SubjectStatsMetrics.statusRulerRowHeight
                    )
                    marks.append(
                        ChartMark(
                            id: "label:\(group.group.rawValue)",
                            drawnRect: labelRect,
                            hitRect: labelRect,
                            accessibilityLabel: readout,
                            groupKey: groupKey
                        )
                    )
                }
            }

            if let myRate {
                let mx = xOf(Double(myRate))
                let deltaStr = siteMean > 0 ? String(format: "  相对全站 %+.2f", Double(myRate) - siteMean) : ""
                let mineHalfW = SubjectStatsMetrics.statusRulerMineHitHalfWidth
                marks.append(
                    ChartMark(
                        id: "mine",
                        drawnRect: CGRect(x: mx - haloR, y: axisY - haloR, width: haloR * 2, height: haloR * 2),
                        hitRect: CGRect(
                            x: mx - mineHalfW,
                            y: 0,
                            width: mineHalfW * 2,
                            height: axisY + SubjectStatsMetrics.statusRulerMineHitBottomPadding
                        ),
                        accessibilityLabel: "我的评分 \(String(myRate)) 分\(deltaStr)"
                    )
                )
            }

            return TapChartLayout(
                marks: marks,
                drawBackdrop: { context, canvasSize in
                    var axis = Path()
                    axis.move(to: CGPoint(x: leftX, y: axisY))
                    axis.addLine(to: CGPoint(x: rightX, y: axisY))
                    context.stroke(
                        axis,
                        with: .color(ChogumiColors.strokeStrong),
                        style: StrokeStyle(lineWidth: SubjectStatsMetrics.statusRulerAxisLineWidth, lineCap: .round)
                    )
                    let tickHalf = SubjectStatsMetrics.statusRulerTickHalfHeight
                    for tick in 1...10 {
                        let tx = xOf(Double(tick))
                        var tickPath = Path()
                        tickPath.move(to: CGPoint(x: tx, y: axisY - tickHalf))
                        tickPath.addLine(to: CGPoint(x: tx, y: axisY + tickHalf))
                        context.stroke(tickPath, with: .color(ChogumiColors.strokeStrong), lineWidth: 1)
                    }
                    let oneText = context.resolve(
                        Text(verbatim: "1")
                            .font(ChogumiTypography.badge.monospacedDigit())
                            .foregroundStyle(ChogumiColors.inkTertiary)
                    )
                    let tenText = context.resolve(
                        Text(verbatim: "10")
                            .font(ChogumiTypography.badge.monospacedDigit())
                            .foregroundStyle(ChogumiColors.inkTertiary)
                    )
                    context.draw(oneText, at: CGPoint(x: ChogumiSpacing.xxs, y: axisY), anchor: .leading)
                    context.draw(tenText, at: CGPoint(x: canvasSize.width - 2, y: axisY), anchor: .trailing)

                    for idx in groups.indices {
                        guard let placed = placements[idx] else { continue }
                        let color = ChogumiCollectionStatusSymbol.semanticColor(for: groups[idx].group)
                        let labelRect = placed.drawnRect(
                            width: measuredWidths[idx],
                            axisY: axisY,
                            belowGap: SubjectStatsMetrics.statusRulerBelowGap,
                            rowHeight: SubjectStatsMetrics.statusRulerRowHeight
                        )
                        var stem = Path()
                        stem.move(to: CGPoint(x: centers[idx], y: axisY + haloR))
                        stem.addLine(to: CGPoint(x: centers[idx], y: labelRect.minY))
                        context.stroke(stem, with: .color(color.opacity(0.42)), lineWidth: 1)
                    }
                },
                drawMark: { context, mark, isSelected in
                    if mark.id == "mine", let myRate {
                        guard size.width > 0 else { return }
                        let center = CGPoint(x: mark.drawnRect.midX, y: mark.drawnRect.midY)
                        context.fill(
                            Path(ellipseIn: CGRect(x: center.x - haloR, y: center.y - haloR, width: haloR * 2, height: haloR * 2)),
                            with: .color(ChogumiColors.elevated)
                        )
                        let baseR = isSelected
                            ? SubjectStatsMetrics.statusRulerDotSelectedRadius
                            : SubjectStatsMetrics.statusRulerDotRadius
                        context.fill(
                            Path(ellipseIn: CGRect(x: center.x - baseR, y: center.y - baseR, width: baseR * 2, height: baseR * 2)),
                            with: .color(ChogumiColors.warning)
                        )
                        let pillW = SubjectStatsMetrics.statusRulerMinePillWidth
                        let pillH = SubjectStatsMetrics.statusRulerMinePillHeight
                        let pillX = min(max(0, center.x - pillW / 2), max(0, size.width - pillW))
                        let pillRect = CGRect(
                            x: pillX,
                            y: SubjectStatsMetrics.statusRulerMinePillTopY,
                            width: pillW,
                            height: pillH
                        )
                        context.fill(
                            Path(roundedRect: pillRect, cornerRadius: pillH / 2, style: .continuous),
                            with: .color(ChogumiColors.warning)
                        )
                        let text = context.resolve(
                            Text(verbatim: "我 \(String(myRate))")
                                .font(ChogumiTypography.badge.weight(.bold).monospacedDigit())
                                .foregroundStyle(ChogumiColors.onAccent)
                        )
                        context.draw(text, at: CGPoint(x: pillRect.midX, y: pillRect.midY), anchor: .center)
                    } else if mark.id.hasPrefix("dot:") {
                        let rawKey = String(mark.id.dropFirst(4))
                        guard let idx = groupIndexByRaw[rawKey] else { return }
                        let group = groups[idx]
                        let center = CGPoint(x: mark.drawnRect.midX, y: mark.drawnRect.midY)
                        context.fill(
                            Path(ellipseIn: CGRect(x: center.x - haloR, y: center.y - haloR, width: haloR * 2, height: haloR * 2)),
                            with: .color(ChogumiColors.elevated)
                        )
                        let color = ChogumiCollectionStatusSymbol.semanticColor(for: group.group)
                        let dotR = isSelected
                            ? SubjectStatsMetrics.statusRulerDotSelectedRadius
                            : SubjectStatsMetrics.statusRulerDotRadius
                        context.fill(
                            Path(ellipseIn: CGRect(x: center.x - dotR, y: center.y - dotR, width: dotR * 2, height: dotR * 2)),
                            with: .color(color)
                        )
                    } else if mark.id.hasPrefix("label:") {
                        let rawKey = String(mark.id.dropFirst(6))
                        guard let idx = groupIndexByRaw[rawKey] else { return }
                        let group = groups[idx]
                        let color = ChogumiCollectionStatusSymbol.semanticColor(for: group.group)
                        if isSelected {
                            let bgRect = mark.drawnRect.insetBy(
                                dx: -SubjectStatsMetrics.statusRulerLabelHighlightPaddingX,
                                dy: -SubjectStatsMetrics.statusRulerLabelHighlightPaddingY
                            )
                            context.fill(
                                Path(roundedRect: bgRect, cornerRadius: ChogumiRadius.xs, style: .continuous),
                                with: .color(ChogumiColors.surface)
                            )
                        }
                        let resolved = context.resolve(
                            Text(verbatim: labelStrings[idx])
                                .font(ChogumiTypography.badge.weight(isSelected ? .bold : .semibold).monospacedDigit())
                                .foregroundStyle(color)
                        )
                        context.draw(resolved, at: CGPoint(x: mark.drawnRect.minX, y: mark.drawnRect.midY), anchor: .leading)
                    }
                },
                drawForeground: { context, _ in
                    // 同均值重叠时确保当前选中的状态圆点恒绘制在最上层，避免被后续同位点遮挡。
                    guard let selectedGroupKey, selectedGroupKey.hasPrefix("g:") else { return }
                    let rawKey = String(selectedGroupKey.dropFirst(2))
                    guard let idx = groupIndexByRaw[rawKey] else { return }
                    let center = CGPoint(x: centers[idx], y: axisY)
                    let color = ChogumiCollectionStatusSymbol.semanticColor(for: groups[idx].group)
                    context.fill(
                        Path(ellipseIn: CGRect(x: center.x - haloR, y: center.y - haloR, width: haloR * 2, height: haloR * 2)),
                        with: .color(ChogumiColors.elevated)
                    )
                    let dotR = SubjectStatsMetrics.statusRulerDotSelectedRadius
                    context.fill(
                        Path(ellipseIn: CGRect(x: center.x - dotR, y: center.y - dotR, width: dotR * 2, height: dotR * 2)),
                        with: .color(color)
                    )
                }
            )
        }
        .frame(height: SubjectStatsMetrics.statusRulerHeight)
    }

    private func measureSingleLineWidth(_ text: String, font: CTFont) -> CGFloat {
        let attributed = NSAttributedString(
            string: text,
            attributes: [.font: font]
        )
        let line = CTLineCreateWithAttributedString(attributed)
        return ceil(CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)))
    }
}

struct StatsDivergingRowItem: Identifiable, Sendable {
    let id: String
    let label: String
    let mean: Double
    let count: Int
    let collectionType: CollectionType?
}

struct StatsDivergingRowsView: View {
    let items: [StatsDivergingRowItem]
    let referenceMean: Double
    let labelWidth: CGFloat
    let onReadoutChanged: @MainActor (String?) -> Void

    var body: some View {
        let maxAbs = max(0.5, items.map { abs($0.mean - referenceMean) }.max() ?? 0.5)
        let rowH = SubjectStatsMetrics.divergingRowHeight
        let gap = SubjectStatsMetrics.divergingRowSpacing
        let totalHeight = CGFloat(items.count) * rowH + CGFloat(max(0, items.count - 1)) * gap

        TapChartView<String, EmptyView>(
            accessibilityLabel: "各分群相对全站均分差值",
            onSelectionChanged: { mark in
                onReadoutChanged(mark?.accessibilityLabel)
            }
        ) { size in
            let itemByID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
            let marks: [ChartMark<String>] = items.enumerated().map { rowIndex, item in
                let delta = item.mean - referenceMean
                let readout = "\(item.label)  均分 \(String(format: "%.2f", item.mean))  相对全站 \(String(format: "%+.2f", delta))  \(SubjectStatsReadout.formatGroupedCount(item.count)) 人"
                let rowRect = CGRect(
                    x: 0,
                    y: CGFloat(rowIndex) * (rowH + gap),
                    width: size.width,
                    height: rowH
                )
                return ChartMark(
                    id: item.id,
                    drawnRect: rowRect,
                    hitRect: rowRect,
                    accessibilityLabel: readout
                )
            }

            return TapChartLayout(
                marks: marks,
                drawMark: { context, mark, isSelected in
                    guard let item = itemByID[mark.id] else { return }
                    let delta = item.mean - referenceMean
                    let ratio = min(1.0, abs(delta) / maxAbs)
                    let color: Color = if let collectionType = item.collectionType {
                        ChogumiCollectionStatusSymbol.semanticColor(for: collectionType)
                    } else {
                        delta >= 0 ? ChogumiColors.accent : ChogumiStatsColors.controversyPolarized
                    }

                    let rowRect = mark.drawnRect
                    if isSelected {
                        context.fill(
                            Path(roundedRect: rowRect, cornerRadius: ChogumiRadius.xs, style: .continuous),
                            with: .color(ChogumiColors.surface)
                        )
                    }

                    let pad = SubjectStatsMetrics.divergingRowHorizontalPadding
                    var textX = rowRect.minX + pad
                    if let collectionType = item.collectionType {
                        let glyphSide = SubjectStatsMetrics.statusIconSmallSize
                        let glyphRect = CGRect(
                            x: textX,
                            y: rowRect.midY - glyphSide / 2,
                            width: glyphSide,
                            height: glyphSide
                        )
                        context.fill(Path(ellipseIn: glyphRect), with: .color(color))
                        if let symbolName = ChogumiCollectionStatusSymbol.symbolName(for: collectionType) {
                            let icon = context.resolve(
                                Text(Image(systemName: symbolName))
                                    .font(.system(size: max(8, glyphSide * 0.52), weight: .bold))
                                    .foregroundStyle(ChogumiColors.onAccent)
                            )
                            context.draw(
                                icon,
                                at: CGPoint(
                                    x: glyphRect.midX + ChogumiCollectionStatusSymbol.opticalOffsetX(for: collectionType),
                                    y: glyphRect.midY
                                ),
                                anchor: .center
                            )
                        }
                        textX += glyphSide + SubjectStatsMetrics.divergingLabelGlyphSpacing
                    }

                    let label = context.resolve(
                        Text(verbatim: item.label)
                            .font(ChogumiTypography.meta.weight(.medium))
                            .foregroundStyle(ChogumiColors.inkSecondary)
                    )
                    context.draw(label, at: CGPoint(x: textX, y: rowRect.midY), anchor: .leading)

                    let trackX = rowRect.minX + pad + labelWidth + ChogumiSpacing.xs
                    let trackMaxX = rowRect.maxX - pad - SubjectStatsMetrics.trailingValueWidth - ChogumiSpacing.xs
                    let trackW = max(0, trackMaxX - trackX)
                    if trackW > 0 {
                        let midX = trackX + trackW / 2
                        let halfMax = max(0, trackW / 2 - SubjectStatsMetrics.divergingAxisVerticalInset)
                        let axisH = SubjectStatsMetrics.divergingRowTrackHeight - SubjectStatsMetrics.divergingAxisVerticalInset * 2
                        let axisRect = CGRect(
                            x: midX - SubjectStatsMetrics.divergingAxisWidth / 2,
                            y: rowRect.midY - axisH / 2,
                            width: SubjectStatsMetrics.divergingAxisWidth,
                            height: axisH
                        )
                        context.fill(Path(axisRect), with: .color(ChogumiColors.strokeStrong))

                        let barW = min(halfMax, max(SubjectStatsMetrics.divergingMinBarWidth, halfMax * CGFloat(ratio)))
                        let barH = SubjectStatsMetrics.divergingBarHeight
                        let barX = delta >= 0 ? midX : (midX - barW)
                        let barRect = CGRect(x: barX, y: rowRect.midY - barH / 2, width: barW, height: barH)
                        context.fill(
                            Path(roundedRect: barRect, cornerRadius: barH / 2, style: .continuous),
                            with: .color(color)
                        )
                    }

                    let deltaLabel = context.resolve(
                        Text(verbatim: String(format: "%+.2f", delta))
                            .font(ChogumiTypography.meta.weight(.semibold).monospacedDigit())
                            .foregroundStyle(color)
                    )
                    context.draw(
                        deltaLabel,
                        at: CGPoint(x: rowRect.maxX - pad, y: rowRect.midY),
                        anchor: .trailing
                    )
                }
            )
        }
        .frame(height: totalHeight)
    }
}

// MARK: - 4. 收藏状态去向（桑基流向 / 分段比例 / 环形占比）

struct StatsCollectionFlowView: View {
    let flow: FlowCard
    let subjectType: SubjectType
    let onReadoutChanged: @MainActor (String?) -> Void

    @State private var selectedBranch: CollectionType?

    var body: some View {
        let lanes = SubjectStatsFlowLayout.lanes(
            shares: flow.branches.map(\.share),
            nodeBudget: SubjectStatsMetrics.flowNodeBudget,
            minNodeHeight: SubjectStatsMetrics.flowMinNodeHeight,
            minLineHeight: SubjectStatsMetrics.flowMinLineHeight,
            rowGap: SubjectStatsMetrics.flowRowGap
        )
        let flowTotal = lanes.last.map { $0.top + $0.height } ?? 100
        let totalHeight = flowTotal + SubjectStatsMetrics.flowFooterGap + 20

        TapChartView<CollectionType, EmptyView>(
            accessibilityLabel: PreferencesAndStatsDisplayText.title(for: .collection, subjectType: subjectType),
            onSelectionChanged: { mark in
                selectedBranch = mark?.id
                onReadoutChanged(mark?.accessibilityLabel)
            }
        ) { size in
            let trunkRight = SubjectStatsMetrics.flowTrunkWidth
            let nodeLeft = size.width * SubjectStatsMetrics.flowNodeRatioX
            let nodeW = SubjectStatsMetrics.flowNodeWidth
            let textLeft = nodeLeft + nodeW + 8

            let marks: [ChartMark<CollectionType>] = zip(flow.branches, lanes).map { branch, lane in
                let name = branch.type.displayLabel(for: subjectType)
                let share = SubjectStatsReadout.formatPercentage(branch.share)
                let readout = "\(name)  \(SubjectStatsReadout.formatGroupedCount(branch.count)) 人  占 \(share)"
                return ChartMark(
                    id: branch.type,
                    drawnRect: CGRect(x: nodeLeft, y: lane.top, width: max(1, size.width - nodeLeft), height: lane.height),
                    hitRect: CGRect(x: 0, y: lane.top, width: size.width, height: lane.height),
                    accessibilityLabel: readout
                )
            }

            return TapChartLayout(
                marks: marks,
                drawBackdrop: { context, _ in
                    let trunkRect = CGRect(x: 0, y: 0, width: trunkRight, height: flowTotal)
                    context.fill(
                        Path(roundedRect: trunkRect, cornerRadius: 4, style: .continuous),
                        with: .color(ChogumiColors.accent)
                    )
                    var fromTop: CGFloat = 0
                    let midX = (trunkRight + nodeLeft) / 2
                    for (branch, lane) in zip(flow.branches, lanes) {
                        let fromH = CGFloat(branch.share) * flowTotal
                        let toTop = lane.nodeTop
                        var ribbon = Path()
                        ribbon.move(to: CGPoint(x: trunkRight, y: fromTop))
                        ribbon.addCurve(
                            to: CGPoint(x: nodeLeft, y: toTop),
                            control1: CGPoint(x: midX, y: fromTop),
                            control2: CGPoint(x: midX, y: toTop)
                        )
                        ribbon.addLine(to: CGPoint(x: nodeLeft, y: toTop + lane.nodeHeight))
                        ribbon.addCurve(
                            to: CGPoint(x: trunkRight, y: fromTop + fromH),
                            control1: CGPoint(x: midX, y: toTop + lane.nodeHeight),
                            control2: CGPoint(x: midX, y: fromTop + fromH)
                        )
                        ribbon.closeSubpath()

                        let color = ChogumiCollectionStatusSymbol.semanticColor(for: branch.type)
                        let alpha: Double = if let selectedBranch {
                            selectedBranch == branch.type ? 0.52 : 0.12
                        } else {
                            SubjectStatsMetrics.flowRibbonOpacity
                        }
                        context.fill(ribbon, with: .color(color.opacity(alpha)))
                        fromTop += fromH
                    }
                },
                drawMark: { context, mark, isSelected in
                    guard let idx = flow.branches.firstIndex(where: { $0.type == mark.id }) else { return }
                    let branch = flow.branches[idx]
                    let lane = lanes[idx]
                    let color = ChogumiCollectionStatusSymbol.semanticColor(for: branch.type)
                    let dimmed = selectedBranch != nil && !isSelected

                    let nodeRect = CGRect(x: nodeLeft, y: lane.nodeTop, width: nodeW, height: lane.nodeHeight)
                    context.fill(
                        Path(roundedRect: nodeRect, cornerRadius: 3.5, style: .continuous),
                        with: .color(color.opacity(dimmed ? 0.35 : 1.0))
                    )

                    let name = context.resolve(
                        Text(verbatim: branch.type.displayLabel(for: subjectType))
                            .font(ChogumiTypography.meta.weight(.semibold))
                            .foregroundStyle(color.opacity(dimmed ? 0.45 : 1.0))
                    )
                    let countText = context.resolve(
                        Text(verbatim: SubjectStatsReadout.formatGroupedCount(branch.count))
                            .font(ChogumiTypography.meta.weight(.semibold).monospacedDigit())
                            .foregroundStyle(ChogumiColors.inkPrimary.opacity(dimmed ? 0.45 : 1.0))
                    )
                    let shareText = context.resolve(
                        Text(verbatim: SubjectStatsReadout.formatPercentage(branch.share))
                            .font(ChogumiTypography.meta.monospacedDigit())
                            .foregroundStyle(ChogumiColors.inkSecondary.opacity(dimmed ? 0.45 : 1.0))
                    )
                    let nameWidth = ceil(name.measure(in: CGSize(width: size.width, height: 32)).width)
                    let countX = textLeft + nameWidth + 8
                    let shareWidth = ceil(shareText.measure(in: CGSize(width: size.width, height: 32)).width)
                    let countWidth = ceil(countText.measure(in: CGSize(width: size.width, height: 32)).width)
                    context.draw(name, at: CGPoint(x: textLeft, y: lane.centerY), anchor: .leading)
                    if countX + countWidth + 8 <= size.width - shareWidth {
                        context.draw(countText, at: CGPoint(x: countX, y: lane.centerY), anchor: .leading)
                    }
                    context.draw(shareText, at: CGPoint(x: size.width, y: lane.centerY), anchor: .trailing)
                },
                drawForeground: { context, canvasSize in
                    let footerY = flowTotal + SubjectStatsMetrics.flowFooterGap + 7
                    let startedVerb = PreferencesAndStatsDisplayText.startedCollectionVerb(for: subjectType)
                    let startedText = context.resolve(
                        Text(verbatim: "\(startedVerb) \(SubjectStatsReadout.formatGroupedCount(flow.started))")
                            .font(ChogumiTypography.meta.weight(.medium).monospacedDigit())
                            .foregroundStyle(ChogumiColors.inkSecondary)
                    )
                    let startedW = ceil(startedText.measure(in: CGSize(width: canvasSize.width, height: 32)).width)
                    context.draw(startedText, at: CGPoint(x: 0, y: footerY), anchor: .leading)

                    let wishColor = ChogumiCollectionStatusSymbol.semanticColor(for: .wish)
                    let wishName = CollectionType.wish.displayLabel(for: subjectType)
                    let wishText = context.resolve(
                        Text(verbatim: "\(wishName) \(SubjectStatsReadout.formatGroupedCount(flow.wish))")
                            .font(ChogumiTypography.meta.weight(.semibold).monospacedDigit())
                            .foregroundStyle(wishColor)
                    )
                    let wishTextW = ceil(wishText.measure(in: CGSize(width: canvasSize.width, height: 32)).width)
                    let naturalWishX = max(nodeLeft, startedW + 10)
                    if naturalWishX + nodeW + 8 + wishTextW <= canvasSize.width {
                        let wishRect = CGRect(x: naturalWishX, y: footerY - 7, width: nodeW, height: 14)
                        context.stroke(
                            Path(roundedRect: wishRect, cornerRadius: 3, style: .continuous),
                            with: .color(wishColor),
                            style: StrokeStyle(lineWidth: 1.5, dash: [3, 2])
                        )
                        context.draw(wishText, at: CGPoint(x: naturalWishX + nodeW + 8, y: footerY), anchor: .leading)
                    } else {
                        context.draw(wishText, at: CGPoint(x: canvasSize.width, y: footerY), anchor: .trailing)
                    }
                }
            )
        }
        .frame(height: totalHeight)
    }
}

struct StatsCollectionBarView: View {
    let flow: FlowCard
    let subjectType: SubjectType
    let onReadoutChanged: @MainActor (String?) -> Void

    @State private var selectedType: CollectionType?

    var body: some View {
        VStack(spacing: ChogumiSpacing.xs) {
            TapChartView<CollectionType, EmptyView>(
                accessibilityLabel: PreferencesAndStatsDisplayText.title(for: .collection, subjectType: subjectType),
                selection: $selectedType
            ) { size in
                let barHeight = SubjectStatsMetrics.collectionSegmentBarHeight
                let barY = max(0, (size.height - barHeight) / 2)
                let stripRect = CGRect(x: 0, y: barY, width: size.width, height: barHeight)
                let segments = ProportionalStripLayout.layout(
                    weights: flow.branches.map { Double($0.count) },
                    in: stripRect,
                    gap: SubjectStatsMetrics.segmentBarGap,
                    minSegmentWidth: SubjectStatsMetrics.segmentBarMinWidth
                )
                let marks: [ChartMark<CollectionType>] = segments.map { seg in
                    let branch = flow.branches[seg.index]
                    return ChartMark(
                        id: branch.type,
                        drawnRect: seg.drawnRect,
                        hitRect: CGRect(x: seg.drawnRect.minX, y: 0, width: seg.drawnRect.width, height: size.height),
                        accessibilityLabel: readout(for: branch)
                    )
                }
                return TapChartLayout(
                    marks: marks,
                    drawMark: { context, mark, isSelected in
                        let dimmed = selectedType != nil && !isSelected
                        let path = Path(
                            roundedRect: mark.drawnRect,
                            cornerRadius: SubjectStatsMetrics.segmentBarCornerRadius,
                            style: .continuous
                        )
                        let color = ChogumiCollectionStatusSymbol.semanticColor(for: mark.id)
                        context.fill(path, with: .color(color.opacity(dimmed ? 0.26 : 1.0)))
                    }
                )
            }
            .frame(height: SubjectStatsMetrics.collectionSegmentStripHitHeight)

            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: ChogumiSpacing.xs),
                    GridItem(.flexible(), spacing: ChogumiSpacing.xs),
                ],
                spacing: 6
            ) {
                ForEach(flow.branches, id: \.type) { branch in
                    StatsCollectionLegendRow(
                        branch: branch,
                        subjectType: subjectType,
                        trailingText: SubjectStatsReadout.formatPercentage(branch.share),
                        isSelected: selectedType == branch.type,
                        onTap: {
                            selectedType = selectedType == branch.type ? nil : branch.type
                        }
                    )
                }
            }
        }
        .onChange(of: selectedType) { _, next in
            if let next, let branch = flow.branches.first(where: { $0.type == next }) {
                onReadoutChanged(readout(for: branch))
            } else {
                onReadoutChanged(nil)
            }
        }
        .onDisappear {
            selectedType = nil
            onReadoutChanged(nil)
        }
    }

    private func readout(for branch: FlowBranch) -> String {
        let name = branch.type.displayLabel(for: subjectType)
        return "\(name)  \(SubjectStatsReadout.formatGroupedCount(branch.count)) 人  占 \(SubjectStatsReadout.formatPercentage(branch.share))"
    }
}

struct StatsCollectionRingView: View {
    let flow: FlowCard
    let subjectType: SubjectType
    let onReadoutChanged: @MainActor (String?) -> Void

    @State private var selectedType: CollectionType?

    var body: some View {
        let doneShare = flow.branches.first(where: { $0.type == .done })?.share ?? 0
        let sampleSelection = Binding<Int?>(
            get: {
                guard let selectedType,
                      let idx = flow.branches.firstIndex(where: { $0.type == selectedType }) else {
                    return nil
                }
                return SubjectStatsRingLayout.firstSampleID(forBranchIndex: idx)
            },
            set: { nextSampleID in
                guard let nextSampleID else {
                    selectedType = nil
                    return
                }
                let idx = SubjectStatsRingLayout.branchIndex(fromSampleID: nextSampleID)
                selectedType = flow.branches.indices.contains(idx) ? flow.branches[idx].type : nil
            }
        )

        HStack(spacing: ChogumiSpacing.md) {
            ZStack {
                TapChartView<Int, EmptyView>(
                    accessibilityLabel: PreferencesAndStatsDisplayText.title(for: .collection, subjectType: subjectType),
                    tapSlop: SubjectStatsMetrics.collectionRingTapSlop,
                    selection: sampleSelection
                ) { size in
                    let samples = SubjectStatsRingLayout.layout(
                        shares: flow.branches.map(\.share),
                        in: size,
                        lineWidth: SubjectStatsMetrics.collectionRingLineWidth,
                        gapDegrees: SubjectStatsMetrics.collectionRingGapDegrees,
                        maxSampleDegrees: SubjectStatsMetrics.collectionRingSampleDegrees,
                        hitPadding: SubjectStatsMetrics.collectionRingHitPadding
                    )
                    let sampleByID = Dictionary(uniqueKeysWithValues: samples.map { ($0.id, $0) })
                    let marks: [ChartMark<Int>] = samples.compactMap { sample in
                        guard flow.branches.indices.contains(sample.branchIndex) else { return nil }
                        let branch = flow.branches[sample.branchIndex]
                        return ChartMark(
                            id: sample.id,
                            drawnRect: sample.drawnRect,
                            hitRect: sample.hitRect,
                            accessibilityLabel: readout(for: branch),
                            groupKey: "branch:\(branch.type.rawValue)"
                        )
                    }
                    let center = CGPoint(x: size.width / 2, y: size.height / 2)
                    let radius = max(0, min(size.width, size.height) / 2 - SubjectStatsMetrics.collectionRingLineWidth / 2)

                    return TapChartLayout(
                        marks: marks,
                        drawMark: { context, mark, isSelected in
                            guard let sample = sampleByID[mark.id],
                                  sample.isFirstInBranch,
                                  flow.branches.indices.contains(sample.branchIndex),
                                  radius > 0
                            else {
                                return
                            }
                            let branch = flow.branches[sample.branchIndex]
                            var arc = Path()
                            arc.addArc(
                                center: center,
                                radius: radius,
                                startAngle: .degrees(sample.startDegrees),
                                endAngle: .degrees(sample.startDegrees + sample.sweepDegrees),
                                clockwise: false
                            )
                            let dimmed = selectedType != nil && !isSelected
                            let color = ChogumiCollectionStatusSymbol.semanticColor(for: branch.type)
                            context.stroke(
                                arc,
                                with: .color(color.opacity(dimmed ? 0.25 : 1.0)),
                                style: StrokeStyle(
                                    lineWidth: SubjectStatsMetrics.collectionRingLineWidth,
                                    lineCap: .butt
                                )
                            )
                        }
                    )
                }
                .frame(
                    width: SubjectStatsMetrics.collectionRingSize,
                    height: SubjectStatsMetrics.collectionRingSize
                )

                VStack(spacing: 1) {
                    Text(verbatim: SubjectStatsReadout.formatPercentage(doneShare))
                        .font(ChogumiTypography.cardTitle.weight(.bold).monospacedDigit())
                        .foregroundStyle(ChogumiColors.inkPrimary)
                    Text(verbatim: "完结率")
                        .font(ChogumiTypography.badge)
                        .foregroundStyle(ChogumiColors.inkTertiary)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }

            VStack(spacing: 4) {
                ForEach(flow.branches, id: \.type) { branch in
                    StatsCollectionLegendRow(
                        branch: branch,
                        subjectType: subjectType,
                        trailingText: SubjectStatsReadout.formatGroupedCount(branch.count),
                        isSelected: selectedType == branch.type,
                        onTap: {
                            selectedType = selectedType == branch.type ? nil : branch.type
                        }
                    )
                }
            }
            .frame(maxWidth: .infinity)
        }
        .onChange(of: selectedType) { _, next in
            if let next, let branch = flow.branches.first(where: { $0.type == next }) {
                onReadoutChanged(readout(for: branch))
            } else {
                onReadoutChanged(nil)
            }
        }
        .onDisappear {
            selectedType = nil
            onReadoutChanged(nil)
        }
    }

    private func readout(for branch: FlowBranch) -> String {
        let name = branch.type.displayLabel(for: subjectType)
        return "\(name)  \(SubjectStatsReadout.formatGroupedCount(branch.count)) 人  占 \(SubjectStatsReadout.formatPercentage(branch.share))"
    }
}

private struct StatsCollectionLegendRow: View {
    let branch: FlowBranch
    let subjectType: SubjectType
    let trailingText: String
    let isSelected: Bool
    let onTap: @MainActor () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 6) {
                StatsStatusCircleGlyph(
                    collectionType: branch.type,
                    side: SubjectStatsMetrics.statusIconBadgeSize
                )
                Text(verbatim: branch.type.displayLabel(for: subjectType))
                    .font(ChogumiTypography.meta.weight(.semibold))
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(verbatim: trailingText)
                    .font(ChogumiTypography.meta.weight(.semibold).monospacedDigit())
                    .foregroundStyle(ChogumiColors.inkSecondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                ChogumiCornerShape(radius: ChogumiRadius.xs)
                    .fill(isSelected ? ChogumiColors.surface : .clear)
            )
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// 复用全应用唯一 `ChogumiCollectionStatusIcon` 渲染五态圆标（不单靠颜色传递状态语义）。
struct StatsStatusCircleGlyph: View {
    let collectionType: CollectionType
    let side: CGFloat

    var body: some View {
        ZStack {
            Circle()
                .fill(ChogumiCollectionStatusSymbol.semanticColor(for: collectionType))
            ChogumiCollectionStatusIcon(
                collectionType: collectionType,
                font: .system(size: max(8, side * 0.52), weight: .bold, design: .default),
                imageScale: .small,
                tint: .white,
                appliesOpticalOffset: true
            )
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }
}
