import ChogumiModel
import ChogumiUI
import SwiftUI

/// 03 投入时长 — Brushed Reel（拉丝铝面板 + 黑色机械计数器读数带 + 减速开放磁带轮 + 刻印 9 格 LED 电平表）。
struct WatchTimeChapter: View {
    let context: CareerStoryChapterContext

    private struct MeterSpec: Identifiable {
        let id: String
        let value: Int
        let label: String
        let level: Int
    }

    var body: some View {
        GeometryReader { proxy in
            let scale = CareerStoryScale(size: proxy.size)
            let elapsed = context.effectiveElapsed
            let totalMinutes = context.stats.watchTime.minutes
            let hours = totalMinutes / 60
            let mins = totalMinutes % 60
            let days = max(1, hours / 24)
            let meters = activeMeters

            ZStack(alignment: .top) {
                // 拉丝铝渐变底板 + 1pt 横向拉丝纹
                LinearGradient(
                    stops: [
                        .init(color: CareerStoryTheme.WatchTime.panelTop, location: 0.0),
                        .init(color: CareerStoryTheme.WatchTime.panelMid, location: 0.5),
                        .init(color: CareerStoryTheme.WatchTime.panelBottom, location: 1.0),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )

                Canvas { ctx, size in
                    var y: CGFloat = 0
                    while y < size.height {
                        ctx.fill(
                            Path(CGRect(x: 0, y: y, width: size.width, height: 1)),
                            with: .color(CareerStoryTheme.WatchTime.whiteHighlight.opacity(0.35))
                        )
                        ctx.fill(
                            Path(CGRect(x: 0, y: y + 1, width: size.width, height: 1)),
                            with: .color(CareerStoryTheme.WatchTime.brushedShadow)
                        )
                        y += 3
                    }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)

                // 顶部黑色读数带（按屏高比例适配小屏，402×874 下为 330pt）
                topReadingStrip(hours: hours, mins: mins, days: days, scale: scale, elapsed: elapsed)
                    .frame(height: scale.h(330), alignment: .top)

                // 中央开放式磁带轮（按 uniform 缩放，402×874 下为 250pt）
                openTapeReel(elapsed: elapsed, diameter: scale.uniform * 250)
                    .position(x: proxy.size.width / 2, y: scale.y(372 + 125))
                    .accessibilityHidden(true)

                // 底部三组（或单一域一组）刻印电平表
                VStack(spacing: 12) {
                    HStack(spacing: 10) {
                        ForEach(Array(meters.enumerated()), id: \.element.id) { groupIdx, meter in
                            meterView(meter: meter, groupIndex: groupIdx, elapsed: elapsed)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .padding(.horizontal, 26)

                    if context.domain == .all {
                        Text("书籍与游戏不计入时长")
                            .font(CareerStoryTheme.Fonts.watchTimeMeterLabel)
                            .tracking(1.0)
                            .foregroundStyle(CareerStoryTheme.WatchTime.note)
                            .shadow(color: CareerStoryTheme.WatchTime.whiteHighlight, radius: 0, x: 0, y: 1)
                    }
                }
                .padding(.bottom, 28)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
        .ignoresSafeArea()
    }

    private func topReadingStrip(hours: Int, mins: Int, days: Int, scale: CareerStoryScale, elapsed: Double) -> some View {
        let recBlinkOn = !context.shouldAnimateLoops || Int(elapsed / 0.6) % 2 == 0
        let stripTitle = context.domain == .all ? "投入时长" : "投入时长  \(context.domainCopy.name)"
        let hourDigits = Array(String(hours))
        let minDigits = Array(String(format: "%02d", mins))
        let totalMinutes = context.stats.watchTime.minutes

        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(stripTitle)
                    .font(CareerStoryTheme.Fonts.watchTimeStripLabel)
                    .tracking(1.6)
                    .foregroundStyle(CareerStoryTheme.WatchTime.readingDim)

                Spacer()

                HStack(spacing: 6) {
                    Circle()
                        .fill(CareerStoryTheme.WatchTime.recRed)
                        .frame(width: 8, height: 8)
                        .opacity(recBlinkOn ? 1.0 : 0.15)
                    Text("累计中")
                        .font(CareerStoryTheme.Fonts.watchTimeStripLabel)
                        .tracking(1.6)
                        .foregroundStyle(CareerStoryTheme.WatchTime.recRed)
                }
            }

            HStack(alignment: .top, spacing: 2) {
                Text("约")
                    .font(CareerStoryTheme.Fonts.watchTimeEq)
                    .foregroundStyle(CareerStoryTheme.WatchTime.readingDim)
                    .padding(.top, 14)
                    .padding(.trailing, 4)

                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        ForEach(Array(hourDigits.enumerated()), id: \.offset) { idx, ch in
                            odometerDigit(
                                targetDigit: ch.wholeNumberValue ?? 0,
                                rounds: 2 + (hourDigits.count - idx),
                                delay: Double(idx) * 0.12,
                                elapsed: elapsed
                            )
                        }
                    }

                    Text("小时")
                        .font(CareerStoryTheme.Fonts.watchTimeStripLabel)
                        .tracking(1.6)
                        .foregroundStyle(CareerStoryTheme.WatchTime.readingDim)
                        .padding(.leading, 2)
                }

                Text(":")
                    .font(CareerStoryTheme.Fonts.watchTimeOdometer)
                    .foregroundStyle(CareerStoryTheme.WatchTime.reading.opacity(0.5))
                    .frame(height: 76)
                    .offset(y: -4)
                    .padding(.horizontal, 2)

                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        ForEach(Array(minDigits.enumerated()), id: \.offset) { idx, ch in
                            odometerDigit(
                                targetDigit: ch.wholeNumberValue ?? 0,
                                rounds: 3 + (minDigits.count - idx),
                                delay: Double(hourDigits.count + idx) * 0.12,
                                elapsed: elapsed
                            )
                        }
                    }

                    Text("分钟")
                        .font(CareerStoryTheme.Fonts.watchTimeStripLabel)
                        .tracking(1.6)
                        .foregroundStyle(CareerStoryTheme.WatchTime.readingDim)
                        .padding(.leading, 2)
                }
            }
            .minimumScaleFactor(0.75)
            .padding(.top, scale.h(12))

            Group {
                if totalMinutes <= 0 {
                    Text("暂无可估算的观看时长，按每集 24 分钟估算")
                } else if hours >= 24 {
                    Text("约等于不眠不休 \(Text(CareerStoryPresentation.formatCount(days)).font(CareerStoryTheme.Fonts.watchTimeEqBold).foregroundStyle(CareerStoryTheme.WatchTime.reading)) 天，按每集 24 分钟估算")
                } else {
                    Text("按每集 24 分钟估算，累计投入 \(Text(String(hours)).font(CareerStoryTheme.Fonts.watchTimeEqBold).foregroundStyle(CareerStoryTheme.WatchTime.reading)) 小时")
                }
            }
            .font(CareerStoryTheme.Fonts.watchTimeEq)
            .foregroundStyle(CareerStoryTheme.WatchTime.eqCopy)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .padding(.top, scale.h(14))
        }
        .padding(.top, scale.h(120))
        .padding(.horizontal, 26)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(CareerStoryTheme.WatchTime.strip)
    }

    private func odometerDigit(targetDigit: Int, rounds: Int, delay: Double, elapsed: Double) -> some View {
        let cellHeight: CGFloat = 76
        let totalSteps = rounds * 10 + targetDigit
        let p = context.isSettledOrReduced
            ? 1.0
            : StoryMotionMath.eased(elapsed: elapsed, delay: delay, duration: 1.9, curve: .odometer)
        let currentIndex = Double(totalSteps) * p
        let floorDigit = Int(floor(currentIndex)) % 10
        let nextDigit = (floorDigit + 1) % 10
        let fraction = currentIndex - floor(currentIndex)

        return ZStack {
            Text(String(floorDigit))
                .font(CareerStoryTheme.Fonts.watchTimeOdometer)
                .tracking(-2)
                .foregroundStyle(CareerStoryTheme.WatchTime.reading)
                .frame(height: cellHeight)
                .offset(y: -cellHeight * CGFloat(fraction))

            if fraction > 0.001 {
                Text(String(nextDigit))
                    .font(CareerStoryTheme.Fonts.watchTimeOdometer)
                    .tracking(-2)
                    .foregroundStyle(CareerStoryTheme.WatchTime.reading)
                    .frame(height: cellHeight)
                    .offset(y: cellHeight * CGFloat(1.0 - fraction))
            }
        }
        .frame(height: cellHeight)
        .clipped()
    }

    private func openTapeReel(elapsed: Double, diameter: CGFloat) -> some View {
        // 进场前 2.4s 转速周期从 0.35s 减速到 6.0s，之后以 6.0s/圈 怠速恒转
        let angleDegrees: Double = {
            guard context.shouldAnimateLoops else { return 0 }
            let decelDuration = 2.4
            let fastRate = 360.0 / 0.35
            let slowRate = 360.0 / 6.0
            if elapsed <= decelDuration {
                let t = elapsed / decelDuration
                // 对速率线性/二次过渡求积分，角速度平滑递减无跳变
                return elapsed * (fastRate - (fastRate - slowRate) * (t * t / 3.0))
            }
            let decelAngle = decelDuration * (fastRate - (fastRate - slowRate) / 3.0)
            return decelAngle + (elapsed - decelDuration) * slowRate
        }()

        return ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        stops: [
                            .init(color: CareerStoryTheme.WatchTime.reelHighlight, location: 0.0),
                            .init(color: CareerStoryTheme.WatchTime.reelHighlight, location: 0.18),
                            .init(color: CareerStoryTheme.WatchTime.reelRim, location: 0.19),
                            .init(color: CareerStoryTheme.WatchTime.reelRim, location: 0.21),
                            .init(color: CareerStoryTheme.WatchTime.reelMid, location: 0.22),
                            .init(color: CareerStoryTheme.WatchTime.reelMid, location: 0.70),
                            .init(color: CareerStoryTheme.WatchTime.reelOuter, location: 0.71),
                            .init(color: CareerStoryTheme.WatchTime.reelOuter, location: 1.0),
                        ],
                        center: .center,
                        startRadius: 0,
                        endRadius: diameter * 0.707
                    )
                )
                .overlay {
                    Circle().strokeBorder(CareerStoryTheme.WatchTime.whiteHighlight.opacity(0.85), lineWidth: 1.5)
                }
                .shadow(color: CareerStoryTheme.WatchTime.strip.opacity(0.14), radius: 15, x: 0, y: 18)
                .shadow(color: CareerStoryTheme.WatchTime.strip.opacity(0.20), radius: 2, x: 0, y: 2)

            Canvas { ctx, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let scaleFactor = size.width / 250.0

                for deg in [0.0, 120.0, 240.0] {
                    var sub = ctx
                    sub.translateBy(x: center.x, y: center.y)
                    sub.rotate(by: .degrees(deg))
                    var wedge = Path()
                    wedge.move(to: .zero)
                    wedge.addLine(to: CGPoint(x: -27 * scaleFactor, y: -85 * scaleFactor))
                    wedge.addArc(
                        center: .zero,
                        radius: 88 * scaleFactor,
                        startAngle: .degrees(-107.6),
                        endAngle: .degrees(-72.4),
                        clockwise: false
                    )
                    wedge.closeSubpath()
                    sub.fill(wedge, with: .color(CareerStoryTheme.WatchTime.strip.opacity(0.92)))
                }

                let hubR = 17 * scaleFactor
                let hubRect = CGRect(x: center.x - hubR, y: center.y - hubR, width: hubR * 2, height: hubR * 2)
                ctx.fill(Path(ellipseIn: hubRect), with: .color(CareerStoryTheme.WatchTime.panelMid))
                ctx.stroke(Path(ellipseIn: hubRect), with: .color(CareerStoryTheme.WatchTime.reelHubStroke), lineWidth: 1.5)

                let pinR = 5 * scaleFactor
                let pinRect = CGRect(x: center.x - pinR, y: center.y - pinR, width: pinR * 2, height: pinR * 2)
                ctx.fill(Path(ellipseIn: pinRect), with: .color(CareerStoryTheme.WatchTime.reelHubStroke))
            }
            .rotationEffect(.degrees(angleDegrees))
        }
        .frame(width: diameter, height: diameter)
    }

    private func meterView(meter: MeterSpec, groupIndex: Int, elapsed: Double) -> some View {
        VStack(spacing: 8) {
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(0..<9, id: \.self) { k in
                    let threshold = 0.7 + Double(k) * 0.11 + Double(groupIndex) * 0.08
                    let isLit = k < meter.level && (context.isSettledOrReduced || elapsed >= threshold)
                    let isHot = isLit && k == meter.level - 1 && meter.level >= 8
                    let heightRatio = CGFloat(30 + k * 8) / 100.0

                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(
                            isHot
                                ? CareerStoryTheme.WatchTime.recRed
                                : (isLit ? CareerStoryTheme.WatchTime.panelInk : CareerStoryTheme.WatchTime.ledOff.opacity(0.18))
                        )
                        .frame(width: 6, height: 46 * heightRatio)
                }
            }
            .frame(height: 46, alignment: .bottom)

            Text(CareerStoryPresentation.formatCount(meter.value))
                .font(CareerStoryTheme.Fonts.watchTimeMeterValue)
                .tracking(-0.5)
                .foregroundStyle(CareerStoryTheme.WatchTime.panelInk)

            Text(meter.label)
                .font(CareerStoryTheme.Fonts.watchTimeMeterLabel)
                .tracking(1.6)
                .foregroundStyle(CareerStoryTheme.WatchTime.engraved)
                .shadow(color: CareerStoryTheme.WatchTime.whiteHighlight, radius: 0, x: 0, y: 1)
        }
    }

    private var activeMeters: [MeterSpec] {
        let stats = context.stats
        var list: [MeterSpec] = []
        if stats.episodeProgress > 0 {
            let lv = min(9, max(2, Int((log10(Double(max(10, stats.episodeProgress))) * 2.4).rounded())))
            list.append(MeterSpec(id: "ep", value: stats.episodeProgress, label: "集", level: lv))
        }
        if context.domain == .all {
            if stats.volumeProgress > 0 {
                let lv = min(9, max(2, Int((log10(Double(max(10, stats.volumeProgress))) * 1.8).rounded())))
                list.append(MeterSpec(id: "vol", value: stats.volumeProgress, label: "卷", level: lv))
            }
            if stats.chapterProgress > 0 {
                let lv = min(9, max(2, Int((log10(Double(max(10, stats.chapterProgress))) * 2.1).rounded())))
                list.append(MeterSpec(id: "ch", value: stats.chapterProgress, label: "话", level: lv))
            }
        }
        return list
    }
}

#if DEBUG
#Preview("03 投入时长 全部") {
    WatchTimeChapter(context: CareerStoryFixtures.makeContext(domain: .all, phase: .settled))
}

#Preview("03 投入时长 动画") {
    WatchTimeChapter(context: CareerStoryFixtures.makeContext(domain: .anime, phase: .settled))
}
#endif
