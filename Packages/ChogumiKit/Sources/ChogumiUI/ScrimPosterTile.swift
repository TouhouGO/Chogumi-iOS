import ChogumiModel
import SwiftUI

/// 全应用高密度暗幕叠字作品海报瓦片（解耦共享原语）：
/// - 完整复用 `SubjectPoster` + `ChogumiCoverBadgeOverlay` + `ChogumiCoverTagBadge` + `ChogumiCoverCollectionOrb`；
/// - 底部采用统一 `ChogumiColors.coverScrimBacking` 渐变护读暗幕承托标题与可选紧凑副文/门控评分；
/// - 公共评分/排名经 `ChogumiCoverScoreBadge.resolvedBadge(score:rank:features:)` 编译期强制门控，杜绝绕过专注模式开关；
/// - 供每日放送 3 列海报墙、每日放送七日多列表以及未来全幅叠字展示位直接复用。
public struct ChogumiScrimPosterTile: View {
    private enum Metrics {
        static let scrimClearStop: CGFloat = 0.42
        static let scrimMidStop: CGFloat = 0.72
        static let scrimMidOpacity: Double = 0.56
        static let scrimBottomOpacity: Double = 0.90
        static let footerSpacing: CGFloat = 3
        static let scoreIconSpacing: CGFloat = 2
        static let highlightBorderWidth: CGFloat = 1.5
        static let footerSecondaryOpacity: Double = 0.78
        static let titleShadowRadius: CGFloat = 2
        static let titleShadowY: CGFloat = 1
        static let titleShadowOpacity: Double = 0.42
    }

    public let rawCoverURL: String?
    public let quality: CoverQuality
    public let cornerRadius: CGFloat
    public let aspectRatio: CGFloat
    public let maxPixelSize: Int?
    public let topLeadingText: String?
    public let topLeadingDotColor: Color?
    public let topLeadingBorderColor: Color?
    public let collectionType: CollectionType?
    public let subjectType: SubjectType
    public let hasPendingMark: Bool
    public let title: String
    public let titleLineLimit: Int
    public let subtitle: String?
    public let ratingScore: Double
    public let ratingRank: Int
    public let showsBottomScore: Bool
    public let features: AppFeatures
    public let highlightBorderColor: Color?
    public let contentPadding: CGFloat

    public init(
        rawCoverURL: String?,
        quality: CoverQuality = .default,
        cornerRadius: CGFloat = ChogumiRadius.md,
        aspectRatio: CGFloat = 3.0 / 3.9,
        maxPixelSize: Int? = 360,
        topLeadingText: String? = nil,
        topLeadingDotColor: Color? = nil,
        topLeadingBorderColor: Color? = nil,
        collectionType: CollectionType? = nil,
        subjectType: SubjectType = .anime,
        hasPendingMark: Bool = false,
        title: String,
        titleLineLimit: Int = 2,
        subtitle: String? = nil,
        ratingScore: Double = 0,
        ratingRank: Int = 0,
        showsBottomScore: Bool = true,
        features: AppFeatures,
        highlightBorderColor: Color? = nil,
        contentPadding: CGFloat = ChogumiSpacing.xs
    ) {
        self.rawCoverURL = rawCoverURL
        self.quality = quality
        self.cornerRadius = cornerRadius
        self.aspectRatio = aspectRatio
        self.maxPixelSize = maxPixelSize
        self.topLeadingText = topLeadingText
        self.topLeadingDotColor = topLeadingDotColor
        self.topLeadingBorderColor = topLeadingBorderColor
        self.collectionType = collectionType
        self.subjectType = subjectType
        self.hasPendingMark = hasPendingMark
        self.title = title
        self.titleLineLimit = max(1, titleLineLimit)
        self.subtitle = subtitle
        self.ratingScore = ratingScore
        self.ratingRank = ratingRank
        self.showsBottomScore = showsBottomScore
        self.features = features
        self.highlightBorderColor = highlightBorderColor
        self.contentPadding = contentPadding
    }

    public var body: some View {
        let trimmedLeading = topLeadingText?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedScore = showsBottomScore
            ? ChogumiCoverScoreBadge.resolvedBadge(
                score: ratingScore,
                rank: ratingRank,
                features: features
            )
            : nil
        let trimmedSubtitle = subtitle?.trimmingCharacters(in: .whitespacesAndNewlines)

        SubjectPoster(
            rawURL: rawCoverURL,
            quality: quality,
            cornerRadius: cornerRadius,
            aspectRatio: aspectRatio,
            maxPixelSize: maxPixelSize
        ) {
            ZStack(alignment: .bottomLeading) {
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: Metrics.scrimClearStop),
                        .init(
                            color: ChogumiColors.coverScrimBacking.opacity(Metrics.scrimMidOpacity),
                            location: Metrics.scrimMidStop
                        ),
                        .init(
                            color: ChogumiColors.coverScrimBacking.opacity(Metrics.scrimBottomOpacity),
                            location: 1.0
                        ),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )

                ChogumiCoverBadgeOverlay(
                    posterCornerRadius: cornerRadius,
                    topRowOverflow: .hideLeadingWhenTight,
                    topLeading: {
                        if let trimmedLeading, !trimmedLeading.isEmpty {
                            ChogumiCoverTagBadge(
                                text: trimmedLeading,
                                leadingDotColor: topLeadingDotColor,
                                borderColor: topLeadingBorderColor
                            )
                        }
                    },
                    topTrailing: {
                        if let collectionType, collectionType != .unknown {
                            ChogumiCoverCollectionOrb(
                                collectionType: collectionType,
                                subjectType: subjectType,
                                isPending: hasPendingMark
                            )
                        }
                    }
                )

                VStack(alignment: .leading, spacing: Metrics.footerSpacing) {
                    Text(verbatim: title)
                        .font(ChogumiTypography.badge)
                        .fontWeight(.semibold)
                        .foregroundStyle(ChogumiColors.coverBadgeForeground)
                        .lineLimit(titleLineLimit)
                        .multilineTextAlignment(.leading)
                        .shadow(
                            color: Color.black.opacity(Metrics.titleShadowOpacity),
                            radius: Metrics.titleShadowRadius,
                            x: 0,
                            y: Metrics.titleShadowY
                        )

                    if (trimmedSubtitle != nil && !(trimmedSubtitle ?? "").isEmpty) || resolvedScore != nil {
                        HStack(alignment: .firstTextBaseline, spacing: ChogumiSpacing.xxs) {
                            if let trimmedSubtitle, !trimmedSubtitle.isEmpty {
                                Text(verbatim: trimmedSubtitle)
                                    .font(ChogumiTypography.badge.monospacedDigit())
                                    .foregroundStyle(
                                        ChogumiColors.coverBadgeForeground.opacity(Metrics.footerSecondaryOpacity)
                                    )
                                    .lineLimit(1)
                            }

                            Spacer(minLength: 0)

                            if let resolvedScore {
                                footerScoreLabel(resolvedScore)
                            }
                        }
                    }
                }
                .padding(.horizontal, contentPadding)
                .padding(.bottom, contentPadding)

                if let highlightBorderColor {
                    ChogumiCornerShape(radius: cornerRadius)
                        .strokeBorder(
                            highlightBorderColor,
                            lineWidth: Metrics.highlightBorderWidth
                        )
                }
            }
            .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private func footerScoreLabel(_ badge: ChogumiCoverScorePresentation) -> some View {
        switch badge {
        case .score(let value):
            HStack(spacing: Metrics.scoreIconSpacing) {
                Image(systemName: "star.fill")
                    .font(ChogumiTypography.badge)
                    .foregroundStyle(ChogumiColors.ratingStar)
                    .accessibilityHidden(true)

                Text(verbatim: value)
                    .font(ChogumiTypography.numericBadge)
                    .foregroundStyle(ChogumiColors.coverBadgeForeground)
                    .lineLimit(1)
            }
            .fixedSize(horizontal: true, vertical: false)

        case .rank(let value):
            Text(verbatim: value)
                .font(ChogumiTypography.numericBadge)
                .foregroundStyle(ChogumiColors.coverBadgeForeground)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
    }
}
