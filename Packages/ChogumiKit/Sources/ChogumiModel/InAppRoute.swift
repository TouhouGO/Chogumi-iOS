import Foundation

/// bgm.tv 站内链接解析后的强类型 App 路由（唯一领域目标定义）。
public enum InAppRoute: Sendable, Equatable, Hashable {
    case subject(id: Int)
    case episode(id: Int, focusPostId: Int? = nil)
    case topic(type: TopicType, id: Int, focusPostId: Int? = nil)
    case group(name: String)
    case allGroups
    case mono(type: MonoType, id: Int)
    case user(userKey: String)
    case index(id: Int)
    case blog(id: Int, focusPostId: Int? = nil)
    case calendar
    case pmConversation(id: Int)
}

/// 一段文本中识别出的可收录目录链接及其目标。
public struct IndexLink: Sendable, Equatable, Hashable {
    public let url: String
    public let target: IndexTarget

    public init(url: String, target: IndexTarget) {
        self.url = url
        self.target = target
    }
}

/// 路由对应的目录收录目标；目录自身、用户页、小组页、日历与私信不可收录返回 `nil`。
public func indexTargetOf(_ route: InAppRoute) -> IndexTarget? {
    switch route {
    case .subject(let id):
        return IndexTarget(category: .subject, id: id)
    case .mono(let type, let id):
        let category: IndexCategory = type == .character ? .character : .person
        return IndexTarget(category: category, id: id)
    case .episode(let id, _):
        return IndexTarget(category: .episode, id: id)
    case .blog(let id, _):
        return IndexTarget(category: .blog, id: id)
    case .topic(let type, let id, _):
        return IndexTarget(category: indexCategoryOf(type), id: id)
    case .group, .allGroups, .user, .index, .calendar, .pmConversation:
        return nil
    }
}
