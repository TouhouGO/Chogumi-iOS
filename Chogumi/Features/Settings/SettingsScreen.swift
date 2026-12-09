import ChogumiData
import ChogumiModel
import ChogumiUI
import SwiftUI

/// 独立全屏应用设置根页（原生 iOS 26 分组表单，直接推入标签 `NavigationStack`）：
/// - 顶段：已登录展示个人资料入口（复用 `UserProfileEditSheet`），游客提供单行登录入口，恢复异常提供内联重试；
/// - 「偏好」：外观与排版、首页与进度、评分与社区、内容过滤（裸单色 SF Symbol + 标题内缩分割线，无尾随计数）；
/// - 「连接与通知」：通知（仅登录态）与网络（显示当前线路摘要）；
/// - 「支持与存储」：图片缓存体积与确认清理、版本更新（恒单色图标 + 版本号或可用胶囊）、关于 Chogumi；
/// - 底段：已登录态的退出登录破坏性确认行。
struct SettingsScreen: View {
    let container: AppContainer
    let router: AppRouter

    @State private var model: SettingsViewModel
    @State private var profileEditModel: UserProfileViewModel?
    @State private var isClearCacheConfirmPresented = false
    @State private var isSignOutConfirmPresented = false
    @Namespace private var sheetTransitionNamespace

    private var accountEditSourceID: ChogumiTransitionSourceID {
        .sheetTrigger(surface: "settings", id: "accountEdit")
    }

    private var visibleSections: [SettingsSection] {
        SettingsSection.visibleCases(isAuthenticated: container.isAuthenticated)
    }

    private var preferenceSections: [SettingsSection] {
        SettingsSection.preferenceSections(from: visibleSections)
    }

    private var connectionNotificationSections: [SettingsSection] {
        SettingsSection.connectionSections(from: visibleSections)
    }

    private var hasConnectionOrNotificationRows: Bool {
        !connectionNotificationSections.isEmpty || container.netRouteController.capabilities.isAnyRouteEnabled
    }

    init(container: AppContainer, router: AppRouter) {
        self.container = container
        self.router = router
        _model = State(initialValue: SettingsViewModel(container: container))
    }

    var body: some View {
        Form {
            accountSection
            categoriesSection
            if hasConnectionOrNotificationRows {
                connectionAndNotificationsSection
            }
            storageAndAboutSection
            if container.isAuthenticated {
                signOutSection
            }
        }
        .chogumiSettingsListChrome()
        .scrollEdgeEffectStyle(.soft, for: .top)
        .navigationTitle(Text(verbatim: "设置"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            model.refreshImageCacheSize()
        }
        .onChange(of: container.sessionState) { _, _ in
            profileEditModel?.handleEditSheetDismissed()
            profileEditModel?.handleSessionChange()
            profileEditModel = nil
        }
        .sheet(
            isPresented: Binding(
                get: { profileEditModel?.isEditSheetPresented ?? false },
                set: { presented in
                    profileEditModel?.isEditSheetPresented = presented
                }
            ),
            onDismiss: {
                profileEditModel?.handleEditSheetDismissed()
            }
        ) {
            if let editModel = profileEditModel {
                UserProfileEditSheet(model: editModel, container: container)
                    .chogumiShellEnvironment(container: container, router: router)
                    .preferredColorScheme(container.preferredColorScheme)
                    .chogumiAnchoredSheetTransition(
                        sourceID: accountEditSourceID,
                        in: sheetTransitionNamespace
                    )
            }
        }
        .webSessionRecoveryAlert(
            isPresented: Binding(
                get: { profileEditModel?.isWebSessionRequiredAlertPresented ?? false },
                set: { profileEditModel?.isWebSessionRequiredAlertPresented = $0 }
            ),
            container: container
        )
    }

    // MARK: - 账号入口

    @ViewBuilder
    private var accountSection: some View {
        Section {
            switch container.sessionState {
            case .authenticated(let account):
                Button {
                    openProfileEditor(for: account)
                } label: {
                    HStack(spacing: SettingsLayoutMetrics.rootRowIconTitleSpacing) {
                        MonoCircularAvatarView(
                            rawURL: container.currentUserProfile.valueOrNil?.avatarURL,
                            name: displayName(for: account),
                            seed: account.userId,
                            size: SettingsLayoutMetrics.profileAvatarSize
                        )

                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: displayName(for: account))
                                .font(ChogumiTypography.bodyReading)
                                .fontWeight(.semibold)
                                .foregroundStyle(ChogumiColors.inkPrimary)
                                .lineLimit(1)

                            Text(verbatim: "@\(account.username)")
                                .font(ChogumiTypography.meta)
                                .foregroundStyle(ChogumiColors.inkSecondary)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .chogumiSettingsSeparatorLeading()

                        Text(verbatim: "编辑资料")
                            .font(ChogumiTypography.meta)
                            .foregroundStyle(ChogumiColors.inkSecondary)

                        settingsRowChevron
                    }
                    .padding(.vertical, ChogumiSpacing.xxs)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .chogumiZoomSource(
                    id: accountEditSourceID,
                    in: sheetTransitionNamespace,
                    cornerRadius: ChogumiRadius.lg
                )

            case .unauthenticated:
                Button {
                    container.requestLogin()
                } label: {
                    HStack(spacing: SettingsLayoutMetrics.rootRowIconTitleSpacing) {
                        ChogumiSettingsLeadingIcon(systemName: "person.crop.circle")

                        Text(verbatim: "登录 bgm.tv 账号")
                            .font(ChogumiTypography.bodyReading)
                            .foregroundStyle(ChogumiColors.inkPrimary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .chogumiSettingsSeparatorLeading()

                        settingsRowChevron
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

            case .initializing:
                HStack(spacing: ChogumiSpacing.md) {
                    ProgressView()
                        .controlSize(.small)
                    Text(verbatim: "正在恢复会话…")
                        .font(ChogumiTypography.bodyReading)
                        .foregroundStyle(ChogumiColors.inkSecondary)
                }

            case .initializationError:
                VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                    Text(verbatim: "会话恢复失败")
                        .font(ChogumiTypography.bodyReading)
                        .fontWeight(.semibold)
                        .foregroundStyle(ChogumiColors.danger)

                    Text(verbatim: Failure.storage.userMessage)
                        .font(ChogumiTypography.meta)
                        .foregroundStyle(ChogumiColors.inkSecondary)
                }

                Button {
                    Task {
                        await container.retrySessionInitialization()
                    }
                } label: {
                    SwiftUI.Label {
                        Text(verbatim: "重试恢复会话")
                    } icon: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
        }
        .chogumiSettingsCardSection()
    }

    // MARK: - 偏好

    private var categoriesSection: some View {
        Section {
            ForEach(preferenceSections) { section in
                NavigationLink(value: AppRouteDestination.settingsSection(section)) {
                    HStack(spacing: SettingsLayoutMetrics.rootRowIconTitleSpacing) {
                        ChogumiSettingsLeadingIcon(systemName: section.systemImage)

                        Text(verbatim: section.title)
                            .font(ChogumiTypography.bodyReading)
                            .foregroundStyle(ChogumiColors.inkPrimary)
                            .chogumiSettingsSeparatorLeading()
                    }
                }
            }
        } header: {
            Text(verbatim: "偏好")
        }
        .chogumiSettingsCardSection()
    }

    // MARK: - 连接与通知

    private var connectionAndNotificationsSection: some View {
        Section {
            ForEach(connectionNotificationSections) { section in
                NavigationLink(value: AppRouteDestination.settingsSection(section)) {
                    HStack(spacing: SettingsLayoutMetrics.rootRowIconTitleSpacing) {
                        ChogumiSettingsLeadingIcon(systemName: section.systemImage)

                        Text(verbatim: section.title)
                            .font(ChogumiTypography.bodyReading)
                            .foregroundStyle(ChogumiColors.inkPrimary)
                            .chogumiSettingsSeparatorLeading()
                    }
                }
            }

            if container.netRouteController.capabilities.isAnyRouteEnabled {
                NavigationLink(value: AppRouteDestination.settingsNetwork) {
                    HStack(spacing: SettingsLayoutMetrics.rootRowIconTitleSpacing) {
                        ChogumiSettingsLeadingIcon(systemName: "globe")

                        Text(verbatim: "网络")
                            .font(ChogumiTypography.bodyReading)
                            .foregroundStyle(ChogumiColors.inkPrimary)
                            .chogumiSettingsSeparatorLeading()

                        Spacer()

                        Text(verbatim: container.netRouteController.routeSummaryTitle)
                            .font(ChogumiTypography.meta)
                            .foregroundStyle(ChogumiColors.inkSecondary)
                            .lineLimit(1)
                    }
                }
            }
        } header: {
            Text(verbatim: "连接与通知")
        }
        .chogumiSettingsCardSection()
    }

    // MARK: - 支持与存储

    private var storageAndAboutSection: some View {
        Section {
            Button {
                guard !model.isClearingImageCache else { return }
                if let bytes = model.imageCacheBytes, bytes > 0 {
                    isClearCacheConfirmPresented = true
                }
            } label: {
                HStack(spacing: SettingsLayoutMetrics.rootRowIconTitleSpacing) {
                    ChogumiSettingsLeadingIcon(systemName: "trash")

                    Text(verbatim: "图片缓存")
                        .font(ChogumiTypography.bodyReading)
                        .foregroundStyle(ChogumiColors.inkPrimary)
                        .chogumiSettingsSeparatorLeading()

                    Spacer()

                    if model.isClearingImageCache {
                        ProgressView()
                            .controlSize(.small)
                    } else if let bytes = model.imageCacheBytes {
                        Text(verbatim: SettingsCacheSizeFormatting.format(bytes: bytes))
                            .font(ChogumiTypography.meta)
                            .monospacedDigit()
                            .foregroundStyle(ChogumiColors.inkSecondary)
                    } else {
                        ProgressView()
                            .controlSize(.small)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(model.isClearingImageCache)
            .confirmationDialog(
                "清理图片缓存",
                isPresented: $isClearCacheConfirmPresented,
                titleVisibility: .visible
            ) {
                Button("清理缓存", role: .destructive) {
                    model.clearImageCache()
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text(verbatim: "将清除本地内存与磁盘图片缓存，不影响收藏、进度与草稿数据。")
            }

            let updateEntry = SettingsUpdateEntryPresentation.resolveRowState(
                installedVersion: container.appVersion,
                unignoredRelease: container.appUpdates.unignoredAvailableRelease(
                    ignoredVersionCode: container.preferences?.ignoredUpdateVersionCode
                )
            )
            NavigationLink(value: AppRouteDestination.settingsUpdate) {
                HStack(spacing: SettingsLayoutMetrics.rootRowIconTitleSpacing) {
                    ChogumiSettingsLeadingIcon(systemName: updateEntry.iconSystemName)

                    Text(verbatim: "版本更新")
                        .font(ChogumiTypography.bodyReading)
                        .foregroundStyle(ChogumiColors.inkPrimary)
                        .chogumiSettingsSeparatorLeading()

                    Spacer()

                    if let badgeText = updateEntry.badgeText {
                        Text(verbatim: badgeText)
                            .font(ChogumiTypography.badge)
                            .monospacedDigit()
                            .foregroundStyle(ChogumiColors.accent)
                            .padding(.horizontal, ChogumiSpacing.xs)
                            .padding(.vertical, ChogumiSpacing.xxs)
                            .background(ChogumiColors.accentSoft, in: Capsule())
                    } else {
                        Text(verbatim: updateEntry.versionText)
                            .font(ChogumiTypography.meta)
                            .monospacedDigit()
                            .foregroundStyle(ChogumiColors.inkSecondary)
                    }
                }
            }

            NavigationLink(value: AppRouteDestination.settingsAbout) {
                HStack(spacing: SettingsLayoutMetrics.rootRowIconTitleSpacing) {
                    ChogumiSettingsLeadingIcon(systemName: "info.circle")

                    Text(verbatim: "关于 Chogumi")
                        .font(ChogumiTypography.bodyReading)
                        .foregroundStyle(ChogumiColors.inkPrimary)
                        .chogumiSettingsSeparatorLeading()
                }
            }
        } header: {
            Text(verbatim: "支持与存储")
        }
        .chogumiSettingsCardSection()
    }

    // MARK: - 退出登录

    private var signOutSection: some View {
        Section {
            Button(role: .destructive) {
                isSignOutConfirmPresented = true
            } label: {
                HStack(spacing: SettingsLayoutMetrics.rootRowIconTitleSpacing) {
                    ChogumiSettingsLeadingIcon(
                        systemName: "rectangle.portrait.and.arrow.right",
                        tint: ChogumiColors.danger
                    )

                    Text(verbatim: "退出登录")
                        .font(ChogumiTypography.bodyReading)
                        .foregroundStyle(ChogumiColors.danger)
                        .chogumiSettingsSeparatorLeading()
                }
            }
            .confirmationDialog(
                "退出当前账号",
                isPresented: $isSignOutConfirmPresented,
                titleVisibility: .visible
            ) {
                Button("退出登录", role: .destructive) {
                    Task {
                        await container.signOut()
                    }
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text(verbatim: "退出后将清除本机登录凭据，按账号保存的本地缓存可随时重新登录后同步。")
            }
        }
        .chogumiSettingsCardSection()
    }

    // MARK: - 辅助方法

    private var settingsRowChevron: some View {
        Image(systemName: "chevron.right")
            .font(ChogumiTypography.meta.weight(.semibold))
            .foregroundStyle(ChogumiColors.inkTertiary)
            .accessibilityHidden(true)
    }

    private func openProfileEditor(for account: SignedInAccount) {
        let key = accountKey(for: account)
        let targetModel: UserProfileViewModel
        if let existing = profileEditModel, existing.userKey == key {
            targetModel = existing
        } else {
            let created = UserProfileViewModel(userKey: key, container: container)
            profileEditModel = created
            targetModel = created
        }
        targetModel.openEditProfile()
    }

    private func accountKey(for account: SignedInAccount) -> String {
        userKeyOf(username: account.username, uid: account.userId)
    }

    private func displayName(for account: SignedInAccount) -> String {
        if let user = container.currentUserProfile.valueOrNil, !user.displayName.isEmpty {
            return user.displayName
        }
        return "@\(account.username)"
    }
}

#if DEBUG
#Preview("Settings Screen") {
    let container = AppContainer()
    let router = AppRouter()
    NavigationStack {
        SettingsScreen(container: container, router: router)
            .task {
                await container.reloadPreferences()
            }
    }
}
#endif
