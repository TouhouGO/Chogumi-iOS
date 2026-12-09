import ChogumiModel
import Foundation

/// 社区、话题、角色/人物与目录相关枚举的纯展示文案映射（零数据拉取与业务逻辑）。
public enum CommunityDisplayText {
    public static func label(for filter: RakuenFilter) -> String {
        switch filter {
        case .all: "全部"
        case .group: "小组"
        case .subject: "条目"
        case .episode: "章节"
        case .character: "角色"
        case .person: "人物"
        }
    }

    public static func label(for scope: GroupTopicScope) -> String {
        switch scope {
        case .all: "全部小组"
        case .joined: "我加入的小组"
        case .created: "我发起的"
        case .replied: "我回复过的"
        }
    }

    public static func label(for sort: TopicSort) -> String {
        switch sort {
        case .floor: "按楼层"
        case .hot: "按热度"
        case .latest: "最新回复"
        }
    }

    public static func label(for sort: MonoWorkSort) -> String {
        switch sort {
        case .rating: "按评分"
        case .time: "按时间"
        }
    }

    public static func label(for category: IndexCategory) -> String {
        switch category {
        case .subject: "条目"
        case .character: "角色"
        case .person: "人物"
        case .episode: "章节"
        case .blog: "日志"
        case .groupTopic: "小组话题"
        case .subjectTopic: "条目讨论"
        }
    }

    public static func label(for sort: IndexEntrySort) -> String {
        switch sort {
        case .order: "默认排序"
        case .rating: "按评分"
        }
    }
}
