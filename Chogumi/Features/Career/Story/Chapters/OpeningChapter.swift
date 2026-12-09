import ChogumiModel
import ChogumiUI
import SwiftUI

/// 01 片头 — Midnight Flyer（按内容域切换海报墙 / 书脊墙 / 黑胶封套墙 / 卡带墙 + 底部 6 域玻璃切换条）。
struct OpeningChapter: View {
    let context: CareerStoryChapterContext

    private var wallKind: WallKind {
        switch context.domain {
        case .book: .spine
        case .music: .sleeve
        case .game: .cart
        case .all, .anime, .real: .poster
        }
    }

    private enum WallKind {
        case poster
        case spine
        case sleeve
        case cart
    }

    var body: some View {
        GeometryReader { proxy in
            let scale = CareerStoryScale(size: proxy.size)
            let elapsed = context.effectiveElapsed
            let wallIn = StoryMotionMath.eased(elapsed: elapsed, delay: 0, duration: 1.6, curve: .easeOutSmooth)
            let wallBlur = context.isSettledOrReduced ? 0.0 : 14.0 * (1.0 - wallIn)
            let wallScale = context.isSettledOrReduced ? 1.0 : 1.0 + 0.25 * (1.0 - wallIn)
            let wallOpacity = context.isSettledOrReduced ? 1.0 : min(1.0, wallIn * 1.25)

            ZStack(alignment: .bottomLeading) {
                CareerStoryTheme.Opening.background

                wallView(scale: scale, loopTime: context.shouldAnimateLoops ? elapsed : 0)
                    .scaleEffect(wallScale)
                    .blur(radius: wallBlur)
                    .opacity(wallOpacity)
                    .accessibilityHidden(true)

                // 自下而上黑色渐隐遮罩（0–30% 纯黑、46% 86%、70% 20%、100% 55%）
                LinearGradient(
                    stops: [
                        .init(color: CareerStoryTheme.Opening.background.opacity(0.55), location: 0.0),
                        .init(color: CareerStoryTheme.Opening.background.opacity(0.20), location: 0.30),
                        .init(color: CareerStoryTheme.Opening.background.opacity(0.86), location: 0.54),
                        .init(color: CareerStoryTheme.Opening.background, location: 0.70),
                        .init(color: CareerStoryTheme.Opening.background, location: 1.0),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .allowsHitTesting(false)
                .accessibilityHidden(true)

                // 文字块（左 28pt、右 28pt、底边距屏幕底 156pt，高出内容域切换条顶边 70pt）
                textBlock(elapsed: elapsed)
                    .padding(.horizontal, 28)
                    .padding(.bottom, showsSwitcher ? 156 : 86)

                // 底部内容域切换条（多域有收藏时展示）
                if showsSwitcher {
                    domainSwitcherBar
                        .padding(.horizontal, 24)
                        .padding(.bottom, 34)
                        .storyFadeUp(elapsed: elapsed, delay: 1.4, duration: 0.6)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
        .ignoresSafeArea()
    }

    private var showsSwitcher: Bool {
        !context.isShareExport && CareerStoryPlanner.showsDomainSwitcher(in: context.statistics)
    }

    @ViewBuilder
    private func textBlock(elapsed: Double) -> some View {
        let stats = context.stats
        let copy = context.domainCopy
        let ownerLine = CareerStoryPresentation.openingOwnerPrefix(
            isSelf: context.isSelf,
            displayName: context.displayName
        )

        VStack(alignment: .leading, spacing: 0) {
            if let span = stats.careerSpan {
                Text(span.yearRangeText)
                    .font(CareerStoryTheme.Fonts.openingRange)
                    .tracking(1.0)
                    .foregroundStyle(CareerStoryTheme.Opening.secondary)
                    .storyFadeUp(elapsed: elapsed, delay: 0.4, duration: 0.9)
            }

            VStack(alignment: .leading, spacing: 2) {
                StoryRevealLine(elapsed: elapsed, delay: 0.55, duration: 1.0) {
                    Text(ownerLine)
                        .font(CareerStoryTheme.Fonts.openingTitle)
                        .tracking(-1.5)
                        .foregroundStyle(CareerStoryTheme.Opening.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                StoryRevealLine(elapsed: elapsed, delay: 0.68, duration: 1.0) {
                    Text(copy.storyTitle)
                        .font(CareerStoryTheme.Fonts.openingTitle)
                        .tracking(-1.5)
                        .foregroundStyle(CareerStoryTheme.Opening.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
            .padding(.top, 14)

            summaryLine(stats: stats, copy: copy)
                .padding(.top, 18)
                .storyFadeUp(elapsed: elapsed, delay: 0.95, duration: 0.9)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func summaryLine(stats: CollectionStatistics, copy: CareerStoryDomainCopy) -> some View {
        let totalText = CareerStoryPresentation.formatCount(stats.totalCount)
        let nounText = "\(copy.unit)\(copy.noun)"
        if let span = stats.careerSpan {
            let daysText = CareerStoryPresentation.formatCount(span.days)
            return Text("\(Text(daysText).font(CareerStoryTheme.Fonts.openingSubBold).foregroundStyle(CareerStoryTheme.Opening.ink)) 天里，\(Text(totalText).font(CareerStoryTheme.Fonts.openingSubBold).foregroundStyle(CareerStoryTheme.Opening.ink)) \(nounText)进了收藏夹。")
                .font(CareerStoryTheme.Fonts.openingSub)
                .foregroundStyle(CareerStoryTheme.Opening.secondary)
                .lineSpacing(6)
        }
        return Text("\(Text(totalText).font(CareerStoryTheme.Fonts.openingSubBold).foregroundStyle(CareerStoryTheme.Opening.ink)) \(nounText)进了收藏夹。")
            .font(CareerStoryTheme.Fonts.openingSub)
            .foregroundStyle(CareerStoryTheme.Opening.secondary)
            .lineSpacing(6)
    }

    // MARK: - 四种内容域封面墙

    @ViewBuilder
    private func wallView(scale: CareerStoryScale, loopTime: Double) -> some View {
        switch wallKind {
        case .poster:
            posterWall(scale: scale, loopTime: loopTime)
        case .spine:
            bookSpineWall(scale: scale, loopTime: loopTime)
        case .sleeve:
            vinylSleeveWall(scale: scale, loopTime: loopTime)
        case .cart:
            gameCartWall(scale: scale, loopTime: loopTime)
        }
    }

    private func posterWall(scale: CareerStoryScale, loopTime: Double) -> some View {
        let covers = resolvedCovers
        let fewCovers = covers.count < 8
        let colCount = fewCovers ? 2 : 4
        let speedScale = fewCovers ? 0.5 : 1.0
        let wallWidth = scale.w(560)
        let gap: CGFloat = 12
        let colWidth = (wallWidth - gap * CGFloat(colCount - 1)) / CGFloat(colCount)
        let itemHeight = colWidth * (4.0 / 3.0)
        let itemsPerHalf = 8
        let halfHeight = CGFloat(itemsPerHalf) * (itemHeight + gap)

        return HStack(alignment: .top, spacing: gap) {
            ForEach(0..<colCount, id: \.self) { col in
                let isEven = col % 2 == 1
                let period = (isEven ? 54.0 : 46.0) / speedScale
                let progress = (loopTime / period).truncatingRemainder(dividingBy: 1.0)
                let yOffset: CGFloat = isEven
                    ? -halfHeight * CGFloat(1.0 - progress)
                    : -halfHeight * CGFloat(progress)

                VStack(spacing: gap) {
                    ForEach(0..<(itemsPerHalf * 2), id: \.self) { row in
                        let idx = (col * itemsPerHalf + (row % itemsPerHalf) + col)
                        let subject = covers.isEmpty ? nil : covers[idx % covers.count]
                        CareerStoryCover(
                            rawURL: subject?.coverURL,
                            aspectRatio: 3.0 / 4.0,
                            cornerRadius: 10,
                            forceFill: false,
                            maxPixelSize: 320,
                            preloadedCovers: context.preloadedCovers
                        )
                        .frame(width: colWidth, height: itemHeight)
                    }
                }
                .offset(y: yOffset)
            }
        }
        .frame(width: wallWidth, alignment: .topLeading)
        .rotationEffect(.degrees(-13))
        .position(x: scale.x(210), y: scale.y(440))
    }

    private func bookSpineWall(scale: CareerStoryScale, loopTime: Double) -> some View {
        let covers = resolvedCovers
        let palette = CareerStoryTheme.Opening.spinePalette

        return VStack(alignment: .leading, spacing: 22) {
            ForEach(0..<6, id: \.self) { row in
                let isRev = row % 2 == 1
                let period = isRev ? 70.0 : 60.0
                let progress = (loopTime / period).truncatingRemainder(dividingBy: 1.0)
                let cycleWidth: CGFloat = 920
                let xOffset: CGFloat = isRev
                    ? -cycleWidth * CGFloat(1.0 - progress)
                    : -cycleWidth * CGFloat(progress)

                HStack(alignment: .bottom, spacing: 4) {
                    ForEach(0..<36, id: \.self) { idx in
                        let j = idx % 18
                        let n = row * 18 + j
                        let width = CGFloat(26 + ((n * 37) % 22))
                        let height = CGFloat(150 + ((n * 53) % 46))
                        let subject = covers.isEmpty ? nil : covers[n % covers.count]
                        let isFaceOut = (j % 7 == 3)

                        if isFaceOut {
                            CareerStoryCover(
                                rawURL: subject?.coverURL,
                                aspectRatio: nil,
                                cornerRadius: 4,
                                forceFill: true,
                                maxPixelSize: 280,
                                preloadedCovers: context.preloadedCovers
                            )
                            .frame(width: 110, height: height + 14)
                        } else {
                            bookSpineItem(
                                title: subject?.displayName ?? "书籍",
                                color: palette[n % palette.count],
                                width: width,
                                height: height
                            )
                        }
                    }
                }
                .padding(.bottom, 2)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(CareerStoryTheme.Opening.shelfRail)
                        .frame(height: 3)
                }
                .offset(x: xOffset)
            }
        }
        .rotationEffect(.degrees(-6))
        .position(x: scale.x(380), y: scale.y(490))
    }

    private func bookSpineItem(title: String, color: Color, width: CGFloat, height: CGFloat) -> some View {
        let chars = Array(title.prefix(10))
        return ZStack {
            UnevenRoundedRectangle(
                topLeadingRadius: 3,
                bottomLeadingRadius: 1,
                bottomTrailingRadius: 1,
                topTrailingRadius: 3,
                style: .continuous
            )
            .fill(color)
            .overlay(alignment: .leading) {
                Rectangle()
                    .fill(CareerStoryTheme.Opening.ink.opacity(0.12))
                    .frame(width: 2)
            }
            .overlay(alignment: .trailing) {
                Rectangle()
                    .fill(CareerStoryTheme.Opening.background.opacity(0.25))
                    .frame(width: 2)
            }

            VStack(spacing: 1) {
                ForEach(Array(chars.enumerated()), id: \.offset) { _, ch in
                    Text(String(ch))
                        .font(CareerStoryTheme.Fonts.openingSpine)
                        .foregroundStyle(CareerStoryTheme.Opening.ink.opacity(0.82))
                }
            }
            .padding(.vertical, 8)
            .frame(maxHeight: height * 0.86)
            .clipped()
        }
        .frame(width: width, height: height)
    }

    private func vinylSleeveWall(scale: CareerStoryScale, loopTime: Double) -> some View {
        let covers = resolvedCovers
        let wallWidth = scale.w(540)
        let gap: CGFloat = 16
        let colCount = 3
        let colWidth = (wallWidth - gap * CGFloat(colCount - 1)) / CGFloat(colCount)
        let itemHeight = colWidth * 0.92
        let itemsPerHalf = 6
        let halfHeight = CGFloat(itemsPerHalf) * (itemHeight + gap)

        return HStack(alignment: .top, spacing: gap) {
            ForEach(0..<colCount, id: \.self) { col in
                let isEven = col % 2 == 1
                let period = isEven ? 54.0 : 46.0
                let progress = (loopTime / period).truncatingRemainder(dividingBy: 1.0)
                let yOffset: CGFloat = isEven
                    ? -halfHeight * CGFloat(1.0 - progress)
                    : -halfHeight * CGFloat(progress)

                VStack(spacing: gap) {
                    ForEach(0..<(itemsPerHalf * 2), id: \.self) { row in
                        let idx = col * itemsPerHalf + (row % itemsPerHalf) + col
                        let subject = covers.isEmpty ? nil : covers[idx % covers.count]
                        vinylSleeveTile(rawURL: subject?.coverURL, width: colWidth, height: itemHeight)
                    }
                }
                .offset(y: yOffset)
            }
        }
        .frame(width: wallWidth, alignment: .topLeading)
        .rotationEffect(.degrees(-13))
        .position(x: scale.x(220), y: scale.y(440))
    }

    private func vinylSleeveTile(rawURL: String?, width: CGFloat, height: CGFloat) -> some View {
        let sleeveSize = width * 0.82
        let discSize = width * 0.76
        return ZStack(alignment: .leading) {
            // 右侧探出的黑胶唱片
            Canvas { ctx, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let maxR = min(size.width, size.height) / 2
                ctx.fill(
                    Path(ellipseIn: CGRect(x: 0, y: 0, width: size.width, height: size.height)),
                    with: .color(CareerStoryTheme.Opening.vinylGrooveDark)
                )
                var r: CGFloat = maxR - 2
                var toggle = false
                while r > maxR * 0.24 {
                    let rect = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
                    ctx.stroke(
                        Path(ellipseIn: rect),
                        with: .color(toggle ? CareerStoryTheme.Opening.vinylGrooveLight : CareerStoryTheme.Opening.vinylGrooveDark),
                        lineWidth: 2
                    )
                    r -= 3
                    toggle.toggle()
                }
                let rimRect = CGRect(x: 3, y: 3, width: size.width - 6, height: size.height - 6)
                ctx.stroke(Path(ellipseIn: rimRect), with: .color(CareerStoryTheme.Opening.vinylRim), lineWidth: 5)
                let centerR = maxR * 0.24
                ctx.fill(
                    Path(ellipseIn: CGRect(x: center.x - centerR, y: center.y - centerR, width: centerR * 2, height: centerR * 2)),
                    with: .color(CareerStoryTheme.Opening.vinylCenter)
                )
            }
            .frame(width: discSize, height: discSize)
            .overlay {
                Circle().strokeBorder(CareerStoryTheme.coverHairlineBorder, lineWidth: 1)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)

            // 方形专辑封套
            CareerStoryCover(
                rawURL: rawURL,
                aspectRatio: 1.0,
                cornerRadius: 4,
                forceFill: true,
                maxPixelSize: 320,
                preloadedCovers: context.preloadedCovers
            )
            .frame(width: sleeveSize, height: sleeveSize)
            .shadow(color: CareerStoryTheme.Opening.background.opacity(0.6), radius: 12, x: 0, y: 10)
        }
        .frame(width: width, height: height)
    }

    private func gameCartWall(scale: CareerStoryScale, loopTime: Double) -> some View {
        let covers = resolvedCovers
        let wallWidth = scale.w(560)
        let gap: CGFloat = 14
        let colCount = 4
        let colWidth = (wallWidth - gap * CGFloat(colCount - 1)) / CGFloat(colCount)
        let itemHeight = colWidth * (4.0 / 3.0)
        let itemsPerHalf = 7
        let halfHeight = CGFloat(itemsPerHalf) * (itemHeight + gap)

        return HStack(alignment: .top, spacing: gap) {
            ForEach(0..<colCount, id: \.self) { col in
                let isEven = col % 2 == 1
                let period = isEven ? 54.0 : 46.0
                let progress = (loopTime / period).truncatingRemainder(dividingBy: 1.0)
                let yOffset: CGFloat = isEven
                    ? -halfHeight * CGFloat(1.0 - progress)
                    : -halfHeight * CGFloat(progress)

                VStack(spacing: gap) {
                    ForEach(0..<(itemsPerHalf * 2), id: \.self) { row in
                        let idx = col * itemsPerHalf + (row % itemsPerHalf) + col
                        let subject = covers.isEmpty ? nil : covers[idx % covers.count]
                        gameCartridgeTile(rawURL: subject?.coverURL, width: colWidth, height: itemHeight)
                    }
                }
                .offset(y: yOffset)
            }
        }
        .frame(width: wallWidth, alignment: .topLeading)
        .rotationEffect(.degrees(-13))
        .position(x: scale.x(210), y: scale.y(440))
    }

    private func gameCartridgeTile(rawURL: String?, width: CGFloat, height: CGFloat) -> some View {
        let shellShape = UnevenRoundedRectangle(
            topLeadingRadius: 10,
            bottomLeadingRadius: 14,
            bottomTrailingRadius: 14,
            topTrailingRadius: 10,
            style: .continuous
        )
        return ZStack(alignment: .top) {
            shellShape
                .fill(
                    LinearGradient(
                        colors: [CareerStoryTheme.Opening.cartTop, CareerStoryTheme.Opening.cartBottom],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay {
                    shellShape.strokeBorder(CareerStoryTheme.coverHairlineBorder, lineWidth: 0.75)
                }

            Capsule()
                .fill(CareerStoryTheme.Opening.cartNotch)
                .frame(width: width * 0.40, height: 5)
                .padding(.top, 5)

            CareerStoryCover(
                rawURL: rawURL,
                aspectRatio: nil,
                cornerRadius: 6,
                forceFill: false,
                maxPixelSize: 280,
                preloadedCovers: context.preloadedCovers
            )
            .padding(.top, 16)
            .padding(.horizontal, 10)
            .padding(.bottom, 22)
        }
        .frame(width: width, height: height)
    }

    // MARK: - 底部 6 内容域液态玻璃切换条

    private var domainSwitcherBar: some View {
        GlassEffectContainer(spacing: 4) {
            HStack(spacing: 0) {
                ForEach(CareerStoryDomain.allCases) { item in
                    let isEnabled = CareerStoryPlanner.isDomainEnabled(item, in: context.statistics)
                    let isSelected = item == context.domain
                    let copy = CareerStoryDomainCopy.of(item)

                    Button {
                        if isEnabled, !isSelected {
                            context.onSelectDomain(item)
                        }
                    } label: {
                        Image(systemName: copy.symbolName)
                            .font(CareerStoryTheme.Fonts.openingDomainIcon)
                            .foregroundStyle(
                                isSelected
                                    ? CareerStoryTheme.Opening.ink
                                    : CareerStoryTheme.Opening.secondary.opacity(isEnabled ? 1.0 : 0.35)
                            )
                            .frame(width: 48, height: 44)
                            .background {
                                if isSelected {
                                    Capsule()
                                        .fill(CareerStoryTheme.Opening.domainSelectedFill)
                                }
                            }
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(copy.name)
                    .accessibilityHint(isEnabled ? "" : "暂无收藏")
                    .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                }
            }
            .padding(4)
            .frame(height: 52)
            .background(
                Capsule().fill(CareerStoryTheme.Opening.domainBarFill)
            )
            .overlay(
                Capsule().strokeBorder(CareerStoryTheme.Opening.domainBarStroke, lineWidth: 0.5)
            )
            .glassEffect(.regular.tint(CareerStoryTheme.Opening.background.opacity(0.65)).interactive(), in: .capsule)
        }
        .environment(\.colorScheme, .dark)
    }

    private var resolvedCovers: [SubjectBo] {
        let picks = context.stats.coverPicks
        if !picks.isEmpty { return picks }
        return context.statistics.overall.coverPicks
    }
}

#if DEBUG
#Preview("01 片头 全部") {
    OpeningChapter(context: CareerStoryFixtures.makeContext(domain: .all, phase: .settled))
}

#Preview("01 片头 书籍") {
    OpeningChapter(context: CareerStoryFixtures.makeContext(domain: .book, phase: .settled))
}

#Preview("01 片头 音乐") {
    OpeningChapter(context: CareerStoryFixtures.makeContext(domain: .music, phase: .settled))
}

#Preview("01 片头 游戏") {
    OpeningChapter(context: CareerStoryFixtures.makeContext(domain: .game, phase: .settled))
}
#endif
