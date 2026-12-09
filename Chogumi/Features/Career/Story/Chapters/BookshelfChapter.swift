import ChogumiModel
import ChogumiUI
import SwiftUI

/// 新章 书架 — Ochre Vellum（仅书籍：书桌渐变 + 柔影米色三层书架纸页 + 最长系列斜抽出书 + 底部便签）。
struct BookshelfChapter: View {
    let context: CareerStoryChapterContext

    var body: some View {
        GeometryReader { proxy in
            let scale = CareerStoryScale(size: proxy.size)
            let elapsed = context.effectiveElapsed
            let stats = context.stats
            let who = CareerStoryPresentation.subjectPronoun(isSelf: context.isSelf, displayName: context.displayName)
            let useVolumes = stats.volumeProgress > 0
            let mainTarget = useVolumes ? stats.volumeProgress : stats.chapterProgress
            let mainUnit = useVolumes ? "卷" : "话"
            let displayCount = Int(
                StoryMotionMath.countOutValue(
                    target: Double(mainTarget),
                    elapsed: elapsed,
                    delay: 0.3,
                    duration: 1.3
                ).rounded()
            )

            ZStack(alignment: .topLeading) {
                LinearGradient(
                    stops: [
                        .init(color: CareerStoryTheme.Bookshelf.deskTop, location: 0.0),
                        .init(color: CareerStoryTheme.Bookshelf.deskMid, location: 0.60),
                        .init(color: CareerStoryTheme.Bookshelf.deskBottom, location: 1.0),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )

                // 顶部衬线标题（top: 118, left: 28）
                VStack(alignment: .leading, spacing: 0) {
                    Text("\(who)读了")
                        .font(CareerStoryTheme.Fonts.bookshelfTitle)
                        .tracking(-0.5)
                        .foregroundStyle(CareerStoryTheme.Bookshelf.ink)

                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(CareerStoryPresentation.formatCount(displayCount))
                            .font(CareerStoryTheme.Fonts.bookshelfTitleItalic)
                            .foregroundStyle(CareerStoryTheme.Bookshelf.gold)
                            .contentTransition(.numericText(value: Double(displayCount)))
                        Text(mainUnit)
                            .font(CareerStoryTheme.Fonts.bookshelfTitle)
                            .foregroundStyle(CareerStoryTheme.Bookshelf.ink)
                    }

                    if useVolumes && stats.chapterProgress > 0 {
                        Text("另有 \(Text(CareerStoryPresentation.formatCount(stats.chapterProgress)).font(CareerStoryTheme.Fonts.bookshelfSlipValue).foregroundStyle(CareerStoryTheme.Bookshelf.ink)) 话连载，一话一话追下来")
                            .font(CareerStoryTheme.Fonts.bookshelfSub)
                            .foregroundStyle(CareerStoryTheme.Bookshelf.sub)
                            .padding(.top, 12)
                    }
                }
                .padding(.horizontal, 28)
                .padding(.top, 118)
                .storyFadeUp(elapsed: elapsed, delay: 0.1, duration: 0.7)

                // 三层书架米色纸页（top: 262, height: 400, horizontal: 20, radius: 22）
                bookshelfSheet(scale: scale, elapsed: elapsed)
                    .padding(.horizontal, 20)
                    .padding(.top, scale.y(262))

                // 底部淡黄绿便签（bottom: 44, horizontal: 36, radius: 14）
                slipNote(stats: stats)
                    .padding(.horizontal, 36)
                    .padding(.bottom, 44)
                    .storyFadeUp(elapsed: elapsed, delay: 2.3, duration: 0.6)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
        .ignoresSafeArea()
    }

    private func bookshelfSheet(scale: CareerStoryScale, elapsed: Double) -> some View {
        let palette = CareerStoryTheme.Bookshelf.spinePalette
        let longestCoverURL = context.stats.longestBookSeries?.subject.coverURL
            ?? context.stats.coverPicks.first?.coverURL

        return VStack(spacing: 0) {
            ForEach(0..<3, id: \.self) { row in
                shelfRow(
                    row: row,
                    palette: palette,
                    longestCoverURL: longestCoverURL,
                    scale: scale,
                    elapsed: elapsed
                )
                .frame(maxWidth: .infinity)
                if row < 2 {
                    Spacer(minLength: 4)
                }
            }
        }
        .padding(.top, scale.h(26))
        .padding(.horizontal, 18)
        .padding(.bottom, 10)
        .frame(height: scale.h(400))
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(CareerStoryTheme.Bookshelf.sheet)
                .shadow(color: CareerStoryTheme.Bookshelf.sheetShadow, radius: 30, x: 0, y: 30)
        )
    }

    private func shelfRow(
        row: Int,
        palette: [Color],
        longestCoverURL: String?,
        scale: CareerStoryScale,
        elapsed: Double
    ) -> some View {
        let bookCount = row == 1 ? 12 : 14
        let pullIndex = 5

        return HStack(alignment: .bottom, spacing: 3 * scale.sx) {
            ForEach(0..<bookCount, id: \.self) { j in
                let n = row * 15 + j
                let delay = 0.5 + Double(n) * 0.025
                let slideIn = StoryMotionMath.eased(elapsed: elapsed, delay: delay, duration: 0.5, curve: .springRoll)
                let slideOpacity = context.isSettledOrReduced
                    ? 1.0
                    : min(1.0, StoryMotionMath.linearProgress(elapsed: elapsed, delay: delay, duration: 0.25))

                if row == 1 && j == pullIndex {
                    let pull = StoryMotionMath.eased(elapsed: elapsed, delay: 1.9, duration: 0.7, curve: .springStamp)
                    CareerStoryCover(
                        rawURL: longestCoverURL,
                        aspectRatio: nil,
                        cornerRadius: 3,
                        forceFill: true,
                        maxPixelSize: 240,
                        preloadedCovers: context.preloadedCovers
                    )
                    .frame(width: 66 * scale.uniform, height: 92 * scale.uniform)
                    .shadow(color: CareerStoryTheme.Bookshelf.ink.opacity(0.25), radius: 8, x: 0, y: 8)
                    .scaleEffect(StoryMotionMath.lerpCG(1.0, 1.25, pull), anchor: .bottomLeading)
                    .rotationEffect(.degrees(-8.0 * pull), anchor: .bottomLeading)
                    .offset(
                        x: context.isSettledOrReduced ? 0 : 60 * CGFloat(1.0 - slideIn),
                        y: -14.0 * CGFloat(pull)
                    )
                    .opacity(slideOpacity)
                    .zIndex(5)
                } else {
                    let w = CGFloat(13 + ((n * 29) % 9)) * scale.sx
                    let h = CGFloat(74 + ((n * 41) % 28)) * scale.sy
                    UnevenRoundedRectangle(
                        topLeadingRadius: 2,
                        bottomLeadingRadius: 0,
                        bottomTrailingRadius: 0,
                        topTrailingRadius: 2,
                        style: .continuous
                    )
                    .fill(palette[n % palette.count])
                    .overlay(alignment: .leading) {
                        Rectangle()
                            .fill(CareerStoryTheme.Bookshelf.sheet.opacity(0.18))
                            .frame(width: 2)
                    }
                    .overlay(alignment: .trailing) {
                        Rectangle()
                            .fill(CareerStoryTheme.Bookshelf.ink.opacity(0.18))
                            .frame(width: 2)
                    }
                    .frame(width: w, height: h)
                    .offset(x: context.isSettledOrReduced ? 0 : 60 * CGFloat(1.0 - slideIn))
                    .opacity(slideOpacity)
                }
            }
        }
        .padding(.horizontal, 4)
        .frame(height: scale.h(112), alignment: .bottom)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(CareerStoryTheme.Bookshelf.shelfBoard)
                .frame(height: 4)
        }
    }

    private func slipNote(stats: CollectionStatistics) -> some View {
        let doingCount = stats.statusCounts[.doing] ?? 0
        return VStack(spacing: 8) {
            if let longest = stats.longestBookSeries {
                HStack {
                    Text("最长的一套")
                        .font(CareerStoryTheme.Fonts.bookshelfSlipLabel)
                        .foregroundStyle(CareerStoryTheme.Bookshelf.oliveInk)
                    Spacer(minLength: 12)
                    Text("\(longest.subject.displayName)  \(String(longest.volumes)) 卷")
                        .font(CareerStoryTheme.Fonts.bookshelfSlipValue)
                        .foregroundStyle(CareerStoryTheme.Bookshelf.ink)
                        .lineLimit(1)
                }
            }
            HStack {
                Text("正在读")
                    .font(CareerStoryTheme.Fonts.bookshelfSlipLabel)
                    .foregroundStyle(CareerStoryTheme.Bookshelf.oliveInk)
                Spacer(minLength: 12)
                Text("\(CareerStoryPresentation.formatCount(doingCount)) 本")
                    .font(CareerStoryTheme.Fonts.bookshelfSlipValue)
                    .foregroundStyle(CareerStoryTheme.Bookshelf.ink)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(CareerStoryTheme.Bookshelf.slip)
        )
    }
}

#if DEBUG
#Preview("书架 书籍") {
    BookshelfChapter(context: CareerStoryFixtures.makeContext(domain: .book, phase: .settled))
}
#endif
