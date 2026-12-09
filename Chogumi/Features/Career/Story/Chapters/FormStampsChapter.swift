import ChogumiModel
import ChogumiUI
import SwiftUI

/// 09.5 形式 · 风格锚点 Airmail Perf
struct FormStampsChapter: View {
    let context: CareerStoryChapterContext

    private var stats: CollectionStatistics { context.stats }
    private var copy: CareerStoryDomainCopy { context.domainCopy }

    private struct StampSlot {
        let x: CGFloat
        let y: CGFloat
        let width: CGFloat
        let rotation: Double
        let isMain: Bool
    }

    private static let slots: [StampSlot] = [
        StampSlot(x: 22, y: 236, width: 150, rotation: -4.0, isMain: true),
        StampSlot(x: 214, y: 218, width: 118, rotation: 3.0, isMain: false),
        StampSlot(x: 238, y: 420, width: 118, rotation: -2.5, isMain: false),
        StampSlot(x: 40, y: 486, width: 112, rotation: 2.0, isMain: false),
        StampSlot(x: 150, y: 520, width: 96, rotation: -5.0, isMain: false),
    ]

    var body: some View {
        GeometryReader { proxy in
            let scale = CareerStoryScale(size: proxy.size)
            let t = context.effectiveElapsed
            let stamps = Array(
                CareerStoryPlanner.formStamps(for: context.domain, statistics: context.statistics).prefix(5)
            )
            let distinctCount = CareerStoryPlanner.totalDistinctFormsCount(
                for: context.domain,
                statistics: context.statistics
            )

            skyBackground
                .overlay(alignment: .topLeading) {
                    headlineBlock(
                        stamps: stamps,
                        distinctCount: distinctCount,
                        elapsed: t
                    )
                    .padding(.horizontal, 24)
                    .padding(.top, scale.h(118))
                }
                .overlay(alignment: .topLeading) {
                    stampsStage(stamps: stamps, scale: scale, elapsed: t)
                }
                .overlay(alignment: .topLeading) {
                    postmarkView(
                        stampsCount: stamps.count,
                        distinctCount: distinctCount,
                        scale: scale,
                        elapsed: t
                    )
                    .offset(x: scale.x(150), y: scale.y(248))
                }
                .overlay(alignment: .bottomLeading) {
                    airmailCard(elapsed: t)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 34)
                }
                .clipped()
        }
        .ignoresSafeArea()
    }

    private var skyBackground: some View {
        LinearGradient(
            stops: [
                .init(color: CareerStoryTheme.FormStamps.skyTop, location: 0.0),
                .init(color: CareerStoryTheme.FormStamps.skyMid, location: 0.45),
                .init(color: CareerStoryTheme.FormStamps.skyBottom, location: 1.0),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    // MARK: - 顶部圆体标题与朱红波浪线

    private func headlineBlock(
        stamps: [CareerFormStampEntry],
        distinctCount: Int,
        elapsed: Double
    ) -> some View {
        let who = CareerStoryPresentation.subjectPronoun(isSelf: context.isSelf, displayName: context.displayName)
        let topLine = context.domain == .all ? "\(who)收集了" : copy.formLeadTitle
        let accentLine = context.domain == .all
            ? "\(String(distinctCount)) 种形式"
            : (stamps.first?.formName ?? "\(String(distinctCount)) 种形式")

        return VStack(alignment: .leading, spacing: 2) {
            Text(topLine)
                .font(CareerStoryTheme.Fonts.formTitle)
                .tracking(-1)
                .foregroundStyle(CareerStoryTheme.FormStamps.inkBlue)

            HStack(alignment: .center, spacing: 6) {
                Text(accentLine)
                    .font(CareerStoryTheme.Fonts.formTitle)
                    .tracking(-1)
                    .foregroundStyle(CareerStoryTheme.FormStamps.ultramarine)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                VermilionWaveShape()
                    .stroke(
                        CareerStoryTheme.FormStamps.vermilion,
                        style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round)
                    )
                    .frame(width: 70, height: 12)
            }
        }
        .storyFadeUp(elapsed: elapsed, delay: 0.1, duration: 0.7)
    }

    // MARK: - 齿孔邮票层

    private func stampsStage(
        stamps: [CareerFormStampEntry],
        scale: CareerStoryScale,
        elapsed: Double
    ) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(stamps.enumerated()), id: \.element.id) { idx, entry in
                let slot = Self.slots[min(idx, Self.slots.count - 1)]
                let raw = StoryMotionMath.linearProgress(
                    elapsed: elapsed,
                    delay: 0.45 + Double(idx) * 0.14,
                    duration: 0.6
                )
                let p = StoryCubicBezier.springStamp.value(at: raw)
                let currentRotation = StoryMotionMath.lerp(slot.rotation * 3.0, slot.rotation, p)
                let currentScale = StoryMotionMath.lerpCG(1.18, 1.0, p)
                let currentOffsetY = -24 * CGFloat(1.0 - p)

                stampCard(entry: entry, width: scale.w(slot.width), isMain: slot.isMain)
                    .scaleEffect(currentScale)
                    .rotationEffect(.degrees(currentRotation))
                    .offset(x: scale.x(slot.x), y: scale.y(slot.y) + currentOffsetY)
                    .opacity(min(1, raw * 2.5))
                    .zIndex(slot.isMain ? 3 : 1)
            }
        }
    }

    private func stampCard(entry: CareerFormStampEntry, width: CGFloat, isMain: Bool) -> some View {
        let domainName = CareerStoryDomainCopy.of(subjectType: entry.domain).name

        return VStack(alignment: .leading, spacing: 8) {
            CareerStoryCover(
                rawURL: entry.coverSubject?.coverURL,
                aspectRatio: 3.0 / 4.0,
                cornerRadius: 2,
                showsInnerHairline: false,
                preloadedCovers: context.preloadedCovers
            )

            HStack(alignment: .bottom, spacing: 4) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(domainName)
                        .font(CareerStoryTheme.Fonts.formStampDomain)
                        .tracking(1.5)
                        .foregroundStyle(CareerStoryTheme.FormStamps.vermilion)

                    Text(entry.formName)
                        .font(CareerStoryTheme.Fonts.formStampName)
                        .foregroundStyle(CareerStoryTheme.FormStamps.inkBlue)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }

                Spacer(minLength: 2)

                Text(CareerStoryPresentation.formatCount(entry.count))
                    .font(isMain ? CareerStoryTheme.Fonts.formStampCountMain : CareerStoryTheme.Fonts.formStampCountSub)
                    .foregroundStyle(CareerStoryTheme.FormStamps.ultramarine)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .padding(.top, 10)
        .padding(.horizontal, 10)
        .padding(.bottom, 12)
        .frame(width: width)
        .background(CareerStoryTheme.FormStamps.stampPaper)
        .mask {
            PerforatedStampShape(holeRadius: 4.2, pitch: 12)
                .fill(style: FillStyle(eoFill: true))
        }
        .shadow(color: CareerStoryTheme.FormStamps.stampShadow, radius: 12, x: 0, y: 10)
    }

    // MARK: - 群青圆形邮戳

    private func postmarkView(
        stampsCount: Int,
        distinctCount: Int,
        scale: CareerStoryScale,
        elapsed: Double
    ) -> some View {
        let raw = StoryMotionMath.linearProgress(elapsed: elapsed, delay: 1.45, duration: 0.45)
        let p = StoryCubicBezier.stampDrop.value(at: raw)
        let currentScale = StoryMotionMath.lerpCG(1.9, 1.0, p)
        let currentRotation = StoryMotionMath.lerp(-30.0, -14.0, p)
        let opacity = raw * 0.9

        let rangeText = stats.careerSpan?.yearRangeText ?? ""
        let ringText = context.domain == .all
            ? "CHOGUMI \(rangeText) 生涯邮戳"
            : "CHOGUMI \(rangeText) \(copy.name)邮戳"
        let centerLabel: String = if context.domain == .all {
            switch stampsCount {
            case 5: "五域"
            case 4: "四域"
            case 3: "三域"
            case 2: "两域"
            default: "\(String(distinctCount)) 种"
            }
        } else {
            "\(String(distinctCount)) 种"
        }

        return ZStack {
            Circle()
                .stroke(CareerStoryTheme.FormStamps.ultramarine, lineWidth: 2.4)
                .frame(width: 80, height: 80)

            Circle()
                .stroke(CareerStoryTheme.FormStamps.ultramarine, lineWidth: 1.2)
                .frame(width: 62, height: 62)

            StoryCircularText(
                text: ringText,
                radius: 35,
                font: CareerStoryTheme.Fonts.formPostmarkRing,
                color: CareerStoryTheme.FormStamps.ultramarine,
                startAngleDegrees: -195,
                trackingDegrees: 11.2
            )
            .frame(width: 112, height: 112)

            Text(centerLabel)
                .font(CareerStoryTheme.Fonts.formPostmarkCenter)
                .foregroundStyle(CareerStoryTheme.FormStamps.ultramarine)

            if context.domain == .all {
                PostmarkWavesShape()
                    .stroke(
                        CareerStoryTheme.FormStamps.ultramarine,
                        style: StrokeStyle(lineWidth: 2.2, lineCap: .round)
                    )
                    .frame(width: 112, height: 112)
            }
        }
        .frame(width: 112, height: 112)
        .scaleEffect(currentScale * scale.uniform)
        .rotationEffect(.degrees(currentRotation))
        .opacity(opacity)
        .allowsHitTesting(false)
        .zIndex(5)
    }

    // MARK: - 底部航空信封卡

    private func airmailCard(elapsed: Double) -> some View {
        let primaryType = CareerStoryPlanner.primarySubjectType(in: context.statistics)
        let barSource: [RankedStatistic]
        let kickerText: String
        if context.domain == .all {
            if let primaryForms = context.statistics.byType[primaryType]?.formCounts, !primaryForms.isEmpty {
                barSource = Array(primaryForms.prefix(4))
                kickerText = "\(CareerStoryDomainCopy.of(subjectType: primaryType).name)里的形式"
            } else {
                barSource = Array(stats.formCounts.prefix(4))
                kickerText = "全部里的形式"
            }
        } else {
            barSource = Array(stats.formCounts.prefix(4))
            kickerText = "\(copy.name)的形式"
        }
        let total = max(1, barSource.reduce(0) { $0 + $1.count })
        let colors = CareerStoryTheme.FormStamps.barPalette

        return VStack(alignment: .leading, spacing: 10) {
            Text(kickerText)
                .font(CareerStoryTheme.Fonts.formCardKicker)
                .tracking(1.5)
                .foregroundStyle(CareerStoryTheme.FormStamps.secondary)

            GeometryReader { barProxy in
                let gap: CGFloat = 2
                let available = max(1, barProxy.size.width - gap * CGFloat(max(0, barSource.count - 1)))
                HStack(spacing: gap) {
                    ForEach(Array(barSource.enumerated()), id: \.offset) { idx, item in
                        let segWidth = available * CGFloat(item.count) / CGFloat(total)
                        let grow = StoryMotionMath.eased(
                            elapsed: elapsed,
                            delay: 1.9 + Double(idx) * 0.11,
                            duration: 0.7,
                            curve: .easeOutStrong
                        )
                        Rectangle()
                            .fill(colors[idx % colors.count])
                            .frame(width: max(2, segWidth), height: 10)
                            .scaleEffect(x: CGFloat(max(0, grow)), y: 1, anchor: .leading)
                    }
                }
            }
            .frame(height: 10)
            .clipShape(Capsule())

            HStack(alignment: .top) {
                ForEach(Array(barSource.enumerated()), id: \.offset) { idx, item in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(CareerStoryPresentation.formatCount(item.count))
                            .font(CareerStoryTheme.Fonts.formCardValue)
                            .foregroundStyle(CareerStoryTheme.FormStamps.inkBlue)
                        Text(item.label)
                            .font(CareerStoryTheme.Fonts.formCardLabel)
                            .foregroundStyle(CareerStoryTheme.FormStamps.secondary)
                            .lineLimit(1)
                    }
                    if idx < barSource.count - 1 {
                        Spacer(minLength: 8)
                    }
                }
            }
        }
        .padding(.top, 16)
        .padding(.horizontal, 18)
        .padding(.bottom, 14)
        .background(CareerStoryTheme.FormStamps.cardPaper)
        .overlay(alignment: .top) {
            AirmailStripeView()
                .frame(height: 6)
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .storyFadeUp(elapsed: elapsed, delay: 1.7, duration: 0.6)
    }
}

private struct AirmailStripeView: View {
    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(CareerStoryTheme.FormStamps.cardPaper))
            let stripePeriod: CGFloat = 32
            let skew: CGFloat = size.height
            var x: CGFloat = -stripePeriod
            while x < size.width + stripePeriod {
                let redBand = bandPath(x: x, width: 10, height: size.height, skew: skew)
                ctx.fill(redBand, with: .color(CareerStoryTheme.FormStamps.vermilion))

                let blueBand = bandPath(x: x + 16, width: 10, height: size.height, skew: skew)
                ctx.fill(blueBand, with: .color(CareerStoryTheme.FormStamps.ultramarine))
                x += stripePeriod
            }
        }
    }

    private func bandPath(x: CGFloat, width: CGFloat, height: CGFloat, skew: CGFloat) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: x + skew, y: 0))
        path.addLine(to: CGPoint(x: x + width + skew, y: 0))
        path.addLine(to: CGPoint(x: x + width, y: height))
        path.addLine(to: CGPoint(x: x, y: height))
        path.closeSubpath()
        return path
    }
}

private nonisolated struct PerforatedStampShape: Shape {
    let holeRadius: CGFloat
    let pitch: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addRect(rect)

        var x = rect.minX
        while x <= rect.maxX + 0.5 {
            path.addEllipse(in: CGRect(x: x - holeRadius, y: rect.minY - holeRadius, width: holeRadius * 2, height: holeRadius * 2))
            path.addEllipse(in: CGRect(x: x - holeRadius, y: rect.maxY - holeRadius, width: holeRadius * 2, height: holeRadius * 2))
            x += pitch
        }

        var y = rect.minY + pitch
        while y < rect.maxY - 0.5 {
            path.addEllipse(in: CGRect(x: rect.minX - holeRadius, y: y - holeRadius, width: holeRadius * 2, height: holeRadius * 2))
            path.addEllipse(in: CGRect(x: rect.maxX - holeRadius, y: y - holeRadius, width: holeRadius * 2, height: holeRadius * 2))
            y += pitch
        }

        return path
    }
}

private nonisolated struct VermilionWaveShape: Shape {
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 70.0
        let sy = rect.height / 12.0
        var path = Path()
        path.move(to: CGPoint(x: 2 * sx, y: 6 * sy))
        path.addQuadCurve(to: CGPoint(x: 14 * sx, y: 6 * sy), control: CGPoint(x: 8 * sx, y: 0 * sy))
        path.addQuadCurve(to: CGPoint(x: 26 * sx, y: 6 * sy), control: CGPoint(x: 20 * sx, y: 12 * sy))
        path.addQuadCurve(to: CGPoint(x: 38 * sx, y: 6 * sy), control: CGPoint(x: 32 * sx, y: 0 * sy))
        path.addQuadCurve(to: CGPoint(x: 50 * sx, y: 6 * sy), control: CGPoint(x: 44 * sx, y: 12 * sy))
        path.addQuadCurve(to: CGPoint(x: 62 * sx, y: 6 * sy), control: CGPoint(x: 56 * sx, y: 0 * sy))
        return path
    }
}

private nonisolated struct PostmarkWavesShape: Shape {
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 112.0
        let sy = rect.height / 112.0
        var path = Path()
        for y in [40.0, 52.0, 64.0] {
            path.move(to: CGPoint(x: 96 * sx, y: y * sy))
            path.addQuadCurve(
                to: CGPoint(x: 112 * sx, y: y * sy),
                control: CGPoint(x: 104 * sx, y: (y - 5) * sy)
            )
        }
        return path
    }
}

#if DEBUG
#Preview("09.5 形式 · 全部") {
    FormStampsChapter(context: CareerStoryFixtures.makeContext(domain: .all, phase: .settled))
}

#Preview("09.5 形式 · 书籍") {
    FormStampsChapter(context: CareerStoryFixtures.makeContext(domain: .book, phase: .settled))
}
#endif
