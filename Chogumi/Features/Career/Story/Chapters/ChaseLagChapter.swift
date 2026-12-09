import ChogumiModel
import ChogumiUI
import SwiftUI

/// 06 追得多紧 — Violet Ruler（仅本人：珍珠灰画布 + 青柠扫频播放头 + 五段刻度尺 + 墨黑底板 10 泳道）。
struct ChaseLagChapter: View {
    let context: CareerStoryChapterContext

    private struct TierSegment: Identifiable {
        let id: Int
        let label: String
        let percent: Int
        let startRatio: Double
        let widthRatio: Double
        let color: Color
        let labelAbove: Bool
    }

    var body: some View {
        GeometryReader { proxy in
            let scale = CareerStoryScale(size: proxy.size)
            let elapsed = context.effectiveElapsed
            let segments = buildSegments()
            let sameDayPercent = segments.first?.percent ?? 0
            let chasePercent = context.stats.rhythm?.chaseShare ?? sameDayPercent
            let useSameDayHeadline = sameDayPercent > 0
            let headlinePercent = useSameDayHeadline ? sameDayPercent : chasePercent
            let headlineSubtitle = useSameDayHeadline ? "在播出当天就看了" : "在播出后一周内就看了"
            let displayPercent = Int(
                StoryMotionMath.countOutValue(
                    target: Double(headlinePercent),
                    elapsed: elapsed,
                    delay: 0.3,
                    duration: 1.3
                ).rounded()
            )
            let slabIn = StoryMotionMath.eased(elapsed: elapsed, delay: 1.4, duration: 0.8, curve: .easeOutSheet)

            ZStack(alignment: .topLeading) {
                CareerStoryTheme.ChaseLag.canvas

                // 顶部标题（按屏高比例定位，402×874 下为 126pt）
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(Text("\(String(displayPercent))%").foregroundStyle(CareerStoryTheme.ChaseLag.violet)) 的集数")
                        .font(CareerStoryTheme.Fonts.chaseTitle)
                        .tracking(-1)
                        .foregroundStyle(CareerStoryTheme.ChaseLag.ink)
                        .contentTransition(.numericText(value: Double(displayPercent)))

                    Text(headlineSubtitle)
                        .font(CareerStoryTheme.Fonts.chaseTitle)
                        .tracking(-1)
                        .foregroundStyle(CareerStoryTheme.ChaseLag.ink)
                }
                .padding(.horizontal, 24)
                .padding(.top, scale.h(126))
                .storyFadeUp(elapsed: elapsed, delay: 0.0, duration: 0.7)

                // 中段五段分钟刻度尺 + 青柠扫描播放头
                rulerView(segments: segments, elapsed: elapsed)
                    .frame(height: 150)
                    .padding(.horizontal, 24)
                    .padding(.top, scale.y(270))

                // 底部墨黑底板（按屏高缩放，402×874 下为 330pt，避免小屏遮挡刻度尺）
                bottomSlab(elapsed: elapsed)
                    .frame(height: scale.h(330))
                    .padding(.horizontal, 16)
                    .padding(.bottom, max(20, scale.h(34)))
                    .offset(y: context.isSettledOrReduced ? 0 : 380 * CGFloat(1.0 - slabIn))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
        .ignoresSafeArea()
    }

    private func rulerView(segments: [TierSegment], elapsed: Double) -> some View {
        let playheadProgress = context.isSettledOrReduced
            ? 1.0
            : StoryMotionMath.eased(elapsed: elapsed, delay: 0.5, duration: 2.4, curve: .playheadSweep)

        return GeometryReader { proxy in
            let width = proxy.size.width
            let tickTop: CGFloat = 56
            let tickHeight: CGFloat = 56

            ZStack(alignment: .topLeading) {
                // 刻度底轨 + 各段着色弹起刻度
                Canvas { ctx, size in
                    let step: CGFloat = 6.0
                    let barW: CGFloat = 1.5
                    var x: CGFloat = 0
                    while x <= size.width {
                        let ratio = Double(x / max(1, size.width))
                        let seg = segments.first { ratio >= $0.startRatio && ratio < $0.startRatio + $0.widthRatio } ?? segments.last
                        if let seg {
                            let delay = 0.5 + 2.4 * (seg.startRatio + seg.widthRatio * 0.4)
                            let tickPop = context.isSettledOrReduced
                                ? 1.0
                                : StoryMotionMath.eased(elapsed: elapsed, delay: delay, duration: 0.5, curve: .springTick)
                            let scaleY = 0.42 + 0.58 * tickPop
                            let h = tickHeight * CGFloat(scaleY)
                            let rect = CGRect(x: x, y: tickTop + (tickHeight - h), width: barW, height: h)
                            ctx.fill(Path(rect), with: .color(seg.color))
                        } else {
                            let rect = CGRect(x: x, y: tickTop, width: barW, height: tickHeight)
                            ctx.fill(Path(rect), with: .color(CareerStoryTheme.ChaseLag.tickBase))
                        }
                        x += step
                    }
                }
                .accessibilityHidden(true)

                // 上下错落百分比标注
                ForEach(segments) { seg in
                    if seg.percent > 0 {
                        let delay = 0.5 + 2.4 * (seg.startRatio + seg.widthRatio * 0.4)
                        let anchorX = min(max(0, width * CGFloat(seg.startRatio)), width - 54)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("\(String(seg.percent))%")
                                .font(CareerStoryTheme.Fonts.chaseSegPercent)
                                .foregroundStyle(CareerStoryTheme.ChaseLag.ink)
                            Text(seg.label)
                                .font(CareerStoryTheme.Fonts.chaseSegLabel)
                                .foregroundStyle(CareerStoryTheme.ChaseLag.secondary)
                        }
                        .fixedSize()
                        .offset(x: anchorX, y: seg.labelAbove ? 0 : tickTop + tickHeight + 8)
                        .storyFadeUp(elapsed: elapsed, delay: delay, duration: 0.4)
                    }
                }

                // 青柠色扫描播放头
                let headX = width * CGFloat(playheadProgress)
                ZStack(alignment: .top) {
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(CareerStoryTheme.ChaseLag.lime)
                        .frame(width: 3, height: 84)
                        .overlay {
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .stroke(CareerStoryTheme.ChaseLag.ink, lineWidth: 1.5)
                        }
                        .offset(y: 6)

                    Circle()
                        .fill(CareerStoryTheme.ChaseLag.lime)
                        .frame(width: 15, height: 15)
                        .overlay {
                            Circle().stroke(CareerStoryTheme.ChaseLag.ink, lineWidth: 1.5)
                        }
                        .offset(y: -2)
                }
                .offset(x: headX - 7.5, y: tickTop - 16)
                .accessibilityHidden(true)
            }
        }
    }

    private func bottomSlab(elapsed: Double) -> some View {
        let median = context.stats.rhythm?.medianSpanDays
        let displayMedian = median.map { value in
            Int(
                StoryMotionMath.countOutValue(
                    target: Double(value),
                    elapsed: elapsed,
                    delay: 0.3,
                    duration: 1.3
                ).rounded()
            )
        }
        let who = CareerStoryPresentation.subjectPronoun(isSelf: context.isSelf, displayName: context.displayName)
        let lanes = normalizedSpanLanes

        return VStack(alignment: .leading, spacing: 0) {
            Text("一部作品从第一集到最后一集")
                .font(CareerStoryTheme.Fonts.chaseSlabKicker)
                .foregroundStyle(CareerStoryTheme.ChaseLag.muted)

            if let displayMedian {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(String(displayMedian))
                        .font(CareerStoryTheme.Fonts.chaseSlabFigure)
                        .tracking(-2)
                        .foregroundStyle(CareerStoryTheme.ChaseLag.white)
                        .contentTransition(.numericText(value: Double(displayMedian)))
                    Text("天")
                        .font(CareerStoryTheme.Fonts.chaseSlabUnit)
                        .foregroundStyle(CareerStoryTheme.ChaseLag.white)
                }
                .padding(.top, 4)

                Text("是\(who)看完一部的中位数")
                    .font(CareerStoryTheme.Fonts.chaseSlabDesc)
                    .foregroundStyle(CareerStoryTheme.ChaseLag.muted)
                    .padding(.top, 2)
            } else {
                Text("—")
                    .font(CareerStoryTheme.Fonts.chaseSlabFigure)
                    .foregroundStyle(CareerStoryTheme.ChaseLag.white)
                    .padding(.top, 4)

                Text("暂无足够完整的追完跨度记录")
                    .font(CareerStoryTheme.Fonts.chaseSlabDesc)
                    .foregroundStyle(CareerStoryTheme.ChaseLag.muted)
                    .padding(.top, 2)
            }

            if lanes.count >= 3 {
                VStack(spacing: 7) {
                    ForEach(Array(lanes.enumerated()), id: \.offset) { idx, lane in
                        let grow = StoryMotionMath.eased(
                            elapsed: elapsed,
                            delay: 1.9 + Double(idx) * 0.07,
                            duration: 0.8,
                            curve: .easeOutStrong
                        )
                        GeometryReader { laneProxy in
                            ZStack(alignment: .leading) {
                                Capsule().fill(CareerStoryTheme.ChaseLag.laneTrack)
                                Capsule()
                                    .fill(idx % 3 == 0 ? CareerStoryTheme.ChaseLag.lime : CareerStoryTheme.ChaseLag.violet)
                                    .frame(width: max(8, laneProxy.size.width * CGFloat(lane.widthRatio)))
                                    .scaleEffect(x: CGFloat(max(0, grow)), y: 1, anchor: .leading)
                                    .offset(x: laneProxy.size.width * CGFloat(lane.startRatio))
                            }
                        }
                        .frame(height: 9)
                    }
                }
                .padding(.top, 20)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 22)
        .padding(.top, 24)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(CareerStoryTheme.ChaseLag.ink)
        )
    }

    private func buildSegments() -> [TierSegment] {
        let labels = ["当天", "一周内", "一月内", "一年内", "更久"]
        let colors = CareerStoryTheme.ChaseLag.tierColors
        let raw = context.stats.rhythm?.lagTiers ?? []
        let total = max(1, raw.reduce(0, +))

        var acc = 0.0
        return (0..<5).map { idx in
            let count = idx < raw.count ? raw[idx] : 0
            let pct = percentOf(count: count, total: total)
            let wRatio = Double(count) / Double(total)
            let start = acc
            acc += wRatio
            return TierSegment(
                id: idx,
                label: labels[idx],
                percent: pct,
                startRatio: start,
                widthRatio: wRatio,
                color: colors[idx],
                labelAbove: idx % 2 == 1
            )
        }
    }

    private struct SpanLane {
        let startRatio: Double
        let widthRatio: Double
    }

    private var normalizedSpanLanes: [SpanLane] {
        let spans = Array((context.stats.rhythm?.spans ?? []).prefix(10))
        guard spans.count >= 3,
              let minStart = spans.map(\.start).min(),
              let maxEnd = spans.map(\.end).max() else {
            return []
        }
        let totalDays = max(1, minStart.daysUntil(maxEnd) + 1)
        return spans.map { span in
            let start = Double(max(0, minStart.daysUntil(span.start))) / Double(totalDays)
            let width = max(0.06, Double(span.length) / Double(totalDays))
            return SpanLane(startRatio: min(start, 1.0 - width), widthRatio: min(width, 1.0))
        }
    }
}

#if DEBUG
#Preview("06 追得多紧 全部") {
    ChaseLagChapter(context: CareerStoryFixtures.makeContext(domain: .all, phase: .settled))
}
#endif
