import ChogumiData
import ChogumiModel
import ChogumiUI
import SwiftUI

/// 设置 › 通知：社区提醒（开关、后台检查间隔）、放送提醒（开关、开播时/每天定时、本地提醒时刻），
/// 以及系统通知设置与后台 App 刷新入口。
///
/// 权限交互规则：
/// - 首次打开任一开关且系统尚未询问时弹出系统权限框，同意后再开启偏好；
/// - 若已在系统设置里关闭通知，记录开启意图并直达系统通知设置页，切回前台自动刷新权限态并点亮开关；
/// - 专注模式下社区提醒置灰并说明原因，放送提醒不受专注模式限制。
struct SettingsNotificationsView: View {
    private enum SwitchKind {
        case community
        case airing
    }

    @Environment(\.scenePhase) private var scenePhase
    let container: AppContainer

    @State private var isRequestingPermission = false
    #if DEBUG
    @State private var debugSampleStatus: String?
    #endif

    private var preferences: AppPreferencesSnapshot {
        container.preferences ?? AppPreferencesSnapshot()
    }

    var body: some View {
        Group {
            if container.isAuthenticated {
                authenticatedForm
            } else {
                PageStateScrollStage(canvasColor: ChogumiColors.canvas) {
                    PageStatusView(
                        state: PageState<Never>.unauthenticated(
                            PageStateCopy(
                                title: "登录后开启通知",
                                message: "登录 bgm.tv 账号后即可接收社区未读提醒与在追作品的开播提醒。",
                                primaryActionTitle: SignInPrompt.defaultActionTitle
                            )
                        ),
                        onPrimaryAction: { container.requestLogin() }
                    )
                }
            }
        }
        .navigationTitle(Text(verbatim: SettingsSection.notifications.title))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await container.refreshNotificationSystemStatus()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task {
                    await container.refreshNotificationSystemStatus()
                }
            }
        }
    }

    private var authenticatedForm: some View {
        let snapshot = preferences
        let settings = snapshot.notifications
        let communityAvailable = snapshot.features.community
        let permission = container.notificationPermissionState
        let backgroundRefresh = container.backgroundRefreshState

        let communityOn = NotificationSettingsViewPolicy.effectiveCommunityOn(
            settings: settings,
            permission: permission,
            communityAvailable: communityAvailable
        )
        let airingOn = NotificationSettingsViewPolicy.effectiveAiringOn(
            settings: settings,
            permission: permission
        )
        let communitySubtitle = NotificationSettingsViewPolicy.communitySubtitle(
            settings: settings,
            permission: permission,
            communityAvailable: communityAvailable
        )
        let airingSubtitle = NotificationSettingsViewPolicy.airingSubtitle(
            settings: settings,
            permission: permission
        )

        return Form {
            Section {
                Toggle(isOn: communitySwitchBinding(isCurrentlyOn: communityOn, communityAvailable: communityAvailable)) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: "社区提醒")
                            .foregroundStyle(
                                communityAvailable ? ChogumiColors.inkPrimary : ChogumiColors.inkTertiary
                            )
                        if let communitySubtitle {
                            Text(verbatim: communitySubtitle)
                                .font(ChogumiTypography.meta)
                                .foregroundStyle(
                                    !communityAvailable ? ChogumiColors.inkTertiary : ChogumiColors.warning
                                )
                        }
                    }
                }
                .disabled(!communityAvailable || isRequestingPermission)

                if communityOn {
                    Picker(selection: intervalBinding(current: settings.interval)) {
                        ForEach(CommunityCheckInterval.allCases) { interval in
                            Text(verbatim: interval.displayLabel).tag(interval)
                        }
                    } label: {
                        Text(verbatim: "检查间隔")
                            .foregroundStyle(ChogumiColors.inkPrimary)
                    }
                }
            } header: {
                Text(verbatim: "社区")
            } footer: {
                Text(verbatim: "bgm.tv 不支持服务端推送，应用会在系统允许的后台刷新时机按间隔检查未读提醒与站内短信。")
            }
            .chogumiSettingsCardSection()

            Section {
                Toggle(isOn: airingSwitchBinding(isCurrentlyOn: airingOn)) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: "放送提醒")
                            .foregroundStyle(ChogumiColors.inkPrimary)
                        if let airingSubtitle {
                            Text(verbatim: airingSubtitle)
                                .font(ChogumiTypography.meta)
                                .foregroundStyle(ChogumiColors.warning)
                        }
                    }
                }
                .disabled(isRequestingPermission)

                if airingOn {
                    Picker(selection: airingModeBinding(current: settings.airingMode)) {
                        ForEach(AiringReminderMode.allCases) { mode in
                            Text(verbatim: mode.displayLabel).tag(mode)
                        }
                    } label: {
                        Text(verbatim: "提醒方式")
                            .foregroundStyle(ChogumiColors.inkPrimary)
                    }

                    if settings.airingMode == .daily {
                        DatePicker(
                            selection: dailyTimeBinding(currentMinute: settings.dailyMinute),
                            displayedComponents: .hourAndMinute
                        ) {
                            Text(verbatim: "提醒时间")
                                .foregroundStyle(ChogumiColors.inkPrimary)
                        }
                    }
                }
            } header: {
                Text(verbatim: "放送")
            } footer: {
                Text(verbatim: "在追作品的开播提醒均在本机排程，关闭应用也能按时到达；未公布具体时刻的作品将在放送日中午 12:00 提醒。")
            }
            .chogumiSettingsCardSection()

            if communityOn || airingOn || permission == .denied {
                Section {
                    Button {
                        container.openSystemNotificationSettings()
                    } label: {
                        HStack(spacing: ChogumiSpacing.sm) {
                            SwiftUI.Label {
                                Text(verbatim: "系统通知设置")
                                    .foregroundStyle(ChogumiColors.inkPrimary)
                                    .chogumiSettingsSeparatorLeading()
                            } icon: {
                                Image(systemName: "bell.badge")
                                    .foregroundStyle(ChogumiColors.accent)
                            }

                            Spacer()

                            if !permission.isAllowed {
                                Text(verbatim: "已关闭")
                                    .font(ChogumiTypography.meta)
                                    .foregroundStyle(ChogumiColors.warning)
                            }

                            Image(systemName: "chevron.right")
                                .font(ChogumiTypography.meta.weight(.semibold))
                                .foregroundStyle(ChogumiColors.inkTertiary)
                                .accessibilityHidden(true)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if communityOn {
                        let bgSubtitle = NotificationSettingsViewPolicy.backgroundRefreshSubtitle(
                            for: backgroundRefresh
                        )
                        Button {
                            container.openSystemAppSettings()
                        } label: {
                            HStack(spacing: ChogumiSpacing.sm) {
                                VStack(alignment: .leading, spacing: 3) {
                                    SwiftUI.Label {
                                        Text(verbatim: "后台 App 刷新")
                                            .foregroundStyle(ChogumiColors.inkPrimary)
                                    } icon: {
                                        Image(systemName: "arrow.clockwise")
                                            .foregroundStyle(ChogumiColors.inkSecondary)
                                    }

                                    if let bgSubtitle {
                                        Text(verbatim: bgSubtitle)
                                            .font(ChogumiTypography.meta)
                                            .foregroundStyle(ChogumiColors.warning)
                                    }
                                }

                                Spacer()

                                if bgSubtitle == nil {
                                    Text(verbatim: "已开启")
                                        .font(ChogumiTypography.meta)
                                        .foregroundStyle(ChogumiColors.inkSecondary)
                                }

                                Image(systemName: "chevron.right")
                                    .font(ChogumiTypography.meta.weight(.semibold))
                                    .foregroundStyle(ChogumiColors.inkTertiary)
                                    .accessibilityHidden(true)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text(verbatim: "系统权限")
                }
                .chogumiSettingsCardSection()
            }

            #if DEBUG
            debugSamplesSection
            #endif
        }
        .chogumiSettingsListChrome()
        .scrollEdgeEffectStyle(.soft, for: .top)
    }

    #if DEBUG
    private var debugSamplesSection: some View {
        Section {
            Button {
                Task {
                    let count = await container.systemNotificationCoordinator.postDebugAiringSample(digest: false)
                    debugSampleStatus = count > 0 ? "已发送 \(count) 条开播提醒示例" : "本地暂无在追开播作品缓存"
                }
            } label: {
                SwiftUI.Label("发送开播提醒示例", systemImage: "tv")
            }

            Button {
                Task {
                    let count = await container.systemNotificationCoordinator.postDebugAiringSample(digest: true)
                    debugSampleStatus = count > 0 ? "已发送今日 \(count) 部汇总示例" : "本地暂无在追开播作品缓存"
                }
            } label: {
                SwiftUI.Label("发送每日汇总示例", systemImage: "calendar.badge.clock")
            }

            Button {
                Task {
                    let count = await container.systemNotificationCoordinator.postDebugCommunitySample()
                    debugSampleStatus = count > 0 ? "已发送 \(count) 条社区提醒示例" : "未能拉取社区通知"
                }
            } label: {
                SwiftUI.Label("发送社区提醒示例", systemImage: "bubble.left")
            }

            Button {
                Task {
                    await container.systemNotificationCoordinator.postDebugMessageSample(count: 2)
                    debugSampleStatus = "已发送 2 封未读短信示例"
                }
            } label: {
                SwiftUI.Label("发送未读短信示例", systemImage: "envelope")
            }

            if let debugSampleStatus {
                Text(verbatim: debugSampleStatus)
                    .font(ChogumiTypography.meta)
                    .foregroundStyle(ChogumiColors.inkSecondary)
            }
        } header: {
            Text(verbatim: "调试预览（仅 Debug 可见）")
        }
        .chogumiSettingsCardSection()
    }
    #endif

    // MARK: - Bindings 与权限引导

    private func communitySwitchBinding(
        isCurrentlyOn: Bool,
        communityAvailable: Bool
    ) -> Binding<Bool> {
        Binding(
            get: { isCurrentlyOn },
            set: { nextValue in
                guard communityAvailable, !isRequestingPermission else { return }
                handleSwitchToggle(kind: .community, turnOn: nextValue)
            }
        )
    }

    private func airingSwitchBinding(isCurrentlyOn: Bool) -> Binding<Bool> {
        Binding(
            get: { isCurrentlyOn },
            set: { nextValue in
                guard !isRequestingPermission else { return }
                handleSwitchToggle(kind: .airing, turnOn: nextValue)
            }
        )
    }

    private func handleSwitchToggle(kind: SwitchKind, turnOn: Bool) {
        if !turnOn {
            applySwitchPreferenceSynchronously(kind: kind, value: false)
            return
        }

        if container.notificationPermissionState.isAllowed {
            applySwitchPreferenceSynchronously(kind: kind, value: true)
            Task {
                let latestPermission = await container.refreshNotificationSystemStatus()
                if latestPermission == .denied {
                    container.openSystemNotificationSettings()
                }
            }
            return
        }

        Task {
            isRequestingPermission = true
            defer { isRequestingPermission = false }

            let latestPermission = await container.refreshNotificationSystemStatus()
            switch latestPermission {
            case .authorized, .provisional, .ephemeral:
                applySwitchPreferenceSynchronously(kind: kind, value: true)
            case .notDetermined:
                let grantedState = await container.requestNotificationAuthorization()
                if grantedState.isAllowed {
                    applySwitchPreferenceSynchronously(kind: kind, value: true)
                }
            case .denied:
                applySwitchPreferenceSynchronously(kind: kind, value: true)
                container.openSystemNotificationSettings()
            }
        }
    }

    private func applySwitchPreferenceSynchronously(kind: SwitchKind, value: Bool) {
        switch kind {
        case .community:
            container.selectCommunityNotifications(value)
        case .airing:
            container.selectAiringNotifications(value)
        }
    }

    private func intervalBinding(current: CommunityCheckInterval) -> Binding<CommunityCheckInterval> {
        Binding(
            get: { current },
            set: { nextValue in
                guard nextValue != current else { return }
                container.selectCommunityCheckInterval(nextValue)
            }
        )
    }

    private func airingModeBinding(current: AiringReminderMode) -> Binding<AiringReminderMode> {
        Binding(
            get: { current },
            set: { nextValue in
                guard nextValue != current else { return }
                container.selectAiringReminderMode(nextValue)
            }
        )
    }

    private func dailyTimeBinding(currentMinute: Int) -> Binding<Date> {
        Binding(
            get: { SettingsNotificationTimeFormatting.date(forMinuteOfDay: currentMinute) },
            set: { nextDate in
                let nextMinute = SettingsNotificationTimeFormatting.minuteOfDay(from: nextDate)
                guard nextMinute != currentMinute else { return }
                container.selectAiringDailyMinute(nextMinute)
            }
        )
    }
}

#if DEBUG
#Preview("Settings Notifications") {
    let container = AppContainer()
    NavigationStack {
        SettingsNotificationsView(container: container)
    }
}
#endif
