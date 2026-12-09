import ChogumiData
import ChogumiModel
import ChogumiUI
import SwiftUI

/// 设置 › 内容过滤：四态 NSFW 账号开关、屏蔽的小组、绝交名单（登录后可见）。
struct SettingsContentFilterView: View {
    let container: AppContainer

    @State private var model: ContentSettingsViewModel

    init(container: AppContainer) {
        self.container = container
        _model = State(initialValue: ContentSettingsViewModel(container: container))
    }

    var body: some View {
        Form {
            Section {
                nsfwRow

                NavigationLink(value: AppRouteDestination.settingsMutedGroups) {
                    Text(verbatim: "屏蔽的小组")
                        .foregroundStyle(ChogumiColors.inkPrimary)
                }

                if container.isAuthenticated {
                    NavigationLink(value: AppRouteDestination.settingsBlockedUsers) {
                        Text(verbatim: "绝交名单")
                            .foregroundStyle(ChogumiColors.inkPrimary)
                    }
                }
            } footer: {
                Text(verbatim: "NSFW 偏好以 bgm.tv 账号设置为准，屏蔽的小组仅保存在本机。")
            }
            .chogumiSettingsCardSection()
        }
        .chogumiSettingsListChrome()
        .scrollEdgeEffectStyle(.soft, for: .top)
        .navigationTitle(Text(verbatim: SettingsSection.contentFilter.title))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            model.startIfNeeded()
        }
        .onChange(of: container.sessionState) { _, _ in
            model.ensureSessionObserver()
        }
    }

    private var nsfwRow: some View {
        let state = model.nsfwState
        let reason = nsfwReason(for: state)
        let showRetry: Bool = {
            if case .unavailable(let isLoading, let failure) = state {
                return !isLoading && failure != nil
            }
            return false
        }()

        return HStack(spacing: ChogumiSpacing.sm) {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: "显示 NSFW 条目")
                    .foregroundStyle(state.isEnabled ? ChogumiColors.inkPrimary : ChogumiColors.inkSecondary)

                if let reason {
                    Text(verbatim: reason)
                        .font(ChogumiTypography.meta)
                        .foregroundStyle(ChogumiColors.inkSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if state.isPending {
                ProgressView()
                    .controlSize(.small)
            } else if showRetry {
                Button {
                    model.retryNsfw()
                } label: {
                    SwiftUI.Label {
                        Text(verbatim: "重试")
                    } icon: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .font(ChogumiTypography.meta)
                    .fontWeight(.semibold)
                    .foregroundStyle(ChogumiColors.accent)
                }
                .buttonStyle(.plain)
            }

            Toggle(
                "显示 NSFW 条目",
                isOn: Binding(
                    get: { state.isChecked },
                    set: { nextValue in
                        model.setShowNsfw(nextValue)
                    }
                )
            )
            .labelsHidden()
            .disabled(!state.isEnabled)
        }
    }

    private func nsfwReason(for state: NsfwSwitchState) -> String? {
        switch state {
        case .loggedOut:
            return "登录后可读取并同步账号的 NSFW 偏好"
        case .unavailable(let isLoading, let failure):
            if let failure {
                return "读取账号隐私设置失败：\(failure.userMessage)"
            }
            return isLoading ? "正在读取账号隐私设置…" : "暂无法读取账号隐私设置"
        case .locked:
            return "当前账号不能修改 NSFW 设置"
        case .editable:
            return nil
        }
    }
}
