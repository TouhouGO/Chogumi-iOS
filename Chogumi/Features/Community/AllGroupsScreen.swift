import ChogumiModel
import ChogumiUI
import SwiftUI

// MARK: - 全部小组目录页（按成员数排序，严格忠于 GroupSummaryBo 真实字段，零虚构简介）

struct AllGroupsScreen: View {
    let container: AppContainer
    let navigation: CircleNavigationActions

    @State private var model: AllGroupsViewModel

    init(
        container: AppContainer,
        navigation: CircleNavigationActions = .noop
    ) {
        self.container = container
        self.navigation = navigation
        self._model = State(initialValue: AllGroupsViewModel(container: container))
    }

    #if DEBUG
    init(
        previewModel: AllGroupsViewModel,
        navigation: CircleNavigationActions = .noop
    ) {
        self.container = previewModel.container
        self.navigation = navigation
        self._model = State(initialValue: previewModel)
    }
    #endif

    var body: some View {
        let feed = model.groups

        return ChogumiPagedListPage(
            list: feed, endText: "已经到底了",
            onRefresh: { await model.refresh() },
            onRetry: model.retry,
            onLoadMore: model.loadMore
        ) {
            allGroupsSkeletonList
        } empty: {
            EmptyWireframeView(style: .list, title: "暂无小组列表", message: "下拉刷新重新获取小组目录。")
        } rows: { items in
            ForEach(items.enumerated(), id: \.element.id) { index, group in
                if index > 0 {
                    CommunityHairlineDivider(
                        leadingInset: CommunityLayoutMetrics.allGroupsDividerLeadingInset
                    )
                }
                allGroupRow(group: group, isJoined: model.joinedNames.contains(group.name))
            }
        }
        .navigationTitle("全部小组")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { model.appear() }
        .onChange(of: container.accountSession) { previous, current in
            if let current, previous?.userId == current.userId { model.renewSession() }
        }
    }

    private func allGroupRow(group: GroupSummaryBo, isJoined: Bool) -> some View {
        Button {
            navigation.onOpenGroup(group.name)
        } label: {
            HStack(alignment: .center, spacing: ChogumiSpacing.sm) {
                ChogumiGroupIconView(
                    rawURL: group.icon,
                    title: group.title,
                    seedKey: group.name,
                    size: CommunityLayoutMetrics.allGroupsIconSize,
                    cornerRadius: CommunityLayoutMetrics.allGroupsIconRadius
                )

                VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                    HStack(alignment: .center, spacing: ChogumiSpacing.xs) {
                        Text(verbatim: group.title)
                            .font(ChogumiTypography.cardTitle)
                            .foregroundStyle(ChogumiColors.inkPrimary)
                            .lineLimit(1)

                        if isJoined {
                            Text(verbatim: "已加入")
                                .font(ChogumiTypography.badge)
                                .foregroundStyle(ChogumiColors.accent)
                                .padding(.horizontal, ChogumiSpacing.xs)
                                .padding(.vertical, 2)
                                .background(ChogumiColors.accentSoft, in: .capsule)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                    }

                    Text(verbatim: CommunityPresentation.membersCountText(group.members))
                        .font(ChogumiTypography.meta.monospacedDigit())
                        .foregroundStyle(ChogumiColors.inkSecondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: "chevron.right")
                    .font(ChogumiTypography.badge.weight(.semibold))
                    .foregroundStyle(ChogumiColors.inkTertiary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, CommunityLayoutMetrics.horizontalMargin)
            .padding(.vertical, ChogumiSpacing.sm)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private var allGroupsSkeletonList: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(0..<CommunityLayoutMetrics.allGroupsSkeletonCount, id: \.self) { index in
                if index > 0 {
                    CommunityHairlineDivider(
                        leadingInset: CommunityLayoutMetrics.allGroupsDividerLeadingInset
                    )
                }
                HStack(alignment: .center, spacing: ChogumiSpacing.sm) {
                    ChogumiCornerShape(radius: CommunityLayoutMetrics.allGroupsIconRadius)
                        .fill(ChogumiColors.skeletonFill)
                        .frame(
                            width: CommunityLayoutMetrics.allGroupsIconSize,
                            height: CommunityLayoutMetrics.allGroupsIconSize
                        )

                    VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                        Capsule()
                            .fill(ChogumiColors.skeletonFill)
                            .frame(width: 148, height: 15)
                        Capsule()
                            .fill(ChogumiColors.skeletonFill.opacity(0.7))
                            .frame(width: 82, height: 11)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, CommunityLayoutMetrics.horizontalMargin)
                .padding(.vertical, ChogumiSpacing.sm)
            }
        }
        .accessibilityHidden(true)
    }
}

#if DEBUG
#Preview("All Groups") {
    let container = AppContainer()
    let groups = [
        GroupSummaryBo(name: "boring", title: "靠谱人生茶话会", members: 112_840),
        GroupSummaryBo(name: "anime", title: "动画讨论", members: 43_200),
        GroupSummaryBo(name: "galgame", title: "Galgame 同好会", members: 29_150),
    ]
    let model = AllGroupsViewModel(
        previewGroups: PagedList(items: groups, isLoading: false),
        joinedNames: ["boring"],
        container: container
    )
    NavigationStack {
        AllGroupsScreen(previewModel: model)
    }
}
#endif
