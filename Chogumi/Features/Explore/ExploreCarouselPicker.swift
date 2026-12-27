import ChogumiModel
import ChogumiUI
import SwiftUI

/// 浏览页、整理行与样式面板共用同一分类的偏好。切换样式不改模块顺序或当前作品。
struct ExploreCarouselPreference<Content: View>: View {
    @AppStorage private var raw: String
    private let content: (Binding<ExploreCarouselStyle>) -> Content

    init(type: SubjectType, @ViewBuilder content: @escaping (Binding<ExploreCarouselStyle>) -> Content) {
        _raw = AppStorage(wrappedValue: ExploreCarouselStyle.cinema.rawValue, ExploreCarouselStyle.storageKey(for: type))
        self.content = content
    }

    var body: some View {
        content(Binding(get: { .stored(raw) }, set: { raw = $0.rawValue }))
    }
}

struct ExploreCarouselPicker: View {
    let type: SubjectType
    let cover: String?
    let quality: CoverQuality
    let onReturn: () -> Void
    let onFinish: () -> Void

    var body: some View {
        ExploreCarouselPreference(type: type) { style in
            VStack(spacing: ChogumiSpacing.md) {
                HStack {
                    Button(action: onReturn) {
                        HStack(spacing: ChogumiSpacing.xxs) {
                            Image(systemName: "chevron.left")
                            Text(verbatim: "整理模块")
                        }
                    }
                    Spacer()
                    Text(verbatim: "轮播样式").font(ChogumiTypography.cardTitle)
                    Spacer()
                    Button(action: onFinish) { Text(verbatim: "完成") }
                        .buttonStyle(.borderedProminent)
                }
                .font(ChogumiTypography.actionSecondary)
                HStack(spacing: ChogumiSpacing.sm) {
                    ForEach(ExploreCarouselStyle.allCases, id: \.self) { option in
                        let selected = style.wrappedValue == option
                        Button {
                            style.wrappedValue = option
                        } label: {
                            VStack(spacing: ChogumiSpacing.sm) {
                                ExploreCarouselSketch(style: option, cover: cover, quality: quality)
                                    .frame(height: ExploreMetrics.stylePreviewHeight)
                                    .overlay {
                                        if selected {
                                            ChogumiCornerShape(radius: ChogumiRadius.md)
                                                .strokeBorder(ChogumiColors.accent, lineWidth: ChogumiControlMetrics.strokeBorderWidth * 2)
                                        }
                                    }
                                HStack(spacing: ChogumiSpacing.xxs) {
                                    if selected { Image(systemName: "checkmark") }
                                    Text(verbatim: option.title)
                                }
                                .font(ChogumiTypography.actionSecondary)
                                .foregroundStyle(selected ? ChogumiColors.accent : ChogumiColors.inkSecondary)
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(verbatim: option.title))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                .sensoryFeedback(.selection, trigger: style.wrappedValue)
            }
            .padding(.horizontal, ChogumiSpacing.lg)
            .padding(.vertical, ChogumiSpacing.md)
        }
    }
}

struct ExploreCarouselSketch: View {
    let style: ExploreCarouselStyle
    let cover: String?
    let quality: CoverQuality

    var body: some View {
        GeometryReader { proxy in
            let height = proxy.size.height
            ZStack {
                ChogumiColors.accent.opacity(0.12)
                switch style {
                case .cinema:
                    ForEach(-1...1, id: \.self) { slot in
                        poster
                            .frame(width: height * 0.6, height: height * 0.8)
                            .scaleEffect(slot == 0 ? 1 : 0.75)
                            .offset(x: CGFloat(slot) * height * 0.5)
                            .opacity(slot == 0 ? 1 : 0.4)
                            .zIndex(slot == 0 ? 1 : 0)
                    }
                case .folio:
                    HStack(spacing: height * 0.1) {
                        Capsule().fill(ChogumiColors.inkSecondary).frame(width: height * 0.05, height: height * 0.48)
                        poster.frame(width: height * 0.55, height: height * 0.76)
                            .rotationEffect(.degrees(5))
                    }
                case .curtain:
                    poster.overlay(alignment: .bottom) {
                        LinearGradient(colors: [.clear, ChogumiColors.canvas], startPoint: .center, endPoint: .bottom)
                    }
                }
            }
            .frame(width: proxy.size.width, height: height)
        }
        .clipShape(ChogumiCornerShape(radius: ChogumiRadius.md))
        .accessibilityHidden(true)
    }

    private var poster: some View {
        SubjectPoster(
            rawURL: cover, quality: quality, cornerRadius: ChogumiRadius.xs,
            showsBorder: false, maxPixelSize: ExploreMetrics.logoMaxPixelSize
        )
    }
}
