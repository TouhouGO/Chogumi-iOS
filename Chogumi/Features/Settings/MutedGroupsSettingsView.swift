import ChogumiData
import ChogumiModel
import ChogumiUI
import SwiftUI

/// 设置 › 内容过滤 › 屏蔽的小组：展示当前账号本机屏蔽的小组，点击进小组，支持行尾按钮与左滑取消屏蔽。
struct MutedGroupsSettingsView: View {
    let container: AppContainer
    let onOpenGroup: (String) -> Void

    @State private var model: MutedGroupsViewModel

    init(
        container: AppContainer,
        onOpenGroup: @escaping (String) -> Void
    ) {
        self.container = container
        self.onOpenGroup = onOpenGroup
        _model = State(initialValue: MutedGroupsViewModel(container: container))
    }

    var body: some View {
        Group {
            switch model.groupsLoad {
            case .pending:
                PageStateScrollStage(canvasColor: ChogumiColors.canvas) {
                    ProgressView()
                        .controlSize(.regular)
                }

            case .failed(let failure):
                PageStateScrollStage(canvasColor: ChogumiColors.canvas) {
                    PageStatusView(
                        state: resolvePageFailure(from: failure) as PageState<Never>,
                        onPrimaryAction: { model.retry() }
                    )
                }

            case .ready(let groups, _):
                if groups.isEmpty {
                    PageStateScrollStage(canvasColor: ChogumiColors.canvas) {
                        EmptyWireframeView(
                            style: .list,
                            title: "暂无屏蔽的小组",
                            message: "在小组或超展开长按帖子屏蔽后，会集中显示在这里。"
                        )
                    }
                } else {
                    List {
                        Section {
                            ForEach(groups) { group in
                                mutedGroupRow(group)
                            }
                        } footer: {
                            Text(verbatim: "屏蔽的小组仅保存在本机，取消屏蔽后社区列表将立即恢复显示。")
                        }
                        .chogumiSettingsCardSection()
                    }
                    .listStyle(.insetGrouped)
                    .chogumiSettingsListChrome()
                    .scrollEdgeEffectStyle(.soft, for: .top)
                }
            }
        }
        .navigationTitle(Text(verbatim: "屏蔽的小组"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            model.startIfNeeded()
        }
        .onChange(of: container.sessionState) { _, _ in
            model.ensureSessionObserver()
        }
    }

    private func mutedGroupRow(_ group: GroupSummaryBo) -> some View {
        let isPending = model.pendingUnmuteNames.contains(group.name)
        return HStack(spacing: ChogumiSpacing.md) {
            Button {
                onOpenGroup(group.name)
            } label: {
                HStack(spacing: ChogumiSpacing.md) {
                    ChogumiGroupIconView(
                        rawURL: group.icon,
                        title: group.title,
                        seedKey: group.name,
                        size: SettingsLayoutMetrics.filterListAvatarSize,
                        cornerRadius: ChogumiRadius.sm
                    )

                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: group.title)
                            .font(ChogumiTypography.body)
                            .foregroundStyle(ChogumiColors.inkPrimary)
                            .lineLimit(1)

                        Text(verbatim: "@\(group.name)")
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

            if isPending {
                ProgressView()
                    .controlSize(.small)
            } else {
                Button {
                    model.unmute(group)
                } label: {
                    HStack(spacing: ChogumiSpacing.xxs) {
                        Image(systemName: "eye")
                        Text(verbatim: "取消屏蔽")
                    }
                    .font(ChogumiTypography.badge)
                    .fontWeight(.semibold)
                    .foregroundStyle(ChogumiColors.accent)
                    .padding(.horizontal, ChogumiSpacing.sm)
                    .padding(.vertical, 6)
                    .background(ChogumiColors.accentSoft, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button {
                model.unmute(group)
            } label: {
                SwiftUI.Label {
                    Text(verbatim: "取消屏蔽")
                } icon: {
                    Image(systemName: "eye")
                }
            }
            .tint(ChogumiColors.accent)
            .disabled(isPending)
        }
    }
}
