import ChogumiModel
import ChogumiUI
import SwiftUI

// MARK: - 5. 作品的一生（三段生命线 + 逐集讨论柱 + 续作迷你封面 + 今日收藏速度）

struct StatsLifelineView: View {
    let lifeline: LifelineCard
    let subjectType: SubjectType
    let coverQuality: CoverQuality
    let onReadoutChanged: @MainActor (String?) -> Void
    let onOpenSubject: @MainActor (Int) -> Void

    var body: some View {
        let episodes = lifeline.episodes
        let rawPeak = episodes.map(\.comments).max() ?? 0
        let peak = max(1, rawPeak)
        let peakIndex = rawPeak > 0 ? episodes.firstIndex { $0.comments == rawPeak } : nil
        let firstDate = episodes.first?.airdate
        let startLabel = firstDate.map { "\(String($0.year)) 年 \(String($0.month)) 月" } ?? ""
        let paceLabel = lifeline.pace.map(PreferencesAndStatsDisplayText.paceLabel)

        ZStack(alignment: .topLeading) {
            TapChartView<Int, EmptyView>(
                accessibilityLabel: "这部作品的一生时间线",
                onSelectionChanged: { mark in
                    onReadoutChanged(mark?.accessibilityLabel)
                }
            ) { size in
                let gap = SubjectStatsMetrics.lifelineChamberGap
                let baseY = SubjectStatsMetrics.lifelineBaseY
                let beforeEnd = max(size.width * SubjectStatsMetrics.lifelineBeforeRatio, SubjectStatsMetrics.lifelineBeforeMinWidth)
                let airingEnd = lifeline.ended
                    ? max(beforeEnd + SubjectStatsMetrics.lifelineAiringMinWidth, size.width * SubjectStatsMetrics.lifelineAiringRatio)
                    : size.width

                let beforeRect = CGRect(x: 0, y: 0, width: max(0, beforeEnd - gap / 2), height: baseY)
                let airingRect = CGRect(
                    x: beforeEnd + gap / 2,
                    y: 0,
                    width: max(0, (lifeline.ended ? airingEnd - gap / 2 : size.width) - (beforeEnd + gap / 2)),
                    height: baseY
                )
                let afterRect: CGRect? = lifeline.ended
                    ? CGRect(x: airingEnd + gap / 2, y: 0, width: max(0, size.width - (airingEnd + gap / 2)), height: baseY)
                    : nil

                let barInset = SubjectStatsMetrics.lifelineBarAreaHorizontalInset
                let barHeight = SubjectStatsMetrics.lifelineBarAreaHeight
                let barArea = CGRect(
                    x: airingRect.minX + barInset,
                    y: baseY - barHeight,
                    width: max(barInset, airingRect.width - barInset * 2),
                    height: barHeight
                )
                let bars = CountBarLayout.layout(
                    count: episodes.count,
                    values: episodes.map { Double($0.comments) },
                    in: barArea,
                    preferredSpacing: 2.5,
                    minBarWidth: 2
                )

                let marks: [ChartMark<Int>] = zip(episodes, bars).map { ep, bar in
                    let readout = PreferencesAndStatsDisplayText.discussionUnitTip(
                        sort: ep.sort,
                        comments: ep.comments,
                        subjectType: subjectType
                    )
                    return ChartMark(
                        id: ep.episodeId,
                        drawnRect: bar.drawnRect,
                        hitRect: CGRect(
                            x: bar.hitRect.minX,
                            y: SubjectStatsMetrics.lifelineHitTopY,
                            width: bar.hitRect.width,
                            height: baseY - SubjectStatsMetrics.lifelineHitTopY
                        ),
                        accessibilityLabel: readout
                    )
                }

                return TapChartLayout(
                    marks: marks,
                    drawBackdrop: { context, _ in
                        drawChamber(
                            in: &context,
                            rect: beforeRect,
                            fill: ChogumiStatsColors.lifelineQuietChamber,
                            phase: .before
                        )
                        drawChamber(
                            in: &context,
                            rect: airingRect,
                            fill: ChogumiStatsColors.lifelineAiringChamber,
                            phase: .airing
                        )
                        if let afterRect {
                            drawChamber(
                                in: &context,
                                rect: afterRect,
                                fill: ChogumiStatsColors.lifelineQuietChamber,
                                phase: .after
                            )
                        }
                    },
                    drawMark: { context, mark, isSelected in
                        guard let ep = episodes.first(where: { $0.episodeId == mark.id }) else { return }
                        let ratio = Double(ep.comments) / Double(peak)
                        let opacity = isSelected ? 1.0 : (0.35 + 0.65 * ratio)
                        let color = isSelected ? ChogumiColors.warning : ChogumiColors.accent
                        let path = Path(
                            roundedRect: mark.drawnRect,
                            cornerRadius: min(2.5, mark.drawnRect.width / 2),
                            style: .continuous
                        )
                        context.fill(path, with: .color(color.opacity(opacity)))
                    },
                    drawForeground: { context, canvasSize in
                        if let peakIndex, bars.indices.contains(peakIndex) {
                            let peakBar = bars[peakIndex]
                            let peakText = context.resolve(
                                Text(verbatim: SubjectStatsReadout.formatGroupedCount(rawPeak))
                                    .font(ChogumiTypography.badge.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(ChogumiColors.inkPrimary)
                            )
                            context.draw(
                                peakText,
                                at: CGPoint(x: peakBar.drawnRect.midX, y: peakBar.drawnRect.minY - 8),
                                anchor: .center
                            )
                        }

                        var axis = Path()
                        axis.move(to: CGPoint(x: 0, y: baseY + 1))
                        axis.addLine(to: CGPoint(x: canvasSize.width, y: baseY + 1))
                        context.stroke(axis, with: .color(ChogumiColors.strokeStrong), lineWidth: 1.5)

                        let beaconCenter = CGPoint(x: canvasSize.width - 6, y: baseY + 1)
                        let haloR = SubjectStatsMetrics.lifelineBeaconHaloRadius
                        let coreR = SubjectStatsMetrics.lifelineBeaconCoreRadius
                        context.fill(
                            Path(ellipseIn: CGRect(x: beaconCenter.x - haloR, y: beaconCenter.y - haloR, width: haloR * 2, height: haloR * 2)),
                            with: .color(ChogumiColors.accent.opacity(0.22))
                        )
                        context.fill(
                            Path(ellipseIn: CGRect(x: beaconCenter.x - coreR, y: beaconCenter.y - coreR, width: coreR * 2, height: coreR * 2)),
                            with: .color(ChogumiColors.accent)
                        )

                        let footerY = canvasSize.height - 8
                        let startResolved = context.resolve(
                            Text(verbatim: startLabel)
                                .font(ChogumiTypography.badge.monospacedDigit())
                                .foregroundStyle(ChogumiColors.inkTertiary)
                        )
                        let trailingString = paceLabel.map { "今日  \($0)" } ?? "今日"
                        let trailingResolved = context.resolve(
                            Text(verbatim: trailingString)
                                .font(ChogumiTypography.badge.weight(.semibold).monospacedDigit())
                                .foregroundStyle(ChogumiColors.accent)
                        )
                        let startWidth = ceil(startResolved.measure(in: CGSize(width: canvasSize.width, height: 24)).width)
                        let trailingWidth = ceil(trailingResolved.measure(in: CGSize(width: canvasSize.width, height: 24)).width)
                        let startX = (airingRect.minX + 6 + startWidth + 12 <= canvasSize.width - 14 - trailingWidth)
                            ? (airingRect.minX + 6)
                            : 0
                        if startX + startWidth + 8 <= canvasSize.width - 14 - trailingWidth {
                            context.draw(startResolved, at: CGPoint(x: startX, y: footerY), anchor: .leading)
                        }
                        context.draw(
                            trailingResolved,
                            at: CGPoint(x: canvasSize.width - 14, y: footerY),
                            anchor: .trailing
                        )
                    }
                )
            }
            .frame(height: SubjectStatsMetrics.lifelineHeight)

            if lifeline.ended, !lifeline.sequels.isEmpty {
                GeometryReader { proxy in
                    let beforeEnd = max(proxy.size.width * SubjectStatsMetrics.lifelineBeforeRatio, SubjectStatsMetrics.lifelineBeforeMinWidth)
                    let airingEnd = max(beforeEnd + SubjectStatsMetrics.lifelineAiringMinWidth, proxy.size.width * SubjectStatsMetrics.lifelineAiringRatio)
                    let afterStart = airingEnd + SubjectStatsMetrics.lifelineChamberGap / 2 + ChogumiSpacing.xs
                    let availableWidth = max(0, proxy.size.width - afterStart - ChogumiSpacing.xs)
                    let step = SubjectStatsMetrics.lifelineSequelWidth + SubjectStatsMetrics.lifelineSequelSpacing
                    let maxCount = max(0, Int((availableWidth + SubjectStatsMetrics.lifelineSequelSpacing) / step))
                    if maxCount > 0 {
                        HStack(spacing: SubjectStatsMetrics.lifelineSequelSpacing) {
                            ForEach(lifeline.sequels.prefix(maxCount), id: \.id) { sequel in
                                let sequelTitle = displayNameOf(name: sequel.name, nameCn: sequel.nameCn)
                                Button {
                                    SubjectCoverHintCache.shared.record(
                                        subjectId: sequel.id,
                                        coverURL: sequel.images?.posterURL,
                                        displayName: sequelTitle
                                    )
                                    onOpenSubject(sequel.id)
                                } label: {
                                    SubjectPoster(
                                        rawURL: sequel.images?.posterURL,
                                        quality: coverQuality,
                                        cornerRadius: SubjectStatsMetrics.lifelineSequelCornerRadius,
                                        showsBorder: true,
                                        maxPixelSize: 120
                                    )
                                    .frame(
                                        width: SubjectStatsMetrics.lifelineSequelWidth,
                                        height: SubjectStatsMetrics.lifelineSequelHeight
                                    )
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(Text(verbatim: sequelTitle))
                            }
                        }
                        .offset(
                            x: afterStart,
                            y: SubjectStatsMetrics.lifelineBaseY - SubjectStatsMetrics.lifelineSequelHeight - 6
                        )
                    }
                }
                .frame(height: SubjectStatsMetrics.lifelineHeight)
            }
        }
    }

    private func drawChamber(
        in context: inout GraphicsContext,
        rect: CGRect,
        fill: Color,
        phase: AirPhase
    ) {
        guard rect.width > 4 else { return }
        context.fill(
            Path(roundedRect: rect, cornerRadius: ChogumiRadius.sm, style: .continuous),
            with: .color(fill)
        )
        let title = context.resolve(
            Text(verbatim: PreferencesAndStatsDisplayText.label(for: phase))
                .font(ChogumiTypography.badge)
                .foregroundStyle(ChogumiColors.inkTertiary)
        )
        context.draw(title, at: CGPoint(x: rect.minX + 8, y: 14), anchor: .leading)

        if let mean = lifeline.phases.first(where: { $0.group == phase })?.mean {
            let scoreText = context.resolve(
                Text(verbatim: String(format: "%.2f", mean))
                    .font(ChogumiTypography.body.weight(.bold).monospacedDigit())
                    .foregroundStyle(ChogumiColors.inkPrimary)
            )
            context.draw(scoreText, at: CGPoint(x: rect.minX + 8, y: 31), anchor: .leading)
        }
    }
}

// MARK: - 6. 每集讨论热度（热度方格 / 逐集柱图 / 通用面积折线）

struct StatsEpisodeGridView: View {
    let heat: EpisodeHeatCard
    let subjectType: SubjectType
    let onReadoutChanged: @MainActor (String?) -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let cells = heat.cells
        let peak = max(1, cells.map(\.comments).max() ?? 1)
        let colCount = SubjectStatsEpisodeGridLayout.balancedColumnCount(
            itemCount: cells.count,
            maxColumns: SubjectStatsMetrics.episodeGridMaxColumns
        )
        let rowCount = max(1, Int(ceil(Double(cells.count) / Double(colCount))))
        let maxSide = SubjectStatsMetrics.episodeGridCellMaxSide
        let baseGap = SubjectStatsMetrics.episodeGridSpacing
        let maxGridWidth = CGFloat(colCount) * maxSide + CGFloat(max(0, colCount - 1)) * baseGap
        let maxGridHeight = CGFloat(rowCount) * maxSide + CGFloat(max(0, rowCount - 1)) * baseGap
        let gridAspect = maxGridWidth / max(1, maxGridHeight)

        TapChartView<Int, EmptyView>(
            accessibilityLabel: PreferencesAndStatsDisplayText.title(
                for: .episodeDiscussion,
                subjectType: subjectType
            ),
            onSelectionChanged: { mark in
                onReadoutChanged(mark?.accessibilityLabel)
            }
        ) { size in
            let scale = min(1.0, size.width / max(1, maxGridWidth))
            let cellSide = max(4, maxSide * scale)
            let spacing = baseGap * scale
            let step = cellSide + spacing
            let cellByID = Dictionary(uniqueKeysWithValues: cells.map { ($0.episodeId, $0) })

            let marks: [ChartMark<Int>] = cells.enumerated().map { idx, cell in
                let col = idx % colCount
                let row = idx / colCount
                let rect = CGRect(
                    x: CGFloat(col) * step,
                    y: CGFloat(row) * step,
                    width: cellSide,
                    height: cellSide
                )
                let watchedNote = cell.watched ? "  已看过" : ""
                let readout = PreferencesAndStatsDisplayText.discussionUnitTip(
                    sort: cell.sort,
                    comments: cell.comments,
                    subjectType: subjectType
                ) + watchedNote
                return ChartMark(
                    id: cell.episodeId,
                    drawnRect: rect,
                    hitRect: CGRect(
                        x: max(0, rect.minX - spacing / 2),
                        y: max(0, rect.minY - spacing / 2),
                        width: rect.width + spacing,
                        height: rect.height + spacing
                    ),
                    accessibilityLabel: readout
                )
            }

            return TapChartLayout(
                marks: marks,
                drawMark: { context, mark, isSelected in
                    guard let cell = cellByID[mark.id] else { return }
                    let level = SubjectStatsEpisodeGridLayout.heatLevel(comments: cell.comments, peak: peak)
                    let fillOpacity = heatOpacity(for: level)
                    let foreground: Color = level >= 3 ? ChogumiColors.onAccent : ChogumiColors.inkPrimary
                    let rect = mark.drawnRect
                    let tilePath = Path(roundedRect: rect, cornerRadius: ChogumiRadius.xs, style: .continuous)

                    context.fill(
                        tilePath,
                        with: .color(level == 0 ? ChogumiColors.surface : ChogumiColors.accent.opacity(fillOpacity))
                    )
                    if isSelected {
                        let strokeInset = SubjectStatsMetrics.episodeGridSelectionStrokeWidth / 2
                        context.stroke(
                            Path(
                                roundedRect: rect.insetBy(dx: strokeInset, dy: strokeInset),
                                cornerRadius: max(1, ChogumiRadius.xs - strokeInset),
                                style: .continuous
                            ),
                            with: .color(ChogumiColors.inkPrimary),
                            lineWidth: SubjectStatsMetrics.episodeGridSelectionStrokeWidth
                        )
                    }

                    let epLabel = context.resolve(
                        Text(verbatim: formatEpisodeSort(cell.sort))
                            .font(ChogumiTypography.badge.weight(.semibold).monospacedDigit())
                            .foregroundStyle(foreground)
                    )
                    drawFittedCanvasText(
                        epLabel,
                        in: &context,
                        at: CGPoint(x: rect.midX, y: rect.midY),
                        maxWidth: max(4, rect.width - ChogumiSpacing.xxs)
                    )

                    if cell.watched {
                        let barW = min(SubjectStatsMetrics.episodeGridWatchedBarWidth, rect.width * 0.45)
                        let barH = SubjectStatsMetrics.episodeGridWatchedBarHeight
                        let barRect = CGRect(
                            x: rect.midX - barW / 2,
                            y: rect.maxY - SubjectStatsMetrics.episodeGridWatchedBarBottomInset - barH,
                            width: barW,
                            height: barH
                        )
                        context.fill(
                            Path(roundedRect: barRect, cornerRadius: barH / 2, style: .continuous),
                            with: .color(foreground.opacity(0.75))
                        )
                    }
                }
            )
        }
        .frame(maxWidth: maxGridWidth)
        .aspectRatio(gridAspect, contentMode: .fit)
        .frame(maxWidth: .infinity, alignment: .center)
    }

    private func heatOpacity(for level: Int) -> Double {
        let isDark = colorScheme == .dark
        switch level {
        case 1: return isDark ? 0.28 : 0.22
        case 2: return isDark ? 0.48 : 0.42
        case 3: return isDark ? 0.74 : 0.70
        case 4: return isDark ? 1.00 : 0.96
        default: return 0
        }
    }
}

struct StatsEpisodeBarsView: View {
    let heat: EpisodeHeatCard
    let subjectType: SubjectType
    let onReadoutChanged: @MainActor (String?) -> Void

    @State private var selectedEpisodeId: Int?

    var body: some View {
        let cells = heat.cells
        let peak = max(1, cells.map(\.comments).max() ?? 1)
        let ticks = SubjectStatsGridScale.countTicks(peak: peak)

        TapChartView<Int, EmptyView>(
            accessibilityLabel: PreferencesAndStatsDisplayText.title(
                for: .episodeDiscussion,
                subjectType: subjectType
            ),
            onSelectionChanged: { mark in
                selectedEpisodeId = mark?.id
                onReadoutChanged(mark?.accessibilityLabel)
            }
        ) { size in
            let plotRight = max(40, size.width - SubjectStatsMetrics.gridTickTrailingWidth)
            let topY = SubjectStatsMetrics.episodeBarsTopInset
            let baseY = max(topY + 20, size.height - SubjectStatsMetrics.episodeBarsBottomInset)
            let plotRect = CGRect(x: 0, y: topY, width: plotRight, height: baseY - topY)
            let bars = CountBarLayout.layout(
                count: cells.count,
                values: cells.map { Double($0.comments) },
                in: plotRect,
                preferredSpacing: 3,
                minBarWidth: 2
            )

            let marks: [ChartMark<Int>] = zip(cells, bars).map { cell, bar in
                let readout = PreferencesAndStatsDisplayText.discussionUnitTip(
                    sort: cell.sort,
                    comments: cell.comments,
                    subjectType: subjectType
                )
                return ChartMark(
                    id: cell.episodeId,
                    drawnRect: bar.drawnRect,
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
                    guard let cell = cells.first(where: { $0.episodeId == mark.id }) else { return }
                    let ratio = Double(cell.comments) / Double(peak)
                    let opacity: Double = if selectedEpisodeId != nil {
                        isSelected ? 1.0 : 0.25
                    } else {
                        0.36 + 0.64 * ratio
                    }
                    let radius = min(3, mark.drawnRect.width / 2)
                    context.fill(
                        Path(roundedRect: mark.drawnRect, cornerRadius: radius, style: .continuous),
                        with: .color(ChogumiColors.accent.opacity(opacity))
                    )
                },
                drawForeground: { context, canvasSize in
                    guard let first = cells.first, let last = cells.last else { return }
                    let unit = subjectType == .music ? "首" : "集"
                    let startLabel = context.resolve(
                        Text(verbatim: "第 \(formatEpisodeSort(first.sort)) \(unit)")
                            .font(ChogumiTypography.badge.monospacedDigit())
                            .foregroundStyle(ChogumiColors.inkTertiary)
                    )
                    context.draw(startLabel, at: CGPoint(x: 0, y: canvasSize.height - 8), anchor: .leading)
                    if cells.count > 1 {
                        let endLabel = context.resolve(
                            Text(verbatim: "第 \(formatEpisodeSort(last.sort)) \(unit)")
                                .font(ChogumiTypography.badge.monospacedDigit())
                                .foregroundStyle(ChogumiColors.inkTertiary)
                        )
                        context.draw(endLabel, at: CGPoint(x: plotRect.maxX, y: canvasSize.height - 8), anchor: .trailing)
                    }
                }
            )
        }
        .frame(height: SubjectStatsMetrics.episodeBarsHeight)
    }
}

// MARK: - 通用面积折线图（复用于单集热度曲线 / 放送阶段 / 阅片量 / 注册时长）

struct StatsLineDataPoint: Identifiable, Sendable {
    let id: String
    let label: String
    let value: Double
    let readout: String
}

struct StatsLineChartView: View {
    let accessibilityLabel: String
    let points: [StatsLineDataPoint]
    let reference: Double?
    let isScoreScale: Bool
    let onReadoutChanged: @MainActor (String?) -> Void

    var body: some View {
        let bounds = SubjectStatsGridScale.valueBounds(
            values: points.map(\.value),
            reference: reference,
            isScoreScale: isScoreScale
        )

        TapChartView<String, EmptyView>(
            accessibilityLabel: accessibilityLabel,
            onSelectionChanged: { mark in
                onReadoutChanged(mark?.accessibilityLabel)
            }
        ) { size in
            let plotRight = max(40, size.width - SubjectStatsMetrics.gridTickTrailingWidth)
            let topY = SubjectStatsMetrics.lineChartTopInset
            let baseY = max(topY + 20, size.height - SubjectStatsMetrics.lineChartBottomInset)
            let hInset = SubjectStatsMetrics.lineChartHorizontalInset
            let plotRect = CGRect(x: hInset, y: topY, width: max(hInset, plotRight - hInset * 2), height: baseY - topY)

            func xOf(_ index: Int) -> CGFloat {
                guard points.count > 1 else { return plotRect.midX }
                return plotRect.minX + CGFloat(index) * plotRect.width / CGFloat(points.count - 1)
            }
            func yOf(_ value: Double) -> CGFloat {
                let ratio = (bounds.high - value) / max(0.01, bounds.high - bounds.low)
                return plotRect.minY + CGFloat(ratio) * plotRect.height
            }

            let cgPoints = points.enumerated().map { CGPoint(x: xOf($0.offset), y: yOf($0.element.value)) }
            let hitRect = CGRect(x: 0, y: 0, width: plotRight, height: size.height)
            let lineMarks = LinePointLayout.layout(points: cgPoints, in: hitRect)
            let marks: [ChartMark<String>] = lineMarks.map { lm in
                let pt = points[lm.index]
                return ChartMark(
                    id: pt.id,
                    drawnRect: lm.drawnRect,
                    hitRect: lm.hitRect,
                    accessibilityLabel: pt.readout
                )
            }

            let visibleAxisIndices = Set(
                CountBarLayout.axisLabelIndices(
                    count: points.count,
                    plotWidth: max(1, plotRight),
                    minLabelWidth: SubjectStatsMetrics.lineChartAxisLabelMinWidth
                )
            )

            return TapChartLayout(
                marks: marks,
                drawBackdrop: { context, canvasSize in
                    let hiLabel = isScoreScale
                        ? String(format: "%.1f", bounds.high)
                        : SubjectStatsReadout.formatCompactCount(Int(bounds.high.rounded()))
                    let loLabel = isScoreScale
                        ? String(format: "%.1f", bounds.low)
                        : SubjectStatsReadout.formatCompactCount(Int(bounds.low.rounded()))

                    for (y, text) in [(topY, hiLabel), (baseY, loLabel)] {
                        var line = Path()
                        line.move(to: CGPoint(x: 0, y: y))
                        line.addLine(to: CGPoint(x: plotRight, y: y))
                        context.stroke(
                            line,
                            with: .color(ChogumiStatsColors.gridLine),
                            lineWidth: SubjectStatsMetrics.gridLineWidth
                        )
                        let resolved = context.resolve(
                            Text(verbatim: text)
                                .font(ChogumiTypography.badge.monospacedDigit())
                                .foregroundStyle(ChogumiColors.inkTertiary)
                        )
                        context.draw(resolved, at: CGPoint(x: canvasSize.width, y: y), anchor: .trailing)
                    }

                    if let reference {
                        let refY = yOf(reference)
                        var dash = Path()
                        dash.move(to: CGPoint(x: 0, y: refY))
                        dash.addLine(to: CGPoint(x: plotRight, y: refY))
                        context.stroke(
                            dash,
                            with: .color(ChogumiColors.inkTertiary.opacity(0.65)),
                            style: StrokeStyle(lineWidth: 1, dash: [4, 4])
                        )
                        if abs(refY - topY) > 14, abs(refY - baseY) > 14 {
                            let refText = context.resolve(
                                Text(verbatim: String(format: "%.1f", reference))
                                    .font(ChogumiTypography.badge.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(ChogumiColors.inkTertiary)
                            )
                            context.draw(refText, at: CGPoint(x: canvasSize.width, y: refY), anchor: .trailing)
                        }
                    }

                    guard let first = cgPoints.first, let last = cgPoints.last else { return }
                    var linePath = Path()
                    linePath.move(to: first)
                    for point in cgPoints.dropFirst() {
                        linePath.addLine(to: point)
                    }
                    var areaPath = linePath
                    areaPath.addLine(to: CGPoint(x: last.x, y: baseY))
                    areaPath.addLine(to: CGPoint(x: first.x, y: baseY))
                    areaPath.closeSubpath()

                    context.fill(
                        areaPath,
                        with: .linearGradient(
                            Gradient(colors: [ChogumiColors.accent.opacity(0.20), ChogumiColors.accent.opacity(0.0)]),
                            startPoint: CGPoint(x: 0, y: topY),
                            endPoint: CGPoint(x: 0, y: baseY)
                        )
                    )
                    context.stroke(
                        linePath,
                        with: .color(ChogumiColors.accent),
                        style: StrokeStyle(lineWidth: SubjectStatsMetrics.lineChartStrokeWidth, lineCap: .round, lineJoin: .round)
                    )
                },
                drawMark: { context, mark, isSelected in
                    guard let index = points.firstIndex(where: { $0.id == mark.id }) else { return }
                    let pt = cgPoints[index]
                    if isSelected {
                        var guide = Path()
                        guide.move(to: CGPoint(x: pt.x, y: topY))
                        guide.addLine(to: CGPoint(x: pt.x, y: baseY))
                        context.stroke(guide, with: .color(ChogumiColors.accent.opacity(0.45)), lineWidth: 1.2)
                    }

                    let radius = isSelected
                        ? SubjectStatsMetrics.lineChartSelectedDotRadius
                        : SubjectStatsMetrics.lineChartDotRadius
                    let circle = Path(ellipseIn: CGRect(x: pt.x - radius, y: pt.y - radius, width: radius * 2, height: radius * 2))
                    context.fill(circle, with: .color(isSelected ? ChogumiColors.accent : ChogumiColors.elevated))
                    context.stroke(circle, with: .color(ChogumiColors.accent), lineWidth: 2.2)

                    if visibleAxisIndices.contains(index) {
                        let axis = context.resolve(
                            Text(verbatim: points[index].label)
                                .font(ChogumiTypography.badge.weight(isSelected ? .bold : .medium).monospacedDigit())
                                .foregroundStyle(isSelected ? ChogumiColors.accent : ChogumiColors.inkTertiary)
                        )
                        let anchor: UnitPoint
                        let drawX: CGFloat
                        if index == 0, points.count > 1 {
                            anchor = .leading
                            drawX = 0
                        } else if index == points.count - 1, points.count > 1 {
                            anchor = .trailing
                            drawX = plotRight
                        } else {
                            anchor = .center
                            drawX = pt.x
                        }
                        context.draw(axis, at: CGPoint(x: drawX, y: size.height - 9), anchor: anchor)
                    }
                }
            )
        }
        .frame(height: SubjectStatsMetrics.lineChartHeight)
    }
}

// MARK: - 7. 放送阶段三段分布

struct StatsPhaseDistributionsView: View {
    let phases: [GroupMean<AirPhase>]
    let onReadoutChanged: @MainActor (String?) -> Void

    @State private var selectedPhase: AirPhase?

    var body: some View {
        let shares: [[Double]] = phases.map { group in
            let total = max(1, group.counts.reduce(0, +))
            return group.counts.map { Double($0) / Double(total) }
        }
        let peak = max(0.01, shares.flatMap { $0 }.max() ?? 1.0)

        TapChartView<AirPhase, EmptyView>(
            accessibilityLabel: "放送各阶段真实评分分布",
            onSelectionChanged: { mark in
                selectedPhase = mark?.id
                onReadoutChanged(mark?.accessibilityLabel)
            }
        ) { size in
            let baseY = size.height - SubjectStatsMetrics.phaseDistributionsBottomInset
            let topY = SubjectStatsMetrics.phaseDistributionsTopInset
            let leftX = SubjectStatsMetrics.phaseDistributionsHorizontalInset
            let rightX = max(leftX + 10, size.width - SubjectStatsMetrics.phaseDistributionsHorizontalInset)
            func xOf(_ scoreIdx: Int) -> CGFloat {
                leftX + CGFloat(scoreIdx) * (rightX - leftX) / 9.0
            }
            func yOf(_ ratio: Double) -> CGFloat {
                baseY - CGFloat(ratio / peak) * (baseY - topY)
            }

            let colW = size.width / CGFloat(max(1, phases.count))
            let legendY = baseY + 20
            let marks: [ChartMark<AirPhase>] = phases.enumerated().map { idx, group in
                let label = PreferencesAndStatsDisplayText.label(for: group.group)
                let readout = "\(label)  均分 \(String(format: "%.2f", group.mean))  \(SubjectStatsReadout.formatGroupedCount(group.count)) 人"
                return ChartMark(
                    id: group.group,
                    drawnRect: CGRect(x: CGFloat(idx) * colW, y: legendY, width: colW, height: max(20, size.height - legendY)),
                    hitRect: CGRect(x: CGFloat(idx) * colW, y: 0, width: colW, height: size.height),
                    accessibilityLabel: readout
                )
            }

            return TapChartLayout(
                marks: marks,
                drawBackdrop: { context, _ in
                    var baseline = Path()
                    baseline.move(to: CGPoint(x: leftX, y: baseY))
                    baseline.addLine(to: CGPoint(x: rightX, y: baseY))
                    context.stroke(
                        baseline,
                        with: .color(ChogumiStatsColors.gridLine),
                        lineWidth: SubjectStatsMetrics.gridLineWidth
                    )
                    for (idx, group) in phases.enumerated() {
                        let color = ChogumiStatsColors.airPhaseColor(for: group.group)
                        let dimmed = selectedPhase != nil && selectedPhase != group.group
                        var curve = Path()
                        for (scoreIdx, ratio) in shares[idx].enumerated() {
                            let pt = CGPoint(x: xOf(scoreIdx), y: yOf(ratio))
                            if scoreIdx == 0 { curve.move(to: pt) } else { curve.addLine(to: pt) }
                        }
                        context.stroke(
                            curve,
                            with: .color(color.opacity(dimmed ? 0.22 : 0.92)),
                            style: StrokeStyle(
                                lineWidth: selectedPhase == group.group ? 3.2 : 2.3,
                                lineCap: .round,
                                lineJoin: .round
                            )
                        )
                    }
                    for s in 1...10 {
                        let tick = context.resolve(
                            Text(verbatim: String(s))
                                .font(ChogumiTypography.badge.monospacedDigit())
                                .foregroundStyle(ChogumiColors.inkTertiary)
                        )
                        context.draw(tick, at: CGPoint(x: xOf(s - 1), y: baseY + 13), anchor: .center)
                    }
                },
                drawMark: { context, mark, isSelected in
                    guard let group = phases.first(where: { $0.group == mark.id }) else { return }
                    let color = ChogumiStatsColors.airPhaseColor(for: group.group)
                    let text = "\(PreferencesAndStatsDisplayText.label(for: group.group)) \(String(format: "%.2f", group.mean))"
                    let resolved = context.resolve(
                        Text(verbatim: text)
                            .font(ChogumiTypography.badge.weight(isSelected ? .bold : .semibold).monospacedDigit())
                            .foregroundStyle(color)
                    )
                    context.draw(resolved, at: CGPoint(x: mark.drawnRect.midX, y: size.height - 8), anchor: .center)
                }
            )
        }
        .frame(height: SubjectStatsMetrics.phaseDistributionsHeight)
    }
}

// MARK: - 8. 阅片量差值色带

struct StatsCollectStripView: View {
    let groups: [GroupMean<Int>]
    let referenceMean: Double
    let onReadoutChanged: @MainActor (String?) -> Void

    var body: some View {
        let span = max(0.3, groups.map { abs($0.mean - referenceMean) }.max() ?? 0.3)
        let colCount = min(SubjectStatsMetrics.collectStripMaxColumns, max(1, groups.count))
        let rowCount = max(1, Int(ceil(Double(groups.count) / Double(colCount))))
        let tileH = SubjectStatsMetrics.collectStripMinTileHeight
        let spacing = SubjectStatsMetrics.collectStripSpacing
        let totalHeight = CGFloat(rowCount) * tileH + CGFloat(max(0, rowCount - 1)) * spacing

        TapChartView<Int, EmptyView>(
            accessibilityLabel: PreferencesAndStatsDisplayText.label(for: .totalCollects),
            onSelectionChanged: { mark in
                onReadoutChanged(mark?.accessibilityLabel)
            }
        ) { size in
            let tileW = max(1, (size.width - spacing * CGFloat(max(0, colCount - 1))) / CGFloat(colCount))
            let groupByKey = Dictionary(uniqueKeysWithValues: groups.map { ($0.group, $0) })

            let marks: [ChartMark<Int>] = groups.enumerated().map { idx, group in
                let col = idx % colCount
                let row = idx / colCount
                let rect = CGRect(
                    x: CGFloat(col) * (tileW + spacing),
                    y: CGFloat(row) * (tileH + spacing),
                    width: tileW,
                    height: tileH
                )
                let delta = group.mean - referenceMean
                let range = PreferencesAndStatsDisplayText.collectGroupRange(group.group)
                let readout = "阅片 \(range)  均分 \(String(format: "%.2f", group.mean))  \(String(format: "%+.2f", delta))  \(SubjectStatsReadout.formatGroupedCount(group.count)) 人"
                return ChartMark(
                    id: group.group,
                    drawnRect: rect,
                    hitRect: CGRect(
                        x: max(0, rect.minX - spacing / 2),
                        y: max(0, rect.minY - spacing / 2),
                        width: rect.width + spacing,
                        height: rect.height + spacing
                    ),
                    accessibilityLabel: readout
                )
            }

            return TapChartLayout(
                marks: marks,
                drawMark: { context, mark, isSelected in
                    guard let group = groupByKey[mark.id] else { return }
                    let delta = group.mean - referenceMean
                    let strength = min(1.0, abs(delta) / span)
                    let tint = delta >= 0 ? ChogumiColors.accent : ChogumiStatsColors.controversyPolarized
                    let rect = mark.drawnRect
                    let tilePath = Path(roundedRect: rect, cornerRadius: ChogumiRadius.sm, style: .continuous)

                    context.fill(tilePath, with: .color(ChogumiColors.surface))
                    context.fill(tilePath, with: .color(tint.opacity(0.08 + strength * 0.14)))
                    if isSelected {
                        let strokeInset = SubjectStatsMetrics.collectStripSelectionStrokeWidth / 2
                        context.stroke(
                            Path(
                                roundedRect: rect.insetBy(dx: strokeInset, dy: strokeInset),
                                cornerRadius: max(1, ChogumiRadius.sm - strokeInset),
                                style: .continuous
                            ),
                            with: .color(ChogumiColors.inkPrimary),
                            lineWidth: SubjectStatsMetrics.collectStripSelectionStrokeWidth
                        )
                    }

                    let meanLabel = context.resolve(
                        Text(verbatim: String(format: "%.2f", group.mean))
                            .font(ChogumiTypography.meta.weight(.bold).monospacedDigit())
                            .foregroundStyle(ChogumiColors.inkPrimary)
                    )
                    let bucketLabel = context.resolve(
                        Text(verbatim: PreferencesAndStatsDisplayText.collectGroupLabel(group.group))
                            .font(ChogumiTypography.badge.monospacedDigit())
                            .foregroundStyle(ChogumiColors.inkSecondary)
                    )
                    let offsetY = SubjectStatsMetrics.collectStripLabelOffsetY
                    let maxLabelWidth = max(8, rect.width - ChogumiSpacing.xs)
                    drawFittedCanvasText(
                        meanLabel,
                        in: &context,
                        at: CGPoint(x: rect.midX, y: rect.midY - offsetY),
                        maxWidth: maxLabelWidth
                    )
                    drawFittedCanvasText(
                        bucketLabel,
                        in: &context,
                        at: CGPoint(x: rect.midX, y: rect.midY + offsetY),
                        maxWidth: maxLabelWidth
                    )
                }
            )
        }
        .frame(height: totalHeight)
    }
}

private func drawFittedCanvasText(
    _ resolved: GraphicsContext.ResolvedText,
    in context: inout GraphicsContext,
    at center: CGPoint,
    maxWidth: CGFloat,
    minScale: CGFloat = 0.72
) {
    let measured = resolved.measure(in: CGSize(width: CGFloat.greatestFiniteMagnitude, height: 40))
    guard measured.width > maxWidth, measured.width > 0 else {
        context.draw(resolved, at: center, anchor: .center)
        return
    }
    let scale = max(minScale, maxWidth / measured.width)
    var scaled = context
    scaled.translateBy(x: center.x, y: center.y)
    scaled.scaleBy(x: scale, y: scale)
    scaled.draw(resolved, at: .zero, anchor: .center)
}

// MARK: - 10. 热门标签（权重词云 / 票数排行）

struct StatsTagCloudView: View {
    let tags: [TagBo]
    let onReadoutChanged: @MainActor (String?) -> Void
    let onSelectTag: @MainActor (String) -> Void

    @State private var selectedTag: String?

    var body: some View {
        let peak = max(1.0, Double(tags.map(\.count).max() ?? 1))

        StatsTagCloudFlowLayout(
            horizontalSpacing: SubjectStatsMetrics.tagCloudHorizontalSpacing,
            verticalSpacing: SubjectStatsMetrics.tagCloudVerticalSpacing
        ) {
            ForEach(tags.prefix(16), id: \.name) { tag in
                let fraction = Double(tag.count) / peak
                let font: Font = if fraction > 0.65 {
                    ChogumiTypography.sectionTitle
                } else if fraction > 0.36 {
                    ChogumiTypography.cardTitle
                } else {
                    ChogumiTypography.body.weight(.medium)
                }
                let color: Color = if fraction > 0.50 {
                    ChogumiColors.accent
                } else if fraction > 0.25 {
                    ChogumiColors.inkPrimary
                } else {
                    ChogumiColors.inkSecondary
                }
                let isSelected = selectedTag == tag.name

                Button {
                    if isSelected {
                        selectedTag = nil
                        onReadoutChanged(nil)
                        onSelectTag(tag.name)
                    } else {
                        selectedTag = tag.name
                        onReadoutChanged("「\(tag.name)」  \(SubjectStatsReadout.formatGroupedCount(tag.count)) 人标注")
                    }
                } label: {
                    Text(verbatim: tag.name)
                        .font(font)
                        .foregroundStyle(color)
                        .lineLimit(1)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(
                            ChogumiCornerShape(radius: ChogumiRadius.xs)
                                .fill(isSelected ? ChogumiColors.accentSoft : .clear)
                        )
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button {
                        onSelectTag(tag.name)
                    } label: {
                        SwiftUI.Label("按该标签探索作品", systemImage: "tag")
                    }
                }
            }
        }
        .onDisappear {
            selectedTag = nil
            onReadoutChanged(nil)
        }
    }
}

private struct StatsTagCloudFlowLayout: Layout {
    let horizontalSpacing: CGFloat
    let verticalSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = max(1, proposal.width ?? 320)
        let itemProposal = ProposedViewSize(width: maxWidth, height: nil)
        var cursorX: CGFloat = 0
        var cursorY: CGFloat = 0
        var lineHeight: CGFloat = 0

        for subview in subviews {
            let raw = subview.sizeThatFits(itemProposal)
            let size = CGSize(width: min(raw.width, maxWidth), height: raw.height)
            if cursorX > 0, cursorX + size.width > maxWidth {
                cursorX = 0
                cursorY += lineHeight + verticalSpacing
                lineHeight = 0
            }
            cursorX += size.width + horizontalSpacing
            lineHeight = max(lineHeight, size.height)
        }
        return CGSize(width: maxWidth, height: cursorY + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let maxWidth = max(1, bounds.width)
        let itemProposal = ProposedViewSize(width: maxWidth, height: nil)
        var cursorX = bounds.minX
        var cursorY = bounds.minY
        var lineHeight: CGFloat = 0

        for subview in subviews {
            let raw = subview.sizeThatFits(itemProposal)
            let size = CGSize(width: min(raw.width, maxWidth), height: raw.height)
            if cursorX > bounds.minX, cursorX + size.width > bounds.maxX {
                cursorX = bounds.minX
                cursorY += lineHeight + verticalSpacing
                lineHeight = 0
            }
            subview.place(
                at: CGPoint(x: cursorX, y: cursorY),
                anchor: .topLeading,
                proposal: ProposedViewSize(size)
            )
            cursorX += size.width + horizontalSpacing
            lineHeight = max(lineHeight, size.height)
        }
    }
}

struct StatsTagRankView: View {
    let tags: [TagBo]
    let onReadoutChanged: @MainActor (String?) -> Void
    let onSelectTag: @MainActor (String) -> Void

    var body: some View {
        let peak = max(1, tags.map(\.count).max() ?? 1)

        VStack(spacing: 6) {
            ForEach(Array(tags.prefix(8).enumerated()), id: \.element.name) { index, tag in
                Button {
                    onReadoutChanged(nil)
                    onSelectTag(tag.name)
                } label: {
                    HStack(spacing: ChogumiSpacing.xs) {
                        Text(verbatim: tag.name)
                            .font(ChogumiTypography.meta.weight(.medium))
                            .foregroundStyle(ChogumiColors.inkPrimary)
                            .lineLimit(1)
                            .frame(width: SubjectStatsMetrics.tagLabelWidth, alignment: .leading)

                        ChogumiHorizontalProportionBar(
                            fraction: Double(max(0, tag.count)) / Double(peak),
                            fillColor: index == 0 ? ChogumiColors.accent : ChogumiStatsColors.midBar,
                            trackHeight: SubjectStatsMetrics.horizontalRowTrackHeight,
                            minFillWidth: 6,
                            containerHeight: 16
                        )

                        Text(verbatim: SubjectStatsReadout.formatGroupedCount(tag.count))
                            .font(ChogumiTypography.meta.weight(.semibold).monospacedDigit())
                            .foregroundStyle(ChogumiColors.inkSecondary)
                            .frame(width: SubjectStatsMetrics.trailingValueWidth, alignment: .trailing)
                    }
                    .padding(.vertical, 3)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        .onDisappear {
            onReadoutChanged(nil)
        }
    }
}

// MARK: - 11 & 12. 无框 3:4 竖版海报长轴（系列作品斜率轴 / 关联推荐）

struct StatsSeriesShelfView: View {
    let subject: SubjectBo
    let series: SubjectSeries
    let features: AppFeatures
    let marks: CollectionMarks
    let markOrigin: MarkOrigin
    let container: AppContainer
    let onOpenSubject: @MainActor (Int) -> Void
    let onEditCollection: @MainActor (SubjectBo) -> Void

    var body: some View {
        let entries = SubjectStatsSeriesSlope.entries(subject: subject, series: series)
        let cardW = SubjectStatsMetrics.shelfPosterWidth
        let gap = SubjectStatsMetrics.shelfPosterSpacing
        let pitch = cardW + gap
        let totalW = CGFloat(entries.count) * cardW + CGFloat(max(0, entries.count - 1)) * gap
        let plotH = SubjectStatsMetrics.seriesSlopeHeight
        let ys = SubjectStatsSeriesSlope.normalizedYPositions(
            entries: entries,
            topY: SubjectStatsMetrics.seriesSlopeTopInset,
            bottomY: plotH - SubjectStatsMetrics.seriesSlopeBottomInset
        )
        let hasAnyScore = ys.contains { $0 != nil }

        ScrollView(.horizontal) {
            VStack(alignment: .leading, spacing: 6) {
                if hasAnyScore {
                    Canvas { context, _ in
                        let scoredPoints: [(entry: SubjectStatsSeriesSlope.Entry, point: CGPoint)] = entries.enumerated().compactMap { idx, entry in
                            guard let y = ys[idx] else { return nil }
                            return (entry, CGPoint(x: CGFloat(idx) * pitch + cardW / 2, y: y))
                        }
                        if scoredPoints.count >= 2 {
                            var line = Path()
                            line.move(to: scoredPoints[0].point)
                            for item in scoredPoints.dropFirst() {
                                line.addLine(to: item.point)
                            }
                            context.stroke(
                                line,
                                with: .color(ChogumiColors.strokeStrong),
                                style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
                            )
                        }
                        for item in scoredPoints {
                            let pt = item.point
                            if item.entry.isCurrent {
                                let dotR = SubjectStatsMetrics.seriesSlopeCurrentDotRadius
                                context.fill(
                                    Path(ellipseIn: CGRect(x: pt.x - dotR, y: pt.y - dotR, width: dotR * 2, height: dotR * 2)),
                                    with: .color(ChogumiColors.accent)
                                )
                            } else {
                                let dotR = SubjectStatsMetrics.seriesSlopePeerDotRadius
                                let circle = Path(ellipseIn: CGRect(x: pt.x - dotR, y: pt.y - dotR, width: dotR * 2, height: dotR * 2))
                                context.fill(circle, with: .color(ChogumiColors.canvas))
                                context.stroke(circle, with: .color(ChogumiColors.inkSecondary), lineWidth: 2)
                            }

                            let text = context.resolve(
                                Text(verbatim: String(format: "%.2f", item.entry.score))
                                    .font(ChogumiTypography.badge.weight(item.entry.isCurrent ? .bold : .medium).monospacedDigit())
                                    .foregroundStyle(item.entry.isCurrent ? ChogumiColors.inkPrimary : ChogumiColors.inkSecondary)
                            )
                            context.draw(text, at: CGPoint(x: pt.x, y: pt.y - 12), anchor: .center)
                        }
                    }
                    .frame(width: max(cardW, totalW), height: plotH)
                    .accessibilityHidden(true)
                }

                HStack(alignment: .top, spacing: gap) {
                    ForEach(entries) { entry in
                        seriesPosterTile(entry: entry)
                    }
                }
            }
            .padding(.horizontal, SubjectStatsMetrics.horizontalMargin)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }

    @ViewBuilder
    private func seriesPosterTile(entry: SubjectStatsSeriesSlope.Entry) -> some View {
        let targetSubject: SubjectBo = entry.isCurrent
            ? subject
            : SubjectBo(
                id: entry.id,
                type: entry.type,
                name: entry.title,
                nameCn: entry.title,
                imageLarge: entry.coverURL,
                ratingScore: entry.score
            )
        SubjectPosterBadgeCard(
            subjectId: entry.id,
            subjectType: entry.type,
            title: entry.title,
            rawCoverURL: entry.coverURL,
            badgeText: entry.isCurrent ? "本作" : nil,
            ratingScore: entry.score > 0 ? entry.score : nil,
            isCurrentSubject: entry.isCurrent,
            cardWidth: SubjectStatsMetrics.shelfPosterWidth,
            aspectRatio: SubjectStatsMetrics.shelfPosterWidth / SubjectStatsMetrics.shelfPosterHeight,
            features: features,
            marks: marks,
            origin: markOrigin,
            container: container,
            zoomSurface: "subjectStats.series",
            onTap: {
                if !entry.isCurrent {
                    SubjectCoverHintCache.shared.record(
                        subjectId: entry.id,
                        coverURL: entry.coverURL,
                        displayName: entry.title
                    )
                    onOpenSubject(entry.id)
                }
            },
            onEditCollection: { onEditCollection(targetSubject) }
        )
    }
}

struct StatsRecommendationsShelfView: View {
    let recs: [SubjectBo]
    let features: AppFeatures
    let marks: CollectionMarks
    let markOrigin: MarkOrigin
    let container: AppContainer
    let onOpenSubject: @MainActor (Int) -> Void
    let onEditCollection: @MainActor (SubjectBo) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: SubjectStatsMetrics.shelfPosterSpacing) {
                ForEach(recs, id: \.id) { item in
                    let title = displayNameOf(name: item.name, nameCn: item.nameCn)
                    SubjectPosterBadgeCard(
                        subjectId: item.id,
                        subjectType: item.type,
                        title: title,
                        rawCoverURL: item.coverURL,
                        ratingScore: item.ratingScore,
                        ratingRank: item.ratingRank,
                        cardWidth: SubjectStatsMetrics.shelfPosterWidth,
                        aspectRatio: SubjectStatsMetrics.shelfPosterWidth / SubjectStatsMetrics.shelfPosterHeight,
                        features: features,
                        marks: marks,
                        origin: markOrigin,
                        container: container,
                        zoomSurface: "subjectStats.recommendations",
                        onTap: {
                            SubjectCoverHintCache.shared.record(
                                subjectId: item.id,
                                coverURL: item.coverURL,
                                displayName: title
                            )
                            onOpenSubject(item.id)
                        },
                        onEditCollection: { onEditCollection(item) }
                    )
                }
            }
            .padding(.horizontal, SubjectStatsMetrics.horizontalMargin)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }
}
