import ChogumiModel
import Foundation

/// 偏好设置、进度排序、统计模块与表情家族的唯一中文展示文案映射。
public enum PreferencesAndStatsDisplayText {
    public static func label(for sort: ProgressSort) -> String {
        switch sort {
        case .recent: "最近操作"
        case .latestAired: "最近更新"
        case .date: "作品日期"
        case .title: "名称"
        case .publicRating: "大众评分"
        case .myRating: "我的评分"
        }
    }

    public static func label(for mode: ThemeMode) -> String {
        switch mode {
        case .followSystem: "跟随系统"
        case .light: "浅色"
        case .dark: "深色"
        }
    }

    public static func label(for preset: ThemePreset) -> String {
        switch preset {
        case .cobalt: "钴蓝"
        case .mono: "黑白"
        case .ink: "砚墨"
        case .cinnabar: "朱砂"
        case .fuchsia: "茜紫"
        case .violet: "藤紫"
        case .indigo: "群青"
        case .peacock: "孔雀"
        case .pine: "青松"
        case .mocha: "摩卡"
        }
    }

    public static func label(for mode: ExperienceMode) -> String {
        switch mode {
        case .full: "完整模式"
        case .focus: "专注模式"
        }
    }

    public static func label(for quality: CoverQuality) -> String {
        switch quality {
        case .auto: "自动"
        case .large: "高清"
        case .original: "原图"
        }
    }

    public static func label(for size: ReadingTextSize) -> String {
        switch size {
        case .small: "较小"
        case .standard: "标准"
        case .large: "较大"
        }
    }

    public static func label(for data: StatsData) -> String {
        switch data {
        case .rating: "评分分布"
        case .statusRating: "各状态评分"
        case .collection: "收藏状态"
        case .lifeline: "作品的一生"
        case .episodeDiscussion: "单集讨论热度"
        case .series: "系列作品"
        case .recommendations: "推荐作品"
        case .controversy: "评分争议度"
        case .airPhase: "放送阶段评分"
        case .totalCollects: "阅片量与评分"
        case .regdate: "注册时长与评分"
        case .tags: "热门标签"
        }
    }

    /// 随作品类型动词自适应的统计维度标题（例如「开始读的人去了哪」「每首曲目讨论热度」）。
    public static func title(for data: StatsData, subjectType: SubjectType) -> String {
        switch data {
        case .collection:
            switch subjectType.concreteOrNil {
            case .book: "开始读的人去了哪"
            case .music: "开始听的人去了哪"
            case .game: "开始玩的人去了哪"
            case .anime, .real, .unknown, nil: "开始看的人去了哪"
            }
        case .lifeline:
            "这部作品的一生"
        case .episodeDiscussion:
            subjectType == .music ? "每首曲目讨论热度" : "每集讨论热度"
        case .recommendations:
            "喜欢这部的人也喜欢"
        case .tags:
            "大家打的标签"
        default:
            label(for: data)
        }
    }

    public static func moduleTitle(for module: StatsModule, subjectType: SubjectType) -> String {
        let custom = module.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return custom.isEmpty ? title(for: module.data, subjectType: subjectType) : custom
    }

    /// 26 种统计画法的唯一中文名称。
    public static func label(for drawing: StatsDrawing) -> String {
        switch drawing {
        case .ratingBars: "柱状分布"
        case .ratingRows: "横向比例"
        case .ratingDots: "百点矩阵"
        case .statusRuler: "分数标尺"
        case .statusDelta: "均分差值"
        case .collectionFlow: "桑基流向"
        case .collectionBar: "分段比例"
        case .collectionRing: "环形占比"
        case .lifeline: "生命时间线"
        case .episodeGrid: "热度方格"
        case .episodeBars: "逐集柱图"
        case .episodeLine: "热度曲线"
        case .series: "斜率长轴"
        case .recommendations: "竖版海报行"
        case .controversySpectrum: "五档光谱"
        case .controversyCamps: "阵营对峙"
        case .controversyRidge: "正态山脊"
        case .controversyDial: "刻度表盘"
        case .phaseSlope: "阶段趋势"
        case .phaseDistributions: "三段分布"
        case .collectLine: "趋势折线"
        case .collectStrip: "差值色带"
        case .regdateLine: "趋势折线"
        case .regdateDelta: "均分差值"
        case .tagCloud: "权重词云"
        case .tagRank: "票数排行"
        }
    }

    /// 26 种统计画法对应的已核验 SF Symbols 名称。
    public static func symbolName(for drawing: StatsDrawing) -> String {
        switch drawing {
        case .ratingBars, .episodeBars, .lifeline:
            "chart.bar"
        case .ratingRows, .tagRank:
            "chart.bar.doc.horizontal"
        case .ratingDots:
            "circle.grid.3x3.fill"
        case .statusRuler:
            "ruler"
        case .statusDelta, .regdateDelta:
            "arrow.left.arrow.right"
        case .collectionFlow:
            "point.topleft.down.to.point.bottomright.curvepath"
        case .collectionBar:
            "rectangle.split.3x1"
        case .collectionRing:
            "chart.pie"
        case .episodeGrid:
            "square.grid.3x3.fill"
        case .episodeLine, .phaseSlope, .collectLine, .regdateLine, .series:
            "chart.xyaxis.line"
        case .recommendations:
            "square.grid.2x2"
        case .controversySpectrum:
            "waveform"
        case .controversyCamps:
            "arrow.left.and.right"
        case .controversyRidge, .phaseDistributions:
            "waveform.path.ecg"
        case .controversyDial:
            "gauge.with.needle"
        case .collectStrip:
            "rectangle.split.3x1"
        case .tagCloud:
            "textformat.size"
        }
    }

    public static func symbolName(for data: StatsData) -> String {
        symbolName(for: data.drawings[0])
    }

    public static func label(for tier: ControversyTier) -> String {
        tier.displayLabel
    }

    public static func sigmaRangeDescription(for tier: ControversyTier) -> String {
        switch tier {
        case .unanimous: "σ < 1.0"
        case .concentrated: "σ 1.0–1.2"
        case .someDisagreement: "σ 1.2–1.4"
        case .mixed: "σ 1.4–1.6"
        case .polarized: "σ ≥ 1.6"
        }
    }

    public static func label(for phase: AirPhase) -> String {
        phase.displayLabel
    }

    public static func collectGroupLabel(_ key: Int) -> String {
        switch key {
        case 1: "1"
        case 10: "10-"
        case 50: "10+"
        case 100: "50+"
        case 200: "100+"
        case 500: "200+"
        case 1000: "500+"
        default: "1000+"
        }
    }

    public static func collectGroupRange(_ key: Int) -> String {
        switch key {
        case 1: "1 部"
        case 10: "2–10 部"
        case 50: "11–50 部"
        case 100: "51–100 部"
        case 200: "101–200 部"
        case 500: "201–500 部"
        case 1000: "501–1000 部"
        default: "1000 部以上"
        }
    }

    public static func regdateGroupLabel(_ key: Int) -> String {
        switch key {
        case 10: "10 天"
        case 30: "1 月"
        case 180: "6 月"
        case 365: "1 年"
        case 730: "2 年"
        case 1095: "3 年"
        default: ">3 年"
        }
    }

    public static func regdateGroupSpan(_ key: Int) -> String {
        switch key {
        case 10: "10 天以内"
        case 30: "1 个月以内"
        case 180: "6 个月以内"
        case 365: "1 年以内"
        case 730: "2 年以内"
        case 1095: "3 年以内"
        default: "3 年以上"
        }
    }

    public static func startedCollectionVerb(for type: SubjectType) -> String {
        switch type.concreteOrNil {
        case .book: "开始读"
        case .music: "开始听"
        case .game: "开始玩"
        case .anime, .real, .unknown, nil: "开始看"
        }
    }

    public static func paceLabel(_ pace: CollectPace) -> String {
        switch pace.unit {
        case .day: "日均 +\(String(pace.count)) 收藏"
        case .week: "周均 +\(String(pace.count)) 收藏"
        case .month: "月均 +\(String(pace.count)) 收藏"
        }
    }

    public static func discussionUnitTip(sort: Double, comments: Int, subjectType: SubjectType) -> String {
        let epText = formatEpisodeSort(sort)
        if subjectType == .music {
            return "第 \(epText) 首  \(String(comments)) 条讨论"
        }
        return "第 \(epText) 集  \(String(comments)) 条讨论"
    }

    public static func label(for family: SmileyCatalog.Family) -> String {
        switch family {
        case .tv: "TV"
        case .tvVS: "TV 特别版"
        case .tv500: "TV 500"
        case .classic: "经典"
        case .musume: "班固米娘"
        case .blake: "布莱克"
        case .kaomoji: "颜文字"
        }
    }
}
