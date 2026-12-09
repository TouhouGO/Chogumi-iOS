import ChogumiModel
import ChogumiUI
import SwiftUI

/// 04 年轮 — Lunar Ledger（仅本人：纯黑舞台 + 月相亮面比例 + 年份切换箭头 + Canvas 53×7 点阵 + 等宽虚线账本）。
struct YearRingChapter: View {
    let context: CareerStoryChapterContext

    private var availableRings: [YearRing] {
        (context.stats.rhythm?.rings ?? []).filter { $0.activeDays > 0 }
    }

    private var activeRingIndex: Int {
        let rings = availableRings
        guard !rings.isEmpty else { return 0 }
        if let targetYear = context.selectedRingYear,
           let idx = rings.firstIndex(where: { $0.year == targetYear }) {
            return idx
        }
        return rings.count - 1
    }

    private var activeRing: YearRing? {
        let rings = availableRings
        guard rings.indices.contains(activeRingIndex) else { return nil }
        return rings[activeRingIndex]
    }

    var body: some View {
        GeometryReader { proxy in
            let scale = CareerStoryScale(size: proxy.size)
            let elapsed = context.effectiveElapsed

            ZStack(alignment: .topLeading) {
                CareerStoryTheme.YearRing.stage

                if let ring = activeRing {
                    let daysInYear = totalElapsedDays(for: ring)
                    let activeRatio = min(1.0, max(0.08, Double(ring.activeDays) / Double(max(1, daysInYear))))

                    // 右上 260pt 月球（向右出血 60pt，top: 96）
                    lunarOrb(
                        activeRatio: activeRatio,
                        diameter: scale.w(260),
                        elapsed: elapsed
                    )
                    .position(
                        x: proxy.size.width - scale.w(260) / 2 + scale.w(60),
                        y: scale.y(96) + scale.w(260) / 2
                    )
                    .accessibilityHidden(true)

                    // 左上三行粗白标题（top: 130, left: 24）
                    titleStack(ring: ring, elapsed: elapsed)
                        .padding(.leading, 24)
                        .padding(.top, 130)

                    // 中段 53 × 7 点阵年轮（Canvas 单次绘制，top: 388）
                    dotMatrixCanvas(ring: ring, elapsed: elapsed)
                        .frame(height: 52)
                        .padding(.horizontal, 24)
                        .padding(.top, scale.y(388))
                        .accessibilityHidden(true)

                    // 月份标注（top: 446）
                    HStack {
                        ForEach(["1月", "3月", "5月", "7月", "9月", "11月"], id: \.self) { m in
                            Text(m)
                                .font(CareerStoryTheme.Fonts.ringMonth)
                                .tracking(1.0)
                                .foregroundStyle(CareerStoryTheme.YearRing.muted)
                            if m != "11月" {
                                Spacer(minLength: 0)
                            }
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, scale.y(446))
                    .accessibilityHidden(true)

                    // 下方等宽虚线账本（top: 490）
                    ledgerView(ring: ring, daysInYear: daysInYear, elapsed: elapsed)
                        .padding(.horizontal, 24)
                        .padding(.top, scale.y(490))
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
        .ignoresSafeArea()
    }

    private func lunarOrb(activeRatio: Double, diameter: CGFloat, elapsed: Double) -> some View {
        let fadeIn = StoryMotionMath.linearProgress(elapsed: elapsed, delay: 0, duration: 1.6)
        let phaseMove = StoryMotionMath.eased(elapsed: elapsed, delay: 0.3, duration: 2.2, curve: .moonPhase)
        let targetShift = diameter * CGFloat(0.18 + 0.72 * activeRatio)
        let currentShift = context.isSettledOrReduced ? targetShift : targetShift * CGFloat(phaseMove)

        return ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        stops: [
                            .init(color: CareerStoryTheme.YearRing.moonLight, location: 0.0),
                            .init(color: CareerStoryTheme.YearRing.moonMid, location: 0.38),
                            .init(color: CareerStoryTheme.YearRing.moonDark, location: 0.70),
                            .init(color: CareerStoryTheme.YearRing.moonEdge, location: 1.0),
                        ],
                        center: UnitPoint(x: 0.38, y: 0.34),
                        startRadius: 0,
                        endRadius: diameter * 0.7
                    )
                )
                .shadow(color: CareerStoryTheme.YearRing.moonMid.opacity(0.18), radius: 40)

            Circle()
                .fill(CareerStoryTheme.YearRing.stage.opacity(0.96))
                .blur(radius: 6)
                .offset(x: currentShift)
                .clipShape(Circle())
        }
        .frame(width: diameter, height: diameter)
        .opacity(context.isSettledOrReduced ? 1.0 : fadeIn)
    }

    private func titleStack(ring: YearRing, elapsed: Double) -> some View {
        let rings = availableRings
        let canGoPrev = activeRingIndex > 0
        let canGoNext = activeRingIndex < rings.count - 1

        return VStack(alignment: .leading, spacing: 2) {
            StoryRevealLine(elapsed: elapsed, delay: 0.0, duration: 0.9) {
                HStack(spacing: 0) {
                    if rings.count > 1 {
                        Button {
                            if canGoPrev {
                                context.onStepRingYear(-1)
                            }
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(CareerStoryTheme.Fonts.ringChevron)
                                .foregroundStyle(
                                    canGoPrev
                                        ? CareerStoryTheme.YearRing.ink.opacity(0.75)
                                        : CareerStoryTheme.YearRing.muted.opacity(0.35)
                                )
                                .frame(width: 32, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("上一年")
                        .accessibilityHint(canGoPrev ? "" : "已是最早年份")
                    }

                    Text(String(ring.year))
                        .font(CareerStoryTheme.Fonts.ringStack)
                        .tracking(-1)
                        .foregroundStyle(CareerStoryTheme.YearRing.ink)

                    if rings.count > 1 {
                        Button {
                            if canGoNext {
                                context.onStepRingYear(1)
                            }
                        } label: {
                            Image(systemName: "chevron.right")
                                .font(CareerStoryTheme.Fonts.ringChevron)
                                .foregroundStyle(
                                    canGoNext
                                        ? CareerStoryTheme.YearRing.ink.opacity(0.75)
                                        : CareerStoryTheme.YearRing.muted.opacity(0.35)
                                )
                                .frame(width: 32, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("下一年")
                        .accessibilityHint(canGoNext ? "" : "已是最近年份")
                    }
                }
                .offset(x: rings.count > 1 ? -8 : 0)
            }

            StoryRevealLine(elapsed: elapsed, delay: 0.1, duration: 0.9) {
                Text("\(String(ring.activeDays)) 天")
                    .font(CareerStoryTheme.Fonts.ringStack)
                    .tracking(-1)
                    .foregroundStyle(CareerStoryTheme.YearRing.ink)
            }

            StoryRevealLine(elapsed: elapsed, delay: 0.2, duration: 0.9) {
                Text("在看番")
                    .font(CareerStoryTheme.Fonts.ringStack)
                    .tracking(-1)
                    .foregroundStyle(CareerStoryTheme.YearRing.secondary)
            }
        }
    }

    private func dotMatrixCanvas(ring: YearRing, elapsed: Double) -> some View {
        let jan1 = makeJan1(year: ring.year)
        let columns = 53
        let rows = 7
        let levels = CareerStoryTheme.YearRing.levels
        let pulsePhase = context.shouldAnimateLoops && elapsed >= 1.8
            ? 0.5 - 0.5 * cos((elapsed - 1.8) / 1.8 * .pi * 2.0)
            : 0.0

        return Canvas { ctx, size in
            let gapX = max(1.2, (size.width - CGFloat(columns) * 5.0) / CGFloat(max(1, columns - 1)))
            let dotSize = min(5.0, (size.width - gapX * CGFloat(columns - 1)) / CGFloat(columns))
            let stepX = dotSize + gapX
            let stepY = dotSize + 1.6

            var peakCenter: CGPoint?

            for col in 0..<columns {
                let colDelay = 0.5 + Double(col) * 0.016
                let colProgress = context.isSettledOrReduced
                    ? 1.0
                    : StoryMotionMath.linearProgress(elapsed: elapsed, delay: colDelay, duration: 0.35)
                guard colProgress > 0.001 else { continue }

                for row in 0..<rows {
                    let dayOffset = col * 7 + row
                    let day = jan1.addingDays(dayOffset)
                    guard day.year == ring.year else { continue }

                    let episodes = ring.days[day]?.episodes ?? 0
                    let lv = min(levels.count - 1, max(0, ringLevelOf(episodes: episodes)))
                    let cx = CGFloat(col) * stepX + dotSize / 2
                    let cy = CGFloat(row) * stepY + dotSize / 2
                    let r = (dotSize / 2) * CGFloat(colProgress)
                    let rect = CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)
                    ctx.fill(Path(ellipseIn: rect), with: .color(levels[lv].opacity(colProgress)))

                    if day == ring.busiestDay {
                        peakCenter = CGPoint(x: cx, y: cy)
                    }
                }
            }

            if let peak = peakCenter {
                let outerRadius = dotSize / 2 + 3.2 + CGFloat(pulsePhase) * 2.8
                let blackRingR = dotSize / 2 + 2.0
                let blackRect = CGRect(x: peak.x - blackRingR, y: peak.y - blackRingR, width: blackRingR * 2, height: blackRingR * 2)
                ctx.stroke(Path(ellipseIn: blackRect), with: .color(CareerStoryTheme.YearRing.stage), lineWidth: 2.0)

                let whiteRect = CGRect(x: peak.x - outerRadius, y: peak.y - outerRadius, width: outerRadius * 2, height: outerRadius * 2)
                let ringOpacity = 1.0 - 0.65 * pulsePhase
                ctx.stroke(Path(ellipseIn: whiteRect), with: .color(CareerStoryTheme.YearRing.ink.opacity(ringOpacity)), lineWidth: 1.4)
            }
        }
    }

    private func ledgerView(ring: YearRing, daysInYear: Int, elapsed: Double) -> some View {
        let busyDay = ring.busiestDay
        let busyInfo = ring.days[busyDay]
        let busyCount = busyInfo?.episodes ?? 0
        let busyTitle = busyInfo?.titles.first ?? "—"
        let busyDateText = "\(String(busyDay.month)) 月 \(String(busyDay.day)) 日  \(String(busyCount)) 集"

        return VStack(spacing: 0) {
            HStack {
                Text("活跃天数")
                Spacer()
                Text("\(String(ring.activeDays)) / \(String(daysInYear))")
            }
            .font(CareerStoryTheme.Fonts.ringLedgerPill)
            .tracking(1.2)
            .foregroundStyle(CareerStoryTheme.YearRing.stage)
            .padding(.horizontal, 14)
            .frame(height: 28)
            .background(Capsule().fill(CareerStoryTheme.YearRing.ink))
            .padding(.bottom, 10)
            .storyFadeUp(elapsed: elapsed, delay: 1.3, duration: 0.6)

            ledgerRow(label: "年度集数", value: "\(CareerStoryPresentation.formatCount(ring.episodes)) 集")
                .storyFadeUp(elapsed: elapsed, delay: 1.4, duration: 0.6)

            ledgerRow(label: "最长连续", value: "\(String(ring.longestStreak)) 天")
                .storyFadeUp(elapsed: elapsed, delay: 1.5, duration: 0.6)

            ledgerRow(label: "最忙的一天", value: busyDateText)
                .storyFadeUp(elapsed: elapsed, delay: 1.6, duration: 0.6)

            ledgerRow(label: "那天在看", value: busyTitle)
                .storyFadeUp(elapsed: elapsed, delay: 1.7, duration: 0.6)
        }
    }

    private func ledgerRow(label: String, value: String) -> some View {
        HStack {
            Text(label)
                .foregroundStyle(CareerStoryTheme.YearRing.secondary)
            Spacer(minLength: 12)
            Text(value)
                .foregroundStyle(CareerStoryTheme.YearRing.ledgerValue)
                .lineLimit(1)
        }
        .font(CareerStoryTheme.Fonts.ringLedger)
        .tracking(1.2)
        .frame(height: 40)
        .overlay(alignment: .bottom) {
            DashedHorizontalRule()
                .stroke(
                    CareerStoryTheme.YearRing.dashedRule,
                    style: StrokeStyle(lineWidth: 1, dash: [3, 3])
                )
                .frame(height: 1)
        }
    }

    private func makeJan1(year: Int) -> BangumiSite.CalendarDay {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = BangumiSite.displayTimeZone
        let date = calendar.date(from: DateComponents(year: year, month: 1, day: 1)) ?? Date()
        let weekday = calendar.component(.weekday, from: date)
        let iso = weekday == 1 ? 7 : weekday - 1
        return BangumiSite.CalendarDay(year: year, month: 1, day: 1, isoWeekday: iso)
    }

    private func totalElapsedDays(for ring: YearRing) -> Int {
        let today = BangumiSite.businessDate(atMillis: Int64(Date().timeIntervalSince1970 * 1000))
        if ring.year == today.year {
            let jan1 = makeJan1(year: ring.year)
            return max(ring.activeDays, jan1.daysUntil(today) + 1)
        }
        let isLeap = (ring.year % 4 == 0 && ring.year % 100 != 0) || (ring.year % 400 == 0)
        return isLeap ? 366 : 365
    }
}

private nonisolated struct DashedHorizontalRule: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return path
    }
}

#if DEBUG
#Preview("04 年轮 全部") {
    YearRingChapter(context: CareerStoryFixtures.makeContext(domain: .all, phase: .settled))
}
#endif
