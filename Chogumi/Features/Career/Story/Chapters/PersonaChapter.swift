import ChogumiModel
import ChogumiUI
import SwiftUI

/// 13 生涯画像 · 风格锚点 Cranberry Seal
struct PersonaChapter: View {
    let context: CareerStoryChapterContext

    private var stats: CollectionStatistics { context.stats }
    private var copy: CareerStoryDomainCopy { context.domainCopy }

    private var persona: CareerPersona {
        CareerStoryPlanner.persona(
            for: context.domain,
            statistics: context.statistics,
            publicRatings: context.publicRatings
        )
    }

    private var personaTitle: String {
        CareerCardPresentation.personaText(persona)
    }

    var body: some View {
        GeometryReader { proxy in
            let scale = CareerStoryScale(size: proxy.size)
            let t = context.effectiveElapsed
            let sheetTop = scale.h(300)
            let sealCenterY = scale.h(302)

            CareerStoryTheme.Persona.jacket
                .overlay(alignment: .top) {
                    jacketBand(scale: scale, width: proxy.size.width, elapsed: t)
                }
                .overlay(alignment: .top) {
                    whiteSheet(
                        top: sheetTop,
                        height: max(300, proxy.size.height - sheetTop),
                        scale: scale,
                        elapsed: t
                    )
                    .padding(.top, sheetTop)
                }
                .overlay {
                    inkRipple(
                        centerX: proxy.size.width / 2,
                        centerY: sealCenterY,
                        scale: scale,
                        elapsed: t
                    )
                }
                .overlay {
                    waxSeal(
                        centerX: proxy.size.width / 2,
                        centerY: sealCenterY,
                        scale: scale,
                        elapsed: t
                    )
                }
                .overlay(alignment: .bottom) {
                    if !context.isShareExport {
                        actionButtons(elapsed: t)
                            .padding(.horizontal, 28)
                            .padding(.bottom, max(20, scale.h(40)))
                    }
                }
                .clipped()
        }
        .ignoresSafeArea()
    }

    // MARK: - 顶部蔓越莓护封与漂移封面

    private func jacketBand(scale: CareerStoryScale, width: CGFloat, elapsed: Double) -> some View {
        let bandHeight = scale.h(330)
        let pool = stats.coverPicks.isEmpty ? stats.topRated.map(\.subject) : stats.coverPicks
        let driftOffset: CGFloat = context.shouldAnimateLoops
            ? -180.0 * CGFloat((elapsed / 22.0).truncatingRemainder(dividingBy: 1.0))
            : 0

        return RadialGradient(
            stops: [
                .init(color: CareerStoryTheme.Persona.jacketLight, location: 0.0),
                .init(color: CareerStoryTheme.Persona.jacket, location: 0.50),
                .init(color: CareerStoryTheme.Persona.jacketDark, location: 1.0),
            ],
            center: UnitPoint(x: 0.3, y: 0.0),
            startRadius: 0,
            endRadius: max(width, bandHeight) * 1.15
        )
        .overlay(alignment: .topLeading) {
            if !pool.isEmpty {
                HStack(spacing: 10) {
                    ForEach(0..<14, id: \.self) { idx in
                        let subject = pool[idx % pool.count]
                        CareerStoryCover(
                            rawURL: subject.coverURL,
                            aspectRatio: 3.0 / 4.0,
                            cornerRadius: 8,
                            forceFill: true,
                            showsInnerHairline: false,
                            maxPixelSize: 220,
                            preloadedCovers: context.preloadedCovers
                        )
                        .frame(width: 78)
                    }
                }
                .opacity(0.33)
                .blendMode(.luminosity)
                .rotationEffect(.degrees(-8))
                .offset(x: -30 + driftOffset, y: scale.h(120))
            }
        }
        .compositingGroup()
        .frame(width: width, height: bandHeight)
        .clipped()
    }

    // MARK: - 白色圆肩书页（升起 + 印章震动）

    private func whiteSheet(
        top: CGFloat,
        height: CGFloat,
        scale: CareerStoryScale,
        elapsed: Double
    ) -> some View {
        let riseProgress = StoryMotionMath.eased(elapsed: elapsed, delay: 0.2, duration: 0.9, curve: .easeOutSheet)
        let riseOffset = height * CGFloat(1.0 - riseProgress)
        let thudOffset = sheetThudOffset(elapsed: elapsed)
        let ownerLabel = context.isSelf
            ? (context.handleText.isEmpty ? context.displayName : context.handleText)
            : CareerStoryPresentation.subjectPronoun(isSelf: false, displayName: context.displayName)
        let domainPrefix = context.domain == .all ? "" : copy.name
        let triCells = CareerStoryPresentation.personaTriStats(domain: context.domain, statistics: context.statistics)
        let favorites = Array(stats.topRated.prefix(5).map(\.subject))
        let displayFavs = favorites.isEmpty ? Array(stats.coverPicks.prefix(5)) : favorites
        let favTitle = displayFavs.count >= 5
            ? "最高分的五\(copy.unit)"
            : "最高分的 \(String(displayFavs.count)) \(copy.unit)"

        return UnevenRoundedRectangle(
            topLeadingRadius: 32,
            bottomLeadingRadius: 0,
            bottomTrailingRadius: 0,
            topTrailingRadius: 32,
            style: .continuous
        )
        .fill(CareerStoryTheme.Persona.sheet)
        .overlay(alignment: .top) {
            VStack(spacing: 0) {
                VStack(spacing: 0) {
                    Text("\(ownerLabel) 的\(domainPrefix)生涯画像")
                        .font(CareerStoryTheme.Fonts.personaWho)
                        .tracking(0.3)
                        .foregroundStyle(CareerStoryTheme.Persona.secondary)

                    Text(personaTitle)
                        .font(CareerStoryTheme.Fonts.personaHeadline)
                        .tracking(-0.4)
                        .foregroundStyle(CareerStoryTheme.Persona.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .padding(.top, 6)

                    likesTextView
                        .padding(.top, 8)
                }
                .multilineTextAlignment(.center)
                .storyFadeUp(elapsed: elapsed, delay: 2.0, duration: 0.7)

                // 三格核心数字
                HStack(spacing: 0) {
                    ForEach(Array(triCells.enumerated()), id: \.element.id) { idx, cell in
                        VStack(spacing: 3) {
                            Text(cell.value)
                                .font(CareerStoryTheme.Fonts.personaTriValue)
                                .tracking(-0.6)
                                .foregroundStyle(CareerStoryTheme.Persona.ink)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)

                            Text(cell.label)
                                .font(CareerStoryTheme.Fonts.personaTriLabel)
                                .foregroundStyle(CareerStoryTheme.Persona.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .overlay(alignment: .leading) {
                            if idx > 0 {
                                Rectangle()
                                    .fill(CareerStoryTheme.Persona.divider)
                                    .frame(width: 1)
                            }
                        }
                    }
                }
                .overlay(alignment: .top) {
                    Rectangle().fill(CareerStoryTheme.Persona.divider).frame(height: 1)
                }
                .overlay(alignment: .bottom) {
                    Rectangle().fill(CareerStoryTheme.Persona.divider).frame(height: 1)
                }
                .padding(.top, scale.h(26))
                .storyFadeUp(elapsed: elapsed, delay: 2.2, duration: 0.7)

                if !displayFavs.isEmpty {
                    Text(favTitle)
                        .font(CareerStoryTheme.Fonts.personaFavCap)
                        .foregroundStyle(CareerStoryTheme.Persona.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, scale.h(18))
                        .opacity(StoryMotionMath.linearProgress(elapsed: elapsed, delay: 2.3, duration: 0.6))

                    HStack(spacing: 8) {
                        ForEach(Array(displayFavs.enumerated()), id: \.offset) { idx, subject in
                            CareerStoryCover(
                                rawURL: subject.coverURL,
                                aspectRatio: 3.0 / 4.0,
                                cornerRadius: 8,
                                preloadedCovers: context.preloadedCovers
                            )
                            .shadow(color: CareerStoryTheme.Persona.favShadowTint, radius: 7, x: 0, y: 6)
                            .storyFadeUp(elapsed: elapsed, delay: 2.4 + Double(idx) * 0.08, duration: 0.6)
                        }
                    }
                    .padding(.top, scale.h(14))
                }
            }
            .padding(.top, scale.h(104))
            .padding(.horizontal, 28)
        }
        .frame(height: height)
        .offset(y: riseOffset + thudOffset)
    }

    private var likesTextView: Text {
        let info = CareerStoryPresentation.personaLikesHighlight(
            domain: context.domain,
            statistics: context.statistics
        )
        var result = Text(info.prefix)
            .font(CareerStoryTheme.Fonts.personaLikes)
            .foregroundStyle(CareerStoryTheme.Persona.body)

        for (idx, word) in info.highlights.enumerated() {
            if idx > 0 {
                let separator = (idx == info.highlights.count - 1) ? " 和 " : "、"
                let sepText = Text(separator)
                    .font(CareerStoryTheme.Fonts.personaLikes)
                    .foregroundStyle(CareerStoryTheme.Persona.body)
                result = Text("\(result)\(sepText)")
            }
            let wordText = Text(word)
                .font(CareerStoryTheme.Fonts.personaLikesBold)
                .foregroundStyle(CareerStoryTheme.Persona.jacket)
            result = Text("\(result)\(wordText)")
        }

        if !info.suffix.isEmpty {
            let suffixText = Text(info.suffix)
                .font(CareerStoryTheme.Fonts.personaLikes)
                .foregroundStyle(CareerStoryTheme.Persona.body)
            result = Text("\(result)\(suffixText)")
        }
        return result
    }

    // MARK: - 扩散墨环与圆形火漆印章

    private func inkRipple(centerX: CGFloat, centerY: CGFloat, scale: CareerStoryScale, elapsed: Double) -> some View {
        let show = !context.isSettledOrReduced && elapsed >= 1.72 && elapsed <= 2.52
        let p = StoryMotionMath.eased(elapsed: elapsed, delay: 1.72, duration: 0.8, curve: .easeOut)
        let sealScaleFactor = min(1.0, scale.uniform)

        return Circle()
            .stroke(CareerStoryTheme.Persona.jacket, lineWidth: 2)
            .frame(width: 160 * sealScaleFactor, height: 160 * sealScaleFactor)
            .scaleEffect(StoryMotionMath.lerpCG(1.0, 1.9, p))
            .opacity(show ? StoryMotionMath.lerp(0.6, 0.0, p) : 0)
            .position(x: centerX, y: centerY)
            .allowsHitTesting(false)
    }

    private func waxSeal(centerX: CGFloat, centerY: CGFloat, scale: CareerStoryScale, elapsed: Double) -> some View {
        let raw = StoryMotionMath.linearProgress(elapsed: elapsed, delay: 1.3, duration: 0.55)
        let p = StoryCubicBezier.stampDrop.value(at: raw)
        let sealScaleFactor = min(1.0, scale.uniform)
        let sealScale = StoryMotionMath.lerpCG(2.4, 1.0, p) * sealScaleFactor
        let sealRotation = StoryMotionMath.lerp(-24.0, -6.0, p)
        let sealOpacity = min(1.0, raw / 0.7)

        let lines = CareerStoryPresentation.sealLines(for: persona)
        let rangeText = stats.careerSpan?.yearRangeText ?? ""
        let scopeTag = context.domain == .all ? "" : copy.name
        let ringText = "CHOGUMI \(scopeTag)生涯认证 \(rangeText) CHOGUMI"
        let trackingDeg = min(9.8, 330.0 / Double(max(1, ringText.count)))

        return ZStack {
            Circle()
                .fill(CareerStoryTheme.Persona.wax)
                .overlay {
                    Circle()
                        .stroke(CareerStoryTheme.Persona.sheet, lineWidth: 5)
                }
                .shadow(color: CareerStoryTheme.Persona.shadowTint, radius: 15, x: 0, y: 16)

            StoryCircularText(
                text: ringText,
                radius: 62,
                font: CareerStoryTheme.Fonts.personaSealRing,
                color: CareerStoryTheme.Persona.sheet.opacity(0.8),
                startAngleDegrees: -195,
                trackingDegrees: trackingDeg
            )
            .frame(width: 160, height: 160)

            VStack(spacing: 2) {
                Text(lines.top)
                if !lines.bottom.isEmpty {
                    Text(lines.bottom)
                }
            }
            .font(CareerStoryTheme.Fonts.personaSealCore(isCompact: lines.bottom.count > 3))
            .foregroundStyle(CareerStoryTheme.Persona.sheet)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 26)

            // 右上青色燕尾小旗
            StoryPennantShape(notchRatio: 0.82)
                .fill(CareerStoryTheme.Persona.actionTeal)
                .frame(width: 40, height: 26)
                .rotationEffect(.degrees(14))
                .offset(x: 64, y: -56)
        }
        .frame(width: 160, height: 160)
        .scaleEffect(sealScale)
        .rotationEffect(.degrees(sealRotation))
        .opacity(sealOpacity)
        .position(x: centerX, y: centerY)
        .allowsHitTesting(false)
    }

    // MARK: - 底部青色分享按钮与重播按钮

    private func actionButtons(elapsed: Double) -> some View {
        HStack(spacing: 12) {
            Button(action: context.onShare) {
                Label("分享生涯卡片", systemImage: "square.and.arrow.up")
                    .font(CareerStoryTheme.Fonts.personaShareButton)
                    .foregroundStyle(CareerStoryTheme.Persona.actionInk)
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
                    .background(CareerStoryTheme.Persona.actionTeal, in: Capsule())
            }
            .buttonStyle(.plain)

            Button(action: context.onReplay) {
                Image(systemName: "arrow.counterclockwise")
                    .font(CareerStoryTheme.Fonts.personaActionIcon)
                    .foregroundStyle(CareerStoryTheme.Persona.replayInk)
                    .frame(width: 54, height: 54)
                    .background(CareerStoryTheme.Persona.replayFill, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("从头播放")
        }
        .storyFadeUp(elapsed: elapsed, delay: 2.5, duration: 0.7)
    }

    private func sheetThudOffset(elapsed: Double) -> CGFloat {
        if context.isSettledOrReduced { return 0 }
        let raw = StoryMotionMath.linearProgress(elapsed: elapsed, delay: 1.72, duration: 0.35)
        if raw <= 0 || raw >= 1 { return 0 }
        if raw < 0.25 {
            return 5.0 * CGFloat(raw / 0.25)
        }
        if raw < 0.60 {
            return StoryMotionMath.lerpCG(5.0, -2.0, (raw - 0.25) / 0.35)
        }
        return StoryMotionMath.lerpCG(-2.0, 0.0, (raw - 0.60) / 0.40)
    }
}

#if DEBUG
#Preview("13 生涯画像 · 全部") {
    PersonaChapter(context: CareerStoryFixtures.makeContext(domain: .all, phase: .settled))
}

#Preview("13 生涯画像 · 游戏") {
    PersonaChapter(context: CareerStoryFixtures.makeContext(domain: .game, phase: .settled))
}
#endif
