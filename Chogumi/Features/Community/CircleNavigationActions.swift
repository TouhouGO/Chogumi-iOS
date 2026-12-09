import ChogumiModel
import ChogumiNetwork
import ChogumiUI
import Foundation

// MARK: - 圈子、动态与小组套件共享导航动作（解耦 AppRouter，便于预览与单元测试）

struct CircleNavigationActions: Sendable {
    var onOpenSubject: @MainActor @Sendable (Int) -> Void
    var onOpenEpisode: @MainActor @Sendable (Int, Int?) -> Void
    var onOpenGroup: @MainActor @Sendable (String) -> Void
    var onOpenAllGroups: @MainActor @Sendable () -> Void
    var onOpenMyTopics: @MainActor @Sendable () -> Void
    var onOpenMono: @MainActor @Sendable (MonoType, Int) -> Void
    var onOpenUser: @MainActor @Sendable (String) -> Void
    var onOpenTopic: @MainActor @Sendable (TopicType, Int, Int?) -> Void
    var onOpenBlog: @MainActor @Sendable (Int, Int?) -> Void
    var onOpenIndex: @MainActor @Sendable (Int) -> Void
    var onOpenRoute: (@MainActor @Sendable (InAppRoute) -> Void)?
    var onOpenExternalURL: (@MainActor @Sendable (URL) -> Void)?

    nonisolated init(
        onOpenSubject: @escaping @MainActor @Sendable (Int) -> Void = { _ in },
        onOpenEpisode: @escaping @MainActor @Sendable (Int, Int?) -> Void = { _, _ in },
        onOpenGroup: @escaping @MainActor @Sendable (String) -> Void = { _ in },
        onOpenAllGroups: @escaping @MainActor @Sendable () -> Void = {},
        onOpenMyTopics: @escaping @MainActor @Sendable () -> Void = {},
        onOpenMono: @escaping @MainActor @Sendable (MonoType, Int) -> Void = { _, _ in },
        onOpenUser: @escaping @MainActor @Sendable (String) -> Void = { _ in },
        onOpenTopic: @escaping @MainActor @Sendable (TopicType, Int, Int?) -> Void = { _, _, _ in },
        onOpenBlog: @escaping @MainActor @Sendable (Int, Int?) -> Void = { _, _ in },
        onOpenIndex: @escaping @MainActor @Sendable (Int) -> Void = { _ in },
        onOpenRoute: (@MainActor @Sendable (InAppRoute) -> Void)? = nil,
        onOpenExternalURL: (@MainActor @Sendable (URL) -> Void)? = nil
    ) {
        self.onOpenSubject = onOpenSubject
        self.onOpenEpisode = onOpenEpisode
        self.onOpenGroup = onOpenGroup
        self.onOpenAllGroups = onOpenAllGroups
        self.onOpenMyTopics = onOpenMyTopics
        self.onOpenMono = onOpenMono
        self.onOpenUser = onOpenUser
        self.onOpenTopic = onOpenTopic
        self.onOpenBlog = onOpenBlog
        self.onOpenIndex = onOpenIndex
        self.onOpenRoute = onOpenRoute
        self.onOpenExternalURL = onOpenExternalURL
    }

    static let noop = CircleNavigationActions()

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
        case .allGroups:
            onOpenAllGroups()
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
        case .calendar, .pmConversation:
            onOpenRoute?(route)
        }
    }

    /// 优先将 bgm.tv 站内地址解析为原生强类型路由；无法识别的站外或特殊页交由系统浏览器打开。
    @MainActor
    func openRawURL(_ raw: String, fallbackOpenURL: (@MainActor (URL) -> Void)? = nil) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let route = BgmWeb.parseInAppRoute(trimmed) {
            dispatch(route)
            return
        }
        let absolute: String = if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
            trimmed
        } else if trimmed.hasPrefix("/") {
            BangumiSite.webBaseURL.absoluteString + trimmed
        } else {
            trimmed
        }
        guard let url = URL(string: absolute) else { return }
        if let onOpenExternalURL {
            onOpenExternalURL(url)
        } else {
            fallbackOpenURL?(url)
        }
    }
}
