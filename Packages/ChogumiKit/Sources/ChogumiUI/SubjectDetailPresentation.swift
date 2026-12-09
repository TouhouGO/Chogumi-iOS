import ChogumiModel
import Foundation
import Observation
import SwiftUI
import Synchronization

// MARK: - 作品详情几何与视觉尺度

/// 作品详情与二级纵深页统一的 4pt 网格与组件尺度常量，消除视图手写魔数。
public enum SubjectDetailMetrics {
    public nonisolated static let heroTitleMaxWidth: CGFloat = 340
    /// 沉浸式头图底层 40pt 高斯模糊延续层使用的轻量像素宽（对齐安卓 `CoverWashWidthPx = 200`）；清晰主图恒取无压缩原图。
    public nonisolated static let heroBlurredBackdropWidthPx: Int = 200
    public nonisolated static let heroTitleFeatherOverlap: CGFloat = 6
    public nonisolated static let heroContentBottomPadding: CGFloat = ChogumiSpacing.xs
    public nonisolated static let heroPillHeight: CGFloat = 34

    public nonisolated static let synopsisCollapsedLineLimit: Int = 3
    public nonisolated static let synopsisSkeletonLineCount: Int = 3

    public nonisolated static let luminousTileWidth: CGFloat = 152
    public nonisolated static let luminousTileHeight: CGFloat = 88
    public nonisolated static let luminousTileHorizontalPadding: CGFloat = ChogumiSpacing.sm
    public nonisolated static let luminousTileVerticalPadding: CGFloat = 10
    public nonisolated static let luminousTileTitleLineSpacing: CGFloat = 2
    public nonisolated static let luminousDiscussionInlineSpacing: CGFloat = 3
    public nonisolated static let luminousDiscussionTapWidth: CGFloat = 36
    public nonisolated static let luminousDiscussionTapHeight: CGFloat = 28
    public nonisolated static let luminousGlowRadius: CGFloat = 10

    public nonisolated static let castAvatarSize: CGFloat = 58
    public nonisolated static let castRailItemWidth: CGFloat = 68
    public nonisolated static let castPreviewLimit: Int = 10

    public nonisolated static let relationCardWidth: CGFloat = 112
    public nonisolated static let relationPosterAspectRatio: CGFloat = 3.0 / 4.0
    public nonisolated static let relationPreviewLimit: Int = 8

    public nonisolated static let volumeCardWidth: CGFloat = 96
    public nonisolated static let volumePreviewLimit: Int = 10
    public nonisolated static let tracksPreviewLimit: Int = 5

    public nonisolated static let staffCollapsedPersonLimit: Int = 4
    public nonisolated static let staffChipAvatarSize: CGFloat = 24

    public nonisolated static let episodeGridColumns: Int = 5
    public nonisolated static let episodeGridCellMinHeight: CGFloat = 56
    public nonisolated static let episodeGridCellContentSpacing: CGFloat = 3
    public nonisolated static let episodeKeycapBevelWidth: CGFloat = ChogumiControlMetrics.strokeBorderWidth
    public nonisolated static let episodeKeycapPressedScale: CGFloat = ChogumiControlMetrics.pressedButtonScale
    public nonisolated static let episodeKeycapPressedOffsetY: CGFloat = 1
    public nonisolated static let episodeWatchedShadowRadius: CGFloat = 3
    public nonisolated static let episodeWatchedShadowY: CGFloat = 1.5
    public nonisolated static let episodeNextLightShadowRadius: CGFloat = 9
    public nonisolated static let episodeNextShadowY: CGFloat = 4
    public nonisolated static let episodeAiredShadowRadius: CGFloat = 5
    public nonisolated static let episodeAiredShadowY: CGFloat = 2
    public nonisolated static let episodeRecessedBorderWidth: CGFloat = 0.5
    public nonisolated static let episodeRailCascadeStep: Double = 0.028
    public nonisolated static let episodeGridCascadeStep: Double = 0.022
    public nonisolated static let episodeCascadeMaxSteps: Int = 12
    public nonisolated static let episodeRailPanLeadDelay: Double = 0.105
    public nonisolated static let episodeRailPanMaxStaggerCount: Int = 5
    public nonisolated static let episodeRetractBlueMeltOffset: Double = 0.135
    public nonisolated static let episodeCascadeSettleDuration: Double = 0.30
    public nonisolated static let episodeCascadeCleanupMargin: Double = 0.15
    public nonisolated static let episodeCompletionWavePause: Double = 0.24
    public nonisolated static let episodeCompletionWaveStep: Double = 0.022
    public nonisolated static let episodeCompletionWaveMaxSteps: Int = 15
    public nonisolated static let episodeAdvanceDipScale: CGFloat = 0.89
    public nonisolated static let episodeAdvancePeakScale: CGFloat = 1.04
    public nonisolated static let episodePromotedDipScale: CGFloat = 0.97
    public nonisolated static let episodePromotedPeakScale: CGFloat = 1.022
    public nonisolated static let episodeRetractDipScale: CGFloat = 0.935
    public nonisolated static let episodeRetractDipOffsetY: CGFloat = 1.8
    public nonisolated static let episodeWaveBumpPeakScale: CGFloat = 1.10
    public nonisolated static let episodeWaveBumpRiseDuration: Double = 0.13
    public nonisolated static let episodeUnairedShakeAmplitude: CGFloat = 4.5
    public nonisolated static let episodeUnairedShakeStepDuration: Double = 0.055
    public nonisolated static let episodeUnairedShakeFactors: [CGFloat] = [-1.0, 0.88, -0.56, 0.22, 0.0]
    public nonisolated static let episodeCheckmarkHiddenScale: CGFloat = 0.35
    public nonisolated static let episodeFeedbackDipDuration: Double = 0.055
    public nonisolated static let episodeFeedbackRiseDuration: Double = 0.105
    public nonisolated static let episodeFeedbackRimWidth: CGFloat = 1.5
    public nonisolated static let episodeAdvanceGlowRadius: CGFloat = 10
    public nonisolated static let episodeAdvanceGlowY: CGFloat = 3
    public nonisolated static let episodeRetractGlowRadius: CGFloat = 9
    public nonisolated static let episodeRetractGlowY: CGFloat = 2
    public nonisolated static let episodeSweepWidthFraction: CGFloat = 0.62
    public nonisolated static let episodeSweepMinWidth: CGFloat = 24
    public nonisolated static let episodeSweepHeightMultiplier: CGFloat = 1.6
    public nonisolated static let episodeSweepVerticalOffsetFraction: CGFloat = -0.3
    public nonisolated static let episodeSweepLeadingEdgeFraction: CGFloat = -1.05
    public nonisolated static let episodeSweepTrailingEdgeFraction: CGFloat = 1.15
    public nonisolated static let episodeSweepTiltDegrees: Double = 14
    public nonisolated static let episodeAdvanceSweepPeakOpacity: Double = 0.90
    public nonisolated static let episodeRetractSweepPeakOpacity: Double = 0.95
    public nonisolated static let episodeWashRiseDuration: Double = 0.095
    public nonisolated static let episodeWashHoldDuration: Double = 0.22
    public nonisolated static let episodeWashFadeDuration: Double = 0.31
    public nonisolated static let episodeWashReducedDuration: Double = 0.22
    public nonisolated static let episodeWashReducedRiseFraction: Double = 0.45
    public nonisolated static let episodeWashReducedFadeFraction: Double = 0.55
    public nonisolated static let episodeWashReducedPeakOpacity: Double = 0.72
    public nonisolated static let episodeAdvanceSweepDuration: Double = 0.40
    public nonisolated static let episodeRetractSweepDuration: Double = 0.38
    public nonisolated static let episodeRangeSegmentMinWidth: CGFloat = 68
    public nonisolated static let episodeRangeSegmentHeight: CGFloat = 32
    public nonisolated static let episodeRangeSegmentSpacing: CGFloat = 2
    public nonisolated static let episodeRangeTrackPadding: CGFloat = 3
    public nonisolated static let episodeRangeIndicatorShadowRadius: CGFloat = 4
    public nonisolated static let episodeRangeIndicatorShadowY: CGFloat = 1.5
    public nonisolated static let posterGridColumns: Int = 3

    public nonisolated static let thumbDockHeight: CGFloat = 46
    public nonisolated static let thumbDockRatingBadgeVerticalPadding: CGFloat = 2
    public nonisolated static let thumbDockNoticeExtraInset: CGFloat = 68

    public nonisolated static let communityDigestAvatarSize: CGFloat = 22
    public nonisolated static let communityDigestAvatarLimit: Int = 3
    public nonisolated static let communityDigestTabIndicatorHeight: CGFloat = 2
    public nonisolated static let communityDigestReviewPreviewLimit: Int = 2
    public nonisolated static let communityDigestRowPreviewLimit: Int = 3
    public nonisolated static let communityDigestSkeletonRowCount: Int = 2
    public nonisolated static let communityDigestSkeletonTitleWidth: CGFloat = 220
    public nonisolated static let communityDigestSkeletonMetaWidth: CGFloat = 148
    public nonisolated static let peopleRowAvatarSize: CGFloat = 52

    public nonisolated static let chartDefaultHeight: CGFloat = 168
    public nonisolated static let chartCompactHeight: CGFloat = 132
    public nonisolated static let controversyTrackHeight: CGFloat = 10
}

// MARK: - 简介信任门控与占位槽

/// 作品详情异步字段的三态填充槽：未获完整详情时占位防跳高，完整详情确认空白时彻底收起。
public enum SubjectSlotFill<Value: Sendable>: Sendable {
    case real(Value)
    case placeholder
    case absent
}

extension SubjectSlotFill: Equatable where Value: Equatable {}

/// 仅当 `subject.hasFullDetail == true` 且简介非空时返回可信正文，避免列表/搜索残缺快照闪现半截或空态跳变。
public func trustedSummaryOf(_ subject: SubjectBo?) -> String? {
    guard let subject, subject.hasFullDetail else { return nil }
    let trimmed = subject.summary.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
}

/// 作品简介三态推导：`!hasFullDetail` 渲染骨架行，`hasFullDetail && 非空` 渲染正文，否则隐藏。
public func synopsisSlot(for subject: SubjectBo?) -> SubjectSlotFill<String> {
    guard let subject, subject.hasFullDetail else {
        return .placeholder
    }
    if let trusted = trustedSummaryOf(subject) {
        return .real(trusted)
    }
    return .absent
}

/// 当作品存在中文译名且原名不同时，返回副标题原名；相同或原名为空时返回 `nil`。
public func originalTitleNote(for subject: SubjectBo) -> String? {
    let rawName = subject.name.trimmingCharacters(in: .whitespacesAndNewlines)
    let shown = subject.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !rawName.isEmpty, rawName != shown else { return nil }
    return rawName
}

// MARK: - 沉浸式首屏元信息与双胶囊推导

/// 首屏「评分」液态玻璃胶囊投影（受 `features.publicRatings` 严格门控）。
public struct SubjectScorePillPresentation: Sendable, Equatable, Hashable {
    public let scoreText: String
    public let showsPerspectiveAction: Bool
    public let accessibilityLabel: String

    public init(
        scoreText: String,
        showsPerspectiveAction: Bool,
        accessibilityLabel: String
    ) {
        self.scoreText = scoreText
        self.showsPerspectiveAction = showsPerspectiveAction
        self.accessibilityLabel = accessibilityLabel
    }
}

/// 作品统计透视入口可见性唯一规则：公共评分开启且总评人数未明确低于 `statsMinRatings`（10 人）。
public func subjectStatsVisible(ratingTotal: Int?, features: AppFeatures) -> Bool {
    guard features.publicRatings else { return false }
    if let ratingTotal {
        return ratingTotal >= statsMinRatings
    }
    return true
}

/// 将单个 `SubjectMetaPart` 格式化为展示文本（无千分位逗号、无中点字符，汉字与拉丁/数字间保留半角空格）。
public func formatSubjectMetaPart(_ part: SubjectMetaPart) -> String {
    switch part {
    case .text(let value):
        return ChogumiTextFormatting.spacedCJK(value.trimmingCharacters(in: .whitespacesAndNewlines))
    case .infoboxValue(let value):
        return ChogumiTextFormatting.spacedCJK(value.trimmingCharacters(in: .whitespacesAndNewlines))
    case .typeName(let type):
        return type.displayName
    case .date(let ym):
        if let month = ym.month {
            return "\(String(ym.year)) 年 \(String(month)) 月"
        }
        return "\(String(ym.year)) 年"
    case .count(let unit, let count):
        switch unit {
        case .episode:
            return "全 \(String(count)) 话"
        case .volume:
            return "全 \(String(count)) 卷"
        case .track:
            return "\(String(count)) 首"
        }
    }
}

/// 提取首屏 `MetaText` 使用的元信息数组（零圆点分隔符）。
public func subjectHeroMetaStrings(_ subject: SubjectBo) -> [String] {
    subjectMetaParts(subject)
        .map(formatSubjectMetaPart)
        .filter { !$0.isEmpty }
}

/// 首屏完整展示投影：居中主标题、原名注记、`MetaText` 段落、评分胶囊与资料胶囊。
public struct SubjectHeroPresentation: Sendable, Equatable {
    public let displayTitle: String
    public let originalTitle: String?
    public let metaParts: [String]
    public let scorePill: SubjectScorePillPresentation?
    public let infoAndTagsPillTitle: String

    public init(subject: SubjectBo, features: AppFeatures) {
        self.displayTitle = subject.displayName
        self.originalTitle = originalTitleNote(for: subject)
        self.metaParts = subjectHeroMetaStrings(subject)
        self.infoAndTagsPillTitle = "资料"

        if features.publicRatings, subject.ratingScore > 0 {
            let formattedScore = String(format: "%.1f 分", subject.ratingScore)
            let canOpenStats = subjectStatsVisible(ratingTotal: subject.ratingTotal, features: features)
            let a11y = canOpenStats
                ? "评分 \(formattedScore)，打开数据透视"
                : "评分 \(formattedScore)"
            self.scorePill = SubjectScorePillPresentation(
                scoreText: formattedScore,
                showsPerspectiveAction: canOpenStats,
                accessibilityLabel: a11y
            )
        } else {
            self.scorePill = nil
        }
    }
}

/// 首屏紧凑双液态玻璃胶囊行（`★ XX.X 分` 与 `资料`）：锁定单行水平理想宽度，杜绝受限宽度下折行。
public struct SubjectHeroGlassPillsView: View {
    public let scorePill: SubjectScorePillPresentation?
    public let infoTitle: String
    public let infoTransitionSourceID: ChogumiTransitionSourceID?
    public let transitionNamespace: Namespace.ID?
    public let onOpenStats: @MainActor () -> Void
    public let onOpenInfoAndTags: @MainActor () -> Void

    public init(
        scorePill: SubjectScorePillPresentation?,
        infoTitle: String,
        infoTransitionSourceID: ChogumiTransitionSourceID? = nil,
        transitionNamespace: Namespace.ID? = nil,
        onOpenStats: @escaping @MainActor () -> Void,
        onOpenInfoAndTags: @escaping @MainActor () -> Void
    ) {
        self.scorePill = scorePill
        self.infoTitle = infoTitle
        self.infoTransitionSourceID = infoTransitionSourceID
        self.transitionNamespace = transitionNamespace
        self.onOpenStats = onOpenStats
        self.onOpenInfoAndTags = onOpenInfoAndTags
    }

    public var body: some View {
        GlassEffectContainer(spacing: ChogumiSpacing.xs) {
            HStack(spacing: ChogumiSpacing.xs) {
                if let scorePill {
                    scoreCapsule(scorePill)
                }

                infoCapsule
            }
        }
    }

    @ViewBuilder
    private func scoreCapsule(_ pill: SubjectScorePillPresentation) -> some View {
        let content = HStack(spacing: ChogumiSpacing.xxs) {
            Image(systemName: "star.fill")
                .font(ChogumiTypography.badge)
                .foregroundStyle(ChogumiColors.ratingStar)
                .accessibilityHidden(true)

            Text(verbatim: pill.scoreText)
                .font(ChogumiTypography.actionCompact)
                .foregroundStyle(ChogumiColors.inkPrimary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)

            if pill.showsPerspectiveAction {
                Image(systemName: "chevron.right")
                    .font(.system(.caption2, design: .default, weight: .semibold))
                    .foregroundStyle(ChogumiColors.inkSecondary)
                    .accessibilityHidden(true)
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .padding(.horizontal, ChogumiSpacing.sm)
        .frame(minHeight: SubjectDetailMetrics.heroPillHeight)
        .glassEffect(.regular.interactive(pill.showsPerspectiveAction), in: .capsule)
        .fixedSize(horizontal: true, vertical: false)

        if pill.showsPerspectiveAction {
            Button(action: onOpenStats) {
                content
                    .frame(minHeight: ChogumiControlMetrics.secondaryButtonHitHeight)
                    .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: pill.accessibilityLabel))
        } else {
            content
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: pill.accessibilityLabel))
        }
    }

    private var infoCapsule: some View {
        Button(action: onOpenInfoAndTags) {
            HStack(spacing: ChogumiSpacing.xxs) {
                Text(verbatim: infoTitle)
                    .font(ChogumiTypography.actionCompact)
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)

                Image(systemName: "chevron.right")
                    .font(.system(.caption2, design: .default, weight: .semibold))
                    .foregroundStyle(ChogumiColors.inkSecondary)
                    .accessibilityHidden(true)
            }
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, ChogumiSpacing.sm)
            .frame(minHeight: SubjectDetailMetrics.heroPillHeight)
            .glassEffect(.regular.interactive(), in: .capsule)
            .fixedSize(horizontal: true, vertical: false)
            .chogumiZoomSource(
                id: infoTransitionSourceID,
                in: transitionNamespace,
                cornerRadius: SubjectDetailMetrics.heroPillHeight / 2
            )
            .frame(minHeight: ChogumiControlMetrics.secondaryButtonHitHeight)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: "查看条目资料与标签"))
    }
}

// MARK: - 条目资料分区与公共/用户标签整理

/// 资料面板或制作人员补充区的单行键值事实。
public struct SubjectFactRow: Identifiable, Sendable, Equatable, Hashable {
    public var id: String { key }
    public let key: String
    public let value: String

    public init(key: String, value: String) {
        self.key = key
        self.value = value
    }
}

/// `infobox` 拆分结果：作品自身属性归入 `workFacts`，未关联人物卡的职位归入 `otherStaffFacts`。
public struct SubjectInfoPartition: Sendable, Equatable {
    public let workFacts: [SubjectFactRow]
    public let otherStaffFacts: [SubjectFactRow]

    public init(workFacts: [SubjectFactRow], otherStaffFacts: [SubjectFactRow]) {
        self.workFacts = workFacts
        self.otherStaffFacts = otherStaffFacts
    }
}

/// 资料与标签半屏面板中的单个可点击标签芯片。
public struct SubjectTagChip: Identifiable, Sendable, Equatable, Hashable {
    public var id: String { "\(source.rawValue):\(name)" }
    public let name: String
    public let count: Int
    public let isMeta: Bool
    public let source: TagSource

    public init(name: String, count: Int, isMeta: Bool, source: TagSource) {
        self.name = name
        self.count = count
        self.isMeta = isMeta
        self.source = source
    }
}

private let workFactKeySet: Set<String> = [
    "中文名", "别名", "话数", "放送开始", "放送星期", "官方网站", "在线播放平台",
    "播放电视台", "其他电视台", "播放结束", "链接", "Copyright",
    "发售日", "开始", "结束", "上映年度", "片长",
    "价格", "页数", "ISBN", "册数",
    "发售日期", "版本特性", "播放时长", "碟片数量",
    "平台", "游戏类型", "游戏引擎", "游玩人数", "发行日期", "售价", "website",
    "集数", "季数", "类型", "国家/地区", "语言", "每集长", "电视网", "电视台", "频道",
    "视频制式", "音频制式", "首播国家", "首播地区", "台湾名称", "港澳名称", "马新名称",
    "imdb_id", "tvdb_id", "上映日", "tmdb_id", "尺寸",
]

/// 对齐领域规格拆分作品基础资料与未建卡制作人员信息。
public func subjectInfoPartition(
    subject: SubjectBo,
    displayedTitle: String,
    linkedStaffPositions: Set<String>
) -> SubjectInfoPartition {
    var groupedValues: [String: [String]] = [:]
    var keyOrder: [String] = []

    for item in subject.infobox {
        let key = item.key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { continue }
        let cleaned = item.values
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !cleaned.isEmpty else { continue }
        if groupedValues[key] == nil {
            keyOrder.append(key)
            groupedValues[key] = []
        }
        for val in cleaned where !(groupedValues[key]?.contains(val) ?? false) {
            groupedValues[key]?.append(val)
        }
    }

    let normalizedTitle = displayedTitle.trimmingCharacters(in: .whitespacesAndNewlines)
    var workFacts: [SubjectFactRow] = []
    var otherStaffFacts: [SubjectFactRow] = []

    for key in keyOrder {
        guard let values = groupedValues[key], !values.isEmpty else { continue }
        let joined = values.joined(separator: "、")
        if workFactKeySet.contains(key) {
            if key == "中文名", values.count == 1, values[0] == normalizedTitle {
                continue
            }
            workFacts.append(SubjectFactRow(key: key, value: joined))
        } else if !linkedStaffPositions.contains(key) {
            otherStaffFacts.append(SubjectFactRow(key: key, value: joined))
        }
    }

    return SubjectInfoPartition(workFacts: workFacts, otherStaffFacts: otherStaffFacts)
}

/// 展开 `SubjectInfoAndTagsSheet` 所需的全部有效 `infobox` 键值行（过滤与主标题完全重复的单值「中文名」）。
public func allSubjectInfoboxRows(subject: SubjectBo) -> [SubjectFactRow] {
    let partition = subjectInfoPartition(
        subject: subject,
        displayedTitle: subject.displayName,
        linkedStaffPositions: []
    )
    return partition.workFacts + partition.otherStaffFacts
}

/// 提取作品全部标签芯片：官方公共 `metaTags` 置顶（附匹配票数），随后为去重后的高赞用户标签（剔除作品原名/译名重复项）。
public func subjectTagChips(for subject: SubjectBo) -> [SubjectTagChip] {
    let tagCountByName = Dictionary(
        subject.tags.map { ($0.name.trimmingCharacters(in: .whitespacesAndNewlines), $0.count) },
        uniquingKeysWith: { first, _ in first }
    )
    let rawTitle = subject.name.trimmingCharacters(in: .whitespacesAndNewlines)
    let cnTitle = subject.nameCn.trimmingCharacters(in: .whitespacesAndNewlines)

    var seen = Set<String>()
    var chips: [SubjectTagChip] = []

    for rawMeta in subject.metaTags {
        let name = rawMeta.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, seen.insert(name).inserted else { continue }
        chips.append(
            SubjectTagChip(
                name: name,
                count: tagCountByName[name] ?? 0,
                isMeta: true,
                source: .publicTag
            )
        )
    }

    for tag in subject.tags {
        let name = tag.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty,
              name != rawTitle,
              name != cnTitle,
              seen.insert(name).inserted else {
            continue
        }
        chips.append(
            SubjectTagChip(
                name: name,
                count: max(0, tag.count),
                isMeta: false,
                source: .user
            )
        )
    }

    return chips
}

// MARK: - 底部液态玻璃拇指坞推导与收藏状态胶囊

/// 底部液态玻璃拇指坞状态投影：精简为右侧单一收藏状态入口，杜绝书签图标，严格复用 `ChogumiCollectionStatusSymbol` 五态语义图标与收藏动词。
public struct SubjectThumbDockPresentation: Sendable, Equatable, Hashable {
    public let isCollected: Bool
    public let collectionType: CollectionType?
    public let showsLoadingSpinner: Bool
    public let leadingSymbolName: String
    public let statusTitle: String
    public let displayLabel: String
    public let ratingText: String?
    public let accessibilityLabel: String

    public init(
        subjectType: SubjectType?,
        collectionLoad: Load<UserCollectionBo?>,
        isCreatingCollection: Bool = false
    ) {
        let collection = collectionLoad.valueOrNil ?? nil
        let isPendingLoad: Bool = if case .pending = collectionLoad { true } else { false }
        let collectedType = collection.flatMap { $0.type == .unknown ? nil : $0.type }

        if let collectedType {
            let verbStatus = collectedType.displayLabel(for: subjectType)
            let rate = collection?.rate ?? 0
            let rateBadge = rate > 0 ? "★ \(String(rate))" : nil
            self.isCollected = true
            self.collectionType = collectedType
            self.showsLoadingSpinner = isPendingLoad || isCreatingCollection
            self.leadingSymbolName = ChogumiCollectionStatusSymbol.symbolName(for: collectedType) ?? "checkmark"
            self.statusTitle = verbStatus
            self.displayLabel = verbStatus
            self.ratingText = rateBadge
            if let rateBadge {
                self.accessibilityLabel = "已收藏：\(verbStatus)，我的评分 \(rateBadge)，点击编辑收藏"
            } else {
                self.accessibilityLabel = "已收藏：\(verbStatus)，点击编辑收藏"
            }
        } else {
            self.isCollected = false
            self.collectionType = nil
            self.showsLoadingSpinner = isPendingLoad || isCreatingCollection
            self.leadingSymbolName = "plus"
            self.statusTitle = "收藏管理"
            self.displayLabel = "＋ 收藏管理"
            self.ratingText = nil
            self.accessibilityLabel = isPendingLoad ? "正在读取收藏状态" : "收藏管理"
        }
    }
}

/// 底部液态玻璃拇指操作坞：右对齐渲染单一收藏状态液态玻璃胶囊（五态语义图标 + 动词 + 可选评分 / `＋ 收藏管理`），
/// 锁定单行理想宽度防止在空格或紧凑容器下折行。
public struct SubjectBottomThumbDockView: View {
    public let presentation: SubjectThumbDockPresentation
    public let transitionSourceID: ChogumiTransitionSourceID?
    public let transitionNamespace: Namespace.ID?
    public let onTapCollection: @MainActor () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        presentation: SubjectThumbDockPresentation,
        transitionSourceID: ChogumiTransitionSourceID? = nil,
        transitionNamespace: Namespace.ID? = nil,
        onTapCollection: @escaping @MainActor () -> Void
    ) {
        self.presentation = presentation
        self.transitionSourceID = transitionSourceID
        self.transitionNamespace = transitionNamespace
        self.onTapCollection = onTapCollection
    }

    public var body: some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0)

            primaryCollectionCapsule
        }
        .padding(.horizontal, ChogumiSpacing.md)
        .padding(.top, ChogumiSpacing.xs)
        .padding(.bottom, ChogumiSpacing.xs)
        .animation(
            ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion),
            value: presentation.collectionType
        )
        .animation(
            ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion),
            value: presentation.displayLabel
        )
        .animation(
            ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reduceMotion),
            value: presentation.ratingText
        )
    }

    private var primaryCollectionCapsule: some View {
        let glass: Glass = presentation.isCollected
            ? .regular.interactive()
            : .regular.tint(ChogumiColors.accent).interactive()

        return Button(action: onTapCollection) {
            primaryCollectionCapsuleLabel
                .glassEffect(glass, in: .capsule)
                .chogumiZoomSource(
                    id: transitionSourceID,
                    in: transitionNamespace,
                    cornerRadius: SubjectDetailMetrics.thumbDockHeight / 2
                )
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: presentation.accessibilityLabel))
    }

    @ViewBuilder
    private var primaryCollectionCapsuleLabel: some View {
        if presentation.isCollected {
            HStack(spacing: ChogumiSpacing.xs) {
                if presentation.showsLoadingSpinner {
                    ProgressView()
                        .controlSize(.small)
                } else if let collectionType = presentation.collectionType {
                    ChogumiCollectionStatusIcon(
                        collectionType: collectionType,
                        font: ChogumiTypography.actionPrimary,
                        imageScale: .small
                    )
                    .accessibilityHidden(true)
                } else {
                    Image(systemName: presentation.leadingSymbolName)
                        .font(ChogumiTypography.actionPrimary)
                        .imageScale(.small)
                        .foregroundStyle(ChogumiColors.positive)
                        .accessibilityHidden(true)
                }

                Text(verbatim: presentation.statusTitle)
                    .font(ChogumiTypography.actionPrimary)
                    .foregroundStyle(ChogumiColors.inkPrimary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)

                if let ratingText = presentation.ratingText {
                    SubjectThumbDockRatingBadge(text: ratingText)
                }
            }
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, ChogumiSpacing.lg)
            .frame(minHeight: SubjectDetailMetrics.thumbDockHeight)
        } else {
            HStack(spacing: ChogumiSpacing.xs) {
                if presentation.showsLoadingSpinner {
                    ProgressView()
                        .controlSize(.small)
                        .tint(ChogumiColors.coverBadgeForeground)
                }

                Text(verbatim: presentation.displayLabel)
                    .font(ChogumiTypography.actionPrimary)
                    .foregroundStyle(ChogumiColors.coverBadgeForeground)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, ChogumiSpacing.xl)
            .frame(
                minWidth: ChogumiControlMetrics.primaryButtonMinWidth,
                minHeight: SubjectDetailMetrics.thumbDockHeight
            )
        }
    }
}

/// 底部拇指坞主胶囊内的星级小徽章：锁定单行水平理想宽度，防止在空格处拆成上下双行。
public struct SubjectThumbDockRatingBadge: View {
    public let text: String

    public init(text: String) {
        self.text = text
    }

    public var body: some View {
        Text(verbatim: text)
            .font(ChogumiTypography.actionCompact.monospacedDigit())
            .foregroundStyle(ChogumiColors.ratingStar)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, ChogumiSpacing.xs)
            .padding(.vertical, SubjectDetailMetrics.thumbDockRatingBadgeVerticalPadding)
            .background(ChogumiColors.warningSoft, in: .capsule)
            .fixedSize(horizontal: true, vertical: false)
    }
}

// MARK: - 章节进度横向光感灯牌与单行本 / 曲目推导

/// 横向光感章节磁贴的五种视觉态。
public enum LuminousEpisodeVisualState: Sendable, Equatable, Hashable {
    case watched
    case currentWatched
    case nextUnwatched
    case airedUnwatched
    case unaired
}

/// 章节横轨与 5 列章节网格共用的多材质微雕键帽色板（唯一真源）：
/// 所有已看章节统一使用单一瓷青色阶，下一话以实心缎面钴蓝键帽作为焦点击打点，
/// 已播未看呈现抬升陶白/中性炭黑键帽，未播退回平面凹槽虚位。
public struct EpisodeTileVisualPalette: Sendable, Equatable {
    public let topFill: Color
    public let bottomFill: Color
    public let topBevel: Color
    public let bottomShade: Color
    public let border: Color
    public let borderWidth: CGFloat
    public let codeColor: Color
    public let titleColor: Color
    public let metaColor: Color
    public let shadowColor: Color
    public let shadowRadius: CGFloat
    public let shadowY: CGFloat
    public let isRecessed: Bool

    public init(
        topFill: Color,
        bottomFill: Color,
        topBevel: Color,
        bottomShade: Color,
        border: Color,
        borderWidth: CGFloat,
        codeColor: Color,
        titleColor: Color,
        metaColor: Color,
        shadowColor: Color,
        shadowRadius: CGFloat,
        shadowY: CGFloat,
        isRecessed: Bool
    ) {
        self.topFill = topFill
        self.bottomFill = bottomFill
        self.topBevel = topBevel
        self.bottomShade = bottomShade
        self.border = border
        self.borderWidth = borderWidth
        self.codeColor = codeColor
        self.titleColor = titleColor
        self.metaColor = metaColor
        self.shadowColor = shadowColor
        self.shadowRadius = shadowRadius
        self.shadowY = shadowY
        self.isRecessed = isRecessed
    }

    private static func makePalette(
        colors: ChogumiEpisodeKeycapColorSet,
        borderWidth: CGFloat,
        shadowRadius: CGFloat,
        shadowY: CGFloat,
        isRecessed: Bool
    ) -> EpisodeTileVisualPalette {
        EpisodeTileVisualPalette(
            topFill: colors.topFill,
            bottomFill: colors.bottomFill,
            topBevel: colors.topBevel,
            bottomShade: colors.bottomShade,
            border: colors.border,
            borderWidth: borderWidth,
            codeColor: colors.codeColor,
            titleColor: colors.titleColor,
            metaColor: colors.metaColor,
            shadowColor: colors.shadowColor,
            shadowRadius: shadowRadius,
            shadowY: shadowY,
            isRecessed: isRecessed
        )
    }

    public static func resolve(
        for visualState: LuminousEpisodeVisualState,
        colorScheme: ColorScheme
    ) -> EpisodeTileVisualPalette {
        let isDark = colorScheme == .dark
        switch visualState {
        case .watched, .currentWatched:
            return makePalette(
                colors: ChogumiEpisodeKeycapColors.colors(for: .watched, colorScheme: colorScheme),
                borderWidth: ChogumiControlMetrics.strokeHairlineWidth,
                shadowRadius: SubjectDetailMetrics.episodeWatchedShadowRadius,
                shadowY: SubjectDetailMetrics.episodeWatchedShadowY,
                isRecessed: false
            )

        case .nextUnwatched:
            return makePalette(
                colors: ChogumiEpisodeKeycapColors.colors(for: .next, colorScheme: colorScheme),
                borderWidth: ChogumiControlMetrics.strokeHairlineWidth,
                shadowRadius: isDark
                    ? SubjectDetailMetrics.luminousGlowRadius
                    : SubjectDetailMetrics.episodeNextLightShadowRadius,
                shadowY: SubjectDetailMetrics.episodeNextShadowY,
                isRecessed: false
            )

        case .airedUnwatched:
            return makePalette(
                colors: ChogumiEpisodeKeycapColors.colors(for: .aired, colorScheme: colorScheme),
                borderWidth: ChogumiControlMetrics.strokeHairlineWidth,
                shadowRadius: SubjectDetailMetrics.episodeAiredShadowRadius,
                shadowY: SubjectDetailMetrics.episodeAiredShadowY,
                isRecessed: false
            )

        case .unaired:
            return makePalette(
                colors: ChogumiEpisodeKeycapColors.colors(for: .unaired, colorScheme: colorScheme),
                borderWidth: SubjectDetailMetrics.episodeRecessedBorderWidth,
                shadowRadius: 0,
                shadowY: 0,
                isRecessed: true
            )
        }
    }

    public static func resolve(
        for cellKind: EpisodeCellKind,
        colorScheme: ColorScheme
    ) -> EpisodeTileVisualPalette {
        resolve(for: EpisodeVisualCategory(cellKind: cellKind), colorScheme: colorScheme)
    }

    public static func resolve(
        for category: EpisodeVisualCategory,
        colorScheme: ColorScheme
    ) -> EpisodeTileVisualPalette {
        switch category {
        case .watched:
            return resolve(for: LuminousEpisodeVisualState.watched, colorScheme: colorScheme)
        case .next:
            return resolve(for: LuminousEpisodeVisualState.nextUnwatched, colorScheme: colorScheme)
        case .aired:
            return resolve(for: LuminousEpisodeVisualState.airedUnwatched, colorScheme: colorScheme)
        case .unaired:
            return resolve(for: LuminousEpisodeVisualState.unaired, colorScheme: colorScheme)
        }
    }
}

/// 实体微雕键帽触感按钮样式：按下时顺滑微缩与 1pt 物理下沉，静息与按压层数恒定且严格遵循减弱动态效果。
public struct ChogumiTactileKeyButtonStyle: ButtonStyle {
    public let isInteractiveKey: Bool

    public init(isInteractiveKey: Bool = true) {
        self.isInteractiveKey = isInteractiveKey
    }

    public func makeBody(configuration: Configuration) -> some View {
        TactileKeyButtonBody(configuration: configuration, isInteractiveKey: isInteractiveKey)
    }
}

private struct TactileKeyButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let isInteractiveKey: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    private var isActivePress: Bool {
        isInteractiveKey && isEnabled && configuration.isPressed
    }

    var body: some View {
        configuration.label
            .scaleEffect(isActivePress && !reduceMotion ? SubjectDetailMetrics.episodeKeycapPressedScale : 1.0)
            .offset(y: isActivePress && !reduceMotion ? SubjectDetailMetrics.episodeKeycapPressedOffsetY : 0.0)
            .opacity(isActivePress && reduceMotion ? ChogumiControlMetrics.reducedMotionPressedButtonOpacity : 1.0)
            .animation(
                ChogumiMotion.resolved(ChogumiMotion.keycapPress, reducedMotion: reduceMotion),
                value: configuration.isPressed
            )
    }
}

/// 章节横轨与 5 列网格共用的微雕缎面键帽表面原语：
/// 四态静态渐变底膜叠放并以 120Hz GPU 透明度交叉溶合，彻底消除 SwiftUI 渐变色标跳切。
public struct EpisodeKeycapSurface: View {
    public let category: EpisodeVisualCategory
    public let cornerRadius: CGFloat

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(category: EpisodeVisualCategory, cornerRadius: CGFloat) {
        self.category = category
        self.cornerRadius = cornerRadius
    }

    public var body: some View {
        let activePalette = EpisodeTileVisualPalette.resolve(for: category, colorScheme: colorScheme)
        let crossfadeAnimation = ChogumiMotion.resolved(
            ChogumiMotion.episodeSurfaceCrossfade,
            reducedMotion: reduceMotion
        )

        ZStack {
            keycapLayer(for: .unaired)
            keycapLayer(for: .aired)
            keycapLayer(for: .watched)
            keycapLayer(for: .next)
        }
        .shadow(
            color: activePalette.shadowColor,
            radius: activePalette.shadowRadius,
            x: 0,
            y: activePalette.shadowY
        )
        .animation(crossfadeAnimation, value: category)
        .accessibilityHidden(true)
    }

    private func keycapLayer(for layerCategory: EpisodeVisualCategory) -> some View {
        let palette = EpisodeTileVisualPalette.resolve(for: layerCategory, colorScheme: colorScheme)
        let shape = ChogumiCornerShape(radius: cornerRadius)
        let innerShape = shape.inset(by: palette.borderWidth)

        return ZStack {
            shape.fill(
                LinearGradient(
                    colors: [palette.topFill, palette.bottomFill],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )

            if !palette.isRecessed {
                innerShape.strokeBorder(
                    LinearGradient(
                        stops: [
                            .init(color: palette.topBevel, location: 0.0),
                            .init(color: palette.topBevel.opacity(0.32), location: 0.16),
                            .init(color: .clear, location: 0.42),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: SubjectDetailMetrics.episodeKeycapBevelWidth
                )

                innerShape.strokeBorder(
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.58),
                            .init(color: palette.bottomShade.opacity(0.45), location: 0.84),
                            .init(color: palette.bottomShade, location: 1.0),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: SubjectDetailMetrics.episodeKeycapBevelWidth
                )
            }

            shape.strokeBorder(palette.border, lineWidth: palette.borderWidth)
        }
        .opacity(category == layerCategory ? 1 : 0)
    }
}

/// 章节键帽跨横轨与网格共用的四态视觉分类，作为状态过渡与双色反馈的单一真源。
public enum EpisodeVisualCategory: Sendable, Equatable, Hashable, CaseIterable {
    case watched
    case next
    case aired
    case unaired

    public nonisolated init(visualState: LuminousEpisodeVisualState) {
        switch visualState {
        case .watched, .currentWatched:
            self = .watched
        case .nextUnwatched:
            self = .next
        case .airedUnwatched:
            self = .aired
        case .unaired:
            self = .unaired
        }
    }

    public nonisolated init(cellKind: EpisodeCellKind) {
        switch cellKind {
        case .watched, .current:
            self = .watched
        case .next:
            self = .next
        case .aired, .wish:
            self = .aired
        case .dropped, .unaired:
            self = .unaired
        }
    }
}

/// 章节视觉态切换时触发的语义反馈脉冲类型。
public enum EpisodeFeedbackPulseKind: Sendable, Equatable, Hashable {
    case none
    case markedWatched
    case promotedToNext
    case unwatched
}

/// 章节双色级联与交互反馈事件语义类型（横轨与 5 列网格唯一真源）。
public enum EpisodeFeedbackKind: Sendable, Equatable, Hashable {
    /// 前进推进：鲜明翡翠过渡色 + 左→右扫光 + 正向微弹。
    case advance
    /// 后退回退：温润暖琥珀退潮色 + 右→左倒带扫光 + 临界阻尼零弹跳微沉。
    case retract
    /// 晋升为新的「下一话」：温和焦点轻抬。
    case promotedToNext
    /// 标完最终话后的反向庆祝波浪（对齐安卓 `TileWave`）。
    case waveBump
    /// 点击未播章节：阻尼水平轻抖拒绝。
    case unairedShake
}

/// 单个章节磁贴的最新反馈事件令牌（单调递增 `generation` 保证连续点击可靠重触发）。
public struct EpisodeTileFeedbackEvent: Sendable, Equatable, Hashable {
    public let generation: UInt64
    public let kind: EpisodeFeedbackKind

    public init(generation: UInt64, kind: EpisodeFeedbackKind) {
        self.generation = generation
        self.kind = kind
    }
}

/// 已通过登录与大跨度确认门控、真实提交写操作的章节点击快照，用于驱动视图层双色级联与方向平移。
public struct CommittedEpisodeTapEvent: Sendable, Equatable {
    public let id: UInt64
    public let tap: EpisodeTap
    public let previousWatchStates: [Int: EpisodeStatus]
    public let mainEpisodes: [EpisodeBo]

    public init(
        id: UInt64,
        tap: EpisodeTap,
        previousWatchStates: [Int: EpisodeStatus],
        mainEpisodes: [EpisodeBo]
    ) {
        self.id = id
        self.tap = tap
        self.previousWatchStates = previousWatchStates
        self.mainEpisodes = mainEpisodes
    }
}

/// 单个级联时间轴步骤。
public struct EpisodeCascadeStep: Sendable, Equatable, Hashable {
    public let episodeId: Int
    public let kind: EpisodeFeedbackKind
    public let delay: Double

    public init(episodeId: Int, kind: EpisodeFeedbackKind, delay: Double) {
        self.episodeId = episodeId
        self.kind = kind
        self.delay = delay
    }
}

/// 章节推进/回退级联、横轨方向平移与看完波浪的纯时间轴规划（100% 纯函数，便于单元测试校验）。
public struct EpisodeCascadePlan: Sendable, Equatable {
    public let isForward: Bool
    public let steps: [EpisodeCascadeStep]
    public let panDelay: Double
    public let retractFocalMeltDelay: Double?
    public let promotedEpisodeId: Int?
    public let completionWaveSteps: [EpisodeCascadeStep]
    public let completionWaveStartDelay: Double?

    public init(
        isForward: Bool,
        steps: [EpisodeCascadeStep],
        panDelay: Double,
        retractFocalMeltDelay: Double?,
        promotedEpisodeId: Int?,
        completionWaveSteps: [EpisodeCascadeStep],
        completionWaveStartDelay: Double?
    ) {
        self.isForward = isForward
        self.steps = steps
        self.panDelay = panDelay
        self.retractFocalMeltDelay = retractFocalMeltDelay
        self.promotedEpisodeId = promotedEpisodeId
        self.completionWaveSteps = completionWaveSteps
        self.completionWaveStartDelay = completionWaveStartDelay
    }

    /// 依据 `EpisodeTap.changes` 生成方向一致的级联计划：
    /// - 前进（`.fill`）：按正片升序从前往后依次点亮翡翠过渡色；标完全部正片时附带反向庆祝波浪；
    /// - 后退（`.clear`）：按正片逆序从后往前退潮暖琥珀色，并在横轨右移归中后再平滑溶入钴蓝「下一话」。
    public nonisolated static func build(
        tap: EpisodeTap,
        orderedEpisodeIds: [Int],
        nextEpisodeIdAfterTap: Int?,
        stepInterval: Double,
        maxCascadeSteps: Int = SubjectDetailMetrics.episodeCascadeMaxSteps,
        includeCompletionWave: Bool = false,
        reducedMotion: Bool
    ) -> EpisodeCascadePlan {
        let safeStep = max(0, stepInterval.isFinite ? stepInterval : 0)
        let safeCap = max(0, maxCascadeSteps)

        let fillIds = orderedEpisodeIds.filter { tap.changes[$0] == .fill }
        let clearIds = orderedEpisodeIds.filter { tap.changes[$0] == .clear }.reversed()
        let isForward = tap.forward || (!fillIds.isEmpty && clearIds.isEmpty)

        if isForward {
            let steps: [EpisodeCascadeStep] = fillIds.enumerated().map { idx, id in
                let delay = reducedMotion ? 0 : Double(min(idx, safeCap)) * safeStep
                return EpisodeCascadeStep(episodeId: id, kind: .advance, delay: delay)
            }
            let panDelay: Double = reducedMotion
                ? 0
                : SubjectDetailMetrics.episodeRailPanLeadDelay
                    + Double(min(max(steps.count - 1, 0), SubjectDetailMetrics.episodeRailPanMaxStaggerCount)) * safeStep

            var waveSteps: [EpisodeCascadeStep] = []
            var waveStartDelay: Double?
            if includeCompletionWave, tap.completes, !reducedMotion, !orderedEpisodeIds.isEmpty {
                let settleEnd = (steps.last?.delay ?? 0) + SubjectDetailMetrics.episodeCascadeSettleDuration
                let start = settleEnd + SubjectDetailMetrics.episodeCompletionWavePause
                waveStartDelay = start
                let reversedIds = Array(orderedEpisodeIds.reversed())
                waveSteps = reversedIds.enumerated().map { idx, id in
                    let delay = start
                        + Double(min(idx, SubjectDetailMetrics.episodeCompletionWaveMaxSteps))
                        * SubjectDetailMetrics.episodeCompletionWaveStep
                    return EpisodeCascadeStep(episodeId: id, kind: .waveBump, delay: delay)
                }
            }

            return EpisodeCascadePlan(
                isForward: true,
                steps: steps,
                panDelay: panDelay,
                retractFocalMeltDelay: nil,
                promotedEpisodeId: nextEpisodeIdAfterTap,
                completionWaveSteps: waveSteps,
                completionWaveStartDelay: waveStartDelay
            )
        } else {
            let orderedClears = Array(clearIds)
            let steps: [EpisodeCascadeStep] = orderedClears.enumerated().map { idx, id in
                let delay = reducedMotion ? 0 : Double(min(idx, safeCap)) * safeStep
                return EpisodeCascadeStep(episodeId: id, kind: .retract, delay: delay)
            }
            let panDelay: Double = reducedMotion
                ? 0
                : SubjectDetailMetrics.episodeRailPanLeadDelay
                    + Double(min(max(steps.count - 1, 0), SubjectDetailMetrics.episodeRailPanMaxStaggerCount)) * safeStep
            let meltDelay: Double? = reducedMotion
                ? nil
                : panDelay + SubjectDetailMetrics.episodeRetractBlueMeltOffset

            return EpisodeCascadePlan(
                isForward: false,
                steps: steps,
                panDelay: panDelay,
                retractFocalMeltDelay: meltDelay,
                promotedEpisodeId: nil,
                completionWaveSteps: [],
                completionWaveStartDelay: nil
            )
        }
    }
}

/// 章节横轨与 5 列网格共用的双色级联协调器（单一真源）：
/// 统一调度每集过渡色触发、级联期临时分类暂留、横轨平移节拍、后退归中融蓝与看完波浪，连点时自动取消旧任务。
@Observable
@MainActor
public final class EpisodeCascadeCoordinator {
    public private(set) var feedbackEvents: [Int: EpisodeTileFeedbackEvent] = [:]
    public private(set) var visualOverrides: [Int: EpisodeVisualCategory] = [:]

    @ObservationIgnored private var sessionGeneration: UInt64 = 0
    @ObservationIgnored private var eventGeneration: UInt64 = 0
    @ObservationIgnored private var scheduledTasks: [Task<Void, Never>] = []

    public nonisolated init() {}

    isolated deinit {
        for task in scheduledTasks {
            task.cancel()
        }
    }

    public func effectiveCategory(for episodeId: Int, fallback: EpisodeVisualCategory) -> EpisodeVisualCategory {
        visualOverrides[episodeId] ?? fallback
    }

    public func event(for episodeId: Int) -> EpisodeTileFeedbackEvent? {
        feedbackEvents[episodeId]
    }

    /// 触发未播章节的阻尼轻抖拒绝反馈（不中断或重置轨道焦点）。
    public func triggerUnairedShake(episodeId: Int) {
        emit(kind: .unairedShake, for: episodeId)
    }

    /// 触发特别篇单集切换的即刻双色过渡反馈（标为已看播翡翠 `.advance`，取消已看播暖琥珀 `.retract`，不干扰正片级联队列）。
    public func triggerSpecialToggle(episodeId: Int, isForward: Bool) {
        emit(kind: isForward ? .advance : .retract, for: episodeId)
    }

    /// 根据已提交的 `EpisodeTap` 启动一轮完整双色级联与可选横轨平移。
    public func start(
        tap: EpisodeTap,
        previousCategories: [Int: EpisodeVisualCategory],
        orderedEpisodeIds: [Int],
        nextEpisodeIdAfterTap: Int?,
        stepInterval: Double,
        includeCompletionWave: Bool = false,
        holdRetractFocalUntilMelt: Bool = false,
        reducedMotion: Bool,
        onPan: (@MainActor (_ isForward: Bool) -> Void)? = nil
    ) {
        cancelScheduledTasks()
        sessionGeneration &+= 1
        let session = sessionGeneration
        visualOverrides.removeAll()

        let plan = EpisodeCascadePlan.build(
            tap: tap,
            orderedEpisodeIds: orderedEpisodeIds,
            nextEpisodeIdAfterTap: nextEpisodeIdAfterTap,
            stepInterval: stepInterval,
            includeCompletionWave: includeCompletionWave,
            reducedMotion: reducedMotion
        )

        if reducedMotion {
            for step in plan.steps {
                emit(kind: step.kind, for: step.episodeId)
            }
            onPan?(plan.isForward)
            return
        }

        // 1. 预置级联队列中尚未轮到节拍的磁贴旧态，避免乐观写回令整排在 0ms 齐刷刷跳色。
        for step in plan.steps where step.delay > 0 {
            visualOverrides[step.episodeId] = previousCategories[step.episodeId]
                ?? (plan.isForward ? .aired : .watched)
        }
        if plan.isForward, let promotedId = plan.promotedEpisodeId, plan.panDelay > 0 {
            visualOverrides[promotedId] = previousCategories[promotedId] ?? .aired
        }

        var maxScheduledDelay = plan.panDelay

        // 2. 逐格触发前进翡翠充能或后退暖琥珀退潮。
        for step in plan.steps {
            maxScheduledDelay = max(maxScheduledDelay, step.delay)
            schedule(after: step.delay, session: session) { [weak self] in
                guard let self else { return }
                if plan.isForward {
                    self.visualOverrides.removeValue(forKey: step.episodeId)
                } else if holdRetractFocalUntilMelt, plan.retractFocalMeltDelay != nil {
                    self.visualOverrides[step.episodeId] = .aired
                } else {
                    self.visualOverrides.removeValue(forKey: step.episodeId)
                }
                self.emit(kind: step.kind, for: step.episodeId)
            }
        }

        // 3. 在被点卡片仍携带着过渡色余韵时触发方向平移（二次视觉确认）。
        schedule(after: plan.panDelay, session: session) { [weak self] in
            guard let self else { return }
            if plan.isForward, let promotedId = plan.promotedEpisodeId {
                self.visualOverrides.removeValue(forKey: promotedId)
                self.emit(kind: .promotedToNext, for: promotedId)
            }
            onPan?(plan.isForward)
        }

        // 4. 后退场景：新焦点卡片携暖琥珀滑入中央后再平滑溶入钴蓝「下一话」。
        if !plan.isForward, holdRetractFocalUntilMelt, let meltDelay = plan.retractFocalMeltDelay {
            maxScheduledDelay = max(maxScheduledDelay, meltDelay)
            schedule(after: meltDelay, session: session) { [weak self] in
                self?.visualOverrides.removeAll()
            }
        }

        // 5. 看完全部正片时的反向庆祝波浪（对齐安卓 TileWave）。
        for waveStep in plan.completionWaveSteps {
            maxScheduledDelay = max(maxScheduledDelay, waveStep.delay)
            schedule(after: waveStep.delay, session: session) { [weak self] in
                self?.emit(kind: waveStep.kind, for: waveStep.episodeId)
            }
        }

        // 6. 兜底清理：确保本轮结束后不残留任何临时覆写态。
        schedule(after: maxScheduledDelay + SubjectDetailMetrics.episodeCascadeCleanupMargin, session: session) { [weak self] in
            self?.visualOverrides.removeAll()
        }
    }

    public func reset() {
        sessionGeneration &+= 1
        cancelScheduledTasks()
        visualOverrides.removeAll()
        feedbackEvents.removeAll()
    }

    private func emit(kind: EpisodeFeedbackKind, for episodeId: Int) {
        eventGeneration &+= 1
        feedbackEvents[episodeId] = EpisodeTileFeedbackEvent(generation: eventGeneration, kind: kind)
    }

    private func cancelScheduledTasks() {
        for task in scheduledTasks {
            task.cancel()
        }
        scheduledTasks.removeAll()
    }

    private func schedule(
        after delay: Double,
        session: UInt64,
        action: @escaping @MainActor () -> Void
    ) {
        if delay <= 0 {
            action()
            return
        }
        let task = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self, self.sessionGeneration == session else { return }
            action()
        }
        scheduledTasks.append(task)
    }
}

/// 章节键帽状态转换语义映射纯函数（横轨与 5 列网格唯一真源）。
public enum EpisodeFeedbackTransition {
    public nonisolated static func resolvePulse(
        from old: EpisodeVisualCategory,
        to new: EpisodeVisualCategory
    ) -> EpisodeFeedbackPulseKind {
        guard old != new else { return .none }
        if new == .watched {
            return .markedWatched
        }
        if old == .watched {
            return .unwatched
        }
        if new == .next {
            return .promotedToNext
        }
        return .none
    }

    public nonisolated static func feedbackKind(for pulse: EpisodeFeedbackPulseKind) -> EpisodeFeedbackKind? {
        switch pulse {
        case .markedWatched: .advance
        case .unwatched: .retract
        case .promotedToNext: .promotedToNext
        case .none: nil
        }
    }
}

private struct EpisodeSweepKeyframe {
    var progress: CGFloat = 0
    var opacity: Double = 0
}

private struct EpisodeKeycapStateFeedbackModifier: ViewModifier {
    let category: EpisodeVisualCategory
    let cornerRadius: CGFloat
    let feedbackEvent: EpisodeTileFeedbackEvent?

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var advanceWashOpacity: Double = 0
    @State private var retractWashOpacity: Double = 0
    @State private var sweepDirection: ChogumiEpisodeFeedbackColors.Direction = .advance
    @State private var sweepTrigger: UInt64 = 0
    @State private var motionScale: CGFloat = 1.0
    @State private var motionOffsetY: CGFloat = 0
    @State private var shakeOffsetX: CGFloat = 0
    @State private var runGeneration: UInt64 = 0
    @State private var lastHandledEventGeneration: UInt64 = 0
    @State private var activeTasks: [Task<Void, Never>] = []

    func body(content: Content) -> some View {
        let shape = ChogumiCornerShape(radius: cornerRadius)
        let advanceWash = ChogumiEpisodeFeedbackColors.wash(for: .advance, colorScheme: colorScheme)
        let retractWash = ChogumiEpisodeFeedbackColors.wash(for: .retract, colorScheme: colorScheme)
        let activeSweepColor = sweepDirection == .advance ? advanceWash.sweep : retractWash.sweep

        content
            .overlay {
                // 所有过渡与扫光层常驻挂载，仅通过透明度与关键帧驱动，保证静息与脉冲期视图层数恒定且不被事务合并截断。
                ZStack {
                    ZStack {
                        shape.fill(
                            LinearGradient(
                                colors: [advanceWash.startFill, advanceWash.endFill],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        shape.strokeBorder(
                            advanceWash.border,
                            lineWidth: SubjectDetailMetrics.episodeFeedbackRimWidth
                        )
                    }
                    .shadow(
                        color: advanceWash.glow,
                        radius: SubjectDetailMetrics.episodeAdvanceGlowRadius,
                        x: 0,
                        y: SubjectDetailMetrics.episodeAdvanceGlowY
                    )
                    .opacity(advanceWashOpacity)

                    ZStack {
                        shape.fill(
                            LinearGradient(
                                colors: [retractWash.startFill, retractWash.endFill],
                                startPoint: .topTrailing,
                                endPoint: .bottomLeading
                            )
                        )
                        shape.strokeBorder(
                            retractWash.border,
                            lineWidth: SubjectDetailMetrics.episodeFeedbackRimWidth
                        )
                    }
                    .shadow(
                        color: retractWash.glow,
                        radius: SubjectDetailMetrics.episodeRetractGlowRadius,
                        x: 0,
                        y: SubjectDetailMetrics.episodeRetractGlowY
                    )
                    .opacity(retractWashOpacity)

                    GeometryReader { geo in
                        let geoSize = geo.size
                        let isReduced = reduceMotion
                        let isAdvance = sweepDirection == .advance
                        let bandWidth = max(
                            SubjectDetailMetrics.episodeSweepMinWidth,
                            geoSize.width * SubjectDetailMetrics.episodeSweepWidthFraction
                        )
                        LinearGradient(
                            colors: [.clear, activeSweepColor, .clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(
                            width: bandWidth,
                            height: geoSize.height * SubjectDetailMetrics.episodeSweepHeightMultiplier
                        )
                        .rotationEffect(
                            .degrees(
                                isAdvance
                                    ? -SubjectDetailMetrics.episodeSweepTiltDegrees
                                    : SubjectDetailMetrics.episodeSweepTiltDegrees
                            )
                        )
                        .keyframeAnimator(
                            initialValue: EpisodeSweepKeyframe(),
                            trigger: sweepTrigger
                        ) { sweepBand, value in
                            sweepBand
                                .offset(
                                    x: (geoSize.width - bandWidth) * 0.5 + value.progress * geoSize.width,
                                    y: geoSize.height * SubjectDetailMetrics.episodeSweepVerticalOffsetFraction
                                )
                                .opacity(isReduced ? 0 : value.opacity)
                        } keyframes: { _ in
                            let startProgress = isAdvance
                                ? SubjectDetailMetrics.episodeSweepLeadingEdgeFraction
                                : SubjectDetailMetrics.episodeSweepTrailingEdgeFraction
                            let endProgress = isAdvance
                                ? SubjectDetailMetrics.episodeSweepTrailingEdgeFraction
                                : SubjectDetailMetrics.episodeSweepLeadingEdgeFraction
                            let peakOpacity = isAdvance
                                ? SubjectDetailMetrics.episodeAdvanceSweepPeakOpacity
                                : SubjectDetailMetrics.episodeRetractSweepPeakOpacity
                            let duration = isAdvance
                                ? SubjectDetailMetrics.episodeAdvanceSweepDuration
                                : SubjectDetailMetrics.episodeRetractSweepDuration

                            KeyframeTrack(\.progress) {
                                MoveKeyframe(startProgress)
                                CubicKeyframe(endProgress, duration: duration)
                            }
                            KeyframeTrack(\.opacity) {
                                MoveKeyframe(peakOpacity)
                                LinearKeyframe(0, duration: duration)
                            }
                        }
                    }
                    .clipShape(shape)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .scaleEffect(reduceMotion ? 1.0 : motionScale)
            .offset(
                x: reduceMotion ? 0 : shakeOffsetX,
                y: reduceMotion ? 0 : motionOffsetY
            )
            .onChange(of: feedbackEvent) { _, newEvent in
                guard let newEvent, newEvent.generation != lastHandledEventGeneration else { return }
                lastHandledEventGeneration = newEvent.generation
                play(kind: newEvent.kind)
            }
            .onChange(of: category) { oldCategory, newCategory in
                guard feedbackEvent == nil else { return }
                let pulse = EpisodeFeedbackTransition.resolvePulse(from: oldCategory, to: newCategory)
                if let fallbackKind = EpisodeFeedbackTransition.feedbackKind(for: pulse) {
                    play(kind: fallbackKind)
                }
            }
            .onChange(of: reduceMotion) { _, isReduced in
                if isReduced {
                    resetImmediately()
                }
            }
            .onDisappear {
                resetImmediately()
            }
    }

    private func play(kind: EpisodeFeedbackKind) {
        cancelTasks()
        runGeneration &+= 1
        let gen = runGeneration

        switch kind {
        case .advance:
            retractWashOpacity = 0
            shakeOffsetX = 0
            motionOffsetY = 0
            playChromaticWash(direction: .advance, generation: gen)

            guard !reduceMotion else {
                motionScale = 1.0
                return
            }

            playSweep(direction: .advance)
            withAnimation(.easeOut(duration: SubjectDetailMetrics.episodeFeedbackDipDuration)) {
                motionScale = SubjectDetailMetrics.episodeAdvanceDipScale
            }
            scheduleStep(after: SubjectDetailMetrics.episodeFeedbackDipDuration, generation: gen) {
                withAnimation(.easeOut(duration: SubjectDetailMetrics.episodeFeedbackRiseDuration)) {
                    motionScale = SubjectDetailMetrics.episodeAdvancePeakScale
                }
            }
            scheduleStep(
                after: SubjectDetailMetrics.episodeFeedbackDipDuration + SubjectDetailMetrics.episodeFeedbackRiseDuration,
                generation: gen
            ) {
                withAnimation(ChogumiMotion.episodeAdvancePop) {
                    motionScale = 1.0
                }
            }

        case .retract:
            advanceWashOpacity = 0
            shakeOffsetX = 0
            playChromaticWash(direction: .retract, generation: gen)

            guard !reduceMotion else {
                motionScale = 1.0
                motionOffsetY = 0
                return
            }

            playSweep(direction: .retract)
            withAnimation(.easeOut(duration: SubjectDetailMetrics.episodeFeedbackDipDuration)) {
                motionScale = SubjectDetailMetrics.episodeRetractDipScale
                motionOffsetY = SubjectDetailMetrics.episodeRetractDipOffsetY
            }
            scheduleStep(after: SubjectDetailMetrics.episodeFeedbackDipDuration, generation: gen) {
                withAnimation(ChogumiMotion.episodeRetractSettle) {
                    motionScale = 1.0
                    motionOffsetY = 0
                }
            }

        case .promotedToNext:
            guard !reduceMotion else { return }
            withAnimation(.easeOut(duration: SubjectDetailMetrics.episodeFeedbackDipDuration)) {
                motionScale = SubjectDetailMetrics.episodePromotedDipScale
            }
            scheduleStep(after: SubjectDetailMetrics.episodeFeedbackDipDuration, generation: gen) {
                withAnimation(.easeOut(duration: SubjectDetailMetrics.episodeFeedbackRiseDuration)) {
                    motionScale = SubjectDetailMetrics.episodePromotedPeakScale
                }
            }
            scheduleStep(
                after: SubjectDetailMetrics.episodeFeedbackDipDuration + SubjectDetailMetrics.episodeFeedbackRiseDuration,
                generation: gen
            ) {
                withAnimation(ChogumiMotion.tapPlace) {
                    motionScale = 1.0
                }
            }

        case .waveBump:
            guard !reduceMotion else { return }
            withAnimation(.easeOut(duration: SubjectDetailMetrics.episodeWaveBumpRiseDuration)) {
                motionScale = SubjectDetailMetrics.episodeWaveBumpPeakScale
            }
            scheduleStep(after: SubjectDetailMetrics.episodeWaveBumpRiseDuration, generation: gen) {
                withAnimation(ChogumiMotion.episodeWaveBump) {
                    motionScale = 1.0
                }
            }

        case .unairedShake:
            guard !reduceMotion else { return }
            let amp = SubjectDetailMetrics.episodeUnairedShakeAmplitude
            let step = SubjectDetailMetrics.episodeUnairedShakeStepDuration
            for (index, factor) in SubjectDetailMetrics.episodeUnairedShakeFactors.enumerated() {
                scheduleStep(after: Double(index) * step, generation: gen) {
                    withAnimation(.easeOut(duration: step)) {
                        shakeOffsetX = amp * factor
                    }
                }
            }
        }
    }

    private func playChromaticWash(
        direction: ChogumiEpisodeFeedbackColors.Direction,
        generation: UInt64
    ) {
        if reduceMotion {
            let riseDuration = SubjectDetailMetrics.episodeWashReducedDuration
                * SubjectDetailMetrics.episodeWashReducedRiseFraction
            let fadeDuration = SubjectDetailMetrics.episodeWashReducedDuration
                * SubjectDetailMetrics.episodeWashReducedFadeFraction
            withAnimation(.easeOut(duration: riseDuration)) {
                if direction == .advance {
                    advanceWashOpacity = SubjectDetailMetrics.episodeWashReducedPeakOpacity
                } else {
                    retractWashOpacity = SubjectDetailMetrics.episodeWashReducedPeakOpacity
                }
            }
            scheduleStep(after: riseDuration, generation: generation) {
                withAnimation(.easeOut(duration: fadeDuration)) {
                    advanceWashOpacity = 0
                    retractWashOpacity = 0
                }
            }
            return
        }

        withAnimation(.easeOut(duration: SubjectDetailMetrics.episodeWashRiseDuration)) {
            if direction == .advance {
                advanceWashOpacity = 1.0
            } else {
                retractWashOpacity = 1.0
            }
        }
        let fadeStart = SubjectDetailMetrics.episodeWashRiseDuration + SubjectDetailMetrics.episodeWashHoldDuration
        scheduleStep(after: fadeStart, generation: generation) {
            withAnimation(.easeOut(duration: SubjectDetailMetrics.episodeWashFadeDuration)) {
                if direction == .advance {
                    advanceWashOpacity = 0
                } else {
                    retractWashOpacity = 0
                }
            }
        }
    }

    private func playSweep(direction: ChogumiEpisodeFeedbackColors.Direction) {
        sweepDirection = direction
        sweepTrigger &+= 1
    }

    private func scheduleStep(
        after delay: Double,
        generation: UInt64,
        action: @escaping @MainActor () -> Void
    ) {
        if delay <= 0 {
            action()
            return
        }
        let task = Task { @MainActor in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, runGeneration == generation else { return }
            action()
        }
        activeTasks.append(task)
    }

    private func cancelTasks() {
        for task in activeTasks {
            task.cancel()
        }
        activeTasks.removeAll()
    }

    private func resetImmediately() {
        runGeneration &+= 1
        cancelTasks()
        advanceWashOpacity = 0
        retractWashOpacity = 0
        motionScale = 1.0
        motionOffsetY = 0
        shakeOffsetX = 0
    }
}

public extension View {
    /// 章节键帽统一双色过渡、微弹/轻沉复位、看完波浪与未播轻抖修饰器（横轨与 5 列网格唯一真源）。
    func episodeKeycapStateFeedback(
        category: EpisodeVisualCategory,
        cornerRadius: CGFloat,
        feedbackEvent: EpisodeTileFeedbackEvent? = nil
    ) -> some View {
        modifier(
            EpisodeKeycapStateFeedbackModifier(
                category: category,
                cornerRadius: cornerRadius,
                feedbackEvent: feedbackEvent
            )
        )
    }
}

/// 单个横向光感章节磁贴模型。
public struct LuminousEpisodeTileModel: Identifiable, Sendable, Equatable, Hashable {
    public var id: Int { episode.id }
    public let episode: EpisodeBo
    public let epCodeText: String
    public let titleText: String
    public let commentCountText: String?
    public let visualState: LuminousEpisodeVisualState
    public let isMarkable: Bool

    public init(
        episode: EpisodeBo,
        epCodeText: String,
        titleText: String,
        commentCountText: String?,
        visualState: LuminousEpisodeVisualState,
        isMarkable: Bool
    ) {
        self.episode = episode
        self.epCodeText = epCodeText
        self.titleText = titleText
        self.commentCountText = commentCountText
        self.visualState = visualState
        self.isMarkable = isMarkable
    }
}

/// 作品详情首屏「章节进度」横向光感灯牌投影：支持超长篇窗口裁切、当前进度自动锚定与无千分位逗号编号。
public struct SubjectLuminousRailPresentation: Sendable, Equatable {
    public let tiles: [LuminousEpisodeTileModel]
    public let anchorEpisodeId: Int?
    public let currentWatchedEpisodeId: Int?
    public let nextUnwatchedEpisodeId: Int?
    public let totalMainCount: Int
    public let watchedMainCount: Int
    public let isWindowed: Bool
    public let progressSubtitle: String
    public let trailingAllTitle: String

    public init(
        episodes: [EpisodeBo],
        watchStates: [Int: EpisodeStatus],
        subjectDate: String?,
        today: BangumiSite.CalendarDay
    ) {
        let mains = EpisodeTracking.mainEpisodes(episodes)
        let current = EpisodeTracking.currentEpisode(episodes: mains, watchStates: watchStates)
        let next = EpisodeTracking.nextEpisode(episodes: mains, watchStates: watchStates)
        let effectiveAiredCount = EpisodeTracking.gaugeAiredCount(
            episodes: mains,
            subjectDate: subjectDate,
            today: today
        )
        let watchedCount = mains.count { watchStates[$0.id] == .done }

        self.totalMainCount = mains.count
        self.watchedMainCount = watchedCount
        self.currentWatchedEpisodeId = current?.id
        self.nextUnwatchedEpisodeId = next?.id

        let targetAnchorId = next?.id ?? current?.id ?? mains.first?.id
        self.anchorEpisodeId = targetAnchorId
        // 配合 LazyHStack + iOS 26 ScrollPosition 保留全量正片序列，彻底消除滑动窗口增删前置节点引发的坐标瞬移与篡位。
        self.isWindowed = false

        self.tiles = mains.enumerated().map { globalIdx, ep in
            let status = watchStates[ep.id]
            let explicitAirState = EpisodeTracking.airState(of: ep, today: today)
            let isUnaired = explicitAirState == .unaired && status != .done
            let inferredAired = explicitAirState == .aired || globalIdx < effectiveAiredCount

            let visualState: LuminousEpisodeVisualState
            if status == .done {
                visualState = ep.id == current?.id ? .currentWatched : .watched
            } else if isUnaired {
                visualState = .unaired
            } else if ep.id == next?.id {
                visualState = .nextUnwatched
            } else if inferredAired {
                visualState = .airedUnwatched
            } else {
                visualState = .unaired
            }

            let number = ChogumiTextFormatting.episodeBadgeText(ep.sort)
            let rawTitle = ep.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
            let fallbackTitle = isUnaired ? "尚未播出" : "第 \(number) 话"
            let commentText = ep.comment > 0 ? String(ep.comment) : nil

            return LuminousEpisodeTileModel(
                episode: ep,
                epCodeText: "EP \(number)",
                titleText: rawTitle.isEmpty ? fallbackTitle : rawTitle,
                commentCountText: commentText,
                visualState: visualState,
                isMarkable: !isUnaired
            )
        }

        if mains.isEmpty {
            self.progressSubtitle = ""
            self.trailingAllTitle = "全部章节"
        } else {
            self.progressSubtitle = "已看 \(String(watchedCount)) / \(String(mains.count)) 话"
            self.trailingAllTitle = "全部 \(String(mains.count)) 话"
        }
    }
}

/// 100 集分段导航胶囊标题（如 `"1–100"`、`"1001–1100"`，严禁千分位逗号）。
public func episodeRangeSegmentTitle(_ range: [EpisodeBo]) -> String {
    guard let first = range.first, let last = range.last else { return "" }
    let startText = ChogumiTextFormatting.episodeBadgeText(first.sort)
    let endText = ChogumiTextFormatting.episodeBadgeText(last.sort)
    return first.id == last.id ? startText : "\(startText)–\(endText)"
}

/// 跨多集标记的二次确认文案（当一次填充或回退超过 `EpisodeTracking.watchJumpConfirmOver` 集时展示）。
public func episodeJumpConfirmationCopy(tap: EpisodeTap, episode: EpisodeBo) -> (title: String, message: String) {
    let epNumber = ChogumiTextFormatting.episodeBadgeText(episode.sort)
    if tap.forward {
        return (
            title: "标记到第 \(epNumber) 话？",
            message: "将一次把前序共 \(String(tap.filledCount)) 话标记为看过。"
        )
    }
    if case .empty = tap.target {
        return (
            title: "清空正片进度？",
            message: "将撤回共 \(String(tap.clearedCount)) 话的已看记录。"
        )
    }
    let targetNumber = tap.targetSort.map(ChogumiTextFormatting.episodeBadgeText) ?? epNumber
    return (
        title: "回退到第 \(targetNumber) 话？",
        message: "将撤回后续共 \(String(tap.clearedCount)) 话的已看记录。"
    )
}

/// 从关联条目中提取按 `order` 升序排列的单行本列表（书籍 `.volumes` 轨道与二级页唯一真源）。
public func subjectVolumes(_ relations: [SubjectRelationBo]) -> [SubjectRelationBo] {
    relations
        .filter { relationKindOf(relationId: $0.relationId, relatedType: $0.type) == .offprint }
        .sorted { lhs, rhs in
            if lhs.order != rhs.order { return lhs.order < rhs.order }
            return lhs.id < rhs.id
        }
}

/// 音乐条目按碟分组的单张碟片曲目模型（`discNumber == 0` 表示单碟或未标注碟号）。
public struct SubjectTrackDisc: Identifiable, Sendable, Equatable, Hashable {
    public var id: Int { discNumber }
    public let discNumber: Int
    public let title: String
    public let tracks: [EpisodeBo]

    public init(discNumber: Int, tracks: [EpisodeBo]) {
        self.discNumber = discNumber
        self.title = discNumber > 0 ? "Disc \(String(discNumber))" : "曲目列表"
        self.tracks = tracks
    }
}

/// 将音乐条目的章节按 `disc` 升序分碟，碟内按 `sort` 升序排列。
public func trackDiscs(_ episodes: [EpisodeBo]) -> [SubjectTrackDisc] {
    let mains = EpisodeTracking.mainEpisodes(episodes)
    let source = mains.isEmpty ? episodes : mains
    guard !source.isEmpty else { return [] }

    let grouped = Dictionary(grouping: source, by: \.disc)
    return grouped.keys.sorted().compactMap { disc in
        guard let tracks = grouped[disc], !tracks.isEmpty else { return nil }
        return SubjectTrackDisc(discNumber: disc, tracks: tracks)
    }
}

// MARK: - 角色与制作人员分组推导

public extension RelatedCharacterBo {
    /// 角色展示名：中文名优先，否则回退原名。
    var displayName: String {
        displayNameOf(name: name, nameCn: nameCn)
    }
}

/// 制作人员按职位聚合行（核心职位优先，同职位内保持服务端人物顺序）。
public struct StaffPositionRow: Identifiable, Sendable, Equatable, Hashable {
    public var id: String { position }
    public let position: String
    public let persons: [RelatedPersonBo]

    public init(position: String, persons: [RelatedPersonBo]) {
        self.position = position
        self.persons = persons
    }
}

/// 按条目类型的 `keyPositions` 优先排布制作人员职位组，其余职位按首次出现顺序紧随其后。
public func staffPositionRows(persons: [RelatedPersonBo], type: SubjectType?) -> [StaffPositionRow] {
    var byPosition: [String: [RelatedPersonBo]] = [:]
    var seenPersonInPos: [String: Set<Int>] = [:]
    var appearanceOrder: [String] = []

    for person in persons {
        let pos = person.relation.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !pos.isEmpty else { continue }
        if byPosition[pos] == nil {
            byPosition[pos] = []
            seenPersonInPos[pos] = []
            appearanceOrder.append(pos)
        }
        if seenPersonInPos[pos]?.insert(person.id).inserted == true {
            byPosition[pos]?.append(person)
        }
    }

    let keyPositions = subjectTypeSpec(type).keyPositions
    let keySet = Set(keyPositions)
    let orderedKeys = keyPositions.filter { byPosition[$0] != nil }
        + appearanceOrder.filter { !keySet.contains($0) }

    return orderedKeys.compactMap { pos in
        guard let members = byPosition[pos], !members.isEmpty else { return nil }
        return StaffPositionRow(position: pos, persons: members)
    }
}

// MARK: - 关联作品与系列 3:4 竖版海报角标推导

/// 关联分组左上角关系角标文案：`.adaptation` 且对面有具体条目类型时展示类型中文名（如「书籍」「动画」），否则展示关系语义名（如「续集」「原声集」）。
public func relationBadgeText(for group: SubjectRelationGroup) -> String {
    if group.kind == .adaptation {
        return group.adaptationType.concreteOrNil?.displayName ?? group.kind.displayLabel
    }
    return group.kind.displayLabel
}

/// 关联作品 3:4 竖版海报卡片模型（封面评分在视图边界统一由 `ChogumiCoverScoreBadge` 强门控 `AppFeatures`）。
public struct SubjectRelationCardItem: Identifiable, Sendable, Equatable, Hashable {
    public var id: Int { relation.id }
    public let relation: SubjectRelationBo
    public let badgeText: String
    public let weight: SubjectRelationWeight

    public init(
        relation: SubjectRelationBo,
        badgeText: String,
        weight: SubjectRelationWeight
    ) {
        self.relation = relation
        self.badgeText = badgeText
        self.weight = weight
    }
}

/// 按重要性重排关联分组：严格遵循四大权重组（`主线 -> 衍生 -> 音乐与周边 -> 客串与其他`），
/// 并在 `主线` 内部将核心剧情与原作媒介（前传、续集、主线故事、系列、总集篇、全集以及书籍/动画/三次元改编）
/// 置于游戏/音乐等次级跨媒介改编之前，避免海量联动游戏挤出直接续集。
private func importanceOrderedRelationGroups(_ relations: [SubjectRelationBo]) -> [SubjectRelationGroup] {
    let groups = groupSubjectRelations(relations)
    return groups.enumerated().sorted { lhs, rhs in
        let leftRank = importanceSortRank(for: lhs.element, originalOffset: lhs.offset)
        let rightRank = importanceSortRank(for: rhs.element, originalOffset: rhs.offset)
        return leftRank < rightRank
    }.map(\.element)
}

private func importanceSortRank(
    for group: SubjectRelationGroup,
    originalOffset: Int
) -> (Int, Int, Int, Int) {
    let weightRank = group.kind.weight.rawValue
    let mainTier: Int
    if group.kind == .adaptation {
        switch group.adaptationType {
        case .book, .anime, .real:
            mainTier = 0
        default:
            mainTier = 1
        }
    } else {
        mainTier = 0
    }
    return (weightRank, mainTier, group.kind.rawValue, originalOffset)
}

/// 作品详情首屏「关联作品」横滑预览列表（按重要性权重顺序展平去重，上限 `limit` 部）。
public func overviewRelationCards(
    relations: [SubjectRelationBo],
    limit: Int = SubjectDetailMetrics.relationPreviewLimit
) -> [SubjectRelationCardItem] {
    guard limit > 0, !relations.isEmpty else { return [] }
    let groups = importanceOrderedRelationGroups(relations)
    var seen = Set<Int>()
    var cards: [SubjectRelationCardItem] = []

    for group in groups {
        let badge = relationBadgeText(for: group)
        for item in group.items where seen.insert(item.id).inserted {
            cards.append(
                SubjectRelationCardItem(
                    relation: item,
                    badgeText: badge,
                    weight: group.kind.weight
                )
            )
            if cards.count >= limit {
                return cards
            }
        }
    }
    return cards
}

/// 关联作品二级页按 `SubjectRelationWeight`（`主线 / 衍生 / 音乐与周边 / 客串与其他`）聚合的分组模型。
public struct SubjectRelationWeightSection: Identifiable, Sendable, Equatable, Hashable {
    public var id: SubjectRelationWeight { weight }
    public let weight: SubjectRelationWeight
    public let title: String
    public let items: [SubjectRelationCardItem]

    public init(weight: SubjectRelationWeight, items: [SubjectRelationCardItem]) {
        self.weight = weight
        self.title = weight.displayLabel
        self.items = items
    }
}

/// 构建关联作品二级页的四大权重分组（空组自动省略，同权重内与首屏横轨保持同一重要性排序并按条目去重）。
public func relationWeightSections(
    relations: [SubjectRelationBo]
) -> [SubjectRelationWeightSection] {
    let groups = importanceOrderedRelationGroups(relations)
    var byWeight: [SubjectRelationWeight: [SubjectRelationCardItem]] = [:]
    var seenInWeight: [SubjectRelationWeight: Set<Int>] = [:]

    for group in groups {
        let weight = group.kind.weight
        let badge = relationBadgeText(for: group)
        for item in group.items {
            if seenInWeight[weight, default: []].insert(item.id).inserted {
                byWeight[weight, default: []].append(
                    SubjectRelationCardItem(
                        relation: item,
                        badgeText: badge,
                        weight: weight
                    )
                )
            }
        }
    }

    return SubjectRelationWeight.allCases.compactMap { weight in
        guard let items = byWeight[weight], !items.isEmpty else { return nil }
        return SubjectRelationWeightSection(weight: weight, items: items)
    }
}

/// 系列作品横排中的单张 3:4 海报模型（含「本作」高亮态；封面角标评分由 `ChogumiCoverScoreBadge` 按 `AppFeatures` 门控）。
public struct SubjectSeriesCardItem: Identifiable, Sendable, Equatable, Hashable {
    public let id: Int
    public let subjectType: SubjectType
    public let title: String
    public let coverURL: String?
    public let badgeText: String
    public let score: Double
    public let isCurrentSubject: Bool

    public init(
        id: Int,
        subjectType: SubjectType,
        title: String,
        coverURL: String?,
        badgeText: String,
        score: Double,
        isCurrentSubject: Bool
    ) {
        self.id = id
        self.subjectType = subjectType
        self.title = title
        self.coverURL = coverURL
        self.badgeText = badgeText
        self.score = score
        self.isCurrentSubject = isCurrentSubject
    }
}

/// 将 `SubjectSeries` 与当前作品按时间脉络拼成完整系列横排（`before + [本作] + after`）。
public func seriesCardItems(
    current: SubjectBo,
    series: SubjectSeries
) -> [SubjectSeriesCardItem] {
    guard !series.isEmpty else { return [] }
    var items: [SubjectSeriesCardItem] = []
    items.reserveCapacity(series.before.count + 1 + series.after.count)

    for (index, item) in series.before.enumerated() {
        let badge = index == series.before.count - 1 ? "前传" : "前作"
        items.append(
            SubjectSeriesCardItem(
                id: item.id,
                subjectType: item.type,
                title: item.displayName,
                coverURL: item.images?.posterURL,
                badgeText: badge,
                score: item.score,
                isCurrentSubject: false
            )
        )
    }

    items.append(
        SubjectSeriesCardItem(
            id: current.id,
            subjectType: current.type,
            title: current.displayName,
            coverURL: current.coverURL,
            badgeText: "本作",
            score: current.ratingScore,
            isCurrentSubject: true
        )
    )

    for (index, item) in series.after.enumerated() {
        let badge = index == 0 ? "续集" : "续作"
        items.append(
            SubjectSeriesCardItem(
                id: item.id,
                subjectType: item.type,
                title: item.displayName,
                coverURL: item.images?.posterURL,
                badgeText: badge,
                score: item.score,
                isCurrentSubject: false
            )
        )
    }

    return items
}

// MARK: - 社区无框线滑轨摘要与「谁在看」策划头像

/// 「社区与解读」无框线滑轨摘要分栏：在作品详情内原地切换长评、讨论版与收录目录精选。
public enum SubjectCommunityDigestTab: String, CaseIterable, Identifiable, Sendable, Hashable {
    case reviews
    case topics
    case indexes

    public nonisolated var id: String { rawValue }

    public nonisolated var title: String {
        switch self {
        case .reviews: "长评"
        case .topics: "讨论版"
        case .indexes: "目录"
        }
    }

    public nonisolated func footerTitle(count: Int?) -> String {
        switch self {
        case .reviews:
            if let count, count > 0 {
                return "查看全部 \(String(count)) 篇长评"
            }
            return "查看全部长评"
        case .topics:
            if let count, count > 0 {
                return "进入讨论版（\(String(count)) 个话题）"
            }
            return "进入讨论版"
        case .indexes:
            if let count, count > 0 {
                return "浏览全部 \(String(count)) 个收录目录"
            }
            return "浏览收录目录"
        }
    }

    public nonisolated var emptyMessage: String {
        switch self {
        case .reviews: "暂无长评"
        case .topics: "暂无讨论话题"
        case .indexes: "暂未被目录收录"
        }
    }
}

/// 参与「谁在看」头部堆叠头像簇筛选的候选用户头像记录。
public struct WatchingAvatarCandidate: Sendable, Equatable, Hashable {
    public let id: String
    public let avatarURL: URL?
    public let isDefaultAvatar: Bool
    public let fallbackInitial: String
    public let seed: Int

    public init(
        id: String,
        avatarURL: URL?,
        isDefaultAvatar: Bool,
        fallbackInitial: String,
        seed: Int
    ) {
        self.id = id
        self.avatarURL = avatarURL
        self.isDefaultAvatar = isDefaultAvatar
        self.fallbackInitial = fallbackInitial
        self.seed = seed
    }
}

/// 「谁在看」单行元信息段构建：按条目动词输出「N 在看」「N 看过」「N 想看」（无中点、无千分位逗号）。
public struct WatchingRowPresentation: Sendable, Equatable, Hashable {
    public let metaParts: [String]
    public let totalCollectors: Int

    public init(subject: SubjectBo) {
        var parts: [String] = []
        let doingLabel = CollectionType.doing.displayLabel(for: subject.type)
        let doneLabel = CollectionType.done.displayLabel(for: subject.type)
        let wishLabel = CollectionType.wish.displayLabel(for: subject.type)

        if subject.collectionDoing > 0 {
            parts.append("\(String(subject.collectionDoing)) \(doingLabel)")
        }
        if subject.collectionCollect > 0 {
            parts.append("\(String(subject.collectionCollect)) \(doneLabel)")
        }
        if subject.collectionWish > 0 {
            parts.append("\(String(subject.collectionWish)) \(wishLabel)")
        }
        if parts.isEmpty, subject.collectionOnHold > 0 {
            parts.append("\(String(subject.collectionOnHold)) 搁置")
        }
        self.metaParts = parts
        self.totalCollectors = subject.collectionDoing
            + subject.collectionCollect
            + subject.collectionWish
            + subject.collectionOnHold
            + subject.collectionDropped
    }

    /// 紧凑区块标题栏尾部展示文案（优先在看/看过/想看/搁置，零千分位逗号、零中点分隔符）。
    public nonisolated var compactHeaderLabel: String {
        metaParts.first ?? "查看动态"
    }

    /// 精选堆叠头像列表：优先展示拥有自定义非默认头像的收藏者，
    /// 任何默认占位头像均置空 `url` 以回退为双色首字纹章，避免堆叠重复默认图标。
    public nonisolated static func selectCuratedAvatars(
        _ candidates: [WatchingAvatarCandidate],
        limit: Int = SubjectDetailMetrics.communityDigestAvatarLimit
    ) -> [StackedAvatarItem] {
        guard limit > 0, !candidates.isEmpty else { return [] }
        var seen = Set<String>()
        var customAvatars: [WatchingAvatarCandidate] = []
        var fallbackAvatars: [WatchingAvatarCandidate] = []

        for candidate in candidates where seen.insert(candidate.id).inserted {
            if candidate.avatarURL != nil && !candidate.isDefaultAvatar {
                customAvatars.append(candidate)
            } else {
                fallbackAvatars.append(candidate)
            }
        }

        let ordered = (customAvatars + fallbackAvatars).prefix(limit)
        return ordered.map { candidate in
            let safeURL = (candidate.avatarURL != nil && !candidate.isDefaultAvatar)
                ? candidate.avatarURL
                : nil
            return StackedAvatarItem(
                id: candidate.id,
                url: safeURL,
                fallbackInitial: candidate.fallbackInitial,
                seed: candidate.seed
            )
        }
    }
}

/// 统计透视页「阅片量分组」标题映射。
public func totalCollectGroupLabel(_ group: Int) -> String {
    switch group {
    case 1: "1–9 部"
    case 10: "10–49 部"
    case 50: "50–99 部"
    case 100: "100–199 部"
    case 200: "200–499 部"
    case 500: "500–999 部"
    case 1000: "1000 部"
    case 1001: "1000+ 部"
    default: "\(String(group))+ 部"
    }
}

/// 统计透视页「注册时长分组」标题映射。
public func regdateGroupLabel(_ group: Int) -> String {
    switch group {
    case 10: "10 天内"
    case 30: "1 个月"
    case 180: "半年"
    case 365: "1 年"
    case 730: "2 年"
    case 1095: "3 年"
    case 1825: "5 年+"
    default: "\(String(group)) 天"
    }
}

// MARK: - 收藏编辑标签状态机与建议投影

/// 收藏编辑弹窗的标签建议来源。
public enum CollectionTagSuggestionSource: String, CaseIterable, Identifiable, Sendable, Equatable, Hashable {
    case popular
    case personal

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .popular: "大家常用"
        case .personal: "我的常用"
        }
    }

    public var systemImage: String {
        switch self {
        case .popular: "flame"
        case .personal: "person"
        }
    }
}

/// 收藏编辑弹窗的单条标签建议项。
public struct CollectionTagSuggestion: Identifiable, Sendable, Equatable, Hashable {
    public var id: String { name }
    public let name: String
    public let count: Int

    public init(name: String, count: Int) {
        self.name = name
        self.count = max(0, count)
    }

    public var formattedCount: String? {
        count > 0 ? formatAbbreviatedCount(count) : nil
    }
}

/// 收藏编辑弹窗的纯值标签状态机（管理基线回填、空格/回车切词、NFKC 归一去重、限额校验与建议切换）。
public struct CollectionTagEditorState: Sendable, Equatable {
    public private(set) var baselineTags: [String] = []
    public private(set) var selectedTags: [String] = []
    public private(set) var inputText: String = ""
    public private(set) var problem: CollectionInput.TagProblem?
    public private(set) var hasUserEdited: Bool = false

    private var lastProgrammaticInputText: String?

    public init(baselineTags: [String] = []) {
        self.baselineTags = baselineTags
        self.selectedTags = baselineTags
    }

    public var isFull: Bool {
        selectedTags.count >= CollectionInput.maxTags
    }

    public var showsInputField: Bool {
        !isFull || !inputText.isEmpty
    }

    public var countText: String {
        "\(String(selectedTags.count)) / \(String(CollectionInput.maxTags))"
    }

    public var hasPendingInput: Bool {
        !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public var problemMessage: String? {
        switch problem {
        case .tooShort:
            "标签至少 \(String(CollectionInput.minTagLength)) 个字"
        case .full:
            "最多 \(String(CollectionInput.maxTags)) 个标签"
        case .duplicate, nil:
            nil
        }
    }

    public func containsTag(_ tag: String) -> Bool {
        let normalized = tag.precomposedStringWithCompatibilityMapping
        return selectedTags.contains {
            $0 == normalized || $0.precomposedStringWithCompatibilityMapping == normalized
        }
    }

    public mutating func applyBaseline(_ tags: [String]) {
        baselineTags = tags
        guard !hasUserEdited else { return }
        selectedTags = tags
    }

    public mutating func reconcileCommittedBaseline(_ tags: [String]) {
        baselineTags = tags
    }

    public mutating func updateInputText(_ typed: String) {
        if let expected = lastProgrammaticInputText, typed == expected {
            lastProgrammaticInputText = nil
            inputText = typed
            return
        }
        lastProgrammaticInputText = nil
        problem = nil

        if let cut = typed.lastIndex(where: Self.isLiveCommitDelimiter) {
            let prefix = String(typed[..<cut])
            let suffix = String(typed[typed.index(after: cut)...])
            let rejected = addTokens(from: prefix)
            let nextText: String
            if rejected.isEmpty {
                nextText = suffix
            } else if suffix.isEmpty {
                nextText = rejected
            } else {
                nextText = "\(rejected) \(suffix)"
            }
            inputText = nextText
            lastProgrammaticInputText = nextText
        } else {
            inputText = typed
        }
    }

    /// 仅在显式分隔符（半角/全角空格、制表符、换行）上触发实时切词，
    /// 避开 iOS 中文拼音输入法组词期间插入的 `U+2006`（SIX-PER-EM SPACE）。
    private static func isLiveCommitDelimiter(_ character: Character) -> Bool {
        let scalars = character.unicodeScalars
        guard !scalars.isEmpty else { return false }
        return scalars.allSatisfy { scalar in
            scalar == " " || scalar == "\u{3000}" || scalar == "\t" || scalar == "\n" || scalar == "\r"
        }
    }

    @discardableResult
    public mutating func commitInput() -> Bool {
        lastProgrammaticInputText = nil
        problem = nil
        let rejected = addTokens(from: inputText)
        inputText = rejected
        lastProgrammaticInputText = rejected
        return rejected.isEmpty
    }

    public mutating func toggleSuggestion(_ rawTag: String) {
        problem = nil
        let normalized = CollectionInput.normalizedSuggestionTag(rawTag)
            ?? rawTag.precomposedStringWithCompatibilityMapping
        if let existingIndex = selectedTags.firstIndex(where: {
            $0 == normalized || $0.precomposedStringWithCompatibilityMapping == normalized
        }) {
            selectedTags.remove(at: existingIndex)
            hasUserEdited = true
            return
        }
        _ = addTokens(from: rawTag)
    }

    public mutating func removeTag(_ tag: String) {
        guard let index = selectedTags.firstIndex(of: tag) else { return }
        selectedTags.remove(at: index)
        hasUserEdited = true
        if problem == .full, !isFull {
            problem = nil
        }
    }

    private mutating func addTokens(from raw: String) -> String {
        var next = selectedTags
        var rejected: [String] = []
        for token in CollectionInput.tags(in: raw) {
            switch CollectionInput.tagProblem(in: next, adding: token) {
            case nil:
                next.append(token)
            case .duplicate:
                break
            case let found?:
                problem = found
                rejected.append(token)
            }
        }
        if next != selectedTags {
            selectedTags = next
            hasUserEdited = true
        }
        return rejected.joined(separator: " ")
    }

    public static func popularSuggestions(
        for subject: SubjectBo?,
        limit: Int = 24
    ) -> [CollectionTagSuggestion] {
        guard let subject, limit > 0 else { return [] }
        var indexByName: [String: Int] = [:]
        var suggestions: [CollectionTagSuggestion] = []

        for tag in subject.tags {
            guard let normalized = CollectionInput.normalizedSuggestionTag(tag.name) else {
                continue
            }
            let safeCount = max(0, tag.count)
            if let existingIndex = indexByName[normalized] {
                if safeCount > suggestions[existingIndex].count {
                    suggestions[existingIndex] = CollectionTagSuggestion(name: normalized, count: safeCount)
                }
            } else {
                indexByName[normalized] = suggestions.count
                suggestions.append(CollectionTagSuggestion(name: normalized, count: safeCount))
            }
        }

        if suggestions.isEmpty {
            var seen = Set<String>()
            for rawMeta in subject.metaTags {
                guard let normalized = CollectionInput.normalizedSuggestionTag(rawMeta),
                      seen.insert(normalized).inserted else {
                    continue
                }
                suggestions.append(CollectionTagSuggestion(name: normalized, count: 0))
            }
        }

        return Array(suggestions.prefix(limit))
    }

    public static func personalSuggestions(
        from collections: [UserCollectionBo],
        limit: Int = 24
    ) -> [CollectionTagSuggestion] {
        guard limit > 0, !collections.isEmpty else { return [] }
        let normalizedCollections = collections.map { item -> UserCollectionBo in
            var seenInItem = Set<String>()
            let cleanedTags = item.tags.compactMap { raw -> String? in
                guard let normalized = CollectionInput.normalizedSuggestionTag(raw),
                      seenInItem.insert(normalized).inserted else {
                    return nil
                }
                return normalized
            }
            return UserCollectionBo(
                subjectId: item.subjectId,
                subjectType: item.subjectType,
                type: item.type,
                rate: item.rate,
                tags: cleanedTags,
                epStatus: item.epStatus,
                volStatus: item.volStatus,
                comment: item.comment,
                isPrivate: item.isPrivate,
                updatedAtMillis: item.updatedAtMillis,
                subject: item.subject,
                rawSubjectType: item.rawSubjectType,
                rawType: item.rawType
            )
        }
        return availableProgressTags(collections: normalizedCollections, latestWatchedAt: [:])
            .prefix(limit)
            .map { CollectionTagSuggestion(name: $0.key, count: $0.count) }
    }

    public static func resolvedSuggestionSource(
        preferred: CollectionTagSuggestionSource,
        popular: [CollectionTagSuggestion],
        personal: [CollectionTagSuggestion]
    ) -> CollectionTagSuggestionSource? {
        if popular.isEmpty && personal.isEmpty {
            return nil
        }
        switch preferred {
        case .popular:
            return popular.isEmpty ? .personal : .popular
        case .personal:
            return personal.isEmpty ? .popular : .personal
        }
    }

    /// 裁决收藏编辑弹窗是否以新到达的条目快照替换当前条目：
    /// - 绝不将已有完整详情降级为简要快照；
    /// - 简要快照互换时不得用空标签快照抹掉已有的公共/元标签建议。
    public static func shouldReplaceSubject(
        current: SubjectBo?,
        incoming: SubjectBo,
        preferIncoming: Bool
    ) -> Bool {
        guard let current else { return true }
        if current.hasFullDetail {
            return preferIncoming && incoming.hasFullDetail
        }
        if incoming.hasFullDetail {
            return true
        }
        let currentHasSuggestions = !popularSuggestions(for: current).isEmpty
        let incomingHasSuggestions = !popularSuggestions(for: incoming).isEmpty
        if currentHasSuggestions && !incomingHasSuggestions {
            return false
        }
        return preferIncoming || incomingHasSuggestions || !currentHasSuggestions
    }

    public static func buildSaveDiff(
        baseline: UserCollectionBo?,
        selectedType: CollectionType,
        score: Int,
        isBook: Bool,
        bookEpStatus: Int,
        bookVolStatus: Int,
        comment: String,
        isPrivate: Bool,
        tags: [String]
    ) -> CollectionModify {
        let trimmedComment = comment.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawModify: CollectionModify
        if baseline == nil {
            rawModify = CollectionModify(
                type: selectedType,
                rate: score > 0 ? score : nil,
                epStatus: isBook ? bookEpStatus : nil,
                volStatus: isBook ? bookVolStatus : nil,
                comment: trimmedComment.isEmpty ? nil : comment,
                isPrivate: isPrivate ? true : nil,
                tags: tags.isEmpty ? nil : tags
            )
        } else {
            rawModify = CollectionModify(
                type: selectedType,
                rate: score,
                epStatus: isBook ? bookEpStatus : nil,
                volStatus: isBook ? bookVolStatus : nil,
                comment: comment,
                isPrivate: isPrivate,
                tags: tags
            )
        }
        return rawModify.changedFrom(baseline)
    }
}

// MARK: - 作品列表跳转封面预热缓存（首帧零空白过渡）

/// 从列表、网格或横轨跳转作品详情时的轻量封面与标题提示，供 `SubjectDetailScreen` 与 `SubjectStatsScreen` 首帧在详情尚在途时
/// 立即呈现缓存海报、氛围底色与导航历史标题。
public struct SubjectCoverHint: Equatable, Hashable, Sendable {
    public let coverURL: String?
    public let displayName: String?

    public nonisolated init(coverURL: String?, displayName: String? = nil) {
        let normalizedURL = coverURL?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedName = displayName?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.coverURL = (normalizedURL?.isEmpty == false) ? normalizedURL : nil
        self.displayName = (normalizedName?.isEmpty == false) ? normalizedName : nil
    }
}

/// 线程安全有界 LRU 作品封面提示缓存，跨列表/网格与详情/统计页传递已知封面地址与显示名称。
public final class SubjectCoverHintCache: Sendable {
    public static let shared = SubjectCoverHintCache(capacity: 256)

    private struct State: Sendable {
        let capacity: Int
        var entries: [Int: SubjectCoverHint] = [:]
        var order: [Int] = []

        mutating func record(_ hint: SubjectCoverHint, for subjectId: Int) {
            guard capacity > 0 else { return }
            let existing = entries[subjectId]
            let merged = SubjectCoverHint(
                coverURL: hint.coverURL ?? existing?.coverURL,
                displayName: hint.displayName ?? existing?.displayName
            )
            guard merged.coverURL != nil || merged.displayName != nil else { return }
            entries[subjectId] = merged
            order.removeAll { $0 == subjectId }
            order.append(subjectId)
            while order.count > capacity {
                let oldest = order.removeFirst()
                entries.removeValue(forKey: oldest)
            }
        }

        mutating func hint(for subjectId: Int) -> SubjectCoverHint? {
            guard let hit = entries[subjectId] else { return nil }
            order.removeAll { $0 == subjectId }
            order.append(subjectId)
            return hit
        }

        mutating func clear() {
            entries.removeAll()
            order.removeAll()
        }
    }

    private let state: Mutex<State>

    public nonisolated init(capacity: Int = 256) {
        self.state = Mutex(State(capacity: max(0, capacity)))
    }

    public nonisolated func record(subjectId: Int, coverURL: String?, displayName: String? = nil) {
        guard subjectId > 0 else { return }
        let incoming = SubjectCoverHint(coverURL: coverURL, displayName: displayName)
        guard incoming.coverURL != nil || incoming.displayName != nil else { return }
        state.withLock { $0.record(incoming, for: subjectId) }
    }

    public nonisolated func hint(for subjectId: Int) -> SubjectCoverHint? {
        guard subjectId > 0 else { return nil }
        return state.withLock { $0.hint(for: subjectId) }
    }

    public nonisolated func clear() {
        state.withLock { $0.clear() }
    }
}

#if DEBUG
#Preview("Subject Bottom Thumb Dock") {
    let states: [(CollectionType, Int)] = [
        (.wish, 0),
        (.doing, 9),
        (.done, 10),
        (.onHold, 7),
        (.dropped, 4),
    ]
    let presentations = states.map { type, rate in
        SubjectThumbDockPresentation(
            subjectType: .anime,
            collectionLoad: .ready(
                UserCollectionBo(
                    subjectId: 400_602,
                    subjectType: .anime,
                    type: type,
                    rate: rate
                ),
                fromCache: false
            )
        )
    }

    ScrollView(.vertical) {
        VStack(spacing: ChogumiSpacing.lg) {
            VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                Text(verbatim: "Light")
                    .font(ChogumiTypography.meta)
                    .foregroundStyle(ChogumiColors.inkSecondary)
                    .padding(.horizontal, ChogumiSpacing.md)

                ForEach(presentations, id: \.self) { presentation in
                    SubjectBottomThumbDockView(
                        presentation: presentation,
                        onTapCollection: {}
                    )
                }
            }
            .padding(.vertical, ChogumiSpacing.md)
            .background(ChogumiColors.canvas)
            .environment(\.colorScheme, .light)

            VStack(alignment: .leading, spacing: ChogumiSpacing.xxs) {
                Text(verbatim: "Dark")
                    .font(ChogumiTypography.meta)
                    .foregroundStyle(ChogumiColors.inkSecondary)
                    .padding(.horizontal, ChogumiSpacing.md)

                ForEach(presentations, id: \.self) { presentation in
                    SubjectBottomThumbDockView(
                        presentation: presentation,
                        onTapCollection: {}
                    )
                }
            }
            .padding(.vertical, ChogumiSpacing.md)
            .background(ChogumiColors.canvas)
            .environment(\.colorScheme, .dark)
        }
    }
}
#endif
