import ChogumiModel
import CoreGraphics
import Foundation

/// 内容域在故事页中的展示文案（动词全部从 `CollectionType.displayLabel(for:)` / `subjectTypeSpec` 派生，单一真源）。
public struct CareerStoryDomainCopy: Sendable, Equatable {
    public let domain: CareerStoryDomain
    public let name: String
    public let storyTitle: String
    public let noun: String
    public let doneVerb: String
    public let doingVerb: String
    public let wishVerb: String
    public let unit: String
    public let releaseVerb: String
    public let archiveName: String
    public let formLeadTitle: String
    public let finishWord: String
    public let symbolName: String

    public nonisolated static func of(_ domain: CareerStoryDomain) -> CareerStoryDomainCopy {
        switch domain {
        case .all:
            return CareerStoryDomainCopy(
                domain: .all,
                name: "全部",
                storyTitle: "番组生涯",
                noun: "作品",
                doneVerb: "看完",
                doingVerb: "在追",
                wishVerb: "想看",
                unit: "部",
                releaseVerb: "首播",
                archiveName: "生涯档案",
                formLeadTitle: "收集了",
                finishWord: "完成率",
                symbolName: "square.grid.2x2"
            )
        case .anime:
            return CareerStoryDomainCopy(
                domain: .anime,
                name: "动画",
                storyTitle: "动画生涯",
                noun: "动画",
                doneVerb: CollectionType.done.displayLabel(for: .anime),
                doingVerb: CollectionType.doing.displayLabel(for: .anime),
                wishVerb: CollectionType.wish.displayLabel(for: .anime),
                unit: "部",
                releaseVerb: "首播",
                archiveName: "动画档案",
                formLeadTitle: "看得最多的是",
                finishWord: "完成率",
                symbolName: "tv"
            )
        case .book:
            return CareerStoryDomainCopy(
                domain: .book,
                name: "书籍",
                storyTitle: "书籍生涯",
                noun: "书",
                doneVerb: CollectionType.done.displayLabel(for: .book),
                doingVerb: CollectionType.doing.displayLabel(for: .book),
                wishVerb: CollectionType.wish.displayLabel(for: .book),
                unit: "本",
                releaseVerb: "出版",
                archiveName: "书籍档案",
                formLeadTitle: "读得最多的是",
                finishWord: "读完率",
                symbolName: "book.closed"
            )
        case .game:
            return CareerStoryDomainCopy(
                domain: .game,
                name: "游戏",
                storyTitle: "游戏生涯",
                noun: "游戏",
                doneVerb: CollectionType.done.displayLabel(for: .game),
                doingVerb: CollectionType.doing.displayLabel(for: .game),
                wishVerb: CollectionType.wish.displayLabel(for: .game),
                unit: "款",
                releaseVerb: "发售",
                archiveName: "游戏档案",
                formLeadTitle: "玩得最多的平台是",
                finishWord: "通关率",
                symbolName: "gamecontroller"
            )
        case .music:
            return CareerStoryDomainCopy(
                domain: .music,
                name: "音乐",
                storyTitle: "音乐生涯",
                noun: "音乐",
                doneVerb: CollectionType.done.displayLabel(for: .music),
                doingVerb: CollectionType.doing.displayLabel(for: .music),
                wishVerb: CollectionType.wish.displayLabel(for: .music),
                unit: "张",
                releaseVerb: "发行",
                archiveName: "音乐档案",
                formLeadTitle: "听得最多的是",
                finishWord: "完成率",
                symbolName: "music.note"
            )
        case .real:
            return CareerStoryDomainCopy(
                domain: .real,
                name: "三次元",
                storyTitle: "三次元生涯",
                noun: "剧",
                doneVerb: CollectionType.done.displayLabel(for: .real),
                doingVerb: CollectionType.doing.displayLabel(for: .real),
                wishVerb: CollectionType.wish.displayLabel(for: .real),
                unit: "部",
                releaseVerb: "首播",
                archiveName: "三次元档案",
                formLeadTitle: "看得最多的是",
                finishWord: "完成率",
                symbolName: "film"
            )
        }
    }

    public nonisolated static func of(subjectType: SubjectType) -> CareerStoryDomainCopy {
        of(CareerStoryDomain.from(subjectType))
    }

    /// 动作单字（如「看」「读」「玩」「听」）。
    public nonisolated var singleCharVerb: String {
        switch subjectTypeSpec(domain.subjectType).verb {
        case .watch: "看"
        case .read: "读"
        case .play: "玩"
        case .listen: "听"
        }
    }
}

/// 生涯画像三格数字单项。
public struct CareerPersonaStatCell: Identifiable, Sendable, Equatable, Hashable {
    public let id: String
    public let value: String
    public let label: String

    public nonisolated init(id: String, value: String, label: String) {
        self.id = id
        self.value = value
        self.label = label
    }
}

/// 生涯故事跨章文案与无障碍朗读派生（纯函数，无 UIKit/App 依赖，双平台可测）。
public enum CareerStoryPresentation {
    /// 单章默认停留时长（秒）；`nil` 表示末章不自动结束。
    public nonisolated static func dwellSeconds(for chapter: CareerStoryChapterID) -> Double? {
        switch chapter {
        case .opening: 6.5
        case .doneCount, .watchTime: 7.0
        case .yearRing, .chaseLag, .topRated: 8.0
        case .bookshelf, .finishRate, .watchHours, .ratingTaste, .genreMap, .formStamps, .niche, .timeMachine, .lineup: 7.5
        case .persona: nil
        }
    }

    /// 顶栏展示的章节名（覆盖部分域时在「全部」下补充范围说明）。
    public nonisolated static func chapterTitle(
        for chapter: CareerStoryChapterID,
        domain: CareerStoryDomain
    ) -> String {
        switch chapter {
        case .opening: "片头"
        case .doneCount: "看完了多少"
        case .watchTime: "投入时长"
        case .bookshelf: "书架"
        case .finishRate: domain == .game ? "通关率" : "读完率"
        case .yearRing: domain == .all ? "年轮 动画与三次元" : "年轮"
        case .watchHours: domain == .all ? "几点看 动画与三次元" : "几点看"
        case .chaseLag: domain == .all ? "追得多紧 动画与三次元" : "追得多紧"
        case .ratingTaste: "打分性格"
        case .topRated: "满分之作"
        case .genreMap: "题材版图"
        case .formStamps: "形式"
        case .niche: "冷门度"
        case .timeMachine: "时光机"
        case .lineup: domain == .all ? "阵容 动画" : "阵容"
        case .persona: "生涯画像"
        }
    }

    /// 称谓主语：本人用「你」，他人用对方昵称（绝不使用「TA」）。
    public nonisolated static func subjectPronoun(isSelf: Bool, displayName: String) -> String {
        if isSelf { return "你" }
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "这位用户" : trimmed
    }

    /// 片头首行归属（如「我的」或「椎名 的」）。
    public nonisolated static func openingOwnerPrefix(isSelf: Bool, displayName: String) -> String {
        if isSelf { return "我的" }
        return "\(subjectPronoun(isSelf: false, displayName: displayName)) 的"
    }

    /// 格式化千分位整数（如 `1,284`）。
    public nonisolated static func formatCount(_ value: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = true
        formatter.groupingSeparator = ","
        formatter.groupingSize = 3
        formatter.locale = Locale(identifier: "en_US")
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }

    /// 格式化两位小数（如 `6.84`）。
    public nonisolated static func formatTwoDecimal(_ value: Double) -> String {
        String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), value)
    }

    /// 格式化一位小数（如 `6.2`）。
    public nonisolated static func formatOneDecimal(_ value: Double) -> String {
        String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), value)
    }

    /// 格式化与大众的差值（使用真减号 `−`）。
    public nonisolated static func formatRatingGap(_ gap: Double) -> String {
        let prefix = gap < 0 ? "−" : "+"
        return "\(prefix)\(formatTwoDecimal(abs(gap)))"
    }

    /// 将画像文案拆为印章内两行（如「挑剔的科幻迷」→ `("挑剔的", "科幻迷")`）。
    public nonisolated static func sealLines(for persona: CareerPersona) -> (top: String, bottom: String) {
        let full = CareerCardPresentation.personaText(persona)
        if let trait = persona.trait {
            let prefix = trait.prefixLabel
            if full.hasPrefix(prefix) {
                let remainder = String(full.dropFirst(prefix.count))
                if !remainder.isEmpty {
                    return (prefix, remainder)
                }
            }
        }
        let midpoint = full.count / 2
        if midpoint > 0 {
            let idx = full.index(full.startIndex, offsetBy: midpoint)
            return (String(full[..<idx]), String(full[idx...]))
        }
        return (full, "")
    }

    /// 生涯画像三格数字（按内容域严格对齐规格 §5.6）。
    public nonisolated static func personaTriStats(
        domain: CareerStoryDomain,
        statistics: CareerStatistics
    ) -> [CareerPersonaStatCell] {
        let stats = statistics.collection(for: domain)
        let copy = CareerStoryDomainCopy.of(domain)
        let done = stats.statusCounts[.done] ?? 0
        let avgText = stats.averageRating.map { formatTwoDecimal($0) } ?? "—"
        let hours = stats.watchTime.minutes / 60

        switch domain {
        case .all:
            return [
                CareerPersonaStatCell(id: "done", value: formatCount(done), label: "完成"),
                CareerPersonaStatCell(id: "avg", value: avgText, label: "均分"),
                CareerPersonaStatCell(id: "hours", value: formatCount(hours), label: "小时"),
            ]
        case .anime, .real:
            return [
                CareerPersonaStatCell(id: "done", value: formatCount(done), label: copy.doneVerb),
                CareerPersonaStatCell(id: "avg", value: avgText, label: "均分"),
                CareerPersonaStatCell(id: "hours", value: formatCount(hours), label: "小时"),
            ]
        case .book:
            let finishText = stats.finishRate.map { "\(String($0))%" } ?? "—"
            return [
                CareerPersonaStatCell(id: "done", value: formatCount(done), label: copy.doneVerb),
                CareerPersonaStatCell(id: "vol", value: formatCount(stats.volumeProgress), label: "卷"),
                CareerPersonaStatCell(id: "finish", value: finishText, label: "读完率"),
            ]
        case .game:
            let finishText = stats.finishRate.map { "\(String($0))%" } ?? "—"
            return [
                CareerPersonaStatCell(id: "done", value: formatCount(done), label: copy.doneVerb),
                CareerPersonaStatCell(id: "avg", value: avgText, label: "均分"),
                CareerPersonaStatCell(id: "finish", value: finishText, label: "通关率"),
            ]
        case .music:
            let albumCount = stats.formCounts.first(where: { $0.label == "专辑" })?.count
                ?? stats.formCounts.first?.count
                ?? 0
            let formLabel = stats.formCounts.first(where: { $0.label == "专辑" }) != nil
                ? "张专辑"
                : (stats.formCounts.first.map { "张\($0.label)" } ?? "张音乐")
            return [
                CareerPersonaStatCell(id: "done", value: formatCount(done), label: copy.doneVerb),
                CareerPersonaStatCell(id: "avg", value: avgText, label: "均分"),
                CareerPersonaStatCell(id: "albums", value: formatCount(albumCount), label: formLabel),
            ]
        }
    }

    /// 生涯画像「最爱」说明句的纯文本与高亮词列表。
    public nonisolated static func personaLikesHighlight(
        domain: CareerStoryDomain,
        statistics: CareerStatistics
    ) -> (prefix: String, highlights: [String], suffix: String) {
        let stats = statistics.collection(for: domain)
        let genres = stats.genreCounts.prefix(3).map(\.label)
        let forms = stats.formCounts.prefix(2).map(\.label)

        switch domain {
        case .all:
            let mainName = CareerStoryDomainCopy.of(subjectType: CareerStoryPlanner.primarySubjectType(in: statistics)).name
            if !genres.isEmpty {
                return ("以\(mainName)为主，最爱 ", genres, "")
            }
            if !forms.isEmpty {
                return ("以\(mainName)为主，最常见 ", forms, "")
            }
            return ("以\(mainName)为主，慢慢积攒自己的收藏", [], "")
        case .game:
            if !forms.isEmpty {
                return ("最常在 ", forms, " 上玩")
            }
            return ("在游戏世界里留下足迹", [], "")
        case .music:
            if !forms.isEmpty {
                return ("最常听 ", forms, "")
            }
            return ("用音乐陪过很多时刻", [], "")
        case .anime, .book, .real:
            if !genres.isEmpty {
                return ("最爱 ", genres, "")
            }
            if !forms.isEmpty {
                return ("最常接触 ", forms, "")
            }
            let copy = CareerStoryDomainCopy.of(domain)
            return ("一路积累下来的\(copy.name)收藏", [], "")
        }
    }

    /// 完成率章底板结论句（书籍「读到最后的，是半途放下的 N 倍」/ 游戏「弃坑 N 款」）。
    public nonisolated static func finishConclusion(
        domain: CareerStoryDomain,
        statusCounts: [CollectionType: Int]
    ) -> String {
        let dropped = statusCounts[.dropped] ?? 0
        if domain == .book {
            if let ratio = finishRatio(statusCounts: statusCounts) {
                return "读到最后的，是半途放下的 \(String(ratio)) 倍"
            }
            if dropped == 0 {
                return "几乎没有半途放下过"
            }
            return "半途放下了 \(String(dropped)) 本"
        }
        if dropped == 0 {
            return "目前还没有弃坑过"
        }
        return "弃坑 \(String(dropped)) 款"
    }

    /// 打分性格海报两行大字与说明文案。
    public nonisolated static func ratingPosterCopy(
        verdict: RatingVerdict?,
        domain: CareerStoryDomain,
        isSelf: Bool,
        displayName: String,
        publicRatings: Bool
    ) -> (line1: String, line2: String, caption: String, lean: TasteLean?) {
        let who = subjectPronoun(isSelf: isSelf, displayName: displayName)
        let copy = CareerStoryDomainCopy.of(domain)
        let scope = domain == .all ? "各类作品" : copy.name

        guard publicRatings, let verdict else {
            let line1 = verdict == nil ? "还没打" : "个人"
            let line2 = verdict == nil ? "几次分" : "打分"
            let caption = verdict == nil
                ? "\(who)在\(scope)上的评分还不够多"
                : "\(who)在\(scope)上的评分分布"
            return (line1, line2, caption, nil)
        }

        let lean = TasteLean.of(gap: verdict.gap)
        switch lean {
        case .stricter:
            return ("严格", "派", "\(who)在\(scope)上给的分，比大众更低", .stricter)
        case .same:
            return ("随大", "流", "\(who)在\(scope)上给的分，和大众几乎一样", .same)
        case .lenient:
            return ("宽容", "派", "\(who)在\(scope)上给的分，比大众更高", .lenient)
        }
    }

    /// 时光机章说明文案（区分无有效滞后样本、实测 < 1 年与实测 >= 1 年三种情况）。
    public nonisolated static func timeMachineLeadText(
        averageLag: Double?,
        domain: CareerStoryDomain,
        isSelf: Bool,
        displayName: String
    ) -> (headline: String, isImmediate: Bool, description: String) {
        let who = subjectPronoun(isSelf: isSelf, displayName: displayName)
        let copy = CareerStoryDomainCopy.of(domain)
        let itemLabel = domain == .all ? "作品" : copy.noun
        guard let lag = averageLag else {
            return (
                "收藏年代分布",
                false,
                "\(who)还没有可统计时差的完成记录，先按\(copy.releaseVerb)年代归档。"
            )
        }
        guard lag >= 1.0 else {
            return (
                "几乎都是当季就\(copy.singleCharVerb)",
                true,
                "\(who)\(copy.singleCharVerb)一\(copy.unit)\(itemLabel)时，大多紧跟着它\(copy.releaseVerb)的脚步。"
            )
        }
        let roundedYears = Int(lag.rounded())
        let verbFinished = domain == .all || domain == .anime || domain == .real
            ? "播完"
            : copy.releaseVerb
        return (
            "平均晚 \(formatOneDecimal(lag)) 年",
            false,
            "\(who)\(copy.singleCharVerb)一\(copy.unit)\(itemLabel)时，它通常已经\(verbFinished) \(String(roundedYears)) 年。"
        )
    }

    /// 每一章的完整 VoiceOver 朗读摘要（规格 §2.2 / §7 要求非空且覆盖全部 16 章）。
    public nonisolated static func accessibilitySummary(
        for chapter: CareerStoryChapterID,
        domain: CareerStoryDomain,
        statistics: CareerStatistics,
        displayName: String,
        isSelf: Bool,
        publicRatings: Bool = true,
        selectedRingYear: Int? = nil
    ) -> String {
        let stats = statistics.collection(for: domain)
        let copy = CareerStoryDomainCopy.of(domain)
        let who = subjectPronoun(isSelf: isSelf, displayName: displayName)

        switch chapter {
        case .opening:
            let range = stats.careerSpan?.yearRangeText ?? ""
            let days = stats.careerSpan.map { "\(formatCount($0.days)) 天里，" } ?? ""
            let prefix = openingOwnerPrefix(isSelf: isSelf, displayName: displayName)
            let rangePrefix = range.isEmpty ? "" : "\(range)，"
            return "\(rangePrefix)\(prefix)\(copy.storyTitle)。\(days)\(formatCount(stats.totalCount)) \(copy.unit)\(copy.noun)进了收藏夹。"

        case .doneCount:
            let done = stats.statusCounts[.done] ?? 0
            let doing = stats.statusCounts[.doing] ?? 0
            if domain == .all {
                let ranked = CareerPortrait.rankedLadders(from: statistics.byType.mapValues(\.statusCounts))
                let parts = ranked.map { entry in
                    let c = CareerStoryDomainCopy.of(subjectType: entry.type)
                    return "\(c.name) \(formatCount(entry.ladder.done)) \(c.unit)"
                }
                let breakdown = parts.isEmpty ? "" : "其中 " + parts.joined(separator: "，") + "。"
                return "\(who)已经看完了 \(formatCount(done)) 部，另有 \(formatCount(doing)) 部正在进行。\(breakdown)"
            }
            let wish = stats.statusCounts[.wish] ?? 0
            return "\(who)已经\(copy.doneVerb) \(formatCount(done)) \(copy.unit)\(copy.noun)，\(copy.doingVerb) \(formatCount(doing)) \(copy.unit)，\(copy.wishVerb) \(formatCount(wish)) \(copy.unit)。"

        case .watchTime:
            let hours = stats.watchTime.minutes / 60
            let mins = stats.watchTime.minutes % 60
            if stats.watchTime.minutes <= 0 {
                return "暂无可估算的观看时长，累计进度 \(formatCount(stats.volumeProgress)) 卷、\(formatCount(stats.chapterProgress)) 话。"
            }
            let days = hours / 24
            let dayText = days >= 1 ? "约等于不眠不休 \(String(days)) 天，" : ""
            return "投入时长约 \(formatCount(hours)) 小时 \(String(mins)) 分钟，\(dayText)按每集 24 分钟估算，累计 \(formatCount(stats.episodeProgress)) 集。"

        case .bookshelf:
            let headline = stats.volumeProgress > 0
                ? "\(who)读了 \(formatCount(stats.volumeProgress)) 卷"
                : "\(who)读了 \(formatCount(stats.chapterProgress)) 话"
            let extra = stats.volumeProgress > 0 && stats.chapterProgress > 0
                ? "，另有 \(formatCount(stats.chapterProgress)) 话连载"
                : ""
            let longest = stats.longestBookSeries.map { "，最长的一套是 \($0.subject.displayName) 共 \(String($0.volumes)) 卷" } ?? ""
            return "\(headline)\(extra)\(longest)。"

        case .finishRate:
            let rate = stats.finishRate ?? 0
            let line = finishConclusion(domain: domain, statusCounts: stats.statusCounts)
            return "\(copy.finishWord) \(String(rate))%。\(line)。"

        case .yearRing:
            let rings = stats.rhythm?.rings.filter { $0.activeDays > 0 } ?? []
            guard let ring = rings.first(where: { $0.year == selectedRingYear }) ?? rings.last else {
                return "暂无年度观看年轮数据。"
            }
            let busyCount = ring.days[ring.busiestDay]?.episodes ?? 0
            return "\(String(ring.year)) 年共有 \(String(ring.activeDays)) 天在看番，累计 \(formatCount(ring.episodes)) 集，最长连续 \(String(ring.longestStreak)) 天，最忙的一天看了 \(String(busyCount)) 集。"

        case .watchHours:
            let nightShare = stats.rhythm?.nightShare ?? 0
            let hours = stats.rhythm?.hours ?? []
            let peakHour = hours.enumerated().max(by: { $0.element < $1.element })?.offset ?? 0
            if nightShare < 20 {
                return "观看时段统计：大多在白天看，高峰在 \(String(peakHour)) 点，夜间占比 \(String(nightShare))%。"
            }
            return "观看时段统计：\(String(nightShare))% 的集数在晚上十点以后看，高峰在 \(String(peakHour)) 点。"

        case .chaseLag:
            let tiers = stats.rhythm?.lagTiers ?? []
            let tierTotal = tiers.reduce(0, +)
            let sameDayPercent = tierTotal > 0 && !tiers.isEmpty
                ? Int((Double(tiers[0]) * 100.0 / Double(tierTotal)).rounded())
                : 0
            let chase = stats.rhythm?.chaseShare ?? sameDayPercent
            let median = stats.rhythm?.medianSpanDays
            let spanPart = median.map { "，看完一部的中位数是 \(String($0)) 天" } ?? ""
            if sameDayPercent > 0 {
                return "追新紧密度：\(String(sameDayPercent))% 的集数在播出当天就看了\(spanPart)。"
            }
            return "追新紧密度：\(String(chase))% 的集数在播出后一周内就看了\(spanPart)。"

        case .ratingTaste:
            let poster = ratingPosterCopy(
                verdict: stats.ratingVerdict,
                domain: domain,
                isSelf: isSelf,
                displayName: displayName,
                publicRatings: publicRatings
            )
            let avg = stats.averageRating.map { "均分 \(formatTwoDecimal($0))" } ?? ""
            return "打分性格：\(poster.line1)\(poster.line2)。\(poster.caption)。共 \(formatCount(stats.ratedCount)) \(copy.unit)打过分，\(avg)。"

        case .topRated:
            let firstTitle = stats.topRated.first?.subject.displayName ?? ""
            let fullCount = stats.scoreCounts[10] ?? 0
            if fullCount > 0 {
                return "\(who)的满分之作：第一号藏品是 \(firstTitle)，打出 10 分的一共 \(String(fullCount)) \(copy.unit)。"
            }
            let maxScore = stats.topRated.first?.score ?? 9
            return "\(who)打过最高的分：第一号藏品是 \(firstTitle)，最高 \(String(maxScore)) 分。"

        case .genreMap:
            let top = stats.genreCounts.first
            let list = stats.genreCounts.prefix(6).map { "\($0.label) \(String($0.count)) \(copy.unit)" }.joined(separator: "，")
            if let top {
                return "题材版图：\(top.label)是\(who)反复播放的题材，主要题材包括 \(list)。"
            }
            return "题材版图。"

        case .formStamps:
            let count = CareerStoryPlanner.totalDistinctFormsCount(for: domain, statistics: statistics)
            let stamps = CareerStoryPlanner.formStamps(for: domain, statistics: statistics)
            let topName = stamps.first?.formName ?? ""
            if domain == .all {
                return "\(who)收集了 \(String(count)) 种形式，其中最多的是 \(topName)。"
            }
            return "\(copy.formLeadTitle) \(topName)，共收录 \(String(count)) 种形式。"

        case .niche:
            let med = stats.popularity?.medianMembers ?? 0
            let picks = stats.popularity?.niche.map(\.displayName).joined(separator: "、") ?? ""
            let picksText = picks.isEmpty ? "" : "，冷门代表包括 \(picks)"
            return "冷门度：\(who)收藏作品的收藏人数中位数为 \(formatCount(med)) 人\(picksText)。"

        case .timeMachine:
            let copyInfo = timeMachineLeadText(
                averageLag: stats.timeMachine.averageLag,
                domain: domain,
                isSelf: isSelf,
                displayName: displayName
            )
            let rows = CareerStoryPlanner.decadeRows(from: stats.timeMachine)
            let decadePrefix = stats.timeMachine.averageLag == nil ? "收藏最多的年代是" : "最常回去的年代是"
            let topDecadeText = CareerStoryPlanner.topDecade(from: rows).map { "\(decadePrefix) \(String($0)) 年代。" } ?? ""
            return "时光机：\(copyInfo.headline)。\(copyInfo.description)\(topDecadeText)"

        case .lineup:
            let topVA = stats.lineup?.voiceActors.first
            let topStudio = stats.lineup?.studios.first
            let vaPart = topVA.map { "头牌声优是 \($0.name.name)，出演 \(String($0.works)) 部" } ?? ""
            let studioPart = topStudio.map { "，最常看到的制作公司是 \($0.name.name)（\(String($0.works)) 部）" } ?? ""
            return "\(who)的阵容：\(vaPart)\(studioPart)。"

        case .persona:
            let persona = CareerStoryPlanner.persona(for: domain, statistics: statistics, publicRatings: publicRatings)
            let text = CareerCardPresentation.personaText(persona)
            let tri = personaTriStats(domain: domain, statistics: statistics)
                .map { "\($0.label) \($0.value)" }
                .joined(separator: "，")
            return "\(who)的生涯画像：\(text)。\(tri)。"
        }
    }

    /// 常驻循环动效是否应按当前 `elapsed` 渲染位姿：
    /// - `.entering` 随帧推进；
    /// - `.paused`（长按暂停、视差离场页或无障碍停钟）保持冻结于当前 `elapsed` 不回弹；
    /// - `.idle`、`.settled`（静态预览）、减弱动态或分享图导出回归基准位姿。
    public static func shouldRenderLoops(
        phase: CareerStoryPhase,
        reduceMotion: Bool,
        isShareExport: Bool
    ) -> Bool {
        (phase == .entering || phase == .paused) && !reduceMotion && !isShareExport
    }

    /// 冷门度章节区分「万人收藏量级」与「万人以下」的单一真源阈值。
    public static let nicheMainstreamMedianCutoff = 10_000

    /// 冷门度章节对实测收藏人数中位数的客观描述（直接由中位数定义推导，不宣称未测量的全站用户分位）。
    public static func nichePopularityNote(medianMembers: Int) -> String {
        if medianMembers >= nicheMainstreamMedianCutoff {
            return "至少一半藏品的收藏人数过万。"
        }
        return "过半藏品的收藏人数不足一万。"
    }
}

/// 平面视差翻页在单帧上的几何与遮罩投影结果（零三维透视形变、零离屏亮度滤镜）。
public struct CareerStoryParallaxKinematics: Sendable, Equatable {
    public let clampedProgress: Double
    public let outgoingOffsetX: CGFloat
    public let outgoingBackdropVeilOpacity: Double
    public let incomingOffsetX: CGFloat
    public let outgoingOpacity: Double
    public let incomingOpacity: Double
    public let incomingElapsedOverride: Double

    public nonisolated init(
        clampedProgress: Double,
        outgoingOffsetX: CGFloat,
        outgoingBackdropVeilOpacity: Double,
        incomingOffsetX: CGFloat,
        outgoingOpacity: Double,
        incomingOpacity: Double,
        incomingElapsedOverride: Double
    ) {
        self.clampedProgress = clampedProgress
        self.outgoingOffsetX = outgoingOffsetX
        self.outgoingBackdropVeilOpacity = outgoingBackdropVeilOpacity
        self.incomingOffsetX = incomingOffsetX
        self.outgoingOpacity = outgoingOpacity
        self.incomingOpacity = incomingOpacity
        self.incomingElapsedOverride = incomingElapsedOverride
    }
}

/// 生涯故事平面视差转场与三槽预热纯数学真源（双平台可测）。
public enum CareerStoryParallaxMath {
    /// 离场页水平视差位移与幕布暗化比例。
    public static let parallaxRatio: Double = 0.28
    /// 点按左 30% / 右 70% 与自动翻页的过渡时长（秒）。
    public static let tapDuration: Double = 0.34
    /// 减弱动态模式下的纯透明度交叉淡变时长（秒）。
    public static let crossfadeDuration: Double = 0.26
    /// 预热邻槽与点按入场起点的静态内容预览秒数，避免入场首帧落入空白底板。
    public static let idleNeighborPreviewElapsed: Double = 0.25

    /// 预热三槽索引（`[currentIndex - 1, currentIndex, currentIndex + 1]` 裁剪至合法章节范围）。
    public nonisolated static func deckIndices(around currentIndex: Int, chapterCount: Int) -> [Int] {
        guard chapterCount > 0 else { return [] }
        return [currentIndex - 1, currentIndex, currentIndex + 1].filter {
            $0 >= 0 && $0 < chapterCount
        }
    }

    /// 跟手松手提交翻页的剩余时长：`max(0.16, 0.32 * (1 - p))`。
    public nonisolated static func releaseCommitDuration(fromProgress progress: Double) -> Double {
        let p = min(max(progress, 0.0), 1.0)
        return max(0.16, 0.32 * (1.0 - p))
    }

    /// 跟手松手回弹取消的剩余时长：`max(0.15, 0.26 * p)`。
    public nonisolated static func releaseCancelDuration(fromProgress progress: Double) -> Double {
        let p = min(max(progress, 0.0), 1.0)
        return max(0.15, 0.26 * p)
    }

    /// 横向拖拽松手时是否满足提交翻页阈值（反向回甩 >= 300pt/s 立即取消；位移超 22% 屏宽，或位移 >= 16pt 且同向速度超 450pt/s 时提交）。
    public nonisolated static func shouldCommitDrag(
        dx: CGFloat,
        velocityX: CGFloat,
        width: CGFloat,
        hasTargetChapter: Bool
    ) -> Bool {
        guard hasTargetChapter, dx.isFinite, velocityX.isFinite, width.isFinite else {
            return false
        }
        guard dx != 0 else { return false }
        let dir = dx < 0 ? 1 : -1
        if (dir > 0 && velocityX >= 300) || (dir < 0 && velocityX <= -300) {
            return false
        }
        let safeWidth = max(1.0, width)
        if abs(dx) > safeWidth * 0.22 {
            return true
        }
        guard abs(dx) >= 16 else {
            return false
        }
        return dir > 0 ? velocityX < -450 : velocityX > 450
    }

    /// 计算离场/入场水平视差偏移、轻量幕布透明度与入场时间轴覆盖值。
    public nonisolated static func resolve(
        direction: Int,
        progress: Double,
        width: CGFloat,
        reducedMotion: Bool,
        isInteractive: Bool = true,
        isCancelling: Bool = false,
        commitBaseElapsed: Double? = nil,
        animElapsed: Double = 0
    ) -> CareerStoryParallaxKinematics {
        let p = min(max(progress, 0.0), 1.0)
        if reducedMotion {
            return CareerStoryParallaxKinematics(
                clampedProgress: p,
                outgoingOffsetX: 0,
                outgoingBackdropVeilOpacity: 0,
                incomingOffsetX: 0,
                outgoingOpacity: 1.0 - p,
                incomingOpacity: p,
                incomingElapsedOverride: 60.0
            )
        }

        let dir = direction >= 0 ? 1 : -1
        let safeWidth = max(1.0, width)
        let outgoingOffsetX = -CGFloat(dir) * safeWidth * CGFloat(parallaxRatio) * CGFloat(p)
        let veilOpacity = parallaxRatio * p
        let incomingOffsetX = CGFloat(dir) * safeWidth * CGFloat(1.0 - p)
        let incomingElapsed: Double
        if isInteractive || isCancelling {
            incomingElapsed = idleNeighborPreviewElapsed * p
        } else {
            let base = commitBaseElapsed ?? idleNeighborPreviewElapsed
            incomingElapsed = max(0.0, base + max(0.0, animElapsed))
        }

        return CareerStoryParallaxKinematics(
            clampedProgress: p,
            outgoingOffsetX: outgoingOffsetX,
            outgoingBackdropVeilOpacity: veilOpacity,
            incomingOffsetX: incomingOffsetX,
            outgoingOpacity: 1.0,
            incomingOpacity: 1.0,
            incomingElapsedOverride: incomingElapsed
        )
    }
}

/// 单章播放期的离散里程碑事件类型。
public enum CareerStoryPlaybackMilestone: Sendable, Equatable {
    case postmarkHaptic
    case sealHaptic
    case autoAdvance
    case freezeLoopAtEnd
}

/// 距离下一个离散里程碑的目标秒数与剩余等待秒数。
public struct CareerStoryScheduledMilestone: Sendable, Equatable {
    public let kind: CareerStoryPlaybackMilestone
    public let targetElapsed: Double
    public let delaySeconds: Double

    public nonisolated init(
        kind: CareerStoryPlaybackMilestone,
        targetElapsed: Double,
        delaySeconds: Double
    ) {
        self.kind = kind
        self.targetElapsed = targetElapsed
        self.delaySeconds = delaySeconds
    }
}

/// 锚点墙钟时间推导与离散里程碑排程纯数学真源（零逐帧状态变更）。
public enum CareerStoryPlaybackMath {
    public static let postmarkMilestoneSeconds: Double = 1.45
    public static let sealMilestoneSeconds: Double = 1.72
    public static let nonAutoAdvanceFreezeSeconds: Double = 5.0
    public static let milestoneDueToleranceSeconds: Double = 0.002

    /// 基于暂停累积秒数与运行锚点时刻只读推导当前累计播放时长。
    public nonisolated static func currentElapsed(
        accumulatedElapsed: Double,
        runAnchorDate: Date?,
        at now: Date
    ) -> Double {
        let base = max(0.0, accumulatedElapsed)
        guard let anchor = runAnchorDate else { return base }
        return base + max(0.0, now.timeIntervalSince(anchor))
    }

    /// 计算当前章节尚未触发的最早离散里程碑及其剩余等待时长。
    public nonisolated static func nextMilestone(
        for chapter: CareerStoryChapterID,
        elapsed: Double,
        hasFiredPostmark: Bool,
        hasFiredSeal: Bool,
        autoAdvanceEnabled: Bool,
        hasNextChapter: Bool
    ) -> CareerStoryScheduledMilestone? {
        let clampedElapsed = max(0.0, elapsed)
        var candidates: [(Double, CareerStoryPlaybackMilestone)] = []

        if chapter == .formStamps, !hasFiredPostmark {
            candidates.append((postmarkMilestoneSeconds, .postmarkHaptic))
        }
        if chapter == .persona, !hasFiredSeal {
            candidates.append((sealMilestoneSeconds, .sealHaptic))
        }

        if !autoAdvanceEnabled {
            candidates.append((nonAutoAdvanceFreezeSeconds, .freezeLoopAtEnd))
        } else if let dwell = CareerStoryPresentation.dwellSeconds(for: chapter) {
            candidates.append((dwell, hasNextChapter ? .autoAdvance : .freezeLoopAtEnd))
        }

        guard let earliest = candidates.min(by: { $0.0 < $1.0 }) else {
            return nil
        }
        let delay = max(0.0, earliest.0 - clampedElapsed)
        return CareerStoryScheduledMilestone(
            kind: earliest.1,
            targetElapsed: earliest.0,
            delaySeconds: delay
        )
    }
}

/// 故事播放器下发给每一章的播放阶段（所有进场与常驻动效唯一受此状态驱动）。
public enum CareerStoryPhase: Equatable, Sendable {
    case idle
    case entering
    case settled
    case paused
}

/// 有界并发预热执行器：以独立超时任务竞速全部加载请求，到点立即取消未完成请求并返回已就绪项，
/// 防止首屏封面预热或分享图导出被慢请求拖死在加载态。
public enum CareerStoryBoundedPreloader {
    private enum Event<Key: Sendable, Value: Sendable>: Sendable {
        case loaded(Key, Value?)
        case deadlineReached
    }

    public static func run<Key: Hashable & Sendable, Value: Sendable>(
        keys: [Key],
        maxConcurrent: Int = 4,
        waitDeadline: @escaping @Sendable () async -> Void,
        load: @escaping @Sendable (Key) async -> Value?
    ) async -> [Key: Value] {
        guard !keys.isEmpty else { return [:] }
        let concurrency = max(1, maxConcurrent)

        var results: [Key: Value] = [:]
        await withTaskGroup(of: Event<Key, Value>.self) { group in
            group.addTask {
                await waitDeadline()
                return .deadlineReached
            }

            var nextIndex = 0
            var inFlight = 0

            func enqueueNext() {
                guard nextIndex < keys.count else { return }
                let key = keys[nextIndex]
                nextIndex += 1
                inFlight += 1
                group.addTask {
                    guard !Task.isCancelled else { return .loaded(key, nil) }
                    let value = await load(key)
                    return .loaded(key, value)
                }
            }

            for _ in 0..<min(concurrency, keys.count) {
                enqueueNext()
            }

            while inFlight > 0, let event = await group.next() {
                switch event {
                case .deadlineReached:
                    group.cancelAll()
                    return
                case .loaded(let key, let value):
                    inFlight -= 1
                    if let value {
                        results[key] = value
                    }
                    if Task.isCancelled {
                        group.cancelAll()
                        return
                    }
                    enqueueNext()
                }
            }

            group.cancelAll()
        }
        return results
    }
}
