import ChogumiModel
import Foundation

public extension SubjectRelationWeight {
    var displayLabel: String {
        switch self {
        case .main: "主线"
        case .derivative: "衍生"
        case .musicAndMerch: "音乐与周边"
        case .other: "客串与其他"
        }
    }
}

public extension SubjectRelationKind {
    var displayLabel: String {
        switch self {
        case .adaptation: "改编"
        case .prequel: "前传"
        case .sequel: "续集"
        case .parentStory: "主线故事"
        case .series: "系列"
        case .summary: "总集篇"
        case .fullStory: "全集"
        case .sideStory: "番外篇"
        case .alternativeVersion: "不同演绎"
        case .sameSetting: "相同世界观"
        case .spinOff: "衍生"
        case .offprint: "单行本"
        case .version: "不同版本"
        case .ost: "原声集"
        case .openingSong: "片头曲"
        case .endingSong: "片尾曲"
        case .insertSong: "插入歌"
        case .characterSong: "角色歌"
        case .imageSong: "印象曲"
        case .drama: "广播剧"
        case .album: "画集"
        case .character: "角色出演"
        case .alternativeSetting: "不同世界观"
        case .collaboration: "联动"
        case .mainVersion: "本体"
        case .dlc: "资料片"
        case .collection: "合集"
        case .inCollection: "收录于"
        case .other: "其他"
        }
    }
}

public extension CastRole {
    var displayLabel: String {
        switch self {
        case .main: "主角"
        case .supporting: "配角"
        case .guest: "客串"
        case .extra: "闲角"
        case .narrator: "旁白"
        }
    }
}

public extension ControversyTier {
    var displayLabel: String {
        switch self {
        case .unanimous: "众口一词"
        case .concentrated: "评价集中"
        case .someDisagreement: "略有分歧"
        case .mixed: "褒贬不一"
        case .polarized: "两极分化"
        }
    }
}

public extension AirPhase {
    var displayLabel: String {
        switch self {
        case .before: "放送前"
        case .airing: "放送中"
        case .after: "完结后"
        }
    }
}

public extension PaceUnit {
    var displayLabel: String {
        switch self {
        case .day: "每天"
        case .week: "每周"
        case .month: "每月"
        }
    }
}

public extension HomeSection {
    var displayLabel: String {
        switch self {
        case .toWatch: "待看"
        case .scheduleOnly: "追更时间表"
        case .continue: "继续"
        case .inProgress: "也在进行"
        }
    }
}
