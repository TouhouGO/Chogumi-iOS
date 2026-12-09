import ChogumiModel
import ChogumiUI
import SwiftUI

/// 09 题材版图 · 风格锚点 Tinted Pressing
struct GenreMapChapter: View {
    let context: CareerStoryChapterContext

    private var stats: CollectionStatistics { context.stats }
    private var copy: CareerStoryDomainCopy { context.domainCopy }

    private struct PlacedDisc: Identifiable {
        let id: String
        let index: Int
        let label: String
        let count: Int
        let color: Color
        let diameter: CGFloat
        let center: CGPoint
        let spinPeriod: Double
    }

    var body: some View {
        GeometryReader { proxy in
            let scale = CareerStoryScale(size: proxy.size)
            let t = context.effectiveElapsed
            let genres = Array(stats.genreCounts.prefix(6))
            let discs = layoutDiscs(genres: genres, scale: scale, width: proxy.size.width)
            let ratingMap = stats.genreRatings

            ZStack(alignment: .topLeading) {
                // 纸张底色 + 细腻噪点 + 正片叠底彩胶置于同一 compositingGroup，无缝融合
                CareerStoryTheme.GenreMap.paper
                    .overlay {
                        Image(uiImage: StoryNoiseTexture.paperGrainImage)
                            .resizable(resizingMode: .tile)
                            .opacity(0.20)
                            .allowsHitTesting(false)
                    }
                    .overlay(alignment: .topLeading) {
                        discsSurfaceLayer(discs: discs, scale: scale, width: proxy.size.width, elapsed: t)
                            .padding(.top, scale.h(110))
                    }
                    .compositingGroup()

                // 不参与叠底的清晰衬线题材名
                discsLabelLayer(discs: discs, scale: scale, width: proxy.size.width, elapsed: t)
                    .padding(.top, scale.h(110))
            }
            .overlay(alignment: .topLeading) {
                if let top = genres.first {
                    copyBlock(topLabel: top.label, elapsed: t)
                        .padding(.horizontal, 28)
                        .padding(.top, scale.h(548))
                }
            }
            .overlay(alignment: .bottomLeading) {
                legendGrid(genres: genres, ratingMap: ratingMap, elapsed: t)
                    .padding(.horizontal, 28)
                    .padding(.bottom, 40)
            }
            .clipped()
        }
        .ignoresSafeArea()
    }

    // MARK: - 彩胶唱片叠底群组

    private func discsSurfaceLayer(
        discs: [PlacedDisc],
        scale: CareerStoryScale,
        width: CGFloat,
        elapsed: Double
    ) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(discs) { disc in
                let motion = discMotion(index: disc.index, period: disc.spinPeriod, elapsed: elapsed)
                vinylDiscSurface(diameter: disc.diameter, color: disc.color)
                    .rotationEffect(.degrees(motion.rotation))
                    .position(x: disc.center.x + motion.offsetX, y: disc.center.y)
                    .blendMode(.multiply)
            }
        }
        .frame(width: width, height: scale.h(420))
    }

    private func discsLabelLayer(
        discs: [PlacedDisc],
        scale: CareerStoryScale,
        width: CGFloat,
        elapsed: Double
    ) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(discs) { disc in
                let motion = discMotion(index: disc.index, period: disc.spinPeriod, elapsed: elapsed)
                Text(disc.label)
                    .font(CareerStoryTheme.Fonts.genreDiscLabel(diameter: disc.diameter))
                    .foregroundStyle(CareerStoryTheme.GenreMap.ink)
                    .lineLimit(1)
                    .position(x: disc.center.x + motion.offsetX, y: disc.center.y)
            }
        }
        .frame(width: width, height: scale.h(420))
    }

    private func vinylDiscSurface(diameter: CGFloat, color: Color) -> some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        stops: [
                            .init(color: color, location: 0.0),
                            .init(color: color, location: 0.14),
                            .init(color: CareerStoryTheme.GenreMap.paper, location: 0.145),
                            .init(color: CareerStoryTheme.GenreMap.paper, location: 0.16),
                            .init(color: color, location: 0.165),
                            .init(color: color, location: 1.0),
                        ],
                        center: .center,
                        startRadius: 0,
                        endRadius: diameter / 2
                    )
                )
                .opacity(0.88)

            Canvas { ctx, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let maxR = min(size.width, size.height) / 2
                let grooveColor = CareerStoryTheme.GenreMap.grooveInk
                var r: CGFloat = maxR * 0.19
                while r < maxR - 1 {
                    let rect = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
                    ctx.stroke(Path(ellipseIn: rect), with: .color(grooveColor), lineWidth: 1)
                    r += 4
                }
            }
            .clipShape(Circle())

            Circle()
                .fill(
                    AngularGradient(
                        stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: .clear, location: 0.10),
                            .init(color: CareerStoryTheme.GenreMap.sheenPrimary, location: 0.14),
                            .init(color: .clear, location: 0.20),
                            .init(color: .clear, location: 0.60),
                            .init(color: CareerStoryTheme.GenreMap.sheenSecondary, location: 0.64),
                            .init(color: .clear, location: 0.70),
                            .init(color: .clear, location: 1.0),
                        ],
                        center: .center,
                        angle: .degrees(20)
                    )
                )
        }
        .frame(width: diameter, height: diameter)
    }

    private func layoutDiscs(
        genres: [RankedStatistic],
        scale: CareerStoryScale,
        width: CGFloat
    ) -> [PlacedDisc] {
        guard !genres.isEmpty else { return [] }
        let palette = CareerStoryTheme.GenreMap.discPalette
        let maxCount = max(1, genres.first?.count ?? 1)

        // 边界：题材少于 3 个时放大并排不交叠
        if genres.count < 3 {
            let count = genres.count
            let diameter = min(scale.w(count == 1 ? 240 : 172), (width - 64) / CGFloat(count))
            let spacing: CGFloat = 18
            let totalWidth = diameter * CGFloat(count) + spacing * CGFloat(max(0, count - 1))
            let startX = (width - totalWidth) / 2 + diameter / 2
            let centerY = scale.h(210)
            return genres.enumerated().map { idx, item in
                PlacedDisc(
                    id: item.label,
                    index: idx,
                    label: item.label,
                    count: item.count,
                    color: palette[idx % palette.count],
                    diameter: diameter,
                    center: CGPoint(x: startX + CGFloat(idx) * (diameter + spacing), y: centerY),
                    spinPeriod: 14.0 + Double(idx) * 5.0
                )
            }
        }

        let referencePositions: [(CGFloat, CGFloat)] = [
            (164, 170), (276, 110), (264, 265),
            (109, 300), (344, 330), (74, 150),
        ]

        return genres.enumerated().map { idx, item in
            let ratio = sqrt(Double(item.count) / Double(maxCount))
            let diameter = CGFloat(max(108.0, min(230.0, ratio * 226.0))) * scale.uniform
            let ref = referencePositions[idx % referencePositions.count]
            return PlacedDisc(
                id: item.label,
                index: idx,
                label: item.label,
                count: item.count,
                color: palette[idx % palette.count],
                diameter: diameter,
                center: CGPoint(x: scale.x(ref.0), y: scale.y(ref.1)),
                spinPeriod: 14.0 + Double(idx) * 5.0
            )
        }
    }

    private func discMotion(index: Int, period: Double, elapsed: Double) -> (offsetX: CGFloat, rotation: Double) {
        if context.isSettledOrReduced {
            return (0, 0)
        }
        let delay = 0.2 + Double(index) * 0.15
        let enterProgress = StoryMotionMath.eased(
            elapsed: elapsed,
            delay: delay,
            duration: 1.3,
            curve: .easeOutSheet
        )
        let offsetX = -420 * CGFloat(1.0 - enterProgress)
        var rotation = -300.0 * (1.0 - enterProgress)

        let spinStart = delay + 1.3
        if context.shouldAnimateLoops, elapsed > spinStart {
            rotation += ((elapsed - spinStart) / period) * 360.0
        }
        return (offsetX, rotation)
    }

    // MARK: - 下方主题材与两列图例

    private func copyBlock(topLabel: String, elapsed: Double) -> some View {
        let who = CareerStoryPresentation.subjectPronoun(isSelf: context.isSelf, displayName: context.displayName)
        return VStack(alignment: .leading, spacing: 8) {
            Text(topLabel)
                .font(CareerStoryTheme.Fonts.genreHeadline)
                .tracking(-1)
                .foregroundStyle(CareerStoryTheme.GenreMap.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.75)

            Text("是\(who)反复播放的那张唱片")
                .font(CareerStoryTheme.Fonts.genreSub)
                .foregroundStyle(CareerStoryTheme.GenreMap.copySub)
        }
        .storyFadeUp(elapsed: elapsed, delay: 1.2, duration: 0.8)
    }

    private func legendGrid(
        genres: [RankedStatistic],
        ratingMap: [String: Double],
        elapsed: Double
    ) -> some View {
        let palette = CareerStoryTheme.GenreMap.discPalette
        let columns = [
            GridItem(.flexible(), spacing: 20),
            GridItem(.flexible(), spacing: 20),
        ]

        return LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
            ForEach(Array(genres.enumerated()), id: \.offset) { idx, item in
                let ratingSuffix = ratingMap[item.label].map { " \(CareerStoryPresentation.formatOneDecimal($0))" } ?? ""
                HStack(spacing: 10) {
                    Circle()
                        .fill(palette[idx % palette.count])
                        .frame(width: 12, height: 12)

                    Text(item.label)
                        .font(CareerStoryTheme.Fonts.genreLegendName)
                        .foregroundStyle(CareerStoryTheme.GenreMap.ink)
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    Text("\(CareerStoryPresentation.formatCount(item.count)) \(copy.unit)\(ratingSuffix)")
                        .font(CareerStoryTheme.Fonts.genreLegendMeta)
                        .foregroundStyle(CareerStoryTheme.GenreMap.meta)
                        .lineLimit(1)
                }
                .storyFadeUp(elapsed: elapsed, delay: 1.5 + Double(idx) * 0.06, duration: 0.5)
            }
        }
    }
}

#if DEBUG
#Preview("09 题材版图 · 全部") {
    GenreMapChapter(context: CareerStoryFixtures.makeContext(domain: .all, phase: .settled))
}
#endif
