import ChogumiData
import ChogumiModel
import ChogumiUI
import SwiftUI

/// 设置 › 版本更新：原生 iOS 26 分组表单，管理手动检查更新、预发布通道、自动检查开关与频率间隔。
struct SettingsUpdateView: View {
    let container: AppContainer

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var preferences: AppPreferencesSnapshot {
        container.preferences ?? AppPreferencesSnapshot()
    }

    private var appUpdates: AppUpdates {
        container.appUpdates
    }

    private var unignoredRelease: AppRelease? {
        appUpdates.unignoredAvailableRelease(
            ignoredVersionCode: preferences.ignoredUpdateVersionCode
        )
    }

    var body: some View {
        let snapshot = preferences

        Form {
            versionAndManualCheckSection(snapshot: snapshot)
            if appUpdates.isConfigured {
                channelSection
                autoCheckSection(snapshot: snapshot)
            }
        }
        .chogumiSettingsListChrome()
        .scrollEdgeEffectStyle(.soft, for: .top)
        .navigationTitle(Text(verbatim: "版本更新"))
        .navigationBarTitleDisplayMode(.inline)
        .animation(
            ChogumiMotion.resolved(ChogumiMotion.enter, reducedMotion: reduceMotion),
            value: snapshot.autoCheckUpdates
        )
        .animation(
            ChogumiMotion.resolved(ChogumiMotion.indicator, reducedMotion: reduceMotion),
            value: appUpdates.manualCheck
        )
    }

    // MARK: - 分组一：当前版本与立即检查

    private func versionAndManualCheckSection(snapshot: AppPreferencesSnapshot) -> some View {
        let pendingRelease = unignoredRelease
        let installedSummary = UpdateProgressFormatting.installedVersionSummary(
            versionName: container.appVersion,
            buildNumber: container.appBuildNumber
        )

        return Section {
            HStack(spacing: ChogumiSpacing.sm) {
                Text(verbatim: "当前版本")
                    .font(ChogumiTypography.bodyReading)
                    .foregroundStyle(ChogumiColors.inkPrimary)

                Spacer()

                Text(verbatim: installedSummary)
                    .font(ChogumiTypography.meta)
                    .monospacedDigit()
                    .foregroundStyle(ChogumiColors.inkSecondary)
            }

            if !appUpdates.isConfigured {
                Text(verbatim: Failure.rejected(.updateSourceUnavailable).userMessage)
                    .font(ChogumiTypography.meta)
                    .foregroundStyle(ChogumiColors.inkSecondary)
            } else if let pendingRelease, appUpdates.manualCheck == .idle {
                Button {
                    appUpdates.presentReleaseOffer(pendingRelease)
                } label: {
                    HStack(spacing: ChogumiSpacing.sm) {
                        SwiftUI.Label {
                            Text(verbatim: "发现新版本 \(pendingRelease.versionName)")
                                .font(ChogumiTypography.bodyReading)
                                .fontWeight(.medium)
                                .foregroundStyle(ChogumiColors.accent)
                                .chogumiSettingsSeparatorLeading()
                        } icon: {
                            Image(systemName: "arrow.down.circle.fill")
                                .foregroundStyle(ChogumiColors.accent)
                        }

                        Spacer()

                        Text(verbatim: "查看更新")
                            .font(ChogumiTypography.meta)
                            .foregroundStyle(ChogumiColors.inkSecondary)

                        Image(systemName: "chevron.right")
                            .font(ChogumiTypography.meta.weight(.semibold))
                            .foregroundStyle(ChogumiColors.inkTertiary)
                            .accessibilityHidden(true)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            if appUpdates.isConfigured {
                Button(action: triggerManualCheckWithNotice) {
                    HStack(spacing: ChogumiSpacing.sm) {
                        SwiftUI.Label {
                            Text(verbatim: "立即检查")
                                .font(ChogumiTypography.bodyReading)
                                .foregroundStyle(
                                    appUpdates.manualCheck == .checking
                                        ? ChogumiColors.inkSecondary
                                        : ChogumiColors.accent
                                )
                        } icon: {
                            Image(systemName: "arrow.clockwise")
                                .foregroundStyle(
                                    appUpdates.manualCheck == .checking
                                        ? ChogumiColors.inkSecondary
                                        : ChogumiColors.accent
                                )
                        }

                        Spacer()

                        manualCheckTrailingView
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(appUpdates.manualCheck == .checking)
            }
        } footer: {
            if appUpdates.isConfigured, let ignoredCode = snapshot.ignoredUpdateVersionCode {
                Text(verbatim: "已忽略自动提示版本（构建号 <= \(ignoredCode)）；点击「立即检查」仍可随时获取并安装该版本。")
            }
        }
        .chogumiSettingsCardSection()
    }

    @ViewBuilder
    private var manualCheckTrailingView: some View {
        switch appUpdates.manualCheck {
        case .idle:
            EmptyView()

        case .checking:
            HStack(spacing: ChogumiSpacing.xs) {
                ProgressView()
                    .controlSize(.small)
                Text(verbatim: "正在检查…")
                    .font(ChogumiTypography.meta)
                    .foregroundStyle(ChogumiColors.inkSecondary)
            }

        case .upToDate:
            HStack(spacing: ChogumiSpacing.xxs) {
                Image(systemName: "checkmark.circle.fill")
                    .font(ChogumiTypography.meta)
                    .foregroundStyle(ChogumiColors.positive)
                    .accessibilityHidden(true)
                Text(verbatim: "已是最新")
                    .font(ChogumiTypography.meta)
                    .foregroundStyle(ChogumiColors.inkSecondary)
            }
        }
    }

    // MARK: - 分组二：更新通道

    private var channelSection: some View {
        Section {
            Toggle(isOn: prereleaseBinding) {
                Text(verbatim: "接收预发布版")
                    .font(ChogumiTypography.bodyReading)
                    .foregroundStyle(ChogumiColors.inkPrimary)
            }
        } header: {
            Text(verbatim: "更新通道")
        } footer: {
            Text(verbatim: "开启后将一并检查尚未转正的抢先体验版本。预发布版与正式版共用递增版本号。")
        }
        .chogumiSettingsCardSection()
    }

    // MARK: - 分组三：自动检查与间隔

    private func autoCheckSection(snapshot: AppPreferencesSnapshot) -> some View {
        Section {
            Toggle(isOn: autoCheckBinding) {
                Text(verbatim: "自动检查更新")
                    .font(ChogumiTypography.bodyReading)
                    .foregroundStyle(ChogumiColors.inkPrimary)
            }

            if snapshot.autoCheckUpdates {
                intervalRow
            }
        } header: {
            Text(verbatim: "自动检查")
        } footer: {
            Text(verbatim: "需要能访问 GitHub。应用内置的「直连」仅作用于 bgm.tv 域名，不覆盖检查与下载更新。")
        }
        .chogumiSettingsCardSection()
    }

    @ViewBuilder
    private var intervalRow: some View {
        if dynamicTypeSize.isAccessibilitySize {
            Picker(selection: intervalBinding) {
                ForEach(UpdateCheckInterval.allCases) { interval in
                    Text(verbatim: interval.displayLabel).tag(interval)
                }
            } label: {
                Text(verbatim: "检查间隔")
                    .font(ChogumiTypography.bodyReading)
                    .foregroundStyle(ChogumiColors.inkPrimary)
            }
        } else {
            HStack(spacing: ChogumiSpacing.sm) {
                Text(verbatim: "检查间隔")
                    .font(ChogumiTypography.bodyReading)
                    .foregroundStyle(ChogumiColors.inkPrimary)

                Spacer(minLength: ChogumiSpacing.sm)

                Picker("检查间隔", selection: intervalBinding) {
                    ForEach(UpdateCheckInterval.allCases) { interval in
                        Text(verbatim: interval.displayLabel).tag(interval)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: UpdateSheetLayoutMetrics.intervalSegmentedMaxWidth)
            }
        }
    }

    // MARK: - 同步乐观绑定与错误反馈

    private func triggerManualCheckWithNotice() {
        let targetContainer = container
        appUpdates.triggerManualCheck { [weak targetContainer] failure in
            guard let targetContainer else { return }
            Self.postManualCheckFailure(failure, container: targetContainer)
        }
    }

    private static func postManualCheckFailure(_ failure: Failure, container: AppContainer) {
        container.failureNotices.post(failure: failure) { [weak container] in
            guard let container else { return }
            container.appUpdates.triggerManualCheck { [weak container] retryFailure in
                guard let container else { return }
                Self.postManualCheckFailure(retryFailure, container: container)
            }
        }
    }

    private var prereleaseBinding: Binding<Bool> {
        UpdateSettingsControlBindings.distinctBinding(
            readLive: { preferences.updatePrerelease },
            writeOptimistic: { nextValue in
                container.selectUpdatePrerelease(nextValue)
                let targetContainer = container
                appUpdates.handlePrereleasePreferenceChanged(nextValue) { [weak targetContainer] failure in
                    guard let targetContainer else { return }
                    Self.postManualCheckFailure(failure, container: targetContainer)
                }
            }
        )
    }

    private var autoCheckBinding: Binding<Bool> {
        UpdateSettingsControlBindings.distinctBinding(
            readLive: { preferences.autoCheckUpdates },
            writeOptimistic: { nextValue in
                container.selectAutoCheckUpdates(nextValue)
            }
        )
    }

    private var intervalBinding: Binding<UpdateCheckInterval> {
        UpdateSettingsControlBindings.distinctBinding(
            readLive: { preferences.updateCheckInterval },
            writeOptimistic: { nextValue in
                container.selectUpdateCheckInterval(nextValue)
            }
        )
    }
}

#if DEBUG
#Preview("Settings Update - Idle") {
    let container = AppContainer()
    NavigationStack {
        SettingsUpdateView(container: container)
            .task {
                await container.reloadPreferences()
            }
    }
}

#Preview("Settings Update - Update Available") {
    let container = AppContainer()
    let sample = AppRelease(
        versionName: "0.2.0",
        versionCode: 200,
        ipaFileName: "Chogumi-0.2.0-Release-unsigned.ipa",
        ipaURL: URL(string: "https://github.com/TouhouGO/Chogumi-iOS/releases/download/v0.2.0/Chogumi-0.2.0-Release-unsigned.ipa")!,
        sha256: String(repeating: "a", count: 64),
        isPrerelease: false,
        notes: "- 新增应用内检查更新与 SHA-256 完整性校验",
        notesKnown: true
    )
    NavigationStack {
        SettingsUpdateView(container: container)
            .task {
                await container.reloadPreferences()
                container.appUpdates.presentReleaseOffer(sample)
                container.appUpdates.dismissOffer()
            }
    }
}
#endif
