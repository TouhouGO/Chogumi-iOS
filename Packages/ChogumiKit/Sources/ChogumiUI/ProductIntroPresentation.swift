import ChogumiModel
import CoreGraphics
import CoreText
import Foundation
import SwiftUI
import Synchronization

// MARK: - 阶段与显示策略

/// 登录覆层完整阶段状态：首次打开游客先经历 6 页动态产品介绍与落墙交接，停稳后 100% 落入现有 `LoginScreen`。
public enum LoginStagePhase: Equatable, Hashable, Sendable {
    case intro(page: Int)
    case landing
    case login
}

/// 触发「已看过首次产品介绍」持久化的事件来源。
public enum ProductIntroSeenTrigger: Equatable, Sendable {
    case landingCompleted
    case authenticated
    case interrupted
}

/// 首次产品介绍的显示门控、持久化时机、时长与手势阈值纯策略（单一真源，可跨平台确定性单测）。
public enum ProductIntroPolicy {
    /// 当前介绍版本号；需要再次向老用户展示全新版本介绍时递增。
    public static let currentVersion: Int = 1

    /// 介绍页总数（00 开场 / 01 键帽 / 02 一周天际线 / 03 探索模板 / 04 同一集 / 05 叶序星图）。
    public static let pageCount: Int = 6

    /// 各页自动播放停留时长（秒，设计决定）。
    public static let pageDurations: [TimeInterval] = [7.4, 5.2, 5.2, 6.8, 5.6, 5.6]

    /// 原型参考画布与舞台基准尺寸（工程中按实际安全区与舞台尺寸等比换算）。
    public static let referenceCanvasSize = CGSize(width: 440, height: 956)
    public static let referenceStageHeight: CGFloat = 640

    /// 1:1 滑动翻页提交阈值（位移 70pt 或速度 350pt/s ≈ 0.35pt/ms）。
    public static let swipeCommitDistance: CGFloat = 70
    public static let swipeCommitVelocityPtPerSecond: CGFloat = 350
    public static let firstPageRubberBandFactor: CGFloat = 0.30
    public static let swipeOpacityFadeDistance: CGFloat = 360

    /// 落墙动画完整停稳时长（秒，设计决定）。
    public static let landingSettleDuration: TimeInterval = 2.0
    public static let reducedLandingSettleDuration: TimeInterval = 0.25

    /// 仅当会话已确认为游客态（非 `.initializing`、非 `.authenticated`、非 `.initializationError`）且未看过当前版本时展示。
    public static func shouldShowIntro(
        sessionState: SessionState,
        seenVersion: Int,
        currentVersion: Int = currentVersion
    ) -> Bool {
        sessionState == .unauthenticated && seenVersion < currentVersion
    }

    /// 仅落墙停稳或登录成功时写入已看过版本；中途杀进程或离开不写入，下次冷启动重播。
    public static func shouldPersistSeen(for trigger: ProductIntroSeenTrigger) -> Bool {
        switch trigger {
        case .landingCompleted, .authenticated:
            true
        case .interrupted:
            false
        }
    }

    /// 返回指定页停留时长（越界安全回退）。
    public static func duration(forPage page: Int) -> TimeInterval {
        guard pageDurations.indices.contains(page) else { return 5.2 }
        return pageDurations[page]
    }
}

/// 启动期产品介绍评估与已登录自动标记单次门控：
/// - 防止偏好落盘失败回滚重新触发 `applyPreferencesSnapshot` 时，对未看过版本号的已登录用户陷入无限重试与连环报错；
/// - 保证游客冷启仅评估一次，后续登出不重播首次介绍；显式标记已看过后同步封锁同会话自动补写。
public struct ProductIntroLaunchGate: Equatable, Sendable {
    public enum Decision: Equatable, Sendable {
        case none
        case showIntro
        case markSeen
    }

    public private(set) var hasEvaluatedLaunch = false
    public private(set) var hasAttemptedAuthenticatedMark = false

    public init() {}

    public mutating func recordExplicitMarkAttempt() {
        hasAttemptedAuthenticatedMark = true
    }

    public mutating func evaluate(
        sessionState: SessionState,
        seenVersion: Int,
        currentVersion: Int = ProductIntroPolicy.currentVersion
    ) -> Decision {
        guard sessionState != .initializing else { return .none }
        if case .authenticated = sessionState {
            hasEvaluatedLaunch = true
            if !hasAttemptedAuthenticatedMark, seenVersion < currentVersion {
                hasAttemptedAuthenticatedMark = true
                return .markSeen
            }
            return .none
        }
        guard !hasEvaluatedLaunch else { return .none }
        hasEvaluatedLaunch = true
        if ProductIntroPolicy.shouldShowIntro(
            sessionState: sessionState,
            seenVersion: seenVersion,
            currentVersion: currentVersion
        ) {
            return .showIntro
        }
        return .none
    }
}

// MARK: - 集中文案（唯一真源）

/// 首次产品介绍的全部用户可见文案集中定义，禁止散落在各子视图里。
public enum ProductIntroCopy {
    public struct PageHeadline: Equatable, Hashable, Sendable {
        public let line1: String
        public let line2: String

        public init(line1: String, line2: String) {
            self.line1 = line1
            self.line2 = line2
        }

        public var spokenText: String {
            "\(line1)，\(line2)"
        }
    }

    public static let headlines: [PageHeadline] = [
        PageHeadline(line1: "把 bgm.tv", line2: "还给作品本身"),
        PageHeadline(line1: "记进度", line2: "不该像填表"),
        PageHeadline(line1: "一周七天", line2: "每天都有盼头"),
        PageHeadline(line1: "没有猜你喜欢", line2: "版面全由你排"),
        PageHeadline(line1: "片尾曲响起", line2: "讨论才刚开始"),
        PageHeadline(line1: "记录本身很轻", line2: "攒久了就有分量"),
    ]

    public static func headline(forPage page: Int) -> PageHeadline {
        let clamped = min(max(page, 0), headlines.count - 1)
        return headlines[clamped]
    }

    // 顶栏与底栏控件
    public static let continueTitle = "继续"
    public static let skipTitle = "跳过"
    public static let nextPageAccessibilityAction = "下一页"
    public static let previousPageAccessibilityAction = "上一页"

    // 开场字标
    public static let wordmarkPrefix = "Chogum"
    public static let dotlessI = "\u{0131}"
    public static let wordmarkFull = "Chogumi"
    public static let wordmarkSubtitle = "bgm.tv"

    // 02 一周天际线
    public static let todayLabel = "今天"
    public static let weekdayLabels: [String] = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]

    // 03 探索页真实模板
    public static let exploreModuleTitle = "本季新番"
    public static let exploreAllTitle = "全部"
    public static let exploreTemplateNames: [String] = [
        "海报行",
        "双排海报墙",
        "斜瀑宽卡",
        "叠层方卡",
        "榜单策展卡",
        "海报拼贴墙",
    ]
    public static let exploreCascadeCardLabel = "治愈系"
    public static let exploreStackedCardLabels: [String] = ["奇幻", "校园"]
    public static let exploreRankingLaurelTitle = "本季榜单"

    // 04 同一集
    public static let episodeBadgeText = "EP 07"
    public static let episodeShortComments: [String] = [
        "这一话神了",
        "作画炸裂",
        "等下周等到心慌",
    ]
    /// 对应 `commonReactions` 中的 `tv/23` (`bgm46`=62)、`tv/44` (`bgm67`=0)、`tv/15` (`bgm38`=54)。
    public static let episodeReactionValues: [Int] = [62, 0, 54]
}

// MARK: - 动效常量与缓动求值（全部收口，ProductIntro/ 零字面量曲线）

/// 产品介绍专属动效时长与曲线常数：基于 `ChogumiMotion` 体系，长于 0.42s 的演出时长均按设计决定集中声明。
public enum ProductIntroMotion {
    /// 设计决定：主角封面在页间连续形变时长。
    public static let heroMorphDuration: Double = 0.86
    /// 设计决定：第 0 页点化作封面后撑开至标准海报时长。
    public static let genesisHeroExpandDuration: Double = 0.95
    /// 设计决定：探索页 6 种模板之间形变时长。
    public static let exploreTemplateMorphDuration: Double = 0.70
    /// 设计决定：文案逐行自遮罩内升起时长与行间错峰。
    public static let copyRiseDuration: Double = 0.90
    public static let copyLine2Delay: Double = 0.09
    public static let copyDefaultDelay: Double = 0.35
    public static let copyOpeningDelay: Double = 2.90
    /// 设计决定：介绍页底部与顶栏控件在开场字标飞点后渐显延时。
    public static let chromeRevealDelay: Double = 1.80
    /// 设计决定：落墙交接各控件变形错峰。
    public static let landingHeroFadeDuration: Double = 0.70
    public static let landingHeroMorphDuration: Double = 0.90
    public static let landingSkipMorphDelay: Double = 0.60
    public static let landingPrimaryMorphDelay: Double = 0.65
    public static let landingBackAppearDelay: Double = 0.70
    public static let landingSecondaryAppearDelay: Double = 0.75
    public static let landingGlobeRevealDelay: Double = 0.75
    public static let landingLoginLabelDelay: Double = 0.80
    public static let landingWordmarkDelay: Double = 1.00
    public static let landingWordmarkDuration: Double = 0.80
    public static let swipeReboundDuration: Double = 0.38
    public static let sceneExitDuration: Double = 0.34

    // 设计决定：产品介绍具名 SwiftUI Animation 封装（自动响应减弱动态效果）。
    public static func enterAnimation(duration: Double = 0.42, reducedMotion: Bool) -> Animation? {
        if reducedMotion {
            return ChogumiMotion.reducedCrossFade
        }
        return .timingCurve(0.32, 0.72, 0.0, 1.0, duration: duration)
    }

    public static func exitAnimation(reducedMotion: Bool) -> Animation? {
        ChogumiMotion.resolved(ChogumiMotion.exit, reducedMotion: reducedMotion)
    }

    public static func tapPlaceAnimation(reducedMotion: Bool) -> Animation? {
        ChogumiMotion.resolved(ChogumiMotion.tapPlace, reducedMotion: reducedMotion)
    }

    public static func badgePopAnimation(reducedMotion: Bool) -> Animation? {
        ChogumiMotion.resolved(ChogumiMotion.badgePop, reducedMotion: reducedMotion)
    }

    /// 精确求值 `ChogumiMotion.enter` 的 `cubic-bezier(0.32, 0.72, 0.0, 1.0)`。
    public static func enterEase(_ x: Double) -> Double {
        cubicBezier(x, x1: 0.32, y1: 0.72, x2: 0.0, y2: 1.0)
    }

    /// 精确求值开场飞点曲线 `cubic-bezier(0.45, 0.0, 0.2, 1.0)`（设计决定）。
    public static func genesisDotEase(_ x: Double) -> Double {
        cubicBezier(x, x1: 0.45, y1: 0.0, x2: 0.2, y2: 1.0)
    }

    /// 精确求值显影遮罩曲线 `cubic-bezier(0.4, 0.0, 0.2, 1.0)`（设计决定）。
    public static func developEase(_ x: Double) -> Double {
        cubicBezier(x, x1: 0.4, y1: 0.0, x2: 0.2, y2: 1.0)
    }

    /// 精确求值 `ChogumiMotion.tapPlace` 的 `cubic-bezier(0.22, 1.0, 0.36, 1.0)`。
    public static func tapPlaceEase(_ x: Double) -> Double {
        cubicBezier(x, x1: 0.22, y1: 1.0, x2: 0.36, y2: 1.0)
    }

    /// 精确求值弹出曲线 `cubic-bezier(0.34, 1.56, 0.64, 1.0)`（用于小尺寸头像与种子弹入）。
    public static func badgePopEase(_ x: Double) -> Double {
        cubicBezier(x, x1: 0.34, y1: 1.56, x2: 0.64, y2: 1.0)
    }

    private static func cubicBezier(
        _ rawX: Double,
        x1: Double,
        y1: Double,
        x2: Double,
        y2: Double
    ) -> Double {
        guard rawX.isFinite else { return 0 }
        let x = min(max(rawX, 0), 1)
        if x <= 0 { return 0 }
        if x >= 1 { return 1 }

        let cx = 3.0 * x1
        let bx = 3.0 * (x2 - x1) - cx
        let ax = 1.0 - cx - bx

        let cy = 3.0 * y1
        let by = 3.0 * (y2 - y1) - cy
        let ay = 1.0 - cy - by

        func sampleX(_ t: Double) -> Double { ((ax * t + bx) * t + cx) * t }
        func sampleY(_ t: Double) -> Double { ((ay * t + by) * t + cy) * t }
        func sampleDX(_ t: Double) -> Double { (3.0 * ax * t + 2.0 * bx) * t + cx }

        var t = x
        for _ in 0..<8 {
            let err = sampleX(t) - x
            if abs(err) < 1e-6 { break }
            let dx = sampleDX(t)
            if abs(dx) < 1e-6 { break }
            t = min(max(t - err / dx, 0), 1)
        }
        return sampleY(t)
    }
}

// MARK: - 状态机（纯值类型，零睡眠单测）

/// 产品介绍 → 落墙 → 登录的纯状态机。
public struct ProductIntroStateMachine: Equatable, Sendable {
    public enum Event: Equatable, Sendable {
        case enteredPage(Int, direction: Int)
        case beganLanding
        case completedLandingAndPersistSeen
    }

    public enum SwipeResolution: Equatable, Sendable {
        case advanced
        case wentBack
        case rebounded
        case ignored
    }

    public private(set) var phase: LoginStagePhase
    public private(set) var hasCompletedGenesis: Bool
    public private(set) var pageElapsed: TimeInterval
    public private(set) var landingElapsed: TimeInterval
    public private(set) var isPausedByHold: Bool
    public private(set) var isDragging: Bool
    public private(set) var transitionDirection: Int
    public private(set) var hasPersistedSeen: Bool

    public init(startsWithIntro: Bool) {
        self.phase = startsWithIntro ? .intro(page: 0) : .login
        self.hasCompletedGenesis = !startsWithIntro
        self.pageElapsed = 0
        self.landingElapsed = 0
        self.isPausedByHold = false
        self.isDragging = false
        self.transitionDirection = 1
        self.hasPersistedSeen = false
    }

    public var currentPageIndex: Int? {
        if case .intro(let page) = phase {
            return page
        }
        return nil
    }

    public var isInIntro: Bool {
        if case .intro = phase { return true }
        return false
    }

    public var isLanding: Bool {
        phase == .landing
    }

    public var isLogin: Bool {
        phase == .login
    }

    /// 第 0 页首次进入时播放字标与飞点显影；从后续页右滑回到第 0 页时不再重播。
    public var shouldPlayGenesis: Bool {
        phase == .intro(page: 0) && !hasCompletedGenesis
    }

    public func canAutoAdvance(reducedMotion: Bool, voiceOverRunning: Bool) -> Bool {
        isInIntro && !reducedMotion && !voiceOverRunning && !isPausedByHold && !isDragging
    }

    /// 返回第 `index` 段顶部/底部进度条的填充比例（`0...1`）。
    public func segmentFillFraction(for index: Int) -> Double {
        guard (0..<ProductIntroPolicy.pageCount).contains(index) else { return 0 }
        switch phase {
        case .intro(let current):
            if index < current { return 1 }
            if index > current { return 0 }
            let duration = max(0.01, ProductIntroPolicy.duration(forPage: current))
            return min(max(pageElapsed / duration, 0), 1)
        case .landing, .login:
            return 1
        }
    }

    /// 推进一帧时钟（秒），返回触发的事件。
    @discardableResult
    public mutating func tick(
        delta: TimeInterval,
        reducedMotion: Bool,
        voiceOverRunning: Bool
    ) -> [Event] {
        guard delta.isFinite, delta > 0 else { return [] }
        switch phase {
        case .intro(let page):
            guard canAutoAdvance(reducedMotion: reducedMotion, voiceOverRunning: voiceOverRunning) else {
                return []
            }
            pageElapsed += delta
            let duration = ProductIntroPolicy.duration(forPage: page)
            if pageElapsed >= duration {
                return advanceNext()
            }
            return []

        case .landing:
            landingElapsed += delta
            let settleTarget = reducedMotion
                ? ProductIntroPolicy.reducedLandingSettleDuration
                : ProductIntroPolicy.landingSettleDuration
            if landingElapsed >= settleTarget {
                phase = .login
                if !hasPersistedSeen {
                    hasPersistedSeen = true
                    return [.completedLandingAndPersistSeen]
                }
            }
            return []

        case .login:
            return []
        }
    }

    /// 前进至下一页；若当前已是最后一页，则进入落墙阶段。`landing`/`login` 阶段不可操作。
    @discardableResult
    public mutating func advanceNext() -> [Event] {
        guard case .intro(let page) = phase else { return [] }
        hasCompletedGenesis = true
        if page + 1 < ProductIntroPolicy.pageCount {
            let nextPage = page + 1
            phase = .intro(page: nextPage)
            pageElapsed = 0
            transitionDirection = 1
            return [.enteredPage(nextPage, direction: 1)]
        }
        return skipToLanding()
    }

    /// 右滑回退至上一页；第 0 页、`landing` 与 `login` 阶段无效。回退到第 0 页不会重播开场。
    @discardableResult
    public mutating func goBack() -> [Event] {
        guard case .intro(let page) = phase, page > 0 else { return [] }
        hasCompletedGenesis = true
        let prevPage = page - 1
        phase = .intro(page: prevPage)
        pageElapsed = 0
        transitionDirection = -1
        return [.enteredPage(prevPage, direction: -1)]
    }

    /// 从任意介绍页直接跳入落墙阶段；`landing`/`login` 下无效。
    @discardableResult
    public mutating func skipToLanding() -> [Event] {
        guard case .intro = phase else { return [] }
        hasCompletedGenesis = true
        phase = .landing
        landingElapsed = 0
        isPausedByHold = false
        isDragging = false
        transitionDirection = 1
        return [.beganLanding]
    }

    public mutating func setPausedByHold(_ paused: Bool) {
        guard isInIntro else {
            isPausedByHold = false
            return
        }
        isPausedByHold = paused
    }

    public mutating func setDragging(_ dragging: Bool) {
        guard isInIntro else {
            isDragging = false
            return
        }
        isDragging = dragging
    }

    /// 第 0 页右滑施加 0.3 倍橡皮筋阻尼，其余方向 1:1 跟手。
    public func dampedDragTranslationX(_ rawTranslationX: CGFloat) -> CGFloat {
        guard rawTranslationX.isFinite else { return 0 }
        if phase == .intro(page: 0), rawTranslationX > 0 {
            return rawTranslationX * ProductIntroPolicy.firstPageRubberBandFactor
        }
        return rawTranslationX
    }

    /// 结束水平拖动后按位移（> 70pt）或速度（> 350pt/s）判定翻页或回弹。
    public mutating func resolveSwipeEnd(
        translationX: CGFloat,
        velocityX: CGFloat
    ) -> (resolution: SwipeResolution, events: [Event]) {
        guard case .intro(let page) = phase else {
            return (.ignored, [])
        }
        isDragging = false
        isPausedByHold = false
        if translationX < -ProductIntroPolicy.swipeCommitDistance
            || velocityX < -ProductIntroPolicy.swipeCommitVelocityPtPerSecond {
            return (.advanced, advanceNext())
        }
        if page > 0,
           (translationX > ProductIntroPolicy.swipeCommitDistance
            || velocityX > ProductIntroPolicy.swipeCommitVelocityPtPerSecond) {
            return (.wentBack, goBack())
        }
        return (.rebounded, [])
    }

    /// 标记登录成功：若尚未写入已看过版本则返回 `true` 提示上层持久化。
    public mutating func recordAuthenticated() -> Bool {
        guard !hasPersistedSeen else { return false }
        hasPersistedSeen = true
        return true
    }
}

// MARK: - 舞台坐标换算（440×640 基准 → 任意 iPhone 安全舞台）

/// 将原型 440×640 舞台坐标等比映射至当前真实屏幕舞台空间，保证不同机型无裁切无偏移。
public struct ProductIntroStageCoordinateSpace: Equatable, Sendable {
    public let stageSize: CGSize
    public let scale: CGFloat
    public let origin: CGPoint

    public init(stageSize: CGSize) {
        let safeW = stageSize.width.isFinite ? max(1, stageSize.width) : ProductIntroPolicy.referenceCanvasSize.width
        let safeH = stageSize.height.isFinite ? max(1, stageSize.height) : ProductIntroPolicy.referenceStageHeight
        self.stageSize = CGSize(width: safeW, height: safeH)
        let sx = safeW / ProductIntroPolicy.referenceCanvasSize.width
        let sy = safeH / ProductIntroPolicy.referenceStageHeight
        let resolvedScale = min(sx, sy)
        self.scale = resolvedScale
        let mappedW = ProductIntroPolicy.referenceCanvasSize.width * resolvedScale
        let mappedH = ProductIntroPolicy.referenceStageHeight * resolvedScale
        self.origin = CGPoint(
            x: (safeW - mappedW) * 0.5,
            y: (safeH - mappedH) * 0.5
        )
    }

    public func point(x: CGFloat, y: CGFloat) -> CGPoint {
        CGPoint(x: origin.x + x * scale, y: origin.y + y * scale)
    }

    public func size(width: CGFloat, height: CGFloat) -> CGSize {
        CGSize(width: width * scale, height: height * scale)
    }

    public func length(_ value: CGFloat) -> CGFloat {
        value * scale
    }
}

// MARK: - 主角封面关键帧与插值

/// 贯穿全程的单张主角封面几何关键帧（参考舞台坐标系下的中心、尺寸、连续圆角与旋转角）。
public struct ProductIntroHeroKeyframe: Equatable, Sendable {
    public let centerX: CGFloat
    public let centerY: CGFloat
    public let width: CGFloat
    public let height: CGFloat
    public let cornerRadius: CGFloat
    public let rotationDegrees: Double

    public init(
        centerX: CGFloat,
        centerY: CGFloat,
        width: CGFloat,
        height: CGFloat,
        cornerRadius: CGFloat,
        rotationDegrees: Double = 0
    ) {
        self.centerX = centerX
        self.centerY = centerY
        self.width = width
        self.height = height
        self.cornerRadius = cornerRadius
        self.rotationDegrees = rotationDegrees
    }

    /// 线性插值两个关键帧（中心、尺寸、圆角与旋转角），`progress` 自动钳制到 `[0, 1]`。
    public static func interpolate(
        from a: ProductIntroHeroKeyframe,
        to b: ProductIntroHeroKeyframe,
        progress: Double
    ) -> ProductIntroHeroKeyframe {
        let t = progress.isFinite ? min(max(progress, 0), 1) : 0
        let cgT = CGFloat(t)
        return ProductIntroHeroKeyframe(
            centerX: a.centerX + (b.centerX - a.centerX) * cgT,
            centerY: a.centerY + (b.centerY - a.centerY) * cgT,
            width: a.width + (b.width - a.width) * cgT,
            height: a.height + (b.height - a.height) * cgT,
            cornerRadius: a.cornerRadius + (b.cornerRadius - a.cornerRadius) * cgT,
            rotationDegrees: a.rotationDegrees + (b.rotationDegrees - a.rotationDegrees) * t
        )
    }

    /// 转换为当前真实舞台中的绘制几何。
    public func mapped(in space: ProductIntroStageCoordinateSpace) -> ProductIntroHeroKeyframe {
        let center = space.point(x: centerX, y: centerY)
        return ProductIntroHeroKeyframe(
            centerX: center.x,
            centerY: center.y,
            width: space.length(width),
            height: space.length(height),
            cornerRadius: space.length(cornerRadius),
            rotationDegrees: rotationDegrees
        )
    }

    /// 开场飞点落定瞬间化作主角的初始圆点形态。
    public static let genesisSeed = ProductIntroHeroKeyframe(
        centerX: 220,
        centerY: 320,
        width: 40,
        height: 40,
        cornerRadius: 20,
        rotationDegrees: 0
    )

    /// 落墙化入封面墙中心格的目标形态。
    public static func landingTile(tileSize: CGSize) -> ProductIntroHeroKeyframe {
        ProductIntroHeroKeyframe(
            centerX: 220,
            centerY: 300,
            width: tileSize.width > 0 ? tileSize.width : 178,
            height: tileSize.height > 0 ? tileSize.height : 253,
            cornerRadius: ChogumiRadius.md,
            rotationDegrees: -8
        )
    }

    /// 返回各页的主角目标关键帧（参考 440×640 舞台坐标系）。
    public static func keyframe(
        forPage page: Int,
        todayColumnIndex: Int = 2,
        exploreTemplateIndex: Int = 0
    ) -> ProductIntroHeroKeyframe {
        switch page {
        case 0:
            // 设计决定：开场显影后的主封面居中陈列，圆角 18pt。
            return ProductIntroHeroKeyframe(centerX: 220, centerY: 340, width: 200, height: 284, cornerRadius: 18)
        case 1:
            // 设计决定：键帽页封面退居左侧，圆角 14pt。
            return ProductIntroHeroKeyframe(centerX: 94, centerY: 311.5, width: 140, height: 199, cornerRadius: 14)
        case 2:
            return ProductIntroWeekSkyline.heroKeyframe(todayColumnIndex: todayColumnIndex)
        case 3:
            let template = ProductIntroExploreTemplates.Template(rawValue: exploreTemplateIndex) ?? .posterRow
            return ProductIntroExploreTemplates.heroKeyframe(for: template)
        case 4:
            return ProductIntroHeroKeyframe(centerX: 220, centerY: 330, width: 76, height: 108, cornerRadius: 10)
        default:
            return ProductIntroHeroKeyframe(centerX: 220, centerY: 330, width: 60, height: 85, cornerRadius: ChogumiRadius.sm)
        }
    }
}

// MARK: - 00 开场：Core Text 字形差计算与时间线

/// 使用 Core Text 精确测量 `Chogumi` 字标里 `i` 与无点 `ı`（U+0131）之差，得出点的包围盒（跟随 Dynamic Type）。
public struct ProductIntroWordmarkDotMetrics: Equatable, Sendable {
    public struct LetterPlacement: Equatable, Sendable {
        public let index: Int
        public let character: String
        public let originX: CGFloat
    }

    public let totalWidth: CGFloat
    public let totalHeight: CGFloat
    public let baselineY: CGFloat
    public let dotCenterX: CGFloat
    public let dotCenterY: CGFloat
    public let dotDiameter: CGFloat
    public let letters: [LetterPlacement]

    private struct CacheKey: Hashable, Sendable {
        let sizeTenths: Int
        let trackingHundredths: Int
    }

    private static let metricsCache = Mutex<[CacheKey: ProductIntroWordmarkDotMetrics]>([:])

    /// 计算给定字号下 `"Chogum" + "ı"` 的逐字排版位置与独立圆点坐标（支持 iOS 与 macOS 单测）。
    public static func measure(fontSize: CGFloat, tracking: CGFloat = -0.3) -> ProductIntroWordmarkDotMetrics {
        let safeSize = fontSize.isFinite && fontSize > 4 ? fontSize : 44
        let safeTracking = tracking.isFinite ? tracking : -0.3
        let cacheKey = CacheKey(
            sizeTenths: Int((safeSize * 10).rounded()),
            trackingHundredths: Int((safeTracking * 100).rounded())
        )
        if let cached = metricsCache.withLock({ $0[cacheKey] }) {
            return cached
        }
        let font = resolveSemiboldSystemCTFont(size: safeSize)
        let ascent = CTFontGetAscent(font)
        let descent = CTFontGetDescent(font)
        let lineHeight = ceil(ascent + descent)

        let renderedString = ProductIntroCopy.wordmarkPrefix + ProductIntroCopy.dotlessI
        let attributes: [CFString: Any] = [
            kCTFontAttributeName: font,
            kCTKernAttributeName: safeTracking,
        ]
        let attrString = CFAttributedStringCreate(
            kCFAllocatorDefault,
            renderedString as CFString,
            attributes as CFDictionary
        )!
        let ctLine = CTLineCreateWithAttributedString(attrString)
        let totalWidth = CGFloat(CTLineGetTypographicBounds(ctLine, nil, nil, nil))

        var letters: [LetterPlacement] = []
        let chars = Array(renderedString)
        letters.reserveCapacity(chars.count)
        for (idx, ch) in chars.enumerated() {
            let offsetX = CTLineGetOffsetForStringIndex(ctLine, idx, nil)
            letters.append(LetterPlacement(index: idx, character: String(ch), originX: offsetX))
        }

        let stemOriginX = letters.last?.originX ?? max(0, totalWidth - safeSize * 0.25)
        let dotRect = measureDotBoundingBox(in: font, fontSize: safeSize)
        let diameter = max(dotRect.width, dotRect.height)

        // Core Text 坐标系 y 向上，基线位于视图顶部下方 `ascent` 处。
        let dotCenterX = stemOriginX + dotRect.midX
        let dotCenterY = ascent - dotRect.midY

        let result = ProductIntroWordmarkDotMetrics(
            totalWidth: max(1, totalWidth),
            totalHeight: max(1, lineHeight),
            baselineY: ascent,
            dotCenterX: dotCenterX,
            dotCenterY: dotCenterY,
            dotDiameter: max(2, diameter),
            letters: letters
        )
        metricsCache.withLock { $0[cacheKey] = result }
        return result
    }

    private static func resolveSemiboldSystemCTFont(size: CGFloat) -> CTFont {
        let base = CTFontCreateUIFontForLanguage(.system, size, nil)
            ?? CTFontCreateWithName("HelveticaNeue" as CFString, size, nil)
        let traits: [CFString: Any] = [
            kCTFontWeightTrait: 0.30, // Semibold weight trait in CoreText
        ]
        let descriptor = CTFontDescriptorCreateWithAttributes([
            kCTFontTraitsAttribute: traits,
            kCTFontSizeAttribute: size,
        ] as CFDictionary)
        return CTFontCreateCopyWithAttributes(base, size, nil, descriptor)
    }

    /// 优先通过 `CTFontCreatePathForGlyph` 比较 `i` 与 `ı` 轮廓路径提取顶部圆点子路径，失败时退回位图差与比例兜底。
    private static func measureDotBoundingBox(in font: CTFont, fontSize: CGFloat) -> CGRect {
        var chars: [UniChar] = [0x0069, 0x0131] // 'i', 'ı'
        var glyphs: [CGGlyph] = [0, 0]
        let hasGlyphs = CTFontGetGlyphsForCharacters(font, &chars, &glyphs, 2)

        if hasGlyphs,
           let pathI = CTFontCreatePathForGlyph(font, glyphs[0], nil),
           let pathDotless = CTFontCreatePathForGlyph(font, glyphs[1], nil) {
            let stemMaxY = pathDotless.boundingBoxOfPath.maxY
            let subpaths = extractSubpathBounds(from: pathI)
            if let dotSubpath = subpaths.first(where: { $0.minY >= stemMaxY - 0.5 && $0.width > 0 && $0.height > 0 }) {
                return dotSubpath
            }
            if let highest = subpaths.max(by: { $0.midY < $1.midY }), highest.minY > stemMaxY * 0.85 {
                return highest
            }
        }

        if hasGlyphs, let raster = rasterizeGlyphDiff(font: font, glyphI: glyphs[0], glyphDotless: glyphs[1]) {
            return raster
        }

        return CGRect(
            x: fontSize * 0.06,
            y: fontSize * 0.62,
            width: fontSize * 0.13,
            height: fontSize * 0.13
        )
    }

    private static func extractSubpathBounds(from path: CGPath) -> [CGRect] {
        var bounds: [CGRect] = []
        var current = CGMutablePath()
        var hasPoints = false

        path.applyWithBlock { elementPointer in
            let element = elementPointer.pointee
            switch element.type {
            case .moveToPoint:
                if hasPoints {
                    bounds.append(current.boundingBoxOfPath)
                    current = CGMutablePath()
                }
                current.move(to: element.points[0])
                hasPoints = true
            case .addLineToPoint:
                current.addLine(to: element.points[0])
            case .addQuadCurveToPoint:
                current.addQuadCurve(to: element.points[1], control: element.points[0])
            case .addCurveToPoint:
                current.addCurve(to: element.points[2], control1: element.points[0], control2: element.points[1])
            case .closeSubpath:
                current.closeSubpath()
                if hasPoints {
                    bounds.append(current.boundingBoxOfPath)
                    current = CGMutablePath()
                    hasPoints = false
                }
            @unknown default:
                break
            }
        }
        if hasPoints {
            bounds.append(current.boundingBoxOfPath)
        }
        return bounds.filter { !$0.isNull && !$0.isEmpty }
    }

    private static func rasterizeGlyphDiff(font: CTFont, glyphI: CGGlyph, glyphDotless: CGGlyph) -> CGRect? {
        let side = 128
        let originX: CGFloat = 32
        let originY: CGFloat = 28

        func render(_ glyph: CGGlyph) -> [UInt8]? {
            var pixels = [UInt8](repeating: 0, count: side * side)
            guard let ctx = CGContext(
                data: &pixels,
                width: side,
                height: side,
                bitsPerComponent: 8,
                bytesPerRow: side,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else {
                return nil
            }
            ctx.setFillColor(gray: 1.0, alpha: 1.0)
            var g = glyph
            var p = CGPoint(x: originX, y: originY)
            CTFontDrawGlyphs(font, &g, &p, 1, ctx)
            return pixels
        }

        guard let a = render(glyphI), let b = render(glyphDotless) else { return nil }
        var minX = side
        var maxX = -1
        var minY = side
        var maxY = -1
        for y in 0..<side {
            for x in 0..<side {
                let idx = y * side + x
                if a[idx] > 110 && b[idx] < 40 {
                    minX = min(minX, x)
                    maxX = max(maxX, x)
                    minY = min(minY, y)
                    maxY = max(maxY, y)
                }
            }
        }
        guard maxX >= minX, maxY >= minY else { return nil }
        // CGContext 像素行 0 位于顶部，转换为 Core Text 基线 y-up 坐标。
        let topUpY = CGFloat(side - 1 - minY) - originY
        let bottomUpY = CGFloat(side - 1 - maxY) - originY
        return CGRect(
            x: CGFloat(minX) - originX,
            y: bottomUpY,
            width: CGFloat(maxX - minX + 1),
            height: max(1, topUpY - bottomUpY + 1)
        )
    }
}

/// 第 0 页「字标浮现 → 点起飞 → 撑开显影」纯帧计算。
public enum ProductIntroGenesis {
    public struct LetterState: Equatable, Sendable {
        public let opacity: Double
        public let offsetY: CGFloat
        public let blurRadius: CGFloat
    }

    public struct DotState: Equatable, Sendable {
        public let isVisible: Bool
        public let opacity: Double
        public let center: CGPoint
        public let size: CGSize
    }

    public struct HeroRevealState: Equatable, Sendable {
        public let isVisible: Bool
        public let expandProgress: Double
        public let veilOpacity: Double
        public let saturation: Double
        public let contrast: Double
        public let glowOpacityFactor: Double
    }

    public static let dotFadeInStart: TimeInterval = 0.38
    public static let dotFlightStart: TimeInterval = 1.35
    public static let dotFlightDuration: TimeInterval = 1.15
    public static let wordmarkLeaveStart: TimeInterval = 1.61
    public static let heroRevealStart: TimeInterval = 2.50
    public static let veilFadeDelayAfterReveal: TimeInterval = 0.28
    public static let veilFadeDuration: TimeInterval = 1.20
    public static let developFilterDuration: TimeInterval = 1.90

    public static func letterState(index: Int, elapsed: TimeInterval) -> LetterState {
        let enterDelay = Double(index) * 0.05
        let enterOpacityT = min(max((elapsed - enterDelay) / 0.70, 0), 1)
        let enterOffsetT = min(max((elapsed - enterDelay) / 0.90, 0), 1)
        let enterOp = ProductIntroMotion.enterEase(enterOpacityT)
        let enterPos = ProductIntroMotion.enterEase(enterOffsetT)

        let leaveDelay = wordmarkLeaveStart + Double(index) * 0.025
        if elapsed >= leaveDelay {
            let leaveT = min(max((elapsed - leaveDelay) / 0.55, 0), 1)
            let leaveEase = ProductIntroMotion.enterEase(leaveT)
            return LetterState(
                opacity: max(0, enterOp * (1.0 - leaveEase)),
                offsetY: -4.0 * CGFloat(leaveEase),
                blurRadius: 3.0 * CGFloat(leaveEase)
            )
        }

        return LetterState(
            opacity: enterOp,
            offsetY: 10.0 * CGFloat(1.0 - enterPos),
            blurRadius: 4.0 * CGFloat(1.0 - enterOp)
        )
    }

    public static func dotState(
        elapsed: TimeInterval,
        startCenter: CGPoint,
        startDiameter: CGFloat,
        targetCenter: CGPoint,
        targetDiameter: CGFloat
    ) -> DotState {
        if elapsed >= heroRevealStart {
            return DotState(isVisible: false, opacity: 0, center: targetCenter, size: CGSize(width: targetDiameter, height: targetDiameter))
        }
        let fadeT = min(max((elapsed - dotFadeInStart) / 0.50, 0), 1)
        let opacity = ProductIntroMotion.enterEase(fadeT)

        guard elapsed > dotFlightStart else {
            return DotState(
                isVisible: opacity > 0.001,
                opacity: opacity,
                center: startCenter,
                size: CGSize(width: startDiameter, height: startDiameter)
            )
        }

        let rawU = min(max((elapsed - dotFlightStart) / dotFlightDuration, 0), 1)
        let u = ProductIntroMotion.genesisDotEase(rawU)

        // 分段关键帧：0–16% 蓄力下压 → 16–42% 离开字母上移 60pt → 42–100% 飘向舞台中心撑至 40pt。
        let dipCenter = CGPoint(x: startCenter.x, y: startCenter.y + 4)
        let dipSize = CGSize(width: startDiameter + 2, height: max(2, startDiameter - 1))

        let liftCenter = CGPoint(x: startCenter.x, y: startCenter.y - 60)
        let liftSize = CGSize(width: startDiameter + 8, height: startDiameter + 8)

        let endSize = CGSize(width: targetDiameter, height: targetDiameter)

        let center: CGPoint
        let size: CGSize
        if u < 0.16 {
            let k = CGFloat(u / 0.16)
            center = lerpPoint(startCenter, dipCenter, t: k)
            size = lerpSize(CGSize(width: startDiameter, height: startDiameter), dipSize, t: k)
        } else if u < 0.42 {
            let k = CGFloat((u - 0.16) / 0.26)
            center = lerpPoint(dipCenter, liftCenter, t: k)
            size = lerpSize(dipSize, liftSize, t: k)
        } else {
            let k = CGFloat((u - 0.42) / 0.58)
            center = lerpPoint(liftCenter, targetCenter, t: k)
            size = lerpSize(liftSize, endSize, t: k)
        }

        return DotState(isVisible: true, opacity: opacity, center: center, size: size)
    }

    public static func heroRevealState(
        elapsed: TimeInterval,
        isPlayingGenesis: Bool,
        reducedMotion: Bool
    ) -> HeroRevealState {
        if reducedMotion || !isPlayingGenesis {
            return HeroRevealState(
                isVisible: true,
                expandProgress: 1,
                veilOpacity: 0,
                saturation: 1,
                contrast: 1,
                glowOpacityFactor: 1
            )
        }
        guard elapsed >= heroRevealStart else {
            return HeroRevealState(
                isVisible: false,
                expandProgress: 0,
                veilOpacity: 1,
                saturation: 0,
                contrast: 1.35,
                glowOpacityFactor: 0
            )
        }
        let local = elapsed - heroRevealStart
        let expandT = min(max(local / ProductIntroMotion.genesisHeroExpandDuration, 0), 1)
        let expand = ProductIntroMotion.enterEase(expandT)

        let veilT = min(max((local - veilFadeDelayAfterReveal) / veilFadeDuration, 0), 1)
        let veilOpacity = 1.0 - ProductIntroMotion.developEase(veilT)

        let devT = min(max(local / developFilterDuration, 0), 1)
        let saturation: Double
        let contrast: Double
        if devT <= 0.55 {
            let k = devT / 0.55
            saturation = 0.55 * k
            contrast = 1.35 + (1.12 - 1.35) * k
        } else {
            let k = (devT - 0.55) / 0.45
            saturation = 0.55 + (1.0 - 0.55) * k
            contrast = 1.12 + (1.0 - 1.12) * k
        }

        let glowT = min(max((local - 0.20) / 1.0, 0), 1)
        return HeroRevealState(
            isVisible: true,
            expandProgress: expand,
            veilOpacity: veilOpacity,
            saturation: saturation,
            contrast: contrast,
            glowOpacityFactor: ProductIntroMotion.enterEase(glowT)
        )
    }

    private static func lerpPoint(_ a: CGPoint, _ b: CGPoint, t: CGFloat) -> CGPoint {
        CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
    }

    private static func lerpSize(_ a: CGSize, _ b: CGSize, t: CGFloat) -> CGSize {
        CGSize(width: a.width + (b.width - a.width) * t, height: a.height + (b.height - a.height) * t)
    }
}

// MARK: - 01 键帽级联节奏

/// 第 1 页 12 颗实体章节键帽的「先慢后快」正向弹琴级联状态（与 `EpisodeKeycapSurface` 复用）。
public enum ProductIntroKeycaps {
    public struct DemoState: Equatable, Sendable {
        public let category: EpisodeVisualCategory
        public let isPressed: Bool
        public let rippleProgress: Double?
        public let appearOpacity: Double
        public let appearOffsetY: CGFloat
    }

    public static let keyCount: Int = 12
    public static let columns: Int = 3
    public static let demoWatchedCount: Int = 7
    public static let pressDuration: TimeInterval = 0.12
    public static let rippleDuration: TimeInterval = 0.70

    /// 前 7 颗键帽的按下起播时刻（0.90s 起，前 3 颗间隔 0.26s，之后 0.15s）。
    public static let pressStartTimes: [TimeInterval] = {
        var times: [TimeInterval] = []
        var cursor: TimeInterval = 0.90
        for index in 0..<demoWatchedCount {
            times.append(cursor)
            cursor += index < 3 ? 0.26 : 0.15
        }
        return times
    }()

    public static func litCount(atElapsed elapsed: TimeInterval, reducedMotion: Bool) -> Int {
        if reducedMotion { return demoWatchedCount }
        var count = 0
        for start in pressStartTimes where elapsed >= start + pressDuration {
            count += 1
        }
        return count
    }

    public static func state(
        forIndex index: Int,
        elapsed: TimeInterval,
        reducedMotion: Bool
    ) -> DemoState {
        guard (0..<keyCount).contains(index) else {
            return DemoState(category: .aired, isPressed: false, rippleProgress: nil, appearOpacity: 1, appearOffsetY: 0)
        }
        if reducedMotion {
            let category: EpisodeVisualCategory = if index < demoWatchedCount {
                .watched
            } else if index == demoWatchedCount {
                .next
            } else {
                .aired
            }
            return DemoState(category: category, isPressed: false, rippleProgress: nil, appearOpacity: 1, appearOffsetY: 0)
        }

        let appearDelay = 0.35 + Double(index) * 0.03
        let appearT = min(max((elapsed - appearDelay) / 0.60, 0), 1)
        let easedAppear = ProductIntroMotion.enterEase(appearT)

        let lit = litCount(atElapsed: elapsed, reducedMotion: false)
        if index < demoWatchedCount {
            let pressStart = pressStartTimes[index]
            let pressEnd = pressStart + pressDuration
            if elapsed >= pressEnd {
                let rippleElapsed = elapsed - pressEnd
                let rippleProgress = rippleElapsed < rippleDuration ? (rippleElapsed / rippleDuration) : nil
                return DemoState(
                    category: .watched,
                    isPressed: false,
                    rippleProgress: rippleProgress,
                    appearOpacity: easedAppear,
                    appearOffsetY: 12 * CGFloat(1 - easedAppear)
                )
            }
            if elapsed >= pressStart {
                return DemoState(
                    category: .next,
                    isPressed: true,
                    rippleProgress: nil,
                    appearOpacity: easedAppear,
                    appearOffsetY: 12 * CGFloat(1 - easedAppear)
                )
            }
        }

        let category: EpisodeVisualCategory = (index == lit && lit <= demoWatchedCount) ? .next : .aired
        return DemoState(
            category: category,
            isPressed: false,
            rippleProgress: nil,
            appearOpacity: easedAppear,
            appearOffsetY: 12 * CGFloat(1 - easedAppear)
        )
    }
}

// MARK: - 02 一周天际线

/// 第 2 页七列放送天际线纯布局计算（按当前星期动态决定「今天」列与主角落点）。
public enum ProductIntroWeekSkyline {
    public static let columnCounts: [Int] = [3, 4, 5, 3, 4, 5, 2]
    public static let stageLeadingX: CGFloat = 24
    public static let columnWidth: CGFloat = 56
    public static let posterWidth: CGFloat = 44
    public static let posterHeight: CGFloat = 62
    public static let posterSpacing: CGFloat = 8
    public static let baselineBottomOffset: CGFloat = 80

    /// 将 `Calendar.current` 星期（1 = 周日, 2 = 周一 … 7 = 周六）换算为列索引（0 = 周一 … 6 = 周日）。
    public static func todayColumnIndex(for date: Date, calendar: Calendar = .current) -> Int {
        let weekday = calendar.component(.weekday, from: date)
        return (weekday + 5) % 7
    }

    public static func columnCenterX(_ columnIndex: Int) -> CGFloat {
        let clamped = min(max(columnIndex, 0), columnCounts.count - 1)
        return stageLeadingX + CGFloat(clamped) * columnWidth + columnWidth * 0.5
    }

    public static func posterCenterY(rowFromBottom row: Int) -> CGFloat {
        let bottomY = ProductIntroPolicy.referenceStageHeight - baselineBottomOffset
        return bottomY - CGFloat(row) * (posterHeight + posterSpacing) - posterHeight * 0.5
    }

    public static func heroKeyframe(todayColumnIndex: Int) -> ProductIntroHeroKeyframe {
        let clamped = min(max(todayColumnIndex, 0), columnCounts.count - 1)
        let topRow = max(0, columnCounts[clamped] - 1)
        return ProductIntroHeroKeyframe(
            centerX: columnCenterX(clamped),
            centerY: posterCenterY(rowFromBottom: topRow),
            width: posterWidth,
            height: posterHeight,
            cornerRadius: ChogumiRadius.sm,
            rotationDegrees: 0
        )
    }

    public static func tileAppearDelay(column: Int, rowFromBottom: Int) -> Double {
        0.15 + Double(column) * 0.07 + Double(rowFromBottom) * 0.08
    }
}

// MARK: - 03 探索页 6 种真实模块模板几何

/// 第 3 页探索模块 6 种真实模板变形纯几何计算（对应 `ExploreWorksShelfViews` / `ExploreTilesShelfViews`）。
public enum ProductIntroExploreTemplates {
    public enum Template: Int, CaseIterable, Sendable {
        case posterRow = 0
        case posterWall = 1
        case cascadeWide = 2
        case stackedTile = 3
        case rankingCard = 4
        case posterCollage = 5

        public var displayName: String {
            ProductIntroCopy.exploreTemplateNames[rawValue]
        }

        public var showsRanks: Bool {
            self == .rankingCard
        }

        public var visibleItemCount: Int {
            switch self {
            case .posterRow: 12
            case .posterWall: 8
            case .cascadeWide: 4
            case .stackedTile: 6
            case .rankingCard: 3
            case .posterCollage: 12
            }
        }
    }

    public enum BackingCardID: String, CaseIterable, Sendable, Hashable {
        case cascadeWide = "cw"
        case stackedLeading = "s1"
        case stackedTrailing = "s2"
        case ranking = "rk"
    }

    public struct BackingCardLayout: Equatable, Sendable {
        public let id: BackingCardID
        /// 对应 `ChogumiExploreColors.mediaCardTintGradient(at:)` 槽位索引。
        public let tintSlot: Int
        public let x: CGFloat
        public let y: CGFloat
        public let width: CGFloat
        public let height: CGFloat
        public let label: String?
        public let laurelTitle: String?
    }

    public struct ItemLayout: Equatable, Sendable {
        public let x: CGFloat
        public let y: CGFloat
        public let width: CGFloat
        public let height: CGFloat
        public let rotationDegrees: Double
        public let opacity: Double
        public let zIndex: Double
        public let cornerRadius: CGFloat

        public var centerX: CGFloat { x + width * 0.5 }
        public var centerY: CGFloat { y + height * 0.5 }
    }

    public static let itemCount: Int = 12
    public static let originX: CGFloat = 24
    public static let originY: CGFloat = 196
    public static let headerTopY: CGFloat = 140
    public static let templateStepStartOffset: TimeInterval = 0.30
    public static let templateStepInterval: TimeInterval = 1.05

    public static let backingCards: [BackingCardLayout] = [
        BackingCardLayout(
            id: .cascadeWide,
            tintSlot: 0,
            x: originX,
            y: originY + 30,
            width: 392,
            height: 236,
            label: ProductIntroCopy.exploreCascadeCardLabel,
            laurelTitle: nil
        ),
        BackingCardLayout(
            id: .stackedLeading,
            tintSlot: 3,
            x: originX,
            y: originY + 40,
            width: 186,
            height: 220,
            label: ProductIntroCopy.exploreStackedCardLabels[0],
            laurelTitle: nil
        ),
        BackingCardLayout(
            id: .stackedTrailing,
            tintSlot: 2,
            x: originX + 206,
            y: originY + 40,
            width: 186,
            height: 220,
            label: ProductIntroCopy.exploreStackedCardLabels[1],
            laurelTitle: nil
        ),
        BackingCardLayout(
            id: .ranking,
            tintSlot: 3,
            x: originX,
            y: originY + 20,
            width: 392,
            height: 236,
            label: nil,
            laurelTitle: ProductIntroCopy.exploreRankingLaurelTitle
        ),
    ]

    public static func activeCardIDs(for template: Template) -> Set<BackingCardID> {
        switch template {
        case .posterRow, .posterWall, .posterCollage:
            []
        case .cascadeWide:
            [.cascadeWide]
        case .stackedTile:
            [.stackedLeading, .stackedTrailing]
        case .rankingCard:
            [.ranking]
        }
    }

    /// 按页内流逝时间解析当前应展示的模板；减弱动态效果下直接停在斜瀑宽卡（模板 3，索引 2）。
    public static func template(atPageElapsed elapsed: TimeInterval, reducedMotion: Bool) -> Template {
        if reducedMotion {
            return .cascadeWide
        }
        guard elapsed.isFinite else { return .posterRow }
        let rawStep = Int(floor((elapsed - templateStepStartOffset) / templateStepInterval))
        let clamped = min(max(rawStep, 0), Template.allCases.count - 1)
        return Template(rawValue: clamped) ?? .posterRow
    }

    /// 互质步长封面映射：0 号格恒取主角封面（index 0），其余格按 `(slot * 5 + 2)` 分布避免同屏重复。
    public static func coverIndex(forSlot slot: Int, coverCount: Int) -> Int? {
        guard coverCount > 0 else { return nil }
        if slot <= 0 || coverCount == 1 {
            return 0
        }
        let nonHeroCount = coverCount - 1
        return 1 + ((slot * 5 + 2) % nonHeroCount)
    }

    /// 计算第 `slot` 张封面在指定模板下的精确布局（参考 440×640 舞台坐标系）。
    public static func itemLayout(slot: Int, in template: Template) -> ItemLayout {
        let i = min(max(slot, 0), itemCount - 1)
        switch template {
        case .posterRow:
            let w: CGFloat = 112
            let h: CGFloat = 149
            return ItemLayout(
                x: originX + CGFloat(i) * 124,
                y: originY + 60,
                width: w,
                height: h,
                rotationDegrees: 0,
                opacity: 1,
                zIndex: 2,
                cornerRadius: ChogumiRadius.md
            )

        case .posterWall:
            let w: CGFloat = 90
            let h: CGFloat = 120
            if i < 8 {
                return ItemLayout(
                    x: originX + CGFloat(i % 4) * 99,
                    y: originY + 28 + CGFloat(i / 4) * 128,
                    width: w,
                    height: h,
                    rotationDegrees: 0,
                    opacity: 1,
                    zIndex: 2,
                    cornerRadius: ChogumiRadius.sm
                )
            }
            return ItemLayout(
                x: originX + 300,
                y: originY + 156,
                width: w,
                height: h,
                rotationDegrees: 0,
                opacity: 0,
                zIndex: 1,
                cornerRadius: ChogumiRadius.sm
            )

        case .cascadeWide:
            let cx = originX + 290
            let cy = originY + 148
            let w: CGFloat = 76
            let h: CGFloat = 101
            if i < 4 {
                let lx: CGFloat = (i % 2 == 1 ? 1 : -1) * 42
                let ly: CGFloat = (i < 2 ? -1 : 1) * 55
                let (rx, ry) = rotatePoint(x: lx, y: ly, degrees: -14)
                return ItemLayout(
                    x: cx + rx - w * 0.5,
                    y: cy + ry - h * 0.5,
                    width: w,
                    height: h,
                    rotationDegrees: -14,
                    opacity: 1,
                    zIndex: 2,
                    cornerRadius: ChogumiRadius.sm
                )
            }
            return ItemLayout(
                x: cx - w * 0.5,
                y: cy - h * 0.5,
                width: w,
                height: h,
                rotationDegrees: -14,
                opacity: 0,
                zIndex: 1,
                cornerRadius: ChogumiRadius.sm
            )

        case .stackedTile:
            if i >= 6 {
                return ItemLayout(
                    x: originX + 150,
                    y: originY + 120,
                    width: 96,
                    height: 128,
                    rotationDegrees: 0,
                    opacity: 0,
                    zIndex: 1,
                    cornerRadius: ChogumiRadius.sm
                )
            }
            let cardIdx = i < 3 ? 0 : 1
            let layerIdx = i % 3
            let cx = originX + 93 + CGFloat(cardIdx) * 206
            let baseY = originY + 100
            let presets: [(dx: CGFloat, dy: CGFloat, rot: Double, scale: CGFloat)] = [
                (0, 0, 0, 1.0),
                (-26, -12, -8, 0.84),
                (26, -12, 8, 0.84),
            ]
            let p = presets[layerIdx]
            let w = 96 * p.scale
            let h = 128 * p.scale
            return ItemLayout(
                x: cx + p.dx - w * 0.5,
                y: baseY + p.dy + (128 - h) * 0.5,
                width: w,
                height: h,
                rotationDegrees: p.rot,
                opacity: 1,
                zIndex: layerIdx == 0 ? 3 : 1,
                cornerRadius: ChogumiRadius.sm
            )

        case .rankingCard:
            let w: CGFloat = 104
            let h: CGFloat = 139
            if i < 3 {
                return ItemLayout(
                    x: originX + 22 + CGFloat(i) * 122,
                    y: originY + 80,
                    width: w,
                    height: h,
                    rotationDegrees: 0,
                    opacity: 1,
                    zIndex: 2,
                    cornerRadius: ChogumiRadius.md
                )
            }
            return ItemLayout(
                x: originX + 144,
                y: originY + 90,
                width: w,
                height: h,
                rotationDegrees: 0,
                opacity: 0,
                zIndex: 1,
                cornerRadius: ChogumiRadius.md
            )

        case .posterCollage:
            let row = i / 4
            let col = i % 4
            let rowOffsets: [CGFloat] = [-44, 6, -24]
            return ItemLayout(
                x: originX + rowOffsets[row] + CGFloat(col) * 102,
                y: originY + 4 + CGFloat(row) * 130,
                width: 92,
                height: 122,
                rotationDegrees: 0,
                opacity: 1,
                zIndex: 2,
                cornerRadius: ChogumiRadius.sm
            )
        }
    }

    /// 主角始终作为领头格（item 0）跟随当前模板一起形变。
    public static func heroKeyframe(for template: Template) -> ProductIntroHeroKeyframe {
        let lead = itemLayout(slot: 0, in: template)
        return ProductIntroHeroKeyframe(
            centerX: lead.centerX,
            centerY: lead.centerY,
            width: lead.width,
            height: lead.height,
            cornerRadius: lead.cornerRadius,
            rotationDegrees: lead.rotationDegrees
        )
    }

    private static func rotatePoint(x: CGFloat, y: CGFloat, degrees: Double) -> (CGFloat, CGFloat) {
        let r = degrees * .pi / 180.0
        let cosR = CGFloat(cos(r))
        let sinR = CGFloat(sin(r))
        return (x * cosR - y * sinR, x * sinR + y * cosR)
    }
}

// MARK: - 04 同一集：环绕头像、短评气泡与贴贴表情

/// 第 4 页双环抽象头像、短评气泡与贴贴表情飘散纯布局计算。
public enum ProductIntroOrbit {
    public struct OrbSpec: Equatable, Sendable {
        public let id: Int
        public let ringIndex: Int
        public let x: CGFloat
        public let y: CGFloat
        public let diameter: CGFloat
        public let seed: Int
        public let appearDelay: Double
    }

    public struct CommentBubbleSpec: Equatable, Sendable {
        public let index: Int
        public let text: String
        public let x: CGFloat
        public let y: CGFloat
        public let appearTime: TimeInterval
        public let visibleDuration: TimeInterval
    }

    public struct SmileyParticleSpec: Equatable, Sendable {
        public let id: Int
        public let reactionValue: Int
        public let startX: CGFloat
        public let startY: CGFloat
        public let driftX: CGFloat
        public let progress: Double
        public let opacity: Double
        public let scale: CGFloat
    }

    public static let center = CGPoint(x: 220, y: 330)
    public static let episodeBadgeY: CGFloat = 398
    public static let innerRingPeriodSeconds: Double = 60.0
    public static let outerRingPeriodSeconds: Double = 90.0

    public static let innerOrbs: [OrbSpec] = makeRing(count: 7, radius: 118, baseDiameter: 26, angleOffset: 0.3, seedBase: 0, ringIndex: 0)
    public static let outerOrbs: [OrbSpec] = makeRing(count: 10, radius: 182, baseDiameter: 22, angleOffset: 0.0, seedBase: 3, ringIndex: 1)

    public static let commentBubbles: [CommentBubbleSpec] = [
        CommentBubbleSpec(index: 0, text: ProductIntroCopy.episodeShortComments[0], x: 70, y: 200, appearTime: 1.1, visibleDuration: 2.2),
        CommentBubbleSpec(index: 1, text: ProductIntroCopy.episodeShortComments[1], x: 250, y: 240, appearTime: 2.0, visibleDuration: 2.2),
        CommentBubbleSpec(index: 2, text: ProductIntroCopy.episodeShortComments[2], x: 40, y: 470, appearTime: 2.9, visibleDuration: 2.2),
    ]

    /// 计算当前时刻正在向上飘散的贴贴表情粒子列表（从 1.6s 起每 1.4s 一波，每波 3 枚）。
    public static func activeSmileyParticles(
        atElapsed elapsed: TimeInterval,
        reducedMotion: Bool
    ) -> [SmileyParticleSpec] {
        guard !reducedMotion, elapsed.isFinite, elapsed >= 1.6 else { return [] }
        let waveInterval: TimeInterval = 1.4
        let particleDuration: TimeInterval = 1.8
        let firstWave: TimeInterval = 1.6
        let maxWave = Int(floor((elapsed - firstWave) / waveInterval))
        let minWave = max(0, maxWave - 2)
        let reactions = ProductIntroCopy.episodeReactionValues
        let drifts: [CGFloat] = [-42, 18, 52, -26, 36, -54]
        let startOffsets: [CGFloat] = [4, 22, 34, 12, 28, 8]

        var particles: [SmileyParticleSpec] = []
        for wave in minWave...maxWave {
            let waveStart = firstWave + Double(wave) * waveInterval
            for (k, reaction) in reactions.enumerated() {
                let start = waveStart + Double(k) * 0.12
                let local = elapsed - start
                guard local >= 0, local < particleDuration else { continue }
                let rawT = local / particleDuration
                let eased = ProductIntroMotion.tapPlaceEase(rawT)
                let opacity: Double
                if rawT < 0.15 {
                    opacity = rawT / 0.15
                } else {
                    opacity = max(0, 1.0 - (rawT - 0.15) / 0.85)
                }
                let scale = CGFloat(0.5 + 0.6 * eased)
                let seedIdx = (wave * reactions.count + k) % drifts.count
                particles.append(
                    SmileyParticleSpec(
                        id: wave * 10 + k,
                        reactionValue: reaction,
                        startX: 200 + startOffsets[seedIdx],
                        startY: 270,
                        driftX: drifts[seedIdx],
                        progress: eased,
                        opacity: opacity,
                        scale: scale
                    )
                )
            }
        }
        return particles
    }

    private static func makeRing(
        count: Int,
        radius: CGFloat,
        baseDiameter: CGFloat,
        angleOffset: Double,
        seedBase: Int,
        ringIndex: Int
    ) -> [OrbSpec] {
        (0..<count).map { i in
            let angle = (Double(i) / Double(count)) * .pi * 2.0 + angleOffset
            let diameter = baseDiameter + CGFloat(((i * 7) % 3) * 6)
            return OrbSpec(
                id: ringIndex * 100 + i,
                ringIndex: ringIndex,
                x: CGFloat(cos(angle)) * radius,
                y: CGFloat(sin(angle)) * radius,
                diameter: diameter,
                seed: i + seedBase,
                appearDelay: 0.5 + Double(i) * 0.06 + Double(seedBase) * 0.02
            )
        }
    }
}

// MARK: - 05 叶序星图（向日葵 137.508° 黄金角）

/// 第 5 页向日葵叶序星图纯数学排布（93 颗封面种子，i = 3…95，137.508° 黄金角，r = 18.5√i）。
public enum ProductIntroPhyllotaxis {
    public struct SeedLayout: Equatable, Sendable {
        public let index: Int
        public let angleDegrees: Double
        public let radius: CGFloat
        public let x: CGFloat
        public let y: CGFloat
        public let width: CGFloat
        public let height: CGFloat
        public let appearDelay: Double
        public let burstX: CGFloat
        public let burstY: CGFloat
    }

    public static let goldenAngleDegrees: Double = 137.508
    public static let radialScale: Double = 18.5
    public static let aspectRatio: CGFloat = 1.42
    public static let seedCornerRadius: CGFloat = 6
    public static let seedRange: ClosedRange<Int> = 3...95
    public static let rotationPeriodSeconds: Double = 80.0
    public static let center = CGPoint(x: 220, y: 330)
    public static let burstMultiplier: CGFloat = 1.4
    public static let burstScale: CGFloat = 1.8

    public static let seeds: [SeedLayout] = seedRange.map(seed(at:))

    public static func seed(at index: Int) -> SeedLayout {
        let clamped = max(1, index)
        let angleDegrees = Double(clamped) * goldenAngleDegrees
        let radians = angleDegrees * .pi / 180.0
        let radius = radialScale * sqrt(Double(clamped))
        let width = 18.0 + min(22.0, radius * 0.12)
        let height = width * Double(aspectRatio)
        let x = cos(radians) * radius
        let y = sin(radians) * radius
        return SeedLayout(
            index: clamped,
            angleDegrees: angleDegrees,
            radius: CGFloat(radius),
            x: CGFloat(x),
            y: CGFloat(y),
            width: CGFloat(width),
            height: CGFloat(height),
            appearDelay: 0.25 + Double(clamped) * 0.014,
            burstX: CGFloat(x) * burstMultiplier,
            burstY: CGFloat(y) * burstMultiplier
        )
    }

    public static func coverIndex(forSeedIndex index: Int, coverCount: Int) -> Int? {
        guard coverCount > 0 else { return nil }
        return (index * 7) % coverCount
    }
}
