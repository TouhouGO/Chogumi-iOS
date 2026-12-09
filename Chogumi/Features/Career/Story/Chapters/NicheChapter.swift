import ChogumiModel
import ChogumiUI
import SwiftUI

/// 10 冷门度 · 风格锚点 Nocturne Spill
struct NicheChapter: View {
    let context: CareerStoryChapterContext

    private var stats: CollectionStatistics { context.stats }
    private var copy: CareerStoryDomainCopy { context.domainCopy }

    private static let tierLabels = ["前 100", "前 500", "前 2000", "其余"]

    private var popularity: Popularity? { stats.popularity }

    var body: some View {
        GeometryReader { proxy in
            let scale = CareerStoryScale(size: proxy.size)
            let t = context.effectiveElapsed
            let pop = popularity
            let picks = Array((pop?.niche ?? []).prefix(3))
            let membersById = Dictionary(
                (pop?.points ?? []).map { ($0.subjectId, $0.members) },
                uniquingKeysWith: { first, _ in first }
            )
            let spillCoverURL = resolveSpillCoverURL(pop: pop, picks: picks)

            CareerStoryTheme.Niche.background
                .overlay(alignment: .top) {
                    ambientSpill(rawURL: spillCoverURL, scale: scale, elapsed: t)
                        .padding(.top, scale.h(150))
                }
                .overlay(alignment: .topLeading) {
                    headerSection(median: pop?.medianMembers ?? 0, elapsed: t)
                        .padding(.horizontal, 24)
                        .padding(.top, scale.h(118))
                }
                .overlay(alignment: .topLeading) {
                    if !picks.isEmpty {
                        picksRow(
                            picks: picks,
                            membersById: membersById,
                            width: proxy.size.width,
                            elapsed: t
                        )
                        .padding(.horizontal, 24)
                        .padding(.top, scale.h(366))
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    if let tiers = pop?.rankTiers, !tiers.isEmpty {
                        tiersSection(tiers: tiers, elapsed: t)
                            .padding(.horizontal, 24)
                            .padding(.bottom, 46)
                    }
                }
                .clipped()
        }
        .ignoresSafeArea()
    }

    // MARK: - 背景溢光（进场扩展 + 7s 呼吸）

    private func ambientSpill(rawURL: String?, scale: CareerStoryScale, elapsed: Double) -> some View {
        let motion = spillMotion(elapsed: elapsed)

        return CareerStoryCover(
            rawURL: rawURL,
            aspectRatio: 3.0 / 4.0,
            cornerRadius: 0,
            forceFill: true,
            showsInnerHairline: false,
            maxPixelSize: 240,
            preloadedCovers: context.preloadedCovers
        )
        .frame(width: scale.w(300), height: scale.h(400))
        .saturation(2.0)
        .blur(radius: 60)
        .scaleEffect(motion.scale)
        .opacity(motion.opacity)
        .allowsHitTesting(false)
    }

    private func spillMotion(elapsed: Double) -> (scale: CGFloat, opacity: Double) {
        if context.isSettledOrReduced {
            return (1.5, 0.85)
        }
        let grow = StoryMotionMath.eased(elapsed: elapsed, delay: 0.4, duration: 2.4, curve: .easeOut)
        if elapsed < 2.8 || !context.shouldAnimateLoops {
            return (
                StoryMotionMath.lerpCG(0.6, 1.5, grow),
                StoryMotionMath.lerp(0.0, 0.85, grow)
            )
        }
        let phase = (elapsed - 2.8) / 7.0 * 2.0 * .pi
        let wave = (1.0 - cos(phase)) * 0.5
        return (
            StoryMotionMath.lerpCG(1.5, 1.7, wave),
            StoryMotionMath.lerp(0.85, 0.65, wave)
        )
    }

    // MARK: - 顶部中位收藏人数

    private func headerSection(median: Int, elapsed: Double) -> some View {
        let who = CareerStoryPresentation.subjectPronoun(isSelf: context.isSelf, displayName: context.displayName)
        let scopeNoun = context.domain == .all ? "作品" : copy.noun
        let countValue = Int(
            StoryMotionMath.countOutValue(target: Double(median), elapsed: elapsed, delay: 0.3, duration: 1.3).rounded()
        )
        let stanceText = CareerStoryPresentation.nichePopularityNote(medianMembers: median)

        return VStack(alignment: .leading, spacing: 0) {
            Text("\(who)收藏的\(scopeNoun)")
                .font(CareerStoryTheme.Fonts.nicheKicker)
                .foregroundStyle(CareerStoryTheme.Niche.ink.opacity(0.7))

            Text(CareerStoryPresentation.formatCount(countValue))
                .font(CareerStoryTheme.Fonts.nicheBig)
                .tracking(-1)
                .foregroundStyle(CareerStoryTheme.Niche.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.top, 2)

            Text("是每\(copy.unit)收藏人数的中位数，\n\(stanceText)")
                .font(CareerStoryTheme.Fonts.nicheSub)
                .lineSpacing(4)
                .foregroundStyle(CareerStoryTheme.Niche.ink.opacity(0.66))
                .padding(.top, 6)
        }
        .storyFadeUp(elapsed: elapsed, delay: 0.2, duration: 0.7)
    }

    // MARK: - 中段三部冷门作品与独立溢光

    private func picksRow(
        picks: [SubjectBo],
        membersById: [Int: Int],
        width: CGFloat,
        elapsed: Double
    ) -> some View {
        let spacing: CGFloat = 14
        let availableWidth = width - 48
        let cardWidth: CGFloat = if picks.count >= 3 {
            (availableWidth - spacing * 2) / 3
        } else if picks.count == 2 {
            min(138, (availableWidth - spacing) / 2)
        } else {
            min(156, availableWidth)
        }

        return HStack(alignment: .top, spacing: spacing) {
            if picks.count < 3 {
                Spacer(minLength: 0)
            }
            ForEach(Array(picks.enumerated()), id: \.offset) { idx, subject in
                let raw = StoryMotionMath.linearProgress(
                    elapsed: elapsed,
                    delay: 1.0 + Double(idx) * 0.18,
                    duration: 1.0
                )
                let p = StoryCubicBezier.easeOutStrong.value(at: raw)
                let members = membersById[subject.id] ?? subject.collectionTotal

                VStack(alignment: .leading, spacing: 0) {
                    ZStack {
                        CareerStoryCover(
                            rawURL: subject.coverURL,
                            aspectRatio: 3.0 / 4.0,
                            cornerRadius: 12,
                            forceFill: true,
                            showsInnerHairline: false,
                            maxPixelSize: 200,
                            preloadedCovers: context.preloadedCovers
                        )
                        .saturation(2.2)
                        .blur(radius: 22)
                        .opacity(0.9)
                        .scaleEffect(0.96)
                        .offset(y: 12)
                        .allowsHitTesting(false)

                        CareerStoryCover(
                            rawURL: subject.coverURL,
                            aspectRatio: 3.0 / 4.0,
                            cornerRadius: 12,
                            preloadedCovers: context.preloadedCovers
                        )
                    }

                    Text("\(CareerStoryPresentation.formatCount(members)) 人")
                        .font(CareerStoryTheme.Fonts.nichePickCount)
                        .foregroundStyle(CareerStoryTheme.Niche.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.top, 12)

                    Text(subject.displayName)
                        .font(CareerStoryTheme.Fonts.nichePickTitle)
                        .foregroundStyle(CareerStoryTheme.Niche.ink.opacity(0.55))
                        .lineLimit(1)
                        .padding(.top, 2)
                }
                .frame(width: cardWidth)
                .opacity(raw)
                .offset(y: 30 * CGFloat(1.0 - p))
                .scaleEffect(StoryMotionMath.lerpCG(0.94, 1.0, p))
                .brightness(StoryMotionMath.lerp(-0.45, 0.0, raw))
            }
            if picks.count < 3 {
                Spacer(minLength: 0)
            }
        }
    }

    // MARK: - 底部全站排名分档条

    private func tiersSection(tiers: [Int], elapsed: Double) -> some View {
        let scopeNoun = context.domain == .all ? "作品" : copy.noun
        // `popularityOf` 输出 5 桶（<=100 / <=500 / <=2000 / >2000 / 无排名），将第 4 桶起合并入「其余」保证占比总和 100%。
        let bucketCount = Self.tierLabels.count
        var foldedTiers: [Int] = []
        if tiers.count <= bucketCount {
            foldedTiers = tiers
        } else {
            foldedTiers = Array(tiers.prefix(bucketCount - 1))
            foldedTiers.append(tiers.dropFirst(bucketCount - 1).reduce(0, +))
        }
        let total = max(1, foldedTiers.reduce(0, +))
        let colors = CareerStoryTheme.Niche.tierColors
        let count = min(foldedTiers.count, bucketCount)

        return VStack(alignment: .leading, spacing: 10) {
            Text("\(copy.doneVerb)的\(scopeNoun)在全站排名里的位置")
                .font(CareerStoryTheme.Fonts.nicheTierCap)
                .foregroundStyle(CareerStoryTheme.Niche.ink.opacity(0.75))

            GeometryReader { barProxy in
                let gap: CGFloat = 2
                let nonZeroCount = foldedTiers.prefix(count).filter { $0 > 0 }.count
                let available = max(1, barProxy.size.width - gap * CGFloat(max(0, nonZeroCount - 1)))

                HStack(spacing: gap) {
                    ForEach(0..<count, id: \.self) { idx in
                        let value = foldedTiers[idx]
                        if value > 0 {
                            let segWidth = max(2, available * CGFloat(value) / CGFloat(total))
                            let grow = StoryMotionMath.eased(
                                elapsed: elapsed,
                                delay: 1.8 + Double(idx) * 0.12,
                                duration: 0.7,
                                curve: .easeOutStrong
                            )
                            Rectangle()
                                .fill(colors[idx % colors.count])
                                .frame(width: segWidth, height: 12)
                                .scaleEffect(x: CGFloat(max(0, grow)), y: 1, anchor: .leading)
                        }
                    }
                }
            }
            .frame(height: 12)
            .clipShape(Capsule())

            HStack(alignment: .top) {
                ForEach(0..<count, id: \.self) { idx in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(CareerStoryPresentation.formatCount(foldedTiers[idx]))
                            .font(CareerStoryTheme.Fonts.nicheTierCount)
                            .foregroundStyle(CareerStoryTheme.Niche.ink)
                        Text(Self.tierLabels[idx])
                            .font(CareerStoryTheme.Fonts.nicheTierLabel)
                            .foregroundStyle(CareerStoryTheme.Niche.ink.opacity(0.55))
                    }
                    if idx < count - 1 {
                        Spacer(minLength: 8)
                    }
                }
            }
            .padding(.top, 2)
        }
    }

    private func resolveSpillCoverURL(pop: Popularity?, picks: [SubjectBo]) -> String? {
        if (pop?.medianMembers ?? 0) >= CareerStoryPresentation.nicheMainstreamMedianCutoff,
           let hottestId = pop?.points.max(by: { $0.members < $1.members })?.subjectId {
            if let matched = (stats.coverPicks + stats.topRated.map(\.subject)).first(where: { $0.id == hottestId }) {
                return matched.coverURL
            }
        }
        return picks.first?.coverURL ?? stats.coverPicks.first?.coverURL ?? stats.topRated.first?.subject.coverURL
    }
}

#if DEBUG
#Preview("10 冷门度 · 全部") {
    NicheChapter(context: CareerStoryFixtures.makeContext(domain: .all, phase: .settled))
}
#endif
