import ChogumiModel
import ChogumiUI
import SwiftUI

/// 11 时光机 · 风格锚点 Spine Still
struct TimeMachineChapter: View {
    let context: CareerStoryChapterContext

    private var stats: CollectionStatistics { context.stats }
    private var copy: CareerStoryDomainCopy { context.domainCopy }

    var body: some View {
        GeometryReader { proxy in
            let scale = CareerStoryScale(size: proxy.size)
            let t = context.effectiveElapsed
            let leadInfo = CareerStoryPresentation.timeMachineLeadText(
                averageLag: stats.timeMachine.averageLag,
                domain: context.domain,
                isSelf: context.isSelf,
                displayName: context.displayName
            )
            let rows = CareerStoryPlanner.decadeRows(from: stats.timeMachine)
            let topDecade = CareerStoryPlanner.topDecade(from: rows)
            let stillPick = leadInfo.isImmediate
                ? (newestSubject(timeMachine: stats.timeMachine) ?? oldestSubject(timeMachine: stats.timeMachine))
                : (oldestSubject(timeMachine: stats.timeMachine) ?? newestSubject(timeMachine: stats.timeMachine))
            let startYear = rows.first?.decade ?? stats.careerSpan?.startYear ?? stillPick?.year ?? 2000
            let endYear = stats.careerSpan?.endYear ?? Self.currentDisplayYear()

            CareerStoryTheme.TimeMachine.paper
                .overlay(alignment: .leading) {
                    spineStrip(startYear: startYear, endYear: endYear, height: proxy.size.height)
                }
                .overlay(alignment: .topLeading) {
                    mainColumn(
                        stillPick: stillPick,
                        leadInfo: leadInfo,
                        rows: rows,
                        topDecade: topDecade,
                        scale: scale,
                        elapsed: t
                    )
                    .padding(.leading, 52)
                    .padding(.trailing, 22)
                    .padding(.top, scale.h(118))
                }
                .overlay {
                    filmGrainOverlay(elapsed: t)
                }
                .clipped()
        }
        .ignoresSafeArea()
    }

    // MARK: - 左侧 36pt 档案书脊

    private func spineStrip(startYear: Int, endYear: Int, height: CGFloat) -> some View {
        let label = "\(copy.archiveName) \(String(startYear)) — \(String(endYear))"

        return ZStack {
            Color.clear
            Text(label)
                .font(CareerStoryTheme.Fonts.timeMachineSpine)
                .tracking(3)
                .foregroundStyle(CareerStoryTheme.TimeMachine.graphite)
                .fixedSize()
                .rotationEffect(.degrees(-90))
        }
        .frame(width: 36, height: height)
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(CareerStoryTheme.TimeMachine.silver)
                .frame(width: 1)
        }
    }

    // MARK: - 右侧主内容列

    private func mainColumn(
        stillPick: TimeMachineSubjectPick?,
        leadInfo: (headline: String, isImmediate: Bool, description: String),
        rows: [CareerDecadeRow],
        topDecade: Int?,
        scale: CareerStoryScale,
        elapsed: Double
    ) -> some View {
        let devProgress = StoryMotionMath.eased(elapsed: elapsed, delay: 0.2, duration: 2.8, curve: .easeOut)
        let stillBrightness = StoryMotionMath.lerp(0.72, -0.05, devProgress)
        let stillContrast = StoryMotionMath.lerp(0.25, 1.2, devProgress)
        let stillScale = StoryMotionMath.lerpCG(1.08, 1.0, devProgress)

        let tagPrefix = leadInfo.isImmediate ? "最近" : "最早"
        let tagText = "\(tagPrefix)\(copy.releaseVerb)的一\(copy.unit)"

        let animatedLag = stats.timeMachine.averageLag.map {
            StoryMotionMath.countOutValue(target: $0, elapsed: elapsed, delay: 0.3, duration: 1.3)
        }
        let headlineText: String = if !leadInfo.isImmediate, let animatedLag {
            "平均晚 \(CareerStoryPresentation.formatOneDecimal(animatedLag)) 年"
        } else {
            leadInfo.headline
        }

        return VStack(alignment: .leading, spacing: 0) {
            // 显影黑白剧照
            ZStack(alignment: .bottomTrailing) {
                CareerStoryTheme.TimeMachine.stillBacking

                CareerStoryCover(
                    rawURL: stillPick?.subject.coverURL ?? stats.coverPicks.first?.coverURL,
                    aspectRatio: nil,
                    cornerRadius: 0,
                    forceFill: true,
                    showsInnerHairline: false,
                    preloadedCovers: context.preloadedCovers
                )
                .scaleEffect(1.12 * stillScale)
                .grayscale(1.0)
                .contrast(stillContrast)
                .brightness(stillBrightness)

                Text(tagText)
                    .font(CareerStoryTheme.Fonts.timeMachineTag)
                    .tracking(1)
                    .foregroundStyle(CareerStoryTheme.TimeMachine.ink)
                    .padding(.vertical, 4)
                    .padding(.horizontal, 8)
                    .background(CareerStoryTheme.TimeMachine.paper)
                    .padding(10)
            }
            .frame(height: scale.h(240))
            .clipped()

            // 压缩粗体主标题与说明
            VStack(alignment: .leading, spacing: 6) {
                Text(headlineText)
                    .font(CareerStoryTheme.Fonts.timeMachineTitle)
                    .tracking(0.5)
                    .foregroundStyle(CareerStoryTheme.TimeMachine.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)

                VStack(alignment: .leading, spacing: 3) {
                    Text(leadInfo.description)
                        .font(CareerStoryTheme.Fonts.timeMachineLead)
                        .foregroundStyle(CareerStoryTheme.TimeMachine.graphite)

                    if let topDecade {
                        let decadeLead = stats.timeMachine.averageLag == nil ? "收藏最多的年代是" : "最常回去的年代是"
                        let decadeText = Text("\(String(topDecade)) 年代")
                            .font(CareerStoryTheme.Fonts.timeMachineLeadBold)
                            .foregroundStyle(CareerStoryTheme.TimeMachine.ink)
                        Text("\(decadeLead) \(decadeText)。")
                            .font(CareerStoryTheme.Fonts.timeMachineLead)
                            .foregroundStyle(CareerStoryTheme.TimeMachine.graphite)
                    }
                }
            }
            .padding(.top, 18)
            .storyFadeUp(elapsed: elapsed, delay: 1.2, duration: 0.7)

            // 年代横条表
            decadeTable(rows: rows, topDecade: topDecade, elapsed: elapsed)
                .padding(.top, 20)
        }
    }

    private func decadeTable(
        rows: [CareerDecadeRow],
        topDecade: Int?,
        elapsed: Double
    ) -> some View {
        let maxCount = max(1, rows.map(\.count).max() ?? 1)

        return VStack(spacing: 0) {
            Rectangle()
                .fill(CareerStoryTheme.TimeMachine.ink)
                .frame(height: 1.5)

            ForEach(Array(rows.enumerated()), id: \.element.id) { idx, row in
                let isTop = row.decade == topDecade
                let grow = StoryMotionMath.eased(
                    elapsed: elapsed,
                    delay: 1.5 + Double(idx) * 0.09,
                    duration: 0.7,
                    curve: .easeOutStrong
                )
                let font = isTop
                    ? CareerStoryTheme.Fonts.timeMachineRowTop
                    : CareerStoryTheme.Fonts.timeMachineRow

                HStack(spacing: 0) {
                    Text("\(String(row.decade))s")
                        .font(font)
                        .tracking(0.5)
                        .foregroundStyle(CareerStoryTheme.TimeMachine.ink)
                        .frame(width: 62, alignment: .leading)

                    GeometryReader { trackProxy in
                        let barWidth = max(2, trackProxy.size.width * CGFloat(row.count) / CGFloat(maxCount))
                        Rectangle()
                            .fill(isTop ? CareerStoryTheme.TimeMachine.ink : CareerStoryTheme.TimeMachine.pewter)
                            .frame(width: barWidth, height: 9)
                            .scaleEffect(x: CGFloat(max(0, grow)), y: 1, anchor: .leading)
                            .frame(maxHeight: .infinity, alignment: .center)
                    }

                    Text(CareerStoryPresentation.formatCount(row.count))
                        .font(font)
                        .tracking(0.5)
                        .foregroundStyle(CareerStoryTheme.TimeMachine.ink)
                        .frame(width: 44, alignment: .trailing)
                }
                .frame(height: 30)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(CareerStoryTheme.TimeMachine.silver)
                        .frame(height: 1)
                }
            }
        }
    }

    // MARK: - 全屏胶片颗粒四步抖动

    private func filmGrainOverlay(elapsed: Double) -> some View {
        let offsets: [(CGFloat, CGFloat)] = [(0, 0), (-40, 30), (30, -50), (-20, -10)]
        let step = context.shouldAnimateLoops ? Int(floor(elapsed / 0.125)) % offsets.count : 0
        let jitter = offsets[abs(step)]

        return Image(uiImage: StoryNoiseTexture.filmGrainImage)
            .resizable(resizingMode: .tile)
            .padding(-60)
            .offset(x: jitter.0, y: jitter.1)
            .opacity(0.22)
            .blendMode(.multiply)
            .allowsHitTesting(false)
    }

    private static func currentDisplayYear() -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = BangumiSite.displayTimeZone
        return calendar.component(.year, from: Date())
    }
}

#if DEBUG
#Preview("11 时光机 · 全部") {
    TimeMachineChapter(context: CareerStoryFixtures.makeContext(domain: .all, phase: .settled))
}
#endif
