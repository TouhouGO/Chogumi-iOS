import ChogumiData
import ChogumiModel
import ChogumiUI
import SwiftUI

/// 设置 › 外观与排版：外观模式、10 套纯黑适配主题配色（含实时预览小卡）、5 套液态玻璃应用图标、阅读字号与作品封面画质。
struct SettingsAppearanceView: View {
    let container: AppContainer

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var preferences: AppPreferencesSnapshot {
        container.preferences ?? AppPreferencesSnapshot()
    }

    var body: some View {
        Form {
            appearanceModeSection
            themePresetSection
            if container.supportsAlternateAppIcons {
                appIconSection
            }
            readingTextSizeSection
            coverQualitySection
        }
        .chogumiSettingsListChrome()
        .scrollEdgeEffectStyle(.soft, for: .top)
        .navigationTitle(Text(verbatim: SettingsSection.appearance.title))
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - 外观模式

    private var appearanceModeSection: some View {
        Section {
            Picker("外观模式", selection: themeModeBinding) {
                ForEach(ThemeMode.allCases, id: \.self) { mode in
                    Text(verbatim: PreferencesAndStatsDisplayText.label(for: mode))
                        .tag(mode)
                }
            }
            .pickerStyle(.segmented)
        } header: {
            Text(verbatim: "外观模式")
        }
        .chogumiSettingsCardSection()
    }

    // MARK: - 10 套主题配色与实时预览

    private var themePresetSection: some View {
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: ChogumiSpacing.xs),
            count: SettingsLayoutMetrics.swatchColumns
        )
        let activePreset = preferences.themePreset

        return Section {
            VStack(spacing: ChogumiSpacing.md) {
                LazyVGrid(columns: columns, spacing: ChogumiSpacing.sm) {
                    ForEach(ThemePreset.allCases, id: \.self) { preset in
                        presetSwatchButton(preset: preset, isSelected: preset == activePreset)
                    }
                }
                .padding(.top, ChogumiSpacing.xxs)

                themeLivePreviewCard(preset: activePreset)
            }
            .padding(.vertical, ChogumiSpacing.xxs)
        } header: {
            Text(verbatim: "主题配色")
        } footer: {
            Text(verbatim: "浅色保持温润中性纸面，深色保持纯黑画布，仅在核心强调元素与对话气泡处呈现主题色。")
        }
        .chogumiSettingsCardSection()
    }

    private func presetSwatchButton(preset: ThemePreset, isSelected: Bool) -> some View {
        let ramp = ChogumiThemePalette.preset(preset).ramp(for: colorScheme)
        let swatchFill = Color(ramp.accent)
        let checkForeground = Color(ramp.onAccent)
        let label = PreferencesAndStatsDisplayText.label(for: preset)

        return Button {
            guard preset != preferences.themePreset else { return }
            container.selectThemePreset(preset)
        } label: {
            VStack(spacing: ChogumiSpacing.xs) {
                ZStack {
                    Circle()
                        .fill(swatchFill)
                        .frame(
                            width: SettingsLayoutMetrics.swatchOrbSize,
                            height: SettingsLayoutMetrics.swatchOrbSize
                        )
                        .overlay {
                            Circle()
                                .strokeBorder(ChogumiColors.strokeSubtle, lineWidth: 0.5)
                        }
                        .overlay {
                            if isSelected {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(checkForeground)
                            }
                        }

                    if isSelected {
                        Circle()
                            .strokeBorder(swatchFill, lineWidth: SettingsLayoutMetrics.swatchRingLineWidth)
                            .frame(
                                width: SettingsLayoutMetrics.swatchOrbSize + 8,
                                height: SettingsLayoutMetrics.swatchOrbSize + 8
                            )
                    }
                }
                .frame(
                    width: SettingsLayoutMetrics.swatchOrbSize + 8,
                    height: SettingsLayoutMetrics.swatchOrbSize + 8
                )

                Text(verbatim: label)
                    .font(ChogumiTypography.badge)
                    .fontWeight(isSelected ? .semibold : .regular)
                    .foregroundStyle(isSelected ? ChogumiColors.inkPrimary : ChogumiColors.inkSecondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: label))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .animation(
            ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion),
            value: isSelected
        )
    }

    private func themeLivePreviewCard(preset: ThemePreset) -> some View {
        let previewFont = readingPreviewFont(for: preferences.readingTextSize)
        return VStack(alignment: .leading, spacing: ChogumiSpacing.sm) {
            HStack(spacing: ChogumiSpacing.sm) {
                HStack(spacing: ChogumiSpacing.xs) {
                    ChogumiCollectionStatusIcon(
                        collectionType: .doing,
                        font: ChogumiTypography.badge,
                        tint: ChogumiColors.accent
                    )
                    Text(verbatim: "在看 12/24")
                        .font(ChogumiTypography.badge)
                        .fontWeight(.semibold)
                        .monospacedDigit()
                        .foregroundStyle(ChogumiColors.accent)
                }
                .padding(.horizontal, ChogumiSpacing.sm)
                .padding(.vertical, 5)
                .background(ChogumiColors.accentSoft, in: Capsule())

                Spacer(minLength: ChogumiSpacing.sm)

                Text(verbatim: PreferencesAndStatsDisplayText.label(for: preset))
                    .font(ChogumiTypography.badge)
                    .fontWeight(.semibold)
                    .foregroundStyle(ChogumiColors.accent)
                    .padding(.horizontal, ChogumiSpacing.sm)
                    .padding(.vertical, 4)
                    .background(ChogumiColors.accentSoft, in: Capsule())
            }

            HStack {
                Spacer(minLength: ChogumiSpacing.xl)
                Text(verbatim: "这集作画与配乐都很稳")
                    .font(ChogumiTypography.meta)
                    .fontWeight(.medium)
                    .foregroundStyle(ChogumiColors.onAccent)
                    .padding(.horizontal, ChogumiSpacing.md)
                    .padding(.vertical, ChogumiSpacing.xs)
                    .background(
                        ChogumiColors.accent,
                        in: UnevenRoundedRectangle(
                            topLeadingRadius: 15,
                            bottomLeadingRadius: 15,
                            bottomTrailingRadius: 5,
                            topTrailingRadius: 15,
                            style: .continuous
                        )
                    )
            }

            Text(verbatim: "正文与楼层阅读字号预览：当前为「\(PreferencesAndStatsDisplayText.label(for: preferences.readingTextSize))」档位。")
                .font(previewFont)
                .foregroundStyle(ChogumiColors.inkPrimary)
                .lineSpacing(3)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(ChogumiSpacing.md)
        .background(
            ChogumiColors.canvas,
            in: RoundedRectangle(cornerRadius: ChogumiRadius.lg, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: ChogumiRadius.lg, style: .continuous)
                .strokeBorder(ChogumiColors.strokeSubtle, lineWidth: 0.5)
        }
    }

    // MARK: - 应用图标

    private var appIconSection: some View {
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: ChogumiSpacing.xs),
            count: SettingsLayoutMetrics.appIconColumns
        )
        let activeIcon = container.currentAppIcon

        return Section {
            LazyVGrid(columns: columns, spacing: ChogumiSpacing.sm) {
                ForEach(AppIconCatalog.allSpecs) { spec in
                    appIconTileButton(spec: spec, isSelected: spec.icon == activeIcon)
                }
            }
            .padding(.vertical, ChogumiSpacing.xs)
        } header: {
            Text(verbatim: "应用图标")
        } footer: {
            Text(verbatim: "选择后将立即更换主屏幕上的应用图标，并自动适配浅色、深色与着色模式。")
        }
        .chogumiSettingsCardSection()
    }

    private func appIconTileButton(spec: AppIconSpec, isSelected: Bool) -> some View {
        let tileSize = SettingsLayoutMetrics.appIconTileSize
        let innerRadius = tileSize * SettingsLayoutMetrics.appIconCornerRadiusRatio
        let ringPadding = SettingsLayoutMetrics.appIconRingPadding
        let outerSize = tileSize + ringPadding * 2
        let outerRadius = innerRadius + ringPadding

        return Button {
            guard spec.icon != container.currentAppIcon else { return }
            Task {
                await container.selectAppIcon(spec.icon)
            }
        } label: {
            VStack(spacing: ChogumiSpacing.xs) {
                ZStack {
                    Image(spec.previewAssetName)
                        .resizable()
                        .scaledToFill()
                        .frame(width: tileSize, height: tileSize)
                        .clipShape(RoundedRectangle(cornerRadius: innerRadius, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: innerRadius, style: .continuous)
                                .strokeBorder(ChogumiColors.strokeSubtle, lineWidth: 0.5)
                        }

                    if isSelected {
                        RoundedRectangle(cornerRadius: outerRadius, style: .continuous)
                            .strokeBorder(
                                ChogumiColors.accent,
                                lineWidth: SettingsLayoutMetrics.appIconRingLineWidth
                            )
                            .frame(width: outerSize, height: outerSize)
                    }
                }
                .frame(width: outerSize, height: outerSize)

                Text(verbatim: spec.shortLabel)
                    .font(ChogumiTypography.badge)
                    .fontWeight(isSelected ? .semibold : .regular)
                    .foregroundStyle(isSelected ? ChogumiColors.inkPrimary : ChogumiColors.inkSecondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: spec.displayName))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .animation(
            ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion),
            value: isSelected
        )
    }

    // MARK: - 阅读字号

    private var readingTextSizeSection: some View {
        Section {
            Picker("阅读字号", selection: readingTextSizeBinding) {
                ForEach(ReadingTextSize.allCases, id: \.self) { size in
                    Text(verbatim: PreferencesAndStatsDisplayText.label(for: size))
                        .tag(size)
                }
            }
            .pickerStyle(.segmented)
        } header: {
            Text(verbatim: "阅读字号")
        }
        .chogumiSettingsCardSection()
    }

    // MARK: - 作品封面画质

    private var coverQualitySection: some View {
        Section {
            Picker("作品封面画质", selection: coverQualityBinding) {
                ForEach(CoverQuality.allCases, id: \.self) { quality in
                    Text(verbatim: PreferencesAndStatsDisplayText.label(for: quality))
                        .tag(quality)
                }
            }
            .pickerStyle(.segmented)
        } header: {
            Text(verbatim: "作品封面画质")
        } footer: {
            Text(verbatim: "仅影响列表与卡片封面清晰度，作品详情页头图始终加载原图。")
        }
        .chogumiSettingsCardSection()
    }

    // MARK: - Helpers

    private func readingPreviewFont(for size: ReadingTextSize) -> Font {
        switch size {
        case .small: .subheadline
        case .standard: .body
        case .large: .title3
        }
    }

    private var themeModeBinding: Binding<ThemeMode> {
        Binding(
            get: { preferences.themeMode },
            set: { nextMode in
                guard nextMode != preferences.themeMode else { return }
                container.selectThemeMode(nextMode)
            }
        )
    }

    private var readingTextSizeBinding: Binding<ReadingTextSize> {
        Binding(
            get: { preferences.readingTextSize },
            set: { nextSize in
                guard nextSize != preferences.readingTextSize else { return }
                container.selectReadingTextSize(nextSize)
            }
        )
    }

    private var coverQualityBinding: Binding<CoverQuality> {
        Binding(
            get: { preferences.coverQuality },
            set: { nextQuality in
                guard nextQuality != preferences.coverQuality else { return }
                container.selectCoverQuality(nextQuality)
            }
        )
    }
}
