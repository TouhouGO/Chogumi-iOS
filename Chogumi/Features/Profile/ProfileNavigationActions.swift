import ChogumiModel
import ChogumiUI
import Foundation

/// 个人主页及共享归档二级页的强类型导航动作回调表（解耦业务视图与 `AppRouter`）。
struct ProfileNavigationActions: Sendable {
    var onOpenSubject: @MainActor @Sendable (Int) -> Void = { _ in }
    var onOpenEpisode: @MainActor @Sendable (Int, Int?) -> Void = { _, _ in }
    var onOpenGroup: @MainActor @Sendable (String) -> Void = { _ in }
    var onOpenMono: @MainActor @Sendable (MonoType, Int) -> Void = { _, _ in }
    var onOpenUser: @MainActor @Sendable (String) -> Void = { _ in }
    var onOpenTopic: @MainActor @Sendable (TopicType, Int, Int?) -> Void = { _, _, _ in }
    var onOpenBlog: @MainActor @Sendable (Int, Int?) -> Void = { _, _ in }
    var onOpenIndex: @MainActor @Sendable (Int) -> Void = { _ in }
    var onOpenUserCollections: @MainActor @Sendable (String, String, ProfileShelfDomain) -> Void = { _, _, _ in }
    var onOpenUserTimeline: @MainActor @Sendable (String, String) -> Void = { _, _ in }
    var onOpenUserFriends: @MainActor @Sendable (String, String) -> Void = { _, _ in }
    var onOpenUserBlogs: @MainActor @Sendable (String, String) -> Void = { _, _ in }
    var onOpenUserIndexes: @MainActor @Sendable (String, String) -> Void = { _, _ in }
    var onOpenUserMono: @MainActor @Sendable (String, String) -> Void = { _, _ in }
    var onOpenDirectMessage: @MainActor @Sendable (String, String) -> Void = { _, _ in }
    var onOpenSettings: @MainActor @Sendable () -> Void = {}
    var onOpenRoute: @MainActor @Sendable (InAppRoute) -> Void = { _ in }
    var onOpenExternalURL: (@MainActor @Sendable (URL) -> Void)?

    static let noop = ProfileNavigationActions()

    @MainActor
    func openSubject(id: Int) {
        onOpenSubject(id)
    }

    @MainActor
    func openMono(type: MonoType, id: Int) {
        onOpenMono(type, id)
    }

    var asCircleNavigation: CircleNavigationActions {
        CircleNavigationActions(
            onOpenSubject: onOpenSubject,
            onOpenEpisode: onOpenEpisode,
            onOpenGroup: onOpenGroup,
            onOpenMono: onOpenMono,
            onOpenUser: onOpenUser,
            onOpenTopic: onOpenTopic,
            onOpenBlog: onOpenBlog,
            onOpenIndex: onOpenIndex,
            onOpenRoute: onOpenRoute,
            onOpenExternalURL: onOpenExternalURL
        )
    }

    @MainActor
    func dispatch(_ route: InAppRoute) {
        onOpenRoute(route)
    }
}
