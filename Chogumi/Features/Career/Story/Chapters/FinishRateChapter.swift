import ChogumiModel
import ChogumiUI
import SwiftUI

/// 新章 完成率 — Scallop Dial（书籍「读完率」/ 游戏「通关率」：纯黑舞台 + 12 瓣扇贝慢转徽章 + 酸橙脉动点 + 暖白四行条）。
struct FinishRateChapter: View {
    let context: CareerStoryChapterContext

    private struct BarRow: Identifiable {
        let id: String
        let label: String
        let count: Int
        let color: Color
    }

    var body: some View {
        GeometryReader { proxy in
            let scale = CareerStoryScale(size: proxy.size)
            let elapsed = context.effectiveElapsed
            let stats = context.stats
            let copy = context.domainCopy
            let rate = stats.finishRate ?? 0
            let displayRate = Int(
                StoryMotionMath.countOutValue(
                    target: Double(rate),
                    elapsed: elapsed,
                    delay: 0.3,
                    duration: 1.3
                ).rounded()
            )
            let badgeIn = StoryMotionMath.eased(elapsed: elapsed, delay: 0.3, duration: 0.9, curve: .springRoll)
            let badgeOpacity = context.isSettledOrReduced
                ? 1.0
                : min(1.0, StoryMotionMath.linearProgress(elapsed: elapsed, delay: 0.3, duration: 0.3))
            let slowSpinDegrees = context.shouldAnimateLoops
                ? max(0, elapsed - 1.2) / 40.0 * 360.0
                : 0.0
            let limePulse = context.shouldAnimateLoops && elapsed >= 1.4
                ? 0.5 - 0.5 * cos((elapsed - 1.4) / 1.6 * .pi * 2.0)
                : 0.0
            let sheetIn = StoryMotionMath.eased(elapsed: elapsed, delay: 0.9, duration: 0.8, curve: .easeOutSheet)

            ZStack(alignment: .topLeading) {
                CareerStoryTheme.FinishRate.stage

                // 标题与副标题（top: 118, left: 24）
                VStack(alignment: .leading, spacing: 8) {
                    Text(copy.finishWord)
                        .font(CareerStoryTheme.Fonts.finishTitle)
                        .tracking(-1.6)
                        .foregroundStyle(CareerStoryTheme.FinishRate.titleInk)

                    Text("\(copy.doneVerb)的，和半途放下的放在一起算")
                        .font(CareerStoryTheme.Fonts.finishSub)
                        .foregroundStyle(CareerStoryTheme.FinishRate.subInk)
                }
                .padding(.horizontal, 24)
                .padding(.top, 118)
                .storyFadeUp(elapsed: elapsed, delay: 0.1, duration: 0.6)

                // 中央 240pt 12 瓣扇贝徽章（top: 222）
                let badgeSize = scale.w(240)
                ZStack {
                    ScallopDialShape(lobes: 12)
                        .fill(CareerStoryTheme.FinishRate.paper)
                        .overlay {
                            ScallopDialShape(lobes: 12)
                                .stroke(CareerStoryTheme.FinishRate.paper, style: StrokeStyle(lineWidth: 18, lineJoin: .round))
                        }
                        .padding(12)
                        .rotationEffect(.degrees(slowSpinDegrees))

                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(String(displayRate))
                            .font(CareerStoryTheme.Fonts.finishFigure)
                            .tracking(-2)
                            .foregroundStyle(CareerStoryTheme.FinishRate.ink)
                            .contentTransition(.numericText(value: Double(displayRate)))
                        Text("%")
                            .font(CareerStoryTheme.Fonts.finishPercent)
                            .foregroundStyle(CareerStoryTheme.FinishRate.ink)
                    }

                    // 右上 20pt 酸橙脉动点（4pt 黑边）
                    ZStack {
                        if limePulse > 0.01 {
                            Circle()
                                .fill(CareerStoryTheme.FinishRate.lime.opacity(0.35 * limePulse))
                                .frame(width: 20 + 20 * CGFloat(limePulse), height: 20 + 20 * CGFloat(limePulse))
                        }
                        Circle()
                            .fill(CareerStoryTheme.FinishRate.lime)
                            .frame(width: 20, height: 20)
                            .overlay {
                                Circle().stroke(CareerStoryTheme.FinishRate.stage, lineWidth: 4)
                            }
                    }
                    .frame(width: badgeSize, height: badgeSize, alignment: .topTrailing)
                    .offset(x: -28 * scale.sx, y: 30 * scale.sx)
                }
                .frame(width: badgeSize, height: badgeSize)
                .scaleEffect(context.isSettledOrReduced ? 1.0 : StoryMotionMath.lerpCG(0.6, 1.0, badgeIn))
                .rotationEffect(.degrees(context.isSettledOrReduced ? 0 : 120.0 * (1.0 - badgeIn)))
                .opacity(badgeOpacity)
                .position(x: proxy.size.width / 2, y: scale.y(222) + badgeSize / 2)

                // 下半屏暖白圆角纸页（按屏高缩放，402×874 下为 330pt，避免小屏压住扇贝徽章）
                bottomSheet(elapsed: elapsed)
                    .frame(height: scale.h(330))
                    .offset(y: context.isSettledOrReduced ? 0 : 350 * CGFloat(1.0 - sheetIn))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
        .ignoresSafeArea()
    }

    private func bottomSheet(elapsed: Double) -> some View {
        let rows = statusRows
        let maxCount = max(1, rows.map(\.count).max() ?? 1)
        let conclusion = CareerStoryPresentation.finishConclusion(
            domain: context.domain,
            statusCounts: context.stats.statusCounts
        )

        return VStack(alignment: .leading, spacing: 0) {
            Text(conclusion)
                .font(CareerStoryTheme.Fonts.finishLine)
                .foregroundStyle(CareerStoryTheme.FinishRate.ink)
                .padding(.bottom, 18)

            ForEach(Array(rows.enumerated()), id: \.element.id) { idx, row in
                let grow = StoryMotionMath.eased(
                    elapsed: elapsed,
                    delay: 1.5 + Double(idx) * 0.09,
                    duration: 0.7,
                    curve: .easeOutStrong
                )
                let widthRatio = max(0.02, Double(row.count) / Double(maxCount))

                HStack(spacing: 12) {
                    Text(row.label)
                        .font(CareerStoryTheme.Fonts.finishRow)
                        .foregroundStyle(CareerStoryTheme.FinishRate.secondary)
                        .frame(width: 52, alignment: .leading)

                    GeometryReader { trackProxy in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(CareerStoryTheme.FinishRate.track)
                            Capsule()
                                .fill(row.color)
                                .frame(width: max(4, trackProxy.size.width * CGFloat(widthRatio)))
                                .scaleEffect(x: CGFloat(max(0, grow)), y: 1, anchor: .leading)
                        }
                    }
                    .frame(height: 10)

                    Text(CareerStoryPresentation.formatCount(row.count))
                        .font(CareerStoryTheme.Fonts.finishRow)
                        .foregroundStyle(CareerStoryTheme.FinishRate.ink)
                        .frame(width: 44, alignment: .trailing)
                }
                .frame(height: 46)
                .overlay(alignment: .top) {
                    Rectangle()
                        .fill(CareerStoryTheme.FinishRate.divider)
                        .frame(height: 1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 28)
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            UnevenRoundedRectangle(
                topLeadingRadius: 34,
                bottomLeadingRadius: 0,
                bottomTrailingRadius: 0,
                topTrailingRadius: 34,
                style: .continuous
            )
            .fill(CareerStoryTheme.FinishRate.paper)
        )
    }

    private var statusRows: [BarRow] {
        let counts = context.stats.statusCounts
        let subjectType = context.domain.subjectType
        return [
            BarRow(id: "done", label: CollectionType.done.displayLabel(for: subjectType), count: counts[.done] ?? 0, color: CareerStoryTheme.FinishRate.upGreen),
            BarRow(id: "doing", label: CollectionType.doing.displayLabel(for: subjectType), count: counts[.doing] ?? 0, color: CareerStoryTheme.FinishRate.ink),
            BarRow(id: "hold", label: CollectionType.onHold.displayLabel(for: subjectType), count: counts[.onHold] ?? 0, color: CareerStoryTheme.FinishRate.holdGray),
            BarRow(id: "drop", label: CollectionType.dropped.displayLabel(for: subjectType), count: counts[.dropped] ?? 0, color: CareerStoryTheme.FinishRate.dropRed),
        ]
    }
}

/// 12 瓣柔和扇贝多边形（内径 92 / 外径 104，圆角连接）。
private nonisolated struct ScallopDialShape: Shape {
    let lobes: Int

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let outerR = min(rect.width, rect.height) / 2.0
        let innerR = outerR * (92.0 / 104.0)
        let vertices = lobes * 2

        var path = Path()
        for k in 0..<vertices {
            let angle = Double(k) / Double(vertices) * .pi * 2.0
            let r = k % 2 == 1 ? innerR : outerR
            let point = CGPoint(
                x: center.x + CGFloat(cos(angle)) * r,
                y: center.y + CGFloat(sin(angle)) * r
            )
            if k == 0 {
                path.move(to: point)
            } else {
                path.addLine(to: point)
            }
        }
        path.closeSubpath()
        return path
    }
}

#if DEBUG
#Preview("完成率 书籍") {
    FinishRateChapter(context: CareerStoryFixtures.makeContext(domain: .book, phase: .settled))
}

#Preview("完成率 游戏") {
    FinishRateChapter(context: CareerStoryFixtures.makeContext(domain: .game, phase: .settled))
}
#endif
