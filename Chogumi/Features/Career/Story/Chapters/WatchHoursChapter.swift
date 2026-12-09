import ChogumiModel
import ChogumiUI
import SwiftUI

/// 05 几点看 — Ultraviolet Crest（仅本人：黄昏→紫夜天色溶解 + 升月/日 + 点灯城市剪影 + 24h 柱图 + 星期亮点）。
struct WatchHoursChapter: View {
    let context: CareerStoryChapterContext

    private var nightShare: Int {
        context.stats.rhythm?.nightShare ?? 0
    }

    private var isDaytimeMode: Bool {
        nightShare < 20
    }

    var body: some View {
        GeometryReader { proxy in
            let scale = CareerStoryScale(size: proxy.size)
            let elapsed = context.effectiveElapsed
            let hours = normalizedHours
            let peakHour = hours.enumerated().max(by: { $0.element < $1.element })?.offset ?? 23
            let weekdays = normalizedWeekdays
            let peakWeekday = weekdays.enumerated().max(by: { $0.element < $1.element })?.offset ?? 5

            let duskOpacity = context.isSettledOrReduced
                ? 0.0
                : 1.0 - StoryMotionMath.eased(elapsed: elapsed, delay: 0.2, duration: 2.6, curve: .easeInOut)
            let orbRise = StoryMotionMath.eased(elapsed: elapsed, delay: 0.3, duration: 2.6, curve: .easeOutSmooth)
            let orbOpacity = context.isSettledOrReduced
                ? 1.0
                : min(1.0, StoryMotionMath.linearProgress(elapsed: elapsed, delay: 0.3, duration: 0.8))

            ZStack(alignment: .topLeading) {
                // 目标天幕（夜 / 白天）
                targetSkyGradient
                // 黄昏 / 晨曦溶解层
                transitionSkyGradient
                    .opacity(duskOpacity)

                // 月亮或太阳（right: 52, top: 330, 62pt，从下方 160pt 升起）
                celestialOrb(size: scale.w(62))
                    .opacity(orbOpacity)
                    .position(
                        x: proxy.size.width - scale.w(52) - scale.w(31),
                        y: scale.y(330) + scale.w(31) + (context.isSettledOrReduced ? 0 : 160 * CGFloat(1.0 - orbRise))
                    )
                    .accessibilityHidden(true)

                // 城市剪影与随机点亮暖黄窗灯（top: 480, height: 140）
                citySilhouetteCanvas(elapsed: elapsed)
                    .frame(width: proxy.size.width, height: scale.h(140))
                    .offset(y: scale.y(480))
                    .accessibilityHidden(true)

                // 底部暗地（top: 618 到底）
                CareerStoryTheme.WatchHours.ground
                    .offset(y: scale.y(618))
                    .accessibilityHidden(true)

                // 顶部压缩大数字与胶囊（top: 124, left: 24）
                headerBlock(peakHour: peakHour, elapsed: elapsed)
                    .padding(.horizontal, 24)
                    .padding(.top, 124)

                // 24 小时柱状图（top: 636, height: 110）
                hoursChart(hours: hours, peakHour: peakHour, elapsed: elapsed)
                    .frame(height: scale.h(110))
                    .padding(.horizontal, 24)
                    .padding(.top, scale.y(636))

                // 小时刻度（top: 752）
                HStack {
                    ForEach(["0", "6", "12", "18", "23"], id: \.self) { label in
                        Text(label)
                            .font(CareerStoryTheme.Fonts.hoursAxis)
                            .foregroundStyle(CareerStoryTheme.WatchHours.ink.opacity(0.45))
                        if label != "23" {
                            Spacer(minLength: 0)
                        }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, scale.y(752))

                // 星期一行（bottom: 42）
                HStack {
                    ForEach(0..<7, id: \.self) { idx in
                        Text(EpisodeDisplayText.weekdayLabel(idx + 1))
                            .font(CareerStoryTheme.Fonts.hoursWeekday)
                            .foregroundStyle(
                                idx == peakWeekday
                                    ? CareerStoryTheme.WatchHours.lime
                                    : CareerStoryTheme.WatchHours.ink.opacity(0.58)
                            )
                        if idx < 6 {
                            Spacer(minLength: 0)
                        }
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 42)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
        .ignoresSafeArea()
    }

    private var targetSkyGradient: LinearGradient {
        if isDaytimeMode {
            return LinearGradient(
                stops: [
                    .init(color: CareerStoryTheme.WatchHours.dayTop, location: 0.0),
                    .init(color: CareerStoryTheme.WatchHours.dayMid, location: 0.42),
                    .init(color: CareerStoryTheme.WatchHours.dayHorizon, location: 0.70),
                    .init(color: CareerStoryTheme.WatchHours.ground, location: 0.71),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        return LinearGradient(
            stops: [
                .init(color: CareerStoryTheme.WatchHours.skyZenith, location: 0.0),
                .init(color: CareerStoryTheme.WatchHours.skyIndigo, location: 0.32),
                .init(color: CareerStoryTheme.WatchHours.skyMid, location: 0.52),
                .init(color: CareerStoryTheme.WatchHours.horizonMagenta, location: 0.70),
                .init(color: CareerStoryTheme.WatchHours.ground, location: 0.71),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    private var transitionSkyGradient: LinearGradient {
        if isDaytimeMode {
            return LinearGradient(
                stops: [
                    .init(color: CareerStoryTheme.WatchHours.dawnTop, location: 0.0),
                    .init(color: CareerStoryTheme.WatchHours.dawnHorizon, location: 0.70),
                    .init(color: CareerStoryTheme.WatchHours.ground, location: 0.71),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        return LinearGradient(
            stops: [
                .init(color: CareerStoryTheme.WatchHours.duskTop, location: 0.0),
                .init(color: CareerStoryTheme.WatchHours.duskMid, location: 0.35),
                .init(color: CareerStoryTheme.WatchHours.duskWarm, location: 0.62),
                .init(color: CareerStoryTheme.WatchHours.duskGlow, location: 0.70),
                .init(color: CareerStoryTheme.WatchHours.ground, location: 0.71),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    private func celestialOrb(size: CGFloat) -> some View {
        let core = isDaytimeMode ? CareerStoryTheme.WatchHours.sunCore : CareerStoryTheme.WatchHours.moonCore
        let haloA = isDaytimeMode ? CareerStoryTheme.WatchHours.duskGlow.opacity(0.55) : CareerStoryTheme.WatchHours.horizonMagenta.opacity(0.45)
        let haloB = isDaytimeMode ? CareerStoryTheme.WatchHours.dayHorizon.opacity(0.40) : CareerStoryTheme.WatchHours.violet.opacity(0.35)
        return Circle()
            .fill(core)
            .frame(width: size, height: size)
            .shadow(color: haloA, radius: 24)
            .shadow(color: haloB, radius: 56)
    }

    private func headerBlock(peakHour: Int, elapsed: Double) -> some View {
        let displayPercent = Int(
            StoryMotionMath.countOutValue(
                target: Double(isDaytimeMode ? max(0, 100 - nightShare) : nightShare),
                elapsed: elapsed,
                delay: 0.3,
                duration: 1.3
            ).rounded()
        )
        let titleColor = isDaytimeMode ? CareerStoryTheme.WatchHours.chromeDay : CareerStoryTheme.WatchHours.ink
        let bodyLines = isDaytimeMode ? "的集数，大多在\n白天看的" : "的集数，是在\n晚上十点以后看的"
        let chipSymbol = isDaytimeMode ? "sun.max.fill" : "moon.fill"
        let chipText = isDaytimeMode ? "白昼档 高峰 \(String(peakHour)) 点" : "深夜档 高峰 \(String(peakHour)) 点"

        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 2) {
                Text(String(displayPercent))
                    .font(CareerStoryTheme.Fonts.hoursBig)
                    .tracking(-2)
                    .foregroundStyle(titleColor)
                    .contentTransition(.numericText(value: Double(displayPercent)))
                Text("%")
                    .font(CareerStoryTheme.Fonts.hoursPercent)
                    .foregroundStyle(titleColor)
                    .padding(.top, 10)
            }
            .storyFadeUp(elapsed: elapsed, delay: 0.0, duration: 0.7)

            Text(bodyLines)
                .font(CareerStoryTheme.Fonts.hoursBody)
                .tracking(0.2)
                .lineSpacing(2)
                .foregroundStyle(titleColor)
                .padding(.top, 2)
                .storyFadeUp(elapsed: elapsed, delay: 0.1, duration: 0.7)

            HStack(spacing: 6) {
                Image(systemName: chipSymbol)
                    .font(CareerStoryTheme.Fonts.hoursChip)
                Text(chipText)
                    .font(CareerStoryTheme.Fonts.hoursChip)
            }
            .foregroundStyle(CareerStoryTheme.WatchHours.chipInk)
            .padding(.horizontal, 13)
            .frame(height: 30)
            .background(Capsule().fill(CareerStoryTheme.WatchHours.lime))
            .padding(.top, 16)
            .storyFadeUp(elapsed: elapsed, delay: 0.2, duration: 0.7)
        }
    }

    private func citySilhouetteCanvas(elapsed: Double) -> some View {
        let buildings: [(CGFloat, CGFloat, CGFloat)] = [
            (0, 60, 40), (44, 30, 52), (100, 80, 30), (134, 45, 60),
            (198, 20, 46), (248, 70, 38), (290, 50, 62), (356, 35, 46),
        ]
        return Canvas { ctx, size in
            let sx = size.width / 402.0
            let sy = size.height / 140.0

            for b in buildings {
                let rect = CGRect(
                    x: b.0 * sx,
                    y: (140 - b.1 - 40) * sy,
                    width: b.2 * sx,
                    height: (b.1 + 40) * sy
                )
                ctx.fill(Path(rect), with: .color(CareerStoryTheme.WatchHours.ground))
            }

            if !isDaytimeMode {
                var seed = 3
                func nextRand() -> Double {
                    seed = (seed * 9301 + 49297) % 233280
                    return Double(seed) / 233280.0
                }
                for b in buildings {
                    var y = 140 - b.1 - 32
                    while y < 132 {
                        var x = b.0 + 5
                        while x < b.0 + b.2 - 4 {
                            if nextRand() < 0.32 {
                                let delay = 1.2 + nextRand() * 1.6
                                let targetOpacity = 0.5 + nextRand() * 0.5
                                let p = context.isSettledOrReduced
                                    ? 1.0
                                    : StoryMotionMath.linearProgress(elapsed: elapsed, delay: delay, duration: 0.2)
                                if p > 0 {
                                    let winRect = CGRect(x: x * sx, y: y * sy, width: 3 * sx, height: 4 * sy)
                                    ctx.fill(
                                        Path(winRect),
                                        with: .color(CareerStoryTheme.WatchHours.windowGlow.opacity(targetOpacity * p))
                                    )
                                }
                            }
                            x += 8
                        }
                        y += 10
                    }
                }
            }
        }
    }

    private func hoursChart(hours: [Int], peakHour: Int, elapsed: Double) -> some View {
        let maxVal = max(1, hours.max() ?? 1)
        return GeometryReader { proxy in
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(0..<24, id: \.self) { hour in
                    let ratio = max(0.04, Double(hours[hour]) / Double(maxVal))
                    let grow = StoryMotionMath.eased(
                        elapsed: elapsed,
                        delay: 0.9 + Double(hour) * 0.04,
                        duration: 0.7,
                        curve: .springBar
                    )
                    let isPeak = hour == peakHour

                    UnevenRoundedRectangle(
                        topLeadingRadius: 3,
                        bottomLeadingRadius: 1,
                        bottomTrailingRadius: 1,
                        topTrailingRadius: 3,
                        style: .continuous
                    )
                    .fill(
                        isPeak
                            ? LinearGradient(colors: [CareerStoryTheme.WatchHours.lime, CareerStoryTheme.WatchHours.lime], startPoint: .top, endPoint: .bottom)
                            : LinearGradient(
                                colors: [CareerStoryTheme.WatchHours.violet, CareerStoryTheme.WatchHours.violet.opacity(0.35)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                    )
                    .frame(height: max(4, proxy.size.height * CGFloat(ratio)))
                    .scaleEffect(x: 1, y: CGFloat(max(0, grow)), anchor: .bottom)
                    .shadow(color: isPeak ? CareerStoryTheme.WatchHours.lime.opacity(0.7) : .clear, radius: 9)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
    }

    private var normalizedHours: [Int] {
        let raw = context.stats.rhythm?.hours ?? []
        if raw.count == 24 { return raw }
        return Array(repeating: 0, count: 24)
    }

    private var normalizedWeekdays: [Int] {
        let raw = context.stats.rhythm?.weekdays ?? []
        if raw.count == 7 { return raw }
        return Array(repeating: 0, count: 7)
    }
}

#if DEBUG
#Preview("05 几点看 深夜") {
    WatchHoursChapter(context: CareerStoryFixtures.makeContext(domain: .all, phase: .settled))
}
#endif
