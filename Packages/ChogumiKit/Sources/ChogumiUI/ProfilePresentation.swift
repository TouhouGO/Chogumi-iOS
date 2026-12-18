import ChogumiModel
import CoreGraphics
import Foundation
import SwiftUI

// MARK: - 个人主页与归档几何常量表（4pt 网格）

public enum ProfileLayoutMetrics {
    public nonisolated static let heroAvatarSize: CGFloat = 92
    public nonisolated static let inlineInfoButtonSide: CGFloat = 26
    public nonisolated static let backplateHorizontalInset: CGFloat = 14
    public nonisolated static let backplateBottomInset: CGFloat = 14
    public nonisolated static let backplateTopCornerRadius: CGFloat = 28
    public nonisolated static let backplateBottomMinCornerRadius: CGFloat = 24
    public nonisolated static let ambientBackdropCoverageRatio: CGFloat = 0.68
    public nonisolated static let shortcutTileRadius: CGFloat = 16
    public nonisolated static let shortcutTileMinHeight: CGFloat = 58
    public nonisolated static let shortcutTileIconHeight: CGFloat = 18
    public nonisolated static let monolithMinHeight: CGFloat = 280
    public nonisolated static let monolithInnerPadding: CGFloat = 20
    public nonisolated static let monolithChevronDiameter: CGFloat = 30
    public nonisolated static let collageGap: CGFloat = 3
    public nonisolated static let collageCellTargetWidth: CGFloat = 78
    public nonisolated static let collageMinColumns: Int = 4
    public nonisolated static let collageMaxPartialRows: Int = 4
    public nonisolated static let coverAspectRatio: CGFloat = 3.0 / 4.0
    public nonisolated static let shelfGridColumnCount: Int = 3
    public nonisolated static let collectionListPosterSize = CGSize(width: 56, height: 75)
    public nonisolated static let collectionListPosterCornerRadius: CGFloat = ChogumiRadius.sm
    public nonisolated static let collectionListCommentFoldLineLimit: Int = 3
    public nonisolated static let collectionListMaxTags: Int = 3
    public nonisolated static let navSegmentedWidth: CGFloat = 176
    public nonisolated static let avatarUploadMaxEdgePx: Int = 600
    public nonisolated static let compactViewportScrollThreshold: CGFloat = 620
}

// MARK: - 方案 B 液态玻璃捷径磁贴与收藏域

/// 个人主页上半屏液态玻璃捷径入口（方案 B：点击原生推入独立二级页，不设页内 Tab）。
public enum ProfileShortcutKind: String, CaseIterable, Hashable, Identifiable, Sendable {
    case collections
    case timeline
    case friends
    case blogs
    case indexes
    case mono

    public nonisolated var id: Self { self }

    public nonisolated var title: String {
        switch self {
        case .collections: "收藏"
        case .timeline: "动态"
        case .friends: "好友"
        case .blogs: "日志"
        case .indexes: "目录"
        case .mono: "角色"
        }
    }

    public nonisolated var systemImage: String {
        switch self {
        case .collections: "square.grid.2x2"
        case .timeline: "clock.arrow.circlepath"
        case .friends: "person.2"
        case .blogs: "doc.text"
        case .indexes: "folder"
        case .mono: "person.crop.rectangle.stack"
        }
    }

    /// 完整模式下展示 5 枚核心社区+档案磁贴；专注模式下自动隐藏「好友 / 日志」并补入「角色」，保持 4 枚对称排布。
    public nonisolated static func visibleShortcuts(for features: AppFeatures) -> [ProfileShortcutKind] {
        if features.community {
            return [.collections, .timeline, .friends, .blogs, .indexes]
        }
        return [.collections, .timeline, .indexes, .mono]
    }
}

/// 收藏页（`UserCollectionsScreen`）顶栏域选择器项：覆盖 5 类作品与角色/人物。
public enum ProfileShelfDomain: Hashable, Identifiable, Sendable {
    case subject(SubjectType)
    case character
    case person

    public nonisolated var id: String {
        switch self {
        case .subject(let type): "subject:\(type.rawValue)"
        case .character: "character"
        case .person: "person"
        }
    }

    public nonisolated static var allDomains: [ProfileShelfDomain] {
        SubjectType.contentDomains.map { .subject($0) } + [.character, .person]
    }

    public nonisolated var isMono: Bool {
        switch self {
        case .subject: false
        case .character, .person: true
        }
    }

    public nonisolated var subjectType: SubjectType? {
        if case .subject(let type) = self {
            return type
        }
        return nil
    }

    public nonisolated var label: String {
        switch self {
        case .subject(let type):
            type.displayName
        case .character:
            "角色"
        case .person:
            "人物"
        }
    }

    public nonisolated var systemImage: String {
        switch self {
        case .subject(let type):
            type.symbolName
        case .character:
            "person.crop.rectangle"
        case .person:
            "person.2"
        }
    }

    public nonisolated func count(in user: UserBo?) -> Int {
        guard let user else { return 0 }
        switch self {
        case .subject(let type):
            return user.count(of: type)
        case .character:
            return user.characterCount
        case .person:
            return user.personCount
        }
    }
}

/// 收藏页（`UserCollectionsScreen`）作品域的视图模式：默认 3 列纯海报网格，支持切换至 `56×75pt` 紧凑无框编辑列表。
public enum UserCollectionsViewMode: String, CaseIterable, Hashable, Identifiable, Sendable {
    case grid
    case list

    public nonisolated static let storageKey = "chogumi.profile.collections.viewMode"

    public nonisolated var id: Self { self }

    public nonisolated var toggled: UserCollectionsViewMode {
        switch self {
        case .grid: .list
        case .list: .grid
        }
    }

    public nonisolated var toggleSymbolName: String {
        switch self {
        case .grid: "list.bullet"
        case .list: "square.grid.2x2"
        }
    }

    public nonisolated var toggleAccessibilityLabel: String {
        switch self {
        case .grid: "切换为列表视图"
        case .list: "切换为网格视图"
        }
    }

    public nonisolated var wireframeStyle: EmptyWireframeView.WireframeStyle {
        switch self {
        case .grid: .grid
        case .list: .list
        }
    }
}

/// 展开态属于该作品的这一条短评。变更随数据源清理，不能依赖懒加载行仍在屏幕上。
public struct UserCollectionCommentExpansion: Equatable, Sendable {
    private var expanded: [Int: String] = [:]

    public init() {}

    public func isExpanded(_ item: UserCollectionBo) -> Bool {
        expanded[item.subjectId] == item.comment
    }

    public mutating func toggle(_ item: UserCollectionBo) {
        if isExpanded(item) {
            expanded.removeValue(forKey: item.subjectId)
        } else if UserCollectionListRowPresentation.normalizedComment(item.comment) != nil {
            expanded[item.subjectId] = item.comment
        }
    }

    public mutating func reconcile(with items: [UserCollectionBo]) {
        guard !expanded.isEmpty else { return }
        for item in items {
            if let text = expanded[item.subjectId], text != item.comment {
                expanded.removeValue(forKey: item.subjectId)
            }
        }
    }
}

/// 收藏列表短评实测排版几何快照（绑定文本、展开态、Dynamic Type 字阶与可用宽度，避免跨状态错配比较）。
public struct UserCollectionCommentMeasurement: Sendable, Equatable, Hashable {
    public let text: String
    public let isExpanded: Bool
    public let dynamicTypeSize: DynamicTypeSize
    public let width: CGFloat
    public let height: CGFloat

    public nonisolated init(
        text: String,
        isExpanded: Bool,
        dynamicTypeSize: DynamicTypeSize,
        width: CGFloat,
        height: CGFloat
    ) {
        self.text = text
        self.isExpanded = isExpanded
        self.dynamicTypeSize = dynamicTypeSize
        self.width = width
        self.height = height
    }
}

/// 收藏页列表模式单行纯值投影（`56×75pt` 海报 + 标题/原名 + 底部齐平评分/日期/最多 3 个纯文本标签 + 下方全宽无框短评与实测高度折叠判定）。
public struct UserCollectionListRowPresentation: Sendable, Equatable, Hashable {
    public let subjectId: Int
    public let title: String
    public let originalTitle: String?
    public let ratingText: String?
    public let dateText: String?
    public let tags: [String]
    public let tagsText: String?
    public let comment: String?

    public nonisolated init(
        subjectId: Int,
        title: String,
        originalTitle: String?,
        ratingText: String?,
        dateText: String?,
        tags: [String],
        tagsText: String?,
        comment: String?
    ) {
        self.subjectId = subjectId
        self.title = title
        self.originalTitle = originalTitle
        self.ratingText = ratingText
        self.dateText = dateText
        self.tags = tags
        self.tagsText = tagsText
        self.comment = comment
    }

    nonisolated static func normalizedComment(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    public nonisolated static func project(
        _ item: UserCollectionBo,
        nowMillis: Int64,
        timeZone: TimeZone = BangumiSite.displayTimeZone
    ) -> UserCollectionListRowPresentation {
        let resolvedTitle: String = {
            if let display = item.subject?.displayName.trimmingCharacters(in: .whitespacesAndNewlines),
               !display.isEmpty {
                return display
            }
            return "#\(String(item.subjectId))"
        }()

        let resolvedOriginal: String? = {
            guard let raw = item.subject?.name.trimmingCharacters(in: .whitespacesAndNewlines),
                  !raw.isEmpty,
                  raw != resolvedTitle else {
                return nil
            }
            return raw
        }()

        let ratingText: String? = item.rate > 0 ? "★ \(String(item.rate))" : nil
        let formattedDate = item.updatedAtMillis > 0
            ? ChogumiTextFormatting.tabularRelativeTimeText(
                millis: item.updatedAtMillis,
                nowMillis: nowMillis,
                timeZone: timeZone
            )
            : ""
        let dateText = formattedDate.isEmpty ? nil : formattedDate

        let cleanTags = Array(
            item.tags
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .prefix(ProfileLayoutMetrics.collectionListMaxTags)
        )
        let tagsText = cleanTags.isEmpty ? nil : cleanTags.joined(separator: " ")

        return UserCollectionListRowPresentation(
            subjectId: item.subjectId,
            title: resolvedTitle,
            originalTitle: resolvedOriginal,
            ratingText: ratingText,
            dateText: dateText,
            tags: cleanTags,
            tagsText: tagsText,
            comment: normalizedComment(item.comment)
        )
    }

    /// 结合全局 `showListComments` 偏好返回当前行应展示的短评正文（关闭或无短评时返回 `nil`，零空占位）。
    public nonisolated static func displayedComment(
        from row: UserCollectionListRowPresentation,
        showListComments: Bool
    ) -> String? {
        showListComments ? row.comment : nil
    }

    /// 按实测折叠态与完整态排版高度（同文本、同 Dynamic Type 字阶、同可用宽度）决定是否展示「展开 / 收起」，
    /// 复用全应用唯一判定 `CollapsibleTextBlock.isTruncatable`，杜绝大字号或窄屏下出现不可展开的截断。
    public nonisolated static func showsCommentFoldToggle(
        text: String,
        isExpanded: Bool,
        dynamicTypeSize: DynamicTypeSize,
        collapsed: UserCollectionCommentMeasurement?,
        full: UserCollectionCommentMeasurement?
    ) -> Bool {
        if isExpanded {
            return true
        }
        guard let collapsed,
              let full,
              collapsed.text == text,
              full.text == text,
              collapsed.dynamicTypeSize == dynamicTypeSize,
              full.dynamicTypeSize == dynamicTypeSize,
              collapsed.width.isFinite,
              full.width.isFinite,
              collapsed.width > 0,
              full.width > 0,
              abs(collapsed.width - full.width) <= 1 else {
            return false
        }
        return CollapsibleTextBlock.isTruncatable(
            isExpanded: false,
            collapsedHeight: collapsed.height,
            fullHeight: full.height
        )
    }
}

// MARK: - 归档页顶栏原生二元液态玻璃分段枚举

public enum UserIndexesSegment: String, CaseIterable, Hashable, Identifiable, Sendable {
    case created
    case collected

    public nonisolated var id: Self { self }

    public nonisolated var title: String {
        switch self {
        case .created: "创建的"
        case .collected: "收藏的"
        }
    }
}

public enum UserMonoSegment: String, CaseIterable, Hashable, Identifiable, Sendable {
    case character
    case person

    public nonisolated var id: Self { self }

    public nonisolated var title: String {
        switch self {
        case .character: "角色"
        case .person: "人物"
        }
    }
}

public enum UserFriendsSegment: String, CaseIterable, Hashable, Identifiable, Sendable {
    case following
    case followers

    public nonisolated var id: Self { self }

    public nonisolated func title(isSelf: Bool) -> String {
        switch self {
        case .following: isSelf ? "我关注的" : "关注"
        case .followers: isSelf ? "关注我的" : "粉丝"
        }
    }
}

// MARK: - 身份投影与社交状态机

public struct ProfileIdentityPresentation: Sendable, Equatable {
    public let displayName: String
    public let handleText: String
    public let sign: String
    public let bio: String
    public let joinedDateText: String?
    public let location: String
    public let siteDisplay: String
    public let siteURL: URL?
    public let hasInfoSheetContent: Bool

    public nonisolated static func project(
        user: UserBo,
        timeZone: TimeZone = BangumiSite.displayTimeZone
    ) -> ProfileIdentityPresentation {
        let trimmedSign = user.sign.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedBio = user.bio.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedLocation = user.location.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedSite = user.site.trimmingCharacters(in: .whitespacesAndNewlines)
        let joinedText = formatJoinedDate(millis: user.joinedAtMillis, timeZone: timeZone)
        let resolvedSiteURL = normalizeExternalSiteURL(trimmedSite)
        let handle = user.username.trimmingCharacters(in: .whitespacesAndNewlines)
        let handleText = handle.isEmpty ? "#\(String(user.id))" : "@\(handle)"
        let hasInfo = !trimmedBio.isEmpty
            || joinedText != nil
            || !trimmedLocation.isEmpty
            || !trimmedSite.isEmpty

        return ProfileIdentityPresentation(
            displayName: user.displayName,
            handleText: handleText,
            sign: trimmedSign,
            bio: trimmedBio,
            joinedDateText: joinedText,
            location: trimmedLocation,
            siteDisplay: trimmedSite,
            siteURL: resolvedSiteURL,
            hasInfoSheetContent: hasInfo
        )
    }

    public nonisolated static func formatJoinedDate(
        millis: Int64,
        timeZone: TimeZone = BangumiSite.displayTimeZone
    ) -> String? {
        guard millis > 0 else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let date = Date(timeIntervalSince1970: TimeInterval(millis) / 1000.0)
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        guard let year = comps.year, let month = comps.month, let day = comps.day else { return nil }
        return "\(String(year)) 年 \(String(month)) 月 \(String(day)) 日"
    }

    private nonisolated static func normalizeExternalSiteURL(_ raw: String) -> URL? {
        guard !raw.isEmpty else { return nil }
        if let url = URL(string: raw),
           let scheme = url.scheme?.lowercased(),
           scheme == "https" || scheme == "http" {
            return url
        }
        if !raw.contains("://"),
           let prefixed = URL(string: "https://\(raw)"),
           prefixed.host != nil {
            return prefixed
        }
        return nil
    }
}

/// 针对他人的好友/绝交写操作单一状态源（复用安卓 `ProfileViewModel` 乐观更新 + 写世代防覆盖状态机）。
public struct ProfileSocialOpsState: Sendable, Equatable {
    public var isFriend: Bool?
    public var isBlocked: Bool
    public var isPending: Bool
    public var writeVersion: UInt64

    public nonisolated init(
        isFriend: Bool? = nil,
        isBlocked: Bool = false,
        isPending: Bool = false,
        writeVersion: UInt64 = 0
    ) {
        self.isFriend = isFriend
        self.isBlocked = isBlocked
        self.isPending = isPending
        self.writeVersion = writeVersion
    }

    /// 他人主页社交入口可见性仅按本人/社区开关决定；未登录游客仍展示入口，点按时统一经 `LoginGate` 导向登录。
    public nonisolated static func showsOtherSocialControls(
        isSelf: Bool,
        features: AppFeatures
    ) -> Bool {
        !isSelf && features.community
    }

    public nonisolated mutating func beginWrite() -> UInt64 {
        isPending = true
        writeVersion &+= 1
        return writeVersion
    }

    public nonisolated mutating func completeWrite(version: UInt64) {
        guard version == writeVersion else { return }
        isPending = false
    }
}

// MARK: - 举报原因界面文案扩展（领域枚举值定义于 ChogumiModel.UserReportReason）

public extension UserReportReason {
    nonisolated var label: String {
        switch self {
        case .abuse: "辱骂、人身攻击"
        case .spam: "灌水、垃圾信息"
        case .political: "政治敏感"
        case .illegal: "违法信息"
        case .privacy: "隐私泄露"
        case .cheatScore: "涉嫌刷分"
        case .flame: "引战"
        case .advertisement: "广告"
        case .spoiler: "剧透未隐藏"
        case .other: "其他"
        }
    }
}

// MARK: - 生涯大卡视图态与文案扩展（称号判定与画像推导收口于 ChogumiModel.CareerPortrait）

public extension CareerPersonaTrait {
    nonisolated var prefixLabel: String {
        switch self {
        case .newcomer: "刚入场的"
        case .strict: "挑剔的"
        case .even: "随和的"
        case .lenient: "心软的"
        }
    }
}

public enum CareerCardContent: Sendable, Equatable {
    case loading
    case unavailable(Failure)
    case empty
    case ready(portrait: CareerPortrait, openType: SubjectType)
}

public enum CareerCardPresentation {
    public nonisolated static func rankedLadders(
        from counts: [SubjectType: [CollectionType: Int]]
    ) -> [(type: SubjectType, ladder: StatusLadder)] {
        CareerPortrait.rankedLadders(from: counts)
    }

    public nonisolated static func mainType(
        from counts: [SubjectType: [CollectionType: Int]]
    ) -> SubjectType? {
        CareerPortrait.mainType(from: counts)
    }

    /// 生涯卡视图态投影（业务画像与称号推导委托 `ChogumiModel.CareerPortrait.derive`）：
    /// - 本人直接读取 `LocalCareerStatistics` 输出的 `CareerStatistics`；
    /// - 他人先由 `/p1/users/{u}` 的 `subjectStats` 秒出各类计数与首屏封面拼图，再随后台汇总补全均分、称号与最爱题材；
    /// - 关闭 `publicRatings` 时绝不暴露 `publicGap` 与大众对比形容词。
    public nonisolated static func content(
        isSelf: Bool,
        ownStats: CareerStatistics?,
        ownSyncFailure: Failure? = nil,
        serverCounts: Load<[SubjectType: [CollectionType: Int]]>,
        otherOverall: CollectionStatistics?,
        otherByType: [SubjectType: CollectionStatistics],
        otherCovers: [SubjectBo],
        publicRatings: Bool
    ) -> CareerCardContent {
        let counts: [SubjectType: [CollectionType: Int]]
        let overall: CollectionStatistics
        let byType: [SubjectType: CollectionStatistics]
        let covers: [SubjectBo]

        if isSelf {
            guard let ownStats else {
                if let ownSyncFailure {
                    return .unavailable(ownSyncFailure)
                }
                return .loading
            }
            counts = ownStats.byType.mapValues(\.statusCounts)
            overall = ownStats.overall
            byType = ownStats.byType
            covers = ownStats.overall.coverPicks
        } else {
            switch serverCounts {
            case .pending:
                return .loading
            case .failed(let failure):
                return .unavailable(failure)
            case .ready(let value, _):
                counts = value
            }
            let hasAny = SubjectType.contentDomains.contains { StatusLadder.of(counts[$0] ?? [:]).total > 0 }
            guard hasAny else { return .empty }
            overall = otherOverall ?? CollectionStatistics()
            byType = otherOverall == nil ? [:] : otherByType
            covers = otherCovers
        }

        guard let derived = CareerPortrait.derive(
            counts: counts,
            overall: overall,
            byType: byType,
            covers: covers,
            publicRatings: publicRatings
        ) else {
            return .empty
        }
        return .ready(portrait: derived.portrait, openType: derived.openType)
    }

    public nonisolated static func personaText(_ persona: CareerPersona) -> String {
        let noun: String = if let genre = persona.genre, !genre.isEmpty {
            switch persona.type {
            case .book: "\(genre)书虫"
            case .game: "\(genre)玩家"
            case .music: "\(genre)乐迷"
            case .real: "\(genre)剧迷"
            case .anime, .unknown: "\(genre)迷"
            }
        } else {
            switch persona.type {
            case .book: "书虫"
            case .game: "玩家"
            case .music: "乐迷"
            case .real: "剧迷"
            case .anime, .unknown: "动画迷"
            }
        }
        guard let trait = persona.trait else { return noun }
        return "\(trait.prefixLabel)\(noun)"
    }

    public nonisolated static func averageCaption(publicGap: Double?) -> String {
        guard let publicGap else { return "均分" }
        switch TasteLean.of(gap: publicGap) {
        case .stricter:
            return "均分，比大众严 \(formatScore(abs(publicGap)))"
        case .same:
            return "均分，与大众一致"
        case .lenient:
            return "均分，比大众宽 \(formatScore(abs(publicGap)))"
        }
    }

    public nonisolated static func formatScore(_ value: Double) -> String {
        String(format: "%.1f", value)
    }

    public nonisolated static func formatInteger(_ value: Int) -> String {
        value.formatted(.number.grouping(.automatic))
    }
}

// MARK: - 生涯卡 3:4 封面拼图几何算法（精确复刻安卓 `CareerCollage.kt`）

public struct CareerCollageCell: Sendable, Equatable, Hashable {
    public let x: CGFloat
    public let y: CGFloat
    public let width: CGFloat
    public let height: CGFloat

    public nonisolated init(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

public struct CareerCollage: Sendable, Equatable {
    public let cells: [CareerCollageCell]
    public let isFull: Bool

    public nonisolated init(cells: [CareerCollageCell], isFull: Bool) {
        self.cells = cells
        self.isFull = isFull
    }
}

public enum CareerCollageLayout {
    public nonisolated static func capacity(
        width: CGFloat,
        height: CGFloat,
        gap: CGFloat = ProfileLayoutMetrics.collageGap
    ) -> Int {
        guard width > 0, height > 0 else { return 0 }
        let grid = Grid.make(width: width, height: height, gap: gap)
        return grid.capacity
    }

    public nonisolated static func collage(
        count: Int,
        width: CGFloat,
        height: CGFloat,
        gap: CGFloat = ProfileLayoutMetrics.collageGap
    ) -> CareerCollage {
        guard count > 0, width > 0, height > 0 else {
            return CareerCollage(cells: [], isFull: false)
        }
        let grid = Grid.make(width: width, height: height, gap: gap)
        if count >= grid.capacity {
            return CareerCollage(cells: grid.cells(), isFull: true)
        }
        let maxRows = min(ProfileLayoutMetrics.collageMaxPartialRows, count)
        var best: RowSplit?
        for rows in 1...maxRows {
            let candidate = RowSplit.make(count: count, rows: rows, width: width, height: height, gap: gap)
            if let existing = best {
                if candidate.area > existing.area {
                    best = candidate
                }
            } else {
                best = candidate
            }
        }
        guard let best else {
            return CareerCollage(cells: [], isFull: false)
        }
        return CareerCollage(cells: best.cells(width: width, gap: gap), isFull: false)
    }

    private struct Grid {
        let columns: Int
        let rows: Int
        let cellWidth: CGFloat
        let cellHeight: CGFloat
        let gap: CGFloat

        nonisolated var capacity: Int {
            max(1, columns * rows - 3)
        }

        nonisolated func cells() -> [CareerCollageCell] {
            let hero = CareerCollageCell(
                x: 0,
                y: 0,
                width: cellWidth * 2 + gap,
                height: cellHeight * 2 + gap
            )
            var result: [CareerCollageCell] = [hero]
            for row in 0..<rows {
                for column in 0..<columns where !(row < 2 && column < 2) {
                    result.append(
                        CareerCollageCell(
                            x: CGFloat(column) * (cellWidth + gap),
                            y: CGFloat(row) * (cellHeight + gap),
                            width: cellWidth,
                            height: cellHeight
                        )
                    )
                }
            }
            return result
        }

        nonisolated static func make(width: CGFloat, height: CGFloat, gap: CGFloat) -> Grid {
            let ratio = ProfileLayoutMetrics.coverAspectRatio
            let columns = max(
                ProfileLayoutMetrics.collageMinColumns,
                Int((width / ProfileLayoutMetrics.collageCellTargetWidth).rounded())
            )
            let cellWidth = max(1, (width - gap * CGFloat(columns - 1)) / CGFloat(columns))
            let cellHeight = cellWidth / ratio
            let rows = max(2, Int(ceil((height + gap) / (cellHeight + gap))))
            return Grid(columns: columns, rows: rows, cellWidth: cellWidth, cellHeight: cellHeight, gap: gap)
        }
    }

    private struct RowSplit {
        let perRow: [Int]
        let naturalWidth: CGFloat
        let scale: CGFloat
        let area: Double

        nonisolated func cells(width: CGFloat, gap: CGFloat) -> [CareerCollageCell] {
            let ratio = ProfileLayoutMetrics.coverAspectRatio
            let shownWidth = min(naturalWidth, width)
            let left = max(0, width - shownWidth)
            var top: CGFloat = 0
            var result: [CareerCollageCell] = []
            for k in perRow {
                let cellWidth = max(1, (naturalWidth - gap * CGFloat(k - 1)) / CGFloat(k) * scale)
                let cellHeight = cellWidth / ratio
                for idx in 0..<k {
                    result.append(
                        CareerCollageCell(
                            x: left + CGFloat(idx) * (cellWidth + gap * scale),
                            y: top,
                            width: cellWidth,
                            height: cellHeight
                        )
                    )
                }
                top += cellHeight + gap * scale
            }
            return result
        }

        nonisolated static func make(
            count: Int,
            rows: Int,
            width: CGFloat,
            height: CGFloat,
            gap: CGFloat
        ) -> RowSplit {
            let ratio = Double(ProfileLayoutMetrics.coverAspectRatio)
            let perRow = (0..<rows).map { index in
                count / rows + (index < count % rows ? 1 : 0)
            }
            let slope = perRow.reduce(0.0) { $0 + 1.0 / Double($1) / ratio }
            let rowGaps = perRow.reduce(0.0) { $0 + Double(gap) * Double($1 - 1) / Double($1) / ratio }
            let naturalWidth = CGFloat(max(1.0, (Double(height) - Double(gap) * Double(rows - 1) + rowGaps) / max(slope, 0.0001)))
            let scale: CGFloat = naturalWidth > width ? (width / naturalWidth) : 1.0
            let area = perRow.reduce(0.0) { acc, k in
                let cellW = Double((naturalWidth - gap * CGFloat(k - 1)) / CGFloat(k) * scale)
                return acc + Double(k) * cellW * cellW / ratio
            }
            return RowSplit(perRow: perRow, naturalWidth: naturalWidth, scale: scale, area: area)
        }
    }
}

// MARK: - 个人时间线按日分组（复合并发单集 + 日期段头）

public struct UserTimelineDayGroup: Identifiable, Sendable, Equatable {
    public let id: String
    public let headerTitle: String
    public let entries: [TimelineDisplayGroup]

    public nonisolated init(id: String, headerTitle: String, entries: [TimelineDisplayGroup]) {
        self.id = id
        self.headerTitle = headerTitle
        self.entries = entries
    }
}

/// 将用户个人时间线先合并连续单集（复用 `mergeConsecutiveTimelineItems`），再按本地自然日分段。
public nonisolated func groupUserTimelineByDay(
    _ items: [TimelineItemBo],
    nowMillis: Int64,
    timeZone: TimeZone = BangumiSite.displayTimeZone
) -> [UserTimelineDayGroup] {
    let merged = mergeConsecutiveTimelineItems(items)
    guard !merged.isEmpty else { return [] }

    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone

    let nowDate = Date(timeIntervalSince1970: TimeInterval(nowMillis) / 1000.0)
    let nowStart = calendar.startOfDay(for: nowDate)
    let nowYear = calendar.component(.year, from: nowDate)

    var groups: [UserTimelineDayGroup] = []
    var currentKey: String?
    var currentTitle = ""
    var currentEntries: [TimelineDisplayGroup] = []

    for entry in merged {
        let millis = entry.anchor.createdAtMillis
        let date = Date(timeIntervalSince1970: TimeInterval(millis) / 1000.0)
        let dayStart = calendar.startOfDay(for: date)
        let comps = calendar.dateComponents([.year, .month, .day], from: dayStart)
        let year = comps.year ?? nowYear
        let month = comps.month ?? 1
        let day = comps.day ?? 1
        let key = "\(String(year))-\(String(month))-\(String(day))"

        let title: String
        let dayDiff = calendar.dateComponents([.day], from: dayStart, to: nowStart).day ?? 0
        if millis <= 0 {
            title = "更早"
        } else if dayDiff == 0 {
            title = "今天"
        } else if dayDiff == 1 {
            title = "昨天"
        } else if year == nowYear {
            title = "\(String(month)) 月 \(String(day)) 日"
        } else {
            title = "\(String(year)) 年 \(String(month)) 月 \(String(day)) 日"
        }

        if key == currentKey {
            currentEntries.append(entry)
        } else {
            if let existingKey = currentKey, !currentEntries.isEmpty {
                groups.append(UserTimelineDayGroup(id: existingKey, headerTitle: currentTitle, entries: currentEntries))
            }
            currentKey = key
            currentTitle = title
            currentEntries = [entry]
        }
    }

    if let existingKey = currentKey, !currentEntries.isEmpty {
        groups.append(UserTimelineDayGroup(id: existingKey, headerTitle: currentTitle, entries: currentEntries))
    }

    return groups
}
