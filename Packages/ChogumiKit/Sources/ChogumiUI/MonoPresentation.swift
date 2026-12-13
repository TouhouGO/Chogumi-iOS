import ChogumiModel
import CoreGraphics
import Foundation
import SwiftUI
import Synchronization

// MARK: - 角色与人物详情几何尺度（4pt 网格）

/// 角色与人物详情页统一几何常量表，集中收口头像、双端配音行、横向海报轨与底栏避让尺寸。
public enum MonoLayoutMetrics {
    public nonisolated static let heroPortraitSize: CGFloat = 112
    public nonisolated static let heroPortraitInnerRingInset: CGFloat = 4
    public nonisolated static let heroStageRadialHeight: CGFloat = 336
    public nonisolated static let heroBackdropMaxPullExtension: CGFloat = 280
    public nonisolated static let heroInlineTitleScrollThreshold: CGFloat = 180
    public nonisolated static let heroVoiceActorAvatarSize: CGFloat = 20
    public nonisolated static let voiceActorRowAvatarSize: CGFloat = 40
    public nonisolated static let heroPortraitMaxPullScale: CGFloat = 1.12
    public nonisolated static let heroPortraitPullScaleDivisor: CGFloat = 900
    public nonisolated static let summaryCollapsedLineLimit: Int = 3
    public nonisolated static let castWorkPosterSize = CGSize(width: 42, height: 56)
    public nonisolated static let castCharacterAvatarSize: CGFloat = 40
    public nonisolated static let representativeCharacterPreviewCount: Int = 10
    public nonisolated static let relationAvatarSize: CGFloat = 58
    public nonisolated static let relationItemWidth: CGFloat = 68
    public nonisolated static let worksRailCardWidth: CGFloat = 112
    public nonisolated static let worksGridColumnCount: Int = 3
    public nonisolated static let worksPosterAspectRatio: CGFloat = 3.0 / 4.0
    public nonisolated static let worksInitialDisplayLimit: Int = 18
    public nonisolated static let worksDisplayPageStep: Int = 24
    public nonisolated static let avatarRailSkeletonCount: Int = 5
    public nonisolated static let worksRailSkeletonCount: Int = 4
    public nonisolated static let bottomThumbBarNoticeInset: CGFloat = 76
    public nonisolated static let avatarPixelScale: CGFloat = 3
}

// MARK: - 头部、代表作、作品网格与留言楼层纯展示模型

/// 角色配音清单单项展示模型：由 `ChogumiModel.characterVoiceActors(_:preferredSubjectId:)` 唯一派生。
public struct MonoVoiceActorItem: Identifiable, Sendable, Equatable, Hashable {
    public let id: Int
    public let name: String
    public let avatarURL: String?
    public let workCount: Int
    public let sampleWorkTitles: [String]
    public let hasMoreWorkTitles: Bool
    public let summary: String?
    public let isOriginatingWork: Bool

    public init(
        id: Int,
        name: String,
        avatarURL: String? = nil,
        workCount: Int,
        sampleWorkTitles: [String] = [],
        hasMoreWorkTitles: Bool = false,
        summary: String? = nil,
        isOriginatingWork: Bool = false
    ) {
        self.id = id
        self.name = name
        self.avatarURL = avatarURL
        self.workCount = max(0, workCount)
        self.sampleWorkTitles = sampleWorkTitles
        self.hasMoreWorkTitles = hasMoreWorkTitles
        self.summary = summary
        self.isOriginatingWork = isOriginatingWork
    }

    /// 出演作品计数文案（汉字与数字间保留半角空格、无千分位逗号）。
    public var workCountText: String {
        "出演 \(String(workCount)) 部"
    }

    /// 代表作品与可选演职备注紧凑摘要（顿号列举、零中点分隔符）。
    public var worksSummaryText: String? {
        let baseTitles: String
        if sampleWorkTitles.isEmpty {
            baseTitles = ""
        } else {
            let joined = sampleWorkTitles.joined(separator: "、")
            baseTitles = hasMoreWorkTitles ? "\(joined)等" : joined
        }
        let trimmedSummary = summary?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !baseTitles.isEmpty, !trimmedSummary.isEmpty {
            return baseTitles.contains(trimmedSummary) ? baseTitles : "\(baseTitles) \(trimmedSummary)"
        }
        if !baseTitles.isEmpty {
            return baseTitles
        }
        return trimmedSummary.isEmpty ? nil : trimmedSummary
    }
}

/// 角色/人物单肖像舞台展示模型：统一由 `MonoDetailsBo`、`monoTypeSpec` 与作品快照纯函数派生。
public struct MonoHeroPresentation: Sendable, Equatable {
    public let id: Int
    public let monoType: MonoType
    public let title: String
    public let originalName: String?
    public let portraitURL: String?
    public let usesPortraitCrestFallback: Bool
    public let metaParts: [String]
    public let summary: String
    public let billingRole: CastRole?
    public let voiceActors: [MonoVoiceActorItem]
    public let infoRows: [SubjectInfoboxBo]
    public let showsInfoMenuAction: Bool
    public let collectIndexTarget: IndexTarget
    public let isCollected: Bool
    public let collectCount: Int
    public let collectButtonTitle: String

    public init(
        id: Int,
        monoType: MonoType,
        title: String,
        originalName: String?,
        portraitURL: String?,
        usesPortraitCrestFallback: Bool,
        metaParts: [String],
        summary: String,
        billingRole: CastRole?,
        voiceActors: [MonoVoiceActorItem],
        infoRows: [SubjectInfoboxBo],
        showsInfoMenuAction: Bool,
        collectIndexTarget: IndexTarget,
        isCollected: Bool,
        collectCount: Int,
        collectButtonTitle: String
    ) {
        self.id = id
        self.monoType = monoType
        self.title = title
        self.originalName = originalName
        self.portraitURL = portraitURL
        self.usesPortraitCrestFallback = usesPortraitCrestFallback
        self.metaParts = metaParts
        self.summary = summary
        self.billingRole = billingRole
        self.voiceActors = voiceActors
        self.infoRows = infoRows
        self.showsInfoMenuAction = showsInfoMenuAction
        self.collectIndexTarget = collectIndexTarget
        self.isCollected = isCollected
        self.collectCount = collectCount
        self.collectButtonTitle = collectButtonTitle
    }

    public var primaryVoiceActor: MonoVoiceActorItem? {
        voiceActors.first
    }

    public var hasMultipleVoiceActors: Bool {
        voiceActors.count > 1
    }

    public var voiceActorPillTitle: String? {
        MonoPresentation.voiceActorPillTitle(for: voiceActors)
    }

    public var voiceActorPillCountSuffix: String? {
        MonoPresentation.voiceActorPillCountSuffix(for: voiceActors)
    }

    public var voiceActorPillAccessibilityLabel: String? {
        MonoPresentation.voiceActorPillAccessibilityLabel(for: voiceActors)
    }
}

/// 人物「代表角色」横向正圆头像轨单项展示模型：58×58pt 正圆角色头像 + 角色名 + 作品副标题（无图走纹章回退，绝不借用作品封面）。
public struct MonoRepresentativeCharacterItem: Identifiable, Sendable, Equatable, Hashable {
    public let id: String
    public let characterId: Int
    public let name: String
    public let subjectName: String?
    public let avatarURL: String?
    public let usesCrestFallback: Bool

    public init(
        id: String,
        characterId: Int,
        name: String,
        subjectName: String?,
        avatarURL: String?,
        usesCrestFallback: Bool
    ) {
        self.id = id
        self.characterId = characterId
        self.name = name
        self.subjectName = subjectName
        self.avatarURL = avatarURL
        self.usesCrestFallback = usesCrestFallback
    }
}

/// 人物「全部代表角色」双端行展示模型：左端关联作品封面与年份/评分，右端角色名、定位与正圆角色头像。
public struct MonoCastRowPresentation: Identifiable, Sendable, Equatable, Hashable {
    public let id: String
    public let characterId: Int
    public let characterName: String
    public let characterAvatarURL: String?
    public let usesCharacterCrestFallback: Bool
    public let role: CastRole?
    public let roleLabel: String?
    public let workId: Int?
    public let workTitle: String
    public let workCoverURL: String?
    public let workYearText: String?
    public let workScoreText: String?
    public let workMetaParts: [String]

    public init(
        id: String,
        characterId: Int,
        characterName: String,
        characterAvatarURL: String?,
        usesCharacterCrestFallback: Bool,
        role: CastRole?,
        roleLabel: String?,
        workId: Int?,
        workTitle: String,
        workCoverURL: String?,
        workYearText: String?,
        workScoreText: String?,
        workMetaParts: [String]
    ) {
        self.id = id
        self.characterId = characterId
        self.characterName = characterName
        self.characterAvatarURL = characterAvatarURL
        self.usesCharacterCrestFallback = usesCharacterCrestFallback
        self.role = role
        self.roleLabel = roleLabel
        self.workId = workId
        self.workTitle = workTitle
        self.workCoverURL = workCoverURL
        self.workYearText = workYearText
        self.workScoreText = workScoreText
        self.workMetaParts = workMetaParts
    }
}

/// 三列 `3:4` 竖版作品海报卡片展示模型：携带左上角定位/职位徽章、右上角收藏标记与经封面分开关门控的数值评分。
public struct MonoWorkCardPresentation: Identifiable, Sendable, Equatable, Hashable {
    public let id: String
    public let subjectId: Int
    public let subjectType: SubjectType
    public let title: String
    public let coverURL: String?
    public let primaryBadge: String?
    public let collectionType: CollectionType?
    public let ratingScore: Double?
    public let yearText: String?
    public let hasPendingMark: Bool

    public init(
        id: String,
        subjectId: Int,
        subjectType: SubjectType,
        title: String,
        coverURL: String?,
        primaryBadge: String?,
        collectionType: CollectionType?,
        ratingScore: Double?,
        yearText: String?,
        hasPendingMark: Bool = false
    ) {
        self.id = id
        self.subjectId = subjectId
        self.subjectType = subjectType
        self.title = title
        self.coverURL = coverURL
        self.primaryBadge = primaryBadge
        self.collectionType = collectionType
        self.ratingScore = ratingScore
        self.yearText = yearText
        self.hasPendingMark = hasPendingMark
    }
}

/// 出演/参与作品全量筛选、排序与网格卡片投影结果。
public struct MonoWorksProjection: Sendable, Equatable {
    public let cards: [MonoWorkCardPresentation]
    public let filterOptions: MonoWorkFilterOptions
    public let effectiveSort: MonoWorkSort
    public let sortOptions: [MonoWorkSort]
    public let showsMinVotesHint: Bool

    public init(
        cards: [MonoWorkCardPresentation],
        filterOptions: MonoWorkFilterOptions,
        effectiveSort: MonoWorkSort,
        sortOptions: [MonoWorkSort],
        showsMinVotesHint: Bool
    ) {
        self.cards = cards
        self.filterOptions = filterOptions
        self.effectiveSort = effectiveSort
        self.sortOptions = sortOptions
        self.showsMinVotesHint = showsMinVotesHint
    }
}

// MARK: - 角色与人物详情纯派生逻辑（单一真源）

public enum MonoPresentation {
    public static let representativeCharactersSectionTitle = "代表角色"
    public static let commentsSectionTitle = "吐槽留言"
    public static let voiceActorsSheetTitle = "配音"
    public static let originatingWorkBadgeText = "当前作品"
    public static let voiceActorSampleWorkLimit = 2
    public static let minVotesHintText = "满 \(String(workMinVotes)) 人评分优先"

    /// 收录目录紧凑入口文案（无千分位逗号、汉字与数字间保留半角空格）。
    public static func indexesEntryTitle(totalCount: Int) -> String {
        "被 \(String(max(0, totalCount))) 个目录收录"
    }

    /// 角色配音半屏清单总数文案（无千分位逗号、汉字与数字间保留半角空格）。
    public static func voiceActorsSheetCountText(count: Int) -> String {
        "共 \(String(max(0, count))) 位"
    }

    /// 聚合角色全量声优（唯一委托 `ChogumiModel.characterVoiceActors`，排除三次元、按来源作品置顶或按出演作品数降序）。
    public static func characterVoiceActors(
        _ works: [MonoWorkBo],
        preferredSubjectId: Int? = nil
    ) -> [MonoVoiceActorItem] {
        ChogumiModel.characterVoiceActors(works, preferredSubjectId: preferredSubjectId).map { entry in
            let sampleTitles = Array(entry.workTitles.prefix(voiceActorSampleWorkLimit))
            let joinedSummary = entry.summaries.isEmpty ? nil : entry.summaries.joined(separator: "、")
            return MonoVoiceActorItem(
                id: entry.id,
                name: entry.name,
                avatarURL: normalizedNonEmpty(entry.avatarURL),
                workCount: entry.workCount,
                sampleWorkTitles: sampleTitles,
                hasMoreWorkTitles: entry.workTitles.count > sampleTitles.count,
                summary: normalizedNonEmpty(joinedSummary),
                isOriginatingWork: entry.matchesPreferredSubject
            )
        }
    }

    /// 角色头图单枚 CV 胶囊完整文案（1 位为 `CV 名字`，多位为 `CV 名字 等 N 位`，数字两侧保留半角空格且零中点）。
    public static func voiceActorPillTitle(for voiceActors: [MonoVoiceActorItem]) -> String? {
        guard let primary = voiceActors.first else { return nil }
        if voiceActors.count > 1 {
            return "CV \(primary.name) 等 \(String(voiceActors.count)) 位"
        }
        return "CV \(primary.name)"
    }

    /// 角色头图单枚 CV 胶囊多位后缀（仅 `N > 1` 返回 `等 N 位`）。
    public static func voiceActorPillCountSuffix(for voiceActors: [MonoVoiceActorItem]) -> String? {
        guard voiceActors.count > 1 else { return nil }
        return "等 \(String(voiceActors.count)) 位"
    }

    /// 角色头图单枚 CV 胶囊无障碍标签。
    public static func voiceActorPillAccessibilityLabel(for voiceActors: [MonoVoiceActorItem]) -> String? {
        guard let primary = voiceActors.first else { return nil }
        if voiceActors.count > 1 {
            return "配音 \(primary.name) 等 \(String(voiceActors.count)) 位"
        }
        return "配音 \(primary.name)"
    }

    /// 作品「角色与制作人员」单角色配音按人物 ID 保序去重。
    public static func uniqueSubjectVoiceActors(_ actors: [RelatedPersonBo]) -> [RelatedPersonBo] {
        var seen = Set<Int>()
        return actors.filter { seen.insert($0.id).inserted }
    }

    /// 作品「角色与制作人员」右侧 CV 副标题（1 位为 `CV`，多位为 `CV +(N-1)`）。
    public static func subjectVoiceActorBadgeText(count: Int) -> String {
        count > 1 ? "CV +\(String(count - 1))" : "CV"
    }

    /// 作品「角色与制作人员」多位配音原生菜单标题。
    public static func subjectCharacterVoiceActorsMenuTitle(characterName: String) -> String {
        let trimmed = characterName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "全部配音" : "\(trimmed) 全部配音"
    }

    /// 作品「角色与制作人员」配音热区无障碍标签。
    public static func subjectCharacterVoiceActorsAccessibilityLabel(
        characterName: String,
        primaryActorName: String,
        totalCount: Int
    ) -> String {
        guard totalCount > 1 else {
            return "配音 \(primaryActorName)"
        }
        let trimmedCharacter = characterName.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedCharacter.isEmpty {
            return "查看全部 \(String(totalCount)) 位配音，默认 \(primaryActorName)"
        }
        return "查看 \(trimmedCharacter) 的全部 \(String(totalCount)) 位配音，默认 \(primaryActorName)"
    }

    /// 顶部径向氛围背板跟随滚动与下拉的垂直定位与有效高度（复用 `HeroLayoutMetrics.pinnedArtworkLayout` 并在下拉延展上叠加 `+280pt` 上限）。
    public nonisolated static func backdropLayout(
        stageHeight: CGFloat,
        scrolledY: CGFloat
    ) -> (offsetY: CGFloat, effectiveHeight: CGFloat) {
        let pinned = HeroLayoutMetrics.pinnedArtworkLayout(
            heroHeight: stageHeight,
            scrolledY: scrolledY
        )
        let baseHeight = pinned.effectiveHeight - pinned.pullDown
        let clampedPullDown = min(pinned.pullDown, MonoLayoutMetrics.heroBackdropMaxPullExtension)
        return (
            offsetY: pinned.offsetY,
            effectiveHeight: baseHeight + clampedPullDown
        )
    }

    /// 顶部居中正圆肖像下拉微弹放大比例：减弱动态开启或未下拉时锁定 `1.0`，下拉期间平滑放大至上限 `1.12`。
    public nonisolated static func portraitPullDownScale(
        pullDown: CGFloat,
        reduceMotion: Bool
    ) -> CGFloat {
        guard !reduceMotion, pullDown.isFinite, pullDown > 0 else { return 1 }
        let scaled = 1.0 + pullDown / MonoLayoutMetrics.heroPortraitPullScaleDivisor
        return min(MonoLayoutMetrics.heroPortraitMaxPullScale, scaled)
    }

    /// 人物职业枚举代号 -> 中文展示名（未知非空代号原样保留，空白返回 `nil`）。
    public static func careerLabel(for rawCode: String) -> String? {
        let trimmed = rawCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        switch trimmed.lowercased() {
        case "seiyu":
            return "声优"
        case "artist":
            return "歌手"
        case "actor":
            return "演员"
        case "mangaka":
            return "漫画家"
        case "writer":
            return "作家"
        case "illustrator":
            return "插画家"
        case "producer":
            return "制作人"
        default:
            return trimmed
        }
    }

    /// 去重并按出现顺序映射人物职业列表。
    public static func careerLabels(from rawCareers: [String]) -> [String] {
        var seen = Set<String>()
        var output: [String] = []
        for code in rawCareers {
            if let label = careerLabel(for: code), seen.insert(label).inserted {
                output.append(label)
            }
        }
        return output
    }

    /// 乐观收藏切换后的计数（下限为 0）。
    public static func collectCountAfter(current: Int, collected: Bool) -> Int {
        collected ? max(0, current) + 1 : max(0, current - 1)
    }

    /// 底部拇指区收藏胶囊文案。
    public static func collectButtonTitle(isCollected: Bool) -> String {
        isCollected ? "✓ 已收藏" : "＋ 收藏"
    }

    /// 顶栏紧凑标题显现判定：静止首屏隐藏以避免与舞台大标题重名，滚过头部标题后平滑淡入。
    public static func shouldShowInlineTitle(
        scrollOffsetY: CGFloat,
        threshold: CGFloat = MonoLayoutMetrics.heroInlineTitleScrollThreshold
    ) -> Bool {
        guard scrollOffsetY.isFinite, threshold.isFinite else { return false }
        return scrollOffsetY > threshold
    }

    /// 作品分区标题（按 `MonoType` 区分「出演作品」与「参与作品」）。
    public static func worksSectionTitle(for type: MonoType) -> String {
        switch type {
        case .character:
            "出演作品"
        case .person:
            "参与作品"
        }
    }

    /// 关联实体分区标题。
    public static func relationsSectionTitle(for type: MonoType) -> String {
        switch type {
        case .character:
            "关联角色"
        case .person:
            "关联人物"
        }
    }

    /// 作品筛选第二维标签文案（角色定位或制作职位）。
    public static func workFacetLabel(_ facet: MonoWorkFacet) -> String {
        switch facet {
        case .role(let role):
            role.displayLabel
        case .position(let position):
            position
        }
    }

    /// 解析当前有效作品排序：公共评分关闭时强制回退 `.time`，否则取用户请求排序或 `monoTypeSpec` 默认值。
    public static func resolvedWorkSort(
        owner: MonoType,
        requested: MonoWorkSort?,
        publicRatings: Bool
    ) -> MonoWorkSort {
        guard publicRatings else { return .time }
        return requested ?? defaultMonoWorkSort(owner: owner, publicRatings: true)
    }

    /// 头部居中元信息各段（职业 + `monoFacts` + 收藏人数，零圆点分隔符、零千分位逗号）。
    public static func heroMetaParts(
        type: MonoType,
        careers: [String],
        infobox: [SubjectInfoboxBo],
        collectCount: Int
    ) -> [String] {
        var parts = careerLabels(from: careers)
        parts.append(contentsOf: monoFacts(type: type, infobox: infobox).map(\.value))
        parts.append("收藏 \(String(max(0, collectCount)))")
        return parts
    }

    /// 派生头部单肖像舞台完整展示模型（无立绘时标记使用纹章回退，绝不借用作品封面）。
    public static func heroPresentation(
        type: MonoType,
        details: MonoDetailsBo,
        works: [MonoWorkBo] = [],
        preferredSubjectId: Int? = nil,
        isCollected: Bool? = nil,
        collectCount: Int? = nil
    ) -> MonoHeroPresentation {
        let title = details.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedTitle = title.isEmpty ? details.name : title
        let rawOriginal = details.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let originalName = (!rawOriginal.isEmpty && rawOriginal != resolvedTitle) ? rawOriginal : nil
        let portraitURL = normalizedNonEmpty(details.image)
        let effectiveCollected = isCollected ?? details.isCollected
        let effectiveCount = max(0, collectCount ?? details.collectCount)
        let infoRows = monoInfoRows(infobox: details.infobox, title: resolvedTitle)
        let spec = monoTypeSpec(type)

        let billingRole: CastRole? = type == .character ? characterBillingRole(works) : nil
        let voiceActors: [MonoVoiceActorItem] = type == .character
            ? characterVoiceActors(works, preferredSubjectId: preferredSubjectId)
            : []

        return MonoHeroPresentation(
            id: details.id,
            monoType: type,
            title: resolvedTitle,
            originalName: originalName,
            portraitURL: portraitURL,
            usesPortraitCrestFallback: portraitURL == nil,
            metaParts: heroMetaParts(
                type: type,
                careers: details.careers,
                infobox: details.infobox,
                collectCount: effectiveCount
            ),
            summary: details.summary.trimmingCharacters(in: .whitespacesAndNewlines),
            billingRole: billingRole,
            voiceActors: voiceActors,
            infoRows: infoRows,
            showsInfoMenuAction: !infoRows.isEmpty,
            collectIndexTarget: IndexTarget(category: spec.indexCategory, id: details.id),
            isCollected: effectiveCollected,
            collectCount: effectiveCount,
            collectButtonTitle: collectButtonTitle(isCollected: effectiveCollected)
        )
    }

    /// 派生人物「代表角色」横向正圆头像轨预览项：保持服务端顺序、按出现次序生成唯一键、无头像时显式标记纹章回退。
    public static func representativeCharacters(
        from characters: [MonoCharacterRefBo],
        limit: Int? = MonoLayoutMetrics.representativeCharacterPreviewCount
    ) -> [MonoRepresentativeCharacterItem] {
        let slice: ArraySlice<MonoCharacterRefBo> = if let limit, limit >= 0 {
            characters.prefix(limit)
        } else {
            characters[...]
        }
        var occurrences: [Int: Int] = [:]
        return slice.map { character in
            let occurrence = occurrences[character.id, default: 0]
            occurrences[character.id] = occurrence + 1
            let avatar = normalizedNonEmpty(character.avatarURL)
            let subtitle = normalizedNonEmpty(character.subjectName)
            return MonoRepresentativeCharacterItem(
                id: "\(String(character.id))#\(String(occurrence))",
                characterId: character.id,
                name: character.displayName,
                subjectName: subtitle,
                avatarURL: avatar,
                usesCrestFallback: avatar == nil
            )
        }
    }

    /// 派生人物「全部代表角色」双端行：左端配对代表作品封面与年份/评分，右端保留角色自身头像（无图使用圆形纹章，绝不借用作品海报）。
    public static func castRows(
        characters: [MonoCharacterRefBo],
        works: [MonoWorkBo],
        filter: PersonCastFilter = PersonCastFilter(),
        knownRoles: [Int: CastRole] = [:],
        publicRatings: Bool
    ) -> [MonoCastRowPresentation] {
        let rankedWorks = sortMonoWorks(works, sort: .rating, publicRatings: true)
        var occurrences: [Int: Int] = [:]

        return characters.map { character in
            let occurrence = occurrences[character.id, default: 0]
            occurrences[character.id] = occurrence + 1

            let matchedWork = matchWork(
                forSubjectName: character.subjectName,
                preferredType: filter.type,
                in: rankedWorks
            )
            let charAvatar = normalizedNonEmpty(character.avatarURL)
            let resolvedRole = filter.role ?? knownRoles[character.id]
            let fallbackSubjectTitle = character.subjectName.trimmingCharacters(in: .whitespacesAndNewlines)
            let workTitle = matchedWork?.displayName ?? fallbackSubjectTitle
            let workCover = normalizedNonEmpty(matchedWork?.image)
            let yearText = matchedWork?.date.map { "\(String($0.year)) 年" }
            let scoreText: String? = if publicRatings, let score = matchedWork?.ratingScore, score > 0 {
                String(format: "★ %.1f", score)
            } else {
                nil
            }
            let metaParts = [yearText, scoreText].compactMap { $0 }

            return MonoCastRowPresentation(
                id: "\(String(character.id))#\(String(occurrence))",
                characterId: character.id,
                characterName: character.displayName,
                characterAvatarURL: charAvatar,
                usesCharacterCrestFallback: charAvatar == nil,
                role: resolvedRole,
                roleLabel: resolvedRole?.displayLabel,
                workId: matchedWork?.id,
                workTitle: workTitle,
                workCoverURL: workCover,
                workYearText: yearText,
                workScoreText: scoreText,
                workMetaParts: metaParts
            )
        }
    }

    /// 详情页主屏幕作品横向 `3:4` 海报轨预览：唯一走 `ChogumiModel.monoWorksPreview(owner:works:publicRatings:)`。
    public static func previewWorkCards(
        owner: MonoType,
        works: [MonoWorkBo],
        publicRatings: Bool,
        coverScores: Bool? = nil,
        marks: CollectionMarks = CollectionMarks()
    ) -> [MonoWorkCardPresentation] {
        let showCoverScores = publicRatings && (coverScores ?? publicRatings)
        let previewWorks = monoWorksPreview(
            owner: owner,
            works: works,
            publicRatings: publicRatings
        )
        return makeWorkCards(
            owner: owner,
            works: previewWorks,
            showCoverScores: showCoverScores,
            marks: marks
        )
    }

    /// 按 `monoTypeSpec` 与 `sortMonoWorks` 派生作品筛选选项、有效排序与全量海报卡片列表。
    public static func projectWorks(
        owner: MonoType,
        works: [MonoWorkBo],
        filter: MonoWorkFilter = MonoWorkFilter(),
        requestedSort: MonoWorkSort? = nil,
        publicRatings: Bool,
        coverScores: Bool? = nil,
        marks: CollectionMarks = CollectionMarks()
    ) -> MonoWorksProjection {
        let showCoverScores = publicRatings && (coverScores ?? publicRatings)
        let sortOptions = monoWorkSortOptions(publicRatings: publicRatings)
        let effectiveSort = resolvedWorkSort(
            owner: owner,
            requested: requestedSort,
            publicRatings: publicRatings
        )
        let filterOptions = monoWorkFilterOptions(type: owner, works: works, filter: filter)
        let filtered = works.filter { filter.matches($0) }
        let sorted = sortMonoWorks(filtered, sort: effectiveSort, publicRatings: publicRatings)
        let cards = makeWorkCards(
            owner: owner,
            works: sorted,
            showCoverScores: showCoverScores,
            marks: marks
        )

        let showsHint = publicRatings
            && effectiveSort == .rating
            && sorted.contains { $0.ratingTotal > 0 && $0.ratingTotal < workMinVotes }

        return MonoWorksProjection(
            cards: cards,
            filterOptions: filterOptions,
            effectiveSort: effectiveSort,
            sortOptions: sortOptions,
            showsMinVotesHint: showsHint
        )
    }

    private static func makeWorkCards(
        owner: MonoType,
        works: [MonoWorkBo],
        showCoverScores: Bool,
        marks: CollectionMarks
    ) -> [MonoWorkCardPresentation] {
        let spec = monoTypeSpec(owner)
        var occurrences: [Int: Int] = [:]
        return works.map { work -> MonoWorkCardPresentation in
            let occurrence = occurrences[work.id, default: 0]
            occurrences[work.id] = occurrence + 1

            let primaryBadge: String? = switch spec.facetBy {
            case .role:
                work.role?.displayLabel
            case .position:
                work.positions
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .first { !$0.isEmpty }
            }
            let pendingMark = marks.pending(for: work.id)
            let collectionType = pendingMark?.type ?? marks.types[work.id]
            let gatedScore: Double? = (showCoverScores && work.ratingScore > 0)
                ? work.ratingScore
                : nil
            let yearText = work.date.map { "\(String($0.year)) 年" }

            return MonoWorkCardPresentation(
                id: "\(String(work.id))#\(String(occurrence))",
                subjectId: work.id,
                subjectType: work.subjectType,
                title: work.displayName,
                coverURL: normalizedNonEmpty(work.image),
                primaryBadge: primaryBadge,
                collectionType: collectionType,
                ratingScore: gatedScore,
                yearText: yearText,
                hasPendingMark: pendingMark != nil
            )
        }
    }

    /// 合并同一关联角色/人物的多条关系（保留首次出现顺序，关系名按出现顺序去重并以 `" / "` 连接）。
    public static func mergeRelations(_ relations: [MonoRelationBo]) -> [MonoRelationBo] {
        var order: [Int] = []
        var firstById: [Int: MonoRelationBo] = [:]
        var labelsById: [Int: [String]] = [:]
        var seenLabelsById: [Int: Set<String>] = [:]

        for item in relations {
            if firstById[item.id] == nil {
                firstById[item.id] = item
                order.append(item.id)
            }
            let trimmed = item.relation.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, seenLabelsById[item.id, default: []].insert(trimmed).inserted {
                labelsById[item.id, default: []].append(trimmed)
            }
        }

        return order.compactMap { id in
            guard let base = firstById[id] else { return nil }
            let mergedRelation = (labelsById[id] ?? []).joined(separator: " / ")
            return MonoRelationBo(
                id: base.id,
                name: base.name,
                nameCn: base.nameCn,
                relation: mergedRelation,
                image: normalizedNonEmpty(base.image)
            )
        }
    }

    /// 经 `FloorReading(firstIsPost: false)` 按绝交名单过滤并保留真实楼层编号的读模型（`blocked == nil` 时返回空避免首帧闪现）。
    public static func commentReading(
        threads: [CommentThreadBo],
        blocked: BlockedUsers?
    ) -> FloorReading {
        FloorReading(
            threads: threads,
            firstIsPost: false,
            sort: .floor,
            blocked: blocked
        )
    }

    // MARK: Private Helpers

    private static func normalizedNonEmpty(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func matchWork(
        forSubjectName rawSubjectName: String,
        preferredType: SubjectType?,
        in rankedWorks: [MonoWorkBo]
    ) -> MonoWorkBo? {
        let needle = rawSubjectName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return nil }

        func matchesTitle(_ work: MonoWorkBo) -> Bool {
            if work.displayName.trimmingCharacters(in: .whitespacesAndNewlines) == needle {
                return true
            }
            if work.nameCn.trimmingCharacters(in: .whitespacesAndNewlines) == needle {
                return true
            }
            if work.name.trimmingCharacters(in: .whitespacesAndNewlines) == needle {
                return true
            }
            return work.displayName.localizedCaseInsensitiveCompare(needle) == .orderedSame
                || work.name.localizedCaseInsensitiveCompare(needle) == .orderedSame
        }

        if let preferredType,
           let typedHit = rankedWorks.first(where: { $0.subjectType == preferredType && matchesTitle($0) }) {
            return typedHit
        }
        return rankedWorks.first(where: matchesTitle)
    }
}

// MARK: - 正圆肖像、双色角色纹章回退与单肖像径向氛围底（跨 iOS / macOS 共享）

/// 正圆双色角色/人物纹章回退视图：复用 `ChogumiPortraitCrestPalette` 与 `CharacterPortraitCrest` 首字算法，
/// 严禁借用其他作品封面充当无图角色或人物的肖像。
public struct MonoCircularCrestView: View {
    public let name: String
    public let seed: Int
    public let size: CGFloat

    @Environment(\.colorScheme) private var colorScheme

    public init(name: String, seed: Int = 0, size: CGFloat) {
        self.name = name
        self.seed = seed
        self.size = max(1, size)
    }

    /// 为无立绘角色/人物生成与纹章同色系的柔和径向氛围调色板（深色末端严格归零至纯黑 `#000000`）。
    public nonisolated static func ambientPalette(seed: Int) -> CoverAmbientPalette {
        ChogumiPortraitCrestPalette.ambientPalette(seed: seed)
    }

    public var body: some View {
        let isDark = colorScheme == .dark
        let pair = ChogumiPortraitCrestPalette.tonePair(seed: seed)
        let glyph = CharacterPortraitCrest.monogram(for: name)
        let ringInset = max(2, min(MonoLayoutMetrics.heroPortraitInnerRingInset, size * 0.08))
        let glyphSize = max(11, round(size * 0.36))

        ZStack {
            LinearGradient(
                colors: [
                    pair.primary.color.opacity(isDark ? 0.88 : 0.82),
                    pair.secondary.color.opacity(isDark ? 0.68 : 0.74),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            if size >= 36 {
                Circle()
                    .inset(by: ringInset)
                    .strokeBorder(Color.white.opacity(isDark ? 0.20 : 0.30), lineWidth: ChogumiControlMetrics.strokeHairlineWidth)
            }

            if glyph.isEmpty {
                Image(systemName: "person.fill")
                    .font(.system(size: glyphSize * 0.86, weight: .semibold, design: .default))
                    .foregroundStyle(Color.white.opacity(0.92))
            } else {
                Text(verbatim: glyph)
                    .font(.system(size: glyphSize, weight: .semibold, design: .default))
                    .foregroundStyle(Color.white.opacity(0.95))
            }
        }
        .frame(width: size, height: size)
        .clipShape(.circle)
        .overlay {
            Circle().strokeBorder(
                ChogumiColors.strokeSubtle,
                lineWidth: ChogumiControlMetrics.strokeBorderWidth
            )
        }
        .accessibilityHidden(true)
    }
}

// MARK: - 角色/人物列表跳转肖像预热缓存（首帧零闪烁过渡）

/// 从列表页跳转角色/人物详情时的轻量肖像提示，供 `MonoScreen` 首帧在 `getCharacter`/`getPerson` 尚在途时
/// 直接展示已解码的列表头像并同步预热高清 `/l/` 原图，彻底消除首字纹章闪屏。
public struct MonoPortraitHint: Sendable, Equatable, Hashable {
    public let portraitURL: String?
    public let name: String?

    public init(portraitURL: String?, name: String? = nil) {
        let normalizedURL = portraitURL?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedName = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.portraitURL = (normalizedURL?.isEmpty == false) ? normalizedURL : nil
        self.name = (normalizedName?.isEmpty == false) ? normalizedName : nil
    }
}

/// 线程安全有界 LRU 角色/人物肖像提示缓存，跨列表页与 `MonoScreen` 传递已知肖像 URL。
public final class MonoPortraitHintCache: Sendable {
    public static let shared = MonoPortraitHintCache(capacity: 256)

    private struct CacheKey: Hashable, Sendable {
        let type: MonoType
        let id: Int
    }

    private struct State: Sendable {
        let capacity: Int
        var entries: [CacheKey: MonoPortraitHint] = [:]
        var order: [CacheKey] = []

        mutating func record(_ hint: MonoPortraitHint, for key: CacheKey) {
            guard capacity > 0 else { return }
            let existing = entries[key]
            let merged = MonoPortraitHint(
                portraitURL: hint.portraitURL ?? existing?.portraitURL,
                name: hint.name ?? existing?.name
            )
            guard merged.portraitURL != nil || merged.name != nil else { return }
            entries[key] = merged
            order.removeAll { $0 == key }
            order.append(key)
            while order.count > capacity {
                let oldest = order.removeFirst()
                entries.removeValue(forKey: oldest)
            }
        }

        mutating func hint(for key: CacheKey) -> MonoPortraitHint? {
            guard let hit = entries[key] else { return nil }
            order.removeAll { $0 == key }
            order.append(key)
            return hit
        }

        mutating func clear() {
            entries.removeAll()
            order.removeAll()
        }
    }

    private let state: Mutex<State>

    public init(capacity: Int = 256) {
        self.state = Mutex(State(capacity: max(0, capacity)))
    }

    public func record(type: MonoType, id: Int, portraitURL: String?, name: String? = nil) {
        guard id > 0 else { return }
        let incoming = MonoPortraitHint(portraitURL: portraitURL, name: name)
        guard incoming.portraitURL != nil || incoming.name != nil else { return }
        state.withLock { $0.record(incoming, for: CacheKey(type: type, id: id)) }
    }

    public func hint(type: MonoType, id: Int) -> MonoPortraitHint? {
        guard id > 0 else { return nil }
        return state.withLock { $0.hint(for: CacheKey(type: type, id: id)) }
    }

    public func clear() {
        state.withLock { $0.clear() }
    }
}

/// 角色与人物统一正圆肖像组件：
/// - `rawURL` 非空时经 `MediaURLResolving.portraitURL` + `thumbnailURLs` 候选占位链与 `CachedAsyncImage` 加载（顶对齐裁圆以保留全身立绘面部），并可选按规范资源键异步提取 `CoverAmbientPalette`；
/// - 加载期尚无已缓存候选图时展示中性圆形占位（绝不先闪出彩色首字纹章再翻照片），仅在无立绘地址或加载实际失败且无缓存垫图时呈现 `MonoCircularCrestView` 双色正圆纹章。
public struct MonoCircularAvatarView: View {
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
    public let name: String
    public let seed: Int
    public let size: CGFloat
    public let quality: CoverQuality
    public let onPaletteResolved: ((CoverAmbientPalette) -> Void)?

    @Environment(\.chogumiMediaURLResolver) private var urlResolver
    @State private var pendingPaletteImage: PendingPaletteImage?

    public init(
        rawURL: String?,
        name: String,
        seed: Int = 0,
        size: CGFloat,
        quality: CoverQuality = .default,
        onPaletteResolved: ((CoverAmbientPalette) -> Void)? = nil
    ) {
        self.rawURL = rawURL
        self.name = name
        self.seed = seed
        self.size = max(1, size)
        self.quality = quality
        self.onPaletteResolved = onPaletteResolved
    }

    public var body: some View {
        let trimmed = rawURL?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty {
            MonoCircularCrestView(name: name, seed: seed, size: size)
        } else {
            let maxPx = max(64, Int(ceil(size * MonoLayoutMetrics.avatarPixelScale)))
            let targetURL = resolvedURL(for: trimmed)
            let canonicalKey = resolvedCanonicalKey(for: trimmed, targetURL: targetURL)
            let placeholders = urlResolver.thumbnailURLs(for: trimmed)

            CachedAsyncImage(
                url: targetURL,
                placeholderCandidates: placeholders,
                maxPixelSize: maxPx,
                onImageResolved: onPaletteResolved == nil ? nil : { decoded in
                    schedulePaletteExtraction(from: decoded, for: targetURL, canonicalKey: canonicalKey)
                }
            ) { image in
                image
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size, alignment: .top)
                    .clipped()
            } phasePlaceholder: { phase in
                switch phase {
                case .loading:
                    Circle()
                        .fill(ChogumiColors.skeletonFill)
                case .failed:
                    MonoCircularCrestView(name: name, seed: seed, size: size)
                }
            }
            .frame(width: size, height: size)
            .clipShape(.circle)
            .overlay {
                Circle().strokeBorder(
                    ChogumiColors.strokeSubtle,
                    lineWidth: ChogumiControlMetrics.strokeBorderWidth
                )
            }
            .task(id: PaletteTaskKey(targetURL: targetURL, requestToken: pendingPaletteImage?.token)) {
                guard let onPaletteResolved,
                      let pending = pendingPaletteImage,
                      pending.url == targetURL else {
                    return
                }
                let palette = await CoverAmbientPalette.extractAsync(
                    from: pending.cgImage,
                    cacheKey: pending.canonicalKey
                )
                guard !Task.isCancelled,
                      pending.url == resolvedURL(for: trimmed) else {
                    return
                }
                pendingPaletteImage = nil
                onPaletteResolved(palette)
            }
        }
    }

    private func resolvedURL(for raw: String) -> URL? {
        if let resolved = urlResolver.portraitURL(raw: raw, quality: quality) {
            return resolved
        }
        if let direct = URL(string: raw),
           let scheme = direct.scheme?.lowercased(),
           scheme == "https" || scheme == "http" {
            return direct
        }
        return nil
    }

    private func resolvedCanonicalKey(for raw: String, targetURL: URL?) -> String? {
        if let canonical = urlResolver.canonicalCoverKey(for: raw), !canonical.isEmpty {
            return canonical
        }
        return targetURL?.absoluteString
    }

    private func schedulePaletteExtraction(
        from decoded: DecodedImage,
        for targetURL: URL?,
        canonicalKey: String?
    ) {
        guard let onPaletteResolved, let cgImage = decoded.primaryCGImage else { return }
        if let cacheKey = canonicalKey, !cacheKey.isEmpty,
           let hit = CoverAmbientPaletteCache.shared.palette(forKey: cacheKey) {
            pendingPaletteImage = nil
            onPaletteResolved(hit)
            return
        }
        pendingPaletteImage = PendingPaletteImage(
            token: UUID(),
            url: targetURL,
            canonicalKey: canonicalKey,
            cgImage: cgImage
        )
    }
}

/// 角色/人物单肖像舞台顶部径向氛围背板：
/// 由肖像提取的 `CoverAmbientPalette` 在顶部生成克制径向光晕，挂载于滚动容器外层贴齐物理 `y = 0`，
/// 在静止、下拉及 `.refreshable` 悬停期间无缝消散融入深色 `#000000` 纯黑 / 浅色 `#F7F6F3` 画布。
public struct MonoAmbientStageBackdrop: View {
    public let palette: CoverAmbientPalette
    public let stageHeight: CGFloat

    @Environment(\.colorScheme) private var colorScheme

    public init(
        palette: CoverAmbientPalette,
        stageHeight: CGFloat = MonoLayoutMetrics.heroStageRadialHeight
    ) {
        self.palette = palette
        self.stageHeight = max(1, stageHeight)
    }

    public var body: some View {
        let isDark = colorScheme == .dark
        let crest = palette.crestColor(for: colorScheme)
        let seam = palette.seamColor(for: colorScheme)
        let resolvedHeight = stageHeight

        ZStack(alignment: .top) {
            LinearGradient(
                stops: [
                    .init(color: crest.opacity(isDark ? 0.36 : 0.48), location: 0.00),
                    .init(color: seam.opacity(isDark ? 0.22 : 0.30), location: 0.42),
                    .init(color: seam.opacity(isDark ? 0.06 : 0.09), location: 0.76),
                    .init(color: .clear, location: 0.96),
                    .init(color: .clear, location: 1.00),
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            RadialGradient(
                stops: [
                    .init(color: crest.opacity(isDark ? 0.46 : 0.54), location: 0.00),
                    .init(color: seam.opacity(isDark ? 0.22 : 0.28), location: 0.48),
                    .init(color: seam.opacity(isDark ? 0.05 : 0.07), location: 0.78),
                    .init(color: .clear, location: 1.00),
                ],
                center: UnitPoint(x: 0.5, y: 0.36),
                startRadius: 4,
                endRadius: resolvedHeight * 0.62
            )
        }
        .frame(maxWidth: .infinity)
        .frame(height: resolvedHeight)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
