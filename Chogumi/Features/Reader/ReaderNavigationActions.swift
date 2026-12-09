import ChogumiModel
import ChogumiUI
import Foundation

// MARK: - 阅读与策展三件套共享导航意图回调

/// 话题（`.topic`）、日志长评（`.blog`）与目录详情（`.index`）对外发出的全部导航动作（解耦 `AppRouter`，支持预览与单测）。
struct ReaderNavigationActions: Sendable {
    var onOpenSubject: @MainActor @Sendable (Int) -> Void
    var onOpenEpisode: @MainActor @Sendable (Int, Int?) -> Void
    var onOpenGroup: @MainActor @Sendable (String) -> Void
    var onOpenMono: @MainActor @Sendable (MonoType, Int) -> Void
    var onOpenUser: @MainActor @Sendable (String) -> Void
    var onOpenTopic: @MainActor @Sendable (TopicType, Int, Int?) -> Void
    var onOpenBlog: @MainActor @Sendable (Int, Int?) -> Void
    var onOpenIndex: @MainActor @Sendable (Int) -> Void
    var onOpenCollectIndex: @MainActor @Sendable (IndexTarget) -> Void
    var onOpenExternalURL: (@MainActor @Sendable (URL) -> Void)?
    var onOpenRoute: (@MainActor @Sendable (InAppRoute) -> Void)?

    nonisolated init(
        onOpenSubject: @escaping @MainActor @Sendable (Int) -> Void = { _ in },
        onOpenEpisode: @escaping @MainActor @Sendable (Int, Int?) -> Void = { _, _ in },
        onOpenGroup: @escaping @MainActor @Sendable (String) -> Void = { _ in },
        onOpenMono: @escaping @MainActor @Sendable (MonoType, Int) -> Void = { _, _ in },
        onOpenUser: @escaping @MainActor @Sendable (String) -> Void = { _ in },
        onOpenTopic: @escaping @MainActor @Sendable (TopicType, Int, Int?) -> Void = { _, _, _ in },
        onOpenBlog: @escaping @MainActor @Sendable (Int, Int?) -> Void = { _, _ in },
        onOpenIndex: @escaping @MainActor @Sendable (Int) -> Void = { _ in },
        onOpenCollectIndex: @escaping @MainActor @Sendable (IndexTarget) -> Void = { _ in },
        onOpenExternalURL: (@MainActor @Sendable (URL) -> Void)? = nil,
        onOpenRoute: (@MainActor @Sendable (InAppRoute) -> Void)? = nil
    ) {
        self.onOpenSubject = onOpenSubject
        self.onOpenEpisode = onOpenEpisode
        self.onOpenGroup = onOpenGroup
        self.onOpenMono = onOpenMono
        self.onOpenUser = onOpenUser
        self.onOpenTopic = onOpenTopic
        self.onOpenBlog = onOpenBlog
        self.onOpenIndex = onOpenIndex
        self.onOpenCollectIndex = onOpenCollectIndex
        self.onOpenExternalURL = onOpenExternalURL
        self.onOpenRoute = onOpenRoute
    }

    static let noop = ReaderNavigationActions()

    @MainActor
    func openSubject(id: Int) {
        onOpenSubject(id)
    }

    @MainActor
    func openMono(type: MonoType, id: Int) {
        onOpenMono(type, id)
    }

    @MainActor
    func dispatch(_ route: InAppRoute) {
        switch route {
        case .subject(let id):
            onOpenSubject(id)
        case .episode(let id, let focusPostId):
            onOpenEpisode(id, focusPostId)
        case .group(let name):
            onOpenGroup(name)
        case .mono(let type, let id):
            onOpenMono(type, id)
        case .user(let userKey):
            onOpenUser(userKey)
        case .topic(let type, let id, let focusPostId):
            onOpenTopic(type, id, focusPostId)
        case .blog(let id, let focusPostId):
            onOpenBlog(id, focusPostId)
        case .index(let id):
            onOpenIndex(id)
        case .allGroups, .calendar, .pmConversation:
            onOpenRoute?(route)
        }
    }
}
