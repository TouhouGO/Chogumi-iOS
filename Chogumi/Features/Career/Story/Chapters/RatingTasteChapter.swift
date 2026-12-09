import ChogumiModel
import ChogumiUI
import SwiftUI

/// 07 打分性格 · 风格锚点 Duotone Slant
struct RatingTasteChapter: View {
    let context: CareerStoryChapterContext

    private var stats: CollectionStatistics { context.stats }
    private var copy: CareerStoryDomainCopy { context.domainCopy }

    private var posterCopy: (line1: String, line2: String, caption: String, lean: TasteLean?) {
        CareerStoryPresentation.ratingPosterCopy(
            verdict: stats.ratingVerdict,
            domain: context.domain,
            isSelf: context.isSelf,
            displayName: context.displayName,
            publicRatings: context.publicRatings
        )
    }

    private var isLenient: Bool {
        posterCopy.lean == .lenient
    }

    private var posterBackground: Color {
        isLenient ? CareerStoryTheme.RatingTaste.magenta : CareerStoryTheme.RatingTaste.orange
    }

    private var accentCircleColor: Color {
        isLenient ? CareerStoryTheme.RatingTaste.orange : CareerStoryTheme.RatingTaste.magenta
    }

    var body: some View {
        GeometryReader { proxy in
            let scale = CareerStoryScale(size: proxy.size)
            let t = context.effectiveElapsed
            let posterHeight = scale.h(468)

            CareerStoryTheme.RatingTaste.ground
                .overlay(alignment: .topLeading) {
                    posterSection(scale: scale, width: proxy.size.width, height: posterHeight, elapsed: t)
                }
                .overlay(alignment: .topLeading) {
                    averagesSection(scale: scale, elapsed: t)
                        .padding(.horizontal, 24)
                        .padding(.top, scale.h(492))
                }
                .overlay(alignment: .bottomLeading) {
                    histogramSection(scale: scale, width: proxy.size.width, elapsed: t)
                }
                .clipped()
        }
        .ignoresSafeArea()
    }

    // MARK: - 上半屏双色运动海报

    private func posterSection(
        scale: CareerStoryScale,
        width: CGFloat,
        height: CGFloat,
        elapsed: Double
    ) -> some View {
        let wipeProgress = StoryMotionMath.eased(
            elapsed: elapsed,
            delay: 0.0,
            duration: 0.8,
            curve: .wipeSlant
        )
        let mag1Progress = StoryMotionMath.eased(
            elapsed: elapsed,
            delay: 0.3,
            duration: 1.2,
            curve: .easeOutStrong
        )
        let mag2Progress = StoryMotionMath.eased(
            elapsed: elapsed,
            delay: 0.45,
            duration: 1.2,
            curve: .easeOutStrong
        )

        let info = posterCopy
        let isLongLine = info.line1.count >= 3 || info.line2.count >= 3
        let headlineFont = isLongLine
            ? CareerStoryTheme.Fonts.ratingSlantFallback
            : CareerStoryTheme.Fonts.ratingSlant
        let line1Progress = StoryMotionMath.eased(
            elapsed: elapsed,
            delay: 0.0,
            duration: 0.9,
            curve: .easeOutStrong
        )
        let line2Progress = StoryMotionMath.eased(
            elapsed: elapsed,
            delay: 0.12,
            duration: 0.9,
            curve: .easeOutStrong
        )

        let circleDiameter = scale.w(330)
        let ringDiameter = scale.w(120)

        return posterBackground
            .frame(width: width, height: height)
            .overlay(alignment: .topTrailing) {
                Circle()
                    .fill(accentCircleColor)
                    .frame(width: circleDiameter, height: circleDiameter)
                    .blendMode(.multiply)
                    .scaleEffect(StoryMotionMath.lerpCG(0.7, 1.0, mag1Progress))
                    .offset(
                        x: scale.w(90) + CGFloat(1.0 - mag1Progress) * 200,
                        y: scale.h(120)
                    )
            }
            .compositingGroup()
            .overlay(alignment: .topTrailing) {
                Circle()
                    .strokeBorder(accentCircleColor, lineWidth: scale.w(16))
                    .frame(width: ringDiameter, height: ringDiameter)
                    .scaleEffect(StoryMotionMath.lerpCG(0.7, 1.0, mag2Progress))
                    .offset(
                        x: -scale.w(26) + CGFloat(1.0 - mag2Progress) * 200,
                        y: scale.h(150)
                    )
            }
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: isLongLine ? -16 : -30) {
                    slantLine(info.line1, font: headlineFont, width: width, progress: line1Progress)
                    slantLine(info.line2, font: headlineFont, width: width, progress: line2Progress)
                }
                .padding(.leading, 36)
                .padding(.top, scale.h(128))
            }
            .overlay(alignment: .bottomLeading) {
                Text(info.caption)
                    .font(CareerStoryTheme.Fonts.ratingPosterSub)
                    .foregroundStyle(CareerStoryTheme.RatingTaste.white)
                    .padding(.leading, 24)
                    .padding(.bottom, 22)
                    .storyFadeUp(elapsed: elapsed, delay: 0.45, duration: 0.6)
            }
            .clipped()
            .mask {
                DuotoneSlantWipeShape(progress: wipeProgress)
            }
    }

    private func slantLine(_ text: String, font: Font, width: CGFloat, progress: Double) -> some View {
        let clamped = min(max(progress, 0), 1)
        let extraSkew = -20.0 * (1.0 - clamped)
        return Text(text)
            .font(font)
            .tracking(-1)
            .foregroundStyle(CareerStoryTheme.RatingTaste.white)
            .fixedSize(horizontal: true, vertical: false)
            .storySkewX(-10.0 + extraSkew)
            .offset(x: -width * 1.15 * CGFloat(1.0 - clamped))
            .blur(radius: CGFloat(1.0 - clamped) * 10)
    }

    // MARK: - 中段均分与差值

    private func averagesSection(scale: CareerStoryScale, elapsed: Double) -> some View {
        let myAvg = stats.averageRating ?? stats.ratingVerdict?.myAverage ?? 0
        let displayedAvg = StoryMotionMath.countOutValue(target: myAvg, elapsed: elapsed, delay: 0.3, duration: 1.3)
        let showPublic = context.publicRatings && stats.ratingVerdict != nil
        let ownerLabel = context.isSelf
            ? "我的均分"
            : "\(CareerStoryPresentation.subjectPronoun(isSelf: false, displayName: context.displayName))的均分"

        return HStack(alignment: .bottom, spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                Text(CareerStoryPresentation.formatTwoDecimal(displayedAvg))
                    .font(CareerStoryTheme.Fonts.ratingMyAvg)
                    .foregroundStyle(CareerStoryTheme.RatingTaste.ink)
                    .storySkewX(-10)
                    .padding(.leading, 6)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                Text(ownerLabel)
                    .font(CareerStoryTheme.Fonts.ratingLabel)
                    .foregroundStyle(CareerStoryTheme.RatingTaste.secondary)
            }

            if showPublic, let verdict = stats.ratingVerdict {
                VStack(alignment: .leading, spacing: 6) {
                    Text(CareerStoryPresentation.formatTwoDecimal(verdict.publicAverage))
                        .font(CareerStoryTheme.Fonts.ratingPubAvg)
                        .foregroundStyle(CareerStoryTheme.RatingTaste.weak)
                        .storySkewX(-10)
                        .padding(.leading, 4)
                        .lineLimit(1)

                    Text("同一批作品的\n大众均分")
                        .font(CareerStoryTheme.Fonts.ratingLabel)
                        .foregroundStyle(CareerStoryTheme.RatingTaste.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 6) {
                if showPublic, let verdict = stats.ratingVerdict {
                    Text(CareerStoryPresentation.formatRatingGap(verdict.gap))
                        .font(CareerStoryTheme.Fonts.ratingGap)
                        .foregroundStyle(posterBackground)
                        .lineLimit(1)
                }

                Text("\(CareerStoryPresentation.formatCount(stats.ratedCount)) \(copy.unit)打过分")
                    .font(CareerStoryTheme.Fonts.ratingLabel)
                    .foregroundStyle(CareerStoryTheme.RatingTaste.secondary)
                    .lineLimit(1)
            }
        }
        .storyFadeUp(elapsed: elapsed, delay: 0.7, duration: 0.6)
    }

    // MARK: - 底部 1..10 分柱状图与大众均值线

    private func histogramSection(
        scale: CareerStoryScale,
        width: CGFloat,
        elapsed: Double
    ) -> some View {
        let counts = (1...10).map { stats.scoreCounts[$0] ?? 0 }
        let maxCount = max(1, counts.max() ?? 1)
        let peakIndex = counts.enumerated().max(by: { $0.element < $1.element })?.offset ?? 0
        let totalHeight = scale.h(150)
        let labelHeight: CGFloat = 18
        let barAreaHeight = max(40, totalHeight - labelHeight - 6)

        return ZStack(alignment: .bottomLeading) {
            HStack(alignment: .bottom, spacing: 7) {
                ForEach(0..<10, id: \.self) { idx in
                    let value = counts[idx]
                    let ratio = max(0.03, Double(value) / Double(maxCount))
                    let barHeight = barAreaHeight * CGFloat(ratio)
                    let grow = StoryMotionMath.eased(
                        elapsed: elapsed,
                        delay: 0.9 + Double(idx) * 0.055,
                        duration: 0.6,
                        curve: .springHist
                    )
                    let isPeak = idx == peakIndex && value > 0

                    VStack(spacing: 6) {
                        Spacer(minLength: 0)
                        Rectangle()
                            .fill(isPeak ? posterBackground : CareerStoryTheme.RatingTaste.ink)
                            .frame(height: barHeight)
                            .scaleEffect(x: 1, y: CGFloat(max(0, grow)), anchor: .bottom)

                        Text(String(idx + 1))
                            .font(CareerStoryTheme.Fonts.ratingAxis)
                            .foregroundStyle(CareerStoryTheme.RatingTaste.secondary)
                            .frame(height: labelHeight)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: totalHeight)
            .padding(.horizontal, 24)
            .padding(.bottom, 62)

            if context.publicRatings, let pub = stats.ratingVerdict?.publicAverage {
                let clampedPub = min(max(pub, 0.5), 10.5)
                let frac = CGFloat((clampedPub - 0.5) / 10.0)
                let tickX = 24 + (width - 48) * frac
                let tickOpacity = StoryMotionMath.linearProgress(elapsed: elapsed, delay: 1.6, duration: 0.4)
                let lineHeight = barAreaHeight + 16
                let labelAndLineHeight = lineHeight + 18

                VStack(spacing: 4) {
                    Text("大众")
                        .font(CareerStoryTheme.Fonts.ratingPubTag)
                        .foregroundStyle(CareerStoryTheme.RatingTaste.magenta)
                    Rectangle()
                        .fill(CareerStoryTheme.RatingTaste.magenta)
                        .frame(width: 2, height: lineHeight)
                }
                .position(
                    x: tickX,
                    y: totalHeight + 62 - (62 + labelHeight + 6) - labelAndLineHeight / 2 + 6
                )
                .opacity(tickOpacity)
            }
        }
        .frame(width: width, height: totalHeight + 62, alignment: .bottomLeading)
    }
}

private nonisolated struct DuotoneSlantWipeShape: Shape {
    let progress: Double

    func path(in rect: CGRect) -> Path {
        let p = CGFloat(min(max(progress, 0), 1))
        if p >= 0.999 {
            return Path(rect)
        }
        let topRightX = rect.width * 1.2 * p
        let bottomRightX = rect.width * (-0.2 + 1.2 * p)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: topRightX, y: rect.minY))
        path.addLine(to: CGPoint(x: bottomRightX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX - rect.width * 0.2, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

#if DEBUG
#Preview("07 打分性格 · 全部（严格派）") {
    RatingTasteChapter(context: CareerStoryFixtures.makeContext(domain: .all, phase: .settled))
}

#Preview("07 打分性格 · 游戏（宽容派）") {
    RatingTasteChapter(context: CareerStoryFixtures.makeContext(domain: .game, phase: .settled))
}
#endif
