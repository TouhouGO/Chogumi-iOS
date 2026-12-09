import ChogumiModel
import Foundation

public extension CollectionType {
    /// 按条目类型动词派生收藏状态中文名（看 / 读 / 听 / 玩）。
    func displayLabel(for subjectType: SubjectType?) -> String {
        let verb = subjectTypeSpec(subjectType).verb
        switch self {
        case .unknown:
            return "未知"
        case .wish:
            return switch verb {
            case .watch: "想看"
            case .read: "想读"
            case .listen: "想听"
            case .play: "想玩"
            }
        case .done:
            return switch verb {
            case .watch: "看过"
            case .read: "读过"
            case .listen: "听过"
            case .play: "玩过"
            }
        case .doing:
            return switch verb {
            case .watch: "在看"
            case .read: "在读"
            case .listen: "在听"
            case .play: "在玩"
            }
        case .onHold:
            return "搁置"
        case .dropped:
            return "抛弃"
        }
    }
    /// 按条目类型派生「标为看过 / 标为读过 / 标为听过 / 标为玩过」完结动作文案。
    func markDoneLabel(for subjectType: SubjectType?) -> String {
        "标为\(CollectionType.done.displayLabel(for: subjectType))"
    }

    /// 进度与收藏弹窗使用的五态展示顺序（想看 / 在看 / 看过 / 搁置 / 抛弃）。
    static let progressDisplayOrder: [CollectionType] = [.wish, .doing, .done, .onHold, .dropped]

    /// 「谁在看」收藏者面板使用的五态状态机顺序（默认落在首位「在看」，不含「全部 / 最近」）。
    static let collectorFilterOrder: [CollectionType] = [.doing, .done, .wish, .onHold, .dropped]
}

/// 相对播出天数唯一便捷映射：`0 -> "今天"`、`1 -> "明天"`、`n -> "\(n) 天后"`。
public func dayOffsetLabel(daysUntil: Int) -> String {
    ChogumiTextFormatting.dayOffsetLabel(daysUntil: daysUntil)
}

/// 剧集进度唯一便捷文案（`"第 N 集"`，不含千分位逗号）。
public func episodeProgressLabel(_ sort: Double) -> String {
    ChogumiTextFormatting.episodeProgressLabel(sort)
}

/// 书籍进度唯一便捷文案（`"第 N 话"` / `"第 N 卷"`，不含千分位逗号）。
public func bookProgressLabel(unit: BookUnit, value: Int) -> String {
    ChogumiTextFormatting.bookProgressLabel(unit: unit, value: value)
}

/// 列表行进度文案（如 `"看过 12 / 24 集"`、`"读过 5 / 12 话"`）；未就绪或无进度时返回 `nil`。
public func collectionProgressLabel(_ count: ProgressCount) -> String? {
    guard case .known(let unit, let current, let total) = count else {
        return nil
    }
    let hasTotal = total > 0
    switch unit {
    case nil:
        return hasTotal
            ? "看过 \(String(current)) / \(String(total)) 集"
            : "看过 \(String(current)) 集"
    case .ep:
        return hasTotal
            ? "读过 \(String(current)) / \(String(total)) 话"
            : "读过 \(String(current)) 话"
    case .vol:
        return hasTotal
            ? "读过 \(String(current)) / \(String(total)) 卷"
            : "读过 \(String(current)) 卷"
    }
}

/// Bangumi 1–10 档评分等级文案（`1 -> "不忍直视"` .. `10 -> "超神作"`；其余返回空串）。
public func ratingLevelName(for score: Int) -> String {
    switch score {
    case 1: "不忍直视"
    case 2: "很差"
    case 3: "差"
    case 4: "较差"
    case 5: "不过不失"
    case 6: "还行"
    case 7: "推荐"
    case 8: "力荐"
    case 9: "神作"
    case 10: "超神作"
    default: ""
    }
}

public extension BookUnit {
    var displayLabel: String {
        switch self {
        case .ep: "话"
        case .vol: "卷"
        }
    }
}

public enum EpisodeDisplayText {
    public static func typeLabel(_ type: Int) -> String? {
        switch type {
        case EpisodeType.normal: "本篇"
        case EpisodeType.special: "特别篇"
        case EpisodeType.op: "OP"
        case EpisodeType.ed: "ED"
        case EpisodeType.pre: "预告"
        case EpisodeType.mad: "MAD"
        case EpisodeType.other: "其他"
        default: nil
        }
    }

    public static func weekdayLabel(_ isoWeekday: Int) -> String {
        switch isoWeekday {
        case 1: "周一"
        case 2: "周二"
        case 3: "周三"
        case 4: "周四"
        case 5: "周五"
        case 6: "周六"
        case 7: "周日"
        default: ""
        }
    }
}
