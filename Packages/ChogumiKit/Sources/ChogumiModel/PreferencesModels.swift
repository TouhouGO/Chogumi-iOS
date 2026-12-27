import Foundation

/// 外观明暗模式；`fixedDark` 为 `nil` 表示跟随系统。
public enum ThemeMode: String, Codable, Sendable, Equatable, Hashable, CaseIterable {
    case followSystem = "FOLLOW_SYSTEM"
    case light = "LIGHT"
    case dark = "DARK"

    public var fixedDark: Bool? {
        switch self {
        case .followSystem: nil
        case .light: false
        case .dark: true
        }
    }
}

/// 10 套精选主题配色方案：浅色维持暖中性纸面，深色严格维持纯黑画布，配色个性收口在主强调色与关键交互态。
public enum ThemePreset: String, Codable, Sendable, Equatable, Hashable, CaseIterable {
    case cobalt = "COBALT"
    case mono = "MONO"
    case ink = "INK"
    case cinnabar = "CINNABAR"
    case fuchsia = "FUCHSIA"
    case violet = "VIOLET"
    case indigo = "INDIGO"
    case peacock = "PEACOCK"
    case pine = "PINE"
    case mocha = "MOCHA"

    public static let `default`: ThemePreset = .cobalt
}

/// 桌面应用图标（默认粉色樱花为主图标，其余 4 套通过系统备用图标切换，以系统实际生效态为唯一真源）。
public enum AppIcon: String, Codable, Sendable, Equatable, Hashable, CaseIterable, Identifiable {
    case sakuraPink = "SAKURA_PINK"
    case sakuraRainbow = "SAKURA_RAINBOW"
    case tvNavy = "TV_NAVY"
    case tvPink = "TV_PINK"
    case tvOnPink = "TV_ON_PINK"

    public var id: String { rawValue }

    /// 主图标（对应系统默认图标，无备用图标名）。
    public static let `default`: AppIcon = .sakuraPink
}

/// 设置一级菜单的核心分类（名称直接说明内容，无语义重叠）。
public enum SettingsSection: String, Sendable, Equatable, Hashable, CaseIterable, Identifiable {
    case appearance
    case homeAndProgress
    case ratingsAndCommunity
    case contentFilter
    case notifications

    public var id: String { rawValue }

    /// 按登录态筛选设置根页应展示的一级分类：「通知」依赖登录账号，未登录时隐藏。
    public static func visibleCases(isAuthenticated: Bool) -> [SettingsSection] {
        if isAuthenticated {
            return allCases
        }
        return allCases.filter { $0 != .notifications }
    }
}

/// 设置「内容过滤」中 NSFW 开关的四态模型（对齐服务端 `/p1/privacy` 真源，严禁在拿不准时伪装成已关闭）：
/// - `loggedOut`：未登录，禁用；
/// - `unavailable`：已登录但缓存为空（加载中或加载失败），禁用并在失败时提供重试；
/// - `locked`：已登录但服务端明确限制当前账号修改 NSFW 偏好，显示真实值并禁用；
/// - `editable`：已登录且可修改，切拨即写服务端（`isPending` 期间禁用防并发连点）。
public enum NsfwSwitchState: Sendable, Equatable {
    case loggedOut
    case unavailable(isLoading: Bool, failure: Failure? = nil)
    case locked(NsfwPreference)
    case editable(NsfwPreference, isPending: Bool = false)

    public var isChecked: Bool {
        switch self {
        case .locked(let pref), .editable(let pref, _):
            pref.allowNsfw
        case .loggedOut, .unavailable:
            false
        }
    }

    public var isEnabled: Bool {
        if case .editable(_, let isPending) = self {
            return !isPending
        }
        return false
    }

    public var isPending: Bool {
        if case .editable(_, let pending) = self {
            return pending
        }
        return false
    }

    public static func from(_ preference: NsfwPreference) -> NsfwSwitchState {
        preference.canSetNsfwSubject ? .editable(preference) : .locked(preference)
    }
}

/// 体验模式：完整 / 专注（屏蔽社区，仅保留记录与追番）。
/// 具体功能可见性由 `appFeatures(...)` 唯一派生，界面不得直接判断模式。
public enum ExperienceMode: String, Codable, Sendable, Equatable, Hashable, CaseIterable {
    case full = "FULL"
    case focus = "FOCUS"
}

/// 全应用唯一的功能可见性快照（由 `appFeatures(...)` 派生，界面仅读取布尔值）。
public struct AppFeatures: Sendable, Equatable, Hashable {
    public let community: Bool
    public let publicRatings: Bool
    public let coverScores: Bool
    public let friendMarks: Bool
    public let dollars: Bool

    public init(
        community: Bool,
        publicRatings: Bool,
        coverScores: Bool,
        friendMarks: Bool,
        dollars: Bool = false
    ) {
        self.community = community
        self.publicRatings = publicRatings
        self.coverScores = coverScores
        self.friendMarks = friendMarks
        self.dollars = dollars
    }
}

/// 体验模式与四项开关 → 功能可见性的全仓唯一判定函数。
public func appFeatures(
    mode: ExperienceMode,
    showPublicRatings: Bool,
    showCoverScores: Bool,
    showFriendMarks: Bool,
    showDollars: Bool = false
) -> AppFeatures {
    let community = mode == .full
    return AppFeatures(
        community: community,
        publicRatings: showPublicRatings,
        coverScores: showPublicRatings && showCoverScores,
        friendMarks: community && showFriendMarks,
        dollars: community && showDollars
    )
}

/// 作品封面画质档位（仅影响作品封面，不影响角色/人物/头像）。
public enum CoverQuality: String, Codable, Sendable, Equatable, Hashable, CaseIterable {
    case auto = "AUTO"
    case large = "LARGE"
    case original = "ORIGINAL"

    public static let `default`: CoverQuality = .auto
}

/// 帖子与楼层正文的阅读字号档位。
public enum ReadingTextSize: String, Codable, Sendable, Equatable, Hashable, CaseIterable {
    case small = "SMALL"
    case standard = "STANDARD"
    case large = "LARGE"

    public static let `default`: ReadingTextSize = .standard
}

/// 首页「待看」展示条数可选档位与默认值唯一声明。
public enum ToWatchLimit {
    public static let options: [Int] = [5, 8, 12, 16]
    public static let `default`: Int = 8

    public static func coerceOr(_ value: Int?) -> Int {
        guard let value, options.contains(value) else { return `default` }
        return value
    }
}
