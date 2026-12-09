import ChogumiModel
import CoreGraphics
import Foundation

// MARK: - 首屏光学评分展示派生

/// 评分透视首屏无框排印数据（大字评分与右侧排名、评分人数及个人差值共锁同一底基线）。
public struct SubjectStatsHeroPresentation: Sendable, Equatable, Hashable {
    public let displayTitle: String
    public let subtitleParts: [String]
    public let scoreText: String
    public let rankText: String?
    public let votesText: String?
    public let myRate: Int?
    public let personalDeltaText: String?
    public let isDeltaNonNegative: Bool

    public init(
        displayTitle: String,
        subtitleParts: [String],
        scoreText: String,
        rankText: String?,
        votesText: String?,
        myRate: Int?,
        personalDeltaText: String?,
        isDeltaNonNegative: Bool
    ) {
        self.displayTitle = displayTitle
        self.subtitleParts = subtitleParts
        self.scoreText = scoreText
        self.rankText = rankText
        self.votesText = votesText
        self.myRate = myRate
        self.personalDeltaText = personalDeltaText
        self.isDeltaNonNegative = isDeltaNonNegative
    }

    public static func derive(subject: SubjectBo, myRate: Int) -> SubjectStatsHeroPresentation {
        let title = displayNameOf(name: subject.name, nameCn: subject.nameCn)
        var subtitle: [String] = []
        if let kind = subject.type.concreteOrNil {
            subtitle.append(kind.displayName)
        }
        if let date = subject.date, !date.isEmpty {
            subtitle.append(date)
        }

        let scoreText = subject.ratingScore > 0
            ? String(format: "%.2f", subject.ratingScore)
            : "—"
        let rankText = subject.ratingRank > 0
            ? "全站 #\(formatGroupedInteger(subject.ratingRank))"
            : nil
        let votesText = subject.ratingTotal > 0
            ? "\(formatGroupedInteger(subject.ratingTotal)) 人评分"
            : nil

        let validMyRate = (1...10).contains(myRate) ? myRate : nil
        let deltaText: String?
        let isNonNegative: Bool
        if let validMyRate, subject.ratingScore > 0 {
            let delta = Double(validMyRate) - subject.ratingScore
            let rounded = (delta * 100).rounded() / 100
            let normalized = rounded == 0 ? 0.0 : rounded
            isNonNegative = normalized >= 0
            deltaText = String(format: "%+.2f", normalized)
        } else {
            isNonNegative = true
            deltaText = nil
        }

        return SubjectStatsHeroPresentation(
            displayTitle: title,
            subtitleParts: subtitle,
            scoreText: scoreText,
            rankText: rankText,
            votesText: votesText,
            myRate: validMyRate,
            personalDeltaText: deltaText,
            isDeltaNonNegative: isNonNegative
        )
    }
}

// MARK: - 模块可见性与默认争议度补入策略

/// 单条统计模块在不同数据源加载阶段的局部渲染状态。
public enum StatsModuleLoadState: Sendable, Equatable {
    case pending
    case failed(Failure)
    case ready
}

/// 评分透视模块可见性、默认布局补入与单源等待判定。
public enum SubjectStatsModulePolicy {
    /// 首次读到尚无争议度记录的持久化布局（如默认 7 项）时，在评分分布后自动补入争议度模块；
    /// 一旦用户显式隐藏或添加过，保留其记录状态不重复回插。
    public static func resolvingDefaultControversy(in stored: [StatsModule]) -> [StatsModule] {
        guard !stored.contains(where: { $0.data == .controversy }) else {
            return stored
        }
        var result = stored
        let controversy = StatsModule(
            id: "default:\(StatsData.controversy.rawValue)",
            data: .controversy,
            drawing: .controversySpectrum
        )
        if let ratingIndex = result.firstIndex(where: { $0.data == .rating }) {
            result.insert(controversy, at: ratingIndex + 1)
        } else {
            result.append(controversy)
        }
        return result
    }

    /// 单个统计维度当前依赖的异步子流状态（用于判定渲染骨架、局部重试或确认缺数隐藏）。
    public static func dependencyState(
        for data: StatsData,
        ratingSplit: Load<SubjectRatingSplit>,
        episodes: Load<[EpisodeBo]>,
        series: Load<SubjectSeries>,
        recs: Load<[SubjectBo]>
    ) -> StatsModuleLoadState {
        switch data {
        case .statusRating, .airPhase, .totalCollects, .regdate:
            switch ratingSplit {
            case .pending: .pending
            case .failed(let failure): .failed(failure)
            case .ready: .ready
            }
        case .episodeDiscussion, .lifeline:
            switch episodes {
            case .pending: .pending
            case .failed(let failure): .failed(failure)
            case .ready: .ready
            }
        case .series:
            switch series {
            case .pending: .pending
            case .failed, .ready: .ready
            }
        case .recommendations:
            switch recs {
            case .pending: .pending
            case .failed(let failure): .failed(failure)
            case .ready: .ready
            }
        case .rating, .collection, .controversy, .tags:
            .ready
        }
    }

    /// 统计页与整理界面共用的可见模块过滤：未隐藏，且「已有真实数据」或「依赖子流仍在加载/初次失败」。
    /// 仅当依赖子流已确认就绪且无数据时才自动隐去该模块（如无分集的游戏不展示每集讨论）。
    public static func visibleModules(
        layout: [StatsModule],
        available: Set<StatsData>,
        ratingSplit: Load<SubjectRatingSplit>,
        episodes: Load<[EpisodeBo]>,
        series: Load<SubjectSeries>,
        recs: Load<[SubjectBo]>
    ) -> [StatsModule] {
        layout.filter { module in
            guard !module.hidden else { return false }
            if available.contains(module.data) {
                return true
            }
            let dep = dependencyState(
                for: module.data,
                ratingSplit: ratingSplit,
                episodes: episodes,
                series: series,
                recs: recs
            )
            return dep != .ready
        }
    }

    /// 判断某统计维度是否属于无卡片外框的画布直出海报区（系列作品、推荐作品）。
    public static func isFramelessMediaModule(_ data: StatsData) -> Bool {
        data == .series || data == .recommendations
    }
}

// MARK: - 静息顶栏纯数据结论与格式化

public enum SubjectStatsReadout {
    public static func formatPercentage(_ share: Double) -> String {
        guard share.isFinite, share >= 0 else { return "0%" }
        let percent = share * 100.0
        if percent > 0, percent < 1.0 {
            return "<1%"
        }
        if percent >= 10.0 {
            return "\(Int(percent.rounded()))%"
        }
        return String(format: "%.1f%%", percent)
    }

    public static func formatGroupedCount(_ value: Int) -> String {
        formatGroupedInteger(max(0, value))
    }

    public static func formatCompactCount(_ value: Int) -> String {
        let clamped = max(0, value)
        if clamped >= 10_000 {
            return "\(Int((Double(clamped) / 1000.0).rounded()))k"
        }
        if clamped >= 1_000 {
            return String(format: "%.1fk", Double(clamped) / 1000.0)
        }
        return String(clamped)
    }

    /// 计算分人群对照的基准均分：优先采用作品官方均分；若未出分（`<= 0`），按分布计数均分或当前分组均分兜底，避免产生 `mean - 0` 虚高差值。
    public static func referenceScore(subject: SubjectBo, groupMeans: [Double]) -> Double {
        if subject.ratingScore > 0 {
            return subject.ratingScore
        }
        if let fromCounts = meanScoreOf(subject.ratingCounts), fromCounts > 0 {
            return fromCounts
        }
        let valid = groupMeans.filter { $0.isFinite && $0 > 0 }
        guard !valid.isEmpty else { return 0 }
        return valid.reduce(0, +) / Double(valid.count)
    }

    /// 各维度静息态纯数据结论（严禁包含操作说教文案与中点分隔符）。
    public static func defaultInsight(
        for data: StatsData,
        subject: SubjectBo,
        stats: SubjectStats,
        series: SubjectSeries?,
        recs: [SubjectBo]
    ) -> String? {
        switch data {
        case .rating:
            guard let score = stats.score else { return nil }
            let total = max(1, score.counts.reduce(0, +))
            guard let peak = score.counts.enumerated().max(by: { $0.element < $1.element }) else {
                return nil
            }
            let share = Double(peak.element) / Double(total)
            return "众数 \(String(peak.offset + 1)) 分  \(formatGroupedInteger(peak.element)) 人  占 \(formatPercentage(share))"

        case .controversy:
            guard let controversy = stats.controversy else { return nil }
            let tier = PreferencesAndStatsDisplayText.label(for: controversy.tier)
            let share = formatPercentage(controversy.insideShare)
            return String(
                format: "σ %.2f  %@  %@ 落于 %d–%d 分",
                controversy.sigma,
                tier,
                share,
                controversy.insideLow,
                controversy.insideHigh
            )

        case .statusRating:
            guard let groups = stats.score?.byCollection, !groups.isEmpty else { return nil }
            if let highest = groups.max(by: { $0.mean < $1.mean }),
               let lowest = groups.min(by: { $0.mean < $1.mean }),
               highest.group != lowest.group
            {
                let highName = highest.group.displayLabel(for: subject.type)
                let lowName = lowest.group.displayLabel(for: subject.type)
                return String(
                    format: "%@ %.2f  %@ %.2f  极差 %.2f",
                    highName,
                    highest.mean,
                    lowName,
                    lowest.mean,
                    highest.mean - lowest.mean
                )
            }
            let first = groups[0]
            return String(format: "%@均分 %.2f  %@ 人", first.group.displayLabel(for: subject.type), first.mean, formatGroupedInteger(first.count))

        case .collection:
            guard let flow = stats.flow else { return nil }
            let startedVerb = PreferencesAndStatsDisplayText.startedCollectionVerb(for: subject.type)
            if let done = flow.branches.first(where: { $0.type == .done }) {
                return "完结率 \(formatPercentage(done.share))  \(startedVerb) \(formatGroupedInteger(flow.started)) 人"
            }
            return "\(startedVerb) \(formatGroupedInteger(flow.started)) 人"

        case .lifeline:
            guard let lifeline = stats.lifeline, let first = lifeline.episodes.first else { return nil }
            var parts: [String] = [
                "\(String(first.airdate.year)) 年 \(String(first.airdate.month)) 月开播",
                lifeline.ended ? "已完结" : "连载中",
            ]
            if let pace = lifeline.pace {
                parts.append(PreferencesAndStatsDisplayText.paceLabel(pace))
            }
            return parts.joined(separator: "  ")

        case .episodeDiscussion:
            guard let heat = stats.episodeHeat,
                  let peak = heat.cells.max(by: { $0.comments < $1.comments }) else {
                return nil
            }
            let epText = formatEpisodeSort(peak.sort)
            let unit = subject.type == .music ? "首" : "集"
            return "峰值 第 \(epText) \(unit)  \(formatGroupedInteger(peak.comments)) 条讨论"

        case .airPhase:
            guard let first = stats.airPhases.first, let last = stats.airPhases.last else { return nil }
            if stats.airPhases.count >= 2 {
                let firstLabel = PreferencesAndStatsDisplayText.label(for: first.group)
                let lastLabel = PreferencesAndStatsDisplayText.label(for: last.group)
                return String(
                    format: "%@ %.2f 至 %@ %.2f  %+.2f",
                    firstLabel,
                    first.mean,
                    lastLabel,
                    last.mean,
                    last.mean - first.mean
                )
            }
            return String(format: "%@ %.2f", PreferencesAndStatsDisplayText.label(for: first.group), first.mean)

        case .totalCollects:
            guard let first = stats.totalCollects.first, let last = stats.totalCollects.last else { return nil }
            let firstLabel = PreferencesAndStatsDisplayText.collectGroupLabel(first.group)
            if stats.totalCollects.count >= 2 {
                let lastLabel = PreferencesAndStatsDisplayText.collectGroupLabel(last.group)
                return String(format: "%@ 组 %.2f  %@ 组 %.2f", firstLabel, first.mean, lastLabel, last.mean)
            }
            return String(format: "%@ 组 %.2f", firstLabel, first.mean)

        case .regdate:
            guard let first = stats.regdate.first, let last = stats.regdate.last else { return nil }
            let firstLabel = PreferencesAndStatsDisplayText.regdateGroupLabel(first.group)
            if stats.regdate.count >= 2 {
                let lastLabel = PreferencesAndStatsDisplayText.regdateGroupLabel(last.group)
                return String(format: "%@ %.2f  %@ %.2f", firstLabel, first.mean, lastLabel, last.mean)
            }
            return String(format: "%@ %.2f", firstLabel, first.mean)

        case .tags:
            guard let first = stats.tags.first else { return nil }
            return "榜首「\(first.name)」 \(formatGroupedInteger(first.count)) 人标注"

        case .series:
            guard let series, !series.isEmpty else { return nil }
            let total = series.before.count + 1 + series.after.count
            return "共 \(String(total)) 部关联主线作品"

        case .recommendations:
            guard !recs.isEmpty else { return nil }
            return "共 \(String(recs.count)) 部高同好度推荐"
        }
    }
}

// MARK: - 百点矩阵最大余数分配

/// 100 点阵纯分配算法：用最大余数法将 1–10 分分布无偏差分配至恰好 100 点，并按 10 分到 1 分顺序展开。
public enum SubjectStatsWaffleLayout {
    public struct Allocation: Sendable, Equatable {
        /// 下标 `0...9` 分别对应 `1...10` 分各自占有的点数（总和恒为 100）。
        public let perScoreDots: [Int]
        /// 长度恒为 100，元素为 `10...1` 的分值（从左上高分到右下低分排布）。
        public let expandedScores: [Int]

        public init(perScoreDots: [Int], expandedScores: [Int]) {
            self.perScoreDots = perScoreDots
            self.expandedScores = expandedScores
        }
    }

    public static func allocate(counts: [Int]) -> Allocation? {
        guard counts.count == 10 else { return nil }
        let total = counts.reduce(Int64(0)) { $0 + Int64(max(0, $1)) }
        guard total > 0 else { return nil }

        let raw: [Double] = counts.map { Double(max(0, $0)) * 100.0 / Double(total) }
        var cells: [Int] = raw.map { Int(floor($0)) }
        let remainder = max(0, 100 - cells.reduce(0, +))
        let rankedIndices = raw.indices.sorted { lhs, rhs in
            let leftFrac = raw[lhs] - Double(cells[lhs])
            let rightFrac = raw[rhs] - Double(cells[rhs])
            if leftFrac != rightFrac {
                return leftFrac > rightFrac
            }
            return lhs > rhs
        }
        for index in rankedIndices.prefix(remainder) {
            cells[index] += 1
        }

        var expanded: [Int] = []
        expanded.reserveCapacity(100)
        for scoreIndex in stride(from: 9, through: 0, by: -1) {
            let dotCount = cells[scoreIndex]
            if dotCount > 0 {
                expanded.append(contentsOf: repeatElement(scoreIndex + 1, count: dotCount))
            }
        }
        return Allocation(perScoreDots: cells, expandedScores: expanded)
    }
}

// MARK: - 分数标尺双行避让布局

/// 分数标尺下方两行标签防重叠排布（对齐安卓 `rulerLabelLefts` 纯算法）。
public enum SubjectStatsScoreRulerLayout {
    public struct PlacedLabel: Sendable, Equatable {
        public let row: Int
        public let minX: CGFloat

        public init(row: Int, minX: CGFloat) {
            self.row = row
            self.minX = minX
        }

        /// 返回该下方标签在标尺坐标系内的绘制与命中矩形（按行纵移，确保同均值重叠组可经分置标签各自点选）。
        public func drawnRect(
            width: CGFloat,
            axisY: CGFloat,
            belowGap: CGFloat,
            rowHeight: CGFloat
        ) -> CGRect {
            let topY = axisY + belowGap + CGFloat(row) * rowHeight
            return CGRect(x: minX, y: topY, width: max(0, width), height: max(0, rowHeight))
        }
    }

    public static func placeBelowLabels(
        centers: [CGFloat],
        widths: [CGFloat],
        canvasWidth: CGFloat,
        gap: CGFloat = 8,
        maxRows: Int = 2
    ) -> [PlacedLabel?] {
        guard centers.count == widths.count, canvasWidth > 0, maxRows > 0 else {
            return Array(repeating: nil, count: centers.count)
        }

        func packRow(_ itemIndices: [Int]) -> [CGFloat]? {
            guard !itemIndices.isEmpty else { return [] }
            let totalWidth = itemIndices.reduce(CGFloat(0)) { $0 + widths[$1] }
                + gap * CGFloat(max(0, itemIndices.count - 1))
            guard totalWidth <= canvasWidth + 1e-6 else { return nil }

            var xs: [CGFloat] = itemIndices.map { idx in
                min(max(centers[idx] - widths[idx] / 2, 0), max(0, canvasWidth - widths[idx]))
            }
            for i in 1..<xs.count {
                let minLeft = xs[i - 1] + widths[itemIndices[i - 1]] + gap
                if xs[i] < minLeft {
                    xs[i] = minLeft
                }
            }
            let lastIdx = xs.count - 1
            let maxLastLeft = max(0, canvasWidth - widths[itemIndices[lastIdx]])
            if xs[lastIdx] > maxLastLeft {
                xs[lastIdx] = maxLastLeft
            }
            for i in stride(from: lastIdx - 1, through: 0, by: -1) {
                let maxLeft = xs[i + 1] - gap - widths[itemIndices[i]]
                if xs[i] > maxLeft {
                    xs[i] = maxLeft
                }
            }
            guard xs[0] >= -1e-4 else { return nil }
            return xs.map { max(0, $0) }
        }

        func packedWidth(of row: [Int]) -> CGFloat {
            guard !row.isEmpty else { return 0 }
            return row.reduce(CGFloat(0)) { $0 + widths[$1] } + gap * CGFloat(row.count - 1)
        }

        var rows = Array(repeating: [Int](), count: maxRows)
        var naturalRowEnds = Array(repeating: -CGFloat.greatestFiniteMagnitude, count: maxRows)
        var placed: [PlacedLabel?] = Array(repeating: nil, count: centers.count)

        let sortedIndices = centers.indices.sorted { lhs, rhs in
            if centers[lhs] != centers[rhs] {
                return centers[lhs] < centers[rhs]
            }
            return lhs < rhs
        }

        for index in sortedIndices {
            let width = widths[index]
            guard width > 0, width <= canvasWidth else { continue }
            let natural = min(max(centers[index] - width / 2, 0), max(0, canvasWidth - width))

            if let fittingRow = rows.indices.first(where: {
                natural >= naturalRowEnds[$0] + gap && packRow(rows[$0] + [index]) != nil
            }) {
                rows[fittingRow].append(index)
                naturalRowEnds[fittingRow] = natural + width
            } else if let balancedRow = rows.indices
                .filter({ packRow(rows[$0] + [index]) != nil })
                .min(by: { lhs, rhs in
                    let leftW = packedWidth(of: rows[lhs])
                    let rightW = packedWidth(of: rows[rhs])
                    if leftW != rightW { return leftW < rightW }
                    return lhs < rhs
                })
            {
                rows[balancedRow].append(index)
                naturalRowEnds[balancedRow] = max(naturalRowEnds[balancedRow], natural + width)
            }
        }

        for (rowIndex, itemIndices) in rows.enumerated() {
            guard let xs = packRow(itemIndices) else { continue }
            for (idx, minX) in zip(itemIndices, xs) {
                placed[idx] = PlacedLabel(row: rowIndex, minX: minX)
            }
        }
        return placed
    }
}

// MARK: - 收藏桑基流向与分集热格纯几何

public enum SubjectStatsFlowLayout {
    public struct Lane: Sendable, Equatable {
        public let top: CGFloat
        public let height: CGFloat
        public let nodeHeight: CGFloat

        public var nodeTop: CGFloat {
            top + (height - nodeHeight) / 2
        }

        public var centerY: CGFloat {
            top + height / 2
        }

        public init(top: CGFloat, height: CGFloat, nodeHeight: CGFloat) {
            self.top = top
            self.height = height
            self.nodeHeight = nodeHeight
        }
    }

    public static func lanes(
        shares: [Double],
        nodeBudget: CGFloat = 88,
        minNodeHeight: CGFloat = 7,
        minLineHeight: CGFloat = 24,
        rowGap: CGFloat = 8
    ) -> [Lane] {
        var top: CGFloat = 0
        return shares.map { share in
            let safeShare = share.isFinite ? max(0, share) : 0
            let node = max(minNodeHeight, CGFloat(safeShare) * nodeBudget)
            let height = max(node, minLineHeight)
            let lane = Lane(top: top, height: height, nodeHeight: node)
            top += height + rowGap
            return lane
        }
    }
}

public enum SubjectStatsEpisodeGridLayout {
    /// 均衡分行列数：多于 `maxColumns` 集时按行数均分（例如 23 集排为 `12 + 11`，避免 `13 + 10` 拖尾）。
    public static func balancedColumnCount(itemCount: Int, maxColumns: Int = 10) -> Int {
        guard itemCount > 0, maxColumns > 0 else { return 1 }
        let rows = max(1, Int(ceil(Double(itemCount) / Double(maxColumns))))
        return max(1, Int(ceil(Double(itemCount) / Double(rows))))
    }

    /// 单集讨论数 5 档热度等级（`0...4`）。
    public static func heatLevel(comments: Int, peak: Int) -> Int {
        guard comments > 0, peak > 0 else { return 0 }
        let ratio = Double(comments) / Double(peak)
        return min(4, max(1, Int(ceil(ratio * 4.0))))
    }
}

// MARK: - 环形占比弧段采样布局（驱动 TapChartView 统一命中与按组去重读屏）

public enum SubjectStatsRingLayout {
    public struct ArcSample: Sendable, Equatable {
        public let id: Int
        public let branchIndex: Int
        public let isFirstInBranch: Bool
        public let startDegrees: Double
        public let sweepDegrees: Double
        public let drawnRect: CGRect
        public let hitRect: CGRect

        public init(
            id: Int,
            branchIndex: Int,
            isFirstInBranch: Bool,
            startDegrees: Double,
            sweepDegrees: Double,
            drawnRect: CGRect,
            hitRect: CGRect
        ) {
            self.id = id
            self.branchIndex = branchIndex
            self.isFirstInBranch = isFirstInBranch
            self.startDegrees = startDegrees
            self.sweepDegrees = sweepDegrees
            self.drawnRect = drawnRect
            self.hitRect = hitRect
        }
    }

    public static let branchIDStride: Int = 1000

    public static func firstSampleID(forBranchIndex index: Int) -> Int {
        index * branchIDStride
    }

    public static func branchIndex(fromSampleID id: Int) -> Int {
        id / branchIDStride
    }

    /// 为正占比分支生成弧段几何与采样命中点（每约 `maxSampleDegrees` 一枚采样，保证宽弧尾端与窄弧均精准命中；非正占比不生成标记）。
    public static func layout(
        shares: [Double],
        in size: CGSize,
        lineWidth: CGFloat,
        gapDegrees: Double = 2.5,
        maxSampleDegrees: Double = 10.0,
        hitPadding: CGFloat = 4
    ) -> [ArcSample] {
        guard size.width.isFinite, size.height.isFinite,
              size.width > 0, size.height > 0,
              lineWidth.isFinite, lineWidth > 0,
              maxSampleDegrees.isFinite, maxSampleDegrees > 0
        else {
            return []
        }
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let radius = min(size.width, size.height) / 2 - lineWidth / 2
        guard radius > 0 else { return [] }

        let positiveCount = shares.filter { $0.isFinite && $0 > 0 }.count
        guard positiveCount > 0 else { return [] }

        let safeGap = gapDegrees.isFinite ? max(0, gapDegrees) : 0
        let safeHitPadding = hitPadding.isFinite ? max(0, hitPadding) : 0
        var startDeg = -90.0
        var samples: [ArcSample] = []

        for (branchIndex, rawShare) in shares.enumerated() {
            guard rawShare.isFinite, rawShare > 0 else { continue }
            let fullSweep = min(360.0, rawShare * 360.0)
            let effectiveGap = positiveCount > 1 ? min(safeGap, fullSweep * 0.25) : 0
            let sweep = max(0, fullSweep - effectiveGap)
            guard sweep > 0 else {
                startDeg += fullSweep
                continue
            }

            let steps = max(1, Int(ceil(sweep / maxSampleDegrees)))
            let stepSweep = sweep / Double(steps)
            for step in 0..<steps {
                let midDeg = startDeg + (Double(step) + 0.5) * stepSweep
                let rad = midDeg * Double.pi / 180.0
                let px = center.x + CGFloat(cos(rad)) * radius
                let py = center.y + CGFloat(sin(rad)) * radius
                let drawnRect = CGRect(
                    x: px - lineWidth / 2,
                    y: py - lineWidth / 2,
                    width: lineWidth,
                    height: lineWidth
                )
                let hitRect = drawnRect.insetBy(dx: -safeHitPadding, dy: -safeHitPadding)
                samples.append(
                    ArcSample(
                        id: branchIndex * branchIDStride + step,
                        branchIndex: branchIndex,
                        isFirstInBranch: step == 0,
                        startDegrees: startDeg,
                        sweepDegrees: sweep,
                        drawnRect: drawnRect,
                        hitRect: hitRect
                    )
                )
            }
            startDeg += fullSweep
        }

        return samples
    }
}

// MARK: - 正态山脊与系列作品斜率纯几何

public enum SubjectStatsRidgeLayout {
    public struct Curves: Sendable, Equatable {
        /// 1...10 分真实占比（长度 10）。
        public let actual: [Double]
        /// 参考正态分布（均值同本作、`σ = 0.96`，步长 0.1，共 91 点）。
        public let reference: [Double]
        public let peak: Double
        public let bandLowScore: Double
        public let bandHighScore: Double

        public init(
            actual: [Double],
            reference: [Double],
            peak: Double,
            bandLowScore: Double,
            bandHighScore: Double
        ) {
            self.actual = actual
            self.reference = reference
            self.peak = peak
            self.bandLowScore = bandLowScore
            self.bandHighScore = bandHighScore
        }
    }

    public static func build(counts: [Int], controversy: RatingControversy) -> Curves? {
        guard counts.count == 10, controversy.count > 0 else { return nil }
        let total = Double(controversy.count)
        let actual = counts.map { Double(max(0, $0)) / total }
        let refSigma = 0.96
        let denominator = refSigma * sqrt(2.0 * Double.pi)
        let reference: [Double] = (0...90).map { step in
            let score = 1.0 + Double(step) / 10.0
            let z = score - controversy.mean
            return exp(-(z * z) / (2.0 * refSigma * refSigma)) / denominator
        }
        let peak = max(0.01, max(actual.max() ?? 0, reference.max() ?? 0))
        return Curves(
            actual: actual,
            reference: reference,
            peak: peak,
            bandLowScore: max(1.0, controversy.mean - controversy.sigma),
            bandHighScore: min(10.0, controversy.mean + controversy.sigma)
        )
    }
}

public enum SubjectStatsSeriesSlope {
    public struct Entry: Identifiable, Sendable, Equatable, Hashable {
        public let id: Int
        public let type: SubjectType
        public let title: String
        public let coverURL: String?
        public let score: Double
        public let isCurrent: Bool

        public init(
            id: Int,
            type: SubjectType,
            title: String,
            coverURL: String?,
            score: Double,
            isCurrent: Bool
        ) {
            self.id = id
            self.type = type
            self.title = title
            self.coverURL = coverURL
            self.score = score
            self.isCurrent = isCurrent
        }
    }

    /// 最小纵向评分跨度（防止 0.1 分差画成悬崖陡坡）。
    public static let minScoreSpan: Double = 1.0

    public static func entries(subject: SubjectBo, series: SubjectSeries) -> [Entry] {
        func mapRelation(_ relation: SubjectRelationBo) -> Entry {
            Entry(
                id: relation.id,
                type: relation.type,
                title: displayNameOf(name: relation.name, nameCn: relation.nameCn),
                coverURL: relation.images?.posterURL,
                score: relation.score,
                isCurrent: false
            )
        }
        let current = Entry(
            id: subject.id,
            type: subject.type,
            title: displayNameOf(name: subject.name, nameCn: subject.nameCn),
            coverURL: subject.coverURL,
            score: subject.ratingScore,
            isCurrent: true
        )
        return series.before.map(mapRelation) + [current] + series.after.map(mapRelation)
    }

    /// 计算各作品中心点 Y 坐标；未评分（`score <= 0`）返回 `nil` 并在折线中跳过。
    public static func normalizedYPositions(
        entries: [Entry],
        topY: CGFloat,
        bottomY: CGFloat
    ) -> [CGFloat?] {
        let scored = entries.map(\.score).filter { $0 > 0 }
        guard let lo = scored.min(), let hi = scored.max(), bottomY > topY else {
            return Array(repeating: nil, count: entries.count)
        }
        let mid = (lo + hi) / 2.0
        let span = max(hi - lo, minScoreSpan)
        let topScore = mid + span / 2.0
        return entries.map { entry in
            guard entry.score > 0 else { return nil }
            let ratio = (topScore - entry.score) / span
            return topY + CGFloat(ratio) * (bottomY - topY)
        }
    }
}

// MARK: - 水平参照刻度线计算

public enum SubjectStatsGridScale {
    public struct Tick: Sendable, Equatable {
        public let fractionFromTop: CGFloat
        public let label: String

        public init(fractionFromTop: CGFloat, label: String) {
            self.fractionFromTop = fractionFromTop
            self.label = label
        }
    }

    public static func countTicks(peak: Int) -> [Tick] {
        let safePeak = max(1, peak)
        return [
            Tick(fractionFromTop: 0.0, label: SubjectStatsReadout.formatCompactCount(safePeak)),
            Tick(fractionFromTop: 0.5, label: SubjectStatsReadout.formatCompactCount(Int((Double(safePeak) / 2.0).rounded()))),
            Tick(fractionFromTop: 1.0, label: "0"),
        ]
    }

    public static func valueBounds(values: [Double], reference: Double?, isScoreScale: Bool) -> (low: Double, high: Double) {
        let all = values + (reference.map { [$0] } ?? [])
        let minVal = all.min() ?? 0
        let maxVal = all.max() ?? 1
        if isScoreScale {
            let low = max(1.0, minVal - 0.25)
            let high = min(10.0, maxVal + 0.25)
            return high > low ? (low, high) : (max(1.0, low - 0.5), min(10.0, high + 0.5))
        }
        let pad = max(1.0, maxVal * 0.1)
        let low = max(0.0, minVal)
        let high = max(low + 1.0, maxVal + pad)
        return (low, high)
    }
}

// MARK: - 共享千分位整数格式

private func formatGroupedInteger(_ value: Int) -> String {
    let formatter = NumberFormatter()
    formatter.numberStyle = .decimal
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.usesGroupingSeparator = true
    formatter.groupingSeparator = ","
    formatter.groupingSize = 3
    return formatter.string(from: NSNumber(value: value)) ?? String(value)
}
