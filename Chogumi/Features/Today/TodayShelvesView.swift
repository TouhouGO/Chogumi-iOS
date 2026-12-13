import ChogumiModel
import ChogumiUI
import SwiftUI

private enum ShelvesMetrics {
    static let doingMiniPosterSize = CGSize(width: 72, height: 96)
    static let friendScrimHeight: CGFloat = 52
    static let friendScrimBottomOpacity: Double = 0.56
    static let friendTitleTopSpacing: CGFloat = 2
    static let friendSkeletonCount = 3
    static let friendSkeletonTitleWidth: CGFloat = 88
    static let friendSkeletonSubWidth: CGFloat = 68
}

// MARK: - ④ 也在进行（无集数进度的游戏 / 音乐迷你封面横滑）

struct TodayAlsoDoingSectionView: View {
    let items: [UserCollectionBo]
    let coverQuality: CoverQuality
    let markOrigin: MarkOrigin
    let container: AppContainer
    let router: AppRouter
    let collectionTypeProvider: (Int) -> CollectionType?
    let onOpenSubject: (Int) -> Void
    let onEditCollection: (UserCollectionBo) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
            TodaySectionHeader(title: "也在进行")

            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: ChogumiSpacing.sm) {
                    ForEach(items) { item in
                        TodayDoingMiniCardView(
                            item: item,
                            coverQuality: coverQuality,
                            currentCollectionType: collectionTypeProvider(item.subjectId),
                            markOrigin: markOrigin,
                            container: container,
                            router: router,
                            onOpenSubject: onOpenSubject,
                            onEditCollection: onEditCollection
                        )
                    }
                }
                .padding(.horizontal, ChogumiSpacing.md)
            }
            .scrollIndicators(.hidden)
        }
    }
}

private struct TodayDoingMiniCardView: View {
    let item: UserCollectionBo
    let coverQuality: CoverQuality
    let currentCollectionType: CollectionType?
    let markOrigin: MarkOrigin
    let container: AppContainer
    let router: AppRouter
    let onOpenSubject: (Int) -> Void
    let onEditCollection: (UserCollectionBo) -> Void

    var body: some View {
        let typeLabel = item.subjectType.displayName
        let subjectTitle = item.subject?.displayName ?? typeLabel

        VStack(alignment: .leading, spacing: 0) {
            Button(action: openSubject) {
                SubjectPoster(
                    rawURL: item.subject?.coverURL,
                    quality: coverQuality,
                    cornerRadius: ChogumiRadius.sm
                )
                .frame(
                    width: ShelvesMetrics.doingMiniPosterSize.width,
                    height: ShelvesMetrics.doingMiniPosterSize.height
                )
                .chogumiCardZoomPosterAnchor(cornerRadius: ChogumiRadius.sm)
                .contentShape(ChogumiCornerShape(radius: ChogumiRadius.sm))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: "\(subjectTitle)，\(typeLabel)"))
            .subjectCollectionContextMenu(
                subjectId: item.subjectId,
                subjectType: item.subjectType,
                currentCollectionType: currentCollectionType,
                origin: markOrigin,
                cornerRadius: ChogumiRadius.sm,
                container: container,
                router: router,
                onOpenDetail: openSubject,
                onEditCollection: editCollection
            )

            Button(action: openSubject) {
                Text(verbatim: typeLabel)
                    .font(ChogumiTypography.meta)
                    .foregroundStyle(ChogumiColors.inkSecondary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, ChogumiSpacing.xxs)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHidden(true)
        }
        .frame(width: ShelvesMetrics.doingMiniPosterSize.width, alignment: .leading)
        .chogumiCardZoomTouchScope(
            target: .subject(id: item.subjectId),
            surface: "today.alsoDoing"
        )
    }

    private func openSubject() {
        SubjectCoverHintCache.shared.record(
            subjectId: item.subjectId,
            coverURL: item.subject?.coverURL,
            displayName: item.subject?.displayName
        )
        onOpenSubject(item.subjectId)
    }

    private func editCollection() {
        onEditCollection(item)
    }
}

// MARK: - ⑤ 好友在看（按作品聚合近 7 天动态，叠最多 3 枚好友圆形头像）

struct TodayFriendsSectionView: View {
    let friendsLoad: Load<[FriendSubjectGroupBo]>
    let coverQuality: CoverQuality
    let markOrigin: MarkOrigin
    let container: AppContainer
    let router: AppRouter
    let collectionTypeProvider: (Int) -> CollectionType?
    let onOpenFriendsFeed: () -> Void
    let onOpenSubject: (Int) -> Void
    let onEditSubject: (SubjectBo) -> Void
    let onRetry: () -> Void

    var body: some View {
        let state = sectionLoadState(from: friendsLoad)
        if case .empty = state {
            EmptyView()
        } else {
            VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                TodaySectionHeader(
                    title: "好友在看",
                    trailingAccessibilityLabel: "查看全部好友动态",
                    onTrailingTap: onOpenFriendsFeed
                )

                switch state {
                case .skeleton:
                    TodayFriendsSkeletonRowView()

                case .error(let failure):
                    SectionFailureView(failure: failure, onRetry: retryFriends)

                case .content(let groups, _, _):
                    ScrollView(.horizontal) {
                        HStack(alignment: .top, spacing: ChogumiSpacing.sm) {
                            ForEach(groups) { group in
                                TodayFriendSubjectCardView(
                                    presentation: TodayFriendCardPresentation(
                                        group: group,
                                        avatarURLResolver: TodayViewModel.resolveAvatarURL
                                    ),
                                    coverQuality: coverQuality,
                                    currentCollectionType: collectionTypeProvider(group.id),
                                    markOrigin: markOrigin,
                                    container: container,
                                    router: router,
                                    onOpenSubject: onOpenSubject,
                                    onEditSubject: onEditSubject
                                )
                            }
                        }
                        .padding(.horizontal, ChogumiSpacing.md)
                    }
                    .scrollIndicators(.hidden)

                case .empty:
                    EmptyView()
                }
            }
        }
    }

    private func retryFriends() {
        onRetry()
    }
}

private struct TodayFriendSubjectCardView: View {
    let presentation: TodayFriendCardPresentation
    let coverQuality: CoverQuality
    let currentCollectionType: CollectionType?
    let markOrigin: MarkOrigin
    let container: AppContainer
    let router: AppRouter
    let onOpenSubject: (Int) -> Void
    let onEditSubject: (SubjectBo) -> Void

    var body: some View {
        let subject = presentation.group.subject

        VStack(alignment: .leading, spacing: 0) {
            Button(action: openSubject) {
                SubjectPoster(
                    rawURL: subject.coverURL,
                    quality: coverQuality,
                    cornerRadius: ChogumiRadius.md
                ) {
                    ZStack(alignment: .bottomLeading) {
                        LinearGradient(
                            colors: [
                                Color.clear,
                                Color.black.opacity(ShelvesMetrics.friendScrimBottomOpacity),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: ShelvesMetrics.friendScrimHeight)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)

                        StackedAvatarCluster(
                            items: presentation.avatars,
                            avatarSize: ChogumiControlMetrics.friendStackedAvatarSize,
                            maxVisible: 3,
                            ringColor: ChogumiColors.canvas
                        )
                        .padding(ChogumiSpacing.xs)
                    }
                }
                .frame(
                    width: ChogumiControlMetrics.friendCardPosterWidth,
                    height: ChogumiControlMetrics.friendCardPosterHeight
                )
                .chogumiCardZoomPosterAnchor(cornerRadius: ChogumiRadius.md)
                .contentShape(ChogumiCornerShape(radius: ChogumiRadius.md))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: "\(presentation.title)，\(presentation.subtitle)"))
            .subjectCollectionContextMenu(
                subjectId: subject.id,
                subjectType: subject.type,
                currentCollectionType: currentCollectionType,
                origin: markOrigin,
                cornerRadius: ChogumiRadius.md,
                container: container,
                router: router,
                onOpenDetail: openSubject,
                onEditCollection: editCollection
            )

            Button(action: openSubject) {
                VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                    Text(verbatim: presentation.title)
                        .font(ChogumiTypography.cardTitle)
                        .foregroundStyle(ChogumiColors.inkPrimary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, ShelvesMetrics.friendTitleTopSpacing)

                    Text(verbatim: presentation.subtitle)
                        .font(ChogumiTypography.meta.monospacedDigit())
                        .foregroundStyle(ChogumiColors.inkSecondary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.top, ChogumiSpacing.xxs)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHidden(true)
        }
        .frame(width: ChogumiControlMetrics.friendCardPosterWidth, alignment: .leading)
        .chogumiCardZoomTouchScope(
            target: .subject(id: subject.id),
            surface: "today.friends"
        )
    }

    private func openSubject() {
        let subject = presentation.group.subject
        SubjectCoverHintCache.shared.record(
            subjectId: subject.id,
            coverURL: subject.coverURL,
            displayName: subject.displayName
        )
        onOpenSubject(subject.id)
    }

    private func editCollection() {
        onEditSubject(presentation.group.subject)
    }
}

private struct TodayFriendsSkeletonRowView: View {
    var body: some View {
        let posterShape = ChogumiCornerShape(radius: ChogumiRadius.md)

        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: ChogumiSpacing.sm) {
                ForEach(0..<ShelvesMetrics.friendSkeletonCount, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
                        posterShape
                            .fill(ChogumiColors.skeletonFill)
                            .frame(
                                width: ChogumiControlMetrics.friendCardPosterWidth,
                                height: ChogumiControlMetrics.friendCardPosterHeight
                            )

                        Capsule()
                            .fill(ChogumiColors.skeletonFill)
                            .frame(
                                width: ShelvesMetrics.friendSkeletonTitleWidth,
                                height: ChogumiControlMetrics.skeletonBodyHeight
                            )

                        Capsule()
                            .fill(ChogumiColors.skeletonFill)
                            .frame(
                                width: ShelvesMetrics.friendSkeletonSubWidth,
                                height: ChogumiSpacing.sm
                            )
                    }
                    .frame(width: ChogumiControlMetrics.friendCardPosterWidth, alignment: .leading)
                }
            }
            .padding(.horizontal, ChogumiSpacing.md)
        }
        .scrollIndicators(.hidden)
        .scrollDisabled(true)
        .accessibilityHidden(true)
    }
}
