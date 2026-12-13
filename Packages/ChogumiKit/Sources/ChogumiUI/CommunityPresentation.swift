import ChogumiModel
import Foundation
import SwiftUI

// MARK: - 圈子与小组共享几何尺度（4pt 网格）

/// 「圈子」主标签、小组详情、全部小组与我的帖子共用的几何与布局常量。
public enum CommunityLayoutMetrics {
    public nonisolated static let dockIconSize: CGFloat = 56
    public nonisolated static let dockIconRadius: CGFloat = 15
    public nonisolated static let dockTileWidth: CGFloat = 68
    public nonisolated static let dockPinOrbSize: CGFloat = 20
    public nonisolated static let dockPinOrbOffset: CGFloat = 4
    public nonisolated static let dockSkeletonCount: Int = 5

    public nonisolated static let horizontalMargin: CGFloat = ChogumiReadingMetrics.horizontalMargin
    public nonisolated static let topicRowVerticalPadding: CGFloat = ChogumiReadingMetrics.communityRowVerticalPadding
    public nonisolated static let topicRowInnerSpacing: CGFloat = ChogumiReadingMetrics.communityRowInnerSpacing
    public nonisolated static let topicAvatarSize: CGFloat = 40
    public nonisolated static let topicEpisodePosterSize = CGSize(width: 40, height: 53)
    public nonisolated static let topicDividerLeadingInset: CGFloat = horizontalMargin + topicAvatarSize + ChogumiSpacing.sm
    public nonisolated static let topicOpposingMetaMinGap: CGFloat = ChogumiSpacing.sm
    public nonisolated static let topicHotReplyThreshold: Int = 100
    public nonisolated static let topicSkeletonCount: Int = 8

    public nonisolated static let featheredDividerLeadingStop: CGFloat = 0.12
    public nonisolated static let featheredDividerTrailingStop: CGFloat = 0.86
    public nonisolated static let featheredDividerMinHeight: CGFloat = 0.75

    public nonisolated static let allGroupsIconSize: CGFloat = 46
    public nonisolated static let allGroupsIconRadius: CGFloat = ChogumiRadius.md
    public nonisolated static let allGroupsDividerLeadingInset: CGFloat = horizontalMargin + allGroupsIconSize + ChogumiSpacing.sm
    public nonisolated static let allGroupsSkeletonCount: Int = 10

    public nonisolated static let groupHeroIconSize: CGFloat = 64
    public nonisolated static let groupHeroIconRadius: CGFloat = 17
    public nonisolated static let groupHeroCollapseThreshold: CGFloat = 74
    public nonisolated static let groupAmbientWashHeight: CGFloat = 220
    public nonisolated static let groupIntroCollapsedLines: Int = 3
    public nonisolated static let groupComposeOrbSide: CGFloat = ChogumiControlMetrics.searchCloseCircleSide
    public nonisolated static let groupComposeNoticeInset: CGFloat = 76
    public nonisolated static let topicComposerTargetIconSize: CGFloat = 28
    public nonisolated static let groupPickerRowIconSize: CGFloat = 36
    public nonisolated static let groupPickerSearchThreshold: Int = 6

    public nonisolated static let underlineIndicatorHeight: CGFloat = 2.5
    public nonisolated static let underlineTabSpacing: CGFloat = 18
    public nonisolated static let underlineTabVerticalPadding: CGFloat = 9
    public nonisolated static let iconPixelScale: CGFloat = 3
}

// MARK: - 圈子三频道与我的帖子三分页

/// 「圈子」主标签顶栏三槽循环滚轮频道（默认落在中间 `.groups`，首帧一眼看见全部三个入口）。
public enum CircleChannel: String, CaseIterable, Hashable, Sendable {
    case timeline
    case groups
    case rakuen

    public nonisolated var displayLabel: String {
        switch self {
        case .timeline: "动态"
        case .groups: "小组"
        case .rakuen: "超展开"
        }
    }
}

/// 「我的帖子」二级页三个无框线分页。
public enum MyTopicsTab: String, CaseIterable, Hashable, Sendable {
    case created
    case replied
    case drafts

    public nonisolated var displayLabel: String {
        switch self {
        case .created: "我发起的"
        case .replied: "我回复的"
        case .drafts: "草稿"
        }
    }

    public nonisolated var groupTopicScope: GroupTopicScope? {
        switch self {
        case .created: .created
        case .replied: .replied
        case .drafts: nil
        }
    }

    public nonisolated var emptyTitle: String {
        switch self {
        case .created: "还没有发起过话题"
        case .replied: "还没有回复过话题"
        case .drafts: "暂无未发送草稿"
        }
    }

    public nonisolated var emptyMessage: String {
        switch self {
        case .created: "去感兴趣的小组发起第一篇讨论吧。"
        case .replied: "参与小组话题讨论后，回复记录会显示在这里。"
        case .drafts: "在话题页未发送的回复会自动暂存在本机。"
        }
    }
}

/// 社区帖子行的 4 种展示形态（对齐安卓 `TopicListKind`）。
public enum CommunityTopicListKind: Equatable, Hashable, Sendable {
    /// 常规发帖（小组流、超展开全部/小组/条目、我的回复）：作者正圆头像 + 来源 + 作者。
    case posts
    /// 单个小组详情页内：作者正圆头像 + 作者（隐藏冗余组名）。
    case inGroup
    /// 超展开「章节」：3:4 作品小封面 + 所属作品名（无作者）。
    case episodes
    /// 超展开「角色 / 人物」：正圆人物肖像（在对应单类下隐藏冗余「角色/人物」标签）。
    case monos
}

/// 社区帖子行经过纯函数派生后的展示投影（严格零中点分隔符、分钟级相对时间）。
public struct CommunityTopicRowProjection: Equatable, Hashable, Sendable {
    public let title: String
    public let sourceLabel: String?
    public let authorLabel: String?
    public let subtitleParts: [String]
    public let dateText: String
    public let replyCount: Int

    public nonisolated init(
        title: String,
        sourceLabel: String?,
        authorLabel: String?,
        subtitleParts: [String],
        dateText: String,
        replyCount: Int
    ) {
        self.title = title
        self.sourceLabel = sourceLabel
        self.authorLabel = authorLabel
        self.subtitleParts = subtitleParts
        self.dateText = dateText
        self.replyCount = replyCount
    }
}

// MARK: - 社区纯展示与策略函数（单一真源）

public enum CommunityPresentation {
    /// 超展开非分页上限（对应 `CommunityRepository.rakuenMaxTopics`）。
    public nonisolated static let rakuenMaxTopicsCount = 200

    /// 按超展开分类映射帖子行形态。
    public nonisolated static func topicListKind(for filter: RakuenFilter) -> CommunityTopicListKind {
        switch filter {
        case .all, .group, .subject: .posts
        case .episode: .episodes
        case .character, .person: .monos
        }
    }

    /// 超展开列表末尾诚实页脚文案（除 `.group` 可翻页外，其余分类服务端封顶 200 条）。
    public nonisolated static func rakuenEndText(for filter: RakuenFilter) -> String {
        switch filter {
        case .group:
            "已经到底了"
        case .all, .subject, .episode, .character, .person:
            "仅列出最近 \(String(rakuenMaxTopicsCount)) 条超展开讨论"
        }
    }

    /// 成员数 / 讨论数紧凑格式化（万以上保留 1 位小数，汉字与数字间留半角空格，无千分位逗号）。
    public nonisolated static func formatCompactCount(_ count: Int) -> String {
        let safe = max(0, count)
        if safe >= 10_000 {
            let tenThousands = Double(safe) / 10_000.0
            return String(format: "%.1f 万", tenThousands)
        }
        return String(safe)
    }

    /// 全部小组行成员数文案（严格对齐 `GroupSummaryBo` 真实字段）。
    public nonisolated static func membersCountText(_ count: Int) -> String {
        "\(formatCompactCount(count)) 成员"
    }

    /// 小组详情页头部单行 `MetaText` 片段（成员数、建组年份、讨论数，零中点）。
    public nonisolated static func groupHeaderMetaParts(
        group: GroupBo,
        timeZone: TimeZone = BangumiSite.displayTimeZone
    ) -> [String] {
        var parts: [String] = []
        if group.summary.members > 0 {
            parts.append(membersCountText(group.summary.members))
        }
        if group.createdAtMillis > 0 {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            let year = calendar.component(
                .year,
                from: Date(timeIntervalSince1970: TimeInterval(group.createdAtMillis) / 1000.0)
            )
            parts.append("\(String(year)) 年创建")
        }
        if group.topics > 0 {
            parts.append("\(formatCompactCount(group.topics)) 讨论")
        }
        return parts
    }

    /// 派生任意社区帖子行的展示元数据（零中点、过滤各场景冗余标签）。
    public nonisolated static func projectTopicRow(
        _ topic: CommunityTopicBo,
        kind: CommunityTopicListKind,
        rakuenFilter: RakuenFilter? = nil,
        hideAuthor: Bool = false,
        nowMillis: Int64,
        timeZone: TimeZone = BangumiSite.displayTimeZone
    ) -> CommunityTopicRowProjection {
        let resolvedTitle: String = {
            if let episode = topic.episode {
                let badge = ChogumiTextFormatting.episodeBadgeText(episode.sort)
                let epTitle = episode.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
                if !badge.isEmpty, !epTitle.isEmpty {
                    return "ep.\(badge) \(epTitle)"
                }
                if !epTitle.isEmpty {
                    return epTitle
                }
            }
            return topic.title.trimmingCharacters(in: .whitespacesAndNewlines)
        }()

        let sourceLabel: String? = switch kind {
        case .inGroup:
            nil
        case .posts, .episodes:
            sourceDisplayName(for: topic.source)
        case .monos:
            if rakuenFilter == .character || rakuenFilter == .person {
                nil
            } else {
                sourceDisplayName(for: topic.source)
            }
        }

        let authorLabel: String? = {
            guard !hideAuthor, kind == .posts || kind == .inGroup, let author = topic.author else {
                return nil
            }
            let name = userDisplayNameOf(
                username: author.username,
                nickname: author.nickname,
                uid: author.id
            ).trimmingCharacters(in: .whitespacesAndNewlines)
            return name.isEmpty ? nil : name
        }()

        var subtitleParts: [String] = []
        if let sourceLabel, !sourceLabel.isEmpty {
            subtitleParts.append(sourceLabel)
        }
        if let authorLabel, !authorLabel.isEmpty {
            subtitleParts.append(authorLabel)
        }

        let dateText = ChogumiTextFormatting.relativeTimeText(
            millis: topic.updatedAtMillis,
            nowMillis: nowMillis,
            timeZone: timeZone
        )

        return CommunityTopicRowProjection(
            title: resolvedTitle,
            sourceLabel: sourceLabel,
            authorLabel: authorLabel,
            subtitleParts: subtitleParts,
            dateText: dateText,
            replyCount: max(0, topic.replies)
        )
    }

    /// 话题回复草稿目标描述（如 `"回复 #7 霜月"` 或 `"回复楼主"`）。
    public nonisolated static func draftTargetLabel(for draft: TopicReplyDraft) -> String {
        let floor = draft.floor?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let author = draft.quoteAuthor?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !floor.isEmpty, !author.isEmpty {
            return "回复 \(floor) \(author)"
        }
        if !floor.isEmpty {
            return "回复 \(floor)"
        }
        if !author.isEmpty {
            return "回复 \(author)"
        }
        return "回复楼主"
    }

    /// 判断小组加入/退出失败是否应提供「在浏览器中打开」兜底入口。
    public nonisolated static func shouldOfferGroupWebFallback(for failure: Failure) -> Bool {
        switch failure {
        case .rejected(.webLoginRequired), .rejected(.groupMembershipUnavailable):
            true
        default:
            false
        }
    }

    /// 小组详情顶栏折叠标题显隐判定。
    public nonisolated static func shouldShowCollapsedGroupTitle(scrollOffsetY: CGFloat) -> Bool {
        scrollOffsetY.isFinite && scrollOffsetY > CommunityLayoutMetrics.groupHeroCollapseThreshold
    }

    private nonisolated static func sourceDisplayName(for source: CommunityTopicSource?) -> String? {
        guard let source else { return nil }
        switch source {
        case .group(let group):
            let title = group.title.trimmingCharacters(in: .whitespacesAndNewlines)
            return title.isEmpty ? group.name : title
        case .subject(let subject):
            let title = subject.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
            return title.isEmpty ? nil : title
        case .mono(let type, _):
            return type == .character ? "角色" : "人物"
        }
    }
}

// MARK: - 小组发帖目标选择器纯策略（嵌套弹窗门控、切换裁决与搜索过滤）

/// 在小组发帖面板内点选目标小组后的状态迁移决策。
public enum GroupTopicTargetSelectionAction: Equatable, Sendable {
    /// 锁定小组、提交在途或目标无效时忽略。
    case ignored
    /// 点选了当前已选小组：收起选择器并原样保留当前标题、正文与草稿状态。
    case keepCurrent
    /// 切换至其他小组：先将 `from` 小组草稿落盘，再切换并恢复 `to` 小组的独立草稿。
    case switchGroup(from: String, to: GroupSummaryBo)
}

/// 圈子发帖面板内置目标小组选择器的纯逻辑真源（供 `GroupTopicComposerModel` 与单元测试共用）。
public enum GroupTopicTargetPickerPolicy {
    /// 是否允许在发帖面板内弹出目标小组选择器（仅未锁组、未提交、未在验证且存在可选小组时开放）。
    public nonisolated static func canOpenPicker(
        isGroupLocked: Bool,
        isSubmitting: Bool,
        isTurnstilePresented: Bool,
        availableGroups: [GroupSummaryBo]
    ) -> Bool {
        !isGroupLocked && !isSubmitting && !isTurnstilePresented && !availableGroups.isEmpty
    }

    /// 判定点选某个候选小组时的切换策略：同组保留当前草稿，异组执行草稿隔离切换。
    public nonisolated static func resolveSelection(
        candidate: GroupSummaryBo,
        currentGroupName: String,
        isGroupLocked: Bool,
        isSubmitting: Bool
    ) -> GroupTopicTargetSelectionAction {
        guard !isGroupLocked,
              !isSubmitting,
              !candidate.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .ignored
        }
        if candidate.name == currentGroupName {
            return .keepCurrent
        }
        return .switchGroup(from: currentGroupName, to: candidate)
    }

    /// 按关键词过滤已加入小组清单（不区分大小写，匹配标题与小组标识并保留原有置顶顺序）。
    public nonisolated static func filterGroups(
        _ groups: [GroupSummaryBo],
        query: String
    ) -> [GroupSummaryBo] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return groups }
        return groups.filter { group in
            group.title.localizedStandardContains(needle)
                || group.name.localizedStandardContains(needle)
        }
    }
}

// MARK: - Cloudflare Turnstile 验证消息纯解析器（对齐安卓 TurnstileDialog）

/// Cloudflare Turnstile 可见人机验证页的常量与消息解析协议：
/// - 仅接受主 frame 来自 `next.bgm.tv` 源的消息，拒绝 iframe 伪造或空令牌；
/// - 由用户在可见系统表单中亲自完成验证，严禁静默绕过。
public enum TurnstileChallengeMessage: Equatable, Hashable, Sendable {
    case verified(token: String)
    case failed

    public nonisolated static let siteKey = "0x4AAAAAAABkMYinukE8nzYS"
    public nonisolated static let originHost = "next.bgm.tv"
    public nonisolated static let originURL = "https://next.bgm.tv"
    public nonisolated static let pageURL = "https://next.bgm.tv/turnstile"
    public nonisolated static let scriptURL = "https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit&onload=onTurnstileLoad"
    public nonisolated static let bridgeName = "ChogumiTurnstile"
    public nonisolated static let verifiedPrefix = "verified:"
    public nonisolated static let failedPayload = "failed"
    public nonisolated static let widgetWidth: CGFloat = 300
    public nonisolated static let widgetHeight: CGFloat = 65
    /// 为 300×65pt 验证组件四周预留对称呼吸边距（左右各 2pt、上下各 4pt），避免圆角与外框描边在 WebView 边界处被裁切。
    public nonisolated static let widgetFrameWidth: CGFloat = widgetWidth + ChogumiSpacing.xxs
    public nonisolated static let widgetFrameHeight: CGFloat = widgetHeight + ChogumiSpacing.xs

    public nonisolated static func parse(
        data: String?,
        isMainFrame: Bool,
        originHost: String? = TurnstileChallengeMessage.originHost
    ) -> TurnstileChallengeMessage? {
        guard isMainFrame,
              let host = originHost?.lowercased(),
              host == Self.originHost,
              let data else {
            return nil
        }
        if data == failedPayload {
            return .failed
        }
        if data.hasPrefix(verifiedPrefix) {
            let token = String(data.dropFirst(verifiedPrefix.count))
            guard !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return nil
            }
            return .verified(token: token)
        }
        return nil
    }

    public nonisolated static func htmlDocument(isDark: Bool) -> String {
        let theme = isDark ? "dark" : "light"
        return """
        <!doctype html>
        <html>
        <head>
        <meta name="viewport" content="width=device-width, initial-scale=1.0, user-scalable=no">
        <style>html, body { margin: 0; padding: 0; background: transparent; display: flex; align-items: center; justify-content: center; width: 100%; height: 100%; overflow: hidden; } #widget { min-width: \(Int(widgetWidth))px; min-height: \(Int(widgetHeight))px; } #widget, #widget > div { display: flex; align-items: center; justify-content: center; line-height: 0; font-size: 0; } #widget iframe { display: block; }</style>
        <script>
        function sendToHost(payload) {
          if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.\(bridgeName)) {
            window.webkit.messageHandlers.\(bridgeName).postMessage(payload);
          }
        }
        function onTurnstileLoad() {
          if (!window.turnstile) { sendToHost('\(failedPayload)'); return; }
          turnstile.render('#widget', {
            sitekey: '\(siteKey)',
            theme: '\(theme)',
            retry: 'never',
            callback: function (token) { sendToHost('\(verifiedPrefix)' + token); },
            'error-callback': function () { sendToHost('\(failedPayload)'); return true; },
            'expired-callback': function () { turnstile.reset('#widget'); }
          });
        }
        </script>
        <script src="\(scriptURL)" async defer onerror="sendToHost('\(failedPayload)')"></script>
        </head>
        <body><div id="widget"></div></body>
        </html>
        """
    }
}

// MARK: - 共享连续圆角小组图标原语（圈子横轨 / 小组详情 / 全部小组 / 动态标题卡共用）

/// 全应用唯一连续圆角小组图标组件：
/// - 经 `@Environment(\.chogumiMediaURLResolver)` + `CachedAsyncImage` 加载并裁入连续圆角容器；
/// - 图标完成解码后复用与作品详情页完全一致的 `CoverAmbientPalette` 算法与 `CoverAmbientPaletteCache.shared` 异步采样并预热缓存，保障点进小组详情首帧零白闪；
/// - 缺图或加载占位使用 `ChogumiPortraitCrestPalette` 确定性双色纹章首字回退（零硬编码 RGB）；
/// - 可选在右上角叠加语义图钉徽标 `pin.fill`（严禁使用星标以免与「想看/评分」冲突）。
public struct ChogumiGroupIconView: View {
    private struct PendingPaletteImage {
        let token: UUID
        let url: URL?
        let canonicalKey: String?
        let cgImage: CGImage
    }

    private struct PaletteTaskKey: Hashable {
        let targetURL: URL?
        let requestToken: UUID?
    }

    public let rawURL: String?
    public let title: String
    public let seedKey: String
    public let size: CGFloat
    public let cornerRadius: CGFloat
    public let isPinned: Bool
    public let onPaletteResolved: ((CoverAmbientPalette) -> Void)?

    @Environment(\.chogumiMediaURLResolver) private var urlResolver
    @Environment(\.colorScheme) private var colorScheme
    @State private var pendingPaletteImage: PendingPaletteImage?

    public init(
        rawURL: String?,
        title: String,
        seedKey: String,
        size: CGFloat,
        cornerRadius: CGFloat,
        isPinned: Bool = false,
        onPaletteResolved: ((CoverAmbientPalette) -> Void)? = nil
    ) {
        self.rawURL = rawURL
        self.title = title
        self.seedKey = seedKey
        self.size = max(1, size)
        self.cornerRadius = max(4, cornerRadius)
        self.isPinned = isPinned
        self.onPaletteResolved = onPaletteResolved
    }

    /// 规范化小组图标调色板缓存键：复用 `MediaURLResolving.canonicalCoverKey` 与 URL 回退，确保圈子横轨、全部小组与小组详情命中同一条目。
    public nonisolated static func canonicalPaletteKey(
        rawURL: String?,
        resolver: any MediaURLResolving
    ) -> String? {
        let trimmed = rawURL?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty else { return nil }
        if let canonical = resolver.canonicalCoverKey(for: trimmed), !canonical.isEmpty {
            return canonical
        }
        return (resolver.coverURL(raw: trimmed, quality: .default) ?? URL(string: trimmed))?.absoluteString
    }

    /// 进小组详情首帧零闪跳同步解析：先查 `CoverAmbientPaletteCache.shared`，未命中则对内存中已解码的小组图标位图同步采样。
    public nonisolated static func resolveImmediatePalette(
        rawURL: String?,
        resolver: any MediaURLResolving,
        cache: CoverAmbientPaletteCache = .shared,
        imageCache: DecodedImageMemoryCache = .shared
    ) -> CoverAmbientPalette? {
        let trimmed = rawURL?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty else { return nil }
        let canonical = canonicalPaletteKey(rawURL: trimmed, resolver: resolver)
        var candidates: [URL] = []
        let sizes = [
            max(64, Int(ceil(CommunityLayoutMetrics.groupHeroIconSize * CommunityLayoutMetrics.iconPixelScale))),
            max(64, Int(ceil(CommunityLayoutMetrics.dockIconSize * CommunityLayoutMetrics.iconPixelScale))),
            max(64, Int(ceil(CommunityLayoutMetrics.allGroupsIconSize * CommunityLayoutMetrics.iconPixelScale))),
        ]
        for px in sizes {
            if let url = resolver.coverURL(raw: trimmed, quality: .default, widthPx: px),
               !candidates.contains(url) {
                candidates.append(url)
            }
        }
        if let fallbackURL = resolver.coverURL(raw: trimmed, quality: .default) ?? URL(string: trimmed),
           !candidates.contains(fallbackURL) {
            candidates.append(fallbackURL)
        }
        return cache.resolveImmediate(
            canonicalKey: canonical,
            candidateURLs: candidates,
            imageCache: imageCache
        )
    }

    /// 当小组无图标时的温和同色系兜底调色板（遵循与 `CoverAmbientPalette.extract` 一致的明暗色阶规范）。
    public nonisolated static func fallbackAmbientPalette(seedKey: String) -> CoverAmbientPalette {
        let pair = ChogumiPortraitCrestPalette.tonePair(seed: stableSeed(for: seedKey))
        let primary = pair.primary
        let (hue, sat, _) = AmbientRGB.toHSB(r: primary.r, g: primary.g, b: primary.b)
        let darkCrestS = min(max(sat * 0.56, 0.22), 0.44)
        let darkSeamS = min(max(sat * 0.48, 0.20), 0.38)
        let darkAfterglowS = min(max(sat * 0.36, 0.16), 0.30)
        let lightCrestS = min(max(sat * 0.32, 0.12), 0.24)
        let lightSeamS = min(max(sat * 0.24, 0.10), 0.18)
        let lightAfterglowS = min(max(sat * 0.14, 0.05), 0.11)
        return CoverAmbientPalette(
            darkCrest: .fromHSB(h: hue, s: darkCrestS, b: 0.26),
            darkSeam: .fromHSB(h: hue, s: darkSeamS, b: 0.14),
            darkAfterglow: .fromHSB(h: hue, s: darkAfterglowS, b: 0.07),
            lightCrest: .fromHSB(h: hue, s: lightCrestS, b: 0.91),
            lightSeam: .fromHSB(h: hue, s: lightSeamS, b: 0.94),
            lightAfterglow: .fromHSB(h: hue, s: lightAfterglowS, b: 0.96)
        )
    }

    public var body: some View {
        let shape = ChogumiCornerShape(radius: cornerRadius)
        let maxPx = max(64, Int(ceil(size * CommunityLayoutMetrics.iconPixelScale)))
        let trimmed = rawURL?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let resolvedURL = trimmed.isEmpty
            ? nil
            : (urlResolver.coverURL(raw: trimmed, quality: .default, widthPx: maxPx) ?? URL(string: trimmed))
        let canonicalKey = Self.canonicalPaletteKey(rawURL: trimmed, resolver: urlResolver)

        ZStack(alignment: .topTrailing) {
            Group {
                if let resolvedURL {
                    CachedAsyncImage(
                        url: resolvedURL,
                        maxPixelSize: maxPx,
                        onImageResolved: { decoded in
                            schedulePaletteExtraction(
                                from: decoded,
                                for: resolvedURL,
                                canonicalKey: canonicalKey
                            )
                        }
                    ) { image in
                        image
                            .resizable()
                            .scaledToFill()
                    } placeholder: {
                        fallbackTile
                    }
                } else {
                    fallbackTile
                }
            }
            .frame(width: size, height: size)
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(
                    ChogumiColors.strokeSubtle,
                    lineWidth: ChogumiControlMetrics.strokeHairlineWidth
                )
            }
            .task(id: PaletteTaskKey(targetURL: resolvedURL, requestToken: pendingPaletteImage?.token)) {
                guard let pending = pendingPaletteImage,
                      pending.url == resolvedURL else {
                    return
                }
                let palette = await CoverAmbientPalette.extractAsync(
                    from: pending.cgImage,
                    cacheKey: pending.canonicalKey
                )
                guard !Task.isCancelled else { return }
                pendingPaletteImage = nil
                onPaletteResolved?(palette)
            }

            if isPinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: max(9, round(CommunityLayoutMetrics.dockPinOrbSize * 0.48)), weight: .semibold, design: .default))
                    .rotationEffect(.degrees(38))
                    .foregroundStyle(ChogumiColors.onAccent)
                    .frame(
                        width: CommunityLayoutMetrics.dockPinOrbSize,
                        height: CommunityLayoutMetrics.dockPinOrbSize
                    )
                    .background(ChogumiColors.accent, in: .circle)
                    .overlay {
                        Circle().strokeBorder(ChogumiColors.canvas, lineWidth: 2)
                    }
                    .offset(
                        x: CommunityLayoutMetrics.dockPinOrbOffset,
                        y: -CommunityLayoutMetrics.dockPinOrbOffset
                    )
                    .accessibilityLabel(Text(verbatim: "已置顶"))
            }
        }
    }

    private var fallbackTile: some View {
        let pair = ChogumiPortraitCrestPalette.tonePair(seed: Self.stableSeed(for: seedKey))
        let isDark = colorScheme == .dark
        let glyph = CharacterPortraitCrest.monogram(for: title)
        let glyphSize = max(13, round(size * 0.38))

        return ZStack {
            LinearGradient(
                colors: [
                    pair.primary.color.opacity(isDark ? 0.88 : 0.84),
                    pair.secondary.color.opacity(isDark ? 0.68 : 0.74),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            if glyph.isEmpty {
                Image(systemName: "person.2.fill")
                    .font(.system(size: glyphSize * 0.82, weight: .semibold, design: .default))
                    .foregroundStyle(Color.white.opacity(0.92))
            } else {
                Text(verbatim: glyph)
                    .font(.system(size: glyphSize, weight: .semibold, design: .default))
                    .foregroundStyle(Color.white.opacity(0.95))
            }
        }
    }

    private func schedulePaletteExtraction(
        from decoded: DecodedImage,
        for targetURL: URL?,
        canonicalKey: String?
    ) {
        guard let cgImage = decoded.primaryCGImage else { return }
        if let canonicalKey, !canonicalKey.isEmpty,
           let hit = CoverAmbientPaletteCache.shared.palette(forKey: canonicalKey) {
            pendingPaletteImage = nil
            onPaletteResolved?(hit)
            return
        }
        guard onPaletteResolved != nil || (canonicalKey != nil && !(canonicalKey?.isEmpty ?? true)) else {
            return
        }
        pendingPaletteImage = PendingPaletteImage(
            token: UUID(),
            url: targetURL,
            canonicalKey: canonicalKey,
            cgImage: cgImage
        )
    }

    private nonisolated static func stableSeed(for key: String) -> Int {
        var hash: UInt64 = 1_469_598_103_934_665_603
        for byte in key.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }
        return Int(truncatingIfNeeded: hash)
    }
}

// MARK: - 共享无框线底部强调线分类条（动态 / 超展开 / 我的帖子共用）

/// 零胶囊汤的无框线横向分类条：
/// - 底部细发丝分割线 + 单枚平滑滑动强调色底线（遵循 `accessibilityReduceMotion` 退回淡变零位移）；
/// - 支持右侧可选尾随控件插槽（如动态页内联十类筛选 `Menu`）。
public struct ChogumiUnderlineTabStrip<Item: Hashable & Sendable, Trailing: View>: View {
    public let items: [Item]
    public let selection: Item
    public let isEnabled: (Item) -> Bool
    public let label: (Item) -> String
    public let onSelect: @MainActor (Item) -> Void
    private let trailing: Trailing

    @Namespace private var indicatorNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        items: [Item],
        selection: Item,
        isEnabled: @escaping (Item) -> Bool = { _ in true },
        label: @escaping (Item) -> String,
        onSelect: @escaping @MainActor (Item) -> Void,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.items = items
        self.selection = selection
        self.isEnabled = isEnabled
        self.label = label
        self.onSelect = onSelect
        self.trailing = trailing()
    }

    public var body: some View {
        HStack(alignment: .center, spacing: ChogumiSpacing.sm) {
            tabScrollRow

            trailing
        }
        .padding(.horizontal, ChogumiSpacing.md)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(ChogumiColors.strokeSubtle)
                .frame(height: ChogumiControlMetrics.strokeHairlineWidth)
                .padding(.horizontal, ChogumiSpacing.md)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private var tabScrollRow: some View {
        let baseScroll = ScrollView(.horizontal) {
            HStack(alignment: .center, spacing: CommunityLayoutMetrics.underlineTabSpacing) {
                ForEach(items, id: \.self) { item in
                    tabButton(for: item)
                }
            }
            .animation(
                ChogumiMotion.resolved(ChogumiMotion.indicatorSpring, reducedMotion: reduceMotion),
                value: selection
            )
        }
        .scrollIndicators(.hidden)

        #if os(iOS)
        // 顶部无框分类条紧贴导航栏下方，必须隐藏横向 ScrollView 的系统边缘模糊，
        // 否则 iOS 26 会将顶部导航栏背景错误绑定到此横向滚动条上形成局部白块。
        baseScroll.scrollEdgeEffectHidden(true, for: .all)
        #else
        baseScroll
        #endif
    }

    private func tabButton(for item: Item) -> some View {
        let isSelected = item == selection
        let enabled = isEnabled(item)
        let itemLabel = label(item)

        return Button {
            onSelect(item)
        } label: {
            Text(verbatim: itemLabel)
                .font(ChogumiTypography.body.weight(.semibold))
                .lineLimit(1)
                .hidden()
                .overlay {
                    Text(verbatim: itemLabel)
                        .font(ChogumiTypography.body)
                        .fontWeight(isSelected ? .semibold : .medium)
                        .foregroundStyle(isSelected ? ChogumiColors.inkPrimary : ChogumiColors.inkSecondary)
                        .opacity(enabled ? 1 : ChogumiControlMetrics.disabledButtonOpacity)
                        .lineLimit(1)
                }
                .padding(.vertical, CommunityLayoutMetrics.underlineTabVerticalPadding)
                .overlay(alignment: .bottom) {
                    if isSelected {
                        indicatorCapsule
                    }
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var indicatorCapsule: some View {
        let bar = Capsule()
            .fill(ChogumiColors.accent)
            .frame(height: CommunityLayoutMetrics.underlineIndicatorHeight)
        if reduceMotion {
            bar
        } else {
            bar.matchedGeometryEffect(id: "chogumi-underline-tab-bar", in: indicatorNamespace)
        }
    }
}

public extension ChogumiUnderlineTabStrip where Trailing == EmptyView {
    init(
        items: [Item],
        selection: Item,
        isEnabled: @escaping (Item) -> Bool = { _ in true },
        label: @escaping (Item) -> String,
        onSelect: @escaping @MainActor (Item) -> Void
    ) {
        self.init(
            items: items,
            selection: selection,
            isEnabled: isEnabled,
            label: label,
            onSelect: onSelect
        ) {
            EmptyView()
        }
    }
}

// MARK: - 羽化渐隐光丝分割线（社区与动态流共享）

/// 两端羽化消隐光丝分割线（浅色中性微墨丝 / 深色极细高光丝，零生硬横切感）。
public struct ChogumiFeatheredDivider: View {
    public let leadingInset: CGFloat
    public let trailingInset: CGFloat
    public let fadeLeading: Bool
    public let fadeTrailing: Bool

    @Environment(\.displayScale) private var displayScale

    public init(
        leadingInset: CGFloat = CommunityLayoutMetrics.topicDividerLeadingInset,
        trailingInset: CGFloat = ChogumiSpacing.md,
        fadeLeading: Bool = true,
        fadeTrailing: Bool = true
    ) {
        self.leadingInset = leadingInset
        self.trailingInset = trailingInset
        self.fadeLeading = fadeLeading
        self.fadeTrailing = fadeTrailing
    }

    public var body: some View {
        let lineHeight = max(
            CommunityLayoutMetrics.featheredDividerMinHeight,
            1.0 / max(1.0, displayScale)
        )
        LinearGradient(
            stops: gradientStops,
            startPoint: .leading,
            endPoint: .trailing
        )
        .frame(height: lineHeight)
        .padding(.leading, leadingInset)
        .padding(.trailing, trailingInset)
        .accessibilityHidden(true)
    }

    private var gradientStops: [Gradient.Stop] {
        let ink = ChogumiColors.strokeSubtle
        return [
            Gradient.Stop(color: fadeLeading ? ink.opacity(0) : ink, location: 0),
            Gradient.Stop(color: ink, location: CommunityLayoutMetrics.featheredDividerLeadingStop),
            Gradient.Stop(color: ink, location: CommunityLayoutMetrics.featheredDividerTrailingStop),
            Gradient.Stop(color: fadeTrailing ? ink.opacity(0) : ink, location: 1),
        ]
    }
}

// MARK: - 左右双轨对齐元信息眉行（作者左轨 + 小组/来源右轨，零 GeometryReader）

private struct OpposingMetaLayout: Layout {
    let minGap: CGFloat

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        guard let leading = subviews.first else { return .zero }
        let trailing = subviews.count > 1 ? subviews[1] : nil
        let availableWidth = proposal.width

        guard let trailing else {
            let leadingWidth = availableWidth.map { min(leading.sizeThatFits(.unspecified).width, $0) }
            let size = leading.sizeThatFits(ProposedViewSize(width: leadingWidth, height: nil))
            return CGSize(width: availableWidth ?? size.width, height: size.height)
        }

        let leadingIdeal = leading.sizeThatFits(.unspecified)
        let trailingIdeal = trailing.sizeThatFits(.unspecified)

        guard let totalWidth = availableWidth, totalWidth.isFinite else {
            let totalW = leadingIdeal.width + minGap + trailingIdeal.width
            let dimsL = leading.dimensions(in: .unspecified)
            let dimsT = trailing.dimensions(in: .unspecified)
            let baseline = max(dimsL[.firstTextBaseline], dimsT[.firstTextBaseline])
            let height = max(
                baseline - dimsL[.firstTextBaseline] + leadingIdeal.height,
                baseline - dimsT[.firstTextBaseline] + trailingIdeal.height
            )
            return CGSize(width: totalW, height: height)
        }

        let (leadWidth, trailWidth) = allocatedWidths(
            totalWidth: totalWidth,
            leadingIdeal: leadingIdeal.width,
            trailingIdeal: trailingIdeal.width
        )
        let leadProposal = ProposedViewSize(width: leadWidth, height: nil)
        let trailProposal = ProposedViewSize(width: trailWidth, height: nil)
        let leadSize = leading.sizeThatFits(leadProposal)
        let trailSize = trailing.sizeThatFits(trailProposal)
        let dimsL = leading.dimensions(in: leadProposal)
        let dimsT = trailing.dimensions(in: trailProposal)
        let baseline = max(dimsL[.firstTextBaseline], dimsT[.firstTextBaseline])
        let height = max(
            baseline - dimsL[.firstTextBaseline] + leadSize.height,
            baseline - dimsT[.firstTextBaseline] + trailSize.height
        )
        return CGSize(width: totalWidth, height: height)
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        guard let leading = subviews.first else { return }
        let trailing = subviews.count > 1 ? subviews[1] : nil

        guard let trailing else {
            leading.place(
                at: CGPoint(x: bounds.minX, y: bounds.minY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: bounds.width, height: nil)
            )
            return
        }

        let leadingIdeal = leading.sizeThatFits(.unspecified).width
        let trailingIdeal = trailing.sizeThatFits(.unspecified).width
        let (leadWidth, trailWidth) = allocatedWidths(
            totalWidth: bounds.width,
            leadingIdeal: leadingIdeal,
            trailingIdeal: trailingIdeal
        )
        let leadProposal = ProposedViewSize(width: leadWidth, height: nil)
        let trailProposal = ProposedViewSize(width: trailWidth, height: nil)
        let dimsL = leading.dimensions(in: leadProposal)
        let dimsT = trailing.dimensions(in: trailProposal)
        let baseline = max(dimsL[.firstTextBaseline], dimsT[.firstTextBaseline])

        leading.place(
            at: CGPoint(x: bounds.minX, y: bounds.minY + baseline - dimsL[.firstTextBaseline]),
            anchor: .topLeading,
            proposal: leadProposal
        )
        trailing.place(
            at: CGPoint(x: bounds.maxX, y: bounds.minY + baseline - dimsT[.firstTextBaseline]),
            anchor: .topTrailing,
            proposal: trailProposal
        )
    }

    private func allocatedWidths(
        totalWidth: CGFloat,
        leadingIdeal: CGFloat,
        trailingIdeal: CGFloat
    ) -> (CGFloat, CGFloat) {
        let usable = max(0, totalWidth - minGap)
        if leadingIdeal + trailingIdeal <= usable {
            return (leadingIdeal, trailingIdeal)
        }
        let leadMax = max(usable * 0.48, usable - trailingIdeal)
        let lead = min(leadingIdeal, min(usable, leadMax))
        let trail = max(0, usable - lead)
        return (lead, trail)
    }
}

/// 社区帖子行顶层左右双轨元信息眉行：
/// - 常规字号下作者贴左缘（所有行作者 ID 落于同一垂直基准线）、来源/小组贴右缘（与底行回复图标共享同一右缘）；
/// - 无障碍超大字号下自动降级为纵向两行阅读流，避免作者名与小组名互挤截断。
public struct ChogumiOpposingMetaRow: View {
    public let leadingText: String
    public let trailingText: String?
    public let leadingColor: Color
    public let trailingColor: Color
    public let minGap: CGFloat

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    public init(
        leadingText: String,
        trailingText: String? = nil,
        leadingColor: Color = ChogumiColors.inkSecondary,
        trailingColor: Color = ChogumiColors.inkTertiary,
        minGap: CGFloat = CommunityLayoutMetrics.topicOpposingMetaMinGap
    ) {
        self.leadingText = leadingText
        self.trailingText = trailingText
        self.leadingColor = leadingColor
        self.trailingColor = trailingColor
        self.minGap = minGap
    }

    public var body: some View {
        let cleanTrailing = trailingText?.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasTrailing = cleanTrailing.map { !$0.isEmpty } ?? false

        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 2) {
                leadingLabel
                if let cleanTrailing, hasTrailing {
                    trailingLabel(cleanTrailing)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            OpposingMetaLayout(minGap: minGap) {
                leadingLabel
                if let cleanTrailing, hasTrailing {
                    trailingLabel(cleanTrailing)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var leadingLabel: some View {
        Text(verbatim: leadingText)
            .font(ChogumiTypography.meta.weight(.medium))
            .foregroundStyle(leadingColor)
            .lineLimit(1)
            .truncationMode(.tail)
    }

    private func trailingLabel(_ text: String) -> some View {
        Text(verbatim: text)
            .font(ChogumiTypography.badge)
            .foregroundStyle(trailingColor)
            .lineLimit(1)
            .truncationMode(.tail)
    }
}

// MARK: - 帖子行右对齐等宽回复计数（0 回复照常显示 0，不同位数评论图标严格对齐右缘）

/// 社区帖子行底栏右侧回复计数原语：
/// - 0 回复同样清晰展示 `0`，不做空白缺省；
/// - 采用「等宽数字左 + 4pt 间距 + 评论图标右贴边」排布，使 1–5 位回复数下的评论图标严格锁定在同一右缘垂直线上且零数字空隙；
/// - 三档语义色：0 回复 `inkTertiary`、1–99 回复 `inkSecondary`、>= 100 热门讨论 `accent` + `.semibold`。
public struct ChogumiPostReplyCountLabel: View {
    public let count: Int

    public init(count: Int) {
        self.count = max(0, count)
    }

    public nonisolated static func accessibilitySummary(for count: Int) -> String {
        "\(String(max(0, count))) 条回复"
    }

    public nonisolated static func isHot(count: Int) -> Bool {
        count >= CommunityLayoutMetrics.topicHotReplyThreshold
    }

    private var tintColor: Color {
        if count == 0 {
            ChogumiColors.inkTertiary
        } else if Self.isHot(count: count) {
            ChogumiColors.accent
        } else {
            ChogumiColors.inkSecondary
        }
    }

    public var body: some View {
        let hot = Self.isHot(count: count)
        HStack(alignment: .center, spacing: ChogumiSpacing.xxs) {
            Text(verbatim: String(count))
                .font(
                    hot
                        ? ChogumiTypography.badge.weight(.semibold).monospacedDigit()
                        : ChogumiTypography.badge.monospacedDigit()
                )
                .lineLimit(1)

            Image(systemName: "bubble.right")
                .font(ChogumiTypography.badge.weight(hot ? .medium : .regular))
                .accessibilityHidden(true)
        }
        .foregroundStyle(tintColor)
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: Self.accessibilitySummary(for: count)))
    }
}

#if DEBUG
#Preview("Community Shared Primitives") {
    @Previewable @State var filter: RakuenFilter = .all
    VStack(alignment: .leading, spacing: ChogumiSpacing.md) {
        HStack(spacing: ChogumiSpacing.sm) {
            ChogumiGroupIconView(
                rawURL: nil,
                title: "靠谱人生茶话会",
                seedKey: "boring",
                size: CommunityLayoutMetrics.dockIconSize,
                cornerRadius: CommunityLayoutMetrics.dockIconRadius,
                isPinned: true
            )
            ChogumiGroupIconView(
                rawURL: nil,
                title: "动画讨论组",
                seedKey: "anime",
                size: CommunityLayoutMetrics.dockIconSize,
                cornerRadius: CommunityLayoutMetrics.dockIconRadius,
                isPinned: false
            )
        }
        .padding(.horizontal, ChogumiSpacing.md)

        VStack(alignment: .leading, spacing: ChogumiSpacing.xs) {
            ChogumiOpposingMetaRow(leadingText: "Oval", trailingText: "靠谱人生茶话会")
            HStack {
                Text(verbatim: "5 分钟前")
                    .font(ChogumiTypography.badge.monospacedDigit())
                    .foregroundStyle(ChogumiColors.inkTertiary)
                Spacer()
                ChogumiPostReplyCountLabel(count: 2458)
            }
            ChogumiFeatheredDivider(leadingInset: 0, trailingInset: 0)
            ChogumiOpposingMetaRow(leadingText: "金刚可怜", trailingText: "纯粹游戏交流")
            HStack {
                Text(verbatim: "1 小时前")
                    .font(ChogumiTypography.badge.monospacedDigit())
                    .foregroundStyle(ChogumiColors.inkTertiary)
                Spacer()
                ChogumiPostReplyCountLabel(count: 0)
            }
        }
        .padding(.horizontal, ChogumiSpacing.md)

        ChogumiUnderlineTabStrip(
            items: RakuenFilter.allCases,
            selection: filter,
            label: { CommunityDisplayText.label(for: $0) },
            onSelect: { filter = $0 }
        )
    }
    .padding(.vertical, ChogumiSpacing.lg)
    .chogumiCanvasBackground()
}
#endif
