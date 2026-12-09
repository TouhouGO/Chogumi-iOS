import ChogumiModel
import ChogumiUI
import SwiftUI

/// 02 看完了多少 — Lemon Primer（右上柠檬色变形有机块 + 出血实心色圆 + 左下圆点图例）。
struct DoneCountChapter: View {
    let context: CareerStoryChapterContext

    private struct CircleItem: Identifiable {
        let id: String
        let label: String
        let count: Int
        let secondaryCount: Int
        let color: Color
        let centerRef: CGPoint
        let fromOffsetX: CGFloat
        let diameter: CGFloat
    }

    var body: some View {
        GeometryReader { proxy in
            let scale = CareerStoryScale(size: proxy.size)
            let elapsed = context.effectiveElapsed
            let items = buildItems()
            let blobIn = StoryMotionMath.eased(elapsed: elapsed, delay: 0, duration: 1.1, curve: .springBlob)
            let morphPhase = context.shouldAnimateLoops
                ? 0.5 - 0.5 * cos(elapsed / 9.0 * .pi * 2.0)
                : 0.0

            ZStack(alignment: .topLeading) {
                CareerStoryTheme.DoneCount.paper
                    .overlay(alignment: .topLeading) {
                        // 右上柠檬色有机形（520 × 470，left: -40, top: -60）放进 overlay 防止撑宽主容器
                        LemonOrganicBlobShape(morph: morphPhase)
                            .fill(CareerStoryTheme.DoneCount.lemon)
                            .frame(width: scale.w(520), height: scale.h(470))
                            .scaleEffect(
                                context.isSettledOrReduced ? 1.0 : StoryMotionMath.lerpCG(0.2, 1.0, blobIn),
                                anchor: UnitPoint(x: 0.70, y: 0.0)
                            )
                            .rotationEffect(.degrees(context.isSettledOrReduced ? 0 : -12 * (1.0 - blobIn)))
                            .opacity(context.isSettledOrReduced ? 1.0 : min(1.0, StoryMotionMath.linearProgress(elapsed: elapsed, delay: 0, duration: 0.35)))
                            .offset(x: scale.x(-40), y: scale.y(-60))
                            .accessibilityHidden(true)
                    }
                    .overlay {
                        // 出血纯色圆（仅一个域时留一枚大圆）
                        ZStack {
                            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                                let p = StoryMotionMath.eased(
                                    elapsed: elapsed,
                                    delay: 0.6 + Double(index) * 0.09,
                                    duration: 1.1,
                                    curve: .springRoll
                                )
                                let opacity = context.isSettledOrReduced
                                    ? 1.0
                                    : min(1.0, StoryMotionMath.linearProgress(elapsed: elapsed, delay: 0.6 + Double(index) * 0.09, duration: 0.35))
                                let d = item.diameter * scale.sx

                                Circle()
                                    .fill(item.color)
                                    .frame(width: d, height: d)
                                    .scaleEffect(context.isSettledOrReduced ? 1.0 : StoryMotionMath.lerpCG(0.6, 1.0, p))
                                    .opacity(opacity)
                                    .position(
                                        x: scale.x(item.centerRef.x) + (context.isSettledOrReduced ? 0 : item.fromOffsetX * CGFloat(1.0 - p)),
                                        y: scale.y(item.centerRef.y)
                                    )
                                    .accessibilityHidden(true)
                            }
                        }
                    }

                // 顶部主数字块（top: 132, horizontal: 28）
                headBlock(elapsed: elapsed)
                    .padding(.horizontal, 28)
                    .padding(.top, 132)

                // 左下圆点图例（多于 1 项时显示）
                if showsLegend(items: items) {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(Array(legendRows.enumerated()), id: \.element.id) { idx, row in
                            legendRowView(row: row)
                                .storyFadeUp(
                                    elapsed: elapsed,
                                    delay: 1.2 + Double(idx) * 0.08,
                                    duration: 0.6
                                )
                        }
                    }
                    .padding(.leading, 28)
                    .padding(.bottom, 58)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
        .ignoresSafeArea()
    }

    private func headBlock(elapsed: Double) -> some View {
        let stats = context.stats
        let copy = context.domainCopy
        let who = CareerStoryPresentation.subjectPronoun(isSelf: context.isSelf, displayName: context.displayName)
        let doneTotal = stats.statusCounts[.done] ?? 0
        let doingTotal = stats.statusCounts[.doing] ?? 0
        let wishTotal = stats.statusCounts[.wish] ?? 0
        let displayCount = Int(
            StoryMotionMath.countOutValue(
                target: Double(doneTotal),
                elapsed: elapsed,
                delay: 0.3,
                duration: 1.3
            ).rounded()
        )

        let subtitle: String = if context.domain == .all {
            "另有 \(CareerStoryPresentation.formatCount(doingTotal)) 部正在进行"
        } else {
            "\(copy.doingVerb) \(CareerStoryPresentation.formatCount(doingTotal)) \(copy.unit)，\(copy.wishVerb) \(CareerStoryPresentation.formatCount(wishTotal)) \(copy.unit)"
        }

        return VStack(alignment: .leading, spacing: 0) {
            Text("\(who)已经\(copy.doneVerb)\(context.domain == .all ? "了" : "")")
                .font(CareerStoryTheme.Fonts.doneKicker)
                .tracking(-0.4)
                .foregroundStyle(CareerStoryTheme.DoneCount.ink)

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(CareerStoryPresentation.formatCount(displayCount))
                    .font(CareerStoryTheme.Fonts.doneFigure)
                    .tracking(-6)
                    .foregroundStyle(CareerStoryTheme.DoneCount.ink)
                    .contentTransition(.numericText(value: Double(displayCount)))
                    .minimumScaleFactor(0.55)
                    .lineLimit(1)

                Text(copy.unit)
                    .font(CareerStoryTheme.Fonts.doneUnit)
                    .tracking(-0.5)
                    .foregroundStyle(CareerStoryTheme.DoneCount.ink)
            }
            .padding(.top, 2)

            Text(subtitle)
                .font(CareerStoryTheme.Fonts.doneMeta)
                .foregroundStyle(CareerStoryTheme.DoneCount.subInk)
                .padding(.top, 8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private struct LegendRow: Identifiable {
        let id: String
        let title: String
        let detail: String
        let color: Color
    }

    private var legendRows: [LegendRow] {
        let copy = context.domainCopy
        if context.domain == .all {
            let ranked = CareerPortrait.rankedLadders(from: context.statistics.byType.mapValues(\.statusCounts))
            return ranked.map { entry in
                let domainCopy = CareerStoryDomainCopy.of(subjectType: entry.type)
                let countText = "\(CareerStoryPresentation.formatCount(entry.ladder.done)) \(domainCopy.unit)"
                let detail = entry.ladder.doing > 0
                    ? "\(countText)  在追 \(CareerStoryPresentation.formatCount(entry.ladder.doing))"
                    : countText
                return LegendRow(
                    id: "dom:\(entry.type.rawValue)",
                    title: domainCopy.name,
                    detail: detail,
                    color: CareerStoryTheme.DoneCount.domainColor(for: entry.type)
                )
            }
        }
        let statuses: [CollectionType] = [.done, .doing, .wish, .onHold, .dropped]
        return statuses.enumerated().map { idx, status in
            let count = context.stats.statusCounts[status] ?? 0
            return LegendRow(
                id: "st:\(status.rawValue)",
                title: status.displayLabel(for: context.domain.subjectType),
                detail: "\(CareerStoryPresentation.formatCount(count)) \(copy.unit)",
                color: CareerStoryTheme.DoneCount.circlePalette[idx % CareerStoryTheme.DoneCount.circlePalette.count]
            )
        }
    }

    private func legendRowView(row: LegendRow) -> some View {
        HStack(spacing: 14) {
            Circle()
                .fill(row.color)
                .frame(width: 15, height: 15)

            Text(row.title)
                .font(CareerStoryTheme.Fonts.doneLegendTitle)
                .tracking(-0.2)
                .foregroundStyle(CareerStoryTheme.DoneCount.ink)
                .frame(minWidth: 58, alignment: .leading)

            Text(row.detail)
                .font(CareerStoryTheme.Fonts.doneLegendCount)
                .foregroundStyle(CareerStoryTheme.DoneCount.secondary)
        }
    }

    private func showsLegend(items: [CircleItem]) -> Bool {
        if context.domain == .all {
            return items.count > 1
        }
        return true
    }

    private func buildItems() -> [CircleItem] {
        let positions: [(CGPoint, CGFloat)] = [
            (CGPoint(x: 400, y: 500), 260),
            (CGPoint(x: 330, y: 722), 260),
            (CGPoint(x: 228, y: 566), 260),
            (CGPoint(x: 396, y: 836), 260),
            (CGPoint(x: 10, y: 474), -260),
        ]

        if context.domain == .all {
            let ranked = CareerPortrait.rankedLadders(from: context.statistics.byType.mapValues(\.statusCounts))
                .filter { $0.ladder.done > 0 }
            if ranked.count == 1, let only = ranked.first {
                return [
                    CircleItem(
                        id: "only:\(only.type.rawValue)",
                        label: CareerStoryDomainCopy.of(subjectType: only.type).name,
                        count: only.ladder.done,
                        secondaryCount: only.ladder.doing,
                        color: CareerStoryTheme.DoneCount.domainColor(for: only.type),
                        centerRef: CGPoint(x: 310, y: 640),
                        fromOffsetX: 260,
                        diameter: 300
                    ),
                ]
            }
            return ranked.prefix(5).enumerated().map { idx, entry in
                let pos = positions[idx % positions.count]
                let diameter = min(280, max(48, (sqrt(Double(entry.ladder.done)) * 11.5).rounded()))
                return CircleItem(
                    id: "dom:\(entry.type.rawValue)",
                    label: CareerStoryDomainCopy.of(subjectType: entry.type).name,
                    count: entry.ladder.done,
                    secondaryCount: entry.ladder.doing,
                    color: CareerStoryTheme.DoneCount.domainColor(for: entry.type),
                    centerRef: pos.0,
                    fromOffsetX: pos.1,
                    diameter: CGFloat(diameter)
                )
            }
        }

        let statuses: [CollectionType] = [.done, .doing, .wish, .onHold, .dropped]
        let multiplier: Double = (context.domain == .book || context.domain == .anime) ? 11.5 : 16.0
        return statuses.enumerated().compactMap { idx, status in
            let count = context.stats.statusCounts[status] ?? 0
            guard count > 0 else { return nil }
            let pos = positions[idx % positions.count]
            let diameter = min(280, max(40, (sqrt(Double(count)) * multiplier).rounded()))
            return CircleItem(
                id: "st:\(status.rawValue)",
                label: status.displayLabel(for: context.domain.subjectType),
                count: count,
                secondaryCount: 0,
                color: CareerStoryTheme.DoneCount.circlePalette[idx % CareerStoryTheme.DoneCount.circlePalette.count],
                centerRef: pos.0,
                fromOffsetX: pos.1,
                diameter: CGFloat(diameter)
            )
        }
    }
}

/// 02 柠檬色有机变形色块（两条 SVG 路径控制点之间平滑插值，9s 一轮）。
private nonisolated struct LemonOrganicBlobShape: Shape {
    var morph: Double

    var animatableData: Double {
        get { morph }
        set { morph = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 520.0
        let sy = rect.height / 470.0
        func pt(_ ax: CGFloat, _ ay: CGFloat, _ bx: CGFloat, _ by: CGFloat) -> CGPoint {
            let x = ax + (bx - ax) * CGFloat(morph)
            let y = ay + (by - ay) * CGFloat(morph)
            return CGPoint(x: rect.minX + x * sx, y: rect.minY + y * sy)
        }

        var path = Path()
        path.move(to: pt(60, 0, 40, 0))
        path.addLine(to: pt(520, 0, 520, 0))
        path.addLine(to: pt(520, 360, 520, 390))
        path.addCurve(
            to: pt(270, 455, 260, 440),
            control1: pt(470, 430, 460, 450),
            control2: pt(380, 470, 360, 465)
        )
        path.addCurve(
            to: pt(30, 300, 40, 290),
            control1: pt(150, 440, 160, 418),
            control2: pt(60, 400, 70, 380)
        )
        path.addCurve(
            to: pt(60, 0, 40, 0),
            control1: pt(0, 200, 10, 200),
            control2: pt(10, 80, 0, 90)
        )
        path.closeSubpath()
        return path
    }
}

#if DEBUG
#Preview("02 看完了多少 全部") {
    DoneCountChapter(context: CareerStoryFixtures.makeContext(domain: .all, phase: .settled))
}

#Preview("02 看完了多少 书籍") {
    DoneCountChapter(context: CareerStoryFixtures.makeContext(domain: .book, phase: .settled))
}
#endif
