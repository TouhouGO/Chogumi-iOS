#if DEBUG
import ChogumiModel
import ChogumiUI
import Foundation
import SwiftUI
import UIKit

/// 逐项照抄原型脚本 `DD` 对象的示例数据与离线预览封面提供器，仅用于 `#Preview` 与开发比对。
enum CareerStoryFixtures {
    static let ownerHandle = "@1183252"
    static let otherNick = "椎名"

    // MARK: - 示例作品表（与原型 C / NAMES 对齐）

    private static let animeNames: [String] = [
        "航海王", "黑色五叶草 第二季", "罗小黑战记 学前篇", "学生会也有洞！",
        "冰之城墙 第二季", "名侦探柯南", "乱马1/2 第三季", "青之芦苇 第二季",
        "药屋少女的呢喃 第三季", "熊出没之神奇宝物 第二季", "某暗部的少女共栖", "决斗大师 LOST",
        "探险时光：支线任务 第二季", "闹鬼酒店 第二季", "大王饶命 第三季", "黑暗学院 第二季",
        "啵普与帕噗与珀尔嗒", "龙珠超 比鲁斯", "FX战士久留美", "受心上人所托来做恋爱药的魔女",
        "罗德岛学院", "转生就是剑 第二季", "降世神通：七个避风港", "野生的大魔王出现了！第二季",
        "魔法姐妹露露特莉莉", "罗梅莉亚战记", "猫猫的呢喃 第三季", "世界最强的魔女，就此开始",
        "数码宝贝30周年纪念", "极道寿司次郎！", "青之箱 第二季", "黑暗召唤师在地下恋爱中",
        "大理寺日志 第三季", "魔法★探险家", "钻石王牌 act2 第二季", "魔法少女育成计划 restart",
        "魔法骑士雷阿斯", "牧神记5", "梦境世界", "夜樱家的大作战 第二季",
    ]

    private static let bookNames: [String] = [
        "葬送的芙莉莲", "间谍过家家", "三体", "电锯人",
        "药屋少女的呢喃", "孤独摇滚！", "进击的巨人", "狼与香辛料",
    ]

    private static let gameNames: [String] = [
        "女神异闻录：夜幕魅影", "最终幻想14", "艾尔登法环", "集合啦！动物森友会",
        "命运石之门 比翼恋理的爱人", "空洞骑士", "星布谷地", "超级马力欧兄弟 惊奇",
        "绯色的碎片",
    ]

    private static let musicNames: [String] = [
        "祝福", "ClariS BEST Pink Moon", "Aimer Live in 武道馆", "LiSA BEST -Day-",
        "燃えろ！東方ブラスバンド", "HYSTERIA", "鬼灭之刃 原声", "THE BOOK 2",
    ]

    private static let realNames: [String] = [
        "半泽直树", "非自然死亡", "重启人生", "孤独的美食家",
        "请回答1988", "绝命毒师", "漫长的季节", "沙丘2",
    ]

    private static func previewCoverKey(domain: String, index: Int, square: Bool = false) -> String {
        "preview://\(domain)/\(square ? "sq" : "v")/\(index)"
    }

    private static func makeSubjects(
        domain: String,
        type: SubjectType,
        names: [String],
        squareIndices: Set<Int> = []
    ) -> [SubjectBo] {
        names.enumerated().map { idx, name in
            let isSquare = squareIndices.contains(idx) || type == .music
            return SubjectBo(
                id: type.rawValue * 1_000 + idx + 1,
                type: type,
                name: name,
                nameCn: name,
                date: "1994-04-01",
                imageLarge: previewCoverKey(domain: domain, index: idx, square: isSquare),
                ratingScore: 8.2,
                ratingRank: 120 + idx * 15,
                collectionTotal: 300 + idx * 200,
                eps: type == .anime || type == .real ? 24 : nil,
                volumes: type == .book ? (idx == 6 ? 34 : 12) : nil
            )
        }
    }

    static let statistics: CareerStatistics = buildStatistics()

    private static func buildStatistics() -> CareerStatistics {
        let animeSubjects = makeSubjects(domain: "anime", type: .anime, names: animeNames)
        let bookSubjects = makeSubjects(domain: "book", type: .book, names: bookNames)
        let gameSubjects = makeSubjects(domain: "game", type: .game, names: gameNames, squareIndices: [7, 8])
        let musicSubjects = makeSubjects(domain: "music", type: .music, names: musicNames)
        let realSubjects = makeSubjects(domain: "real", type: .real, names: realNames)

        // 构建确定性的 2026 年轮（与原型 241 天 / 1,146 集 / 最长连续 37 天 / 8 月 15 日 26 集一致）
        let ring2026 = makeFixtureYearRing(year: 2026, activeDays: 241, totalEpisodes: 1_146, longestStreak: 37)
        let ring2025 = makeFixtureYearRing(year: 2025, activeDays: 198, totalEpisodes: 882, longestStreak: 24)
        let spans = makeFixtureSpans()
        let sharedRhythm = WatchRhythm(
            rings: [ring2025, ring2026],
            hours: [62, 48, 21, 8, 3, 1, 1, 2, 4, 6, 9, 14, 22, 18, 15, 17, 20, 26, 34, 41, 55, 72, 96, 108],
            weekdays: [60, 72, 68, 81, 95, 134, 112],
            nightShare: 41,
            lagTiers: [38, 24, 11, 9, 18],
            chaseShare: 38,
            spans: spans,
            medianSpanDays: 9
        )

        let lineup = Lineup(
            voiceActors: [
                LineupCount(name: LineupName(id: 1, name: "花泽香菜", avatarURL: nil), works: 41),
                LineupCount(name: LineupName(id: 2, name: "神谷浩史", avatarURL: nil), works: 37),
                LineupCount(name: LineupName(id: 3, name: "泽城美雪", avatarURL: nil), works: 33),
                LineupCount(name: LineupName(id: 4, name: "悠木碧", avatarURL: nil), works: 31),
                LineupCount(name: LineupName(id: 5, name: "杉田智和", avatarURL: nil), works: 29),
                LineupCount(name: LineupName(id: 6, name: "早见沙织", avatarURL: nil), works: 27),
                LineupCount(name: LineupName(id: 7, name: "宫野真守", avatarURL: nil), works: 26),
                LineupCount(name: LineupName(id: 8, name: "钉宫理惠", avatarURL: nil), works: 24),
                LineupCount(name: LineupName(id: 9, name: "小野大辅", avatarURL: nil), works: 22),
            ],
            studios: [
                LineupCount(name: LineupName(id: 101, name: "京都动画", avatarURL: nil), works: 28),
                LineupCount(name: LineupName(id: 102, name: "MADHOUSE", avatarURL: nil), works: 24),
                LineupCount(name: LineupName(id: 103, name: "Production I.G", avatarURL: nil), works: 21),
            ]
        )

        let sharedGenres: [RankedStatistic] = [
            RankedStatistic(label: "科幻", count: 142),
            RankedStatistic(label: "日常", count: 121),
            RankedStatistic(label: "悬疑", count: 88),
            RankedStatistic(label: "机战", count: 64),
            RankedStatistic(label: "恋爱", count: 59),
            RankedStatistic(label: "奇幻", count: 51),
        ]
        let sharedGenreRatings: [String: Double] = [
            "科幻": 7.2, "日常": 6.9, "悬疑": 7.4, "机战": 7.0, "恋爱": 6.3, "奇幻": 6.6,
        ]

        // 全部 (overall)
        let overall = CollectionStatistics(
            totalCount: 1_284,
            ratedCount: 560,
            averageRating: 6.84,
            statusCounts: [.done: 912, .doing: 23, .wish: 254, .onHold: 46, .dropped: 49],
            scoreCounts: makeScoreCounts([2, 3, 9, 24, 61, 118, 164, 121, 46, 12]),
            topRated: [
                RatedSubject(subject: animeSubjects[8], score: 10),
                RatedSubject(subject: animeSubjects[3], score: 10),
                RatedSubject(subject: animeSubjects[0], score: 9),
                RatedSubject(subject: animeSubjects[4], score: 9),
                RatedSubject(subject: animeSubjects[7], score: 9),
            ],
            coverPicks: makeMixedAllCovers(anime: animeSubjects, music: musicSubjects, game: gameSubjects),
            genreCounts: sharedGenres,
            formCounts: [
                RankedStatistic(label: "TV", count: 412),
                RankedStatistic(label: "剧场版", count: 63),
                RankedStatistic(label: "OVA", count: 41),
                RankedStatistic(label: "WEB", count: 22),
            ],
            genreRatings: sharedGenreRatings,
            timeMachine: makeTimeMachine(
                rows: [(1980, 12), (1990, 47), (2000, 186), (2010, 164), (2020, 503)],
                still: animeSubjects[36],
                stillYear: 1994,
                averageLag: 6.2
            ),
            popularity: makePopularity(
                median: 3_412,
                picks: [(animeSubjects[9], 187), (animeSubjects[16], 243), (animeSubjects[11], 296)],
                tiers: [41, 118, 236, 517, 0]
            ),
            rhythm: sharedRhythm,
            lineup: lineup,
            ratingVerdict: RatingVerdict(ratedCount: 560, myAverage: 6.84, publicAverage: 7.31, gap: -0.47),
            finishRate: 95,
            episodeProgress: 6_412,
            volumeProgress: 734,
            chapterProgress: 2_180,
            watchTime: WatchTime(minutes: 1_979 * 60 + 24, estimated: true),
            careerSpan: CareerSpan(startYear: 2014, endYear: 2026, days: 4_412),
            formCovers: ["TV": animeSubjects[7]]
        )

        // 动画
        let animeStats = CollectionStatistics(
            totalCount: 842,
            ratedCount: 402,
            averageRating: 6.91,
            statusCounts: [.done: 538, .doing: 14, .wish: 212, .onHold: 31, .dropped: 47],
            scoreCounts: makeScoreCounts([1, 2, 7, 18, 44, 86, 121, 88, 30, 5]),
            topRated: [
                RatedSubject(subject: animeSubjects[8], score: 10),
                RatedSubject(subject: animeSubjects[9], score: 10),
                RatedSubject(subject: animeSubjects[10], score: 9),
                RatedSubject(subject: animeSubjects[11], score: 9),
                RatedSubject(subject: animeSubjects[12], score: 9),
            ],
            coverPicks: animeSubjects,
            genreCounts: sharedGenres,
            formCounts: [
                RankedStatistic(label: "TV", count: 412),
                RankedStatistic(label: "剧场版", count: 63),
                RankedStatistic(label: "OVA", count: 41),
                RankedStatistic(label: "WEB", count: 22),
                RankedStatistic(label: "OAD", count: 14),
                RankedStatistic(label: "短片", count: 9),
                RankedStatistic(label: "泡面番", count: 6),
                RankedStatistic(label: "特摄", count: 3),
            ],
            genreRatings: sharedGenreRatings,
            timeMachine: makeTimeMachine(
                rows: [(1980, 9), (1990, 38), (2000, 121), (2010, 140), (2020, 230)],
                still: animeSubjects[36],
                stillYear: 1994,
                averageLag: 5.8
            ),
            popularity: makePopularity(
                median: 4_120,
                picks: [(animeSubjects[9], 187), (animeSubjects[16], 243), (animeSubjects[11], 296)],
                tiers: [41, 118, 236, 517, 0]
            ),
            rhythm: sharedRhythm,
            lineup: lineup,
            ratingVerdict: RatingVerdict(ratedCount: 402, myAverage: 6.91, publicAverage: 7.36, gap: -0.45),
            finishRate: 92,
            episodeProgress: 6_064,
            watchTime: WatchTime(minutes: 1_567 * 60 + 12, estimated: true),
            careerSpan: CareerSpan(startYear: 2014, endYear: 2026, days: 4_412),
            formCovers: [
                "TV": animeSubjects[7],
                "剧场版": animeSubjects[3],
                "OVA": animeSubjects[5],
                "WEB": animeSubjects[9],
            ]
        )

        // 书籍
        let bookStats = CollectionStatistics(
            totalCount: 318,
            ratedCount: 142,
            averageRating: 7.08,
            statusCounts: [.done: 187, .doing: 5, .wish: 96, .onHold: 12, .dropped: 18],
            scoreCounts: makeScoreCounts([0, 1, 2, 6, 14, 31, 44, 30, 11, 3]),
            topRated: [
                RatedSubject(subject: bookSubjects[0], score: 10),
                RatedSubject(subject: bookSubjects[1], score: 10),
                RatedSubject(subject: bookSubjects[2], score: 9),
                RatedSubject(subject: bookSubjects[3], score: 9),
                RatedSubject(subject: bookSubjects[4], score: 9),
            ],
            coverPicks: bookSubjects,
            genreCounts: [
                RankedStatistic(label: "奇幻", count: 82),
                RankedStatistic(label: "校园", count: 64),
                RankedStatistic(label: "悬疑", count: 48),
                RankedStatistic(label: "恋爱", count: 39),
                RankedStatistic(label: "日常", count: 31),
                RankedStatistic(label: "科幻", count: 24),
            ],
            formCounts: [
                RankedStatistic(label: "漫画", count: 112),
                RankedStatistic(label: "轻小说", count: 46),
                RankedStatistic(label: "小说", count: 24),
                RankedStatistic(label: "画集", count: 5),
            ],
            genreRatings: ["奇幻": 7.3, "校园": 7.0, "悬疑": 7.5, "恋爱": 6.8, "日常": 7.1, "科幻": 7.2],
            timeMachine: makeTimeMachine(
                rows: [(1990, 6), (2000, 28), (2010, 96), (2020, 57)],
                still: bookSubjects[7],
                stillYear: 1996,
                averageLag: 9.4
            ),
            popularity: makePopularity(
                median: 1_208,
                picks: [(bookSubjects[7], 96), (bookSubjects[2], 141), (bookSubjects[5], 233)],
                tiers: [41, 118, 236, 517, 0]
            ),
            ratingVerdict: RatingVerdict(ratedCount: 142, myAverage: 7.08, publicAverage: 7.05, gap: 0.03),
            finishRate: 91,
            volumeProgress: 734,
            chapterProgress: 2_180,
            careerSpan: CareerSpan(startYear: 2016, endYear: 2026, days: 3_620),
            longestBookSeries: LongestBookSeries(subject: bookSubjects[6], volumes: 34),
            formCovers: [
                "漫画": bookSubjects[1],
                "轻小说": bookSubjects[3],
                "小说": bookSubjects[5],
                "画集": bookSubjects[7],
            ]
        )

        // 游戏
        let gameStats = CollectionStatistics(
            totalCount: 191,
            ratedCount: 88,
            averageRating: 7.64,
            statusCounts: [.done: 96, .doing: 3, .wish: 64, .onHold: 9, .dropped: 19],
            scoreCounts: makeScoreCounts([0, 0, 1, 2, 5, 9, 18, 29, 17, 7]),
            topRated: [
                RatedSubject(subject: gameSubjects[2], score: 10),
                RatedSubject(subject: gameSubjects[3], score: 10),
                RatedSubject(subject: gameSubjects[4], score: 9),
                RatedSubject(subject: gameSubjects[5], score: 9),
                RatedSubject(subject: gameSubjects[6], score: 9),
            ],
            coverPicks: gameSubjects,
            formCounts: [
                RankedStatistic(label: "Switch", count: 38),
                RankedStatistic(label: "PC", count: 31),
                RankedStatistic(label: "PS5", count: 17),
                RankedStatistic(label: "手游", count: 10),
            ],
            timeMachine: makeTimeMachine(
                rows: [(2000, 11), (2010, 48), (2020, 37)],
                still: gameSubjects[4],
                stillYear: 2008,
                averageLag: 3.1
            ),
            popularity: makePopularity(
                median: 862,
                picks: [(gameSubjects[6], 58), (gameSubjects[4], 112), (gameSubjects[1], 190)],
                tiers: [41, 118, 236, 517, 0]
            ),
            ratingVerdict: RatingVerdict(ratedCount: 88, myAverage: 7.64, publicAverage: 7.21, gap: 0.43),
            finishRate: 83,
            careerSpan: CareerSpan(startYear: 2015, endYear: 2026, days: 4_010),
            formCovers: [
                "Switch": gameSubjects[7],
                "PC": gameSubjects[2],
                "PS5": gameSubjects[1],
                "手游": gameSubjects[0],
            ]
        )

        // 音乐
        let musicStats = CollectionStatistics(
            totalCount: 86,
            ratedCount: 44,
            averageRating: 7.52,
            statusCounts: [.done: 61, .doing: 1, .wish: 22, .onHold: 0, .dropped: 2],
            scoreCounts: makeScoreCounts([0, 0, 0, 1, 3, 6, 12, 14, 6, 2]),
            topRated: [
                RatedSubject(subject: musicSubjects[7], score: 10),
                RatedSubject(subject: musicSubjects[0], score: 10),
                RatedSubject(subject: musicSubjects[1], score: 9),
                RatedSubject(subject: musicSubjects[2], score: 9),
                RatedSubject(subject: musicSubjects[3], score: 9),
            ],
            coverPicks: musicSubjects,
            formCounts: [
                RankedStatistic(label: "专辑", count: 27),
                RankedStatistic(label: "单曲", count: 21),
                RankedStatistic(label: "原声", count: 11),
                RankedStatistic(label: "角色歌", count: 2),
            ],
            timeMachine: makeTimeMachine(
                rows: [(2000, 7), (2010, 33), (2020, 21)],
                still: musicSubjects[4],
                stillYear: 2009,
                averageLag: 4.0
            ),
            popularity: makePopularity(
                median: 391,
                picks: [(musicSubjects[4], 22), (musicSubjects[5], 47), (musicSubjects[6], 80)],
                tiers: [41, 118, 236, 517, 0]
            ),
            ratingVerdict: RatingVerdict(ratedCount: 44, myAverage: 7.52, publicAverage: 7.63, gap: -0.11),
            finishRate: 97,
            careerSpan: CareerSpan(startYear: 2017, endYear: 2026, days: 3_240),
            formCovers: [
                "专辑": musicSubjects[7],
                "单曲": musicSubjects[0],
                "原声": musicSubjects[6],
                "角色歌": musicSubjects[1],
            ]
        )

        // 三次元
        let realStats = CollectionStatistics(
            totalCount: 84,
            ratedCount: 28,
            averageRating: 6.62,
            statusCounts: [.done: 30, .doing: 4, .wish: 41, .onHold: 3, .dropped: 6],
            scoreCounts: makeScoreCounts([0, 0, 1, 2, 4, 7, 8, 4, 2, 0]),
            topRated: [
                RatedSubject(subject: realSubjects[1], score: 9),
                RatedSubject(subject: realSubjects[2], score: 9),
                RatedSubject(subject: realSubjects[3], score: 9),
                RatedSubject(subject: realSubjects[4], score: 9),
                RatedSubject(subject: realSubjects[5], score: 9),
            ],
            coverPicks: realSubjects,
            genreCounts: [
                RankedStatistic(label: "悬疑", count: 12),
                RankedStatistic(label: "日常", count: 8),
                RankedStatistic(label: "美食", count: 5),
            ],
            formCounts: [
                RankedStatistic(label: "电视剧", count: 19),
                RankedStatistic(label: "电影", count: 9),
                RankedStatistic(label: "纪录片", count: 2),
            ],
            timeMachine: makeTimeMachine(
                rows: [(1990, 2), (2000, 5), (2010, 15), (2020, 8)],
                still: realSubjects[4],
                stillYear: 1998,
                averageLag: 7.5
            ),
            popularity: makePopularity(
                median: 2_904,
                picks: [(realSubjects[6], 402), (realSubjects[2], 611), (realSubjects[3], 887)],
                tiers: [41, 118, 236, 517, 0]
            ),
            rhythm: sharedRhythm,
            ratingVerdict: RatingVerdict(ratedCount: 28, myAverage: 6.62, publicAverage: 7.41, gap: -0.79),
            finishRate: 83,
            episodeProgress: 618,
            watchTime: WatchTime(minutes: 412 * 60 + 36, estimated: true),
            careerSpan: CareerSpan(startYear: 2018, endYear: 2026, days: 2_890),
            formCovers: [
                "电视剧": realSubjects[0],
                "电影": realSubjects[7],
                "纪录片": realSubjects[3],
            ]
        )

        return CareerStatistics(
            byType: [
                .anime: animeStats,
                .book: bookStats,
                .game: gameStats,
                .music: musicStats,
                .real: realStats,
            ],
            overall: overall
        )
    }

    static func makeContext(
        domain: CareerStoryDomain = .all,
        phase: CareerStoryPhase = .settled,
        isSelf: Bool = true,
        publicRatings: Bool = true
    ) -> CareerStoryChapterContext {
        CareerStoryChapterContext(
            domain: domain,
            statistics: statistics,
            displayName: isSelf ? ownerHandle : otherNick,
            handleText: isSelf ? ownerHandle : otherNick,
            isSelf: isSelf,
            publicRatings: publicRatings,
            phase: phase,
            elapsed: phase == .settled ? 60.0 : 0.0,
            reduceMotion: false,
            isShareExport: false,
            selectedRingYear: 2026,
            preloadedCovers: previewCoverImages,
            onSelectDomain: { _ in },
            onStepRingYear: { _ in },
            onShare: {},
            onReplay: {}
        )
    }

    // MARK: - 确定性本地封面渲染（预览零断网、零空白块）

    static let previewCoverImages: [String: UIImage] = {
        var result: [String: UIImage] = [:]
        let configs: [(String, Int, Bool)] = [
            ("anime", 40, false),
            ("book", 8, false),
            ("game", 9, false),
            ("game", 9, true),
            ("music", 8, true),
            ("real", 8, false),
        ]
        for (domainIndex, (domain, count, isSquare)) in configs.enumerated() {
            for idx in 0..<count {
                let key = previewCoverKey(domain: domain, index: idx, square: isSquare)
                let seed = UInt64(domainIndex + 1) &* 1_009 &+ UInt64(idx + 1) &* 73
                result[key] = renderPosterArtwork(seed: seed, isSquare: isSquare)
            }
        }
        return result
    }()

    private static func renderPosterArtwork(seed: UInt64, isSquare: Bool) -> UIImage {
        let size = isSquare ? CGSize(width: 240, height: 240) : CGSize(width: 240, height: 320)
        let renderer = UIGraphicsImageRenderer(size: size)
        let hueA = CGFloat(seed % 360) / 360.0
        let hueB = CGFloat((seed &+ 46) % 360) / 360.0
        let hueC = CGFloat((seed &+ 170) % 360) / 360.0
        let c1 = UIColor(hue: hueA, saturation: 0.62, brightness: 0.56, alpha: 1.0)
        let c2 = UIColor(hue: hueB, saturation: 0.72, brightness: 0.24, alpha: 1.0)
        let c3 = UIColor(hue: hueC, saturation: 0.55, brightness: 0.85, alpha: 0.65)

        return renderer.image { ctx in
            let colors = [c1.cgColor, c2.cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                ctx.cgContext.drawLinearGradient(
                    gradient,
                    start: .zero,
                    end: CGPoint(x: size.width, y: size.height),
                    options: []
                )
            }
            ctx.cgContext.setFillColor(c3.cgColor)
            let spanX = max(1, UInt64(size.width * 0.6))
            let spanY = max(1, UInt64(size.height * 0.5))
            let orbX = CGFloat((seed &* 31) % spanX) + size.width * 0.15
            let orbY = CGFloat((seed &* 19) % spanY) + size.height * 0.15
            let orbR = min(size.width, size.height) * 0.36
            ctx.cgContext.fillEllipse(in: CGRect(x: orbX - orbR, y: orbY - orbR, width: orbR * 2, height: orbR * 2))

            ctx.cgContext.setFillColor(UIColor(white: 1.0, alpha: 0.18).cgColor)
            ctx.cgContext.fill(CGRect(x: 18, y: size.height - 54, width: size.width * 0.58, height: 10))
            ctx.cgContext.fill(CGRect(x: 18, y: size.height - 36, width: size.width * 0.36, height: 8))
        }
    }

    // MARK: - 内部构建辅助

    private static func makeScoreCounts(_ counts: [Int]) -> [Int: Int] {
        var map: [Int: Int] = [:]
        for (idx, val) in counts.enumerated() where val > 0 {
            map[idx + 1] = val
        }
        return map
    }

    private static func makeMixedAllCovers(
        anime: [SubjectBo],
        music: [SubjectBo],
        game: [SubjectBo]
    ) -> [SubjectBo] {
        var list = anime
        if list.count > 10 {
            list[3] = music[0]
            list[6] = music[1]
            list[11] = game[7]
            list[14] = music[7]
        }
        return list
    }

    private static func makeTimeMachine(
        rows: [(Int, Int)],
        still: SubjectBo,
        stillYear: Int,
        averageLag: Double
    ) -> TimeMachine {
        let datedStill = SubjectBo(
            id: still.id,
            type: still.type,
            name: still.name,
            nameCn: still.nameCn,
            date: "\(String(stillYear))-04-01",
            imageLarge: still.imageLarge,
            ratingScore: still.ratingScore
        )
        var cells: [TimeMachineCell] = []
        for (idx, row) in rows.enumerated() {
            var subjects: [SubjectBo] = []
            if idx == 0 {
                subjects.append(datedStill)
                if row.1 > 1 {
                    subjects.append(contentsOf: Array(repeating: still, count: row.1 - 1))
                }
            } else {
                subjects = Array(repeating: still, count: row.1)
            }
            cells.append(TimeMachineCell(decade: row.0, year: 2026, subjects: subjects))
        }
        return TimeMachine(
            years: [2019, 2020, 2021, 2022, 2023, 2024, 2025, 2026],
            decades: rows.map(\.0),
            cells: cells,
            averageLag: averageLag
        )
    }

    private static func makePopularity(
        median: Int,
        picks: [(SubjectBo, Int)],
        tiers: [Int]
    ) -> Popularity {
        let points = picks.map {
            PopularityPoint(subjectId: $0.0.id, title: $0.0.displayName, members: $0.1, status: .done)
        }
        return Popularity(
            points: points,
            medianMembers: median,
            niche: picks.map(\.0),
            rankTiers: tiers
        )
    }

    private static func makeFixtureYearRing(
        year: Int,
        activeDays: Int,
        totalEpisodes: Int,
        longestStreak: Int
    ) -> YearRing {
        var days: [BangumiSite.CalendarDay: WatchDay] = [:]
        var rnd = 7 + year
        func nextRand() -> Double {
            rnd = (rnd * 9301 + 49297) % 233280
            return Double(rnd) / 233280.0
        }
        let jan1 = BangumiSite.CalendarDay(year: year, month: 1, day: 1, isoWeekday: 4)
        var busiest = BangumiSite.CalendarDay(year: year, month: 8, day: 15, isoWeekday: 6)
        for d in 0..<334 {
            let day = jan1.addingDays(d)
            if d == 226 {
                busiest = day
                days[day] = WatchDay(episodes: 26, titles: ["药屋少女的呢喃"])
            } else {
                let x = nextRand()
                let eps = x < 0.28 ? 0 : (x < 0.55 ? 1 : (x < 0.78 ? 3 : (x < 0.93 ? 6 : 10)))
                if eps > 0 {
                    days[day] = WatchDay(episodes: eps, titles: ["药屋少女的呢喃"])
                }
            }
        }
        return YearRing(
            year: year,
            days: days,
            episodes: totalEpisodes,
            activeDays: activeDays,
            longestStreak: longestStreak,
            busiestDay: busiest
        )
    }

    private static func makeFixtureSpans() -> [WatchSpan] {
        let base = BangumiSite.CalendarDay(year: 2026, month: 1, day: 1, isoWeekday: 4)
        let layouts: [(Int, Int)] = [
            (0, 26), (8, 9), (14, 40), (30, 14), (38, 8),
            (46, 22), (60, 12), (66, 30), (72, 6), (80, 16),
        ]
        return layouts.enumerated().map { idx, pair in
            let start = base.addingDays(pair.0)
            let end = base.addingDays(pair.0 + pair.1)
            return WatchSpan(
                subjectId: idx + 1,
                title: animeNames[idx],
                start: start,
                end: end,
                days: [start: 2, end: 2]
            )
        }
    }
}
#endif
