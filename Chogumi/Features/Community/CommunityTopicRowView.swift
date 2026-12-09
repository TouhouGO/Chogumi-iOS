import ChogumiModel
import ChogumiNetwork
import ChogumiUI
import SwiftUI

// MARK: - 羽化渐隐光丝分割线（社区列表与动态流共享）

struct CommunityHairlineDivider: View {
    var leadingInset: CGFloat = CommunityLayoutMetrics.topicDividerLeadingInset
    var trailingInset: CGFloat = CommunityLayoutMetrics.horizontalMargin
    var fadeLeading: Bool = true
    var fadeTrailing: Bool = true

    var body: some View {
        ChogumiFeatheredDivider(
            leadingInset: leadingInset,
            trailingInset: trailingInset,
            fadeLeading: fadeLeading,
            fadeTrailing: fadeTrailing
        )
    }
}

// MARK: - 全应用社区帖子三层精排通栏列表行（小组流 / 超展开 / 小组内 / 我的帖子共用唯一实现）

struct CommunityTopicRowView: View {
    let topic: CommunityTopicBo
    let kind: CommunityTopicListKind
    var rakuenFilter: RakuenFilter? = nil
    var hideAuthor: Bool = false
    let container: AppContainer
    let onOpenTopic: @MainActor () -> Void
    var onOpenAuthor: (@MainActor (String) -> Void)? = nil
    var onOpenGroup: (@MainActor (String) -> Void)? = nil
    var onMuteGroup: (@MainActor (GroupSummaryBo) -> Void)? = nil
    var onOpenExternalURL: (@MainActor (URL) -> Void)? = nil

    @Environment(\.openURL) private var environmentOpenURL

    var body: some View {
        let projection = CommunityPresentation.projectTopicRow(
            topic,
            kind: kind,
            rakuenFilter: rakuenFilter,
            hideAuthor: hideAuthor,
            nowMillis: container.appTime.nowMillis,
            timeZone: BangumiSite.displayTimeZone
        )
        let topicGroup = groupOf(topic)

        Button(action: onOpenTopic) {
            HStack(alignment: .top, spacing: ChogumiSpacing.sm) {
                leadingMedia
                    .padding(.top, 2)

                VStack(alignment: .leading, spacing: CommunityLayoutMetrics.topicRowInnerSpacing) {
                    if let authorLabel = projection.authorLabel {
                        ChogumiOpposingMetaRow(
                            leadingText: authorLabel,
                            trailingText: projection.sourceLabel
                        )

                        Text(verbatim: projection.title)
                            .font(ChogumiTypography.cardTitle)
                            .lineSpacing(ChogumiReadingMetrics.feedTitleLineSpacing)
                            .foregroundStyle(ChogumiColors.inkPrimary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        Text(verbatim: projection.title)
                            .font(ChogumiTypography.cardTitle)
                            .lineSpacing(ChogumiReadingMetrics.feedTitleLineSpacing)
                            .foregroundStyle(ChogumiColors.inkPrimary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        if let sourceLabel = projection.sourceLabel, !sourceLabel.isEmpty {
                            Text(verbatim: sourceLabel)
                                .font(ChogumiTypography.meta)
                                .foregroundStyle(ChogumiColors.inkSecondary)
                                .lineLimit(1)
                        }
                    }

                    HStack(alignment: .center, spacing: ChogumiSpacing.sm) {
                        if !projection.dateText.isEmpty {
                            Text(verbatim: projection.dateText)
                                .font(ChogumiTypography.badge.monospacedDigit())
                                .foregroundStyle(ChogumiColors.inkTertiary)
                                .lineLimit(1)
                        }

                        Spacer(minLength: ChogumiSpacing.sm)

                        ChogumiPostReplyCountLabel(count: projection.replyCount)
                    }
                    .padding(.top, 1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, CommunityLayoutMetrics.horizontalMargin)
            .padding(.vertical, CommunityLayoutMetrics.topicRowVerticalPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .contextMenu {
            if let topicGroup {
                if let onOpenGroup {
                    Button {
                        onOpenGroup(topicGroup.name)
                    } label: {
                        SwiftUI.Label {
                            Text(verbatim: "进入「\(topicGroup.title)」")
                        } icon: {
                            Image(systemName: "person.2")
                        }
                    }
                }
                if let onMuteGroup {
                    Button(role: .destructive) {
                        onMuteGroup(topicGroup)
                    } label: {
                        SwiftUI.Label {
                            Text(verbatim: "屏蔽小组「\(topicGroup.title)」")
                        } icon: {
                            Image(systemName: "eye.slash")
                        }
                    }
                }
            }

            if let author = topic.author, let onOpenAuthor {
                let key = userKeyOf(username: author.username, uid: author.id)
                let name = userDisplayNameOf(username: author.username, nickname: author.nickname, uid: author.id)
                Button {
                    onOpenAuthor(key)
                } label: {
                    SwiftUI.Label {
                        Text(verbatim: "查看 \(name) 主页")
                    } icon: {
                        Image(systemName: "person")
                    }
                }
            }

            if let url = URL(string: topic.webURL) {
                Button {
                    if let onOpenExternalURL {
                        onOpenExternalURL(url)
                    } else {
                        environmentOpenURL(url)
                    }
                } label: {
                    SwiftUI.Label {
                        Text(verbatim: "在浏览器打开")
                    } icon: {
                        Image(systemName: "safari")
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var leadingMedia: some View {
        // 与安卓 CommunityTopicRow 对齐：有发帖人时优先画发帖人头像；无发帖人时（单集讨论 / 角色人物吐槽，含超展开「全部」混排）
        // 直接取 topic.source 挂载的作品封面或角色/人物肖像，避免混排里单集与角色行回落成纯文字圆徽。
        if let author = topic.author {
            let displayName = userDisplayNameOf(username: author.username, nickname: author.nickname, uid: author.id)
            let avatar = MonoCircularAvatarView(
                rawURL: author.avatarURL,
                name: displayName,
                seed: author.id,
                size: CommunityLayoutMetrics.topicAvatarSize
            )
            if let onOpenAuthor {
                let key = userKeyOf(username: author.username, uid: author.id)
                Button {
                    onOpenAuthor(key)
                } label: {
                    avatar
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: "查看 \(displayName) 主页"))
            } else {
                avatar
            }
        } else {
            switch topic.source {
            case .subject(let subject):
                SubjectPoster(
                    rawURL: subject.cover,
                    quality: container.preferences?.coverQuality ?? .default,
                    cornerRadius: ChogumiRadius.sm,
                    aspectRatio: CommunityLayoutMetrics.topicEpisodePosterSize.width
                        / CommunityLayoutMetrics.topicEpisodePosterSize.height,
                    showsBorder: true,
                    maxPixelSize: 160
                ) {
                    EmptyView()
                }
                .frame(
                    width: CommunityLayoutMetrics.topicEpisodePosterSize.width,
                    height: CommunityLayoutMetrics.topicEpisodePosterSize.height
                )

            case .mono(_, let imageURL):
                MonoCircularAvatarView(
                    rawURL: imageURL,
                    name: topic.title,
                    seed: topic.key.hashValue,
                    size: CommunityLayoutMetrics.topicAvatarSize
                )

            case .group(let group):
                ChogumiGroupIconView(
                    rawURL: group.icon,
                    title: group.title,
                    seedKey: group.name,
                    size: CommunityLayoutMetrics.topicAvatarSize,
                    cornerRadius: ChogumiRadius.sm
                )

            case nil:
                MonoCircularAvatarView(
                    rawURL: nil,
                    name: topic.title,
                    seed: topic.key.hashValue,
                    size: CommunityLayoutMetrics.topicAvatarSize
                )
            }
        }
    }
}

// MARK: - 同构三层帖子列表骨架与底部分页尾

struct CommunityTopicSkeletonListView: View {
    var count: Int = CommunityLayoutMetrics.topicSkeletonCount
    var kind: CommunityTopicListKind = .posts

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(0..<max(1, count), id: \.self) { index in
                if index > 0 {
                    CommunityHairlineDivider()
                }
                HStack(alignment: .top, spacing: ChogumiSpacing.sm) {
                    Group {
                        if kind == .episodes {
                            ChogumiCornerShape(radius: ChogumiRadius.sm)
                                .fill(ChogumiColors.skeletonFill)
                                .frame(
                                    width: CommunityLayoutMetrics.topicEpisodePosterSize.width,
                                    height: CommunityLayoutMetrics.topicEpisodePosterSize.height
                                )
                        } else {
                            Circle()
                                .fill(ChogumiColors.skeletonFill)
                                .frame(
                                    width: CommunityLayoutMetrics.topicAvatarSize,
                                    height: CommunityLayoutMetrics.topicAvatarSize
                                )
                        }
                    }
                    .padding(.top, 2)

                    VStack(alignment: .leading, spacing: 6) {
                        if kind == .posts || kind == .inGroup {
                            HStack(alignment: .center, spacing: ChogumiSpacing.sm) {
                                Capsule()
                                    .fill(ChogumiColors.skeletonFill.opacity(0.75))
                                    .frame(width: 76, height: 11)
                                Spacer(minLength: 0)
                                if kind == .posts {
                                    Capsule()
                                        .fill(ChogumiColors.skeletonFill.opacity(0.65))
                                        .frame(width: 88, height: 11)
                                }
                            }
                        }

                        Capsule()
                            .fill(ChogumiColors.skeletonFill)
                            .frame(maxWidth: .infinity)
                            .frame(height: 15)

                        HStack(alignment: .center, spacing: ChogumiSpacing.sm) {
                            Capsule()
                                .fill(ChogumiColors.skeletonFill.opacity(0.65))
                                .frame(width: 52, height: 10)
                            Spacer(minLength: 0)
                            Capsule()
                                .fill(ChogumiColors.skeletonFill.opacity(0.65))
                                .frame(width: 36, height: 10)
                        }
                    }
                }
                .padding(.horizontal, CommunityLayoutMetrics.horizontalMargin)
                .padding(.vertical, CommunityLayoutMetrics.topicRowVerticalPadding)
            }
        }
        .accessibilityHidden(true)
    }
}
