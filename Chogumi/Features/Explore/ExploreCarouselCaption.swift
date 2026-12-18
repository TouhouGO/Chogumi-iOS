import ChogumiModel
import ChogumiUI
import SwiftUI

struct ExploreCarouselCaption: View {
    let subject: SubjectBo
    let index: Int
    let score: Double?
    let style: ExploreCarouselStyle

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Group {
            if style == .folio {
                VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                    Text(verbatim: "近期热门").font(ChogumiTypography.badge)
                    rank
                    Spacer(minLength: ChogumiSpacing.xxs)
                    folioTitle
                    Spacer(minLength: ChogumiSpacing.xxs)
                    rating
                }
            } else {
                VStack(spacing: ChogumiSpacing.xs) {
                    HStack(spacing: ChogumiSpacing.sm) {
                        Text(verbatim: "近期热门").font(ChogumiTypography.badge)
                        rank
                        rating
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    Text(verbatim: subject.displayName)
                        .font(ChogumiTypography.heroTitle)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                    if subject.name != subject.displayName && !subject.name.isEmpty {
                        Text(verbatim: subject.name)
                            .font(ChogumiTypography.meta)
                            .foregroundStyle(ChogumiColors.inkSecondary)
                            .lineLimit(1)
                    }
                }
            }
        }
        .minimumScaleFactor(0.75)
        .foregroundStyle(ChogumiColors.inkPrimary)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var folioTitle: some View {
        let title = ExplorePresentation.singleLineTitle(subject.displayName)
        if typeSize.isAccessibilitySize || title.allSatisfy({ $0.isASCII }) {
            Text(verbatim: title)
                .font(ChogumiTypography.sectionTitle)
                .lineLimit(4)
        } else {
            // 横排的分词空格不单独占一格，避免长标题中间出现空行。
            let glyphs = title.filter { !$0.isWhitespace }
            let columns = glyphs.count > 6 ? 2 : 1
            let length = max(1, min(8, (glyphs.count + columns - 1) / columns))
            HStack(alignment: .top, spacing: ChogumiSpacing.xxs) {
                if subject.name != title && columns == 1 {
                    Text(verbatim: vertical(subject.name, length: 11))
                        .font(ChogumiTypography.badge)
                        .foregroundStyle(ChogumiColors.inkSecondary)
                        .lineLimit(11)
                }
                ForEach((0..<columns).reversed(), id: \.self) { column in
                    let text = String(glyphs.dropFirst(column * length))
                    Text(verbatim: vertical(text, length: length, truncate: column == columns - 1))
                        .font(columns == 1 ? ChogumiTypography.heroTitle : ChogumiTypography.pageTitle)
                        .lineLimit(length)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: title))
        }
    }

    private func vertical(_ text: String, length: Int, truncate: Bool = true) -> String {
        let tail = truncate && text.count > length
        let visible = String(text.prefix(max(0, length - (tail ? 1 : 0)))) + (tail ? "…" : "")
        return visible.map(String.init).joined(separator: "\n")
    }

    private var rank: some View {
        Text(verbatim: (index + 1).formatted(.number.precision(.integerLength(2))))
            .font(style == .folio ? ChogumiTypography.heroTitle : ChogumiTypography.numericStat)
            .monospacedDigit()
    }

    @ViewBuilder private var rating: some View {
        if let score {
            HStack(spacing: ChogumiSpacing.xxs) {
                Image(systemName: "star.fill").foregroundStyle(ChogumiColors.ratingStar)
                Text(score, format: .number.precision(.fractionLength(1)))
            }
            .font(ChogumiTypography.reactionCount)
        }
    }
}
