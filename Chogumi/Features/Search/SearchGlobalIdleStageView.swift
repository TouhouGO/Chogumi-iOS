import ChogumiModel
import ChogumiUI
import SwiftUI

/// 全站搜索空闲舞台（`!form.isActive`）：
/// - 作品范围：展示账号隔离的最近搜索列表 + 2×2 题材分面预设卡片（不重复放置筛选入口，右上角顶栏圆钮为唯一筛选入口）；
/// - 角色 / 现实人物范围：展示关键词检索引导舞台，保留非空最近搜索快捷复用。
struct SearchGlobalIdleStageView: View {
    let scope: SearchScope
    let recentSearches: [String]
    let validationErrors: [SearchValidationError]
    let onSelectHistory: @MainActor (String) -> Void
    let onClearHistory: @MainActor () -> Void
    let onSelectPreset: @MainActor (SearchFacetPreset) -> Void

    private static let facetColumns: [GridItem] = Array(
        repeating: GridItem(.flexible(), spacing: ChogumiSpacing.sm, alignment: .top),
        count: SearchMetrics.facetGridColumnCount
    )

    var body: some View {
        if scope.isMono && recentSearches.isEmpty && validationErrors.isEmpty {
            PageStateScrollStage(canvasColor: nil) {
                monoGuideStatusView
            }
            .scrollDismissesKeyboard(.interactively)
        } else {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: ChogumiSpacing.xl) {
                    if !validationErrors.isEmpty {
                        validationNoticeCard
                    }

                    if !recentSearches.isEmpty {
                        recentSearchesSection
                    }

                    if scope.isMono {
                        monoGuideStatusView
                    } else {
                        genreFacetsSection
                    }
                }
                .padding(.horizontal, ChogumiSpacing.md)
            }
            .contentMargins(.top, ProgressLayoutMetrics.screenTopPadding, for: .scrollContent)
            .contentMargins(.bottom, ProgressLayoutMetrics.screenBottomPadding, for: .scrollContent)
            .scrollEdgeEffectStyle(.soft, for: .top)
            .scrollDismissesKeyboard(.interactively)
        }
    }

    // MARK: - 角色 / 现实人物引导舞台

    private var monoGuideStatusView: some View {
        let targetName = scope.consoleDisplayLabel
        return PageStatusView(
            state: PageState<Never>.placeholder(
                PageStateCopy(
                    title: "搜索\(targetName)",
                    message: "在下方搜索框输入姓名、原名或罗马音即可检索全站\(targetName)条目。",
                    metadataParts: ["范围 \(targetName)", "支持中日文名称检索"],
                    wireframeStyle: .list
                )
            )
        )
    }

    // MARK: - 校验提示

    private var validationNoticeCard: some View {
        let shape = ChogumiCornerShape(radius: ChogumiRadius.md)
        return VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
            ForEach(validationErrors, id: \.self) { error in
                Text(verbatim: error.reason.userMessage)
                    .font(ChogumiTypography.meta)
                    .foregroundStyle(ChogumiColors.danger)
            }
        }
        .padding(.horizontal, ChogumiSpacing.md)
        .padding(.vertical, ChogumiSpacing.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            shape
                .fill(ChogumiColors.danger.opacity(ChogumiControlMetrics.noticeBannerTintOpacity))
                .strokeBorder(ChogumiColors.strokeSubtle, lineWidth: ChogumiControlMetrics.strokeHairlineWidth)
        }
    }

    // MARK: - 最近搜索（账号隔离）

    private var recentSearchesSection: some View {
        let cardShape = ChogumiCornerShape(radius: ChogumiRadius.lg)

        return VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: "最近搜索")
                    .font(ChogumiTypography.sectionTitle)
                    .foregroundStyle(ChogumiColors.inkPrimary)

                Spacer(minLength: ChogumiSpacing.xs)

                Button(action: onClearHistory) {
                    SwiftUI.Label {
                        Text(verbatim: "清空最近搜索")
                    } icon: {
                        Image(systemName: "trash")
                    }
                    .labelStyle(.iconOnly)
                    .font(ChogumiTypography.actionSecondary)
                    .foregroundStyle(ChogumiColors.inkSecondary)
                    .frame(
                        width: ChogumiControlMetrics.secondaryButtonHitHeight,
                        height: ChogumiControlMetrics.secondaryButtonHitHeight
                    )
                    .contentShape(.circle)
                }
                .buttonStyle(.plain)
            }

            VStack(spacing: 0) {
                ForEach(recentSearches.enumerated(), id: \.element) { index, term in
                    Button {
                        onSelectHistory(term)
                    } label: {
                        HStack(spacing: ChogumiSpacing.sm) {
                            Image(systemName: "clock")
                                .font(ChogumiTypography.body)
                                .foregroundStyle(ChogumiColors.inkTertiary)
                                .accessibilityHidden(true)

                            Text(verbatim: term)
                                .font(ChogumiTypography.bodyReading)
                                .foregroundStyle(ChogumiColors.inkPrimary)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)

                            Image(systemName: "chevron.right")
                                .font(ChogumiTypography.actionCompact)
                                .foregroundStyle(ChogumiColors.inkTertiary)
                                .accessibilityHidden(true)
                        }
                        .padding(.horizontal, ChogumiSpacing.md)
                        .frame(minHeight: ChogumiControlMetrics.primaryButtonMinHeight)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)

                    if index < recentSearches.count - 1 {
                        Divider()
                            .overlay(ChogumiColors.strokeSubtle)
                            .padding(.leading, ChogumiSpacing.xxl + ChogumiSpacing.sm)
                    }
                }
            }
            .background {
                cardShape
                    .fill(ChogumiColors.elevated)
                    .strokeBorder(ChogumiColors.strokeSubtle, lineWidth: ChogumiControlMetrics.strokeHairlineWidth)
            }
        }
    }

    // MARK: - 2×2 题材探索分面卡片

    private var genreFacetsSection: some View {
        VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
            Text(verbatim: "按题材快速浏览")
                .font(ChogumiTypography.sectionTitle)
                .foregroundStyle(ChogumiColors.inkPrimary)

            LazyVGrid(columns: Self.facetColumns, spacing: ChogumiSpacing.sm) {
                ForEach(SearchFacetPreset.defaults) { preset in
                    FacetPresetCard(preset: preset) {
                        onSelectPreset(preset)
                    }
                }
            }
        }
    }
}

private struct FacetPresetCard: View {
    let preset: SearchFacetPreset
    let action: @MainActor () -> Void

    var body: some View {
        let outerShape = ChogumiCornerShape(radius: ChogumiRadius.lg)
        let badgeRadius = ChogumiRadius.concentric(outer: ChogumiRadius.lg, padding: ChogumiSpacing.sm)

        Button(action: action) {
            VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
                Image(systemName: preset.symbolName)
                    .font(ChogumiTypography.body)
                    .foregroundStyle(ChogumiColors.accent)
                    .frame(
                        width: SearchMetrics.facetIconBadgeSide,
                        height: SearchMetrics.facetIconBadgeSide
                    )
                    .background(
                        ChogumiColors.accentSoft,
                        in: ChogumiCornerShape(radius: badgeRadius)
                    )
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                    Text(verbatim: preset.title)
                        .font(ChogumiTypography.cardTitle)
                        .foregroundStyle(ChogumiColors.inkPrimary)
                        .lineLimit(1)

                    Text(verbatim: preset.subtitle)
                        .font(ChogumiTypography.meta)
                        .foregroundStyle(ChogumiColors.inkSecondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
            }
            .padding(ChogumiSpacing.sm)
            .frame(
                maxWidth: .infinity,
                minHeight: SearchMetrics.facetCardMinHeight,
                alignment: .topLeading
            )
            .background {
                outerShape
                    .fill(ChogumiColors.elevated)
                    .strokeBorder(ChogumiColors.strokeSubtle, lineWidth: ChogumiControlMetrics.strokeHairlineWidth)
            }
            .contentShape(outerShape)
        }
        .buttonStyle(.plain)
    }
}
