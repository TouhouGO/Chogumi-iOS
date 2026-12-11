import ChogumiModel
import Foundation
import SwiftUI

// MARK: - 动态流共享几何尺度（4pt 网格）

/// 动态列表、合并作品行、批量条带与动态详情半屏共用的几何度量常量。
public enum TimelineLayoutMetrics {
    public nonisolated static let horizontalMargin: CGFloat = ChogumiReadingMetrics.horizontalMargin
    public nonisolated static let groupVerticalPadding: CGFloat = ChogumiReadingMetrics.timelineGroupVerticalPadding
    public nonisolated static let firstEntryTopGap: CGFloat = ChogumiReadingMetrics.timelineFirstEntryTopGap
    public nonisolated static let authorAvatarSize: CGFloat = ChogumiReadingMetrics.floorMainAvatarSize
    public nonisolated static let contentLeadingInset: CGFloat = horizontalMargin + authorAvatarSize + ChogumiSpacing.sm
    public nonisolated static let threadSpineWidth: CGFloat = 1.5
    public nonisolated static let threadSpineTopGap: CGFloat = 6
    public nonisolated static let subjectPosterSize = CGSize(width: 40, height: 54)
    public nonisolated static let subjectPosterCornerRadius: CGFloat = 7
    public nonisolated static let stripPosterSize = CGSize(width: 48, height: 64)
    public nonisolated static let leadingBlockSize: CGFloat = 38
    public nonisolated static let leadingBlockRadius: CGFloat = 9
    public nonisolated static let embedCardRadius: CGFloat = ChogumiRadius.md
    public nonisolated static let quoteBarWidth: CGFloat = 2
    public nonisolated static let stackedAvatarSize: CGFloat = 26
    public nonisolated static let inlineSmileySize: CGFloat = 14
    public nonisolated static let verbHorizontalPadding: CGFloat = 7
    public nonisolated static let verbVerticalPadding: CGFloat = 2
    public nonisolated static let verbCornerRadius: CGFloat = 6
    public nonisolated static let maxCardReactions: Int = 3
    public nonisolated static let composeNoticeInset: CGFloat = 76
    public nonisolated static let skeletonGroupCount: Int = 5
    public nonisolated static let skeletonRowsPerGroup: Int = 2
}

// MARK: - 动态范围（好友 / 全站）与 10 类动态筛选（对齐网页端与成熟安卓端状态机）

/// 圈子「动态」频道的范围切换：已登录默认「好友动态」，游客自动落入「全站动态」（点「好友动态」时触发登录门控）。
public enum TimelineFeedScope: String, CaseIterable, Hashable, Sendable {
    case friends
    case all

    public nonisolated var displayLabel: String {
        switch self {
        case .friends: "好友动态"
        case .all: "全站动态"
        }
    }

    public nonisolated var queryMode: TimelineMode {
        switch self {
        case .friends: .friends
        case .all: .all
        }
    }

    /// 游客无好友动态流，统一解析为 `.all`；已登录遵循用户当前所选范围。
    public nonisolated static func resolvedScope(
        selected: TimelineFeedScope,
        isAuthenticated: Bool
    ) -> TimelineFeedScope {
        isAuthenticated ? selected : .all
    }

    /// 左上筛选图标是否高亮：筛选了非「全部」分类，或已登录切换至「全站动态」时高亮提示当前非默认视图。
    public nonisolated static func shouldHighlightFilterIcon(
        effectiveScope: TimelineFeedScope,
        filter: TimelineFilter,
        isAuthenticated: Bool
    ) -> Bool {
        filter != .all || (isAuthenticated && effectiveScope != .friends)
    }

    /// 全站动态下已登录用户看到关注对象的动态时展示「好友」徽标；好友动态与游客态不重复标注。
    public nonisolated static func showsFriendBadge(
        for authorUid: Int,
        effectiveScope: TimelineFeedScope,
        isAuthenticated: Bool,
        friendIds: Set<Int>
    ) -> Bool {
        isAuthenticated
            && effectiveScope == .all
            && authorUid > 0
            && friendIds.contains(authorUid)
    }
}

/// 动态页 10 类客户端筛选（剔除服务端恒为空的「天窗」）。
public enum TimelineFilter: String, CaseIterable, Hashable, Sendable {
    case all
    case status
    case collect
    case progress
    case blog
    case mono
    case friend
    case group
    case wiki
    case index

    public nonisolated var displayLabel: String {
        switch self {
        case .all: "全部"
        case .status: "吐槽"
        case .collect: "收藏"
        case .progress: "进度"
        case .blog: "日志"
        case .mono: "人物"
        case .friend: "好友"
        case .group: "小组"
        case .wiki: "维基"
        case .index: "目录"
        }
    }

    /// 过滤空心与不可见动态；`.all` 放行全部可见动态，其余按类别精确匹配。
    public nonisolated func accepts(_ item: TimelineItemBo) -> Bool {
        let presentation = TimelineItemPresentation.resolve(item)
        return presentation.visible && (self == .all || presentation.filter == self)
    }
}

// MARK: - 动态版式、语义色档与唯一分类映射

/// 单条动态的 7 种视觉版式。
public enum TimelineShape: Equatable, Hashable, Sendable {
    /// 单部作品（44×59 封面 + 标题 + 动词标签 + 集数/评分 + 可选短评内井）。
    case subject
    /// 一次收藏多部作品（动词 + 计数 + 横滑迷你海报带）。
    case strip
    /// 纯文字吐槽（支持行内表情与 `[mask]` 剧透遮罩）。
    case text
    /// 轻量单行（改签名 / 改昵称 / 注册 / 加入乐园）。
    case line
    /// 标题卡（44×44 图标/小组块 + 动词 + 标题 + 摘要/统计，覆盖日志 / 目录 / 小组）。
    case titleCard
    /// 角色 / 人物（44pt 正圆肖像 + 动词 + 名字）。
    case mono
    /// 添加好友（动词 + 可点击好友名 + 重叠圆形头像簇）。
    case avatars
}

/// 动态动词标签语义色档（复用五态收藏语义色系，严禁堆砌高亮胶囊汤）。
public enum TimelineVerbTone: Equatable, Hashable, Sendable {
    case doing
    case done
    case wish
    case muted

    public var foregroundColor: Color {
        switch self {
        case .doing: ChogumiColors.collectionDoing
        case .done: ChogumiColors.collectionDone
        case .wish: ChogumiColors.collectionWish
        case .muted: ChogumiColors.inkSecondary
        }
    }

    public var backgroundColor: Color {
        switch self {
        case .doing: ChogumiColors.accentSoft
        case .done: ChogumiColors.positiveSoft
        case .wish: ChogumiColors.warningSoft
        case .muted: ChogumiColors.surface
        }
    }
}

/// 全仓唯一的 `TimelineCategory` + `type` -> 视觉呈现解析结果。
public struct TimelineItemPresentation: Equatable, Hashable, Sendable {
    public let filter: TimelineFilter?
    public let shape: TimelineShape
    public let verbLabel: String
    public let tone: TimelineVerbTone
    public let symbolName: String?
    public let batchUnitLabel: String?
    public let visible: Bool

    public nonisolated init(
        filter: TimelineFilter?,
        shape: TimelineShape,
        verbLabel: String,
        tone: TimelineVerbTone = .doing,
        symbolName: String? = nil,
        batchUnitLabel: String? = nil,
        visible: Bool = true
    ) {
        self.filter = filter
        self.shape = shape
        self.verbLabel = verbLabel
        self.tone = tone
        self.symbolName = symbolName
        self.batchUnitLabel = batchUnitLabel
        self.visible = visible
    }

    /// 一次收藏多部作品时的计数文案（如 `"4 部动画"`、`"2 本书"`）。
    public nonisolated func batchCountText(count: Int) -> String? {
        guard shape == .strip, count > 0, let batchUnitLabel else { return nil }
        return "\(String(count)) \(batchUnitLabel)"
    }

    /// 按服务端 `(cat, type, batch, subjectType)` 唯一推导呈现规格。
    public nonisolated static func resolve(
        cat: Int,
        type: Int,
        batch: Bool = false,
        subjectType: SubjectType? = nil
    ) -> TimelineItemPresentation {
        switch timelineCategoryOf(cat) {
        case .progress:
            let verb: String
            let tone: TimelineVerbTone
            switch type {
            case 0:
                verb = subjectTypeSpec(subjectType).verb == .read ? "读到" : "看到"
                tone = .doing
            case 1:
                verb = "想看"
                tone = .wish
            case 3:
                verb = "抛弃"
                tone = .muted
            default:
                verb = "看过"
                tone = .done
            }
            return TimelineItemPresentation(
                filter: .progress,
                shape: .subject,
                verbLabel: verb,
                tone: tone
            )

        case .collect:
            let tone: TimelineVerbTone = switch type {
            case 1...4: .wish
            case 5...8: .done
            case 13, 14: .muted
            default: .doing
            }
            return TimelineItemPresentation(
                filter: .collect,
                shape: batch ? .strip : .subject,
                verbLabel: collectVerbLabel(for: type),
                tone: tone,
                batchUnitLabel: batch ? collectBatchUnitLabel(for: type) : nil
            )

        case .status:
            if type == 1 {
                return TimelineItemPresentation(
                    filter: .status,
                    shape: .text,
                    verbLabel: "吐槽"
                )
            }
            return TimelineItemPresentation(
                filter: .status,
                shape: .line,
                verbLabel: type == 2 ? "修改了昵称" : "更新了签名",
                tone: .muted,
                symbolName: "pencil"
            )

        case .blog:
            return TimelineItemPresentation(
                filter: .blog,
                shape: .titleCard,
                verbLabel: "发表了新日志",
                tone: .doing,
                symbolName: "doc.text"
            )

        case .index:
            return TimelineItemPresentation(
                filter: .index,
                shape: .titleCard,
                verbLabel: "创建了新目录",
                tone: .doing,
                symbolName: "folder"
            )

        case .mono:
            return TimelineItemPresentation(
                filter: .mono,
                shape: .mono,
                verbLabel: type == 0 ? "创建了人物" : "收藏了人物"
            )

        case .daily:
            switch type {
            case 2:
                return TimelineItemPresentation(
                    filter: .friend,
                    shape: .avatars,
                    verbLabel: "加了好友"
                )
            case 3, 4:
                return TimelineItemPresentation(
                    filter: .group,
                    shape: .titleCard,
                    verbLabel: type == 3 ? "加入了小组" : "创建了小组",
                    tone: .doing,
                    symbolName: "person.2"
                )
            default:
                let verb: String = switch type {
                case 1: "注册成为了会员"
                case 5: "加入了乐园"
                default: "进行了神秘的行动"
                }
                return TimelineItemPresentation(
                    filter: nil,
                    shape: .line,
                    verbLabel: verb,
                    tone: .muted,
                    symbolName: "person.badge.plus"
                )
            }

        case .wiki:
            return TimelineItemPresentation(
                filter: .wiki,
                shape: .subject,
                verbLabel: "添加了新条目",
                tone: .muted
            )

        case .skylight:
            return TimelineItemPresentation(
                filter: nil,
                shape: .line,
                verbLabel: "",
                tone: .muted,
                visible: false
            )

        case nil:
            return TimelineItemPresentation(
                filter: nil,
                shape: .line,
                verbLabel: "动态",
                tone: .muted,
                symbolName: "info.circle"
            )
        }
    }

    /// 完整条目解析：过滤 0 进度批量记录与缺目标的空心记录（如已删/私密日志）。
    public nonisolated static func resolve(_ item: TimelineItemBo) -> TimelineItemPresentation {
        let subjectType = item.targets.first(where: { $0.subject != nil })?.subject?.type
        let base = resolve(
            cat: item.cat,
            type: item.type,
            batch: item.batch && item.targets.count > 1,
            subjectType: subjectType
        )
        let hasEmptyProgress = timelineCategoryOf(item.cat) == .progress
            && item.targets.contains { target in
                target.segments.contains { segment in
                    if case .progressBatch = segment {
                        return segment.hasNoProgress
                    }
                    return false
                }
            }
        let isHollow = item.targets.isEmpty && base.shape != .text && base.shape != .line
        guard hasEmptyProgress || isHollow else { return base }
        return TimelineItemPresentation(
            filter: base.filter,
            shape: base.shape,
            verbLabel: base.verbLabel,
            tone: base.tone,
            symbolName: base.symbolName,
            batchUnitLabel: base.batchUnitLabel,
            visible: false
        )
    }

    private nonisolated static func collectVerbLabel(for type: Int) -> String {
        switch type {
        case 1: "想读"
        case 2: "想看"
        case 3: "想听"
        case 4: "想玩"
        case 5: "读过"
        case 6: "看过"
        case 7: "听过"
        case 8: "玩过"
        case 9: "在读"
        case 10: "在看"
        case 11: "在听"
        case 12: "在玩"
        case 13: "搁置"
        case 14: "抛弃"
        default: "收藏"
        }
    }

    private nonisolated static func collectBatchUnitLabel(for type: Int) -> String {
        let mod = ((type - 1) % 4 + 4) % 4
        switch mod {
        case 0: return "本书"
        case 1: return "部动画"
        case 2: return "张音乐"
        default: return "部游戏"
        }
    }
}

// MARK: - 连续单集收视合并与连续同作者分组（O(n) 纯函数）

/// 连续单集收视合并后的单行展示组（`items.count > 1` 时承载起止集数区间）。
public struct TimelineDisplayGroup: Identifiable, Equatable, Hashable, Sendable {
    public var id: Int64 { anchor.id }
    public let anchor: TimelineItemBo
    public let items: [TimelineItemBo]
    public let episodeStart: Double?
    public let episodeEnd: Double?

    public nonisolated var isMerged: Bool {
        items.count > 1
    }

    public nonisolated init(
        anchor: TimelineItemBo,
        items: [TimelineItemBo],
        episodeStart: Double? = nil,
        episodeEnd: Double? = nil
    ) {
        self.anchor = anchor
        self.items = items
        self.episodeStart = episodeStart
        self.episodeEnd = episodeEnd
    }
}

/// 同一作者连续发布的动态分组（在界面上收口于同一张连续圆角卡片内）。
public struct TimelineUserGroup: Identifiable, Equatable, Hashable, Sendable {
    public var id: Int64 { items.first?.anchor.id ?? Int64(uid) }
    public let user: UserBo?
    public let uid: Int
    public let latestTimeMillis: Int64
    public let items: [TimelineDisplayGroup]

    public nonisolated init(
        user: UserBo?,
        uid: Int,
        latestTimeMillis: Int64,
        items: [TimelineDisplayGroup]
    ) {
        self.user = user
        self.uid = uid
        self.latestTimeMillis = latestTimeMillis
        self.items = items
    }
}

/// 连续单集收视合并（`O(n)`）：同 `uid`、同 `subjectId`、同为 `.progress` 单集记录且相邻降序差值为 `1.0` 时合并。
public func mergeConsecutiveTimelineItems(_ items: [TimelineItemBo]) -> [TimelineDisplayGroup] {
    struct RunKey: Equatable {
        let uid: Int
        let subjectId: Int
    }

    var result: [TimelineDisplayGroup] = []
    result.reserveCapacity(items.count)
    var run: [TimelineItemBo] = []
    var runKey: RunKey?
    var lastSort = 0.0
    var minSort = 0.0
    var maxSort = 0.0

    func closeRun() {
        guard let anchor = run.first else { return }
        let merged = run.count > 1
        result.append(
            TimelineDisplayGroup(
                anchor: anchor,
                items: run,
                episodeStart: merged ? minSort : nil,
                episodeEnd: merged ? maxSort : nil
            )
        )
        run.removeAll(keepingCapacity: true)
        runKey = nil
    }

    for item in items {
        guard let episodeInfo = singleEpisodeInfo(of: item) else {
            closeRun()
            result.append(TimelineDisplayGroup(anchor: item, items: [item]))
            continue
        }
        let key = RunKey(uid: item.uid, subjectId: episodeInfo.subjectId)
        let continues = !run.isEmpty && runKey == key && (lastSort - episodeInfo.sort == 1.0)
        if !continues {
            closeRun()
            runKey = key
            minSort = episodeInfo.sort
            maxSort = episodeInfo.sort
        }
        run.append(item)
        minSort = min(minSort, episodeInfo.sort)
        maxSort = max(maxSort, episodeInfo.sort)
        lastSort = episodeInfo.sort
    }
    closeRun()
    return result
}

/// 按连续同作者分组（`O(n)`），作者切换立即开启新卡片。
public func groupConsecutiveTimelineByUser(_ groups: [TimelineDisplayGroup]) -> [TimelineUserGroup] {
    guard !groups.isEmpty else { return [] }
    var result: [TimelineUserGroup] = []
    result.reserveCapacity(groups.count)
    for group in groups {
        if let last = result.last, last.uid == group.anchor.uid {
            result[result.count - 1] = TimelineUserGroup(
                user: last.user ?? group.anchor.user,
                uid: last.uid,
                latestTimeMillis: last.latestTimeMillis,
                items: last.items + [group]
            )
        } else {
            result.append(
                TimelineUserGroup(
                    user: group.anchor.user,
                    uid: group.anchor.uid,
                    latestTimeMillis: group.anchor.createdAtMillis,
                    items: [group]
                )
            )
        }
    }
    return result
}

private func singleEpisodeInfo(of item: TimelineItemBo) -> (subjectId: Int, sort: Double)? {
    guard timelineCategoryOf(item.cat) == .progress,
          let target = item.targets.first(where: { $0.subject != nil }),
          let subjectId = target.subject?.id else {
        return nil
    }
    for segment in target.segments {
        if case .episodeProgress(let sort, _) = segment {
            return (subjectId, sort)
        }
    }
    return nil
}

// MARK: - 400 条筛选扫描预算（对齐安卓 TimelineScan）

public enum TimelineScanBudget {
    /// 连续未命中 400 条（约 20 页）暂停自动翻页，等待用户点「继续往前找」。
    public nonisolated static let defaultBudget = 400

    public nonisolated static func isPaused(
        items: [TimelineItemBo],
        filter: TimelineFilter,
        resumeAfterId: Int64?,
        budget: Int = defaultBudget
    ) -> Bool {
        guard filter != .all, budget > 0 else { return false }
        let lastHitIndex = items.lastIndex { filter.accepts($0) } ?? -1
        let resumedIndex = resumeAfterId.flatMap { targetId in
            items.firstIndex { $0.id == targetId }
        } ?? -1
        let anchorIndex = max(lastHitIndex, resumedIndex)
        return items.count - (anchorIndex + 1) >= budget
    }

    public nonisolated static func pausedMessage(scannedCount: Int, filter: TimelineFilter) -> String {
        "已向前查找 \(String(max(0, scannedCount))) 条动态，当前「\(filter.displayLabel)」分类结果较少"
    }

    /// 扫描循环单轮拉页前门控：显式重试首轮允许在 `hasLoadMoreError == true` 时穿透调用仓库（由 `Pager.loadMore` 清错重试），
    /// 自动续扫与后续循环则严格遇错即停。
    public nonisolated static func shouldInvokeLoadMore(
        hasNextOffset: Bool,
        hasLoadMoreError: Bool,
        retryFailedPage: Bool
    ) -> Bool {
        guard hasNextOffset else { return false }
        return !hasLoadMoreError || retryFailedPage
    }
}

// MARK: - 动态描述片段、集数区间与回复拼装格式化

public enum TimelineActionFormatting {
    /// 单集或连续合并集数标签（无千分位逗号、汉字与数字间留半角空格）。
    public nonisolated static func episodeRangeText(start: Double?, end: Double) -> String {
        let endLabel = ChogumiTextFormatting.episodeBadgeText(end)
        if let start, start != end {
            let startLabel = ChogumiTextFormatting.episodeBadgeText(start)
            return "第 \(startLabel)–\(endLabel) 话"
        }
        return "第 \(endLabel) 话"
    }

    /// 批量进度描述（优先呈现增量 `epsUpdate`/`volsUpdate`，缺省时才回退总话数/总卷数并过滤 `"??"` 与 `"0"`）。
    public nonisolated static func progressBatchText(
        epsTotal: String,
        epsUpdate: Int?,
        volsTotal: String,
        volsUpdate: Int?
    ) -> String {
        var updates: [String] = []
        if let epsUpdate, epsUpdate > 0 {
            updates.append("\(String(epsUpdate)) 话")
        }
        if let volsUpdate, volsUpdate > 0 {
            updates.append("\(String(volsUpdate)) 卷")
        }
        if !updates.isEmpty {
            return updates.joined(separator: "、")
        }

        var totals: [String] = []
        let cleanEps = epsTotal.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanEps.isEmpty, cleanEps != "??", cleanEps != "0" {
            totals.append("共 \(cleanEps) 话")
        }
        let cleanVols = volsTotal.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanVols.isEmpty, cleanVols != "??", cleanVols != "0" {
            totals.append("共 \(cleanVols) 卷")
        }
        return totals.joined(separator: "、")
    }

    /// 将 `TimelineSegmentBo` 格式化为可读文本。
    public nonisolated static func segmentText(_ segment: TimelineSegmentBo) -> String {
        switch segment {
        case .groupMembers(let count):
            return "\(String(max(0, count))) 成员"
        case .indexTotal(let count):
            return "共 \(String(max(0, count))) 项"
        case .episodeProgress(let sort, let name):
            let number = ChogumiTextFormatting.episodeBadgeText(sort)
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "第 \(number) 话" : "第 \(number) 话 \(trimmed)"
        case .progressBatch(let epsTotal, let epsUpdate, let volsTotal, let volsUpdate):
            return progressBatchText(
                epsTotal: epsTotal,
                epsUpdate: epsUpdate,
                volsTotal: volsTotal,
                volsUpdate: volsUpdate
            )
        }
    }

    /// 标题卡（日志 / 目录 / 小组）副行文案：有结构化统计优先用统计，否则用脱敏后的日志摘要。
    public nonisolated static func titleCardSubline(for target: TimelineTargetBo?) -> String {
        guard let target else { return "" }
        if let firstSegment = target.segments.first {
            return segmentText(firstSegment)
        }
        return excerptOf(target.description)
    }

    /// 动态短评文案：优先取 `target.description`，缺省回退 `item.text`。
    public nonisolated static func subjectQuoteText(for item: TimelineItemBo, target: TimelineTargetBo?) -> String {
        let targetDesc = target?.description.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !targetDesc.isEmpty {
            return targetDesc
        }
        return item.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 动态回复内容拼装：平铺回复指定楼层时在开头自然提及 `@作者名`（未重复时）。
    public nonisolated static func composeTimelineReplyContent(
        trimmedText: String,
        target: ReaderReplyTarget?
    ) -> String {
        guard let target else { return trimmedText }
        let author = target.authorName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !author.isEmpty else { return trimmedText }
        let prefix = "@\(author) "
        if trimmedText.hasPrefix(prefix) {
            return trimmedText
        }
        return prefix + trimmedText
    }
}

// MARK: - 动态详情完整内容与全量目标投影

/// 单条动态详情半屏的纯展示投影：统一提取完整 BBCode 正文（不截断）与全部关联目标。
public struct TimelineDetailContentPresentation: Equatable, Sendable {
    public let shape: TimelineShape
    public let verbLabel: String
    public let batchCountText: String?
    public let bodyBBCode: String
    public let targets: [TimelineTargetBo]

    public nonisolated init(
        shape: TimelineShape,
        verbLabel: String,
        batchCountText: String?,
        bodyBBCode: String,
        targets: [TimelineTargetBo]
    ) {
        self.shape = shape
        self.verbLabel = verbLabel
        self.batchCountText = batchCountText
        self.bodyBBCode = bodyBBCode
        self.targets = targets
    }

    /// 详情页副标题：批量收藏展示 `"看过 4 部动画"`，其余展示动作动词。
    public nonisolated var headerVerbText: String {
        if let batchCountText, !batchCountText.isEmpty, !verbLabel.isEmpty {
            return "\(verbLabel) \(batchCountText)"
        }
        return verbLabel
    }

    /// 纯文字类动态（吐槽 / 签名 / 昵称）正文在前；作品 / 批量 / 好友 / 标题卡 / 人物目标卡在前、完整评语在后。
    public nonisolated var showsBodyBeforeTargets: Bool {
        shape == .text || shape == .line
    }

    public nonisolated static func resolve(_ item: TimelineItemBo) -> TimelineDetailContentPresentation {
        let presentation = TimelineItemPresentation.resolve(item)
        let trimmedText = item.text.trimmingCharacters(in: .whitespacesAndNewlines)

        let bodyBBCode: String
        let targets: [TimelineTargetBo]

        switch presentation.shape {
        case .subject:
            let primaryTarget = item.targets.first(where: { $0.subject != nil }) ?? item.targets.first
            bodyBBCode = TimelineActionFormatting.subjectQuoteText(for: item, target: primaryTarget)
            targets = primaryTarget.map { [$0] } ?? []

        case .strip:
            bodyBBCode = trimmedText
            targets = item.targets

        case .text:
            bodyBBCode = trimmedText
            targets = item.targets.filter { !$0.url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

        case .titleCard:
            if !trimmedText.isEmpty {
                bodyBBCode = trimmedText
            } else {
                bodyBBCode = item.targets.first?.description.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            }
            targets = item.targets

        case .mono, .avatars:
            bodyBBCode = trimmedText
            targets = item.targets

        case .line:
            if !trimmedText.isEmpty {
                bodyBBCode = trimmedText
            } else {
                bodyBBCode = item.targets.first?.title.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            }
            targets = item.targets.filter { !$0.url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        }

        return TimelineDetailContentPresentation(
            shape: presentation.shape,
            verbLabel: presentation.verbLabel,
            batchCountText: presentation.batchCountText(count: item.targets.count),
            bodyBBCode: bodyBBCode,
            targets: targets
        )
    }

    /// 详情页关联目标跳转卡的副行文案：
    /// - 作品 / 批量 / 标题卡仅展示结构化进度或统计（短评 / 日志摘要已在完整 `bodyBBCode` 渲染，绝不重复截断）；
    /// - 人物 / 好友展示脱敏简介或签名。
    public nonisolated static func targetSubtitle(
        for target: TimelineTargetBo,
        shape: TimelineShape
    ) -> String {
        switch shape {
        case .subject, .strip, .titleCard:
            var parts: [String] = []
            for segment in target.segments {
                switch segment {
                case .groupMembers(let count) where count > 0:
                    parts.append(CommunityPresentation.membersCountText(count))
                case .indexTotal(let count) where count > 0:
                    parts.append("共 \(String(count)) 项")
                case .episodeProgress, .progressBatch:
                    let text = TimelineActionFormatting.segmentText(segment)
                    if !text.isEmpty {
                        parts.append(text)
                    }
                default:
                    break
                }
            }
            return MetaText.joined(parts)

        case .mono, .avatars:
            return excerptOf(target.description)

        case .text, .line:
            return ""
        }
    }

    /// 详情页单个关联目标附带的完整 BBCode 评语：
    /// 仅在 `.strip` 批量收藏（`item.text` 恒为空、每部作品各自持有 `collection.comment`）时返回，
    /// 其余形态正文已收口至 `bodyBBCode` 或 `targetSubtitle`，避免重复渲染。
    public nonisolated static func targetCommentBBCode(
        for target: TimelineTargetBo,
        shape: TimelineShape
    ) -> String {
        guard shape == .strip else { return "" }
        return target.description.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - 动态详情半屏纯状态

/// 单条动态详情半屏的状态容器（对齐安卓 `TimelineDetailState`）。
public struct TimelineDetailState: Equatable, Sendable {
    public let id: Int64?
    public let opCreatorId: Int?
    public let floorsLoad: Load<[CommentThreadBo]>
    public let sort: TopicSort
    public let opOnly: Bool
    public let blocked: BlockedUsers?
    /// 在途乐观贴贴请求：`hasPendingReaction == true` 时防重入，`pendingReactionValue == nil` 表示取消贴贴。
    public let hasPendingReaction: Bool
    public let pendingReactionValue: Int?

    public nonisolated init(
        id: Int64? = nil,
        opCreatorId: Int? = nil,
        floorsLoad: Load<[CommentThreadBo]> = .pending,
        sort: TopicSort = .floor,
        opOnly: Bool = false,
        blocked: BlockedUsers? = nil,
        hasPendingReaction: Bool = false,
        pendingReactionValue: Int? = nil
    ) {
        self.id = id
        self.opCreatorId = opCreatorId
        self.floorsLoad = floorsLoad
        self.sort = sort
        self.opOnly = opOnly
        self.blocked = blocked
        self.hasPendingReaction = hasPendingReaction
        self.pendingReactionValue = pendingReactionValue
    }

    public nonisolated var surface: CommentSurface? {
        id.map { .timeline(timelineId: $0) }
    }

    public nonisolated var reading: FloorReading {
        FloorReading(
            threads: floorsLoad.valueOrNil ?? [],
            opCreatorId: opCreatorId,
            firstIsPost: false,
            sort: sort,
            opOnly: opOnly,
            blocked: blocked
        )
    }

    public nonisolated func opened(item: TimelineItemBo) -> TimelineDetailState {
        TimelineDetailState(
            id: item.id,
            opCreatorId: item.uid > 0 ? item.uid : nil,
            floorsLoad: .pending,
            sort: .floor,
            opOnly: false,
            blocked: blocked,
            hasPendingReaction: false,
            pendingReactionValue: nil
        )
    }

    public nonisolated func closed() -> TimelineDetailState {
        TimelineDetailState(blocked: blocked)
    }

    public nonisolated func withBlocked(_ next: BlockedUsers?) -> TimelineDetailState {
        TimelineDetailState(
            id: id,
            opCreatorId: opCreatorId,
            floorsLoad: floorsLoad,
            sort: sort,
            opOnly: opOnly,
            blocked: next,
            hasPendingReaction: hasPendingReaction,
            pendingReactionValue: pendingReactionValue
        )
    }

    public nonisolated func withFloorsLoad(_ next: Load<[CommentThreadBo]>) -> TimelineDetailState {
        TimelineDetailState(
            id: id,
            opCreatorId: opCreatorId,
            floorsLoad: floorsLoad.advance(to: next),
            sort: sort,
            opOnly: opOnly,
            blocked: blocked,
            hasPendingReaction: hasPendingReaction,
            pendingReactionValue: pendingReactionValue
        )
    }

    public nonisolated func withSort(_ nextSort: TopicSort) -> TimelineDetailState {
        TimelineDetailState(
            id: id,
            opCreatorId: opCreatorId,
            floorsLoad: floorsLoad,
            sort: nextSort,
            opOnly: opOnly,
            blocked: blocked,
            hasPendingReaction: hasPendingReaction,
            pendingReactionValue: pendingReactionValue
        )
    }

    public nonisolated func togglingOpOnly() -> TimelineDetailState {
        TimelineDetailState(
            id: id,
            opCreatorId: opCreatorId,
            floorsLoad: floorsLoad,
            sort: sort,
            opOnly: !opOnly,
            blocked: blocked,
            hasPendingReaction: hasPendingReaction,
            pendingReactionValue: pendingReactionValue
        )
    }

    public nonisolated func reacting(value: Int?) -> TimelineDetailState {
        TimelineDetailState(
            id: id,
            opCreatorId: opCreatorId,
            floorsLoad: floorsLoad,
            sort: sort,
            opOnly: opOnly,
            blocked: blocked,
            hasPendingReaction: true,
            pendingReactionValue: value
        )
    }

    public nonisolated func reactionSettled() -> TimelineDetailState {
        TimelineDetailState(
            id: id,
            opCreatorId: opCreatorId,
            floorsLoad: floorsLoad,
            sort: sort,
            opOnly: opOnly,
            blocked: blocked,
            hasPendingReaction: false,
            pendingReactionValue: nil
        )
    }

    /// 幂等派生动态当前应展示的贴贴列表（在途先套用 `withMyReaction`，落盘后再算结果一致）。
    public nonisolated func shownReactions(for item: TimelineItemBo) -> [CommentReactionBo] {
        guard hasPendingReaction else {
            return item.reactions
        }
        return item.reactions.withMyReaction(pendingReactionValue)
    }
}
