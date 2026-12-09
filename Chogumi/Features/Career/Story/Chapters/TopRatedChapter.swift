import ChogumiModel
import ChogumiUI
import SwiftUI

/// 08 满分之作 · 风格锚点 Garnet Easel
struct TopRatedChapter: View {
    let context: CareerStoryChapterContext

    private var stats: CollectionStatistics { context.stats }
    private var copy: CareerStoryDomainCopy { context.domainCopy }

    var body: some View {
        GeometryReader { proxy in
            let scale = CareerStoryScale(size: proxy.size)
            let t = context.effectiveElapsed
            let hero = stats.topRated.first
            let minis = Array(stats.topRated.dropFirst().prefix(4))

            garnetWallBackground(scale: scale, size: proxy.size)
                .overlay(alignment: .top) {
                    if let hero {
                        heroFrame(hero: hero, scale: scale, elapsed: t)
                            .padding(.top, scale.h(126))
                    }
                }
                .overlay(alignment: .top) {
                    if let hero {
                        plaqueView(title: hero.subject.displayName, elapsed: t)
                            .padding(.top, scale.h(478))
                    }
                }
                .overlay(alignment: .top) {
                    titleBlock(hero: hero, scale: scale, elapsed: t)
                        .padding(.top, scale.h(552))
                }
                .overlay(alignment: .bottom) {
                    if !minis.isEmpty {
                        miniFramesRow(minis: minis, width: proxy.size.width, elapsed: t)
                            .padding(.horizontal, 24)
                            .padding(.bottom, 42)
                    }
                }
                .overlay {
                    let darkOpacity = flickerDarkOpacity(elapsed: t)
                    if darkOpacity > 0.001 {
                        CareerStoryTheme.TopRated.darkOverlay
                            .opacity(darkOpacity)
                            .allowsHitTesting(false)
                    }
                }
                .clipped()
        }
        .ignoresSafeArea()
    }

    // MARK: - 展墙底纹与顶灯光锥

    private func garnetWallBackground(scale: CareerStoryScale, size: CGSize) -> some View {
        RadialGradient(
            stops: [
                .init(color: CareerStoryTheme.TopRated.wallLight, location: 0.0),
                .init(color: CareerStoryTheme.TopRated.wallMid, location: 0.45),
                .init(color: CareerStoryTheme.TopRated.wallDark, location: 1.0),
            ],
            center: UnitPoint(x: 0.5, y: 0.35),
            startRadius: 0,
            endRadius: max(size.width, size.height) * 0.82
        )
        .overlay {
            Canvas { ctx, canvasSize in
                var x: CGFloat = 0
                let stripeColor = CareerStoryTheme.TopRated.wallStripe
                while x < canvasSize.width {
                    ctx.fill(
                        Path(CGRect(x: x, y: 0, width: 2, height: canvasSize.height)),
                        with: .color(stripeColor)
                    )
                    x += 7
                }
            }
            .allowsHitTesting(false)
        }
        .overlay(alignment: .top) {
            SpotlightConeShape()
                .fill(
                    RadialGradient(
                        colors: [CareerStoryTheme.TopRated.coneWarm, Color.clear],
                        center: UnitPoint(x: 0.5, y: 0.0),
                        startRadius: 0,
                        endRadius: scale.h(450)
                    )
                )
                .frame(width: scale.w(520), height: scale.h(640))
                .offset(y: -40)
                .blendMode(.screen)
                .allowsHitTesting(false)
        }
    }

    // MARK: - 中央古金主画框（摆锤落位）

    private func heroFrame(hero: RatedSubject, scale: CareerStoryScale, elapsed: Double) -> some View {
        let motion = heroPendulumMotion(elapsed: elapsed)
        let frameWidth = scale.w(200)

        return CareerStoryCover(
            rawURL: hero.subject.coverURL,
            aspectRatio: 3.0 / 4.0,
            cornerRadius: 0,
            showsInnerHairline: false,
            preloadedCovers: context.preloadedCovers
        )
        .padding(8)
        .background(CareerStoryTheme.TopRated.mat)
        .padding(9)
        .background(
            LinearGradient(
                stops: [
                    .init(color: CareerStoryTheme.TopRated.goldLight, location: 0.0),
                    .init(color: CareerStoryTheme.TopRated.gold, location: 0.40),
                    .init(color: CareerStoryTheme.TopRated.goldDark, location: 1.0),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .overlay {
            Rectangle()
                .strokeBorder(CareerStoryTheme.TopRated.frameHighlight, lineWidth: 1)
        }
        .frame(width: frameWidth)
        .shadow(color: CareerStoryTheme.TopRated.heroShadow, radius: 25, x: 0, y: 30)
        .rotationEffect(.degrees(motion.angle), anchor: UnitPoint(x: 0.5, y: -0.22))
        .offset(y: motion.offsetY)
    }

    // MARK: - 铜边黑色铭牌

    private func plaqueView(title: String, elapsed: Double) -> some View {
        let opacity = StoryMotionMath.linearProgress(elapsed: elapsed, delay: 2.6, duration: 0.8)

        return VStack(spacing: 4) {
            Text("第一号藏品")
                .font(CareerStoryTheme.Fonts.topPlaqueTag)
                .tracking(2.4)
                .foregroundStyle(CareerStoryTheme.TopRated.gold)

            Text(title)
                .font(CareerStoryTheme.Fonts.topPlaqueTitle)
                .foregroundStyle(CareerStoryTheme.TopRated.white)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 20)
        .frame(minWidth: 170)
        .background(CareerStoryTheme.TopRated.plaque)
        .overlay {
            Rectangle()
                .strokeBorder(CareerStoryTheme.TopRated.gold, lineWidth: 1)
        }
        .padding(.horizontal, 24)
        .opacity(opacity)
    }

    // MARK: - 标题与副行

    private func titleBlock(hero: RatedSubject?, scale: CareerStoryScale, elapsed: Double) -> some View {
        let fullCount = stats.scoreCounts[10] ?? 0
        let owner = context.isSelf
            ? "你的"
            : "\(CareerStoryPresentation.subjectPronoun(isSelf: false, displayName: context.displayName))的"
        let maxScore = hero?.score ?? 9
        let nounText = context.domain == .all ? "作品" : copy.noun

        let subline: String = if fullCount > 0 {
            "打出 10 分的\(nounText)一共 \(CareerStoryPresentation.formatCount(fullCount)) \(copy.unit)"
        } else {
            "还没有打过 10 分，最高是 \(String(maxScore)) 分"
        }

        let accentText = Text(fullCount > 0 ? "满分" : "最高分")
            .font(CareerStoryTheme.Fonts.topTitleItalic)
            .foregroundStyle(CareerStoryTheme.TopRated.gold)

        return VStack(spacing: 10) {
            Text("\(owner)\(accentText)之作")
                .font(CareerStoryTheme.Fonts.topTitle)
                .foregroundStyle(CareerStoryTheme.TopRated.white)
                .tracking(-0.3)

            Text(subline)
                .font(CareerStoryTheme.Fonts.topSub)
                .foregroundStyle(CareerStoryTheme.TopRated.secondary)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 24)
        .storyFadeUp(elapsed: elapsed, delay: 2.8, duration: 0.8)
    }

    // MARK: - 底部 2–5 名小画框

    private func miniFramesRow(minis: [RatedSubject], width: CGFloat, elapsed: Double) -> some View {
        let spacing: CGFloat = 14
        let itemWidth = max(56, (width - 48 - spacing * 3) / 4)

        return HStack(spacing: spacing) {
            ForEach(Array(minis.enumerated()), id: \.offset) { idx, item in
                let raw = StoryMotionMath.linearProgress(
                    elapsed: elapsed,
                    delay: 3.0 + Double(idx) * 0.12,
                    duration: 0.9
                )
                let p = StoryCubicBezier.springHang.value(at: raw)

                VStack(spacing: 8) {
                    CareerStoryCover(
                        rawURL: item.subject.coverURL,
                        aspectRatio: 3.0 / 4.0,
                        cornerRadius: 0,
                        showsInnerHairline: false,
                        preloadedCovers: context.preloadedCovers
                    )
                    .padding(4)
                    .background(
                        LinearGradient(
                            colors: [CareerStoryTheme.TopRated.goldLight, CareerStoryTheme.TopRated.goldDark],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .shadow(color: CareerStoryTheme.TopRated.miniShadow, radius: 9, x: 0, y: 10)

                    Text("\(String(item.score)) 分")
                        .font(CareerStoryTheme.Fonts.topMiniScore)
                        .foregroundStyle(CareerStoryTheme.TopRated.gold)
                }
                .frame(width: itemWidth)
                .opacity(min(1, raw * 2.0))
                .offset(y: -30 * CGFloat(1.0 - p))
                .rotationEffect(.degrees(6.0 * (1.0 - p)), anchor: UnitPoint(x: 0.5, y: -0.2))
            }
        }
    }

    // MARK: - 阶梯灯管闪烁与摆锤衰减数学

    private func flickerDarkOpacity(elapsed: Double) -> Double {
        if context.isSettledOrReduced { return 0 }
        let p = StoryMotionMath.linearProgress(elapsed: elapsed, delay: 0.1, duration: 1.1)
        if elapsed < 0.1 { return 1.0 }
        if p < 0.18 { return 1.0 }
        if p < 0.26 { return 0.4 }
        if p < 0.40 { return 0.95 }
        if p < 0.48 { return 0.25 }
        if p < 0.60 { return 0.7 }
        return 0.0
    }

    private func heroPendulumMotion(elapsed: Double) -> (offsetY: CGFloat, angle: Double) {
        if context.isSettledOrReduced { return (0, 0) }
        let raw = StoryMotionMath.linearProgress(elapsed: elapsed, delay: 0.9, duration: 2.2)
        if raw <= 0 { return (-520, 0) }
        if raw >= 1 { return (0, 0) }

        let keyframes: [(t: Double, y: CGFloat, deg: Double)] = [
            (0.00, -520, 0.0),
            (0.30, 0, 5.0),
            (0.48, 0, -3.4),
            (0.64, 0, 2.0),
            (0.78, 0, -1.0),
            (0.90, 0, 0.4),
            (1.00, 0, 0.0),
        ]
        for idx in 0..<(keyframes.count - 1) {
            let a = keyframes[idx]
            let b = keyframes[idx + 1]
            if raw >= a.t && raw <= b.t {
                let local = (raw - a.t) / max(0.0001, b.t - a.t)
                let eased = StoryCubicBezier.easeInOut.value(at: local)
                return (
                    StoryMotionMath.lerpCG(a.y, b.y, eased),
                    StoryMotionMath.lerp(a.deg, b.deg, eased)
                )
            }
        }
        return (0, 0)
    }
}

private nonisolated struct SpotlightConeShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + rect.width * 0.42, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.58, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

#if DEBUG
#Preview("08 满分之作 · 全部") {
    TopRatedChapter(context: CareerStoryFixtures.makeContext(domain: .all, phase: .settled))
}

#Preview("08 满分之作 · 音乐（方封）") {
    TopRatedChapter(context: CareerStoryFixtures.makeContext(domain: .music, phase: .settled))
}
#endif
