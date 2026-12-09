import ChogumiModel
import ChogumiUI
import SwiftUI

/// 12 阵容 · 风格锚点 Marquee Pennant
struct LineupChapter: View {
    let context: CareerStoryChapterContext

    private var lineup: Lineup? { context.stats.lineup }

    var body: some View {
        GeometryReader { proxy in
            let scale = CareerStoryScale(size: proxy.size)
            let t = context.effectiveElapsed
            let voiceActors = lineup?.voiceActors ?? []
            let studios = Array((lineup?.studios ?? []).prefix(3))

            CareerStoryTheme.Lineup.charcoal
                .overlay(alignment: .topLeading) {
                    pennantBadge(elapsed: t)
                        .padding(.top, scale.h(104))
                }
                .overlay(alignment: .topLeading) {
                    if let headliner = voiceActors.first {
                        headlinerBox(entry: headliner, elapsed: t)
                            .padding(.horizontal, 20)
                            .padding(.top, scale.h(170))
                    }
                }
                .overlay(alignment: .topLeading) {
                    if voiceActors.count > 1 {
                        creditsSection(
                            coStars: Array(voiceActors.dropFirst().prefix(8)),
                            elapsed: t
                        )
                        .padding(.horizontal, 16)
                        .padding(.top, scale.h(398))
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    if !studios.isEmpty {
                        studiosSection(studios: studios, scale: scale, elapsed: t)
                            .padding(.horizontal, 20)
                            .padding(.bottom, max(24, scale.h(40)))
                    }
                }
                .clipped()
        }
        .ignoresSafeArea()
    }

    // MARK: - 左上燕尾黄锦旗

    private func pennantBadge(elapsed: Double) -> some View {
        let owner = context.isSelf
            ? "你的"
            : "\(CareerStoryPresentation.subjectPronoun(isSelf: false, displayName: context.displayName))的"
        let p = StoryMotionMath.eased(elapsed: elapsed, delay: 0.1, duration: 0.6, curve: .easeOutStrong)

        return Text("\(owner)阵容")
            .font(CareerStoryTheme.Fonts.lineupPennant)
            .foregroundStyle(CareerStoryTheme.Lineup.charcoal)
            .padding(.leading, 22)
            .padding(.trailing, 30)
            .frame(height: 42)
            .background(
                StoryPennantShape(notchRatio: 0.88)
                    .fill(CareerStoryTheme.Lineup.gold)
            )
            .offset(x: -160 * CGFloat(1.0 - p))
    }

    // MARK: - 头牌框与跑马灯泡

    private func headlinerBox(entry: LineupCount, elapsed: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            StoryRevealLine(elapsed: elapsed, delay: 0.4, duration: 0.8) {
                Text(entry.name.name)
                    .font(CareerStoryTheme.Fonts.lineupHeadliner)
                    .tracking(0.3)
                    .foregroundStyle(CareerStoryTheme.Lineup.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
            }

            StoryRevealLine(elapsed: elapsed, delay: 0.52, duration: 0.8) {
                let worksText = Text("出演 \(CareerStoryPresentation.formatCount(entry.works)) 部 ")
                    .font(CareerStoryTheme.Fonts.lineupHeadliner)
                    .foregroundStyle(CareerStoryTheme.Lineup.gold)
                let badgeText = Text("头牌")
                    .font(CareerStoryTheme.Fonts.lineupHeadlinerSmall)
                    .foregroundStyle(CareerStoryTheme.Lineup.secondary)
                Text("\(worksText)\(badgeText)")
                    .tracking(0.3)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 24)
        .padding(.leading, 20)
        .padding(.trailing, 20)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(CareerStoryTheme.Lineup.row)
        )
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(CareerStoryTheme.Lineup.gold)
                .frame(width: 4)
                .padding(.vertical, 24)
        }
        .overlay {
            marqueeBulbsOverlay(elapsed: elapsed)
                .padding(-7)
                .allowsHitTesting(false)
        }
    }

    private func marqueeBulbsOverlay(elapsed: Double) -> some View {
        Canvas { ctx, size in
            let spacing: CGFloat = 18
            let radius: CGFloat = 3
            var points: [CGPoint] = []

            var x: CGFloat = radius
            while x <= size.width - radius {
                points.append(CGPoint(x: x, y: radius))
                x += spacing
            }
            var y: CGFloat = radius + spacing
            while y <= size.height - radius {
                points.append(CGPoint(x: size.width - radius, y: y))
                y += spacing
            }
            x = size.width - radius - spacing
            while x >= radius {
                points.append(CGPoint(x: x, y: size.height - radius))
                x -= spacing
            }
            y = size.height - radius - spacing
            while y > radius {
                points.append(CGPoint(x: radius, y: y))
                y -= spacing
            }

            let loopTime = context.shouldAnimateLoops ? elapsed : 0.18
            for (k, pt) in points.enumerated() {
                let raw = (loopTime / 1.2 - Double(k) * 0.05).truncatingRemainder(dividingBy: 1.0)
                let phase = raw < 0 ? raw + 1.0 : raw
                let intensity: Double
                if phase < 0.15 {
                    intensity = phase / 0.15
                } else if phase < 0.35 {
                    intensity = max(0, 1.0 - (phase - 0.15) / 0.20)
                } else {
                    intensity = 0
                }

                let rect = CGRect(x: pt.x - radius, y: pt.y - radius, width: radius * 2, height: radius * 2)
                if intensity > 0.12 {
                    let glowRect = rect.insetBy(dx: -3, dy: -3)
                    ctx.fill(
                        Path(ellipseIn: glowRect),
                        with: .color(CareerStoryTheme.Lineup.gold.opacity(intensity * 0.45))
                    )
                    ctx.fill(
                        Path(ellipseIn: rect),
                        with: .color(CareerStoryTheme.Lineup.bulbLit.opacity(0.45 + 0.55 * intensity))
                    )
                } else {
                    ctx.fill(
                        Path(ellipseIn: rect),
                        with: .color(CareerStoryTheme.Lineup.bulbOff)
                    )
                }
            }
        }
    }

    // MARK: - 联合主演（电影海报演员表）

    private func creditsSection(coStars: [LineupCount], elapsed: Double) -> some View {
        VStack(spacing: 14) {
            Text("联合主演")
                .font(CareerStoryTheme.Fonts.lineupSectionTag)
                .tracking(3)
                .foregroundStyle(CareerStoryTheme.Lineup.weak)

            LineupCenteredFlowLayout(horizontalSpacing: 14, verticalSpacing: 4) {
                ForEach(Array(coStars.enumerated()), id: \.offset) { idx, entry in
                    let isLarge = idx == 0 || idx == 3
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(entry.name.name)
                            .font(isLarge ? CareerStoryTheme.Fonts.lineupBillingLarge : CareerStoryTheme.Fonts.lineupBillingRegular)
                            .tracking(0.6)
                            .foregroundStyle(CareerStoryTheme.Lineup.white)

                        Text(String(entry.works))
                            .font(CareerStoryTheme.Fonts.lineupBillingCount)
                            .foregroundStyle(CareerStoryTheme.Lineup.weak)
                    }
                    .storyFadeUp(elapsed: elapsed, delay: 0.9 + Double(idx) * 0.09, duration: 0.6)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - 底部出品公司三行

    private func studiosSection(studios: [LineupCount], scale: CareerStoryScale, elapsed: Double) -> some View {
        let maxWorks = max(1, studios.map(\.works).max() ?? 1)
        let rowHeight = max(42, scale.h(52))

        return VStack(spacing: max(6, scale.h(8))) {
            Text("出品")
                .font(CareerStoryTheme.Fonts.lineupSectionTag)
                .tracking(3)
                .foregroundStyle(CareerStoryTheme.Lineup.weak)
                .padding(.bottom, 4)

            ForEach(Array(studios.enumerated()), id: \.offset) { idx, entry in
                let barProgress = StoryMotionMath.eased(
                    elapsed: elapsed,
                    delay: 1.8 + Double(idx) * 0.11,
                    duration: 0.8,
                    curve: .easeOutStrong
                )
                let fillWidth = 110.0 * CGFloat(entry.works) / CGFloat(maxWorks)

                HStack(spacing: 0) {
                    Rectangle()
                        .fill(CareerStoryTheme.Lineup.gold)
                        .frame(width: 4)
                        .padding(.trailing, 14)

                    Text(entry.name.name)
                        .font(CareerStoryTheme.Fonts.lineupStudioName)
                        .tracking(0.4)
                        .foregroundStyle(CareerStoryTheme.Lineup.white)
                        .lineLimit(1)

                    Spacer(minLength: 10)

                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(CareerStoryTheme.Lineup.chip)
                        Rectangle()
                            .fill(CareerStoryTheme.Lineup.blue)
                            .frame(width: max(4, fillWidth))
                            .scaleEffect(x: CGFloat(max(0, barProgress)), y: 1, anchor: .leading)
                    }
                    .frame(width: 110, height: 8)
                    .clipShape(Capsule())
                    .padding(.trailing, 12)

                    Text(String(entry.works))
                        .font(CareerStoryTheme.Fonts.lineupStudioCount)
                        .foregroundStyle(CareerStoryTheme.Lineup.white)
                        .frame(width: 28, alignment: .trailing)
                        .padding(.trailing, 16)
                }
                .frame(height: rowHeight)
                .background(CareerStoryTheme.Lineup.row)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .storyFadeUp(elapsed: elapsed, delay: 1.5 + Double(idx) * 0.11, duration: 0.6)
            }
        }
    }
}

private struct LineupCenteredFlowLayout: Layout {
    var horizontalSpacing: CGFloat = 14
    var verticalSpacing: CGFloat = 6

    nonisolated func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        let maxWidth = proposal.width ?? 360
        let rows = buildRows(maxWidth: maxWidth, subviews: subviews)
        let totalHeight = rows.reduce(CGFloat(0)) { acc, row in
            acc + row.height
        } + verticalSpacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: maxWidth, height: totalHeight)
    }

    nonisolated func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        let rows = buildRows(maxWidth: bounds.width, subviews: subviews)
        var y = bounds.minY
        for row in rows {
            var x = bounds.minX + (bounds.width - row.width) / 2
            for item in row.items {
                let itemY = y + (row.height - item.size.height)
                subviews[item.index].place(
                    at: CGPoint(x: x, y: itemY),
                    anchor: .topLeading,
                    proposal: ProposedViewSize(item.size)
                )
                x += item.size.width + horizontalSpacing
            }
            y += row.height + verticalSpacing
        }
    }

    private struct Row {
        var items: [(index: Int, size: CGSize)] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private nonisolated func buildRows(maxWidth: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for idx in subviews.indices {
            let size = subviews[idx].sizeThatFits(.unspecified)
            let needed = current.items.isEmpty ? size.width : current.width + horizontalSpacing + size.width
            if !current.items.isEmpty && needed > maxWidth {
                rows.append(current)
                current = Row(items: [(idx, size)], width: size.width, height: size.height)
            } else {
                current.items.append((idx, size))
                current.width = needed
                current.height = max(current.height, size.height)
            }
        }
        if !current.items.isEmpty {
            rows.append(current)
        }
        return rows
    }
}

#if DEBUG
#Preview("12 阵容 · 全部") {
    LineupChapter(context: CareerStoryFixtures.makeContext(domain: .all, phase: .settled))
}
#endif
