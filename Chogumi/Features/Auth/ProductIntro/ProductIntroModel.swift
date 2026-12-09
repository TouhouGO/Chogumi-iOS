import ChogumiModel
import ChogumiUI
import Foundation
import Observation
import SwiftUI

/// 首次产品介绍运行时状态协调器（`@Observable @MainActor`）：
/// - 以单调锚点时钟驱动 120Hz `TimelineView` 零状态写回渲染；
/// - 将离散节点（自动翻页、开场控件渐显、键帽触感触发、探索模板轮换与落墙停稳）收口到可取消代际任务中，
///   任何按住暂停、拖动打断、翻页或跳过均零阻塞即时接管。
@Observable
@MainActor
final class ProductIntroModel {
    private(set) var stateMachine: ProductIntroStateMachine
    private(set) var pageAccumulatedElapsed: TimeInterval = 0
    private(set) var pageRunAnchorDate: Date?
    private(set) var landingStartedAt: Date?
    private(set) var landingFromPage: Int?

    // 主角封面连续形变插值快照（任意时刻可被新输入无缝打断并从实时坐标续接）
    private(set) var heroFrom: ProductIntroHeroKeyframe
    private(set) var heroTo: ProductIntroHeroKeyframe
    private(set) var heroTransitionStartedAt: Date?
    private(set) var heroTransitionDuration: TimeInterval = ProductIntroMotion.heroMorphDuration

    // 离场页平滑动效快照
    private(set) var outgoingPage: Int?
    private(set) var outgoingDirection: Int = 1
    private(set) var outgoingStartedAt: Date?
    private(set) var outgoingFrozenElapsed: TimeInterval = 0

    // 页内离散里程碑状态
    private(set) var isChromeRevealed: Bool
    private(set) var currentExploreTemplate: ProductIntroExploreTemplates.Template = .posterRow
    private(set) var keycapLitCount: Int = 0
    private(set) var heroAmbientPalette: CoverAmbientPalette = .fallback

    // 落墙交接控件变形里程碑（与 §6.7 时序精确对应；非介绍直入登录时初始即为 true）
    private(set) var landingSkipNarrowed: Bool
    private(set) var landingPrimaryShifted: Bool
    private(set) var landingBackRevealed: Bool
    private(set) var landingGlobeRevealed: Bool
    private(set) var landingSecondaryRevealed: Bool
    private(set) var landingLoginLabelRevealed: Bool
    private(set) var landingWordmarkRevealed: Bool

    // 1:1 水平拖动交互偏移
    var dragTranslationX: CGFloat = 0

    let todayColumnIndex: Int

    @ObservationIgnored private let onMarkSeen: @MainActor () -> Void
    @ObservationIgnored private var isReduceMotionEnabled = false
    @ObservationIgnored private var isVoiceOverRunning = false
    @ObservationIgnored private var isSceneActive = true
    @ObservationIgnored private var latestWallTileSize: CGSize = CGSize(width: 178, height: 253)
    @ObservationIgnored private var scheduleGeneration: UInt64 = 0
    @ObservationIgnored private var scheduledTasks: [Task<Void, Never>] = []
    @ObservationIgnored private var outgoingClearTask: Task<Void, Never>?

    init(
        startsWithIntro: Bool,
        now: Date = Date(),
        calendar: Calendar = .current,
        onMarkSeen: @escaping @MainActor () -> Void
    ) {
        let machine = ProductIntroStateMachine(startsWithIntro: startsWithIntro)
        let todayCol = ProductIntroWeekSkyline.todayColumnIndex(for: now, calendar: calendar)
        let initialHero = startsWithIntro
            ? ProductIntroHeroKeyframe.genesisSeed
            : ProductIntroHeroKeyframe.keyframe(forPage: 0, todayColumnIndex: todayCol)
        self.stateMachine = machine
        self.todayColumnIndex = todayCol
        self.heroFrom = initialHero
        self.heroTo = ProductIntroHeroKeyframe.keyframe(forPage: 0, todayColumnIndex: todayCol)
        self.isChromeRevealed = !startsWithIntro
        self.landingSkipNarrowed = !startsWithIntro
        self.landingPrimaryShifted = !startsWithIntro
        self.landingBackRevealed = !startsWithIntro
        self.landingGlobeRevealed = !startsWithIntro
        self.landingSecondaryRevealed = !startsWithIntro
        self.landingLoginLabelRevealed = !startsWithIntro
        self.landingWordmarkRevealed = !startsWithIntro
        self.onMarkSeen = onMarkSeen
    }

    isolated deinit {
        for task in scheduledTasks {
            task.cancel()
        }
        outgoingClearTask?.cancel()
    }

    // MARK: - 只读投影

    var phase: LoginStagePhase {
        stateMachine.phase
    }

    var isInIntro: Bool {
        stateMachine.isInIntro
    }

    var isLanding: Bool {
        stateMachine.isLanding
    }

    var isLogin: Bool {
        stateMachine.isLogin
    }

    var currentPageIndex: Int? {
        stateMachine.currentPageIndex
    }

    var shouldPlayGenesis: Bool {
        stateMachine.shouldPlayGenesis && !isReduceMotionEnabled
    }

    /// 供 `TimelineView(.animation(paused:))` 使用：在 `.login` 静态态或后台暂停时停止帧循环。
    var needsContinuousClock: Bool {
        guard isSceneActive else { return false }
        switch phase {
        case .intro:
            if isReduceMotionEnabled {
                return false
            }
            return pageRunAnchorDate != nil || heroTransitionStartedAt != nil || outgoingStartedAt != nil
        case .landing:
            return landingStartedAt != nil
        case .login:
            return false
        }
    }

    // MARK: - 纯实时帧采样（零状态写回，供 120Hz TimelineView 读取）

    func livePageElapsed(at date: Date) -> TimeInterval {
        guard let anchor = pageRunAnchorDate else {
            return pageAccumulatedElapsed
        }
        let delta = date.timeIntervalSince(anchor)
        guard delta.isFinite, delta > 0 else {
            return pageAccumulatedElapsed
        }
        return pageAccumulatedElapsed + delta
    }

    func liveLandingElapsed(at date: Date) -> TimeInterval {
        guard let start = landingStartedAt else { return 0 }
        let delta = date.timeIntervalSince(start)
        return delta.isFinite ? max(0, delta) : 0
    }

    func segmentFillFraction(for index: Int, at date: Date) -> Double {
        switch phase {
        case .intro(let current):
            if index < current { return 1 }
            if index > current { return 0 }
            if isReduceMotionEnabled || isVoiceOverRunning {
                return 0
            }
            let duration = max(0.01, ProductIntroPolicy.duration(forPage: current))
            return min(max(livePageElapsed(at: date) / duration, 0), 1)
        case .landing, .login:
            return 1
        }
    }

    func liveHeroKeyframe(at date: Date) -> ProductIntroHeroKeyframe {
        if case .intro(0) = phase, shouldPlayGenesis {
            let reveal = ProductIntroGenesis.heroRevealState(
                elapsed: livePageElapsed(at: date),
                isPlayingGenesis: true,
                reducedMotion: isReduceMotionEnabled
            )
            return ProductIntroHeroKeyframe.interpolate(
                from: .genesisSeed,
                to: ProductIntroHeroKeyframe.keyframe(forPage: 0, todayColumnIndex: todayColumnIndex),
                progress: reveal.expandProgress
            )
        }

        guard !isReduceMotionEnabled,
              let start = heroTransitionStartedAt,
              heroTransitionDuration > 0 else {
            return heroTo
        }
        let rawT = min(max(date.timeIntervalSince(start) / heroTransitionDuration, 0), 1)
        let eased = ProductIntroMotion.enterEase(rawT)
        return ProductIntroHeroKeyframe.interpolate(from: heroFrom, to: heroTo, progress: eased)
    }

    func liveHeroOpacity(at date: Date) -> Double {
        switch phase {
        case .intro(0):
            if shouldPlayGenesis {
                let reveal = ProductIntroGenesis.heroRevealState(
                    elapsed: livePageElapsed(at: date),
                    isPlayingGenesis: true,
                    reducedMotion: isReduceMotionEnabled
                )
                return reveal.isVisible ? 1 : 0
            }
            return 1
        case .intro:
            return 1
        case .landing:
            let elapsed = liveLandingElapsed(at: date)
            let fadeDuration = isReduceMotionEnabled
                ? ChogumiMotion.reducedCrossFadeDuration
                : ProductIntroMotion.landingHeroFadeDuration
            let t = min(max(elapsed / fadeDuration, 0), 1)
            return max(0, 1.0 - ProductIntroMotion.enterEase(t))
        case .login:
            return 0
        }
    }

    // MARK: - 生命周期与环境同步

    func startIfNeeded(
        reducedMotion: Bool,
        voiceOverRunning: Bool,
        isSceneActive: Bool,
        now: Date = Date()
    ) {
        self.isReduceMotionEnabled = reducedMotion
        self.isVoiceOverRunning = voiceOverRunning
        self.isSceneActive = isSceneActive
        guard isInIntro else { return }

        if reducedMotion {
            isChromeRevealed = true
            heroTo = ProductIntroHeroKeyframe.keyframe(
                forPage: currentPageIndex ?? 0,
                todayColumnIndex: todayColumnIndex,
                exploreTemplateIndex: ProductIntroExploreTemplates.Template.cascadeWide.rawValue
            )
            heroFrom = heroTo
            heroTransitionStartedAt = nil
            currentExploreTemplate = .cascadeWide
            keycapLitCount = ProductIntroKeycaps.demoWatchedCount
            freezePageClock(at: now)
            cancelScheduledTasks()
            return
        }

        if currentPageIndex == 0, !stateMachine.hasCompletedGenesis {
            isChromeRevealed = false
        } else {
            isChromeRevealed = true
        }
        resumeClockAndSchedules(at: now)
    }

    func updateEnvironment(
        reducedMotion: Bool,
        voiceOverRunning: Bool,
        isSceneActive: Bool,
        now: Date = Date()
    ) {
        let changed = isReduceMotionEnabled != reducedMotion
            || isVoiceOverRunning != voiceOverRunning
            || self.isSceneActive != isSceneActive
        guard changed else { return }
        isReduceMotionEnabled = reducedMotion
        isVoiceOverRunning = voiceOverRunning
        self.isSceneActive = isSceneActive

        switch phase {
        case .intro(let page):
            if reducedMotion {
                isChromeRevealed = true
                if page == 3 {
                    currentExploreTemplate = .cascadeWide
                    snapHero(toPage: 3, exploreTemplate: .cascadeWide)
                } else {
                    snapHero(toPage: page)
                }
                if page == 1 {
                    keycapLitCount = ProductIntroKeycaps.demoWatchedCount
                }
                freezePageClock(at: now)
                cancelScheduledTasks()
            } else if !isSceneActive {
                freezePageClock(at: now)
                cancelScheduledTasks()
            } else {
                resumeClockAndSchedules(at: now)
            }

        case .landing:
            if !isSceneActive {
                cancelScheduledTasks()
            } else {
                scheduleLandingSettle(at: now)
            }

        case .login:
            break
        }
    }

    func updateWallTileSize(_ size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        latestWallTileSize = size
    }

    func updateHeroPalette(_ palette: CoverAmbientPalette) {
        if heroAmbientPalette != palette {
            heroAmbientPalette = palette
        }
    }

    func stopAll() {
        cancelScheduledTasks()
        outgoingClearTask?.cancel()
        outgoingClearTask = nil
    }

    // MARK: - 用户交互（随时打断，绝不阻塞输入）

    func advanceNext(now: Date = Date()) {
        guard case .intro(let previousPage) = phase else { return }
        let liveHero = liveHeroKeyframe(at: now)
        let frozenElapsed = livePageElapsed(at: now)
        let events = stateMachine.advanceNext()
        applyTransitionEvents(events, fromPage: previousPage, frozenElapsed: frozenElapsed, liveHero: liveHero, now: now)
    }

    func goBack(now: Date = Date()) {
        guard case .intro(let previousPage) = phase, previousPage > 0 else { return }
        let liveHero = liveHeroKeyframe(at: now)
        let frozenElapsed = livePageElapsed(at: now)
        let events = stateMachine.goBack()
        applyTransitionEvents(events, fromPage: previousPage, frozenElapsed: frozenElapsed, liveHero: liveHero, now: now)
    }

    func skipToLanding(now: Date = Date()) {
        guard case .intro(let previousPage) = phase else { return }
        let liveHero = liveHeroKeyframe(at: now)
        let frozenElapsed = livePageElapsed(at: now)
        let events = stateMachine.skipToLanding()
        applyTransitionEvents(events, fromPage: previousPage, frozenElapsed: frozenElapsed, liveHero: liveHero, now: now)
    }

    func setHoldPaused(_ paused: Bool, now: Date = Date()) {
        guard isInIntro else { return }
        guard stateMachine.isPausedByHold != paused else { return }
        stateMachine.setPausedByHold(paused)
        if paused {
            freezePageClock(at: now)
            cancelScheduledTasks()
        } else {
            resumeClockAndSchedules(at: now)
        }
    }

    func handleDragChanged(rawTranslationX: CGFloat, now: Date = Date()) {
        guard isInIntro else { return }
        if !stateMachine.isDragging {
            stateMachine.setDragging(true)
            stateMachine.setPausedByHold(true)
            freezePageClock(at: now)
            cancelScheduledTasks()
        }
        dragTranslationX = stateMachine.dampedDragTranslationX(rawTranslationX)
    }

    func handleDragEnded(rawTranslationX: CGFloat, velocityX: CGFloat, now: Date = Date()) {
        guard case .intro(let previousPage) = phase else {
            dragTranslationX = 0
            return
        }
        let dampedX = stateMachine.dampedDragTranslationX(rawTranslationX)
        let liveHero = liveHeroKeyframe(at: now)
        let frozenElapsed = livePageElapsed(at: now)
        let outcome = stateMachine.resolveSwipeEnd(translationX: dampedX, velocityX: velocityX)

        switch outcome.resolution {
        case .advanced, .wentBack:
            dragTranslationX = 0
            applyTransitionEvents(
                outcome.events,
                fromPage: previousPage,
                frozenElapsed: frozenElapsed,
                liveHero: liveHero,
                now: now
            )

        case .rebounded:
            let reboundAnim = ProductIntroMotion.enterAnimation(
                duration: ProductIntroMotion.swipeReboundDuration,
                reducedMotion: isReduceMotionEnabled
            )
            withAnimation(reboundAnim) {
                dragTranslationX = 0
            }
            resumeClockAndSchedules(at: now)

        case .ignored:
            dragTranslationX = 0
        }
    }

    func handleAuthenticated() {
        if stateMachine.recordAuthenticated() {
            onMarkSeen()
        }
    }

    // MARK: - 内部转场与调度

    private func applyTransitionEvents(
        _ events: [ProductIntroStateMachine.Event],
        fromPage: Int,
        frozenElapsed: TimeInterval,
        liveHero: ProductIntroHeroKeyframe,
        now: Date
    ) {
        for event in events {
            switch event {
            case .enteredPage(let nextPage, let direction):
                isChromeRevealed = true
                recordOutgoing(page: fromPage, direction: direction, frozenElapsed: frozenElapsed, now: now)
                pageAccumulatedElapsed = 0
                pageRunAnchorDate = nil
                keycapLitCount = isReduceMotionEnabled && nextPage == 1 ? ProductIntroKeycaps.demoWatchedCount : 0
                let initialTemplate: ProductIntroExploreTemplates.Template = isReduceMotionEnabled ? .cascadeWide : .posterRow
                currentExploreTemplate = initialTemplate
                let targetHero = ProductIntroHeroKeyframe.keyframe(
                    forPage: nextPage,
                    todayColumnIndex: todayColumnIndex,
                    exploreTemplateIndex: initialTemplate.rawValue
                )
                animateHero(
                    from: liveHero,
                    to: targetHero,
                    duration: ProductIntroMotion.heroMorphDuration,
                    now: now
                )
                resumeClockAndSchedules(at: now)

            case .beganLanding:
                isChromeRevealed = true
                cancelScheduledTasks()
                freezePageClock(at: now)
                landingFromPage = fromPage
                landingStartedAt = now
                recordOutgoing(
                    page: fromPage,
                    direction: 1,
                    frozenElapsed: frozenElapsed,
                    now: now.addingTimeInterval(fromPage == 5 && !isReduceMotionEnabled ? 0.50 : 0)
                )
                animateHero(
                    from: liveHero,
                    to: .landingTile(tileSize: latestWallTileSize),
                    duration: ProductIntroMotion.landingHeroMorphDuration,
                    now: now
                )
                scheduleLandingSettle(at: now)

            case .completedLandingAndPersistSeen:
                completeLanding()
            }
        }
    }

    private func recordOutgoing(page: Int, direction: Int, frozenElapsed: TimeInterval, now: Date) {
        outgoingPage = page
        outgoingDirection = direction
        outgoingFrozenElapsed = frozenElapsed
        outgoingStartedAt = now
        outgoingClearTask?.cancel()
        let clearDelay = max(0, now.timeIntervalSinceNow) + (isReduceMotionEnabled ? 0.20 : 0.52)
        outgoingClearTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(clearDelay))
            guard !Task.isCancelled, let self else { return }
            self.outgoingPage = nil
            self.outgoingStartedAt = nil
        }
    }

    private func animateHero(
        from start: ProductIntroHeroKeyframe,
        to target: ProductIntroHeroKeyframe,
        duration: TimeInterval,
        now: Date
    ) {
        heroFrom = isReduceMotionEnabled ? target : start
        heroTo = target
        heroTransitionStartedAt = isReduceMotionEnabled ? nil : now
        heroTransitionDuration = duration
    }

    private func snapHero(
        toPage page: Int,
        exploreTemplate: ProductIntroExploreTemplates.Template = .posterRow
    ) {
        let target = ProductIntroHeroKeyframe.keyframe(
            forPage: page,
            todayColumnIndex: todayColumnIndex,
            exploreTemplateIndex: exploreTemplate.rawValue
        )
        heroFrom = target
        heroTo = target
        heroTransitionStartedAt = nil
    }

    private func freezePageClock(at now: Date) {
        if let anchor = pageRunAnchorDate {
            let delta = now.timeIntervalSince(anchor)
            if delta.isFinite, delta > 0 {
                pageAccumulatedElapsed += delta
            }
            pageRunAnchorDate = nil
        }
    }

    private func resumeClockAndSchedules(at now: Date) {
        cancelScheduledTasks()
        guard case .intro(let page) = phase else { return }
        guard !isReduceMotionEnabled, isSceneActive, !stateMachine.isPausedByHold, !stateMachine.isDragging else {
            return
        }

        if pageRunAnchorDate == nil {
            pageRunAnchorDate = now
        }
        let elapsed = pageAccumulatedElapsed
        scheduleGeneration &+= 1
        let generation = scheduleGeneration

        // 1. 第 0 页首次播放时在 1.8s 渐显顶/底控件
        if page == 0, shouldPlayGenesis, !isChromeRevealed {
            let remaining = max(0, ProductIntroMotion.chromeRevealDelay - elapsed)
            scheduleEvent(after: remaining, generation: generation) { model in
                model.isChromeRevealed = true
            }
        }

        // 2. 第 1 页 7 颗键帽按下回弹触发选择触感
        if page == 1 {
            for (idx, start) in ProductIntroKeycaps.pressStartTimes.enumerated() {
                let litAt = start + ProductIntroKeycaps.pressDuration
                if elapsed < litAt {
                    let targetCount = idx + 1
                    scheduleEvent(after: litAt - elapsed, generation: generation) { model in
                        model.keycapLitCount = targetCount
                    }
                }
            }
        }

        // 3. 第 3 页 6 种真实探索模板按 0.30 + t × 1.05s 轮换，同步驱动主角封面领头格形变
        if page == 3 {
            let activeNow = ProductIntroExploreTemplates.template(atPageElapsed: elapsed, reducedMotion: false)
            if currentExploreTemplate != activeNow {
                currentExploreTemplate = activeNow
            }
            for step in 1..<ProductIntroExploreTemplates.Template.allCases.count {
                let triggerAt = ProductIntroExploreTemplates.templateStepStartOffset
                    + Double(step) * ProductIntroExploreTemplates.templateStepInterval
                guard elapsed < triggerAt,
                      let nextTemplate = ProductIntroExploreTemplates.Template(rawValue: step) else {
                    continue
                }
                scheduleEvent(after: triggerAt - elapsed, generation: generation) { model in
                    let fireNow = Date()
                    let liveHero = model.liveHeroKeyframe(at: fireNow)
                    model.currentExploreTemplate = nextTemplate
                    model.animateHero(
                        from: liveHero,
                        to: ProductIntroHeroKeyframe.keyframe(
                            forPage: 3,
                            todayColumnIndex: model.todayColumnIndex,
                            exploreTemplateIndex: nextTemplate.rawValue
                        ),
                        duration: ProductIntroMotion.exploreTemplateMorphDuration,
                        now: fireNow
                    )
                }
            }
        }

        // 4. 自动播放倒计时（VoiceOver 开启时暂停自动翻页）
        if stateMachine.canAutoAdvance(reducedMotion: isReduceMotionEnabled, voiceOverRunning: isVoiceOverRunning) {
            let duration = ProductIntroPolicy.duration(forPage: page)
            let remaining = max(0.05, duration - elapsed)
            scheduleEvent(after: remaining, generation: generation) { model in
                model.advanceNext(now: Date())
            }
        }
    }

    private func scheduleLandingSettle(at now: Date) {
        cancelScheduledTasks()
        guard phase == .landing, isSceneActive else { return }
        scheduleGeneration &+= 1
        let generation = scheduleGeneration
        if isReduceMotionEnabled {
            revealAllLandingControls()
        } else {
            let elapsed = liveLandingElapsed(at: now)
            scheduleLandingMilestone(at: ProductIntroMotion.landingSkipMorphDelay, elapsed: elapsed, generation: generation) {
                $0.landingSkipNarrowed = true
            }
            scheduleLandingMilestone(at: ProductIntroMotion.landingPrimaryMorphDelay, elapsed: elapsed, generation: generation) {
                $0.landingPrimaryShifted = true
            }
            scheduleLandingMilestone(at: ProductIntroMotion.landingBackAppearDelay, elapsed: elapsed, generation: generation) {
                $0.landingBackRevealed = true
            }
            scheduleLandingMilestone(at: ProductIntroMotion.landingGlobeRevealDelay, elapsed: elapsed, generation: generation) {
                $0.landingGlobeRevealed = true
            }
            scheduleLandingMilestone(at: ProductIntroMotion.landingSecondaryAppearDelay, elapsed: elapsed, generation: generation) {
                $0.landingSecondaryRevealed = true
            }
            scheduleLandingMilestone(at: ProductIntroMotion.landingLoginLabelDelay, elapsed: elapsed, generation: generation) {
                $0.landingLoginLabelRevealed = true
            }
            scheduleLandingMilestone(at: ProductIntroMotion.landingWordmarkDelay, elapsed: elapsed, generation: generation) {
                $0.landingWordmarkRevealed = true
            }
        }
        let targetDuration = isReduceMotionEnabled
            ? ProductIntroPolicy.reducedLandingSettleDuration
            : ProductIntroPolicy.landingSettleDuration
        let elapsed = liveLandingElapsed(at: now)
        let remaining = max(0, targetDuration - elapsed)
        scheduleEvent(after: remaining, generation: generation) { model in
            model.completeLanding()
        }
    }

    private func scheduleLandingMilestone(
        at offset: TimeInterval,
        elapsed: TimeInterval,
        generation: UInt64,
        apply: @escaping @MainActor (ProductIntroModel) -> Void
    ) {
        if elapsed >= offset {
            apply(self)
        } else {
            scheduleEvent(after: offset - elapsed, generation: generation, action: apply)
        }
    }

    private func revealAllLandingControls() {
        landingSkipNarrowed = true
        landingPrimaryShifted = true
        landingBackRevealed = true
        landingGlobeRevealed = true
        landingSecondaryRevealed = true
        landingLoginLabelRevealed = true
        landingWordmarkRevealed = true
    }

    private func completeLanding() {
        revealAllLandingControls()
        let settleStep = isReduceMotionEnabled
            ? ProductIntroPolicy.reducedLandingSettleDuration
            : ProductIntroPolicy.landingSettleDuration
        let events = stateMachine.tick(
            delta: settleStep + 0.1,
            reducedMotion: isReduceMotionEnabled,
            voiceOverRunning: isVoiceOverRunning
        )
        landingStartedAt = nil
        landingFromPage = nil
        heroTransitionStartedAt = nil
        cancelScheduledTasks()
        if events.contains(.completedLandingAndPersistSeen) {
            onMarkSeen()
        }
    }

    private func scheduleEvent(
        after delay: TimeInterval,
        generation: UInt64,
        action: @escaping @MainActor (ProductIntroModel) -> Void
    ) {
        let clampedDelay = max(0, delay)
        let task = Task { @MainActor [weak self] in
            if clampedDelay > 0 {
                try? await Task.sleep(for: .seconds(clampedDelay))
            }
            guard !Task.isCancelled,
                  let self,
                  self.scheduleGeneration == generation else {
                return
            }
            action(self)
        }
        scheduledTasks.append(task)
    }

    private func cancelScheduledTasks() {
        scheduleGeneration &+= 1
        for task in scheduledTasks {
            task.cancel()
        }
        scheduledTasks.removeAll()
    }
}
