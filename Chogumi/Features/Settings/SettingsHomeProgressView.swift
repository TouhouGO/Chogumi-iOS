import ChogumiData
import ChogumiModel
import ChogumiUI
import SwiftUI

/// 设置 › 首页与进度：今日「待看」展示数量、进度页默认作品分类、列表短评显示开关、探索页搜索默认行为。
struct SettingsHomeProgressView: View {
    let container: AppContainer

    private var preferences: AppPreferencesSnapshot {
        container.preferences ?? AppPreferencesSnapshot()
    }

    private var progressTypeOptions: [SubjectType?] {
        [nil] + SubjectType.contentDomains.map { Optional($0) }
    }

    var body: some View {
        Form {
            toWatchLimitSection
            progressDefaultTypeSection
            listCommentsSection
            exploreSearchSection
        }
        .chogumiSettingsListChrome()
        .scrollEdgeEffectStyle(.soft, for: .top)
        .navigationTitle(Text(verbatim: SettingsSection.homeAndProgress.title))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var toWatchLimitSection: some View {
        Section {
            Picker("待看展示数量", selection: toWatchLimitBinding) {
                ForEach(ToWatchLimit.options, id: \.self) { count in
                    Text(verbatim: "\(count) 条")
                        .monospacedDigit()
                        .tag(count)
                }
            }
            .pickerStyle(.segmented)
        } header: {
            Text(verbatim: "今日「待看」展示数量")
        }
        .chogumiSettingsCardSection()
    }

    private var progressDefaultTypeSection: some View {
        let selected = preferences.progressDefaultType
        return Section {
            ForEach(progressTypeOptions.indices, id: \.self) { index in
                let option = progressTypeOptions[index]
                let isSelected = selected == option
                Button {
                    guard option != preferences.progressDefaultType else { return }
                    container.selectProgressDefaultType(option)
                } label: {
                    HStack(spacing: ChogumiSpacing.md) {
                        Image(systemName: option.symbolNameOrAll)
                            .font(.system(size: SettingsLayoutMetrics.rowIconSymbolSize, weight: .medium))
                            .foregroundStyle(isSelected ? ChogumiColors.accent : ChogumiColors.inkSecondary)
                            .frame(width: SettingsLayoutMetrics.subpageIconSlotWidth)

                        Text(verbatim: option == nil ? "全部作品" : option.displayNameOrAll)
                            .font(ChogumiTypography.body)
                            .foregroundStyle(ChogumiColors.inkPrimary)
                            .chogumiSettingsSeparatorLeading()

                        Spacer()

                        if isSelected {
                            Image(systemName: "checkmark")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(ChogumiColors.accent)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        } header: {
            Text(verbatim: "进度页默认分类")
        } footer: {
            Text(verbatim: "冷启动进入进度页时默认落在此分类。")
        }
        .chogumiSettingsCardSection()
    }

    private var listCommentsSection: some View {
        Section {
            Toggle(isOn: showListCommentsBinding) {
                Text(verbatim: "列表显示短评")
                    .font(ChogumiTypography.body)
                    .foregroundStyle(ChogumiColors.inkPrimary)
            }
        } header: {
            Text(verbatim: "列表短评")
        } footer: {
            Text(verbatim: "控制进度页与收藏页在列表模式下是否显示条目短评；网格模式长按封面预览始终可用。")
        }
        .chogumiSettingsCardSection()
    }

    private var exploreSearchSection: some View {
        Section {
            Toggle(isOn: exploreSearchAllBinding) {
                Text(verbatim: "探索页搜索默认进入「全部」")
                    .font(ChogumiTypography.body)
                    .foregroundStyle(ChogumiColors.inkPrimary)
            }
        } header: {
            Text(verbatim: "探索页搜索")
        } footer: {
            Text(verbatim: "开启后，在探索页点击右下角搜索按钮时不限定当前分类，直接展示搜索历史并支持跨分类搜索；关闭时默认进入当前分类搜索。")
        }
        .chogumiSettingsCardSection()
    }

    private var toWatchLimitBinding: Binding<Int> {
        Binding(
            get: { preferences.toWatchLimit },
            set: { nextLimit in
                guard nextLimit != preferences.toWatchLimit else { return }
                container.selectToWatchLimit(nextLimit)
            }
        )
    }

    private var showListCommentsBinding: Binding<Bool> {
        Binding(
            get: { (container.preferences ?? AppPreferencesSnapshot()).showListComments },
            set: { nextValue in
                guard nextValue != (container.preferences ?? AppPreferencesSnapshot()).showListComments else {
                    return
                }
                container.selectShowListComments(nextValue)
            }
        )
    }

    private var exploreSearchAllBinding: Binding<Bool> {
        Binding(
            get: { (container.preferences ?? AppPreferencesSnapshot()).exploreSearchAll },
            set: { nextValue in
                guard nextValue != (container.preferences ?? AppPreferencesSnapshot()).exploreSearchAll else {
                    return
                }
                container.selectExploreSearchAll(nextValue)
            }
        )
    }
}
