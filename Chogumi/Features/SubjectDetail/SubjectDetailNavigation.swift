import ChogumiModel
import ChogumiUI
import SwiftUI

// MARK: - 二级人物页初始分组与解耦路由动作集

/// 「角色与制作人员」二级页切换分组。
nonisolated enum SubjectPeopleGroup: String, Sendable, Equatable, Hashable, CaseIterable {
    case characters
    case staff
}

/// 作品详情及二级纵深页对外发出的全部导航意图回调（零直接耦合 `AppRouter`，便于 Stage 2 壳层接线与独立预览）。
struct SubjectNavigationActions: Sendable {
    var onOpenSubject: @MainActor @Sendable (Int) -> Void
    var onOpenEpisode: @MainActor @Sendable (Int, Int?) -> Void
    var onOpenEpisodes: @MainActor @Sendable (Int) -> Void
    var onOpenPeople: @MainActor @Sendable (Int, SubjectPeopleGroup) -> Void
    var onOpenRelations: @MainActor @Sendable (Int) -> Void
    var onOpenStats: @MainActor @Sendable (Int) -> Void
    var onOpenReviews: @MainActor @Sendable (Int) -> Void
    var onOpenTopics: @MainActor @Sendable (Int) -> Void
    var onOpenIndexes: @MainActor @Sendable (Int) -> Void
    var onOpenMono: @MainActor @Sendable (MonoType, Int, Int?) -> Void
    var onOpenUser: @MainActor @Sendable (String) -> Void
    var onOpenTopic: @MainActor @Sendable (TopicType, Int, Int?) -> Void
    var onOpenBlog: @MainActor @Sendable (Int, Int?) -> Void
    var onOpenIndex: @MainActor @Sendable (Int) -> Void
    var onOpenCollectIndex: @MainActor @Sendable (IndexTarget) -> Void
    var onOpenTagSearch: @MainActor @Sendable (SearchCriteria) -> Void
    var onOpenExternalURL: (@MainActor @Sendable (URL) -> Void)?
    var onOpenRoute: (@MainActor @Sendable (InAppRoute) -> Void)?

    nonisolated init(
        onOpenSubject: @escaping @MainActor @Sendable (Int) -> Void = { _ in },
        onOpenEpisode: @escaping @MainActor @Sendable (Int, Int?) -> Void = { _, _ in },
        onOpenEpisodes: @escaping @MainActor @Sendable (Int) -> Void = { _ in },
        onOpenPeople: @escaping @MainActor @Sendable (Int, SubjectPeopleGroup) -> Void = { _, _ in },
        onOpenRelations: @escaping @MainActor @Sendable (Int) -> Void = { _ in },
        onOpenStats: @escaping @MainActor @Sendable (Int) -> Void = { _ in },
        onOpenReviews: @escaping @MainActor @Sendable (Int) -> Void = { _ in },
        onOpenTopics: @escaping @MainActor @Sendable (Int) -> Void = { _ in },
        onOpenIndexes: @escaping @MainActor @Sendable (Int) -> Void = { _ in },
        onOpenMono: @escaping @MainActor @Sendable (MonoType, Int, Int?) -> Void = { _, _, _ in },
        onOpenUser: @escaping @MainActor @Sendable (String) -> Void = { _ in },
        onOpenTopic: @escaping @MainActor @Sendable (TopicType, Int, Int?) -> Void = { _, _, _ in },
        onOpenBlog: @escaping @MainActor @Sendable (Int, Int?) -> Void = { _, _ in },
        onOpenIndex: @escaping @MainActor @Sendable (Int) -> Void = { _ in },
        onOpenCollectIndex: @escaping @MainActor @Sendable (IndexTarget) -> Void = { _ in },
        onOpenTagSearch: @escaping @MainActor @Sendable (SearchCriteria) -> Void = { _ in },
        onOpenExternalURL: (@MainActor @Sendable (URL) -> Void)? = nil,
        onOpenRoute: (@MainActor @Sendable (InAppRoute) -> Void)? = nil
    ) {
        self.onOpenSubject = onOpenSubject
        self.onOpenEpisode = onOpenEpisode
        self.onOpenEpisodes = onOpenEpisodes
        self.onOpenPeople = onOpenPeople
        self.onOpenRelations = onOpenRelations
        self.onOpenStats = onOpenStats
        self.onOpenReviews = onOpenReviews
        self.onOpenTopics = onOpenTopics
        self.onOpenIndexes = onOpenIndexes
        self.onOpenMono = onOpenMono
        self.onOpenUser = onOpenUser
        self.onOpenTopic = onOpenTopic
        self.onOpenBlog = onOpenBlog
        self.onOpenIndex = onOpenIndex
        self.onOpenCollectIndex = onOpenCollectIndex
        self.onOpenTagSearch = onOpenTagSearch
        self.onOpenExternalURL = onOpenExternalURL
        self.onOpenRoute = onOpenRoute
    }

    static let noop = SubjectNavigationActions()

    @MainActor
    func openSubject(id: Int) {
        onOpenSubject(id)
    }

    @MainActor
    func openMono(type: MonoType, id: Int, sourceSubjectId: Int? = nil) {
        onOpenMono(type, id, sourceSubjectId)
    }

    /// 将富文本或站内链接解析出的 `InAppRoute` 分发至语义路由回调。
    @MainActor
    func dispatch(_ route: InAppRoute) {
        switch route {
        case .subject(let id):
            onOpenSubject(id)
        case .episode(let id, let focusPostId):
            onOpenEpisode(id, focusPostId)
        case .topic(let type, let id, let focusPostId):
            onOpenTopic(type, id, focusPostId)
        case .mono(let type, let id):
            onOpenMono(type, id, nil)
        case .user(let userKey):
            onOpenUser(userKey)
        case .index(let id):
            onOpenIndex(id)
        case .blog(let id, let focusPostId):
            onOpenBlog(id, focusPostId)
        case .group, .allGroups, .calendar, .pmConversation:
            onOpenRoute?(route)
        }
    }
}

// MARK: - 共享横向轨道标题栏

struct SubjectRailSectionHeader: View {
    let title: String
    var subtitle: String? = nil
    var trailingDetail: String? = nil
    var trailingTitle: String? = nil
    var onTrailingTap: (@MainActor () -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: ChogumiSpacing.xs) {
            Text(verbatim: title)
                .font(ChogumiTypography.sectionTitle)
                .foregroundStyle(ChogumiColors.inkPrimary)

            if let subtitle, !subtitle.isEmpty {
                Text(verbatim: subtitle)
                    .font(ChogumiTypography.meta.monospacedDigit())
                    .foregroundStyle(ChogumiColors.inkSecondary)
                    .lineLimit(1)
                    .contentTransition(.numericText())
                    .animation(
                        ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion),
                        value: subtitle
                    )
            }

            Spacer(minLength: ChogumiSpacing.xs)

            if let trailingTitle, let onTrailingTap {
                Button(action: onTrailingTap) {
                    HStack(spacing: ChogumiSpacing.xxs) {
                        Text(verbatim: trailingTitle)
                            .font(ChogumiTypography.actionSecondary.monospacedDigit())
                        Image(systemName: "chevron.right")
                            .font(ChogumiTypography.badge)
                            .accessibilityHidden(true)
                    }
                    .foregroundStyle(ChogumiColors.inkSecondary)
                    .frame(minHeight: ChogumiControlMetrics.secondaryButtonHitHeight)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            } else if let trailingDetail, !trailingDetail.isEmpty {
                Text(verbatim: trailingDetail)
                    .font(ChogumiTypography.meta.monospacedDigit())
                    .foregroundStyle(ChogumiColors.inkSecondary)
                    .lineLimit(1)
                    .contentTransition(.numericText())
                    .animation(
                        ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion),
                        value: trailingDetail
                    )
            }
        }
        .padding(.horizontal, ChogumiSpacing.md)
    }
}
