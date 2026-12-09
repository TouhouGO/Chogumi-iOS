import ChogumiData
import ChogumiModel
import ChogumiUI
import SwiftUI

/// 设置 › 内容过滤 › 绝交名单：读取当前账号的服务端绝交名单，点击进主页，支持二次确认取消绝交。
struct BlockedUsersSettingsView: View {
    let container: AppContainer
    let onOpenUser: (String) -> Void

    @State private var model: BlockedUsersViewModel

    init(
        container: AppContainer,
        onOpenUser: @escaping (String) -> Void
    ) {
        self.container = container
        self.onOpenUser = onOpenUser
        _model = State(initialValue: BlockedUsersViewModel(container: container))
    }

    var body: some View {
        Group {
            switch model.usersLoad {
            case .pending:
                PageStateScrollStage(canvasColor: ChogumiColors.canvas) {
                    ProgressView()
                        .controlSize(.regular)
                }

            case .failed(let failure):
                PageStateScrollStage(canvasColor: ChogumiColors.canvas) {
                    PageStatusView(
                        state: resolvePageFailure(from: failure) as PageState<Never>,
                        onPrimaryAction: {
                            if failure == .notLoggedIn {
                                container.requestLogin()
                            } else {
                                model.retry()
                            }
                        }
                    )
                }

            case .ready(let users, _):
                if users.isEmpty {
                    PageStateScrollStage(canvasColor: ChogumiColors.canvas) {
                        EmptyWireframeView(
                            style: .list,
                            title: "暂无绝交用户",
                            message: "已绝交用户的动态、回复与私信会被自动隐藏。"
                        )
                    }
                    .refreshable {
                        await model.refresh()
                    }
                } else {
                    List {
                        Section {
                            ForEach(users, id: \.id) { user in
                                blockedUserRow(user)
                            }
                        } footer: {
                            Text(verbatim: "绝交名单与 bgm.tv 服务端同步，取消绝交后对方内容将立即恢复可见。")
                        }
                        .chogumiSettingsCardSection()
                    }
                    .listStyle(.insetGrouped)
                    .chogumiSettingsListChrome()
                    .scrollEdgeEffectStyle(.soft, for: .top)
                    .refreshable {
                        await model.refresh()
                    }
                }
            }
        }
        .navigationTitle(Text(verbatim: "绝交名单"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            model.startIfNeeded()
        }
        .onChange(of: container.sessionState) { _, _ in
            model.ensureSessionObserver()
        }
    }

    private func blockedUserRow(_ user: UserBo) -> some View {
        let key = BlockedUsersViewModel.userKey(for: user)
        let isPending = model.pendingUnblockKeys.contains(key)
        let handleText = user.username.isEmpty ? "UID \(user.id)" : "@\(user.username)"
        let confirmBinding = Binding<Bool>(
            get: {
                guard let pending = model.pendingConfirmUnblock else { return false }
                return BlockedUsersViewModel.userKey(for: pending) == key
            },
            set: { presented in
                if !presented,
                   let pending = model.pendingConfirmUnblock,
                   BlockedUsersViewModel.userKey(for: pending) == key {
                    model.pendingConfirmUnblock = nil
                }
            }
        )

        return HStack(spacing: ChogumiSpacing.md) {
            Button {
                if !key.isEmpty {
                    onOpenUser(key)
                }
            } label: {
                HStack(spacing: ChogumiSpacing.md) {
                    MonoCircularAvatarView(
                        rawURL: user.avatarURL,
                        name: user.displayName,
                        seed: user.id,
                        size: SettingsLayoutMetrics.filterListAvatarSize
                    )

                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: user.displayName)
                            .font(ChogumiTypography.body)
                            .foregroundStyle(ChogumiColors.inkPrimary)
                            .lineLimit(1)

                        Text(verbatim: handleText)
                            .font(ChogumiTypography.meta)
                            .foregroundStyle(ChogumiColors.inkSecondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .chogumiSettingsSeparatorLeading()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                model.pendingConfirmUnblock = user
            } label: {
                if isPending {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    HStack(spacing: ChogumiSpacing.xxs) {
                        Image(systemName: "hand.raised.slash")
                        Text(verbatim: "取消绝交")
                    }
                    .font(ChogumiTypography.badge)
                    .fontWeight(.semibold)
                    .foregroundStyle(ChogumiColors.danger)
                    .padding(.horizontal, ChogumiSpacing.sm)
                    .padding(.vertical, 6)
                    .background(ChogumiColors.dangerSoft, in: Capsule())
                }
            }
            .buttonStyle(.plain)
            .disabled(isPending)
            .confirmationDialog(
                "取消绝交",
                isPresented: confirmBinding,
                titleVisibility: .visible
            ) {
                Button("取消绝交", role: .destructive) {
                    model.confirmPendingUnblock()
                }
                Button("保留", role: .cancel) {
                    model.pendingConfirmUnblock = nil
                }
            } message: {
                Text(verbatim: "确定将 \(user.displayName) 移出绝交名单吗？")
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                model.pendingConfirmUnblock = user
            } label: {
                SwiftUI.Label {
                    Text(verbatim: "取消绝交")
                } icon: {
                    Image(systemName: "hand.raised.slash")
                }
            }
            .disabled(isPending)
        }
    }
}
